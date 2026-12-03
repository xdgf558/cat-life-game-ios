import Foundation

// MARK: - Festival Framework & Christmas Stamp Card

public enum FestivalReward: Equatable, Hashable, Sendable {
    case furniture(FurnitureID)
    case treasure(TreasureID)
    case photo(String)
    case card
}

public enum FestivalSpeaker: Equatable, Hashable, Sendable {
    case cat
    case customer(CustomerID)
}

public struct FestivalReq: Equatable, Hashable, Sendable {
    public let points: Int?
    public let orders: Int?
    public let pets: Int?
    public let feeds: Int?
    public let interacts: Int?

    public init(
        points: Int? = nil,
        orders: Int? = nil,
        pets: Int? = nil,
        feeds: Int? = nil,
        interacts: Int? = nil
    ) {
        self.points = points
        self.orders = orders
        self.pets = pets
        self.feeds = feeds
        self.interacts = interacts
    }
}

public struct FestivalStationDef: Equatable, Identifiable, Sendable {
    public var id: Int { step }
    public let step: Int
    public let req: FestivalReq
    public let rewards: [FestivalReward]
    public let speaker: FestivalSpeaker

    public init(step: Int, req: FestivalReq, rewards: [FestivalReward], speaker: FestivalSpeaker) {
        self.step = step
        self.req = req
        self.rewards = rewards
        self.speaker = speaker
    }
}

public struct FestivalOfflineNoteDef: Equatable, Identifiable, Sendable {
    public let id: String
    public let furniture: FurnitureID?

    public init(id: String, furniture: FurnitureID? = nil) {
        self.id = id
        self.furniture = furniture
    }
}

public struct FestivalDef: Equatable, Identifiable, Sendable {
    public let id: FestivalID
    public let iconAssetName: String
    public let fromMonth: Int
    public let fromDay: Int
    public let toMonth: Int
    public let toDay: Int
    public let cardPhotoID: String
    public let offlineNotes: [FestivalOfflineNoteDef]
    public let dailyOrderCustomers: [CustomerID]
    public let stations: [FestivalStationDef]
}

public struct ActiveFestival: Equatable, Sendable {
    public let def: FestivalDef
    public let cycleKey: String
    public let cycleYear: Int
}

public struct FestivalProgress: Codable, Equatable, Sendable {
    public var cycleKey: String
    public var points: Int
    public var orders: Int
    public var pets: Int
    public var feeds: Int
    public var interacts: Int
    public var claimed: [Int]
    public var orderDoneDay: Int?
    public var order: CustomerOrder?
    public var introShown: Bool

    public init(
        cycleKey: String,
        points: Int = 0,
        orders: Int = 0,
        pets: Int = 0,
        feeds: Int = 0,
        interacts: Int = 0,
        claimed: [Int] = [],
        orderDoneDay: Int? = nil,
        order: CustomerOrder? = nil,
        introShown: Bool = false
    ) {
        self.cycleKey = cycleKey
        self.points = points
        self.orders = orders
        self.pets = pets
        self.feeds = feeds
        self.interacts = interacts
        self.claimed = claimed
        self.orderDoneDay = orderDoneDay
        self.order = order
        self.introShown = introShown
    }

    public static func empty(cycleKey: String) -> FestivalProgress {
        FestivalProgress(cycleKey: cycleKey)
    }
}

public struct FestivalDelta: Equatable, Sendable {
    public let points: Int
    public let orders: Int
    public let pets: Int
    public let feeds: Int
    public let interacts: Int

    public init(points: Int = 0, orders: Int = 0, pets: Int = 0, feeds: Int = 0, interacts: Int = 0) {
        self.points = points
        self.orders = orders
        self.pets = pets
        self.feeds = feeds
        self.interacts = interacts
    }
}

public struct GrantedFestivalReward: Equatable, Sendable {
    public let reward: FestivalReward
    public let coins: Int?
    public let isNew: Bool

    public init(reward: FestivalReward, coins: Int? = nil, isNew: Bool = true) {
        self.reward = reward
        self.coins = coins
        self.isNew = isNew
    }
}

public enum ClaimFestivalFailure: String, Equatable, Sendable {
    case inactive
    case unknownStep
    case claimed
    case notReady
}

