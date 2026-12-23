import CraCore
import Testing

struct AppMenuTests {
    @Test func settingsAndBrowserControlsRemainWithoutReferral() {
        #expect(AppMenu.sections[0] == ["settings", "setDefaultBrowser", "clearBrowsingData"])
        #expect(!AppMenu.sections.joined().contains("shareCra"))
    }

    @Test func importAndUpdatesKeepTheirSection() {
        #expect(AppMenu.sections.count == 2)
        #expect(AppMenu.sections[1].first == "importData")
        #expect(AppMenu.sections[1].last == "checkForUpdates")
    }
}

/// Services ▸ ends the import-and-updates section, under Check for Updates…, as in Arc 1.178.2's app menu (read over
/// Accessibility). The app registers it as AppKit's Services menu (scenario services-menu).
struct AppMenuServicesTests {
    @Test(.bug("https://github.com/crabrowser/cra/issues/2205"))
    func servicesEndsTheUpdatesSection() {
        #expect(AppMenu.sections[AppMenu.servicesAfterSection].last == "checkForUpdates")
        #expect(AppMenu.servicesTitle == "Services")
    }
}
