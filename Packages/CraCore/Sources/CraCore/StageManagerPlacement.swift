import CoreGraphics

/// With Stage Manager on, AppKit places every window as it orders it in: moved clear of the strip of recent apps, and
/// narrower when it doesn't fit beside it (a 1728 pt window became 1510 pt on macOS 27, 30 Dec 2026). A window that comes
/// back lost the size and place it was left at that way, and Cra saved the smaller size (#3106). A frame set once the
/// window is in stays.
public enum StageManagerPlacement {
    /// The frame to set again on a browser window AppKit just ordered in, nil to leave it as it is.
    /// - Parameters:
    ///   - asked: its frame before the order.
    ///   - got: its frame after it.
    ///   - comesBack: it was open before, in an earlier launch or closed in this one. A new window goes where macOS puts it.
    ///   - fullScreen: in macOS full screen or on its way there, where the frame is macOS's.
    public static func frameToKeep(asked: CGRect, got: CGRect, wasOnScreen: Bool, comesBack: Bool, fullScreen: Bool,
                                   stageManagerOn: @autoclosure () -> Bool) -> CGRect? {
        guard asked != got, !wasOnScreen, comesBack, !fullScreen, stageManagerOn() else { return nil }
        return asked
    }
}
