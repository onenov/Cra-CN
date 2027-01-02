import Foundation

/// Which tabs' pages the iPhone app lets go when iOS says memory is low. A page left stays live in a process of its own,
/// so ten tabs hold ten. The tab, its picture, its history and its place stay, and the page loads again when the tab
/// is next shown, as after a launch (#656). The Mac's rule is `TabSleepPolicy.memoryPressure`.
public enum MobilePageMemory {
    /// The page on screen and the ones used last, this many in all, stay: the page and the two the tab button shows.
    public static let kept = 3

    /// How long WebKit has to hand over what a page's sites keep for the tab, and to take it back. A page it doesn't
    /// answer for stays; a tab's next page loads without.
    public static let answersWithin: TimeInterval = 2

    /// What would be lost with a page: any of these keeps it.
    public struct Hold: OptionSet, Equatable, Sendable {
        public let rawValue: Int
        public init(rawValue: Int) { self.rawValue = rawValue }

        /// In the window: on screen, in a swipe, or under the tab row's finger.
        public static let shown = Hold(rawValue: 1 << 0)
        /// Its cookies and storage are in memory only, and go with it.
        public static let incognito = Hold(rawValue: 1 << 1)
        public static let loading = Hold(rawValue: 1 << 2)
        /// A call, or a recording: the camera or the microphone is on, or muted.
        public static let capturing = Hold(rawValue: 1 << 3)
        /// The person typed or picked something in it, or gave it a file, since it loaded (`script`).
        public static let typed = Hold(rawValue: 1 << 4)
        /// It opened a page still live, or such a page opened it: the two may talk.
        public static let popup = Hold(rawValue: 1 << 5)
        /// It answers a form: loading it again could send the form again.
        public static let formAnswer = Hold(rawValue: 1 << 6)
        /// Browse for Me wrote it, and would have to write it again.
        public static let written = Hold(rawValue: 1 << 7)
        /// Translated, zoomed, on its desktop site or without blockers, which only this page knows.
        public static let changed = Hold(rawValue: 1 << 8)
        /// It makes a sound.
        public static let playing = Hold(rawValue: 1 << 9)
        /// One of its videos is in Picture in Picture, paused or muted too.
        public static let picture = Hold(rawValue: 1 << 10)
    }

    public struct Page: Equatable, Sendable {
        public var id: UUID
        public var lastActive: Date
        public var holds: Hold

        public init(id: UUID, lastActive: Date, holds: Hold = []) {
            self.id = id
            self.lastActive = lastActive
            self.holds = holds
        }
    }

    /// The pages to let go, the one left longest first. `shown` has one of the `kept` places whenever it was last used.
    public static func released(_ pages: [Page], shown: UUID?) -> [UUID] {
        let left = pages.filter { $0.id != shown }.sorted { ($0.lastActive, $0.id.uuidString) > ($1.lastActive, $1.id.uuidString) }
        let places = pages.contains { $0.id == shown } ? kept - 1 : kept
        return left.dropFirst(places).filter { $0.holds.isEmpty }.map(\.id).reversed()
    }

    /// What the page's script says (`script`).
    public enum Message: String, Sendable {
        /// The person typed or picked something, or gave the page a file: an upload may be running.
        case typed
        /// A video went into Picture in Picture, or came back.
        case pictureOn, pictureOff
    }

    public static let messageName = "craTyped"

    /// Says once that the person typed or picked something or gave the page a file (chosen, dropped or pasted), and when
    /// a video goes into Picture in Picture or comes back, in any frame. What a page's own script puts in a field isn't
    /// `isTrusted`. A page back from the back-forward cache runs no script again, so leaving it starts it over.
    public static let script = """
    (() => {
      let said = false, picture = null;
      const say = what => { try { window.webkit.messageHandlers.\(messageName).postMessage(what); } catch (e) {} };
      for (const name of ['input', 'drop', 'paste']) window.addEventListener(name, event => {
        if (said || !event.isTrusted) return;
        said = true;
        say('\(Message.typed.rawValue)');
      }, { capture: true, passive: true });
      window.addEventListener('webkitpresentationmodechanged', event => {
        const video = event.target, on = video.webkitPresentationMode === 'picture-in-picture';
        if (on && !picture) say('\(Message.pictureOn.rawValue)');
        if (!on && picture === video) say('\(Message.pictureOff.rawValue)');
        if (on) picture = video; else if (picture === video) picture = null;
      }, { capture: true, passive: true });
      window.addEventListener('pagehide', () => {
        if (picture) say('\(Message.pictureOff.rawValue)');
        said = false; picture = null;
      });
    })();
    """
}
