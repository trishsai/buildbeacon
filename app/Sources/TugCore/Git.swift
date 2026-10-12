import CryptoKit
import Foundation

/// A short-lived child with a hard deadline. Safe to call while the supervisor runs its own child.
enum Subprocess {
    static func run(_ path: String, _ args: [String], directory: String, environment: [String: String],
                    deadline: Date, limit: Int = 4 << 20) -> (status: Int32, out: Data)? {
        var fds: [Int32] = [0, 0]
        guard pipe(&fds) == 0 else { return nil }
        _ = fcntl(fds[0], F_SETFD, FD_CLOEXEC); _ = fcntl(fds[1], F_SETFD, FD_CLOEXEC)

        var actions: posix_spawn_file_actions_t?
        posix_spawn_file_actions_init(&actions)
        defer { posix_spawn_file_actions_destroy(&actions) }
        posix_spawn_file_actions_addopen(&actions, 0, "/dev/null", O_RDONLY, 0)
        posix_spawn_file_actions_adddup2(&actions, fds[1], 1)
        posix_spawn_file_actions_addopen(&actions, 2, "/dev/null", O_WRONLY, 0)
        posix_spawn_file_actions_addchdir_np(&actions, directory)
        var attr: posix_spawnattr_t?
        posix_spawnattr_init(&attr)
        defer { posix_spawnattr_destroy(&attr) }
        var defaults = sigset_t()
        sigemptyset(&defaults); sigaddset(&defaults, SIGPIPE)
        posix_spawnattr_setsigdefault(&attr, &defaults)
        posix_spawnattr_setflags(&attr, Int16(POSIX_SPAWN_CLOEXEC_DEFAULT | POSIX_SPAWN_SETSIGDEF))

        let cargs: [UnsafeMutablePointer<CChar>?] = ([path] + args).map { strdup($0) } + [nil]
        let cenv: [UnsafeMutablePointer<CChar>?] = environment.map { strdup("\($0.key)=\($0.value)") } + [nil]
        defer { (cargs + cenv).forEach { free($0) } }
        var pid: pid_t = 0
        let err = posix_spawn(&pid, path, &actions, &attr, cargs, cenv)
        close(fds[1])
        guard err == 0 else { close(fds[0]); return nil }

        var out = Data(), buffer = [UInt8](repeating: 0, count: 65536), complete = false
        while true {
            let left = deadline.timeIntervalSinceNow
            if left <= 0 || out.count > limit { break }
            var p = pollfd(fd: fds[0], events: Int16(POLLIN), revents: 0)
            if poll(&p, 1, Int32(min(left, 0.1) * 1000) + 1) <= 0 { continue }
            let n = read(fds[0], &buffer, buffer.count)
            if n > 0 { out.append(contentsOf: buffer[0..<n]) }
            else if n == 0 { complete = true; break }
            else if errno != EINTR && errno != EAGAIN { break }
        }
        close(fds[0])
        if !complete { kill(pid, SIGKILL) }
        var status: Int32 = 0
        while waitpid(pid, &status, 0) < 0 && errno == EINTR {}
        return complete && status & 0x7f == 0 ? ((status >> 8) & 0xff, out) : nil
    }
}

/// Read-only git, with everything that could run repository-supplied programs turned off.
struct Git {
    let binary: String
    let directory: String

    init?(directory: String, environment: [String: String] = ProcessInfo.processInfo.environment) {
        guard let binary = Self.find(environment), FileManager.default.fileExists(atPath: directory) else { return nil }
        self.binary = binary; self.directory = directory
    }

    static func find(_ environment: [String: String]) -> String? {
        let fm = FileManager.default
        let path = (environment["PATH"] ?? "").split(separator: ":").map { "\($0)/git" }
        let developer = ["/Library/Developer/CommandLineTools/usr/bin/git", "/Applications/Xcode.app/Contents/Developer/usr/bin/git"]
        // `/usr/bin/git` is a shim that opens an installer dialog when no developer tools exist.
        return (path.filter { $0 != "/usr/bin/git" } + developer + ["/opt/homebrew/bin/git", "/usr/local/bin/git"])
            .first { fm.isExecutableFile(atPath: $0) }
    }

