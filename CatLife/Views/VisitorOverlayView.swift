import SwiftUI
import UIKit
import CatGameCore

// MARK: - Friend Room Visit Full-Screen Overlay (v1.2.0 M4 / PR C)

struct VisitorOverlayView: View {
    @Bindable var store: DiaryAppStore
    let session: DiaryAppStore.VisitSession

    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var showingReplySheet = false
    @State private var happyBounce = false
    @State private var heartBurstToken = 0

    private var friendSnapshot: HomeVisitSnapshot { session.card.homeSnapshot }

    private var stageSnapshot: RoomStageSnapshotData {
        let light = store.sceneLight
        let room = session.selectedRoom
        let stage = CatGrowthStage.stage(forLevel: friendSnapshot.level)
        let catPose: CatHomePose = session.isShowingHappyPose
            ? .happy
            : (light == .night ? .sleep : .idle)
        let xqPose: CatHomePose = light == .night ? .sleep : .idle
        let showsXueqiu = friendSnapshot.hasXueqiu && (room == friendSnapshot.initialRoom || room == .livingroom) && room != .entrance
        return RoomStageSnapshotData(
            room: room,
            light: light,
            activeSkin: friendSnapshot.activeSkin,
            placedFurniture: RoomStageSkinMath.sortedRoomFurniture(friendSnapshot.placedFurniture(in: room), in: room),
            xiaojuStage: stage,
            xiaojuPose: catPose,
            showsXueqiu: showsXueqiu,
            xueqiuPose: xqPose,
            renovation: room == .loft ? friendSnapshot.loftRenovation : nil
        )
    }

