import XCTest
@testable import Spark

final class RateLimitBackoffTests: XCTestCase {
    func testDoublesFromTenMinutesAndCapsAtAnHour() {
        let minutes = (1...5).map { AppState.rateLimitBackoff(attempt: $0) / 60 }
        XCTAssertEqual(minutes, [10, 20, 40, 60, 60])
    }

    func testTreatsNonPositiveAttemptsAsTheFirst() {
        XCTAssertEqual(AppState.rateLimitBackoff(attempt: 0), 600)
    }
}
