import Foundation

public struct StopRequest: Codable, Sendable {
    public var by: String
    public var at: Date
}

/// `<root>/runs/<id>/{run.json, events.jsonl, output.log, stop.json}`. Safe across processes.
public struct TugStore: Sendable {
    public let root: URL
    public var runsURL: URL { root.appendingPathComponent("runs", isDirectory: true) }
    public var settingsURL: URL { root.appendingPathComponent("settings.json") }
    var hooksSeenURL: URL { root.appendingPathComponent("hooks-seen.json") }

    public init(root: URL = TugHome.url()) {
        self.root = root
        if root.path == TugHome.standard.path { TugHome.migrate(from: TugHome.former, to: root) }
    }

    public func prepare() throws {
        try FileIO.makePrivateDirectory(root)
        try FileIO.makePrivateDirectory(runsURL)
    }

    public static func isValid(_ id: String) -> Bool {
        !id.isEmpty && id.count < 200 && !id.hasPrefix(".") && id.allSatisfy { $0.isASCII && ($0.isLetter || $0.isNumber || "-_.".contains($0)) }
    }

    public func runURL(_ id: String) -> URL { runsURL.appendingPathComponent(Self.isValid(id) ? id : "_invalid", isDirectory: true) }
    public func recordURL(_ id: String) -> URL { runURL(id).appendingPathComponent("run.json") }
    public func eventsURL(_ id: String) -> URL { runURL(id).appendingPathComponent("events.jsonl") }
    public func outputURL(_ id: String) -> URL { runURL(id).appendingPathComponent("output.log") }
    private func stopURL(_ id: String) -> URL { runURL(id).appendingPathComponent("stop.json") }

    public func ids() -> [String] {
        ((try? FileManager.default.contentsOfDirectory(atPath: runsURL.path)) ?? []).filter(Self.isValid)
    }

    public func load(_ id: String) -> RunRecord? {
        guard Self.isValid(id), let d = try? Data(contentsOf: recordURL(id)) else { return nil }
        return try? TugJSON.decoder().decode(RunRecord.self, from: d)
    }

    /// Newest first. Unreadable records are skipped, never fatal.
    public func loadAll() -> [RunRecord] {
        ids().compactMap(load).sorted { $0.startedAt > $1.startedAt }
    }

    /// Full id, or a unique prefix/suffix of one.
    public func resolve(_ partial: String) -> String? {
        let all = ids()
        if all.contains(partial) { return partial }
        let m = all.filter { $0.hasPrefix(partial) || $0.hasSuffix(partial) }
        return m.count == 1 ? m[0] : nil
    }

    private func write(_ r: RunRecord) throws {
        try FileIO.writeAtomically(try TugJSON.encoder(pretty: true).encode(r), to: recordURL(r.id))
    }

    /// Read-modify-write under the run's lock. `create` is used when no readable record exists.
    /// `mutate` returns false to leave the record untouched.
    @discardableResult
    public func upsert(_ id: String, create: () -> RunRecord?, mutate: (inout RunRecord, _ isNew: Bool) -> Bool) throws -> RunRecord? {
        guard Self.isValid(id) else { return nil }
        try prepare()
        try FileIO.makePrivateDirectory(runURL(id))
        return try FileIO.withLock(runURL(id).appendingPathComponent(".lock")) { () -> RunRecord? in
            var isNew = false
            guard var r = load(id) ?? { isNew = true; return create() }() else { return nil }
            guard mutate(&r, isNew) else { return isNew ? nil : r }
            r.updatedAt = Date()
            try write(r)
            return r
        }
    }

    public func create(_ record: RunRecord) throws {
        try upsert(record.id, create: { record }) { r, _ in r = record; return true }
    }

    @discardableResult
    public func update(_ id: String, _ mutate: (inout RunRecord) -> Void) -> RunRecord? {
        guard load(id) != nil else { return nil }
        return try? upsert(id, create: { nil }) { r, _ in mutate(&r); return true }
    }

    public func append(_ event: RunEvent, to id: String) {
        guard Self.isValid(id), var d = try? TugJSON.encoder().encode(event) else { return }
        d.append(0x0A)
        let fd = open(eventsURL(id).path, O_WRONLY | O_APPEND | O_CREAT | O_CLOEXEC, 0o600)
        guard fd >= 0 else { return }
        defer { close(fd) }
        flock(fd, LOCK_EX)
        // A writer that died mid-line must not swallow the next event.
        let size = lseek(fd, 0, SEEK_END)
        if size > 0 {
            let r = open(eventsURL(id).path, O_RDONLY | O_CLOEXEC)
            var last: UInt8 = 0x0A
            if r >= 0 { pread(r, &last, 1, size - 1); close(r) }
            if last != 0x0A { d.insert(0x0A, at: 0) }
        }
        FileIO.writeAll(fd, d)
        flock(fd, LOCK_UN)
    }

    /// Oldest first; corrupt lines are ignored.
    public func events(_ id: String, limit: Int = 500) -> [RunEvent] {
        guard Self.isValid(id), let d = try? Data(contentsOf: eventsURL(id)) else { return [] }
        let dec = TugJSON.decoder()
        return d.split(separator: 0x0A).suffix(limit).compactMap { try? dec.decode(RunEvent.self, from: Data($0)) }
    }

    public func outputTail(_ id: String, maxBytes: Int = 65536) -> String {
        guard Self.isValid(id), let h = try? FileHandle(forReadingFrom: outputURL(id)) else { return "" }
        defer { try? h.close() }
        let end = (try? h.seekToEnd()) ?? 0
        let start = end > UInt64(maxBytes) ? end - UInt64(maxBytes) : 0
        try? h.seek(toOffset: start)
        var data = (try? h.readToEnd()) ?? Data()
        if start > 0, let nl = data.firstIndex(of: 0x0A) { data = data[data.index(after: nl)...] }
        return ANSI.plainText(String(decoding: data, as: UTF8.self))
    }

