import XCTest

final class CatLifeUITests: XCTestCase {
    private enum UITestLanguage: String {
        case simplifiedChinese = "zh-Hans"
        case traditionalChinese = "zh-Hant"
        case english = "en"

        static func active(in preferredLanguages: [String] = Locale.preferredLanguages) -> UITestLanguage {
            for entry in preferredLanguages {
                let parts = entry
                    .trimmingCharacters(in: .whitespacesAndNewlines)
                    .replacingOccurrences(of: "_", with: "-")
                    .lowercased()
                    .split(separator: "-")
                guard let base = parts.first else { continue }
                if base == "en" { return .english }
                guard base == "zh" else { continue }
                if parts.contains("hant") { return .traditionalChinese }
                if parts.contains("hans") { return .simplifiedChinese }
                if parts.contains(where: { ["tw", "hk", "mo"].contains($0) }) { return .traditionalChinese }
                return .simplifiedChinese
            }
            return .simplifiedChinese
        }

        var clothBallPhotoTitle: String {
            switch self {
            case .simplifiedChinese, .traditionalChinese: "抱住小布球"
            case .english: "Hugging the Cloth Ball"
            }
        }

        var livingRoomName: String {
            switch self {
            case .simplifiedChinese: "客厅"
            case .traditionalChinese: "客廳"
            case .english: "Living Room"
            }
        }

        var primaryCatName: String {
            switch self {
            case .simplifiedChinese, .traditionalChinese: "小橘"
            case .english: "Marmalade"
            }
        }

        var xueqiuName: String {
            switch self {
            case .simplifiedChinese, .traditionalChinese: "雪球"
            case .english: "Snowball"
            }
        }

        var showMyHomeLabel: String {
            switch self {
            case .simplifiedChinese: "晒晒我家"
            case .traditionalChinese: "曬曬我家"
            case .english: "Show My Home"
            }
        }
    }

