import Foundation

/// What the records say about one command: the same command line in the same directory.
extension Array where Element == RunRecord {
    /// The latest run of each command, plus anything still going or waiting for you. Keeps the order it was given.
    public var current: [RunRecord] {
        var latest: [String: RunRecord] = [:]
        for r in self { if let k = RunHistory.key(r), latest[k].map({ $0.startedAt < r.startedAt }) ?? true { latest[k] = r } }
        return filter { r in RunHistory.key(r).map { latest[$0]?.id == r.id } ?? true || r.state.isActive || r.needsAttention }
    }
}

public struct RunHistory: Codable, Sendable, Hashable {
    public struct Outcome: Codable, Sendable, Hashable, Identifiable {
        public var id: String
        public var state: RunState
        public var startedAt: Date
        public var seconds: Double
        public var sha: String?
        public var dirty: Bool?
    }
    /// Finished runs, oldest first, at most 20.
    public var outcomes: [Outcome]
    public var passes: Int
    public var failures: Int
    /// Consecutive passes or failures at the end; cancelled and unknown runs say nothing and are skipped.
    public var streakState: RunState?
    public var streak: Int
    public var lastPass: Outcome?
    /// Median of the last 10 successes; nil with fewer than 3.
    public var typicalSeconds: Double?
    /// The same code has both passed and failed.
    public var flaky: Bool
    /// A passing and a failing run of that same code.
    public var flakyRuns: [String]

    public static func key(_ r: RunRecord) -> String? {
        r.kind == .command ? r.directory + "\u{0}" + r.commandLine : nil
    }

    public static func of(_ run: RunRecord, in runs: [RunRecord]) -> RunHistory? {
        guard let key = key(run) else { return nil }
        return build(runs.filter { self.key($0) == key })
    }

    public static func all(in runs: [RunRecord]) -> [String: RunHistory] {
        Dictionary(grouping: runs.filter { $0.kind == .command }, by: { key($0)! }).mapValues(build)
    }

    static func build(_ same: [RunRecord]) -> RunHistory {
        let finished = same.filter { !$0.state.isActive }.sorted { $0.startedAt < $1.startedAt }
        func outcome(_ r: RunRecord) -> Outcome {
            Outcome(id: r.id, state: r.state, startedAt: r.startedAt, seconds: r.elapsed, sha: r.git?.head, dirty: r.git?.dirty)
        }
        let recent = Array(finished.suffix(20))
        let decided = recent.filter { $0.state == .succeeded || $0.state == .failed }
        var streak = 0
        for r in decided.reversed() { if r.state == decided.last?.state { streak += 1 } else { break } }

        let times = finished.filter { $0.state == .succeeded && $0.endedAt != nil }.suffix(10).map(\.elapsed).sorted()
        let typical: Double? = times.count < 3 ? nil : (times[(times.count - 1) / 2] + times[times.count / 2]) / 2

        var seen: [String: [RunState: String]] = [:]
        var evidence: [String] = []
        for r in decided {
            guard let code = r.git?.stateKey else { continue }
            seen[code, default: [:]][r.state] = r.id
            if let pass = seen[code]?[.succeeded], let fail = seen[code]?[.failed] { evidence = [pass, fail] }
        }
        return RunHistory(outcomes: recent.map(outcome), passes: recent.filter { $0.state == .succeeded }.count,
                          failures: recent.filter { $0.state == .failed }.count, streakState: decided.last?.state, streak: streak,
                          lastPass: finished.last { $0.state == .succeeded }.map(outcome), typicalSeconds: typical,
                          flaky: !evidence.isEmpty, flakyRuns: evidence)
    }
}
