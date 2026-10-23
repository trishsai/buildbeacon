import AppKit
import SwiftUI
import BeaconCore

/// Every state has its own silhouette, so colour is never the only signal.
struct StateShape: Shape {
    var state: RunState
    func path(in r: CGRect) -> Path {
        var p = Path()
        let u = min(r.width, r.height) / 12
        let o = CGPoint(x: r.midX - 6 * u, y: r.midY - 6 * u)
        func pt(_ x: CGFloat, _ y: CGFloat) -> CGPoint { CGPoint(x: o.x + x * u, y: o.y + y * u) }
        func box(_ x: CGFloat, _ y: CGFloat, _ w: CGFloat, _ h: CGFloat) -> CGRect { CGRect(origin: pt(x, y), size: CGSize(width: w * u, height: h * u)) }
        func stroke(_ line: Path, _ w: CGFloat) -> Path { line.strokedPath(.init(lineWidth: w * u, lineCap: .round, lineJoin: .round)) }
        switch state {
        case .running:
            p.addEllipse(in: box(1.5, 1.5, 9, 9))
        case .needsInput: // raised triangle: a request
            var t = Path(); t.move(to: pt(6, 1.8)); t.addLine(to: pt(10.8, 10)); t.addLine(to: pt(1.2, 10)); t.closeSubpath()
            return t.union(stroke(t, 1.6))
        case .failed: // solid square with a cut
            p.addRoundedRect(in: box(1, 1, 10, 10), cornerSize: CGSize(width: 2 * u, height: 2 * u))
            var x = Path(); x.move(to: pt(4, 4)); x.addLine(to: pt(8, 8)); x.move(to: pt(8, 4)); x.addLine(to: pt(4, 8))
            return p.subtracting(stroke(x, 1.5))
        case .yourTurn: // a caret in a ring: the prompt is yours
            p.addPath(stroke(Path(ellipseIn: box(1.4, 1.4, 9.2, 9.2)), 1.5))
            p.addRoundedRect(in: box(5.2, 3.8, 1.6, 4.4), cornerSize: CGSize(width: 0.6 * u, height: 0.6 * u))
        case .succeeded:
            var c = Path(); c.move(to: pt(1.8, 6.4)); c.addLine(to: pt(4.8, 9.4)); c.addLine(to: pt(10.4, 2.9)); p.addPath(stroke(c, 1.9))
        case .cancelled:
            p.addPath(stroke(Path(ellipseIn: box(1.4, 1.4, 9.2, 9.2)), 1.5))
            var l = Path(); l.move(to: pt(3.3, 8.7)); l.addLine(to: pt(8.7, 3.3)); p.addPath(stroke(l, 1.5))
        case .ended:
            p.addRoundedRect(in: box(1.6, 5, 8.8, 2), cornerSize: CGSize(width: u, height: u))
        case .unknown:
            p.addPath(Path(ellipseIn: box(1.4, 1.4, 9.2, 9.2)).strokedPath(.init(lineWidth: 1.5 * u, dash: [2.2 * u, 1.9 * u])))
            p.addEllipse(in: box(5, 5, 2, 2))
        }
        return p
    }
}

struct StateGlyph: View {
    var state: RunState
    var size: CGFloat = 12
    /// Bump when real output or a hook event arrives. The lamp answers actual activity, never a timer.
    var activity: Date? = nil
    @Environment(\.accessibilityReduceMotion) private var still
    @Environment(\.backgroundProminence) private var prominence
    @State private var ping = false
    var body: some View {
        StateShape(state: state).fill(prominence == .increased ? Color.white : Tone.of(state), style: FillStyle(eoFill: false))
            .frame(width: size, height: size)
            .background(Circle().fill(Tone.signal.opacity(ping ? 0 : 0.45)).scaleEffect(ping ? 2.1 : 0.9).opacity(state == .running && !still ? 1 : 0))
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

/// The BuildBeacon mark. Its lamp takes the silhouette of the state.
struct MarkShape {
    static func body(_ r: CGRect) -> Path {
        let u = r.width / 24
        func b(_ x: CGFloat, _ y: CGFloat, _ w: CGFloat, _ h: CGFloat) -> CGRect { CGRect(x: r.minX + x * u, y: r.minY + y * u, width: w * u, height: h * u) }
        var p = Path()
        p.addRoundedRect(in: b(2.5, 3, 4.5, 18), cornerSize: CGSize(width: 1.1 * u, height: 1.1 * u))
        p.addRoundedRect(in: b(8.5, 3, 3.6, 8.25), cornerSize: CGSize(width: 0.9 * u, height: 0.9 * u))
        p.addPath(UnevenRoundedRectangle(topLeadingRadius: 0.8 * u, bottomLeadingRadius: 0.8 * u, bottomTrailingRadius: 4.12 * u, topTrailingRadius: 4.12 * u).path(in: b(8.5, 12.75, 13.22, 8.25)))
        return p
    }
    static func lampRect(_ r: CGRect) -> CGRect {
        let u = r.width / 24
        return CGRect(x: r.minX + 13.4 * u, y: r.minY + 2.9 * u, width: 8.45 * u, height: 8.45 * u)
    }
    static func lamp(_ r: CGRect, _ state: RunState?) -> Path {
        let l = lampRect(r)
        guard let state else { let w = l.width * 0.17; return Path(ellipseIn: l.insetBy(dx: w / 2, dy: w / 2)).strokedPath(.init(lineWidth: w)) }
        return StateShape(state: state).path(in: state == .running ? l.insetBy(dx: -l.width * 0.15, dy: -l.width * 0.15) : l)
    }
}

struct Mark: View {
    var size: CGFloat = 28
    var state: RunState? = .running
    var body: some View {
        Canvas { c, s in
            let r = CGRect(origin: .zero, size: s)
            c.fill(MarkShape.body(r), with: .color(Tone.ink))
            c.fill(MarkShape.lamp(r, state), with: .color(state.map { Tone.of($0) } ?? Tone.soft))
        }.frame(width: size, height: size).accessibilityHidden(true)
    }
}

enum MenuBarIcon {
    static func image(_ state: RunState?) -> NSImage {
        let img = NSImage(size: NSSize(width: 19, height: 19), flipped: true) { r in
            guard let c = NSGraphicsContext.current?.cgContext else { return false }
            c.addPath(MarkShape.body(r).cgPath); c.setFillColor(NSColor.labelColor.cgColor); c.fillPath()
            c.addPath(MarkShape.lamp(r, state).cgPath)
            c.setFillColor((state.map { $0 == .yourTurn || $0 == .succeeded ? NSColor.labelColor : Tone.ns($0) } ?? NSColor.labelColor).cgColor)
            c.fillPath()
            return true
        }
        img.isTemplate = state == nil
        return img
    }
}
