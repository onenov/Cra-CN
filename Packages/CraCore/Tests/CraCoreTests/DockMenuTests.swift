import Testing
@testable import CraCore

@Suite struct DockMenuTests {
    @Test(.bug("https://github.com/crabrowser/cra/issues/3328"))
    func littleWindowRowsShowOnlyWhileOneIsOpen() {
        #expect(DockMenu.rows(littleWindows: 0) == [.newWindow, .newIncognitoWindow])
        let all: [DockMenu.Row] = [.newWindow, .newIncognitoWindow, .showLittleWindows, .closeLittleWindows]
        #expect(DockMenu.rows(littleWindows: 1) == all)
        #expect(DockMenu.rows(littleWindows: 5) == all)
    }

    @Test(.bug("https://github.com/crabrowser/cra/issues/3328"))
    func showKeepsTheOrderWithMinimizedOnesOnTop() {
        // 9 and 7 are other windows; 4 is minimized, so the window server doesn't list it.
        #expect(DockMenu.raiseOrder(open: [1, 2, 3, 4], frontToBack: [9, 2, 7, 3, 1]) == [1, 3, 2, 4])
        #expect(DockMenu.raiseOrder(open: [1, 2, 3], frontToBack: [9, 2, 7, 3, 1]) == [1, 3, 2])
        #expect(DockMenu.raiseOrder(open: [1, 2], frontToBack: [9]) == [1, 2])
        #expect(DockMenu.raiseOrder(open: [], frontToBack: [9, 7]).isEmpty)
    }
}
