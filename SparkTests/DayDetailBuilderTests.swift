import XCTest
@testable import Spark

final class DayDetailBuilderTests: XCTestCase {
    private let projectsDir = URL(fileURLWithPath: "/home/.claude/projects")
    private let day = "2026-01-05"
    private let today = "2026-01-10"

    private func path(_ project: String, _ rest: String) -> String {
        projectsDir.appendingPathComponent(project).appendingPathComponent(rest).path
    }

    private func file(
        _ buckets: [String: DayAggregate], cwd: String? = nil, activity: ActivitySpan? = nil
    ) -> FileParseCache {
        FileParseCache(
            mtime: Date(), size: 1, parsedByteOffset: 1, dailyBuckets: buckets, discoveredCwd: cwd, activity: activity
        )
    }

    private func bucket(_ session: String, input: Int, model: String = "claude-opus-4-6") -> DayAggregate {
        DayAggregate(sessionIds: [session], input: input, perModel: [model: ModelTokenTotals(input: input)])
    }

    private func closedDays(_ files: [String: FileParseCache], limit: Int = 10) -> [String: ClosedDay] {
        DayDetailBuilder.closedDays(files: files, today: today, sessionLimit: limit)
    }

    func testSplitsADayByProjectAndModel() {
        let files = [
            path("-Users-me-app", "s1.jsonl"): file([day: bucket("s1", input: 100)], cwd: "/Users/me/app"),
            path("-Users-me-app", "s2.jsonl"): file([day: bucket("s2", input: 20, model: "claude-sonnet-4-5")]),
            path("-Users-me-web", "s3.jsonl"): file([day: bucket("s3", input: 5)])
        ]

        let closed = closedDays(files)[day]

        XCTAssertEqual(closed?.aggregate.input, 125)
        XCTAssertEqual(closed?.aggregate.sessionIds, ["s1", "s2", "s3"])
        XCTAssertEqual(closed?.detail.projects, [
            "-Users-me-app": ProjectTokenTotals(input: 120),
            "-Users-me-web": ProjectTokenTotals(input: 5)
        ])
        XCTAssertEqual(closed?.detail.models, [
            "claude-opus-4-6": ModelTokenTotals(input: 105),
            "claude-sonnet-4-5": ModelTokenTotals(input: 20)
        ])
        XCTAssertEqual(closed?.detail.projectPaths, ["-Users-me-app": "/Users/me/app"])
    }

    func testCountsASubagentTranscriptToItsSession() {
        let early = Date(timeIntervalSince1970: 1_000)
        let late = Date(timeIntervalSince1970: 5_000)
        let files = [
            path("-Users-me-app", "s1.jsonl"): file([day: bucket("s1", input: 100)], activity: ActivitySpan(first: early, last: early)),
            path("-Users-me-app", "s1/subagents/agent-a.jsonl"): file(
                [day: bucket("s1", input: 30)], activity: ActivitySpan(first: late, last: late)
            )
        ]

        let sessions = closedDays(files)[day]?.detail.topSessions

        XCTAssertEqual(sessions, [
            RolledUpSession(id: "s1", projectKey: "-Users-me-app", real: 130, activity: ActivitySpan(first: early, last: late))
        ])
    }

    func testKeepsTheTopSessionsWithTheIdAsTiebreak() {
        let files = [
            path("-p", "b.jsonl"): file([day: bucket("b", input: 50)]),
            path("-p", "a.jsonl"): file([day: bucket("a", input: 50)]),
            path("-p", "c.jsonl"): file([day: bucket("c", input: 10)])
        ]

        let ids = closedDays(files, limit: 2)[day]?.detail.topSessions.map(\.id)

        XCTAssertEqual(ids, ["a", "b"])
    }

    func testLeavesTodayOut() {
        let files = [path("-p", "s1.jsonl"): file([today: bucket("s1", input: 10), day: bucket("s1", input: 5)])]

        XCTAssertEqual(Set(closedDays(files).keys), [day])
    }

    /// A recorded breakdown is never replaced, so it must not depend on which roots are configured.
    func testFileOfARootNoLongerConfiguredKeepsItsProjectAndSession() {
        let files = ["/old/.claude/projects/-Users-me-old/s9.jsonl": file([day: bucket("s9", input: 10)])]

        let detail = closedDays(files)[day]?.detail

        XCTAssertEqual(detail?.projects, ["-Users-me-old": ProjectTokenTotals(input: 10)])
        XCTAssertEqual(detail?.topSessions.map(\.id), ["s9"])
    }

    func testFileOutsideTheProjectsDirectoryCountsOnlyToTheDayAndItsModels() {
        let files = ["/elsewhere/s1.jsonl": file([day: bucket("s1", input: 10)])]

        let closed = closedDays(files)[day]

        XCTAssertEqual(closed?.aggregate.input, 10)
        XCTAssertEqual(closed?.detail.models["claude-opus-4-6"]?.input, 10)
        XCTAssertEqual(closed?.detail.projects, [:])
        XCTAssertEqual(closed?.detail.topSessions, [])
    }
}