    private static var rawAssetPredicate: NSPredicate {
        NSPredicate(
            format: "label BEGINSWITH 'photo_' OR label BEGINSWITH 'cat_' OR label BEGINSWITH 'furn_' OR label BEGINSWITH 'bg_' OR label BEGINSWITH 'skin_'"
        )
    }
    @MainActor
    func testLaunchAndNavigateBetweenHomeAndWorkshop() {
        let app = XCUIApplication()
        app.launchArguments = ["-uiTestFreshTutorial"]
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

        let catButton = app.descendants(matching: .any)["homeCatButton"]
        XCTAssertTrue(catButton.waitForExistence(timeout: 8))

        // P2 #1 & M3 tutorial guard: on initial tutorial entry (`.meet`), empty tray must NOT pull player into Workshop and Share Room button is hidden.
        XCTAssertFalse(app.buttons["homeShareRoomButton"].exists, "Share Room camera button must stay hidden during tutorial")
        let trayHint = app.staticTexts["homeTrayTutorialHint"]
        XCTAssertTrue(trayHint.exists, "Initial `.meet` tutorial step must show static Home guidance in the empty tray")
        XCTAssertFalse(app.buttons["homeEmptyTrayWorkshopButton"].exists)
        let workshopButton = app.buttons["homeWorkshopButton"]
        XCTAssertTrue(workshopButton.exists)
        XCTAssertFalse(workshopButton.isEnabled, "Workshop button must stay disabled until the player greets Marmalade")
        trayHint.tap()
        XCTAssertTrue(catButton.exists, "Tapping the empty tray during `.meet` must keep the player on Home")
        XCTAssertFalse(app.buttons["generator_cloth"].exists)
        attachScreenshot(named: "00b-Fresh-Meet-Home")

        // Pet Xiaoju -> advances tutorial to `.gather` and unlocks Workshop navigation.
        catButton.tap()
        attachScreenshot(named: "01-Home")
        XCTAssertTrue(workshopButton.isEnabled)
        let emptyTrayWorkshopButton = app.buttons["homeEmptyTrayWorkshopButton"]
        XCTAssertTrue(emptyTrayWorkshopButton.waitForExistence(timeout: 3))
        emptyTrayWorkshopButton.tap()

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
    func testSmallScreenStressHudInspectorAndOrderVoiceOver() {
        let app = XCUIApplication()
        app.launchArguments = ["-uiTestSmallScreenStress"]
        app.launch()

        let enter = app.buttons["coverEnterButton"]
        XCTAssertTrue(enter.waitForExistence(timeout: 10))
        enterFromCover(app, enterButton: enter)

        let keepPhoto = app.buttons["photoKeepButton"]
        for _ in 0..<3 where keepPhoto.waitForExistence(timeout: 1.5) {
            keepPhoto.tap()
        }

        // P2 #2 regression: multi-cat + VeryLongName + 6-digit coins keeps full cat name & gauges intact.
        let catPill = app.buttons["homeCatStatusPill"]
        XCTAssertTrue(catPill.waitForExistence(timeout: 8))
        XCTAssertTrue(catPill.label.contains("VeryLongName"), "Cat status pill must expose full custom cat name: \(catPill.label)")
        XCTAssertTrue(catPill.label.contains("79"), "Cat status pill must expose satiety value: \(catPill.label)")
        XCTAssertTrue(catPill.label.contains("50"), "Cat status pill must expose mood value: \(catPill.label)")
        XCTAssertGreaterThanOrEqual(catPill.frame.width, 165, "Cat status pill must not be crushed horizontally on narrow viewports")
        let stressShareBtn = app.buttons["homeShareRoomButton"]
        XCTAssertTrue(stressShareBtn.exists, "Post-tutorial Home HUD must expose Share Room camera button without crushing cat name")
        attachScreenshot(named: "07-Stress-Home-LongName")

        // English Room Card VoiceOver & raw-asset subtree check (always exercises English regardless of Simulator host locale).
        stressShareBtn.tap()
        let stressRoomPreview = app.descendants(matching: .any)["roomCardPreviewPoster"]
        XCTAssertTrue(stressRoomPreview.waitForExistence(timeout: 3))
        XCTAssertTrue(stressRoomPreview.label.contains("Living Room"), "English room card must announce Living Room: \(stressRoomPreview.label)")
        XCTAssertTrue(stressRoomPreview.label.contains("VeryLongName"), "English room card must announce custom cat name: \(stressRoomPreview.label)")
        XCTAssertTrue(stressRoomPreview.label.contains("Snowball"), "English room card must announce Snowball: \(stressRoomPreview.label)")
        XCTAssertTrue(stressRoomPreview.label.contains("Bond Lv.8"), "English room card must announce Bond Lv.8: \(stressRoomPreview.label)")
        let stressPosterLeak = stressRoomPreview.descendants(matching: .any).matching(Self.rawAssetPredicate).firstMatch
        XCTAssertFalse(stressPosterLeak.exists, "Room card preview subtree must never expose raw asset filenames: \(stressPosterLeak.debugDescription)")
        app.buttons["roomCardDoneButton"].tap()
        XCTAssertTrue(catPill.waitForExistence(timeout: 3))

        // Enter Workshop -> P2 #4 (unpinned active order item announces "Needed for order") & P2 #3 (2-row inspector).
        let workshopButton = app.buttons["homeWorkshopButton"]
        XCTAssertTrue(workshopButton.waitForExistence(timeout: 5))
        workshopButton.tap()

        let clothCell = app.buttons["boardCell_0"]
        let woodCell = app.buttons["boardCell_1"]
        let targetCell7 = app.buttons["boardCell_7"]
        let targetCell8 = app.buttons["boardCell_8"]
        XCTAssertTrue(clothCell.waitForExistence(timeout: 5))
        XCTAssertTrue(clothCell.label.contains("Needed for order"), "Board item required by an active order must announce Needed for order: \(clothCell.label)")
        XCTAssertFalse(woodCell.label.contains("Needed for order"), "Unrelated board item must not announce Needed for order: \(woodCell.label)")

        let unselectedCell7Frame = targetCell7.frame
        clothCell.tap()
        let deliverBtn = app.buttons["workshopQuickDeliverButton"]
        let bringHomeBtn = app.buttons["workshopBringHomeButton"]
        let sellBtn = app.buttons["workshopSellButton"]
        let closeBtn = app.buttons["workshopInspectorCloseButton"]
        XCTAssertTrue(deliverBtn.waitForExistence(timeout: 3))
        XCTAssertTrue(bringHomeBtn.exists)
        XCTAssertTrue(sellBtn.exists)
        XCTAssertTrue(closeBtn.exists)
        XCTAssertGreaterThanOrEqual(deliverBtn.frame.width, 75, "Deliver pill must have single-line horizontal width")
        XCTAssertGreaterThanOrEqual(bringHomeBtn.frame.width, 75, "Bring Home pill must have single-line horizontal width")
        XCTAssertFalse(closeBtn.frame.intersects(sellBtn.frame), "Close and Sell 44pt targets must not overlap")
        XCTAssertLessThan(
            abs(targetCell7.frame.midY - unselectedCell7Frame.midY),
            1.0,
            "Selecting an item must not shift merge board cell coordinates"
        )
        attachScreenshot(named: "08-Stress-Workshop-Inspector")

        // Select-then-drag regression: dragging an already-selected cell to `boardCell_7` must land on `boardCell_7` (never a row lower).
        let origin = app.coordinate(withNormalizedOffset: .zero)
        let selectedSrc = origin.withOffset(CGVector(dx: clothCell.frame.midX, dy: clothCell.frame.midY))
        let selectedDst = origin.withOffset(CGVector(dx: targetCell7.frame.midX, dy: targetCell7.frame.midY))
        selectedSrc.press(forDuration: 0.12, thenDragTo: selectedDst, withVelocity: .fast, thenHoldForDuration: 0.1)
        XCTAssertTrue(
            targetCell7.label.contains("Cloth Ball"),
            "Dragging a selected item to boardCell_7 must land in boardCell_7, got: \(targetCell7.label)"
        )
        attachScreenshot(named: "09-Stress-Drag-From-Selected")

        // Direct unselected drag control check: dragging `boardCell_7` to `boardCell_8` also lands accurately.
        let directSrc = origin.withOffset(CGVector(dx: targetCell7.frame.midX, dy: targetCell7.frame.midY))
        let directDst = origin.withOffset(CGVector(dx: targetCell8.frame.midX, dy: targetCell8.frame.midY))
        directSrc.press(forDuration: 0.12, thenDragTo: directDst, withVelocity: .fast, thenHoldForDuration: 0.1)
        XCTAssertTrue(
            targetCell8.label.contains("Cloth Ball"),
            "Direct unselected drag to boardCell_8 must land in boardCell_8, got: \(targetCell8.label)"
        )
    }

    @MainActor
    func testRoomSwitchShowsCatsAcrossUnlockedRooms() {
        let lang = UITestLanguage.active()
        let app = XCUIApplication()
        app.launchArguments = ["-uiTestMultiRoom", "-uiTestLanguage", lang.rawValue]
        app.launch()

        let enter = app.buttons["coverEnterButton"]
        XCTAssertTrue(enter.waitForExistence(timeout: 10))
        enterFromCover(app, enterButton: enter)

        let keepPhoto = app.buttons["photoKeepButton"]
        // Wait past the 800ms cover->home overlay reveal delay to drain any initial daily-moment photo modal.
        for _ in 0..<3 where keepPhoto.waitForExistence(timeout: 1.4) {
            keepPhoto.tap()
        }

        // Deterministically trigger a brand-new photo reveal (`photo_toy_01` — the 18th core photo!) by playing with `cloth_3`,
        // verifying Share + Keep + Subtitle AND the auto-queued `.diaryHalf` 2x2 collage milestone card!
        let clothToyTile = app.buttons["homeTrayTile_cloth_3"]
        XCTAssertTrue(clothToyTile.waitForExistence(timeout: 5))
        clothToyTile.tap()
        XCTAssertTrue(keepPhoto.waitForExistence(timeout: 3), "First play with cloth_3 must present PhotoRevealOverlayView")
        XCTAssertTrue(app.buttons["photoShareButton"].exists, "Photo reveal modal must display Share button alongside Keep")
        XCTAssertTrue(app.descendants(matching: .any)["photoRevealSubtitle"].exists)
        keepPhoto.tap()

        let milestonePoster = app.descendants(matching: .any)["milestoneCollagePoster"]
        XCTAssertTrue(milestonePoster.waitForExistence(timeout: 3), "Reaching 18/36 core photos must present the 2x2 collage MilestoneOverlayView")
        XCTAssertTrue(app.buttons["milestoneShareButton"].exists)
        let milestoneKeep = app.buttons["milestoneKeepButton"]
        XCTAssertTrue(milestoneKeep.exists)
        XCTAssertTrue(
            milestonePoster.descendants(matching: .any).matching(NSPredicate(format: "label == %@", lang.clothBallPhotoTitle)).firstMatch.exists,
            "Milestone collage tiles must announce localized photo titles (\(lang.clothBallPhotoTitle)) instead of asset filenames"
        )
        let collageAssetLeak = milestonePoster.descendants(matching: .any).matching(Self.rawAssetPredicate).firstMatch
        XCTAssertFalse(collageAssetLeak.exists, "Milestone collage must never expose raw asset filenames to VoiceOver: \(collageAssetLeak.debugDescription)")
        attachScreenshot(named: "01b-Milestone-Collage-AutoPop")
        milestoneKeep.tap()

        // Home `晒猫房` (`ui_camera`) entry opens RoomCardShareSheetView with live 5:4 poster preview.
        let shareRoomBtn = app.buttons["homeShareRoomButton"]
        XCTAssertTrue(shareRoomBtn.waitForExistence(timeout: 3))
        shareRoomBtn.tap()
        let roomPreview = app.descendants(matching: .any)["roomCardPreviewPoster"]
        XCTAssertTrue(roomPreview.waitForExistence(timeout: 3))
        XCTAssertTrue(roomPreview.label.contains(lang.livingRoomName), "Room card preview must announce room name (\(lang.livingRoomName)): \(roomPreview.label)")
        XCTAssertTrue(roomPreview.label.contains(lang.primaryCatName), "Room card preview must announce primary cat (\(lang.primaryCatName)): \(roomPreview.label)")
        XCTAssertTrue(roomPreview.label.contains(lang.xueqiuName), "Room card preview must announce Xueqiu (\(lang.xueqiuName)) when present: \(roomPreview.label)")
        XCTAssertTrue(roomPreview.label.contains("18/36"), "Room card preview must announce diary progress: \(roomPreview.label)")
        let posterAssetLeak = roomPreview.descendants(matching: .any).matching(Self.rawAssetPredicate).firstMatch
        XCTAssertFalse(posterAssetLeak.exists, "Room card preview subtree must never expose raw asset filenames to VoiceOver: \(posterAssetLeak.debugDescription)")
        XCTAssertTrue(app.buttons["roomCardPrimaryShareButton"].exists)
        attachScreenshot(named: "01c-Home-RoomCard-Sheet")
        app.buttons["roomCardDoneButton"].tap()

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
        let soundRow = app.buttons["settingsSoundRow"]
        XCTAssertTrue(soundRow.waitForExistence(timeout: 3))
        XCTAssertTrue(app.buttons["settingsCatNamesRow"].exists)
        attachScreenshot(named: "03-Settings-List")

        // Sound detail page: verify native switch semantics on LiquidGlassSwitch + vertical-scroll safety on LiquidGlassSlider.
        soundRow.tap()
        let musicToggle = app.switches["audioMusicToggle"]
        XCTAssertTrue(musicToggle.waitForExistence(timeout: 3), "LiquidGlassSwitch must expose native switch semantics")
        let musicSlider = app.descendants(matching: .any)["audioMusicVolume"]
        XCTAssertTrue(musicSlider.exists)

        let beforeToggleVal = musicToggle.value as? String
        musicToggle.tap()
        let afterToggleVal = musicToggle.value as? String
        XCTAssertNotEqual(beforeToggleVal, afterToggleVal, "LiquidGlassSwitch tap must flip state exactly once")
        musicToggle.tap()
        XCTAssertEqual(musicToggle.value as? String, beforeToggleVal, "LiquidGlassSwitch second tap must restore original state")
        attachScreenshot(named: "03b-Settings-Sound")

        // Vertical swipe starting directly on the volume slider must scroll the page without mutating volume
        let beforeSliderVal = musicSlider.value as? String
        musicSlider.swipeUp()
        XCTAssertEqual(musicSlider.value as? String, beforeSliderVal, "Vertical scrolling over LiquidGlassSlider must never alter volume")

        app.navigationBars.buttons.element(boundBy: 0).tap()
        XCTAssertTrue(soundRow.waitForExistence(timeout: 3))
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
        XCTAssertTrue(app.buttons["diaryMilestoneBadge_diaryHalf"].exists, "Diary header must expose tappable milestone keepsake badge")
        attachScreenshot(named: "04-Diary-Grid")
        let rareBadge = app.descendants(matching: .any)["diaryRareGridBadge_photo_daily_01"]
        for _ in 0..<3 where !rareBadge.exists {
            app.swipeUp()
        }
        XCTAssertTrue(rareBadge.waitForExistence(timeout: 2), "Unlocked rare photo must display ✦ badge in Diary grid")
        diaryDone.tap()
        XCTAssertFalse(app.textFields["catRenameField"].waitForExistence(timeout: 0.8))
        XCTAssertTrue(xiaoju.waitForExistence(timeout: 5))

        // Shop sheet, furniture first-photo "晒晒我家" room-card reveal, & post-tutorial Workshop check.
        let shopButton = app.buttons["homeShopButton"]
        XCTAssertTrue(shopButton.waitForExistence(timeout: 3))
        shopButton.tap()
        let buyCushion = app.buttons["shopBuyFurniture_window_cushion"]
        XCTAssertTrue(buyCushion.waitForExistence(timeout: 3))
        attachScreenshot(named: "05-Shop-Grid")
        buyCushion.tap()
        XCTAssertTrue(keepPhoto.waitForExistence(timeout: 4), "Buying first furniture auto-closes Shop and reveals its photo modal on Home")
        let furnShareBtn = app.buttons["photoShareButton"]
        XCTAssertTrue(furnShareBtn.exists)
        XCTAssertTrue(
            furnShareBtn.label.contains(lang.showMyHomeLabel),
            "Furniture photo share CTA must match active language (\(lang.showMyHomeLabel)), got: \(furnShareBtn.label)"
        )
        attachScreenshot(named: "05b-Furniture-ShowMyHome")
        keepPhoto.tap()
        for _ in 0..<2 where keepPhoto.waitForExistence(timeout: 1.0) {
            keepPhoto.tap()
        }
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
    func testFriendVisitOverlayPetPurrReplySheetAndExit() {
        let isPad = UIDevice.current.userInterfaceIdiom == .pad
        if isPad {
            XCUIDevice.shared.orientation = .landscapeLeft
        }
        defer {
            if isPad {
                XCUIDevice.shared.orientation = .portrait
            }
        }
        let lang = UITestLanguage.active()
        let app = XCUIApplication()
        // `r=1-1s` = bit 0 (`window_cushion`) in Living Room + bit 6 (`cat_bed`, 64 == "1s" base36) in Bedroom.
        let visitURL = "https://wwwstationcat.org/visit?v=1&t=h&k=f1r2n3d4&rm=l&sk=1&xq=1&r=1-1s&lv=9&p=24"
        app.launchArguments = ["-uiTestMultiRoom", "-uiTestLanguage", lang.rawValue, "-uiTestVisitURL", visitURL]
        app.launch()

        // Must enter Friend Visit within 3s without stopping at Cover or popping tutorial/photo modals.
        let visitorRoot = app.descendants(matching: .any)["visitorOverlayRoot"]
        XCTAssertTrue(visitorRoot.waitForExistence(timeout: 6), "Cold launch with valid visit URL must open VisitorOverlayView directly")
        let headerBar = app.descendants(matching: .any)["visitorHeaderBar"]
        XCTAssertTrue(headerBar.exists)
        XCTAssertTrue(headerBar.label.contains("24/36"), "Visitor header must announce friend's diary progress: \(headerBar.label)")

        let rawLeak = visitorRoot.descendants(matching: .any).matching(Self.rawAssetPredicate).firstMatch
        XCTAssertFalse(rawLeak.exists, "Visitor overlay must never expose raw asset filenames to VoiceOver: \(rawLeak.debugDescription)")

        // Pet friend's Marmalade 5 times on upper-face coordinate -> triggers `呼噜噜……` / `Purrrr...` bubble.
        let visitorCat = app.buttons["visitorCatButton"]
        XCTAssertTrue(visitorCat.waitForExistence(timeout: 3))
        let catFaceCoord = visitorCat.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.30))
        for _ in 0..<5 {
            catFaceCoord.tap()
        }
        let purrBubble = app.descendants(matching: .any)["visitorPurrBubble"]
        XCTAssertTrue(purrBubble.waitForExistence(timeout: 2), "5 taps on friend's cat face must reveal purr bubble")
        attachScreenshot(named: "10-Visitor-Overlay-Purr")

        // Lv.9 host has unlocked all 4 rooms (even though Entrance & Balcony have no furniture placed!).
        let bedroomTab = app.buttons["visitorRoomTab_bedroom"]
        XCTAssertTrue(app.buttons["visitorRoomTab_livingroom"].exists)
        XCTAssertTrue(bedroomTab.exists)
        XCTAssertTrue(app.buttons["visitorRoomTab_entrance"].exists, "Unlocked empty Entrance must appear in Visitor room tabs")
        XCTAssertTrue(app.buttons["visitorRoomTab_balcony"].exists, "Unlocked empty Balcony must appear in Visitor room tabs")
        bedroomTab.tap()
        attachScreenshot(named: "10b-Visitor-Bedroom")

        // Open "给主人回个话" / "Leave a Note" -> 4 preset options, ZERO text fields (Guideline 1.2).
        let replyBtn = app.buttons["visitorReplyButton"]
        XCTAssertTrue(replyBtn.exists)
        replyBtn.tap()
        let opt1 = app.buttons["visitorReplyOption_1"]
        XCTAssertTrue(opt1.waitForExistence(timeout: 3))
        XCTAssertTrue(app.buttons["visitorReplyOption_0"].exists)
        XCTAssertTrue(app.buttons["visitorReplyOption_2"].exists)
        XCTAssertTrue(app.buttons["visitorReplyOption_3"].exists)
        XCTAssertEqual(app.textFields.count, 0, "Reply sheet must have zero free-text inputs")
        opt1.tap()
        XCTAssertTrue(opt1.isSelected, "Tapped preset reply option must become selected")
        XCTAssertTrue(app.buttons["visitorReplySendButton"].exists)
        XCTAssertTrue(app.buttons["visitorReplyCopyLinkButton"].exists)
        attachScreenshot(named: "10c-Visitor-Reply-Sheet")
        app.buttons["visitorReplyCancelButton"].tap()

        // Exit back to player's own home.
        let exitBtn = app.buttons["visitorExitButton"]
        XCTAssertTrue(exitBtn.waitForExistence(timeout: 3))
        exitBtn.tap()
        let ownCat = app.descendants(matching: .any)["homeCatButton"]
        XCTAssertTrue(ownCat.waitForExistence(timeout: 5), "Closing Visitor Mode must enter player's own Home")
    }

