import AppKit
import SwiftUI
import TugCore
import TugLive

struct StateGlyph: View {
    var state: RunState
    var size: CGFloat = 14
    /// Bump when real output or a hook event arrives. The lamp answers actual activity, never a timer.
    var activity: Date? = nil
    @Environment(\.accessibilityReduceMotion) private var still
    @Environment(\.backgroundProminence) private var prominence
    @State private var ping = false
    var body: some View {
        StateShape(state: state).fill(prominence == .increased ? Color.white : Tone.of(state))
            .frame(width: size, height: size)
            .background(Circle().fill(Tone.signal.opacity(ping ? 0 : 0.45)).scaleEffect(ping ? 1.7 : 0.7).opacity(state == .running && !still ? 1 : 0))
            .id(state)
            .transition(still ? .opacity : .scale(scale: 0.6).combined(with: .opacity))
            .animation(.easeOut(duration: 0.22), value: state)
            .onAppear { ping = true }
            .onChange(of: activity) { _, _ in
                guard state == .running, !still else { return }
                var t = Transaction(); t.disablesAnimations = true
                withTransaction(t) { ping = false }
                withAnimation(.easeOut(duration: 0.7)) { ping = true }
            }
            .accessibilityLabel(state.label)
    }
}

/// The state as a filled tile, for the one thing on a surface that matters most.
struct StateBadge: View {
    var state: RunState
    var size: CGFloat = 36
    var body: some View {
        let c = Tone.badge(state)
        RoundedRectangle(cornerRadius: size * 0.29, style: .continuous).fill(c.fill)
            .overlay(StateShape(state: state).fill(c.ink).frame(width: size * 0.62, height: size * 0.62))
            .frame(width: size, height: size).accessibilityLabel(state.label)
    }
}

struct Mark: View {
    var size: CGFloat = 28
    var state: RunState? = nil
    var body: some View {
        ZStack {
            MarkShape.stem(CGRect(x: 0, y: 0, width: size, height: size), short: state != nil)
                .stroke(LinearGradient(colors: [Color(nsColor: Tone.hex(0xFF8FB8)), Color(nsColor: Tone.hex(0xCD6FC7)), Color(nsColor: Tone.hex(0x5A3FD2))], startPoint: .top, endPoint: .bottom), style: .init(lineWidth: size * 5 / 28, lineCap: .round, lineJoin: .round))
            MarkShape.bar(CGRect(x: 0, y: 0, width: size, height: size))
                .stroke(Color(nsColor: Tone.hex(0xFF6F9F)), style: .init(lineWidth: size * 4.2 / 28, lineCap: .round, lineJoin: .round))
            if let state { let l = MarkShape.lampRect(CGRect(x: 0, y: 0, width: size, height: size)); StateShape(state: state).fill(Tone.of(state)).frame(width: l.width, height: l.height).position(x: l.midX, y: l.midY) }
        }.frame(width: size, height: size).accessibilityHidden(true)
    }
}

enum MenuBarIcon {
    static func image(_ state: RunState?) -> NSImage {
        let img = NSImage(size: NSSize(width: 19, height: 18), flipped: true) { b in
            guard let c = NSGraphicsContext.current?.cgContext else { return false }
            let r = CGRect(x: 0, y: 0, width: 18, height: 18).offsetBy(dx: b.minX, dy: b.minY)
            c.setLineCap(.round); c.setLineJoin(.round); c.setStrokeColor(NSColor.labelColor.cgColor); c.setLineWidth(2.1)
            c.addPath(MarkShape.stem(r, short: state != nil).cgPath); c.strokePath()
            c.addPath(MarkShape.bar(r).cgPath); c.strokePath()
            if let state {
                c.addPath(StateShape(state: state).path(in: MarkShape.lampRect(r)).cgPath)
                c.setFillColor((state == .succeeded ? NSColor.labelColor : Tone.ns(state)).cgColor); c.fillPath()
            }
            return true
        }
        img.isTemplate = state == nil
        return img
    }
}
