import CraCore
import UIKit
import WebKit

/// The pages of tabs left longest, let go when iOS says memory is low (`MobilePageMemory`).
extension BrowserViewController {
    @objc func memoryRanLow() {
        let pages = store.loadedPages.compactMap { page in
            store.tabs.first { $0.id == page.tabID }.map {
                MobilePageMemory.Page(id: $0.id, lastActive: $0.lastActive, holds: memoryHolds(on: page, of: $0))
            }
        }
        for id in MobilePageMemory.released(pages, shown: shownPage?.tabID) {
            guard let page = store.existingPage(id) else { continue }
            page.askToBeLetGo { [weak self, weak page] answer in
                // Its answer took a moment, in which the tab may have been picked, or closed.
                guard let self, let page, case .goes(let session)? = answer, let tab = self.store.tabs.first(where: { $0.id == id }),
                      self.memoryHolds(on: page, of: tab).isEmpty else { return }
                self.store.letGo(of: page, session: session)
            }
        }
    }

    private func memoryHolds(on page: WebPage, of tab: MobileTab) -> MobilePageMemory.Hold {
        var holds = page.memoryHolds
        if page === shownPage || page === warmPage { holds.insert(.shown) }
        if page.opener != nil || store.loadedPages.contains(where: { $0.opener === page }) { holds.insert(.popup) }
        if page.isBrowsing || MobileBrowseForMe.request(fromTabAddress: tab.url) != nil { holds.insert(.written) }
        return holds
    }
}

extension WebPage {
    /// What this page would lose, as far as it knows itself.
    var memoryHolds: MobilePageMemory.Hold {
        var holds: MobilePageMemory.Hold = []
        if webView.superview != nil { holds.insert(.shown) }
        if isIncognito { holds.insert(.incognito) }
        if webView.isLoading { holds.insert(.loading) }
        if webView.cameraCaptureState != .none || webView.microphoneCaptureState != .none { holds.insert(.capturing) }
        if isAudible { holds.insert(.playing) }
        if picturesInPicture > 0 { holds.insert(.picture) }
        if wasTypedIn { holds.insert(.typed) }
        if answersForm { holds.insert(.formAnswer) }
        if isTranslated || zoom != 1 || wantsDesktopSite || unblockedSite != nil { holds.insert(.changed) }
        return holds
    }

    /// Whether the page makes a sound now, in any frame. WebKit's public answer (`requestMediaPlaybackState`) is "playing"
    /// for a page that only holds a sound or a video, paused or never started, so this is read by key, as the zoom is. A
    /// WebKit without it counts every page as playing: they all stay.
    private var isAudible: Bool {
        let key = "_isPlayingAudio"
        guard webView.responds(to: NSSelectorFromString(key)) else { return true }
        return webView.value(forKey: key) as? Bool ?? true
    }

    enum LetGo {
        case stays
        /// With what its sites keep for this tab alone (`sessionStorage`, where some keep a sign-in), to put back in the
        /// tab's next page.
        case goes(session: Data?)
    }

    /// Asks the page for what its tab's next page needs. nil when it doesn't say in time.
    func askToBeLetGo(_ done: @escaping (LetGo?) -> Void) {
        let wait = MobileAnswerInTime<LetGo>(within: MobilePageMemory.answersWithin, done)
        if #available(iOS 26, *) {
            webView.fetchData(of: .sessionStorage) { data, _ in wait.answer(data.map { .goes(session: $0) } ?? .stays) }
        } else {
            // Nothing can put it back before iOS 26: a page that keeps some stays.
            webView.evaluateJavaScript("try { sessionStorage.length } catch (e) { 0 }") { count, _ in
                wait.answer((count as? Int) == 0 ? .goes(session: nil) : .stays)
            }
        }
    }
}
