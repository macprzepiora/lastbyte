import Foundation
import Testing

private func info(_ key: String) -> Any? {
    Bundle.main.object(forInfoDictionaryKey: key)
}

@Test func feedIsOnOwnDomain() {
    #expect(info("SUFeedURL") as? String == "https://lastbyte.app/appcast.xml")
}

@Test func asksBeforeFirstCheck() {
    #expect(info("SUEnableAutomaticChecks") == nil)
}

@Test func noSystemProfile() {
    #expect(info("SUEnableSystemProfiling") as? Bool == false)
}

@Test func publicKeyIsEd25519() throws {
    let key = try #require(info("SUPublicEDKey") as? String)
    #expect(Data(base64Encoded: key)?.count == 32)
}
