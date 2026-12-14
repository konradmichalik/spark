import Foundation

extension DailyRollup {
    /// The breakdown of every day from `start` through `end` whose rollup carries one and whose
    /// transcripts are at least partly gone: the live scan's fresh tokens for the day (`live`) fall
    /// short of the rollup's. A day the live scan still covers in full stays with the live scan,
    /// which ranks every session, not only the day's top ones. A `nil` bound leaves that side open.
    static func details(
        in rollups: [String: DailyRollup], from start: Date?, through end: Date?, missingFrom live: [String: Int]
    ) -> [String: DayDetail] {
        let startKey = start.map { TranscriptCache.dayKey(for: $0) }
        let endKey = end.map { TranscriptCache.dayKey(for: $0) }
        return rollups.reduce(into: [:]) { result, entry in
            guard let detail = entry.value.detail, live[entry.key, default: 0] < entry.value.real else { return }
            if let startKey, entry.key < startKey { return }
            if let endKey, entry.key > endKey { return }
            result[entry.key] = detail
        }
    }
}

extension LiveStatsParser {
    /// The report's models, projects and sessions. Days whose transcripts are at least partly gone
    /// come from their rollup, every other day from the live scan. `fullScan` is the window's scan
    /// over every day; it is the answer as it is when no day needs its rollup, otherwise a second
    /// scan leaves those days out.
    static func parseBreakdown(
        period: StatsPeriod, cutoff: Date, upperCutoff: Date?, rollups: [String: DailyRollup], fullScan: LiveStats?
    ) async -> LiveStats? {
        let rolledUp = DailyRollup.details(in: rollups, from: cutoff, through: upperCutoff, missingFrom: fullScan?.dayTokens ?? [:])
        guard !rolledUp.isEmpty else { return fullScan }
        let live = await parseStats(period: period, cutoffOverride: cutoff, upperCutoff: upperCutoff, excludingDays: Set(rolledUp.keys))
        return (live ?? .empty(period: period)).addingBreakdown(of: Array(rolledUp.values))
    }
}

extension LiveStats {
    /// Stats with nothing in them, for a window whose transcripts are all gone.
    static func empty(period: StatsPeriod) -> LiveStats {
        LiveStats(
            period: period, messageCount: 0, sessionCount: 0,
            inputTokens: 0, outputTokens: 0, cacheCreationTokens: 0, cacheReadTokens: 0
        )
    }

    /// Adds the breakdown of rolled-up days to models, projects and sessions, so `topProjects` and
    /// `topSessions` rank both sources together, and `modelTokenTotals` prices the model cost of
    /// those days too. Totals, counts, day tokens and the per-project model split behind the
    /// project cost (`projectModelTotals`) stay as the live scan found them, since a rollup keeps
    /// no model split per project. The scan must leave these days out (`excludingDays`), or they
    /// count twice.
    func addingBreakdown(of details: [DayDetail]) -> LiveStats {
        var models = modelTotals
        var modelTokens = modelTokenTotals
        var projects = projectTotals
        var displayNames = projectDisplayNames
        var sessions = sessionTotals
        for detail in details {
            for (model, totals) in detail.models {
                models[model, default: 0] += totals.real
                modelTokens[model, default: ModelTokenTotals()].merge(totals)
            }
            for (project, totals) in detail.projects {
                projects[project, default: 0] += totals.real
            }
            displayNames.merge(detail.projectPaths) { live, _ in live }
            for rolled in detail.topSessions {
                var session = sessions[rolled.id] ?? SessionTotals(projectKey: rolled.projectKey)
                session.add(real: rolled.real, activity: rolled.activity)
                sessions[rolled.id] = session
            }
        }
        return LiveStats(
            period: period, messageCount: messageCount, sessionCount: sessionCount,
            inputTokens: inputTokens, outputTokens: outputTokens,
            cacheCreationTokens: cacheCreationTokens, cacheReadTokens: cacheReadTokens,
            modelTotals: models,
            projectTotals: projects,
            projectDisplayNames: displayNames,
            modelTokenTotals: modelTokens,
            projectModelTotals: projectModelTotals,
            sessionTotals: sessions,
            dayTokens: dayTokens
        )
    }
}
