import AppKit
import SwiftUI
import TugCore

/// Every state has its own silhouette, so colour is never the only signal.
/// Drawn in a 24-point box, the same shapes as the deck keys and the website.
struct StateShape: Shape {
    var state: RunState
    func path(in r: CGRect) -> Path {
        let u = min(r.width, r.height) / 24, o = CGPoint(x: r.midX - 12 * u, y: r.midY - 12 * u)
        func pt(_ x: CGFloat, _ y: CGFloat) -> CGPoint { CGPoint(x: o.x + x * u, y: o.y + y * u) }
        func lines(_ runs: [[(CGFloat, CGFloat)]], _ w: CGFloat, close: Bool = false) -> Path {
            var p = Path()
            for run in runs { p.addLines(run.map { pt($0.0, $0.1) }); if close { p.closeSubpath() } }
            let s = p.strokedPath(.init(lineWidth: w * u, lineCap: .round, lineJoin: .round))
            return close ? p.union(s) : s
        }
        func ring(_ q: CGFloat, _ w: CGFloat, dash: [CGFloat] = []) -> Path {
            Path(ellipseIn: CGRect(x: o.x + (12 - q) * u, y: o.y + (12 - q) * u, width: 2 * q * u, height: 2 * q * u)).strokedPath(.init(lineWidth: w * u, dash: dash.map { $0 * u }))
        }
        switch state {
        case .running: return Path(ellipseIn: CGRect(x: o.x + 4 * u, y: o.y + 4 * u, width: 16 * u, height: 16 * u))
        case .needsInput: return lines([[(12, 5.4), (19.6, 18.6), (4.4, 18.6)]], 3, close: true)
        case .failed: return lines([[(6.5, 6.5), (17.5, 17.5)], [(17.5, 6.5), (6.5, 17.5)]], 4.4)
        case .yourTurn: return lines([[(8, 5), (16, 12), (8, 19)]], 4)
        case .succeeded: return lines([[(5, 12.8), (9.6, 17.4), (19.2, 7)]], 4)
        case .cancelled: return ring(7.4, 3).union(lines([[(7, 17), (17, 7)]], 3))
        case .ended: return lines([[(5, 12), (19, 12)]], 4)
        case .unknown: return ring(7.6, 3, dash: [4, 4])
        }
    }
}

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

/// The Sleevetug mark: a "t" whose crossbar has been given a pull.
struct MarkShape {
    static func stem(_ r: CGRect, short: Bool = false) -> Path {
        let u = r.width / 28; func pt(_ x: CGFloat, _ y: CGFloat) -> CGPoint { CGPoint(x: r.minX + x * u, y: r.minY + y * u) }
        var p = Path(); p.move(to: pt(11.2, 4.6)); p.addLine(to: pt(11.2, 16.8))
        if short { p.addCurve(to: pt(14.6, 22.6), control1: pt(11.2, 20), control2: pt(12.4, 22)) }
        else { p.addCurve(to: pt(18.4, 23), control1: pt(11.2, 21), control2: pt(13.8, 23.6)) }
        return p
    }
    static func bar(_ r: CGRect) -> Path {
        let u = r.width / 28; func pt(_ x: CGFloat, _ y: CGFloat) -> CGPoint { CGPoint(x: r.minX + x * u, y: r.minY + y * u) }
        var p = Path(); p.move(to: pt(4, 13.4)); p.addCurve(to: pt(12.4, 12.3), control1: pt(6.6, 11.9), control2: pt(9.2, 12.4)); p.addCurve(to: pt(22, 3), control1: pt(17.4, 12.1), control2: pt(20.7, 9.5))
        return p
    }
    static func lampRect(_ r: CGRect) -> CGRect { let u = r.width / 28; return CGRect(x: r.minX + 16.6 * u, y: r.minY + 14.4 * u, width: 12.4 * u, height: 12.4 * u) }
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
