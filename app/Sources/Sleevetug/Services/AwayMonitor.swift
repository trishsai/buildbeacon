import AppKit
import TugCore

/// Watches for the user leaving and returning: lock, display sleep and input idle time. No permissions.
@MainActor final class AwayMonitor {
    var onReturn: (AwayWindow) -> Void = { _ in }
    var threshold: () -> TimeInterval = { 300 }

    private var tracker = AwayTracker()
    private var locked = (CGSessionCopyCurrentDictionary() as? [String: Any])?["CGSSessionScreenIsLocked"] as? Bool ?? false
    private var asleep = false
    private var timer: Timer?

    func start() {
        guard timer == nil else { return }
        let lock = DistributedNotificationCenter.default(), power = NSWorkspace.shared.notificationCenter
        func on(_ center: NotificationCenter, _ name: Notification.Name, _ change: @escaping @MainActor (AwayMonitor) -> Void) {
            _ = center.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { guard let self else { return }; change(self); self.check() }
            }
        }
        on(lock, Notification.Name("com.apple.screenIsLocked")) { $0.locked = true }
        on(lock, Notification.Name("com.apple.screenIsUnlocked")) { $0.locked = false }
        for name in [NSWorkspace.screensDidSleepNotification, NSWorkspace.willSleepNotification] { on(power, name) { $0.asleep = true } }
        for name in [NSWorkspace.screensDidWakeNotification, NSWorkspace.didWakeNotification] { on(power, name) { $0.asleep = false } }
        timer = Timer.scheduledTimer(withTimeInterval: 10, repeats: true) { [weak self] _ in MainActor.assumeIsolated { self?.check() } }
        timer?.tolerance = 5
        check()
    }

    private func check() {
        let anyInput = CGEventType(rawValue: ~0) ?? .mouseMoved
        var idle = CGEventSource.secondsSinceLastEventType(.combinedSessionState, eventType: anyInput)
        #if TUG_DRIVE
        if locked || asleep { idle = 0 }
        #endif
        if let window = tracker.observe(locked: locked, asleep: asleep, idle: idle, threshold: threshold()) { onReturn(window) }
    }

    #if TUG_DRIVE
    /// Test builds only: pretend the screen was locked or unlocked, without telling the rest of the system.
    func simulate(locked: Bool) { self.locked = locked; check() }
    #endif
}
