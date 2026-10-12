import XCTest
@testable import TugCore

final class MemoryTests: TugTestCase {
    func testRunningItAgainAnswersTheEarlierFailure() throws {
        _ = try tugRun(["run", "--", "false"])
        _ = try tugRun(["run", "--", "sh", "-c", "exit 3"])
        XCTAssertEqual(store.loadAll().filter(\.needsAttention).count, 2)
        _ = try tugRun(["run", "--", "false"])
        let waiting = store.loadAll().filter(\.needsAttention)
        XCTAssertEqual(waiting.map(\.commandLine).sorted(), ["false", "sh -c 'exit 3'"], "the rerun and the other command still ask")
        XCTAssertEqual(store.loadAll().filter { $0.commandLine == "false" }.map(\.needsAttention), [true, false], "newest first")
    }

    func testListsShowTheLatestRunOfEachCommand() throws {
        for _ in 0..<3 { _ = try tugRun(["run", "--", "true"]) }
        _ = try tugRun(["run", "--", "echo", "hi"])
        let all = store.loadAll()
        XCTAssertEqual(all.count, 4)
        XCTAssertEqual(all.current.map(\.commandLine), ["echo hi", "true"])
        XCTAssertEqual(all.current.last?.id, all[1].id, "the newest of the three")
        _ = try tugRun(["run", "--", "false"]); let failed = try XCTUnwrap(store.loadAll().first)
        XCTAssertEqual(Array(store.loadAll().reversed()).current.map(\.id).last, failed.id, "whatever order it is given")
    }

    func testGitContextRecordsCodeAndHashesContent() throws {
        let repo = try makeRepository("repo")
        try put("one\n", "a.txt", in: repo)
        let head = try commit("first", in: repo)
        let clean = try XCTUnwrap(GitCapture.capture(directory: repo.path))
        XCTAssertEqual(clean.head, head)
        XCTAssertEqual(clean.branch, "main")
        XCTAssertFalse(clean.dirty)
        XCTAssertNil(clean.dirtyHash)

        try put("two\n", "a.txt", in: repo)
        try put("new\n", "b with space.txt", in: repo)
        let dirty = try XCTUnwrap(GitCapture.capture(directory: repo.path))
        XCTAssertTrue(dirty.dirty)
        XCTAssertEqual(dirty.changed, ["a.txt", "b with space.txt"])
        XCTAssertEqual(GitCapture.capture(directory: repo.path)?.dirtyHash, dirty.dirtyHash)
        // Same file list, different content: a different state.
        try put("three\n", "a.txt", in: repo)
        XCTAssertNotEqual(GitCapture.capture(directory: repo.path)?.dirtyHash, dirty.dirtyHash)

        XCTAssertNil(GitCapture.capture(directory: tmp.path), "not a repository")
    }

    func testCommandsRecordGitStateWithoutTakingTheIndexLock() throws {
        let repo = try makeRepository("repo")
        try put("one\n", "a.txt", in: repo)
        let head = try commit("first", in: repo)
        _ = try tugRun(["run", "--", "sh", "-c", "cd \(Shell.quote(repo.path)); true"])
        var request = ["run", "--", "true"]
        request.insert(contentsOf: [], at: 0)
        let p = Process()
        p.executableURL = URL(fileURLWithPath: tug); p.arguments = request; p.environment = environment; p.currentDirectoryURL = repo
        try p.run(); p.waitUntilExit()
        let run = try XCTUnwrap(store.loadAll().first { $0.directory.hasSuffix("/repo") })
        XCTAssertEqual(run.git?.head, head)
        XCTAssertEqual(run.git?.dirty, false)
        // A run can commit while git state is being read.
        let commit = Process()
        commit.executableURL = URL(fileURLWithPath: tug)
        commit.arguments = ["run", "--", "git", "-c", "user.name=T", "-c", "user.email=t@example.invalid", "commit", "--allow-empty", "-qm", "x"]
        commit.environment = environment; commit.currentDirectoryURL = repo
        try commit.run(); commit.waitUntilExit()
        XCTAssertEqual(commit.terminationStatus, 0)
    }

