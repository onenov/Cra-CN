import CraCore
import Testing

/// Extension keyboard shortcuts outside Global scope (GitHub #701): Chromium keeps them per profile in
/// extensions.commands, and Cra runs the ones that open the extension's popup.
struct ExtensionCommandsTests {
    static let option = KeyChord.Modifiers.option.rawValue
    static let shift = KeyChord.Modifiers.shift.rawValue
    static let command = KeyChord.Modifiers.command.rawValue
    static let control = KeyChord.Modifiers.control.rawValue
    static let pref = #"{"mac:Alt+Shift+Y":{"command_name":"_execute_action","extension":"miocmppoaodadgmokcmlndeobefobgfb","global":false},"mac:Command+Shift+L":{"command_name":"lock","extension":"aeblfdkhhhdcdjpifhhbdiojplfjncoa","global":false},"mac:MacCtrl+Period":{"command_name":"_execute_browser_action","extension":"x","global":true},"linux:Ctrl+K":{"command_name":"_execute_action","extension":"y","global":false}}"#

    @Test(.bug("https://github.com/crabrowser/cra/issues/701"))
    func readsTheMacBindingsChromiumKeeps() {
        let b = ExtensionCommands.bindings(prefJSON: Self.pref)
        #expect(b.count == 3)
        let popup = b.first { $0.extensionID == "miocmppoaodadgmokcmlndeobefobgfb" }
        #expect(popup?.key == "Y" && popup?.modifiers == [.option, .shift] && popup?.global == false)
        #expect(b.first { $0.command == "lock" }?.modifiers == [.command, .shift])
        #expect(b.first { $0.extensionID == "x" }?.key == "Period" && b.first { $0.extensionID == "x" }?.modifiers == [.control])
        #expect(ExtensionCommands.bindings(prefJSON: "nonsense").isEmpty)
    }

    @Test(.bug("https://github.com/crabrowser/cra/issues/701"))
    func aKeyPressFindsItsShortcut() {
        let b = ExtensionCommands.bindings(prefJSON: Self.pref)
        // ⌥⇧Y: the popup's shortcut, whatever case the letter comes in.
        #expect(ExtensionCommands.binding(in: b, characters: "Y", keyCode: 16, modifiers: Self.option | Self.shift)?.command == "_execute_action")
        #expect(ExtensionCommands.binding(in: b, characters: "y", keyCode: 16, modifiers: Self.option | Self.shift)?.command == "_execute_action")
        // Other modifiers, or the letter alone: not it.
        #expect(ExtensionCommands.binding(in: b, characters: "Y", keyCode: 16, modifiers: Self.option) == nil)
        #expect(ExtensionCommands.binding(in: b, characters: "Y", keyCode: 16, modifiers: 0) == nil)
        // A Global one is the system's: macOS runs it as a hot key, so Cra leaves it alone.
        #expect(ExtensionCommands.binding(in: b, characters: ".", keyCode: 47, modifiers: Self.control) == nil)
    }

    @Test(arguments: [
        ("Ctrl+Shift+Comma", "<", 43, control, command),
        ("Ctrl+Shift+Period", ">", 47, control, command),
        ("Command+Shift+Comma", "<", 43, command, control),
        ("MacCtrl+Shift+Period", ">", 47, control, command),
    ])
    func storedMacShortcutsDistinguishControlAndCommand(
        accelerator: String, characters: String, keyCode: UInt16, matchingModifier: UInt, otherModifier: UInt
    ) {
        let pref = """
            {"mac:\(accelerator)":{"command_name":"example-command","extension":"abcdefghijklmnopabcdefghijklmnop","global":false}}
            """
        let bindings = ExtensionCommands.bindings(prefJSON: pref)
        let matching = ExtensionCommands.binding(in: bindings, characters: characters, keyCode: keyCode,
                                                 modifiers: matchingModifier | Self.shift)
        let other = ExtensionCommands.binding(in: bindings, characters: characters, keyCode: keyCode,
                                              modifiers: otherModifier | Self.shift)
        #expect(matching?.command == "example-command")
        #expect(other == nil)
    }

