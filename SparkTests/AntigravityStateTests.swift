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
        UserDefaults.standard.removeObject(forKey: "antigravityLimitsEnabled")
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

    // MARK: - Limits

    private final class Calls: @unchecked Sendable {
        private let lock = NSLock()
        private var value = 0
        var count: Int { lock.withLock { value } }
        func hit() { lock.withLock { value += 1 } }
    }

    private func limits(remaining: Double) throws -> AntigravityLimits {
        let json = #"{"status":"SUCCESS","command":{"name":"usage","data":{"groups":[{"name":"G","buckets":["#
            + #"{"id":"w","name":"Weekly","window":"weekly","remaining_fraction":\#(remaining),"reset_time":"2026-12-21T14:11:11Z"}]}]}}}"#
        return try XCTUnwrap(AntigravityLimits.parse(stdout: json))
    }

    private func activeState(calls: Calls, result: Result<AntigravityLimits, AntigravityLimitsFailure>) -> AntigravityState {
        let state = AntigravityState(directory: root, isAvailable: true) {
            calls.hit()
            return result
        }
        state.isEnabled = true
        state.readsLimits = true
        return state
    }

    func testReadsTheLimitsAndOffersThemAsTheSnapshot() async throws {
        let calls = Calls()
        let state = activeState(calls: calls, result: .success(try limits(remaining: 0.75)))

        state.refreshLimits()
        await state.limitsTask?.value

        XCTAssertEqual(state.snapshot?.weekly ?? -1, 25, accuracy: 0.001)
        XCTAssertNil(state.limitsFailure)
        XCTAssertNotNil(state.limitsUpdatedAt)
        XCTAssertFalse(state.isLoadingLimits)
    }

    func testAFailureReplacesTheNumbersWithItsReason() async throws {
        let calls = Calls()
        let state = activeState(calls: calls, result: .success(try limits(remaining: 0.5)))
        state.refreshLimits()
        await state.limitsTask?.value

        let failing = activeState(calls: calls, result: .failure(.signInNeeded))
        failing.refreshLimits()
        await failing.limitsTask?.value

        XCTAssertNil(failing.snapshot)
        XCTAssertEqual(failing.limitsFailure, .signInNeeded)
        XCTAssertTrue(failing.connection.needsSignIn)
    }

    func testDoesNotStartTheCLIAgainWithinTheIntervalUnlessForced() async throws {
        let calls = Calls()
        let state = activeState(calls: calls, result: .success(try limits(remaining: 0.5)))

        state.refreshLimits()
        await state.limitsTask?.value
        state.refreshLimits()
        await state.limitsTask?.value
        XCTAssertEqual(calls.count, 1)

        state.refreshLimits(force: true)
        await state.limitsTask?.value
        XCTAssertEqual(calls.count, 2)
    }

    func testNeverStartsTheCLIWithTheSwitchOffOrWithoutTranscripts() async throws {
        let calls = Calls()
        let off = activeState(calls: calls, result: .success(try limits(remaining: 0.5)))
        off.readsLimits = false
        off.refreshLimits(force: true)
        await off.limitsTask?.value

        let inert = AntigravityState(directory: root) {
            calls.hit()
            return .failure(.notInstalled)
        }
        inert.refreshLimits(force: true)
        await inert.limitsTask?.value

        XCTAssertEqual(calls.count, 0)
        XCTAssertNil(off.snapshot)
    }

    func testTurningTheSwitchOffDropsTheLimits() async throws {
        let calls = Calls()
        let state = activeState(calls: calls, result: .success(try limits(remaining: 0.5)))
        state.refreshLimits()
        await state.limitsTask?.value
        XCTAssertNotNil(state.snapshot)

        state.readsLimits = false
        state.applyLimitsSetting()

        XCTAssertNil(state.limits)
        XCTAssertNil(state.snapshot)
        XCTAssertEqual(state.connection, .localOnly)
    }
}
