import Foundation

/// How a space's own picture is drawn (not in Arc). It has its own colours while its space is open and is in the theme's ink
/// while it's closed, in two shades when it's of several colours, so its shapes can still be told apart. A black, white or
/// grey picture is always in the ink, as a symbol is: a black logo would be lost on a dark theme.
public enum SpaceIconTint {
    public enum Colors: Equatable, Sendable {
        /// One black, white or grey, or close to it.
        case neutral
        case one
        case several
    }

    public enum Style: Equatable, Sendable {
        case ownColors
        /// One ink for the whole picture: a template the view tints.
        case ink
        case twoShades
    }

    public static func style(_ colors: Colors, open: Bool) -> Style {
        switch colors {
        case .neutral: .ink
        case .one: open ? .ownColors : .ink
        case .several: open ? .ownColors : .twoShades
        }
    }

    /// The ink's strength at the faint end of the two shades: clearly weaker than full ink, and still seen at a closed
    /// space's 0.45 opacity.
    static let faintest = 0.34
    /// Pixels at least this opaque count; softer ones are the edges' antialiasing.
    static let minimumAlpha: UInt8 = 26
    /// Unpremultiplied channels this far apart (of 255) are still the same colour.
    static let tolerance = 24
    /// A colour whose channels are at most this far apart (of 255) is neutral. Not relative to its lightness, so a navy too
    /// dark to read as blue is neutral too.
    static let neutralSpread = 48

    /// `rgba`: 8-bit RGBA pixels, premultiplied. A picture with nothing opaque counts as `several`: it has no colour to tint.
    public static func colors(rgba: [UInt8]) -> Colors {
        var first: (Int, Int, Int)?
        // The most opaque pixel's: a soft edge's premultiplied channels are too coarse to tell a grey by.
        var solid = (alpha: 0, spread: 0)
        var i = 0
        while i + 3 < rgba.count {
            let a = Int(rgba[i + 3])
            if a >= Int(minimumAlpha) {
                let c = (Int(rgba[i]) * 255 / a, Int(rgba[i + 1]) * 255 / a, Int(rgba[i + 2]) * 255 / a)
                if let f = first {
                    if abs(c.0 - f.0) > tolerance || abs(c.1 - f.1) > tolerance || abs(c.2 - f.2) > tolerance { return .several }
                } else {
                    first = c
                }
                if a > solid.alpha { solid = (a, max(c.0, c.1, c.2) - min(c.0, c.1, c.2)) }
            }
            i += 4
        }
        guard first != nil else { return .several }
        return solid.spread <= neutralSpread ? .neutral : .one
    }

    /// `rgba` (as `colors` takes it) in two shades of `ink`. The part that stands out most from the
    /// background gets the full ink: the picture's darkest on a light theme, its lightest on a dark one. The shades run
    /// over the picture's own range, so close colours are told apart too.
    public static func twoShades(rgba: [UInt8], ink: (r: UInt8, g: UInt8, b: UInt8, a: UInt8), dark: Bool) -> [UInt8] {
        var out = [UInt8](repeating: 0, count: rgba.count)
        let starts = stride(from: 0, to: rgba.count - rgba.count % 4, by: 4)
        let seen = starts.lazy.filter { rgba[$0 + 3] >= minimumAlpha }.map { lightness(rgba, at: $0) }
        guard let low = seen.min(), let high = seen.max() else { return out }
        for i in starts where rgba[i + 3] > 0 {
            let tone = high > low ? min(1, max(0, (lightness(rgba, at: i) - low) / (high - low))) : 1
            let alpha = Double(rgba[i + 3]) / 255 * Double(ink.a) / 255 * (faintest + (1 - faintest) * (dark ? tone : 1 - tone))
            out[i] = UInt8((Double(ink.r) * alpha).rounded())
            out[i + 1] = UInt8((Double(ink.g) * alpha).rounded())
            out[i + 2] = UInt8((Double(ink.b) * alpha).rounded())
            out[i + 3] = UInt8((255 * alpha).rounded())
        }
        return out
    }

    /// 0 for black to 1 for white, of the pixel at `i` without its transparency.
    private static func lightness(_ rgba: [UInt8], at i: Int) -> Double {
        (0.2126 * Double(rgba[i]) + 0.7152 * Double(rgba[i + 1]) + 0.0722 * Double(rgba[i + 2])) / Double(rgba[i + 3])
    }
}
