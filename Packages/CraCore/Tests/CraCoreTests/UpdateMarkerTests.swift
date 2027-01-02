import CraCore
import Testing

/// Who may touch the note that brings the "Cra updated!" card, and which launch it is for (UpdateMarker).
struct UpdateMarkerTests {
    /// Victor's own Cra came up without its card on 1.0.7's release day: a scenario's copy had started in between.
    @Test func aCopyOnItsOwnDataFolderLeavesTheInstalledCrasNoteAlone() {
        #expect(!UpdateMarker.isOurs(dataFolder: "/tmp/cra-scenario.x", bundleID: "browser.cra.orevx"))
        #expect(UpdateMarker.isOurs(dataFolder: nil, bundleID: "browser.cra.orevx"), "the installed Cra")
        #expect(UpdateMarker.isOurs(dataFolder: "", bundleID: "browser.cra.orevx"), "an empty CRA_DATA_DIR is the default folder")
        #expect(UpdateMarker.isOurs(dataFolder: "/tmp/data", bundleID: "dk.kildahl.cra.updatetest"), "defaults of its own")
        #expect(UpdateMarker.isOurs(dataFolder: "/tmp/data", bundleID: nil))
    }

    @Test func onlyTheBuildTheNoteNamesIsAfterAnUpdate() {
        #expect(UpdateMarker.isFirstLaunch(noted: "202612282025", running: "202612282025"))
        #expect(!UpdateMarker.isFirstLaunch(noted: "202612282025", running: "202612262240"))
        #expect(!UpdateMarker.isFirstLaunch(noted: "202612282025", running: nil))
        #expect(!UpdateMarker.isFirstLaunch(noted: nil, running: "202612282025"))
        #expect(!UpdateMarker.isFirstLaunch(noted: nil, running: nil))
        #expect(!UpdateMarker.isFirstLaunch(noted: "", running: ""))
    }

    /// Cra opened again while the update that waited for its quit installs: it reads its Keychain key before it is replaced.
    @Test(.bug("https://github.com/crabrowser/cra/issues/3313"))
    func anUpdateIsStillComingUntilItsBuildRuns() {
        #expect(UpdateMarker.isStillComing(noted: "202612282025", running: "202612262240"))
        #expect(!UpdateMarker.isStillComing(noted: "202612282025", running: "202612282025"))
        #expect(!UpdateMarker.isStillComing(noted: "202612282025", running: "202612292250"), "a newer one was installed by hand")
        #expect(!UpdateMarker.isStillComing(noted: nil, running: "202612262240"))
        #expect(!UpdateMarker.isStillComing(noted: "", running: "202612262240"))
        #expect(!UpdateMarker.isStillComing(noted: "202612282025", running: nil))
    }
}
