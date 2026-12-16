import XCTest
@testable import Spark

extension PeriodReportTests {
    // MARK: - Month window boundaries

    func testCurrentMonthSumsFromTheFirstOfTheMonthThroughYesterday() {
        let report = build([
            "2026-07-31": DailyRollup(sessionCount: 1, input: 999), // last day of the previous month
            "2026-08-01": DailyRollup(sessionCount: 1, input: 10),
            "2026-08-20": DailyRollup(sessionCount: 1, input: 20)
        ], period: .month, now: "2026-08-21")

        XCTAssertEqual(report.currentPeriodTokens, 30)
    }

    func testCurrentMonthEndsTodayWhenTodayIsAlreadyClosed() {
        let report = build(["2026-08-21": DailyRollup(sessionCount: 1, input: 5)], period: .month, now: "2026-08-21")

        XCTAssertEqual(report.currentPeriodTokens, 5)
    }

    func testPastMonthSpansTheFullCalendarMonth() {
        let report = build([
            "2026-07-01": DailyRollup(sessionCount: 1, input: 10), // first day of July
            "2026-07-31": DailyRollup(sessionCount: 1, input: 20), // last day of July
            "2026-06-30": DailyRollup(sessionCount: 1, input: 999), // last day of June — excluded
            "2026-08-01": DailyRollup(sessionCount: 1, input: 999) // first day of August — excluded
        ], period: .month, offset: 1, now: "2026-08-21")

        XCTAssertEqual(report.currentPeriodTokens, 30)
        XCTAssertEqual(dayString(report.rangeStart), "2026-07-01")
        XCTAssertEqual(dayString(report.rangeEnd), "2026-07-31")
    }

    func testPreviousMonthIsTheCalendarMonthBeforeTheShownOne() {
        let report = build([
            "2026-06-15": DailyRollup(sessionCount: 1, input: 40), // June — previous month relative to July
            "2026-07-15": DailyRollup(sessionCount: 1, input: 30) // shown month: July
        ], period: .month, offset: 1, now: "2026-08-21")

        XCTAssertEqual(report.currentPeriodTokens, 30)
        XCTAssertEqual(report.previousPeriodTokens, 40)
    }

    func testMonthWindowEndIsYesterdayForTheCurrentMonthAndTheLastDayForAPastOne() {
        XCTAssertEqual(windowEnd([:], period: .month, now: "2026-08-21"), "2026-08-20")
        XCTAssertEqual(windowEnd([:], period: .month, offset: 1, now: "2026-08-21"), "2026-07-31")
    }

    func testMonthWindowStartIsTheFirstOfTheShownMonth() {
        XCTAssertEqual(windowStart([:], period: .month, now: "2026-08-21"), "2026-08-01")
        XCTAssertEqual(windowStart([:], period: .month, offset: 1, now: "2026-08-21"), "2026-07-01")
        XCTAssertEqual(windowStart([:], period: .month, offset: 2, now: "2026-08-21"), "2026-06-01")
    }

    func testHasEarlierPeriodForMonthsLooksAcrossMonthBoundaries() {
        let rollups = ["2026-06-15": DailyRollup(sessionCount: 1, input: 5)]

        // Shown month at offset 0 is August — June predates it.
        XCTAssertTrue(
            PeriodReport.hasEarlierPeriod(period: .month, periodOffset: 0, rollups: rollups, now: date("2026-08-21"), calendar: calendar)
        )

        // Shown month at offset 2 is June itself — nothing predates its own month.
        XCTAssertFalse(
            PeriodReport.hasEarlierPeriod(period: .month, periodOffset: 2, rollups: rollups, now: date("2026-08-21"), calendar: calendar),
            "a rollup inside the shown month itself is not \"earlier\" than that month"
        )
    }

