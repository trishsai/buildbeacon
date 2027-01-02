import Foundation

public struct ReturnOutcome: Codable, Sendable, Hashable {
    public var success: Bool
    public var message: String
    public init(success: Bool, message: String) { self.success = success; self.message = message }
}

/// Routes back to the terminal, app, folder or session a run came from, and says what it actually did.
/// Shared by the app and `tug next`; `perform` blocks, so the app calls it off the main thread.
public enum ReturnRouter {
    public enum Route: Equatable, Sendable {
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

    public static func route(for r: RunRecord) -> Route {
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
        if let b = c.bundleID, !b.isEmpty, b != "com.sleevetug.app" { return .app(bundleID: b, openFolder: editors.contains(b)) }
        return .folder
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

    /// Arguments are passed as argv, never spliced into a script or shell line.
    private static func tool(_ path: String, _ args: [String]) -> (ok: Bool, output: String, error: String) {
        let p = Process(), out = Pipe(), err = Pipe()
        p.executableURL = URL(fileURLWithPath: path)
        p.arguments = args
        p.standardOutput = out; p.standardError = err
        do { try p.run() } catch { return (false, "", error.localizedDescription) }
        let o = out.fileHandleForReading.readDataToEndOfFile(), e = err.fileHandleForReading.readDataToEndOfFile()
        p.waitUntilExit()
        return (p.terminationStatus == 0, String(decoding: o, as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines),
                String(decoding: e, as: UTF8.self))
    }

    private static func open(_ args: [String]) -> Bool { tool("/usr/bin/open", args).ok }

    public static func perform(for r: RunRecord, home: URL) -> ReturnOutcome {
        switch route(for: r) {
        case .terminalTab(let tty):
            return scripted(tool("/usr/bin/osascript", ["-e", terminalScript, tty]), app: "Terminal", what: tty, run: r)
        case .iterm(let session, let tty):
            return scripted(tool("/usr/bin/osascript", ["-e", itermScript, session, tty ?? ""]), app: "iTerm2", what: "the session", run: r)
        case .app(let bundleID, let openFolder):
            if open(openFolder ? ["-b", bundleID, r.projectPath] : ["-b", bundleID]) {
                return ReturnOutcome(success: true, message: openFolder ? "Opened \(r.projectName) in the editor it ran in"
                                     : "Brought the app to the front (it can't be asked for a specific tab)")
            }
            return openTerminal(at: r.directory, note: "The app that ran this could not be opened.")
        case .resume(let command):
            return resume(command, directory: r.directory, home: home)
        case .folder:
            return openTerminal(at: r.directory, note: nil)
        }
    }

    private static func scripted(_ result: (ok: Bool, output: String, error: String), app: String, what: String, run: RunRecord) -> ReturnOutcome {
        if result.output == "ok" { return ReturnOutcome(success: true, message: "Selected \(what) in \(app)") }
        if result.error.contains("-1743") || result.error.contains("Not authorized") {
            return ReturnOutcome(success: false, message: "Allow Sleevetug to control \(app) in System Settings → Privacy & Security → Automation")
        }
        return openTerminal(at: run.directory, note: "That \(app) tab is closed.")
    }

    public static func openTerminal(at directory: String, note: String?) -> ReturnOutcome {
        let prefix = note.map { $0 + " " } ?? ""
        guard FileManager.default.fileExists(atPath: directory) else {
            return ReturnOutcome(success: false, message: prefix + "The folder no longer exists: \(directory)")
        }
        return open(["-a", "Terminal", directory])
            ? ReturnOutcome(success: true, message: prefix + "Opened a Terminal window in the folder")
            : ReturnOutcome(success: false, message: prefix + "Terminal could not be opened")
    }

    /// A `.command` file opens in Terminal without needing Automation permission.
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
        return open([file.path])
            ? ReturnOutcome(success: true, message: "Resuming the session in Terminal")
            : ReturnOutcome(success: false, message: "Could not open Terminal. Run: \(command)")
    }
}
