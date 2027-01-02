import CraCore
import Foundation
import Testing

struct SidebarRowPressTests {
    @Test func aTabCanJoinASideBySideSplitWithRoom() {
        var split = SidebarItem.split(parent: nil)
        func canJoin(limit: Int = 4, grid: Bool = false) -> Bool {
            SidebarRowPress.canPrependTab(to: split, limit: limit, grid: grid)
        }
        split.children = [UUID(), UUID()]
        #expect(canJoin(grid: true))
        split.children.append(UUID())
        #expect(canJoin())
        #expect(!canJoin(grid: true))
        split.children.append(UUID())
        #expect(!canJoin())
        #expect(canJoin(limit: 8))

        var layout = SplitData()
        layout.orientation = .vertical
        split.data = .split(layout)
        #expect(!canJoin(limit: 8))
        layout.orientation = .horizontal
        layout.stacks = SplitStacks(lines: [split.children])
        split.data = .split(layout)
        #expect(!canJoin(limit: 8))
    }

    @Test func tabsSplitsNewTabAndFavoritesPushIn() {
        #expect(SidebarRowPress.pushesIn(.tab, clickCount: 1))
        #expect(SidebarRowPress.pushesIn(.split, clickCount: 1))
        #expect(SidebarRowPress.pushesIn(.newTab, clickCount: 1))
        #expect(SidebarRowPress.pushesIn(.favorite, clickCount: 1))
        #expect(!SidebarRowPress.pushesIn(.other, clickCount: 1))
    }

    @Test func secondPressOfADoubleClick() {
        #expect(!SidebarRowPress.pushesIn(.tab, clickCount: 2))
        #expect(!SidebarRowPress.pushesIn(.split, clickCount: 2))
        #expect(SidebarRowPress.pushesIn(.newTab, clickCount: 2))
        #expect(SidebarRowPress.pushesIn(.favorite, clickCount: 2))
        #expect(!SidebarRowPress.pushesIn(.other, clickCount: 2))
    }

    @Test func depth() {
        #expect(SidebarRowPress.scale(.tab) == 0.992)
        #expect(SidebarRowPress.scale(.newTab) == 0.992)
        #expect(SidebarRowPress.scale(.favorite) == 0.99)
    }

    @Test func arcsSpring() {
        #expect(abs(SidebarRowPress.stiffness - 986.96) < 0.01)
        #expect(abs(SidebarRowPress.damping - 31.416) < 0.001)
    }

    /// Arc switches a tab on the press (live Arc 1.173.1, 12 Nov 2026); picks and renames wait for the release.
    @Test func tabsSwitchOnThePress() {
        #expect(SidebarRowPress.selectsOnPress(.tab, clickCount: 1, modified: false))
        #expect(!SidebarRowPress.selectsOnPress(.tab, clickCount: 2, modified: false), "a double-click's second press renames on release")
        #expect(!SidebarRowPress.selectsOnPress(.tab, clickCount: 1, modified: true), "⌘ or ⇧ picks on release, as Arc's ⌘-press")
        #expect(!SidebarRowPress.selectsOnPress(.favorite, clickCount: 1, modified: false))
        #expect(!SidebarRowPress.selectsOnPress(.split, clickCount: 1, modified: false))
    }

    /// A press on one of several picked tabs waits for the release, so a drag from it moves every pick, as in Arc.
    @Test func pressOnAPickWaitsForTheRelease() {
        #expect(!SidebarRowPress.selectsOnPress(.tab, clickCount: 1, modified: false, inPicks: true))
        #expect(SidebarRowPress.selectsOnPress(.tab, clickCount: 1, modified: false, inPicks: false))
    }

