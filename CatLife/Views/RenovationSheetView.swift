import SwiftUI
import CatGameCore

// MARK: - 5-Layer Pixel-Aligned Loft Renderer (Home + Room Card + Before/After Poster)

/// Composites the loft's 5 hard-renovation layers strictly back-to-front over `bg_home_loft(_night/_rain)`:
/// 1. Base room background (drawn by caller)
/// 2. Wall overlay (`equipped[.wall]`)
/// 3. Window overlay (`equipped[.window]`)
/// 4. Floor overlay (`equipped[.floor]`)
/// 5. Ceiling light overlay (`equipped[.light]`) + dynamic night radial glow
/// 6. Raw moving boxes (`reno_debris_raw`) only while `equipped[.debris] == nil`
/// Plus an optional 0.6s warm golden sparkle sweep when a slot finishes renovating.
struct LoftRoomLayersView: View {
    let renovation: RenovationState
    let light: SceneLight
    let frame: CGRect
    var flashSlot: RenoSlot? = nil

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var sweepProgress: CGFloat = 0

    private var atmosphereTint: Color {
        switch light {
        case .day:
            return .white
        case .rain:
            return Color(red: 0.90, green: 0.93, blue: 0.96)
        case .night:
            return Color(red: 0.64, green: 0.72, blue: 0.88)
        }
    }

    var body: some View {
        ZStack {
            // Back-to-front architectural overlays aligned 1:1 to `bg_home_loft`
            if let wall = renovation.equipped[.wall], let asset = wall.overlayAssetName {
                layerImage(asset, tinted: true)
            }
            if let window = renovation.equipped[.window], let asset = window.overlayAssetName {
                layerImage(asset, tinted: true)
            }
            if let floor = renovation.equipped[.floor], let asset = floor.overlayAssetName {
                layerImage(asset, tinted: true)
            }
            if let ceilingLight = renovation.equipped[.light], let asset = ceilingLight.overlayAssetName {
                if light == .night {
                    // Warm ceiling light halo cast onto the renovated loft at night (zero extra night textures needed)
                    RadialGradient(
                        colors: [
                            Color(red: 1.0, green: 0.87, blue: 0.56).opacity(0.46),
                            Color(red: 1.0, green: 0.84, blue: 0.48).opacity(0.16),
                            .clear
                        ],
                        center: UnitPoint(x: 0.5, y: 0.21),
                        startRadius: frame.width * 0.03,
                        endRadius: frame.width * 0.62
                    )
                    .blendMode(.screen)
                    .frame(width: frame.width, height: frame.height)
                    .position(x: frame.midX, y: frame.midY)
                }
                layerImage(asset, tinted: false)
            }
            if renovation.equipped[.debris] == nil {
                layerImage(DiaryRenovation.rawDebrisAssetName, tinted: true)
            }

            // 0.6s warm golden hand-drawn sparkle sweep on the renovated region
            if let slot = flashSlot, !reduceMotion {
                renovationSweepOverlay(for: slot)
            }
        }
        .allowsHitTesting(false)
        .onChange(of: flashSlot) { _, newSlot in
            guard newSlot != nil, !reduceMotion else {
                sweepProgress = 0
                return
            }
            sweepProgress = 0
            withAnimation(.easeOut(duration: 0.62)) {
                sweepProgress = 1
            }
        }
    }

    private func layerImage(_ name: String, tinted: Bool) -> some View {
        Image(name)
            .resizable()
            .frame(width: frame.width, height: frame.height)
            .colorMultiply(tinted ? atmosphereTint : .white)
            .position(x: frame.midX, y: frame.midY)
    }

