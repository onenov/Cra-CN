import Foundation

/// AppKit treats a dotted host as one word. Keep its word boundaries everywhere else.
/// Both ranges and clicks are UTF-16 offsets from the field editor.
public enum AddressWord {
    public static func range(in text: String, word: NSRange, at insertion: Int) -> NSRange {
        let s = text as NSString
        guard word.length > 1, word.location >= 0, word.length <= s.length - word.location,
              insertion >= word.location, insertion <= NSMaxRange(word) else { return word }
        // A hit on the right half of the last letter resolves to the insertion point after it.
        let index = min(insertion, NSMaxRange(word) - 1)
        let left = s.range(of: ".", options: .backwards, range: NSRange(location: word.location, length: index - word.location))
        let right = s.range(of: ".", range: NSRange(location: index, length: NSMaxRange(word) - index))
        let start = left.location == NSNotFound ? word.location : NSMaxRange(left)
        let end = right.location == NSNotFound ? NSMaxRange(word) : right.location
        return start < end ? NSRange(location: start, length: end - start) : word
    }

    /// Where ⌥←, ⌥→ and their ⇧ forms stop when AppKit's own word move took the caret or the selection's moving end from
    /// `before` to `after` past a period inside a word: at the end of a part going forward, at its start going back, as
    /// AppKit stops at whole words (#3159). Nil when it passed none. `selecting`: ⇧ is held.
    public static func stop(in text: String, before: NSRange, after: NSRange, selecting: Bool = false) -> Int? {
        let s = text as NSString
        guard let (from, to) = moved(from: before, to: after, selecting: selecting), min(from, to) >= 0, max(from, to) <= s.length else { return nil }
        if from < to {
            return (from..<to).first { $0 > from && isPeriod(s, $0) && inWord(s, $0 - 1) }
        }
        return (to..<from).last { $0 > to && isPeriod(s, $0 - 1) && inWord(s, $0) }
    }

    /// The caret, or the end of a selection that moved: where it was and where it is. The other end is held, so it is in both ranges; a selection can shrink past it and
    /// grow on its other side. A plain move leaves a selection from the end it moves towards.
    public static func moved(from before: NSRange, to after: NSRange, selecting: Bool) -> (from: Int, to: Int)? {
        let low = before.location, high = NSMaxRange(before), newLow = after.location, newHigh = NSMaxRange(after)
        if before == after { return nil }
        if before.length == 0 { return (low, newLow < low ? newLow : newHigh) }
        if !selecting { return newLow >= high ? (high, newLow) : newLow <= low ? (low, newLow) : nil }
        if newLow == low { return (high, newHigh) }
        if newHigh == high { return (low, newLow) }
        if newHigh == low { return (high, newLow) }
        if newLow == high { return (low, newHigh) }
        return nil
    }

    private static func isPeriod(_ s: NSString, _ i: Int) -> Bool { s.character(at: i) == 0x2E }

    private static func inWord(_ s: NSString, _ i: Int) -> Bool {
        let c = s.character(at: i)
        return c != 0x2E && !(Unicode.Scalar(c).map(CharacterSet.whitespacesAndNewlines.contains) ?? false)
    }
}
