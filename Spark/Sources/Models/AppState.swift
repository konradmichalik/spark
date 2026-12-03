import AppKit
import Combine
import os
import SwiftUI
import UserNotifications

// swiftlint:disable file_length

@MainActor
// swiftlint:disable:next type_body_length
final class AppState: ObservableObject {

    // MARK: - Published State

    @Published var usageData: UsageData = .empty
    @Published var history: [UsageSnapshot] = []
    @Published var rollups: [String: DailyRollup] = [:]
    @Published var isLoading = false
    /// Every new error clears `isRateLimited`; the rate-limit path sets it again after the message.
    @Published var lastError: String? { didSet { isRateLimited = false } }
    /// The last error is the API rate limit, which the backoff handles: the data is not stale yet.
    @Published private(set) var isRateLimited = false
    @Published var isAuthenticated = false
    @Published var needsReconnect = false
    @Published var authMethod: AuthMethod = .none
    @Published var accountTier: AccountTier = .free
    var monthlyPlanPrice: Double? { PlanPrice.monthly(setting: planPrice, tier: accountTier) }
    @Published var currentRefreshInterval: TimeInterval = 300
    @Published var latestCLIVersion: String?
    @Published var localCLIVersion: String?
    @Published var claudeCodeInstallMethod: ClaudeCodeInstallMethod = .other

    // Status
    @Published var status: ClaudeServiceStatus = .unknown
    @Published var statusDescription: String = "Checking..."
    @Published var claudeCodeStatus: ClaudeServiceStatus = .unknown
    @Published var apiStatus: ClaudeServiceStatus = .unknown
    @Published var components: [(name: String, status: ClaudeServiceStatus)] = []

    // MARK: - Settings (persisted)

    @AppStorage("iconStyle") var iconStyle: String = MenuBarIconStyle.ring.rawValue
    @AppStorage("menuBarValue") var menuBarValue: String = "max"
    @AppStorage("showSonnetUsage") var showSonnetUsage: Bool = true
    @AppStorage("showOpusUsage") var showOpusUsage: Bool = true
    @AppStorage("showFableUsage") var showFableUsage: Bool = true
    @AppStorage("showGraph") var showGraph: Bool = true
    @AppStorage("showProjection") var showProjection: Bool = true
    /// Off by default: turning it on makes the report download the public price list.
    @AppStorage("showApiCost") var showApiCost: Bool = false
    /// The monthly plan price entered in Settings, 0 while the plan's list price applies.
    @AppStorage("planPrice") var planPrice: Double = 0
    @AppStorage("refreshMode") var refreshMode: String = "smart"
    @AppStorage("refreshInterval") var refreshInterval: Double = 300
    @AppStorage("notificationsEnabled") var notificationsEnabled: Bool = true
    @AppStorage("warningThreshold") var warningThreshold: Double = 75
    @AppStorage("criticalThreshold") var criticalThreshold: Double = 90
    @AppStorage("notifyOnReset") var notifyOnReset: Bool = true
    @AppStorage("notifyOnStatusChange") var notifyOnStatusChange: Bool = true
    @AppStorage("notifyOnNewVersion") var notifyOnNewVersion: Bool = true
    @AppStorage("notifyOnCLIUpdate") var notifyOnCLIUpdate: Bool = true
    @AppStorage("updateCheckInterval") var updateCheckInterval: Double = 21600
    @AppStorage("showStats") var showStats: Bool = true
    @AppStorage("showProjectBreakdown") var showProjectBreakdown: Bool = true
    @AppStorage("showActiveSessions") var showActiveSessions: Bool = true
    @AppStorage("usageDisplayStyle") var usageDisplayStyle: String = "bars"
    @AppStorage("exportDataEnabled") var exportDataEnabled: Bool = false

    // Navigation
    @Published var selectedSettingsTab: SettingsTab = .general

    // MARK: - Stats

    @Published var liveStats: LiveStats?
    /// The API cost estimate for `liveStats`. `nil` while the setting is off or no prices loaded.
    @Published private(set) var liveCost: CostSummary?
    @AppStorage("statsPeriod") private(set) var statsPeriod: StatsPeriod = .today
    @Published var isLoadingStats: Bool = false
    /// True while the first scan after an install or cache schema change reads every transcript.
    @Published private(set) var isBuildingTranscriptCache = false
    @Published private(set) var activeSessions: [ActiveSession] = []
    @Published private(set) var burnRate: BurnRate?
    @Published private(set) var burnRateBaseline = BurnRateBaseline.fallback
    @Published private(set) var weeklyReport: PeriodReport?
    @Published private(set) var isLoadingWeeklyReport: Bool = false
    @Published private(set) var reportPeriod: ReportPeriod = .week
    /// 0 = the current period; 1 = one period back, etc. `WeeklyReportView` resets this to 0 on
    /// every appearance (via `loadWeeklyReport(offset: 0)`), so reopening the window never
    /// strands the user on a past period they navigated to earlier.
    @Published private(set) var reportOffset = 0
    /// First day with local Codex activity (a day key), so the report can go back for a Codex-only
    /// user. Set by the report window, nil while Codex is off or has no files.
    @Published var codexEarliestDay: String?

    // MARK: - OAuth Token (Keychain)

    private static let log = Logger(subsystem: "com.konradmichalik.spark", category: "auth")
    private var oauthToken: String?