    private func renovationSweepOverlay(for slot: RenoSlot) -> some View {
        let band = sweepBand(for: slot)
        let bandRect = CGRect(
            x: frame.minX,
            y: frame.minY + frame.height * band.minY,
            width: frame.width,
            height: frame.height * (band.maxY - band.minY)
        )
        let alpha = sin(Double(sweepProgress) * .pi)
        return ZStack {
            LinearGradient(
                colors: [
                    .clear,
                    Color(red: 1.0, green: 0.94, blue: 0.74).opacity(0.55 * alpha),
                    Color.white.opacity(0.72 * alpha),
                    Color(red: 1.0, green: 0.88, blue: 0.56).opacity(0.45 * alpha),
                    .clear
                ],
                startPoint: UnitPoint(x: sweepProgress * 1.4 - 0.35, y: 0.1),
                endPoint: UnitPoint(x: sweepProgress * 1.4 + 0.15, y: 0.9)
            )
            .blendMode(.plusLighter)
        }
        .frame(width: bandRect.width, height: bandRect.height)
        .position(x: bandRect.midX, y: bandRect.midY)
        .clipped()
    }

    private func sweepBand(for slot: RenoSlot) -> (minY: CGFloat, maxY: CGFloat) {
        switch slot {
        case .debris: (0.48, 0.78)
        case .floor: (0.55, 1.00)
        case .wall: (0.12, 0.57)
        case .window: (0.26, 0.56)
        case .light: (0.08, 0.28)
        }
    }
}

// MARK: - Loft Hard Renovation Sheet (Curated Craft Catalog)

