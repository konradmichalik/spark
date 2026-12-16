import Foundation

/// What the session bar draws for the projection: hollow dots up to `projected`, red when the
/// limit is reached before the reset (docs/design/rules.md, "Dot language").
struct SessionForecast: Equatable {
    let projected: Double?
    let reachesLimit: Bool

    init(projected: Double?, reachesLimit: Bool) {
        self.projected = projected
        self.reachesLimit = reachesLimit
    }

    /// The forecast's own colour, for hollow dots, marker and forecast line: grey while the
    /// session lands below 90 %, ochre from 90 %, red when it reaches the limit before the reset.
    var tone: UsageTone {
        if reachesLimit { return .critical }
        guard let projected else { return .normal }
        return projected >= 90 ? .warning : .normal
    }

    init(_ projection: ProjectionResult) {
        switch projection {
        case .safe(let value): self.init(projected: min(max(value, 0), 100), reachesLimit: false)
        case .limitReached: self.init(projected: 100, reachesLimit: true)
        case .insufficientData: self.init(projected: nil, reachesLimit: false)
        }
    }
}

/// Short values for the overview rows (docs/design/rules.md, "Navigation").
enum OverviewSummary {
    static func statisticsValue(tokens: Int?, messages: Int?) -> String? {
        if let tokens, tokens > 0 { return "\(formatTokenCount(tokens)) tokens" }
        guard let messages else { return nil }
        return messages == 1 ? "1 message" : "\(messages) messages"
    }

    /// The value of the "More limits" row; without any further limit the row is not shown.
    static func moreLimitsValue(count: Int) -> String? {
        guard count > 0 else { return nil }
        return count == 1 ? "1 limit" : "\(count) limits"
    }
}

/// The popover's two navigation levels: the overview and one detail screen at a time.
enum PopoverScreen: Hashable {
    case overview, history, sessions, statistics, limits

    var title: String {
        switch self {
        case .overview: ""
        case .history: "History"
        case .sessions: "Active sessions"
        case .statistics: "Statistics"
        case .limits: "More limits"
        }
    }
}

/// The tooltip of a provider tab: plan and sign-in path, whichever is known.
enum ProviderTabSummary {
    /// What VoiceOver reads for a tab: the alert icon carries a state, so the state is spoken too.
    /// A tab still waiting for its first value is read as loading, not as the placeholder.
    static func spokenLabel(name: String, percent: String?, tone: UsageTone, isLoading: Bool = false) -> String {
        let state: String? = switch tone {
        case .normal: nil
        case .warning: "warning"
        case .critical: "critical"
        }
        let value = percent ?? (isLoading ? "loading" : nil)
        return [name, value, state].compactMap { $0 }.joined(separator: ", ")
    }

    /// The tab's value. Before the first value arrives a loading tab shows a placeholder of the
    /// percent's shape, so the tab row does not shift when the number comes in.
    static func valueText(value: Double?, isLoading: Bool, locale: Locale = .current) -> String? {
        if let value { return UsageFormat.percent(value, locale: locale) }
        guard isLoading else { return nil }
        return UsageFormat.percent(0, locale: locale).replacingOccurrences(of: "0", with: UsageFormat.loadingDigits)
    }

    static func tooltip(plan: String?, signIn: String?) -> String? {
        let parts = [plan, signIn].compactMap { $0 }.filter { !$0.isEmpty }
        return parts.isEmpty ? nil : parts.joined(separator: " · ")
    }

    static func codexPlan(_ planName: String?) -> String? {
        guard let planName, !planName.isEmpty else { return nil }
        return "ChatGPT \(planName)"
    }
}

/// What the overview leads with when a provider reports no session window: Codex Pro sends only
/// the weekly window, Free a single 30-day one that lands among the other limits.
enum HeadlineLimit {
    struct Headline {
        let label: String
        let bucket: UsageBucket
        let window: TimeInterval
    }

    static func withoutSession(weekly: UsageBucket?, others: [CodexNamedLimit]) -> Headline? {
        if let weekly { return Headline(label: "WEEK", bucket: weekly, window: 7 * 86_400) }
        return others.first.map { Headline(label: $0.label.uppercased(), bucket: $0.bucket, window: TimeInterval($0.windowSeconds)) }
    }

    static func emptyText(limitReached: Bool) -> String {
        limitReached ? "Usage limit reached" : "No limits reported for this plan"
    }

    /// Tooltips only show on hover, so VoiceOver gets the forecast through the value.
    static func accessibilityValue(_ value: Double, detail: String?, locale: Locale = .current) -> String {
        [UsageFormat.percent(value, locale: locale), detail].compactMap { $0 }.joined(separator: ". ")
    }
}

/// The popover footer's refresh text. Kept out of the view: a SwiftUI `View` and its static
/// members are main-actor isolated on older SDKs, which tests calling it could not reach.
enum FooterText {
    static func relative(_ date: Date, now: Date = Date()) -> String {
        let interval = now.timeIntervalSince(date)
        if interval < 5 { return "just now" }
        if interval < 60 { return "\(Int(interval))s ago" }
        if interval < 3600 { return "\(Int(interval / 60))m ago" }
        return "\(Int(interval / 3600))h ago"
    }

    static func status(isLoading: Bool, lastUpdated: Date?, now: Date = Date()) -> String {
        if isLoading { return "Updating\u{2026}" }
        guard let lastUpdated else { return "Not updated yet" }
        return "Updated \(relative(lastUpdated, now: now))"
    }
}
