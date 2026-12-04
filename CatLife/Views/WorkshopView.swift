import SwiftUI
import CatGameCore

struct WorkshopView: View {
    @Bindable var store: DiaryAppStore
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var selectedCell: Int?
    @State private var sellArmedCell: Int?
    @State private var dragFromCell: Int?
    @State private var dragHoverCell: Int?
    @State private var dragTranslation: CGSize = .zero
    @State private var cellFrames: [Int: CGRect] = [:]
    @State private var lastTouchAt = Date()
    @State private var hintPair: (Int, Int)?
    @State private var hintPulse = false
    @State private var suppressedLongPressOrderID: String?
    @State private var suppressedLongPressAt: Date = .distantPast

    private let cols = DiaryBalance.default.board.cols
    private let rows = DiaryBalance.default.board.rows

    private var isTutorial: Bool { store.state.tutorialActive }
    private var tutorialStep: TutorialStep { store.state.tutorialStep }

    var body: some View {
        GeometryReader { geo in
            let safeTop = geo.safeAreaInsets.top
            let safeBottom = geo.safeAreaInsets.bottom
            let fullSize = CGSize(width: geo.size.width, height: geo.size.height + safeTop + safeBottom)
            let frame = SceneCanvasLayout.workshopFrame(
                in: fullSize,
                safeTop: safeTop,
                safeBottom: safeBottom,
                headerHeight: layoutHeaderHeight
            )
            let matRect = SceneCanvasLayout.subrect(
                of: frame,
                left: SceneCanvasLayout.workshopMat.left,
                top: SceneCanvasLayout.workshopMat.top,
                right: SceneCanvasLayout.workshopMat.right,
                bottom: SceneCanvasLayout.workshopMat.bottom
            )
            let hudWidth = min(geo.size.width - 24, max(420, frame.width - 16))
            let dockWidth = min(geo.size.width - 20, max(424, frame.width - 10))

            ZStack(alignment: .topLeading) {
                // Edge fill for wide iPads or short screens
                RoomTheme.edgeBackdrop(for: store.sceneLight).ignoresSafeArea()

                // Unobstructed full-clarity hand-painted workbench artwork
                Image(store.sceneLight.backgroundAssetName(base: "bg_workshop"))
                    .resizable()
                    .frame(width: frame.width, height: frame.height)
                    .position(x: frame.midX, y: frame.midY)
                    .ignoresSafeArea()
                    .onTapGesture {
                        guard selectedCell != nil else { return }
                        noteTouch()
                        selectedCell = nil
                        sellArmedCell = nil
                    }

                // Top Washi HUD Bar (Energy, Pending Queue, Coins)
                topHudBar
                    .frame(width: hudWidth)
                    .dynamicTypeSize(...DynamicTypeSize.xxxLarge)
                    .position(x: geo.size.width / 2, y: safeTop + 23)

                // Top Order & Inspector Band anchored directly beneath the HUD so the painted window & tools stay visible
                midHeaderStrip(width: hudWidth)
                    .dynamicTypeSize(...DynamicTypeSize.xxxLarge)
                    .position(
                        x: geo.size.width / 2,
                        y: safeTop + 48 + headerHeight / 2
                    )

                // Precision 6x7 Merge Board aligned INSIDE the painted cream mat
                mergeMatGrid(in: matRect)
                    .position(x: matRect.midX, y: matRect.midY)

                // Unified Bottom Crafted Cedar Dock (Diary + 4 Generators + Home)
                bottomCraftShelf(width: dockWidth)
                    .dynamicTypeSize(...DynamicTypeSize.xxxLarge)
                    .position(
                        x: geo.size.width / 2,
                        y: fullSize.height - max(8, safeBottom) - 39
                    )
            }
            .ignoresSafeArea()
        }
        .task {
            while !Task.isCancelled {
                try? await Task.sleep(for: .milliseconds(500))
                if dragFromCell == nil {
                    store.refreshDayIfNeeded()
                }
                if Date().timeIntervalSince(lastTouchAt) >= 2.5 && dragFromCell == nil {
                    let pair = DiaryBoard.findMergeablePair(store.state, excluding: store.reservedBoardCells)
                    if hintPair?.0 != pair?.0 || hintPair?.1 != pair?.1 { hintPair = pair }
                    if !reduceMotion {
                        withAnimation(.easeInOut(duration: 0.6)) { hintPulse.toggle() }
                    }
                } else if hintPair != nil {
                    hintPair = nil
                }
            }
        }
        .onChange(of: store.activeSheet == nil) { _, isDismissed in
            if isDismissed {
                suppressedLongPressOrderID = nil
            }
        }
    }

    // MARK: - Top Frosted HUD Bar

