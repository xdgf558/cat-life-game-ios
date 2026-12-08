import SwiftUI
import CatGameCore

struct ShopSheetView: View {
    private enum ShopTab: String, CaseIterable, Identifiable {
        case basic
        case themes
        case skins
        var id: String { rawValue }
    }

    @Bindable var store: DiaryAppStore
    @Environment(\.dismiss) private var dismiss
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var selectedTab: ShopTab = .basic
    @State private var selectedRoom: RoomID? = nil

    /// Boutique 2-column grid on iPhone (3-4 on iPad) so every illustrated furniture piece has generous breathing room.
    private var columns: [GridItem] {
        [GridItem(.adaptive(minimum: dynamicTypeSize.isAccessibilitySize ? 168 : 152), spacing: 12)]
    }
    private var skinColumns: [GridItem] {
        [GridItem(.adaptive(minimum: dynamicTypeSize.isAccessibilitySize ? 168 : 152), spacing: 12)]
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 14) {
                    LiquidGlassSegmentedTabs(
                        selection: $selectedTab,
                        options: [
                            .init(value: .basic, title: GameStrings.text("shop.tab.basic"), accessibilityIdentifier: "shopTab_basic"),
                            .init(value: .themes, title: GameStrings.text("shop.tab.themes"), accessibilityIdentifier: "shopTab_themes"),
                            .init(value: .skins, title: GameStrings.text("shop.tab.skins"), accessibilityIdentifier: "shopTab_skins")
                        ]
                    )

                    if store.isNightSaleActive && selectedTab != .basic {
                        nightSaleBanner
                    }

                    switch selectedTab {
                    case .basic:
                        collectionSummaryCard
                        roomFilterBar
                        basicFurnitureSections
                    case .themes:
                        let inSeason = store.seasonalShopTheme
                        let orderedThemes: [FurnitureTheme] = inSeason == .spring ? [.spring, .winter] : [.winter, .spring]
                        ForEach(orderedThemes, id: \.self) { theme in
                            themeSection(
                                title: GameStrings.text(theme == .winter ? "shop.theme.winter" : "shop.theme.spring"),
                                isInSeason: inSeason == theme,
                                items: DiaryCatalog.themeShopFurniture.filter { $0.theme == theme }
                            )
                        }
                    case .skins:
                        LazyVGrid(columns: skinColumns, spacing: 12) {
                            ForEach(DiaryCatalog.roomSkins) { def in
                                skinCard(def)
                            }
                        }
                    }
                }
                .padding(.horizontal, 16)
                .padding(.top, 12)
                .padding(.bottom, 22)
            }
            .background(RoomTheme.cream.ignoresSafeArea())
            .navigationTitle(GameStrings.text("shop.title"))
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
                }
            }
        }
    }

    // MARK: - Quiet Editorial Collection & Wishlist Spotlight

    private var collectionSummaryCard: some View {
        let allBasic = DiaryCatalog.basicShopFurniture
        let ownedCount = allBasic.filter { store.state.home.furnitureOwned.contains($0.id) }.count
        let totalCount = allBasic.count
        let nextIncompleteRoom: (RoomID, Int)? = RoomID.allCases.compactMap { room in
            let roomItems = allBasic.filter { $0.room == room }
            let missing = roomItems.filter { !store.state.home.furnitureOwned.contains($0.id) }.count
            return missing > 0 ? (room, missing) : nil
        }.first
        let activeWishDef: FurnitureDef? = store.state.home.wishlist.flatMap { wishID in
            guard !store.state.home.furnitureOwned.contains(wishID) else { return nil }
            return DiaryCatalog.furnitureDef(wishID)
        }

        return VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 8) {
                Circle()
                    .fill(RoomTheme.coral)
                    .frame(width: 7, height: 7)
                    .accessibilityHidden(true)
                Text(GameStrings.format("shop.collectionProgress", ownedCount, totalCount))
                    .font(RoomTheme.font(13, weight: .heavy, relativeTo: .footnote, maxScale: 1.2))
                    .monospacedDigit()
                    .foregroundStyle(RoomTheme.ink)
                Spacer(minLength: 4)
                if let (room, remaining) = nextIncompleteRoom {
                    Text(GameStrings.format("shop.roomRemaining", GameStrings.roomName(room), remaining))
                        .font(RoomTheme.badgeFont)
                        .monospacedDigit()
                        .foregroundStyle(RoomTheme.secondary)
                        .lineLimit(1)
                        .minimumScaleFactor(0.8)
                }
            }

            GeometryReader { bar in
                ZStack(alignment: .leading) {
                    Capsule().fill(RoomTheme.track)
                    Capsule()
                        .fill(LinearGradient(colors: [RoomTheme.coral, RoomTheme.gold], startPoint: .leading, endPoint: .trailing))
                        .frame(width: bar.size.width * min(1, CGFloat(ownedCount) / CGFloat(max(1, totalCount))))
                }
            }
            .frame(height: 5)

            if let wish = activeWishDef {
                wishlistSpotlightStrip(wish)
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 11)
        .background(RoomTheme.paper, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .strokeBorder(RoomTheme.wood.opacity(colorScheme == .dark ? 0.50 : 0.65), lineWidth: 1)
        )
        .shadow(color: .black.opacity(colorScheme == .dark ? 0.16 : 0.05), radius: 5, y: 2)
        .dynamicTypeSize(...DynamicTypeSize.xxxLarge)
    }

    private func wishlistSpotlightStrip(_ def: FurnitureDef) -> some View {
        let price = store.currentFurniturePrice(def.id)
        let lock = DiaryThemes.furnitureLock(store.state, id: def.id)
        let canBuyNow = lock == nil
            && store.availableCoinsForPurchase >= price
            && store.furniturePurchaseStatus(for: def.id) == .available
        let shortfall = max(0, price - store.availableCoinsForPurchase)

        return HStack(spacing: 10) {
            Image(def.id.assetName)
                .resizable()
                .scaledToFit()
                .frame(width: 34, height: 34)
                .padding(4)
                .background(RoomTheme.paper, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                .accessibilityHidden(true)

            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 5) {
                    Text(GameStrings.text("shop.wishlistTag"))
                        .font(RoomTheme.badgeFont)
                        .foregroundStyle(RoomTheme.coralDeep)
                    Text("·")
                        .font(RoomTheme.badgeFont)
                        .foregroundStyle(RoomTheme.secondary)
                    Text(GameStrings.furnitureName(def.id))
                        .font(RoomTheme.font(13, weight: .heavy, relativeTo: .footnote, maxScale: 1.2))
                        .foregroundStyle(RoomTheme.ink)
                        .lineLimit(1)
                }
                Text(canBuyNow ? GameStrings.text("shop.wishlistReady") : GameStrings.format("shop.shortCoins", shortfall))
                    .font(RoomTheme.badgeFont)
                    .monospacedDigit()
                    .foregroundStyle(RoomTheme.secondary)
                    .lineLimit(1)
            }
            .frame(maxWidth: .infinity, alignment: .leading)

            if canBuyNow {
                Button {
                    store.buyFurniture(def.id, quoted: price)
                } label: {
                    Text(GameStrings.text("shop.wishlistBuyNow"))
                        .font(RoomTheme.font(12, weight: .heavy, relativeTo: .caption1, maxScale: 1.15))
                        .foregroundStyle(.white)
                        .padding(.horizontal, 12)
                        .frame(minHeight: 34)
                        .background {
                            LiquidGlassLensIndicator(cornerRadius: 17)
                        }
                        .frame(minHeight: 44)
                        .contentShape(Rectangle())
                }
                .buttonStyle(CraftIconBadgeButtonStyle())
                .accessibilityIdentifier("shopWishlistQuickBuyButton")
            }
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 6)
        .background(RoomTheme.rewardPaper, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .strokeBorder(RoomTheme.coral.opacity(0.45), lineWidth: 1)
        )
    }

    // MARK: - Room Filter Pills & Grouped Sections

    private var roomFilterBar: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 7) {
                EditorialFilterPill(
                    title: GameStrings.text("common.all"),
                    active: selectedRoom == nil,
                    accessibilityIdentifier: "shopRoomFilter_all"
                ) {
                    withAnimation(reduceMotion ? LiquidGlassTokens.reducedFade : LiquidGlassTokens.pressSpring) {
                        selectedRoom = nil
                    }
                }
                ForEach(RoomID.allCases, id: \.self) { room in
                    EditorialFilterPill(
                        title: GameStrings.roomName(room),
                        active: selectedRoom == room,
                        accessibilityIdentifier: "shopRoomFilter_\(room.rawValue)"
                    ) {
                        withAnimation(reduceMotion ? LiquidGlassTokens.reducedFade : LiquidGlassTokens.pressSpring) {
                            selectedRoom = room
                        }
                    }
                }
            }
            .padding(.horizontal, 1)
        }
    }

    private var basicFurnitureSections: some View {
        let roomsToShow = selectedRoom.map { [$0] } ?? RoomID.allCases
        return VStack(spacing: 18) {
            ForEach(roomsToShow, id: \.self) { room in
                let items = DiaryCatalog.basicShopFurniture.filter { $0.room == room }
                if !items.isEmpty {
                    let ownedInRoom = items.filter { store.state.home.furnitureOwned.contains($0.id) }.count
                    VStack(alignment: .leading, spacing: 10) {
                        sectionHeader(
                            title: GameStrings.roomName(room),
                            countText: "\(ownedInRoom)/\(items.count)",
                            badge: nil
                        )

                        LazyVGrid(columns: columns, spacing: 12) {
                            ForEach(items, id: \.id) { def in
                                furnitureCard(def, showRoomPill: false)
                            }
                        }
                    }
                }
            }
        }
    }

    private var nightSaleBanner: some View {
        HStack(spacing: 8) {
            Image(systemName: "moon.stars.fill")
                .foregroundStyle(RoomTheme.gold)
            Text(GameStrings.text("shop.nightSaleBanner"))
                .font(RoomTheme.font(12.5, weight: .heavy, relativeTo: .caption1, maxScale: 1.2))
                .foregroundStyle(RoomTheme.ink)
            Spacer()
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
        .background(RoomTheme.rewardPaper, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .strokeBorder(RoomTheme.gold.opacity(0.70), lineWidth: 1.15)
        )
    }

    private func sectionHeader(title: String, countText: String, badge: String?) -> some View {
        HStack(spacing: 8) {
            Text(title)
                .font(RoomTheme.font(15, weight: .heavy, relativeTo: .subheadline, maxScale: 1.2))
                .foregroundStyle(RoomTheme.ink)
            Text(countText)
                .font(RoomTheme.badgeFont)
                .monospacedDigit()
                .foregroundStyle(RoomTheme.secondary)
            if let badge {
                Text(badge)
                    .font(RoomTheme.badgeFont)
                    .foregroundStyle(.white)
                    .padding(.horizontal, 8)
                    .padding(.vertical, 2.5)
                    .background(RoomTheme.coral, in: Capsule())
            }
            Rectangle()
                .fill(RoomTheme.wood.opacity(colorScheme == .dark ? 0.35 : 0.50))
                .frame(height: 1)
                .padding(.leading, 4)
        }
        .padding(.horizontal, 2)
    }

    private func themeSection(title: String, isInSeason: Bool, items: [FurnitureDef]) -> some View {
        let ownedInTheme = items.filter { store.state.home.furnitureOwned.contains($0.id) }.count
        return VStack(alignment: .leading, spacing: 10) {
            sectionHeader(
                title: title,
                countText: "\(ownedInTheme)/\(items.count)",
                badge: isInSeason ? GameStrings.text("shop.inSeasonBadge") : nil
            )

            LazyVGrid(columns: columns, spacing: 12) {
                ForEach(items, id: \.id) { def in
                    furnitureCard(def, showRoomPill: true)
                }
            }
        }
    }

    // MARK: - Curated Boutique Furniture Card

    private func furnitureCard(_ def: FurnitureDef, showRoomPill: Bool) -> some View {
        let owned = store.state.home.furnitureOwned.contains(def.id)
        let lock = DiaryThemes.furnitureLock(store.state, id: def.id)
        let basePrice = def.price ?? 0
        let price = store.currentFurniturePrice(def.id)
        let onSale = store.isFurnitureOnSale(def.id) && price < basePrice
        let purchaseStatus = store.furniturePurchaseStatus(for: def.id)
        let canAfford = store.availableCoinsForPurchase >= price
        let isWish = store.state.home.wishlist == def.id
        let isFeaturedCTA = !owned && lock == nil && canAfford && (isWish || onSale)

        return VStack(alignment: .leading, spacing: 10) {
            // Spacious sunlit linen showcase stage
            ZStack {
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .fill(
                        LinearGradient(
                            colors: [RoomTheme.rewardPaper, RoomTheme.recessedLinen],
                            startPoint: .top,
                            endPoint: .bottom
                        )
                    )
                    .overlay(
                        RoundedRectangle(cornerRadius: 14, style: .continuous)
                            .strokeBorder(RoomTheme.wood.opacity(colorScheme == .dark ? 0.22 : 0.28), lineWidth: 0.8)
                    )

                // Soft grounded floor shadow beneath the furniture illustration
                Ellipse()
                    .fill(RoomTheme.wood.opacity(colorScheme == .dark ? 0.28 : 0.30))
                    .frame(width: 74, height: 12)
                    .blur(radius: 3.5)
                    .offset(y: 36)

                Image(def.id.assetName)
                    .resizable()
                    .scaledToFit()
                    .frame(width: 86, height: 86)
                    .opacity(lock == nil ? 1.0 : 0.42)

                // Clean top-corner badges: only meaningful tags on the left, uncrowded heart on the right
                VStack {
                    HStack(alignment: .top, spacing: 4) {
                        if onSale && !owned {
                            Text(GameStrings.text("shop.saleBadge"))
                                .font(RoomTheme.badgeFont)
                                .foregroundStyle(.white)
                                .padding(.horizontal, 8)
                                .padding(.vertical, 3)
                                .background(RoomTheme.coral, in: Capsule())
                                .padding(.leading, 8)
                                .padding(.top, 8)
                        } else if isWish && !owned {
                            Text(GameStrings.text("shop.wishlistTag"))
                                .font(RoomTheme.badgeFont)
                                .foregroundStyle(.white)
                                .padding(.horizontal, 8)
                                .padding(.vertical, 3)
                                .background(RoomTheme.coral.opacity(0.92), in: Capsule())
                                .padding(.leading, 8)
                                .padding(.top, 8)
                        } else if showRoomPill {
                            Text(GameStrings.roomName(def.room))
                                .font(RoomTheme.badgeFont)
                                .foregroundStyle(RoomTheme.secondary)
                                .lineLimit(1)
                                .padding(.horizontal, 7)
                                .padding(.vertical, 2.5)
                                .background(RoomTheme.paper.opacity(0.92), in: Capsule())
                                .padding(.leading, 8)
                                .padding(.top, 8)
                        }

                        Spacer(minLength: 4)

                        if !owned && lock == nil {
                            Button {
                                store.toggleWishlist(def.id)
                            } label: {
                                Image(systemName: isWish ? "heart.fill" : "heart")
                                    .font(.system(size: 13, weight: .bold))
                                    .foregroundStyle(isWish ? RoomTheme.coral : RoomTheme.secondary)
                                    .frame(width: 30, height: 30)
                                    .background(RoomTheme.paper.opacity(0.95), in: Circle())
                                    .overlay(
                                        Circle().strokeBorder(RoomTheme.wood.opacity(0.35), lineWidth: 0.8)
                                    )
                                    .shadow(color: .black.opacity(0.08), radius: 3, y: 1.5)
                                    .frame(width: 44, height: 44)
                                    .contentShape(Rectangle())
                            }
                            .buttonStyle(CraftIconBadgeButtonStyle())
                            .accessibilityLabel(GameStrings.text("shop.wishlistTag") + " · " + GameStrings.furnitureName(def.id))
                        }
                    }
                    Spacer()
                }
            }
            .frame(height: 112)

            // Editorial left-aligned title (single uniform line across all cards in a row)
            Text(GameStrings.furnitureName(def.id))
                .font(RoomTheme.font(14.5, weight: .heavy, relativeTo: .subheadline, maxScale: 1.2))
                .foregroundStyle(RoomTheme.ink)
                .lineLimit(1)
                .minimumScaleFactor(0.8)
                .padding(.horizontal, 2)

            // Uniform 44pt footer slot across every state so rows align pixel-for-pixel
            furnitureFooter(
                def: def,
                owned: owned,
                lock: lock,
                basePrice: basePrice,
                price: price,
                onSale: onSale,
                purchaseStatus: purchaseStatus,
                canAfford: canAfford,
                isFeaturedCTA: isFeaturedCTA
            )
        }
        .padding(10)
        .background(
            (isWish && !owned) ? RoomTheme.rewardPaper : RoomTheme.paper,
            in: RoundedRectangle(cornerRadius: 18, style: .continuous)
        )
        .overlay(
            RoundedRectangle(cornerRadius: 18, style: .continuous)
                .strokeBorder(
                    (onSale && !owned)
                        ? RoomTheme.gold
                        : (isWish && !owned ? RoomTheme.coral : RoomTheme.wood.opacity(colorScheme == .dark ? 0.48 : 0.62)),
                    lineWidth: (onSale && !owned) || (isWish && !owned) ? 1.6 : 1.0
                )
        )
        .shadow(
            color: .black.opacity(colorScheme == .dark ? 0.20 : 0.06),
            radius: 6,
            y: 3
        )
        .dynamicTypeSize(...DynamicTypeSize.xxxLarge)
    }

    @ViewBuilder
    private func furnitureFooter(
        def: FurnitureDef,
        owned: Bool,
        lock: FurnitureLock?,
        basePrice: Int,
        price: Int,
        onSale: Bool,
        purchaseStatus: PurchaseButtonStatus,
        canAfford: Bool,
        isFeaturedCTA: Bool
    ) -> some View {
        if owned {
            Label(GameStrings.text("shop.owned"), systemImage: "checkmark.seal.fill")
                .font(RoomTheme.font(12.5, weight: .heavy, relativeTo: .caption1, maxScale: 1.15))
                .foregroundStyle(RoomTheme.darkMint)
                .lineLimit(1)
                .minimumScaleFactor(0.8)
                .frame(maxWidth: .infinity, minHeight: 38)
                .background(RoomTheme.paleMint, in: Capsule())
                .frame(minHeight: 44)
        } else if let lock {
            let lockText: String = switch lock {
            case .room(let room):
                GameStrings.format("common.lvFormat", DiaryProgression.unlockLevel(for: .room(room)))
            case .theme(let lv):
                GameStrings.format("shop.themeLocked", lv)
            case .xueqiu(let lv):
                GameStrings.format("shop.xueqiuLocked", lv)
            }
            Label(lockText, systemImage: "lock.fill")
                .font(RoomTheme.font(12, weight: .bold, relativeTo: .caption1, maxScale: 1.15))
                .foregroundStyle(RoomTheme.secondary)
                .lineLimit(1)
                .minimumScaleFactor(0.78)
                .padding(.horizontal, 6)
                .frame(maxWidth: .infinity, minHeight: 38)
                .background(RoomTheme.track, in: Capsule())
                .frame(minHeight: 44)
        } else if purchaseStatus == .saving {
            Text(GameStrings.text("common.saving"))
                .font(RoomTheme.badgeFont)
                .foregroundStyle(RoomTheme.ink)
                .frame(maxWidth: .infinity, minHeight: 38)
                .background(RoomTheme.track, in: Capsule())
                .overlay(Capsule().strokeBorder(RoomTheme.wood.opacity(0.65), lineWidth: 1))
                .frame(minHeight: 44)
        } else if purchaseStatus == .retrySave {
            Button(GameStrings.text("save.retry")) {
                store.retrySaveNow()
            }
            .font(RoomTheme.badgeFont)
            .foregroundStyle(.white)
            .frame(maxWidth: .infinity, minHeight: 38)
            .background { LiquidGlassLensIndicator(cornerRadius: 19) }
            .frame(minHeight: 44)
            .contentShape(Rectangle())
            .buttonStyle(CraftIconBadgeButtonStyle())
        } else {
            Button {
                store.buyFurniture(def.id, quoted: price)
            } label: {
                pricePillLabel(
                    price: price,
                    basePrice: basePrice,
                    onSale: onSale,
                    canAfford: canAfford,
                    isFeaturedCTA: isFeaturedCTA
                )
            }
            .buttonStyle(CraftIconBadgeButtonStyle())
            .accessibilityIdentifier("shopBuyFurniture_\(def.id.rawValue)")
        }
    }

    /// Quiet boutique price pill: calm warm-paper outline for standard affordable items,
    /// reserving solid persimmon Liquid Glass for wishlisted or discounted hero items.
    private func pricePillLabel(
        price: Int,
        basePrice: Int,
        onSale: Bool,
        canAfford: Bool,
        isFeaturedCTA: Bool
    ) -> some View {
        HStack(spacing: 5) {
            AssetOrSymbol(
                asset: "ui_coin",
                symbol: "dollarsign.circle.fill",
                size: 15,
                tint: isFeaturedCTA ? .white : RoomTheme.gold
            )
            if canAfford {
                Text("\(price)")
                    .font(RoomTheme.font(13.5, weight: .heavy, relativeTo: .footnote, maxScale: 1.2))
                    .monospacedDigit()
                    .lineLimit(1)
                if onSale {
                    Text("\(basePrice)")
                        .font(RoomTheme.badgeFont)
                        .monospacedDigit()
                        .strikethrough()
                        .opacity(0.75)
                        .lineLimit(1)
                }
            } else {
                Text(GameStrings.format("shop.shortCoins", max(0, price - store.availableCoinsForPurchase)))
                    .font(RoomTheme.font(12, weight: .heavy, relativeTo: .caption1, maxScale: 1.15))
                    .monospacedDigit()
                    .lineLimit(1)
                    .minimumScaleFactor(0.78)
            }
        }
        .foregroundStyle(isFeaturedCTA ? .white : (canAfford ? RoomTheme.ink : RoomTheme.secondary))
        .frame(maxWidth: .infinity, minHeight: 38)
        .background {
            if isFeaturedCTA {
                LiquidGlassLensIndicator(cornerRadius: 19)
            } else if canAfford {
                Capsule()
                    .fill(RoomTheme.warmIvory)
                    .overlay(
                        Capsule()
                            .strokeBorder(
                                LinearGradient(
                                    colors: [
                                        Color.white.opacity(colorScheme == .dark ? 0.22 : 0.72),
                                        RoomTheme.wood.opacity(colorScheme == .dark ? 0.62 : 0.82)
                                    ],
                                    startPoint: .top,
                                    endPoint: .bottom
                                ),
                                lineWidth: 1.15
                            )
                    )
                    .shadow(color: .black.opacity(colorScheme == .dark ? 0.16 : 0.05), radius: 3, y: 1.5)
            } else {
                Capsule()
                    .fill(RoomTheme.recessedLinen)
                    .overlay(
                        Capsule().strokeBorder(RoomTheme.wood.opacity(0.45), lineWidth: 0.9)
                    )
            }
        }
        .frame(minHeight: 44)
        .contentShape(Rectangle())
    }

    // MARK: - Room Skin Card (Unified Boutique Style)

    private func skinCard(_ def: RoomSkinDef) -> some View {
        let owned = store.state.home.skinsOwned.contains(def.id)
        let equipped = store.state.home.activeSkin == def.id
        let unlocked = DiaryThemes.themesUnlocked(store.state) || def.id == .defaultSkin
        let price = store.currentSkinPrice(def.id)
        let onSale = store.isSkinOnSale(def.id) && price < def.price
        let purchaseStatus = store.skinPurchaseStatus(for: def.id)
        let canAfford = store.availableCoinsForPurchase >= price

        return VStack(alignment: .leading, spacing: 10) {
            ZStack(alignment: .topTrailing) {
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .fill(skinSwatchColor(def.id))
                    .frame(height: 104)
                    .overlay(
                        RoundedRectangle(cornerRadius: 14, style: .continuous)
                            .strokeBorder(RoomTheme.wood.opacity(0.32), lineWidth: 0.9)
                    )
                    .overlay {
                        if let deco = def.id.decoAssetName {
                            Image(deco)
                                .resizable()
                                .scaledToFit()
                                .frame(width: 72, height: 72)
                        } else {
                            Image(systemName: "house.fill")
                                .font(.system(size: 32))
                                .foregroundStyle(RoomTheme.woodDeep)
                        }
                    }

                if onSale && !owned {
                    Text(GameStrings.text("shop.saleBadge"))
                        .font(RoomTheme.badgeFont)
                        .foregroundStyle(.white)
                        .padding(.horizontal, 8)
                        .padding(.vertical, 3)
                        .background(RoomTheme.coral, in: Capsule())
                        .padding(8)
                }
            }

            Text(GameStrings.roomSkinName(def.id))
                .font(RoomTheme.font(14.5, weight: .heavy, relativeTo: .subheadline, maxScale: 1.2))
                .foregroundStyle(RoomTheme.ink)
                .lineLimit(1)
                .minimumScaleFactor(0.8)
                .padding(.horizontal, 2)

            if equipped {
                Label(GameStrings.text("shop.skinEquipped"), systemImage: "checkmark.seal.fill")
                    .font(RoomTheme.font(12.5, weight: .heavy, relativeTo: .caption1, maxScale: 1.15))
                    .foregroundStyle(RoomTheme.darkMint)
                    .frame(maxWidth: .infinity, minHeight: 38)
                    .background(RoomTheme.paleMint, in: Capsule())
                    .frame(minHeight: 44)
            } else if owned {
                Button {
                    store.equipRoomSkin(def.id)
                } label: {
                    Text(GameStrings.text("shop.skinUse"))
                        .font(RoomTheme.font(13, weight: .heavy, relativeTo: .footnote, maxScale: 1.2))
                        .foregroundStyle(.white)
                        .frame(maxWidth: .infinity, minHeight: 38)
                        .background { LiquidGlassLensIndicator(cornerRadius: 19) }
                        .frame(minHeight: 44)
                        .contentShape(Rectangle())
                }
                .buttonStyle(CraftIconBadgeButtonStyle())
            } else if !unlocked {
                Label(GameStrings.format("shop.themeLocked", DiaryThemes.themeUnlockLevel()), systemImage: "lock.fill")
                    .font(RoomTheme.font(12, weight: .bold, relativeTo: .caption1, maxScale: 1.15))
                    .foregroundStyle(RoomTheme.secondary)
                    .frame(maxWidth: .infinity, minHeight: 38)
                    .background(RoomTheme.track, in: Capsule())
                    .frame(minHeight: 44)
            } else if purchaseStatus == .saving {
                Text(GameStrings.text("common.saving"))
                    .font(RoomTheme.badgeFont)
                    .foregroundStyle(RoomTheme.ink)
                    .frame(maxWidth: .infinity, minHeight: 38)
                    .background(RoomTheme.track, in: Capsule())
                    .overlay(Capsule().strokeBorder(RoomTheme.wood.opacity(0.65), lineWidth: 1))
                    .frame(minHeight: 44)
            } else if purchaseStatus == .retrySave {
                Button(GameStrings.text("save.retry")) {
                    store.retrySaveNow()
                }
                .font(RoomTheme.badgeFont)
                .foregroundStyle(.white)
                .frame(maxWidth: .infinity, minHeight: 38)
                .background { LiquidGlassLensIndicator(cornerRadius: 19) }
                .frame(minHeight: 44)
                .contentShape(Rectangle())
                .buttonStyle(CraftIconBadgeButtonStyle())
            } else {
                Button {
                    store.buyRoomSkin(def.id, quoted: price)
                } label: {
                    pricePillLabel(
                        price: price,
                        basePrice: def.price,
                        onSale: onSale,
                        canAfford: canAfford,
                        isFeaturedCTA: onSale && canAfford
                    )
                }
                .buttonStyle(CraftIconBadgeButtonStyle())
                .accessibilityIdentifier("shopBuySkin_\(def.id.rawValue)")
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
        .shadow(color: .black.opacity(colorScheme == .dark ? 0.20 : 0.06), radius: 6, y: 3)
        .dynamicTypeSize(...DynamicTypeSize.xxxLarge)
    }

    private func skinSwatchColor(_ id: RoomSkinID) -> Color {
        switch id {
        case .defaultSkin: Color(red: 0.953, green: 0.863, blue: 0.722)
        case .honey: Color(red: 0.914, green: 0.722, blue: 0.471).opacity(0.45)
        case .mint: Color(red: 0.749, green: 0.878, blue: 0.776).opacity(0.55)
        case .sakura: Color(red: 0.957, green: 0.788, blue: 0.824).opacity(0.55)
        }
    }
}
