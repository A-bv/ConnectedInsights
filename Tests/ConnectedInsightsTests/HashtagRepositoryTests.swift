import XCTest
@testable import ConnectedInsights

@MainActor
final class HashtagRepositoryTests: XCTestCase {
    // MARK: - Hashtag Repository

    func testHashtagRepository_whenCredentialsAreMissing_doesNotCallGraphClient() async throws {
        let client = FakeInstagramGraphClient()
        let sut = InstagramHashtagRepository(
            credentialsProvider: FakeInstagramGraphCredentialsProvider(
                facebookToken: nil,
                instagramBusinessAccountId: "ig-business-id"
            ),
            endpointBuilder: InstagramGraphEndpointBuilder(apiGraphVersion: productionGraphAPIVersion),
            client: client
        )

        do {
            _ = try await sut.searchHashtag(searchedHashtag: "travel")
            XCTFail("Expected missing credentials failure")
        } catch let error as InstagramGraphServiceError {
            guard case .missingCredentials(let hasToken, let hasInstagramBusinessId) = error else {
                XCTFail("Expected missingCredentials error, got \(error)")
                return
            }
            XCTAssertFalse(hasToken)
            XCTAssertTrue(hasInstagramBusinessId)
        }

        XCTAssertTrue(client.requestedURLs.isEmpty)
    }