    private var topHudBar: some View {
        TimelineView(.periodic(from: .now, by: 1)) { _ in
            let energy = store.energyStatus
            HStack(spacing: 8) {
                // Energy washi pill
                HStack(spacing: 5) {
                    AssetOrSymbol(asset: "ui_energy", symbol: "bolt.fill", size: 19, tint: RoomTheme.coral)
                    Text("\(energy.current)/\(DiaryBalance.default.energy.max)")
                        .font(RoomTheme.font(14, weight: .heavy, relativeTo: .subheadline, maxScale: 1.2))
                        .monospacedDigit()
                        .foregroundStyle(RoomTheme.ink)
                    if energy.msToNext > 0 {
                        let secs = Int((energy.msToNext + 999) / 1000)
                        Text(String(format: "%d:%02d", secs / 60, secs % 60))
                            .font(RoomTheme.badgeFont)
                            .monospacedDigit()
                            .foregroundStyle(RoomTheme.secondary)
                            .padding(.leading, 1)
                    }
                }
                .padding(.horizontal, 12)
                .frame(minHeight: 40)
                .background(WarmGlassBackground(cornerRadius: 20))

                Spacer(minLength: 4)

                // Pending queue badge when overflow items exist
                if !store.state.board.pending.isEmpty {
                    Button {
                        noteTouch()
                        store.claimPending()
                    } label: {
                        HStack(spacing: 4) {
                            AssetOrSymbol(asset: "ui_pending", symbol: "tray.and.arrow.down.fill", size: 18, tint: RoomTheme.coral)
                            Text(GameStrings.format("workshop.pendingFormat", store.state.board.pending.count))
                                .font(RoomTheme.font(12, weight: .heavy, relativeTo: .caption1, maxScale: 1.2))
                                .foregroundStyle(RoomTheme.coralDeep)
                        }
                        .padding(.horizontal, 11)
                        .frame(minHeight: 40)
                        .background(RoomTheme.rewardPaper, in: Capsule())
                        .overlay(Capsule().stroke(RoomTheme.coral, lineWidth: 1.4))
                        .shadow(color: .black.opacity(0.12), radius: 4, y: 2)
                        .frame(minHeight: 44)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(CraftIconBadgeButtonStyle())
                }

                // Coins washi pill
                HStack(spacing: 5) {
                    AssetOrSymbol(asset: "ui_coin", symbol: "dollarsign.circle.fill", size: 19, tint: RoomTheme.gold)
                    Text("\(store.state.coins)")
                        .font(RoomTheme.font(14, weight: .heavy, relativeTo: .subheadline, maxScale: 1.2))
                        .monospacedDigit()
                        .foregroundStyle(RoomTheme.ink)
                }
                .padding(.horizontal, 12)
                .frame(minHeight: 40)
                .background(WarmGlassBackground(cornerRadius: 20))
            }
        }
    }

    // MARK: - Mid Header Strip (Weekend strip + Orders <-> Selected Item Inspector)

    /// Layout of the band above the mat: optional weekend/festival strips + main row
    /// (64pt for order receipts / tutorial hint, or 96pt for the 2-row selected-item inspector).
    static let headerRowHeight: CGFloat = 64
    static let inspectorRowHeight: CGFloat = 96
    static let weekendStripHeight: CGFloat = 32
    static let headerGap: CGFloat = 6

    private var showsWeekendStrip: Bool { !isTutorial && store.displayedWeekendOrder != nil }
    private var showsFestivalStrip: Bool { !isTutorial && store.displayedFestivalOrder != nil }
    private var hasSelectedItem: Bool {
        guard let idx = selectedCell else { return false }
        return store.state.board.cells[idx] != nil
    }
    private var activeMainRowHeight: CGFloat {
        hasSelectedItem ? Self.inspectorRowHeight : Self.headerRowHeight
    }

    private var headerHeight: CGFloat {
        activeMainRowHeight
            + (showsWeekendStrip ? Self.weekendStripHeight + Self.headerGap : 0)
            + (showsFestivalStrip ? Self.weekendStripHeight + Self.headerGap : 0)
    }

    /// Scene & merge-mat framing always reserves `inspectorRowHeight` so selecting, deselecting,
    /// or dragging an item never shifts `matRect` or board cell coordinates mid-gesture.
    private var layoutHeaderHeight: CGFloat {
        Self.inspectorRowHeight
            + (showsWeekendStrip ? Self.weekendStripHeight + Self.headerGap : 0)
            + (showsFestivalStrip ? Self.weekendStripHeight + Self.headerGap : 0)
    }

    @ViewBuilder
    private func midHeaderStrip(width: CGFloat) -> some View {
        VStack(spacing: Self.headerGap) {
            if showsFestivalStrip, let festOrder = store.displayedFestivalOrder {
                festivalOrderStrip(festOrder)
                    .frame(height: Self.weekendStripHeight)
            }
            if showsWeekendStrip, let weekend = store.displayedWeekendOrder {
                weekendStrip(weekend)
                    .frame(height: Self.weekendStripHeight)
            }
            Group {
                if let idx = selectedCell, let item = store.state.board.cells[idx] {
                    selectedItemInspector(index: idx, item: item)
                } else if isTutorial {
                    tutorialStrip
                } else {
                    pinnedOrdersRow
                }
            }
            .frame(height: activeMainRowHeight)
        }
        .frame(width: width, height: headerHeight)
    }

    static func workshopTutorialMessageKey(for step: TutorialStep) -> String {
        switch step {
        case .meet, .play, .finish:
            return "tutorial.goHome"
        case .gather, .merge, .bringHome, .done:
            return "tutorial.\(step.rawValue)"
        }
    }

    private var tutorialStrip: some View {
        HStack(spacing: 10) {
            Image(systemName: "sparkles")
                .font(.system(size: 15, weight: .bold))
                .foregroundStyle(.white)
                .frame(width: 30, height: 30)
                .background(RoomTheme.coral, in: Circle())
            Text(GameStrings.text(Self.workshopTutorialMessageKey(for: tutorialStep)))
                .font(RoomTheme.font(13.5, weight: .heavy, relativeTo: .footnote))
                .foregroundStyle(RoomTheme.ink)
                .fixedSize(horizontal: false, vertical: true)
                .minimumScaleFactor(0.8)
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 14)
        .frame(maxHeight: .infinity)
        .background(WarmGlassBackground(cornerRadius: 18, tintOpacity: 0.94))
        .overlay(RoundedRectangle(cornerRadius: 18).stroke(RoomTheme.coral.opacity(0.65), lineWidth: 1.5))
    }

    /// Three equal receipts; never scrolls or clips (the weekend commission has its own strip above).
    private var pinnedOrdersRow: some View {
        HStack(spacing: 7) {
            ForEach(store.state.orders.active) { order in
                orderCardView(order)
                    .frame(maxWidth: .infinity)
            }
        }
    }

    private func performOrderTap(_ order: CustomerOrder, status: OrderCardStatus) {
        if suppressedLongPressOrderID == order.id,
           Date().timeIntervalSince(suppressedLongPressAt) < 1.2 {
            suppressedLongPressOrderID = nil
            return
        }
        noteTouch()
        switch status {
        case .saving:
            break
        case .retrySave:
            store.retrySaveNow()
        case .deliverable:
            store.deliverOrder(order.id)
        case .incomplete:
            store.activeSheet = .orderDetail(order)
        }
    }

    private func triggerOrderLongPress(_ order: CustomerOrder, status: OrderCardStatus) {
        guard status == .deliverable else { return }
        suppressedLongPressOrderID = order.id
        suppressedLongPressAt = Date()
        noteTouch()
        store.activeSheet = .orderDetail(order)
    }

    private func orderStatusPill(_ status: OrderCardStatus, wage: Int, readyColor: Color) -> some View {
        Group {
            switch status {
            case .saving:
                Text(GameStrings.text("common.saving"))
                    .foregroundStyle(RoomTheme.ink)
                    .padding(.horizontal, 7)
                    .padding(.vertical, 2)
                    .background(RoomTheme.track, in: Capsule())
                    .overlay(Capsule().stroke(RoomTheme.wood.opacity(0.7), lineWidth: 0.9))
            case .retrySave:
                Text(GameStrings.text("save.retry"))
                    .foregroundStyle(.white)
                    .padding(.horizontal, 7)
                    .padding(.vertical, 2)
                    .background(RoomTheme.coral, in: Capsule())
            case .deliverable:
                Text(GameStrings.text("order.deliver"))
                    .foregroundStyle(.white)
                    .padding(.horizontal, 8)
                    .padding(.vertical, 2)
                    .background(readyColor, in: Capsule())
            case .incomplete:
                HStack(spacing: 2) {
                    AssetOrSymbol(asset: "ui_coin", symbol: "dollarsign.circle.fill", size: 12, tint: RoomTheme.gold)
                    Text("\(wage)")
                        .monospacedDigit()
                        .foregroundStyle(RoomTheme.ink)
                }
            }
        }
        .font(RoomTheme.badgeFont)
        .lineLimit(1)
        .minimumScaleFactor(0.75)
    }

    private func orderItems(_ order: CustomerOrder, maxSide: CGFloat) -> some View {
        let checks = store.unreservedOrderItemMatches(for: order)
        return HStack(spacing: 3) {
            ForEach(Array(order.items.enumerated()), id: \.offset) { idx, item in
                Image(item.assetName)
                    .resizable()
                    .scaledToFit()
                    .frame(maxWidth: maxSide, maxHeight: maxSide)
                    .overlay(alignment: .bottomTrailing) {
                        if idx < checks.count && checks[idx] {
                            Image(systemName: "checkmark.circle.fill")
                                .font(.system(size: 11))
                                .foregroundStyle(RoomTheme.mint)
                                .background(Circle().fill(.white).padding(1))
                        }
                    }
            }
        }
    }

    private func orderCardView(_ order: CustomerOrder) -> some View {
        let status = store.orderCardStatus(for: order)
        let active = status != .incomplete
        return Button {
            performOrderTap(order, status: status)
        } label: {
            VStack(spacing: 3) {
                orderItems(order, maxSide: 28)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                HStack(spacing: 4) {
                    Image(order.customer.avatarAssetName)
                        .resizable()
                        .scaledToFit()
                        .frame(width: 18, height: 18)
                        .clipShape(Circle())
                        .overlay(Circle().stroke(RoomTheme.wood, lineWidth: 0.8))
                    Spacer(minLength: 0)
                    orderStatusPill(status, wage: order.wage, readyColor: RoomTheme.mint)
                }
            }
            .padding(.horizontal, 7)
            .padding(.top, 7)
            .padding(.bottom, 5)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .fill(active ? RoomTheme.paleMint : RoomTheme.paper)
                    .shadow(color: .black.opacity(0.12), radius: 5, y: 2)
            )
            .overlay(
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .stroke(
                        status == .retrySave ? RoomTheme.coral : (active ? RoomTheme.mint : RoomTheme.wood.opacity(0.85)),
                        lineWidth: active ? 1.8 : 1.1
                    )
            )
        }
        .buttonStyle(CraftIconBadgeButtonStyle())
        .simultaneousGesture(
            LongPressGesture(minimumDuration: 0.45)
                .onEnded { _ in
                    triggerOrderLongPress(order, status: status)
                },
            isEnabled: status == .deliverable
        )
        .disabled(status == .saving)
        .accessibilityLabel(Self.orderAccessibilityLabel(for: order, status: status, isWeekend: false))
        .accessibilityHint(Self.orderAccessibilityHint(for: status))
    }

