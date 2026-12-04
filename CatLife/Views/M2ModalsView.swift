import SwiftUI
import CatGameCore
#if canImport(UIKit)
import UIKit
#endif

// MARK: - Entrance Door Basket Sheet

struct BasketSheetView: View {
    @Bindable var store: DiaryAppStore
    @Environment(\.dismiss) private var dismiss

    private struct Candidate: Identifiable {
        let id: String
        let source: BasketSource
        let index: Int
        let item: MergeItem
        let usesLeft: Int?
    }

    private var candidates: [Candidate] {
        var list: [Candidate] = []
        for (idx, item) in store.state.home.food.enumerated() where DiaryOuting.basketCandidate(item) {
            list.append(Candidate(id: "food-\(idx)-\(item.rawID)", source: .food, index: idx, item: item, usesLeft: nil))
        }
        for (idx, toy) in store.state.home.toys.enumerated() where DiaryOuting.basketCandidate(toy.item) {
            list.append(Candidate(id: "toy-\(idx)-\(toy.item.rawID)-\(toy.usesLeft)", source: .toy, index: idx, item: toy.item, usesLeft: toy.usesLeft))
        }
        return list
    }

    private let columns = [GridItem(.adaptive(minimum: 74), spacing: 10)]

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 16) {
                    Text(GameStrings.text("outing.basketSubtitle"))
                        .font(.system(size: 13, weight: .semibold, design: .rounded))
                        .foregroundStyle(RoomTheme.secondary)
                        .multilineTextAlignment(.center)
                        .padding(.horizontal, 8)

                    // Current basket contents
                    HStack(spacing: 12) {
                        ZStack(alignment: .bottomTrailing) {
                            Image(store.state.home.basket != nil ? "ui_basket_full" : "ui_basket_empty")
                                .resizable()
                                .scaledToFit()
                                .frame(width: 56, height: 56)
                            if let basket = store.state.home.basket {
                                Image(basket.item.assetName)
                                    .resizable()
                                    .scaledToFit()
                                    .frame(width: 28, height: 28)
                                    .padding(2)
                                    .background(RoomTheme.paper, in: Circle())
                            }
                        }

                        VStack(alignment: .leading, spacing: 3) {
                            if let basket = store.state.home.basket {
                                Text(GameStrings.format("outing.basketCurrent", GameStrings.itemName(basket.item)))
                                    .font(.system(size: 15, weight: .heavy, design: .rounded))
                                    .foregroundStyle(RoomTheme.ink)
                                if let uses = basket.usesLeft {
                                    Text(GameStrings.format("home.toyUsesFormat", uses))
                                        .font(.caption.weight(.bold))
                                        .foregroundStyle(RoomTheme.secondary)
                                }
                            } else {
                                Text(GameStrings.text("outing.basketEmpty"))
                                    .font(.system(size: 14.5, weight: .bold, design: .rounded))
                                    .foregroundStyle(RoomTheme.secondary)
                            }
                        }

                        Spacer()

                        if store.state.home.basket != nil {
                            Button(GameStrings.text("outing.basketUnpack")) {
                                store.unpackBasket()
                            }
                            .font(RoomTheme.controlFont)
                            .foregroundStyle(RoomTheme.coralDeep)
                            .padding(.horizontal, 13)
                            .frame(minHeight: 38)
                            .background(RoomTheme.paleCoral, in: Capsule())
                            .frame(minHeight: 44)
                            .contentShape(Rectangle())
                        }
                    }
                    .padding(14)
                    .background(RoomTheme.paper, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
                    .overlay(RoundedRectangle(cornerRadius: 18, style: .continuous).stroke(RoomTheme.wood.opacity(0.65), lineWidth: 1.2))

                    Text(candidates.isEmpty ? GameStrings.text("outing.basketNoItems") : GameStrings.text("outing.basketPickHint"))
                        .font(RoomTheme.controlFont)
                        .foregroundStyle(RoomTheme.secondary)
                        .multilineTextAlignment(.center)

                    if !candidates.isEmpty {
                        LazyVGrid(columns: columns, spacing: 10) {
                            ForEach(candidates) { entry in
                                Button {
                                    store.packBasket(source: entry.source, index: entry.index)
                                } label: {
                                    VStack(spacing: 4) {
                                        Image(entry.item.assetName)
                                            .resizable()
                                            .scaledToFit()
                                            .frame(width: 44, height: 44)
                                        Text(GameStrings.itemName(entry.item))
                                            .font(RoomTheme.badgeFont)
                                            .foregroundStyle(RoomTheme.ink)
                                            .lineLimit(1)
                                        if let uses = entry.usesLeft {
                                            Text("×\(uses)")
                                                .font(RoomTheme.badgeFont)
                                                .foregroundStyle(RoomTheme.coralDeep)
                                        }
                                    }
                                    .frame(maxWidth: .infinity)
                                    .padding(.vertical, 10)
                                    .padding(.horizontal, 6)
                                    .background(RoomTheme.paper, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                                    .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).stroke(RoomTheme.wood.opacity(0.6), lineWidth: 1))
                                }
                                .buttonStyle(CraftIconBadgeButtonStyle())
                            }
                        }
                    }
                }
                .padding(16)
            }
            .background(RoomTheme.cream.ignoresSafeArea())
            .navigationTitle(GameStrings.text("outing.basketTitle"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button(GameStrings.text("common.done")) { dismiss() }
                        .fontWeight(.bold)
                        .foregroundStyle(RoomTheme.coralDeep)
                }
            }
        }
        .presentationDetents([.medium, .large])
    }
}

// MARK: - Outing Arrival Celebration Overlay

struct OutingArrivalOverlayView: View {
    let arrival: OutingArrival
    let onKeep: () -> Void

    private var treasureSeason: Season? {
        DiaryCatalog.treasureDef(arrival.treasure).season
    }

