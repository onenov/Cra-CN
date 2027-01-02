import Foundation

/// Decisions for single-line address field navigation shortcuts (Home/End, macOS line and document moves).
/// Pure CraCore logic so unit tests cover every mapping, modifier mask, and IME boundary without AppKit.
public enum AddressFieldNavigation {
    public enum CompletionCommand: Equatable, Sendable {
        case acceptToEnd
        case collapseToStart
    }

    private static let modifierMask: KeyChord.Modifiers = [.command, .control, .option, .shift]

    /// Maps document-scroll selectors produced by Home/End to single-line caret moves when no IME composition is active.
    public static func remappedCommand(selector: String, hasMarkedText: Bool) -> String? {
        guard !hasMarkedText else { return nil }
        switch selector {
        case "scrollToBeginningOfDocument:":
            return "moveToBeginningOfLine:"
        case "scrollToEndOfDocument:":
            return "moveToEndOfLine:"
        default:
            return nil
        }
    }

    /// Whether a key event is a standard line/document navigation shortcut that an active address field must keep
    /// before menu equivalents or `keyFallbackMonitor` can run browser commands like Go Back or a split. An empty field
    /// has no text to move through (`hasText`), so there the browser's commands keep their keys. ⇧⌃E stays New Easel, as in Arc.
    public static func isNavigationKeyEquivalent(keyCode: UInt16, characters: String?, modifiers: UInt, hasText: Bool) -> Bool {
        guard hasText else { return false }
        let held = KeyChord.Modifiers(rawValue: modifiers).intersection(modifierMask)
        let key = characters?.lowercased()
        switch held {
        case .command, [.command, .shift]:
            return keyCode == 123 || keyCode == 124 || keyCode == 125 || keyCode == 126
                || key == KeyChord.left || key == KeyChord.right || key == KeyChord.up || key == KeyChord.down
        case .control:
            // Prefer ASCII characters so non-QWERTY Latin layouts (e.g. AZERTY ⌃Q on keyCode 0) are not misclassified,
            // while non-Latin layouts (e.g. Russian "ф"/"у") fall back to physical keyCodes to match KeyChord (#2135).
            if let key, !key.isEmpty, key.unicodeScalars.allSatisfy(\.isASCII) {
                return key == "a" || key == "e"
            }
            return keyCode == 0 || keyCode == 14
        default:
            return false
        }
    }

    /// Classifies editing selectors that must settle an inline completion in `CommandTextField`.
    public static func completionCommand(selector: String) -> CompletionCommand? {
        switch selector {
        case "moveToEndOfLine:", "moveToRightEndOfLine:", "moveToEndOfParagraph:",
             "moveToEndOfDocument:", "scrollToEndOfDocument:":
            return .acceptToEnd
        case "moveToBeginningOfLine:", "moveToLeftEndOfLine:", "moveToBeginningOfParagraph:",
             "moveToBeginningOfDocument:", "scrollToBeginningOfDocument:":
            return .collapseToStart
        default:
            return nil
        }
    }
}
