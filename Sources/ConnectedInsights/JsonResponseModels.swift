import Foundation

/// The type of media attached to an Instagram post.
public enum InstagramMediaType: Hashable, Sendable {
    /// A single photo.
    case image
    /// A single video or reel.
    case video
    /// An album containing multiple photos or videos.
    case carouselAlbum
    /// A media type returned by the API that is not yet modelled.
    case unknown(String)
}

extension InstagramMediaType: Decodable {
    public init(from decoder: Decoder) throws {
        let container = try decoder.singleValueContainer()
        let raw = try container.decode(String.self)
        switch raw {
        case "IMAGE": self = .image
        case "VIDEO": self = .video
        case "CAROUSEL_ALBUM": self = .carouselAlbum
        default: self = .unknown(raw)
        }
    }
}

/// An Instagram Business or Creator account profile returned by the Graph API.
public struct Profile: Hashable, Decodable, Sendable {
    /// The bio text shown on the profile.
    public let biography: String?
    /// The display name on the profile.
    public let name: String?
    /// Total number of accounts that follow this profile.
    public let followersCount: Int?
    /// Total number of accounts this profile follows.
    public let followsCount: Int?
    /// The Graph API object ID for this Instagram account.
    public let id: String
    /// The numeric Instagram user ID.
    public let igId: Int?
    /// Total number of media objects published by this account.
    public let mediaCount: Int?
    /// URL of the profile picture.
    public let profilePictureUrl: URL?
    /// The Instagram handle, without the `@` prefix.
    public let username: String?
    /// The website URL listed on the profile.
    public let website: String?
    /// Reserved for account-level insights. Not currently requested, so this is always `nil`.
    public let insights: ProfileInsights?
    /// The account's recent media.
    public let media: Media?

    /// Creates a profile. Useful for building fixtures and test doubles; the Graph API decodes its
    /// own values. Only `id` is required; every other field defaults to `nil`.
    public init(
        id: String,
        biography: String? = nil,
        name: String? = nil,
        followersCount: Int? = nil,
        followsCount: Int? = nil,
        igId: Int? = nil,
        mediaCount: Int? = nil,
        profilePictureUrl: URL? = nil,
        username: String? = nil,
        website: String? = nil,
        insights: ProfileInsights? = nil,
        media: Media? = nil
    ) {
        self.biography = biography
        self.name = name
        self.followersCount = followersCount
        self.followsCount = followsCount
        self.id = id
        self.igId = igId
        self.mediaCount = mediaCount
        self.profilePictureUrl = profilePictureUrl
        self.username = username
        self.website = website
        self.insights = insights
        self.media = media
    }

    private enum CodingKeys: String, CodingKey {
        case biography
        case name
        case followersCount = "followers_count"
        case followsCount = "follows_count"
        case id
        case igId = "ig_id"
        case mediaCount = "media_count"
        case profilePictureUrl = "profile_picture_url"
        case username
        case website
        case insights
        case media
    }
}

/// A collection of account-level insight metrics.
public struct ProfileInsights: Hashable, Decodable, Sendable {
    public let data: [InsightMetric]

    public init(data: [InsightMetric]) {
        self.data = data
    }
}

/// A single named metric with time-series values (e.g. impressions, reach).
public struct InsightMetric: Hashable, Decodable, Sendable {
    /// The metric name as returned by the API (e.g. `"impressions"`, `"reach"`).
    public let name: String?
    /// The reporting period (e.g. `"day"`, `"week"`, `"month"`).
    public let period: String?
    /// Individual data points within this reporting period.
    public let values: [InsightValue]

    public init(name: String? = nil, period: String? = nil, values: [InsightValue] = []) {
        self.name = name
        self.period = period
        self.values = values
    }
}

/// A single data point within an insight metric.
public struct InsightValue: Hashable, Decodable, Sendable {
    /// The numeric value for this data point.
    public let value: Int?
    /// The end of the measurement window for this data point.
    public let endTime: Date?

    public init(value: Int? = nil, endTime: Date? = nil) {
        self.value = value
        self.endTime = endTime
    }

    private enum CodingKeys: String, CodingKey {
        case value
        case endTime = "end_time"
    }
}

/// A paginated collection of Instagram posts.
public struct Media: Hashable, Decodable, Sendable {
    public let data: [InstagramPost]

    public init(data: [InstagramPost]) {
        self.data = data
    }
}

/// A single Instagram post or reel returned by the Graph API.
public struct InstagramPost: Hashable, Decodable, Sendable {
    /// The media's stable Graph API id, which an app can use to identify a post in a list.
    public let id: String?
    /// The media type of this post.
    public let mediaType: InstagramMediaType?
    /// The caption text.
    public let caption: String?
    /// When the post was published.
    public let timestamp: Date?
    /// Direct URL to the media file.
    public let mediaUrl: URL?
    /// Number of comments on this post.
    public let commentsCount: Int?
    /// Whether comments are enabled on this post.
    public let isCommentEnabled: Bool?
    /// The username of the account that owns this post.
    public let username: String?
    /// Number of likes.
    public let likeCount: Int?
    /// Post-level engagement metrics.
    public let insights: PostInsights?

    /// Creates a post. Useful for building fixtures and test doubles; every field defaults to `nil`.
    public init(
        id: String? = nil,
        mediaType: InstagramMediaType? = nil,
        caption: String? = nil,
        timestamp: Date? = nil,
        mediaUrl: URL? = nil,
        commentsCount: Int? = nil,
        isCommentEnabled: Bool? = nil,
        username: String? = nil,
        likeCount: Int? = nil,
        insights: PostInsights? = nil
    ) {
        self.id = id
        self.mediaType = mediaType
        self.caption = caption
        self.timestamp = timestamp
        self.mediaUrl = mediaUrl
        self.commentsCount = commentsCount
        self.isCommentEnabled = isCommentEnabled
        self.username = username
        self.likeCount = likeCount
        self.insights = insights
    }

    private enum CodingKeys: String, CodingKey {
        case id
        case mediaType = "media_type"
        case caption
        case timestamp
        case mediaUrl = "media_url"
        case commentsCount = "comments_count"
        case isCommentEnabled = "is_comment_enabled"
        case username
        case likeCount = "like_count"
        case insights
    }
}

/// A collection of post-level insight metrics.
public struct PostInsights: Hashable, Decodable, Sendable {
    public let data: [InsightMetric]

    public init(data: [InsightMetric]) {
        self.data = data
    }
}

/// Top-level wrapper for a `business_discovery` response; the discovered account is decoded into
/// a ``Profile``. See ``ConnectedInsightsGatewayProtocol/businessDiscovery(account:)``.
struct Discovery: Hashable, Decodable, Sendable {
    let businessDiscovery: Profile?

    private enum CodingKeys: String, CodingKey {
        case businessDiscovery = "business_discovery"
    }
}

extension JSONDecoder {
    static func instagram() -> JSONDecoder {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .formatted(instagramDateFormatter)
        return decoder
    }
}

private let instagramDateFormatter: DateFormatter = {
    let f = DateFormatter()
    f.locale = Locale(identifier: "en_US_POSIX")
    f.dateFormat = "yyyy-MM-dd'T'HH:mm:ssZ"
    return f
}()
