import SwiftUI

/// The Antigravity overview: it has no plan limit, so it is a note and the way into the statistics.
struct AntigravityOverview: View {
    @ObservedObject var antigravity: AntigravityState
    let open: (PopoverScreen) -> Void

    var body: some View {
        DetailNote(text: "Tokens of local Antigravity CLI sessions. There is no plan limit to show.")
        if let days = antigravity.volumeTokensByDay, days.values.contains(where: { $0 > 0 }) {
            VolumeCard(days: VolumeDaySeries.build(tokensByDay: days, timeRange: .sevenDays)) { open(.history) }
        }
        OverviewRows(rows: rows, onOpen: open)
            .onAppear {
                antigravity.refreshStats()
                antigravity.refreshVolumeHistory()
            }
    }

    private var rows: [OverviewRow] {
        guard let stats = antigravity.stats, stats.fileCount > 0 else { return [] }
        return [OverviewRow(
            screen: .statistics, icon: .dots(.statistics), label: "Statistics",
            value: OverviewSummary.statisticsValue(tokens: stats.realTokens, messages: stats.messageCount)
        )]
    }
}

/// The last seven days' tokens as dot columns, the overview's way into the Volume graph.
private struct VolumeCard: View {
    let days: [VolumeDay]
    let onOpen: () -> Void

    var body: some View {
        let columns = VolumeColumns.make(days)
        Button(action: onOpen) {
            PaperCard {
                VStack(alignment: .leading, spacing: 8) {
                    HStack(spacing: 10) {
                        Text("Daily tokens").font(.system(size: 12.5)).foregroundStyle(Theme.ink)
                        Spacer()
                        Text("7 days").font(.system(size: 11)).foregroundStyle(Theme.inkSecondary)
                        TablerIconView(.chevronRight, size: 11, color: Theme.inkTertiary)
                    }
                    DotColumnsChart(columns: columns) { VolumeHover.text(for: $0, days: days, columns: columns) }
                        .frame(height: 56)
                        .accessibilityHidden(true)
                    HistoryAxisLabels(labels: HistoryAxis.labels(items: HistoryLayout.items(columns), columns: columns, includesDate: true))
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 10)
                .contentShape(Rectangle())
            }
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Daily tokens, last 7 days")
        .accessibilityValue("\(formatTokenCount(days.reduce(0) { $0 + ($1.tokens) })) tokens in total")
        .accessibilityHint("Opens the volume graph")
    }
}

/// The Antigravity Statistics screen: Codex's structure without the API cost and the projects, which
/// a transcript has no data for.
struct AntigravityStatisticsScreen: View {
    @ObservedObject var antigravity: AntigravityState

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            PeriodSwitch(period: antigravity.statsPeriod, onSelect: antigravity.setStatsPeriod)
            if let stats = antigravity.stats, stats.fileCount > 0 {
                StatTileGrid(facts: facts(stats))
                RankedList(title: "TOP MODELS", noun: "models", entries: models(stats))
            } else {
                DetailNote(text: "No local Antigravity activity in this period.")
            }
        }
        .onAppear { antigravity.refreshStats() }
    }

    private func facts(_ stats: AntigravitySessionStats) -> [StatFact] {
        let averages = StatisticsAverages(
            activeDays: stats.activeDayCount, messages: stats.messageCount, sessions: stats.sessionCount, tokens: stats.realTokens
        )
        return [
            StatFact(label: "Messages", parts: UsageFormat.count(stats.messageCount), tooltip: averages.messages),
            StatFact(label: "Sessions", parts: UsageFormat.count(stats.sessionCount), tooltip: averages.sessions),
            StatFact(
                label: "Tokens", parts: UsageFormat.tokens(stats.realTokens),
                tooltip: tokenBreakdown(stats, average: averages.tokens)
            )
        ]
    }

    private func tokenBreakdown(_ stats: AntigravitySessionStats, average: String?) -> String {
        let input = "Input \(formatTokenCount(stats.inputTokens)) · Cached \(formatTokenCount(stats.cachedInputTokens))"
        return TokenWording.withBreakdown(TokenWording.antigravity, "\(input)\nOutput \(formatTokenCount(stats.outputTokens))", average: average)
    }

    private func models(_ stats: AntigravitySessionStats) -> [RankedEntry] {
        stats.modelTokens
            .filter { $0.value > 0 }
            .sorted { $0.value != $1.value ? $0.value > $1.value : $0.key < $1.key }
            .map { model, tokens in
                RankedEntry(
                    id: model, name: model, tokens: tokens, tooltip: StatisticsText.projectTooltip(tokens: tokens, cost: nil), path: nil
                )
            }
    }
}
