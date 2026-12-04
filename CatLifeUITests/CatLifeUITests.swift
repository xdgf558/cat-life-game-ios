import XCTest

final class CatLifeUITests: XCTestCase {
    @MainActor
    func testLaunchAndNavigateBetweenHomeAndWorkshop() {
        let app = XCUIApplication()
        app.launchArguments = ["-useMockAds"]
        app.launch()

        // Cover screen: the game only starts after "open the diary", and footer controls must stay on screen.
        let enter = app.buttons["coverEnterButton"]
        XCTAssertTrue(enter.waitForExistence(timeout: 10))
        let privacy = app.buttons["coverPrivacyButton"]
        XCTAssertTrue(privacy.exists)
        let version = app.staticTexts["coverVersionText"]
        XCTAssertTrue(version.exists)
        XCTAssertLessThanOrEqual(version.frame.maxY, app.frame.maxY, "Cover version text must not clip past the screen bottom")
        attachScreenshot(named: "00-Cover")
        enterFromCover(app, enterButton: enter)

        // Dismiss any queued photo reveal modal if an existing save triggered one
        let keepPhoto = app.buttons["photoKeepButton"]
        for _ in 0..<4 where keepPhoto.waitForExistence(timeout: 1.2) {
            keepPhoto.tap()
        }

        let catButton = app.descendants(matching: .any)["homeCatButton"]
        XCTAssertTrue(catButton.waitForExistence(timeout: 8))
        catButton.tap()
        attachScreenshot(named: "01-Home")

        let diaryButton = app.buttons["homeDiaryButton"]
        if diaryButton.waitForExistence(timeout: 1.5) {
            diaryButton.tap()
            sleep(1)
            attachScreenshot(named: "02-Diary")
            let diaryDone = app.buttons["diaryDoneButton"]
            XCTAssertTrue(diaryDone.waitForExistence(timeout: 3), "Diary sheet must expose a stable Done button identifier")
            diaryDone.tap()
            XCTAssertFalse(app.textFields["catRenameField"].waitForExistence(timeout: 0.8), "Closing Diary must not open the cat rename sheet")
            XCTAssertTrue(catButton.waitForExistence(timeout: 5), "Closing Diary must return to Home")
        }

        let shopButton = app.buttons["homeShopButton"]
        if shopButton.waitForExistence(timeout: 1.5) {
            shopButton.tap()
            sleep(1)
            attachScreenshot(named: "03-Shop")
            app.navigationBars.buttons.element(boundBy: app.navigationBars.buttons.count - 1).tap()
        }

        let workshopButton = app.buttons["homeWorkshopButton"]
        XCTAssertTrue(workshopButton.waitForExistence(timeout: 5))
        workshopButton.tap()

        let toybox = app.buttons["generator_cloth"]
        XCTAssertTrue(toybox.waitForExistence(timeout: 5))
        toybox.tap()
        XCTAssertTrue(app.buttons["boardCell_0"].exists, "Merge board cells must expose VoiceOver button accessibility elements")
        sleep(1)
        attachScreenshot(named: "04-Workshop")

        let homeButton = app.buttons["workshopHomeButton"]
        XCTAssertTrue(homeButton.waitForExistence(timeout: 5))
        homeButton.tap()
        XCTAssertTrue(catButton.waitForExistence(timeout: 5))
    }

