import XCTest
@testable import BeaconCore

final class ProcessTests: BeaconTestCase {
    func testSuccessRecordsEverythingAndPassesOutputThrough() throws {
        let r = try beaconRun(["run", "--label", "unit", "--", "sh", "-c", "echo hello; echo '3 tests passed'"])
        XCTAssertEqual(r.status, 0)
        XCTAssertEqual(r.out, "hello\n3 tests passed\n")
        let run = try XCTUnwrap(onlyRun)
        XCTAssertEqual(run.state, .succeeded)
        XCTAssertEqual(run.exitCode, 0)
        XCTAssertEqual(run.label, "unit")
        XCTAssertEqual(run.projectName, "proj")
        XCTAssertEqual(run.lastEvent, "3 tests passed")
        XCTAssertEqual(run.commandLine, "sh -c 'echo hello; echo '\\''3 tests passed'\\'''")
        XCTAssertNotNil(run.endedAt)
        XCTAssertEqual(store.events(run.id).first?.kind, .started)
        XCTAssertEqual(store.events(run.id).last?.kind, .exited)
        let perms = try FileManager.default.attributesOfItem(atPath: store.recordURL(run.id).path)[.posixPermissions] as? Int
        XCTAssertEqual(perms, 0o600)
        let dirPerms = try FileManager.default.attributesOfItem(atPath: store.runURL(run.id).path)[.posixPermissions] as? Int
        XCTAssertEqual(dirPerms, 0o700)
    }

    func testErrorLinesKeepTheReasonAndDropRepeats() {
        var a = OutputAnalyzer()
        a.consume(Data("✖ rounds tax\nok\n✖ rounds tax\nAssertionError [ERR_ASSERTION]: Expected values to be strictly equal:\n\n2163 !== 2164\n\nafter\n".utf8))
        a.finish()
        XCTAssertEqual(a.errorLines.map(\.text), ["✖ rounds tax", "AssertionError [ERR_ASSERTION]: Expected values to be strictly equal:", "2163 !== 2164"])
        XCTAssertEqual(a.errorLines.last?.number, 6)
    }

    func testFailureExtractsRealErrorLineAndFileReference() throws {
        try "x\n".write(to: project.appendingPathComponent("main.c"), atomically: true, encoding: .utf8)
        let r = try beaconRun(["run", "--", "sh", "-c", "printf '\\033[31mmain.c:1:5: error: missing ;\\033[0m\\n' >&2; echo done; exit 3"])
        XCTAssertEqual(r.status, 3)
        XCTAssertEqual(r.out, "done\n")
        XCTAssertTrue(r.err.contains("\u{1B}[31m"), "stderr must be passed through untouched")
        let run = try XCTUnwrap(onlyRun)
        XCTAssertEqual(run.state, .failed)
        XCTAssertEqual(run.exitCode, 3)
        XCTAssertEqual(run.errorLines.map(\.text), ["main.c:1:5: error: missing ;"])
        XCTAssertEqual(run.lastEvent, "main.c:1:5: error: missing ;")
        XCTAssertEqual(run.relatedFiles.first?.line, 1)
        XCTAssertEqual(run.relatedFiles.first.map { URL(fileURLWithPath: $0.path).lastPathComponent }, "main.c")
        XCTAssertTrue(run.needsAttention)
    }

    func testSignalDeathIsFailureAndExitStatusPassesThrough() throws {
        let (p, _, _) = try launch(["run", "--", "sh", "-c", "kill -TERM $$"])
        p.waitUntilExit()
        XCTAssertEqual(p.terminationReason, .uncaughtSignal)
        XCTAssertEqual(p.terminationStatus, SIGTERM)
        let run = try XCTUnwrap(onlyRun)
        XCTAssertEqual(run.state, .failed)
        XCTAssertEqual(run.signal, SIGTERM)
        XCTAssertEqual(run.resultDescription, "Killed by SIGTERM")
    }

    func testStdinPipesThroughAndMissingCommandIs127() throws {
        XCTAssertEqual(try beaconRun(["run", "--", "cat"], input: "abc\n").out, "abc\n")
        XCTAssertEqual(try beaconRun(["run", "--", "definitely-not-a-command"]).status, 127)
        XCTAssertEqual(store.loadAll().first { $0.commandLine == "definitely-not-a-command" }?.state, .failed)
    }

