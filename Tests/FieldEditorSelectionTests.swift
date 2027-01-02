import AppKit

/// The command bar selects the address it opens with (`CommandTextField`). A long one must show
/// its start, as in Arc, not the end the field was scrolled to before (X report, 23 Nov 2026).
/// A real NSTextField and field editor in a window that is never shown.
@main
enum FieldEditorSelectionTests {
    private static var checks = 0
    private static let sheet = "https://docs.google.com/spreadsheets/d/1AbCdEfGhIjKlMnOpQrStUvWxYzhGOKyPN-tQ5yZ_09zEaPjy5HVRZsh_vKc/edit?gid=0#gid=0"

    @MainActor
    static func main() {
        _ = NSApplication.shared
        NSApp.setActivationPolicy(.prohibited)
        longAddressShowsItsStart()
        startShownWhenFieldWasScrolledToTheEnd()
        shortAddressUnchanged()
        optionKeysStopAtPeriods()
        print("Field editor selection: \(checks) checks passed")
    }

    /// The bar opening on a long address: all of it selected, its first character in view.
    // promise: #756
    @MainActor
    private static func longAddressShowsItsStart() {
        let (window, field) = make()
        field.stringValue = sheet
        window.makeFirstResponder(field)
        let editor = editor(of: field)
        editor.selectAllShowingStart()
        check(editor.selectedRange == NSRange(location: 0, length: (sheet as NSString).length), "whole address selected")
        check(firstCharacterVisible(editor), "first character in view")
    }

    /// The field still has focus and sits at the end of the last address (End, typing, or the
    /// caret the bar puts after a previewed row). The next address comes up selected and showed
    /// only its tail.
    // promise: #756
    @MainActor
    private static func startShownWhenFieldWasScrolledToTheEnd() {
        let (window, field) = make()
        window.makeFirstResponder(field)
        field.stringValue = sheet
        editor(of: field).moveToEndOfLine(nil)
        check(!firstCharacterVisible(editor(of: field)), "setup: field scrolled to the end")
        let next = sheet.replacingOccurrences(of: "gid=0#gid=0", with: "gid=1#gid=1")
        field.stringValue = next
        let editor = editor(of: field)
        editor.selectAllShowingStart()
        check(editor.selectedRange == NSRange(location: 0, length: (next as NSString).length), "whole address selected")
        check(firstCharacterVisible(editor), "first character in view after the field was at the end")
        check(clipX(editor) <= 2, "scrolled back to the start (x \(clipX(editor)))")
    }

    /// An address that fits is selected and stays put.
    @MainActor
    private static func shortAddressUnchanged() {
        let (window, field) = make()
        field.stringValue = "https://arc.net"
        window.makeFirstResponder(field)
        let editor = editor(of: field)
        let before = clipX(editor)
        editor.selectAllShowingStart()
        check(editor.selectedRange == NSRange(location: 0, length: 15), "short address selected")
        check(clipX(editor) == before, "short address not moved")
        check(firstCharacterVisible(editor), "short address in view")
    }

