import Foundation

// MARK: - Serverless Friend Room Visit Protocol (v1.2.0 M4 / PR C)

/// Read-only snapshot of a player's cat room encoded into a serverless share link / QR code.
/// Strictly excludes custom cat names and any free-form user text (App Store Guideline 1.2).
public struct HomeVisitSnapshot: Equatable, Sendable {
    public var initialRoom: RoomID
    public var activeSkin: RoomSkinID
    public var hasXueqiu: Bool
    /// Furniture placed in each room (deduplicated across rooms in canonical order).
    public var roomFurniture: [RoomID: [FurnitureID]]
    /// Primary cat bond level clamped to `1...maxLevel`.
    public var level: Int
    /// Collected core diary photos clamped to `0...corePhotoTotal`.
    public var photos: Int
    /// Host's equipped Lv.9 loft hard renovation styles (optional v1.3 extension).
    public var loftRenovation: RenovationState

    public init(
        initialRoom: RoomID,
        activeSkin: RoomSkinID = .defaultSkin,
        hasXueqiu: Bool = false,
        roomFurniture: [RoomID: [FurnitureID]] = [:],
        level: Int,
        photos: Int,
        loftRenovation: RenovationState = .empty
    ) {
        self.initialRoom = initialRoom
        self.activeSkin = activeSkin
        self.hasXueqiu = hasXueqiu
        self.roomFurniture = roomFurniture
        self.level = level
        self.photos = photos
        self.loftRenovation = loftRenovation
    }

    public func furniture(in room: RoomID) -> [FurnitureID] {
        roomFurniture[room] ?? []
    }

    /// Rooms available to browse during a friend visit:
    /// includes every room unlocked at `level`, plus `.livingroom`, `initialRoom`, and any room with placed furniture, in `RoomID.allCases` order.
    public func availableRooms(balance: DiaryBalance = .default) -> [RoomID] {
        RoomID.allCases.filter { room in
            level >= DiaryProgression.unlockLevel(for: .room(room), balance: balance)
                || room == .livingroom
                || room == initialRoom
                || !(roomFurniture[room]?.isEmpty ?? true)
        }
    }

    public var availableRooms: [RoomID] {
        availableRooms(balance: .default)
    }

    /// Reconstructs `PlacedFurniture` for rendering `room` in `VisitorOverlayView` / `RoomStageSnapshotView`
    /// using catalog default coordinates (since share links only carry compact furniture bitmasks).
    public func placedFurniture(in room: RoomID) -> [PlacedFurniture] {
        furniture(in: room).compactMap { id in
            guard let def = DiaryCatalog.furnitureDef(id) else { return nil }
            return PlacedFurniture(
                id: id,
                room: room,
                x: def.defaultX,
                bottom: def.defaultBottom,
                flip: false
            )
        }
    }
}

public enum VisitCard: Equatable, Sendable {
    case home(from: String, home: HomeVisitSnapshot)
    case reply(from: String, to: String, messageIndex: Int, home: HomeVisitSnapshot)

    public var senderID: String {
        switch self {
        case .home(let from, _), .reply(let from, _, _, _):
            from
        }
    }

    public var homeSnapshot: HomeVisitSnapshot {
        switch self {
        case .home(_, let home), .reply(_, _, _, let home):
            home
        }
    }
}

public enum DiaryVisit {
    public static let version = 1
    public static let universalLinkOrigin = "https://wwwstationcat.org"
    public static let universalLinkPath = "/visit"
    public static let customScheme = "catlife"
    public static let customHost = "visit"
    public static let visitIDLength = 8
    public static let replyMessageCount = 4

