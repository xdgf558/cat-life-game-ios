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
        XCTAssertEqual(s1.value, .bought(slot: .debris, id: .debrisClear, price: 260, firstForSlot: true, allCompleted: false))
        XCTAssertEqual(fundedEngine.state.home.renovation.equipped[.debris], .debrisClear)
        XCTAssertEqual(fundedEngine.buyRenovation(id: .debrisClear, now: baseNow + 3500).value, .failed(.alreadyOwned))

        let s2 = fundedEngine.buyRenovation(id: .lightRattan, now: baseNow + 4000)
        XCTAssertEqual(s2.value, .bought(slot: .light, id: .lightRattan, price: 880, firstForSlot: true, allCompleted: false))

        let s3 = fundedEngine.buyRenovation(id: .wallCream, now: baseNow + 5000)
        XCTAssertEqual(s3.value, .bought(slot: .wall, id: .wallCream, price: 720, firstForSlot: true, allCompleted: false))

        let s4 = fundedEngine.buyRenovation(id: .floorOak, now: baseNow + 6000)
        XCTAssertEqual(s4.value, .bought(slot: .floor, id: .floorOak, price: 680, firstForSlot: true, allCompleted: false))

        let s5 = fundedEngine.buyRenovation(id: .winSunlight, now: baseNow + 7000)
        XCTAssertEqual(s5.value, .bought(slot: .window, id: .winSunlight, price: 1_100, firstForSlot: true, allCompleted: true))
        XCTAssertEqual(DiaryRenovation.progress(fundedEngine.state).done, 5)
        XCTAssertEqual(fundedEngine.state.coins, 12_170 - 3_640)

        // Buying a second style in an already-completed slot marks firstForSlot = false and allCompleted = false, and auto-equips it
        let s6 = fundedEngine.buyRenovation(id: .floorHerringbone, now: baseNow + 8000)
        XCTAssertEqual(s6.value, .bought(slot: .floor, id: .floorHerringbone, price: 920, firstForSlot: false, allCompleted: false))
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
}