    var body: some View {
        GeometryReader { geo in
            ZStack {
                Color.black.opacity(0.52).ignoresSafeArea()
                VStack(spacing: 12) {
                    // Fixed top header so destination is never obscured by the treasure image
                    VStack(spacing: 5) {
                        Text(GameStrings.text("outing.arrivalTitle"))
                            .font(.system(size: 19.5, weight: .heavy, design: .rounded))
                            .foregroundStyle(RoomTheme.ink)
                            .multilineTextAlignment(.center)

                        HStack(spacing: 6) {
                            Text(GameStrings.format("outing.arrivalSpot", GameStrings.outingSpotName(arrival.spot)))
                                .font(.system(size: 12.5, weight: .bold, design: .rounded))
                                .foregroundStyle(RoomTheme.secondary)
                                .lineLimit(1)
                                .minimumScaleFactor(0.8)

                            if let season = treasureSeason {
                                Text(GameStrings.seasonName(season))
                                    .font(RoomTheme.badgeFont)
                                    .foregroundStyle(RoomTheme.rareBadgeInk)
                                    .padding(.horizontal, 7)
                                    .padding(.vertical, 2)
                                    .background(RoomTheme.rareBadgeFill, in: Capsule())
                            }
                        }
                    }

                    // Scrollable inner body so neighbor notes remain readable on compact iPhone screens
                    ScrollView(showsIndicators: true) {
                        VStack(spacing: 12) {
                            ZStack(alignment: .topTrailing) {
                                Image(arrival.treasure.assetName)
                                    .resizable()
                                    .scaledToFit()
                                    .frame(width: 116, height: 116)
                                    .padding(12)
                                    .background(RoomTheme.rewardPaper, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
                                    .overlay(RoundedRectangle(cornerRadius: 20, style: .continuous).stroke(RoomTheme.wood.opacity(0.6), lineWidth: 1.2))

                                Text(arrival.isNewTreasure
                                    ? GameStrings.text("outing.arrivalNew")
                                    : GameStrings.format("outing.arrivalRepeat", arrival.count))
                                    .font(RoomTheme.badgeFont)
                                    .foregroundStyle(arrival.isNewTreasure ? .white : RoomTheme.rareBadgeInk)
                                    .padding(.horizontal, 9)
                                    .padding(.vertical, 4)
                                    .background(arrival.isNewTreasure ? RoomTheme.coral : RoomTheme.rareBadgeFill, in: Capsule())
                                    .offset(x: 8, y: -8)
                            }
                            .padding(.top, 6)

                            Text(GameStrings.treasureName(arrival.treasure))
                                .font(.system(size: 18, weight: .heavy, design: .rounded))
                                .foregroundStyle(RoomTheme.ink)

                            Text(arrival.isNewTreasure
                                ? GameStrings.treasureFirst(arrival.treasure)
                                : GameStrings.treasureRepeat(arrival.treasure))
                                .font(.system(size: 13.5, weight: .medium, design: .rounded))
                                .foregroundStyle(RoomTheme.secondary)
                                .multilineTextAlignment(.center)
                                .fixedSize(horizontal: false, vertical: true)

                            let displayedMood = Int(arrival.bonusMood.rounded())
                            let extras: [String] = [
                                arrival.packedItem.map { GameStrings.format("outing.arrivalPacked", GameStrings.itemName($0)) },
                                displayedMood > 0 ? GameStrings.format("outing.arrivalMood", displayedMood) : nil,
                                arrival.bonusCoins > 0 ? GameStrings.format("outing.arrivalCoins", arrival.bonusCoins) : nil,
                            ].compactMap { $0 }
                            if !extras.isEmpty {
                                Text(extras.joined(separator: " · "))
                                    .font(.system(size: 12, weight: .heavy, design: .rounded))
                                    .foregroundStyle(RoomTheme.coralDeep)
                                    .multilineTextAlignment(.center)
                            }

                            if let note = arrival.neighborNote {
                                HStack(alignment: .top, spacing: 10) {
                                    Image(note.customer.avatarAssetName)
                                        .resizable()
                                        .scaledToFit()
                                        .frame(width: 44, height: 44)
                                        .clipShape(Circle())
                                        .overlay(Circle().stroke(RoomTheme.wood, lineWidth: 1.5))
                                    Text(GameStrings.text(note.localizationKey))
                                        .font(.system(size: 12.5, weight: .semibold, design: .rounded))
                                        .foregroundStyle(RoomTheme.ink)
                                        .fixedSize(horizontal: false, vertical: true)
                                }
                                .padding(12)
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .background(RoomTheme.rewardPaper, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                                .overlay(
                                    RoundedRectangle(cornerRadius: 14, style: .continuous)
                                        .strokeBorder(RoomTheme.wood, style: StrokeStyle(lineWidth: 1.3, dash: [5, 4]))
                                )
                            }
                        }
                        .padding(.horizontal, 4)
                    }
                    .scrollBounceBehavior(.basedOnSize)
                    .frame(maxHeight: max(220, geo.size.height * 0.56))

                    // Pinned bottom button so CTA is never pushed off-screen
                    Button(GameStrings.text("outing.arrivalKeep"), action: onKeep)
                        .buttonStyle(WarmButtonStyle(fill: RoomTheme.coral, shadowColor: RoomTheme.coralDeep))
                        .padding(.top, 2)
                }
                .padding(20)
                .frame(maxWidth: 420)
                .background(WatercolorPanelBackground())
                .padding(.horizontal, 24)
            }
        }
    }
}

// MARK: - Second Cat Adoption Celebration Overlay

struct AdoptionOverlayView: View {
    let onKeep: () -> Void

    var body: some View {
        ZStack {
            Color.black.opacity(0.52).ignoresSafeArea()
            VStack(spacing: 16) {
                Image("cat_xueqiu_happy")
                    .resizable()
                    .scaledToFit()
                    .frame(width: 150, height: 150)
                    .padding(10)
                    .background(RoomTheme.rewardPaper, in: RoundedRectangle(cornerRadius: 22, style: .continuous))

                Text(GameStrings.text("adoption.title"))
                    .font(.system(size: 19, weight: .heavy, design: .rounded))
                    .foregroundStyle(RoomTheme.ink)
                    .multilineTextAlignment(.center)

                Text(GameStrings.text("adoption.body"))
                    .font(.system(size: 14, weight: .medium, design: .rounded))
                    .foregroundStyle(RoomTheme.secondary)
                    .multilineTextAlignment(.center)

                Button(GameStrings.text("adoption.keep"), action: onKeep)
                    .buttonStyle(WarmButtonStyle(fill: RoomTheme.coral, shadowColor: RoomTheme.coralDeep))
            }
            .padding(24)
            .background(WatercolorPanelBackground())
            .padding(.horizontal, 26)
        }
    }
}

// MARK: - Customer Serialized Story Overlay

struct CustomerStoryOverlayView: View {
    let story: StoryUnlock
    let onKeep: () -> Void

    var body: some View {
        ZStack {
            Color.black.opacity(0.50).ignoresSafeArea()
            VStack(spacing: 14) {
                Image(story.customer.avatarAssetName)
                    .resizable()
                    .scaledToFit()
                    .frame(width: 72, height: 72)
                    .clipShape(Circle())
                    .overlay(Circle().stroke(RoomTheme.gold, lineWidth: 2.5))

                Text(GameStrings.format("story.modalTitle", GameStrings.customerName(story.customer)))
                    .font(.system(size: 18, weight: .heavy, design: .rounded))
                    .foregroundStyle(RoomTheme.ink)

                Text(GameStrings.format("story.milestoneTag", story.milestone))
                    .font(.system(size: 12, weight: .black, design: .rounded))
                    .foregroundStyle(RoomTheme.coralDeep)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 4)
                    .background(RoomTheme.paleCoral, in: Capsule())

                Text(GameStrings.customerStoryText(customer: story.customer, index: story.index))
                    .font(.system(size: 14.5, weight: .medium, design: .rounded))
                    .foregroundStyle(RoomTheme.ink)
                    .multilineTextAlignment(.leading)
                    .padding(14)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(RoomTheme.rewardPaper, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                    .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).stroke(RoomTheme.rewardBorder, lineWidth: 1.2))

                if story.bonusCoins > 0 {
                    HStack(spacing: 6) {
                        AssetOrSymbol(asset: "ui_coin", symbol: "dollarsign.circle.fill", size: 18, tint: RoomTheme.gold)
                        Text(GameStrings.format("story.bonusCoins", story.bonusCoins))
                            .font(.system(size: 13.5, weight: .heavy, design: .rounded))
                            .foregroundStyle(RoomTheme.coralDeep)
                    }
                    .padding(.horizontal, 12)
                    .padding(.vertical, 7)
                    .background(RoomTheme.gold.opacity(0.18), in: Capsule())
                }

                Button(GameStrings.text("milestone.keep"), action: onKeep)
                    .buttonStyle(WarmButtonStyle())
            }
            .padding(24)
            .background(WatercolorPanelBackground())
            .padding(.horizontal, 26)
        }
    }
}

// MARK: - Milestone Keepsake Overlay

