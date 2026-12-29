import Foundation

protocol ConnectedInsightsSettingsProtocol: Sendable {
    var isCorrectSetup: Bool { get set }
    var facebookToken: String? { get set }
    var instagramBusinessAccountId: String? { get set }
    /// Clears both stored credentials and returns whether the store confirmed every deletion.
    /// Backed by the store's own answer, not a read-back, so a failed delete is not hidden by a
    /// follow-up read that also fails and returns nil.
    func clearCredentials() -> Bool
}

/// Configuration for the Instagram Graph API connection.
public struct ConnectedInsightsConfiguration: Sendable {
    /// The Graph API version used in all requests (e.g. `"v27.0"`).
    public var graphAPIVersion: String

    /// Creates a configuration with the specified Graph API version string.
    public init(graphAPIVersion: String) {
        self.graphAPIVersion = graphAPIVersion
    }

    /// The default production configuration targeting the latest supported Graph API version.
    public static let production = ConnectedInsightsConfiguration(graphAPIVersion: "v27.0")
}
