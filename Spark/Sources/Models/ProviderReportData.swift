import Foundation

/// One provider's numbers in the usage report for the shown period. The report adds these up over
/// a scope's providers, so a new provider only has to produce one of them.
struct ProviderReportData {
    let provider: UsageProvider
    /// Fresh tokens of the shown period and of the one before it.
    var currentTokens = 0
    var previousTokens = 0
    /// Fresh tokens per day key over the shown range.
    var dayTokens: [String: Int] = [:]
    var sessionCount = 0
    var models: [ModelRow] = []
    var projects: [ReportProjectRow] = []
    /// The period's sessions with the most fresh tokens.
    var topSessions: [SessionUsage] = []
}

extension ProviderReportData {
    /// `dayTokens` is passed in because the report draws Claude's days from the rollups as well as
    /// the live scan (`ReportScoping.persistedDayTokens`), not from `report.dayTokens` alone.
    static func claude(_ report: PeriodReport, dayTokens: [String: Int]) -> ProviderReportData {
        ProviderReportData(
            provider: .claude, currentTokens: report.currentPeriodTokens, previousTokens: report.previousPeriodTokens,
            dayTokens: dayTokens, sessionCount: report.sessionCount,
            models: ModelRow.rows(from: report.modelTotals, costByModel: report.costSummary?.byModel),
            projects: report.topProjects.map(ReportProjectRow.init(claude:)),
            topSessions: report.topSessions
        )
    }

    /// Codex's periods are the report's ranges, summed from its per-day tokens. Without scanned
    /// data (Codex off, or not loaded for this period) every figure is zero.
    static func codex(_ data: CodexReportData?, report: PeriodReport, calendar: Calendar = .current) -> ProviderReportData {
        guard let data else { return ProviderReportData(provider: .codex) }
        return ProviderReportData(
            provider: .codex,
            currentTokens: data.tokens(from: report.rangeStart, to: report.rangeEnd, calendar: calendar),
            previousTokens: data.tokens(from: report.previousStart, to: report.previousEnd, calendar: calendar),
            dayTokens: data.dayTokens, sessionCount: data.sessionCount,
            models: data.modelTokens.filter { $0.value > 0 }.map { model, tokens in
                ModelRow(
                    id: "codex-\(model)", label: model, tokens: tokens, family: .other, cost: nil,
                    versions: [ModelRow.Version(label: model, tokens: tokens, cost: nil)], providers: [.codex]
                )
            },
            projects: data.projectTokens.filter { $0.value > 0 }.map { key, tokens in
                let path = ReportScoping.normalizedPath(key)
                return ReportProjectRow(
                    id: path, name: ProjectFamily.displayName(forKey: path, cwd: path), path: path, tokens: tokens,
                    providers: [.codex], claudeKeys: []
                )
            },
            topSessions: data.topSessions
        )
    }
}

extension ReportProjectRow {
    /// A Claude project keyed by its working directory, or by Claude's project key when no transcript named one.
    init(claude project: ProjectUsage) {
        let path = project.cwd.map(ReportScoping.normalizedPath)
        self.init(
            id: path ?? project.key, name: project.displayName, path: path, tokens: project.tokens,
            providers: [.claude], claudeKeys: [project.key]
        )
    }
}
