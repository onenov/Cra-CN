import CraCEF
import SwiftUI

/// Settings ▸ Advanced: Dia's Advanced pane (Automatically update, Address Bar routing, When
/// quitting) plus Arc's Advanced switches (sound effects, theme data, window dragging, Boosts)
/// and Cra's own (page engine, import and export, local agents). None of them changes how Cra
/// looks, so each is a plain row (name, what it does, control); About closes the pane.
struct AdvancedPane: View {
    let actions: SettingsActions
    private static let version = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "dev"
    @Environment(SidebarStore.self) private var store

    var body: some View {
        @Bindable var store = store
        @Bindable var updater = SoftwareUpdater.shared
        let newLittleWindow = KeyBindingRegistry.shared.action("newLittleWindow")?.primary?.display ?? "⌥⌘N"
        SettingsCardPane {
            // Arc's Advanced (Arc 1.172.2, GitHub #372): three cards of switches on coloured tiles, then buttons.
            // Its Shared Quotes switch isn't in Cra (the links it makes are arc.net's).
            SettingsCard {
                SettingsTileRow(BrowserLocalization.text("Play Cra sound effects"), symbol: "speaker.wave.2.fill", tile: .blue, isOn: $store.settings.soundEffects)
                SettingsCardDivider()
                SettingsTileRow(BrowserLocalization.text("Haptic feedback when reordering tabs"), symbol: "hand.tap.fill", tile: .blue, isOn: $store.settings.hapticFeedbackOnReorder)
                SettingsCardDivider()
                // GitHub #1003, not in Arc: off, a sideways swipe over the sidebar (a Magic Mouse's drift) switches nothing.
                SettingsTileRow(BrowserLocalization.text("Swipe between spaces in the sidebar"), symbol: "hand.draw.fill", tile: .blue, isOn: $store.settings.swipeBetweenSpaces)
            }
            SettingsCard {
                SettingsTileRow(BrowserLocalization.text("When opening Cra, restore windows from previous session"), symbol: "macwindow", tile: .green, isOn: $store.settings.restoreWindows)
                SettingsCardDivider()
                SettingsTileRow(BrowserLocalization.text("Allow window dragging from the top of webpages"), symbol: "rectangle.topthird.inset.filled", tile: .green, isOn: $store.settings.pageTopWindowDrag)
                SettingsCardDivider()
                SettingsTileRow(BrowserLocalization.text("Show full URL when Toolbar is enabled"), symbol: "ellipsis.rectangle", tile: .red, isOn: $store.settings.toolbarShowsFullURL)
            }
            .padding(.top, 9)
            SettingsCard {
                SettingsTileRow(BrowserLocalization.text("Enable Picture in Picture when you leave a video tab"), symbol: "play.square", tile: .purple, isOn: $store.settings.autoPictureInPicture)
                // GitHub #1044, not in Arc: the video follows you to another space too.
                if store.settings.autoPictureInPicture {
                    SettingsCardDivider()
                    SettingsTileRow(BrowserLocalization.text("Also when you switch to another space"), symbol: "square.stack", tile: .purple,
                                    isOn: $store.settings.autoPictureInPictureOnSpaceSwitch)
                }
                SettingsCardDivider()
                SettingsTileRow(BrowserLocalization.text("Allow websites to get your theme data"), symbol: "paintpalette.fill", tile: .purple, isOn: $store.settings.shareThemeWithWebsites)
                SettingsCardDivider()
                SettingsTileRow(BrowserLocalization.text("Enable Boosts on websites you visit"), symbol: "paintbrush.fill", tile: .purple, isOn: $store.settings.boostsEnabled)
            }
            .padding(.top, 9)
            HStack(spacing: 16) {
                Button(BrowserLocalization.text("More Settings…")) { actions.openURL("chrome://settings") }
                ResetTranslatedSitesButton(reset: actions.resetTranslatedSitePrompts)
                Spacer(minLength: 0)
            }
            .padding(.top, 14)

            SettingsHeader(BrowserLocalization.text("Cra")).padding(.top, 20)
            SettingsFeatureCard {
                // The switch is Arc's General ▸ "Automatically update my Arc".
                SettingsPlainRow(BrowserLocalization.text("Updates"),
                                 detail: BrowserLocalization.text("Cra downloads new versions in the background and installs them the next time it opens (General)."),
                                 trailing: { EmptyView() }) {
                    HStack(spacing: 8) {
                        Button(BrowserLocalization.text("Check for Updates…")) { updater.checkForUpdates(nil) }
                            .disabled(!updater.isAvailable)
                        Text(updater.lastCheckSummary).foregroundStyle(.secondary)
                    }
                }
                SettingsCardDivider()
                // GitHub #476, not in Arc: a version that breaks something stays on New until it's fixed.
                SettingsPlainRow(BrowserLocalization.text("Update channel"),
                                 detail: BrowserLocalization.text("New gets each version of Cra the day it comes out. Stable gets a version once it has held up on New."),
                                 trailing: {
                                     Picker(BrowserLocalization.text("Update channel"), selection: $updater.channel) {
                                         ForEach(UpdateChannel.allCases, id: \.self) { Text($0 == .stable ? BrowserLocalization.text("Stable channel") : BrowserLocalization.text("New channel")).tag($0) }
                                     }
                                     .labelsHidden().fixedSize()
                                     .disabled(!updater.isAvailable)
                                 }) {
                    // Sparkle never installs an older version: going back to Stable now is a download.
                    if let stable = updater.olderStable, let diskImage = stable.diskImageURL {
                        VStack(alignment: .leading, spacing: 6) {
                            Text(BrowserLocalization.format("Stable is Cra %1$@. This Mac stays on Cra %2$@ until Stable passes it, or you can install Stable now.", "\(stable.version)", "\(Self.version)"))
                                .foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                            Button(BrowserLocalization.format("Download Cra %1$@", "\(stable.version)")) { actions.openURL(diskImage) }
                        }
                    }
                }
                .onAppear { updater.lookUpStable() }
                SettingsCardDivider()
                SettingsToggleRow(BrowserLocalization.text("Chrome engine for pages"),
                                  detail: BrowserLocalization.text("Pages run on Chromium, with Chrome extensions and Chrome DevTools. Takes effect when Cra restarts."),
                                  isOn: $store.settings.chromeEngine)
            }

            // The search engine and its suggestions are in Profiles, where Arc has them.
            SettingsHeader(BrowserLocalization.text("Command bar")).padding(.top, 20)
            SettingsFeatureCard {
                // GitHub #457, not in Arc: Arc's bar stays neutral, with the site in the pill and a short wash.
                SettingsSwitchRow(BrowserLocalization.text("Fill the command bar with the site’s color"),
                                  detail: BrowserLocalization.text("When Tab starts a search on a site, like YouTube or GitHub, the command bar takes that site’s color until you leave the search."),
                                  isOn: $store.settings.commandBarSiteColor) { SettingsArt.commandBarSiteColor }
                SettingsCardDivider()
                // GitHub #307, not in Arc: ⌘T finds tabs in the window's space only.
                SettingsToggleRow(BrowserLocalization.text("Only this space’s tabs"),
                                  detail: BrowserLocalization.text("The command bar finds open tabs in the space you’re in, not in all your spaces."),
                                  isOn: $store.settings.commandBarCurrentSpaceOnly)
                    .settingsTextColumn()
            }

            SettingsHeader(BrowserLocalization.text("Opening and quitting")).padding(.top, 20)
            SettingsFeatureCard {
                // Not in Arc (X DM 7 Nov 2026): Arc opens on the tab in use last.
                SettingsToggleRow(BrowserLocalization.text("Start on a new tab"),
                                  detail: BrowserLocalization.text("When Cra opens, it starts on a new tab instead of the tab you used last."),
                                  isOn: $store.settings.startOnNewTab)
                SettingsCardDivider()
                // GitHub #231, not in Arc: ⌘Q puts Cra in the menu bar instead of quitting.
                SettingsToggleRow(BrowserLocalization.text("Keep Cra in the menu bar"),
                                  detail: BrowserLocalization.format("⌘Q closes Cra’s windows and pages but leaves it running in the menu bar, so %1$@ opens a Little Window at once. Quit it from the menu bar.", "\(newLittleWindow)"),
                                  isOn: $store.settings.keepInMenuBar)
            }

            SettingsHeader(BrowserLocalization.text("Your data")).padding(.top, 20)
            SettingsFeatureCard {
                SettingsPlainRow(BrowserLocalization.text("Import from another browser"),
                                   detail: importDetail,
                                   trailing: { Button(BrowserLocalization.text("Import…")) { actions.importData() } })
                SettingsCardDivider()
                SettingsPlainRow(BrowserLocalization.text("Export spaces and pinned tabs"),
                                   detail: BrowserLocalization.text("Save every space’s favorites, pinned tabs and folders as a bookmarks file that Chrome, Safari, Firefox and other browsers can import."),
                                   trailing: { Button(BrowserLocalization.text("Export…")) { SidebarExport.run(store, in: NSApp.keyWindow) } })
            }

            SettingsHeader(BrowserLocalization.text("Agents")).padding(.top, 20)
            SettingsFeatureCard {
                SettingsToggleRow(BrowserLocalization.text("Allow local agents to control Cra"),
                                  detail: BrowserLocalization.text("AI agents on this Mac can read pages and act using your signed-in sessions, through MCP."),
                                  isOn: Binding(get: { MCPServer.shared.enabled }, set: { MCPServer.shared.setEnabled($0) })) {
                    Text(BrowserLocalization.text(MCPServer.shared.status))
                    if MCPServer.shared.enabled {
                        Text(BrowserLocalization.format("Last tool: %1$@", "\(MCPServer.shared.lastTool.isEmpty ? "None" : MCPServer.shared.lastTool)"))
                            .foregroundStyle(.secondary)
                    }
                }
                if MCPServer.shared.enabled {
                    SettingsCardDivider()
                    MCPAgentTiles()
                    SettingsCardDivider()
                    SettingsCardRow {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(BrowserLocalization.text("Let agents run JavaScript in pages")).font(.system(size: 13))
                            Text("A script can read anything a page holds, including passwords Cra fills in.")
                                .font(.system(size: 11)).foregroundStyle(.secondary)
                        }
                    } trailing: {
                        Toggle(BrowserLocalization.text("Let agents run JavaScript in pages"), isOn: Binding(
                            get: { MCPServer.shared.allowsScripts }, set: { MCPServer.shared.allowsScripts = $0 }))
                            .toggleStyle(.arcSwitch).labelsHidden()
                    }
                    SettingsCardDivider()
                    SettingsCardRow {
                        Text(BrowserLocalization.text("Let agents read your history")).font(.system(size: 13))
                    } trailing: {
                        Toggle(BrowserLocalization.text("Let agents read your history"), isOn: Binding(
                            get: { MCPServer.shared.allowsHistory }, set: { MCPServer.shared.allowsHistory = $0 }))
                            .toggleStyle(.arcSwitch).labelsHidden()
                    }
                    SettingsCardDivider()
                    // Discussion #862: agents think for seconds between steps.
                    SettingsCardRow {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(BrowserLocalization.text("Keep an agent on screen for")).font(.system(size: 13))
                            Text(BrowserLocalization.text("How long the agent’s pill, cursor and face stay after its last step, so they don’t come and go while it thinks."))
                                .font(.system(size: 11)).foregroundStyle(.secondary)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                    } trailing: {
                        Picker(BrowserLocalization.text("Keep an agent on screen for"), selection: Binding(
                            get: { MCPServer.shared.linger }, set: { MCPServer.shared.linger = $0 })) {
                            ForEach(MCPAgentPresence.Linger.allCases, id: \.self) { Text(BrowserLocalization.text($0.title)).tag($0) }
                        }
                        .labelsHidden().fixedSize()
                    }
                    ForEach(MCPServer.shared.agents) { agent in
                        SettingsCardDivider()
                        SettingsCardRow {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(agent.via.isEmpty ? agent.name : BrowserLocalization.format("%1$@ in %2$@", "\(agent.name)", "\(agent.via)")).font(.system(size: 13))
                                Text(agent.allowed ? BrowserLocalization.text("Allowed") : BrowserLocalization.text("Not allowed")).font(.system(size: 11)).foregroundStyle(.secondary)
                            }
                        } trailing: {
                            Button("Forget") { MCPServer.shared.forget(agent) }
                        }
                    }
                }
            }

