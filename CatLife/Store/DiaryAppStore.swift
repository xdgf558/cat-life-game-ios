import Foundation
import Observation
import CatGameCore

enum AppScreen: Equatable {
    case home
    case workshop
}

enum CatHomePose: String, Equatable {
    case idle
    case happy
    case hungry
    case sleep
    case pet
    case play
    case eat
    case eat1 = "eat_1"
    case eat2 = "eat_2"
    /// Toy play frames (all face right like `play`): hunting crouch, raised-paw swat, and the two
    /// stretch-and-scratch strokes on a floor scratcher.
    case playCrouch = "play_crouch"
    case playSwat = "play_swat"
    case scratch1 = "scratch_1"
    case scratch2 = "scratch_2"

    func assetName(stage: CatGrowthStage = .kitten, cat: CatID = .primary) -> String {
        if cat == .xueqiu {
            return "cat_xueqiu_\(rawValue)"
        }
        switch stage {
        case .kitten: return "cat_\(rawValue)"
        case .junior: return "cat_junior_\(rawValue)"
        case .adult: return "cat_adult_\(rawValue)"
        }
    }

    static func walkAssetName(frame: Int, stage: CatGrowthStage = .kitten, cat: CatID = .primary) -> String {
        let clamped = ((frame - 1) % 4 + 4) % 4 + 1
        if cat == .xueqiu {
            return "cat_xueqiu_walk_\(clamped)"
        }
        switch stage {
        case .kitten: return "cat_walk_\(clamped)"
        case .junior: return "cat_junior_walk_\(clamped)"
        case .adult: return "cat_adult_walk_\(clamped)"
        }
    }
}

enum CatInteractionKind: Equatable, Sendable {
    case eat
    case play
}

enum CatPlayStyle: String, Equatable, Sendable {
    case ball
    case teaser
    case cuddle
    case scratch
    case garden

    static func of(_ item: MergeItem) -> CatPlayStyle {
        switch (item.chain, item.level) {
        case (.cloth, 4): return .teaser
        case (.cloth, 5): return .cuddle
        case (.wood, 4), (.wood, 5): return .scratch
        case (.garden, 3), (.garden, 4), (.garden, 5): return .garden
        default: return .ball
        }
    }
}

struct CatInteractionAnim: Equatable, Sendable {
    static let eatDuration: TimeInterval = 1.6
    /// Long enough for a readable crouch -> pounce -> paw-swat rhythm instead of a single 1.5 s hop.
    static let playDuration: TimeInterval = 2.2

    let id: UUID
    let kind: CatInteractionKind
    let item: MergeItem
    let startedAt: Date
    let duration: TimeInterval
    /// Locked at animation start so a mid-animation level-up never jumps sprite scale or bowl position.
    let lockedStage: CatGrowthStage

    init(
        id: UUID = UUID(),
        kind: CatInteractionKind,
        item: MergeItem,
        startedAt: Date,
        duration: TimeInterval? = nil,
        lockedStage: CatGrowthStage
    ) {
        self.id = id
        self.kind = kind
        self.item = item
        self.startedAt = startedAt
        self.duration = duration ?? (kind == .eat ? Self.eatDuration : Self.playDuration)
        self.lockedStage = lockedStage
    }

    func progress(at date: Date) -> Double {
        guard duration > 0 else { return 1 }
        return min(1, max(0, date.timeIntervalSince(startedAt) / duration))
    }

    func isFinished(at date: Date) -> Bool {
        date.timeIntervalSince(startedAt) >= duration
    }
}

struct CatSpot: Equatable, Sendable {
    var x: Double
    var y: Double

    func distance(to other: CatSpot) -> Double {
        hypot(other.x - x, other.y - y)
    }
}

struct CatWalkMotion: Equatable, Sendable {
    static let speed: Double = 0.42
    static let minDuration: TimeInterval = 0.85
    static let maxDuration: TimeInterval = 1.65
    static let frameDuration: TimeInterval = 0.13
    static let roomEntryLeftX: Double = -0.10
    static let roomEntryRightX: Double = 1.10

    let id: UUID
    let room: RoomID
    let from: CatSpot
    let to: CatSpot
    let startedAt: Date
    let duration: TimeInterval

    init(id: UUID = UUID(), room: RoomID, from: CatSpot, to: CatSpot, startedAt: Date) {
        self.id = id
        self.room = room
        self.from = from
        self.to = to
        self.startedAt = startedAt
        let dist = from.distance(to: to)
        self.duration = min(Self.maxDuration, max(Self.minDuration, dist / Self.speed))
    }

    var facingLeft: Bool { to.x < from.x - 0.005 }

    func progress(at date: Date) -> Double {
        guard duration > 0 else { return 1 }
        let elapsed = max(0, date.timeIntervalSince(startedAt))
        return min(1, elapsed / duration)
    }

    func isFinished(at date: Date) -> Bool {
        date.timeIntervalSince(startedAt) >= duration
    }

    func spot(at date: Date) -> CatSpot {
        let t = progress(at: date)
        return CatSpot(
            x: from.x + (to.x - from.x) * t,
            y: from.y + (to.y - from.y) * t
        )
    }

    /// 1-based frame index (`1...4`), cycling every 130 ms to match the 4-frame walk sprites.
    func frameIndex(at date: Date) -> Int {
        let elapsed = max(0, date.timeIntervalSince(startedAt))
        return (Int(elapsed / Self.frameDuration) % 4) + 1
    }
}

struct CatRenderSnapshot: Equatable, Sendable {
    let spot: CatSpot
    let isWalking: Bool
    let walkFrame: Int
    let facingLeft: Bool
}

extension RoomID {
    /// Default normalized floor center for Xiaoju inside `SceneCanvasLayout.sceneFrame`.
    var defaultXiaojuSpot: CatSpot {
        switch self {
        case .livingroom: CatSpot(x: 0.48, y: 0.69)
        case .bedroom: CatSpot(x: 0.46, y: 0.69)
        case .entrance: CatSpot(x: 0.48, y: 0.69)
        case .balcony: CatSpot(x: 0.48, y: 0.69)
        case .loft: CatSpot(x: 0.48, y: 0.69)
        }
    }

    /// Floor spots Xiaoju can walk to without clipping the room pill, entrance basket (`x=0.22`), or stray (`x=0.74`).
    var xiaojuSpots: [CatSpot] {
        switch self {
        case .livingroom:
            [CatSpot(x: 0.48, y: 0.69), CatSpot(x: 0.34, y: 0.66), CatSpot(x: 0.60, y: 0.68), CatSpot(x: 0.38, y: 0.71), CatSpot(x: 0.55, y: 0.65)]
        case .bedroom:
            [CatSpot(x: 0.46, y: 0.69), CatSpot(x: 0.34, y: 0.66), CatSpot(x: 0.58, y: 0.68), CatSpot(x: 0.38, y: 0.71), CatSpot(x: 0.52, y: 0.65)]
        case .entrance:
            [CatSpot(x: 0.48, y: 0.69), CatSpot(x: 0.42, y: 0.66), CatSpot(x: 0.54, y: 0.68), CatSpot(x: 0.45, y: 0.71), CatSpot(x: 0.52, y: 0.65)]
        case .balcony:
            [CatSpot(x: 0.48, y: 0.69), CatSpot(x: 0.35, y: 0.66), CatSpot(x: 0.59, y: 0.68), CatSpot(x: 0.40, y: 0.71), CatSpot(x: 0.54, y: 0.65)]
        case .loft:
            [CatSpot(x: 0.48, y: 0.69), CatSpot(x: 0.35, y: 0.66), CatSpot(x: 0.60, y: 0.68), CatSpot(x: 0.39, y: 0.71), CatSpot(x: 0.55, y: 0.65)]
        }
    }

    static let defaultXueqiuSpot = CatSpot(x: 0.74, y: 0.70)
    static let xueqiuSpots: [CatSpot] = [
        CatSpot(x: 0.74, y: 0.70),
        CatSpot(x: 0.78, y: 0.67),
        CatSpot(x: 0.71, y: 0.72),
    ]
    static let maxXiaojuXWithXueqiu: Double = 0.42
}

struct LevelUpModalItem: Identifiable, Equatable {
    let id = UUID()
    let level: Int
    let unlocks: [UnlockRule]
}

enum ActiveSheet: Identifiable, Equatable {
    case shop
    case diary
    case settings
    case orderDetail(CustomerOrder)
    case basket
    case festival
    case renameCat(CatID)
    case roomCard
    case renovation
    case loftComfort
    case loftBeforeAfter

    var id: String {
        switch self {
        case .shop: "shop"
        case .diary: "diary"
        case .settings: "settings"
        case .orderDetail(let order): "order-\(order.id)"
        case .basket: "basket"
        case .festival: "festival"
        case .renameCat(let catID): "rename-\(catID.rawValue)"
        case .roomCard: "roomCard"
        case .renovation: "renovation"
        case .loftComfort: "loftComfort"
        case .loftBeforeAfter: "loftBeforeAfter"
        }
    }
}

enum OrderCardStatus: Equatable {
    case saving
    case retrySave
    case deliverable
    case incomplete
}

enum PendingOrderKind: Equatable {
    case standard
    case weekend(CustomerOrder)
    case festival(CustomerOrder)
}

struct PendingOrderDelivery: Equatable {
    let orderID: String
    var reservedCells: [Int]
    let kind: PendingOrderKind

    var isWeekend: Bool {
        if case .weekend = kind { return true }
        return false
    }

    var isFestival: Bool {
        if case .festival = kind { return true }
        return false
    }

    var weekendOrder: CustomerOrder? {
        if case .weekend(let order) = kind { return order }
        return nil
    }

    var festivalOrder: CustomerOrder? {
        if case .festival(let order) = kind { return order }
        return nil
    }

    init(orderID: String, reservedCells: [Int], kind: PendingOrderKind = .standard) {
        self.orderID = orderID
        self.reservedCells = reservedCells
        self.kind = kind
    }

    init(orderID: String, reservedCells: [Int], weekendOrder: CustomerOrder?) {
        self.orderID = orderID
        self.reservedCells = reservedCells
        self.kind = weekendOrder.map { .weekend($0) } ?? .standard
    }
}

struct PendingSkinPurchase: Equatable {
    let skinID: RoomSkinID
    let quotedPrice: Int
    let selectionRevision: Int
}

struct PendingFurniturePurchase: Equatable {
    let furnitureID: FurnitureID
    let quotedPrice: Int
}

struct PendingRenovationPurchase: Equatable {
    let styleID: RenoStyleID
    let quotedPrice: Int
    let slotSelectionRevision: Int
    let roomNavigationRevision: Int
}

enum PurchaseButtonStatus: Equatable {
    case saving
    case retrySave
    case available
}

enum SaveHealth: Equatable {
    case saved
    case saving
    case failed(String)
}

private struct PendingAdStart: Equatable {
    let offer: AdOffer
    let generation: Int
}

private struct PendingAdCompletion: Equatable {
    let claimID: String
    let offer: AdOffer
    let result: AdPlayResult
}

@MainActor
@Observable
final class DiaryAppStore {
    private(set) var state: DiaryGameState
    private(set) var isLoaded = false
    private(set) var hasEntered = false
    private(set) var overlaysReady = false
    private(set) var isSaving = false
    private(set) var lastPersistedAt: Date?
    private(set) var loadError: String?
    private(set) var saveError: String?

    var activeScreen: AppScreen = .home
    var activeRoom: RoomID = .livingroom
    var activeSheet: ActiveSheet? {
        didSet {
            if activeSheet != nil, let pending = pendingSeenDayMilestones, milestoneModal == pending.milestone {
                milestoneModal = nil
                pendingSeenDayMilestones = nil
            } else if activeSheet == nil {
                presentNextQueuedMilestoneIfPossible()
                checkDayMilestoneIfNeeded()
            }
        }
    }
    var selectedCatID: CatID = .primary
    var isDecorating = false

    // Modals & transient UI feedback
    private(set) var photoQueue: [String] = []
    private(set) var levelUpQueue: [LevelUpModalItem] = []
    private(set) var storyQueue: [StoryUnlock] = []
    struct VisitSession: Equatable {
        let card: VisitCard
        var selectedRoom: RoomID
        var petCount: Int = 0
        var isShowingHappyPose: Bool = false
        var showsPurrBubble: Bool = false
    }

    private(set) var activeVisitSession: VisitSession?
    private(set) var pendingReplyNote: VisitCard?
    var isVisitingFriend: Bool { activeVisitSession != nil || pendingReplyNote != nil }

    @ObservationIgnored private var cachedSelfVisitID: String?
    @ObservationIgnored private var activeVisitQuery: String?
    @ObservationIgnored private var pendingIncomingURL: URL?
    @ObservationIgnored private var visitPoseTask: Task<Void, Never>?
    @ObservationIgnored private var hasPersistedOwnSave = false
    @ObservationIgnored private var needsDeferredBackupRepair = false

    private var pendingMilestoneQueue: [MilestoneID] = []
    private(set) var arrivalModal: OutingArrival?
    private(set) var showingAdoptionModal = false
    private(set) var milestoneModal: MilestoneID?
    private(set) var festivalCardModal: FestivalID?
    private(set) var activeAdOffer: AdOffer?
    #if DEBUG
    private(set) var playingMockAdSlot: AdSlot?
    #endif
    private struct StoredOfflineNote: Equatable {
        let token: Int
        let id: String
        let dayKey: Int
        let receivedAtMs: Int64
    }
    private var storedOfflineNote: StoredOfflineNote?
    private var isOfflineNoteExpanded = false
    @ObservationIgnored private var nextOfflineNoteToken: Int = 1
    @ObservationIgnored private var invalidatedOfflineNoteToken: Int?
    @ObservationIgnored private var maxSeenDayKeyForOfflineNote: Int = .min
    private(set) var catBubbleKey: String?
    private(set) var xueqiuBubbleKey: String?
    private(set) var strayBubbleKey: String?
    private(set) var transientCatPose: CatHomePose?
    private(set) var xueqiuTransientPose: CatHomePose?
    private(set) var xiaojuInteraction: CatInteractionAnim?
    private(set) var xueqiuInteraction: CatInteractionAnim?
    private(set) var xueqiuHangout: XueqiuHangout = .follow
    private(set) var xiaojuRoom: RoomID?
    private(set) var xiaojuSpots: [RoomID: CatSpot] = Dictionary(uniqueKeysWithValues: RoomID.allCases.map { ($0, $0.defaultXiaojuSpot) })
    private(set) var xiaojuWalk: CatWalkMotion?
    private(set) var xueqiuCurrentRoom: RoomID?
    private(set) var xueqiuLastRoom: RoomID = .livingroom
    private(set) var xueqiuSpot: CatSpot = RoomID.defaultXueqiuSpot
    private(set) var xueqiuWalk: CatWalkMotion?
    private(set) var isReduceMotionEnabled = false
    private(set) var luckyCells: Set<Int> = []
    private(set) var recentMergedCell: Int?
    private(set) var pendingOrderDeliveries: [PendingOrderDelivery] = []
    private(set) var pendingSkinPurchases: [PendingSkinPurchase] = []
    private(set) var pendingFurniturePurchases: [PendingFurniturePurchase] = []
    private(set) var pendingRenovationPurchases: [PendingRenovationPurchase] = []
    private(set) var activeRenovationFlashSlot: RenoSlot? = nil
    private var loftInviteDismissedThisSession = false
    private(set) var showingLoftHousewarming = false
    private var pendingLoftHousewarming = false

    #if DEBUG
    static let isDebugBuild = true
    #else
    static let isDebugBuild = false
    #endif

    static func defaultAdsEnabled(
        isDebugBuild: Bool,
        adConfiguration: AdMobConfiguration = .current
    ) -> Bool {
        if isDebugBuild { return true }
        return adConfiguration.isConfigured
    }

    static var defaultAdsEnabled: Bool {
        defaultAdsEnabled(isDebugBuild: isDebugBuild, adConfiguration: .current)
    }

    static func makeDefaultAdService(
        isDebugBuild: Bool,
        isUnitTestHost: Bool = ProcessInfo.processInfo.environment["XCTestConfigurationFilePath"] != nil,
        launchArguments: [String] = ProcessInfo.processInfo.arguments,
        adConfiguration: AdMobConfiguration = .current
    ) -> any RewardedAdService {
        #if DEBUG
        if isDebugBuild && (
            isUnitTestHost
            || launchArguments.contains("-useMockAds")
            || launchArguments.contains("-uiTestMultiRoom")
            || launchArguments.contains("-uiTestLoft")
            || launchArguments.contains("-uiTestFreshTutorial")
            || launchArguments.contains("-uiTestSmallScreenStress")
        ) {
            return MockRewardedAdService()
        }
        #endif
        if adConfiguration.isConfigured {
            return AdMobRewardedAdService(configuration: adConfiguration)
        }
        return DisabledRewardedAdService()
    }

    // Enabled automatically in Release when AdMob is configured; toggleable in DEBUG Settings.
    var adsEnabled: Bool = DiaryAppStore.defaultAdsEnabled {
        didSet {
            engine.adConfig.adEnabled = adsEnabled
            if adsEnabled {
                if isLoaded && hasEntered {
                    adService.startIfNeeded()
                }
            } else {
                activeAdOffer = nil
            }
        }
    }

    private(set) var isAdPrivacyOptionsRequired: Bool = false
    private(set) var isPlayingAd: Bool = false
    private var isPreparingAdStart: Bool = false

    #if DEBUG
    var debugFestivalPreview: Bool = false {
        didSet {
            engine.festivalOverride = debugFestivalPreview ? .christmas : nil
            if isLoaded && hasEntered {
                let out = engine.stayHome(now: nowMs)
                syncStateAndApply(events: out.events, save: false)
            }
        }
    }
    #endif

    let audio = GameAudioController()
    let notices = GameNoticeCenter()
    #if DEBUG
    let mockAdService: MockRewardedAdService?
    #endif

    @ObservationIgnored private let adService: any RewardedAdService
    @ObservationIgnored private let repository: any GameSaveRepository
    @ObservationIgnored private let clock: @Sendable () -> Date
    @ObservationIgnored let calendar: Calendar
    @ObservationIgnored private let userDefaults: UserDefaults
    @ObservationIgnored private let saveRetryDelays: [Duration]
    @ObservationIgnored private var engine: DiaryGameEngine
    @ObservationIgnored private var saveRetry = SaveRetryState()
    private var saveNeedsWrite = false
    private var pendingAdStart: PendingAdStart?
    @ObservationIgnored private var pendingAdCompletions: [PendingAdCompletion] = []
    @ObservationIgnored private var deferredAdRewardOffer: AdOffer?
    @ObservationIgnored private var retryableFailedAdOffer: AdOffer?
    @ObservationIgnored private var pendingSeenDayMilestones: (createdAt: Int64, milestone: MilestoneID, seen: [MilestoneID])?
    private struct PendingCatRename {
        let id: UUID
        let catID: CatID
        let targetName: String?
        let generation: Int
        var continuations: [CheckedContinuation<Bool, Never>] = []
    }

    @ObservationIgnored private var pendingFestivalCard: FestivalID?
    @ObservationIgnored private var pendingCatRenames: [PendingCatRename] = []
    private var lastPersistedCatIDs: Set<CatID> = [.xiaoju]
    private var lastPersistedCatNames: [CatID: String] = [:]
    private var lastPersistedGeneration = 0
    @ObservationIgnored private var expiredWishGuardGoal: WishGoal?
    @ObservationIgnored private var stateGeneration = 0
    @ObservationIgnored private var skinSelectionRevision = 0
    @ObservationIgnored private var renovationSlotSelectionRevision: [RenoSlot: Int] = [:]
    @ObservationIgnored private var roomNavigationRevision = 0
    @ObservationIgnored private var saveTask: Task<Void, Never>?
    @ObservationIgnored private var retryTask: Task<Void, Never>?
    @ObservationIgnored private var poseTask: Task<Void, Never>?
    @ObservationIgnored private var xueqiuPoseTask: Task<Void, Never>?
    @ObservationIgnored private var xiaojuInteractionTask: Task<Void, Never>?
    @ObservationIgnored private var xueqiuInteractionTask: Task<Void, Never>?
    @ObservationIgnored private var xiaojuWalkTask: Task<Void, Never>?
    @ObservationIgnored private var xueqiuWalkTask: Task<Void, Never>?
    @ObservationIgnored private var bubbleTask: Task<Void, Never>?
    @ObservationIgnored private var xueqiuBubbleTask: Task<Void, Never>?
    @ObservationIgnored private var strayBubbleTask: Task<Void, Never>?
    @ObservationIgnored private var lastPresencePingMs: Int64 = 0
    @ObservationIgnored private var comboCount = 0
    @ObservationIgnored private var lastMergeAt: TimeInterval = -100
    @ObservationIgnored private var lastBubbleKey: String?
    @ObservationIgnored private var lastXueqiuBubbleKey: String?
    @ObservationIgnored private var isForeground = true
    @ObservationIgnored private var homeTrack: GameMusicTrack
    @ObservationIgnored private var workshopTrack: GameMusicTrack
    #if DEBUG
    @ObservationIgnored var forcedXueqiuHangout: XueqiuHangout?
    #endif

    var currentPhotoModalID: String? { photoQueue.first }
    var currentLevelUpModal: LevelUpModalItem? { photoQueue.isEmpty ? levelUpQueue.first : nil }
    var currentStoryModal: StoryUnlock? { storyQueue.first }

    var saveHealth: SaveHealth {
        if isSaving {
            return .saving
        }
        if let saveError {
            return .failed(saveError)
        }
        if saveNeedsWrite
            || pendingAdStart != nil
            || !pendingAdCompletions.isEmpty
            || !pendingOrderDeliveries.isEmpty
            || !pendingSkinPurchases.isEmpty
            || !pendingFurniturePurchases.isEmpty
            || !pendingRenovationPurchases.isEmpty {
            return .saving
        }
        return .saved
    }

