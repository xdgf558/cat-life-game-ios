import SwiftUI
import CatGameCore

private struct InspectingPhotoItem: Identifiable {
    let id: String
    let isRare: Bool
    let tier: AlbumTier?
}

struct DiarySheetView: View {
    private enum DiaryTab: String, CaseIterable, Identifiable {
        case core
        case xueqiu
        case album
        case treasures
        var id: String { rawValue }
    }

    @Bindable var store: DiaryAppStore
    @Environment(\.dismiss) private var dismiss
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @State private var selectedTab: DiaryTab = .core
    @State private var selectedCategory: PhotoCategory?
    @State private var selectedAlbumTier: AlbumTier?
    @State private var inspectingPhoto: InspectingPhotoItem?
    @State private var inspectingTreasure: TreasureDef?
    @State private var showingRenameSheet = false
    @Namespace private var diaryTabLens
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var filteredCorePhotos: [PhotoDef] {
        guard let category = selectedCategory else { return DiaryCatalog.photos }
        return DiaryCatalog.photos.filter { $0.category == category }
    }

    private var filteredAlbumPhotos: [AlbumPhotoDef] {
        guard let tier = selectedAlbumTier else { return DiaryCatalog.albumPhotos }
        return DiaryCatalog.albumPhotos.filter { $0.tier == tier }
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 10) {
                    scrapbookHeaderCard
                    sectionTabBar

                    switch selectedTab {
                    case .core:
                        coreCategoryFilterBar
                        photoGrid(
                            items: filteredCorePhotos.map { ($0.id, $0.isRare, nil as AlbumTier?, GameStrings.text("diary.lockedHint")) }
                        )
                        if selectedCategory == nil,
                           store.isLoftUnlocked || DiaryCatalog.renovationPhotos.contains(where: { store.state.diary.photos.contains($0.id) }) {
                            VStack(alignment: .leading, spacing: 10) {
                                HStack {
                                    Text(GameStrings.text("diary.loftPhotosSection"))
                                        .font(RoomTheme.font(14.5, weight: .heavy, relativeTo: .subheadline))
                                        .foregroundStyle(RoomTheme.ink)
                                    Spacer()
                                    let got = DiaryCatalog.renovationPhotos.filter { store.state.diary.photos.contains($0.id) }.count
                                    Text("\(got)/\(DiaryCatalog.renovationPhotos.count)")
                                        .font(RoomTheme.font(12, weight: .bold, relativeTo: .caption1))
                                        .monospacedDigit()
                                        .foregroundStyle(RoomTheme.coralDeep)
                                }
                                photoGrid(
                                    items: DiaryCatalog.renovationPhotos.map { ($0.id, false, nil as AlbumTier?, GameStrings.text("diary.loftPhotoLockedHint")) }
                                )
                            }
                            .padding(.top, 6)
                        }
                        if selectedCategory == nil,
                           store.isFestivalActive || DiaryCatalog.festivalPhotos.contains(where: { store.state.diary.photos.contains($0.id) }) {
                            VStack(alignment: .leading, spacing: 10) {
                                HStack {
                                    Text(GameStrings.text("diary.festivalPhotosSection"))
                                        .font(RoomTheme.font(14.5, weight: .heavy, relativeTo: .subheadline))
                                        .foregroundStyle(RoomTheme.ink)
                                    Spacer()
                                    let got = DiaryCatalog.festivalPhotos.filter { store.state.diary.photos.contains($0.id) }.count
                                    Text("\(got)/\(DiaryCatalog.festivalPhotos.count)")
                                        .font(RoomTheme.font(12, weight: .bold, relativeTo: .caption1))
                                        .monospacedDigit()
                                        .foregroundStyle(RoomTheme.festiveBerryText)
                                }
                                photoGrid(
                                    items: DiaryCatalog.festivalPhotos.map { ($0.id, false, nil as AlbumTier?, GameStrings.festivalLimitedTag($0.festival)) }
                                )
                            }
                            .padding(.top, 6)
                        }
                    case .xueqiu:
                        photoGrid(
                            items: DiaryCatalog.extraPhotos.map { ($0.id, $0.isRare, nil as AlbumTier?, GameStrings.text("diary.lockedHint")) }
                        )
                    case .album:
                        if !store.isAlbumOpen {
                            lockedCard(icon: "sparkles", text: GameStrings.text("diary.albumLocked"))
                        } else {
                            albumTierFilterBar
                            photoGrid(
                                items: filteredAlbumPhotos.map { ($0.id, false, $0.tier as AlbumTier?, GameStrings.albumPhotoHint($0.id)) }
                            )
                        }
                    case .treasures:
                        treasuresSection
                    }
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 12)
            }
            .background(RoomTheme.cream.ignoresSafeArea())
            .navigationTitle(GameStrings.text("diary.title"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button {
                        showingRenameSheet = true
                    } label: {
                        Label(GameStrings.text("catRename.editButton"), systemImage: "pencil")
                            .labelStyle(.iconOnly)
                            .font(.system(size: 15, weight: .bold))
                            .foregroundStyle(RoomTheme.coralDeep)
                    }
                    .accessibilityLabel(GameStrings.text("catRename.title"))
                    .accessibilityIdentifier("diaryRenameCatButton")
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Button(GameStrings.text("common.done")) { dismiss() }
                        .fontWeight(.bold)
                        .foregroundStyle(RoomTheme.coralDeep)
                        .accessibilityIdentifier("diaryDoneButton")
                }
            }
            .sheet(isPresented: $showingRenameSheet) {
                CatRenameSheetView(store: store, initialCat: store.effectiveSelectedCatID)
            }
            .sheet(item: $inspectingPhoto) { item in
                PhotoDetailSheet(
                    photoID: item.id,
                    isRare: item.isRare,
                    tier: item.tier,
                    capturedAt: store.state.diary.photoDates[item.id],
                    createdAt: store.state.createdAt,
                    calendar: store.calendar
                )
            }
            .sheet(item: $inspectingTreasure) { treasure in
                TreasureDetailSheet(
                    treasure: treasure,
                    count: DiaryOuting.treasureTimes(store.state, id: treasure.id)
                )
            }
        }
    }

    /// One compact line (days together · progress) + thin bar + keepsake badges, so 2 rows of Polaroids appear in the first viewport.
    private var scrapbookHeaderCard: some View {
        let progress = store.photoProgress
        let reached = store.reachedMilestones
        return VStack(alignment: .leading, spacing: 6) {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Text(GameStrings.format("diary.daysTogether", store.daysTogether))
                    .font(RoomTheme.font(15, weight: .heavy, relativeTo: .subheadline))
                    .foregroundStyle(RoomTheme.ink)
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
                Spacer(minLength: 4)
                Text(GameStrings.format("diary.progressFormat", progress.got, progress.total))
                    .font(RoomTheme.font(12, weight: .heavy, relativeTo: .caption1))
                    .monospacedDigit()
                    .foregroundStyle(RoomTheme.coralDeep)
                    .lineLimit(1)
            }

            GeometryReader { bar in
                ZStack(alignment: .leading) {
                    Capsule().fill(RoomTheme.track)
                    Capsule()
                        .fill(LinearGradient(colors: [RoomTheme.coral, RoomTheme.gold], startPoint: .leading, endPoint: .trailing))
                        .frame(width: bar.size.width * min(1, CGFloat(progress.got) / CGFloat(max(1, progress.total))))
                }
            }
            .frame(height: 5)

            if !reached.isEmpty || !store.state.festivalCards.isEmpty {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 6) {
                        ForEach(reached) { m in
                            Button {
                                dismiss()
                                store.showMilestone(m)
                            } label: {
                                HStack(spacing: 4) {
                                    Image(systemName: "rosette")
                                        .font(.system(size: 11, weight: .bold))
                                        .foregroundStyle(RoomTheme.gold)
                                    Text(GameStrings.milestoneTitle(m))
                                        .font(RoomTheme.badgeFont)
                                        .foregroundStyle(RoomTheme.ink)
                                }
                                .padding(.horizontal, 10)
                                .frame(minHeight: 32)
                                .background(RoomTheme.rewardPaper, in: Capsule())
                                .overlay(Capsule().stroke(RoomTheme.gold.opacity(0.65), lineWidth: 1))
                                .frame(minHeight: 44)
                                .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                            .accessibilityLabel(GameStrings.text("milestone.sectionTitle") + " · " + GameStrings.milestoneTitle(m))
                            .accessibilityIdentifier("diaryMilestoneBadge_\(m.rawValue)")
                        }

                        ForEach(store.state.festivalCards) { festID in
                            Button {
                                dismiss()
                                store.openFestivalCard(festID)
                            } label: {
                                HStack(spacing: 4) {
                                    Image(systemName: "snowflake")
                                        .font(.system(size: 11, weight: .bold))
                                        .foregroundStyle(RoomTheme.festiveBerryText)
                                    Text(GameStrings.festivalBadge(festID))
                                        .font(RoomTheme.badgeFont)
                                        .foregroundStyle(RoomTheme.ink)
                                }
                                .padding(.horizontal, 10)
                                .frame(minHeight: 32)
                                .background(RoomTheme.festivePaper, in: Capsule())
                                .overlay(Capsule().stroke(RoomTheme.festiveBerry.opacity(0.65), lineWidth: 1.2))
                                .frame(minHeight: 44)
                                .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                            .accessibilityLabel(GameStrings.festivalName(festID))
                            .accessibilityIdentifier("diaryFestivalCardBadge_\(festID.rawValue)")
                        }
                    }
                }
            }
        }
        .padding(.horizontal, 13)
        .padding(.vertical, 9)
        .background(RoomTheme.paper, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).stroke(RoomTheme.wood.opacity(0.6), lineWidth: 1))
        .dynamicTypeSize(...DynamicTypeSize.xxxLarge)
    }

    /// Four equal-width tabs (title + count) so none is clipped, in any language.
    private var sectionTabBar: some View {
        HStack(spacing: 4) {
            tabPill(.core, title: GameStrings.text("diary.tab.core"), badge: "\(store.photoProgress.got)/\(store.photoProgress.total)")
            tabPill(.xueqiu, title: GameStrings.text("diary.tab.xueqiu"), badge: "\(store.extraPhotoProgress.got)/\(store.extraPhotoProgress.total)")
            tabPill(.album, title: GameStrings.text("diary.tab.album"), badge: store.isAlbumOpen ? "\(store.albumProgress.got)/\(store.albumProgress.total)" : "🔒")
            tabPill(.treasures, title: GameStrings.text("diary.tab.treasures"), badge: "\(store.allTreasureCount)/\(DiaryCatalog.carriedTreasures.count)")
        }
        .padding(4)
        .background {
            LiquidGlassSurface(
                cornerRadius: 16,
                tint: RoomTheme.chipBg,
                tintOpacity: 0.90
            )
        }
        .dynamicTypeSize(...DynamicTypeSize.xxxLarge)
    }

    private func tabPill(_ tab: DiaryTab, title: String, badge: String) -> some View {
        let active = selectedTab == tab
        return Button {
            withAnimation(reduceMotion ? LiquidGlassTokens.reducedFade : LiquidGlassTokens.lensSpring) {
                selectedTab = tab
            }
        } label: {
            VStack(spacing: 1) {
                Text(title)
                    .font(RoomTheme.font(12, weight: .heavy, relativeTo: .caption1, maxScale: 1.2))
                    .lineLimit(1)
                    .minimumScaleFactor(0.75)
                Text(badge)
                    .font(RoomTheme.badgeFont)
                    .monospacedDigit()
                    .opacity(0.9)
            }
            .foregroundStyle(active ? .white : RoomTheme.ink)
            .padding(.horizontal, 4)
            .frame(maxWidth: .infinity, minHeight: 44)
            .background {
                if active {
                    LiquidGlassLensIndicator(cornerRadius: 12)
                        .liquidGlassMatchedLens(
                            id: "diaryTabLens",
                            in: diaryTabLens,
                            reduceMotion: reduceMotion
                        )
                }
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(active ? .isSelected : [])
    }

    private var coreCategoryFilterBar: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 7) {
                filterPill(title: GameStrings.text("common.all"), active: selectedCategory == nil) {
                    selectedCategory = nil
                }
                ForEach(PhotoCategory.coreCategories, id: \.self) { category in
                    filterPill(title: GameStrings.photoCategoryName(category), active: selectedCategory == category) {
                        selectedCategory = category
                    }
                }
            }
        }
    }

    private var albumTierFilterBar: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 7) {
                filterPill(title: GameStrings.text("common.all"), active: selectedAlbumTier == nil) {
                    selectedAlbumTier = nil
                }
                ForEach(AlbumTier.allCases, id: \.self) { tier in
                    filterPill(title: "\(tier.stars) \(GameStrings.albumTierName(tier))", active: selectedAlbumTier == tier) {
                        selectedAlbumTier = tier
                    }
                }
            }
        }
    }

    private func filterPill(title: String, active: Bool, action: @escaping () -> Void) -> some View {
        EditorialFilterPill(title: title, active: active, action: action)
    }

    private func lockedCard(icon: String, text: String) -> some View {
        VStack(spacing: 10) {
            Image(systemName: icon)
                .font(.system(size: 30))
                .foregroundStyle(RoomTheme.gold)
            Text(text)
                .font(.system(size: 13.5, weight: .bold, design: .rounded))
                .foregroundStyle(RoomTheme.secondary)
                .multilineTextAlignment(.center)
        }
        .padding(24)
        .frame(maxWidth: .infinity)
        .background(RoomTheme.paper, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 18, style: .continuous).stroke(RoomTheme.wood.opacity(0.55), lineWidth: 1.1))
    }

    private func photoGrid(items: [(id: String, isRare: Bool, tier: AlbumTier?, hint: String)]) -> some View {
        let minCardWidth: CGFloat = dynamicTypeSize.isAccessibilitySize ? 148 : 102
        return LazyVGrid(columns: [GridItem(.adaptive(minimum: minCardWidth), spacing: 11)], spacing: 14) {
            ForEach(Array(items.enumerated()), id: \.element.id) { index, item in
                polaroidGridCard(id: item.id, isRare: item.isRare, tier: item.tier, lockedHint: item.hint, index: index)
                    .dynamicTypeSize(...DynamicTypeSize.xxxLarge)
            }
        }
        .padding(.top, 2)
    }

    private func polaroidGridCard(id: String, isRare: Bool, tier: AlbumTier?, lockedHint: String, index: Int) -> some View {
        let unlocked = store.state.diary.photos.contains(id)
        let tilt: Double = unlocked ? (index.isMultiple(of: 2) ? -1.1 : 1.1) : 0
        let festivalPhoto = DiaryCatalog.festivalPhotoDef(id)
        let highlighted = unlocked && (isRare || tier == .dream || tier == .season || festivalPhoto != nil)
        let strokeColor: Color = if unlocked && festivalPhoto != nil {
            RoomTheme.festiveBerry.opacity(0.85)
        } else if highlighted {
            RoomTheme.gold.opacity(0.85)
        } else {
            RoomTheme.wood.opacity(0.55)
        }

        return Button {
            if unlocked {
                inspectingPhoto = InspectingPhotoItem(id: id, isRare: isRare, tier: tier)
            }
        } label: {
            VStack(spacing: 5) {
                ZStack(alignment: .topTrailing) {
                    if unlocked {
                        Image(id)
                            .resizable()
                            .scaledToFill()
                            .frame(height: 80)
                            .clipped()
                            .clipShape(RoundedRectangle(cornerRadius: 6))
                    } else {
                        RoundedRectangle(cornerRadius: 6)
                            .fill(RoomTheme.track.opacity(0.75))
                            .frame(height: 80)
                            .overlay {
                                Image(systemName: "camera.aperture")
                                    .font(.system(size: 20))
                                    .foregroundStyle(RoomTheme.secondary.opacity(0.42))
                            }
                    }

                    if unlocked, let tier {
                        Text(tier.stars)
                            .font(RoomTheme.badgeFont)
                            .foregroundStyle(RoomTheme.rareBadgeInk)
                            .padding(.horizontal, 5)
                            .padding(.vertical, 2)
                            .background(RoomTheme.rareBadgeFill, in: Capsule())
                            .padding(4)
                    } else if unlocked && isRare {
                        Text("✦")
                            .font(RoomTheme.badgeFont)
                            .foregroundStyle(RoomTheme.rareBadgeInk)
                            .frame(width: 19, height: 19)
                            .background(RoomTheme.rareBadgeFill, in: Circle())
                            .overlay(Circle().stroke(.white.opacity(0.85), lineWidth: 1))
                            .padding(4)
                            .accessibilityIdentifier("diaryRareGridBadge_\(id)")
                    }
                }

                Text(unlocked ? GameStrings.photoTitle(id) : lockedHint)
                    .font(RoomTheme.badgeFont)
                    .foregroundStyle(unlocked ? RoomTheme.ink : RoomTheme.secondary)
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
                    .padding(.bottom, 3)
            }
            .padding(.horizontal, 6)
            .padding(.top, 6)
            .padding(.bottom, 4)
            .background(
                unlocked ? (festivalPhoto != nil ? RoomTheme.festivePaper : RoomTheme.polaroidPaper) : RoomTheme.paper.opacity(0.75),
                in: RoundedRectangle(cornerRadius: 10)
            )
            .overlay(
                RoundedRectangle(cornerRadius: 10)
                    .stroke(strokeColor, lineWidth: highlighted ? 1.5 : 1)
            )
            .shadow(color: .black.opacity(unlocked ? 0.12 : 0.04), radius: unlocked ? 5 : 2, y: unlocked ? 3 : 1)
            .rotationEffect(.degrees(tilt))
        }
        .buttonStyle(CraftIconBadgeButtonStyle())
        .disabled(!unlocked)
    }

    private var treasuresSection: some View {
        let currentSeason = store.currentSeason
        return VStack(alignment: .leading, spacing: 16) {
            VStack(spacing: 10) {
                HStack {
                    Text(GameStrings.text("diary.treasureRegularSection"))
                        .font(RoomTheme.font(14.5, weight: .heavy, relativeTo: .subheadline))
                        .foregroundStyle(RoomTheme.ink)
                    Spacer()
                    Text(DiaryOuting.outingUnlocked(store.state)
                        ? GameStrings.format("diary.treasureProgress", store.treasureCount, DiaryCatalog.treasures.count)
                        : GameStrings.text("diary.treasureLocked"))
                        .font(RoomTheme.font(12, weight: .bold, relativeTo: .caption1))
                        .foregroundStyle(RoomTheme.secondary)
                }

                treasureGrid(DiaryCatalog.treasures)
            }

            VStack(alignment: .leading, spacing: 10) {
                HStack {
                    Text(GameStrings.text("diary.treasureSeasonSection"))
                        .font(RoomTheme.font(14.5, weight: .heavy, relativeTo: .subheadline))
                        .foregroundStyle(RoomTheme.ink)
                    Spacer()
                    Text(GameStrings.format("diary.treasureSeasonProgress", store.seasonTreasureCount, DiaryCatalog.seasonTreasures.count))
                        .font(RoomTheme.font(12, weight: .bold, relativeTo: .caption1))
                        .foregroundStyle(RoomTheme.coralDeep)
                }

                ForEach(Season.allCases) { season in
                    let isCurrent = season == currentSeason
                    VStack(alignment: .leading, spacing: 6) {
                        HStack(spacing: 6) {
                            Text(GameStrings.format("diary.treasureSeasonHint", GameStrings.seasonName(season), GameStrings.seasonMonths(season)))
                                .font(RoomTheme.controlFont)
                                .foregroundStyle(isCurrent ? RoomTheme.coralDeep : RoomTheme.secondary)
                            if isCurrent {
                                Text(GameStrings.text("shop.inSeasonBadge"))
                                    .font(RoomTheme.badgeFont)
                                    .foregroundStyle(.white)
                                    .padding(.horizontal, 6)
                                    .padding(.vertical, 1.5)
                                    .background(RoomTheme.coral, in: Capsule())
                            }
                            Spacer()
                        }
                        treasureGrid(DiaryCatalog.seasonTreasures(for: season))
                    }
                }
            }

            if store.isFestivalActive || DiaryCatalog.festivalTreasures.contains(where: { DiaryOuting.treasureTimes(store.state, id: $0.id) > 0 }) {
                VStack(alignment: .leading, spacing: 10) {
                    HStack {
                        Text(GameStrings.text("diary.treasureFestivalSection"))
                            .font(RoomTheme.font(14.5, weight: .heavy, relativeTo: .subheadline))
                            .foregroundStyle(RoomTheme.ink)
                        Spacer()
                        let got = DiaryCatalog.festivalTreasures.filter { DiaryOuting.treasureTimes(store.state, id: $0.id) > 0 }.count
                        Text("\(got)/\(DiaryCatalog.festivalTreasures.count)")
                            .font(RoomTheme.font(12, weight: .bold, relativeTo: .caption1))
                            .monospacedDigit()
                            .foregroundStyle(RoomTheme.festiveBerryText)
                    }
                    treasureGrid(DiaryCatalog.festivalTreasures)
                }
            }
        }
    }

    private func treasureGrid(_ list: [TreasureDef]) -> some View {
        LazyVGrid(columns: [GridItem(.adaptive(minimum: 98), spacing: 10)], spacing: 10) {
            ForEach(list) { treasure in
                let count = DiaryOuting.treasureTimes(store.state, id: treasure.id)
                let found = count > 0
                Button {
                    if found { inspectingTreasure = treasure }
                } label: {
                    VStack(spacing: 6) {
                        ZStack(alignment: .topTrailing) {
                            if found {
                                Image(treasure.id.assetName)
                                    .resizable()
                                    .scaledToFit()
                                    .frame(width: 58, height: 58)
                            } else {
                                Circle()
                                    .fill(RoomTheme.track.opacity(0.8))
                                    .frame(width: 56, height: 56)
                                    .overlay {
                                        Text("?")
                                            .font(RoomTheme.font(20, weight: .heavy, relativeTo: .title3))
                                            .foregroundStyle(RoomTheme.secondary.opacity(0.55))
                                    }
                            }
                            if found {
                                let isGoldBadge = treasure.rarity == .legend
                                Text(GameStrings.format("diary.treasureCount", count))
                                    .font(RoomTheme.badgeFont)
                                    .foregroundStyle(isGoldBadge ? RoomTheme.rareBadgeInk : .white)
                                    .padding(.horizontal, 5.5)
                                    .padding(.vertical, 2)
                                    .background(isGoldBadge ? RoomTheme.rareBadgeFill : RoomTheme.coral, in: Capsule())
                            }
                        }
                        Text(found ? GameStrings.treasureName(treasure.id) : "？？？")
                            .font(RoomTheme.badgeFont)
                            .foregroundStyle(found ? RoomTheme.ink : RoomTheme.secondary)
                            .lineLimit(1)
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 10)
                    .padding(.horizontal, 6)
                    .background(found ? RoomTheme.paper : RoomTheme.paper.opacity(0.6), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                    .overlay(
                        RoundedRectangle(cornerRadius: 16, style: .continuous)
                            .stroke(found && (treasure.rarity != .common || treasure.season != nil) ? RoomTheme.gold.opacity(0.7) : RoomTheme.wood.opacity(0.5), lineWidth: 1.1)
                    )
                }
                .buttonStyle(CraftIconBadgeButtonStyle())
                .disabled(!found)
            }
        }
    }
}