            SettingsHeader(BrowserLocalization.text("About")).padding(.top, 20)
            SettingsFeatureCard {
                HStack(spacing: 14) {
                    BrandMark(size: 48)
                    VStack(alignment: .leading, spacing: 3) {
                        // A click copies the version with its build and engine, for a bug report (GitHub #461).
                        Button(action: actions.copyVersion) {
                            Text(BrowserLocalization.format("Cra %1$@", "\(Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "dev")"))
                                .font(.system(size: 14, weight: .semibold))
                        }
                        .buttonStyle(.plain)
                        .help(BrowserLocalization.text("Copy the Cra version"))
                        .editorPointer(.link)
                        Text(EngineVersion.label(chromium: CraCEFRuntime.chromiumVersion(), cef: CraCEFRuntime.cefVersion()))
                            .font(.system(size: 12)).foregroundStyle(.secondary)
                        Text(AppPaths.supportDir.path).font(.system(size: 11)).foregroundStyle(.secondary)
                            .textSelection(.enabled)
                    }
                    Spacer(minLength: 0)
                }
                .padding(14)
            }
        }
    }

    private var importDetail: String {
        let names = ImportSource.allCases.filter { !$0.kind.takesExportedFile && $0.isAvailable }.map(\.name)
        return names.isEmpty
            ? BrowserLocalization.text("Bring bookmarks, open tabs, passwords and sign-ins over from Safari.")
            : BrowserLocalization.format("Bring spaces, tabs, folders, favorites, passwords, sign-ins and extensions over from %1$@, Safari and more.", "\(names.joined(separator: ", "))")
    }
}

