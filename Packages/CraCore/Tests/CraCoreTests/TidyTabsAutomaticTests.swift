import Foundation
import Testing
@testable import CraCore

/// Max ▸ "Tidy new tabs automatically" (Cra's own, off by default, #3250): when Tidy runs by itself, and what it leaves alone.
struct TidyTabsAutomaticTests {
    private typealias Automatic = TidyTabs.Automatic
    private static let ids = (0..<12).map { _ in UUID() }
    private func id(_ n: Int) -> UUID { Self.ids[n] }
    private func ids(_ range: Range<Int>) -> [UUID] { Array(Self.ids[range]) }

    @Test(.bug("https://github.com/crabrowser/cra/issues/3250"))
    func theSwitchIsOffByDefaultAndSaved() throws {
        #expect(!AppSettings().autoTidyTabs)
        let old = try JSONDecoder().decode(AppSettings.self, from: Data("{}".utf8))
        #expect(!old.autoTidyTabs)
        var on = AppSettings()
        on.autoTidyTabs = true
        #expect(try JSONDecoder().decode(AppSettings.self, from: JSONEncoder().encode(on)).autoTidyTabs)
        #expect(UsageStats.reportedSettings.contains("autoTidyTabs"))
    }

    /// The row hangs on Tidy Tabs: hidden while that is off, and a search for it lights Tidy Tabs then.
    @Test(.bug("https://github.com/crabrowser/cra/issues/3250"))
    func theRowShowsUnderTidyTabsOnly() throws {
        var settings = AppSettings()
        #expect(SettingsGate.autoTidyTabs.isOpen(.init(settings: settings)))
        settings.tidyTabs = false
        #expect(!SettingsGate.autoTidyTabs.isOpen(.init(settings: settings)))
        let row = try #require(SettingsIndex.entries.first { $0.title == "Tidy new tabs automatically" })
        #expect(row.page == .max)
        #expect(SettingsGate.target(for: row, in: .init(settings: settings)).highlight == "Tidy Tabs")
    }

    @Test(.bug("https://github.com/crabrowser/cra/issues/3250"))
    func onlyANewTabStartsARunAndOlderLooseTabsComeAlong() {
        var a = Automatic(loose: ids(0..<6), grouped: [])
        #expect(a.tabs(loose: ids(0..<6), grouped: [], shown: [], here: { _ in true }) == nil)
        #expect(a.tabs(loose: ids(0..<7), grouped: [], shown: [], here: { _ in true }) == [id(6)] + ids(0..<6))
    }

    @Test(.bug("https://github.com/crabrowser/cra/issues/3250"))
    func itNeedsAsManyTabsAsTheButton() {
        var a = Automatic(loose: [], grouped: [])
        #expect(a.tabs(loose: ids(0..<5), grouped: [], shown: [], here: { _ in true }) == nil)
        #expect(a.tabs(loose: ids(0..<2), grouped: Set(ids(2..<6)), shown: [], here: { _ in true }) == ids(0..<2))
    }

    /// The new tab is the one being read: it is sorted when it is left, in one run rather than two.
    @Test(.bug("https://github.com/crabrowser/cra/issues/3250"))
    func aNewTabOnScreenIsSortedOnceItIsLeft() {
        var a = Automatic(loose: ids(0..<6), grouped: [])
        #expect(a.tabs(loose: ids(0..<7), grouped: [], shown: [id(6)], here: { _ in true }) == nil)
        #expect(a.tabs(loose: ids(0..<7), grouped: [], shown: [id(0)], here: { _ in true }) != nil)
    }

    /// A tab that synced from another Mac is sorted there: two Macs sorting it would make each group twice.
    @Test(.bug("https://github.com/crabrowser/cra/issues/3250"))
    func aTabFromAnotherMacStartsNoRun() {
        var a = Automatic(loose: ids(0..<6), grouped: [])
        #expect(a.tabs(loose: ids(0..<7), grouped: [], shown: [], here: { _ in false }) == nil)
        #expect(a.tabs(loose: ids(0..<8), grouped: [], shown: [], here: { $0 == id(7) }) == ids(6..<8) + ids(0..<6))
    }

