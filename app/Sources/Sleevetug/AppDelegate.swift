import AppKit
import SwiftUI
import Observation
import TugCore

enum UIPrefs { static let notch = "ui.notch", notchBanner = "ui.notchBanner", notchHover = "ui.notchHover", notchAnywhere = "ui.notchAnywhere", menuText = "ui.menuText", welcomed = "ui.welcomed" }

@Observable @MainActor final class PanelNav {
    var detailID: String?
    var selected: String?
    var composing = false
    var expanded: Set<String> = []
    var windowRun: String?
    /// macOS hides menu bar items that don't fit beside the notch, without telling anyone.
    var iconHidden = false
    /// Set when a link, hot key or deck asks for the catch-up; the panel should show `state.catchUp`.
    var showingCatchUp = false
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
    /// Attached only while the panel is up: a hidden panel would otherwise redraw every second.
    private var panelContent: NSView!
    private var notch: NotchController!
    private var windows: [String: NSWindow] = [:]
    private var outside: Any?
    private var closedAt = Date.distantPast
    /// Links that arrived before the menu bar item existed.
    private var waitingURLs: [URL] = []
    private var terminate: DispatchSourceSignal?

    func applicationDidFinishLaunching(_ n: Notification) {
        UserDefaults.standard.register(defaults: [UIPrefs.menuText: true, UIPrefs.notch: true, UIPrefs.notchHover: true, UIPrefs.notchAnywhere: false, UIPrefs.notchBanner: false])
        NSApp.mainMenu = Self.menu()
        item = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        item.button?.target = self; item.button?.action = #selector(toggle); item.button?.sendAction(on: [.leftMouseDown, .rightMouseDown])
        item.button?.imagePosition = .imageLeading
        makePanel()
        notch = NotchController(state: state, nav: nav)
        state.saidElsewhere = { [weak self] in self?.notch.speaks(of: $0) ?? false }
        nav.openWindow = { [weak self] id in self?.showRecords(id) }
        nav.openSettings = { [weak self] in self?.showSettings() }
        nav.openWelcome = { [weak self] in self?.showWelcome() }
        state.openRunHandler = { [weak self] id in self?.nav.detailID = id; self?.showPanel() }
        state.openLinkHandler = { [weak self] link in self?.show(link) }
        state.islandAnswer = { [weak self] token, allow in self?.notch.islandPressed(token, allow: allow) }
        state.start()
        // `kill` should clean up like Quit does.
        signal(SIGTERM) { _ in }
        terminate = DispatchSource.makeSignalSource(signal: SIGTERM, queue: .main)
        terminate?.setEventHandler { NSApp.terminate(nil) }
        terminate?.resume()
        track()
        DispatchQueue.main.asyncAfter(deadline: .now() + 1) { [weak self] in MainActor.assumeIsolated { self?.render() } }
        // Deferred: AppKit registers defaults in the middle of SwiftUI's first text layout, and rendering from inside that crashes.
        NotificationCenter.default.addObserver(forName: UserDefaults.didChangeNotification, object: nil, queue: .main) { [weak self] _ in
            DispatchQueue.main.async { MainActor.assumeIsolated { self?.render() } }
        }
        NotificationCenter.default.addObserver(forName: NSApplication.didChangeScreenParametersNotification, object: nil, queue: .main) { [weak self] _ in MainActor.assumeIsolated { self?.render() } }
        if !UserDefaults.standard.bool(forKey: UIPrefs.welcomed) { showWelcome() }
        let a = CommandLine.arguments // lets scripts open a surface for screenshots
        func value(_ flag: String) -> String? { a.firstIndex(of: flag).flatMap { a.count > $0 + 1 ? a[$0 + 1] : nil } }
        if a.contains("--show-panel") || a.contains("--show-detail") || a.contains("--show-catchup") {
            let detail = value("--show-detail") ?? value("--run"), catchUp = a.contains("--show-catchup")
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.8) { [weak self] in
                MainActor.assumeIsolated {
                    if catchUp { self?.state.showLastCatchUp(); self?.nav.showingCatchUp = true }
                    self?.showPanel(); self?.nav.detailID = detail
                }
            }
        }
        if a.contains("--show-records") { showRecords(nil) }
        if a.contains("--show-settings") { showSettings() }
        #if TUG_DRIVE
        Drive.shared.start(state)
        #endif
        waitingURLs.forEach(state.open)
        waitingURLs = []
    }
    func application(_ application: NSApplication, open urls: [URL]) {
        if item == nil { waitingURLs += urls } else { urls.forEach(state.open) }
    }
    func applicationWillTerminate(_ n: Notification) {
        notch?.endLiveActivity() // one left behind would keep saying something nobody is watching
        state.shutdown()
    }

    private func show(_ link: DeepLink) {
        switch link {
        case .run(let id): nav.detailID = id
        case .catchup: nav.showingCatchUp = true; nav.detailID = nil
        default: break
        }
        if !panel.isVisible, !notch.isFull { showPanel() }
    }
    func applicationShouldHandleReopen(_ s: NSApplication, hasVisibleWindows f: Bool) -> Bool { showPanel(); return true }

    // MARK: menu bar

    private func track() {
        withObservationTracking { _ = state.headline; _ = state.attentionCount; _ = state.activeRuns.count; _ = state.runs.count { $0.state == .succeeded } } onChange: { [weak self] in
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
        b.setAccessibilityLabel("Sleevetug: \(state.headline.text)")
        b.toolTip = state.headline.text
        checkIcon(); notch.update()
    }
    private var notchRange: ClosedRange<CGFloat>? {
        guard let s = item?.button?.window?.screen ?? NSScreen.main, let l = s.auxiliaryTopLeftArea, let r = s.auxiliaryTopRightArea, r.minX > l.maxX else { return nil }
        return l.maxX...r.minX
    }
    private func checkIcon() {
        guard let f = item?.button?.window?.frame, f.width > 0 else { return }
        let hidden = notchRange.map { f.maxX > $0.lowerBound && f.minX < $0.upperBound } ?? false
        #if TUG_DRIVE
        if UserDefaults.standard.bool(forKey: "drive.iconShown") { nav.iconHidden = false; return }
        #endif
        if nav.iconHidden != hidden { nav.iconHidden = hidden }
    }

    // MARK: panel

    private func makePanel() {
        panel = KeyPanel(contentRect: NSRect(x: 0, y: 0, width: Metric.panelWidth, height: 560), styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: true)
        panel.isOpaque = false; panel.backgroundColor = .clear; panel.hasShadow = true; panel.level = .popUpMenu
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .transient]; panel.hidesOnDeactivate = false; panel.isReleasedWhenClosed = false
        panel.title = "Sleevetug"
        let host = NSHostingView(rootView: PanelView(state: state, nav: nav).clipShape(RoundedRectangle(cornerRadius: 20, style: .continuous)).overlay(RoundedRectangle(cornerRadius: 20, style: .continuous).strokeBorder(Tone.rule, lineWidth: 1)).ignoresSafeArea())
        host.sizingOptions = []
        panelContent = host
        panel.onCancel = { [weak self] in guard let self else { return }; if self.nav.composing { self.nav.composing = false } else if self.nav.detailID != nil { self.nav.detailID = nil } else { self.hidePanel() } }
        panel.delegate = self
    }
    /// The notch is the one surface on the display that has it. Elsewhere the panel hangs from the menu bar icon.
    private var usesNotch: Bool { notch.isOn && (item.button?.window?.screen == nil || nav.iconHidden || item.button?.window?.screen == notch.display) }
    @objc private func toggle() { if notch.isFull { notch.close() } else if panel.isVisible { hidePanel() } else if Date().timeIntervalSince(closedAt) > 0.15 { showPanel() } }
    private func showPanel() {
        if usesNotch { notch.showFull(); return }
        guard let b = item.button, let w = b.window else { return }
        checkIcon(); state.now = Date()
        var a = w.convertToScreen(b.convert(b.bounds, to: nil)); if nav.iconHidden, let n = notchRange { a.origin.x = (n.lowerBound + n.upperBound) / 2 - a.width / 2 }
        let s = (w.screen ?? NSScreen.main)!.visibleFrame
        let rows = state.projects.reduce(0) { $0 + $1.front.count }
        let h = min(s.height - 24, 660, max(nav.detailID != nil || nav.showingCatchUp ? 640 : 420, CGFloat(170 + state.projects.count * 44 + rows * 66 + state.attentionCount * 34)))
        panel.setFrame(NSRect(x: min(max(s.minX + 8, a.midX - Metric.panelWidth / 2), s.maxX - Metric.panelWidth - 8), y: s.maxY - h - 6, width: Metric.panelWidth, height: h), display: true)
        panel.contentView = panelContent
        panel.makeKeyAndOrderFront(nil); b.highlight(true)
        outside = NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown]) { [weak self] _ in MainActor.assumeIsolated { self?.hidePanel() } }
    }
    private func hidePanel() {
        if notch.isFull { notch.close() }
        guard panel.isVisible else { return }
        if let o = outside { NSEvent.removeMonitor(o); outside = nil }
        panel.orderOut(nil); panel.contentView = nil; item.button?.highlight(false); nav.detailID = nil; closedAt = Date()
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
    func showSettings() {
        show("settings", "Sleevetug Settings", NSSize(width: 720, height: 500), resizable: false, SettingsView(state: state, nav: nav))
        // The sidebar runs to the top of the window, so the title sits over the page it names.
        windows["settings"]?.styleMask.insert(.fullSizeContentView); windows["settings"]?.toolbarStyle = .unified
    }
    func showWelcome() {
        show("welcome", "Welcome to Sleevetug", NSSize(width: 730, height: 560), resizable: false, WelcomeView(state: state, nav: nav) { [weak self] in self?.windows["welcome"]?.close() })
        windows["welcome"]?.titlebarAppearsTransparent = true; windows["welcome"]?.titleVisibility = .hidden
    }
    func windowWillClose(_ n: Notification) { if (n.object as? NSWindow) === windows["welcome"] { UserDefaults.standard.set(true, forKey: UIPrefs.welcomed) } }

    @objc private func settingsAction() { showSettings() }
    private static func menu() -> NSMenu {
        let m = NSMenu(); func sub(_ t: String, _ items: [NSMenuItem]) { let i = NSMenuItem(), s = NSMenu(title: t); items.forEach(s.addItem); i.submenu = s; m.addItem(i) }
        sub("Sleevetug", [NSMenuItem(title: "Settings…", action: #selector(settingsAction), keyEquivalent: ","), .separator(), NSMenuItem(title: "Quit Sleevetug", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")])
        sub("Edit", [NSMenuItem(title: "Cut", action: #selector(NSText.cut(_:)), keyEquivalent: "x"), NSMenuItem(title: "Copy", action: #selector(NSText.copy(_:)), keyEquivalent: "c"), NSMenuItem(title: "Paste", action: #selector(NSText.paste(_:)), keyEquivalent: "v"), NSMenuItem(title: "Select All", action: #selector(NSText.selectAll(_:)), keyEquivalent: "a")])
        sub("Window", [NSMenuItem(title: "Close", action: #selector(NSWindow.performClose(_:)), keyEquivalent: "w"), NSMenuItem(title: "Minimize", action: #selector(NSWindow.performMiniaturize(_:)), keyEquivalent: "m")])
        return m
    }
}
