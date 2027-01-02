import Foundation

/// A tab's own icon from Change Icon… (GitHub #640). Arc 1.17x opens the same Emoji | Icon picker over a
/// favorite (and a tab's row) as over a space (checked live 20 Nov 2026, offline Arc, a favorite's menu).
/// Cra keeps its picture choice in that picker too. Whatever is picked is drawn into a picture kept in the
/// favicon cache under a key of its own (`TabData.customIconKey`), so every place that shows a tab's icon
/// shows it.
public enum TabCustomIcon {
    /// The cache keys' prefixes: an emoji, a symbol, a picture (and an older custom icon).
    public static let emojiPrefix = "custom-emoji-"
    public static let symbolPrefix = "custom-symbol-"
    public static let imagePrefix = "custom-"

    /// Whether a custom icon turns light on a dark space, as a site's dark glyph does, whatever its pixels are: only a
    /// picked symbol, which is drawn in black.
    public static func followsTheme(key: String) -> Bool { key.hasPrefix(symbolPrefix) }

    /// The same with the pixels at hand: a picture the user chose turns too when it is of one colour (SpaceIconTint), as a
    /// split's and a space's does. An emoji, and a picture of several colours, keep their own.
    public static func followsTheme(key: String, isOneColor: @autoclosure () -> Bool) -> Bool {
        followsTheme(key: key) || (isPicture(key: key) && isOneColor())
    }

    /// Whether `key` is a picture's the user chose, neither an emoji's nor a symbol's.
    public static func isPicture(key: String) -> Bool {
        key.hasPrefix(imagePrefix) && !key.hasPrefix(emojiPrefix) && !key.hasPrefix(symbolPrefix)
    }
}
