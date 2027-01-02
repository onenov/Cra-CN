import CoreGraphics
import CraCore
import Testing

struct StageManagerPlacementTests {
    static let left = CGRect(x: 0, y: 40, width: 1728, height: 1008)
    /// What AppKit made of it beside the strip (GitHub's macOS 27 virtual Mac, 30 Dec 2026).
    static let placed = CGRect(x: 218, y: 40, width: 1510, height: 1008)

    @Test(.bug("https://github.com/crabrowser/cra/issues/3106"))
    func aWindowThatComesBackKeepsItsFrameInStageManager() {
        #expect(StageManagerPlacement.frameToKeep(asked: Self.left, got: Self.placed, wasOnScreen: false, comesBack: true,
                                                  fullScreen: false, stageManagerOn: true) == Self.left)
        // Moved clear of the strip, its size kept: the place comes back too.
        let small = CGRect(x: 0, y: 40, width: 1000, height: 700)
        #expect(StageManagerPlacement.frameToKeep(asked: small, got: small.offsetBy(dx: 218, dy: 0), wasOnScreen: false, comesBack: true,
                                                  fullScreen: false, stageManagerOn: true) == small)
    }

    @Test(.bug("https://github.com/crabrowser/cra/issues/3106"))
    func otherwiseMacOSPlacesIt() {
        func kept(got: CGRect = Self.placed, wasOnScreen: Bool = false, comesBack: Bool = true, fullScreen: Bool = false, on: Bool = true) -> CGRect? {
            StageManagerPlacement.frameToKeep(asked: Self.left, got: got, wasOnScreen: wasOnScreen, comesBack: comesBack,
                                              fullScreen: fullScreen, stageManagerOn: on)
        }
        #expect(kept(comesBack: false) == nil, "a new window")
        #expect(kept(fullScreen: true) == nil, "full screen's frame is macOS's")
        #expect(kept(wasOnScreen: true) == nil, "it was on screen already")
        #expect(kept(on: false) == nil, "Stage Manager is off")
        #expect(kept(got: Self.left) == nil, "nothing changed")
    }
}
