import XCTest
@testable import ConnectedInsights

final class MetaLiveTests: XCTestCase {
    private let environment = ProcessInfo.processInfo.environment

    func testMeAccountsEndpointAgainstMeta() async throws {
        let token = try requiredEnvironmentValue("META_GRAPH_TOKEN")
        let version = graphAPIVersion
        let url = "https://graph.facebook.com/\(version)/me/accounts?fields=id,name,access_token,tasks,instagram_business_account{id,username}&access_token=\(token)"

        let data = try await InstagramGraphClient(apiGraphVersion: version).fetchGraphData(from: url)
        let response = try JSONDecoder().decode(MeAccountsResponse.self, from: data)

        XCTAssertFalse(response.data.isEmpty, "Expected /me/accounts to return at least one page.")
        response.data.forEach { page in
            print("[MetaLive] Page id=\(page.id) name=\(page.name ?? "<none>") instagram=\(page.instagramBusinessAccount?.username ?? "<none>") tasks=\(page.tasks ?? [])")
        }
    }

    func testPageInstagramBusinessAccountAgainstMeta() async throws {
        let token = try requiredEnvironmentValue("META_GRAPH_TOKEN")
        let version = graphAPIVersion
        let pageID = try await resolvePageId(token: token, version: version)
        let url = "https://graph.facebook.com/\(version)/\(pageID)?fields=instagram_business_account{id,username}&access_token=\(token)"

        let data = try await InstagramGraphClient(apiGraphVersion: version).fetchGraphData(from: url)
        let response = try JSONDecoder().decode(PageInstagramBusinessAccountResponse.self, from: data)
        let account = try XCTUnwrap(
            response.instagramBusinessAccount,
            "The selected page has no instagram_business_account field in Meta's response."
        )

        print("[MetaLive] Instagram business id=\(account.id) username=\(account.username ?? "<none>")")
    }

    func testAnalyticsProfileEndpointAgainstMeta() async throws {
        let token = try requiredEnvironmentValue("META_GRAPH_TOKEN")
        let version = graphAPIVersion
        let pageID = try await resolvePageId(token: token, version: version)
        let instagramBusinessId = try await resolveInstagramBusinessAccountId(
            token: token,
            pageID: pageID,
            version: version
        )
        let credentials = InstagramGraphCredentials(
            facebookToken: token,
            instagramBusinessAccountId: instagramBusinessId
        )
        let endpointBuilder = InstagramGraphEndpointBuilder(apiGraphVersion: version)
        let mediaLimit = environment["META_MEDIA_LIMIT"].flatMap(Int.init)
        let url = try XCTUnwrap(endpointBuilder.analyticsProfileURL(
            mediaLimit: mediaLimit,
            credentials: credentials
        ))

        let data = try await InstagramGraphClient(apiGraphVersion: version).fetchGraphData(from: url)
        XCTAssertNoThrow(try JSONDecoder.instagram().decode(Profile.self, from: data))
    }

    func testHashtagSearchAgainstMeta() async throws {
        let token = try requiredEnvironmentValue("META_GRAPH_TOKEN")
        let hashtag = testHashtag
        let version = graphAPIVersion
        let pageID = try await resolvePageId(token: token, version: version)
        let instagramBusinessId = try await resolveInstagramBusinessAccountId(
            token: token,
            pageID: pageID,
            version: version
        )
        let credentialsProvider = StaticInstagramGraphCredentialsProvider(
            facebookToken: token,
            instagramBusinessAccountId: instagramBusinessId
        )
        let endpointBuilder = InstagramGraphEndpointBuilder(apiGraphVersion: version)
        let repository = InstagramHashtagRepository(
            credentialsProvider: credentialsProvider,
            endpointBuilder: endpointBuilder,
            client: InstagramGraphClient(apiGraphVersion: version)
        )

        // Exercise the public gateway path the app uses (the no-argument overload), so this covers
        // the default of 25 end to end rather than only the repository.
        let gateway = await ConnectedInsightsGateway(
            settings: LiveConnectedInsightsSettings(),
            hashtagProvider: repository,
            profileProvider: LiveUnavailableProfileProvider(),
            discoveryProvider: LiveUnavailableDiscoveryProvider()
        )

        let media = try await gateway.searchHashtag(searchedHashtag: hashtag)
        XCTAssertFalse(media.isEmpty, "Expected hashtag search to return at least one media item.")
        // The default fetches up to 25, so a high-volume hashtag must return more than the old
        // fixed 5. Meta can return fewer than the limit, so this asserts "more than 5", not 25.
        XCTAssertGreaterThan(
            media.count, 5,
            "Expected the default of 25 to return more than the old fixed 5 for high-volume #\(hashtag)."
        )
        print("[MetaLive] hashtag #\(hashtag): \(media.count) posts via the gateway default")
    }

