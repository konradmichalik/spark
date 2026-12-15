import Foundation

/// The provider filter of the usage report: every provider together, or one of them.
enum ReportScope: Hashable, SegmentLabeled {
    case all
    case only(UsageProvider)

    /// The filter's options for the providers the report shows: All, then one per provider.
    static func options(shown: [UsageProvider]) -> [ReportScope] { [.all] + shown.map { .only($0) } }

    /// The providers the scope adds up, in the order the report lists them.
    var providers: [UsageProvider] {
        switch self {
        case .all: UsageProvider.allCases
        case .only(let provider): [provider]
        }
    }

    func includes(_ provider: UsageProvider) -> Bool { providers.contains(provider) }

    var segmentLabel: String {
        switch self {
        case .all: "All"
        case .only(let provider): provider.segmentLabel
        }
    }
}

/// What the report knows about Codex for the shown period and the one before it.
struct CodexReportData: Equatable, Sendable {
    /// Fresh tokens per day key, from the start of the previous period.
    var dayTokens: [String: Int]
    /// Fresh tokens per raw model name, for the shown period.
    var modelTokens: [String: Int]
    /// Fresh tokens per Codex working directory, for the shown period.
    var projectTokens: [String: Int] = [:]
    /// Sessions with activity in the shown period.
    var sessionCount = 0
    /// The shown period's sessions with the most fresh tokens.
    var topSessions: [SessionUsage] = []

    var hasUse: Bool { dayTokens.values.contains { $0 > 0 } }

    func tokens(from start: Date, to end: Date, calendar: Calendar) -> Int {
        let first = TranscriptCache.dayKey(for: start, calendar: calendar)
        let last = TranscriptCache.dayKey(for: end, calendar: calendar)
        return dayTokens.filter { $0.key >= first && $0.key <= last }.values.reduce(0, +)
    }
}

struct ScopedTotals: Equatable {
    let current: Int
    let previous: Int
    let trendPercent: Double?
}

/// Which sections the report shows for a scope and how the scopes combine their numbers. Pace,
/// API cost and cache notes only use Claude data.
enum ReportScoping {
    /// A scope that names a provider that is not shown falls back to Claude, so a report without a
    /// second provider has no filter.
    static func effective(_ selected: ReportScope, shown: [UsageProvider]) -> ReportScope {
        switch selected {
        case .all: shown.count > 1 ? .all : .only(.claude)
        case .only(let provider): shown.contains(provider) ? selected : .only(.claude)
        }
    }

    /// Cached Codex numbers only count while they were scanned for the period now shown, so a
    /// period or provider change never displays the previous scan's totals.
    static func codexData(_ data: CodexReportData?, loadedFor loadedKey: String?, wanted wantedKey: String) -> CodexReportData? {
        loadedKey == wantedKey ? data : nil
    }

    /// API cost keeps its slot in every scope; outside Claude's own scope this says why the value
    /// is partial or missing.
    static func costNote(_ scope: ReportScope) -> String? {
        switch scope {
        case .all: "Claude only"
        case .only(.claude): nil
        case .only(let provider): "Not calculated for \(provider.name)"
        }
    }

    static func costTooltip(_ text: String, scope: ReportScope) -> String {
        scope == .all ? "Claude only. \(text)" : text
    }

    /// The data of the providers a scope adds up.
    private static func included(_ scope: ReportScope, _ data: [ProviderReportData]) -> [ProviderReportData] {
        data.filter { scope.includes($0.provider) }
    }

    static func dayTokens(_ scope: ReportScope, data: [ProviderReportData]) -> [String: Int] {
        included(scope, data).reduce(into: [:]) { $0.merge($1.dayTokens, uniquingKeysWith: +) }
    }

    /// Claude's fresh tokens per day from the rollups and the live scan. Rollups outlive deleted
    /// transcripts, so a total summed from them needs their days too, or its average runs high.
    static func persistedDayTokens(rollups: [String: DailyRollup], live: [String: Int]) -> [String: Int] {
        rollups.mapValues(\.real).merging(live, uniquingKeysWith: max)
    }

