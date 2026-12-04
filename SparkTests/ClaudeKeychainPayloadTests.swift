import XCTest
@testable import Spark

final class ClaudeKeychainPayloadTests: XCTestCase {

    // MARK: - ClaudeCredentials JSON parsing

    func testParseFullKeychainJSON() {
        let json = Data("""
        {
          "claudeAiOauth": {
            "accessToken": "sk-ant-oat01-abc",
            "refreshToken": "sk-ant-ort01-xyz",
            "expiresAt": 1780924522144,
            "scopes": ["user:inference", "user:profile"],
            "subscriptionType": "team",
            "rateLimitTier": "default_claude_max_5x"
          }
        }
        """.utf8)

        let creds = ClaudeCredentials(jsonData: json)
        XCTAssertNotNil(creds)
        XCTAssertEqual(creds?.accessToken, "sk-ant-oat01-abc")
        XCTAssertEqual(creds?.subscriptionType, "team")
        XCTAssertEqual(creds?.rateLimitTier, "default_claude_max_5x")
    }

    func testParseJSONWithoutRefreshToken() {
        let json = Data("""
        {"claudeAiOauth": {"accessToken": "tok", "subscriptionType": "pro"}}
        """.utf8)

        let creds = ClaudeCredentials(jsonData: json)
        XCTAssertNotNil(creds)
        XCTAssertEqual(creds?.accessToken, "tok")
    }

    func testParseInvalidJSON() {
        XCTAssertNil(ClaudeCredentials(jsonData: Data("not json".utf8)))
    }

    func testParseJSONMissingToken() {
        let json = Data("""
        {"claudeAiOauth": {"refreshToken": "rt"}}
        """.utf8)
        XCTAssertNil(ClaudeCredentials(jsonData: json))
    }
}