    // MARK: - Private State

    private var usageTimerCancellable: AnyCancellable?
    private var statusTimerCancellable: AnyCancellable?
    private var updateCheckCancellable: AnyCancellable?
    private var reconnectReminderCancellable: AnyCancellable?
    private var lastFetchTime: Date = .distantPast
    private var previousUtilization: Double = 0
    private var idleTicks: Int = 0
    private var consecutiveRateLimits: Int = 0
    private let maxHistoryEntries = 8640 // ~30 days at 5-min intervals

    private var fileWatcher: TranscriptFileWatcher?
    private var sleepObserver: NSObjectProtocol?
    private var wakeObserver: NSObjectProtocol?
    private var lastLiveStatsRefresh: Date = .distantPast
    private var pendingLiveStatsRefreshTimer: Timer?
    private static let liveStatsMinInterval: TimeInterval = 12
    private var activeSessionsTicker: Timer?
    private static let activeSessionsTickInterval: TimeInterval = 30

    // Notification tracking
    private var levelTracker = UsageLevelTracker()
    private var lastStatusNotification: ClaudeServiceStatus = .operational
    private var hasSentSessionResetNotification = true
    private var hasSentWeeklyResetNotification = true
    @AppStorage("lastNotifiedCLIVersion") private var lastNotifiedCLIVersion: String = ""
    @AppStorage("claudeCodeInstallMethod") private var storedInstallMethodRaw: String = ClaudeCodeInstallMethod.other.rawValue

    // MARK: - Lifecycle

    func onLaunch() {
        claudeCodeInstallMethod = ClaudeCodeInstallMethod(rawValue: storedInstallMethodRaw) ?? .other
        loadHistory()
        loadStats()
        tryAutoLogin()
        startStatusPolling()
        startUpdateCheckPolling()
        startFileWatching()
        startSleepWakeObservers()
        if notificationsEnabled {
            requestNotificationPermission()
        }
    }

    // MARK: - Authentication

    func setAuthenticated(token: String) {
        oauthToken = token
        authMethod = .claudeCode
        isAuthenticated = true
        KeychainService.saveOAuthToken(token)
        Task { await fetchUsage() }
    }

    func logout() {
        oauthToken = nil
        isAuthenticated = false
        needsReconnect = false
        authMethod = .none
        accountTier = .free
        usageData = .empty
        KeychainService.clearForLogout()
        stopUsagePolling()
        stopReconnectReminder()
    }

    /// Store a long-lived token (from `claude setup-token`) and switch auth mode.
    /// Bypasses the Claude Code keychain entirely — no macOS password prompts.
    func setLongLivedToken(_ token: String) -> Bool {
        guard let cleaned = KeychainService.cleanedLongLivedToken(token) else {
            Self.log.error("setLongLivedToken: rejected (invalid format)")
            return false
        }
        Self.log.notice("setLongLivedToken: storing long-lived token")
        KeychainService.saveLongLivedToken(cleaned)
        oauthToken = cleaned
        authMethod = .longLivedToken
        isAuthenticated = true
        needsReconnect = false
        stopReconnectReminder()
        Task { await fetchUsage() }
        return true
    }

    /// Remove the long-lived token and fall back to Claude Code keychain on next launch.
    func clearLongLivedToken() {
        Self.log.notice("clearLongLivedToken: removing long-lived token")
        KeychainService.deleteLongLivedToken()
        if authMethod == .longLivedToken {
            logout()
        }
    }

    func loadCredentials() -> Bool {
        Self.log.notice("loadCredentials: reading Claude Code keychain (prompted)")
        guard let credentials = KeychainService.readClaudeCodeCredentials() else {
            Self.log.error("loadCredentials: no credentials found")
            return false
        }
        accountTier = credentials.accountTier
        KeychainService.cacheCredentials(credentials)
        needsReconnect = false
        stopReconnectReminder()
        setAuthenticated(token: credentials.accessToken)
        Self.log.notice("loadCredentials: authenticated (tier: \(credentials.accountTier.displayName, privacy: .public))")
        return true
    }

    /// Re-read Claude Code credentials (prompted). Call from UI when user taps "Reconnect".
    func reconnect() {
        Self.log.notice("reconnect: user-initiated reconnect")
        _ = loadCredentials()
    }

    private func tryAutoLogin() {
        Self.log.notice("tryAutoLogin: starting")

        // Migrate legacy per-field keychain entries into the single consolidated entry
        // and rebind its ACL to the current build — caps password prompts at one and
        // keeps later launches silent. Must run before any other keychain read below.
        KeychainService.migrateAndRebindStore()

        // Long-lived token wins — bypasses Claude Code keychain entirely
        if let longLived = KeychainService.readLongLivedToken(), !longLived.isEmpty {
            Self.log.notice("tryAutoLogin: long-lived token found, using it")
            oauthToken = longLived
            authMethod = .longLivedToken
            isAuthenticated = true
            if let tierName = KeychainService.readCachedTierName() {
                accountTier = AccountTier(displayName: tierName)
            }
            Task { await fetchUsage() }
            return
        }

        // Try saved token first (our own Keychain entry — no password prompt)
        if let token = KeychainService.readCachedOAuthToken(), !token.isEmpty {
            Self.log.info("tryAutoLogin: cached token found")
            oauthToken = token
            authMethod = .claudeCode
            isAuthenticated = true

            // Restore cached tier from Spark's own Keychain (no prompt)
            if let tierName = KeychainService.readCachedTierName() {
                accountTier = AccountTier(displayName: tierName)
                Self.log.info("tryAutoLogin: cached tier restored (\(tierName, privacy: .public))")
            } else if let credentials = KeychainService.readClaudeCodeCredentials() {
                // No cached tier yet — read from Claude Code Keychain (may prompt once)
                accountTier = credentials.accountTier
                KeychainService.cacheCredentials(credentials)
                Self.log.info("tryAutoLogin: tier fetched from Claude Code keychain")
            } else {
                Self.log.info("tryAutoLogin: no tier available, using cached token only")
            }

            Task { await fetchUsage() }
            return
        }

        Self.log.info("tryAutoLogin: no cached token, falling back to Claude Code keychain")
        // No saved token — try Claude Code Keychain (single read, may prompt once)
        _ = loadCredentials()
    }