    /// asahasrabuddhe's three presses (#3229): ⌥⇧1 types "!", a Russian layout types "н" on the Y key, and AZERTY types "é"
    /// on the 2 key. Each found no shortcut.
    @Test(.bug("https://github.com/crabrowser/cra/issues/3229"))
    func aShortcutIsFoundByItsKeysPlaceWhenTheCharacterDiffers() {
        func bound(_ accelerator: String) -> String {
            #""mac:\#(accelerator)":{"command_name":"\#(accelerator)","extension":"x","global":false}"#
        }
        let pref = "{" + ["Alt+Shift+1", "Command+Shift+Y", "Alt+2", "Alt+3", "Alt+M", "Alt+Q"].map(bound).joined(separator: ",") + "}"
        let b = ExtensionCommands.bindings(prefJSON: pref)
        #expect(b.count == 6)
        func press(_ characters: String, _ keyCode: UInt16, _ modifiers: UInt, latin: Bool = true) -> String? {
            ExtensionCommands.binding(in: b, characters: characters, keyCode: keyCode, modifiers: modifiers, typable: { _ in latin })?.command
        }
        #expect(press("!", 18, Self.option | Self.shift) == "Alt+Shift+1")
        #expect(press("н", 16, Self.command | Self.shift, latin: false) == "Command+Shift+Y")
        #expect(press("Н", 16, Self.command | Self.shift, latin: false) == "Command+Shift+Y")
        #expect(press("é", 19, Self.option) == "Alt+2")
        // The character wins over the place: a digit row in another order, and AZERTY's A on the Q key and comma on the M key.
        #expect(press("3", 19, Self.option) == "Alt+3")
        #expect(press("7", 19, Self.option) == nil)
        #expect(press("a", 12, Self.option) == nil)
        #expect(press(",", 46, Self.option) == nil)
        #expect(press("m", 41, Self.option) == "Alt+M")
        // Other modifiers are still another shortcut.
        #expect(press("!", 18, Self.command | Self.shift) == nil)
        #expect(press("н", 16, Self.command, latin: false) == nil)
    }

    @Test(.bug("https://github.com/crabrowser/cra/issues/701"))
    func theActionCommandsOpenThePopup() {
        #expect(ExtensionCommands.opensPopup("_execute_action"))
        #expect(ExtensionCommands.opensPopup("_execute_browser_action"))
        #expect(ExtensionCommands.opensPopup("_execute_page_action"))
        #expect(!ExtensionCommands.opensPopup("lock"))
    }

    /// Obsidian Web Clipper's ⌘⇧O is Cra's Show Little Window "Open In" Menu too, dimmed in a browser window: the key
    /// goes to the extension there, as in Arc. Where Cra's row runs, or is hidden but its key still acts, Cra keeps it.
    @Test(.bug("https://github.com/crabrowser/cra/issues/744"))
    func anExtensionGetsAKeyWhoseCraRowIsDimmed() {
        #expect(ExtensionCommands.extensionTakes(craMenuRanIt: false, craRowHidden: false))
        #expect(!ExtensionCommands.extensionTakes(craMenuRanIt: true, craRowHidden: false))
        #expect(!ExtensionCommands.extensionTakes(craMenuRanIt: false, craRowHidden: true))
    }

    /// A ⌘ key typed in a page reaches Cra before the page only through the engine's key hook: there an extension's
    /// shortcut comes first, as in Chrome and Arc. ⌘⇧Y, which Cra has no command for, and the clipper's ⌘⇧O, whose Cra
    /// row is dimmed in a browser window, are the extension's; a Cra row that runs, or a hidden one whose key still
    /// acts, keeps its key.
    @Test(.bug("https://github.com/crabrowser/cra/issues/744"))
    func anExtensionsKeyComesBeforeThePage() {
        #expect(ExtensionCommands.extensionTakesBeforePage(craRowCanRun: nil, craRowHidden: false))
        #expect(ExtensionCommands.extensionTakesBeforePage(craRowCanRun: false, craRowHidden: false))
        #expect(!ExtensionCommands.extensionTakesBeforePage(craRowCanRun: true, craRowHidden: false))
        #expect(!ExtensionCommands.extensionTakesBeforePage(craRowCanRun: false, craRowHidden: true))
    }
}
