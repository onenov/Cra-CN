import Foundation

/// An empty tab (`SidebarItem.isEmptyTab`) is one of two things: a tab still waiting for its first page (Add Split View's
/// pane, a New Tab), or about:blank kept on purpose, as a Favorite or a pinned tab.
public enum EmptyTab {
    /// Whether the next page asked for goes in the tab, and becomes the page it is pinned to. A Favorite or pinned tab
    /// saved at about:blank is a page of its own: ⌘T and an address opened in it, and took its place for good (#3237).
    /// A pinned split's pane still takes its first page.
    /// - Parameter url: the tab's address, or the address it is pinned to.
    public static func waitsForPage(url: String, pinned: Bool, inSplit: Bool) -> Bool {
        url.isEmpty || (url == "about:blank" && (!pinned || inSplit))
    }
}
