import SwiftUI

/// The Antigravity provider: local transcripts only. It has no sign-in, no quota and no polling,
/// so it stays inert until `agy` has written a transcript with token counts. Spark never reads
/// the CLI's credentials and never contacts Google for it.
@MainActor
final class AntigravityState: ObservableObject {
    @Published private(set) var isAvailable = false
    @Published private(set) var stats: AntigravitySessionStats?
    /// The period `stats` was scanned for, which can lag behind `statsPeriod` while a scan runs.
    @Published private(set) var scannedPeriod: StatsPeriod?

    @AppStorage("antigravityEnabled") var isEnabled: Bool = true
    @AppStorage("antigravityStatsPeriod") private(set) var statsPeriod: StatsPeriod = .today

    /// Shown in tabs and the report only when this is true.
    var isActive: Bool { isEnabled && isAvailable }

    private let directory: URL
    private var statsTask: Task<Void, Never>?
    private var reportDataTask: Task<AntigravityReportData, Never>?

    /// The arguments only seed state for tests.
    init(directory: URL = AntigravityHome.directory(), isAvailable: Bool = false) {
        self.directory = directory
        self.isAvailable = isAvailable
    }

    func onLaunch() {
        Task { await refreshAvailability() }
    }

    /// Called when the Settings switch changes or the user asks to check again.
    func applySettingsChange() {
        Task { await refreshAvailability() }
    }

    func setStatsPeriod(_ period: StatsPeriod) {
        guard period != statsPeriod else { return }
        statsPeriod = period
        refreshStats()
    }

    func refreshStats() {
        guard isActive else { return }
        let period = statsPeriod
        let directory = directory
        statsTask?.cancel()
        statsTask = Task.detached {
            let stats = AntigravitySessionStats.parse(directory: directory, since: period.startDate)
            guard !Task.isCancelled else { return }
            await MainActor.run {
                guard period == self.statsPeriod else { return }
                self.stats = stats
                self.scannedPeriod = period
            }
        }
    }

    /// Per-day tokens from the start of the previous period, plus per model and session for the
    /// shown period. A newer request cancels the previous scan.
    func reportData(previousStart: Date, start: Date, until: Date?) async -> AntigravityReportData {
        let directory = directory
        reportDataTask?.cancel()
        let task = Task.detached {
            let days = AntigravitySessionStats.parse(directory: directory, since: previousStart, until: until).dayTokens
            let stats = AntigravitySessionStats.parse(directory: directory, since: start, until: until)
            return AntigravityReportData(dayTokens: days, shown: stats)
        }
        reportDataTask = task
        return await task.value
    }

    func refreshAvailability() async {
        let directory = directory
        let found = await Task.detached { AntigravitySessionStats.hasTokenData(in: directory) }.value
        isAvailable = found
        if isActive {
            refreshStats()
        } else {
            statsTask?.cancel()
            reportDataTask?.cancel()
            stats = nil
            scannedPeriod = nil
        }
    }
}