    /// Weekend neighborhood commission: a warm gold strip above the receipts (WeChat `WEEKEND_STRIP`).
    private func weekendStrip(_ order: CustomerOrder) -> some View {
        let status = store.orderCardStatus(for: order)
        return Button {
            performOrderTap(order, status: status)
        } label: {
            HStack(spacing: 7) {
                Image(order.customer.avatarAssetName)
                    .resizable()
                    .scaledToFit()
                    .frame(width: 22, height: 22)
                    .clipShape(Circle())
                    .overlay(Circle().stroke(.white.opacity(0.85), lineWidth: 1))
                Text(GameStrings.text("weekend.badge"))
                    .font(RoomTheme.font(11.5, weight: .black, relativeTo: .caption2, maxScale: 1.2))
                    .foregroundStyle(RoomTheme.coralDeep)
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
                orderItems(order, maxSide: 22)
                Spacer(minLength: 2)
                orderStatusPill(status, wage: order.wage, readyColor: RoomTheme.coral)
            }
            .padding(.horizontal, 10)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(RoomTheme.rewardPaper, in: Capsule())
            .overlay(Capsule().stroke(status == .incomplete ? RoomTheme.gold : RoomTheme.coral, lineWidth: 1.6))
            .shadow(color: .black.opacity(0.12), radius: 4, y: 2)
        }
        .buttonStyle(CraftIconBadgeButtonStyle())
        .simultaneousGesture(
            LongPressGesture(minimumDuration: 0.45)
                .onEnded { _ in
                    triggerOrderLongPress(order, status: status)
                },
            isEnabled: status == .deliverable
        )
        .disabled(status == .saving)
        .accessibilityLabel(Self.orderAccessibilityLabel(for: order, status: status, isWeekend: true))
        .accessibilityHint(Self.orderAccessibilityHint(for: status))
        .accessibilityIdentifier("weekendOrderStrip")
    }

