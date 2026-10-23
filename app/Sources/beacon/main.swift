import BeaconCore
import Foundation

let usage = """
beacon \(BeaconVersion.string) — BuildBeacon's run recorder

  beacon run [--project NAME] [--label NAME] -- <command…>   run and record a command
  beacon list [--all] [--json]                              recent runs
  beacon show <id> [--log]                                  one run with its history
  beacon stop <id>                                          stop a command BuildBeacon started
  beacon saved [run <name> | add <name> -- <command…> | remove <name>]
  beacon hooks install|uninstall|status claude|codex [--config FILE]
  beacon hook claude|codex                                  (called by the agent, reads JSON on stdin)
  beacon --help | --version

Records live in \(BeaconHome.url().path) (override: BUILDBEACON_HOME).
"""

func fail(_ message: String, _ code: Int32 = 2) -> Never {
    fputs("beacon: \(message)\n", stderr)
    exit(code)
}

var args = Array(CommandLine.arguments.dropFirst())
let store = BeaconStore()

func selfPath() -> String {
    var size: UInt32 = 4096
    var buf = [CChar](repeating: 0, count: Int(size))
    _NSGetExecutablePath(&buf, &size)
    return URL(fileURLWithPath: String(cString: buf)).resolvingSymlinksInPath().path
}

func duration(_ t: TimeInterval) -> String {
    let s = Int(t)
    if s < 60 { return "\(s)s" }
    if s < 3600 { return "\(s / 60)m\(s % 60)s" }
    return "\(s / 3600)h\(s % 3600 / 60)m"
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
    guard !request.argv.isEmpty else { fail("nothing to run. Usage: beacon run -- <command…>") }
    do {
        let result = try Supervisor(request, store: store).run()
        store.prune(store.loadSettings())
        finishLikeChild(result)
    } catch {
        // Recording must never stop the user's command from running.
        fputs("beacon: cannot record this run (\(error.localizedDescription)); running it unrecorded\n", stderr)
        let cargs: [UnsafeMutablePointer<CChar>?] = request.argv.map { strdup($0) } + [nil]
        execvp(request.argv[0], cargs)
        fail("cannot run \(request.argv[0])", 127)
    }
}

