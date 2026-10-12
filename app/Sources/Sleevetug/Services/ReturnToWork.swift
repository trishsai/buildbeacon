import AppKit
import TugCore

/// Routing lives in TugCore (`tug next` shares it); only the button titles need AppKit.
extension ReturnRouter {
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
}
