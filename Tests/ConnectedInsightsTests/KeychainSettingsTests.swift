import XCTest
@testable import ConnectedInsights

@MainActor
final class KeychainSettingsTests: XCTestCase {
    // MARK: - Keychain Settings

    func testKeychainSettings_storesCredentialsInKeychainNotUserDefaults() {
        let defaults = makeEphemeralDefaults()
        let keychain = FakeKeychainStore()
        let sut = KeychainConnectedInsightsSettings(defaults: defaults, keychain: keychain)

        sut.facebookToken = "secret-token"
        sut.instagramBusinessAccountId = "ig-business-id"
        sut.isCorrectSetup = true

        XCTAssertEqual(sut.facebookToken, "secret-token")
        XCTAssertEqual(sut.instagramBusinessAccountId, "ig-business-id")
        XCTAssertTrue(sut.isCorrectSetup)
        // The sensitive values live in the Keychain, never in UserDefaults.
        XCTAssertEqual(keychain.string(forKey: "fbToken"), "secret-token")
        XCTAssertNil(defaults.string(forKey: "fbToken"))
        XCTAssertNil(defaults.string(forKey: "IgBId"))
    }

    func testKeychainSettings_settingNilDeletesKeychainValue() {
        let keychain = FakeKeychainStore()
        let sut = KeychainConnectedInsightsSettings(defaults: makeEphemeralDefaults(), keychain: keychain)
        sut.facebookToken = "secret-token"

        sut.facebookToken = nil

        XCTAssertNil(sut.facebookToken)
        XCTAssertNil(keychain.string(forKey: "fbToken"))
    }

    func testKeychainSettings_migratesLegacyUserDefaultsCredentialsIntoKeychain() {
        let defaults = makeEphemeralDefaults()
        defaults.set("legacy-token", forKey: "fbToken")
        defaults.set("legacy-ig-id", forKey: "IgBId")
        let keychain = FakeKeychainStore()

        let sut = KeychainConnectedInsightsSettings(defaults: defaults, keychain: keychain)

        XCTAssertEqual(sut.facebookToken, "legacy-token")
        XCTAssertEqual(sut.instagramBusinessAccountId, "legacy-ig-id")
        // The plaintext copies are removed once migrated.
        XCTAssertNil(defaults.string(forKey: "fbToken"))
        XCTAssertNil(defaults.string(forKey: "IgBId"))
    }

    func testKeychainSettings_migrationKeepsPlaintextWhenKeychainWriteFails() {
        // A failed Keychain write must not destroy the only copy of the credential: the
        // plaintext stays in UserDefaults so migration can be retried on the next launch.
        let defaults = makeEphemeralDefaults()
        defaults.set("legacy-token", forKey: "fbToken")
        let keychain = FakeKeychainStore(failWrites: true)

        let sut = KeychainConnectedInsightsSettings(defaults: defaults, keychain: keychain)

        XCTAssertEqual(defaults.string(forKey: "fbToken"), "legacy-token")
        XCTAssertNil(sut.facebookToken)
    }

    func testKeychainSettings_migrationDoesNotOverwriteExistingKeychainValue() {
        let defaults = makeEphemeralDefaults()
        defaults.set("legacy-token", forKey: "fbToken")
        let keychain = FakeKeychainStore()
        keychain.set("current-token", forKey: "fbToken")

        let sut = KeychainConnectedInsightsSettings(defaults: defaults, keychain: keychain)

        XCTAssertEqual(sut.facebookToken, "current-token")
        XCTAssertNil(defaults.string(forKey: "fbToken"))
    }

    private func makeEphemeralDefaults() -> UserDefaults {
        let suiteName = "KeychainSettingsTests.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suiteName)!
        defaults.removePersistentDomain(forName: suiteName)
        return defaults
    }

}
