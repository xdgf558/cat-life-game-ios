import SwiftUI
import CatGameCore

// MARK: - Order Detail Sheet

struct OrderDetailSheetView: View {
    @Bindable var store: DiaryAppStore
    let order: CustomerOrder
    @Environment(\.dismiss) private var dismiss
    @State private var inlineNotice: String?
    @State private var inlineNoticeTask: Task<Void, Never>?

    var body: some View {
        let status = store.orderCardStatus(for: order)
        let checks = store.unreservedOrderItemMatches(for: order)
        let progress = store.state.orders.customerProgress[order.customer] ?? 0
        let giftEvery = DiaryBalance.default.orders.giftEveryOrders
        let isWeekend = order.id.hasPrefix("w") || store.displayedWeekendOrder?.id == order.id
        let isFestival = DiaryFestival.isFestivalOrderID(order.id) || store.displayedFestivalOrder?.id == order.id
        let isSpecial = isWeekend || isFestival
        let unlockedStories = DiaryStories.storiesUnlocked(store.state, customer: order.customer)
        let nextStoryOrders = DiaryStories.ordersToNextStory(store.state, customer: order.customer)
        let totalStories = DiaryBalance.default.stories.milestones.count
        let rerollsLeft = max(0, DiaryBalance.default.orders.freeRerollsPerDay - store.state.orders.rerollsUsedToday)
        let isDeliverySaving = store.isSaving && !store.pendingOrderDeliveries.isEmpty
        let specialAccent: Color = isFestival ? RoomTheme.festiveBerry : RoomTheme.gold

        NavigationStack {
            ScrollView {
                VStack(spacing: 14) {
                    HStack(spacing: 12) {
                        Image(order.customer.avatarAssetName)
                            .resizable()
                            .scaledToFit()
                            .frame(width: 58, height: 58)
                            .clipShape(Circle())
                            .overlay(Circle().stroke(isSpecial ? specialAccent : RoomTheme.wood, lineWidth: 2))

                        VStack(alignment: .leading, spacing: 4) {
                            HStack(spacing: 6) {
                                Text(GameStrings.format("order.detailTitle", GameStrings.customerName(order.customer)))
                                    .font(RoomTheme.headlineFont)
                                    .foregroundStyle(RoomTheme.ink)
                                if isFestival {
                                    Text(GameStrings.text("festival.christmas.orderBadge"))
                                        .font(RoomTheme.badgeFont)
                                        .foregroundStyle(.white)
                                        .padding(.horizontal, 7)
                                        .padding(.vertical, 2)
                                        .background(RoomTheme.festiveBerry, in: Capsule())
                                } else if isWeekend {
                                    Text(GameStrings.text("weekend.badge"))
                                        .font(RoomTheme.badgeFont)
                                        .foregroundStyle(RoomTheme.rareBadgeInk)
                                        .padding(.horizontal, 7)
                                        .padding(.vertical, 2)
                                        .background(RoomTheme.rareBadgeFill, in: Capsule())
                                }
                            }
                            if isFestival {
                                Text(GameStrings.festivalOrderLine(.christmas, customer: order.customer))
                                    .font(.caption.weight(.semibold))
                                    .foregroundStyle(RoomTheme.secondary)
                            } else if isWeekend {
                                Text(GameStrings.weekendOrderLine(for: order.customer))
                                    .font(.caption.weight(.semibold))
                                    .foregroundStyle(RoomTheme.secondary)
                            }
                            HStack(spacing: 4) {
                                AssetOrSymbol(asset: "ui_coin", symbol: "dollarsign.circle.fill", size: 15, tint: RoomTheme.gold)
                                Text(GameStrings.format("order.wageLabel", order.wage))
                                    .font(.system(size: 14, weight: .heavy, design: .rounded))
                                    .foregroundStyle(RoomTheme.gold)
                            }
                            Text(GameStrings.format("order.customerProgress", min(progress, giftEvery), giftEvery))
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(RoomTheme.secondary)
                        }
                        Spacer()
                    }
                    .padding(14)
                    .background(RoomTheme.paper, in: RoundedRectangle(cornerRadius: 18))
                    .overlay(RoundedRectangle(cornerRadius: 18).stroke((isSpecial ? specialAccent : RoomTheme.wood).opacity(0.75), lineWidth: 1.3))

                    VStack(spacing: 10) {
                        ForEach(Array(order.items.enumerated()), id: \.offset) { idx, item in
                            let hasIt = idx < checks.count && checks[idx]
                            let isPinned = store.state.target?.item == item && store.state.target?.orderID == order.id
                            HStack(spacing: 12) {
                                Image(item.assetName)
                                    .resizable()
                                    .scaledToFit()
                                    .frame(width: 44, height: 44)
                                    .padding(4)
                                    .background(RoomTheme.cream, in: RoundedRectangle(cornerRadius: 12))

                                VStack(alignment: .leading, spacing: 2) {
                                    Text(GameStrings.itemName(item))
                                        .font(.system(size: 15, weight: .heavy, design: .rounded))
                                        .foregroundStyle(RoomTheme.ink)
                                    Text(GameStrings.format("common.lvFormat", item.level))
                                        .font(.caption.weight(.bold))
                                        .foregroundStyle(RoomTheme.secondary)
                                }
                                Spacer()
                                if hasIt {
                                    Image(systemName: "checkmark.circle.fill")
                                        .font(.title3)
                                        .foregroundStyle(RoomTheme.mint)
                                } else {
                                    Button(isPinned ? GameStrings.text("workshop.clearTarget") : GameStrings.text("workshop.pinTarget")) {
                                        if isPinned { store.clearTarget() }
                                        else { store.setTarget(item: item, orderID: order.id) }
                                    }
                                    .font(RoomTheme.controlFont)
                                    .foregroundStyle(isPinned ? RoomTheme.coralDeep : RoomTheme.ink)
                                    .padding(.horizontal, 13)
                                    .frame(minHeight: 38)
                                    .background(isPinned ? RoomTheme.paleCoral : RoomTheme.chipBg, in: Capsule())
                                    .frame(minHeight: 44)
                                    .contentShape(Rectangle())
                                }
                            }
                            .padding(12)
                            .background(RoomTheme.paper, in: RoundedRectangle(cornerRadius: 16))
                            .overlay(RoundedRectangle(cornerRadius: 16).stroke(RoomTheme.wood.opacity(0.6), lineWidth: 1))
                        }
                    }

                    // Customer Serialized Stories Replay Section
                    VStack(alignment: .leading, spacing: 8) {
                        HStack {
                            Text(GameStrings.format("story.sectionTitle", unlockedStories, totalStories))
                                .font(.system(size: 13.5, weight: .heavy, design: .rounded))
                                .foregroundStyle(RoomTheme.ink)
                            Spacer()
                            if let remaining = nextStoryOrders {
                                Text(GameStrings.format("story.nextHint", remaining))
                                    .font(.caption2.weight(.bold))
                                    .foregroundStyle(RoomTheme.secondary)
                            }
                        }

                        if unlockedStories > 0 {
                            ForEach(0..<unlockedStories, id: \.self) { idx in
                                Text(GameStrings.customerStoryText(customer: order.customer, index: idx))
                                    .font(.system(size: 12.5, weight: .medium, design: .rounded))
                                    .foregroundStyle(RoomTheme.secondary)
                                    .padding(10)
                                    .frame(maxWidth: .infinity, alignment: .leading)
                                    .background(RoomTheme.rewardPaper, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                            }
                        }
                    }
                    .padding(12)
                    .background(RoomTheme.paper, in: RoundedRectangle(cornerRadius: 16))
                    .overlay(RoundedRectangle(cornerRadius: 16).stroke(RoomTheme.wood.opacity(0.5), lineWidth: 1))

                    HStack(spacing: 12) {
                        if !isSpecial {
                            Button(
                                rerollsLeft > 0
                                    ? GameStrings.format("order.rerollCount", rerollsLeft)
                                    : GameStrings.text("order.rerollExhausted")
                            ) {
                                let ok = store.rerollOrder(order.id)
                                if !ok {
                                    showInlineNotice(store.notices.toast ?? GameStrings.text("order.rerollUsed"))
                                }
                            }
                            .buttonStyle(SoftPaperButtonStyle())
                            .opacity(rerollsLeft > 0 ? 1.0 : 0.55)
                            .frame(maxWidth: .infinity)
                            .disabled(isDeliverySaving)
                            .accessibilityIdentifier("orderRerollButton")
                        }

                        Button(
                            status == .saving
                                ? GameStrings.text("common.saving")
                                : (status == .retrySave ? GameStrings.text("save.retry") : GameStrings.text("order.deliver"))
                        ) {
                            if status == .retrySave {
                                store.retrySaveNow()
                            } else {
                                store.deliverOrder(order.id)
                            }
                            dismiss()
                        }
                        .buttonStyle(WarmButtonStyle(fill: status == .retrySave ? RoomTheme.coral : RoomTheme.mint, shadowColor: status == .retrySave ? RoomTheme.coralDeep : RoomTheme.darkMint))
                        .frame(maxWidth: .infinity)
                        .disabled(status == .saving || status == .incomplete)
                    }
                }
                .padding(16)
            }
            .background(RoomTheme.cream.ignoresSafeArea())
            .overlay(alignment: .bottom) {
                if let notice = inlineNotice {
                    HStack(spacing: 8) {
                        Image(systemName: "pawprint.fill")
                            .font(.system(size: 12))
                            .foregroundStyle(RoomTheme.coral)
                        Text(notice)
                            .font(.system(size: 13, weight: .bold, design: .rounded))
                            .foregroundStyle(RoomTheme.ink)
                            .multilineTextAlignment(.center)
                    }
                    .padding(.horizontal, 16)
                    .padding(.vertical, 10)
                    .background(WarmGlassBackground(cornerRadius: 18, tintOpacity: 0.96))
                    .padding(.horizontal, 20)
                    .padding(.bottom, 18)
                    .transition(.move(edge: .bottom).combined(with: .opacity))
                }
            }
            .animation(.spring(response: 0.28, dampingFraction: 0.8), value: inlineNotice)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button(GameStrings.text("common.close")) { dismiss() }
                        .fontWeight(.bold)
                        .foregroundStyle(RoomTheme.coralDeep)
                }
            }
        }
        .presentationDetents([.medium, .large])
        .onDisappear {
            inlineNoticeTask?.cancel()
            inlineNoticeTask = nil
        }
    }

    private func showInlineNotice(_ message: String) {
        inlineNoticeTask?.cancel()
        inlineNotice = message
        inlineNoticeTask = Task {
            try? await Task.sleep(for: .seconds(2.4))
            guard !Task.isCancelled else { return }
            inlineNotice = nil
        }
    }
}