    var body: some View {
        let snap = stageSnapshot
        let rooms = friendSnapshot.availableRooms
        let isNewPlayer = store.state.tutorialActive

        ZStack {
            // Full-bleed room canvas + interactive cat hitbox sharing the exact same coordinate space
            GeometryReader { stageGeo in
                let catRect = RoomStageSnapshotView.primaryCatRect(for: snap, in: stageGeo.size)
                let catSize = catRect.width

                ZStack {
                    RoomStageSnapshotView(data: snap)

                    // Interactive tap target over friend's Marmalade (zero cooldown, zero save mutation)
                    ZStack {
                        Button {
                            triggerPetAnimation()
                        } label: {
                            Color.clear
                                .frame(width: max(44, catSize * 0.84), height: max(44, catSize * 0.84))
                                .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel(GameStrings.text("visitor.petA11y"))
                        .accessibilityIdentifier("visitorCatButton")

                        if heartBurstToken > 0 && !reduceMotion {
                            VisitorHeartBurstView(token: heartBurstToken)
                                .offset(y: -catSize * 0.36)
                                .allowsHitTesting(false)
                                .accessibilityHidden(true)
                        }

                        if session.showsPurrBubble {
                            Text(GameStrings.text("visitor.purrBubble"))
                                .font(RoomTheme.font(13, weight: .heavy, relativeTo: .footnote, maxScale: 1.25))
                                .foregroundStyle(RoomTheme.ink)
                                .padding(.horizontal, 12)
                                .padding(.vertical, 6)
                                .background(RoomTheme.paper, in: Capsule())
                                .overlay(Capsule().strokeBorder(RoomTheme.wood.opacity(0.85), lineWidth: 1.2))
                                .shadow(color: .black.opacity(0.12), radius: 6, y: 3)
                                .offset(y: -catSize * 0.62)
                                .allowsHitTesting(false)
                                .accessibilityIdentifier("visitorPurrBubble")
                        }
                    }
                    .scaleEffect(happyBounce && !reduceMotion ? 1.05 : 1.0)
                    .position(x: catRect.midX, y: catRect.midY)
                }
                .frame(width: stageGeo.size.width, height: stageGeo.size.height)
            }
            .ignoresSafeArea()

            // Top HUD + Room Switcher + Bottom Action Bar inside Safe Area
            // Match HomeView's floating HUD cap (`...xxxLarge`) so room art & Marmalade's face stay visible and tappable on SE screens under AX5.
            VStack(spacing: 10) {
                visitorTopHeader
                    .frame(maxWidth: 520)

                if rooms.count > 1 {
                    visitorRoomTabs(rooms)
                        .frame(maxWidth: 520)
                }

                Spacer(minLength: 0)

                visitorBottomBar(isNewPlayer: isNewPlayer)
                    .frame(maxWidth: 520)
            }
            .dynamicTypeSize(...DynamicTypeSize.xxxLarge)
            .padding(.horizontal, 14)
            .padding(.top, 8)
            .padding(.bottom, 12)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .sheet(isPresented: $showingReplySheet) {
            VisitorReplySheetView(store: store, friendVisitID: session.card.senderID)
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("visitorOverlayRoot")
    }

    private var visitorTopHeader: some View {
        Group {
            if dynamicTypeSize.isAccessibilitySize {
                VStack(alignment: .leading, spacing: 6) {
                    visitorBadgePill
                    Text(GameStrings.format("visitor.headerTitle", friendSnapshot.level))
                        .font(RoomTheme.font(14, weight: .heavy, relativeTo: .subheadline, maxScale: 1.28))
                        .foregroundStyle(RoomTheme.ink)
                        .fixedSize(horizontal: false, vertical: true)
                    visitorDiaryLabel
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            } else {
                HStack(alignment: .center, spacing: 8) {
                    visitorBadgePill
                    Text(GameStrings.format("visitor.headerTitle", friendSnapshot.level))
                        .font(RoomTheme.font(14, weight: .heavy, relativeTo: .subheadline, maxScale: 1.28))
                        .foregroundStyle(RoomTheme.ink)
                        .lineLimit(2)
                        .minimumScaleFactor(0.85)
                    Spacer(minLength: 4)
                    visitorDiaryLabel
                }
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
        .background(RoomTheme.paper.opacity(0.96), in: RoundedRectangle(cornerRadius: 18, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 18, style: .continuous)
                .strokeBorder(RoomTheme.wood.opacity(0.85), lineWidth: 1.2)
        )
        .shadow(color: .black.opacity(0.14), radius: 10, y: 4)
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("visitorHeaderBar")
    }

    private var visitorBadgePill: some View {
        Text(GameStrings.text("visitor.badge"))
            .font(RoomTheme.font(12, weight: .heavy, relativeTo: .caption1, maxScale: 1.28))
            .foregroundStyle(.white)
            .lineLimit(1)
            .fixedSize(horizontal: true, vertical: false)
            .padding(.horizontal, 10)
            .padding(.vertical, 4)
            .background(RoomTheme.coral, in: Capsule())
            .accessibilityIdentifier("visitorBadge")
    }

    private var visitorDiaryLabel: some View {
        Text(GameStrings.format("visitor.headerDiary", friendSnapshot.photos, DiaryMilestones.corePhotoTotal))
            .font(RoomTheme.font(13, weight: .heavy, relativeTo: .footnote, maxScale: 1.28))
            .monospacedDigit()
            .foregroundStyle(RoomTheme.coralDeep)
            .lineLimit(1)
    }

    private func visitorRoomTabs(_ rooms: [RoomID]) -> some View {
        ScrollViewReader { proxy in
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 6) {
                    ForEach(rooms, id: \.self) { room in
                        let active = session.selectedRoom == room
                        Button {
                            store.selectVisitRoom(room)
                        } label: {
                            Text(GameStrings.roomName(room))
                                .font(RoomTheme.font(13.5, weight: .heavy, relativeTo: .footnote, maxScale: 1.28))
                                .foregroundStyle(active ? .white : RoomTheme.ink)
                                .lineLimit(1)
                                .padding(.horizontal, 14)
                                .frame(minHeight: 38)
                                .background(active ? RoomTheme.coral : RoomTheme.paper.opacity(0.92), in: Capsule())
                                .overlay(
                                    Capsule()
                                        .strokeBorder(active ? .clear : RoomTheme.wood.opacity(0.75), lineWidth: 1)
                                )
                                .frame(minHeight: 44)
                                .contentShape(Rectangle())
                        }
                        .buttonStyle(VisitorPillButtonStyle())
                        .id(room)
                        .accessibilityAddTraits(active ? .isSelected : [])
                        .accessibilityIdentifier("visitorRoomTab_\(room.rawValue)")
                    }
                }
                .padding(.horizontal, 6)
            }
            .onChange(of: session.selectedRoom) { _, newRoom in
                withAnimation(reduceMotion ? nil : .easeOut(duration: 0.2)) {
                    proxy.scrollTo(newRoom, anchor: .center)
                }
            }
        }
        .padding(.vertical, 3)
        .background(RoomTheme.paper.opacity(0.88), in: Capsule())
        .clipShape(Capsule())
        .overlay(Capsule().strokeBorder(RoomTheme.wood.opacity(0.75), lineWidth: 1))
        .shadow(color: .black.opacity(0.10), radius: 6, y: 2)
    }

    private func visitorBottomBar(isNewPlayer: Bool) -> some View {
        let barLayout = dynamicTypeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(spacing: 10))
            : AnyLayout(HStackLayout(spacing: 10))

        return barLayout {
            Button {
                showingReplySheet = true
            } label: {
                HStack(spacing: 6) {
                    Image(systemName: "bubble.left.and.bubble.right.fill")
                        .font(.system(size: 13.5, weight: .bold))
                    Text(GameStrings.text("visitor.leaveNote"))
                        .font(RoomTheme.font(15, weight: .heavy, relativeTo: .subheadline, maxScale: 1.22))
                        .lineLimit(1)
                        .minimumScaleFactor(0.75)
                }
                .frame(maxWidth: .infinity)
            }
            .buttonStyle(SoftPaperButtonStyle())
            .accessibilityIdentifier("visitorReplyButton")

            Button {
                store.closeVisitSession()
            } label: {
                Text(GameStrings.text(isNewPlayer ? "visitor.adoptOwn" : "visitor.backHome"))
                    .font(RoomTheme.font(15, weight: .heavy, relativeTo: .subheadline, maxScale: 1.22))
                    .lineLimit(1)
                    .minimumScaleFactor(0.75)
                    .frame(maxWidth: .infinity)
            }
            .buttonStyle(WarmButtonStyle(fill: RoomTheme.coral, shadowColor: RoomTheme.coralShadow))
            .accessibilityIdentifier("visitorExitButton")
        }
        .padding(12)
        .background(RoomTheme.paper.opacity(0.96), in: RoundedRectangle(cornerRadius: RoomTheme.Radius.dock, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: RoomTheme.Radius.dock, style: .continuous)
                .strokeBorder(RoomTheme.wood.opacity(0.85), lineWidth: 1.2)
        )
        .shadow(color: .black.opacity(0.14), radius: 10, y: 4)
    }

    private func triggerPetAnimation() {
        store.petVisitedCat()
        guard !reduceMotion else { return }
        heartBurstToken += 1
        withAnimation(.spring(response: 0.24, dampingFraction: 0.55)) {
            happyBounce = true
        }
        Task {
            try? await Task.sleep(for: .milliseconds(220))
            withAnimation(.easeOut(duration: 0.18)) {
                happyBounce = false
            }
        }
    }
}

private struct VisitorHeartBurstView: View {
    let token: Int
    @State private var floated = false

    var body: some View {
        HStack(spacing: 12) {
            ForEach(0..<3, id: \.self) { idx in
                Image(systemName: "heart.fill")
                    .font(.system(size: idx == 1 ? 19 : 15, weight: .bold))
                    .foregroundStyle(RoomTheme.coral)
                    .offset(y: floated ? CGFloat(-22 - (idx == 1 ? 8 : 0)) : 4)
                    .opacity(floated ? 0 : 0.95)
            }
        }
        .id(token)
        .onAppear {
            floated = false
            withAnimation(.easeOut(duration: 0.68)) {
                floated = true
            }
        }
    }
}

private struct VisitorPillButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed ? 0.98 : 1.0)
    }
}

