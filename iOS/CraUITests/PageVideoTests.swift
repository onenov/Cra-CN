import XCTest

/// Videos a page starts by itself, as X does in its feed and posts.
final class PageVideoTests: BrowserTestCase {
    // promise: #3307
    /// Safari lets a page start a video that makes no sound and has one with sound wait for a tap. Cra had every video
    /// wait, so X's player asked its muted video to play and stayed on its spinner.
    func testAMutedVideoStartsByItselfAndALoudOneWaits() {
        launch(["-CraOpenURL", fixtureBase + "/videos", "-CraSearch", "NO"])
        waitForPage("Videos")
        let page = app.webViews
        XCTAssertTrue(page.staticTexts["Loud waits for a tap"].waitForExistence(timeout: 10), "a video with sound waits for a tap")
        XCTAssertTrue(page.staticTexts["Muted plays"].waitForExistence(timeout: 10), "a muted video starts by itself")
        XCTAssertTrue(page.staticTexts["Silent plays"].waitForExistence(timeout: 10), "a video without a sound track starts by itself")
    }
}
