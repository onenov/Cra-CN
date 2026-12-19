import SwiftUI

/// Chromium's default search engine, the one chrome://settings/searchEngines sets (Arc: Settings ▸
/// Profiles ▸ Default Search Engine, beside "Search Settings"): its built-in engines and whichever is
/// the default. The page adds, edits and removes the rest.
struct SearchEnginePicker: View {
    let store: SidebarStore
    /// The profile whose card this is (nil is Default): the pick is that profile's own, as in Arc (#1057).
    let profileID: UUID?
    @State private var engines: [ChromiumSearchEngine] = []
    @State private var selected = ""
    /// The profile's engine as it searches now, for Kagi's key button (#1284).
    @State private var current: ChromiumSearchEngine?

    var body: some View {
        HStack(spacing: 6) {
            // Not in Arc: Orion's key beside Kagi, for Kagi's private session link (#1284).
            if let current, KagiSessionLink.offers(current) {
                let token = KagiSessionLink.token(of: current)
                Button { askForKagiLink(token: token) } label: {
                    Image(systemName: token == nil ? "key" : "key.fill").font(.system(size: 12))
                }
                .buttonStyle(.borderless)
                .help(token.map { BrowserLocalization.format("Kagi private session link %1$@", KagiSessionLink.masked($0)) } ?? BrowserLocalization.text("Add a Kagi private session link…"))
                .accessibilityLabel("Kagi Private Session Link")
            }
            Picker("Search engine", selection: Binding(get: { selected }, set: pick)) {
                ForEach(engines, id: \.keyword) { Text($0.name).tag($0.keyword) }
            }
            .labelsHidden()
            .fixedSize()
        }
        .onAppear(perform: reload)
        .onChange(of: profileID) { reload() }
    }

    private func reload() {
        let path = store.profilePath(profile: profileID)
        let current = SearchEngines.shared.defaultEngine(profilePath: path, legacy: store.settings.searchEngine)
        // A profile that never loaded has no list of its own yet: Default's built-in engines are the same ones.
        var list = SearchEngines.shared.keywords(profilePath: path).filter(\.isBuiltIn)
        if list.isEmpty { list = SearchEngines.shared.keywords(profilePath: nil).filter(\.isBuiltIn) }
        engines = ChromiumSearchEngine.settingsChoices(builtIn: list, current: current)
        selected = current.keyword
        self.current = current
    }

    private func pick(_ keyword: String) {
        guard let engine = engines.first(where: { $0.keyword == keyword }) else { return }
        if let blocker = SearchEngines.shared.pick(engine, current: selected, profileID: profileID, store: store) {
            return askToTurnOff(blocker, for: engine)
        }
        selected = keyword
        reload()
    }

    /// An extension sets the profile's engine, so the pick needs it off, as Chrome's settings page offers (#1987).
    private func askToTurnOff(_ blocker: ExtensionStore.Entry, for engine: ChromiumSearchEngine) {
        // On Settings' window even while Cra isn't the active app, as when the menu was used through accessibility.
        guard let window = NSApp.windows.first(where: { $0.windowController is SettingsWindowController && $0.isVisible })
                ?? NSApp.keyWindow else { return }
        let shared = ExtensionStore.canShareData && ExtensionStore.shared.shares.isShared(blocker.extensionID)
        let alert = NSAlert()
        alert.messageText = BrowserLocalization.format("“%1$@” sets your search engine", String(blocker.name))
        let detail = shared
            ? "Turn it off in all profiles to search with %1$@. You can turn it on again in Extensions."
            : "Turn it off to search with %1$@. You can turn it on again in Extensions."
        alert.informativeText = BrowserLocalization.format(detail, engine.name)
        alert.addButton(withTitle: BrowserLocalization.text("Turn Off"))
        alert.addButton(withTitle: BrowserLocalization.text("Cancel"))
        alert.beginSheetModal(for: window) { response in
            if response == .alertFirstButtonReturn {
                SearchEngines.shared.turnOff(blocker, andPick: engine, profileID: profileID, store: store)
            }
            reload()
        }
    }

    /// The link from kagi.com ▸ Settings ▸ Account, in a field that doesn't show it, with Remove once one is set.
    private func askForKagiLink(token: String?) {
        guard let window = NSApp.keyWindow else { return }
        let alert = NSAlert()
        alert.messageText = BrowserLocalization.text("Kagi Private Session Link")
        alert.informativeText = BrowserLocalization.text("Paste the private session link from Kagi's Account settings. Searches from this profile, its incognito spaces included, then use your Kagi account without signing in. Anyone with the link can search as you.")
        let field = NSSecureTextField(frame: NSRect(x: 0, y: 0, width: 300, height: 22))
        field.placeholderString = token.map { BrowserLocalization.format("Set (%1$@)", KagiSessionLink.masked($0)) } ?? "https://kagi.com/search?token=…"
        alert.accessoryView = field
        alert.addButton(withTitle: BrowserLocalization.text("Save"))
        alert.addButton(withTitle: BrowserLocalization.text("Cancel"))
        if token != nil { alert.addButton(withTitle: BrowserLocalization.text("Remove")) }
        alert.window.initialFirstResponder = field
        alert.beginSheetModal(for: window) { response in
            switch response {
            case .alertFirstButtonReturn:
                guard let pasted = KagiSessionLink.token(in: field.stringValue) else {
                    let wrong = NSAlert()
                    wrong.messageText = BrowserLocalization.text("That isn't a Kagi session link")
                    wrong.informativeText = BrowserLocalization.text("Copy the private session link from kagi.com ▸ Settings ▸ Account and paste it whole.")
                    wrong.beginSheetModal(for: window)
                    return
                }
                SearchEngines.shared.setKagiToken(pasted, profileID: profileID, store: store)
            case .alertThirdButtonReturn:
                SearchEngines.shared.setKagiToken(nil, profileID: profileID, store: store)
            default: return
            }
            reload()
        }
    }
}