struct MilestoneOverlayView: View {
    let milestone: MilestoneID
    let daysTogether: Int
    let report: CompanionReport?
    var collagePhotoIDs: [String] = []
    var bondLevel: Int = 1
    var photosCollected: Int = 0
    var photosTotal: Int = DiaryMilestones.corePhotoTotal
    var currentDate: Date = Date()
    var calendar: Calendar = .current
    let onKeep: () -> Void

    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @State private var showingReport: Bool

    init(
        milestone: MilestoneID,
        daysTogether: Int,
        report: CompanionReport? = nil,
        collagePhotoIDs: [String] = [],
        bondLevel: Int = 1,
        photosCollected: Int = 0,
        photosTotal: Int = DiaryMilestones.corePhotoTotal,
        currentDate: Date = Date(),
        calendar: Calendar = .current,
        onKeep: @escaping () -> Void
    ) {
        self.milestone = milestone
        self.daysTogether = daysTogether
        self.report = report
        self.collagePhotoIDs = collagePhotoIDs
        self.bondLevel = bondLevel
        self.photosCollected = photosCollected
        self.photosTotal = photosTotal
        self.currentDate = currentDate
        self.calendar = calendar
        self.onKeep = onKeep
        _showingReport = State(initialValue: milestone.isReportOnly && report != nil)
    }

    private var heroAsset: String {
        switch milestone {
        case .growJunior: "cat_junior_happy"
        case .growAdult: "cat_adult_happy"
        case .diaryHalf, .diaryFull: "ui_diary"
        default: "cat_happy"
        }
    }

    var body: some View {
        ZStack {
            Color.black.opacity(0.52).ignoresSafeArea()
            if showingReport, let report {
                ScrollView {
                    VStack(spacing: 14) {
                        CompanionReportPosterView(report: report, compact: true)

                        CompanionReportShareButton(report: report)

                        HStack(spacing: 10) {
                            if !milestone.isReportOnly {
                                Button(GameStrings.text("report.backButton")) {
                                    showingReport = false
                                }
                                .buttonStyle(SoftPaperButtonStyle())
                            }
                            Button(GameStrings.text("milestone.keep"), action: onKeep)
                                .buttonStyle(WarmButtonStyle(fill: RoomTheme.coral, shadowColor: RoomTheme.coralDeep))
                        }
                    }
                    .padding(20)
                    .frame(maxWidth: 420)
                    .background(WatercolorPanelBackground())
                    .padding(.horizontal, 20)
                    .padding(.vertical, 28)
                }
                .scrollBounceBehavior(.basedOnSize)
            } else if milestone.usesPhotoCollageCard {
                let stage = CatGrowthStage.stage(forLevel: bondLevel)
                GeometryReader { geo in
                    ScrollView {
                        VStack(spacing: 14) {
                            MilestoneCollagePosterView(
                                milestone: milestone,
                                photoIDs: collagePhotoIDs,
                                bondLevel: bondLevel,
                                catStage: stage,
                                photosCollected: photosCollected,
                                photosTotal: photosTotal,
                                date: currentDate,
                                calendar: calendar,
                                compact: true
                            )
                            .accessibilityIdentifier("milestoneCollagePoster")

                            let ctaLayout = dynamicTypeSize.isAccessibilitySize
                                ? AnyLayout(VStackLayout(spacing: 10))
                                : AnyLayout(HStackLayout(spacing: 12))
                            ctaLayout {
                                MilestoneCollageShareButton(
                                    milestone: milestone,
                                    photoIDs: collagePhotoIDs,
                                    bondLevel: bondLevel,
                                    catStage: stage,
                                    photosCollected: photosCollected,
                                    photosTotal: photosTotal,
                                    date: currentDate,
                                    calendar: calendar
                                )
                                .accessibilityIdentifier("milestoneShareButton")

                                Button {
                                    onKeep()
                                } label: {
                                    Text(GameStrings.text("milestone.keep"))
                                        .font(RoomTheme.font(15, weight: .heavy, relativeTo: .subheadline, maxScale: 1.22))
                                        .lineLimit(1)
                                        .minimumScaleFactor(0.78)
                                        .frame(maxWidth: .infinity)
                                }
                                .buttonStyle(WarmButtonStyle(fill: RoomTheme.coral, shadowColor: RoomTheme.coralDeep))
                                .accessibilityIdentifier("milestoneKeepButton")
                            }
                        }
                        .padding(18)
                        .frame(maxWidth: 420)
                        .background(WatercolorPanelBackground())
                        .padding(.horizontal, 20)
                        .padding(.vertical, 24)
                        .frame(maxWidth: .infinity, minHeight: geo.size.height)
                    }
                    .scrollBounceBehavior(.basedOnSize)
                }
            } else {
                VStack(spacing: 15) {
                    Image(heroAsset)
                        .resizable()
                        .scaledToFit()
                        .frame(width: 124, height: 124)

                    Text(GameStrings.milestoneTitle(milestone))
                        .font(RoomTheme.headlineFont)
                        .foregroundStyle(RoomTheme.ink)
                        .multilineTextAlignment(.center)

                    Text(GameStrings.milestoneBody(milestone))
                        .font(RoomTheme.bodyFont)
                        .foregroundStyle(RoomTheme.secondary)
                        .multilineTextAlignment(.center)

                    Text(GameStrings.format("diary.daysTogether", daysTogether))
                        .font(RoomTheme.badgeFont)
                        .foregroundStyle(RoomTheme.coralDeep)
                        .padding(.horizontal, 10)
                        .padding(.vertical, 4)
                        .background(RoomTheme.paleCoral, in: Capsule())

                    if report != nil {
                        Button(GameStrings.text("report.openButton")) {
                            showingReport = true
                        }
                        .buttonStyle(SoftPaperButtonStyle())
                        .accessibilityIdentifier("milestoneOpenReportButton")
                    }

                    Button(GameStrings.text("milestone.keep"), action: onKeep)
                        .buttonStyle(WarmButtonStyle(fill: RoomTheme.coral, shadowColor: RoomTheme.coralDeep))
                        .accessibilityIdentifier("milestoneKeepButton")
                }
                .padding(24)
                .frame(maxWidth: 400)
                .background(WatercolorPanelBackground())
                .padding(.horizontal, 26)
            }
        }
    }
}

struct MilestoneCollagePosterView: View {
    static let exportWidth: CGFloat = 500
    static let exportHeight: CGFloat = 400

    let milestone: MilestoneID
    let photoIDs: [String]
    let bondLevel: Int
    let catStage: CatGrowthStage
    let photosCollected: Int
    let photosTotal: Int
    let date: Date
    let calendar: Calendar
    var compact: Bool = false

    private static let paperFill = Color(red: 1.000, green: 0.980, blue: 0.949)
    private static let matBorder = Color(red: 0.898, green: 0.824, blue: 0.722)
    private static let recessedWell = Color(red: 0.949, green: 0.902, blue: 0.827)
    private static let espressoInk = Color(red: 0.306, green: 0.208, blue: 0.141)
    private static let walnutMuted = Color(red: 0.431, green: 0.314, blue: 0.235)
    private static let persimmonAccent = Color(red: 0.702, green: 0.259, blue: 0.078)
    private static let cedarBorder = Color(red: 0.871, green: 0.753, blue: 0.608)

    private var formattedDate: String {
        var style = Date.FormatStyle(date: .abbreviated, time: .omitted)
        style.locale = Locale(identifier: GameLocalization.shared.language.rawValue)
        style.calendar = calendar
        style.timeZone = calendar.timeZone
        return date.formatted(style)
    }