    /// With a split on screen, a press on a tab outside it waits for the release (Victor, 8 Dec 2026): the split stays
    /// while a drag from the tab aims at a place in it, and a click still opens the tab. A pane's own row switches on the press.
    @Test func pressOutsideTheShownSplitWaitsForTheRelease() {
        #expect(!SidebarRowPress.selectsOnPress(.tab, clickCount: 1, modified: false, outsideShownSplit: true))
        #expect(SidebarRowPress.selectsOnPress(.tab, clickCount: 1, modified: false, outsideShownSplit: false))
        #expect(SidebarRowPress.tabClick(command: false, shift: false, option: false, clickCount: 1, isOpen: false, canSplit: true) == .select,
                "the release opens it")
    }

    /// ⌥-click on another tab opens it in Split View with the open one, as in Arc (reported on X, 27 Nov 2026).
    @Test(.bug("https://github.com/crabrowser/cra/issues/922")) func optionClickOnAnotherTabSplitsIt() {
        func click(command: Bool = false, shift: Bool = false, option: Bool = false, count: Int = 1, open: Bool = false, canSplit: Bool = true) -> SidebarRowPress.TabClick {
            SidebarRowPress.tabClick(command: command, shift: shift, option: option, clickCount: count, isOpen: open, canSplit: canSplit)
        }
        #expect(click(option: true) == .openInSplit)
        #expect(click(option: true, open: true) == .select, "the open tab has nothing to split with")
        #expect(click(option: true, canSplit: false) == .select, "no open tab with a page in this space: a plain click")
        #expect(click(option: true, count: 2) == .rename)
        #expect(click(command: true, option: true) == .pick(range: false))
        #expect(click(shift: true) == .pick(range: true))
        #expect(click() == .select)
        #expect(click(count: 2) == .rename)
    }

    @Test(.bug("https://github.com/crabrowser/cra/issues/3139")) func effectiveClickCountRejectsOrphanedDoubleClicks() {
        #expect(SidebarRowPress.effectiveClickCount(0, priorClickAt: nil, now: 10, doubleClickInterval: 0.5) == 0)
        #expect(SidebarRowPress.effectiveClickCount(1, priorClickAt: nil, now: 10, doubleClickInterval: 0.5) == 1)
        #expect(SidebarRowPress.effectiveClickCount(2, priorClickAt: nil, now: 10, doubleClickInterval: 0.5) == 1,
                "a double-click with no prior accepted click on this row is a single click")
        #expect(SidebarRowPress.effectiveClickCount(3, priorClickAt: nil, now: 10, doubleClickInterval: 0.5) == 1)
        #expect(SidebarRowPress.effectiveClickCount(2, priorClickAt: 10, now: 10.51, doubleClickInterval: 0.5) == 1,
                "expired prior click cannot turn a new click into a double-click")
        #expect(SidebarRowPress.effectiveClickCount(2, priorClickAt: 10, now: 9.9, doubleClickInterval: 0.5) == 1,
                "clock skew before prior click downgrades to single click")
        #expect(SidebarRowPress.effectiveClickCount(2, priorClickAt: 10, now: 10.2, doubleClickInterval: 0.5) == 2)
        #expect(SidebarRowPress.effectiveClickCount(2, priorClickAt: 10, now: 10.5, doubleClickInterval: 0.5) == 2)
        #expect(SidebarRowPress.effectiveClickCount(3, priorClickAt: 10.2, now: 10.4, doubleClickInterval: 0.5) == 2,
                "second click after a downgraded orphaned click counts as a double-click")
        #expect(SidebarRowPress.effectiveClickCount(2, priorClickAt: 10, now: 10, doubleClickInterval: 0) == 2)
        #expect(SidebarRowPress.effectiveClickCount(2, priorClickAt: 10, now: 10, doubleClickInterval: -0.1) == 1)

        // End-to-end decision check: orphaned click 2 selects tabs and toggles folders instead of renaming.
        let orphan = SidebarRowPress.effectiveClickCount(2, priorClickAt: nil, now: 10.2, doubleClickInterval: 0.5)
        #expect(SidebarRowPress.tabClick(command: false, shift: false, option: false,
                                         clickCount: orphan, isOpen: false, canSplit: false) == .select)
        #expect(ToggleRowClick.action(clickCount: orphan, onName: true, firstClickToggled: false,
                                      sincePreviousClick: nil, renameWindow: 0.25) == .toggle)
    }
}