    @Test(.bug("https://github.com/crabrowser/cra/issues/3250"))
    func aTabTakenOutOfAGroupStaysOut() {
        var a = Automatic(loose: ids(0..<4), grouped: [])
        _ = a.tabs(loose: ids(0..<4), grouped: [id(4), id(5)], shown: [], here: { _ in true })
        #expect(a.tabs(loose: ids(0..<6), grouped: [], shown: [], here: { _ in true }) == nil)
        #expect(a.tabs(loose: ids(0..<7), grouped: [], shown: [], here: { _ in true }) == [id(6)] + ids(0..<4))
    }

    @Test(.bug("https://github.com/crabrowser/cra/issues/3250"))
    func whatWaitsForATabOnScreenIsAskedAboutOnceThatIsLeft() {
        var a = Automatic(loose: ids(0..<6), grouped: [])
        a.finished(ids(0..<7), waiting: [id(0), id(6)], shown: [id(0)])
        #expect(a.tabs(loose: ids(0..<7), grouped: [], shown: [id(0)], here: { _ in true }) == nil)
        // A new tab asks anyway, and what waits comes along as new.
        var b = a
        #expect(b.tabs(loose: ids(0..<8), grouped: [], shown: [id(0)], here: { _ in true }) == [id(0), id(6), id(7)] + ids(1..<6))
        #expect(a.tabs(loose: ids(0..<7), grouped: [], shown: [id(1)], here: { _ in true }) == [id(0), id(6)] + ids(1..<6))
        a.finished(ids(0..<7))
        #expect(a.tabs(loose: ids(0..<7), grouped: [], shown: [id(2)], here: { _ in true }) == nil)
    }

    /// ⌘Z right after a run, before anything looked at the sidebar again.
    @Test(.bug("https://github.com/crabrowser/cra/issues/3250"))
    func aTabARunMovedStaysOutOnceItIsTakenBack() {
        var a = Automatic(loose: ids(0..<6), grouped: [])
        a.finished(ids(0..<7), moved: [id(0), id(6)])
        #expect(a.tabs(loose: ids(0..<7), grouped: [], shown: [], here: { _ in true }) == nil)
        #expect(a.tabs(loose: ids(0..<8), grouped: [], shown: [], here: { _ in true }) == [id(7)] + ids(1..<6))
    }

    @Test(.bug("https://github.com/crabrowser/cra/issues/3250"))
    func aTabOnScreenStaysAndASingleTabGetsNoGroup() {
        let group = UUID(), tabs = ids(0..<8)
        let plan = TidyTabs.Plan(newGroups: [.init(name: "Trip", tabs: [0, 1, 2]), .init(name: "Shop", tabs: [3, 4]),
                                             .init(name: "Alone", tabs: [5])], joins: [group: [6, 7]])
        let (done, waiting) = TidyTabs.automaticPlan(plan, tabs: tabs, loose: Set(tabs), shown: [id(2), id(4), id(7)])
        #expect(done == .init(newGroups: [.init(name: "Trip", tabs: [0, 1])], joins: [group: [6]]))
        #expect(waiting == [id(2), id(3), id(4), id(7)])
    }

    /// Tabs closed, grouped or moved while the model was thinking no longer count.
    @Test(.bug("https://github.com/crabrowser/cra/issues/3250"))
    func aTabThatLeftMeanwhileDoesNotCount() {
        let group = UUID(), tabs = ids(0..<4)
        let plan = TidyTabs.Plan(newGroups: [.init(name: "Trip", tabs: [0, 1])], joins: [group: [2, 9]])
        let (done, waiting) = TidyTabs.automaticPlan(plan, tabs: tabs, loose: [id(0), id(3)], shown: [])
        #expect(done.isEmpty && waiting.isEmpty)
    }

    @Test(.bug("https://github.com/crabrowser/cra/issues/3250"))
    func itWaitsForThePageAndForTheSidebar() {
        #expect(!Automatic.isSettled(age: 4.9, loading: false) && Automatic.isSettled(age: 5, loading: false))
        #expect(!Automatic.isSettled(age: 29, loading: true) && Automatic.isSettled(age: 30, loading: true))
        #expect(Automatic.isSettled(age: -60, loading: false))
        #expect(Automatic.sidebarInUse(editing: true, pointerInside: false, pointerStillFor: 60))
        #expect(Automatic.sidebarInUse(editing: false, pointerInside: true, pointerStillFor: 1))
        #expect(!Automatic.sidebarInUse(editing: false, pointerInside: true, pointerStillFor: 5))
        #expect(!Automatic.sidebarInUse(editing: false, pointerInside: false, pointerStillFor: 0))
    }
}
