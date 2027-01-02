import XCTest

/// When iOS says memory is low, the pages of tabs left longest are let go and come back as they were (`MobilePageMemory`).
final class PageMemoryTests: BrowserTestCase {
    /// A page that says how often it was loaded: the server counts, by name (`popup_server.py`).
    private func counted(_ name: String) -> String { "\(fixtureBase)/counted?name=\(name)-\(run)" }
    private let run = String(UUID().uuidString.prefix(6))

    private func openCounted(_ name: String) {
        showBar()
        app.buttons["bar-search"].tap()
        let field = app.textFields["search-field"]
        XCTAssertTrue(field.waitForExistence(timeout: 5))
        field.typeText(counted(name) + "\n")
        waitForPage("\(name)-\(run)")
        // Its place in the row and its picture settle.
        sleep(1)
    }

    /// Scrolling put the bar away.
    private func showBar() {
        if app.buttons["bar-reveal"].exists { app.buttons["bar-reveal"].tap() }
        XCTAssertTrue(app.buttons["bar-search"].waitForExistence(timeout: 5))
    }

    private func pick(_ name: String) {
        showBar()
        app.buttons["bar-tabs"].tap()
        let card = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'tab-card-' AND label == %@", "\(name)-\(run)")).firstMatch
        XCTAssertTrue(card.waitForExistence(timeout: 5))
        for _ in 0..<4 where card.frame.minX < 8 {
            app.swipeRight(velocity: .slow)
            sleep(1)
        }
        // An older card is tucked behind the next one: only its left edge can be tapped.
        card.coordinate(withNormalizedOffset: CGVector(dx: 0.1, dy: 0.5)).tap()
        waitForPage("\(name)-\(run)")
        sleep(1)
    }

    /// iOS's low-memory warning, as `-CraTakesMemoryWarnings` hands it to the app.
    private func runLowOnMemory() {
        CFNotificationCenterPostNotification(CFNotificationCenterGetDarwinNotifyCenter(),
                                             CFNotificationName("cra.test.memory-warning" as CFString), nil, nil, true)
        sleep(4)
    }

    private func loaded(_ name: String, _ count: Int) -> XCUIElement { app.webViews.staticTexts["\(name)-\(run) loaded \(count)"] }

    // promise: #3120
    func testLowMemoryLetsGoOfThePageLeftLongestAndItComesBackWhereItWas() {
        launch(["-CraOpenURL", counted("One"), "-CraSearch", "NO", "-CraTakesMemoryWarnings", "YES"])
        waitForPage("One-\(run)")
        XCTAssertTrue(loaded("One", 1).exists)
        for _ in 0..<3 { app.webViews.firstMatch.swipeUp() }
        sleep(1)
        for name in ["Two", "Three", "Four"] { openCounted(name) }

        runLowOnMemory()
        XCTAssertTrue(loaded("Four", 1).exists, "the page on screen stays")
        keep("page on screen after the warning")

        pick("One")
        XCTAssertTrue(loaded("One", 2).waitForExistence(timeout: 10), "the page left longest was let go, and loads again")
        sleep(2)
        XCTAssertFalse(app.webViews.staticTexts["One-\(run)"].isHittable, "it opens where it was, not at the top")
        XCTAssertTrue(app.webViews.staticTexts["Signed in on load 1"].exists, "what the site kept for this tab came back with it")
        keep("page let go, back where it was")

        pick("Three")
        XCTAssertTrue(loaded("Three", 1).waitForExistence(timeout: 10), "one of the pages used last stays")
    }

