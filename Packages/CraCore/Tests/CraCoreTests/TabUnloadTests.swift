import Foundation
import Testing
@testable import CraCore

/// A tab's "Unload Tab" (Cra's own, not in Arc: Zen's Unload Tab, asked on X by @NandiyaLive, Victor 5 Dec 2026).
struct TabUnloadTests {
    /// The row is there on every tab, dimmed while the tab has no live page to close.
    @Test func unloadTabIsOnlyEnabledWithALivePage() {
        #expect(TabUnload.isEnabled(awake: true))
        #expect(!TabUnload.isEnabled(awake: false), "a tab never loaded, or already put to sleep, has nothing to unload")
    }

    /// The open tab unloading hands over to the newest tab shown before it that still has a page, never to one of its own
    /// panes, and to nothing when no such tab is left.
    @Test func theOpenTabHandsOverToTheLastTabShownThatIsStillLoaded() {
        let a = UUID(), b = UUID(), c = UUID(), d = UUID()
        let loaded: Set<UUID> = [b, c, d]
        #expect(TabUnload.successor(unloading: [d], shownBefore: [a, b, c], counts: loaded.contains) == b,
                "a was shown last but has no page; b is the newest that does")
        #expect(TabUnload.successor(unloading: [c, d], shownBefore: [d, c, b], counts: loaded.contains) == b,
                "a split's own panes don't count")
        #expect(TabUnload.successor(unloading: [d], shownBefore: [a], counts: loaded.contains) == nil, "nothing loaded: no tab")
        #expect(TabUnload.successor(unloading: [d], shownBefore: [], counts: loaded.contains) == nil)
    }

    // MARK: Unload Other Tabs (Discussion #1308)

    private static let now = Date(timeIntervalSince1970: 1_800_000_000)

    private func page(_ hidden: TimeInterval?, soundAgo: TimeInterval? = nil, keptActive: Bool = false) -> TabSleepPolicy.Page {
        .init(id: UUID(), hiddenAt: hidden.map { Self.now.addingTimeInterval(-$0) },
              audibleAt: soundAgo.map { Self.now.addingTimeInterval(-$0) }, keptActive: keptActive)
    }

    /// Every page out of sight, however short a time and however many: neither the 10 tabs used last nor a limit keeps one.
    @Test func unloadOtherTabsTakesEveryHiddenPage() {
        let hidden = (1...40).map { page(Double($0)) }
        let shown = page(nil), split = page(5), elsewhere = page(3)
        let ids = TabSleepPolicy.unloadOthers.candidates(hidden + [shown, split, elsewhere], visible: [shown.id, split.id, elsewhere.id], now: Self.now)
        #expect(Set(ids) == Set(hidden.map(\.id)))
        #expect(TabSleepPolicy.unloadOthers.limit == nil)
    }

    /// A site Settings says to always keep active stays, as it does for the clock.
    @Test func unloadOtherTabsLeavesSitesKeptActive() {
        let kept = page(3600, keptActive: true), other = page(3600)
        #expect(TabSleepPolicy.unloadOthers.candidates([kept, other], visible: [], now: Self.now) == [other.id])
    }

    @Test func unloadOtherTabsLeavesPagesInUse() {
        func hold(_ change: (inout TabSleepPolicy.PageState) -> Void) -> TabSleepPolicy.Hold? {
            var p = TabSleepPolicy.PageState(hiddenAt: Self.now.addingTimeInterval(-1))
            change(&p)
            return TabSleepPolicy.hold(p, before: Self.now)
        }
        #expect(hold { _ in } == nil)
        #expect(hold { $0.audible = true } == .audible)
        #expect(hold { $0.capturing = true } == .capturing)
        #expect(hold { $0.pictureInPicture = true } == .pictureInPicture)
        #expect(hold { $0.devTools = true } == .devTools)
        #expect(hold { $0.visible = true } == .shown)
        // Gone quiet a moment ago is quiet: the person asked now.
        #expect(hold { $0.audibleAt = Self.now.addingTimeInterval(-2) } == nil)
    }

    /// A call with the camera and microphone off stays. Leave to show notifications keeps a page from the clock (#1310),
    /// not from someone who asks for every other tab.
    @Test func unloadOtherTabsLeavesCallsButNotNotifyingSites() {
        let asked = TabSleepPolicy.unloadOthers
        #expect(asked.refusal(freezingReasons: ["has an active WebRTC connection"]) == "call")
        #expect(asked.refusal(freezingReasons: ["has notification permission", "capturing audio"]) == "capturing")
        #expect(asked.refusal(freezingReasons: ["has notification permission"]).isEmpty)
        #expect(TabSleepPolicy.timer(.fourHours).refusal(freezingReasons: ["has notification permission"]) == "notifications")
    }

    @Test func unloadOtherTabsSaysWhatItDid() {
        var log = TabSleepPolicy.PassLog(reason: .unloadOthers)
        log.refused("typed")
        #expect(log.lines == ["unload other tabs closes nothing: 1 page refused (typed 1)"])
        log.closed(host: "a.example", hiddenFor: 60, discarded: true, processEnded: true)
        #expect(log.lines == ["tab sleep discards a.example (hidden 1 min, its renderer ended, Unload Other Tabs)"])
    }
}