    /// Append-only bit index table for all `FurnitureID` values.
    /// NEVER delete or reorder existing entries; new furniture in future versions must be appended at the end.
    public static let visitFurnitureOrder: [FurnitureID] = [
        // Basic purchasable (0..11) — matches WeChat PR C order
        .windowCushion, .cardboardBox, .plant, .tunnel, .sofaCover, .foodBowl,
        .catBed, .rug, .hammock, .waterFountain, .bookshelf, .wallShelf,
        // Customer gifts (12..14)
        .giftAjian, .giftGrandma, .giftPetshop,
        // Winter theme (15..22)
        .winterKotatsu, .winterHeater, .winterTeaTray, .winterKnitBed,
        .winterLamp, .winterBlanketRack, .winterFireplaceMat, .winterFairyLights,
        // Spring theme (23..30)
        .springSakuraPot, .springRattanChair, .springFlowerRack, .springWindchime,
        .springPicnicMat, .springTeaTable, .springCloudPillow, .springCurtain,
        // Festival limited (31..33)
        .xmasStocking, .xmasTree, .xmasGiftbed,
    ]

    private static let furnitureBitIndex: [FurnitureID: Int] = Dictionary(
        uniqueKeysWithValues: visitFurnitureOrder.enumerated().map { ($0.element, $0.offset) }
    )

    private static let skinOrder: [RoomSkinID] = [.defaultSkin, .honey, .mint, .sakura]

    public static func isValidVisitID(_ raw: String) -> Bool {
        guard raw.utf8.count == visitIDLength else { return false }
        return raw.utf8.allSatisfy { b in
            (b >= 0x30 && b <= 0x39) || (b >= 0x61 && b <= 0x7A)
        }
    }

    public static func generateVisitID(using rng: inout some RandomNumberGenerator) -> String {
        let alphabet = Array("0123456789abcdefghijklmnopqrstuvwxyz")
        return String((0..<visitIDLength).map { _ in
            alphabet[Int.random(in: 0..<alphabet.count, using: &rng)]
        })
    }

    public static func snapshot(
        of state: DiaryGameState,
        initialRoom: RoomID,
        balance: DiaryBalance = .default
    ) -> HomeVisitSnapshot {
        let clampedLevel = min(balance.cat.maxLevel, max(1, state.primaryCat.level))
        let maxPhotos = DiaryMilestones.corePhotoTotal
        let coreIDs = Set(DiaryCatalog.photos.map(\.id))
        let gotCore = state.diary.photos.filter { coreIDs.contains($0) }.count
        let clampedPhotos = min(maxPhotos, max(0, gotCore))

        var seen = Set<FurnitureID>()
        var grouped: [RoomID: [FurnitureID]] = [:]
        for placed in state.home.layout {
            guard furnitureBitIndex[placed.id] != nil, seen.insert(placed.id).inserted else { continue }
            grouped[placed.room, default: []].append(placed.id)
        }
        for room in RoomID.allCases {
            if let items = grouped[room] {
                grouped[room] = items.sorted { (furnitureBitIndex[$0] ?? 0) < (furnitureBitIndex[$1] ?? 0) }
            }
        }

        return HomeVisitSnapshot(
            initialRoom: initialRoom,
            activeSkin: state.home.activeSkin,
            hasXueqiu: state.cats[.xueqiu] != nil,
            roomFurniture: grouped,
            level: clampedLevel,
            photos: clampedPhotos,
            loftRenovation: state.home.renovation
        )
    }

    // MARK: - Encoding

    private static let legacyRooms: [RoomID] = [.livingroom, .bedroom, .entrance, .balcony]

