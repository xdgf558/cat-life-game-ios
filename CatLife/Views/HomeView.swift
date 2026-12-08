import SwiftUI
import CatGameCore

struct HomeView: View {
    @Bindable var store: DiaryAppStore
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var catPressed = false
    @State private var xueqiuPressed = false
    @State private var idleBreathe = false
    @State private var heartBursts: [FloatingHeart] = []
    @State private var suppressCatPillSwitchUntil: Date = .distantPast

    // Decorate mode transient UI state
    @State private var selectedFurnitureID: FurnitureID?
    @State private var draggingFurnitureID: FurnitureID?
    @State private var dragStartPos: (x: Double, bottom: Double)?
    @State private var dragPreviewPos: (x: Double, bottom: Double)?
    @State private var resetArmedRoom: RoomID?
    @State private var decorateGroup: FurnitureGroup?
    @Namespace private var roomTabLens

    private var activeCatState: DiaryCatState {
        store.state.cats[store.effectiveSelectedCatID] ?? store.state.primaryCat
    }
    private var primaryStage: CatGrowthStage { CatGrowthStage.stage(forLevel: store.state.primaryCat.level) }
    private var tutorialStep: TutorialStep { store.state.tutorialStep }
    private var isTutorial: Bool { store.state.tutorialActive }

    private var roomFurniture: [PlacedFurniture] {
        RoomStageSkinMath.sortedRoomFurniture(store.state.home.layout, in: store.activeRoom)
    }

    var body: some View {
        GeometryReader { geo in
            let fullSize = CGSize(
                width: geo.size.width,
                height: geo.size.height + geo.safeAreaInsets.top + geo.safeAreaInsets.bottom
            )
            let frame = SceneCanvasLayout.sceneFrame(in: fullSize, maxCropTop: 0.16)

            ZStack {
                RoomTheme.edgeBackdrop(for: store.sceneLight).ignoresSafeArea()

                // Precision-framed hand-painted room canvas
                ZStack {
                    Image(store.sceneLight.backgroundAssetName(base: store.activeRoom.backgroundBaseKey))
                        .resizable()
                        .frame(width: frame.width, height: frame.height)
                        .position(x: frame.midX, y: frame.midY)

                    if store.activeRoom == .loft {
                        LoftRoomLayersView(
                            renovation: store.state.home.renovation,
                            light: store.sceneLight,
                            frame: frame,
                            flashSlot: store.activeRenovationFlashSlot
                        )
                    }

                    // Room Skin subtle color tint
                    if let tint = skinTintColor(store.state.home.activeSkin) {
                        tint
                            .frame(width: frame.width, height: frame.height)
                            .position(x: frame.midX, y: frame.midY)
                            .allowsHitTesting(false)
                    }

                    // Room Skin wall decoration (behind wall furniture)
                    if let decoAsset = store.state.home.activeSkin.decoAssetName {
                        let spot = skinDecoSpot(for: store.activeRoom)
                        let dw = frame.width * spot.w
                        Image(decoAsset)
                            .resizable()
                            .scaledToFit()
                            .frame(width: dw, height: dw)
                            .position(
                                x: frame.minX + frame.width * spot.x,
                                y: frame.minY + frame.height * spot.bottom - dw * 0.45
                            )
                            .allowsHitTesting(false)
                    }

                    // Subtle atmospheric vignette in night/rain + seasonal / Christmas window & balcony particles
                    let particleKind = SeasonParticleKind.resolve(
                        season: store.currentSeason,
                        light: store.sceneLight,
                        festivalActive: store.isFestivalActive
                    )
                    if store.sceneLight == .night {
                        RadialGradient(
                            colors: [.clear, Color.black.opacity(0.24)],
                            center: .center,
                            startRadius: frame.width * 0.28,
                            endRadius: frame.height * 0.62
                        )
                        .allowsHitTesting(false)
                    } else if store.sceneLight == .rain && particleKind != .snow && particleKind != .xmas && !reduceMotion {
                        RainShimmerOverlay()
                            .allowsHitTesting(false)
                    }

                    if !reduceMotion, let particleKind, SeasonParticlesOverlay.supports(room: store.activeRoom) {
                        SeasonParticlesOverlay(room: store.activeRoom, frame: frame, kind: particleKind)
                            .allowsHitTesting(false)
                    }

                    if !reduceMotion, store.activeRoom == .loft, store.loftComfort.score >= 55 {
                        LoftWarmMotesOverlay(frame: frame, isNight: store.sceneLight == .night)
                    }

                    // Decorate mode live bounds box while dragging
                    if store.isDecorating, let dragID = draggingFurnitureID {
                        let layer = DiaryCatalog.furnitureDef(dragID)?.layer ?? .floor
                        let b = DiaryLayout.bounds(for: store.activeRoom, layer: layer)
                        let bw = frame.width * (b.maxX - b.minX)
                        let bh = frame.height * (b.maxY - b.minY)
                        let cx = frame.minX + frame.width * ((b.minX + b.maxX) / 2.0)
                        let cy = frame.minY + frame.height * ((b.minY + b.maxY) / 2.0)
                        RoundedRectangle(cornerRadius: 12, style: .continuous)
                            .fill(Color.white.opacity(0.14))
                            .overlay(
                                RoundedRectangle(cornerRadius: 12, style: .continuous)
                                    .strokeBorder(Color.white.opacity(0.85), style: StrokeStyle(lineWidth: 2, dash: [6, 4]))
                            )
                            .frame(width: bw, height: bh)
                            .position(x: cx, y: cy)
                            .allowsHitTesting(false)
                    }

                    // Placed furniture (interactive when decorating)
                    ForEach(roomFurniture) { placed in
                        furnitureActor(placed, in: frame)
                    }

                    // Offline note pin on wall
                    if store.offlineNoteID != nil, !isTutorial, !store.isDecorating, store.activeRoom == .livingroom {
                        Button {
                            store.toggleOfflineNote()
                        } label: {
                            AssetOrSymbol(asset: "ui_note_pin", symbol: "note.text", size: 42, tint: RoomTheme.coral)
                                .shadow(color: RoomTheme.ink.opacity(0.25), radius: 5, y: 3)
                        }
                        .buttonStyle(CraftIconBadgeButtonStyle())
                        .position(
                            x: frame.minX + frame.width * 0.86,
                            y: frame.minY + frame.height * 0.35
                        )
                        .accessibilityLabel(GameStrings.text("home.offlineNoteTitle"))
                    }

                    // Entrance Door Basket (Lv.6+)
                    if !isTutorial, !store.isDecorating, store.activeRoom == .entrance, DiaryOuting.outingUnlocked(store.state) {
                        entranceBasketActor(in: frame)
                    }

                    // Stray Xueqiu at Entrance (Lv.7+, before adoption)
                    if !isTutorial, !store.isDecorating, store.activeRoom == .entrance, store.isStrayPresentAtEntrance {
                        strayActorView(in: frame)
                    }

                    // Resident cats (hidden while decorating)
                    // Use a freshly mounted unpaused TimelineView only while a walk or interaction animation is active
                    // so iOS never gets stuck on a paused CADisplayLink when switching rooms.
                    if !store.isDecorating {
                        if store.hasActiveCatAnimation && !reduceMotion && !store.isReduceMotionEnabled {
                            TimelineView(.animation) { context in
                                residentCatsLayer(in: frame, at: context.date)
                            }
                        } else {
                            residentCatsLayer(in: frame, at: Date())
                        }
                    }

                    // Decorate floating Flip / Store toolbar on selected furniture
                    if store.isDecorating,
                       draggingFurnitureID == nil,
                       let selID = selectedFurnitureID,
                       let placed = roomFurniture.first(where: { $0.id == selID }) {
                        decorateSelectionTools(for: placed, in: frame)
                    }
                }
                .contentShape(Rectangle())
                .onTapGesture {
                    if store.isDecorating {
                        selectedFurnitureID = nil
                    }
                }
                .ignoresSafeArea()

                // Refined Floating Chrome (respecting iPhone safe area)
                VStack(spacing: 10) {
                    if store.isDecorating {
                        decorateTopBar
                    } else {
                        topChrome

                        if isTutorial {
                            tutorialCoachPill
                        }

                        if store.showingOfflineNote, !isTutorial, let noteID = store.offlineNoteID {
                            offlineNoteCard(noteID)
                        }

                        if store.shouldShowFestivalIntro, let fp = store.festivalProgress {
                            festivalIntroBanner(fp.festival.def)
                        }

                        if let arrival = store.state.home.pendingArrival, !isTutorial {
                            pendingGiftBanner(arrival)
                        } else if store.isXiaojuOut, let outing = store.state.home.outing, !isTutorial {
                            xiaojuOutBanner(outing)
                        } else if !store.isXiaojuInActiveRoom,
                                  let awayText = store.xiaojuAwayNotice,
                                  let catRoom = store.xiaojuStayRoom,
                                  !isTutorial {
                            xiaojuAwayBanner(awayText, room: catRoom)
                        }
                    }

                    Spacer()

                    if !isTutorial && (store.unlockedRooms.count > 1 || (!store.isDecorating && !store.state.home.furnitureOwned.isEmpty)) {
                        roomRow
                    }

                    if store.isDecorating {
                        decorateStorageDock
                    } else {
                        floatingBottomDock
                    }
                }
                .frame(maxWidth: min(geo.size.width, max(430, frame.width + 28)))
                .padding(.horizontal, 14)
                .padding(.top, 6)
                .padding(.bottom, 8)
                .frame(maxWidth: .infinity)
                .dynamicTypeSize(...DynamicTypeSize.xxxLarge)
            }
        }
        .onChange(of: store.activeRoom) { _, _ in
            selectedFurnitureID = nil
            draggingFurnitureID = nil
            dragPreviewPos = nil
            resetArmedRoom = nil
        }
        .onChange(of: store.isDecorating) { _, active in
            if !active {
                selectedFurnitureID = nil
                draggingFurnitureID = nil
                dragPreviewPos = nil
                resetArmedRoom = nil
            }
        }
        .onAppear {
            store.setReduceMotion(reduceMotion)
            store.tickHomePresence()
            guard !reduceMotion else { return }
            withAnimation(.easeInOut(duration: 2.4).repeatForever(autoreverses: true)) {
                idleBreathe = true
            }
        }
        .onChange(of: reduceMotion) { _, enabled in
            store.setReduceMotion(enabled)
        }
        .task {
            while !Task.isCancelled {
                do {
                    try await Task.sleep(for: .seconds(15))
                } catch {
                    break
                }
                store.tickHomePresence()
            }
        }
    }

    // MARK: - Room Skin Helpers

    private func skinTintColor(_ skin: RoomSkinID) -> Color? {
        RoomStageSkinMath.tintColor(skin)
    }

    private func skinDecoSpot(for room: RoomID) -> (x: Double, bottom: Double, w: Double) {
        RoomStageSkinMath.decoSpot(for: room)
    }

    // MARK: - Furniture Actor & Decorate Gestures

    private func furnitureSize(_ id: FurnitureID, frameWidth: CGFloat) -> CGFloat {
        RoomStageSkinMath.furnitureSize(id, frameWidth: frameWidth)
    }

    @ViewBuilder
    private func furnitureActor(_ placed: PlacedFurniture, in frame: CGRect) -> some View {
        let isDragging = draggingFurnitureID == placed.id
        let isSelected = store.isDecorating && selectedFurnitureID == placed.id
        let pos: (x: Double, bottom: Double) = isDragging ? (dragPreviewPos ?? (placed.x, placed.bottom)) : (placed.x, placed.bottom)
        let size = furnitureSize(placed.id, frameWidth: frame.width)
        let px = frame.minX + frame.width * pos.x
        let py = frame.minY + frame.height * pos.bottom - size * 0.42

        ZStack {
            if (DiaryCatalog.furnitureDef(placed.id)?.layer ?? .floor) == .floor {
                Ellipse()
                    .fill(RoomTheme.ink.opacity(isDragging ? 0.24 : 0.16))
                    .frame(width: size * 0.72, height: size * 0.16)
                    .blur(radius: 5)
                    .offset(y: size * 0.40)
            }
            Image(placed.id.assetName)
                .resizable()
                .scaledToFit()
                .frame(width: size, height: size)
                .scaleEffect(x: placed.flip ? -1 : 1, y: 1)
                .scaleEffect(isDragging ? 1.07 : 1.0)
                .overlay {
                    if isSelected {
                        RoundedRectangle(cornerRadius: 10, style: .continuous)
                            .strokeBorder(RoomTheme.coral, style: StrokeStyle(lineWidth: 2, dash: [6, 4]))
                            .padding(-4)
                    }
                }
        }
        .position(x: px, y: py)
        .allowsHitTesting(store.isDecorating)
        .gesture(
            DragGesture(minimumDistance: 0)
                .onChanged { value in
                    guard store.isDecorating else { return }
                    selectedFurnitureID = placed.id
                    if draggingFurnitureID != placed.id {
                        if hypot(value.translation.width, value.translation.height) > 5 {
                            draggingFurnitureID = placed.id
                            dragStartPos = (placed.x, placed.bottom)
                        }
                    }
                    if draggingFurnitureID == placed.id, let start = dragStartPos {
                        let rawX = start.x + Double(value.translation.width / max(1, frame.width))
                        let rawY = start.bottom + Double(value.translation.height / max(1, frame.height))
                        dragPreviewPos = DiaryLayout.clampPlacement(id: placed.id, room: store.activeRoom, x: rawX, bottom: rawY)
                    }
                }
                .onEnded { _ in
                    guard store.isDecorating else { return }
                    if draggingFurnitureID == placed.id, let preview = dragPreviewPos {
                        store.placeFurniture(placed.id, room: store.activeRoom, x: preview.x, bottom: preview.bottom, flip: placed.flip)
                    }
                    draggingFurnitureID = nil
                    dragStartPos = nil
                    dragPreviewPos = nil
                }
        )
    }

    private func decorateSelectionTools(for placed: PlacedFurniture, in frame: CGRect) -> some View {
        let size = furnitureSize(placed.id, frameWidth: frame.width)
        let px = min(frame.maxX - 96, max(frame.minX + 96, frame.minX + frame.width * placed.x))
        let py = max(frame.minY + 128, frame.minY + frame.height * placed.bottom - size * 0.96)
        return HStack(spacing: 8) {
            Button {
                store.toggleFurnitureFlip(placed.id)
            } label: {
                Label(GameStrings.text("decorate.flip"), systemImage: "arrow.left.and.right")
                    .font(RoomTheme.controlFont)
                    .foregroundStyle(RoomTheme.ink)
                    .padding(.horizontal, 13)
                    .frame(minHeight: 44)
                    .background(RoomTheme.paper, in: Capsule())
                    .overlay(Capsule().stroke(RoomTheme.wood, lineWidth: 1.2))
                    .shadow(color: .black.opacity(0.14), radius: 5, y: 2)
            }
            .buttonStyle(.plain)

            Button {
                store.storeFurniture(placed.id)
                selectedFurnitureID = nil
            } label: {
                Label(GameStrings.text("decorate.store"), systemImage: "archivebox.fill")
                    .font(RoomTheme.controlFont)
                    .foregroundStyle(.white)
                    .padding(.horizontal, 13)
                    .frame(minHeight: 44)
                    .background(RoomTheme.coral, in: Capsule())
                    .shadow(color: RoomTheme.coralShadow.opacity(0.35), radius: 5, y: 2)
            }
            .buttonStyle(.plain)
        }
        .position(x: px, y: py)
    }

    // MARK: - Entrance Basket & Stray Xueqiu

