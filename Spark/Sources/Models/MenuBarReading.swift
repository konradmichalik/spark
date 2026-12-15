import Foundation

enum UsageProvider: String, CaseIterable, SegmentLabeled {
    case claude, codex, antigravity

    var segmentLabel: String {
        switch self {
        case .claude: "Claude"
        case .codex: "Codex"
        case .antigravity: "Antigravity"
        }
    }

    var name: String { segmentLabel }
}

extension UsageProvider {
    /// Antigravity has no limit history, so the report has no Limits figures for it.
    var hasLimits: Bool { self != .antigravity }

    /// The `@AppStorage` key of the popover tab the user opened last. The menu bar shows the
    /// same provider, so switching tabs is how a user picks what the menu bar reports.
    static let selectionKey = "selectedProvider"
}

/// What the menu bar label shows: `value` drives the ring and its tone, `text` is the
/// percentage next to it, `provider` the tab the value belongs to.
struct MenuBarReading: Equatable {
    let value: Double
    let text: String
    let provider: UsageProvider

    /// No fresh value: connection lost, sign-in needed, a failed fetch, or no update for an hour
    /// (polling runs every 5 to 30 minutes).
    static func isStale(needsReconnect: Bool, needsSignIn: Bool, hasError: Bool, lastUpdated: Date, now: Date) -> Bool {
        needsReconnect || needsSignIn || hasError || now.timeIntervalSince(lastUpdated) > 3600
    }

    /// The selected provider's value. Falls back to Claude when that provider has no snapshot
    /// (Codex selected but signed out or switched off), so the label never goes blank.
    static func resolve(
        snapshots: [ProviderSnapshot],
        value valueMode: String,
        provider: UsageProvider,
        locale: Locale = .current
    ) -> MenuBarReading {
        let chosen = snapshots.first { $0.provider == provider } ?? snapshots.first { $0.provider == .claude }
        let value = chosen?.value(mode: valueMode) ?? 0
        return MenuBarReading(value: value, text: UsageFormat.percent(value, locale: locale), provider: chosen?.provider ?? .claude)
    }

    /// One provider's value for a `menuBarValue` mode, or nil when that provider has no data.
    static func providerValue(for provider: UsageProvider, snapshots: [ProviderSnapshot], mode: String) -> Double? {
        snapshots.first { $0.provider == provider }?.value(mode: mode)
    }
}

/// The connection facts of the one provider the menu bar shows. Each provider fills in only its
/// own, so Claude's reconnect state never dims or labels Codex (and the other way round).
struct MenuBarConnection: Equatable {
    let needsReconnect: Bool
    let needsSignIn: Bool
    let hasError: Bool
    let lastUpdated: Date

    /// A logged-out Claude has no fresh value either: it counts as needing a sign-in.
    static func claude(isAuthenticated: Bool, needsReconnect: Bool, hasError: Bool, lastUpdated: Date) -> MenuBarConnection {
        MenuBarConnection(needsReconnect: needsReconnect, needsSignIn: !isAuthenticated, hasError: hasError, lastUpdated: lastUpdated)
    }

    /// `lastUpdated` is nil before the first successful poll, which reads as stale.
    static func codex(needsSignIn: Bool, hasError: Bool, lastUpdated: Date?) -> MenuBarConnection {
        MenuBarConnection(needsReconnect: false, needsSignIn: needsSignIn, hasError: hasError, lastUpdated: lastUpdated ?? .distantPast)
    }

    /// A provider that only counts local tokens has nothing to connect to and nothing that goes stale.
    static let localOnly = MenuBarConnection(needsReconnect: false, needsSignIn: false, hasError: false, lastUpdated: .distantFuture)

    var isDisconnected: Bool { needsReconnect || needsSignIn }

    func isStale(now: Date) -> Bool {
        MenuBarReading.isStale(
            needsReconnect: needsReconnect, needsSignIn: needsSignIn, hasError: hasError, lastUpdated: lastUpdated, now: now
        )
    }
}
