@testable import Spark
import XCTest

/// The report covers closed days only: the range, and with it the activity days, the scans and the cost,
/// ends yesterday for the current period, so the title names what the figures count.
final class PeriodReportCalendarTests: XCTestCase {
    private let calendar = TestCalendar.berlin()

    private func date(_ day: String) -> Date {
        TestCalendar.date(day, calendar: calendar)
    }

    private func key(_ date: Date) -> String { TranscriptCache.dayKey(for: date, calendar: calendar) }

    private func report(period: ReportPeriod, offset: Int = 0) -> PeriodReport {
        PeriodReport.build(
            rollups: [:],
            dayTokens: ["2026-08-21": 5], period: period, periodOffset: offset, now: date("2026-08-21"), calendar: calendar
        )
    }

    func testCurrentWeekEndsYesterday() {
        let result = report(period: .week)
        XCTAssertEqual(key(result.rangeStart), "2026-08-14")
        XCTAssertEqual(key(result.rangeEnd), "2026-08-20")
    }

    func testCurrentMonthRunsFromTheFirstToYesterday() {
        let result = report(period: .month)
        XCTAssertEqual(key(result.rangeStart), "2026-08-01")
        XCTAssertEqual(key(result.rangeEnd), "2026-08-20")
    }

    func testPastPeriodKeepsItsRange() {
        let result = report(period: .month, offset: 1)
        XCTAssertEqual(key(result.rangeStart), "2026-07-01")
        XCTAssertEqual(key(result.rangeEnd), "2026-07-31")
    }
}
