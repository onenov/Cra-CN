import Foundation

/// What an automatic update's restart waits for beyond the running downloads Cra lists (#2909). Nobody is at the Mac
/// when it comes, so anything a restart would lose has to be found first. Arc's log names both: "Auto update was
/// cancelled because in progress download was detected" and "… one of the web contents reported unsaved work".
///
/// A site that downloads inside its own page (MEGA) is no download to the browser until its file is saved at the end.
/// The page says so the way it would to a person closing it: its beforeunload asks to stay. Quitting asked it as well,
/// but by then the restart was under way, with "Leave site?" on screen for whoever came back.
public enum UpdateRestartHold {
    /// A download that ended this recently may be one of many: a page or an extension starts the next one when it ends,
    /// and the restart came between two.
    public static let downloadsSettle: TimeInterval = 10 * 60

    /// How long a page that wants to stay is left alone before it is asked again. Its handlers run each time.
    public static let askAgain: TimeInterval = 10 * 60

    /// A page that doesn't answer (hung, frozen) is transferring nothing, and must not hold the update for good.
    public static let answerTimeout: TimeInterval = 3

    public static func downloadsSettling(lastEnded: Date?, now: Date) -> Bool {
        lastEnded.map { now.timeIntervalSince($0) < downloadsSettle } ?? false
    }

    /// Whether the pages are asked now. `heldAt`: when one of them last wanted to stay.
    public static func asksPages(heldAt: Date?, now: Date) -> Bool {
        heldAt.map { now.timeIntervalSince($0) >= askAgain } ?? true
    }

    /// The Mac woke by itself for a moment, with nobody there (mail, a backup, Power Nap). macOS cannot display a Keychain
    /// prompt then (-25320, errSecInDarkWake), so a Cra that needs one can lose its cookies.
    /// `capabilities`: the power manager's "System Capabilities", bit 0 the processor and bit 1 the graphics, which only a
    /// full wake has, whether or not the display has gone off since. Unknown is no dark wake: no update may wait for good.
    public static func isDarkWake(capabilities: Int?) -> Bool {
        capabilities.map { $0 & 1 != 0 && $0 & 2 == 0 } ?? false
    }

    /// A Mac set to lock the login Keychain on sleep can wake before the person unlocks it.
    /// A locked screen alone needn't delay updates. Once the screen is unlocked macOS can ask for
    /// a password, so a separately locked Keychain never leaves Cra waiting for its own prompt.
    public static func profileBlocker(capabilities: Int?, screenLocked: @autoclosure () -> Bool,
                                      keychainLocked: @autoclosure () -> Bool?) -> String? {
        if isDarkWake(capabilities: capabilities) { return "the Mac is only half awake (dark wake)" }
        if screenLocked(), keychainLocked() == true { return "the screen and default Keychain are locked" }
        return nil
    }

    /// Run in the page's own world: its beforeunload handlers, without leaving. As in Chrome, only a page the person
    /// did something on may ask to stay, so one that always would, opened and never touched, holds nothing.
    public static let question = """
    (() => {
      if (!navigator.userActivation?.hasBeenActive) return '';
      const e = document.createEvent('BeforeUnloadEvent');
      e.initEvent('beforeunload', false, true);
      window.dispatchEvent(e);
      return e.defaultPrevented || e.returnValue ? 'stay' : '';
    })()
    """

    /// The page's answer to `question`; nil when it gave none.
    public static func wantsToStay(_ answer: String?) -> Bool { answer == "stay" }
}
