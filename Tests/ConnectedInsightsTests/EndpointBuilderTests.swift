import XCTest
@testable import ConnectedInsights

@MainActor
final class EndpointBuilderTests: XCTestCase {
    // MARK: - Endpoint Builder

    func testEndpointBuilder_buildsEncodedHashtagSearchURL() throws {
        let sut = InstagramGraphEndpointBuilder(apiGraphVersion: productionGraphAPIVersion)
        let credentials = InstagramGraphCredentials(
            facebookToken: "token value",
            instagramBusinessAccountId: "1789"
        )

        let url = try XCTUnwrap(sut.hashtagSearchURL(
            searchedHashtag: "summer tag",
            credentials: credentials
        ))

        XCTAssertTrue(url.contains("https://graph.facebook.com/\(productionGraphAPIVersion)/ig_hashtag_search"))
        XCTAssertTrue(url.contains("user_id=1789"))
        XCTAssertTrue(url.contains("q=summer%20tag"))
        XCTAssertTrue(url.contains("access_token=token%20value"))
    }

    func testEndpointBuilder_hashtagSearchURL_encodesInjectionCharactersInQuery() throws {
        let sut = InstagramGraphEndpointBuilder(apiGraphVersion: productionGraphAPIVersion)
        let credentials = InstagramGraphCredentials(
            facebookToken: "facebook-token",
            instagramBusinessAccountId: "1789"
        )

        // A hashtag carrying query-control characters must stay inside the `q` value and
        // never inject extra parameters such as access_token.
        let url = try XCTUnwrap(sut.hashtagSearchURL(
            searchedHashtag: "travel&access_token=attacker+x",
            credentials: credentials
        ))

        XCTAssertTrue(url.contains("q=travel%26access_token%3Dattacker%2Bx"))
        XCTAssertTrue(url.contains("access_token=facebook-token"))
        XCTAssertFalse(url.contains("access_token=attacker"))
    }

    func testEndpointBuilder_hashtagMediaURL_requestsOnlyTheExpectedFields() throws {
        let sut = InstagramGraphEndpointBuilder(apiGraphVersion: productionGraphAPIVersion)
        let credentials = InstagramGraphCredentials(
            facebookToken: "facebook-token",
            instagramBusinessAccountId: "1789"
        )

        let url = try XCTUnwrap(sut.hashtagMediaSearchURL(
            hashtagID: "17843819167049166",
            mediaLimit: 25,
            credentials: credentials
        ))

        XCTAssertTrue(url.contains("17843819167049166/top_media"))
        // The exact field list, so a stray or removed field is caught, not just presence.
        let expectedFields = "fields=caption%2Ccomments_count%2Clike_count%2Cmedia_type%2Cmedia_url%2Ctimestamp%2Cid"
        XCTAssertTrue(url.contains(expectedFields), "hashtag top_media field list changed: \(url)")
        XCTAssertTrue(url.contains("user_id=1789"))
        // media_product_type is not a valid top_media field in the production Graph API version.
        XCTAssertFalse(url.contains("media_product_type"))
    }

    func testEndpointBuilder_hashtagMediaURL_carriesRequestedLimit() throws {
        let sut = InstagramGraphEndpointBuilder(apiGraphVersion: productionGraphAPIVersion)
        let credentials = InstagramGraphCredentials(
            facebookToken: "facebook-token",
            instagramBusinessAccountId: "1789"
        )

        let url = try XCTUnwrap(sut.hashtagMediaSearchURL(
            hashtagID: "17843819167049166",
            mediaLimit: 25,
            credentials: credentials
        ))

        XCTAssertTrue(url.contains("limit=25"))
    }

    func testEndpointBuilder_hashtagMediaURL_keepsLimitWithinGraphRange() throws {
        let sut = InstagramGraphEndpointBuilder(apiGraphVersion: productionGraphAPIVersion)
        let credentials = InstagramGraphCredentials(
            facebookToken: "facebook-token",
            instagramBusinessAccountId: "1789"
        )

        // top_media accepts at most 50 per page and at least 1; out-of-range values are held there.
        let tooHigh = try XCTUnwrap(sut.hashtagMediaSearchURL(
            hashtagID: "1", mediaLimit: 100, credentials: credentials
        ))
        XCTAssertTrue(tooHigh.contains("limit=50"))

        let tooLow = try XCTUnwrap(sut.hashtagMediaSearchURL(
            hashtagID: "1", mediaLimit: 0, credentials: credentials
        ))
        XCTAssertTrue(tooLow.contains("limit=1"))
    }