public enum ClaimFestivalResult: Equatable, Sendable {
    case claimed(
        festival: FestivalID,
        step: Int,
        station: FestivalStationDef,
        rewards: [GrantedFestivalReward],
        completedAll: Bool
    )
    case failed(ClaimFestivalFailure)
}

public enum DeliverFestivalOrderResult: Equatable, Sendable {
    case delivered(order: CustomerOrder, wage: Int, gift: FurnitureID?, story: StoryUnlock?)
    case notFound
    case missingItems
}

public enum DiaryFestival {
    public static let festivals: [FestivalDef] = [
        FestivalDef(
            id: .christmas,
            iconAssetName: "ui_event_christmas",
            fromMonth: 12,
            fromDay: 18,
            toMonth: 1,
            toDay: 3,
            cardPhotoID: "photo_xmas_02",
            offlineNotes: [
                .init(id: "festival.christmas.note.01", furniture: .xmasTree),
                .init(id: "festival.christmas.note.02", furniture: .xmasTree),
                .init(id: "festival.christmas.note.03"),
                .init(id: "festival.christmas.note.04"),
                .init(id: "festival.christmas.note.05"),
            ],
            dailyOrderCustomers: [.grandma, .ajian, .petshop],
            stations: [
                .init(
                    step: 1,
                    req: .init(orders: 1, pets: 1),
                    rewards: [.furniture(.xmasStocking)],
                    speaker: .cat
                ),
                .init(
                    step: 2,
                    req: .init(orders: 3, feeds: 2),
                    rewards: [.treasure(.xmasMitten)],
                    speaker: .customer(.grandma)
                ),
                .init(
                    step: 3,
                    req: .init(points: 40),
                    rewards: [.furniture(.xmasTree)],
                    speaker: .customer(.ajian)
                ),
                .init(
                    step: 4,
                    req: .init(points: 70, interacts: 6),
                    rewards: [.photo("photo_xmas_01")],
                    speaker: .cat
                ),
                .init(
                    step: 5,
                    req: .init(points: 100),
                    rewards: [.furniture(.xmasGiftbed), .photo("photo_xmas_02"), .card],
                    speaker: .customer(.petshop)
                ),
            ]
        ),
    ]

    public static func def(for id: FestivalID) -> FestivalDef {
        festivals.first { $0.id == id }!
    }

    // MARK: - Date Window

    private static func monthDay(_ month: Int, _ day: Int) -> Int {
        month * 100 + day
    }

    public static func parseCycleKey(_ key: String) -> (festival: FestivalID, year: Int)? {
        let parts = key.split(separator: ":")
        guard parts.count == 2,
              let id = FestivalID(rawValue: String(parts[0])),
              let year = Int(parts[1]),
              (1970...9999).contains(year) else {
            return nil
        }
        return (id, year)
    }

    private static func cycleYear(for def: FestivalDef, dayKey: Int) -> Int? {
        guard DayClock.isValidDayKey(dayKey) else { return nil }
        let nowMD = dayKey % 10_000
        let fromMD = monthDay(def.fromMonth, def.fromDay)
        let toMD = monthDay(def.toMonth, def.toDay)
        let year = dayKey / 10_000
        if fromMD <= toMD {
            return (nowMD >= fromMD && nowMD <= toMD) ? year : nil
        }
        if nowMD >= fromMD { return year }
        if nowMD <= toMD { return year - 1 }
        return nil
    }

    public static func activeFestival(onDayKey dayKey: Int, override: FestivalID? = nil) -> ActiveFestival? {
        guard DayClock.isValidDayKey(dayKey) else { return nil }
        for def in festivals {
            var year = cycleYear(for: def, dayKey: dayKey)
            if year == nil && override == def.id {
                let fromMD = monthDay(def.fromMonth, def.fromDay)
                let toMD = monthDay(def.toMonth, def.toDay)
                let baseYear = dayKey / 10_000
                year = (dayKey % 10_000 <= toMD && fromMD > toMD) ? (baseYear - 1) : baseYear
            }
            if let year {
                return ActiveFestival(def: def, cycleKey: "\(def.id.rawValue):\(year)", cycleYear: year)
            }
        }
        return nil
    }

    /// Monotonic game day matching daily rollover so clock rollback cannot reset or reopen a festival.
    public static func festivalDay(
        in state: DiaryGameState,
        now: Int64,
        calendar: Calendar = .current
    ) -> Int {
        DayClock.monotonicDayKey(now: now, lastDayKey: state.dayKey, calendar: calendar)
    }

