import CraCore
import Testing

/// Every action in the command bar has its own symbol, Arc's where Arc has the command (#3208). That each action Cra
/// lists is in the table, and that macOS has each symbol, is checked in Tests/KeyBindingsTests.swift.
struct ActionSymbolsTests {
    @Test(.bug("https://github.com/crabrowser/cra/issues/3208"))
    func arcsCommandsHaveArcsSymbols() {
        // Arc 1.178.2, `arcTypeTravelIcon` in MainMenu.nib.
        let arc = [
            "addSplitView": "square.split.2x1", "closeTab": "archivebox", "goBack": "arrow.backward", "capturePage": "camera",
            "captureFullPage": "newspaper", "capturePortrait": "camera.macro", "clearToday": "bubbles.and.sparkles",
            "copyURL": "doc.on.doc", "copyURLQuote": "quote.bubble", "setDefaultBrowser": "heart", "devTools": "hammer.fill",
            "inspectElement": "scope", "jsConsole": "terminal", "importData": "arrow.turn.right.down", "newEasel": "scribble.variable",
            "newSpace": "plus.rectangle.portrait", "newDocument": "doc", "newWindow": "plus.rectangle", "nextSpace": "arrow.right.to.line",
            "taskManager": "exclamationmark.triangle", "pinTab": "pin", "closeSplitPane": "xmark.square", "separateFromSplit": "scissors",
            "renameSpace": "character.cursor.ibeam", "reopenClosedTab": "arrow.uturn.backward", "revealTab": "arrow.left.circle",
            "savePageAs": "square.and.arrow.down", "toggleSidebar": "sidebar.left", "viewSource": "curlybraces", "newBoost": "paintbrush",
        ]
        for (id, symbol) in arc { #expect(ActionSymbols.name(for: id) == symbol, "\(id)") }
    }

    @Test(.bug("https://github.com/crabrowser/cra/issues/3208"))
    func aPluginsNewFolderCommandLooksLikeNewFolder() {
        #expect(ActionSymbols.name(for: "newGitHubLiveFolder") == ActionSymbols.name(for: "newFolder"))
        #expect(ActionSymbols.name(for: "liveFolderPlugin:cra.jira") == "plus.circle")
        #expect(ActionSymbols.name(for: "something else") == ActionSymbols.fallback)
    }
}
