import Foundation

/// Reads the plan limits of Antigravity by running the CLI's own `agy usage` command. Spark never
/// reads the CLI's sign-in and never contacts Google: only the CLI can authenticate the request, and
/// it answers on stdout. The command is read-only and spends no tokens, but only from 1.5.22 on: an
/// older version answers `/usage` as a prompt, which is a billed model turn, so the version is checked first.
enum AntigravityUsageClient {
    static let minimumVersion = [1, 5, 22]
    static let timeout: TimeInterval = 30
    static let versionTimeout: TimeInterval = 5
    static let maxOutputBytes = 512 * 1024

    struct Output: Sendable {
        let stdout: String
        let stderr: String
        let status: Int32
        let timedOut: Bool
        let truncated: Bool
    }

    static func fetch(
        homeDirectory: URL = FileManager.default.homeDirectoryForCurrentUser
    ) async -> Result<AntigravityLimits, AntigravityLimitsFailure> {
        guard let executable = findExecutable(homeDirectory: homeDirectory) else { return .failure(.notInstalled) }
        let version = await run(executable, arguments: ["--version"], timeout: versionTimeout)
        guard isSupported(version: version.stdout + version.stderr) else { return .failure(.unsupportedVersion) }
        let output = await run(executable, arguments: ["usage", "--output-format", "json"], timeout: timeout)
        if let limits = AntigravityLimits.parse(stdout: output.stdout) { return .success(limits) }
        return .failure(failure(of: output))
    }

    /// A menu bar app does not inherit the shell's PATH, so the usual install folders come first.
    static func findExecutable(
        homeDirectory: URL, path: String? = ProcessInfo.processInfo.environment["PATH"],
        isExecutable: (String) -> Bool = { FileManager.default.isExecutableFile(atPath: $0) }
    ) -> URL? {
        let usual = [homeDirectory.appendingPathComponent(".local/bin").path, "/opt/homebrew/bin", "/usr/local/bin"]
        let folders = usual + (path?.split(separator: ":").map(String.init) ?? [])
        return folders.map { URL(fileURLWithPath: $0).appendingPathComponent("agy") }.first { isExecutable($0.path) }
    }

    static func isSupported(version output: String) -> Bool {
        guard let range = output.range(of: #"\d+\.\d+\.\d+"#, options: .regularExpression) else { return false }
        let parts = output[range].split(separator: ".").compactMap { Int($0) }
        return !parts.lexicographicallyPrecedes(minimumVersion)
    }

    static func failure(of output: Output) -> AntigravityLimitsFailure {
        if output.timedOut { return .timedOut }
        let text = (output.stdout + "\n" + output.stderr).lowercased()
        if text.contains("no quota summary is available") { return .noQuota }
        if signedOutPhrases.contains(where: text.contains) { return .signInNeeded }
        return .unreadable
    }

    private static let signedOutPhrases = [
        "not logged in", "not signed in", "not authenticated", "unauthenticated", "run agy login", "please sign in",
        "please log in", "no credentials", "authentication required"
    ]

    static func run(_ executable: URL, arguments: [String], timeout: TimeInterval, maxOutput: Int = maxOutputBytes) async -> Output {
        await withCheckedContinuation { continuation in
            let process = Process()
            process.executableURL = executable
            process.arguments = arguments
            // The CLI updates itself in the background otherwise, and that must not happen during a probe.
            process.environment = ProcessInfo.processInfo.environment.merging(["AGY_CLI_DISABLE_AUTO_UPDATE": "true"]) { _, new in new }
            process.standardInput = FileHandle.nullDevice
            let out = Pipe()
            let err = Pipe()
            process.standardOutput = out
            process.standardError = err
            let capture = Capture(maxBytes: maxOutput)
            out.fileHandleForReading.readabilityHandler = { capture.append(stdout: $0.availableData, process: process) }
            err.fileHandleForReading.readabilityHandler = { capture.append(stderr: $0.availableData, process: process) }
            process.terminationHandler = { finished in
                out.fileHandleForReading.readabilityHandler = nil
                err.fileHandleForReading.readabilityHandler = nil
                capture.append(stdout: out.fileHandleForReading.readDataToEndOfFile(), process: finished)
                capture.append(stderr: err.fileHandleForReading.readDataToEndOfFile(), process: finished)
                continuation.resume(returning: capture.output(status: finished.terminationStatus))
            }
            do {
                try process.run()
            } catch {
                continuation.resume(returning: Output(stdout: "", stderr: "", status: -1, timedOut: false, truncated: false))
                return
            }
            DispatchQueue.global().asyncAfter(deadline: .now() + timeout) {
                if process.isRunning {
                    capture.markTimedOut()
                    process.terminate()
                }
            }
        }
    }

    /// Collects the two streams from the readability handlers, which run on other threads.
    private final class Capture: @unchecked Sendable {
        private let lock = NSLock()
        private let maxBytes: Int
        private var stdout = Data()
        private var stderr = Data()
        private var timedOut = false
        private var truncated = false

        init(maxBytes: Int) { self.maxBytes = maxBytes }

        func append(stdout data: Data, process: Process) { append(data, into: \.stdout, process: process) }
        func append(stderr data: Data, process: Process) { append(data, into: \.stderr, process: process) }

        func markTimedOut() { lock.withLock { timedOut = true } }

        private func append(_ data: Data, into keyPath: ReferenceWritableKeyPath<Capture, Data>, process: Process) {
            let overflow = lock.withLock { () -> Bool in
                guard self[keyPath: keyPath].count + data.count <= maxBytes else {
                    truncated = true
                    return true
                }
                self[keyPath: keyPath].append(data)
                return false
            }
            if overflow, process.isRunning { process.terminate() }
        }

        func output(status: Int32) -> Output {
            lock.withLock {
                Output(
                    stdout: String(bytes: stdout, encoding: .utf8) ?? "", stderr: String(bytes: stderr, encoding: .utf8) ?? "",
                    status: status, timedOut: timedOut, truncated: truncated
                )
            }
        }
    }
}
