import AppKit
import SwiftUI

/// Settings' first tab ▸ Sync: iCloud keeps the sidebar, the settings, the shortcuts and the easels the
/// same on the user's Macs (SettingsSyncService), through the iCloud Documents container, or through CloudKit records
/// (with iCloud Drive on or off) on a Mac whose "Sync through CloudKit" is on (#1670); a folder a provider syncs is the
/// other way.
/// Off, the card is one switch and "Use a folder instead…"; on, the state and Stop Syncing.
/// The same bundle backs Export… and Import… for people with one Mac.
struct SyncSection: View {
    @Environment(SettingsSyncService.self) private var sync
    @State private var importing: (URL, SyncBundleSummary)?
    @State private var notice: String?
    @State private var showsDetails = false

    var body: some View {
        VStack(alignment: .leading, spacing: 0) { content }
            .sheet(isPresented: $showsDetails) { CloudSyncDetailsSheet { showsDetails = false }.environment(sync) }
            .alert(BrowserLocalization.text("Use the sidebar from your other Mac?"), isPresented: Binding(get: { sync.pendingChoice != nil }, set: { _ in })) {
                Button(BrowserLocalization.text("Use That Sidebar")) { sync.useRemote() }
                Button(BrowserLocalization.text("Replace It with This Mac’s")) { sync.useLocal() }
                Button("Cancel", role: .cancel) { sync.disable() }
            } message: {
                if let found = sync.pendingChoice { Text(Self.describe(found) + BrowserLocalization.text(" Using it replaces this Mac’s sidebar, settings and shortcuts, and adds its easels without removing any of this Mac’s.")) }
            }
            .alert(BrowserLocalization.text("Import these settings?"), isPresented: Binding(get: { importing != nil }, set: { if !$0 { importing = nil } })) {
                Button("Import") {
                    if let (url, _) = importing { sync.importBundle(from: url) { notice = $0 ?? BrowserLocalization.text("Settings imported.") } }
                }
                Button("Cancel", role: .cancel) {}
            } message: {
                if let (_, s) = importing { Text(Self.describe(s) + BrowserLocalization.text(" Importing replaces this Mac’s sidebar, settings and shortcuts, and adds its easels without removing any of this Mac’s.")) }
            }
    }

