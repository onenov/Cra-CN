import Foundation

/// Looks up browser-owned interface strings in the app's selected language.
enum BrowserLocalization {
    static func text(_ english: String) -> String {
        Bundle.main.localizedString(forKey: english, value: english, table: nil)
    }

    static let locale = Locale(identifier: Bundle.main.preferredLocalizations.first ?? "en")

    static func downloadText(_ english: String) -> String {
        Bundle.main.localizedString(forKey: english, value: english, table: "Downloads")
    }

    static func languageName(_ code: String) -> String {
        switch code {
        case "zh-CN", "zh-TW", "", "und": return BrowserLocalization.text(PageTranslation.name(of: code))
        default: return locale.localizedString(forIdentifier: code) ?? PageTranslation.name(of: code)
        }
    }

    /// Numbered placeholders let each language order display values independently.
    static func format(_ english: String, _ values: String...) -> String {
        String(format: text(english), arguments: values)
    }
}
