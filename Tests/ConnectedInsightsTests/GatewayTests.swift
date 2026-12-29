import XCTest
@testable import ConnectedInsights

@MainActor
final class GatewayTests: XCTestCase {
    // MARK: - Access State

    func testAccessState_whenSetupIsMissing_requiresSetup() {
        let sut = makeGateway(settings: FakeConnectedInsightsSettings(isCorrectSetup: false))

        assertNeedsSetup(sut.accessState(), .setupRequired)
    }

    func testAccessState_whenFacebookTokenIsMissing_requiresToken() {
        let settings = FakeConnectedInsightsSettings(
            isCorrectSetup: true,
            facebookToken: nil,
            instagramBusinessAccountId: "ig-business-id"
        )
        let sut = makeGateway(settings: settings)

        assertNeedsSetup(sut.accessState(), .missingFacebookToken)
    }

    func testAccessState_whenTokenProviderHasToken_isReadyWithoutStoredToken() {
        let settings = FakeConnectedInsightsSettings(
            isCorrectSetup: true,
            facebookToken: nil,
            instagramBusinessAccountId: "ig-business-id"
        )
        let sut = makeGateway(
            settings: settings,
            tokenProvider: FakeAccessTokenProvider(facebookToken: "provider-token")
        )

        switch sut.accessState() {
        case .ready:
            break
        case .needsSetup(let error):
            XCTFail("Expected ready state, got setup error: \(error)")
        }
    }

    func testAccessState_withSignedOutTokenProvider_ignoresStoredTokenAndNeedsSetup() {
        // A token provider is the only source once injected. If it is signed out (nil), an old
        // stored token must not keep the gateway ready.
        let settings = FakeConnectedInsightsSettings(
            isCorrectSetup: true,
            facebookToken: "stale-stored-token",
            instagramBusinessAccountId: "ig-business-id"
        )
        let sut = makeGateway(
            settings: settings,
            tokenProvider: FakeAccessTokenProvider(facebookToken: nil)
        )

        assertNeedsSetup(sut.accessState(), .missingFacebookToken)
    }

    func testAccessState_whenInstagramBusinessIdIsMissing_requiresInstagramBusinessId() {
        let settings = FakeConnectedInsightsSettings(
            isCorrectSetup: true,
            facebookToken: "facebook-token",
            instagramBusinessAccountId: nil
        )
        let sut = makeGateway(settings: settings)

        assertNeedsSetup(sut.accessState(), .missingInstagramBusinessAccountId)
    }

    func testAccessState_whenCredentialsAreComplete_isReady() {
        let settings = FakeConnectedInsightsSettings(
            isCorrectSetup: true,
            facebookToken: "facebook-token",
            instagramBusinessAccountId: "ig-business-id"
        )
        let sut = makeGateway(settings: settings)

        switch sut.accessState() {
        case .ready:
            break
        case .needsSetup(let error):
            XCTFail("Expected ready state, got setup error: \(error)")
        }
    }

    func testReset_clearsAllStoredCredentials() {
        let settings = FakeConnectedInsightsSettings(
            isCorrectSetup: true,
            facebookToken: "facebook-token",
            instagramBusinessAccountId: "ig-business-id"
        )
        let sut = makeGateway(settings: settings)

        XCTAssertTrue(sut.reset(), "reset should report success when the credentials are cleared.")

        XCTAssertNil(settings.facebookToken)
        XCTAssertNil(settings.instagramBusinessAccountId)
        XCTAssertFalse(settings.isCorrectSetup)
        assertNeedsSetup(sut.accessState(), .setupRequired)
    }

    func testReset_whenACredentialCannotBeRemoved_reportsFailure() {
        let settings = UndeletableConnectedInsightsSettings(
            facebookToken: "facebook-token",
            instagramBusinessAccountId: "ig-business-id"
        )
        let sut = makeGateway(settings: settings)

        XCTAssertFalse(sut.reset(), "reset must report failure when a stored credential could not be removed.")
    }

    func testReset_whenDeleteFailsButTheFollowUpReadReturnsNil_reportsFailure() {
        // The read-back trap: the delete failed, yet reading the value back returns nil, so a
        // read-back would wrongly report a clean sign-out. reset() must use the store's own answer.
        let sut = makeGateway(settings: ClearFailsReadReturnsNilSettings())

        XCTAssertFalse(sut.reset(), "A failed delete must be reported even when the follow-up read returns nil.")
    }

