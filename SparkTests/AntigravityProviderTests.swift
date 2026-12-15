import XCTest
@testable import Spark

@MainActor
final class AntigravityProviderTests: XCTestCase {
    override func tearDown() {
        UserDefaults.standard.removeObject(forKey: "antigravityLimitsEnabled")
    }

    func testAsAUsageSourceItIsShownOnlyWhenActive() {
        let active = AntigravityState(isAvailable: true)
        active.isEnabled = true
        let source: any UsageSource = active

        XCTAssertEqual(source.provider, .antigravity)
        XCTAssertTrue(source.isShown)

        active.isEnabled = false
        defer { active.isEnabled = true }
        XCTAssertFalse(source.isShown)
    }

    func testWithTheLimitsOffItHasNoSnapshotAndNothingToGoStale() {
        let state = AntigravityState(isAvailable: true)
        state.isEnabled = true
        state.readsLimits = false
        let source: any UsageSource = state

        XCTAssertNil(source.snapshot)
        XCTAssertFalse(source.connection.isStale(now: Date()))
        XCTAssertFalse(source.connection.isDisconnected)
    }

    func testWithTheLimitsOnItCountsAsStaleUntilTheFirstRead() {
        let state = AntigravityState(isAvailable: true)
        state.isEnabled = true
        state.readsLimits = true
        let source: any UsageSource = state

        XCTAssertNil(source.snapshot)
        XCTAssertTrue(source.connection.isStale(now: Date()))
    }

    func testMenuBarFallsBackToClaudeWhenAntigravityIsSelected() {
        let claude = ProviderSnapshot(provider: .claude, session: 40, weekly: 20, maxUtilization: 40)

        let reading = MenuBarReading.resolve(snapshots: [claude], value: "session", provider: .antigravity, locale: Locale(identifier: "en_US"))

        XCTAssertEqual(reading.provider, .claude)
        XCTAssertEqual(reading.value, 40)
    }

    func testOnlyClaudeAndCodexHavePlanLimits() {
        XCTAssertEqual(UsageProvider.allCases.filter(\.hasLimits), [.claude, .codex])
    }

    func testADaySplitNamesOnlyTheProvidersTheReportShows() {
        let day = ReportDay(
            date: TestCalendar.date("2026-10-14"), key: "2026-10-14", tokens: [.claude: 900_000, .antigravity: 100_000],
            isToday: false, isFuture: false, note: nil
        )

        XCTAssertEqual(ReportDayText.body(day, scope: .all), "1.0M tokens\nClaude 900.0K \u{00B7} Antigravity 100.0K")
    }

    func testTheSeriesCarriesTheShownProvidersInOrder() {
        let report = ReportFixtures.emptyReport()
        let data = [
            ProviderReportData.claude(report, dayTokens: [:]),
            ProviderReportData.antigravity(nil, report: report)
        ]

        let series = ReportDaySeries.make(
            data: data, scope: .all, start: TestCalendar.date("2026-08-14", calendar: ReportFixtures.calendar),
            end: TestCalendar.date("2026-08-20", calendar: ReportFixtures.calendar), calendar: ReportFixtures.calendar
        )

        XCTAssertEqual(series.providers, [.claude, .antigravity])
    }

    func testAScopeOfAntigravityAloneIsOnlyShownWithAnotherProvider() {
        XCTAssertEqual(ReportScoping.effective(.only(.antigravity), shown: [.claude, .antigravity]), .only(.antigravity))
        XCTAssertEqual(ReportScoping.effective(.only(.antigravity), shown: [.claude]), .only(.claude))
    }
}
