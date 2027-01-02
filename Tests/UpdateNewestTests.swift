import AppKit
import CryptoKit
import Sparkle

// The production SoftwareUpdater with the vendored Sparkle, in a stand-in app of its own that updates itself from a local
// feed (scripts/test-update-newest.sh). Sparkle downloads, stages, cancels and installs for real; only Cra is a double.
// Build 1000 runs, 1001 waits as a downloaded update, and then 1002 comes out.

// MARK: - App doubles

/// Everything stays in the test's own folder, also what the updated app writes, which starts without the test's environment.
enum AppPaths {
    static func file(_ name: String) -> URL { Report.folder.appendingPathComponent(name) }
    static var log: URL { file("chromium.log") }
}

@MainActor
final class SidebarStore {
    var settings = AppSettings()
    func space(_ id: UUID) -> Space? { nil }
    func isStandalone(space id: UUID) -> Bool { false }
    @discardableResult func createTab(url: String, in space: UUID? = nil, select: Bool, window: UUID) -> SidebarItem { SidebarItem.folder(url, parent: nil) }
    func focusedSpaceID(window: UUID) -> UUID { UUID() }
}

/// What repeats every minute does every two seconds; `now` jumps as the test says. Waits of a minute and more pass ten
/// times as fast only once `hurries`: before that, the staged copy's first run was stopped after 6 s instead of a minute,
/// and a slow Mac didn't see it in time (CI, 31 Dec 2026).
@MainActor
final class FastClock: Scheduler {
    var ahead: TimeInterval = 0
    var hurries = false
    var now: Date { Date().addingTimeInterval(ahead) }
    private func scaled(_ t: TimeInterval) -> TimeInterval { hurries && t >= 60 ? t / 10 : t }
    func after(_ delay: TimeInterval, _ work: @escaping @MainActor () -> Void) -> ScheduledWork { LiveScheduler.shared.after(scaled(delay), work) }
    func every(_ interval: TimeInterval, _ work: @escaping @MainActor () -> Void) -> ScheduledWork { LiveScheduler.shared.every(interval >= 60 ? interval / 30 : interval, work) }
}

@MainActor
final class AppCompositionStub {
    let clock: Scheduler
    init(clock: Scheduler) { self.clock = clock }
}

@MainActor
final class BrowserManagerStub { func beginRedirectRouting(for id: UUID, space: UUID) {} }

@MainActor
final class MainWindowStub {
    let windowID = UUID()
    let focusedSpaceID = UUID()
    let browsers = BrowserManagerStub()
    func showWindow(_ sender: Any?) {}
}

@MainActor
final class AppDelegate {
    let store = SidebarStore()
    let composition: AppCompositionStub
    let main = MainWindowStub()
    init(clock: Scheduler) { composition = AppCompositionStub(clock: clock) }
    func relaunch() {}
    func confirmQuitCancellingDownloads() -> Bool { true }
    func prepareForUpdateRelaunch() { Report.line("restarts") }
    func useNormalWindow(forSpace id: UUID? = nil) -> MainWindowStub { main }
    var normalWindow: MainWindowStub { main }
    func unlockSpace(_ id: UUID, then: @escaping @MainActor () -> Void) { then() }
    /// Only the wake case allows an automatic restart, regardless of the real Mac's idle time.
    var allowsRestart = false
    func autoUpdateBlocker() -> String? { allowsRestart ? nil : "a test runs" }
    func pageWantsToStay(_ done: @escaping @MainActor (Bool) -> Void) { done(!allowsRestart) }
}

@MainActor
final class UpdaterWindowController {
    var window: NSWindow?
    init(updater: SoftwareUpdater) {}
    func showWindow(_ sender: Any?) { Report.line("window") }
    func close() {}
    func debugPlace(_ step: String, label: String) {}
}

