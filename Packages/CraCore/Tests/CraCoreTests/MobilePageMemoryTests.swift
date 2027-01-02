import CraCore
import Foundation
import JavaScriptCore
import Testing

/// The iPhone's pages let go when iOS says memory is low: every tab opened since launch kept its page, and its process.
struct MobilePageMemoryTests {
    private let ids = (0..<6).map { _ in UUID() }

    /// Tab 0 left longest, tab 5 last.
    private func pages(holding holds: [Int: MobilePageMemory.Hold] = [:]) -> [MobilePageMemory.Page] {
        ids.enumerated().map { index, id in
            .init(id: id, lastActive: Date(timeIntervalSinceReferenceDate: Double(index) * 60), holds: holds[index] ?? [])
        }
    }

    @Test(.bug("https://github.com/crabrowser/cra/issues/3120")) func thePagesLeftLongestGoFirstAndTheLastThreeStay() {
        #expect(MobilePageMemory.released(pages(), shown: ids[5]) == [ids[0], ids[1], ids[2]])
        #expect(MobilePageMemory.released(pages().reversed(), shown: ids[5]) == [ids[0], ids[1], ids[2]], "whatever order they come in")
    }

    @Test(.bug("https://github.com/crabrowser/cra/issues/3120")) func thePageOnScreenStaysHoweverLongAgoItWasOpened() {
        #expect(MobilePageMemory.released(pages(), shown: ids[0]) == [ids[1], ids[2], ids[3]])
    }

    /// The empty home: no page on screen takes a place.
    @Test(.bug("https://github.com/crabrowser/cra/issues/3120")) func withNoPageOnScreenTheLastThreeStay() {
        #expect(MobilePageMemory.released(pages(), shown: nil) == [ids[0], ids[1], ids[2]])
        #expect(MobilePageMemory.released(pages(), shown: UUID()) == [ids[0], ids[1], ids[2]], "a tab whose page isn't loaded takes none")
    }

    @Test(.bug("https://github.com/crabrowser/cra/issues/3120")) func aFewPagesAllStay() {
        #expect(MobilePageMemory.released(Array(pages().prefix(3)), shown: ids[2]).isEmpty)
        #expect(MobilePageMemory.released([], shown: nil).isEmpty)
    }

    @Test(.bug("https://github.com/crabrowser/cra/issues/3120"), arguments: [MobilePageMemory.Hold.shown, .incognito, .loading, .capturing, .typed, .popup, .formAnswer, .written, .changed, .playing, .picture])
    func aPageThatWouldLoseSomethingStays(hold: MobilePageMemory.Hold) {
        #expect(MobilePageMemory.released(pages(holding: [1: hold]), shown: ids[5]) == [ids[0], ids[2]])
    }

    /// Runs the page's script with a stand-in window, sends it `events`, and returns what it says.
    private func messages(after events: String) throws -> [String] {
        let context = try #require(JSContext())
        context.evaluateScript("""
        const sent = [], listeners = {};
        const window = { addEventListener: (name, f) => { listeners[name] = f; },
                         webkit: { messageHandlers: { \(MobilePageMemory.messageName): { postMessage: what => { sent.push(what); } } } } };
        const video = (mode) => ({ webkitPresentationMode: mode }), changed = target => listeners.webkitpresentationmodechanged({ target });
        """)
        context.evaluateScript(MobilePageMemory.script)
        context.evaluateScript(events)
        #expect(context.exception == nil)
        return try #require(context.evaluateScript("sent").toArray() as? [String])
    }

    @Test(.bug("https://github.com/crabrowser/cra/issues/3120")) func aPageSaysOnceThatThePersonTyped() throws {
        #expect(try messages(after: "").isEmpty)
        #expect(try messages(after: "listeners.input({ isTrusted: false })").isEmpty, "the page's own script filled the field")
        #expect(try messages(after: "listeners.input({ isTrusted: false }); listeners.input({ isTrusted: true }); listeners.input({ isTrusted: true })") == ["typed"])
    }

    /// Back brings a page out of WebKit's cache without running its scripts again.
    @Test(.bug("https://github.com/crabrowser/cra/issues/3120")) func aPageComeBackToSaysItAgain() throws {
        #expect(try messages(after: "listeners.input({ isTrusted: true }); listeners.pagehide({}); listeners.input({ isTrusted: true })") == ["typed", "typed"])
    }

    /// A file dropped or pasted into a page may be on its way up. One chosen in a file field says `input`.
    @Test(.bug("https://github.com/crabrowser/cra/issues/3120"), arguments: ["drop", "paste"]) func aPageGivenAFileSaysSo(event: String) throws {
        #expect(try messages(after: "listeners.\(event)({ isTrusted: true }); listeners.input({ isTrusted: true })") == ["typed"])
        #expect(try messages(after: "listeners.\(event)({ isTrusted: false })").isEmpty)
    }

    @Test(.bug("https://github.com/crabrowser/cra/issues/3120")) func aPageSaysWhenAVideoGoesIntoPictureInPictureAndComesBack() throws {
        #expect(try messages(after: "changed(video('fullscreen'))").isEmpty)
        let on = "const a = video('picture-in-picture'); changed(a);"
        #expect(try messages(after: on) == ["pictureOn"])
        #expect(try messages(after: on + "a.webkitPresentationMode = 'inline'; changed(a); changed(a)") == ["pictureOn", "pictureOff"])
        #expect(try messages(after: on + "const b = video('picture-in-picture'); changed(b); a.webkitPresentationMode = 'inline'; changed(a)") == ["pictureOn"],
                "another video took its place")
        #expect(try messages(after: on + "listeners.pagehide({})") == ["pictureOn", "pictureOff"], "a frame that leaves takes its video along")
    }

    /// What the app reads is what the script says.
    @Test(.bug("https://github.com/crabrowser/cra/issues/3120")) func theAppKnowsWhatThePageSays() throws {
        let said = try messages(after: "listeners.input({ isTrusted: true }); const a = video('picture-in-picture'); changed(a); listeners.pagehide({})")
        #expect(said.map(MobilePageMemory.Message.init) == [.typed, .pictureOn, .pictureOff])
    }
}
