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
        case .terminalTab: return "Show Terminal tab"
        case .iterm: return "Show iTerm2 session"
        case .app(let b, _): return appName(b).map { "Show in \($0)" } ?? "Open folder in Terminal"
        case .resume: return "Resume session"
        case .folder: return "Open folder in Terminal"
        }
    }
}
