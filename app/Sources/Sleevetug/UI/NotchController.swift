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

/// Owns the window over the notch and decides which of its sizes it should be. Under a Dynamic Island the ambient
/// state is a Live Activity that macOS draws, which also opens to ask what a waiting agent wants; this window only
/// appears for the other cards, the glance and the panel, and for a request when there can be no Live Activity.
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
    /// A Live Activity only on a display with an island; a notch is drawn on by the app itself.
    private let island = LiveIslands.make()
    private var asking: DispatchWorkItem?, expiry: DispatchWorkItem?, hiding: DispatchWorkItem?
    private var tries = 0
    /// Which request the island's buttons answer.
    private var gate = IslandGate()
    /// Requests and questions the island has already opened for: each opens it once.
    private var opened: Set<String> = []
    private var arming: DispatchWorkItem?
    /// A run that needs you while the island isn't up yet. It gets a card if there turns out to be none.
    private var owed: String?
    /// A menu from a card is open: the card stays, though the pointer has left it.
    private var menuOpen = false
    /// A failure or a finished turn leaves the island after this; the menu bar icon keeps showing it.
    private let lingering: TimeInterval = 600

    init(state: AppState, nav: PanelNav) {
        self.state = state; self.nav = nav
        super.init()
        island?.onChange = { [weak self] in self?.update() }
        let center = NotificationCenter.default
        center.addObserver(forName: NSMenu.didBeginTrackingNotification, object: nil, queue: .main) { [weak self] _ in MainActor.assumeIsolated { self?.menuOpen = true } }
        center.addObserver(forName: NSMenu.didEndTrackingNotification, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self else { return }
                self.menuOpen = false
                if case .card = self.model.mode { self.after(3) { [weak self] in guard let self, !self.inside, !self.menuOpen else { return }; self.close() } }
            }
        }
    }

    var isFull: Bool { model.mode == .full }
    var isOn: Bool { panel != nil }
    /// The display the notch is on, if it is on.
    var display: NSScreen? { panel == nil ? nil : screen }

    /// Call when anything changes: settings, displays or runs.
    func update() {
        guard UserDefaults.standard.bool(forKey: UIPrefs.notch) || nav.iconHidden,
              let s = NSScreen.screens.first(where: { ScreenShape.of($0).cutout != .none }) ?? (UserDefaults.standard.bool(forKey: UIPrefs.notchAnywhere) ? NSScreen.screens.first : nil) else { remove(); return }
        let space = ScreenShape.of(s)
        if panel == nil || space != model.space || s != screen { screen = s; model.space = space; make() }
        speakUp()
        syncIsland()
        if !model.mode.open { settle() }
    }
    /// Ends the Live Activity before the app quits; one left behind would keep saying something that is no longer watched.
    func endLiveActivity() { island?.endBeforeQuit() }

    // MARK: Dynamic Island

    private func syncIsland() {
        expiry?.cancel()
        guard model.island else { gate.clear(); if island?.showing == true { Task { await island?.end() } }; return }
        if let island, island.showing {
            let now = islandSays()
            island.sync(now.brief, alert: now.alert)
        } else {
            gate.clear()
            island?.sync(state.brief(attentionFor: lingering), alert: nil)
        }
        // Nothing else may change when an old failure is due to leave, so look again then.
        let due = state.runs.filter { $0.needsAttention && $0.state != .needsInput }.map { $0.stateChangedAt.addingTimeInterval(lingering).timeIntervalSinceNow }.filter { $0 > 0 }.min()
        if let due {
            let w = DispatchWorkItem { [weak self] in MainActor.assumeIsolated { self?.update() } }
            expiry = w; DispatchQueue.main.asyncAfter(deadline: .now() + due + 1, execute: w)
        }
    }
    /// What the island should say now, and whether to open it. While an agent waits it carries the request.
    private func islandSays() -> (brief: Brief?, alert: LiveAlert?) {
        guard var brief = state.brief(attentionFor: lingering), brief.state == .needsInput else {
            gate.clear()
            return (state.brief(attentionFor: lingering), nil)
        }
        let waiting = state.runs.filter { $0.needsAttention && $0.state == .needsInput }.sorted { $0.stateChangedAt < $1.stateChangedAt }
        let asks = waiting.compactMap { state.answerRequest(for: $0.id) }.sorted { $0.createdAt < $1.createdAt }
        let before = gate.request
        var about = waiting.first, key: String?
        if let id = gate.present(asks.map(\.id)), let ask = asks.first(where: { $0.id == id }), let run = state.run(ask.runID) {
            about = run; key = id
            brief.runID = run.id
            brief.title = "\(state.name(run)) needs you"
            brief.detail = "\(run.provider?.displayName ?? run.toolName ?? "A run") is waiting for an answer"
            brief.also = waiting.count > 1 ? "\(waiting.count - 1) more waiting" : nil
            brief.ask = Brief.Ask(who: state.name(run), token: gate.token, text: IslandText.fits(ask.message) ? ask.message : nil, armed: gate.armed())
            if id != before { arm() }
        } else if let run = about {
            key = "\(run.id)|\(run.stateChangedAt.timeIntervalSince1970)"
            brief.ask = Brief.Ask(who: brief.runID.map { _ in state.name(run) })
        }
        guard let key, let about, !opened.contains(key) else { return (brief, nil) }
        opened.insert(key)
        // The same rules as notifications, and not while the panel is already showing it.
        guard wanted(about), model.mode != .full else { return (brief, nil) }
        return (brief, state.settings.notifications.sound ? .sound : .silent)
    }
    /// Allow once starts working a moment after its request appears.
    private func arm() {
        arming?.cancel()
        let w = DispatchWorkItem { [weak self] in MainActor.assumeIsolated { self?.syncIsland() } }
        arming = w; DispatchQueue.main.asyncAfter(deadline: .now() + IslandGate.armDelay + 0.05, execute: w)
    }
    /// Allow once or Deny, from the island's own buttons. Anything else arrives with the wrong token.
    func islandPressed(_ token: String, allow: Bool) {
        // Read again first: it may have been answered in the terminal a moment ago.
        state.refresh()
        if island?.showing == true, let id = gate.request, let ask = state.waitingRequest(id),
           gate.accepts(token, allow: allow, message: ask.message) == id {
            state.answer(id, allow: allow, by: "the Dynamic Island")
        }
        update()
    }
    /// The island can't say it after all, so the card does.
    private func giveCard() {
        guard let id = owed, let r = state.run(id), r.needsAttention, model.mode != .full, model.mode != .glance else { owed = nil; return }
        owed = nil
        speak(r)
    }
    private func speak(_ r: RunRecord) {
        go(.card(r.id))
        if state.settings.notifications.sound, !UserDefaults.standard.bool(forKey: UIPrefs.notchBanner), let s = NSSound(named: "Pop") { s.volume = 0.5; s.play() }
        rest(for: r)
    }
    /// macOS grants a Live Activity only to an app with a window on screen, so this runs once ours is showing.
    private func askIsland(after delay: TimeInterval = 0.35) {
        guard model.island, let island, !island.showing, asking == nil, state.brief(attentionFor: lingering) != nil else { return }
        let w = DispatchWorkItem { [weak self] in
            MainActor.assumeIsolated {
                guard let self else { return }
                self.asking = nil
                guard self.panel?.isVisible == true, let brief = self.state.brief(attentionFor: self.lingering) else { self.giveCard(); return }
                switch island.start(brief) {
                case .started:
                    self.tries = 0; self.owed = nil
                    self.syncIsland()
                    if !self.model.mode.open { self.settle() }
                case .notVisible: self.tries += 1; if self.tries < 4 { self.askIsland(after: 0.5) } else { self.tries = 0; self.giveCard() }
                case .refused: self.tries = 0; self.giveCard()
                }
            }
        }
        asking = w; DispatchQueue.main.asyncAfter(deadline: .now() + delay, execute: w)
    }

    private func make() {
        if panel == nil {
            let p = KeyPanel(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: true)
            p.isOpaque = false; p.backgroundColor = .clear; p.hasShadow = false; p.isReleasedWhenClosed = false; p.hidesOnDeactivate = false; p.animationBehavior = .none
            p.appearance = NSAppearance(named: .darkAqua)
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
        // Over the menu bar. Under a Dynamic Island, one level lower than over a notch: the island is macOS's own window
        // and stays on top, so our shape sits behind it and never covers anyone's Live Activity.
        panel?.level = model.island ? .statusBar : NSWindow.Level(rawValue: NSWindow.Level.mainMenu.rawValue + 3)
        frame(for: model.size)
        // Resting under an island there is nothing to draw, and a window there could take clicks meant for macOS.
        if model.island && model.mode == .rest { panel?.orderOut(nil) } else { panel?.orderFrontRegardless() }
    }
    private func remove() {
        guard let p = panel else { return }
        stopWatchingClicks(); timer?.cancel(); shrink?.cancel(); asking?.cancel(); asking = nil; expiry?.cancel(); hiding?.cancel()
        arming?.cancel(); gate.clear(); owed = nil
        if island?.showing == true { Task { await island?.end() } }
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
        let f = model.space.window(for: s, flare: model.mode == .rest ? 0 : model.island ? 1 : 14, halo: model.mode.open ? halo : 0)
        if panel?.frame != f { panel?.setFrame(f, display: true) }
    }

    // MARK: state

    private func go(_ m: NotchModel.Mode) {
        guard model.mode != m else { return }
        // Leave room for the shape to grow before it starts, so the first frame is not clipped.
        model.mode = m
        if m == .rest { model.content = .zero }
        if m.open { frame(for: CGSize(width: max(model.size.width, 440), height: max(model.size.height, 200))) }
        else if m == .lip && model.island { frame(for: CGSize(width: max(model.size.width, 240), height: model.size.height)) }
        hiding?.cancel()
        if m != .rest { panel?.orderFrontRegardless() }
        else if model.island {
            // Let it shrink back into the island first.
            let w = DispatchWorkItem { [weak self] in MainActor.assumeIsolated { guard let self, self.model.mode == .rest else { return }; self.panel?.orderOut(nil); self.inside = false } }
            hiding = w; DispatchQueue.main.asyncAfter(deadline: .now() + 0.45, execute: w)
        }
        shrinkSoon()
        if m.open || m == .lip { askIsland() }
        if m != .full { stopWatchingClicks() }
    }
    private func settle() {
        var quiet = state.activeRuns.isEmpty && state.attentionCount == 0
        // With an island, the system shows this; ours only stands in when it cannot (turned off, or refused).
        if model.island, let island {
            let brief = state.brief(attentionFor: lingering)
            quiet = quiet || island.showing || brief.map(island.wasDismissed) != false
        }
        go(quiet ? .rest : .lip)
        if model.mode == .lip { askIsland() }
    }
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
        // A waiting agent is the island's to show, where there is one: it opens itself (see `islandSays`).
        if r.state == .needsInput, model.island, let island {
            if !island.showing { owed = r.id; island.forgetDismissal() }
            if case .card = model.mode { close() }
            return
        }
        speak(r)
    }
    /// Whether this display's notch says it, so no banner is needed.
    func speaks(of r: RunRecord) -> Bool { isOn && wanted(r) && !UserDefaults.standard.bool(forKey: UIPrefs.notchBanner) }
    private func rest(for r: RunRecord) { after(r.state == .succeeded ? 4 : r.state == .needsInput ? 12 : 8) { [weak self] in guard let self, !self.inside, !self.menuOpen else { return }; self.close() } }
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
        let now = p.flatMap { p in panel.map { w in
            model.space.contains(CGPoint(x: p.x, y: w.contentView!.isFlipped ? p.y : w.frame.height - p.y), size: model.size, windowWidth: w.frame.width)
        } } ?? false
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
        case (false, .card): after(1.6) { [weak self] in guard let self, !self.inside, !self.menuOpen, self.model.mode != .full else { return }; self.close() }
        case (false, .rest), (false, .lip): timer?.cancel()
        default: break
        }
    }

    func showFull(_ id: String? = nil) {
        guard let p = panel, let s = screen else { return }
        if let id { nav.detailID = id }
        guard model.mode != .full else { return }
        timer?.cancel(); hiding?.cancel(); state.now = Date()
        let rows = state.projects.reduce(0) { $0 + $1.front.count }
        // A pending request adds its message and buttons to a row.
        let asks = state.runs.filter { state.answerRequest(for: $0.id) != nil }.count
        model.room = min(s.visibleFrame.height - 60, 580, max(400, CGFloat(170 + state.projects.count * 44 + rows * 62 + state.attentionCount * 34 + asks * 96)))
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
