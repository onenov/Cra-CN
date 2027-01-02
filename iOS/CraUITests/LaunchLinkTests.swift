import XCTest

/// `cra://` links opened from outside the app.
final class LaunchLinkTests: BrowserTestCase {
    // promise: #1242
    /// A `cra://voice` link from outside (here iOS itself, which like Safari or Messages names no
    /// source app) brings the search sheet up without starting the microphone. With no source it
    /// counted as Cra's own widget, and voice search started listening.
    func testAVoiceLinkFromOutsideOnlyOpensSearch() {
        // The fake voice stands in for the microphone, so a voice search that starts shows its
        // overlay at once rather than asking for access.
        launch(["-CraOpenURL", Self.page("First"), "-CraSearch", "NO", "-CraFakeVoice", "hello"])
        waitForPage("First")
        XCUIDevice.shared.system.open(URL(string: "cra://voice")!)
        XCTAssertTrue(app.wait(for: .runningForeground, timeout: 10))
        XCTAssertTrue(app.textFields["search-field"].waitForExistence(timeout: 10), "the search sheet comes up")
        sleep(2)
        keep("after cra://voice from outside")
        XCTAssertFalse(app.descendants(matching: .any)["voice-overlay"].exists, "voice search didn't start")
    }

    // promise: #2119
    /// A link another app launches Cra with ("open in default browser") opens to its page. The search sheet came up
    /// over it, as on a plain launch, with Auto-Open Keyboard on (the default).
    func testALinkFromAnotherAppOpensToItsPage() {
        launch(["-CraOpenLink", Self.page("Linked")])
        waitForPage("Linked")
        sleep(2)
        keep("launched with a link")
        XCTAssertFalse(app.textFields["search-field"].exists, "the search sheet stays down over the linked page")
    }

    /// A `cra://` link Cra doesn't know does nothing, as one it launches with and as one that reaches it running, in any
    /// case: it opened a blank tab with the link's host as its title.
    func testACraLinkItDoesNotKnowOpensNoTab() {
        launch(["-CraOpenLink", "cra://x", "-CraSearch", "NO"])
        sleep(2)
        XCTAssertFalse(app.webViews.firstMatch.exists, "the launching link opened a page")
        keep("launched with an unknown cra link")
        launch(["-CraOpenURL", Self.page("First"), "-CraSearch", "NO"])
        waitForPage("First")
        XCUIDevice.shared.system.open(URL(string: "CRA://hunt")!)
        XCTAssertTrue(app.wait(for: .runningForeground, timeout: 10))
        sleep(2)
        app.buttons["bar-tabs"].tap()
        XCTAssertTrue(app.buttons["tab-card-0"].waitForExistence(timeout: 5))
        XCTAssertFalse(app.buttons["tab-card-1"].waitForExistence(timeout: 2), "the link opened a tab")
        keep("after CRA://hunt")
    }

    /// A link from another app opens in an ordinary tab, also after a private search with an ordinary tab in front: it
    /// opened incognito, and was gone when Cra quit.
    func testALinkFromAnotherAppIsNotIncognitoAfterAPrivateSearch() {
        launch(["-CraOpenURL", Self.page("First"), "-CraSearch", "NO", "-CraOpenLinkRunning", Self.page("Linked")])
        waitForPage("First")
        app.buttons["bar-search"].tap()
        let field = app.textFields["search-field"]
        XCTAssertTrue(field.waitForExistence(timeout: 5))
        app.buttons["search-incognito"].tap()
        waitForValue("On", of: app.buttons["search-incognito"])
        field.typeText(Self.page("Second") + "\n")
        waitForPage("Second")
        XCTAssertTrue(app.staticTexts["incognito-band"].waitForExistence(timeout: 3))
        app.buttons["bar-tabs"].tap()
        let first = app.buttons.matching(NSPredicate(format: "label == 'First'")).firstMatch
        XCTAssertTrue(first.waitForExistence(timeout: 5))
        waitForStillFrame(first)
        first.tap()
        waitForPage("First")
        // The simulator has no Default Browser setting: coming back to the app hands it the link, as iOS does.
        XCUIDevice.shared.press(.home)
        app.activate()
        waitForPage("Linked")
        keep("a link after a private search")
        XCTAssertFalse(app.staticTexts["incognito-band"].exists, "the link opened incognito")
    }
}