// MARK: - Watercolor Parchment Ad Offer Modal (Fair Equal-Size Buttons)

struct AdOfferOverlayView: View {
    let offer: AdOffer
    let currentCoins: Int
    let onWatch: () -> Void
    let onRefuse: () -> Void

    var body: some View {
        ZStack {
            Color.black.opacity(0.45).ignoresSafeArea()
            VStack(spacing: 16) {
                switch offer {
                case .material(let m):
                    materialContent(m)
                case .wage(let w):
                    wageContent(w)
                }
            }
            .padding(24)
            .background(WatercolorPanelBackground())
            .padding(.horizontal, 24)
        }
    }

    @ViewBuilder
    private func materialContent(_ offer: MaterialOffer) -> some View {
        Text(GameStrings.text("ad.materialTitle"))
            .font(.system(size: 19, weight: .heavy, design: .rounded))
            .foregroundStyle(RoomTheme.ink)

        ZStack {
            Circle()
                .fill(RoomTheme.rewardPaper)
                .frame(width: 88, height: 88)
                .overlay(Circle().stroke(RoomTheme.wood, lineWidth: 1.5))
            Image(offer.target.assetName)
                .resizable()
                .scaledToFit()
                .frame(width: 66, height: 66)
        }

        Text(
            offer.catIsHungry
                ? GameStrings.format("ad.materialHungryHeadline", offer.count, GameStrings.itemName(offer.item))
                : GameStrings.format("ad.materialHeadline", offer.count, GameStrings.itemName(offer.item), GameStrings.itemName(offer.target))
        )
        .font(.system(size: 15, weight: .bold, design: .rounded))
        .foregroundStyle(RoomTheme.ink)
        .multilineTextAlignment(.center)

        VStack(spacing: 5) {
            ProgressView(value: Double(offer.completedUnits), total: Double(max(1, offer.totalUnits)))
                .tint(RoomTheme.mint)
            Text(GameStrings.format("ad.materialProgress", GameStrings.itemName(offer.target), offer.completedUnits, offer.totalUnits))
                .font(.caption.weight(.bold))
                .foregroundStyle(RoomTheme.secondary)
        }

        HStack(spacing: 10) {
            Button(GameStrings.text("ad.materialRefuse"), action: onRefuse)
                .buttonStyle(SoftPaperButtonStyle())
                .frame(maxWidth: .infinity)
            Button(GameStrings.format("ad.materialWatch", offer.count, GameStrings.itemName(offer.item)), action: onWatch)
                .buttonStyle(WarmButtonStyle())
                .frame(maxWidth: .infinity)
        }
    }

