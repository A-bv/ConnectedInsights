import Foundation

struct InstagramGraphResolvedAccount: Sendable {
    let facebookPageId: String
    let facebookPageName: String?
    let instagramBusinessAccountId: String
    let instagramUsername: String?
}

final class InstagramGraphAccountResolver: Sendable {
    private let apiGraphVersion: String
    private let client: any InstagramGraphClientProtocol

    init(apiGraphVersion: String = ConnectedInsightsConfiguration.production.graphAPIVersion) {
        self.apiGraphVersion = apiGraphVersion
        self.client = InstagramGraphClient(apiGraphVersion: apiGraphVersion)
    }

    init(
        apiGraphVersion: String = ConnectedInsightsConfiguration.production.graphAPIVersion,
        client: any InstagramGraphClientProtocol
    ) {
        self.apiGraphVersion = apiGraphVersion
        self.client = client
    }

    func resolveAccount(facebookToken: String) async throws -> InstagramGraphResolvedAccount {
        guard let url = meAccountsURL(facebookToken: facebookToken) else {
            throw InstagramGraphServiceError.invalidURL("/me/accounts")
        }

        let data = try await client.fetchGraphData(from: url)

        do {
            let response = try JSONDecoder().decode(InstagramGraphMeAccountsResponse.self, from: data)
            guard let page = response.data.first(where: { $0.instagramBusinessAccount != nil }),
                  let instagramAccount = page.instagramBusinessAccount
            else {
                throw InstagramGraphServiceError.instagramAccountNotFound
            }
            return InstagramGraphResolvedAccount(
                facebookPageId: page.id,
                facebookPageName: page.name,
                instagramBusinessAccountId: instagramAccount.id,
                instagramUsername: instagramAccount.username
            )
        } catch let error as InstagramGraphServiceError {
            throw error
        } catch {
            let serviceError = instagramDecodingFailed(
                type: InstagramGraphMeAccountsResponse.self,
                data: data,
                underlying: error
            )
            InstagramGraphLogger.logFailure(serviceError, url: "me/accounts")
            throw serviceError
        }
    }

    private func meAccountsURL(facebookToken: String) -> String? {
        var components = URLComponents()
        components.scheme = "https"
        components.host = "graph.facebook.com"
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
}

private struct InstagramGraphMeAccountsResponse: Decodable {
    let data: [InstagramGraphPageAccount]
}

private struct InstagramGraphPageAccount: Decodable {
    let id: String
    let name: String?
    let instagramBusinessAccount: InstagramGraphInstagramAccount?

    private enum CodingKeys: String, CodingKey {
        case id
        case name
        case instagramBusinessAccount = "instagram_business_account"
    }
}

private struct InstagramGraphInstagramAccount: Decodable {
    let id: String
    let username: String?
}
