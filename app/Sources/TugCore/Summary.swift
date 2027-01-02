import Foundation

/// The single fact shown in the menu bar, on the deck and in `tug next`.
public struct Headline: Hashable, Sendable {
    public enum Kind: String, Hashable, Sendable { case needsInput, failed, yourTurn, unknown, running, succeeded, idle }
    public var kind: Kind
    public var text: String
    public var detail: String?
    public var runID: String?
    public var count: Int

    public static func of(_ runs: [RunRecord], now: Date = Date()) -> Headline {
        let attention = runs.byUrgency
        if let top = attention.first {
            let same = attention.filter { $0.state == top.state }.count
            let kind: Kind = switch top.state {
            case .needsInput: .needsInput
            case .failed: .failed
            case .yourTurn: .yourTurn
            default: .unknown
            }
            let one = switch kind {
            case .needsInput: "\(top.projectName) needs you"
            case .failed: "\(top.projectName) failed"
            case .yourTurn: "Your turn in \(top.projectName)"
            default: "\(top.projectName): outcome unknown"
            }
            let many = switch kind {
            case .needsInput: "\(same) runs need you"
            case .failed: "\(same) runs failed"
            case .yourTurn: "\(same) agents finished a turn"
            default: "\(same) outcomes unknown"
            }
            return Headline(kind: kind, text: same > 1 ? many : one,
                            detail: top.state == .failed ? "\(top.title): \(top.resultDescription)" : top.resultDescription, runID: top.id, count: same)
        }
        let running = runs.filter { $0.state == .running }
        if let first = running.first {
            return Headline(kind: .running, text: running.count == 1 ? "\(first.projectName) is running" : "\(running.count) running",
                            detail: first.title, runID: first.id, count: running.count)
        }
        if let last = runs.first(where: { $0.state == .succeeded && now.timeIntervalSince($0.endedAt ?? .distantPast) < 600 }) {
            return Headline(kind: .succeeded, text: "\(last.projectName) succeeded", detail: last.title, runID: last.id, count: 1)
        }
        return Headline(kind: .idle, text: "Nothing running", detail: nil, runID: nil, count: 0)
    }
}

extension Array where Element == RunRecord {
    /// Runs that want you, most urgent first: needs you, failed, your turn, unknown; newest first within each.
    public var byUrgency: [RunRecord] {
        filter(\.needsAttention).sorted { ($0.attentionRank, $1.stateChangedAt) < ($1.attentionRank, $0.stateChangedAt) }
    }
}
