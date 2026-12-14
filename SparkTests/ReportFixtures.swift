import Foundation
@testable import Spark

/// Builds the per-provider report data the report code folds over from the pieces a test cares about.
enum ReportFixtures {
    static let calendar = TestCalendar.berlin()

    static func emptyReport() -> PeriodReport {
        PeriodReport.build(rollups: [:], now: TestCalendar.date("2026-08-21", calendar: calendar), calendar: calendar)
    }

    /// Claude's models, projects, sessions and days as given, and Codex from its scan.
    static func data(
        models: [ModelRow] = [], projects: [ProjectUsage] = [], sessions: [SessionUsage] = [], days: [String: Int] = [:],
        codex: CodexReportData? = nil
    ) -> [ProviderReportData] {
        let claude = ProviderReportData(
            provider: .claude, dayTokens: days, models: models, projects: projects.map(ReportProjectRow.init(claude:)),
            topSessions: sessions
        )
        return [claude, .codex(codex, report: emptyReport(), calendar: calendar)]
    }

    /// Claude's and Codex's fresh tokens per day.
    static func days(_ claude: [String: Int], codex: [String: Int]) -> [ProviderReportData] {
        data(days: claude, codex: CodexReportData(dayTokens: codex, modelTokens: [:]))
    }

    /// Both providers' data for a report, the way the report view builds it.
    static func periods(_ report: PeriodReport, codex: CodexReportData?, calendar: Calendar = calendar) -> [ProviderReportData] {
        [.claude(report, dayTokens: [:]), .codex(codex, report: report, calendar: calendar)]
    }
}
