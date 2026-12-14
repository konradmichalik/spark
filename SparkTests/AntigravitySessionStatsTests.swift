import XCTest
@testable import Spark

final class AntigravitySessionStatsTests: XCTestCase {
    private var root = FileManager.default.temporaryDirectory

    override func setUpWithError() throws {
        root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
    }

    override func tearDownWithError() throws {
        try? FileManager.default.removeItem(at: root)
    }

    @discardableResult
    private func writeTranscript(_ conversation: String, file: String = "transcript_full.jsonl", lines: [String]) throws -> URL {
        let dir = root.appendingPathComponent("brain/\(conversation)/.system_generated/logs")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let url = dir.appendingPathComponent(file)
        try Data(lines.joined(separator: "\n").utf8).write(to: url)
        return url
    }

    private func user(_ step: Int, _ time: String) -> String {
        #"{"step_index":\#(step),"source":"USER_EXPLICIT","type":"USER_INPUT","status":"DONE","created_at":"\#(time)","content":"hi"}"#
    }

    private func planner(_ step: Int, _ time: String, model: String = "agy-model-a", input: Int, cache: Int, output: Int) -> String {
        """
        {"step_index":\(step),"source":"MODEL","type":"PLANNER_RESPONSE","status":"DONE","created_at":"\(time)","model":"\(model)",\
        "input_tokens":\(input),"cache_read_tokens":\(cache),"output_tokens":\(output)}
        """
    }

    private func generic(_ step: Int, _ time: String) -> String {
        #"{"step_index":\#(step),"source":"MODEL","type":"GENERIC","status":"DONE","created_at":"\#(time)","content":"output"}"#
    }

    private func date(_ iso: String) throws -> Date {
        try XCTUnwrap(ISO8601DateFormatter().date(from: iso))
    }

    func testCountsTokensPerModelStepAsFreshInputPlusOutput() throws {
        try writeTranscript("conv-a", lines: [
            user(0, "2026-12-14T14:11:11Z"),
            planner(1, "2026-12-14T14:11:11Z", input: 1000, cache: 0, output: 300),
            generic(2, "2026-12-14T14:11:13Z"),
            planner(3, "2026-12-14T14:11:14Z", input: 200, cache: 1000, output: 100)
        ])

        let stats = AntigravitySessionStats.parse(directory: root, since: nil)

        XCTAssertEqual(stats.inputTokens, 1200)
        XCTAssertEqual(stats.cachedInputTokens, 1000)
        XCTAssertEqual(stats.outputTokens, 400)
        XCTAssertEqual(stats.realTokens, 1600)
        XCTAssertEqual(stats.totalTokens, 2600)
        XCTAssertEqual(stats.messageCount, 1)
        XCTAssertEqual(stats.sessionCount, 1)
        XCTAssertEqual(stats.fileCount, 1)
    }

    func testSplitsTokensByModelAndSession() throws {
        try writeTranscript("conv-a", lines: [
            user(0, "2026-12-14T10:00:00Z"),
            planner(1, "2026-12-14T10:00:01Z", model: "agy-model-a", input: 100, cache: 0, output: 50),
            planner(2, "2026-12-14T10:05:01Z", model: "agy-model-b", input: 10, cache: 300, output: 5)
        ])
        try writeTranscript("conv-b", lines: [
            user(0, "2026-12-14T11:00:00Z"),
            planner(1, "2026-12-14T11:00:01Z", model: "agy-model-a", input: 1, cache: 0, output: 2)
        ])

        let stats = AntigravitySessionStats.parse(directory: root, since: nil)

        XCTAssertEqual(stats.modelTokens, ["agy-model-a": 153, "agy-model-b": 15])
        XCTAssertEqual(stats.modelTokenTotals["agy-model-b"]?.cacheRead, 300)
        XCTAssertEqual(stats.sessionCount, 2)
        XCTAssertEqual(stats.sessions["conv-a"]?.tokens, 165)
        XCTAssertEqual(stats.sessions["conv-a"]?.duration, 301)
        XCTAssertEqual(stats.topSessions(limit: 1).first?.id, "conv-a")
    }

    func testStepsWithoutTokenFieldsAreNotCountedAsZeroActivity() throws {
        try writeTranscript("conv-old", lines: [
            user(0, "2026-08-07T10:00:00Z"),
            #"{"step_index":1,"source":"MODEL","type":"PLANNER_RESPONSE","status":"DONE","created_at":"2026-08-07T10:00:01Z"}"#
        ])

        let stats = AntigravitySessionStats.parse(directory: root, since: nil)

        XCTAssertEqual(stats.fileCount, 1)
        XCTAssertEqual(stats.realTokens, 0)
        XCTAssertEqual(stats.sessionCount, 0)
        XCTAssertTrue(stats.sessions.isEmpty)
    }

