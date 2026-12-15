import SwiftUI

/// The usage report window: a week's or a calendar month's usage against the period before it,
/// navigable back one period at a time. Level 1 is the overview, Activity, Limits and Breakdown
/// are pushed inside the window as level 2 (docs/design/rules.md, "Navigation" and "Windows").
struct WeeklyReportView: View {
    static let windowID = "weeklyReport"

    @EnvironmentObject var state: AppState
    @EnvironmentObject private var codex: CodexState
    @EnvironmentObject private var antigravity: AntigravityState

    @State private var selectedScope = ReportScope.all
    @State private var screen = ReportScreen.overview
    @State private var breakdownTab = ReportBreakdownTab.models
    @State private var cachedCodexData: CodexReportData?
    @State private var codexLoadedKey: String?
    @State private var cachedAntigravityData: AntigravityReportData?
    @State private var antigravityLoadedKey: String?
    @State private var contentHeight: CGFloat = 0
    @State private var visibleHeight: CGFloat = 0
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        // The header stays outside the scroll view: the period controls are what someone reaches
        // for after scrolling down, on both levels.
        VStack(spacing: 0) {
            header
                .padding(.horizontal, 20)
                .frame(minHeight: 52)
            Rectangle().fill(Theme.hairline).frame(height: 1)
            if let report = state.weeklyReport, screen != .overview || hasFilter {
                let providers = providerData(report)
                ReportScopeBar(
                    selection: $selectedScope, screen: $screen, scope: scope, showsFilter: hasFilter, shown: shownProviders,
                    tokens: { ReportScoping.totals($0, data: providers).current }
                )
                .padding(.horizontal, 20)
                .padding(.top, 12)
            }
            scrollArea
        }
        .animation(reduceMotion ? nil : .easeOut(duration: 0.22), value: screen)
        .frame(minWidth: 460, idealWidth: 560, minHeight: 420, idealHeight: 660)
        .background(Theme.paper)
        .background(ReportWindowFitter(content: contentHeight, visible: visibleHeight, screen: screen))
        .task {
            // Always starts on the overview of the current week, so reopening never strands the
            // user on a past period or a level 2 screen they left the window on.
            screen = .overview
            selectedScope = .all
            state.loadWeeklyReport(period: .week, offset: 0)
        }
        .task(id: "\(codex.isEnabled)-\(antigravity.isActive)") {
            let codexDay = codex.isEnabled ? await codex.earliestActivityDay() : nil
            let antigravityDay = antigravity.isActive ? await antigravity.earliestActivityDay() : nil
            state.extraEarliestDay = [codexDay, antigravityDay].compactMap { $0 }.min()
        }
        .task(id: codexLoadKey) { await loadCodexData() }
        .task(id: antigravityLoadKey) { await loadAntigravityData() }
    }

    private var scrollArea: some View {
        ScrollView {
            // Old and new screen overlap while one pushes the other out.
            ZStack(alignment: .topLeading) {
                content
                    .id(screen)
                    .transition(
                        reduceMotion ? .identity : .move(edge: screen == .overview ? .leading : .trailing).combined(with: .opacity)
                    )
            }
            .padding(20)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(GeometryReader { Color.clear.preference(key: ReportContentHeightKey.self, value: $0.size.height) })
        }
        .background(GeometryReader { Color.clear.preference(key: ReportVisibleHeightKey.self, value: $0.size.height) })
        .onPreferenceChange(ReportContentHeightKey.self) { contentHeight = $0 }
        .onPreferenceChange(ReportVisibleHeightKey.self) { visibleHeight = $0 }
        // Dims stale numbers while a reopen or period change re-scans.
        .opacity(state.isLoadingWeeklyReport || isLoadingCodexData || isLoadingAntigravityData ? 0.5 : 1)
    }

    /// Only the scan that belongs to the shown period; empty while a new one is running.
    private var codexData: CodexReportData? {
        ReportScoping.codexData(cachedCodexData, loadedFor: codexLoadedKey, wanted: codexLoadKey)
    }

    /// Every provider's numbers for the shown period, in the order the report lists them.
    private func providerData(_ report: PeriodReport) -> [ProviderReportData] {
        let claudeDays = ReportScoping.persistedDayTokens(rollups: state.rollups, live: report.dayTokens)
        return [.claude(report, dayTokens: claudeDays)]
            + (codexShown ? [.codex(codexData, report: report)] : [])
            + (antigravity.isActive ? [.antigravity(antigravityData, report: report)] : [])
    }

    /// The providers the report lists, in its order.
    private var shownProviders: [UsageProvider] {
        [.claude] + (codexShown ? [.codex] : []) + (antigravity.isActive ? [.antigravity] : [])
    }

    /// The provider filter and its breadcrumb exist once a second provider counts.
    private var hasFilter: Bool { shownProviders.count > 1 }

    /// Only the scan that belongs to the shown period, like `codexData`.
    private var antigravityData: AntigravityReportData? { antigravityLoadedKey == antigravityLoadKey ? cachedAntigravityData : nil }

    private var isLoadingAntigravityData: Bool { antigravity.isActive && antigravityLoadedKey != antigravityLoadKey }

    private var antigravityLoadKey: String {
        guard let report = state.weeklyReport else { return "none" }
        return "\(report.previousStart.timeIntervalSince1970)-\(report.rangeStart.timeIntervalSince1970)-\(antigravity.isActive)"
    }

    /// A switched-off or unavailable Antigravity is not read at all.
    private func loadAntigravityData() async {
        let key = antigravityLoadKey
        guard let report = state.weeklyReport, antigravity.isActive else {
            cachedAntigravityData = nil
            antigravityLoadedKey = key
            return
        }
        let range = CodexReportRange(report: report)
        let data = await antigravity.reportData(previousStart: range.previousStart, start: range.start, until: range.until)
        guard !Task.isCancelled, let data else { return }
        cachedAntigravityData = data
        antigravityLoadedKey = key
    }

    /// Codex counts once it is active, or when signed out but its local files still hold use.
    private var codexShown: Bool { codex.isActive || codexData?.hasUse == true }

    private var isLoadingCodexData: Bool { codex.isEnabled && codexLoadedKey != codexLoadKey }

    private var scope: ReportScope {
        ReportScoping.effective(selectedScope, shown: shownProviders)
    }

    private var codexLoadKey: String {
        guard let report = state.weeklyReport else { return "none" }
        return "\(report.previousStart.timeIntervalSince1970)-\(report.rangeStart.timeIntervalSince1970)-\(codex.isEnabled)"
    }

    /// A switched-off Codex is not read at all.
    private func loadCodexData() async {
        let key = codexLoadKey
        guard let report = state.weeklyReport, codex.isEnabled else {
            cachedCodexData = nil
            codexLoadedKey = key
            return
        }
        let range = CodexReportRange(report: report)
        let data = await codex.reportData(previousStart: range.previousStart, start: range.start, until: range.until)
        guard !Task.isCancelled else { return }
        cachedCodexData = data
        codexLoadedKey = key
    }

    @ViewBuilder
    private var content: some View {
        if let report = state.weeklyReport, report.hasData || codexData?.hasUse == true || antigravityData?.hasUse == true {
            screenContent(ReportData(report: report, scope: scope, providers: providerData(report), state: state, codexState: codex))
        } else if state.weeklyReport == nil {
            // Covers the gap before `.task` fires and the load itself.
            ProgressView()
                .frame(maxWidth: .infinity)
                .padding(.top, 40)
        } else {
            DetailNote(text: "No usage data yet.")
                .padding(.top, 40)
        }
    }

    @ViewBuilder
    private func screenContent(_ data: ReportData) -> some View {
        switch screen {
        case .overview:
            ReportOverview(
                report: data.report, scope: scope, providers: data.providers, series: data.series, limits: data.limits,
                dayTokens: data.dayTokens, showApiCost: state.showApiCost, open: { screen = $0 },
                openBreakdown: { tab in
                    breakdownTab = tab
                    screen = .breakdown
                }
            )
        case .activity:
            ReportActivityScreen(
                series: data.series, scope: scope, period: data.report.period,
                weekdayProfile: WeekdayProfile.make(dayTokens: data.dayTokens, start: data.report.rangeStart, end: data.report.rangeEnd)
            )
        case .limits:
            ReportLimitsScreen(limits: data.limits, period: data.report.period)
        case .breakdown:
            ReportBreakdownScreen(tab: $breakdownTab, scope: scope, report: data.report, providers: data.providers)
        }
    }

    private var header: some View {
        HStack(spacing: 12) {
            Text("Usage report")
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(Theme.ink)
            Spacer()
            PaperSegments(selection: periodBinding, options: ReportPeriod.allCases, label: "Period")
                .disabled(state.isLoadingWeeklyReport)
            periodNavigator
        }
    }

    private var periodBinding: Binding<ReportPeriod> {
        Binding(get: { state.reportPeriod }, set: { state.loadWeeklyReport(period: $0, offset: 0) })
    }

    private var periodNavigator: some View {
        let noun = state.reportPeriod == .month ? "month" : "week"
        return HStack(spacing: 2) {
            navigationButton(.chevronLeft, label: "Previous \(noun)", enabled: state.canGoToEarlierPeriod, action: state.goToEarlierPeriod)
            Text(periodTitle)
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(Theme.ink)
                .monospacedDigit()
                .lineLimit(1)
                .fixedSize(horizontal: true, vertical: false)
                .frame(minWidth: 110)
            navigationButton(.chevronRight, label: "Next \(noun)", enabled: state.canGoToLaterPeriod, action: state.goToLaterPeriod)
        }
    }

    private func navigationButton(_ icon: TablerIcon, label: String, enabled: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            TablerIconView(icon, size: 13, color: Theme.inkSecondary, isDecorative: false)
                .frame(width: 26, height: 26)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(state.isLoadingWeeklyReport || !enabled)
        .opacity(enabled ? 1 : 0.35)
        .tooltip(label)
        .accessibilityLabel(label)
    }

    private var periodTitle: String {
        guard let report = state.weeklyReport else { return "" }
        return ReportText.periodTitle(report.period, start: report.rangeStart, end: report.rangeEnd)
    }
}

/// The figures both levels draw from, for one period and scope.
@MainActor
private struct ReportData {
    let report: PeriodReport
    let providers: [ProviderReportData]
    /// The scope's fresh tokens per day. Rollups outlive deleted transcripts, so they count too.
    let dayTokens: [String: Int]
    let series: ReportDaySeries
    let limits: [ReportLimits]

    init(report: PeriodReport, scope: ReportScope, providers: [ProviderReportData], state: AppState, codexState: CodexState) {
        let shown = providers.map(\.provider)
        let range = ReportDaySeries.range(for: report)
        self.report = report
        self.providers = providers
        dayTokens = ReportScoping.dayTokens(scope, data: providers)
        series = ReportDaySeries.make(data: providers, scope: scope, start: range.start, end: range.end)
        let sources: [any UsageSource] = [state, codexState]
        limits = scope.providers.filter { shown.contains($0) && $0.hasLimits }.map { provider in
            ReportLimits.make(
                provider: provider, snapshots: sources.first { $0.provider == provider }?.history ?? [], start: range.start, end: range.end,
                isCurrentPeriod: report.periodOffset == 0
            )
        }
    }
}
