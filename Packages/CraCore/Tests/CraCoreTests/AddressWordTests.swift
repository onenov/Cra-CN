import CraCore
import Foundation
import Testing

struct AddressWordTests {
    @Test func eachPartOfTheHostCanBeReplaced() {
        let url = "https://beta.apple.com/beta.apple.com"
        let host = NSRange(location: 8, length: 14)
        #expect(AddressWord.range(in: url, word: host, at: 9) == NSRange(location: 8, length: 4))
        #expect(AddressWord.range(in: url, word: host, at: 15) == NSRange(location: 13, length: 5))
        #expect(AddressWord.range(in: url, word: host, at: 22) == NSRange(location: 19, length: 3))
    }

    @Test func usesTheEditorsUTF16Offsets() {
        let text = "🔗 пример.рф"
        let host = NSRange(location: 3, length: 9)
        #expect(AddressWord.range(in: text, word: host, at: 10) == NSRange(location: 10, length: 2))
    }

    @Test func respectsNativeSelectionOutsideDottedWords() {
        let text = "find beta.apple.com"
        let word = NSRange(location: 0, length: 4)
        #expect(AddressWord.range(in: text, word: word, at: 2) == word)
        let dot = NSRange(location: 9, length: 1)
        #expect(AddressWord.range(in: text, word: dot, at: 9) == dot)
        let host = NSRange(location: 5, length: 14)
        #expect(AddressWord.range(in: text, word: host, at: 1) == host)
    }

    private func caret(_ location: Int) -> NSRange { NSRange(location: location, length: 0) }

    /// ⌥→ and ⌥← walked `chat.labnotes.org` as one word: AppKit went 0 → 17 → 0. Each part's end stops ⌥→ and each
    /// part's start stops ⌥←, as in Safari.
    @Test(.bug("https://github.com/crabrowser/cra/issues/3159"))
    func optionArrowsStopAtEachPartOfTheHost() {
        let url = "chat.labnotes.org/some/path"
        #expect(AddressWord.stop(in: url, before: caret(0), after: caret(17)) == 4)
        #expect(AddressWord.stop(in: url, before: caret(4), after: caret(17)) == 13)
        #expect(AddressWord.stop(in: url, before: caret(13), after: caret(17)) == nil)
        #expect(AddressWord.stop(in: url, before: caret(18), after: caret(0)) == 14)
        #expect(AddressWord.stop(in: url, before: caret(14), after: caret(0)) == 5)
        #expect(AddressWord.stop(in: url, before: caret(5), after: caret(0)) == nil)
        // The path has no period: AppKit's own stops.
        #expect(AddressWord.stop(in: url, before: caret(17), after: caret(22)) == nil)
    }

    /// ⇧⌥→ and ⇧⌥←: the end that moves stops, in whichever direction the selection grew.
    @Test(.bug("https://github.com/crabrowser/cra/issues/3159"))
    func theMovingEndOfASelectionStops() {
        let url = "chat.labnotes.org/some/path"
        // Growing right from 0, then left from 17.
        #expect(AddressWord.stop(in: url, before: NSRange(location: 0, length: 4), after: NSRange(location: 0, length: 17), selecting: true) == 13)
        #expect(AddressWord.stop(in: url, before: NSRange(location: 14, length: 3), after: NSRange(location: 0, length: 17), selecting: true) == 5)
        // Shrinking: 5 to 17 held at 5 gives up "org", and past the held end it goes on in the other direction.
        #expect(AddressWord.stop(in: url, before: NSRange(location: 5, length: 12), after: NSRange(location: 0, length: 5), selecting: true) == 14)
        #expect(AddressWord.stop(in: url, before: NSRange(location: 5, length: 12), after: NSRange(location: 17, length: 5), selecting: true) == 13)
        // Held at the far end, the start moves right and stays before it.
        #expect(AddressWord.stop(in: url, before: NSRange(location: 0, length: 27), after: NSRange(location: 17, length: 10), selecting: true) == 4)
        #expect(AddressWord.moved(from: NSRange(location: 0, length: 27), to: NSRange(location: 17, length: 10), selecting: true)?.to == 17)
        // ⌥→ on a selection leaves from its end, ⌥← from its start.
        #expect(AddressWord.stop(in: url, before: NSRange(location: 0, length: 4), after: caret(17)) == 13)
        #expect(AddressWord.stop(in: url, before: NSRange(location: 14, length: 3), after: caret(0)) == 5)
        // With the whole address selected ⌥← goes to its start, as AppKit does. The same two ranges with ⇧ are a selection
        // held at its start, whose end came back.
        let host = NSRange(location: 0, length: 17)
        #expect(AddressWord.stop(in: url, before: host, after: caret(0)) == nil)
        #expect(AddressWord.stop(in: url, before: host, after: caret(17)) == nil)
        #expect(AddressWord.stop(in: url, before: host, after: caret(0), selecting: true) == 14)
        #expect(AddressWord.stop(in: url, before: caret(3), after: caret(3)) == nil)
    }

    /// A period that ends a sentence, or several in a row, is no stop of its own.
    @Test func periodsOutsideAWordAreNoStops() {
        #expect(AddressWord.stop(in: "hello there. world", before: caret(18), after: caret(6)) == nil)
        #expect(AddressWord.stop(in: "hello there. world", before: caret(11), after: caret(18)) == nil)
        #expect(AddressWord.stop(in: "wait... now", before: caret(4), after: caret(11)) == nil)
        #expect(AddressWord.stop(in: "wait... now", before: caret(11), after: caret(0)) == nil)
    }
}
