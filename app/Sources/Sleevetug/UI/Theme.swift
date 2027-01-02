import AppKit
import SwiftUI
import TugCore
import TugLive

/// Role-named colours. Blush and ink carry the interface; violet, amber and coral each have one job.
enum Tone {
    private static func dyn(_ light: UInt32, _ dark: UInt32) -> NSColor {
        NSColor(name: nil) { a in
            hex(a.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua ? dark : light)
        }
    }
    static func hex(_ v: UInt32) -> NSColor {
        NSColor(srgbRed: CGFloat(v >> 16 & 255) / 255, green: CGFloat(v >> 8 & 255) / 255, blue: CGFloat(v & 255) / 255, alpha: 1)
    }
    static let nsGround = dyn(0xFDF6F9, 0x130D24)
    static let nsRaised = dyn(0xFFFFFF, 0x1E1738)
    static let nsWell = dyn(0xF6E9F0, 0x0D0819)
    static let nsInk = dyn(0x1A1140, 0xF8F1FB)
    static let nsSoft = dyn(0x5E4E86, 0xB7A8D8)
    static let nsRule = dyn(0xEBDAE6, 0x31284F)
    static let nsTrace = dyn(0xB79FCF, 0x73639C)
    static let nsSignal = dyn(0x7846D2, StateColor.dark(.running))
    static let nsRequest = dyn(0xA34A00, StateColor.dark(.needsInput))
    static let nsFault = dyn(0xC81E4A, StateColor.dark(.failed))
    static let nsTurn = dyn(0xA0308A, StateColor.dark(.yourTurn))
    static let nsDone = dyn(0x382DA8, StateColor.dark(.succeeded))

    static let ground = Color(nsColor: nsGround), raised = Color(nsColor: nsRaised), well = Color(nsColor: nsWell)
    static let ink = Color(nsColor: nsInk), soft = Color(nsColor: nsSoft), rule = Color(nsColor: nsRule), trace = Color(nsColor: nsTrace)
    static let signal = Color(nsColor: nsSignal), request = Color(nsColor: nsRequest), fault = Color(nsColor: nsFault)

    /// Rose Flare, for threads and the mark only.
    static let flare = [Color(nsColor: hex(0xF6A2C2)), Color(nsColor: hex(0xCD6FC7)), Color(nsColor: hex(0x9A7BF5))]

    static func ns(_ s: RunState) -> NSColor {
        switch s {
        case .running: return nsSignal
        case .needsInput: return nsRequest
        case .failed: return nsFault
        case .yourTurn: return nsTurn
        case .succeeded: return nsDone
        default: return nsSoft
        }
    }
    static func of(_ s: RunState) -> Color { Color(nsColor: ns(s)) }

    /// The filled badge: a tile and the ink on it. The same pairs as the deck keys.
    static func badge(_ s: RunState) -> (fill: Color, ink: Color) {
        let v: (UInt32, UInt32) = switch s {
        case .running: (0x7846D2, 0xFFFFFF)
        case .needsInput: (0xFFA64D, 0x3B1600)
        case .failed: (0xFF5D80, 0x2B0414)
        case .yourTurn: (0xF08FC4, 0x33093A)
        case .succeeded: (0xE9E3FF, 0x382DA8)
        default: (0xDDD0DF, 0x1A1140)
        }
        return (Color(nsColor: hex(v.0)), Color(nsColor: hex(v.1)))
    }
}

/// What a surface is painted with. Inside the notch it is black, so the panel and the hardware are one shape.
private struct GroundKey: EnvironmentKey { static let defaultValue = Tone.ground }
extension EnvironmentValues { var ground: Color { get { self[GroundKey.self] } set { self[GroundKey.self] = newValue } } }

enum Metric { static let pad: CGFloat = 18, gutter: CGFloat = 26, panelWidth: CGFloat = 440 }

enum Motion {
    /// Critically damped: for things that must not wobble.
    static let settle = Animation.spring(response: 0.36, dampingFraction: 1)
    /// For things that arrive.
    static let arrive = Animation.spring(response: 0.42, dampingFraction: 0.76)
    static let quick = Animation.timingCurve(0.23, 1, 0.32, 1, duration: 0.2)
}

