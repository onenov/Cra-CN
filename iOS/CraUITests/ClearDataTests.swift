import XCTest

/// App Settings ▸ Clear Browsing Data…'s sheet, as the screen shows it.
final class ClearDataTests: BrowserTestCase {
    /// The screen's colour at `point` (in the window's points).
    private func colour(at point: CGPoint) -> (r: Int, g: Int, b: Int) {
        let window = app.windows.firstMatch
        let shot = window.screenshot().image
        guard let cg = shot.cgImage, let data = cg.dataProvider?.data, let bytes = CFDataGetBytePtr(data) else { return (0, 0, 0) }
        let scale = CGFloat(cg.width) / window.frame.width
        let column = min(cg.width - 1, max(0, Int((point.x - window.frame.minX) * scale)))
        let row = min(cg.height - 1, max(0, Int((point.y - window.frame.minY) * scale)))
        let i = row * cg.bytesPerRow + column * (cg.bitsPerPixel / 8)
        let first = Int(bytes[i]), third = Int(bytes[i + 2])
        let bgra = cg.bitmapInfo.contains(.byteOrder32Little)
        return (bgra ? third : first, Int(bytes[i + 1]), bgra ? first : third)
    }

    private func isGreen(_ c: (r: Int, g: Int, b: Int)) -> Bool { c.g > 120 && c.g > c.r + 50 && c.g > c.b + 50 }

    // promise: #1340
    /// In dark mode the sheet's on switches are green and the Clear button is a green capsule under its white label, as
    /// the settings list's switches are. The sheet took App Settings' text colour (`.tint(.primary)`, white in dark mode):
    /// an on switch was a white pill with no knob to see, and Clear was white text on a white capsule.
    func testTheClearDataSheetIsReadableInDarkMode() {
        // The issue's way in: the tab switcher's gear, then Clear Browsing Data….
        launch(["-CraOpenURL", Self.page("First"), "-CraSearch", "NO", "-CraAppearance", "dark"])
        waitForPage("First")
        app.buttons["bar-tabs"].tap()
        app.buttons["bar-settings"].tap()
        XCTAssertTrue(app.buttons["setting-global-site-settings"].waitForExistence(timeout: 5))
        let row = app.buttons["setting-clear-data"]
        scrollUntilHittable(row)
        row.tap()
        let siteData = app.switches["clear-site-data"]
        XCTAssertTrue(siteData.waitForExistence(timeout: 5))
        keep("clear-data-sheet-dark")
        XCTAssertEqual(siteData.value as? String, "1")

        // The switch sits at the row's trailing end: some of its track is green.
        let frame = siteData.frame
        let track = stride(from: frame.maxX - 90, to: frame.maxX - 10, by: 4).map { colour(at: CGPoint(x: $0, y: frame.midY)) }
        XCTAssertTrue(track.contains(where: isGreen), "an on switch is green: \(track)")

        // The Clear button's capsule, left of its label, is green and not the white of the text on it.
        let clear = app.buttons["clear-confirm"].frame
        let fill = colour(at: CGPoint(x: clear.minX + 16, y: clear.midY))
        XCTAssertTrue(isGreen(fill), "the Clear button is green under its white label: \(fill)")
    }

    // promise: #3232
    /// Clear Browsing Data takes a thrown away tab's Browse for Me answer with it, off the disk: the saved page has the
    /// question in it, and it stayed for good. An answer an earlier version left goes as Cra starts.
    func testClearingTheHistoryTakesBrowseForMesSavedAnswers() throws {
        let data = FileManager.default.temporaryDirectory.appendingPathComponent("Cra-\(UUID().uuidString)", isDirectory: true)
        let answers = data.appendingPathComponent("Browse", isDirectory: true)
        try FileManager.default.createDirectory(at: answers, withIntermediateDirectories: true)
        addTeardownBlock { try? FileManager.default.removeItem(at: data) }
        let left = answers.appendingPathComponent("\(UUID().uuidString).html")
        try Data("left by an earlier version".utf8).write(to: left)
        func saved() -> [String] {
            ((try? FileManager.default.contentsOfDirectory(at: answers, includingPropertiesForKeys: nil)) ?? [])
                .compactMap { try? String(contentsOf: $0, encoding: .utf8) }
        }
        func waitForSaved(_ message: String, _ holds: @escaping ([String]) -> Bool) {
            let done = expectation(for: NSPredicate { _, _ in holds(saved()) }, evaluatedWith: nil)
            XCTAssertEqual(XCTWaiter.wait(for: [done], timeout: 10), .completed, "\(message): \(saved().map { $0.prefix(60) })")
        }

        app.launchArguments = ["-CraDataDir", data.path, "-CraFakeModel", "YES", "-CraOpenURL", Self.page("First"), "-CraSearch", "NO"]
        app.launch()
        waitForPage("First")
        waitForSaved("an answer no tab is left for goes at launch") { $0.isEmpty }
        app.buttons["bar-search"].tap()
        let field = app.textFields["search-field"]
        XCTAssertTrue(field.waitForExistence(timeout: 10))
        field.typeText("pizza ovens")
        let chip = app.buttons["browse-for-me"].firstMatch
        XCTAssertTrue(chip.waitForExistence(timeout: 5))
        chip.tap()
        XCTAssertTrue(app.webViews.staticTexts["About pizza ovens"].waitForExistence(timeout: 15))
        waitForSaved("the answer is saved for its tab") { $0.count == 1 && $0[0].contains("pizza ovens") }

        app.buttons["bar-tabs"].tap()
        let card = app.buttons["tab-card-1"]
        XCTAssertTrue(card.waitForExistence(timeout: 5))
        XCTAssertEqual(card.label, "About pizza ovens")
        card.swipeUp(velocity: .fast)
        XCTAssertTrue(card.waitForNonExistence(timeout: 5), "the answer's tab is thrown away")
        XCTAssertEqual(saved().count, 1, "in the Archive, the tab keeps its answer")

        app.buttons["bar-settings"].tap()
        XCTAssertTrue(app.buttons["setting-global-site-settings"].waitForExistence(timeout: 5))
        let row = app.buttons["setting-clear-data"]
        scrollUntilHittable(row)
        row.tap()
        let history = app.switches["clear-history"]
        XCTAssertTrue(history.waitForExistence(timeout: 5))
        XCTAssertEqual(history.value as? String, "1")
        app.buttons["clear-confirm"].tap()
        waitForSaved("clearing the history takes the answer") { $0.isEmpty }
    }
}
