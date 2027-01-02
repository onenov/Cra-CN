import Foundation

/// What a command needs in front before it can do anything (GitHub #3207). The menu bar dims a command whose need isn't
/// met and the command bar leaves it out, so ⌘T "split" on a tab in no split offers Add Split View and not Close this
/// Split Pane. Arc's bar leaves them out too, seen in a recording of its whole list
/// (docs/arc-reverse-engineering.md, "A command that can't act").
///
/// Only the commands named here need something. The rest are always offered, or have a rule of their own (`TabsMenu`,
/// `SpaceLockCommand`, `TabGroupEdits.offers`).
public enum CommandNeed: CaseIterable, Sendable {
    /// The selected tab shares a split with others. A Little Window or Peek in front has none.
    case split
    /// A selected tab of the browser window. A Little Window or Peek in front takes the command and does nothing.
    case tab
    /// A page: the selected tab's, or that of the Little Window or Peek in front.
    case page
    /// A group around the selected tab that Close Group would close.
    case group
    /// A tab out of sight whose page is loaded and free to close (Unload Other Tabs).
    case loadedTabBehind
    /// Archived tabs.
    case archive
    /// An open Little Window.
    case littleWindow
    /// A meeting that is on or about to start, with a link to join it by.
    case meeting
    /// The window shows the user's spaces, which an incognito or Blank Window doesn't.
    case spaces
    /// Favorites and pinned tabs, which a Blank Window has none of.
    case pinnedSection
    /// Any window but an incognito one.
    case notIncognito

    /// What the command `id` needs, nil when it needs nothing named here.
    public static func of(_ id: String) -> CommandNeed? {
        switch id {
        case "closeSplitPane", "separateFromSplit", "flipSplitOrientation", "expandSplitPane": .split
        case "addSplitView", "addRightSplit", "addBottomSplit", "unloadTab", "readerMode": .tab
        case "copyURLQuote", "savePageAs", "captureFullPage", "capturePortrait", "share", "installApp": .page
        case "closeGroup": .group
        case "unloadOtherTabs": .loadedTabBehind
        case "clearArchive": .archive
        case "closeLittleWindows": .littleWindow
        case "joinNextMeeting": .meeting
        case "editTheme", "renameSpace", "deleteSpace", "nextSpace", "previousSpace", "manageSpaces", "changeProfile": .spaces
        case "favoriteTab", "newFolder", "resetTab": .pinnedSection
        case "newProfile": .notIncognito
        default: nil
        }
    }

    /// Whether the command `id` can do something, `met` answering for what it needs.
    public static func canAct(_ id: String, met: (CommandNeed) -> Bool) -> Bool {
        of(id).map(met) ?? true
    }
}
