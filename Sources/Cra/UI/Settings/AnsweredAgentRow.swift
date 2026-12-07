import AppKit
import SwiftUI

struct AnsweredAgentRow: View {
    let agent: MCPAgent
    let onForget: () -> Void
    let copyPath: (String) -> Void
    let revealInFinder: (URL) -> Void

    init(
        agent: MCPAgent,
        onForget: @escaping () -> Void,
        copyPath: @escaping (String) -> Void = { path in
            NSPasteboard.general.clearContents()
            NSPasteboard.general.setString(path, forType: .string)
        },
        revealInFinder: @escaping (URL) -> Void = { url in
            NSWorkspace.shared.activateFileViewerSelecting([url])
        }
    ) {
        self.agent = agent
        self.onForget = onForget
        self.copyPath = copyPath
        self.revealInFinder = revealInFinder
    }

    var subtitle: String {
        let status = BrowserLocalization.text(agent.allowed ? "Allowed" : "Not allowed")
        return MCPAgents.launcherDetail(for: agent, localize: BrowserLocalization.text).map { "\(status) · \($0)" } ?? status
    }

    @discardableResult
    func copyLauncherPath() -> Bool {
        guard let path = agent.launcherPath else { return false }
        copyPath(path)
        return true
    }

    @discardableResult
    func revealLauncherInFinder() -> Bool {
        guard let path = agent.launcherPath else { return false }
        revealInFinder(URL(fileURLWithPath: path))
        return true
    }

    var body: some View {
        let row = SettingsCardRow {
            VStack(alignment: .leading, spacing: 2) {
                Text(agent.via.isEmpty ? agent.name : BrowserLocalization.format("%1$@ in %2$@", agent.name, agent.via)).font(.system(size: 13))
                Text(subtitle)
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .truncationMode(.middle)
            }
        } trailing: {
            Button("Forget", action: onForget)
        }
        .contentShape(Rectangle())
        if agent.launcherPath != nil {
            rowWithHelp(row)
                .contextMenu {
                    Button("Copy Path") { _ = copyLauncherPath() }
                    Button("Show in Finder") { _ = revealLauncherInFinder() }
                }
        } else {
            rowWithHelp(row)
        }
    }

    @ViewBuilder private func rowWithHelp<Content: View>(_ content: Content) -> some View {
        if let tip = MCPAgents.tooltip(for: agent, localize: BrowserLocalization.text) {
            content.help(tip)
        } else {
            content
        }
    }
}