/// Chromium's default search engine, the one chrome://settings/searchEngines sets (Arc: Settings ▸
/// Profiles ▸ Default Search Engine, beside "Search Settings"): its built-in engines and whichever is
/// the default. The page adds, edits and removes the rest.
struct SearchEnginePicker: View {
    let store: SidebarStore
    @State private var engines: [ChromiumSearchEngine] = []
    @State private var selected = ""

    var body: some View {
        Picker(BrowserLocalization.text("Search engine"), selection: Binding(get: { selected }, set: pick)) {
            ForEach(engines, id: \.keyword) { Text($0.name).tag($0.keyword) }
        }
        .labelsHidden()
        .fixedSize()
        .onAppear(perform: reload)
    }

    private func reload() {
        let current = SearchEngines.shared.defaultEngine(profilePath: nil, legacy: store.settings.searchEngine)
        var list = SearchEngines.shared.keywords(profilePath: nil).filter(\.isBuiltIn)
        if !list.contains(where: { $0.keyword == current.keyword }) { list.insert(current, at: 0) }
        engines = list
        selected = current.keyword
    }

    private func pick(_ keyword: String) {
        guard let engine = engines.first(where: { $0.keyword == keyword }) else { return }
        SearchEngines.shared.setDefault(engine, store: store)
        selected = keyword
    }
}

/// Arc's "Reset Translated-site Prompts", which says nothing when it is done: the label turns to "Done"
/// for two seconds instead.
private struct ResetTranslatedSitesButton: View {
    let reset: () -> Void
    @State private var done = false

    var body: some View {
        Button(done ? BrowserLocalization.text("Done") : BrowserLocalization.text("Reset Translated-site Prompts")) {
            reset()
            done = true
            Task { try? await Task.sleep(for: .seconds(2)); done = false }
        }
        .disabled(done)
    }
}
