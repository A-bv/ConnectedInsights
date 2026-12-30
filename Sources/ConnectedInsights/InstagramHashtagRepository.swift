import Foundation

final class InstagramHashtagRepository: HashtagSearchProviding, Sendable {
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

    func searchHashtag(searchedHashtag: String, mediaLimit: Int = 25) async throws -> [InstagramPost] {
        // Normalize the input: trim whitespace and drop a leading '#'. An empty hashtag is "no
        // results", so return an empty list without a request.
        var hashtag = searchedHashtag.trimmingCharacters(in: .whitespacesAndNewlines)
        if hashtag.hasPrefix("#") {
            hashtag.removeFirst()
        }
        guard !hashtag.isEmpty else {
            return []
        }
        // A hashtag with no match is "no results", not an error — return an empty list so
        // callers can show a "check your entry" state, distinct from a thrown failure
        // (network / server) that warrants a retry.
        guard let mediaSearchURL = try await findHashtagURL(
            searchedHashtag: hashtag,
            mediaLimit: mediaLimit
        ) else {
            return []
        }
        return try await getMedia(for: mediaSearchURL)
    }

    /// Resolves the media-search URL for the matched hashtag, or `nil` when the search decoded
    /// successfully but matched no hashtag (i.e. the term doesn't exist). The id search carries no
    /// dates, so it decodes with a plain `JSONDecoder`.
    private func findHashtagURL(searchedHashtag: String, mediaLimit: Int) async throws -> String? {
        let credentials = try credentialsProvider.validCredentials().get()
        guard let searchURL = endpointBuilder.hashtagSearchURL(
            searchedHashtag: searchedHashtag,
            credentials: credentials
        ) else {
            throw InstagramGraphServiceError.invalidURL(searchedHashtag)
        }

        let response = try await client.fetchDecoding(
            HashtagIdResponse.self,
            from: searchURL,
            logURL: "ig_hashtag_search",
            decoder: JSONDecoder()
        ) { $0 }

        guard let id = response.data.first?.id else {
            return nil
        }
        guard let mediaSearchURL = endpointBuilder.hashtagMediaSearchURL(
            hashtagID: id,
            mediaLimit: mediaLimit,
            credentials: credentials
        ) else {
            throw InstagramGraphServiceError.invalidURL(id)
        }
        return mediaSearchURL
    }

    private func getMedia(for url: String) async throws -> [InstagramPost] {
        try await client.fetchDecoding(Media.self, from: url, logURL: url) { $0.data }
    }
}