    @MainActor
    func testRoomSwitchShowsCatsAcrossUnlockedRooms() {
        let app = XCUIApplication()
        app.launchArguments = ["-uiTestMultiRoom"]
        app.launch()

        let enter = app.buttons["coverEnterButton"]
        XCTAssertTrue(enter.waitForExistence(timeout: 10))
        enterFromCover(app, enterButton: enter)

        let keepPhoto = app.buttons["photoKeepButton"]
        // Wait past the 800ms cover->home overlay reveal delay to drain any initial daily-moment photo modal.
        for _ in 0..<3 where keepPhoto.waitForExistence(timeout: 1.4) {
            keepPhoto.tap()
        }

        // Deterministically trigger a brand-new photo reveal (`photo_toy_01`) by playing with the seeded cloth_3 toy,
        // guaranteeing the Share + Keep + Subtitle assertions execute on every run.
        let clothToyTile = app.buttons["homeTrayTile_cloth_3"]
        XCTAssertTrue(clothToyTile.waitForExistence(timeout: 5))
        clothToyTile.tap()
        XCTAssertTrue(keepPhoto.waitForExistence(timeout: 3), "First play with cloth_3 must present PhotoRevealOverlayView")
        XCTAssertTrue(app.buttons["photoShareButton"].exists, "Photo reveal modal must display Share button alongside Keep")
        XCTAssertTrue(app.descendants(matching: .any)["photoRevealSubtitle"].exists)
        keepPhoto.tap()

        let livingTab = app.buttons["roomTab_livingroom"]
        let bedroomTab = app.buttons["roomTab_bedroom"]
        let entranceTab = app.buttons["roomTab_entrance"]
        XCTAssertTrue(livingTab.waitForExistence(timeout: 8))
        XCTAssertTrue(bedroomTab.exists)
        XCTAssertTrue(entranceTab.exists)

        let xiaoju = app.descendants(matching: .any)["homeCatButton"]
        let xueqiu = app.descendants(matching: .any)["homeXueqiuButton"]
        XCTAssertTrue(xiaoju.waitForExistence(timeout: 5))
        XCTAssertTrue(xueqiu.waitForExistence(timeout: 5))
        XCTAssertTrue(app.buttons["homeRenameCatButton"].exists, "Multi-cat Home HUD must expose an explicit rename button")

        // Settings sheet uses native inset-grouped List while preserving row identifiers.
        let settingsButton = app.buttons["homeSettingsButton"]
        XCTAssertTrue(settingsButton.waitForExistence(timeout: 3))
        settingsButton.tap()
        XCTAssertTrue(app.buttons["settingsSoundRow"].waitForExistence(timeout: 3))
        XCTAssertTrue(app.buttons["settingsCatNamesRow"].exists)
        attachScreenshot(named: "03-Settings-List")
        app.navigationBars.buttons.element(boundBy: app.navigationBars.buttons.count - 1).tap()
        XCTAssertTrue(xiaoju.waitForExistence(timeout: 3))

        // Switch to Bedroom: both Xiaoju and following Xueqiu walk in and stay interactive.
        bedroomTab.tap()
        attachScreenshot(named: "02-Bedroom-Walk")
        sleep(1)
        XCTAssertTrue(xiaoju.waitForExistence(timeout: 3))
        XCTAssertTrue(xueqiu.waitForExistence(timeout: 3))
        attachScreenshot(named: "02b-Bedroom-Settled")

        // Switch to Entrance: Xiaoju walks in, while Xueqiu stays behind in Bedroom.
        entranceTab.tap()
        sleep(1)
        XCTAssertTrue(xiaoju.waitForExistence(timeout: 3))
        XCTAssertFalse(xueqiu.exists)
        attachScreenshot(named: "02c-Entrance-XiaojuOnly")

        // Return to Bedroom: both cats are present again.
        bedroomTab.tap()
        sleep(1)
        XCTAssertTrue(xiaoju.waitForExistence(timeout: 3))
        XCTAssertTrue(xueqiu.waitForExistence(timeout: 3))

        // Post-tutorial Diary sheet: tapping Done must close Diary back to Home rather than opening Cat Rename.
        let diaryButton = app.buttons["homeDiaryButton"]
        XCTAssertTrue(diaryButton.waitForExistence(timeout: 3))
        diaryButton.tap()
        let diaryDone = app.buttons["diaryDoneButton"]
        XCTAssertTrue(diaryDone.waitForExistence(timeout: 3))
        XCTAssertTrue(app.buttons["diaryRenameCatButton"].exists)
        attachScreenshot(named: "04-Diary-Grid")
        let rareBadge = app.descendants(matching: .any)["diaryRareGridBadge_photo_daily_01"]
        for _ in 0..<3 where !rareBadge.exists {
            app.swipeUp()
        }
        XCTAssertTrue(rareBadge.waitForExistence(timeout: 2), "Unlocked rare photo must display ✦ badge in Diary grid")
        diaryDone.tap()
        XCTAssertFalse(app.textFields["catRenameField"].waitForExistence(timeout: 0.8))
        XCTAssertTrue(xiaoju.waitForExistence(timeout: 5))

        // Shop sheet & post-tutorial Workshop visual and navigation check.
        let shopButton = app.buttons["homeShopButton"]
        XCTAssertTrue(shopButton.waitForExistence(timeout: 3))
        shopButton.tap()
        sleep(1)
        attachScreenshot(named: "05-Shop-Grid")
        app.navigationBars.buttons.element(boundBy: app.navigationBars.buttons.count - 1).tap()
        XCTAssertTrue(xiaoju.waitForExistence(timeout: 3))

        let workshopButton = app.buttons["homeWorkshopButton"]
        XCTAssertTrue(workshopButton.waitForExistence(timeout: 3))
        workshopButton.tap()
        XCTAssertTrue(app.buttons["workshopHomeButton"].waitForExistence(timeout: 3))
        attachScreenshot(named: "06-Workshop-Orders")
        app.buttons["workshopHomeButton"].tap()
        for _ in 0..<2 where keepPhoto.waitForExistence(timeout: 0.8) {
            keepPhoto.tap()
        }
        XCTAssertTrue(xiaoju.waitForExistence(timeout: 5))
    }

    @MainActor
    private func enterFromCover(_ app: XCUIApplication, enterButton: XCUIElement) {
        enterButton.tap()
        if enterButton.waitForExistence(timeout: 0.8) {
            enterButton.tap()
        }
    }

    @MainActor
    private func attachScreenshot(named name: String) {
        let attachment = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }
}
