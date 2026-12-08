import Foundation

// MARK: - Loft Hard Renovation Types (v1.3 PR A)

public enum RenoSlot: String, Codable, CaseIterable, Hashable, Identifiable, Sendable {
    case debris
    case floor
    case wall
    case window
    case light

    public var id: String { rawValue }
}

public enum RenoStyleID: String, Codable, CaseIterable, Hashable, Identifiable, Sendable {
    case debrisClear = "debris_clear"

    case floorOak = "floor_oak"
    case floorHerringbone = "floor_herringbone"
    case floorTerrazzo = "floor_terrazzo"

    case wallCream = "wall_cream"
    case wallMint = "wall_mint"
    case wallStripe = "wall_stripe"

    case winSunlight = "win_sunlight"
    case winArch = "win_arch"
    case winSheer = "win_sheer"

    case lightRattan = "light_rattan"
    case lightCloud = "light_cloud"
    case lightStar = "light_star"

    public var id: String { rawValue }

    public var slot: RenoSlot {
        switch self {
        case .debrisClear:
            return .debris
        case .floorOak, .floorHerringbone, .floorTerrazzo:
            return .floor
        case .wallCream, .wallMint, .wallStripe:
            return .wall
        case .winSunlight, .winArch, .winSheer:
            return .window
        case .lightRattan, .lightCloud, .lightStar:
            return .light
        }
    }

    /// Overlay image asset name inside `Assets.xcassets`.
    /// `.debrisClear` removes `reno_debris_raw` rather than drawing an overlay.
    public var overlayAssetName: String? {
        switch self {
        case .debrisClear:
            return nil
        default:
            return "reno_\(rawValue)"
        }
    }
}

public struct RenoStyleDef: Equatable, Identifiable, Sendable {
    public let id: RenoStyleID
    public let slot: RenoSlot
    public let price: Int

    public init(id: RenoStyleID, slot: RenoSlot, price: Int) {
        self.id = id
        self.slot = slot
        self.price = price
    }
}

public struct RenovationState: Codable, Equatable, Sendable {
    public var owned: [RenoStyleID]
    public var equipped: [RenoSlot: RenoStyleID]
    public var inviteSeen: Bool
    /// Timestamp when player first entered the Lv.9 Loft (used for Before poster date & `photo_reno_01`).
    public var movedInAt: Int64?
    /// Timestamp when all 5 hard-renovation slots were first completed (used for duration days & `photo_reno_06`).
    public var completedAt: Int64?

    public static let empty = RenovationState(
        owned: [],
        equipped: [:],
        inviteSeen: false,
        movedInAt: nil,
        completedAt: nil
    )

    public init(
        owned: [RenoStyleID] = [],
        equipped: [RenoSlot: RenoStyleID] = [:],
        inviteSeen: Bool = false,
        movedInAt: Int64? = nil,
        completedAt: Int64? = nil
    ) {
        let sanitized = Self.sanitize(owned: owned, equipped: equipped)
        self.owned = sanitized.owned
        self.equipped = sanitized.equipped
        self.inviteSeen = inviteSeen
        self.movedInAt = movedInAt
        self.completedAt = completedAt
    }

    enum CodingKeys: String, CodingKey {
        case owned, equipped, inviteSeen, movedInAt, completedAt
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        // Require core renovation fields to be present and non-null so a truncated/corrupt primary save
        // throws and lets `DiarySaveRepository` recover the intact backup instead of silently wiping progress.
        let rawOwned = try c.decode([String].self, forKey: .owned)
        let parsedOwned = rawOwned.compactMap(RenoStyleID.init(rawValue:))

        var parsedEquipped: [RenoSlot: RenoStyleID] = [:]
        let rawEquipped = try c.decode([String: String?].self, forKey: .equipped)
        for (slotKey, styleKey) in rawEquipped {
            guard let slot = RenoSlot(rawValue: slotKey),
                  let styleKey,
                  let style = RenoStyleID(rawValue: styleKey) else {
                continue
            }
            parsedEquipped[slot] = style
        }

        let sanitized = Self.sanitize(owned: parsedOwned, equipped: parsedEquipped)
        self.owned = sanitized.owned
        self.equipped = sanitized.equipped
        self.inviteSeen = try c.decode(Bool.self, forKey: .inviteSeen)
        self.movedInAt = try c.decodeIfPresent(Int64.self, forKey: .movedInAt)
        self.completedAt = try c.decodeIfPresent(Int64.self, forKey: .completedAt)
    }

