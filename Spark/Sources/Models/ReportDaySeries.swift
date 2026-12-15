import Foundation

/// One calendar day of the usage report's Activity graph, split by provider.
struct ReportDay: Identifiable, Equatable, Sendable {
    let date: Date
    /// The day key as `TranscriptCache.dayKey` writes it.
    let key: String
    /// Fresh tokens per shown provider; a provider the scope leaves out has 0.
    let tokens: [UsageProvider: Int]
    let isToday: Bool
    let isFuture: Bool
    /// The day against the range's daily average (docs/design/rules.md, "Averages"). `nil` for an
    /// idle day, a day not yet over and a day close to the average.
    let note: String?

    var total: Int { tokens.values.reduce(0, +) }
    /// The first provider's tokens, the bottom of a stacked column.
    var leadTokens: Int { tokens[.lead] ?? 0 }
    var id: String { key }
}

/// The report's days for a scope: one entry per calendar day of the range, the Activity figures
/// and the daily average the days are compared with.
struct ReportDaySeries: Equatable, Sendable {
    let days: [ReportDay]
    /// Days up to today with use.
    let activeDays: Int
    /// The days of the range up to today, what `activeDays` is counted against.
    let daysUpToToday: Int
    let longestStreak: Int
    /// The day with the most fresh tokens, the latest on a tie. `nil` without any use.
    let busiest: ReportDay?
    /// The mean of the finished days with use. `nil` below `AverageComparison.minimumActiveDays`.
    let dailyAverage: Int?

    /// The providers the days carry, in the order the report lists them.
    var providers: [UsageProvider] {
        UsageProvider.allCases.filter { provider in days.first?.tokens[provider] != nil }
    }

    /// Each provider's `dayTokens` are fresh tokens per day key; the scope leaves out the providers
    /// it does not cover.
    static func make(
        data: [ProviderReportData], scope: ReportScope, start: Date, end: Date,
        now: Date = Date(), calendar: Calendar = .current, locale: Locale = .current
    ) -> ReportDaySeries {
        let today = calendar.startOfDay(for: now)
        func providerTokens(on key: String) -> [UsageProvider: Int] {
            Dictionary(uniqueKeysWithValues: data.map { provider in
                (provider.provider, scope.includes(provider.provider) ? provider.dayTokens[key] ?? 0 : 0)
            })
        }
        let tokens = calendar.dayStarts(from: calendar.startOfDay(for: start), through: calendar.startOfDay(for: end))
            .map { date in
                let key = TranscriptCache.dayKey(for: date, calendar: calendar)
                return DayTokens(date: date, key: key, tokens: providerTokens(on: key))
            }
        // Today is not over, so it neither shapes the average nor is compared with it.
        let average = AverageComparison.dailyAverage(activeDayTokens: tokens.filter { $0.date < today && $0.total > 0 }.map(\.total))
        let days = tokens.map { day in
            let isFinishedUse = day.date < today && day.total > 0
            return ReportDay(
                date: day.date, key: day.key, tokens: day.tokens,
                isToday: day.date == today, isFuture: day.date > today,
                note: isFinishedUse ? average.flatMap { AverageComparison.dayNote(tokens: day.total, average: $0, locale: locale) } : nil
            )
        }
        let figures = ActivityFigures(days: days)
        return ReportDaySeries(
            days: days, activeDays: figures.activeDays, daysUpToToday: figures.totalDays, longestStreak: figures.longestStreak,
            busiest: figures.busiest, dailyAverage: average
        )
    }

    /// The days the columns show: a week's seven days, the current one ending today, or every day
    /// of the month, so the days still to come keep their place.
    static func range(for report: PeriodReport, calendar: Calendar = .current) -> (start: Date, end: Date) {
        guard report.period == .month,
              let month = calendar.dateInterval(of: .month, for: report.rangeStart),
              let last = calendar.date(byAdding: .day, value: -1, to: month.end) else {
            return (report.calendarStart, report.calendarEnd)
        }
        return (month.start, calendar.startOfDay(for: last))
    }

    private struct DayTokens {
        let date: Date
        let key: String
        let tokens: [UsageProvider: Int]

        var total: Int { tokens.values.reduce(0, +) }
    }
}