    private func entranceBasketActor(in frame: CGRect) -> some View {
        let basket = store.state.home.basket
        return Button {
            store.activeSheet = .basket
        } label: {
            ZStack(alignment: .bottomTrailing) {
                Image(basket != nil ? "ui_basket_full" : "ui_basket_empty")
                    .resizable()
                    .scaledToFit()
                    .frame(width: 68, height: 68)
                    .shadow(color: RoomTheme.ink.opacity(0.22), radius: 5, y: 3)
                if let basket {
                    Image(basket.item.assetName)
                        .resizable()
                        .scaledToFit()
                        .frame(width: 30, height: 30)
                        .padding(3)
                        .background(RoomTheme.paper, in: Circle())
                        .overlay(Circle().stroke(RoomTheme.coral, lineWidth: 1.2))
                }
            }
        }
        .buttonStyle(CraftIconBadgeButtonStyle())
        .position(x: frame.minX + frame.width * 0.22, y: frame.minY + frame.height * 0.74)
        .accessibilityLabel(GameStrings.text("outing.basketTitle"))
        .accessibilityIdentifier("entranceBasketButton")
    }

    private func strayActorView(in frame: CGRect) -> some View {
        let trust = store.state.home.stray?.trust ?? 0
        let asset = trust == 0 ? "cat_xueqiu_peek" : "cat_xueqiu_idle"
        let size = frame.width * 0.36
        return ZStack {
            VStack(spacing: 4) {
                if let bubble = store.strayBubbleKey {
                    Text(GameStrings.text(bubble))
                        .font(.system(size: 12.5, weight: .bold, design: .rounded))
                        .foregroundStyle(RoomTheme.ink)
                        .padding(.horizontal, 11)
                        .padding(.vertical, 6)
                        .background(WarmGlassBackground(cornerRadius: 14, tintOpacity: 0.94))
                }
                Text(GameStrings.format("stray.trustBadge", trust, DiaryBalance.default.adoption.trustToAdopt))
                    .font(RoomTheme.badgeFont)
                    .foregroundStyle(.white)
                    .padding(.horizontal, 9)
                    .padding(.vertical, 3)
                    .background(RoomTheme.coral, in: Capsule())

                Image(asset)
                    .resizable()
                    .scaledToFit()
                    .frame(width: size, height: size)
                    .shadow(color: RoomTheme.ink.opacity(0.18), radius: 6, y: 4)
            }
        }
        .onTapGesture {
            store.meetStray()
        }
        .position(x: frame.minX + frame.width * 0.74, y: frame.minY + frame.height * 0.67)
        .accessibilityLabel(GameStrings.text("cat.xueqiu"))
        .accessibilityAddTraits(.isButton)
        .accessibilityIdentifier("entranceStrayButton")
    }

    // MARK: - Resident Cats (Xiaoju & Xueqiu)

    private func residentCatsLayer(in frame: CGRect, at date: Date) -> some View {
        ZStack {
            if store.isXiaojuInActiveRoom {
                xiaojuActorView(in: frame, at: date)
            }
            if store.isXueqiuInActiveRoom {
                xueqiuActorView(in: frame, at: date)
            }
        }
    }

    private func xiaojuActorView(in frame: CGRect, at date: Date) -> some View {
        let snap = store.renderSnapshot(for: .primary, at: date, reduceMotion: reduceMotion)
        let activeAnim = (!reduceMotion && !store.isReduceMotionEnabled)
            ? store.xiaojuInteraction.flatMap { $0.isFinished(at: date) ? nil : $0 }
            : nil
        let stage = activeAnim?.lockedStage ?? primaryStage
        let depth = min(1.06, max(0.92, 1.0 + (snap.spot.y - store.activeRoom.defaultXiaojuSpot.y) * 0.6))
        let catSize = frame.width * 0.41 * stage.displayScale * CGFloat(depth)
        let cx = frame.minX + frame.width * snap.spot.x
        let cy = frame.minY + frame.height * snap.spot.y
        let animProgress = activeAnim?.progress(at: date) ?? 0
        let side = CatInteractionMath.interactSide(spotX: snap.spot.x)
        let bodyMotion = activeAnim.map {
            CatInteractionMath.bodyMotion(kind: $0.kind, item: $0.item, t: animProgress, side: side, catSize: catSize)
        } ?? .identity
        let flipped: Bool = if let anim = activeAnim {
            CatInteractionMath.shouldFlip(kind: anim.kind, item: anim.item, t: animProgress, side: side)
        } else {
            snap.facingLeft
        }
        let assetName: String = if let anim = activeAnim {
            CatInteractionMath.pose(kind: anim.kind, item: anim.item, t: animProgress).assetName(stage: stage, cat: .primary)
        } else if snap.isWalking {
            CatHomePose.walkAssetName(frame: snap.walkFrame, stage: stage, cat: .primary)
        } else {
            store.displayedPose(for: .primary).assetName(stage: stage, cat: .primary)
        }
        let poseScale: CGFloat = activeAnim == nil ? 1 : CatPlayFrameAssets.poseScale(assetName)
        let poseOffsetY: CGFloat = activeAnim == nil ? 0 : CatPlayFrameAssets.poseOffsetY(assetName, catSize: catSize)
        let walkBobY: CGFloat = (activeAnim == nil && snap.isWalking) ? -CGFloat((snap.walkFrame - 1) % 2) * 0.012 * catSize : 0
        let breatheScaleY: CGFloat = (activeAnim == nil && !snap.isWalking && idleBreathe && !reduceMotion) ? 1.018 : 1.0

        let airFactor: CGFloat = min(1, max(0, -bodyMotion.dy / max(1, catSize * 0.45)))

        return ZStack {
            Ellipse()
                .fill(RoomTheme.ink.opacity(0.20 * (1 - 0.42 * Double(airFactor))))
                .frame(width: catSize * 0.68, height: catSize * 0.16)
                .scaleEffect(1 - 0.30 * airFactor)
                .blur(radius: 7)
                .offset(x: bodyMotion.dx * 0.7, y: catSize * 0.38)

            if tutorialStep == .meet && !reduceMotion {
                Circle()
                    .stroke(RoomTheme.coral.opacity(0.55), lineWidth: 3)
                    .frame(width: catSize * 0.85, height: catSize * 0.85)
                    .scaleEffect(idleBreathe ? 1.12 : 0.96)
                    .opacity(idleBreathe ? 0.25 : 0.8)
            }

            if let anim = activeAnim {
                CatInteractPropOverlay(cat: .primary, stage: stage, kind: anim.kind, item: anim.item, t: animProgress, side: side, catSize: catSize, layer: .behind)
                    .allowsHitTesting(false)
            }

            Image(CatPlayFrameAssets.resolved(assetName))
                .resizable()
                .scaledToFit()
                .frame(width: catSize, height: catSize)
                .scaleEffect(x: (flipped ? -1.0 : 1.0) * bodyMotion.scaleX * poseScale, y: bodyMotion.scaleY * poseScale, anchor: .bottom)
                .rotationEffect(.radians(bodyMotion.rot), anchor: .bottom)
                .offset(x: bodyMotion.dx, y: bodyMotion.dy + poseOffsetY + walkBobY)
                .scaleEffect(
                    x: catPressed ? 1.06 : 1.0,
                    y: catPressed ? 0.93 : breatheScaleY,
                    anchor: .bottom
                )
                .animation(.spring(response: 0.24, dampingFraction: 0.52), value: catPressed)
                .onTapGesture {
                    catPressed = true
                    spawnHearts()
                    store.petCat(.primary)
                    Task {
                        try? await Task.sleep(for: .milliseconds(160))
                        catPressed = false
                    }
                }
                .accessibilityLabel(GameStrings.text("home.tapCatHint"))
                .accessibilityAddTraits(.isButton)
                .accessibilityIdentifier("homeCatButton")

            if let anim = activeAnim {
                CatInteractPropOverlay(
                    cat: .primary,
                    stage: stage,
                    kind: anim.kind,
                    item: anim.item,
                    t: animProgress,
                    side: side,
                    catSize: catSize
                )
                .allowsHitTesting(false)
            }

            ForEach(heartBursts) { heart in
                Image(systemName: "heart.fill")
                    .font(.system(size: heart.size))
                    .foregroundStyle(RoomTheme.heartPink)
                    .shadow(color: .white.opacity(0.6), radius: 2)
                    .offset(x: heart.offsetX, y: heart.rising ? -catSize * 0.62 + heart.offsetY : -catSize * 0.22)
                    .opacity(heart.rising ? 0 : 0.95)
                    .scaleEffect(heart.rising ? 1.15 : 0.65)
            }

            if let bubbleKey = store.catBubbleKey {
                speechBubble(GameStrings.text(bubbleKey))
                    .offset(y: -catSize * 0.54)
            }
        }
        .position(x: cx, y: cy)
        .zIndex(snap.spot.y)
    }

    private func xueqiuActorView(in frame: CGRect, at date: Date) -> some View {
        let snap = store.renderSnapshot(for: .xueqiu, at: date, reduceMotion: reduceMotion)
        let activeAnim = (!reduceMotion && !store.isReduceMotionEnabled)
            ? store.xueqiuInteraction.flatMap { $0.isFinished(at: date) ? nil : $0 }
            : nil
        let depth = min(1.06, max(0.92, 1.0 + (snap.spot.y - RoomID.defaultXueqiuSpot.y) * 0.6))
        let catSize = frame.width * 0.37 * CGFloat(depth)
        let cx = frame.minX + frame.width * snap.spot.x
        let cy = frame.minY + frame.height * snap.spot.y
        let animProgress = activeAnim?.progress(at: date) ?? 0
        let side = CatInteractionMath.interactSide(spotX: snap.spot.x)
        let bodyMotion = activeAnim.map {
            CatInteractionMath.bodyMotion(kind: $0.kind, item: $0.item, t: animProgress, side: side, catSize: catSize)
        } ?? .identity
        let flipped: Bool = if let anim = activeAnim {
            CatInteractionMath.shouldFlip(kind: anim.kind, item: anim.item, t: animProgress, side: side)
        } else {
            snap.facingLeft
        }
        let assetName: String = if let anim = activeAnim {
            CatInteractionMath.pose(kind: anim.kind, item: anim.item, t: animProgress).assetName(cat: .xueqiu)
        } else if snap.isWalking {
            CatHomePose.walkAssetName(frame: snap.walkFrame, cat: .xueqiu)
        } else {
            store.displayedPose(for: .xueqiu).assetName(cat: .xueqiu)
        }
        let poseScale: CGFloat = activeAnim == nil ? 1 : CatPlayFrameAssets.poseScale(assetName)
        let poseOffsetY: CGFloat = activeAnim == nil ? 0 : CatPlayFrameAssets.poseOffsetY(assetName, catSize: catSize)
        let walkBobY: CGFloat = (activeAnim == nil && snap.isWalking) ? -CGFloat((snap.walkFrame - 1) % 2) * 0.012 * catSize : 0
        let breatheScaleY: CGFloat = (activeAnim == nil && !snap.isWalking && idleBreathe && !reduceMotion) ? 1.015 : 1.0

        let airFactor: CGFloat = min(1, max(0, -bodyMotion.dy / max(1, catSize * 0.45)))

        return ZStack {
            Ellipse()
                .fill(RoomTheme.ink.opacity(0.18 * (1 - 0.42 * Double(airFactor))))
                .frame(width: catSize * 0.65, height: catSize * 0.15)
                .scaleEffect(1 - 0.30 * airFactor)
                .blur(radius: 6)
                .offset(x: bodyMotion.dx * 0.7, y: catSize * 0.38)

            if let anim = activeAnim {
                CatInteractPropOverlay(cat: .xueqiu, stage: .kitten, kind: anim.kind, item: anim.item, t: animProgress, side: side, catSize: catSize, layer: .behind)
                    .allowsHitTesting(false)
            }

            Image(CatPlayFrameAssets.resolved(assetName))
                .resizable()
                .scaledToFit()
                .frame(width: catSize, height: catSize)
                .scaleEffect(x: (flipped ? -1.0 : 1.0) * bodyMotion.scaleX * poseScale, y: bodyMotion.scaleY * poseScale, anchor: .bottom)
                .rotationEffect(.radians(bodyMotion.rot), anchor: .bottom)
                .offset(x: bodyMotion.dx, y: bodyMotion.dy + poseOffsetY + walkBobY)
                .scaleEffect(
                    x: xueqiuPressed ? 1.06 : 1.0,
                    y: xueqiuPressed ? 0.93 : breatheScaleY,
                    anchor: .bottom
                )
                .animation(.spring(response: 0.24, dampingFraction: 0.52), value: xueqiuPressed)
                .onTapGesture {
                    xueqiuPressed = true
                    store.petCat(.xueqiu)
                    Task {
                        try? await Task.sleep(for: .milliseconds(160))
                        xueqiuPressed = false
                    }
                }
                .accessibilityLabel(GameStrings.text("home.tapXueqiuHint"))
                .accessibilityAddTraits(.isButton)
                .accessibilityIdentifier("homeXueqiuButton")

            if let anim = activeAnim {
                CatInteractPropOverlay(
                    cat: .xueqiu,
                    stage: .kitten,
                    kind: anim.kind,
                    item: anim.item,
                    t: animProgress,
                    side: side,
                    catSize: catSize
                )
                .allowsHitTesting(false)
            }

            if let bubbleKey = store.xueqiuBubbleKey {
                speechBubble(GameStrings.text(bubbleKey))
                    .offset(y: -catSize * 0.54)
            }
        }
        .position(x: cx, y: cy)
        .zIndex(snap.spot.y)
    }

    private func speechBubble(_ text: String) -> some View {
        VStack(spacing: 0) {
            Text(text)
                .font(.system(size: 13, weight: .bold, design: .rounded))
                .foregroundStyle(RoomTheme.ink)
                .padding(.horizontal, 13)
                .padding(.vertical, 7)
                .background(WarmGlassBackground(cornerRadius: 16, tintOpacity: 0.92))
            BubbleTail()
                .fill(RoomTheme.paper.opacity(0.95))
                .frame(width: 12, height: 6)
        }
        .transition(.scale(scale: 0.8).combined(with: .opacity))
    }

    private func spawnHearts() {
        guard !reduceMotion else { return }
        let base = [
            FloatingHeart(offsetX: -26, offsetY: -10, size: 15),
            FloatingHeart(offsetX: 4, offsetY: -22, size: 18),
            FloatingHeart(offsetX: 28, offsetY: -6, size: 13),
        ]
        heartBursts.append(contentsOf: base)
        let ids = Set(base.map(\.id))
        withAnimation(.easeOut(duration: 0.9)) {
            for idx in heartBursts.indices where ids.contains(heartBursts[idx].id) {
                heartBursts[idx].rising = true
            }
        }
        Task {
            try? await Task.sleep(for: .milliseconds(950))
            heartBursts.removeAll { ids.contains($0.id) }
        }
    }

    // MARK: - Top Chrome & Outing Banners

