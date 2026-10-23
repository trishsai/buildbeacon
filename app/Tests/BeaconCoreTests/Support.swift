import XCTest
@testable import BeaconCore

class BeaconTestCase: XCTestCase {
    var tmp: URL!
    var project: URL!
    var store: BeaconStore!

    override func setUpWithError() throws {
        tmp = FileManager.default.temporaryDirectory.appendingPathComponent("beacon-tests-\(UUID().uuidString)")
        project = tmp.appendingPathComponent("proj")
        try FileManager.default.createDirectory(at: project.appendingPathComponent(".git"), withIntermediateDirectories: true)
        store = BeaconStore(root: tmp.appendingPathComponent("home"))
        try store.prepare()
    }

    override func tearDownWithError() throws {
        // Never leave test processes behind.
        for r in store.loadAll() {
            if let c = r.process, r.kind == .command { ProcessTracker(root: c, ownsSession: false, runID: r.id).terminate(grace: 0.2) }
        }
        try? FileManager.default.removeItem(at: tmp)
    }

    var beacon: String {
        Bundle(for: BeaconTestCase.self).bundleURL.deletingLastPathComponent().appendingPathComponent("beacon").path
    }

    var environment: [String: String] {
        var e = ProcessInfo.processInfo.environment
        e["BUILDBEACON_HOME"] = store.root.path
        e["BUILDBEACON_STOP_GRACE"] = "0.5"
        e["BEACON_RUN_ID"] = nil
        return e
    }

    /// Launches the real CLI with pipes.
    func launch(_ args: [String], executable: String? = nil, stdin: Pipe? = nil) throws -> (Process, Pipe, Pipe) {
        let p = Process(), out = Pipe(), err = Pipe()
        p.executableURL = URL(fileURLWithPath: executable ?? beacon)
        p.arguments = args
        p.environment = environment
        p.currentDirectoryURL = project
        p.standardOutput = out; p.standardError = err
        p.standardInput = stdin ?? FileHandle.nullDevice
        try p.run()
        return (p, out, err)
    }

    func beaconRun(_ args: [String], input: String? = nil) throws -> (status: Int32, out: String, err: String) {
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

    func pids(_ file: String) -> [Int32] {
        ((try? String(contentsOf: project.appendingPathComponent(file), encoding: .utf8)) ?? "")
            .split(whereSeparator: \.isWhitespace).compactMap { Int32($0) }
    }

    func alive(_ pid: Int32) -> Bool { ProcessTree.info(pid).map { !$0.isZombie } ?? false }
}
