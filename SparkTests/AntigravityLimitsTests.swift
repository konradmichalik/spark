import XCTest
@testable import Spark

final class AntigravityLimitsTests: XCTestCase {
    private func reply(groups: String, status: String = "SUCCESS", name: String = "usage") -> String {
        let head = "{\"conversation_id\":\"\",\"status\":\"\(status)\",\"response\":\"\",\"num_turns\":0,"
        return head + "\"command\":{\"name\":\"\(name)\",\"data\":{\"description\":\"d\",\"groups\":[\(groups)]}}}"
    }

    private func bucket(
        id: String, window: String, remaining: Double,
        reset: String = "2026-12-21T14:11:11Z", name: String = "Limit", disabled: Bool = false
    ) -> String {
        """
        {"id":"\(id)","name":"\(name)","window":"\(window)","remaining_fraction":\(remaining),"reset_time":"\(reset)","disabled":\(disabled)}
        """
    }

    private func group(_ name: String, _ buckets: String...) -> String {
        "{\"name\":\"\(name)\",\"description\":\"\",\"buckets\":[\(buckets.joined(separator: ","))]}"
    }

    func testReadsTheRealWeeklyReplyOfAFreePlan() throws {
        let stdout = #"{"conversation_id":"","status":"SUCCESS","response":"","duration_seconds":0,"num_turns":0,"#
            + #""command":{"name":"usage","data":{"description":"Within each group","groups":[{"name":"Gemini Models","#
            + #""description":"Models within this group: Gemini 4 Hydrogen","buckets":[{"id":"gemini-weekly","#
            + #""name":"Weekly Limit Remaining","description":"x","window":"weekly","#
            + #""remaining_fraction":0.7462543845176697,"reset_time":"2026-12-21T14:11:11Z"}]}]}}}"#
        let limits = try XCTUnwrap(AntigravityLimits.parse(stdout: stdout))
        XCTAssertNil(limits.usageData.session)
        XCTAssertEqual(try XCTUnwrap(limits.usageData.weekly).utilization, 25.37, accuracy: 0.01)
        XCTAssertEqual(limits.usageData.weekly?.resetsAt, "2026-12-21T14:11:11Z")
        XCTAssertTrue(limits.additionalLimits.isEmpty)
    }

    func testTellsTheSessionFromTheWeekByWindowNotByPosition() throws {
        let stdout = reply(groups: group(
            "Gemini Models",
            bucket(id: "g-weekly", window: "weekly", remaining: 0.9),
            bucket(id: "g-5h", window: "5h", remaining: 0.5)
        ))
        let limits = try XCTUnwrap(AntigravityLimits.parse(stdout: stdout))
        XCTAssertEqual(limits.usageData.session?.utilization ?? -1, 50, accuracy: 0.001)
        XCTAssertEqual(limits.usageData.weekly?.utilization ?? -1, 10, accuracy: 0.001)
        XCTAssertEqual(limits.sessionWindow, 18_000)
    }

    func testTheMostUsedGroupLeadsAndTheOthersAreListed() throws {
        let stdout = reply(groups: [
            group("Gemini Models", bucket(id: "g", window: "weekly", remaining: 0.8)),
            group("Partner Models", bucket(id: "p", window: "weekly", remaining: 0.2))
        ].joined(separator: ","))
        let limits = try XCTUnwrap(AntigravityLimits.parse(stdout: stdout))
        XCTAssertEqual(limits.usageData.weekly?.utilization ?? -1, 80, accuracy: 0.001)
        XCTAssertEqual(limits.additionalLimits.map(\.label), ["Gemini Models · Weekly"])
        XCTAssertEqual(limits.additionalLimits.first?.bucket.utilization ?? -1, 20, accuracy: 0.001)
        XCTAssertEqual(limits.maxUtilization, 80, accuracy: 0.001)
    }

    func testAnUnknownWindowStaysAsANamedLimit() throws {
        let stdout = reply(groups: group("Gemini Models", bucket(id: "g-day", window: "daily", remaining: 0.6, name: "Daily Limit")))
        let limits = try XCTUnwrap(AntigravityLimits.parse(stdout: stdout))
        XCTAssertNil(limits.usageData.session)
        XCTAssertNil(limits.usageData.weekly)
        XCTAssertEqual(limits.additionalLimits.map(\.label), ["Gemini Models · Daily Limit"])
        XCTAssertEqual(limits.additionalLimits.first?.windowSeconds, 0)
        XCTAssertEqual(limits.maxUtilization, 40, accuracy: 0.001)
    }

