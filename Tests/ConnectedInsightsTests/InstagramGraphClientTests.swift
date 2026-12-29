import XCTest
@testable import ConnectedInsights

final class InstagramGraphClientTests: XCTestCase {

    func testFetchGraphData_whenResponseIs200_returnsData() async throws {
        let sut = InstagramGraphClient(session: FakeURLSession(
            result: .success((#"{"id":"123"}"#.data(using: .utf8)!, makeHTTPResponse(statusCode: 200)))
        ))

        let data = try await sut.fetchGraphData(from: "https://graph.facebook.com/v23.0/me")

        XCTAssertFalse(data.isEmpty)
    }

    func testFetchGraphData_whenURLIsInvalid_throwsInvalidURLError() async throws {
        let sut = InstagramGraphClient(session: FakeURLSession())

        // Empty string is one of the few inputs URL(string:) still rejects on modern Foundation.
        do {
            _ = try await sut.fetchGraphData(from: "")
            XCTFail("Expected invalidURL error")
        } catch let error as InstagramGraphServiceError {
            guard case .invalidURL = error else {
                XCTFail("Expected invalidURL, got \(error)")
                return
            }
        }
    }

    func testFetchGraphData_whenURLContainsToken_redactsTokenInInvalidURLError() async throws {
        let sut = InstagramGraphClient(session: FakeURLSession())

        // A scheme starting with a digit is rejected by URL(string:) per RFC 3986,
        // making this a reliable source of an invalid URL that also carries a token.
        do {
            _ = try await sut.fetchGraphData(from: "1nvalid://host?access_token=secret123")
            XCTFail("Expected invalidURL error")
        } catch let error as InstagramGraphServiceError {
            guard case .invalidURL(let urlString) = error else {
                XCTFail("Expected invalidURL, got \(error)")
                return
            }
            XCTAssertFalse(urlString.contains("secret123"))
            XCTAssertTrue(urlString.contains("<redacted>"))
        }
    }

    func testFetchGraphData_whenResponseIs401_throwsGraphHTTPError() async throws {
        let body = #"{"error":{"message":"Invalid token"}}"#.data(using: .utf8)!
        let sut = InstagramGraphClient(session: FakeURLSession(
            result: .success((body, makeHTTPResponse(statusCode: 401)))
        ))

        do {
            _ = try await sut.fetchGraphData(from: "https://graph.facebook.com/v23.0/me")
            XCTFail("Expected graphHTTPError")
        } catch let error as InstagramGraphServiceError {
            guard case .graphHTTPError(let statusCode, _) = error else {
                XCTFail("Expected graphHTTPError, got \(error)")
                return
            }
            XCTAssertEqual(statusCode, 401)
        }
    }

    func testFetchGraphData_whenResponseBodyIsEmpty_throwsEmptyResponseError() async throws {
        let sut = InstagramGraphClient(session: FakeURLSession(
            result: .success((Data(), makeHTTPResponse(statusCode: 200)))
        ))

        do {
            _ = try await sut.fetchGraphData(from: "https://graph.facebook.com/v23.0/me")
            XCTFail("Expected emptyResponse error")
        } catch let error as InstagramGraphServiceError {
            guard case .emptyResponse = error else {
                XCTFail("Expected emptyResponse, got \(error)")
                return
            }
        }
    }

    func testFetchGraphData_whenNetworkFails_throwsNetworkError() async throws {
        let sut = InstagramGraphClient(session: FakeURLSession(
            result: .failure(URLError(.notConnectedToInternet))
        ))

        do {
            _ = try await sut.fetchGraphData(from: "https://graph.facebook.com/v23.0/me")
            XCTFail("Expected networkError")
        } catch let error as InstagramGraphServiceError {
            guard case .networkError(let urlError) = error else {
                XCTFail("Expected networkError, got \(error)")
                return
            }
            XCTAssertEqual(urlError.code, .notConnectedToInternet)
        }
    }

    func testFetchGraphData_whenNetworkFails_neverCarriesTheTokenInTheThrownError() async throws {
        // A real URLError keeps the failing URL (with the access token) in its userInfo. The thrown
        // error must not, so an app that logs the whole error cannot leak the token.
        let token = "secret-token-abc123"
        let leakyError = URLError(
            .timedOut,
            userInfo: [
                NSURLErrorFailingURLStringErrorKey: "https://graph.facebook.com/v23.0/me?access_token=\(token)",
                NSURLErrorFailingURLErrorKey: URL(string: "https://graph.facebook.com/v23.0/me?access_token=\(token)")!
            ]
        )
        let sut = InstagramGraphClient(session: FakeURLSession(result: .failure(leakyError)))

        do {
            _ = try await sut.fetchGraphData(from: "https://graph.facebook.com/v23.0/me?access_token=\(token)")
            XCTFail("Expected networkError")
        } catch let error as InstagramGraphServiceError {
            guard case .networkError(let urlError) = error else {
                XCTFail("Expected networkError, got \(error)")
                return
            }
            XCTAssertEqual(urlError.code, .timedOut, "The error code must be preserved.")
            XCTAssertNil(urlError.failingURL, "The failing URL carries the token and must be dropped.")
            XCTAssertFalse("\(error)".contains(token), "The error's description must not contain the token.")
            XCTAssertFalse(error.localizedDescription.contains(token), "localizedDescription must not contain the token.")
            XCTAssertFalse("\((urlError as NSError).userInfo)".contains(token), "userInfo must not contain the token.")
        }
    }

    func testFetchGraphData_whenTheCallIsCancelled_throwsCancellationErrorNotNetworkError() async {
        let sut = InstagramGraphClient(session: FakeURLSession(result: .failure(CancellationError())))

        do {
            _ = try await sut.fetchGraphData(from: "https://graph.facebook.com/v23.0/me")
            XCTFail("Expected CancellationError")
        } catch is CancellationError {
            // expected
        } catch {
            XCTFail("A cancelled call must surface as CancellationError, got \(error)")
        }
    }

    func testFetchGraphData_whenURLErrorIsCancelledButTaskIsNot_stillThrowsNetworkError() async {
        // URLSession also sends URLError.cancelled when the app's own certificate check refuses the
        // server. Without an actual task cancellation that stays a network error, not cancellation.
        let sut = InstagramGraphClient(session: FakeURLSession(result: .failure(URLError(.cancelled))))

        do {
            _ = try await sut.fetchGraphData(from: "https://graph.facebook.com/v23.0/me")
            XCTFail("Expected networkError")
        } catch let error as InstagramGraphServiceError {
            guard case .networkError(let urlError) = error else {
                XCTFail("Expected networkError, got \(error)")
                return
            }
            XCTAssertEqual(urlError.code, .cancelled)
        } catch {
            XCTFail("Expected networkError, got \(error)")
        }
    }

    func testMetaError_decodesTheErrorObjectAndFlagsAnExpiredToken() {
        let body = #"{"error":{"message":"Error validating access token: Session has expired","type":"OAuthException","code":190,"error_subcode":463,"fbtrace_id":"abc"}}"#
        let error = InstagramGraphServiceError.graphHTTPError(statusCode: 400, body: body)

        let meta = error.metaError
        XCTAssertEqual(meta?.code, 190)
        XCTAssertEqual(meta?.subcode, 463)
        XCTAssertEqual(meta?.type, "OAuthException")
        XCTAssertEqual(meta?.message, "Error validating access token: Session has expired")
        XCTAssertTrue(error.isExpiredToken)
    }

    func testMetaError_isNilWhenTheBodyIsNotMetaError() {
        let error = InstagramGraphServiceError.graphHTTPError(statusCode: 500, body: "<non-utf8 response>")
        XCTAssertNil(error.metaError)
        XCTAssertFalse(error.isExpiredToken)
    }

    func testMetaError_isNilForNonHTTPErrors() {
        XCTAssertNil(InstagramGraphServiceError.emptyResponse.metaError)
        XCTAssertFalse(InstagramGraphServiceError.emptyResponse.isExpiredToken)
    }

    func testFetchGraphData_whenErrorBodyIsLong_stillExposesExpiredToken() async throws {
        // The code 190 sits after a long message, past the old 1,500-char cut. The error must still
        // keep enough of the body for isExpiredToken to be true.
        let longMessage = String(repeating: "x", count: 2000)
        let body = "{\"error\":{\"message\":\"\(longMessage)\",\"type\":\"OAuthException\",\"code\":190,\"error_subcode\":463}}"
        XCTAssertGreaterThan(body.count, 1500)
        let sut = InstagramGraphClient(session: FakeURLSession(
            result: .success((body.data(using: .utf8)!, makeHTTPResponse(statusCode: 400)))
        ))

        do {
            _ = try await sut.fetchGraphData(from: "https://graph.facebook.com/v23.0/me")
            XCTFail("Expected graphHTTPError")
        } catch let error as InstagramGraphServiceError {
            XCTAssertEqual(error.metaError?.code, 190)
            XCTAssertTrue(error.isExpiredToken, "A long 190 body must still be recognized as an expired token.")
        }
    }

    func testDefaultClient_usesASessionWithNoURLCache() throws {
        // Assert through the client, so reverting its default back to URLSession.shared would fail.
        let sut = InstagramGraphClient()
        let session = try XCTUnwrap(sut.session as? URLSession, "Default client should use a URLSession.")
        XCTAssertNil(session.configuration.urlCache, "Graph responses must not be cached.")
        XCTAssertEqual(session.configuration.requestCachePolicy, .reloadIgnoringLocalCacheData)
    }
}

private func makeHTTPResponse(statusCode: Int) -> HTTPURLResponse {
    HTTPURLResponse(
        url: URL(string: "https://graph.facebook.com")!,
        statusCode: statusCode,
        httpVersion: nil,
        headerFields: nil
    )!
}

private struct FakeURLSession: URLSessionDataFetching {
    var result: Result<(Data, URLResponse), Error> = .success((Data(), URLResponse()))

    func data(from url: URL) async throws -> (Data, URLResponse) {
        try result.get()
    }
}