    @ViewBuilder private var content: some View {
        SettingsHeader(BrowserLocalization.text("Sync"))
        SettingsFeatureCard {
            SettingsPlainRow(BrowserLocalization.text(SettingsTab.syncSwitch),
                               detail: sync.iCloudAvailable
                                   ? (sync.cloudAvailability ?? .documents).switchDetail
                                   : sync.cloudAvailability?.reason ?? iCloudUnavailableReason,
                               trailing: {
                Toggle(BrowserLocalization.text(SettingsTab.syncSwitch), isOn: Binding(get: { sync.location == .iCloud }, set: { on in on ? enableICloud() : sync.disable() }))
                    .settingsSwitch().labelsHidden()
                    .disabled(!sync.iCloudAvailable)
            }) {
                // macOS doesn't tell apps which Apple Account is signed in; System Settings shows it.
                Button("iCloud Settings…") { NSWorkspace.shared.open(Self.appleAccountSettings) }
            }
            // Per Mac, off by default until CloudKit is the only way (#1670, CloudKitSwitch). Takes effect at once.
            SettingsCardDivider()
            SettingsPlainRow("Sync through CloudKit",
                             detail: "Syncs even with iCloud Drive off. While iCloud Drive is on, your other Macs and iPhone keep syncing with this Mac either way.",
                             trailing: {
                Toggle("Sync through CloudKit", isOn: Binding(get: { sync.cloudKitSwitch.usesCloudKit }, set: { sync.setThroughCloudKit($0) }))
                    .settingsSwitch().labelsHidden()
                    .disabled(!sync.cloudKitSwitch.canChange)
            }) {
                // Wraps like the detail above it: one line cut "The signed rele…" at the window's width.
                if let note = sync.cloudKitSwitch.note {
                    Text(BrowserLocalization.text(note)).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                }
            }
            if case .folder(let path)? = sync.location {
                SettingsCardDivider()
                SettingsCardRow {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(BrowserLocalization.text("Sync folder")).font(.system(size: 13))
                        Text((path as NSString).abbreviatingWithTildeInPath)
                            .font(.system(size: 11)).foregroundStyle(.secondary).lineLimit(1).truncationMode(.middle)
                    }
                } trailing: {
                    Button(BrowserLocalization.text("Stop Syncing")) { sync.disable() }
                }
            } else if sync.location == nil {
                SettingsCardDivider()
                SettingsCardRow {
                    Text(BrowserLocalization.text("Or sync through a folder in Dropbox, OneDrive or a similar service")).font(.system(size: 13))
                } trailing: {
                    Button(BrowserLocalization.text("Use a Folder…")) { chooseFolder() }
                }
            }
            if sync.location != nil {
                SettingsCardDivider()
                SettingsCardRow {
                    Text(status).font(.system(size: 13)).foregroundStyle(sync.error == nil ? .secondary : Color.red)
                } trailing: {
                    if !sync.otherDevices.isEmpty {
                        Text(BrowserLocalization.text("Also on ") + sync.otherDevices.joined(separator: ", ")).font(.system(size: 13)).foregroundStyle(.secondary)
                    }
                    // CloudKit: what the rounds did, Copy Report and Fetch Everything Again (#1670).
                    if sync.cloud != nil, sync.location == .iCloud {
                        Button("Details…") { showsDetails = true }
                    }
                }
            }
            SettingsCardDivider()
            SettingsCardRow {
                Text(BrowserLocalization.text("Settings file")).font(.system(size: 13))
            } trailing: {
                Button(BrowserLocalization.text("Export…")) { exportBundle() }
                    .disabled(sync.transferring)
                Button(BrowserLocalization.text("Import…")) { importBundle() }
                    .disabled(sync.transferring)
            }
        }
        SettingsFootnote(notice ?? "Spaces, pinned tabs, favorites, folders, easels, settings and shortcuts sync. Logins, cookies, history and extensions stay on each Mac.")
    }

    static let appleAccountSettings = URL(string: "x-apple.systempreferences:com.apple.systempreferences.AppleIDSettings")!

    /// With iCloud Drive off, it points at Sync through CloudKit when that could turn on.
    private var iCloudUnavailableReason: String {
        BrowserLocalization.text(sync.cloudKitSwitch.unavailableLine(hasIdentity: FileManager.default.ubiquityIdentityToken != nil))
    }

    private var status: String {
        if let error = sync.error { return BrowserLocalization.text(error) }
        if sync.awaitingDownload { return BrowserLocalization.text("Waiting for iCloud to download your other Mac’s sidebar…") }
        if sync.pendingChoice != nil { return BrowserLocalization.text("Waiting for your choice") }
        // CloudKit: "Synced" only once every change here is in iCloud (CloudSyncProgress).
        if sync.location == .iCloud, let line = sync.cloudProgress?.line { return BrowserLocalization.text(line) }
        guard let date = sync.lastSync else { return BrowserLocalization.text("Not synced yet") }
        return BrowserLocalization.format("Synced %1$@", Self.relative.localizedString(for: date, relativeTo: Date()))
    }

    private static let relative: RelativeDateTimeFormatter = {
        let f = RelativeDateTimeFormatter()
        f.locale = BrowserLocalization.locale
        f.unitsStyle = .full
        return f
    }()

    private static func describe(_ s: SyncBundleSummary) -> String {
        let when = s.writtenAt.formatted(date: .abbreviated, time: .shortened)
        return BrowserLocalization.format("%1$@ saved a snapshot on %2$@. Spaces: %3$@. Tabs: %4$@.", s.device, when, "\(s.spaces)", "\(s.tabs)")
    }

    private func enableICloud() {
        notice = nil
        if case .failed(let reason) = sync.enableICloud() { notice = reason }
    }

    private func folderPanel(prompt: String, message: String) -> NSOpenPanel {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.canCreateDirectories = true
        panel.allowsMultipleSelection = false
        panel.prompt = prompt
        panel.message = message
        return panel
    }

    private func chooseFolder() {
        let panel = folderPanel(prompt: BrowserLocalization.text("Sync Here"), message: BrowserLocalization.text("Choose a folder your Macs share, in Dropbox, OneDrive or a similar service. Cra keeps its files in a “Cra” folder inside it."))
        guard panel.runModal() == .OK, let url = panel.url else { return }
        notice = nil
        if case .failed(let reason) = sync.enable(folder: url) { notice = reason }
    }

    private func exportBundle() {
        let panel = folderPanel(prompt: BrowserLocalization.text("Export"), message: "Choose where to save a “Cra” folder with your sidebar, settings, shortcuts and easels.")
        guard panel.runModal() == .OK, let url = panel.url else { return }
        sync.export(to: url) { notice = $0.map { BrowserLocalization.format("Not exported: %1$@", "\($0)") } ?? BrowserLocalization.format("Exported to %1$@/Cra.", "\((url.path as NSString).abbreviatingWithTildeInPath)") }
    }

    private func importBundle() {
        let panel = folderPanel(prompt: BrowserLocalization.text("Import"), message: BrowserLocalization.text("Choose the folder that holds the exported “Cra” folder, or that folder itself."))
        guard panel.runModal() == .OK, let url = panel.url else { return }
        sync.summary(ofBundleIn: url) { summary in
            if let summary { importing = (url, summary) } else { notice = BrowserLocalization.text("The folder holds no Cra settings.") }
        }
    }
}