    private var progressSummary: String {
        if milestone == .maxLevel {
            return GameStrings.format("milestone.card.bondProgressFormat", bondLevel, photosCollected, photosTotal)
        }
        return GameStrings.format("milestone.card.photoProgressFormat", photosCollected, photosTotal)
    }

    @ViewBuilder
    private func framedPhotoTile(_ id: String, width: CGFloat, height: CGFloat, pad: CGFloat) -> some View {
        ZStack {
            RoundedRectangle(cornerRadius: max(5, 8 * (width / 156.0)), style: .continuous)
                .fill(Self.matBorder)
                .accessibilityHidden(true)
            Image(id)
                .resizable()
                .scaledToFill()
                .frame(width: max(10, width - pad * 2), height: max(10, height - pad * 2))
                .clipped()
                .clipShape(RoundedRectangle(cornerRadius: max(3.5, 5.5 * (width / 156.0)), style: .continuous))
                .accessibilityLabel(GameStrings.photoTitle(id))
        }
        .frame(width: width, height: height)
        .shadow(color: .black.opacity(0.08), radius: 3, y: 1.5)
    }

    private var cardContent: some View {
        GeometryReader { geo in
            let w = geo.size.width
            let scale = w / Self.exportWidth
            let shown = Array(photoIDs.suffix(4))

            VStack(spacing: 0) {
                VStack(spacing: 3 * scale) {
                    Text(GameStrings.milestoneCardTitle(milestone))
                        .font(.system(size: max(15, 24 * scale), weight: .heavy, design: .rounded))
                        .foregroundStyle(Self.espressoInk)
                        .lineLimit(1)
                        .minimumScaleFactor(0.75)

                    Text(formattedDate)
                        .font(.system(size: max(11, 13.5 * scale), weight: .bold, design: .rounded))
                        .foregroundStyle(Self.walnutMuted)
                        .lineLimit(1)
                }
                .padding(.top, 18 * scale)
                .padding(.horizontal, 18 * scale)

                Spacer(minLength: 6 * scale)

                Group {
                    if shown.isEmpty {
                        ZStack {
                            RoundedRectangle(cornerRadius: 14 * scale, style: .continuous)
                                .fill(Self.recessedWell)
                                .frame(width: 220 * scale, height: 176 * scale)
                            Image(CatHomePose.happy.assetName(stage: catStage, cat: .primary))
                                .resizable()
                                .scaledToFit()
                                .frame(width: 148 * scale, height: 148 * scale)
                                .accessibilityLabel(GameStrings.catName(.primary))
                        }
                    } else if shown.count == 1 {
                        framedPhotoTile(shown[0], width: 244 * scale, height: 180 * scale, pad: 4 * scale)
                    } else {
                        let tileW = 166 * scale
                        let tileH = 110 * scale
                        let gap = 10 * scale
                        let pad = 3.5 * scale
                        VStack(spacing: gap) {
                            HStack(spacing: gap) {
                                framedPhotoTile(shown[0], width: tileW, height: tileH, pad: pad)
                                framedPhotoTile(shown[1], width: tileW, height: tileH, pad: pad)
                            }
                            if shown.count >= 3 {
                                HStack(spacing: gap) {
                                    framedPhotoTile(shown[2], width: tileW, height: tileH, pad: pad)
                                    if shown.count >= 4 {
                                        framedPhotoTile(shown[3], width: tileW, height: tileH, pad: pad)
                                    }
                                }
                            }
                        }
                    }
                }

                Spacer(minLength: 6 * scale)

                HStack(alignment: .firstTextBaseline, spacing: 6 * scale) {
                    Text(progressSummary)
                        .font(.system(size: max(12, 16.5 * scale), weight: .heavy, design: .rounded))
                        .monospacedDigit()
                        .foregroundStyle(Self.persimmonAccent)
                        .lineLimit(1)
                        .minimumScaleFactor(0.75)

                    Spacer(minLength: 6 * scale)

                    Text(GameStrings.text("app.title"))
                        .font(.system(size: max(11, 12.5 * scale), weight: .bold, design: .rounded))
                        .foregroundStyle(Self.walnutMuted)
                        .lineLimit(1)
                }
                .padding(.horizontal, 22 * scale)
                .padding(.bottom, 16 * scale)
            }
            .frame(width: geo.size.width, height: geo.size.height)
            .background(Self.paperFill)
        }
        .aspectRatio(5.0 / 4.0, contentMode: .fit)
        .clipShape(RoundedRectangle(cornerRadius: compact ? 16 : 0, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: compact ? 16 : 0, style: .continuous)
                .strokeBorder(Self.cedarBorder, lineWidth: compact ? 1.4 : 2.0)
        }
        .environment(\.colorScheme, .light)
        .dynamicTypeSize(.large)
        .accessibilityElement(children: .contain)
    }

    var body: some View {
        if compact {
            cardContent
        } else {
            cardContent
                .frame(width: Self.exportWidth, height: Self.exportHeight)
        }
    }

    @MainActor
    static func renderUIImage(
        milestone: MilestoneID,
        photoIDs: [String],
        bondLevel: Int,
        catStage: CatGrowthStage,
        photosCollected: Int,
        photosTotal: Int,
        date: Date,
        calendar: Calendar
    ) -> UIImage? {
        let poster = MilestoneCollagePosterView(
            milestone: milestone,
            photoIDs: photoIDs,
            bondLevel: bondLevel,
            catStage: catStage,
            photosCollected: photosCollected,
            photosTotal: photosTotal,
            date: date,
            calendar: calendar,
            compact: false
        )
        let renderer = ImageRenderer(content: poster)
        renderer.scale = 2.0
        return renderer.uiImage
    }
}

struct MilestoneCollageShareButton: View {
    let milestone: MilestoneID
    let photoIDs: [String]
    let bondLevel: Int
    let catStage: CatGrowthStage
    let photosCollected: Int
    let photosTotal: Int
    let date: Date
    let calendar: Calendar

    @State private var renderedImage: Image?
    @State private var renderedKey: String = ""

    private var cacheKey: String {
        "\(milestone.rawValue)|\(photoIDs.joined(separator: ","))|\(bondLevel)|\(photosCollected)/\(photosTotal)|\(Int(date.timeIntervalSince1970 / 60))|\(calendar.identifier)|\(calendar.timeZone.identifier)|\(GameLocalization.shared.cacheSignature)"
    }

    private var fallbackImage: Image {
        if let lastID = photoIDs.last, let uiImg = UIImage(named: lastID) {
            return Image(uiImage: uiImg)
        }
        if let uiImg = UIImage(named: CatHomePose.happy.assetName(stage: catStage, cat: .primary)) ?? UIImage(named: DiaryCatalog.tutorialPhotoID) {
            return Image(uiImage: uiImg)
        }
        return Image(DiaryCatalog.tutorialPhotoID)
    }

