import CraCore
import Foundation
import Testing

/// Clear Downloads, in the menu of the Library's Downloads button (#652): the list and the hover list empty, every file
/// stays where it is, and nothing still on its way is lost.
struct ClearDownloadsTests {
    let now = Date(timeIntervalSince1970: 1_800_000_000)
    let folder = "/Users/me/Downloads"

    func entry(_ name: String, minutesAgo m: Double, incognito: Bool = false) -> DownloadList.Entry {
        .init(id: UUID(), path: folder + "/" + name, date: now.addingTimeInterval(-m * 60), incognito: incognito)
    }

    func live(_ id: UInt32, _ change: (inout DownloadList.Live) -> Void = { _ in }) -> DownloadList.Live {
        var l = DownloadList.Live(id: id, name: "\(id).zip", path: folder + "/\(id).zip", started: now, received: 1, total: 9, percent: 11, updated: now)
        change(&l)
        return l
    }

    /// Finished, failed and cancelled ones go. Running and paused ones stay, and so does one waiting for Keep or Discard.
    @Test(.bug("https://github.com/crabrowser/cra/issues/652"))
    func whatStillRunsStays() {
        let rows = [live(1), live(2) { $0.paused = true }, live(3) { $0.failed = true }, live(4) { $0.cancelled = true },
                    live(5) { $0.hold = .insecure }]
        let left = DownloadList.cleared(entries: [entry("a.pdf", minutesAgo: 5), entry("b.pdf", minutesAgo: 1)], live: rows, incognito: false)
        #expect(left.entries.isEmpty)
        #expect(left.live.map(\.id) == [1, 2, 5])
    }

    /// An incognito window clears its own downloads and a normal window its own, as each lists only those (#899).
    @Test(.bug("https://github.com/crabrowser/cra/issues/652"))
    func eachKindOfWindowClearsItsOwn() {
        let entries = [entry("mine.pdf", minutesAgo: 5), entry("secret.pdf", minutesAgo: 1, incognito: true)]
        let rows = [live(1) { $0.failed = true }, live(2) { $0.failed = true; $0.incognito = true }]
        let normal = DownloadList.cleared(entries: entries, live: rows, incognito: false)
        #expect(normal.entries.map(\.name) == ["secret.pdf"] && normal.live.map(\.id) == [2])
        let incognito = DownloadList.cleared(entries: entries, live: rows, incognito: true)
        #expect(incognito.entries.map(\.name) == ["mine.pdf"] && incognito.live.map(\.id) == [1])
    }

    /// The Downloads folder's own rows in the hover list: what was there when the list was cleared stays off it, also
    /// when the folder is read again, and what arrives or changes later shows. Never cleared, all of them show.
    @Test(.bug("https://github.com/crabrowser/cra/issues/652"))
    func theFolderStartsOver() {
        let files = [("before.pdf", 10.0), ("at once.pdf", 5), ("after.pdf", 1)].map {
            DownloadsFolderFeed.File(path: folder + "/" + $0.0, date: now.addingTimeInterval(-$0.1 * 60))
        }
        func names(_ cleared: Date?) -> [String] {
            var newest = DownloadsFolderFeed.Newest(clearedAt: cleared)
            files.forEach { newest.add($0) }
            return newest.files.map { ($0.path as NSString).lastPathComponent }
        }
        #expect(names(now.addingTimeInterval(-5 * 60)) == ["after.pdf"])
        #expect(names(nil) == ["after.pdf", "at once.pdf", "before.pdf"])
    }

    /// When the list was cleared is kept over a relaunch, and a file without it loads as never cleared.
    @Test(.bug("https://github.com/crabrowser/cra/issues/652"))
    func keptInSettings() throws {
        var settings = AppSettings()
        #expect(settings.downloadsClearedAt == nil)
        #expect(!String(decoding: try JSONEncoder().encode(settings), as: UTF8.self).contains("downloadsClearedAt"))
        settings.downloadsClearedAt = now
        #expect(try JSONDecoder().decode(AppSettings.self, from: JSONEncoder().encode(settings)).downloadsClearedAt == now)
    }

    /// Each Mac's Downloads folder is its own: clearing on one leaves the other's list alone, and another Mac's settings
    /// don't bring back what was cleared here. An older Cra's or another Mac's time in the sync folder isn't taken either.
    @Test(.bug("https://github.com/crabrowser/cra/issues/652"))
    func clearingStaysOnThisMac() {
        var here = AppSettings(), there = AppSettings()
        here.downloadsClearedAt = now
        #expect(here.forSync().downloadsClearedAt == nil)
        #expect(there.applyingSynced(here).downloadsClearedAt == nil)
        #expect(here.applyingSynced(there).downloadsClearedAt == now)
        there.downloadsClearedAt = now.addingTimeInterval(60)
        #expect(here.applyingSynced(there).downloadsClearedAt == now)
    }
}
