import Foundation
import Testing
@testable import LastByte

@Test func versionComesFromXcconfig() {
    #expect(AppVersion.marketing == "0.0.1")
    #expect(AppVersion.build == "1")
    #expect(AppVersion.label == "LastByte 0.0.1 (1)")
}

@Test func noDockIcon() {
    #expect(Bundle.main.object(forInfoDictionaryKey: "LSUIElement") as? Bool == true)
}

@Test func bundleID() {
    #expect(Bundle.main.bundleIdentifier == "app.lastbyte.LastByte")
}