    func testHashtagRepository_fetchesHashtagMediaWithGraphClient() async throws {
        let client = FakeInstagramGraphClient(responses: [
            .success(#"{"data":[{"id":"17841562498105353"}]}"#.data(using: .utf8)!),
            .success(#"{"data":[{"id":"17900000000000001","media_type":"IMAGE","caption":"Hello","timestamp":"2026-06-07T08:00:00+0000","media_url":"https://example.com/image.jpg","comments_count":3,"like_count":9}]}"#.data(using: .utf8)!)
        ])
        let sut = InstagramHashtagRepository(
            credentialsProvider: FakeInstagramGraphCredentialsProvider(
                facebookToken: "facebook-token",
                instagramBusinessAccountId: "ig-business-id"
            ),
            endpointBuilder: InstagramGraphEndpointBuilder(apiGraphVersion: productionGraphAPIVersion),
            client: client
        )

        let posts = try await sut.searchHashtag(searchedHashtag: "travel")

        XCTAssertEqual(client.requestedURLs.count, 2)
        XCTAssertTrue(client.requestedURLs[0].contains("ig_hashtag_search"))
        XCTAssertTrue(client.requestedURLs[1].contains("17841562498105353/top_media"))
        let firstPost = try XCTUnwrap(posts.first)
        XCTAssertEqual(firstPost.id, "17900000000000001")
        XCTAssertEqual(firstPost.caption, "Hello")
        XCTAssertEqual(firstPost.commentsCount, 3)
        XCTAssertEqual(firstPost.likeCount, 9)
        XCTAssertEqual(firstPost.mediaType, .image)
        XCTAssertNotNil(firstPost.timestamp)
        let mediaUrl = try XCTUnwrap(firstPost.mediaUrl)
        XCTAssertEqual(mediaUrl.absoluteString, "https://example.com/image.jpg")
    }

    func testHashtagRepository_defaultsToTwentyFiveMediaPerSearch() async throws {
        let client = FakeInstagramGraphClient(responses: [
            .success(#"{"data":[{"id":"17841562498105353"}]}"#.data(using: .utf8)!),
            .success(#"{"data":[]}"#.data(using: .utf8)!)
        ])
        let sut = InstagramHashtagRepository(
            credentialsProvider: FakeInstagramGraphCredentialsProvider(
                facebookToken: "facebook-token",
                instagramBusinessAccountId: "ig-business-id"
            ),
            endpointBuilder: InstagramGraphEndpointBuilder(apiGraphVersion: productionGraphAPIVersion),
            client: client
        )

        _ = try await sut.searchHashtag(searchedHashtag: "travel")

        XCTAssertEqual(client.requestedURLs.count, 2)
        XCTAssertTrue(client.requestedURLs[1].contains("limit=25"))
    }

    func testHashtagRepository_threadsCustomMediaLimitToTopMedia() async throws {
        let client = FakeInstagramGraphClient(responses: [
            .success(#"{"data":[{"id":"17841562498105353"}]}"#.data(using: .utf8)!),
            .success(#"{"data":[]}"#.data(using: .utf8)!)
        ])
        let sut = InstagramHashtagRepository(
            credentialsProvider: FakeInstagramGraphCredentialsProvider(
                facebookToken: "facebook-token",
                instagramBusinessAccountId: "ig-business-id"
            ),
            endpointBuilder: InstagramGraphEndpointBuilder(apiGraphVersion: productionGraphAPIVersion),
            client: client
        )

        _ = try await sut.searchHashtag(searchedHashtag: "travel", mediaLimit: 40)

        XCTAssertEqual(client.requestedURLs.count, 2)
        XCTAssertTrue(client.requestedURLs[1].contains("limit=40"))
    }

    func testGateway_searchHashtagWithoutLimit_requestsTwentyFiveTopMedia() async throws {
        // The default the app relies on lives in the ConnectedInsightsGatewayProtocol extension,
        // which is a separate 25 from InstagramHashtagRepository's own default. Exercise the public
        // no-argument overload end to end and assert the top_media request carries limit=25, so the
        // two defaults cannot drift apart unnoticed.
        let client = FakeInstagramGraphClient(responses: [
            .success(#"{"data":[{"id":"17841562498105353"}]}"#.data(using: .utf8)!),
            .success(#"{"data":[]}"#.data(using: .utf8)!)
        ])
        let repository = InstagramHashtagRepository(
            credentialsProvider: FakeInstagramGraphCredentialsProvider(
                facebookToken: "facebook-token",
                instagramBusinessAccountId: "ig-business-id"
            ),
            endpointBuilder: InstagramGraphEndpointBuilder(apiGraphVersion: productionGraphAPIVersion),
            client: client
        )
        let sut = ConnectedInsightsGateway(
            settings: FakeConnectedInsightsSettings(
                isCorrectSetup: true,
                facebookToken: "facebook-token",
                instagramBusinessAccountId: "ig-business-id"
            ),
            hashtagProvider: repository,
            profileProvider: FakeProfileProvider(),
            discoveryProvider: FakeDiscoveryProvider()
        )

        _ = try await sut.searchHashtag(searchedHashtag: "travel")

        XCTAssertEqual(client.requestedURLs.count, 2)
        XCTAssertTrue(client.requestedURLs[1].contains("limit=25"))
    }

    func testHashtagRepository_whenHashtagNotFound_returnsEmptyResultWithoutError() async throws {
        // The hashtag search decodes fine but matches nothing — that's "no results", not an
        // error, so no media lookup follows and an empty list is returned.
        let client = FakeInstagramGraphClient(responses: [
            .success(#"{"data":[]}"#.data(using: .utf8)!)
        ])
        let sut = InstagramHashtagRepository(
            credentialsProvider: FakeInstagramGraphCredentialsProvider(
                facebookToken: "facebook-token",
                instagramBusinessAccountId: "ig-business-id"
            ),
            endpointBuilder: InstagramGraphEndpointBuilder(apiGraphVersion: productionGraphAPIVersion),
            client: client
        )

        let posts = try await sut.searchHashtag(searchedHashtag: "nonexistenthashtag")

        XCTAssertTrue(posts.isEmpty)
        XCTAssertEqual(client.requestedURLs.count, 1)
        XCTAssertTrue(client.requestedURLs[0].contains("ig_hashtag_search"))
    }

    func testHashtagRepository_withBlankHashtag_returnsEmptyWithoutRequest() async throws {
        let client = FakeInstagramGraphClient()
        let sut = InstagramHashtagRepository(
            credentialsProvider: FakeInstagramGraphCredentialsProvider(
                facebookToken: "facebook-token",
                instagramBusinessAccountId: "ig-business-id"
            ),
            endpointBuilder: InstagramGraphEndpointBuilder(apiGraphVersion: productionGraphAPIVersion),
            client: client
        )

        let posts = try await sut.searchHashtag(searchedHashtag: "  #  ")

        XCTAssertTrue(posts.isEmpty)
        XCTAssertTrue(client.requestedURLs.isEmpty, "A blank hashtag must not hit the network.")
    }

    func testHashtagRepository_trimsHashtagAndDropsLeadingHash() async throws {
        let client = FakeInstagramGraphClient(responses: [
            .success(#"{"data":[]}"#.data(using: .utf8)!)
        ])
        let sut = InstagramHashtagRepository(
            credentialsProvider: FakeInstagramGraphCredentialsProvider(
                facebookToken: "facebook-token",
                instagramBusinessAccountId: "ig-business-id"
            ),
            endpointBuilder: InstagramGraphEndpointBuilder(apiGraphVersion: productionGraphAPIVersion),
            client: client
        )

        _ = try await sut.searchHashtag(searchedHashtag: "  #travel ")

        XCTAssertEqual(client.requestedURLs.count, 1)
        XCTAssertTrue(client.requestedURLs[0].contains("q=travel"))
        XCTAssertFalse(client.requestedURLs[0].contains("%23"), "The leading # must be dropped, not encoded.")
    }

    func testHashtagRepository_whenSearchResponseIsMalformed_throwsDecodingFailedNamingTheType() async throws {
        // A malformed hashtag-search body must surface as the documented InstagramGraphServiceError
        // naming the failing type and coding path, not as a raw DecodingError.
        let client = FakeInstagramGraphClient(responses: [
            .success(#"{"data":[{"id":12345}]}"#.data(using: .utf8)!)
        ])
        let sut = InstagramHashtagRepository(
            credentialsProvider: FakeInstagramGraphCredentialsProvider(
                facebookToken: "facebook-token",
                instagramBusinessAccountId: "ig-business-id"
            ),
            endpointBuilder: InstagramGraphEndpointBuilder(apiGraphVersion: productionGraphAPIVersion),
            client: client
        )

        do {
            _ = try await sut.searchHashtag(searchedHashtag: "travel")
            XCTFail("Expected decodingFailed")
        } catch let error as InstagramGraphServiceError {
            guard case .decodingFailed(let type, let body) = error else {
                XCTFail("Expected decodingFailed, got \(error)")
                return
            }
            XCTAssertEqual(type, "HashtagIdResponse")
            XCTAssertTrue(body.contains("id"), "The failure body should name the failing coding path, got: \(body)")
        }
    }

    func testHashtagRepository_whenTopMediaReturns500_propagatesError() async throws {
        let reduceDataError: Result<Data, Error> = .failure(InstagramGraphServiceError.graphHTTPError(
            statusCode: 500,
            body: #"{"error":{"code":1,"message":"Please reduce the amount of data you're asking for, then retry your request"}}"#
        ))
        let client = FakeInstagramGraphClient(responses: [
            .success(#"{"data":[{"id":"17843819167049166"}]}"#.data(using: .utf8)!),
            reduceDataError
        ])
        let sut = InstagramHashtagRepository(
            credentialsProvider: FakeInstagramGraphCredentialsProvider(
                facebookToken: "facebook-token",
                instagramBusinessAccountId: "ig-business-id"
            ),
            endpointBuilder: InstagramGraphEndpointBuilder(apiGraphVersion: productionGraphAPIVersion),
            client: client
        )

        do {
            _ = try await sut.searchHashtag(searchedHashtag: "travel")
            XCTFail("Expected graphHTTPError")
        } catch let error as InstagramGraphServiceError {
            guard case .graphHTTPError(let statusCode, _) = error else {
                XCTFail("Expected graphHTTPError, got \(error)")
                return
            }
            XCTAssertEqual(statusCode, 500)
        }
    }

    func testHashtagRepository_whenClientThrowsNetworkError_propagatesNetworkError() async throws {
        let client = FakeInstagramGraphClient(responses: [
            .failure(InstagramGraphServiceError.networkError(URLError(.notConnectedToInternet)))
        ])
        let sut = InstagramHashtagRepository(
            credentialsProvider: FakeInstagramGraphCredentialsProvider(
                facebookToken: "facebook-token",
                instagramBusinessAccountId: "ig-business-id"
            ),
            endpointBuilder: InstagramGraphEndpointBuilder(apiGraphVersion: productionGraphAPIVersion),
            client: client
        )

        do {
            _ = try await sut.searchHashtag(searchedHashtag: "travel")
            XCTFail("Expected networkError")
        } catch let error as InstagramGraphServiceError {
            guard case .networkError = error else {
                XCTFail("Expected networkError, got \(error)")
                return
            }
        }
    }

    func testHashtagRepository_whenClientReturnsEmptyResponse_propagatesEmptyResponseError() async throws {
        let client = FakeInstagramGraphClient(responses: [
            .failure(InstagramGraphServiceError.emptyResponse)
        ])
        let sut = InstagramHashtagRepository(
            credentialsProvider: FakeInstagramGraphCredentialsProvider(
                facebookToken: "facebook-token",
                instagramBusinessAccountId: "ig-business-id"
            ),
            endpointBuilder: InstagramGraphEndpointBuilder(apiGraphVersion: productionGraphAPIVersion),
            client: client
        )

        do {
            _ = try await sut.searchHashtag(searchedHashtag: "travel")
            XCTFail("Expected emptyResponse error")
        } catch let error as InstagramGraphServiceError {
            guard case .emptyResponse = error else {
                XCTFail("Expected emptyResponse, got \(error)")
                return
            }
        }
    }

}
