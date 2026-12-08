import XCTest
@testable import CatGameCore

final class DiaryRenovationTests: XCTestCase {
    private let baseNow: Int64 = 1_765_000_000_000

    private func stateAtLevel(_ level: Int, coins: Int = 20_000) -> DiaryGameState {
        var state = DiaryGameState.fresh(now: baseNow)
        state.tutorialActive = false
        state.coins = coins
        state.cats[.xiaoju]?.level = level
        return state
    }

    func testSchemaV5ToV6MigrationPreservesExistingRoomsAndInitializesEmptyRenovation() throws {
        var v5State = stateAtLevel(9, coins: 4_500)
        v5State.home.furnitureOwned = [.windowCushion, .catBed]
        v5State.home.layout = [
            PlacedFurniture(id: .windowCushion, room: .livingroom, x: 0.30, bottom: 0.72),
            PlacedFurniture(id: .catBed, room: .bedroom, x: 0.62, bottom: 0.75),
        ]
        v5State.cats[.xueqiu] = DiaryCatState(id: .xueqiu, now: baseNow, customName: "小雪")

        let encoded = try JSONEncoder().encode(v5State)
        var obj = try XCTUnwrap(JSONSerialization.jsonObject(with: encoded) as? [String: Any])
        obj["schemaVersion"] = 5
        if var homeObj = obj["home"] as? [String: Any] {
            homeObj.removeValue(forKey: "renovation")
            obj["home"] = homeObj
        }
        let v5Data = try JSONSerialization.data(withJSONObject: obj)

        let migrated = try JSONDecoder().decode(DiaryGameState.self, from: v5Data)
        XCTAssertEqual(migrated.schemaVersion, DiaryGameState.currentSchemaVersion)
        XCTAssertEqual(migrated.home.renovation, .empty)
        XCTAssertEqual(migrated.home.layout.count, 2)
        XCTAssertEqual(migrated.cats[.xueqiu]?.customName, "小雪")
        XCTAssertTrue(DiaryRenovation.shouldShowLoftInvite(migrated))
        XCTAssertTrue(migrated.isValid)
    }

    func testLoftLockedBelowLevel9AndUnlockedAtLevel9() {
        var lv8 = stateAtLevel(8, coins: 10_000)
        lv8.home.furnitureOwned = [.windowCushion]
        XCTAssertFalse(DiaryRenovation.isLoftUnlocked(lv8))
        XCTAssertFalse(DiaryRenovation.shouldShowLoftInvite(lv8))
        XCTAssertEqual(DiaryRenovation.buy(&lv8, id: .debrisClear), .failed(.loftLocked))
        XCTAssertEqual(
            DiaryLayout.placeFurniture(&lv8, id: .windowCushion, room: .loft, x: 0.5, bottom: 0.7),
            .failed(.roomLocked)
        )

        var lv9 = stateAtLevel(9, coins: 10_000)
        lv9.home.furnitureOwned = [.windowCushion]
        XCTAssertTrue(DiaryRenovation.isLoftUnlocked(lv9))
        XCTAssertTrue(DiaryRenovation.shouldShowLoftInvite(lv9))
        if case .placed(let placed) = DiaryLayout.placeFurniture(&lv9, id: .windowCushion, room: .loft, x: 0.5, bottom: 0.7) {
            XCTAssertEqual(placed.room, .loft)
        } else {
            XCTFail("Expected furniture placement in loft to succeed at level 9")
        }
    }

