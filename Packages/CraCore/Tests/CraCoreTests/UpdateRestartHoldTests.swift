import CraCore
import Foundation
import JavaScriptCore
import Testing

/// What an automatic update's restart waits for beyond the running downloads (#2909).
struct UpdateRestartHoldTests {
    private let now = Date(timeIntervalSince1970: 1_800_000_000)

    @Test(.bug("https://github.com/crabrowser/cra/issues/2909"))
    func aDownloadThatJustEndedMayHaveANextOne() {
        #expect(UpdateRestartHold.downloadsSettling(lastEnded: now.addingTimeInterval(-5), now: now))
        #expect(UpdateRestartHold.downloadsSettling(lastEnded: now.addingTimeInterval(-599), now: now))
        #expect(!UpdateRestartHold.downloadsSettling(lastEnded: now.addingTimeInterval(-600), now: now))
        #expect(!UpdateRestartHold.downloadsSettling(lastEnded: nil, now: now))
    }

    @Test func aPageThatStaysIsLeftAloneForAWhile() {
        #expect(UpdateRestartHold.asksPages(heldAt: nil, now: now))
        #expect(!UpdateRestartHold.asksPages(heldAt: now.addingTimeInterval(-60), now: now))
        #expect(UpdateRestartHold.asksPages(heldAt: now.addingTimeInterval(-600), now: now))
    }

    /// Only a wake without graphics is a dark one: a display that has merely gone off, or a Mac that doesn't say, holds
    /// no update (PR #3107).
    @Test func aDarkWakeIsAWakeWithoutGraphics() {
        #expect(UpdateRestartHold.isDarkWake(capabilities: 0b0001))
        #expect(UpdateRestartHold.isDarkWake(capabilities: 0b1001), "with the network, as for Power Nap")
        #expect(!UpdateRestartHold.isDarkWake(capabilities: 0b1111), "fully awake, the display on or off")
        #expect(!UpdateRestartHold.isDarkWake(capabilities: nil))
        #expect(!UpdateRestartHold.isDarkWake(capabilities: 0))
    }

    @Test func fullWakeCanPrecedeLoginKeychainUnlock() {
        func held(_ capabilities: Int?, screen: Bool, keychain: Bool?) -> Bool {
            UpdateRestartHold.profileBlocker(capabilities: capabilities, screenLocked: screen, keychainLocked: keychain) != nil
        }
        #expect(held(0b1001, screen: false, keychain: false))
        #expect(held(0b1111, screen: true, keychain: true))
        #expect(held(nil, screen: true, keychain: true))
        #expect(!held(0b1111, screen: true, keychain: false))
        #expect(!held(0b1111, screen: false, keychain: true))
        #expect(!held(0b1111, screen: true, keychain: nil))
    }

    /// The question itself, against a page's stand-in: `handler` is what its beforeunload does with the event.
    private func answer(touched: Bool, handler: String) -> String? {
        let js = JSContext()!
        js.evaluateScript("""
        var navigator = { userActivation: { hasBeenActive: \(touched) } };
        var document = { createEvent: () => ({ defaultPrevented: false, returnValue: '', initEvent() {}, preventDefault() { this.defaultPrevented = true; } }) };
        var window = { dispatchEvent(e) { (\(handler))(e); } };
        """)
        return js.evaluateScript(UpdateRestartHold.question)?.toString()
    }

    @Test(.bug("https://github.com/crabrowser/cra/issues/2909"))
    func onlyAPageThatWouldAskToStayHoldsTheRestart() {
        #expect(UpdateRestartHold.wantsToStay(answer(touched: true, handler: "e => e.preventDefault()")))
        #expect(UpdateRestartHold.wantsToStay(answer(touched: true, handler: "e => { e.returnValue = 'Transfers will be lost.' }")))
        #expect(!UpdateRestartHold.wantsToStay(answer(touched: true, handler: "e => {}")), "a handler that lets the page go holds nothing")
        #expect(!UpdateRestartHold.wantsToStay(answer(touched: false, handler: "e => e.preventDefault()")), "never touched, as Chrome asks nothing")
        #expect(!UpdateRestartHold.wantsToStay(nil), "a page that doesn't answer")
    }
}
