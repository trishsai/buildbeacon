import Foundation

/// Turns documented Claude Code / Codex hook events into run records. No transcripts, no inference
/// from silence: a state changes only because an event said so.
public enum HookHandler {
    public static func recordID(_ provider: AgentProvider, _ session: String) -> String {
        let safe = session.map { $0.isASCII && ($0.isLetter || $0.isNumber || $0 == "-" || $0 == "_") ? $0 : "_" }
        return "\(provider.rawValue)-" + String(safe.prefix(120))
    }

    /// Returns a request when this hook should now wait for the app to answer it.
    @discardableResult
    public static func handle(provider: AgentProvider, payload: Data, environment env: [String: String],
                              store: TugStore = TugStore(), agent: ProcessSnapshot? = nil) throws -> AnswerRequest? {
        guard let j = try JSONSerialization.jsonObject(with: payload) as? [String: Any],
              let event = j["hook_event_name"] as? String,
              let session = j["session_id"] as? String, !session.isEmpty else { return nil }
        store.noteHook(provider)

        let id = recordID(provider, session)
        let cwd = (j["cwd"] as? String) ?? FileManager.default.currentDirectoryPath
        let tool = j["tool_name"] as? String
        let input = j["tool_input"]
        let toolUseID = j["tool_use_id"] as? String
        let now = Date()
        var events: [RunEvent] = []
        var removeEmpty = false
        var waiting: AnswerRequest?

        try store.upsert(id, create: {
            // A session that ends before doing anything is not worth a record.
            if event == "SessionEnd" { return nil }
            let p = ProjectIdentity.identify(cwd)
            var r = RunRecord(id: id, kind: .agent, directory: cwd, projectPath: p.path,
                              projectName: store.loadSettings().projects[p.path]?.label ?? p.name,
                              commandLine: "\(provider == .claude ? "claude" : "codex") session \(session.prefix(8))", state: .yourTurn)
            r.provider = provider; r.sessionID = session
            r.lastEvent = "Session seen"; r.acknowledgedAt = r.stateChangedAt
            return r
        }) { r, isNew in
            if let agent, r.process != agent.identity {
                // New process for this session (first event, or resumed).
                r.process = agent.identity
                r.context.tty = agent.tty ?? r.context.tty
            }
            if isNew || r.context.termProgram == nil {
                r.context.termProgram = env["TERM_PROGRAM"]; r.context.termSessionID = env["TERM_SESSION_ID"]
                r.context.itermSessionID = env["ITERM_SESSION_ID"]; r.context.bundleID = env["__CFBundleIdentifier"]
                r.context.tmuxPane = env["TMUX_PANE"]
            }
            r.parentRunID = env["TUG_RUN_ID"] ?? r.parentRunID

            var pending = r.pendingInputs ?? []

            func set(_ state: RunState) {
                if r.state != state { r.state = state; r.stateChangedAt = now }
                if state.isActive { r.endedAt = nil }
            }
            func note(_ kind: RunEvent.Kind, _ message: String) {
                r.lastEvent = message; r.lastEventAt = now
                events.append(RunEvent(kind: kind, message: message, time: now))
            }
            @discardableResult
            func ask(_ request: InputRequest) -> Bool {
                if pending.contains(where: { $0.toolUseID == request.toolUseID && $0.kind != .elicitation }) { return false }
                pending.append(request)
                set(.needsInput)
                r.stateChangedAt = now   // a new request deserves attention again
                note(.needsInput, request.kind == .approval ? "Approval requested: \(request.message)" : "Question: \(request.message)")
                return true
            }
            func resolve(where match: (InputRequest) -> Bool, _ message: String) {
                let before = pending.count
                pending.removeAll(where: match)
                guard pending.count != before else { return }
                if pending.isEmpty { set(.running) }
                note(.inputResolved, message)
            }
            func clearAll() { pending = [] }

            let toolSummary = describe(tool: tool, input: input)
            let key = tool.map { "\($0)#\(fingerprint(input))" }

            switch event {
            case "SessionStart":
                let source = (j["source"] as? String) ?? "startup"
                if source == "compact" { break }        // mid-turn, not a state change
                clearAll()
                if !isNew { r.cancelledBy = nil }
                set(.yourTurn); r.acknowledgedAt = r.stateChangedAt
                note(.started, source == "resume" ? "Session resumed" : "Session started")
            case "UserPromptSubmit":
                clearAll()
                r.errorLines = []
                set(.running)
                if r.label == nil, let prompt = j["prompt"] as? String { r.label = title(from: prompt) }
                note(.prompt, "Prompt submitted")
            case "PreToolUse":
                if tool == "AskUserQuestion" {
                    ask(InputRequest(kind: .question, message: question(from: input), tool: tool, toolUseID: toolUseID ?? key, requestedAt: now))
                } else if pending.isEmpty {
                    set(.running)
                    note(.tool, "Using \(toolSummary)")
                }
            case "PermissionRequest":
                if tool == "AskUserQuestion" {
                    if !pending.contains(where: { $0.tool == tool }) {
                        ask(InputRequest(kind: .question, message: question(from: input), tool: tool, toolUseID: key, requestedAt: now))
                    }
                } else {
                    var request = InputRequest(kind: .approval, message: toolSummary, tool: tool, toolUseID: key, requestedAt: now)
                    let offer = answerOffer(provider, id: id, tool: tool, input: input, store: store, now: now)
                    request.answerID = offer?.id; request.answerBy = offer?.expiresAt
                    if ask(request), let offer, (try? store.createAnswerRequest(offer)) != nil { waiting = offer }
                }
            case "PostToolUse", "PostToolUseFailure", "PermissionDenied":
                let message = event == "PermissionDenied" ? "Permission denied: \(toolSummary)"
                    : event == "PostToolUse" ? "Finished \(toolSummary)" : "Tool failed: \(toolSummary)"
                resolve(where: { p in
                    if let toolUseID, p.toolUseID == toolUseID { return true }
                    if p.toolUseID == key { return true }
                    // The only tools whose input changes once you answer.
                    return (tool == "AskUserQuestion" || tool == "ExitPlanMode") && p.tool == tool
                }, message)
                if pending.isEmpty {
                    set(.running)
                    if r.lastEvent != message { note(.tool, message) }
                }
            case "Notification":
                let type = (j["notification_type"] as? String) ?? ""
                let message = (j["message"] as? String) ?? "Claude needs you"
                switch type {
                case "permission_prompt":
                    if pending.isEmpty { ask(InputRequest(kind: .approval, message: message, toolUseID: "notification", requestedAt: now)) }
                case "agent_needs_input":
                    if pending.isEmpty { ask(InputRequest(kind: .question, message: message, toolUseID: "notification", requestedAt: now)) }
                case "elicitation_dialog", "elicitation_url_dialog":
                    if !pending.contains(where: { $0.kind == .elicitation }) {
                        ask(InputRequest(kind: .elicitation, message: message, toolUseID: "elicitation", requestedAt: now))
                    }
                case "elicitation_complete", "elicitation_response":
                    resolve(where: { $0.kind == .elicitation }, "Input sent")
                case "idle_prompt":
                    if pending.isEmpty && r.state == .running { set(.yourTurn); note(.turnFinished, "Waiting at the prompt") }
                default: break
                }
            case "Elicitation":
                if !pending.contains(where: { $0.kind == .elicitation }) {
                    let server = (j["mcp_server_name"] as? String) ?? "An MCP server"
                    ask(InputRequest(kind: .elicitation, message: "\(server): \((j["message"] as? String) ?? "input requested")",
                                     toolUseID: "elicitation", requestedAt: now))
                }
            case "ElicitationResult":
                resolve(where: { $0.kind == .elicitation }, "Input sent")
            case "Stop":
                clearAll()
                let tasks = (j["background_tasks"] as? [[String: Any]]) ?? []
                let willWake = tasks.contains { ["subagent", "workflow", "teammate"].contains(($0["type"] as? String) ?? "") }
                if willWake {
                    set(.running)
                    note(.tool, "Waiting on \(tasks.count) background task(s)")
                } else {
                    set(.yourTurn)
                    note(.turnFinished, tasks.isEmpty ? "Turn finished" : "Turn finished; \(tasks.count) background task(s) still running")
                }
            case "StopFailure":
                clearAll()
                let kind = (j["error"] as? String) ?? "unknown"
                let detail = (j["last_assistant_message"] as? String) ?? (j["error_details"] as? String) ?? kind
                set(.failed)
                r.errorLines = [OutputLine(number: 1, text: String(Redactor.redact(detail).prefix(500)))]
                note(.error, "Turn ended with an API error (\(kind))")
            case "Interrupt":
                clearAll()
                set(.yourTurn)
                r.acknowledgedAt = r.stateChangedAt     // you did it yourself
                note(.turnFinished, "Turn interrupted")
            case "SessionEnd":
                clearAll()
                let neverUsed = !r.label.hasValue && store.events(id).allSatisfy { $0.kind == .started }
                if neverUsed { removeEmpty = true }
                if r.state != .failed { set(.ended) }
                r.endedAt = now
                note(.exited, "Session ended" + ((j["reason"] as? String).map { $0 == "other" ? "" : " (\($0))" } ?? ""))
            default:
                return isNew
            }
            r.pendingInputs = pending.isEmpty ? nil : pending
            r.inputRequest = pending.first
            return true
        }
        for e in events { store.append(e, to: id) }
        if removeEmpty { store.delete(id) }
        return waiting
    }