    private func catStatusCard(
        cat: DiaryCatState,
        isXueqiuSelected: Bool,
        portraitAsset: String,
        requireNaturalWidth: Bool
    ) -> some View {
        let xp = DiaryProgression.xpProgress(for: cat)
        return HStack(spacing: 0) {
            Button {
                if Date() < suppressCatPillSwitchUntil {
                    suppressCatPillSwitchUntil = .distantPast
                    return
                }
                if store.hasXueqiu {
                    store.selectCat(isXueqiuSelected ? .primary : .xueqiu)
                } else if !isTutorial {
                    store.activeSheet = .renameCat(.primary)
                }
            } label: {
                HStack(spacing: 7) {
                    ZStack {
                        Circle()
                            .fill(isXueqiuSelected ? RoomTheme.paleMint : RoomTheme.paleCoral)
                            .frame(width: 34, height: 34)
                            .overlay(Circle().stroke(RoomTheme.wood.opacity(0.65), lineWidth: 1))
                        Image(portraitAsset)
                            .resizable()
                            .scaledToFit()
                            .frame(width: 28, height: 28)
                    }

                    VStack(alignment: .leading, spacing: 2.5) {
                        HStack(spacing: 4) {
                            Text(GameStrings.catName(cat.id))
                                .font(RoomTheme.font(14, weight: .heavy, relativeTo: .subheadline))
                                .foregroundStyle(RoomTheme.ink)
                                .lineLimit(1)
                                .minimumScaleFactor(requireNaturalWidth ? 1.0 : 0.78)
                                .fixedSize(horizontal: requireNaturalWidth, vertical: false)
                            if store.hasXueqiu {
                                Image(systemName: "arrow.left.arrow.right")
                                    .font(.system(size: 11, weight: .bold))
                                    .foregroundStyle(RoomTheme.secondary)
                            } else if !isTutorial {
                                Image(systemName: "pencil")
                                    .font(.system(size: 11, weight: .bold))
                                    .foregroundStyle(RoomTheme.secondary)
                            }
                        }

                        HStack(spacing: 5) {
                            Text(GameStrings.format("common.lvFormat", cat.level))
                                .font(RoomTheme.badgeFont)
                                .foregroundStyle(.white)
                                .lineLimit(1)
                                .fixedSize(horizontal: true, vertical: false)
                                .padding(.horizontal, 6)
                                .padding(.vertical, 1.5)
                                .background(isXueqiuSelected ? RoomTheme.mint : RoomTheme.coral, in: Capsule())

                            compactGauge(
                                symbol: "fork.knife",
                                value: clampedGaugeValue(cat.satiety),
                                tint: cat.satiety < 25 ? RoomTheme.coralDeep : RoomTheme.darkMint
                            )
                            compactGauge(
                                symbol: "sun.max.fill",
                                value: clampedGaugeValue(cat.mood),
                                tint: RoomTheme.gold
                            )
                        }
                        .fixedSize(horizontal: true, vertical: false)

                        GeometryReader { bar in
                            ZStack(alignment: .leading) {
                                Capsule().fill(RoomTheme.track)
                                Capsule()
                                    .fill(LinearGradient(colors: [RoomTheme.coral, RoomTheme.gold], startPoint: .leading, endPoint: .trailing))
                                    .frame(width: bar.size.width * min(1, CGFloat(xp.current) / CGFloat(max(1, xp.target))))
                            }
                        }
                        .frame(width: 96, height: 3.5)
                    }
                }
                .padding(.leading, 9)
                .padding(.trailing, store.hasXueqiu && !isTutorial ? 7 : 10)
                .padding(.vertical, 6)
                .frame(minHeight: 46)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .simultaneousGesture(
                LongPressGesture(minimumDuration: 0.45)
                    .onEnded { _ in
                        guard !isTutorial else { return }
                        suppressCatPillSwitchUntil = Date().addingTimeInterval(1.2)
                        store.activeSheet = .renameCat(store.effectiveSelectedCatID)
                    },
                isEnabled: !isTutorial && store.hasXueqiu
            )
            .accessibilityElement(children: .combine)
            .accessibilityHint(
                isTutorial
                    ? ""
                    : (store.hasXueqiu ? GameStrings.text("catRename.switchOrRenameHint") : GameStrings.text("catRename.tapHint"))
            )
            .accessibilityIdentifier("homeCatStatusPill")

            if store.hasXueqiu && !isTutorial {
                Rectangle()
                    .fill(RoomTheme.wood.opacity(0.55))
                    .frame(width: 1, height: 28)

                Button {
                    store.activeSheet = .renameCat(store.effectiveSelectedCatID)
                } label: {
                    Image(systemName: "pencil.line")
                        .font(.system(size: 15, weight: .bold))
                        .foregroundStyle(RoomTheme.coralDeep)
                        .frame(width: 44, height: 46)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(GameStrings.text("catRename.title"))
                .accessibilityIdentifier("homeRenameCatButton")
            }
        }
        .background(WarmGlassBackground(cornerRadius: 23))
    }

    private var coinsHudCapsule: some View {
        HStack(spacing: 4) {
            AssetOrSymbol(asset: "ui_coin", symbol: "dollarsign.circle.fill", size: 17, tint: RoomTheme.gold)
            Text("\(store.state.coins)")
                .font(RoomTheme.font(13, weight: .heavy, relativeTo: .footnote))
                .monospacedDigit()
                .foregroundStyle(RoomTheme.ink)
                .lineLimit(1)
        }
        .fixedSize(horizontal: true, vertical: false)
        .padding(.horizontal, 10)
        .frame(minHeight: 44)
        .background(WarmGlassBackground(cornerRadius: 22))
    }

    private var homeShareRoomHudButton: some View {
        Button {
            store.activeSheet = .roomCard
        } label: {
            AssetOrSymbol(asset: "ui_camera", symbol: "camera.fill", size: 24, tint: RoomTheme.ink)
                .frame(width: 44, height: 44)
                .background(WarmGlassBackground(cornerRadius: 22))
        }
        .buttonStyle(CraftIconBadgeButtonStyle())
        .accessibilityLabel(GameStrings.text("home.shareRoom"))
        .accessibilityIdentifier("homeShareRoomButton")
    }

    private var homeSettingsHudButton: some View {
        Button {
            store.activeSheet = .settings
        } label: {
            Image(systemName: "gearshape.fill")
                .font(.system(size: 17, weight: .bold))
                .foregroundStyle(RoomTheme.ink)
                .frame(width: 44, height: 44)
                .background(WarmGlassBackground(cornerRadius: 22))
        }
        .buttonStyle(CraftIconBadgeButtonStyle())
        .accessibilityLabel(GameStrings.text("settings.title"))
        .accessibilityIdentifier("homeSettingsButton")
    }

    private var loftComfortHudPill: some View {
        let info = store.loftComfort
        let tierName = GameStrings.comfortTierName(info.tierIndex)
        return Button {
            store.openLoftComfortSheet()
        } label: {
            HStack(spacing: 5) {
                Image(systemName: "sun.max.fill")
                    .font(.system(size: 13, weight: .bold))
                    .foregroundStyle(RoomTheme.coral)
                Text(GameStrings.format("comfort.pillFullFormat", info.score, tierName))
                    .font(RoomTheme.font(12, weight: .heavy, relativeTo: .caption1, maxScale: 1.15))
                    .monospacedDigit()
                    .foregroundStyle(RoomTheme.ink)
                    .lineLimit(1)
                    .minimumScaleFactor(0.82)
            }
            .padding(.horizontal, 11)
            .frame(minHeight: 44)
            .background(WarmGlassBackground(cornerRadius: 22))
        }
        .buttonStyle(CraftIconBadgeButtonStyle())
        .accessibilityLabel(GameStrings.format("comfort.a11y", info.score, tierName))
        .accessibilityIdentifier("homeLoftComfortPill")
    }

    private var topChrome: some View {
        let cat = activeCatState
        let isXueqiuSelected = store.effectiveSelectedCatID == .xueqiu
        let portraitAsset = isXueqiuSelected
            ? CatHomePose.idle.assetName(cat: .xueqiu)
            : CatHomePose.idle.assetName(stage: primaryStage, cat: .primary)
        return VStack(alignment: .leading, spacing: 8) {
            ViewThatFits(in: .horizontal) {
                VStack(alignment: .trailing, spacing: 6) {
                    HStack(alignment: .center, spacing: 6) {
                        catStatusCard(
                            cat: cat,
                            isXueqiuSelected: isXueqiuSelected,
                            portraitAsset: portraitAsset,
                            requireNaturalWidth: true
                        )
                        Spacer(minLength: 4)
                        coinsHudCapsule
                        if !isTutorial {
                            homeShareRoomHudButton
                            homeSettingsHudButton
                        }
                    }
                    if !isTutorial && store.activeRoom == .loft && store.isLoftUnlocked && !store.isDecorating {
                        loftComfortHudPill
                    }
                }

                VStack(alignment: .leading, spacing: 6) {
                    HStack(alignment: .center, spacing: 6) {
                        catStatusCard(
                            cat: cat,
                            isXueqiuSelected: isXueqiuSelected,
                            portraitAsset: portraitAsset,
                            requireNaturalWidth: false
                        )
                        Spacer(minLength: 6)
                        if !isTutorial {
                            homeSettingsHudButton
                        }
                    }
                    HStack(alignment: .center, spacing: 6) {
                        coinsHudCapsule
                        if !isTutorial {
                            homeShareRoomHudButton
                        }
                        if !isTutorial && store.activeRoom == .loft && store.isLoftUnlocked && !store.isDecorating {
                            Spacer(minLength: 4)
                            loftComfortHudPill
                        }
                    }
                }
            }

            // Tilted Sticky Note for Today's Wish + Wide-screen Loft Comfort Pill + Festival Entry
            HStack(alignment: .top, spacing: 8) {
                if let wish = store.state.home.wish, !isTutorial {
                    Button {
                        store.notices.show(GameStrings.wishHint(wish.goal, bonusXP: DiaryBalance.default.cat.wishBonusXP))
                    } label: {
                        ZStack(alignment: .top) {
                            HStack(spacing: 6) {
                                Image(systemName: wish.completed ? "checkmark.seal.fill" : "sparkle")
                                    .font(.system(size: 12, weight: .bold))
                                    .foregroundStyle(wish.completed ? RoomTheme.darkMint : RoomTheme.coralDeep)
                                Text("\(GameStrings.text("wish.title")) · \(GameStrings.wishLabel(wish.goal))")
                                    .font(RoomTheme.font(12, weight: .bold, relativeTo: .caption1, maxScale: 1.25))
                                    .foregroundStyle(RoomTheme.ink)
                                    .lineLimit(1)
                                    .minimumScaleFactor(0.8)
                                if wish.completed {
                                    Text(GameStrings.text("wish.doneBadge"))
                                        .font(RoomTheme.badgeFont)
                                        .foregroundStyle(RoomTheme.darkMint)
                                        .padding(.horizontal, 6)
                                        .padding(.vertical, 1.5)
                                        .background(RoomTheme.paleMint, in: Capsule())
                                }
                            }
                            .padding(.horizontal, 12)
                            .padding(.top, 11)
                            .padding(.bottom, 9)
                            .frame(minHeight: 44)
                            .background(RoomTheme.rewardPaper, in: RoundedRectangle(cornerRadius: 13, style: .continuous))
                            .overlay(RoundedRectangle(cornerRadius: 13, style: .continuous).stroke(RoomTheme.rewardBorder, lineWidth: 1.2))
                            .shadow(color: .black.opacity(0.12), radius: 5, y: 3)

                            WashiTapeStrip(tint: RoomTheme.gold.opacity(0.45), width: 34)
                                .offset(y: -5)
                        }
                    }
                    .buttonStyle(CraftIconBadgeButtonStyle())
                    .rotationEffect(.degrees(-1.1))
                    .padding(.leading, 4)
                }

                Spacer(minLength: 4)

                if !isTutorial, let fp = store.festivalProgress {
                    let hasReady = !store.festivalClaimableSteps.isEmpty
                    Button {
                        store.openFestivalSheet()
                    } label: {
                        VStack(spacing: 2) {
                            ZStack(alignment: .topTrailing) {
                                Image(fp.festival.def.iconAssetName)
                                    .resizable()
                                    .scaledToFit()
                                    .frame(width: 30, height: 30)
                                    .frame(width: 44, height: 44)
                                    .background(WarmGlassBackground(cornerRadius: 22))
                                    .overlay(Circle().stroke(hasReady ? RoomTheme.coral : RoomTheme.gold.opacity(0.65), lineWidth: hasReady ? 1.8 : 1.1))
                                if hasReady {
                                    Circle()
                                        .fill(RoomTheme.coral)
                                        .frame(width: 11, height: 11)
                                        .overlay(Circle().stroke(.white, lineWidth: 1.5))
                                        .offset(x: 2, y: -2)
                                }
                            }
                            Text(GameStrings.festivalShortName(fp.festival.def.id))
                                .font(RoomTheme.badgeFont)
                                .foregroundStyle(RoomTheme.ink)
                                .padding(.horizontal, 7)
                                .padding(.vertical, 2)
                                .background(RoomTheme.paper, in: Capsule())
                                .overlay(Capsule().stroke(RoomTheme.wood.opacity(0.6), lineWidth: 0.8))
                        }
                    }
                    .buttonStyle(CraftIconBadgeButtonStyle())
                    .accessibilityLabel(GameStrings.festivalName(fp.festival.def.id))
                    .accessibilityIdentifier("homeFestivalButton")
                }
            }
        }
    }

    private func festivalIntroBanner(_ def: FestivalDef) -> some View {
        HStack(spacing: 10) {
            Image(def.iconAssetName)
                .resizable()
                .scaledToFit()
                .frame(width: 34, height: 34)
            Text(GameStrings.text("festival.\(def.id.rawValue).intro"))
                .font(RoomTheme.font(12.5, weight: .bold, relativeTo: .footnote))
                .foregroundStyle(RoomTheme.ink)
                .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 4)
            Button {
                store.dismissFestivalIntro()
            } label: {
                Image(systemName: "xmark.circle.fill")
                    .font(.system(size: 19))
                    .foregroundStyle(RoomTheme.secondary)
                    .frame(width: 44, height: 44)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel(GameStrings.text("common.close"))
        }
        .padding(.leading, 13)
        .padding(.trailing, 4)
        .padding(.vertical, 6)
        .background(RoomTheme.festivePaper, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).stroke(RoomTheme.festiveBerry.opacity(0.6), lineWidth: 1.4))
        .shadow(color: .black.opacity(0.14), radius: 7, y: 3)
        .onTapGesture {
            store.openFestivalSheet()
        }
        .accessibilityIdentifier("festivalIntroBanner")
    }

    private func pendingGiftBanner(_ arrival: OutingArrival) -> some View {
        Button {
            store.openPendingArrival()
        } label: {
            HStack(spacing: 10) {
                Image(arrival.treasure.assetName)
                    .resizable()
                    .scaledToFit()
                    .frame(width: 34, height: 34)
                Text(GameStrings.text("outing.pendingGiftBadge"))
                    .font(RoomTheme.font(13.5, weight: .heavy, relativeTo: .subheadline))
                    .foregroundStyle(.white)
                Spacer()
                Image(systemName: "gift.fill")
                    .foregroundStyle(.white)
            }
            .padding(.horizontal, 14)
            .frame(minHeight: 48)
            .background(RoomTheme.coral, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
            .shadow(color: RoomTheme.coralShadow.opacity(0.35), radius: 6, y: 3)
        }
        .buttonStyle(CraftIconBadgeButtonStyle())
        .accessibilityIdentifier("pendingArrivalButton")
    }

    private func xiaojuOutBanner(_ outing: OutingState) -> some View {
        HStack(spacing: 10) {
            VStack(alignment: .leading, spacing: 2) {
                Text(GameStrings.text("outing.catOutTitle"))
                    .font(RoomTheme.font(13.5, weight: .heavy, relativeTo: .subheadline))
                    .foregroundStyle(RoomTheme.ink)
                Text(GameStrings.format("outing.catOutDesc", GameStrings.outingSpotName(outing.spot)))
                    .font(RoomTheme.font(11.5, weight: .semibold, relativeTo: .caption1))
                    .foregroundStyle(RoomTheme.secondary)
            }
            Spacer()
            Button {
                store.recallXiaoju()
            } label: {
                Text(store.state.home.recallUsedToday ? GameStrings.text("outing.recallUsed") : GameStrings.text("outing.recallButton"))
                    .font(RoomTheme.font(12, weight: .heavy, relativeTo: .caption1))
                    .foregroundStyle(store.state.home.recallUsedToday ? RoomTheme.secondary : .white)
                    .padding(.horizontal, 12)
                    .frame(minHeight: 44)
                    .background(store.state.home.recallUsedToday ? RoomTheme.track : RoomTheme.coral, in: Capsule())
            }
            .disabled(store.state.home.recallUsedToday)
            .buttonStyle(.plain)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 8)
        .background(WarmGlassBackground(cornerRadius: 16))
    }

    private func xiaojuAwayBanner(_ text: String, room: RoomID) -> some View {
        Button {
            store.selectRoom(room)
        } label: {
            HStack(spacing: 8) {
                Image(systemName: store.xiaojuRestingRoom != nil ? "moon.zzz.fill" : "fork.knife")
                    .font(.system(size: 13, weight: .bold))
                    .foregroundStyle(RoomTheme.coralDeep)
                Text(text)
                    .font(RoomTheme.font(12.5, weight: .bold, relativeTo: .footnote))
                    .foregroundStyle(RoomTheme.ink)
                Spacer(minLength: 4)
                Image(systemName: "chevron.right")
                    .font(.system(size: 11, weight: .heavy))
                    .foregroundStyle(RoomTheme.secondary)
            }
            .padding(.horizontal, 13)
            .frame(minHeight: 44)
            .background(WarmGlassBackground(cornerRadius: 16))
        }
        .buttonStyle(CraftIconBadgeButtonStyle())
        .accessibilityIdentifier("xiaojuAwayBannerButton")
    }

    // MARK: - Decorate Mode Chrome

    private var decorateTopBar: some View {
        VStack(spacing: 8) {
            HStack {
                Text(GameStrings.text("decorate.badge"))
                    .font(RoomTheme.font(14, weight: .heavy, relativeTo: .subheadline))
                    .foregroundStyle(RoomTheme.coralDeep)
                    .padding(.horizontal, 14)
                    .frame(minHeight: 44)
                    .background(WarmGlassBackground(cornerRadius: 20))

                Spacer()

                Button(GameStrings.text("common.done")) {
                    store.exitDecorateMode()
                }
                .font(RoomTheme.font(14, weight: .heavy, relativeTo: .subheadline))
                .foregroundStyle(.white)
                .padding(.horizontal, 18)
                .frame(minHeight: 44)
                .background(RoomTheme.coral, in: Capsule())
                .shadow(color: RoomTheme.coralShadow.opacity(0.35), radius: 5, y: 2)
                .accessibilityIdentifier("decorateDoneButton")
            }

            Text(GameStrings.text("decorate.tip"))
                .font(RoomTheme.font(12, weight: .bold, relativeTo: .caption1))
                .foregroundStyle(RoomTheme.secondary)
                .padding(.horizontal, 12)
                .padding(.vertical, 7)
                .background(WarmGlassBackground(cornerRadius: 14))
        }
    }

    static func resolveDecorateDockBar(
        ownedGroups: [FurnitureGroup],
        selectedGroup: FurnitureGroup?
    ) -> (showBar: Bool, activeGroup: FurnitureGroup?, showsAllChip: Bool, batchTheme: FurnitureTheme?) {
        let hasSeasonal = ownedGroups.contains { $0.batchTheme != nil }
        let showBar = ownedGroups.count > 1 || hasSeasonal
        let activeGroup: FurnitureGroup?
        if ownedGroups.count == 1, let sole = ownedGroups.first, sole.batchTheme != nil {
            activeGroup = sole
        } else if let g = selectedGroup, ownedGroups.contains(g) {
            activeGroup = g
        } else {
            activeGroup = nil
        }
        let batchTheme = activeGroup?.batchTheme
        return (showBar, activeGroup, ownedGroups.count > 1, batchTheme)
    }

    private var decorateStorageDock: some View {
        let ownedGroups = store.ownedFurnitureGroups
        let dockBar = Self.resolveDecorateDockBar(ownedGroups: ownedGroups, selectedGroup: decorateGroup)
        let activeGroup = dockBar.activeGroup
        let stored = store.storedFurnitureIDs(group: activeGroup)
        let armed = resetArmedRoom == store.activeRoom

        return VStack(spacing: 8) {
            if dockBar.showBar {
                HStack(spacing: 6) {
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 5) {
                            if dockBar.showsAllChip {
                                decorateGroupChip(title: GameStrings.text("decorate.group.all"), active: activeGroup == nil) {
                                    decorateGroup = nil
                                }
                            }
                            ForEach(ownedGroups, id: \.self) { group in
                                decorateGroupChip(title: decorateGroupTitle(group), active: activeGroup == group) {
                                    decorateGroup = group
                                }
                            }
                        }
                    }

                    if let theme = dockBar.batchTheme {
                        Button(GameStrings.text("decorate.placeSet")) {
                            store.placeThemeSet(theme)
                        }
                        .font(RoomTheme.badgeFont)
                        .foregroundStyle(.white)
                        .padding(.horizontal, 11)
                        .frame(minHeight: 38)
                        .background(RoomTheme.coral, in: Capsule())
                        .frame(minHeight: 44)
                        .contentShape(Rectangle())
                        .buttonStyle(.plain)
                        .accessibilityIdentifier("decoratePlaceSetButton")

                        Button(GameStrings.text("decorate.storeSet")) {
                            if let sel = selectedFurnitureID, DiaryLayout.furnitureGroup(sel).batchTheme == theme {
                                selectedFurnitureID = nil
                            }
                            store.storeThemeSet(theme)
                        }
                        .font(RoomTheme.badgeFont)
                        .foregroundStyle(RoomTheme.ink)
                        .padding(.horizontal, 11)
                        .frame(minHeight: 38)
                        .background(RoomTheme.recessedLinen, in: Capsule())
                        .overlay(Capsule().stroke(RoomTheme.wood.opacity(0.6), lineWidth: 1))
                        .frame(minHeight: 44)
                        .contentShape(Rectangle())
                        .buttonStyle(.plain)
                        .accessibilityIdentifier("decorateStoreSetButton")
                    }
                }
            }

            HStack(spacing: 10) {
                Button {
                    if armed {
                        store.resetRoomLayout(store.activeRoom)
                        selectedFurnitureID = nil
                        resetArmedRoom = nil
                    } else {
                        resetArmedRoom = store.activeRoom
                        let targetRoom = store.activeRoom
                        Task {
                            try? await Task.sleep(for: .seconds(3))
                            if resetArmedRoom == targetRoom { resetArmedRoom = nil }
                        }
                    }
                } label: {
                    Text(armed ? GameStrings.text("decorate.resetConfirm") : GameStrings.text("decorate.reset"))
                        .font(RoomTheme.font(11.5, weight: .heavy, relativeTo: .caption1, maxScale: 1.2))
                        .foregroundStyle(armed ? .white : RoomTheme.ink)
                        .multilineTextAlignment(.center)
                        .frame(width: 68, height: 60)
                        .background(armed ? RoomTheme.coral : RoomTheme.recessedLinen, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                }
                .buttonStyle(.plain)

                if stored.isEmpty {
                    Text(GameStrings.text("decorate.storageEmpty"))
                        .font(RoomTheme.font(12, weight: .bold, relativeTo: .caption1))
                        .foregroundStyle(RoomTheme.secondary)
                        .multilineTextAlignment(.center)
                        .lineLimit(2)
                        .minimumScaleFactor(0.8)
                        .fixedSize(horizontal: false, vertical: true)
                        .padding(.horizontal, 10)
                        .frame(maxWidth: .infinity, minHeight: 62)
                } else {
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 8) {
                            ForEach(stored, id: \.self) { id in
                                Button {
                                    let layer = DiaryCatalog.furnitureDef(id)?.layer ?? .floor
                                    let b = DiaryLayout.bounds(for: store.activeRoom, layer: layer)
                                    if store.placeFurniture(id, room: store.activeRoom, x: (b.minX + b.maxX) / 2, bottom: (b.minY + b.maxY) / 2) {
                                        selectedFurnitureID = id
                                    }
                                } label: {
                                    VStack(spacing: 2) {
                                        Image(id.assetName)
                                            .resizable()
                                            .scaledToFit()
                                            .frame(width: 36, height: 36)
                                        Text(GameStrings.furnitureName(id))
                                            .font(RoomTheme.badgeFont)
                                            .foregroundStyle(RoomTheme.ink)
                                            .lineLimit(1)
                                            .minimumScaleFactor(0.72)
                                    }
                                    .padding(.horizontal, 4)
                                    .frame(width: 62, height: 60)
                                    .background(RoomTheme.paper, in: RoundedRectangle(cornerRadius: 13, style: .continuous))
                                    .overlay(RoundedRectangle(cornerRadius: 13, style: .continuous).stroke(RoomTheme.wood.opacity(0.65), lineWidth: 1))
                                }
                                .buttonStyle(CraftIconBadgeButtonStyle())
                            }
                        }
                        .padding(.horizontal, 4)
                    }
                    .frame(maxWidth: .infinity, minHeight: 62)
                }
            }
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 9)
        .background(WarmGlassBackground(cornerRadius: RoomTheme.Radius.dock))
    }

    private func decorateGroupTitle(_ group: FurnitureGroup) -> String {
        switch group {
        case .basic: GameStrings.text("decorate.group.basic")
        case .winter: GameStrings.text("decorate.group.winter")
        case .spring: GameStrings.text("decorate.group.spring")
        case .festival: GameStrings.text("decorate.group.festival")
        }
    }

    private func decorateGroupChip(title: String, active: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title)
                .font(RoomTheme.badgeFont)
                .foregroundStyle(active ? RoomTheme.rareBadgeInk : RoomTheme.ink)
                .padding(.horizontal, 11)
                .padding(.vertical, 6)
                .background(active ? RoomTheme.rareBadgeFill : RoomTheme.paper, in: Capsule())
                .overlay(Capsule().stroke(active ? .clear : RoomTheme.wood.opacity(0.6), lineWidth: 1))
                .frame(minHeight: 44)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    private func clampedGaugeValue(_ value: Double) -> Int {
        guard value.isFinite else { return 0 }
        return Int(min(100.0, max(0.0, value)).rounded())
    }

    private func compactGauge(symbol: String, value: Int, tint: Color) -> some View {
        HStack(spacing: 2.5) {
            Image(systemName: symbol)
                .font(.system(size: 11, weight: .bold))
                .foregroundStyle(tint)
            Text("\(value)")
                .font(RoomTheme.badgeFont)
                .monospacedDigit()
                .foregroundStyle(RoomTheme.secondary)
                .lineLimit(1)
        }
        .fixedSize(horizontal: true, vertical: false)
    }

    static func homeTutorialMessageKey(for step: TutorialStep) -> String {
        switch step {
        case .gather, .merge, .bringHome:
            return "tutorial.goWorkshop"
        case .meet, .play, .finish, .done:
            return "tutorial.\(step.rawValue)"
        }
    }

    private var shouldPulseWorkshopForTutorial: Bool {
        guard isTutorial else { return false }
        switch tutorialStep {
        case .gather, .merge, .bringHome:
            return true
        case .meet, .play, .finish, .done:
            return false
        }
    }

    private var tutorialCoachPill: some View {
        HStack(spacing: 9) {
            Image(systemName: "pawprint.fill")
                .font(.system(size: 14, weight: .bold))
                .foregroundStyle(.white)
                .frame(width: 28, height: 28)
                .background(RoomTheme.coral, in: Circle())
            Text(GameStrings.text(Self.homeTutorialMessageKey(for: tutorialStep)))
                .font(RoomTheme.font(13.5, weight: .heavy, relativeTo: .subheadline))
                .foregroundStyle(RoomTheme.ink)
                .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 9)
        .background(WarmGlassBackground(cornerRadius: 18))
        .overlay(RoundedRectangle(cornerRadius: 18).stroke(RoomTheme.coral.opacity(0.65), lineWidth: 1.5))
    }

    private func offlineNoteCard(_ noteID: String) -> some View {
        ZStack(alignment: .top) {
            HStack(alignment: .center, spacing: 8) {
                AssetOrSymbol(asset: "ui_note_pin", symbol: "note.text", size: 28, tint: RoomTheme.coral)
                VStack(alignment: .leading, spacing: 3) {
                    Text(GameStrings.text("home.offlineNoteTitle"))
                        .font(RoomTheme.badgeFont)
                        .foregroundStyle(RoomTheme.secondary)
                    Text(GameStrings.text(noteID))
                        .font(RoomTheme.font(13.5, weight: .bold, relativeTo: .subheadline))
                        .foregroundStyle(RoomTheme.ink)
                }
                Spacer(minLength: 2)
                HStack(spacing: 0) {
                    ShareLink(item: store.homeShareTitle) {
                        Image(systemName: "square.and.arrow.up.circle.fill")
                            .font(.system(size: 22))
                            .foregroundStyle(RoomTheme.coralDeep)
                            .frame(width: 44, height: 44)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(GameStrings.text("common.share"))
                    .accessibilityIdentifier("offlineNoteShareButton")

                    Button {
                        store.toggleOfflineNote()
                    } label: {
                        Image(systemName: "xmark.circle.fill")
                            .font(.system(size: 20))
                            .foregroundStyle(RoomTheme.secondary)
                            .frame(width: 44, height: 44)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(GameStrings.text("common.close"))
                }
            }
            .padding(.leading, 14)
            .padding(.trailing, 4)
            .padding(.top, 10)
            .padding(.bottom, 8)
            .background(RoomTheme.rewardPaper, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).stroke(RoomTheme.rewardBorder, lineWidth: 1.4))
            .shadow(color: .black.opacity(0.14), radius: 8, y: 4)

            WashiTapeStrip(tint: RoomTheme.coral.opacity(0.45), width: 46)
                .offset(y: -6)
        }
        .padding(.top, 4)
    }

    /// Room tabs plus the decorate entry: both act on the room you're looking at.
    /// Falls back to an icon-only decorate button, then a scrolling tab strip on narrow / large-text layouts.
    @ViewBuilder
    private var roomRow: some View {
        if store.isDecorating {
            ViewThatFits(in: .horizontal) {
                roomSegmentedPill(inScrollContainer: false)
                ScrollView(.horizontal, showsIndicators: false) {
                    roomSegmentedPill(inScrollContainer: true)
                }
                .clipShape(Capsule())
                .background(WarmGlassBackground(cornerRadius: 24))
            }
        } else {
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 8) {
                    if store.unlockedRooms.count > 1 { roomSegmentedPill(inScrollContainer: false) }
                    if store.activeRoom == .loft || !store.state.home.furnitureOwned.isEmpty {
                        Spacer(minLength: 8)
                        renovateButton(showLabel: true)
                        decorateButton(showLabel: true)
                    }
                }
                HStack(spacing: 8) {
                    if store.unlockedRooms.count > 1 { roomSegmentedPill(inScrollContainer: false) }
                    if store.activeRoom == .loft || !store.state.home.furnitureOwned.isEmpty {
                        Spacer(minLength: 6)
                        renovateButton(showLabel: false)
                        decorateButton(showLabel: false)
                    }
                }
                HStack(spacing: 8) {
                    if store.unlockedRooms.count > 1 {
                        ScrollViewReader { proxy in
                            ScrollView(.horizontal, showsIndicators: false) {
                                roomSegmentedPill(inScrollContainer: true)
                            }
                            .onAppear {
                                proxy.scrollTo(store.activeRoom, anchor: .trailing)
                            }
                            .onChange(of: store.activeRoom) { _, newRoom in
                                withAnimation(reduceMotion ? LiquidGlassTokens.reducedFade : LiquidGlassTokens.lensSpring) {
                                    proxy.scrollTo(newRoom, anchor: .center)
                                }
                            }
                        }
                        .clipShape(Capsule())
                        .background(WarmGlassBackground(cornerRadius: 24))
                    }
                    renovateButton(showLabel: false)
                    decorateButton(showLabel: false)
                }
            }
        }
    }

    @ViewBuilder
    private func renovateButton(showLabel: Bool) -> some View {
        if !store.isDecorating && store.activeRoom == .loft && store.isLoftUnlocked {
            let prog = store.renovationProgress
            let incomplete = prog.done < prog.total
            Button {
                store.openRenovationSheet()
            } label: {
                HStack(spacing: 5) {
                    Image(systemName: "hammer.fill")
                        .font(.system(size: 14, weight: .bold))
                    if showLabel {
                        Text(GameStrings.text("home.renovate"))
                            .font(RoomTheme.controlFont)
                            .lineLimit(1)
                            .fixedSize()
                    }
                    if incomplete {
                        Text("\(prog.done)/\(prog.total)")
                            .font(RoomTheme.badgeFont)
                            .monospacedDigit()
                            .foregroundStyle(.white)
                            .padding(.horizontal, 6)
                            .padding(.vertical, 1.5)
                            .background(RoomTheme.coral, in: Capsule())
                    }
                }
                .foregroundStyle(RoomTheme.coralDeep)
                .padding(.horizontal, showLabel || incomplete ? 12 : 0)
                .frame(minWidth: 44, minHeight: 44)
                .background(WarmGlassBackground(cornerRadius: 22))
            }
            .buttonStyle(CraftIconBadgeButtonStyle())
            .accessibilityLabel(GameStrings.text("home.renovate"))
            .accessibilityIdentifier("homeRenovateButton")
        }
    }

    @ViewBuilder
    private func decorateButton(showLabel: Bool) -> some View {
        if !store.isDecorating && !store.state.home.furnitureOwned.isEmpty {
            Button {
                store.enterDecorateMode()
            } label: {
                HStack(spacing: 5) {
                    Image(systemName: "paintbrush.pointed.fill")
                        .font(.system(size: 14, weight: .bold))
                    if showLabel {
                        Text(GameStrings.text("home.decorate"))
                            .font(RoomTheme.controlFont)
                            .lineLimit(1)
                            .fixedSize()
                    }
                }
                .foregroundStyle(RoomTheme.coralDeep)
                .padding(.horizontal, showLabel ? 14 : 0)
                .frame(minWidth: 44, minHeight: 44)
                .background(WarmGlassBackground(cornerRadius: 22))
            }
            .buttonStyle(CraftIconBadgeButtonStyle())
            .accessibilityLabel(GameStrings.text("home.decorate"))
            .accessibilityIdentifier("homeDecorateButton")
        }
    }

    private func roomSegmentedPill(inScrollContainer: Bool) -> some View {
        HStack(spacing: 3) {
            ForEach(store.unlockedRooms, id: \.self) { room in
                let selected = store.activeRoom == room
                let hasStrayDot = room == .entrance && store.isStrayPresentAtEntrance
                Button {
                    withAnimation(reduceMotion ? LiquidGlassTokens.reducedFade : LiquidGlassTokens.lensSpring) {
                        store.selectRoom(room)
                    }
                } label: {
                    HStack(spacing: 4) {
                        Text(GameStrings.roomName(room))
                            .font(RoomTheme.controlFont)
                            .lineLimit(1)
                            .fixedSize()
                        if hasStrayDot {
                            Circle()
                                .fill(selected ? Color.white : RoomTheme.coral)
                                .frame(width: 6, height: 6)
                        }
                    }
                    .foregroundStyle(selected ? .white : RoomTheme.ink)
                    .padding(.horizontal, 11)
                    .frame(minHeight: 38)
                    .background {
                        if selected {
                            LiquidGlassLensIndicator(cornerRadius: 19)
                                .liquidGlassMatchedLens(
                                    id: "roomTabLens",
                                    in: roomTabLens,
                                    reduceMotion: reduceMotion
                                )
                        }
                    }
                    .frame(minHeight: 44)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .id(room)
                .accessibilityIdentifier("roomTab_\(room.rawValue)")
            }
        }
        .padding(.horizontal, 4)
        .background {
            if !inScrollContainer {
                WarmGlassBackground(cornerRadius: 24)
            }
        }
        .animation(reduceMotion ? LiquidGlassTokens.reducedFade : LiquidGlassTokens.lensSpring, value: store.activeRoom)
    }

    // MARK: - Unified Sunlit Cedar Bottom Dock

    static func canEnterWorkshopFromHome(tutorialActive: Bool, step: TutorialStep) -> Bool {
        guard tutorialActive else { return true }
        switch step {
        case .gather, .merge, .bringHome:
            return true
        case .meet, .play, .finish, .done:
            return false
        }
    }

    private var canEnterWorkshopFromHome: Bool {
        Self.canEnterWorkshopFromHome(tutorialActive: isTutorial, step: tutorialStep)
    }

    private var floatingBottomDock: some View {
        let progress = store.photoProgress
        return HStack(spacing: 8) {
            if !isTutorial {
                dockNavButton(
                    asset: "ui_diary",
                    symbol: "book.closed.fill",
                    label: GameStrings.text("home.diary"),
                    miniBadge: "\(progress.got)/\(progress.total)"
                ) {
                    store.activeSheet = .diary
                }
                .accessibilityIdentifier("homeDiaryButton")

                dockNavButton(
                    asset: "ui_shop",
                    symbol: "storefront.fill",
                    label: GameStrings.text("home.shop"),
                    miniBadge: store.isNightSaleActive && DiaryThemes.themesUnlocked(store.state) ? GameStrings.text("shop.saleBadge") : nil
                ) {
                    store.activeSheet = .shop
                }
                .accessibilityIdentifier("homeShopButton")
            }

            // Single Recessed Linen Groove for Toys & Food (no multi-layer nested strokes)
            Group {
                if store.state.home.toys.isEmpty && store.state.home.food.isEmpty {
                    if canEnterWorkshopFromHome {
                        Button {
                            store.switchScreen(to: .workshop)
                        } label: {
                            Text(GameStrings.text(isTutorial ? "home.trayEmptyTutorial" : "home.trayEmpty"))
                                .font(RoomTheme.font(11.5, weight: .semibold, relativeTo: .caption1))
                                .foregroundStyle(RoomTheme.secondary)
                                .multilineTextAlignment(.center)
                                .lineLimit(3)
                                .minimumScaleFactor(0.8)
                                .fixedSize(horizontal: false, vertical: true)
                                .padding(.horizontal, 10)
                                .padding(.vertical, 6)
                                .frame(maxWidth: .infinity, minHeight: 62)
                                .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .accessibilityIdentifier("homeEmptyTrayWorkshopButton")
                    } else {
                        Text(GameStrings.text(Self.homeTutorialMessageKey(for: tutorialStep)))
                            .font(RoomTheme.font(11.5, weight: .semibold, relativeTo: .caption1))
                            .foregroundStyle(RoomTheme.secondary)
                            .multilineTextAlignment(.center)
                            .lineLimit(3)
                            .minimumScaleFactor(0.8)
                            .fixedSize(horizontal: false, vertical: true)
                            .padding(.horizontal, 10)
                            .padding(.vertical, 6)
                            .frame(maxWidth: .infinity, minHeight: 62)
                            .accessibilityIdentifier("homeTrayTutorialHint")
                    }
                } else {
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 7) {
                            ForEach(Array(store.state.home.toys.enumerated()), id: \.offset) { idx, toy in
                                trayTile(item: toy.item, durabilityDots: toy.usesLeft) {
                                    store.playWithToy(at: idx)
                                }
                            }
                            ForEach(Array(store.state.home.food.enumerated()), id: \.offset) { idx, food in
                                trayTile(item: food, durabilityDots: nil) {
                                    store.feedCat(at: idx)
                                }
                            }
                        }
                        .padding(.horizontal, 6)
                        .padding(.vertical, 3)
                    }
                    .frame(maxWidth: .infinity, minHeight: 62)
                }
            }
            .background(RoomTheme.recessedLinen, in: RoundedRectangle(cornerRadius: 15, style: .continuous))

            // Hand-painted Craft Box Workshop CTA (matches Workshop's `ui_home` craft idiom)
            Button {
                store.switchScreen(to: .workshop)
            } label: {
                VStack(spacing: 2) {
                    AssetOrSymbol(asset: "gen_toolbox", symbol: "shippingbox.fill", size: 32, tint: .white)
                    Text(GameStrings.text("home.workshop"))
                        .font(RoomTheme.badgeFont)
                        .lineLimit(1)
                        .minimumScaleFactor(0.75)
                }
                .foregroundStyle(.white)
                .padding(.horizontal, 7)
                .frame(minWidth: 68, minHeight: 64)
                .fixedSize(horizontal: true, vertical: false)
                .background {
                    LiquidGlassLensIndicator(
                        cornerRadius: 17,
                        fill: RoomTheme.coral,
                        shadowColor: RoomTheme.coralShadow
                    )
                }
                .overlay {
                    if shouldPulseWorkshopForTutorial && !reduceMotion {
                        RoundedRectangle(cornerRadius: 19, style: .continuous)
                            .stroke(RoomTheme.gold, lineWidth: 2.5)
                            .scaleEffect(idleBreathe ? 1.08 : 1.0)
                            .opacity(idleBreathe ? 0.35 : 0.95)
                    }
                }
            }
            .buttonStyle(CraftIconBadgeButtonStyle())
            .disabled(!canEnterWorkshopFromHome)
            .opacity(canEnterWorkshopFromHome ? 1.0 : 0.48)
            .accessibilityIdentifier("homeWorkshopButton")
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 8)
        .background(WarmGlassBackground(cornerRadius: RoomTheme.Radius.dock))
    }

    private func dockNavButton(asset: String, symbol: String, label: String, miniBadge: String?, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            VStack(spacing: 3) {
                ZStack(alignment: .topTrailing) {
                    AssetOrSymbol(asset: asset, symbol: symbol, size: 32, tint: RoomTheme.ink)
                        .frame(width: 42, height: 38)
                    if let miniBadge {
                        Text(miniBadge)
                            .font(RoomTheme.badgeFont)
                            .monospacedDigit()
                            .foregroundStyle(.white)
                            .lineLimit(1)
                            .fixedSize()
                            .padding(.horizontal, 5)
                            .padding(.vertical, 1)
                            .background(RoomTheme.coral, in: Capsule())
                            .offset(x: 8, y: -5)
                    }
                }
                Text(label)
                    .font(RoomTheme.badgeFont)
                    .foregroundStyle(RoomTheme.ink)
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
            }
            .frame(minWidth: 52, minHeight: 58)
            .contentShape(Rectangle())
        }
        .buttonStyle(CraftIconBadgeButtonStyle())
    }

    private func trayTile(item: MergeItem, durabilityDots: Int?, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            VStack(spacing: 2) {
                Image(item.assetName)
                    .resizable()
                    .scaledToFit()
                    .frame(width: 34, height: 34)
                    .shadow(color: .black.opacity(0.12), radius: 2, y: 1.5)

                Text(GameStrings.itemName(item))
                    .font(RoomTheme.badgeFont)
                    .foregroundStyle(RoomTheme.ink)
                    .lineLimit(1)
                    .minimumScaleFactor(0.72)
            }
            .padding(.horizontal, 4)
            .frame(width: 62, height: 58)
            .background(RoomTheme.paper, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
            .overlay(alignment: .topTrailing) {
                if let uses = durabilityDots {
                    Text(GameStrings.format("home.toyUses", uses))
                        .font(RoomTheme.badgeFont)
                        .monospacedDigit()
                        .foregroundStyle(.white)
                        .padding(.horizontal, 5)
                        .padding(.vertical, 1)
                        .background(RoomTheme.coral, in: Capsule())
                        .offset(x: 3, y: -4)
                }
            }
            .shadow(color: .black.opacity(0.08), radius: 3, y: 1.5)
        }
        .buttonStyle(CraftIconBadgeButtonStyle())
        .accessibilityLabel(durabilityDots.map { GameStrings.itemName(item) + " · " + GameStrings.format("home.toyUses", $0) } ?? GameStrings.itemName(item))
        .accessibilityIdentifier("homeTrayTile_\(item.rawID)")
    }
}