    /// Daily Christmas neighbor order strip (standard wage + 15 gingerbread, no wage ad).
    private func festivalOrderStrip(_ order: CustomerOrder) -> some View {
        let status = store.orderCardStatus(for: order)
        return Button {
            performOrderTap(order, status: status)
        } label: {
            HStack(spacing: 7) {
                Image("ui_event_christmas")
                    .resizable()
                    .scaledToFit()
                    .frame(width: 20, height: 20)
                Image(order.customer.avatarAssetName)
                    .resizable()
                    .scaledToFit()
                    .frame(width: 20, height: 20)
                    .clipShape(Circle())
                    .overlay(Circle().stroke(.white.opacity(0.85), lineWidth: 1))
                Text(GameStrings.text("festival.christmas.orderBadge"))
                    .font(RoomTheme.font(11.5, weight: .black, relativeTo: .caption2, maxScale: 1.2))
                    .foregroundStyle(RoomTheme.festiveBerryText)
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
                orderItems(order, maxSide: 22)
                Spacer(minLength: 2)
                orderStatusPill(status, wage: order.wage, readyColor: RoomTheme.festivePine)
            }
            .padding(.horizontal, 10)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(RoomTheme.festivePaper, in: Capsule())
            .overlay(Capsule().stroke(status == .incomplete ? RoomTheme.festivePine : RoomTheme.festiveBerry, lineWidth: 1.6))
            .shadow(color: .black.opacity(0.12), radius: 4, y: 2)
        }
        .buttonStyle(CraftIconBadgeButtonStyle())
        .simultaneousGesture(
            LongPressGesture(minimumDuration: 0.45)
                .onEnded { _ in
                    triggerOrderLongPress(order, status: status)
                },
            isEnabled: status == .deliverable
        )
        .disabled(status == .saving)
        .accessibilityLabel(Self.orderAccessibilityLabel(for: order, status: status, isWeekend: false, isFestival: true))
        .accessibilityHint(Self.orderAccessibilityHint(for: status))
        .accessibilityIdentifier("festivalOrderStrip")
    }