    @ViewBuilder
    private func wageContent(_ offer: WageOffer) -> some View {
        Text(GameStrings.text("ad.wageTitle"))
            .font(.system(size: 19, weight: .heavy, design: .rounded))
            .foregroundStyle(RoomTheme.ink)

        Text(GameStrings.format("ad.wageHeadline", offer.amount))
            .font(.system(size: 15, weight: .heavy, design: .rounded))
            .foregroundStyle(RoomTheme.darkMint)

        if let furn = offer.furniture, let price = offer.furniturePrice {
            HStack(spacing: 12) {
                Image(furn.assetName)
                    .resizable()
                    .scaledToFit()
                    .frame(width: 56, height: 56)
                    .padding(5)
                    .background(RoomTheme.paper, in: RoundedRectangle(cornerRadius: 12))
                VStack(alignment: .leading, spacing: 5) {
                    let afterCoins = currentCoins + offer.amount
                    let shortAfter = max(0, price - afterCoins)
                    Text(
                        shortAfter == 0
                            ? GameStrings.format("ad.wageWishComplete", offer.amount, GameStrings.furnitureName(furn))
                            : GameStrings.format("ad.wageWishProgress", GameStrings.furnitureName(furn), offer.amount, shortAfter)
                    )
                    .font(.system(size: 13, weight: .bold, design: .rounded))
                    .foregroundStyle(RoomTheme.ink)
                    ProgressView(value: Double(min(price, afterCoins)), total: Double(max(1, price)))
                        .tint(RoomTheme.gold)
                }
            }
            .padding(12)
            .background(RoomTheme.rewardPaper, in: RoundedRectangle(cornerRadius: 16))
            .overlay(RoundedRectangle(cornerRadius: 16).stroke(RoomTheme.rewardBorder, lineWidth: 1))
        } else {
            Text(GameStrings.format("ad.wagePlain", offer.amount))
                .font(.system(size: 14, weight: .semibold))
                .foregroundStyle(RoomTheme.secondary)
                .multilineTextAlignment(.center)
        }

        HStack(spacing: 10) {
            Button(GameStrings.text("ad.wageRefuse"), action: onRefuse)
                .buttonStyle(SoftPaperButtonStyle())
                .frame(maxWidth: .infinity)
            Button(GameStrings.format("ad.wageWatch", offer.amount), action: onWatch)
                .buttonStyle(WarmButtonStyle(fill: RoomTheme.coral, shadowColor: RoomTheme.coralDeep))
                .frame(maxWidth: .infinity)
        }
    }
}

