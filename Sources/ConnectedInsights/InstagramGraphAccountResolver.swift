import Foundation

struct InstagramGraphResolvedAccount: Sendable {
    let instagramBusinessAccountId: String
}

final class InstagramGraphAccountResolver: Sendable {
    private let endpointBuilder: InstagramGraphEndpointBuilder
    private let client: any InstagramGraphClientProtocol

    init(apiGraphVersion: String = ConnectedInsightsConfiguration.production.graphAPIVersion) {
        self.endpointBuilder = InstagramGraphEndpointBuilder(apiGraphVersion: apiGraphVersion)
        self.client = InstagramGraphClient(apiGraphVersion: apiGraphVersion)
    }

    init(
        apiGraphVersion: String = ConnectedInsightsConfiguration.production.graphAPIVersion,
        client: any InstagramGraphClientProtocol
    ) {
        self.endpointBuilder = InstagramGraphEndpointBuilder(apiGraphVersion: apiGraphVersion)
        self.client = client
    }

    func resolveAccount(facebookToken: String) async throws -> InstagramGraphResolvedAccount {
        guard let url = endpointBuilder.meAccountsURL(facebookToken: facebookToken) else {
            throw InstagramGraphServiceError.invalidURL("/me/accounts")
        }

        // The /me/accounts response carries no dates, so it decodes with a plain `JSONDecoder`.
        return try await client.fetchDecoding(
            InstagramGraphMeAccountsResponse.self,
            from: url,
            logURL: "me/accounts",
            decoder: JSONDecoder()
        ) { response in
            guard let page = response.data.first(where: { $0.instagramBusinessAccount != nil }),
                  let instagramAccount = page.instagramBusinessAccount
            else {
                throw InstagramGraphServiceError.instagramAccountNotFound
            }
            return InstagramGraphResolvedAccount(instagramBusinessAccountId: instagramAccount.id)
        }
    }
}

private struct InstagramGraphMeAccountsResponse: Decodable {
    let data: [InstagramGraphPageAccount]
}

private struct InstagramGraphPageAccount: Decodable {
    let instagramBusinessAccount: InstagramGraphInstagramAccount?

    private enum CodingKeys: String, CodingKey {
        case instagramBusinessAccount = "instagram_business_account"
    }
}

private struct InstagramGraphInstagramAccount: Decodable {
    let id: String
}
