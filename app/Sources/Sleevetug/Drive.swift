#if TUG_DRIVE
import AppKit

/// Test builds only (`-DTUG_DRIVE`). Reads lines appended to $TUG_DRIVE and sends real events to this app's own windows.
/// win <title part> | click <x> <y> (points from the window's top left) | type <text> | key <char> [cmd|opt|shift] | hover [<x> <y>] | light | dark | first
@MainActor final class Drive {
    static let shared = Drive()
    private var done = 0, target = "", timer: Timer?
    private var state: AppState?
    func start(_ state: AppState) {
        self.state = state
        guard let p = ProcessInfo.processInfo.environment["TUG_DRIVE"] else { return }
        timer = Timer.scheduledTimer(withTimeInterval: 0.1, repeats: true) { _ in MainActor.assumeIsolated { self.poll(p) } }
        RunLoop.main.add(timer!, forMode: .common)
    }
    private var window: NSWindow? {
        let visible = NSApp.windows.filter { $0.isVisible && $0.className != "NSStatusBarWindow" && $0.title != "Sleevetug indicator" }
        if let sheet = visible.first(where: { $0.isSheet }) { return sheet }
        return target.isEmpty ? visible.first(where: { $0.isKeyWindow }) ?? visible.first(where: { $0 is NSPanel }) ?? visible.first : visible.first { $0.title.contains(target) }
    }
    private func poll(_ p: String) {
        let lines = ((try? String(contentsOfFile: p, encoding: .utf8)) ?? "").split(separator: "\n").map(String.init)
        while done < lines.count { let l = lines[done]; done += 1; run(l) }
    }
    private func run(_ l: String) {
        let a = l.split(separator: " ").map(String.init); guard let c = a.first else { return }
        if c == "away" || c == "back" { state?.driveAway(c == "away"); return }
        if c == "link", a.count > 1, let url = URL(string: a[1]) { state?.open(url); return }
        if c == "win" { target = a.dropFirst().joined(separator: " "); return }
        if c == "light" { NSApp.appearance = NSAppearance(named: .aqua); return }
        if c == "dark" { NSApp.appearance = NSAppearance(named: .darkAqua); return }
        guard let w = window else { print("drive: no window for \(l)"); return }
        let t = ProcessInfo.processInfo.systemUptime
        switch c {
        case "first": print("drive: \(w.title) key=\(w.isKeyWindow) first=\(String(describing: w.firstResponder))")
        case "hover": // points from the window's top left; no position means the pointer left
            let at = a.count > 2 ? NSPoint(x: Double(a[1])!, y: w.frame.height - Double(a[2])!) : NSPoint(x: -99, y: -99)
            w.contentView?.mouseMoved(with: NSEvent.mouseEvent(with: .mouseMoved, location: at, modifierFlags: [], timestamp: t, windowNumber: w.windowNumber, context: nil, eventNumber: 0, clickCount: 0, pressure: 0)!)
        case "click":
            let at = NSPoint(x: Double(a[1])!, y: w.frame.height - Double(a[2])!)
            mark(at, w)
            for k in [NSEvent.EventType.leftMouseDown, .leftMouseUp] {
                NSApp.postEvent(NSEvent.mouseEvent(with: k, location: at, modifierFlags: [], timestamp: t, windowNumber: w.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: 1)!, atStart: false)
            }
        case "type": for ch in l.dropFirst(5) { key(String(ch), [], w) }
        case "key":
            let names = ["return": "\r", "esc": "\u{1b}", "tab": "\t", "space": " ", "down": "\u{F701}", "up": "\u{F700}"]
            var m: NSEvent.ModifierFlags = []; for x in a.dropFirst(2) { m.insert(x == "cmd" ? .command : x == "opt" ? .option : .shift) }
            key(names[a[1]] ?? a[1], m, w)
        default: print("drive: ? \(l)")
        }
        fflush(stdout)
    }
    /// Shows where a click landed, so recordings can be followed.
    private func mark(_ p: NSPoint, _ w: NSWindow) {
        let o = NSWindow(contentRect: NSRect(x: w.frame.minX + p.x - 16, y: w.frame.minY + p.y - 16, width: 32, height: 32), styleMask: .borderless, backing: .buffered, defer: false)
        o.isOpaque = false; o.backgroundColor = .clear; o.ignoresMouseEvents = true; o.level = .screenSaver; o.isReleasedWhenClosed = false; o.title = "Sleevetug indicator"
        let v = NSView(); v.wantsLayer = true; o.contentView = v
        v.layer?.cornerRadius = 16; v.layer?.borderWidth = 2; v.layer?.borderColor = NSColor.white.cgColor; v.layer?.backgroundColor = NSColor.white.withAlphaComponent(0.25).cgColor
        o.orderFrontRegardless()
        NSAnimationContext.runAnimationGroup({ $0.duration = 0.6; o.animator().alphaValue = 0 }) { MainActor.assumeIsolated { o.orderOut(nil) } }
    }
    private func key(_ s: String, _ m: NSEvent.ModifierFlags, _ w: NSWindow) {
        let codes: [String: UInt16] = ["\r": 36, "\u{1b}": 53, "\t": 48, " ": 49, "\u{F701}": 125, "\u{F700}": 126]
        for k in [NSEvent.EventType.keyDown, .keyUp] {
            NSApp.postEvent(NSEvent.keyEvent(with: k, location: .zero, modifierFlags: m, timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: w.windowNumber, context: nil, characters: s, charactersIgnoringModifiers: s, isARepeat: false, keyCode: codes[s] ?? 0)!, atStart: false)
        }
    }
}
#endif
