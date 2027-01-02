import CraCore
import Testing

struct AddressFieldNavigationTests {
    private static let cmd = KeyChord.Modifiers.command.rawValue
    private static let ctrl = KeyChord.Modifiers.control.rawValue
    private static let opt = KeyChord.Modifiers.option.rawValue
    private static let shift = KeyChord.Modifiers.shift.rawValue
    private static let fn: UInt = 1 << 23
    private static let numPad: UInt = 1 << 21
    private static let capsLock: UInt = 1 << 16

    struct RemapCase: Sendable {
        let selector: String
        let hasMarkedText: Bool
        let expected: String?
    }

    private static let remapCases: [RemapCase] = [
        .init(selector: "scrollToBeginningOfDocument:", hasMarkedText: false, expected: "moveToBeginningOfLine:"),
        .init(selector: "scrollToEndOfDocument:", hasMarkedText: false, expected: "moveToEndOfLine:"),
        .init(selector: "scrollToBeginningOfDocument:", hasMarkedText: true, expected: nil),
        .init(selector: "scrollToEndOfDocument:", hasMarkedText: true, expected: nil),
        .init(selector: "moveToBeginningOfLine:", hasMarkedText: false, expected: nil),
        .init(selector: "moveToEndOfLine:", hasMarkedText: false, expected: nil),
        .init(selector: "moveToBeginningOfDocumentAndModifySelection:", hasMarkedText: false, expected: nil),
        .init(selector: "moveToEndOfDocumentAndModifySelection:", hasMarkedText: false, expected: nil),
        .init(selector: "deleteBackward:", hasMarkedText: false, expected: nil),
    ]

    @Test(arguments: remapCases)
    func remapsHomeAndEndOnlyWithoutMarkedText(_ c: RemapCase) {
        #expect(AddressFieldNavigation.remappedCommand(selector: c.selector, hasMarkedText: c.hasMarkedText) == c.expected)
    }

    struct KeyCase: Sendable {
        let keyCode: UInt16
        let characters: String?
        let modifiers: UInt
        let expected: Bool
    }

    private static let keyCases: [KeyCase] = [
        // ⌘← / ⌘→ / ⇧⌘← / ⇧⌘→ (with typical macOS .function/.numericPad/.capsLock noise)
        .init(keyCode: 123, characters: "\u{F702}", modifiers: cmd | fn | numPad, expected: true),
        .init(keyCode: 124, characters: "\u{F703}", modifiers: cmd | fn | numPad | capsLock, expected: true),
        .init(keyCode: 123, characters: "\u{F702}", modifiers: cmd | shift | fn | numPad, expected: true),
        .init(keyCode: 124, characters: "\u{F703}", modifiers: cmd | shift | fn | numPad, expected: true),
        // ⌘↑ / ⌘↓ / ⇧⌘↑ / ⇧⌘↓
        .init(keyCode: 126, characters: "\u{F700}", modifiers: cmd | fn | numPad, expected: true),
        .init(keyCode: 125, characters: "\u{F701}", modifiers: cmd | fn | numPad, expected: true),
        .init(keyCode: 126, characters: "\u{F700}", modifiers: cmd | shift | fn | numPad, expected: true),
        .init(keyCode: 125, characters: "\u{F701}", modifiers: cmd | shift | fn | numPad, expected: true),
        // ⌃A / ⌃E; with ⇧ they are no claim: ⇧⌃E is New Easel, and ⇧⌃A reaches the text by itself
        .init(keyCode: 0, characters: "a", modifiers: ctrl, expected: true),
        .init(keyCode: 14, characters: "e", modifiers: ctrl, expected: true),
        .init(keyCode: 0, characters: "A", modifiers: ctrl | shift, expected: false),
        .init(keyCode: 14, characters: "E", modifiers: ctrl | shift, expected: false),
        .init(keyCode: 0, characters: "A", modifiers: ctrl | capsLock, expected: true),
        .init(keyCode: 14, characters: "e", modifiers: ctrl | shift, expected: false),
        // Nil/empty character fallback for ⌃A/⌃E and arrows
        .init(keyCode: 0, characters: nil, modifiers: ctrl, expected: true),
        .init(keyCode: 14, characters: "", modifiers: ctrl, expected: true),
        .init(keyCode: 123, characters: nil, modifiers: cmd, expected: true),
        .init(keyCode: 0, characters: "\u{F702}", modifiers: cmd, expected: true),
        // Non-QWERTY Latin layout: keyCode 0 carrying "q" must NOT match ⌃A
        .init(keyCode: 0, characters: "q", modifiers: ctrl, expected: false),
        .init(keyCode: 14, characters: "f", modifiers: ctrl, expected: false),
        // Non-Latin layout (e.g. Russian): falls back to physical keyCode to match KeyChord (#2135)
        .init(keyCode: 0, characters: "ф", modifiers: ctrl, expected: true),
        .init(keyCode: 14, characters: "у", modifiers: ctrl, expected: true),
        .init(keyCode: 14, characters: "У", modifiers: ctrl | shift, expected: false),
        .init(keyCode: 2, characters: "в", modifiers: ctrl, expected: false),
        // Excluded browser/editor shortcuts
        .init(keyCode: 38, characters: "j", modifiers: ctrl, expected: false),
        .init(keyCode: 40, characters: "k", modifiers: ctrl, expected: false),
        .init(keyCode: 2, characters: "d", modifiers: ctrl, expected: false),
        .init(keyCode: 13, characters: "w", modifiers: cmd, expected: false),
        .init(keyCode: 17, characters: "t", modifiers: cmd, expected: false),
        .init(keyCode: 37, characters: "l", modifiers: cmd, expected: false),
        .init(keyCode: 8, characters: "c", modifiers: cmd, expected: false),
        .init(keyCode: 9, characters: "v", modifiers: cmd, expected: false),
        .init(keyCode: 0, characters: "a", modifiers: cmd, expected: false),
        .init(keyCode: 6, characters: "z", modifiers: cmd, expected: false),
        .init(keyCode: 18, characters: "1", modifiers: cmd, expected: false),
        // Option-modified and Control+Command arrows stay outside this predicate
        .init(keyCode: 123, characters: "\u{F702}", modifiers: opt | fn | numPad, expected: false),
        .init(keyCode: 124, characters: "\u{F703}", modifiers: opt | fn | numPad, expected: false),
        .init(keyCode: 123, characters: "\u{F702}", modifiers: cmd | ctrl | fn | numPad, expected: false),
        .init(keyCode: 126, characters: "\u{F700}", modifiers: cmd | ctrl | fn | numPad, expected: false),
        .init(keyCode: 123, characters: "\u{F702}", modifiers: cmd | opt | fn | numPad, expected: false),
        .init(keyCode: 0, characters: "a", modifiers: ctrl | opt, expected: false),
        // Plain keys without command/control
        .init(keyCode: 123, characters: "\u{F702}", modifiers: fn | numPad, expected: false),
        .init(keyCode: 0, characters: "a", modifiers: 0, expected: false),
    ]

