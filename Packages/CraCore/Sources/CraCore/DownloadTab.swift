import Foundation

/// A new tab whose address only downloads a file (#3135): a link with target="_blank" to a file, or its address opened
/// in a new tab. Chrome closes such a tab by itself (download_ui_controller.cc: IsInitialNavigation, and never the only
/// tab). Cra left it behind, blank, with the file's address. A Peek has its own rule (PeekDownload).
public enum DownloadTab {
    /// Whether the tab goes, at a report of its download. `placed`: the file has its place, so no save panel stands over
    /// the tab. `cancelled`: it ended before it had one. `committedLoad`: the tab ever showed a document.
    /// `navigationStarts`: how many main-frame navigations the tab started; a page's own link to a file is a later one,
    /// uncommitted too. `anotherPage`: another page of the profile is left, for the download's further reports. Those come
    /// through the page used last, so `startedHere` (the tab reported this download first) and `loading` keep a new tab
    /// that waits for its own first page.
    public static func closes(placed: Bool, cancelled: Bool, startedHere: Bool, loading: Bool, pinned: Bool, canGoBack: Bool,
                              committedLoad: Bool, navigationStarts: Int, anotherPage: Bool, adoptedLink: Bool = false) -> Bool {
        // A link without an opener can start in Chromium before Cra adopts its page (#3163). In that case the
        // first start Cra sees may be a download from a document the tab already showed.
        let first = navigationStarts == 1 || (adoptedLink && navigationStarts == 0)
        return (placed || cancelled) && startedHere && !loading && !pinned && anotherPage
            && !canGoBack && !committedLoad && first
    }
}
