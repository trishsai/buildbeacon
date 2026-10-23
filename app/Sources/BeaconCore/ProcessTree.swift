import CBeaconPTY
import Foundation

public struct ProcessSnapshot: Sendable {
    public var pid, ppid, pgid: Int32
    public var uid: UInt32
    public var startTime: Int64
    public var ttyDevice: Int32
    public var isZombie: Bool
    public var name: String
    public var identity: ProcessIdentity { ProcessIdentity(pid: pid, startTime: startTime) }
    public var tty: String? {
        var buf = [CChar](repeating: 0, count: 128)
        return beacon_tty_name(ttyDevice, &buf, 128) == 1 ? String(cString: buf) : nil
    }

    init(_ p: beacon_proc) {
        pid = p.pid; ppid = p.ppid; pgid = p.pgid; uid = p.uid; startTime = p.start_us
        ttyDevice = p.tty_dev; isZombie = p.zombie != 0
        var raw = p.name
        name = withUnsafeBytes(of: &raw) { String(decoding: $0.prefix { $0 != 0 }, as: UTF8.self) }
    }
}

public enum ProcessTree {
    public static func info(_ pid: Int32) -> ProcessSnapshot? {
        var p = beacon_proc()
        return beacon_proc_get(pid, &p) == 1 ? ProcessSnapshot(p) : nil
    }

    public static func identity(of pid: Int32) -> ProcessIdentity? { info(pid)?.identity }

    /// PID-reuse guard: same PID *and* same start time, not a zombie.
    public static func isAlive(_ id: ProcessIdentity) -> Bool {
        guard let i = info(id.pid) else { return false }
        return i.startTime == id.startTime && !i.isZombie
    }

    public static func all() -> [ProcessSnapshot] {
        var buf = [beacon_proc](repeating: beacon_proc(), count: 8192)
        let n = beacon_proc_list(&buf, Int32(buf.count))
        return n > 0 ? buf.prefix(Int(n)).map(ProcessSnapshot.init) : []
    }

    /// Signal a process only if it is still the same process.
    @discardableResult
    public static func signal(_ id: ProcessIdentity, _ sig: Int32) -> Bool {
        guard id.pid > 1, id.pid != getpid(), isAlive(id) else { return false }
        return kill(id.pid, sig) == 0
    }
}

/// Follows every process that belongs to one run: children, their children, the child's
/// session / process group, and (environment marker) daemons that re-parented to launchd.
public final class ProcessTracker {
    public private(set) var members: Set<ProcessIdentity> = []
    private let root: ProcessIdentity
    private let ownsSession: Bool
    private let marker: String

    public init(root: ProcessIdentity, ownsSession: Bool, runID: String) {
        self.root = root; self.ownsSession = ownsSession; self.marker = "BEACON_RUN_ID=\(runID)"
        members = [root]
    }

    public func refresh(deep: Bool = false) {
        let all = ProcessTree.all()
        if all.isEmpty { return }
        let byPID = Dictionary(all.map { ($0.pid, $0) }, uniquingKeysWith: { a, _ in a })
        members = members.filter { m in
            guard let p = byPID[m.pid] else { return false }
            return !p.isZombie && p.startTime == m.startTime
        }
        let me = getpid(), uid = getuid()
        var changed = true
        while changed {
            changed = false
            let pids = Set(members.map(\.pid))
            for p in all where !p.isZombie && p.uid == uid && p.pid > 1 && p.pid != me && p.startTime >= root.startTime {
                if members.contains(p.identity) { continue }
                let related = pids.contains(p.ppid)
                    || (ownsSession && (p.pgid == root.pid || getsid(p.pid) == root.pid))
                    || (deep && beacon_proc_env_contains(p.pid, marker) == 1)
                if related { members.insert(p.identity); changed = true }
            }
        }
    }

    public func signal(_ sig: Int32) {
        for m in members { ProcessTree.signal(m, sig) }
    }

    public var hasLiveMembers: Bool { members.contains { ProcessTree.isAlive($0) } }

    /// SIGINT → SIGTERM → SIGKILL. Blocks; used when no supervisor is left to do it.
    public func terminate(grace: TimeInterval = StopGrace.seconds) {
        refresh(deep: true)
        for sig in [SIGINT, SIGTERM, SIGKILL] {
            signal(sig)
            let deadline = Date().addingTimeInterval(sig == SIGKILL ? 2 : grace)
            while Date() < deadline {
                usleep(50_000)
                refresh()
                if !hasLiveMembers { refresh(deep: true); if !hasLiveMembers { return } }
            }
            refresh(deep: true)
        }
    }
}

public enum StopGrace {
    public static var seconds: TimeInterval {
        ProcessInfo.processInfo.environment["BUILDBEACON_STOP_GRACE"].flatMap(Double.init) ?? 3
    }
}
