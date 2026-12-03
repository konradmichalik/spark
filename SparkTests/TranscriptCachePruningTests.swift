import XCTest
@testable import Spark

final class TranscriptCachePruningTests: XCTestCase {
    private var tempDir = FileManager.default.temporaryDirectory
    private var fileURL = FileManager.default.temporaryDirectory
    private let day = "2026-01-05"

    override func setUpWithError() throws {
        tempDir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let projectDir = tempDir.appendingPathComponent("projects/-Users-me-app")
        try FileManager.default.createDirectory(at: projectDir, withIntermediateDirectories: true)
        fileURL = projectDir.appendingPathComponent("11111111-1111-1111-1111-111111111111.jsonl")
        let line = """
        {"message":{"id":"a","role":"assistant","usage":{"input_tokens":10,"output_tokens":5}},\
        "timestamp":"\(ISO8601DateFormatter().string(from: Date()))","requestId":"req_a"}
        """
        try (line + "\n").write(to: fileURL, atomically: true, encoding: .utf8)
    }

    override func tearDownWithError() throws {
        try? FileManager.default.removeItem(at: tempDir)
    }

    // MARK: - Dedup keys of quiet files

    func testFreshFileKeepsItsDedupKeys() {
        var store = TranscriptCacheStore.empty

        _ = TranscriptCache.aggregate(claudeDir: tempDir, cutoff: nil, store: &store)

        XCTAssertEqual(store.files.values.first?.seenDedupKeys.count, 1)
    }

    func testFileQuietForMoreThanADayDropsItsDedupKeysButKeepsItsTotals() {
        var store = TranscriptCacheStore.empty
        let later = Date().addingTimeInterval(FileParseCache.dedupKeyRetention + 60)

        let totals = TranscriptCache.aggregate(claudeDir: tempDir, cutoff: nil, now: later, store: &store)

        XCTAssertEqual(store.files.values.first?.seenDedupKeys.count, 0)
        XCTAssertEqual(totals.input, 10)
    }

    // MARK: - Entries of deleted files

    private func entry(mtimeDaysAgo: Int, days: [String]) -> FileParseCache {
        FileParseCache(
            mtime: Date().addingTimeInterval(TimeInterval(-mtimeDaysAgo * 24 * 3600)),
            size: 1,
            parsedByteOffset: 1,
            dailyBuckets: Dictionary(uniqueKeysWithValues: days.map { ($0, DayAggregate()) })
        )
    }

    private func pruned(_ file: FileParseCache, exists: Bool, covered: Set<String>) -> Int {
        var store = TranscriptCacheStore.empty
        store.files["/gone.jsonl"] = file
        return store.pruningDeletedFiles(coveredBy: covered) { _ in exists }.files.count
    }

    func testDeletedOldFileWithCoveredDaysIsRemoved() {
        XCTAssertEqual(pruned(entry(mtimeDaysAgo: 40, days: [day]), exists: false, covered: [day]), 0)
    }

    func testFileStillOnDiskIsKept() {
        XCTAssertEqual(pruned(entry(mtimeDaysAgo: 40, days: [day]), exists: true, covered: [day]), 1)
    }

    func testDayNotYetInTheRollupsIsKept() {
        XCTAssertEqual(pruned(entry(mtimeDaysAgo: 40, days: [day, "2026-01-06"]), exists: false, covered: [day]), 1)
    }

    func testDeletedFileInsideTheBaselineSpanIsKept() {
        XCTAssertEqual(pruned(entry(mtimeDaysAgo: 3, days: [day]), exists: false, covered: [day]), 1)
    }

    func testFileExistenceIsOnlyCheckedForEntriesThatPassTheCheapTests() {
        var store = TranscriptCacheStore.empty
        store.files["/recent.jsonl"] = entry(mtimeDaysAgo: 1, days: [day])
        var asked = 0

        _ = store.pruningDeletedFiles(coveredBy: [day]) { _ in asked += 1; return true }

        XCTAssertEqual(asked, 0)
    }

    // MARK: - Applied once per launch

    func testActorPrunesAndPersistsOnlyOnce() async throws {
        let cacheURL = tempDir.appendingPathComponent("cache.json")
        var seed = TranscriptCacheStore.empty
        seed.files["/gone-1.jsonl"] = entry(mtimeDaysAgo: 40, days: [day])
        TranscriptCachePersistence.save(seed, to: cacheURL)
        let cache = LiveTranscriptCache(fileURL: cacheURL)

        await cache.pruneDeletedFiles(coveredBy: [day])
        XCTAssertTrue(TranscriptCachePersistence.load(from: cacheURL).files.isEmpty)

        TranscriptCachePersistence.save(seed, to: cacheURL)
        await cache.pruneDeletedFiles(coveredBy: [day])
        XCTAssertEqual(TranscriptCachePersistence.load(from: cacheURL).files.count, 1)
    }
}
