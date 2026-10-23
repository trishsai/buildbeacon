import BeaconCore
import Foundation

struct ProjectGroup: Identifiable, Hashable {
    var id: String { path }
    var path: String
    /// User label if set, else the folder name.
    var name: String
    var muted: Bool
    /// Attention first, then newest.
    var runs: [RunRecord]
    var attentionCount: Int { runs.filter(\.needsAttention).count }
    var activeCount: Int { runs.filter(\.state.isActive).count }
}

struct Headline: Hashable {
    enum Kind: Hashable { case needsInput, failed, yourTurn, unknown, running, succeeded, idle }
    var kind: Kind
    var text: String
    var detail: String?
    var runID: String?
    var count: Int
}

struct HookStatus: Identifiable, Hashable {
    var id: AgentProvider { provider }
    var provider: AgentProvider
    var cliFound: Bool
    var installed: Bool
    var configPath: String
    /// Proof the hooks actually fire.
    var lastEventAt: Date?
    var needsTrust: Bool { provider == .codex && installed && lastEventAt == nil }

    var summary: String {
        if !installed { return cliFound ? "Not connected" : "\(provider.displayName) not found on this Mac" }
        if let lastEventAt { return "Connected. Last event \(lastEventAt.formatted(.relative(presentation: .named)))" }
        if needsTrust { return "Installed. Run /hooks in Codex and trust the BuildBeacon hooks; no event received yet" }
        return "Installed. No event received yet; start a new session to confirm"
    }
}

struct CLIStatus: Hashable {
    var installed = false
    var path: String?
    var upToDate = false
    var onPATH = false
    var summary: String {
        if !installed { return "The beacon command is not installed" }
        if !upToDate { return "An older beacon is installed; reinstall to update" }
        return onPATH ? "Installed: \(path ?? "")" : "Installed at \(path ?? ""), but that folder is not on your PATH"
    }
}

enum NotificationPermission: Hashable { case notDetermined, denied, authorized, unavailable }

struct ReturnOutcome: Hashable {
    var success: Bool
    var message: String
}

/// Always an interpretation by a model, never a recorded fact.
struct Explanation: Hashable {
    var text: String
    var provider: String
    var model: String
    var createdAt: Date
}

enum ExplanationState: Hashable {
    case loading
    case ready(Explanation)
    case failed(String)
}