private struct PhotoDetailSheet: View {
    let photoID: String
    let isRare: Bool
    let tier: AlbumTier?
    let capturedAt: Int64?
    let createdAt: Int64
    let calendar: Calendar
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            ScrollView {
                let festPhoto = DiaryCatalog.festivalPhotoDef(photoID)
                VStack(spacing: 18) {
                    ZStack(alignment: .top) {
                        VStack(spacing: 14) {
                            Image(photoID)
                                .resizable()
                                .scaledToFit()
                                .clipShape(RoundedRectangle(cornerRadius: 8))
                                .overlay(RoundedRectangle(cornerRadius: 8).stroke(RoomTheme.wood.opacity(0.35), lineWidth: 1))

                            VStack(alignment: .leading, spacing: 6) {
                                HStack(spacing: 8) {
                                    Text(GameStrings.photoTitle(photoID))
                                        .font(RoomTheme.font(20, weight: .heavy, relativeTo: .title3))
                                        .foregroundStyle(RoomTheme.ink)
                                    if let fest = festPhoto {
                                        Text(GameStrings.festivalLimitedTag(fest.festival))
                                            .font(RoomTheme.badgeFont)
                                            .foregroundStyle(.white)
                                            .padding(.horizontal, 8)
                                            .padding(.vertical, 3)
                                            .background(RoomTheme.festiveBerry, in: Capsule())
                                    } else if let tier {
                                        Text("\(tier.stars) \(GameStrings.albumTierName(tier))")
                                            .font(RoomTheme.badgeFont)
                                            .foregroundStyle(RoomTheme.rareBadgeInk)
                                            .padding(.horizontal, 8)
                                            .padding(.vertical, 3)
                                            .background(RoomTheme.rareBadgeFill, in: Capsule())
                                    } else if isRare {
                                        Text(GameStrings.text("diary.rareSparkleBadge"))
                                            .font(RoomTheme.badgeFont)
                                            .foregroundStyle(RoomTheme.rareBadgeInk)
                                            .lineLimit(1)
                                            .fixedSize(horizontal: true, vertical: false)
                                            .padding(.horizontal, 8)
                                            .frame(height: 22)
                                            .background(RoomTheme.rareBadgeFill, in: Capsule())
                                    }
                                    Spacer()
                                }

                                Text(GameStrings.photoCaption(photoID))
                                    .font(RoomTheme.font(15, weight: .medium, relativeTo: .body))
                                    .foregroundStyle(RoomTheme.secondary)
                                    .fixedSize(horizontal: false, vertical: true)

                                if let capturedAt {
                                    Text(DayClock.date(fromEpochMs: capturedAt).formatted(date: .abbreviated, time: .omitted))
                                        .font(RoomTheme.badgeFont)
                                        .foregroundStyle(RoomTheme.secondary)
                                        .frame(maxWidth: .infinity, alignment: .trailing)
                                        .padding(.top, 4)
                                }
                            }
                            .padding(.horizontal, 4)
                            .padding(.bottom, 6)
                        }
                        .padding(16)
                        .background(festPhoto != nil ? RoomTheme.festivePaper : RoomTheme.polaroidPaper, in: RoundedRectangle(cornerRadius: 14))
                        .overlay {
                            if festPhoto != nil {
                                ZStack {
                                    RoundedRectangle(cornerRadius: 14).stroke(RoomTheme.festivePine, lineWidth: 2).padding(4)
                                    RoundedRectangle(cornerRadius: 11).stroke(RoomTheme.festiveBerry, lineWidth: 1.2).padding(8)
                                }
                            } else {
                                RoundedRectangle(cornerRadius: 14).stroke(RoomTheme.wood.opacity(0.45), lineWidth: 1)
                            }
                        }
                        .shadow(color: .black.opacity(0.16), radius: 14, y: 8)

                        WashiTapeStrip(tint: (festPhoto != nil ? RoomTheme.festivePine : RoomTheme.coral).opacity(0.48), width: 64)
                            .offset(y: -6)
                    }

                    PostcardShareButton(
                        photoID: photoID,
                        capturedAt: capturedAt,
                        createdAt: createdAt,
                        calendar: calendar
                    )
                }
                .padding(22)
            }
            .background(RoomTheme.cream.ignoresSafeArea())
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button(GameStrings.text("common.close")) { dismiss() }
                        .fontWeight(.bold)
                        .foregroundStyle(RoomTheme.coralDeep)
                }
            }
        }
    }
}