    func testOldRecordsWithoutNewFieldsStillDecode() throws {
        let old = #"{"argv":["x"],"commandLine":"x","context":{"headless":false},"directory":"/p","errorLines":[],"id":"old","kind":"command","lastEvent":"e","lastEventAt":0,"projectName":"p","projectPath":"/p","relatedFiles":[],"startedAt":0,"state":"succeeded","stateChangedAt":0,"updatedAt":0,"inputRequest":{"kind":"approval","message":"m","requestedAt":0}}"#
        let r = try TugJSON.decoder().decode(RunRecord.self, from: Data(old.utf8))
        XCTAssertNil(r.git); XCTAssertNil(r.toolName); XCTAssertNil(r.inputRequest?.answerID)
        try #"{"savedCommands":[{"id":"1","name":"t","command":"make","directory":"/p"}],"deck":{"enabled":true}}"#
            .write(to: store.settingsURL, atomically: true, encoding: .utf8)
        let s = store.loadSettings()
        XCTAssertEqual(s.savedCommands.count, 1)
        XCTAssertFalse(s.savedCommands[0].isOnDeck)
        XCTAssertTrue(s.deck.enabled)
        XCTAssertEqual(s.deck.port, 47821)
        XCTAssertFalse(s.answerFromApp)
    }

    func testHistoryStreakTypicalAndFlaky() throws {
        let a = GitContext(head: "aaaaaaa", branch: "main", dirty: false)
        let b = GitContext(head: "bbbbbbb", branch: "main", dirty: false)
        try finished("1", .succeeded, seconds: 10, age: 700, git: a)
        try finished("2", .succeeded, seconds: 30, age: 600, git: a)
        var h = try XCTUnwrap(RunHistory.of(store.load("2")!, in: store.loadAll()))
        XCTAssertNil(h.typicalSeconds, "two successes are not enough")
        try finished("3", .succeeded, seconds: 20, age: 500, git: a)
        try finished("4", .failed, age: 400, git: b)
        try finished("5", .cancelled, age: 300, git: b)
        try finished("6", .failed, age: 200, git: b)
        try finished("other", .failed, age: 100, command: "make lint")
        h = try XCTUnwrap(RunHistory.of(store.load("6")!, in: store.loadAll()))
        XCTAssertEqual(h.outcomes.map(\.id), ["1", "2", "3", "4", "5", "6"])
        XCTAssertEqual(h.passes, 3); XCTAssertEqual(h.failures, 2)
        XCTAssertEqual(h.streak, 2); XCTAssertEqual(h.streakState, .failed)
        XCTAssertEqual(h.lastPass?.id, "3"); XCTAssertEqual(h.typicalSeconds!, 20, accuracy: 0.01)
        XCTAssertFalse(h.flaky, "failing on different code is not flaky")
        try finished("7", .succeeded, seconds: 20, age: 50, git: b)
        h = try XCTUnwrap(RunHistory.of(store.load("7")!, in: store.loadAll()))
        XCTAssertTrue(h.flaky)
        XCTAssertEqual(h.flakyRuns, ["7", "6"])
    }

    func testDirtyStatesAreOnlyFlakyWhenTheContentMatches() throws {
        try finished("1", .succeeded, age: 20, git: GitContext(head: "a", branch: nil, dirty: true, dirtyHash: "x"))
        try finished("2", .failed, age: 10, git: GitContext(head: "a", branch: nil, dirty: true, dirtyHash: "y"))
        try finished("3", .failed, age: 5, git: GitContext(head: "a", branch: nil, dirty: true, dirtyHash: nil))
        XCTAssertFalse(RunHistory.of(store.load("2")!, in: store.loadAll())!.flaky)
        try finished("4", .failed, age: 1, git: GitContext(head: "a", branch: nil, dirty: true, dirtyHash: "x"))
        XCTAssertTrue(RunHistory.of(store.load("2")!, in: store.loadAll())!.flaky)
    }

    func testChangesSincePassListsCommitsFilesAndUncommitted() throws {
        let repo = try makeRepository("repo")
        try put("1\n", "a.txt", in: repo)
        let pass = try commit("good", in: repo)
        try put("1\n2\n", "a.txt", in: repo)
        try commit("add a line", in: repo)
        try put("x\n", "my file.txt", in: repo)
        let fail = try commit("add another file", in: repo)
        try finished("pass", .succeeded, age: 100, git: GitContext(head: pass, branch: "main", dirty: false), directory: repo.path)
        try finished("fail", .failed, age: 10, git: GitContext(head: fail, branch: "main", dirty: true, changed: ["wip.txt"]), directory: repo.path)
        let c = try XCTUnwrap(ChangesSincePass.compute(for: store.load("fail")!, in: store.loadAll()))
        XCTAssertNil(c.reason)
        XCTAssertEqual(c.passID, "pass")
        XCTAssertEqual(c.commits.map(\.subject), ["add another file", "add a line"])
        XCTAssertEqual(c.files.map(\.path), ["a.txt", "my file.txt"])
        XCTAssertEqual(c.files.first?.added, 1); XCTAssertEqual(c.files.first?.removed, 0)
        XCTAssertEqual(c.uncommitted, ["wip.txt"])
        XCTAssertNil(c.note)

        // Rewritten history is said to be so.
        try git(["reset", "-q", "--hard", pass], in: repo)
        try git(["commit", "-q", "--amend", "-m", "good, reworded"], in: repo)
        let rewritten = try git(["rev-parse", "HEAD"], in: repo)
        store.update("fail") { $0.git?.head = rewritten }
        let r = try XCTUnwrap(ChangesSincePass.compute(for: store.load("fail")!, in: store.loadAll()))
        XCTAssertTrue(r.note?.contains("not part of this history") == true, r.note ?? r.reason ?? "")

        store.update("fail") { $0.git?.head = String(repeating: "0", count: 40) }
        XCTAssertTrue(ChangesSincePass.compute(for: store.load("fail")!, in: store.loadAll())?.reason?.contains("no longer") == true)
    }