    func run(_ args: [String], deadline: Date) -> (status: Int32, out: Data)? {
        var env = ProcessInfo.processInfo.environment
        for k in ["GIT_DIR", "GIT_WORK_TREE", "GIT_INDEX_FILE", "GIT_NAMESPACE", "GIT_EXTERNAL_DIFF", "GIT_COMMON_DIR"] { env[k] = nil }
        env["GIT_OPTIONAL_LOCKS"] = "0"   // never take index.lock under the user's own command
        env["GIT_TERMINAL_PROMPT"] = "0"
        let safe = ["--no-optional-locks", "-c", "core.fsmonitor=false", "-c", "core.hooksPath=/dev/null", "-c", "log.showSignature=false",
                    "-c", "core.quotePath=false"]
        return Subprocess.run(binary, safe + args, directory: directory, environment: env, deadline: deadline)
    }
}

public enum GitCapture {
    static let maxChanged = 200

    /// nil outside a repository, without git, or when it takes too long.
    public static func capture(directory: String, timeout: TimeInterval = 3) -> GitContext? {
        let root = ProjectIdentity.identify(directory).path
        guard FileManager.default.fileExists(atPath: root + "/.git"), let git = Git(directory: root) else { return nil }
        let deadline = Date().addingTimeInterval(timeout)
        guard let r = git.run(["status", "--porcelain=v2", "--branch", "-z", "--untracked-files=all", "--no-renames"], deadline: deadline),
              r.status == 0 else { return nil }
        var head: String?, branch: String?
        var entries: [(code: String, path: String)] = []
        for raw in r.out.split(separator: 0) {
            let line = String(decoding: raw, as: UTF8.self)
            if line.hasPrefix("# branch.oid ") { let v = String(line.dropFirst(13)); head = v == "(initial)" ? nil : v }
            else if line.hasPrefix("# branch.head ") { let v = String(line.dropFirst(14)); branch = v == "(detached)" ? nil : v }
            else if line.hasPrefix("? ") { entries.append(("?", String(line.dropFirst(2)))) }
            else if line.hasPrefix("1 ") || line.hasPrefix("u ") {
                let fields = line.split(separator: " ", maxSplits: line.hasPrefix("1") ? 8 : 10, omittingEmptySubsequences: false)
                if let path = fields.last, fields.count > 2 { entries.append((String(fields[1]), String(path))) }
            }
        }
        entries.sort { $0.path < $1.path }
        return GitContext(head: head, branch: branch, dirty: !entries.isEmpty, changed: entries.prefix(maxChanged).map(\.path),
                          changedCount: entries.count, dirtyHash: entries.isEmpty ? nil : hash(head, entries, root: root, deadline: deadline))
    }

    /// Covers content, not just names: editing an already modified file must change it.
    private static func hash(_ head: String?, _ entries: [(code: String, path: String)], root: String, deadline: Date) -> String? {
        guard entries.count <= 2000 else { return nil }
        var h = SHA256()
        func add(_ s: String) { h.update(data: Data(s.utf8)); h.update(data: Data([0])) }
        add(head ?? "")
        var total: Int64 = 0
        for e in entries {
            add(e.code); add(e.path)
            let full = root + "/" + e.path
            var st = stat()
            if lstat(full, &st) != 0 { add("deleted"); continue }
            switch st.st_mode & S_IFMT {
            case S_IFREG:
                total += st.st_size
                guard total <= 64 << 20, Date() < deadline, let d = FileManager.default.contents(atPath: full) else { return nil }
                h.update(data: Data(SHA256.hash(data: d)))
                add(st.st_mode & 0o111 != 0 ? "x" : "-")
            case S_IFLNK:
                add((try? FileManager.default.destinationOfSymbolicLink(atPath: full)) ?? "")
            default: return nil   // a submodule or nested repository: its content is not read
            }
        }
        return h.finalize().map { String(format: "%02x", $0) }.joined()
    }
}

