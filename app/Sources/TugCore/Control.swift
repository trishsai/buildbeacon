import CTugPTY
import Foundation

public enum TugError: LocalizedError {
    case message(String)
    public var errorDescription: String? { if case let .message(m) = self { return m }; return nil }
}

extension TugStore {
    /// Only commands Sleevetug itself started can be stopped.
    public func canStop(_ r: RunRecord) -> Bool {
        guard r.kind == .command else { return false }
        if r.state == .running { return true }
        if r.state == .unknown, let p = r.process { return ProcessTree.isAlive(p) }
        return false
    }

    /// Asks the supervisor to stop its whole tree; if the supervisor is gone, does it directly (blocking).
    public func stop(_ id: String, by: String) throws {
        guard let r = load(id) else { throw TugError.message("No such run.") }
        guard r.kind == .command else { throw TugError.message("Sleevetug did not start this agent session, so it will not stop it.") }
        if let s = r.supervisor, ProcessTree.isAlive(s), r.state == .running {
            try writeStopRequest(id, by: by)
            if !ProcessTree.signal(s, SIGUSR1) { throw TugError.message("Could not signal the supervisor.") }
            return
        }
        guard let child = r.process, ProcessTree.isAlive(child) else {
            _ = reconcile(r)
            throw TugError.message("This run is no longer running.")
        }
        let tracker = ProcessTracker(root: child, ownsSession: getsid(child.pid) == child.pid, runID: id)
        tracker.terminate()
        if tracker.hasLiveMembers { throw TugError.message("Some processes could not be stopped.") }
        update(id) {
            $0.state = .cancelled; $0.cancelledBy = by; $0.endedAt = Date(); $0.stateChangedAt = Date()
            $0.lastEvent = "Cancelled by \(by) (supervisor was already gone)"; $0.lastEventAt = Date()
        }
        append(RunEvent(kind: .cancelled, message: "Cancelled by \(by)"), to: id)
    }
}

public enum RunLauncher {
    /// Starts a detached `tug run --headless`, so the run outlives whoever asked for it.
    @discardableResult
    public static func startHeadless(tug: String, commandLine: String, directory: String, label: String? = nil,
                                     savedCommandID: String? = nil, store: TugStore = TugStore(),
                                     path: String? = nil, argv: [String]? = nil) throws -> String {
        var isDir: ObjCBool = false
        guard FileManager.default.fileExists(atPath: directory, isDirectory: &isDir), isDir.boolValue else {
            throw TugError.message("Folder does not exist: \(directory)")
        }
        guard !commandLine.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { throw TugError.message("Empty command.") }
        let id = RunRecord.newID()
        var args = [tug, "run", "--headless", "--id", id, "--display", commandLine]
        if let label { args += ["--label", label] }
        if let savedCommandID { args += ["--saved-id", savedCommandID] }
        args += ["--"] + (argv ?? [Shell.userShell, "-lc", commandLine])

        var env = ProcessInfo.processInfo.environment
        for k in ["__CFBundleIdentifier", "TUG_RUN_ID", "TERM_SESSION_ID", "ITERM_SESSION_ID", "TERM_PROGRAM", "XPC_SERVICE_NAME", "XPC_FLAGS"] { env[k] = nil }
        if let path { env["PATH"] = path }
        env["SLEEVETUG_HOME"] = store.root.path

        let cargs: [UnsafeMutablePointer<CChar>?] = args.map { strdup($0) } + [nil]
        let cenv: [UnsafeMutablePointer<CChar>?] = env.map { strdup("\($0.key)=\($0.value)") } + [nil]
        defer { (cargs + cenv).forEach { free($0) } }
        let null = open("/dev/null", O_RDWR | O_CLOEXEC)
        defer { close(null) }
        var pid: pid_t = 0
        let err = tug_spawn(tug, cargs, cenv, directory, null, null, null, 0, 1, -1, nil, &pid)
        guard err == 0 else { throw TugError.message("Could not start \(tug): \(String(cString: strerror(err)))") }
        let child = pid
        DispatchQueue.global(qos: .background).async { var s: Int32 = 0; waitpid(child, &s, 0) }
        return id
    }
}