    public static func currentFestival(
        in state: DiaryGameState,
        now: Int64,
        calendar: Calendar = .current,
        override: FestivalID? = nil
    ) -> ActiveFestival? {
        activeFestival(onDayKey: festivalDay(in: state, now: now, calendar: calendar), override: override)
    }

    /// True during the final 3 days of the active festival cycle.
    public static func isEndingSoon(_ active: ActiveFestival, dayKey: Int) -> Bool {
        guard let today = DayClock.utcDate(fromDayKey: dayKey) else { return false }
        let def = active.def
        let crosses = monthDay(def.fromMonth, def.fromDay) > monthDay(def.toMonth, def.toDay)
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = TimeZone(secondsFromGMT: 0) ?? .current
        var endComps = DateComponents()
        endComps.year = crosses ? active.cycleYear + 1 : active.cycleYear
        endComps.month = def.toMonth
        endComps.day = def.toDay
        guard let lastDay = cal.date(from: endComps),
              let endExclusive = cal.date(byAdding: .day, value: 1, to: lastDay) else {
            return false
        }
        return endExclusive.timeIntervalSince(today) <= 3.0 * 86_400.0
    }

    // MARK: - Progress Sync & Claims

    @discardableResult
    public static func syncFestival(
        _ state: inout DiaryGameState,
        now: Int64,
        calendar: Calendar = .current,
        balance: DiaryBalance = .default,
        override: FestivalID? = nil
    ) -> ActiveFestival? {
        let day = festivalDay(in: state, now: now, calendar: calendar)
        let active = activeFestival(onDayKey: day, override: override)
        let previousOrderID = state.festival?.order?.id
        let isStale: Bool = {
            guard let active, let saved = state.festival, saved.cycleKey != active.cycleKey,
                  let savedYear = parseCycleKey(saved.cycleKey)?.year else {
                return false
            }
            return savedYear > active.cycleYear
        }()

        guard let active, !isStale else {
            if state.festival != nil {
                state.festival?.order = nil
            }
            clearStaleFestivalTarget(&state, previousID: previousOrderID)
            return nil
        }

        if state.tutorialActive {
            clearStaleFestivalTarget(&state, previousID: previousOrderID)
            return nil
        }

        if state.festival?.cycleKey != active.cycleKey {
            state.festival = .empty(cycleKey: active.cycleKey)
        }
        var progress = state.festival ?? .empty(cycleKey: active.cycleKey)
        if progress.orderDoneDay == day {
            progress.order = nil
        } else if progress.order?.id != "x\(day)" {
            progress.order = festivalOrder(for: state, def: active.def, dayKey: day, balance: balance)
        }
        state.festival = progress
        clearStaleFestivalTarget(&state, previousID: previousOrderID)
        return active
    }

    private static func clearStaleFestivalTarget(_ state: inout DiaryGameState, previousID: String?) {
        guard let targetOrderID = state.target?.orderID else { return }
        if let previousID, targetOrderID == previousID, state.festival?.order?.id != previousID {
            state.target = nil
            return
        }
        if isFestivalOrderID(targetOrderID), state.festival?.order?.id != targetOrderID {
            state.target = nil
        }
    }

    public static func progress(
        in state: DiaryGameState,
        now: Int64,
        calendar: Calendar = .current,
        override: FestivalID? = nil
    ) -> (festival: ActiveFestival, progress: FestivalProgress, dayKey: Int)? {
        let day = festivalDay(in: state, now: now, calendar: calendar)
        guard let active = activeFestival(onDayKey: day, override: override),
              !state.tutorialActive,
              let saved = state.festival,
              saved.cycleKey == active.cycleKey else {
            return nil
        }
        return (active, saved, day)
    }

    private static func saturatingAdd(_ a: Int, _ b: Int) -> Int {
        guard b > 0 else { return a }
        let (sum, overflow) = a.addingReportingOverflow(b)
        return overflow ? Int.max : sum
    }

