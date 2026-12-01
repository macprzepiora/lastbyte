import AppKit
import CoreServices
import Foundation
import IOKit.ps
import IOKit.pwr_mgt

/// Runs every probe from the spike plan and logs what it sees.
/// Questions it answers (the project's decision record):
///  1. Do iCloud uploads publish NSProgress with byte counts we can subscribe to?
///     (subscribed on the test folder AND its parent, to confirm one-level semantics)
///  2. Can we read upload state (isUploaded / isUploading / error / size) for arbitrary files?
///  3. Does all of that still work inside the App Sandbox with a user-selected folder + bookmark,
///     and does access survive an hour (FB22547671)?
///  4. Do keep-awake and power-state APIs work in both variants?
final class Probe: ObservableObject {
    @Published var status = "Idle"
    @Published var rootPath: String?
    @Published var running = false
    @Published var keepAwake = false

    let isSandboxed = ProcessInfo.processInfo.environment["APP_SANDBOX_CONTAINER_ID"] != nil
    var variantName: String { isSandboxed ? "sandboxed" : "unsandboxed" }

    static let bookmarkKey = "rootBookmark"
    static let testFolderName = "LastByteSpike"

    private var rootURL: URL?
    private var subscriberTokens: [Any] = []
    private var observations: [NSKeyValueObservation] = []
    private let progressLock = NSLock()
    private var lastProgressLog: [String: Date] = [:]
    private var pollTimer: Timer?
    private var stream: FSEventStreamRef?
    private var fsEventCount = 0
    private var fsEventSamples: [String] = []
    private var lastBytesRemaining: Int64?
    private var lastTick: Date?
    private var lastReadable: Bool?
    private var tickCount = 0
    private var assertionID: IOPMAssertionID = 0

    init() {
        Log.shared.write("app", "launched variant=\(variantName) bundle=\(Bundle.main.bundleIdentifier ?? "?") "
            + "os=\(ProcessInfo.processInfo.operatingSystemVersionString) log=\(Log.shared.url.path)")
        logPower(reason: "launch")
        NotificationCenter.default.addObserver(
            forName: Notification.Name.NSProcessInfoPowerStateDidChange, object: nil, queue: .main
        ) { [weak self] _ in
            self?.logPower(reason: "power state changed")
        }
        restoreBookmark()
    }

    // MARK: - Folder access

    /// The real home folder, even inside the sandbox container.
    static var realHome: URL {
        if let pw = getpwuid(getuid()), let dir = pw.pointee.pw_dir {
            return URL(fileURLWithPath: String(cString: dir), isDirectory: true)
        }
        return FileManager.default.homeDirectoryForCurrentUser
    }

    static var defaultICloudDrive: URL {
        realHome.appendingPathComponent("Library/Mobile Documents/com~apple~CloudDocs", isDirectory: true)
    }

    func chooseRoot() {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.allowsMultipleSelection = false
        panel.directoryURL = Self.defaultICloudDrive
        panel.message = "Choose your iCloud Drive folder"
        panel.prompt = "Use this folder"
        NSApp.activate(ignoringOtherApps: true)
        guard panel.runModal() == .OK, let url = panel.url else {
            Log.shared.write("access", "open panel cancelled")
            return
        }
        Log.shared.write("access", "open panel returned \(url.path)")
        do {
            let data = try url.bookmarkData(
                options: isSandboxed ? [.withSecurityScope] : [],
                includingResourceValuesForKeys: nil, relativeTo: nil)
            UserDefaults.standard.set(data, forKey: Self.bookmarkKey)
            Log.shared.write("access", "bookmark saved (\(data.count) bytes, securityScope=\(isSandboxed))")
        } catch {
            Log.shared.write("access", "bookmark save FAILED: \(error)")
        }
        setRoot(url, startAccess: false) // the open panel already granted access for this session
    }

    func useDefault() {
        Log.shared.write("access", "using default path \(Self.defaultICloudDrive.path)")
        setRoot(Self.defaultICloudDrive, startAccess: false)
    }

    private func restoreBookmark() {
        guard let data = UserDefaults.standard.data(forKey: Self.bookmarkKey) else {
            Log.shared.write("access", "no saved bookmark")
            return
        }
        var stale = false
        do {
            let url = try URL(
                resolvingBookmarkData: data,
                options: isSandboxed ? [.withSecurityScope] : [],
                relativeTo: nil, bookmarkDataIsStale: &stale)
            Log.shared.write("access", "bookmark resolved to \(url.path) stale=\(stale)")
            setRoot(url, startAccess: isSandboxed)
        } catch {
            Log.shared.write("access", "bookmark resolve FAILED: \(error)")
        }
    }

