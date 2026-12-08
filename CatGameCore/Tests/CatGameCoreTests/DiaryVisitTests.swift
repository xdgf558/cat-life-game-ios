import XCTest
@testable import CatGameCore

final class DiaryVisitTests: XCTestCase {
    func testVisitFurnitureOrderCoversEveryFurnitureIDWithoutDuplicates() {
        let order = DiaryVisit.visitFurnitureOrder
        XCTAssertEqual(order.count, FurnitureID.allCases.count, "visitFurnitureOrder must include every FurnitureID")
        XCTAssertEqual(Set(order).count, order.count, "visitFurnitureOrder must not contain duplicates")
        XCTAssertEqual(Set(order), Set(FurnitureID.allCases))
        // First 15 entries must stay identical to the cross-platform PR C canonical order.
        let expectedFirst15: [FurnitureID] = [
            .windowCushion, .cardboardBox, .plant, .tunnel, .sofaCover, .foodBowl,
            .catBed, .rug, .hammock, .waterFountain, .bookshelf, .wallShelf,
            .giftAjian, .giftGrandma, .giftPetshop,
        ]
        XCTAssertEqual(Array(order.prefix(15)), expectedFirst15)
    }

    func testRoundTripHomeAndReplyCardsAndCompactQueryLengthUnder100Chars() throws {
        var state = DiaryGameState.fresh(now: 1_760_000_000_000)
        state.primaryCat.level = 10
        state.primaryCat.customName = "超级无敌秘密名字"
        var xq = DiaryCatState(id: .xueqiu, now: 1_760_000_000_000)
        xq.customName = "绝密雪球名"
        state.cats[.xueqiu] = xq
        state.home.activeSkin = .sakura
        for photo in DiaryCatalog.photos {
            state.addPhoto(photo.id, now: 1_760_000_000_000)
        }
        // Place EVERY single one of the 34 furniture items across all 4 legacy rooms!
        let legacyRooms: [RoomID] = [.livingroom, .bedroom, .entrance, .balcony]
        state.home.furnitureOwned = FurnitureID.allCases
        state.home.layout = FurnitureID.allCases.enumerated().map { idx, id in
            let room = legacyRooms[idx % legacyRooms.count]
            return PlacedFurniture(id: id, room: room, x: 0.5, bottom: 0.7, flip: false)
        }

        let snap = DiaryVisit.snapshot(of: state, initialRoom: .balcony)
        let homeCard = VisitCard.home(from: "a1b2c3d4", home: snap)
        let homeQuery = DiaryVisit.encodeQuery(homeCard)
        XCTAssertLessThanOrEqual(homeQuery.count, 100, "Full 34-furniture home query must stay <= 100 chars, got \(homeQuery.count): \(homeQuery)")
        XCTAssertFalse(homeQuery.contains("超级"), "Encoded query must never leak custom cat names")
        XCTAssertFalse(homeQuery.contains("绝密"), "Encoded query must never leak custom Xueqiu name")

        let universalURL = try XCTUnwrap(DiaryVisit.universalLinkURL(for: homeCard))
        let customURL = try XCTUnwrap(DiaryVisit.customSchemeURL(for: homeCard))
        XCTAssertEqual(DiaryVisit.decode(url: universalURL), homeCard)
        XCTAssertEqual(DiaryVisit.decode(url: customURL), homeCard)

        let replyCard = VisitCard.reply(from: "a1b2c3d4", to: "z9y8x7w6", messageIndex: 2, home: snap)
        let replyQuery = DiaryVisit.encodeQuery(replyCard)
        XCTAssertLessThanOrEqual(replyQuery.count, 100, "Full 34-furniture reply query must stay <= 100 chars, got \(replyQuery.count): \(replyQuery)")
        let replyURL = try XCTUnwrap(DiaryVisit.universalLinkURL(for: replyCard))
        XCTAssertEqual(DiaryVisit.decode(url: replyURL), replyCard)
    }

