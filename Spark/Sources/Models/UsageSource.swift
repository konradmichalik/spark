import Foundation

/// The figures the menu bar and the provider tabs read from one provider, whatever its windows
/// are called. A window the plan does not have is `nil` and falls back to the highest one, so a
/// Pro plan (no 5h window) or a Free plan (one 30-day window) never reads as an idle 0%.
struct ProviderSnapshot: Equatable, Sendable {
    let provider: UsageProvider
    let session: Double?
    let weekly: Double?
    let maxUtilization: Double

    /// The value for a `menuBarValue` mode: "session", "weekly", or the highest window.
    func value(mode: String) -> Double {
        switch mode {
        case "session": session ?? maxUtilization
        case "weekly": weekly ?? maxUtilization
        default: maxUtilization
        }
    }
}

/// One usage provider as the menu bar and the popover frame see it. `AppState` (Claude) and
/// `CodexState` (Codex) and `AntigravityState` (Antigravity, local tokens only) conform, so those views read values instead of naming a provider.
@MainActor
protocol UsageSource: AnyObject {
    var provider: UsageProvider { get }
    /// False while the provider is switched off or unavailable, so it takes no tab and no menu bar value.
    var isShown: Bool { get }
    /// The latest figures. `nil` while the provider has no data yet (Codex before its first poll);
    /// Claude always reports its current `usageData`.
    var snapshot: ProviderSnapshot? { get }
    var connection: MenuBarConnection { get }
    var isLoading: Bool { get }
    var history: [UsageSnapshot] { get }
    var lastUpdated: Date? { get }
    /// Plan and sign-in route for the provider tab's tooltip.
    var tabTooltip: String? { get }
    func refresh() async
}

extension ProviderSnapshot {
    init(claude data: UsageData) {
        self.init(provider: .claude, session: data.session?.utilization, weekly: data.weekly?.utilization, maxUtilization: data.maxUtilization)
    }

    init(antigravity limits: AntigravityLimits) {
        self.init(
            provider: .antigravity, session: limits.usageData.session?.utilization, weekly: limits.usageData.weekly?.utilization,
            maxUtilization: limits.maxUtilization
        )
    }

    init(codex usage: CodexUsage) {
        self.init(
            provider: .codex, session: usage.usageData.session?.utilization, weekly: usage.usageData.weekly?.utilization,
            maxUtilization: usage.maxUtilization
        )
    }
}

extension AppState: UsageSource {
    var provider: UsageProvider { .claude }
    var isShown: Bool { true }
    var snapshot: ProviderSnapshot? { ProviderSnapshot(claude: usageData) }
    var lastUpdated: Date? { usageData.lastUpdated }

    var tabTooltip: String? {
        ProviderTabSummary.tooltip(plan: accountTier.displayName, signIn: "via \(authMethod.rawValue)")
    }

    func refresh() async { await fetchUsage() }

    var connection: MenuBarConnection {
        .claude(
            isAuthenticated: isAuthenticated, needsReconnect: needsReconnect,
            hasError: lastError != nil && !isRateLimited, lastUpdated: usageData.lastUpdated
        )
    }
}

extension CodexState: UsageSource {
    var provider: UsageProvider { .codex }
    var isShown: Bool { isActive }
    var snapshot: ProviderSnapshot? { usage.map(ProviderSnapshot.init(codex:)) }
    var lastUpdated: Date? { usage?.usageData.lastUpdated }

    var tabTooltip: String? {
        ProviderTabSummary.tooltip(plan: ProviderTabSummary.codexPlan(usage?.planDisplayName), signIn: "via Codex CLI")
    }

    func refresh() async { await fetchUsage(force: true) }

    var connection: MenuBarConnection {
        .codex(needsSignIn: needsSignIn, hasError: lastError != nil && !isRateLimited, lastUpdated: usage?.usageData.lastUpdated)
    }
}

extension AntigravityState: UsageSource {
    var provider: UsageProvider { .antigravity }
    var isShown: Bool { isActive }
    /// `nil` while the limits are off or not read yet, so the menu bar falls back to another provider's value.
    var snapshot: ProviderSnapshot? { readsLimits ? limits.map(ProviderSnapshot.init(antigravity:)) : nil }
    var connection: MenuBarConnection {
        guard readsLimits else { return .localOnly }
        // The CLI is the sign-in, and before the first read there is nothing fresh to show.
        return .codex(
            needsSignIn: limitsFailure == .signInNeeded, hasError: limitsFailure.map { $0 != .signInNeeded } ?? false,
            lastUpdated: limitsUpdatedAt
        )
    }
    var isLoading: Bool { isLoadingLimits }
    var history: [UsageSnapshot] { [] }
    var lastUpdated: Date? { limitsUpdatedAt ?? scannedAt }
    var tabTooltip: String? { readsLimits ? "Limits via the Antigravity CLI" : "Local CLI sessions" }

    func refresh() async {
        refreshStats()
        refreshVolumeHistory()
        refreshLimits(force: true)
    }
}
