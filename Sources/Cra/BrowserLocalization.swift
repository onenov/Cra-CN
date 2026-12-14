import Foundation
import CraCore

/// Looks up browser-owned interface strings in the app's selected language.
enum BrowserLocalization {
    static func text(_ english: String) -> String {
        Bundle.main.localizedString(forKey: english, value: english, table: nil)
    }

    static let locale = Locale(identifier: Bundle.main.preferredLocalizations.first ?? "en")

    static func spaceFaceTip(agents: [String], tabs: Int, space: String) -> String {
        let key = space.isEmpty ? "%1$@ — active tabs: %2$@" : "%1$@ — active tabs in %3$@: %2$@"
        let template = text(key)
        guard template != key else { return MCPAgentPresence.spaceFaceTip(agents: agents, tabs: tabs, space: space) }
        let names = Array(Set(agents.filter { !$0.isEmpty })).sorted()
        let formatter = ListFormatter()
        formatter.locale = locale
        let who = names.isEmpty ? text("Agent") : (formatter.string(from: names) ?? names.joined(separator: ", "))
        return String(format: template, who, String(tabs), space)
    }

    static func stackTitle(_ titles: [String]) -> String? {
        guard SidebarDragGap.folds(titles.count), let first = titles.first else {
            return SidebarDragGap.stackTitle(titles)
        }
        return format("%1$@ and %2$@ more", first, String(titles.count - 1))
    }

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
