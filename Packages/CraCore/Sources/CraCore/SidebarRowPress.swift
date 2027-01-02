import Foundation

/// Arc 1.172.1's sidebar press (SidebarBouncyClickCell, AppTrayItemViewAppKit.isPressed); see
/// "Pressing a sidebar row" in docs/arc-reverse-engineering.md.
public enum SidebarRowPress {
    public enum Row: Sendable {
        case tab, split, newTab, favorite, other
    }

    public static func scale(_ row: Row) -> Double { row == .favorite ? 0.99 : 0.992 }
    public static let dampingRatio = 0.5
    public static let response = 0.2
    public static var stiffness: Double { pow(2 * .pi / response, 2) }
    public static var damping: Double { 4 * .pi * dampingRatio / response }

    /// Arc switches tabs on the press, not the release (Arc 1.173.1, 12 Nov 2026, live: 250 ms into
    /// a held press the window already shows the pressed tab, and a press that becomes a drag has
    /// switched too). A ⌘ or ⇧ press (picking), a double-click's second press (rename) and a press
    /// with ⌃ (the menu) still act on the release, as Arc's ⌘-press does. So does a press on one of
    /// several picked tabs: switching there drops the picks, and a drag from it moves them all.
    ///
    /// Cra's own: a press on a tab that isn't one of the split the window shows waits for the release too (Victor,
    /// 8 Dec 2026: "when i click and hold to drag, it switches to that tab immediately, so i cant drag it into the
    /// right position of the split view"). The split stays on screen while the drag aims at a place in it; a click
    /// still opens the tab.
    public static func selectsOnPress(_ row: Row, clickCount: Int, modified: Bool, inPicks: Bool = false,
                                      outsideShownSplit: Bool = false) -> Bool {
        row == .tab && clickCount == 1 && !modified && !inPicks && !outsideShownSplit
    }

    /// What a click on a tab's row does once released (or pressed, for a plain one).
    public enum TabClick: Equatable, Sendable {
        /// ⌘ picks the tab, ⇧ the range up to it.
        case pick(range: Bool)
        case rename
        /// The tab opens in Split View with the open one, as the tab menu's Open in Split View.
        case openInSplit
        case select
    }

    /// ⌥ on a tab other than the open one splits them: Arc's `alternateClick` way into Split View
    /// (SplitViewEnteredSource, docs/arc-reverse-engineering.md), which Cra had not done ("That was a
    /// core Arc thing", #922). `canSplit` is what the menu row needs: a tab open in
    /// the space the row is in, with a page. Otherwise ⌥ is a plain click. ⌘ and ⇧ pick, as before.
    public static func tabClick(command: Bool, shift: Bool, option: Bool, clickCount: Int, isOpen: Bool, canSplit: Bool) -> TabClick {
        if command || shift { return .pick(range: shift) }
        if clickCount == 2 { return .rename }
        if option, clickCount == 1, !isOpen, canSplit { return .openInSplit }
        return .select
    }

    /// Only a side-by-side split can take a tab on its left without changing the layout
    public static func canPrependTab(to split: SidebarItem, limit: Int, grid: Bool) -> Bool {
        guard let layout = split.split, layout.orientation == .horizontal, layout.stacks?.isStacked != true else { return false }
        let count = split.children.count
        return count >= 2 && count < limit && !SplitGridLayout.applies(panes: count + 1, enabled: grid)
    }

    /// Arc skips the second press of a double-click on tabs and splits only.
    public static func pushesIn(_ row: Row, clickCount: Int) -> Bool {
        switch row {
        case .tab, .split: return clickCount == 1
        case .newTab, .favorite: return true
        case .other: return false
        }
    }

    /// macOS counts `NSEvent.clickCount` across views and windows, so a second click after an ignored
    /// activation click, a dismissed popover or another row closing under the pointer still arrives
    /// with `clickCount >= 2`. Only a click preceded by an accepted click on this row within
    /// `doubleClickInterval` keeps a multi-click count (normalized to `2` so a real pair after a
    /// downgraded orphan click still triggers rename); otherwise it starts a fresh single click.
    public static func effectiveClickCount(_ clickCount: Int, priorClickAt: TimeInterval?,
                                           now: TimeInterval, doubleClickInterval: TimeInterval) -> Int {
        guard clickCount >= 2 else { return clickCount }
        guard let prior = priorClickAt, now >= prior, now - prior <= doubleClickInterval else { return 1 }
        return 2
    }
}
