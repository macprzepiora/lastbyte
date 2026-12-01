import Foundation
import Testing

/// The app bundle's Polish localization.
let polish: Bundle = {
    guard let path = Bundle.main.path(forResource: "pl", ofType: "lproj"),
          let bundle = Bundle(path: path) else {
        fatalError("The app bundle has no pl.lproj")
    }
    return bundle
}()

@Test func quitIsPolish() {
    #expect(polish.localizedString(forKey: "Quit LastByte", value: nil, table: nil) == "Zakończ LastByte")
}

@Test func checkForUpdatesIsPolish() {
    #expect(polish.localizedString(forKey: "Check for Updates…", value: nil, table: nil) == "Sprawdź aktualizacje…")
}
