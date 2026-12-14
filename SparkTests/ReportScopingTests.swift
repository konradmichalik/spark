@testable import Spark
import XCTest

final class ReportScopingTests: XCTestCase {
    private let calendar = TestCalendar.berlin()

    private func date(_ day: String) -> Date {
        TestCalendar.date(day, calendar: calendar)
    }

    /// Week of 2026-08-14 to 2026-08-20 (today 2026-08-21 not rolled up), previous week 08-07 to 08-13.
    private func report(claudeCurrent: Int, claudePrevious: Int) -> PeriodReport {
        PeriodReport.build(
            rollups: [
                "2026-08-15": DailyRollup(sessionCount: 1, input: claudeCurrent),
                "2026-08-08": DailyRollup(sessionCount: 1, input: claudePrevious)
            ],
            now: date("2026-08-21"), calendar: calendar
        )
    }

    private let codex = CodexReportData(
        dayTokens: ["2026-08-16": 300, "2026-08-09": 100, "2026-08-21": 50, "2026-08-01": 999],
        modelTokens: ["gpt-5.5": 300, "gpt-5.5-codex": 100],
        projectTokens: ["/work/codex": 400]
    )

    func testHiddenCodexForcesClaude() {
        XCTAssertEqual(ReportScoping.effective(.all, shown: [.claude]), .only(.claude))
        XCTAssertEqual(ReportScoping.effective(.only(.codex), shown: [.claude]), .only(.claude))
        XCTAssertEqual(ReportScoping.effective(.only(.codex), shown: [.claude, .codex]), .only(.codex))
        XCTAssertEqual(ReportScoping.effective(.all, shown: [.claude, .codex]), .all)
        XCTAssertEqual(ReportScoping.effective(.all, shown: [.claude, .antigravity]), .all)
        XCTAssertEqual(ReportScoping.effective(.only(.antigravity), shown: [.claude, .codex]), .only(.claude))
        XCTAssertEqual(ReportScoping.effective(.only(.claude), shown: [.claude, .codex]), .only(.claude))
    }

    func testDayTokensCombineByScope() {
        let claude = ["a": 10, "b": 5]
        let other = ["b": 1, "c": 2]
        let data = ReportFixtures.days(claude, codex: other)
        XCTAssertEqual(ReportScoping.dayTokens(.all, data: data), ["a": 10, "b": 6, "c": 2])
        XCTAssertEqual(ReportScoping.dayTokens(.only(.claude), data: data), claude)
        XCTAssertEqual(ReportScoping.dayTokens(.only(.codex), data: data), other)
    }

    func testTotalsPerScope() {
        let report = report(claudeCurrent: 1000, claudePrevious: 500)
        let claudeOnly = ReportScoping.totals(.only(.claude), data: ReportFixtures.periods(report, codex: codex, calendar: calendar))
        XCTAssertEqual(claudeOnly.current, 1000)
        XCTAssertEqual(claudeOnly.trendPercent, 100)
        let all = ReportScoping.totals(.all, data: ReportFixtures.periods(report, codex: codex, calendar: calendar))
        XCTAssertEqual(all.current, 1300, "Codex tokens of today and of before the previous week stay out")
        XCTAssertEqual(all.previous, 600)
        XCTAssertEqual(all.trendPercent ?? 0, 116.666, accuracy: 0.01)
        let codexOnly = ReportScoping.totals(.only(.codex), data: ReportFixtures.periods(report, codex: codex, calendar: calendar))
        XCTAssertEqual([codexOnly.current, codexOnly.previous], [300, 100])
        XCTAssertEqual(codexOnly.trendPercent, 200)
    }

    func testNoPreviousCodexTokensMeansNoTrend() {
        let report = report(claudeCurrent: 1000, claudePrevious: 0)
        let onlyCurrent = CodexReportData(dayTokens: ["2026-08-16": 300], modelTokens: [:])
        XCTAssertNil(ReportScoping.totals(.only(.codex), data: ReportFixtures.periods(report, codex: onlyCurrent, calendar: calendar)).trendPercent)
        XCTAssertNil(ReportScoping.totals(.all, data: ReportFixtures.periods(report, codex: onlyCurrent, calendar: calendar)).trendPercent)
    }

