import AppKit
import SwiftUI
import BeaconCore

/// Role-named colours. Graphite and mist carry the interface; blue, amber and red each have one job.
enum Tone {
    private static func dyn(_ light: UInt32, _ dark: UInt32) -> NSColor {
        NSColor(name: nil) { a in
            let v = a.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua ? dark : light
            return NSColor(srgbRed: CGFloat(v >> 16 & 255) / 255, green: CGFloat(v >> 8 & 255) / 255, blue: CGFloat(v & 255) / 255, alpha: 1)
        }
    }
    static let nsGround = dyn(0xE9EEF1, 0x171C21)
    static let nsRaised = dyn(0xF8FAFB, 0x20272D)
    static let nsWell = dyn(0xDFE6EA, 0x11161A)
    static let nsInk = dyn(0x171C21, 0xEAF0F3)
    static let nsSoft = dyn(0x4A5761, 0xA9B6BF)
    static let nsRule = dyn(0xC9D3D9, 0x323C44)
    static let nsTrace = dyn(0x93A2AC, 0x64737E)
    static let nsSignal = dyn(0x1F6DEB, 0x5B9DFF)
    static let nsRequest = dyn(0x8F5B00, 0xF2B33D)
    static let nsFault = dyn(0xB8392F, 0xF28076)

    static let ground = Color(nsColor: nsGround), raised = Color(nsColor: nsRaised), well = Color(nsColor: nsWell)
    static let ink = Color(nsColor: nsInk), soft = Color(nsColor: nsSoft), rule = Color(nsColor: nsRule), trace = Color(nsColor: nsTrace)
    static let signal = Color(nsColor: nsSignal), request = Color(nsColor: nsRequest), fault = Color(nsColor: nsFault)

    static func ns(_ s: RunState) -> NSColor {
        switch s {
        case .running: return nsSignal
        case .needsInput: return nsRequest
        case .failed: return nsFault
        case .yourTurn: return nsInk
        default: return nsSoft
        }
    }
    static func of(_ s: RunState) -> Color { Color(nsColor: ns(s)) }
}

enum Metric { static let pad: CGFloat = 16, gutter: CGFloat = 26, panelWidth: CGFloat = 440 }

extension Font {
    static let headline1 = Font.system(size: 20, weight: .semibold)
    static let bodyText = Font.system(size: 12.5)
    static let small = Font.system(size: 11.5)
    static let command = Font.system(size: 12.5, weight: .medium, design: .monospaced)
    static let output = Font.system(size: 11.5, design: .monospaced)
}

enum Fmt {
    static func span(_ t: TimeInterval) -> String {
        let s = Int(t)
        if s < 60 { return "\(s)s" }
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
}

/// Pressed state without decoration: the control dips, nothing else moves.
struct ActionButtonStyle: ButtonStyle {
    var prominent = false
    var destructive = false
    @Environment(\.isEnabled) private var enabled
    @Environment(\.accessibilityReduceMotion) private var still
    @State private var hover = false
    func makeBody(configuration c: Configuration) -> some View {
        c.label
            .font(.system(size: 12, weight: .medium))
            .lineLimit(1)
            .padding(.horizontal, 11).frame(height: 26)
            .foregroundStyle(prominent ? Color(nsColor: Tone.nsGround) : destructive ? Tone.fault : Tone.ink)
            .background(RoundedRectangle(cornerRadius: 7, style: .continuous)
                .fill(prominent ? Tone.ink : hover ? Tone.rule : Tone.rule.opacity(0.55)))
            .scaleEffect(c.isPressed && !still ? 0.97 : 1)
            .opacity(enabled ? (c.isPressed ? 0.85 : 1) : 0.45)
            .animation(.easeOut(duration: 0.1), value: c.isPressed)
            .onHover { hover = $0 }
            .contentShape(Rectangle())
    }
}

struct IconButtonStyle: ButtonStyle {
    @State private var hover = false
    func makeBody(configuration c: Configuration) -> some View {
        c.label.font(.system(size: 13, weight: .medium)).foregroundStyle(hover ? Tone.ink : Tone.soft)
            .frame(width: 28, height: 28)
            .background(RoundedRectangle(cornerRadius: 7, style: .continuous).fill(hover ? Tone.rule.opacity(0.7) : .clear))
            .opacity(c.isPressed ? 0.7 : 1).contentShape(Rectangle()).onHover { hover = $0 }
    }
}