    private var isAdPlaybackActive: Bool {
        if isPlayingAd || isPreparingAdStart || pendingAdStart != nil { return true }
        #if DEBUG
        return playingMockAdSlot != nil
        #else
        return false
        #endif
    }

    var canPresentDayMilestone: Bool {
        isLoaded
            && hasEntered
            && overlaysReady
            && isForeground
            && !isVisitingFriend
            && activeScreen == .home
            && !isDecorating
            && activeSheet == nil
            && !showingAdoptionModal
            && arrivalModal == nil
            && currentStoryModal == nil
            && festivalCardModal == nil
            && !isAdPlaybackActive
    }

    // AdOfferOverlayView is hidden behind cover, overlay reveal delay, sheets, decorate mode, friend visits, or higher-priority modals in DiaryRootView.
    var canPresentAdOfferOverlay: Bool {
        isLoaded
            && hasEntered
            && overlaysReady
            && isForeground
            && !isVisitingFriend
            && saveError == nil
            && !isDecorating
            && activeSheet == nil
            && currentPhotoModalID == nil
            && currentLevelUpModal == nil
            && currentStoryModal == nil
            && arrivalModal == nil
            && !showingAdoptionModal
            && milestoneModal == nil
            && festivalCardModal == nil
            && !isAdPlaybackActive
    }

    var reservedBoardCells: Set<Int> { Set(pendingOrderDeliveries.flatMap(\.reservedCells)) }

    var isXiaojuOut: Bool { DiaryOuting.isCatOut(state, now: nowMs) }
    var hasXueqiu: Bool { state.cats[.xueqiu] != nil }
    var isStrayPresentAtEntrance: Bool { state.home.stray?.present == true && !hasXueqiu }
    var hasActiveWalk: Bool { xiaojuWalk != nil || xueqiuWalk != nil }
    var hasActiveCatAnimation: Bool { hasActiveWalk || xiaojuInteraction != nil || xueqiuInteraction != nil }

    var activeFestivalOverride: FestivalID? {
        #if DEBUG
        debugFestivalPreview ? .christmas : nil
        #else
        nil
        #endif
    }

    var festivalProgress: (festival: ActiveFestival, progress: FestivalProgress, dayKey: Int)? {
        DiaryFestival.progress(in: state, now: nowMs, calendar: calendar, override: activeFestivalOverride)
    }

    var isFestivalActive: Bool { festivalProgress != nil }

    var festivalClaimableSteps: [Int] {
        DiaryFestival.claimableSteps(in: state, now: nowMs, calendar: calendar, override: activeFestivalOverride)
    }

    var shouldShowFestivalIntro: Bool {
        guard !state.tutorialActive, let fp = festivalProgress else { return false }
        return !fp.progress.introShown
    }

    var xiaojuRestingRoom: RoomID? {
        guard !state.tutorialActive, sceneLight == .night else { return nil }
        if let current = xiaojuRoom { return current }
        return DiaryProgression.roomUnlocked(state, room: .bedroom, balance: engine.balance) ? .bedroom : .livingroom
    }

    var xiaojuHungryRoom: RoomID? {
        guard !state.tutorialActive, DiaryHome.isHungry(state.primaryCat) else { return nil }
        return xiaojuRoom ?? activeRoom
    }

    var xiaojuStayRoom: RoomID? {
        xiaojuRestingRoom ?? xiaojuHungryRoom
    }

    var canXiaojuWander: Bool {
        !state.tutorialActive && !isXiaojuOut && xiaojuStayRoom == nil
    }

    var isXiaojuInActiveRoom: Bool {
        isXiaojuInRoom(activeRoom)
    }

    func isXiaojuInRoom(_ room: RoomID) -> Bool {
        guard !isXiaojuOut else { return false }
        if state.tutorialActive { return true }
        return (xiaojuStayRoom ?? room) == room
    }

    var xiaojuAwayNotice: String? {
        if isXiaojuOut {
            return GameStrings.text("home.catOutNotice")
        }
        guard !state.tutorialActive, let room = xiaojuStayRoom, room != activeRoom else {
            return nil
        }
        if xiaojuRestingRoom != nil {
            return GameStrings.format("home.xiaojuSleepingInRoom", GameStrings.roomName(room))
        }
        return GameStrings.format("home.xiaojuHungryInRoom", GameStrings.roomName(room))
    }

    var xueqiuRestingRoom: RoomID? {
        guard hasXueqiu, !state.tutorialActive, sceneLight == .night else { return nil }
        if let current = xueqiuCurrentRoom { return current }
        if case .room(let room) = xueqiuHangout { return room }
        if !isXiaojuOut, let bed = xiaojuRestingRoom, bed != .entrance { return bed }
        return xueqiuLastRoom
    }

    var xueqiuHungryRoom: RoomID? {
        guard let xq = state.cats[.xueqiu], !state.tutorialActive, DiaryHome.isHungry(xq) else { return nil }
        if let current = xueqiuCurrentRoom { return current }
        if case .room(let room) = xueqiuHangout { return room }
        return xueqiuLastRoom
    }

    var xueqiuStayRoom: RoomID? {
        xueqiuRestingRoom ?? xueqiuHungryRoom
    }

    var xueqiuRoom: RoomID? {
        guard hasXueqiu else { return nil }
        if let stay = xueqiuStayRoom { return stay }
        switch xueqiuHangout {
        case .room(let room):
            return room
        case .follow:
            let lead = (!isXiaojuOut ? xiaojuHungryRoom : nil) ?? activeRoom
            return lead == .entrance ? xueqiuLastRoom : lead
        }
    }

    var canXueqiuWander: Bool {
        hasXueqiu && !state.tutorialActive && xueqiuStayRoom == nil
    }

    var isXueqiuInActiveRoom: Bool {
        xueqiuRoom == activeRoom
    }

    func isXueqiuInRoom(_ room: RoomID) -> Bool {
        xueqiuRoom == room
    }

    func roomStageSnapshot(
        for room: RoomID,
        featuredFurniture: FurnitureID? = nil,
        forceShowPrimaryCat: Bool = false
    ) -> RoomStageSnapshotData {
        let light = sceneLight
        let xjStage: CatGrowthStage? = (forceShowPrimaryCat || isXiaojuInRoom(room))
            ? CatGrowthStage.stage(forLevel: state.primaryCat.level)
            : nil
        let xjPose: CatHomePose = DiaryHome.isHungry(state.primaryCat, balance: engine.balance)
            ? .hungry
            : (light == .night ? .sleep : .idle)
        let xqHere = isXueqiuInRoom(room)
        let xqPose: CatHomePose = (state.cats[.xueqiu].map { DiaryHome.isHungry($0, balance: engine.balance) } == true)
            ? .hungry
            : (light == .night ? .sleep : .idle)
        return RoomStageSnapshotData(
            room: room,
            light: light,
            activeSkin: state.home.activeSkin,
            placedFurniture: RoomStageSkinMath.sortedRoomFurniture(state.home.layout, in: room),
            xiaojuStage: xjStage,
            xiaojuPose: xjPose,
            showsXueqiu: xqHere,
            xueqiuPose: xqPose,
            featuredFurniture: featuredFurniture,
            renovation: room == .loft ? state.home.renovation : nil
        )
    }

    // MARK: - M4 Serverless Friend Visit & Preset Reply Helpers

    var selfVisitID: String {
        VisitIdentityStore.loadOrCreate(userDefaults: userDefaults, FallbackCache: &cachedSelfVisitID)
    }

    func homeVisitCard(for room: RoomID) -> VisitCard {
        .home(
            from: selfVisitID,
            home: DiaryVisit.snapshot(of: state, initialRoom: room, balance: engine.balance)
        )
    }

    func homeVisitURL(for room: RoomID) -> URL? {
        DiaryVisit.universalLinkURL(for: homeVisitCard(for: room), balance: engine.balance)
    }

    func replyVisitCard(to friendID: String, messageIndex: Int, room: RoomID) -> VisitCard {
        .reply(
            from: selfVisitID,
            to: friendID,
            messageIndex: messageIndex,
            home: DiaryVisit.snapshot(of: state, initialRoom: room, balance: engine.balance)
        )
    }

    func replyVisitURL(to friendID: String, messageIndex: Int, room: RoomID) -> URL? {
        DiaryVisit.universalLinkURL(
            for: replyVisitCard(to: friendID, messageIndex: messageIndex, room: room),
            balance: engine.balance
        )
    }

    func handleIncomingURL(_ url: URL) {
        if !isLoaded {
            pendingIncomingURL = url
            return
        }
        processDecodedVisitURL(url)
    }

    private func processDecodedVisitURL(_ url: URL) {
        guard loadError == nil, saveError == nil else { return }
        guard let card = DiaryVisit.decode(url: url, balance: engine.balance) else { return }
        let dedupKey = DiaryVisit.encodeQuery(card, balance: engine.balance)

        if card.senderID == selfVisitID {
            // Never create or touch the player's own save from their own card: if they are still visiting a
            // friend (or have no diary yet) just show the hint and wait for "我也想养一只" / the cover button.
            if !hasEntered, !isVisitingFriend, hasPersistedOwnSave {
                enterDiary(revealOverlaysImmediately: true)
            }
            notices.show(GameStrings.text("visitHost.selfCardToast"))
            return
        }

        guard activeVisitQuery != dedupKey else { return }
        activeVisitQuery = dedupKey
        activeSheet = nil
        isDecorating = false

        if case .reply(_, let recipientID, _, _) = card, recipientID == selfVisitID {
            visitPoseTask?.cancel()
            activeVisitSession = nil
            pendingReplyNote = card
        } else {
            visitPoseTask?.cancel()
            pendingReplyNote = nil
            activeVisitSession = VisitSession(card: card, selectedRoom: card.homeSnapshot.initialRoom)
        }
        reconcileAudio()
    }

    func openReplyNoteVisitBack() {
        guard let card = pendingReplyNote else { return }
        pendingReplyNote = nil
        visitPoseTask?.cancel()
        activeVisitSession = VisitSession(card: card, selectedRoom: card.homeSnapshot.initialRoom)
        reconcileAudio()
    }

    func dismissReplyNote() {
        guard pendingReplyNote != nil else { return }
        pendingReplyNote = nil
        activeVisitQuery = nil
        // "收好" only closes the note: a player without their own diary yet goes back to the cover
        // instead of having a save created (adoption happens only via "我也想养一只" / the cover button).
        guard hasPersistedOwnSave || hasEntered else {
            reconcileAudio()
            return
        }
        finishReturningFromVisit()
    }

    func selectVisitRoom(_ room: RoomID) {
        guard var session = activeVisitSession,
              session.card.homeSnapshot.availableRooms(balance: engine.balance).contains(room) else { return }
        session.selectedRoom = room
        session.isShowingHappyPose = false
        activeVisitSession = session
    }

