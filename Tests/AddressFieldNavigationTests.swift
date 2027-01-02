import AppKit

enum SidebarText {
    static let inset: CGFloat = 0
}

@main
enum AddressFieldNavigationTests {
    private static var checks = 0
    private static var failures: [String] = []
    private static let longURL = "https://docs.google.com/spreadsheets/d/1AbCdEfGhIjKlMnOpQrStUvWxYzhGOKyPN-tQ5yZ_09zEaPjy5HVRZsh_vKc/edit?gid=0#gid=0"

    @MainActor
    static func main() {
        _ = NSApplication.shared
        NSApp.setActivationPolicy(.prohibited)

        homeAndEndMoveCaretAndScrollLongURL()
        shiftHomeAndShiftEndExtendSelection()
        navigationShortcutsBeatConflictingMenu()
        nestedCommandInputFieldBeatsConflictingMenu()
        lowercaseNewEaselMenuDoesNotStealControlE()
        imeMarkedTextIgnoresHomeEndRemap()
        commandFieldEditorIMEMarkedTextIgnoresHomeEndRemap()
        nonFirstResponderLeavesShortcutsToMenu()
        emptyFieldAndNewEaselLeaveShortcutsToMenu()

        if !failures.isEmpty {
            for message in failures {
                FileHandle.standardError.write(Data("FAIL: \(message)\n".utf8))
            }
            FileHandle.standardError.write(Data("Address field navigation: \(failures.count) of \(checks) checks failed\n".utf8))
            exit(1)
        }
        print("Address field navigation: \(checks) checks passed")
    }

    @MainActor
    private static func homeAndEndMoveCaretAndScrollLongURL() {
        let (window, field) = makeAddressField()
        let end = (longURL as NSString).length
        field.stringValue = longURL
        window.makeFirstResponder(field)
        let editor = editor(of: field)

        editor.setSelectedRange(NSRange(location: 20, length: 0))
        editor.scrollRangeToVisible(NSRange(location: 20, length: 0))
        sendKey(window: window, editor: editor, keyCode: 119, characters: "\u{F72B}", modifiers: [.function])
        check(editor.selectedRange() == NSRange(location: end, length: 0),
              "End moves caret to end of long URL (got \(editor.selectedRange()), expected \(end)+0)")
        check(characterVisible(editor, at: end - 1),
              "End scrolls last character into view")

        editor.setSelectedRange(NSRange(location: 20, length: 0))
        editor.scrollRangeToVisible(NSRange(location: end - 1, length: 0))
        sendKey(window: window, editor: editor, keyCode: 115, characters: "\u{F729}", modifiers: [.function])
        check(editor.selectedRange() == NSRange(location: 0, length: 0),
              "Home moves caret to start of long URL (got \(editor.selectedRange()), expected 0+0)")
        check(characterVisible(editor, at: 0),
              "Home scrolls first character into view")
    }

    @MainActor
    private static func shiftHomeAndShiftEndExtendSelection() {
        let (window, field) = makeAddressField()
        let end = (longURL as NSString).length
        field.stringValue = longURL
        window.makeFirstResponder(field)
        let editor = editor(of: field)

        editor.setSelectedRange(NSRange(location: 20, length: 0))
        sendKey(window: window, editor: editor, keyCode: 115, characters: "\u{F729}", modifiers: [.shift, .function])
        check(editor.selectedRange() == NSRange(location: 0, length: 20),
              "Shift+Home extends selection to start (got \(editor.selectedRange()))")

        editor.setSelectedRange(NSRange(location: 20, length: 0))
        sendKey(window: window, editor: editor, keyCode: 119, characters: "\u{F72B}", modifiers: [.shift, .function])
        check(editor.selectedRange() == NSRange(location: 20, length: end - 20),
              "Shift+End extends selection to end (got \(editor.selectedRange()))")
    }

