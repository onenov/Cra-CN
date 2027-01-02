import AppKit

final class AddressInputField: NSTextField {
    override class var cellClass: AnyClass? {
        get { AddressInputCell.self }
        set {}
    }
}

private final class AddressInputCell: NSTextFieldCell {
    private let editor: AddressFieldEditor = {
        let editor = AddressFieldEditor()
        editor.isFieldEditor = true
        return editor
    }()

    override func fieldEditor(for controlView: NSView) -> NSTextView? { editor }
}

extension NSTextView {
    /// AppKit sends the second press to the view that took the first one. It showed just the host
    /// then, and opening the editor can both expose the scheme and move the text.
    func selectAddressWord(shownBy label: NSTextField, at event: NSEvent) {
        guard !event.modifierFlags.contains(.shift), !hasMarkedText() else { return }
        let shown = label.attributedStringValue
        let host = (string as NSString).range(of: shown.string)
        guard shown.length > 0, host.location != NSNotFound else { return }
        let x = label.convert(event.locationInWindow, from: nil).x - SidebarText.inset
        let line = CTLineCreateWithAttributedString(shown)
        let i = CTLineGetStringIndexForPosition(line, CGPoint(x: x, y: 0))
        guard x >= 0, x < CGFloat(CTLineGetTypographicBounds(line, nil, nil, nil)), i >= 0 else { return }
        let index = host.location + min(i, shown.length - 1)
        let word = selectionRange(forProposedRange: NSRange(location: index, length: 0), granularity: .selectByWord)
        setSelectedRange(AddressWord.range(in: string, word: word, at: index))
    }
}