private struct FloatingHeart: Identifiable {
    let id = UUID()
    let offsetX: CGFloat
    let offsetY: CGFloat
    let size: CGFloat
    var rising = false
}

private struct BubbleTail: Shape {
    func path(in rect: CGRect) -> Path {
        var path = Path()
        path.move(to: CGPoint(x: rect.minX, y: rect.minY))
        path.addLine(to: CGPoint(x: rect.maxX, y: rect.minY))
        path.addLine(to: CGPoint(x: rect.midX, y: rect.maxY))
        path.closeSubpath()
        return path
    }
}

private struct RainShimmerOverlay: View {
    var body: some View {
        TimelineView(.animation(minimumInterval: 1.0 / 24.0)) { context in
            let phase = context.date.timeIntervalSinceReferenceDate
            Canvas { ctx, size in
                for i in 0..<18 {
                    let seed = Double(i) * 137.5
                    let x = CGFloat((seed.truncatingRemainder(dividingBy: 100.0) / 100.0)) * size.width
                    let speed = 180.0 + Double(i % 4) * 40.0
                    let y = CGFloat(((phase * speed + seed * 9.0).truncatingRemainder(dividingBy: Double(size.height * 0.52))))
                    var p = Path()
                    p.move(to: CGPoint(x: x, y: y))
                    p.addLine(to: CGPoint(x: x - 5, y: y + 18))
                    ctx.stroke(p, with: .color(.white.opacity(0.22)), lineWidth: 1.1)
                }
            }
        }
    }
}

