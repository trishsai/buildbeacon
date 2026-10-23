import AppKit
import SwiftUI
import Observation
import BeaconCore

enum UIPrefs { static let notch = "ui.notch", menuText = "ui.menuText", welcomed = "ui.welcomed" }

@Observable @MainActor final class PanelNav {
    var detailID: String?
    var selected: String?
    var composing = false
    var expanded: Set<String> = []
    var windowRun: String?
    /// macOS hides menu bar items that don't fit beside the notch, without telling anyone.
    var iconHidden = false
    @ObservationIgnored var openWindow: (String?) -> Void = { _ in }
    @ObservationIgnored var openSettings: () -> Void = {}
    @ObservationIgnored var openWelcome: () -> Void = {}
}

final class KeyPanel: NSPanel {
    var onCancel: () -> Void = {}
    override var canBecomeKey: Bool { true }
    override func cancelOperation(_ sender: Any?) { onCancel() }
}

@MainActor final class AppDelegate: NSObject, NSApplicationDelegate, NSWindowDelegate {
    let state = AppState(), nav = PanelNav()
    private var item: NSStatusItem!
    private var panel: KeyPanel!
    private var notchPanel: NSPanel?
    private var windows: [String: NSWindow] = [:]
    private var outside: Any?
    private var closedAt = Date.distantPast

    func applicationDidFinishLaunching(_ n: Notification) {
        UserDefaults.standard.register(defaults: [UIPrefs.menuText: true, UIPrefs.notch: false])
        NSApp.mainMenu = Self.menu()
        item = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        item.button?.target = self; item.button?.action = #selector(toggle); item.button?.sendAction(on: [.leftMouseDown, .rightMouseDown])
        item.button?.imagePosition = .imageLeading
        makePanel()
        nav.openWindow = { [weak self] id in self?.showRecords(id) }
        nav.openSettings = { [weak self] in self?.showSettings() }
        nav.openWelcome = { [weak self] in self?.showWelcome() }
        state.openRunHandler = { [weak self] id in self?.nav.detailID = id; self?.showPanel() }
        state.start()
        track()
        DispatchQueue.main.asyncAfter(deadline: .now() + 1) { [weak self] in MainActor.assumeIsolated { self?.render() } }
        NotificationCenter.default.addObserver(forName: UserDefaults.didChangeNotification, object: nil, queue: .main) { [weak self] _ in MainActor.assumeIsolated { self?.render() } }
        NotificationCenter.default.addObserver(forName: NSApplication.didChangeScreenParametersNotification, object: nil, queue: .main) { [weak self] _ in MainActor.assumeIsolated { self?.notchPanel?.close(); self?.notchPanel = nil; self?.render() } }
        if !UserDefaults.standard.bool(forKey: UIPrefs.welcomed) { showWelcome() }
        let a = CommandLine.arguments // lets scripts open a surface for screenshots
        if a.contains("--show-panel") { DispatchQueue.main.asyncAfter(deadline: .now() + 0.8) { [weak self] in MainActor.assumeIsolated { self?.showPanel(); if let i = a.firstIndex(of: "--run"), a.count > i + 1 { self?.nav.detailID = a[i + 1] } } } }
        if a.contains("--show-records") { showRecords(nil) }
        if a.contains("--show-settings") { showSettings() }
        #if BEACON_DRIVE
        Drive.shared.start()
        #endif
    }
    func applicationShouldHandleReopen(_ s: NSApplication, hasVisibleWindows f: Bool) -> Bool { showPanel(); return true }

    // MARK: menu bar

