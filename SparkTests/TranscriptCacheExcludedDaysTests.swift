import XCTest
@testable import Spark

/// The report's breakdown scan leaves out the days whose rollup already carries the breakdown.
final class TranscriptCacheExcludedDaysTests: XCTestCase {
    private var tempDir = FileManager.default.temporaryDirectory
    /// One reference for every timestamp, so no midnight can fall between fixture and day key.
    private let now = Date()

    override func setUpWithError() throws {
        tempDir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let projectDir = tempDir.appendingPathComponent("projects/-Users-me-app")
        try FileManager.default.createDirectory(at: projectDir, withIntermediateDirectories: true)
        let lines = [(100, 10, "old"), (20, 5, "middle"), (7, 0, "new")].map { input, daysAgo, id in
            let date = ISO8601DateFormatter().string(from: now.addingTimeInterval(TimeInterval(-daysAgo * 24 * 3600)))
            return """
            {"message":{"id":"\(id)","role":"assistant","usage":{"input_tokens":\(input),"output_tokens":0}},\
            "timestamp":"\(date)","requestId":"req_\(id)"}
            """
        }
        try (lines.joined(separator: "\n") + "\n").write(
            to: projectDir.appendingPathComponent("11111111-1111-1111-1111-111111111111.jsonl"), atomically: true, encoding: .utf8
        )
    }

    override func tearDownWithError() throws {
        try? FileManager.default.removeItem(at: tempDir)
    }

    func testExcludedDaysAreLeftOutOfTheTotals() {
        var store = TranscriptCacheStore.empty
        let fiveDaysAgo = TranscriptCache.dayKey(for: now.addingTimeInterval(-5 * 24 * 3600))

        let totals = TranscriptCache.aggregate(claudeDir: tempDir, cutoff: nil, excludingDays: [fiveDaysAgo], store: &store)

        XCTAssertEqual(totals.input, 107)
        XCTAssertNil(totals.dayTokens[fiveDaysAgo])
    }
}
