import CraCore
import Testing

/// Which window hears of a download whose pages are all closed (PagelessDownload).
struct PagelessDownloadTests {
    private func window(lists: Bool = false, incognito: Bool = false, inUse: Bool = false) -> PagelessDownload.Window {
        PagelessDownload.Window(lists: lists, incognito: incognito, inUse: inUse)
    }

    @Test func theWindowThatListsItHearsOfIt() {
        #expect(PagelessDownload.window([window(inUse: true), window(lists: true)], incognito: false) == 1)
        #expect(PagelessDownload.window([window(inUse: true), window(lists: true, incognito: true)], incognito: true) == 1)
    }

    @Test func withoutOneTheNormalWindowInUseDoes() {
        #expect(PagelessDownload.window([window(), window(inUse: true)], incognito: false) == 1)
        #expect(PagelessDownload.window([window(incognito: true, inUse: true), window()], incognito: false) == 1)
        #expect(PagelessDownload.window([], incognito: false) == nil)
    }

    @Test func anIncognitoDownloadNeverReachesANormalWindow() {
        #expect(PagelessDownload.window([window(inUse: true), window(incognito: true)], incognito: true) == nil)
        #expect(PagelessDownload.window([window(lists: true, inUse: true)], incognito: true) == nil)
        #expect(PagelessDownload.window([window(lists: true, incognito: true, inUse: true)], incognito: false) == nil)
    }
}