    // MARK: - Usage Polling

    func fetchUsage() async {
        guard let token = oauthToken else { return }

        // Debounce: minimum 60 seconds between requests
        let elapsed = Date().timeIntervalSince(lastFetchTime)
        if elapsed < 60 { return }
        lastFetchTime = Date()

        isLoading = true
        lastError = nil

        do {
            let response = try await Task.detached {
                try await UsageClient.fetchUsage(token: token)
            }.value

            usageData = UsageData(
                session: response.fiveHour,
                weekly: response.sevenDay,
                weeklySonnet: response.sevenDaySonnet,
                weeklyOpus: response.sevenDayOpus,
                weeklyFable: response.sevenDayFable,
                extraUsage: response.extraUsage,
                lastUpdated: Date()
            )
            consecutiveRateLimits = 0
            addHistorySnapshot()
            refreshLiveStats()
            scheduleNextRefresh()
        } catch let error as UsageClient.ClientError {
            switch error {
            case .rateLimited:
                await handleRateLimited()
            case .unauthorized:
                await handleUnauthorized()
            default:
                lastError = error.localizedDescription
            }
        } catch {
            lastError = error.localizedDescription
        }

        isLoading = false
    }

    private func refreshTokenAndFetch() async throws {
        Self.log.notice("refreshTokenAndFetch: attempting silent token refresh")

        // Strategy 1: Use cached refresh token (no Keychain prompt — Spark owns this entry)
        if let cached = KeychainService.readCachedRefreshToken() {
            do {
                let new = try await Task.detached {
                    try await UsageClient.refreshAccessToken(refreshToken: cached.token)
                }.value
                Self.log.notice("refreshTokenAndFetch: OAuth refresh succeeded")
                oauthToken = new.accessToken
                KeychainService.saveRefreshedTokens(new)
                try await fetchUsageAndApply(token: new.accessToken)
                return
            } catch {
                Self.log.error("refreshTokenAndFetch: OAuth refresh failed — \(error.localizedDescription, privacy: .public)")
                // fall through to Strategy 2
            }
        } else {
            Self.log.info("refreshTokenAndFetch: no cached refresh token, falling back to silent Keychain read")
        }

        // Strategy 2: Silent re-read from Claude Code Keychain (may fail if ACL was reset)
        guard let credentials = await Task.detached(operation: {
            KeychainService.readClaudeCodeCredentials(silent: true)
        }).value else {
            Self.log.error("refreshTokenAndFetch: silent read failed — no credentials")
            throw UsageClient.ClientError.unauthorized
        }
        let tokenChanged = credentials.accessToken != oauthToken
        Self.log.notice("refreshTokenAndFetch: token \(tokenChanged ? "changed" : "unchanged", privacy: .public)")
        oauthToken = credentials.accessToken
        accountTier = credentials.accountTier
        KeychainService.cacheCredentials(credentials)
        try await fetchUsageAndApply(token: credentials.accessToken)
    }

    private func fetchUsageAndApply(token: String) async throws {
        let response = try await Task.detached {
            try await UsageClient.fetchUsage(token: token)
        }.value
        usageData = UsageData(
            session: response.fiveHour,
            weekly: response.sevenDay,
            weeklySonnet: response.sevenDaySonnet,
            weeklyOpus: response.sevenDayOpus,
            weeklyFable: response.sevenDayFable,
            extraUsage: response.extraUsage,
            lastUpdated: Date()
        )
        consecutiveRateLimits = 0
        Self.log.notice("refreshTokenAndFetch: fetch succeeded after refresh")
        scheduleNextRefresh()
        await writeExternalExportIfEnabled()
    }

    private func handleRateLimited() async {
        consecutiveRateLimits += 1
        Self.log.notice("handleRateLimited: attempt \(self.consecutiveRateLimits, privacy: .public)")

        // Try refreshing the token — a new token resets the per-token rate limit.
        do {
            try await refreshTokenAndFetch()
            return
        } catch {
            Self.log.error("handleRateLimited: refresh failed — \(error.localizedDescription, privacy: .public)")
        }

        // Exponential backoff: 10min → 20min → 40min → 60min (cap)
        let backoff = min(600 * pow(2.0, Double(consecutiveRateLimits - 1)), 3600)
        let backoffMinutes = Int(backoff / 60)
        Self.log.notice("handleRateLimited: backing off \(backoffMinutes, privacy: .public) min")
        lastError = "Rate limited. Retrying in \(backoffMinutes) min."
        isRateLimited = true
        startUsagePolling(interval: backoff)
    }

