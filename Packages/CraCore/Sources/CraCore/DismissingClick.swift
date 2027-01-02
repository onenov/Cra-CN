import Foundation

/// A click on the address while the command bar is open takes focus from the bar, which closes
/// it, and then its mouse-up asked for the bar again: it reopened at once with a fresh query.
/// Arc 1.170 closes the bar on that click and opens it only on the next one (GitHub #88). Times
/// are event times, seconds since boot; synthetic clicks share event numbers, so the latest
/// mouse-down's time is what identifies a click.
///
/// The sidebar's New Tab row did the same (GitHub #3240): its press closed the ⌘T bar and its release opened it again,
/// a flicker. In Arc a second click on New Tab closes the bar, as a second ⌘T does.
///
/// A double-click on the toolbar's address opens the bar with its first click and selects the word under it with its
/// second. That second press closed the bar too, and the release left it closed: with a real mouse no word was ever selected.
public struct DismissingClick: Equatable {
    private var closedAt: TimeInterval?
    private var closedNewTabBar = false

    public init() {}

    /// The bar closed while handling a mouse-down at `time`; nil when no click closed it. `newTabBar`: it was one a
    /// second ⌘T closes (CommandBarShortcut.newTabClosesBar).
    public mutating func panelClosed(byMouseDownAt time: TimeInterval?, newTabBar: Bool = false) {
        closedAt = time
        closedNewTabBar = newTabBar
    }

    /// A mouse-up asks to open the bar and the latest mouse-down was at `lastMouseDown`: true when
    /// that is the click that closed it. Each close is consumed by the first ask. A click on New Tab (`onNewTab`) is only
    /// when it closed the ⌘T bar: over ⌘L's it opens the ⌘T bar, as ⌘T does. One on the address is whichever bar it closed.
    /// `inDoubleClick`: the release ends a double-click, whose first click opened the bar its second press closed; on the
    /// address that is no closing click.
    public mutating func isClosingClick(lastMouseDown: TimeInterval, onNewTab: Bool = false, inDoubleClick: Bool = false) -> Bool {
        defer { closedAt = nil }
        guard let closedAt, !onNewTab || closedNewTabBar, onNewTab || !inDoubleClick else { return false }
        return abs(lastMouseDown - closedAt) < 0.05
    }
}