    func petVisitedCat() {
        guard var session = activeVisitSession else { return }
        session.petCount += 1
        session.isShowingHappyPose = true
        if session.petCount >= 5 {
            session.showsPurrBubble = true
        }
        activeVisitSession = session
        audio.play(.catHappy, userInitiated: true)

        visitPoseTask?.cancel()
        visitPoseTask = Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(900))
            guard !Task.isCancelled, let self, var current = self.activeVisitSession else { return }
            current.isShowingHappyPose = false
            self.activeVisitSession = current
        }
    }

    func closeVisitSession() {
        guard activeVisitSession != nil else { return }
        let wasTutorial = state.tutorialActive
        visitPoseTask?.cancel()
        visitPoseTask = nil
        activeVisitSession = nil
        activeVisitQuery = nil
        finishReturningFromVisit(announceNewCatWelcome: wasTutorial)
    }

    private func finishReturningFromVisit(announceNewCatWelcome: Bool = false) {
        if !hasEntered {
            activeScreen = .home
            enterDiary(revealOverlaysImmediately: true)
            if announceNewCatWelcome {
                notices.show(GameStrings.text("visitHost.adoptWelcomeToast"))
            }
        } else {
            if announceNewCatWelcome {
                activeScreen = .home
                notices.show(GameStrings.text("visitHost.adoptWelcomeToast"))
            }
            _ = refreshDayIfNeeded()
            reconcileAudio()
            presentNextQueuedMilestoneIfPossible()
            if activeScreen == .home {
                checkDayMilestoneIfNeeded()
            }
        }
    }

    var collagePhotoIDs: [String] {
        DiaryShareContent.collagePhotoIDs(in: state)
    }

    func setReduceMotion(_ enabled: Bool) {
        isReduceMotionEnabled = enabled
        if enabled {
            stopWalk(for: .primary, settleAtDestination: true)
            stopWalk(for: .xueqiu, settleAtDestination: true)
            clearInteraction(for: .primary)
            clearInteraction(for: .xueqiu)
        }
    }

    func renderSnapshot(for catID: CatID, at date: Date, reduceMotion: Bool = false) -> CatRenderSnapshot {
        let reduced = reduceMotion || isReduceMotionEnabled
        if catID == .xueqiu {
            if !reduced, let walk = xueqiuWalk, walk.room == activeRoom, !walk.isFinished(at: date) {
                return CatRenderSnapshot(
                    spot: walk.spot(at: date),
                    isWalking: true,
                    walkFrame: walk.frameIndex(at: date),
                    facingLeft: walk.facingLeft
                )
            }
            let settled = (xueqiuWalk?.room == activeRoom ? xueqiuWalk?.to : nil) ?? xueqiuSpot
            return CatRenderSnapshot(spot: settled, isWalking: false, walkFrame: 1, facingLeft: false)
        }

        if state.tutorialActive {
            return CatRenderSnapshot(spot: activeRoom.defaultXiaojuSpot, isWalking: false, walkFrame: 1, facingLeft: false)
        }
        let xueqiuHere = isXueqiuInActiveRoom
        if !reduced, let walk = xiaojuWalk, walk.room == activeRoom, !walk.isFinished(at: date) {
            let raw = walk.spot(at: date)
            let spot = xueqiuHere ? CatSpot(x: min(raw.x, RoomID.maxXiaojuXWithXueqiu), y: raw.y) : raw
            return CatRenderSnapshot(
                spot: spot,
                isWalking: true,
                walkFrame: walk.frameIndex(at: date),
                facingLeft: walk.facingLeft
            )
        }
        let base = (xiaojuWalk?.room == activeRoom ? xiaojuWalk?.to : nil)
            ?? xiaojuSpots[activeRoom]
            ?? activeRoom.defaultXiaojuSpot
        let spot = xueqiuHere ? CatSpot(x: min(base.x, RoomID.maxXiaojuXWithXueqiu), y: base.y) : base
        return CatRenderSnapshot(spot: spot, isWalking: false, walkFrame: 1, facingLeft: false)
    }
    var unlockedRooms: [RoomID] {
        RoomID.allCases.filter { DiaryProgression.roomUnlocked(state, room: $0, balance: engine.balance) }
    }
    var storedFurnitureIDs: [FurnitureID] { DiaryLayout.storedByNewest(in: state) }
    func storedFurnitureIDs(group: FurnitureGroup?) -> [FurnitureID] {
        DiaryLayout.storedByNewest(in: state, group: group)
    }
    var ownedFurnitureGroups: [FurnitureGroup] {
        let groups = Set(state.home.furnitureOwned.map { DiaryLayout.furnitureGroup($0) })
        return FurnitureGroup.allCases.filter { groups.contains($0) }
    }
    var extraPhotoProgress: (got: Int, total: Int) { DiaryHome.extraPhotoProgress(state) }
    var albumProgress: (got: Int, total: Int) { DiaryAlbum.progress(state) }
    var isAlbumOpen: Bool { DiaryAlbum.isOpen(state) }
    var treasureCount: Int { DiaryOuting.treasureCount(state) }
    var seasonTreasureCount: Int { DiaryOuting.seasonTreasureCount(state) }
    var allTreasureCount: Int { DiaryOuting.allTreasureCount(state) }
    var currentSeason: Season { Season.of(epochMs: nowMs, calendar: calendar) }
    var seasonalShopTheme: FurnitureTheme? { DiaryThemes.seasonalTheme(at: nowMs, calendar: calendar) }
    func companionReport(for days: Int) -> CompanionReport {
        DiaryCompanionReport.build(state, days: days)
    }
    var reachedMilestones: [MilestoneID] {
        DiaryMilestones.reached(state, now: nowMs, calendar: calendar, balance: engine.balance)
    }
    var isNightSaleActive: Bool {
        DiaryThemes.isNightSaleTime(now: nowMs, calendar: calendar, balance: engine.balance)
    }
    var effectiveSelectedCatID: CatID {
        (selectedCatID == .xueqiu && hasXueqiu) ? .xueqiu : .primary
    }

    func currentFurniturePrice(_ id: FurnitureID) -> Int {
        DiaryThemes.priceNow(furniture: id, now: nowMs, calendar: calendar, balance: engine.balance)
    }

    func currentSkinPrice(_ id: RoomSkinID) -> Int {
        DiaryThemes.priceNow(skin: id, now: nowMs, calendar: calendar, balance: engine.balance)
    }

    func isFurnitureOnSale(_ id: FurnitureID) -> Bool {
        DiaryThemes.isOnNightSale(furniture: id, now: nowMs, calendar: calendar, balance: engine.balance)
    }

    func isSkinOnSale(_ id: RoomSkinID) -> Bool {
        DiaryThemes.isOnNightSale(skin: id, now: nowMs, calendar: calendar, balance: engine.balance)
    }

    func isOrderDeliveryPending(_ orderID: String) -> Bool {
        pendingOrderDeliveries.contains { $0.orderID == orderID }
    }

    var displayedWeekendOrder: CustomerOrder? {
        pendingOrderDeliveries.first(where: { $0.isWeekend })?.weekendOrder ?? state.orders.weekendOrder
    }

    var displayedFestivalOrder: CustomerOrder? {
        pendingOrderDeliveries.first(where: { $0.isFestival })?.festivalOrder ?? festivalProgress?.progress.order
    }

    var reservedPurchaseCoins: Int {
        pendingSkinPurchases.reduce(0) { $0 + $1.quotedPrice }
            + pendingFurniturePurchases.reduce(0) { $0 + $1.quotedPrice }
            + pendingRenovationPurchases.reduce(0) { $0 + $1.quotedPrice }
    }

    var availableCoinsForPurchase: Int {
        max(0, state.coins - reservedPurchaseCoins)
    }

    func isSkinPurchasePending(_ id: RoomSkinID) -> Bool {
        pendingSkinPurchases.contains { $0.skinID == id }
    }

    func skinPurchaseStatus(for id: RoomSkinID) -> PurchaseButtonStatus {
        if isSkinPurchasePending(id) {
            return isSaving ? .saving : .retrySave
        }
        return .available
    }

    func isFurniturePurchasePending(_ id: FurnitureID) -> Bool {
        pendingFurniturePurchases.contains { $0.furnitureID == id }
    }

    func furniturePurchaseStatus(for id: FurnitureID) -> PurchaseButtonStatus {
        if isFurniturePurchasePending(id) {
            return isSaving ? .saving : .retrySave
        }
        return .available
    }

    func isRenovationPurchasePending(_ id: RenoStyleID) -> Bool {
        pendingRenovationPurchases.contains { $0.styleID == id }
    }

    func renovationPurchaseStatus(for id: RenoStyleID) -> PurchaseButtonStatus {
        if isRenovationPurchasePending(id) {
            return isSaving ? .saving : .retrySave
        }
        return .available
    }

    func isCellReserved(_ index: Int) -> Bool {
        reservedBoardCells.contains(index)
    }

    func canDeliverOrder(_ order: CustomerOrder) -> Bool {
        let isActive = state.orders.active.contains(where: { $0.id == order.id })
            || displayedWeekendOrder?.id == order.id
            || displayedFestivalOrder?.id == order.id
        guard !isOrderDeliveryPending(order.id), isActive else {
            return false
        }
        return selectUnreservedCells(for: order.items, excluding: reservedBoardCells) != nil
    }

    /// Returns the first currently deliverable order (festival, weekend, or standard) that requires `item`.
    func deliverableOrder(usingItem item: MergeItem) -> CustomerOrder? {
        if let fest = displayedFestivalOrder, fest.items.contains(item), canDeliverOrder(fest) {
            return fest
        }
        if let weekend = displayedWeekendOrder, weekend.items.contains(item), canDeliverOrder(weekend) {
            return weekend
        }
        return state.orders.active.first { $0.items.contains(item) && canDeliverOrder($0) }
    }

    /// True when a board item is either pinned as a crafting target or required by any live order.
    func isItemNeededForOrders(_ item: MergeItem, cellIndex: Int? = nil) -> Bool {
        if let cellIndex, isCellReserved(cellIndex) {
            return false
        }
        if state.target?.item == item {
            return true
        }
        guard !state.tutorialActive else {
            return false
        }
        if let fest = displayedFestivalOrder, !isOrderDeliveryPending(fest.id), fest.items.contains(item) {
            return true
        }
        if let weekend = displayedWeekendOrder, !isOrderDeliveryPending(weekend.id), weekend.items.contains(item) {
            return true
        }
        return state.orders.active.contains { !isOrderDeliveryPending($0.id) && $0.items.contains(item) }
    }

    func orderCardStatus(for order: CustomerOrder) -> OrderCardStatus {
        if isOrderDeliveryPending(order.id) {
            return isSaving ? .saving : .retrySave
        }
        return canDeliverOrder(order) ? .deliverable : .incomplete
    }

    func unreservedOrderItemMatches(for order: CustomerOrder) -> [Bool] {
        if isOrderDeliveryPending(order.id) {
            return Array(repeating: true, count: order.items.count)
        }
        let reserved = reservedBoardCells
        var available: [MergeItem: Int] = [:]
        for (idx, cell) in state.board.cells.enumerated() where !reserved.contains(idx) {
            if let item = cell {
                available[item, default: 0] += 1
            }
        }
        return order.items.map { item in
            let count = available[item] ?? 0
            guard count > 0 else { return false }
            available[item] = count - 1
            return true
        }
    }

    var currentDate: Date { clock() }
    var nowMs: Int64 { DayClock.epochMs(clock()) }
    var sceneLight: SceneLight { engine.sceneLight(now: nowMs) }
    var energyStatus: (current: Int, msToNext: Int64) { DiaryEnergy.view(state, now: nowMs, balance: engine.balance) }
    var daysTogether: Int { DayClock.daysTogether(createdAt: state.createdAt, now: nowMs, calendar: calendar) }
    var photoProgress: (got: Int, total: Int) { DiaryHome.photoProgress(state) }
    var offlineNoteID: String? {
        let now = nowMs
        let today = DayClock.dayKey(for: now, calendar: calendar)
        if !isVisitingFriend {
            maxSeenDayKeyForOfflineNote = max(maxSeenDayKeyForOfflineNote, max(state.dayKey, today))
        }
        guard let storedOfflineNote,
              invalidatedOfflineNoteToken != storedOfflineNote.token
        else {
            return nil
        }
        if today != storedOfflineNote.dayKey
            || maxSeenDayKeyForOfflineNote != storedOfflineNote.dayKey
            || now < storedOfflineNote.receivedAtMs {
            invalidatedOfflineNoteToken = storedOfflineNote.token
            return nil
        }
        return storedOfflineNote.id
    }
    var showingOfflineNote: Bool {
        isOfflineNoteExpanded && offlineNoteID != nil
    }
    var homeShareTitle: String { GameStrings.offlineNoteShareTitle(offlineNoteID) }
    var currentMusicTrack: GameMusicTrack { (isVisitingFriend || activeScreen == .home) ? homeTrack : workshopTrack }

    var displayedCatPose: CatHomePose { displayedPose(for: .primary) }

    func displayedPose(for catID: CatID) -> CatHomePose {
        if catID == .xueqiu {
            if let transient = xueqiuTransientPose { return transient }
            if let xq = state.cats[.xueqiu], DiaryHome.isHungry(xq) { return .hungry }
            if sceneLight == .night { return .sleep }
            return .idle
        }
        if let transient = transientCatPose { return transient }
        if DiaryHome.isHungry(state.primaryCat) && !state.tutorialActive { return .hungry }
        if sceneLight == .night && !state.tutorialActive { return .sleep }
        return .idle
    }

    init(
        repository: (any GameSaveRepository)? = nil,
        adService: (any RewardedAdService)? = nil,
        clock: @escaping @Sendable () -> Date = Date.init,
        calendar: Calendar = .current,
        userDefaults: UserDefaults = .standard,
        saveRetryDelays: [Duration] = [.seconds(2), .seconds(5), .seconds(60)],
        adsEnabled: Bool = DiaryAppStore.defaultAdsEnabled
    ) {
        self.clock = clock
        self.calendar = calendar
        self.userDefaults = userDefaults
        self.saveRetryDelays = saveRetryDelays.isEmpty ? [.seconds(2)] : saveRetryDelays
        self.adsEnabled = adsEnabled
        let resolvedRepo: any GameSaveRepository
        if let repository {
            resolvedRepo = repository
        } else {
            let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
                ?? FileManager.default.temporaryDirectory
            resolvedRepo = DiarySaveRepository(directory: base.appendingPathComponent("CatLife", isDirectory: true))
        }
        self.repository = resolvedRepo

        let resolvedAdService = adService ?? Self.makeDefaultAdService(isDebugBuild: Self.isDebugBuild)
        self.adService = resolvedAdService
        self.isAdPrivacyOptionsRequired = resolvedAdService.privacyOptionsRequired
        #if DEBUG
        self.mockAdService = resolvedAdService as? MockRewardedAdService
        #endif

        let initial = DiaryGameState.fresh(now: DayClock.epochMs(clock()), calendar: calendar)
        self.state = initial
        self.engine = DiaryGameEngine(state: initial, adConfig: AdRemoteConfig(adEnabled: adsEnabled), calendar: calendar)
        self.homeTrack = GameMusicTrack.homeTracks.randomElement() ?? .home
        self.workshopTrack = GameMusicTrack.workshopTracks.randomElement() ?? .work
        self.lastPersistedCatIDs = Set(initial.cats.keys)
        self.lastPersistedCatNames = Self.customCatNames(in: initial)
        self.lastPersistedGeneration = self.stateGeneration
        applyCatNamesPreference()

        resolvedAdService.onPrivacyOptionsRequirementChanged = { [weak self] required in
            self?.isAdPrivacyOptionsRequired = required
        }
        #if DEBUG
        self.mockAdService?.onRequestPlayback = { [weak self] slot in
            self?.playingMockAdSlot = slot
        }
        #endif
    }

    // MARK: - Lifecycle

    func bootstrap(enterImmediately: Bool = true) async {
        guard !isLoaded else { return }
        loadError = nil
        do {
            let loadNow = clock()
            let loaded: DiaryGameState
            let persistedAt: Date?
            if enterImmediately {
                let resolved = try await repository.loadOrCreate(now: loadNow)
                loaded = resolved
                persistedAt = await repository.lastSavedAt ?? DayClock.date(fromEpochMs: resolved.updatedAt)
                hasPersistedOwnSave = true
            } else if let existing = try await repository.loadExisting(persistRecovery: false) {
                // Cover / Friend Visit cold launch: a backup recovered from a corrupt primary stays in memory;
                // the primary file is only repaired once the player actually enters their own diary.
                loaded = existing
                persistedAt = await repository.lastSavedAt ?? DayClock.date(fromEpochMs: existing.updatedAt)
                hasPersistedOwnSave = true
                needsDeferredBackupRepair = await repository.lastLoadDisposition == .recoveredBackup
            } else {
                loaded = DiaryGameState.fresh(now: DayClock.epochMs(loadNow), calendar: calendar)
                persistedAt = nil
                hasPersistedOwnSave = false
            }
            engine = DiaryGameEngine(
                state: loaded,
                adConfig: AdRemoteConfig(adEnabled: adsEnabled),
                festivalOverride: activeFestivalOverride,
                calendar: calendar
            )
            state = loaded
            lastPersistedAt = persistedAt
            lastPersistedCatIDs = Set(loaded.cats.keys)
            lastPersistedCatNames = Self.customCatNames(in: loaded)
            lastPersistedGeneration = stateGeneration
            applyLanguagePreference()
            applyCatNamesPreference()
            isLoaded = true
            loadError = nil
            if let queuedURL = pendingIncomingURL {
                pendingIncomingURL = nil
                processDecodedVisitURL(queuedURL)
            }
            if isVisitingFriend {
                reconcileAudio()
            } else if enterImmediately {
                enterDiary(revealOverlaysImmediately: true)
            } else {
                // Keep audio settings synced (so cover haptics honor the player's toggle) without starting BGM yet.
                reconcileAudio()
            }
        } catch {
            loadError = GameStrings.text("save.loadFailed")
        }
    }

    func enterDiary(revealOverlaysImmediately: Bool = false) {
        guard isLoaded, !hasEntered else { return }
        if !hasPersistedOwnSave {
            let preservedLanguage = state.settings.language
            var fresh = DiaryGameState.fresh(now: nowMs, calendar: calendar)
            fresh.settings.language = preservedLanguage
            engine = DiaryGameEngine(
                state: fresh,
                adConfig: AdRemoteConfig(adEnabled: adsEnabled),
                festivalOverride: activeFestivalOverride,
                calendar: calendar
            )
            state = fresh
            lastPersistedCatIDs = Set(fresh.cats.keys)
            lastPersistedCatNames = [:]
            hasPersistedOwnSave = true
        }
        hasEntered = true
        let startOut = engine.start(now: nowMs)
        if needsDeferredBackupRepair {
            needsDeferredBackupRepair = false
            scheduleSave(force: true)
        }
        syncStateAndApply(events: startOut.events, save: false, allowOutingReturnWalk: false)
        if state.orders.storyBackpay > 0 {
            let backpayOut = engine.takeStoryBackpay(now: nowMs)
            syncStateAndApply(events: backpayOut.events, save: false, allowOutingReturnWalk: false)
            if backpayOut.value > 0 {
                notices.show(GameStrings.format("story.backpayNotice", backpayOut.value))
            }
        }

        let visit = engine.visitHome(now: nowMs)
        lastPresencePingMs = nowMs
        syncStateAndApply(events: visit.events, save: true, allowOutingReturnWalk: false)
        refreshXueqiuHangoutIfUnanchored()
        syncCatRooms(allowWalk: false)
        if state.tutorialStep == .finish && !photoQueue.contains(DiaryCatalog.tutorialPhotoID) {
            photoQueue.insert(DiaryCatalog.tutorialPhotoID, at: 0)
        }
        reconcileAudio()
        if adsEnabled {
            adService.startIfNeeded()
        }
        if revealOverlaysImmediately {
            completeOverlayReveal()
        }
    }

    func completeOverlayReveal() {
        guard isLoaded, hasEntered, !overlaysReady, isForeground else { return }
        overlaysReady = true
        presentNextQueuedMilestoneIfPossible()
        if activeScreen == .home {
            checkDayMilestoneIfNeeded()
        }
    }

    @discardableResult
    func refreshDayIfNeeded() -> Bool {
        guard isLoaded, hasEntered, !isVisitingFriend else { return false }
        purgeExpiredOfflineNote()
        let previousDayKey = state.dayKey
        let out = engine.refreshDay(now: nowMs)
        guard out.didMutate || engine.state != state else { return false }
        syncStateAndApply(events: out.events, save: true)
        return state.dayKey != previousDayKey
    }

    func tickHomePresence() {
        guard isLoaded, hasEntered, isForeground, !isVisitingFriend, activeScreen == .home else { return }
        purgeExpiredOfflineNote()
        _ = refreshDayIfNeeded()
        if let outing = state.home.outing, nowMs >= outing.returnAt {
            let out = engine.checkOuting(now: nowMs)
            syncStateAndApply(events: out.events, save: true)
        } else if DayClock.elapsedMs(from: lastPresencePingMs, to: nowMs) >= DayClock.minuteMs {
            lastPresencePingMs = nowMs
            let out = engine.stayHome(now: nowMs)
            syncStateAndApply(events: out.events, save: true)
        }
        syncCatRooms(allowWalk: true)
    }

    func retrySaveNow() {
        scheduleSave(force: true, resetBackoff: true)
    }

    func setForeground(_ foreground: Bool) {
        let wasForeground = isForeground
        isForeground = foreground
        purgeExpiredOfflineNote()
        if !foreground, isLoaded, hasEntered {
            stopWalk(for: .primary)
            stopWalk(for: .xueqiu)
            clearInteraction(for: .primary)
            clearInteraction(for: .xueqiu)
            if let pending = pendingSeenDayMilestones, milestoneModal == pending.milestone {
                milestoneModal = nil
                pendingSeenDayMilestones = nil
            }
            if activeScreen == .home && !isVisitingFriend {
                let out = engine.leaveHome(now: nowMs)
                syncStateAndApply(events: out.events, save: true)
            }
        } else if !wasForeground, foreground, isLoaded, hasEntered, !isVisitingFriend {
            overlaysReady = true
            let hadOuting = (state.home.outing != nil)
            let dayOut = engine.refreshDay(now: nowMs)
            if dayOut.didMutate || engine.state != state {
                syncStateAndApply(events: dayOut.events, save: true, allowOutingReturnWalk: false)
            }
            if activeScreen == .home {
                let visit = engine.visitHome(now: nowMs)
                lastPresencePingMs = nowMs
                syncStateAndApply(events: visit.events, save: true, allowOutingReturnWalk: false)
                refreshXueqiuHangoutIfUnanchored()
                syncCatRooms(allowWalk: false)
                let returnedFromOuting = hadOuting && state.home.outing == nil
                if !isDecorating {
                    if isXiaojuInActiveRoom && canXiaojuWander {
                        arriveXiaoju(mode: returnedFromOuting ? .room : .enter)
                    }
                    if isXueqiuInActiveRoom && canXueqiuWander { arriveXueqiu(mode: .enter) }
                }
                presentNextQueuedMilestoneIfPossible()
                checkDayMilestoneIfNeeded()
            }
            if adsEnabled {
                adService.startIfNeeded()
            }
        }
        reconcileAudio()
    }

    func switchScreen(to screen: AppScreen) {
        purgeExpiredOfflineNote()
        guard activeScreen != screen else { return }
        isDecorating = false
        expiredWishGuardGoal = nil
        if activeScreen == .home {
            stopWalk(for: .primary)
            stopWalk(for: .xueqiu)
            clearInteraction(for: .primary)
            clearInteraction(for: .xueqiu)
            let out = engine.leaveHome(now: nowMs)
            syncStateAndApply(events: out.events, save: true)
        }
        activeScreen = screen
        audio.play(.tap, userInitiated: true)
        if screen == .home {
            let hadOuting = (state.home.outing != nil)
            let visit = engine.visitHome(now: nowMs)
            lastPresencePingMs = nowMs
            syncStateAndApply(events: visit.events, save: true, allowOutingReturnWalk: false)
            refreshXueqiuHangoutIfUnanchored()
            syncCatRooms(allowWalk: false)
            let returnedFromOuting = hadOuting && state.home.outing == nil
            if isXiaojuInActiveRoom && canXiaojuWander {
                arriveXiaoju(mode: returnedFromOuting ? .room : .enter)
            }
            if isXueqiuInActiveRoom && canXueqiuWander { arriveXueqiu(mode: .enter) }
            presentNextQueuedMilestoneIfPossible()
            checkDayMilestoneIfNeeded()
        }
        reconcileAudio()
    }

    func selectRoom(_ room: RoomID) {
        guard DiaryProgression.roomUnlocked(state, room: room, balance: engine.balance) else {
            let lv = DiaryProgression.unlockLevel(for: .room(room), balance: engine.balance)
            notices.show(GameStrings.format("room.lockedNotice", lv))
            return
        }
        transitionToRoom(room, playTapAudio: true)
    }

    func selectCat(_ catID: CatID) {
        guard state.cats[catID] != nil else { return }
        selectedCatID = catID
    }

    // MARK: - Workshop Actions

    func tapGenerator(_ chain: MergeChain) {
        let out = engine.tapGenerator(chain: chain, now: nowMs)
        switch out.value {
        case .generated(let item, let cell):
            syncStateAndApply(events: out.events, save: true)
            audio.play(item.level >= 2 ? .coins : .place, userInitiated: true)
            if item.level >= 2 && cell >= 0 {
                luckyCells.insert(cell)
                Task { [weak self] in
                    try? await Task.sleep(for: .milliseconds(900))
                    self?.luckyCells.remove(cell)
                }
            } else if cell < 0 {
                notices.show(GameStrings.text("workshop.sentToPending"))
            }
        case .locked:
            syncStateAndApply(events: out.events, save: false)
            let lv = DiaryProgression.unlockLevel(for: .chain(chain))
            notices.show(GameStrings.format("workshop.chainLocked", lv))
        case .noEnergy:
            syncStateAndApply(events: out.events, save: false)
            tryPresentMaterialAd(for: chain)
        }
    }

    func moveItem(from: Int, to: Int) -> MoveItemResult {
        guard !isCellReserved(from), !isCellReserved(to) else { return .invalid }
        let out = engine.moveItem(from: from, to: to, now: nowMs)
        syncStateAndApply(events: out.events, save: out.value != .invalid)
        switch out.value {
        case .merged:
            let uptime = ProcessInfo.processInfo.systemUptime
            comboCount = (uptime - lastMergeAt <= 5.0) ? min(3, comboCount + 1) : 0
            lastMergeAt = uptime
            let pitch = Float(1.0 + 0.06 * Double(comboCount))
            audio.play(.merge, rate: pitch, userInitiated: true)
            recentMergedCell = to
            Task { [weak self] in
                try? await Task.sleep(for: .milliseconds(420))
                if self?.recentMergedCell == to { self?.recentMergedCell = nil }
            }
        case .moved, .swapped:
            audio.play(.place, userInitiated: true)
        case .invalid:
            break
        }
        return out.value
    }

    func claimPending() {
        let out = engine.claimPending(now: nowMs)
        guard out.value != nil else {
            syncStateAndApply(events: out.events, save: false)
            notices.show(GameStrings.text("workshop.boardFull"))
            return
        }
        syncStateAndApply(events: out.events, save: true)
        audio.play(.place, userInitiated: true)
    }

    func sellItem(at index: Int) {
        guard !isCellReserved(index) else { return }
        let out = engine.sellItem(at: index, now: nowMs)
        guard out.value > 0 else {
            syncStateAndApply(events: out.events, save: false)
            return
        }
        syncStateAndApply(events: out.events, save: true)
        audio.play(.coins, userInitiated: true)
        notices.show(GameStrings.format("workshop.soldCoins", out.value))
    }

    func bringHome(cellIndex: Int) {
        guard !isCellReserved(cellIndex) else { return }
        let out = engine.bringHome(cellIndex: cellIndex, now: nowMs)
        switch out.value {
        case .brought(let item):
            syncStateAndApply(events: out.events, save: true)
            audio.play(.purchase, userInitiated: true)
            notices.show(GameStrings.format("workshop.broughtHomeNotice", GameStrings.itemName(item)))
            if state.tutorialStep == .play {
                switchScreen(to: .home)
            }
        case .levelTooLow:
            syncStateAndApply(events: out.events, save: false)
            notices.show(GameStrings.text("workshop.bringHomeLevelTooLow"))
        case .empty:
            syncStateAndApply(events: out.events, save: false)
        }
    }

    func setTarget(item: MergeItem, orderID: String? = nil) {
        _ = refreshDayIfNeeded()
        if let orderID {
            let exists = state.orders.active.contains(where: { $0.id == orderID })
                || state.orders.weekendOrder?.id == orderID
                || displayedFestivalOrder?.id == orderID
            guard exists else {
                if case .orderDetail(let sheetOrder) = activeSheet, sheetOrder.id == orderID {
                    activeSheet = nil
                }
                return
            }
        }
        let out = engine.setTarget(item: item, orderID: orderID, now: nowMs)
        syncStateAndApply(events: out.events, save: true)
        audio.play(.tap, userInitiated: true)
    }

    func clearTarget() {
        let out = engine.clearTarget(now: nowMs)
        syncStateAndApply(events: out.events, save: true)
    }

    func deliverOrder(_ orderID: String) {
        if isOrderDeliveryPending(orderID) {
            if !isSaving {
                scheduleSave(force: true, resetBackoff: true)
            }
            return
        }
        if let weekend = displayedWeekendOrder, weekend.id == orderID {
            deliverWeekendOrder()
            return
        }
        if let fest = displayedFestivalOrder, fest.id == orderID {
            deliverFestivalOrder()
            return
        }
        guard let order = state.orders.active.first(where: { $0.id == orderID }),
              let cells = selectUnreservedCells(for: order.items, excluding: reservedBoardCells) else {
            return
        }
        pendingOrderDeliveries.append(PendingOrderDelivery(orderID: orderID, reservedCells: cells, kind: .standard))
        scheduleSave(force: true, resetBackoff: true)
    }

    func deliverWeekendOrder() {
        if pendingOrderDeliveries.contains(where: { $0.isWeekend }) {
            if !isSaving {
                scheduleSave(force: true, resetBackoff: true)
            }
            return
        }
        // Evaluate weekend eligibility at tap time so late Monday taps expire cleanly,
        // while timely Sunday taps snapshot `order` and survive queued/retried writes across Monday 00:00.
        _ = refreshDayIfNeeded()
        guard let order = state.orders.weekendOrder else { return }
        guard let cells = selectUnreservedCells(for: order.items, excluding: reservedBoardCells) else {
            return
        }
        pendingOrderDeliveries.append(PendingOrderDelivery(orderID: order.id, reservedCells: cells, kind: .weekend(order)))
        scheduleSave(force: true, resetBackoff: true)
    }

    func deliverFestivalOrder() {
        if pendingOrderDeliveries.contains(where: { $0.isFestival }) {
            if !isSaving {
                scheduleSave(force: true, resetBackoff: true)
            }
            return
        }
        _ = refreshDayIfNeeded()
        guard let order = festivalProgress?.progress.order else { return }
        guard let cells = selectUnreservedCells(for: order.items, excluding: reservedBoardCells) else {
            return
        }
        pendingOrderDeliveries.append(PendingOrderDelivery(orderID: order.id, reservedCells: cells, kind: .festival(order)))
        scheduleSave(force: true, resetBackoff: true)
    }

    @discardableResult
    func rerollOrder(_ orderID: String) -> Bool {
        _ = refreshDayIfNeeded()
        guard !(isSaving && !pendingOrderDeliveries.isEmpty) else {
            notices.show(GameStrings.text("order.rerollBusy"))
            return false
        }
        if isOrderDeliveryPending(orderID) {
            pendingOrderDeliveries.removeAll { $0.orderID == orderID }
        }
        let out = engine.rerollOrder(orderID: orderID, now: nowMs)
        guard let fresh = out.value else {
            syncStateAndApply(events: out.events, save: false)
            notices.show(GameStrings.text("order.rerollUsed"))
            audio.play(.tap, userInitiated: true)
            return false
        }
        syncStateAndApply(events: out.events, save: true)
        notices.show(GameStrings.format("order.rerolledNotice", GameStrings.customerName(fresh.customer)))
        audio.play(.tap, userInitiated: true)
        activeSheet = nil
        return true
    }

    // MARK: - Home, Multi-Cat, Outing, Stray & Decorate Actions

    func petCat(_ catID: CatID? = nil) {
        let target = catID ?? effectiveSelectedCatID
        if target == .xueqiu && !isXueqiuInActiveRoom {
            notices.show(GameStrings.text("home.xueqiuNotHere"))
            return
        }
        if target == .primary && !isXiaojuInActiveRoom && !isXiaojuOut {
            if let away = xiaojuAwayNotice {
                notices.show(away)
            }
            return
        }
        selectedCatID = target
        let out = engine.pet(now: nowMs, catID: target)
        switch out.value {
        case .petted:
            stopWalk(for: target)
            syncStateAndApply(events: out.events, save: true)
            audio.play(.pet, userInitiated: true)
            audio.playPetPurrHaptics()
            showTransientPose(.pet, for: target, durationMs: 1300)
        case .failed(.outing):
            syncStateAndApply(events: out.events, save: false)
            notices.show(GameStrings.text("home.catOutNotice"))
        case .failed(.cooldown):
            stopWalk(for: target)
            syncStateAndApply(events: out.events, save: false)
            let catState = state.cats[target] ?? state.primaryCat
            let mood: CatBubbleMood = if DiaryHome.isHungry(catState) && !state.tutorialActive {
                .hungry
            } else if sceneLight == .night && !state.tutorialActive {
                .sleep
            } else {
                .normal
            }
            let lastKey = target == .xueqiu ? lastXueqiuBubbleKey : lastBubbleKey
            let key: String
            if activeRoom == .loft,
               mood == .normal,
               !state.tutorialActive,
               Double.random(in: 0..<1) < 0.5,
               let loftKey = pickLoftComfortBubbleKey(excluding: lastKey) {
                key = loftKey
            } else {
                key = DiaryCatalog.pickBubbleKey(mood: mood, cat: target, excluding: lastKey, randomUnit: Double.random(in: 0..<1))
            }
            if target == .xueqiu {
                lastXueqiuBubbleKey = key
            } else {
                lastBubbleKey = key
            }
            showBubble(key: key, for: target)
            audio.play(.tap, userInitiated: true)
        case .failed:
            syncStateAndApply(events: out.events, save: false)
        }
    }

    func playWithToy(at index: Int, catID: CatID? = nil) {
        let target = catID ?? effectiveSelectedCatID
        if target == .xueqiu && !isXueqiuInActiveRoom {
            notices.show(GameStrings.text("home.xueqiuNotHere"))
            return
        }
        if target == .primary && !isXiaojuInActiveRoom && !isXiaojuOut {
            if let away = xiaojuAwayNotice {
                notices.show(away)
            }
            return
        }
        guard state.home.toys.indices.contains(index) else { return }
        let item = state.home.toys[index].item
        if shouldAbortItemUseAfterMidnightWishChange(for: .play(item)) { return }
        let lockedStage = CatGrowthStage.stage(forLevel: state.primaryCat.level)
        let out = engine.playWithToy(index: index, now: nowMs, catID: target)
        switch out.value {
        case .played(_, let playedItem, let wornOut):
            stopWalk(for: target)
            syncStateAndApply(events: out.events, save: true)
            audio.play(.catHappy, userInitiated: true)
            startInteraction(kind: .play, item: playedItem, lockedStage: lockedStage, for: target)
            if wornOut { notices.show(GameStrings.text("home.toyWornOut")) }
        case .failed(.outing):
            syncStateAndApply(events: out.events, save: false)
            notices.show(GameStrings.text("home.catOutNotice"))
        case .failed(.hungry):
            stopWalk(for: target)
            syncStateAndApply(events: out.events, save: false)
            showBubble(key: target == .xueqiu ? "bubble.xueqiu.hungry.01" : "bubble.hungry.01", for: target)
            notices.show(GameStrings.format("home.hungryRefusePlayCat", GameStrings.catName(target)))
        case .failed:
            syncStateAndApply(events: out.events, save: false)
        }
    }

    func feedCat(at index: Int, catID: CatID? = nil) {
        let target = catID ?? effectiveSelectedCatID
        if target == .xueqiu && !isXueqiuInActiveRoom {
            notices.show(GameStrings.text("home.xueqiuNotHere"))
            return
        }
        if target == .primary && !isXiaojuInActiveRoom && !isXiaojuOut {
            if let away = xiaojuAwayNotice {
                notices.show(away)
            }
            return
        }
        guard state.home.food.indices.contains(index) else { return }
        let item = state.home.food[index]
        if shouldAbortItemUseAfterMidnightWishChange(for: .feed(item)) { return }
        let lockedStage = CatGrowthStage.stage(forLevel: state.primaryCat.level)
        let out = engine.feed(index: index, now: nowMs, catID: target)
        switch out.value {
        case .fed(_, let fedItem):
            stopWalk(for: target)
            syncStateAndApply(events: out.events, save: true)
            syncCatRooms(allowWalk: false)
            audio.play(.feed, userInitiated: true)
            startInteraction(kind: .eat, item: fedItem, lockedStage: lockedStage, for: target)
        case .failed(.outing):
            syncStateAndApply(events: out.events, save: false)
            notices.show(GameStrings.text("home.catOutNotice"))
        case .failed:
            syncStateAndApply(events: out.events, save: false)
        }
    }

    func openPendingArrival() {
        let out = engine.claimArrival(now: nowMs)
        guard let arrival = out.value else { return }
        arrivalModal = arrival
        audio.play(.photo, userInitiated: true)
        syncStateAndApply(events: out.events, save: true)
    }

    func dismissArrivalModal() {
        arrivalModal = nil
        presentNextQueuedMilestoneIfPossible()
        checkDayMilestoneIfNeeded()
    }

    func packBasket(source: BasketSource, index: Int) {
        let out = engine.packBasket(source: source, index: index, now: nowMs)
        if case .updated(let item) = out.value {
            syncStateAndApply(events: out.events, save: true)
            audio.play(.place, userInitiated: true)
            notices.show(GameStrings.format("outing.basketPacked", GameStrings.itemName(item)))
            if activeRoom == .entrance && item.isFood {
                let strayOut = engine.checkStray(now: nowMs)
                if strayOut.value != nil {
                    syncStateAndApply(events: strayOut.events, save: true)
                }
            }
        }
    }

    func unpackBasket() {
        let out = engine.unpackBasket(now: nowMs)
        if case .updated(let item) = out.value {
            syncStateAndApply(events: out.events, save: true)
            audio.play(.tap, userInitiated: true)
            notices.show(GameStrings.format("outing.basketUnpacked", GameStrings.itemName(item)))
        }
    }

    func recallXiaoju() {
        let out = engine.recallCat(now: nowMs)
        switch out.value {
        case .recalled:
            syncStateAndApply(events: out.events, save: true)
            audio.play(.catHappy, userInitiated: true)
            notices.show(GameStrings.text("outing.recalledNotice"))
        case .failed(.usedToday):
            notices.show(GameStrings.text("outing.recallUsed"))
        case .failed(.notOut):
            break
        }
    }

    func meetStray() {
        let out = engine.meetStray(now: nowMs)
        guard case .met(let trust, let ate, let adopted, _, _) = out.value else { return }
        syncStateAndApply(events: out.events, save: true)
        audio.play(adopted ? .levelUp : .pet, userInitiated: true)
        if adopted {
            showingAdoptionModal = true
            xueqiuHangout = .follow
            xueqiuLastRoom = .livingroom
            xueqiuCurrentRoom = .livingroom
        } else if trust <= 1 {
            showStrayBubble(key: "stray.bubble.peek")
            notices.show(GameStrings.text("stray.met.1"))
        } else if trust == 2 {
            if let ate {
                notices.show(GameStrings.format("stray.met.2", GameStrings.itemName(ate)))
            } else {
                notices.show(GameStrings.text("stray.met.2.fallback"))
            }
        } else if trust == 3 {
            notices.show(GameStrings.text("stray.met.3"))
        } else {
            notices.show(GameStrings.text("stray.met.4"))
        }
    }

    func dismissAdoptionModal() {
        showingAdoptionModal = false
        presentNextQueuedMilestoneIfPossible()
        checkDayMilestoneIfNeeded()
    }

    func enterDecorateMode() {
        guard !state.home.furnitureOwned.isEmpty else {
            notices.show(GameStrings.text("decorate.noFurniture"))
            return
        }
        stopWalk(for: .primary)
        stopWalk(for: .xueqiu)
        clearInteraction(for: .primary)
        clearInteraction(for: .xueqiu)
        isDecorating = true
        audio.play(.tap, userInitiated: true)
    }

    func exitDecorateMode() {
        isDecorating = false
        syncCatRooms(allowWalk: false)
        audio.play(.tap, userInitiated: true)
        presentNextQueuedMilestoneIfPossible()
        checkDayMilestoneIfNeeded()
    }

    @discardableResult
    func placeFurniture(_ id: FurnitureID, room: RoomID, x: Double, bottom: Double, flip: Bool? = nil) -> Bool {
        let out = engine.placeFurniture(id: id, room: room, x: x, bottom: bottom, flip: flip, now: nowMs)
        guard case .placed = out.value else { return false }
        syncStateAndApply(events: out.events, save: true)
        audio.play(.place, userInitiated: true)
        return true
    }

    func toggleFurnitureFlip(_ id: FurnitureID) {
        let out = engine.toggleFurnitureFlip(id: id, now: nowMs)
        guard case .flipped = out.value else { return }
        syncStateAndApply(events: out.events, save: true)
        audio.play(.tap, userInitiated: true)
    }

    func storeFurniture(_ id: FurnitureID) {
        let out = engine.storeFurniture(id: id, now: nowMs)
        guard case .stored = out.value else { return }
        syncStateAndApply(events: out.events, save: true)
        audio.play(.tap, userInitiated: true)
    }

    func resetRoomLayout(_ room: RoomID) {
        let out = engine.resetRoomLayout(room: room, now: nowMs)
        syncStateAndApply(events: out.events, save: true)
        audio.play(.tap, userInitiated: true)
        notices.show(GameStrings.text("decorate.resetDone"))
    }

    @discardableResult
    func placeThemeSet(_ theme: FurnitureTheme) -> Int {
        let out = engine.placeThemeSet(theme: theme, now: nowMs)
        let count = out.value
        if count > 0 {
            syncStateAndApply(events: out.events, save: true)
            audio.play(.place, userInitiated: true)
            notices.show(GameStrings.format("decorate.placeSetDone", count))
        } else {
            notices.show(GameStrings.text("decorate.placeSetNone"))
        }
        return count
    }

    @discardableResult
    func storeThemeSet(_ theme: FurnitureTheme) -> Int {
        let out = engine.storeThemeSet(theme: theme, now: nowMs)
        let count = out.value
        if count > 0 {
            syncStateAndApply(events: out.events, save: true)
            audio.play(.tap, userInitiated: true)
            notices.show(GameStrings.format("decorate.storeSetDone", count))
        } else {
            notices.show(GameStrings.text("decorate.storeSetNone"))
        }
        return count
    }

    func buyFurniture(_ id: FurnitureID, quoted: Int? = nil) {
        if isFurniturePurchasePending(id) {
            if !isSaving {
                scheduleSave(force: true, resetBackoff: true)
            }
            return
        }
        _ = refreshDayIfNeeded()
        guard let def = DiaryCatalog.furnitureDef(id), (def.price ?? 0) > 0 else { return }
        if state.home.furnitureOwned.contains(id) { return }
        if let lock = DiaryThemes.furnitureLock(state, id: id, balance: engine.balance) {
            switch lock {
            case .room(let room):
                let lv = DiaryProgression.unlockLevel(for: .room(room), balance: engine.balance)
                notices.show(GameStrings.format("room.lockedNotice", lv))
            case .theme(let lv):
                notices.show(GameStrings.format("shop.themeLocked", lv))
            case .xueqiu(let lv):
                notices.show(GameStrings.format("shop.xueqiuLocked", lv))
            }
            return
        }
        let price = currentFurniturePrice(id)
        if let quoted, quoted != price {
            notices.show(GameStrings.format("shop.priceChanged", price))
            return
        }
        guard availableCoinsForPurchase >= price else {
            let wishOut = engine.setWishlist(id, now: nowMs)
            syncStateAndApply(events: wishOut.events, save: true)
            notices.show(GameStrings.format("shop.wishlistPinned", GameStrings.furnitureName(id)))
            return
        }
        // Persist furniture purchase before mutating coins/ownership/layout or showing success notice.
        pendingFurniturePurchases.append(PendingFurniturePurchase(furnitureID: id, quotedPrice: price))
        scheduleSave(force: true, resetBackoff: true)
    }

    func buyRoomSkin(_ id: RoomSkinID, quoted: Int? = nil) {
        if isSkinPurchasePending(id) {
            if !isSaving {
                scheduleSave(force: true, resetBackoff: true)
            }
            return
        }
        if state.home.skinsOwned.contains(id) {
            equipRoomSkin(id)
            return
        }
        _ = refreshDayIfNeeded()
        if !DiaryThemes.themesUnlocked(state, balance: engine.balance) {
            notices.show(GameStrings.format("shop.themeLocked", DiaryThemes.themeUnlockLevel(balance: engine.balance)))
            return
        }
        let price = currentSkinPrice(id)
        if let quoted, quoted != price {
            notices.show(GameStrings.format("shop.priceChanged", price))
            return
        }
        guard availableCoinsForPurchase >= price else {
            notices.show(GameStrings.format("shop.shortCoins", max(0, price - availableCoinsForPurchase)))
            return
        }
        // Persist skin purchase before mutating coins/activeSkin or showing success notice.
        skinSelectionRevision &+= 1
        pendingSkinPurchases.append(
            PendingSkinPurchase(skinID: id, quotedPrice: price, selectionRevision: skinSelectionRevision)
        )
        scheduleSave(force: true, resetBackoff: true)
    }

    func equipRoomSkin(_ id: RoomSkinID) {
        let out = engine.equipRoomSkin(id: id, now: nowMs)
        if case .applied(let skin, _) = out.value {
            skinSelectionRevision &+= 1
            syncStateAndApply(events: out.events, save: true)
            audio.play(.tap, userInitiated: true)
            notices.show(GameStrings.format("shop.skinAppliedNotice", GameStrings.roomSkinName(skin)))
        }
    }

    // MARK: - Loft Hard Renovation (v1.3 PR A)

    var isLoftUnlocked: Bool {
        DiaryRenovation.isLoftUnlocked(state, balance: engine.balance)
    }

    var renovationProgress: (done: Int, total: Int) {
        DiaryRenovation.progress(state)
    }

    var shouldShowLoftInviteOverlay: Bool {
        hasEntered
            && overlaysReady
            && activeScreen == .home
            && activeVisitSession == nil
            && pendingReplyNote == nil
            && !loftInviteDismissedThisSession
            && DiaryRenovation.shouldShowLoftInvite(state, balance: engine.balance)
    }

    var loftComfort: ComfortInfo {
        DiaryRenovation.comfort(state, balance: engine.balance)
    }

    func pickLoftComfortBubbleKey(excluding lastKey: String? = nil) -> String? {
        let info = loftComfort
        let pool: [String]
        if info.score < 25 {
            pool = (0..<5).map { "reno.bubble.rough.\($0)" }
        } else if info.score >= 85 {
            pool = (0..<4).map { "reno.bubble.cozy.\($0)" }
        } else {
            return nil
        }
        let filtered = pool.filter { $0 != lastKey }
        return (filtered.isEmpty ? pool : filtered).randomElement()
    }

    func openLoftComfortSheet() {
        guard isLoftUnlocked else { return }
        activeSheet = .loftComfort
    }

    func openLoftBeforeAfterPoster() {
        guard isLoftUnlocked else { return }
        activeSheet = .loftBeforeAfter
    }

    func dismissLoftHousewarming(openPoster: Bool) {
        showingLoftHousewarming = false
        if openPoster {
            openLoftBeforeAfterPoster()
        }
    }

    func openRenovationSheet() {
        guard isLoftUnlocked else { return }
        if isDecorating {
            exitDecorateMode()
        }
        activeSheet = .renovation
    }

    func dismissLoftInvite(enterLoft: Bool) {
        loftInviteDismissedThisSession = true
        let out = engine.markLoftInviteSeen(now: nowMs)
        syncStateAndApply(events: out.events, save: true)
        if enterLoft && isLoftUnlocked {
            selectRoom(.loft)
        }
    }

    func buyRenovation(_ id: RenoStyleID) {
        if isRenovationPurchasePending(id) {
            if !isSaving {
                scheduleSave(force: true, resetBackoff: true)
            }
            return
        }
        if let failure = DiaryRenovation.canBuy(state, id: id, balance: engine.balance) {
            switch failure {
            case .loftLocked:
                let lv = DiaryProgression.unlockLevel(for: .room(.loft), balance: engine.balance)
                notices.show(GameStrings.format("room.lockedNotice", lv))
            case .debrisNotCleared:
                notices.show(GameStrings.text("reno.needClearDebris"))
            case .insufficientCoins:
                let price = DiaryRenovation.styleDef(id).price
                notices.show(GameStrings.format("shop.shortCoins", max(0, price - availableCoinsForPurchase)))
            case .alreadyOwned, .notOwned:
                break
            }
            return
        }
        let price = DiaryRenovation.styleDef(id).price
        guard availableCoinsForPurchase >= price else {
            notices.show(GameStrings.format("shop.shortCoins", max(0, price - availableCoinsForPurchase)))
            return
        }
        // Persist renovation purchase before mutating coins/ownership/equipped or showing success feedback.
        let slot = id.slot
        renovationSlotSelectionRevision[slot, default: 0] &+= 1
        let slotRevision = renovationSlotSelectionRevision[slot, default: 0]
        pendingRenovationPurchases.append(
            PendingRenovationPurchase(
                styleID: id,
                quotedPrice: price,
                slotSelectionRevision: slotRevision,
                roomNavigationRevision: roomNavigationRevision
            )
        )
        scheduleSave(force: true, resetBackoff: true)
    }

    func equipRenovation(_ id: RenoStyleID) {
        let out = engine.equipRenovation(id: id, now: nowMs)
        guard case .equipped(let slot, let styleID) = out.value else { return }
        renovationSlotSelectionRevision[slot, default: 0] &+= 1
        syncStateAndApply(events: out.events, save: true)
        if activeRoom == .loft {
            triggerRenovationFlash(slot: slot)
        }
        audio.play(.tap, userInitiated: true)
        notices.show(GameStrings.format("reno.equippedNotice", GameStrings.renoStyleName(styleID)))
    }

    private func triggerRenovationFlash(slot: RenoSlot) {
        activeRenovationFlashSlot = nil
        activeRenovationFlashSlot = slot
        Task { @MainActor [weak self] in
            try? await Task.sleep(for: .milliseconds(680))
            if self?.activeRenovationFlashSlot == slot {
                self?.activeRenovationFlashSlot = nil
            }
        }
    }

    func toggleWishlist(_ id: FurnitureID) {
        let next: FurnitureID? = state.home.wishlist == id ? nil : id
        let out = engine.setWishlist(next, now: nowMs)
        syncStateAndApply(events: out.events, save: true)
    }

    // MARK: - Modals & Tutorial

    func dismissCurrentPhotoModal() {
        guard !photoQueue.isEmpty else { return }
        let dismissed = photoQueue.removeFirst()
        if dismissed == DiaryCatalog.tutorialPhotoID && state.tutorialStep == .finish {
            let out = engine.finishTutorial(now: nowMs)
            syncStateAndApply(events: out.events, save: true)
            notices.show(GameStrings.text("tutorial.completedNotice"))
        }
        if photoQueue.isEmpty, let cardFestival = pendingFestivalCard {
            pendingFestivalCard = nil
            festivalCardModal = cardFestival
        } else if photoQueue.isEmpty, pendingLoftHousewarming {
            pendingLoftHousewarming = false
            showingLoftHousewarming = true
        } else {
            presentNextQueuedMilestoneIfPossible()
        }
    }

    // MARK: - Festival Actions

    func openFestivalSheet() {
        if shouldShowFestivalIntro {
            dismissFestivalIntro()
        }
        activeSheet = .festival
        audio.play(.tap, userInitiated: true)
    }

    func dismissFestivalIntro() {
        guard state.festival?.introShown == false else { return }
        let out = engine.markFestivalIntroShown(now: nowMs)
        syncStateAndApply(events: out.events, save: true)
    }

    @discardableResult
    func claimFestivalStation(_ step: Int) -> ClaimFestivalResult {
        let out = engine.claimFestivalStation(step: step, now: nowMs)
        guard case .claimed(let festival, _, _, let rewards, let completedAll) = out.value else {
            syncStateAndApply(events: out.events, save: false)
            return out.value
        }
        syncStateAndApply(events: out.events, save: true)
        audio.play(.place, userInitiated: true)
        var toastParts: [String] = []
        var grantedCard = false
        for granted in rewards {
            switch granted.reward {
            case .furniture(let id):
                if let coins = granted.coins {
                    toastParts.append(GameStrings.format("festival.toast.furnCoins", GameStrings.furnitureName(id), coins))
                } else if DiaryLayout.placement(of: id, in: state) == nil {
                    toastParts.append(GameStrings.format("festival.toast.furnStored", GameStrings.furnitureName(id)))
                } else {
                    toastParts.append(GameStrings.format("festival.toast.furnPlaced", GameStrings.furnitureName(id)))
                }
            case .treasure(let id):
                toastParts.append(GameStrings.format("festival.toast.treasure", GameStrings.treasureName(id)))
            case .photo:
                break
            case .card:
                grantedCard = true
            }
        }
        if let firstToast = toastParts.first {
            notices.show(firstToast)
        }
        if completedAll && grantedCard {
            if !photoQueue.isEmpty {
                pendingFestivalCard = festival
            } else {
                festivalCardModal = festival
            }
        }
        return out.value
    }

    func openFestivalCard(_ id: FestivalID) {
        if hasEntered { overlaysReady = true }
        pendingFestivalCard = nil
        festivalCardModal = id
        audio.play(.tap, userInitiated: true)
    }

    func dismissFestivalCardModal() {
        festivalCardModal = nil
        presentNextQueuedMilestoneIfPossible()
        checkDayMilestoneIfNeeded()
    }

    func dismissCurrentLevelUpModal() {
        guard !levelUpQueue.isEmpty else { return }
        levelUpQueue.removeFirst()
        presentNextQueuedMilestoneIfPossible()
    }

    func dismissCurrentStoryModal() {
        guard !storyQueue.isEmpty else { return }
        storyQueue.removeFirst()
        presentNextQueuedMilestoneIfPossible()
        checkDayMilestoneIfNeeded()
    }

    func showMilestone(_ id: MilestoneID) {
        if id == .loftDone {
            openLoftBeforeAfterPoster()
            return
        }
        if hasEntered { overlaysReady = true }
        pendingSeenDayMilestones = nil
        pendingMilestoneQueue.removeAll { $0 == id }
        milestoneModal = id
    }

    func markMilestonePresented(_ id: MilestoneID) {
        guard canPresentDayMilestone,
              !state.tutorialActive,
              milestoneModal == id else { return }
        if let pending = pendingSeenDayMilestones {
            guard pending.createdAt == state.createdAt, pending.milestone == id else { return }
            pendingSeenDayMilestones = nil
            let key = seenDayMilestonesStorageKey(for: state.createdAt)
            userDefaults.set(pending.seen.map(\.rawValue), forKey: key)
        } else if id.isDayMilestone {
            recordSingleDayMilestoneSeen(id)
        }
    }

    func dismissMilestoneModal() {
        if let current = milestoneModal {
            if let pending = pendingSeenDayMilestones,
               pending.createdAt == state.createdAt,
               pending.milestone == current {
                markMilestonePresented(current)
            } else if current.isDayMilestone, !state.tutorialActive {
                recordSingleDayMilestoneSeen(current)
            }
        }
        milestoneModal = nil
        presentNextQueuedMilestoneIfPossible()
        checkDayMilestoneIfNeeded()
    }

    func toggleOfflineNote() {
        guard offlineNoteID != nil else {
            purgeExpiredOfflineNote()
            return
        }
        isOfflineNoteExpanded.toggle()
    }

    private func purgeExpiredOfflineNote() {
        if offlineNoteID == nil, storedOfflineNote != nil || isOfflineNoteExpanded {
            storedOfflineNote = nil
            isOfflineNoteExpanded = false
        }
    }

    // MARK: - Ads

    private func tryPresentMaterialAd(for chain: MergeChain) {
        guard adsEnabled else {
            notices.show(GameStrings.text("workshop.noEnergyNotice"))
            return
        }
        if saveError != nil {
            notices.show(GameStrings.text("ad.saveFailedGuard"))
            return
        }
        guard canPresentAdOfferOverlay, activeAdOffer == nil, pendingAdStart == nil, pendingAdCompletions.isEmpty else { return }
        let pendingOrderIDs = Set(pendingOrderDeliveries.map(\.orderID))
        let out = engine.materialOfferFor(
            chain: chain,
            now: nowMs,
            reservedCells: reservedBoardCells,
            excludedOrderIDs: pendingOrderIDs
        ) { [weak self] _ in
            self?.adService.isReady(slot: .material) == true
        }
        guard let offer = out.value else {
            syncStateAndApply(events: out.events, save: false)
            notices.show(GameStrings.text("workshop.noEnergyNotice"))
            return
        }
        syncStateAndApply(events: out.events, save: true)
        presentAdOffer(.material(offer))
    }

    private func canStartPersistedAdPlayback(for offer: AdOffer) -> Bool {
        guard isLoaded,
              hasEntered,
              overlaysReady,
              isForeground,
              adsEnabled,
              !isDecorating,
              activeSheet == nil,
              currentPhotoModalID == nil,
              currentLevelUpModal == nil,
              currentStoryModal == nil,
              arrivalModal == nil,
              !showingAdoptionModal,
              milestoneModal == nil,
              festivalCardModal == nil else {
            return false
        }
        if case .material(let material) = offer {
            if activeScreen != .workshop {
                return false
            }
            if let orderID = material.orderID,
               pendingOrderDeliveries.contains(where: { $0.orderID == orderID }) {
                return false
            }
        }
        return true
    }

    private func presentAdOffer(_ offer: AdOffer) {
        retryableFailedAdOffer = nil
        let out = engine.offerShown(offer, now: nowMs)
        syncStateAndApply(events: out.events, save: true)
        activeAdOffer = offer
    }

    func refuseActiveAd() {
        guard let offer = activeAdOffer else { return }
        activeAdOffer = nil
        retryableFailedAdOffer = nil
        let out = engine.refuseAd(slot: offer.slot, now: nowMs)
        syncStateAndApply(events: out.events, save: true)
    }

    func watchActiveAd() {
        guard let offer = activeAdOffer,
              pendingAdStart == nil,
              pendingAdCompletions.isEmpty,
              !isPlayingAd else { return }
        if saveError != nil {
            activeAdOffer = nil
            releaseFailedOfferForRetry(offer)
            notices.show(GameStrings.text("ad.saveFailedGuard"))
            return
        }
        if let invalidReason = engine.wageOfferInvalidReason(offer, now: nowMs) {
            activeAdOffer = nil
            retryableFailedAdOffer = nil
            notices.show(GameStrings.text(invalidReason == .affordable ? "ad.wageAffordable" : "ad.wagePriceUp"))
            return
        }
        activeAdOffer = nil
        retryableFailedAdOffer = nil
        pendingAdStart = PendingAdStart(offer: offer, generation: stateGeneration)
        scheduleSave(force: true, resetBackoff: true)
    }

    private func releaseFailedOfferForRetry(_ offer: AdOffer, stashForImmediatePrompt: Bool = true) {
        let out = engine.releaseFailedOffer(offer, now: nowMs)
        syncStateAndApply(events: out.events, save: false)
        if stashForImmediatePrompt {
            retryableFailedAdOffer = offer
        }
    }

    private func restoreRetryableAdOfferIfEligible() {
        guard let failedOffer = retryableFailedAdOffer else { return }
        retryableFailedAdOffer = nil
        guard adsEnabled,
              canPresentAdOfferOverlay,
              activeAdOffer == nil,
              pendingAdStart == nil,
              pendingAdCompletions.isEmpty,
              adService.isReady(slot: failedOffer.slot) else {
            return
        }
        if case .material = failedOffer, activeScreen != .workshop {
            return
        }
        let pendingOrderIDs = Set(pendingOrderDeliveries.map(\.orderID))
        let out = engine.validateRetryableAdOffer(
            failedOffer,
            now: nowMs,
            reservedCells: reservedBoardCells,
            excludedOrderIDs: pendingOrderIDs
        )
        guard let refreshed = out.value else {
            syncStateAndApply(events: out.events, save: false)
            return
        }
        syncStateAndApply(events: out.events, save: false)
        presentAdOffer(refreshed)
    }

    private func beginPersistedAdPlayback(claimID: String, offer: AdOffer, generation: Int) {
        deferredAdRewardOffer = nil
        isPlayingAd = true
        audio.setAdPaused(true)
        Task { [weak self] in
            guard let self else { return }
            let result = await self.adService.play(slot: offer.slot) { [weak self] in
                self?.enqueueRewardCompletion(claimID: claimID, offer: offer, generation: generation)
            }
            self.isPlayingAd = false
            #if DEBUG
            self.playingMockAdSlot = nil
            #endif
            self.audio.setAdPaused(false)
            guard self.stateGeneration == generation else {
                self.deferredAdRewardOffer = nil
                return
            }
            self.presentNextQueuedMilestoneIfPossible()
            self.checkDayMilestoneIfNeeded()
            if result == .ended {
                self.enqueueRewardCompletion(claimID: claimID, offer: offer, generation: generation)
                if let deferred = self.deferredAdRewardOffer {
                    self.deferredAdRewardOffer = nil
                    self.presentAdRewardFeedback(for: deferred)
                }
            } else {
                let alreadyEarnedOrQueued = self.pendingAdCompletions.contains(where: { $0.claimID == claimID })
                    || self.state.ads.ledger.contains(where: { $0.id == claimID && $0.status == .granted })
                if alreadyEarnedOrQueued {
                    if let deferred = self.deferredAdRewardOffer {
                        self.deferredAdRewardOffer = nil
                        self.presentAdRewardFeedback(for: deferred)
                    }
                    return
                }
                let finishOut = self.engine.finishAd(claimID: claimID, result: result, now: self.nowMs)
                self.syncStateAndApply(events: finishOut.events, save: true)
                if result == .failed {
                    self.notices.show(GameStrings.text("ad.playFailed"))
                } else {
                    self.notices.show(GameStrings.text("ad.closedEarly"))
                }
            }
        }
    }

    private func enqueueRewardCompletion(claimID: String, offer: AdOffer, generation: Int) {
        guard stateGeneration == generation else { return }
        guard !pendingAdCompletions.contains(where: { $0.claimID == claimID }),
              state.ads.ledger.contains(where: { $0.id == claimID && $0.status == .pending }) else {
            return
        }
        pendingAdCompletions.append(
            PendingAdCompletion(claimID: claimID, offer: offer, result: .ended)
        )
        scheduleSave(force: true, resetBackoff: true)
    }

    private func presentAdRewardFeedback(for offer: AdOffer) {
        audio.play(.coins)
        switch offer {
        case .material(let m):
            notices.show(GameStrings.format("ad.rewardMaterials", m.count, GameStrings.itemName(m.item)))
        case .wage(let w):
            notices.show(GameStrings.format("ad.rewardCoins", w.amount))
        }
    }

    func openAdPrivacyOptions() async {
        let updated = await adService.presentPrivacyOptionsForm()
        isAdPrivacyOptionsRequired = adService.privacyOptionsRequired
        notices.show(GameStrings.text(updated ? "settings.adPrivacyUpdated" : "settings.adPrivacyUnavailable"))
    }

    #if DEBUG
    func finishMockAdPlayback(with result: AdPlayResult) {
        mockAdService?.complete(with: result)
    }
    #endif

    // MARK: - Settings & Debug Helpers

    func updateAudioSettings(_ newAudio: AudioSettings, commit: Bool) {
        var settings = state.settings
        settings.audio = newAudio
        let out = engine.updateSettings(settings, now: nowMs)
        syncStateAndApply(events: out.events, save: commit)
        reconcileAudio()
    }

    func updateLanguage(_ language: GameLanguage?) {
        var settings = state.settings
        settings.language = language
        let out = engine.updateSettings(settings, now: nowMs)
        syncStateAndApply(events: out.events, save: true)
        applyLanguagePreference()
    }

    func displayName(for catID: CatID) -> String {
        state.cats[catID]?.customName ?? GameStrings.defaultCatName(catID)
    }

    private func isCatNamePersisted(for catID: CatID, expected: String?) -> Bool {
        lastPersistedGeneration == stateGeneration
            && lastPersistedCatIDs.contains(catID)
            && lastPersistedCatNames[catID] == expected
    }

    func hasUnpersistedCatName(for catID: CatID) -> Bool {
        guard state.cats[catID] != nil else { return false }
        return !isCatNamePersisted(for: catID, expected: state.cats[catID]?.customName)
    }

    private func enqueueCatRename(
        _ catID: CatID,
        to rawName: String?
    ) -> (accepted: Bool, needsPersistence: Bool, requestID: UUID?) {
        let out = engine.renameCat(catID, to: rawName, now: nowMs)
        guard out.value else { return (false, false, nil) }
        let targetName = engine.state.cats[catID]?.customName
        if out.didMutate {
            cancelPendingCatRenames(for: catID)
            syncStateAndApply(events: out.events, save: false)
            // If no disk write is in flight and disk already holds the current generation with `targetName`
            // (e.g., reverting a failed rename back to the persisted default or previous name in the same save),
            // disk is already consistent even if storage is currently failing.
            if !isSaving && isCatNamePersisted(for: catID, expected: targetName) {
                emitCatRenameNotice(catID: catID, customName: targetName)
                return (true, false, nil)
            }
            let id = UUID()
            pendingCatRenames.append(
                PendingCatRename(id: id, catID: catID, targetName: targetName, generation: stateGeneration)
            )
            scheduleSave(force: true, resetBackoff: true)
            return (true, true, id)
        }
        if let existing = pendingCatRenames.first(where: {
            $0.catID == catID && $0.targetName == targetName && $0.generation == stateGeneration
        }) {
            if saveTask == nil {
                scheduleSave(force: true, resetBackoff: true)
            }
            return (true, true, existing.id)
        }
        if hasUnpersistedCatName(for: catID) {
            cancelPendingCatRenames(for: catID)
            let id = UUID()
            pendingCatRenames.append(
                PendingCatRename(id: id, catID: catID, targetName: targetName, generation: stateGeneration)
            )
            scheduleSave(force: true, resetBackoff: true)
            return (true, true, id)
        }
        return (true, false, nil)
    }

    @discardableResult
    func renameCat(_ catID: CatID, to rawName: String?) -> Bool {
        enqueueCatRename(catID, to: rawName).accepted
    }

    @discardableResult
    func saveCatRename(_ catID: CatID, to rawName: String?) async -> Bool {
        let result = enqueueCatRename(catID, to: rawName)
        guard result.accepted else { return false }
        guard result.needsPersistence, let requestID = result.requestID else { return true }
        // Fast path if the save loop already persisted synchronously or was superseded.
        guard pendingCatRenames.contains(where: { $0.id == requestID }) else {
            return isCatNamePersisted(for: catID, expected: state.cats[catID]?.customName)
        }
        return await withCheckedContinuation { continuation in
            guard let idx = pendingCatRenames.firstIndex(where: { $0.id == requestID }) else {
                continuation.resume(returning: isCatNamePersisted(for: catID, expected: state.cats[catID]?.customName))
                return
            }
            pendingCatRenames[idx].continuations.append(continuation)
        }
    }

    func resetProgress() {
        let previousCreatedAt = state.createdAt
        userDefaults.removeObject(forKey: seenDayMilestonesStorageKey(for: previousCreatedAt))
        stateGeneration &+= 1
        skinSelectionRevision &+= 1
        renovationSlotSelectionRevision.removeAll()
        roomNavigationRevision &+= 1
        pendingOrderDeliveries.removeAll()
        pendingSkinPurchases.removeAll()
        pendingFurniturePurchases.removeAll()
        pendingRenovationPurchases.removeAll()
        pendingAdStart = nil
        pendingAdCompletions.removeAll()
        deferredAdRewardOffer = nil
        retryableFailedAdOffer = nil
        expiredWishGuardGoal = nil
        let out = engine.resetProgress(now: nowMs)
        photoQueue.removeAll()
        levelUpQueue.removeAll()
        storyQueue.removeAll()
        pendingMilestoneQueue.removeAll()
        arrivalModal = nil
        showingAdoptionModal = false
        pendingSeenDayMilestones = nil
        milestoneModal = nil
        pendingFestivalCard = nil
        failAllPendingCatRenameContinuations(dropEntries: true)
        festivalCardModal = nil
        activeAdOffer = nil
        storedOfflineNote = nil
        isOfflineNoteExpanded = false
        invalidatedOfflineNoteToken = nil
        maxSeenDayKeyForOfflineNote = .min
        isDecorating = false
        selectedCatID = .primary
        activeScreen = .home
        activeRoom = .livingroom
        clearInteraction(for: .primary)
        clearInteraction(for: .xueqiu)
        xiaojuWalkTask?.cancel()
        xiaojuWalkTask = nil
        xiaojuWalk = nil
        xueqiuWalkTask?.cancel()
        xueqiuWalkTask = nil
        xueqiuWalk = nil
        xiaojuRoom = nil
        xiaojuSpots = Dictionary(uniqueKeysWithValues: RoomID.allCases.map { ($0, $0.defaultXiaojuSpot) })
        xueqiuCurrentRoom = nil
        xueqiuLastRoom = .livingroom
        xueqiuSpot = RoomID.defaultXueqiuSpot
        // Sync fresh Day-1 state BEFORE clearing `activeSheet` so `activeSheet.didSet`
        // cannot inspect the previous diary's elapsed days and re-queue an old milestone.
        syncStateAndApply(events: out.events, save: true, allowOutingReturnWalk: false)
        syncCatRooms(allowWalk: false)
        activeSheet = nil
        notices.show(GameStrings.text("settings.resetDone"))
    }

    // MARK: - Internals

    private func seenDayMilestonesStorageKey(for createdAt: Int64) -> String {
        "CatLife.seenDayMilestones.\(createdAt)"
    }

    private func recordSingleDayMilestoneSeen(_ id: MilestoneID) {
        guard id.isDayMilestone else { return }
        let reached = DiaryMilestones.reached(state, now: nowMs, calendar: calendar, balance: engine.balance)
        guard reached.contains(id) else { return }
        let key = seenDayMilestonesStorageKey(for: state.createdAt)
        let savedRaw = userDefaults.stringArray(forKey: key) ?? []
        let saved = savedRaw.compactMap(MilestoneID.init(rawValue:))
        guard !saved.contains(id) else { return }
        let merged = MilestoneID.dayMilestones.map(\.id).filter { saved.contains($0) || $0 == id }
        userDefaults.set(merged.map(\.rawValue), forKey: key)
    }

    private func checkDayMilestoneIfNeeded() {
        guard canPresentDayMilestone, !state.tutorialActive, milestoneModal == nil else { return }
        let key = seenDayMilestonesStorageKey(for: state.createdAt)
        let savedRaw = userDefaults.stringArray(forKey: key) ?? []
        let saved = savedRaw.compactMap(MilestoneID.init(rawValue:))
        let backfilled = DiaryMilestones.backfillSeenDays(
            state,
            now: nowMs,
            seen: saved,
            calendar: calendar,
            balance: engine.balance
        )
        if backfilled != saved {
            userDefaults.set(backfilled.map(\.rawValue), forKey: key)
        }
        let res = DiaryMilestones.nextDayMilestone(
            state,
            now: nowMs,
            seen: backfilled,
            calendar: calendar,
            balance: engine.balance
        )
        guard let show = res.show else { return }
        pendingSeenDayMilestones = (state.createdAt, show, res.seen)
        milestoneModal = show
    }

    private func presentNextQueuedMilestoneIfPossible() {
        guard isLoaded,
              hasEntered,
              overlaysReady,
              isForeground,
              !isVisitingFriend,
              activeScreen == .home,
              !state.tutorialActive,
              !isDecorating,
              activeSheet == nil,
              photoQueue.isEmpty,
              levelUpQueue.isEmpty,
              storyQueue.isEmpty,
              arrivalModal == nil,
              !showingAdoptionModal,
              festivalCardModal == nil,
              pendingFestivalCard == nil,
              !isAdPlaybackActive,
              milestoneModal == nil,
              !pendingMilestoneQueue.isEmpty else {
            return
        }
        milestoneModal = pendingMilestoneQueue.removeFirst()
    }

    private func syncStateAndApply(
        events: [DiaryGameEvent],
        save: Bool,
        allowOutingReturnWalk: Bool = true
    ) {
        let previousDayKey = state.dayKey
        let previousWish = state.home.wish
        let hadOuting = (state.home.outing != nil)
        let previouslyReached = Set(DiaryMilestones.reached(state, now: nowMs, calendar: calendar, balance: engine.balance))
        let nextState = engine.state
        let dayRolled = nextState.dayKey != previousDayKey
            || events.contains(where: { if case .dayStarted = $0 { return true } else { return false } })
        if dayRolled,
           let previousWish,
           !previousWish.completed,
           nextState.home.wish?.goal != previousWish.goal {
            switch previousWish.goal {
            case .play, .feed:
                expiredWishGuardGoal = previousWish.goal
            case .pet:
                expiredWishGuardGoal = nil
            }
        }
        state = nextState
        if dayRolled {
            let today = DayClock.dayKey(for: nowMs, calendar: calendar)
            maxSeenDayKeyForOfflineNote = max(maxSeenDayKeyForOfflineNote, max(state.dayKey, today))
            storedOfflineNote = nil
            isOfflineNoteExpanded = false
        } else {
            purgeExpiredOfflineNote()
        }
        applyCatNamesPreference()
        if selectedCatID == .xueqiu && state.cats[.xueqiu] == nil {
            selectedCatID = .primary
        }
        if case .orderDetail(let sheetOrder) = activeSheet {
            let orderStillLive = state.orders.active.contains(where: { $0.id == sheetOrder.id })
                || displayedWeekendOrder?.id == sheetOrder.id
                || displayedFestivalOrder?.id == sheetOrder.id
            if !orderStillLive {
                activeSheet = nil
            }
        }
        if case .material(let material) = activeAdOffer, let orderID = material.orderID {
            let orderStillLive = state.orders.active.contains(where: { $0.id == orderID })
                || state.orders.weekendOrder?.id == orderID
                || state.festival?.order?.id == orderID
            if !orderStillLive {
                activeAdOffer = nil
            }
        }
        for event in events {
            switch event {
            case .photoTaken(_, let photoID):
                if !photoQueue.contains(photoID) { photoQueue.append(photoID) }
                audio.play(.photo)
            case .levelUp(let cat, let level, let unlocks):
                if cat == .primary {
                    levelUpQueue.append(LevelUpModalItem(level: level, unlocks: unlocks))
                }
                audio.play(.levelUp)
            case .storyUnlocked(let story):
                if !storyQueue.contains(where: { $0.id == story.id }) {
                    storyQueue.append(story)
                }
            case .strayArrived(let trust, let ate):
                if trust == 0 {
                    notices.show(GameStrings.text("stray.arrival.peek"))
                } else if let ate {
                    notices.show(GameStrings.format("stray.arrival.ate", GameStrings.itemName(ate)))
                } else {
                    notices.show(GameStrings.text("stray.arrival.rain"))
                }
            case .wishCompleted(_, _, let bonusXP):
                notices.show(GameStrings.format("wish.completedNotice", bonusXP))
            case .homeVisited(let noteID):
                if let noteID, !state.tutorialActive {
                    let now = nowMs
                    let today = DayClock.dayKey(for: now, calendar: calendar)
                    maxSeenDayKeyForOfflineNote = max(maxSeenDayKeyForOfflineNote, max(state.dayKey, today))
                    if today == maxSeenDayKeyForOfflineNote {
                        let token = nextOfflineNoteToken
                        nextOfflineNoteToken &+= 1
                        storedOfflineNote = StoredOfflineNote(
                            token: token,
                            id: noteID,
                            dayKey: today,
                            receivedAtMs: now
                        )
                        isOfflineNoteExpanded = true
                    }
                }
            default:
                break
            }
        }
        if !state.tutorialActive,
           events.contains(where: {
               switch $0 {
               case .photoTaken: true
               case .levelUp(let cat, _, _): cat == .primary
               default: false
               }
           }) {
            let newlyReached = DiaryMilestones.reached(state, now: nowMs, calendar: calendar, balance: engine.balance)
                .filter { $0.usesPhotoCollageCard && !previouslyReached.contains($0) }
            for id in newlyReached where milestoneModal != id && !pendingMilestoneQueue.contains(id) {
                pendingMilestoneQueue.append(id)
            }
            presentNextQueuedMilestoneIfPossible()
        }
        // Any Home command (e.g. petting Xueqiu, ticking presence, or recalling) may settle a finished outing.
        if allowOutingReturnWalk,
           hadOuting,
           state.home.outing == nil,
           hasEntered,
           isForeground,
           activeScreen == .home,
           !isDecorating {
            syncCatRooms(allowWalk: false)
            if !isXiaojuOut && isXiaojuInActiveRoom && canXiaojuWander {
                arriveXiaoju(mode: .room)
            }
        }
        if save || dayRolled { scheduleSave() }
    }

    private func shouldAbortItemUseAfterMidnightWishChange(for goal: WishGoal) -> Bool {
        _ = refreshDayIfNeeded()
        guard let guardedGoal = expiredWishGuardGoal else { return false }
        expiredWishGuardGoal = nil
        guard guardedGoal == goal, state.home.wish?.goal != goal else {
            return false
        }
        notices.show(GameStrings.text("wish.refreshedAtMidnight"))
        audio.play(.tap, userInitiated: true)
        return true
    }

    private func scheduleSave(force: Bool = false, resetBackoff: Bool = false) {
        if resetBackoff {
            saveRetry.succeeded()
        }
        if !force, saveRetry.failures > 0, !saveRetry.permitsAutomaticAttempt(at: clock()) {
            if retryTask == nil, saveRetry.failures < SaveRetryState.maximumAutomaticAttempts {
                scheduleAutomaticSaveRetry()
            }
            return
        }
        retryTask?.cancel()
        retryTask = nil
        saveNeedsWrite = true
        guard saveTask == nil else { return }
        startSaveLoop()
    }

    private func selectUnreservedCells(for items: [MergeItem], excluding alreadyReserved: Set<Int>) -> [Int]? {
        var used = alreadyReserved
        var chosen: [Int] = []
        for needed in items {
            guard let idx = state.board.cells.indices.first(where: { cellIdx in
                !used.contains(cellIdx) && state.board.cells[cellIdx] == needed
            }) else {
                return nil
            }
            used.insert(idx)
            chosen.append(idx)
        }
        return chosen
    }

    private func persist(_ snapshot: DiaryGameState, now: Date, generation: Int) async throws {
        try await repository.save(snapshot, now: now)
        hasPersistedOwnSave = true
        let savedAt = await repository.lastSavedAt ?? now
        if stateGeneration == generation {
            lastPersistedAt = savedAt
            lastPersistedCatIDs = Set(snapshot.cats.keys)
            lastPersistedCatNames = Self.customCatNames(in: snapshot)
            lastPersistedGeneration = generation
            fulfillPersistedCatRenames(in: snapshot, generation: generation)
        }
    }

    private func startSaveLoop() {
        isSaving = true
        saveTask = Task { [weak self] in
            guard let self else { return }
            while self.pendingAdStart != nil
                || !self.pendingAdCompletions.isEmpty
                || !self.pendingOrderDeliveries.isEmpty
                || !self.pendingSkinPurchases.isEmpty
                || !self.pendingFurniturePurchases.isEmpty
                || !self.pendingRenovationPurchases.isEmpty
                || self.saveNeedsWrite {
                let generation = self.stateGeneration
                let now = self.clock()
                let saveNowMs = DayClock.epochMs(now)
                var failedAdStartOffer: AdOffer? = nil
                do {
                    if let completion = self.pendingAdCompletions.first {
                        self.saveNeedsWrite = false
                        let baseState = self.state
                        let candidateEngine = self.engine.cloned()
                        let finishOut = candidateEngine.finishAd(
                            claimID: completion.claimID,
                            result: completion.result,
                            now: saveNowMs
                        )
                        if finishOut.value {
                            try await self.persist(candidateEngine.state, now: now, generation: generation)
                            guard self.stateGeneration == generation else { continue }
                            if self.pendingAdCompletions.first == completion {
                                self.pendingAdCompletions.removeFirst()
                            }
                            self.commitSavedAdCompletion(
                                completion: completion,
                                baseState: baseState,
                                candidateEngine: candidateEngine,
                                saveNowMs: saveNowMs,
                                commitEvents: finishOut.events
                            )
                        } else {
                            if self.pendingAdCompletions.first == completion {
                                self.pendingAdCompletions.removeFirst()
                            }
                            try await self.persist(self.state, now: now, generation: generation)
                        }
                    } else if let adStart = self.pendingAdStart {
                        var hadPendingWrite = self.saveNeedsWrite
                        self.pendingAdStart = nil
                        self.saveNeedsWrite = false
                        self.isPreparingAdStart = true
                        defer { self.isPreparingAdStart = false }

                        guard adStart.generation == generation else {
                            if hadPendingWrite {
                                try await self.persist(self.state, now: now, generation: generation)
                            }
                            self.saveRetry.succeeded()
                            self.saveError = nil
                            continue
                        }

                        failedAdStartOffer = adStart.offer
                        var persistedClaimID: String?
                        var shouldReleaseOfferForRetry = false
                        var wrotePendingClaimToDisk = false

                        while self.stateGeneration == generation {
                            let attemptNow = self.clock()
                            let attemptNowMs = DayClock.epochMs(attemptNow)

                            guard self.canStartPersistedAdPlayback(for: adStart.offer) else {
                                shouldReleaseOfferForRetry = true
                                break
                            }
                            if let invalidReason = self.engine.wageOfferInvalidReason(adStart.offer, now: attemptNowMs) {
                                self.notices.show(GameStrings.text(invalidReason == .affordable ? "ad.wageAffordable" : "ad.wagePriceUp"))
                                break
                            }
                            guard self.adService.isReady(slot: adStart.offer.slot) else {
                                shouldReleaseOfferForRetry = true
                                self.notices.show(GameStrings.text("ad.unavailable"))
                                break
                            }

                            let baseState = self.state
                            let candidateEngine = self.engine.cloned()
                            let startOut = candidateEngine.startAd(offer: adStart.offer, now: attemptNowMs)
                            guard let claimID = startOut.value else {
                                self.notices.show(GameStrings.text("ad.unavailable"))
                                break
                            }

                            try await self.persist(candidateEngine.state, now: attemptNow, generation: generation)
                            wrotePendingClaimToDisk = true
                            guard self.stateGeneration == generation else { break }

                            if self.state == baseState {
                                guard self.canStartPersistedAdPlayback(for: adStart.offer) else {
                                    shouldReleaseOfferForRetry = true
                                    break
                                }
                                if let postInvalid = self.engine.wageOfferInvalidReason(adStart.offer, now: self.nowMs) {
                                    self.notices.show(GameStrings.text(postInvalid == .affordable ? "ad.wageAffordable" : "ad.wagePriceUp"))
                                    break
                                }
                                guard self.adService.isReady(slot: adStart.offer.slot) else {
                                    shouldReleaseOfferForRetry = true
                                    self.notices.show(GameStrings.text("ad.unavailable"))
                                    break
                                }
                                let currentAdConfig = self.engine.adConfig
                                let currentOverride = self.engine.festivalOverride
                                self.engine = candidateEngine
                                self.engine.adConfig = currentAdConfig
                                self.engine.festivalOverride = currentOverride
                                self.syncStateAndApply(events: startOut.events, save: false)
                                persistedClaimID = claimID
                                break
                            }
                            // Player or lifecycle mutated state during the async write:
                            // never overwrite `self.state`; loop and re-apply `startAd` onto the latest state.
                            hadPendingWrite = true
                        }

                        guard self.stateGeneration == generation else { continue }
                        if let persistedClaimID {
                            failedAdStartOffer = nil
                            self.saveRetry.succeeded()
                            self.saveError = nil
                            self.beginPersistedAdPlayback(
                                claimID: persistedClaimID,
                                offer: adStart.offer,
                                generation: generation
                            )
                        } else {
                            failedAdStartOffer = nil
                            if shouldReleaseOfferForRetry {
                                self.releaseFailedOfferForRetry(adStart.offer, stashForImmediatePrompt: false)
                            }
                            if hadPendingWrite || wrotePendingClaimToDisk || shouldReleaseOfferForRetry {
                                let rollbackSnapshot = self.state
                                try await self.persist(rollbackSnapshot, now: self.clock(), generation: generation)
                                if self.state != rollbackSnapshot {
                                    self.saveNeedsWrite = true
                                }
                            }
                            self.saveRetry.succeeded()
                            self.saveError = nil
                        }
                        continue
                    } else if let delivery = self.pendingOrderDeliveries.first {
                        self.saveNeedsWrite = false
                        let baseState = self.state
                        let candidateEngine = self.engine.cloned()
                        if delivery.isWeekend {
                            let out = candidateEngine.deliverWeekendOrder(
                                expectedID: delivery.orderID,
                                fallbackOrder: delivery.weekendOrder,
                                preferredCells: delivery.reservedCells,
                                now: saveNowMs
                            )
                            if case .delivered(let deliveredWeekend, let wage, let gift, _) = out.value {
                                try await self.persist(candidateEngine.state, now: now, generation: generation)
                                guard self.stateGeneration == generation else { continue }
                                self.pendingOrderDeliveries.removeAll { $0.orderID == delivery.orderID }
                                self.commitSavedWeekendDelivery(
                                    delivery: delivery,
                                    deliveredOrder: deliveredWeekend,
                                    baseState: baseState,
                                    candidateEngine: candidateEngine,
                                    commitEvents: out.events,
                                    wage: wage,
                                    gift: gift,
                                    saveNowMs: saveNowMs
                                )
                            } else {
                                self.pendingOrderDeliveries.removeAll { $0.orderID == delivery.orderID }
                                try await self.persist(self.state, now: now, generation: generation)
                            }
                        } else if delivery.isFestival {
                            let out = candidateEngine.deliverFestivalOrder(
                                expectedID: delivery.orderID,
                                fallbackOrder: delivery.festivalOrder,
                                preferredCells: delivery.reservedCells,
                                now: saveNowMs
                            )
                            if case .delivered(let deliveredFestival, let wage, let gift, _) = out.value {
                                try await self.persist(candidateEngine.state, now: now, generation: generation)
                                guard self.stateGeneration == generation else { continue }
                                self.pendingOrderDeliveries.removeAll { $0.orderID == delivery.orderID }
                                self.commitSavedFestivalDelivery(
                                    delivery: delivery,
                                    deliveredOrder: deliveredFestival,
                                    baseState: baseState,
                                    candidateEngine: candidateEngine,
                                    commitEvents: out.events,
                                    wage: wage,
                                    gift: gift,
                                    saveNowMs: saveNowMs
                                )
                            } else {
                                self.pendingOrderDeliveries.removeAll { $0.orderID == delivery.orderID }
                                try await self.persist(self.state, now: now, generation: generation)
                            }
                        } else {
                            let out = candidateEngine.deliverOrder(
                                orderID: delivery.orderID,
                                preferredCells: delivery.reservedCells,
                                now: saveNowMs
                            )
                            if case .delivered(let deliveredOrder, let wage, let gift, _, let replacement) = out.value.result {
                                try await self.persist(candidateEngine.state, now: now, generation: generation)
                                guard self.stateGeneration == generation else { continue }
                                self.pendingOrderDeliveries.removeAll { $0.orderID == delivery.orderID }
                                self.commitSavedOrderDelivery(
                                    delivery: delivery,
                                    baseState: baseState,
                                    candidateEngine: candidateEngine,
                                    commitEvents: out.events,
                                    wage: wage,
                                    gift: gift,
                                    replacement: replacement,
                                    saveNowMs: saveNowMs
                                )
                                self.saveRetry.succeeded()
                                self.saveError = nil
                                await self.presentPersistedWageOfferIfEligible(
                                    for: deliveredOrder,
                                    generation: generation,
                                    floorNowMs: saveNowMs
                                )
                            } else {
                                self.pendingOrderDeliveries.removeAll { $0.orderID == delivery.orderID }
                                try await self.persist(self.state, now: now, generation: generation)
                            }
                        }
                    } else if let skinPurchase = self.pendingSkinPurchases.first {
                        let hadPendingWrite = self.saveNeedsWrite
                        self.saveNeedsWrite = false
                        let baseState = self.state
                        let shouldEquipAtSave = skinPurchase.selectionRevision == self.skinSelectionRevision
                        let candidateEngine = self.engine.cloned()
                        let out = candidateEngine.buyRoomSkin(
                            id: skinPurchase.skinID,
                            quoted: skinPurchase.quotedPrice,
                            equip: shouldEquipAtSave,
                            now: saveNowMs
                        )
                        switch out.value {
                        case .applied(let skin, let price):
                            try await self.persist(candidateEngine.state, now: now, generation: generation)
                            guard self.stateGeneration == generation else { continue }
                            self.pendingSkinPurchases.removeAll { $0.skinID == skinPurchase.skinID }
                            self.commitSavedSkinPurchase(
                                purchase: skinPurchase,
                                skin: skin,
                                price: price,
                                equippedAtSave: shouldEquipAtSave,
                                baseState: baseState,
                                candidateEngine: candidateEngine,
                                commitEvents: out.events,
                                saveNowMs: saveNowMs
                            )
                        case .priceChanged(let currentPrice):
                            self.pendingSkinPurchases.removeAll { $0.skinID == skinPurchase.skinID }
                            self.notices.show(GameStrings.format("shop.priceChanged", currentPrice))
                            if hadPendingWrite {
                                try await self.persist(self.state, now: now, generation: generation)
                            }
                        case .notEnoughCoins:
                            self.pendingSkinPurchases.removeAll { $0.skinID == skinPurchase.skinID }
                            let currentPrice = self.currentSkinPrice(skinPurchase.skinID)
                            self.notices.show(GameStrings.format("shop.shortCoins", max(0, currentPrice - self.availableCoinsForPurchase)))
                            if hadPendingWrite {
                                try await self.persist(self.state, now: now, generation: generation)
                            }
                        case .themeLocked(let lv):
                            self.pendingSkinPurchases.removeAll { $0.skinID == skinPurchase.skinID }
                            self.notices.show(GameStrings.format("shop.themeLocked", lv))
                            if hadPendingWrite {
                                try await self.persist(self.state, now: now, generation: generation)
                            }
                        case .owned, .notOwned:
                            self.pendingSkinPurchases.removeAll { $0.skinID == skinPurchase.skinID }
                            if hadPendingWrite {
                                try await self.persist(self.state, now: now, generation: generation)
                            }
                        }
                    } else if let furniturePurchase = self.pendingFurniturePurchases.first {
                        let hadPendingWrite = self.saveNeedsWrite
                        self.saveNeedsWrite = false
                        let baseState = self.state
                        let candidateEngine = self.engine.cloned()
                        let buyOut = candidateEngine.buyFurniture(
                            id: furniturePurchase.furnitureID,
                            quoted: furniturePurchase.quotedPrice,
                            now: saveNowMs
                        )
                        switch buyOut.value {
                        case .bought(let furniture, let price):
                            let settleOut = candidateEngine.settleNewFurniture(now: saveNowMs)
                            try await self.persist(candidateEngine.state, now: now, generation: generation)
                            guard self.stateGeneration == generation else { continue }
                            self.pendingFurniturePurchases.removeAll { $0.furnitureID == furniturePurchase.furnitureID }
                            self.commitSavedFurniturePurchase(
                                furniture: furniture,
                                price: price,
                                baseState: baseState,
                                candidateEngine: candidateEngine,
                                commitEvents: buyOut.events + settleOut.events,
                                saveNowMs: saveNowMs
                            )
                        case .priceChanged(let currentPrice):
                            self.pendingFurniturePurchases.removeAll { $0.furnitureID == furniturePurchase.furnitureID }
                            self.notices.show(GameStrings.format("shop.priceChanged", currentPrice))
                            if hadPendingWrite {
                                try await self.persist(self.state, now: now, generation: generation)
                            }
                        case .notEnoughCoins:
                            self.pendingFurniturePurchases.removeAll { $0.furnitureID == furniturePurchase.furnitureID }
                            let wishOut = self.engine.setWishlist(furniturePurchase.furnitureID, now: saveNowMs)
                            self.syncStateAndApply(events: wishOut.events, save: false)
                            self.notices.show(GameStrings.format("shop.wishlistPinned", GameStrings.furnitureName(furniturePurchase.furnitureID)))
                            try await self.persist(self.state, now: now, generation: generation)
                        case .roomLocked(let room):
                            self.pendingFurniturePurchases.removeAll { $0.furnitureID == furniturePurchase.furnitureID }
                            let lv = DiaryProgression.unlockLevel(for: .room(room), balance: self.engine.balance)
                            self.notices.show(GameStrings.format("room.lockedNotice", lv))
                            if hadPendingWrite {
                                try await self.persist(self.state, now: now, generation: generation)
                            }
                        case .themeLocked(let lv):
                            self.pendingFurniturePurchases.removeAll { $0.furnitureID == furniturePurchase.furnitureID }
                            self.notices.show(GameStrings.format("shop.themeLocked", lv))
                            if hadPendingWrite {
                                try await self.persist(self.state, now: now, generation: generation)
                            }
                        case .xueqiuLevel(let lv):
                            self.pendingFurniturePurchases.removeAll { $0.furnitureID == furniturePurchase.furnitureID }
                            self.notices.show(GameStrings.format("shop.xueqiuLocked", lv))
                            if hadPendingWrite {
                                try await self.persist(self.state, now: now, generation: generation)
                            }
                        case .owned, .notForSale:
                            self.pendingFurniturePurchases.removeAll { $0.furnitureID == furniturePurchase.furnitureID }
                            if hadPendingWrite {
                                try await self.persist(self.state, now: now, generation: generation)
                            }
                        }
                    } else if let renoPurchase = self.pendingRenovationPurchases.first {
                        let hadPendingWrite = self.saveNeedsWrite
                        self.saveNeedsWrite = false
                        let baseState = self.state
                        let slot = renoPurchase.styleID.slot
                        let shouldEquipAtSave = renoPurchase.slotSelectionRevision == self.renovationSlotSelectionRevision[slot, default: 0]
                        let candidateEngine = self.engine.cloned()
                        let buyOut = candidateEngine.buyRenovation(
                            id: renoPurchase.styleID,
                            equip: shouldEquipAtSave,
                            now: saveNowMs
                        )
                        switch buyOut.value {
                        case .bought(let slot, let styleID, _, _, let allCompleted, _):
                            try await self.persist(candidateEngine.state, now: now, generation: generation)
                            guard self.stateGeneration == generation else { continue }
                            self.pendingRenovationPurchases.removeAll { $0.styleID == renoPurchase.styleID }
                            self.commitSavedRenovationPurchase(
                                purchase: renoPurchase,
                                slot: slot,
                                styleID: styleID,
                                allCompleted: allCompleted,
                                equippedAtSave: shouldEquipAtSave,
                                baseState: baseState,
                                candidateEngine: candidateEngine,
                                commitEvents: buyOut.events,
                                saveNowMs: saveNowMs
                            )
                        case .failed:
                            self.pendingRenovationPurchases.removeAll { $0.styleID == renoPurchase.styleID }
                            if hadPendingWrite {
                                try await self.persist(self.state, now: now, generation: generation)
                            }
                        }
                    } else {
                        self.saveNeedsWrite = false
                        let snapshot = self.state
                        try await self.persist(snapshot, now: now, generation: generation)
                    }
                    self.saveRetry.succeeded()
                    self.saveError = nil
                } catch {
                    self.saveNeedsWrite = false
                    let hadAutomaticAttemptLeft = self.saveRetry.failures < SaveRetryState.maximumAutomaticAttempts
                    _ = self.saveRetry.failed(at: now)
                    if hadAutomaticAttemptLeft {
                        self.saveError = GameStrings.text("save.writeFailed")
                        self.scheduleAutomaticSaveRetry()
                    } else {
                        self.saveError = GameStrings.text("save.writeFailedManual")
                    }
                    self.failAllPendingCatRenameContinuations(dropEntries: false)
                    if let failedOffer = failedAdStartOffer {
                        self.releaseFailedOfferForRetry(failedOffer, stashForImmediatePrompt: true)
                        self.notices.show(GameStrings.text("ad.saveFailedGuard"))
                    }
                    break
                }
            }
            self.saveTask = nil
            self.isSaving = false
            self.settleRemainingCatRenameContinuations()
            if self.saveError == nil, self.retryableFailedAdOffer != nil {
                self.restoreRetryableAdOfferIfEligible()
            }
        }
    }

    private func commitSavedAdCompletion(
        completion: PendingAdCompletion,
        baseState: DiaryGameState,
        candidateEngine: DiaryGameEngine,
        saveNowMs: Int64,
        commitEvents: [DiaryGameEvent]
    ) {
        let commitNowMs = max(saveNowMs, max(self.state.updatedAt, self.nowMs))
        var granted = true
        if self.state == baseState && commitNowMs == saveNowMs {
            let currentAdConfig = self.engine.adConfig
            let currentOverride = self.engine.festivalOverride
            self.engine = candidateEngine
            self.engine.adConfig = currentAdConfig
            self.engine.festivalOverride = currentOverride
            self.syncStateAndApply(events: commitEvents, save: false)
        } else {
            let liveOut = self.engine.finishAd(
                claimID: completion.claimID,
                result: completion.result,
                now: commitNowMs
            )
            granted = liveOut.value
            self.syncStateAndApply(events: liveOut.events, save: false)
            if granted {
                self.saveNeedsWrite = true
            }
        }
        guard granted else { return }
        if self.isPlayingAd {
            self.deferredAdRewardOffer = completion.offer
        } else {
            self.presentAdRewardFeedback(for: completion.offer)
        }
    }

    private func commitSavedWeekendDelivery(
        delivery: PendingOrderDelivery,
        deliveredOrder: CustomerOrder,
        baseState: DiaryGameState,
        candidateEngine: DiaryGameEngine,
        commitEvents: [DiaryGameEvent],
        wage: Int,
        gift: FurnitureID?,
        saveNowMs: Int64
    ) {
        let commitNowMs = max(saveNowMs, max(self.state.updatedAt, self.nowMs))
        var finalWage = wage
        var finalGift = gift

        if self.state == baseState {
            let currentAdConfig = self.engine.adConfig
            self.engine = candidateEngine
            self.engine.adConfig = currentAdConfig
            let dayOut = self.engine.refreshDay(now: commitNowMs)
            if dayOut.didMutate {
                self.syncStateAndApply(events: commitEvents + dayOut.events, save: false)
                self.saveNeedsWrite = true
            } else {
                self.syncStateAndApply(events: commitEvents, save: false)
            }
        } else {
            let liveOut = self.engine.deliverWeekendOrder(
                expectedID: delivery.orderID,
                fallbackOrder: deliveredOrder,
                preferredCells: delivery.reservedCells,
                now: commitNowMs
            )
            guard case .delivered(_, let liveWage, let liveGift, _) = liveOut.value else { return }
            finalWage = liveWage
            finalGift = liveGift
            self.syncStateAndApply(events: liveOut.events, save: false)
            self.saveNeedsWrite = true
        }

        if case .orderDetail(let sheetOrder) = self.activeSheet, sheetOrder.id == delivery.orderID {
            self.activeSheet = nil
        }
        self.audio.play(.coins, userInitiated: true)
        self.notices.show(GameStrings.format("weekend.delivered", finalWage))
        if let finalGift {
            self.notices.show(GameStrings.format("order.customerGift", GameStrings.furnitureName(finalGift)))
        }
    }

    private func commitSavedFestivalDelivery(
        delivery: PendingOrderDelivery,
        deliveredOrder: CustomerOrder,
        baseState: DiaryGameState,
        candidateEngine: DiaryGameEngine,
        commitEvents: [DiaryGameEvent],
        wage: Int,
        gift: FurnitureID?,
        saveNowMs: Int64
    ) {
        let commitNowMs = max(saveNowMs, max(self.state.updatedAt, self.nowMs))
        var finalWage = wage
        var finalGift = gift

        if self.state == baseState {
            let currentAdConfig = self.engine.adConfig
            let currentOverride = self.engine.festivalOverride
            self.engine = candidateEngine
            self.engine.adConfig = currentAdConfig
            self.engine.festivalOverride = currentOverride
            let dayOut = self.engine.refreshDay(now: commitNowMs)
            if dayOut.didMutate {
                self.syncStateAndApply(events: commitEvents + dayOut.events, save: false)
                self.saveNeedsWrite = true
            } else {
                self.syncStateAndApply(events: commitEvents, save: false)
            }
        } else {
            let liveOut = self.engine.deliverFestivalOrder(
                expectedID: delivery.orderID,
                fallbackOrder: deliveredOrder,
                preferredCells: delivery.reservedCells,
                now: commitNowMs
            )
            guard case .delivered(_, let liveWage, let liveGift, _) = liveOut.value else { return }
            finalWage = liveWage
            finalGift = liveGift
            self.syncStateAndApply(events: liveOut.events, save: false)
            self.saveNeedsWrite = true
        }

        if case .orderDetail(let sheetOrder) = self.activeSheet, sheetOrder.id == delivery.orderID {
            self.activeSheet = nil
        }
        self.audio.play(.coins, userInitiated: true)
        self.notices.show(
            GameStrings.format(
                "festival.christmas.orderDelivered",
                finalWage,
                engine.balance.festival.points.festivalOrder
            )
        )
        if let finalGift {
            self.notices.show(GameStrings.format("order.customerGift", GameStrings.furnitureName(finalGift)))
        }
    }

    private func commitSavedSkinPurchase(
        purchase: PendingSkinPurchase,
        skin: RoomSkinID,
        price: Int,
        equippedAtSave: Bool,
        baseState: DiaryGameState,
        candidateEngine: DiaryGameEngine,
        commitEvents: [DiaryGameEvent],
        saveNowMs: Int64
    ) {
        let commitNowMs = max(saveNowMs, max(self.state.updatedAt, self.nowMs))
        let shouldEquipNow = purchase.selectionRevision == self.skinSelectionRevision
        if self.state == baseState && shouldEquipNow == equippedAtSave {
            let currentAdConfig = self.engine.adConfig
            self.engine = candidateEngine
            self.engine.adConfig = currentAdConfig
            let dayOut = self.engine.refreshDay(now: commitNowMs)
            if dayOut.didMutate {
                self.syncStateAndApply(events: commitEvents + dayOut.events, save: false)
                self.saveNeedsWrite = true
            } else {
                self.syncStateAndApply(events: commitEvents, save: false)
            }
        } else {
            let liveOut = self.engine.buyRoomSkin(
                id: skin,
                committedPrice: price,
                equip: shouldEquipNow,
                now: commitNowMs
            )
            guard case .applied = liveOut.value else { return }
            self.syncStateAndApply(events: liveOut.events, save: false)
            self.saveNeedsWrite = true
        }
        self.audio.play(.purchase, userInitiated: true)
        let noticeKey = shouldEquipNow ? "shop.skinAppliedNotice" : "shop.skinBoughtNotice"
        self.notices.show(GameStrings.format(noticeKey, GameStrings.roomSkinName(skin)))
    }

    private func commitSavedFurniturePurchase(
        furniture: FurnitureID,
        price: Int,
        baseState: DiaryGameState,
        candidateEngine: DiaryGameEngine,
        commitEvents: [DiaryGameEvent],
        saveNowMs: Int64
    ) {
        let commitNowMs = max(saveNowMs, max(self.state.updatedAt, self.nowMs))
        if self.state == baseState {
            let currentAdConfig = self.engine.adConfig
            self.engine = candidateEngine
            self.engine.adConfig = currentAdConfig
            let dayOut = self.engine.refreshDay(now: commitNowMs)
            if dayOut.didMutate {
                self.syncStateAndApply(events: commitEvents + dayOut.events, save: false)
                self.saveNeedsWrite = true
            } else {
                self.syncStateAndApply(events: commitEvents, save: false)
            }
        } else {
            let liveBuy = self.engine.buyFurniture(
                id: furniture,
                committedPrice: price,
                now: commitNowMs
            )
            guard case .bought = liveBuy.value else { return }
            let liveSettle = self.engine.settleNewFurniture(now: commitNowMs)
            self.syncStateAndApply(events: liveBuy.events + liveSettle.events, save: false)
            self.saveNeedsWrite = true
        }
        self.audio.play(.purchase, userInitiated: true)
        self.notices.show(GameStrings.format("shop.boughtNotice", GameStrings.furnitureName(furniture)))
        if self.activeSheet == .shop {
            self.activeSheet = nil
        }
        if let def = DiaryCatalog.furnitureDef(furniture) {
            self.transitionToRoom(def.room, playTapAudio: false)
        }
    }

    private func commitSavedRenovationPurchase(
        purchase: PendingRenovationPurchase,
        slot: RenoSlot,
        styleID: RenoStyleID,
        allCompleted: Bool,
        equippedAtSave: Bool,
        baseState: DiaryGameState,
        candidateEngine: DiaryGameEngine,
        commitEvents: [DiaryGameEvent],
        saveNowMs: Int64
    ) {
        let commitNowMs = max(saveNowMs, max(self.state.updatedAt, self.nowMs))
        let shouldEquipNow = purchase.slotSelectionRevision == self.renovationSlotSelectionRevision[slot, default: 0]
        let shouldNavigateToLoft = purchase.roomNavigationRevision == self.roomNavigationRevision
        var resolvedAllCompleted = allCompleted
        if self.state == baseState && shouldEquipNow == equippedAtSave {
            let currentAdConfig = self.engine.adConfig
            self.engine = candidateEngine
            self.engine.adConfig = currentAdConfig
            let dayOut = self.engine.refreshDay(now: commitNowMs)
            if dayOut.didMutate {
                self.syncStateAndApply(events: commitEvents + dayOut.events, save: false)
                self.saveNeedsWrite = true
            } else {
                self.syncStateAndApply(events: commitEvents, save: false)
            }
        } else {
            let liveBuy = self.engine.buyRenovation(id: styleID, equip: shouldEquipNow, now: commitNowMs)
            guard case .bought(_, _, _, _, let liveAllCompleted, _) = liveBuy.value else { return }
            resolvedAllCompleted = liveAllCompleted
            self.syncStateAndApply(events: liveBuy.events, save: false)
            self.saveNeedsWrite = true
        }
        if shouldNavigateToLoft {
            if self.activeSheet == .renovation {
                self.activeSheet = nil
            }
            if self.activeRoom != .loft && self.isLoftUnlocked {
                self.selectRoom(.loft)
            }
        }
        if shouldEquipNow && self.activeRoom == .loft {
            self.triggerRenovationFlash(slot: slot)
        }
        self.audio.play(resolvedAllCompleted ? .levelUp : .purchase, userInitiated: true)
        if resolvedAllCompleted {
            self.notices.show(GameStrings.text("reno.allCompletedNotice"))
            if self.photoQueue.isEmpty {
                self.showingLoftHousewarming = true
            } else {
                self.pendingLoftHousewarming = true
            }
        } else {
            let noticeKey = shouldEquipNow ? "reno.boughtNotice" : "reno.purchasedOnlyNotice"
            self.notices.show(GameStrings.format(noticeKey, GameStrings.renoStyleName(styleID)))
        }
        if shouldEquipNow, self.activeRoom == .loft, self.sceneLight != .night, self.isXiaojuInRoom(.loft) {
            self.showBubble(key: "reno.reaction.\(slot.rawValue)", for: .xiaoju)
            self.transientCatPose = .happy
            Task { @MainActor [weak self] in
                try? await Task.sleep(for: .milliseconds(1_200))
                if self?.transientCatPose == .happy {
                    self?.transientCatPose = nil
                }
            }
        }
    }

    private func commitSavedOrderDelivery(
        delivery: PendingOrderDelivery,
        baseState: DiaryGameState,
        candidateEngine: DiaryGameEngine,
        commitEvents: [DiaryGameEvent],
        wage: Int,
        gift: FurnitureID?,
        replacement: CustomerOrder,
        saveNowMs: Int64
    ) {
        let commitNowMs = max(saveNowMs, max(self.state.updatedAt, self.nowMs))
        var finalWage = wage
        var finalGift = gift

        if self.state == baseState {
            let currentAdConfig = self.engine.adConfig
            self.engine = candidateEngine
            self.engine.adConfig = currentAdConfig
            let dayOut = self.engine.refreshDay(now: commitNowMs)
            if dayOut.didMutate {
                self.syncStateAndApply(events: commitEvents + dayOut.events, save: false)
                self.saveNeedsWrite = true
            } else {
                self.syncStateAndApply(events: commitEvents, save: false)
            }
        } else {
            let liveOut = self.engine.deliverOrder(
                orderID: delivery.orderID,
                preferredCells: delivery.reservedCells,
                fixedReplacement: replacement,
                now: commitNowMs
            )
            guard case .delivered(_, let liveWage, let liveGift, _, _) = liveOut.value.result else { return }
            finalWage = liveWage
            finalGift = liveGift
            self.syncStateAndApply(events: liveOut.events, save: false)
            self.saveNeedsWrite = true
        }

        if case .orderDetail(let sheetOrder) = self.activeSheet, sheetOrder.id == delivery.orderID {
            self.activeSheet = nil
        }
        self.audio.play(.coins, userInitiated: true)
        self.notices.show(GameStrings.format("order.deliveredCoins", finalWage))
        if let finalGift {
            self.notices.show(GameStrings.format("order.customerGift", GameStrings.furnitureName(finalGift)))
        }
    }

    private func presentPersistedWageOfferIfEligible(
        for deliveredOrder: CustomerOrder,
        generation: Int,
        floorNowMs: Int64
    ) async {
        var attempts = 0
        var wroteUnshownOfferToDisk = false

        while attempts < 2 {
            attempts += 1
            guard self.stateGeneration == generation,
                  self.canPresentAdOfferOverlay,
                  self.adsEnabled,
                  self.activeAdOffer == nil,
                  self.pendingAdCompletions.isEmpty,
                  self.adService.isReady(slot: .wage) else {
                break
            }
            let offerNowMs = max(floorNowMs, max(self.state.updatedAt, self.nowMs))
            let baseState = self.state
            let offerEngine = self.engine.cloned()
            _ = offerEngine.refreshDay(now: offerNowMs)
            guard let bonus = DiaryAds.wageOffer(
                offerEngine.state,
                order: deliveredOrder,
                config: offerEngine.adConfig,
                now: offerNowMs,
                calendar: self.calendar,
                balance: offerEngine.balance
            ),
            offerEngine.offerStillAllowed(.wage(bonus), now: offerNowMs) else {
                break
            }
            let shownOut = offerEngine.offerShown(.wage(bonus), now: offerNowMs)
            do {
                try await self.persist(offerEngine.state, now: DayClock.date(fromEpochMs: offerNowMs), generation: generation)
                wroteUnshownOfferToDisk = true
            } catch {
                break
            }
            guard self.stateGeneration == generation,
                  self.canPresentAdOfferOverlay,
                  self.adsEnabled,
                  self.activeAdOffer == nil,
                  self.pendingAdCompletions.isEmpty,
                  self.adService.isReady(slot: .wage) else {
                break
            }
            let postSaveNowMs = max(offerNowMs, max(self.state.updatedAt, self.nowMs))
            if DayClock.elapsedMs(from: offerNowMs, to: postSaveNowMs) >= 1_000 {
                continue
            }
            if self.state == baseState {
                let currentAdConfig = self.engine.adConfig
                self.engine = offerEngine
                self.engine.adConfig = currentAdConfig
                self.syncStateAndApply(events: shownOut.events, save: false)
                self.saveNeedsWrite = false
                self.activeAdOffer = .wage(bonus)
                return
            } else {
                _ = self.engine.refreshDay(now: postSaveNowMs)
                guard let liveBonus = DiaryAds.wageOffer(
                    self.engine.state,
                    order: deliveredOrder,
                    config: self.engine.adConfig,
                    now: postSaveNowMs,
                    calendar: self.calendar,
                    balance: self.engine.balance
                ),
                self.engine.offerStillAllowed(.wage(liveBonus), now: postSaveNowMs) else {
                    break
                }
                let liveShown = self.engine.offerShown(.wage(liveBonus), now: postSaveNowMs)
                self.syncStateAndApply(events: liveShown.events, save: false)
                self.saveNeedsWrite = true
                self.activeAdOffer = .wage(liveBonus)
                return
            }
        }

        if wroteUnshownOfferToDisk {
            await self.rollbackUnshownOfferSaveIfNeeded(generation: generation)
        }
    }

    private func rollbackUnshownOfferSaveIfNeeded(generation: Int) async {
        guard self.stateGeneration == generation else {
            self.saveNeedsWrite = true
            return
        }
        do {
            try await self.persist(self.state, now: self.clock(), generation: generation)
        } catch {
            self.saveNeedsWrite = true
        }
    }

    private func scheduleAutomaticSaveRetry() {
        retryTask?.cancel()
        let resolvedIndex = min(saveRetryDelays.count - 1, max(0, saveRetry.failures - 1))
        let delay = saveRetryDelays[resolvedIndex]
        retryTask = Task { [weak self] in
            do {
                try await Task.sleep(for: delay)
            } catch {
                return
            }
            guard let self, !Task.isCancelled else { return }
            self.retryTask = nil
            self.saveNeedsWrite = true
            if self.saveTask == nil {
                self.startSaveLoop()
            }
        }
    }

    private func applyLanguagePreference() {
        GameLocalization.shared.language = state.settings.language
            ?? GameLanguage.preferred(in: Locale.preferredLanguages)
    }

    private static func customCatNames(in state: DiaryGameState) -> [CatID: String] {
        var names: [CatID: String] = [:]
        for (id, cat) in state.cats {
            if let custom = cat.customName {
                names[id] = custom
            }
        }
        return names
    }

    private func applyCatNamesPreference() {
        let names = Self.customCatNames(in: state)
        if GameLocalization.shared.customCatNames != names {
            GameLocalization.shared.customCatNames = names
        }
    }

    private func emitCatRenameNotice(catID: CatID, customName: String?) {
        audio.play(.tap, userInitiated: true)
        if let customName {
            notices.show(GameStrings.format("catRename.savedNotice", customName))
        } else {
            notices.show(GameStrings.format("catRename.resetNotice", GameStrings.defaultCatName(catID)))
        }
    }

    private func cancelPendingCatRenames(for catID: CatID) {
        var remaining: [PendingCatRename] = []
        for entry in pendingCatRenames {
            if entry.catID == catID {
                for cont in entry.continuations {
                    cont.resume(returning: false)
                }
            } else {
                remaining.append(entry)
            }
        }
        pendingCatRenames = remaining
    }

    private func failAllPendingCatRenameContinuations(dropEntries: Bool) {
        if dropEntries {
            let drained = pendingCatRenames
            pendingCatRenames.removeAll()
            for entry in drained {
                for cont in entry.continuations {
                    cont.resume(returning: false)
                }
            }
            return
        }
        for idx in pendingCatRenames.indices {
            let waiting = pendingCatRenames[idx].continuations
            pendingCatRenames[idx].continuations.removeAll()
            for cont in waiting {
                cont.resume(returning: false)
            }
        }
    }

    private func fulfillPersistedCatRenames(in snapshot: DiaryGameState, generation: Int) {
        var fulfilled: [PendingCatRename] = []
        var remaining: [PendingCatRename] = []
        for entry in pendingCatRenames {
            if entry.generation == generation,
               snapshot.cats[entry.catID] != nil,
               snapshot.cats[entry.catID]?.customName == entry.targetName {
                fulfilled.append(entry)
            } else {
                remaining.append(entry)
            }
        }
        pendingCatRenames = remaining
        for entry in fulfilled {
            emitCatRenameNotice(catID: entry.catID, customName: entry.targetName)
            for cont in entry.continuations {
                cont.resume(returning: true)
            }
        }
    }

    private func settleRemainingCatRenameContinuations() {
        var remaining: [PendingCatRename] = []
        for var entry in pendingCatRenames {
            if entry.generation != stateGeneration {
                for cont in entry.continuations {
                    cont.resume(returning: false)
                }
                continue
            }
            if !entry.continuations.isEmpty {
                let waiting = entry.continuations
                entry.continuations.removeAll()
                let persisted = state.cats[entry.catID] != nil
                    && isCatNamePersisted(for: entry.catID, expected: entry.targetName)
                for cont in waiting {
                    cont.resume(returning: persisted)
                }
                if persisted {
                    continue
                }
            }
            remaining.append(entry)
        }
        pendingCatRenames = remaining
    }

    private func reconcileAudio() {
        audio.configure(
            settings: state.settings.audio,
            track: currentMusicTrack,
            foreground: isForeground,
            ready: isLoaded && (hasEntered || isVisitingFriend),
            now: clock()
        )
    }

    private func startInteraction(
        kind: CatInteractionKind,
        item: MergeItem,
        lockedStage: CatGrowthStage,
        for catID: CatID
    ) {
        if isReduceMotionEnabled {
            clearInteraction(for: catID)
            showTransientPose(.happy, for: catID, durationMs: 1100)
            return
        }
        let anim = CatInteractionAnim(kind: kind, item: item, startedAt: clock(), lockedStage: lockedStage)
        let delay = anim.duration
        if catID == .xueqiu {
            xueqiuPoseTask?.cancel()
            xueqiuTransientPose = nil
            xueqiuInteractionTask?.cancel()
            xueqiuInteraction = anim
            xueqiuInteractionTask = Task { [weak self] in
                try? await Task.sleep(for: .seconds(delay))
                guard let self, !Task.isCancelled, self.xueqiuInteraction?.id == anim.id else { return }
                self.xueqiuInteraction = nil
                self.xueqiuInteractionTask = nil
            }
        } else {
            poseTask?.cancel()
            transientCatPose = nil
            xiaojuInteractionTask?.cancel()
            xiaojuInteraction = anim
            xiaojuInteractionTask = Task { [weak self] in
                try? await Task.sleep(for: .seconds(delay))
                guard let self, !Task.isCancelled, self.xiaojuInteraction?.id == anim.id else { return }
                self.xiaojuInteraction = nil
                self.xiaojuInteractionTask = nil
            }
        }
    }

    func clearInteraction(for catID: CatID) {
        if catID == .xueqiu {
            xueqiuInteractionTask?.cancel()
            xueqiuInteractionTask = nil
            xueqiuInteraction = nil
        } else {
            xiaojuInteractionTask?.cancel()
            xiaojuInteractionTask = nil
            xiaojuInteraction = nil
        }
    }

    private func showTransientPose(_ pose: CatHomePose, for catID: CatID, durationMs: Int) {
        if catID == .xueqiu {
            xueqiuPoseTask?.cancel()
            xueqiuTransientPose = pose
            xueqiuPoseTask = Task { [weak self] in
                try? await Task.sleep(for: .milliseconds(durationMs))
                guard let self, !Task.isCancelled else { return }
                self.xueqiuTransientPose = nil
            }
        } else {
            poseTask?.cancel()
            transientCatPose = pose
            poseTask = Task { [weak self] in
                try? await Task.sleep(for: .milliseconds(durationMs))
                guard let self, !Task.isCancelled else { return }
                self.transientCatPose = nil
            }
        }
    }

    private func showBubble(key: String, for catID: CatID) {
        if catID == .xueqiu {
            xueqiuBubbleTask?.cancel()
            xueqiuBubbleKey = key
            xueqiuBubbleTask = Task { [weak self] in
                try? await Task.sleep(for: .milliseconds(2200))
                guard let self, !Task.isCancelled else { return }
                self.xueqiuBubbleKey = nil
            }
        } else {
            bubbleTask?.cancel()
            catBubbleKey = key
            bubbleTask = Task { [weak self] in
                try? await Task.sleep(for: .milliseconds(2200))
                guard let self, !Task.isCancelled else { return }
                self.catBubbleKey = nil
            }
        }
    }

    private func showStrayBubble(key: String) {
        strayBubbleTask?.cancel()
        strayBubbleKey = key
        strayBubbleTask = Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(2200))
            guard let self, !Task.isCancelled else { return }
            self.strayBubbleKey = nil
        }
    }

    // MARK: - Cat Room Presence & Walking

    private enum CatArriveMode {
        case enter
        case room
    }

    private func refreshXueqiuHangoutIfUnanchored() {
        guard hasXueqiu else { return }
        // Only skip re-rolling once Xueqiu is already anchored sleeping or waiting hungry in a placed room.
        guard xueqiuCurrentRoom == nil || xueqiuStayRoom == nil else { return }
        #if DEBUG
        if let forced = forcedXueqiuHangout {
            xueqiuHangout = forced
            return
        }
        #endif
        xueqiuHangout = DiaryAdoption.xueqiuHangout(engine.state, visitAt: nowMs, balance: engine.balance)
    }

    private func transitionToRoom(_ room: RoomID, playTapAudio: Bool) {
        if room == activeRoom {
            // Re-tapping Entrance still checks whether stray Xueqiu has arrived without restarting cat walks.
            if room == .entrance && !isDecorating {
                let strayOut = engine.checkStray(now: nowMs)
                if strayOut.value != nil {
                    syncStateAndApply(events: strayOut.events, save: true)
                }
            }
            return
        }

        syncCatRooms(allowWalk: false)
        let previousXueqiuRoom = xueqiuRoom
        let xueqiuCanFollow = hasXueqiu && xueqiuHangout == .follow && xueqiuStayRoom == nil

        activeRoom = room
        roomNavigationRevision &+= 1
        if playTapAudio {
            audio.play(.tap, userInitiated: true)
        }

        if isXiaojuOut {
            xiaojuRoom = nil
            stopWalk(for: .primary)
        } else if let stay = xiaojuStayRoom {
            xiaojuRoom = stay
            stopWalk(for: .primary)
        } else {
            xiaojuRoom = room
        }

        var xueqiuShouldWalkIn = false
        if xueqiuCanFollow,
           room != .entrance,
           ((!isXiaojuOut ? xiaojuHungryRoom : nil) ?? room) == room {
            xueqiuLastRoom = room
            xueqiuCurrentRoom = room
            xueqiuShouldWalkIn = (previousXueqiuRoom != room)
        } else if xueqiuRoom != room {
            stopWalk(for: .xueqiu)
        }

        if !isDecorating && activeScreen == .home {
            if isXiaojuInActiveRoom && canXiaojuWander {
                arriveXiaoju(mode: .room)
            }
            if xueqiuShouldWalkIn && isXueqiuInActiveRoom && canXueqiuWander {
                arriveXueqiu(mode: .room)
            }
        } else {
            stopWalk(for: .primary)
            stopWalk(for: .xueqiu)
        }

        if room == .entrance && !isDecorating {
            let strayOut = engine.checkStray(now: nowMs)
            if strayOut.value != nil {
                syncStateAndApply(events: strayOut.events, save: true)
            }
        } else if room == .loft {
            let loftOut = engine.enterLoft(now: nowMs)
            if loftOut.didMutate {
                syncStateAndApply(events: loftOut.events, save: true)
            }
            if !isDecorating,
               !state.tutorialActive,
               sceneLight != .night,
               isXiaojuInActiveRoom,
               !DiaryHome.isHungry(state.primaryCat, balance: engine.balance),
               let loftKey = pickLoftComfortBubbleKey(excluding: lastBubbleKey) {
                lastBubbleKey = loftKey
                showBubble(key: loftKey, for: .primary)
            }
        }
    }

    func syncCatRooms(allowWalk: Bool = false) {
        let previousXiaojuRoom = xiaojuRoom
        if isXiaojuOut {
            xiaojuRoom = nil
            stopWalk(for: .primary)
        } else if let stay = xiaojuStayRoom {
            xiaojuRoom = stay
            stopWalk(for: .primary)
        } else {
            xiaojuRoom = activeRoom
            if allowWalk,
               let prev = previousXiaojuRoom,
               prev != activeRoom,
               activeScreen == .home,
               !isDecorating,
               canXiaojuWander {
                arriveXiaoju(mode: .room)
            }
        }

        guard hasXueqiu else {
            xueqiuCurrentRoom = nil
            stopWalk(for: .xueqiu)
            return
        }
        let previousXueqiuRoom = xueqiuCurrentRoom
        if let stay = xueqiuStayRoom {
            xueqiuCurrentRoom = stay
            if stay != .entrance {
                xueqiuLastRoom = stay
            }
            stopWalk(for: .xueqiu)
            return
        }
        switch xueqiuHangout {
        case .room(let room):
            xueqiuCurrentRoom = room
            if room != .entrance {
                xueqiuLastRoom = room
            }
        case .follow:
            let lead = (!isXiaojuOut ? xiaojuHungryRoom : nil) ?? activeRoom
            let target = lead == .entrance ? xueqiuLastRoom : lead
            xueqiuCurrentRoom = target
            if target != .entrance {
                xueqiuLastRoom = target
            }
            if allowWalk,
               let prev = previousXueqiuRoom,
               prev != target,
               target == activeRoom,
               activeScreen == .home,
               !isDecorating,
               canXueqiuWander {
                arriveXueqiu(mode: .room)
            }
        }
    }

    private func pickXiaojuSpot(in room: RoomID, avoidingXueqiu: Bool) -> CatSpot {
        let current = xiaojuSpots[room] ?? room.defaultXiaojuSpot
        let rawCandidates = room.xiaojuSpots.map { spot in
            avoidingXueqiu ? CatSpot(x: min(spot.x, RoomID.maxXiaojuXWithXueqiu), y: spot.y) : spot
        }
        let distinct = rawCandidates.filter { $0.distance(to: current) > 0.04 }
        let pool = distinct.isEmpty ? rawCandidates : distinct
        let fallback = avoidingXueqiu
            ? CatSpot(x: min(room.defaultXiaojuSpot.x, RoomID.maxXiaojuXWithXueqiu), y: room.defaultXiaojuSpot.y)
            : room.defaultXiaojuSpot
        return pool.randomElement() ?? fallback
    }

    private func arriveXiaoju(mode: CatArriveMode) {
        if let existing = xiaojuWalk {
            xiaojuSpots[existing.room] = existing.to
        }
        xiaojuWalkTask?.cancel()
        xiaojuWalkTask = nil
        xiaojuWalk = nil

        guard isXiaojuInActiveRoom, canXiaojuWander, !isDecorating else { return }
        if mode == .room {
            poseTask?.cancel()
            poseTask = nil
            transientCatPose = nil
            clearInteraction(for: .primary)
            bubbleTask?.cancel()
            bubbleTask = nil
            catBubbleKey = nil
        } else if transientCatPose != nil || xiaojuInteraction != nil {
            return
        }

        let room = activeRoom
        let current = xiaojuSpots[room] ?? room.defaultXiaojuSpot
        let to = pickXiaojuSpot(in: room, avoidingXueqiu: isXueqiuInActiveRoom)
        if isReduceMotionEnabled {
            xiaojuSpots[room] = to
            return
        }
        let from: CatSpot
        switch mode {
        case .room:
            from = CatSpot(x: CatWalkMotion.roomEntryLeftX, y: to.y)
        case .enter:
            from = current
        }
        guard from.distance(to: to) > 0.005 else {
            xiaojuSpots[room] = to
            return
        }
        let motion = CatWalkMotion(room: room, from: from, to: to, startedAt: clock())
        xiaojuWalk = motion
        scheduleWalkCompletion(motion, for: .primary)
    }

    private func arriveXueqiu(mode: CatArriveMode) {
        if let existing = xueqiuWalk {
            xueqiuSpot = existing.to
        }
        xueqiuWalkTask?.cancel()
        xueqiuWalkTask = nil
        xueqiuWalk = nil

        guard isXueqiuInActiveRoom, canXueqiuWander, !isDecorating else { return }
        if mode == .room {
            xueqiuPoseTask?.cancel()
            xueqiuPoseTask = nil
            xueqiuTransientPose = nil
            clearInteraction(for: .xueqiu)
            xueqiuBubbleTask?.cancel()
            xueqiuBubbleTask = nil
            xueqiuBubbleKey = nil
        } else if xueqiuTransientPose != nil || xueqiuInteraction != nil {
            return
        }

        let room = activeRoom
        let distinct = RoomID.xueqiuSpots.filter { $0.distance(to: xueqiuSpot) > 0.02 }
        let to = (distinct.isEmpty ? RoomID.xueqiuSpots : distinct).randomElement() ?? RoomID.defaultXueqiuSpot
        if isReduceMotionEnabled {
            xueqiuSpot = to
            return
        }
        let from: CatSpot
        switch mode {
        case .room:
            from = CatSpot(x: CatWalkMotion.roomEntryRightX, y: to.y)
        case .enter:
            from = xueqiuSpot
        }
        guard from.distance(to: to) > 0.005 else {
            xueqiuSpot = to
            return
        }
        let motion = CatWalkMotion(room: room, from: from, to: to, startedAt: clock())
        xueqiuWalk = motion
        scheduleWalkCompletion(motion, for: .xueqiu)
    }

    private func scheduleWalkCompletion(_ motion: CatWalkMotion, for catID: CatID) {
        let delay = motion.duration
        let task = Task { [weak self] in
            try? await Task.sleep(for: .seconds(delay))
            guard let self, !Task.isCancelled else { return }
            self.finishWalk(id: motion.id, for: catID)
        }
        if catID == .xueqiu {
            xueqiuWalkTask = task
        } else {
            xiaojuWalkTask = task
        }
    }

    private func finishWalk(id: UUID, for catID: CatID) {
        if catID == .xueqiu {
            guard let walk = xueqiuWalk, walk.id == id else { return }
            xueqiuSpot = walk.to
            xueqiuWalk = nil
            xueqiuWalkTask = nil
        } else {
            guard let walk = xiaojuWalk, walk.id == id else { return }
            xiaojuSpots[walk.room] = walk.to
            xiaojuWalk = nil
            xiaojuWalkTask = nil
        }
    }

    func stopWalk(for catID: CatID, settleAtDestination: Bool? = nil) {
        let snapToDest = settleAtDestination ?? isReduceMotionEnabled
        let now = clock()
        if catID == .xueqiu {
            xueqiuWalkTask?.cancel()
            xueqiuWalkTask = nil
            if let walk = xueqiuWalk {
                xueqiuSpot = snapToDest ? walk.to : walk.spot(at: now)
                xueqiuWalk = nil
            }
        } else {
            xiaojuWalkTask?.cancel()
            xiaojuWalkTask = nil
            if let walk = xiaojuWalk {
                xiaojuSpots[walk.room] = snapToDest ? walk.to : walk.spot(at: now)
                xiaojuWalk = nil
            }
        }
    }
}

