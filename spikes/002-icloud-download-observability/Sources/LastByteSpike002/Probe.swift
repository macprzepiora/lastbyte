import AppKit
import CoreServices
import Darwin
import Foundation

/// Spike 002: can an unsandboxed app see which iCloud Drive files are pending download and how many
/// bytes are left, without triggering downloads itself? Procedure and results:
/// docs/spikes/002-icloud-download-observability.md
///
/// The whole process runs with the TN3150 opt-out (IOPOL_MATERIALIZE_DATALESS_FILES_OFF), so every
/// download during the runs is started by Finder, never by this app.
final class Probe: ObservableObject {
    @Published var status = "Idle"
    @Published var running = false
    @Published var optOut = "?"

    static let testFolderName = "LastByteSpike002"
    static let readProbeName = "scan-probe.bin"
    static let folderTestName = "run-a"

    static var realHome: URL {
        if let pw = getpwuid(getuid()), let dir = pw.pointee.pw_dir {
            return URL(fileURLWithPath: String(cString: dir), isDirectory: true)
        }
        return FileManager.default.homeDirectoryForCurrentUser
    }

    static var mobileDocuments: URL { realHome.appendingPathComponent("Library/Mobile Documents", isDirectory: true) }
    static var iCloudDrive: URL { mobileDocuments.appendingPathComponent("com~apple~CloudDocs", isDirectory: true) }
    static var testFolder: URL { iCloudDrive.appendingPathComponent(testFolderName, isDirectory: true) }

    // Progress tracking. Subscriber callbacks arrive on arbitrary queues, so the registry is locked.
    private let lock = NSLock()
    private var tracked: [Int: Tracked] = [:]
    private var nextProgressID = 1

    // Main thread only.
    private var subscriptions: [String: Any] = [:]
    private var pollTimer: Timer?
    private var stream: FSEventStreamRef?
    private var lastStates: [String: ItemState] = [:]
    private var lastSummary = ""
    private var lastSummaryAt = Date.distantPast

    init() {
        Log.shared.write("app", "launched bundle=\(Bundle.main.bundleIdentifier ?? "?") "
            + "os=\(ProcessInfo.processInfo.operatingSystemVersionString) pid=\(getpid()) log=\(Log.shared.url.path)")
        let result = setiopolicy_np(
            IOPOL_TYPE_VFS_MATERIALIZE_DATALESS_FILES, IOPOL_SCOPE_PROCESS, IOPOL_MATERIALIZE_DATALESS_FILES_OFF)
        let err = result == 0 ? 0 : errno
        let now = Self.policyName(IOPOL_SCOPE_PROCESS)
        optOut = now
        Log.shared.write("policy", "process opt-out setiopolicy_np(MATERIALIZE_DATALESS_FILES, PROCESS, OFF) "
            + "result=\(result) errno=\(err) now=\(now)")
    }

    static func policyName(_ scope: Int32) -> String {
        switch getiopolicy_np(IOPOL_TYPE_VFS_MATERIALIZE_DATALESS_FILES, scope) {
        case IOPOL_MATERIALIZE_DATALESS_FILES_DEFAULT: return "DEFAULT"
        case IOPOL_MATERIALIZE_DATALESS_FILES_OFF: return "OFF"
        case IOPOL_MATERIALIZE_DATALESS_FILES_ON: return "ON"
        case let other: return "unknown(\(other), errno=\(errno))"
        }
    }

    // MARK: - Start / stop

    func start() {
        guard !running else { return }
        running = true
        Log.shared.write("probe", "START test=\(Self.testFolder.path)")
        subscribe(Self.mobileDocuments, label: "Mobile Documents", kind: .system)
        subscribe(Self.iCloudDrive, label: "iCloud Drive", kind: .system)
        subscribe(Self.testFolder, label: Self.testFolderName, kind: .folder)
        startFSEvents(Self.iCloudDrive)
        lastStates.removeAll()
        lastSummary = ""
        tick()
        pollTimer = Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { [weak self] _ in self?.tick() }
        status = "Probing…"
    }

