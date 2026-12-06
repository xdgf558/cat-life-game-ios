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
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @State private var selectedTab: ShopTab = .basic

    private var columns: [GridItem] {
        [GridItem(.adaptive(minimum: dynamicTypeSize.isAccessibilitySize ? 148 : 104), spacing: 10)]
    }
    private let skinColumns = [GridItem(.adaptive(minimum: 150), spacing: 12)]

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
                        HStack(spacing: 8) {
                            Image(systemName: "moon.stars.fill")
                                .foregroundStyle(RoomTheme.gold)
                            Text(GameStrings.text("shop.nightSaleBanner"))
                                .font(.system(size: 12.5, weight: .heavy, design: .rounded))
                                .foregroundStyle(RoomTheme.ink)
                            Spacer()
                        }
                        .padding(.horizontal, 14)
                        .padding(.vertical, 10)
                        .background(RoomTheme.rewardPaper, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                        .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).stroke(RoomTheme.gold.opacity(0.7), lineWidth: 1.2))
                    }

                    switch selectedTab {
                    case .basic:
                        LazyVGrid(columns: columns, spacing: 10) {
                            ForEach(DiaryCatalog.basicShopFurniture, id: \.id) { def in
                                furnitureCard(def)
                            }
                        }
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
                .padding(16)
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

    private func themeSection(title: String, isInSeason: Bool, items: [FurnitureDef]) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 8) {
                Text(title)
                    .font(RoomTheme.font(15.5, weight: .heavy, relativeTo: .subheadline))
                    .foregroundStyle(RoomTheme.ink)
                if isInSeason {
                    Text(GameStrings.text("shop.inSeasonBadge"))
                        .font(RoomTheme.badgeFont)
                        .foregroundStyle(.white)
                        .padding(.horizontal, 8)
                        .padding(.vertical, 2.5)
                        .background(RoomTheme.coral, in: Capsule())
                }
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 4)

            LazyVGrid(columns: columns, spacing: 10) {
                ForEach(items, id: \.id) { def in
                    furnitureCard(def)
                }
            }
        }
    }

    private func furnitureCard(_ def: FurnitureDef) -> some View {
        let owned = store.state.home.furnitureOwned.contains(def.id)
        let lock = DiaryThemes.furnitureLock(store.state, id: def.id)
        let basePrice = def.price ?? 0
        let price = store.currentFurniturePrice(def.id)
        let onSale = store.isFurnitureOnSale(def.id) && price < basePrice
        let purchaseStatus = store.furniturePurchaseStatus(for: def.id)
        let canAfford = store.availableCoinsForPurchase >= price
        let isWish = store.state.home.wishlist == def.id

        return VStack(spacing: 6) {
            ZStack {
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .fill(
                        LinearGradient(
                            colors: [RoomTheme.rewardPaper, RoomTheme.recessedLinen],
                            startPoint: .top,
                            endPoint: .bottom
                        )
                    )
                    .frame(height: 80)

                Ellipse()
                    .fill(RoomTheme.wood.opacity(0.32))
                    .frame(width: 50, height: 10)
                    .blur(radius: 3)
                    .offset(y: 26)

                Image(def.id.assetName)
                    .resizable()
                    .scaledToFit()
                    .frame(width: 56, height: 56)
                    .opacity(lock == nil ? 1.0 : 0.45)

                VStack {
                    HStack(alignment: .top) {
                        Text(GameStrings.roomName(def.room))
                            .font(RoomTheme.badgeFont)
                            .foregroundStyle(RoomTheme.secondary)
                            .lineLimit(1)
                            .minimumScaleFactor(0.75)
                            .padding(.horizontal, 6)
                            .padding(.vertical, 2)
                            .background(RoomTheme.paper.opacity(0.92), in: Capsule())
                            .padding(.leading, 4)
                            .padding(.top, 4)
                        Spacer(minLength: 2)
                        if onSale && !owned {
                            Text(GameStrings.text("shop.saleBadge"))
                                .font(RoomTheme.badgeFont)
                                .foregroundStyle(.white)
                                .padding(.horizontal, 6)
                                .padding(.vertical, 2)
                                .background(RoomTheme.coral, in: Capsule())
                                .padding(.trailing, 4)
                                .padding(.top, 4)
                        } else if !owned && lock == nil {
                            Button {
                                store.toggleWishlist(def.id)
                            } label: {
                                Image(systemName: isWish ? "heart.fill" : "heart")
                                    .font(.system(size: 12, weight: .bold))
                                    .foregroundStyle(isWish ? RoomTheme.heartPink : RoomTheme.secondary)
                                    .frame(width: 28, height: 28)
                                    .background(RoomTheme.paper.opacity(0.94), in: Circle())
                                    .frame(width: 44, height: 44)
                                    .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                            .accessibilityLabel(GameStrings.text("shop.wishlistTag") + " · " + GameStrings.furnitureName(def.id))
                        }
                    }
                    Spacer()
                }
            }
            .frame(height: 80)

            VStack(spacing: 2) {
                Text(GameStrings.furnitureName(def.id))
                    .font(RoomTheme.controlFont)
                    .foregroundStyle(RoomTheme.ink)
                    .lineLimit(1)
                    .minimumScaleFactor(0.75)

                if onSale && !owned {
                    Text("\(basePrice)")
                        .font(RoomTheme.badgeFont)
                        .strikethrough()
                        .foregroundStyle(RoomTheme.secondary)
                } else if isWish && !owned {
                    Text(GameStrings.text("shop.wishlistTag"))
                        .font(RoomTheme.badgeFont)
                        .foregroundStyle(RoomTheme.coralDeep)
                }
            }

            if owned {
                Label(GameStrings.text("shop.owned"), systemImage: "checkmark.seal.fill")
                    .font(RoomTheme.badgeFont)
                    .foregroundStyle(RoomTheme.darkMint)
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
                    .frame(maxWidth: .infinity, minHeight: 36)
                    .background(RoomTheme.paleMint, in: Capsule())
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
                    .font(RoomTheme.badgeFont)
                    .foregroundStyle(RoomTheme.secondary)
                    .lineLimit(1)
                    .minimumScaleFactor(0.75)
                    .padding(.horizontal, 4)
                    .frame(maxWidth: .infinity, minHeight: 36)
                    .background(RoomTheme.track, in: Capsule())
            } else if purchaseStatus == .saving {
                Text(GameStrings.text("common.saving"))
                    .font(RoomTheme.badgeFont)
                    .foregroundStyle(RoomTheme.ink)
                    .frame(maxWidth: .infinity, minHeight: 36)
                    .background(RoomTheme.track, in: Capsule())
                    .overlay(Capsule().stroke(RoomTheme.wood.opacity(0.65), lineWidth: 1))
            } else if purchaseStatus == .retrySave {
                Button(GameStrings.text("save.retry")) {
                    store.retrySaveNow()
                }
                .font(RoomTheme.badgeFont)
                .foregroundStyle(.white)
                .frame(maxWidth: .infinity, minHeight: 44)
                .background(RoomTheme.coral, in: Capsule())
                .buttonStyle(CraftIconBadgeButtonStyle())
            } else {
                Button {
                    store.buyFurniture(def.id, quoted: price)
                } label: {
                    HStack(spacing: 4) {
                        AssetOrSymbol(asset: "ui_coin", symbol: "dollarsign.circle.fill", size: 14, tint: canAfford ? .white : RoomTheme.gold)
                        Text(canAfford ? "\(price)" : GameStrings.format("shop.shortCoins", max(0, price - store.availableCoinsForPurchase)))
                            .font(RoomTheme.font(11.5, weight: .heavy, relativeTo: .caption1, maxScale: 1.2))
                            .monospacedDigit()
                            .lineLimit(1)
                            .minimumScaleFactor(0.75)
                    }
                    .foregroundStyle(canAfford ? .white : RoomTheme.ink)
                    .frame(maxWidth: .infinity, minHeight: 38)
                    .background(
                        Capsule().fill(canAfford ? RoomTheme.coral : RoomTheme.chipBg)
                            .shadow(color: canAfford ? RoomTheme.coralShadow.opacity(0.32) : .clear, radius: 4, y: 2)
                    )
                    .frame(minHeight: 44)
                    .contentShape(Rectangle())
                }
                .buttonStyle(CraftIconBadgeButtonStyle())
                .accessibilityIdentifier("shopBuyFurniture_\(def.id.rawValue)")
            }
        }
        .padding(7)
        .background(RoomTheme.paper, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .stroke(
                    (onSale && !owned) ? RoomTheme.gold : (isWish && !owned ? RoomTheme.coral : RoomTheme.wood.opacity(0.65)),
                    lineWidth: (onSale || (isWish && !owned)) ? 1.8 : 1.1
                )
        )
        .shadow(color: .black.opacity(0.06), radius: 5, y: 3)
        .dynamicTypeSize(...DynamicTypeSize.xxxLarge)
    }

    private func skinCard(_ def: RoomSkinDef) -> some View {
        let owned = store.state.home.skinsOwned.contains(def.id)
        let equipped = store.state.home.activeSkin == def.id
        let unlocked = DiaryThemes.themesUnlocked(store.state) || def.id == .defaultSkin
        let price = store.currentSkinPrice(def.id)
        let onSale = store.isSkinOnSale(def.id) && price < def.price
        let purchaseStatus = store.skinPurchaseStatus(for: def.id)
        let canAfford = store.availableCoinsForPurchase >= price

        return VStack(spacing: 10) {
            ZStack(alignment: .topTrailing) {
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .fill(skinSwatchColor(def.id))
                    .frame(height: 92)
                    .overlay {
                        if let deco = def.id.decoAssetName {
                            Image(deco)
                                .resizable()
                                .scaledToFit()
                                .frame(width: 68, height: 68)
                        } else {
                            Image(systemName: "house.fill")
                                .font(.system(size: 30))
                                .foregroundStyle(RoomTheme.woodDeep)
                        }
                    }

                if onSale && !owned {
                    Text(GameStrings.text("shop.saleBadge"))
                        .font(RoomTheme.badgeFont)
                        .foregroundStyle(.white)
                        .padding(.horizontal, 6)
                        .padding(.vertical, 3)
                        .background(RoomTheme.coral, in: Capsule())
                        .padding(6)
                }
            }

            VStack(spacing: 2) {
                Text(GameStrings.roomSkinName(def.id))
                    .font(RoomTheme.font(14.5, weight: .heavy, relativeTo: .subheadline))
                    .foregroundStyle(RoomTheme.ink)
                if onSale && !owned {
                    Text("\(def.price)")
                        .font(RoomTheme.badgeFont)
                        .strikethrough()
                        .foregroundStyle(RoomTheme.secondary)
                }
            }

            if equipped {
                Label(GameStrings.text("shop.skinEquipped"), systemImage: "checkmark.seal.fill")
                    .font(RoomTheme.font(12, weight: .heavy, relativeTo: .caption1))
                    .foregroundStyle(RoomTheme.darkMint)
                    .frame(maxWidth: .infinity, minHeight: 38)
                    .background(RoomTheme.paleMint, in: Capsule())
            } else if owned {
                Button(GameStrings.text("shop.skinUse")) {
                    store.equipRoomSkin(def.id)
                }
                .font(RoomTheme.controlFont)
                .foregroundStyle(.white)
                .frame(maxWidth: .infinity, minHeight: 44)
                .background(RoomTheme.coral, in: Capsule())
            } else if !unlocked {
                Label(GameStrings.format("shop.themeLocked", DiaryThemes.themeUnlockLevel()), systemImage: "lock.fill")
                    .font(RoomTheme.badgeFont)
                    .foregroundStyle(RoomTheme.secondary)
                    .frame(maxWidth: .infinity, minHeight: 38)
                    .background(RoomTheme.track, in: Capsule())
            } else if purchaseStatus == .saving {
                Text(GameStrings.text("common.saving"))
                    .font(RoomTheme.font(12, weight: .heavy, relativeTo: .caption1))
                    .foregroundStyle(RoomTheme.ink)
                    .frame(maxWidth: .infinity, minHeight: 38)
                    .background(RoomTheme.track, in: Capsule())
                    .overlay(Capsule().stroke(RoomTheme.wood.opacity(0.65), lineWidth: 1))
            } else if purchaseStatus == .retrySave {
                Button(GameStrings.text("save.retry")) {
                    store.retrySaveNow()
                }
                .font(RoomTheme.font(12, weight: .heavy, relativeTo: .caption1))
                .foregroundStyle(.white)
                .frame(maxWidth: .infinity, minHeight: 44)
                .background(RoomTheme.coral, in: Capsule())
                .buttonStyle(CraftIconBadgeButtonStyle())
            } else {
                Button {
                    store.buyRoomSkin(def.id, quoted: price)
                } label: {
                    HStack(spacing: 4) {
                        AssetOrSymbol(asset: "ui_coin", symbol: "dollarsign.circle.fill", size: 14, tint: canAfford ? .white : RoomTheme.gold)
                        Text(canAfford ? "\(price)" : GameStrings.format("shop.shortCoins", max(0, price - store.availableCoinsForPurchase)))
                            .font(RoomTheme.controlFont)
                            .monospacedDigit()
                    }
                    .foregroundStyle(canAfford ? .white : RoomTheme.ink)
                    .frame(maxWidth: .infinity, minHeight: 44)
                    .background(Capsule().fill(canAfford ? RoomTheme.coral : RoomTheme.chipBg))
                }
                .buttonStyle(CraftIconBadgeButtonStyle())
                .accessibilityIdentifier("shopBuySkin_\(def.id.rawValue)")
            }
        }
        .padding(10)
        .background(RoomTheme.paper, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 20, style: .continuous).stroke(equipped ? RoomTheme.mint : RoomTheme.wood.opacity(0.65), lineWidth: equipped ? 1.8 : 1.1))
        .shadow(color: .black.opacity(0.06), radius: 5, y: 3)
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