    @Test(arguments: keyCases)
    func identifiesOnlyStandardLineAndDocumentNavigationShortcuts(_ c: KeyCase) {
        #expect(AddressFieldNavigation.isNavigationKeyEquivalent(
            keyCode: c.keyCode,
            characters: c.characters,
            modifiers: c.modifiers,
            hasText: true
        ) == c.expected)
        #expect(!AddressFieldNavigation.isNavigationKeyEquivalent(
            keyCode: c.keyCode, characters: c.characters, modifiers: c.modifiers, hasText: false
        ), "an empty field keeps no browser shortcut")
    }

    struct CompletionCase: Sendable {
        let selector: String
        let expected: AddressFieldNavigation.CompletionCommand?
    }

    private static let completionCases: [CompletionCase] = [
        .init(selector: "moveToEndOfLine:", expected: .acceptToEnd),
        .init(selector: "moveToRightEndOfLine:", expected: .acceptToEnd),
        .init(selector: "moveToEndOfParagraph:", expected: .acceptToEnd),
        .init(selector: "moveToEndOfDocument:", expected: .acceptToEnd),
        .init(selector: "scrollToEndOfDocument:", expected: .acceptToEnd),
        .init(selector: "moveToBeginningOfLine:", expected: .collapseToStart),
        .init(selector: "moveToLeftEndOfLine:", expected: .collapseToStart),
        .init(selector: "moveToBeginningOfParagraph:", expected: .collapseToStart),
        .init(selector: "moveToBeginningOfDocument:", expected: .collapseToStart),
        .init(selector: "scrollToBeginningOfDocument:", expected: .collapseToStart),
        .init(selector: "moveToBeginningOfLineAndModifySelection:", expected: nil),
        .init(selector: "moveToEndOfLineAndModifySelection:", expected: nil),
        .init(selector: "moveUp:", expected: nil),
        .init(selector: "moveDown:", expected: nil),
        .init(selector: "deleteBackward:", expected: nil),
    ]

    @Test(arguments: completionCases)
    func classifiesCompletionCommands(_ c: CompletionCase) {
        #expect(AddressFieldNavigation.completionCommand(selector: c.selector) == c.expected)
    }
}
