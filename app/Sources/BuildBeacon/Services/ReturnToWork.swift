import AppKit
import BeaconCore

/// Routes back to the terminal, app, folder or session a run came from, and says what it actually did.
enum ReturnRouter {
    enum Route: Equatable {
        case terminalTab(tty: String)
        case iterm(session: String, tty: String?)
        case app(bundleID: String, openFolder: Bool)
        case resume(command: String)
        case folder
    }

    private static let editors: Set<String> = [
        "com.microsoft.VSCode", "com.microsoft.VSCodeInsiders", "com.todesktop.230313mzl4w4u92", "dev.zed.Zed",
        "com.exafunction.windsurf", "com.apple.dt.Xcode", "com.jetbrains.intellij", "com.jetbrains.pycharm", "com.jetbrains.WebStorm",
    ]

    static func route(for r: RunRecord) -> Route {
        let c = r.context
        if r.kind == .agent {
            let alive = r.process.map(ProcessTree.isAlive) ?? (r.state.isActive)
            if !alive || r.state == .ended, let cmd = AgentResume.command(for: r) { return .resume(command: cmd) }
        }
        if c.headless { return .folder }
        let tty = c.tty.flatMap { $0.range(of: "^/dev/ttys[0-9]+$", options: .regularExpression) != nil ? $0 : nil }
        if c.termProgram == "Apple_Terminal", let tty { return .terminalTab(tty: tty) }
        if c.termProgram == "iTerm.app", let session = c.itermSessionID?.split(separator: ":").last {
            return .iterm(session: String(session), tty: tty)
        }
        if let b = c.bundleID, !b.isEmpty, b != Bundle.main.bundleIdentifier { return .app(bundleID: b, openFolder: editors.contains(b)) }
        return .folder
    }

