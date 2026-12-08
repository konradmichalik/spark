import Foundation
import os
import Security

enum KeychainService {
    private static let service = "com.konradmichalik.spark"
    private static let log = Logger(subsystem: "com.konradmichalik.spark", category: "auth")

    /// All of Spark's own secrets live in ONE keychain entry. Each keychain item
    /// carries its own ACL bound to the app's code signature; ad-hoc signed builds
    /// get a fresh signature on every release, so a separate item per field meant one
    /// macOS password prompt per field after each update. Consolidating to a single
    /// entry caps that at a single prompt.
    private static let storeAccount = "spark-store"
    private static let claudeCodeService = "Claude Code-credentials"
    private static let tierDefaultsKey = "accountTier"

    /// Legacy per-field accounts, migrated into `storeAccount` on first launch.
    static let longLivedTokenAccount = "long-lived-token"
    private static let legacyOAuthAccount = "oauth-token"
    private static let legacyTierAccount = "account-tier"
    private static let legacyRefreshAccount = "refresh-token"
    private static let legacyExpiresAtAccount = "token-expires-at"

    // MARK: - Long-lived Token (user-provided via `claude setup-token`)

    /// Trim and validate a user-pasted long-lived token. Returns the cleaned
    /// token, or nil if it doesn't look like a Claude OAuth token (`sk-ant-` prefix,
    /// length >= 10). Centralizes trim + format check in one place.
    static func cleanedLongLivedToken(_ raw: String) -> String? {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard trimmed.count >= 10, trimmed.hasPrefix("sk-ant-") else { return nil }
        return trimmed
    }

    @MainActor
    static func saveLongLivedToken(_ cleaned: String) {
        update { $0.longLivedToken = cleaned }
    }

    static func readLongLivedToken() -> String? {
        loadStore().longLivedToken
    }

    @MainActor
    static func deleteLongLivedToken() {
        update { $0.longLivedToken = nil }
    }

    // MARK: - Account tier (not a secret, so it lives in UserDefaults)

    static func saveAccountTier(_ tier: AccountTier) {
        UserDefaults.standard.set(tier.displayName, forKey: tierDefaultsKey)
    }

    static func readAccountTierName() -> String? {
        UserDefaults.standard.string(forKey: tierDefaultsKey)
    }

    /// Clear all credential material a logout removes (tier, long-lived token) so no stale secret survives an account switch or logout.
    /// The token copy of an older version is dropped too, in case the migration never got to run.
    @MainActor
    static func clearForLogout() {
        UserDefaults.standard.removeObject(forKey: tierDefaultsKey)
        update { store in
            store = withoutClaudeCodeCache(store).store
            store.longLivedToken = nil
        }
    }

    // MARK: - Consolidated store I/O

    /// One-time migration from the legacy per-field entries into the single store,
    /// plus an ACL rebind to the current build signature. Call once at launch BEFORE
    /// any other read so that subsequent reads in this session are prompt-free.
    ///
    /// - Existing consolidated entry: re-saved (delete + add) so its ACL is bound to
    ///   the current build — a single "Allow" then keeps every later launch silent.
    /// - No consolidated entry yet: legacy fields are read once (may prompt per field,
    ///   one time only), written as one entry, and the legacy entries deleted.
    ///
    /// Either way the cached Claude Code token is dropped and the tier moves to
    /// UserDefaults. An entry that held nothing else is deleted.
    @MainActor
    static func migrateAndRebindStore() {
        if let existing = readRawStore() {
            log.notice("store: rebinding ACL to current build signature")
            writeStore(movingTierOut(of: existing))
            return
        }

        log.notice("store: migrating legacy per-field entries")
        let legacy = SparkCredentialStore.fromLegacy(
            longLivedToken: readLegacy(longLivedTokenAccount),
            oauthToken: readLegacy(legacyOAuthAccount),
            accountTier: readLegacy(legacyTierAccount)
        )

        guard !legacy.isEmpty else {
            log.info("store: nothing to migrate")
            return
        }

        let migrated = movingTierOut(of: legacy)
        guard writeStore(migrated) else {
            log.error("store: migration write failed; keeping legacy entries intact")
            return
        }
        [longLivedTokenAccount, legacyOAuthAccount, legacyTierAccount,
         legacyRefreshAccount, legacyExpiresAtAccount].forEach { delete(account: $0) }
        log.notice("store: migration complete")
    }

