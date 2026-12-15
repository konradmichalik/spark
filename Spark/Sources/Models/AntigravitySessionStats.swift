import Foundation

/// Local Antigravity CLI (`agy`) usage, read from the per-conversation transcripts at
/// `<root>/brain/<conversation-id>/.system_generated/logs/transcript_full.jsonl`.
///
/// One JSON object per step. Only `PLANNER_RESPONSE` steps carry `input_tokens`,
/// `cache_read_tokens` and `output_tokens`, and those are the step's own counts, not running
/// totals. `input_tokens` excludes the cached part. Older `agy` versions write no token fields:
/// such a conversation is absent from the stats instead of showing as zero. The compact
/// `transcript.jsonl` and the `chunks/` copies repeat the same steps and are not read.
///
/// The format is undocumented and the CLI is closed source, so every line that does not decode
/// is skipped.
struct AntigravitySessionStats: Equatable, Sendable {
    var sessionCount = 0
    var messageCount = 0
    var inputTokens = 0
    var cachedInputTokens = 0
    var outputTokens = 0
    var modelTokenTotals: [String: ModelTokenTotals] = [:]
    var modelTokens: [String: Int] { modelTokenTotals.mapValues(\.real) }
    /// Fresh tokens per day key (`TranscriptCache.dayKey(for:)`).
    var dayTokens: [String: Int] = [:]
    /// Transcript files found at all, regardless of period. Zero means Antigravity never ran locally.
    var fileCount = 0
    /// Per conversation id, only conversations with token activity in the period.
    var sessions: [String: AntigravitySessionTotals] = [:]

    var totalTokens: Int { inputTokens + cachedInputTokens + outputTokens }

    /// Fresh tokens without the cached input, counted like Claude's and Codex's headline figure.
    var realTokens: Int { inputTokens + outputTokens }

    var activeDayCount: Int { dayTokens.values.filter { $0 > 0 }.count }

    func topSessions(limit: Int) -> [SessionUsage] {
        sessions
            .filter { $0.value.tokens > 0 }
            .sorted { $0.value.tokens != $1.value.tokens ? $0.value.tokens > $1.value.tokens : $0.key < $1.key }
            .prefix(limit)
            .map { id, session in
                SessionUsage(
                    id: id,
                    displayName: String(id.prefix(8)),
                    tokens: session.tokens,
                    start: session.first,
                    duration: session.duration
                )
            }
    }

    /// `until` bounds a past period, so it does not also pick up what came after it.
    static func parse(directory: URL, since: Date?, until: Date? = nil) -> AntigravitySessionStats {
        var result = AntigravitySessionStats()
        for file in transcriptFiles(in: directory) {
            if Task.isCancelled { break }
            result.fileCount += 1
            if let since, let modified = CodexSessionStats.modificationDate(of: file), modified < since { continue }
            guard let content = try? String(contentsOf: file, encoding: .utf8) else { continue }
            let conversation = file.deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
                .lastPathComponent
            result.add(parseFile(content: content, since: since, until: until, conversation: conversation))
        }
        return result
    }

    static func parseFile(content: String, since: Date?, until: Date? = nil, conversation: String) -> AntigravitySessionStats {
        var accumulator = TranscriptAccumulator(since: since, until: until)
        content.enumerateLines { line, _ in accumulator.consume(line) }
        return accumulator.finish(conversation: conversation)
    }

    /// Whether any transcript carries a token count. Older `agy` versions write none, so the files
    /// alone do not make Antigravity usable. Stops at the first match.
    static func hasTokenData(in directory: URL) -> Bool {
        let marker = Data("\"output_tokens\"".utf8)
        return transcriptFiles(in: directory).contains { file in
            // Mapped, so a large transcript is searched without being copied into a string.
            guard let data = try? Data(contentsOf: file, options: .mappedIfSafe) else { return false }
            return data.range(of: marker) != nil
        }
    }

    static func transcriptFiles(in directory: URL) -> [URL] {
        let brain = directory.appendingPathComponent("brain", isDirectory: true)
        let conversations = (try? FileManager.default.contentsOfDirectory(
            at: brain, includingPropertiesForKeys: nil, options: [.skipsHiddenFiles]
        )) ?? []
        return conversations
            .map { $0.appendingPathComponent(".system_generated/logs/transcript_full.jsonl") }
            .filter { FileManager.default.fileExists(atPath: $0.path) }
    }

