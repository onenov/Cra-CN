import CraCore
import Foundation
import Testing

/// ⌥⌘V opens the clipboard as a new tab, or pastes while you type (#610).
struct PasteAndGoTests {
    @Test(.bug("https://github.com/crabrowser/cra/issues/3287"))
    func pastingAPathKeepsTheSpaceBeforeAM() {
        let path = "/tmp/Screenshot 2027-01-01 at 10.08.33\u{202F}AM.png"
        #expect(PasteAndGo.outcome(typing: false, clipboard: " \(path)\n") == .open(path))
        #expect(PasteAndGo.line("https://example.org/A\u{A0}B") == "https://example.org/A\u{A0}B")
        #expect(PasteAndGo.line("best\u{A0}pizza") == "best pizza")
        #expect(PasteAndGo.line("/tmp/A\u{202F}\nB") == "/tmp/A B")
        #expect(PasteAndGo.line("/tmp/A\tB") == "/tmp/A B")
    }

    /// Text copied off a page often has nonbreaking spaces. It was searched for, and still is (#3287).
    @Test(.bug("https://github.com/crabrowser/cra/issues/3287"), arguments: ["https://example.com is down", "about: us", "view-source: of a page"])
    func aSentenceWithNonbreakingSpacesIsStillSearchedFor(_ sentence: String) throws {
        for space in ["\u{A0}", "\u{202F}", "\u{3000}"] {
            let line = try #require(PasteAndGo.line(sentence.replacingOccurrences(of: " ", with: space)))
            #expect(line == sentence && !TypedURL.looksLikeURL(line))
        }
    }

    @Test(arguments: ["/tmp/A  B.pdf", "file:///tmp/A  B.pdf", "https://example.org/a  b?q=c  d"])
    func keepsSpacesInAnAddress(_ address: String) {
        let clipboard = "  \(address)\r\n"
        #expect(PasteAndGo.line(clipboard) == address)
        #expect(PasteAndGo.outcome(typing: false, clipboard: clipboard) == .open(address))
    }

    @Test func stillFoldsWhitespaceInSearchesAndMultilineText() {
        #expect(PasteAndGo.line("best  pizza") == "best pizza")
        #expect(PasteAndGo.line("/tmp/A\n  B.pdf") == "/tmp/A B.pdf")
        #expect(PasteAndGo.line("/tmp/A\t  B.pdf") == "/tmp/A B.pdf")
    }

    @Test func preservedSpacesCountTowardsTheLimit() {
        let path = "/A  " + String(repeating: "b", count: 2044)
        #expect(PasteAndGo.line(path) == path)
        #expect(PasteAndGo.line(path + "b") == nil)
    }

    @Test(.bug("https://github.com/crabrowser/cra/issues/610"))
    func opensTheClipboardUnlessTyping() {
        #expect(PasteAndGo.outcome(typing: false, clipboard: "https://example.com/a") == .open("https://example.com/a"))
        #expect(PasteAndGo.outcome(typing: false, clipboard: "  best pizza\n in town ") == .open("best pizza in town"))
        #expect(PasteAndGo.outcome(typing: true, clipboard: "https://example.com/a") == .paste, "a text field just pastes")
        #expect(PasteAndGo.outcome(typing: true, clipboard: nil) == .paste)
        #expect(PasteAndGo.outcome(typing: false, clipboard: nil) == .nothing)
        #expect(PasteAndGo.outcome(typing: false, clipboard: " \n\t") == .nothing)
        #expect(PasteAndGo.outcome(typing: false, clipboard: String(repeating: "a", count: 2049)) == .nothing)
        // Cra takes the press before the page: a page that has the keys never hands an unused ⌥⌘V back
        // (real keys, 20 Nov 2026; the paste-and-go scenario).
        #expect(ShortcutPriority.defaultPriority(for: "pasteAndGo") == .preferCra)
    }

    /// A page's own text field gets ⌥⌘V first, as in Chrome: Google Sheets' Paste format only is ⌥⌘V, and Cra took
    /// the key before the page and pasted the whole cell (#1217). A page that leaves the key hands it back, and Cra
    /// pastes there. Cra's own fields and a page without a field keep Paste and Go first.
    @Test(.bug("https://github.com/crabrowser/cra/issues/1217"))
    func aPagesTextFieldGetsTheKeyFirst() {
        #expect(!PasteAndGo.takesBeforePage(.preferCra, pageFieldHasKeys: true))
        #expect(PasteAndGo.takesBeforePage(.preferCra, pageFieldHasKeys: false))
        // The other choices in Settings ▸ Shortcuts give the page the first press anyway.
        for priority in [ShortcutPriority.useBoth, .preferWebsites] {
            #expect(!PasteAndGo.takesBeforePage(priority, pageFieldHasKeys: true))
            #expect(!PasteAndGo.takesBeforePage(priority, pageFieldHasKeys: false))
        }
    }
}
