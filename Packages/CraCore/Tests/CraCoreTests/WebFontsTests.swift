import CraCore
import Foundation
import Testing

/// chrome://settings/fonts in a profile and its tab containers (GitHub Discussion #1749).
struct WebFontsTests {
    private let size = "webkit.webprefs.default_font_size", standard = "webkit.webprefs.fonts.standard.Zyyy"

    @Test(.bug("https://github.com/crabrowser/cra/issues/3311"))
    func theFirstLookGivesAContainerItsProfilesFonts() {
        let c = WebFonts.changes(profile: [size: "20", standard: "\"Georgia\""], container: [size: "16", standard: "\"Georgia\""], last: nil)
        #expect(c.container == [size: "20"])
        #expect(c.profile.isEmpty && c.containerResets.isEmpty)
    }

    /// The report: a font picked on the page while it is open in a container.
    @Test(.bug("https://github.com/crabrowser/cra/issues/3311"))
    func anEditInAContainerGoesToTheProfile() {
        let last = WebFonts.Seen(profile: [size: "16"], container: [size: "16"])
        let c = WebFonts.changes(profile: [size: "16"], container: [size: "22"], last: last)
        #expect(c.profile == [size: "22"])
        #expect(c.container.isEmpty && c.containerResets.isEmpty)
    }

    @Test(.bug("https://github.com/crabrowser/cra/issues/3311"))
    func anEditInTheProfileGoesToTheContainerAndWinsWhenBothChanged() {
        let last = WebFonts.Seen(profile: [size: "16"], container: [size: "16"])
        #expect(WebFonts.changes(profile: [size: "20"], container: [size: "16"], last: last).container == [size: "20"])
        let both = WebFonts.changes(profile: [size: "20"], container: [size: "22"], last: last)
        #expect(both.container == [size: "20"] && both.profile.isEmpty)
    }

    @Test(.bug("https://github.com/crabrowser/cra/issues/3311"))
    func nothingIsWrittenWhileNothingChanged() {
        #expect(WebFonts.changes(profile: [size: "16"], container: [size: "16"], last: nil).isEmpty)
        // A value Chromium refused, or its default beside a profile file that never set it, isn't written again each minute.
        let last = WebFonts.Seen(profile: [:], container: [size: "16"])
        #expect(WebFonts.changes(profile: [:], container: [size: "16"], last: last).isEmpty)
    }

    /// A profile no page has loaded is read from its file, which leaves out what was never set.
    @Test(.bug("https://github.com/crabrowser/cra/issues/3311"))
    func aFontTheProfileNeverSetGoesBackToChromiumsDefault() {
        let c = WebFonts.changes(profile: [:], container: [size: "22"], last: nil)
        #expect(c.containerResets == [size])
        #expect(c.container.isEmpty && c.profile.isEmpty)
    }

    @Test(.bug("https://github.com/crabrowser/cra/issues/3311"))
    func aProfileNotLoadedIsReadFromItsPreferencesFile() {
        let file = Data(#"{"webkit":{"webprefs":{"default_font_size":20,"fonts":{"standard":{"Zyyy":"A/B Ünï","Arab":"Geeza"}}}}}"#.utf8)
        #expect(WebFonts.values(preferencesFile: file) == [size: "20", standard: "\"A/B Ünï\""])
        #expect(WebFonts.values(preferencesFile: Data("{".utf8)).isEmpty)
        #expect(WebFonts.values(preferencesFile: Data(#"{"webkit":3}"#.utf8)).isEmpty)
    }

    /// A font picked in a container while its profile hasn't loaded is in the profile's file, so a relaunch keeps it.
    @Test(.bug("https://github.com/crabrowser/cra/issues/3311"))
    func anEditForAProfileNotLoadedIsWrittenToItsFile() throws {
        let file = Data(#"{"homepage":"https://a.b/c","webkit":{"webprefs":{"default_font_size":20,"fonts":{"standard":{"Arab":"Geeza"}}}}}"#.utf8)
        let edits = [size: "22", standard: "\"Ünï\"", "homepage": "\"no\""]
        let written = try #require(WebFonts.writing(edits, toPreferencesFile: file))
        #expect(WebFonts.values(preferencesFile: written) == [size: "22", standard: "\"Ünï\""])
        let root = try #require(try JSONSerialization.jsonObject(with: written) as? [String: Any])
        #expect(root["homepage"] as? String == "https://a.b/c")
        let webprefs = (root["webkit"] as? [String: Any])?["webprefs"] as? [String: Any]
        #expect(((webprefs?["fonts"] as? [String: Any])?["standard"] as? [String: Any])?["Arab"] as? String == "Geeza")
        let fresh = try #require(WebFonts.writing([size: "22"], toPreferencesFile: Data("{}".utf8)))
        #expect(WebFonts.values(preferencesFile: fresh) == [size: "22"])
        #expect(WebFonts.writing([size: "22"], toPreferencesFile: Data("{".utf8)) == nil)
    }

    /// Chromium's JSON and a file's are the same text once normalized, so they never look like an edit.
    @Test(.bug("https://github.com/crabrowser/cra/issues/3311"))
    func chromiumsJSONComparesWithAFiles() {
        #expect(WebFonts.normalized(json: #""A\/B \u00dcn\u00ef""#) == "\"A/B Ünï\"")
        #expect(WebFonts.normalized(json: "20") == "20")
        #expect(WebFonts.normalized(json: "") == nil)
        #expect(WebFonts.normalized(json: "[1]") == nil)
    }
}
