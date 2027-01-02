import XCTest
@testable import TugCore

/// The real `tug hook` waiting for a real decision file.
final class AnswerTests: TugTestCase {
    private var runID: String { HookHandler.recordID(.claude, "s1") }

    private func settings(on: Bool = true, seconds: Int = 20) throws {
        var s = TugSettings()
        s.answerFromApp = on; s.claudeAnswerSeconds = seconds
        try store.saveSettings(s)
    }

    private func hook(_ input: [String: Any] = ["command": "touch x"], tool: String = "Bash") throws -> (Process, Pipe) {
        let j: [String: Any] = ["session_id": "s1", "cwd": project.path, "hook_event_name": "PermissionRequest", "tool_name": tool, "tool_input": input]
        let stdin = Pipe()
        let (p, out, _) = try launch(["hook", "claude"], stdin: stdin)
        stdin.fileHandleForWriting.write(try JSONSerialization.data(withJSONObject: j))
        try stdin.fileHandleForWriting.close()
        return (p, out)
    }

    private func output(_ pipe: Pipe) -> String { String(decoding: pipe.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self) }
    private var answerID: String? { store.load(runID)?.inputRequest?.answerID }
    private func leftovers() -> [String] { (try? FileManager.default.contentsOfDirectory(atPath: store.answersURL.path)) ?? [] }

    func testAllowOnceAndDenyReachTheHookExactlyOnce() throws {
        try settings()
        AppPresence.announce(store)
        for allow in [true, false] {
            let (p, out) = try hook()
            waitFor("offer") { self.answerID.flatMap { self.store.liveAnswer($0) } != nil }
            let id = try XCTUnwrap(answerID)
            XCTAssertEqual(store.liveAnswer(id)?.message, "Bash: touch x")
            let perms = try FileManager.default.attributesOfItem(atPath: store.answersURL.appendingPathComponent("\(id).request.json").path)[.posixPermissions] as? Int
            XCTAssertEqual(perms, 0o600)
            XCTAssertFalse(store.answer("another-id", allow: true, by: "test"))
            XCTAssertTrue(store.answer(id, allow: allow, by: "test"))
            XCTAssertFalse(store.answer(id, allow: !allow, by: "test"), "single use")
            p.waitUntilExit()
            let printed = output(out)
            let j = try XCTUnwrap(JSONSerialization.jsonObject(with: Data(printed.utf8)) as? [String: Any], printed)
            let decision = try XCTUnwrap((j["hookSpecificOutput"] as? [String: Any])?["decision"] as? [String: Any])
            XCTAssertEqual(decision["behavior"] as? String, allow ? "allow" : "deny")
            XCTAssertNil(decision["updatedPermissions"], "never 'always'")
            XCTAssertEqual(store.load(runID)?.state, .running)
            XCTAssertEqual(store.load(runID)?.lastEvent, allow ? "Allow once sent from test" : "Deny sent from test")
            XCTAssertEqual(leftovers(), [])
        }
    }

    func testSilentWhenOffAppClosedTooLongOrSecret() throws {
        for (on, app, input) in [(false, true, "ls"), (true, false, "ls"), (true, true, String(repeating: "x", count: 600)),
                                 (true, true, "curl -H 'Authorization: Bearer abcdefghijklmnop' example.invalid")] {
            try? FileManager.default.removeItem(at: store.root.appendingPathComponent("app.json"))
            try settings(on: on)
            if app { AppPresence.announce(store) }
            let started = Date()
            let (p, out) = try hook(["command": input])
            p.waitUntilExit()
            XCTAssertLessThan(Date().timeIntervalSince(started), 3)
            XCTAssertEqual(output(out), "")
            XCTAssertEqual(store.load(runID)?.state, .needsInput, "the request is still shown")
            XCTAssertNil(answerID)
            store.delete(runID)
        }
        let (p, out) = try hook(["questions": []], tool: "AskUserQuestion")
        p.waitUntilExit()
        XCTAssertEqual(output(out), "")
    }

    func testTimeoutPrintsNothingAndWithdrawsTheOffer() throws {
        try settings(seconds: 5)
        AppPresence.announce(store)
        let (p, out) = try hook()
        waitFor("offer") { self.answerID != nil }
        let id = try XCTUnwrap(answerID)
        p.waitUntilExit()
        XCTAssertEqual(p.terminationStatus, 0)
        XCTAssertEqual(output(out), "")
        XCTAssertNil(answerID)
        XCTAssertEqual(store.load(runID)?.state, .needsInput)
        XCTAssertFalse(store.answer(id, allow: true, by: "late"))
        XCTAssertEqual(leftovers(), [])
    }

    func testAnsweredInTheTerminalOrInterruptedEndsTheWait() throws {
        try settings()
        AppPresence.announce(store)
        // PostToolUse means it was approved in the terminal.
        var (p, out) = try hook()
        waitFor("offer") { self.answerID != nil }
        try HookHandler.handle(provider: .claude, payload: JSONSerialization.data(withJSONObject:
            ["session_id": "s1", "cwd": project.path, "hook_event_name": "PostToolUse", "tool_name": "Bash", "tool_input": ["command": "touch x"]]),
                               environment: [:], store: store)
        p.waitUntilExit()
        XCTAssertEqual(output(out), "")
        XCTAssertEqual(leftovers(), [])
        // Claude Code sends SIGTERM when you press Esc.
        (p, out) = try hook()
        waitFor("offer") { self.answerID != nil }
        usleep(200_000)
        p.terminate()
        p.waitUntilExit()
        XCTAssertEqual(output(out), "")
        XCTAssertEqual(leftovers(), [])
    }

    func testAKilledHookCannotBeAnswered() throws {
        try settings()
        AppPresence.announce(store)
        let (p, _) = try hook()
        waitFor("offer") { self.answerID != nil }
        let id = try XCTUnwrap(answerID)
        kill(p.processIdentifier, SIGKILL)
        p.waitUntilExit()
        XCTAssertNil(store.liveAnswer(id))
        XCTAssertFalse(store.answer(id, allow: true, by: "test"))
    }
}