    /// Spark no longer keeps its own copy of the Claude Code token (see `readClaudeCodeCredentials`)
    /// and the tier is not a secret. Returns the store without both, and the tier to keep.
    static func withoutClaudeCodeCache(_ store: SparkCredentialStore) -> (store: SparkCredentialStore, tier: String?) {
        var stripped = store
        stripped.oauthToken = nil
        stripped.accountTier = nil
        return (stripped, store.accountTier)
    }

    private static func movingTierOut(of store: SparkCredentialStore) -> SparkCredentialStore {
        let result = withoutClaudeCodeCache(store)
        if let tier = result.tier, readAccountTierName() == nil {
            UserDefaults.standard.set(tier, forKey: tierDefaultsKey)
        }
        return result.store
    }

    private static func loadStore() -> SparkCredentialStore {
        readRawStore() ?? .empty
    }

    /// Read-modify-write the single store entry. `@MainActor` enforces the
    /// serialization contract so the non-atomic read/write can't race off-main.
    @MainActor
    private static func update(_ mutate: (inout SparkCredentialStore) -> Void) {
        var store = loadStore()
        mutate(&store)
        writeStore(store)
    }

    private static func readRawStore() -> SparkCredentialStore? {
        guard let data = readData(account: storeAccount) else { return nil }
        return SparkCredentialStore(jsonData: data)
    }

    @discardableResult
    private static func writeStore(_ store: SparkCredentialStore) -> Bool {
        guard !store.isEmpty else {
            delete(account: storeAccount)
            return true
        }
        guard let data = store.jsonData else {
            log.error("writeStore: JSON encoding failed")
            return false
        }
        return writeData(data, account: storeAccount)
    }

    // MARK: - Low-level keychain helpers

    /// Write `data` under `account`. Deletes first so a fresh ACL is created with the
    /// current code signature — prevents stale-ACL prompts after ad-hoc re-signing.
    @discardableResult
    private static func writeData(_ data: Data, account: String) -> Bool {
        delete(account: account)
        let query: [CFString: Any] = [
            kSecClass: kSecClassGenericPassword,
            kSecAttrService: service,
            kSecAttrAccount: account,
            kSecValueData: data
        ]
        let status = SecItemAdd(query as CFDictionary, nil)
        if status == errSecSuccess {
            log.info("write(\(account, privacy: .public)): success")
            return true
        }
        log.error("write(\(account, privacy: .public)): failed (OSStatus \(status))")
        return false
    }

    private static func readData(account: String) -> Data? {
        let query: [CFString: Any] = [
            kSecClass: kSecClassGenericPassword,
            kSecAttrService: service,
            kSecAttrAccount: account,
            kSecReturnData: true,
            kSecMatchLimit: kSecMatchLimitOne
        ]
        var result: AnyObject?
        let status = SecItemCopyMatching(query as CFDictionary, &result)
        guard status == errSecSuccess, let data = result as? Data else {
            log.debug("read(\(account, privacy: .public)): no entry (OSStatus \(status))")
            return nil
        }
        return data
    }

    private static func readLegacy(_ account: String) -> String? {
        readData(account: account).flatMap { String(data: $0, encoding: .utf8) }
    }

    private static func delete(account: String) {
        let query: [CFString: Any] = [
            kSecClass: kSecClassGenericPassword,
            kSecAttrService: service,
            kSecAttrAccount: account
        ]
        let status = SecItemDelete(query as CFDictionary)
        log.debug("delete(\(account, privacy: .public)): OSStatus \(status)")
    }

    // MARK: - Claude Code CLI credentials (separate keychain, owned by Claude Code)

    /// Claude Code rewrites the item with `/usr/bin/security` on every token refresh, so the item trusts
    /// only that tool. An in-process `SecItemCopyMatching` asks for the login password after each refresh.
    static func readClaudeCodeCredentials() -> ClaudeCredentials? {
        log.notice("readClaudeCode: reading credentials")

        guard let data = runTool(
            at: "/usr/bin/security",
            arguments: ["find-generic-password", "-s", claudeCodeService, "-w"],
            timeout: 5
        ) else {
            log.error("readClaudeCode: read failed")
            return nil
        }

        guard let credentials = ClaudeCredentials(jsonData: data) else {
            log.error("readClaudeCode: entry found but token missing or invalid")
            return nil
        }

        log.notice("readClaudeCode: success (tier: \(credentials.subscriptionType ?? "unknown", privacy: .public))")
        return credentials
    }

