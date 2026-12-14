import Foundation

// MARK: - Persistence

enum TranscriptCachePersistence {
    static var defaultFileURL: URL {
        AppSupportDirectory.spark.appendingPathComponent("transcript-cache.json")
    }

    static func load(from url: URL = defaultFileURL) -> TranscriptCacheStore {
        guard let data = try? Data(contentsOf: url),
              let store = try? JSONDecoder().decode(TranscriptCacheStore.self, from: data),
              store.schemaVersion == TranscriptCacheStore.currentSchemaVersion else {
            return .empty
        }
        return store
    }

    static func save(_ store: TranscriptCacheStore, to url: URL = defaultFileURL) {
        if let data = try? JSONEncoder().encode(store) {
            try? data.write(to: url, options: .atomic)
        }
    }
}

// MARK: - Concurrency-safe production entry point

/// Serializes access to the shared in-memory + on-disk cache so overlapping stats refreshes
/// (e.g. a rapid period switch while a broader-period scan is still running) can't race on it.
actor LiveTranscriptCache {
    static let shared = LiveTranscriptCache()

    private let fileURL: URL
    private var store: TranscriptCacheStore?
    private var didPruneDeletedFiles = false
    /// The baseline changes only when `aggregate` parsed something or the 15-minute window
    /// turned over, so the active-sessions ticker does not merge and sort every file again.
    private var cachedBaseline: (window: Int, baseline: BurnRateBaseline)?

    init(fileURL: URL = TranscriptCachePersistence.defaultFileURL) {
        self.fileURL = fileURL
    }

    /// Whether the next `aggregate` has to parse every transcript: nothing cached yet, or the
    /// cache was dropped for a schema change. Keeps what it loaded, so `aggregate` doesn't load
    /// it a second time.
    func needsFullScan() -> Bool {
        let current = store ?? TranscriptCachePersistence.load(from: fileURL)
        store = current
        return current.files.isEmpty
    }

    func aggregate(claudeDirs: [URL], cutoff: Date?, upperCutoff: Date? = nil, excludingDays: Set<String> = []) -> TranscriptTotals {
        var current = store ?? TranscriptCachePersistence.load(from: fileURL)
        let before = current
        var combined = TranscriptTotals()

        for claudeDir in claudeDirs {
            let result = TranscriptCache.aggregate(
                claudeDir: claudeDir, cutoff: cutoff, upperCutoff: upperCutoff, excludingDays: excludingDays, store: &current
            )
            combined.sessionIds.formUnion(result.sessionIds)
            combined.dayTokens.merge(result.dayTokens, uniquingKeysWith: +)
            combined.input += result.input
            combined.output += result.output
            combined.cacheCreation += result.cacheCreation
            combined.cacheRead += result.cacheRead
            for (model, totals) in result.modelTotals {
                combined.modelTotals[model, default: ModelTokenTotals()].merge(totals)
            }
            for (project, totals) in result.projectTotals {
                combined.projectTotals[project, default: ProjectTokenTotals()].merge(totals)
            }
            for (project, models) in result.projectModelTotals {
                for (model, totals) in models {
                    combined.projectModelTotals[project, default: [:]][model, default: ModelTokenTotals()].merge(totals)
                }
            }
            for (project, cwd) in result.projectDisplayNames where combined.projectDisplayNames[project] == nil {
                combined.projectDisplayNames[project] = cwd
            }
        }

        store = current
        cachedBaseline = nil
        if current != before {
            TranscriptCachePersistence.save(current, to: fileURL)
        }
        return combined
    }

    /// Removes the entries of deleted transcripts whose days are already permanent rollups, once
    /// per launch: Claude Code deletes transcripts rarely, so a rescan of the entries on every
    /// refresh would only cost stat calls.
    func pruneDeletedFiles(coveredBy rollupDays: Set<String>, now: Date = Date()) {
        guard !didPruneDeletedFiles else { return }
        didPruneDeletedFiles = true
        let current = store ?? TranscriptCachePersistence.load(from: fileURL)
        let pruned = current.pruningDeletedFiles(coveredBy: rollupDays, now: now) {
            FileManager.default.fileExists(atPath: $0)
        }
        guard pruned != current else { return }
        store = pruned
        cachedBaseline = nil
        TranscriptCachePersistence.save(pruned, to: fileURL)
    }

    /// Currently active sessions, derived purely from the cached per-file metadata (`mtime`,
    /// `discoveredCwd`) — no file I/O, no scan. Like `closedDays`, reads whatever the cache
    /// currently holds (loading from disk if this is the first call this launch); call
    /// `aggregate` first if the cache might be stale. Freshness for *new* activity therefore comes
    /// from whatever last called `aggregate` (the FSEvents-triggered live-stats refresh), while
    /// this method's own `now` lets a session's activity *expire* purely from the passage of time,
    /// with no rescan needed.
    func activeSessions(claudeDirs: [URL], now: Date = Date(), window: TimeInterval = ActiveSessionResolver.defaultWindow) -> [ActiveSession] {
        let current = store ?? TranscriptCachePersistence.load(from: fileURL)
        let projectsDirs = claudeDirs.map { TranscriptCache.resolvedPath($0.appendingPathComponent("projects")) }
        return ActiveSessionResolver.resolve(files: current.files, projectsDirs: projectsDirs, now: now, window: window)
    }

    /// Like `activeSessions`, reads whatever the cache currently holds, so the rate decays with
    /// `now` without a rescan.
    func burnRate(now: Date = Date()) -> BurnRate? {
        let current = store ?? TranscriptCachePersistence.load(from: fileURL)
        return BurnRate.calculate(files: Array(current.files.values), now: now)
    }

    func burnRateBaseline(now: Date = Date()) -> BurnRateBaseline {
        let window = BurnRateBaseline.windowIndex(of: now)
        if let cachedBaseline, cachedBaseline.window == window { return cachedBaseline.baseline }
        let current = store ?? TranscriptCachePersistence.load(from: fileURL)
        let merged = current.files.values.reduce(into: [Int: Int]()) { $0.merge($1.windowTokens, uniquingKeysWith: +) }
        let baseline = BurnRateBaseline.calculate(windowTokens: merged, now: now)
        cachedBaseline = (window, baseline)
        return baseline
    }

    /// Every calendar day strictly before today, merged across every cached file's day buckets and
    /// split by model, project and session — the source data for permanent rollups. Reads whatever
    /// the cache currently holds (loading from disk if this is the first call this launch) without
    /// triggering a fresh scan; call `aggregate` first if the cache might be stale.
    func closedDays(claudeDirs: [URL]) -> [String: ClosedDay] {
        let current = store ?? TranscriptCachePersistence.load(from: fileURL)
        let projectsDirs = claudeDirs.map { TranscriptCache.resolvedPath($0.appendingPathComponent("projects")) }
        return DayDetailBuilder.closedDays(files: current.files, projectsDirs: projectsDirs, today: TranscriptCache.dayKey(for: Date()))
    }
}
