import Foundation

public struct SavedCommand: Codable, Sendable, Hashable, Identifiable {
    public var id: String
    public var name: String
    /// Run through the user's login shell (`$SHELL -lc`).
    public var command: String
    public var directory: String
    public init(id: String = UUID().uuidString, name: String, command: String, directory: String) {
        self.id = id; self.name = name; self.command = command; self.directory = directory
    }
}

public struct NotificationPrefs: Codable, Sendable, Hashable {
    public var enabled = true
    public var onSuccess = true
    public var onFailure = true
    public var onNeedsInput = true
    public var onTurnFinished = true
    public var sound = true
    /// Skip success notifications for commands shorter than this.
    public var minimumSuccessSeconds: Double = 10
    public var quietHoursEnabled = false
    /// Minutes after midnight, local time.
    public var quietStartMinute = 22 * 60
    public var quietEndMinute = 8 * 60
    public init() {}

    public func isQuiet(at date: Date = Date(), calendar: Calendar = .current) -> Bool {
        guard quietHoursEnabled, quietStartMinute != quietEndMinute else { return false }
        let c = calendar.dateComponents([.hour, .minute], from: date)
        let m = (c.hour ?? 0) * 60 + (c.minute ?? 0)
        return quietStartMinute < quietEndMinute
            ? m >= quietStartMinute && m < quietEndMinute
            : m >= quietStartMinute || m < quietEndMinute
    }
}

public enum AIProviderKind: String, Codable, Sendable, CaseIterable, Identifiable {
    case anthropic, openAICompatible
    public var id: String { rawValue }
    public var displayName: String { self == .anthropic ? "Anthropic" : "OpenAI-compatible" }
}

public struct AISettings: Codable, Sendable, Hashable {
    public var provider: AIProviderKind = .anthropic
    /// Empty means the provider default.
    public var baseURL = ""
    public var model = ""
    public init() {}
    public var effectiveBaseURL: String {
        if !baseURL.isEmpty { return baseURL }
        return provider == .anthropic ? "https://api.anthropic.com" : "https://api.openai.com/v1"
    }
}

public struct ProjectPrefs: Codable, Sendable, Hashable {
    public var label: String?
    public var notificationsMuted = false
    public init() {}
}

public struct BeaconSettings: Codable, Sendable, Hashable {
    public var retentionDays = 14
    public var maxRuns = 500
    public var maxLogBytes = 5 * 1024 * 1024
    public var notifications = NotificationPrefs()
    /// Keyed by project path.
    public var projects: [String: ProjectPrefs] = [:]
    public var savedCommands: [SavedCommand] = []
    public var ai = AISettings()
    public init() {}
}