extension Font {
    static let headline1 = Font.system(size: 19, weight: .semibold, design: .rounded)
    static let title = Font.system(size: 14.5, weight: .semibold, design: .rounded)
    static let bodyText = Font.system(size: 12.5)
    static let small = Font.system(size: 11.5)
    static let command = Font.system(size: 12.5, weight: .medium, design: .monospaced)
    static let output = Font.system(size: 11.5, design: .monospaced)
}

enum Fmt {
    static func span(_ t: TimeInterval) -> String {
        let s = Int(t)
        if s < 60 { return s < 1 ? "<1s" : "\(s)s" }
        if s < 3600 { return "\(s / 60)m \(String(format: "%02d", s % 60))s" }
        return "\(s / 3600)h \(String(format: "%02d", s % 3600 / 60))m"
    }
    static func ago(_ d: Date, now: Date) -> String {
        let s = Int(max(0, now.timeIntervalSince(d)))
        if s < 60 { return "just now" }
        if s < 3600 { return "\(s / 60) min ago" }
        if Calendar.current.isDate(d, inSameDayAs: now) { return "at " + clock(d) }
        return d.formatted(.dateTime.month(.abbreviated).day()) + ", " + clock(d)
    }
    static func clock(_ d: Date) -> String { d.formatted(date: .omitted, time: .shortened) }
    static func clockSeconds(_ d: Date) -> String { d.formatted(date: .omitted, time: .standard) }
    static func path(_ p: String) -> String { (p as NSString).abbreviatingWithTildeInPath }
    static func count(_ n: Int, _ one: String, _ many: String? = nil) -> String { "\(n) \(n == 1 ? one : many ?? one + "s")" }
}

/// Everything that is not the one thing you would most likely do.
struct MoreMenu<Items: View>: View {
    @ViewBuilder var items: Items
    var body: some View {
        Menu { items } label: { Image(systemName: "ellipsis") }
            .menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize().frame(width: 28, height: 28)
            .background(Circle().fill(Tone.rule.opacity(0.62)))
            .accessibilityLabel("More actions")
    }
}

/// Pressed state without decoration: the control dips, nothing else moves.
struct ActionButtonStyle: ButtonStyle {
    var prominent = false
    var destructive = false
    /// Taller, for the notch, where a button is often hit in passing.
    var large = false
    @Environment(\.isEnabled) private var enabled
    @Environment(\.accessibilityReduceMotion) private var still
    @State private var hover = false
    func makeBody(configuration c: Configuration) -> some View {
        c.label
            .font(.system(size: large ? 13 : 12, weight: .semibold, design: .rounded))
            .lineLimit(1).fixedSize(horizontal: large, vertical: false)
            .padding(.horizontal, large ? 15 : 12).frame(height: large ? 32 : 27)
            .foregroundStyle(prominent ? Color(nsColor: Tone.nsRaised) : destructive ? Tone.fault : Tone.ink)
            .background(Capsule(style: .continuous).fill(prominent ? AnyShapeStyle(Tone.ink) : AnyShapeStyle(Tone.rule.opacity(hover ? 1 : 0.62))))
            .scaleEffect(c.isPressed && !still ? 0.96 : 1)
            .opacity(enabled ? (c.isPressed ? 0.85 : 1) : 0.45)
            .animation(.easeOut(duration: 0.1), value: c.isPressed)
            .onHover { hover = $0 }
            .contentShape(Capsule())
    }
}

struct IconButtonStyle: ButtonStyle {
    @State private var hover = false
    func makeBody(configuration c: Configuration) -> some View {
        c.label.font(.system(size: 13, weight: .medium)).foregroundStyle(hover ? Tone.ink : Tone.soft)
            .frame(width: 28, height: 28)
            .background(Circle().fill(hover ? Tone.rule.opacity(0.7) : .clear))
            .opacity(c.isPressed ? 0.7 : 1).contentShape(Circle()).onHover { hover = $0 }
    }
}
