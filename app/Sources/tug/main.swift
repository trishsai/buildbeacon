import Foundation
import TugCore

let usage = """
tug \(TugVersion.string) — Sleevetug's run recorder

  tug <command…>                                            run and record a command
  tug run [--project NAME] [--label NAME] -- <command…>     the same, spelled out
  tug list [--all] [--json]                                 recent runs
  tug show <id> [--log]                                     one run with its history
  tug why [<id>] [--json]                                   errors, what changed since it last passed, flakiness
  tug away [--since 2h] [--json]                            what happened while you were away
  tug next [--json] [--dry-run]                             go back to the run that needs you most
  tug stop <id>                                             stop a command Sleevetug started
  tug saved [run <name> | add [--deck] <name> -- <command…> | deck <name> on|off | remove <name>]
  tug signal <working|needs|turn|done|fail|end> --tool NAME [--session ID] [--dir PATH] [--label NAME] [message]
  tug hooks install|uninstall|status claude|codex [--config FILE]
  tug hook claude|codex                                     (called by the agent, reads JSON on stdin)
  tug --help | --version

Records live in \(TugHome.url().path) (override: SLEEVETUG_HOME).
"""

func fail(_ message: String, _ code: Int32 = 2) -> Never {
    fputs("tug: \(message)\n", stderr)
    exit(code)
}

var args = Array(CommandLine.arguments.dropFirst())
let store = TugStore()

func selfPath() -> String {
    var size: UInt32 = 4096
    var buf = [CChar](repeating: 0, count: Int(size))
    _NSGetExecutablePath(&buf, &size)
    return URL(fileURLWithPath: String(cString: buf)).resolvingSymlinksInPath().path
}

func duration(_ t: TimeInterval) -> String {
    let s = Int(t) // whole seconds passed, as the app shows it
    if s < 60 { return s < 1 ? "<1s" : "\(s)s" }
    if s < 3600 { return "\(s / 60)m\(s % 60)s" }
    return "\(s / 3600)h\(s % 3600 / 60)m"
}

/// "90s", "30m", "2h", "1d".
func span(_ text: String) -> TimeInterval? {
    let units: [Character: Double] = ["s": 1, "m": 60, "h": 3600, "d": 86400]
    guard let u = text.last, let scale = units[u], let n = Double(text.dropLast()), n > 0 else { return nil }
    return n * scale
}

func printJSON<T: Encodable>(_ value: T) {
    print(String(decoding: (try? TugJSON.encoder(pretty: true).encode(value)) ?? Data("null".utf8), as: UTF8.self))
}

/// Takes `--name value` out of `args`.
func option(_ name: String, in args: inout [String]) -> String? {
    guard let i = args.firstIndex(of: name) else { return nil }
    guard args.count > i + 1 else { fail("\(name) needs a value") }
    let value = args[i + 1]
    args.removeSubrange(i...(i + 1))
    return value
}

func flag(_ name: String, in args: inout [String]) -> Bool {
    guard let i = args.firstIndex(of: name) else { return false }
    args.remove(at: i)
    return true
}

func existingRun(_ partial: String) -> RunRecord {
    guard let id = store.resolve(partial), let r = store.load(id) else { fail("no such run", 1) }
    return store.reconcile(r)
}

func finishLikeChild(_ r: Supervisor.Result) -> Never {
    if let s = r.signal, [SIGINT, SIGTERM, SIGHUP, SIGPIPE, SIGKILL].contains(s) {
        signal(s, SIG_DFL)
        raise(s)
    }
    exit(r.exitCode)
}

