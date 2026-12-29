import XCTest
@testable import ConnectedInsights

@MainActor
final class BusinessDiscoveryRepositoryTests: XCTestCase {
    // MARK: - Business Discovery Repository

    private func makeDiscoveryRepository(
        client: FakeInstagramGraphClient,
        facebookToken: String? = "facebook-token",
        instagramBusinessAccountId: String? = "1789"
    ) -> InstagramBusinessDiscoveryRepository {
        InstagramBusinessDiscoveryRepository(
            credentialsProvider: FakeInstagramGraphCredentialsProvider(
                facebookToken: facebookToken,
                instagramBusinessAccountId: instagramBusinessAccountId
            ),
            endpointBuilder: InstagramGraphEndpointBuilder(apiGraphVersion: productionGraphAPIVersion),
            client: client
        )
    }

    func testBusinessDiscoveryRepository_decodesDiscoveredProfile() async throws {
        let response = #"{"business_discovery":{"id":"123","username":"natgeo","followers_count":275000000,"media":{"data":[{"id":"17900000000000123","media_type":"IMAGE","caption":"Wildlife","like_count":42}]}},"id":"self"}"#.data(using: .utf8)!
        let client = FakeInstagramGraphClient(responses: [.success(response)])
        let sut = makeDiscoveryRepository(client: client)

        let profile = try await sut.businessDiscovery(account: "@natgeo")

        XCTAssertEqual(profile.username, "natgeo")
        XCTAssertEqual(profile.followersCount, 275_000_000)
        XCTAssertEqual(profile.media?.data.first?.id, "17900000000000123")
        XCTAssertEqual(profile.media?.data.first?.caption, "Wildlife")
        XCTAssertEqual(client.requestedURLs.count, 1)
        XCTAssertTrue(client.requestedURLs[0].contains("business_discovery.username(natgeo)"))
    }

    func testBusinessDiscoveryRepository_whenNoDiscoveryObject_throwsAccountNotFound() async {
        let client = FakeInstagramGraphClient(responses: [.success(#"{"id":"self"}"#.data(using: .utf8)!)])
        let sut = makeDiscoveryRepository(client: client)

        do {
            _ = try await sut.businessDiscovery(account: "ghosted")
            XCTFail("Expected instagramAccountNotFound")
        } catch let error as InstagramGraphServiceError {
            guard case .instagramAccountNotFound = error else {
                return XCTFail("Expected instagramAccountNotFound, got \(error)")
            }
        } catch {
            XCTFail("Unexpected error \(error)")
        }
    }

    func testBusinessDiscoveryRepository_whenUsernameInvalid_throwsWithoutCallingClient() async {
        let client = FakeInstagramGraphClient()
        let sut = makeDiscoveryRepository(client: client)

        do {
            _ = try await sut.businessDiscovery(account: "bad handle)&x")
            XCTFail("Expected invalidAccountUsername")
        } catch let error as InstagramGraphServiceError {
            guard case .invalidAccountUsername = error else {
                return XCTFail("Expected invalidAccountUsername, got \(error)")
            }
        } catch {
            XCTFail("Unexpected error \(error)")
        }
        XCTAssertTrue(client.requestedURLs.isEmpty)
    }

    func testBusinessDiscoveryRepository_whenCredentialsMissing_throwsWithoutCallingClient() async {
        let client = FakeInstagramGraphClient()
        let sut = makeDiscoveryRepository(client: client, facebookToken: nil)

        do {
            _ = try await sut.businessDiscovery(account: "natgeo")
            XCTFail("Expected missingCredentials")
        } catch let error as InstagramGraphServiceError {
            guard case .missingCredentials = error else {
                return XCTFail("Expected missingCredentials, got \(error)")
            }
        } catch {
            XCTFail("Unexpected error \(error)")
        }
        XCTAssertTrue(client.requestedURLs.isEmpty)
    }

}
