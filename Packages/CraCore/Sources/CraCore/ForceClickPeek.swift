import CoreGraphics

/// A force click on a link (pressing deeper on a Force Touch trackpad) opens the Peek a Shift-click there opens. Cra's
/// own: nothing in docs/arc-reverse-engineering.md says Arc did it.
///
/// The page already has the press by the time it turns deep, so the click ends there and then as a Shift-click, and
/// everything after it (which engine, which frame, incognito) is a Shift-click's, except its switch: Settings ▸ Links ▸
/// "Force Touch to Peek" (PeekTrigger.opens). What the finger still sends until it lifts is kept from the page: its
/// release would be a second click.
public struct ForceClickPeek: Equatable, Sendable {
    public enum Step: Equatable, Sendable {
        /// The left button goes down; `link` is what `link(_:modifiers:surface:enabled:)` says is under it.
        case press(link: String?, at: CGPoint)
        case drag(to: CGPoint)
        /// The press reached the trackpad's second stage, or macOS asked for the Look Up a force click also opens.
        case deep(link: String?)
        /// Pressure changing without reaching the second stage.
        case pressure
        case release
    }

    public enum Answer: Equatable, Sendable {
        /// The event goes on as if there were no force click.
        case pass
        /// The event is kept, and the click ends now with Shift held: the next release is that one's, and passes.
        case shiftClick
        /// The event is kept.
        case keep
    }

    private enum State: Equatable {
        case idle
        case pressed(link: String, at: CGPoint)
        /// The Shift-click's release is on its way to the page.
        case clicking
        /// The page has its click; the finger is still down.
        case held
    }

    /// How far the pointer may slip while the finger presses deeper. Further is a drag: of the link, or of a selection.
    static let slop: CGFloat = 4

    private var state = State.idle

    public init() {}

    public mutating func answer(_ step: Step) -> Answer {
        switch (state, step) {
        case (_, .press(let link, let point)):
            state = link.map { .pressed(link: $0, at: point) } ?? .idle
            return .pass
        case (.pressed(_, let start), .drag(let point)):
            if hypot(point.x - start.x, point.y - start.y) > Self.slop { state = .idle }
            return .pass
        case (.pressed(let pressed, _), .deep(let link)) where link == pressed:
            state = .clicking
            return .shiftClick
        case (.clicking, .release):
            state = .held
            return .pass
        case (.held, .release):
            state = .idle
            return .keep
        case (.clicking, _), (.held, _):
            return .keep
        case (_, .release):
            state = .idle
            return .pass
        case (.idle, _), (.pressed, _):
            return .pass
        }
    }

    /// The global preference System Settings ▸ Trackpad ▸ "Look up & data detectors" writes: on when a force click looks
    /// words up. Chromium reads it too.
    public static let systemPreference = "com.apple.trackpad.forceClick"

    /// Whether force clicks peek: "Force Touch to Peek" is on (`setting`) and macOS uses force clicks (`system`, the
    /// value of `systemPreference`). Someone who turned them off there, or looks words up with three fingers, may press
    /// links firmly and mean a click. Nil: never chosen, and macOS starts with force clicks on.
    public static func isOn(setting: Bool, system: Bool?) -> Bool {
        setting && system != false
    }

    /// What Settings says under "Force Touch to Peek" in place of what it does, while macOS has force clicks off: the
    /// switch does nothing then and didn't say why (#3123). Nil while they are on.
    public static func offNote(system: Bool?) -> String? {
        system == false ? L10n.tr("Set Look up to Force Click in macOS’ Trackpad settings to use this.") : nil
    }

    /// The link a force click peeks: `status` (what the page reports for the link under the pointer) where a Shift-click
    /// can open a Peek, with force clicks on (`enabled`, `isOn`). Nil with keys held, which already say what the click
    /// does, and in a Peek or a Little Window, where a Shift-click opens a new window.
    public static func link(_ status: String, modifiers: UInt, surface: LinkPreview.Surface, enabled: Bool) -> String? {
        let keys: KeyChord.Modifiers = [.shift, .control, .option, .command]
        guard KeyChord.Modifiers(rawValue: modifiers).isDisjoint(with: keys),
              LinkPreview.click(status, modifiers: KeyChord.Modifiers.shift.rawValue, surface: surface,
                                peekOnShiftClick: enabled) == .peek else { return nil }
        return status
    }
}
