import SwiftUI

/// Arc's General tab, then what Cra adds. Arc's has four rows in two cards (Arc 1.172.2): "Automatically update my
/// Arc", "Warn before quitting", "Previews" with Previews Settings…, and a line sending the search engine, Auto-Archive
/// and downloads to Profile Settings…. After them come System integration (Dia asks for these in onboarding: default
/// browser, Dock, login), the Web engine (Chromium or WebKit, not in Arc) and the Tabs cards, which Arc has no tab for. Sync is the first tab and App Icon the Icon tab.
struct GeneralPane: View {
    let nav: SettingsNavigation
    @Environment(SidebarStore.self) private var store
    @State private var language = InterfaceLanguage.selection()
    @State private var showsPreviews = false
    @State private var webEngine = PageEngines.defaultEngine
    private let system = SystemIntegration.shared

    var body: some View {
        @Bindable var store = store
        @Bindable var updater = SoftwareUpdater.shared
        SettingsCardPane {
            SettingsCard {
                SettingsCardRow {
                    Text("App language").font(.system(size: 13))
                } trailing: {
                    Picker("App language", selection: Binding(get: { language }, set: { selected in
                        InterfaceLanguage.select(selected)
                        language = selected
                    })) {
                        Text("Follow System").tag(InterfaceLanguage.system)
                        ForEach(languageOptions, id: \.self) { code in
                            Text(verbatim: InterfaceLanguage.name(code)).tag(code)
                        }
                    }
                    .labelsHidden().fixedSize()
                }
                if language != InterfaceLanguage.selectionAtLaunch {
                    SettingsCardRow {
                        Text("Restart Cra to apply the change.").font(.system(size: 11)).foregroundStyle(.secondary)
                    } trailing: {
                        Button("Restart Cra") {
                            DispatchQueue.main.async {
                                guard let app = NSApp.delegate as? AppDelegate else { return }
                                if DownloadHistory.shared.hasRunningDownloads && !app.confirmQuitCancellingDownloads() { return }
                                app.relaunch()
                            }
                        }
                    }
                }
                SettingsCardDivider()
                SettingsCardRow {
                    Text("Automatically update Cra").font(.system(size: 13))
                } trailing: {
                    Toggle("Automatically update Cra", isOn: $updater.automaticallyUpdates)
                        .toggleStyle(.arcSwitch).labelsHidden()
                        .disabled(!updater.isAvailable).opacity(updater.isAvailable ? 1 : 0.5)
                }
                SettingsCardDivider()
                SettingsCardRow {
                    Text("Warn before quitting").font(.system(size: 13))
                        .help(store.settings.keepInMenuBar ? BrowserLocalization.text("⌘Q doesn’t quit Cra while it stays in the menu bar (Advanced).") : BrowserLocalization.text("⌘Q asks “Quit Cra?” first."))
                } trailing: {
                    Toggle("Warn before quitting", isOn: $store.settings.warnBeforeQuitting)
                        .toggleStyle(.arcSwitch).labelsHidden()
                        .disabled(store.settings.keepInMenuBar).opacity(store.settings.keepInMenuBar ? 0.5 : 1)
                }
            }
            SettingsCard {
                SettingsCardRow {
                    Text("Previews").font(.system(size: 13))
                } trailing: {
                    Button("Previews Settings…") { showsPreviews = true }
                }
                SettingsCardDivider()
                SettingsCardRow {
                    Text("Manage your default search engine, Auto-Archive, and downloads in Profile Settings.")
                        .font(.system(size: 13)).fixedSize(horizontal: false, vertical: true)
                } trailing: {
                    Button("Profile Settings…") { nav.show(.profiles) }
                }
            }
            .padding(.top, 9)

            SettingsHeader(BrowserLocalization.text("System")).padding(.top, 20)
            SettingsFeatureCard {
                SettingsPlainRow(BrowserLocalization.text("Default browser"),
                                   detail: system.isDefaultBrowser
                                       ? BrowserLocalization.text("Links you click in other apps open in Cra.")
                                       : BrowserLocalization.format("Links you click in other apps open in %1$@. Cra works best as your default browser.", "\(system.defaultBrowserName ?? "another browser")"),
                                   trailing: {
                    if system.isDefaultBrowser {
                        Label("Default", systemImage: "checkmark.circle.fill").font(.system(size: 13)).foregroundStyle(.secondary)
                    } else {
                        Button(system.isPromptingDefault ? BrowserLocalization.text("Confirm in the Dialog…") : BrowserLocalization.text("Make Default")) {
                            Task { await system.makeDefaultBrowser() }
                        }
                        .disabled(system.isPromptingDefault)
                    }
                })
                SettingsCardDivider()
                SettingsPlainRow(BrowserLocalization.text("Dock"),
                                   detail: system.isInDock ? BrowserLocalization.text("Cra is in the Dock.") : BrowserLocalization.text("Keep Cra in the Dock to open it with one click."),
                                   trailing: {
                    if system.isInDock {
                        Label("In the Dock", systemImage: "checkmark.circle.fill").font(.system(size: 13)).foregroundStyle(.secondary)
                    } else {
                        Button("Add to Dock") { if !system.addToDock() { error = "Cra could not be added to the Dock." } }
                    }
                })
                SettingsCardDivider()
                SettingsToggleRow(BrowserLocalization.text("Open Cra at login"),
                                  detail: BrowserLocalization.text("Cra opens by itself when you log in to your Mac."),
                                  isOn: Binding(get: { system.launchesAtLogin }, set: { error = system.setLaunchAtLogin($0) }))
            }
            if let error { SettingsFootnote(error).foregroundStyle(.red) }

            SettingsHeader(BrowserLocalization.text("Web engine")).padding(.top, 20)
            SettingsFeatureCard {
                SettingsPlainRow(BrowserLocalization.text("Engine"), detail: webEngine == .chromium
                                     ? BrowserLocalization.text("Pages open in Chromium. Streaming sites like Netflix and Spotify open in WebKit to play protected video.")
                                     : BrowserLocalization.text("Pages open in WebKit, Safari’s engine. Extensions don’t run there."),
                                 trailing: {
                    WebEngineMenu(engine: Binding(get: { webEngine }, set: { webEngine = $0; PageEngines.setDefaultEngine($0) }))
                        .fixedSize()
                })
            }
            TabsPane().settingsNested().padding(.top, 20)
        }
        .onAppear { system.refresh() }
        .sheet(isPresented: $showsPreviews) { PreviewsSheet().environment(store) }
    }