    func testDecodeRejectsMalformedInputsWithoutThrowingAndClampsOutOfRangeNumbers() throws {
        let invalidQueries: [[String: String]] = [
            [:],
            ["v": "2", "t": "h", "k": "a1b2c3d4", "rm": "l", "lv": "5", "p": "10"],
            ["v": "1", "t": "x", "k": "a1b2c3d4", "rm": "l", "lv": "5", "p": "10"],
            ["v": "1", "t": "h", "rm": "l", "lv": "5", "p": "10"], // missing k
            ["v": "1", "t": "h", "k": "A1b2c3d4", "rm": "l", "lv": "5", "p": "10"], // uppercase in k
            ["v": "1", "t": "h", "k": "short", "rm": "l", "lv": "5", "p": "10"], // wrong length k
            ["v": "1", "t": "r", "k": "a1b2c3d4", "m": "1", "rm": "l", "lv": "5", "p": "10"], // missing to
            ["v": "1", "t": "r", "k": "a1b2c3d4", "to": "z9y8x7w6", "rm": "l", "lv": "5", "p": "10"], // missing m
            ["v": "1", "t": "r", "k": "a1b2c3d4", "to": "z9y8x7w6", "m": "4", "rm": "l", "lv": "5", "p": "10"], // m out of range
            ["v": "1", "t": "r", "k": "a1b2c3d4", "to": "z9y8x7w6", "m": "-1", "rm": "l", "lv": "5", "p": "10"],
            ["v": "1", "t": "h", "k": "a1b2c3d4", "rm": "z", "lv": "5", "p": "10"], // unknown room
            ["v": "1", "t": "h", "k": "a1b2c3d4", "rm": "l", "lv": "abc", "p": "10"], // non-int lv
            ["v": "1", "t": "h", "k": "a1b2c3d4", "rm": "l", "lv": "5", "p": "1.5"], // float p
            ["v": "1", "t": "h", "k": "a1b2c3d4", "rm": "l", "r": "BAD!", "lv": "5", "p": "10"], // invalid base36
            ["v": "1", "t": "h", "k": "a1b2c3d4", "rm": "l", "r": "1-2-3-4-5-6", "lv": "5", "p": "10"], // too many rooms
        ]
        for q in invalidQueries {
            XCTAssertNil(DiaryVisit.decode(query: q), "Expected nil for invalid query: \(q)")
        }

        // Reject wrong host, HTTP scheme, or duplicate protocol query keys.
        let evilHost = try XCTUnwrap(URL(string: "https://evil.example/visit?v=1&t=h&k=a1b2c3d4&rm=l&lv=5&p=10"))
        XCTAssertNil(DiaryVisit.decode(url: evilHost))
        let plainHTTP = try XCTUnwrap(URL(string: "http://wwwstationcat.org/visit?v=1&t=h&k=a1b2c3d4&rm=l&lv=5&p=10"))
        XCTAssertNil(DiaryVisit.decode(url: plainHTTP))
        let dupKey = try XCTUnwrap(URL(string: "https://wwwstationcat.org/visit?v=1&t=h&k=a1b2c3d4&k=bbbbbbbb&rm=l&lv=5&p=10"))
        XCTAssertNil(DiaryVisit.decode(url: dupKey))

        // Out-of-range level/photos clamp cleanly, and unknown future furniture bits (>=34, even >64 bits!) are ignored.
        let futureMask = String((UInt64(1) << 0) | (UInt64(1) << 6) | (UInt64(1) << 45), radix: 36)
        let clamped = try XCTUnwrap(
            DiaryVisit.decode(query: [
                "v": "1",
                "t": "h",
                "k": "a1b2c3d4",
                "rm": "l",
                "f": futureMask, // also exercises legacy single-mask fallback!
                "lv": "999",
                "p": "-5",
                "sk": "99",
            ])
        )
        XCTAssertEqual(clamped.homeSnapshot.level, DiaryBalance.default.cat.maxLevel)
        XCTAssertEqual(clamped.homeSnapshot.photos, 0)
        XCTAssertEqual(clamped.homeSnapshot.activeSkin, .sakura)
        XCTAssertEqual(clamped.homeSnapshot.furniture(in: .livingroom), [.windowCushion])
        XCTAssertEqual(clamped.homeSnapshot.furniture(in: .bedroom), [.catBed])
        XCTAssertEqual(clamped.homeSnapshot.availableRooms, RoomID.allCases, "Lv.10 host has unlocked all 4 rooms even when entrance/balcony are empty")

        // Empty-room unlock progression: availableRooms must include every room unlocked by `level`.
        XCTAssertEqual(HomeVisitSnapshot(initialRoom: .livingroom, level: 1, photos: 0).availableRooms, [.livingroom])
        XCTAssertEqual(HomeVisitSnapshot(initialRoom: .livingroom, level: 3, photos: 0).availableRooms, [.livingroom, .bedroom])
        XCTAssertEqual(HomeVisitSnapshot(initialRoom: .livingroom, level: 6, photos: 0).availableRooms, [.livingroom, .bedroom, .entrance])
        XCTAssertEqual(HomeVisitSnapshot(initialRoom: .livingroom, level: 8, photos: 0).availableRooms, [.livingroom, .bedroom, .entrance, .balcony])
        XCTAssertEqual(HomeVisitSnapshot(initialRoom: .livingroom, level: 10, photos: 0).availableRooms, [.livingroom, .bedroom, .entrance, .balcony, .loft])
    }

