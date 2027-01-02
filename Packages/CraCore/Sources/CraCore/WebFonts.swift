import Foundation

/// The fonts and text sizes on chrome://settings/fonts, which a profile shares with its tab containers (GitHub Discussion
/// #1749; Victor, 1 Jan 2027). Chromium keeps them per folder, and a container is a folder of its own, so a font picked in
/// one stayed there. A profile and its containers have one set now: a container takes its profile's, and a change made on
/// the page while it is open in a container goes to the profile, and from there to the others.
public enum WebFonts {
    /// What the page sets, in its order.
    public static let prefs = [
        "webkit.webprefs.default_font_size", "webkit.webprefs.minimum_font_size",
        "webkit.webprefs.fonts.standard.Zyyy", "webkit.webprefs.fonts.serif.Zyyy", "webkit.webprefs.fonts.sansserif.Zyyy",
        "webkit.webprefs.fonts.fixed.Zyyy", "webkit.webprefs.default_fixed_font_size", "webkit.webprefs.fonts.math.Zyyy",
    ]

    /// Values by pref, each as JSON. A missing one is Chromium's default.
    public typealias Values = [String: String]

    /// One value as JSON written one way, so Chromium's own text and a Preferences file's compare equal; nil when it is
    /// neither a font's name nor a size.
    public static func normalized(json: String) -> String? {
        (try? JSONSerialization.jsonObject(with: Data(json.utf8), options: .fragmentsAllowed)).flatMap(text)
    }

    /// What a folder's Preferences file holds, for a profile no page has loaded since launch.
    public static func values(preferencesFile data: Data) -> Values {
        guard let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { return [:] }
        var found: Values = [:]
        for pref in prefs {
            var node: Any? = root
            for key in pref.split(separator: ".") { node = (node as? [String: Any])?[String(key)] }
            if let node, let json = text(node) { found[pref] = json }
        }
        return found
    }

    /// The same file with `values` written into it, everything else as it was: an edit for a profile no page has loaded.
    /// nil when it isn't a Preferences file.
    public static func writing(_ values: Values, toPreferencesFile data: Data) -> Data? {
        guard var root = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { return nil }
        for (pref, json) in values where prefs.contains(pref) {
            guard let value = try? JSONSerialization.jsonObject(with: Data(json.utf8), options: .fragmentsAllowed) else { continue }
            root = setting(value, at: pref.split(separator: ".").map(String.init)[...], in: root)
        }
        return try? JSONSerialization.data(withJSONObject: root, options: [.withoutEscapingSlashes])
    }

    private static func setting(_ value: Any, at path: ArraySlice<String>, in dictionary: [String: Any]) -> [String: Any] {
        guard let key = path.first else { return dictionary }
        var changed = dictionary
        let rest = path.dropFirst()
        changed[key] = rest.isEmpty ? value : setting(value, at: rest, in: dictionary[key] as? [String: Any] ?? [:])
        return changed
    }

    private static func text(_ value: Any) -> String? {
        guard value is String || value is NSNumber,
              let data = try? JSONSerialization.data(withJSONObject: value, options: [.fragmentsAllowed, .withoutEscapingSlashes]) else { return nil }
        return String(data: data, encoding: .utf8)
    }

    /// Both sides as they were after the last pass.
    public struct Seen: Equatable, Sendable {
        public var profile: Values
        public var container: Values

        public init(profile: Values, container: Values) {
            self.profile = profile
            self.container = container
        }
    }

    public struct Changes: Equatable, Sendable {
        /// Written to the container; `containerResets` go back to Chromium's default there, as the profile never set them.
        public var container: Values = [:]
        public var containerResets: [String] = []
        public var profile: Values = [:]

        public init() {}
        public var isEmpty: Bool { container.isEmpty && containerResets.isEmpty && profile.isEmpty }
    }

    /// What to write so the two agree. `last` is nil the first time a container is looked at in a run: the profile's
    /// choice counts then. After that the side that changed wins, and the profile when both did.
    public static func changes(profile: Values, container: Values, last: Seen?) -> Changes {
        var changes = Changes()
        for pref in prefs where profile[pref] != container[pref] {
            if let last, profile[pref] == last.profile[pref] {
                if let edited = container[pref], edited != last.container[pref] { changes.profile[pref] = edited }
            } else if let wanted = profile[pref] {
                changes.container[pref] = wanted
            } else {
                changes.containerResets.append(pref)
            }
        }
        return changes
    }
}
