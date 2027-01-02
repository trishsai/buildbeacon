import CoreGraphics
import Foundation

/// The top of a display as macOS reports it: whether the camera cuts into it, what kind of cutout, and where.
/// Every number comes from `safeAreaInsets` and `auxiliaryTopLeftArea`/`RightArea`; no notch size is assumed.
public struct ScreenShape: Equatable, Sendable {
    public enum Cutout: Equatable, Sendable {
        case none
        /// Flush with the top edge.
        case notch
        /// A Dynamic Island: macOS draws a floating pill around the camera, and owns what is shown in it.
        case island
    }

    public var cutout: Cutout
    /// The camera housing. Without one, a stand-in as tall as the menu bar.
    public var width: CGFloat, height: CGFloat, midX: CGFloat
    /// The top edge of the display, in AppKit's coordinates.
    public var top: CGFloat

    public init(cutout: Cutout, width: CGFloat, height: CGFloat, midX: CGFloat, top: CGFloat) {
        (self.cutout, self.width, self.height, self.midX, self.top) = (cutout, width, height, midX, top)
    }

    public static func of(frame: CGRect, safeTop: CGFloat, left: CGRect?, right: CGRect?, menuBar: CGFloat) -> ScreenShape {
        if let l = left, let r = right, safeTop > 0, r.minX > l.maxX {
            let w = r.minX - l.maxX
            // NSScreen does not say which kind of cutout this is. A notch is several times wider than it is deep
            // (about 185 by 32 points); an island's camera housing is not much wider than it is deep (59 by 40).
            return ScreenShape(cutout: w < safeTop * 2.5 ? .island : .notch, width: w, height: safeTop, midX: (l.maxX + r.minX) / 2, top: frame.maxY)
        }
        return ScreenShape(cutout: .none, width: 170, height: max(24, menuBar), midX: frame.midX, top: frame.maxY)
    }

    /// How far below the top edge the app's own shape starts. A notch is part of the edge; an island floats under it.
    public var drop: CGFloat { cutout == .island ? (height * 0.2).rounded() : 0 }
    /// Height of the island itself, for a shape that wraps it without leaving the menu bar.
    public var pill: CGFloat { height - drop - 1 }
    /// Room at the top of an open shape that the camera, or the system's island, occupies.
    public var band: CGFloat { height - drop }

    /// The window that holds a shape of this size: centred on the camera, its top on the top edge.
    public func window(for size: CGSize, flare: CGFloat, halo: CGFloat) -> CGRect {
        let w = size.width + 2 * flare + 2 * halo, h = max(1, drop + size.height + halo)
        return CGRect(x: (midX - w / 2).rounded(), y: top - h, width: w, height: h)
    }

    /// Whether a point, measured from the top left of that window, is over the shape. The gap above an island counts,
    /// so a pointer pushed to the top edge does not fall out.
    public func contains(_ p: CGPoint, size: CGSize, windowWidth: CGFloat) -> Bool {
        abs(p.x - windowWidth / 2) <= size.width / 2 && p.y >= 0 && p.y <= drop + size.height
    }
}
