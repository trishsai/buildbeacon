import BeaconCore
import Foundation

/// The `beacon` command: a stable copy in the store (hooks point at it) plus a link on PATH.
struct CLIInstaller {
    let home: URL
    var stable: URL { home.appendingPathComponent("bin/beacon") }
    var link: URL { FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(".local/bin/beacon") }

    /// Inside the app bundle, or next to the executable in a dev build.
    static var bundled: URL? {
        let helpers = Bundle.main.bundleURL.appendingPathComponent("Contents/Helpers/beacon")
        if FileManager.default.isExecutableFile(atPath: helpers.path) { return helpers }
        if let sibling = Bundle.main.executableURL?.deletingLastPathComponent().appendingPathComponent("beacon"),
           FileManager.default.isExecutableFile(atPath: sibling.path) { return sibling }
        return nil
    }

    private var linkTarget: String? { try? FileManager.default.destinationOfSymbolicLink(atPath: link.path) }

    func status(path: String) -> CLIStatus {
        var s = CLIStatus()
        let fm = FileManager.default
        s.installed = fm.isExecutableFile(atPath: stable.path) && linkTarget == stable.path
        s.path = s.installed ? link.path : nil
        if s.installed, let bundled = Self.bundled { s.upToDate = fm.contentsEqual(atPath: bundled.path, andPath: stable.path) }
        s.onPATH = path.split(separator: ":").contains { String($0) == link.deletingLastPathComponent().path }
        return s
    }

    @discardableResult
    func installStableCopy() throws -> URL {
        guard let source = Self.bundled else { throw BeaconError.message("The beacon tool is missing from this build.") }
        let fm = FileManager.default
        try fm.createDirectory(at: stable.deletingLastPathComponent(), withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        if !fm.contentsEqual(atPath: source.path, andPath: stable.path) {
            let tmp = stable.appendingPathExtension("new")
            try? fm.removeItem(at: tmp)
            try fm.copyItem(at: source, to: tmp)
            try fm.setAttributes([.posixPermissions: 0o755], ofItemAtPath: tmp.path)
            guard rename(tmp.path, stable.path) == 0 else { throw BeaconError.message("Could not install \(stable.path)") }
        }
        return stable
    }

    func install() throws {
        try installStableCopy()
        let fm = FileManager.default
        try fm.createDirectory(at: link.deletingLastPathComponent(), withIntermediateDirectories: true)
        if linkTarget == stable.path { return }
        if (try? fm.attributesOfItem(atPath: link.path)) != nil {
            throw BeaconError.message("\(link.path) already exists and isn't BuildBeacon's. It was left alone.")
        }
        try fm.createSymbolicLink(atPath: link.path, withDestinationPath: stable.path)
    }

    /// The stable copy stays if hooks still call it.
    func uninstall(keepStableCopy: Bool) throws {
        if linkTarget == stable.path { try FileManager.default.removeItem(at: link) }
        if !keepStableCopy { try? FileManager.default.removeItem(at: stable) }
    }
}

enum LoginShell {
    static let fallbackPATH: String = {
        let home = NSHomeDirectory()
        return "\(home)/.local/bin:/opt/homebrew/bin:/usr/local/bin:/usr/bin:/bin:/usr/sbin:/sbin"
    }()

    /// The PATH the user's terminal has; GUI apps only get a minimal one.
    static func resolvePATH() async -> String {
        await Task.detached {
            let p = Process(), out = Pipe()
            p.executableURL = URL(fileURLWithPath: Shell.userShell)
            p.arguments = ["-ilc", "printf '__BB__%s__BB__' \"$PATH\""]
            p.standardOutput = out; p.standardError = FileHandle.nullDevice; p.standardInput = FileHandle.nullDevice
            guard (try? p.run()) != nil else { return fallbackPATH }
            let timeout = DispatchWorkItem { if p.isRunning { kill(p.processIdentifier, SIGKILL) } }
            DispatchQueue.global().asyncAfter(deadline: .now() + 5, execute: timeout)
            let text = String(decoding: out.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self)
            p.waitUntilExit()
            timeout.cancel()
            let parts = text.components(separatedBy: "__BB__")
            return parts.count >= 3 && !parts[parts.count - 2].isEmpty ? parts[parts.count - 2] : fallbackPATH
        }.value
    }

    static func find(_ tool: String, in path: String) -> Bool {
        path.split(separator: ":").contains { FileManager.default.isExecutableFile(atPath: "\($0)/\(tool)") }
    }
}