    func stop() {
        guard running else { return }
        running = false
        for token in subscriptions.values { Progress.removeSubscriber(token) }
        subscriptions.removeAll()
        lock.lock()
        tracked.removeAll()
        lock.unlock()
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

    // MARK: - Item state (download keys, sizes, dataless flag)

    struct ItemState {
        var isDir = false
        var status = "nil"
        var requested: Bool?
        var downloading: Bool?
        var downloadError: String?
        var uploaded: Bool?
        var uploading: Bool?
        var size: Int?
        var totalSize: Int?
        var alloc: Int?
        var onDisk: Int64 = -1
        var dataless = false
        var lstatErrno: Int32 = 0
        var keysError: String?

        var fields: [(String, String)] {
            func b(_ v: Bool?) -> String { v.map { "\($0)" } ?? "nil" }
            func i(_ v: Int?) -> String { v.map { "\($0)" } ?? "nil" }
            return [
                ("status", status), ("requested", b(requested)), ("downloading", b(downloading)),
                ("error", downloadError ?? "nil"), ("uploaded", b(uploaded)), ("uploading", b(uploading)),
                ("size", i(size)), ("totalSize", i(totalSize)), ("alloc", i(alloc)), ("onDisk", "\(onDisk)"),
                ("dataless", "\(dataless)"), ("dir", "\(isDir)"), ("lstatErrno", "\(lstatErrno)"),
                ("keysError", keysError ?? "nil"),
            ]
        }

        var line: String { fields.map { "\($0.0)=\($0.1)" }.joined(separator: " ") }

        func changedFields(from old: ItemState) -> [String] {
            zip(old.fields, fields).filter { $0.0.1 != $0.1.1 }.map { $0.1.0 }
        }
    }

    static let keys: Set<URLResourceKey> = [
        .isDirectoryKey,
        .ubiquitousItemDownloadingStatusKey, .ubiquitousItemDownloadRequestedKey,
        .ubiquitousItemIsDownloadingKey, .ubiquitousItemDownloadingErrorKey,
        .ubiquitousItemIsUploadedKey, .ubiquitousItemIsUploadingKey,
        .fileSizeKey, .totalFileSizeKey, .fileAllocatedSizeKey,
    ]

    /// Metadata only: lstat plus resource keys. Never opens the file.
    static func readState(_ url: URL) -> ItemState {
        var s = ItemState()
        var st = stat()
        if lstat(url.path, &st) == 0 {
            s.isDir = (st.st_mode & 0o170000) == 0o040000
            s.onDisk = Int64(st.st_blocks) * 512
            s.dataless = (st.st_flags & UInt32(SF_DATALESS)) != 0
        } else {
            s.lstatErrno = errno
        }
        var u = url
        u.removeAllCachedResourceValues()
        do {
            let v = try u.resourceValues(forKeys: keys)
            if let raw = v.ubiquitousItemDownloadingStatus?.rawValue {
                s.status = shortStatus(raw)
            }
            s.requested = v.ubiquitousItemDownloadRequested
            s.downloading = v.ubiquitousItemIsDownloading
            if let error = v.ubiquitousItemDownloadingError { s.downloadError = describe(error: error) }
            s.uploaded = v.ubiquitousItemIsUploaded
            s.uploading = v.ubiquitousItemIsUploading
            s.size = v.fileSize
            s.totalSize = v.totalFileSize
            s.alloc = v.fileAllocatedSize
        } catch {
            s.keysError = describe(error: error)
        }
        return s
    }

    static func shortStatus(_ raw: String) -> String {
        switch raw {
        case URLUbiquitousItemDownloadingStatus.current.rawValue: return "current"
        case URLUbiquitousItemDownloadingStatus.downloaded.rawValue: return "downloaded"
        case URLUbiquitousItemDownloadingStatus.notDownloaded.rawValue: return "notDownloaded"
        default: return raw
        }
    }

    static func describe(error: Error) -> String {
        let ns = error as NSError
        var text = "\(ns.domain)#\(ns.code) \"\(ns.localizedDescription)\""
        if let underlying = ns.userInfo[NSUnderlyingErrorKey] as? NSError {
            text += " underlying=\(underlying.domain)#\(underlying.code)"
        }
        return text
    }

    static func rel(_ url: URL) -> String {
        let parts = url.standardizedFileURL.pathComponents
        let base = testFolder.standardizedFileURL.pathComponents
        guard parts.count > base.count, Array(parts.prefix(base.count)) == base else { return "." }
        return parts.dropFirst(base.count).joined(separator: "/")
    }

    /// Every item under the test folder, as v1's enumeration would list them (under the process opt-out).
    static func listItems() -> [URL] {
        guard let e = FileManager.default.enumerator(
            at: testFolder, includingPropertiesForKeys: Array(keys), options: [.skipsHiddenFiles],
            errorHandler: { url, error in
                Log.shared.write("poll", "enumerate error at \(url.path): \(describe(error: error))")
                return true
            })
        else { return [] }
        var urls: [URL] = []
        for case let url as URL in e { urls.append(url) }
        return urls
    }

    // MARK: - Poll (every second)

    private func tick() {
        let urls = [Self.testFolder] + Self.listItems()
        var states: [String: ItemState] = [:]
        for url in urls {
            let rel = Self.rel(url)
            let s = Self.readState(url)
            states[rel] = s
            if rel != "." {
                subscribe(url, label: rel, kind: s.isDir ? .folder : .file)
            }
            if let old = lastStates[rel] {
                let changed = s.changedFields(from: old)
                if !changed.isEmpty {
                    Log.shared.write("file", "\(rel) changed=\(changed.joined(separator: ",")) \(s.line)")
                }
            } else {
                Log.shared.write("file", "\(rel) NEW \(s.line)")
            }
        }
        for rel in lastStates.keys.sorted() where states[rel] == nil {
            Log.shared.write("file", "\(rel) GONE")
        }
        lastStates = states

        let live = checkProgressChanges()
        logSummary(states: states, live: live)
    }

    private func logSummary(states: [String: ItemState], live: [Tracked]) {
        let files = states.filter { $0.key != "." && !$0.value.isDir }.map(\.value)
        func count(_ test: (ItemState) -> Bool) -> Int { files.filter(test).count }
        let pending = files.filter { ($0.requested == true || $0.downloading == true) && $0.status != "current" }
        let pendingBytes = pending.reduce(Int64(0)) { $0 + Int64($1.size ?? 0) }
        let pendingOnDisk = pending.reduce(Int64(0)) { $0 + max($1.onDisk, 0) }

        func sum(_ kind: SubKind) -> (n: Int, done: Int64, total: Int64) {
            let list = live.filter { $0.kind == kind }
            return (list.count, list.reduce(0) { $0 + $1.progress.completedUnitCount },
                    list.reduce(0) { $0 + $1.progress.totalUnitCount })
        }
        let perFile = sum(.file)
        let perFolder = sum(.folder)
        let system = live.filter { $0.kind == .system }.map { t -> String in
            let p = t.progress
            return "\(t.id):\(p.completedUnitCount)/\(p.totalUnitCount)"
                + ",files=\(p.fileCompletedCount.map { "\($0)" } ?? "nil")/\(p.fileTotalCount.map { "\($0)" } ?? "nil")"
        }
        let progressDone = perFile.n > 0 ? perFile.done : perFolder.done
        let remaining = pending.isEmpty ? 0 : pendingBytes - progressDone

        let summary = "files=\(files.count) uploaded=\(count { $0.uploaded == true })/\(files.count) "
            + "cloudOnly=\(count { $0.dataless }) current=\(count { $0.status == "current" }) "
            + "downloaded=\(count { $0.status == "downloaded" }) notDownloaded=\(count { $0.status == "notDownloaded" }) "
            + "requested=\(count { $0.requested == true }) downloading=\(count { $0.downloading == true }) "
            + "errors=\(count { $0.downloadError != nil }) pending=\(pending.count) pendingBytes=\(pendingBytes) "
            + "pendingOnDisk=\(pendingOnDisk) progress[file]=\(perFile.n):\(perFile.done)/\(perFile.total) "
            + "progress[folder]=\(perFolder.n):\(perFolder.done)/\(perFolder.total) "
            + "progress[system]=\(system) remaining=\(remaining)"
        let now = Date()
        if summary != lastSummary || now.timeIntervalSince(lastSummaryAt) >= 10 {
            Log.shared.write("poll", summary)
            lastSummary = summary
            lastSummaryAt = now
        }
        let fmt = ByteCountFormatter()
        status = pending.isEmpty
            ? "No pending downloads · cloud-only \(count { $0.dataless })/\(files.count)"
            : "\(pending.count) pending download(s), \(fmt.string(fromByteCount: remaining)) left"
    }

    // MARK: - Progress subscriptions

    enum SubKind: String { case system, folder, file }

    final class Tracked {
        let id: Int
        let sub: String
        let kind: SubKind
        let progress: Progress
        let publishedAt = Date()
        var lastDescription: String

        init(id: Int, sub: String, kind: SubKind, progress: Progress, lastDescription: String) {
            self.id = id
            self.sub = sub
            self.kind = kind
            self.progress = progress
            self.lastDescription = lastDescription
        }
    }

    private func subscribe(_ url: URL, label: String, kind: SubKind) {
        guard subscriptions[url.path] == nil else { return }
        let token = Progress.addSubscriber(forFileURL: url) { [weak self] progress in
            guard let self else { return nil }
            let id = self.register(progress, sub: label, kind: kind)
            return { [weak self] in self?.unregister(id) }
        }
        subscriptions[url.path] = token
        Log.shared.write("progress", "subscribed sub=\(label) kind=\(kind.rawValue) path=\(url.path)")
    }

    private func register(_ progress: Progress, sub: String, kind: SubKind) -> Int {
        let description = Self.describe(progress)
        lock.lock()
        let id = nextProgressID
        nextProgressID += 1
        tracked[id] = Tracked(id: id, sub: sub, kind: kind, progress: progress, lastDescription: description)
        lock.unlock()
        Log.shared.write("progress", "PUBLISHED id=\(id) sub=\(sub) \(description)")
        return id
    }

    private func unregister(_ id: Int) {
        lock.lock()
        let t = tracked.removeValue(forKey: id)
        lock.unlock()
        guard let t else { return }
        Log.shared.write("progress", "UNPUBLISHED id=\(id) sub=\(t.sub) "
            + "after=\(String(format: "%.1f", Date().timeIntervalSince(t.publishedAt)))s \(Self.describe(t.progress))")
    }

    /// Logs every field change of every live Progress, checked once a second.
    private func checkProgressChanges() -> [Tracked] {
        lock.lock()
        let all = tracked.values.sorted { $0.id < $1.id }
        lock.unlock()
        for t in all {
            let description = Self.describe(t.progress)
            if description != t.lastDescription {
                t.lastDescription = description
                Log.shared.write("progress", "CHANGED id=\(t.id) sub=\(t.sub) \(description)")
            }
        }
        return all
    }

    static func describe(_ p: Progress) -> String {
        let info = p.userInfo
            .map { "\($0.key.rawValue)=\(String(describing: $0.value).prefix(200))" }
            .sorted()
            .joined(separator: "; ")
        return "kind=\(p.kind?.rawValue ?? "nil") op=\(p.fileOperationKind?.rawValue ?? "nil") "
            + "fileURL=\(p.fileURL?.path ?? "nil") completed=\(p.completedUnitCount) total=\(p.totalUnitCount) "
            + "fileCompleted=\(p.fileCompletedCount.map { "\($0)" } ?? "nil") "
            + "fileTotal=\(p.fileTotalCount.map { "\($0)" } ?? "nil") "
            + "indeterminate=\(p.isIndeterminate) paused=\(p.isPaused) cancelled=\(p.isCancelled) "
            + "desc=\"\(p.localizedDescription ?? "")\" more=\"\(p.localizedAdditionalDescription ?? "")\" "
            + "userInfo={\(info)}"
    }

    // MARK: - FSEvents

    private func startFSEvents(_ root: URL) {
        var context = FSEventStreamContext(
            version: 0, info: Unmanaged.passUnretained(self).toOpaque(),
            retain: nil, release: nil, copyDescription: nil)
        let callback: FSEventStreamCallback = { _, info, count, paths, flags, _ in
            guard let info else { return }
            let probe = Unmanaged<Probe>.fromOpaque(info).takeUnretainedValue()
            let list = (Unmanaged<CFArray>.fromOpaque(paths).takeUnretainedValue() as NSArray) as? [String] ?? []
            var events: [(String, UInt32)] = []
            for i in 0..<min(count, list.count) { events.append((list[i], flags[i])) }
            probe.fsEvents(events)
        }
        let flags = FSEventStreamCreateFlags(
            kFSEventStreamCreateFlagUseCFTypes | kFSEventStreamCreateFlagFileEvents | kFSEventStreamCreateFlagNoDefer)
        guard let created = FSEventStreamCreate(
            nil, callback, &context, [root.path] as CFArray,
            FSEventStreamEventId(kFSEventStreamEventIdSinceNow), 0.5, flags)
        else {
            Log.shared.write("fsevents", "FSEventStreamCreate FAILED")
            return
        }
        stream = created
        FSEventStreamSetDispatchQueue(created, DispatchQueue.main)
        let ok = FSEventStreamStart(created)
        Log.shared.write("fsevents", "stream started=\(ok) on \(root.path)")
    }

    static let flagNames: [(Int, String)] = [
        (kFSEventStreamEventFlagMustScanSubDirs, "MustScanSubDirs"),
        (kFSEventStreamEventFlagItemCreated, "Created"),
        (kFSEventStreamEventFlagItemRemoved, "Removed"),
        (kFSEventStreamEventFlagItemInodeMetaMod, "InodeMetaMod"),
        (kFSEventStreamEventFlagItemRenamed, "Renamed"),
        (kFSEventStreamEventFlagItemModified, "Modified"),
        (kFSEventStreamEventFlagItemFinderInfoMod, "FinderInfoMod"),
        (kFSEventStreamEventFlagItemChangeOwner, "ChangeOwner"),
        (kFSEventStreamEventFlagItemXattrMod, "XattrMod"),
        (kFSEventStreamEventFlagItemIsFile, "IsFile"),
        (kFSEventStreamEventFlagItemIsDir, "IsDir"),
        (kFSEventStreamEventFlagItemCloned, "Cloned"),
    ]

    /// Logs test-folder events only. Events elsewhere in iCloud Drive are ignored.
    private func fsEvents(_ events: [(String, UInt32)]) {
        for (path, flags) in events where path.contains("/\(Self.testFolderName)") {
            let names = Self.flagNames.filter { Int(flags) & $0.0 != 0 }.map(\.1).joined(separator: "|")
            let rel = Self.rel(URL(fileURLWithPath: path))
            Log.shared.write("fsevents", "\(rel) flags=\(names) (0x\(String(flags, radix: 16)))")
        }
    }

    // MARK: - Eviction

    func evictTestFiles() {
        DispatchQueue.global(qos: .userInitiated).async {
            let files = Self.listItems().filter { !Self.readState($0).isDir }
            Log.shared.write("evict", "evicting \(files.count) file(s)")
            var ok = 0, failed = 0
            for url in files {
                do {
                    try FileManager.default.evictUbiquitousItem(at: url)
                    ok += 1
                    Log.shared.write("evict", "\(Self.rel(url)) OK")
                } catch {
                    failed += 1
                    Log.shared.write("evict", "\(Self.rel(url)) FAILED: \(Self.describe(error: error))")
                }
            }
            Log.shared.write("evict", "done ok=\(ok) failed=\(failed)")
        }
    }

    /// Evicts the folder itself. Only lstats the folder afterwards, never lists it.
    func evictFolder() {
        let folder = Self.testFolder.appendingPathComponent(Self.folderTestName, isDirectory: true)
        DispatchQueue.global(qos: .userInitiated).async {
            Log.shared.write("evict", "\(Self.folderTestName) folder before: \(Self.readState(folder).line)")
            do {
                try FileManager.default.evictUbiquitousItem(at: folder)
                Log.shared.write("evict", "\(Self.folderTestName) folder OK")
            } catch {
                Log.shared.write("evict", "\(Self.folderTestName) folder FAILED: \(Self.describe(error: error))")
            }
            for delay in [1.0, 5.0, 15.0, 30.0] {
                DispatchQueue.global().asyncAfter(deadline: .now() + delay) {
                    let s = Self.readState(folder)
                    Log.shared.write("evict", "\(Self.folderTestName) folder after \(Int(delay))s: dataless=\(s.dataless) \(s.line)")
                }
            }
        }
    }

    // MARK: - Scan under the TN3150 opt-out

    func scan() {
        let thread = Thread { Self.runScan() }
        thread.name = "scan (opt-out)"
        thread.start()
    }

    private static func runScan() {
        let result = setiopolicy_np(
            IOPOL_TYPE_VFS_MATERIALIZE_DATALESS_FILES, IOPOL_SCOPE_THREAD, IOPOL_MATERIALIZE_DATALESS_FILES_OFF)
        Log.shared.write("scan", "START thread opt-out result=\(result) thread=\(policyName(IOPOL_SCOPE_THREAD)) "
            + "process=\(policyName(IOPOL_SCOPE_PROCESS))")

        // 1. What v1's scanner does: list each folder with resource keys, lstat every item.
        let started = Date()
        var visited: [(rel: String, url: URL, before: ItemState)] = []
        var stack = [testFolder]
        while let dir = stack.popLast() {
            let rel = rel(dir)
            let ds = readState(dir)
            visited.append((rel, dir, ds))
            do {
                let children = try FileManager.default.contentsOfDirectory(
                    at: dir, includingPropertiesForKeys: Array(keys), options: [.skipsHiddenFiles])
                Log.shared.write("scan", "dir \(rel) dataless=\(ds.dataless) listing=OK entries=\(children.count)")
                for child in children.sorted(by: { $0.path < $1.path }) {
                    let s = readState(child)
                    if s.isDir {
                        stack.append(child)
                    } else {
                        visited.append((Self.rel(child), child, s))
                    }
                }
            } catch {
                Log.shared.write("scan", "dir \(rel) dataless=\(ds.dataless) listing=FAILED \(describe(error: error))")
            }
        }
        let wereCloudOnly = visited.filter { $0.before.dataless }
        Log.shared.write("scan", "metadata pass done in \(String(format: "%.2f", Date().timeIntervalSince(started)))s: "
            + "items=\(visited.count) cloudOnly=\(wereCloudOnly.count) "
            + "cloudOnlyItems=\(wereCloudOnly.map(\.rel).sorted())")

        // 2. Five seconds later: is every item that was cloud-only still cloud-only?
        Thread.sleep(forTimeInterval: 5)
        var changed: [String] = []
        for item in wereCloudOnly {
            let after = readState(item.url)
            if !after.dataless {
                changed.append("\(item.rel) onDisk \(item.before.onDisk)->\(after.onDisk) status=\(after.status)")
            }
        }
        Log.shared.write("scan", "RESULT metadata: still cloud-only \(wereCloudOnly.count - changed.count)/\(wereCloudOnly.count)"
            + (changed.isEmpty ? "" : " NOT ANY MORE: \(changed)"))

        // 3. The read probe: 1 byte of a cloud-only file. With the opt-out working, this should fail.
        readProbe()
        Log.shared.write("scan", "END")
    }

    private static func readProbe() {
        let url = testFolder.appendingPathComponent(readProbeName)
        let before = readState(url)
        guard before.dataless else {
            Log.shared.write("scan", "read SKIPPED: \(readProbeName) is not cloud-only (\(before.line))")
            return
        }
        let started = Date()
        func elapsed() -> String { String(format: "%.2f", Date().timeIntervalSince(started)) }
        let fd = open(url.path, O_RDONLY)
        if fd < 0 {
            let e = errno
            Log.shared.write("scan", "read open FAILED errno=\(e) (\(String(cString: strerror(e)))) after \(elapsed())s")
        } else {
            var byte: UInt8 = 0
            let n = read(fd, &byte, 1)
            let e = n < 0 ? errno : 0
            close(fd)
            Log.shared.write("scan", "read open OK; read returned \(n) errno=\(e) (\(String(cString: strerror(e)))) "
                + "after \(elapsed())s")
        }
        let after = readState(url)
        Log.shared.write("scan", "read probe file right after: dataless=\(after.dataless) \(after.line)")
        Thread.sleep(forTimeInterval: 5)
        let later = readState(url)
        Log.shared.write("scan", "RESULT read: \(readProbeName) still cloud-only after 5s: \(later.dataless) \(later.line)")
    }
}
