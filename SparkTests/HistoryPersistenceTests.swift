import XCTest
@testable import Spark

final class HistoryPersistenceTests: XCTestCase {
    private var tempDir = FileManager.default.temporaryDirectory

    override func setUpWithError() throws {
        tempDir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
    }

    override func tearDownWithError() throws {
        try? FileManager.default.removeItem(at: tempDir)
    }

    func testMissingFileReturnsEmptyHistory() {
        let loaded = HistoryPersistence.load(from: tempDir.appendingPathComponent("does-not-exist.json"))
        XCTAssertEqual(loaded, HistoryFile.empty)
    }

    func testRoundTripsSnapshotsAndRollups() throws {
        let url = tempDir.appendingPathComponent("history.json")
        var file = HistoryFile.empty
        file.snapshots = [UsageSnapshot(sessionUtilization: 10, weeklyUtilization: 20)]
        file.rollups["2026-01-01"] = DailyRollup(sessionCount: 3, input: 100, output: 50, cacheCreation: 0, cacheRead: 0)

        HistoryPersistence.save(file, to: url)
        let loaded = HistoryPersistence.load(from: url)

        XCTAssertEqual(loaded.snapshots.count, 1)
        XCTAssertEqual(loaded.rollups["2026-01-01"]?.input, 100)
        XCTAssertEqual(loaded.schemaVersion, HistoryFile.currentSchemaVersion)
    }

    func testDecodesLegacyBareSnapshotArrayAsVersionZero() throws {
        // The format history.json shipped in before rollups existed: a bare JSON array of
        // snapshots, no wrapper object at all.
        let url = tempDir.appendingPathComponent("legacy-history.json")
        let legacySnapshots = [
            UsageSnapshot(sessionUtilization: 42, weeklyUtilization: 65),
            UsageSnapshot(sessionUtilization: 10, weeklyUtilization: 5)
        ]
        try JSONEncoder().encode(legacySnapshots).write(to: url)

        let loaded = HistoryPersistence.load(from: url)

        XCTAssertEqual(loaded.snapshots.count, 2)
        XCTAssertTrue(loaded.rollups.isEmpty)
        XCTAssertEqual(loaded.schemaVersion, HistoryFile.currentSchemaVersion)
    }

    func testVersionOneFileLoadsWithoutDetailAndSavesAsVersionTwo() throws {
        let url = tempDir.appendingPathComponent("history.json")
        let versionOne = """
        {"schemaVersion":1,"snapshots":[],"rollups":{"2026-01-01":\
        {"sessionCount":3,"input":100,"output":50,"cacheCreation":7,"cacheRead":900}}}
        """
        try Data(versionOne.utf8).write(to: url)

        let loaded = HistoryPersistence.load(from: url)
        HistoryPersistence.save(loaded, to: url)
        let saved = try XCTUnwrap(JSONSerialization.jsonObject(with: Data(contentsOf: url)) as? [String: Any])

        XCTAssertEqual(
            loaded.rollups["2026-01-01"],
            DailyRollup(sessionCount: 3, input: 100, output: 50, cacheCreation: 7, cacheRead: 900)
        )
        XCTAssertNil(loaded.rollups["2026-01-01"]?.detail)
        XCTAssertEqual(saved["schemaVersion"] as? Int, 2)
    }

    func testRoundTripsRollupDetail() throws {
        let url = tempDir.appendingPathComponent("history.json")
        var file = HistoryFile.empty
        file.rollups["2026-01-01"] = DailyRollup(sessionCount: 1, input: 10, detail: Self.sampleDetail)

        HistoryPersistence.save(file, to: url)

        XCTAssertEqual(HistoryPersistence.load(from: url).rollups["2026-01-01"]?.detail, Self.sampleDetail)
    }

    func testExportLeavesTheBreakdownOut() throws {
        let rollups = ["2026-01-01": DailyRollup(sessionCount: 1, input: 10, detail: Self.sampleDetail)]

        let exported = try XCTUnwrap(String(data: XCTUnwrap(DailyRollup.exportJSON(rollups)), encoding: .utf8))

        XCTAssertTrue(exported.contains("\"input\" : 10"))
        XCTAssertFalse(exported.contains("detail"))
        XCTAssertFalse(exported.contains("-Users-me-app"))
    }

    func testUnreadableFileReturnsEmptyAndIsPreservedUnderANewName() throws {
        let url = tempDir.appendingPathComponent("history.json")
        let truncated = Data("{\"schemaVersion\":1,\"snapshots\":[".utf8)
        try truncated.write(to: url)

        let loaded = HistoryPersistence.load(from: url)

        XCTAssertEqual(loaded, HistoryFile.empty)
        XCTAssertFalse(FileManager.default.fileExists(atPath: url.path))
        let backups = try FileManager.default.contentsOfDirectory(atPath: tempDir.path)
            .filter { $0.hasPrefix("history.corrupt-") && $0.hasSuffix(".json") }
        XCTAssertEqual(backups.count, 1)
        let backup = tempDir.appendingPathComponent(try XCTUnwrap(backups.first))
        XCTAssertEqual(try Data(contentsOf: backup), truncated)
    }

