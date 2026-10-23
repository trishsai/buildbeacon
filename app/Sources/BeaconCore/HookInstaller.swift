import CryptoKit
import Foundation

public struct HookInstaller {
    public static let marker = "--buildbeacon"

    public let provider: AgentProvider
    public let configURL: URL
    private let store: BeaconStore

    public init(provider: AgentProvider, configURL: URL? = nil, store: BeaconStore = BeaconStore(),
                environment: [String: String] = ProcessInfo.processInfo.environment) {
        self.provider = provider
        self.store = store
        self.configURL = configURL ?? Self.defaultConfigURL(provider, environment: environment)
    }

    public static func defaultConfigURL(_ provider: AgentProvider, environment: [String: String] = ProcessInfo.processInfo.environment) -> URL {
        let home = FileManager.default.homeDirectoryForCurrentUser
        let override = environment[provider == .claude ? "CLAUDE_CONFIG_DIR" : "CODEX_HOME"]
        let dir = override.map { URL(fileURLWithPath: $0, isDirectory: true) }
            ?? home.appendingPathComponent(provider == .claude ? ".claude" : ".codex", isDirectory: true)
        return dir.appendingPathComponent(provider == .claude ? "settings.json" : "hooks.json")
    }

    public var events: [String] {
        provider == .claude
            ? ["SessionStart", "UserPromptSubmit", "PreToolUse", "PostToolUse", "PostToolUseFailure", "PermissionRequest",
               "PermissionDenied", "Notification", "Elicitation", "ElicitationResult", "Stop", "StopFailure", "Interrupt", "SessionEnd"]
            : ["SessionStart", "UserPromptSubmit", "PreToolUse", "PermissionRequest", "PostToolUse", "Stop", "Interrupt", "SessionEnd"]
    }

    /// Silent, exits 0 even if BuildBeacon has been deleted.
    public func hookCommand(beacon: String) -> String {
        let q = Shell.quote(beacon)
        return "[ -x \(q) ] && \(q) hook \(provider.rawValue) \(Self.marker) >/dev/null 2>&1 || true"
    }

    private struct Manifest: Codable {
        var configPath: String
        var backupPath: String?
        var existedBefore: Bool
        var installedSHA256: String
    }

    private var manifestURL: URL {
        let tag = SHA256.hash(data: Data(configURL.path.utf8)).prefix(6).map { String(format: "%02x", $0) }.joined()
        return store.root.appendingPathComponent("installs/\(provider.rawValue)-\(tag).json")
    }

    private func manifest() -> Manifest? {
        (try? Data(contentsOf: manifestURL)).flatMap { try? BeaconJSON.decoder().decode(Manifest.self, from: $0) }
    }

    private static func sha(_ d: Data) -> String { SHA256.hash(data: d).map { String(format: "%02x", $0) }.joined() }

    private var target: URL { configURL.resolvingSymlinksInPath() }

