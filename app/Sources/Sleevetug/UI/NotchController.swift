import AppKit
import SwiftUI
import TugCore

/// Tells the controller where the pointer is, even though the app is never active.
private final class NotchHost: NSHostingView<NotchSurface> {
    var pointer: (NSPoint?) -> Void = { _ in }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        trackingAreas.filter { $0.owner === self && $0.userInfo?["notch"] != nil }.forEach(removeTrackingArea)
        addTrackingArea(NSTrackingArea(rect: .zero, options: [.mouseEnteredAndExited, .mouseMoved, .activeAlways, .inVisibleRect], owner: self, userInfo: ["notch": true]))
    }
    override func mouseEntered(with e: NSEvent) { super.mouseEntered(with: e); pointer(convert(e.locationInWindow, from: nil)) }
    override func mouseMoved(with e: NSEvent) { super.mouseMoved(with: e); pointer(convert(e.locationInWindow, from: nil)) }
    override func mouseExited(with e: NSEvent) { super.mouseExited(with: e); pointer(nil) }
}

/// Owns the window over the notch and decides which of its sizes it should be.
@MainActor final class NotchController: NSObject, NSWindowDelegate {
    let model = NotchModel()
    private let state: AppState, nav: PanelNav
    private var panel: KeyPanel?
    private var screen: NSScreen?
    private var inside = false
    private var timer: DispatchWorkItem?, shrink: DispatchWorkItem?
    private var outside: Any?
    /// Runs already spoken about, by state and time, so each one speaks once.
    private var spoken: Set<String>?
    /// Room around the shape for its shadow.
    private let halo: CGFloat = 36

    init(state: AppState, nav: PanelNav) { self.state = state; self.nav = nav }

    var isFull: Bool { model.mode == .full }
    var isOn: Bool { panel != nil }
    /// The display the notch is on, if it is on.
    var display: NSScreen? { panel == nil ? nil : screen }

    /// Call when anything changes: settings, displays or runs.
    func update() {
        guard UserDefaults.standard.bool(forKey: UIPrefs.notch) || nav.iconHidden,
              let s = NSScreen.screens.first(where: { NotchSpace.of($0).real }) ?? (UserDefaults.standard.bool(forKey: UIPrefs.notchAnywhere) ? NSScreen.screens.first : nil) else { remove(); return }
        let space = NotchSpace.of(s)
        if panel == nil || space != model.space || s != screen { screen = s; model.space = space; make() }
        speakUp()
        if !model.mode.open { settle() }
    }

    private func make() {
        if panel == nil {
            let p = KeyPanel(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: true)
            p.isOpaque = false; p.backgroundColor = .clear; p.hasShadow = false; p.isReleasedWhenClosed = false; p.hidesOnDeactivate = false
            p.level = NSWindow.Level(rawValue: NSWindow.Level.mainMenu.rawValue + 3); p.appearance = NSAppearance(named: .darkAqua)
            p.collectionBehavior = [.canJoinAllSpaces, .stationary, .fullScreenAuxiliary, .ignoresCycle]; p.title = "Sleevetug notch"
            p.onCancel = { [weak self] in self?.back() }
            p.delegate = self
            let host = NotchHost(rootView: NotchSurface(state: state, nav: nav, model: model, act: NotchActions(
                press: { [weak self] in self?.showFull() }, measured: { [weak self] in self?.measured($0) },
                full: { [weak self] in self?.showFull($0) }, close: { [weak self] in self?.close() })))
            host.sizingOptions = []; host.safeAreaRegions = []
            host.pointer = { [weak self] in self?.pointer($0) }
            p.contentView = host
            panel = p
        }
        frame(for: model.size)
        panel?.orderFrontRegardless()
    }
    private func remove() {
        guard let p = panel else { return }
        stopWatchingClicks(); timer?.cancel(); shrink?.cancel()
        p.orderOut(nil); p.contentView = nil; panel = nil; model.mode = .rest; spoken = nil
    }

    // MARK: size

    /// The window is only ever as large as what it shows, so it never catches a click meant for something else.
    private func measured(_ s: CGSize) {
        guard s != model.content else { return }
        let before = model.size
        model.content = s
        let after = model.size
        if after.width > before.width || after.height > before.height { shrink?.cancel(); frame(for: CGSize(width: max(before.width, after.width), height: max(before.height, after.height))) }
        shrinkSoon()
    }
    private func shrinkSoon() {
        shrink?.cancel()
        let w = DispatchWorkItem { [weak self] in MainActor.assumeIsolated { guard let self else { return }; self.frame(for: self.model.size) } }
        shrink = w; DispatchQueue.main.asyncAfter(deadline: .now() + 0.6, execute: w)
    }
    private func frame(for s: CGSize) {
        let m = model.mode.open ? halo : 0, w = s.width + 2 * (model.mode == .rest ? 0 : 14) + 2 * m, h = max(1, s.height + m), sp = model.space
        let f = NSRect(x: (sp.midX - w / 2).rounded(), y: sp.top - h, width: w, height: h)
        if panel?.frame != f { panel?.setFrame(f, display: true) }
    }

    // MARK: state