#if DEBUG
private actor InMemoryUITestRepository: GameSaveRepository {
    var lastLoadDisposition: SaveLoadDisposition = .loaded
    private(set) var lastSavedAt: Date?
    private var state: DiaryGameState

    init(initialState: DiaryGameState, now: Date) {
        self.state = initialState
        self.lastSavedAt = now
    }

    func loadOrCreate(now: Date) async throws -> DiaryGameState { state }

    func save(_ state: DiaryGameState, now: Date) async throws {
        self.state = state
        self.lastSavedAt = now
    }
}

extension DiaryAppStore {
    static func makeUITestMultiRoomStore(language: GameLanguage? = nil) -> DiaryAppStore {
        let now = Date()
        var utc = Calendar(identifier: .gregorian)
        utc.timeZone = TimeZone(secondsFromGMT: 0) ?? .current
        let utcHour = utc.component(.hour, from: now)
        var dayCal = Calendar(identifier: .gregorian)
        // Shift timezone to 12:00 noon so live `Date()` drives TimelineView while sceneLight stays `.day`.
        dayCal.timeZone = TimeZone(secondsFromGMT: (12 - utcHour) * 3600) ?? .current

        let nowMs = DayClock.epochMs(now)
        var initial = DiaryGameState.fresh(now: nowMs, calendar: dayCal)
        initial.settings.language = language
        initial.tutorialActive = false
        initial.primaryCat.level = 8
        initial.primaryCat.satiety = 90
        initial.primaryCat.mood = 90
        var xq = DiaryCatState(id: .xueqiu, now: nowMs)
        xq.level = 4
        xq.satiety = 90
        xq.mood = 90
        initial.cats[.xueqiu] = xq
        // Seed 17 core photos (including all `.daily` photos so `visitHome` never randomly rolls the 18th on launch,
        // while excluding `photo_toy_01` and `photo_furn_window_cushion`) so playing with `cloth_3`
        // deterministically captures the 18th core photo and triggers the `.diaryHalf` 2x2 collage milestone!
        var coreSeeds = DiaryCatalog.photos.filter { $0.category == .daily }.map(\.id) + ["photo_furn_sofa_cover"]
        for id in DiaryCatalog.photos.map(\.id) where !coreSeeds.contains(id) && id != "photo_toy_01" && id != "photo_furn_window_cushion" {
            if coreSeeds.count == DiaryMilestones.diaryHalfThreshold - 1 { break }
            coreSeeds.append(id)
        }
        for id in coreSeeds {
            initial.addPhoto(id, now: nowMs)
        }
        initial.addPhoto("photo_xq_01", now: nowMs)
        initial.home.furnitureOwned = [.sofaCover]
        initial.home.layout = [PlacedFurniture(id: .sofaCover, room: .livingroom, x: 0.72, bottom: 0.62, flip: false)]
        initial.coins = 500
        initial.home.food = [MergeItem(chain: .food, level: 3)]
        initial.home.toys = [OwnedToy(item: MergeItem(chain: .cloth, level: 3), usesLeft: 3)]

        let defaults = UserDefaults(suiteName: "CatLife.UITest.\(UUID().uuidString)") ?? .standard
        let store = DiaryAppStore(
            repository: InMemoryUITestRepository(initialState: initial, now: now),
            adService: MockRewardedAdService(),
            clock: Date.init,
            calendar: dayCal,
            userDefaults: defaults
        )
        store.forcedXueqiuHangout = .follow
        return store
    }

