import XCTest
@testable import BeaconCore

final class HookTests: BeaconTestCase {
    func hook(_ provider: AgentProvider, _ event: String, _ extra: [String: Any] = [:], session: String = "s1") throws {
        var j: [String: Any] = ["session_id": session, "cwd": project.path, "hook_event_name": event]
        j.merge(extra) { _, n in n }
        try HookHandler.handle(provider: provider, payload: JSONSerialization.data(withJSONObject: j), environment: [:], store: store,
                               agent: ProcessTree.info(getpid()))
    }
    func run(_ p: AgentProvider = .claude) -> RunRecord? { store.load(HookHandler.recordID(p, "s1")) }

    func testClaudeApprovalFlow() throws {
        try hook(.claude, "SessionStart", ["source": "startup"])
        XCTAssertEqual(run()?.state, .yourTurn)
        XCTAssertFalse(run()!.needsAttention, "an idle new session is not an alert")
        try hook(.claude, "UserPromptSubmit", ["prompt": "Fix the flaky test\nplease"])
        XCTAssertEqual(run()?.state, .running)
        XCTAssertEqual(run()?.label, "Fix the flaky test")
        let input: [String: Any] = ["command": "npm test", "description": "Run tests"]
        try hook(.claude, "PreToolUse", ["tool_name": "Bash", "tool_input": input, "tool_use_id": "t1"])
        XCTAssertEqual(run()?.state, .running)
        try hook(.claude, "PermissionRequest", ["tool_name": "Bash", "tool_input": input])
        XCTAssertEqual(run()?.state, .needsInput)
        XCTAssertEqual(run()?.inputRequest?.kind, .approval)
        XCTAssertEqual(run()?.inputRequest?.message, "Bash: npm test")
        try hook(.claude, "Notification", ["notification_type": "permission_prompt", "message": "Claude needs your permission"])
        XCTAssertEqual(run()?.pendingInputs?.count, 1)
        // Another tool finishing does not clear the pending approval.
        try hook(.claude, "PostToolUse", ["tool_name": "Bash", "tool_input": ["command": "ls"], "tool_use_id": "t0"])
        try hook(.claude, "PreToolUse", ["tool_name": "Read", "tool_input": ["file_path": "/a"], "tool_use_id": "t2"])
        XCTAssertEqual(run()?.state, .needsInput)
        try hook(.claude, "PostToolUse", ["tool_name": "Bash", "tool_input": input, "tool_use_id": "t1"])
        XCTAssertEqual(run()?.state, .running)
        XCTAssertNil(run()?.inputRequest)
        try hook(.claude, "Stop")
        XCTAssertEqual(run()?.state, .yourTurn)
        XCTAssertTrue(run()!.needsAttention)
        XCTAssertTrue(run()!.resultDescription.contains("not verified"))
        try hook(.claude, "SessionEnd", ["reason": "prompt_input_exit"])
        XCTAssertEqual(run()?.state, .ended)
    }

    func testClaudeQuestionElicitationFailureAndInterrupt() throws {
        try hook(.claude, "UserPromptSubmit", ["prompt": "x"])
        try hook(.claude, "PreToolUse", ["tool_name": "AskUserQuestion", "tool_use_id": "q1",
                                         "tool_input": ["questions": [["question": "Which database?"]]]])
        XCTAssertEqual(run()?.inputRequest?.kind, .question)
        XCTAssertEqual(run()?.inputRequest?.message, "Which database?")
        try hook(.claude, "PostToolUse", ["tool_name": "AskUserQuestion", "tool_use_id": "q1", "tool_input": ["answers": [:]]])
        XCTAssertEqual(run()?.state, .running)
        try hook(.claude, "Elicitation", ["mcp_server_name": "db", "message": "Password?"])
        XCTAssertEqual(run()?.inputRequest?.kind, .elicitation)
        try hook(.claude, "ElicitationResult")
        XCTAssertEqual(run()?.state, .running)
        try hook(.claude, "StopFailure", ["error": "rate_limit", "last_assistant_message": "API Error: Rate limit reached"])
        XCTAssertEqual(run()?.state, .failed)
        XCTAssertEqual(run()?.errorLines.first?.text, "API Error: Rate limit reached")
        try hook(.claude, "UserPromptSubmit", ["prompt": "again"])
        try hook(.claude, "Interrupt", ["source": "user", "reason": "stop"])
        XCTAssertEqual(run()?.state, .yourTurn)
        XCTAssertFalse(run()!.needsAttention)
    }

    func testIdlePromptIsTurnNotApprovalAndBackgroundWorkIsNotYourTurn() throws {
        try hook(.claude, "UserPromptSubmit")
        try hook(.claude, "Stop", ["background_tasks": [["type": "subagent", "status": "running"]]])
        XCTAssertEqual(run()?.state, .running)
        try hook(.claude, "Notification", ["notification_type": "idle_prompt"])
        XCTAssertEqual(run()?.state, .yourTurn)
        XCTAssertNil(run()?.inputRequest)
    }

