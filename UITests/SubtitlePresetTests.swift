import XCTest

/// Named subtitle presets in Settings: saved, applied, changed, updated, renamed, deleted and brought back.
final class SubtitlePresetTests: XCTestCase {
    @MainActor
    func testPresetFlowDark() throws { try subtitlePresetFlow(mode: "dark", suffix: "rose-pine") }

    @MainActor
    func testFullListOffersToReplaceDawn() throws {
        let app = openSubtitlePresets(10, mode: "light")
        try snap("subtitle-presets-ten-dawn")
        presetTile("style.preset.netflix", in: app).tap()
        flipBold(in: app)
        tap("style.save", in: app)
        waitForBar("Save Preset", in: app)
        XCTAssertFalse(element("style.name.save", in: app).isEnabled, "An eleventh preset can be saved")
        try snap("subtitle-presets-full-dawn")
        let old = app.buttons.matching(NSPredicate(format: "identifier == 'style.replace' AND label == 'Anime'")).firstMatch
        old.tap()
        XCTAssertEqual(element("style.name.save", in: app).label, "Replace")
        typePresetName("Evening", in: app)
        tap("style.name.save", in: app)
        waitForBar("Subtitle Style", in: app)
        XCTAssertTrue(app.buttons["Evening"].waitForExistence(timeout: 5), "The new preset is not listed")
        XCTAssertFalse(app.buttons["Anime"].exists, "The replaced preset is still listed")
        app.buttons["Undo"].firstMatch.tap()
        XCTAssertTrue(app.buttons["Anime"].waitForExistence(timeout: 5), "Undo did not bring the replaced preset back")
    }
}

/// The same with Increase Contrast on and the text at an accessibility size.
final class SubtitlePresetAccessibilityScreenshots: XCTestCase {
    @MainActor
    func testPresetFlow() throws { try subtitlePresetFlow(mode: "light", suffix: "ax-dawn") }
}

private extension XCTestCase {
    @MainActor
    func openSubtitlePresets(_ count: Int, mode: String) -> XCUIApplication {
        let app = launch(matchSystem: false, fixedMode: mode, dark: "rose-pine", arguments: [
            "-marquee.fakeSignedIn", "YES", "-marquee.uitest.subtitlePresets", String(count),
        ])
        openSettings(in: app)
        reveal("settings.audio", in: app).tap()
        waitForBar("Audio & Subtitles", in: app)
        reveal("subtitles.style", in: app).tap()
        waitForBar("Subtitle Style", in: app)
        return app
    }

    @MainActor
    func flipBold(in app: XCUIApplication) {
        _ = reveal("style.bold", in: app)
        flip("style.bold", in: app)
    }

    /// Back at the presets after a control further down the list.
    @MainActor
    func scrollToPresets(in app: XCUIApplication) {
        let list = element("style.list", in: app)
        for _ in 0..<4 where !app.buttons["Night"].isHittable { list.swipeDown() }
    }

    @MainActor
    func subtitlePresetFlow(mode: String, suffix: String) throws {
        let app = openSubtitlePresets(2, mode: mode)
        presetTile("style.preset.netflix", in: app).tap()
        XCTAssertFalse(element("style.save", in: app).exists, "A built-in preset as it is can be saved")
        flipBold(in: app)
        XCTAssertTrue(element("style.save", in: app).waitForExistence(timeout: 5), "A look of its own cannot be saved")
        try snap("subtitle-presets-offer-\(suffix)")

        tap("style.save", in: app)
        waitForBar("Save Preset", in: app)
        XCTAssertFalse((element("style.name", in: app).value as? String ?? "").isEmpty, "No name is suggested")
        try snap("subtitle-presets-name-\(suffix)")
        typePresetName("Night", in: app)
        XCTAssertEqual(element("style.name.save", in: app).label, "Replace", "A taken name is not offered for replacing")
        try snap("subtitle-presets-taken-\(suffix)")
        typePresetName("Evening", in: app)
        tap("style.name.save", in: app)
        waitForBar("Subtitle Style", in: app)
        XCTAssertFalse(element("style.save", in: app).exists, "The look is offered for saving after it was saved")

        flipBold(in: app)
        XCTAssertTrue(element("style.update", in: app).waitForExistence(timeout: 5), "A changed preset cannot be updated")
        scrollToPresets(in: app)
        XCTAssertEqual(app.buttons["Evening"].value as? String, "Changed")
        try snap("subtitle-presets-changed-\(suffix)")
        tap("style.update", in: app)
        XCTAssertTrue(app.staticTexts["Updated “Evening”"].waitForExistence(timeout: 5), "No word that the preset was updated")

        app.buttons["Options for Evening"].tap()
        app.buttons["Rename"].firstMatch.tap()
        waitForBar("Rename Preset", in: app)
        typePresetName("Late", in: app)
        tap("style.name.save", in: app)
        waitForBar("Subtitle Style", in: app)
        let renamed = app.buttons["Late"]
        XCTAssertTrue(renamed.waitForExistence(timeout: 5), "The preset has not the new name")

        // The second of the shelf, so a menu that belongs to the whole row is caught.
        let night = app.buttons["Night"]
        bringIntoView(night, in: app).press(forDuration: 1.2)
        let delete = app.buttons["Delete"].firstMatch
        XCTAssertTrue(delete.waitForExistence(timeout: 5), "A press and hold opens no actions")
        try snap("subtitle-presets-actions-\(suffix)")
        delete.tap()
        XCTAssertTrue(night.waitForNonExistence(timeout: 5), "The deleted preset is still listed")
        XCTAssertTrue(renamed.exists, "The actions were another preset's")
        try snap("subtitle-presets-deleted-\(suffix)")
        app.buttons["Undo"].firstMatch.tap()
        XCTAssertTrue(night.waitForExistence(timeout: 5), "Undo did not bring the preset back")
    }
}
