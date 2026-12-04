import XCTest
@testable import Spark

final class LiveTranscriptCachePersistenceTests: XCTestCase {
    private var tempDir = FileManager.default.temporaryDirectory

    override func setUpWithError() throws {
        tempDir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let projectDir = tempDir.appendingPathComponent("projects/-Users-me-app")
        try FileManager.default.createDirectory(at: projectDir, withIntermediateDirectories: true)
        let line = """
        {"message":{"id":"a","role":"assistant","usage":{"input_tokens":10,"output_tokens":5}},\
        "timestamp":"\(ISO8601DateFormatter().string(from: Date()))","requestId":"req_a"}
        """
        try (line + "\n").write(
            to: projectDir.appendingPathComponent("11111111-1111-1111-1111-111111111111.jsonl"),
            atomically: true, encoding: .utf8
        )
    }

    override func tearDownWithError() throws {
        try? FileManager.default.removeItem(at: tempDir)
    }

    func testRefreshWithoutChangedTranscriptWritesNothing() async throws {
        let cacheURL = tempDir.appendingPathComponent("cache.json")
        let cache = LiveTranscriptCache(fileURL: cacheURL)

        _ = await cache.aggregate(claudeDirs: [tempDir], cutoff: nil)
        XCTAssertTrue(FileManager.default.fileExists(atPath: cacheURL.path))

        try FileManager.default.removeItem(at: cacheURL)
        _ = await cache.aggregate(claudeDirs: [tempDir], cutoff: nil)

        XCTAssertFalse(FileManager.default.fileExists(atPath: cacheURL.path))
    }
}