    var body: some View {
        let shareTitle = GameStrings.milestoneShareTitle(milestone)
        let currentKey = cacheKey
        let activeImage = (renderedKey == currentKey ? renderedImage : nil) ?? fallbackImage
        ShareLink(
            item: activeImage,
            subject: Text(shareTitle),
            message: Text(shareTitle),
            preview: SharePreview(shareTitle, image: activeImage)
        ) {
            HStack(spacing: 6) {
                Image(systemName: "square.and.arrow.up")
                    .font(.system(size: 14, weight: .bold))
                Text(GameStrings.text("common.share"))
                    .font(RoomTheme.font(15, weight: .heavy, relativeTo: .subheadline, maxScale: 1.22))
                    .lineLimit(1)
                    .minimumScaleFactor(0.72)
            }
            .frame(maxWidth: .infinity)
        }
        .buttonStyle(SoftPaperButtonStyle())
        .onAppear {
            renderIfNeeded(for: currentKey)
        }
        .onChange(of: currentKey) { _, nextKey in
            renderIfNeeded(for: nextKey)
        }
    }

    @MainActor
    private func renderIfNeeded(for key: String) {
        guard renderedKey != key || renderedImage == nil else { return }
        if let uiImage = MilestoneCollagePosterView.renderUIImage(
            milestone: milestone,
            photoIDs: photoIDs,
            bondLevel: bondLevel,
            catStage: catStage,
            photosCollected: photosCollected,
            photosTotal: photosTotal,
            date: date,
            calendar: calendar
        ) {
            renderedImage = Image(uiImage: uiImage)
        } else {
            renderedImage = nil
        }
        renderedKey = key
    }
}

struct CompanionReportPosterView: View {
    let report: CompanionReport
    var compact: Bool = false

    var body: some View {
        VStack(spacing: compact ? 12 : 16) {
            VStack(spacing: 4) {
                Text(GameStrings.reportTitle(isDuo: report.isDuo))
                    .font(.system(size: compact ? 18 : 20, weight: .heavy, design: .rounded))
                    .foregroundStyle(RoomTheme.ink)
                    .multilineTextAlignment(.center)
                Text(GameStrings.format("report.subtitle", report.days))
                    .font(.system(size: 12, weight: .bold, design: .rounded))
                    .foregroundStyle(RoomTheme.coralDeep)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 3)
                    .background(RoomTheme.paleCoral, in: Capsule())
            }

            VStack(spacing: 8) {
                ForEach(Array(report.stats.enumerated()), id: \.offset) { _, stat in
                    HStack(spacing: 10) {
                        if case .topTreasure(let tid, _) = stat {
                            Image(tid.assetName)
                                .resizable()
                                .scaledToFit()
                                .frame(width: 34, height: 34)
                        }
                        VStack(alignment: .leading, spacing: 2) {
                            Text(GameStrings.reportStatLabel(stat))
                                .font(.system(size: 11.5, weight: .semibold, design: .rounded))
                                .foregroundStyle(RoomTheme.secondary)
                            Text(GameStrings.reportStatValue(stat))
                                .font(.system(size: 15.5, weight: .heavy, design: .rounded))
                                .foregroundStyle(RoomTheme.ink)
                        }
                        Spacer(minLength: 0)
                    }
                    .padding(.horizontal, 12)
                    .padding(.vertical, 9)
                    .background(RoomTheme.rewardPaper, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                    .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).stroke(RoomTheme.wood.opacity(0.45), lineWidth: 1))
                }
            }

            Text(GameStrings.reportClosing(report.closing))
                .font(.system(size: 13, weight: .medium, design: .rounded))
                .foregroundStyle(RoomTheme.secondary)
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.horizontal, 6)

            if !compact {
                HStack {
                    Spacer()
                    Text(GameStrings.text("app.title"))
                        .font(.system(size: 11, weight: .bold, design: .rounded))
                        .foregroundStyle(RoomTheme.secondary.opacity(0.75))
                }
            }
        }
        .padding(compact ? 4 : 24)
        .background(compact ? Color.clear : RoomTheme.paper)
        .frame(width: compact ? nil : 360)
    }
}

struct CompanionReportShareButton: View {
    let report: CompanionReport
    @State private var renderedImage: Image?

    var body: some View {
        let title = GameStrings.reportTitle(isDuo: report.isDuo)
        Group {
            if let renderedImage {
                ShareLink(
                    item: renderedImage,
                    preview: SharePreview(title, image: renderedImage)
                ) {
                    Label(GameStrings.text("report.share"), systemImage: "square.and.arrow.up")
                }
                .buttonStyle(SoftPaperButtonStyle())
            } else {
                ProgressView()
                    .controlSize(.small)
            }
        }
        .task(id: "\(report.days)-\(GameLocalization.shared.cacheSignature)") {
            let poster = CompanionReportPosterView(report: report, compact: false)
                .overlay(RoundedRectangle(cornerRadius: 14).stroke(RoomTheme.gold.opacity(0.65), lineWidth: 2).padding(8))
                .environment(\.colorScheme, .light)
                .dynamicTypeSize(.large)
            let renderer = ImageRenderer(content: poster)
            renderer.scale = 2.0
            #if canImport(UIKit)
            if let uiImage = renderer.uiImage {
                renderedImage = Image(uiImage: uiImage)
            }
            #endif
        }
    }
}

// MARK: - Native Polaroid Postcard Renderer & ShareLink

struct PolaroidPostcardView: View {
    let photoID: String
    let title: String
    let caption: String
    let capturedAt: Int64?
    let createdAt: Int64
    let calendar: Calendar

    private var albumTier: AlbumTier? { DiaryCatalog.albumPhotoDef(photoID)?.tier }
    private var festivalPhoto: FestivalPhotoDef? { DiaryCatalog.festivalPhotoDef(photoID) }
    private var isRare: Bool { DiaryCatalog.photoDef(photoID)?.isRare == true }

    private var dayNumber: Int? {
        guard let capturedAt else { return nil }
        return DayClock.daysTogether(createdAt: createdAt, now: capturedAt, calendar: calendar)
    }

    private var weatherSymbol: String? {
        guard let capturedAt else { return nil }
        let dk = DayClock.dayKey(for: capturedAt, calendar: calendar)
        if DiaryHome.isRainyDay(dayKey: dk) { return "cloud.rain.fill" }
        if DiaryHome.isNightHour(DayClock.hour(for: capturedAt, calendar: calendar)) { return "moon.fill" }
        return "sun.max.fill"
    }

    private var formattedDate: String {
        guard let capturedAt else { return GameStrings.text("postcard.memoryDate") }
        let c = DayClock.gregorianComponents(for: capturedAt, calendar: calendar)
        return String(format: "%04d.%02d.%02d", c.year, c.month, c.day)
    }