    func testCountsAStepOnlyOnceWhenALineRepeats() throws {
        let step = planner(1, "2026-12-14T10:00:01Z", input: 100, cache: 0, output: 50)
        try writeTranscript("conv-a", lines: [user(0, "2026-12-14T10:00:00Z"), step, step])

        let stats = AntigravitySessionStats.parse(directory: root, since: nil)

        XCTAssertEqual(stats.realTokens, 150)
    }

    func testIgnoresTheCompactTranscriptAndTheChunkCopies() throws {
        let lines = [user(0, "2026-12-14T10:00:00Z"), planner(1, "2026-12-14T10:00:01Z", input: 100, cache: 0, output: 50)]
        try writeTranscript("conv-a", lines: lines)
        try writeTranscript("conv-a", file: "transcript.jsonl", lines: lines)
        let chunks = root.appendingPathComponent("brain/conv-a/.system_generated/logs/chunks/transcript_full")
        try FileManager.default.createDirectory(at: chunks, withIntermediateDirectories: true)
        try Data(lines.joined(separator: "\n").utf8).write(to: chunks.appendingPathComponent("00000000.jsonl"))

        let stats = AntigravitySessionStats.parse(directory: root, since: nil)

        XCTAssertEqual(stats.fileCount, 1)
        XCTAssertEqual(stats.realTokens, 150)
    }

    func testPeriodBoundsKeepOnlyStepsInside() throws {
        try writeTranscript("conv-a", lines: [
            user(0, "2026-12-13T23:00:00Z"),
            planner(1, "2026-12-13T23:00:01Z", input: 100, cache: 0, output: 0),
            planner(2, "2026-12-14T10:00:01Z", input: 10, cache: 0, output: 0),
            planner(3, "2026-12-15T10:00:01Z", input: 1, cache: 0, output: 0)
        ])

        let stats = AntigravitySessionStats.parse(
            directory: root,
            since: try date("2026-12-14T00:00:00Z"),
            until: try date("2026-12-15T00:00:00Z")
        )

        XCTAssertEqual(stats.realTokens, 10)
        XCTAssertEqual(stats.messageCount, 0)
    }

    func testBucketsFreshTokensByDay() throws {
        try writeTranscript("conv-a", lines: [
            user(0, "2026-12-14T10:00:00Z"),
            planner(1, "2026-12-14T10:00:01Z", input: 100, cache: 0, output: 20),
            planner(2, "2026-12-14T10:00:05Z", input: 5, cache: 500, output: 5)
        ])

        let stats = AntigravitySessionStats.parse(directory: root, since: nil)
        let key = TranscriptCache.dayKey(for: try date("2026-12-14T10:00:01Z"))

        XCTAssertEqual(stats.dayTokens, [key: 130])
        XCTAssertEqual(stats.activeDayCount, 1)
    }

    func testSkipsMalformedLinesAndMissingDirectory() throws {
        try writeTranscript("conv-a", lines: [
            "not json",
            #"{"step_index":"x"}"#,
            planner(1, "2026-12-14T10:00:01Z", input: 7, cache: 0, output: 3)
        ])

        XCTAssertEqual(AntigravitySessionStats.parse(directory: root, since: nil).realTokens, 10)
        let missing = root.appendingPathComponent("nope")
        let none = AntigravitySessionStats.parse(directory: missing, since: nil)
        XCTAssertEqual(none.fileCount, 0)
    }

    func testTokenDataIsOnlyFoundInTranscriptsThatCarryCounts() throws {
        try writeTranscript("conv-old", lines: [user(0, "2026-08-07T10:00:00Z")])
        XCTAssertFalse(AntigravitySessionStats.hasTokenData(in: root))

        try writeTranscript("conv-new", lines: [planner(1, "2026-12-14T10:00:01Z", input: 7, cache: 0, output: 3)])
        XCTAssertTrue(AntigravitySessionStats.hasTokenData(in: root))
        XCTAssertFalse(AntigravitySessionStats.hasTokenData(in: root.appendingPathComponent("nope")))
    }

    func testABareLineDoesNotHideTheLineWithTokensForTheSameStep() throws {
        let bare = #"{"step_index":1,"source":"MODEL","type":"PLANNER_RESPONSE","status":"RUNNING","created_at":"2026-12-14T10:00:01Z"}"#
        try writeTranscript("conv-a", lines: [bare, planner(1, "2026-12-14T10:00:02Z", input: 100, cache: 0, output: 50)])

        XCTAssertEqual(AntigravitySessionStats.parse(directory: root, since: nil).realTokens, 150)
    }
}