    func testHasEarlierPeriodForMonthsDoesNotCountTheImmediatelyFollowingMonth() {
        // A rollup in July must not count as "earlier" than June, the shown month at offset 2.
        let rollups = ["2026-07-15": DailyRollup(sessionCount: 1, input: 5)]

        XCTAssertFalse(
            PeriodReport.hasEarlierPeriod(period: .month, periodOffset: 2, rollups: rollups, now: date("2026-08-21"), calendar: calendar)
        )
    }

    func testCacheHitRateWorksForMonthPeriodToo() {
        let report = build([
            "2026-08-05": DailyRollup(sessionCount: 1, cacheCreation: 10, cacheRead: 90)
        ], period: .month, now: "2026-08-21")

        XCTAssertEqual(report.cacheHitRate ?? .nan, 0.9, accuracy: 0.001)
    }

    // MARK: - Month edge cases: day 1, February, year rollover

    /// On the 1st of the month, before today has closed, the month's window has no closed days
    /// at all — `rangeEnd` lands one day before `rangeStart`. `isEmptyWindow` exists precisely
    /// so the view can detect this and skip a misleading "0 tokens, down 100%".
    func testDayOneOfAMonthBeforeItClosesHasAnEmptyWindow() {
        let report = build([:], period: .month, now: "2026-03-01")

        XCTAssertEqual(report.currentPeriodTokens, 0)
        XCTAssertTrue(report.isEmptyWindow)
        XCTAssertTrue(report.rangeEnd < report.rangeStart)
    }

    func testFebruaryInALeapYearSpansTwentyNineDays() {
        // now = 2024-03-15, offset 1 -> shown month is February 2024 (a leap year).
        let end = windowEnd([:], period: .month, offset: 1, now: "2024-03-15")

        XCTAssertEqual(end, "2024-02-29")
    }

    func testFebruaryInANonLeapYearSpansTwentyEightDays() {
        let end = windowEnd([:], period: .month, offset: 1, now: "2023-03-15")

        XCTAssertEqual(end, "2023-02-28")
    }

    func testMonthNavigationRollsOverTheYearBoundary() {
        // now = 2026-01-15, offset 1 -> shown month is December of the previous year.
        XCTAssertEqual(windowStart([:], period: .month, offset: 1, now: "2026-01-15"), "2025-12-01")
        XCTAssertEqual(windowEnd([:], period: .month, offset: 1, now: "2026-01-15"), "2025-12-31")
    }

    func testHasEarlierPeriodForMonthsWorksAcrossTheYearBoundary() {
        let rollups = ["2025-11-15": DailyRollup(sessionCount: 1, input: 5)]

        XCTAssertTrue(
            PeriodReport.hasEarlierPeriod(period: .month, periodOffset: 1, rollups: rollups, now: date("2026-01-15"), calendar: calendar)
        )
    }

    /// Regression for a bug where the day-accumulation loop advanced by adding a day to the
    /// *previous result* instead of re-deriving from a fixed anchor: `date(byAdding:)` preserves
    /// wall-clock time, so once a DST transition shifted the cursor off midnight, the `day <=
    /// endDay` loop guard terminated one iteration early and silently dropped the period's last
    /// day. Santiago's fall-back transition happens at local midnight, which is exactly the case
    /// that broke.
    func testMonthSummingSurvivesADaylightSavingTransitionAtMidnight() {
        var santiago = Calendar(identifier: .gregorian)
        // swiftlint:disable:next force_unwrapping
        santiago.timeZone = TimeZone(identifier: "America/Santiago")!

        var rollups: [String: DailyRollup] = [:]
        for day in 1...30 {
            rollups[String(format: "2026-09-%02d", day)] = DailyRollup(sessionCount: 1, input: 1)
        }

        let report = PeriodReport.build(
            rollups: rollups,
            period: .month,
            periodOffset: 1,
            now: date("2026-10-15"),
            calendar: santiago
        )

        XCTAssertEqual(report.currentPeriodTokens, 30, "every day of September, including the 30th, must be summed")
    }
}
