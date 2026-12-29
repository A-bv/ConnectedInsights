import Foundation
import OSLog

/// Reasons the gateway is not ready for data calls. ``ConnectedInsightsGatewayProtocol/accessState()``
/// returns one inside ``ConnectedInsightsAccessState/needsSetup(_:)``, and a data call throws the
/// same reason when it is made while setup is incomplete.
public enum ConnectedInsightsError: LocalizedError, Equatable, Sendable {
    /// ``ConnectedInsightsGatewayProtocol/setup(facebookToken:)`` has not been called successfully yet.
    case setupRequired
    /// No Facebook access token is available in settings or from the token provider.
    case missingFacebookToken
    /// No Instagram Business Account ID was stored during setup.
    case missingInstagramBusinessAccountId

    public var errorDescription: String? {
        switch self {
        case .setupRequired:
            return "Connected Insights setup is required."
        case .missingFacebookToken:
            return "Facebook token is missing."
        case .missingInstagramBusinessAccountId:
            return "Instagram business account id is missing."
        }
    }
}

/// Describes whether the gateway is ready to make API calls.
public enum ConnectedInsightsAccessState: Equatable, Sendable {
    /// All credentials are in place; data calls can proceed.
    case ready
    /// Setup is incomplete or credentials are missing. The associated error explains why.
    case needsSetup(ConnectedInsightsError)
}

protocol HashtagSearchProviding: Sendable {
    func searchHashtag(searchedHashtag: String, mediaLimit: Int) async throws -> [InstagramPost]
}

protocol ProfileDataProviding: Sendable {
    func loadProfileForAnalytics(mediaLimit: Int?) async throws -> Profile
}

protocol BusinessDiscoveryProviding: Sendable {
    func businessDiscovery(account: String) async throws -> Profile
}

/// The main entry point for Instagram Graph API operations.
///
/// Create a single instance, call ``setup(facebookToken:)`` once after the user authenticates
/// with Facebook Login, then check ``accessState()`` before making data calls:
///
/// ```swift
/// let gateway = ConnectedInsightsGateway()
///
/// // Call once after login
/// try await gateway.setup(facebookToken: metaToken)
///
/// // Check state before each call
/// switch gateway.accessState() {
/// case .ready:
///     let profile = try await gateway.loadProfileForAnalytics()
/// case .needsSetup(let reason):
///     print(reason.localizedDescription)
/// }
/// ```
///
/// Credentials are persisted securely in the Keychain and survive app restarts.
@MainActor
public protocol ConnectedInsightsGatewayProtocol {
    /// Returns whether the gateway has valid credentials and is ready for data calls.
    func accessState() -> ConnectedInsightsAccessState

    /// Resolves the Instagram Business Account linked to `facebookToken` and persists credentials locally.
    ///
    /// Call this once after the user authenticates with Facebook Login. Credentials survive app
    /// restarts; you do not need to call setup on every launch.
    ///
    /// - Parameter facebookToken: A valid Meta user access token with `instagram_basic`,
    ///   `instagram_manage_insights`, and `pages_show_list` permissions.
    /// - Throws: `CancellationError` if the call is cancelled, otherwise ``InstagramGraphServiceError``
    ///   if account resolution fails.
    func setup(facebookToken: String) async throws

    /// Clears all stored credentials, requiring a new ``setup(facebookToken:)`` call.
    ///
    /// - Returns: `true` when the credentials were removed; `false` if a stored value could not be
    ///   deleted (for example a Keychain error), so the caller can warn the user or retry.
    @discardableResult
    func reset() -> Bool

    /// Returns the top public posts for a hashtag (Meta's `top_media`, ranked by engagement).
    ///
    /// - Parameters:
    ///   - searchedHashtag: The hashtag to search, with or without a leading `#`; surrounding
    ///     whitespace and the `#` are trimmed, and a blank value returns an empty result.
    ///   - mediaLimit: Number of top-media posts to fetch, kept within the Graph API's supported
    ///     range of 1...50. The ``searchHashtag(searchedHashtag:)`` convenience overload uses a
    ///     default of 25.
    /// - Returns: An array of ``InstagramPost`` values. Meta may return fewer than `mediaLimit`.
    /// - Throws: ``ConnectedInsightsError`` when setup is incomplete, `CancellationError` if the call
    ///   is cancelled, otherwise ``InstagramGraphServiceError``.
    func searchHashtag(searchedHashtag: String, mediaLimit: Int) async throws -> [InstagramPost]