    static func makeUITestLoftStore(language: GameLanguage? = nil) -> DiaryAppStore {
        let now = Date()
        var utc = Calendar(identifier: .gregorian)
        utc.timeZone = TimeZone(secondsFromGMT: 0) ?? .current
        let utcHour = utc.component(.hour, from: now)
        var dayCal = Calendar(identifier: .gregorian)
        dayCal.timeZone = TimeZone(secondsFromGMT: (12 - utcHour) * 3600) ?? .current

        let nowMs = DayClock.epochMs(now)
        var initial = DiaryGameState.fresh(now: nowMs, calendar: dayCal)
        initial.settings.language = language
        initial.tutorialActive = false
        initial.primaryCat.level = 9
        initial.primaryCat.satiety = 92
        initial.primaryCat.mood = 88
        var xq = DiaryCatState(id: .xueqiu, now: nowMs)
        xq.level = 5
        xq.satiety = 90
        xq.mood = 88
        initial.cats[.xueqiu] = xq
        initial.coins = 5_000
        initial.home.furnitureOwned = [.windowCushion, .sofaCover, .catBed]
        initial.home.layout = [
            PlacedFurniture(id: .sofaCover, room: .livingroom, x: 0.72, bottom: 0.62, flip: false),
        ]
        for photo in DiaryCatalog.photos.filter({ $0.category == .daily }) {
            initial.addPhoto(photo.id, now: nowMs)
        }
        initial.addPhoto("photo_furn_sofa_cover", now: nowMs)
        let defaults = UserDefaults(suiteName: "CatLife.UITestLoft.\(UUID().uuidString)") ?? .standard
        let store = DiaryAppStore(
            repository: InMemoryUITestRepository(initialState: initial, now: now),
            adService: MockRewardedAdService(),
            clock: Date.init,
            calendar: dayCal,
            userDefaults: defaults
        )
        store.forcedXueqiuHangout = .follow
        return store
    }

