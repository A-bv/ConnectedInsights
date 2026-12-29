import XCTest
@testable import ConnectedInsights

@MainActor
final class ProfileRepositoryTests: XCTestCase {
    // MARK: - Profile Repository

    func testProfileRepository_whenProfileDataIsValid_returnsDecodedProfile() async throws {
        let response = """
        {
          "id": "1789",
          "username": "packtags.app",
          "followers_count": 1500,
          "follows_count": 200,
          "media_count": 85,
          "biography": "Organize your life",
          "media": {
            "data": [
              {
                "id": "17900000000000042",
                "media_type": "IMAGE",
                "caption": "Hello world",
                "timestamp": "2026-06-07T08:00:00+0000",
                "like_count": 42,
                "comments_count": 5
              }
            ]
          }
        }
        """.data(using: .utf8)!
        let client = FakeInstagramGraphClient(responses: [.success(response)])
        let sut = InstagramProfileRepository(
            credentialsProvider: FakeInstagramGraphCredentialsProvider(
                facebookToken: "facebook-token",
                instagramBusinessAccountId: "1789"
            ),
            endpointBuilder: InstagramGraphEndpointBuilder(apiGraphVersion: productionGraphAPIVersion),
            client: client
        )

        let profile = try await sut.loadProfileForAnalytics(mediaLimit: nil)

        XCTAssertEqual(profile.username, "packtags.app")
        XCTAssertEqual(profile.followersCount, 1500)
        XCTAssertEqual(profile.followsCount, 200)
        XCTAssertEqual(profile.biography, "Organize your life")
        let firstPost = try XCTUnwrap(profile.media?.data.first)
        XCTAssertEqual(firstPost.id, "17900000000000042")
        XCTAssertEqual(firstPost.mediaType, .image)
        XCTAssertEqual(firstPost.caption, "Hello world")
        XCTAssertEqual(firstPost.likeCount, 42)
        XCTAssertEqual(firstPost.commentsCount, 5)
        XCTAssertNotNil(firstPost.timestamp)
    }

    func testProfileRepository_whenPostCarriesInsights_decodesMetricNamesAndValues() async throws {
        let response = """
        {
          "id": "1789",
          "username": "packtags.app",
          "media": {
            "data": [
              {
                "media_type": "IMAGE",
                "caption": "Insightful post",
                "like_count": 42,
                "comments_count": 5,
                "insights": {
                  "data": [
                    { "name": "reach", "period": "lifetime", "values": [ { "value": 1234 } ] },
                    { "name": "impressions", "period": "lifetime", "values": [ { "value": 5678 } ] }
                  ]
                }
              }
            ]
          }
        }
        """.data(using: .utf8)!
        let client = FakeInstagramGraphClient(responses: [.success(response)])
        let sut = InstagramProfileRepository(
            credentialsProvider: FakeInstagramGraphCredentialsProvider(
                facebookToken: "facebook-token",
                instagramBusinessAccountId: "1789"
            ),
            endpointBuilder: InstagramGraphEndpointBuilder(apiGraphVersion: productionGraphAPIVersion),
            client: client
        )

        let profile = try await sut.loadProfileForAnalytics(mediaLimit: nil)

        let firstPost = try XCTUnwrap(profile.media?.data.first)
        let metrics = try XCTUnwrap(firstPost.insights?.data)
        XCTAssertEqual(metrics.count, 2)
        XCTAssertEqual(metrics.map(\.name), ["reach", "impressions"])
        XCTAssertEqual(metrics.first?.period, "lifetime")
        XCTAssertEqual(metrics.first?.values.first?.value, 1234)
        XCTAssertEqual(metrics.last?.values.first?.value, 5678)
    }

    func testProfileRepository_whenInsightsMetricInvalid_propagates400Error() async throws {
        let invalidMetricBody = #"{"error":{"message":"(#100) metric[1] must be one of the following values: reach, follower_count, ...","type":"OAuthException","code":100}}"#
        let failure: Result<Data, Error> = .failure(InstagramGraphServiceError.graphHTTPError(statusCode: 400, body: invalidMetricBody))
        let client = FakeInstagramGraphClient(responses: [failure])
        let sut = InstagramProfileRepository(
            credentialsProvider: FakeInstagramGraphCredentialsProvider(
                facebookToken: "facebook-token",
                instagramBusinessAccountId: "ig-business-id"
            ),
            endpointBuilder: InstagramGraphEndpointBuilder(apiGraphVersion: productionGraphAPIVersion),
            client: client
        )

        do {
            _ = try await sut.loadProfileForAnalytics(mediaLimit: nil)
            XCTFail("Expected graphHTTPError")
        } catch let error as InstagramGraphServiceError {
            guard case .graphHTTPError(let statusCode, _) = error else {
                XCTFail("Expected graphHTTPError, got \(error)")
                return
            }
            XCTAssertEqual(statusCode, 400)
        }
    }

}
