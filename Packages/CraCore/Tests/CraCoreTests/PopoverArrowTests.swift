import CraCore
import Testing

@Suite("A popover's arrow keeps off its rounded corners")
struct PopoverArrowTests {
    @Test("A space's icon at the left edge of the screen: the arrow moves in to where the corner ends",
          .bug("https://github.com/crabrowser/cra/issues/3114"))
    func leftEdge() {
        // The recording in the report: the body starts 9.5 pt in and the icon's middle is at 22.5.
        #expect(PopoverArrow.shift(anchor: 22.5, body: 9.5...297.5) == 19)
    }

    @Test("At the right edge it moves the other way", .bug("https://github.com/crabrowser/cra/issues/3114"))
    func rightEdge() {
        #expect(PopoverArrow.shift(anchor: 1500, body: 1220...1508) == -24)
    }

    @Test("Clear of the corners it stays on the icon", arguments: [32.0, 100, 144, 256])
    func clear(x: Double) {
        #expect(PopoverArrow.shift(anchor: x, body: 0...288) == 0)
    }

    @Test("A body too short for both corners has it in the middle")
    func short() {
        #expect(PopoverArrow.shift(anchor: 5, body: 0...50) == 20)
    }
}