enum SeasonParticleKind: Equatable {
    case petal
    case firefly
    case leaf
    case snow
    case xmas

    static func resolve(season: Season, light: SceneLight, festivalActive: Bool = false) -> SeasonParticleKind? {
        if festivalActive { return .xmas }
        return switch (season, light) {
        case (.spring, .day): .petal
        case (.summer, .night): .firefly
        case (.autumn, .day): .leaf
        case (.winter, .rain): .snow
        default: nil
        }
    }

    static func isXmasStar(_ index: Int) -> Bool {
        index % 3 == 2
    }

    var periodSeconds: Double {
        switch self {
        case .petal: 9.0
        case .firefly: 6.0
        case .leaf: 8.0
        case .snow, .xmas: 7.0
        }
    }
}

private struct SeasonParticlesOverlay: View {
    let room: RoomID
    let frame: CGRect
    let kind: SeasonParticleKind

    static func supports(room: RoomID) -> Bool {
        room == .livingroom || room == .balcony
    }

    private var areaRect: CGRect {
        switch room {
        case .livingroom:
            return CGRect(
                x: frame.minX,
                y: frame.minY + frame.height * 0.21,
                width: frame.width * 0.255,
                height: frame.height * 0.25
            )
        case .balcony:
            return CGRect(
                x: frame.minX + frame.width * 0.74,
                y: frame.minY + frame.height * 0.24,
                width: frame.width * 0.25,
                height: frame.height * 0.145
            )
        default:
            return .zero
        }
    }

    private static func hash(_ i: Int, salt: Int) -> Double {
        let v = sin(Double(i) * 12.9898 + Double(salt) * 78.233) * 43758.5453
        return v - floor(v)
    }