    private func track() {
        withObservationTracking { _ = state.headline; _ = state.attentionCount; _ = state.activeRuns.count } onChange: { [weak self] in
            DispatchQueue.main.async { MainActor.assumeIsolated { self?.render(); self?.track() } }
        }
        render()
    }
    private var iconState: RunState? {
        switch state.headline.kind {
        case .needsInput: return .needsInput
        case .failed: return .failed
        case .yourTurn: return .yourTurn
        case .unknown: return .unknown
        case .running: return .running
        default: return nil
        }
    }
    private func render() {
        guard let b = item?.button else { return }
        b.image = MenuBarIcon.image(iconState)
        var title = ""
        if UserDefaults.standard.bool(forKey: UIPrefs.menuText), let id = state.headline.runID, let r = state.run(id), r.needsAttention {
            let name = state.settings.projects[r.projectPath]?.label ?? r.projectName
            title = " " + String(name.prefix(18)) + (state.attentionCount > 1 ? " +\(state.attentionCount - 1)" : "")
        }
        b.attributedTitle = NSAttributedString(string: title, attributes: [.font: NSFont.systemFont(ofSize: 12, weight: .medium)])
        b.setAccessibilityLabel("BuildBeacon: \(state.headline.text)")
        b.toolTip = state.headline.text
        checkIcon(); renderNotch()
    }
    private var notchRange: ClosedRange<CGFloat>? {
        guard let s = item?.button?.window?.screen ?? NSScreen.main, let l = s.auxiliaryTopLeftArea, let r = s.auxiliaryTopRightArea, r.minX > l.maxX else { return nil }
        return l.maxX...r.minX
    }
    private func checkIcon() {
        guard let f = item?.button?.window?.frame, f.width > 0 else { return }
        let hidden = notchRange.map { f.maxX > $0.lowerBound && f.minX < $0.upperBound } ?? false
        if nav.iconHidden != hidden { nav.iconHidden = hidden }
    }

    // MARK: panel