/// The signature checks before a staged copy runs (scenario update-prewarm-signature covers them): these are ad hoc.
enum NewestCopy {
    static func namedTeam(of bundle: URL) -> String? { nil }
    static func isUnchanged(_ bundle: URL) -> Bool { true }
    static func teamID(of bundle: URL, everyArchitecture: Bool = false) -> String? { nil }
}

@MainActor
final class DownloadHistory {
    static let shared = DownloadHistory()
    var hasRunningDownloads = false
    var lastEnded: Date?
}

@MainActor
final class AppDialog {
    struct Actions { var cancelIndex: Int? }
    static var presented: AppDialog?
    var title = ""
    var window: NSWindow?
    var isShowing = false
    var actions = Actions()
    func select(_ index: Int) {}
}

enum DialogClick { @MainActor static func post(_ title: String, in window: NSWindow) -> Bool { false } }

// MARK: - The test

/// What happened, in a file beside the app: the updated app that starts afterwards writes there too.
enum Report {
    static let folder = Bundle.main.bundleURL.deletingLastPathComponent()
    static func line(_ s: String) {
        let file = folder.appendingPathComponent("report.txt")
        let old = (try? String(contentsOf: file, encoding: .utf8)) ?? ""
        try? (old + s + "\n").write(to: file, atomically: true, encoding: .utf8)
    }
    static func move(_ from: String, _ to: String) {
        let feed = folder.appendingPathComponent("feed")
        _ = try? FileManager.default.replaceItemAt(feed.appendingPathComponent(to), withItemAt: feed.appendingPathComponent(from))
    }
}

@main
enum UpdateNewestTests {
    @MainActor static let clock = FastClock()
    @MainActor static var app: AppDelegate!
    @MainActor static let updater = SoftwareUpdater.shared

    @MainActor
    static func main() {
        // The staged copy's hidden first run (UpdatePrewarm): 1001's is still going when 1002 replaces it.
        if ProcessInfo.processInfo.environment[UpdatePrewarm.environmentKey] != nil {
            if Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String == "1001" { sleep(30) }
            exit(0)
        }
        let arguments = CommandLine.arguments
        if arguments.count > 2, arguments[1] == "sign" { return sign(arguments[2], Array(arguments.dropFirst(3))) }
        let build = Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String ?? "?"
        guard let mode = try? String(contentsOf: Report.folder.appendingPathComponent("mode"), encoding: .utf8) else { exit(1) }
        if mode == "wake" {
            // Sparkle hands the update to a new process. Simulate sleep during the handoff, then a full wake.
            var asleep = build == "1001"
            SoftwareUpdater.systemCapabilities = {
                if asleep {
                    Report.line("dark wake")
                    asleep = false
                    return 0b1001
                }
                return 0b1111
            }
            SoftwareUpdater.screenLocked = { false }
            if SoftwareUpdater.waitToOpenProfileAfterAutomaticUpdate() {
                updater.prepareLaunchFlags()
                if updater.launchedByAutoUpdate { Report.line("resumes automatic update") }
            }
            setenv("CRA_UPDATE_IDLE_SECONDS", "0", 1)
        }
        Report.line("runs \(build)")
        guard build == "1000" else { exit(0) }
        // Never on screen, nor in front: the updater activates Cra when it shows its window.
        NSApplication.shared.setActivationPolicy(.prohibited)
        app = AppDelegate(clock: clock)
        updater.start(app: app)
        updater.automaticallyUpdates = mode != "found"
        Task { @MainActor in
            await run(mode)
            // Quitting installs whatever is staged. As AppDelegate does, the warm-up ends first.
            NSApplication.shared.terminate(nil)
        }
        NotificationCenter.default.addObserver(forName: NSApplication.willTerminateNotification, object: nil, queue: .main) { _ in
            MainActor.assumeIsolated { updater.prewarmer.craQuits() }
        }
        // Reached only by one that fails: on a busy Mac the download alone has taken 50 s.
        DispatchQueue.main.asyncAfter(deadline: .now() + 120) { Report.line("timeout, phase \(updater.phase)"); exit(1) }
        NSApplication.shared.run()
    }