    private func handleUnauthorized() async {
        Self.log.notice("handleUnauthorized: 401 received, attempting silent refresh")
        do {
            try await refreshTokenAndFetch()
            Self.log.notice("handleUnauthorized: refresh succeeded")
        } catch {
            // Silent read failed (ACL wiped by Claude Code token rotation).
            // Show reconnect prompt instead of a vague error.
            Self.log.error("handleUnauthorized: refresh failed — triggering needsReconnect")
            needsReconnect = true
            lastError = nil
            stopUsagePolling()
            if notificationsEnabled {
                sendReconnectNotification(id: "reconnect")
            }
            startReconnectReminder()
        }
    }

    private func scheduleNextRefresh() {
        if refreshMode == "smart" {
            let newUtilization = usageData.maxUtilization
            let changed = abs(newUtilization - previousUtilization) >= 1.0
            previousUtilization = newUtilization

            if changed {
                idleTicks = 0
                currentRefreshInterval = 300
            } else {
                idleTicks += 1
                switch idleTicks {
                case 0...2: currentRefreshInterval = 300
                case 3...5: currentRefreshInterval = 600
                case 6...10: currentRefreshInterval = 900
                default: currentRefreshInterval = 1800
                }
            }
            startUsagePolling(interval: currentRefreshInterval)
        } else {
            currentRefreshInterval = refreshInterval
            startUsagePolling(interval: refreshInterval)
        }
    }

    // MARK: - File Watching

    /// Watches every resolved Claude config root's `projects` directory (not just `~/.claude`, so
    /// a `CLAUDE_CONFIG_DIR` override or `~/.config/claude` also gets live updates) so Smart
    /// Refresh and the active-sessions list react to actual activity instead of only inferring it
    /// from whether the last poll's utilization changed. Missing or unreadable roots (e.g. no
    /// `.claude` directory yet, or a network volume that's unmounted) simply mean that root isn't
    /// watched — never a crash — and the app falls back to plain polling for it.
    private func startFileWatching() {
        let projectsDirs = ClaudeConfigDirectory.resolveCurrent().roots
            .map { $0.appendingPathComponent("projects") }
            .filter { FileManager.default.fileExists(atPath: $0.path) }
        guard !projectsDirs.isEmpty else { return }

        fileWatcher = TranscriptFileWatcher(paths: projectsDirs.map(\.path)) { [weak self] in
            Task { @MainActor in
                self?.handleTranscriptFileChange()
            }
        }
    }

    private func stopFileWatching() {
        fileWatcher?.stop()
        fileWatcher = nil
    }

    /// A transcript write means the user is active right now. Throttles the local stats refresh
    /// (see `throttledRefreshLiveStats`) and, if Smart Refresh had backed off to an idle tier,
    /// snaps the API poll back to the active interval instead of waiting for the next scheduled
    /// poll to notice a changed percentage. The existing 60-second debounce in `fetchUsage()`
    /// already bounds how often filesystem activity can translate into API calls, so a burst of
    /// writes can't turn into request spam.
    private func handleTranscriptFileChange() {
        throttledRefreshLiveStats()

        guard refreshMode == "smart", currentRefreshInterval > 300 else { return }
        idleTicks = 0
        currentRefreshInterval = 300
        startUsagePolling(interval: 300)
    }

    /// FSEvents streams don't survive a suspend/resume cycle cleanly, so the watcher is torn
    /// down before sleep and a fresh one re-armed on wake — this also naturally re-resolves which
    /// roots currently exist, picking up a root that appeared or dropping one that vanished while
    /// asleep (e.g. a network volume).
    private func startSleepWakeObservers() {
        let center = NSWorkspace.shared.notificationCenter
        sleepObserver = center.addObserver(forName: NSWorkspace.willSleepNotification, object: nil, queue: .main) { [weak self] _ in
            Task { @MainActor in
                self?.stopFileWatching()
            }
        }
        wakeObserver = center.addObserver(forName: NSWorkspace.didWakeNotification, object: nil, queue: .main) { [weak self] _ in
            Task { @MainActor in
                self?.startFileWatching()
            }
        }
    }

    func startUsagePolling(interval: TimeInterval = 300) {
        stopUsagePolling()
        usageTimerCancellable = Timer.publish(every: interval, on: .main, in: .common)
            .autoconnect()
            .sink { [weak self] _ in
                guard let self else { return }
                Task { await self.fetchUsage() }
            }
    }

    func stopUsagePolling() {
        usageTimerCancellable?.cancel()
        usageTimerCancellable = nil
    }

    // MARK: - Status Polling