    /// Returns the authenticated account's profile and recent media (with per-post insights).
    ///
    /// Account-level insights are not requested, so ``Profile/insights`` is always `nil`; per-post
    /// insights are populated on each ``InstagramPost/insights``.
    ///
    /// - Parameter mediaLimit: Maximum number of media items to request, kept within 1...100 so an
    ///   out-of-range value never reaches Meta. Pass `nil` to request the media edge without an
    ///   explicit limit. One page is read either way; pagination is not followed.
    /// - Returns: A ``Profile`` with follower counts and the recent posts in ``Profile/media``.
    /// - Throws: ``ConnectedInsightsError`` when setup is incomplete, `CancellationError` if the call
    ///   is cancelled, otherwise ``InstagramGraphServiceError``.
    func loadProfileForAnalytics(mediaLimit: Int?) async throws -> Profile

    /// Returns another public account's profile and recent media via Meta's `business_discovery`.
    ///
    /// Use this to pull competitor or reference accounts. The queried account must be an Instagram
    /// Business or Creator account, and *your* connected account (from ``setup(facebookToken:)``)
    /// must be a Business account — `business_discovery` is not available to Creator accounts.
    ///
    /// - Parameter account: The target account's handle, with or without a leading `@`.
    /// - Returns: A ``Profile`` for the discovered account, including recent public posts.
    /// - Throws: ``ConnectedInsightsError`` when setup is incomplete, `CancellationError` if the call
    ///   is cancelled, ``InstagramGraphServiceError/invalidAccountUsername(_:)`` for a malformed handle,
    ///   ``InstagramGraphServiceError/instagramAccountNotFound`` when the account is not a reachable
    ///   Business/Creator account, or another ``InstagramGraphServiceError`` on network/decoding failure.
    func businessDiscovery(account: String) async throws -> Profile
}

public extension ConnectedInsightsGatewayProtocol {
    /// Convenience overload that requests the media edge without an explicit limit (one page).
    func loadProfileForAnalytics() async throws -> Profile {
        try await loadProfileForAnalytics(mediaLimit: nil)
    }

    /// Convenience overload that fetches the default of 25 top-media posts for the hashtag.
    func searchHashtag(searchedHashtag: String) async throws -> [InstagramPost] {
        try await searchHashtag(searchedHashtag: searchedHashtag, mediaLimit: 25)
    }
}

/// Concrete implementation of ``ConnectedInsightsGatewayProtocol``.
///
/// See ``ConnectedInsightsGatewayProtocol`` for full usage documentation.
@MainActor
public final class ConnectedInsightsGateway: ConnectedInsightsGatewayProtocol {
    private var settings: any ConnectedInsightsSettingsProtocol
    private let tokenProvider: (any InstagramGraphAccessTokenProviding)?
    private let hashtagProvider: any HashtagSearchProviding
    private let profileProvider: any ProfileDataProviding
    private let discoveryProvider: any BusinessDiscoveryProviding
    private let accountResolver: InstagramGraphAccountResolver

    public convenience init(
        configuration: ConnectedInsightsConfiguration = .production,
        tokenProvider: (any InstagramGraphAccessTokenProviding)? = nil
    ) {
        let settings = KeychainConnectedInsightsSettings()
        let credentialsProvider = SettingsInstagramGraphCredentialsProvider(
            settings: settings,
            tokenProvider: tokenProvider
        )
        let endpointBuilder = InstagramGraphEndpointBuilder(apiGraphVersion: configuration.graphAPIVersion)
        let client = InstagramGraphClient(apiGraphVersion: configuration.graphAPIVersion)
        self.init(
            settings: settings,
            tokenProvider: tokenProvider,
            hashtagProvider: InstagramHashtagRepository(
                credentialsProvider: credentialsProvider,
                endpointBuilder: endpointBuilder,
                client: client
            ),
            profileProvider: InstagramProfileRepository(
                credentialsProvider: credentialsProvider,
                endpointBuilder: endpointBuilder,
                client: client
            ),
            discoveryProvider: InstagramBusinessDiscoveryRepository(
                credentialsProvider: credentialsProvider,
                endpointBuilder: endpointBuilder,
                client: client
            ),
            accountResolver: InstagramGraphAccountResolver(apiGraphVersion: configuration.graphAPIVersion)
        )
    }

