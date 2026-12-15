import SwiftUI

/// The Antigravity provider: local transcripts only. It has no sign-in, no quota and no polling,
/// so it stays inert until `agy` has written a transcript with token counts. The popover looks again for
/// them each time it opens, and re-reads the transcripts when a screen needs the numbers. Spark never reads
/// the CLI's credentials and never contacts Google for it.
@MainActor
final class AntigravityState: ObservableObject {
    @Published private(set) var isAvailable = false
    @Published private(set) var stats: AntigravitySessionStats?
    /// The period `stats` was scanned for, which can lag behind `statsPeriod` while a scan runs.
    @Published private(set) var scannedPeriod: StatsPeriod?
    /// When the last scan finished, the footer's "Updated".
    @Published private(set) var scannedAt: Date?
    /// Fresh tokens per day key for the last 31 days, the input of the Volume graph.
    @Published private(set) var volumeTokensByDay: [String: Int]?
    @Published private(set) var isLoadingVolumeHistory = false
    @Published private(set) var limits: AntigravityLimits?
    /// Why `limits` is empty, `nil` while it is simply not read yet.
    @Published private(set) var limitsFailure: AntigravityLimitsFailure?
    @Published private(set) var limitsUpdatedAt: Date?
    @Published private(set) var isLoadingLimits = false

    @AppStorage("antigravityEnabled") var isEnabled: Bool = true
    /// Whether Spark may start the CLI to read the plan limits. The statistics need no such thing.
    @AppStorage("antigravityLimitsEnabled") var readsLimits: Bool = true
    @AppStorage("antigravityStatsPeriod") private(set) var statsPeriod: StatsPeriod = .today

    /// Shown in tabs and the report only when this is true.
    var isActive: Bool { isEnabled && isAvailable }

    private let directory: URL
    private var statsTask: Task<Void, Never>?
    private var volumeTask: Task<Void, Never>?
    private var reportDataTask: Task<AntigravityReportData, Never>?
    private var lastVisitRefresh: Date?
    private(set) var limitsTask: Task<Void, Never>?
    private var lastLimitsRefresh: Date?
    private let fetchLimits: @Sendable () async -> Result<AntigravityLimits, AntigravityLimitsFailure>
    /// A start of the CLI takes about two seconds, and a quota moves slowly.
    private static let limitsInterval: TimeInterval = 60
    /// Opening a tab again within this window reuses what is shown, so switching tabs does no work.
    private static let visitInterval: TimeInterval = 30

    /// The arguments only seed state for tests.
    init(
        directory: URL = AntigravityHome.directory(), isAvailable: Bool = false,
        fetchLimits: @escaping @Sendable () async -> Result<AntigravityLimits, AntigravityLimitsFailure> = { await AntigravityUsageClient.fetch() }
    ) {
        self.directory = directory
        self.isAvailable = isAvailable
        self.fetchLimits = fetchLimits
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

    /// The tab's way to ask for fresh numbers: skipped while the last visit is recent.
    func refreshOnVisit() {
        refreshLimits()
        let now = Date()
        if let last = lastVisitRefresh, now.timeIntervalSince(last) < Self.visitInterval, stats != nil { return }
        lastVisitRefresh = now
        refreshStats()
        refreshVolumeHistory()
    }

    /// Runs `agy usage` unless the last run is recent. `force` is the footer's refresh button.
    func refreshLimits(force: Bool = false) {
        guard isActive, readsLimits else { return }
        let now = Date()
        if !force {
            if isLoadingLimits { return }
            if let last = lastLimitsRefresh, now.timeIntervalSince(last) < Self.limitsInterval { return }
        }
        lastLimitsRefresh = now
        isLoadingLimits = true
        limitsTask?.cancel()
        let fetch = fetchLimits
        limitsTask = Task {
            let result = await fetch()
            guard !Task.isCancelled, self.readsLimits else { return }
            switch result {
            case .success(let value):
                self.limits = value
                self.limitsFailure = nil
            case .failure(let failure):
                self.limits = nil
                self.limitsFailure = failure
            }
            self.limitsUpdatedAt = Date()
            self.isLoadingLimits = false
        }
    }

    /// Called when the Settings switch for the limits changes.
    func applyLimitsSetting() {
        limitsTask?.cancel()
        isLoadingLimits = false
        lastLimitsRefresh = nil
        if readsLimits {
            refreshLimits(force: true)
        } else {
            limits = nil
            limitsFailure = nil
            limitsUpdatedAt = nil
        }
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
                if self.stats != stats { self.stats = stats }
                if self.scannedPeriod != period { self.scannedPeriod = period }
                self.scannedAt = Date()
            }
        }
    }

    func refreshVolumeHistory() {
        guard isActive else { return }
        let directory = directory
        let now = Date()
        let cutoff = Calendar.current.date(byAdding: .day, value: -31, to: now) ?? now.addingTimeInterval(-31 * 86_400)
        if volumeTokensByDay == nil { isLoadingVolumeHistory = true }
        volumeTask?.cancel()
        volumeTask = Task.detached {
            let days = AntigravitySessionStats.parse(directory: directory, since: cutoff).dayTokens
            guard !Task.isCancelled else { return }
            await MainActor.run {
                guard self.isActive else { return }
                if self.volumeTokensByDay != days { self.volumeTokensByDay = days }
                if self.isLoadingVolumeHistory { self.isLoadingVolumeHistory = false }
            }
        }
    }

    /// Per-day tokens from the start of the previous period, plus per model and session for the
    /// shown period. A newer request cancels the previous scan and the cancelled call returns `nil`.
    func reportData(previousStart: Date, start: Date, until: Date?) async -> AntigravityReportData? {
        let directory = directory
        reportDataTask?.cancel()
        let task = Task.detached {
            let days = AntigravitySessionStats.parse(directory: directory, since: previousStart, until: until).dayTokens
            let stats = AntigravitySessionStats.parse(directory: directory, since: start, until: until)
            return AntigravityReportData(dayTokens: days, shown: stats)
        }
        reportDataTask = task
        let data = await task.value
        // A cancelled scan stops early and returns part of the days, which must not be shown as the period's.
        return task.isCancelled ? nil : data
    }

    /// The first day with a token step, so the report can go back for an Antigravity-only user.
    func earliestActivityDay() async -> String? {
        let directory = directory
        return await Task.detached {
            AntigravitySessionStats.parse(directory: directory, since: nil).dayTokens.filter { $0.value > 0 }.keys.min()
        }.value
    }

    /// `agy` can write its first transcript while Spark runs, so a popover that finds Antigravity missing looks again.
    func recheckAvailabilityIfMissing() {
        guard isEnabled, !isAvailable else { return }
        Task { await refreshAvailability() }
    }

    func refreshAvailability() async {
        let directory = directory
        let found = await Task.detached { AntigravitySessionStats.hasTokenData(in: directory) }.value
        isAvailable = found
        if isActive {
            refreshStats()
        } else {
            statsTask?.cancel()
            volumeTask?.cancel()
            reportDataTask?.cancel()
            limitsTask?.cancel()
            limits = nil
            limitsFailure = nil
            limitsUpdatedAt = nil
            isLoadingLimits = false
            stats = nil
            scannedPeriod = nil
            scannedAt = nil
            volumeTokensByDay = nil
            isLoadingVolumeHistory = false
        }
    }
}