    private func setRoot(_ url: URL, startAccess: Bool) {
        if startAccess {
            let ok = url.startAccessingSecurityScopedResource()
            Log.shared.write("access", "startAccessingSecurityScopedResource=\(ok)")
        }
        rootURL = url
        rootPath = url.path
        do {
            let entries = try FileManager.default.contentsOfDirectory(atPath: url.path)
            Log.shared.write("access", "folder readable, \(entries.count) entries")
            status = "Folder OK (\(entries.count) entries)"
        } catch {
            Log.shared.write("access", "folder NOT readable: \(error)")
            status = "Folder not readable"
        }
    }

    // MARK: - Start / stop

    func start() {
        guard let root = rootURL else {
            status = "Choose a folder first"
            return
        }
        guard !running else { return }
        running = true
        let test = root.appendingPathComponent(Self.testFolderName, isDirectory: true)
        if !FileManager.default.fileExists(atPath: test.path) {
            do {
                try FileManager.default.createDirectory(at: test, withIntermediateDirectories: true)
                Log.shared.write("probe", "created test folder \(test.path)")
            } catch {
                Log.shared.write("probe", "could not create test folder (expected when sandboxed read-only; "
                    + "make-test-file.sh creates it): \(error.localizedDescription)")
            }
        }
        Log.shared.write("probe", "START root=\(root.path) test=\(test.path)")

        for url in [root, test] {
            let token = Progress.addSubscriber(forFileURL: url) { [weak self] progress in
                self?.progressPublished(progress, subscribedTo: url)
                return {
                    Log.shared.write("progress", "UNPUBLISHED (sub=\(url.lastPathComponent)) \(Probe.describe(progress))")
                }
            }
            subscriberTokens.append(token)
            Log.shared.write("progress", "subscribed to \(url.path)")
        }

        startFSEvents(root)
        lastBytesRemaining = nil
        lastTick = nil
        tick()
        pollTimer = Timer.scheduledTimer(withTimeInterval: 5, repeats: true) { [weak self] _ in self?.tick() }
        status = "Probing…"
    }

    func stop() {
        guard running else { return }
        running = false
        for token in subscriberTokens { Progress.removeSubscriber(token) }
        subscriberTokens.removeAll()
        observations.forEach { $0.invalidate() }
        observations.removeAll()
        pollTimer?.invalidate()
        pollTimer = nil
        if let stream {
            FSEventStreamStop(stream)
            FSEventStreamInvalidate(stream)
            FSEventStreamRelease(stream)
            self.stream = nil
        }
        Log.shared.write("probe", "STOP")
        status = "Stopped"
    }

    // MARK: - Progress subscription (question 1)

    static func describe(_ p: Progress) -> String {
        let file = p.fileURL?.path ?? "nil"
        let op = p.fileOperationKind?.rawValue ?? "nil"
        return "file=\(file) kind=\(p.kind?.rawValue ?? "nil") op=\(op) completed=\(p.completedUnitCount) "
            + "total=\(p.totalUnitCount) fraction=\(String(format: "%.4f", p.fractionCompleted)) "
            + "indeterminate=\(p.isIndeterminate)"
    }

    private func progressPublished(_ progress: Progress, subscribedTo: URL) {
        Log.shared.write("progress", "PUBLISHED (sub=\(subscribedTo.lastPathComponent)) \(Self.describe(progress))")
        let key = (progress.fileURL?.path ?? "?") + "|" + subscribedTo.path
        let observation = progress.observe(\.completedUnitCount, options: [.new]) { [weak self] p, _ in
            self?.progressChanged(p, key: key)
        }
        DispatchQueue.main.async { self.observations.append(observation) }
    }

    /// Logs at most one line per published progress every 5 seconds.
    private func progressChanged(_ progress: Progress, key: String) {
        let now = Date()
        progressLock.lock()
        let last = lastProgressLog[key] ?? .distantPast
        let due = now.timeIntervalSince(last) >= 5 || progress.fractionCompleted >= 1
        if due { lastProgressLog[key] = now }
        progressLock.unlock()
        if due { Log.shared.write("progress", "update \(Self.describe(progress))") }
    }

    // MARK: - FSEvents

    private func startFSEvents(_ root: URL) {
        var context = FSEventStreamContext(
            version: 0, info: Unmanaged.passUnretained(self).toOpaque(),
            retain: nil, release: nil, copyDescription: nil)
        let callback: FSEventStreamCallback = { _, info, count, paths, _, _ in
            guard let info else { return }
            let probe = Unmanaged<Probe>.fromOpaque(info).takeUnretainedValue()
            let list = (Unmanaged<CFArray>.fromOpaque(paths).takeUnretainedValue() as NSArray) as? [String] ?? []
            probe.fsEvents(count: count, paths: list)
        }
        let flags = FSEventStreamCreateFlags(
            kFSEventStreamCreateFlagUseCFTypes | kFSEventStreamCreateFlagFileEvents | kFSEventStreamCreateFlagNoDefer)
        guard let created = FSEventStreamCreate(
            nil, callback, &context, [root.path] as CFArray,
            FSEventStreamEventId(kFSEventStreamEventIdSinceNow), 1.0, flags)
        else {
            Log.shared.write("fsevents", "FSEventStreamCreate FAILED")
            return
        }
        stream = created
        FSEventStreamSetDispatchQueue(created, DispatchQueue.main)
        let ok = FSEventStreamStart(created)
        Log.shared.write("fsevents", "stream started=\(ok) on \(root.path)")
    }