    public func delete(_ id: String) {
        guard Self.isValid(id) else { return }
        try? FileManager.default.removeItem(at: runURL(id))
    }

    // MARK: Stop

    public func stopRequest(_ id: String) -> StopRequest? {
        guard let d = try? Data(contentsOf: stopURL(id)) else { return nil }
        return try? TugJSON.decoder().decode(StopRequest.self, from: d)
    }

    func writeStopRequest(_ id: String, by: String) throws {
        try FileIO.writeAtomically(try TugJSON.encoder().encode(StopRequest(by: by, at: Date())), to: stopURL(id))
    }

    // MARK: Reconcile

    /// A record still "active" whose process is gone was never told the outcome: say so.
    public func reconcile(_ record: RunRecord) -> RunRecord {
        guard record.state.isActive else { return record }
        if record.toolName != nil { return expireSignal(record) }
        let watched = record.kind == .command ? record.supervisor : record.process
        guard let watched, !ProcessTree.isAlive(watched) else { return record }
        var note: String?
        let updated = update(record.id) { r in
            // Re-checked under the lock: the supervisor may have written its result just before exiting.
            guard r.state.isActive, let w = r.kind == .command ? r.supervisor : r.process, !ProcessTree.isAlive(w) else { return }
            if r.kind == .agent && r.state == .yourTurn {
                r.state = .ended
                r.lastEvent = "Agent process exited"
            } else {
                r.state = .unknown
                r.lastEvent = r.kind == .command ? "Supervisor exited without recording a result"
                                                 : "Agent process exited without reporting how the turn ended"
            }
            r.stateChangedAt = Date(); r.lastEventAt = Date(); r.endedAt = Date(); r.inputRequest = nil; r.pendingInputs = nil
            note = r.lastEvent
        }
        if let note { append(RunEvent(kind: .note, message: note), to: record.id) }
        return updated ?? record
    }

    public func loadAllReconciled() -> [RunRecord] { loadAll().map(reconcile) }

    /// Running a command again answers its earlier failure, so that one stops asking for you.
    public func supersede(by run: RunRecord) {
        guard let key = RunHistory.key(run) else { return }
        for old in loadAll() where old.id != run.id && old.needsAttention && !old.state.isActive
            && old.stateChangedAt <= run.startedAt && RunHistory.key(old) == key {
            update(old.id) { $0.acknowledgedAt = Date() }
        }
    }

    // MARK: Retention

    /// Removes finished runs past `retentionDays` or beyond `maxRuns`. Never removes active ones.
    @discardableResult
    public func prune(_ settings: TugSettings, now: Date = Date()) -> Int {
        var removed = 0
        let cutoff = now.addingTimeInterval(-Double(max(1, settings.retentionDays)) * 86400)
        var finished: [RunRecord] = []
        for id in ids() {
            if let r = load(id) {
                let r = reconcile(r)
                if !r.state.isActive { finished.append(r) }
            } else {
                // Partial/corrupt: keep until it is as old as the retention window.
                let mod = (try? FileManager.default.attributesOfItem(atPath: runURL(id).path)[.modificationDate]) as? Date
                if let mod, mod < cutoff { delete(id); removed += 1 }
            }
        }
        finished.sort { ($0.endedAt ?? $0.updatedAt) > ($1.endedAt ?? $1.updatedAt) }
        for (i, r) in finished.enumerated() where i >= max(1, settings.maxRuns) || (r.endedAt ?? r.updatedAt) < cutoff {
            delete(r.id); removed += 1
        }
        return removed
    }

    // MARK: Settings

    public func loadSettings() -> TugSettings {
        guard let d = try? Data(contentsOf: settingsURL),
              let user = try? JSONSerialization.jsonObject(with: d) as? [String: Any] else { return TugSettings() }
        // Overlay onto the defaults so older / partial files still load.
        guard var merged = (try? JSONSerialization.jsonObject(with: TugJSON.encoder().encode(TugSettings()))) as? [String: Any] else { return TugSettings() }
        for (key, value) in user {
            var candidate = merged
            if let sub = value as? [String: Any], let base = candidate[key] as? [String: Any], !base.isEmpty {
                candidate[key] = base.merging(sub) { _, new in new }
            } else {
                candidate[key] = value
            }
            // A bad value only loses its own key.
            if let data = try? JSONSerialization.data(withJSONObject: candidate),
               (try? TugJSON.decoder().decode(TugSettings.self, from: data)) != nil { merged = candidate }
        }
        guard let data = try? JSONSerialization.data(withJSONObject: merged),
              let s = try? TugJSON.decoder().decode(TugSettings.self, from: data) else { return TugSettings() }
        return s
    }

    public func saveSettings(_ s: TugSettings) throws {
        try prepare()
        try FileIO.writeAtomically(try TugJSON.encoder(pretty: true).encode(s), to: settingsURL)
    }

    // MARK: Hook liveness

    public func hookLastSeen() -> [String: Date] {
        guard let d = try? Data(contentsOf: hooksSeenURL) else { return [:] }
        return (try? TugJSON.decoder().decode([String: Date].self, from: d)) ?? [:]
    }

    func noteHook(_ provider: AgentProvider) {
        guard (try? prepare()) != nil else { return }
        FileIO.withLock(root.appendingPathComponent(".hooks-lock")) {
            var seen = hookLastSeen()
            seen[provider.rawValue] = Date()
            if let d = try? TugJSON.encoder().encode(seen) { try? FileIO.writeAtomically(d, to: hooksSeenURL) }
        }
    }
}
