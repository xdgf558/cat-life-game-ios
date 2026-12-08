import XCTest
@testable import CatGameCore

final class DiaryM2SystemsTests: XCTestCase {
    private var utcCal: Calendar {
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = TimeZone(secondsFromGMT: 0)!
        return cal
    }

    private func makeUTCDate(year: Int, month: Int, day: Int, hour: Int = 12, minute: Int = 0) -> Int64 {
        var comps = DateComponents()
        comps.calendar = utcCal
        comps.timeZone = utcCal.timeZone
        comps.year = year
        comps.month = month
        comps.day = day
        comps.hour = hour
        comps.minute = minute
        return DayClock.epochMs(comps.date!)
    }

    func testCatalogCountsForM2() {
        XCTAssertEqual(DiaryCatalog.photos.count, 36)
        XCTAssertEqual(DiaryCatalog.xueqiuPhotos.count, 12)
        XCTAssertEqual(DiaryCatalog.duoPhotos.count, 6)
        XCTAssertEqual(DiaryCatalog.albumPhotos.count, 36)
        XCTAssertEqual(DiaryCatalog.festivalPhotos.count, 2)
        XCTAssertEqual(DiaryCatalog.renovationPhotos.count, 6)
        XCTAssertEqual(Set(DiaryCatalog.allPhotoIDs).count, 98)
        XCTAssertEqual(DiaryCatalog.treasures.count, 18)
        XCTAssertEqual(DiaryCatalog.seasonTreasures.count, 12)
        XCTAssertEqual(DiaryCatalog.festivalTreasures.count, 1)
        XCTAssertEqual(DiaryCatalog.carriedTreasures.count, 30)
        XCTAssertEqual(DiaryCatalog.allTreasures.count, 31)
        XCTAssertEqual(DiaryCatalog.giftFurnitureIDs.count, 3)
        XCTAssertEqual(DiaryCatalog.themeShopFurniture.count, 16)
        XCTAssertEqual(DiaryCatalog.roomSkins.count, 4)
    }

