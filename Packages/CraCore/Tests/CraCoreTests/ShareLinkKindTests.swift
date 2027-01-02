import CraCore
import Foundation
import Testing

/// The warning before a share link: sentences of its own for each kind, as a word put into
/// one sentence can't take its article and gender with it ("esta carpeta", "este grupo").
struct ShareLinkKindTests {
    @Test(.bug("https://github.com/crabrowser/cra/issues/3251"))
    func englishNamesTheKind() {
        let names: [ShareLinkKind: String] = [.folder: "Folder", .group: "Group", .splitView: "Split View", .easel: "Easel"]
        for kind in ShareLinkKind.allCases {
            let name = names[kind]!
            #expect(kind.question == "Send this \(name) to anyone, on any browser.")
            #expect(kind.message == "Anyone with this link can view your \(name). Viewers won’t receive future updates and this permalink cannot be deleted.")
            #expect(kind.copyButton == "Copy Link to \(name)")
        }
    }

    @Test(.bug("https://github.com/crabrowser/cra/issues/3251"))
    func eachKindHasSentencesOfItsOwn() {
        // The key of each text, given back marked: a text that isn't a whole key falls back and shows unmarked.
        let ends = ["Send this %@ to anyone, on any browser.",
                    "Anyone with this link can view your %@. Viewers won’t receive future updates and this permalink cannot be deleted.",
                    "Copy Link to %@"]
        let keys = ["Folder", "Group", "Split View", "Easel"].flatMap { name in ends.map { $0.replacingOccurrences(of: "%@", with: name) } }
        let whole = L10nCatalog(language: "es", strings: Dictionary(uniqueKeysWithValues: keys.map { ($0, "es: " + $0) }))
        L10n.using(whole) {
            for text in ShareLinkKind.allCases.flatMap({ [$0.question, $0.message, $0.copyButton] }) {
                #expect(text.hasPrefix("es: "), "\(text)")
            }
        }
    }

    @Test(.bug("https://github.com/crabrowser/cra/issues/3251"))
    func aLanguageWithTheOldSentencesKeepsThem() {
        let older = L10nCatalog(language: "fr", strings: [
            "Send this %@ to anyone, on any browser.": "Partagez ce contenu (%@).",
            "Anyone with this link can view your %@. Viewers won’t receive future updates and this permalink cannot be deleted.": "Contenu partagé (%@).",
            "Copy Link to %@": "Copier le lien (%@)",
            "Folder": "Dossier", "Group": "Groupe", "Split View": "Vue scindée", "Easel": "Easel"])
        let names: [ShareLinkKind: String] = [.folder: "Dossier", .group: "Groupe", .splitView: "Vue scindée", .easel: "Easel"]
        L10n.using(older) {
            for kind in ShareLinkKind.allCases {
                let name = names[kind]!
                #expect(kind.question == "Partagez ce contenu (\(name)).")
                #expect(kind.message == "Contenu partagé (\(name)).")
                #expect(kind.copyButton == "Copier le lien (\(name))")
            }
        }
    }
}