    public func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(owned.map(\.rawValue), forKey: .owned)
        var rawEquipped: [String: String] = [:]
        for (slot, style) in equipped {
            rawEquipped[slot.rawValue] = style.rawValue
        }
        try c.encode(rawEquipped, forKey: .equipped)
        try c.encode(inviteSeen, forKey: .inviteSeen)
        try c.encodeIfPresent(movedInAt, forKey: .movedInAt)
        try c.encodeIfPresent(completedAt, forKey: .completedAt)
    }

    /// Strips duplicates, unknown styles, mismatched slot assignments, and equipped entries not in `owned`.
    public static func sanitize(
        owned: [RenoStyleID],
        equipped: [RenoSlot: RenoStyleID]
    ) -> (owned: [RenoStyleID], equipped: [RenoSlot: RenoStyleID]) {
        var seen: Set<RenoStyleID> = []
        var cleanOwned: [RenoStyleID] = []
        for id in owned where seen.insert(id).inserted {
            cleanOwned.append(id)
        }
        let ownedSet = Set(cleanOwned)
        var cleanEquipped: [RenoSlot: RenoStyleID] = [:]
        for slot in RenoSlot.allCases {
            if let candidate = equipped[slot],
               candidate.slot == slot,
               ownedSet.contains(candidate) {
                cleanEquipped[slot] = candidate
            }
        }
        // Once debris is cleared (owned), it cannot be unequipped back into raw boxes.
        if ownedSet.contains(.debrisClear) {
            cleanEquipped[.debris] = .debrisClear
        }
        return (cleanOwned, cleanEquipped)
    }

    public var isValid: Bool {
        let ownedSet = Set(owned)
        guard ownedSet.count == owned.count else { return false }
        for (slot, style) in equipped {
            guard style.slot == slot, ownedSet.contains(style) else { return false }
        }
        if ownedSet.contains(.debrisClear), equipped[.debris] != .debrisClear {
            return false
        }
        if let movedInAt, !DayClock.isValidTimestamp(movedInAt) {
            return false
        }
        if let completedAt, !DayClock.isValidTimestamp(completedAt) {
            return false
        }
        return true
    }
}

public enum RenovationFailure: String, Equatable, Sendable {
    case loftLocked
    case alreadyOwned
    case debrisNotCleared
    case insufficientCoins
    case notOwned
}

public enum BuyRenovationResult: Equatable, Sendable {
    case bought(slot: RenoSlot, id: RenoStyleID, price: Int, firstForSlot: Bool, allCompleted: Bool, newPhotos: [String])
    case failed(RenovationFailure)
}

public enum EquipRenovationResult: Equatable, Sendable {
    case equipped(slot: RenoSlot, id: RenoStyleID)
    case failed(RenovationFailure)
}

/// Pure derived positive comfort summary for the Lv.9 Loft (0..100, zero penalties).
public struct ComfortInfo: Equatable, Sendable {
    public let score: Int
    public let hardScore: Int
    public let softScore: Int
    public let hardSlotsDone: Int
    public let loftFurnitureCount: Int
    public let countedFurnitureCount: Int
    public let tierIndex: Int
    public let moodBaseline: Double
    public let satietyDecayScale: Double
    public let rareTreasureBoost: Double

    public init(
        score: Int,
        hardScore: Int,
        softScore: Int,
        hardSlotsDone: Int,
        loftFurnitureCount: Int,
        countedFurnitureCount: Int,
        tierIndex: Int,
        moodBaseline: Double,
        satietyDecayScale: Double,
        rareTreasureBoost: Double
    ) {
        self.score = score
        self.hardScore = hardScore
        self.softScore = softScore
        self.hardSlotsDone = hardSlotsDone
        self.loftFurnitureCount = loftFurnitureCount
        self.countedFurnitureCount = countedFurnitureCount
        self.tierIndex = tierIndex
        self.moodBaseline = moodBaseline
        self.satietyDecayScale = satietyDecayScale
        self.rareTreasureBoost = rareTreasureBoost
    }
}

public enum DiaryRenovation {
    public static let rawDebrisAssetName = "reno_debris_raw"
    public static let entryPhotoID = "photo_reno_01"
    public static let completedPhotoID = "photo_reno_06"

    public static func photoID(for slot: RenoSlot) -> String? {
        switch slot {
        case .debris: "photo_reno_02"
        case .floor: "photo_reno_03"
        case .wall: "photo_reno_04"
        case .window: "photo_reno_05"
        case .light: nil
        }
    }

