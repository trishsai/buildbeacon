import SwiftUI
import TugCore

/// Every state has its own silhouette, so colour is never the only signal.
/// Drawn in a 24-point box, the same shapes as the deck keys and the website.
public struct StateShape: Shape {
    public var state: RunState
    public init(state: RunState) { self.state = state }
    public func path(in r: CGRect) -> Path {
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

/// The Sleevetug mark: a "t" whose crossbar has been given a pull.
public struct MarkShape {
    public static func stem(_ r: CGRect, short: Bool = false) -> Path {
        let u = r.width / 28; func pt(_ x: CGFloat, _ y: CGFloat) -> CGPoint { CGPoint(x: r.minX + x * u, y: r.minY + y * u) }
        var p = Path(); p.move(to: pt(11.2, 4.6)); p.addLine(to: pt(11.2, 16.8))
        if short { p.addCurve(to: pt(14.6, 22.6), control1: pt(11.2, 20), control2: pt(12.4, 22)) }
        else { p.addCurve(to: pt(18.4, 23), control1: pt(11.2, 21), control2: pt(13.8, 23.6)) }
        return p
    }
    public static func bar(_ r: CGRect) -> Path {
        let u = r.width / 28; func pt(_ x: CGFloat, _ y: CGFloat) -> CGPoint { CGPoint(x: r.minX + x * u, y: r.minY + y * u) }
        var p = Path(); p.move(to: pt(4, 13.4)); p.addCurve(to: pt(12.4, 12.3), control1: pt(6.6, 11.9), control2: pt(9.2, 12.4)); p.addCurve(to: pt(22, 3), control1: pt(17.4, 12.1), control2: pt(20.7, 9.5))
        return p
    }
    public static func lampRect(_ r: CGRect) -> CGRect { let u = r.width / 28; return CGRect(x: r.minX + 16.6 * u, y: r.minY + 14.4 * u, width: 12.4 * u, height: 12.4 * u) }
}

/// The state colours on black: what the island, the notch and the app's dark appearance share.
public enum StateColor {
    public static func dark(_ s: RunState) -> UInt32 {
        switch s {
        case .running: return 0xA98BF5
        case .needsInput: return 0xFFA64D
        case .failed: return 0xFF7391
        case .yourTurn: return 0xF5A3D0
        case .succeeded: return 0xCFC4FF
        default: return 0xB7A8D8
        }
    }
}
