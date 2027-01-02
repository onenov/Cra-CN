import Foundation

/// Which sound and video a page may start by itself on the iPhone. As in Safari: one that makes no sound (muted, or
/// without a sound track) starts at once, and one that does waits for a tap. Sites count on that: X asks its muted
/// video to play and shows a spinner until it does, which was for good while every video waited (#3307).
public enum MobilePageMedia {
    public static func waitsForTap(makesSound: Bool) -> Bool { makesSound }
}
