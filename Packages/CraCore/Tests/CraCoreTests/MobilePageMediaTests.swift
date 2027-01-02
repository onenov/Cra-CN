import CraCore
import Testing

/// Which videos a page may start by itself on the iPhone.
struct MobilePageMediaTests {
    /// #3307: every video waited for a tap, so X's muted one stayed on its spinner. Safari only has sound wait.
    @Test(.bug("https://github.com/crabrowser/cra/issues/3307"))
    func onlySoundWaitsForATap() {
        #expect(!MobilePageMedia.waitsForTap(makesSound: false))
        #expect(MobilePageMedia.waitsForTap(makesSound: true))
    }
}
