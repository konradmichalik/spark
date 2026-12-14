import Foundation

// MARK: - Daily rollup

/// A closed calendar day's token totals and session count, persisted permanently — unlike the
/// snapshot ring buffer, rollups survive both the `maxHistoryEntries` cap and Claude Code's
/// transcript retention window, since once a day has ended its totals never change again.
struct DailyRollup: Codable, Equatable, Sendable {
    var sessionCount: Int
    var input = 0
    var output = 0
    var cacheCreation = 0
    var cacheRead = 0
    /// `nil` for a day recorded before schema 2, or one whose transcripts were already partly gone
    /// when it could have been backfilled. Optional, not defaulted: synthesized `Decodable`
    /// requires the key of a defaulted property, so a default would fail every version 1 file.
    var detail: DayDetail?
    var totalTokens: Int { input + output + cacheCreation + cacheRead }

    /// Excludes cache reads — reused context, not fresh consumption. Mirrors
    /// `ModelTokenTotals.real`/`LiveStats.realTokens`, the figure shown as the headline number
    /// everywhere else in the app.
    var real: Int { input + output + cacheCreation }

    /// Builds a rollup dictionary by adding any day in `closedDays` not already present in
    /// `existing`. Closed days are immutable, so an already-recorded day is never touched —
    /// this is what lets rollups survive both `history.json`'s snapshot cap and Claude Code's
    /// transcript retention window without ever needing to be recomputed.
    ///
    /// The one exception is a day recorded without `detail`: it gets the breakdown later, as long
    /// as the cache still adds up to the recorded totals. Otherwise some of its transcripts are
    /// gone, and a breakdown would not add up to the day's total.
    static func merging(_ closedDays: [String: ClosedDay], into existing: [String: DailyRollup]) -> [String: DailyRollup] {
        var result = existing
        for (day, closed) in closedDays {
            let bucket = closed.aggregate
            guard let recorded = result[day] else {
                result[day] = DailyRollup(
                    sessionCount: bucket.sessionIds.count,
                    input: bucket.input,
                    output: bucket.output,
                    cacheCreation: bucket.cacheCreation,
                    cacheRead: bucket.cacheRead,
                    detail: closed.detail
                )
                continue
            }
            if recorded.detail == nil, recorded.hasSameTokens(as: bucket) {
                result[day]?.detail = closed.detail
            }
        }
        return result
    }

    /// Pretty-printed JSON for the Settings export, without `detail`: project keys and paths can
    /// name customers, and an exported file ends up wherever the user puts it.
    static func exportJSON(_ rollups: [String: DailyRollup]) -> Data? {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        return try? encoder.encode(rollups.mapValues { rollup in
            var totalsOnly = rollup
            totalsOnly.detail = nil
            return totalsOnly
        })
    }

    private func hasSameTokens(as bucket: DayAggregate) -> Bool {
        input == bucket.input && output == bucket.output
            && cacheCreation == bucket.cacheCreation && cacheRead == bucket.cacheRead
    }
}

/// A closed day's breakdown, kept so reports can still split the day by model, project and session
/// once Claude Code has deleted its transcripts. Project keys and paths can name customers, so this
/// stays in the local `history.json` and is left out of the Settings export.
struct DayDetail: Codable, Equatable, Sendable {
    /// Keyed by raw model ID, like `DayAggregate.perModel`.
    var models: [String: ModelTokenTotals] = [:]
    /// Keyed by the encoded project directory name, like `TranscriptTotals.projectTotals`.
    var projects: [String: ProjectTokenTotals] = [:]
    /// The `cwd` per project key, where a transcript revealed one.
    var projectPaths: [String: String] = [:]
    /// The day's top sessions by fresh tokens, at most `ReportBreakdown.sessionLimit`.
    var topSessions: [RolledUpSession] = []
}

/// One session's share of a closed day.
struct RolledUpSession: Codable, Equatable, Sendable {
    let id: String
    let projectKey: String
    let real: Int
    /// The whole session's span, not only this day's part, as in `SessionTotals`.
    let activity: ActivitySpan?
}

/// What the transcript cache holds for one closed day, the input of `DailyRollup.merging`.
struct ClosedDay: Equatable, Sendable {
    var aggregate: DayAggregate
    var detail: DayDetail
}

// MARK: - History file

/// The full contents of `history.json`: the snapshot ring buffer plus permanent daily rollups.
struct HistoryFile: Codable, Equatable, Sendable {
    /// 2 added `DailyRollup.detail`. Version 1 files decode as they are, with no detail.
    static let currentSchemaVersion = 2
    static let empty = HistoryFile(schemaVersion: currentSchemaVersion, snapshots: [], rollups: [:])

    var schemaVersion: Int
    var snapshots: [UsageSnapshot]
    var rollups: [String: DailyRollup]
}

// MARK: - Persistence

enum HistoryPersistence {
    /// Loads `history.json`, tolerating the pre-rollup format it shipped in (a bare
    /// `[UsageSnapshot]` array, no wrapper object). A file that can't be read as either format
    /// yields an empty history rather than throwing. The unreadable file is moved to
    /// `history.corrupt-<timestamp>.json` first, so the next save cannot overwrite it.
    static func load(from url: URL) -> HistoryFile {
        guard let data = try? Data(contentsOf: url) else { return .empty }

        if var wrapped = try? JSONDecoder().decode(HistoryFile.self, from: data) {
            wrapped.schemaVersion = HistoryFile.currentSchemaVersion
            return wrapped
        }
        if let legacySnapshots = try? JSONDecoder().decode([UsageSnapshot].self, from: data) {
            return HistoryFile(schemaVersion: HistoryFile.currentSchemaVersion, snapshots: legacySnapshots, rollups: [:])
        }
        preserveCorruptFile(at: url)
        return .empty
    }

    static func save(_ file: HistoryFile, to url: URL) {
        if let data = try? JSONEncoder().encode(file) {
            try? data.write(to: url, options: .atomic)
        }
    }

    private static func preserveCorruptFile(at url: URL) {
        let stamp = Int(Date().timeIntervalSince1970)
        let name = url.deletingPathExtension().lastPathComponent
        let backup = url.deletingLastPathComponent()
            .appendingPathComponent("\(name).corrupt-\(stamp).\(url.pathExtension)")
        try? FileManager.default.moveItem(at: url, to: backup)
    }
}
