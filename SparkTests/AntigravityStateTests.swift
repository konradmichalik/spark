import XCTest
@testable import Spark

@MainActor
final class AntigravityStateTests: XCTestCase {
    nonisolated(unsafe) private var root = FileManager.default.temporaryDirectory

    override func setUpWithError() throws {
        root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
    }

    override func tearDownWithError() throws {
        try? FileManager.default.removeItem(at: root)
    }

    private func writeTranscript(_ line: String) throws {
        let dir = root.appendingPathComponent("brain/conv/.system_generated/logs")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        try Data(line.utf8).write(to: dir.appendingPathComponent("transcript_full.jsonl"))
    }

    func testIsInertWithoutTranscripts() async {
        let state = AntigravityState(directory: root)

        await state.refreshAvailability()

        XCTAssertFalse(state.isAvailable)
        XCTAssertFalse(state.isActive)
        XCTAssertNil(state.stats)
    }

    func testBecomesActiveOnceATranscriptCarriesTokenCounts() async throws {
        try writeTranscript(
            #"{"step_index":1,"type":"PLANNER_RESPONSE","created_at":"2026-12-14T10:00:01Z","model":"m","#
                + #""input_tokens":5,"cache_read_tokens":0,"output_tokens":2}"#
        )
        let state = AntigravityState(directory: root)
        state.isEnabled = true

        await state.refreshAvailability()

        XCTAssertTrue(state.isAvailable)
        XCTAssertTrue(state.isActive)
    }

    func testSwitchOffKeepsItInactiveEvenWithData() async throws {
        try writeTranscript(
            #"{"step_index":1,"type":"PLANNER_RESPONSE","created_at":"2026-12-14T10:00:01Z","input_tokens":5,"output_tokens":2}"#
        )
        let state = AntigravityState(directory: root)
        state.isEnabled = false
        defer { state.isEnabled = true }

        await state.refreshAvailability()

        XCTAssertTrue(state.isAvailable)
        XCTAssertFalse(state.isActive)
        XCTAssertNil(state.stats)
    }

    func testConnectionLineSaysWhatIsMissing() {
        XCTAssertEqual(ConnectionSummary.antigravity(isEnabled: false, isAvailable: true).state, .off)
        XCTAssertEqual(ConnectionSummary.antigravity(isEnabled: true, isAvailable: false).state, .notFound)
        XCTAssertEqual(ConnectionSummary.antigravity(isEnabled: true, isAvailable: true).state, .connected)
    }

    func testRecheckFindsATranscriptWrittenAfterLaunch() async throws {
        let state = AntigravityState(directory: root)
        state.isEnabled = true
        await state.refreshAvailability()
        XCTAssertFalse(state.isAvailable)

        try writeTranscript(
            #"{"step_index":1,"type":"PLANNER_RESPONSE","created_at":"2026-12-14T10:00:01Z","input_tokens":5,"output_tokens":2}"#
        )
        state.recheckAvailabilityIfMissing()
        for _ in 0..<50 where !state.isAvailable { try await Task.sleep(for: .milliseconds(20)) }

        XCTAssertTrue(state.isAvailable)
    }

    func testEarliestActivityDayIsTheFirstDayWithTokens() async throws {
        try writeTranscript(
            [
                #"{"step_index":1,"type":"PLANNER_RESPONSE","created_at":"2026-12-10T10:00:01Z","input_tokens":5,"output_tokens":2}"#,
                #"{"step_index":2,"type":"PLANNER_RESPONSE","created_at":"2026-12-14T10:00:01Z","input_tokens":5,"output_tokens":2}"#
            ].joined(separator: "\n")
        )
        let state = AntigravityState(directory: root)

        let day = await state.earliestActivityDay()

        XCTAssertEqual(day, TranscriptCache.dayKey(for: ISO8601DateFormatter().date(from: "2026-12-10T10:00:01Z") ?? Date()))
    }
}
