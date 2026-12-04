import XCTest
@testable import Spark

final class SparkCredentialStoreTests: XCTestCase {

    // MARK: - Empty detection

    func testEmptyStoreHasNoFields() {
        let store = SparkCredentialStore.empty
        XCTAssertTrue(store.isEmpty)
        XCTAssertNil(store.longLivedToken)
        XCTAssertNil(store.oauthToken)
        XCTAssertNil(store.accountTier)
    }

    func testStoreWithAnyFieldIsNotEmpty() {
        XCTAssertFalse(SparkCredentialStore(longLivedToken: "sk-ant-oat01-x").isEmpty)
        XCTAssertFalse(SparkCredentialStore(oauthToken: "tok").isEmpty)
        XCTAssertFalse(SparkCredentialStore(accountTier: "Max 5x").isEmpty)
    }

    // MARK: - JSON round-trip

    func testFullRoundTrip() throws {
        let original = SparkCredentialStore(
            longLivedToken: "sk-ant-oat01-llt",
            oauthToken: "sk-ant-oat01-oauth",
            accountTier: "Max 5x"
        )
        let data = try XCTUnwrap(original.jsonData)
        let decoded = try XCTUnwrap(SparkCredentialStore(jsonData: data))
        XCTAssertEqual(decoded, original)
    }

    func testPartialRoundTripPreservesNils() throws {
        let original = SparkCredentialStore(longLivedToken: "sk-ant-oat01-only")
        let data = try XCTUnwrap(original.jsonData)
        let decoded = try XCTUnwrap(SparkCredentialStore(jsonData: data))
        XCTAssertEqual(decoded.longLivedToken, "sk-ant-oat01-only")
        XCTAssertNil(decoded.oauthToken)
        XCTAssertTrue(decoded == original)
    }

    func testInitFromGarbageDataReturnsNil() {
        XCTAssertNil(SparkCredentialStore(jsonData: Data("not json".utf8)))
    }

    // MARK: - Legacy migration assembly

    func testMakeFromLegacyValues() {
        let store = SparkCredentialStore.fromLegacy(
            longLivedToken: "sk-ant-oat01-llt",
            oauthToken: "tok",
            accountTier: "Pro"
        )
        XCTAssertEqual(store.longLivedToken, "sk-ant-oat01-llt")
        XCTAssertEqual(store.oauthToken, "tok")
        XCTAssertEqual(store.accountTier, "Pro")
    }

    func testMakeFromLegacyWithNoValuesIsEmpty() {
        let store = SparkCredentialStore.fromLegacy(
            longLivedToken: nil,
            oauthToken: nil,
            accountTier: nil
        )
        XCTAssertTrue(store.isEmpty)
    }

    func testDecodingAnOlderStoreDropsTheRefreshToken() throws {
        let old = Data("""
        {"oauthToken": "tok", "refreshToken": "sk-ant-ort01-old", "tokenExpiresAt": 1780924522.5}
        """.utf8)
        let store = try XCTUnwrap(SparkCredentialStore(jsonData: old))
        let reencoded = String(bytes: try XCTUnwrap(store.jsonData), encoding: .utf8) ?? ""
        XCTAssertEqual(store.oauthToken, "tok")
        XCTAssertFalse(reencoded.contains("refreshToken"))
        XCTAssertFalse(reencoded.contains("tokenExpiresAt"))
    }
}