    public static func encodeQuery(_ card: VisitCard, balance: DiaryBalance = .default) -> String {
        var pairs: [(String, String)] = [("v", String(version))]
        let home: HomeVisitSnapshot
        switch card {
        case .home(let from, let snap):
            pairs.append(("t", "h"))
            pairs.append(("k", from))
            home = snap
        case .reply(let from, let to, let messageIndex, let snap):
            pairs.append(("t", "r"))
            pairs.append(("k", from))
            pairs.append(("to", to))
            pairs.append(("m", String(min(replyMessageCount - 1, max(0, messageIndex)))))
            home = snap
        }

        // Keep `rm` within v1.2.0's 4 legacy room codes (`l/b/e/y`) and put `.loft` in optional `xrm=t`
        // so v1.2.0 clients still open the link cleanly instead of rejecting it as malformed.
        if home.initialRoom == .loft {
            pairs.append(("rm", roomCode(for: .livingroom)))
            pairs.append(("xrm", "t"))
        } else {
            pairs.append(("rm", roomCode(for: home.initialRoom)))
        }
        if let skinIdx = skinOrder.firstIndex(of: home.activeSkin), skinIdx > 0 {
            pairs.append(("sk", String(skinIdx)))
        }
        if home.hasXueqiu {
            pairs.append(("xq", "1"))
        }

        // Keep `r` capped at v1.2.0's 4 legacy rooms; encode loft furniture in optional `rf` bitmask.
        var roomMasks = legacyRooms.map { encodeFurnitureBitmask(home.furniture(in: $0)) }
        while roomMasks.last == 0 {
            roomMasks.removeLast()
        }
        if !roomMasks.isEmpty {
            pairs.append(("r", roomMasks.map { String($0, radix: 36) }.joined(separator: "-")))
        }
        let loftMask = encodeFurnitureBitmask(home.furniture(in: .loft))
        if loftMask != 0 {
            pairs.append(("rf", String(loftMask, radix: 36)))
        }
        if let renoCode = encodeLoftRenovation(home.loftRenovation) {
            pairs.append(("rn", renoCode))
        }

        let clampedLv = min(balance.cat.maxLevel, max(1, home.level))
        let clampedPhotos = min(DiaryMilestones.corePhotoTotal, max(0, home.photos))
        pairs.append(("lv", String(clampedLv)))
        pairs.append(("p", String(clampedPhotos)))

        return pairs.map { "\($0.0)=\($0.1)" }.joined(separator: "&")
    }

    public static func universalLinkURL(for card: VisitCard, balance: DiaryBalance = .default) -> URL? {
        let q = encodeQuery(card, balance: balance)
        return URL(string: "\(universalLinkOrigin)\(universalLinkPath)?\(q)")
    }

    public static func customSchemeURL(for card: VisitCard, balance: DiaryBalance = .default) -> URL? {
        let q = encodeQuery(card, balance: balance)
        return URL(string: "\(customScheme)://\(customHost)?\(q)")
    }

    // MARK: - Decoding (Never throws; returns nil on any malformed input)

