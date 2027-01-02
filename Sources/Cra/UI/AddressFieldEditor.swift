import AppKit
import CraCore

/// The address fields and the command bar have their own editors. Changing the window's shared
/// editor would also change double-clicks in unrelated fields, such as a folder rename.
class AddressFieldEditor: NSTextView {
    override func mouseDown(with event: NSEvent) {
        super.mouseDown(with: event)
        guard event.clickCount == 2, !event.modifierFlags.contains(.shift), !hasMarkedText() else { return }
        let index = characterIndexForInsertion(at: convert(event.locationInWindow, from: nil))
        let word = selectedRange()
        // A double-click followed by a drag can have extended the selection over several words.
        let start = NSRange(location: word.location, length: 0)
        guard word.length > 1, selectionRange(forProposedRange: start, granularity: .selectByWord) == word else { return }
        let part = AddressWord.range(in: string, word: word, at: index)
        if part != word { setSelectedRange(part) }
    }

    // Home and End scroll a document by default. Remap them to single-line caret moves when no IME composition is
    // active, so all address fields move the caret and End can accept an inline completion.
    override func doCommand(by selector: Selector) {
        if let remapped = AddressFieldNavigation.remappedCommand(
            selector: NSStringFromSelector(selector),
            hasMarkedText: hasMarkedText()
        ) {
            super.doCommand(by: NSSelectorFromString(remapped))
            return
        }
        super.doCommand(by: selector)
    }

    // Intercept standard line/document navigation shortcuts while this editor holds focus and text, so MainMenu cannot
    // steal ⇧⌘↑/⇧⌘↓ (splits) or rebound ⌘←/⌘→ (Go Back/Forward) before AppKit's text bindings run.
    override func performKeyEquivalent(with event: NSEvent) -> Bool {
        if window?.firstResponder === self,
           event.type == .keyDown,
           AddressFieldNavigation.isNavigationKeyEquivalent(
               keyCode: event.keyCode,
               characters: event.charactersIgnoringModifiers,
               modifiers: event.modifierFlags.rawValue,
               hasText: !string.isEmpty
           ) {
            keyDown(with: event)
            return true
        }
        return super.performKeyEquivalent(with: event)
    }

    // ⌥← and ⌥→ stop at each part of a host, as a double-click picks one part (#3159). AppKit moves first, so its own
    // rules hold (the direction of the text, which end of a selection is held); then the caret goes back to the period
    // it passed, if any.

    override func moveWordLeft(_ sender: Any?) { stopAtPeriod { super.moveWordLeft(sender) } }
    override func moveWordRight(_ sender: Any?) { stopAtPeriod { super.moveWordRight(sender) } }
    override func moveWordBackward(_ sender: Any?) { stopAtPeriod { super.moveWordBackward(sender) } }
    override func moveWordForward(_ sender: Any?) { stopAtPeriod { super.moveWordForward(sender) } }
    override func moveWordLeftAndModifySelection(_ sender: Any?) { stopAtPeriod(selecting: true) { super.moveWordLeftAndModifySelection(sender) } }
    override func moveWordRightAndModifySelection(_ sender: Any?) { stopAtPeriod(selecting: true) { super.moveWordRightAndModifySelection(sender) } }
    override func moveWordBackwardAndModifySelection(_ sender: Any?) { stopAtPeriod(selecting: true) { super.moveWordBackwardAndModifySelection(sender) } }
    override func moveWordForwardAndModifySelection(_ sender: Any?) { stopAtPeriod(selecting: true) { super.moveWordForwardAndModifySelection(sender) } }

    override func deleteWordBackward(_ sender: Any?) {
        if !selectPart(forward: false) { return super.deleteWordBackward(sender) }
        deleteBackward(sender)
    }

    override func deleteWordForward(_ sender: Any?) {
        if !selectPart(forward: true) { return super.deleteWordForward(sender) }
        deleteForward(sender)
    }

    private func stopAtPeriod(selecting: Bool = false, _ move: () -> Void) {
        let before = selectedRange()
        move()
        let after = selectedRange()
        guard !hasMarkedText(), let stop = AddressWord.stop(in: string, before: before, after: after, selecting: selecting),
              let end = AddressWord.moved(from: before, to: after, selecting: selecting)?.to else { return }
        guard selecting else { return setSelectedRange(NSRange(location: stop, length: 0)) }
        // Letter by letter, because a selection set outright forgets which end it is held at.
        let passed = (string as NSString).substring(with: NSRange(location: min(stop, end), length: abs(stop - end)))
        for _ in passed { if end > stop { moveBackwardAndModifySelection(nil) } else { moveForwardAndModifySelection(nil) } }
    }

    /// Selects what ⌥⌫ or ⌥⌦ takes when a period stops it. False when there is a selection to delete or no period.
    private func selectPart(forward: Bool) -> Bool {
        let caret = selectedRange()
        guard caret.length == 0, !hasMarkedText(), let text = textStorage else { return false }
        if forward ? caret.location >= text.length : caret.location == 0 { return false }
        let word = NSRange(location: text.nextWord(from: caret.location, forward: forward), length: 0)
        guard let stop = AddressWord.stop(in: string, before: caret, after: word) else { return false }
        setSelectedRange(NSRange(location: min(stop, caret.location), length: abs(stop - caret.location)))
        return true
    }
}