struct RenovationSheetView: View {
    @Bindable var store: DiaryAppStore
    @Environment(\.dismiss) private var dismiss
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    private var styleColumns: [GridItem] {
        [GridItem(.adaptive(minimum: dynamicTypeSize.isAccessibilitySize ? 168 : 152), spacing: 12)]
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 16) {
                    progressHeaderCard

                    debrisSection

                    ForEach([RenoSlot.floor, .wall, .window, .light], id: \.self) { slot in
                        styleSlotSection(slot)
                    }
                }
                .padding(.horizontal, 16)
                .padding(.top, 12)
                .padding(.bottom, 24)
            }
            .background(RoomTheme.cream.ignoresSafeArea())
            .navigationTitle(GameStrings.text("reno.title"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    HStack(spacing: 5) {
                        AssetOrSymbol(asset: "ui_coin", symbol: "dollarsign.circle.fill", size: 18, tint: RoomTheme.gold)
                        Text("\(store.state.coins)")
                            .font(.system(size: 14, weight: .heavy, design: .rounded))
                            .monospacedDigit()
                            .foregroundStyle(RoomTheme.ink)
                    }
                    .fixedSize(horizontal: true, vertical: false)
                    .padding(.horizontal, 6)
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Button(GameStrings.text("common.done")) { dismiss() }
                        .fontWeight(.bold)
                        .foregroundStyle(RoomTheme.coralDeep)
                        .accessibilityIdentifier("renovationDoneButton")
                }
            }
        }
    }

    private var progressHeaderCard: some View {
        let prog = store.renovationProgress
        let ownedCount = store.state.home.renovation.owned.count
        let totalStyles = DiaryRenovation.styles.count
        let debrisCleared = DiaryRenovation.isDebrisCleared(store.state)

        return VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 8) {
                Circle()
                    .fill(prog.done == prog.total ? RoomTheme.darkMint : RoomTheme.coral)
                    .frame(width: 7, height: 7)
                    .accessibilityHidden(true)
                Text(GameStrings.format("reno.progressFormat", prog.done, prog.total))
                    .font(RoomTheme.font(14, weight: .heavy, relativeTo: .subheadline, maxScale: 1.2))
                    .monospacedDigit()
                    .foregroundStyle(RoomTheme.ink)
                Spacer(minLength: 4)
                Text(GameStrings.format("reno.stylesCollectedFormat", ownedCount, totalStyles))
                    .font(RoomTheme.badgeFont)
                    .monospacedDigit()
                    .foregroundStyle(RoomTheme.secondary)
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
            }

            GeometryReader { bar in
                ZStack(alignment: .leading) {
                    Capsule().fill(RoomTheme.track)
                    Capsule()
                        .fill(LinearGradient(colors: [RoomTheme.coral, RoomTheme.gold], startPoint: .leading, endPoint: .trailing))
                        .frame(width: bar.size.width * min(1, CGFloat(prog.done) / CGFloat(max(1, prog.total))))
                }
            }
            .frame(height: 6)

            if !debrisCleared {
                HStack(spacing: 6) {
                    Image(systemName: "sparkles")
                        .font(.system(size: 12, weight: .bold))
                        .foregroundStyle(RoomTheme.coralDeep)
                    Text(GameStrings.text("reno.needClearDebris"))
                        .font(RoomTheme.badgeFont)
                        .foregroundStyle(RoomTheme.coralDeep)
                }
                .padding(.horizontal, 10)
                .padding(.vertical, 6)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(RoomTheme.rewardPaper, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 12)
        .background(RoomTheme.paper, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .strokeBorder(RoomTheme.wood.opacity(colorScheme == .dark ? 0.50 : 0.65), lineWidth: 1)
        )
        .shadow(color: .black.opacity(colorScheme == .dark ? 0.16 : 0.05), radius: 5, y: 2)
        .dynamicTypeSize(...DynamicTypeSize.xxxLarge)
    }

    private var debrisSection: some View {
        let def = DiaryRenovation.styleDef(.debrisClear)
        let cleared = DiaryRenovation.isDebrisCleared(store.state)
        let purchaseStatus = store.renovationPurchaseStatus(for: def.id)
        let canAfford = store.availableCoinsForPurchase >= def.price
        let canTap = purchaseStatus == .retrySave || (purchaseStatus == .available && canAfford)

        return VStack(alignment: .leading, spacing: 10) {
            slotHeader(.debris, completed: cleared)

            HStack(spacing: 12) {
                stylePreviewThumbnail(for: def, width: 76, height: 76)

                VStack(alignment: .leading, spacing: 4) {
                    Text(GameStrings.renoStyleName(def.id))
                        .font(RoomTheme.font(15, weight: .heavy, relativeTo: .subheadline, maxScale: 1.2))
                        .foregroundStyle(RoomTheme.ink)
                    Text(GameStrings.renoStyleDesc(def.id))
                        .font(RoomTheme.font(12, weight: .semibold, relativeTo: .caption1, maxScale: 1.15))
                        .foregroundStyle(RoomTheme.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .frame(maxWidth: .infinity, alignment: .leading)

                if cleared {
                    Label(GameStrings.text("reno.state.cleared"), systemImage: "checkmark.seal.fill")
                        .font(RoomTheme.font(12, weight: .heavy, relativeTo: .caption1, maxScale: 1.15))
                        .foregroundStyle(RoomTheme.darkMint)
                        .padding(.horizontal, 12)
                        .frame(minHeight: 38)
                        .background(RoomTheme.paleMint, in: Capsule())
                } else {
                    Button {
                        store.buyRenovation(def.id)
                    } label: {
                        HStack(spacing: 5) {
                            if purchaseStatus == .available {
                                AssetOrSymbol(asset: "ui_coin", symbol: "dollarsign.circle.fill", size: 15, tint: canAfford ? .white : RoomTheme.gold)
                            }
                            Text(
                                purchaseStatus == .saving
                                    ? GameStrings.text("save.saving")
                                    : (purchaseStatus == .retrySave
                                        ? GameStrings.text("save.retryButton")
                                        : (canAfford ? "\(def.price)" : GameStrings.format("shop.shortCoins", max(0, def.price - store.availableCoinsForPurchase))))
                            )
                            .font(RoomTheme.font(13, weight: .heavy, relativeTo: .footnote, maxScale: 1.15))
                            .monospacedDigit()
                            .lineLimit(1)
                        }
                        .foregroundStyle(canTap ? .white : RoomTheme.secondary)
                        .padding(.horizontal, 14)
                        .frame(minHeight: 38)
                        .background {
                            if canTap {
                                LiquidGlassLensIndicator(cornerRadius: 19)
                            } else {
                                Capsule()
                                    .fill(RoomTheme.recessedLinen)
                                    .overlay(Capsule().strokeBorder(RoomTheme.wood.opacity(0.45), lineWidth: 0.9))
                            }
                        }
                        .frame(minHeight: 44)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(CraftIconBadgeButtonStyle())
                    .disabled(!canTap)
                    .accessibilityIdentifier("renoBuy_\(def.id.rawValue)")
                }
            }
            .padding(12)
            .background(cleared ? RoomTheme.paper : RoomTheme.rewardPaper, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 18, style: .continuous)
                    .strokeBorder(
                        cleared ? RoomTheme.mint.opacity(0.75) : RoomTheme.coral.opacity(0.75),
                        lineWidth: cleared ? 1.1 : 1.5
                    )
            )
            .shadow(color: .black.opacity(colorScheme == .dark ? 0.18 : 0.06), radius: 5, y: 2.5)
        }
        .dynamicTypeSize(...DynamicTypeSize.xxxLarge)
    }

    private func styleSlotSection(_ slot: RenoSlot) -> some View {
        let items = DiaryRenovation.styles(for: slot)
        let slotCompleted = store.state.home.renovation.equipped[slot] != nil
        let debrisCleared = DiaryRenovation.isDebrisCleared(store.state)

        return VStack(alignment: .leading, spacing: 10) {
            slotHeader(slot, completed: slotCompleted)

            LazyVGrid(columns: styleColumns, spacing: 12) {
                ForEach(items) { def in
                    styleCard(def, slotCompleted: slotCompleted, debrisCleared: debrisCleared)
                }
            }
        }
    }

    private func slotHeader(_ slot: RenoSlot, completed: Bool) -> some View {
        HStack(spacing: 8) {
            Text(GameStrings.renoSlotName(slot))
                .font(RoomTheme.font(15, weight: .heavy, relativeTo: .subheadline, maxScale: 1.2))
                .foregroundStyle(RoomTheme.ink)
            Text(GameStrings.text(completed ? "reno.stepReady" : "reno.stepPending"))
                .font(RoomTheme.badgeFont)
                .foregroundStyle(completed ? RoomTheme.darkMint : RoomTheme.coralDeep)
                .padding(.horizontal, 8)
                .padding(.vertical, 2.5)
                .background(completed ? RoomTheme.paleMint : RoomTheme.rewardPaper, in: Capsule())
            Rectangle()
                .fill(RoomTheme.wood.opacity(colorScheme == .dark ? 0.35 : 0.50))
                .frame(height: 1)
                .padding(.leading, 2)
        }
        .padding(.horizontal, 2)
    }

    private func styleCard(_ def: RenoStyleDef, slotCompleted: Bool, debrisCleared: Bool) -> some View {
        let owned = store.state.home.renovation.owned.contains(def.id)
        let equipped = store.state.home.renovation.equipped[def.slot] == def.id
        let purchaseStatus = store.renovationPurchaseStatus(for: def.id)
        let canAfford = store.availableCoinsForPurchase >= def.price
        let canTap = purchaseStatus == .retrySave || (purchaseStatus == .available && canAfford)
        let isFirstHeroBuild = !owned && debrisCleared && !slotCompleted && canTap

        return VStack(alignment: .leading, spacing: 8) {
            stylePreviewThumbnail(for: def, width: nil, height: 104)
                .opacity(debrisCleared || owned ? 1.0 : 0.55)

            VStack(alignment: .leading, spacing: 2) {
                Text(GameStrings.renoStyleName(def.id))
                    .font(RoomTheme.font(14, weight: .heavy, relativeTo: .subheadline, maxScale: 1.2))
                    .foregroundStyle(RoomTheme.ink)
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
                Text(GameStrings.renoStyleDesc(def.id))
                    .font(RoomTheme.font(11.5, weight: .semibold, relativeTo: .caption1, maxScale: 1.1))
                    .foregroundStyle(RoomTheme.secondary)
                    .lineLimit(2)
                    .frame(minHeight: 30, alignment: .topLeading)
            }
            .padding(.horizontal, 2)

            if equipped {
                Label(GameStrings.text("reno.state.equipped"), systemImage: "checkmark.seal.fill")
                    .font(RoomTheme.font(12.5, weight: .heavy, relativeTo: .caption1, maxScale: 1.15))
                    .foregroundStyle(RoomTheme.darkMint)
                    .frame(maxWidth: .infinity, minHeight: 38)
                    .background(RoomTheme.paleMint, in: Capsule())
                    .frame(minHeight: 44)
            } else if owned {
                Button {
                    store.equipRenovation(def.id)
                } label: {
                    Text(GameStrings.text("reno.action.equip"))
                        .font(RoomTheme.font(13, weight: .heavy, relativeTo: .footnote, maxScale: 1.2))
                        .foregroundStyle(RoomTheme.ink)
                        .frame(maxWidth: .infinity, minHeight: 38)
                        .background {
                            Capsule()
                                .fill(RoomTheme.warmIvory)
                                .overlay(Capsule().strokeBorder(RoomTheme.wood.opacity(0.80), lineWidth: 1.15))
                        }
                        .frame(minHeight: 44)
                        .contentShape(Rectangle())
                }
                .buttonStyle(CraftIconBadgeButtonStyle())
                .accessibilityIdentifier("renoEquip_\(def.id.rawValue)")
            } else if !debrisCleared {
                Label("\(def.price)", systemImage: "lock.fill")
                    .font(RoomTheme.font(12, weight: .bold, relativeTo: .caption1, maxScale: 1.15))
                    .monospacedDigit()
                    .foregroundStyle(RoomTheme.secondary)
                    .frame(maxWidth: .infinity, minHeight: 38)
                    .background(RoomTheme.track, in: Capsule())
                    .frame(minHeight: 44)
            } else {
                Button {
                    store.buyRenovation(def.id)
                } label: {
                    HStack(spacing: 5) {
                        if purchaseStatus == .available {
                            AssetOrSymbol(asset: "ui_coin", symbol: "dollarsign.circle.fill", size: 15, tint: isFirstHeroBuild ? .white : RoomTheme.gold)
                        }
                        Text(
                            purchaseStatus == .saving
                                ? GameStrings.text("save.saving")
                                : (purchaseStatus == .retrySave
                                    ? GameStrings.text("save.retryButton")
                                    : (canAfford ? "\(def.price)" : GameStrings.format("shop.shortCoins", max(0, def.price - store.availableCoinsForPurchase))))
                        )
                        .font(RoomTheme.font(13, weight: .heavy, relativeTo: .footnote, maxScale: 1.15))
                        .monospacedDigit()
                        .lineLimit(1)
                        .minimumScaleFactor(0.8)
                    }
                    .foregroundStyle(isFirstHeroBuild ? .white : (canTap ? RoomTheme.ink : RoomTheme.secondary))
                    .frame(maxWidth: .infinity, minHeight: 38)
                    .background {
                        if isFirstHeroBuild {
                            LiquidGlassLensIndicator(cornerRadius: 19)
                        } else if canTap {
                            Capsule()
                                .fill(RoomTheme.warmIvory)
                                .overlay(Capsule().strokeBorder(RoomTheme.wood.opacity(0.80), lineWidth: 1.15))
                        } else {
                            Capsule()
                                .fill(RoomTheme.recessedLinen)
                                .overlay(Capsule().strokeBorder(RoomTheme.wood.opacity(0.45), lineWidth: 0.9))
                        }
                    }
                    .frame(minHeight: 44)
                    .contentShape(Rectangle())
                }
                .buttonStyle(CraftIconBadgeButtonStyle())
                .disabled(!canTap)
                .accessibilityIdentifier("renoBuy_\(def.id.rawValue)")
            }
        }
        .padding(10)
        .background(RoomTheme.paper, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 18, style: .continuous)
                .strokeBorder(
                    equipped ? RoomTheme.mint : RoomTheme.wood.opacity(colorScheme == .dark ? 0.48 : 0.62),
                    lineWidth: equipped ? 1.6 : 1.0
                )
        )
        .shadow(color: .black.opacity(colorScheme == .dark ? 0.20 : 0.06), radius: 5, y: 2.5)
        .dynamicTypeSize(...DynamicTypeSize.xxxLarge)
    }

    /// Crops the exact architectural zone from `bg_home_loft` + this style's real watercolor overlay
    /// so players preview the real material texture before spending coins!
    private func stylePreviewThumbnail(for def: RenoStyleDef, width: CGFloat?, height: CGFloat) -> some View {
        let focusX: CGFloat = switch def.slot {
        case .debris: 0.19
        default: 0.50
        }
        let focusY: CGFloat = switch def.slot {
        case .debris: 0.59
        case .floor: 0.72
        case .wall: 0.36
        case .window: 0.40
        case .light: 0.20
        }
        let zoom: CGFloat = switch def.slot {
        case .debris: 2.35
        case .floor: 1.85
        case .wall: 1.85
        case .window: 1.95
        case .light: 2.35
        }

        return GeometryReader { geo in
            let w = geo.size.width
            let h = geo.size.height
            let canvasW = w * zoom
            let canvasH = canvasW * SceneCanvasLayout.backgroundRatio
            let offsetX = (0.5 - focusX) * canvasW
            let offsetY = (0.5 - focusY) * canvasH
            ZStack {
                Image("bg_home_loft")
                    .resizable()
                    .frame(width: canvasW, height: canvasH)
                if def.slot == .debris {
                    Image(DiaryRenovation.rawDebrisAssetName)
                        .resizable()
                        .frame(width: canvasW, height: canvasH)
                } else if let asset = def.id.overlayAssetName {
                    Image(asset)
                        .resizable()
                        .frame(width: canvasW, height: canvasH)
                }
            }
            .offset(x: offsetX, y: offsetY)
            .frame(width: w, height: h)
            .clipped()
        }
        .frame(width: width, height: height)
        .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .strokeBorder(RoomTheme.wood.opacity(0.35), lineWidth: 0.9)
        )
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

// MARK: - Lv.9 Loft Welcome Key Invitation Card

struct LoftInviteOverlayView: View {
    let onGoNow: () -> Void
    let onLater: () -> Void

    var body: some View {
        ZStack {
            Color.black.opacity(0.45)
                .ignoresSafeArea()
                .onTapGesture(perform: onLater)

            VStack(spacing: 16) {
                ZStack(alignment: .bottomLeading) {
                    Image("bg_home_loft")
                        .resizable()
                        .scaledToFill()
                        .frame(height: 168)
                        .overlay {
                            Image(DiaryRenovation.rawDebrisAssetName)
                                .resizable()
                                .scaledToFill()
                        }
                        .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
                        .overlay(
                            RoundedRectangle(cornerRadius: 16, style: .continuous)
                                .strokeBorder(RoomTheme.wood.opacity(0.45), lineWidth: 1)
                        )

                    HStack(spacing: 6) {
                        Image(systemName: "key.fill")
                            .font(.system(size: 13, weight: .bold))
                        Text(GameStrings.roomName(.loft))
                            .font(RoomTheme.badgeFont)
                    }
                    .foregroundStyle(.white)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 5)
                    .background(RoomTheme.coral.opacity(0.92), in: Capsule())
                    .padding(10)
                }

                VStack(spacing: 8) {
                    Text(GameStrings.text("reno.invite.title"))
                        .font(RoomTheme.font(18, weight: .heavy, relativeTo: .title3, maxScale: 1.2))
                        .foregroundStyle(RoomTheme.ink)
                        .multilineTextAlignment(.center)

                    Text(GameStrings.text("reno.invite.body"))
                        .font(RoomTheme.font(14, weight: .medium, relativeTo: .subheadline, maxScale: 1.2))
                        .foregroundStyle(RoomTheme.secondary)
                        .multilineTextAlignment(.center)
                        .fixedSize(horizontal: false, vertical: true)
                }

                VStack(spacing: 10) {
                    Button(GameStrings.text("reno.invite.goNow"), action: onGoNow)
                        .buttonStyle(WarmButtonStyle())
                        .accessibilityIdentifier("loftInviteGoNowButton")

                    Button(GameStrings.text("reno.invite.later"), action: onLater)
                        .buttonStyle(SoftPaperButtonStyle())
                        .accessibilityIdentifier("loftInviteLaterButton")
                }
            }
            .padding(20)
            .frame(maxWidth: 340)
            .background(RoomTheme.paper, in: RoundedRectangle(cornerRadius: 26, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 26, style: .continuous)
                    .strokeBorder(RoomTheme.wood.opacity(0.65), lineWidth: 1.2)
            )
            .shadow(color: .black.opacity(0.24), radius: 18, y: 8)
            .padding(.horizontal, 24)
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("loftInviteOverlay")
    }
}
