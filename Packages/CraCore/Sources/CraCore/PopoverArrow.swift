import Foundation

/// Where a popover's arrow may point. At the edge of the screen macOS moves the popover's body inside and leaves the
/// arrow on its anchor, however close to the body's corner that is. macOS 27 rounds the corners so much that an arrow
/// there bends the corner into a horn (#3114).
public enum PopoverArrow {
    /// From the body's side to the arrow's tip: macOS 27's corner, 18 pt, and half of the arrow's 26 pt foot.
    public static let clearance: Double = 32

    /// How far along the body's edge the anchor has to move for the arrow to stand clear of both corners: 0 wherever it
    /// already does, and the body's middle for one too short to have room.
    public static func shift(anchor: Double, body: ClosedRange<Double>) -> Double {
        let first = body.lowerBound + clearance, last = body.upperBound - clearance
        guard first <= last else { return (body.lowerBound + body.upperBound) / 2 - anchor }
        return min(max(anchor, first), last) - anchor
    }
}