#if DEBUG
// MARK: - Debug Mock Rewarded Ad Player

struct MockAdPlaybackOverlayView: View {
    let slot: AdSlot
    let onFinish: (AdPlayResult) -> Void
    @State private var remaining = 3

    var body: some View {
        ZStack {
            Color.black.opacity(0.86).ignoresSafeArea()
            VStack(spacing: 18) {
                Image(systemName: "play.rectangle.fill")
                    .font(.system(size: 48))
                    .foregroundStyle(RoomTheme.gold)
                Text(GameStrings.text("ad.mockTitle"))
                    .font(.system(size: 20, weight: .heavy, design: .rounded))
                    .foregroundStyle(.white)
                Text(GameStrings.text("ad.mockSubtitle"))
                    .font(.footnote)
                    .foregroundStyle(.white.opacity(0.8))
                    .multilineTextAlignment(.center)
                    .padding(.horizontal, 16)

                if remaining > 0 {
                    Text("\(remaining)s")
                        .font(.system(size: 32, weight: .black, design: .rounded))
                        .monospacedDigit()
                        .foregroundStyle(RoomTheme.gold)
                }

                VStack(spacing: 10) {
                    Button(GameStrings.text("ad.mockFinish")) {
                        onFinish(.ended)
                    }
                    .buttonStyle(WarmButtonStyle())
                    .disabled(remaining > 0)

                    HStack(spacing: 10) {
                        Button(GameStrings.text("ad.mockCloseEarly")) {
                            onFinish(.closed)
                        }
                        .buttonStyle(SoftPaperButtonStyle())

                        Button(GameStrings.text("ad.mockFail")) {
                            onFinish(.failed)
                        }
                        .buttonStyle(SoftPaperButtonStyle())
                    }
                }
            }
            .padding(24)
        }
        .task {
            while remaining > 0 {
                try? await Task.sleep(for: .seconds(1))
                remaining -= 1
            }
        }
    }
}
#endif

