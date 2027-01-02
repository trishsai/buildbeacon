import Foundation

/// An approval request whose hook is waiting for an answer from the app.
public struct AnswerRequest: Codable, Sendable, Hashable, Identifiable {
    public var id: String
    public var runID: String
    public var provider: AgentProvider
    public var tool: String?
    /// Everything the agent asked to do, redacted. Longer requests are not answerable from the app.
    public var message: String
    public var createdAt: Date
    public var expiresAt: Date
    public var hook: ProcessIdentity

    public static let maxMessage = 500
}

struct AnswerDecision: Codable, Sendable {
    var id: String
    var allow: Bool
    var by: String
}

extension TugStore {
    var answersURL: URL { root.appendingPathComponent("answers", isDirectory: true) }
    private func requestURL(_ id: String) -> URL { answersURL.appendingPathComponent("\(id).request.json") }
    private func decisionURL(_ id: String) -> URL { answersURL.appendingPathComponent("\(id).decision.json") }

    func createAnswerRequest(_ r: AnswerRequest) throws {
        try prepare()
        try FileIO.makePrivateDirectory(answersURL)
        try FileIO.writeAtomically(try TugJSON.encoder().encode(r), to: requestURL(r.id))
    }

    func removeAnswer(_ id: String) {
        guard Self.isValid(id) else { return }
        unlink(requestURL(id).path); unlink(decisionURL(id).path)
    }

    /// Only while it can still be delivered: unexpired, undecided, and its hook process alive.
    public func liveAnswer(_ id: String, now: Date = Date()) -> AnswerRequest? {
        guard Self.isValid(id), let d = try? Data(contentsOf: requestURL(id)),
              let r = try? TugJSON.decoder().decode(AnswerRequest.self, from: d), r.id == id,
              r.expiresAt > now, !FileManager.default.fileExists(atPath: decisionURL(id).path), ProcessTree.isAlive(r.hook) else { return nil }
        return r
    }

    /// Allow once or deny. A request can be answered exactly once.
    @discardableResult
    public func answer(_ id: String, allow: Bool, by: String) -> Bool {
        guard liveAnswer(id) != nil, let d = try? TugJSON.encoder().encode(AnswerDecision(id: id, allow: allow, by: by)) else { return false }
        let tmp = answersURL.appendingPathComponent(".tmp-\(UUID().uuidString)")
        guard (try? FileIO.writeAtomically(d, to: tmp)) != nil else { return false }
        defer { unlink(tmp.path) }
        return link(tmp.path, decisionURL(id).path) == 0   // fails if already decided
    }

    func decision(_ id: String) -> AnswerDecision? {
        (try? Data(contentsOf: decisionURL(id))).flatMap { try? TugJSON.decoder().decode(AnswerDecision.self, from: $0) }
    }
}

/// The running app, so a hook never waits for an app that is not there.
public enum AppPresence {
    private static func url(_ store: TugStore) -> URL { store.root.appendingPathComponent("app.json") }

    public static func announce(_ store: TugStore) {
        guard (try? store.prepare()) != nil, let me = ProcessTree.identity(of: getpid()),
              let d = try? TugJSON.encoder().encode(me) else { return }
        try? FileIO.writeAtomically(d, to: url(store))
    }

    public static func withdraw(_ store: TugStore) {
        guard let d = try? Data(contentsOf: url(store)), let p = try? TugJSON.decoder().decode(ProcessIdentity.self, from: d),
              p.pid == getpid() else { return }
        unlink(url(store).path)
    }

    public static func isRunning(_ store: TugStore) -> Bool {
        guard let d = try? Data(contentsOf: url(store)), let p = try? TugJSON.decoder().decode(ProcessIdentity.self, from: d) else { return false }
        return ProcessTree.isAlive(p)
    }
}

private var answerInterrupted: sig_atomic_t = 0

/// Runs inside the hook process.
public enum AnswerBroker {
    /// Blocks until the app answers, the request is settled elsewhere, or time runs out.
    /// Returns the hook output to print, or nil to stay silent so the agent's own prompt decides.
    public static func wait(_ request: AnswerRequest, store: TugStore) -> String? {
        answerInterrupted = 0
        let handler: @convention(c) (Int32) -> Void = { _ in answerInterrupted = 1 }
        let previous = [SIGTERM, SIGINT, SIGHUP].map { ($0, signal($0, handler)) }
        defer { previous.forEach { _ = signal($0.0, $0.1) }; store.removeAnswer(request.id) }

        var tick = 0
        while Date() < request.expiresAt && answerInterrupted == 0 {
            if let d = store.decision(request.id), d.id == request.id {
                settle(request, store: store, decision: d)
                return output(d.allow)
            }
            tick += 1
            // Answered in the terminal, turn interrupted, or app gone.
            if tick % 5 == 0, !(store.load(request.runID)?.pendingInputs ?? []).contains(where: { $0.answerID == request.id }) { return nil }
            if tick % 20 == 0 && !AppPresence.isRunning(store) { break }
            usleep(100_000)
        }
        store.update(request.runID) { r in
            r.pendingInputs = r.pendingInputs?.map { p in
                var p = p
                if p.answerID == request.id { p.answerID = nil; p.answerBy = nil }
                return p
            }
            r.inputRequest = r.pendingInputs?.first
        }
        return nil
    }

    private static func settle(_ request: AnswerRequest, store: TugStore, decision: AnswerDecision) {
        let message = "\(decision.allow ? "Allow once" : "Deny") sent from \(decision.by)"
        var changed = false
        store.update(request.runID) { r in
            var pending = r.pendingInputs ?? []
            let before = pending.count
            pending.removeAll { $0.answerID == request.id }
            guard pending.count != before else { return }
            changed = true
            r.pendingInputs = pending.isEmpty ? nil : pending
            r.inputRequest = pending.first
            if pending.isEmpty { r.state = .running; r.stateChangedAt = Date() }
            r.lastEvent = message; r.lastEventAt = Date()
        }
        if changed { store.append(RunEvent(kind: .inputResolved, message: message), to: request.runID) }
    }

    static func output(_ allow: Bool) -> String {
        var decision: [String: Any] = ["behavior": allow ? "allow" : "deny"]
        if !allow { decision["message"] = "Denied from Sleevetug" }
        let j: [String: Any] = ["hookSpecificOutput": ["hookEventName": "PermissionRequest", "decision": decision]]
        return String(decoding: (try? JSONSerialization.data(withJSONObject: j, options: [.sortedKeys])) ?? Data(), as: UTF8.self)
    }
}