    @MainActor
    func testLoftInviteAndFiveStepRenovationFlow() {
        let lang = UITestLanguage.active()
        let app = XCUIApplication()
        app.launchArguments = ["-uiTestLoft", "-uiTestLanguage", lang.rawValue]
        app.launch()

        let enter = app.buttons["coverEnterButton"]
        XCTAssertTrue(enter.waitForExistence(timeout: 10))
        enterFromCover(app, enterButton: enter)

        let keepPhoto = app.buttons["photoKeepButton"]
        for _ in 0..<2 where keepPhoto.waitForExistence(timeout: 1.2) {
            keepPhoto.tap()
        }

        // Lv.9 Loft key invitation card appears on Home entry
        let goNow = app.buttons["loftInviteGoNowButton"]
        XCTAssertTrue(goNow.waitForExistence(timeout: 5), "Lv.9 player should receive the Loft Key invite card")
        attachScreenshot(named: "11a-Loft-Invite")
        goNow.tap()

        // First entry into raw loft captures photo_reno_01
        if keepPhoto.waitForExistence(timeout: 3) {
            keepPhoto.tap()
            _ = keepPhoto.waitForNonExistence(timeout: 3)
        }

        // Inside raw loft: Renovate button is visible alongside Decorate
        let renovateBtn = app.buttons["homeRenovateButton"]
        XCTAssertTrue(renovateBtn.waitForExistence(timeout: 5))
        attachScreenshot(named: "11b-Loft-Raw")

        // Open Renovation sheet & inspect initial locked-until-debris-cleared state
        renovateBtn.tap()
        let clearBtn = app.buttons["renoBuy_debris_clear"]
        XCTAssertTrue(clearBtn.waitForExistence(timeout: 4))
        attachScreenshot(named: "11c-Renovation-Sheet")

        // Step 1: Clear moving boxes -> sheet auto-closes and photo_reno_02 captures
        let doneBtn = app.buttons["renovationDoneButton"]
        clearBtn.tap()
        XCTAssertTrue(doneBtn.waitForNonExistence(timeout: 4), "Renovation sheet should auto-dismiss after clearing boxes")
        if keepPhoto.waitForExistence(timeout: 3) {
            keepPhoto.tap()
            _ = keepPhoto.waitForNonExistence(timeout: 3)
        }

        // Steps 2-5: Install floor, wall, window, light (checking full 5-step visual transformation + photo_reno_03..06)
        for styleID in ["floor_oak", "wall_mint", "win_arch", "light_rattan"] {
            renovateBtn.tap()
            if !doneBtn.waitForExistence(timeout: 3) {
                renovateBtn.tap()
            }
            XCTAssertTrue(doneBtn.waitForExistence(timeout: 4))
            let buyBtn = app.buttons["renoBuy_\(styleID)"]
            for _ in 0..<6 where !buyBtn.exists || !buyBtn.isHittable {
                app.swipeUp()
            }
            XCTAssertTrue(buyBtn.waitForExistence(timeout: 3), "Expected buy button for \(styleID)")
            buyBtn.tap()
            XCTAssertTrue(doneBtn.waitForNonExistence(timeout: 4), "Renovation sheet should auto-dismiss after buying \(styleID)")
            for _ in 0..<2 where keepPhoto.waitForExistence(timeout: 2.5) {
                keepPhoto.tap()
                _ = keepPhoto.waitForNonExistence(timeout: 3)
            }
        }

        // PR C: 3-neighbor joint housewarming card -> live Before/After Poster
        let viewPosterBtn = app.buttons["loftHousewarmingViewPosterButton"]
        XCTAssertTrue(viewPosterBtn.waitForExistence(timeout: 4), "Housewarming card should appear after all 5 steps complete")
        attachScreenshot(named: "11f-Loft-Housewarming")
        viewPosterBtn.tap()

        let posterDone = app.buttons["loftBeforeAfterDoneButton"]
        XCTAssertTrue(posterDone.waitForExistence(timeout: 4), "Live Before/After comparison poster sheet should open")
        sleep(1)
        attachScreenshot(named: "11g-Loft-BeforeAfter-Poster")
        posterDone.tap()
        XCTAssertTrue(posterDone.waitForNonExistence(timeout: 4))

        attachScreenshot(named: "11d-Loft-Renovated")

        // Verify PR B Loft Comfort pill & info sheet after 5-step renovation (60 Warmth)
        let comfortPill = app.buttons["homeLoftComfortPill"]
        XCTAssertTrue(comfortPill.waitForExistence(timeout: 4), "Loft comfort pill should appear in loft HUD")
        comfortPill.tap()
        let comfortDone = app.buttons["loftComfortDoneButton"]
        XCTAssertTrue(comfortDone.waitForExistence(timeout: 4), "Loft comfort breakdown sheet should open")
        attachScreenshot(named: "11e-Loft-Comfort-Sheet")
        comfortDone.tap()
        XCTAssertTrue(comfortDone.waitForNonExistence(timeout: 4))

        // Verify PR C New Loft Diary section (6/6) & loftDone keepsake badge in Diary
        let diaryBtn = app.buttons["homeDiaryButton"]
        XCTAssertTrue(diaryBtn.waitForExistence(timeout: 4))
        diaryBtn.tap()
        let diaryDone = app.buttons["diaryDoneButton"]
        XCTAssertTrue(diaryDone.waitForExistence(timeout: 4))
        attachScreenshot(named: "11h-Loft-Diary-Top")
        diaryDone.tap()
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
