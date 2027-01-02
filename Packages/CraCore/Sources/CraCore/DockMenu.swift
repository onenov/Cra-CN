import Foundation

/// The rows Cra adds to its Dock icon's menu, under the windows macOS lists itself, as Arc 1.178.2 builds it
/// (`addShowAndCloseLittleArcWindowToDockMenu`, GitHub #3328): New Window, New Incognito Window and, only while a Little
/// Arc window is open, Show and Close Little Arc Windows. macOS leaves Little Windows out of its own list, being panels.
public enum DockMenu {
    public enum Row: String, CaseIterable, Sendable {
        case newWindow, newIncognitoWindow, showLittleWindows, closeLittleWindows
    }

    /// `littleWindows`: how many Little Windows are open, minimized ones too. A Peek belongs to its browser window and
    /// one put away with its locked space stays out of sight, so neither counts.
    public static func rows(littleWindows: Int) -> [Row] {
        [.newWindow, .newIncognitoWindow] + (littleWindows > 0 ? [.showLittleWindows, .closeLittleWindows] : [])
    }

    /// The order Show Little Windows brings the `open` ones forward in, back to front; the last one takes the keyboard.
    /// Those on screen keep the order they had (`frontToBack`, other windows in it skipped). Minimized ones, which aren't
    /// in it, come over them: macOS lands a window on top as it leaves the Dock.
    public static func raiseOrder(open: [Int], frontToBack: [Int]) -> [Int] {
        let onScreen = frontToBack.filter(open.contains)
        return onScreen.reversed() + open.filter { !onScreen.contains($0) }
    }
}