    func testCodexFlowAndDeadAgentIsUnknown() throws {
        try hook(.codex, "SessionStart", ["source": "startup"])
        try hook(.codex, "UserPromptSubmit", ["prompt": "build it"])
        try hook(.codex, "PermissionRequest", ["tool_name": "Bash", "tool_input": ["command": "rm x", "description": "why", "sandbox_permissions": "require_escalated"]])
        XCTAssertEqual(run(.codex)?.state, .needsInput)
        try hook(.codex, "PostToolUse", ["tool_name": "Bash", "tool_input": ["command": "rm x"], "tool_use_id": "c1"])
        XCTAssertEqual(run(.codex)?.state, .running)
        store.update(HookHandler.recordID(.codex, "s1")) { $0.process = ProcessIdentity(pid: 99999999, startTime: 1) }
        XCTAssertEqual(store.reconcile(run(.codex)!).state, .unknown)
        XCTAssertNotNil(store.hookLastSeen()["codex"])
    }

    func testUnusedSessionLeavesNoRecordAndCompactDoesNotChangeState() throws {
        try hook(.claude, "SessionStart", ["source": "startup"])
        try hook(.claude, "SessionEnd")
        XCTAssertNil(run())
        try hook(.claude, "UserPromptSubmit")
        try hook(.claude, "SessionStart", ["source": "compact"])
        XCTAssertEqual(run()?.state, .running)
    }

    func testHookCommandIsSilentAndAlwaysExitsZero() throws {
        for input in ["garbage", "", "{}", #"{"session_id":"z","hook_event_name":"Stop","cwd":"/"}"#] {
            let r = try beaconRun(["hook", "claude"], input: input)
            XCTAssertEqual(r.status, 0); XCTAssertEqual(r.out, ""); XCTAssertEqual(r.err, "")
        }
        XCTAssertEqual(try beaconRun(["hook", "nonsense"], input: "").status, 0)
    }

    func testInstallerRoundTripPreservesEverything() throws {
        for provider in AgentProvider.allCases {
            let config = tmp.appendingPathComponent("\(provider.rawValue)-config.json")
            let original = """
            {"model":"x","hooks":{"Stop":[{"hooks":[{"type":"command","command":"say done"}]}],"PreToolUse":[{"matcher":"Bash","hooks":[{"type":"command","command":"guard"}]}]}}
            """
            try original.write(to: config, atomically: true, encoding: .utf8)
            let installer = HookInstaller(provider: provider, configURL: config, store: store)
            try installer.install(beacon: "/Apps/Build Beacon/beacon")
            let once = try Data(contentsOf: config)
            try installer.install(beacon: "/Apps/Build Beacon/beacon")
            XCTAssertEqual(once, try Data(contentsOf: config), "idempotent")
            XCTAssertTrue(installer.isInstalled)
            let text = String(decoding: once, as: UTF8.self)
            XCTAssertTrue(text.contains("say done") && text.contains("guard") && text.contains("PermissionRequest"))
            try installer.uninstall()
            XCTAssertEqual(String(decoding: try Data(contentsOf: config), as: UTF8.self), original, "byte-for-byte when untouched")

            // Edited after install: surgical removal keeps the edit.
            try installer.install(beacon: "/b/beacon")
            var j = try JSONSerialization.jsonObject(with: Data(contentsOf: config)) as! [String: Any]
            j["added"] = true
            try JSONSerialization.data(withJSONObject: j).write(to: config)
            try installer.uninstall()
            let after = try JSONSerialization.jsonObject(with: Data(contentsOf: config)) as! [String: Any]
            let expected = try JSONSerialization.jsonObject(with: Data(original.utf8)) as! [String: Any]
            XCTAssertEqual(after["added"] as? Bool, true)
            XCTAssertEqual(after["hooks"] as? NSDictionary, expected["hooks"] as? NSDictionary)
        }
    }

    func testInstallerCreatesAndRemovesMissingFileAndRefusesInvalidJSON() throws {
        let config = tmp.appendingPathComponent("new/hooks.json")
        let installer = HookInstaller(provider: .codex, configURL: config, store: store)
        try installer.install(beacon: "/b/beacon")
        try installer.uninstall()
        XCTAssertFalse(FileManager.default.fileExists(atPath: config.path))
        try "{ // comment".write(to: config, atomically: true, encoding: .utf8)
        XCTAssertThrowsError(try installer.install(beacon: "/b/beacon"))
        XCTAssertEqual(try String(contentsOf: config, encoding: .utf8), "{ // comment")
    }
}
