import XCTest
@testable import Spark

final class MenuBarReadingTests: XCTestCase {

    private let claude = UsageData(
        session: UsageBucket(utilization: 42, resetsAt: nil),
        weekly: UsageBucket(utilization: 20, resetsAt: nil)
    )

    private func codex(session: Double?, weekly: Double?, extra: Double? = nil) throws -> CodexUsage {
        func window(_ percent: Double?, seconds: Int) -> String {
            guard let percent else { return "null" }
            return #"{ "used_percent": \#(percent), "limit_window_seconds": \#(seconds) }"#
        }
        let extraJSON = extra.map {
            #"[{ "limit_name": "Max", "rate_limit": { "primary_window": \#(window($0, seconds: 18000)) } }]"#
        } ?? "null"
        let json = """
        {
          "plan_type": "plus",
          "rate_limit": { "primary_window": \(window(session, seconds: 18000)), "secondary_window": \(window(weekly, seconds: 604800)) },
          "additional_rate_limits": \(extraJSON)
        }
        """
        return CodexUsage(response: try JSONDecoder().decode(CodexUsageResponse.self, from: Data(json.utf8)))
    }

    private let enUS = Locale(identifier: "en_US")

    private func snapshots(_ claude: UsageData, codex: CodexUsage?) -> [ProviderSnapshot] {
        [ProviderSnapshot(claude: claude)] + (codex.map { [ProviderSnapshot(codex: $0)] } ?? [])
    }

    private func resolve(
        _ claude: UsageData, codex: CodexUsage?, value: String, provider: UsageProvider, locale: Locale
    ) -> MenuBarReading {
        MenuBarReading.resolve(snapshots: snapshots(claude, codex: codex), value: value, provider: provider, locale: locale)
    }

    func testWithoutCodexAlwaysShowsClaude() {
        for provider in UsageProvider.allCases {
            let reading = resolve(claude, codex: nil, value: "max", provider: provider, locale: enUS)
            XCTAssertEqual(reading.value, 42)
            XCTAssertEqual(reading.text, "42%")
            XCTAssertEqual(reading.provider, .claude)
        }
    }

    func testFollowsTheSelectedProvider() throws {
        let codex = try codex(session: 5, weekly: 60)

        XCTAssertEqual(resolve(claude, codex: codex, value: "max", provider: .claude, locale: enUS).value, 42)
        XCTAssertEqual(resolve(claude, codex: codex, value: "max", provider: .codex, locale: enUS).value, 60)
        XCTAssertEqual(resolve(claude, codex: codex, value: "session", provider: .codex, locale: enUS).value, 5)
        XCTAssertEqual(resolve(claude, codex: codex, value: "weekly", provider: .claude, locale: enUS).value, 20)
        XCTAssertEqual(resolve(claude, codex: codex, value: "max", provider: .codex, locale: enUS).provider, .codex)
    }

    func testTextFollowsTheLocale() {
        let german = resolve(claude, codex: nil, value: "max", provider: .claude, locale: Locale(identifier: "de_DE"))
            .text
            .replacingOccurrences(of: "\u{00A0}", with: " ")
            .replacingOccurrences(of: "\u{202F}", with: " ")
        XCTAssertEqual(german, "42 %")
    }

    /// A plan without the requested window (Pro has no 5h window, Free only a 30-day one) must
    /// not read as 0%: it falls back to the provider's highest window.
    func testMissingCodexWindowFallsBackToHighest() throws {
        let codex = try codex(session: nil, weekly: 30, extra: 80)

        XCTAssertEqual(resolve(claude, codex: codex, value: "session", provider: .codex, locale: enUS).value, 80)
        XCTAssertEqual(resolve(claude, codex: codex, value: "max", provider: .codex, locale: enUS).value, 80)
    }

    func testClaudeWithoutASessionLimitShowsTheWeekInSessionMode() {
        let ultra = UsageData(session: nil, weekly: UsageBucket(utilization: 37, resetsAt: nil))
        let reading = resolve(ultra, codex: nil, value: "session", provider: .claude, locale: enUS)
        XCTAssertEqual(reading.value, 37)
        XCTAssertEqual(reading.text, "37%")
    }

    func testClaudeWithoutAWeekShowsTheHighestWindowInWeeklyMode() {
        let sessionOnly = UsageData(session: UsageBucket(utilization: 60, resetsAt: nil), weekly: nil)
        let reading = resolve(sessionOnly, codex: nil, value: "weekly", provider: .claude, locale: enUS)
        XCTAssertEqual(reading.value, 60)
    }

    /// The provider tabs show each provider's session value, with the same fallback as the
    /// menu bar when a Codex plan has no session window.
    func testSessionValuePerProvider() throws {
        let withSession = try codex(session: 12, weekly: 70)
        let withoutSession = try codex(session: nil, weekly: 30, extra: 80)

        XCTAssertEqual(MenuBarReading.providerValue(for: .claude, snapshots: snapshots(claude, codex: withSession), mode: "session"), 42)
        XCTAssertEqual(MenuBarReading.providerValue(for: .codex, snapshots: snapshots(claude, codex: withSession), mode: "session"), 12)
        XCTAssertEqual(MenuBarReading.providerValue(for: .codex, snapshots: snapshots(claude, codex: withoutSession), mode: "session"), 80)
        XCTAssertNil(MenuBarReading.providerValue(for: .codex, snapshots: snapshots(claude, codex: nil), mode: "session"))
    }

    func testStalenessRule() {
        let now = Date()
        let fresh = now.addingTimeInterval(-60)
        func isStale(
            needsReconnect: Bool = false, needsSignIn: Bool = false, hasError: Bool = false, lastUpdated: Date? = nil
        ) -> Bool {
            MenuBarReading.isStale(
                needsReconnect: needsReconnect, needsSignIn: needsSignIn, hasError: hasError,
                lastUpdated: lastUpdated ?? fresh, now: now
            )
        }
        XCTAssertFalse(isStale())
        XCTAssertTrue(isStale(needsReconnect: true))
        XCTAssertTrue(isStale(needsSignIn: true))
        XCTAssertTrue(isStale(hasError: true))
        XCTAssertFalse(isStale(lastUpdated: now.addingTimeInterval(-3599)))
        XCTAssertTrue(isStale(lastUpdated: now.addingTimeInterval(-3601)))
    }
}