    /// Runs a tool and returns its stdout, or nil when it cannot start, exits non-zero or runs past `timeout`.
    static func runTool(at path: String, arguments: [String], timeout: TimeInterval) -> Data? {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: path)
        process.arguments = arguments
        let output = Pipe()
        process.standardOutput = output
        process.standardError = FileHandle.nullDevice

        let exited = DispatchSemaphore(value: 0)
        process.terminationHandler = { _ in exited.signal() }
        do {
            try process.run()
        } catch {
            log.error("runTool(\(path, privacy: .public)): could not start")
            return nil
        }
        // Drained while the tool runs: it blocks on a full pipe (about 64 KB) and would never exit.
        let drain = PipeDrain(output.fileHandleForReading)

        guard exited.wait(timeout: .now() + timeout) == .success else {
            if process.isRunning { process.terminate() }
            log.error("runTool(\(path, privacy: .public)): timed out")
            return nil
        }
        guard process.terminationStatus == 0 else {
            log.error("runTool(\(path, privacy: .public)): exit status \(process.terminationStatus)")
            return nil
        }
        return drain.data(timeout: 1)
    }
}

private final class PipeDrain: @unchecked Sendable {
    private var collected = Data()
    private let finished = DispatchGroup()

    init(_ handle: FileHandle) {
        finished.enter()
        DispatchQueue.global().async { [self] in
            collected = handle.readDataToEndOfFile()
            finished.leave()
        }
    }

    func data(timeout: TimeInterval) -> Data? {
        finished.wait(timeout: .now() + timeout) == .success ? collected : nil
    }
}

struct ClaudeCredentials {
    let accessToken: String
    let subscriptionType: String?
    let rateLimitTier: String?

    init(
        accessToken: String,
        subscriptionType: String?,
        rateLimitTier: String?
    ) {
        self.accessToken = accessToken
        self.subscriptionType = subscriptionType
        self.rateLimitTier = rateLimitTier
    }

    /// Parse from the Claude Code keychain JSON blob.
    /// Shape: `{"claudeAiOauth": {"accessToken": "...", "subscriptionType": "...", ...}}`
    init?(jsonData: Data) {
        guard let json = try? JSONSerialization.jsonObject(with: jsonData) as? [String: Any],
              let oauth = json["claudeAiOauth"] as? [String: Any],
              let token = oauth["accessToken"] as? String,
              !token.isEmpty else {
            return nil
        }
        self.accessToken = token
        self.subscriptionType = oauth["subscriptionType"] as? String
        self.rateLimitTier = oauth["rateLimitTier"] as? String
    }

    var accountTier: AccountTier {
        let plan: String = switch subscriptionType {
        case "pro": "Pro"
        case "max": "Max"
        case "ultra": "Ultra"
        case "team": "Team"
        case "enterprise": "Enterprise"
        default: "Free"
        }

        if let tier = rateLimitTier,
           let range = tier.range(of: #"\d+x"#, options: .regularExpression) {
            return AccountTier(plan: plan, multiplier: String(tier[range]))
        }
        return AccountTier(plan: plan, multiplier: nil)
    }
}

struct AccountTier: Equatable {
    let plan: String
    let multiplier: String?

    var displayName: String {
        if let multiplier { return "\(plan) \(multiplier)" }
        return plan
    }

    /// Restore from cached displayName (e.g. "Team 5x" → plan: "Team", multiplier: "5x")
    init(displayName: String) {
        let parts = displayName.split(separator: " ", maxSplits: 1)
        self.init(plan: String(parts.first ?? "Free"), multiplier: parts.count > 1 ? String(parts[1]) : nil)
    }

    /// Anthropic renamed Max 5x to Max and Max 20x to Ultra on 30 October 2026, but the
    /// credentials still read `max` with a `max_5x` or `max_20x` tier.
    init(plan: String, multiplier: String?) {
        switch (plan, multiplier) {
        case ("Max", "20x"), ("Ultra", _):
            self.plan = "Ultra"
            self.multiplier = nil
        case ("Max", _):
            self.plan = "Max"
            self.multiplier = nil
        default:
            self.plan = plan
            self.multiplier = multiplier
        }
    }

    static let free = AccountTier(plan: "Free", multiplier: nil)
}
