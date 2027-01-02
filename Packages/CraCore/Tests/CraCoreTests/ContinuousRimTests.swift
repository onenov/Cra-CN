import CoreGraphics
import CraCore
import Testing

/// The line inside the dark command bar's edge, which thinned round the corners (ikoshura, #3293).
struct ContinuousRimTests {
    /// A 200 by 100 shape with its corners eased into the sides, clockwise with y down, as SwiftUI draws one.
    static let eased: CGPath = {
        let w = 200.0, h = 100.0, r = 18.0, k = 4.0, p = CGMutablePath()
        p.move(to: CGPoint(x: r, y: 0))
        p.addLine(to: CGPoint(x: w - r, y: 0))
        p.addCurve(to: CGPoint(x: w, y: r), control1: CGPoint(x: w - k, y: 0), control2: CGPoint(x: w, y: k))
        p.addLine(to: CGPoint(x: w, y: h - r))
        p.addCurve(to: CGPoint(x: w - r, y: h), control1: CGPoint(x: w, y: h - k), control2: CGPoint(x: w - k, y: h))
        p.addLine(to: CGPoint(x: r, y: h))
        p.addCurve(to: CGPoint(x: 0, y: h - r), control1: CGPoint(x: k, y: h), control2: CGPoint(x: 0, y: h - k))
        p.addLine(to: CGPoint(x: 0, y: r))
        p.addCurve(to: CGPoint(x: r, y: 0), control1: CGPoint(x: 0, y: k), control2: CGPoint(x: k, y: 0))
        p.closeSubpath()
        return p
    }()
    static let sides: [(CGPoint, CGVector)] = [
        (CGPoint(x: 100, y: 0), CGVector(dx: 0, dy: 1)), (CGPoint(x: 200, y: 50), CGVector(dx: -1, dy: 0)),
        (CGPoint(x: 100, y: 100), CGVector(dx: 0, dy: -1)), (CGPoint(x: 0, y: 50), CGVector(dx: 1, dy: 0)),
    ]
    static let corners: [(CGPoint, CGVector)] = [
        (CGPoint(x: 0, y: 0), CGVector(dx: 1, dy: 1)), (CGPoint(x: 200, y: 0), CGVector(dx: -1, dy: 1)),
        (CGPoint(x: 200, y: 100), CGVector(dx: -1, dy: -1)), (CGPoint(x: 0, y: 100), CGVector(dx: 1, dy: -1)),
    ]
    private func expect(_ band: CGPath, at places: [(CGPoint, CGVector)], start: Double, width: Double) {
        for (from, towards) in places {
            let m = ContinuousRim.measured(band, in: Self.eased, from: from, towards: towards)
            #expect(abs(m.start - start) < 0.03 && abs(m.width - width) < 0.03, "\(m) from \(from)")
        }
    }

    @Test(.bug("https://github.com/crabrowser/cra/issues/3240"))
    func theLineIsAsWideRoundTheCornersAsAlongTheSides() {
        let band = ContinuousRim.band(along: Self.eased, inset: 0.5, width: 1)
        expect(band, at: Self.sides, start: 0.5, width: 1)
        expect(band, at: Self.corners, start: 0.5, width: 1)
    }

    @Test(.bug("https://github.com/crabrowser/cra/issues/3240"))
    func theBulgeWidensTheInnerSideOfTheCornersOnly() {
        let band = ContinuousRim.band(along: Self.eased, inset: 0.5, width: 1, bulge: 0.2)
        expect(band, at: Self.sides, start: 0.5, width: 1)
        expect(band, at: Self.corners, start: 0.5, width: 1.2)
    }

    /// The bar is laid out once before it has a size.
    @Test func aShapeWithoutASizeHasNoLine() {
        #expect(ContinuousRim.band(along: CGMutablePath(), inset: 0.5, width: 1).isEmpty)
        let none = ContinuousRim.measured(CGMutablePath(), in: Self.eased, from: .zero, towards: CGVector(dx: 1, dy: 1))
        #expect(none.start == 0 && none.width == 0)
    }

    /// Lines that only touch showed the bar between them where a side turns into a corner (ikoshura, #3293).
    @Test(.bug("https://github.com/crabrowser/cra/issues/3240"))
    func theDarkBarsInnerLineRunsOnUnderTheBlackOne() throws {
        let rim = try #require(CommandBarTones.rim(dark: true, centred: true, glass: false))
        #expect(rim.innerOverlap == 0.1)
        let band = ContinuousRim.band(along: Self.eased, inset: rim.outerWidth - rim.innerOverlap, width: rim.innerWidth + rim.innerOverlap, bulge: rim.innerBulge)
        expect(band, at: Self.sides, start: 0.4, width: 1.1)
        expect(band, at: Self.corners, start: 0.4, width: 1.3)
        #expect(try #require(CommandBarTones.rim(dark: false, centred: true, glass: false)).innerOverlap == 0)
    }

    @Test(.bug("https://github.com/crabrowser/cra/issues/3240"))
    func onlyTheDarkBarsInnerLineBulges() throws {
        #expect(try #require(CommandBarTones.rim(dark: true, centred: true, glass: false)).innerBulge == 0.2)
        #expect(try #require(CommandBarTones.rim(dark: false, centred: true, glass: false)).innerBulge == 0)
    }
}
