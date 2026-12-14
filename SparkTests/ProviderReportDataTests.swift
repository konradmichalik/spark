import XCTest
@testable import Spark

final class ProviderReportDataTests: XCTestCase {

    private let calendar = TestCalendar.berlin()

    /// Week of 2026-08-14 to 2026-08-20, previous week 08-07 to 08-13.
    private func report() -> PeriodReport {
        PeriodReport.build(
            rollups: [
                "2026-08-15": DailyRollup(sessionCount: 1, input: 1000),
                "2026-08-08": DailyRollup(sessionCount: 1, input: 500)
            ],
            now: TestCalendar.date("2026-08-21", calendar: calendar), calendar: calendar
        )
    }

    func testClaudeTakesItsPeriodsAndTheGivenDays() {
        let data = ProviderReportData.claude(report(), dayTokens: ["2026-08-15": 1000])

        XCTAssertEqual(data.provider, .claude)
        XCTAssertEqual(data.currentTokens, 1000)
        XCTAssertEqual(data.previousTokens, 500)
        XCTAssertEqual(data.dayTokens, ["2026-08-15": 1000])
    }

    func testCodexSumsItsDaysOverTheReportRanges() {
        let codex = CodexReportData(
            dayTokens: ["2026-08-16": 300, "2026-08-09": 100, "2026-08-21": 50, "2026-08-01": 999],
            modelTokens: ["gpt-5.5": 300, "idle": 0], projectTokens: ["/work/codex/": 400, "/work/idle": 0], sessionCount: 3
        )

        let data = ProviderReportData.codex(codex, report: report(), calendar: calendar)

        XCTAssertEqual(data.currentTokens, 300, "today and days before the previous week stay out")
        XCTAssertEqual(data.previousTokens, 100)
        XCTAssertEqual(data.sessionCount, 3)
        XCTAssertEqual(data.models.map(\.label), ["gpt-5.5"])
        XCTAssertEqual(data.projects.map(\.id), ["/work/codex"], "the trailing slash is normalised")
        XCTAssertEqual(data.projects.first?.providers, [.codex])
    }

    func testCodexWithoutScannedDataIsAllZero() {
        let data = ProviderReportData.codex(nil, report: report(), calendar: calendar)

        XCTAssertEqual(data.provider, .codex)
        XCTAssertEqual(data.currentTokens, 0)
        XCTAssertEqual(data.previousTokens, 0)
        XCTAssertTrue(data.models.isEmpty)
        XCTAssertTrue(data.projects.isEmpty)
    }
}
