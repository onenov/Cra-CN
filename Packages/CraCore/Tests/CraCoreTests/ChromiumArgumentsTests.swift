import Foundation
import Testing
@testable import CraCore

struct ChromiumArgumentsTests {
    /// Started with a debugging port, the everyday Cra would open every signed-in site to any program on the Mac.
    @Test(.bug("https://github.com/crabrowser/cra/issues/2658"))
    func theEverydayProfileTakesNoDebuggingSwitch() {
        for given in ["--remote-debugging-port=9222", "-remote-debugging-port=0", "--remote-debugging-port", " --remote-debugging-port=9222 ",
                      "--remote-debugging-pipe", "--remote-debugging-pipe=cbor", "--remote-debugging-address=0.0.0.0"] {
            let result = ChromiumArguments.forChromium(["/Cra", "--lang=da", given, "https://a.example"], everydayProfile: true)
            #expect(result.kept == ["/Cra", "--lang=da", "https://a.example"], "\(given)")
            #expect(result.leftOut == [given])
        }
    }

    @Test(.bug("https://github.com/crabrowser/cra/issues/2658"))
    func aFolderOfItsOwnTakesThemAsChromeDoes() {
        let given = ["/Cra", "--remote-debugging-port=0", "--user-data-dir=/tmp/tool"]
        let result = ChromiumArguments.forChromium(given, everydayProfile: false)
        #expect(result.kept == given && result.leftOut.isEmpty)
    }

    /// The flags page's Relaunch starts Cra with every switch the last one ran with. The test key among them had Chromium
    /// open a profile that has moved to Cra's Keychain key with the wrong one, and it deletes each cookie it can't read.
    @Test(.bug("https://github.com/crabrowser/cra/issues/3313"))
    func theEverydayProfileNeverOpensWithTheTestKey() {
        let given = ["/Cra", "--lang=da", "--use-mock-keychain", "--restart"]
        let result = ChromiumArguments.forChromium(given, everydayProfile: true)
        #expect(result.kept == ["/Cra", "--lang=da", "--restart"])
        #expect(result.leftOut == ["--use-mock-keychain"])
        #expect(ChromiumArguments.forChromium(given, everydayProfile: false).kept == given)
        // Cra keeps to the test key too where the switch reaches Chromium, and only there.
        #expect(ChromiumArguments.asksForControl(given))
    }

    @Test(.bug("https://github.com/crabrowser/cra/issues/3313"))
    func chromiumsOwnRestartIsTold() {
        #expect(ChromiumArguments.restartedByChromium(["/Cra", "--lang=da", "--restart"]))
        for given in [["/Cra"], [], ["--restart"], ["/Cra", "--restart-later"], ["/Cra", "restart"], ["/Cra", "--", "--restart"]] {
            #expect(!ChromiumArguments.restartedByChromium(given), "\(given)")
        }
    }

    /// What isn't a switch to Chromium stays: another switch, a page's address, everything after "--".
    @Test(.bug("https://github.com/crabrowser/cra/issues/2658"))
    func everythingElseStays() {
        let given = ["--remote-debugging-port=1", "--remote-debugging-portal", "remote-debugging-port=1", "", "-", "--",
                     "--remote-debugging-port=9222"]
        let result = ChromiumArguments.forChromium(given, everydayProfile: true)
        #expect(result.kept == given && result.leftOut.isEmpty)
        #expect(ChromiumArguments.forChromium([], everydayProfile: true).kept.isEmpty)
    }

    @Test(.bug("https://github.com/crabrowser/cra/issues/2658"))
    func theEverydayProfileIsTheFolderChromiumOpens() throws {
        let fm = FileManager.default
        let root = fm.temporaryDirectory.appendingPathComponent("everyday-profile-\(UUID().uuidString)")
        defer { try? fm.removeItem(at: root) }
        let everyday = root.appendingPathComponent("Cra"), chromium = everyday.appendingPathComponent("Chromium")
        try fm.createDirectory(at: chromium, withIntermediateDirectories: true)
        let link = root.appendingPathComponent("link")
        try fm.createSymbolicLink(at: link, withDestinationURL: chromium)
        #expect(HeadlessLaunch.isEverydayProfile(chromiumFolder: chromium, defaultFolder: everyday))
        #expect(HeadlessLaunch.isEverydayProfile(chromiumFolder: link, defaultFolder: everyday))
        #expect(!HeadlessLaunch.isEverydayProfile(chromiumFolder: root.appendingPathComponent("tool"), defaultFolder: everyday))
    }
}