    static func orderAccessibilityLabel(
        for order: CustomerOrder,
        status: OrderCardStatus,
        isWeekend: Bool,
        isFestival: Bool = false
    ) -> String {
        let itemSeparator = GameLocalization.shared.language == .english ? ", " : "、"
        let statusKey: String = switch status {
        case .deliverable: "order.a11y.status.deliverable"
        case .incomplete: "order.a11y.status.incomplete"
        case .saving: "order.a11y.status.saving"
        case .retrySave: "order.a11y.status.retrySave"
        }
        var parts: [String] = []
        if isFestival {
            parts.append(GameStrings.text("festival.christmas.orderBadge"))
        } else if isWeekend {
            parts.append(GameStrings.text("weekend.badge"))
        }
        parts.append(GameStrings.customerName(order.customer))
        parts.append(order.items.map { GameStrings.itemName($0) }.joined(separator: itemSeparator))
        parts.append(GameStrings.format("common.coinsFormat", order.wage))
        parts.append(GameStrings.text(statusKey))
        return parts.joined(separator: " · ")
    }

    static func orderAccessibilityHint(for status: OrderCardStatus) -> String {
        switch status {
        case .deliverable: GameStrings.text("order.a11y.hint.deliverable")
        case .incomplete: GameStrings.text("order.a11y.hint.incomplete")
        case .saving: GameStrings.text("order.a11y.hint.saving")
        case .retrySave: GameStrings.text("order.a11y.hint.retrySave")
        }
    }

    static func boardCellAccessibilityLabel(
        row: Int,
        col: Int,
        item: MergeItem?,
        isTarget: Bool,
        isSelected: Bool
    ) -> String {
        guard let item else {
            return GameStrings.format("workshop.cellEmpty", row + 1, col + 1)
        }
        var parts = [
            GameStrings.format("workshop.cellOccupied", row + 1, col + 1, GameStrings.itemName(item), item.level)
        ]
        if isTarget {
            parts.append(GameStrings.text("workshop.cellTargetTag"))
        }
        if isSelected {
            parts.append(GameStrings.text("workshop.cellSelectedTag"))
        }
        return parts.joined(separator: " · ")
    }

