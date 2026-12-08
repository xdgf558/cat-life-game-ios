import XCTest
import SwiftUI
import UIKit
import AppTrackingTransparency
import CatGameCore
@testable import CatLife

@MainActor
final class DiaryAppStoreTests: XCTestCase {
    private func makeTempStore(adOutcome: AdPlayResult = .ended) -> (DiaryAppStore, URL) {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let repo = DiarySaveRepository(directory: dir)
        let ad = MockRewardedAdService(immediateOutcome: adOutcome)
        let store = DiaryAppStore(repository: repo, adService: ad)
        return (store, dir)
    }

    func testBootstrapAndCompleteTutorialUpdatesStoreAndDiary() async {
        let (store, dir) = makeTempStore()
        defer { try? FileManager.default.removeItem(at: dir) }

        await store.bootstrap()
        XCTAssertTrue(store.isLoaded)
        XCTAssertEqual(store.state.tutorialStep, .meet)

        store.petCat()
        XCTAssertEqual(store.state.tutorialStep, .gather)

        store.switchScreen(to: .workshop)
        for _ in 0..<4 { store.tapGenerator(.cloth) }
        XCTAssertEqual(store.state.tutorialStep, .merge)

        XCTAssertEqual(store.moveItem(from: 0, to: 1), .merged(MergeItem(chain: .cloth, level: 2)))
        XCTAssertEqual(store.moveItem(from: 2, to: 3), .merged(MergeItem(chain: .cloth, level: 2)))
        XCTAssertEqual(store.moveItem(from: 1, to: 3), .merged(MergeItem(chain: .cloth, level: 3)))
        XCTAssertEqual(store.state.tutorialStep, .bringHome)

        store.bringHome(cellIndex: 3)
        XCTAssertEqual(store.activeScreen, .home)
        XCTAssertEqual(store.state.tutorialStep, .play)

        store.playWithToy(at: 0)
        XCTAssertEqual(store.currentPhotoModalID, DiaryCatalog.tutorialPhotoID)

        store.dismissCurrentPhotoModal()
        XCTAssertEqual(store.state.tutorialStep, .done)
        XCTAssertNotNil(store.state.home.wish)
    }

    func testTrilingualStringsCoverAllKeysAndM2Catalog() {
        let zhKeys = Set(GameStrings.chinese.keys)
        let zhtKeys = Set(GameStrings.traditionalChinese.keys)
        let enKeys = Set(GameStrings.english.keys)
        XCTAssertEqual(zhKeys, zhtKeys, "Traditional Chinese keys must match Simplified Chinese")
        XCTAssertEqual(zhKeys, enKeys, "English keys must match Simplified Chinese")

        XCTAssertEqual(DiaryCatalog.allPhotoIDs.count, 98)
        for photoID in DiaryCatalog.allPhotoIDs {
            XCTAssertNotNil(GameStrings.chinese["photo.\(photoID).title"], photoID)
            XCTAssertNotNil(GameStrings.chinese["photo.\(photoID).caption"], photoID)
        }
        for album in DiaryCatalog.albumPhotos {
            XCTAssertNotNil(GameStrings.chinese["album.hint.\(album.id)"], album.id)
        }
        for furniture in DiaryCatalog.furniture {
            XCTAssertNotNil(GameStrings.chinese["furn.\(furniture.id.rawValue)"], furniture.id.rawValue)
        }
        for skin in DiaryCatalog.roomSkins {
            XCTAssertNotNil(GameStrings.chinese["skin.\(skin.id.rawValue)"], skin.id.rawValue)
        }
        for treasure in DiaryCatalog.allTreasures {
            XCTAssertNotNil(GameStrings.chinese["treasure.\(treasure.id.rawValue).name"], treasure.id.rawValue)
            XCTAssertNotNil(GameStrings.chinese["treasure.\(treasure.id.rawValue).first"], treasure.id.rawValue)
            XCTAssertNotNil(GameStrings.chinese["treasure.\(treasure.id.rawValue).repeat"], treasure.id.rawValue)
        }
        for spot in OutingSpot.allCases {
            XCTAssertNotNil(GameStrings.chinese["outing.spot.\(spot.rawValue)"], spot.rawValue)
        }
        for customer in CustomerID.allCases {
            XCTAssertNotNil(GameStrings.chinese["weekend.line.\(customer.rawValue)"], customer.rawValue)
            for idx in 1...4 {
                let storyKey = String(format: "story.%@.%02d", customer.rawValue, idx)
                XCTAssertNotNil(GameStrings.chinese[storyKey], storyKey)
            }
            for idx in 1...3 {
                let noteKey = String(format: "neighborNote.%@.%02d", customer.rawValue, idx)
                XCTAssertNotNil(GameStrings.chinese[noteKey], noteKey)
            }
        }
        for milestone in MilestoneID.allCases {
            XCTAssertNotNil(GameStrings.chinese["milestone.\(milestone.rawValue).title"], milestone.rawValue)
            XCTAssertNotNil(GameStrings.chinese["milestone.\(milestone.rawValue).body"], milestone.rawValue)
        }
    }

    func testAppReleaseIncludesBuild76AndPreservesHistoricalBuilds() {
        XCTAssertEqual(AppVersion.current.version, "1.2.0")
        XCTAssertEqual(AppVersion.current.buildNumber, 76)
        XCTAssertEqual(AppRelease.recent.map(\.build), [76, 75, 73])
        XCTAssertEqual(AppRelease.recent.first?.version, "1.2.0")
        let allBuilds = Set(AppRelease.history.map(\.build))
        XCTAssertTrue(allBuilds.isSuperset(of: [76, 75, 74, 73, 72, 71, 70, 69]))
    }

    func testRelaunchAtTutorialFinishRequeuesTutorialPhotoModal() async throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: dir) }
        let repo = DiarySaveRepository(directory: dir)
        let now = Date(timeIntervalSince1970: 1_760_000_000)

        var saved = DiaryGameState.fresh(now: DayClock.epochMs(now))
        saved.addPhoto(DiaryCatalog.tutorialPhotoID, now: DayClock.epochMs(now))
        XCTAssertEqual(saved.tutorialStep, .finish)
        try await repo.save(saved, now: now)

        let store = DiaryAppStore(repository: repo, adService: MockRewardedAdService(), clock: { now })
        await store.bootstrap()

        XCTAssertEqual(store.state.tutorialStep, .finish)
        XCTAssertEqual(store.currentPhotoModalID, DiaryCatalog.tutorialPhotoID)

        store.dismissCurrentPhotoModal()
        XCTAssertEqual(store.state.tutorialStep, .done)
        XCTAssertFalse(store.state.tutorialActive)
        XCTAssertNotNil(store.state.home.wish)
    }

    func testSaveFailureSurfacesErrorAndAutomaticRetryPersistsLatestState() async throws {
        let now = Date(timeIntervalSince1970: 1_760_000_000)
        var initial = DiaryGameState.fresh(now: DayClock.epochMs(now))
        initial.tutorialActive = false
        initial.board.cells[0] = MergeItem(chain: .cloth, level: 3)
        initial.board.cells[1] = MergeItem(chain: .cloth, level: 3)

        let repo = FlakySaveRepository(initialState: initial)
        let store = DiaryAppStore(
            repository: repo,
            adService: MockRewardedAdService(),
            clock: { now },
            saveRetryDelays: [.milliseconds(25), .milliseconds(40), .milliseconds(60)]
        )
        await store.bootstrap()
        try await waitUntil { !store.isSaving }

        // Fail the next write; sell item 0 -> saveError must become visible.
        await repo.setFailuresRemaining(1)
        store.sellItem(at: 0)
        let coinsAfterFirstSale = store.state.coins
        try await waitUntil { store.saveError != nil && !store.isSaving }
        XCTAssertNotNil(store.saveError)

        // Mutate again before automatic retry fires -> retry must write the LATEST coins!
        store.sellItem(at: 1)
        let expectedLatestCoins = store.state.coins
        XCTAssertGreaterThan(expectedLatestCoins, coinsAfterFirstSale)

        try await waitUntil { store.saveError == nil && !store.isSaving }
        let lastSaved = await repo.lastSavedState
        XCTAssertEqual(lastSaved?.coins, expectedLatestCoins)

        // Exhaust all automatic retries -> manual retrySaveNow() recovers and clears saveError.
        await repo.setFailuresRemaining(10)
        store.toggleWishlist(.windowCushion)
        try await waitUntil(timeoutMs: 1200) {
            let attempts = await repo.failedAttemptsSinceReset
            return attempts >= SaveRetryState.maximumAutomaticAttempts + 1 && !store.isSaving
        }
        XCTAssertNotNil(store.saveError)

        await repo.setFailuresRemaining(0)
        store.retrySaveNow()
        try await waitUntil { store.saveError == nil && !store.isSaving }
        let manualSaved = await repo.lastSavedState
        XCTAssertEqual(manualSaved?.home.wishlist, .windowCushion)
    }

    func testMidnightRolloverOnHomeRefreshesWishWithoutConsumingToy() async throws {
        var utcCal = Calendar(identifier: .gregorian)
        utcCal.timeZone = try XCTUnwrap(TimeZone(secondsFromGMT: 0))

        var comps = DateComponents()
        comps.calendar = utcCal
        comps.timeZone = utcCal.timeZone
        comps.year = 2026
        comps.month = 11
        comps.day = 26
        comps.hour = 23
        comps.minute = 59
        comps.second = 50
        let beforeMidnight = try XCTUnwrap(comps.date)
        let afterMidnight = beforeMidnight.addingTimeInterval(20) // 2026-11-27 00:00:10 UTC

        let clock = MutableTestClock(beforeMidnight)
        let ball = MergeItem(chain: .cloth, level: 3)
        var initial = DiaryGameState.fresh(now: DayClock.epochMs(beforeMidnight), calendar: utcCal)
        initial.tutorialActive = false
        initial.primaryCat.satiety = 80
        initial.home.toys = [OwnedToy(item: ball, usesLeft: 3)]
        initial.home.wish = DailyWish(dayKey: 20261126, goal: .play(ball), completed: false)

        let repo = FlakySaveRepository(initialState: initial)
        let store = DiaryAppStore(
            repository: repo,
            adService: MockRewardedAdService(),
            clock: { clock.now },
            calendar: utcCal
        )
        await store.bootstrap()
        XCTAssertEqual(store.state.dayKey, 20261126)
        XCTAssertEqual(store.state.home.wish?.goal, .play(ball))

        // Stay on Home past midnight; tap toy targeting yesterday's wish before periodic poll.
        clock.now = afterMidnight
        store.playWithToy(at: 0)

        XCTAssertEqual(store.state.dayKey, 20261127)
        XCTAssertEqual(store.state.home.wish?.dayKey, 20261127)
        XCTAssertNotEqual(store.state.home.wish?.goal, .play(ball))
        XCTAssertEqual(store.state.home.toys.first?.usesLeft, 3, "Toy durability must not be consumed on midnight wish rollover")
        XCTAssertEqual(store.notices.toast, GameStrings.text("wish.refreshedAtMidnight"))

        // Tapping again after seeing the refreshed wish plays normally.
        store.playWithToy(at: 0)
        XCTAssertEqual(store.state.home.toys.first?.usesLeft, 2)
    }

    func testMidnightPetOnCooldownSyncsDayAndGuardsYesterdayWishToy() async throws {
        var utcCal = Calendar(identifier: .gregorian)
        utcCal.timeZone = try XCTUnwrap(TimeZone(secondsFromGMT: 0))

        var comps = DateComponents()
        comps.calendar = utcCal
        comps.timeZone = utcCal.timeZone
        comps.year = 2026
        comps.month = 11
        comps.day = 26
        comps.hour = 23
        comps.minute = 59
        comps.second = 10
        let beforeMidnight = try XCTUnwrap(comps.date)
        let afterMidnight = beforeMidnight.addingTimeInterval(60) // 2026-11-27 00:00:10 UTC (within 5m pet cooldown)

        let clock = MutableTestClock(beforeMidnight)
        let ball = MergeItem(chain: .cloth, level: 3)
        var initial = DiaryGameState.fresh(now: DayClock.epochMs(beforeMidnight), calendar: utcCal)
        initial.tutorialActive = false
        initial.primaryCat.satiety = 80
        initial.home.toys = [OwnedToy(item: ball, usesLeft: 3)]
        initial.home.wish = DailyWish(dayKey: 20261126, goal: .play(ball), completed: false)

        let repo = FlakySaveRepository(initialState: initial)
        let store = DiaryAppStore(
            repository: repo,
            adService: MockRewardedAdService(),
            clock: { clock.now },
            calendar: utcCal
        )
        await store.bootstrap()

        // 23:59:10 -> pet cat (starts 5-minute cooldown)
        store.petCat()
        XCTAssertNotNil(store.state.primaryCat.lastPetAt)

        // 00:00:10 -> pet cat again while still on cooldown: day rollover MUST sync to Home immediately!
        clock.now = afterMidnight
        store.petCat()
        XCTAssertEqual(store.state.dayKey, 20261127)
        XCTAssertEqual(store.state.home.wish?.dayKey, 20261127)
        XCTAssertNotEqual(store.state.home.wish?.goal, .play(ball))

        // Tapping yesterday's wish toy right after must still protect durability instead of wasting a charge.
        store.playWithToy(at: 0)
        XCTAssertEqual(store.state.home.toys.first?.usesLeft, 3)
        XCTAssertEqual(store.notices.toast, GameStrings.text("wish.refreshedAtMidnight"))

        // Second tap plays normally.
        store.playWithToy(at: 0)
        XCTAssertEqual(store.state.home.toys.first?.usesLeft, 2)
        try await waitUntil { !store.isSaving }
    }

    func testOrderDeliveryWaitsForSuccessfulSaveBeforeCreditingCoinsOrShowingBonus() async throws {
        let now = Date(timeIntervalSince1970: 1_760_000_000)
        let wand = MergeItem(chain: .cloth, level: 4)
        let order = CustomerOrder(id: "o1", customer: .ajian, items: [wand], wage: 20)

        var initial = DiaryGameState.fresh(now: DayClock.epochMs(now))
        initial.tutorialActive = false
        initial.coins = 110 // 10 short of window_cushion (120)
        initial.orders.completedTotal = 2 // eligible for wage ad bonus
        initial.orders.active = [order]
        initial.orders.nextID = 2
        initial.board.cells[0] = wand

        let repo = FlakySaveRepository(initialState: initial)
        let store = DiaryAppStore(
            repository: repo,
            adService: MockRewardedAdService(),
            clock: { now },
            saveRetryDelays: [.milliseconds(250), .milliseconds(300), .milliseconds(400)]
        )
        try await bootstrapReady(store)
        store.notices.dismiss()

        // Force disk save failures when delivering order "o1".
        await repo.setFailuresRemaining(10)
        store.deliverOrder("o1")
        try await waitUntil { store.saveError != nil && !store.isSaving }

        // While write has failed: coins, toast, and double-wage ad MUST NOT be credited/shown,
        // and the player must NOT be able to spend the unpersisted 20 coins in the shop!
        XCTAssertEqual(store.state.coins, 110)
        XCTAssertNil(store.notices.toast)
        XCTAssertNil(store.activeAdOffer)
        XCTAssertEqual(store.state.orders.active.first?.id, "o1")
        XCTAssertEqual(store.state.board.cells[0], wand)

        store.buyFurniture(.windowCushion)
        XCTAssertFalse(store.state.home.furnitureOwned.contains(.windowCushion))
        XCTAssertEqual(store.state.coins, 110)
        store.notices.dismiss()

        // Once disk recovers and retry runs, order commits, coins credit, toast & double-wage ad appear!
        await repo.setFailuresRemaining(0)
        store.retrySaveNow()
        try await waitUntil { store.saveError == nil && !store.isSaving && store.state.coins == 130 }

        XCTAssertEqual(store.state.coins, 130)
        XCTAssertEqual(store.notices.toast, GameStrings.format("order.deliveredCoins", 20))
        if case .wage(let bonus) = store.activeAdOffer {
            XCTAssertEqual(bonus.amount, 20)
            XCTAssertEqual(bonus.orderID, "o1")
        } else {
            XCTFail("Expected double-wage ad offer after order delivery is persisted")
        }
        let persisted = await repo.lastSavedState
        XCTAssertEqual(persisted?.coins, 130)
        XCTAssertNil(persisted?.board.cells[0])

        // Now the persisted coins can be spent cleanly (waiting for transactional save to commit).
        store.buyFurniture(.windowCushion)
        try await waitUntil { !store.isSaving && store.pendingFurniturePurchases.isEmpty }
        XCTAssertTrue(store.state.home.furnitureOwned.contains(.windowCushion))
        XCTAssertEqual(store.state.coins, 10)
    }

    func testReservedOrderItemCannotBeBroughtHomeSoldOrMergedDuringSave() async throws {
        let now = Date(timeIntervalSince1970: 1_760_000_000)
        let ball = MergeItem(chain: .cloth, level: 3)
        let order = CustomerOrder(id: "o1", customer: .ajian, items: [ball], wage: 10)

        var initial = DiaryGameState.fresh(now: DayClock.epochMs(now))
        initial.tutorialActive = false
        initial.orders.active = [order]
        initial.orders.nextID = 2
        initial.board.cells[0] = ball

        let repo = FlakySaveRepository(initialState: initial)
        let store = DiaryAppStore(
            repository: repo,
            adService: MockRewardedAdService(),
            clock: { now }
        )
        await store.bootstrap()
        try await waitUntil { !store.isSaving }
        store.notices.dismiss()

        // Pause disk writes mid-flight so we can tap Bring Home / Sell / Merge during order delivery.
        await repo.setSavePaused(true)
        store.deliverOrder("o1")
        try await waitUntil { await repo.inFlightSaves == 1 }

        XCTAssertTrue(store.isOrderDeliveryPending("o1"))
        XCTAssertTrue(store.isCellReserved(0))

        // Attempting to bring home, sell, or move cell 0 while reserved must be rejected cleanly.
        store.bringHome(cellIndex: 0)
        store.sellItem(at: 0)
        XCTAssertEqual(store.moveItem(from: 0, to: 1), .invalid)
        XCTAssertTrue(store.state.home.toys.isEmpty)
        XCTAssertNil(store.notices.toast)

        // Release disk write -> order settles once with +10 coins and cell 0 consumed cleanly.
        await repo.setSavePaused(false)
        try await waitUntil { !store.isSaving && store.pendingOrderDeliveries.isEmpty }

        XCTAssertEqual(store.state.coins, 10)
        XCTAssertNil(store.state.board.cells[0])
        XCTAssertTrue(store.state.home.toys.isEmpty)
        let persisted = await repo.lastSavedState
        XCTAssertEqual(persisted?.coins, 10)
        XCTAssertNil(persisted?.board.cells[0])
        XCTAssertEqual(persisted?.home.toys.isEmpty, true)
    }

    func testBackToBackOrderDeliveriesQueueWithoutDroppingSecondClick() async throws {
        let now = Date(timeIntervalSince1970: 1_760_000_000)
        let ball = MergeItem(chain: .cloth, level: 3)
        let wand = MergeItem(chain: .cloth, level: 4)
        let order1 = CustomerOrder(id: "o1", customer: .ajian, items: [ball], wage: 10)
        let order2 = CustomerOrder(id: "o2", customer: .grandma, items: [wand], wage: 20)
        // Order 3 competes for the same single `ball` on cell 0 -> must not steal order 1's item!
        let order3 = CustomerOrder(id: "o3", customer: .petshop, items: [ball], wage: 10)

        var initial = DiaryGameState.fresh(now: DayClock.epochMs(now))
        initial.tutorialActive = false
        initial.orders.active = [order1, order2, order3]
        initial.orders.nextID = 4
        initial.board.cells[0] = ball
        initial.board.cells[1] = wand

        let repo = FlakySaveRepository(initialState: initial)
        let store = DiaryAppStore(
            repository: repo,
            adService: MockRewardedAdService(),
            clock: { now }
        )
        await store.bootstrap()
        try await waitUntil { !store.isSaving }

        await repo.setSavePaused(true)
        store.deliverOrder("o1")
        try await waitUntil { await repo.inFlightSaves == 1 }

        // Click second non-overlapping order while first order is saving -> must queue!
        store.deliverOrder("o2")
        // Click third order that requires the same single `ball` -> must be rejected!
        store.deliverOrder("o3")

        XCTAssertTrue(store.isOrderDeliveryPending("o1"))
        XCTAssertTrue(store.isOrderDeliveryPending("o2"))
        XCTAssertFalse(store.isOrderDeliveryPending("o3"))

        await repo.setSavePaused(false)
        try await waitUntil { !store.isSaving && store.pendingOrderDeliveries.isEmpty }

        XCTAssertEqual(store.state.coins, 30)
        XCTAssertNil(store.state.board.cells[0])
        XCTAssertNil(store.state.board.cells[1])
        XCTAssertTrue(store.state.orders.active.contains(where: { $0.id == "o3" }))
        let persisted = await repo.lastSavedState
        XCTAssertEqual(persisted?.coins, 30)
    }

    func testDoubleWageBonusWaitsForSuccessfulSaveBeforeUpdatingBalanceOrToast() async throws {
        let now = Date(timeIntervalSince1970: 1_760_000_000)
        let wand = MergeItem(chain: .cloth, level: 4)
        let order = CustomerOrder(id: "o1", customer: .ajian, items: [wand], wage: 20)

        var initial = DiaryGameState.fresh(now: DayClock.epochMs(now))
        initial.tutorialActive = false
        initial.coins = 110
        initial.orders.completedTotal = 2
        initial.orders.active = [order]
        initial.orders.nextID = 2
        initial.board.cells[0] = wand

        let repo = FlakySaveRepository(initialState: initial)
        let adService = MockRewardedAdService()
        let store = DiaryAppStore(
            repository: repo,
            adService: adService,
            clock: { now },
            saveRetryDelays: [.milliseconds(250), .milliseconds(300), .milliseconds(400)]
        )
        try await bootstrapReady(store)

        // Deliver base order -> balance becomes 130 and double-wage ad offer appears.
        store.deliverOrder("o1")
        try await waitUntil { !store.isSaving && store.state.coins == 130 }
        XCTAssertNotNil(store.activeAdOffer)

        // Start watching the ad and wait for pending ledger entry to save cleanly.
        store.watchActiveAd()
        try await waitUntil { store.playingMockAdSlot == .wage && !store.isSaving }
        store.notices.dismiss()

        // Fail disk writes when the ad finishes -> bonus coins & toast MUST NOT appear prematurely!
        await repo.setFailuresRemaining(10)
        store.finishMockAdPlayback(with: .ended)
        try await waitUntil { store.saveError != nil && !store.isSaving }

        XCTAssertEqual(store.state.coins, 130)
        XCTAssertNil(store.notices.toast)
        XCTAssertEqual(store.state.ads.ledger.last?.status, .pending)

        // Restore disk and retry -> coins + granted ledger record persist together, then balance & toast update!
        await repo.setFailuresRemaining(0)
        store.retrySaveNow()
        try await waitUntil { store.saveError == nil && !store.isSaving && store.state.coins == 150 }

        XCTAssertEqual(store.state.coins, 150)
        XCTAssertEqual(store.notices.toast, GameStrings.format("ad.rewardCoins", 20))
        XCTAssertEqual(store.state.ads.ledger.last?.status, .granted)
        let persisted = await repo.lastSavedState
        XCTAssertEqual(persisted?.coins, 150)
        XCTAssertEqual(persisted?.ads.ledger.last?.status, .granted)
    }

    func testMaterialAdExcludesBoardCellsReservedByPendingOrderDelivery() async throws {
        let now = Date(timeIntervalSince1970: 1_760_000_000)
        let ball = MergeItem(chain: .cloth, level: 3) // 4 units
        let wand = MergeItem(chain: .cloth, level: 4) // 8 units
        let order1 = CustomerOrder(id: "o1", customer: .ajian, items: [ball], wage: 10)
        let order2 = CustomerOrder(id: "o2", customer: .grandma, items: [wand], wage: 20)
        // Populate all 3 active order slots so `bootstrap()` never rolls a random order with smaller gap.
        let order3 = CustomerOrder(id: "o3", customer: .ajian, items: [wand, wand], wage: 40)

        var initial = DiaryGameState.fresh(now: DayClock.epochMs(now))
        initial.tutorialActive = false
        initial.orders.completedTotal = 2
        initial.energy.current = 0
        initial.energy.updatedAt = DayClock.epochMs(now)
        initial.orders.active = [order1, order2, order3]
        initial.orders.nextID = 4
        initial.board.cells[0] = ball

        let repo = FlakySaveRepository(initialState: initial)
        let store = DiaryAppStore(
            repository: repo,
            adService: MockRewardedAdService(),
            clock: { now }
        )
        try await bootstrapReady(store)

        // Reserve cell 0 (`ball`) for o1 while o1's save is in flight.
        await repo.setSavePaused(true)
        store.deliverOrder("o1")
        try await waitUntil { await repo.inFlightSaves == 1 }
        XCTAssertTrue(store.isCellReserved(0))

        // Tapping cloth generator with 0 energy must offer all 8 cloth_1 units for o2 (`wand`),
        // NOT 4 units by mistakenly counting o1's reserved `ball`!
        store.tapGenerator(.cloth)
        if case .material(let offer) = store.activeAdOffer {
            XCTAssertEqual(offer.orderID, "o2")
            XCTAssertEqual(offer.target, wand)
            XCTAssertEqual(offer.count, 8)
        } else {
            XCTFail("Expected material ad offer for o2 with full 8-unit gap")
        }

        await repo.setSavePaused(false)
        try await waitUntil { !store.isSaving && store.pendingOrderDeliveries.isEmpty }
    }

    func testOrderDeliveryWithConcurrentMutationKeepsIdenticalReplacementOrder() async throws {
        let now = Date(timeIntervalSince1970: 1_760_000_000)
        let ball = MergeItem(chain: .cloth, level: 3)

        for iteration in 0..<5 {
            let order = CustomerOrder(id: "o1", customer: .ajian, items: [ball], wage: 10)
            var initial = DiaryGameState.fresh(now: DayClock.epochMs(now))
            initial.tutorialActive = false
            initial.primaryCat.level = 4 // unlock all chains & customers for wide RNG space
            initial.orders.active = [order]
            initial.orders.nextID = 2
            initial.board.cells[0] = ball

            let repo = FlakySaveRepository(initialState: initial)
            let store = DiaryAppStore(
                repository: repo,
                adService: MockRewardedAdService(),
                clock: { now }
            )
            await store.bootstrap()
            try await waitUntil { !store.isSaving }
            await repo.clearSavedHistory()

            // Start delivering o1 and mutate unrelated state (`wishlist`) while o1's write is in flight.
            await repo.setSavePaused(true)
            store.deliverOrder("o1")
            try await waitUntil { await repo.inFlightSaves == 1 }

            store.toggleWishlist(.windowCushion)
            await repo.setSavePaused(false)
            try await waitUntil { !store.isSaving && store.pendingOrderDeliveries.isEmpty }

            let history = await repo.savedHistory
            XCTAssertGreaterThanOrEqual(history.count, 2, "Iteration \(iteration) expected initial delivery save + follow-up state save")
            let firstSavedOrders = history[0].orders.active
            let finalSavedOrders = history[history.count - 1].orders.active
            XCTAssertEqual(
                firstSavedOrders,
                finalSavedOrders,
                "Single order delivery must not generate two different replacement orders across concurrent saves"
            )
            XCTAssertEqual(store.state.orders.active, finalSavedOrders)
            XCTAssertEqual(store.state.home.wishlist, .windowCushion)
        }
    }

    func testDisablingMockAdsDuringPendingSaveIsNotOverwrittenOnCommit() async throws {
        let now = Date(timeIntervalSince1970: 1_760_000_000)
        let wand = MergeItem(chain: .cloth, level: 4)
        let order = CustomerOrder(id: "o1", customer: .ajian, items: [wand], wage: 20)
        let order2 = CustomerOrder(id: "o2", customer: .grandma, items: [wand], wage: 20)

        var initial = DiaryGameState.fresh(now: DayClock.epochMs(now))
        initial.tutorialActive = false
        initial.orders.completedTotal = 2
        initial.energy.current = 0
        initial.energy.updatedAt = DayClock.epochMs(now)
        initial.orders.active = [order, order2]
        initial.orders.nextID = 3
        initial.board.cells[0] = wand

        let repo = FlakySaveRepository(initialState: initial)
        let store = DiaryAppStore(
            repository: repo,
            adService: MockRewardedAdService(),
            clock: { now }
        )
        try await bootstrapReady(store)

        await repo.setSavePaused(true)
        store.deliverOrder("o1")
        try await waitUntil { await repo.inFlightSaves == 1 }

        // User turns off ads in Settings while o1's save is in flight.
        store.adsEnabled = false

        await repo.setSavePaused(false)
        try await waitUntil { !store.isSaving && store.pendingOrderDeliveries.isEmpty }

        XCTAssertFalse(store.adsEnabled)
        XCTAssertNil(store.activeAdOffer, "Wage ad offer must not appear after user disabled ads")

        // Subsequent zero-energy generator tap must ALSO respect adsEnabled == false!
        store.tapGenerator(.cloth)
        XCTAssertNil(store.activeAdOffer, "Engine adConfig.adEnabled must remain false after commit")
    }

    func testOrderCardStatusShowsRetryInsteadOfSavingAfterRetriesExhaust() async throws {
        let now = Date(timeIntervalSince1970: 1_760_000_000)
        let ball = MergeItem(chain: .cloth, level: 3)
        let order = CustomerOrder(id: "o1", customer: .ajian, items: [ball], wage: 10)

        var initial = DiaryGameState.fresh(now: DayClock.epochMs(now))
        initial.tutorialActive = false
        initial.orders.active = [order]
        initial.orders.nextID = 2
        initial.board.cells[0] = ball

        let repo = FlakySaveRepository(initialState: initial)
        let store = DiaryAppStore(
            repository: repo,
            adService: MockRewardedAdService(),
            clock: { now },
            saveRetryDelays: [.milliseconds(20), .milliseconds(30), .milliseconds(40)]
        )
        await store.bootstrap()
        try await waitUntil { !store.isSaving }

        await repo.setFailuresRemaining(10)
        await repo.setSavePaused(true)
        store.deliverOrder("o1")
        try await waitUntil { await repo.inFlightSaves == 1 }

        // While actively writing, status is `.saving`.
        XCTAssertEqual(store.orderCardStatus(for: order), .saving)

        // Unpause and let all automatic retries exhaust -> status must switch to `.retrySave`
        // and banner copy must prompt manual retry instead of promising further automatic retries!
        await repo.setSavePaused(false)
        try await waitUntil(timeoutMs: 1200) {
            let attempts = await repo.failedAttemptsSinceReset
            return attempts >= SaveRetryState.maximumAutomaticAttempts + 1 && !store.isSaving
        }
        XCTAssertEqual(store.orderCardStatus(for: order), .retrySave)
        XCTAssertEqual(store.saveError, GameStrings.text("save.writeFailedManual"))

        // Manual retry succeeds and completes delivery.
        await repo.setFailuresRemaining(0)
        store.retrySaveNow()
        try await waitUntil { store.saveError == nil && !store.isSaving && store.pendingOrderDeliveries.isEmpty }
        XCTAssertEqual(store.state.coins, 10)
    }

    func testConcurrentActionDuringOrderDeliveryDoesNotRollBackSettlementTimestamps() async throws {
        let t0 = Date(timeIntervalSince1970: 1_760_000_000)
        let t1 = t0.addingTimeInterval(60) // +60s when player taps generator mid-save
        let t2 = t0.addingTimeInterval(90) // +90s when order save finishes
        let clock = MutableTestClock(t0)

        let wand = MergeItem(chain: .cloth, level: 4)
        let order = CustomerOrder(id: "o1", customer: .ajian, items: [wand], wage: 20)

        var initial = DiaryGameState.fresh(now: DayClock.epochMs(t0))
        initial.tutorialActive = false
        initial.orders.completedTotal = 2
        initial.orders.active = [order]
        initial.orders.nextID = 2
        initial.board.cells[0] = wand

        let repo = FlakySaveRepository(initialState: initial)
        let store = DiaryAppStore(
            repository: repo,
            adService: MockRewardedAdService(),
            clock: { clock.now }
        )
        try await bootstrapReady(store)

        // Start delivering o1 at t0 (`saveNowMs == t0`).
        await repo.setSavePaused(true)
        store.deliverOrder("o1")
        try await waitUntil { await repo.inFlightSaves == 1 }

        // At t1 (+60s), player taps generator while o1's save is still in flight:
        // energy spends 30 -> 29 and `energy.updatedAt` advances to `t1`.
        clock.now = t1
        store.tapGenerator(.cloth)
        XCTAssertEqual(store.state.energy.current, 29)
        XCTAssertEqual(store.state.energy.updatedAt, DayClock.epochMs(t1))

        // At t2 (+90s), o1's save finishes and commits onto the live engine:
        // settlement timestamps MUST NOT roll backward to `t0`!
        clock.now = t2
        await repo.setSavePaused(false)
        try await waitUntil { !store.isSaving && store.pendingOrderDeliveries.isEmpty }

        XCTAssertEqual(store.state.energy.current, 29)
        XCTAssertEqual(store.state.energy.updatedAt, DayClock.epochMs(t1))
        XCTAssertEqual(store.state.updatedAt, DayClock.epochMs(t2))
        XCTAssertEqual(store.state.primaryCat.updatedAt, DayClock.epochMs(t2))
        XCTAssertEqual(store.state.ads.lastOfferAt, DayClock.epochMs(t2))
    }

    func testWageAdCooldownIsMeasuredFromActualDisplayAndDismissalTime() async throws {
        let t0 = Date(timeIntervalSince1970: 1_760_000_000)
        let t1 = t0.addingTimeInterval(89) // o1 slow save finishes at +89s -> Wage Ad #1 appears at +89s
        let t2 = t0.addingTimeInterval(90) // o2 delivered 1s later at +90s -> must NOT pop Wage Ad #2!
        let clock = MutableTestClock(t0)

        let wand = MergeItem(chain: .cloth, level: 4)
        let order1 = CustomerOrder(id: "o1", customer: .ajian, items: [wand], wage: 20)
        let order2 = CustomerOrder(id: "o2", customer: .grandma, items: [wand], wage: 20)
        let order3 = CustomerOrder(id: "o3", customer: .ajian, items: [wand, wand], wage: 40)

        var initial = DiaryGameState.fresh(now: DayClock.epochMs(t0))
        initial.tutorialActive = false
        initial.orders.completedTotal = 2
        initial.orders.active = [order1, order2, order3]
        initial.orders.nextID = 4
        initial.board.cells[0] = wand
        initial.board.cells[1] = wand

        let repo = FlakySaveRepository(initialState: initial)
        let store = DiaryAppStore(
            repository: repo,
            adService: MockRewardedAdService(),
            clock: { clock.now }
        )
        try await bootstrapReady(store)

        // Start delivering o1 at t0; save completes 89s later at t1 with NO concurrent board mutation.
        await repo.setSavePaused(true)
        store.deliverOrder("o1")
        try await waitUntil { await repo.inFlightSaves == 1 }

        clock.now = t1
        await repo.setSavePaused(false)
        try await waitUntil { !store.isSaving && store.pendingOrderDeliveries.isEmpty }

        XCTAssertNotNil(store.activeAdOffer, "Wage Ad #1 appears at t1 (+89s)")
        XCTAssertEqual(store.state.ads.lastOfferAt, DayClock.epochMs(t1))

        // Dismiss Wage Ad #1 at t1 and deliver o2 just 1 second later at t2 (+90s):
        // Wage Ad #2 must be suppressed by the 90s cooldown!
        store.refuseActiveAd()
        try await waitUntil { !store.isSaving }

        clock.now = t2
        store.deliverOrder("o2")
        try await waitUntil { !store.isSaving && store.pendingOrderDeliveries.isEmpty }

        XCTAssertEqual(store.state.coins, 40)
        XCTAssertNil(store.activeAdOffer, "Second wage ad must not pop up 1 second after the first")
    }

    func testAdCompletedBeforeMidnightCommittedAfterMidnightKeepsNextDayQuota() async throws {
        var utcCal = Calendar(identifier: .gregorian)
        utcCal.timeZone = try XCTUnwrap(TimeZone(secondsFromGMT: 0))

        var comps = DateComponents()
        comps.calendar = utcCal
        comps.timeZone = utcCal.timeZone
        comps.year = 2026
        comps.month = 11
        comps.day = 26
        comps.hour = 23
        comps.minute = 59
        comps.second = 45
        let tStart = try XCTUnwrap(comps.date)
        let tEndBeforeMidnight = tStart.addingTimeInterval(10) // 23:59:55 UTC (Day 1)
        let tAfterMidnight = tStart.addingTimeInterval(20)     // 00:00:05 UTC (Day 2)
        let clock = MutableTestClock(tStart)

        let wand = MergeItem(chain: .cloth, level: 4)
        let order1 = CustomerOrder(id: "o1", customer: .ajian, items: [wand], wage: 20)
        let order2 = CustomerOrder(id: "o2", customer: .grandma, items: [wand], wage: 20)
        let order3 = CustomerOrder(id: "o3", customer: .ajian, items: [wand, wand], wage: 40)

        var initial = DiaryGameState.fresh(now: DayClock.epochMs(tStart), calendar: utcCal)
        initial.tutorialActive = false
        initial.coins = 110
        initial.orders.completedTotal = 2
        initial.orders.active = [order1, order2, order3]
        initial.orders.nextID = 4
        initial.board.cells[0] = wand

        let repo = FlakySaveRepository(initialState: initial)
        let store = DiaryAppStore(
            repository: repo,
            adService: MockRewardedAdService(),
            clock: { clock.now },
            calendar: utcCal
        )
        try await bootstrapReady(store)

        store.deliverOrder("o1")
        try await waitUntil { !store.isSaving && store.state.coins == 130 }
        store.watchActiveAd()
        try await waitUntil { store.playingMockAdSlot == .wage && !store.isSaving }

        // Finish watching the ad BEFORE midnight (23:59:55), pause its save, then cross midnight
        // with a concurrent action so `commitSavedAdCompletion` commits on Day 2 (00:00:05).
        clock.now = tEndBeforeMidnight
        await repo.setSavePaused(true)
        store.finishMockAdPlayback(with: .ended)
        try await waitUntil { await repo.inFlightSaves == 1 }

        clock.now = tAfterMidnight
        store.toggleWishlist(.windowCushion)
        await repo.setSavePaused(false)
        try await waitUntil { !store.isSaving }

        XCTAssertEqual(store.state.coins, 150)
        XCTAssertEqual(store.state.dayKey, 20_261_127)
        XCTAssertEqual(store.state.ads.used[.wage], 0, "Yesterday's ad must not deduct today's quota")
        XCTAssertEqual(DiaryAds.remainingForSlot(store.state, slot: .wage, config: .default), 2)
    }

    func testRelaunchImmediatelyAfterSeeingWageOfferEnforcesCooldown() async throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: dir) }

        let t0 = Date(timeIntervalSince1970: 1_760_000_000)
        let tReopen = t0.addingTimeInterval(5) // force-quit & reopen 5 seconds later

        let wand = MergeItem(chain: .cloth, level: 4)
        let order1 = CustomerOrder(id: "o1", customer: .ajian, items: [wand], wage: 20)
        let order2 = CustomerOrder(id: "o2", customer: .grandma, items: [wand], wage: 20)
        let order3 = CustomerOrder(id: "o3", customer: .ajian, items: [wand, wand], wage: 40)

        var initial = DiaryGameState.fresh(now: DayClock.epochMs(t0))
        initial.tutorialActive = false
        initial.orders.completedTotal = 2
        initial.orders.active = [order1, order2, order3]
        initial.orders.nextID = 4
        initial.board.cells[0] = wand
        initial.board.cells[1] = wand

        let repo1 = DiarySaveRepository(directory: dir)
        try await repo1.save(initial, now: t0)

        let store1 = DiaryAppStore(
            repository: repo1,
            adService: MockRewardedAdService(),
            clock: { t0 }
        )
        try await bootstrapReady(store1)

        // Deliver o1 and wait ONLY until the wage offer appears (simulate immediate kill before any follow-up save).
        store1.deliverOrder("o1")
        try await waitUntil { store1.activeAdOffer != nil }

        // Relaunch 5 seconds later from disk and deliver o2 -> must NOT pop a second wage offer!
        let repo2 = DiarySaveRepository(directory: dir)
        let store2 = DiaryAppStore(
            repository: repo2,
            adService: MockRewardedAdService(),
            clock: { tReopen }
        )
        try await bootstrapReady(store2)

        XCTAssertEqual(store2.state.ads.lastOfferAt, DayClock.epochMs(t0))

        store2.deliverOrder("o2")
        try await waitUntil { !store2.isSaving && store2.pendingOrderDeliveries.isEmpty }

        XCTAssertEqual(store2.state.coins, 40)
        XCTAssertNil(store2.activeAdOffer, "Relaunching 5s after seeing wage offer must still honor cooldown")
    }

    func testCrossMidnightOrderWithoutConcurrentActionGetsNextDayWageOffer() async throws {
        var utcCal = Calendar(identifier: .gregorian)
        utcCal.timeZone = try XCTUnwrap(TimeZone(secondsFromGMT: 0))

        var comps = DateComponents()
        comps.calendar = utcCal
        comps.timeZone = utcCal.timeZone
        comps.year = 2026
        comps.month = 11
        comps.day = 26
        comps.hour = 23
        comps.minute = 59
        comps.second = 55
        let beforeMidnight = try XCTUnwrap(comps.date)
        let afterMidnight = beforeMidnight.addingTimeInterval(7) // 2026-11-27 00:00:02 UTC
        let clock = MutableTestClock(beforeMidnight)

        let wand = MergeItem(chain: .cloth, level: 4)
        let order1 = CustomerOrder(id: "o1", customer: .ajian, items: [wand], wage: 20)
        let order2 = CustomerOrder(id: "o2", customer: .grandma, items: [wand], wage: 20)
        let order3 = CustomerOrder(id: "o3", customer: .ajian, items: [wand, wand], wage: 40)

        var initial = DiaryGameState.fresh(now: DayClock.epochMs(beforeMidnight), calendar: utcCal)
        initial.tutorialActive = false
        initial.orders.completedTotal = 2
        // Day 1 wage quota is completely exhausted & disabled by refusals!
        initial.ads.used[.wage] = 2
        initial.ads.disabledToday = [.wage]
        initial.orders.active = [order1, order2, order3]
        initial.orders.nextID = 4
        initial.board.cells[0] = wand

        let repo = FlakySaveRepository(initialState: initial)
        let store = DiaryAppStore(
            repository: repo,
            adService: MockRewardedAdService(),
            clock: { clock.now },
            calendar: utcCal
        )
        try await bootstrapReady(store)

        // Start delivering o1 at 23:59:55 (Day 1), cross midnight to 00:00:02 (Day 2) with NO concurrent action.
        await repo.setSavePaused(true)
        store.deliverOrder("o1")
        try await waitUntil { await repo.inFlightSaves == 1 }

        clock.now = afterMidnight
        await repo.setSavePaused(false)
        try await waitUntil { !store.isSaving && store.pendingOrderDeliveries.isEmpty }

        XCTAssertEqual(store.state.dayKey, 20_261_127)
        XCTAssertEqual(store.state.coins, 20)
        if case .wage(let bonus) = store.activeAdOffer {
            XCTAssertEqual(bonus.orderID, "o1")
            XCTAssertEqual(bonus.amount, 20)
        } else {
            XCTFail("Cross-midnight order must roll to Day 2 quota and present wage bonus offer")
        }
    }

    func testBackgroundOrderSaveDoesNotMarkWageOfferSeenOnDiskOrShowModal() async throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: dir) }

        let t0 = Date(timeIntervalSince1970: 1_760_000_000)
        let wand = MergeItem(chain: .cloth, level: 4)
        let order1 = CustomerOrder(id: "o1", customer: .ajian, items: [wand], wage: 20)
        let order2 = CustomerOrder(id: "o2", customer: .grandma, items: [wand], wage: 20)
        let order3 = CustomerOrder(id: "o3", customer: .ajian, items: [wand, wand], wage: 40)

        var initial = DiaryGameState.fresh(now: DayClock.epochMs(t0))
        initial.tutorialActive = false
        initial.orders.completedTotal = 2
        initial.orders.active = [order1, order2, order3]
        initial.orders.nextID = 4
        initial.board.cells[0] = wand
        initial.board.cells[1] = wand

        let diskRepo = DiarySaveRepository(directory: dir)
        try await diskRepo.save(initial, now: t0)
        let gateRepo = GatedDiskSaveRepository(backing: diskRepo)

        let store = DiaryAppStore(
            repository: gateRepo,
            adService: MockRewardedAdService(),
            clock: { t0 }
        )
        try await bootstrapReady(store)
        store.switchScreen(to: .workshop)
        try await waitUntil { !store.isSaving }

        // Sub-case A: App goes to background BEFORE wage offer save runs.
        await gateRepo.setPaused(true)
        store.deliverOrder("o1")
        try await waitUntil { await gateRepo.inFlightSaves == 1 }
        store.setForeground(false)
        await gateRepo.setPaused(false)
        try await waitUntil { !store.isSaving && store.pendingOrderDeliveries.isEmpty }

        XCTAssertEqual(store.state.coins, 20)
        XCTAssertNil(store.activeAdOffer, "Background order completion must not show wage ad")
        XCTAssertNil(store.state.ads.lastOfferAt)
        let diskAfterA = try await DiarySaveRepository(directory: dir).loadOrCreate(now: t0)
        XCTAssertNil(diskAfterA.ads.lastOfferAt, "Disk must not record lastOfferAt when app was backgrounded")

        // Sub-case B: App goes to background DURING the wage offer save itself -> rollback disk cooldown!
        store.setForeground(true)
        await gateRepo.pauseOnSaveNumber(2) // let o2 delivery (save #1) pass, pause offerShown (save #2)
        store.deliverOrder("o2")
        try await waitUntil { await gateRepo.inFlightSaves == 1 }
        store.setForeground(false)
        await gateRepo.setPaused(false)
        try await waitUntil { !store.isSaving && store.pendingOrderDeliveries.isEmpty }

        XCTAssertEqual(store.state.coins, 40)
        XCTAssertNil(store.activeAdOffer)
        XCTAssertNil(store.state.ads.lastOfferAt)
        let diskAfterB = try await DiarySaveRepository(directory: dir).loadOrCreate(now: t0)
        XCTAssertNil(diskAfterB.ads.lastOfferAt, "Disk must roll back unshown wage offer cooldown when backgrounded mid-save")
    }

    func testRefusingMaterialAdDuringWageOfferSaveBlocksWagePopupAt250ms() async throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: dir) }

        let t0 = Date(timeIntervalSince1970: 1_760_000_000)
        let clock = MutableTestClock(t0)

        let ball = MergeItem(chain: .cloth, level: 3)
        let wand = MergeItem(chain: .cloth, level: 4)
        let order1 = CustomerOrder(id: "o1", customer: .ajian, items: [wand], wage: 20)
        let order2 = CustomerOrder(id: "o2", customer: .grandma, items: [ball], wage: 10)
        let order3 = CustomerOrder(id: "o3", customer: .ajian, items: [wand, wand], wage: 40)

        var initial = DiaryGameState.fresh(now: DayClock.epochMs(t0))
        initial.tutorialActive = false
        initial.orders.completedTotal = 2
        initial.energy.current = 0
        initial.energy.updatedAt = DayClock.epochMs(t0)
        initial.orders.active = [order1, order2, order3]
        initial.orders.nextID = 4
        initial.board.cells[0] = wand

        let diskRepo = DiarySaveRepository(directory: dir)
        try await diskRepo.save(initial, now: t0)
        let gateRepo = GatedDiskSaveRepository(backing: diskRepo)

        let store = DiaryAppStore(
            repository: gateRepo,
            adService: MockRewardedAdService(),
            clock: { clock.now }
        )
        try await bootstrapReady(store)

        // Let o1 delivery save (#1) complete, pause wage offer cooldown save (#2) at t0.
        await gateRepo.pauseOnSaveNumber(2)
        store.deliverOrder("o1")
        try await waitUntil { await gateRepo.inFlightSaves == 1 && store.state.coins == 20 }

        // At +100ms player triggers Material Ad; at +200ms player refuses Material Ad (`activeAdOffer` becomes nil!).
        clock.now = t0.addingTimeInterval(0.10)
        store.tapGenerator(.cloth)
        if case .material = store.activeAdOffer {
            // expected
        } else {
            XCTFail("Expected material ad to appear while wage offer save is in flight")
        }

        clock.now = t0.addingTimeInterval(0.20)
        store.refuseActiveAd()
        XCTAssertNil(store.activeAdOffer)

        // At +250ms wage offer save returns -> MUST re-check live cooldown and NOT pop Wage Ad!
        clock.now = t0.addingTimeInterval(0.25)
        await gateRepo.setPaused(false)
        try await waitUntil { !store.isSaving && store.pendingOrderDeliveries.isEmpty }

        XCTAssertNil(store.activeAdOffer, "Wage ad must not pop 250ms after refusing material ad")
        XCTAssertEqual(store.state.ads.lastOfferAt, DayClock.epochMs(t0.addingTimeInterval(0.20)))
        let disk = try await DiarySaveRepository(directory: dir).loadOrCreate(now: clock.now)
        XCTAssertEqual(disk.ads.refusals[.material], 1)
        XCTAssertEqual(disk.ads.lastOfferAt, DayClock.epochMs(t0.addingTimeInterval(0.20)))
    }

    func testTwoConsecutiveSlowWageOfferSavesDoNotLeaveStaleCooldownOnDisk() async throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: dir) }

        let t0 = Date(timeIntervalSince1970: 1_760_000_000)
        let clock = MutableTestClock(t0)

        let wand = MergeItem(chain: .cloth, level: 4)
        let order1 = CustomerOrder(id: "o1", customer: .ajian, items: [wand], wage: 20)
        let order2 = CustomerOrder(id: "o2", customer: .grandma, items: [wand], wage: 20)
        let order3 = CustomerOrder(id: "o3", customer: .ajian, items: [wand, wand], wage: 40)

        var initial = DiaryGameState.fresh(now: DayClock.epochMs(t0))
        initial.tutorialActive = false
        initial.orders.completedTotal = 2
        initial.orders.active = [order1, order2, order3]
        initial.orders.nextID = 4
        initial.board.cells[0] = wand

        let diskRepo = DiarySaveRepository(directory: dir)
        try await diskRepo.save(initial, now: t0)
        let slowRepo = GatedDiskSaveRepository(backing: diskRepo)

        let store = DiaryAppStore(
            repository: slowRepo,
            adService: MockRewardedAdService(),
            clock: { clock.now }
        )
        try await bootstrapReady(store)

        // Make BOTH wage-offer persistence saves (#2 and #3) advance the clock by 1.5s (>= 1s threshold).
        await slowRepo.setClockAdvanceOnSaves([2: 1.5, 3: 1.5], clock: clock)
        store.deliverOrder("o1")
        try await waitUntil { !store.isSaving && store.pendingOrderDeliveries.isEmpty }

        XCTAssertEqual(store.state.coins, 20)
        XCTAssertNil(store.activeAdOffer, "Two consecutive >=1s slow offer saves should abort showing modal")
        XCTAssertNil(store.state.ads.lastOfferAt)

        // Reloading from disk must NOT contain a phantom cooldown from the aborted offer saves!
        let disk = try await DiarySaveRepository(directory: dir).loadOrCreate(now: clock.now)
        XCTAssertNil(disk.ads.lastOfferAt, "Aborted slow wage offer saves must roll back disk cooldown")
    }

    func testAutoRetryWhileDiarySheetCoversScreenSkipsHiddenWageOffer() async throws {
        // Repro case 1: Order o1 fails initial save, player opens Diary, automatic retry succeeds at +2s.
        // Player quits without closing Diary and relaunches at +10s -> o2 must still get its wage offer.
        // Repro case 2: Player closes Diary at +95s (must NOT reveal a stale +2s offer), relaunches,
        // delivers o2 at +100s (freshly stamped at +100s), relaunches and delivers o3 at +105s -> blocked.
        let t0 = Date(timeIntervalSince1970: 1_760_000_000)
        let wand = MergeItem(chain: .cloth, level: 4)
        let order1 = CustomerOrder(id: "o1", customer: .ajian, items: [wand], wage: 20)
        let order2 = CustomerOrder(id: "o2", customer: .grandma, items: [wand], wage: 20)
        let order3 = CustomerOrder(id: "o3", customer: .ajian, items: [wand], wage: 20)

        func makeInitialState() -> DiaryGameState {
            var initial = DiaryGameState.fresh(now: DayClock.epochMs(t0))
            initial.tutorialActive = false
            initial.orders.completedTotal = 2
            initial.orders.active = [order1, order2, order3]
            initial.orders.nextID = 4
            initial.board.cells[0] = wand
            initial.board.cells[1] = wand
            initial.board.cells[2] = wand
            return initial
        }

        // Case 1: Quit while Diary is still open, relaunch at +10s.
        do {
            let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
            defer { try? FileManager.default.removeItem(at: dir) }

            let clock = MutableTestClock(t0)
            let diskRepo = DiarySaveRepository(directory: dir)
            try await diskRepo.save(makeInitialState(), now: t0)
            let gateRepo = GatedDiskSaveRepository(backing: diskRepo)

            let store1 = DiaryAppStore(
                repository: gateRepo,
                adService: MockRewardedAdService(),
                clock: { clock.now },
                saveRetryDelays: [.milliseconds(20)]
            )
            try await bootstrapReady(store1)

            await gateRepo.setFailuresRemaining(1)
            await gateRepo.pauseOnSaveNumber(2)
            store1.deliverOrder("o1")
            // Save #1 fails immediately; automatic retry (save #2) pauses deterministically until Diary is opened.
            try await waitUntil { await gateRepo.inFlightSaves == 1 }
            XCTAssertNotNil(store1.saveError)
            XCTAssertEqual(store1.state.coins, 0)

            // Player opens Diary before automatic retry succeeds at +2s.
            store1.activeSheet = .diary
            clock.now = t0.addingTimeInterval(2)
            await gateRepo.setPaused(false)
            try await waitUntil { store1.pendingOrderDeliveries.isEmpty && !store1.isSaving }

            XCTAssertEqual(store1.state.coins, 20)
            XCTAssertNil(store1.activeAdOffer, "Auto-retry while Diary sheet covers screen must not queue hidden offer")
            XCTAssertNil(store1.state.ads.lastOfferAt)
            let diskAt2 = try await DiarySaveRepository(directory: dir).loadOrCreate(now: clock.now)
            XCTAssertNil(diskAt2.ads.lastOfferAt, "Disk must not record lastOfferAt for an offer covered by Diary")

            // Quit without closing Diary; relaunch at +10s and deliver o2 -> must receive wage offer!
            clock.now = t0.addingTimeInterval(10)
            let store2 = DiaryAppStore(
                repository: DiarySaveRepository(directory: dir),
                adService: MockRewardedAdService(),
                clock: { clock.now }
            )
            try await bootstrapReady(store2)
            store2.deliverOrder("o2")
            try await waitUntil { !store2.isSaving && store2.pendingOrderDeliveries.isEmpty }

            XCTAssertEqual(store2.state.coins, 40)
            if case .wage(let bonus) = store2.activeAdOffer {
                XCTAssertEqual(bonus.orderID, "o2")
            } else {
                XCTFail("Second order at +10s must receive wage offer because first offer was never shown")
            }
        }

        // Case 2: Close Diary at +95s (no stale offer), relaunch, deliver o2 at +100s, relaunch & deliver o3 at +105s (blocked).
        do {
            let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
            defer { try? FileManager.default.removeItem(at: dir) }

            let clock = MutableTestClock(t0)
            let diskRepo = DiarySaveRepository(directory: dir)
            try await diskRepo.save(makeInitialState(), now: t0)
            let gateRepo = GatedDiskSaveRepository(backing: diskRepo)

            let store1 = DiaryAppStore(
                repository: gateRepo,
                adService: MockRewardedAdService(),
                clock: { clock.now },
                saveRetryDelays: [.milliseconds(20)]
            )
            try await bootstrapReady(store1)

            await gateRepo.setFailuresRemaining(1)
            await gateRepo.pauseOnSaveNumber(2)
            store1.deliverOrder("o1")
            try await waitUntil { await gateRepo.inFlightSaves == 1 }
            XCTAssertNotNil(store1.saveError)

            store1.activeSheet = .diary
            clock.now = t0.addingTimeInterval(2)
            await gateRepo.setPaused(false)
            try await waitUntil { store1.pendingOrderDeliveries.isEmpty && !store1.isSaving }
            XCTAssertEqual(store1.state.coins, 20)
            XCTAssertNil(store1.activeAdOffer)

            // Closing Diary at +95s must NOT uncover a stale +2s invitation.
            clock.now = t0.addingTimeInterval(95)
            store1.activeSheet = nil
            XCTAssertNil(store1.activeAdOffer)

            // Relaunch and deliver o2 at +100s -> first actual display, stamped at +100s.
            clock.now = t0.addingTimeInterval(100)
            let store2 = DiaryAppStore(
                repository: DiarySaveRepository(directory: dir),
                adService: MockRewardedAdService(),
                clock: { clock.now }
            )
            try await bootstrapReady(store2)
            store2.deliverOrder("o2")
            try await waitUntil { !store2.isSaving && store2.pendingOrderDeliveries.isEmpty }
            XCTAssertEqual(store2.state.coins, 40)
            XCTAssertNotNil(store2.activeAdOffer)
            XCTAssertEqual(store2.state.ads.lastOfferAt, DayClock.epochMs(t0.addingTimeInterval(100)))

            // Relaunch immediately and deliver o3 at +105s -> only 5s after real display, must be blocked!
            clock.now = t0.addingTimeInterval(105)
            let store3 = DiaryAppStore(
                repository: DiarySaveRepository(directory: dir),
                adService: MockRewardedAdService(),
                clock: { clock.now }
            )
            try await bootstrapReady(store3)
            store3.deliverOrder("o3")
            try await waitUntil { !store3.isSaving && store3.pendingOrderDeliveries.isEmpty }
            XCTAssertEqual(store3.state.coins, 60)
            XCTAssertNil(store3.activeAdOffer, "o3 at +105s must honor 90s cooldown from o2 displayed at +100s")
        }
    }

    func testOpeningDiaryMidOfferSaveRollsBackDiskCooldownAndPhotoModalBlocksOffer() async throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: dir) }

        let t0 = Date(timeIntervalSince1970: 1_760_000_000)
        let ball = MergeItem(chain: .cloth, level: 3)
        let wand = MergeItem(chain: .cloth, level: 4)
        let order1 = CustomerOrder(id: "o1", customer: .ajian, items: [wand], wage: 20)
        let order2 = CustomerOrder(id: "o2", customer: .grandma, items: [wand], wage: 20)
        let order3 = CustomerOrder(id: "o3", customer: .ajian, items: [wand, wand], wage: 40)

        var initial = DiaryGameState.fresh(now: DayClock.epochMs(t0))
        initial.tutorialActive = false
        initial.primaryCat.satiety = 80
        initial.home.toys = [OwnedToy(item: ball, usesLeft: 3)]
        initial.orders.completedTotal = 2
        initial.orders.active = [order1, order2, order3]
        initial.orders.nextID = 4
        initial.board.cells[0] = wand
        initial.board.cells[1] = wand

        let diskRepo = DiarySaveRepository(directory: dir)
        try await diskRepo.save(initial, now: t0)
        let gateRepo = GatedDiskSaveRepository(backing: diskRepo)

        let store = DiaryAppStore(
            repository: gateRepo,
            adService: MockRewardedAdService(),
            clock: { t0 }
        )
        try await bootstrapReady(store)

        // Sub-case A: Player opens Diary WHILE wage offer cooldown save (#2) is in flight -> rollback disk cooldown!
        await gateRepo.pauseOnSaveNumber(2)
        store.deliverOrder("o1")
        try await waitUntil { await gateRepo.inFlightSaves == 1 && store.state.coins == 20 }

        store.activeSheet = .diary
        await gateRepo.setPaused(false)
        try await waitUntil { !store.isSaving && store.pendingOrderDeliveries.isEmpty }

        XCTAssertNil(store.activeAdOffer)
        XCTAssertNil(store.state.ads.lastOfferAt)
        let diskAfterA = try await DiarySaveRepository(directory: dir).loadOrCreate(now: t0)
        XCTAssertNil(diskAfterA.ads.lastOfferAt, "Disk must roll back wage cooldown when Diary opens mid-save")

        // Sub-case B: Closing Diary and delivering o2 while a photo reveal modal is on screen skips wage offer too.
        store.activeSheet = nil
        store.playWithToy(at: 0) // first cloth_3 toy play deterministically enqueues photo_toy_01
        try await waitUntil { !store.isSaving }
        XCTAssertEqual(store.currentPhotoModalID, DiaryCatalog.tutorialPhotoID, "Expected photo modal to obstruct ad overlay")

        store.deliverOrder("o2")
        try await waitUntil { !store.isSaving && store.pendingOrderDeliveries.isEmpty }

        XCTAssertEqual(store.state.coins, 40)
        XCTAssertNil(store.activeAdOffer, "Photo modal preempts AdOfferOverlayView so wage offer must be skipped")
        XCTAssertNil(store.state.ads.lastOfferAt)
        let diskAfterB = try await DiarySaveRepository(directory: dir).loadOrCreate(now: t0)
        XCTAssertNil(diskAfterB.ads.lastOfferAt)
    }

    // MARK: - M2 Regression Tests

    func testDeliverWeekendOrderTransactionalAndSurvivesMondayRolloverDuringConcurrentMutation() async throws {
        var utcCal = Calendar(identifier: .gregorian)
        utcCal.timeZone = try XCTUnwrap(TimeZone(secondsFromGMT: 0))

        // 2026-11-29 is Sunday; 23:59:59 UTC -> +2s crosses into Monday 2026-11-30 00:00:01 UTC.
        var sundayComps = DateComponents()
        sundayComps.calendar = utcCal
        sundayComps.timeZone = utcCal.timeZone
        sundayComps.year = 2026
        sundayComps.month = 11
        sundayComps.day = 29
        sundayComps.hour = 23
        sundayComps.minute = 59
        sundayComps.second = 59
        let sundayNight = try XCTUnwrap(sundayComps.date)
        let mondayMorning = sundayNight.addingTimeInterval(2)
        let clock = MutableTestClock(sundayNight)

        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: dir) }
        let diskRepo = DiarySaveRepository(directory: dir)

        var initial = DiaryGameState.fresh(now: DayClock.epochMs(sundayNight), calendar: utcCal)
        initial.tutorialActive = false
        initial.primaryCat.level = 7
        initial.coins = 50
        DiaryOrders.syncWeekendOrder(&initial)
        let weekend = try XCTUnwrap(initial.orders.weekendOrder)
        for (idx, item) in weekend.items.enumerated() {
            initial.board.cells[idx] = item
        }
        try await diskRepo.save(initial, now: sundayNight)

        let gateRepo = GatedDiskSaveRepository(backing: diskRepo)
        let store = DiaryAppStore(
            repository: gateRepo,
            adService: MockRewardedAdService(),
            clock: { clock.now },
            calendar: utcCal
        )
        try await bootstrapReady(store)
        XCTAssertEqual(store.state.orders.weekendOrder?.id, weekend.id)

        // Pause disk save #1 (the weekend order delivery write).
        await gateRepo.pauseOnSaveNumber(1)
        store.deliverOrder(weekend.id)
        try await waitUntil { await gateRepo.inFlightSaves == 1 }

        // While save is in flight: coins must NOT be credited yet, and all items' cells are reserved.
        XCTAssertEqual(store.state.coins, 50)
        XCTAssertEqual(store.orderCardStatus(for: weekend), .saving)
        for idx in weekend.items.indices {
            XCTAssertTrue(store.isCellReserved(idx))
        }

        // Cross into Monday and trigger an unrelated mutation so `self.state != baseState` AND `weekendOrder` clears in-memory!
        clock.now = mondayMorning
        store.toggleWishlist(.windowCushion)
        XCTAssertNil(store.state.orders.weekendOrder, "Monday rollover clears live weekendOrder")

        // Unpause disk save -> reconciled commit must preserve the Sunday delivery, wage, and Monday timestamp!
        await gateRepo.setPaused(false)
        try await waitUntil { !store.isSaving && store.pendingOrderDeliveries.isEmpty }

        XCTAssertEqual(store.state.coins, 50 + weekend.wage)
        XCTAssertEqual(store.state.orders.weekendDoneWeek, DayClock.weekKey(for: 20261129))
        XCTAssertNil(store.activeAdOffer, "Weekend orders must not spawn double-wage ad offers")
        for idx in weekend.items.indices {
            XCTAssertNil(store.state.board.cells[idx])
        }
        XCTAssertGreaterThanOrEqual(store.state.updatedAt, DayClock.epochMs(mondayMorning))

        let reloaded = try await diskRepo.loadOrCreate(now: mondayMorning)
        XCTAssertEqual(reloaded.coins, 50 + weekend.wage)
        XCTAssertEqual(reloaded.home.wishlist, .windowCushion)
        XCTAssertEqual(reloaded.orders.weekendDoneWeek, DayClock.weekKey(for: 20261129))
    }

    func testRegularOrderStoryUnlockBlocksWageOfferWithoutRecordingHiddenCooldown() async throws {
        let now = Date(timeIntervalSince1970: 1_760_000_000)
        let wand = MergeItem(chain: .cloth, level: 4)
        let order = CustomerOrder(id: "o1", customer: .ajian, items: [wand], wage: 20)

        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: dir) }
        let diskRepo = DiarySaveRepository(directory: dir)

        var initial = DiaryGameState.fresh(now: DayClock.epochMs(now))
        initial.tutorialActive = false
        initial.coins = 100
        initial.orders.completedTotal = 34
        initial.orders.customerProgress[.ajian] = 34 // 35th Ajian order unlocks Story #3 (+150 bonus)
        initial.orders.storiesSeen = ["ajian:10", "ajian:20"]
        initial.orders.active = [order]
        initial.orders.nextID = 2
        initial.board.cells[0] = wand
        try await diskRepo.save(initial, now: now)

        let store = DiaryAppStore(
            repository: diskRepo,
            adService: MockRewardedAdService(),
            clock: { now }
        )
        try await bootstrapReady(store)

        store.deliverOrder("o1")
        try await waitUntil { !store.isSaving && store.pendingOrderDeliveries.isEmpty }

        XCTAssertEqual(store.currentStoryModal?.id, "ajian:35")
        XCTAssertEqual(store.currentStoryModal?.bonusCoins, 150)
        XCTAssertEqual(store.state.coins, 100 + 20 + 150)
        XCTAssertFalse(store.canPresentAdOfferOverlay)
        XCTAssertNil(store.activeAdOffer, "Story modal must suppress double-wage ad overlay")
        XCTAssertNil(store.state.ads.lastOfferAt, "Suppressed ad offer must not record cooldown")

        let reloaded = try await diskRepo.loadOrCreate(now: now)
        XCTAssertNil(reloaded.ads.lastOfferAt)
        XCTAssertEqual(reloaded.orders.storiesSeen, ["ajian:10", "ajian:20", "ajian:35"])
    }

    func testNightSaleQuotedPriceAndExpiredWageOfferGuardAcrossMidnight() async throws {
        var utcCal = Calendar(identifier: .gregorian)
        utcCal.timeZone = try XCTUnwrap(TimeZone(secondsFromGMT: 0))

        // Find a day in Nov 2026 whose deterministic 22:00-24:00 night sale includes a non-Xueqiu-gated theme furniture item.
        var foundSale: (date: Date, furniture: FurnitureID)?
        for day in 1...30 {
            var nightComps = DateComponents()
            nightComps.calendar = utcCal
            nightComps.timeZone = utcCal.timeZone
            nightComps.year = 2026
            nightComps.month = 11
            nightComps.day = day
            nightComps.hour = 23
            nightComps.minute = 59
            nightComps.second = 50
            guard let candidateDate = nightComps.date else { continue }
            let sale = DiaryThemes.nightSale(now: DayClock.epochMs(candidateDate), calendar: utcCal)
            if let furn = sale.compactMap({ good -> FurnitureID? in
                guard case .furniture(let id) = good,
                      DiaryCatalog.furnitureDef(id)?.xueqiuLevel == nil else { return nil }
                return id
            }).first {
                foundSale = (candidateDate, furn)
                break
            }
        }
        let picked = try XCTUnwrap(foundSale)
        let nightSaleTime = picked.date
        let saleFurniture = picked.furniture
        let afterMidnight = nightSaleTime.addingTimeInterval(20)
        let clock = MutableTestClock(nightSaleTime)

        let ball = MergeItem(chain: .cloth, level: 3) // small order (wage 10), eligible ONLY via wishlist shortfall!
        let order = CustomerOrder(id: "o1", customer: .ajian, items: [ball], wage: 10)
        let fullPrice = try XCTUnwrap(DiaryCatalog.furnitureDef(saleFurniture)?.price)
        let salePrice = DiaryThemes.priceNow(furniture: saleFurniture, now: DayClock.epochMs(nightSaleTime), calendar: utcCal)
        XCTAssertLessThan(salePrice, fullPrice)

        var initial = DiaryGameState.fresh(now: DayClock.epochMs(nightSaleTime), calendar: utcCal)
        initial.tutorialActive = false
        initial.primaryCat.level = 8 // unlocks winter/spring themes & all rooms
        initial.orders.completedTotal = 5
        initial.orders.active = [order]
        initial.orders.nextID = 2
        initial.board.cells[0] = ball
        initial.home.wishlist = saleFurniture
        // Before delivery: salePrice - 15 -> after +10 wage = salePrice - 5 (short by 5 <= 10 during sale, short by >10 at full price).
        initial.coins = salePrice - 15

        let repo = FlakySaveRepository(initialState: initial)
        let store = DiaryAppStore(
            repository: repo,
            adService: MockRewardedAdService(),
            clock: { clock.now },
            calendar: utcCal
        )
        try await bootstrapReady(store)
        XCTAssertTrue(store.isNightSaleActive)

        let saleQuote = store.currentFurniturePrice(saleFurniture)
        XCTAssertEqual(saleQuote, salePrice)

        // Deliver order during night sale -> small-order wage ad offer appears because (salePrice - 5) + 10 >= salePrice!
        store.deliverOrder("o1")
        try await waitUntil { !store.isSaving && store.pendingOrderDeliveries.isEmpty }
        XCTAssertNotNil(store.activeAdOffer)

        // Cross midnight: night sale ends, price returns to fullPrice!
        clock.now = afterMidnight
        XCTAssertFalse(store.isNightSaleActive)
        XCTAssertEqual(store.currentFurniturePrice(saleFurniture), fullPrice)

        // 1. Stale quoted buy must fail with `.priceChanged` and NOT charge coins.
        store.notices.dismiss()
        store.buyFurniture(saleFurniture, quoted: saleQuote)
        XCTAssertFalse(store.state.home.furnitureOwned.contains(saleFurniture))
        XCTAssertEqual(store.state.coins, salePrice - 5)
        XCTAssertEqual(store.notices.toast, GameStrings.format("shop.priceChanged", fullPrice))

        // 2. Accepting the now-expired small-order wage offer must abort cleanly without starting playback!
        store.notices.dismiss()
        store.watchActiveAd()
        XCTAssertNil(store.activeAdOffer)
        XCTAssertNil(store.playingMockAdSlot)
        XCTAssertEqual(store.notices.toast, GameStrings.text("ad.wagePriceUp"))
    }

    func testDecorateModeRollsBackMidSaveWageOfferCooldown() async throws {
        let now = Date(timeIntervalSince1970: 1_760_000_000)
        let wand = MergeItem(chain: .cloth, level: 4)
        let order = CustomerOrder(id: "o1", customer: .ajian, items: [wand], wage: 20)

        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: dir) }
        let diskRepo = DiarySaveRepository(directory: dir)

        var initial = DiaryGameState.fresh(now: DayClock.epochMs(now))
        initial.tutorialActive = false
        initial.orders.completedTotal = 2
        initial.orders.active = [order]
        initial.orders.nextID = 2
        initial.board.cells[0] = wand
        initial.home.furnitureOwned = [.windowCushion]
        try await diskRepo.save(initial, now: now)

        let gateRepo = GatedDiskSaveRepository(backing: diskRepo)
        let store = DiaryAppStore(
            repository: gateRepo,
            adService: MockRewardedAdService(),
            clock: { now }
        )
        try await bootstrapReady(store)

        // Pause save #2 (the wage offer cooldown write).
        await gateRepo.pauseOnSaveNumber(2)
        store.deliverOrder("o1")
        try await waitUntil { await gateRepo.inFlightSaves == 1 && store.state.coins == 20 }

        // Enter decorate mode mid-save -> ad overlay cannot show -> disk cooldown must roll back!
        store.enterDecorateMode()
        XCTAssertTrue(store.isDecorating)
        XCTAssertFalse(store.canPresentAdOfferOverlay)

        await gateRepo.setPaused(false)
        try await waitUntil { !store.isSaving && store.pendingOrderDeliveries.isEmpty }

        XCTAssertNil(store.activeAdOffer)
        XCTAssertNil(store.state.ads.lastOfferAt)
        let reloaded = try await diskRepo.loadOrCreate(now: now)
        XCTAssertNil(reloaded.ads.lastOfferAt)
    }

    func testEntranceBasketStrayAdoptionMultiCatAndDecoratePersistAcrossRelaunch() async throws {
        var utcCal = Calendar(identifier: .gregorian)
        utcCal.timeZone = try XCTUnwrap(TimeZone(secondsFromGMT: 0))
        let baseDate = Date(timeIntervalSince1970: 1_760_000_000)
        let clock = MutableTestClock(baseDate)

        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: dir) }
        let diskRepo = DiarySaveRepository(directory: dir)
        let suiteName = "CatLifeTests.\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suiteName))
        defer { defaults.removePersistentDomain(forName: suiteName) }

        var initial = DiaryGameState.fresh(now: DayClock.epochMs(baseDate), calendar: utcCal)
        initial.tutorialActive = false
        initial.primaryCat.level = 7 // unlocks entrance, outing, and stray Xueqiu adoption
        initial.home.furnitureOwned = [.windowCushion]
        initial.home.food = [
            MergeItem(chain: .food, level: 3),
            MergeItem(chain: .food, level: 4),
            MergeItem(chain: .food, level: 4),
            MergeItem(chain: .food, level: 4),
            MergeItem(chain: .food, level: 4)
        ]
        try await diskRepo.save(initial, now: baseDate)

        let store = DiaryAppStore(
            repository: diskRepo,
            adService: MockRewardedAdService(),
            clock: { clock.now },
            calendar: utcCal,
            userDefaults: defaults
        )
        try await bootstrapReady(store)

        // 1. Select Entrance room -> stray peeks (trust 0 -> present).
        store.selectRoom(.entrance)
        XCTAssertEqual(store.activeRoom, .entrance)
        XCTAssertTrue(store.isStrayPresentAtEntrance)

        // 2. Pack food into entrance basket & adopt stray over 5 visits.
        store.packBasket(source: .food, index: 0)
        XCTAssertEqual(store.state.home.basket?.item, MergeItem(chain: .food, level: 3))

        for step in 1...5 {
            if !store.isStrayPresentAtEntrance {
                clock.now = clock.now.addingTimeInterval(3600 * 6)
                if store.state.home.basket == nil && !store.state.home.food.isEmpty {
                    store.packBasket(source: .food, index: 0)
                }
                store.selectRoom(.livingroom)
                store.selectRoom(.entrance)
            }
            if store.isStrayPresentAtEntrance {
                store.meetStray()
            }
            if store.hasXueqiu {
                XCTAssertEqual(step, 5)
                break
            }
        }
        XCTAssertTrue(store.hasXueqiu)
        XCTAssertTrue(store.showingAdoptionModal)
        XCTAssertFalse(store.canPresentAdOfferOverlay)
        store.dismissAdoptionModal()

        // 3. Interact with Xueqiu in living room.
        store.selectRoom(.livingroom)
        store.petCat(.xueqiu)
        XCTAssertEqual(store.effectiveSelectedCatID, .xueqiu)
        XCTAssertGreaterThan(store.state.cats[.xueqiu]?.petCount ?? 0, 0)

        // 4. Decorate mode: place + flip `.windowCushion` in `.livingroom`.
        store.enterDecorateMode()
        XCTAssertTrue(store.placeFurniture(.windowCushion, room: .livingroom, x: 0.35, bottom: 0.72, flip: false))
        store.toggleFurnitureFlip(.windowCushion)
        store.exitDecorateMode()
        try await waitUntil { !store.isSaving }

        // 5. Relaunch from disk and verify everything persisted cleanly!
        let relaunched = DiaryAppStore(
            repository: diskRepo,
            adService: MockRewardedAdService(),
            clock: { clock.now },
            calendar: utcCal,
            userDefaults: defaults
        )
        try await bootstrapReady(relaunched)
        XCTAssertTrue(relaunched.hasXueqiu)
        let placed = DiaryLayout.placement(of: .windowCushion, in: relaunched.state)
        XCTAssertEqual(placed?.room, .livingroom)
        XCTAssertEqual(placed?.flip, true)
    }

    func testM1SaveUpgradeBackpaysRetroactiveStoriesOnceOnBootstrap() async throws {
        let now = Date(timeIntervalSince1970: 1_760_000_000)
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: dir) }
        let diskRepo = DiarySaveRepository(directory: dir)

        // Encode an M1-era save (`schemaVersion: 1`) and strip M2 fields so `init(from:)` runs the M1 -> M2 migration path.
        var base = DiaryGameState.fresh(now: DayClock.epochMs(now))
        base.tutorialActive = false
        base.coins = 100
        base.orders.customerProgress[.ajian] = 50 // qualifies for Ajian 10/20/35 (+150)/50 (+300) => 450 backpay!
        let encoded = try JSONEncoder().encode(base)
        var json = try XCTUnwrap(JSONSerialization.jsonObject(with: encoded) as? [String: Any])
        json["schemaVersion"] = 1
        var orders = try XCTUnwrap(json["orders"] as? [String: Any])
        orders.removeValue(forKey: "storiesSeen")
        orders.removeValue(forKey: "storyBackpay")
        orders.removeValue(forKey: "weekendOrder")
        orders.removeValue(forKey: "weekendDoneWeek")
        json["orders"] = orders
        let m1Data = try JSONSerialization.data(withJSONObject: json)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        try m1Data.write(to: dir.appendingPathComponent("cat-diary-save-v1.json"))

        let store = DiaryAppStore(repository: diskRepo, adService: MockRewardedAdService(), clock: { now })
        try await bootstrapReady(store)

        XCTAssertEqual(store.state.schemaVersion, DiaryGameState.currentSchemaVersion)
        XCTAssertEqual(store.state.coins, 550, "100 base + 450 retroactive story backpay")
        XCTAssertEqual(store.state.orders.storyBackpay, 0)
        XCTAssertEqual(store.state.orders.storiesSeen, ["ajian:10", "ajian:20", "ajian:35", "ajian:50"])
        XCTAssertEqual(store.notices.toast, GameStrings.format("story.backpayNotice", 450))

        // Second relaunch must NOT pay backpay a second time, and disk schemaVersion must be current!
        let rawOnDisk = try Data(contentsOf: dir.appendingPathComponent("cat-diary-save-v1.json"))
        let onDiskJSON = try XCTUnwrap(JSONSerialization.jsonObject(with: rawOnDisk) as? [String: Any])
        XCTAssertEqual(onDiskJSON["schemaVersion"] as? Int, DiaryGameState.currentSchemaVersion)

        let relaunched = DiaryAppStore(repository: diskRepo, adService: MockRewardedAdService(), clock: { now })
        try await bootstrapReady(relaunched)
        XCTAssertEqual(relaunched.state.coins, 550)
    }

    func testQueuedSundayWeekendOrderSucceedsWhenEarlierSaveFinishesOnMonday() async throws {
        var utcCal = Calendar(identifier: .gregorian)
        utcCal.timeZone = try XCTUnwrap(TimeZone(secondsFromGMT: 0))

        // 2026-11-29 23:59:59 UTC (Sunday) -> +2s = 2026-11-30 00:00:01 UTC (Monday)
        var sundayComps = DateComponents()
        sundayComps.calendar = utcCal
        sundayComps.timeZone = utcCal.timeZone
        sundayComps.year = 2026
        sundayComps.month = 11
        sundayComps.day = 29
        sundayComps.hour = 23
        sundayComps.minute = 59
        sundayComps.second = 59
        let sundayNight = try XCTUnwrap(sundayComps.date)
        let mondayMorning = sundayNight.addingTimeInterval(2)
        let clock = MutableTestClock(sundayNight)

        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: dir) }
        let diskRepo = DiarySaveRepository(directory: dir)

        var initial = DiaryGameState.fresh(now: DayClock.epochMs(sundayNight), calendar: utcCal)
        initial.tutorialActive = false
        initial.primaryCat.level = 7
        initial.coins = 100
        DiaryOrders.syncWeekendOrder(&initial)
        let weekend = try XCTUnwrap(initial.orders.weekendOrder)
        for (idx, item) in weekend.items.enumerated() {
            initial.board.cells[idx] = item
        }
        try await diskRepo.save(initial, now: sundayNight)

        let gateRepo = GatedDiskSaveRepository(backing: diskRepo)
        let store = DiaryAppStore(
            repository: gateRepo,
            adService: MockRewardedAdService(),
            clock: { clock.now },
            calendar: utcCal
        )
        try await bootstrapReady(store)

        // Start an unrelated save #1 (wishlist toggle) on Sunday 23:59:59 and pause it mid-flight.
        await gateRepo.pauseOnSaveNumber(1)
        store.toggleWishlist(.windowCushion)
        try await waitUntil { await gateRepo.inFlightSaves == 1 }

        // Still Sunday 23:59:59: player taps Deliver on the weekend order -> queues behind save #1!
        store.deliverOrder(weekend.id)
        XCTAssertTrue(store.isOrderDeliveryPending(weekend.id))
        for idx in weekend.items.indices {
            XCTAssertTrue(store.isCellReserved(idx))
        }
        XCTAssertEqual(store.state.coins, 100)

        // Clock crosses Monday 00:00:01 BEFORE save #1 completes, so save #2 (the weekend delivery) starts on Monday!
        clock.now = mondayMorning
        await gateRepo.setPaused(false)
        try await waitUntil { !store.isSaving && store.pendingOrderDeliveries.isEmpty }

        // Timely Sunday submission must complete and credit the weekend wage!
        XCTAssertEqual(store.state.coins, 100 + weekend.wage)
        XCTAssertEqual(store.state.orders.weekendDoneWeek, DayClock.weekKey(for: 20261129))
        for idx in weekend.items.indices {
            XCTAssertNil(store.state.board.cells[idx])
        }
        let reloaded = try await diskRepo.loadOrCreate(now: mondayMorning, calendar: utcCal)
        XCTAssertEqual(reloaded.coins, 100 + weekend.wage)
        XCTAssertEqual(reloaded.orders.weekendDoneWeek, DayClock.weekKey(for: 20261129))
        XCTAssertEqual(reloaded.home.wishlist, .windowCushion)
    }

    func testRoomSkinPurchaseWaitsForSuccessfulSaveBeforeDeductingCoinsOrApplyingSkin() async throws {
        var utcCal = Calendar(identifier: .gregorian)
        utcCal.timeZone = try XCTUnwrap(TimeZone(secondsFromGMT: 0))
        // Pick noon UTC so night sale is inactive and `.honey` costs its full 800 coins.
        var noonComps = DateComponents()
        noonComps.calendar = utcCal
        noonComps.timeZone = utcCal.timeZone
        noonComps.year = 2026
        noonComps.month = 11
        noonComps.day = 28
        noonComps.hour = 12
        let noon = try XCTUnwrap(noonComps.date)

        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: dir) }
        let diskRepo = DiarySaveRepository(directory: dir)

        var initial = DiaryGameState.fresh(now: DayClock.epochMs(noon), calendar: utcCal)
        initial.tutorialActive = false
        initial.primaryCat.level = 8 // unlocks room skins
        initial.coins = 1_000
        try await diskRepo.save(initial, now: noon)

        let gateRepo = GatedDiskSaveRepository(backing: diskRepo)
        let store = DiaryAppStore(
            repository: gateRepo,
            adService: MockRewardedAdService(),
            clock: { noon },
            calendar: utcCal,
            saveRetryDelays: [.milliseconds(20), .milliseconds(30), .milliseconds(40)]
        )
        try await bootstrapReady(store)
        store.notices.dismiss()

        // Force disk write failures when buying `.honey` (800 coins).
        await gateRepo.setFailuresRemaining(10)
        store.buyRoomSkin(.honey, quoted: 800)
        try await waitUntil(timeoutMs: 1200) { store.saveError == GameStrings.text("save.writeFailedManual") && !store.isSaving }

        // While write failed: coins must stay 1,000, activeSkin must stay `.defaultSkin`, and NO success toast!
        XCTAssertEqual(store.state.coins, 1_000)
        XCTAssertEqual(store.state.home.activeSkin, .defaultSkin)
        XCTAssertEqual(store.state.home.skinsOwned, [.defaultSkin])
        XCTAssertNil(store.notices.toast)
        XCTAssertEqual(store.skinPurchaseStatus(for: .honey), .retrySave)
        XCTAssertEqual(store.availableCoinsForPurchase, 200)

        // Cannot double-spend the reserved 800 coins on another 800-coin skin while `.honey` is pending!
        store.buyRoomSkin(.mint, quoted: 800)
        XCTAssertFalse(store.isSkinPurchasePending(.mint))
        XCTAssertEqual(store.notices.toast, GameStrings.format("shop.shortCoins", 600))
        store.notices.dismiss()

        let diskWhileFailed = try await diskRepo.loadOrCreate(now: noon, calendar: utcCal)
        XCTAssertEqual(diskWhileFailed.coins, 1_000)
        XCTAssertEqual(diskWhileFailed.home.activeSkin, .defaultSkin)

        // Restore disk and retry -> purchase commits, coins drop to 200, `.honey` equips, toast appears, disk matches!
        await gateRepo.setFailuresRemaining(0)
        store.retrySaveNow()
        try await waitUntil { store.saveError == nil && !store.isSaving && store.pendingSkinPurchases.isEmpty }

        XCTAssertEqual(store.state.coins, 200)
        XCTAssertEqual(store.state.home.activeSkin, .honey)
        XCTAssertTrue(store.state.home.skinsOwned.contains(.honey))
        XCTAssertEqual(store.notices.toast, GameStrings.format("shop.skinAppliedNotice", GameStrings.roomSkinName(.honey)))

        let diskAfterRetry = try await diskRepo.loadOrCreate(now: noon, calendar: utcCal)
        XCTAssertEqual(diskAfterRetry.coins, 200)
        XCTAssertEqual(diskAfterRetry.home.activeSkin, .honey)
        XCTAssertEqual(diskAfterRetry.schemaVersion, DiaryGameState.currentSchemaVersion)
    }

    func testExpiredWeekendTargetDoesNotTriggerMaterialAdOnMonday() async throws {
        var utcCal = Calendar(identifier: .gregorian)
        utcCal.timeZone = try XCTUnwrap(TimeZone(secondsFromGMT: 0))

        var sunComps = DateComponents()
        sunComps.calendar = utcCal
        sunComps.timeZone = utcCal.timeZone
        sunComps.year = 2026
        sunComps.month = 11
        sunComps.day = 29
        sunComps.hour = 23
        sunComps.minute = 59
        sunComps.second = 30
        let sundayNight = try XCTUnwrap(sunComps.date)
        let mondayMorning = sundayNight.addingTimeInterval(60) // Monday 00:00:30 UTC (< 1 energy regen tick)
        let clock = MutableTestClock(sundayNight)

        var initial = DiaryGameState.fresh(now: DayClock.epochMs(sundayNight), calendar: utcCal)
        initial.tutorialActive = false
        initial.primaryCat.level = 7
        initial.orders.completedTotal = 5
        initial.energy.current = 0
        initial.energy.updatedAt = DayClock.epochMs(sundayNight)
        DiaryOrders.syncWeekendOrder(&initial)
        let weekend = try XCTUnwrap(initial.orders.weekendOrder)
        let targetItem = try XCTUnwrap(weekend.items.first)
        let otherChain: MergeChain = targetItem.chain == .cloth ? .wood : .cloth
        initial.orders.active = [
            CustomerOrder(id: "o1", customer: .ajian, items: [MergeItem(chain: otherChain, level: 4)], wage: 20),
            CustomerOrder(id: "o2", customer: .grandma, items: [MergeItem(chain: otherChain, level: 4)], wage: 20),
            CustomerOrder(id: "o3", customer: .petshop, items: [MergeItem(chain: otherChain, level: 4)], wage: 20)
        ]
        // Place items worth `targetItem.energyValue - 1` so gap == 1 unit.
        var remaining = targetItem.energyValue - 1
        var cellIdx = 0
        for lvl in stride(from: targetItem.level - 1, through: 1, by: -1) {
            let val = MergeItem(chain: targetItem.chain, level: lvl).energyValue
            while remaining >= val {
                initial.board.cells[cellIdx] = MergeItem(chain: targetItem.chain, level: lvl)
                cellIdx += 1
                remaining -= val
            }
        }

        let repo = FlakySaveRepository(initialState: initial)
        let store = DiaryAppStore(
            repository: repo,
            adService: MockRewardedAdService(),
            clock: { clock.now },
            calendar: utcCal
        )
        try await bootstrapReady(store)
        store.switchScreen(to: .workshop)
        store.setTarget(item: targetItem, orderID: weekend.id)
        XCTAssertEqual(store.state.target?.orderID, weekend.id)

        // Advance to Monday while staying on Workshop, zero energy -> tapping generator must clear stale weekend target and NOT offer a material ad for the expired weekend order!
        clock.now = mondayMorning
        store.tapGenerator(targetItem.chain)
        XCTAssertNil(store.state.orders.weekendOrder)
        XCTAssertNil(store.state.target)
        XCTAssertNil(store.activeAdOffer)
    }

    func testFurniturePurchaseWaitsForSuccessfulSaveBeforeCreditingOwnershipOrToast() async throws {
        var utcCal = Calendar(identifier: .gregorian)
        utcCal.timeZone = try XCTUnwrap(TimeZone(secondsFromGMT: 0))
        var noonComps = DateComponents()
        noonComps.calendar = utcCal
        noonComps.timeZone = utcCal.timeZone
        noonComps.year = 2026
        noonComps.month = 11
        noonComps.day = 28
        noonComps.hour = 12
        let noon = try XCTUnwrap(noonComps.date)

        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: dir) }
        let diskRepo = DiarySaveRepository(directory: dir)

        let price = try XCTUnwrap(DiaryCatalog.furnitureDef(.winterKotatsu)?.price)
        var initial = DiaryGameState.fresh(now: DayClock.epochMs(noon), calendar: utcCal)
        initial.tutorialActive = false
        initial.primaryCat.level = 8 // unlocks winter theme
        var xq = DiaryCatState(id: .xueqiu, now: DayClock.epochMs(noon))
        xq.level = 5 // unlocks `.winterKotatsu`
        initial.cats[.xueqiu] = xq
        initial.coins = price + 200
        try await diskRepo.save(initial, now: noon)

        let gateRepo = GatedDiskSaveRepository(backing: diskRepo)
        let store = DiaryAppStore(
            repository: gateRepo,
            adService: MockRewardedAdService(),
            clock: { noon },
            calendar: utcCal,
            saveRetryDelays: [.milliseconds(20), .milliseconds(30), .milliseconds(40)]
        )
        try await bootstrapReady(store)
        store.activeSheet = .shop
        store.notices.dismiss()

        // Force disk write failures when purchasing theme furniture `.winterKotatsu`.
        await gateRepo.setFailuresRemaining(10)
        store.buyFurniture(.winterKotatsu, quoted: price)
        try await waitUntil(timeoutMs: 1200) { store.saveError == GameStrings.text("save.writeFailedManual") && !store.isSaving }

        // While write failed: coins, ownership, layout, shop sheet, and toast must NOT commit prematurely!
        XCTAssertEqual(store.state.coins, price + 200)
        XCTAssertFalse(store.state.home.furnitureOwned.contains(.winterKotatsu))
        XCTAssertNil(store.notices.toast)
        XCTAssertEqual(store.activeSheet, .shop)
        XCTAssertEqual(store.furniturePurchaseStatus(for: .winterKotatsu), .retrySave)
        XCTAssertEqual(store.availableCoinsForPurchase, 200)

        let diskWhileFailed = try await diskRepo.loadOrCreate(now: noon, calendar: utcCal)
        XCTAssertEqual(diskWhileFailed.coins, price + 200)
        XCTAssertFalse(diskWhileFailed.home.furnitureOwned.contains(.winterKotatsu))

        // Restore disk and retry -> commits coins, ownership, layout, toast, and closes shop cleanly!
        await gateRepo.setFailuresRemaining(0)
        store.retrySaveNow()
        try await waitUntil { store.saveError == nil && !store.isSaving && store.pendingFurniturePurchases.isEmpty }

        XCTAssertEqual(store.state.coins, 200)
        XCTAssertTrue(store.state.home.furnitureOwned.contains(.winterKotatsu))
        XCTAssertEqual(store.notices.toast, GameStrings.format("shop.boughtNotice", GameStrings.furnitureName(.winterKotatsu)))
        XCTAssertNil(store.activeSheet)

        let diskAfterRetry = try await diskRepo.loadOrCreate(now: noon, calendar: utcCal)
        XCTAssertEqual(diskAfterRetry.coins, 200)
        XCTAssertTrue(diskAfterRetry.home.furnitureOwned.contains(.winterKotatsu))
    }

    func testRenovationPurchaseWaitsForSuccessfulSaveBeforeCreditingOwnershipOrToast() async throws {
        var utcCal = Calendar(identifier: .gregorian)
        utcCal.timeZone = try XCTUnwrap(TimeZone(secondsFromGMT: 0))
        var noonComps = DateComponents()
        noonComps.calendar = utcCal
        noonComps.timeZone = utcCal.timeZone
        noonComps.year = 2026
        noonComps.month = 11
        noonComps.day = 28
        noonComps.hour = 12
        let noon = try XCTUnwrap(noonComps.date)

        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: dir) }
        let diskRepo = DiarySaveRepository(directory: dir)

        let price = DiaryRenovation.styleDef(.debrisClear).price
        var initial = DiaryGameState.fresh(now: DayClock.epochMs(noon), calendar: utcCal)
        initial.tutorialActive = false
        initial.primaryCat.level = 9
        initial.coins = price + 300
        try await diskRepo.save(initial, now: noon)

        let gateRepo = GatedDiskSaveRepository(backing: diskRepo)
        let store = DiaryAppStore(
            repository: gateRepo,
            adService: MockRewardedAdService(),
            clock: { noon },
            calendar: utcCal,
            saveRetryDelays: [.milliseconds(20), .milliseconds(30), .milliseconds(40)]
        )
        try await bootstrapReady(store)
        store.activeSheet = .renovation
        store.notices.dismiss()

        // Force disk write failure when buying debrisClear
        await gateRepo.setFailuresRemaining(10)
        store.buyRenovation(.debrisClear)
        try await waitUntil(timeoutMs: 1200) { store.saveError == GameStrings.text("save.writeFailedManual") && !store.isSaving }

        // While write failed: coins, ownership, sheet, and toast must NOT commit prematurely!
        XCTAssertEqual(store.state.coins, price + 300)
        XCTAssertFalse(store.state.home.renovation.owned.contains(.debrisClear))
        XCTAssertNil(store.notices.toast)
        XCTAssertEqual(store.activeSheet, .renovation)
        XCTAssertEqual(store.renovationPurchaseStatus(for: .debrisClear), .retrySave)
        XCTAssertEqual(store.availableCoinsForPurchase, 300)

        // Restore disk and retry -> commits coins, ownership, toast, and closes renovation sheet cleanly!
        await gateRepo.setFailuresRemaining(0)
        store.retrySaveNow()
        try await waitUntil { store.saveError == nil && !store.isSaving && store.pendingRenovationPurchases.isEmpty }

        XCTAssertEqual(store.state.coins, 300)
        XCTAssertTrue(store.state.home.renovation.owned.contains(.debrisClear))
        XCTAssertEqual(store.state.home.renovation.equipped[.debris], .debrisClear)
        XCTAssertEqual(store.notices.toast, GameStrings.format("reno.boughtNotice", GameStrings.renoStyleName(.debrisClear)))
        XCTAssertNil(store.activeSheet)

        let diskAfterRetry = try await diskRepo.loadOrCreate(now: noon, calendar: utcCal)
        XCTAssertEqual(diskAfterRetry.coins, 300)
        XCTAssertTrue(diskAfterRetry.home.renovation.owned.contains(.debrisClear))
    }

    func testDelayedRenovationPurchasePreservesLaterFloorSelectionAndRoomNavigation() async throws {
        var utcCal = Calendar(identifier: .gregorian)
        utcCal.timeZone = try XCTUnwrap(TimeZone(secondsFromGMT: 0))
        let noon = Date(timeIntervalSince1970: 1_764_331_200)

        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: dir) }
        let diskRepo = DiarySaveRepository(directory: dir)

        let price = DiaryRenovation.styleDef(.floorHerringbone).price
        var initial = DiaryGameState.fresh(now: DayClock.epochMs(noon), calendar: utcCal)
        initial.tutorialActive = false
        initial.primaryCat.level = 9
        initial.coins = price + 500
        initial.home.renovation = RenovationState(
            owned: [.debrisClear, .floorOak, .floorTerrazzo],
            equipped: [.debris: .debrisClear, .floor: .floorOak],
            inviteSeen: true
        )
        try await diskRepo.save(initial, now: noon)

        let gateRepo = GatedDiskSaveRepository(backing: diskRepo)
        let store = DiaryAppStore(
            repository: gateRepo,
            adService: MockRewardedAdService(),
            clock: { noon },
            calendar: utcCal
        )
        try await bootstrapReady(store)
        store.selectRoom(.loft)
        store.activeSheet = .renovation

        // Pause the in-flight renovation purchase save, then switch floor and navigate to another room.
        await gateRepo.pauseOnSaveNumber(1)
        store.buyRenovation(.floorHerringbone)
        try await waitUntil { await gateRepo.inFlightSaves == 1 }

        store.equipRenovation(.floorTerrazzo)
        store.activeSheet = nil
        store.selectRoom(.bedroom)
        store.notices.dismiss()
        XCTAssertEqual(store.state.home.renovation.equipped[.floor], .floorTerrazzo)
        XCTAssertEqual(store.activeRoom, .bedroom)

        // Unpause the delayed save -> must credit ownership & coins WITHOUT overwriting floorTerrazzo or activeRoom!
        await gateRepo.setPaused(false)
        try await waitUntil { !store.isSaving && store.pendingRenovationPurchases.isEmpty }

        XCTAssertEqual(store.state.coins, 500)
        XCTAssertTrue(store.state.home.renovation.owned.contains(.floorHerringbone))
        XCTAssertEqual(store.state.home.renovation.equipped[.floor], .floorTerrazzo)
        XCTAssertEqual(store.activeRoom, .bedroom)
        XCTAssertEqual(
            store.notices.toast,
            GameStrings.format("reno.purchasedOnlyNotice", GameStrings.renoStyleName(.floorHerringbone))
        )

        let disk = try await diskRepo.loadOrCreate(now: noon, calendar: utcCal)
        XCTAssertTrue(disk.home.renovation.owned.contains(.floorHerringbone))
        XCTAssertEqual(disk.home.renovation.equipped[.floor], .floorTerrazzo)
    }

    func testBeforeAfterPosterModelOmitsBogusDaysWhenMovedInAtIsNilAndRendersCleanly() throws {
        var utcCal = Calendar(identifier: .gregorian)
        utcCal.timeZone = try XCTUnwrap(TimeZone(secondsFromGMT: 0))
        let nowDate = Date(timeIntervalSince1970: 1_765_000_000)
        let nowMs = DayClock.epochMs(nowDate)

        var migratedState = DiaryGameState.fresh(now: nowMs, calendar: utcCal)
        migratedState.tutorialActive = false
        migratedState.primaryCat.level = 9
        migratedState.createdAt = nowMs - 200 * DayClock.dayMs
        migratedState.home.renovation = RenovationState(
            owned: [.debrisClear, .floorOak, .wallCream, .winSunlight, .lightRattan],
            equipped: [
                .debris: .debrisClear,
                .floor: .floorOak,
                .wall: .wallCream,
                .window: .winSunlight,
                .light: .lightRattan,
            ],
            inviteSeen: true,
            movedInAt: nil,
            completedAt: nowMs
        )

        let comfortScore = DiaryRenovation.comfort(migratedState).score
        let legacyModel = LoftBeforeAfterPosterModel.build(state: migratedState, calendar: utcCal, now: nowMs)
        XCTAssertEqual(legacyModel.beforeDateText, GameStrings.text("beforeAfter.beforeDateFallback"))
        XCTAssertEqual(legacyModel.subtitle, GameStrings.format("beforeAfter.subtitleNoDaysFormat", comfortScore))
        XCTAssertFalse(legacyModel.subtitle.contains("200"))
        XCTAssertFalse(legacyModel.subtitle.contains("201"))

        var trackedState = migratedState
        trackedState.home.renovation.movedInAt = nowMs - 4 * DayClock.dayMs
        let trackedModel = LoftBeforeAfterPosterModel.build(state: trackedState, calendar: utcCal, now: nowMs)
        XCTAssertEqual(trackedModel.subtitle, GameStrings.format("beforeAfter.subtitleFormat", 5, comfortScore))
        XCTAssertNotEqual(trackedModel.beforeDateText, GameStrings.text("beforeAfter.beforeDateFallback"))

        let posterImage = try XCTUnwrap(LoftBeforeAfterPosterCanvas.renderUIImage(model: trackedModel))
        let cardImage = try XCTUnwrap(LoftBeforeAfterShareCardCanvas.renderUIImage(model: trackedModel))
        XCTAssertEqual(Int(posterImage.size.width * posterImage.scale), 1200)
        XCTAssertEqual(Int(posterImage.size.height * posterImage.scale), 1640)
        XCTAssertEqual(Int(cardImage.size.width * cardImage.scale), 1000)
        XCTAssertEqual(Int(cardImage.size.height * cardImage.scale), 800)
    }

    func testWeekendOrderRetriedOnNextWeekendSucceedsAndKeepsNewWeekendOrder() async throws {
        var utcCal = Calendar(identifier: .gregorian)
        utcCal.timeZone = try XCTUnwrap(TimeZone(secondsFromGMT: 0))

        var week1Comps = DateComponents()
        week1Comps.calendar = utcCal
        week1Comps.timeZone = utcCal.timeZone
        week1Comps.year = 2026
        week1Comps.month = 11
        week1Comps.day = 29 // Sunday (weekKey 20261123)
        week1Comps.hour = 23
        week1Comps.minute = 59
        let week1Sun = try XCTUnwrap(week1Comps.date)
        let week2Sat = week1Sun.addingTimeInterval(6 * 24 * 3600) // Saturday 2026-12-05 (weekKey 20261130)
        let clock = MutableTestClock(week1Sun)

        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: dir) }
        let diskRepo = DiarySaveRepository(directory: dir)

        var initial = DiaryGameState.fresh(now: DayClock.epochMs(week1Sun), calendar: utcCal)
        initial.tutorialActive = false
        initial.primaryCat.level = 7
        initial.coins = 50
        DiaryOrders.syncWeekendOrder(&initial)
        let week1Order = try XCTUnwrap(initial.orders.weekendOrder)
        for (idx, item) in week1Order.items.enumerated() {
            initial.board.cells[idx] = item
        }
        try await diskRepo.save(initial, now: week1Sun)

        let gateRepo = GatedDiskSaveRepository(backing: diskRepo)
        let store = DiaryAppStore(
            repository: gateRepo,
            adService: MockRewardedAdService(),
            clock: { clock.now },
            calendar: utcCal,
            saveRetryDelays: [.milliseconds(20), .milliseconds(30), .milliseconds(40)]
        )
        try await bootstrapReady(store)

        // Submit Week 1 weekend order on Sunday, but disk fails until automatic retries exhaust.
        await gateRepo.setFailuresRemaining(10)
        store.deliverOrder(week1Order.id)
        try await waitUntil(timeoutMs: 1200) { store.saveError == GameStrings.text("save.writeFailedManual") && !store.isSaving }
        XCTAssertEqual(store.orderCardStatus(for: week1Order), .retrySave)

        // Player retries on the NEXT weekend (Saturday Dec 5) after disk recovers!
        clock.now = week2Sat
        await gateRepo.setFailuresRemaining(0)
        store.retrySaveNow()
        try await waitUntil { store.saveError == nil && !store.isSaving && store.pendingOrderDeliveries.isEmpty }

        XCTAssertEqual(store.state.coins, 50 + week1Order.wage)
        XCTAssertEqual(store.state.orders.weekendDoneWeek, 20_261_123)
        XCTAssertEqual(store.state.orders.weekendOrder?.id, "w20261130", "New weekend order for Week 2 must remain available!")
        for idx in week1Order.items.indices {
            XCTAssertNil(store.state.board.cells[idx])
        }

        let reloaded = try await diskRepo.loadOrCreate(now: week2Sat, calendar: utcCal)
        XCTAssertEqual(reloaded.coins, 50 + week1Order.wage)
        XCTAssertEqual(reloaded.orders.weekendOrder?.id, "w20261130")
    }

    func testWeekendRolloverClosesOpenWeekendOrderSheetAndMaterialAdModal() async throws {
        var utcCal = Calendar(identifier: .gregorian)
        utcCal.timeZone = try XCTUnwrap(TimeZone(secondsFromGMT: 0))

        var sunComps = DateComponents()
        sunComps.calendar = utcCal
        sunComps.timeZone = utcCal.timeZone
        sunComps.year = 2026
        sunComps.month = 11
        sunComps.day = 29
        sunComps.hour = 23
        sunComps.minute = 59
        sunComps.second = 30
        let sundayNight = try XCTUnwrap(sunComps.date)
        let mondayMorning = sundayNight.addingTimeInterval(60)
        let clock = MutableTestClock(sundayNight)

        var initial = DiaryGameState.fresh(now: DayClock.epochMs(sundayNight), calendar: utcCal)
        initial.tutorialActive = false
        initial.primaryCat.level = 7
        initial.orders.completedTotal = 5
        initial.energy.current = 0
        initial.energy.updatedAt = DayClock.epochMs(sundayNight)
        DiaryOrders.syncWeekendOrder(&initial)
        let weekend = try XCTUnwrap(initial.orders.weekendOrder)
        let targetItem = try XCTUnwrap(weekend.items.first)
        var remaining = targetItem.energyValue - 1
        var cellIdx = 0
        for lvl in stride(from: targetItem.level - 1, through: 1, by: -1) {
            let val = MergeItem(chain: targetItem.chain, level: lvl).energyValue
            while remaining >= val {
                initial.board.cells[cellIdx] = MergeItem(chain: targetItem.chain, level: lvl)
                cellIdx += 1
                remaining -= val
            }
        }

        let repo = FlakySaveRepository(initialState: initial)
        let store = DiaryAppStore(
            repository: repo,
            adService: MockRewardedAdService(),
            clock: { clock.now },
            calendar: utcCal
        )
        try await bootstrapReady(store)

        // Pin weekend order target on Sunday and trigger its material ad offer + open detail sheet.
        store.setTarget(item: targetItem, orderID: weekend.id)
        store.tapGenerator(targetItem.chain)
        XCTAssertNotNil(store.activeAdOffer)
        store.activeSheet = .orderDetail(weekend)

        // Cross into Monday and refresh day -> open weekend sheet AND open weekend material ad must auto-close!
        clock.now = mondayMorning
        XCTAssertTrue(store.refreshDayIfNeeded())
        XCTAssertNil(store.activeSheet)
        XCTAssertNil(store.activeAdOffer)
        XCTAssertNil(store.state.target)

        // Attempting to pin the expired weekend order on Monday must be rejected.
        store.setTarget(item: targetItem, orderID: weekend.id)
        XCTAssertNil(store.state.target)
    }

    func testEarlierSkinPurchaseDoesNotOverwriteNewerPlayerSkinSelection() async throws {
        var utcCal = Calendar(identifier: .gregorian)
        utcCal.timeZone = try XCTUnwrap(TimeZone(secondsFromGMT: 0))
        var noonComps = DateComponents()
        noonComps.calendar = utcCal
        noonComps.timeZone = utcCal.timeZone
        noonComps.year = 2026
        noonComps.month = 11
        noonComps.day = 28
        noonComps.hour = 12
        let noon = try XCTUnwrap(noonComps.date)

        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: dir) }
        let diskRepo = DiarySaveRepository(directory: dir)

        var initial = DiaryGameState.fresh(now: DayClock.epochMs(noon), calendar: utcCal)
        initial.tutorialActive = false
        initial.primaryCat.level = 8
        initial.coins = 1_000
        initial.home.skinsOwned = [.defaultSkin, .mint]
        initial.home.activeSkin = .defaultSkin
        try await diskRepo.save(initial, now: noon)

        let gateRepo = GatedDiskSaveRepository(backing: diskRepo)
        let store = DiaryAppStore(
            repository: gateRepo,
            adService: MockRewardedAdService(),
            clock: { noon },
            calendar: utcCal
        )
        try await bootstrapReady(store)
        store.notices.dismiss()

        // Pause save #1 while purchasing `.honey` (800 coins).
        await gateRepo.pauseOnSaveNumber(1)
        store.buyRoomSkin(.honey, quoted: 800)
        try await waitUntil { await gateRepo.inFlightSaves == 1 }

        // While `.honey` is saving, player explicitly chooses `.mint`!
        store.equipRoomSkin(.mint)
        XCTAssertEqual(store.state.home.activeSkin, .mint)
        store.notices.dismiss()

        // Unpause save -> `.honey` finishes buying, but player's newer `.mint` choice MUST NOT be overwritten!
        await gateRepo.setPaused(false)
        try await waitUntil { !store.isSaving && store.pendingSkinPurchases.isEmpty }

        XCTAssertEqual(store.state.coins, 200)
        XCTAssertTrue(store.state.home.skinsOwned.contains(.honey))
        XCTAssertEqual(store.state.home.activeSkin, .mint, "Earlier skin purchase must not overwrite newer player selection")
        XCTAssertEqual(store.notices.toast, GameStrings.format("shop.skinBoughtNotice", GameStrings.roomSkinName(.honey)))

        let reloaded = try await diskRepo.loadOrCreate(now: noon, calendar: utcCal)
        XCTAssertEqual(reloaded.coins, 200)
        XCTAssertTrue(reloaded.home.skinsOwned.contains(.honey))
        XCTAssertEqual(reloaded.home.activeSkin, .mint)
    }

    func testCoverBootstrapDoesNotConsumeDayMilestoneOrBackpayUntilEnterAndOverlayReveal() async throws {
        var utcCal = Calendar(identifier: .gregorian)
        utcCal.timeZone = try XCTUnwrap(TimeZone(secondsFromGMT: 0))

        let createdDate = Date(timeIntervalSince1970: 1_760_000_000)
        let day8Date = createdDate.addingTimeInterval(7 * 24 * 3600)
        let suiteName = "CatLifeTests.\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suiteName))
        defer { defaults.removePersistentDomain(forName: suiteName) }

        var initial = DiaryGameState.fresh(now: DayClock.epochMs(createdDate), calendar: utcCal)
        initial.tutorialActive = false
        initial.orders.storyBackpay = 150

        let repo = FlakySaveRepository(initialState: initial)
        let store = DiaryAppStore(
            repository: repo,
            adService: MockRewardedAdService(),
            clock: { day8Date },
            calendar: utcCal,
            userDefaults: defaults
        )

        // Launch on cover screen: must load state without consuming day milestone, backpay toast, or home visit.
        await store.bootstrap(enterImmediately: false)
        XCTAssertTrue(store.isLoaded)
        XCTAssertFalse(store.hasEntered)
        XCTAssertFalse(store.overlaysReady)
        XCTAssertFalse(store.canPresentAdOfferOverlay)
        XCTAssertNil(store.milestoneModal)
        XCTAssertEqual(store.state.orders.storyBackpay, 150)
        XCTAssertNil(store.notices.toast)
        let seenKey = "CatLife.seenDayMilestones.\(initial.createdAt)"
        XCTAssertNil(defaults.stringArray(forKey: seenKey))

        // Backgrounding and returning on the cover screen must still not consume milestones.
        store.setForeground(false)
        store.setForeground(true)
        XCTAssertNil(store.milestoneModal)
        XCTAssertNil(defaults.stringArray(forKey: seenKey))

        // Tap "Open the Diary": backpay toast appears now, while milestone still waits for overlay reveal.
        store.enterDiary(revealOverlaysImmediately: false)
        XCTAssertTrue(store.hasEntered)
        XCTAssertFalse(store.overlaysReady)
        XCTAssertFalse(store.canPresentAdOfferOverlay)
        XCTAssertEqual(store.state.orders.storyBackpay, 0)
        XCTAssertEqual(store.state.coins, 150)
        XCTAssertEqual(store.notices.toast, GameStrings.format("story.backpayNotice", 150))
        XCTAssertNil(store.milestoneModal)
        XCTAssertNil(defaults.stringArray(forKey: seenKey))

        // If the app backgrounds before the 800ms overlay reveal fires, milestone must not be marked seen offscreen.
        store.setForeground(false)
        store.completeOverlayReveal()
        XCTAssertFalse(store.overlaysReady)
        XCTAssertNil(store.milestoneModal)
        XCTAssertNil(defaults.stringArray(forKey: seenKey))

        // Returning to foreground reveals overlays and queues `.day7`; UserDefaults marks seen only once actually presented.
        store.setForeground(true)
        XCTAssertTrue(store.overlaysReady)
        XCTAssertEqual(store.milestoneModal, .day7)
        XCTAssertNil(defaults.stringArray(forKey: seenKey))

        store.markMilestonePresented(.day7)
        XCTAssertEqual(defaults.stringArray(forKey: seenKey), [MilestoneID.day7.rawValue])
        try await waitUntil { !store.isSaving }
    }

    func testDay7MilestoneDeferredWhileSettingsSheetIsOpenAcrossBackgroundReturn() async throws {
        var utcCal = Calendar(identifier: .gregorian)
        utcCal.timeZone = try XCTUnwrap(TimeZone(secondsFromGMT: 0))

        let day1Date = Date(timeIntervalSince1970: 1_760_000_000)
        let day6Date = day1Date.addingTimeInterval(5 * 24 * 3600)
        let day7Date = day1Date.addingTimeInterval(6 * 24 * 3600)
        let clock = MutableTestClock(day6Date)

        let suiteName = "CatLifeTests.\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suiteName))
        defer { defaults.removePersistentDomain(forName: suiteName) }

        var initial = DiaryGameState.fresh(now: DayClock.epochMs(day1Date), calendar: utcCal)
        initial.tutorialActive = false
        let seenKey = "CatLife.seenDayMilestones.\(initial.createdAt)"

        let repo = FlakySaveRepository(initialState: initial)
        let store1 = DiaryAppStore(
            repository: repo,
            adService: MockRewardedAdService(),
            clock: { clock.now },
            calendar: utcCal,
            userDefaults: defaults
        )
        try await bootstrapReady(store1)
        XCTAssertEqual(store1.daysTogether, 6)
        XCTAssertNil(store1.milestoneModal)

        // Day 6: open Settings sheet and background the app.
        store1.activeSheet = .settings
        store1.setForeground(false)

        // Day 7: return to foreground while Settings is still covering the screen.
        clock.now = day7Date
        store1.setForeground(true)
        XCTAssertEqual(store1.daysTogether, 7)
        XCTAssertNil(store1.milestoneModal, "Milestone must not present behind Settings sheet")
        XCTAssertNil(defaults.stringArray(forKey: seenKey), "Milestone must not be marked seen while hidden behind Settings")

        // Force-quit & relaunch on Day 7: celebration must still appear automatically!
        let store2 = DiaryAppStore(
            repository: repo,
            adService: MockRewardedAdService(),
            clock: { clock.now },
            calendar: utcCal,
            userDefaults: defaults
        )
        await store2.bootstrap(enterImmediately: true)
        XCTAssertEqual(store2.milestoneModal, .day7)
        XCTAssertNil(defaults.stringArray(forKey: seenKey), "Not marked seen until view presentation confirms it")

        // Closing Settings on store1 should also present Day 7 cleanly once unobstructed.
        store1.activeSheet = nil
        XCTAssertEqual(store1.milestoneModal, .day7)
        store1.markMilestonePresented(.day7)
        XCTAssertEqual(defaults.stringArray(forKey: seenKey), [MilestoneID.day7.rawValue])
        try await waitUntil { !store1.isSaving && !store2.isSaving }
    }

    func testSaveHealthShowsSavingWhileDiskWriteInFlightAndFailedOnError() async throws {
        let t0 = Date(timeIntervalSince1970: 1_760_000_000)
        var initial = DiaryGameState.fresh(now: DayClock.epochMs(t0))
        initial.tutorialActive = false
        initial.board.cells[0] = MergeItem(chain: .cloth, level: 3)
        initial.board.cells[1] = MergeItem(chain: .cloth, level: 3)

        let repo = FlakySaveRepository(initialState: initial)
        let store = DiaryAppStore(
            repository: repo,
            adService: MockRewardedAdService(),
            clock: { t0 },
            saveRetryDelays: [.milliseconds(20), .milliseconds(30), .milliseconds(40)]
        )
        try await bootstrapReady(store)
        XCTAssertEqual(store.saveHealth, .saved)

        // Suspend disk write after selling an item -> UI removed item, disk not yet written -> saveHealth must be `.saving`!
        await repo.setSavePaused(true)
        store.sellItem(at: 0)
        try await waitUntil { await repo.inFlightSaves == 1 }
        XCTAssertNil(store.state.board.cells[0])
        XCTAssertEqual(store.saveHealth, .saving)

        // Release write -> returns to `.saved`.
        await repo.setSavePaused(false)
        try await waitUntil { !store.isSaving }
        XCTAssertEqual(store.saveHealth, .saved)

        // Fail disk writes -> transitions to `.failed`.
        await repo.setFailuresRemaining(10)
        store.sellItem(at: 1)
        try await waitUntil(timeoutMs: 1200) { store.saveError == GameStrings.text("save.writeFailedManual") && !store.isSaving }
        XCTAssertEqual(store.saveHealth, .failed(GameStrings.text("save.writeFailedManual")))
    }

    func testColdStartPreservesActualRetrySaveTimestampEvenWhenLaterWriteFails() async throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: dir) }

        let t0 = Date(timeIntervalSince1970: 1_760_000_000)
        let actionTime = t0.addingTimeInterval(60)
        let retryTime = actionTime.addingTimeInterval(2 * 3600 + 10 * 60) // +2h10m later
        let relaunchTime = retryTime.addingTimeInterval(300)
        let clock = MutableTestClock(t0)

        var initial = DiaryGameState.fresh(now: DayClock.epochMs(t0))
        initial.tutorialActive = false
        initial.board.cells[0] = MergeItem(chain: .cloth, level: 3)

        let diskRepo = DiarySaveRepository(directory: dir)
        try await diskRepo.save(initial, now: t0)
        let gateRepo1 = GatedDiskSaveRepository(backing: diskRepo)

        let store1 = DiaryAppStore(
            repository: gateRepo1,
            adService: MockRewardedAdService(),
            clock: { clock.now },
            saveRetryDelays: [.milliseconds(20), .milliseconds(30), .milliseconds(40)]
        )
        try await bootstrapReady(store1)

        // Sell at actionTime and fail writes until automatic retries exhaust.
        clock.now = actionTime
        await gateRepo1.setFailuresRemaining(10)
        store1.sellItem(at: 0)
        try await waitUntil(timeoutMs: 1200) { store1.saveError == GameStrings.text("save.writeFailedManual") && !store1.isSaving }
        XCTAssertEqual(store1.state.updatedAt, DayClock.epochMs(actionTime))
        XCTAssertEqual(store1.lastPersistedAt, t0)

        // Retry succeeds 2h10m later at retryTime.
        clock.now = retryTime
        await gateRepo1.setFailuresRemaining(0)
        store1.retrySaveNow()
        try await waitUntil { store1.saveError == nil && !store1.isSaving }
        XCTAssertEqual(store1.lastPersistedAt, retryTime)

        // Cold relaunch at relaunchTime where the post-enter visitHome write FAILS:
        // lastPersistedAt must still display retryTime (NOT roll back 2h10m to actionTime!).
        clock.now = relaunchTime
        let freshDiskRepo = DiarySaveRepository(directory: dir)
        let gateRepo2 = GatedDiskSaveRepository(backing: freshDiskRepo)
        await gateRepo2.setFailuresRemaining(10)

        let store2 = DiaryAppStore(
            repository: gateRepo2,
            adService: MockRewardedAdService(),
            clock: { clock.now },
            saveRetryDelays: [.milliseconds(20), .milliseconds(30), .milliseconds(40)]
        )
        await store2.bootstrap(enterImmediately: true)
        try await waitUntil(timeoutMs: 1200) { store2.saveError == GameStrings.text("save.writeFailedManual") && !store2.isSaving }
        XCTAssertEqual(store2.lastPersistedAt, retryTime, "Cold start must preserve actual retry save timestamp")
    }

    func testOrderAndWeekendAccessibilityLabelAndHintShareStatusGuidance() {
        let previousLang = GameLocalization.shared.language
        defer { GameLocalization.shared.language = previousLang }

        let wand = MergeItem(chain: .cloth, level: 4)
        let regular = CustomerOrder(id: "o1", customer: .ajian, items: [wand], wage: 20)
        let weekend = CustomerOrder(id: "w20261123", customer: .grandma, items: [wand, MergeItem(chain: .wood, level: 3)], wage: 60)

        for lang in [GameLanguage.simplifiedChinese, .traditionalChinese, .english] {
            GameLocalization.shared.language = lang

            let regReadyLabel = WorkshopView.orderAccessibilityLabel(for: regular, status: .deliverable, isWeekend: false)
            let regReadyHint = WorkshopView.orderAccessibilityHint(for: .deliverable)
            let wkReadyLabel = WorkshopView.orderAccessibilityLabel(for: weekend, status: .deliverable, isWeekend: true)
            let wkReadyHint = WorkshopView.orderAccessibilityHint(for: .deliverable)

            XCTAssertTrue(regReadyLabel.contains(GameStrings.text("order.a11y.status.deliverable")))
            XCTAssertTrue(wkReadyLabel.contains(GameStrings.text("weekend.badge")))
            XCTAssertTrue(wkReadyLabel.contains(GameStrings.text("order.a11y.status.deliverable")))
            XCTAssertEqual(regReadyHint, wkReadyHint)
            XCTAssertEqual(regReadyHint, GameStrings.text("order.a11y.hint.deliverable"))

            let regIncompleteLabel = WorkshopView.orderAccessibilityLabel(for: regular, status: .incomplete, isWeekend: false)
            let regIncompleteHint = WorkshopView.orderAccessibilityHint(for: .incomplete)
            XCTAssertTrue(regIncompleteLabel.contains(GameStrings.text("order.a11y.status.incomplete")))
            XCTAssertEqual(regIncompleteHint, GameStrings.text("order.a11y.hint.incomplete"))
            XCTAssertNotEqual(regReadyHint, regIncompleteHint)

            XCTAssertTrue(
                WorkshopView.orderAccessibilityLabel(for: regular, status: .saving, isWeekend: false)
                    .contains(GameStrings.text("order.a11y.status.saving"))
            )
            XCTAssertTrue(
                WorkshopView.orderAccessibilityLabel(for: weekend, status: .retrySave, isWeekend: true)
                    .contains(GameStrings.text("order.a11y.status.retrySave"))
            )
        }
    }

    func testResetProgressFromSettingsDoesNotTriggerOldMilestoneOrSeedNewDiarySeenKeys() async throws {
        var utcCal = Calendar(identifier: .gregorian)
        utcCal.timeZone = try XCTUnwrap(TimeZone(secondsFromGMT: 0))

        let oldCreated = Date(timeIntervalSince1970: 1_760_000_000)
        let day30Now = oldCreated.addingTimeInterval(29 * 24 * 3600)
        let clock = MutableTestClock(day30Now)

        let suiteName = "CatLifeTests.\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suiteName))
        defer { defaults.removePersistentDomain(forName: suiteName) }

        var initial = DiaryGameState.fresh(now: DayClock.epochMs(oldCreated), calendar: utcCal)
        initial.tutorialActive = false
        let oldKey = "CatLife.seenDayMilestones.\(initial.createdAt)"
        defaults.set([MilestoneID.day7.rawValue, MilestoneID.day30.rawValue], forKey: oldKey)

        let repo = FlakySaveRepository(initialState: initial)
        let store = DiaryAppStore(
            repository: repo,
            adService: MockRewardedAdService(),
            clock: { clock.now },
            calendar: utcCal,
            userDefaults: defaults
        )
        try await bootstrapReady(store)
        XCTAssertEqual(store.daysTogether, 30)
        XCTAssertNil(store.milestoneModal)

        // Open Settings and tap Reset Progress (exact repro from iPhone SE).
        store.activeSheet = .settings
        store.resetProgress()

        XCTAssertTrue(store.state.tutorialActive)
        XCTAssertEqual(store.daysTogether, 1)
        XCTAssertNil(store.activeSheet)
        XCTAssertNil(store.milestoneModal, "Resetting from a Day-30 save must never pop an old milestone over Day-1 tutorial")
        XCTAssertNil(defaults.stringArray(forKey: oldKey))
        let newKey = "CatLife.seenDayMilestones.\(store.state.createdAt)"
        XCTAssertNil(defaults.stringArray(forKey: newKey), "New diary must start with zero seen day milestones")

        // Fast-forward the new diary to Day 7 (after tutorial): Day 7 celebration MUST fire!
        try await waitUntil { !store.isSaving }
        var postTutorial = store.state
        postTutorial.tutorialActive = false
        let day7OfNewDiary = day30Now.addingTimeInterval(6 * 24 * 3600)
        clock.now = day7OfNewDiary
        let relaunched = DiaryAppStore(
            repository: FlakySaveRepository(initialState: postTutorial),
            adService: MockRewardedAdService(),
            clock: { clock.now },
            calendar: utcCal,
            userDefaults: defaults
        )
        await relaunched.bootstrap(enterImmediately: true)
        XCTAssertEqual(relaunched.daysTogether, 7)
        XCTAssertEqual(relaunched.milestoneModal, .day7)
        try await waitUntil { !relaunched.isSaving }
    }

    func testManuallyViewingAndKeepingDay7FromDiarySuppressesDuplicateAutoPopup() async throws {
        var utcCal = Calendar(identifier: .gregorian)
        utcCal.timeZone = try XCTUnwrap(TimeZone(secondsFromGMT: 0))

        let day1 = Date(timeIntervalSince1970: 1_760_000_000)
        let day6 = day1.addingTimeInterval(5 * 24 * 3600)
        let day7 = day1.addingTimeInterval(6 * 24 * 3600)
        let clock = MutableTestClock(day6)

        let suiteName = "CatLifeTests.\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suiteName))
        defer { defaults.removePersistentDomain(forName: suiteName) }

        var initial = DiaryGameState.fresh(now: DayClock.epochMs(day1), calendar: utcCal)
        initial.tutorialActive = false
        let seenKey = "CatLife.seenDayMilestones.\(initial.createdAt)"

        let store = DiaryAppStore(
            repository: FlakySaveRepository(initialState: initial),
            adService: MockRewardedAdService(),
            clock: { clock.now },
            calendar: utcCal,
            userDefaults: defaults
        )
        try await bootstrapReady(store)
        XCTAssertEqual(store.daysTogether, 6)

        // Day 6: open Diary sheet, go to background, return on Day 7.
        store.activeSheet = .diary
        store.setForeground(false)
        clock.now = day7
        store.setForeground(true)
        XCTAssertNil(store.milestoneModal)
        XCTAssertTrue(store.reachedMilestones.contains(.day7))

        // Player manually opens Day 7 badge from Diary (Diary dismisses while showing milestone) and taps Keep.
        store.showMilestone(.day7)
        store.activeSheet = nil
        XCTAssertEqual(store.milestoneModal, .day7)
        store.dismissMilestoneModal()
        XCTAssertNil(store.milestoneModal)
        XCTAssertEqual(defaults.stringArray(forKey: seenKey), [MilestoneID.day7.rawValue])

        // Going to Workshop and back Home must NOT pop Day 7 a second time.
        store.switchScreen(to: .workshop)
        store.switchScreen(to: .home)
        XCTAssertNil(store.milestoneModal)
        try await waitUntil { !store.isSaving }
    }

    func testLastPersistedAtDoesNotAdvanceOnFailedSaveAndAdvancesOnRetry() async throws {
        let t0 = Date(timeIntervalSince1970: 1_760_000_000)
        let t1 = t0.addingTimeInterval(300)
        let t2 = t0.addingTimeInterval(600)
        let clock = MutableTestClock(t0)

        var initial = DiaryGameState.fresh(now: DayClock.epochMs(t0))
        initial.tutorialActive = false
        initial.board.cells[0] = MergeItem(chain: .cloth, level: 3)

        let repo = FlakySaveRepository(initialState: initial)
        let store = DiaryAppStore(
            repository: repo,
            adService: MockRewardedAdService(),
            clock: { clock.now },
            saveRetryDelays: [.milliseconds(20), .milliseconds(30), .milliseconds(40)]
        )
        try await bootstrapReady(store)
        XCTAssertEqual(store.lastPersistedAt, t0)

        // Fail disk writes at t1: in-memory state.updatedAt advances to t1, but lastPersistedAt MUST stay at t0!
        clock.now = t1
        await repo.setFailuresRemaining(10)
        store.sellItem(at: 0)
        try await waitUntil(timeoutMs: 1200) { store.saveError == GameStrings.text("save.writeFailedManual") && !store.isSaving }
        XCTAssertEqual(store.state.updatedAt, DayClock.epochMs(t1))
        XCTAssertEqual(store.lastPersistedAt, t0, "Failed disk write must not advance lastPersistedAt")

        // Restore disk and retry at t2: lastPersistedAt must now advance to t2!
        clock.now = t2
        await repo.setFailuresRemaining(0)
        store.retrySaveNow()
        try await waitUntil { store.saveError == nil && !store.isSaving }
        XCTAssertEqual(store.lastPersistedAt, t2)
    }

    func testCoverSoftTapHapticHonorsHapticsSetting() async {
        let now = Date(timeIntervalSince1970: 1_760_000_000)

        var disabledState = DiaryGameState.fresh(now: DayClock.epochMs(now))
        disabledState.settings.audio.haptics = false
        let disabledStore = DiaryAppStore(
            repository: FlakySaveRepository(initialState: disabledState),
            adService: MockRewardedAdService(),
            clock: { now }
        )
        await disabledStore.bootstrap(enterImmediately: false)
        disabledStore.audio.playSoftTapHaptic()
        XCTAssertEqual(disabledStore.audio.hapticPlayCount, 0)

        var enabledState = DiaryGameState.fresh(now: DayClock.epochMs(now))
        enabledState.settings.audio.haptics = true
        let enabledStore = DiaryAppStore(
            repository: FlakySaveRepository(initialState: enabledState),
            adService: MockRewardedAdService(),
            clock: { now }
        )
        await enabledStore.bootstrap(enterImmediately: false)
        enabledStore.audio.playSoftTapHaptic()
        XCTAssertEqual(enabledStore.audio.hapticPlayCount, 1)
    }

    func testSwitchingRoomsStartsXiaojuAndXueqiuEntryWalkAndRespectsEntrance() async throws {
        var utcCal = Calendar(identifier: .gregorian)
        utcCal.timeZone = try XCTUnwrap(TimeZone(secondsFromGMT: 0))
        var noonComps = DateComponents()
        noonComps.calendar = utcCal
        noonComps.timeZone = utcCal.timeZone
        noonComps.year = 2026
        noonComps.month = 11
        noonComps.day = 28
        noonComps.hour = 12
        let baseNoon = try XCTUnwrap(noonComps.date)

        var initial = DiaryGameState.fresh(now: DayClock.epochMs(baseNoon), calendar: utcCal)
        initial.tutorialActive = false
        initial.primaryCat.level = 7 // unlocks bedroom + entrance
        initial.primaryCat.satiety = 85
        var xq = DiaryCatState(id: .xueqiu, now: DayClock.epochMs(baseNoon))
        xq.satiety = 85
        initial.cats[.xueqiu] = xq

        // Pick a deterministic daytime timestamp where Xueqiu's hangout mode is `.follow`.
        var followDate = baseNoon
        for offset in 0..<60 {
            let candidate = baseNoon.addingTimeInterval(Double(offset))
            if DiaryAdoption.xueqiuHangout(initial, visitAt: DayClock.epochMs(candidate)) == .follow {
                followDate = candidate
                break
            }
        }
        initial.updatedAt = DayClock.epochMs(followDate)
        initial.primaryCat.updatedAt = DayClock.epochMs(followDate)
        initial.cats[.xueqiu]?.updatedAt = DayClock.epochMs(followDate)

        let clock = MutableTestClock(followDate)
        let store = DiaryAppStore(
            repository: FlakySaveRepository(initialState: initial),
            adService: MockRewardedAdService(),
            clock: { clock.now },
            calendar: utcCal
        )
        try await bootstrapReady(store)
        XCTAssertEqual(store.xueqiuHangout, .follow)
        XCTAssertTrue(store.isXiaojuInActiveRoom)
        XCTAssertTrue(store.isXueqiuInActiveRoom)

        // Switching to Bedroom: Xiaoju walks in from the left, Xueqiu walks in from the right.
        store.selectRoom(.bedroom)
        XCTAssertEqual(store.activeRoom, .bedroom)
        XCTAssertTrue(store.hasActiveWalk)
        let xiaojuWalk = try XCTUnwrap(store.xiaojuWalk)
        XCTAssertEqual(xiaojuWalk.room, .bedroom)
        XCTAssertLessThan(xiaojuWalk.from.x, xiaojuWalk.to.x)
        XCTAssertFalse(xiaojuWalk.facingLeft)
        XCTAssertLessThanOrEqual(xiaojuWalk.to.x, RoomID.maxXiaojuXWithXueqiu)
        XCTAssertGreaterThanOrEqual(xiaojuWalk.duration, CatWalkMotion.minDuration)
        XCTAssertLessThanOrEqual(xiaojuWalk.duration, CatWalkMotion.maxDuration)

        let xueqiuWalk = try XCTUnwrap(store.xueqiuWalk)
        XCTAssertEqual(xueqiuWalk.room, .bedroom)
        XCTAssertGreaterThan(xueqiuWalk.from.x, xueqiuWalk.to.x)
        XCTAssertTrue(xueqiuWalk.facingLeft)

        // Verify 4-frame walk stepping, interpolation, settlement, and Reduce Motion override.
        let startSnap = store.renderSnapshot(for: .primary, at: followDate)
        XCTAssertTrue(startSnap.isWalking)
        XCTAssertEqual(startSnap.walkFrame, 1)
        XCTAssertEqual(startSnap.spot.x, xiaojuWalk.from.x, accuracy: 0.001)

        let midSnap = store.renderSnapshot(for: .primary, at: followDate.addingTimeInterval(xiaojuWalk.duration * 0.5))
        XCTAssertTrue(midSnap.isWalking)
        XCTAssertEqual(midSnap.spot.x, (xiaojuWalk.from.x + xiaojuWalk.to.x) * 0.5, accuracy: 0.001)
        XCTAssertEqual(store.renderSnapshot(for: .primary, at: followDate.addingTimeInterval(0.14)).walkFrame, 2)
        XCTAssertEqual(store.renderSnapshot(for: .primary, at: followDate.addingTimeInterval(0.27)).walkFrame, 3)
        XCTAssertEqual(store.renderSnapshot(for: .primary, at: followDate.addingTimeInterval(0.40)).walkFrame, 4)

        let reducedSnap = store.renderSnapshot(for: .primary, at: followDate, reduceMotion: true)
        XCTAssertFalse(reducedSnap.isWalking)
        XCTAssertEqual(reducedSnap.spot, xiaojuWalk.to)

        let doneSnap = store.renderSnapshot(for: .primary, at: followDate.addingTimeInterval(xiaojuWalk.duration + 0.05))
        XCTAssertFalse(doneSnap.isWalking)
        XCTAssertEqual(doneSnap.spot, xiaojuWalk.to)

        // Verify all 16 walk sprite asset names resolve to the expected xcassets names.
        for frame in 1...4 {
            XCTAssertEqual(CatHomePose.walkAssetName(frame: frame, stage: .kitten, cat: .primary), "cat_walk_\(frame)")
            XCTAssertEqual(CatHomePose.walkAssetName(frame: frame, stage: .junior, cat: .primary), "cat_junior_walk_\(frame)")
            XCTAssertEqual(CatHomePose.walkAssetName(frame: frame, stage: .adult, cat: .primary), "cat_adult_walk_\(frame)")
            XCTAssertEqual(CatHomePose.walkAssetName(frame: frame, cat: .xueqiu), "cat_xueqiu_walk_\(frame)")
        }

        // Switching to Entrance: Xiaoju walks in, Xueqiu stays behind in Bedroom.
        store.selectRoom(.entrance)
        XCTAssertEqual(store.activeRoom, .entrance)
        XCTAssertTrue(store.isXiaojuInActiveRoom)
        XCTAssertEqual(store.xiaojuWalk?.room, .entrance)
        XCTAssertFalse(store.isXueqiuInActiveRoom)
        XCTAssertEqual(store.xueqiuRoom, .bedroom)
        XCTAssertNil(store.xueqiuWalk)

        // Returning from Entrance to Bedroom where Xueqiu already remained must NOT replay Xueqiu's entry walk.
        store.selectRoom(.bedroom)
        XCTAssertTrue(store.isXueqiuInActiveRoom)
        XCTAssertEqual(store.xiaojuWalk?.room, .bedroom)
        XCTAssertNil(store.xueqiuWalk)

        // Switching to Living Room (a different room) makes both Xiaoju and Xueqiu walk in.
        store.selectRoom(.livingroom)
        XCTAssertEqual(store.xiaojuWalk?.room, .livingroom)
        XCTAssertEqual(store.xueqiuWalk?.room, .livingroom)
    }

    func testSleepingAndHungryXiaojuStaysPutAcrossRoomSwitches() async throws {
        var utcCal = Calendar(identifier: .gregorian)
        utcCal.timeZone = try XCTUnwrap(TimeZone(secondsFromGMT: 0))

        // 1. Nighttime (23:00): Xiaoju sleeps in Bedroom when unlocked and does not teleport into Living Room.
        var nightComps = DateComponents()
        nightComps.calendar = utcCal
        nightComps.timeZone = utcCal.timeZone
        nightComps.year = 2026
        nightComps.month = 11
        nightComps.day = 28
        nightComps.hour = 23
        let night = try XCTUnwrap(nightComps.date)

        var nightState = DiaryGameState.fresh(now: DayClock.epochMs(night), calendar: utcCal)
        nightState.tutorialActive = false
        nightState.primaryCat.level = 5 // unlocks bedroom
        nightState.primaryCat.satiety = 85
        nightState.home.food = [MergeItem(chain: .food, level: 3)]

        let nightStore = DiaryAppStore(
            repository: FlakySaveRepository(initialState: nightState),
            adService: MockRewardedAdService(),
            clock: { night },
            calendar: utcCal
        )
        try await bootstrapReady(nightStore)
        XCTAssertEqual(nightStore.activeRoom, .livingroom)
        XCTAssertFalse(nightStore.isXiaojuInActiveRoom)
        XCTAssertEqual(nightStore.xiaojuRestingRoom, .bedroom)
        XCTAssertEqual(
            nightStore.xiaojuAwayNotice,
            GameStrings.format("home.xiaojuSleepingInRoom", GameStrings.roomName(.bedroom))
        )

        // Feeding in the empty Living Room must not consume food and must tell the player where Xiaoju is.
        nightStore.feedCat(at: 0)
        XCTAssertEqual(nightStore.state.home.food.count, 1)
        XCTAssertEqual(nightStore.notices.toast, nightStore.xiaojuAwayNotice)

        // Switching to Bedroom finds Xiaoju sleeping in place without walking.
        nightStore.selectRoom(.bedroom)
        XCTAssertTrue(nightStore.isXiaojuInActiveRoom)
        XCTAssertNil(nightStore.xiaojuWalk)

        // 2. Daytime hungry Xiaoju stays waiting in Living Room until fed.
        var dayComps = nightComps
        dayComps.hour = 12
        let noon = try XCTUnwrap(dayComps.date)

        var hungryState = DiaryGameState.fresh(now: DayClock.epochMs(noon), calendar: utcCal)
        hungryState.tutorialActive = false
        hungryState.primaryCat.level = 5
        hungryState.primaryCat.satiety = 10 // hungry (< 25)
        hungryState.home.food = [MergeItem(chain: .food, level: 4)]

        let hungryStore = DiaryAppStore(
            repository: FlakySaveRepository(initialState: hungryState),
            adService: MockRewardedAdService(),
            clock: { noon },
            calendar: utcCal
        )
        try await bootstrapReady(hungryStore)
        XCTAssertTrue(hungryStore.isXiaojuInActiveRoom)

        hungryStore.selectRoom(.bedroom)
        XCTAssertFalse(hungryStore.isXiaojuInActiveRoom)
        XCTAssertEqual(hungryStore.xiaojuHungryRoom, .livingroom)
        XCTAssertNil(hungryStore.xiaojuWalk)
        XCTAssertEqual(
            hungryStore.xiaojuAwayNotice,
            GameStrings.format("home.xiaojuHungryInRoom", GameStrings.roomName(.livingroom))
        )

        // Return to Living Room, feed Xiaoju, then switch to Bedroom -> Xiaoju now walks in!
        hungryStore.selectRoom(.livingroom)
        hungryStore.feedCat(at: 0)
        XCTAssertEqual(hungryStore.state.home.food.count, 0)
        XCTAssertTrue(hungryStore.canXiaojuWander)

        hungryStore.selectRoom(.bedroom)
        XCTAssertTrue(hungryStore.isXiaojuInActiveRoom)
        XCTAssertEqual(hungryStore.xiaojuWalk?.room, .bedroom)
    }

    func testInteractingDecoratingAndFurniturePurchaseManageCatWalkCleanly() async throws {
        var utcCal = Calendar(identifier: .gregorian)
        utcCal.timeZone = try XCTUnwrap(TimeZone(secondsFromGMT: 0))
        var noonComps = DateComponents()
        noonComps.calendar = utcCal
        noonComps.timeZone = utcCal.timeZone
        noonComps.year = 2026
        noonComps.month = 11
        noonComps.day = 28
        noonComps.hour = 12
        let noon = try XCTUnwrap(noonComps.date)
        let clock = MutableTestClock(noon)

        var initial = DiaryGameState.fresh(now: DayClock.epochMs(noon), calendar: utcCal)
        initial.tutorialActive = false
        initial.primaryCat.level = 5
        initial.primaryCat.satiety = 85
        initial.home.furnitureOwned = [.windowCushion]
        let bedroomFurn: FurnitureID = .catBed
        let price = try XCTUnwrap(DiaryCatalog.furnitureDef(bedroomFurn)?.price)
        initial.coins = price + 100

        let store = DiaryAppStore(
            repository: FlakySaveRepository(initialState: initial),
            adService: MockRewardedAdService(),
            clock: { clock.now },
            calendar: utcCal
        )
        try await bootstrapReady(store)

        // Petting mid-walk freezes Xiaoju right at the halfway interpolated position.
        store.selectRoom(.bedroom)
        let walk = try XCTUnwrap(store.xiaojuWalk)
        clock.now = noon.addingTimeInterval(walk.duration * 0.5)
        let expectedMid = walk.spot(at: clock.now)
        store.petCat(.primary)
        XCTAssertNil(store.xiaojuWalk)
        XCTAssertEqual(store.xiaojuSpots[.bedroom]?.x ?? -1, expectedMid.x, accuracy: 0.001)
        XCTAssertEqual(store.xiaojuSpots[.bedroom]?.y ?? -1, expectedMid.y, accuracy: 0.001)

        // Entering decorate mode stops an active walk.
        store.selectRoom(.livingroom)
        XCTAssertNotNil(store.xiaojuWalk)
        store.enterDecorateMode()
        XCTAssertNil(store.xiaojuWalk)
        store.exitDecorateMode()

        // Buying furniture belonging to Bedroom switches rooms and walks Xiaoju in.
        store.activeSheet = .shop
        store.buyFurniture(bedroomFurn, quoted: price)
        try await waitUntil { !store.isSaving && store.pendingFurniturePurchases.isEmpty }
        XCTAssertEqual(store.activeRoom, .bedroom)
        XCTAssertEqual(store.xiaojuWalk?.room, .bedroom)
        XCTAssertNil(store.activeSheet)
    }

    func testSleepingAndHungryXueqiuStayPutAcrossRoomSwitchesAndHomeReentry() async throws {
        var utcCal = Calendar(identifier: .gregorian)
        utcCal.timeZone = try XCTUnwrap(TimeZone(secondsFromGMT: 0))

        // 1. Sleeping Xueqiu anchored in her initial room stays put across room switches, Workshop round-trips, and foreground returns.
        var nightComps = DateComponents()
        nightComps.calendar = utcCal
        nightComps.timeZone = utcCal.timeZone
        nightComps.year = 2026
        nightComps.month = 11
        nightComps.day = 28
        nightComps.hour = 23
        let baseNight = try XCTUnwrap(nightComps.date)

        var nightState = DiaryGameState.fresh(now: DayClock.epochMs(baseNight), calendar: utcCal)
        nightState.tutorialActive = false
        nightState.primaryCat.level = 8
        nightState.primaryCat.satiety = 85
        var nightXq = DiaryCatState(id: .xueqiu, now: DayClock.epochMs(baseNight))
        nightXq.satiety = 85
        nightState.cats[.xueqiu] = nightXq

        // 1a. Cold start at night with `.follow` timestamp sleeps with Xiaoju in Bedroom and never moves.
        var followNight = baseNight
        for offset in 0..<60 {
            let candidate = baseNight.addingTimeInterval(Double(offset))
            if DiaryAdoption.xueqiuHangout(nightState, visitAt: DayClock.epochMs(candidate)) == .follow {
                followNight = candidate
                break
            }
        }
        nightState.updatedAt = DayClock.epochMs(followNight)
        nightState.primaryCat.updatedAt = DayClock.epochMs(followNight)
        nightState.cats[.xueqiu]?.updatedAt = DayClock.epochMs(followNight)
        let nightClock = MutableTestClock(followNight)

        let nightStore = DiaryAppStore(
            repository: FlakySaveRepository(initialState: nightState),
            adService: MockRewardedAdService(),
            clock: { nightClock.now },
            calendar: utcCal
        )
        try await bootstrapReady(nightStore)
        XCTAssertEqual(nightStore.xueqiuHangout, .follow)
        XCTAssertEqual(nightStore.xueqiuRoom, .bedroom)

        // Advance time across multiple Workshop & background cycles: sleeping Xueqiu must never teleport rooms.
        for step in 1...6 {
            nightClock.now = followNight.addingTimeInterval(Double(step * 17))
            nightStore.selectRoom(.livingroom)
            XCTAssertEqual(nightStore.xueqiuRoom, .bedroom)
            nightStore.switchScreen(to: .workshop)
            nightStore.switchScreen(to: .home)
            XCTAssertEqual(nightStore.xueqiuRoom, .bedroom)
            nightStore.setForeground(false)
            nightStore.setForeground(true)
            XCTAssertEqual(nightStore.xueqiuRoom, .bedroom)
            XCTAssertNil(nightStore.xueqiuWalk)
        }

        // 1b. Cold start while sleeping or hungry must STILL roll Xueqiu's initial hangout room instead of skipping selection.
        var balconyNight = baseNight
        for offset in 0..<200 {
            let candidate = baseNight.addingTimeInterval(Double(offset))
            if DiaryAdoption.xueqiuHangout(nightState, visitAt: DayClock.epochMs(candidate)) == .room(.balcony) {
                balconyNight = candidate
                break
            }
        }
        var coldBalconyNight = nightState
        coldBalconyNight.updatedAt = DayClock.epochMs(balconyNight)
        coldBalconyNight.primaryCat.updatedAt = DayClock.epochMs(balconyNight)
        coldBalconyNight.cats[.xueqiu]?.updatedAt = DayClock.epochMs(balconyNight)
        let balconyNightClock = MutableTestClock(balconyNight)
        let balconyNightStore = DiaryAppStore(
            repository: FlakySaveRepository(initialState: coldBalconyNight),
            adService: MockRewardedAdService(),
            clock: { balconyNightClock.now },
            calendar: utcCal
        )
        try await bootstrapReady(balconyNightStore)
        XCTAssertEqual(balconyNightStore.xueqiuHangout, .room(.balcony))
        XCTAssertEqual(balconyNightStore.xueqiuRoom, .balcony)
        // Once placed on cold start, subsequent re-entries keep her anchored in Balcony.
        balconyNightClock.now = followNight
        balconyNightStore.switchScreen(to: .workshop)
        balconyNightStore.switchScreen(to: .home)
        XCTAssertEqual(balconyNightStore.xueqiuRoom, .balcony)

        // 2. Hungry Xueqiu stays put in her room across room switches and Home re-entry (both `.follow` and `.room(...)`).
        var dayComps = nightComps
        dayComps.hour = 12
        let noon = try XCTUnwrap(dayComps.date)

        var hungryState = DiaryGameState.fresh(now: DayClock.epochMs(noon), calendar: utcCal)
        hungryState.tutorialActive = false
        hungryState.primaryCat.level = 8
        hungryState.primaryCat.satiety = 90
        var hungryXq = DiaryCatState(id: .xueqiu, now: DayClock.epochMs(noon))
        hungryXq.satiety = 10
        hungryState.cats[.xueqiu] = hungryXq
        hungryState.home.food = [MergeItem(chain: .food, level: 4)]

        // 2a. Follow-mode hungry Xueqiu waits in Living Room while fed Xiaoju walks to Bedroom; feeding frees her to follow.
        var followNoon = noon
        for offset in 0..<60 {
            let candidate = noon.addingTimeInterval(Double(offset))
            if DiaryAdoption.xueqiuHangout(hungryState, visitAt: DayClock.epochMs(candidate)) == .follow {
                followNoon = candidate
                break
            }
        }
        hungryState.updatedAt = DayClock.epochMs(followNoon)
        hungryState.primaryCat.updatedAt = DayClock.epochMs(followNoon)
        hungryState.cats[.xueqiu]?.updatedAt = DayClock.epochMs(followNoon)
        let followClock = MutableTestClock(followNoon)
        let followStore = DiaryAppStore(
            repository: FlakySaveRepository(initialState: hungryState),
            adService: MockRewardedAdService(),
            clock: { followClock.now },
            calendar: utcCal
        )
        try await bootstrapReady(followStore)
        XCTAssertEqual(followStore.xueqiuRoom, .livingroom)
        XCTAssertEqual(followStore.xueqiuHungryRoom, .livingroom)

        for step in 1...4 {
            followClock.now = followNoon.addingTimeInterval(Double(step * 19))
            followStore.selectRoom(.bedroom)
            XCTAssertEqual(followStore.xueqiuRoom, .livingroom)
            XCTAssertNil(followStore.xueqiuWalk)
            followStore.switchScreen(to: .workshop)
            followStore.switchScreen(to: .home)
            XCTAssertEqual(followStore.xueqiuRoom, .livingroom)
            followStore.setForeground(false)
            followStore.setForeground(true)
            XCTAssertEqual(followStore.xueqiuRoom, .livingroom)
        }

        // Feed Xueqiu in Living Room -> now she follows into Bedroom and walks in.
        followStore.selectRoom(.livingroom)
        followStore.feedCat(at: 0, catID: .xueqiu)
        XCTAssertNil(followStore.xueqiuHungryRoom)
        followStore.selectRoom(.bedroom)
        XCTAssertEqual(followStore.xueqiuRoom, .bedroom)
        XCTAssertEqual(followStore.xueqiuWalk?.room, .bedroom)

        // 2b. Room-mode Xueqiu that becomes hungry in Bedroom stays in Bedroom across Workshop/background re-entry.
        var roomState = hungryState
        roomState.cats[.xueqiu]?.satiety = 90
        var roomBedroomNoon = noon
        for offset in 0..<200 {
            let candidate = noon.addingTimeInterval(Double(offset))
            if DiaryAdoption.xueqiuHangout(roomState, visitAt: DayClock.epochMs(candidate)) == .room(.bedroom) {
                roomBedroomNoon = candidate
                break
            }
        }
        roomState.updatedAt = DayClock.epochMs(roomBedroomNoon)
        roomState.primaryCat.updatedAt = DayClock.epochMs(roomBedroomNoon)
        roomState.cats[.xueqiu]?.updatedAt = DayClock.epochMs(roomBedroomNoon)
        let roomClock = MutableTestClock(roomBedroomNoon)
        let roomStore = DiaryAppStore(
            repository: FlakySaveRepository(initialState: roomState),
            adService: MockRewardedAdService(),
            clock: { roomClock.now },
            calendar: utcCal
        )
        try await bootstrapReady(roomStore)
        XCTAssertEqual(roomStore.xueqiuHangout, .room(.bedroom))
        XCTAssertEqual(roomStore.xueqiuRoom, .bedroom)

        // When night falls on room-mode Xueqiu in Bedroom, she remains in Bedroom even after Workshop/foreground round-trips.
        var sameDayNight = dayComps
        sameDayNight.hour = 23
        let nightLater = try XCTUnwrap(sameDayNight.date)
        roomClock.now = nightLater
        roomStore.selectRoom(.livingroom)
        XCTAssertEqual(roomStore.xueqiuRoom, .bedroom)
        roomStore.switchScreen(to: .workshop)
        roomStore.switchScreen(to: .home)
        XCTAssertEqual(roomStore.xueqiuRoom, .bedroom)
        roomStore.setForeground(false)
        roomStore.setForeground(true)
        XCTAssertEqual(roomStore.xueqiuRoom, .bedroom)

        // 2c. Cold start during daytime while hungry with a `.room(.balcony)` timestamp still rolls Balcony and stays anchored there.
        var coldHungryBalcony = hungryState
        var balconyNoon = noon
        for offset in 0..<200 {
            let candidate = noon.addingTimeInterval(Double(offset))
            if DiaryAdoption.xueqiuHangout(coldHungryBalcony, visitAt: DayClock.epochMs(candidate)) == .room(.balcony) {
                balconyNoon = candidate
                break
            }
        }
        coldHungryBalcony.updatedAt = DayClock.epochMs(balconyNoon)
        coldHungryBalcony.primaryCat.updatedAt = DayClock.epochMs(balconyNoon)
        coldHungryBalcony.cats[.xueqiu]?.updatedAt = DayClock.epochMs(balconyNoon)
        let balconyHungryClock = MutableTestClock(balconyNoon)
        let balconyHungryStore = DiaryAppStore(
            repository: FlakySaveRepository(initialState: coldHungryBalcony),
            adService: MockRewardedAdService(),
            clock: { balconyHungryClock.now },
            calendar: utcCal
        )
        try await bootstrapReady(balconyHungryStore)
        XCTAssertEqual(balconyHungryStore.xueqiuHangout, .room(.balcony))
        XCTAssertEqual(balconyHungryStore.xueqiuRoom, .balcony)
        balconyHungryClock.now = followNoon
        balconyHungryStore.switchScreen(to: .workshop)
        balconyHungryStore.switchScreen(to: .home)
        XCTAssertEqual(balconyHungryStore.xueqiuRoom, .balcony)
    }

    func testReduceMotionPetDoesNotJumpCatPosition() async throws {
        var utcCal = Calendar(identifier: .gregorian)
        utcCal.timeZone = try XCTUnwrap(TimeZone(secondsFromGMT: 0))
        var noonComps = DateComponents()
        noonComps.calendar = utcCal
        noonComps.timeZone = utcCal.timeZone
        noonComps.year = 2026
        noonComps.month = 11
        noonComps.day = 28
        noonComps.hour = 12
        let noon = try XCTUnwrap(noonComps.date)
        let clock = MutableTestClock(noon)

        var initial = DiaryGameState.fresh(now: DayClock.epochMs(noon), calendar: utcCal)
        initial.tutorialActive = false
        initial.primaryCat.level = 5
        initial.primaryCat.satiety = 85

        let store = DiaryAppStore(
            repository: FlakySaveRepository(initialState: initial),
            adService: MockRewardedAdService(),
            clock: { clock.now },
            calendar: utcCal
        )
        try await bootstrapReady(store)

        // Case A: Reduce Motion enabled before room switch settles immediately and stays put on tap.
        store.setReduceMotion(true)
        store.selectRoom(.bedroom)
        XCTAssertNil(store.xiaojuWalk)
        let visualBeforePet = store.renderSnapshot(for: .primary, at: clock.now, reduceMotion: true).spot
        clock.now = noon.addingTimeInterval(0.1)
        store.petCat(.primary)
        let visualAfterPet = store.renderSnapshot(for: .primary, at: clock.now, reduceMotion: true).spot
        XCTAssertEqual(visualAfterPet.x, visualBeforePet.x, accuracy: 0.0001)
        XCTAssertEqual(visualAfterPet.y, visualBeforePet.y, accuracy: 0.0001)

        // Case B: Reduce Motion toggled on mid-walk snaps to destination and petting does not jump backward.
        store.setReduceMotion(false)
        store.selectRoom(.livingroom)
        let walk = try XCTUnwrap(store.xiaojuWalk)
        clock.now = clock.now.addingTimeInterval(0.1)
        store.setReduceMotion(true)
        XCTAssertNil(store.xiaojuWalk)
        XCTAssertEqual(store.xiaojuSpots[.livingroom], walk.to)
        store.petCat(.primary)
        XCTAssertEqual(store.xiaojuSpots[.livingroom], walk.to)
    }

    func testRetappingEntranceChecksStrayArrivalWithoutRestartingWalk() async throws {
        var utcCal = Calendar(identifier: .gregorian)
        utcCal.timeZone = try XCTUnwrap(TimeZone(secondsFromGMT: 0))
        let baseDate = Date(timeIntervalSince1970: 1_760_000_000)
        let clock = MutableTestClock(baseDate)

        var initial = DiaryGameState.fresh(now: DayClock.epochMs(baseDate), calendar: utcCal)
        initial.tutorialActive = false
        initial.primaryCat.level = 7
        initial.primaryCat.satiety = 90
        initial.home.food = [MergeItem(chain: .food, level: 4)]

        let store = DiaryAppStore(
            repository: FlakySaveRepository(initialState: initial),
            adService: MockRewardedAdService(),
            clock: { clock.now },
            calendar: utcCal
        )
        try await bootstrapReady(store)

        // Enter Entrance -> stray peeks (trust 0), meet once -> stray leaves.
        store.selectRoom(.entrance)
        XCTAssertTrue(store.isStrayPresentAtEntrance)
        store.meetStray()
        XCTAssertFalse(store.isStrayPresentAtEntrance)

        // Stay on Entrance, pack food, settle walk, advance 6h, and tap Entrance tab again -> stray returns!
        store.stopWalk(for: .primary)
        store.packBasket(source: .food, index: 0)
        clock.now = clock.now.addingTimeInterval(6 * 3600)
        store.selectRoom(.entrance)
        XCTAssertTrue(store.isStrayPresentAtEntrance)
        XCTAssertNil(store.xiaojuWalk)
    }

    func testNaturalOutingReturnPlaysXiaojuEntryWalk() async throws {
        var utcCal = Calendar(identifier: .gregorian)
        utcCal.timeZone = try XCTUnwrap(TimeZone(secondsFromGMT: 0))
        var noonComps = DateComponents()
        noonComps.calendar = utcCal
        noonComps.timeZone = utcCal.timeZone
        noonComps.year = 2026
        noonComps.month = 11
        noonComps.day = 28
        noonComps.hour = 12
        let noon = try XCTUnwrap(noonComps.date)
        let clock = MutableTestClock(noon)

        let departMs = DayClock.epochMs(noon.addingTimeInterval(-600))
        let returnMs = DayClock.epochMs(noon.addingTimeInterval(600))
        var initial = DiaryGameState.fresh(now: DayClock.epochMs(noon), calendar: utcCal)
        initial.tutorialActive = false
        initial.primaryCat.level = 7
        initial.primaryCat.satiety = 90
        initial.home.outing = OutingState(departAt: departMs, returnAt: returnMs, packedItem: nil, spot: .garden)

        let store = DiaryAppStore(
            repository: FlakySaveRepository(initialState: initial),
            adService: MockRewardedAdService(),
            clock: { clock.now },
            calendar: utcCal
        )
        try await bootstrapReady(store)
        XCTAssertTrue(store.isXiaojuOut)
        XCTAssertFalse(store.isXiaojuInActiveRoom)

        // Advance past `returnAt` and tick Home presence -> Xiaoju settles return AND walks back into the room!
        clock.now = noon.addingTimeInterval(660)
        store.tickHomePresence()
        XCTAssertNil(store.state.home.outing)
        XCTAssertFalse(store.isXiaojuOut)
        XCTAssertTrue(store.isXiaojuInActiveRoom)
        XCTAssertEqual(store.xiaojuWalk?.room, .livingroom)

        // Petting Xueqiu right as Xiaoju's outing ends also settles the outing AND plays Xiaoju's entry walk.
        var multiInitial = initial
        var xq = DiaryCatState(id: .xueqiu, now: DayClock.epochMs(noon))
        xq.satiety = 90
        multiInitial.cats[.xueqiu] = xq
        var followNoon = noon
        for offset in 0..<60 {
            let candidate = noon.addingTimeInterval(Double(offset))
            if DiaryAdoption.xueqiuHangout(multiInitial, visitAt: DayClock.epochMs(candidate)) == .follow {
                followNoon = candidate
                break
            }
        }
        multiInitial.updatedAt = DayClock.epochMs(followNoon)
        multiInitial.primaryCat.updatedAt = DayClock.epochMs(followNoon)
        multiInitial.cats[.xueqiu]?.updatedAt = DayClock.epochMs(followNoon)
        multiInitial.home.outing = OutingState(
            departAt: DayClock.epochMs(followNoon.addingTimeInterval(-600)),
            returnAt: DayClock.epochMs(followNoon.addingTimeInterval(600)),
            packedItem: nil,
            spot: .garden
        )
        let multiClock = MutableTestClock(followNoon)
        let multiStore = DiaryAppStore(
            repository: FlakySaveRepository(initialState: multiInitial),
            adService: MockRewardedAdService(),
            clock: { multiClock.now },
            calendar: utcCal
        )
        try await bootstrapReady(multiStore)
        XCTAssertTrue(multiStore.isXiaojuOut)
        XCTAssertTrue(multiStore.isXueqiuInActiveRoom)

        multiClock.now = followNoon.addingTimeInterval(660)
        multiStore.petCat(.xueqiu)
        XCTAssertEqual(multiStore.state.cats[.xueqiu]?.petCount, 1)
        XCTAssertNil(multiStore.state.home.outing)
        XCTAssertTrue(multiStore.isXiaojuInActiveRoom)
        XCTAssertEqual(multiStore.xiaojuWalk?.room, .livingroom)
    }

    func testAdMobReleaseConfigurationPrivacyOptionsAndCopyMatchRewardedAdLaunch() async throws {
        // 1. AdMobConfiguration resolution: Debug always forces official Google test unit ID;
        //    Release reads Info.plist IDs and gracefully disables if GADApplicationIdentifier is missing/malformed.
        let prodPlist: [String: Any] = [
            AdMobConfiguration.appIDInfoKey: "ca-app-pub-1234567890123456~1111111111",
            AdMobConfiguration.materialUnitIDInfoKey: "ca-app-pub-1234567890123456/2222222222",
            AdMobConfiguration.wageUnitIDInfoKey: "ca-app-pub-1234567890123456/3333333333",
        ]
        let debugResolved = AdMobConfiguration.resolve(infoDictionary: prodPlist, isDebugBuild: true)
        XCTAssertTrue(debugResolved.isConfigured)
        XCTAssertTrue(debugResolved.isUsingTestIDs)
        XCTAssertEqual(debugResolved.unitID(for: .material), AdMobConfiguration.officialTestRewardedUnitID)
        XCTAssertEqual(debugResolved.unitID(for: .wage), AdMobConfiguration.officialTestRewardedUnitID)

        let releaseResolved = AdMobConfiguration.resolve(infoDictionary: prodPlist, isDebugBuild: false)
        XCTAssertTrue(releaseResolved.isConfigured)
        XCTAssertFalse(releaseResolved.isUsingTestIDs)
        XCTAssertEqual(releaseResolved.unitID(for: .material), "ca-app-pub-1234567890123456/2222222222")
        XCTAssertEqual(releaseResolved.unitID(for: .wage), "ca-app-pub-1234567890123456/3333333333")

        let invalidResolved = AdMobConfiguration.resolve(
            infoDictionary: [AdMobConfiguration.appIDInfoKey: "not-a-valid-id"],
            isDebugBuild: false
        )
        XCTAssertFalse(invalidResolved.isConfigured)
        XCTAssertNil(invalidResolved.unitID(for: .material))
        XCTAssertNil(invalidResolved.unitID(for: .wage))

        // 2. Release build defaults: enabled + AdMobRewardedAdService when configured; disabled when misconfigured.
        XCTAssertTrue(DiaryAppStore.defaultAdsEnabled(isDebugBuild: false, adConfiguration: releaseResolved))
        XCTAssertFalse(DiaryAppStore.defaultAdsEnabled(isDebugBuild: false, adConfiguration: invalidResolved))
        XCTAssertTrue(DiaryAppStore.makeDefaultAdService(isDebugBuild: false, isUnitTestHost: false, launchArguments: [], adConfiguration: releaseResolved) is AdMobRewardedAdService)
        XCTAssertTrue(DiaryAppStore.makeDefaultAdService(isDebugBuild: false, isUnitTestHost: false, launchArguments: [], adConfiguration: invalidResolved) is DisabledRewardedAdService)
        let loadTime = Date(timeIntervalSince1970: 1_760_000_000)
        XCTAssertFalse(AdMobRewardedAdService.isCachedAdExpired(loadedAt: loadTime, now: loadTime.addingTimeInterval(49 * 60)))
        XCTAssertTrue(AdMobRewardedAdService.isCachedAdExpired(loadedAt: loadTime, now: loadTime.addingTimeInterval(50 * 60)))

        // 3. Bundle Info.plist ships valid production AdMob IDs, Google SKAdNetwork IDs, 1.2.0 (76), and trilingual ATT description.
        let bundleInfo = try XCTUnwrap(Bundle.main.infoDictionary)
        XCTAssertEqual(bundleInfo["CFBundleShortVersionString"] as? String, "1.2.0")
        XCTAssertEqual(bundleInfo["CFBundleVersion"] as? String, "76")
        XCTAssertTrue(
            AdMobRewardedAdService.hasTrackingUsageDescription(in: bundleInfo),
            "Info.plist must include a non-empty NSUserTrackingUsageDescription for ATT"
        )
        for lang in ["zh-Hans", "zh-Hant", "en"] {
            let lprojPath = try XCTUnwrap(Bundle.main.path(forResource: lang, ofType: "lproj"), "Missing \(lang).lproj")
            let lprojBundle = try XCTUnwrap(Bundle(path: lprojPath))
            let localizedATT = lprojBundle.localizedString(forKey: "NSUserTrackingUsageDescription", value: "", table: "InfoPlist")
            XCTAssertFalse(
                localizedATT.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
                "Expected non-empty localized NSUserTrackingUsageDescription in \(lang).lproj/InfoPlist.strings"
            )
        }
        XCTAssertTrue(
            AdMobRewardedAdService.shouldRequestTrackingAuthorization(
                status: .notDetermined,
                applicationState: .active,
                hasUsageDescription: true
            )
        )
        XCTAssertFalse(
            AdMobRewardedAdService.shouldRequestTrackingAuthorization(
                status: .notDetermined,
                applicationState: .background,
                hasUsageDescription: true
            )
        )
        XCTAssertFalse(
            AdMobRewardedAdService.shouldRequestTrackingAuthorization(
                status: .denied,
                applicationState: .active,
                hasUsageDescription: true
            )
        )
        XCTAssertFalse(
            AdMobRewardedAdService.shouldRequestTrackingAuthorization(
                status: .notDetermined,
                applicationState: .active,
                hasUsageDescription: false
            )
        )
        let bundledAdConfig = AdMobConfiguration.resolve(infoDictionary: bundleInfo, isDebugBuild: false)
        XCTAssertTrue(bundledAdConfig.isConfigured)
        XCTAssertFalse(bundledAdConfig.isUsingTestIDs, "Release Info.plist must ship production AdMob App/Unit IDs, not Google test IDs")
        XCTAssertEqual(bundledAdConfig.appID, "ca-app-pub-8414435891336795~9817881239")
        XCTAssertEqual(bundledAdConfig.unitID(for: .material), "ca-app-pub-8414435891336795/9874343676")
        XCTAssertEqual(bundledAdConfig.unitID(for: .wage), "ca-app-pub-8414435891336795/3603826679")
        XCTAssertNotEqual(bundledAdConfig.unitID(for: .material), bundledAdConfig.unitID(for: .wage))
        let skItems = try XCTUnwrap(bundleInfo["SKAdNetworkItems"] as? [[String: String]])
        let skIDs = Set(skItems.compactMap { $0["SKAdNetworkIdentifier"] })
        XCTAssertEqual(skItems.count, 50, "Info.plist should include the full 50-entry Google AdMob SKAdNetwork list")
        XCTAssertEqual(skIDs.count, 50, "SKAdNetworkItems must not contain duplicates")
        XCTAssertTrue(skIDs.contains("cstr6suwn9.skadnetwork"))
        XCTAssertTrue(skIDs.contains("3qcr597p9d.skadnetwork"))
        XCTAssertEqual(AppRelease.recent.first?.build, 76)
        XCTAssertEqual(AppRelease.recent.first?.version, "1.2.0")

        // 4. Disabled ad mode still cleanly suppresses both material & wage offers.
        let disabledAdService = DisabledRewardedAdService()
        XCTAssertFalse(disabledAdService.isReady(slot: .material))
        XCTAssertFalse(disabledAdService.isReady(slot: .wage))
        let disabledPlayResult = await disabledAdService.play(slot: .material)
        XCTAssertEqual(disabledPlayResult, .failed)

        var utcCal = Calendar(identifier: .gregorian)
        utcCal.timeZone = try XCTUnwrap(TimeZone(secondsFromGMT: 0))
        let noon = Date(timeIntervalSince1970: 1_760_011_200)
        let nowMs = DayClock.epochMs(noon)

        let item = MergeItem(chain: .cloth, level: 3)
        let order = CustomerOrder(id: "zero_ad_ord", customer: .grandma, items: [item], wage: 35)
        var initial = DiaryGameState.fresh(now: nowMs, calendar: utcCal)
        initial.tutorialActive = false
        initial.energy.current = 0
        initial.energy.updatedAt = nowMs
        initial.orders.completedTotal = 4
        initial.orders.active = [order]
        initial.board.cells[0] = item

        let store = DiaryAppStore(
            repository: FlakySaveRepository(initialState: initial),
            adService: disabledAdService,
            clock: { noon },
            calendar: utcCal,
            adsEnabled: false
        )
        try await bootstrapReady(store)
        XCTAssertFalse(store.adsEnabled)

        store.switchScreen(to: .workshop)
        store.tapGenerator(.cloth)
        XCTAssertNil(store.activeAdOffer)
        XCTAssertEqual(store.notices.toast, GameStrings.text("workshop.noEnergyNotice"))

        store.deliverOrder(order.id)
        try await waitUntil { !store.isSaving && store.pendingOrderDeliveries.isEmpty }
        XCTAssertEqual(store.state.coins, 35)
        XCTAssertNil(store.activeAdOffer)
        XCTAssertNil(store.state.ads.lastOfferAt)

        // 5. UMP Privacy Options requirement propagates live to DiaryAppStore and updates toast on invoke.
        let mockAd = MockRewardedAdService()
        let privacyStore = DiaryAppStore(
            repository: FlakySaveRepository(initialState: initial),
            adService: mockAd,
            clock: { noon },
            calendar: utcCal
        )
        try await bootstrapReady(privacyStore)
        XCTAssertFalse(privacyStore.isAdPrivacyOptionsRequired)
        mockAd.mockPrivacyOptionsRequired = true
        XCTAssertTrue(privacyStore.isAdPrivacyOptionsRequired)
        await privacyStore.openAdPrivacyOptions()
        XCTAssertEqual(privacyStore.notices.toast, GameStrings.text("settings.adPrivacyUpdated"))
        mockAd.mockPrivacyOptionsRequired = false
        XCTAssertFalse(privacyStore.isAdPrivacyOptionsRequired)
        privacyStore.notices.dismiss()
        await privacyStore.openAdPrivacyOptions()
        XCTAssertEqual(privacyStore.notices.toast, GameStrings.text("settings.adPrivacyUnavailable"))

        // 6. Trilingual privacy, audio, and release 74 copy accurately match AdMob rewarded ad launch with no beta leftovers.
        for table in [GameStrings.chinese, GameStrings.traditionalChinese, GameStrings.english] {
            let p2 = try XCTUnwrap(table["privacy.p2"]).lowercased()
            XCTAssertTrue(p2.contains("admob"), "Privacy summary must disclose Google AdMob")
            XCTAssertFalse(p2.contains("测试版"))
            XCTAssertFalse(p2.contains("測試版"))
            XCTAssertFalse(p2.contains("beta"))
            XCTAssertFalse(p2.contains("模拟"))
            XCTAssertFalse(p2.contains("模擬"))
            XCTAssertFalse(p2.contains("simulation"))

            let soundHint = try XCTUnwrap(table["audio.systemHint"]).lowercased()
            XCTAssertTrue(
                soundHint.contains("激励") || soundHint.contains("激勵") || soundHint.contains("rewarded"),
                "Audio hint must explain pausing during optional rewarded video ads"
            )
            XCTAssertNotNil(table["settings.row.adPrivacy"])
            XCTAssertNotNil(table["ad.saveFailedGuard"])
            XCTAssertNotNil(table["order.rerollCount"])
            XCTAssertNotNil(table["order.rerollExhausted"])
            XCTAssertNotNil(table["order.rerolledNotice"])
            XCTAssertNotNil(table["order.rerollBusy"])
            XCTAssertNotNil(table["release.75.title"])
            XCTAssertNotNil(table["release.75.body"])
        }
    }

    func testOrderRerollFeedbackQuickDeliverAndOffscreenRoomWalk() async throws {
        var utcCal = Calendar(identifier: .gregorian)
        utcCal.timeZone = try XCTUnwrap(TimeZone(secondsFromGMT: 0))
        var noonComps = DateComponents(year: 2026, month: 12, day: 3, hour: 12)
        noonComps.calendar = utcCal
        noonComps.timeZone = utcCal.timeZone
        let noon = try XCTUnwrap(noonComps.date)
        let nowMs = DayClock.epochMs(noon)
        let clock = MutableTestClock(noon)

        let cloth3 = MergeItem(chain: .cloth, level: 3)
        let food4 = MergeItem(chain: .food, level: 4)
        let readyOrder = CustomerOrder(id: "o_ready", customer: .ajian, items: [cloth3], wage: 30)
        let incompleteOrder = CustomerOrder(id: "o_need", customer: .petshop, items: [food4], wage: 55)

        var initial = DiaryGameState.fresh(now: nowMs, calendar: utcCal)
        initial.tutorialActive = false
        initial.primaryCat.level = 5
        initial.primaryCat.satiety = 90
        initial.orders.active = [readyOrder, incompleteOrder]
        initial.board.cells[0] = cloth3
        for photo in DiaryCatalog.catPhotos(for: .primary) {
            if case .daily = photo.trigger {
                initial.addPhoto(photo.id, now: nowMs)
            }
        }

        let store = DiaryAppStore(
            repository: FlakySaveRepository(initialState: initial),
            adService: MockRewardedAdService(),
            clock: { clock.now },
            calendar: utcCal
        )
        try await bootstrapReady(store)

        // 1. Bug #3: Switching to Bedroom starts Xiaoju walking cleanly in from off-screen left edge (< 0).
        store.selectRoom(.bedroom)
        let walk = try XCTUnwrap(store.xiaojuWalk)
        XCTAssertEqual(walk.room, .bedroom)
        XCTAssertLessThan(walk.from.x, 0, "Room switch walk must enter visibly from off-screen left edge")
        XCTAssertGreaterThan(walk.to.x, 0.25)
        XCTAssertFalse(walk.facingLeft)
        XCTAssertGreaterThanOrEqual(walk.duration, CatWalkMotion.minDuration)
        XCTAssertTrue(store.hasActiveCatAnimation)

        // 2. Bug #2: Quick-deliver lookup finds the deliverable order matching the selected board item.
        XCTAssertEqual(store.deliverableOrder(usingItem: cloth3)?.id, "o_ready")
        XCTAssertNil(store.deliverableOrder(usingItem: food4))

        // 3. Bug #1: Free reroll returns true + notice on first use, returns false + exhausted notice on second use,
        //    and refreshes cleanly across midnight via refreshDayIfNeeded().
        store.activeSheet = .orderDetail(incompleteOrder)
        XCTAssertTrue(store.rerollOrder(incompleteOrder.id))
        XCTAssertNil(store.activeSheet)
        XCTAssertEqual(store.state.orders.rerollsUsedToday, 1)
        XCTAssertNotNil(store.notices.toast)

        let secondOrder = try XCTUnwrap(store.state.orders.active.last)
        store.notices.dismiss()
        XCTAssertFalse(store.rerollOrder(secondOrder.id))
        XCTAssertEqual(store.notices.toast, GameStrings.text("order.rerollUsed"))

        // Advance past midnight -> reroll resets automatically without requiring another action first.
        clock.now = noon.addingTimeInterval(24 * 60 * 60)
        store.notices.dismiss()
        XCTAssertTrue(store.rerollOrder(secondOrder.id))
        XCTAssertEqual(store.state.orders.rerollsUsedToday, 1)
    }

    func testCustomCatNamingPersonalizesTrilingualCopyAvoidsSwapDoubleReplaceAndPersists() async throws {
        // 1. Single-pass token replacement prevents double replacement when swapping Xiaoju <-> Xueqiu names.
        let swapped = GameStrings.applyCustomCatNames(
            "家里从小橘一只猫，变成了小橘和雪球一起等你回家。",
            xiaoju: "雪球",
            xueqiu: "小橘",
            defaultXiaoju: "小橘",
            defaultXueqiu: "雪球"
        )
        XCTAssertEqual(swapped, "家里从雪球一只猫，变成了雪球和小橘一起等你回家。")

        // 2. Store rename persists, updates trilingual strings, preserves release notes, and clears on reset.
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: dir) }
        var utcCal = Calendar(identifier: .gregorian)
        utcCal.timeZone = try XCTUnwrap(TimeZone(secondsFromGMT: 0))
        let baseDate = Date(timeIntervalSince1970: 1_760_000_000)
        let nowMs = DayClock.epochMs(baseDate)
        let clock = MutableTestClock(baseDate)

        var initial = DiaryGameState.fresh(now: nowMs, calendar: utcCal)
        initial.tutorialActive = false
        initial.settings.language = .simplifiedChinese
        initial.cats[.xueqiu] = DiaryCatState(id: .xueqiu, now: nowMs)
        let diskRepo = DiarySaveRepository(directory: dir)
        try await diskRepo.save(initial, now: baseDate)

        let store = DiaryAppStore(
            repository: diskRepo,
            adService: MockRewardedAdService(),
            clock: { clock.now },
            calendar: utcCal
        )
        try await bootstrapReady(store)
        defer {
            GameLocalization.shared.customCatNames = [:]
            GameLocalization.shared.language = .simplifiedChinese
        }

        XCTAssertEqual(GameStrings.catName(.xiaoju), "小橘")
        XCTAssertEqual(GameStrings.catName(.xueqiu), "雪球")

        XCTAssertTrue(store.renameCat(.xiaoju, to: "焦糖"))
        XCTAssertTrue(store.renameCat(.xueqiu, to: "糯米"))
        try await waitUntil { !store.isSaving }

        XCTAssertEqual(store.displayName(for: .xiaoju), "焦糖")
        XCTAssertEqual(store.displayName(for: .xueqiu), "糯米")
        XCTAssertEqual(GameStrings.text("diary.title"), "焦糖的日记")
        XCTAssertEqual(GameStrings.text("report.titleDuo"), "《焦糖与糯米的小家月报》")
        XCTAssertTrue(GameStrings.customerStoryText(customer: .petshop, index: 3).contains("焦糖和糯米"))
        XCTAssertTrue(GameStrings.text("release.73.body").contains("小橘与雪球"), "Historical release notes must stay untouched")

        // Switch language to English and Traditional Chinese — custom names carry over cleanly.
        store.updateLanguage(.english)
        XCTAssertEqual(GameStrings.catName(.xiaoju), "焦糖")
        XCTAssertEqual(GameStrings.text("report.titleSolo"), "焦糖's Monthly Gazette")
        XCTAssertEqual(GameStrings.defaultCatName(.xiaoju), "Marmalade")

        store.updateLanguage(.traditionalChinese)
        XCTAssertEqual(GameStrings.text("diary.title"), "焦糖的日記")
        XCTAssertEqual(GameStrings.defaultCatName(.xueqiu), "雪球")

        // Cold reload restores custom names into GameLocalization automatically.
        try await waitUntil { !store.isSaving }
        let reloadedStore = DiaryAppStore(
            repository: DiarySaveRepository(directory: dir),
            adService: MockRewardedAdService(),
            clock: { clock.now.addingTimeInterval(60) },
            calendar: utcCal
        )
        try await bootstrapReady(reloadedStore)
        XCTAssertEqual(reloadedStore.displayName(for: .xiaoju), "焦糖")
        XCTAssertEqual(reloadedStore.displayName(for: .xueqiu), "糯米")
        XCTAssertEqual(GameStrings.catName(.xiaoju), "焦糖")

        // Resetting default name on Xiaoju restores localized default while keeping Xueqiu's name.
        XCTAssertTrue(reloadedStore.renameCat(.xiaoju, to: "   "))
        XCTAssertNil(reloadedStore.state.primaryCat.customName)
        XCTAssertEqual(GameStrings.catName(.xiaoju), "小橘")
        XCTAssertEqual(GameStrings.catName(.xueqiu), "糯米")

        // Resetting progress clears custom names back to defaults.
        reloadedStore.resetProgress()
        XCTAssertEqual(GameLocalization.shared.customCatNames, [:])
        XCTAssertEqual(reloadedStore.displayName(for: .xiaoju), "小橘")
    }

    func testCustomCatNamePercentSpecifiersStayLiteralAndSaveFailureDoesNotShowSuccessNotice() async throws {
        var utcCal = Calendar(identifier: .gregorian)
        utcCal.timeZone = try XCTUnwrap(TimeZone(secondsFromGMT: 0))
        let baseDate = Date(timeIntervalSince1970: 1_760_000_000)
        let nowMs = DayClock.epochMs(baseDate)
        let clock = MutableTestClock(baseDate)

        var initial = DiaryGameState.fresh(now: nowMs, calendar: utcCal)
        initial.tutorialActive = false
        initial.settings.language = .simplifiedChinese
        initial.cats[.xueqiu] = DiaryCatState(id: .xueqiu, now: nowMs)

        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: dir) }
        let diskBacking = DiarySaveRepository(directory: dir)
        try await diskBacking.save(initial, now: baseDate)
        let flakyRepo = GatedDiskSaveRepository(backing: diskBacking)
        let store = DiaryAppStore(
            repository: flakyRepo,
            adService: MockRewardedAdService(),
            clock: { clock.now },
            calendar: utcCal,
            saveRetryDelays: [.seconds(60)]
        )
        try await bootstrapReady(store)
        defer {
            GameLocalization.shared.customCatNames = [:]
            GameLocalization.shared.language = .simplifiedChinese
        }

        // P2: When disk persistence fails, saveCatRename returns false and MUST NOT emit a success notice.
        await flakyRepo.setFailuresRemaining(1)
        store.notices.dismiss()
        let firstAttempt = await store.saveCatRename(.xiaoju, to: "100%@%d%s")
        XCTAssertFalse(firstAttempt)
        XCTAssertNotNil(store.saveError)
        XCTAssertNil(store.notices.toast, "Failed disk save must not display a rename success toast")

        // Retrying once disk is healthy succeeds and emits the persisted success toast.
        let retryAttempt = await store.saveCatRename(.xiaoju, to: "100%@%d%s")
        XCTAssertTrue(retryAttempt)
        XCTAssertNil(store.saveError)
        XCTAssertEqual(store.notices.toast, GameStrings.format("catRename.savedNotice", "100%@%d%s"))

        // P1: Percent format specifiers inside custom names must NEVER be interpreted by String(format:),
        //     and `%@` arguments (such as defaultCatName) must not be rewritten.
        let secondSaved = await store.saveCatRename(.xueqiu, to: "50%雪球")
        XCTAssertTrue(secondSaved)
        XCTAssertEqual(GameStrings.text("diary.title"), "100%@%d%s的日记")
        XCTAssertEqual(GameStrings.format("diary.daysTogether", 7), "和100%@%d%s在一起的第 7 天")
        XCTAssertEqual(GameStrings.format("shop.boughtNotice", "猫爬架"), "买下了猫爬架，100%@%d%s立刻去试用了！")
        XCTAssertEqual(GameStrings.format("catRename.defaultLabel", GameStrings.defaultCatName(.xiaoju)), "默认名字：小橘")
        XCTAssertEqual(
            GameStrings.format("festival.card.christmas.duo", 12),
            "和你在一起的第 12 天。家里从100%@%d%s一只猫，变成了100%@%d%s和50%雪球一起等你回家。谢谢你给了我们这么暖的家。"
        )
    }

    func testCatRenamePersistenceIsIsolatedFromConcurrentSavesResetAndPreservesInFlightDraftEdits() async throws {
        var utcCal = Calendar(identifier: .gregorian)
        utcCal.timeZone = try XCTUnwrap(TimeZone(secondsFromGMT: 0))
        let baseDate = Date(timeIntervalSince1970: 1_760_000_000)
        let nowMs = DayClock.epochMs(baseDate)
        let clock = MutableTestClock(baseDate)

        var initial = DiaryGameState.fresh(now: nowMs, calendar: utcCal)
        initial.tutorialActive = false
        initial.settings.language = .simplifiedChinese

        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: dir) }
        let diskBacking = DiarySaveRepository(directory: dir)
        try await diskBacking.save(initial, now: baseDate)
        let flakyRepo = GatedDiskSaveRepository(backing: diskBacking)
        let store = DiaryAppStore(
            repository: flakyRepo,
            adService: MockRewardedAdService(),
            clock: { clock.now },
            calendar: utcCal,
            saveRetryDelays: [.seconds(60)]
        )
        try await bootstrapReady(store)
        defer {
            GameLocalization.shared.customCatNames = [:]
            GameLocalization.shared.language = .simplifiedChinese
        }

        // Case 1a (P2): Rename persists on save #1, while a concurrent follow-up save (#2 from petCat) fails.
        // `saveCatRename` must still resolve `true` and emit the rename notice because the rename itself hit disk.
        await flakyRepo.setPaused(true)
        store.notices.dismiss()
        let renameTask = Task { @MainActor in
            await store.saveCatRename(.xiaoju, to: "焦糖")
        }
        try await waitUntil { await flakyRepo.inFlightSaves == 1 }
        // Queue a follow-up unrelated save while save #1 is in flight.
        store.petCat(.primary)
        // Release save #1 (contains "焦糖") while keeping save #2 paused.
        await flakyRepo.releaseWaitingAndStayPaused()
        let renameSucceeded = await renameTask.value
        XCTAssertTrue(renameSucceeded, "Persisted rename must report true even if a follow-up unrelated save fails")
        XCTAssertFalse(store.hasUnpersistedCatName(for: .xiaoju))
        XCTAssertTrue(store.notices.toast?.contains(GameStrings.format("catRename.savedNotice", "焦糖")) == true)

        // Now fail the follow-up save #2 and verify an unrelated saveError does NOT falsely fail a no-op rename check.
        try await waitUntil { await flakyRepo.inFlightSaves == 1 }
        await flakyRepo.setFailuresRemaining(1)
        await flakyRepo.setPaused(false)
        try await waitUntil { !store.isSaving }
        XCTAssertNotNil(store.saveError)
        XCTAssertFalse(store.hasUnpersistedCatName(for: .xiaoju))
        let alreadyPersisted = await store.saveCatRename(.xiaoju, to: "焦糖")
        XCTAssertTrue(alreadyPersisted)

        // Case 1b (P2): An older in-flight save (without the rename) succeeds, then the rename's own write fails ->
        // `saveCatRename` must return `false`, keep `hasUnpersistedCatName == true`, and NOT emit a success notice.
        await flakyRepo.setFailuresRemaining(0)
        await flakyRepo.setPaused(true)
        store.notices.dismiss()
        store.retrySaveNow() // starts save #1 containing "焦糖" (NOT "团子")
        try await waitUntil { await flakyRepo.inFlightSaves == 1 }
        let failedRenameTask = Task { @MainActor in
            await store.saveCatRename(.xiaoju, to: "团子")
        }
        // Let save #1 succeed (still "焦糖"), keep save #2 ("团子") paused then fail it.
        await flakyRepo.releaseWaitingAndStayPaused()
        try await waitUntil { await flakyRepo.inFlightSaves == 1 }
        await flakyRepo.setFailuresRemaining(1)
        await flakyRepo.setPaused(false)
        let failedRenameResult = await failedRenameTask.value
        XCTAssertFalse(failedRenameResult, "Rename whose own snapshot failed to persist must return false")
        XCTAssertTrue(store.hasUnpersistedCatName(for: .xiaoju))
        XCTAssertNil(store.notices.toast, "Failed rename must not emit a success notice")

        // Case 2 (P2): resetProgress() during an in-flight rename must resolve the old rename as `false`,
        // even when resetProgress()'s own write succeeds with saveError == nil.
        await flakyRepo.setFailuresRemaining(0)
        await flakyRepo.setPaused(true)
        store.notices.dismiss()
        let resetInterruptedTask = Task { @MainActor in
            await store.saveCatRename(.xiaoju, to: "布丁")
        }
        try await waitUntil { await flakyRepo.inFlightSaves == 1 }
        store.resetProgress()
        await flakyRepo.setPaused(false)
        let interruptedResult = await resetInterruptedTask.value
        XCTAssertFalse(interruptedResult, "Rename wiped by resetProgress() must not report success")
        try await waitUntil { !store.isSaving }
        XCTAssertNil(store.state.primaryCat.customName)
        XCTAssertEqual(store.notices.toast, GameStrings.text("settings.resetDone"))

        // Case 3 (P3): Continuing to type while a rename is saving must NOT overwrite the newer draft or auto-dismiss.
        let keptTyping = CatRenameDraftResolution.resolveAfterSave(
            submitted: "焦糖",
            currentDraft: "焦糖布丁",
            selectedCat: .xiaoju,
            targetCat: .xiaoju,
            persistedName: "焦糖",
            saved: true,
            dismissOnSave: true
        )
        XCTAssertEqual(keptTyping.nextDraft, "焦糖布丁")
        XCTAssertFalse(keptTyping.shouldDismiss)

        let unchanged = CatRenameDraftResolution.resolveAfterSave(
            submitted: "  焦糖  ",
            currentDraft: "  焦糖  ",
            selectedCat: .xiaoju,
            targetCat: .xiaoju,
            persistedName: "焦糖",
            saved: true,
            dismissOnSave: true
        )
        XCTAssertEqual(unchanged.nextDraft, "焦糖")
        XCTAssertTrue(unchanged.shouldDismiss)

        // Case 4 (P2): A dismissed/disappeared sheet instance must never trigger dismiss on a reopened sheet.
        let disappeared = CatRenameDraftResolution.resolveAfterSave(
            submitted: "焦糖",
            currentDraft: "焦糖",
            selectedCat: .xiaoju,
            targetCat: .xiaoju,
            persistedName: "焦糖",
            saved: true,
            dismissOnSave: true,
            isViewActive: false
        )
        XCTAssertFalse(disappeared.shouldDismiss)

        // Case 5 (P3 #1 + Round-4 P3): Duplicate concurrent submissions of the exact same nickname
        // must BOTH resolve true AND share the single in-flight write without triggering a redundant second write.
        await flakyRepo.setFailuresRemaining(0)
        await flakyRepo.setPaused(true)
        store.notices.dismiss()
        let startsBeforeDup = await flakyRepo.totalSaveStarts
        let dup1 = Task { @MainActor in await store.saveCatRename(.xiaoju, to: "奶糖") }
        try await waitUntil { await flakyRepo.inFlightSaves == 1 }
        let dup2 = Task { @MainActor in await store.saveCatRename(.xiaoju, to: "奶糖") }
        await Task.yield()
        await flakyRepo.setPaused(false)
        let dupRes1 = await dup1.value
        let dupRes2 = await dup2.value
        try await waitUntil { !store.isSaving }
        let startsAfterDup = await flakyRepo.totalSaveStarts
        XCTAssertTrue(dupRes1, "First caller submitting the same nickname must not falsely fail")
        XCTAssertTrue(dupRes2, "Second caller joining the same in-flight nickname must also succeed")
        XCTAssertEqual(startsAfterDup, startsBeforeDup + 1, "Joining an identical in-flight rename must not trigger a second disk write")
        XCTAssertFalse(store.hasUnpersistedCatName(for: .xiaoju))

        // Case 6 (P3 #2): After a failed rename from default (nil -> "花生" fails on disk),
        // reverting back to default (nil) while disk is still failing must succeed immediately because disk already holds nil.
        let freshDir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: freshDir) }
        let freshDisk = DiarySaveRepository(directory: freshDir)
        try await freshDisk.save(initial, now: baseDate)
        let freshGated = GatedDiskSaveRepository(backing: freshDisk)
        let revertStore = DiaryAppStore(
            repository: freshGated,
            adService: MockRewardedAdService(),
            clock: { clock.now },
            calendar: utcCal,
            saveRetryDelays: [.seconds(60)]
        )
        try await bootstrapReady(revertStore)
        await freshGated.setFailuresRemaining(5)
        revertStore.notices.dismiss()
        let failedFirst = await revertStore.saveCatRename(.xiaoju, to: "花生")
        XCTAssertFalse(failedFirst)
        XCTAssertTrue(revertStore.hasUnpersistedCatName(for: .xiaoju))

        // Storage is still failing (4 failures left), yet reverting back to default (nil) matches disk -> succeeds!
        let reverted = await revertStore.saveCatRename(.xiaoju, to: nil)
        XCTAssertTrue(reverted, "Reverting an unpersisted failed rename back to disk's name must succeed")
        XCTAssertNil(revertStore.state.primaryCat.customName)
        XCTAssertFalse(revertStore.hasUnpersistedCatName(for: .xiaoju))
        XCTAssertEqual(revertStore.notices.toast, GameStrings.format("catRename.resetNotice", GameStrings.defaultCatName(.xiaoju)))

        // Case 7 (Round-4 P2): Reusing an old nickname after a failed resetProgress() must NOT falsely report
        // the new progress as saved (disk still holds the pre-reset save from the previous generation!).
        await freshGated.setFailuresRemaining(0)
        let savedPreReset = await revertStore.saveCatRename(.xiaoju, to: "焦糖")
        XCTAssertTrue(savedPreReset)
        let preResetCreatedAt = revertStore.state.createdAt

        clock.now = clock.now.addingTimeInterval(120)
        await freshGated.setFailuresRemaining(5)
        revertStore.resetProgress()
        try await waitUntil { !revertStore.isSaving }
        let postResetCreatedAt = revertStore.state.createdAt
        XCTAssertNotEqual(postResetCreatedAt, preResetCreatedAt)
        revertStore.notices.dismiss()

        let reusedAfterFailedReset = await revertStore.saveCatRename(.xiaoju, to: "焦糖")
        XCTAssertFalse(reusedAfterFailedReset, "Reusing old nickname while new post-reset progress failed to save must return false")
        XCTAssertTrue(revertStore.hasUnpersistedCatName(for: .xiaoju))
        XCTAssertNil(revertStore.notices.toast, "Must not emit rename success toast before post-reset save reaches disk")

        // Once disk recovers, saving persists the new post-reset progress with "焦糖" on disk.
        await freshGated.setFailuresRemaining(0)
        let savedPostReset = await revertStore.saveCatRename(.xiaoju, to: "焦糖")
        XCTAssertTrue(savedPostReset)
        XCTAssertFalse(revertStore.hasUnpersistedCatName(for: .xiaoju))
        let diskAfterPostReset = try await DiarySaveRepository(directory: freshDir).loadOrCreate(now: clock.now)
        XCTAssertEqual(diskAfterPostReset.createdAt, postResetCreatedAt)
        XCTAssertEqual(diskAfterPostReset.primaryCat.customName, "焦糖")

        // Case 8 (Round-5 P2): Newly adopted Xueqiu whose adoption save failed on disk MUST NOT treat
        // reverting to default (nil) as already persisted on disk (because disk doesn't have Xueqiu yet!).
        let adoptDir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: adoptDir) }
        var preAdopt = DiaryGameState.fresh(now: DayClock.epochMs(clock.now), calendar: utcCal)
        preAdopt.tutorialActive = false
        preAdopt.primaryCat.level = 7
        preAdopt.primaryCat.satiety = 90
        preAdopt.home.stray = StrayState(
            trust: DiaryBalance.default.adoption.trustToAdopt - 1,
            lastSeenAt: DayClock.epochMs(clock.now),
            present: true,
            ate: MergeItem(chain: .food, level: 4)
        )
        let adoptDisk = DiarySaveRepository(directory: adoptDir)
        try await adoptDisk.save(preAdopt, now: clock.now)
        let adoptGated = GatedDiskSaveRepository(backing: adoptDisk)
        let adoptStore = DiaryAppStore(
            repository: adoptGated,
            adService: MockRewardedAdService(),
            clock: { clock.now },
            calendar: utcCal,
            saveRetryDelays: [.seconds(60)]
        )
        try await bootstrapReady(adoptStore)
        adoptStore.selectRoom(.entrance)
        await adoptGated.setFailuresRemaining(5)
        adoptStore.meetStray() // adopts Xueqiu in memory, but adoption save fails on disk!
        try await waitUntil { !adoptStore.isSaving }
        XCTAssertTrue(adoptStore.hasXueqiu)
        XCTAssertTrue(adoptStore.hasUnpersistedCatName(for: .xueqiu), "Unpersisted adopted Xueqiu must not be treated as persisted")

        adoptStore.notices.dismiss()
        let xqRenameFailed = await adoptStore.saveCatRename(.xueqiu, to: "糯米")
        XCTAssertFalse(xqRenameFailed)
        let xqResetWhileUnpersisted = await adoptStore.saveCatRename(.xueqiu, to: nil)
        XCTAssertFalse(xqResetWhileUnpersisted, "Resetting unpersisted Xueqiu to default must fail while disk still lacks Xueqiu")
        XCTAssertNil(adoptStore.notices.toast)

        // Once storage recovers, saving default name persists adopted Xueqiu cleanly to disk.
        await adoptGated.setFailuresRemaining(0)
        let xqPersisted = await adoptStore.saveCatRename(.xueqiu, to: nil)
        XCTAssertTrue(xqPersisted)
        XCTAssertFalse(adoptStore.hasUnpersistedCatName(for: .xueqiu))
        let diskWithXueqiu = try await DiarySaveRepository(directory: adoptDir).loadOrCreate(now: clock.now)
        XCTAssertNotNil(diskWithXueqiu.cats[.xueqiu], "Adopted Xueqiu must exist on disk after saveCatRename returns true")
    }

    func testAdRewardPersistsImmediatelyBeforeDismissalAndPrePlaySaveGuardsFailures() async throws {
        var utcCal = Calendar(identifier: .gregorian)
        utcCal.timeZone = try XCTUnwrap(TimeZone(secondsFromGMT: 0))
        let noon = Date(timeIntervalSince1970: 1_760_011_200)
        let nowMs = DayClock.epochMs(noon)

        // 1. P2 #1: Reward earned callback MUST persist reward to disk BEFORE full-screen ad dismissal,
        //    so process termination prior to closing the ad never loses the earned reward; dismissal then
        //    shows feedback once without double-granting.
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: dir) }
        let diskRepo = DiarySaveRepository(directory: dir)
        let item = MergeItem(chain: .cloth, level: 3)
        let order = CustomerOrder(id: "earn_before_close", customer: .grandma, items: [item], wage: 50)
        var initial = DiaryGameState.fresh(now: nowMs, calendar: utcCal)
        initial.tutorialActive = false
        initial.coins = 100
        initial.orders.completedTotal = 4
        initial.orders.active = [order]
        initial.board.cells[0] = item
        try await diskRepo.save(initial, now: noon)

        let mockAd = MockRewardedAdService()
        let store = DiaryAppStore(
            repository: diskRepo,
            adService: mockAd,
            clock: { noon },
            calendar: utcCal,
            adsEnabled: true
        )
        try await bootstrapReady(store)
        store.deliverOrder(order.id)
        try await waitUntil { !store.isSaving && store.state.coins == 150 && store.activeAdOffer != nil }

        store.watchActiveAd()
        try await waitUntil { store.playingMockAdSlot == .wage && store.isPlayingAd && !store.isSaving }
        store.notices.dismiss()

        // Fire AdMob's reward-earned callback while the ad is STILL open on screen!
        mockAd.triggerRewardEarned()
        try await waitUntil { !store.isSaving && store.state.coins == 200 }
        XCTAssertTrue(store.isPlayingAd, "Full-screen ad is still open")
        XCTAssertNil(store.notices.toast, "Reward toast must wait until the full-screen ad dismisses")

        // Simulate OS killing the app before the player ever closes the ad: disk MUST already contain the 200 coins + granted claim!
        let crashedReload = try await diskRepo.loadOrCreate(now: noon.addingTimeInterval(5), calendar: utcCal)
        XCTAssertEqual(crashedReload.coins, 200, "Reward must survive app termination after earn callback and before ad dismissal")
        XCTAssertTrue(crashedReload.ads.ledger.allSatisfy { $0.status == .granted })

        // Now dismiss the ad in the live store: toast appears cleanly, coins stay 200 (zero double-grant!).
        mockAd.complete(with: .ended)
        try await waitUntil { !store.isPlayingAd && store.playingMockAdSlot == nil }
        XCTAssertEqual(store.state.coins, 200)
        XCTAssertEqual(store.notices.toast, GameStrings.format("ad.rewardCoins", 50))

        // 2. P2 #2 (Path A & B): Failing save prevents triggering material ad AND blocks watchActiveAd() if pending claim cannot be persisted.
        var failInit = DiaryGameState.fresh(now: nowMs, calendar: utcCal)
        failInit.tutorialActive = false
        failInit.energy.current = 0
        failInit.energy.updatedAt = nowMs
        failInit.orders.completedTotal = 4
        failInit.orders.active = [CustomerOrder(id: "mat_guard", customer: .ajian, items: [MergeItem(chain: .cloth, level: 4)], wage: 40)]
        let flakyRepo = FlakySaveRepository(initialState: failInit)
        let guardAd = MockRewardedAdService()
        let guardStore = DiaryAppStore(
            repository: flakyRepo,
            adService: guardAd,
            clock: { noon },
            calendar: utcCal,
            saveRetryDelays: [.seconds(60)],
            adsEnabled: true
        )
        try await bootstrapReady(guardStore)
        guardStore.switchScreen(to: .workshop)

        // Path B: Material offer shown while disk is healthy, then disk fails before watchActiveAd persists pending claim!
        guardStore.tapGenerator(.cloth)
        try await waitUntil { !guardStore.isSaving && guardStore.activeAdOffer != nil }
        await flakyRepo.setFailuresRemaining(10)
        guardStore.notices.dismiss()
        guardStore.watchActiveAd()
        try await waitUntil { !guardStore.isSaving && guardStore.saveError != nil }
        XCTAssertNil(guardStore.playingMockAdSlot, "Ad must NEVER start when pending claim failed to save")
        XCTAssertFalse(guardStore.isPlayingAd)
        XCTAssertTrue(guardStore.state.ads.ledger.isEmpty, "Failed pre-play save must not leave an unpersisted pending claim")
        XCTAssertTrue(guardStore.notices.toast?.contains(GameStrings.text("ad.saveFailedGuard")) == true)

        // Path A: With saveError already visible, tapping 0-energy generator must NOT open an ad offer and must prompt retry save!
        guardStore.notices.dismiss()
        guardStore.tapGenerator(.cloth)
        XCTAssertNil(guardStore.activeAdOffer, "Material ad offer must be suppressed while saveError is active")
        XCTAssertEqual(guardStore.notices.toast, GameStrings.text("ad.saveFailedGuard"))

        // 3. P2 #3: Privacy generation invalidates BOTH cached ads AND in-flight load completions from prior generation.
        var cache = AdSlotCacheState<String>()
        let gen0 = try XCTUnwrap(cache.beginLoad(for: .material))
        XCTAssertEqual(gen0, 0)
        XCTAssertTrue(cache.loadingSlots.contains(.material))

        // User changes privacy options while gen0 load is still in flight -> bumps to gen1 and frees slot for new request!
        cache.invalidateForPrivacyChange()
        XCTAssertEqual(cache.privacyGeneration, 1)
        XCTAssertFalse(cache.loadingSlots.contains(.material))

        let gen1 = try XCTUnwrap(cache.beginLoad(for: .material))
        XCTAssertEqual(gen1, 1)

        // Stale gen0 request finishes first even though canRequestAds is still true -> MUST be rejected without clearing gen1 load!
        let staleAccepted = cache.finishLoad(slot: .material, requestGeneration: gen0, ad: "stale_ad", loadedAt: noon, canRequestAds: true)
        XCTAssertFalse(staleAccepted)
        XCTAssertFalse(cache.hasValidAd(for: .material, now: noon, ttl: AdMobRewardedAdService.adExpirationInterval))
        XCTAssertTrue(cache.loadingSlots.contains(.material), "Stale gen0 completion must not disturb in-flight gen1 load")

        // Stale gen0 failure must also be ignored cleanly.
        XCTAssertFalse(cache.failLoad(slot: .material, requestGeneration: gen0))
        XCTAssertTrue(cache.loadingSlots.contains(.material))

        // Fresh gen1 request finishes -> accepted and cached!
        let freshAccepted = cache.finishLoad(slot: .material, requestGeneration: gen1, ad: "fresh_ad", loadedAt: noon, canRequestAds: true)
        XCTAssertTrue(freshAccepted)
        XCTAssertEqual(cache.takeValidAd(for: .material, now: noon, ttl: AdMobRewardedAdService.adExpirationInterval)?.ad, "fresh_ad")

        // 4. P3 #1: Offline consent retry backoff & foreground probe rate-limit.
        XCTAssertEqual(AdMobRewardedAdService.consentRetryDelay(forAttempt: 0), 10)
        XCTAssertEqual(AdMobRewardedAdService.consentRetryDelay(forAttempt: 1), 30)
        XCTAssertEqual(AdMobRewardedAdService.consentRetryDelay(forAttempt: 2), 60)
        XCTAssertEqual(AdMobRewardedAdService.consentRetryDelay(forAttempt: 3), 120)
        XCTAssertEqual(AdMobRewardedAdService.consentRetryDelay(forAttempt: 9), 120)
        XCTAssertTrue(AdMobRewardedAdService.shouldRetryConsentOnProbe(lastAttemptAt: nil, now: noon))
        XCTAssertFalse(AdMobRewardedAdService.shouldRetryConsentOnProbe(lastAttemptAt: noon, now: noon.addingTimeInterval(5)))
        XCTAssertTrue(AdMobRewardedAdService.shouldRetryConsentOnProbe(lastAttemptAt: noon, now: noon.addingTimeInterval(10)))
    }

    func testSlowPrePlayAdSavePreservesConcurrentPlayerActionsAcrossMultipleWrites() async throws {
        var utcCal = Calendar(identifier: .gregorian)
        utcCal.timeZone = try XCTUnwrap(TimeZone(secondsFromGMT: 0))
        let noon = Date(timeIntervalSince1970: 1_760_011_200)
        let nowMs = DayClock.epochMs(noon)
        let clock = MutableTestClock(noon)

        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: dir) }
        let diskRepo = DiarySaveRepository(directory: dir)

        let wand = MergeItem(chain: .cloth, level: 4)
        var initial = DiaryGameState.fresh(now: nowMs, calendar: utcCal)
        initial.tutorialActive = false
        initial.coins = 0
        initial.energy.current = 0
        initial.energy.updatedAt = nowMs
        initial.orders.completedTotal = 4
        initial.orders.active = [CustomerOrder(id: "slow_ord", customer: .ajian, items: [wand], wage: 40)]
        // Keep cloth cells 0 & 1 so gap is 2 (<= 4); place unrelated wood items in cells 2 & 3 to sell mid-save!
        initial.board.cells[0] = MergeItem(chain: .cloth, level: 3)
        initial.board.cells[1] = MergeItem(chain: .cloth, level: 2)
        // Pre-populate daily moment photos so `switchScreen(to: .home)` never queues a random photo modal.
        for photo in DiaryCatalog.catPhotos(for: .primary) {
            if case .daily = photo.trigger {
                initial.addPhoto(photo.id, now: nowMs)
            }
        }
        let sellItem1 = MergeItem(chain: .wood, level: 2)
        let sellItem2 = MergeItem(chain: .wood, level: 3)
        initial.board.cells[2] = sellItem1
        initial.board.cells[3] = sellItem2
        let expectedCoins1 = DiaryBoard.sellPrice(of: sellItem1)
        let expectedCoins2 = DiaryBoard.sellPrice(of: sellItem2)
        try await diskRepo.save(initial, now: noon)

        let gateRepo = GatedDiskSaveRepository(backing: diskRepo)
        let mockAd = MockRewardedAdService()
        let store = DiaryAppStore(
            repository: gateRepo,
            adService: mockAd,
            clock: { clock.now },
            calendar: utcCal,
            adsEnabled: true
        )
        try await bootstrapReady(store)
        store.switchScreen(to: .workshop)
        try await waitUntil { !store.isSaving }

        // Open material ad offer and let its offerShown save finish first.
        store.tapGenerator(.cloth)
        try await waitUntil { !store.isSaving && store.activeAdOffer != nil }

        // Pause write #1 of watchActiveAd(): player sells sellItem1 while write #1 is in flight!
        let baselineStarts = await gateRepo.totalSaveStarts
        await gateRepo.setPaused(true)
        store.watchActiveAd()
        try await waitUntil {
            let starts = await gateRepo.totalSaveStarts
            let inflight = await gateRepo.inFlightSaves
            return starts == baselineStarts + 1 && inflight == 1
        }
        store.sellItem(at: 2)
        XCTAssertEqual(store.state.coins, expectedCoins1)
        XCTAssertNil(store.state.board.cells[2])

        // Release write #1 while keeping gate paused so write #2 pauses mid-flight with coins == expectedCoins1!
        await gateRepo.releaseWaitingAndStayPaused()
        try await waitUntil {
            let starts = await gateRepo.totalSaveStarts
            let inflight = await gateRepo.inFlightSaves
            return starts == baselineStarts + 2 && inflight == 1
        }

        // NOW during write #2 (exact P2 repro!), player sells sellItem2!
        store.sellItem(at: 3)
        XCTAssertEqual(store.state.coins, expectedCoins1 + expectedCoins2)
        XCTAssertNil(store.state.board.cells[3])

        // Unpause all remaining writes -> write #3 must persist BOTH sales + pending claim WITHOUT reverting sellItem2!
        await gateRepo.setPaused(false)
        try await waitUntil { store.playingMockAdSlot == .material && store.isPlayingAd && !store.isSaving }
        let finalStarts = await gateRepo.totalSaveStarts
        XCTAssertGreaterThanOrEqual(finalStarts, baselineStarts + 3, "Expected third write to persist second concurrent sale")

        XCTAssertEqual(store.state.coins, expectedCoins1 + expectedCoins2, "Neither concurrent sale may be reverted by slow pre-play save")
        XCTAssertNil(store.state.board.cells[2])
        XCTAssertNil(store.state.board.cells[3])
        XCTAssertEqual(store.state.ads.ledger.count, 1)
        XCTAssertEqual(store.state.ads.ledger.first?.status, .pending)

        let onDisk = try await diskRepo.loadOrCreate(now: clock.now, calendar: utcCal)
        XCTAssertEqual(onDisk.coins, expectedCoins1 + expectedCoins2, "Disk must persist latest player actions, never overwritten stale state")
        XCTAssertNil(onDisk.board.cells[2])
        XCTAssertNil(onDisk.board.cells[3])
        // `loadOrCreate` cancels `.pending` claims on startup; verify raw JSON had the pending claim + latest coins.
        let rawData = try Data(contentsOf: diskRepo.saveURL)
        let rawDecoded = try JSONDecoder().decode(DiaryGameState.self, from: rawData)
        XCTAssertEqual(rawDecoded.coins, expectedCoins1 + expectedCoins2)
        XCTAssertEqual(rawDecoded.ads.ledger.first?.status, .pending)
    }

    func testFailedPrePlaySaveRestoresRetryableOfferAndBackgroundingCancelsPlayback() async throws {
        var utcCal = Calendar(identifier: .gregorian)
        utcCal.timeZone = try XCTUnwrap(TimeZone(secondsFromGMT: 0))
        let noon = Date(timeIntervalSince1970: 1_760_011_200)
        let nowMs = DayClock.epochMs(noon)
        let clock = MutableTestClock(noon)

        // 1. P3 #1 (Path A: Retry Save on Workshop immediately re-offers the same material ad for player choice).
        let wand = MergeItem(chain: .cloth, level: 4)
        var initial = DiaryGameState.fresh(now: nowMs, calendar: utcCal)
        initial.tutorialActive = false
        initial.energy.current = 0
        initial.energy.updatedAt = nowMs
        initial.orders.completedTotal = 4
        initial.orders.active = [CustomerOrder(id: "retry_ord", customer: .ajian, items: [wand], wage: 40)]
        initial.board.cells[0] = MergeItem(chain: .cloth, level: 3)
        initial.board.cells[1] = MergeItem(chain: .cloth, level: 2)
        // Pre-populate daily moment photos so `switchScreen(to: .home)` never queues a random photo modal.
        for photo in DiaryCatalog.catPhotos(for: .primary) {
            if case .daily = photo.trigger {
                initial.addPhoto(photo.id, now: nowMs)
            }
        }

        let flakyRepo = FlakySaveRepository(initialState: initial)
        let mockAd = MockRewardedAdService()
        let store = DiaryAppStore(
            repository: flakyRepo,
            adService: mockAd,
            clock: { clock.now },
            calendar: utcCal,
            saveRetryDelays: [.seconds(60)],
            adsEnabled: true
        )
        try await bootstrapReady(store)
        store.switchScreen(to: .workshop)
        try await waitUntil { !store.isSaving }

        store.tapGenerator(.cloth)
        try await waitUntil { !store.isSaving && store.activeAdOffer != nil }
        await flakyRepo.setFailuresRemaining(10)
        store.watchActiveAd()
        try await waitUntil { !store.isSaving && store.saveError != nil }
        XCTAssertNil(store.activeAdOffer)
        XCTAssertNil(store.playingMockAdSlot)

        // Disk recovers -> retrySaveNow() re-presents the same order's offer so player decides Watch vs Refuse!
        await flakyRepo.setFailuresRemaining(0)
        store.retrySaveNow()
        try await waitUntil { store.saveError == nil && !store.isSaving && store.activeAdOffer != nil }
        if case .material(let reoffered) = store.activeAdOffer {
            XCTAssertEqual(reoffered.orderID, "retry_ord")
        } else {
            XCTFail("Expected retryable material offer to be restored after save recovery")
        }

        // 2. P3 #1 (Path B: Reviewer repro — switch away before save recovery, wait past cooldown, return & tap generator).
        await flakyRepo.setFailuresRemaining(10)
        store.watchActiveAd()
        try await waitUntil { !store.isSaving && store.saveError != nil }
        store.switchScreen(to: .home)
        await flakyRepo.setFailuresRemaining(0)
        store.retrySaveNow()
        try await waitUntil { store.saveError == nil && !store.isSaving }
        XCTAssertNil(store.activeAdOffer, "Workshop material offer must not pop while player is on Home")

        // Advance past cooldown (keep energy at 0 by advancing clock + resetting energy? Wait: use fresh state or check cooldown!)
        // Wait: 95s < 1 energy regen (180s), so energy stays 0 while minOfferIntervalMs (90s) elapses!
        clock.now = clock.now.addingTimeInterval(95)
        store.switchScreen(to: .workshop)
        store.tapGenerator(.cloth)
        try await waitUntil { !store.isSaving && store.activeAdOffer != nil }
        if case .material(let retriedAfterCooldown) = store.activeAdOffer {
            XCTAssertEqual(retriedAfterCooldown.orderID, "retry_ord", "Same order must remain eligible after save failure + cooldown")
        } else {
            XCTFail("Expected same material order offer after save recovery and cooldown")
        }

        // 3. P3 #2: Going to background or leaving Workshop while pre-play save is in flight MUST NOT launch ad playback
        //    and MUST leave no orphaned pending claim while still allowing retry later.
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: dir) }
        let diskRepo = DiarySaveRepository(directory: dir)
        try await diskRepo.save(initial, now: noon)
        let gateRepo = GatedDiskSaveRepository(backing: diskRepo)
        let bgClock = MutableTestClock(noon)
        let bgAd = MockRewardedAdService()
        let bgStore = DiaryAppStore(
            repository: gateRepo,
            adService: bgAd,
            clock: { bgClock.now },
            calendar: utcCal,
            adsEnabled: true
        )
        try await bootstrapReady(bgStore)
        bgStore.switchScreen(to: .workshop)
        try await waitUntil { !bgStore.isSaving }

        bgStore.tapGenerator(.cloth)
        try await waitUntil { !bgStore.isSaving && bgStore.activeAdOffer != nil }

        await gateRepo.setPaused(true)
        bgStore.watchActiveAd()
        try await waitUntil { await gateRepo.inFlightSaves == 1 }
        // Player backgrounds the app while the pre-play save is still running!
        bgStore.setForeground(false)
        await gateRepo.setPaused(false)
        try await waitUntil { !bgStore.isSaving }

        XCTAssertNil(bgStore.playingMockAdSlot, "Ad playback must NEVER start after app moved to background")
        XCTAssertFalse(bgStore.isPlayingAd)
        XCTAssertTrue(bgStore.state.ads.ledger.isEmpty)
        let rawAfterBg = try JSONDecoder().decode(DiaryGameState.self, from: try Data(contentsOf: diskRepo.saveURL))
        XCTAssertTrue(rawAfterBg.ads.ledger.isEmpty, "Disk must not retain an orphaned pending claim after background abort")

        // Returning to foreground after cooldown still lets the player re-trigger the aborted material offer,
        // and switching from Workshop to Home mid-save must ALSO cancel playback cleanly.
        bgClock.now = bgClock.now.addingTimeInterval(95)
        bgStore.setForeground(true)
        try await waitUntil { !bgStore.isSaving }
        bgStore.tapGenerator(.cloth)
        try await waitUntil { !bgStore.isSaving && bgStore.activeAdOffer != nil }

        await gateRepo.setPaused(true)
        bgStore.watchActiveAd()
        try await waitUntil { await gateRepo.inFlightSaves == 1 }
        bgStore.switchScreen(to: .home)
        await gateRepo.setPaused(false)
        try await waitUntil { !bgStore.isSaving }

        XCTAssertNil(bgStore.playingMockAdSlot, "Material ad playback must NEVER start after leaving Workshop")
        XCTAssertFalse(bgStore.isPlayingAd)
        XCTAssertTrue(bgStore.state.ads.ledger.isEmpty)
        let rawAfterLeave = try JSONDecoder().decode(DiaryGameState.self, from: try Data(contentsOf: diskRepo.saveURL))
        XCTAssertTrue(rawAfterLeave.ads.ledger.isEmpty, "Disk must not retain an orphaned pending claim after leaving Workshop")
    }

    func testGardenSeasonsMonthlyReportAndDecorateDrawerStoreFlow() async throws {
        var utcCal = Calendar(identifier: .gregorian)
        utcCal.timeZone = try XCTUnwrap(TimeZone(secondsFromGMT: 0))
        // 2026-12-20 12:00 UTC (Winter)
        var comps = DateComponents(year: 2026, month: 12, day: 20, hour: 12)
        comps.calendar = utcCal
        let winterNoon = try XCTUnwrap(comps.date)
        let nowMs = DayClock.epochMs(winterNoon)

        var initial = DiaryGameState.fresh(now: nowMs, calendar: utcCal)
        initial.createdAt = nowMs - 99 * DayClock.dayMs
        initial.tutorialActive = false
        initial.primaryCat.level = 8
        initial.home.furnitureOwned = [.windowCushion, .winterKotatsu, .winterLamp, .springSakuraPot]
        initial.home.treasures[.ginkgo] = TreasureRecord(count: 1, firstAt: nowMs - 1_000)
        initial.home.treasures[.wiBell] = TreasureRecord(count: 2, firstAt: nowMs - 500)

        let defaults = UserDefaults(suiteName: "CatLife.PR9Tests.\(UUID().uuidString)") ?? .standard
        // Pre-mark day100 as seen so day60 must be backfilled without popping retroactively!
        defaults.set([MilestoneID.day7.rawValue, MilestoneID.day30.rawValue, MilestoneID.day100.rawValue],
                     forKey: "CatLife.seenDayMilestones.\(initial.createdAt)")

        let store = DiaryAppStore(
            repository: FlakySaveRepository(initialState: initial),
            adService: DisabledRewardedAdService(),
            clock: { winterNoon },
            calendar: utcCal,
            userDefaults: defaults,
            adsEnabled: false
        )
        await store.bootstrap()
        try await waitUntil { !store.isSaving }

        XCTAssertNil(store.milestoneModal, "Veteran day100 player must not receive retroactive day60 popup")
        XCTAssertTrue(store.reachedMilestones.contains(.day60))
        XCTAssertEqual(store.currentSeason, .winter)
        XCTAssertEqual(store.seasonalShopTheme, .winter)
        XCTAssertEqual(store.treasureCount, 1)
        XCTAssertEqual(store.seasonTreasureCount, 1)
        XCTAssertEqual(store.allTreasureCount, 2)

        // Newest-first storage & theme set batch place/store (preserving custom room/position/flip!).
        XCTAssertEqual(store.storedFurnitureIDs(group: .winter), [.winterLamp, .winterKotatsu])
        XCTAssertEqual(store.placeThemeSet(.winter), 2)
        XCTAssertTrue(store.storedFurnitureIDs(group: .winter).isEmpty)
        XCTAssertTrue(store.placeFurniture(.winterKotatsu, room: .livingroom, x: 0.28, bottom: 0.74, flip: true))
        XCTAssertEqual(store.storeThemeSet(.winter), 2)
        XCTAssertEqual(store.storedFurnitureIDs(group: .winter).count, 2)
        XCTAssertEqual(store.placeThemeSet(.winter), 2)
        let restoredKotatsu = DiaryLayout.placement(of: .winterKotatsu, in: store.state)
        XCTAssertEqual(restoredKotatsu?.x ?? -1, 0.28, accuracy: 0.0001)
        XCTAssertEqual(restoredKotatsu?.flip, true)

        // Single seasonal theme ownership still exposes one-tap theme batch actions in decorate dock.
        let basicOnly = HomeView.resolveDecorateDockBar(ownedGroups: [.basic], selectedGroup: nil)
        XCTAssertFalse(basicOnly.showBar)
        XCTAssertNil(basicOnly.batchTheme)

        let winterOnly = HomeView.resolveDecorateDockBar(ownedGroups: [.winter], selectedGroup: nil)
        XCTAssertTrue(winterOnly.showBar)
        XCTAssertEqual(winterOnly.activeGroup, .winter)
        XCTAssertFalse(winterOnly.showsAllChip)
        XCTAssertEqual(winterOnly.batchTheme, .winter)

        let multiGroups = HomeView.resolveDecorateDockBar(ownedGroups: [.basic, .winter], selectedGroup: .winter)
        XCTAssertTrue(multiGroups.showBar)
        XCTAssertTrue(multiGroups.showsAllChip)
        XCTAssertEqual(multiGroups.batchTheme, .winter)

        // Garden generator unlocked at level 8 produces a garden item.
        store.switchScreen(to: .workshop)
        store.tapGenerator(.garden)
        XCTAssertTrue(store.state.board.cells.contains { $0?.chain == .garden })

        // Seasonal particle resolution across all 4 seasons.
        XCTAssertEqual(SeasonParticleKind.resolve(season: .spring, light: .day), .petal)
        XCTAssertEqual(SeasonParticleKind.resolve(season: .summer, light: .night), .firefly)
        XCTAssertEqual(SeasonParticleKind.resolve(season: .autumn, light: .day), .leaf)
        XCTAssertEqual(SeasonParticleKind.resolve(season: .winter, light: .rain), .snow)
        XCTAssertNil(SeasonParticleKind.resolve(season: .winter, light: .day))

        // Trilingual localization completeness for all new PR #9 keys.
        let requiredKeys: [String] = [
            "chain.garden", "gen.garden",
            "item.garden_1", "item.garden_2", "item.garden_3", "item.garden_4", "item.garden_5",
            "diary.treasureRegularSection", "diary.treasureSeasonSection", "diary.treasureSeasonProgress", "diary.treasureSeasonHint",
            "decorate.group.all", "decorate.group.basic", "decorate.group.winter", "decorate.group.spring",
            "decorate.placeSet", "decorate.storeSet", "decorate.placeSetDone", "decorate.placeSetNone",
            "decorate.storeSetDone", "decorate.storeSetNone",
            "shop.inSeasonBadge",
            "milestone.day60.title", "milestone.day60.body",
            "report.openButton", "report.backButton", "report.titleSolo", "report.titleDuo", "report.subtitle",
            "report.stat.orders", "report.stat.feeds", "report.stat.outings", "report.stat.pets", "report.stat.topTreasure", "report.stat.photos",
            "report.value.orders", "report.value.feeds", "report.value.outings", "report.value.pets", "report.value.photos",
            "report.closing.pets", "report.closing.decor", "report.closing.plain", "report.share",
        ] + Season.allCases.flatMap { ["season.\($0.rawValue).name", "season.\($0.rawValue).months"] }
          + DiaryCatalog.seasonTreasures.flatMap {
              ["treasure.\($0.id.rawValue).name", "treasure.\($0.id.rawValue).first", "treasure.\($0.id.rawValue).repeat"]
          }

        for table in [GameStrings.chinese, GameStrings.traditionalChinese, GameStrings.english] {
            for key in requiredKeys {
                let value = table[key]
                XCTAssertNotNil(value, "Missing localization key: \(key)")
                XCTAssertFalse(value?.isEmpty ?? true, "Empty localization key: \(key)")
            }
        }
    }

    func testChristmasFestivalStoreOrderDeliveryStation5CardPopupAndAssets() async throws {
        var utcCal = Calendar(identifier: .gregorian)
        utcCal.timeZone = try XCTUnwrap(TimeZone(secondsFromGMT: 0))
        var comps = DateComponents(year: 2026, month: 12, day: 22, hour: 12)
        comps.calendar = utcCal
        comps.timeZone = utcCal.timeZone
        let dec22 = try XCTUnwrap(comps.date)
        let clock = MutableTestClock(dec22)

        var initial = DiaryGameState.fresh(now: DayClock.epochMs(dec22), calendar: utcCal)
        initial.tutorialActive = false
        initial.primaryCat.level = 5
        let repo = FlakySaveRepository(initialState: initial)
        let store = DiaryAppStore(
            repository: repo,
            adService: MockRewardedAdService(),
            clock: { clock.now },
            calendar: utcCal
        )
        try await bootstrapReady(store)

        // 1. Festival active on Dec 22 with intro banner & daily festival order.
        XCTAssertTrue(store.isFestivalActive)
        XCTAssertTrue(store.shouldShowFestivalIntro)
        let festOrder = try XCTUnwrap(store.displayedFestivalOrder)
        XCTAssertEqual(festOrder.id, "x20261222")

        // Opening festival sheet marks intro shown.
        store.openFestivalSheet()
        XCTAssertFalse(store.shouldShowFestivalIntro)
        store.activeSheet = nil

        // 2. Deliver festival daily order through save-before-commit pipeline: awards wage + 15 points and NEVER offers wage ad.
        var seeded = store.state
        for (idx, item) in festOrder.items.enumerated() {
            seeded.board.cells[idx] = item
        }
        seeded.orders.completedTotal = 10 // past newbie guard
        let repo2 = FlakySaveRepository(initialState: seeded)
        let store2 = DiaryAppStore(
            repository: repo2,
            adService: MockRewardedAdService(),
            clock: { clock.now },
            calendar: utcCal,
            adsEnabled: true
        )
        try await bootstrapReady(store2)
        let coinsBefore = store2.state.coins
        store2.deliverOrder(festOrder.id)
        try await waitUntil { !store2.isSaving && store2.pendingOrderDeliveries.isEmpty }
        XCTAssertEqual(store2.state.coins, coinsBefore + festOrder.wage)
        XCTAssertNil(store2.displayedFestivalOrder)
        XCTAssertEqual(store2.state.festival?.points, 15)
        XCTAssertNil(store2.activeAdOffer, "Festival order must never trigger wage bonus ad")

        // 3. Claiming Station 5 queues photo_xmas_02 and pops festivalCardModal right after dismissing the photo!
        var ready5 = store2.state
        ready5.festival?.points = 120
        ready5.festival?.claimed = [1, 2, 3, 4]
        let repo3 = FlakySaveRepository(initialState: ready5)
        let store3 = DiaryAppStore(
            repository: repo3,
            adService: MockRewardedAdService(),
            clock: { clock.now },
            calendar: utcCal
        )
        try await bootstrapReady(store3)
        let claimRes = store3.claimFestivalStation(5)
        guard case .claimed(.christmas, 5, _, _, true) = claimRes else {
            return XCTFail("Expected station 5 claim to complete all")
        }
        XCTAssertEqual(store3.currentPhotoModalID, "photo_xmas_02")
        XCTAssertNil(store3.festivalCardModal, "Card should wait until photo_xmas_02 is dismissed")
        store3.dismissCurrentPhotoModal()
        XCTAssertEqual(store3.festivalCardModal, .christmas, "Christmas card must appear after keeping photo_xmas_02")
        store3.dismissFestivalCardModal()
        XCTAssertNil(store3.festivalCardModal)

        // 4. Festival decorate dock chip & Christmas particle override.
        let festOnly = HomeView.resolveDecorateDockBar(ownedGroups: [.festival], selectedGroup: nil)
        XCTAssertFalse(festOnly.showBar)
        XCTAssertNil(festOnly.batchTheme)
        let basicAndFest = HomeView.resolveDecorateDockBar(ownedGroups: [.basic, .festival], selectedGroup: .festival)
        XCTAssertTrue(basicAndFest.showBar)
        XCTAssertEqual(basicAndFest.activeGroup, .festival)
        XCTAssertNil(basicAndFest.batchTheme)

        XCTAssertEqual(SeasonParticleKind.resolve(season: .summer, light: .day, festivalActive: true), .xmas)
        XCTAssertTrue(SeasonParticleKind.isXmasStar(2))
        XCTAssertFalse(SeasonParticleKind.isXmasStar(0))

        // 5. All 15 new Retina art assets load cleanly from bundle.
        let expectedAssets = [
            "cat_eat_1", "cat_eat_2",
            "cat_junior_eat_1", "cat_junior_eat_2",
            "cat_adult_eat_1", "cat_adult_eat_2",
            "cat_xueqiu_eat_1", "cat_xueqiu_eat_2",
            "furn_xmas_stocking", "furn_xmas_tree", "furn_xmas_giftbed",
            "tr_xmas_mitten", "ui_event_christmas",
            "photo_xmas_01", "photo_xmas_02",
        ]
        for name in expectedAssets {
            XCTAssertNotNil(UIImage(named: name), "Missing bundled asset: \(name)")
        }
    }

    func testCatEating2FrameAnd5ToyInteractionMathLockedStageAndReduceMotion() async throws {
        // 1. Eating pose transitions: < 0.16 eat -> 4 chews alternating eat1/eat2 -> >= 0.82 happy.
        XCTAssertEqual(CatInteractionMath.pose(kind: .eat, t: 0.05), .eat)
        XCTAssertEqual(CatInteractionMath.pose(kind: .eat, t: 0.20), .eat1)
        XCTAssertEqual(CatInteractionMath.pose(kind: .eat, t: 0.28), .eat2)
        XCTAssertEqual(CatInteractionMath.pose(kind: .eat, t: 0.85), .happy)
        // Toy play reads as real play beats instead of one leap sprite for the whole interaction.
        let ball = MergeItem(chain: .cloth, level: 3)
        let pad = MergeItem(chain: .wood, level: 4)
        let tower = MergeItem(chain: .wood, level: 5)
        XCTAssertEqual(CatInteractionMath.pose(kind: .play, item: ball, t: 0.10), .playCrouch, "Crouch + butt wiggle before the pounce")
        XCTAssertEqual(CatInteractionMath.pose(kind: .play, item: ball, t: 0.35), .play, "Airborne pounce")
        XCTAssertEqual(CatInteractionMath.pose(kind: .play, item: ball, t: 0.58), .playSwat, "Paw swat at the ball")
        XCTAssertEqual(CatInteractionMath.pose(kind: .play, item: ball, t: 0.95), .happy)
        XCTAssertEqual(CatInteractionMath.pose(kind: .play, item: pad, t: 0.05), .happy)
        let padPoses = stride(from: 0.15, to: 0.86, by: 0.01).map { CatInteractionMath.pose(kind: .play, item: pad, t: $0) }
        XCTAssertFalse(padPoses.contains(.play), "Scratching a floor scratcher must never show the leap sprite")
        XCTAssertGreaterThanOrEqual(zip(padPoses, padPoses.dropFirst()).filter { $0 == .scratch1 && $1 == .scratch2 }.count, 4, "Four reach -> pull strokes")
        XCTAssertEqual(CatInteractionMath.pose(kind: .play, item: tower, t: 0.30), .play, "Pounces up onto the cat tree")
        XCTAssertEqual(CatInteractionMath.pose(kind: .play, item: tower, t: 0.50), .happy, "Perches proudly on the platform")
        XCTAssertEqual(CatInteractionMath.pose(kind: .play, item: tower, t: 0.58), .playSwat, "Swats from the top perch")
        let perchMotion = CatInteractionMath.bodyMotion(kind: .play, item: tower, t: 0.50, side: 1, catSize: 200)
        XCTAssertLessThanOrEqual(perchMotion.dy, -100, "Perching paws must sit up on the top pink cushion, not below it")
        XCTAssertGreaterThan(CatPlayFrameAssets.poseOffsetY("cat_play", catSize: 200), 30, "Kitten leap sprite needs downward baseline compensation")
        XCTAssertGreaterThan(CatPlayFrameAssets.poseOffsetY("cat_xueqiu_play", catSize: 200), 35, "Xueqiu leap sprite needs downward baseline compensation")
        XCTAssertEqual(CatPlayFrameAssets.poseOffsetY("cat_adult_play", catSize: 200), 0)
        XCTAssertEqual(CatPlayFrameAssets.poseOffsetY("cat_junior_play", catSize: 200), 0)
        XCTAssertFalse(CatInteractionMath.shouldFlip(kind: .play, item: tower, t: 0.30, side: 1), "Faces right when jumping up to tower")
        XCTAssertTrue(CatInteractionMath.shouldFlip(kind: .play, item: tower, t: 0.80, side: 1), "Turns around to face left when hopping down off tower")
        XCTAssertFalse(CatInteractionMath.shouldFlip(kind: .play, item: tower, t: 0.80, side: -1), "Mirrored side turns right when hopping down off tower")
        for step in 0...20 {
            let t = Double(step) / 20.0
            let b = CatPlayPropPath.ball(t: t, side: 1, catSize: 200, propSize: 50)
            XCTAssertLessThanOrEqual(abs(b.x), 160, "Ball must stay inside overlay bounds at t=\(t)")
        }
        for name in ["cat", "cat_junior", "cat_adult", "cat_xueqiu"] {
            for frame in ["play_crouch", "play_swat", "scratch_1", "scratch_2"] {
                XCTAssertNotNil(UIImage(named: "\(name)_\(frame)"), "Missing play frame \(name)_\(frame)")
            }
        }

        // 2. Facing / side orientation: Xiaoju (x=0.48) right (+1), Xueqiu (x=0.74) left (-1) with flip.
        XCTAssertEqual(CatInteractionMath.interactSide(spotX: 0.48), 1)
        XCTAssertEqual(CatInteractionMath.interactSide(spotX: 0.74), -1)
        XCTAssertTrue(CatInteractionMath.shouldFlip(kind: .eat, t: 0.40, side: -1))
        XCTAssertFalse(CatInteractionMath.shouldFlip(kind: .eat, t: 0.85, side: -1))
        XCTAssertTrue(CatInteractionMath.shouldFlip(kind: .play, t: 0.90, side: -1))
        XCTAssertFalse(CatInteractionMath.shouldFlip(kind: .play, t: 0.50, side: 1))

        // 3. Special food bowl pouring & scooping rules (PR #72).
        XCTAssertEqual(CatInteractionMath.bowlPourItem(MergeItem(chain: .food, level: 3)), MergeItem(chain: .food, level: 2))
        XCTAssertEqual(CatInteractionMath.bowlPourItem(MergeItem(chain: .food, level: 5)), MergeItem(chain: .food, level: 5))
        XCTAssertTrue(CatInteractionMath.isBowlScoop(MergeItem(chain: .food, level: 4)))
        XCTAssertFalse(CatInteractionMath.isBowlScoop(MergeItem(chain: .food, level: 3)))

        // 4. All 5 toy play styles & finite motion values across timeline.
        XCTAssertEqual(CatPlayStyle.of(MergeItem(chain: .cloth, level: 3)), .ball)
        XCTAssertEqual(CatPlayStyle.of(MergeItem(chain: .cloth, level: 4)), .teaser)
        XCTAssertEqual(CatPlayStyle.of(MergeItem(chain: .cloth, level: 5)), .cuddle)
        XCTAssertEqual(CatPlayStyle.of(MergeItem(chain: .wood, level: 4)), .scratch)
        XCTAssertEqual(CatPlayStyle.of(MergeItem(chain: .wood, level: 5)), .scratch)
        XCTAssertEqual(CatPlayStyle.of(MergeItem(chain: .garden, level: 3)), .garden)
        for toy in [
            MergeItem(chain: .cloth, level: 3),
            MergeItem(chain: .cloth, level: 4),
            MergeItem(chain: .cloth, level: 5),
            MergeItem(chain: .wood, level: 5),
            MergeItem(chain: .garden, level: 4),
        ] {
            for step in 0...10 {
                let m = CatInteractionMath.bodyMotion(kind: .play, item: toy, t: Double(step) / 10.0, side: 1, catSize: 160)
                XCTAssertTrue(m.dx.isFinite && m.dy.isFinite && m.scaleX.isFinite && m.scaleY.isFinite && m.rot.isFinite)
            }
        }

        // 5. feedCat locks growth stage BEFORE level-up (Lv.3 kitten -> Lv.4 junior), playToy starts .play, and Reduce Motion falls back to happy pose.
        var utcCal = Calendar(identifier: .gregorian)
        utcCal.timeZone = try XCTUnwrap(TimeZone(secondsFromGMT: 0))
        var noonComps = DateComponents()
        noonComps.calendar = utcCal
        noonComps.timeZone = utcCal.timeZone
        noonComps.year = 2026
        noonComps.month = 10
        noonComps.day = 10
        noonComps.hour = 12
        let noon = try XCTUnwrap(noonComps.date)
        var initial = DiaryGameState.fresh(now: DayClock.epochMs(noon), calendar: utcCal)
        initial.tutorialActive = false
        initial.primaryCat.level = 3
        initial.primaryCat.xp = DiaryBalance.default.cat.levelXP[3] - 1 // 1 XP away from Lv.4 junior!
        initial.primaryCat.satiety = 50
        // Pre-populate daily moment photos so visitHome() during bootstrap never grants random +5 XP before feedCat.
        for photo in DiaryCatalog.catPhotos(for: .primary) {
            if case .daily = photo.trigger {
                initial.addPhoto(photo.id, now: DayClock.epochMs(noon))
            }
        }
        initial.home.food = [MergeItem(chain: .food, level: 4), MergeItem(chain: .food, level: 3)]
        initial.home.toys = [OwnedToy(item: MergeItem(chain: .cloth, level: 4), usesLeft: 3)]
        let store = DiaryAppStore(
            repository: FlakySaveRepository(initialState: initial),
            adService: MockRewardedAdService(),
            clock: { noon },
            calendar: utcCal
        )
        try await bootstrapReady(store)
        XCTAssertEqual(store.state.primaryCat.level, 3, "Precondition: Xiaoju starts at Lv.3 kitten before feeding")
        store.feedCat(at: 0)
        XCTAssertEqual(store.state.primaryCat.level, 4, "Feeding should level up Xiaoju to Lv.4 junior")
        XCTAssertEqual(store.xiaojuInteraction?.kind, .eat)
        XCTAssertEqual(store.xiaojuInteraction?.lockedStage, .kitten, "Locked stage must stay kitten for duration of active eat animation")

        // Playing a toy switches interaction cleanly to .play with current (.junior) locked stage.
        store.playWithToy(at: 0)
        XCTAssertEqual(store.xiaojuInteraction?.kind, .play)
        XCTAssertEqual(store.xiaojuInteraction?.lockedStage, .junior)

        // Reduce Motion disables continuous interaction animation and falls back cleanly to happy pose.
        store.setReduceMotion(true)
        XCTAssertNil(store.xiaojuInteraction)
        store.feedCat(at: 0)
        XCTAssertNil(store.xiaojuInteraction)
        XCTAssertEqual(store.displayedPose(for: .primary), .happy)
    }

    func testM2ShareContentExhaustiveOfflineNotesRareTitlesAndSessionLifecycle() async throws {
        let savedLang = GameLocalization.shared.language
        let savedNames = GameLocalization.shared.customCatNames
        defer {
            GameLocalization.shared.language = savedLang
            GameLocalization.shared.customCatNames = savedNames
        }

        let allNoteKeys = DiaryCatalog.offlineNotes.map(\.id) + DiaryFestival.def(for: .christmas).offlineNotes.map(\.id)
        XCTAssertEqual(allNoteKeys.count, 35)
        let enSecondPersonRegex = try NSRegularExpression(
            pattern: #"\byou(r|rs|rself|rselves|['’]re|['’]ve|['’]d|['’]ll)?\b"#,
            options: [.caseInsensitive]
        )

        // 1. Exhaustive verification of all 35 offline notes across ZH, ZHT, and EN.
        GameLocalization.shared.customCatNames = [:]
        for lang in GameLanguage.allCases {
            GameLocalization.shared.language = lang
            let defaultCat = GameStrings.catName(.xiaoju)
            for key in allNoteKeys {
                let shared = GameStrings.offlineNoteShareTitle(key)
                switch lang {
                case .simplifiedChinese, .traditionalChinese:
                    XCTAssertTrue(shared.hasPrefix("我家\(defaultCat)今天"), "[\(lang.rawValue)] \(key) -> \(shared)")
                    XCTAssertFalse(shared.contains("今天今天"), "[\(lang.rawValue)] \(key) duplicated 今天 -> \(shared)")
                    XCTAssertFalse(shared.contains("你"), "[\(lang.rawValue)] \(key) still contains 你 -> \(shared)")
                    XCTAssertFalse(shared.contains("妳"), "[\(lang.rawValue)] \(key) still contains 妳 -> \(shared)")
                    XCTAssertFalse(shared.contains("您"), "[\(lang.rawValue)] \(key) still contains 您 -> \(shared)")
                case .english:
                    XCTAssertTrue(shared.hasPrefix("Today \(defaultCat) "), "[en] \(key) -> \(shared)")
                    let nsRange = NSRange(shared.startIndex..<shared.endIndex, in: shared)
                    XCTAssertNil(
                        enSecondPersonRegex.firstMatch(in: shared, options: [], range: nsRange),
                        "[en] \(key) still contains second-person pronoun -> \(shared)"
                    )
                }
            }
        }

        // 2. Adversarial custom cat names ("小你", "You", "%@%d") never get pronoun-mutated or trigger format specifier traps.
        GameLocalization.shared.language = .simplifiedChinese
        GameLocalization.shared.customCatNames = [.xiaoju: "小你100%@", .xueqiu: "雪你%d"]
        XCTAssertEqual(
            GameStrings.offlineNoteShareTitle("note.01"),
            "我家小你100%@今天把我的拖鞋推到了沙发底下"
        )
        XCTAssertEqual(
            GameStrings.photoShareTitle("photo_daily_03"),
            "小你100%@的日记：深夜跑酷（稀有瞬间）"
        )
        XCTAssertEqual(
            GameStrings.photoShareTitle("photo_toy_01"),
            "小你100%@的日记：抱住小布球"
        )
        XCTAssertEqual(
            GameStrings.photoShareTitle("photo_xq_12"),
            "雪你%d的日记：月下白猫（稀有瞬间）"
        )
        XCTAssertEqual(
            GameStrings.photoShareTitle("photo_duo_01"),
            "雪你%d与小你100%@：挤进一个纸箱"
        )
        XCTAssertFalse(GameStrings.photoShareTitle("photo_toy_01").contains("稀有瞬间"))
        XCTAssertEqual(GameStrings.photoRevealSubtitle("photo_daily_03"), "很少有人拍到这一幕")
        XCTAssertEqual(GameStrings.photoRevealSubtitle("photo_toy_01"), "新的一页日记")

        GameLocalization.shared.language = .english
        GameLocalization.shared.customCatNames = [.xiaoju: "You%@"]
        XCTAssertEqual(
            GameStrings.offlineNoteShareTitle("note.01"),
            "Today You%@ pushed my slipper all the way under the sofa"
        )
        XCTAssertEqual(
            GameStrings.photoShareTitle("photo_daily_01"),
            "You%@'s Diary: Dawn Stretch (Rare Moment)"
        )
        XCTAssertEqual(GameStrings.photoRevealSubtitle("photo_daily_01"), "Few ever catch a moment like this")

        // 3. Session lifecycle, tutorial guard, midnight / clock-rollback expiry, non-persistence, and zero-reward invariant.
        GameLocalization.shared.language = .simplifiedChinese
        GameLocalization.shared.customCatNames = [:]

        var utcCal = Calendar(identifier: .gregorian)
        utcCal.timeZone = try XCTUnwrap(TimeZone(secondsFromGMT: 0))
        var comps = DateComponents()
        comps.calendar = utcCal
        comps.timeZone = utcCal.timeZone
        comps.year = 2026
        comps.month = 11
        comps.day = 16
        comps.hour = 23
        comps.minute = 55
        let day1Late = try XCTUnwrap(comps.date)
        let clock = MutableTestClock(day1Late)

        // 3a. During tutorial, returning after >= 30m must NOT record an unseen offline note (explicit language independent of host locale).
        var tutorialState = DiaryGameState.fresh(now: DayClock.epochMs(day1Late), calendar: utcCal)
        tutorialState.settings.language = .simplifiedChinese
        tutorialState.home.lastVisitAt = DayClock.epochMs(day1Late) - 2 * DiaryBalance.default.home.offlineNoteAfterMs
        let tutorialStore = DiaryAppStore(
            repository: FlakySaveRepository(initialState: tutorialState),
            adService: MockRewardedAdService(),
            clock: { clock.now },
            calendar: utcCal
        )
        await tutorialStore.bootstrap()
        tutorialStore.enterDiary()
        XCTAssertTrue(tutorialStore.state.tutorialActive)
        XCTAssertNil(tutorialStore.offlineNoteID)
        XCTAssertEqual(tutorialStore.homeShareTitle, "来看看我家小橘今天又做了什么")
        XCTAssertEqual(
            GameStrings.offlineNoteShareTitle("note.24"),
            "我家小橘今天窝在窗外路灯的光影边打了个哈欠"
        )

        // 3b. Post-tutorial: before seeing an offline note, homeShareTitle uses defaultHomeShareTitle.
        var postState = DiaryGameState.fresh(now: DayClock.epochMs(day1Late), calendar: utcCal)
        postState.tutorialActive = false
        postState.settings.language = .simplifiedChinese
        postState.primaryCat.customName = "橘座"
        postState.home.lastVisitAt = DayClock.epochMs(day1Late) // 0ms away -> no note yet
        let repo = FlakySaveRepository(initialState: postState)
        let store = DiaryAppStore(
            repository: repo,
            adService: MockRewardedAdService(),
            clock: { clock.now },
            calendar: utcCal
        )
        try await bootstrapReady(store)
        XCTAssertNil(store.offlineNoteID)
        XCTAssertEqual(store.homeShareTitle, "来看看我家橘座今天又做了什么")

        // Leave Home to Workshop, stay away >= 30m on the SAME day (rewind clock to 22:00 then return at 23:55).
        let earlierSameDay = day1Late.addingTimeInterval(-90 * 60)
        clock.now = earlierSameDay
        store.switchScreen(to: .workshop)
        clock.now = day1Late
        store.switchScreen(to: .home)
        let firstNoteID = try XCTUnwrap(store.offlineNoteID)
        XCTAssertTrue(store.showingOfflineNote)
        let expectedNoteTitle = GameStrings.offlineNoteShareTitle(firstNoteID)
        XCTAssertEqual(store.homeShareTitle, expectedNoteTitle)
        XCTAssertTrue(store.homeShareTitle.hasPrefix("我家橘座今天"))

        // Closing the note card and making a short (< 30m) Workshop round-trip keeps today's note share title.
        store.toggleOfflineNote()
        XCTAssertFalse(store.showingOfflineNote)
        XCTAssertEqual(store.offlineNoteID, firstNoteID)
        store.switchScreen(to: .workshop)
        clock.now = day1Late.addingTimeInterval(60)
        store.switchScreen(to: .home)
        XCTAssertEqual(store.offlineNoteID, firstNoteID)
        XCTAssertEqual(store.homeShareTitle, expectedNoteTitle)

        // 3c. Zero-reward invariant: reading share titles and rendering PolaroidPostcardView must not mutate game state.
        try await waitUntil { !store.isSaving }
        let stateSnapshotBeforeShare = store.state
        _ = store.homeShareTitle
        _ = GameStrings.photoShareTitle("photo_daily_03")
        let postcard = PolaroidPostcardView(
            photoID: "photo_daily_03",
            title: GameStrings.photoTitle("photo_daily_03"),
            caption: GameStrings.photoCaption("photo_daily_03"),
            capturedAt: DayClock.epochMs(day1Late),
            createdAt: store.state.createdAt,
            calendar: utcCal
        )
        let renderer = ImageRenderer(content: postcard)
        renderer.scale = 2.0
        XCTAssertNotNil(renderer.uiImage)
        XCTAssertEqual(store.state, stateSnapshotBeforeShare, "Sharing / rendering postcards must grant zero rewards and never mutate state")

        // 3d. Cold relaunch from persisted save starts with nil offlineNoteID (session-only, never stored in save).
        let persisted = try await repo.loadOrCreate(now: day1Late)
        var relaunchState = persisted
        relaunchState.home.lastVisitAt = DayClock.epochMs(day1Late)
        let relaunchedStore = DiaryAppStore(
            repository: FlakySaveRepository(initialState: relaunchState),
            adService: MockRewardedAdService(),
            clock: { day1Late },
            calendar: utcCal
        )
        try await bootstrapReady(relaunchedStore)
        XCTAssertNil(relaunchedStore.offlineNoteID)
        XCTAssertEqual(relaunchedStore.homeShareTitle, "来看看我家橘座今天又做了什么")

        // 3e. Midnight expiry BEFORE refreshDayIfNeeded runs — and dialing clock back to yesterday must NOT resurrect expired note or popup.
        store.toggleOfflineNote() // re-open note card so showingOfflineNote == true right before midnight
        XCTAssertTrue(store.showingOfflineNote)
        let day2Early = day1Late.addingTimeInterval(10 * 60) // 00:05 next day
        clock.now = day2Early
        XCTAssertEqual(store.homeShareTitle, "来看看我家橘座今天又做了什么")
        XCTAssertNil(store.offlineNoteID)
        XCTAssertFalse(store.showingOfflineNote)
        clock.now = day1Late // rollback to 23:55 yesterday
        XCTAssertNil(store.offlineNoteID, "Once midnight passed, yesterday's offline note must stay expired even on clock rollback")
        XCTAssertFalse(store.showingOfflineNote)
        XCTAssertEqual(store.homeShareTitle, "来看看我家橘座今天又做了什么")
        // Visiting Home while rolled back on an already-passed day must also refuse to surface a yesterday note.
        store.switchScreen(to: .workshop)
        clock.now = day1Late.addingTimeInterval(2 * 60) // 23:57 yesterday
        store.switchScreen(to: .home)
        XCTAssertNil(store.offlineNoteID)
        XCTAssertFalse(store.showingOfflineNote)

        // 3f. Receiving a fresh note on Day 2, testing backward clock rollback (both cross-day and earlier-same-day), then Day 3 rollover & resetProgress.
        clock.now = day2Early
        store.switchScreen(to: .workshop)
        let day2Noon = day2Early.addingTimeInterval(3 * 3600)
        clock.now = day2Noon
        store.switchScreen(to: .home)
        XCTAssertNotNil(store.offlineNoteID)
        XCTAssertTrue(store.showingOfflineNote)
        XCTAssertTrue(store.homeShareTitle.hasPrefix("我家橘座今天"))

        // Rolling clock backward earlier than receivedAtMs (or to an earlier day) permanently expires that note; returning to day2Noon must NOT revive it.
        clock.now = day1Late
        XCTAssertNil(store.offlineNoteID)
        XCTAssertFalse(store.showingOfflineNote)
        clock.now = day2Noon.addingTimeInterval(60)
        XCTAssertNil(store.offlineNoteID, "Expired note after backward clock rollback must not reappear when clock returns")
        XCTAssertFalse(store.showingOfflineNote)
        XCTAssertEqual(store.homeShareTitle, "来看看我家橘座今天又做了什么")

        // Earn another valid note later on Day 2, then background at midnight on Workshop + rollback -> still expired.
        store.switchScreen(to: .workshop)
        let day2Afternoon = day2Noon.addingTimeInterval(2 * 3600)
        clock.now = day2Afternoon
        store.switchScreen(to: .home)
        XCTAssertNotNil(store.offlineNoteID)
        store.switchScreen(to: .workshop)

        let day3Early = day2Noon.addingTimeInterval(22 * 3600) // 03:05 + 22h = 01:05 on Day 3
        clock.now = day3Early
        store.setForeground(false) // backgrounded on Workshop after midnight without calling refreshDayIfNeeded first
        clock.now = day2Afternoon // rollback to Day 2 while in background
        store.setForeground(true)
        XCTAssertNil(store.offlineNoteID)
        XCTAssertFalse(store.showingOfflineNote)
        XCTAssertEqual(store.homeShareTitle, "来看看我家橘座今天又做了什么")

        clock.now = day3Early
        XCTAssertTrue(store.refreshDayIfNeeded())
        XCTAssertNil(store.offlineNoteID)
        XCTAssertFalse(store.showingOfflineNote)
        XCTAssertEqual(store.homeShareTitle, "来看看我家橘座今天又做了什么")

        // Receive one more note on Day 3, then resetProgress -> resets immediately to default Xiaoju homeShareTitle.
        store.switchScreen(to: .workshop)
        clock.now = day3Early.addingTimeInterval(2 * 3600)
        store.switchScreen(to: .home)
        XCTAssertNotNil(store.offlineNoteID)
        store.resetProgress()
        XCTAssertNil(store.offlineNoteID)
        XCTAssertEqual(store.homeShareTitle, "来看看我家小橘今天又做了什么")
    }

    func testM25UIUXRedesignContrastTutorialContinuityBoardA11yAndLayoutBounds() throws {
        let savedLang = GameLocalization.shared.language
        defer { GameLocalization.shared.language = savedLang }

        // 1. WCAG 2.1 AA contrast (>= 4.5:1) across BOTH Light and Dark appearances.
        func relativeLuminance(_ color: UIColor) -> CGFloat {
            var r: CGFloat = 0, g: CGFloat = 0, b: CGFloat = 0, a: CGFloat = 0
            XCTAssertTrue(color.getRed(&r, green: &g, blue: &b, alpha: &a))
            func linearize(_ c: CGFloat) -> CGFloat {
                c <= 0.03928 ? (c / 12.92) : pow((c + 0.055) / 1.055, 2.4)
            }
            return 0.2126 * linearize(r) + 0.7152 * linearize(g) + 0.0722 * linearize(b)
        }
        func contrastRatio(_ fg: Color, on bg: Color, style: UIUserInterfaceStyle) -> CGFloat {
            let traits = UITraitCollection(userInterfaceStyle: style)
            let l1 = relativeLuminance(UIColor(fg).resolvedColor(with: traits))
            let l2 = relativeLuminance(UIColor(bg).resolvedColor(with: traits))
            let lighter = max(l1, l2)
            let darker = min(l1, l2)
            return (lighter + 0.05) / (darker + 0.05)
        }

        for style: UIUserInterfaceStyle in [.light, .dark] {
            let mode = style == .dark ? "dark" : "light"
            for (surfaceName, surface) in [
                ("paper", RoomTheme.paper),
                ("cream", RoomTheme.cream),
                ("warmIvory", RoomTheme.warmIvory),
                ("recessedLinen", RoomTheme.recessedLinen),
                ("track", RoomTheme.track),
                ("chipBg", RoomTheme.chipBg),
                ("polaroidPaper", RoomTheme.polaroidPaper),
            ] {
                XCTAssertGreaterThanOrEqual(
                    contrastRatio(RoomTheme.ink, on: surface, style: style), 4.5,
                    "[\(mode)] ink on \(surfaceName) must meet WCAG AA 4.5:1"
                )
                XCTAssertGreaterThanOrEqual(
                    contrastRatio(RoomTheme.secondary, on: surface, style: style), 4.5,
                    "[\(mode)] secondary on \(surfaceName) must meet WCAG AA 4.5:1"
                )
            }
            XCTAssertGreaterThanOrEqual(contrastRatio(.white, on: RoomTheme.matInk, style: style), 4.5, "[\(mode)] white on matInk badge")
            XCTAssertGreaterThanOrEqual(contrastRatio(RoomTheme.coralDeep, on: RoomTheme.paper, style: style), 4.5, "[\(mode)] coralDeep on paper")
            XCTAssertGreaterThanOrEqual(contrastRatio(RoomTheme.coralDeep, on: RoomTheme.cream, style: style), 4.5, "[\(mode)] coralDeep on cream")
            XCTAssertGreaterThanOrEqual(contrastRatio(RoomTheme.coralDeep, on: RoomTheme.paleCoral, style: style), 4.5, "[\(mode)] coralDeep on paleCoral")
            XCTAssertGreaterThanOrEqual(contrastRatio(RoomTheme.darkMint, on: RoomTheme.paleMint, style: style), 4.5, "[\(mode)] darkMint on paleMint")
            XCTAssertGreaterThanOrEqual(contrastRatio(RoomTheme.festiveBerryText, on: RoomTheme.festivePaper, style: style), 4.5, "[\(mode)] festiveBerryText on festivePaper")
            XCTAssertGreaterThanOrEqual(contrastRatio(.white, on: RoomTheme.coral, style: style), 4.5, "[\(mode)] white on coral CTA")
            XCTAssertGreaterThanOrEqual(contrastRatio(.white, on: RoomTheme.mint, style: style), 4.5, "[\(mode)] white on mint CTA")
            XCTAssertGreaterThanOrEqual(contrastRatio(.white, on: RoomTheme.festiveBerry, style: style), 4.5, "[\(mode)] white on festiveBerry")
            XCTAssertGreaterThanOrEqual(contrastRatio(.white, on: RoomTheme.festivePine, style: style), 4.5, "[\(mode)] white on festivePine")
            XCTAssertGreaterThanOrEqual(contrastRatio(RoomTheme.rareBadgeInk, on: RoomTheme.rareBadgeFill, style: style), 6.0, "[\(mode)] rareBadgeInk on rareBadgeFill")
        }

        // 2. Tutorial cross-screen continuity on Home & Workshop.
        XCTAssertEqual(HomeView.homeTutorialMessageKey(for: .meet), "tutorial.meet")
        XCTAssertEqual(HomeView.homeTutorialMessageKey(for: .gather), "tutorial.goWorkshop")
        XCTAssertEqual(HomeView.homeTutorialMessageKey(for: .merge), "tutorial.goWorkshop")
        XCTAssertEqual(HomeView.homeTutorialMessageKey(for: .bringHome), "tutorial.goWorkshop")
        XCTAssertEqual(HomeView.homeTutorialMessageKey(for: .play), "tutorial.play")

        XCTAssertFalse(HomeView.canEnterWorkshopFromHome(tutorialActive: true, step: .meet))
        XCTAssertFalse(HomeView.canEnterWorkshopFromHome(tutorialActive: true, step: .play))
        XCTAssertFalse(HomeView.canEnterWorkshopFromHome(tutorialActive: true, step: .finish))
        XCTAssertTrue(HomeView.canEnterWorkshopFromHome(tutorialActive: true, step: .gather))
        XCTAssertTrue(HomeView.canEnterWorkshopFromHome(tutorialActive: true, step: .merge))
        XCTAssertTrue(HomeView.canEnterWorkshopFromHome(tutorialActive: true, step: .bringHome))
        XCTAssertTrue(HomeView.canEnterWorkshopFromHome(tutorialActive: false, step: .meet))

        XCTAssertEqual(WorkshopView.workshopTutorialMessageKey(for: .meet), "tutorial.goHome")
        XCTAssertEqual(WorkshopView.workshopTutorialMessageKey(for: .play), "tutorial.goHome")
        XCTAssertEqual(WorkshopView.workshopTutorialMessageKey(for: .finish), "tutorial.goHome")
        XCTAssertEqual(WorkshopView.workshopTutorialMessageKey(for: .gather), "tutorial.gather")
        XCTAssertEqual(WorkshopView.workshopTutorialMessageKey(for: .merge), "tutorial.merge")
        XCTAssertEqual(WorkshopView.workshopTutorialMessageKey(for: .bringHome), "tutorial.bringHome")

        // 3. Merge board VoiceOver cell labels across all 3 supported languages.
        let clothBall = MergeItem(chain: .cloth, level: 3)
        GameLocalization.shared.language = .simplifiedChinese
        XCTAssertEqual(
            WorkshopView.boardCellAccessibilityLabel(row: 0, col: 0, item: nil, isTarget: false, isSelected: false),
            "第 1 行第 1 列，空格"
        )
        XCTAssertEqual(
            WorkshopView.boardCellAccessibilityLabel(row: 1, col: 4, item: clothBall, isTarget: true, isSelected: true),
            "第 2 行第 5 列，小布球，3 级 · 订单需要 · 已选中"
        )
        GameLocalization.shared.language = .traditionalChinese
        XCTAssertEqual(
            WorkshopView.boardCellAccessibilityLabel(row: 6, col: 5, item: nil, isTarget: false, isSelected: false),
            "第 7 行第 6 列，空格"
        )
        GameLocalization.shared.language = .english
        XCTAssertEqual(
            WorkshopView.boardCellAccessibilityLabel(row: 2, col: 1, item: clothBall, isTarget: true, isSelected: false),
            "Row 3, column 2, Cloth Ball, level 3 · Needed for order"
        )

        // 4. Workshop canvas layout never collides with top HUD + order strips or bottom craft dock across device classes.
        let viewports: [(CGSize, CGFloat, CGFloat)] = [
            (CGSize(width: 375, height: 667), 20, 0),    // iPhone SE
            (CGSize(width: 375, height: 812), 47, 34),   // Compact notch iPhone
            (CGSize(width: 393, height: 852), 59, 34),   // Standard iPhone
            (CGSize(width: 1180, height: 820), 24, 20),  // iPad landscape
        ]
        for (size, safeTop, safeBottom) in viewports {
            for headerH: CGFloat in [64, 96, 102, 134, 140, 172] {
                let frame = SceneCanvasLayout.workshopFrame(
                    in: size,
                    safeTop: safeTop,
                    safeBottom: safeBottom,
                    headerHeight: headerH
                )
                let matRect = SceneCanvasLayout.subrect(
                    of: frame,
                    left: SceneCanvasLayout.workshopMat.left,
                    top: SceneCanvasLayout.workshopMat.top,
                    right: SceneCanvasLayout.workshopMat.right,
                    bottom: SceneCanvasLayout.workshopMat.bottom
                )
                XCTAssertGreaterThanOrEqual(
                    matRect.minY, safeTop + 48 + headerH + 8 - 0.5,
                    "Mat top overlapped header for \(size) headerH=\(headerH)"
                )
                XCTAssertLessThanOrEqual(
                    matRect.maxY, size.height - max(10, safeBottom) - 82 + 0.5,
                    "Mat bottom overlapped craft dock for \(size) headerH=\(headerH)"
                )
            }
        }

        // 5. Exported PolaroidPostcardView stays warm cream daylight paper even when rendered inside Dark Mode.
        var utcCal = Calendar(identifier: .gregorian)
        utcCal.timeZone = try XCTUnwrap(TimeZone(secondsFromGMT: 0))
        let darkWrappedPostcard = PolaroidPostcardView(
            photoID: "photo_daily_01",
            title: "Dawn Stretch",
            caption: "Morning sun",
            capturedAt: 1_763_300_000_000,
            createdAt: 1_763_200_000_000,
            calendar: utcCal
        )
        .environment(\.colorScheme, .dark)
        let renderer = ImageRenderer(content: darkWrappedPostcard)
        renderer.scale = 1.0
        let cgImage = try XCTUnwrap(renderer.uiImage?.cgImage)
        let data = try XCTUnwrap(cgImage.dataProvider?.data)
        let ptr = CFDataGetBytePtr(data)!
        // Sample corner paper pixel at (8, 8): RGBA / BGRA channels must all be warm light (> 210 / 255).
        let pixelOffset = (8 * cgImage.bytesPerRow) + (8 * (cgImage.bitsPerPixel / 8))
        XCTAssertGreaterThan(ptr[pixelOffset], 210)
        XCTAssertGreaterThan(ptr[pixelOffset + 1], 210)
        XCTAssertGreaterThan(ptr[pixelOffset + 2], 210)

        // 6. RoomTheme fonts respond natively to SwiftUI `DynamicTypeSize` environment overrides while keeping the 11pt floor.
        func measuredSize<V: View>(_ view: V, at size: DynamicTypeSize) -> CGSize {
            let host = UIHostingController(rootView: view.environment(\.dynamicTypeSize, size).fixedSize())
            return host.sizeThatFits(in: CGSize(width: 2000, height: 2000))
        }
        let bodyLarge = measuredSize(Text("This is a diary caption").font(RoomTheme.bodyFont), at: .large)
        let bodyAX5 = measuredSize(Text("This is a diary caption").font(RoomTheme.bodyFont), at: .accessibility5)
        XCTAssertGreaterThan(bodyAX5.width, bodyLarge.width * 1.5, "RoomTheme.bodyFont must scale width under SwiftUI DynamicTypeSize")
        XCTAssertGreaterThan(bodyAX5.height, bodyLarge.height * 1.5, "RoomTheme.bodyFont must scale height under SwiftUI DynamicTypeSize")

        let badgeLarge = measuredSize(Text("Lv.8").font(RoomTheme.badgeFont), at: .large)
        let badgeAX5 = measuredSize(Text("Lv.8").font(RoomTheme.badgeFont), at: .accessibility5)
        XCTAssertGreaterThanOrEqual(badgeLarge.height, 13.0, "RoomTheme.badgeFont must honor the 11pt HIG floor at default size")
        XCTAssertGreaterThan(badgeAX5.height, badgeLarge.height * 1.25, "RoomTheme.badgeFont must scale with SwiftUI DynamicTypeSize")
    }

    func testIsItemNeededForOrdersCoversUnpinnedActiveWeekendFestivalAndReservedCells() async throws {
        var utcCal = Calendar(identifier: .gregorian)
        utcCal.timeZone = try XCTUnwrap(TimeZone(secondsFromGMT: 0))
        let now = try XCTUnwrap(utcCal.date(from: DateComponents(year: 2026, month: 12, day: 20, hour: 12))) // Sunday in Christmas window
        let nowMs = DayClock.epochMs(now)

        let clothBall = MergeItem(chain: .cloth, level: 3)
        var state = DiaryGameState.fresh(now: nowMs, calendar: utcCal)
        state.tutorialActive = false
        state.primaryCat.level = 7
        state.board.cells[0] = clothBall
        state.orders.active = [
            CustomerOrder(id: "ord_std", customer: .ajian, items: [clothBall], wage: 10)
        ]
        DiaryOrders.syncWeekendOrder(&state)
        state.target = nil

        let repo = FlakySaveRepository(initialState: state)
        let store = DiaryAppStore(
            repository: repo,
            adService: MockRewardedAdService(),
            clock: { now },
            calendar: utcCal
        )
        try await bootstrapReady(store)
        XCTAssertNil(store.state.target)

        let weekendItem = try XCTUnwrap(store.displayedWeekendOrder?.items.first)
        let festItem = try XCTUnwrap(store.displayedFestivalOrder?.items.first)
        let neededSet = Set(
            store.state.orders.active.flatMap(\.items)
                + (store.displayedWeekendOrder?.items ?? [])
                + (store.displayedFestivalOrder?.items ?? [])
        )
        let candidates = [
            MergeItem(chain: .wood, level: 1),
            MergeItem(chain: .garden, level: 1),
            MergeItem(chain: .food, level: 1),
            MergeItem(chain: .cloth, level: 1),
        ]
        let unrelatedItem = try XCTUnwrap(candidates.first { !neededSet.contains($0) })

        // Active, weekend, and festival order items report needed even when `state.target == nil`.
        XCTAssertTrue(store.isItemNeededForOrders(clothBall, cellIndex: 0))
        XCTAssertTrue(store.isItemNeededForOrders(weekendItem))
        XCTAssertTrue(store.isItemNeededForOrders(festItem))
        XCTAssertFalse(store.isItemNeededForOrders(unrelatedItem))

        // Pinning a sub-component marks it needed too.
        store.setTarget(item: unrelatedItem)
        XCTAssertTrue(store.isItemNeededForOrders(unrelatedItem))

        // While an order delivery save is in flight, its reserved cell is excluded from order-needed announcements.
        await repo.setSavePaused(true)
        store.deliverOrder("ord_std")
        XCTAssertTrue(store.isCellReserved(0))
        XCTAssertFalse(store.isItemNeededForOrders(clothBall, cellIndex: 0))
        await repo.setSavePaused(false)
        try await waitUntil { !store.isSaving }
    }

    func testM3RoomCardSnapshotFurnitureShareMilestoneCollageAndZeroRewardInvariant() async throws {
        let savedLang = GameLocalization.shared.language
        defer { GameLocalization.shared.language = savedLang }

        var utcCal = Calendar(identifier: .gregorian)
        utcCal.timeZone = try XCTUnwrap(TimeZone(secondsFromGMT: 0))
        let noon = try XCTUnwrap(utcCal.date(from: DateComponents(year: 2026, month: 5, day: 16, hour: 12)))
        let clock = MutableTestClock(noon)
        let nowMs = DayClock.epochMs(noon)

        var initial = DiaryGameState.fresh(now: nowMs, calendar: utcCal)
        initial.tutorialActive = false
        initial.settings.language = .simplifiedChinese
        initial.primaryCat.level = 8
        initial.primaryCat.customName = "橘座"
        initial.primaryCat.satiety = 85
        initial.primaryCat.mood = 90
        var xq = DiaryCatState(id: .xueqiu, now: nowMs)
        xq.level = 5
        xq.satiety = 85
        xq.mood = 85
        initial.cats[.xueqiu] = xq
        initial.home.activeSkin = .honey
        initial.home.furnitureOwned = [.sofaCover, .wallShelf]
        initial.home.layout = [
            PlacedFurniture(id: .wallShelf, room: .livingroom, x: 0.35, bottom: 0.32, flip: false),
            PlacedFurniture(id: .sofaCover, room: .livingroom, x: 0.72, bottom: 0.62, flip: true),
        ]
        // Seed 17 core photos (including all daily photos and placed furniture photos so `visitHome` adds 0 core photos during bootstrap) + 1 extra photo.
        var seededCore = DiaryCatalog.photos.filter { $0.category == .daily }.map(\.id) + ["photo_furn_sofa_cover", "photo_furn_wall_shelf"]
        for id in DiaryCatalog.photos.map(\.id) where !seededCore.contains(id) && id != "photo_furn_window_cushion" {
            if seededCore.count == DiaryMilestones.diaryHalfThreshold - 1 { break }
            seededCore.append(id)
        }
        for id in seededCore {
            initial.addPhoto(id, now: nowMs)
        }
        initial.addPhoto("photo_xq_01", now: nowMs)
        initial.coins = 2_000

        let repo = FlakySaveRepository(initialState: initial)
        let store = DiaryAppStore(
            repository: repo,
            adService: MockRewardedAdService(),
            clock: { clock.now },
            calendar: utcCal
        )
        store.forcedXueqiuHangout = .follow
        try await bootstrapReady(store)

        // 1. RoomStageSnapshotData captures skin, layer-sorted furniture (wall before floor), Xiaoju stage, and Xueqiu room rules.
        let livingSnap = store.roomStageSnapshot(for: .livingroom, featuredFurniture: .wallShelf)
        XCTAssertEqual(livingSnap.activeSkin, .honey)
        XCTAssertEqual(livingSnap.placedFurniture.map(\.id), [.wallShelf, .sofaCover])
        XCTAssertEqual(livingSnap.placedFurniture.last?.flip, true)
        XCTAssertEqual(livingSnap.xiaojuStage, .adult)
        XCTAssertEqual(livingSnap.xiaojuPose, .idle)
        XCTAssertTrue(livingSnap.showsXueqiu)
        XCTAssertEqual(livingSnap.featuredFurniture, .wallShelf)

        let entranceSnap = store.roomStageSnapshot(for: .entrance)
        XCTAssertEqual(entranceSnap.xiaojuStage, .adult)
        XCTAssertFalse(entranceSnap.showsXueqiu, "Following Xueqiu stays behind when framing Entrance")

        // 2. Personalized trilingual milestone collage titles & share titles.
        GameLocalization.shared.language = .simplifiedChinese
        XCTAssertEqual(GameStrings.milestoneCardTitle(.diaryHalf), "橘座的日记 · 上半本")
        XCTAssertEqual(GameStrings.milestoneShareTitle(.diaryFull), "我把橘座的日记全部收齐了")
        XCTAssertEqual(GameStrings.milestoneCardTitle(.maxLevel), "和橘座最亲近的人")
        GameLocalization.shared.language = .english
        XCTAssertEqual(GameStrings.milestoneCardTitle(.diaryHalf), "橘座's Diary · Part I")
        XCTAssertEqual(GameStrings.milestoneShareTitle(.maxLevel), "Reached max bond with 橘座!")
        GameLocalization.shared.language = .simplifiedChinese

        // 3. HD 5:4 (@2x = 1000x800) ImageRenderer exports for Room Card and Milestone Collage keep daylight cream paper.
        let stateBeforeExport = store.state
        store.activeSheet = .roomCard
        let roomImage = try XCTUnwrap(
            HomeRoomCardPosterView.renderUIImage(
                snapshot: livingSnap,
                primaryCatName: GameStrings.catName(.primary),
                bondLevel: store.state.primaryCat.level,
                photosCollected: store.photoProgress.got,
                photosTotal: store.photoProgress.total
            )
        )
        let roomCG = try XCTUnwrap(roomImage.cgImage)
        XCTAssertEqual(roomCG.width, 1000)
        XCTAssertEqual(roomCG.height, 800)

        for count in [0, 1, 4] {
            let ids = Array(store.collagePhotoIDs.suffix(count))
            let collageImage = try XCTUnwrap(
                MilestoneCollagePosterView.renderUIImage(
                    milestone: count == 0 ? .maxLevel : .diaryHalf,
                    photoIDs: ids,
                    bondLevel: 10,
                    catStage: .adult,
                    photosCollected: 18,
                    photosTotal: DiaryMilestones.corePhotoTotal,
                    date: noon,
                    calendar: utcCal
                )
            )
            let cg = try XCTUnwrap(collageImage.cgImage)
            XCTAssertEqual(cg.width, 1000)
            XCTAssertEqual(cg.height, 800)
        }
        store.activeSheet = nil
        XCTAssertEqual(store.state, stateBeforeExport, "Opening room card sheet and rendering M3 keepsakes must grant zero rewards and never mutate state")

        // 4. Buying the 18th core photo furniture (`windowCushion`) from Shop auto-closes Shop, queues `photo_furn_window_cushion`, then auto-pops `.diaryHalf` once dismissed.
        XCTAssertEqual(store.photoProgress.got, DiaryMilestones.diaryHalfThreshold - 1)
        store.activeSheet = .shop
        store.buyFurniture(.windowCushion, quoted: 120)
        try await waitUntil { !store.isSaving }
        XCTAssertNil(store.activeSheet)
        XCTAssertEqual(store.photoQueue, ["photo_furn_window_cushion", "photo_xq_08"])
        XCTAssertEqual(store.currentPhotoModalID, "photo_furn_window_cushion")
        XCTAssertNil(store.milestoneModal, "Collage milestone waits until all queued photo reveal modals are dismissed")
        store.dismissCurrentPhotoModal()
        XCTAssertEqual(store.currentPhotoModalID, "photo_xq_08")
        XCTAssertNil(store.milestoneModal)
        store.dismissCurrentPhotoModal()
        XCTAssertEqual(store.milestoneModal, .diaryHalf, "Crossing 18/36 core photos auto-presents diaryHalf collage card")
        store.dismissMilestoneModal()
        XCTAssertNil(store.milestoneModal)

        // Re-opening from Diary badge works repeatedly without mutating state.
        store.showMilestone(.diaryHalf)
        XCTAssertEqual(store.milestoneModal, .diaryHalf)
        store.dismissMilestoneModal()

        // 5. P3 #1 regression: sequential furniture purchases across rooms while save is paused
        // (`catBed` in Bedroom then `windowCushion` / `foodBowl` in Living Room) keep following Xueqiu
        // ONLY in her actual active room (Living Room), never duplicating her into the queued Bedroom card.
        await repo.setSavePaused(true)
        store.buyFurniture(.catBed, quoted: 280)
        store.buyFurniture(.foodBowl, quoted: 250)
        await repo.setSavePaused(false)
        try await waitUntil { !store.isSaving }

        XCTAssertEqual(store.activeRoom, .livingroom)
        XCTAssertEqual(store.xueqiuRoom, .livingroom)
        XCTAssertEqual(store.currentPhotoModalID, "photo_furn_cat_bed")
        let queuedBedroomSnap = store.roomStageSnapshot(for: .bedroom, featuredFurniture: .catBed)
        let activeLivingSnap = store.roomStageSnapshot(for: .livingroom, featuredFurniture: .foodBowl)
        XCTAssertFalse(queuedBedroomSnap.showsXueqiu, "Following Xueqiu in Living Room must not appear in Bedroom share card")
        XCTAssertTrue(activeLivingSnap.showsXueqiu, "Following Xueqiu appears in her actual Living Room")
        while store.currentPhotoModalID != nil {
            store.dismissCurrentPhotoModal()
        }

        // 6. P3 #2 regression: localized Room Card VoiceOver summary announces room, resident cats, bond, and diary count.
        GameLocalization.shared.language = .simplifiedChinese
        let livingPosterZH = HomeRoomCardPosterView(
            snapshot: activeLivingSnap,
            primaryCatName: GameStrings.catName(.primary),
            bondLevel: store.state.primaryCat.level,
            photosCollected: store.photoProgress.got,
            photosTotal: store.photoProgress.total
        )
        XCTAssertEqual(livingPosterZH.accessibilitySummary, "客厅，在场猫咪：橘座、雪球，亲密度 8 级，日记 \(store.photoProgress.got)/\(store.photoProgress.total)")
        let bedroomPosterZH = HomeRoomCardPosterView(
            snapshot: queuedBedroomSnap,
            primaryCatName: GameStrings.catName(.primary),
            bondLevel: store.state.primaryCat.level,
            photosCollected: store.photoProgress.got,
            photosTotal: store.photoProgress.total
        )
        XCTAssertEqual(bedroomPosterZH.accessibilitySummary, "卧室，在场猫咪：橘座，亲密度 8 级，日记 \(store.photoProgress.got)/\(store.photoProgress.total)")

        GameLocalization.shared.language = .english
        XCTAssertEqual(
            HomeRoomCardPosterView(
                snapshot: activeLivingSnap,
                primaryCatName: GameStrings.catName(.primary),
                bondLevel: store.state.primaryCat.level,
                photosCollected: store.photoProgress.got,
                photosTotal: store.photoProgress.total
            ).accessibilitySummary,
            "Living Room, cats in room: 橘座 and Snowball, Bond Lv.8, Diary \(store.photoProgress.got)/\(store.photoProgress.total)"
        )
        GameLocalization.shared.language = .simplifiedChinese

        // 7. P2 regression: low floor furniture (`foodBowl` at bottom=0.86 & `bookshelf` at bottom=0.87)
        // must be framed prominently inside the exported 1000x800 `晒晒我家` room card (thousands of changed pixels).
        func differingPixelCount(
            _ a: UIImage,
            _ b: UIImage,
            region: CGRect? = nil,
            minChannelDelta: Int = 24
        ) throws -> (pixels: Int, maxDelta: Int) {
            let cgA = try XCTUnwrap(a.cgImage)
            let cgB = try XCTUnwrap(b.cgImage)
            XCTAssertEqual(cgA.width, cgB.width)
            XCTAssertEqual(cgA.height, cgB.height)
            let bpp = 4
            let bpr = cgA.width * bpp
            var bufA = [UInt8](repeating: 0, count: cgA.height * bpr)
            var bufB = [UInt8](repeating: 0, count: cgB.height * bpr)
            let cs = CGColorSpaceCreateDeviceRGB()
            let info = CGImageAlphaInfo.premultipliedLast.rawValue
            let ctxA = try XCTUnwrap(CGContext(data: &bufA, width: cgA.width, height: cgA.height, bitsPerComponent: 8, bytesPerRow: bpr, space: cs, bitmapInfo: info))
            let ctxB = try XCTUnwrap(CGContext(data: &bufB, width: cgB.width, height: cgB.height, bitsPerComponent: 8, bytesPerRow: bpr, space: cs, bitmapInfo: info))
            ctxA.draw(cgA, in: CGRect(x: 0, y: 0, width: cgA.width, height: cgA.height))
            ctxB.draw(cgB, in: CGRect(x: 0, y: 0, width: cgB.width, height: cgB.height))
            let rect = region ?? CGRect(x: 0, y: 0, width: cgA.width, height: cgA.height)
            let minX = max(0, Int(rect.minX.rounded(.down)))
            let maxX = min(cgA.width, Int(rect.maxX.rounded(.up)))
            let minY = max(0, Int(rect.minY.rounded(.down)))
            let maxY = min(cgA.height, Int(rect.maxY.rounded(.up)))
            var count = 0
            var maxD = 0
            for y in minY..<maxY {
                let rowOffset = y * bpr
                for x in minX..<maxX {
                    let idx = rowOffset + x * bpp
                    let dr = abs(Int(bufA[idx]) - Int(bufB[idx]))
                    let dg = abs(Int(bufA[idx + 1]) - Int(bufB[idx + 1]))
                    let db = abs(Int(bufA[idx + 2]) - Int(bufB[idx + 2]))
                    let d = max(dr, max(dg, db))
                    if d > maxD { maxD = d }
                    if d >= minChannelDelta { count += 1 }
                }
            }
            return (count, maxD)
        }

        for (furnID, room) in [(FurnitureID.foodBowl, RoomID.livingroom), (FurnitureID.bookshelf, RoomID.bedroom)] {
            let def = try XCTUnwrap(DiaryCatalog.furnitureDef(furnID))
            let placed = PlacedFurniture(id: furnID, room: room, x: def.defaultX, bottom: def.defaultBottom, flip: false)
            let withSnap = RoomStageSnapshotData(
                room: room,
                light: .day,
                activeSkin: .defaultSkin,
                placedFurniture: [placed],
                xiaojuStage: .adult,
                xiaojuPose: .idle,
                showsXueqiu: false,
                xueqiuPose: .idle,
                featuredFurniture: furnID
            )
            let withoutSnap = RoomStageSnapshotData(
                room: room,
                light: .day,
                activeSkin: .defaultSkin,
                placedFurniture: [],
                xiaojuStage: .adult,
                xiaojuPose: .idle,
                showsXueqiu: false,
                xueqiuPose: .idle,
                featuredFurniture: furnID
            )
            let withImg = try XCTUnwrap(
                HomeRoomCardPosterView.renderUIImage(
                    snapshot: withSnap,
                    primaryCatName: "小橘",
                    bondLevel: 8,
                    photosCollected: 18,
                    photosTotal: 36
                )
            )
            let withoutImg = try XCTUnwrap(
                HomeRoomCardPosterView.renderUIImage(
                    snapshot: withoutSnap,
                    primaryCatName: "小橘",
                    bondLevel: 8,
                    photosCollected: 18,
                    photosTotal: 36
                )
            )
            let diff = try differingPixelCount(withImg, withoutImg)
            XCTAssertGreaterThan(diff.maxDelta, 60, "\(furnID.rawValue) must produce high-contrast visible pixels in exported room card")
            XCTAssertGreaterThan(diff.pixels, 5_000, "\(furnID.rawValue) must not be cropped out at default placement (got \(diff.pixels) changed pixels)")
        }

        // 8. Round-2 P3 regression: edge-margin checks for `windowCushion` + adult Xiaoju (no paw/tail clipping at footer)
        // and leftmost `tunnel` at `x = 0.06` (no entrance clipping at left border).
        let cushionDef = try XCTUnwrap(DiaryCatalog.furnitureDef(.windowCushion))
        let cushionPlaced = PlacedFurniture(id: .windowCushion, room: .livingroom, x: cushionDef.defaultX, bottom: cushionDef.defaultBottom, flip: false)
        let cushionWithCatImg = try XCTUnwrap(
            HomeRoomCardPosterView.renderUIImage(
                snapshot: RoomStageSnapshotData(
                    room: .livingroom,
                    light: .day,
                    activeSkin: .defaultSkin,
                    placedFurniture: [cushionPlaced],
                    xiaojuStage: .adult,
                    xiaojuPose: .idle,
                    showsXueqiu: false,
                    xueqiuPose: .idle,
                    featuredFurniture: .windowCushion
                ),
                primaryCatName: "小橘",
                bondLevel: 8,
                photosCollected: 18,
                photosTotal: 36
            )
        )
        let cushionWithoutCatImg = try XCTUnwrap(
            HomeRoomCardPosterView.renderUIImage(
                snapshot: RoomStageSnapshotData(
                    room: .livingroom,
                    light: .day,
                    activeSkin: .defaultSkin,
                    placedFurniture: [cushionPlaced],
                    xiaojuStage: nil,
                    xiaojuPose: .idle,
                    showsXueqiu: false,
                    xueqiuPose: .idle,
                    featuredFurniture: .windowCushion
                ),
                primaryCatName: "小橘",
                bondLevel: 8,
                photosCollected: 18,
                photosTotal: 36
            )
        )
        let cushionCatBodyDiff = try differingPixelCount(cushionWithCatImg, cushionWithoutCatImg)
        XCTAssertGreaterThan(cushionCatBodyDiff.pixels, 15_000, "Adult Xiaoju must render prominently in windowCushion card")
        // Art area ends at y=672 (footer starts at y=672):
        // y=668..<672 is clean floor (0 changed pixels >=24), and y=656..<672 has only faint shadow blur (maxDelta < 45 vs >100 if paws clip).
        let cushionFooterEdgeDiff = try differingPixelCount(
            cushionWithCatImg,
            cushionWithoutCatImg,
            region: CGRect(x: 0, y: 668, width: 1000, height: 4)
        )
        XCTAssertEqual(cushionFooterEdgeDiff.pixels, 0, "Adult Xiaoju paws/tail/shadow must not touch the footer border")
        let cushionLowerMarginDiff = try differingPixelCount(
            cushionWithCatImg,
            cushionWithoutCatImg,
            region: CGRect(x: 0, y: 656, width: 1000, height: 16)
        )
        XCTAssertLessThan(cushionLowerMarginDiff.maxDelta, 45, "No opaque cat paw or tail outline may enter the bottom 16px margin")

        let tunnelDef = try XCTUnwrap(DiaryCatalog.furnitureDef(.tunnel))
        let tunnelLeftPlaced = PlacedFurniture(id: .tunnel, room: .livingroom, x: 0.06, bottom: tunnelDef.defaultBottom, flip: false)
        let tunnelWithImg = try XCTUnwrap(
            HomeRoomCardPosterView.renderUIImage(
                snapshot: RoomStageSnapshotData(
                    room: .livingroom,
                    light: .day,
                    activeSkin: .defaultSkin,
                    placedFurniture: [tunnelLeftPlaced],
                    xiaojuStage: .adult,
                    xiaojuPose: .idle,
                    showsXueqiu: false,
                    xueqiuPose: .idle,
                    featuredFurniture: .tunnel
                ),
                primaryCatName: "小橘",
                bondLevel: 8,
                photosCollected: 18,
                photosTotal: 36
            )
        )
        let tunnelWithoutImg = try XCTUnwrap(
            HomeRoomCardPosterView.renderUIImage(
                snapshot: RoomStageSnapshotData(
                    room: .livingroom,
                    light: .day,
                    activeSkin: .defaultSkin,
                    placedFurniture: [],
                    xiaojuStage: .adult,
                    xiaojuPose: .idle,
                    showsXueqiu: false,
                    xueqiuPose: .idle,
                    featuredFurniture: .tunnel
                ),
                primaryCatName: "小橘",
                bondLevel: 8,
                photosCollected: 18,
                photosTotal: 36
            )
        )
        let tunnelBodyDiff = try differingPixelCount(tunnelWithImg, tunnelWithoutImg)
        XCTAssertGreaterThan(tunnelBodyDiff.pixels, 5_000, "Leftmost tunnel must render prominently inside room card")
        let tunnelLeftEdgeDiff = try differingPixelCount(
            tunnelWithImg,
            tunnelWithoutImg,
            region: CGRect(x: 0, y: 0, width: 16, height: 672)
        )
        XCTAssertEqual(tunnelLeftEdgeDiff.pixels, 0, "Tunnel placed at leftmost x=0.06 must keep clean left margin without clipping entrance")

        for (name, img) in [("cushion-idle-fixed", cushionWithCatImg), ("tunnel-left-fixed", tunnelWithImg)] {
            let att = XCTAttachment(image: img)
            att.name = name
            att.lifetime = .keepAlways
            add(att)
        }
    }

    func testM4VisitIdentityColdAndWarmVisitZeroSaveMutationAndReplyLoop() async throws {
        var utcCal = Calendar(identifier: .gregorian)
        utcCal.timeZone = try XCTUnwrap(TimeZone(secondsFromGMT: 0))
        let noon = Date(timeIntervalSince1970: 1_760_011_200)
        let nowMs = DayClock.epochMs(noon)

        // 1. VisitIdentityStore persists in UserDefaults and survives `resetProgress()`.
        let suiteA = "CatLife.M4Test.HostA.\(UUID().uuidString)"
        let defaultsA = try XCTUnwrap(UserDefaults(suiteName: suiteA))
        defer { defaultsA.removePersistentDomain(forName: suiteA) }

        var hostInitial = DiaryGameState.fresh(now: nowMs, calendar: utcCal)
        hostInitial.tutorialActive = false
        hostInitial.primaryCat.level = 8
        hostInitial.primaryCat.customName = "橘座"
        hostInitial.home.furnitureOwned = [.windowCushion, .catBed]
        hostInitial.home.layout = [
            PlacedFurniture(id: .windowCushion, room: .livingroom, x: 0.16, bottom: 0.63, flip: false),
            PlacedFurniture(id: .catBed, room: .bedroom, x: 0.20, bottom: 0.75, flip: false),
        ]
        for photo in DiaryCatalog.photos.prefix(12) {
            hostInitial.addPhoto(photo.id, now: nowMs)
        }

        let hostRepo = FlakySaveRepository(initialState: hostInitial)
        let hostStore = DiaryAppStore(
            repository: hostRepo,
            adService: MockRewardedAdService(),
            clock: { noon },
            calendar: utcCal,
            userDefaults: defaultsA
        )
        try await bootstrapReady(hostStore)
        let hostVisitID = hostStore.selfVisitID
        XCTAssertTrue(DiaryVisit.isValidVisitID(hostVisitID))
        XCTAssertEqual(defaultsA.string(forKey: VisitIdentityStore.storageKey), hostVisitID)

        // QR code & Room Card with QR render cleanly at 1000x800 without mutating state.
        let stateBeforeQR = hostStore.state
        let hostShareURL = try XCTUnwrap(hostStore.homeVisitURL(for: .livingroom))
        XCTAssertFalse(hostShareURL.absoluteString.contains("橘座"), "Visit URL must never contain custom cat names")
        let qrUIImage = try XCTUnwrap(VisitQRCodeRenderer.makeUIImage(for: hostShareURL))
        XCTAssertGreaterThan(qrUIImage.size.width, 60)
        let cardWithQR = try XCTUnwrap(
            HomeRoomCardPosterView.renderUIImage(
                snapshot: hostStore.roomStageSnapshot(for: .livingroom),
                primaryCatName: GameStrings.catName(.primary),
                bondLevel: hostStore.state.primaryCat.level,
                photosCollected: hostStore.photoProgress.got,
                photosTotal: hostStore.photoProgress.total,
                qrImage: Image(uiImage: qrUIImage)
            )
        )
        XCTAssertEqual(cardWithQR.cgImage?.width, 1000)
        XCTAssertEqual(cardWithQR.cgImage?.height, 800)
        XCTAssertEqual(hostStore.state, stateBeforeQR)

        // Self-card check: opening one's own URL shows toast and never enters Visitor Mode.
        hostStore.notices.dismiss()
        hostStore.handleIncomingURL(hostShareURL)
        XCTAssertNil(hostStore.activeVisitSession)
        XCTAssertNil(hostStore.pendingReplyNote)
        XCTAssertEqual(hostStore.notices.toast, GameStrings.text("visitHost.selfCardToast"))

        // 2. Cold launch on a brand-new install (`DiarySaveRepository` on an empty directory) with Host A's card:
        //    - Must NOT create `cat-diary-save-v1.json` on disk during cold visit, 10 pets, or switching to unlocked empty Entrance!
        //    - If player quits without entering own home and starts playing 5 days later, `createdAt` is Day 6 (`daysTogether == 1`, NOT `6`)!
        let tempDirB = FileManager.default.temporaryDirectory.appendingPathComponent("CatLife-M4FreshVisit-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: tempDirB) }
        let suiteB = "CatLife.M4Test.VisitorB.\(UUID().uuidString)"
        let defaultsB = try XCTUnwrap(UserDefaults(suiteName: suiteB))
        defer { defaultsB.removePersistentDomain(forName: suiteB) }

        let clockB = MutableTestClock(noon)
        let diskRepoB = DiarySaveRepository(directory: tempDirB)
        XCTAssertFalse(FileManager.default.fileExists(atPath: diskRepoB.saveURL.path))

        do {
            let coldVisitor = DiaryAppStore(
                repository: diskRepoB,
                adService: MockRewardedAdService(),
                clock: { clockB.now },
                calendar: utcCal,
                userDefaults: defaultsB
            )
            coldVisitor.handleIncomingURL(hostShareURL)
            await coldVisitor.bootstrap(enterImmediately: false)

            XCTAssertFalse(coldVisitor.hasEntered, "Cold-launched visitor mode must not trigger enterDiary() while visiting")
            XCTAssertNotNil(coldVisitor.activeVisitSession)
            XCTAssertEqual(coldVisitor.activeVisitSession?.selectedRoom, .livingroom)
            // Host A is Lv.8 -> all 4 pre-loft rooms (Living Room, Bedroom, empty Entrance, empty Balcony) are unlocked and switchable!
            XCTAssertEqual(coldVisitor.activeVisitSession?.card.homeSnapshot.availableRooms, [.livingroom, .bedroom, .entrance, .balcony])
            XCTAssertFalse(FileManager.default.fileExists(atPath: diskRepoB.saveURL.path), "Cold visit must NOT create save file on disk")

            for tap in 1...10 {
                coldVisitor.petVisitedCat()
                XCTAssertEqual(coldVisitor.activeVisitSession?.petCount, tap)
                XCTAssertEqual(coldVisitor.activeVisitSession?.showsPurrBubble, tap >= 5)
            }
            coldVisitor.selectVisitRoom(.entrance)
            XCTAssertEqual(coldVisitor.activeVisitSession?.selectedRoom, .entrance, "Unlocked empty Entrance must be switchable")
            coldVisitor.tickHomePresence()
            XCTAssertFalse(FileManager.default.fileExists(atPath: diskRepoB.saveURL.path), "Petting & switching rooms must still leave 0 save files on disk")
        }

        // Player B opens the app 5 days later to actually start their own diary -> `daysTogether` starts at 1, NOT 6!
        let day6Noon = noon.addingTimeInterval(5 * 86_400)
        clockB.now = day6Noon
        let visitorStore = DiaryAppStore(
            repository: diskRepoB,
            adService: MockRewardedAdService(),
            clock: { clockB.now },
            calendar: utcCal,
            userDefaults: defaultsB
        )
        visitorStore.handleIncomingURL(hostShareURL)
        await visitorStore.bootstrap(enterImmediately: false)
        XCTAssertFalse(FileManager.default.fileExists(atPath: diskRepoB.saveURL.path), "Second visit before ever starting own diary still writes 0 save files")

        // Visitor B builds preset reply index 1 ("你家布置得真舒服") with B's own snapshot while still unstarted.
        let replyURLFromB = try XCTUnwrap(visitorStore.replyVisitURL(to: hostVisitID, messageIndex: 1, room: .livingroom))
        let decodedReply = try XCTUnwrap(DiaryVisit.decode(url: replyURLFromB))
        if case .reply(let fromB, let toA, let mIdx, _) = decodedReply {
            XCTAssertEqual(fromB, visitorStore.selfVisitID)
            XCTAssertEqual(toA, hostVisitID)
            XCTAssertEqual(mIdx, 1)
        } else {
            XCTFail("Expected .reply card")
        }

        // Unstarted Visitor B taps their OWN freshly generated reply link while still in A's room:
        // only the self-card hint shows; B stays in A's room and NO save file is created yet.
        visitorStore.notices.dismiss()
        visitorStore.handleIncomingURL(replyURLFromB)
        try await Task.sleep(for: .milliseconds(50))
        XCTAssertEqual(visitorStore.notices.toast, GameStrings.text("visitHost.selfCardToast"))
        XCTAssertFalse(visitorStore.hasEntered, "Opening one's own reply while visiting must not enter own diary")
        XCTAssertEqual(visitorStore.activeVisitSession?.card.senderID, hostVisitID, "Visitor must stay in friend's room")
        XCTAssertFalse(FileManager.default.fileExists(atPath: diskRepoB.saveURL.path), "Own reply link must not create a save before adopting")
        visitorStore.notices.dismiss()

        // Unstarted Visitor B receives A's reply addressed to B and taps "收好": the note closes and B returns
        // to the cover WITHOUT creating a save.
        let replyURLFromA = try XCTUnwrap(hostStore.replyVisitURL(to: visitorStore.selfVisitID, messageIndex: 0, room: .livingroom))
        visitorStore.handleIncomingURL(replyURLFromA)
        XCTAssertNotNil(visitorStore.pendingReplyNote)
        visitorStore.dismissReplyNote()
        try await Task.sleep(for: .milliseconds(50))
        XCTAssertNil(visitorStore.pendingReplyNote)
        XCTAssertNil(visitorStore.activeVisitSession)
        XCTAssertFalse(visitorStore.hasEntered, "\"收好\" must not enter own diary for a player without a save")
        XCTAssertFalse(FileManager.default.fileExists(atPath: diskRepoB.saveURL.path), "\"收好\" must not create a save before adopting")

        // On the cover (no diary yet), opening one's own reply shows the hint and still writes nothing.
        visitorStore.handleIncomingURL(replyURLFromB)
        XCTAssertEqual(visitorStore.notices.toast, GameStrings.text("visitHost.selfCardToast"))
        XCTAssertFalse(visitorStore.hasEntered)
        XCTAssertFalse(FileManager.default.fileExists(atPath: diskRepoB.saveURL.path))
        visitorStore.notices.dismiss()

        // Back into A's room to continue the adoption flow.
        visitorStore.handleIncomingURL(hostShareURL)
        XCTAssertNotNil(visitorStore.activeVisitSession)
        // Visitor B taps "我也想养一只" (`closeVisitSession()`): NOW creates save stamped at Day 6 (`daysTogether == 1`)!
        visitorStore.closeVisitSession()
        try await waitUntil { !visitorStore.isSaving }
        XCTAssertTrue(FileManager.default.fileExists(atPath: diskRepoB.saveURL.path))
        XCTAssertNil(visitorStore.activeVisitSession)
        XCTAssertTrue(visitorStore.hasEntered)
        XCTAssertTrue(visitorStore.state.tutorialActive)
        XCTAssertEqual(visitorStore.activeScreen, .home)
        XCTAssertEqual(visitorStore.state.createdAt, DayClock.epochMs(day6Noon))
        XCTAssertEqual(visitorStore.daysTogether, 1, "Companion days must start from actual diary adoption day, not earlier visit day")
        XCTAssertEqual(visitorStore.notices.toast, GameStrings.text("visitHost.adoptWelcomeToast"))

        // Re-opening the EXACT same invitation URL after exiting Visitor Mode must work again!
        visitorStore.handleIncomingURL(hostShareURL)
        XCTAssertNotNil(visitorStore.activeVisitSession, "Same invite URL must reopen cleanly after exiting Visitor Mode")
        visitorStore.petVisitedCat()
        visitorStore.selectVisitRoom(.bedroom)
        // Duplicate delivery WHILE actively viewing the same invite is ignored so petCount/selectedRoom aren't wiped:
        visitorStore.handleIncomingURL(hostShareURL)
        XCTAssertEqual(visitorStore.activeVisitSession?.petCount, 1)
        XCTAssertEqual(visitorStore.activeVisitSession?.selectedRoom, .bedroom)
        visitorStore.closeVisitSession()
        XCTAssertNil(visitorStore.activeVisitSession)

        // 2b. Corrupt primary + readable backup, cold launch from an invite: the primary file must stay
        //     byte-for-byte untouched while visiting; repair is written only after entering own diary.
        let tempDirD = FileManager.default.temporaryDirectory.appendingPathComponent("CatLife-M4CorruptVisit-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: tempDirD) }
        let suiteD = "CatLife.M4Test.CorruptD.\(UUID().uuidString)"
        let defaultsD = try XCTUnwrap(UserDefaults(suiteName: suiteD))
        defer { defaultsD.removePersistentDomain(forName: suiteD) }
        let diskRepoD = DiarySaveRepository(directory: tempDirD)
        var backupState = DiaryGameState.fresh(now: nowMs, calendar: utcCal)
        backupState.coins = 4321
        try await diskRepoD.save(backupState, now: noon)
        try? FileManager.default.removeItem(at: diskRepoD.backupURL)
        try FileManager.default.copyItem(at: diskRepoD.saveURL, to: diskRepoD.backupURL)
        let corruptBytes = Data("{corrupt-primary".utf8)
        try corruptBytes.write(to: diskRepoD.saveURL)
        let backupBytes = try Data(contentsOf: diskRepoD.backupURL)

        let corruptVisitor = DiaryAppStore(
            repository: diskRepoD,
            adService: MockRewardedAdService(),
            clock: { noon },
            calendar: utcCal,
            userDefaults: defaultsD
        )
        corruptVisitor.handleIncomingURL(hostShareURL)
        await corruptVisitor.bootstrap(enterImmediately: false)
        XCTAssertNotNil(corruptVisitor.activeVisitSession)
        XCTAssertEqual(corruptVisitor.state.coins, 4321, "Backup is read into memory")
        XCTAssertEqual(try Data(contentsOf: diskRepoD.saveURL), corruptBytes, "Visiting must not overwrite the corrupt primary with the backup")
        corruptVisitor.petVisitedCat()
        corruptVisitor.tickHomePresence()
        XCTAssertEqual(try Data(contentsOf: diskRepoD.saveURL), corruptBytes)

        corruptVisitor.closeVisitSession()
        try await waitUntil { !corruptVisitor.isSaving }
        XCTAssertTrue(corruptVisitor.hasEntered)
        let repairedRepo = DiarySaveRepository(directory: tempDirD)
        let repaired = try await repairedRepo.loadExisting(persistRecovery: false)
        let repairedDisposition = await repairedRepo.lastLoadDisposition
        XCTAssertEqual(repairedDisposition, .loaded, "Primary file must be valid again after entering own diary")
        XCTAssertEqual(repaired?.coins, 4321, "Entering own diary repairs the primary from the recovered backup")
        XCTAssertEqual(try Data(contentsOf: diskRepoD.backupURL), backupBytes, "Backup stays intact")
        // 3. Host A on Workshop (`activeScreen == .workshop`) opens B's reply and stays across midnight:
        //    - Workshop's periodic `refreshDayIfNeeded()` must NOT advance `state.dayKey` or write to disk while visiting!
        //    - Exiting Visitor Mode catches up `dayKey` cleanly AND allows re-opening `replyURLFromB` later!
        let hostClock = MutableTestClock(noon)
        let hostMidnightStore = DiaryAppStore(
            repository: hostRepo,
            adService: MockRewardedAdService(),
            clock: { hostClock.now },
            calendar: utcCal,
            userDefaults: defaultsA
        )
        try await bootstrapReady(hostMidnightStore)
        hostMidnightStore.switchScreen(to: .workshop)
        try await waitUntil { !hostMidnightStore.isSaving }
        await hostRepo.clearSavedHistory()
        let dayKeyBeforeVisit = hostMidnightStore.state.dayKey

        hostMidnightStore.handleIncomingURL(replyURLFromB)
        XCTAssertNotNil(hostMidnightStore.pendingReplyNote, "Reply addressed to selfVisitID must show reply arrival note first")
        XCTAssertNil(hostMidnightStore.activeVisitSession)

        hostMidnightStore.openReplyNoteVisitBack()
        XCTAssertNil(hostMidnightStore.pendingReplyNote)
        XCTAssertEqual(hostMidnightStore.activeVisitSession?.card.senderID, visitorStore.selfVisitID)

        // Cross midnight while Workshop sits underneath VisitorOverlayView calling `refreshDayIfNeeded()`:
        hostClock.now = noon.addingTimeInterval(16 * 3600) // next UTC day 04:00
        XCTAssertFalse(hostMidnightStore.refreshDayIfNeeded(), "Workshop midnight polling must not mutate state during Friend Visit")
        XCTAssertEqual(hostMidnightStore.state.dayKey, dayKeyBeforeVisit, "Host dayKey must remain untouched while visiting friend")
        let savesWhileVisitingAcrossMidnight = await hostRepo.savedHistory.count
        XCTAssertEqual(savesWhileVisitingAcrossMidnight, 0, "Zero disk saves may occur while visiting across midnight from Workshop")

        // Close Visitor Mode -> returns to Workshop and catches up new day cleanly!
        hostMidnightStore.closeVisitSession()
        try await waitUntil { !hostMidnightStore.isSaving }
        XCTAssertNil(hostMidnightStore.activeVisitSession)
        XCTAssertEqual(hostMidnightStore.activeScreen, .workshop, "Closing warm-launched Visitor Mode must return to previous screen")
        XCTAssertGreaterThan(hostMidnightStore.state.dayKey, dayKeyBeforeVisit, "Exiting Visitor Mode after midnight catches up day rollover")

        // Opening the exact same reply URL again after closing must present the reply note again (and dismissing it also resets dedup)!
        hostMidnightStore.handleIncomingURL(replyURLFromB)
        XCTAssertNotNil(hostMidnightStore.pendingReplyNote, "Same reply URL must reopen after previous session closed")
        hostMidnightStore.dismissReplyNote()
        XCTAssertNil(hostMidnightStore.pendingReplyNote)

        // 4. Shared iPad landscape (`1366x1024`) & iPhone portrait (`375x667`) cat hitbox coordinates match `RoomStageSnapshotView`!
        let stageData = hostMidnightStore.roomStageSnapshot(for: .livingroom, forceShowPrimaryCat: true)
        for viewport in [CGSize(width: 1366, height: 1024), CGSize(width: 1024, height: 1366), CGSize(width: 375, height: 667)] {
            let sFrame = RoomStageSnapshotView.stageFrame(for: stageData, in: viewport)
            let cRect = RoomStageSnapshotView.primaryCatRect(for: stageData, in: viewport)
            let spotX = stageData.showsXueqiu
                ? min(RoomID.livingroom.defaultXiaojuSpot.x, RoomID.maxXiaojuXWithXueqiu)
                : RoomID.livingroom.defaultXiaojuSpot.x
            let expectedX = sFrame.minX + sFrame.width * CGFloat(spotX)
            let expectedY = sFrame.minY + sFrame.height * CGFloat(RoomID.livingroom.defaultXiaojuSpot.y)
            let expectedSize = sFrame.width * 0.41 * (stageData.xiaojuStage ?? .kitten).displayScale
            XCTAssertEqual(cRect.midX, expectedX, accuracy: 0.001)
            XCTAssertEqual(cRect.midY, expectedY, accuracy: 0.001)
            XCTAssertEqual(cRect.width, expectedSize, accuracy: 0.001)
        }

        // Third-party player C opening B->A reply URL skips the note and opens B's room directly.
        let suiteC = "CatLife.M4Test.ThirdC.\(UUID().uuidString)"
        let defaultsC = try XCTUnwrap(UserDefaults(suiteName: suiteC))
        defer { defaultsC.removePersistentDomain(forName: suiteC) }
        let storeC = DiaryAppStore(
            repository: FlakySaveRepository(initialState: hostInitial),
            adService: MockRewardedAdService(),
            clock: { noon },
            calendar: utcCal,
            userDefaults: defaultsC
        )
        try await bootstrapReady(storeC)
        storeC.handleIncomingURL(replyURLFromB)
        XCTAssertNil(storeC.pendingReplyNote)
        XCTAssertEqual(storeC.activeVisitSession?.card.senderID, visitorStore.selfVisitID)

        // `resetProgress()` must NOT reset `selfVisitID`.
        hostStore.resetProgress()
        try await waitUntil { !hostStore.isSaving }
        XCTAssertEqual(hostStore.selfVisitID, hostVisitID, "resetProgress() must preserve selfVisitID")
    }

    func testLiquidGlassControlsMathReduceMotionAndLightDarkRendering() {
        // 1. Slider step snapping & clamping
        XCTAssertEqual(LiquidGlassMath.snappedValue(locationX: -40, trackWidth: 200, in: 0...1, step: 0.05), 0.0, accuracy: 0.0001)
        XCTAssertEqual(LiquidGlassMath.snappedValue(locationX: 250, trackWidth: 200, in: 0...1, step: 0.05), 1.0, accuracy: 0.0001)
        XCTAssertEqual(LiquidGlassMath.snappedValue(locationX: 103, trackWidth: 200, in: 0...1, step: 0.05), 0.50, accuracy: 0.0001)
        XCTAssertEqual(LiquidGlassMath.snappedValue(locationX: 50, trackWidth: 0, in: 0.2...0.8, step: 0.1), 0.2, accuracy: 0.0001)
        XCTAssertEqual(LiquidGlassMath.normalizedProgress(0.5, in: 0...1), 0.5, accuracy: 0.0001)
        XCTAssertEqual(LiquidGlassMath.normalizedProgress(2.0, in: 0...1), 1.0, accuracy: 0.0001)

        // 2. Optical swell & velocity stretch honor Reduce Motion
        let activeStretch = LiquidGlassMath.sliderLensStretch(isInteracting: true, horizontalSpeed: 900, reduceMotion: false)
        XCTAssertGreaterThan(activeStretch.width, 1.05)
        XCTAssertLessThan(activeStretch.height, 0.98)
        XCTAssertEqual(LiquidGlassMath.sliderLensStretch(isInteracting: true, horizontalSpeed: 900, reduceMotion: true), CGSize(width: 1, height: 1))
        XCTAssertEqual(LiquidGlassMath.sliderLensStretch(isInteracting: false, horizontalSpeed: 900, reduceMotion: false), CGSize(width: 1, height: 1))

        let activeKnob = LiquidGlassMath.switchKnobScale(isInteracting: true, reduceMotion: false)
        XCTAssertGreaterThan(activeKnob.width, 1.15)
        XCTAssertGreaterThan(activeKnob.height, 1.05)
        XCTAssertEqual(LiquidGlassMath.switchKnobScale(isInteracting: true, reduceMotion: true), CGSize(width: 1, height: 1))

        // Axis lock rejects vertical scrolling over sliders/switches and stays locked once threshold is crossed.
        XCTAssertNil(LiquidGlassMath.resolveDragAxis(translation: CGSize(width: 2, height: 3), current: nil))
        XCTAssertEqual(LiquidGlassMath.resolveDragAxis(translation: CGSize(width: 4, height: -24), current: nil), .vertical)
        XCTAssertEqual(LiquidGlassMath.resolveDragAxis(translation: CGSize(width: 18, height: 6), current: nil), .horizontal)
        XCTAssertEqual(LiquidGlassMath.resolveDragAxis(translation: CGSize(width: 50, height: 0), current: .vertical), .vertical)

        // 3. Layout bounds & Metal shader view hosting in Light + Dark appearances
        for scheme in [ColorScheme.light, .dark] {
            let preview = VStack(spacing: 12) {
                LiquidGlassSegmentedTabs(
                    selection: .constant(0),
                    options: [
                        .init(value: 0, title: "Basic"),
                        .init(value: 1, title: "Themes"),
                        .init(value: 2, title: "Skins")
                    ]
                )
                LiquidGlassSwitch(isOn: .constant(true)) {
                    Text("Music")
                }
                LiquidGlassSlider(value: .constant(0.65), bounds: 0...1, step: 0.05)
                HStack(spacing: 10) {
                    Button("Secondary") {}
                        .buttonStyle(SoftPaperButtonStyle())
                    Button("Primary") {}
                        .buttonStyle(WarmButtonStyle())
                }
            }
            .padding(16)
            .frame(width: 340)
            .background(WarmGlassBackground(cornerRadius: 22))
            .environment(\.colorScheme, scheme)

            let host = UIHostingController(rootView: preview)
            let fitting = host.sizeThatFits(in: CGSize(width: 340, height: 800))
            XCTAssertGreaterThan(fitting.width, 280, "LiquidGlass preview width collapsed in \(scheme)")
            XCTAssertGreaterThan(fitting.height, 200, "LiquidGlass preview height collapsed in \(scheme)")
        }
    }


    private func bootstrapReady(_ store: DiaryAppStore) async throws {
        await store.bootstrap()
        while store.currentPhotoModalID != nil {
            store.dismissCurrentPhotoModal()
        }
        while store.currentLevelUpModal != nil {
            store.dismissCurrentLevelUpModal()
        }
        while store.currentStoryModal != nil {
            store.dismissCurrentStoryModal()
        }
        store.dismissMilestoneModal()
        try await waitUntil { !store.isSaving }
    }

    private func waitUntil(timeoutMs: Int = 5000, condition: () async -> Bool) async throws {
        let deadline = ContinuousClock.now + .milliseconds(max(timeoutMs, 10_000))
        while ContinuousClock.now < deadline {
            if await condition() { return }
            try await Task.sleep(for: .milliseconds(10))
        }
        if await condition() { return }
        XCTFail("Timed out waiting for async condition")
    }
}

private enum MockSaveFailure: Error {
    case diskFull
}

private actor FlakySaveRepository: GameSaveRepository {
    var lastLoadDisposition: SaveLoadDisposition = .loaded
    private(set) var lastSavedAt: Date?
    private var state: DiaryGameState
    private(set) var lastSavedState: DiaryGameState?
    private(set) var savedHistory: [DiaryGameState] = []
    private var failuresRemaining = 0
    private(set) var failedAttemptsSinceReset = 0
    private var savePaused = false
    private(set) var inFlightSaves = 0
    private var resumeContinuations: [CheckedContinuation<Void, Never>] = []

    init(initialState: DiaryGameState) {
        self.state = initialState
        self.lastSavedAt = DayClock.date(fromEpochMs: initialState.updatedAt)
    }

    func clearSavedHistory() {
        savedHistory.removeAll()
    }

    func setFailuresRemaining(_ count: Int) {
        failuresRemaining = count
        failedAttemptsSinceReset = 0
    }

    func setSavePaused(_ paused: Bool) {
        savePaused = paused
        if !paused {
            let waiting = resumeContinuations
            resumeContinuations.removeAll()
            for continuation in waiting {
                continuation.resume()
            }
        }
    }

    func loadOrCreate(now: Date) async throws -> DiaryGameState {
        state
    }

    func save(_ state: DiaryGameState, now: Date) async throws {
        inFlightSaves += 1
        defer { inFlightSaves -= 1 }
        if savePaused {
            await withCheckedContinuation { continuation in
                resumeContinuations.append(continuation)
            }
        }
        if failuresRemaining > 0 {
            failuresRemaining -= 1
            failedAttemptsSinceReset += 1
            throw MockSaveFailure.diskFull
        }
        self.state = state
        self.lastSavedAt = now
        self.lastSavedState = state
        self.savedHistory.append(state)
    }
}

private final class MutableTestClock: @unchecked Sendable {
    private let lock = NSLock()
    private var value: Date

    init(_ initial: Date) {
        self.value = initial
    }

    var now: Date {
        get {
            lock.lock()
            defer { lock.unlock() }
            return value
        }
        set {
            lock.lock()
            value = newValue
            lock.unlock()
        }
    }
}

private actor GatedDiskSaveRepository: GameSaveRepository {
    private let backing: DiarySaveRepository
    private var paused = false
    private var pauseOnSaveIndex: Int?
    private var failuresRemaining = 0
    private var saveCount = 0
    private(set) var totalSaveStarts = 0
    private(set) var inFlightSaves = 0
    private var continuations: [CheckedContinuation<Void, Never>] = []
    private var advanceBySaveIndex: [Int: TimeInterval] = [:]
    private var clock: MutableTestClock?

    init(backing: DiarySaveRepository) {
        self.backing = backing
    }

    var lastLoadDisposition: SaveLoadDisposition {
        get async { await backing.lastLoadDisposition }
    }

    var lastSavedAt: Date? {
        get async { await backing.lastSavedAt }
    }

    func setFailuresRemaining(_ count: Int) {
        failuresRemaining = count
    }

    func setPaused(_ value: Bool) {
        paused = value
        pauseOnSaveIndex = nil
        if !value {
            let waiting = continuations
            continuations.removeAll()
            for c in waiting { c.resume() }
        }
    }

    func releaseWaitingAndStayPaused() {
        paused = true
        pauseOnSaveIndex = nil
        let waiting = continuations
        continuations.removeAll()
        for c in waiting { c.resume() }
    }

    func pauseOnSaveNumber(_ index: Int) {
        saveCount = 0
        paused = false
        pauseOnSaveIndex = index
    }

    func setClockAdvanceOnSaves(_ map: [Int: TimeInterval], clock: MutableTestClock) {
        saveCount = 0
        advanceBySaveIndex = map
        self.clock = clock
    }

    func loadExisting() async throws -> DiaryGameState? {
        try await backing.loadExisting()
    }

    func loadExisting(persistRecovery: Bool) async throws -> DiaryGameState? {
        try await backing.loadExisting(persistRecovery: persistRecovery)
    }

    func loadOrCreate(now: Date) async throws -> DiaryGameState {
        try await backing.loadOrCreate(now: now)
    }

    func save(_ state: DiaryGameState, now: Date) async throws {
        saveCount += 1
        totalSaveStarts += 1
        let currentIndex = saveCount
        inFlightSaves += 1
        defer { inFlightSaves -= 1 }

        if paused || pauseOnSaveIndex == currentIndex {
            pauseOnSaveIndex = nil
            await withCheckedContinuation { continuation in
                continuations.append(continuation)
            }
        }
        if failuresRemaining > 0 {
            failuresRemaining -= 1
            throw MockSaveFailure.diskFull
        }
        try await backing.save(state, now: now)
        if let delta = advanceBySaveIndex[currentIndex], let clock {
            clock.now = clock.now.addingTimeInterval(delta)
        }
    }
}