func runCommand(_ rest: [String]) -> Never {
    var rest = rest
    var request = RunRequest(argv: [])
    while let a = rest.first {
        rest.removeFirst()
        func value() -> String {
            guard !rest.isEmpty else { fail("\(a) needs a value") }
            return rest.removeFirst()
        }
        switch a {
        case "--": request.argv = rest; rest = []
        case "--project": request.project = value()
        case "--label": request.label = value()
        case "--headless": request.headless = true
        case "--id": request.id = value()
        case "--display": request.display = value()
        case "--saved-id": request.savedCommandID = value()
        default:
            if a.hasPrefix("-") { fail("unknown option \(a) (put the command after --)") }
            request.argv = [a] + rest; rest = []
        }
    }
    guard !request.argv.isEmpty else { fail("nothing to run. Usage: tug run -- <command…>") }
    do {
        let result = try Supervisor(request, store: store).run()
        store.prune(store.loadSettings())
        finishLikeChild(result)
    } catch {
        // Recording must never stop the user's command from running.
        fputs("tug: cannot record this run (\(error.localizedDescription)); running it unrecorded\n", stderr)
        let cargs: [UnsafeMutablePointer<CChar>?] = request.argv.map { strdup($0) } + [nil]
        execvp(request.argv[0], cargs)
        fail("cannot run \(request.argv[0])", 127)
    }
}

func isProgram(_ word: String) -> Bool {
    if word.contains("/") { return FileManager.default.isExecutableFile(atPath: word) }
    return (ProcessInfo.processInfo.environment["PATH"] ?? "").split(separator: ":")
        .contains { FileManager.default.isExecutableFile(atPath: "\($0)/\(word)") }
}

// MARK: why, away, next, signal

struct Why: Encodable {
    var run: RunRecord
    var changes: ChangesSincePass?
    var history: RunHistory?
}

func why(_ rest: [String]) {
    var rest = rest
    let json = flag("--json", in: &rest)
    let runs = store.loadAllReconciled()
    let run: RunRecord
    if let partial = rest.first {
        run = existingRun(partial)
    } else {
        let here = ProjectIdentity.identify(FileManager.default.currentDirectoryPath).path
        let failed = runs.filter { $0.kind == .command && $0.state == .failed }
        // A failure that a later run of the same command got past is old news.
        let open = failed.filter { f in !runs.contains { $0.state == .succeeded && RunHistory.key($0) == RunHistory.key(f) && $0.startedAt > f.startedAt } }
        guard let latest = open.first(where: { $0.projectPath == here }) ?? open.first ?? failed.first else { fail("no failed command on record", 1) }
        run = latest
    }
    let changes = ChangesSincePass.compute(for: run, in: runs)
    let history = RunHistory.of(run, in: runs)
    if json { return printJSON(Why(run: run, changes: changes, history: history)) }

    print("\(run.title)  (\(run.projectName))\n  \(run.state.label): \(run.resultDescription)")
    if !run.errorLines.isEmpty { print("\nErrors:"); run.errorLines.forEach { print("  \($0.text)") } }
    if let c = changes {
        if let reason = c.reason {
            print("\nSince it last passed: \(reason)")
        } else {
            print("\nSince it last passed (\(c.passDate?.formatted(date: .abbreviated, time: .shortened) ?? "?"), \(c.passSHA?.prefix(7) ?? "?")):")
            if !c.commits.isEmpty { print("  Commits:"); c.commits.forEach { print("    \($0.sha)  \($0.subject)") } }
            if c.commitsTruncated { print("    …and more") }
            if !c.files.isEmpty {
                print("  Files:")
                c.files.forEach { f in print("    \(f.path)  " + (f.added.map { "+\($0) -\(f.removed ?? 0)" } ?? "binary")) }
            }
            if !c.uncommitted.isEmpty { print("  Uncommitted when it failed:"); c.uncommitted.forEach { print("    \($0)") } }
            if let note = c.note { print("  \(note)") }
        }
    }
    if let h = history {
        print("\nHistory: " + h.outcomes.map { $0.state == .succeeded ? "✓" : $0.state == .failed ? "✗" : "–" }.joined()
              + (h.typicalSeconds.map { "  typically \(duration($0))" } ?? ""))
        print(h.flaky ? "Flaky: yes. The same code has both passed and failed (\(h.flakyRuns.joined(separator: ", ")))."
                      : "Flaky: no record of the same code both passing and failing.")
    }
}