// MARK: - 4-Preset Reply Picker & Share Sheet (Zero Free-Text Input)

struct VisitorReplySheetView: View {
    @Bindable var store: DiaryAppStore
    let friendVisitID: String

    @Environment(\.dismiss) private var dismiss
    @State private var selectedIndex: Int = 0

    var body: some View {
        let ownRoom: RoomID = store.state.tutorialActive ? .livingroom : store.activeRoom
        let ownSnap = store.roomStageSnapshot(for: ownRoom, forceShowPrimaryCat: true)
        let progress = store.photoProgress
        let replyURL = store.replyVisitURL(to: friendVisitID, messageIndex: selectedIndex, room: ownRoom)
        let shareTitle = GameStrings.visitReplyShareTitle(messageIndex: selectedIndex)

        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    Text(GameStrings.text("visitor.replySheetSubtitle"))
                        .font(RoomTheme.font(13.5, weight: .semibold, relativeTo: .footnote, maxScale: 1.30))
                        .foregroundStyle(RoomTheme.secondary)
                        .fixedSize(horizontal: false, vertical: true)

                    VStack(spacing: 9) {
                        ForEach(0..<DiaryVisit.replyMessageCount, id: \.self) { idx in
                            let active = selectedIndex == idx
                            Button {
                                selectedIndex = idx
                            } label: {
                                HStack(spacing: 11) {
                                    ZStack {
                                        Circle()
                                            .fill(active ? RoomTheme.coral : Color.clear)
                                            .frame(width: 22, height: 22)
                                        Circle()
                                            .strokeBorder(active ? RoomTheme.coral : RoomTheme.secondary.opacity(0.65), lineWidth: 2)
                                            .frame(width: 22, height: 22)
                                        if active {
                                            Image(systemName: "checkmark")
                                                .font(.system(size: 11, weight: .black))
                                                .foregroundStyle(.white)
                                        }
                                    }
                                    .accessibilityHidden(true)

                                    Text(GameStrings.visitReplyMessage(idx))
                                        .font(RoomTheme.font(15, weight: .heavy, relativeTo: .subheadline, maxScale: 1.28))
                                        .foregroundStyle(RoomTheme.ink)
                                        .multilineTextAlignment(.leading)
                                        .fixedSize(horizontal: false, vertical: true)

                                    Spacer(minLength: 4)
                                }
                                .padding(.horizontal, 14)
                                .padding(.vertical, 12)
                                .frame(minHeight: 48)
                                .background(
                                    active ? RoomTheme.paleCoral : RoomTheme.paper,
                                    in: RoundedRectangle(cornerRadius: 14, style: .continuous)
                                )
                                .overlay(
                                    RoundedRectangle(cornerRadius: 14, style: .continuous)
                                        .strokeBorder(active ? RoomTheme.coral : RoomTheme.wood.opacity(0.65), lineWidth: active ? 2.0 : 1)
                                )
                                .contentShape(Rectangle())
                            }
                            .buttonStyle(VisitorPillButtonStyle())
                            .accessibilityAddTraits(active ? .isSelected : [])
                            .accessibilityIdentifier("visitorReplyOption_\(idx)")
                        }
                    }

                    VStack(spacing: 10) {
                        RoomCardShareButton(
                            snapshot: ownSnap,
                            primaryCatName: GameStrings.catName(.primary),
                            bondLevel: store.state.primaryCat.level,
                            photosCollected: progress.got,
                            photosTotal: progress.total,
                            shareTitle: shareTitle,
                            visitURL: replyURL,
                            labelKey: "visitor.replyShareButton",
                            usePrimaryCTAStyle: true,
                            expandHorizontally: true
                        )
                        .accessibilityIdentifier("visitorReplySendButton")

                        if let replyURL {
                            Button {
                                UIPasteboard.general.string = replyURL.absoluteString
                                store.notices.show(GameStrings.text("roomCard.replyLinkCopiedToast"))
                            } label: {
                                HStack(spacing: 6) {
                                    Image(systemName: "link")
                                        .font(.system(size: 14, weight: .bold))
                                    Text(GameStrings.text("visitor.replyCopyLink"))
                                        .font(RoomTheme.font(14.5, weight: .heavy, relativeTo: .subheadline, maxScale: 1.22))
                                        .lineLimit(1)
                                        .minimumScaleFactor(0.75)
                                }
                                .frame(maxWidth: .infinity)
                            }
                            .buttonStyle(SoftPaperButtonStyle())
                            .accessibilityIdentifier("visitorReplyCopyLinkButton")
                        }
                    }
                    .padding(.top, 4)
                }
                .padding(18)
            }
            .scrollBounceBehavior(.basedOnSize)
            .background(RoomTheme.cream.ignoresSafeArea())
            .navigationTitle(GameStrings.text("visitor.replySheetTitle"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button(GameStrings.text("visitor.replyCancel")) {
                        dismiss()
                    }
                    .fontWeight(.bold)
                    .foregroundStyle(RoomTheme.coralDeep)
                    .accessibilityIdentifier("visitorReplyCancelButton")
                }
            }
        }
        .presentationDetents([.large])
    }
}

