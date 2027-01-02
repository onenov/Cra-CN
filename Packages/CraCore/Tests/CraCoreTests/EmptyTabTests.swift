import CraCore
import Testing

struct EmptyTabTests {
    @Test(.bug("https://github.com/crabrowser/cra/issues/3237"))
    func aFavoriteAtAboutBlankIsAPageOfItsOwn() {
        #expect(!EmptyTab.waitsForPage(url: "about:blank", pinned: true, inSplit: false))
    }

    @Test func aNewTabAndASplitsEmptyPaneTakeTheirFirstPage() {
        #expect(EmptyTab.waitsForPage(url: "about:blank", pinned: false, inSplit: false))
        #expect(EmptyTab.waitsForPage(url: "about:blank", pinned: false, inSplit: true))
        #expect(EmptyTab.waitsForPage(url: "about:blank", pinned: true, inSplit: true))
        for pinned in [false, true] {
            for inSplit in [false, true] { #expect(EmptyTab.waitsForPage(url: "", pinned: pinned, inSplit: inSplit)) }
        }
    }

    @Test func aTabWithAPageIsNotWaiting() {
        for pinned in [false, true] {
            for inSplit in [false, true] { #expect(!EmptyTab.waitsForPage(url: "https://example.com", pinned: pinned, inSplit: inSplit)) }
        }
    }
}
