import Foundation

/// What fits at a glance: the most urgent thing, in words. The Live Activity and the notch both say this.
/// It carries no prompt or output: it can be read over a shoulder or on a locked screen. The one exception is
/// `ask`, which the app adds for the island's expanded view while an agent waits.
public struct Brief: Codable, Hashable, Sendable {
    public var state: RunState
    /// Two or three words, for beside the camera.
    public var short: String
    public var title: String
    public var detail: String
    /// What else is going on, if anything.
    public var also: String?
    /// When a single running run started, so a clock can count from it.
    public var since: Date?
    /// Set when exactly one run is meant.
    public var runID: String?
    /// What an agent is waiting to be told, for the island to show and answer. `of` never sets it.
    public var ask: Ask?

    public struct Ask: Codable, Hashable, Sendable {
        /// Whose request it is; nil when several are waiting and none can be answered here.
        public var who: String?
        /// The one-time token Allow once and Deny carry. nil when the request can't be answered there.
        public var token: String?
        /// All of what was asked; nil when the island can't show all of it.
        public var text: String?
        /// False for a moment after the request appears, so a click already on its way doesn't allow it.
        public var armed: Bool
        public init(who: String? = nil, token: String? = nil, text: String? = nil, armed: Bool = false) {
            (self.who, self.token, self.text, self.armed) = (who, token, text, armed)
        }
    }

    public init(state: RunState, short: String, title: String, detail: String, also: String? = nil, since: Date? = nil, runID: String? = nil) {
        (self.state, self.short, self.title, self.detail, self.also, self.since, self.runID) = (state, short, title, detail, also, since, runID)
    }

    /// Where a click should land.
    public var url: URL { URL(string: runID.map { "sleevetug://run/\($0)" } ?? "sleevetug://panel")! }

    /// nil when there is nothing to say.
    /// `attentionFor` drops failures and finished turns older than that, for surfaces that should not linger;
    /// a question still waiting for an answer is never dropped.
    public static func of(_ runs: [RunRecord], now: Date = Date(), attentionFor: TimeInterval? = nil,
                          name: (RunRecord) -> String = { $0.projectName }) -> Brief? {
        let wanting = runs.byUrgency.filter { r in
            guard let attentionFor, r.state != .needsInput else { return true }
            return now.timeIntervalSince(r.stateChangedAt) < attentionFor
        }
        let running = runs.filter { $0.state == .running }
        if let top = wanting.first {
            let same = wanting.filter { $0.state == top.state }
            let n = same.count, who = name(top)
            let words: (short: String, title: String, detail: String)
            switch top.state {
            case .needsInput:
                words = n == 1 ? ("Needs you", "\(who) needs you", "\(top.provider?.displayName ?? top.toolName ?? "A run") is waiting for an answer")
                    : ("\(n) need you", "\(n) runs need you", list(same, name))
            case .failed:
                words = n == 1 ? ("Failed", "\(who) failed", subject(top)) : ("\(n) failed", "\(n) runs failed", list(same, name))
            case .yourTurn:
                words = n == 1 ? ("Your turn", "Your turn in \(who)", "\(top.provider?.displayName ?? top.toolName ?? "The agent") finished its turn")
                    : ("\(n) turns", "\(n) agents finished a turn", list(same, name))
            default:
                words = n == 1 ? ("Unknown", "\(who): outcome unknown", subject(top)) : ("\(n) unknown", "\(n) outcomes unknown", list(same, name))
            }
            let rest = wanting.filter { $0.state != top.state }
            var also: [String] = []
            if !rest.isEmpty { also.append("\(rest.count) more waiting for you") }
            if !running.isEmpty { also.append("\(running.count) running") }
            return Brief(state: top.state, short: words.short, title: words.title, detail: words.detail,
                         also: also.isEmpty ? nil : also.joined(separator: ", "), runID: n == 1 ? top.id : nil)
        }
        guard let first = running.first else { return nil }
        if running.count == 1 {
            return Brief(state: .running, short: "Running", title: "\(name(first)) is running", detail: subject(first), since: first.startedAt, runID: first.id)
        }
        return Brief(state: .running, short: "\(running.count) running", title: "\(running.count) runs going", detail: list(running, name))
    }

    private static func list(_ runs: [RunRecord], _ name: (RunRecord) -> String) -> String {
        var seen: [String] = []
        for r in runs where !seen.contains(name(r)) { seen.append(name(r)) }
        return seen.prefix(3).joined(separator: ", ") + (seen.count > 3 ? " and \(seen.count - 3) more" : "")
    }

    /// A command by its redacted line; an agent by its name, never by its prompt.
    private static func subject(_ r: RunRecord) -> String {
        if r.kind == .agent { return r.provider?.displayName ?? r.toolName ?? "Agent" }
        return String(Redactor.redact(r.title.replacingOccurrences(of: "\n", with: " ")).prefix(80))
    }
}
