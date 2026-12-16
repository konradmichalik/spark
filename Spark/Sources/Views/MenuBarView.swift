import AppKit
import SwiftUI

/// The popover. Level 1 is the overview of the selected provider; a detail screen replaces the
/// content below the header, which stays put (docs/design/rules.md, "Navigation").
struct MenuBarView: View {
    @EnvironmentObject var state: AppState
    @EnvironmentObject var codex: CodexState
    @EnvironmentObject var antigravity: AntigravityState
    @Environment(\.openWindow) private var openWindow
    @AppStorage(UsageProvider.selectionKey) private var selectedProviderRaw = UsageProvider.claude.rawValue
    @AppStorage("showProviderTabValues") private var showProviderTabValues = true
    @State private var screen: PopoverScreen = .overview
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    /// Falls back to Claude whenever Codex is switched off or its sign-in disappears, so a
    /// remembered Codex selection never leaves the popover on an empty tab.
    private var provider: UsageProvider {
        let selected = UsageProvider(rawValue: selectedProviderRaw) ?? .claude
        return sources.contains { $0.provider == selected && $0.isShown } ? selected : .claude
    }

    private var sources: [any UsageSource] { [state, codex, antigravity] }

    private var current: any UsageSource { sources.first { $0.provider == provider } ?? state }

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            PopoverHeader(
                provider: provider,
                screen: $screen,
                showTabs: sources.filter(\.isShown).count > 1,
                tabs: tabs,
                isLoading: isLoading,
                onSelect: select,
                onReport: openReport
            )
            content
                .id(screen)
                // Level 2 pushes in from the right and the overview comes back from the left
                // (docs/design/rules.md, "Motion"). Each screen carries its own edge, so the
                // same transition reads correctly in both directions.
                .transition(
                    reduceMotion
                        ? .identity
                        : .move(edge: screen == .overview ? .leading : .trailing).combined(with: .opacity)
                )
        }
        .clipped()
        .animation(reduceMotion ? nil : .easeOut(duration: 0.22), value: screen)
        .padding(14)
        .frame(width: 320)
        .fixedSize(horizontal: false, vertical: true)
        .background(Theme.paper)
        .background(WindowResizer())
        .onAppear {
            state.startActiveSessionTicker()
            applyRequestedView()
            antigravity.recheckAvailabilityIfMissing()
            antigravity.refreshLimits()
        }
        // The popover window can stay alive between opens, then `onAppear` does not run again.
        .onReceive(NotificationCenter.default.publisher(for: NSWindow.didBecomeKeyNotification)) { _ in
            applyRequestedView()
            antigravity.recheckAvailabilityIfMissing()
            antigravity.refreshLimits()
        }
        .onReceive(NotificationCenter.default.publisher(for: SparkURL.viewRequested)) { note in
            if let id = note.object as? String { show(view: id) }
        }
        .onDisappear {
            state.stopActiveSessionTicker()
            // Reopening the popover always starts on the overview.
            screen = .overview
        }
    }

    @ViewBuilder
    private var content: some View {
        VStack(alignment: .leading, spacing: 16) {
            if screen == .overview, provider == .claude, !state.isAuthenticated {
                // Without a Claude sign-in the popover still opens, so Codex stays one tab away.
                NotConnectedScreen()
                NotConnectedFooter(codexIsActive: codex.isActive)
            } else {
                ProviderScreen(screen: screen, provider: provider) { screen = $0 }
                if screen == .overview {
                    PopoverFooter(lastUpdated: lastUpdated, isLoading: isLoading, onRefresh: refresh)
                }
            }
        }
    }

    /// A `spark://show?view=<id>` request waiting from before the popover opened is consumed once.
    private func applyRequestedView() {
        guard let id = SparkURL.takePendingView() else { return }
        show(view: id)
    }

    /// The Codex tab has no such views, so there the request is dropped and the screen stays as it is.
    private func show(view id: String) {
        if provider == .claude { screen = SparkURL.screen(forView: id) }
    }

    /// Switching providers returns to the overview, so a detail screen never shows one
    /// provider's data under the other's breadcrumb.
    private func select(_ provider: UsageProvider) {
        selectedProviderRaw = provider.rawValue
        screen = .overview
    }

    private func openReport() {
        openWindow(id: WeeklyReportView.windowID)
        NSApp.activate(ignoringOtherApps: true)
    }

    private func refresh() {
        let source = current
        Task { await source.refresh() }
    }

    /// A failing or signed-out provider keeps loading on every poll without ever getting a value,
    /// so only a healthy one shows the tab placeholder.
    private static func awaitsFirstValue(_ source: (any UsageSource)?) -> Bool {
        guard let source, source.isLoading else { return false }
        return !source.connection.hasError && !source.connection.isDisconnected
    }

    private var tabs: [ProviderTab] {
        let snapshots = sources.compactMap(\.snapshot)
        return sources.filter(\.isShown).map(\.provider).map { provider in
            let source = sources.first { $0.provider == provider }
            let value = showProviderTabValues
                ? MenuBarReading.providerValue(for: provider, snapshots: snapshots, mode: "session")
                : nil
            return ProviderTab(
                provider: provider,
                value: value,
                tone: UsageTone(value: value ?? 0, warning: state.warningThreshold, critical: state.criticalThreshold),
                tooltip: source?.tabTooltip,
                isLoading: showProviderTabValues && Self.awaitsFirstValue(source)
            )
        }
    }

    private var isLoading: Bool { current.isLoading }

    private var lastUpdated: Date? { current.lastUpdated }
}