    private func go(_ m: NotchModel.Mode) {
        guard model.mode != m else { return }
        // Leave room for the shape to grow before it starts, so the first frame is not clipped.
        model.mode = m
        if m == .rest { model.content = .zero }
        if m.open { frame(for: CGSize(width: max(model.size.width, 440), height: max(model.size.height, 200))) }
        shrinkSoon()
        if m != .full { stopWatchingClicks() }
    }
    private func settle() { go(state.activeRuns.isEmpty && state.attentionCount == 0 ? .rest : .lip) }
    private func after(_ s: TimeInterval, _ f: @escaping @MainActor () -> Void) {
        timer?.cancel()
        let w = DispatchWorkItem { MainActor.assumeIsolated(f) }
        timer = w; DispatchQueue.main.asyncAfter(deadline: .now() + s, execute: w)
    }

    /// A run that newly needs you gets the notch once. After that it is a mark on the lip until you deal with it.
    private func speakUp() {
        func key(_ r: RunRecord) -> String { "\(r.id)|\(r.state.rawValue)|\(r.stateChangedAt.timeIntervalSince1970)" }
        let news = state.runs.filter { $0.needsAttention || ($0.state == .succeeded && Date().timeIntervalSince($0.endedAt ?? .distantPast) < 20) }
        guard var said = spoken else { spoken = Set(news.map(key)); return }
        let fresh = news.filter { !said.contains(key($0)) }
        said = Set(news.map(key)); spoken = said
        if case .card(let id) = model.mode, let r = state.run(id), !r.needsAttention, r.state != .succeeded { close() } // dealt with elsewhere
        guard model.mode != .full, model.mode != .glance, let r = fresh.filter(wanted).byUrgency.first ?? fresh.first(where: wanted) else { return }
        go(.card(r.id))
        if state.settings.notifications.sound, !UserDefaults.standard.bool(forKey: UIPrefs.notchBanner), let s = NSSound(named: "Pop") { s.volume = 0.5; s.play() }
        rest(for: r)
    }
    /// Whether this display's notch says it, so no banner is needed.
    func speaks(of r: RunRecord) -> Bool { isOn && wanted(r) && !UserDefaults.standard.bool(forKey: UIPrefs.notchBanner) }
    private func rest(for r: RunRecord) { after(r.state == .succeeded ? 4 : r.state == .needsInput ? 12 : 8) { [weak self] in guard let self, !self.inside else { return }; self.close() } }
    /// The same rules as notifications: muted projects, quiet hours and what you asked to hear about.
    private func wanted(_ r: RunRecord) -> Bool {
        let n = state.settings.notifications
        guard !n.isQuiet(), state.settings.projects[r.projectPath]?.notificationsMuted != true else { return false }
        switch r.state {
        case .failed, .unknown: return n.onFailure
        case .needsInput: return n.onNeedsInput
        case .yourTurn: return n.onTurnFinished
        case .succeeded: return n.onSuccess && r.elapsed >= n.minimumSuccessSeconds
        default: return false
        }
    }

    private func pointer(_ p: NSPoint?) {
        let s = model.size, w = panel?.frame.width ?? 0
        let now = p.map { abs($0.x - w / 2) <= s.width / 2 && (panel!.contentView!.isFlipped ? $0.y : panel!.frame.height - $0.y) <= s.height } ?? false
        guard now != inside else { return }
        inside = now
        switch (now, model.mode) {
        case (true, .rest), (true, .lip):
            // A pointer passing through on its way to the menu bar should not open anything.
            after(0.18) { [weak self] in
                guard let self, self.inside, !self.model.mode.open, UserDefaults.standard.bool(forKey: UIPrefs.notchHover) else { return }
                self.state.now = Date()
                NSHapticFeedbackManager.defaultPerformer.perform(.alignment, performanceTime: .now)
                self.go(.glance)
            }
        case (true, .card): timer?.cancel()
        case (false, .glance): after(0.22) { [weak self] in guard let self, !self.inside, self.model.mode == .glance else { return }; self.close() }
        case (false, .card): after(1.6) { [weak self] in guard let self, !self.inside, self.model.mode != .full else { return }; self.close() }
        case (false, .rest), (false, .lip): timer?.cancel()
        default: break
        }
    }

    func showFull(_ id: String? = nil) {
        guard let p = panel, let s = screen else { return }
        if let id { nav.detailID = id }
        guard model.mode != .full else { return }
        timer?.cancel(); state.now = Date()
        let rows = state.projects.reduce(0) { $0 + $1.front.count }
        model.room = min(s.visibleFrame.height - 60, 580, max(400, CGFloat(170 + state.projects.count * 44 + rows * 62 + state.attentionCount * 34)))
        go(.full)
        p.makeKeyAndOrderFront(nil)
        outside = NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown]) { [weak self] _ in MainActor.assumeIsolated { self?.close() } }
    }
    func close() {
        timer?.cancel(); stopWatchingClicks()
        if model.mode == .full { nav.detailID = nil; nav.showingCatchUp = false; nav.composing = false; panel?.resignKey() }
        settle()
    }
    func toggle() { model.mode == .full ? close() : showFull() }
    /// Escape goes back one step before it closes.
    private func back() {
        if nav.composing { nav.composing = false } else if nav.showingCatchUp { nav.showingCatchUp = false } else if nav.detailID != nil { nav.detailID = nil } else { close() }
    }
    /// Another window took over. A folder picker is part of the panel, so it does not count.
    func windowDidResignKey(_ n: Notification) {
        DispatchQueue.main.async { MainActor.assumeIsolated { if self.model.mode == .full, NSApp.modalWindow == nil, self.panel?.attachedSheet == nil, NSApp.keyWindow !== self.panel { self.close() } } }
    }
    private func stopWatchingClicks() { if let o = outside { NSEvent.removeMonitor(o); outside = nil } }
}