    func testConstructionOrderCoinsDeductionStyleSwitchAndEconomyTotals() {
        // Verify exact pricing spec: minimum full renovation = 3,640; all 13 styles = 12,170
        let allTotal = DiaryRenovation.styles.reduce(0) { $0 + $1.price }
        XCTAssertEqual(allTotal, 12_170)
        let minTotal = RenoSlot.allCases.reduce(0) { acc, slot in
            acc + (DiaryRenovation.styles(for: slot).map(\.price).min() ?? 0)
        }
        XCTAssertEqual(minTotal, 3_640)

        let engine = DiaryGameEngine(state: stateAtLevel(9, coins: 200))
        // Debris must be cleared before floor/wall/window/light
        XCTAssertEqual(engine.buyRenovation(id: .floorOak, now: baseNow + 1000).value, .failed(.debrisNotCleared))
        XCTAssertEqual(engine.buyRenovation(id: .debrisClear, now: baseNow + 2000).value, .failed(.insufficientCoins))
        XCTAssertEqual(engine.state.coins, 200)

        // Fund and complete all 5 steps in custom order (debris -> light -> wall -> floor -> window)
        var funded = engine.state
        funded.coins = 12_170
        let fundedEngine = DiaryGameEngine(state: funded)

        let s1 = fundedEngine.buyRenovation(id: .debrisClear, now: baseNow + 3000)
        XCTAssertEqual(s1.value, .bought(slot: .debris, id: .debrisClear, price: 260, firstForSlot: true, allCompleted: false, newPhotos: ["photo_reno_02"]))
        XCTAssertEqual(fundedEngine.state.home.renovation.equipped[.debris], .debrisClear)
        XCTAssertEqual(fundedEngine.buyRenovation(id: .debrisClear, now: baseNow + 3500).value, .failed(.alreadyOwned))

        let s2 = fundedEngine.buyRenovation(id: .lightRattan, now: baseNow + 4000)
        XCTAssertEqual(s2.value, .bought(slot: .light, id: .lightRattan, price: 880, firstForSlot: true, allCompleted: false, newPhotos: []))

        let s3 = fundedEngine.buyRenovation(id: .wallCream, now: baseNow + 5000)
        XCTAssertEqual(s3.value, .bought(slot: .wall, id: .wallCream, price: 720, firstForSlot: true, allCompleted: false, newPhotos: ["photo_reno_04"]))

        let s4 = fundedEngine.buyRenovation(id: .floorOak, now: baseNow + 6000)
        XCTAssertEqual(s4.value, .bought(slot: .floor, id: .floorOak, price: 680, firstForSlot: true, allCompleted: false, newPhotos: ["photo_reno_03"]))

        let s5 = fundedEngine.buyRenovation(id: .winSunlight, now: baseNow + 7000)
        XCTAssertEqual(s5.value, .bought(slot: .window, id: .winSunlight, price: 1_100, firstForSlot: true, allCompleted: true, newPhotos: ["photo_reno_05", "photo_reno_06"]))
        XCTAssertEqual(DiaryRenovation.progress(fundedEngine.state).done, 5)
        XCTAssertEqual(fundedEngine.state.coins, 12_170 - 3_640)

        // Buying a second style in an already-completed slot marks firstForSlot = false and allCompleted = false, and auto-equips it
        let s6 = fundedEngine.buyRenovation(id: .floorHerringbone, now: baseNow + 8000)
        XCTAssertEqual(s6.value, .bought(slot: .floor, id: .floorHerringbone, price: 920, firstForSlot: false, allCompleted: false, newPhotos: []))
        XCTAssertEqual(fundedEngine.state.home.renovation.equipped[.floor], .floorHerringbone)

        // Equipping an owned style is free; equipping an unowned style fails
        let coinsBeforeEquip = fundedEngine.state.coins
        let eqOk = fundedEngine.equipRenovation(id: .floorOak, now: baseNow + 9000)
        XCTAssertEqual(eqOk.value, .equipped(slot: .floor, id: .floorOak))
        XCTAssertEqual(fundedEngine.state.home.renovation.equipped[.floor], .floorOak)
        XCTAssertEqual(fundedEngine.state.coins, coinsBeforeEquip)
        XCTAssertEqual(fundedEngine.equipRenovation(id: .floorTerrazzo, now: baseNow + 9500).value, .failed(.notOwned))
    }

