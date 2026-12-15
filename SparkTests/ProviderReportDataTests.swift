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

    func testClaudeCarriesItsModelsProjectsAndSessions() {
        let session = SessionUsage(id: "s1", displayName: "app-a", tokens: 10, start: nil, duration: nil)
        let report = PeriodReport.build(
            rollups: [:], modelTotals: ["claude-opus-4-1": 10],
            topProjects: [ProjectUsage(key: "-work-app", displayName: "app", tokens: 10, cwd: "/work/app/")],
            topSessions: [session], sessionCount: 4, now: TestCalendar.date("2026-08-21", calendar: calendar), calendar: calendar
        )

        let data = ProviderReportData.claude(report, dayTokens: [:])

        XCTAssertEqual(data.models.map(\.label), ["Opus"])
        XCTAssertEqual(data.projects.map(\.id), ["/work/app"], "a project with a working directory is keyed by it")
        XCTAssertEqual(data.projects.first?.claudeKeys, ["-work-app"])
        XCTAssertEqual(data.topSessions.map(\.id), ["s1"])
        XCTAssertEqual(data.sessionCount, 4)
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

    func testAntigravitySumsItsDaysOverTheReportRangesWithoutProjects() {
        var shown = AntigravitySessionStats()
        shown.modelTokenTotals = ["agy-model": ModelTokenTotals(input: 200, output: 100), "idle": ModelTokenTotals()]
        shown.sessionCount = 2
        let antigravity = AntigravityReportData(
            dayTokens: ["2026-08-16": 300, "2026-08-09": 100, "2026-08-21": 50], shown: shown
        )

        let data = ProviderReportData.antigravity(antigravity, report: report(), calendar: calendar)

        XCTAssertEqual(data.provider, .antigravity)
        XCTAssertEqual(data.currentTokens, 300)
        XCTAssertEqual(data.previousTokens, 100)
        XCTAssertEqual(data.sessionCount, 2)
        XCTAssertEqual(data.models.map(\.label), ["agy-model"])
        XCTAssertEqual(data.models.first?.providers, [.antigravity])
        XCTAssertTrue(data.projects.isEmpty)
    }

    func testAntigravityWithoutScannedDataIsAllZero() {
        let data = ProviderReportData.antigravity(nil, report: report(), calendar: calendar)

        XCTAssertEqual(data.provider, .antigravity)
        XCTAssertEqual(data.currentTokens, 0)
        XCTAssertTrue(data.models.isEmpty)
    }
}