    @MainActor
    private static func navigationShortcutsBeatConflictingMenu() {
        let (window, field) = makeAddressField()
        let text = "https://example.com/path/to/page"
        let end = (text as NSString).length
        field.stringValue = text
        window.makeFirstResponder(field)
        let editor = editor(of: field)

        let sink = MenuActionSink()
        let menu = makeConflictingMenu(target: sink)

        struct Case {
            let name: String
            let keyCode: UInt16
            let characters: String
            let charactersIgnoringModifiers: String
            let modifiers: NSEvent.ModifierFlags
            let expected: NSRange
        }

        let cases: [Case] = [
            Case(name: "⌘←", keyCode: 123, characters: "\u{F702}", charactersIgnoringModifiers: "\u{F702}", modifiers: [.command, .numericPad, .function], expected: NSRange(location: 0, length: 0)),
            Case(name: "⌘→", keyCode: 124, characters: "\u{F703}", charactersIgnoringModifiers: "\u{F703}", modifiers: [.command, .numericPad, .function], expected: NSRange(location: end, length: 0)),
            Case(name: "⇧⌘←", keyCode: 123, characters: "\u{F702}", charactersIgnoringModifiers: "\u{F702}", modifiers: [.command, .shift, .numericPad, .function], expected: NSRange(location: 0, length: 10)),
            Case(name: "⇧⌘→", keyCode: 124, characters: "\u{F703}", charactersIgnoringModifiers: "\u{F703}", modifiers: [.command, .shift, .numericPad, .function], expected: NSRange(location: 10, length: end - 10)),
            Case(name: "⌘↑", keyCode: 126, characters: "\u{F700}", charactersIgnoringModifiers: "\u{F700}", modifiers: [.command, .numericPad, .function], expected: NSRange(location: 0, length: 0)),
            Case(name: "⌘↓", keyCode: 125, characters: "\u{F701}", charactersIgnoringModifiers: "\u{F701}", modifiers: [.command, .numericPad, .function], expected: NSRange(location: end, length: 0)),
            Case(name: "⇧⌘↑", keyCode: 126, characters: "\u{F700}", charactersIgnoringModifiers: "\u{F700}", modifiers: [.command, .shift, .numericPad, .function], expected: NSRange(location: 0, length: 10)),
            Case(name: "⇧⌘↓", keyCode: 125, characters: "\u{F701}", charactersIgnoringModifiers: "\u{F701}", modifiers: [.command, .shift, .numericPad, .function], expected: NSRange(location: 10, length: end - 10)),
            Case(name: "⌃A", keyCode: 0, characters: "\u{01}", charactersIgnoringModifiers: "a", modifiers: [.control], expected: NSRange(location: 0, length: 0)),
            Case(name: "⌃E", keyCode: 14, characters: "\u{05}", charactersIgnoringModifiers: "e", modifiers: [.control], expected: NSRange(location: end, length: 0)),
            Case(name: "⇧⌃A", keyCode: 0, characters: "\u{01}", charactersIgnoringModifiers: "A", modifiers: [.control, .shift], expected: NSRange(location: 0, length: 10)),
        ]

        for c in cases {
            sink.fired.removeAll()
            editor.setSelectedRange(NSRange(location: 10, length: 0))
            let event = makeKeyEvent(
                window: window,
                keyCode: c.keyCode,
                characters: c.characters,
                charactersIgnoringModifiers: c.charactersIgnoringModifiers,
                modifiers: c.modifiers
            )
            let handledByWindow = window.performKeyEquivalent(with: event)
            if !handledByWindow {
                let handledByMenu = menu.performKeyEquivalent(with: event)
                if !handledByMenu {
                    editor.keyDown(with: event)
                }
            }
            check(sink.fired.isEmpty, "\(c.name) must not trigger conflicting menu action (fired \(sink.fired))")
            check(editor.selectedRange() == c.expected, "\(c.name) moves/extends selection to \(c.expected) (got \(editor.selectedRange()))")
        }
    }