    public static func addProgress(
        _ state: inout DiaryGameState,
        now: Int64,
        delta: FestivalDelta,
        calendar: Calendar = .current,
        override: FestivalID? = nil
    ) {
        guard progress(in: state, now: now, calendar: calendar, override: override) != nil,
              var saved = state.festival else {
            return
        }
        saved.points = saturatingAdd(saved.points, delta.points)
        saved.orders = saturatingAdd(saved.orders, delta.orders)
        saved.pets = saturatingAdd(saved.pets, delta.pets)
        saved.feeds = saturatingAdd(saved.feeds, delta.feeds)
        saved.interacts = saturatingAdd(saved.interacts, delta.interacts)
        state.festival = saved
    }

    public static func delta(for event: DiaryGameEvent, balance: DiaryBalance = .default) -> FestivalDelta? {
        let pts = balance.festival.points
        switch event {
        case .orderDelivered(let order, _, _):
            let points = isFestivalOrderID(order.id) ? pts.festivalOrder : pts.order
            return FestivalDelta(points: points, orders: 1)
        case .catPetted:
            return FestivalDelta(points: pts.pet, pets: 1, interacts: 1)
        case .catFed:
            return FestivalDelta(points: pts.feed, feeds: 1, interacts: 1)
        case .catPlayed:
            return FestivalDelta(points: pts.play, interacts: 1)
        case .basketChanged(let item):
            return item != nil ? FestivalDelta(interacts: 1) : nil
        case .wishCompleted:
            return FestivalDelta(points: pts.wish)
        case .catReturned:
            return FestivalDelta(points: pts.outing)
        default:
            return nil
        }
    }

    public static func stationReady(_ progress: FestivalProgress, station: FestivalStationDef) -> Bool {
        let r = station.req
        return progress.points >= (r.points ?? 0)
            && progress.orders >= (r.orders ?? 0)
            && progress.pets >= (r.pets ?? 0)
            && progress.feeds >= (r.feeds ?? 0)
            && progress.interacts >= (r.interacts ?? 0)
    }

    public static func claimableSteps(
        in state: DiaryGameState,
        now: Int64,
        calendar: Calendar = .current,
        override: FestivalID? = nil
    ) -> [Int] {
        guard let fp = progress(in: state, now: now, calendar: calendar, override: override) else {
            return []
        }
        return fp.festival.def.stations
            .filter { !fp.progress.claimed.contains($0.step) && stationReady(fp.progress, station: $0) }
            .map(\.step)
    }

    public static func claimStation(
        _ state: inout DiaryGameState,
        now: Int64,
        step: Int,
        calendar: Calendar = .current,
        balance: DiaryBalance = .default,
        override: FestivalID? = nil
    ) -> ClaimFestivalResult {
        guard let fp = progress(in: state, now: now, calendar: calendar, override: override),
              var saved = state.festival else {
            return .failed(.inactive)
        }
        let def = fp.festival.def
        guard let station = def.stations.first(where: { $0.step == step }) else {
            return .failed(.unknownStep)
        }
        if saved.claimed.contains(step) {
            return .failed(.claimed)
        }
        if !stationReady(saved, station: station) {
            return .failed(.notReady)
        }
        saved.claimed.append(step)
        state.festival = saved
        let granted = station.rewards.map { grant(&state, festival: def.id, reward: $0, now: now, balance: balance) }
        let completedAll = def.stations.allSatisfy { saved.claimed.contains($0.step) }
        return .claimed(
            festival: def.id,
            step: step,
            station: station,
            rewards: granted,
            completedAll: completedAll
        )
    }

    private static func grant(
        _ state: inout DiaryGameState,
        festival: FestivalID,
        reward: FestivalReward,
        now: Int64,
        balance: DiaryBalance
    ) -> GrantedFestivalReward {
        switch reward {
        case .furniture(let id):
            if state.home.furnitureOwned.contains(id) {
                let coins = balance.festival.ownedFurnitureCoins
                state.coins += coins
                return GrantedFestivalReward(reward: reward, coins: coins, isNew: false)
            }
            state.home.furnitureOwned.append(id)
            if let def = DiaryCatalog.furnitureDef(id),
               DiaryProgression.roomUnlocked(state, room: def.room, balance: balance),
               !DiaryLayout.defaultSpotTaken(in: state, id: id) {
                DiaryLayout.placeNewFurniture(&state, id: id)
            }
            return GrantedFestivalReward(reward: reward, coins: nil, isNew: true)

        case .treasure(let id):
            let existing = state.home.treasures[id]
            let prev = existing.map { max(1, $0.count) } ?? 0
            let next = prev < Int.max ? prev + 1 : Int.max
            state.home.treasures[id] = TreasureRecord(
                count: next,
                firstAt: existing?.firstAt ?? now,
                lastAt: now
            )
            return GrantedFestivalReward(reward: reward, coins: nil, isNew: existing == nil)

        case .photo(let id):
            let isNew = !state.diary.photos.contains(id)
            state.addPhoto(id, now: now)
            return GrantedFestivalReward(reward: reward, coins: nil, isNew: isNew)

        case .card:
            let isNew = !state.festivalCards.contains(festival)
            if isNew {
                state.festivalCards.append(festival)
            }
            return GrantedFestivalReward(reward: reward, coins: nil, isNew: isNew)
        }
    }

