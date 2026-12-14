import Foundation

/// Turns the transcript cache into the closed days `DailyRollup.merging` records: every day before
/// `today`, merged across files, with its split by model, project and session. Reads every cache
/// entry, including those of transcripts Claude Code has deleted but the cache has not pruned yet.
enum DayDetailBuilder {
    static func closedDays(
        files: [String: FileParseCache],
        today: String,
        sessionLimit: Int = ReportBreakdown.sessionLimit
    ) -> [String: ClosedDay] {
        var days: [String: DayAccumulator] = [:]
        for (path, file) in files {
            let location = location(of: path)
            for (day, bucket) in file.dailyBuckets where day < today {
                days[day, default: DayAccumulator()].add(bucket, file: file, project: location.project, session: location.session)
            }
        }
        return days.mapValues { $0.closedDay(sessionLimit: sessionLimit) }
    }

    /// Resolves project and session from the path under its last `projects` component, not from
    /// the configured roots: a recorded breakdown is never replaced, so a cache entry of a root
    /// that is no longer configured must still count to its project. Project keys start with `-`,
    /// so no key is itself named `projects`.
    private static func location(of path: String) -> (project: String?, session: String?) {
        let url = URL(fileURLWithPath: path)
        let components = url.pathComponents
        guard let index = components.lastIndex(of: "projects") else { return (nil, nil) }
        let projectsDir = URL(fileURLWithPath: NSString.path(withComponents: Array(components[...index])))
        return (
            TranscriptCache.projectKey(forTranscriptAt: url, projectsDir: projectsDir),
            TranscriptCache.sessionId(forTranscriptAt: url, projectsDir: projectsDir)
        )
    }
}

private struct DayAccumulator {
    var aggregate = DayAggregate()
    var detail = DayDetail()
    var sessions: [String: SessionTotals] = [:]

    /// A file without a project still counts to the day and its models, as in the live scan.
    mutating func add(_ bucket: DayAggregate, file: FileParseCache, project: String?, session: String?) {
        aggregate.merge(bucket)
        for (model, totals) in bucket.perModel {
            detail.models[model, default: ModelTokenTotals()].merge(totals)
        }
        guard let project else { return }
        detail.projects[project, default: ProjectTokenTotals()].merge(ProjectTokenTotals(
            input: bucket.input, output: bucket.output, cacheCreation: bucket.cacheCreation, cacheRead: bucket.cacheRead
        ))
        if detail.projectPaths[project] == nil, let cwd = file.discoveredCwd {
            detail.projectPaths[project] = cwd
        }
        guard let session else { return }
        var totals = sessions[session] ?? SessionTotals(projectKey: project)
        totals.add(real: bucket.real, activity: file.activity)
        sessions[session] = totals
    }

    /// The same order as `LiveStats.topSessions`, so a day's list matches what the report ranks.
    func closedDay(sessionLimit: Int) -> ClosedDay {
        var detail = detail
        detail.topSessions = sessions
            .filter { $0.value.real > 0 }
            .sorted { $0.value.real != $1.value.real ? $0.value.real > $1.value.real : $0.key < $1.key }
            .prefix(sessionLimit)
            .map { RolledUpSession(id: $0.key, projectKey: $0.value.projectKey, real: $0.value.real, activity: $0.value.activity) }
        return ClosedDay(aggregate: aggregate, detail: detail)
    }
}