    func testSaveAfterCorruptLoadLeavesTheBackupUntouched() throws {
        let url = tempDir.appendingPathComponent("history.json")
        try Data("garbage".utf8).write(to: url)

        HistoryPersistence.save(HistoryPersistence.load(from: url), to: url)

        let names = try FileManager.default.contentsOfDirectory(atPath: tempDir.path)
        XCTAssertEqual(names.filter { $0.hasPrefix("history.corrupt-") }.count, 1)
        XCTAssertTrue(names.contains("history.json"))
    }

    // MARK: - Rollup merging

    private static let sampleDetail = DayDetail(
        models: ["claude-opus-4-6": ModelTokenTotals(input: 10)],
        projects: ["-Users-me-app": ProjectTokenTotals(input: 10)],
        projectPaths: ["-Users-me-app": "/Users/me/app"],
        topSessions: [RolledUpSession(id: "s1", projectKey: "-Users-me-app", real: 10, activity: nil)]
    )

    private static func closed(_ aggregate: DayAggregate, detail: DayDetail = sampleDetail) -> ClosedDay {
        ClosedDay(aggregate: aggregate, detail: detail)
    }

    func testMergingAddsNewClosedDays() {
        let closedDays = [
            "2026-01-01": Self.closed(DayAggregate(sessionIds: ["s1"], input: 100, output: 50, cacheCreation: 0, cacheRead: 0))
        ]

        let merged = DailyRollup.merging(closedDays, into: [:])

        XCTAssertEqual(merged["2026-01-01"]?.input, 100)
        XCTAssertEqual(merged["2026-01-01"]?.sessionCount, 1)
        XCTAssertEqual(merged["2026-01-01"]?.detail, Self.sampleDetail)
    }

    func testMergingNeverOverwritesAnAlreadyRecordedDay() {
        let existing = ["2026-01-01": DailyRollup(sessionCount: 1, input: 999, output: 0, cacheCreation: 0, cacheRead: 0)]
        let closedDays = [
            "2026-01-01": Self.closed(DayAggregate(sessionIds: ["s1", "s2"], input: 5, output: 5, cacheCreation: 0, cacheRead: 0))
        ]

        let merged = DailyRollup.merging(closedDays, into: existing)

        XCTAssertEqual(merged["2026-01-01"]?.input, 999, "an already-recorded closed day must never be recomputed")
        XCTAssertNil(merged["2026-01-01"]?.detail, "a breakdown that does not add up to the day's totals is not attached")
    }

    func testMergingBackfillsDetailWhenTheCacheStillMatchesTheRecordedTotals() {
        let existing = ["2026-01-01": DailyRollup(sessionCount: 4, input: 100, output: 50, cacheCreation: 7, cacheRead: 900)]
        let closedDays = [
            "2026-01-01": Self.closed(DayAggregate(sessionIds: ["s1"], input: 100, output: 50, cacheCreation: 7, cacheRead: 900))
        ]

        let merged = DailyRollup.merging(closedDays, into: existing)

        XCTAssertEqual(
            merged["2026-01-01"],
            DailyRollup(sessionCount: 4, input: 100, output: 50, cacheCreation: 7, cacheRead: 900, detail: Self.sampleDetail)
        )
    }

    func testMergingNeverReplacesRecordedDetail() {
        let recorded = DayDetail(models: [:], projects: ["-old": ProjectTokenTotals(input: 10)], projectPaths: [:], topSessions: [])
        let existing = ["2026-01-01": DailyRollup(sessionCount: 1, input: 10, detail: recorded)]
        let closedDays = ["2026-01-01": Self.closed(DayAggregate(sessionIds: ["s1"], input: 10))]

        let merged = DailyRollup.merging(closedDays, into: existing)

        XCTAssertEqual(merged["2026-01-01"]?.detail, recorded)
    }

    func testMergingLeavesUnrelatedExistingDaysAlone() {
        let existing = ["2025-12-31": DailyRollup(sessionCount: 1, input: 10, output: 0, cacheCreation: 0, cacheRead: 0)]
        let closedDays = [
            "2026-01-01": Self.closed(DayAggregate(sessionIds: ["s1"], input: 100, output: 50, cacheCreation: 0, cacheRead: 0))
        ]

        let merged = DailyRollup.merging(closedDays, into: existing)

        XCTAssertEqual(merged.count, 2)
        XCTAssertEqual(merged["2025-12-31"]?.input, 10)
        XCTAssertEqual(merged["2026-01-01"]?.input, 100)
    }
}
