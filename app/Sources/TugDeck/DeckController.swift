import Foundation
import TugCore

public struct DeckAction: Codable, Sendable {
    public var action: String
    public var id: String?
    public var confirm: Bool?
    public init(action: String, id: String? = nil, confirm: Bool? = nil) { self.action = action; self.id = id; self.confirm = confirm }
}

public struct DeckReply: Codable, Sendable, Equatable {
    public var ok: Bool
    public var message: String
    public init(_ ok: Bool, _ message: String) { self.ok = ok; self.message = message }
}

/// What a deck may see and do. Not thread safe: call it on one queue.
public struct DeckController {
    public struct Source {
        public var runs: () -> [RunRecord]
        public var settings: () -> TugSettings
        public var catchUp: () -> CatchUp?
        public init(runs: @escaping () -> [RunRecord], settings: @escaping () -> TugSettings, catchUp: @escaping () -> CatchUp? = { nil }) {
            self.runs = runs; self.settings = settings; self.catchUp = catchUp
        }
    }
    /// What only the app can do. Each returns at once.
    public struct Actions {
        public var next: () -> DeckReply
        public var open: (String) -> Void
        public var catchUp: () -> Void
        public var start: (SavedCommand) -> String?
        public var changed: () -> Void
        public init(next: @escaping () -> DeckReply, open: @escaping (String) -> Void, catchUp: @escaping () -> Void,
                    start: @escaping (SavedCommand) -> String?, changed: @escaping () -> Void = {}) {
            self.next = next; self.open = open; self.catchUp = catchUp; self.start = start; self.changed = changed
        }
    }

    let store: TugStore
    let source: Source
    let actions: Actions
    static let maxRuns = 24

    public init(store: TugStore, source: Source, actions: Actions) { self.store = store; self.source = source; self.actions = actions }

    public func state(for audience: DeckAudience, now: Date = Date()) -> DeckState {
        let runs = source.runs(), settings = source.settings()
        let histories = RunHistory.all(in: runs)
        let folders = audience == .lan ? Array(Set(runs.flatMap { [$0.directory, $0.projectPath] } + settings.savedCommands.map(\.directory))) : []
        func clean(_ s: String) -> String { audience == .lan ? DeckText.scrub(s, folders: folders) : s }

        let urgent = runs.byUrgency
        let urgentIDs = Set(urgent.map(\.id))
        let rest = runs.current.filter { !urgentIDs.contains($0.id) } // one key for each command, not one for each run
        let ordered = urgent + rest.filter(\.state.isActive) + rest.filter { !$0.state.isActive }

        let list = ordered.prefix(Self.maxRuns).map { r -> DeckState.Run in
            let answer = (r.pendingInputs ?? []).lazy.compactMap { $0.answerID.flatMap { store.liveAnswer($0, now: now) } }.first
            let request = answer?.message ?? r.inputRequest?.message
            let shown = request.map(clean)
            return DeckState.Run(
                id: r.id, project: r.projectName, title: clean(r.title), state: r.state.rawValue, stateLabel: r.state.label,
                since: r.startedAt.timeIntervalSince1970, elapsed: max(0, (r.endedAt ?? now).timeIntervalSince(r.startedAt)),
                active: r.state.isActive, needsAttention: r.needsAttention,
                typicalSeconds: RunHistory.key(r).flatMap { histories[$0]?.typicalSeconds },
                lastEvent: audience == .local ? r.lastEvent : nil, request: shown, answerID: answer?.id,
                // Never approve something that had to be shortened for this audience.
                canAllow: answer != nil && shown == request, canStop: store.canStop(r), tool: r.toolName)
        }

        let saved = settings.savedCommands.filter(\.isOnDeck).map { c -> DeckState.Saved in
            let last = runs.filter { $0.savedCommandID == c.id }.max { $0.startedAt < $1.startedAt }
            return DeckState.Saved(
                id: c.id, name: clean(c.name), project: settings.projects[ProjectIdentity.identify(c.directory).path]?.label
                    ?? ProjectIdentity.identify(c.directory).name,
                runID: last?.id, state: last?.state.rawValue, since: last?.startedAt.timeIntervalSince1970,
                elapsed: last.map { max(0, ($0.endedAt ?? now).timeIntervalSince($0.startedAt)) },
                typicalSeconds: last.flatMap { RunHistory.key($0) }.flatMap { histories[$0]?.typicalSeconds },
                running: last?.state == .running)
        }

        let h = Headline.of(runs, now: now)
        // The headline's own detail can quote a line of output, so the network only gets the title.
        let detail = audience == .lan ? runs.first { $0.id == h.runID }.map { clean($0.title) } : h.detail
        return DeckState(
            version: TugVersion.string,
            headline: DeckState.Head(kind: h.kind.rawValue, text: h.text, detail: detail, runID: h.runID, count: h.count),
            attention: urgent.count, runs: Array(list), saved: saved,
            catchUp: source.catchUp().map { DeckState.Counts(finished: $0.finished.count, failed: $0.failed.count,
                                                             needsYou: $0.needsYou.count, running: $0.running.count) })
    }

    public func perform(_ a: DeckAction, audience: DeckAudience) -> DeckReply {
        let run = a.id.flatMap { id in source.runs().first { $0.id == id } }
        switch a.action {
        case "next":
            return actions.next()
        case "catchup":
            actions.catchUp()
            return DeckReply(true, "Opened the catch-up on your Mac")
        case "open":
            guard let run else { return DeckReply(false, "No such run") }
            actions.open(run.id)
            return DeckReply(true, "Opened on your Mac")
        case "seen":
            guard let run else { return DeckReply(false, "No such run") }
            store.update(run.id) { $0.acknowledgedAt = Date() }
            actions.changed()
            return DeckReply(true, "Marked as seen")
        case "start":
            guard let c = source.settings().savedCommands.first(where: { $0.id == a.id && $0.isOnDeck }) else {
                return DeckReply(false, "That command is not on the deck")
            }
            return actions.start(c) != nil ? DeckReply(true, "Started \(audience == .lan ? DeckText.scrub(c.name) : c.name)")
                                           : DeckReply(false, "Could not start it; see Sleevetug on your Mac")
        case "stop":
            guard a.confirm == true else { return DeckReply(false, "Stopping needs confirm: true") }
            guard let run, store.canStop(run) else { return DeckReply(false, "That run cannot be stopped") }
            let store = store, by = audience == .lan ? "a paired device" : "the deck"
            DispatchQueue.global().async { try? store.stop(run.id, by: by) }
            return DeckReply(true, "Stopping")
        case "allow", "deny":
            let allow = a.action == "allow"
            guard let id = a.id, let request = store.liveAnswer(id) else { return DeckReply(false, "That request is no longer waiting") }
            if allow && audience == .lan && DeckText.scrub(request.message) != request.message {
                return DeckReply(false, "Approve this one on your Mac: it names a full path")
            }
            guard store.answer(id, allow: allow, by: audience == .lan ? "a paired device" : "the deck") else {
                return DeckReply(false, "That request is no longer waiting")
            }
            actions.changed()
            return DeckReply(true, "Sent. If you already answered in the terminal, that answer stands.")
        default:
            return DeckReply(false, "Unknown action")
        }
    }
}