    func testDataCall_whenSetupIncompleteButCredentialsLinger_isRefusedBeforeReachingTheProvider() async {
        // The leak this guards: a setup that failed partway, or a reset whose Keychain delete was
        // refused, leaves the token and account id stored while isCorrectSetup is false. A data call
        // must agree with accessState and refuse, rather than serve data for the stale account.
        let settings = FakeConnectedInsightsSettings(
            isCorrectSetup: false,
            facebookToken: "stale-token",
            instagramBusinessAccountId: "stale-ig-id"
        )
        let profile = try! JSONDecoder.instagram().decode(
            Profile.self,
            from: #"{"id":"1","username":"stale"}"#.data(using: .utf8)!
        )
        let discovery = FakeDiscoveryProvider(result: .success(profile))
        let sut = ConnectedInsightsGateway(
            settings: settings,
            hashtagProvider: FakeHashtagProvider(),
            profileProvider: FakeProfileProvider(),
            discoveryProvider: discovery
        )

        do {
            _ = try await sut.businessDiscovery(account: "@whoever")
            XCTFail("A data call must be refused while setup is incomplete")
        } catch let error as ConnectedInsightsError {
            XCTAssertEqual(error, .setupRequired)
        } catch {
            XCTFail("Expected ConnectedInsightsError.setupRequired, got \(error)")
        }
        XCTAssertNil(discovery.requestedAccount, "The provider must not be reached while setup is incomplete.")
    }

    // MARK: - Setup

    private let meAccountsResponse = """
    {
      "data": [
        {
          "id": "page-id",
          "name": "PackTags",
          "instagram_business_account": { "id": "ig-business-id", "username": "packtags" }
        }
      ]
    }
    """.data(using: .utf8)!

    /// Regression test: setup() must persist the token it was handed.
    /// Version 3.0.0 stored only the business id, so accessState() returned
    /// missingFacebookToken right after a successful login — an endless
    /// login loop in the app.
    func testSetup_onSuccess_persistsCredentialsAndBecomesReady() async throws {
        let settings = FakeConnectedInsightsSettings(isCorrectSetup: false)
        let resolver = InstagramGraphAccountResolver(
            client: FakeInstagramGraphClient(responses: [.success(meAccountsResponse)])
        )
        let sut = ConnectedInsightsGateway(
            settings: settings,
            hashtagProvider: FakeHashtagProvider(),
            profileProvider: FakeProfileProvider(),
            discoveryProvider: FakeDiscoveryProvider(),
            accountResolver: resolver
        )

        try await sut.setup(facebookToken: "fresh-token")

        XCTAssertEqual(settings.facebookToken, "fresh-token")
        XCTAssertEqual(settings.instagramBusinessAccountId, "ig-business-id")
        XCTAssertTrue(settings.isCorrectSetup)
        switch sut.accessState() {
        case .ready:
            break
        case .needsSetup(let error):
            XCTFail("Setup must leave the gateway ready without an external token provider — got \(error)")
        }
    }

    func testSetup_onResolutionFailure_marksSetupIncorrectAndThrows() async {
        let settings = FakeConnectedInsightsSettings(isCorrectSetup: true)
        let resolver = InstagramGraphAccountResolver(
            client: FakeInstagramGraphClient(responses: [.failure(InstagramGraphServiceError.instagramAccountNotFound)])
        )
        let sut = ConnectedInsightsGateway(
            settings: settings,
            hashtagProvider: FakeHashtagProvider(),
            profileProvider: FakeProfileProvider(),
            discoveryProvider: FakeDiscoveryProvider(),
            accountResolver: resolver
        )

        do {
            try await sut.setup(facebookToken: "fresh-token")
            XCTFail("Expected setup to throw")
        } catch {
            XCTAssertFalse(settings.isCorrectSetup)
        }
    }

    // MARK: - Gateway Setup

    func testGatewaySetup_withTokenProvider_storesAccountButNotTheToken() async throws {
        // When a token provider is injected it owns the token, so setup must store the resolved
        // account id but must not write the token into this package's settings.
        let response = """
        {
          "data": [
            {
              "id": "page-id",
              "instagram_business_account": {
                "id": "ig-business-id"
              }
            }
          ]
        }
        """.data(using: .utf8)!
        let settings = FakeConnectedInsightsSettings()
        let client = FakeInstagramGraphClient(responses: [.success(response)])
        let sut = ConnectedInsightsGateway(
            settings: settings,
            tokenProvider: FakeAccessTokenProvider(facebookToken: "provider-token"),
            hashtagProvider: FakeHashtagProvider(),
            profileProvider: FakeProfileProvider(),
            discoveryProvider: FakeDiscoveryProvider(),
            accountResolver: InstagramGraphAccountResolver(apiGraphVersion: productionGraphAPIVersion, client: client)
        )

        try await sut.setup(facebookToken: "setup-token")

        XCTAssertNil(settings.facebookToken, "The token provider owns the token; setup must not persist it.")
        XCTAssertEqual(settings.instagramBusinessAccountId, "ig-business-id")
        XCTAssertTrue(settings.isCorrectSetup)
    }

    func testGatewaySetup_withTokenProvider_clearsAPreviouslyStoredToken() async throws {
        // A token stored by an earlier run (before a provider was injected) must be cleared at setup,
        // so it can never be used once the provider owns the token.
        let response = """
        {
          "data": [
            { "id": "page-id", "instagram_business_account": { "id": "ig-business-id" } }
          ]
        }
        """.data(using: .utf8)!
        let settings = FakeConnectedInsightsSettings(facebookToken: "old-stored-token")
        let client = FakeInstagramGraphClient(responses: [.success(response)])
        let sut = ConnectedInsightsGateway(
            settings: settings,
            tokenProvider: FakeAccessTokenProvider(facebookToken: "provider-token"),
            hashtagProvider: FakeHashtagProvider(),
            profileProvider: FakeProfileProvider(),
            discoveryProvider: FakeDiscoveryProvider(),
            accountResolver: InstagramGraphAccountResolver(apiGraphVersion: productionGraphAPIVersion, client: client)
        )

        try await sut.setup(facebookToken: "setup-token")

        XCTAssertNil(settings.facebookToken, "Setup must clear a previously stored token when a provider is injected.")
    }

