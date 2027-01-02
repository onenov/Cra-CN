import CoreGraphics
import CraCore
import Testing

/// #685: a double click on the toolbar's empty part does what macOS does for a title bar, as the sidebar's top does.
struct TitleBarDoubleClickTests {
    @Test(.bug("https://github.com/crabrowser/cra/issues/685"))
    func followsTheSystemSetting() {
        #expect(TitleBarDoubleClick(setting: nil) == .zoom)
        #expect(TitleBarDoubleClick(setting: "Maximize") == .zoom)
        #expect(TitleBarDoubleClick(setting: "Fill") == .zoom)
        #expect(TitleBarDoubleClick(setting: "Minimize") == .minimize)
        #expect(TitleBarDoubleClick(setting: "None") == .nothing)
    }

    @Test(.bug("https://github.com/crabrowser/cra/issues/685"))
    func onlyTheSecondClickOfADoubleClick() {
        #expect(TitleBarDoubleClick.runs(clickCount: 2, dragged: false))
        #expect(!TitleBarDoubleClick.runs(clickCount: 1, dragged: false), "a single click focuses the pane")
        #expect(!TitleBarDoubleClick.runs(clickCount: 2, dragged: true), "a drag moves the window")
        #expect(!TitleBarDoubleClick.runs(clickCount: 3, dragged: false))
    }

    /// macOS 27 zooms for the double click itself, before the release reaches the toolbar: Cra zoomed a second time and the
    /// window went straight back.
    @Test(.bug("https://github.com/crabrowser/cra/issues/685"))
    func notASecondTimeWhenMacOSRanIt() {
        let window = CGRect(x: 164, y: -795, width: 1000, height: 700), zoomed = CGRect(x: 0, y: -1039, width: 1728, height: 1008)
        #expect(TitleBarDoubleClick.macOSRanIt(frameAtFirstClick: window, frame: zoomed))
        #expect(TitleBarDoubleClick.macOSRanIt(frameAtFirstClick: zoomed, frame: window), "a zoomed window back to its size")
        #expect(!TitleBarDoubleClick.macOSRanIt(frameAtFirstClick: window, frame: window), "macOS 26 leaves it to Cra")
        #expect(!TitleBarDoubleClick.macOSRanIt(frameAtFirstClick: nil, frame: window), "no click seen")
    }
}

/// A double click on the strip above the card zoomed the window and straight back once a click on the window's top edge
/// had gone to AppKit: the strip took the presses, and the release went on to AppKit's title bar (3 Dec 2026).
struct TitleStripPressTests {
    /// What the window keeps of each event, in order.
    private func kept(_ events: [TitleStripPress.Event]) -> [Bool] {
        var press = TitleStripPress()
        return events.map { press.keeps($0) }
    }

    @Test func thePressTheStripTookKeepsItsDragsAndRelease() {
        #expect(kept([.press(takenByStrip: true), .drag, .release]) == [true, true, true],
                "the double click's release stays away from AppKit's title bar")
        #expect(kept([.press(takenByStrip: true), .release, .release]) == [true, true, false], "one release per press")
    }

    @Test func otherPressesGoOnAsBefore() {
        #expect(kept([.press(takenByStrip: false), .drag, .release]) == [false, false, false],
                "the top edge's press goes to AppKit, which resizes")
        #expect(kept([.release]) == [false])
    }

    /// #2848: a click on the window's top edge brought Cra to the front with its window still grey, and typing had no window.
    @Test(.bug("https://github.com/crabrowser/cra/issues/2848"))
    func thePressPutsTheWindowInUse() {
        #expect(TitleStripPress.putsWindowInUse(windowIsKey: false, command: false), "as a press on any title bar does")
        #expect(!TitleStripPress.putsWindowInUse(windowIsKey: true, command: false), "it is in use already")
        #expect(!TitleStripPress.putsWindowInUse(windowIsKey: false, command: true),
                "\u{2318} drags a window behind another app's and leaves it there, as macOS does")
    }

    @Test func aWindowDragThatSwallowedItsReleaseEndsAtTheNextPress() {
        // performDrag: the window server may keep the release, so the toolbar's own click after it gets its release.
        #expect(kept([.press(takenByStrip: true), .press(takenByStrip: false), .release]) == [true, false, false])
    }
}
