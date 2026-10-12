import Foundation

public enum TugVersion { public static let string = "0.2.0" }

public enum AgentProvider: String, Codable, Sendable, CaseIterable, Identifiable {
    case claude, codex
    public var id: String { rawValue }
    public var displayName: String { self == .claude ? "Claude Code" : "Codex" }
}

public enum RunKind: String, Codable, Sendable {
    case command
    case agent
}

public enum RunState: String, Codable, Sendable, CaseIterable {
    /// Process alive / agent working on a turn.
    case running
    /// A documented hook said the agent is asking for approval or an answer.
    case needsInput
    /// Agent finished its turn and is idle. NOT a claim that the task succeeded.
    case yourTurn
    /// Command exited 0.
    case succeeded
    /// Command exited non-zero / killed by a signal, or agent turn ended with an API error.
    case failed
    /// Stopped by the user (Sleevetug or Ctrl-C).
    case cancelled
    /// Agent session ended. No success claim.
    case ended
    /// The supervisor / agent process went away without reporting an outcome.
    case unknown

    public var isActive: Bool { self == .running || self == .needsInput || self == .yourTurn }
    public var label: String {
        switch self {
        case .running: return "Running"
        case .needsInput: return "Needs you"
        case .yourTurn: return "Your turn"
        case .succeeded: return "Succeeded"
        case .failed: return "Failed"
        case .cancelled: return "Cancelled"
        case .ended: return "Session ended"
        case .unknown: return "Outcome unknown"
        }
    }
}

public struct InputRequest: Codable, Sendable, Hashable {
    public enum Kind: String, Codable, Sendable { case approval, question, elicitation }
    public var kind: Kind
    public var message: String
    public var tool: String?
    public var toolUseID: String?
    public var requestedAt: Date
    /// Set while a hook is waiting for the app to answer this request.
    public var answerID: String?
    public var answerBy: Date?
    public init(kind: Kind, message: String, tool: String? = nil, toolUseID: String? = nil, requestedAt: Date = Date()) {
        self.kind = kind; self.message = message; self.tool = tool; self.toolUseID = toolUseID; self.requestedAt = requestedAt
    }
}

/// The repository as it was when a command started. Recorded, never inferred.
public struct GitContext: Codable, Sendable, Hashable {
    /// nil before the first commit.
    public var head: String?
    public var branch: String?
    public var dirty: Bool
    /// Paths relative to the repository root, at most 200.
    public var changed: [String]
    public var changedCount: Int
    /// Hash of the uncommitted content. nil when it was too large or slow to read.
    public var dirtyHash: String?
    public init(head: String?, branch: String?, dirty: Bool, changed: [String] = [], changedCount: Int = 0, dirtyHash: String? = nil) {
        self.head = head; self.branch = branch; self.dirty = dirty; self.changed = changed
        self.changedCount = changedCount; self.dirtyHash = dirtyHash
    }
    /// Two runs with the same key ran the same code (ignored files aside).
    public var stateKey: String? { dirty ? dirtyHash : head }
}

/// Stable identity of a process: a PID alone can be reused.
public struct ProcessIdentity: Codable, Sendable, Hashable {
    public var pid: Int32
    /// Kernel start time, microseconds since 1970.
    public var startTime: Int64
    public init(pid: Int32, startTime: Int64) { self.pid = pid; self.startTime = startTime }
}

/// Everything needed to route the user back to where the work is.
public struct ReturnContext: Codable, Sendable, Hashable {
    public var tty: String?
    public var termProgram: String?
    public var termSessionID: String?
    public var itermSessionID: String?
    public var bundleID: String?
    public var tmuxPane: String?
    /// Started by the app with no terminal attached.
    public var headless: Bool
    public init(tty: String? = nil, termProgram: String? = nil, termSessionID: String? = nil, itermSessionID: String? = nil,
                bundleID: String? = nil, tmuxPane: String? = nil, headless: Bool = false) {
        self.tty = tty; self.termProgram = termProgram; self.termSessionID = termSessionID
        self.itermSessionID = itermSessionID; self.bundleID = bundleID; self.tmuxPane = tmuxPane; self.headless = headless
    }
}

/// One line of real output, ANSI-stripped, otherwise unmodified.
public struct OutputLine: Codable, Sendable, Hashable, Identifiable {
    public var number: Int
    public var text: String
    public var id: Int { number }
    public init(number: Int, text: String) { self.number = number; self.text = text }
}

/// A `path:line` reference found in output that exists on disk.
public struct FileRef: Codable, Sendable, Hashable, Identifiable {
    public var path: String
    public var line: Int?
    public var column: Int?
    public var id: String { "\(path):\(line ?? 0):\(column ?? 0)" }
    public init(path: String, line: Int? = nil, column: Int? = nil) { self.path = path; self.line = line; self.column = column }
}