// MARK: - Polaroid Photo Reveal & Level Up Celebrations

struct PhotoRevealOverlayView: View {
    let photoID: String
    let capturedAt: Int64?
    let createdAt: Int64
    let calendar: Calendar
    var furnitureRoomSnapshot: RoomStageSnapshotData? = nil
    var primaryCatName: String = GameStrings.catName(.primary)
    var bondLevel: Int = 1
    var photosCollected: Int = 0
    var photosTotal: Int = DiaryMilestones.corePhotoTotal
    var homeShareTitle: String = GameStrings.defaultHomeShareTitle()
    var furnitureVisitURL: URL? = nil
    let onKeep: () -> Void

    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    var body: some View {
        let isRare = DiaryShareContent.isRarePhoto(id: photoID)
        let albumTier = DiaryCatalog.albumPhotoDef(photoID)?.tier
        let festivalPhoto = DiaryCatalog.festivalPhotoDef(photoID)

        ZStack {
            Color.black.opacity(0.52).ignoresSafeArea()
            GeometryReader { geo in
                ScrollView {
                    VStack(spacing: 16) {
                        Text(GameStrings.text("diary.newPhotoTitle"))
                            .font(RoomTheme.font(19, weight: .heavy, relativeTo: .title3, maxScale: 1.35))
                            .foregroundStyle(.white)
                            .multilineTextAlignment(.center)
                            .shadow(color: .black.opacity(0.35), radius: 4, y: 2)

                ZStack(alignment: .top) {
                    VStack(spacing: 10) {
                        Image(decorative: photoID)
                            .resizable()
                            .scaledToFit()
                            .frame(maxHeight: 220)
                            .clipShape(RoundedRectangle(cornerRadius: 8))
                            .accessibilityHidden(true)

                        if let fest = festivalPhoto {
                            Text(GameStrings.festivalLimitedTag(fest.festival))
                                .font(RoomTheme.badgeFont)
                                .foregroundStyle(.white)
                                .padding(.horizontal, 9)
                                .frame(minHeight: 22)
                                .background(RoomTheme.festiveBerry, in: Capsule())
                        } else if let tier = albumTier {
                            Text("\(tier.stars) \(GameStrings.albumTierName(tier))")
                                .font(RoomTheme.badgeFont)
                                .foregroundStyle(RoomTheme.rareBadgeInk)
                                .lineLimit(1)
                                .padding(.horizontal, 9)
                                .frame(minHeight: 22)
                                .background(RoomTheme.rareBadgeFill, in: Capsule())
                        } else if isRare {
                            Text(GameStrings.text("diary.rareSparkleBadge"))
                                .font(RoomTheme.badgeFont)
                                .foregroundStyle(RoomTheme.rareBadgeInk)
                                .lineLimit(1)
                                .padding(.horizontal, 9)
                                .frame(minHeight: 22)
                                .background(RoomTheme.rareBadgeFill, in: Capsule())
                                .accessibilityIdentifier("photoRevealRareBadge")
                        }

                        Text(GameStrings.photoTitle(photoID))
                            .font(RoomTheme.font(20, weight: .heavy, relativeTo: .title3, maxScale: 1.32))
                            .foregroundStyle(RoomTheme.ink)
                            .multilineTextAlignment(.center)
                            .fixedSize(horizontal: false, vertical: true)

                        Text(GameStrings.photoRevealSubtitle(photoID))
                            .font(RoomTheme.font(13, weight: .heavy, relativeTo: .footnote, maxScale: 1.32))
                            .foregroundStyle(isRare || albumTier == .season ? RoomTheme.gold : RoomTheme.coralDeep)
                            .multilineTextAlignment(.center)
                            .fixedSize(horizontal: false, vertical: true)
                            .accessibilityIdentifier("photoRevealSubtitle")

                        Text(GameStrings.photoCaption(photoID))
                            .font(RoomTheme.font(15, weight: .medium, relativeTo: .body, maxScale: 1.32))
                            .foregroundStyle(RoomTheme.secondary)
                            .multilineTextAlignment(.center)
                            .fixedSize(horizontal: false, vertical: true)
                            .padding(.bottom, 4)
                    }
                    .padding(16)
                    .background(festivalPhoto != nil ? RoomTheme.festivePaper : RoomTheme.polaroidPaper, in: RoundedRectangle(cornerRadius: 14))
                    .overlay {
                        if festivalPhoto != nil {
                            ZStack {
                                RoundedRectangle(cornerRadius: 14)
                                    .stroke(RoomTheme.festivePine, lineWidth: 2)
                                    .padding(4)
                                RoundedRectangle(cornerRadius: 11)
                                    .stroke(RoomTheme.festiveBerry, lineWidth: 1.2)
                                    .padding(8)
                            }
                        } else {
                            RoundedRectangle(cornerRadius: 14)
                                .stroke(RoomTheme.wood.opacity(0.45), lineWidth: 1)
                        }
                    }
                    .shadow(color: .black.opacity(0.3), radius: 18, y: 10)
                    .rotationEffect(.degrees(-1.2))

                    WashiTapeStrip(tint: (festivalPhoto != nil ? RoomTheme.festivePine : RoomTheme.coral).opacity(0.55), width: 64)
                        .offset(y: -6)
                }

                let ctaLayout = dynamicTypeSize.isAccessibilitySize
                    ? AnyLayout(VStackLayout(spacing: 10))
                    : AnyLayout(HStackLayout(spacing: 12))
                ctaLayout {
                    if let roomSnap = furnitureRoomSnapshot, DiaryShareContent.firstFurnitureID(forPhotoID: photoID) != nil {
                        RoomCardShareButton(
                            snapshot: roomSnap,
                            primaryCatName: primaryCatName,
                            bondLevel: bondLevel,
                            photosCollected: photosCollected,
                            photosTotal: photosTotal,
                            shareTitle: homeShareTitle,
                            visitURL: furnitureVisitURL,
                            fallbackAssetName: photoID,
                            labelKey: "share.showMyHome",
                            usePrimaryCTAStyle: false,
                            expandHorizontally: true
                        )
                        .accessibilityIdentifier("photoShareButton")
                    } else {
                        PostcardShareButton(
                            photoID: photoID,
                            capturedAt: capturedAt,
                            createdAt: createdAt,
                            calendar: calendar,
                            labelKey: "common.share",
                            expandHorizontally: true
                        )
                        .accessibilityIdentifier("photoShareButton")
                    }

                    Button {
                        onKeep()
                    } label: {
                        Text(GameStrings.text("diary.keepPhoto"))
                            .font(RoomTheme.font(15, weight: .heavy, relativeTo: .subheadline, maxScale: 1.22))
                            .lineLimit(1)
                            .minimumScaleFactor(0.75)
                            .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(WarmButtonStyle(fill: RoomTheme.coral, shadowColor: RoomTheme.coralDeep))
                    .accessibilityIdentifier("photoKeepButton")
                }
                    }
                    .frame(maxWidth: 360)
                    .padding(.horizontal, 28)
                    .padding(.vertical, 24)
                    .frame(maxWidth: .infinity, minHeight: geo.size.height)
                }
                .scrollBounceBehavior(.basedOnSize)
            }
        }
    }
}

struct LevelUpOverlayView: View {
    let item: LevelUpModalItem
    let onDismiss: () -> Void