    public static let styles: [RenoStyleDef] = [
        // Step 1: Clear moving boxes (260)
        RenoStyleDef(id: .debrisClear, slot: .debris, price: 260),
        // Step 2: Floor (3 styles)
        RenoStyleDef(id: .floorOak, slot: .floor, price: 680),
        RenoStyleDef(id: .floorHerringbone, slot: .floor, price: 920),
        RenoStyleDef(id: .floorTerrazzo, slot: .floor, price: 850),
        // Step 3: Wall (3 styles)
        RenoStyleDef(id: .wallCream, slot: .wall, price: 720),
        RenoStyleDef(id: .wallMint, slot: .wall, price: 960),
        RenoStyleDef(id: .wallStripe, slot: .wall, price: 1_080),
        // Step 4: Window (3 styles)
        RenoStyleDef(id: .winSunlight, slot: .window, price: 1_100),
        RenoStyleDef(id: .winArch, slot: .window, price: 1_350),
        RenoStyleDef(id: .winSheer, slot: .window, price: 1_200),
        // Step 5: Ceiling Light (3 styles)
        RenoStyleDef(id: .lightRattan, slot: .light, price: 880),
        RenoStyleDef(id: .lightCloud, slot: .light, price: 1_020),
        RenoStyleDef(id: .lightStar, slot: .light, price: 1_150),
    ]

    public static let styleByID: [RenoStyleID: RenoStyleDef] = Dictionary(
        uniqueKeysWithValues: styles.map { ($0.id, $0) }
    )

    public static func styleDef(_ id: RenoStyleID) -> RenoStyleDef {
        styleByID[id]!
    }

    public static func styles(for slot: RenoSlot) -> [RenoStyleDef] {
        styles.filter { $0.slot == slot }
    }

    public static func isLoftUnlocked(_ state: DiaryGameState, balance: DiaryBalance = .default) -> Bool {
        DiaryProgression.roomUnlocked(state, room: .loft, balance: balance)
    }

    public static func isDebrisCleared(_ state: DiaryGameState) -> Bool {
        state.home.renovation.owned.contains(.debrisClear)
    }

    public static func progress(_ state: DiaryGameState) -> (done: Int, total: Int) {
        let done = RenoSlot.allCases.filter { state.home.renovation.equipped[$0] != nil }.count
        return (done, RenoSlot.allCases.count)
    }

    public static func isAllCompleted(_ state: DiaryGameState) -> Bool {
        progress(state).done == RenoSlot.allCases.count
    }

    public static func shouldShowLoftInvite(_ state: DiaryGameState, balance: DiaryBalance = .default) -> Bool {
        isLoftUnlocked(state, balance: balance)
            && !state.home.renovation.inviteSeen
            && state.home.renovation.owned.isEmpty
    }

    public static func canBuy(
        _ state: DiaryGameState,
        id: RenoStyleID,
        balance: DiaryBalance = .default
    ) -> RenovationFailure? {
        guard isLoftUnlocked(state, balance: balance) else { return .loftLocked }
        if state.home.renovation.owned.contains(id) { return .alreadyOwned }
        if id.slot != .debris && !isDebrisCleared(state) { return .debrisNotCleared }
        let def = styleDef(id)
        guard state.coins >= def.price else { return .insufficientCoins }
        return nil
    }

    /// Records first entry into the Lv.9 Loft (`movedInAt`) and captures `photo_reno_01` once.
    @discardableResult
    public static func enterLoft(
        _ state: inout DiaryGameState,
        now: Int64,
        balance: DiaryBalance = .default
    ) -> String? {
        guard isLoftUnlocked(state, balance: balance) else { return nil }
        let hasPriorProgress = !state.home.renovation.owned.isEmpty
            || !state.home.renovation.equipped.isEmpty
            || state.home.renovation.completedAt != nil
        if state.home.renovation.movedInAt == nil && !hasPriorProgress {
            state.home.renovation.movedInAt = now
        }
        state.home.renovation.inviteSeen = true
        guard !state.diary.photos.contains(entryPhotoID) else { return nil }
        state.addPhoto(entryPhotoID, now: now)
        return entryPhotoID
    }

    public static func buy(
        _ state: inout DiaryGameState,
        id: RenoStyleID,
        equip: Bool = true,
        now: Int64? = nil,
        balance: DiaryBalance = .default
    ) -> BuyRenovationResult {
        if let failure = canBuy(state, id: id, balance: balance) {
            return .failed(failure)
        }
        let ts = now ?? state.updatedAt
        let def = styleDef(id)
        let firstForSlot = state.home.renovation.equipped[def.slot] == nil
        let wasCompleted = isAllCompleted(state)
        let hadNoPriorProgress = state.home.renovation.owned.isEmpty
            && state.home.renovation.equipped.isEmpty
            && state.home.renovation.completedAt == nil
        state.coins -= def.price
        state.home.renovation.owned.append(id)
        if equip || firstForSlot {
            state.home.renovation.equipped[def.slot] = id
        }
        state.home.renovation.inviteSeen = true
        if state.home.renovation.movedInAt == nil && hadNoPriorProgress {
            state.home.renovation.movedInAt = ts
        }
        var newPhotos: [String] = []
        if firstForSlot, let slotPhoto = photoID(for: def.slot), !state.diary.photos.contains(slotPhoto) {
            state.addPhoto(slotPhoto, now: ts)
            newPhotos.append(slotPhoto)
        }
        let allCompleted = !wasCompleted && isAllCompleted(state)
        if allCompleted {
            if state.home.renovation.completedAt == nil {
                state.home.renovation.completedAt = ts
            }
            if !state.diary.photos.contains(completedPhotoID) {
                state.addPhoto(completedPhotoID, now: ts)
                newPhotos.append(completedPhotoID)
            }
        }
        return .bought(
            slot: def.slot,
            id: id,
            price: def.price,
            firstForSlot: firstForSlot,
            allCompleted: allCompleted,
            newPhotos: newPhotos
        )
    }

