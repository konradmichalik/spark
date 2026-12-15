import XCTest
@testable import Spark

final class AntigravityUsageClientTests: XCTestCase {
    private typealias Client = AntigravityUsageClient

    func testAcceptsTheFirstVersionWithTheUsageCommandAndNewer() {
        XCTAssertTrue(Client.isSupported(version: "1.5.22"))
        XCTAssertTrue(Client.isSupported(version: "agy 1.5.30\n"))
        XCTAssertTrue(Client.isSupported(version: "1.10.0"))
        XCTAssertTrue(Client.isSupported(version: "2.0.0"))
    }

    func testRefusesOlderVersionsBecauseTheyAnswerUsageAsABilledPrompt() {
        XCTAssertFalse(Client.isSupported(version: "1.5.21"))
        XCTAssertFalse(Client.isSupported(version: "1.4.99"))
        XCTAssertFalse(Client.isSupported(version: "0.9.0"))
    }

    func testRefusesAnUnreadableVersion() {
        XCTAssertFalse(Client.isSupported(version: ""))
        XCTAssertFalse(Client.isSupported(version: "command not found"))
    }

    func testFindsTheCLIInTheUsualFoldersBeforeThePath() {
        let home = URL(fileURLWithPath: "/Users/someone")
        let found = Client.findExecutable(homeDirectory: home, path: "/usr/bin") { $0 == "/Users/someone/.local/bin/agy" || $0 == "/usr/bin/agy" }
        XCTAssertEqual(found?.path, "/Users/someone/.local/bin/agy")
    }

    func testFallsBackToThePathAndReportsNothingWhenAbsent() {
        let home = URL(fileURLWithPath: "/Users/someone")
        XCTAssertEqual(Client.findExecutable(homeDirectory: home, path: "/a:/b") { $0 == "/b/agy" }?.path, "/b/agy")
        XCTAssertNil(Client.findExecutable(homeDirectory: home, path: "/a:/b") { _ in false })
    }

    private func output(_ stdout: String = "", _ stderr: String = "", timedOut: Bool = false) -> Client.Output {
        Client.Output(stdout: stdout, stderr: stderr, status: 1, timedOut: timedOut, truncated: false)
    }

    func testNamesTheReasonOfAFailedRun() {
        XCTAssertEqual(Client.failure(of: output(timedOut: true)), .timedOut)
        XCTAssertEqual(Client.failure(of: output("", "Error: No quota summary is available for this account")), .noQuota)
        XCTAssertEqual(Client.failure(of: output("Please sign in to view account usage")), .signInNeeded)
        XCTAssertEqual(Client.failure(of: output("", "not logged into antigravity")), .signInNeeded)
        XCTAssertEqual(Client.failure(of: output("something else")), .unreadable)
    }

    func testRunsAProgramAndCapturesItsOutput() async {
        let result = await Client.run(URL(fileURLWithPath: "/bin/echo"), arguments: ["hello"], timeout: 5)
        XCTAssertEqual(result.stdout, "hello\n")
        XCTAssertEqual(result.status, 0)
        XCTAssertFalse(result.timedOut)
    }

    func testStopsAProgramThatTakesTooLong() async {
        let result = await Client.run(URL(fileURLWithPath: "/bin/sleep"), arguments: ["10"], timeout: 0.3)
        XCTAssertTrue(result.timedOut)
    }

    func testStopsAProgramThatPrintsTooMuch() async {
        let result = await Client.run(URL(fileURLWithPath: "/usr/bin/yes"), arguments: [], timeout: 5, maxOutput: 1_000)
        XCTAssertTrue(result.truncated)
        XCTAssertFalse(result.timedOut)
    }

    func testReportsAMissingProgramAsAFailedRun() async {
        let result = await Client.run(URL(fileURLWithPath: "/nonexistent/agy"), arguments: [], timeout: 1)
        XCTAssertEqual(result.status, -1)
    }
}
