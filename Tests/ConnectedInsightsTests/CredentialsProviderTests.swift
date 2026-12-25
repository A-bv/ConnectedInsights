import XCTest
@testable import ConnectedInsights

@MainActor
final class CredentialsProviderTests: XCTestCase {
    // MARK: - Credentials Provider

    func testCredentialsProvider_whenCredentialsExist_returnsValidCredentials() throws {
        let settings = FakeConnectedInsightsSettings(
            facebookToken: "facebook-token",
            instagramBusinessAccountId: "ig-business-id"
        )
        let sut = SettingsInstagramGraphCredentialsProvider(settings: settings)

        let credentials = try sut.validCredentials().get()

        XCTAssertEqual(credentials.facebookToken, "facebook-token")
        XCTAssertEqual(credentials.instagramBusinessAccountId, "ig-business-id")
    }

    func testCredentialsProvider_whenTokenProviderHasToken_doesNotRequireStoredToken() throws {
        let settings = FakeConnectedInsightsSettings(
            facebookToken: nil,
            instagramBusinessAccountId: "ig-business-id"
        )
        let sut = SettingsInstagramGraphCredentialsProvider(
            settings: settings,
            tokenProvider: FakeAccessTokenProvider(facebookToken: "provider-token")
        )

        let credentials = try sut.validCredentials().get()

        XCTAssertEqual(credentials.facebookToken, "provider-token")
        XCTAssertEqual(credentials.instagramBusinessAccountId, "ig-business-id")
    }

    func testCredentialsProvider_whenCredentialsAreMissing_returnsGraphCredentialError() {
        let settings = FakeConnectedInsightsSettings(
            facebookToken: nil,
            instagramBusinessAccountId: "ig-business-id"
        )
        let sut = SettingsInstagramGraphCredentialsProvider(settings: settings)

        switch sut.validCredentials() {
        case .success:
            XCTFail("Expected missing credentials failure")
        case .failure(let error):
            guard case InstagramGraphServiceError.missingCredentials(let hasToken, let hasInstagramBusinessId) = error else {
                XCTFail("Expected missingCredentials error, got \(error)")
                return
            }
            XCTAssertFalse(hasToken)
            XCTAssertTrue(hasInstagramBusinessId)
        }
    }

    func testCredentialsProvider_whenInstagramAccountIdIsMissing_reportsHasTokenTrueAndHasIdFalse() {
        let settings = FakeConnectedInsightsSettings(
            facebookToken: "facebook-token",
            instagramBusinessAccountId: nil
        )
        let sut = SettingsInstagramGraphCredentialsProvider(settings: settings)

        switch sut.validCredentials() {
        case .success:
            XCTFail("Expected missing credentials failure")
        case .failure(let error):
            guard case InstagramGraphServiceError.missingCredentials(let hasToken, let hasInstagramBusinessId) = error else {
                XCTFail("Expected missingCredentials error, got \(error)")
                return
            }
            XCTAssertTrue(hasToken)
            XCTAssertFalse(hasInstagramBusinessId)
        }
    }

    func testCredentialsProvider_whenBothCredentialsAreNil_reportsBothFalse() {
        let settings = FakeConnectedInsightsSettings(
            facebookToken: nil,
            instagramBusinessAccountId: nil
        )
        let sut = SettingsInstagramGraphCredentialsProvider(settings: settings)

        switch sut.validCredentials() {
        case .success:
            XCTFail("Expected missing credentials failure")
        case .failure(let error):
            guard case InstagramGraphServiceError.missingCredentials(let hasToken, let hasInstagramBusinessId) = error else {
                XCTFail("Expected missingCredentials error, got \(error)")
                return
            }
            XCTAssertFalse(hasToken)
            XCTAssertFalse(hasInstagramBusinessId)
        }
    }

    func testCredentialsProvider_whenTokenIsEmptyString_treatsItAsMissing() {
        let settings = FakeConnectedInsightsSettings(
            facebookToken: "",
            instagramBusinessAccountId: "ig-business-id"
        )
        let sut = SettingsInstagramGraphCredentialsProvider(settings: settings)

        switch sut.validCredentials() {
        case .success:
            XCTFail("Expected missing credentials failure")
        case .failure(let error):
            guard case InstagramGraphServiceError.missingCredentials(let hasToken, _) = error else {
                XCTFail("Expected missingCredentials error, got \(error)")
                return
            }
            XCTAssertFalse(hasToken)
        }
    }

    func testCredentialsProvider_whenInstagramAccountIdIsEmptyString_treatsItAsMissing() {
        let settings = FakeConnectedInsightsSettings(
            facebookToken: "facebook-token",
            instagramBusinessAccountId: ""
        )
        let sut = SettingsInstagramGraphCredentialsProvider(settings: settings)

        switch sut.validCredentials() {
        case .success:
            XCTFail("Expected missing credentials failure")
        case .failure(let error):
            guard case InstagramGraphServiceError.missingCredentials(_, let hasInstagramBusinessId) = error else {
                XCTFail("Expected missingCredentials error, got \(error)")
                return
            }
            XCTAssertFalse(hasInstagramBusinessId)
        }
    }

}