    // promise: #3120
    func testLowMemoryKeepsAPageWithTextTypedInIt() {
        launch(["-CraOpenURL", counted("Draft"), "-CraSearch", "NO", "-CraTakesMemoryWarnings", "YES"])
        waitForPage("Draft-\(run)")
        let field = app.webViews.textViews["Note"]
        XCTAssertTrue(field.waitForExistence(timeout: 5))
        field.tap()
        field.typeText("Half a letter")
        app.buttons["Done"].firstMatch.tap()
        sleep(1)
        for name in ["Two", "Three", "Four"] { openCounted(name) }

        runLowOnMemory()

        pick("Draft")
        XCTAssertTrue(loaded("Draft", 1).waitForExistence(timeout: 10), "the page wasn't loaded again")
        XCTAssertEqual(app.webViews.textViews["Note"].value as? String, "Half a letter")
        keep("typed text still there")
    }

    /// A page given a file may still be sending it.
    // promise: #3120
    func testLowMemoryKeepsAPageGivenAPhoto() {
        launch(["-CraOpenURL", counted("Upload"), "-CraSearch", "NO", "-CraTakesMemoryWarnings", "YES"])
        waitForPage("Upload-\(run)")
        app.webViews.buttons["Photo"].firstMatch.tap()
        app.buttons["Photo Library"].firstMatch.tap()
        // By its label, "Photo, <date>": the picker's own icon is an image too.
        let photo = app.scrollViews.images.matching(NSPredicate(format: "label BEGINSWITH 'Photo, '")).firstMatch
        XCTAssertTrue(photo.waitForExistence(timeout: 20))
        keep("photo picker")
        photo.tap()
        // The tick at the top right, wherever iOS names it Add or Done.
        let tick = app.buttons.matching(NSPredicate(format: "label IN {'Add', 'Done', 'Confirm'}")).firstMatch
        XCTAssertTrue(tick.waitForExistence(timeout: 10))
        tick.tap()
        XCTAssertTrue(app.webViews.staticTexts["photo chosen"].waitForExistence(timeout: 20))
        for name in ["Two", "Three", "Four"] { openCounted(name) }

        runLowOnMemory()

        pick("Upload")
        XCTAssertTrue(loaded("Upload", 1).waitForExistence(timeout: 10), "the page wasn't loaded again")
        XCTAssertTrue(app.webViews.staticTexts["photo chosen"].exists)
    }

    /// The app has the download, not the page: it goes on when its page is let go.
    // promise: #3120
    func testADownloadGoesOnWhenItsPageIsLetGo() {
        launch(["-CraOpenURL", counted("File"), "-CraSearch", "NO", "-CraTakesMemoryWarnings", "YES"])
        waitForPage("File-\(run)")
        app.webViews.links["Get file"].tap()
        for name in ["Two", "Three", "Four"] { openCounted(name) }

        runLowOnMemory()

        let toast = app.buttons["download-toast"]
        XCTAssertFalse(toast.exists, "the download ended before the warning")
        XCTAssertTrue(toast.waitForExistence(timeout: 60), "the download ends after its page went")
        XCTAssertTrue(toast.label.contains("File-\(run)"), toast.label)
        pick("File")
        XCTAssertTrue(loaded("File", 2).waitForExistence(timeout: 10), "its page was let go")
    }

    // promise: #3120
    func testLowMemoryKeepsAPageThatPlaysAndOneThatAnswersAForm() {
        launch(["-CraOpenURL", counted("Music"), "-CraSearch", "NO", "-CraTakesMemoryWarnings", "YES"])
        waitForPage("Music-\(run)")
        app.webViews.buttons["Play"].tap()
        XCTAssertTrue(app.webViews.staticTexts["playing"].waitForExistence(timeout: 5))
        openCounted("Order")
        app.webViews.buttons["Send"].tap()
        XCTAssertTrue(loaded("Order", 2).waitForExistence(timeout: 10))
        for name in ["Two", "Three", "Four"] { openCounted(name) }

        runLowOnMemory()

        pick("Music")
        XCTAssertTrue(loaded("Music", 1).exists, "a page that plays wasn't loaded again")
        pick("Order")
        XCTAssertTrue(loaded("Order", 2).exists, "the form wasn't sent again")
        keep("form not sent again")
    }
}
