import CraCore
import Foundation
import Testing

/// A downloaded update that waits for a restart is swapped for a newer release (Discord, 30 Dec 2026: 1.0.5 updated to
/// 1.0.6 and then again to 1.0.8).
struct StagedUpdateRefreshTests {
    private let r106 = AppcastRelease(version: "1.0.6", build: "202612262240", archiveURL: "https://example.com/6/Cra.zip")
    private let r108 = AppcastRelease(version: "1.0.8", build: "202612292300", archiveURL: "https://example.com/8/Cra.zip",
                                      minimumUpdateBuild: AppcastRelease.firstEngineBuild, minimumSystem: "14.0")
    private let running = "202612261300"

    private func pick(_ waiting: String, _ feed: [AppcastRelease], running: String? = nil, system: String = "26.2.0",
                      tried: Set<String> = []) -> String? {
        StagedUpdateRefresh.replacement(for: waiting, running: running ?? self.running, system: system, in: feed, tried: tried)?.version
    }

    @Test func theWaitingUpdateGivesWayToANewerRelease() {
        #expect(pick(r106.build, [r108, r106]) == "1.0.8")
        #expect(pick(r106.build, [r106, r108]) == "1.0.8", "whatever the feed's order")
    }

    @Test func theNewestReleaseKeepsWaiting() {
        #expect(pick(r108.build, [r108, r106]) == nil)
        #expect(pick(r108.build, [r106]) == nil, "never back to an older one")
        #expect(pick(r106.build, []) == nil, "a feed that couldn't be read swaps nothing")
    }

    /// Sparkle would refuse these, and the waiting update would be thrown away for nothing.
    @Test func aReleaseThisMacCantInstallIsNoReason() {
        #expect(pick(r106.build, [r108, r106], running: "202611131845") == nil, "a Cra on CEF takes no engine release")
        #expect(pick(r106.build, [r108, r106], system: "13.7.1") == nil, "nor does a macOS too old for it")
        #expect(pick(r106.build, [r108, r106], system: "14.0.0") == "1.0.8")
    }

    @Test func aReleaseIsSwappedForOnce() {
        #expect(pick(r106.build, [r108, r106], tried: [r108.build]) == nil)
    }

    @Test func theFeedIsReadAsOftenAsSparkleWouldAndBeforeTheAutomaticRestart() {
        let now = Date()
        #expect(StagedUpdateRefresh.isDue(lastRead: nil, now: now, beforeRestart: false))
        #expect(!StagedUpdateRefresh.isDue(lastRead: now.addingTimeInterval(-7 * 3600), now: now, beforeRestart: false))
        #expect(StagedUpdateRefresh.isDue(lastRead: now.addingTimeInterval(-8 * 3600), now: now, beforeRestart: false))
        #expect(StagedUpdateRefresh.isDue(lastRead: now.addingTimeInterval(-2 * 3600), now: now, beforeRestart: true))
        #expect(!StagedUpdateRefresh.isDue(lastRead: now.addingTimeInterval(-600), now: now, beforeRestart: true))
    }

    @Test func aFailedDownloadIsTriedAgainAFewTimes() {
        #expect((0...5).map { StagedUpdateRefresh.retryDelay(afterFailures: $0) } == [nil, 60, 300, 900, 3600, nil])
    }

    @Test func theSwapThrowsTheStagedCopyAwayThenDownloads() {
        var background = StagedUpdateRefresh.Swap(waiting: "6", newest: "8", restarts: false)
        #expect(background.answer(stagedCopy: true, userInitiated: true) == .cancelStaged)
        #expect(background.step == .cancelling)
        #expect(background.answer(stagedCopy: false, userInitiated: true) == .dismiss, "the background check downloads it, without a window")

        var clicked = StagedUpdateRefresh.Swap(waiting: "6", newest: "8", restarts: true)
        #expect(clicked.answer(stagedCopy: true, userInitiated: true) == .cancelStaged)
        #expect(clicked.answer(stagedCopy: false, userInitiated: true) == .install)
        #expect(clicked.step == .fetching)
    }

    /// An installer that won't go keeps its update, rather than being asked for ever.
    @Test func aStagedCopyThatStaysEndsTheSwap() {
        var swap = StagedUpdateRefresh.Swap(waiting: "6", newest: "8", restarts: false)
        for _ in 0..<StagedUpdateRefresh.cancelAttempts { #expect(swap.answer(stagedCopy: true, userInitiated: false) == .cancelStaged) }
        #expect(swap.answer(stagedCopy: true, userInitiated: false) == .giveUp)
    }

    /// A release's patches are enclosures too; the archive is the item's own (Settings makes the disk image's address from it).
    @Test func aFeedsPatchesAreNotItsArchive() {
        let xml = """
            <rss version="2.0" xmlns:sparkle="http://www.andymatuschak.org/xml-namespaces/sparkle"><channel><item>
              <sparkle:version>202612292300</sparkle:version>
              <sparkle:shortVersionString>1.0.8</sparkle:shortVersionString>
              <sparkle:minimumUpdateVersion>202611161309</sparkle:minimumUpdateVersion>
              <sparkle:minimumSystemVersion>14.0</sparkle:minimumSystemVersion>
              <enclosure url="https://example.com/8/Cra.zip" sparkle:edSignature="x" length="1"/>
              <sparkle:deltas><enclosure url="https://example.com/8/Cra-from-1.delta" sparkle:deltaFrom="1" sparkle:edSignature="y" length="1"/></sparkle:deltas>
            </item></channel></rss>
            """
        let release = AppcastRelease.parse(Data(xml.utf8)).first
        #expect(release == r108)
        #expect(release?.diskImageURL == "https://example.com/8/Cra.dmg")
    }
}