    /// Number of calendar days between moving into the loft and finishing (or `now` if still renovating).
    /// Returns `nil` when `movedInAt` is unknown (e.g. a v6 save that renovated before move-in timestamps existed).
    public static func renovationDays(
        _ state: DiaryGameState,
        now: Int64,
        calendar: Calendar = .current
    ) -> Int? {
        guard let start = state.home.renovation.movedInAt else { return nil }
        let end = state.home.renovation.completedAt ?? now
        return max(1, DayClock.daysTogether(createdAt: start, now: max(start, end), calendar: calendar))
    }

    public static func equip(
        _ state: inout DiaryGameState,
        id: RenoStyleID,
        balance: DiaryBalance = .default
    ) -> EquipRenovationResult {
        guard isLoftUnlocked(state, balance: balance) else { return .failed(.loftLocked) }
        guard state.home.renovation.owned.contains(id) else { return .failed(.notOwned) }
        let slot = id.slot
        state.home.renovation.equipped[slot] = id
        return .equipped(slot: slot, id: id)
    }

    // MARK: - Positive Loft Comfort System (v1.3 PR B — pure derived, zero penalty)

    /// Returns 0-score default baseline whenever the Lv.9 Loft is still locked so Lv.1..8 gameplay is 100% untouched.
    public static func comfort(
        _ state: DiaryGameState,
        balance: DiaryBalance = .default
    ) -> ComfortInfo {
        let baseMood = balance.cat.moodBaseline
        guard isLoftUnlocked(state, balance: balance) else {
            return ComfortInfo(
                score: 0,
                hardScore: 0,
                softScore: 0,
                hardSlotsDone: 0,
                loftFurnitureCount: 0,
                countedFurnitureCount: 0,
                tierIndex: 0,
                moodBaseline: baseMood,
                satietyDecayScale: 1.0,
                rareTreasureBoost: 0
            )
        }

        let cfg = balance.renovation
        let hardSlotsDone = progress(state).done
        let maxHard = RenoSlot.allCases.count * max(0, cfg.comfortPerSlot)
        let hardScore = min(maxHard, hardSlotsDone * max(0, cfg.comfortPerSlot))

        let loftFurnitureCount = state.home.layout.filter { $0.room == .loft }.count
        let countedFurniture = min(max(0, cfg.maxFurnitureCount), loftFurnitureCount)
        let softScore = countedFurniture * max(0, cfg.comfortPerFurniture)
        let score = min(100, max(0, hardScore + softScore))

        var tierIndex = 0
        var resolvedTier = cfg.tiers.first ?? .init(minScore: 0, moodBaseline: baseMood, satietyDecayScale: 1.0, rareTreasureBoost: 0)
        for (index, tier) in cfg.tiers.enumerated() where score >= tier.minScore {
            tierIndex = index
            resolvedTier = tier
        }

        // Zero-penalty red line: comfort can only improve moodBaseline / satietyDecayScale / rareTreasureBoost.
        let safeMoodBaseline = max(baseMood, resolvedTier.moodBaseline)
        let safeDecayScale = min(1.0, max(0.25, resolvedTier.satietyDecayScale))
        let safeRareBoost = max(0.0, resolvedTier.rareTreasureBoost)

        return ComfortInfo(
            score: score,
            hardScore: hardScore,
            softScore: softScore,
            hardSlotsDone: hardSlotsDone,
            loftFurnitureCount: loftFurnitureCount,
            countedFurnitureCount: countedFurniture,
            tierIndex: tierIndex,
            moodBaseline: safeMoodBaseline,
            satietyDecayScale: safeDecayScale,
            rareTreasureBoost: safeRareBoost
        )
    }

    public static func nextComfortTier(
        after info: ComfortInfo,
        balance: DiaryBalance = .default
    ) -> (tierIndex: Int, minScore: Int)? {
        let nextIndex = info.tierIndex + 1
        guard balance.renovation.tiers.indices.contains(nextIndex) else { return nil }
        return (nextIndex, balance.renovation.tiers[nextIndex].minScore)
    }
}
