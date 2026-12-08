import XCTest
@testable import Spark

final class KeychainServiceTests: XCTestCase {
    func testRunToolReturnsStdoutOnSuccess() {
        let data = KeychainService.runTool(at: "/bin/echo", arguments: ["hello"], timeout: 5)
        XCTAssertEqual(data.flatMap { String(data: $0, encoding: .utf8) }, "hello\n")
    }

    func testRunToolReadsOutputLargerThanThePipeBuffer() {
        let data = KeychainService.runTool(at: "/usr/bin/head", arguments: ["-c", "300000", "/dev/zero"], timeout: 5)
        XCTAssertEqual(data?.count, 300_000)
    }

    func testRunToolReturnsNilOnNonZeroExit() {
        XCTAssertNil(KeychainService.runTool(at: "/usr/bin/false", arguments: [], timeout: 5))
    }

    func testRunToolReturnsNilWhenToolIsMissing() {
        XCTAssertNil(KeychainService.runTool(at: "/nonexistent/tool", arguments: [], timeout: 5))
    }

    func testRunToolGivesUpAfterTimeout() {
        let start = Date()
        let data = KeychainService.runTool(at: "/bin/sleep", arguments: ["10"], timeout: 0.2)
        XCTAssertNil(data)
        XCTAssertLessThan(Date().timeIntervalSince(start), 3)
    }

    func testReadOutcomeTellsALockedItemFromAMissingOne() {
        XCTAssertEqual(KeychainService.readOutcome(forStatus: errSecSuccess), .found)
        XCTAssertEqual(KeychainService.readOutcome(forStatus: errSecItemNotFound), .missing)
        XCTAssertEqual(KeychainService.readOutcome(forStatus: errSecInteractionNotAllowed), .locked)
        XCTAssertEqual(KeychainService.readOutcome(forStatus: errSecAuthFailed), .locked)
        XCTAssertEqual(KeychainService.readOutcome(forStatus: errSecUserCanceled), .locked)
    }

    func testReadOutcomeTreatsAnyOtherFailureAsMissing() {
        XCTAssertEqual(KeychainService.readOutcome(forStatus: errSecParam), .missing)
    }

    func testStrippingDropsCachedTokenAndHandsOverTier() {
        let store = SparkCredentialStore(longLivedToken: "sk-ant-oat01-x", oauthToken: "cached", accountTier: "Max")
        let result = KeychainService.withoutClaudeCodeCache(store)
        XCTAssertEqual(result.store, SparkCredentialStore(longLivedToken: "sk-ant-oat01-x"))
        XCTAssertEqual(result.tier, "Max")
    }

    func testStrippingEmptiesAStoreThatOnlyCachedClaudeCode() {
        let store = SparkCredentialStore(oauthToken: "cached", accountTier: "Pro")
        let result = KeychainService.withoutClaudeCodeCache(store)
        XCTAssertTrue(result.store.isEmpty)
        XCTAssertEqual(result.tier, "Pro")
    }

    func testStrippingLeavesAStoreWithoutCacheUntouched() {
        let store = SparkCredentialStore(longLivedToken: "sk-ant-oat01-x")
        let result = KeychainService.withoutClaudeCodeCache(store)
        XCTAssertEqual(result.store, store)
        XCTAssertNil(result.tier)
    }
}
