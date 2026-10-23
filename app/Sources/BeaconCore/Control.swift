import CBeaconPTY
import Foundation

public enum BeaconError: LocalizedError {
    case message(String)
    public var errorDescription: String? { if case let .message(m) = self { return m }; return nil }
}

extension BeaconStore {
    /// Only commands BuildBeacon itself started can be stopped.
    public func canStop(_ r: RunRecord) -> Bool {
        guard r.kind == .command else { return false }
        if r.state == .running { return true }
        if r.state == .unknown, let p = r.process { return ProcessTree.isAlive(p) }
        return false
    }

    /// Asks the supervisor to stop its whole tree; if the supervisor is gone, does it directly (blocking).
    public func stop(_ id: String, by: String) throws {
        guard let r = load(id) else { throw BeaconError.message("No such run.") }
        guard r.kind == .command else { throw BeaconError.message("BuildBeacon did not start this agent session, so it will not stop it.") }
        if let s = r.supervisor, ProcessTree.isAlive(s), r.state == .running {
            try writeStopRequest(id, by: by)
            if !ProcessTree.signal(s, SIGUSR1) { throw BeaconError.message("Could not signal the supervisor.") }
            return
        }
        guard let child = r.process, ProcessTree.isAlive(child) else {
            _ = reconcile(r)
            throw BeaconError.message("This run is no longer running.")
        }
        let tracker = ProcessTracker(root: child, ownsSession: getsid(child.pid) == child.pid, runID: id)
        tracker.terminate()
        if tracker.hasLiveMembers { throw BeaconError.message("Some processes could not be stopped.") }
        update(id) {
            $0.state = .cancelled; $0.cancelledBy = by; $0.endedAt = Date(); $0.stateChangedAt = Date()
            $0.lastEvent = "Cancelled by \(by) (supervisor was already gone)"; $0.lastEventAt = Date()
        }
        append(RunEvent(kind: .cancelled, message: "Cancelled by \(by)"), to: id)
    }
}

public enum RunLauncher {
    /// Starts a detached `beacon run --headless`, so the run outlives whoever asked for it.
    @discardableResult
    public static func startHeadless(beacon: String, commandLine: String, directory: String, label: String? = nil,
                                     savedCommandID: String? = nil, store: BeaconStore = BeaconStore(),
                                     path: String? = nil, argv: [String]? = nil) throws -> String {
        var isDir: ObjCBool = false
        guard FileManager.default.fileExists(atPath: directory, isDirectory: &isDir), isDir.boolValue else {
            throw BeaconError.message("Folder does not exist: \(directory)")
        }
        guard !commandLine.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { throw BeaconError.message("Empty command.") }
        let id = RunRecord.newID()
        var args = [beacon, "run", "--headless", "--id", id, "--display", commandLine]
        if let label { args += ["--label", label] }
        if let savedCommandID { args += ["--saved-id", savedCommandID] }
        args += ["--"] + (argv ?? [Shell.userShell, "-lc", commandLine])

        var env = ProcessInfo.processInfo.environment
        for k in ["__CFBundleIdentifier", "BEACON_RUN_ID", "TERM_SESSION_ID", "ITERM_SESSION_ID", "TERM_PROGRAM", "XPC_SERVICE_NAME", "XPC_FLAGS"] { env[k] = nil }
        if let path { env["PATH"] = path }
        env["BUILDBEACON_HOME"] = store.root.path

        let cargs: [UnsafeMutablePointer<CChar>?] = args.map { strdup($0) } + [nil]
        let cenv: [UnsafeMutablePointer<CChar>?] = env.map { strdup("\($0.key)=\($0.value)") } + [nil]
        defer { (cargs + cenv).forEach { free($0) } }
        let null = open("/dev/null", O_RDWR | O_CLOEXEC)
        defer { close(null) }
        var pid: pid_t = 0
        let err = beacon_spawn(beacon, cargs, cenv, directory, null, null, null, 0, 1, -1, nil, &pid)
        guard err == 0 else { throw BeaconError.message("Could not start \(beacon): \(String(cString: strerror(err)))") }
        let child = pid
        DispatchQueue.global(qos: .background).async { var s: Int32 = 0; waitpid(child, &s, 0) }
        return id
    }
}