    func testEndpointBuilder_analyticsProfileURL_requestsOnlyTheExpectedFields() throws {
        let sut = InstagramGraphEndpointBuilder(apiGraphVersion: productionGraphAPIVersion)
        let credentials = InstagramGraphCredentials(
            facebookToken: "facebook-token",
            instagramBusinessAccountId: "1789"
        )

        let url = try XCTUnwrap(sut.analyticsProfileURL(
            mediaLimit: 7,
            credentials: credentials
        ))

        XCTAssertTrue(url.contains("https://graph.facebook.com/\(productionGraphAPIVersion)/1789?fields="))
        XCTAssertTrue(url.contains("access_token=facebook-token"))
        // The exact media field list, so a stray or removed field is caught. The post's own
        // comments are not requested; only the count and whether comments are enabled.
        let expectedMediaEdge = "media.limit(7)%7B"
            + "id%2Cmedia_type%2Ccaption%2Ctimestamp%2Cmedia_url%2Ccomments_count%2C"
            + "is_comment_enabled%2Cusername%2Clike_count%2C"
            + "insights.metric(reach%2Cviews%2Ctotal_interactions)%7D"
        XCTAssertTrue(url.contains(expectedMediaEdge), "media edge field list changed: \(url)")
        // The standalone "comments" field (other people's comments) must not be requested.
        XCTAssertFalse(url.contains("%2Ccomments%2C"))
        XCTAssertFalse(url.contains("checkType=FULL"))
        XCTAssertFalse(url.contains("profile_views"))
        XCTAssertFalse(url.contains("media_product_type"))
    }

    func testEndpointBuilder_analyticsProfileURL_whenMediaLimitIsNil_usesDefaultMediaEdge() throws {
        let sut = InstagramGraphEndpointBuilder(apiGraphVersion: productionGraphAPIVersion)
        let credentials = InstagramGraphCredentials(
            facebookToken: "facebook-token",
            instagramBusinessAccountId: "1789"
        )

        let url = try XCTUnwrap(sut.analyticsProfileURL(
            mediaLimit: nil,
            credentials: credentials
        ))

        XCTAssertTrue(url.contains("media%7B"))
        XCTAssertFalse(url.contains("media.limit("))
        XCTAssertTrue(url.contains("caption"))
        XCTAssertTrue(url.contains("insights.metric(reach%2Cviews%2Ctotal_interactions)"))
    }

    func testEndpointBuilder_analyticsProfileURL_clampsTheMediaLimit() throws {
        let sut = InstagramGraphEndpointBuilder(apiGraphVersion: productionGraphAPIVersion)
        let credentials = InstagramGraphCredentials(
            facebookToken: "facebook-token",
            instagramBusinessAccountId: "1789"
        )

        let low = try XCTUnwrap(sut.analyticsProfileURL(mediaLimit: 0, credentials: credentials))
        XCTAssertTrue(low.contains("media.limit(1)"), "A zero limit should clamp up to 1.")

        let high = try XCTUnwrap(sut.analyticsProfileURL(mediaLimit: 500, credentials: credentials))
        XCTAssertTrue(high.contains("media.limit(100)"), "A large limit should clamp down to 100.")
    }

    func testEndpointBuilder_businessDiscoveryURL_buildsValidMediaLimitSyntax() throws {
        let sut = InstagramGraphEndpointBuilder(apiGraphVersion: productionGraphAPIVersion)
        let credentials = InstagramGraphCredentials(
            facebookToken: "facebook-token",
            instagramBusinessAccountId: "1789"
        )

        let url = try XCTUnwrap(sut.businessDiscoveryURL(
            account: "packtags.app",
            credentials: credentials
        ))

        XCTAssertTrue(url.contains("business_discovery.username(packtags.app)"))
        XCTAssertTrue(url.contains("media.limit(12)"))
        XCTAssertFalse(url.contains("media.limit(12%7B"))
        // The media edge must request id, so a post from business discovery carries it. Pinned on the
        // requested URL, since decoding a reply that already has an id would pass without it.
        XCTAssertTrue(url.contains("media.limit(12)%7Bid%2Cmedia_type"), "business_discovery media fields must request id: \(url)")
    }

}