    public static func decode(query: [String: String], balance: DiaryBalance = .default) -> VisitCard? {
        guard query["v"] == String(version) else { return nil }
        guard let kind = query["t"], kind == "h" || kind == "r" else { return nil }
        guard let from = query["k"], isValidVisitID(from) else { return nil }
        guard let rmRaw = query["rm"], var initialRoom = roomFromCode(rmRaw) else { return nil }
        if let xrmRaw = query["xrm"] {
            guard xrmRaw == "t" else { return nil }
            initialRoom = .loft
        }
        guard let lvRaw = query["lv"], let rawLv = parseStrictInt(lvRaw) else { return nil }
        guard let pRaw = query["p"], let rawPhotos = parseStrictInt(pRaw) else { return nil }

        let activeSkin: RoomSkinID
        if let skRaw = query["sk"] {
            guard let rawSk = parseStrictInt(skRaw) else { return nil }
            let clampedSk = min(skinOrder.count - 1, max(0, rawSk))
            activeSkin = skinOrder[clampedSk]
        } else {
            activeSkin = .defaultSkin
        }

        let hasXueqiu: Bool
        if let xqRaw = query["xq"] {
            guard xqRaw == "0" || xqRaw == "1" else { return nil }
            hasXueqiu = (xqRaw == "1")
        } else {
            hasXueqiu = false
        }

        var seen = Set<FurnitureID>()
        var grouped: [RoomID: [FurnitureID]] = [:]
        var hasPerRoomMask = false

        if let packedRooms = query["r"], !packedRooms.isEmpty {
            let parts = packedRooms.split(separator: "-", omittingEmptySubsequences: false)
            guard parts.count <= RoomID.allCases.count else { return nil }
            hasPerRoomMask = true
            for (idx, part) in parts.enumerated() {
                guard let lowBits = parseBase36Low64Bits(String(part)) else { return nil }
                let room = RoomID.allCases[idx]
                let items = decodeFurnitureBitmask(lowBits).filter { seen.insert($0).inserted }
                if !items.isEmpty {
                    grouped[room] = items
                }
            }
        }

        // Optional v1.3 loft furniture bitmask (`rf`) kept separate from legacy 4-room `r` for v1.2.0 compatibility.
        if let loftRaw = query["rf"], !loftRaw.isEmpty {
            guard let lowBits = parseBase36Low64Bits(loftRaw) else { return nil }
            let items = decodeFurnitureBitmask(lowBits).filter { seen.insert($0).inserted }
            if !items.isEmpty {
                grouped[.loft, default: []].append(contentsOf: items)
            }
        }

        // Optional v1.3 loft hard-renovation state (`rn`).
        let loftRenovation: RenovationState
        if let renoRaw = query["rn"], !renoRaw.isEmpty {
            guard let decoded = decodeLoftRenovation(renoRaw) else { return nil }
            loftRenovation = decoded
        } else {
            loftRenovation = .empty
        }

        // Backward-compatible single `f` bitmask support (maps each item to its catalog default room).
        if !hasPerRoomMask, let legacyRaw = query["f"], !legacyRaw.isEmpty {
            guard let lowBits = parseBase36Low64Bits(legacyRaw) else { return nil }
            for id in decodeFurnitureBitmask(lowBits) where seen.insert(id).inserted {
                let targetRoom = DiaryCatalog.furnitureDef(id)?.room ?? .livingroom
                grouped[targetRoom, default: []].append(id)
            }
        }

        let snapshot = HomeVisitSnapshot(
            initialRoom: initialRoom,
            activeSkin: activeSkin,
            hasXueqiu: hasXueqiu,
            roomFurniture: grouped,
            level: min(balance.cat.maxLevel, max(1, rawLv)),
            photos: min(DiaryMilestones.corePhotoTotal, max(0, rawPhotos)),
            loftRenovation: loftRenovation
        )

        if kind == "h" {
            return .home(from: from, home: snapshot)
        } else {
            guard let to = query["to"], isValidVisitID(to) else { return nil }
            guard let mRaw = query["m"], let msgIdx = parseStrictInt(mRaw),
                  (0..<replyMessageCount).contains(msgIdx) else {
                return nil
            }
            return .reply(from: from, to: to, messageIndex: msgIdx, home: snapshot)
        }
    }

    public static func decode(url: URL, balance: DiaryBalance = .default) -> VisitCard? {
        guard let components = URLComponents(url: url, resolvingAgainstBaseURL: false) else { return nil }
        let scheme = components.scheme?.lowercased()
        let host = components.host?.lowercased()
        let path = components.path

        let isUniversalLink = (scheme == "https" && host == "wwwstationcat.org" && (path == "/visit" || path == "/visit/"))
        let isCustomScheme = (scheme == customScheme && host == customHost && (path.isEmpty || path == "/"))
        guard isUniversalLink || isCustomScheme else { return nil }

        guard let items = components.queryItems, !items.isEmpty else { return nil }
        let reservedKeys: Set<String> = ["v", "t", "k", "to", "m", "rm", "xrm", "sk", "xq", "r", "rf", "rn", "f", "lv", "p"]
        var dict: [String: String] = [:]
        for item in items {
            guard let value = item.value else { continue }
            if reservedKeys.contains(item.name), dict[item.name] != nil {
                // Reject duplicate protocol keys so ambiguous query strings cannot smuggle parameters.
                return nil
            }
            dict[item.name] = value
        }
        return decode(query: dict, balance: balance)
    }

    // MARK: - Private Helpers

    private static func roomCode(for room: RoomID) -> String {
        switch room {
        case .livingroom: "l"
        case .bedroom: "b"
        case .entrance: "e"
        case .balcony: "y"
        case .loft: "t"
        }
    }

