import XCTest
@testable import ConnectedInsights

@MainActor
final class AccountResolverTests: XCTestCase {
    // MARK: - Account Resolver

    func testAccountResolver_resolvesFirstPageWithInstagramAccount() async throws {
        let response = """
        {
          "data": [
            { "id": "page-without-instagram", "name": "No Instagram" },
            {
              "id": "page-id",
              "name": "PackTags",
              "instagram_business_account": {
                "id": "ig-business-id",
                "username": "packtags"
              }
            }
          ]
        }
        """.data(using: .utf8)!
        let client = FakeInstagramGraphClient(responses: [.success(response)])
        let sut = InstagramGraphAccountResolver(apiGraphVersion: productionGraphAPIVersion, client: client)

        let account = try await sut.resolveAccount(facebookToken: "facebook-token")

        XCTAssertEqual(account.facebookPageId, "page-id")
        XCTAssertEqual(account.facebookPageName, "PackTags")
        XCTAssertEqual(account.instagramBusinessAccountId, "ig-business-id")
        XCTAssertEqual(account.instagramUsername, "packtags")
        XCTAssertEqual(client.requestedURLs.count, 1)
        XCTAssertTrue(client.requestedURLs[0].contains("/\(productionGraphAPIVersion)/me/accounts"))
        XCTAssertTrue(client.requestedURLs[0].contains("access_token=facebook-token"))
        XCTAssertTrue(client.requestedURLs[0].contains("limit=100"), "Resolver should request up to 100 Pages.")
    }

    func testAccountResolver_whenResponseIsMalformed_throwsDecodingFailedNamingTheType() async throws {
        // A malformed /me/accounts body must surface as the shared decodingFailed error naming the
        // type, not a raw DecodingError.
        let response = #"{"data":[{"id":123}]}"#.data(using: .utf8)!
        let client = FakeInstagramGraphClient(responses: [.success(response)])
        let sut = InstagramGraphAccountResolver(apiGraphVersion: productionGraphAPIVersion, client: client)

        do {
            _ = try await sut.resolveAccount(facebookToken: "facebook-token")
            XCTFail("Expected decodingFailed")
        } catch let error as InstagramGraphServiceError {
            guard case .decodingFailed(let type, let body) = error else {
                XCTFail("Expected decodingFailed, got \(error)")
                return
            }
            XCTAssertEqual(type, "InstagramGraphMeAccountsResponse")
            // The body must name the failing coding path, which the old code did not report.
            XCTAssertTrue(body.contains("type mismatch"), "body should name the failing reason: \(body)")
            XCTAssertTrue(body.contains("id"), "body should name the failing key: \(body)")
        }
    }

    func testAccountResolver_whenNoPageHasInstagramAccount_throwsInstagramAccountNotFound() async throws {
        let response = """
        {
          "data": [
            { "id": "page-id", "name": "No Instagram" }
          ]
        }
        """.data(using: .utf8)!
        let client = FakeInstagramGraphClient(responses: [.success(response)])
        let sut = InstagramGraphAccountResolver(apiGraphVersion: productionGraphAPIVersion, client: client)

        do {
            _ = try await sut.resolveAccount(facebookToken: "facebook-token")
            XCTFail("Expected instagramAccountNotFound error")
        } catch let error as InstagramGraphServiceError {
            guard case .instagramAccountNotFound = error else {
                XCTFail("Expected instagramAccountNotFound error, got \(error)")
                return
            }
        }
    }

}
