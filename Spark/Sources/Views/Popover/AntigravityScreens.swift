import SwiftUI

/// The Antigravity overview: it has no plan limit, so it is a note and the way into the statistics.
struct AntigravityOverview: View {
    @ObservedObject var antigravity: AntigravityState
    let open: (PopoverScreen) -> Void

    var body: some View {
        DetailNote(text: "Tokens of local Antigravity CLI sessions. There is no plan limit to show.")
        OverviewRows(rows: rows, onOpen: open)
            .onAppear { antigravity.refreshStats() }
    }

    private var rows: [OverviewRow] {
        guard let stats = antigravity.stats, stats.fileCount > 0 else { return [] }
        return [OverviewRow(
            screen: .statistics, icon: .dots(.statistics), label: "Statistics",
            value: OverviewSummary.statisticsValue(tokens: stats.realTokens, messages: stats.messageCount)
        )]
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
