import XCTest
@testable import Spark

final class RolledUpBreakdownTests: XCTestCase {
    private let early = Date(timeIntervalSince1970: 1_000)
    private let late = Date(timeIntervalSince1970: 90_000)

    private func detail(project: String, input: Int, session: String, activity: ActivitySpan? = nil) -> DayDetail {
        DayDetail(
            models: ["claude-opus-4-6": ModelTokenTotals(input: input, cacheRead: 1_000)],
            projects: [project: ProjectTokenTotals(input: input, cacheRead: 1_000)],
            projectPaths: [project: "/Users/me/\(project.dropFirst())"],
            topSessions: [RolledUpSession(id: session, projectKey: project, real: input, activity: activity)]
        )
    }

    private func day(_ key: String) -> Date {
        let formatter = DateFormatter()
        formatter.dateFormat = "yyyy-MM-dd"
        return formatter.date(from: key) ?? Date()
    }

    func testDetailsCoverOnlyDaysInsideTheWindowThatCarryOne() {
        let rollups = [
            "2026-01-04": DailyRollup(sessionCount: 1, input: 1, detail: DayDetail()),
            "2026-01-05": DailyRollup(sessionCount: 1, input: 1, detail: DayDetail()),
            "2026-01-06": DailyRollup(sessionCount: 1, input: 1),
            "2026-01-08": DailyRollup(sessionCount: 1, input: 1, detail: DayDetail())
        ]

        let details = DailyRollup.details(in: rollups, from: day("2026-01-05"), through: day("2026-01-07"), missingFrom: [:])

        XCTAssertEqual(Set(details.keys), ["2026-01-05"])
    }

    /// Days whose transcripts are all still there keep the live scan's exact session ranking.
    func testDetailsLeaveOutDaysTheLiveScanStillCoversInFull() {
        let rollups = [
            "2026-01-05": DailyRollup(sessionCount: 1, input: 100, detail: DayDetail()),
            "2026-01-06": DailyRollup(sessionCount: 1, input: 100, detail: DayDetail()),
            "2026-01-07": DailyRollup(sessionCount: 1, input: 100, detail: DayDetail())
        ]
        let live = ["2026-01-05": 100, "2026-01-06": 40]

        let details = DailyRollup.details(in: rollups, from: day("2026-01-05"), through: day("2026-01-07"), missingFrom: live)

        XCTAssertEqual(Set(details.keys), ["2026-01-06", "2026-01-07"])
    }

    func testWeekWhoseTranscriptsAreGoneStillShowsTopProjectsAndTheModelSplit() {
        let stats = LiveStats.empty(period: .week).addingBreakdown(of: [
            detail(project: "-app", input: 100, session: "s1"),
            detail(project: "-web", input: 30, session: "s2")
        ])

        XCTAssertEqual(stats.topProjects(limit: 10).map(\.displayName), ["app", "web"])
        XCTAssertEqual(stats.topProjects(limit: 10).map(\.tokens), [100, 30])
        XCTAssertEqual(stats.topProjects(limit: 10).first?.cwd, "/Users/me/app")
        XCTAssertEqual(stats.modelTotals, ["claude-opus-4-6": 130])
    }

    /// The model cost estimate prices this split, cache reads included.
    func testRolledUpDaysAddToTheFullModelSplitBehindTheModelCost() {
        let stats = LiveStats.empty(period: .week).addingBreakdown(of: [
            detail(project: "-app", input: 100, session: "s1"),
            detail(project: "-web", input: 30, session: "s2")
        ])

        XCTAssertEqual(stats.modelTokenTotals, ["claude-opus-4-6": ModelTokenTotals(input: 130, cacheRead: 2_000)])
        XCTAssertEqual(stats.projectModelTotals, [:], "project cost stays with the live scan")
    }

    func testLiveAndRolledUpDaysAddUpPerProjectAndSession() {
        let live = LiveStats(
            period: .week, messageCount: 1, sessionCount: 1, inputTokens: 5, outputTokens: 0, cacheCreationTokens: 0, cacheReadTokens: 0,
            modelTotals: ["claude-opus-4-6": 5],
            projectTotals: ["-app": 5],
            sessionTotals: ["s1": SessionTotals(projectKey: "-app", real: 5, activity: ActivitySpan(first: late, last: late))]
        )

        let stats = live.addingBreakdown(of: [
            detail(project: "-app", input: 100, session: "s1", activity: ActivitySpan(first: early, last: early))
        ])

        XCTAssertEqual(stats.projectTotals, ["-app": 105])
        XCTAssertEqual(stats.modelTotals, ["claude-opus-4-6": 105])
        XCTAssertEqual(stats.topSessions(limit: 10).map(\.tokens), [105])
        XCTAssertEqual(stats.topSessions(limit: 10).first?.start, early)
        XCTAssertEqual(stats.topSessions(limit: 10).first?.duration, late.timeIntervalSince(early))
        XCTAssertEqual(stats.inputTokens, 5, "totals and counts keep coming from the live scan")
    }
}
