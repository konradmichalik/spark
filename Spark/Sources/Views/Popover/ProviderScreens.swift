import SwiftUI

/// The screen of the selected provider below the popover's header: its overview, or one detail
/// screen under the breadcrumb (docs/design/rules.md, "Navigation"). The one place the popover
/// picks a screen by provider.
struct ProviderScreen: View {
    let screen: PopoverScreen
    let provider: UsageProvider
    let navigate: (PopoverScreen) -> Void

    @EnvironmentObject var state: AppState
    @EnvironmentObject var codex: CodexState
    @EnvironmentObject var antigravity: AntigravityState

    var body: some View {
        switch screen {
        case .overview:
            overview
        case .history:
            switch provider {
            case .claude: HistoryScreen(history: state.history, rollups: state.rollups)
            case .codex:
                HistoryScreen(
                    history: codex.history, rollups: [:], showsVolume: true,
                    volumeTokensByDay: codex.volumeTokensByDay,
                    isLoadingVolumeHistory: codex.isLoadingVolumeHistory,
                    onRequestVolume: codex.refreshVolumeHistory
                )
            case .antigravity:
                HistoryScreen(
                    history: [], rollups: [:], showsLimits: false, volumeSource: "Antigravity",
                    volumeTokensByDay: antigravity.volumeTokensByDay,
                    isLoadingVolumeHistory: antigravity.isLoadingVolumeHistory,
                    onRequestVolume: antigravity.refreshVolumeHistory
                )
            }
        case .sessions:
            SessionsScreen(sessions: state.activeSessions)
        case .statistics:
            switch provider {
            case .claude: ClaudeStatisticsScreen()
            case .codex: CodexStatisticsScreen(codex: codex)
            case .antigravity: AntigravityStatisticsScreen(antigravity: antigravity)
            }
        case .limits:
            limits
        }
    }

    @ViewBuilder
    private var overview: some View {
        switch provider {
        case .claude:
            ClaudeOverview(open: navigate)
        case .codex:
            CodexOverview(
                codex: codex, warning: state.warningThreshold, critical: state.criticalThreshold,
                style: state.usageDisplayStyle, showStats: state.showStats, showGraph: state.showGraph,
                showProjection: state.showProjection, open: navigate
            )
        case .antigravity:
            AntigravityOverview(
                antigravity: antigravity, warning: state.warningThreshold, critical: state.criticalThreshold,
                style: state.usageDisplayStyle, open: navigate
            )
        }
    }

    @ViewBuilder
    private var limits: some View {
        switch provider {
        case .claude:
            LimitsScreen(sections: state.moreLimits, emptyText: state.isLoading ? nil : "No further limits.")
        case .codex:
            LimitsScreen(
                sections: codex.usage.map {
                    AllLimits.codex($0, warning: state.warningThreshold, critical: state.criticalThreshold)
                } ?? LimitSections(limits: [], extras: []),
                emptyText: codex.isLoading ? nil : "No further limits."
            )
        case .antigravity:
            if !antigravity.readsLimits {
                DetailNote(text: "Spark does not read Antigravity's limits.")
            } else if let failure = antigravity.limitsFailure {
                DetailNote(text: failure.message)
            } else {
                LimitsScreen(
                    sections: antigravity.limits.map {
                        AllLimits.antigravity($0, warning: state.warningThreshold, critical: state.criticalThreshold)
                    } ?? LimitSections(limits: [], extras: []),
                    emptyText: antigravity.isLoadingLimits ? nil : "No further limits."
                )
            }
        }
    }
}