    var body: some View {
        let xmasPaper = Color(red: 0.992, green: 0.965, blue: 0.925)
        let xmasPine = Color(red: 0.373, green: 0.541, blue: 0.420)
        let xmasBerry = Color(red: 0.706, green: 0.325, blue: 0.357)
        let paperColor = festivalPhoto != nil
            ? xmasPaper
            : (albumTier == .dream ? Color(red: 1.0, green: 0.976, blue: 0.922) : Color(red: 0.992, green: 0.973, blue: 0.937))
        let goldAccent = Color(red: 0.788, green: 0.588, blue: 0.184)

        ZStack {
            paperColor

            if festivalPhoto != nil {
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .stroke(xmasPine, lineWidth: 2)
                    .padding(10)
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .stroke(xmasBerry, lineWidth: 1.2)
                    .padding(15)
            } else if albumTier == .dream || albumTier == .season {
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .stroke(albumTier == .dream ? goldAccent : goldAccent.opacity(0.55), lineWidth: albumTier == .dream ? 3 : 2)
                    .padding(12)
            }

            VStack(alignment: .leading, spacing: 14) {
                ZStack(alignment: .topTrailing) {
                    Image(decorative: photoID)
                        .resizable()
                        .scaledToFill()
                        .frame(width: 300, height: 225)
                        .clipped()
                        .clipShape(RoundedRectangle(cornerRadius: 4))
                        .overlay(RoundedRectangle(cornerRadius: 4).stroke(RoomTheme.wood.opacity(0.45), lineWidth: 1.5))
                        .accessibilityHidden(true)

                    // Tilted circular postmark stamp (festive MERRY XMAS stamp for festival photos)
                    let stampColor = festivalPhoto != nil ? xmasBerry : RoomTheme.coralDeep
                    ZStack {
                        Circle()
                            .fill(paperColor.opacity(0.92))
                            .frame(width: 58, height: 58)
                        Circle()
                            .stroke(stampColor.opacity(0.82), lineWidth: 1.8)
                            .frame(width: 54, height: 54)
                        Circle()
                            .stroke(stampColor.opacity(0.58), lineWidth: 1)
                            .frame(width: 46, height: 46)
                        if festivalPhoto != nil {
                            VStack(spacing: 1) {
                                HStack(spacing: 3) {
                                    Image(systemName: "snowflake")
                                        .font(.system(size: 7.5, weight: .bold)) // lint:allow-decorative-stamp
                                        .foregroundStyle(xmasPine)
                                    Image(systemName: "pawprint.fill")
                                        .font(.system(size: 13, weight: .bold))
                                        .foregroundStyle(xmasBerry.opacity(0.88))
                                    Image(systemName: "snowflake")
                                        .font(.system(size: 7.5, weight: .bold)) // lint:allow-decorative-stamp
                                        .foregroundStyle(xmasPine)
                                }
                                Text("MERRY XMAS")
                                    .font(.system(size: 6.2, weight: .black, design: .rounded)) // lint:allow-decorative-stamp
                                    .foregroundStyle(xmasBerry.opacity(0.9))
                            }
                        } else {
                            VStack(spacing: 1) {
                                Image(systemName: weatherSymbol ?? "pawprint.fill")
                                    .font(.system(size: 14, weight: .bold))
                                    .foregroundStyle(RoomTheme.coralDeep.opacity(0.82))
                                Text(dayNumber.map { GameStrings.format("postcard.dayStamp", $0) } ?? GameStrings.text("postcard.memoryStamp"))
                                    .font(.system(size: 8.5, weight: .black, design: .rounded)) // lint:allow-decorative-stamp
                                    .foregroundStyle(RoomTheme.coralDeep.opacity(0.82))
                            }
                        }
                    }
                    .rotationEffect(.degrees(-10))
                    .offset(x: 10, y: -10)
                }

                VStack(alignment: .leading, spacing: 6) {
                    HStack(spacing: 8) {
                        Text(title)
                            .font(.system(size: 19, weight: .heavy, design: .rounded))
                            .foregroundStyle(RoomTheme.ink)
                        if let fest = festivalPhoto {
                            Text(GameStrings.festivalLimitedTag(fest.festival))
                                .font(.system(size: 11, weight: .black, design: .rounded))
                                .foregroundStyle(.white)
                                .padding(.horizontal, 7)
                                .padding(.vertical, 3)
                                .background(xmasBerry, in: Capsule())
                        } else if let tier = albumTier {
                            Text("\(tier.stars) \(GameStrings.albumTierName(tier))")
                                .font(.system(size: 11, weight: .black, design: .rounded))
                                .foregroundStyle(RoomTheme.rareBadgeInk)
                                .padding(.horizontal, 7)
                                .padding(.vertical, 3)
                                .background(RoomTheme.rareBadgeFill, in: Capsule())
                        } else if isRare {
                            Text(GameStrings.text("diary.rareSparkleBadge"))
                                .font(.system(size: 11, weight: .black, design: .rounded))
                                .foregroundStyle(RoomTheme.rareBadgeInk)
                                .lineLimit(1)
                                .fixedSize(horizontal: true, vertical: false)
                                .padding(.horizontal, 8)
                                .frame(height: 20)
                                .background(RoomTheme.rareBadgeFill, in: Capsule())
                        }
                    }

                    Text(caption)
                        .font(.system(size: 13.5, weight: .medium, design: .rounded))
                        .foregroundStyle(RoomTheme.secondary)
                        .lineLimit(3)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .padding(.horizontal, 4)

                Spacer(minLength: 6)

                HStack {
                    Spacer()
                    Text("\(formattedDate) · \(GameStrings.text("app.title"))")
                        .font(.system(size: 11, weight: .bold, design: .rounded))
                        .foregroundStyle(RoomTheme.secondary.opacity(0.75))
                }
            }
            .padding(24)
        }
        .frame(width: 348, height: 464)
        .environment(\.colorScheme, .light)
        .dynamicTypeSize(.large)
        .accessibilityElement(children: .contain)
    }
}

struct PostcardShareButton: View {
    let photoID: String
    let capturedAt: Int64?
    let createdAt: Int64
    let calendar: Calendar
    var labelKey: String = "postcard.share"
    var expandHorizontally: Bool = false

    @State private var renderedImage: Image?
    @State private var renderedKey: String = ""

    private var cacheKey: String {
        "\(photoID)|\(capturedAt ?? -1)|\(createdAt)|\(calendar.identifier)|\(calendar.timeZone.identifier)|\(GameLocalization.shared.cacheSignature)"
    }

    private var fallbackImage: Image {
        #if canImport(UIKit)
        if let uiImage = UIImage(named: photoID) ?? UIImage(named: DiaryCatalog.tutorialPhotoID) {
            return Image(uiImage: uiImage)
        }
        #endif
        return Image(photoID)
    }

    var body: some View {
        let shareTitle = GameStrings.photoShareTitle(photoID)
        let currentKey = cacheKey
        let activeImage = (renderedKey == currentKey ? renderedImage : nil) ?? fallbackImage
        ShareLink(
            item: activeImage,
            subject: Text(shareTitle),
            message: Text(shareTitle),
            preview: SharePreview(shareTitle, image: activeImage)
        ) {
            Label(GameStrings.text(labelKey), systemImage: "square.and.arrow.up")
                .font(.system(size: 15, weight: .heavy, design: .rounded))
                .lineLimit(1)
                .minimumScaleFactor(0.82)
                .frame(maxWidth: expandHorizontally ? .infinity : nil)
        }
        .buttonStyle(SoftPaperButtonStyle())
        .onAppear {
            renderPostcard(for: currentKey)
        }
        .onChange(of: currentKey) { _, nextKey in
            renderPostcard(for: nextKey)
        }
    }

    @MainActor
    private func renderPostcard(for key: String) {
        guard renderedKey != key || renderedImage == nil else { return }
        let card = PolaroidPostcardView(
            photoID: photoID,
            title: GameStrings.photoTitle(photoID),
            caption: GameStrings.photoCaption(photoID),
            capturedAt: capturedAt,
            createdAt: createdAt,
            calendar: calendar
        )
        .environment(\.colorScheme, .light)
        let renderer = ImageRenderer(content: card)
        renderer.scale = 2.0
        #if canImport(UIKit)
        if let uiImage = renderer.uiImage {
            renderedImage = Image(uiImage: uiImage)
            renderedKey = key
        } else {
            renderedImage = nil
            renderedKey = key
        }
        #endif
    }
}

// MARK: - Christmas Festival Stamp Card Sheet

struct FestivalSheetView: View {
    @Bindable var store: DiaryAppStore
    @Environment(\.dismiss) private var dismiss
    @State private var lastClaimedStep: Int?

