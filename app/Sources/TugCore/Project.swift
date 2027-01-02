import Foundation

public enum ProjectIdentity {
    /// Git root if there is one, else the directory itself.
    public static func identify(_ directory: String) -> (path: String, name: String) {
        let start = URL(fileURLWithPath: directory).standardizedFileURL
        var url = start
        let home = FileManager.default.homeDirectoryForCurrentUser.standardizedFileURL.path
        while url.path != "/" && url.path != home {
            if FileManager.default.fileExists(atPath: url.appendingPathComponent(".git").path) {
                return (url.path, url.lastPathComponent)
            }
            url.deleteLastPathComponent()
        }
        return (start.path, start.lastPathComponent)
    }
}

public enum Shell {
    /// Quote argv so the recorded command can be pasted back into a shell.
    public static func quote(_ s: String) -> String {
        let safe = !s.isEmpty && s.allSatisfy { $0.isASCII && ($0.isLetter || $0.isNumber || "-_./=:,@%+".contains($0)) }
        return safe ? s : "'" + s.replacingOccurrences(of: "'", with: "'\\''") + "'"
    }
    public static func join(_ argv: [String]) -> String { argv.map(quote).joined(separator: " ") }

    public static var userShell: String {
        if let pw = getpwuid(getuid()), let s = pw.pointee.pw_shell { return String(cString: s) }
        return ProcessInfo.processInfo.environment["SHELL"] ?? "/bin/zsh"
    }
}
