import BeaconCore
import Foundation
import UserNotifications

/// One notification per run (replaced as it changes), grouped by project.
final class Notifier: NSObject, UNUserNotificationCenterDelegate {
    /// UserNotifications traps outside an app bundle.
    private let center: UNUserNotificationCenter? = Bundle.main.bundleIdentifier != nil && Bundle.main.bundlePath.hasSuffix(".app")
        ? .current() : nil
    var onOpen: ((String) -> Void)?
    var onPermission: ((NotificationPermission) -> Void)?

    func start() {
        guard let center else { onPermission?(.unavailable); return }
        center.delegate = self
        let open = UNNotificationAction(identifier: "open", title: "Open Run", options: [.foreground])
        center.setNotificationCategories([UNNotificationCategory(identifier: "run", actions: [open], intentIdentifiers: [])])
        refreshPermission()
    }

    func refreshPermission() {
        guard let center else { onPermission?(.unavailable); return }
        center.getNotificationSettings { [weak self] s in
            let p: NotificationPermission = switch s.authorizationStatus {
            case .authorized, .provisional, .ephemeral: .authorized
            case .denied: .denied
            default: .notDetermined
            }
            DispatchQueue.main.async { self?.onPermission?(p) }
        }
    }

    func requestPermission() {
        center?.requestAuthorization(options: [.alert, .sound]) { [weak self] _, error in
            DispatchQueue.main.async {
                if error != nil { self?.onPermission?(.unavailable) } else { self?.refreshPermission() }
            }
        }
    }

    static func shouldNotify(_ r: RunRecord, settings: BeaconSettings, now: Date = Date()) -> Bool {
        let p = settings.notifications
        guard p.enabled, settings.projects[r.projectPath]?.notificationsMuted != true, !p.isQuiet(at: now) else { return false }
        switch r.state {
        case .succeeded: return p.onSuccess && r.elapsed >= p.minimumSuccessSeconds
        case .failed: return p.onFailure && r.needsAttention
        case .needsInput: return p.onNeedsInput && r.needsAttention
        case .yourTurn: return p.onTurnFinished && r.needsAttention
        default: return false
        }
    }

    func post(_ r: RunRecord, settings: BeaconSettings) {
        guard let center, Self.shouldNotify(r, settings: settings) else { return }
        let content = UNMutableNotificationContent()
        content.title = switch r.state {
        case .succeeded: "\(r.projectName): succeeded"
        case .failed: "\(r.projectName): failed"
        case .needsInput: "\(r.projectName): needs you"
        default: "\(r.projectName): your turn"
        }
        content.subtitle = String(r.title.prefix(80))
        content.body = String((r.state == .needsInput || r.state == .yourTurn ? r.resultDescription : r.lastEvent).prefix(200))
        content.threadIdentifier = r.projectPath
        content.categoryIdentifier = "run"
        content.userInfo = ["run": r.id]
        if settings.notifications.sound { content.sound = .default }
        center.add(UNNotificationRequest(identifier: r.id, content: content, trigger: nil))
    }

    func withdraw(_ ids: [String]) {
        guard !ids.isEmpty else { return }
        center?.removeDeliveredNotifications(withIdentifiers: ids)
    }

    func userNotificationCenter(_ center: UNUserNotificationCenter, didReceive response: UNNotificationResponse,
                                withCompletionHandler done: @escaping () -> Void) {
        let id = response.notification.request.content.userInfo["run"] as? String
        DispatchQueue.main.async { if let id { self.onOpen?(id) }; done() }
    }

    func userNotificationCenter(_ center: UNUserNotificationCenter, willPresent notification: UNNotification,
                                withCompletionHandler done: @escaping (UNNotificationPresentationOptions) -> Void) {
        done([.banner, .list, .sound])
    }
}