    var body: some View {
        NavigationStack {
            Group {
                if let fp = store.festivalProgress {
                    let def = fp.festival.def
                    let progress = fp.progress
                    let readySet = Set(store.festivalClaimableSteps)
                    let endingSoon = DiaryFestival.isEndingSoon(fp.festival, dayKey: fp.dayKey)
                    let allDone = progress.claimed.count >= def.stations.count
                    let hasCard = allDone && store.state.festivalCards.contains(def.id)

                    ScrollView {
                        VStack(spacing: 14) {
                            // Festival Header Banner
                            VStack(spacing: 6) {
                                HStack(spacing: 10) {
                                    Image(def.iconAssetName)
                                        .resizable()
                                        .scaledToFit()
                                        .frame(width: 44, height: 44)
                                    VStack(alignment: .leading, spacing: 3) {
                                        Text(GameStrings.festivalName(def.id))
                                            .font(RoomTheme.headlineFont)
                                            .foregroundStyle(RoomTheme.festiveBerryText)
                                        Text("\(def.fromMonth).\(def.fromDay)–\(def.toMonth).\(def.toDay) · \(GameStrings.format("festival.\(def.id.rawValue).currencyCount", progress.points))")
                                            .font(RoomTheme.font(13, weight: .heavy, relativeTo: .footnote))
                                            .foregroundStyle(RoomTheme.coralDeep)
                                    }
                                    Spacer()
                                }
                                Text(GameStrings.text(endingSoon ? "festival.\(def.id.rawValue).hintEnding" : "festival.\(def.id.rawValue).hintNormal"))
                                    .font(RoomTheme.font(12, weight: .semibold, relativeTo: .caption1))
                                    .foregroundStyle(RoomTheme.secondary)
                                    .frame(maxWidth: .infinity, alignment: .leading)
                            }
                            .padding(14)
                            .background(RoomTheme.festivePaper, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
                            .overlay(RoundedRectangle(cornerRadius: 18, style: .continuous).stroke(RoomTheme.festivePine.opacity(0.65), lineWidth: 1.4))

                            // 5 Cumulative Stations
                            VStack(spacing: 9) {
                                ForEach(def.stations) { station in
                                    let isClaimed = progress.claimed.contains(station.step)
                                    let isReady = readySet.contains(station.step)
                                    let giftsText = station.rewards
                                        .map { GameStrings.festivalRewardLabel($0, festival: def.id) }
                                        .joined(separator: " + ")
                                    let subtitle: String = if isClaimed {
                                        giftsText
                                    } else if isReady {
                                        GameStrings.format("festival.readyPrefix", giftsText)
                                    } else {
                                        "\(GameStrings.festivalProgressLabel(festival: def.id, progress: progress, station: station)) · \(GameStrings.format("festival.rewardPrefix", giftsText))"
                                    }

                                    HStack(spacing: 11) {
                                        ZStack {
                                            if isClaimed {
                                                Circle()
                                                    .stroke(RoomTheme.coral, lineWidth: 1.8)
                                                    .frame(width: 34, height: 34)
                                                Image(systemName: "pawprint.fill")
                                                    .font(.system(size: 15, weight: .bold))
                                                    .foregroundStyle(RoomTheme.coralDeep)
                                                    .rotationEffect(.degrees(-12))
                                            } else {
                                                Circle()
                                                    .fill(isReady ? RoomTheme.coral : RoomTheme.track)
                                                    .frame(width: 34, height: 34)
                                                Text("\(station.step)")
                                                    .font(RoomTheme.font(14, weight: .black, relativeTo: .subheadline))
                                                    .foregroundStyle(isReady ? .white : RoomTheme.secondary)
                                            }
                                        }

                                        VStack(alignment: .leading, spacing: 3) {
                                            Text(GameStrings.festivalStationTitle(def.id, step: station.step))
                                                .font(RoomTheme.font(14.5, weight: .heavy, relativeTo: .subheadline))
                                                .foregroundStyle(RoomTheme.ink)
                                            Text(subtitle)
                                                .font(RoomTheme.font(11.5, weight: .semibold, relativeTo: .caption1))
                                                .foregroundStyle(isReady ? RoomTheme.coralDeep : RoomTheme.secondary)
                                                .fixedSize(horizontal: false, vertical: true)
                                        }

                                        Spacer(minLength: 4)

                                        if isReady {
                                            Button(GameStrings.text("festival.claim")) {
                                                let result = store.claimFestivalStation(station.step)
                                                if case .claimed(_, _, _, _, let completedAll) = result {
                                                    lastClaimedStep = station.step
                                                    if completedAll {
                                                        dismiss()
                                                    }
                                                }
                                            }
                                            .font(RoomTheme.controlFont)
                                            .foregroundStyle(.white)
                                            .padding(.horizontal, 14)
                                            .frame(minHeight: 38)
                                            .background(RoomTheme.coral, in: Capsule())
                                            .shadow(color: RoomTheme.coralShadow.opacity(0.35), radius: 4, y: 2)
                                            .frame(minHeight: 44)
                                            .contentShape(Rectangle())
                                            .buttonStyle(.plain)
                                            .accessibilityIdentifier("festivalClaimButton_\(station.step)")
                                        } else if isClaimed {
                                            Text(GameStrings.text("festival.claimed"))
                                                .font(RoomTheme.font(12, weight: .heavy, relativeTo: .caption1))
                                                .foregroundStyle(RoomTheme.festivePineText)
                                                .padding(.horizontal, 8)
                                                .padding(.vertical, 4)
                                                .background(RoomTheme.festivePine.opacity(0.16), in: Capsule())
                                        }
                                    }
                                    .padding(12)
                                    .background(
                                        isReady ? RoomTheme.rewardPaper : (isClaimed ? RoomTheme.festivePine.opacity(0.10) : RoomTheme.paper),
                                        in: RoundedRectangle(cornerRadius: 16, style: .continuous)
                                    )
                                    .overlay(
                                        RoundedRectangle(cornerRadius: 16, style: .continuous)
                                            .stroke(isReady ? RoomTheme.coral.opacity(0.8) : RoomTheme.wood.opacity(0.45), lineWidth: isReady ? 1.5 : 1)
                                    )
                                }
                            }

                            // Neighbor / Cat Quote Box
                            let quoteText: String = {
                                if let step = lastClaimedStep,
                                   let station = def.stations.first(where: { $0.step == step }) {
                                    let prefix: String = switch station.speaker {
                                    case .cat: ""
                                    case .customer(let c): "\(GameStrings.customerName(c))："
                                    }
                                    return prefix + GameStrings.festivalStationMessage(def.id, step: step)
                                }
                                return GameStrings.text(allDone ? "festival.\(def.id.rawValue).allDone" : "festival.\(def.id.rawValue).stampPrompt")
                            }()
                            Text(quoteText)
                                .font(RoomTheme.font(13, weight: .semibold, relativeTo: .footnote))
                                .foregroundStyle(RoomTheme.ink)
                                .multilineTextAlignment(.center)
                                .fixedSize(horizontal: false, vertical: true)
                                .padding(13)
                                .frame(maxWidth: .infinity)
                                .background(RoomTheme.festivePaper, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                                .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).stroke(RoomTheme.wood.opacity(0.45), lineWidth: 1))

                            if hasCard {
                                Button(GameStrings.text("festival.\(def.id.rawValue).rewatchCard")) {
                                    dismiss()
                                    store.openFestivalCard(def.id)
                                }
                                .buttonStyle(WarmButtonStyle(fill: RoomTheme.festiveBerry, shadowColor: RoomTheme.festiveBerry.opacity(0.6)))
                                .accessibilityIdentifier("festivalRewatchCardButton")
                            }
                        }
                        .padding(16)
                    }
                } else {
                    Color.clear.onAppear { dismiss() }
                }
            }
            .background(RoomTheme.cream.ignoresSafeArea())
            .navigationTitle(GameStrings.festivalName(.christmas))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button(GameStrings.text("common.done")) { dismiss() }
                        .fontWeight(.bold)
                        .foregroundStyle(RoomTheme.coralDeep)
                }
            }
        }
        .presentationDetents([.large])
    }
}