    static func makeUITestFreshTutorialStore(english: Bool = false) -> DiaryAppStore {
        let now = Date()
        var utc = Calendar(identifier: .gregorian)
        utc.timeZone = TimeZone(secondsFromGMT: 0) ?? .current
        let utcHour = utc.component(.hour, from: now)
        var dayCal = Calendar(identifier: .gregorian)
        dayCal.timeZone = TimeZone(secondsFromGMT: (12 - utcHour) * 3600) ?? .current

        let nowMs = DayClock.epochMs(now)
        var initial = DiaryGameState.fresh(now: nowMs, calendar: dayCal)
        if english {
            initial.settings.language = .english
        }
        let defaults = UserDefaults(suiteName: "CatLife.UITest.Fresh.\(UUID().uuidString)") ?? .standard
        return DiaryAppStore(
            repository: InMemoryUITestRepository(initialState: initial, now: now),
            adService: MockRewardedAdService(),
            clock: Date.init,
            calendar: dayCal,
            userDefaults: defaults
        )
    }

    static func makeUITestSmallScreenStressStore() -> DiaryAppStore {
        let now = Date()
        var utc = Calendar(identifier: .gregorian)
        utc.timeZone = TimeZone(secondsFromGMT: 0) ?? .current
        let utcHour = utc.component(.hour, from: now)
        var dayCal = Calendar(identifier: .gregorian)
        dayCal.timeZone = TimeZone(secondsFromGMT: (12 - utcHour) * 3600) ?? .current

        let nowMs = DayClock.epochMs(now)
        var initial = DiaryGameState.fresh(now: nowMs, calendar: dayCal)
        initial.tutorialActive = false
        initial.settings.language = .english
        initial.primaryCat.level = 8
        initial.primaryCat.xp = 45
        initial.primaryCat.satiety = 79
        initial.primaryCat.mood = 50
        initial.primaryCat.customName = "VeryLongName"
        var xq = DiaryCatState(id: .xueqiu, now: nowMs)
        xq.level = 4
        xq.satiety = 88
        xq.mood = 82
        initial.cats[.xueqiu] = xq
        initial.coins = 123_456
        let clothBall = MergeItem(chain: .cloth, level: 3)
        initial.board.cells[0] = clothBall
        initial.board.cells[1] = MergeItem(chain: .wood, level: 1)
        initial.orders.active = [
            CustomerOrder(id: "stress_order_cloth", customer: .ajian, items: [clothBall], wage: 10),
            CustomerOrder(id: "stress_order_food", customer: .grandma, items: [MergeItem(chain: .food, level: 3)], wage: 14),
            CustomerOrder(id: "stress_order_wood", customer: .petshop, items: [MergeItem(chain: .wood, level: 3)], wage: 18),
        ]
        initial.target = nil

        let defaults = UserDefaults(suiteName: "CatLife.UITest.Stress.\(UUID().uuidString)") ?? .standard
        let store = DiaryAppStore(
            repository: InMemoryUITestRepository(initialState: initial, now: now),
            adService: MockRewardedAdService(),
            clock: Date.init,
            calendar: dayCal,
            userDefaults: defaults
        )
        store.forcedXueqiuHangout = .follow
        return store
    }
}
#endif
