import Testing
@testable import CraCore

/// Which commands the menu bar dims and the command bar leaves out because they would do nothing (#3207).
@Suite struct CommandNeedTests {
    private func canAct(_ id: String, with met: Set<CommandNeed>) -> Bool {
        CommandNeed.canAct(id, met: met.contains)
    }

    @Test(.bug("https://github.com/crabrowser/cra/issues/3207"),
          arguments: ["closeSplitPane", "separateFromSplit", "flipSplitOrientation", "expandSplitPane"])
    func splitCommandsNeedASplit(id: String) {
        #expect(!canAct(id, with: [.tab, .page, .spaces, .pinnedSection, .notIncognito]))
        #expect(canAct(id, with: [.split]))
    }

    @Test(.bug("https://github.com/crabrowser/cra/issues/3207"), arguments: ["addSplitView", "addRightSplit", "addBottomSplit"])
    func aSplitCanBeAddedToAnyTab(id: String) {
        #expect(canAct(id, with: [.tab]))
        #expect(!canAct(id, with: []))
    }

    @Test(.bug("https://github.com/crabrowser/cra/issues/3207"), arguments: [
        ("unloadTab", CommandNeed.tab), ("readerMode", .tab), ("savePageAs", .page), ("copyURLQuote", .page), ("share", .page),
        ("installApp", .page), ("captureFullPage", .page), ("capturePortrait", .page), ("closeGroup", .group),
        ("clearArchive", .archive), ("closeLittleWindows", .littleWindow), ("joinNextMeeting", .meeting), ("deleteSpace", .spaces),
        ("renameSpace", .spaces), ("editTheme", .spaces), ("changeProfile", .spaces), ("manageSpaces", .spaces),
        ("favoriteTab", .pinnedSection), ("newFolder", .pinnedSection), ("resetTab", .pinnedSection), ("newProfile", .notIncognito),
    ])
    func aCommandActsOnlyWithWhatItNeeds(id: String, need: CommandNeed) {
        #expect(canAct(id, with: [need]))
        #expect(!canAct(id, with: Set(CommandNeed.allCases).subtracting([need])))
    }

    @Test(arguments: ["newTab", "closeTab", "copyURL", "settings", "toggleSidebar", "clearToday", "pinTab", "viewDownloads"])
    func otherCommandsAreAlwaysOffered(id: String) {
        #expect(canAct(id, with: []))
    }

    /// Unload Other Tabs (Discussion #1308) is offered while a tab out of sight has a page to close.
    @Test func unloadOtherTabsNeedsALoadedTabOutOfSight() {
        #expect(canAct("unloadOtherTabs", with: [.loadedTabBehind]))
        #expect(!canAct("unloadOtherTabs", with: Set(CommandNeed.allCases).subtracting([.loadedTabBehind])))
    }
}
