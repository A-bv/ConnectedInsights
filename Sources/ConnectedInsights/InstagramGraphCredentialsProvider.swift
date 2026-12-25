import Foundation

protocol InstagramGraphCredentialsProviding: Sendable {
    var facebookToken: String? { get }
    var instagramBusinessAccountId: String? { get }
    func validCredentials() -> Result<InstagramGraphCredentials, Error>
}

public protocol InstagramGraphAccessTokenProviding: Sendable {
    var facebookToken: String? { get }
}

/// The single rule for the effective Facebook token. When the host injects a token provider, that
/// provider is the only source: if it is signed out (nil), there is no fall back to a stored token.
func resolvedFacebookToken(
    tokenProvider: (any InstagramGraphAccessTokenProviding)?,
    storedToken: String?
) -> String? {
    if let tokenProvider {
        return tokenProvider.facebookToken
    }
    return storedToken
}

struct InstagramGraphCredentials {
    let facebookToken: String
    let instagramBusinessAccountId: String
}

struct StaticInstagramGraphCredentialsProvider: InstagramGraphCredentialsProviding {
    let facebookToken: String?
    let instagramBusinessAccountId: String?

    init(facebookToken: String, instagramBusinessAccountId: String) {
        self.facebookToken = facebookToken
        self.instagramBusinessAccountId = instagramBusinessAccountId
    }

    init(credentials: InstagramGraphCredentials) {
        self.facebookToken = credentials.facebookToken
        self.instagramBusinessAccountId = credentials.instagramBusinessAccountId
    }
}

final class SettingsInstagramGraphCredentialsProvider: InstagramGraphCredentialsProviding, Sendable {
    private let settings: any ConnectedInsightsSettingsProtocol
    private let tokenProvider: (any InstagramGraphAccessTokenProviding)?

    init(
        settings: any ConnectedInsightsSettingsProtocol = KeychainConnectedInsightsSettings(),
        tokenProvider: (any InstagramGraphAccessTokenProviding)? = nil
    ) {
        self.settings = settings
        self.tokenProvider = tokenProvider
    }

    var facebookToken: String? {
        resolvedFacebookToken(tokenProvider: tokenProvider, storedToken: settings.facebookToken)
    }

    var instagramBusinessAccountId: String? {
        settings.instagramBusinessAccountId
    }
}

extension InstagramGraphCredentialsProviding {
    func validCredentials() -> Result<InstagramGraphCredentials, Error> {
        let token = facebookToken ?? ""
        let instagramBusinessAccountId = instagramBusinessAccountId ?? ""

        guard !token.isEmpty, !instagramBusinessAccountId.isEmpty else {
            return .failure(InstagramGraphServiceError.missingCredentials(
                hasToken: !token.isEmpty,
                hasInstagramBusinessId: !instagramBusinessAccountId.isEmpty
            ))
        }

        return .success(InstagramGraphCredentials(
            facebookToken: token,
            instagramBusinessAccountId: instagramBusinessAccountId
        ))
    }
}