    func testM1SaveDecodesCleanlyIntoM2WithStoryBackpayAndValidation() async throws {
        let t0 = makeUTCDate(year: 2026, month: 11, day: 27, hour: 12)
        var state = DiaryGameState.fresh(now: t0, calendar: utcCal)
        state.tutorialActive = false
        state.coins = 50
        state.orders.customerProgress[.ajian] = 35 // qualifies for 10, 20, 35 (backpay 150)

        // Strip M2-only keys and set schemaVersion = 1 to simulate a real M1 (2.0.0 build 70) save file.
        let encoded = try JSONEncoder().encode(state)
        var root = try XCTUnwrap(JSONSerialization.jsonObject(with: encoded) as? [String: Any])
        root["schemaVersion"] = 1
        var home = try XCTUnwrap(root["home"] as? [String: Any])
        for key in ["stray", "skinsOwned", "activeSkin", "basket", "outing", "pendingArrival",
                    "treasures", "outingsToday", "outingsDay", "recallUsedToday", "awaySatiety", "awayMood"] {
            home.removeValue(forKey: key)
        }
        root["home"] = home
        var orders = try XCTUnwrap(root["orders"] as? [String: Any])
        for key in ["storiesSeen", "weekendOrder", "weekendDoneWeek", "storyBackpay"] {
            orders.removeValue(forKey: key)
        }
        root["orders"] = orders

        let m1Data = try JSONSerialization.data(withJSONObject: root)
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: dir) }
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let repo = DiarySaveRepository(directory: dir)
        try m1Data.write(to: repo.saveURL, options: .atomic)

        let loaded = try await repo.loadOrCreate(now: DayClock.date(fromEpochMs: t0), calendar: utcCal)
        XCTAssertTrue(loaded.isValid)
        XCTAssertEqual(loaded.schemaVersion, DiaryGameState.currentSchemaVersion)
        XCTAssertEqual(loaded.schemaVersion, DiaryGameState.currentSchemaVersion, "Current release must persist an independent schemaVersion so older builds refuse to overwrite it")
        XCTAssertEqual(loaded.home.activeSkin, .defaultSkin)
        XCTAssertEqual(loaded.home.skinsOwned, [.defaultSkin])
        XCTAssertEqual(loaded.orders.storiesSeen, ["ajian:10", "ajian:20", "ajian:35"])
        XCTAssertEqual(loaded.orders.storyBackpay, 150)

        let engine = DiaryGameEngine(state: loaded, calendar: utcCal)
        let backpay = engine.takeStoryBackpay(now: t0)
        XCTAssertEqual(backpay.value, 150)
        XCTAssertEqual(engine.state.coins, 200)
        XCTAssertEqual(engine.state.orders.storyBackpay, 0)
        // Second call is idempotent (0).
        XCTAssertEqual(engine.takeStoryBackpay(now: t0).value, 0)

        // Saving upgraded state writes schemaVersion == 2 and preserves M2 progress without paying backpay again.
        var m2State = engine.state
        m2State.coins = 650
        m2State.home.skinsOwned = [.defaultSkin, .honey]
        m2State.home.activeSkin = .honey
        m2State.home.treasures[.ginkgo] = TreasureRecord(count: 2, firstAt: t0, lastAt: t0)
        try await repo.save(m2State, now: DayClock.date(fromEpochMs: t0 + 600_000))

        let savedRaw = try Data(contentsOf: repo.saveURL)
        let savedJSON = try XCTUnwrap(JSONSerialization.jsonObject(with: savedRaw) as? [String: Any])
        XCTAssertEqual(savedJSON["schemaVersion"] as? Int, DiaryGameState.currentSchemaVersion)

        // An older build only supports lower schemaVersion, so a newer schemaVersion triggers unsupportedSchemaVersion without overwriting.
        let reloadedM2 = try await repo.loadOrCreate(now: DayClock.date(fromEpochMs: t0 + 700_000), calendar: utcCal)
        XCTAssertEqual(reloadedM2.coins, 650)
        XCTAssertEqual(reloadedM2.orders.storyBackpay, 0)
        XCTAssertEqual(reloadedM2.home.activeSkin, .honey)
        XCTAssertEqual(DiaryOuting.treasureTimes(reloadedM2, id: .ginkgo), 2)

        // Corrupt v2 save missing `storiesSeen` must fail decoding and recover backup instead of repaying backpay!
        var nextM2 = reloadedM2
        nextM2.updatedAt = t0 + 1_200_000
        try await repo.save(nextM2, now: DayClock.date(fromEpochMs: t0 + 1_200_000))
        var corruptV2 = savedJSON
        var corruptOrders = try XCTUnwrap(corruptV2["orders"] as? [String: Any])
        corruptOrders.removeValue(forKey: "storiesSeen")
        corruptV2["orders"] = corruptOrders
        try JSONSerialization.data(withJSONObject: corruptV2).write(to: repo.saveURL, options: .atomic)

        let recovered = try await repo.loadOrCreate(now: DayClock.date(fromEpochMs: t0 + 1_300_000), calendar: utcCal)
        let disp = await repo.lastLoadDisposition
        XCTAssertEqual(disp, .recoveredBackup)
        XCTAssertEqual(recovered.coins, 650)
        XCTAssertEqual(recovered.orders.storyBackpay, 0)
        XCTAssertEqual(recovered.home.activeSkin, .honey)
    }

    func testLayoutPlacementBoundsFlipStoreAndReset() {
        let t0 = makeUTCDate(year: 2026, month: 11, day: 27, hour: 12)
        var state = DiaryGameState.fresh(now: t0, calendar: utcCal)
        state.tutorialActive = false
        state.primaryCat.level = 8
        state.home.furnitureOwned = [.windowCushion, .catBed]
        DiaryLayout.placeNewFurniture(&state, id: .windowCushion)
        DiaryLayout.placeNewFurniture(&state, id: .catBed)

        // Move windowCushion to balcony with out-of-bounds coords -> clamped inside balcony floor bounds.
        let placed = DiaryLayout.placeFurniture(&state, id: .windowCushion, room: .balcony, x: 5.0, bottom: -1.0)
        if case .placed(let item) = placed {
            let b = DiaryLayout.bounds(for: .balcony, layer: .floor)
            XCTAssertEqual(item.room, .balcony)
            XCTAssertEqual(item.x, b.maxX, accuracy: 0.0001)
            XCTAssertEqual(item.bottom, b.minY, accuracy: 0.0001)
        } else {
            XCTFail("Expected placement on unlocked balcony")
        }

        XCTAssertEqual(DiaryLayout.toggleFurnitureFlip(&state, id: .windowCushion), .flipped(true))
        XCTAssertEqual(DiaryLayout.storeFurniture(&state, id: .catBed), .stored)
        XCTAssertEqual(DiaryLayout.storedFurniture(in: state), [.catBed])

        // Reset bedroom restores catBed from storage to bedroom default!
        DiaryLayout.resetRoomLayout(&state, room: .bedroom)
        XCTAssertEqual(DiaryLayout.placement(of: .catBed, in: state)?.room, .bedroom)
        XCTAssertTrue(DiaryLayout.storedFurniture(in: state).isEmpty)

        // Reset livingroom pulls windowCushion back from balcony and resets flip.
        DiaryLayout.resetRoomLayout(&state, room: .livingroom)
        let restored = DiaryLayout.placement(of: .windowCushion, in: state)
        XCTAssertEqual(restored?.room, .livingroom)
        XCTAssertEqual(restored?.flip, false)
    }

    func testThemesNightSaleQuotedPriceAndWageOfferInvalidation() {
        let saleTime = makeUTCDate(year: 2026, month: 11, day: 27, hour: 22, minute: 30)
        let afterMidnight = makeUTCDate(year: 2026, month: 11, day: 28, hour: 0, minute: 5)
        XCTAssertTrue(DiaryThemes.isNightSaleTime(now: saleTime, calendar: utcCal))
        XCTAssertFalse(DiaryThemes.isNightSaleTime(now: afterMidnight, calendar: utcCal))

        let saleGoods = DiaryThemes.nightSale(now: saleTime, calendar: utcCal)
        XCTAssertTrue((1...3).contains(saleGoods.count))
        // Pick a concrete night-sale furniture item (find a day where a winter/spring item is on sale).
        var targetFurn: FurnitureID?
        var targetSaleTime = saleTime
        for dayOffset in 0..<10 {
            let candidateTime = saleTime + Int64(dayOffset) * DayClock.dayMs
            for good in DiaryThemes.nightSale(now: candidateTime, calendar: utcCal) {
                if case .furniture(let id) = good, DiaryCatalog.furnitureDef(id)?.xueqiuLevel == nil {
                    targetFurn = id
                    targetSaleTime = candidateTime
                    break
                }
            }
            if targetFurn != nil { break }
        }
        guard let furnID = targetFurn, let basePrice = DiaryCatalog.furnitureDef(furnID)?.price else {
            return XCTFail("Expected a themed furniture item on night sale")
        }
        let discounted = DiaryThemes.priceNow(furniture: furnID, now: targetSaleTime, calendar: utcCal)
        XCTAssertLessThan(discounted, basePrice)

        var state = DiaryGameState.fresh(now: targetSaleTime, calendar: utcCal)
        state.tutorialActive = false
        state.primaryCat.level = 8
        state.coins = discounted
        state.orders.completedTotal = 5
        state.home.wishlist = furnID

        // Trying to buy after midnight with the stale discounted quote must fail with priceChanged!
        let nextDayTime = targetSaleTime + 2 * DayClock.hourMs
        let buyRes = DiaryOrders.buyFurniture(&state, id: furnID, now: nextDayTime, quoted: discounted, calendar: utcCal)
        XCTAssertEqual(buyRes, .priceChanged(basePrice))
        XCTAssertEqual(state.coins, discounted)

        // Small wage offer granted only because night-sale discount made it reachable becomes invalid after midnight!
        state.coins = discounted - 10
        let smallOrder = CustomerOrder(id: "o9", customer: .ajian, items: [MergeItem(chain: .cloth, level: 3)], wage: 10)
        var adCfg = AdRemoteConfig.default
        adCfg.adEnabled = true
        let offer = DiaryAds.wageOffer(state, order: smallOrder, config: adCfg, now: targetSaleTime, calendar: utcCal)
        XCTAssertNotNil(offer)
        XCTAssertTrue(DiaryAds.wageOfferStillValid(state, offer: offer!, config: adCfg, now: targetSaleTime, calendar: utcCal))
        XCTAssertEqual(DiaryAds.wageOfferInvalidReason(state, offer: offer!, config: adCfg, now: nextDayTime, calendar: utcCal), .priceUp)

        // Room skin purchase & equip
        state.coins = 1000
        let skinBuy = DiaryThemes.buyRoomSkin(&state, id: .honey, now: nextDayTime, calendar: utcCal)
        XCTAssertEqual(skinBuy, .applied(skin: .honey, price: 800))
        XCTAssertEqual(state.home.activeSkin, .honey)
        XCTAssertEqual(DiaryThemes.equipRoomSkin(&state, id: .defaultSkin), .applied(skin: .defaultSkin, price: 0))
        XCTAssertEqual(state.home.activeSkin, .defaultSkin)
    }

    func testOutingBasketAwaySettlementTreasuresAndRecall() {
        let tStart = makeUTCDate(year: 2026, month: 11, day: 27, hour: 10)
        var state = DiaryGameState.fresh(now: tStart, calendar: utcCal)
        state.tutorialActive = false
        state.primaryCat.level = 6 // unlocks Entrance + Outing
        state.home.toys = [OwnedToy(item: MergeItem(chain: .cloth, level: 4), usesLeft: 2)]
        state.home.food = [MergeItem(chain: .food, level: 4)]

        // Pack toy, then swap with food -> toy returns preserving usesLeft == 2!
        XCTAssertEqual(DiaryOuting.packBasket(&state, source: .toy, index: 0), .updated(MergeItem(chain: .cloth, level: 4)))
        XCTAssertTrue(state.home.toys.isEmpty)
        XCTAssertEqual(DiaryOuting.packBasket(&state, source: .food, index: 0), .updated(MergeItem(chain: .food, level: 4)))
        XCTAssertEqual(state.home.toys.first?.usesLeft, 2)

        // Find a departure timestamp where Xiaoju departs and returns after 6 hours away.
        var returned: OutingArrival?
        for offsetMin in stride(from: 0, through: 120, by: 5) {
            var copy = state
            let leaveAt = tStart + Int64(offsetMin) * DayClock.minuteMs
            copy.home.lastVisitAt = leaveAt
            copy.home.awaySatiety = 80
            copy.home.awayMood = 60
            let settled = DiaryOuting.settleAway(&copy, now: leaveAt + 6 * DayClock.hourMs, calendar: utcCal)
            if let arr = settled.arrived {
                returned = arr
                XCTAssertNil(copy.home.basket, "Packed food should be taken on outing")
                XCTAssertEqual(DiaryOuting.treasureCount(copy), 1)
                XCTAssertNotNil(copy.home.pendingArrival)
                XCTAssertNotNil(DiaryOuting.claimArrival(&copy))
                XCTAssertNil(copy.home.pendingArrival)
                break
            }
        }
        XCTAssertNotNil(returned, "Expected Xiaoju to depart & return across deterministic seeds")

        // Recall while out: works once per day, resets next day.
        state.home.outing = OutingState(departAt: tStart, returnAt: tStart + 2 * DayClock.hourMs, packedItem: nil, spot: .alley)
        XCTAssertEqual(DiaryHome.pet(&state, now: tStart + 10_000), .failed(.outing))
        XCTAssertEqual(DiaryOuting.recallCat(&state, now: tStart + 10_000), .recalled)
        XCTAssertNil(state.home.outing)
        XCTAssertTrue(state.home.recallUsedToday)
        state.home.outing = OutingState(departAt: tStart, returnAt: tStart + 2 * DayClock.hourMs, packedItem: nil, spot: .alley)
        XCTAssertEqual(DiaryOuting.recallCat(&state, now: tStart + 20_000), .failed(.usedToday))
        _ = state.rollDay(now: tStart + DayClock.dayMs, calendar: utcCal)
        XCTAssertFalse(state.home.recallUsedToday)
    }

    func testXueqiuStrayAdoptionAndSoloPhotos() {
        var t = makeUTCDate(year: 2026, month: 11, day: 27, hour: 10)
        var state = DiaryGameState.fresh(now: t, calendar: utcCal)
        state.tutorialActive = false
        state.primaryCat.level = 7 // unlocks Stray Xueqiu

        // Visit 1: no food required, Xueqiu peeks.
        let arr1 = DiaryAdoption.settleStray(&state, now: t)
        XCTAssertEqual(arr1, StrayArrival(trust: 0, ate: nil))
        guard case .met(let trust1, _, let adopted1, _, _) = DiaryAdoption.interactStray(&state, now: t) else {
            return XCTFail("Expected trust 1")
        }
        XCTAssertEqual(trust1, 1)
        XCTAssertFalse(adopted1)

        // Cooldown blocks early revisit even with food.
        state.home.basket = BasketItem(item: MergeItem(chain: .food, level: 3))
        XCTAssertNil(DiaryAdoption.settleStray(&state, now: t + DayClock.hourMs))

        // Visits 2..5 with food every 4 hours -> adopts on 5th interaction and unlocks photo_xq_01!
        for step in 2...5 {
            t += 4 * DayClock.hourMs
            state.home.basket = BasketItem(item: MergeItem(chain: .food, level: 3))
            let arr = DiaryAdoption.settleStray(&state, now: t)
            XCTAssertNotNil(arr)
            XCTAssertNil(state.home.basket, "Xueqiu eats basket food on arrival")
            guard case .met(let trust, _, let adopted, let photos, _) = DiaryAdoption.interactStray(&state, now: t) else {
                return XCTFail("Expected interaction \(step)")
            }
            XCTAssertEqual(trust, step)
            if step < 5 {
                XCTAssertFalse(adopted)
            } else {
                XCTAssertTrue(adopted)
                XCTAssertNotNil(state.cats[.xueqiu])
                XCTAssertNil(state.home.stray)
                XCTAssertTrue(photos.contains("photo_xq_01"))
            }
        }
        // Core diary progress remains unaffected by Xueqiu photos.
        XCTAssertEqual(DiaryHome.photoProgress(state).got, 0)
        XCTAssertEqual(DiaryHome.extraPhotoProgress(state).got, 1)
    }

    func testTreasureAlbumUnlockAndGregorianSeasonChecks() {
        // Use a non-Gregorian calendar (Japanese) to verify month/day season checks stay accurate!
        var jpCal = Calendar(identifier: .japanese)
        jpCal.timeZone = TimeZone(secondsFromGMT: 0)!
        let springNoon = makeUTCDate(year: 2026, month: 4, day: 15, hour: 12)
        let nightTime = makeUTCDate(year: 2026, month: 4, day: 15, hour: 23)

        var state = DiaryGameState.fresh(now: springNoon, calendar: jpCal)
        state.tutorialActive = false
        XCTAssertFalse(DiaryAlbum.isOpen(state))

        for photo in DiaryCatalog.photos {
            state.addPhoto(photo.id, now: springNoon)
        }
        XCTAssertTrue(DiaryAlbum.isOpen(state))

        let springPhoto = DiaryCatalog.albumPhotoDef("photo_season_01")!
        XCTAssertTrue(DiaryAlbum.reqMet(state, photo: springPhoto, now: springNoon, calendar: jpCal))
        XCTAssertFalse(DiaryAlbum.reqMet(state, photo: springPhoto, now: nightTime, calendar: jpCal))

        // Dream photo requires asleep (night + not hungry) & happy (>= 80).
        let dreamPhoto = DiaryCatalog.albumPhotoDef("photo_dream_01")!
        state.primaryCat.satiety = 80
        state.primaryCat.mood = 85
        XCTAssertTrue(DiaryAlbum.reqMet(state, photo: dreamPhoto, now: nightTime, calendar: jpCal))
        var rng = SequenceRNG([0.01, 0.0]) // falls in dream bucket (< 0.04)
        let rolled = DiaryAlbum.rollAlbumPhoto(&state, now: nightTime, rng: &rng, calendar: jpCal)
        XCTAssertEqual(rolled, "photo_dream_01")
    }

    func testWeekendOrderDeliveryAndCustomerStories() {
        // 2026-11-28 is a Saturday!
        let sat = makeUTCDate(year: 2026, month: 11, day: 28, hour: 14)
        let mon = makeUTCDate(year: 2026, month: 11, day: 30, hour: 10)
        XCTAssertTrue(DayClock.isWeekend(dayKey: 20_261_128))
        XCTAssertFalse(DayClock.isWeekend(dayKey: 20_261_130))
        XCTAssertEqual(DayClock.weekKey(for: 20_261_128), 20_261_123)

        var state = DiaryGameState.fresh(now: sat, calendar: utcCal)
        state.tutorialActive = false
        state.primaryCat.level = 7
        DiaryOrders.syncWeekendOrder(&state)
        let weekend = try! XCTUnwrap(state.orders.weekendOrder)
        XCTAssertEqual(weekend.id, "w20261123")
        XCTAssertEqual(weekend.items.count, 2)

        // Put required items on board & set customer progress to 34 so weekend delivery triggers story #3 (+150 coins)!
        state.orders.customerProgress[weekend.customer] = 34
        for (idx, item) in weekend.items.enumerated() {
            state.board.cells[idx] = item
        }
        let engine = DiaryGameEngine(state: state, calendar: utcCal)
        let out = engine.deliverWeekendOrder(expectedID: weekend.id, now: sat)
        guard case .delivered(_, let wage, _, let story) = out.value else {
            return XCTFail("Expected weekend delivery")
        }
        XCTAssertEqual(story?.milestone, 35)
        XCTAssertEqual(story?.bonusCoins, 150)
        XCTAssertEqual(engine.state.coins, wage + 150)
        XCTAssertNil(engine.state.orders.weekendOrder)
        XCTAssertEqual(engine.state.orders.weekendDoneWeek, 20_261_123)

        // Next Monday clears weekendOrder cleanly.
        _ = engine.refreshDay(now: mon)
        XCTAssertNil(engine.state.orders.weekendOrder)
    }

    func testInvalidM2FieldsFailValidation() {
        let t0 = makeUTCDate(year: 2026, month: 11, day: 27, hour: 12)
        var s1 = DiaryGameState.fresh(now: t0, calendar: utcCal)
        s1.home.outing = OutingState(departAt: t0 + 10_000, returnAt: t0, packedItem: nil, spot: .alley)
        XCTAssertFalse(s1.isValid, "returnAt < departAt must be rejected")

        var s2 = DiaryGameState.fresh(now: t0, calendar: utcCal)
        s2.home.activeSkin = .honey // not in skinsOwned
        XCTAssertFalse(s2.isValid, "Active unowned room skin must be rejected")

        var s3 = DiaryGameState.fresh(now: t0, calendar: utcCal)
        s3.home.awaySatiety = .nan
        XCTAssertFalse(s3.isValid, "Non-finite awaySatiety must be rejected")

        var s4 = DiaryGameState.fresh(now: t0, calendar: utcCal)
        s4.home.stray = StrayState(trust: 99, lastSeenAt: nil, present: true, ate: nil)
        XCTAssertFalse(s4.isValid, "Out-of-range stray trust must be rejected")
    }

    func testExpiredWeekendOrderClearsTargetAndBlocksMaterialAd() throws {
        // 2026-11-29 23:59:30 UTC (Sunday) -> +60s = 2026-11-30 00:00:30 UTC (Monday, < 1 energy tick).
        let sun = makeUTCDate(year: 2026, month: 11, day: 29, hour: 23, minute: 59) + 30_000
        let mon = sun + 60_000

        var state = DiaryGameState.fresh(now: sun, calendar: utcCal)
        state.tutorialActive = false
        state.primaryCat.level = 7
        state.orders.completedTotal = 5
        state.energy.current = 0
        state.energy.updatedAt = sun
        // Fill regular active orders with items from another chain so auto-target won't mask the expired weekend order.
        DiaryOrders.syncWeekendOrder(&state)
        let weekend = try XCTUnwrap(state.orders.weekendOrder)
        let targetItem = try XCTUnwrap(weekend.items.first)
        let otherChain: MergeChain = targetItem.chain == .cloth ? .wood : .cloth
        state.orders.active = [
            CustomerOrder(id: "o1", customer: .ajian, items: [MergeItem(chain: otherChain, level: 4)], wage: 20)
        ]
        // Leave exactly 1 base unit short of `targetItem` so Sunday material ad offers count == 1.
        let unitsNeeded = targetItem.energyValue - 1
        var remaining = unitsNeeded
        var cellIdx = 0
        for lvl in stride(from: targetItem.level - 1, through: 1, by: -1) {
            let unitVal = MergeItem(chain: targetItem.chain, level: lvl).energyValue
            while remaining >= unitVal {
                state.board.cells[cellIdx] = MergeItem(chain: targetItem.chain, level: lvl)
                cellIdx += 1
                remaining -= unitVal
            }
        }
        DiaryOrders.setTarget(&state, item: targetItem, orderID: weekend.id)

        var adCfg = AdRemoteConfig.default
        adCfg.adEnabled = true
        let sundayOffer = DiaryAds.materialOffer(state, config: adCfg, now: sun)
        XCTAssertEqual(sundayOffer?.orderID, weekend.id)
        XCTAssertEqual(sundayOffer?.count, 1)

        // Monday arrives -> syncWeekendOrder clears weekendOrder AND clears the associated target!
        let engine = DiaryGameEngine(state: state, adConfig: adCfg, calendar: utcCal)
        _ = engine.refreshDay(now: mon)
        XCTAssertNil(engine.state.orders.weekendOrder)
        XCTAssertNil(engine.state.target, "Expiring weekend order must clear its craft target")
        XCTAssertNil(engine.materialOfferFor(chain: targetItem.chain, now: mon).value)

        // Defense-in-depth: even with a stale target pointing to an expired weekend order, materialOffer and startAd must reject it!
        var staleState = engine.state
        staleState.energy.current = 0
        staleState.energy.updatedAt = mon
        DiaryOrders.setTarget(&staleState, item: targetItem, orderID: weekend.id)
        XCTAssertNil(DiaryAds.materialOffer(staleState, config: adCfg, now: mon))

        if let sundayOffer {
            let staleEngine = DiaryGameEngine(state: staleState, adConfig: adCfg, calendar: utcCal)
            XCTAssertNil(staleEngine.startAd(offer: .material(sundayOffer), now: mon).value)
        }
    }

    func testRepeatTreasureArrivalReportsActualClampedMoodGain() {
        let departAt = makeUTCDate(year: 2026, month: 11, day: 28, hour: 10)
        let returnAt = makeUTCDate(year: 2026, month: 11, day: 28, hour: 12)
        let outing = OutingState(departAt: departAt, returnAt: returnAt, packedItem: nil, spot: .garden)

        func runArrival(initialMood: Double) -> (arrival: OutingArrival, finalMood: Double) {
            var state = DiaryGameState.fresh(now: departAt, calendar: utcCal)
            state.tutorialActive = false
            state.primaryCat.level = 6
            state.primaryCat.mood = initialMood
            // Pre-own every treasure so whichever treasure is rolled is guaranteed to be a repeat treasure.
            for id in TreasureID.allCases {
                state.home.treasures[id] = TreasureRecord(count: 1, firstAt: departAt - DayClock.dayMs, lastAt: nil)
            }
            let arrival = DiaryOuting.arrive(&state, outing: outing, calendar: utcCal)
            return (arrival, state.primaryCat.mood)
        }

        let nearCap = runArrival(initialMood: 99.0)
        XCTAssertEqual(nearCap.finalMood, 100.0, accuracy: 0.0001)
        XCTAssertEqual(nearCap.arrival.bonusMood, 1.0, accuracy: 0.0001)

        let atCap = runArrival(initialMood: 100.0)
        XCTAssertEqual(atCap.finalMood, 100.0, accuracy: 0.0001)
        XCTAssertEqual(atCap.arrival.bonusMood, 0.0, accuracy: 0.0001)

        let normal = runArrival(initialMood: 80.0)
        XCTAssertEqual(normal.finalMood, 85.0, accuracy: 0.0001)
        XCTAssertEqual(normal.arrival.bonusMood, 5.0, accuracy: 0.0001)
    }

    func testDamagedV2SaveMissingHomeOrOrderFieldsRecoversBackup() async throws {
        let t0 = makeUTCDate(year: 2026, month: 11, day: 28, hour: 12)
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: dir) }
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let repo = DiarySaveRepository(directory: dir)

        var good = DiaryGameState.fresh(now: t0, calendar: utcCal)
        good.tutorialActive = false
        good.coins = 650
        good.home.skinsOwned = [.defaultSkin, .honey]
        good.home.activeSkin = .honey
        good.home.treasures[.ginkgo] = TreasureRecord(count: 2, firstAt: t0, lastAt: t0)
        try await repo.save(good, now: DayClock.date(fromEpochMs: t0))
        // Second save > 5 min later rotates intact `good` snapshot into backupURL.
        var newer = good
        newer.coins = 700
        try await repo.save(newer, now: DayClock.date(fromEpochMs: t0 + 600_000))

        let validData = try Data(contentsOf: repo.saveURL)
        let validJSON = try XCTUnwrap(JSONSerialization.jsonObject(with: validData) as? [String: Any])

        // Removing OR nulling ANY required v2 key in home or orders must fail decoding and recover backup!
        let homeCases: [(String, Bool)] = [
            ("treasures", false), ("treasures", true),
            ("skinsOwned", false), ("activeSkin", false),
            ("outingsToday", false), ("outingsDay", false), ("recallUsedToday", false)
        ]
        for (key, setNull) in homeCases {
            var broken = validJSON
            var home = try XCTUnwrap(broken["home"] as? [String: Any])
            if setNull { home[key] = NSNull() } else { home.removeValue(forKey: key) }
            broken["home"] = home
            try JSONSerialization.data(withJSONObject: broken).write(to: repo.saveURL, options: .atomic)

            let recovered = try await repo.loadOrCreate(now: DayClock.date(fromEpochMs: t0 + 700_000), calendar: utcCal)
            let disp = await repo.lastLoadDisposition
            XCTAssertEqual(disp, .recoveredBackup, "Expected backup recovery when home.\(key) is \(setNull ? "null" : "missing")")
            XCTAssertEqual(recovered.coins, 650)
            XCTAssertEqual(recovered.home.activeSkin, .honey)
            XCTAssertEqual(DiaryOuting.treasureTimes(recovered, id: .ginkgo), 2)
        }

        // Null or missing `orders.storyBackpay` in a v2 save must also trigger backup recovery!
        var brokenOrdersRoot = validJSON
        var brokenOrders = try XCTUnwrap(brokenOrdersRoot["orders"] as? [String: Any])
        brokenOrders["storyBackpay"] = NSNull()
        brokenOrdersRoot["orders"] = brokenOrders
        try JSONSerialization.data(withJSONObject: brokenOrdersRoot).write(to: repo.saveURL, options: .atomic)

        let recoveredOrders = try await repo.loadOrCreate(now: DayClock.date(fromEpochMs: t0 + 800_000), calendar: utcCal)
        let dispOrders = await repo.lastLoadDisposition
        XCTAssertEqual(dispOrders, .recoveredBackup)
        XCTAssertEqual(recoveredOrders.coins, 650)
    }

    func testWeekendOrderRetryOnNextWeekendPreservesBothWeeks() throws {
        // Week 1 Sunday: 2026-11-29 (weekKey 20261123) -> Week 2 Saturday: 2026-12-05 (weekKey 20261130).
        let week1Sun = makeUTCDate(year: 2026, month: 11, day: 29, hour: 23, minute: 59)
        let week2Sat = makeUTCDate(year: 2026, month: 12, day: 5, hour: 12, minute: 0)

        var state = DiaryGameState.fresh(now: week1Sun, calendar: utcCal)
        state.tutorialActive = false
        state.primaryCat.level = 7
        DiaryOrders.syncWeekendOrder(&state)
        let week1Order = try XCTUnwrap(state.orders.weekendOrder)
        XCTAssertEqual(week1Order.id, "w20261123")
        for (idx, item) in week1Order.items.enumerated() {
            state.board.cells[idx] = item
        }

        // Advance engine into Week 2 Saturday so Week 2's order (`w20261130`) is already active!
        let engine = DiaryGameEngine(state: state, calendar: utcCal)
        _ = engine.refreshDay(now: week2Sat)
        let week2Order = try XCTUnwrap(engine.state.orders.weekendOrder)
        XCTAssertEqual(week2Order.id, "w20261130")

        // Retrying Week 1's timely submitted order via fallbackOrder must succeed WITHOUT wiping Week 2's order!
        let res = engine.deliverWeekendOrder(
            expectedID: week1Order.id,
            fallbackOrder: week1Order,
            preferredCells: Array(week1Order.items.indices),
            now: week2Sat
        )
        guard case .delivered(let delivered, let wage, _, _) = res.value else {
            return XCTFail("Expected Week 1 weekend order retry to succeed on Week 2")
        }
        XCTAssertEqual(delivered.id, "w20261123")
        XCTAssertEqual(engine.state.coins, wage)
        XCTAssertEqual(engine.state.orders.weekendDoneWeek, 20_261_123)
        XCTAssertEqual(engine.state.orders.weekendOrder?.id, "w20261130", "Week 2's new weekend order must stay active!")

        // Replaying Week 1 a second time must be rejected.
        let replay = engine.deliverWeekendOrder(expectedID: week1Order.id, fallbackOrder: week1Order, now: week2Sat)
        XCTAssertEqual(replay.value, .notFound)
    }

    func testGardenChainUnlocksAtLevel8AndRoutesOutingToGardenWithoutConsumingRNG() {
        let t0 = makeUTCDate(year: 2026, month: 4, day: 10, hour: 12)
        var state = DiaryGameState.fresh(now: t0, calendar: utcCal)
        state.tutorialActive = false
        state.primaryCat.level = 7

        var rng = SequenceRNG([0.0])
        XCTAssertEqual(DiaryBoard.tapGenerator(&state, chain: .garden, now: t0, rng: &rng), .locked)

        state.primaryCat.level = 8
        guard case .generated(let item, let cell) = DiaryBoard.tapGenerator(&state, chain: .garden, now: t0, rng: &rng) else {
            return XCTFail("Expected garden generator to produce at level 8")
        }
        XCTAssertEqual(item.chain, .garden)
        XCTAssertEqual(state.board.cells[cell]?.chain, .garden)

        // Level 3+ garden items can be brought home as toys and packed in the basket to force `.garden` spot.
        let bouquet = MergeItem(chain: .garden, level: 3)
        XCTAssertTrue(bouquet.isUsableAtHome)
        XCTAssertFalse(bouquet.isFood)
        state.board.cells[0] = bouquet
        guard case .brought(let brought) = DiaryHome.bringHome(&state, cellIndex: 0) else {
            return XCTFail("Expected Lv.3 garden item to be bringable home")
        }
        XCTAssertEqual(brought, bouquet)
        XCTAssertEqual(state.home.toys.last?.item, bouquet)

        var checkRng = SequenceRNG([0.99, 0.42])
        XCTAssertEqual(DiaryOuting.spotFor(item: bouquet, rng: &checkRng), .garden)
        // Must not have consumed `checkRng`.
        XCTAssertEqual(checkRng.nextUnit(), 0.99, accuracy: 0.0001)
    }

    func testSeasonalTreasuresDropBySeasonAndKeepRegular18CountSeparate() {
        XCTAssertEqual(DiaryCatalog.treasures.count, 18)
        XCTAssertEqual(DiaryCatalog.seasonTreasures.count, 12)
        XCTAssertEqual(DiaryCatalog.carriedTreasures.count, 30)
        XCTAssertEqual(DiaryCatalog.allTreasures.count, 31)

        let springMs = makeUTCDate(year: 2026, month: 4, day: 15, hour: 12)
        let summerMs = makeUTCDate(year: 2026, month: 7, day: 15, hour: 12)
        let autumnMs = makeUTCDate(year: 2026, month: 10, day: 15, hour: 12)
        let winterMs = makeUTCDate(year: 2026, month: 12, day: 20, hour: 12)
        XCTAssertEqual(Season.of(epochMs: springMs, calendar: utcCal), .spring)
        XCTAssertEqual(Season.of(epochMs: summerMs, calendar: utcCal), .summer)
        XCTAssertEqual(Season.of(epochMs: autumnMs, calendar: utcCal), .autumn)
        XCTAssertEqual(Season.of(epochMs: winterMs, calendar: utcCal), .winter)

        // Scan deterministic return timestamps to verify seasonal picks match the season and garden raises hit rate.
        var gardenHits = 0
        var plainHits = 0
        let springIDs = Set(DiaryCatalog.seasonTreasures(for: .spring).map(\.id))
        for i in 0..<80 {
            let returnAt = springMs + Int64(i) * 3_000
            var state = DiaryGameState.fresh(now: returnAt, calendar: utcCal)
            state.home.lastVisitAt = returnAt - 10_000
            let plainOuting = OutingState(departAt: returnAt - 5_000, returnAt: returnAt, packedItem: nil, spot: .garden)
            let gardenOuting = OutingState(departAt: returnAt - 5_000, returnAt: returnAt, packedItem: MergeItem(chain: .garden, level: 3), spot: .garden)
            if let hit = DiaryOuting.pickSeasonTreasure(state, outing: plainOuting, calendar: utcCal) {
                XCTAssertTrue(springIDs.contains(hit))
                plainHits += 1
            }
            if let hit = DiaryOuting.pickSeasonTreasure(state, outing: gardenOuting, calendar: utcCal) {
                XCTAssertTrue(springIDs.contains(hit))
                gardenHits += 1
            }
        }
        XCTAssertGreaterThan(plainHits, 0)
        XCTAssertGreaterThan(gardenHits, plainHits)

        var countState = DiaryGameState.fresh(now: winterMs, calendar: utcCal)
        countState.home.treasures[.ginkgo] = TreasureRecord(count: 1, firstAt: winterMs)
        countState.home.treasures[.wiBell] = TreasureRecord(count: 2, firstAt: winterMs)
        XCTAssertEqual(DiaryOuting.treasureCount(countState), 1)
        XCTAssertEqual(DiaryOuting.seasonTreasureCount(countState), 1)
        XCTAssertEqual(DiaryOuting.seasonTreasureCount(countState, season: .winter), 1)
        XCTAssertEqual(DiaryOuting.seasonTreasureCount(countState, season: .spring), 0)
        XCTAssertEqual(DiaryOuting.allTreasureCount(countState), 2)
    }

    func testDay60MilestoneBackfillAndCompanionMonthlyReport() {
        let day1 = makeUTCDate(year: 2026, month: 1, day: 1, hour: 10)
        let day100 = day1 + 99 * DayClock.dayMs
        var state = DiaryGameState.fresh(now: day1, calendar: utcCal)
        state.tutorialActive = false

        // Veteran player who already saw day100 must NOT get day60 popped retroactively; backfill marks day60 seen.
        let backfilled = DiaryMilestones.backfillSeenDays(state, now: day100, seen: [.day7, .day30, .day100], calendar: utcCal)
        XCTAssertEqual(backfilled, [.day7, .day30, .day60, .day100])
        let next = DiaryMilestones.nextDayMilestone(state, now: day100, seen: [.day7, .day30, .day100], calendar: utcCal)
        XCTAssertNil(next.show)

        // Fresh 60-day player gets day60 (report-only).
        let day60 = day1 + 59 * DayClock.dayMs
        let next60 = DiaryMilestones.nextDayMilestone(state, now: day60, seen: [.day7, .day30], calendar: utcCal)
        XCTAssertEqual(next60.show, .day60)
        XCTAssertTrue(MilestoneID.day60.isReportOnly)
        XCTAssertTrue(MilestoneID.day60.hasCompanionReport)

        // Companion report stats & closing precedence (pets > feeds -> .pets; >= 10 furniture -> .decor; else .plain).
        state.orders.completedTotal = 42
        state.primaryCat.feedCount = 12
        state.primaryCat.petCount = 20
        state.home.treasures[.ginkgo] = TreasureRecord(count: 3, firstAt: day1 + 1000, lastAt: day1 + 2000)
        state.home.treasures[.wiBell] = TreasureRecord(count: 3, firstAt: day1 + 1000, lastAt: day1 + 5000)
        let r1 = DiaryCompanionReport.build(state, days: 60)
        XCTAssertEqual(r1.closing, .pets)
        XCTAssertEqual(r1.stats, [.orders(42), .feeds(12), .outings(6), .topTreasure(.wiBell, count: 3)])

        // Equal pets and feeds falls through to decor threshold (>= 10 furniture).
        state.primaryCat.petCount = 12
        state.home.furnitureOwned = Array(DiaryCatalog.shopFurniture.prefix(10).map(\.id))
        let r2 = DiaryCompanionReport.build(state, days: 30)
        XCTAssertEqual(r2.closing, .decor)

        state.home.furnitureOwned = []
        state.home.treasures = [:]
        state.addPhoto("photo_toy_01", now: day1)
        let r3 = DiaryCompanionReport.build(state, days: 30)
        XCTAssertEqual(r3.closing, .plain)
        XCTAssertEqual(r3.stats, [.orders(42), .feeds(12), .pets(12), .photos(1)])
    }

    func testFurnitureDrawerGroupingThemeBatchSetAndSeasonalBadge() {
        let winterMs = makeUTCDate(year: 2026, month: 12, day: 10, hour: 12)
        let springMs = makeUTCDate(year: 2026, month: 4, day: 10, hour: 12)
        let autumnMs = makeUTCDate(year: 2026, month: 10, day: 10, hour: 12)
        XCTAssertEqual(DiaryThemes.seasonalTheme(at: winterMs, calendar: utcCal), .winter)
        XCTAssertEqual(DiaryThemes.seasonalTheme(at: springMs, calendar: utcCal), .spring)
        XCTAssertNil(DiaryThemes.seasonalTheme(at: autumnMs, calendar: utcCal))

        var state = DiaryGameState.fresh(now: winterMs, calendar: utcCal)
        state.primaryCat.level = 6 // Living room + bedroom unlocked, balcony STILL locked!
        state.home.furnitureOwned = [.windowCushion, .winterKotatsu, .winterLamp, .winterFairyLights, .springSakuraPot]
        // Place winterKotatsu at a custom coordinate; leave winterLamp & winterFairyLights stored.
        _ = DiaryLayout.placeFurniture(&state, id: .winterKotatsu, room: .livingroom, x: 0.25, bottom: 0.72)

        XCTAssertEqual(DiaryLayout.storedByNewest(in: state, group: .winter), [.winterFairyLights, .winterLamp])
        XCTAssertEqual(DiaryLayout.storedByNewest(in: state, group: .basic), [.windowCushion])

        // placeThemeSet(.winter) places winterLamp (bedroom unlocked), skips winterFairyLights (balcony locked), keeps winterKotatsu custom coords!
        let placed = DiaryLayout.placeThemeSet(&state, theme: .winter)
        XCTAssertEqual(placed, 1)
        XCTAssertEqual(DiaryLayout.placement(of: .winterKotatsu, in: state)?.x, 0.25)
        XCTAssertNotNil(DiaryLayout.placement(of: .winterLamp, in: state))
        XCTAssertNil(DiaryLayout.placement(of: .winterFairyLights, in: state))

        // storeThemeSet(.winter) removes only winter pieces while preserving custom placements across rooms,
        // and placeThemeSet(.winter) restores every custom room, coordinate, and flip losslessly!
        _ = DiaryLayout.placeFurniture(&state, id: .windowCushion, room: .livingroom, x: 0.2, bottom: 0.65)
        // Move winterKotatsu to custom coords + flip in livingroom, and move winterLamp into livingroom as well.
        _ = DiaryLayout.placeFurniture(&state, id: .winterKotatsu, room: .livingroom, x: 0.25, bottom: 0.72, flip: true)
        _ = DiaryLayout.placeFurniture(&state, id: .winterLamp, room: .livingroom, x: 0.82, bottom: 0.68, flip: true)
        let stored = DiaryLayout.storeThemeSet(&state, theme: .winter)
        XCTAssertEqual(stored, 2)
        XCTAssertNil(DiaryLayout.placement(of: .winterKotatsu, in: state))
        XCTAssertNil(DiaryLayout.placement(of: .winterLamp, in: state))
        XCTAssertNotNil(DiaryLayout.placement(of: .windowCushion, in: state))
        XCTAssertEqual(state.home.storedPlacements.count, 2)

        let restored = DiaryLayout.placeThemeSet(&state, theme: .winter)
        XCTAssertEqual(restored, 2)
        let restoredKotatsu = DiaryLayout.placement(of: .winterKotatsu, in: state)
        XCTAssertEqual(restoredKotatsu?.room, .livingroom)
        XCTAssertEqual(restoredKotatsu?.x ?? -1, 0.25, accuracy: 0.0001)
        XCTAssertEqual(restoredKotatsu?.bottom ?? -1, 0.72, accuracy: 0.0001)
        XCTAssertEqual(restoredKotatsu?.flip, true)
        let restoredLamp = DiaryLayout.placement(of: .winterLamp, in: state)
        XCTAssertEqual(restoredLamp?.room, .livingroom)
        XCTAssertEqual(restoredLamp?.x ?? -1, 0.82, accuracy: 0.0001)
        XCTAssertEqual(restoredLamp?.flip, true)
        XCTAssertTrue(state.home.storedPlacements.isEmpty)
    }

    func testSchemaV3ProtectsNewerSavesFromV2DowngradeAndRecalledOutingCountsInReport() async throws {
        let t0 = makeUTCDate(year: 2026, month: 4, day: 10, hour: 12)
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: dir) }
        let repo = DiarySaveRepository(directory: dir)

        // 1. Existing 1.0.0 (schemaVersion == 2) save without v3 fields migrates losslessly to schemaVersion == 3.
        var base = DiaryGameState.fresh(now: t0, calendar: utcCal)
        base.tutorialActive = false
        base.primaryCat.level = 8
        base.home.treasures[.ginkgo] = TreasureRecord(count: 2, firstAt: t0 - 1_000, lastAt: t0 - 500)
        let rawBase = try JSONEncoder().encode(base)
        var v2JSON = try XCTUnwrap(JSONSerialization.jsonObject(with: rawBase) as? [String: Any])
        v2JSON["schemaVersion"] = 2
        var v2Home = try XCTUnwrap(v2JSON["home"] as? [String: Any])
        v2Home.removeValue(forKey: "outingsTotal")
        v2Home.removeValue(forKey: "storedPlacements")
        v2JSON["home"] = v2Home
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        try JSONSerialization.data(withJSONObject: v2JSON).write(to: repo.saveURL, options: .atomic)

        var migrated = try await repo.loadOrCreate(now: DayClock.date(fromEpochMs: t0), calendar: utcCal)
        XCTAssertEqual(migrated.schemaVersion, DiaryGameState.currentSchemaVersion)
        XCTAssertEqual(migrated.home.outingsTotal, 2, "v2 migration must seed outingsTotal from carried treasures")
        XCTAssertTrue(migrated.home.storedPlacements.isEmpty)
        XCTAssertNil(migrated.festival)
        XCTAssertTrue(migrated.festivalCards.isEmpty)

        // 2. Saving persists currentSchemaVersion (4 > 2/3 so older builds reject instead of overwriting with backup).
        migrated.board.cells[0] = MergeItem(chain: .garden, level: 3)
        migrated.home.treasures[.spPetal] = TreasureRecord(count: 1, firstAt: t0, lastAt: t0)
        try await repo.save(migrated, now: DayClock.date(fromEpochMs: t0 + 10_000))
        let diskRaw = try Data(contentsOf: repo.saveURL)
        let diskJSON = try XCTUnwrap(JSONSerialization.jsonObject(with: diskRaw) as? [String: Any])
        XCTAssertEqual(diskJSON["schemaVersion"] as? Int, DiaryGameState.currentSchemaVersion)

        // 3. Recalled outing (no treasure returned) must still be counted in DiaryCompanionReport outings!
        var outingState = DiaryGameState.fresh(now: t0, calendar: utcCal)
        outingState.tutorialActive = false
        outingState.primaryCat.level = 6
        outingState.primaryCat.satiety = 95
        // Pick a lastVisitAt whose outingRNG roll < baseChance so settleAway departs.
        var departed = false
        for offset in 0..<20 {
            let visitAt = t0 - 120 * DayClock.minuteMs - Int64(offset) * 1_000
            var candidate = outingState
            candidate.home.lastVisitAt = visitAt
            let settle = DiaryOuting.settleAway(&candidate, now: t0, calendar: utcCal)
            if let out = settle.departed, settle.arrived == nil {
                XCTAssertEqual(candidate.home.outingsTotal, 1)
                let recalled = DiaryOuting.recallCat(&candidate, now: out.departAt + 60_000)
                XCTAssertEqual(recalled, .recalled)
                XCTAssertTrue(candidate.home.treasures.isEmpty)
                let report = DiaryCompanionReport.build(candidate, days: 30)
                XCTAssertTrue(report.stats.contains(.outings(1)), "Recalled outing must count in companion report")
                departed = true
                break
            }
        }
        XCTAssertTrue(departed, "Expected to find a deterministic departure seed")
    }

    func testCorruptHugeTreasureCountsRecoverBackupAndV2MigrationIncludesRecalledOutings() async throws {
        let t0 = makeUTCDate(year: 2026, month: 4, day: 10, hour: 12)
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: dir) }
        let repo = DiarySaveRepository(directory: dir)

        // 1. Seed a valid backup first, then corrupt primary save with Int.max treasure counts that would overflow.
        var healthy = DiaryGameState.fresh(now: t0, calendar: utcCal)
        healthy.tutorialActive = false
        healthy.coins = 777
        try await repo.save(healthy, now: DayClock.date(fromEpochMs: t0))
        try await repo.save(healthy, now: DayClock.date(fromEpochMs: t0 + 6 * DayClock.minuteMs))
        var backupTrigger = healthy
        backupTrigger.coins = 778
        try await repo.save(backupTrigger, now: DayClock.date(fromEpochMs: t0 + 12 * DayClock.minuteMs))

        var huge = healthy
        huge.home.treasures[.ginkgo] = TreasureRecord(count: Int.max, firstAt: t0, lastAt: t0)
        huge.home.treasures[.clover] = TreasureRecord(count: Int.max, firstAt: t0, lastAt: t0)
        let hugeData = try JSONEncoder().encode(huge)
        try hugeData.write(to: repo.saveURL, options: .atomic)

        // Must NOT trap with integer overflow; must recover the healthy backup!
        let recovered = try await repo.loadOrCreate(now: DayClock.date(fromEpochMs: t0 + 20 * DayClock.minuteMs), calendar: utcCal)
        let disposition = await repo.lastLoadDisposition
        XCTAssertEqual(disposition, .recoveredBackup)
        XCTAssertEqual(recovered.coins, 777)

        // CompanionReport must also handle Int.max safely without overflowing.
        let reportHuge = DiaryCompanionReport.build(huge, days: 30)
        XCTAssertTrue(reportHuge.stats.contains(.outings(Int.max)))

        // 2. Migrating a v2 save that has past carried treasures + today's recalled outing + active outing must include all of them.
        var v2Source = DiaryGameState.fresh(now: t0, calendar: utcCal)
        v2Source.tutorialActive = false
        v2Source.home.treasures[.ginkgo] = TreasureRecord(count: 5, firstAt: t0 - DayClock.dayMs, lastAt: t0 - DayClock.dayMs)
        v2Source.home.outingsToday = 2
        v2Source.home.outingsDay = v2Source.dayKey
        v2Source.home.recallUsedToday = true
        v2Source.home.outing = OutingState(departAt: t0 - 60_000, returnAt: t0 + 3_600_000, packedItem: nil, spot: .alley)
        let rawV2 = try JSONEncoder().encode(v2Source)
        var v2Obj = try XCTUnwrap(JSONSerialization.jsonObject(with: rawV2) as? [String: Any])
        v2Obj["schemaVersion"] = 2
        var homeObj = try XCTUnwrap(v2Obj["home"] as? [String: Any])
        homeObj.removeValue(forKey: "outingsTotal")
        homeObj.removeValue(forKey: "storedPlacements")
        v2Obj["home"] = homeObj
        v2Obj.removeValue(forKey: "festival")
        v2Obj.removeValue(forKey: "festivalCards")
        let v2Decoded = try JSONDecoder().decode(DiaryGameState.self, from: JSONSerialization.data(withJSONObject: v2Obj))
        XCTAssertEqual(v2Decoded.home.outingsTotal, 7, "5 past carried treasures + 1 recalled today + 1 active outing = 7")

        // 3. Migrating a PR #9 v3 save whose outingsTotal was written too small (e.g. 2 carried treasures + 1 recall today -> stored as 2)
        // must lift outingsTotal to the verifiable lower bound (3), while preserving higher counts, excluding festival treasures,
        // and still rejecting corrupt negative outingsTotal!
        var v3Under = DiaryGameState.fresh(now: t0, calendar: utcCal)
        v3Under.tutorialActive = false
        v3Under.home.treasures[.ginkgo] = TreasureRecord(count: 2, firstAt: t0 - DayClock.dayMs, lastAt: t0 - DayClock.dayMs)
        v3Under.home.treasures[.xmasMitten] = TreasureRecord(count: 1, firstAt: t0, lastAt: t0) // festival gift must NOT inflate outings
        v3Under.home.outingsToday = 1
        v3Under.home.outingsDay = v3Under.dayKey
        v3Under.home.recallUsedToday = true
        v3Under.home.outingsTotal = 2 // PR #9 v3 bug: missed today's recall
        let rawV3 = try JSONEncoder().encode(v3Under)
        var v3Obj = try XCTUnwrap(JSONSerialization.jsonObject(with: rawV3) as? [String: Any])
        v3Obj["schemaVersion"] = 3
        v3Obj.removeValue(forKey: "festival")
        v3Obj.removeValue(forKey: "festivalCards")
        let v3Lifted = try JSONDecoder().decode(DiaryGameState.self, from: JSONSerialization.data(withJSONObject: v3Obj))
        XCTAssertEqual(v3Lifted.schemaVersion, DiaryGameState.currentSchemaVersion)
        XCTAssertEqual(v3Lifted.home.outingsTotal, 3, "v3->v4 migration must lift 2 to max(2, 2 carried + 1 recall) = 3")
        XCTAssertTrue(DiaryCompanionReport.build(v3Lifted, days: 30).stats.contains(.outings(3)))

        // Higher persisted v3 outingsTotal (e.g. historical recalls already counted) must be preserved.
        var v3HomeHigh = try XCTUnwrap(v3Obj["home"] as? [String: Any])
        v3HomeHigh["outingsTotal"] = 8
        v3Obj["home"] = v3HomeHigh
        let v3Preserved = try JSONDecoder().decode(DiaryGameState.self, from: JSONSerialization.data(withJSONObject: v3Obj))
        XCTAssertEqual(v3Preserved.home.outingsTotal, 8)

        // Corrupt negative v3 outingsTotal must NOT be silently lifted; isValid must reject it so backup recovers.
        var v3HomeNeg = try XCTUnwrap(v3Obj["home"] as? [String: Any])
        v3HomeNeg["outingsTotal"] = -1
        v3Obj["home"] = v3HomeNeg
        let v3Neg = try JSONDecoder().decode(DiaryGameState.self, from: JSONSerialization.data(withJSONObject: v3Obj))
        XCTAssertEqual(v3Neg.home.outingsTotal, -1)
        XCTAssertFalse(v3Neg.isValid)

        // 4. Old v2 save whose inferred outingsTotal lands right at Int.max:
        //    - JSON decoding does NOT trap; isValid rejects the abnormal count so DiarySaveRepository recovers backup;
        //    - Even if settleAway() is invoked directly on the migrated Int.max state, saturating increment does NOT trap!
        var v2SingleMax = DiaryGameState.fresh(now: t0, calendar: utcCal)
        v2SingleMax.tutorialActive = false
        v2SingleMax.primaryCat.level = 7
        v2SingleMax.primaryCat.satiety = 90
        v2SingleMax.home.treasures[.ginkgo] = TreasureRecord(count: Int.max, firstAt: t0, lastAt: t0)
        let rawSingleMax = try JSONEncoder().encode(v2SingleMax)
        var singleMaxObj = try XCTUnwrap(JSONSerialization.jsonObject(with: rawSingleMax) as? [String: Any])
        singleMaxObj["schemaVersion"] = 2
        var singleMaxHome = try XCTUnwrap(singleMaxObj["home"] as? [String: Any])
        singleMaxHome.removeValue(forKey: "outingsTotal")
        singleMaxHome.removeValue(forKey: "storedPlacements")
        singleMaxObj["home"] = singleMaxHome
        singleMaxObj.removeValue(forKey: "festival")
        singleMaxObj.removeValue(forKey: "festivalCards")
        let singleMaxData = try JSONSerialization.data(withJSONObject: singleMaxObj)
        let decodedSingleMax = try JSONDecoder().decode(DiaryGameState.self, from: singleMaxData)
        XCTAssertEqual(decodedSingleMax.home.outingsTotal, Int.max)
        XCTAssertFalse(decodedSingleMax.isValid, "Abnormal Int.max outing/treasure count must fail validation")

        // Writing this corrupt v2 Int.max save as primary must recover the healthy backup cleanly via repository.
        try singleMaxData.write(to: repo.saveURL, options: .atomic)
        let recoveredSingleMax = try await repo.loadOrCreate(now: DayClock.date(fromEpochMs: t0 + 30 * DayClock.minuteMs), calendar: utcCal)
        let singleMaxDisp = await repo.lastLoadDisposition
        XCTAssertEqual(singleMaxDisp, .recoveredBackup)
        XCTAssertEqual(recoveredSingleMax.coins, 777)

        // Defense-in-depth: departing directly from the migrated Int.max state must saturate without trapping.
        var departedAtMax = false
        for offset in 0..<200 {
            var candidate = decodedSingleMax
            candidate.home.lastVisitAt = t0 - 120 * DayClock.minuteMs - Int64(offset) * 1_000
            let settle = DiaryOuting.settleAway(&candidate, now: t0, calendar: utcCal)
            if settle.departed != nil {
                XCTAssertEqual(candidate.home.outingsTotal, Int.max)
                departedAtMax = true
                break
            }
        }
        XCTAssertTrue(departedAtMax, "Expected departure after Int.max migration without trapping")

        // 5. Post-migration departure on a normal v3->v4 lifted save (2 treasures + 1 recall -> 3) advances to 4 and saves cleanly!
        var migratedNormal = v3Lifted
        migratedNormal.primaryCat.level = 7
        migratedNormal.primaryCat.satiety = 90
        var departedAfterV3 = false
        for offset in 0..<200 {
            var candidate = migratedNormal
            candidate.home.lastVisitAt = t0 - 120 * DayClock.minuteMs - Int64(offset) * 1_000
            let settle = DiaryOuting.settleAway(&candidate, now: t0, calendar: utcCal)
            if settle.departed != nil && settle.arrived == nil {
                XCTAssertEqual(candidate.home.outingsTotal, 4)
                XCTAssertTrue(candidate.isValid)
                try await repo.save(candidate, now: DayClock.date(fromEpochMs: t0 + 40 * DayClock.minuteMs))
                let reloaded = try await repo.loadOrCreate(now: DayClock.date(fromEpochMs: t0 + 40 * DayClock.minuteMs), calendar: utcCal)
                XCTAssertEqual(reloaded.home.outingsTotal, 4)
                XCTAssertTrue(DiaryCompanionReport.build(reloaded, days: 30).stats.contains(.outings(4)))
                departedAfterV3 = true
                break
            }
        }
        XCTAssertTrue(departedAfterV3, "Expected post-migration departure from lifted v3 save")
    }

    func testChristmasFestivalWindowStationsCollisionRepeatYearAndDailyOrder() async throws {
        // 1. Date window boundaries (Dec 18 – Jan 3 across year boundary)
        XCTAssertNil(DiaryFestival.activeFestival(onDayKey: 20261217))
        let dec18 = try XCTUnwrap(DiaryFestival.activeFestival(onDayKey: 20261218))
        XCTAssertEqual(dec18.def.id, .christmas)
        XCTAssertEqual(dec18.cycleKey, "christmas:2026")
        XCTAssertFalse(DiaryFestival.isEndingSoon(dec18, dayKey: 20261231))

        let jan1 = try XCTUnwrap(DiaryFestival.activeFestival(onDayKey: 20270101))
        XCTAssertEqual(jan1.cycleKey, "christmas:2026")
        XCTAssertTrue(DiaryFestival.isEndingSoon(jan1, dayKey: 20270101))

        let jan3 = try XCTUnwrap(DiaryFestival.activeFestival(onDayKey: 20270103))
        XCTAssertEqual(jan3.cycleKey, "christmas:2026")
        XCTAssertTrue(DiaryFestival.isEndingSoon(jan3, dayKey: 20270103))
        XCTAssertNil(DiaryFestival.activeFestival(onDayKey: 20270104))

        // Preview override opens Christmas off-season.
        let apr15Override = try XCTUnwrap(DiaryFestival.activeFestival(onDayKey: 20260415, override: .christmas))
        XCTAssertEqual(apr15Override.cycleKey, "christmas:2026")

        // 2. Tutorial suppresses festival; finishing tutorial activates it immediately with daily order.
        let tDec20 = makeUTCDate(year: 2026, month: 12, day: 20, hour: 12)
        let state = DiaryGameState.fresh(now: tDec20, calendar: utcCal)
        let engine = DiaryGameEngine(state: state, rng: SequenceRNG([0.2, 0.3, 0.4, 0.5]), calendar: utcCal)
        _ = engine.start(now: tDec20)
        XCTAssertNil(engine.state.festival, "Festival must stay inactive during tutorial")

        _ = engine.finishTutorial(now: tDec20 + 1_000)
        let festInit = try XCTUnwrap(engine.state.festival)
        XCTAssertEqual(festInit.cycleKey, "christmas:2026")
        let dailyOrder = try XCTUnwrap(festInit.order)
        XCTAssertEqual(dailyOrder.id, "x20261220")
        XCTAssertTrue(DiaryFestival.isFestivalOrderID(dailyOrder.id))
        XCTAssertTrue((1...2).contains(dailyOrder.items.count))
        XCTAssertTrue(dailyOrder.items.allSatisfy { (3...4).contains($0.level) })
        // Wage ad must NEVER be offered for festival orders.
        XCTAssertNil(DiaryAds.wageOffer(engine.state, order: dailyOrder, config: .default, now: tDec20 + 1_000, calendar: utcCal))

        // 3. Deliver daily festival order (+15 pts, +1 order) + pet (+3 pts, +1 pet, +1 interact).
        var seeded = engine.state
        for (idx, item) in dailyOrder.items.enumerated() {
            seeded.board.cells[idx] = item
        }
        seeded.home.food = [MergeItem(chain: .food, level: 4), MergeItem(chain: .food, level: 4)]
        seeded.home.furnitureOwned = [.giftAjian]
        // Place a floor item right on xmas_tree's default spot (0.58, 0.64) to test collision protection!
        seeded.home.layout = [PlacedFurniture(id: .giftAjian, room: .livingroom, x: 0.56, bottom: 0.65)]
        let playEngine = DiaryGameEngine(state: seeded, rng: SequenceRNG([0.1, 0.2, 0.3]), calendar: utcCal)

        let deliverOut = playEngine.deliverFestivalOrder(expectedID: dailyOrder.id, now: tDec20 + 2_000)
        guard case .delivered(_, let wage, _, _) = deliverOut.value else {
            return XCTFail("Expected festival order delivery to succeed")
        }
        XCTAssertEqual(wage, dailyOrder.wage)
        XCTAssertNil(playEngine.state.festival?.order)
        XCTAssertEqual(playEngine.state.festival?.orderDoneDay, 20261220)
        XCTAssertEqual(playEngine.state.festival?.points, 15)
        XCTAssertEqual(playEngine.state.festival?.orders, 1)

        let petOut = playEngine.pet(now: tDec20 + 3_000)
        let wishCompleted = petOut.events.contains(where: { if case .wishCompleted = $0 { return true } else { return false } })
        XCTAssertEqual(playEngine.state.festival?.points, 15 + 3 + (wishCompleted ? 10 : 0))
        XCTAssertEqual(playEngine.state.festival?.pets, 1)
        XCTAssertEqual(DiaryFestival.claimableSteps(in: playEngine.state, now: tDec20 + 3_000, calendar: utcCal), [1])

        // 4. Claim Station 1 -> xmasStocking (wall, placed in livingroom)
        let claim1 = playEngine.claimFestivalStation(step: 1, now: tDec20 + 4_000)
        guard case .claimed(_, 1, _, let r1, false) = claim1.value else {
            return XCTFail("Expected station 1 claim")
        }
        XCTAssertEqual(r1.first?.reward, .furniture(.xmasStocking))
        XCTAssertNotNil(DiaryLayout.placement(of: .xmasStocking, in: playEngine.state))
        XCTAssertEqual(DiaryLayout.furnitureGroup(.xmasStocking), .festival)

        // Advance progress to claim stations 2..5 (player is still Lv.1 so bedroom is locked!).
        var boost = playEngine.state
        boost.festival?.points = 110
        boost.festival?.orders = 4
        boost.festival?.feeds = 2
        boost.festival?.interacts = 6
        let claimEngine = DiaryGameEngine(state: boost, rng: SequenceRNG([0.1]), calendar: utcCal)

        // Station 2 -> tr_xmas_mitten (must NOT inflate carried treasure count or companion report outings!)
        let claim2 = claimEngine.claimFestivalStation(step: 2, now: tDec20 + 5_000)
        guard case .claimed(_, 2, _, _, false) = claim2.value else { return XCTFail("Station 2 failed") }
        XCTAssertEqual(DiaryOuting.treasureTimes(claimEngine.state, id: .xmasMitten), 1)
        XCTAssertEqual(DiaryOuting.treasureCount(claimEngine.state), 0)
        XCTAssertEqual(DiaryOuting.seasonTreasureCount(claimEngine.state), 0)
        XCTAssertEqual(DiaryOuting.allTreasureCount(claimEngine.state), 0)
        let reportAfterMitten = DiaryCompanionReport.build(claimEngine.state, days: 30)
        XCTAssertFalse(reportAfterMitten.stats.contains(where: { if case .outings = $0 { return true } else { return false } }))

        // Station 3 -> xmasTree collides with giftAjian at (0.56, 0.65) -> owned, stored in warehouse (NOT overlapping)!
        let claim3 = claimEngine.claimFestivalStation(step: 3, now: tDec20 + 6_000)
        guard case .claimed(_, 3, _, _, false) = claim3.value else { return XCTFail("Station 3 failed") }
        XCTAssertTrue(claimEngine.state.home.furnitureOwned.contains(.xmasTree))
        XCTAssertNil(DiaryLayout.placement(of: .xmasTree, in: claimEngine.state), "Occupied default spot must store tree instead of overlapping")

        // Station 4 -> photo_xmas_01 (must NOT inflate core 36 photo progress!)
        let claim4 = claimEngine.claimFestivalStation(step: 4, now: tDec20 + 7_000)
        guard case .claimed(_, 4, _, _, false) = claim4.value else { return XCTFail("Station 4 failed") }
        XCTAssertTrue(claimEngine.state.diary.photos.contains("photo_xmas_01"))
        XCTAssertEqual(DiaryHome.photoProgress(claimEngine.state).got, 0)
        XCTAssertTrue(claim4.events.contains(.photoTaken(cat: .primary, photoID: "photo_xmas_01")))

        // Station 5 -> xmasGiftbed (bedroom locked at Lv.1 -> stored in warehouse) + photo_xmas_02 + card!
        let claim5 = claimEngine.claimFestivalStation(step: 5, now: tDec20 + 8_000)
        guard case .claimed(_, 5, _, _, true) = claim5.value else { return XCTFail("Station 5 failed") }
        XCTAssertTrue(claimEngine.state.home.furnitureOwned.contains(.xmasGiftbed))
        XCTAssertNil(DiaryLayout.placement(of: .xmasGiftbed, in: claimEngine.state), "Locked default room must store giftbed in warehouse")
        XCTAssertTrue(claimEngine.state.diary.photos.contains("photo_xmas_02"))
        XCTAssertEqual(claimEngine.state.festivalCards, [.christmas])
        XCTAssertTrue(claimEngine.state.isValid)

        // 5. Next year repeat cycle (Dec 18, 2027) resets progress; re-claiming station 1 grants 80 coins instead of duplicate furniture!
        let tNextYear = makeUTCDate(year: 2027, month: 12, day: 18, hour: 12)
        var nextState = claimEngine.state
        let nextEngine = DiaryGameEngine(state: nextState, rng: SequenceRNG([0.2]), calendar: utcCal)
        _ = nextEngine.start(now: tNextYear)
        XCTAssertEqual(nextEngine.state.festival?.cycleKey, "christmas:2027")
        XCTAssertTrue(nextEngine.state.festival?.claimed.isEmpty == true)
        nextState = nextEngine.state
        nextState.festival?.orders = 1
        nextState.festival?.pets = 1
        nextState.festival?.points = 100
        nextState.festival?.interacts = 6
        let coinsBefore = nextState.coins
        let repeatEngine = DiaryGameEngine(state: nextState, rng: SequenceRNG([0.2]), calendar: utcCal)
        let repeatClaim1 = repeatEngine.claimFestivalStation(step: 1, now: tNextYear + 1_000)
        guard case .claimed(_, 1, _, let repeatRewards, false) = repeatClaim1.value else {
            return XCTFail("Repeat claim 1 failed")
        }
        XCTAssertEqual(repeatRewards.first?.coins, 80)
        XCTAssertEqual(repeatEngine.state.coins, coinsBefore + 80)
        let repeatClaim4 = repeatEngine.claimFestivalStation(step: 4, now: tNextYear + 2_000)
        XCTAssertFalse(repeatClaim4.events.contains(.photoTaken(cat: .primary, photoID: "photo_xmas_01")), "Repeat-year already-owned photo must not emit photoTaken")

        // 6. Clock rollback after festival ends (Jan 4 -> back to Dec 25) must NOT reopen festival due to monotonic dayKey.
        let tJan4 = makeUTCDate(year: 2028, month: 1, day: 4, hour: 12)
        _ = repeatEngine.refreshDay(now: tJan4)
        XCTAssertNil(repeatEngine.state.festival?.order)
        let rolledBack = makeUTCDate(year: 2027, month: 12, day: 25, hour: 12)
        _ = repeatEngine.start(now: rolledBack)
        XCTAssertNil(DiaryFestival.progress(in: repeatEngine.state, now: rolledBack, calendar: utcCal))

        // 7. Christmas offline notes require xmasTree placement for notes 01 & 02.
        var noteState = DiaryGameState.fresh(now: tDec20, calendar: utcCal)
        noteState.tutorialActive = false
        var lowRng = SequenceRNG([0.01]) // < 0.5 festival noteChance -> index 0 of available festival notes
        let noteWithoutTree = DiaryHome.pickOfflineNoteID(noteState, now: tDec20, rng: &lowRng, calendar: utcCal)
        XCTAssertEqual(noteWithoutTree, "festival.christmas.note.03")
        noteState.home.furnitureOwned.append(.xmasTree)
        DiaryLayout.placeNewFurniture(&noteState, id: .xmasTree)
        var lowRng2 = SequenceRNG([0.01])
        let noteWithTree = DiaryHome.pickOfflineNoteID(noteState, now: tDec20, rng: &lowRng2, calendar: utcCal)
        XCTAssertEqual(noteWithTree, "festival.christmas.note.01")
    }

    func testShareContentRarePhotosAndFirstPersonNoteConversion() {
        // 1. Core 36 photos: exact 5 rare conditional daily moments, remaining 31 non-rare.
        let coreRareIDs = DiaryCatalog.photos.filter(DiaryShareContent.isRarePhoto).map(\.id)
        XCTAssertEqual(
            coreRareIDs,
            ["photo_daily_01", "photo_daily_02", "photo_daily_03", "photo_daily_07", "photo_daily_10"]
        )
        XCTAssertEqual(DiaryCatalog.photos.filter { !DiaryShareContent.isRarePhoto($0) }.count, 31)

        // Xueqiu conditional daily photos (rain & night) are rare; duo, album, and festival photos are not marked via isRarePhoto.
        let extraRareIDs = DiaryCatalog.extraPhotos.filter(DiaryShareContent.isRarePhoto).map(\.id)
        XCTAssertEqual(extraRareIDs, ["photo_xq_11", "photo_xq_12"])
        for id in coreRareIDs + extraRareIDs {
            XCTAssertTrue(DiaryShareContent.isRarePhoto(id: id))
        }
        XCTAssertFalse(DiaryShareContent.isRarePhoto(id: "photo_toy_01"))
        XCTAssertFalse(DiaryShareContent.isRarePhoto(id: "photo_daily_04"))
        XCTAssertFalse(DiaryShareContent.isRarePhoto(id: "photo_duo_01"))
        XCTAssertFalse(DiaryShareContent.isRarePhoto(id: "photo_album_01"))
        XCTAssertFalse(DiaryShareContent.isRarePhoto(id: "photo_xmas_01"))

        // 2. First-person conversion across ZH / ZHT / EN, including Christmas leading-"今天" and "阿健托它带话" edge cases.
        let zhSlipper = DiaryShareContent.noteFirstPersonBody("把你的拖鞋推到了沙发底下", language: .simplifiedChinese)
        XCTAssertEqual(
            DiaryShareContent.noteShareTitle(noteBody: zhSlipper, catName: "小橘", language: .simplifiedChinese),
            "我家小橘今天把我的拖鞋推到了沙发底下"
        )

        let zhXmas05 = DiaryShareContent.noteFirstPersonBody("今天没有捣乱，只是安安静静趴在门垫上等你回来", language: .simplifiedChinese)
        XCTAssertEqual(
            DiaryShareContent.noteShareTitle(noteBody: zhXmas05, catName: "橘座", language: .simplifiedChinese),
            "我家橘座今天没有捣乱，只是安安静静趴在门垫上等我回来"
        )

        let zhtXmas03 = DiaryShareContent.noteFirstPersonBody("阿健托牠帶話：天冷了，小工坊的爐子一直燒著，路過進來暖暖手", language: .traditionalChinese)
        XCTAssertEqual(
            DiaryShareContent.noteShareTitle(noteBody: zhtXmas03, catName: "小橘", language: .traditionalChinese),
            "我家小橘今天幫阿健帶話：天冷了，小工坊的爐子一直燒著，路過進來暖暖手"
        )

        let zhNote24 = DiaryShareContent.noteFirstPersonBody("窗外路灯亮着，它窝在光影边打了个哈欠", language: .simplifiedChinese)
        XCTAssertEqual(
            DiaryShareContent.noteShareTitle(noteBody: zhNote24, catName: "小橘", language: .simplifiedChinese),
            "我家小橘今天窝在窗外路灯的光影边打了个哈欠"
        )

        let zhtNote24 = DiaryShareContent.noteFirstPersonBody("窗外路燈亮著，牠窩在光影邊打了個哈欠", language: .traditionalChinese)
        XCTAssertEqual(
            DiaryShareContent.noteShareTitle(noteBody: zhtNote24, catName: "小橘", language: .traditionalChinese),
            "我家小橘今天窩在窗外路燈的光影邊打了個哈欠"
        )

        let zhNote16 = DiaryShareContent.noteFirstPersonBody("对着窗外潮湿的空气嗅了半天，决定今天不出远门", language: .simplifiedChinese)
        XCTAssertEqual(
            DiaryShareContent.noteShareTitle(noteBody: zhNote16, catName: "小橘", language: .simplifiedChinese),
            "我家小橘今天对着窗外潮湿的空气嗅了半天，决定不出远门"
        )

        let enSlipper = DiaryShareContent.noteFirstPersonBody("Pushed your slipper all the way under the sofa", language: .english)
        XCTAssertEqual(
            DiaryShareContent.noteShareTitle(noteBody: enSlipper, catName: "Marmalade", language: .english),
            "Today Marmalade pushed my slipper all the way under the sofa"
        )

        let enXmas05 = DiaryShareContent.noteFirstPersonBody(
            "No mischief today—just curled quietly on the doormat waiting for you to come home",
            language: .english
        )
        XCTAssertEqual(
            DiaryShareContent.noteShareTitle(noteBody: enXmas05, catName: "Mochi", language: .english),
            "Today Mochi caused no mischief—just curled quietly on the doormat waiting for me to come home"
        )

        // 3. Custom cat names containing "你", "You", or "%" remain untouched when wrapped into noteShareTitle.
        XCTAssertEqual(
            DiaryShareContent.noteShareTitle(noteBody: zhSlipper, catName: "小你%@", language: .simplifiedChinese),
            "我家小你%@今天把我的拖鞋推到了沙发底下"
        )
        XCTAssertEqual(
            DiaryShareContent.noteShareTitle(noteBody: enSlipper, catName: "You%d", language: .english),
            "Today You%d pushed my slipper all the way under the sofa"
        )
    }

    func testM3FurnitureShareRoutingCollagePhotosAndDynamicMilestoneThresholds() {
        // 1. Dynamic milestone thresholds read directly from catalog & balance without hardcoded numbers.
        XCTAssertEqual(DiaryMilestones.corePhotoTotal, DiaryCatalog.photos.count)
        XCTAssertEqual(DiaryMilestones.diaryHalfThreshold, Int(ceil(Double(DiaryCatalog.photos.count) / 2.0)))
        XCTAssertEqual(DiaryMilestones.diaryFullThreshold, DiaryCatalog.photos.count)
        XCTAssertEqual(DiaryMilestones.maxLevelThreshold(), DiaryBalance.default.cat.maxLevel)

        XCTAssertTrue(MilestoneID.diaryHalf.usesPhotoCollageCard)
        XCTAssertTrue(MilestoneID.diaryFull.usesPhotoCollageCard)
        XCTAssertTrue(MilestoneID.maxLevel.usesPhotoCollageCard)
        XCTAssertFalse(MilestoneID.day30.usesPhotoCollageCard)
        XCTAssertFalse(MilestoneID.growAdult.usesPhotoCollageCard)

        // 2. Furniture first-photo detection & room routing (placed room wins; stored falls back to catalog default room).
        XCTAssertEqual(DiaryShareContent.firstFurnitureID(forPhotoID: "photo_furn_window_cushion"), .windowCushion)
        XCTAssertEqual(DiaryShareContent.firstFurnitureID(forPhotoID: "photo_furn_cat_bed"), .catBed)
        XCTAssertNil(DiaryShareContent.firstFurnitureID(forPhotoID: "photo_toy_01"))
        XCTAssertNil(DiaryShareContent.firstFurnitureID(forPhotoID: "photo_cozy_01"))
        XCTAssertNil(DiaryShareContent.firstFurnitureID(forPhotoID: "photo_xmas_01"))
        XCTAssertNil(DiaryShareContent.firstFurnitureID(forPhotoID: "photo_xq_08"))

        let now = makeUTCDate(year: 2026, month: 6, day: 1, hour: 12)
        var state = DiaryGameState.fresh(now: now, calendar: utcCal)
        state.home.layout = []
        XCTAssertEqual(DiaryShareContent.roomForFurnitureShare(.catBed, in: state), .bedroom)
        state.home.layout = [PlacedFurniture(id: .catBed, room: .livingroom, x: 0.5, bottom: 0.7, flip: true)]
        XCTAssertEqual(DiaryShareContent.roomForFurnitureShare(.catBed, in: state), .livingroom)

        // 3. Collage photos take up to 4 latest core photos, excluding extra, Treasure Album, and festival photos.
        state.diary.photos = [
            "photo_toy_01",
            "photo_xq_01",
            "photo_food_01",
            "photo_cozy_01",
            "photo_daily_01",
            "photo_duo_01",
            "photo_toy_02",
            "photo_xmas_01",
            "photo_daily_02",
            "photo_toy_02", // duplicate ignored
        ]
        XCTAssertEqual(
            DiaryShareContent.collagePhotoIDs(in: state),
            ["photo_food_01", "photo_daily_01", "photo_toy_02", "photo_daily_02"]
        )
    }
}