    func testUnloadedCodexCountsAsNothing() {
        let report = report(claudeCurrent: 1000, claudePrevious: 500)
        XCTAssertEqual(ReportScoping.totals(.all, data: ReportFixtures.periods(report, codex: nil, calendar: calendar)).current, 1000)
    }

    func testScopeIncludesTheProvidersItAddsUp() {
        XCTAssertTrue(ReportScope.only(.claude).includes(.claude))
        XCTAssertFalse(ReportScope.only(.claude).includes(.codex))
        XCTAssertTrue(ReportScope.all.includes(.claude))
        XCTAssertTrue(ReportScope.all.includes(.codex))
        XCTAssertFalse(ReportScope.only(.codex).includes(.claude))
    }

    func testCostNoteGivesTheReasonOutsideClaude() {
        XCTAssertNil(ReportScoping.costNote(.only(.claude)))
        XCTAssertEqual(ReportScoping.costNote(.all), "Claude only")
        XCTAssertEqual(ReportScoping.costNote(.only(.codex)), "Not calculated for Codex")
    }

    func testProvidersOfAScopeClaudeFirst() {
        XCTAssertEqual(ReportScope.all.providers, [.claude, .codex, .antigravity])
        XCTAssertEqual(ReportScope.only(.claude).providers, [.claude])
        XCTAssertEqual(ReportScope.only(.codex).providers, [.codex])
        XCTAssertEqual(ReportScope.options(shown: [.claude, .codex]).map(\.segmentLabel), ["All", "Claude", "Codex"])
        XCTAssertEqual(ReportScope.options(shown: [.claude]).map(\.segmentLabel), ["All", "Claude"])
    }

    func testCostTooltipNamesClaudeOnlyInAll() {
        XCTAssertEqual(ReportScoping.costTooltip("Estimated.", scope: .all), "Claude only. Estimated.")
        XCTAssertEqual(ReportScoping.costTooltip("Estimated.", scope: .only(.claude)), "Estimated.")
    }

    func testModelRowsMergeLargestFirst() {
        let claudeRows = ModelRow.rows(from: ["claude-opus-4-5": 200, "claude-sonnet-4-5": 50])
        let all = ReportScoping.modelRows(.all, data: ReportFixtures.data(models: claudeRows, codex: codex))
        XCTAssertEqual(all.map(\.tokens), [300, 200, 100, 50])
        XCTAssertEqual(all.map(\.label), ["gpt-5.5", "Opus", "gpt-5.5-codex", "Sonnet"])
        let data = ReportFixtures.data(models: claudeRows, codex: codex)
        XCTAssertEqual(ReportScoping.modelRows(.only(.codex), data: data).map(\.label), ["gpt-5.5", "gpt-5.5-codex"])
        XCTAssertEqual(ReportScoping.modelRows(.only(.claude), data: data).map(\.label), ["Opus", "Sonnet"])
    }

    func testModelRowsCarryTheirProvider() {
        let claudeRows = ModelRow.rows(from: ["claude-opus-4-5": 200, "claude-sonnet-4-5": 50])
        let all = ReportScoping.modelRows(.all, data: ReportFixtures.data(models: claudeRows, codex: codex))
        XCTAssertEqual(all.map(\.providers), [[.codex], [.claude], [.codex], [.claude]])
    }

    private let claudeProjects = [
        ProjectUsage(key: "-work-shared", displayName: "shared", tokens: 200, cwd: "/work/shared"),
        ProjectUsage(key: "-work-claude", displayName: "claude", tokens: 300, cwd: "/work/claude"),
        ProjectUsage(key: "-old-thing", displayName: "thing", tokens: 50)
    ]