    @MainActor
    private static func nestedCommandInputFieldBeatsConflictingMenu() {
        let window = makeWindow()
        // Mirrors InWindowPanelHost nesting CommandInputField inside CraWindow.contentView.
        let host = NSView(frame: NSRect(x: 0, y: 0, width: 420, height: 40))
        let inner = NSView(frame: NSRect(x: 10, y: 5, width: 220, height: 24))
        let field = CommandInputField(string: longURL)
        field.isBordered = false
        field.isBezeled = false
        field.drawsBackground = false
        field.font = .systemFont(ofSize: 13)
        field.cell?.usesSingleLineMode = true
        field.cell?.wraps = false
        field.cell?.isScrollable = true
        field.frame = inner.bounds
        inner.addSubview(field)
        host.addSubview(inner)
        window.contentView?.addSubview(host)
        window.makeFirstResponder(field)

        let editor = editor(of: field)
        let end = (longURL as NSString).length
        let sink = MenuActionSink()
        let menu = makeConflictingMenu(target: sink)

        let cases: [(String, UInt16, String, String, NSEvent.ModifierFlags, NSRange, Int?)] = [
            ("nested ⌘←", 123, "\u{F702}", "\u{F702}", [.command, .numericPad, .function], NSRange(location: 0, length: 0), 0),
            ("nested ⌘→", 124, "\u{F703}", "\u{F703}", [.command, .numericPad, .function], NSRange(location: end, length: 0), end - 1),
            ("nested ⇧⌘↑", 126, "\u{F700}", "\u{F700}", [.command, .shift, .numericPad, .function], NSRange(location: 0, length: 12), nil),
            ("nested ⇧⌘↓", 125, "\u{F701}", "\u{F701}", [.command, .shift, .numericPad, .function], NSRange(location: 12, length: end - 12), nil),
            ("nested ⌃A", 0, "\u{01}", "a", [.control], NSRange(location: 0, length: 0), 0),
            ("nested ⌃E", 14, "\u{05}", "e", [.control], NSRange(location: end, length: 0), end - 1),
        ]

        for (name, keyCode, ch, ign, mods, expected, visibleIndex) in cases {
            sink.fired.removeAll()
            editor.setSelectedRange(NSRange(location: 12, length: 0))
            editor.scrollRangeToVisible(NSRange(location: 12, length: 0))
            let event = makeKeyEvent(window: window, keyCode: keyCode, characters: ch, charactersIgnoringModifiers: ign, modifiers: mods)
            if !window.performKeyEquivalent(with: event) {
                if !menu.performKeyEquivalent(with: event) {
                    editor.keyDown(with: event)
                }
            }
            check(sink.fired.isEmpty, "\(name) must not trigger conflicting menu action (fired \(sink.fired))")
            check(editor.selectedRange() == expected, "\(name) moves/extends selection to \(expected) (got \(editor.selectedRange()))")
            if let visibleIndex {
                check(characterVisible(editor, at: visibleIndex), "\(name) scrolls caret into view")
            }
        }
    }

    @MainActor
    private static func lowercaseNewEaselMenuDoesNotStealControlE() {
        let (window, field) = makeAddressField()
        let text = "https://example.com/path/to/page"
        let end = (text as NSString).length
        field.stringValue = text
        window.makeFirstResponder(field)
        let editor = editor(of: field)
        let sink = MenuActionSink()
        // Production KeyBindings.swift stores lowercase "e" with [.control, .shift] for New Easel.
        let menu = makeConflictingMenu(target: sink, newEaselKey: "e")

        editor.setSelectedRange(NSRange(location: 10, length: 0))
        let event = makeKeyEvent(window: window, keyCode: 14, characters: "\u{05}", charactersIgnoringModifiers: "e", modifiers: [.control])
        if !window.performKeyEquivalent(with: event), !menu.performKeyEquivalent(with: event) {
            editor.keyDown(with: event)
        }
        check(sink.fired.isEmpty, "⌃E must not trigger lowercase 'e' New Easel menu item (fired \(sink.fired))")
        check(editor.selectedRange() == NSRange(location: end, length: 0), "⌃E moves caret to end against lowercase 'e' menu item (got \(editor.selectedRange()))")
    }