    private func fsEvents(count: Int, paths: [String]) {
        fsEventCount += count
        for path in paths where path.contains(Self.testFolderName) && fsEventSamples.count < 5 {
            fsEventSamples.append((path as NSString).lastPathComponent)
        }
    }

    // MARK: - Polling upload state (question 2) and access (question 3)

    private func tick() {
        guard let root = rootURL else { return }
        tickCount += 1
        let test = root.appendingPathComponent(Self.testFolderName, isDirectory: true)

        let readable = (try? FileManager.default.contentsOfDirectory(atPath: root.path)) != nil
        if readable != lastReadable {
            Log.shared.write("access", "folder readable changed to \(readable)")
            lastReadable = readable
        }

        let keys: [URLResourceKey] = [
            .isDirectoryKey, .isUbiquitousItemKey, .ubiquitousItemIsUploadedKey,
            .ubiquitousItemIsUploadingKey, .ubiquitousItemUploadingErrorKey, .fileSizeKey,
        ]
        var files = 0, pending = 0, uploading = 0, errors = 0
        var bytesRemaining: Int64 = 0
        var details: [String] = []
        if let enumerator = FileManager.default.enumerator(
            at: test, includingPropertiesForKeys: keys, options: [.skipsHiddenFiles])
        {
            for case let found as URL in enumerator {
                var url = found
                url.removeAllCachedResourceValues()
                guard let v = try? url.resourceValues(forKeys: Set(keys)), v.isDirectory != true else { continue }
                files += 1
                let uploaded = v.ubiquitousItemIsUploaded ?? false
                let isUploading = v.ubiquitousItemIsUploading ?? false
                if !uploaded {
                    pending += 1
                    bytesRemaining += Int64(v.fileSize ?? 0)
                }
                if isUploading { uploading += 1 }
                if let error = v.ubiquitousItemUploadingError {
                    errors += 1
                    details.append("\(url.lastPathComponent) uploadError=\(error.localizedDescription)")
                }
                if details.count < 5 {
                    details.append("\(url.lastPathComponent) ubiquitous=\(String(describing: v.isUbiquitousItem)) "
                        + "uploaded=\(uploaded) uploading=\(isUploading) size=\(v.fileSize ?? -1)")
                }
            }
        } else {
            details.append("cannot enumerate \(test.path)")
        }

        var rate = "rate=n/a"
        let now = Date()
        if let lastBytes = lastBytesRemaining, let lastTick {
            let bytesPerSecond = Double(lastBytes - bytesRemaining) / now.timeIntervalSince(lastTick)
            rate = String(format: "rate=%.0fB/s", bytesPerSecond)
        }
        lastBytesRemaining = bytesRemaining
        lastTick = now

        Log.shared.write("poll", "files=\(files) pending=\(pending) uploading=\(uploading) errors=\(errors) "
            + "bytesRemaining=\(bytesRemaining) \(rate) fsevents=\(fsEventCount) readable=\(readable) "
            + "samples=\(fsEventSamples)")
        if tickCount % 6 == 1 {
            for line in details { Log.shared.write("poll", "  \(line)") }
        }
        fsEventCount = 0
        fsEventSamples.removeAll()

        let formatter = ByteCountFormatter()
        status = "Pending \(pending) file(s), \(formatter.string(fromByteCount: bytesRemaining)) left"
    }

    // MARK: - Power (question 4)

    func toggleKeepAwake() {
        if keepAwake {
            let result = IOPMAssertionRelease(assertionID)
            Log.shared.write("power", "assertion released result=\(result)")
            keepAwake = false
            return
        }
        var id: IOPMAssertionID = 0
        let result = IOPMAssertionCreateWithName(
            kIOPMAssertPreventUserIdleSystemSleep as CFString,
            IOPMAssertionLevel(kIOPMAssertionLevelOn),
            "LastByte spike: upload in progress" as CFString, &id)
        Log.shared.write("power", "IOPMAssertionCreateWithName result=\(result) (0 = success) id=\(id). "
            + "Verify with: pmset -g assertions | grep -i lastbyte")
        if result == kIOReturnSuccess {
            assertionID = id
            keepAwake = true
        }
    }

    func logPower(reason: String) {
        let lowPower = ProcessInfo.processInfo.isLowPowerModeEnabled
        var source = "unknown"
        if let info = IOPSCopyPowerSourcesInfo()?.takeRetainedValue(),
           let type = IOPSGetProvidingPowerSourceType(info)?.takeUnretainedValue()
        {
            source = type as String
        }
        Log.shared.write("power", "\(reason): lowPowerMode=\(lowPower) providingSource=\(source)")
    }
}