    func testClosedDownstreamPipeDoesNotHang() throws {
        let (p, _, _) = try launch(["-c", "\(Shell.quote(beacon)) run -- yes | head -1"], executable: "/bin/sh")
        waitFor("pipeline to end") { !p.isRunning }
    }

    func testBackgroundGrandchildDoesNotHoldTheRunOpen() throws {
        let start = Date()
        let r = try beaconRun(["run", "--", "sh", "-c", "sleep 8 & echo $! > bg.pid; echo ok"])
        XCTAssertEqual(r.status, 0)
        XCTAssertLessThan(Date().timeIntervalSince(start), 5)
        pids("bg.pid").forEach { kill($0, SIGKILL) }
    }

    /// Grandchildren that ignore SIGINT and SIGTERM, one in its own session, one double-forked daemon
    /// whose parent leaves after the tracker has had time to see it.
    private let stubbornTree = """
    use POSIX; $SIG{INT}='IGNORE'; $SIG{TERM}='IGNORE';
    sub note { open(my $f, '>>', 'tree.pid'); print $f "$$\\n"; close $f }
    note();
    if (fork() == 0) { note(); sleep 60; exit }
    if (fork() == 0) { POSIX::setsid(); note(); sleep 60; exit }
    if (fork() == 0) { POSIX::setsid(); if (fork()) { sleep 2; exit } note(); sleep 60; exit }
    print "ready\\n"; sleep 60;
    """

    func testStopKillsTheWholeTreeAndRecordsWhoAsked() throws {
        let (p, _, _) = try launch(["run", "--", "perl", "-e", stubbornTree])
        waitFor("tree") { self.pids("tree.pid").count == 4 && self.onlyRun?.process != nil }
        usleep(1_200_000)
        let run = try XCTUnwrap(onlyRun)
        XCTAssertTrue(store.canStop(run))
        try store.stop(run.id, by: "the test")
        waitFor("supervisor exit", timeout: 15) { !p.isRunning }
        let final = try XCTUnwrap(store.load(run.id))
        XCTAssertEqual(final.state, .cancelled)
        XCTAssertEqual(final.cancelledBy, "the test")
        XCTAssertFalse(final.needsAttention)
        waitFor("tree to die", timeout: 3) { !self.pids("tree.pid").contains(where: self.alive) }
    }

    /// A daemon that detaches instantly is found by the BEACON_RUN_ID environment marker. macOS only
    /// exposes the environment of non-Apple binaries, so this uses one we compile.
    func testStopFindsAnInstantlyDetachedDaemonByItsEnvironment() throws {
        let src = tmp.appendingPathComponent("d.c"), bin = tmp.appendingPathComponent("daemonize")
        try """
        #include <signal.h>
        #include <stdio.h>
        #include <stdlib.h>
        #include <unistd.h>
        int main(void) {
            signal(SIGINT, SIG_IGN); signal(SIGTERM, SIG_IGN);
            if (fork() == 0) { setsid(); if (fork()) _exit(0);
                FILE *f = fopen("daemon.pid", "w"); fprintf(f, "%d\\n", getpid()); fclose(f);
                for (int i = 0; i < 3; i++) close(i); sleep(60); _exit(0); }
            sleep(60);
        }
        """.write(to: src, atomically: true, encoding: .utf8)
        let cc = try launch(["clang", src.path, "-o", bin.path], executable: "/usr/bin/xcrun").0
        cc.waitUntilExit()
        XCTAssertEqual(cc.terminationStatus, 0)
        let (p, _, _) = try launch(["run", "--", bin.path])
        waitFor("daemon") { self.pids("daemon.pid").count == 1 && self.onlyRun?.process != nil }
        try store.stop(try XCTUnwrap(onlyRun?.id), by: "the test")
        waitFor("supervisor exit", timeout: 15) { !p.isRunning }
        waitFor("daemon to die", timeout: 3) { !self.pids("daemon.pid").contains(where: self.alive) }
        XCTAssertEqual(onlyRun?.state, .cancelled)
    }