func away(_ rest: [String]) {
    var rest = rest
    let json = flag("--json", in: &rest)
    let now = Date()
    let window: AwayWindow, described: String
    if let text = option("--since", in: &rest) {
        guard let seconds = span(text) else { fail("--since takes a time like 30m, 2h or 1d") }
        window = AwayWindow(from: now.addingTimeInterval(-seconds), to: now); described = "In the last \(text)"
    } else if let last = store.lastAway() {
        window = last; described = "While you were away (\(duration(last.to.timeIntervalSince(last.from))))"
    } else {
        window = AwayWindow(from: now.addingTimeInterval(-3600), to: now); described = "In the last hour"
    }
    let digest = CatchUp.build(store.loadAllReconciled(), from: window.from, to: window.to, now: now)
    if json { return printJSON(digest) }
    print(described + ":")
    func list(_ title: String, _ items: [CatchUp.Item]) {
        guard !items.isEmpty else { return }
        print("\n\(title)")
        for i in items {
            let waiting = i.waitingSeconds.map { " (waiting \(duration($0)))" } ?? ""
            let times = i.times.map { ", \($0) runs" } ?? ""
            print("  \(i.project): \(i.title)\(waiting)\(times)\n    \(i.message)")
        }
    }
    list("Needs you", digest.needsYou); list("Failed", digest.failed); list("Finished", digest.finished); list("Still running", digest.running)
    if digest.isEmpty { print("  Nothing finished, failed or asked for you.") }
}

struct Next: Encodable {
    var run: RunRecord?
    var outcome: ReturnOutcome
}

func next(_ rest: [String]) {
    var rest = rest
    let json = flag("--json", in: &rest), dry = flag("--dry-run", in: &rest)
    guard let top = store.loadAllReconciled().byUrgency.first else {
        if json { return printJSON(Next(run: nil, outcome: ReturnOutcome(success: true, message: "Nothing needs you"))) }
        return print("Nothing needs you.")
    }
    let outcome = dry ? ReturnOutcome(success: true, message: "Would return to it (dry run)") : ReturnRouter.perform(for: top, home: store.root)
    // Seen, so the next press moves on. A waiting request stays until it is answered.
    if !dry && outcome.success && top.state != .needsInput { store.update(top.id) { $0.acknowledgedAt = Date() } }
    if json { return printJSON(Next(run: top, outcome: outcome)) }
    print("\(top.projectName): \(top.title)\n  \(top.resultDescription)\n  \(outcome.message)")
    if !outcome.success { exit(1) }
}

func signalCommand(_ rest: [String]) {
    var rest = rest
    let usage = "usage: tug signal <\(ToolSignal.allCases.map(\.rawValue).joined(separator: "|"))> --tool \"Name\" [--session id] [--dir path] [message]"
    guard let first = rest.first, let kind = ToolSignal(rawValue: first) else { fail(usage) }
    rest.removeFirst()
    var words: [String] = []
    if let i = rest.firstIndex(of: "--") { words = Array(rest[(i + 1)...]); rest = Array(rest[..<i]) }
    let tool = option("--tool", in: &rest), session = option("--session", in: &rest), label = option("--label", in: &rest)
    let directory = option("--dir", in: &rest) ?? FileManager.default.currentDirectoryPath
    if let unknown = rest.first(where: { $0.hasPrefix("--") }) { fail("unknown option \(unknown)\n\(usage)") }
    guard let tool else { fail(usage) }
    let env = ProcessInfo.processInfo.environment
    let tty = [Int32(0), 1, 2].first { isatty($0) == 1 }.flatMap { ttyname($0).map { String(cString: $0) } }
    let context = ReturnContext(tty: tty, termProgram: env["TERM_PROGRAM"], termSessionID: env["TERM_SESSION_ID"],
                                itermSessionID: env["ITERM_SESSION_ID"], bundleID: env["__CFBundleIdentifier"], tmuxPane: env["TMUX_PANE"])
    do {
        let record = try store.report(SignalReport(signal: kind, tool: tool, session: session, directory: directory, label: label,
                                                   message: (rest + words).joined(separator: " "), context: context))
        if let record { print(record.id) }
    } catch { fail(error.localizedDescription, 1) }
}

