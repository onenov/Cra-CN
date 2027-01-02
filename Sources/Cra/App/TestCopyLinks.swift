import AppKit

/// A scenario's Cra has the installed Cra's bundle identifier, so macOS can give it a link clicked in another app. It
/// opened there, behind everything: the person's page never showed, and the scenario ran on with a Little Window it
/// didn't ask for (1 Jan 2027). Such a link goes on to the installed Cra. Only a scripted test copy does any of this.
@MainActor
enum TestCopyLinks {
    private static let isTestCopy = HitchMonitor.background && LaunchControl.current.hooks
        && ProcessInfo.processInfo.environment["CRA_COMMAND_FILE"]?.isEmpty == false

    /// Whether the links were not for this Cra. `trying` (`cra://debug?linkFromAnotherApp=`): says so and opens nothing.
    static func passOn(_ links: [String], trying: Bool = false) -> Bool {
        guard isTestCopy else { return false }
        let installed = URL(fileURLWithPath: "/Applications/Cra.app")
        let isThere = Bundle(url: installed)?.bundleIdentifier == Bundle.main.bundleIdentifier && Bundle.main.bundleURL != installed
        CraLog.note("link from another app: not for a test copy, \(trying ? "only tried" : isThere ? "goes to the installed Cra" : "no installed Cra")")
        guard isThere, !trying else { return true }
        for link in links {
            // A second launch, which hands its address to the Cra that runs. An Apple event to it would ask for permission.
            let open = Process()
            open.executableURL = URL(fileURLWithPath: "/usr/bin/open")
            open.arguments = ["-n", "-a", installed.path, "--args", link]
            open.environment = ProcessInfo.processInfo.environment.filter { !$0.key.hasPrefix("CRA_") }
            try? open.run()
        }
        return true
    }
}