// MARK: - Christmas Letter Card Overlay & Shareable Poster

struct FestivalCardPosterView: View {
    let festival: FestivalID
    let daysTogether: Int
    let isDuo: Bool
    var compact: Bool = false

    private let xmasPaper = Color(red: 0.992, green: 0.965, blue: 0.925)
    private let pine = Color(red: 0.373, green: 0.541, blue: 0.420)
    private let berry = Color(red: 0.706, green: 0.325, blue: 0.357)

    var body: some View {
        let def = DiaryFestival.def(for: festival)
        ZStack {
            xmasPaper

            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .stroke(pine, lineWidth: 2)
                .padding(8)
            RoundedRectangle(cornerRadius: 9, style: .continuous)
                .stroke(berry, lineWidth: 1.2)
                .padding(13)

            VStack(spacing: compact ? 14 : 18) {
                HStack(spacing: 6) {
                    Image(systemName: "snowflake")
                        .font(.system(size: 12, weight: .bold))
                        .foregroundStyle(pine)
                    Text(GameStrings.text("festival.card.\(festival.rawValue).header"))
                        .font(.system(size: compact ? 16 : 18, weight: .heavy, design: .rounded))
                        .foregroundStyle(berry)
                        .multilineTextAlignment(.center)
                    Image(systemName: "snowflake")
                        .font(.system(size: 12, weight: .bold))
                        .foregroundStyle(pine)
                }

                ZStack(alignment: .topTrailing) {
                    VStack(spacing: 6) {
                        Image(def.cardPhotoID)
                            .resizable()
                            .scaledToFill()
                            .frame(width: compact ? 228 : 276, height: compact ? 171 : 207)
                            .clipped()
                            .clipShape(RoundedRectangle(cornerRadius: 4))
                        HStack {
                            Spacer()
                            Image(systemName: "snowflake")
                                .font(.system(size: 11, weight: .bold))
                                .foregroundStyle(pine)
                        }
                    }
                    .padding(10)
                    .background(Color(red: 1, green: 0.992, blue: 0.973), in: RoundedRectangle(cornerRadius: 6))
                    .shadow(color: RoomTheme.ink.opacity(0.18), radius: 7, y: 4)
                    .rotationEffect(.degrees(-2.2))

                    ZStack {
                        Circle()
                            .fill(xmasPaper.opacity(0.92))
                            .frame(width: 52, height: 52)
                        Circle()
                            .stroke(berry.opacity(0.85), lineWidth: 1.6)
                            .frame(width: 48, height: 48)
                        Circle()
                            .stroke(berry.opacity(0.55), lineWidth: 1)
                            .frame(width: 40, height: 40)
                        VStack(spacing: 1) {
                            Image(systemName: "pawprint.fill")
                                .font(.system(size: 12, weight: .bold))
                                .foregroundStyle(berry)
                            Text("MERRY XMAS")
                                .font(.system(size: 5.5, weight: .black, design: .rounded)) // lint:allow-decorative-stamp
                                .foregroundStyle(berry)
                        }
                    }
                    .rotationEffect(.degrees(-10))
                    .offset(x: 12, y: -10)
                }

                Text(GameStrings.festivalCardBody(festival, days: daysTogether, isDuo: isDuo))
                    .font(.system(size: compact ? 14 : 15, weight: .semibold, design: .rounded))
                    .foregroundStyle(Color(red: 0.420, green: 0.337, blue: 0.286))
                    .lineSpacing(4)
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal, 6)

                VStack(alignment: .trailing, spacing: 3) {
                    Text(GameStrings.text("festival.card.\(festival.rawValue).signature"))
                        .font(.system(size: 11.5, weight: .bold, design: .rounded))
                        .foregroundStyle(Color(red: 0.420, green: 0.337, blue: 0.286))
                        .multilineTextAlignment(.trailing)
                    Text(GameStrings.text("app.title"))
                        .font(.system(size: 11, weight: .bold, design: .rounded))
                        .foregroundStyle(RoomTheme.secondary.opacity(0.8))
                }
                .frame(maxWidth: .infinity, alignment: .trailing)
                .padding(.horizontal, 6)
            }
            .padding(compact ? 22 : 28)
        }
        .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
        .frame(width: compact ? nil : 360)
        .environment(\.colorScheme, .light)
    }
}

struct FestivalCardShareButton: View {
    let festival: FestivalID
    let daysTogether: Int
    let isDuo: Bool
    @State private var renderedImage: Image?

    var body: some View {
        let title = GameStrings.festivalName(festival)
        Group {
            if let renderedImage {
                ShareLink(
                    item: renderedImage,
                    preview: SharePreview(title, image: renderedImage)
                ) {
                    Label(GameStrings.text("festival.card.share"), systemImage: "square.and.arrow.up")
                }
                .buttonStyle(SoftPaperButtonStyle())
            } else {
                ProgressView()
                    .controlSize(.small)
            }
        }
        .task(id: "\(festival.rawValue)-\(daysTogether)-\(isDuo)-\(GameLocalization.shared.cacheSignature)") {
            let poster = FestivalCardPosterView(festival: festival, daysTogether: daysTogether, isDuo: isDuo, compact: false)
                .environment(\.colorScheme, .light)
                .dynamicTypeSize(.large)
            let renderer = ImageRenderer(content: poster)
            renderer.scale = 2.0
            #if canImport(UIKit)
            if let uiImage = renderer.uiImage {
                renderedImage = Image(uiImage: uiImage)
            }
            #endif
        }
    }
}

struct FestivalCardOverlayView: View {
    let festival: FestivalID
    let daysTogether: Int
    let isDuo: Bool
    let onClose: () -> Void

    var body: some View {
        GeometryReader { geo in
            ZStack {
                Color.black.opacity(0.55).ignoresSafeArea()
                VStack(spacing: 14) {
                    ScrollView(showsIndicators: true) {
                        FestivalCardPosterView(
                            festival: festival,
                            daysTogether: daysTogether,
                            isDuo: isDuo,
                            compact: true
                        )
                    }
                    .scrollBounceBehavior(.basedOnSize)
                    .frame(maxHeight: max(260, geo.size.height * 0.68))

                    HStack(spacing: 10) {
                        FestivalCardShareButton(festival: festival, daysTogether: daysTogether, isDuo: isDuo)
                        Button(GameStrings.text("milestone.keep"), action: onClose)
                            .buttonStyle(WarmButtonStyle(fill: RoomTheme.coral, shadowColor: RoomTheme.coralDeep))
                            .accessibilityIdentifier("festivalCardKeepButton")
                    }
                }
                .padding(16)
                .frame(maxWidth: 420)
                .background(WatercolorPanelBackground())
                .padding(.horizontal, 20)
            }
        }
    }
}