    private var languageOptions: [String] {
        let packs = InterfaceLanguage.packs()
        // Preserve a region-specific selection previously made in macOS (such as en-GB).
        return language.isEmpty || packs.contains(language) ? packs : packs + [language]
    }

    @State private var error: String?
}

/// Arc's "Show Arc Previews:" sheet (422 wide, Arc 1.172.2): what shows when you hover a folder, a pinned tab or a
/// favorite. All seven of Arc's, in its order (GitHub #376); Outlook and Notion Calendar read with the page's own
/// sign-in, as the Google ones do, not Arc's Microsoft sign-in.
private struct PreviewsSheet: View {
    @Environment(SidebarStore.self) private var store
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        @Bindable var store = store
        VStack(alignment: .leading, spacing: 10) {
            Text("Show Previews:").font(.system(size: 13, weight: .semibold))
            Text("Save a click! Hover your mouse over a Folder, Pinned, or Favorited tab to quickly preview what you need from that site!")
                .font(.system(size: 13)).fixedSize(horizontal: false, vertical: true)
            VStack(alignment: .leading, spacing: 12) {
                Toggle("Folders", isOn: $store.settings.folderPreviews)
                Toggle("Google Calendar", isOn: $store.settings.calendarHoverPreview)
                Toggle("Google Mail", isOn: $store.settings.favoritePreviews)
                Toggle("Outlook Calendar", isOn: $store.settings.outlookCalendarPreviews)
                Toggle("Outlook Mail", isOn: $store.settings.outlookMailPreviews)
                Toggle("Recent pages on Linear, Notion, and Figma", isOn: $store.settings.recentPagesPreviews)
                Toggle("Notion Calendar", isOn: $store.settings.notionCalendarPreviews)
                Toggle("GitHub Pull Requests", isOn: $store.settings.pullRequestPreviews)
            }
            .toggleStyle(.checkbox)
            .padding(.top, 4)
            HStack {
                Spacer()
                Button("Done") { dismiss() }.keyboardShortcut(.defaultAction)
            }
            .padding(.top, 14)
        }
        .padding(24)
        .frame(width: 422)
    }
}
