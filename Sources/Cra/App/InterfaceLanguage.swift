import Foundation

/// The same per-app preference as System Settings → Language & Region → Applications.
enum InterfaceLanguage {
    static let system = ""
    private static let key = "AppleLanguages"

    static func selection(in defaults: UserDefaults = .standard, domain: String? = Bundle.main.bundleIdentifier) -> String {
        guard let domain else { return system }
        return (defaults.persistentDomain(forName: domain)?[key] as? [String])?.first ?? system
    }

    static func select(_ language: String, in defaults: UserDefaults = .standard) {
        if language == system {
            defaults.removeObject(forKey: key)
        } else {
            defaults.set([language], forKey: key)
        }
    }

    // Captured before Chromium starts so reopening Settings still offers a pending restart.
    static let selectionAtLaunch = selection()

    static var preferredLanguages: [String] {
        selectionAtLaunch.isEmpty ? Locale.preferredLanguages : [selectionAtLaunch]
    }

    static func packs(in bundle: Bundle = .main) -> [String] {
        guard let folder = bundle.resourceURL?.appendingPathComponent("l10n"),
              let list = try? String(contentsOf: folder.appendingPathComponent("shipped.txt"), encoding: .utf8)
        else { return ["en"] }
        let available = Set(L10nLaunch.available(in: folder))
        let shipped = L10nLanguage.shipped(fromList: list, platform: "mac")
        return ["en"] + shipped.filter { available.contains($0) }.sorted()
    }

    static func name(_ language: String) -> String {
        let locale = Locale(identifier: language)
        return locale.localizedString(forIdentifier: language)?.capitalized(with: locale) ?? language
    }
}
