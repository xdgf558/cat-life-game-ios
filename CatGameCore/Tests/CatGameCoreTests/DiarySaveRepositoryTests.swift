import XCTest
@testable import CatGameCore

final class DiarySaveRepositoryTests: XCTestCase {
    func testSaveLoadBackupRecoveryAndLegacyFileIsolation() async throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: dir) }
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)

        // Place a legacy v0.21 file to guarantee the new repository never modifies it.
        let legacyURL = dir.appendingPathComponent("cat-life-native-v1.json")
        let legacyBytes = Data("{\"legacy\":true}".utf8)
        try legacyBytes.write(to: legacyURL)

        let repo = DiarySaveRepository(directory: dir)
        let t0 = Date(timeIntervalSince1970: 1_760_000_000)
        var state = try await repo.loadOrCreate(now: t0)
        let d0 = await repo.lastLoadDisposition
        XCTAssertEqual(d0, .created)

        state.coins = 250
        try await repo.save(state, now: t0.addingTimeInterval(600))
        // Second save creates backup of 250-coin state after backupInterval
        state.coins = 400
        try await repo.save(state, now: t0.addingTimeInterval(1200))

        // Corrupt primary save -> must auto-recover backup cleanly.
        try Data("{corrupt".utf8).write(to: repo.saveURL)
        let recovered = try await repo.loadOrCreate(now: t0.addingTimeInterval(1300))
        let d1 = await repo.lastLoadDisposition
        XCTAssertEqual(d1, .recoveredBackup)
        XCTAssertEqual(recovered.coins, 250)

        // Legacy file untouched byte-for-byte.
        XCTAssertEqual(try Data(contentsOf: legacyURL), legacyBytes)
    }

    func testInMemoryBackupRecoveryLeavesCorruptPrimaryUntouched() async throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: dir) }
        let repo = DiarySaveRepository(directory: dir)
        let t0 = Date(timeIntervalSince1970: 1_760_000_000)
        var state = try await repo.loadOrCreate(now: t0)
        state.coins = 321
        try await repo.save(state, now: t0.addingTimeInterval(60))
        try? FileManager.default.removeItem(at: repo.backupURL)
        try FileManager.default.copyItem(at: repo.saveURL, to: repo.backupURL)
        let corrupt = Data("{corrupt".utf8)
        try corrupt.write(to: repo.saveURL)

        let recovered = try await repo.loadExisting(persistRecovery: false)
        let disposition = await repo.lastLoadDisposition
        XCTAssertEqual(recovered?.coins, 321)
        XCTAssertEqual(disposition, .recoveredBackup)
        XCTAssertEqual(try Data(contentsOf: repo.saveURL), corrupt, "Read-only recovery must not rewrite the primary")

        // Default recovery still repairs the primary for normal launches.
        _ = try await repo.loadExisting()
        XCTAssertNotEqual(try Data(contentsOf: repo.saveURL), corrupt)
    }

    func testNewerSchemaVersionIsRejectedWithoutOverwriting() async throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: dir) }
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)

        let repo = DiarySaveRepository(directory: dir)
        try Data("{\"schemaVersion\":99}".utf8).write(to: repo.saveURL)
        do {
            _ = try await repo.loadOrCreate()
            XCTFail("Expected unsupportedSchemaVersion")
        } catch let error as SaveRepositoryError {
            XCTAssertEqual(error, .unsupportedSchemaVersion(99))
        }
    }

    func testNonGregorianCalendarsProduceValidGregorianDayKeyAndRespectLocalTimezone() async throws {
        // 2026-11-26 16:30:00 UTC -> 2026-11-26 in UTC, 2026-11-27 00:30 in UTC+8.
        var utcComps = DateComponents()
        utcComps.calendar = Calendar(identifier: .gregorian)
        utcComps.timeZone = TimeZone(secondsFromGMT: 0)
        utcComps.year = 2026
        utcComps.month = 11
        utcComps.day = 26
        utcComps.hour = 16
        utcComps.minute = 30
        let sampleDate = try XCTUnwrap(utcComps.date)

        let tzUTC = try XCTUnwrap(TimeZone(secondsFromGMT: 0))
        let tzPlus8 = try XCTUnwrap(TimeZone(secondsFromGMT: 8 * 3600))

        for identifier in [Calendar.Identifier.republicOfChina, .japanese, .persian] {
            var utcCal = Calendar(identifier: identifier)
            utcCal.timeZone = tzUTC

            let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
            defer { try? FileManager.default.removeItem(at: dir) }
            let repo = DiarySaveRepository(directory: dir)

            let created = try await repo.loadOrCreate(now: sampleDate, calendar: utcCal)
            XCTAssertEqual(created.dayKey, 20261126, "Calendar \(identifier) in UTC should produce Gregorian 20261126")
            XCTAssertTrue(created.isValid)

            var plus8Cal = Calendar(identifier: identifier)
            plus8Cal.timeZone = tzPlus8
            XCTAssertEqual(
                DayClock.dayKey(for: DayClock.epochMs(sampleDate), calendar: plus8Cal),
                20261127,
                "Calendar \(identifier) in UTC+8 must roll over at local midnight"
            )
            XCTAssertEqual(DayClock.hour(for: DayClock.epochMs(sampleDate), calendar: plus8Cal), 0)
        }
    }

    func testOutOfRangeFiniteMoodAndSatietyFailValidationAndRecoverBackup() async throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: dir) }
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)

        let repo = DiarySaveRepository(directory: dir)
        let t0 = Date(timeIntervalSince1970: 1_760_000_000)
        var state = try await repo.loadOrCreate(now: t0)
        state.coins = 123
        try await repo.save(state, now: t0.addingTimeInterval(600))
        state.coins = 200
        try await repo.save(state, now: t0.addingTimeInterval(1200))

        // Out-of-range finite values must be rejected by isValid & save()
        var hugeMood = state
        hugeMood.primaryCat.mood = 1e300
        XCTAssertFalse(hugeMood.isValid)

        var negativeMood = state
        negativeMood.primaryCat.mood = -1
        XCTAssertFalse(negativeMood.isValid)

        var overSatiety = state
        overSatiety.primaryCat.satiety = 101
        XCTAssertFalse(overSatiety.isValid)

        do {
            try await repo.save(hugeMood, now: t0.addingTimeInterval(1300))
            XCTFail("Expected invalidSnapshot when saving out-of-range mood")
        } catch let error as SaveRepositoryError {
            XCTAssertEqual(error, .invalidSnapshot)
        }

        // Write corrupt snapshot directly to primary file -> load must recover backup.
        let corruptBytes = try JSONEncoder().encode(hugeMood)
        try corruptBytes.write(to: repo.saveURL)

        let recovered = try await repo.loadOrCreate(now: t0.addingTimeInterval(1400))
        let disposition = await repo.lastLoadDisposition
        XCTAssertEqual(disposition, .recoveredBackup)
        XCTAssertEqual(recovered.coins, 123)
    }

    func testCorruptTimestampsTriggerBackupRecoveryAndAvoidOverflow() async throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: dir) }
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)

        let repo = DiarySaveRepository(directory: dir)
        let t0 = Date(timeIntervalSince1970: 1_760_000_000)
        var state = try await repo.loadOrCreate(now: t0)
        state.coins = 310
        try await repo.save(state, now: t0.addingTimeInterval(600))
        state.coins = 500
        try await repo.save(state, now: t0.addingTimeInterval(1200))

        var catMinUpdated = state
        catMinUpdated.primaryCat.updatedAt = .min
        XCTAssertFalse(catMinUpdated.isValid)

        var catMinPet = state
        catMinPet.primaryCat.lastPetAt = .min
        XCTAssertFalse(catMinPet.isValid)

        var energyMinUpdated = state
        energyMinUpdated.energy.updatedAt = .min
        XCTAssertFalse(energyMinUpdated.isValid)

        var visitMin = state
        visitMin.home.lastVisitAt = .min
        XCTAssertFalse(visitMin.isValid)

        var offerMax = state
        offerMax.ads.lastOfferAt = .max
        XCTAssertFalse(offerMax.isValid)

        var negativeCreated = state
        negativeCreated.createdAt = -1
        XCTAssertFalse(negativeCreated.isValid)

        // Write corrupt primary save with cat.updatedAt == Int64.min -> must recover backup cleanly.
        try JSONEncoder().encode(catMinUpdated).write(to: repo.saveURL)
        let launchDate = t0.addingTimeInterval(1500)
        let recovered = try await repo.loadOrCreate(now: launchDate)
        let disposition = await repo.lastLoadDisposition
        XCTAssertEqual(disposition, .recoveredBackup)
        XCTAssertEqual(recovered.coins, 310)

        // Defense-in-depth: settlement helpers must not trap even if fed extreme timestamps in memory.
        let nowMs = DayClock.epochMs(launchDate)
        XCTAssertEqual(DayClock.elapsedMs(from: .min, to: nowMs), .max)
        DiaryHome.settleCats(&catMinUpdated, now: nowMs)
        XCTAssertEqual(catMinUpdated.primaryCat.satiety, 0, accuracy: 0.01)
        energyMinUpdated.energy.current = 0
        XCTAssertEqual(DiaryEnergy.settle(&energyMinUpdated, now: nowMs), DiaryBalance.default.energy.max)
    }

    func testNonExistentGregorianDatesFailValidationAndRecoverBackup() async throws {
        XCTAssertFalse(DayClock.isValidDayKey(20_269_999))
        XCTAssertFalse(DayClock.isValidDayKey(20_260_001))
        XCTAssertFalse(DayClock.isValidDayKey(20_261_301))
        XCTAssertFalse(DayClock.isValidDayKey(20_260_100))
        XCTAssertFalse(DayClock.isValidDayKey(20_260_132))
        XCTAssertFalse(DayClock.isValidDayKey(20_260_229)) // 2026 is not a leap year
        XCTAssertFalse(DayClock.isValidDayKey(20_260_431)) // April has 30 days
        XCTAssertTrue(DayClock.isValidDayKey(20_240_229))  // 2024 is a leap year
        XCTAssertTrue(DayClock.isValidDayKey(20_261_231))

        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: dir) }
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)

        var utcCal = Calendar(identifier: .gregorian)
        utcCal.timeZone = try XCTUnwrap(TimeZone(secondsFromGMT: 0))

        var novComps = DateComponents()
        novComps.calendar = utcCal
        novComps.timeZone = utcCal.timeZone
        novComps.year = 2026
        novComps.month = 11
        novComps.day = 27
        novComps.hour = 12
        let nov27 = try XCTUnwrap(novComps.date)

        var decComps = novComps
        decComps.month = 12
        decComps.day = 31
        let dec31 = try XCTUnwrap(decComps.date)

        let repo = DiarySaveRepository(directory: dir)
        var state = try await repo.loadOrCreate(now: nov27, calendar: utcCal)
        state.coins = 180
        state.orders.rerollsUsedToday = 1
        try await repo.save(state, now: nov27.addingTimeInterval(600))

        state.coins = 260
        try await repo.save(state, now: nov27.addingTimeInterval(1200))

        // Corrupt primary save with impossible calendar date 20269999 -> must recover backup!
        var invalidDateState = state
        invalidDateState.dayKey = 20_269_999
        XCTAssertFalse(invalidDateState.isValid)
        try JSONEncoder().encode(invalidDateState).write(to: repo.saveURL)

        var recovered = try await repo.loadOrCreate(now: dec31, calendar: utcCal)
        let disposition = await repo.lastLoadDisposition
        XCTAssertEqual(disposition, .recoveredBackup)
        XCTAssertEqual(recovered.coins, 180)
        XCTAssertEqual(recovered.dayKey, 20_261_127)

        // Advancing to Dec 31 refreshes daily rerolls cleanly because 20269999 did not poison dayKey.
        XCTAssertTrue(recovered.rollDay(now: DayClock.epochMs(dec31), calendar: utcCal))
        XCTAssertEqual(recovered.dayKey, 20_261_231)
        XCTAssertEqual(recovered.orders.rerollsUsedToday, 0)
    }

    func testLastSavedAtPersistsActualWriteTimestampAcrossReload() async throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: dir) }

        let actionTime = Date(timeIntervalSince1970: 1_760_000_000)
        let retrySaveTime = actionTime.addingTimeInterval(2 * 3600 + 10 * 60) // +2h10m
        let relaunchTime = retrySaveTime.addingTimeInterval(300)

        let repo1 = DiarySaveRepository(directory: dir)
        var state = try await repo1.loadOrCreate(now: actionTime)
        state.coins = 77
        state.updatedAt = DayClock.epochMs(actionTime)

        // Persist later at retrySaveTime while state.updatedAt remains actionTime.
        try await repo1.save(state, now: retrySaveTime)
        let savedAfterWrite = await repo1.lastSavedAt
        XCTAssertEqual(savedAfterWrite, retrySaveTime)

        // Cold reload with a fresh repository must restore retrySaveTime rather than rolling back to actionTime.
        let repo2 = DiarySaveRepository(directory: dir)
        let reloaded = try await repo2.loadOrCreate(now: relaunchTime)
        let savedAfterReload = await repo2.lastSavedAt
        XCTAssertEqual(reloaded.coins, 77)
        XCTAssertEqual(reloaded.updatedAt, DayClock.epochMs(actionTime))
        XCTAssertEqual(savedAfterReload, retrySaveTime)
    }

    func testCustomCatNameNormalizationCompatibilityValidationAndPersistence() async throws {
        // 1. Normalization edge cases (including composite ZWJ emoji & invisible bidi/ZWSP controls)
        XCTAssertNil(DiaryCatState.normalizeCustomName(nil))
        XCTAssertNil(DiaryCatState.normalizeCustomName("   \n\t  "))
        XCTAssertNil(DiaryCatState.normalizeCustomName("\u{200B}\u{200D}\u{FEFF}"))
        XCTAssertEqual(DiaryCatState.sanitizedNameLength("   "), 0)
        XCTAssertEqual(DiaryCatState.normalizeCustomName("  焦糖\n布丁  "), "焦糖 布丁")
        XCTAssertEqual(DiaryCatState.normalizeCustomName("123456789012345"), "123456789012")
        XCTAssertEqual(DiaryCatState.normalizeCustomName("橘座\u{0007}大王"), "橘座大王")
        XCTAssertEqual(DiaryCatState.normalizeCustomName("\u{202E}猫"), "猫")
        XCTAssertEqual(DiaryCatState.normalizeCustomName("👩‍🚀"), "👩‍🚀")
        XCTAssertEqual(DiaryCatState.normalizeCustomName("👩‍🚀")?.count, 1)
        XCTAssertEqual(DiaryCatState.sanitizedNameLength("👩‍🚀"), 1)
        XCTAssertTrue(DiaryCatState.isValidStoredCustomName("👩‍🚀"))
        XCTAssertEqual(DiaryCatState.normalizeCustomName("👨‍👩‍👧‍👦小猫"), "👨‍👩‍👧‍👦小猫")
        XCTAssertEqual(DiaryCatState.sanitizedNameLength("👨‍👩‍👧‍👦小猫"), 3)

        // 2. Existing 1.1.0 (schemaVersion == 4) save without `customName` migrates losslessly to schemaVersion == 5,
        //    and persists schemaVersion == 5 (> 4) so downgrading to 1.1.0 cannot silently drop `customName`.
        XCTAssertGreaterThanOrEqual(DiaryGameState.currentSchemaVersion, 5)
        let t0 = Date(timeIntervalSince1970: 1_760_000_000)
        let nowMs = DayClock.epochMs(t0)
        let fresh = DiaryGameState.fresh(now: nowMs)
        let rawFresh = try JSONEncoder().encode(fresh)
        var v4JSON = try XCTUnwrap(JSONSerialization.jsonObject(with: rawFresh) as? [String: Any])
        v4JSON["schemaVersion"] = 4
        let v4Data = try JSONSerialization.data(withJSONObject: v4JSON)
        let decoded = try JSONDecoder().decode(DiaryGameState.self, from: v4Data)
        XCTAssertEqual(decoded.schemaVersion, DiaryGameState.currentSchemaVersion)
        XCTAssertNil(decoded.primaryCat.customName)
        XCTAssertTrue(decoded.isValid)

        // 3. Engine renameCat rejects unadopted Xueqiu, is idempotent, and updates adopted cats
        let engine = DiaryGameEngine(state: decoded)
        let rejectXueqiu = engine.renameCat(.xueqiu, to: "棉花糖", now: nowMs + 1000)
        XCTAssertFalse(rejectXueqiu.value)
        XCTAssertFalse(rejectXueqiu.didMutate)

        let rename1 = engine.renameCat(.xiaoju, to: "  橘座大人  ", now: nowMs + 2000)
        XCTAssertTrue(rename1.value)
        XCTAssertTrue(rename1.didMutate)
        XCTAssertEqual(engine.state.primaryCat.customName, "橘座大人")
        XCTAssertEqual(rename1.events, [.catRenamed(cat: .xiaoju, customName: "橘座大人")])

        let idempotent = engine.renameCat(.xiaoju, to: "橘座大人", now: nowMs + 3000)
        XCTAssertTrue(idempotent.value)
        XCTAssertFalse(idempotent.didMutate)

        // Adopt Xueqiu and verify both custom names & schemaVersion == 5 persist across reload
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: dir) }
        let repo = DiarySaveRepository(directory: dir)
        var withBoth = engine.state
        withBoth.cats[.xueqiu] = DiaryCatState(id: .xueqiu, now: nowMs + 4000, customName: "👩‍🚀")
        try await repo.save(withBoth, now: t0.addingTimeInterval(600))

        let savedDiskJSON = try XCTUnwrap(JSONSerialization.jsonObject(with: Data(contentsOf: repo.saveURL)) as? [String: Any])
        XCTAssertEqual(savedDiskJSON["schemaVersion"] as? Int, DiaryGameState.currentSchemaVersion)

        let reloaded = try await DiarySaveRepository(directory: dir).loadOrCreate(now: t0.addingTimeInterval(900))
        XCTAssertEqual(reloaded.primaryCat.customName, "橘座大人")
        XCTAssertEqual(reloaded.cats[.xueqiu]?.customName, "👩‍🚀")

        // 4. Corrupt saves with whitespace-only, untrimmed, control chars, invisible ZWSP, or oversized customName fail validation
        for bad in ["   ", " 焦糖 ", "坏\n名字", "猫\u{200B}", String(repeating: "猫", count: DiaryCatState.maxCustomNameLength + 1)] {
            var badState = reloaded
            badState.cats[.xiaoju]?.customName = bad
            XCTAssertFalse(badState.isValid, "Expected invalid customName: \(bad.debugDescription)")
        }
    }

    func testLegacyV5SaveDecodesCleanlyWithAdoptedXueqiuAndPreservesCanonicalCats() async throws {
        // Frozen, immutable schemaVersion == 5 payload captured from v1.2.0 (never regenerated from
        // live DiaryGameState.fresh) so any future non-optional field or parallel adoption flag that
        // breaks backward compatibility with real v5 saves fails immediately.
        let frozenV5JSON = #"""
        {
          "ads": {"claimedKeys":[],"disabledToday":[],"ledger":[],"nextClaimSeq":1,"offeredMaterialKeys":[],"offeredTargetIDs":[],"refusals":["material",0,"wage",0],"used":["material",0,"wage",0]},
          "board": {"cells":[null,null,null,null,null,null,null,null,null,null,null,null,null,null,null,null,null,null,null,null,null,null,null,null,null,null,null,null,null,null,null,null,null,null,null,null,null,null,null,null,null,null],"pending":[]},
          "cats": ["xiaoju",{"customName":"橘座","feedCount":0,"flags":{"fullBelly":false,"hungry":false,"toyWornOut":false},"furnitureUsed":[],"id":"xiaoju","itemsTried":[],"level":6,"mood":50,"petCount":0,"playCount":0,"satiety":80,"updatedAt":1760000000000,"xp":0},"xueqiu",{"customName":"雪团","feedCount":0,"flags":{"fullBelly":false,"hungry":false,"toyWornOut":false},"furnitureUsed":[],"id":"xueqiu","itemsTried":[],"level":1,"mood":50,"petCount":0,"playCount":0,"satiety":80,"updatedAt":1760000000000,"xp":0}],
          "coins": 0,
          "createdAt": 1760000000000,
          "dayKey": 20251009,
          "diary": {"photoDates":{},"photos":[]},
          "energy": {"current":30,"updatedAt":1760000000000},
          "festivalCards": [],
          "home": {"activeSkin":"skin_default","food":[],"furnitureOwned":["window_cushion","cardboard_box"],"layout":[{"bottom":0.14,"flip":false,"id":"window_cushion","room":"livingroom","x":0.45},{"bottom":0.12,"flip":false,"id":"cardboard_box","room":"bedroom","x":0.62}],"outingsDay":0,"outingsToday":0,"outingsTotal":0,"recallUsedToday":false,"skinsOwned":["skin_default"],"storedPlacements":[],"toys":[],"treasures":[]},
          "nextTargetID": 1,
          "orders": {"active":[],"completedTotal":0,"customerProgress":["petshop",0,"ajian",0,"grandma",0],"materialAdOrderIDs":[],"nextID":1,"rerollsUsedToday":0,"storiesSeen":[],"storyBackpay":0},
          "schemaVersion": 5,
          "settings": {"audio":{"catEnabled":true,"catVolume":0.65,"effectsEnabled":true,"effectsVolume":0.65,"haptics":true,"musicEnabled":true,"musicVolume":0.35,"nightQuiet":true,"sceneMusic":true}},
          "tutorialActive": true,
          "updatedAt": 1760000000000
        }
        """#
        let frozenV5Bytes = Data(frozenV5JSON.utf8)

        // Direct decode must succeed without relying on repository fallback.
        let direct = try JSONDecoder().decode(DiaryGameState.self, from: frozenV5Bytes)
        XCTAssertTrue(direct.isValid)
        XCTAssertEqual(direct.primaryCat.level, 6)
        XCTAssertEqual(direct.primaryCat.customName, "橘座")
        XCTAssertEqual(direct.cats[.xueqiu]?.customName, "雪团")

        let t0 = Date(timeIntervalSince1970: 1_760_000_000)
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: dir) }
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)

        let repo = DiarySaveRepository(directory: dir)
        try frozenV5Bytes.write(to: repo.saveURL)

        let loaded = try await repo.loadOrCreate(now: t0.addingTimeInterval(120))
        let disposition = await repo.lastLoadDisposition
        XCTAssertEqual(disposition, .loaded)
        XCTAssertTrue(loaded.isValid)
        XCTAssertEqual(loaded.primaryCat.level, 6)
        XCTAssertEqual(loaded.primaryCat.customName, "橘座")
        XCTAssertNotNil(loaded.cats[.xueqiu], "Canonical cats[.xueqiu] must remain the source of truth for Xueqiu adoption")
        XCTAssertEqual(loaded.cats[.xueqiu]?.customName, "雪团")
        XCTAssertEqual(loaded.home.furnitureOwned, [.windowCushion, .cardboardBox])
        XCTAssertEqual(loaded.home.layout.count, 2)
    }
}