switch args.first {
case nil, "--help", "-h", "help":
    print(usage)

case "--version", "-v", "version":
    print("beacon \(BeaconVersion.string)")

case "run":
    runCommand(Array(args.dropFirst()))

case "list":
    let all = args.contains("--all")
    var runs = store.loadAllReconciled()
    if !all { runs = Array(runs.prefix(20)) }
    if args.contains("--json") {
        print(String(decoding: (try? BeaconJSON.encoder(pretty: true).encode(runs)) ?? Data("[]".utf8), as: UTF8.self))
    } else if runs.isEmpty {
        print("No runs recorded yet. Try: beacon run -- echo hello")
    } else {
        for r in runs {
            print("\(r.id)  \(r.state.label.padding(toLength: 16, withPad: " ", startingAt: 0)) \(duration(r.elapsed).padding(toLength: 8, withPad: " ", startingAt: 0)) \(r.projectName): \(r.title)")
        }
    }

case "show":
    guard args.count > 1, let id = store.resolve(args[1]), let loaded = store.load(id) else { fail("no such run", 1) }
    let r = store.reconcile(loaded)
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
    if let c = AgentResume.command(for: r) { print("  resume    \(c)") }
    if !r.errorLines.isEmpty { print("\nErrors:"); r.errorLines.forEach { print("  \($0.number): \($0.text)") } }
    if !r.relatedFiles.isEmpty { print("\nFiles:"); r.relatedFiles.forEach { print("  \($0.path)\($0.line.map { ":\($0)" } ?? "")") } }
    print("\nHistory:")
    for e in store.events(id) { print("  \(e.time.formatted(date: .omitted, time: .standard))  \(e.message)") }
    if args.contains("--log") { print("\nOutput:\n" + store.outputTail(id)) }

case "stop":
    guard args.count > 1, let id = store.resolve(args[1]) else { fail("no such run", 1) }
    do {
        try store.stop(id, by: "beacon stop")
        for _ in 0..<200 {
            if let r = store.load(id), r.state != .running, r.state != .unknown { print("\(r.state.label): \(r.resultDescription)"); exit(0) }
            usleep(100_000)
        }
        fail("stop requested, but the run has not finished yet", 1)
    } catch { fail(error.localizedDescription, 1) }

case "saved":
    var settings = store.loadSettings()
    let rest = Array(args.dropFirst())
    switch rest.first {
    case nil, "list":
        if settings.savedCommands.isEmpty { print("No saved commands. Add one: beacon saved add tests -- swift test") }
        for c in settings.savedCommands { print("\(c.name)\t\(c.command)\t(\(c.directory))") }
    case "add":
        guard rest.count > 3, let sep = rest.firstIndex(of: "--"), sep == 2, rest.count > sep + 1 else { fail("usage: beacon saved add <name> -- <command…>") }
        let words = Array(rest[(sep + 1)...])
        // One argument is taken as a shell line; several are quoted as argv.
        let command = words.count == 1 ? words[0] : Shell.join(words)
        settings.savedCommands.removeAll { $0.name == rest[1] }
        settings.savedCommands.append(SavedCommand(name: rest[1], command: command, directory: FileManager.default.currentDirectoryPath))
        do { try store.saveSettings(settings) } catch { fail(error.localizedDescription, 1) }
        print("Saved \(rest[1])")
    case "remove":
        guard rest.count > 1, settings.savedCommands.contains(where: { $0.name == rest[1] }) else { fail("no such saved command", 1) }
        settings.savedCommands.removeAll { $0.name == rest[1] }
        do { try store.saveSettings(settings) } catch { fail(error.localizedDescription, 1) }
    case "run":
        guard rest.count > 1, let c = settings.savedCommands.first(where: { $0.name == rest[1] }) else { fail("no such saved command", 1) }
        guard FileManager.default.changeCurrentDirectoryPath(c.directory) else { fail("folder does not exist: \(c.directory)", 1) }
        runCommand(["--label", c.name, "--saved-id", c.id, "--display", c.command, "--", Shell.userShell, "-lc", c.command])
    default:
        fail("usage: beacon saved [list | add | remove | run]")
    }

case "hook":
    // Called by the agent: silent on stdout, always exit 0, never slow it down.
    signal(SIGALRM) { _ in _exit(0) }
    alarm(2)
    if args.count > 1, let provider = AgentProvider(rawValue: args[1]) {
        let payload = FileHandle.standardInput.readDataToEndOfFile()
        try? HookHandler.handle(provider: provider, payload: payload, environment: ProcessInfo.processInfo.environment,
                                store: store, agent: HookHandler.agentAncestor())
    }
    exit(0)

case "hooks":
    guard args.count > 2, let provider = AgentProvider(rawValue: args[2]) else { fail("usage: beacon hooks install|uninstall|status claude|codex") }
    var config: URL?
    var command = selfPath()
    if let i = args.firstIndex(of: "--config"), args.count > i + 1 { config = URL(fileURLWithPath: args[i + 1]).standardizedFileURL }
    if let i = args.firstIndex(of: "--command"), args.count > i + 1 { command = args[i + 1] }
    let installer = HookInstaller(provider: provider, configURL: config, store: store)
    do {
        switch args[1] {
        case "install": print(try installer.install(beacon: command))
        case "uninstall": print(try installer.uninstall())
        case "status":
            print("\(provider.displayName): \(installer.isInstalled ? "installed" : "not installed") (\(installer.configURL.path))")
            if let seen = store.hookLastSeen()[provider.rawValue] {
                print("Last hook event received: \(seen.formatted())")
            } else if installer.isInstalled {
                print(provider == .codex ? "No event received yet. Run /hooks inside Codex and trust the BuildBeacon hooks."
                                         : "No event received yet. New Claude Code sessions will report.")
            }
        default: fail("usage: beacon hooks install|uninstall|status claude|codex")
        }
    } catch { fail(error.localizedDescription, 1) }

default:
    fail("unknown command \(args[0]). See beacon --help")
}