private struct TreasureDetailSheet: View {
    let treasure: TreasureDef
    let count: Int
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            VStack(spacing: 16) {
                Image(treasure.id.assetName)
                    .resizable()
                    .scaledToFit()
                    .frame(width: 140, height: 140)
                    .padding(16)
                    .background(RoomTheme.rewardPaper, in: RoundedRectangle(cornerRadius: 24, style: .continuous))

                Text(GameStrings.treasureName(treasure.id))
                    .font(RoomTheme.font(21, weight: .heavy, relativeTo: .title3))
                    .foregroundStyle(RoomTheme.ink)

                HStack(spacing: 6) {
                    if let season = treasure.season {
                        Text(GameStrings.format("diary.treasureSeasonHint", GameStrings.seasonName(season), GameStrings.seasonMonths(season)))
                            .font(RoomTheme.font(12, weight: .black, relativeTo: .caption1))
                            .foregroundStyle(RoomTheme.rareBadgeInk)
                            .padding(.horizontal, 10)
                            .padding(.vertical, 4)
                            .background(RoomTheme.rareBadgeFill, in: Capsule())
                    }
                    Text(GameStrings.format("outing.arrivalRepeat", count))
                        .font(RoomTheme.font(12, weight: .black, relativeTo: .caption1))
                        .foregroundStyle(RoomTheme.coralDeep)
                        .padding(.horizontal, 10)
                        .padding(.vertical, 4)
                        .background(RoomTheme.paleCoral, in: Capsule())
                }

                Text(GameStrings.treasureFirst(treasure.id))
                    .font(RoomTheme.font(14.5, weight: .medium, relativeTo: .body))
                    .foregroundStyle(RoomTheme.secondary)
                    .multilineTextAlignment(.center)
                    .padding(.horizontal, 12)

                Spacer()
            }
            .padding(24)
            .frame(maxWidth: .infinity)
            .background(RoomTheme.cream.ignoresSafeArea())
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button(GameStrings.text("common.close")) { dismiss() }
                        .fontWeight(.bold)
                        .foregroundStyle(RoomTheme.coralDeep)
                }
            }
        }
        .presentationDetents([.medium])
    }
}
