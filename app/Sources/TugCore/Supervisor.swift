import CTugPTY
import Foundation

public struct RunRequest {
    public var argv: [String]
    public var directory: String
    public var id: String
    public var project: String?
    public var label: String?
    public var savedCommandID: String?
    /// Shown instead of the quoted argv (app-started shell commands).
    public var display: String?
    public var headless: Bool
    public var environment: [String: String]

    public init(argv: [String], directory: String = FileManager.default.currentDirectoryPath, id: String = RunRecord.newID(),
                project: String? = nil, label: String? = nil, savedCommandID: String? = nil, display: String? = nil,
                headless: Bool = false, environment: [String: String] = ProcessInfo.processInfo.environment) {
        self.argv = argv; self.directory = directory; self.id = id; self.project = project; self.label = label
        self.savedCommandID = savedCommandID; self.display = display; self.headless = headless; self.environment = environment
    }
}

private var signalPipeWrite: Int32 = -1
private func tugSignalHandler(_ sig: Int32) {
    let saved = errno
    var b = UInt8(truncatingIfNeeded: sig)
    _ = write(signalPipeWrite, &b, 1)
    errno = saved
}

private func install(_ sig: Int32, _ handler: @convention(c) (Int32) -> Void) {
    var sa = sigaction()
    sa.__sigaction_u.__sa_handler = handler
    sigemptyset(&sa.sa_mask)
    sa.sa_flags = 0
    sigaction(sig, &sa, nil)
}

/// Runs one command in the foreground of the calling process and records it.
/// Owns process-wide signal handlers, so it is meant for the `tug` executable.
public final class Supervisor {
    public struct Result { public var exitCode: Int32; public var signal: Int32? }

    private let request: RunRequest
    private let store: TugStore
    private let settings: TugSettings
    private var analyzer = OutputAnalyzer()
    private var log: CappedLog?
    private var dirty = false
    private var lastSave = Date.distantPast
    private var lastOutputAt: Date?
    private var errorEvents = 0

    public init(_ request: RunRequest, store: TugStore = TugStore()) {
        self.request = request; self.store = store; self.settings = store.loadSettings()
    }