    /// Only what can be shown in full may be approved from a key or a phone.
    private static func answerOffer(_ provider: AgentProvider, id: String, tool: String?, input: Any?, store: TugStore, now: Date) -> AnswerRequest? {
        let settings = store.loadSettings()
        guard settings.answerFromApp, tool != "ExitPlanMode", AppPresence.isRunning(store),
              let d = input as? [String: Any],
              let detail = (d["command"] as? String) ?? (d["file_path"] as? String) ?? (d["url"] as? String),
              let me = ProcessTree.identity(of: getpid()) else { return nil }
        let shown = Redactor.redact(detail)
        let home = FileManager.default.homeDirectoryForCurrentUser.path
        // If redaction had to hide something, the person could not see what they are approving.
        guard shown == detail.replacingOccurrences(of: home, with: "~") else { return nil }
        let message = tool.map { "\($0): \(shown)" } ?? shown
        guard message.count <= AnswerRequest.maxMessage else { return nil }
        return AnswerRequest(id: UUID().uuidString.lowercased(), runID: id, provider: provider, tool: tool, message: message,
                             createdAt: now, expiresAt: now.addingTimeInterval(settings.answerSeconds(provider)), hook: me)
    }

    private static func title(from prompt: String) -> String? {
        let line = prompt.split(whereSeparator: \.isNewline).first.map(String.init)?.trimmingCharacters(in: .whitespaces) ?? ""
        if line.isEmpty || line.hasPrefix("<") { return nil }
        let clean = Redactor.redact(line)
        return clean.count > 80 ? String(clean.prefix(80)) + "…" : clean
    }