    func testConcurrentRunsKeepSeparateRecords() throws {
        let procs = try (0..<12).map { i in try launch(["run", "--", "sh", "-c", "echo run\(i); exit \(i % 3)"]).0 }
        procs.forEach { $0.waitUntilExit() }
        let runs = store.loadAll()
        XCTAssertEqual(runs.count, 12)
        for r in runs {
            let i = try XCTUnwrap(r.argv.last.flatMap { $0.split(separator: ";").first?.dropFirst(8) }.flatMap { Int($0) })
            XCTAssertEqual(r.exitCode, Int32(i % 3))
            XCTAssertTrue(store.outputTail(r.id).contains("run\(i)"))
        }
    }

    func testDeadSupervisorMeansOutcomeUnknown() throws {
        let (p, _, _) = try launch(["run", "--", "sh", "-c", "sleep 30"])
        waitFor("child") { self.onlyRun?.process != nil }
        kill(p.processIdentifier, SIGKILL)
        p.waitUntilExit()
        let run = store.reconcile(try XCTUnwrap(onlyRun))
        XCTAssertEqual(run.state, .unknown)
        XCTAssertNil(run.exitCode)
        XCTAssertEqual(run.resultDescription, "Outcome unknown: no exit was recorded")
        // The orphaned child can still be stopped.
        if store.canStop(run) {
            try store.stop(run.id, by: "the test")
            XCTAssertEqual(store.load(run.id)?.state, .cancelled)
        }
        XCTAssertFalse(alive(run.process!.pid))
    }

    func testPIDReuseGuardNeverSignalsAStranger() throws {
        let victim = try launch(["30"], executable: "/bin/sleep").0
        defer { victim.terminate() }
        let real = try XCTUnwrap(ProcessTree.identity(of: victim.processIdentifier))
        let stale = ProcessIdentity(pid: real.pid, startTime: real.startTime - 5_000_000)
        XCTAssertFalse(ProcessTree.isAlive(stale))
        XCTAssertFalse(ProcessTree.signal(stale, SIGKILL))
        var r = RunRecord(kind: .command, directory: project.path, projectPath: project.path, projectName: "p", commandLine: "x")
        r.supervisor = stale; r.process = stale
        try store.create(r)
        XCTAssertFalse(store.canStop(store.reconcile(r)))
        XCTAssertThrowsError(try store.stop(r.id, by: "test"))
        XCTAssertTrue(victim.isRunning)
    }

    func testHeadlessLaunchSurvivesTheCaller() throws {
        let id = try RunLauncher.startHeadless(beacon: beacon, commandLine: "echo from-app; exit 2", directory: project.path,
                                               label: "Saved", store: store, argv: ["/bin/sh", "-c", "echo from-app; exit 2"])
        waitFor("headless run") { self.store.load(id)?.state == .failed }
        XCTAssertEqual(store.load(id)?.context.headless, true)
        XCTAssertEqual(store.load(id)?.commandLine, "echo from-app; exit 2")
        XCTAssertTrue(store.outputTail(id).contains("from-app"))
    }

    // MARK: on a real PTY (script(1) provides the terminal)

    func testPTYKeepsATerminalAndPassesExitCode() throws {
        let (p, out, _) = try launch(["-q", "/dev/null", beacon, "run", "--", "sh", "-c", "test -t 0 && test -t 1 && echo IS_TTY; exit 5"],
                                     executable: "/usr/bin/script", stdin: Pipe())
        let text = String(decoding: out.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self)
        p.waitUntilExit()
        XCTAssertTrue(text.contains("IS_TTY"), text)
        XCTAssertEqual(p.terminationStatus, 5)
        XCTAssertNotNil(onlyRun?.context.tty)
    }

    func testCtrlCInTheTerminalIsCancelled() throws {
        let input = Pipe()
        let (p, _, _) = try launch(["-q", "/dev/null", beacon, "run", "--", "sh", "-c", "echo up; sleep 30"],
                                   executable: "/usr/bin/script", stdin: input)
        waitFor("output") { self.onlyRun?.lastEvent == "up" }
        input.fileHandleForWriting.write(Data([3]))
        waitFor("exit") { self.onlyRun?.state != .running }
        XCTAssertEqual(onlyRun?.state, .cancelled)
        XCTAssertEqual(onlyRun?.cancelledBy, "Ctrl-C in the terminal")
        try? input.fileHandleForWriting.close()
        waitFor("script to end") { !p.isRunning }
    }
}