    public func run() throws -> Result {
        let env = request.environment
        let project = ProjectIdentity.identify(request.directory)
        let name = request.project ?? settings.projects[project.path]?.label ?? project.name
        var record = RunRecord(id: request.id, kind: .command, directory: URL(fileURLWithPath: request.directory).standardizedFileURL.path,
                               projectPath: project.path, projectName: name, argv: request.argv,
                               commandLine: request.display ?? Shell.join(request.argv))
        record.label = request.label
        record.savedCommandID = request.savedCommandID
        record.supervisor = ProcessTree.identity(of: getpid())
        record.parentRunID = env["TUG_RUN_ID"]

        // Terminal wiring.
        let inTTY = !request.headless && isatty(0) == 1
        let outTTY = !request.headless && isatty(1) == 1
        let errTTY = !request.headless && isatty(2) == 1
        let usePTY = outTTY
        var keyboard: Int32 = -1
        if usePTY { keyboard = inTTY ? 0 : open("/dev/tty", O_RDWR | O_CLOEXEC) }
        let foreground = keyboard >= 0 && tcgetpgrp(keyboard) == getpgrp()
        let shareGroup = !usePTY && (inTTY || errTTY)

        if request.headless {
            record.context = ReturnContext(headless: true)
        } else {
            let ttyFD: Int32? = inTTY ? 0 : outTTY ? 1 : errTTY ? 2 : nil
            record.context = ReturnContext(
                tty: ttyFD.flatMap { ttyname($0).map { String(cString: $0) } },
                termProgram: env["TERM_PROGRAM"], termSessionID: env["TERM_SESSION_ID"],
                itermSessionID: env["ITERM_SESSION_ID"], bundleID: env["__CFBundleIdentifier"], tmuxPane: env["TMUX_PANE"])
        }
        try store.create(record)
        log = CappedLog(url: store.outputURL(record.id), maxBytes: settings.maxLogBytes)
        store.append(RunEvent(kind: .started, message: record.commandLine), to: record.id)

        // Signals arrive as bytes on a pipe.
        var sigPipe: [Int32] = [0, 0]
        pipe(&sigPipe)
        for fd in sigPipe { _ = fcntl(fd, F_SETFD, FD_CLOEXEC); _ = fcntl(fd, F_SETFL, O_NONBLOCK) }
        signalPipeWrite = sigPipe[1]
        for s in [SIGINT, SIGTERM, SIGHUP, SIGQUIT, SIGWINCH, SIGUSR1, SIGCHLD, SIGCONT] { install(s, tugSignalHandler) }
        signal(SIGPIPE, SIG_IGN)
        signal(SIGTTOU, SIG_IGN)

        var outPipe: [Int32] = [-1, -1], errPipe: [Int32] = [-1, -1]
        var childIn: Int32 = 0, childOut: Int32 = -1, childErr: Int32 = -1
        var devNull: Int32 = -1
        if request.headless { devNull = open("/dev/null", O_RDONLY | O_CLOEXEC); childIn = devNull }
        else if usePTY && inTTY { childIn = -1 }
        if !outTTY { pipe(&outPipe); childOut = outPipe[1] }
        // Off the PTY, stderr is always teed through a pipe: recording errors matters more than its colour.
        if !(usePTY && errTTY) { pipe(&errPipe); childErr = errPipe[1] }
        for fd in outPipe + errPipe where fd >= 0 { _ = fcntl(fd, F_SETFD, FD_CLOEXEC) }

        var childEnv = env
        childEnv["TUG_RUN_ID"] = record.id
        let cargs: [UnsafeMutablePointer<CChar>?] = request.argv.map { strdup($0) } + [nil]
        let cenv: [UnsafeMutablePointer<CChar>?] = childEnv.map { strdup("\($0.key)=\($0.value)") } + [nil]
        defer { (cargs + cenv).forEach { free($0) } }

        var master: Int32 = -1
        var pid: pid_t = 0
        let spawnError = tug_spawn(request.argv.first ?? "", cargs, cenv, request.directory, childIn, childOut, childErr,
                                      usePTY ? 1 : 0, (!usePTY && !shareGroup) ? 1 : 0, keyboard, &master, &pid)
        if outPipe[1] >= 0 { close(outPipe[1]) }
        if errPipe[1] >= 0 { close(errPipe[1]) }
        if devNull >= 0 { close(devNull) }

        if spawnError != 0 {
            let code: Int32 = spawnError == ENOENT ? 127 : 126
            let message = "tug: cannot run \(request.argv.first ?? ""): \(String(cString: strerror(spawnError)))"
            fputs(message + "\n", stderr)
            log?.append(Data((message + "\n").utf8))
            store.update(record.id) {
                $0.state = .failed; $0.exitCode = code; $0.endedAt = Date(); $0.stateChangedAt = Date()
                $0.lastEvent = message; $0.lastEventAt = Date(); $0.errorLines = [OutputLine(number: 1, text: message)]
            }
            store.append(RunEvent(kind: .exited, message: message), to: record.id)
            return Result(exitCode: code)
        }

        let childID = ProcessTree.identity(of: pid) ?? ProcessIdentity(pid: pid, startTime: 0)
        store.update(record.id) { $0.process = childID }
        // The repository's state, read beside the command so starting it is never delayed.
        let gitRead = DispatchGroup()
        DispatchQueue.global(qos: .userInitiated).async(group: gitRead) { [store, record] in
            store.supersede(by: record)
        }
        DispatchQueue.global(qos: .userInitiated).async(group: gitRead) { [store, id = record.id, directory = record.directory] in
            if let git = GitCapture.capture(directory: directory) { store.update(id) { $0.git = git } }
        }
        let tracker = ProcessTracker(root: childID, ownsSession: !shareGroup, runID: record.id)

        var original = termios()
        var rawActive = false
        func enterRaw() {
            guard foreground, keyboard >= 0, tcgetattr(keyboard, &original) == 0 else { return }
            var raw = original
            cfmakeraw(&raw)
            rawActive = tcsetattr(keyboard, TCSANOW, &raw) == 0
        }
        func leaveRaw() { if rawActive { tcsetattr(keyboard, TCSADRAIN, &original); rawActive = false } }
        enterRaw()
        defer { leaveRaw() }

        var outFD: Int32 = outPipe[0]
        var errFD: Int32 = errPipe[0]
        var ptyFD = master
        if ptyFD >= 0 { _ = fcntl(ptyFD, F_SETFL, O_NONBLOCK) }
        var keyboardFD: Int32 = (usePTY && foreground) ? keyboard : -1
        var pendingInput = Data()

        var status: Int32 = 0
        var reaped = false
        var reapedAt = Date.distantPast
        var interruptedAt: Date?
        var cancelBy: String?
        var stage = 0
        var stageAt = Date.distantPast
        var lastScan = Date.distantPast
        let grace = StopGrace.seconds
        var buffer = [UInt8](repeating: 0, count: 32 * 1024)

        func beginCancel(_ by: String, first: Int32 = SIGINT) {
            guard cancelBy == nil else { return }
            cancelBy = by
            store.append(RunEvent(kind: .cancelRequested, message: "Stop requested by \(by)"), to: record.id)
            tracker.refresh(deep: true)
            tracker.signal(first)
            if first != SIGINT { tracker.signal(SIGCONT) }
            stage = 1; stageAt = Date()
        }

        /// Returns false once the stream is finished.
        func pump(_ fd: Int32, to: Int32?) -> Bool {
            let n = read(fd, &buffer, buffer.count)
            if n < 0 { return errno == EINTR || errno == EAGAIN }
            if n == 0 { return false }
            let data = Data(buffer[0..<n])
            var delivered = true
            if let to { delivered = FileIO.writeAll(to, data) || request.headless }
            consume(data, record.id)
            // Downstream closed (`| head`): close our end so the child sees SIGPIPE as it would natively.
            return delivered
        }

        while true {
            if !reaped {
                let r = waitpid(pid, &status, WNOHANG | WUNTRACED)
                if r == pid {
                    if status & 0x7f == 0x7f {
                        // Child stopped on its own PTY: suspend with it, resume it when we are resumed.
                        // Without a PTY the terminal stops and continues both of us itself.
                        if usePTY {
                            leaveRaw()
                            kill(getpid(), SIGSTOP)
                            enterRaw()
                            kill(-pid, SIGCONT)
                        }
                    } else {
                        reaped = true; reapedAt = Date()
                    }
                }
            }
            if reaped {
                if cancelBy != nil {
                    tracker.refresh()
                    if !tracker.hasLiveMembers { tracker.refresh(deep: true) }
                    if !tracker.hasLiveMembers || stage > 3 { break }
                } else if outFD < 0 && errFD < 0 && ptyFD < 0 {
                    break
                }
            }

            var fds: [pollfd] = [pollfd(fd: sigPipe[0], events: Int16(POLLIN), revents: 0)]
            for fd in [outFD, errFD] where fd >= 0 { fds.append(pollfd(fd: fd, events: Int16(POLLIN), revents: 0)) }
            if ptyFD >= 0 { fds.append(pollfd(fd: ptyFD, events: Int16(POLLIN | (pendingInput.isEmpty ? 0 : POLLOUT)), revents: 0)) }
            if keyboardFD >= 0 && pendingInput.count < 65536 { fds.append(pollfd(fd: keyboardFD, events: Int16(POLLIN), revents: 0)) }
            let ready = poll(&fds, nfds_t(fds.count), reaped || cancelBy != nil ? 50 : 250)

            var gotOutput = false
            if ready > 0 {
                for p in fds where p.revents != 0 {
                    if p.fd == sigPipe[0] {
                        var sigs = [UInt8](repeating: 0, count: 64)
                        let n = read(sigPipe[0], &sigs, 64)
                        for s in sigs.prefix(max(0, n)).map(Int32.init) {
                            switch s {
                            case SIGWINCH:
                                if ptyFD >= 0 && keyboard >= 0 { _ = tug_copy_winsize(keyboard, ptyFD); tracker.signal(SIGWINCH) }
                            case SIGUSR1:
                                if let req = store.stopRequest(record.id) { beginCancel(req.by) }
                            case SIGINT, SIGQUIT:
                                interruptedAt = Date()
                                // In a shared process group the terminal already delivered it to the child.
                                if !shareGroup { tracker.refresh(); tracker.signal(s) }
                            case SIGTERM:
                                beginCancel("SIGTERM to tug", first: SIGTERM)
                            case SIGHUP:
                                keyboardFD = -1; rawActive = false
                                beginCancel("closing the terminal", first: SIGHUP)
                            case SIGCONT:
                                if usePTY && foreground { leaveRaw(); enterRaw() }
                            default: break
                            }
                        }
                    } else if p.fd == outFD {
                        gotOutput = true
                        if !pump(outFD, to: request.headless ? nil : 1) { close(outFD); outFD = -1 }
                    } else if p.fd == errFD {
                        gotOutput = true
                        if !pump(errFD, to: request.headless ? nil : 2) { close(errFD); errFD = -1 }
                    } else if p.fd == ptyFD {
                        if p.revents & Int16(POLLOUT) != 0 && !pendingInput.isEmpty {
                            let n = pendingInput.withUnsafeBytes { write(ptyFD, $0.baseAddress, $0.count) }
                            if n > 0 { pendingInput.removeFirst(n) }
                        }
                        if p.revents & Int16(POLLIN | POLLHUP | POLLERR) != 0 {
                            gotOutput = true
                            if !pump(ptyFD, to: 1) { close(ptyFD); ptyFD = -1 }
                        }
                    } else if p.fd == keyboardFD {
                        let n = read(keyboardFD, &buffer, 4096)
                        if n > 0 {
                            let bytes = buffer[0..<n]
                            if ptyFD >= 0 && bytes.contains(3) {
                                var t = termios()
                                if tcgetattr(ptyFD, &t) == 0 && t.c_lflag & tcflag_t(ISIG) != 0 { interruptedAt = Date() }
                            }
                            pendingInput.append(contentsOf: bytes)
                            let w = pendingInput.withUnsafeBytes { write(ptyFD, $0.baseAddress, $0.count) }
                            if w > 0 { pendingInput.removeFirst(w) }
                        } else if n == 0 || (errno != EINTR && errno != EAGAIN) {
                            keyboardFD = -1
                        }
                    }
                }
            }

            let now = Date()
            if cancelBy != nil {
                if stage == 1 && now.timeIntervalSince(stageAt) >= grace {
                    tracker.refresh(deep: true); tracker.signal(SIGTERM); tracker.signal(SIGCONT); stage = 2; stageAt = now
                } else if stage == 2 && now.timeIntervalSince(stageAt) >= grace {
                    tracker.refresh(deep: true); tracker.signal(SIGKILL); stage = 3; stageAt = now
                } else if stage >= 3 && now.timeIntervalSince(stageAt) >= 1 {
                    tracker.refresh(deep: true); tracker.signal(SIGKILL); stage += 1; stageAt = now
                }
            } else if !reaped && now.timeIntervalSince(lastScan) >= 0.5 {
                tracker.refresh(); lastScan = now
            }
            if dirty && now.timeIntervalSince(lastSave) >= 0.5 { saveProgress(record.id) }
            // A background grandchild may keep the pipes open: don't wait for it.
            if reaped && cancelBy == nil && !gotOutput && now.timeIntervalSince(reapedAt) > 0.3 { break }
        }
        leaveRaw()

        // Whatever is still buffered.
        for (fd, to) in [(outFD, Int32(1)), (errFD, Int32(2)), (ptyFD, Int32(1))] where fd >= 0 {
            _ = fcntl(fd, F_SETFL, O_NONBLOCK)
            var rounds = 0
            while rounds < 256 {
                rounds += 1
                var p = pollfd(fd: fd, events: Int16(POLLIN), revents: 0)
                if poll(&p, 1, 0) <= 0 || !pump(fd, to: request.headless ? nil : to) { break }
            }
            close(fd)
        }
        close(sigPipe[0]); signalPipeWrite = -1; close(sigPipe[1])

        // Outcome.
        let termSignal: Int32? = (reaped && status & 0x7f != 0) ? status & 0x7f : nil
        let code: Int32 = !reaped ? 137 : termSignal.map { 128 + $0 } ?? (status >> 8) & 0xff
        if cancelBy == nil {
            if let t = interruptedAt, termSignal == SIGINT || code == 130 || (code != 0 && Date().timeIntervalSince(t) < 5) {
                cancelBy = "Ctrl-C in the terminal"
            } else if termSignal == SIGINT {
                cancelBy = "SIGINT"
            }
        }
        analyzer.finish()
        let final = analyzer
        let exitSignal = termSignal
        var summary = ""
        store.update(record.id) { r in
            r.endedAt = Date(); r.stateChangedAt = Date(); r.lastEventAt = Date()
            r.lastOutputAt = lastOutputAt
            r.errorLines = final.errorLines
            r.relatedFiles = final.relatedFiles(directory: r.directory, projectPath: r.projectPath)
            r.exitCode = exitSignal == nil ? code : nil
            r.signal = exitSignal
            if let by = cancelBy {
                r.state = .cancelled; r.cancelledBy = by
                r.lastEvent = "Cancelled by \(by)"
            } else if code == 0 && exitSignal == nil {
                r.state = .succeeded; r.errorLines = []
                r.lastEvent = final.lastLine ?? "Exited 0"
            } else {
                r.state = .failed
                r.lastEvent = final.errorLines.last?.text ?? final.lastLine ?? r.resultDescription
            }
            summary = r.resultDescription
        }
        store.append(RunEvent(kind: cancelBy != nil ? .cancelled : .exited, message: summary), to: record.id)
        // A very quick command can beat git; wait a moment rather than lose the record of its code.
        _ = gitRead.wait(timeout: .now() + 0.75)
        return Result(exitCode: code, signal: termSignal)
    }

    private func consume(_ data: Data, _ id: String) {
        log?.append(data)
        analyzer.consume(data)
        lastOutputAt = Date()
        dirty = true
        for line in analyzer.drainNewErrors() where errorEvents < 25 {
            errorEvents += 1
            store.append(RunEvent(kind: .error, message: line.text), to: id)
        }
    }

    private func saveProgress(_ id: String) {
        dirty = false
        lastSave = Date()
        let a = analyzer
        store.update(id) { r in
            guard r.state == .running else { return }
            r.lastOutputAt = lastOutputAt
            r.errorLines = a.errorLines
            if let line = a.errorLines.last?.text ?? a.lastLine, line != r.lastEvent {
                r.lastEvent = line; r.lastEventAt = lastOutputAt ?? Date()
            }
        }
    }
}
