import CryptoKit
import Foundation

/// `tug signal`: any tool can report a state. The record always says who reported it.
public enum ToolSignal: String, CaseIterable, Sendable {
    case working, needs, turn, done, fail, end

    var state: RunState {
        switch self {
        case .working: return .running
        case .needs: return .needsInput
        case .turn: return .yourTurn
        case .done: return .succeeded
        case .fail: return .failed
        case .end: return .ended
        }
    }
}

public struct SignalReport: Sendable {
    public var signal: ToolSignal
    public var tool: String
    public var session: String?
    public var directory: String
    public var label: String?
    public var message: String
    public var context: ReturnContext
    public init(signal: ToolSignal, tool: String, session: String? = nil, directory: String, label: String? = nil,
                message: String = "", context: ReturnContext = ReturnContext()) {
        self.signal = signal; self.tool = tool; self.session = session; self.directory = directory
        self.label = label; self.message = message; self.context = context
    }
}

extension TugStore {
    /// Returns nil when there was nothing to end.
    @discardableResult
    public func report(_ s: SignalReport) throws -> RunRecord? {
        let tool = String(s.tool.trimmingCharacters(in: .whitespacesAndNewlines).prefix(40))
        guard !tool.isEmpty else { throw TugError.message("A signal needs --tool \"Name\".") }
        let directory = URL(fileURLWithPath: s.directory).standardizedFileURL.path
        let message = String(Redactor.redact(s.message.replacingOccurrences(of: "\n", with: " ")).prefix(300))
        let id: String
        if let session = s.session {
            let digest = SHA256.hash(data: Data("\(tool)\u{0}\(session)".utf8))
            id = "signal-" + digest.prefix(10).map { String(format: "%02x", $0) }.joined()
        } else {
            // Without a session, one open record per tool and folder; a finished one is left as it is.
            id = loadAll().first { $0.toolName == tool && $0.sessionID == nil && $0.directory == directory && $0.state.isActive }?.id
                ?? RunRecord.newID()
        }
        let now = Date()
        var event: RunEvent?
        let record = try upsert(id, create: {
            if s.signal == .end { return nil }
            let p = ProjectIdentity.identify(directory)
            var r = RunRecord(id: id, kind: .agent, directory: directory, projectPath: p.path,
                              projectName: loadSettings().projects[p.path]?.label ?? p.name, commandLine: "\(tool) signal", startedAt: now)
            r.toolName = tool; r.sessionID = s.session; r.context = s.context
            return r
        }) { r, isNew in
            let over = !r.state.isActive
            if s.signal == .end && over { return false }
            // A session that starts working again is a new piece of work.
            if !isNew && over { r.startedAt = now; r.errorLines = []; r.label = s.label }
            let state = s.signal.state
            if r.state != state || s.signal == .needs { r.stateChangedAt = now }
            r.state = state
            r.endedAt = state.isActive ? nil : now
            r.pendingInputs = nil; r.inputRequest = nil
            if s.signal == .needs {
                r.inputRequest = InputRequest(kind: .question, message: message.isEmpty ? "Needs your attention" : message, requestedAt: now)
                r.pendingInputs = [r.inputRequest!]
            }
            if let label = s.label { r.label = label }
            else if r.label == nil && s.signal == .working && !message.isEmpty { r.label = String(message.prefix(80)) }
            if s.signal == .fail && !message.isEmpty { r.errorLines = [OutputLine(number: 1, text: message)] }
            r.lastEvent = message.isEmpty ? r.resultDescription : message
            r.lastEventAt = now
            let kind: RunEvent.Kind = s.signal == .needs ? .needsInput : s.signal == .fail ? .error : s.signal == .working ? .note
                : s.signal == .turn ? .turnFinished : .exited
            event = RunEvent(kind: kind, message: "\(tool): \(r.lastEvent)", time: now)
            return true
        }
        if let event, let record { append(event, to: record.id) }
        return record
    }

    /// A tool that goes silent for a day has not told us how things ended.
    func expireSignal(_ record: RunRecord, now: Date = Date()) -> RunRecord {
        guard now.timeIntervalSince(record.lastEventAt) > 86400 else { return record }
        return update(record.id) { r in
            guard r.state.isActive else { return }
            r.state = r.state == .yourTurn ? .ended : .unknown
            r.lastEvent = "No signal for a day"; r.stateChangedAt = now; r.endedAt = now; r.inputRequest = nil; r.pendingInputs = nil
        } ?? record
    }
}
