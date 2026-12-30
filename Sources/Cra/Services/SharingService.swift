import AppKit
import Foundation

/// The maintenance build only handles crash reports, subject to the existing release
/// eligibility check and the user's local crash-report preference.
@MainActor
final class SharingService {
    static let shared = SharingService()

    private var store: SidebarStore?
    private var clock: Scheduler = LiveScheduler.shared
    private var asking = false
    private let file = JSONStore<SharingState>("sharing.json")
    private lazy var state = file.load { SharingState() }
    private let endpointBase = ProcessInfo.processInfo.environment["CRA_SHARING_ENDPOINT"]

    private lazy var session: URLSession = {
        let config = URLSessionConfiguration.ephemeral
        config.httpShouldSetCookies = false
        config.httpCookieAcceptPolicy = .never
        config.urlCache = nil
        config.timeoutIntervalForRequest = 30
        config.httpAdditionalHeaders = ["User-Agent": "Cra"]
        return URLSession(configuration: config)
    }()

    private var mayReport: Bool {
        Sharing.mayReport(hasUpdateFeed: Bundle.main.object(forInfoDictionaryKey: "SUFeedURL") != nil,
                          testDataFolder: ProcessInfo.processInfo.environment["CRA_DATA_DIR"] != nil,
                          bundleID: Bundle.main.bundleIdentifier, endpointOverride: endpointBase != nil)
    }

    func start(store: SidebarStore, clock: Scheduler) {
        guard self.store == nil else { return }
        self.store = store
        self.clock = clock
        guard mayReport else { return }
        clock.after(30) { [weak self] in self?.checkCrashReports() }
    }

    // MARK: - Crash reports

    private nonisolated static var reportsFolder: URL {
        FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Library/Logs/DiagnosticReports", isDirectory: true)
    }

    /// Cra's crash reports written since the last look: sent, offered or passed over by the
    /// user's choice. The first look only marks where to start.
    func checkCrashReports() {
        guard mayReport, let store, !asking else { return }
        let choice = store.settings.crashReports
        let seen = state.crashesSeenUntil
        let now = clock.now
        let home = NSHomeDirectory()
        Task.detached(priority: .utility) {
            let fm = FileManager.default
            let urls = (try? fm.contentsOfDirectory(at: Self.reportsFolder, includingPropertiesForKeys: [.contentModificationDateKey])) ?? []
            let files = urls.map { CrashReports.File(name: $0.lastPathComponent,
                                                     modified: (try? $0.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate) ?? .distantPast) }
            let pending = CrashReports.pending(files, seenUntil: seen, now: now)
            var reports: [(name: String, data: Data)] = []
            var withMemory = 0
            if choice != .never {
                let last = pending.send.isEmpty ? nil : CrashMemory.lastSession()
                for name in pending.send {
                    guard let text = try? String(contentsOf: Self.reportsFolder.appendingPathComponent(name), encoding: .utf8),
                          let data = CrashReports.reduce(ips: text, id: UUID(), home: home,
                                                          last: last, thisLaunch: CrashMemory.thisLaunch()) else { continue }
                    reports.append((name, data))
                    if data.range(of: Data("\"craMemory\"".utf8)) != nil { withMemory += 1 }
                }
            }
            await MainActor.run { [reports, withMemory] in
                self.state.crashesSeenUntil = pending.seenUntil
                self.file.save(self.state)
                guard !reports.isEmpty else { return }
                CraLog.note("sharing: \(reports.count) new crash reports, \(choice.rawValue), \(withMemory) with Cra's memory")
                switch choice {
                case .send: self.send(reports.map(\.data))
                case .ask: self.ask(reports)
                case .never: break
                }
            }
        }
    }

    private func send(_ reports: [Data]) {
        for data in reports {
            post(data, to: Sharing.crashURL(base: endpointBase)) { ok in CraLog.note("sharing: crash report \(ok ? "sent" : "not sent")") }
        }
    }

    /// macOS's "quit unexpectedly" question, with the report one click away and "always" as
    /// the checkbox.
    private func ask(_ reports: [(name: String, data: Data)]) {
        asking = true
        let quit = reports.contains { CrashReports.isAppQuit($0.name) }
        let dialog = AppDialog(
            title: quit ? L10n.tr("Cra quit unexpectedly") : L10n.tr("Part of Cra stopped unexpectedly"),
            message: L10n.plural("Send the %lld crash reports to help fix it? It shows what Cra was doing when it crashed. It never holds the sites you visit, and nothing that identifies you or this Mac.", reports.count),
            actions: [DialogAction(L10n.tr("Send")), DialogAction(L10n.tr("Show Report"), role: .secondary), DialogAction(L10n.tr("Don’t Send"), role: .cancel)],
            suppressionTitle: L10n.tr("Always send crash reports"), icon: .application)
        let finish: (NSApplication.ModalResponse) -> Void = { [weak self] response in
            guard let self else { return }
            switch response.rawValue - NSApplication.ModalResponse.alertFirstButtonReturn.rawValue {
            case 0:
                if dialog.isSuppressed { store?.settings.crashReports = .send }
                send(reports.map(\.data))
                asking = false
            case 1:
                show(reports.map(\.data))
                ask(reports)
            default:
                asking = false
            }
        }
        if let parent = AppDialog.parentWindow {
            dialog.present(over: parent, completion: finish)
        } else {
            finish(dialog.runModal())
        }
    }

    /// The exact text that would be sent, opened in TextEdit.
    private func show(_ reports: [Data]) {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("Cra Sharing", isDirectory: true)
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let file = folder.appendingPathComponent("Cra Crash Report.txt")
        let text = reports.map { String(decoding: $0, as: UTF8.self) }.joined(separator: "\n\n")
        guard (try? Data(text.utf8).write(to: file)) != nil else { return }
        let textEdit = URL(fileURLWithPath: "/System/Applications/TextEdit.app")
        NSWorkspace.shared.open([file], withApplicationAt: textEdit, configuration: NSWorkspace.OpenConfiguration())
    }

    // MARK: - Network

    private func post(_ body: Data, to url: URL, done: @escaping @MainActor (Bool) -> Void) {
        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.httpBody = body
        session.dataTask(with: request) { _, response, error in
            let ok = error == nil && ((response as? HTTPURLResponse).map { (200..<300).contains($0.statusCode) } ?? false)
            Task { @MainActor in done(ok) }
        }.resume()
    }
}