    @MainActor
    private static func imeMarkedTextIgnoresHomeEndRemap() {
        let (window, field) = makeAddressField()
        field.stringValue = "abc"
        window.makeFirstResponder(field)
        let editor = editor(of: field)
        editor.setSelectedRange(NSRange(location: 3, length: 0))
        editor.setMarkedText("ni'hao", selectedRange: NSRange(location: 3, length: 0), replacementRange: NSRange(location: NSNotFound, length: 0))
        check(editor.hasMarkedText(), "setup: AddressFieldEditor has marked text")
        let beforeMarked = editor.markedRange()
        let beforeSelected = editor.selectedRange()

        editor.doCommand(by: #selector(NSResponder.scrollToBeginningOfDocument(_:)))
        check(editor.hasMarkedText(), "Home during IME preserves marked text on AddressFieldEditor")
        check(editor.markedRange() == beforeMarked, "Home during IME preserves markedRange on AddressFieldEditor (got \(editor.markedRange()))")
        check(editor.selectedRange() == beforeSelected, "Home during IME leaves selectedRange unchanged on AddressFieldEditor (got \(editor.selectedRange()))")

        editor.doCommand(by: #selector(NSResponder.scrollToEndOfDocument(_:)))
        check(editor.hasMarkedText(), "End during IME preserves marked text on AddressFieldEditor")
        check(editor.selectedRange() == beforeSelected, "End during IME leaves selectedRange unchanged on AddressFieldEditor (got \(editor.selectedRange()))")
    }

    @MainActor
    private static func commandFieldEditorIMEMarkedTextIgnoresHomeEndRemap() {
        let window = makeWindow()
        let field = CommandInputField(string: "abc")
        field.cell?.usesSingleLineMode = true
        field.cell?.wraps = false
        field.cell?.isScrollable = true
        field.frame = NSRect(x: 10, y: 5, width: 320, height: 30)
        window.contentView?.addSubview(field)
        window.makeFirstResponder(field)
        let editor = editor(of: field)
        editor.setSelectedRange(NSRange(location: 3, length: 0))
        editor.setMarkedText("nihao", selectedRange: NSRange(location: 2, length: 0), replacementRange: NSRange(location: NSNotFound, length: 0))
        check(editor.hasMarkedText(), "setup: CommandFieldEditor has marked text")
        let beforeSelected = editor.selectedRange()

        editor.doCommand(by: #selector(NSResponder.scrollToBeginningOfDocument(_:)))
        check(editor.hasMarkedText(), "Home during IME preserves marked text on CommandFieldEditor")
        check(editor.selectedRange() == beforeSelected, "Home during IME leaves selectedRange unchanged on CommandFieldEditor (got \(editor.selectedRange()))")

        editor.doCommand(by: #selector(NSResponder.scrollToEndOfDocument(_:)))
        check(editor.hasMarkedText(), "End during IME preserves marked text on CommandFieldEditor")
        check(editor.selectedRange() == beforeSelected, "End during IME leaves selectedRange unchanged on CommandFieldEditor (got \(editor.selectedRange()))")
    }

    @MainActor
    private static func nonFirstResponderLeavesShortcutsToMenu() {
        let (window, field) = makeAddressField()
        let other = NSView(frame: NSRect(x: 0, y: 0, width: 10, height: 10))
        window.contentView?.addSubview(other)
        field.stringValue = "https://example.com"
        window.makeFirstResponder(other)
        let sink = MenuActionSink()
        let menu = makeConflictingMenu(target: sink)

        let shortcuts: [(String, UInt16, String, String, NSEvent.ModifierFlags, String)] = [
            ("⌘←", 123, "\u{F702}", "\u{F702}", [.command, .numericPad, .function], "goBack"),
            ("⇧⌘↑", 126, "\u{F700}", "\u{F700}", [.command, .shift, .numericPad, .function], "addRightSplit"),
            ("⇧⌃E", 14, "\u{05}", "E", [.control, .shift], "newEasel"),
        ]

        for (name, keyCode, ch, ign, mods, expectedAction) in shortcuts {
            sink.fired.removeAll()
            let event = makeKeyEvent(window: window, keyCode: keyCode, characters: ch, charactersIgnoringModifiers: ign, modifiers: mods)
            let takenByWindow = window.performKeyEquivalent(with: event)
            check(!takenByWindow, "\(name) not taken by non-focused AddressFieldEditor")
            let takenByMenu = menu.performKeyEquivalent(with: event)
            check(takenByMenu && sink.fired == [expectedAction], "\(name) reaches menu action \(expectedAction) (fired \(sink.fired))")
        }
    }

    // MARK: - Helpers

    @MainActor
    private static func makeWindow() -> NSWindow {
        let window = NSWindow(contentRect: NSRect(x: -20000, y: -20000, width: 500, height: 40), styleMask: .borderless, backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        return window
    }

    @MainActor
    private static func makeAddressField() -> (NSWindow, AddressInputField) {
        let window = makeWindow()
        let field = AddressInputField(string: "")
        field.isBordered = false
        field.isBezeled = false
        field.drawsBackground = false
        field.font = .systemFont(ofSize: 13)
        field.cell?.usesSingleLineMode = true
        field.cell?.wraps = false
        field.cell?.isScrollable = true
        field.frame = NSRect(x: 10, y: 5, width: 220, height: 24)
        window.contentView?.addSubview(field)
        return (window, field)
    }

    @MainActor
    private static func editor(of field: NSTextField) -> NSTextView {
        guard let editor = field.currentEditor() as? NSTextView else {
            fatalError("expected active field editor")
        }
        return editor
    }

    @MainActor
    private static func sendKey(window: NSWindow, editor: NSTextView, keyCode: UInt16, characters: String, modifiers: NSEvent.ModifierFlags) {
        let event = makeKeyEvent(window: window, keyCode: keyCode, characters: characters, charactersIgnoringModifiers: characters, modifiers: modifiers)
        if !window.performKeyEquivalent(with: event) {
            editor.keyDown(with: event)
        }
    }

    private static func makeKeyEvent(
        window: NSWindow,
        keyCode: UInt16,
        characters: String,
        charactersIgnoringModifiers: String,
        modifiers: NSEvent.ModifierFlags
    ) -> NSEvent {
        guard let event = NSEvent.keyEvent(
            with: .keyDown,
            location: .zero,
            modifierFlags: modifiers,
            timestamp: 0,
            windowNumber: window.windowNumber,
            context: nil,
            characters: characters,
            charactersIgnoringModifiers: charactersIgnoringModifiers,
            isARepeat: false,
            keyCode: keyCode
        ) else {
            fatalError("failed to create NSEvent")
        }
        return event
    }

    /// An empty field has no text to move through, so Go Back and the splits keep their keys there. New Easel keeps ⇧⌃E
    /// in a field with text too, as in Arc.
    @MainActor
    private static func emptyFieldAndNewEaselLeaveShortcutsToMenu() {
        let (window, field) = makeAddressField()
        let sink = MenuActionSink()
        let menu = makeConflictingMenu(target: sink)
        let shortcuts: [(String, String, UInt16, String, String, NSEvent.ModifierFlags, String)] = [
            ("", "⌘←", 123, "\u{F702}", "\u{F702}", [.command, .numericPad, .function], "goBack"),
            ("", "⇧⌘↑", 126, "\u{F700}", "\u{F700}", [.command, .shift, .numericPad, .function], "addRightSplit"),
            ("https://example.com", "⇧⌃E", 14, "\u{05}", "E", [.control, .shift], "newEasel"),
        ]
        for (text, name, keyCode, ch, ign, mods, expectedAction) in shortcuts {
            field.stringValue = text
            window.makeFirstResponder(field)
            sink.fired.removeAll()
            let event = makeKeyEvent(window: window, keyCode: keyCode, characters: ch, charactersIgnoringModifiers: ign, modifiers: mods)
            check(!window.performKeyEquivalent(with: event), "\(name) not taken by the field holding \"\(text)\"")
            check(menu.performKeyEquivalent(with: event) && sink.fired == [expectedAction],
                  "\(name) reaches menu action \(expectedAction) with \"\(text)\" in the field (fired \(sink.fired))")
        }
    }

    @MainActor
    private static func makeConflictingMenu(target: MenuActionSink, newEaselKey: String = "E") -> NSMenu {
        let main = NSMenu()
        let sub = NSMenuItem(title: "Test", action: nil, keyEquivalent: "")
        let menu = NSMenu(title: "Test")
        sub.submenu = menu
        main.addItem(sub)

        func add(_ title: String, _ id: String, _ key: String, _ mods: NSEvent.ModifierFlags) {
            let item = NSMenuItem(title: title, action: #selector(MenuActionSink.run(_:)), keyEquivalent: key)
            item.keyEquivalentModifierMask = mods
            item.representedObject = id
            item.target = target
            menu.addItem(item)
        }

        add("Go Back", "goBack", "\u{F702}", [.command])
        add("Go Forward", "goForward", "\u{F703}", [.command])
        add("Add Right Split", "addRightSplit", "\u{F700}", [.command, .shift])
        add("Add Bottom Split", "addBottomSplit", "\u{F701}", [.command, .shift])
        add("New Easel", "newEasel", newEaselKey, [.control, .shift])
        return main
    }

    @MainActor
    private static func characterVisible(_ editor: NSTextView, at index: Int) -> Bool {
        guard let layout = editor.layoutManager, let container = editor.textContainer else { return false }
        let glyphs = layout.glyphRange(forCharacterRange: NSRange(location: index, length: 1), actualCharacterRange: nil)
        var rect = layout.boundingRect(forGlyphRange: glyphs, in: container)
        rect.origin.x += editor.textContainerOrigin.x
        return editor.visibleRect.insetBy(dx: -2, dy: -2).contains(NSPoint(x: rect.midX, y: rect.midY))
    }

    private static func check(_ condition: Bool, _ what: String) {
        checks += 1
        if !condition {
            failures.append(what)
        }
    }
}

private final class MenuActionSink: NSObject {
    var fired: [String] = []

    @objc func run(_ sender: NSMenuItem) {
        if let id = sender.representedObject as? String {
            fired.append(id)
        }
    }
}