    func testChangesSincePassSaysWhyItCannotCompare() throws {
        try finished("fail", .failed, age: 10)
        XCTAssertEqual(ChangesSincePass.compute(for: store.load("fail")!, in: store.loadAll())?.reason,
                       "No earlier passing run of this command is on record.")
        try finished("pass", .succeeded, age: 100)
        XCTAssertTrue(ChangesSincePass.compute(for: store.load("fail")!, in: store.loadAll())?.reason?.contains("No commit") == true)
        XCTAssertNil(ChangesSincePass.compute(for: store.load("pass")!, in: store.loadAll()))
    }

    // MARK: catch-up

    func testCatchUpListsWhatChangedAndWhoIsWaiting() throws {
        let now = Date()
        try finished("old", .failed, age: 9000)
        try finished("ok", .succeeded, age: 500)
        try finished("bad", .failed, age: 400, command: "make lint")
        var waiting = RunRecord(id: "ask", kind: .agent, directory: project.path, projectPath: project.path, projectName: "p",
                                commandLine: "c", startedAt: now.addingTimeInterval(-5000), state: .needsInput)
        waiting.inputRequest = InputRequest(kind: .approval, message: "Bash: rm x", requestedAt: now.addingTimeInterval(-4000))
        waiting.stateChangedAt = now.addingTimeInterval(-4000)
        try store.create(waiting)
        let d = CatchUp.build(store.loadAll(), from: now.addingTimeInterval(-600), to: now, now: now)
        XCTAssertEqual(d.finished.map(\.id), ["ok"])
        XCTAssertEqual(d.failed.map(\.id), ["bad"])
        XCTAssertEqual(d.needsYou.map(\.id), ["ask"])
        XCTAssertEqual(d.needsYou[0].waitingSeconds!, 4000, accuracy: 1)
        XCTAssertFalse(d.isEmpty)
    }

    func testCatchUpFoldsRepeatsIntoHowTheyEnded() throws {
        let now = Date()
        for (i, state) in [RunState.failed, .failed, .succeeded].enumerated() { try finished("r\(i)", state, age: 500 - Double(i) * 100) }
        let d = CatchUp.build(store.loadAll(), from: now.addingTimeInterval(-600), to: now, now: now)
        XCTAssertEqual(d.finished.map(\.id), ["r2"])
        XCTAssertEqual(d.finished[0].times, 3)
        XCTAssertTrue(d.failed.isEmpty, "it was put right in the meantime")
    }

    func testAwayTracker() {
        var t = AwayTracker()
        let start = Date(timeIntervalSince1970: 1_000_000)
        func at(_ s: Double, locked: Bool = false, asleep: Bool = false, idle: Double = 0) -> AwayWindow? {
            t.observe(now: start.addingTimeInterval(s), locked: locked, asleep: asleep, idle: idle, threshold: 300)
        }
        XCTAssertNil(at(0)); XCTAssertNil(at(10, idle: 10)); XCTAssertNil(t.awaySince)
        XCTAssertNil(at(20, locked: true, idle: 2))
        XCTAssertNil(at(100, locked: true, idle: 82))
        XCTAssertEqual(at(120), AwayWindow(from: start.addingTimeInterval(18), to: start.addingTimeInterval(120)))
        // A short lock is not worth a digest.
        XCTAssertNil(at(130, locked: true)); XCTAssertNil(at(140))
        // Idle for longer than the threshold, measured from the last input.
        XCTAssertNil(at(150, idle: 0)); XCTAssertNil(at(460, idle: 310))
        XCTAssertEqual(at(500)?.from, start.addingTimeInterval(150))
        // The Mac slept: nothing observed for a long time.
        XCTAssertEqual(at(4000)?.from, start.addingTimeInterval(500))
        XCTAssertNil(at(4010, asleep: true)); XCTAssertNotNil(at(4100))
    }