    func testTamperedRenovationSaveSanitizesUnknownAndUnownedStyles() throws {
        let state = stateAtLevel(9, coins: 500)
        let encoded = try JSONEncoder().encode(state)
        var obj = try XCTUnwrap(JSONSerialization.jsonObject(with: encoded) as? [String: Any])
        var homeObj = try XCTUnwrap(obj["home"] as? [String: Any])
        homeObj["renovation"] = [
            "owned": ["debris_clear", "floor_oak", "floor_oak", "totally_fake_style"],
            "equipped": [
                "debris": "debris_clear",
                "floor": "floor_herringbone", // not owned!
                "wall": "floor_oak",          // wrong slot!
                "light": "fake_light",        // unknown!
            ],
            "inviteSeen": true,
        ]
        obj["home"] = homeObj
        let tamperedData = try JSONSerialization.data(withJSONObject: obj)

        let decoded = try JSONDecoder().decode(DiaryGameState.self, from: tamperedData)
        XCTAssertTrue(decoded.isValid)
        XCTAssertEqual(decoded.home.renovation.owned, [.debrisClear, .floorOak])
        XCTAssertEqual(decoded.home.renovation.equipped, [.debris: .debrisClear])
        XCTAssertTrue(decoded.home.renovation.inviteSeen)
    }

