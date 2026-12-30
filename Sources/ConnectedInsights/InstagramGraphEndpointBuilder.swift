import Foundation

struct InstagramGraphEndpointBuilder: Sendable {
    private let apiGraphVersion: String
    private let host = "graph.facebook.com"

    init(apiGraphVersion: String = ConnectedInsightsConfiguration.production.graphAPIVersion) {
        self.apiGraphVersion = apiGraphVersion
    }

    func hashtagSearchURL(
        searchedHashtag: String,
        credentials: InstagramGraphCredentials
    ) -> String? {
        url(path: "ig_hashtag_search", queryItems: [
            ("user_id", value(credentials.instagramBusinessAccountId)),
            ("q", value(searchedHashtag)),
            ("access_token", value(credentials.facebookToken)),
        ])
    }

    func hashtagMediaSearchURL(
        hashtagID: String,
        mediaLimit: Int,
        credentials: InstagramGraphCredentials
    ) -> String? {
        // top_media accepts up to 50 items per page; keep the value within 1 to 50 so an
        // out-of-range caller value never produces a Graph API error.
        let limit = String(min(max(mediaLimit, 1), 50))
        let fields = [
            "caption",
            "comments_count",
            "like_count",
            "media_type",
            "media_url",
            "timestamp",
            "id"
        ].joined(separator: ",")

        return url(path: "\(hashtagID)/top_media", queryItems: [
            ("fields", fieldsValue(fields)),
            ("user_id", value(credentials.instagramBusinessAccountId)),
            ("limit", value(limit)),
            ("access_token", value(credentials.facebookToken)),
        ])
    }

    func analyticsProfileURL(
        mediaLimit: Int?,
        credentials: InstagramGraphCredentials
    ) -> String? {
        let mediaMetricsFields = [
            "id",
            "media_type",
            "caption",
            "timestamp",
            "media_url",
            "comments_count",
            "is_comment_enabled",
            "username",
            "like_count",
            "insights.metric(reach,views,total_interactions)"
        ]
        let mediaField: String
        if let mediaLimit {
            // Keep the profile media limit within a sane range: Meta rejects 0 or negative, and the
            // media edge is read one page at a time, so cap it rather than ask for an absurd page.
            let limit = min(max(mediaLimit, 1), 100)
            mediaField = "media.limit(\(limit)){\(mediaMetricsFields.joined(separator: ","))}"
        } else {
            mediaField = "media{\(mediaMetricsFields.joined(separator: ","))}"
        }

        let fields = [
            "biography",
            "name",
            "followers_count",
            "follows_count",
            "id",
            "ig_id",
            "media_count",
            "profile_picture_url",
            "username",
            "website",
            mediaField
        ].joined(separator: ",")

        return url(path: credentials.instagramBusinessAccountId, queryItems: [
            ("fields", fieldsValue(fields)),
            ("access_token", value(credentials.facebookToken)),
        ])
    }

    // `account` is interpolated directly into the `fields` expression (Graph does not accept it as a
    // separate query parameter), so callers MUST pass a handle already validated by
    // `InstagramAccountUsername.validated(_:)` — that restricts it to characters which cannot break
    // out of the expression. `InstagramBusinessDiscoveryRepository` is the only caller and does so.
    func businessDiscoveryURL(
        account: String,
        credentials: InstagramGraphCredentials
    ) -> String? {
        let limit = 12
        let fields = "business_discovery.username(\(account)){biography,name,followers_count,follows_count,id,ig_id,media_count,profile_picture_url,username,website,media.limit(\(limit)){id,media_type,caption,timestamp,media_url,comments_count,username,like_count}}"
        return url(path: credentials.instagramBusinessAccountId, queryItems: [
            ("fields", fieldsValue(fields)),
            ("access_token", value(credentials.facebookToken)),
        ])
    }

    /// The Facebook `/me/accounts` address used at setup to find the Instagram Business account
    /// linked to one of the token's Pages. Unlike the Instagram-account addresses above it carries no
    /// user-supplied value, so it assembles its query with `URLComponents` directly.
    func meAccountsURL(facebookToken: String) -> String? {
        var components = URLComponents()
        components.scheme = "https"
        components.host = host
        components.path = "/\(apiGraphVersion)/me/accounts"
        components.queryItems = [
            URLQueryItem(name: "fields", value: "id,name,instagram_business_account{id,username}"),
            // Ask for up to 100 Pages in one response so an account linked beyond the default page
            // size is still found; setup uses the first Page that has a linked Instagram account.
            URLQueryItem(name: "limit", value: "100"),
            URLQueryItem(name: "access_token", value: facebookToken),
        ]
        return components.url?.absoluteString
    }

    private func url(path: String, queryItems: [(name: String, value: String)]) -> String? {
        var components = URLComponents()
        components.scheme = "https"
        components.host = host
        components.path = "/\(apiGraphVersion)/\(path)"
        components.percentEncodedQueryItems = queryItems.map {
            URLQueryItem(name: $0.name, value: $0.value)
        }
        return components.url?.absoluteString
    }

    /// Strict percent-encoding for an individual query value. Encoding everything outside the
    /// unreserved set keeps user input (a hashtag, an account name) from breaking out of its
    /// parameter — `URLComponents` alone leaves `+` untouched and would let `&`/`=` injection
    /// slip through structural assembly.
    private func value(_ raw: String) -> String {
        raw.addingPercentEncoding(withAllowedCharacters: Self.valueAllowed) ?? raw
    }

    /// Encoding for Graph field expressions, whose parentheses and dots must reach the server
    /// intact while braces, spaces and commas are percent-encoded.
    private func fieldsValue(_ raw: String) -> String {
        let encoded = raw.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? raw
        return encoded.replacingOccurrences(of: ",", with: "%2C")
    }

    private static let valueAllowed: CharacterSet = {
        var set = CharacterSet.alphanumerics
        set.insert(charactersIn: "-._~")
        return set
    }()
}