    // MARK: signals

    func testSignalsFromOtherTools() throws {
        let dir = project.path
        let working = try XCTUnwrap(try store.report(SignalReport(signal: .working, tool: "T3 Code", directory: dir, message: "Refactor auth")))
        XCTAssertEqual(working.state, .running)
        XCTAssertEqual(working.title, "Refactor auth")
        XCTAssertEqual(working.resultDescription, "Working, reported by T3 Code")
        let needs = try XCTUnwrap(try store.report(SignalReport(signal: .needs, tool: "T3 Code", directory: dir, message: "Pick a plan TOKEN=abcd1234")))
        XCTAssertEqual(needs.id, working.id)
        XCTAssertTrue(needs.needsAttention)
        XCTAssertFalse(needs.inputRequest!.message.contains("abcd1234"))
        XCTAssertTrue(needs.resultDescription.hasPrefix("T3 Code says it needs you"))
        let done = try XCTUnwrap(try store.report(SignalReport(signal: .done, tool: "T3 Code", directory: dir)))
        XCTAssertEqual(done.state, .succeeded)
        XCTAssertEqual(done.resultDescription, "Reported done by T3 Code")
        XCTAssertNil(try store.report(SignalReport(signal: .end, tool: "Nobody", directory: dir)))
        // A finished record without a session is history; new work is a new record.
        let again = try XCTUnwrap(try store.report(SignalReport(signal: .fail, tool: "T3 Code", directory: dir, message: "deploy refused")))
        XCTAssertNotEqual(again.id, done.id)
        XCTAssertEqual(again.errorLines.first?.text, "deploy refused")
        let s1 = try XCTUnwrap(try store.report(SignalReport(signal: .done, tool: "Muse", session: "a", directory: dir)))
        let s2 = try XCTUnwrap(try store.report(SignalReport(signal: .working, tool: "Muse", session: "a", directory: dir)))
        XCTAssertEqual(s1.id, s2.id)
        XCTAssertNil(s2.endedAt)
        XCTAssertThrowsError(try store.report(SignalReport(signal: .done, tool: "  ", directory: dir)))
        // A tool that goes silent for a day has not told us the outcome.
        store.update(s2.id) { $0.lastEventAt = Date().addingTimeInterval(-90_000) }
        XCTAssertEqual(store.reconcile(store.load(s2.id)!).state, .unknown)
    }

    // MARK: links and hot keys

    func testDeepLinksOnlyNavigate() {
        func link(_ s: String) -> DeepLink? { DeepLink(URL(string: s)!) }
        XCTAssertEqual(link("sleevetug://next"), .next)
        XCTAssertEqual(link("sleevetug://panel"), .panel)
        XCTAssertEqual(link("sleevetug://catchup"), .catchup)
        XCTAssertEqual(link("sleevetug://run/20260101-000000-abcdef"), .run("20260101-000000-abcdef"))
        for no in ["sleevetug://stop/x", "sleevetug://allow/x", "sleevetug://start/tests", "sleevetug://run", "sleevetug://run/../x",
                   "sleevetug://run/a/b", "sleevetug://next/x", "https://next", "sleevetug://"] {
            XCTAssertNil(link(no), no)
        }
    }

    func testHotkeys() throws {
        XCTAssertEqual(Hotkey(parsing: "f19")?.display, "F19")
        XCTAssertEqual(Hotkey(parsing: "ctrl+opt+n")?.display, "⌃⌥N")
        XCTAssertEqual(Hotkey(parsing: "cmd+shift+space"), Hotkey(keyCode: 49, modifiers: Hotkey.command | Hotkey.shift))
        XCTAssertNil(Hotkey(parsing: "n")); XCTAssertNil(Hotkey(parsing: "shift+n")); XCTAssertNil(Hotkey(parsing: "f5"))
        XCTAssertNil(Hotkey(parsing: "hyper+n"))
        var s = TugSettings()
        XCTAssertNil(s.hotkeys.next)
        s.hotkeys[.catchup] = Hotkey(parsing: "f20")
        try store.saveSettings(s)
        XCTAssertEqual(store.loadSettings().hotkeys.catchup?.display, "F20")
    }

    // MARK: command line

