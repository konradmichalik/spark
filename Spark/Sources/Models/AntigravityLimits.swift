import Foundation

/// Why the plan limits of Antigravity are not shown. Each case reads as one short line, never as a number.
enum AntigravityLimitsFailure: Error, Equatable, Sendable {
    case notInstalled
    case unsupportedVersion
    case signInNeeded
    case noQuota
    case timedOut
    case unreadable

    var message: String {
        switch self {
        case .notInstalled: "The Antigravity CLI (agy) was not found."
        case .unsupportedVersion: "Update the Antigravity CLI to 1.5.22 or later to read its limits."
        case .signInNeeded: "Sign in with agy to read the limits."
        case .noQuota: "Antigravity reports no quota for this account."
        case .timedOut: "The Antigravity CLI did not answer in time."
        case .unreadable: "Spark could not read the Antigravity CLI's answer."
        }
    }
}

/// The reply of `agy usage --output-format json`, normalized onto Spark's `UsageData` so the rows and
/// rings of the other providers render it unchanged. The format is undocumented: anything that does not
/// look like a usage reply is `nil`, never a guessed number.
private let sessionSeconds = 5 * 3600
private let weeklySeconds = 7 * 86_400

struct AntigravityLimits: Sendable {
    let usageData: UsageData
    let sessionWindow: TimeInterval?
    /// Windows beside the session and the week, and every group but the most used one of a window.
    let additionalLimits: [CodexNamedLimit]

    var maxUtilization: Double {
        additionalLimits.map(\.bucket.utilization).reduce(usageData.maxUtilization, max)
    }

    static func parse(stdout: String, now: Date = Date()) -> AntigravityLimits? {
        for line in stdout.split(whereSeparator: \.isNewline) {
            let text = line.trimmingCharacters(in: .whitespaces)
            guard text.hasPrefix("{"), let data = text.data(using: .utf8),
                  let envelope = try? JSONDecoder().decode(Envelope.self, from: data),
                  envelope.status == "SUCCESS", envelope.command?.name == "usage",
                  let groups = envelope.command?.data?.groups else { continue }
            let entries = groups.flatMap { group in
                (group.buckets ?? []).compactMap { Entry(group: group.name ?? "", raw: $0) }
            }
            if !groups.isEmpty, entries.isEmpty { return nil }
            return AntigravityLimits(entries: entries, now: now)
        }
        return nil
    }

    private init(entries: [Entry], now: Date) {
        let session = Self.mostUsed(entries, seconds: sessionSeconds)
        let weekly = Self.mostUsed(entries, seconds: weeklySeconds)
        var additional: [CodexNamedLimit] = []
        for entry in entries where entry.id != session?.id && entry.id != weekly?.id {
            additional.append(CodexNamedLimit(
                label: "\(entry.group) · \(entry.windowLabel)", bucket: entry.bucket,
                windowSeconds: entry.windowSeconds, position: additional.count
            ))
        }
        usageData = UsageData(session: session?.bucket, weekly: weekly?.bucket, lastUpdated: now)
        sessionWindow = session.map { TimeInterval($0.windowSeconds) }
        additionalLimits = additional
    }

    private static func mostUsed(_ entries: [Entry], seconds: Int) -> Entry? {
        entries.filter { $0.windowSeconds == seconds }.max { $0.bucket.utilization < $1.bucket.utilization }
    }
}

private struct Entry {
    let id: String
    let group: String
    let windowSeconds: Int
    let windowLabel: String
    let bucket: UsageBucket

    /// A bucket without an id or a remaining share is dropped, and so is an unmetered one.
    init?(group: String, raw: RawBucket) {
        guard let id = raw.id, let remaining = raw.remainingFraction, remaining.isFinite, raw.disabled != true else { return nil }
        self.id = "\(group)/\(id)"
        self.group = group
        switch raw.window {
        case "5h": (windowSeconds, windowLabel) = (sessionSeconds, "5h")
        case "weekly": (windowSeconds, windowLabel) = (weeklySeconds, "Weekly")
        default: (windowSeconds, windowLabel) = (0, raw.name ?? raw.window ?? "Limit")
        }
        bucket = UsageBucket(
            utilization: min(100, max(0, (1 - remaining) * 100)),
            resetsAt: Self.scheduledReset(raw.resetTime)
        )
    }

    /// The CLI sends a 1970 timestamp for a window with no reset scheduled.
    private static func scheduledReset(_ text: String?) -> String? {
        guard let text, let date = ISO8601DateFormatter().date(from: text), date.timeIntervalSince1970 > 0 else { return nil }
        return text
    }
}

private struct Envelope: Decodable {
    let status: String?
    let command: Command?

    struct Command: Decodable {
        let name: String?
        let data: Payload?
    }

    struct Payload: Decodable {
        let groups: [RawGroup]?
    }
}

private struct RawGroup: Decodable {
    let name: String?
    let buckets: [RawBucket]?
}

private struct RawBucket: Decodable {
    let id: String?
    let name: String?
    let window: String?
    let remainingFraction: Double?
    let resetTime: String?
    let disabled: Bool?

    enum CodingKeys: String, CodingKey {
        case id, name, window, disabled
        case remainingFraction = "remaining_fraction"
        case resetTime = "reset_time"
    }
}