    /// The days of the range on which the scope used tokens.
    static func activeDays(_ dayTokens: [String: Int], from start: Date, to end: Date, calendar: Calendar = .current) -> Int {
        let first = TranscriptCache.dayKey(for: start, calendar: calendar)
        let last = TranscriptCache.dayKey(for: end, calendar: calendar)
        return dayTokens.filter { $0.key >= first && $0.key <= last && $0.value > 0 }.count
    }

    static func totals(_ scope: ReportScope, data: [ProviderReportData]) -> ScopedTotals {
        let shown = included(scope, data)
        let current = shown.reduce(0) { $0 + $1.currentTokens }
        let previous = shown.reduce(0) { $0 + $1.previousTokens }
        let trend = previous > 0 ? Double(current - previous) / Double(previous) * 100 : nil
        return ScopedTotals(current: current, previous: previous, trendPercent: trend)
    }

    /// Sessions with activity in the period, the providers added up in All.
    static func sessionCount(_ scope: ReportScope, data: [ProviderReportData]) -> Int {
        included(scope, data).reduce(0) { $0 + $1.sessionCount }
    }

    /// The tokens of All split by provider, each with its share in percent.
    static func providerSplit(data: [ProviderReportData]) -> [ReportProviderShare] {
        let total = data.reduce(0) { $0 + $1.currentTokens }
        return data.map { entry in
            ReportProviderShare(provider: entry.provider, tokens: entry.currentTokens, percent: StatisticsText.share(entry.currentTokens, of: total))
        }
    }

    static func modelRows(_ scope: ReportScope, data: [ProviderReportData]) -> [ModelRow] {
        included(scope, data).flatMap(\.models).enumerated()
            .sorted { $0.element.tokens != $1.element.tokens ? $0.element.tokens > $1.element.tokens : $0.offset < $1.offset }
            .map(\.element)
    }

    /// The scope's projects, largest first. In All a working directory both providers used is one
    /// row: Claude's `cwd` and Codex's keys are both the directory the CLI ran in. A Claude
    /// project whose transcripts never named a `cwd` cannot be matched and stays its own row.
    static func projectRows(_ scope: ReportScope, data: [ProviderReportData]) -> [ReportProjectRow] {
        let byDirectory = Dictionary(grouping: included(scope, data).flatMap(\.projects), by: \.id)
        let merged: [ReportProjectRow] = byDirectory.values.compactMap { rows in
            rows.dropFirst().reduce(rows.first) { merged, row in merged?.merging(row) }
        }
        return merged.sorted { $0.tokens != $1.tokens ? $0.tokens > $1.tokens : $0.id < $1.id }
    }

    /// The CLIs write the directory as the shell had it; only a trailing slash differs in practice.
    static func normalizedPath(_ path: String) -> String {
        path.count > 1 && path.hasSuffix("/") ? normalizedPath(String(path.dropLast())) : path
    }
}

/// One provider's part of the tokens in All, for the split under the totals.
struct ReportProviderShare: Equatable {
    let provider: UsageProvider
    let tokens: Int
    /// Percent of the shown providers' tokens.
    let percent: Double
}

/// One project of the report's breakdown, with the providers that worked in it for the logos in All.
struct ReportProjectRow: Identifiable, Equatable, Sendable {
    /// The working directory, or Claude's project key when no transcript named one.
    let id: String
    let name: String
    /// `nil` when only Claude's encoded project key is known, so there is nothing to reveal.
    let path: String?
    let tokens: Int
    let providers: Set<UsageProvider>
    /// Claude's project keys in the row, the keys into `CostSummary.byProject`.
    let claudeKeys: [String]

    func merging(_ other: ReportProjectRow) -> ReportProjectRow {
        ReportProjectRow(
            id: id, name: name, path: path ?? other.path, tokens: tokens + other.tokens,
            providers: providers.union(other.providers), claudeKeys: (claudeKeys + other.claudeKeys).sorted()
        )
    }
}