    static func describe(tool: String?, input: Any?) -> String {
        guard let tool else { return "a tool" }
        let d = input as? [String: Any]
        let detail = (d?["command"] as? String) ?? (d?["file_path"] as? String) ?? (d?["url"] as? String) ?? (d?["description"] as? String)
        guard let detail else { return tool }
        let one = Redactor.redact(detail.replacingOccurrences(of: "\n", with: " "))
        return "\(tool): " + (one.count > 160 ? String(one.prefix(160)) + "…" : one)
    }

    private static func question(from input: Any?) -> String {
        let qs = (input as? [String: Any])?["questions"] as? [[String: Any]]
        return (qs?.first?["question"] as? String) ?? "The agent has a question for you"
    }

    /// Stable FNV-1a over canonical JSON, so request and completion match across processes.
    private static func fingerprint(_ input: Any?) -> String {
        var h: UInt64 = 0xcbf29ce484222325
        var obj = input ?? NSNull()
        if var d = obj as? [String: Any] {
            // A permission request can carry extra fields (Codex adds `sandbox_permissions`), so shell
            // commands are matched on the command alone.
            if let command = d["command"] as? String { obj = ["command": command] }
            else { d["description"] = nil; obj = d }
        }
        let data = (try? JSONSerialization.data(withJSONObject: obj, options: [.sortedKeys, .fragmentsAllowed])) ?? Data()
        for b in data { h = (h ^ UInt64(b)) &* 0x100000001b3 }
        return String(h, radix: 16)
    }

    /// The agent is the nearest ancestor that is not a shell wrapper.
    public static func agentAncestor(of pid: Int32 = getpid()) -> ProcessSnapshot? {
        var current = ProcessTree.info(pid)?.ppid ?? 0
        let shells: Set<String> = ["sh", "bash", "zsh", "dash", "fish", "env"]
        for _ in 0..<8 {
            guard current > 1, let p = ProcessTree.info(current) else { return nil }
            if !shells.contains(p.name) { return p }
            current = p.ppid
        }
        return nil
    }
}

extension Optional {
    var hasValue: Bool { self != nil }
}

public enum AgentResume {
    public static func command(for r: RunRecord) -> String? {
        guard r.kind == .agent, let s = r.sessionID, let p = r.provider else { return nil }
        return p == .claude ? "claude --resume \(Shell.quote(s))" : "codex resume \(Shell.quote(s))"
    }
}
