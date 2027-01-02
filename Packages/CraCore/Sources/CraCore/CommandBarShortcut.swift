import Foundation

/// A shortcut pressed while the command bar is open (#1428, zaguiini). Arc closes the bar when the focus moves
/// somewhere else, as a click outside it does in Cra (#807): ⌘Y opening History in a new tab, ⌘1 or ⌃Tab switching
/// tabs. A space switch isn't one: the open bar follows it and lists that space's tabs (#721). Cra ran the shortcut and left the bar over the new page. A shortcut that works in the bar
/// (⌘C, ⌘V, ⌘A, ⌘Z) leaves the window's tab alone and keeps the bar; ⌘W has its own rule (FileMenu, #497), and a
/// shortcut that gives another window the keys is the bar panel's (#551).
public enum CommandBarShortcut {
    /// Whether the bar closes after a shortcut ran: it was open before and still is, and the window's open tab
    /// (`tabBefore`, `tabAfter`; nil for none) is another one now.
    public static func closesBar(openBefore: Bool, openAfter: Bool, tabBefore: UUID?, tabAfter: UUID?) -> Bool {
        openBefore && openAfter && tabBefore != tabAfter
    }

    /// The same, knowing whether the shortcut moved the window to another space (⌃2, ⌘⌥→). Then the bar stays open
    /// and follows the space, as Arc's does (#721): its tab list becomes that space's. #1428's rule closed it on 8 Dec,
    /// and command-bar-follows-space failed.
    public static func closesBar(openBefore: Bool, openAfter: Bool, tabBefore: UUID?, tabAfter: UUID?,
                                 spaceChanged: Bool) -> Bool {
        !spaceChanged && closesBar(openBefore: openBefore, openAfter: openAfter, tabBefore: tabBefore, tabAfter: tabAfter)
    }

    /// The same, knowing whether the command opened the bar itself (`openedBar`): Add Split View (⌃⇧=) makes a new
    /// pane, which is another tab, and opens the bar for it, so the bar open after it is the command's own and stays,
    /// as it does with the bar closed before. #1428's rule closed it when the bar was already open, and the page typed
    /// next went to the pane that had the focus instead of a new one (split-swap-panes, #1417, 9 Dec).
    public static func closesBar(openBefore: Bool, openAfter: Bool, tabBefore: UUID?, tabAfter: UUID?,
                                 spaceChanged: Bool, openedBar: Bool) -> Bool {
        !openedBar && closesBar(openBefore: openBefore, openAfter: openAfter, tabBefore: tabBefore, tabAfter: tabAfter,
                                spaceChanged: spaceChanged)
    }

    /// Whether ⌘T closes the open bar instead of opening it: a second ⌘T closes the ⌘T bar, as in Arc 1.178.2
    /// (measured 18 Dec 2026, #2010). Cra opened it again, so only Escape closed it. `openMode` is the open bar's mode,
    /// nil with none open; `overPage` whether it is Arc's bar in the middle of the window. The home page's search with
    /// New tab opens ▸ Home Page (Dia's New Tab, whose ⌘T is the page's) and the panel typing in the sidebar opened stay
    /// as they were, and so does ⌘T over ⌘L's bar, which opens the ⌘T one (not measured in Arc).
    public static func newTabClosesBar(openMode: CommandBarMode?, overPage: Bool) -> Bool {
        openMode == .newTab && overPage
    }

    /// Whether ⌘L closes the open bar instead of opening it: a second ⌘L closes ⌘L's bar, as Arc's does (#3242, from a
    /// reporter with Arc beside Cra). Cra opened it again. `opens` is the mode of the bar ⌘L would open here: the open
    /// tab's address, or a new tab's bar with no page to edit. A bar in the other mode is another one, and ⌘L opens its
    /// own over it. `overPage` as for ⌘T: not the home page's search, the panel at the sidebar's address, or the bar that
    /// is all an empty Little Window has.
    public static func editURLClosesBar(openMode: CommandBarMode?, opens: CommandBarMode, overPage: Bool) -> Bool {
        openMode == opens && overPage
    }

    /// The tab switcher's shortcuts: ⌃Tab, ⌃⇧Tab and their every-space forms.
    public static let switcherActions: Set<String> = ["recentTab", "recentTabBackward", "recentTabAllSpaces",
                                                      "recentTabAllSpacesBackward"]

    /// Whether a shortcut closes the open bar as soon as it is pressed, before it runs (#1759, giladgd: in Arc ⌃Tab
    /// closes the ⌘T bar). The tab switcher's do: while ⌃ is held the switcher is up and the tab changes only when ⌃ is
    /// let go, after `closesBar` has looked, so the bar stayed open under the switcher and then over the tab it chose.
    public static func closesBarAtOnce(action: String, openBefore: Bool) -> Bool {
        openBefore && switcherActions.contains(action)
    }
}
