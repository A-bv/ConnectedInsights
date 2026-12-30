import Foundation
import OSLog

/// Errors thrown by the Instagram Graph API networking layer.
///
/// These surface from ``ConnectedInsightsGatewayProtocol/loadProfileForAnalytics(mediaLimit:)``
/// and ``ConnectedInsightsGatewayProtocol/searchHashtag(searchedHashtag:)``.
public enum InstagramGraphServiceError: LocalizedError {
    /// A URL could not be constructed for the given path or identifier.
    case invalidURL(String)
    /// Required credentials (token or account ID) are absent from settings.
    case missingCredentials(hasToken: Bool, hasInstagramBusinessId: Bool)
    /// The token is valid but no Instagram Business or Creator account is linked to a Facebook Page.
    case instagramAccountNotFound
    /// The supplied account handle is empty or contains characters that are not valid in an
    /// Instagram username (letters, digits, periods and underscores, up to 30 characters).
    case invalidAccountUsername(String)
    /// The API returned a 2xx status with an empty body.
    case emptyResponse
    /// The API returned a non-2xx HTTP status.
    case graphHTTPError(statusCode: Int, body: String)
    /// The response body could not be decoded into the expected model type.
    case decodingFailed(type: String, body: String)
    /// A network-level failure occurred before a response was received.
    case networkError(URLError)

    public var errorDescription: String? {
        switch self {
        case .invalidURL(let url):
            return "Invalid Instagram Graph URL: \(url)"
        case let .missingCredentials(hasToken, hasInstagramBusinessId):
            return "Missing Instagram Graph credentials. hasToken=\(hasToken), hasInstagramBusinessId=\(hasInstagramBusinessId)"
        case .instagramAccountNotFound:
            return "No Instagram Business / Creator account connected to a Facebook Page was found for this token."
        case .invalidAccountUsername(let account):
            return "Invalid Instagram account username: \(account)"
        case .emptyResponse:
            return "Instagram Graph returned an empty response."
        case let .graphHTTPError(statusCode, body):
            return "Instagram Graph HTTP error \(statusCode): \(String(body.prefix(1_500)))"
        case let .decodingFailed(type, body):
            return "Could not decode Instagram Graph response as \(type): \(body)"
        case .networkError(let error):
            return "Network error: \(error.localizedDescription)"
        }
    }
}

/// Meta's structured error object, decoded from a ``InstagramGraphServiceError/graphHTTPError(statusCode:body:)``
/// body when the response carries one.
public struct MetaGraphError: Decodable, Hashable, Sendable {
    /// Meta's numeric error code (e.g. 190 for an expired or invalid token).
    public let code: Int?
    /// Meta's finer-grained subcode, when present.
    public let subcode: Int?
    /// Meta's error type (e.g. `"OAuthException"`).
    public let type: String?
    /// Meta's human-readable message.
    public let message: String?

    public init(code: Int? = nil, subcode: Int? = nil, type: String? = nil, message: String? = nil) {
        self.code = code
        self.subcode = subcode
        self.type = type
        self.message = message
    }

    private enum RootKeys: String, CodingKey { case error }
    private enum ErrorKeys: String, CodingKey {
        case code
        case subcode = "error_subcode"
        case type
        case message
    }

    public init(from decoder: Decoder) throws {
        let root = try decoder.container(keyedBy: RootKeys.self)
        let error = try root.nestedContainer(keyedBy: ErrorKeys.self, forKey: .error)
        code = try error.decodeIfPresent(Int.self, forKey: .code)
        subcode = try error.decodeIfPresent(Int.self, forKey: .subcode)
        type = try error.decodeIfPresent(String.self, forKey: .type)
        message = try error.decodeIfPresent(String.self, forKey: .message)
    }
}

public extension InstagramGraphServiceError {
    /// Meta's error object decoded from a ``graphHTTPError(statusCode:body:)`` body, or `nil` when
    /// this is not an HTTP error or its body cannot be read as Meta's error shape.
    var metaError: MetaGraphError? {
        guard case let .graphHTTPError(_, body) = self,
              let data = body.data(using: .utf8),
              let decoded = try? JSONDecoder().decode(MetaGraphError.self, from: data)
        else {
            return nil
        }
        return decoded
    }

    /// `true` when Meta reported an expired or invalid access token (error code 190).
    var isExpiredToken: Bool {
        metaError?.code == 190
    }
}

protocol URLSessionDataFetching: Sendable {
    func data(from url: URL) async throws -> (Data, URLResponse)
}

extension URLSession: URLSessionDataFetching {}

protocol InstagramGraphClientProtocol: Sendable {
    func fetchGraphData(from urlString: String) async throws -> Data
}

extension InstagramGraphClientProtocol {
    /// Fetches `url`, decodes the body as `Response`, and maps it with `transform`.
    ///
    /// A decoding failure is turned into ``InstagramGraphServiceError/decodingFailed(type:body:)``,
    /// logged against `logURL`, and rethrown. An ``InstagramGraphServiceError`` thrown by `transform`
    /// (for example when a 2xx body is missing an expected object) passes through unchanged, and a
    /// fetch failure (network, cancellation, HTTP status, empty body) propagates as thrown — none of
    /// those are reported as a decoding failure.
    ///
    /// `decoder` defaults to ``Foundation/JSONDecoder/instagram()`` for the post responses that carry
    /// timestamps; a caller whose response has no dates passes a plain `JSONDecoder()`.
    func fetchDecoding<Response: Decodable, Value>(
        _ type: Response.Type,
        from url: String,
        logURL: String,
        decoder: JSONDecoder = .instagram(),
        transform: (Response) throws -> Value
    ) async throws -> Value {
        let data = try await fetchGraphData(from: url)
        do {
            return try transform(decoder.decode(Response.self, from: data))
        } catch let error as InstagramGraphServiceError {
            throw error
        } catch {
            let serviceError = instagramDecodingFailed(type: Response.self, data: data, underlying: error)
            InstagramGraphLogger.logFailure(serviceError, url: logURL)
            throw serviceError
        }
    }
}