    var body: some View {
        let area = areaRect
        TimelineView(.animation(minimumInterval: 1.0 / 24.0)) { context in
            let now = context.date.timeIntervalSinceReferenceDate
            Canvas { ctx, _ in
                ctx.clip(to: Path(area))
                for i in 0..<6 {
                    let period = kind.periodSeconds * (0.8 + 0.4 * Self.hash(i, salt: 1))
                    let t = ((now / period) + Self.hash(i, salt: 2)).truncatingRemainder(dividingBy: 1.0)
                    let phase = Self.hash(i, salt: 3) * Double.pi * 2.0

                    if kind == .xmas && SeasonParticleKind.isXmasStar(i) {
                        let x = area.minX + area.width * (0.15 + 0.7 * Self.hash(i, salt: 4))
                        let y = area.minY + area.height * (0.12 + 0.45 * Self.hash(i, salt: 5))
                        let s = max(2.6, frame.width * 0.007)
                        let alpha = 0.35 + 0.65 * max(0, sin(t * .pi * 4 + phase))
                        let glow = CGRect(x: x - s * 1.6, y: y - s * 1.6, width: s * 3.2, height: s * 3.2)
                        ctx.fill(Path(ellipseIn: glow), with: .color(Color(red: 1.0, green: 0.839, blue: 0.471).opacity(alpha * 0.32)))
                        var star = Path()
                        star.move(to: CGPoint(x: x, y: y - s * 1.5))
                        star.addQuadCurve(to: CGPoint(x: x + s * 1.5, y: y), control: CGPoint(x: x, y: y))
                        star.addQuadCurve(to: CGPoint(x: x, y: y + s * 1.5), control: CGPoint(x: x, y: y))
                        star.addQuadCurve(to: CGPoint(x: x - s * 1.5, y: y), control: CGPoint(x: x, y: y))
                        star.addQuadCurve(to: CGPoint(x: x, y: y - s * 1.5), control: CGPoint(x: x, y: y))
                        ctx.fill(star, with: .color(Color(red: 1.0, green: 0.851, blue: 0.541).opacity(alpha)))
                    } else if kind == .firefly {
                        let cx = area.minX + area.width * (0.15 + 0.7 * Self.hash(i, salt: 4))
                        let cy = area.minY + area.height * (0.25 + 0.6 * Self.hash(i, salt: 5))
                        let x = cx + sin(t * .pi * 2 + phase) * area.width * 0.08
                        let y = cy + cos(t * .pi * 4 + phase) * area.height * 0.05
                        let s = max(2.2, frame.width * 0.0055)
                        let alpha = 0.25 + 0.75 * max(0, sin(t * .pi * 3 + phase))
                        let glow = CGRect(x: x - s * 1.8, y: y - s * 1.8, width: s * 3.6, height: s * 3.6)
                        ctx.fill(Path(ellipseIn: glow), with: .color(Color(red: 1.0, green: 0.93, blue: 0.56).opacity(alpha * 0.35)))
                        let core = CGRect(x: x - s, y: y - s, width: s * 2, height: s * 2)
                        ctx.fill(Path(ellipseIn: core), with: .color(Color(red: 1.0, green: 0.96, blue: 0.72).opacity(alpha)))
                    } else {
                        let snowy = kind == .snow || kind == .xmas
                        let drift = snowy ? 0.04 : 0.18
                        let sway = snowy ? 0.03 : 0.05
                        let x0 = area.minX + area.width * (0.1 + 0.9 * Self.hash(i, salt: 4))
                        let fade = min(1.0, min(t / 0.12, (1.0 - t) / 0.12))
                        let base = snowy ? (0.004 + 0.003 * Self.hash(i, salt: 6)) : (kind == .leaf ? 0.013 : 0.011)
                        let s = max(2.0, frame.width * base)
                        let x = x0 - area.width * drift * t + sin(t * .pi * 3 + phase) * area.width * sway
                        let y = area.minY - area.height * 0.05 + area.height * 1.1 * t
                        let angle = phase + t * .pi * 2.0 * (kind == .leaf ? 1.2 : 0.8)
                        let alpha = max(0, fade) * (snowy ? 0.9 : 0.82)

                        var layer = ctx
                        layer.translateBy(x: x, y: y)
                        layer.rotate(by: .radians(angle))
                        switch kind {
                        case .snow, .xmas:
                            let rect = CGRect(x: -s, y: -s, width: s * 2, height: s * 2)
                            layer.fill(Path(ellipseIn: rect), with: .color(.white.opacity(alpha)))
                        case .petal:
                            var p = Path()
                            p.move(to: CGPoint(x: 0, y: -s))
                            p.addCurve(to: CGPoint(x: 0, y: s), control1: CGPoint(x: s * 0.9, y: -s * 0.6), control2: CGPoint(x: s * 0.7, y: s * 0.7))
                            p.addCurve(to: CGPoint(x: 0, y: -s), control1: CGPoint(x: -s * 0.7, y: s * 0.7), control2: CGPoint(x: -s * 0.9, y: -s * 0.6))
                            layer.fill(p, with: .color(Color(red: 0.969, green: 0.765, blue: 0.812).opacity(alpha)))
                        case .leaf:
                            var p = Path()
                            p.move(to: CGPoint(x: 0, y: -s))
                            p.addQuadCurve(to: CGPoint(x: 0, y: s), control: CGPoint(x: s * 0.95, y: 0))
                            p.addQuadCurve(to: CGPoint(x: 0, y: -s), control: CGPoint(x: -s * 0.95, y: 0))
                            layer.fill(p, with: .color(Color(red: 0.918, green: 0.663, blue: 0.251).opacity(alpha)))
                        case .firefly:
                            break
                        }
                    }
                }
            }
        }
    }
}

// MARK: - Cat Eating 2-Frame & 5-Toy Interaction Math & Props (WX PR #68 + PR #72)

struct CatBodyMotion: Equatable, Sendable {
    let dx: CGFloat
    let dy: CGFloat
    let scaleX: CGFloat
    let scaleY: CGFloat
    let rot: Double

    static let identity = CatBodyMotion(dx: 0, dy: 0, scaleX: 1, scaleY: 1, rot: 0)
}

enum CatInteractionMath {
    static let chews: Double = 4.0

    static func clamp01(_ value: Double) -> Double {
        min(1, max(0, value))
    }

    static func easeOut(_ t: Double) -> Double {
        let u = clamp01(t)
        return 1 - (1 - u) * (1 - u)
    }

    static func easeInOut(_ t: Double) -> Double {
        let u = clamp01(t)
        return u < 0.5 ? 2 * u * u : 1 - pow(-2 * u + 2, 2) / 2
    }

    static func lerp(_ a: Double, _ b: Double, _ t: Double) -> Double {
        a + (b - a) * t
    }

    /// Cat on the right side (e.g. Xueqiu at x=0.74) interacts on its left (-1) so props stay on screen.
    static func interactSide(spotX: Double) -> CGFloat {
        spotX > 0.55 ? -1 : 1
    }

    /// 4 chews across `0.16..<0.82`; returns local chew phase in `[0, 1)` or nil outside chewing.
    static func chewPhase(t: Double) -> Double? {
        guard t >= 0.16 && t < 0.82 else { return nil }
        let local = ((t - 0.16) / 0.66) * chews
        return local - floor(local)
    }

    static func pose(kind: CatInteractionKind, item: MergeItem = MergeItem(chain: .cloth, level: 3), t: Double) -> CatHomePose {
        let clamped = clamp01(t)
        switch kind {
        case .play:
            return CatPlayChoreography.frame(item: item, t: clamped, side: 1, catSize: 1).pose
        case .eat:
            if clamped >= 0.82 { return .happy }
            guard let phase = chewPhase(t: clamped) else { return .eat }
            return phase < 0.5 ? .eat1 : .eat2
        }
    }

    static func shouldFlip(kind: CatInteractionKind, item: MergeItem = MergeItem(chain: .cloth, level: 3), t: Double, side: CGFloat) -> Bool {
        let clamped = clamp01(t)
        switch kind {
        case .eat: return clamped < 0.82 && side < 0
        case .play:
            let reversed = CatPlayChoreography.frame(item: item, t: clamped, side: side, catSize: 1).facingReversed
            return reversed ? side > 0 : side < 0
        }
    }

    /// Measured bowl coordinates inside each `*_eat` sprite (u from center, v from bottom edge, w relative width).
    static func eatBowlSpec(cat: CatID, stage: CatGrowthStage) -> (u: CGFloat, v: CGFloat, w: CGFloat) {
        if cat == .xueqiu { return (0.169, -0.253, 0.318) }
        switch stage {
        case .kitten: return (0.174, -0.275, 0.317)
        case .junior: return (0.215, -0.186, 0.215)
        case .adult: return (0.219, -0.230, 0.309)
        }
    }

    /// Anchovy platter pours individual dried anchovies (`food_2`) into the bowl so the wooden tray never flies across the cat's face.
    static func bowlPourItem(_ item: MergeItem) -> MergeItem {
        item == MergeItem(chain: .food, level: 3) ? MergeItem(chain: .food, level: 2) : item
    }

    /// Warm cat meal (`food_4`) clips to an oval scoop of the meal inside its bowl so two bowls don't stack.
    static func isBowlScoop(_ item: MergeItem) -> Bool {
        item == MergeItem(chain: .food, level: 4)
    }

    static func bodyMotion(
        kind: CatInteractionKind,
        item: MergeItem,
        t rawT: Double,
        side: CGFloat,
        catSize: CGFloat
    ) -> CatBodyMotion {
        let t = clamp01(rawT)
        if kind == .eat {
            if let k = chewPhase(t: t) {
                let c = k < 0.5 ? sin(k * 2 * .pi) : 0
                return CatBodyMotion(
                    dx: side * catSize * 0.003 * CGFloat(c),
                    dy: 0,
                    scaleX: CGFloat(1 + 0.006 * c),
                    scaleY: CGFloat(1 - 0.014 * c),
                    rot: Double(side) * 0.02 * c
                )
            }
            if t < 0.16 {
                let k = sin((t / 0.16) * .pi)
                return CatBodyMotion(
                    dx: 0,
                    dy: 0,
                    scaleX: CGFloat(1 + 0.02 * k),
                    scaleY: CGFloat(1 - 0.03 * k),
                    rot: Double(side) * 0.02 * k
                )
            }
            let hop = sin(((t - 0.82) / 0.18) * .pi)
            return CatBodyMotion(
                dx: 0,
                dy: -CGFloat(hop) * catSize * 0.055,
                scaleX: CGFloat(1 - 0.04 * hop),
                scaleY: CGFloat(1 + 0.05 * hop),
                rot: 0
            )
        }

        return CatPlayChoreography.frame(item: item, t: t, side: side, catSize: catSize).motion
    }
}

/// Toy play choreography built from real cat play beats (watch/crouch -> butt-wiggle -> pounce -> land ->
/// paw swats -> happy settle) using dedicated pose frames instead of squashing one leap sprite.
/// All poses face right; `side` (+1 right / -1 left) mirrors offsets and the view flips the sprite.
enum CatPlayChoreography {
    struct Frame: Equatable {
        let pose: CatHomePose
        let motion: CatBodyMotion
        let facingReversed: Bool

        init(pose: CatHomePose, motion: CatBodyMotion, facingReversed: Bool = false) {
            self.pose = pose
            self.motion = motion
            self.facingReversed = facingReversed
        }
    }

    /// Paw-swat beats inside the ball/teaser/garden/cuddle timelines (each swat: paw up then back to crouch).
    static func swatTimes(for style: CatPlayStyle) -> [Double] {
        switch style {
        case .ball, .teaser: return [0.58, 0.74]
        case .cuddle: return [0.24, 0.40, 0.56, 0.72]
        case .garden: return [0.42, 0.60, 0.76]
        case .scratch: return []
        }
    }

    /// Pull-stroke midpoints for the floor scratcher (wood_4): four reach/pull strokes across `0.14..<0.86`.
    static let scratchStrokes = 4
    static let scratchWindow: ClosedRange<Double> = 0.14...0.86

    /// Returns the local stroke phase in `[0, 1)` (0..<0.42 reach, 0.42..<1 pull) or nil outside the window.
    static func scratchPhase(t: Double) -> Double? {
        guard t >= scratchWindow.lowerBound, t < scratchWindow.upperBound else { return nil }
        let span = scratchWindow.upperBound - scratchWindow.lowerBound
        let local = ((t - scratchWindow.lowerBound) / span) * Double(scratchStrokes)
        return local - floor(local)
    }

    static func isTower(_ item: MergeItem) -> Bool {
        item == MergeItem(chain: .wood, level: 5)
    }

    static func frame(item: MergeItem, t rawT: Double, side: CGFloat, catSize cs: CGFloat) -> Frame {
        typealias M = CatInteractionMath
        let t = M.clamp01(rawT)
        let s = Double(side)
        func motion(dx: Double = 0, dy: Double = 0, sx: Double = 1, sy: Double = 1, rot: Double = 0) -> CatBodyMotion {
            CatBodyMotion(dx: cs * CGFloat(dx) * side, dy: cs * CGFloat(dy), scaleX: CGFloat(sx), scaleY: CGFloat(sy), rot: rot * s)
        }
        /// Swat beat: 0.16 long, paw up for the first 60%, back down to `restPose` afterwards.
        func swatFrame(at t: Double, baseDX: Double, times: [Double], restPose: CatHomePose = .playCrouch) -> Frame? {
            for start in times where t >= start - 0.04 && t < start + 0.12 {
                let u = (t - (start - 0.04)) / 0.16
                if u < 0.6 {
                    let k = sin((u / 0.6) * .pi)
                    return Frame(pose: .playSwat, motion: motion(dx: baseDX + 0.03 * k, dy: -0.02 * k, sx: 1 - 0.02 * k, sy: 1 + 0.04 * k, rot: 0.04 * k))
                }
                let k = sin(((u - 0.6) / 0.4) * .pi)
                return Frame(pose: restPose, motion: motion(dx: baseDX, sx: 1 + 0.03 * k, sy: 1 - 0.04 * k))
            }
            return nil
        }

        let style = CatPlayStyle.of(item)
        switch style {
        case .ball, .teaser:
            let isTeaser = style == .teaser
            let leapHeight = isTeaser ? 0.30 : 0.16
            let leapReach = isTeaser ? 0.10 : 0.16
            // 1. Lock on + butt wiggle (crouch, rear shimmies faster as the pounce nears).
            if t < 0.24 {
                let u = t / 0.24
                let settle = M.easeOut(min(1, u / 0.35))
                let wiggle = sin(u * .pi * (4 + 6 * u)) * max(0, (u - 0.3) / 0.7)
                return Frame(pose: .playCrouch, motion: motion(dx: -0.04 * settle, sx: 1 + 0.02 * settle, sy: 1 - 0.03 * settle, rot: 0.03 * wiggle))
            }
            // 2. Pounce arc (low forward pounce for the ball, high upward leap for the dangling teaser).
            if t < 0.46 {
                let u = (t - 0.24) / 0.22
                let arc = sin(u * .pi)
                let tilt = isTeaser ? (0.06 * arc - 0.03) : (0.18 * arc + 0.06)
                return Frame(pose: .play, motion: motion(dx: M.lerp(-0.04, leapReach, M.easeOut(u)), dy: -leapHeight * arc, sx: 1 - 0.04 * arc, sy: 1 + 0.05 * arc, rot: tilt))
            }
            // 3. Landing squash on the toy.
            if t < 0.54 {
                let k = sin(((t - 0.46) / 0.08) * .pi)
                return Frame(pose: .playCrouch, motion: motion(dx: leapReach, sx: 1 + 0.06 * k, sy: 1 - 0.08 * k))
            }
            // 4. Paw swats while easing back toward the start spot.
            if t < 0.86 {
                let base = M.lerp(leapReach, leapReach * 0.55, M.easeInOut((t - 0.54) / 0.32))
                if let swat = swatFrame(at: t, baseDX: base, times: swatTimes(for: style)) { return swat }
                return Frame(pose: .playCrouch, motion: motion(dx: base))
            }
            // 5. Happy settle back home.
            let u = M.easeOut((t - 0.86) / 0.14)
            let hop = sin(u * .pi)
            return Frame(pose: .happy, motion: motion(dx: leapReach * 0.55 * (1 - u), dy: -0.03 * hop))

        case .cuddle:
            // Hug & nuzzle the plush fish tucked between the front paws, kicking with happy squeezed eyes.
            if t < 0.14 {
                let u = M.easeOut(t / 0.14)
                return Frame(pose: .playCrouch, motion: motion(dx: 0.05 * u, dy: -0.02 * sin(u * .pi)))
            }
            if t < 0.86 {
                let rock = sin(((t - 0.14) / 0.72) * .pi * 4)
                let kickBeat = swatTimes(for: .cuddle).first(where: { t >= $0 - 0.04 && t < $0 + 0.10 })
                if let start = kickBeat {
                    let u = (t - (start - 0.04)) / 0.14
                    let k = sin(u * .pi)
                    return Frame(pose: .scratch2, motion: motion(dx: 0.05 + 0.02 * k, dy: -0.015 * k, sx: 1 + 0.04 * k, sy: 1 - 0.05 * k, rot: rock * 0.05 - 0.04 * k))
                }
                return Frame(pose: .playCrouch, motion: motion(dx: 0.05, rot: rock * 0.04))
            }
            let u = M.easeOut((t - 0.86) / 0.14)
            return Frame(pose: .happy, motion: motion(dx: 0.05 * (1 - u)))

        case .scratch where isTower(item):
            // Cat tree: crouch beside the base, leap up onto the top pink perch (x≈0.36, y≈-0.153 -> dy≈-0.50),
            // swat, then turn & hop down.
            let perchDX = 0.36
            let perchDY = -0.50
            if t < 0.18 {
                let u = t / 0.18
                let wiggle = sin(u * .pi * 8) * max(0, (u - 0.4) / 0.6)
                return Frame(pose: .playCrouch, motion: motion(dx: -0.10 * M.easeOut(u), sy: 1 - 0.03 * M.easeOut(u), rot: 0.03 * wiggle))
            }
            if t < 0.40 {
                let u = (t - 0.18) / 0.22
                let e = M.easeInOut(u)
                return Frame(pose: .play, motion: motion(dx: M.lerp(-0.10, perchDX, e), dy: M.lerp(0, perchDY, e) - 0.12 * sin(u * .pi), rot: 0.05 * sin(u * .pi)))
            }
            if t < 0.72 {
                if let swat = swatFrame(at: t, baseDX: perchDX, times: [0.56]) {
                    return Frame(pose: swat.pose, motion: CatBodyMotion(dx: swat.motion.dx, dy: swat.motion.dy + cs * CGFloat(perchDY), scaleX: swat.motion.scaleX, scaleY: swat.motion.scaleY, rot: swat.motion.rot))
                }
                let land = t < 0.46 ? sin(((t - 0.40) / 0.06) * .pi) : 0
                return Frame(pose: t < 0.46 ? .playCrouch : .happy, motion: motion(dx: perchDX, dy: perchDY, sx: 1 + 0.05 * land, sy: 1 - 0.07 * land))
            }
            if t < 0.88 {
                let u = (t - 0.72) / 0.16
                let e = M.easeInOut(u)
                return Frame(
                    pose: .play,
                    motion: motion(dx: M.lerp(perchDX, -0.04, e), dy: M.lerp(perchDY, 0, e) - 0.10 * sin(u * .pi), rot: -0.14 * sin(u * .pi)),
                    facingReversed: true
                )
            }
            let u = (t - 0.88) / 0.12
            let k = sin(u * .pi)
            return Frame(pose: .happy, motion: motion(dx: -0.04 * (1 - u), sx: 1 + 0.04 * k, sy: 1 - 0.05 * k))

        case .scratch:
            // Floor scratcher: step back slightly as the pad lands in front, then four reach/pull scratch strokes.
            if t < scratchWindow.lowerBound {
                let u = M.easeOut(t / scratchWindow.lowerBound)
                return Frame(pose: .happy, motion: motion(dx: M.lerp(-0.08, 0.0, u)))
            }
            if let phase = scratchPhase(t: t) {
                if phase < 0.42 {
                    let k = M.easeOut(phase / 0.42)
                    return Frame(pose: .scratch1, motion: motion(dx: 0.01 + 0.04 * k, dy: -0.008 * k, sx: 1 + 0.03 * k, sy: 1 - 0.02 * k))
                }
                let k = sin(((phase - 0.42) / 0.58) * .pi)
                return Frame(pose: .scratch2, motion: motion(dx: 0.05 - 0.05 * k, dy: 0.014 * k, sx: 1 - 0.03 * k, sy: 1 + 0.03 * k, rot: -0.03 * k))
            }
            let u = M.easeOut((t - scratchWindow.upperBound) / (1 - scratchWindow.upperBound))
            let hop = sin(u * .pi)
            return Frame(pose: .happy, motion: motion(dx: M.lerp(-0.04, 0.0, u), dy: -0.025 * hop))

        case .garden:
            // Sniff the plant up close, then bat playfully at drifting petals/leaves above it.
            if t < 0.36 {
                let u = t / 0.36
                let sniff = sin(u * .pi * 6) * 0.5 + 0.5
                return Frame(pose: .playCrouch, motion: motion(dx: 0.04 * M.easeOut(u) + 0.012 * sniff, sy: 1 - 0.025 * sniff))
            }
            if t < 0.88 {
                if let swat = swatFrame(at: t, baseDX: 0.04, times: swatTimes(for: .garden), restPose: .scratch2) { return swat }
                return Frame(pose: .scratch2, motion: motion(dx: 0.04))
            }
            let u = M.easeOut((t - 0.88) / 0.12)
            return Frame(pose: .happy, motion: motion(dx: 0.04 * (1 - u)))
        }
    }
}