    func testBusinessDiscoveryAgainstMeta() async throws {
        let token = try requiredEnvironmentValue("META_GRAPH_TOKEN")
        // business_discovery requires *your* connected account to be a Business account (not Creator).
        // The target defaults to a well-known public business account.
        let account = optionalEnvironmentValue("META_TEST_DISCOVERY_ACCOUNT") ?? "natgeo"
        let version = graphAPIVersion
        let pageID = try await resolvePageId(token: token, version: version)
        let instagramBusinessId = try await resolveInstagramBusinessAccountId(
            token: token,
            pageID: pageID,
            version: version
        )
        let repository = InstagramBusinessDiscoveryRepository(
            credentialsProvider: StaticInstagramGraphCredentialsProvider(
                facebookToken: token,
                instagramBusinessAccountId: instagramBusinessId
            ),
            endpointBuilder: InstagramGraphEndpointBuilder(apiGraphVersion: version),
            client: InstagramGraphClient(apiGraphVersion: version)
        )

        let profile = try await repository.businessDiscovery(account: account)

        XCTAssertEqual(profile.username?.lowercased(), account.lowercased())
        print("[MetaLive] business_discovery \(account): followers=\(profile.followersCount ?? -1) recentMedia=\(profile.media?.data.count ?? 0)")
    }

    private var graphAPIVersion: String {
        environment["META_GRAPH_VERSION"] ?? ConnectedInsightsConfiguration.production.graphAPIVersion
    }

    private var testHashtag: String {
        environment["META_TEST_HASHTAG"].flatMap { $0.isEmpty ? nil : $0 } ?? "travel"
    }

    private func requiredEnvironmentValue(_ key: String) throws -> String {
        guard let value = environment[key], !value.isEmpty else {
            throw XCTSkip("Set \(key) to run Meta live integration tests.")
        }
        return value
    }

    private func optionalEnvironmentValue(_ key: String) -> String? {
        guard let value = environment[key], !value.isEmpty else {
            return nil
        }
        return value
    }

    private func resolvePageId(token: String, version: String) async throws -> String {
        if let pageID = optionalEnvironmentValue("META_PAGE_ID") {
            return pageID
        }

        let url = "https://graph.facebook.com/\(version)/me/accounts?fields=id,name,instagram_business_account{id,username}&access_token=\(token)"
        let data = try await InstagramGraphClient(apiGraphVersion: version).fetchGraphData(from: url)
        let response = try JSONDecoder().decode(MeAccountsResponse.self, from: data)
        let page = try XCTUnwrap(
            response.data.first(where: { $0.instagramBusinessAccount != nil }),
            "No Facebook Page connected to an Instagram Business / Creator account was found. Set META_PAGE_ID to force a specific Page."
        )
        print("[MetaLive] Using Page id=\(page.id) name=\(page.name ?? "<none>") instagram=\(page.instagramBusinessAccount?.username ?? "<none>")")
        return page.id
    }

    private func resolveInstagramBusinessAccountId(
        token: String,
        pageID: String,
        version: String
    ) async throws -> String {
        let url = "https://graph.facebook.com/\(version)/\(pageID)?fields=instagram_business_account{id}&access_token=\(token)"
        let data = try await InstagramGraphClient(apiGraphVersion: version).fetchGraphData(from: url)
        let response = try JSONDecoder().decode(PageInstagramBusinessAccountResponse.self, from: data)
        return try XCTUnwrap(
            response.instagramBusinessAccount?.id,
            "The selected page has no connected Instagram Business / Creator account."
        )
    }
}

private struct MeAccountsResponse: Decodable {
    let data: [PageAccount]
}

private struct PageAccount: Decodable {
    let id: String
    let name: String?
    let accessToken: String?
    let tasks: [String]?
    let instagramBusinessAccount: InstagramBusinessAccount?

    private enum CodingKeys: String, CodingKey {
        case id
        case name
        case accessToken = "access_token"
        case tasks
        case instagramBusinessAccount = "instagram_business_account"
    }
}

private struct PageInstagramBusinessAccountResponse: Decodable {
    let instagramBusinessAccount: InstagramBusinessAccount?

    private enum CodingKeys: String, CodingKey {
        case instagramBusinessAccount = "instagram_business_account"
    }
}

private struct InstagramBusinessAccount: Decodable {
    let id: String
    let username: String?
}

private struct StaticInstagramGraphCredentialsProvider: InstagramGraphCredentialsProviding {
    let facebookToken: String?
    let instagramBusinessAccountId: String?
}

// Minimal collaborators so the live hashtag test can run through the public gateway. The gateway's
// hashtag path reads neither of these; they only satisfy the initializer.
private final class LiveConnectedInsightsSettings: ConnectedInsightsSettingsProtocol, @unchecked Sendable {
    var isCorrectSetup = true
    var facebookToken: String?
    var instagramBusinessAccountId: String?

    func clearCredentials() -> Bool {
        facebookToken = nil
        instagramBusinessAccountId = nil
        return true
    }
}

private struct LiveUnavailableProfileProvider: ProfileDataProviding {
    func loadProfileForAnalytics(mediaLimit: Int?) async throws -> Profile {
        throw InstagramGraphServiceError.emptyResponse
    }
}

private struct LiveUnavailableDiscoveryProvider: BusinessDiscoveryProviding {
    func businessDiscovery(account: String) async throws -> Profile {
        throw InstagramGraphServiceError.emptyResponse
    }
}
