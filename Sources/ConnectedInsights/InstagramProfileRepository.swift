import Foundation

final class InstagramProfileRepository: ProfileDataProviding, Sendable {
    private let credentialsProvider: any InstagramGraphCredentialsProviding
    private let endpointBuilder: InstagramGraphEndpointBuilder
    private let client: any InstagramGraphClientProtocol

    init(
        credentialsProvider: any InstagramGraphCredentialsProviding,
        endpointBuilder: InstagramGraphEndpointBuilder,
        client: any InstagramGraphClientProtocol
    ) {
        self.credentialsProvider = credentialsProvider
        self.endpointBuilder = endpointBuilder
        self.client = client
    }

    func loadProfileForAnalytics(mediaLimit: Int? = nil) async throws -> Profile {
        let credentials = try credentialsProvider.validCredentials().get()
        guard let encodedUrl = endpointBuilder.analyticsProfileURL(
            mediaLimit: mediaLimit,
            credentials: credentials
        ) else {
            throw InstagramGraphServiceError.invalidURL("analytics profile")
        }

        return try await client.fetchDecoding(Profile.self, from: encodedUrl, logURL: encodedUrl) { $0 }
    }
}