    var body: some View {
        ZStack {
            Color.black.opacity(0.48).ignoresSafeArea()
            VStack(spacing: 14) {
                Image("cat_happy")
                    .resizable()
                    .scaledToFit()
                    .frame(width: 118, height: 118)
                    .shadow(color: RoomTheme.ink.opacity(0.14), radius: 6, y: 4)

                Text(GameStrings.format("diary.levelUpTitle", item.level))
                    .font(.system(size: 21, weight: .heavy, design: .rounded))
                    .foregroundStyle(RoomTheme.ink)

                if !item.unlocks.isEmpty {
                    VStack(alignment: .leading, spacing: 8) {
                        ForEach(item.unlocks, id: \.self) { rule in
                            HStack(spacing: 8) {
                                Image(systemName: "sparkles")
                                    .foregroundStyle(RoomTheme.gold)
                                Text(GameStrings.unlockDescription(rule))
                                    .font(.system(size: 14, weight: .bold, design: .rounded))
                                    .foregroundStyle(RoomTheme.ink)
                            }
                        }
                    }
                    .padding(14)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(RoomTheme.rewardPaper, in: RoundedRectangle(cornerRadius: 16))
                    .overlay(RoundedRectangle(cornerRadius: 16).stroke(RoomTheme.rewardBorder, lineWidth: 1))
                }

                Button(GameStrings.text("diary.levelUpGreat"), action: onDismiss)
                    .buttonStyle(WarmButtonStyle())
            }
            .padding(24)
            .background(WatercolorPanelBackground())
            .padding(.horizontal, 26)
        }
    }
}