    func testCrossRoomFurniturePlacementFlipAndStoreInLoftPersists() async throws {
        var state = stateAtLevel(9, coins: 1_000)
        state.home.furnitureOwned = [.windowCushion, .catBed]
        let engine = DiaryGameEngine(state: state)

        let placed = engine.placeFurniture(id: .catBed, room: .loft, x: 0.35, bottom: 0.72, now: baseNow + 1000)
        if case .placed(let item) = placed.value {
            XCTAssertEqual(item.room, .loft)
        } else {
            XCTFail("Expected catBed placement in loft")
        }
        var flippedState = engine.state
        let flipped = DiaryLayout.toggleFurnitureFlip(&flippedState, id: .catBed)
        XCTAssertEqual(flipped, .flipped(true))

        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: dir) }
        let repo = DiarySaveRepository(directory: dir)
        try await repo.save(flippedState, now: Date(timeIntervalSince1970: Double(baseNow) / 1000))

        let reloaded = try await DiarySaveRepository(directory: dir).loadOrCreate(now: Date(timeIntervalSince1970: Double(baseNow) / 1000 + 60))
        let persisted = DiaryLayout.placement(of: .catBed, in: reloaded)
        XCTAssertEqual(persisted?.room, .loft)
        XCTAssertEqual(persisted?.flip, true)

        var mutableReloaded = reloaded
        XCTAssertEqual(DiaryLayout.storeFurniture(&mutableReloaded, id: .catBed), .stored)
        XCTAssertNil(DiaryLayout.placement(of: .catBed, in: mutableReloaded))
    }

    func testMissingRenovationOwnedInPrimarySaveRecoversIntactBackup() async throws {
        var state = stateAtLevel(9, coins: 2_000)
        _ = DiaryRenovation.buy(&state, id: .debrisClear)
        _ = DiaryRenovation.buy(&state, id: .floorOak)

        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: dir) }
        let repo = DiarySaveRepository(directory: dir)
        let t0 = Date(timeIntervalSince1970: Double(baseNow) / 1000)
        // Two distinct saves rotate the intact renovated state into the backup file.
        try await repo.save(state, now: t0)
        var state2 = state
        state2.coins += 10
        try await repo.save(state2, now: t0.addingTimeInterval(360))

        // Corrupt the primary file by removing `home.renovation.owned`.
        let primaryURL = repo.saveURL
        let rawData = try Data(contentsOf: primaryURL)
        var obj = try XCTUnwrap(JSONSerialization.jsonObject(with: rawData) as? [String: Any])
        var homeObj = try XCTUnwrap(obj["home"] as? [String: Any])
        var renoObj = try XCTUnwrap(homeObj["renovation"] as? [String: Any])
        renoObj.removeValue(forKey: "owned")
        homeObj["renovation"] = renoObj
        obj["home"] = homeObj
        try JSONSerialization.data(withJSONObject: obj).write(to: primaryURL, options: .atomic)

        let freshRepo = DiarySaveRepository(directory: dir)
        let recovered = try await freshRepo.loadOrCreate(now: t0.addingTimeInterval(400))
        let disposition = await freshRepo.lastLoadDisposition
        XCTAssertEqual(disposition, .recoveredBackup)
        XCTAssertEqual(recovered.home.renovation.owned, [.debrisClear, .floorOak])
        XCTAssertEqual(recovered.home.renovation.equipped[.floor], .floorOak)
    }

    // MARK: - PR B: Positive Loft Comfort Tests

    func testComfortLockedBelowLv9HasZeroImpact() {
        var state = stateAtLevel(8, coins: 1_000)
        // Even if furniture sits in other rooms, Lv.8 gets pure baseline (0 comfort, 50 mood, 1.0 decay)
        state.home.furnitureOwned = [.catBed, .sofaCover, .windowCushion]
        state.home.layout = [
            PlacedFurniture(id: .catBed, room: .livingroom, x: 0.3, bottom: 0.7, flip: false),
            PlacedFurniture(id: .sofaCover, room: .bedroom, x: 0.5, bottom: 0.7, flip: false),
        ]
        let info = DiaryRenovation.comfort(state)
        XCTAssertEqual(info.score, 0)
        XCTAssertEqual(info.hardScore, 0)
        XCTAssertEqual(info.softScore, 0)
        XCTAssertEqual(info.tierIndex, 0)
        XCTAssertEqual(info.moodBaseline, DiaryBalance.default.cat.moodBaseline)
        XCTAssertEqual(info.satietyDecayScale, 1.0)
        XCTAssertEqual(info.rareTreasureBoost, 0)
    }

    func testComfortFormulaHardSoftCapsAndFourTiers() {
        var state = stateAtLevel(9, coins: 20_000)

        // 0 slots + 0 loft furniture = 0 (Tier 0)
        var info = DiaryRenovation.comfort(state)
        XCTAssertEqual(info.score, 0)
        XCTAssertEqual(info.tierIndex, 0)
        XCTAssertEqual(info.moodBaseline, 50)
        XCTAssertEqual(info.satietyDecayScale, 1.0)

        // Furniture in non-loft rooms does NOT count toward loft comfort
        state.home.layout = [
            PlacedFurniture(id: .catBed, room: .livingroom, x: 0.4, bottom: 0.7, flip: false),
            PlacedFurniture(id: .sofaCover, room: .bedroom, x: 0.5, bottom: 0.7, flip: false),
        ]
        XCTAssertEqual(DiaryRenovation.comfort(state).softScore, 0)

        // 2 hard slots (24) + 1 loft furniture (5) = 29 (Tier 1: 25..54)
        _ = DiaryRenovation.buy(&state, id: .debrisClear)
        _ = DiaryRenovation.buy(&state, id: .floorOak)
        state.home.layout.append(PlacedFurniture(id: .windowCushion, room: .loft, x: 0.4, bottom: 0.7, flip: false))
        info = DiaryRenovation.comfort(state)
        XCTAssertEqual(info.hardScore, 24)
        XCTAssertEqual(info.softScore, 5)
        XCTAssertEqual(info.score, 29)
        XCTAssertEqual(info.tierIndex, 1)
        XCTAssertEqual(info.moodBaseline, 60)
        XCTAssertEqual(info.satietyDecayScale, 0.9, accuracy: 0.0001)
        XCTAssertEqual(info.rareTreasureBoost, 0)

        // Complete all 5 hard slots = 60 hard + 5 soft = 65 (Tier 2: 55..84)
        _ = DiaryRenovation.buy(&state, id: .wallCream)
        _ = DiaryRenovation.buy(&state, id: .winSunlight)
        _ = DiaryRenovation.buy(&state, id: .lightRattan)
        info = DiaryRenovation.comfort(state)
        XCTAssertEqual(info.hardScore, 60)
        XCTAssertEqual(info.score, 65)
        XCTAssertEqual(info.tierIndex, 2)
        XCTAssertEqual(info.moodBaseline, 70)
        XCTAssertEqual(info.satietyDecayScale, 0.8, accuracy: 0.0001)

        // Place 10 pieces in loft -> soft score capped at 8 * 5 = 40 -> total capped at 100 (Tier 3: 85..100)
        let extraFurniture = Array(DiaryCatalog.furniture.prefix(10))
        state.home.layout = extraFurniture.map {
            PlacedFurniture(id: $0.id, room: .loft, x: 0.5, bottom: 0.7, flip: false)
        }
        info = DiaryRenovation.comfort(state)
        XCTAssertEqual(info.loftFurnitureCount, 10)
        XCTAssertEqual(info.countedFurnitureCount, 8)
        XCTAssertEqual(info.softScore, 40)
        XCTAssertEqual(info.score, 100)
        XCTAssertEqual(info.tierIndex, 3)
        XCTAssertEqual(info.moodBaseline, 80)
        XCTAssertEqual(info.satietyDecayScale, 0.75, accuracy: 0.0001)
        XCTAssertEqual(info.rareTreasureBoost, 0.15, accuracy: 0.0001)
        XCTAssertNil(DiaryRenovation.nextComfortTier(after: info))
    }

    func testComfortPositiveMoodDriftAndSlowerSatietyDecay() {
        let sixHoursMs = 6 * DayClock.hourMs

        // Baseline Lv.9 unrenovated (0 comfort): zero negative penalty
        var rawState = stateAtLevel(9, coins: 10_000)
        rawState.primaryCat.satiety = 80
        rawState.primaryCat.mood = 60
        rawState.primaryCat.updatedAt = baseNow
        DiaryHome.settleCats(&rawState, now: baseNow + sixHoursMs)
        XCTAssertEqual(rawState.primaryCat.satiety, 30, accuracy: 0.01) // 6h of 12h full decay = -50
        XCTAssertEqual(rawState.primaryCat.mood, 50, accuracy: 0.01)    // drifts down to baseline 50

        // Max comfort Lv.9 (85+): mood drifts UP to 80, satiety decays 25% slower (-37.5 instead of -50)
        var cozyState = stateAtLevel(9, coins: 20_000)
        _ = DiaryRenovation.buy(&cozyState, id: .debrisClear)
        _ = DiaryRenovation.buy(&cozyState, id: .floorOak)
        _ = DiaryRenovation.buy(&cozyState, id: .wallMint)
        _ = DiaryRenovation.buy(&cozyState, id: .winArch)
        _ = DiaryRenovation.buy(&cozyState, id: .lightRattan)
        cozyState.home.layout = Array(DiaryCatalog.furniture.prefix(6)).map {
            PlacedFurniture(id: $0.id, room: .loft, x: 0.5, bottom: 0.7, flip: false)
        }
        XCTAssertEqual(DiaryRenovation.comfort(cozyState).score, 90)
        cozyState.primaryCat.satiety = 80
        cozyState.primaryCat.mood = 60
        cozyState.primaryCat.updatedAt = baseNow
        DiaryHome.settleCats(&cozyState, now: baseNow + sixHoursMs)
        XCTAssertEqual(cozyState.primaryCat.satiety, 42.5, accuracy: 0.01) // 80 - 50 * 0.75 = 42.5
        XCTAssertEqual(cozyState.primaryCat.mood, 80, accuracy: 0.01)      // drifts UP to 80!
    }

    func testComfortMaxTierBoostsRareOutingTreasureRate() {
        let packed = MergeItem(chain: .food, level: 4)
        var baseRare = 0
        var boostedRare = 0
        let rareOrLegend: Set<TreasureID> = Set(
            DiaryCatalog.treasures.filter { $0.rarity == .rare || $0.rarity == .legend }.map(\.id)
        )
        for seed in 1...4_000 {
            var r1 = SeededRNG(seed: seed)
            if rareOrLegend.contains(DiaryOuting.pickTreasure(spot: .garden, packed: packed, rareBoost: 0, rng: &r1)) {
                baseRare += 1
            }
            var r2 = SeededRNG(seed: seed)
            if rareOrLegend.contains(DiaryOuting.pickTreasure(spot: .garden, packed: packed, rareBoost: 0.15, rng: &r2)) {
                boostedRare += 1
            }
        }
        XCTAssertGreaterThan(boostedRare, baseRare + 40, "15% rare boost should measurably raise rare/legend treasure drops")
    }

    // MARK: - PR C: Loft Photos, Milestone & v6 -> v7 Migration Tests

    func testLoftPhotosTriggerInOrderAndStayIsolatedFromCore36AndAlbum() {
        let engine = DiaryGameEngine(state: stateAtLevel(9, coins: 15_000))
        let day1 = baseNow + 1_000
        let day5 = day1 + 4 * DayClock.dayMs

        // Entering loft captures photo_reno_01 and sets movedInAt once
        let entry1 = engine.enterLoft(now: day1)
        XCTAssertEqual(entry1.value, "photo_reno_01")
        XCTAssertEqual(engine.state.home.renovation.movedInAt, day1)
        XCTAssertNil(engine.enterLoft(now: day1 + 5_000).value)

        // Completing 5 slots in canonical order triggers photo_reno_02..06
        _ = engine.buyRenovation(id: .debrisClear, now: day1 + 10_000)
        _ = engine.buyRenovation(id: .floorOak, now: day1 + 20_000)
        _ = engine.buyRenovation(id: .wallMint, now: day1 + 30_000)
        _ = engine.buyRenovation(id: .winArch, now: day1 + 40_000)
        XCTAssertFalse(DiaryMilestones.reached(engine.state, now: day5).contains(.loftDone))

        let final = engine.buyRenovation(id: .lightRattan, now: day5)
        if case .bought(_, _, _, _, let allDone, let newPhotos) = final.value {
            XCTAssertTrue(allDone)
            XCTAssertEqual(newPhotos, ["photo_reno_06"])
        } else {
            XCTFail("Expected final renovation purchase to succeed")
        }

        XCTAssertEqual(engine.state.home.renovation.completedAt, day5)
        XCTAssertEqual(DiaryRenovation.renovationDays(engine.state, now: day5), 5)
        XCTAssertTrue(DiaryMilestones.reached(engine.state, now: day5).contains(.loftDone))

        for def in DiaryCatalog.renovationPhotos {
            XCTAssertTrue(engine.state.diary.photos.contains(def.id), "Expected \(def.id) to be collected")
        }
        // Core 36 diary progress and Treasure Album lock MUST be 100% isolated from the 6 loft photos
        XCTAssertEqual(DiaryHome.photoProgress(engine.state).got, 0)
        XCTAssertEqual(DiaryHome.photoProgress(engine.state).total, 36)
        XCTAssertFalse(DiaryAlbum.isOpen(engine.state))
    }

    func testSchemaV6CompletedRenovationMigratesToV7BackfillsAllSixPhotosAndOmitsFakeMoveInDate() throws {
        var state = stateAtLevel(9, coins: 15_000)
        // Simulate a 200-day veteran player who finished all 5 loft slots on schema v6 (before loft photos/timestamps existed).
        state.createdAt = baseNow - 200 * DayClock.dayMs
        state.updatedAt = baseNow
        _ = DiaryRenovation.buy(&state, id: .debrisClear, now: baseNow)
        _ = DiaryRenovation.buy(&state, id: .floorOak, now: baseNow)
        _ = DiaryRenovation.buy(&state, id: .wallCream, now: baseNow)
        _ = DiaryRenovation.buy(&state, id: .winSunlight, now: baseNow)
        _ = DiaryRenovation.buy(&state, id: .lightRattan, now: baseNow)
        state.diary.photos = []
        state.diary.photoDates = [:]

        let encoded = try JSONEncoder().encode(state)
        var obj = try XCTUnwrap(JSONSerialization.jsonObject(with: encoded) as? [String: Any])
        obj["schemaVersion"] = 6
        var homeObj = try XCTUnwrap(obj["home"] as? [String: Any])
        var renoObj = try XCTUnwrap(homeObj["renovation"] as? [String: Any])
        renoObj.removeValue(forKey: "movedInAt")
        renoObj.removeValue(forKey: "completedAt")
        homeObj["renovation"] = renoObj
        obj["home"] = homeObj

        let v6Data = try JSONSerialization.data(withJSONObject: obj)
        var migrated = try JSONDecoder().decode(DiaryGameState.self, from: v6Data)
        XCTAssertEqual(migrated.schemaVersion, DiaryGameState.currentSchemaVersion)
        XCTAssertEqual(migrated.home.renovation.completedAt, migrated.updatedAt)
        XCTAssertNil(migrated.home.renovation.movedInAt, "Must not fabricate movedInAt from account createdAt")
        XCTAssertNil(DiaryRenovation.renovationDays(migrated, now: baseNow))
        for def in DiaryCatalog.renovationPhotos {
            XCTAssertTrue(migrated.diary.photos.contains(def.id), "Expected v6->v7 migration to backfill \(def.id)")
            XCTAssertNil(migrated.diary.photoDates[def.id], "Backfilled v6 photo \(def.id) must not fabricate a capture date")
        }
        XCTAssertTrue(migrated.isValid)

        // Visiting the loft after migration must not fabricate a post-completion movedInAt or duplicate photos.
        XCTAssertNil(DiaryRenovation.enterLoft(&migrated, now: baseNow + 3 * DayClock.dayMs))
        XCTAssertNil(migrated.home.renovation.movedInAt)
    }

    func testSchemaV6PartialRenovationMigratesToV7BackfillsEarnedPhotosAndUnlocksRemaining() throws {
        var state = stateAtLevel(9, coins: 15_000)
        state.createdAt = baseNow - 90 * DayClock.dayMs
        state.updatedAt = baseNow
        _ = DiaryRenovation.buy(&state, id: .debrisClear, now: baseNow)
        _ = DiaryRenovation.buy(&state, id: .floorOak, now: baseNow)
        state.diary.photos = []
        state.diary.photoDates = [:]

        let encoded = try JSONEncoder().encode(state)
        var obj = try XCTUnwrap(JSONSerialization.jsonObject(with: encoded) as? [String: Any])
        obj["schemaVersion"] = 6
        var homeObj = try XCTUnwrap(obj["home"] as? [String: Any])
        var renoObj = try XCTUnwrap(homeObj["renovation"] as? [String: Any])
        renoObj.removeValue(forKey: "movedInAt")
        renoObj.removeValue(forKey: "completedAt")
        homeObj["renovation"] = renoObj
        obj["home"] = homeObj

        let v6Data = try JSONSerialization.data(withJSONObject: obj)
        var migrated = try JSONDecoder().decode(DiaryGameState.self, from: v6Data)
        XCTAssertEqual(Set(migrated.diary.photos), ["photo_reno_01", "photo_reno_02", "photo_reno_03"])
        XCTAssertNil(migrated.diary.photoDates["photo_reno_01"])
        XCTAssertNil(migrated.diary.photoDates["photo_reno_02"])
        XCTAssertNil(migrated.diary.photoDates["photo_reno_03"])
        XCTAssertNil(migrated.home.renovation.movedInAt)
        XCTAssertNil(migrated.home.renovation.completedAt)

        // Entering loft and finishing the remaining 3 slots collects photo_reno_04..06 without inventing movedInAt.
        let later = baseNow + 2 * DayClock.dayMs
        XCTAssertNil(DiaryRenovation.enterLoft(&migrated, now: later))
        _ = DiaryRenovation.buy(&migrated, id: .wallCream, now: later + 1_000)
        _ = DiaryRenovation.buy(&migrated, id: .winSunlight, now: later + 2_000)
        _ = DiaryRenovation.buy(&migrated, id: .lightRattan, now: later + 3_000)

        XCTAssertNil(migrated.home.renovation.movedInAt)
        XCTAssertEqual(migrated.home.renovation.completedAt, later + 3_000)
        XCTAssertNil(DiaryRenovation.renovationDays(migrated, now: later + 3_000))
        XCTAssertNil(migrated.diary.photoDates["photo_reno_01"])
        XCTAssertEqual(migrated.diary.photoDates["photo_reno_04"], later + 1_000)
        XCTAssertEqual(migrated.diary.photoDates["photo_reno_05"], later + 2_000)
        XCTAssertEqual(migrated.diary.photoDates["photo_reno_06"], later + 3_000)
        for def in DiaryCatalog.renovationPhotos {
            XCTAssertTrue(migrated.diary.photos.contains(def.id), "Expected \(def.id) after finishing remaining slots")
        }
    }
}