    private func makePanel() {
        panel = KeyPanel(contentRect: NSRect(x: 0, y: 0, width: Metric.panelWidth, height: 560), styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: true)
        panel.isOpaque = false; panel.backgroundColor = .clear; panel.hasShadow = true; panel.level = .popUpMenu
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .transient]; panel.hidesOnDeactivate = false; panel.isReleasedWhenClosed = false
        panel.title = "BuildBeacon"
        let host = NSHostingView(rootView: PanelView(state: state, nav: nav).clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous)).overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).strokeBorder(Tone.rule, lineWidth: 1)).ignoresSafeArea())
        host.sizingOptions = []
        panel.contentView = host
        panel.onCancel = { [weak self] in guard let self else { return }; if self.nav.composing { self.nav.composing = false } else if self.nav.detailID != nil { self.nav.detailID = nil } else { self.hidePanel() } }
        panel.delegate = self
    }
    @objc private func toggle() { if panel.isVisible { hidePanel() } else if Date().timeIntervalSince(closedAt) > 0.15 { showPanel() } }
    private func showPanel() {
        guard let b = item.button, let w = b.window else { return }
        checkIcon(); state.now = Date()
        var a = w.convertToScreen(b.convert(b.bounds, to: nil)); if nav.iconHidden, let n = notchRange { a.origin.x = (n.lowerBound + n.upperBound) / 2 - a.width / 2 }
        let s = (w.screen ?? NSScreen.main)!.visibleFrame
        let rows = state.projects.reduce(0) { $0 + min($1.runs.count, 4) }
        let h = min(s.height - 24, 660, max(420, CGFloat(170 + state.projects.count * 44 + rows * 66 + state.attentionCount * 34)))
        panel.setFrame(NSRect(x: min(max(s.minX + 8, a.midX - Metric.panelWidth / 2), s.maxX - Metric.panelWidth - 8), y: s.maxY - h - 6, width: Metric.panelWidth, height: h), display: true)
        panel.makeKeyAndOrderFront(nil); b.highlight(true)
        outside = NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown]) { [weak self] _ in MainActor.assumeIsolated { self?.hidePanel() } }
    }
    private func hidePanel() {
        if let o = outside { NSEvent.removeMonitor(o); outside = nil }
        panel.orderOut(nil); item.button?.highlight(false); nav.detailID = nil; closedAt = Date()
    }

    // MARK: notch

    private func renderNotch() {
        let on = (UserDefaults.standard.bool(forKey: UIPrefs.notch) || nav.iconHidden) && (!state.activeRuns.isEmpty || state.attentionCount > 0)
        guard on else { notchPanel?.orderOut(nil); return }
        guard let screen = NSScreen.screens.first(where: { $0.safeAreaInsets.top > 0 }) ?? NSScreen.main else { return }
        let f = screen.frame, bar = max(24, f.maxY - screen.visibleFrame.maxY)
        var gap: CGFloat = 0
        if let l = screen.auxiliaryTopLeftArea, let r = screen.auxiliaryTopRightArea { gap = r.minX - l.maxX }
        if notchPanel == nil {
            let p = NSPanel(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: true)
            p.isOpaque = false; p.backgroundColor = .clear; p.hasShadow = false; p.level = .statusBar; p.isReleasedWhenClosed = false
            p.collectionBehavior = [.canJoinAllSpaces, .stationary, .fullScreenAuxiliary, .ignoresCycle]; p.title = "BuildBeacon indicator"
            p.contentView = NSHostingView(rootView: NotchView(state: state, notch: gap, height: gap > 0 ? screen.safeAreaInsets.top : 28, open: { [weak self] in self?.toggle() }))
            notchPanel = p
        }
        let w = gap > 0 ? gap + 104 * 2 + 48 : 260, h: CGFloat = gap > 0 ? screen.safeAreaInsets.top : 28
        notchPanel?.setFrame(NSRect(x: f.midX - w / 2, y: gap > 0 ? f.maxY - h : f.maxY - bar - h, width: w, height: h), display: true)
        notchPanel?.orderFrontRegardless()
    }

    // MARK: windows

    private func show<V: View>(_ key: String, _ title: String, _ size: NSSize, resizable: Bool, _ v: V) {
        hidePanel()
        let w = windows[key] ?? {
            let w = NSWindow(contentRect: NSRect(origin: .zero, size: size), styleMask: resizable ? [.titled, .closable, .miniaturizable, .resizable] : key == "welcome" ? [.titled, .closable, .fullSizeContentView] : [.titled, .closable], backing: .buffered, defer: false)
            w.title = title; w.isReleasedWhenClosed = false; w.contentViewController = NSHostingController(rootView: v); w.setContentSize(size); w.center(); w.delegate = self
            if resizable { w.setFrameAutosaveName(key) }
            windows[key] = w; return w
        }()
        NSApp.activate(ignoringOtherApps: true); w.makeKeyAndOrderFront(nil)
    }
    func showRecords(_ id: String?) { if let id { nav.windowRun = id }; show("records", "Run records", NSSize(width: 1040, height: 680), resizable: true, RecordWindowView(state: state, nav: nav)) }
    func showSettings() { show("settings", "BuildBeacon Settings", NSSize(width: 720, height: 500), resizable: false, SettingsView(state: state, nav: nav)) }
    func showWelcome() {
        show("welcome", "Welcome to BuildBeacon", NSSize(width: 730, height: 560), resizable: false, WelcomeView(state: state, nav: nav) { [weak self] in self?.windows["welcome"]?.close() })
        windows["welcome"]?.titlebarAppearsTransparent = true; windows["welcome"]?.titleVisibility = .hidden
    }
    func windowWillClose(_ n: Notification) { if (n.object as? NSWindow) === windows["welcome"] { UserDefaults.standard.set(true, forKey: UIPrefs.welcomed) } }

    @objc private func settingsAction() { showSettings() }
    private static func menu() -> NSMenu {
        let m = NSMenu(); func sub(_ t: String, _ items: [NSMenuItem]) { let i = NSMenuItem(), s = NSMenu(title: t); items.forEach(s.addItem); i.submenu = s; m.addItem(i) }
        sub("BuildBeacon", [NSMenuItem(title: "Settings…", action: #selector(settingsAction), keyEquivalent: ","), .separator(), NSMenuItem(title: "Quit BuildBeacon", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")])
        sub("Edit", [NSMenuItem(title: "Cut", action: #selector(NSText.cut(_:)), keyEquivalent: "x"), NSMenuItem(title: "Copy", action: #selector(NSText.copy(_:)), keyEquivalent: "c"), NSMenuItem(title: "Paste", action: #selector(NSText.paste(_:)), keyEquivalent: "v"), NSMenuItem(title: "Select All", action: #selector(NSText.selectAll(_:)), keyEquivalent: "a")])
        sub("Window", [NSMenuItem(title: "Close", action: #selector(NSWindow.performClose(_:)), keyEquivalent: "w"), NSMenuItem(title: "Minimize", action: #selector(NSWindow.performMiniaturize(_:)), keyEquivalent: "m")])
        return m
    }
}