    public static func offlineNoteIDs(in state: DiaryGameState, for def: FestivalDef) -> [String] {
        def.offlineNotes
            .filter { note in note.furniture == nil || DiaryLayout.placement(of: note.furniture!, in: state) != nil }
            .map(\.id)
    }

    // MARK: - Daily Festival Neighbor Order

    public static func isFestivalOrderID(_ id: String) -> Bool {
        guard id.hasPrefix("x"), id.count == 9,
              let dayKey = Int(id.dropFirst()) else {
            return false
        }
        return DayClock.isValidDayKey(dayKey)
    }

    public static func festivalOrder(
        for state: DiaryGameState,
        def: FestivalDef,
        dayKey: Int,
        balance: DiaryBalance = .default
    ) -> CustomerOrder {
        let cfg = balance.festival
        var rng = SeededRNG(seed: dayKey &* 31 &+ 17)
        let unlocked = Set(DiaryProgression.unlockedCustomers(state, balance: balance))
        let pool = def.dailyOrderCustomers.filter { unlocked.contains($0) }
        let lines = pool.isEmpty ? def.dailyOrderCustomers : pool
        let customer = lines[dayKey % lines.count]
        let chains = MergeChain.allCases.filter { DiaryProgression.chainUnlocked(state, chain: $0, balance: balance) }
        let count = rng.nextInt(in: cfg.orderMinItems...cfg.orderMaxItems)
        var items: [MergeItem] = []
        for _ in 0..<count {
            let chain = rng.pick(from: chains) ?? .cloth
            let level = rng.nextInt(in: cfg.orderMinLevel...cfg.orderMaxLevel)
            items.append(MergeItem(chain: chain, level: level))
        }
        items.sort()
        return CustomerOrder(
            id: "x\(dayKey)",
            customer: customer,
            items: items,
            wage: DiaryOrders.wage(for: items, balance: balance)
        )
    }

    public static func deliverFestivalOrder(
        _ state: inout DiaryGameState,
        expectedID: String? = nil,
        fallbackOrder: CustomerOrder? = nil,
        preferredCells: [Int] = [],
        balance: DiaryBalance = .default
    ) -> DeliverFestivalOrderResult {
        let order: CustomerOrder
        if let expectedID {
            if let active = state.festival?.order, active.id == expectedID {
                order = active
            } else if let fallback = fallbackOrder, fallback.id == expectedID {
                order = fallback
            } else {
                return .notFound
            }
        } else if let active = state.festival?.order ?? fallbackOrder {
            order = active
        } else {
            return .notFound
        }
        guard isFestivalOrderID(order.id), let orderDay = Int(order.id.dropFirst()) else {
            return .notFound
        }
        if let done = state.festival?.orderDoneDay, done >= orderDay {
            return .notFound
        }
        guard DiaryOrders.canDeliver(state, order: order) else { return .missingItems }

        var remainingPreferred = preferredCells
        for item in order.items {
            DiaryBoard.takeFromBoard(&state, item: item, preferredCells: &remainingPreferred)
        }
        state.coins += order.wage
        state.orders.completedTotal += 1
        let gift = DiaryOrders.advanceCustomer(&state, customer: order.customer, balance: balance)
        let story = DiaryStories.claimStory(&state, customer: order.customer, balance: balance)
        if state.target?.orderID == order.id { state.target = nil }
        if var fest = state.festival {
            if fest.order?.id == order.id {
                fest.order = nil
            }
            fest.orderDoneDay = max(fest.orderDoneDay ?? 0, orderDay)
            state.festival = fest
        }
        return .delivered(order: order, wage: order.wage, gift: gift, story: story)
    }
}