// MARK: dispatch

switch args.first {
case nil, "--help", "-h", "help":
    print(usage)

case "--version", "-v", "version":
    print("tug \(TugVersion.string)")

case "run":
    runCommand(Array(args.dropFirst()))

case "why":
    why(Array(args.dropFirst()))

case "away":
    away(Array(args.dropFirst()))

case "next":
    next(Array(args.dropFirst()))

case "signal":
    signalCommand(Array(args.dropFirst()))

case "list":
    let all = args.contains("--all")
    var runs = store.loadAllReconciled()
    if !all { runs = Array(runs.prefix(20)) }
    if args.contains("--json") {
        printJSON(runs)
    } else if runs.isEmpty {
        print("No runs recorded yet. Try: tug echo hello")
    } else {
        for r in runs {
            print("\(r.id)  \(r.state.label.padding(toLength: 16, withPad: " ", startingAt: 0)) \(duration(r.elapsed).padding(toLength: 8, withPad: " ", startingAt: 0)) \(r.projectName): \(r.title)")
        }
    }

case "show":
    guard args.count > 1 else { fail("no such run", 1) }
    let r = existingRun(args[1])
    print("""
    \(r.title)
      id        \(r.id)
      project   \(r.projectName)  (\(r.projectPath))
      directory \(r.directory)
      command   \(r.commandLine)
      state     \(r.state.label): \(r.resultDescription)
      started   \(r.startedAt.formatted(date: .abbreviated, time: .standard))
      elapsed   \(duration(r.elapsed))
      last      \(r.lastEvent)
      return    \(r.context.tty ?? (r.context.headless ? "no terminal" : "unknown")) \(r.context.termProgram ?? "")
    """)
    if let tool = r.toolName { print("  reported  by \(tool) with tug signal") }
    if let g = r.git { print("  git       \(g.head?.prefix(7) ?? "no commits") \(g.branch ?? "(detached)")\(g.dirty ? ", \(g.changedCount) uncommitted" : "")") }
    if let c = AgentResume.command(for: r) { print("  resume    \(c)") }
    if !r.errorLines.isEmpty { print("\nErrors:"); r.errorLines.forEach { print("  \($0.number): \($0.text)") } }
    if !r.relatedFiles.isEmpty { print("\nFiles:"); r.relatedFiles.forEach { print("  \($0.path)\($0.line.map { ":\($0)" } ?? "")") } }
    print("\nHistory:")
    for e in store.events(r.id) { print("  \(e.time.formatted(date: .omitted, time: .standard))  \(e.message)") }
    if args.contains("--log") { print("\nOutput:\n" + store.outputTail(r.id)) }

case "stop":
    guard args.count > 1, let id = store.resolve(args[1]) else { fail("no such run", 1) }
    do {
        try store.stop(id, by: "tug stop")
        for _ in 0..<200 {
            if let r = store.load(id), r.state != .running, r.state != .unknown { print("\(r.state.label): \(r.resultDescription)"); exit(0) }
            usleep(100_000)
        }
        fail("stop requested, but the run has not finished yet", 1)
    } catch { fail(error.localizedDescription, 1) }

case "saved":
    var settings = store.loadSettings()
    let rest = Array(args.dropFirst())
    func save() { do { try store.saveSettings(settings) } catch { fail(error.localizedDescription, 1) } }
    switch rest.first {
    case nil, "list":
        if settings.savedCommands.isEmpty { print("No saved commands. Add one: tug saved add tests -- swift test") }
        for c in settings.savedCommands { print("\(c.name)\t\(c.command)\t(\(c.directory))\(c.isOnDeck ? "\ton deck" : "")") }
    case "add":
        let sep = rest.firstIndex(of: "--") ?? rest.endIndex
        var head = Array(rest[1..<max(1, sep)])
        let onDeck = flag("--deck", in: &head)
        guard head.count == 1, sep < rest.endIndex - 1 else { fail("usage: tug saved add [--deck] <name> -- <command…>") }
        let words = Array(rest[(sep + 1)...])
        // One argument is taken as a shell line; several are quoted as argv.
        let command = words.count == 1 ? words[0] : Shell.join(words)
        let old = settings.savedCommands.first { $0.name == head[0] }
        settings.savedCommands.removeAll { $0.name == head[0] }
        settings.savedCommands.append(SavedCommand(id: old?.id ?? UUID().uuidString, name: head[0], command: command,
                                                   directory: FileManager.default.currentDirectoryPath, onDeck: onDeck || old?.isOnDeck == true))
        save()
        print("Saved \(head[0])")
    case "deck":
        guard rest.count == 3, ["on", "off"].contains(rest[2]),
              let i = settings.savedCommands.firstIndex(where: { $0.name == rest[1] }) else { fail("usage: tug saved deck <name> on|off", 1) }
        settings.savedCommands[i].isOnDeck = rest[2] == "on"
        save()
    case "remove":
        guard rest.count > 1, settings.savedCommands.contains(where: { $0.name == rest[1] }) else { fail("no such saved command", 1) }
        settings.savedCommands.removeAll { $0.name == rest[1] }
        save()
    case "run":
        guard rest.count > 1, let c = settings.savedCommands.first(where: { $0.name == rest[1] }) else { fail("no such saved command", 1) }
        guard FileManager.default.changeCurrentDirectoryPath(c.directory) else { fail("folder does not exist: \(c.directory)", 1) }
        runCommand(["--label", c.name, "--saved-id", c.id, "--display", c.command, "--", Shell.userShell, "-lc", c.command])
    default:
        fail("usage: tug saved [list | add | deck | remove | run]")
    }

case "hook":
    // Called by the agent: silent on stdout, always exit 0, never slow it down.
    signal(SIGALRM) { _ in _exit(0) }
    alarm(2)
    if args.count > 1, let provider = AgentProvider(rawValue: args[1]) {
        let payload = FileHandle.standardInput.readDataToEndOfFile()
        let request = try? HookHandler.handle(provider: provider, payload: payload, environment: ProcessInfo.processInfo.environment,
                                              store: store, agent: HookHandler.agentAncestor())
        // The one exception: an approval the user chose to answer from the app.
        if let request {
            alarm(UInt32(max(1, request.expiresAt.timeIntervalSinceNow)) + 5)
            if let answer = AnswerBroker.wait(request, store: store) { print(answer) }
        }
    }
    exit(0)

case "hooks":
    guard args.count > 2, let provider = AgentProvider(rawValue: args[2]) else { fail("usage: tug hooks install|uninstall|status claude|codex") }
    var config: URL?
    var command = selfPath()
    if let i = args.firstIndex(of: "--config"), args.count > i + 1 { config = URL(fileURLWithPath: args[i + 1]).standardizedFileURL }
    if let i = args.firstIndex(of: "--command"), args.count > i + 1 { command = args[i + 1] }
    let installer = HookInstaller(provider: provider, configURL: config, store: store)
    do {
        switch args[1] {
        case "install": print(try installer.install(tug: command))
        case "uninstall": print(try installer.uninstall())
        case "status":
            print("\(provider.displayName): \(installer.isInstalled ? "installed" : "not installed") (\(installer.configURL.path))")
            if installer.isOutdated { print("Installed by an earlier version. Run: tug hooks install \(provider.rawValue)") }
            if let seen = store.hookLastSeen()[provider.rawValue] {
                print("Last hook event received: \(seen.formatted())")
            } else if installer.isInstalled {
                print(provider == .codex ? "No event received yet. Run /hooks inside Codex and trust the Sleevetug hooks."
                                         : "No event received yet. New Claude Code sessions will report.")
            }
        default: fail("usage: tug hooks install|uninstall|status claude|codex")
        }
    } catch { fail(error.localizedDescription, 1) }

case .some(let word):
    // `tug npm test` is short for `tug run -- npm test`.
    if !word.hasPrefix("-") && isProgram(word) { runCommand(["--"] + args) }
    fail("unknown command \(word). See tug --help")
}
