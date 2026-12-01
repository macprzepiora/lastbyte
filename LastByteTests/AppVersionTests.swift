import Foundation
import Testing
@testable import LastByte

private func xcconfigValue(_ key: String) throws -> String {
    // #filePath is <repo>/LastByteTests/AppVersionTests.swift
    let repo = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
    let text = try String(contentsOf: repo.appendingPathComponent("Config/Version.xcconfig"), encoding: .utf8)
    for line in text.split(separator: "\n") {
        let parts = line.split(separator: "=", maxSplits: 1).map { $0.trimmingCharacters(in: .whitespaces) }
        if parts.count == 2, parts[0] == key { return parts[1] }
    }
    throw XcconfigError.missing(key)
}

private enum XcconfigError: Error { case missing(String) }

@Test func versionComesFromXcconfig() throws {
    let marketing = try xcconfigValue("MARKETING_VERSION")
    let build = try xcconfigValue("CURRENT_PROJECT_VERSION")
    #expect(AppVersion.marketing == marketing)
    #expect(AppVersion.build == build)
    #expect(AppVersion.label == "LastByte \(marketing) (\(build))")
}

@Test func noDockIcon() {
    #expect(Bundle.main.object(forInfoDictionaryKey: "LSUIElement") as? Bool == true)
}

@Test func bundleID() {
    #expect(Bundle.main.bundleIdentifier == "app.lastbyte.LastByte")
}