final class InstagramGraphClient: InstagramGraphClientProtocol, Sendable {
    private let apiGraphVersion: String
    let session: any URLSessionDataFetching

    init(
        apiGraphVersion: String = ConnectedInsightsConfiguration.production.graphAPIVersion,
        session: any URLSessionDataFetching = InstagramGraphClient.makeDefaultSession()
    ) {
        self.apiGraphVersion = apiGraphVersion
        self.session = session
    }

    /// The default session, with no URL cache, so Graph API responses are always fetched fresh and
    /// nothing with a token in the URL is written to a shared cache.
    static func makeDefaultSession() -> URLSession {
        let configuration = URLSessionConfiguration.default
        configuration.urlCache = nil
        configuration.requestCachePolicy = .reloadIgnoringLocalCacheData
        return URLSession(configuration: configuration)
    }

    func fetchGraphData(from urlString: String) async throws -> Data {
        guard let url = URL(string: urlString) else {
            throw InstagramGraphServiceError.invalidURL(InstagramGraphLogRedactor.redacted(urlString))
        }

        InstagramGraphLogger.logRequest(version: apiGraphVersion, url: urlString)

        let data: Data
        let response: URLResponse
        do {
            (data, response) = try await session.data(from: url)
        } catch {
            // A cancelled call is cancellation, not a network failure. `URLError.cancelled` alone is
            // not enough: URLSession also sends it when the app's own certificate check refuses the
            // server, so key off the task's own cancellation instead.
            if Task.isCancelled || error is CancellationError {
                throw CancellationError()
            }
            guard let urlError = error as? URLError else { throw error }
            // A URLError carries the failing URL, with the access token in its query, inside its
            // userInfo. Rebuild it from the code alone so an app that logs the whole error cannot
            // write the token.
            throw InstagramGraphServiceError.networkError(URLError(urlError.code))
        }

        guard let httpResponse = response as? HTTPURLResponse else {
            throw InstagramGraphServiceError.networkError(URLError(.badServerResponse))
        }

        guard (200...299).contains(httpResponse.statusCode) else {
            let body = String(data: data, encoding: .utf8) ?? "<non-utf8 response>"
            // Keep enough of the redacted body that `metaError` can still decode Meta's error object
            // from a long response; the body is truncated only for display, in `errorDescription`.
            throw InstagramGraphServiceError.graphHTTPError(
                statusCode: httpResponse.statusCode,
                body: InstagramGraphLogRedactor.redacted(String(body.prefix(20_000)))
            )
        }

        guard !data.isEmpty else {
            throw InstagramGraphServiceError.emptyResponse
        }

        return data
    }
}

/// Builds a ``InstagramGraphServiceError/decodingFailed(type:body:)`` that names the failing key
/// or type — the most useful detail when Meta changes the response schema — alongside a redacted
/// preview of the body.
func instagramDecodingFailed(type: Any.Type, data: Data, underlying: Error) -> InstagramGraphServiceError {
    let preview = InstagramGraphLogger.responsePreview(data)
    let body: String
    if let decodingError = underlying as? DecodingError {
        body = "\(decodingError.instagramSummary) — \(preview)"
    } else {
        body = preview
    }
    return .decodingFailed(type: String(describing: type), body: body)
}

extension DecodingError {
    /// A concise, log-safe summary naming the failing coding path and reason.
    var instagramSummary: String {
        switch self {
        case let .keyNotFound(key, context):
            return "missing key '\(key.stringValue)' at \(context.codingPath.instagramPath)"
        case let .typeMismatch(type, context):
            return "type mismatch for \(type) at \(context.codingPath.instagramPath)"
        case let .valueNotFound(type, context):
            return "missing value for \(type) at \(context.codingPath.instagramPath)"
        case let .dataCorrupted(context):
            return "data corrupted at \(context.codingPath.instagramPath): \(context.debugDescription)"
        @unknown default:
            return "decoding failed"
        }
    }
}

private extension [CodingKey] {
    var instagramPath: String {
        isEmpty ? "<root>" : map(\.stringValue).joined(separator: ".")
    }
}

enum InstagramGraphLogRedactor {
    static func redacted(_ value: String) -> String {
        value.replacingOccurrences(
            of: #"access_token=[^&\s]+"#,
            with: "access_token=<redacted>",
            options: .regularExpression
        )
    }
}

enum InstagramGraphLogger {
    private static let logger = Logger(subsystem: "ConnectedInsights", category: "graph")

    static func logRequest(version: String, url: String) {
        logger.debug("Request \(version): \(InstagramGraphLogRedactor.redacted(url))")
    }

    static func logFailure(_ error: Error, url: String) {
        logger.error("Failure: \(error.localizedDescription) — \(InstagramGraphLogRedactor.redacted(url))")
    }

    static func responsePreview(_ data: Data) -> String {
        let body = String(data: data, encoding: .utf8) ?? "<non-utf8 response>"
        return InstagramGraphLogRedactor.redacted(String(body.prefix(1_500)))
    }
}
