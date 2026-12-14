import XCTest
@testable import Spark

@MainActor
final class UsageSourceTests: XCTestCase {

    /// A provider the app has never heard of: the menu bar code must work from the protocol alone.
    private final class TestSource: UsageSource {
        let provider: UsageProvider
        var isShown: Bool
        var snapshot: ProviderSnapshot?
        var connection: MenuBarConnection
        var isLoading = false
        var history: [UsageSnapshot] = []
        var lastUpdated: Date?
        var tabTooltip: String?
        private(set) var refreshCount = 0

        func refresh() async { refreshCount += 1 }

        init(_ provider: UsageProvider, isShown: Bool = true, snapshot: ProviderSnapshot?) {
            self.provider = provider
            self.isShown = isShown
            self.snapshot = snapshot
            connection = MenuBarConnection(needsReconnect: false, needsSignIn: false, hasError: false, lastUpdated: .distantPast)
        }
    }

    private func snapshot(_ provider: UsageProvider, session: Double?, weekly: Double?, max: Double) -> ProviderSnapshot {
        ProviderSnapshot(provider: provider, session: session, weekly: weekly, maxUtilization: max)
    }

    func testValueFollowsTheModeAndFallsBackToTheHighestWindow() {
        let full = snapshot(.claude, session: 10, weekly: 20, max: 20)
        XCTAssertEqual(full.value(mode: "session"), 10)
        XCTAssertEqual(full.value(mode: "weekly"), 20)
        XCTAssertEqual(full.value(mode: "max"), 20)

        let noSession = snapshot(.codex, session: nil, weekly: 30, max: 80)
        XCTAssertEqual(noSession.value(mode: "session"), 80)
        XCTAssertEqual(noSession.value(mode: "weekly"), 30)
    }

    func testMenuBarReadsOnlyShownSourcesWithData() {
        let claude = TestSource(.claude, snapshot: snapshot(.claude, session: 42, weekly: 20, max: 42))
        let hiddenCodex = TestSource(.codex, isShown: false, snapshot: snapshot(.codex, session: 5, weekly: 60, max: 60))
        let sources: [any UsageSource] = [claude, hiddenCodex]

        let reading = MenuBarReading.resolve(
            snapshots: sources.filter(\.isShown).compactMap(\.snapshot), value: "max", provider: .codex, locale: Locale(identifier: "en_US")
        )

        XCTAssertEqual(reading.provider, .claude)
        XCTAssertEqual(reading.value, 42)
    }

    func testSourceWithoutDataGivesNoTabValue() {
        let codex = TestSource(.codex, snapshot: nil)
        XCTAssertNil(MenuBarReading.providerValue(for: .codex, snapshots: [codex].compactMap(\.snapshot), mode: "session"))
    }

    func testRefreshAndLastUpdatedGoThroughTheProtocol() async {
        let source = TestSource(.codex, snapshot: nil)
        source.lastUpdated = Date(timeIntervalSince1970: 100)
        let erased: any UsageSource = source

        await erased.refresh()

        XCTAssertEqual(source.refreshCount, 1)
        XCTAssertEqual(erased.lastUpdated, Date(timeIntervalSince1970: 100))
    }

    func testClaudeStateConformsAndReportsItsOwnFigures() {
        let state = AppState()
        XCTAssertEqual(state.provider, .claude)
        XCTAssertTrue(state.isShown)
        XCTAssertEqual(state.snapshot?.provider, .claude)
    }

    func testClaudeConnectionNeedsASignInUntilAuthenticated() {
        let state = AppState()
        XCTAssertTrue(state.connection.needsSignIn)
        XCTAssertFalse(state.connection.needsReconnect)

        state.isAuthenticated = true
        XCTAssertFalse(state.connection.needsSignIn)

        state.needsReconnect = true
        XCTAssertTrue(state.connection.needsReconnect)
    }

    func testCodexConnectionIsStaleBeforeTheFirstPollAndHiddenWhenUnavailable() {
        let codex = CodexState(historyURL: FileManager.default.temporaryDirectory.appendingPathComponent("\(UUID().uuidString).json"))
        XCTAssertEqual(codex.provider, .codex)
        XCTAssertFalse(codex.isShown)
        XCTAssertNil(codex.snapshot)
        XCTAssertTrue(codex.connection.isStale(now: Date()))
    }
}