    private static func roomFromCode(_ code: String) -> RoomID? {
        switch code {
        case "l": .livingroom
        case "b": .bedroom
        case "e": .entrance
        case "y": .balcony
        case "t": .loft
        default: nil
        }
    }

    private static let loftSlotStyles: [(slot: RenoSlot, styles: [RenoStyleID])] = [
        (.debris, [.debrisClear]),
        (.floor, [.floorOak, .floorHerringbone, .floorTerrazzo]),
        (.wall, [.wallCream, .wallMint, .wallStripe]),
        (.window, [.winSunlight, .winArch, .winSheer]),
        (.light, [.lightRattan, .lightCloud, .lightStar]),
    ]

    private static func encodeLoftRenovation(_ renovation: RenovationState) -> String? {
        guard !renovation.equipped.isEmpty else { return nil }
        var chars = ""
        chars.reserveCapacity(loftSlotStyles.count)
        for entry in loftSlotStyles {
            if let style = renovation.equipped[entry.slot],
               let idx = entry.styles.firstIndex(of: style) {
                chars.append(String(idx + 1))
            } else {
                chars.append("0")
            }
        }
        return chars == "00000" ? nil : chars
    }

    private static func decodeLoftRenovation(_ raw: String) -> RenovationState? {
        let bytes = Array(raw.utf8)
        guard bytes.count == loftSlotStyles.count else { return nil }
        var owned: [RenoStyleID] = []
        var equipped: [RenoSlot: RenoStyleID] = [:]
        for (i, entry) in loftSlotStyles.enumerated() {
            let b = bytes[i]
            guard b >= 0x30 && b <= 0x39 else { return nil }
            let digit = Int(b - 0x30)
            guard digit <= entry.styles.count else { return nil }
            if digit > 0 {
                let style = entry.styles[digit - 1]
                owned.append(style)
                equipped[entry.slot] = style
            }
        }
        return RenovationState(owned: owned, equipped: equipped, inviteSeen: !owned.isEmpty)
    }

    private static func encodeFurnitureBitmask(_ ids: [FurnitureID]) -> UInt64 {
        var mask: UInt64 = 0
        for id in ids {
            if let bit = furnitureBitIndex[id], bit >= 0, bit < 64 {
                mask |= (UInt64(1) << UInt64(bit))
            }
        }
        return mask
    }

    private static func decodeFurnitureBitmask(_ mask: UInt64) -> [FurnitureID] {
        var result: [FurnitureID] = []
        for (bit, id) in visitFurnitureOrder.enumerated() where bit < 64 {
            if (mask & (UInt64(1) << UInt64(bit))) != 0 {
                result.append(id)
            }
        }
        return result
    }

    /// Parses a lowercase `[0-9a-z]{1,24}` base36 integer modulo `2^64`.
    /// Wrapping `UInt64` arithmetic preserves exact low 64 bits (`bits 0..63`) so future high bits (`>=34`) are safely ignored without overflow errors.
    private static func parseBase36Low64Bits(_ raw: String) -> UInt64? {
        let bytes = Array(raw.utf8)
        guard !bytes.isEmpty, bytes.count <= 24 else { return nil }
        var acc: UInt64 = 0
        for b in bytes {
            let digit: UInt64
            if b >= 0x30 && b <= 0x39 {
                digit = UInt64(b - 0x30)
            } else if b >= 0x61 && b <= 0x7A {
                digit = UInt64(b - 0x61 + 10)
            } else {
                return nil
            }
            acc = (acc &* 36) &+ digit
        }
        return acc
    }

    private static func parseStrictInt(_ raw: String) -> Int? {
        let bytes = Array(raw.utf8)
        guard !bytes.isEmpty, bytes.count <= 9 else { return nil }
        var start = 0
        if bytes[0] == 0x2D { // '-'
            guard bytes.count > 1 else { return nil }
            start = 1
        }
        for b in bytes[start...] {
            guard b >= 0x30 && b <= 0x39 else { return nil }
        }
        return Int(raw)
    }
}