    func testLoftVisitLinkPreservesV12CompatibilityAndRoundTripsLoftFurnitureAndRenovation() throws {
        var state = DiaryGameState.fresh(now: 1_764_331_200_000)
        state.primaryCat.level = 9
        state.coins = 10_000
        state.home.activeSkin = .mint
        state.home.layout = [
            PlacedFurniture(id: .sofaCover, room: .livingroom, x: 0.7, bottom: 0.65, flip: false),
            PlacedFurniture(id: .catBed, room: .loft, x: 0.4, bottom: 0.7, flip: false),
        ]
        _ = DiaryRenovation.buy(&state, id: .debrisClear)
        _ = DiaryRenovation.buy(&state, id: .floorOak)
        _ = DiaryRenovation.buy(&state, id: .wallMint)
        _ = DiaryRenovation.buy(&state, id: .winArch)
        _ = DiaryRenovation.buy(&state, id: .lightRattan)

        let snap = DiaryVisit.snapshot(of: state, initialRoom: .loft)
        let card = VisitCard.home(from: "a1b2c3d4", home: snap)
        let query = DiaryVisit.encodeQuery(card)
        let url = try XCTUnwrap(DiaryVisit.universalLinkURL(for: card))

        // v1.2.0 compatibility: `rm` must stay within legacy l/b/e/y and `r` must have at most 4 dash parts
        let items = Dictionary(
            uniqueKeysWithValues: (URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems ?? [])
                .compactMap { item in item.value.map { (item.name, $0) } }
        )
        XCTAssertTrue(["l", "b", "e", "y"].contains(items["rm"] ?? ""), "rm must stay v1.2.0-compatible: \(query)")
        XCTAssertEqual(items["xrm"], "t")
        if let rVal = items["r"] {
            XCTAssertLessThanOrEqual(rVal.split(separator: "-").count, 4, "r must have <= 4 segments for v1.2.0")
        }
        XCTAssertNotNil(items["rf"], "loft furniture must be encoded in optional rf parameter")
        XCTAssertEqual(items["rn"], "11221", "loft renovation styles must encode compactly in rn")
        XCTAssertLessThan(query.count, 100, "Query should remain compact for QR scanning: \(query)")

        // v1.3 decode restores initialRoom = .loft, loft furniture, AND all 5 equipped renovation styles!
        let decoded = try XCTUnwrap(DiaryVisit.decode(url: url))
        XCTAssertEqual(decoded.homeSnapshot.initialRoom, .loft)
        XCTAssertEqual(decoded.homeSnapshot.furniture(in: .livingroom), [.sofaCover])
        XCTAssertEqual(decoded.homeSnapshot.furniture(in: .loft), [.catBed])
        XCTAssertEqual(decoded.homeSnapshot.loftRenovation.equipped[.debris], .debrisClear)
        XCTAssertEqual(decoded.homeSnapshot.loftRenovation.equipped[.floor], .floorOak)
        XCTAssertEqual(decoded.homeSnapshot.loftRenovation.equipped[.wall], .wallMint)
        XCTAssertEqual(decoded.homeSnapshot.loftRenovation.equipped[.window], .winArch)
        XCTAssertEqual(decoded.homeSnapshot.loftRenovation.equipped[.light], .lightRattan)
    }
}
