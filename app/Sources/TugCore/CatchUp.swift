import Foundation

/// What happened between leaving and coming back, read from the records.
public struct CatchUp: Codable, Sendable, Hashable {
    public struct Item: Codable, Sendable, Hashable, Identifiable {
        public var id: String
        public var project: String
        public var title: String
        public var state: RunState
        public var at: Date
        public var message: String
        /// Only for requests still waiting.
        public var waitingSeconds: Double?
        public var toolName: String?
        /// How often this command ran in that time, when more than once. The line shows how it ended last.
        public var times: Int?
    }
    public var from: Date
    public var to: Date
    public var finished: [Item]
    public var failed: [Item]
    /// Waiting now, however long ago they asked.
    public var needsYou: [Item]
    public var running: [Item]

    /// Running work alone is not news.
    public var isEmpty: Bool { finished.isEmpty && failed.isEmpty && needsYou.isEmpty }

    public static func build(_ runs: [RunRecord], from: Date, to: Date, now: Date = Date()) -> CatchUp {
        func item(_ r: RunRecord, waiting: Double? = nil) -> Item {
            // A tool's own words are its last event; keep them next to who said it.
            let result = r.toolName != nil && r.lastEvent != r.resultDescription ? "\(r.resultDescription): \(r.lastEvent)" : r.resultDescription
            return Item(id: r.id, project: r.projectName, title: r.title, state: r.state, at: r.stateChangedAt,
                 message: r.state == .needsInput ? (r.inputRequest?.message ?? r.lastEvent) : result,
                 waitingSeconds: waiting, toolName: r.toolName)
        }
        var times: [String: Int] = [:]
        let changed = runs.filter { $0.stateChangedAt > from && $0.stateChangedAt <= to }.sorted { $0.stateChangedAt > $1.stateChangedAt }.filter { r in
            // Ten runs of one command are one line: what matters is where it ended up.
            guard !r.state.isActive || r.state == .yourTurn, let key = RunHistory.key(r) else { return true }
            times[key, default: 0] += 1
            return times[key] == 1
        }
        func folded(_ r: RunRecord) -> Item {
            var i = item(r)
            if let n = RunHistory.key(r).flatMap({ times[$0] }), n > 1 { i.times = n }
            return i
        }
        return CatchUp(
            from: from, to: to,
            finished: changed.filter { [.succeeded, .cancelled, .ended, .yourTurn, .unknown].contains($0.state) }.map(folded),
            failed: changed.filter { $0.state == .failed }.map(folded),
            needsYou: runs.filter { $0.state == .needsInput }
                .map { item($0, waiting: max(0, now.timeIntervalSince($0.inputRequest?.requestedAt ?? $0.stateChangedAt))) }
                .sorted { ($0.waitingSeconds ?? 0) > ($1.waitingSeconds ?? 0) },
            running: runs.filter { $0.state == .running }.map { item($0) })
    }
}

public struct AwayWindow: Codable, Sendable, Hashable {
    public var from: Date
    public var to: Date
    public init(from: Date, to: Date) { self.from = from; self.to = to }
}

/// Away means locked, display asleep, or no input for a while. Fed by the app; pure, so it can be tested.
public struct AwayTracker: Sendable {
    public private(set) var awaySince: Date?
    private var lastSeen: Date?
    /// Shorter absences are not worth a digest.
    static let minimum: TimeInterval = 60

    public init() {}

    /// Returns the window when the user has just come back.
    public mutating func observe(now: Date = Date(), locked: Bool, asleep: Bool, idle: TimeInterval, threshold: TimeInterval) -> AwayWindow? {
        defer { lastSeen = now }
        // Nothing observed for a long stretch means the Mac was asleep.
        if awaySince == nil, let lastSeen, now.timeIntervalSince(lastSeen) >= max(threshold, Self.minimum) { awaySince = lastSeen }
        if locked || asleep || idle >= threshold {
            if awaySince == nil { awaySince = now.addingTimeInterval(-idle) }
            return nil
        }
        guard let since = awaySince else { return nil }
        awaySince = nil
        return now.timeIntervalSince(since) >= Self.minimum ? AwayWindow(from: since, to: now) : nil
    }
}

extension TugStore {
    var awayURL: URL { root.appendingPathComponent("away.json") }

    /// The last time the app saw you come back, for `tug away`.
    public func lastAway() -> AwayWindow? {
        (try? Data(contentsOf: awayURL)).flatMap { try? TugJSON.decoder().decode(AwayWindow.self, from: $0) }
    }

    public func saveAway(_ w: AwayWindow) {
        guard (try? prepare()) != nil, let d = try? TugJSON.encoder().encode(w) else { return }
        try? FileIO.writeAtomically(d, to: awayURL)
    }
}