    func testShorthandWhyAwayNextAndSignal() throws {
        XCTAssertEqual(try tugRun(["sh", "-c", "echo short; exit 4"]).status, 4)
        XCTAssertEqual(onlyRun?.argv, ["sh", "-c", "echo short; exit 4"])
        let typo = try tugRun(["lsit"])
        XCTAssertEqual(typo.status, 2)
        XCTAssertTrue(typo.err.contains("unknown command"))
        XCTAssertEqual(store.ids().count, 1, "a typo is not recorded as a run")

        let why = try tugRun(["why", "--json"])
        XCTAssertEqual(why.status, 0, why.err)
        XCTAssertTrue(why.out.contains("No earlier passing run"), why.out)

        XCTAssertEqual(try tugRun(["signal", "needs", "--tool", "Grok Build", "Which", "region?"]).status, 0)
        let away = try tugRun(["away", "--since", "2h", "--json"])
        let digest = try TugJSON.decoder().decode(CatchUp.self, from: Data(away.out.utf8))
        XCTAssertEqual(digest.needsYou.first?.message, "Which region?")
        XCTAssertEqual(digest.failed.count, 1)
        XCTAssertEqual(try tugRun(["away", "--since", "soon"]).status, 2)
        XCTAssertTrue(try tugRun(["away"]).out.contains("In the last hour"))

        let next = try tugRun(["next", "--json", "--dry-run"])
        XCTAssertTrue(next.out.contains("Grok Build"), next.out)
        XCTAssertEqual(try tugRun(["signal", "sleeping", "--tool", "x"]).status, 2)
        XCTAssertEqual(try tugRun(["signal", "done"]).status, 2)
    }

    // MARK: former name

    func testMigrationCopiesOnceAndNeverTouchesTheOldFolder() throws {
        let old = tmp.appendingPathComponent("BuildBeacon"), new = tmp.appendingPathComponent("Sleevetug")
        try FileManager.default.createDirectory(at: old.appendingPathComponent("runs/a"), withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: old.appendingPathComponent("bin"), withIntermediateDirectories: true)
        try put("{}", "settings.json", in: old)
        try put("r", "runs/a/run.json", in: old)
        try put("binary", "bin/beacon", in: old)
        TugHome.migrate(from: old, to: new)
        XCTAssertEqual(try String(contentsOf: new.appendingPathComponent("runs/a/run.json"), encoding: .utf8), "r")
        XCTAssertFalse(FileManager.default.fileExists(atPath: new.appendingPathComponent("bin").path))
        try put("newer", "settings.json", in: new)
        TugHome.migrate(from: old, to: new)
        XCTAssertEqual(try String(contentsOf: new.appendingPathComponent("settings.json"), encoding: .utf8), "newer")
        XCTAssertEqual(try String(contentsOf: old.appendingPathComponent("settings.json"), encoding: .utf8), "{}")
        XCTAssertTrue(FileManager.default.fileExists(atPath: old.appendingPathComponent("bin/beacon").path))
        TugHome.migrate(from: tmp.appendingPathComponent("absent"), to: tmp.appendingPathComponent("none"))
        XCTAssertFalse(FileManager.default.fileExists(atPath: tmp.appendingPathComponent("none").path))
    }

    func testInstallerReplacesEntriesWrittenUnderTheFormerName() throws {
        let config = tmp.appendingPathComponent("settings.json")
        let former = "[ -x /old/beacon ] && /old/beacon hook claude --buildbeacon >/dev/null 2>&1 || true"
        let j: [String: Any] = ["hooks": ["Stop": [["hooks": [["type": "command", "command": "say done"]]], ["hooks": [["type": "command", "command": former]]]],
                                          "PermissionRequest": [["hooks": [["type": "command", "command": former, "timeout": 5]]]]]]
        try JSONSerialization.data(withJSONObject: j).write(to: config)
        let installer = HookInstaller(provider: .claude, configURL: config, store: store)
        XCTAssertTrue(installer.isInstalled)
        XCTAssertTrue(installer.isOutdated)
        try installer.install(tug: "/new/tug")
        XCTAssertFalse(installer.isOutdated)
        let text = try String(contentsOf: config, encoding: .utf8)
        XCTAssertFalse(text.contains("buildbeacon"))
        XCTAssertTrue(text.contains("say done"))
        XCTAssertTrue(text.contains("/new/tug hook claude --sleevetug 2>/dev/null"), "a permission answer must reach stdout")
        try installer.uninstall()
        let after = try String(contentsOf: config, encoding: .utf8)
        XCTAssertFalse(after.contains("--sleevetug"))
        XCTAssertFalse(after.contains("buildbeacon"), "no backup of a file that already had our entries")
        XCTAssertTrue(after.contains("say done"))
    }
}