    func fetchStatus() async {
        do {
            let response = try await Task.detached {
                try await UsageClient.fetchStatus()
            }.value

            status = ClaudeServiceStatus.parse(response.status.indicator)
            statusDescription = response.status.description

            if let comps = response.components {
                components = comps.map { (name: $0.name, status: ClaudeServiceStatus.parse($0.status)) }
                let knownAPINames = ["api", "anthropic api"]
                let knownCodeNames = ["claude.ai", "claude code", "claude for work"]
                for (name, compStatus) in components {
                    let nameLower = name.lowercased()
                    if knownAPINames.contains(where: { nameLower.contains($0) }) {
                        apiStatus = compStatus
                    }
                    if knownCodeNames.contains(where: { nameLower.contains($0) }) {
                        claudeCodeStatus = compStatus
                    }
                }
            }

            if claudeCodeStatus == .unknown { claudeCodeStatus = status }
            if apiStatus == .unknown { apiStatus = status }
        } catch {
            let unavailable = ServiceStatusSnapshot.unavailable
            status = unavailable.overall
            claudeCodeStatus = unavailable.claudeCode
            apiStatus = unavailable.api
            statusDescription = unavailable.description
        }
    }

    private func startStatusPolling() {
        Task { await fetchStatus() }
        statusTimerCancellable = Timer.publish(every: 300, on: .main, in: .common)
            .autoconnect()
            .sink { [weak self] _ in
                guard let self else { return }
                Task { await self.fetchStatus() }
            }
    }

    // MARK: - Update Check

    private func startUpdateCheckPolling() {
        Task {
            await checkForNewVersion()
            await checkForCLIUpdate()
        }
        updateCheckCancellable = Timer.publish(every: updateCheckInterval, on: .main, in: .common)
            .autoconnect()
            .sink { [weak self] _ in
                guard let self else { return }
                Task {
                    await self.checkForNewVersion()
                    await self.checkForCLIUpdate()
                }
            }
    }

    func restartUpdateCheckPolling() {
        updateCheckCancellable?.cancel()
        startUpdateCheckPolling()
    }

    private func checkForNewVersion() async {
        guard notificationsEnabled, notifyOnNewVersion else { return }

        guard let url = URL(
            string: "https://api.github.com/repos/konradmichalik/spark/releases/latest"
        ) else { return }

        do {
            let (data, _) = try await Task.detached {
                try await URLSession.shared.data(from: url)
            }.value
            let release = try JSONDecoder().decode(GitHubRelease.self, from: data)
            let latest = release.tagName.trimmingCharacters(in: CharacterSet(charactersIn: "v"))
            let current = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "0.0.0"

            if CLIVersionClient.isNewer(latest, than: current) {
                NotificationPoster.post(NoticeWording.appUpdate(version: latest), id: "update-\(latest)")
            }
        } catch {
            // Silently ignore update check failures
        }
    }

    private func checkForCLIUpdate() async {
        do {
            let method = await CLIVersionClient.detectInstallMethod()
            claudeCodeInstallMethod = method
            storedInstallMethodRaw = method.rawValue

            async let remoteResult = Task.detached {
                try await CLIVersionClient.fetchLatestVersion(for: method)
            }.value
            async let localResult = CLIVersionClient.readLocalVersion()

            let local = await localResult
            localCLIVersion = local

            let remote = try await remoteResult
            latestCLIVersion = remote

            guard notificationsEnabled, notifyOnCLIUpdate else { return }
            guard let local, CLIVersionClient.isNewer(remote, than: local) else { return }
            guard lastNotifiedCLIVersion != remote else { return }

            lastNotifiedCLIVersion = remote
            NotificationPoster.post(
                NoticeWording.cliUpdate(latest: remote, installed: local, command: method.updateCommand), id: "cli-update-\(remote)"
            )
        } catch {
            // Silently ignore — non-critical check
        }
    }

    // MARK: - Notifications