/// What differs between a failed run and the last time the same command passed.
public struct ChangesSincePass: Codable, Sendable, Hashable {
    public struct Commit: Codable, Sendable, Hashable, Identifiable {
        public var sha: String
        public var subject: String
        public var id: String { sha }
    }
    public struct File: Codable, Sendable, Hashable, Identifiable {
        public var path: String
        /// nil for binary files.
        public var added: Int?
        public var removed: Int?
        public var id: String { path }
    }
    public var passID: String?
    public var passDate: Date?
    public var passSHA: String?
    public var failSHA: String?
    public var commits: [Commit] = []
    public var commitsTruncated = false
    public var files: [File] = []
    /// Uncommitted when the failed run started.
    public var uncommitted: [String] = []
    public var note: String?
    /// Set when there is nothing to compare, and why.
    public var reason: String?

    /// nil unless `run` is a failed command. Runs git, so call it off the main thread.
    public static func compute(for run: RunRecord, in runs: [RunRecord], timeout: TimeInterval = 5) -> ChangesSincePass? {
        guard run.kind == .command, run.state == .failed else { return nil }
        var c = ChangesSincePass()
        c.failSHA = run.git?.head
        c.uncommitted = run.git?.changed ?? []
        let key = RunHistory.key(run)
        guard let pass = runs.filter({ RunHistory.key($0) == key && $0.state == .succeeded && $0.startedAt < run.startedAt })
            .max(by: { $0.startedAt < $1.startedAt }) else {
            c.reason = "No earlier passing run of this command is on record."
            return c
        }
        c.passID = pass.id; c.passDate = pass.startedAt; c.passSHA = pass.git?.head
        guard let from = pass.git?.head, let to = run.git?.head else {
            c.reason = "No commit was recorded for both runs (not a git repository, or git did not answer)."
            return c
        }
        guard let git = Git(directory: run.projectPath) else { c.reason = "The folder or git is not available."; return c }
        let deadline = Date().addingTimeInterval(timeout)
        for sha in [from, to] {
            guard sha.allSatisfy(\.isHexDigit), let r = git.run(["cat-file", "-e", sha + "^{commit}"], deadline: deadline), r.status == 0 else {
                c.reason = "Commit \(sha.prefix(7)) is no longer in this repository."
                return c
            }
        }
        var notes: [String] = []
        if let r = git.run(["merge-base", "--is-ancestor", from, to], deadline: deadline), r.status == 1 {
            notes.append("The passing commit is not part of this history (rebased, amended or another branch).")
        }
        guard let log = git.run(["log", "-z", "--no-color", "--format=%h%x09%s", "-n", "51", "\(from)..\(to)"], deadline: deadline), log.status == 0,
              let diff = git.run(["diff", "--numstat", "-z", "--no-renames", "--no-ext-diff", "--no-textconv", from, to], deadline: deadline), diff.status == 0 else {
            c.reason = "git did not answer in time."
            return c
        }
        let commits = log.out.split(separator: 0).compactMap { raw -> Commit? in
            let parts = String(decoding: raw, as: UTF8.self).split(separator: "\t", maxSplits: 1, omittingEmptySubsequences: false)
            return parts.count == 2 ? Commit(sha: String(parts[0]), subject: String(parts[1])) : nil
        }
        c.commitsTruncated = commits.count > 50
        c.commits = Array(commits.prefix(50))
        c.files = diff.out.split(separator: 0).prefix(200).compactMap { raw in
            let parts = String(decoding: raw, as: UTF8.self).split(separator: "\t", maxSplits: 2, omittingEmptySubsequences: false)
            return parts.count == 3 ? File(path: String(parts[2]), added: Int(parts[0]), removed: Int(parts[1])) : nil
        }
        if from == to { notes.append("Same commit as the last pass, so any difference is uncommitted or outside git.") }
        if pass.git?.dirty == true { notes.append("The passing run had uncommitted changes, so this may not show every difference.") }
        c.note = notes.isEmpty ? nil : notes.joined(separator: " ")
        return c
    }
}