    /// ⌥← and ⌥→ in an address stop at each part of the host, with ⇧ too, and ⌥⌫ and ⌥⌦ delete one part. The keys reach
    /// the editor as these commands. AppKit took the whole host as one word.
    // promise: #3159
    @MainActor
    private static func optionKeysStopAtPeriods() {
        let editor = AddressFieldEditor(frame: NSRect(x: 0, y: 0, width: 400, height: 30))
        editor.isFieldEditor = true
        editor.allowsUndo = true
        let address = "chat.labnotes.org/some/path"
        func at(_ location: Int, _ length: Int = 0) { editor.string = address; editor.setSelectedRange(NSRange(location: location, length: length)) }
        func stops(_ command: Selector, _ count: Int) -> [Int] {
            (0..<count).map { _ in editor.doCommand(by: command); return editor.selectedRange().location }
        }
        at(0)
        check(stops(#selector(NSResponder.moveWordRight(_:)), 5) == [4, 13, 17, 22, 27], "⌥→ stops at each part")
        check(stops(#selector(NSResponder.moveWordLeft(_:)), 5) == [23, 18, 14, 5, 0], "⌥← stops at each part")
        // All of it selected, as a click on the address leaves it.
        at(0, 27)
        check(stops(#selector(NSResponder.moveWordLeft(_:)), 1) == [0], "⌥← on the whole address goes to its start")
        at(0, 27)
        check(stops(#selector(NSResponder.moveWordRight(_:)), 1) == [27], "⌥→ on the whole address goes to its end")
        // ⇧⌥←, then ⇧⌥→ gives it back: the end it started from is held.
        at(17)
        editor.doCommand(by: #selector(NSResponder.moveWordLeftAndModifySelection(_:)))
        check(editor.selectedRange() == NSRange(location: 14, length: 3), "⇧⌥← selects one part")
        editor.doCommand(by: #selector(NSResponder.moveWordLeftAndModifySelection(_:)))
        check(editor.selectedRange() == NSRange(location: 5, length: 12), "⇧⌥← selects the next part too")
        editor.doCommand(by: #selector(NSResponder.moveWordRightAndModifySelection(_:)))
        check(editor.selectedRange() == NSRange(location: 13, length: 4), "⇧⌥→ gives a part back (\(editor.selectedRange()))")
        at(0)
        editor.doCommand(by: #selector(NSResponder.moveWordRightAndModifySelection(_:)))
        check(editor.selectedRange() == NSRange(location: 0, length: 4), "⇧⌥→ selects one part")
        // From the end of the field to its start, then ⇧⌥→: the far end is held, so the start gives up one part.
        at(27)
        editor.doCommand(by: #selector(NSResponder.moveToBeginningOfLineAndModifySelection(_:)))
        editor.doCommand(by: #selector(NSResponder.moveWordRightAndModifySelection(_:)))
        check(editor.selectedRange() == NSRange(location: 4, length: 23), "⇧⌥→ shortens a long selection by one part (\(editor.selectedRange()))")
        at(17)
        editor.doCommand(by: #selector(NSResponder.deleteWordBackward(_:)))
        check(editor.string == "chat.labnotes./some/path" && editor.selectedRange() == NSRange(location: 14, length: 0), "⌥⌫ deletes one part")
        at(0)
        editor.doCommand(by: #selector(NSResponder.deleteWordForward(_:)))
        check(editor.string == ".labnotes.org/some/path", "⌥⌦ deletes one part")
        // A selection goes as it is, and a path has AppKit's own stops.
        at(0, 17)
        editor.doCommand(by: #selector(NSResponder.deleteWordBackward(_:)))
        check(editor.string == "/some/path", "⌥⌫ on a selection deletes it")
        at(27)
        editor.doCommand(by: #selector(NSResponder.deleteWordBackward(_:)))
        check(editor.string == "chat.labnotes.org/some/", "⌥⌫ in the path")
    }

    // MARK: - Helpers

    /// The command bar's field as `CommandTextField.makeField` sets it up, 400 pt wide.
    @MainActor
    private static func make() -> (NSWindow, NSTextField) {
        let window = NSWindow(contentRect: NSRect(x: -20000, y: -20000, width: 500, height: 40), styleMask: .borderless, backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        let field = NSTextField(string: "")
        field.isBordered = false
        field.isBezeled = false
        field.drawsBackground = false
        field.font = .systemFont(ofSize: 18, weight: .medium)
        field.lineBreakMode = .byTruncatingTail
        field.cell?.usesSingleLineMode = true
        field.cell?.wraps = false
        field.cell?.isScrollable = true
        field.frame = NSRect(x: 10, y: 5, width: 400, height: 30)
        window.contentView?.addSubview(field)
        return (window, field)
    }

    @MainActor
    private static func editor(of field: NSTextField) -> NSTextView {
        guard let editor = field.currentEditor() as? NSTextView else { fatalError("no field editor") }
        return editor
    }

    @MainActor
    private static func clipX(_ editor: NSTextView) -> CGFloat { editor.visibleRect.minX }

    @MainActor
    private static func firstCharacterVisible(_ editor: NSTextView) -> Bool {
        guard let layout = editor.layoutManager, let container = editor.textContainer else { return false }
        let glyphs = layout.glyphRange(forCharacterRange: NSRange(location: 0, length: 1), actualCharacterRange: nil)
        var rect = layout.boundingRect(forGlyphRange: glyphs, in: container)
        rect.origin.x += editor.textContainerOrigin.x
        return editor.visibleRect.contains(NSPoint(x: rect.midX, y: editor.visibleRect.midY))
    }

    private static func check(_ condition: Bool, _ what: String) {
        checks += 1
        guard condition else {
            FileHandle.standardError.write(Data("FAIL: \(what)\n".utf8))
            exit(1)
        }
    }
}
