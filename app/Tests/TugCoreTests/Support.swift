import XCTest
@testable import TugCore

class TugTestCase: XCTestCase {
    var tmp: URL!
    var project: URL!
    var store: TugStore!

    override func setUpWithError() throws {
        tmp = FileManager.default.temporaryDirectory.appendingPathComponent("tug-tests-\(UUID().uuidString)")
        project = tmp.appendingPathComponent("proj")
        try FileManager.default.createDirectory(at: project.appendingPathComponent(".git"), withIntermediateDirectories: true)
        store = TugStore(root: tmp.appendingPathComponent("home"))
        try store.prepare()
    }

    override func tearDownWithError() throws {
        // Never leave test processes behind.
        for r in store.loadAll() {
            if let c = r.process, r.kind == .command { ProcessTracker(root: c, ownsSession: false, runID: r.id).terminate(grace: 0.2) }
        }
        try? FileManager.default.removeItem(at: tmp)
    }

    var tug: String {
        Bundle(for: TugTestCase.self).bundleURL.deletingLastPathComponent().appendingPathComponent("tug").path
    }

    var environment: [String: String] {
        var e = ProcessInfo.processInfo.environment
        e["SLEEVETUG_HOME"] = store.root.path
        e["SLEEVETUG_STOP_GRACE"] = "0.5"
        e["TUG_RUN_ID"] = nil
        e["GIT_CONFIG_GLOBAL"] = "/dev/null"
        return e
    }

    /// Launches the real CLI with pipes.
    func launch(_ args: [String], executable: String? = nil, stdin: Pipe? = nil) throws -> (Process, Pipe, Pipe) {
        let p = Process(), out = Pipe(), err = Pipe()
        p.executableURL = URL(fileURLWithPath: executable ?? tug)
        p.arguments = args
        p.environment = environment
        p.currentDirectoryURL = project
        p.standardOutput = out; p.standardError = err
        p.standardInput = stdin ?? FileHandle.nullDevice
        try p.run()
        return (p, out, err)
    }

    func tugRun(_ args: [String], input: String? = nil) throws -> (status: Int32, out: String, err: String) {
        let pipe = input.map { _ in Pipe() }
        let (p, out, err) = try launch(args, stdin: pipe)
        if let input, let pipe { pipe.fileHandleForWriting.write(Data(input.utf8)); try pipe.fileHandleForWriting.close() }
        let o = out.fileHandleForReading.readDataToEndOfFile()
        let e = err.fileHandleForReading.readDataToEndOfFile()
        p.waitUntilExit()
        return (p.terminationStatus, String(decoding: o, as: UTF8.self), String(decoding: e, as: UTF8.self))
    }

    func waitFor(_ what: String, timeout: TimeInterval = 10, _ condition: () -> Bool) {
        let end = Date().addingTimeInterval(timeout)
        while Date() < end { if condition() { return }; usleep(50_000) }
        XCTFail("timed out waiting for \(what)")
    }

    var onlyRun: RunRecord? { store.loadAll().first }

    // MARK: a real repository

    @discardableResult
    func git(_ args: [String], in directory: URL) throws -> String {
        let p = Process(), out = Pipe()
        p.executableURL = URL(fileURLWithPath: "/usr/bin/git")
        p.arguments = ["-c", "user.name=Test", "-c", "user.email=test@example.invalid", "-c", "commit.gpgsign=false",
                       "-c", "init.defaultBranch=main", "-c", "core.hooksPath=/dev/null"] + args
        p.currentDirectoryURL = directory
        p.environment = ["HOME": tmp.path, "PATH": "/usr/bin:/bin", "GIT_CONFIG_GLOBAL": "/dev/null", "GIT_CONFIG_NOSYSTEM": "1"]
        p.standardOutput = out; p.standardError = FileHandle.nullDevice
        try p.run()
        let data = out.fileHandleForReading.readDataToEndOfFile()
        p.waitUntilExit()
        XCTAssertEqual(p.terminationStatus, 0, "git \(args.joined(separator: " "))")
        return String(decoding: data, as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines)
    }

    func makeRepository(_ name: String) throws -> URL {
        let url = tmp.appendingPathComponent(name)
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        try git(["init", "-q"], in: url)
        return url
    }

    func put(_ text: String, _ file: String, in directory: URL) throws {
        try text.write(to: directory.appendingPathComponent(file), atomically: true, encoding: .utf8)
    }

    @discardableResult
    func commit(_ message: String, in directory: URL) throws -> String {
        try git(["add", "-A"], in: directory)
        try git(["commit", "-qm", message], in: directory)
        return try git(["rev-parse", "HEAD"], in: directory)
    }

    /// A finished command record, for history questions.
    @discardableResult
    func finished(_ id: String, _ state: RunState, seconds: Double = 1, age: Double, command: String = "make test",
                  git context: GitContext? = nil, directory: String? = nil) throws -> RunRecord {
        let dir = directory ?? project.path
        var r = RunRecord(id: id, kind: .command, directory: dir, projectPath: dir, projectName: "p", commandLine: command,
                          startedAt: Date().addingTimeInterval(-age), state: state)
        r.endedAt = r.startedAt.addingTimeInterval(seconds); r.stateChangedAt = r.endedAt!; r.git = context
        try store.create(r)
        return r
    }

    func pids(_ file: String) -> [Int32] {
        ((try? String(contentsOf: project.appendingPathComponent(file), encoding: .utf8)) ?? "")
            .split(whereSeparator: \.isWhitespace).compactMap { Int32($0) }
    }

    func alive(_ pid: Int32) -> Bool { ProcessTree.info(pid).map { !$0.isZombie } ?? false }
}