    private mutating func add(_ other: AntigravitySessionStats) {
        sessionCount += other.sessionCount
        messageCount += other.messageCount
        inputTokens += other.inputTokens
        cachedInputTokens += other.cachedInputTokens
        outputTokens += other.outputTokens
        for (model, totals) in other.modelTokenTotals {
            modelTokenTotals[model, default: ModelTokenTotals()].merge(totals)
        }
        dayTokens.merge(other.dayTokens, uniquingKeysWith: +)
        sessions.merge(other.sessions) { $0.merged(with: $1) }
    }
}

/// One conversation's token activity inside the parsed period.
struct AntigravitySessionTotals: Equatable, Sendable {
    var first: Date?
    var last: Date?
    /// Fresh input and output, like `AntigravitySessionStats.realTokens`.
    var tokens = 0

    var duration: TimeInterval? {
        guard let first, let last else { return nil }
        return last.timeIntervalSince(first)
    }

    func merged(with other: AntigravitySessionTotals) -> AntigravitySessionTotals {
        AntigravitySessionTotals(
            first: [first, other.first].compactMap { $0 }.min(),
            last: [last, other.last].compactMap { $0 }.max(),
            tokens: tokens + other.tokens
        )
    }
}

/// Walks one transcript line by line. A step index is counted once, so a repeated line adds nothing.
private struct TranscriptAccumulator {
    let since: Date?
    let until: Date?
    private let decoder = JSONDecoder()
    private var seenSteps = Set<Int>()
    private var stats = AntigravitySessionStats()
    private var session = AntigravitySessionTotals()
    private var userDates: [Date?] = []

    init(since: Date?, until: Date?) {
        self.since = since
        self.until = until
    }

    mutating func consume(_ line: String) {
        guard line.contains("\"step_index\""),
              let step = try? decoder.decode(TranscriptStep.self, from: Data(line.utf8)) else { return }
        let isUserInput = step.type == "USER_INPUT"
        let date = step.createdAt.flatMap(CodexSessionStats.parseDate)
        // Only a step that counts claims its index, so a bare line for the same step cannot hide the one with tokens.
        guard isUserInput || step.hasTokens, isInPeriod(date), seenSteps.insert(step.stepIndex).inserted else { return }

        if isUserInput {
            userDates.append(date)
        } else {
            countTokens(of: step, at: date)
        }
    }

    /// A conversation without a token step is not a session here, and neither are its messages.
    func finish(conversation: String) -> AntigravitySessionStats {
        guard stats.sessionCount > 0 else { return stats }
        var result = stats
        var totals = session
        for date in userDates {
            result.messageCount += 1
            extend(&totals, to: date)
        }
        result.sessions[conversation] = totals
        return result
    }

    private mutating func countTokens(of step: TranscriptStep, at date: Date?) {
        let input = step.inputTokens ?? 0
        let cached = step.cacheReadTokens ?? 0
        let output = step.outputTokens ?? 0
        stats.inputTokens += input
        stats.cachedInputTokens += cached
        stats.outputTokens += output
        stats.modelTokenTotals[step.model ?? "unknown", default: ModelTokenTotals()]
            .merge(ModelTokenTotals(input: input, output: output, cacheRead: cached))
        if let date {
            stats.dayTokens[TranscriptCache.dayKey(for: date), default: 0] += input + output
        }
        session.tokens += input + output
        extend(&session, to: date)
        stats.sessionCount = 1
    }

    private func extend(_ totals: inout AntigravitySessionTotals, to date: Date?) {
        guard let date else { return }
        totals.first = min(totals.first ?? date, date)
        totals.last = max(totals.last ?? date, date)
    }

    /// Lines without a parsable timestamp only count when there is no cutoff.
    private func isInPeriod(_ date: Date?) -> Bool {
        guard since != nil || until != nil else { return true }
        guard let date else { return false }
        if let since, date < since { return false }
        if let until, date >= until { return false }
        return true
    }
}

private struct TranscriptStep: Decodable {
    let stepIndex: Int
    let type: String?
    let createdAt: String?
    let model: String?
    let inputTokens: Int?
    let cacheReadTokens: Int?
    let outputTokens: Int?

    var hasTokens: Bool { inputTokens != nil || cacheReadTokens != nil || outputTokens != nil }

    enum CodingKeys: String, CodingKey {
        case stepIndex = "step_index"
        case type
        case createdAt = "created_at"
        case model
        case inputTokens = "input_tokens"
        case cacheReadTokens = "cache_read_tokens"
        case outputTokens = "output_tokens"
    }
}