// MARK: - Host Reply Arrival Note Modal (C5)

struct VisitorReplyNoteOverlayView: View {
    let messageIndex: Int
    let onVisitBack: () -> Void
    let onKeep: () -> Void

    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    var body: some View {
        ZStack {
            Color.black.opacity(0.52).ignoresSafeArea()
            GeometryReader { geo in
                ScrollView {
                    ZStack(alignment: .top) {
                        VStack(spacing: 14) {
                            Text(GameStrings.text("visitHost.replyNoteBadge"))
                                .font(RoomTheme.badgeFont)
                                .foregroundStyle(RoomTheme.rareBadgeInk)
                                .padding(.horizontal, 10)
                                .frame(minHeight: 24)
                                .background(RoomTheme.rareBadgeFill, in: Capsule())
                                .padding(.top, 4)

                            Text(GameStrings.text("visitHost.replyNoteTitle"))
                                .font(RoomTheme.font(19, weight: .heavy, relativeTo: .title3, maxScale: 1.30))
                                .foregroundStyle(RoomTheme.ink)
                                .multilineTextAlignment(.center)
                                .fixedSize(horizontal: false, vertical: true)

                            Text("“\(GameStrings.visitReplyMessage(messageIndex))”")
                                .font(RoomTheme.font(16, weight: .bold, relativeTo: .body, maxScale: 1.32))
                                .foregroundStyle(RoomTheme.coralDeep)
                                .multilineTextAlignment(.center)
                                .fixedSize(horizontal: false, vertical: true)
                                .padding(.horizontal, 14)
                                .padding(.vertical, 12)
                                .frame(maxWidth: .infinity)
                                .background(RoomTheme.rewardPaper, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                                .overlay(
                                    RoundedRectangle(cornerRadius: 14, style: .continuous)
                                        .strokeBorder(RoomTheme.wood.opacity(0.65), lineWidth: 1)
                                )
                                .accessibilityIdentifier("visitorReplyNoteMessage")

                            let ctaLayout = dynamicTypeSize.isAccessibilitySize
                                ? AnyLayout(VStackLayout(spacing: 10))
                                : AnyLayout(HStackLayout(spacing: 10))

                            ctaLayout {
                                Button {
                                    onKeep()
                                } label: {
                                    Text(GameStrings.text("milestone.keep"))
                                        .font(RoomTheme.font(15, weight: .heavy, relativeTo: .subheadline, maxScale: 1.22))
                                        .lineLimit(1)
                                        .minimumScaleFactor(0.75)
                                        .frame(maxWidth: .infinity)
                                }
                                .buttonStyle(SoftPaperButtonStyle())
                                .accessibilityIdentifier("visitorReplyNoteCloseButton")

                                Button {
                                    onVisitBack()
                                } label: {
                                    Text(GameStrings.text("visitHost.visitBackButton"))
                                        .font(RoomTheme.font(15, weight: .heavy, relativeTo: .subheadline, maxScale: 1.22))
                                        .lineLimit(1)
                                        .minimumScaleFactor(0.75)
                                        .frame(maxWidth: .infinity)
                                }
                                .buttonStyle(WarmButtonStyle(fill: RoomTheme.coral, shadowColor: RoomTheme.coralShadow))
                                .accessibilityIdentifier("visitorReplyVisitBackButton")
                            }
                            .padding(.top, 2)
                        }
                        .padding(22)
                        .frame(maxWidth: 390)
                        .background(WatercolorPanelBackground())

                        WashiTapeStrip(tint: RoomTheme.coral.opacity(0.52), width: 64)
                            .offset(y: -6)
                    }
                    .padding(.horizontal, 22)
                    .padding(.vertical, 24)
                    .frame(maxWidth: .infinity, minHeight: geo.size.height)
                }
                .scrollBounceBehavior(.basedOnSize)
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("visitorReplyNoteOverlay")
    }
}