    private let codexProjects = CodexReportData(
        dayTokens: [:], modelTokens: [:], projectTokens: ["/work/shared/": 150, "/work/codex": 400, "/work/idle": 0]
    )

    func testAProjectBothProvidersWorkedInIsOneRowInAll() {
        let rows = ReportScoping.projectRows(.all, data: ReportFixtures.data(projects: claudeProjects, codex: codexProjects))

        XCTAssertEqual(rows.map(\.id), ["/work/codex", "/work/shared", "/work/claude", "-old-thing"])
        XCTAssertEqual(rows.map(\.name), ["codex", "shared", "claude", "thing"])
        XCTAssertEqual(rows.map(\.tokens), [400, 350, 300, 50])
        XCTAssertEqual(rows.map(\.providers), [[.codex], [.claude, .codex], [.claude], [.claude]])
        XCTAssertEqual(rows.map(\.path), ["/work/codex", "/work/shared", "/work/claude", nil])
        XCTAssertEqual(rows.map(\.claudeKeys), [[], ["-work-shared"], ["-work-claude"], ["-old-thing"]])
    }

    func testProjectRowsOfOneProvider() {
        let claudeRows = ReportScoping.projectRows(.only(.claude), data: ReportFixtures.data(projects: claudeProjects, codex: codexProjects))
        XCTAssertEqual(claudeRows.map(\.name), ["claude", "shared", "thing"])
        XCTAssertEqual(claudeRows.map(\.providers), [[.claude], [.claude], [.claude]])

        let codexRows = ReportScoping.projectRows(.only(.codex), data: ReportFixtures.data(projects: claudeProjects, codex: codexProjects))
        XCTAssertEqual(codexRows.map(\.name), ["codex", "shared"])
        XCTAssertEqual(codexRows.map(\.tokens), [400, 150])
        XCTAssertEqual(codexRows.map(\.path), ["/work/codex", "/work/shared"])
        XCTAssertEqual(ReportScoping.projectRows(.only(.codex), data: ReportFixtures.data(projects: claudeProjects, codex: nil)).count, 0)
    }

    func testCodexReportDataKnowsUse() {
        XCTAssertTrue(codex.hasUse)
        XCTAssertFalse(CodexReportData(dayTokens: [:], modelTokens: [:]).hasUse)
    }

    func testCachedCodexDataOnlyBelongsToTheSamePeriod() {
        XCTAssertEqual(ReportScoping.codexData(codex, loadedFor: "week-1", wanted: "week-1"), codex)
        XCTAssertNil(ReportScoping.codexData(codex, loadedFor: "week-1", wanted: "week-2"))
        XCTAssertNil(ReportScoping.codexData(nil, loadedFor: "week-1", wanted: "week-1"))
        XCTAssertNil(ReportScoping.codexData(codex, loadedFor: nil, wanted: "week-1"))
    }

    func testActiveDaysCountsOnlyDaysWithUseInsideTheRange() {
        let tokens = ["2026-08-09": 5, "2026-08-10": 0, "2026-08-11": 7, "2026-08-12": 9, "2026-08-20": 1]
        let count = ReportScoping.activeDays(
            tokens, from: TestCalendar.date("2026-08-10"), to: TestCalendar.date("2026-08-12"), calendar: TestCalendar.berlin()
        )
        XCTAssertEqual(count, 2)
    }

    func testPersistedDaysKeepRolledUpDaysWhoseTranscriptsAreGone() {
        let rollups = [
            "2026-08-01": DailyRollup(sessionCount: 1, input: 10, output: 5, cacheRead: 999),
            "2026-08-02": DailyRollup(sessionCount: 1, input: 7)
        ]
        let days = ReportScoping.persistedDayTokens(rollups: rollups, live: ["2026-08-02": 7, "2026-08-03": 4])
        XCTAssertEqual(days, ["2026-08-01": 15, "2026-08-02": 7, "2026-08-03": 4])
    }
}