    private func readConfig() throws -> (data: Data?, json: [String: Any]) {
        guard FileManager.default.fileExists(atPath: target.path) else { return (nil, [:]) }
        let d = try Data(contentsOf: target)
        if String(decoding: d, as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { return (d, [:]) }
        guard let j = (try? JSONSerialization.jsonObject(with: d)) as? [String: Any] else {
            throw BeaconError.message("\(configURL.path) is not a JSON object. Nothing was changed.")
        }
        if let h = j["hooks"], !(h is [String: Any]) {
            throw BeaconError.message("\"hooks\" in \(configURL.path) has an unexpected shape. Nothing was changed.")
        }
        return (d, j)
    }

    private static func isOurs(_ handler: Any) -> Bool {
        guard let c = (handler as? [String: Any])?["command"] as? String else { return false }
        return c.contains(" hook ") && c.contains(marker)
    }

    private static func removingOurs(_ json: [String: Any]) -> (json: [String: Any], removed: Int) {
        var json = json, removed = 0
        guard var hooks = json["hooks"] as? [String: Any] else { return (json, 0) }
        for (event, value) in hooks {
            guard let groups = value as? [Any] else { continue }
            var kept: [Any] = []
            var touched = false
            for g in groups {
                guard var group = g as? [String: Any], let handlers = group["hooks"] as? [Any] else { kept.append(g); continue }
                let others = handlers.filter { !isOurs($0) }
                if others.count == handlers.count { kept.append(g); continue }
                removed += handlers.count - others.count
                touched = true
                if !others.isEmpty { group["hooks"] = others; kept.append(group) }
            }
            if touched { if kept.isEmpty { hooks[event] = nil } else { hooks[event] = kept } }
        }
        if removed > 0 && hooks.isEmpty { json["hooks"] = nil } else { json["hooks"] = hooks }
        return (json, removed)
    }

    private func encode(_ json: [String: Any]) throws -> Data {
        var d = try JSONSerialization.data(withJSONObject: json, options: [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes])
        d.append(0x0A)
        return d
    }

    private func writeConfig(_ data: Data) throws {
        try FileManager.default.createDirectory(at: target.deletingLastPathComponent(), withIntermediateDirectories: true)
        let mode = (try? FileManager.default.attributesOfItem(atPath: target.path)[.posixPermissions]) as? Int
        try FileIO.writeAtomically(data, to: target, mode: mode_t(mode ?? 0o600))
    }

    public var isInstalled: Bool {
        guard let json = try? readConfig().json else { return false }
        return Self.removingOurs(json).removed > 0
    }

    /// Path of the `beacon` binary the installed hooks call.
    public var installedCommand: String? {
        guard let json = try? readConfig().json, let hooks = json["hooks"] as? [String: Any] else { return nil }
        for case let groups as [[String: Any]] in hooks.values {
            for g in groups {
                if let h = (g["hooks"] as? [Any])?.first(where: Self.isOurs) as? [String: Any] { return h["command"] as? String }
            }
        }
        return nil
    }

    /// Merges our handlers in. Idempotent; other settings and hooks are preserved.
    @discardableResult
    public func install(beacon: String) throws -> String {
        let (original, json) = try readConfig()
        var (merged, previous) = Self.removingOurs(json)
        var hooks = (merged["hooks"] as? [String: Any]) ?? [:]
        for event in events {
            var handler: [String: Any] = ["type": "command", "command": hookCommand(beacon: beacon)]
            handler["timeout"] = (event == "SessionEnd" || event == "Interrupt") ? 3 : 5
            var groups = (hooks[event] as? [Any]) ?? []
            groups.append(["hooks": [handler]])
            hooks[event] = groups
        }
        merged["hooks"] = hooks
        let out = try encode(merged)
        if out == original { return "Already installed in \(configURL.path)" }

        try store.prepare()
        try FileIO.makePrivateDirectory(manifestURL.deletingLastPathComponent())
        var m = manifest()
        // Keep the backup of the pre-BuildBeacon file across re-installs.
        if previous == 0 || m == nil {
            var backup: String?
            if let original {
                let f = DateFormatter(); f.locale = Locale(identifier: "en_US_POSIX"); f.dateFormat = "yyyyMMdd-HHmmss"
                let b = configURL.path + ".buildbeacon-backup-\(f.string(from: Date()))"
                try FileIO.writeAtomically(original, to: URL(fileURLWithPath: b))
                backup = b
            }
            m = Manifest(configPath: configURL.path, backupPath: backup, existedBefore: original != nil, installedSHA256: "")
        } else if let existing = m, let original, Self.sha(original) != existing.installedSHA256 {
            // Edited since we installed: a byte-for-byte restore would lose those edits.
            m?.backupPath = nil
        }
        try writeConfig(out)
        m!.installedSHA256 = Self.sha(out)
        try FileIO.writeAtomically(try BeaconJSON.encoder(pretty: true).encode(m!), to: manifestURL)
        let backupNote = m!.backupPath.map { " Backup: \($0)" } ?? ""
        return "Installed hooks in \(configURL.path).\(backupNote)"
            + (provider == .codex ? " Codex will skip them until you run /hooks in Codex and trust them." : "")
    }

    /// Restores the original bytes when nothing else changed, else removes only our handlers.
    @discardableResult
    public func uninstall() throws -> String {
        let (current, json) = try readConfig()
        defer { try? FileManager.default.removeItem(at: manifestURL) }
        let (cleaned, removed) = Self.removingOurs(json)
        guard removed > 0, let current else { return "Nothing to remove in \(configURL.path)" }
        if let m = manifest(), Self.sha(current) == m.installedSHA256 {
            if !m.existedBefore {
                try FileManager.default.removeItem(at: target)
                return "Removed \(configURL.path) (BuildBeacon had created it)"
            }
            if let b = m.backupPath, let original = try? Data(contentsOf: URL(fileURLWithPath: b)) {
                try writeConfig(original)
                return "Restored \(configURL.path) exactly as it was"
            }
        }
        try writeConfig(try encode(cleaned))
        return "Removed BuildBeacon hooks from \(configURL.path); your other settings are unchanged"
    }
}
