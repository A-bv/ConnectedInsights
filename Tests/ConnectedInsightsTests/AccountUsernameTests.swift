import XCTest
@testable import ConnectedInsights

@MainActor
final class AccountUsernameTests: XCTestCase {
    // MARK: - Account Username Validation

    func testAccountUsername_acceptsValidHandleAndNormalizes() throws {
        XCTAssertEqual(try InstagramAccountUsername.validated("nat_geo.99"), "nat_geo.99")
        XCTAssertEqual(try InstagramAccountUsername.validated("@packtags"), "packtags")
        XCTAssertEqual(try InstagramAccountUsername.validated("  spaced  "), "spaced")
    }

    func testAccountUsername_rejectsMalformedAndInjectionHandles() {
        let invalid = ["", "bad name", "a)b", "a&b", "a=b", "a+b", "a/b", String(repeating: "a", count: 31)]
        for handle in invalid {
            XCTAssertThrowsError(try InstagramAccountUsername.validated(handle)) { error in
                guard case InstagramGraphServiceError.invalidAccountUsername = error else {
                    return XCTFail("Expected invalidAccountUsername for \"\(handle)\", got \(error)")
                }
            }
        }
    }

}