    func testGatewaySetup_whenKeychainWriteIsRejected_throwsAndStaysNotReady() async throws {
        // Account resolution succeeds but the Keychain refuses the write. Setup must surface the
        // failure and leave the gateway not ready, rather than reporting ready with nothing stored.
        let response = """
        {
          "data": [
            {
              "id": "page-id",
              "instagram_business_account": { "id": "ig-business-id" }
            }
          ]
        }
        """.data(using: .utf8)!
        let settings = KeychainConnectedInsightsSettings(
            defaults: UserDefaults(suiteName: "ci-test-\(UUID().uuidString)")!,
            keychain: FakeKeychainStore(failWrites: true)
        )
        let client = FakeInstagramGraphClient(responses: [.success(response)])
        let sut = ConnectedInsightsGateway(
            settings: settings,
            hashtagProvider: FakeHashtagProvider(),
            profileProvider: FakeProfileProvider(),
            discoveryProvider: FakeDiscoveryProvider(),
            accountResolver: InstagramGraphAccountResolver(apiGraphVersion: productionGraphAPIVersion, client: client)
        )

        do {
            try await sut.setup(facebookToken: "setup-token")
            XCTFail("Expected setup to throw when the Keychain write is rejected")
        } catch let error as InstagramGraphServiceError {
            guard case .missingCredentials = error else {
                XCTFail("Expected missingCredentials, got \(error)")
                return
            }
        }

        XCTAssertFalse(settings.isCorrectSetup)
        if case .ready = sut.accessState() {
            XCTFail("Gateway must not report ready after a rejected Keychain write")
        }
    }

    func testGatewaySetup_whenAccountResolutionFails_doesNotPersistCredentials() async throws {
        let settings = FakeConnectedInsightsSettings()
        let client = FakeInstagramGraphClient(responses: [.failure(InstagramGraphServiceError.instagramAccountNotFound)])
        let sut = ConnectedInsightsGateway(
            settings: settings,
            tokenProvider: FakeAccessTokenProvider(facebookToken: "provider-token"),
            hashtagProvider: FakeHashtagProvider(),
            profileProvider: FakeProfileProvider(),
            discoveryProvider: FakeDiscoveryProvider(),
            accountResolver: InstagramGraphAccountResolver(apiGraphVersion: productionGraphAPIVersion, client: client)
        )

        do {
            try await sut.setup(facebookToken: "setup-token")
            XCTFail("Expected instagramAccountNotFound error")
        } catch let error as InstagramGraphServiceError {
            guard case .instagramAccountNotFound = error else {
                XCTFail("Expected instagramAccountNotFound, got \(error)")
                return
            }
        }

        XCTAssertNil(settings.facebookToken)
        XCTAssertNil(settings.instagramBusinessAccountId)
        XCTAssertFalse(settings.isCorrectSetup)
    }

    // MARK: - Gateway Business Discovery

    func testGateway_businessDiscovery_delegatesToProviderWithGivenAccount() async throws {
        let profile = try JSONDecoder.instagram().decode(
            Profile.self,
            from: #"{"id":"123","username":"natgeo"}"#.data(using: .utf8)!
        )
        let provider = FakeDiscoveryProvider(result: .success(profile))
        let sut = ConnectedInsightsGateway(
            settings: FakeConnectedInsightsSettings(isCorrectSetup: true, facebookToken: "t", instagramBusinessAccountId: "1789"),
            hashtagProvider: FakeHashtagProvider(),
            profileProvider: FakeProfileProvider(),
            discoveryProvider: provider
        )

        let result = try await sut.businessDiscovery(account: "@natgeo")

        XCTAssertEqual(result.username, "natgeo")
        XCTAssertEqual(provider.requestedAccount, "@natgeo")
    }

    // MARK: - Helpers

    private func makeGateway(
        settings: any ConnectedInsightsSettingsProtocol,
        tokenProvider: (any InstagramGraphAccessTokenProviding)? = nil
    ) -> ConnectedInsightsGateway {
        ConnectedInsightsGateway(
            settings: settings,
            tokenProvider: tokenProvider,
            hashtagProvider: FakeHashtagProvider(),
            profileProvider: FakeProfileProvider(),
            discoveryProvider: FakeDiscoveryProvider()
        )
    }

    private func assertNeedsSetup(
        _ state: ConnectedInsightsAccessState,
        _ expectedError: ConnectedInsightsError,
        file: StaticString = #filePath,
        line: UInt = #line
    ) {
        switch state {
        case .ready:
            XCTFail("Expected needsSetup state", file: file, line: line)
        case .needsSetup(let error):
            XCTAssertEqual(error.errorDescription, expectedError.errorDescription, file: file, line: line)
        }
    }
}