    @MainActor
    static func wait(_ what: String, _ until: () -> Bool) async {
        while !until() { try? await Task.sleep(nanoseconds: 50_000_000) }
        Report.line(what)
    }

    /// What CraLog said, which the script catches.
    static var log: String { (try? String(contentsOf: AppPaths.file("out.txt"), encoding: .utf8)) ?? "" }

    /// Whether the staged copy of `build` runs now: an app of this bundle id from Sparkle's folder.
    static func warming(_ build: String) -> Bool {
        UpdatePrewarmer.stagedCopies(bundleID: Bundle.main.bundleIdentifier!).filter { $0.version == build }.contains { copy in
            let p = Process()
            p.executableURL = URL(fileURLWithPath: "/usr/bin/pgrep")
            p.arguments = ["-f", copy.path]
            p.standardOutput = FileHandle.nullDevice
            try? p.run()
            p.waitUntilExit()
            return p.terminationStatus == 0
        }
    }

    @MainActor
    static func run(_ mode: String) async {
        if mode == "found" {
            // Automatic updates off: 1001 was found and waits for an answer.
            await wait("found 1001") { updater.foundRelease?.build == "1001" }
            Report.move("next.xml", "appcast.xml")
            updater.act(on: updater.notice!)
            await wait("offers 1002") { if case .found(let r, downloaded: false) = updater.phase { return r.build == "1002" }; return false }
            return
        }
        await wait("waits 1001") { updater.readyRelease?.build == "1001" }
        await wait("warms 1001") { warming("1001") }
        switch mode {
        case "wake":
            app.allowsRestart = true
            await wait("never") { false }
        case "quiet":
            Report.move("next.xml", "appcast.xml")
            clock.ahead = 8 * 3600
            await wait("waits 1002") { updater.readyRelease?.build == "1002" }
            await wait("1001 stopped") { log.contains("Swap stopped, a newer update replaces it") && !warming("1001") }
            await wait("warmed 1002") { log.contains("ran 1 programs") }
        case "click":
            Report.move("next.xml", "appcast.xml")
            updater.act(on: updater.notice!)
            await wait("never") { false }
        case "same":
            updater.act(on: updater.notice!)
            await wait("never") { false }
        case "offline":
            // No feed to be had: the click takes the update that is there.
            try? FileManager.default.removeItem(at: Report.folder.appendingPathComponent("feed/appcast.xml"))
            updater.act(on: updater.notice!)
            await wait("never") { false }
        case "lost":
            // 1002 can't be downloaded at first; the next try is a minute later.
            clock.hurries = true
            Report.move("next.xml", "appcast.xml")
            Report.move("1002.zip", "held.zip")
            clock.ahead = 8 * 3600
            await wait("nothing waits") { updater.readyRelease == nil }
            try? await Task.sleep(nanoseconds: 3_000_000_000)
            Report.move("held.zip", "1002.zip")
            await wait("waits 1002") { updater.readyRelease?.build == "1002" }
        default: Report.line("no test \(mode)")
        }
    }

    /// sign <key file> [file…]: makes the key when there is none, and prints the public one, then each file's signature.
    static func sign(_ keyFile: String, _ files: [String]) {
        let url = URL(fileURLWithPath: keyFile)
        if !FileManager.default.fileExists(atPath: keyFile) { try! Curve25519.Signing.PrivateKey().rawRepresentation.write(to: url) }
        let key = try! Curve25519.Signing.PrivateKey(rawRepresentation: Data(contentsOf: url))
        if files.isEmpty { print(key.publicKey.rawRepresentation.base64EncodedString()) }
        for file in files { print(try! key.signature(for: Data(contentsOf: URL(fileURLWithPath: file))).base64EncodedString()) }
    }
}