/// Renders the animated food/toy prop & lightweight vector particles (steam, crumbs, hit bursts, scratch arcs, leaves)
/// in the cat's local coordinate space (centered at cat sprite midpoint).
struct CatInteractPropOverlay: View {
    enum Layer { case behind, front }

    let cat: CatID
    let stage: CatGrowthStage
    let kind: CatInteractionKind
    let item: MergeItem
    let t: Double
    let side: CGFloat
    let catSize: CGFloat
    var layer: Layer = .front

    var body: some View {
        ZStack {
            if layer == .behind {
                behindPropLayer
            } else {
                if kind == .eat {
                    eatPropLayer
                } else {
                    playPropLayer
                }
                effectsCanvas
            }
        }
        .frame(width: catSize * 1.9, height: catSize * 1.5)
    }

    private var bowlPoint: (x: CGFloat, y: CGFloat, size: CGFloat) {
        let spec = CatInteractionMath.eatBowlSpec(cat: cat, stage: stage)
        let bx = (side < 0 ? -spec.u : spec.u) * catSize
        let by = (0.5 + spec.v) * catSize
        let propSize = max(24, min(42, spec.w * catSize * 0.62))
        return (bx, by, propSize)
    }

    @ViewBuilder
    private var eatPropLayer: some View {
        let bowl = bowlPoint
        let shown = CatInteractionMath.bowlPourItem(item)
        let isScoop = CatInteractionMath.isBowlScoop(item)
        let fromX = side * catSize * 0.08
        let fromY = catSize * 0.56

        if t < 0.18 {
            let u = t / 0.18
            let e = CatInteractionMath.easeOut(u)
            let x = CGFloat(CatInteractionMath.lerp(Double(fromX), Double(bowl.x), e))
            let y = CGFloat(CatInteractionMath.lerp(Double(fromY), Double(bowl.y - bowl.size * 0.05), e) - sin(u * .pi) * 52)
            let scale = CGFloat(CatInteractionMath.lerp(1.15, 1.0, e))
            let rot = CatInteractionMath.lerp(-Double(side) * 0.28, 0, e)
            foodSprite(shown, size: bowl.size * scale, isScoop: isScoop)
                .rotationEffect(.radians(rot))
                .offset(x: x, y: y)
        } else if t < 0.30 {
            let u = (t - 0.18) / 0.12
            let squash = sin(min(1, u * 2) * .pi) * 0.18
            let sink = CatInteractionMath.easeInOut(u)
            let y = bowl.y - bowl.size * 0.05 + bowl.size * 0.25 * CGFloat(sink)
            foodSprite(shown, size: max(1, bowl.size * CGFloat(1 - sink)), isScoop: isScoop)
                .scaleEffect(x: CGFloat(1 + squash), y: CGFloat(1 - squash))
                .opacity(1 - sink * 0.5)
                .offset(x: bowl.x, y: y)
        }
    }

    @ViewBuilder
    private func foodSprite(_ food: MergeItem, size: CGFloat, isScoop: Bool) -> some View {
        if isScoop {
            Image(food.assetName)
                .resizable()
                .scaledToFit()
                .frame(width: size * 1.85, height: size * 1.85)
                .offset(y: size * 0.04)
                .frame(width: size * 0.9, height: size * 0.52)
                .clipShape(Ellipse())
        } else {
            Image(food.assetName)
                .resizable()
                .scaledToFit()
                .frame(width: size, height: size)
        }
    }

    @ViewBuilder
    private var playPropLayer: some View {
        let style = CatPlayStyle.of(item)
        let propSize = max(34, min(50, catSize * 0.34))

        switch style {
        case .ball:
            let state = CatPlayPropPath.ball(t: t, side: side, catSize: catSize, propSize: propSize)
            Image(item.assetName)
                .resizable()
                .scaledToFit()
                .frame(width: propSize, height: propSize)
                .scaleEffect(x: state.sx, y: state.sy, anchor: .bottom)
                .rotationEffect(.radians(state.rot))
                .opacity(state.alpha)
                .offset(x: state.x, y: state.y)

        case .teaser:
            let state = CatPlayPropPath.teaser(t: t, side: side, catSize: catSize)
            Image(item.assetName)
                .resizable()
                .scaledToFit()
                .frame(width: propSize * 1.05, height: propSize * 1.05)
                .rotationEffect(.radians(state.rot))
                .opacity(state.alpha)
                .offset(x: state.x, y: state.y)

        case .cuddle:
            let holdX = side * catSize * 0.31
            let holdY = catSize * 0.30
            let state: (x: CGFloat, y: CGFloat, rot: Double, sx: CGFloat, sy: CGFloat, alpha: Double) = {
                if t < 0.14 {
                    let u = t / 0.14
                    let e = CatInteractionMath.easeOut(u)
                    return (
                        holdX,
                        CGFloat(CatInteractionMath.lerp(Double(holdY - catSize * 0.14), Double(holdY), e)),
                        CatInteractionMath.lerp(-Double(side) * 0.25, 0, e), 1, 1, min(1, u * 1.4)
                    )
                } else if t < 0.86 {
                    // Plush fish squishes and rocks between the front paws on each bunny-kick beat.
                    let kick = CatPlayChoreography.swatTimes(for: .cuddle)
                        .map { start -> Double in
                            let u = (t - (start - 0.04)) / 0.14
                            return (u > 0 && u < 1) ? sin(u * .pi) : 0
                        }
                        .max() ?? 0
                    let rock = sin(((t - 0.14) / 0.72) * .pi * 4)
                    return (
                        holdX + side * CGFloat(kick) * catSize * 0.04,
                        holdY - CGFloat(kick) * 4,
                        rock * 0.14 + Double(side) * kick * 0.22,
                        CGFloat(1 - 0.10 * kick),
                        CGFloat(1 + 0.10 * kick),
                        1
                    )
                } else {
                    return (holdX, holdY, 0, 1, 1, max(0, 1 - (t - 0.86) / 0.14))
                }
            }()
            Image(item.assetName)
                .resizable()
                .scaledToFit()
                .frame(width: propSize * 1.05, height: propSize * 1.05)
                .scaleEffect(x: state.sx, y: state.sy)
                .rotationEffect(.radians(state.rot))
                .opacity(state.alpha)
                .offset(x: state.x, y: state.y)

        case .scratch:
            // Scratcher / cat tree render BEHIND the cat (see `behindPropLayer`) so paws sit on top.
            EmptyView()

        case .garden:
            let targetX = side * catSize * 0.42
            let targetY = catSize * 0.28
            let state: (x: CGFloat, y: CGFloat, rot: Double, alpha: Double) = {
                if t < 0.14 {
                    let u = t / 0.14
                    let e = CatInteractionMath.easeOut(u)
                    return (
                        targetX,
                        CGFloat(CatInteractionMath.lerp(Double(targetY - catSize * 0.10), Double(targetY), e)),
                        0, min(1, u * 1.4)
                    )
                } else if t < 0.88 {
                    let bump = CatPlayChoreography.swatTimes(for: .garden)
                        .map { start -> Double in
                            let u = (t - start) / 0.14
                            return (u > 0 && u < 1) ? sin(u * .pi) : 0
                        }
                        .max() ?? 0
                    return (targetX, targetY, sin(t * .pi * 4) * 0.05 + Double(side) * bump * 0.16, 1)
                } else {
                    return (targetX, targetY, 0, max(0, 1 - (t - 0.88) / 0.12))
                }
            }()
            Image(item.assetName)
                .resizable()
                .scaledToFit()
                .frame(width: propSize, height: propSize)
                .rotationEffect(.radians(state.rot))
                .opacity(state.alpha)
                .offset(x: state.x, y: state.y)
        }
    }

    /// Large furniture-like toys (floor scratcher, cat tree) sit on the floor behind the cat.
    @ViewBuilder
    private var behindPropLayer: some View {
        if kind == .play, CatPlayStyle.of(item) == .scratch {
            let geo = CatPlayPropPath.scratchProp(item: item, t: t, side: side, catSize: catSize)
            Image(item.assetName)
                .resizable()
                .scaledToFit()
                .frame(width: geo.size, height: geo.size)
                .scaleEffect(x: side < 0 ? -1 : 1, y: 1)
                .scaleEffect(x: geo.sx, y: geo.sy, anchor: .bottom)
                .opacity(geo.alpha)
                .offset(x: geo.x, y: geo.y)
        }
    }