public struct RunRecord: Codable, Sendable, Hashable, Identifiable {
    public var id: String
    public var kind: RunKind
    public var provider: AgentProvider?
    public var sessionID: String?
    /// Git root, else the directory.
    public var projectPath: String
    public var projectName: String
    public var directory: String
    /// Exact argv for commands; empty for agent sessions.
    public var argv: [String]
    /// Exact command as typed/quoted, or e.g. "claude session 1a2b3c4d".
    public var commandLine: String
    /// User label (`--label`, saved command name) if any.
    public var label: String?
    public var startedAt: Date
    public var endedAt: Date?
    public var updatedAt: Date
    public var state: RunState
    public var stateChangedAt: Date
    public var exitCode: Int32?
    public var signal: Int32?
    /// Last meaningful thing that happened (a real output line or hook event).
    public var lastEvent: String
    public var lastEventAt: Date
    public var lastOutputAt: Date?
    /// Error lines picked from real output (commands) or the reported API error (agents).
    public var errorLines: [OutputLine]
    public var relatedFiles: [FileRef]
    public var inputRequest: InputRequest?
    /// All unresolved requests (agents can ask for several at once). `inputRequest` is the oldest.
    public var pendingInputs: [InputRequest]?
    public var context: ReturnContext
    /// Supervising `tug` process (commands).
    public var supervisor: ProcessIdentity?
    /// Child process (commands) or agent process (sessions).
    public var process: ProcessIdentity?
    public var cancelledBy: String?
    public var acknowledgedAt: Date?
    public var savedCommandID: String?
    /// Set when an agent session runs inside a `tug run`.
    public var parentRunID: String?
    public var git: GitContext?
    /// Set when another tool reported this run with `tug signal`.
    public var toolName: String?

    public init(id: String = RunRecord.newID(), kind: RunKind, directory: String, projectPath: String, projectName: String,
                argv: [String] = [], commandLine: String, startedAt: Date = Date(), state: RunState = .running) {
        self.id = id; self.kind = kind; self.directory = directory; self.projectPath = projectPath; self.projectName = projectName
        self.argv = argv; self.commandLine = commandLine; self.startedAt = startedAt; self.updatedAt = startedAt
        self.state = state; self.stateChangedAt = startedAt; self.lastEvent = "Started"; self.lastEventAt = startedAt
        self.errorLines = []; self.relatedFiles = []; self.context = ReturnContext()
    }

    public static func newID(_ date: Date = Date()) -> String {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX"); f.timeZone = TimeZone(identifier: "UTC")
        f.dateFormat = "yyyyMMdd-HHmmss"
        return f.string(from: date) + "-" + UUID().uuidString.prefix(6).lowercased()
    }

    public var title: String { label ?? toolName ?? (kind == .agent ? "\(provider?.displayName ?? "Agent") session" : commandLine) }

    public var elapsed: TimeInterval { max(0, (endedAt ?? Date()).timeIntervalSince(startedAt)) }

    /// Wants the user's eyes and hasn't been acknowledged since the state changed.
    public var needsAttention: Bool {
        switch state {
        case .needsInput, .failed, .yourTurn, .unknown:
            guard let a = acknowledgedAt else { return true }
            return a < stateChangedAt
        default: return false
        }
    }

    /// Lower sorts first.
    public var attentionRank: Int {
        if needsAttention {
            switch state {
            case .needsInput: return 0
            case .failed: return 1
            case .yourTurn: return 2
            default: return 3
            }
        }
        return state.isActive ? 4 : 5
    }

    /// Honest one-sentence description of the result.
    public var resultDescription: String {
        if let tool = toolName {
            switch state {
            case .running: return "Working, reported by \(tool)"
            case .needsInput: return "\(tool) says it needs you: \(inputRequest?.message ?? "")"
            case .yourTurn: return "\(tool) says it is your turn"
            case .succeeded: return "Reported done by \(tool)"
            case .failed: return "Reported failed by \(tool)"
            case .cancelled: return "Reported cancelled by \(tool)"
            case .ended: return "\(tool) reported that it ended"
            case .unknown: return "Outcome unknown: \(tool) stopped reporting"
            }
        }
        switch state {
        case .running: return kind == .agent ? "Working" : "Running"
        case .needsInput: return inputRequest.map { $0.kind == .approval ? "Approval requested: \($0.message)" : "Question for you: \($0.message)" } ?? "Waiting for your input"
        case .yourTurn: return "Turn finished, your move (not verified as successful)"
        case .succeeded: return "Exited 0"
        case .failed:
            if let s = signal { return "Killed by \(SignalName.of(s))" }
            if let c = exitCode { return "Exited \(c)" }
            return lastEvent
        case .cancelled: return "Cancelled" + (cancelledBy.map { " by \($0)" } ?? "")
        case .ended: return "Session ended"
        case .unknown: return "Outcome unknown: no exit was recorded"
        }
    }
}

public enum SignalName {
    public static func of(_ s: Int32) -> String {
        [1: "SIGHUP", 2: "SIGINT", 3: "SIGQUIT", 4: "SIGILL", 6: "SIGABRT", 8: "SIGFPE", 9: "SIGKILL",
         10: "SIGBUS", 11: "SIGSEGV", 13: "SIGPIPE", 14: "SIGALRM", 15: "SIGTERM"][s] ?? "signal \(s)"
    }
}

public struct RunEvent: Codable, Sendable, Hashable, Identifiable {
    public enum Kind: String, Codable, Sendable {
        case started, output, error, needsInput, inputResolved, turnFinished, prompt, tool, exited, cancelRequested, cancelled, note
    }
    public var id: String
    public var time: Date
    public var kind: Kind
    public var message: String
    public init(kind: Kind, message: String, time: Date = Date()) {
        self.id = UUID().uuidString; self.time = time; self.kind = kind; self.message = message
    }
}
