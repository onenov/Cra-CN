import CraCore
import Testing

/// A new tab whose address only downloads a file (#3135).
struct DownloadTabTests {
    private func closes(placed: Bool = true, cancelled: Bool = false, startedHere: Bool = true, loading: Bool = false,
                        pinned: Bool = false, canGoBack: Bool = false, committedLoad: Bool = false, navigationStarts: Int = 1, anotherPage: Bool = true) -> Bool {
        DownloadTab.closes(placed: placed, cancelled: cancelled, startedHere: startedHere, loading: loading, pinned: pinned,
                           canGoBack: canGoBack, committedLoad: committedLoad, navigationStarts: navigationStarts, anotherPage: anotherPage)
    }

    /// A link with target="_blank" to a file: the tab never showed a page, and goes once the file has its place, or
    /// once the download was cancelled before it had one (Cancel in the save panel).
    @Test(.bug("https://github.com/crabrowser/cra/issues/3135"))
    func aNewTabThatOnlyDownloadsCloses() {
        #expect(closes())
        #expect(closes(placed: false, cancelled: true))
    }

    @Test(.bug("https://github.com/crabrowser/cra/issues/3163"))
    func aLinkCanStartBeforeItsTabIsAdopted() {
        func adopted(_ starts: Int, committed: Bool = false, loading: Bool = false, startedHere: Bool = true) -> Bool {
            DownloadTab.closes(placed: true, cancelled: false, startedHere: startedHere, loading: loading, pinned: false,
                               canGoBack: false, committedLoad: committed, navigationStarts: starts, anotherPage: true, adoptedLink: true)
        }
        #expect(adopted(0))
        #expect(!closes(navigationStarts: 0))
        #expect(!adopted(0, loading: true))
        #expect(!adopted(0, startedHere: false))
        #expect(!adopted(0, committed: true))
        #expect(!adopted(1, committed: true))
        #expect(!adopted(2))
    }

    /// The save panel stands over the tab until the file has a place.
    @Test func itStaysWhileTheFileHasNoPlace() {
        #expect(!closes(placed: false))
    }

    /// A tab that shows a page, or did before the link in it, is the page's, whatever it downloads.
    @Test func aTabWithAPageStays() {
        #expect(!closes(committedLoad: true))
        #expect(!closes(canGoBack: true))
        // The page's own navigation to the file: nothing committed since, but the page is still there.
        #expect(!closes(navigationStarts: 2))
        // A script's or a menu's download before the tab went anywhere.
        #expect(!closes(navigationStarts: 0))
    }

    /// A download whose tab closed is reported through the page used last. A new tab still loading its first page has shown
    /// nothing either, and stays.
    @Test func anotherTabsDownloadLeavesANewTabAlone() {
        #expect(!closes(startedHere: false))
        #expect(!closes(loading: true))
    }

    /// Pinned tabs and favorites are the user's to close.
    @Test func aPinnedTabStays() {
        #expect(!closes(pinned: true))
    }

    /// Chrome keeps a window's only tab. Here another page of the profile has to be left, to hear how the download goes.
    @Test func theOnlyPageStays() {
        #expect(!closes(anotherPage: false))
    }
}