    func testASwitchedOffBucketIsNotDrawnAsUnused() throws {
        let stdout = reply(groups: group(
            "Gemini Models",
            bucket(id: "g-5h", window: "5h", remaining: 1, disabled: true),
            bucket(id: "g-weekly", window: "weekly", remaining: 0.3)
        ))
        let limits = try XCTUnwrap(AntigravityLimits.parse(stdout: stdout))
        XCTAssertNil(limits.usageData.session)
        XCTAssertEqual(limits.usageData.weekly?.utilization ?? -1, 70, accuracy: 0.001)
    }

    func testAZeroResetTimeMeansNoScheduledReset() throws {
        let stdout = reply(groups: group("G", bucket(id: "g", window: "weekly", remaining: 0.5, reset: "1970-01-01T00:00:00Z")))
        let limits = try XCTUnwrap(AntigravityLimits.parse(stdout: stdout))
        XCTAssertNil(limits.usageData.weekly?.resetsAt)
    }

    func testTheUsedShareStaysWithinZeroAndOneHundred() throws {
        let stdout = reply(groups: group(
            "G", bucket(id: "a", window: "5h", remaining: 1.4), bucket(id: "b", window: "weekly", remaining: -0.2)
        ))
        let limits = try XCTUnwrap(AntigravityLimits.parse(stdout: stdout))
        XCTAssertEqual(limits.usageData.session?.utilization, 0)
        XCTAssertEqual(limits.usageData.weekly?.utilization, 100)
    }

    func testFindsTheReplyBetweenLogNoise() throws {
        let stdout = "starting up\n" + reply(groups: group("G", bucket(id: "g", window: "weekly", remaining: 0.5))) + "\nbye\n"
        XCTAssertNotNil(AntigravityLimits.parse(stdout: stdout))
    }

    func testAnEmptyQuotaPayloadIsReadableAndHasNoLimits() throws {
        let limits = try XCTUnwrap(AntigravityLimits.parse(stdout: reply(groups: "")))
        XCTAssertNil(limits.usageData.session)
        XCTAssertNil(limits.usageData.weekly)
        XCTAssertTrue(limits.additionalLimits.isEmpty)
    }

    func testRefusesAnythingThatIsNotAUsageReply() {
        XCTAssertNil(AntigravityLimits.parse(stdout: ""))
        XCTAssertNil(AntigravityLimits.parse(stdout: "not json"))
        let valid = group("G", bucket(id: "g", window: "weekly", remaining: 0.5))
        XCTAssertNil(AntigravityLimits.parse(stdout: reply(groups: valid, status: "ERROR")))
        XCTAssertNil(AntigravityLimits.parse(stdout: reply(groups: valid, name: "help")))
        XCTAssertNil(AntigravityLimits.parse(stdout: #"{"status":"SUCCESS","command":{"name":"usage","data":{}}}"#))
    }

    func testGroupsWithoutAnyReadableBucketAreNotAnEmptyPayload() {
        let stdout = reply(groups: group("G", #"{"id":"x","window":"weekly"}"#))
        XCTAssertNil(AntigravityLimits.parse(stdout: stdout))
    }

    func testTheMoreLimitsScreenListsTheLesserGroupsWithTheirOwnKeys() throws {
        let stdout = reply(groups: [
            group("Gemini Models", bucket(id: "g", window: "weekly", remaining: 0.8)),
            group("Partner Models", bucket(id: "p", window: "weekly", remaining: 0.2))
        ].joined(separator: ","))
        let limits = try XCTUnwrap(AntigravityLimits.parse(stdout: stdout))

        let sections = AllLimits.antigravity(limits, warning: 75, critical: 90)

        XCTAssertEqual(sections.limits.map(\.label), ["Gemini Models · Weekly"])
        XCTAssertEqual(sections.limits.first?.value ?? -1, 20, accuracy: 0.001)
        XCTAssertNotNil(sections.limits.first?.key)
        XCTAssertTrue(sections.extras.isEmpty)
    }
}