    static func appName(_ bundleID: String) -> String? {
        NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleID)
            .map { FileManager.default.displayName(atPath: $0.path).replacingOccurrences(of: ".app", with: "") }
    }

    static func title(for r: RunRecord) -> String {
        switch route(for: r) {
        case .terminalTab: return "Show Terminal Tab"
        case .iterm: return "Show iTerm2 Session"
        case .app(let b, _): return appName(b).map { "Show in \($0)" } ?? "Open Folder in Terminal"
        case .resume: return "Resume Session"
        case .folder: return "Open Folder in Terminal"
        }
    }

    private static let terminalScript = """
    on run argv
      set wanted to item 1 of argv
      if application "Terminal" is not running then return "missing"
      tell application "Terminal"
        repeat with w in windows
          repeat with t in tabs of w
            if tty of t is wanted then
              set selected of t to true
              set index of w to 1
              activate
              return "ok"
            end if
          end repeat
        end repeat
      end tell
      return "missing"
    end run
    """

    private static let itermScript = """
    on run argv
      set wanted to item 1 of argv
      set wantedTTY to item 2 of argv
      if application "iTerm2" is not running then return "missing"
      tell application "iTerm2"
        repeat with w in windows
          repeat with t in tabs of w
            repeat with s in sessions of t
              if (id of s is wanted) or (tty of s is wantedTTY) then
                select w
                select t
                select s
                activate
                return "ok"
              end if
            end repeat
          end repeat
        end repeat
      end tell
      return "missing"
    end run
    """

    /// Arguments are passed as argv, never spliced into the script.
    private static func osascript(_ script: String, _ args: [String]) async -> (output: String, error: String) {
        await Task.detached {
            let p = Process(), out = Pipe(), err = Pipe()
            p.executableURL = URL(fileURLWithPath: "/usr/bin/osascript")
            p.arguments = ["-e", script] + args
            p.standardOutput = out; p.standardError = err
            do { try p.run() } catch { return ("", error.localizedDescription) }
            let o = out.fileHandleForReading.readDataToEndOfFile(), e = err.fileHandleForReading.readDataToEndOfFile()
            p.waitUntilExit()
            return (String(decoding: o, as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines), String(decoding: e, as: UTF8.self))
        }.value
    }

    @MainActor
    static func perform(for r: RunRecord, home: URL) async -> ReturnOutcome {
        switch route(for: r) {
        case .terminalTab(let tty):
            return await scripted(await osascript(terminalScript, [tty]), app: "Terminal", what: tty, run: r)
        case .iterm(let session, let tty):
            return await scripted(await osascript(itermScript, [session, tty ?? ""]), app: "iTerm2", what: "the session", run: r)
        case .app(let bundleID, let openFolder):
            guard let appURL = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleID) else {
                return await openTerminal(at: r.directory, note: "The app that ran this is no longer installed.")
            }
            let config = NSWorkspace.OpenConfiguration()
            config.activates = true
            let name = appName(bundleID) ?? bundleID
            do {
                if openFolder {
                    _ = try await NSWorkspace.shared.open([URL(fileURLWithPath: r.projectPath)], withApplicationAt: appURL, configuration: config)
                    return ReturnOutcome(success: true, message: "Opened \(r.projectName) in \(name)")
                }
                _ = try await NSWorkspace.shared.openApplication(at: appURL, configuration: config)
                return ReturnOutcome(success: true, message: "Brought \(name) to the front (it can't be asked for a specific tab)")
            } catch {
                return ReturnOutcome(success: false, message: "Could not open \(name): \(error.localizedDescription)")
            }
        case .resume(let command):
            return resume(command, directory: r.directory, home: home)
        case .folder:
            return await openTerminal(at: r.directory, note: nil)
        }
    }

    @MainActor
    private static func scripted(_ result: (output: String, error: String), app: String, what: String, run: RunRecord) async -> ReturnOutcome {
        if result.output == "ok" { return ReturnOutcome(success: true, message: "Selected \(what) in \(app)") }
        if result.error.contains("-1743") || result.error.contains("Not authorized") {
            return ReturnOutcome(success: false, message: "Allow BuildBeacon to control \(app) in System Settings → Privacy & Security → Automation")
        }
        return await openTerminal(at: run.directory, note: "That \(app) tab is closed.")
    }

    @MainActor
    static func openTerminal(at directory: String, note: String?) async -> ReturnOutcome {
        let prefix = note.map { $0 + " " } ?? ""
        guard FileManager.default.fileExists(atPath: directory) else {
            return ReturnOutcome(success: false, message: prefix + "The folder no longer exists: \(directory)")
        }
        guard let terminal = NSWorkspace.shared.urlForApplication(withBundleIdentifier: "com.apple.Terminal") else {
            return ReturnOutcome(success: false, message: prefix + "Terminal was not found")
        }
        do {
            _ = try await NSWorkspace.shared.open([URL(fileURLWithPath: directory)], withApplicationAt: terminal, configuration: .init())
            return ReturnOutcome(success: true, message: prefix + "Opened a Terminal window in the folder")
        } catch {
            return ReturnOutcome(success: false, message: prefix + error.localizedDescription)
        }
    }

    /// A `.command` file opens in Terminal without needing Automation permission.
    @MainActor
    private static func resume(_ command: String, directory: String, home: URL) -> ReturnOutcome {
        let dir = home.appendingPathComponent("tmp", isDirectory: true)
        let file = dir.appendingPathComponent("resume-\(UUID().uuidString.prefix(8)).command")
        let script = "#!/bin/zsh\nrm -f \(Shell.quote(file.path))\ncd \(Shell.quote(directory)) || exit 1\nexec \(Shell.quote(Shell.userShell)) -ilc \(Shell.quote(command))\n"
        do {
            try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
            try script.write(to: file, atomically: true, encoding: .utf8)
            try FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: file.path)
        } catch {
            return ReturnOutcome(success: false, message: error.localizedDescription)
        }
        return NSWorkspace.shared.open(file)
            ? ReturnOutcome(success: true, message: "Resuming the session in Terminal")
            : ReturnOutcome(success: false, message: "Could not open Terminal. Run: \(command)")
    }
}