    private var effectsCanvas: some View {
        Canvas { ctx, size in
            let midX = size.width / 2
            let midY = size.height / 2

            if kind == .eat {
                let bowl = bowlPoint
                let bx = midX + bowl.x
                let by = midY + bowl.y

                // Steam rising off warm cat meal (food_4)
                if item == MergeItem(chain: .food, level: 4) && t >= 0.18 && t < 0.80 {
                    let fade = min(1, (t - 0.18) / 0.10) * min(1, (0.80 - t) / 0.14)
                    for ox in [-7.0, 7.0] {
                        let phase = t * 10 + ox
                        let oxCG = CGFloat(ox)
                        let riseCG = CGFloat(((t * 2.2 + (ox > 0 ? 0.5 : 0)).truncatingRemainder(dividingBy: 1)) * 12)
                        let swayCG = CGFloat(sin(phase))
                        let baseY = by - bowl.size * 0.35 - riseCG
                        var p = Path()
                        p.move(to: CGPoint(x: bx + oxCG, y: baseY))
                        p.addQuadCurve(
                            to: CGPoint(x: bx + oxCG - swayCG * 3, y: baseY - 16),
                            control: CGPoint(x: bx + oxCG + swayCG * 4, y: baseY - 8)
                        )
                        ctx.stroke(p, with: .color(.white.opacity(0.75 * fade)), lineWidth: 2)
                    }
                }

                // Chew crumbs + cake sparkles
                let crumbColors: [Color] = item == MergeItem(chain: .food, level: 5)
                    ? [Color(red: 0.97, green: 0.65, blue: 0.73), Color(red: 1, green: 0.82, blue: 0.4), Color(red: 1, green: 0.95, blue: 0.84)]
                    : [Color(red: 0.90, green: 0.64, blue: 0.30), Color(red: 0.83, green: 0.48, blue: 0.20), Color(red: 0.97, green: 0.84, blue: 0.58)]
                for k in 0..<4 {
                    let at = 0.16 + ((Double(k) + 0.5) / 4.0) * 0.66
                    let ct = (t - at) / 0.16
                    if ct > 0 && ct < 1 {
                        drawCrumbs(in: &ctx, cx: bx - side * bowl.size * 0.2, cy: by - 2, t: ct, seed: k, colors: crumbColors, spread: 0.55)
                        if item == MergeItem(chain: .food, level: 5) {
                            drawSparkle(in: &ctx, cx: bx + CGFloat(Double(k) - 1.5) * 10, cy: by - 12 - CGFloat(ct) * 18, r: CGFloat(5 * (1 - ct * 0.4)), color: Color(red: 1, green: 0.78, blue: 0.28).opacity(1 - ct))
                        }
                    }
                }

                // Happy hearts & sparkle after eating (t >= 0.78)
                if t >= 0.78 {
                    let ht = CatInteractionMath.easeOut((t - 0.78) / 0.22)
                    let fade = 1 - max(0, (ht - 0.55) / 0.45)
                    drawMiniHeart(in: &ctx, cx: midX + side * catSize * 0.14, cy: midY - catSize * 0.28 - CGFloat(ht) * 24, s: 7.5, color: RoomTheme.heartPink.opacity(fade))
                    drawMiniHeart(in: &ctx, cx: midX - side * catSize * 0.16, cy: midY - catSize * 0.20 - CGFloat(ht) * 18, s: 5.5, color: RoomTheme.heartPink.opacity(fade * 0.85))
                    drawSparkle(in: &ctx, cx: midX + side * catSize * 0.24, cy: midY - catSize * 0.34 - CGFloat(ht) * 14, r: 6, color: Color(red: 1, green: 0.78, blue: 0.31).opacity(fade))
                }
                return
            }

            let style = CatPlayStyle.of(item)
            let gold = Color(red: 1, green: 0.8, blue: 0.3)
            switch style {
            case .ball:
                let propSize = max(34, min(50, catSize * 0.34))
                for hitAt in [0.46] + CatPlayChoreography.swatTimes(for: .ball) {
                    let ht = (t - hitAt) / 0.20
                    if ht > 0 && ht < 1 {
                        let ball = CatPlayPropPath.ball(t: hitAt, side: side, catSize: catSize, propSize: propSize)
                        let hx = midX + ball.x
                        let hy = midY + ball.y - propSize * 0.3
                        let e = CatInteractionMath.easeOut(ht)
                        drawSparkle(in: &ctx, cx: hx + side * CGFloat(14 * e), cy: hy - CGFloat(16 * e), r: CGFloat(7 * (1 - ht * 0.3)), color: gold.opacity(1 - ht))
                        drawSparkle(in: &ctx, cx: hx - side * CGFloat(10 * e), cy: hy - CGFloat(10 * e), r: CGFloat(5 * (1 - ht * 0.3)), color: RoomTheme.coral.opacity(1 - ht))
                    }
                }
            case .teaser:
                for hitAt in [0.36] + CatPlayChoreography.swatTimes(for: .teaser) {
                    let ht = (t - hitAt) / 0.20
                    if ht > 0 && ht < 1 {
                        let wand = CatPlayPropPath.teaser(t: hitAt, side: side, catSize: catSize)
                        let e = CatInteractionMath.easeOut(ht)
                        drawSparkle(in: &ctx, cx: midX + wand.x + side * CGFloat(12 * e), cy: midY + wand.y - CGFloat(12 * e), r: CGFloat(6 * (1 - ht * 0.3)), color: gold.opacity(1 - ht))
                    }
                }
            case .cuddle:
                let holdX = midX + side * catSize * 0.34
                let holdY = midY + catSize * 0.18
                for k in 0..<3 {
                    let ht = (t - (0.22 + Double(k) * 0.2)) / 0.34
                    if ht > 0 && ht < 1 {
                        let e = CatInteractionMath.easeOut(ht)
                        let hx = holdX + CGFloat(k - 1) * 15 + CGFloat(sin(ht * .pi * 2) * 5)
                        let hy = holdY - 14 - CGFloat(e) * 32
                        drawMiniHeart(in: &ctx, cx: hx, cy: hy, s: CGFloat(6.5 - Double(k) * 0.6), color: RoomTheme.heartPink.opacity(1 - ht))
                    }
                }
            case .scratch where CatPlayChoreography.isTower(item):
                for (hitAt, dy) in [(0.40, -0.20), (0.56, -0.40)] {
                    let ht = (t - hitAt) / 0.20
                    if ht > 0 && ht < 1 {
                        let e = CatInteractionMath.easeOut(ht)
                        let hx = midX + side * catSize * 0.48
                        let hy = midY + catSize * CGFloat(dy)
                        drawSparkle(in: &ctx, cx: hx + side * CGFloat(10 * e), cy: hy - CGFloat(12 * e), r: CGFloat(6 * (1 - ht * 0.3)), color: gold.opacity(1 - ht))
                    }
                }
            case .scratch:
                // Claw streaks + cardboard flakes right under the front paws on every pull stroke.
                let pad = CatPlayPropPath.scratchProp(item: item, t: t, side: side, catSize: catSize)
                let tx = midX + pad.x - side * pad.size * 0.05
                let ty = midY + pad.y + pad.size * 0.04
                let window = CatPlayChoreography.scratchWindow
                let stroke = (window.upperBound - window.lowerBound) / Double(CatPlayChoreography.scratchStrokes)
                for k in 0..<CatPlayChoreography.scratchStrokes {
                    let pullStart = window.lowerBound + (Double(k) + 0.42) * stroke
                    let kt = (t - pullStart) / (stroke * 0.92)
                    if kt > 0 && kt < 1 {
                        let alpha = sin(kt * .pi)
                        let drag = CGFloat(CatInteractionMath.easeOut(min(1, kt * 1.6)))
                        for i in -1...1 {
                            let ox = tx + CGFloat(i) * 7
                            let oy = ty + CGFloat(i) * 2.5
                            var p = Path()
                            p.move(to: CGPoint(x: ox + side * 12, y: oy - 3))
                            p.addLine(to: CGPoint(x: ox + side * (12 - 22 * drag), y: oy + 2))
                            ctx.stroke(p, with: .color(Color(red: 0.50, green: 0.33, blue: 0.19).opacity(alpha * 0.85)), style: StrokeStyle(lineWidth: 2.4, lineCap: .round))
                            ctx.stroke(p, with: .color(Color(red: 1.0, green: 0.96, blue: 0.86).opacity(alpha * 0.95)), style: StrokeStyle(lineWidth: 1.3, lineCap: .round))
                        }
                        drawCrumbs(in: &ctx, cx: tx - side * 8, cy: ty - 2, t: kt, seed: k, colors: [Color(red: 0.94, green: 0.82, blue: 0.62), Color(red: 0.80, green: 0.58, blue: 0.34), Color(red: 1.0, green: 0.93, blue: 0.78)], spread: 0.85)
                    }
                }
            case .garden:
                let tx = midX + side * catSize * 0.42
                let ty = midY + catSize * 0.16
                let leafColors: [Color] = item.level == 3
                    ? [Color(red: 0.42, green: 0.75, blue: 0.45), Color(red: 0.60, green: 0.86, blue: 0.58)]
                    : [Color(red: 0.93, green: 0.58, blue: 0.70), Color(red: 0.98, green: 0.80, blue: 0.44), Color(red: 0.56, green: 0.84, blue: 0.58)]
                for k in 0..<6 {
                    let pt = (t - (0.20 + Double(k) * 0.10)) / 0.46
                    if pt > 0 && pt < 1 {
                        let e = CatInteractionMath.easeOut(pt)
                        let px = CGFloat(CatInteractionMath.lerp(Double(tx), Double(midX + side * catSize * 0.34 + CGFloat(k - 2) * 10), e) + sin(pt * .pi * 2.5 + Double(k)) * 10)
                        let py = ty - 12 - CGFloat(e) * (catSize * 0.48)
                        var leaf = ctx
                        leaf.translateBy(x: px, y: py)
                        leaf.rotate(by: .radians(pt * 3.2 + Double(k)))
                        leaf.fill(Path(ellipseIn: CGRect(x: -5.5, y: -3, width: 11, height: 6)), with: .color(leafColors[k % leafColors.count].opacity(1 - pt * 0.85)))
                    }
                }
            }
        }
    }

    private func drawCrumbs(in ctx: inout GraphicsContext, cx: CGFloat, cy: CGFloat, t: Double, seed: Int, colors: [Color], spread: Double) {
        let alpha = max(0, 1 - t)
        for i in 0..<4 {
            let angle = -.pi * (0.18 + ((Double(i) + Double(seed % 2) * 0.35) / 4.0) * 0.64)
            let speed = Double(22 + ((i * 7 + seed * 5) % 14)) * spread
            let px = cx + CGFloat(cos(angle) * speed * t)
            let py = cy + CGFloat(sin(angle) * speed * t + 28 * t * t)
            let rad = CGFloat((2.2 + Double(i % 2) * 0.9) * (1 - t * 0.4))
            ctx.fill(Path(ellipseIn: CGRect(x: px - rad, y: py - rad, width: rad * 2, height: rad * 2)), with: .color(colors[(i + seed) % colors.count].opacity(alpha)))
        }
    }

    private func drawSparkle(in ctx: inout GraphicsContext, cx: CGFloat, cy: CGFloat, r: CGFloat, color: Color) {
        guard r > 0.5 else { return }
        var p = Path()
        p.move(to: CGPoint(x: cx, y: cy - r))
        p.addQuadCurve(to: CGPoint(x: cx + r, y: cy), control: CGPoint(x: cx + r * 0.18, y: cy - r * 0.18))
        p.addQuadCurve(to: CGPoint(x: cx, y: cy + r), control: CGPoint(x: cx + r * 0.18, y: cy + r * 0.18))
        p.addQuadCurve(to: CGPoint(x: cx - r, y: cy), control: CGPoint(x: cx - r * 0.18, y: cy + r * 0.18))
        p.addQuadCurve(to: CGPoint(x: cx, y: cy - r), control: CGPoint(x: cx - r * 0.18, y: cy - r * 0.18))
        ctx.fill(p, with: .color(color))
    }

    private func drawMiniHeart(in ctx: inout GraphicsContext, cx: CGFloat, cy: CGFloat, s: CGFloat, color: Color) {
        var p = Path()
        p.move(to: CGPoint(x: cx, y: cy + s * 0.35))
        p.addCurve(to: CGPoint(x: cx, y: cy - s * 0.4), control1: CGPoint(x: cx - s, y: cy - s * 0.3), control2: CGPoint(x: cx - s * 0.9, y: cy - s))
        p.addCurve(to: CGPoint(x: cx, y: cy + s * 0.35), control1: CGPoint(x: cx + s * 0.9, y: cy - s), control2: CGPoint(x: cx + s, y: cy - s * 0.3))
        ctx.fill(p, with: .color(color))
    }
}


/// Shared prop trajectories so the toy sprite, hit sparkles, and cat choreography stay in sync.
enum CatPlayPropPath {
    typealias PropState = (x: CGFloat, y: CGFloat, rot: Double, sx: CGFloat, sy: CGFloat, alpha: Double)

    /// Ball rolls in, cat pounces onto it (t≈0.46), then pops it up into two raised-paw swats before it rolls away.
    static func ball(t: Double, side: CGFloat, catSize cs: CGFloat, propSize: CGFloat) -> PropState {
        typealias M = CatInteractionMath
        let groundY = cs * 0.34 - propSize * 0.36
        func x(_ v: Double) -> Double { v * Double(cs) }
        var px: Double
        var lift: Double = 0
        var sx: CGFloat = 1
        var sy: CGFloat = 1
        var alpha = 1.0
        if t < 0.24 {
            // Rolls in from the side and settles right in front of the crouching cat.
            px = M.lerp(x(0.76), x(0.46), M.easeOut(t / 0.24))
            alpha = min(1, t / 0.08)
        } else if t < 0.46 {
            px = x(0.46) + sin(((t - 0.24) / 0.22) * .pi * 2) * 1.5
        } else if t < 0.54 {
            let u = (t - 0.46) / 0.08
            let press = sin(u * .pi)
            sx = CGFloat(1 + 0.22 * press)
            sy = CGFloat(1 - 0.22 * press)
            px = x(0.46)
        } else if t < 0.70 {
            // Pops up right into the raised paw at t≈0.58, then arcs out and bounces back toward the cat.
            let u = (t - 0.54) / 0.16
            if u < 0.45 {
                let k = u / 0.45
                px = M.lerp(x(0.46), x(0.56), M.easeOut(k))
                lift = sin(k * .pi) * 0.25
            } else {
                let k = (u - 0.45) / 0.55
                px = M.lerp(x(0.56), x(0.44), M.easeInOut(k))
                lift = sin(k * .pi) * 0.08
            }
        } else if t < 0.80 {
            // Second pop-up right into the raised paw at t≈0.74.
            let u = (t - 0.70) / 0.10
            px = M.lerp(x(0.44), x(0.54), M.easeOut(u))
            lift = sin(u * .pi) * 0.22
        } else {
            // Skips away cleanly inside the overlay bounds and fades out as the cat settles.
            let u = min(1, (t - 0.80) / 0.14)
            px = M.lerp(x(0.54), x(0.76), M.easeOut(u))
            lift = sin(u * .pi) * 0.09
            alpha = t > 0.84 ? max(0, 1 - (t - 0.84) / 0.10) : 1
        }
        let xPx = CGFloat(px) * side
        let rot = Double(xPx) / Double(max(1, propSize * 0.5))
        return (xPx, groundY - CGFloat(lift) * cs, rot, sx, sy, alpha)
    }

    /// Feather teaser dangled from above: high for the pounce hit, then lowered for the paw swats.
    static func teaser(t: Double, side: CGFloat, catSize cs: CGFloat) -> PropState {
        typealias M = CatInteractionMath
        let enter = t < 0.14 ? M.easeOut(t / 0.14) : 1
        let fadeIn = min(1, t / 0.10)
        let exit = t > 0.84 ? max(0, 1 - (t - 0.84) / 0.10) : 1
        let lower = t < 0.46 ? 0 : (t < 0.56 ? M.easeInOut((t - 0.46) / 0.10) : 1)
        let hits = [0.36] + CatPlayChoreography.swatTimes(for: .teaser)
        let jerk = hits.map { start -> Double in
            let u = (t - start) / 0.14
            return (u > 0 && u < 1) ? sin(u * .pi) : 0
        }.max() ?? 0
        let sway = sin(t * .pi * 5) * 0.02
        let hx = M.lerp(0.32, 0.42, lower) + sway + 0.06 * jerk
        let hy = M.lerp(-0.35, -0.15, lower) - 0.05 * jerk + cos(t * .pi * 5) * 0.012
        let x = CGFloat(hx) * cs * side
        let y = CGFloat(M.lerp(-0.56, hy, enter)) * cs
        let rot = -Double(side) * 0.15 + sway * 0.6 + Double(side) * 0.45 * jerk
        return (x, y, rot, 1, 1, fadeIn * exit)
    }

    /// Floor scratcher (wood_4) sits under the outstretched paws; the cat tree (wood_5) stands beside the cat.
    static func scratchProp(item: MergeItem, t: Double, side: CGFloat, catSize cs: CGFloat) -> (x: CGFloat, y: CGFloat, size: CGFloat, sx: CGFloat, sy: CGFloat, alpha: Double) {
        let floorY = cs * 0.40
        let appear = min(1, t / 0.10)
        let alpha = t > 0.90 ? max(0, 1 - (t - 0.90) / 0.10) : appear
        let drop = (1 - CatInteractionMath.easeOut(appear)) * Double(cs) * 0.06
        if CatPlayChoreography.isTower(item) {
            let size = cs * 1.06
            // Base sits on the floor; tall pink top perch aligns under dx = 0.33, dy = -0.35.
            return (side * cs * 0.44, floorY - size * 0.34 - CGFloat(drop), size, 1, 1, alpha)
        }
        let size = cs * 0.68
        var squish: CGFloat = 0
        var pullShift: CGFloat = 0
        if let phase = CatPlayChoreography.scratchPhase(t: t), phase >= 0.42 {
            let k = CGFloat(sin(((phase - 0.42) / 0.58) * .pi))
            squish = k * 0.035
            pullShift = k * cs * 0.018
        }
        return (side * cs * 0.38 - side * pullShift, cs * 0.275 - CGFloat(drop), size, 1 + squish, 1 - squish, alpha)
    }
}

/// Falls back to the closest legacy pose if a new play frame isn't bundled for a cat variant,
/// so a missing sprite can never render as an empty image.
enum CatPlayFrameAssets {
    private static let fallbacks: [(suffix: String, legacy: String)] = [
        ("_play_crouch", "_happy"),
        ("_play_swat", "_play"),
        ("_scratch_1", "_happy"),
        ("_scratch_2", "_happy"),
    ]

    @MainActor private static var cache: [String: String] = [:]

    /// The legacy kitten / Xueqiu leap sprites were drawn much smaller and higher in their 720×720 canvas
    /// than every other pose; scale them up and shift their baseline down so `play_crouch -> play` takes off
    /// smoothly from the floor without shrinking or teleporting upward on the first leap frame.
    static func poseScale(_ name: String) -> CGFloat {
        name == "cat_play" || name == "cat_xueqiu_play" ? 1.3 : 1
    }

    static func poseOffsetY(_ name: String, catSize: CGFloat) -> CGFloat {
        switch name {
        case "cat_play": return catSize * 0.188
        case "cat_xueqiu_play": return catSize * 0.212
        default: return 0
        }
    }

    @MainActor
    static func resolved(_ name: String) -> String {
        if let hit = cache[name] { return hit }
        var result = name
        if let rule = fallbacks.first(where: { name.hasSuffix($0.suffix) }), UIImage(named: name) == nil {
            result = String(name.dropLast(rule.suffix.count)) + rule.legacy
        }
        cache[name] = result
        return result
    }
}