    func requestNotificationPermission() {
        Task {
            try? await UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound, .badge])
        }
    }

    func checkAndNotify() {
        guard notificationsEnabled else { return }

        checkUsageNotifications()
        checkStatusNotification()
        checkResetNotification()
    }

    private func checkUsageNotifications() {
        let crossings = levelTracker.update(
            [("Session", usageData.sessionUtilization), ("Week", usageData.weeklyUtilization)],
            warning: warningThreshold, critical: criticalThreshold
        )
        for crossing in crossings {
            let bucket = crossing.key == "Session" ? usageData.session : usageData.weekly
            let notice = NoticeWording.usage(
                provider: .claude, window: crossing.key, value: crossing.utilization,
                tone: UsageTone(value: crossing.utilization, warning: warningThreshold, critical: criticalThreshold),
                resetsAt: bucket?.resetsAtDate, limitIn: crossing.key == "Session" ? sessionLimitIn(bucket) : nil
            )
            NotificationPoster.post(notice, id: "usage-\(crossing.key)-\(crossing.level.rawValue)")
        }
    }

    /// Seconds until the session reaches its limit at the current pace, when that comes before
    /// the reset. Only with the forecast switched on, like the popover.
    private func sessionLimitIn(_ session: UsageBucket?) -> TimeInterval? {
        guard showProjection, let session else { return nil }
        let projection = SessionProjection.calculate(history: history, currentUtilization: session.utilization, resetsAt: session.resetsAtDate)
        if case .limitReached(let seconds) = projection { return seconds }
        return nil
    }

    private func checkStatusNotification() {
        if ClaudeServiceStatus.shouldNotify(enabled: notifyOnStatusChange, current: status, last: lastStatusNotification) {
            NotificationPoster.post(NoticeWording.status(status.displayName), id: "status-\(status.rawValue)")
        }
        lastStatusNotification = status
    }

    private func checkResetNotification() {
        guard notifyOnReset else { return }

        // Reset the "sent" flags once utilization climbs back above 10%
        if usageData.sessionUtilization >= 10 { hasSentSessionResetNotification = false }
        if usageData.weeklyUtilization >= 10 { hasSentWeeklyResetNotification = false }

        // A plan without a session limit has no session to reset.
        if let session = usageData.session, session.utilization < 5, !hasSentSessionResetNotification {
            let notice = NoticeWording.reset(provider: .claude, window: "Session", nextReset: session.resetsAtDate)
            NotificationPoster.post(notice, id: "reset-session")
            hasSentSessionResetNotification = true
        }

        if let weekly = usageData.weekly, weekly.utilization < 5, !hasSentWeeklyResetNotification {
            let notice = NoticeWording.reset(provider: .claude, window: "Week", nextReset: weekly.resetsAtDate)
            NotificationPoster.post(notice, id: "reset-weekly")
            hasSentWeeklyResetNotification = true
        }
    }

    // MARK: - Reconnect Reminder

    /// Start an hourly reminder timer that re-sends the reconnect notification
    /// while `needsReconnect` remains true. Idempotent — no-ops if already running.
    private func startReconnectReminder() {
        guard reconnectReminderCancellable == nil else { return }
        Self.log.notice("startReconnectReminder: starting hourly reminder")
        reconnectReminderCancellable = Timer.publish(every: 3600, on: .main, in: .common)
            .autoconnect()
            .sink { [weak self] _ in
                guard let self else { return }
                guard self.needsReconnect, self.notificationsEnabled else { return }
                let id = "reconnect-reminder-\(UInt64(Date().timeIntervalSince1970))"
                self.sendReconnectNotification(id: id)
            }
    }

    /// Stop the reconnect reminder timer (called when the user successfully reconnects or logs out).
    private func stopReconnectReminder() {
        guard reconnectReminderCancellable != nil else { return }
        Self.log.notice("stopReconnectReminder: stopping reminder")
        reconnectReminderCancellable?.cancel()
        reconnectReminderCancellable = nil
    }

    private func sendReconnectNotification(id: String) {
        NotificationPoster.post(NoticeWording.disconnected(), id: id)
    }

    // MARK: - History

    /// Extra usage spent in `window`. Only dollars count, like the plan value, so another currency
    /// reads as 0. Nil when it is in dollars but the history does not cover the window.
    func extraUsageSpend(in window: DateInterval) -> Double? {
        guard usageData.extraUsage?.currency == "USD" else { return 0 }
        return ExtraUsageSpend.spent(in: history, from: window.start, to: window.end)
    }

    private func addHistorySnapshot() {
        let snapshot = UsageSnapshot(
            sessionUtilization: usageData.sessionUtilization,
            weeklyUtilization: usageData.weeklyUtilization,
            sessionMissing: usageData.session == nil,
            weeklyMissing: usageData.weekly == nil,
            sonnetUtilization: usageData.weeklySonnet?.utilization,
            opusUtilization: usageData.weeklyOpus?.utilization,
            fableUtilization: usageData.weeklyFable?.utilization,
            extraUsageSpend: usageData.extraUsage?.spendAmount
        )
        history.append(snapshot)
        if history.count > maxHistoryEntries {
            history.removeFirst(history.count - maxHistoryEntries)
        }
        saveHistory()
    }

    private var historyFileURL: URL {
        AppSupportDirectory.spark.appendingPathComponent("history.json")
    }

    private func saveHistory() {
        let file = HistoryFile(schemaVersion: HistoryFile.currentSchemaVersion, snapshots: history, rollups: rollups)
        HistoryPersistence.save(file, to: historyFileURL)
    }

    private func loadHistory() {
        let file = HistoryPersistence.load(from: historyFileURL)
        history = file.snapshots
        rollups = file.rollups
    }

    /// Folds newly-closed days from the transcript cache into the permanent rollup store.
    private func updateRollups() async {
        let closedDays = await LiveTranscriptCache.shared.closedDayRollups()
        let updated = DailyRollup.merging(closedDays, into: rollups)

        if updated.count != rollups.count {
            rollups = updated
            saveHistory()
        }
        await LiveTranscriptCache.shared.pruneDeletedFiles(coveredBy: Set(updated.keys))
    }

    /// Rollups as pretty-printed JSON, for the Settings export action.
    func exportRollupsJSON() -> Data? {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        return try? encoder.encode(rollups)
    }

    /// Clears all permanent rollups. Does not affect the snapshot ring buffer.
    func clearRollups() {
        rollups = [:]
        saveHistory()
    }

    // MARK: - External Export

    private var externalExportURL: URL {
        AppSupportDirectory.spark.appendingPathComponent("data.json")
    }

    /// Called when the "Export data for external apps" toggle changes: writes immediately using
    /// the current state on enable, so a consumer doesn't have to wait for the next refresh cycle,
    /// or removes the file on disable so no stale data lingers once the feature is off.
    func handleExportDataToggleChanged() {
        if exportDataEnabled {
            Task { await writeExternalExportIfEnabled() }
        } else {
            ExternalExportPersistence.delete(at: externalExportURL)
        }
    }

    /// Mirrors `usageData`/`activeSessions`/`history` into `data.json` for external consumers
    /// (e.g. a Stream Deck plugin) — see `handleExportDataToggleChanged` for the on/off
    /// transition. Called only once liveStats/activeSessions for the current refresh have
    /// landed (from `refreshLiveStats()`), or directly after a usage fetch that bypassed it (the
    /// token-refresh recovery path in `fetchUsageAndApply`), so this never writes a poll's data
    /// alongside the previous poll's live stats. The `today` view always re-parses `.today`
    /// itself rather than reusing `liveStats`, which tracks whatever period the Stats card is
    /// currently showing (7d/30d/All) — the export's "today" must not silently become a
    /// different period just because the user switched tabs. View-building itself is
    /// `ExternalExportBuilder`, a pure function kept separate from `AppState` for testability.
    private func writeExternalExportIfEnabled() async {
        guard exportDataEnabled else { return }
        let todayStats = await LiveStatsParser.parseStats(period: .today)
        let input = ExternalExportInput(
            usageData: usageData,
            liveStats: todayStats,
            activeSessions: activeSessions,
            sessionTrend: history.suffix(24).map(\.sessionUtilization),
            warningThreshold: warningThreshold,
            criticalThreshold: criticalThreshold
        )
        // `currentRefreshInterval`, not `refreshInterval`: in Smart mode the next poll can be up
        // to 1800s away, and a fixed 60s headroom on the base 300s interval would let a consumer
        // treat still-fresh data as stale well before the next write actually lands.
        let file = ExternalExportBuilder.file(input, ttlSeconds: Int(currentRefreshInterval) + 60)
        ExternalExportPersistence.write(file, to: externalExportURL)
    }

    // MARK: - Stats

    func loadStats() {
        refreshLiveStats()
    }

    func setStatsPeriod(_ period: StatsPeriod) {
        guard period != statsPeriod else { return }
        statsPeriod = period
        refreshLiveStats()
    }

    /// Coalesces bursts of filesystem activity so the Stats card updates at most once every
    /// `liveStatsMinInterval` seconds, instead of on every single transcript write — Claude Code
    /// can write several times a second while actively streaming, and `refreshLiveStats` dimming
    /// the Stats card on every one of those reads as flicker rather than as data changing. A
    /// trigger that arrives mid-cooldown still lands: it schedules exactly one trailing refresh
    /// for when the cooldown ends, rather than being dropped.
    private func throttledRefreshLiveStats() {
        let elapsed = Date().timeIntervalSince(lastLiveStatsRefresh)
        guard elapsed < Self.liveStatsMinInterval else {
            lastLiveStatsRefresh = Date()
            refreshLiveStats()
            return
        }

        guard pendingLiveStatsRefreshTimer == nil else { return }
        pendingLiveStatsRefreshTimer = Timer.scheduledTimer(
            withTimeInterval: Self.liveStatsMinInterval - elapsed,
            repeats: false
        ) { [weak self] _ in
            Task { @MainActor in
                guard let self else { return }
                self.pendingLiveStatsRefreshTimer = nil
                self.lastLiveStatsRefresh = Date()
                self.refreshLiveStats()
            }
        }
    }

    func refreshLiveStats() {
        let period = statsPeriod
        let wantsCost = showApiCost
        isLoadingStats = true
        Task.detached {
            if await LiveTranscriptCache.shared.needsFullScan() {
                await MainActor.run { self.isBuildingTranscriptCache = true }
            }
            let stats = await LiveStatsParser.parseStats(period: period)
            var cost: CostSummary?
            if wantsCost, let stats, let prices = await PricingClient.currentTable() {
                cost = prices.summary(modelTotals: stats.modelTokenTotals, projectModelTotals: stats.projectModelTotals)
            }
            await MainActor.run {
                // The scan above filled the cache, whichever period it was for.
                self.isBuildingTranscriptCache = false
                // Discard results from a stale request if the period changed while parsing ran.
                guard period == self.statsPeriod else { return }
                self.liveStats = stats
                self.liveCost = cost
                self.isLoadingStats = false
            }
            // Runs after parseStats has warmed the transcript cache for this launch, so this
            // never triggers its own scan.
            await self.updateRollups()
            await self.refreshActiveSessions()
            // Only after both liveStats and activeSessions above have landed, so the export's
            // `today`/`active` views reflect this refresh rather than the previous one.
            await self.writeExternalExportIfEnabled()
        }
    }

    /// Derives the active-sessions list and the burn rate from whatever the transcript cache
    /// currently holds — no scan of its own, so this is cheap enough to also call from
    /// `activeSessionsTicker` purely to let both expire with the passage of time.
    func refreshActiveSessions() async {
        let roots = ClaudeConfigDirectory.resolveCurrent().roots
        let sessions = await LiveTranscriptCache.shared.activeSessions(claudeDirs: roots)
        let rate = await LiveTranscriptCache.shared.burnRate()
        let baseline = await LiveTranscriptCache.shared.burnRateBaseline()
        await MainActor.run {
            self.activeSessions = sessions
            self.burnRate = rate
            self.burnRateBaseline = baseline
        }
    }

    /// Started while the popover is open (`MenuBarView.onAppear`) and stopped on close — expiring
    /// a stale session needs no filesystem scan, but it does need *something* to notice the clock
    /// moved on, since nothing else re-evaluates the active window once the popover is showing.
    func startActiveSessionTicker() {
        guard showActiveSessions || showProjection, activeSessionsTicker == nil else { return }
        // The first tick is 30s away, and after a long idle the shown values may be far older.
        Task { await refreshActiveSessions() }
        activeSessionsTicker = Timer.scheduledTimer(withTimeInterval: Self.activeSessionsTickInterval, repeats: true) { [weak self] _ in
            Task { @MainActor in
                await self?.refreshActiveSessions()
            }
        }
    }

    func stopActiveSessionTicker() {
        activeSessionsTicker?.invalidate()
        activeSessionsTicker = nil
    }

    /// Loaded lazily when the Weekly Report window opens, not on every launch. Pass `period`
    /// and/or `offset` to navigate; omitting both reloads whatever's currently shown, e.g. after
    /// a rollup update. Switching `period` always resets to offset 0 — a week offset carried
    /// over into month mode (or vice versa) would land on an unrelated, confusing window.
    func loadWeeklyReport(period: ReportPeriod? = nil, offset: Int? = nil) {
        guard !isLoadingWeeklyReport else { return }
        if let period, period != reportPeriod {
            reportPeriod = period
            reportOffset = 0
        }
        if let offset { reportOffset = max(0, offset) }
        isLoadingWeeklyReport = true
        let now = Date()
        let shownPeriod = reportPeriod
        let shownOffset = reportOffset
        // Computed from `rollups` before `updateRollups()` below can add to it. Safe: the only
        // way that call changes `windowStart`/`windowEnd` is by adding today's rollup, and
        // `updateRollups` only ever adds *closed* days (never today) — so this snapshot and the
        // one `build` reads after the update always agree on which day the window ends.
        let cutoff = PeriodReport.windowStart(period: shownPeriod, periodOffset: shownOffset, rollups: rollups, now: now)
        let upperCutoff = PeriodReport.windowEnd(period: shownPeriod, periodOffset: shownOffset, rollups: rollups, now: now)
        let statsPeriodLabel: StatsPeriod = shownPeriod == .month ? .month : .week
        let wantsCost = showApiCost
        Task.detached {
            let stats = await LiveStatsParser.parseStats(period: statsPeriodLabel, cutoffOverride: cutoff, upperCutoff: upperCutoff)
            // Every project of the period, so the All scope's merge with Codex sees each Claude share.
            let topProjects = stats.map { $0.topProjects(limit: $0.projectTotals.count) } ?? []
            let topSessions = stats?.topSessions(limit: ReportBreakdown.sessionLimit) ?? []
            let sessionCount = stats?.sessionCount ?? 0
            let modelTotals = stats?.modelTotals ?? [:]
            let dayTokens = stats?.dayTokens ?? [:]
            var costSummary: CostSummary?
            if wantsCost, let stats, let prices = await PricingClient.currentTable() {
                costSummary = prices.summary(
                    modelTotals: stats.modelTokenTotals,
                    projectModelTotals: stats.projectModelTotals,
                    sessionModelTotals: stats.sessionTotals.mapValues(\.modelTotals)
                )
            }
            // Warms the rollup store with any newly-closed day the scan above just discovered,
            // the same way `refreshLiveStats` does — otherwise a report built right after launch
            // (or right after midnight) can be missing yesterday's rollup.
            await self.updateRollups()
            await MainActor.run {
                self.weeklyReport = PeriodReport.build(
                    rollups: self.rollups,
                    modelTotals: modelTotals,
                    topProjects: topProjects,
                    topSessions: topSessions,
                    sessionCount: sessionCount,
                    dayTokens: dayTokens,
                    costSummary: costSummary,
                    period: shownPeriod,
                    periodOffset: shownOffset,
                    now: now
                )
                self.isLoadingWeeklyReport = false
            }
        }
    }

    var canGoToEarlierPeriod: Bool {
        PeriodReport.hasEarlierPeriod(
            period: reportPeriod, periodOffset: reportOffset, rollups: rollups, earliestExtraDay: codexEarliestDay
        )
    }

    var canGoToLaterPeriod: Bool {
        reportOffset > 0
    }

    func goToEarlierPeriod() {
        guard canGoToEarlierPeriod else { return }
        loadWeeklyReport(offset: reportOffset + 1)
    }

    func goToLaterPeriod() {
        guard canGoToLaterPeriod else { return }
        loadWeeklyReport(offset: reportOffset - 1)
    }

    // MARK: - CLI Helpers

    func openCLILogin() {
        let script = """
        tell application "Terminal"
            activate
            do script "claude auth login"
        end tell
        """
        if let appleScript = NSAppleScript(source: script) {
            var errorInfo: NSDictionary?
            appleScript.executeAndReturnError(&errorInfo)
        }
    }

    // MARK: - Debug

    #if DEBUG
    /// Manually flip into the reconnect state to verify icon + notification behaviour.
    /// Wired to a hidden right-click affordance during development only.
    func debugTriggerReconnect() {
        Self.log.notice("debugTriggerReconnect: forcing needsReconnect = true")
        needsReconnect = true
        if notificationsEnabled {
            sendReconnectNotification(id: "reconnect")
        }
        startReconnectReminder()
    }
    #endif
}

// MARK: - Auth Method

enum AuthMethod: String, Sendable {
    case none
    case claudeCode = "Claude Code"
    case oauth = "OAuth (Browser)"
    case longLivedToken = "Long-lived Token"
}
