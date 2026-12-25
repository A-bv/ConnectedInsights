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

    private func findHashtagURL(searchedHashtag: String, mediaLimit: Int) async throws -> String? {
        let credentials = try credentialsProvider.validCredentials().get()
        guard let searchURL = endpointBuilder.hashtagSearchURL(
            searchedHashtag: searchedHashtag,
            credentials: credentials
        ) else {
            throw InstagramGraphServiceError.invalidURL(searchedHashtag)
        }

        let data = try await client.fetchGraphData(from: searchURL)
        return try resolveMediaSearchURL(from: data, mediaLimit: mediaLimit, credentials: credentials)
    }

    /// Resolves the media-search URL for the matched hashtag, or `nil` when the search
    /// decoded successfully but matched no hashtag (i.e. the term doesn't exist).
    private func resolveMediaSearchURL(
        from data: Data,
        mediaLimit: Int,
        credentials: InstagramGraphCredentials
    ) throws -> String? {
        let response: HashtagIdResponse
        do {
            response = try JSONDecoder().decode(HashtagIdResponse.self, from: data)
        } catch {
            let serviceError = instagramDecodingFailed(type: HashtagIdResponse.self, data: data, underlying: error)
            InstagramGraphLogger.logFailure(serviceError, url: "ig_hashtag_search")
            throw serviceError
        }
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
        let data = try await client.fetchGraphData(from: url)
        do {
            let media = try JSONDecoder.instagram().decode(Media.self, from: data)
            return media.data
        } catch {
            let serviceError = instagramDecodingFailed(type: Media.self, data: data, underlying: error)
            InstagramGraphLogger.logFailure(serviceError, url: url)
            throw serviceError
        }
    }
}
