import CoreGraphics
import Foundation

/// A line inside a shape with macOS' continuous corners, as wide round them as along the sides (ikoshura, #3293).
///
/// A layer's border on a frame of its own, with the corner radius less the inset, is the same distance from the edge all
/// the way round for a circular arc only: on a continuous corner it comes out thinner. This walks the shape's own outline
/// and moves each point in along its normal, so both sides of the line keep their distance from the edge.
public enum ContinuousRim {
    /// The line from `inset` to `inset + width` inside `outline`, as a path to fill by the even-odd rule. `outline` is a closed
    /// shape drawn clockwise with y down, as SwiftUI's rounded rect is. `bulge` is added to the width where the corner is at
    /// 45 degrees, and fades out towards the sides.
    public static func band(along outline: CGPath, inset: Double, width: Double, bulge: Double = 0) -> CGPath {
        let ring = points(of: outline)
        let band = CGMutablePath()
        guard !ring.isEmpty else { return band }
        for (distance, extra) in [(inset, 0), (inset + width, bulge)] {
            band.addLines(between: ring.map { point, along in
                let length = hypot(along.x, along.y)
                let d = distance + extra * sin(2 * atan2(abs(along.y), abs(along.x)))
                return CGPoint(x: point.x - along.y / length * d, y: point.y + along.x / length * d)
            })
            band.closeSubpath()
        }
        return band
    }

    /// Points along `outline`, each with the direction it runs in there.
    private static func points(of outline: CGPath) -> [(CGPoint, CGPoint)] {
        var ring: [(CGPoint, CGPoint)] = []
        var from = CGPoint.zero
        // A corner's curve can start with a handle of no length, which has no direction.
        func add(_ point: CGPoint, _ along: CGPoint) { if hypot(along.x, along.y) > 1e-3 { ring.append((point, along)) } }
        outline.applyWithBlock { element in
            let p = element.pointee.points
            switch element.pointee.type {
            case .moveToPoint:
                from = p[0]
            case .addLineToPoint:
                let along = CGPoint(x: p[0].x - from.x, y: p[0].y - from.y)
                add(from, along)
                add(p[0], along)
                from = p[0]
            case .addCurveToPoint:
                let (a, b, c, d) = (from, p[0], p[1], p[2])
                for i in 0...32 {
                    let t = Double(i) / 32, u = 1 - t
                    func at(_ a: Double, _ b: Double, _ c: Double, _ d: Double) -> Double { u * u * u * a + 3 * u * u * t * b + 3 * u * t * t * c + t * t * t * d }
                    func slope(_ a: Double, _ b: Double, _ c: Double, _ d: Double) -> Double { 3 * u * u * (b - a) + 6 * u * t * (c - b) + 3 * t * t * (d - c) }
                    add(CGPoint(x: at(a.x, b.x, c.x, d.x), y: at(a.y, b.y, c.y, d.y)), CGPoint(x: slope(a.x, b.x, c.x, d.x), y: slope(a.y, b.y, c.y, d.y)))
                }
                from = d
            default: break
            }
        }
        return ring
    }

    /// Where `band` starts and how wide it is, looking from the edge of `outline` at `from` in the direction `towards`.
    public static func measured(_ band: CGPath, in outline: CGPath, from: CGPoint, towards: CGVector) -> (start: Double, width: Double) {
        let length = hypot(towards.dx, towards.dy), step = 0.01
        func at(_ i: Int) -> CGPoint { CGPoint(x: from.x + towards.dx / length * (Double(i) + 0.5) * step, y: from.y + towards.dy / length * (Double(i) + 0.5) * step) }
        guard length > 0, let edge = (0..<2000).first(where: { outline.contains(at($0)) }) else { return (0, 0) }
        let inside = (edge..<(edge + 1000)).filter { band.contains(at($0), using: .evenOdd) }
        guard let first = inside.first else { return (0, 0) }
        return (Double(first - edge) * step, Double(inside.count) * step)
    }
}