    private func inspectorActionPill(
        title: String,
        fill: Color,
        foreground: Color = .white,
        shadowColor: Color? = nil,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            Text(title)
                .font(RoomTheme.font(12, weight: .heavy, relativeTo: .caption1))
                .foregroundStyle(foreground)
                .lineLimit(1)
                .minimumScaleFactor(0.75)
                .padding(.horizontal, 10)
                .frame(maxWidth: .infinity, minHeight: 34)
                .background {
                    Capsule()
                        .fill(fill)
                        .shadow(color: (shadowColor ?? .clear).opacity(shadowColor == nil ? 0 : 0.32), radius: 4, y: 2)
                }
                .frame(minHeight: 44)
                .contentShape(Rectangle())
        }
        .buttonStyle(CraftIconBadgeButtonStyle())
    }

    private func selectedItemInspector(index: Int, item: MergeItem) -> some View {
        VStack(spacing: 2) {
            HStack(spacing: 8) {
                Image(item.assetName)
                    .resizable()
                    .scaledToFit()
                    .frame(width: 34, height: 34)
                    .padding(3)
                    .background(RoomTheme.recessedLinen, in: RoundedRectangle(cornerRadius: 10, style: .continuous))

                VStack(alignment: .leading, spacing: 1) {
                    HStack(spacing: 5) {
                        Text(GameStrings.itemName(item))
                            .font(RoomTheme.font(14.5, weight: .heavy, relativeTo: .subheadline))
                            .foregroundStyle(RoomTheme.ink)
                            .lineLimit(1)
                            .minimumScaleFactor(0.8)
                        Text(GameStrings.format("common.lvFormat", item.level))
                            .font(RoomTheme.badgeFont)
                            .foregroundStyle(.white)
                            .lineLimit(1)
                            .fixedSize(horizontal: true, vertical: false)
                            .padding(.horizontal, 6)
                            .padding(.vertical, 1.5)
                            .background(item.isUsableAtHome ? RoomTheme.coral : RoomTheme.matInk, in: Capsule())
                    }
                    if isTodayWish(item) {
                        Text(GameStrings.text("wish.itemTag"))
                            .font(RoomTheme.badgeFont)
                            .foregroundStyle(RoomTheme.coralDeep)
                            .lineLimit(1)
                    } else {
                        Text(GameStrings.chainName(item.chain))
                            .font(RoomTheme.badgeFont)
                            .foregroundStyle(RoomTheme.secondary)
                            .lineLimit(1)
                    }
                }

                Spacer(minLength: 4)

                Button {
                    selectedCell = nil
                    sellArmedCell = nil
                } label: {
                    Image(systemName: "xmark.circle.fill")
                        .font(.system(size: 19))
                        .foregroundStyle(RoomTheme.secondary)
                        .frame(width: 44, height: 44)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(GameStrings.text("common.close"))
                .accessibilityIdentifier("workshopInspectorCloseButton")
            }
            .padding(.leading, 10)
            .padding(.trailing, 2)

            HStack(spacing: 6) {
                if store.isCellReserved(index) {
                    if store.isSaving {
                        Text(GameStrings.text("common.saving"))
                            .font(RoomTheme.font(12, weight: .heavy, relativeTo: .caption1))
                            .foregroundStyle(RoomTheme.ink)
                            .lineLimit(1)
                            .frame(maxWidth: .infinity, minHeight: 34)
                            .background(RoomTheme.track, in: Capsule())
                            .overlay(Capsule().stroke(RoomTheme.wood.opacity(0.65), lineWidth: 1))
                            .frame(minHeight: 44)
                    } else {
                        inspectorActionPill(
                            title: GameStrings.text("save.retry"),
                            fill: RoomTheme.coral,
                            shadowColor: RoomTheme.coralShadow
                        ) {
                            noteTouch()
                            store.retrySaveNow()
                        }
                    }
                } else {
                    if !isTutorial, let readyOrder = store.deliverableOrder(usingItem: item) {
                        inspectorActionPill(
                            title: GameStrings.text("order.deliver"),
                            fill: RoomTheme.mint,
                            shadowColor: RoomTheme.mintShadow
                        ) {
                            noteTouch()
                            store.deliverOrder(readyOrder.id)
                            selectedCell = nil
                            sellArmedCell = nil
                        }
                        .accessibilityIdentifier("workshopQuickDeliverButton")
                    }

                    if item.isUsableAtHome {
                        inspectorActionPill(
                            title: GameStrings.text("workshop.bringHome"),
                            fill: RoomTheme.coral,
                            shadowColor: RoomTheme.coralShadow
                        ) {
                            noteTouch()
                            store.bringHome(cellIndex: index)
                            selectedCell = nil
                        }
                        .accessibilityIdentifier("workshopBringHomeButton")
                    }

                    if !isTutorial {
                        let price = DiaryBoard.sellPrice(of: item)
                        let armed = sellArmedCell == index
                        inspectorActionPill(
                            title: armed
                                ? GameStrings.format("workshop.sellConfirm", price)
                                : GameStrings.text("workshop.sell"),
                            fill: armed ? RoomTheme.coral : RoomTheme.chipBg,
                            foreground: armed ? .white : RoomTheme.ink,
                            shadowColor: armed ? RoomTheme.coralShadow : nil
                        ) {
                            noteTouch()
                            if armed {
                                store.sellItem(at: index)
                                selectedCell = nil
                                sellArmedCell = nil
                            } else {
                                sellArmedCell = index
                            }
                        }
                        .accessibilityIdentifier("workshopSellButton")
                    }
                }
            }
            .padding(.horizontal, 10)
        }
        .padding(.vertical, 3)
        .frame(maxHeight: .infinity)
        .background(WarmGlassBackground(cornerRadius: 18))
    }

    private func isTodayWish(_ item: MergeItem) -> Bool {
        guard let wish = store.state.home.wish, !wish.completed else { return false }
        switch wish.goal {
        case .play(let target), .feed(let target): return target == item
        case .pet: return false
        }
    }

    // MARK: - Precision 6x7 Merge Board Inside Painted Mat

    private func mergeMatGrid(in matRect: CGRect) -> some View {
        let inset: CGFloat = 6
        let spacing: CGFloat = 3
        let innerW = matRect.width - inset * 2
        let innerH = matRect.height - inset * 2
        let cellW = floor((innerW - spacing * CGFloat(cols - 1)) / CGFloat(cols))
        let cellH = floor((innerH - spacing * CGFloat(rows - 1)) / CGFloat(rows))
        let tile = max(30, min(cellW, cellH))

        return VStack(spacing: spacing) {
            ForEach(0..<rows, id: \.self) { row in
                HStack(spacing: spacing) {
                    ForEach(0..<cols, id: \.self) { col in
                        let idx = row * cols + col
                        boardTile(index: idx, row: row, col: col, size: tile)
                    }
                }
            }
        }
        .frame(width: matRect.width, height: matRect.height)
        .coordinateSpace(name: "mergeBoard")
        .onPreferenceChange(CellFramePreferenceKey.self) { frames in
            cellFrames = frames
        }
    }

    private func boardTile(index: Int, row: Int, col: Int, size: CGFloat) -> some View {
        let item = store.state.board.cells[index]
        let isSelected = selectedCell == index
        let isDragging = dragFromCell == index
        let isHoverTarget = dragHoverCell == index && dragFromCell != nil && dragFromCell != index
        let canMergeOnHover: Bool = {
            guard isHoverTarget, let from = dragFromCell,
                  let a = store.state.board.cells[from], let b = item else { return false }
            return a == b && a.nextLevel != nil
        }()
        let isHint = hintPair?.0 == index || hintPair?.1 == index
        let isLucky = store.luckyCells.contains(index)
        let isRecentMerge = store.recentMergedCell == index
        let isPinnedTarget = item != nil && store.state.target?.item == item
        let isOrderNeeded = item.map { store.isItemNeededForOrders($0, cellIndex: index) } ?? false
        let checkered = (row + col).isMultiple(of: 2)

        return ZStack {
            RoundedRectangle(cornerRadius: 9, style: .continuous)
                .fill(
                    canMergeOnHover
                        ? RoomTheme.matMergeFill
                        : (isSelected ? RoomTheme.matSelectedFill : (checkered ? RoomTheme.matTileLight : RoomTheme.matTileAlt))
                )
                .overlay(
                    RoundedRectangle(cornerRadius: 9, style: .continuous)
                        .strokeBorder(
                            canMergeOnHover
                                ? RoomTheme.mint
                                : (isSelected ? RoomTheme.coral : (isPinnedTarget ? RoomTheme.mint : (isHint ? RoomTheme.gold : RoomTheme.matLine.opacity(0.38)))),
                            lineWidth: (canMergeOnHover || isSelected || isPinnedTarget || isHint) ? 2 : 0.8
                        )
                )

            // Golden sparkle burst ring right after a merge
            if isRecentMerge && !reduceMotion {
                Circle()
                    .stroke(RoomTheme.gold.opacity(0.85), lineWidth: 2.5)
                    .frame(width: size * 0.92, height: size * 0.92)
                    .transition(.scale(scale: 0.4).combined(with: .opacity))
            }

            if let item {
                Image(item.assetName)
                    .resizable()
                    .scaledToFit()
                    .padding(3.5)
                    .shadow(
                        color: RoomTheme.matInk.opacity(isDragging ? 0.28 : 0.14),
                        radius: isDragging ? 7 : 2,
                        y: isDragging ? 6 : 1.5
                    )
                    .scaleEffect(isDragging ? 1.16 : (isRecentMerge ? 1.15 : (isHint && hintPulse ? 1.08 : 1.0)))
                    .animation(.spring(response: 0.24, dampingFraction: 0.56), value: isRecentMerge)
                    .animation(.spring(response: 0.2, dampingFraction: 0.7), value: isDragging)
                    .offset(isDragging ? dragTranslation : .zero)
                    .zIndex(isDragging ? 80 : 1)

                // Crisp 11pt level indicator
                if !isDragging {
                    Text("\(item.level)")
                        .font(.system(size: 11, weight: .black, design: .rounded))
                        .foregroundStyle(.white)
                        .frame(minWidth: 16, minHeight: 16)
                        .background(item.isUsableAtHome ? RoomTheme.coral : RoomTheme.matInk.opacity(0.88), in: Circle())
                        .overlay(Circle().stroke(.white.opacity(0.85), lineWidth: 0.9))
                        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomTrailing)
                        .padding(1.5)
                        .allowsHitTesting(false)
                }

                if isLucky {
                    Text(GameStrings.text("workshop.lucky"))
                        .font(.system(size: 11, weight: .black, design: .rounded))
                        .foregroundStyle(RoomTheme.rareBadgeInk)
                        .padding(.horizontal, 6)
                        .padding(.vertical, 2)
                        .background(RoomTheme.rareBadgeFill, in: Capsule())
                        .shadow(color: .black.opacity(0.18), radius: 2, y: 1)
                        .offset(y: -size * 0.46)
                        .transition(.scale.combined(with: .opacity))
                }
            }
        }
        .frame(width: size, height: size)
        .background(
            GeometryReader { proxy in
                Color.clear.preference(
                    key: CellFramePreferenceKey.self,
                    value: [index: proxy.frame(in: .named("mergeBoard"))]
                )
            }
        )
        .contentShape(Rectangle())
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(
            Self.boardCellAccessibilityLabel(
                row: row,
                col: col,
                item: item,
                isTarget: isOrderNeeded,
                isSelected: isSelected
            )
        )
        .accessibilityHint(item != nil ? GameStrings.text("workshop.cellMergeHint") : "")
        .accessibilityAddTraits(isSelected ? [.isButton, .isSelected] : .isButton)
        .accessibilityIdentifier("boardCell_\(index)")
        .onTapGesture { handleCellTap(index) }
        .highPriorityGesture(
            DragGesture(minimumDistance: 6, coordinateSpace: .named("mergeBoard"))
                .onChanged { value in
                    guard store.state.board.cells[index] != nil, !store.isCellReserved(index) else { return }
                    noteTouch()
                    dragFromCell = index
                    selectedCell = nil
                    sellArmedCell = nil
                    dragTranslation = value.translation
                    dragHoverCell = cellFrames.first(where: { $0.value.contains(value.location) })?.key
                }
                .onEnded { value in
                    defer {
                        dragFromCell = nil
                        dragHoverCell = nil
                        dragTranslation = .zero
                    }
                    guard store.state.board.cells[index] != nil, !store.isCellReserved(index) else { return }
                    if let targetIdx = cellFrames.first(where: { $0.value.contains(value.location) })?.key,
                       targetIdx != index {
                        let result = store.moveItem(from: index, to: targetIdx)
                        if result != .invalid {
                            selectedCell = nil
                            sellArmedCell = nil
                        }
                    }
                }
        )
        .zIndex(isDragging ? 100 : 0)
    }

    private func handleCellTap(_ index: Int) {
        noteTouch()
        if let selected = selectedCell, selected != index,
           store.state.board.cells[selected] != nil,
           !store.isCellReserved(selected),
           !store.isCellReserved(index) {
            let a = store.state.board.cells[selected]
            let b = store.state.board.cells[index]
            if b == nil || (a == b && a?.nextLevel != nil) {
                let res = store.moveItem(from: selected, to: index)
                if res != .invalid {
                    selectedCell = nil
                    sellArmedCell = nil
                    return
                }
            }
        }
        if store.state.board.cells[index] != nil {
            selectedCell = (selectedCell == index) ? nil : index
        } else {
            selectedCell = nil
        }
        sellArmedCell = nil
    }

    // MARK: - Unified Bottom Crafted Cedar Dock (Diary + 4 Generators + Home)

    private func shelfSlot<Icon: View>(
        label: String,
        labelColor: Color,
        wellFill: Color = RoomTheme.paper,
        ringColor: Color,
        ringWidth: CGFloat = 1.3,
        diameter: CGFloat = 44,
        @ViewBuilder icon: () -> Icon
    ) -> some View {
        VStack(spacing: 2) {
            ZStack {
                Circle()
                    .fill(wellFill)
                    .overlay(Circle().stroke(ringColor, lineWidth: ringWidth))
                    .shadow(color: .black.opacity(0.08), radius: 3, y: 1.5)
                icon()
            }
            .frame(width: diameter, height: diameter)
            Text(label)
                .font(RoomTheme.badgeFont)
                .foregroundStyle(labelColor)
                .lineLimit(1)
                .minimumScaleFactor(0.75)
        }
        .frame(maxWidth: .infinity, minHeight: 62)
        .contentShape(Rectangle())
    }

    private func bottomCraftShelf(width: CGFloat) -> some View {
        let slotDiameter: CGFloat = width < 360 ? 40 : 44
        let iconSide: CGFloat = slotDiameter - 6
        let navSide: CGFloat = slotDiameter * 0.64
        return HStack(spacing: 2) {
            if !isTutorial {
                Button {
                    noteTouch()
                    store.activeSheet = .diary
                } label: {
                    shelfSlot(
                        label: GameStrings.text("home.diary"),
                        labelColor: RoomTheme.ink,
                        ringColor: RoomTheme.wood.opacity(0.85),
                        diameter: slotDiameter
                    ) {
                        AssetOrSymbol(asset: "ui_diary", symbol: "book.closed.fill", size: navSide, tint: RoomTheme.ink)
                    }
                }
                .buttonStyle(CraftIconBadgeButtonStyle())
                .accessibilityLabel(GameStrings.text("home.diary"))
            }

            ForEach(MergeChain.allCases, id: \.self) { chain in
                let unlocked = DiaryProgression.chainUnlocked(store.state, chain: chain)
                let unlockLv = DiaryProgression.unlockLevel(for: .chain(chain))
                let tutorialFocus = tutorialStep == .gather && chain == .cloth

                Button {
                    noteTouch()
                    selectedCell = nil
                    sellArmedCell = nil
                    store.tapGenerator(chain)
                } label: {
                    shelfSlot(
                        label: unlocked ? GameStrings.generatorName(chain) : GameStrings.format("common.lvFormat", unlockLv),
                        labelColor: unlocked ? RoomTheme.ink : RoomTheme.secondary,
                        wellFill: unlocked ? RoomTheme.paper : RoomTheme.recessedLinen,
                        ringColor: tutorialFocus ? RoomTheme.gold : RoomTheme.wood.opacity(unlocked ? 0.9 : 0.55),
                        ringWidth: tutorialFocus ? 2.4 : 1.3,
                        diameter: slotDiameter
                    ) {
                        ZStack {
                            Image(chain.generatorAssetName)
                                .resizable()
                                .scaledToFit()
                                .frame(width: iconSide, height: iconSide)
                                .opacity(unlocked ? 1.0 : 0.36)
                            if !unlocked {
                                Image(systemName: "lock.fill")
                                    .font(.system(size: 12, weight: .bold))
                                    .foregroundStyle(RoomTheme.ink)
                                    .padding(4)
                                    .background(RoomTheme.paper, in: Circle())
                            }
                        }
                    }
                }
                .buttonStyle(CraftIconBadgeButtonStyle())
                .accessibilityLabel(unlocked ? GameStrings.generatorName(chain) : GameStrings.format("common.lvFormat", unlockLv))
                .accessibilityIdentifier("generator_\(chain.rawValue)")
            }

            Button {
                noteTouch()
                store.switchScreen(to: .home)
            } label: {
                shelfSlot(
                    label: GameStrings.text("workshop.home"),
                    labelColor: RoomTheme.coralDeep,
                    wellFill: RoomTheme.paleCoral,
                    ringColor: RoomTheme.coral,
                    ringWidth: 1.8,
                    diameter: slotDiameter
                ) {
                    AssetOrSymbol(asset: "ui_home", symbol: "house.fill", size: navSide, tint: RoomTheme.coralDeep)
                }
            }
            .buttonStyle(CraftIconBadgeButtonStyle())
            .accessibilityLabel(GameStrings.text("workshop.home"))
            .accessibilityIdentifier("workshopHomeButton")
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 6)
        .frame(width: width)
        .background(WarmGlassBackground(cornerRadius: RoomTheme.Radius.dock))
    }

    private func noteTouch() {
        lastTouchAt = Date()
        hintPair = nil
    }
}

private struct CellFramePreferenceKey: PreferenceKey {
    static let defaultValue: [Int: CGRect] = [:]
    static func reduce(value: inout [Int: CGRect], nextValue: () -> [Int: CGRect]) {
        value.merge(nextValue(), uniquingKeysWith: { _, new in new })
    }
}
