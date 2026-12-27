import XCTest
@testable import ConnectedInsights

let productionGraphAPIVersion = ConnectedInsightsConfiguration.production.graphAPIVersion

final class FakeConnectedInsightsSettings: ConnectedInsightsSettingsProtocol, @unchecked Sendable {
    var isCorrectSetup: Bool
    var facebookToken: String?
    var instagramBusinessAccountId: String?

    init(
        isCorrectSetup: Bool = false,
        facebookToken: String? = nil,
        instagramBusinessAccountId: String? = nil
    ) {
        self.isCorrectSetup = isCorrectSetup
        self.facebookToken = facebookToken
        self.instagramBusinessAccountId = instagramBusinessAccountId
    }
}

/// Settings whose stored secrets cannot be cleared: clearing them is a no-op, standing in for a
/// Keychain whose delete fails, so a test can check that reset reports the failure.
final class UndeletableConnectedInsightsSettings: ConnectedInsightsSettingsProtocol, @unchecked Sendable {
    var isCorrectSetup: Bool = true
    private let retainedToken: String
    private let retainedId: String

    init(facebookToken: String, instagramBusinessAccountId: String) {
        self.retainedToken = facebookToken
        self.retainedId = instagramBusinessAccountId
    }

    var facebookToken: String? {
        get { retainedToken }
        set { }
    }

    var instagramBusinessAccountId: String? {
        get { retainedId }
        set { }
    }
}

struct FakeInstagramGraphCredentialsProvider: InstagramGraphCredentialsProviding {
    let facebookToken: String?
    let instagramBusinessAccountId: String?
}

struct FakeAccessTokenProvider: InstagramGraphAccessTokenProviding {
    let facebookToken: String?
}

final class FakeKeychainStore: KeychainStoring, @unchecked Sendable {
    private let lock = NSLock()
    private var storage: [String: String] = [:]
    private let failWrites: Bool

    init(failWrites: Bool = false) {
        self.failWrites = failWrites
    }

    func string(forKey key: String) -> String? {
        lock.lock(); defer { lock.unlock() }
        return storage[key]
    }

    @discardableResult
    func set(_ value: String?, forKey key: String) -> Bool {
        lock.lock(); defer { lock.unlock() }
        if failWrites { return false }
        storage[key] = value
        return true
    }
}

final class FakeInstagramGraphClient: InstagramGraphClientProtocol, @unchecked Sendable {
    private var responses: [Result<Data, Error>]
    private(set) var requestedURLs: [String] = []

    init(responses: [Result<Data, Error>] = []) {
        self.responses = responses
    }

    func fetchGraphData(from urlString: String) async throws -> Data {
        requestedURLs.append(urlString)
        guard !responses.isEmpty else {
            throw InstagramGraphServiceError.emptyResponse
        }
        return try responses.removeFirst().get()
    }
}

struct FakeHashtagProvider: HashtagSearchProviding {
    func searchHashtag(searchedHashtag: String, mediaLimit: Int) async throws -> [InstagramPost] {
        return []
    }
}

struct FakeProfileProvider: ProfileDataProviding {
    func loadProfileForAnalytics(mediaLimit: Int?) async throws -> Profile {
        throw InstagramGraphServiceError.emptyResponse
    }
}

final class FakeDiscoveryProvider: BusinessDiscoveryProviding, @unchecked Sendable {
    private(set) var requestedAccount: String?
    private let result: Result<Profile, Error>

    init(result: Result<Profile, Error> = .failure(InstagramGraphServiceError.emptyResponse)) {
        self.result = result
    }

    func businessDiscovery(account: String) async throws -> Profile {
        requestedAccount = account
        return try result.get()
    }
}