    init(
        settings: any ConnectedInsightsSettingsProtocol,
        tokenProvider: (any InstagramGraphAccessTokenProviding)? = nil,
        hashtagProvider: any HashtagSearchProviding,
        profileProvider: any ProfileDataProviding,
        discoveryProvider: any BusinessDiscoveryProviding,
        accountResolver: InstagramGraphAccountResolver = InstagramGraphAccountResolver()
    ) {
        self.settings = settings
        self.tokenProvider = tokenProvider
        self.hashtagProvider = hashtagProvider
        self.profileProvider = profileProvider
        self.discoveryProvider = discoveryProvider
        self.accountResolver = accountResolver
    }

    public func searchHashtag(searchedHashtag: String, mediaLimit: Int) async throws -> [InstagramPost] {
        try ensureReadyForDataCalls()
        return try await hashtagProvider.searchHashtag(searchedHashtag: searchedHashtag, mediaLimit: mediaLimit)
    }

    public func loadProfileForAnalytics(mediaLimit: Int?) async throws -> Profile {
        try ensureReadyForDataCalls()
        return try await profileProvider.loadProfileForAnalytics(mediaLimit: mediaLimit)
    }

    public func businessDiscovery(account: String) async throws -> Profile {
        try ensureReadyForDataCalls()
        return try await discoveryProvider.businessDiscovery(account: account)
    }

    /// The single readiness gate for data calls, so they agree with ``accessState()``: the gateway
    /// must never serve data while it reports that setup is required. Without it a setup that failed
    /// partway, or a reset whose Keychain delete was refused, would leave credentials stored with
    /// `isCorrectSetup` false and data calls would keep serving the stale account.
    private func ensureReadyForDataCalls() throws {
        if case .needsSetup(let reason) = accessState() {
            throw reason
        }
    }

    public func setup(facebookToken: String) async throws {
        do {
            let account = try await accountResolver.resolveAccount(facebookToken: facebookToken)

            // When the host injects a token provider it owns the token, so this package does not
            // persist it. Otherwise the token is stored so the host does not re-authenticate on
            // every launch.
            if tokenProvider == nil {
                settings.facebookToken = facebookToken
            } else {
                // The injected provider owns the token; clear any token this package stored before,
                // so a signed-out provider cannot fall back to a stale stored token.
                settings.facebookToken = nil
            }
            settings.instagramBusinessAccountId = account.instagramBusinessAccountId

            // Read the stored credentials back before declaring setup complete, so a rejected
            // Keychain write never leaves a gateway that reports ready with nothing stored.
            if tokenProvider == nil, settings.facebookToken != facebookToken {
                throw InstagramGraphServiceError.missingCredentials(hasToken: false, hasInstagramBusinessId: true)
            }
            guard settings.instagramBusinessAccountId == account.instagramBusinessAccountId else {
                throw InstagramGraphServiceError.missingCredentials(
                    hasToken: tokenProvider != nil || settings.facebookToken == facebookToken,
                    hasInstagramBusinessId: false
                )
            }
            settings.isCorrectSetup = true
        } catch {
            InstagramGraphLogger.logFailure(error, url: "setup/account-resolution")
            settings.isCorrectSetup = false
            throw error
        }
    }

    @discardableResult
    public func reset() -> Bool {
        settings.isCorrectSetup = false
        // Report the store's own delete result. A read-back can report success when a delete failed
        // but the following read also fails and returns nil.
        return settings.clearCredentials()
    }

    public func accessState() -> ConnectedInsightsAccessState {
        guard settings.isCorrectSetup else {
            return .needsSetup(.setupRequired)
        }

        guard let facebookToken = resolvedFacebookToken(tokenProvider: tokenProvider, storedToken: settings.facebookToken),
              !facebookToken.isEmpty
        else {
            return .needsSetup(.missingFacebookToken)
        }

        guard let instagramBusinessAccountId = settings.instagramBusinessAccountId,
              !instagramBusinessAccountId.isEmpty
        else {
            return .needsSetup(.missingInstagramBusinessAccountId)
        }

        return .ready
    }
}
