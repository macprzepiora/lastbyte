import Foundation

enum AppVersion {
    static var marketing: String { info("CFBundleShortVersionString") }
    static var build: String { info("CFBundleVersion") }
    static var label: String { "LastByte \(marketing) (\(build))" }

    private static func info(_ key: String) -> String {
        Bundle.main.object(forInfoDictionaryKey: key) as? String ?? ""
    }
}
