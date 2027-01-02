import Foundation

/// The command line Cra hands to Chromium. On the everyday profile `--remote-debugging-port` and
/// `--remote-debugging-pipe` are left out: they give any program on the Mac every signed-in site, with no question.
/// Chrome refuses them on its own data folder too, but it doesn't know Cra's. "Allow remote debugging" at
/// chrome://inspect still works there, since Cra asks before each connection (#2427), and a data folder of its own
/// (`--user-data-dir`) takes the switches as Chrome does.
/// So are the switches that load an extension from the command line or turn off the checks between sites, which Chrome
/// takes on a folder of its own only, too. Cra's own extension folders don't come this way (ExtensionStore).
/// And so is the one for the test key: Cra says which key its profile opens with (SafeStorage), and Chromium deletes every
/// cookie it can't decrypt. The flags page's Relaunch passes on all the switches the last Cra ran with, Cra's own too (#3313).
public enum ChromiumArguments {
    private static let refusedSwitches: Set<String> = ["remote-debugging-port", "remote-debugging-pipe", "remote-debugging-address",
                                                       "load-extension", "disable-extensions-except", "disable-web-security",
                                                       "use-mock-keychain"]

    /// `arguments` (the program first) as Chromium gets them, and the switches left out, for the log.
    public static func forChromium(_ arguments: [String], everydayProfile: Bool) -> (kept: [String], leftOut: [String]) {
        guard everydayProfile else { return (arguments, []) }
        var kept = Array(arguments.prefix(1)), leftOut: [String] = []
        let rest = arguments.dropFirst()
        let end = rest.firstIndex { HeadlessLaunch.asChromiumReads($0) == "--" } ?? rest.endIndex
        for argument in rest[..<end] {
            if refusedSwitches.contains(name(of: argument)) { leftOut.append(argument) } else { kept.append(argument) }
        }
        return (kept + rest[end...], leftOut)
    }

    /// Whether these arguments hold a switch the everyday profile refuses: whoever gave it drives Cra (`OutsideControl`).
    public static func asksForControl(_ arguments: [String]) -> Bool { !forChromium(arguments, everydayProfile: true).leftOut.isEmpty }

    /// Whether Chromium itself started this Cra, after quitting the last one: the Relaunch button on its flags page, or
    /// chrome://restart (upgrade_util::GetRelaunchCommandLine adds the switch). Cra's own restarts give none.
    public static func restartedByChromium(_ arguments: [String]) -> Bool {
        arguments.dropFirst().prefix { HeadlessLaunch.asChromiumReads($0) != "--" }.contains { name(of: $0) == "restart" }
    }

    /// A switch's name as Chromium reads it (base::CommandLine): after one dash or two, up to "=", whatever
    /// spaces are around the argument.
    private static func name(of argument: String) -> String {
        let argument = HeadlessLaunch.asChromiumReads(argument)
        guard argument.hasPrefix("-") else { return "" }
        return String(argument.dropFirst(argument.hasPrefix("--") ? 2 : 1).prefix { $0 != "=" })
    }
}
