import SwiftUI
import CatGameCore

struct DiaryRootView: View {
    @Bindable var store: DiaryAppStore
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        ZStack {
            if store.isLoaded && store.hasEntered {
                Group {
                    switch store.activeScreen {
                    case .home:
                        HomeView(store: store)
                    case .workshop:
                        WorkshopView(store: store)
                    }
                }
                .transition(.opacity)
            } else {
                CoverView(store: store) {
                    withAnimation(reduceMotion ? nil : .easeOut(duration: 0.35)) {
                        store.enterDiary(revealOverlaysImmediately: false)
                    }
                    Task {
                        try? await Task.sleep(for: .milliseconds(800))
                        store.completeOverlayReveal()
                    }
                }
                .transition(.opacity)
            }

            // Unsaved progress warning banner with manual retry
            if store.isLoaded, store.hasEntered, let saveError = store.saveError {
                VStack {
                    HStack(spacing: 10) {
                        Image(systemName: "exclamationmark.triangle.fill")
                            .font(.system(size: 14, weight: .bold))
                            .foregroundStyle(RoomTheme.coralDeep)
                        Text(saveError)
                            .font(.system(size: 12.5, weight: .bold, design: .rounded))
                            .foregroundStyle(RoomTheme.ink)
                            .multilineTextAlignment(.leading)
                            .fixedSize(horizontal: false, vertical: true)
                        Spacer(minLength: 4)
                        Button {
                            store.retrySaveNow()
                        } label: {
                            Group {
                                if store.isSaving {
                                    ProgressView()
                                        .controlSize(.small)
                                        .tint(.white)
                                } else {
                                    Text(GameStrings.text("save.retry"))
                                        .font(RoomTheme.controlFont)
                                }
                            }
                            .foregroundStyle(.white)
                            .padding(.horizontal, 14)
                            .frame(minHeight: 36)
                            .background(RoomTheme.coral, in: Capsule())
                            .frame(minHeight: 44)
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .disabled(store.isSaving)
                        .accessibilityIdentifier("saveRetryButton")
                    }
                    .padding(.horizontal, 14)
                    .padding(.vertical, 10)
                    .background(RoomTheme.rewardPaper.opacity(0.98), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                    .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).stroke(RoomTheme.coral.opacity(0.7), lineWidth: 1.4))
                    .shadow(color: RoomTheme.ink.opacity(0.16), radius: 8, y: 4)
                    .padding(.horizontal, 14)
                    .padding(.top, 6)
                    .accessibilityElement(children: .contain)
                    .accessibilityIdentifier("saveErrorBanner")

                    Spacer(minLength: 0)
                }
                .transition(.move(edge: .top).combined(with: .opacity))
                .zIndex(18)
            }

            // Warm hand-crafted Toast strip (also on the cover, e.g. opening one's own card before adopting)
            if store.isLoaded, let toast = store.notices.toast {
                VStack {
                    Spacer()
                    HStack(spacing: 8) {
                        Image(systemName: "pawprint.fill")
                            .font(.system(size: 12))
                            .foregroundStyle(RoomTheme.coral)
                        Text(toast)
                            .font(.system(size: 13.5, weight: .bold, design: .rounded))
                            .foregroundStyle(RoomTheme.ink)
                            .multilineTextAlignment(.center)
                    }
                    .padding(.horizontal, 18)
                    .padding(.vertical, 11)
                    .background(WarmGlassBackground(cornerRadius: 20, tintOpacity: 0.90))
                    .padding(.horizontal, 24)
                    .padding(.bottom, 112)
                }
                .allowsHitTesting(false)
                .transition(.move(edge: .bottom).combined(with: .opacity))
                .zIndex(29)
            }

            // Friend Room Visit & Reply Arrival Overlays (priority above keepsakes/tutorial; zero save mutation)
            if store.isLoaded, store.loadError == nil {
                if let replyCard = store.pendingReplyNote,
                   case .reply(_, _, let msgIdx, _) = replyCard {
                    VisitorReplyNoteOverlayView(
                        messageIndex: msgIdx,
                        onVisitBack: { store.openReplyNoteVisitBack() },
                        onKeep: { store.dismissReplyNote() }
                    )
                    .transition(.opacity.combined(with: .scale(scale: 0.96)))
                    .zIndex(28)
                } else if let session = store.activeVisitSession {
                    VisitorOverlayView(store: store, session: session)
                        .transition(.opacity)
                        .zIndex(27)
                }
            }

            // Story, Keepsake & Monetization Overlays (highest priority first; paused during Friend Visit)
            keepsakeOverlay

            #if DEBUG
            if store.hasEntered, let slot = store.playingMockAdSlot {
                MockAdPlaybackOverlayView(slot: slot) { result in
                    store.finishMockAdPlayback(with: result)
                }
                .transition(.opacity)
                .zIndex(30)
            }
            #endif
        }
        .animation(.easeOut(duration: 0.22), value: store.activeScreen)
        .animation(.easeOut(duration: 0.3), value: store.overlaysReady)
        .animation(.spring(response: 0.3, dampingFraction: 0.85), value: store.saveError)
        .animation(.spring(response: 0.3, dampingFraction: 0.8), value: store.notices.toast)
        .animation(.spring(response: 0.32, dampingFraction: 0.82), value: store.currentPhotoModalID)
        .animation(.spring(response: 0.32, dampingFraction: 0.82), value: store.activeAdOffer != nil)
        #if DEBUG
        .animation(.easeOut(duration: 0.2), value: store.playingMockAdSlot != nil)
        #endif
        .sheet(item: $store.activeSheet) { sheet in
            switch sheet {
            case .shop:
                ShopSheetView(store: store)
            case .diary:
                DiarySheetView(store: store)
            case .settings:
                SettingsSheetView(store: store)
            case .orderDetail(let order):
                OrderDetailSheetView(store: store, order: order)
            case .basket:
                BasketSheetView(store: store)
            case .festival:
                FestivalSheetView(store: store)
            case .renameCat(let catID):
                CatRenameSheetView(store: store, initialCat: catID)
            case .roomCard:
                RoomCardShareSheetView(store: store)
            case .renovation:
                RenovationSheetView(store: store)
            case .loftComfort:
                LoftComfortSheetView(store: store)
            case .loftBeforeAfter:
                LoftBeforeAfterSheetView(store: store)
            }
        }
        .task {
            store.setReduceMotion(reduceMotion)
            await store.bootstrap(enterImmediately: false)
        }
        .onChange(of: reduceMotion) { _, enabled in
            store.setReduceMotion(enabled)
        }
        .onChange(of: scenePhase) { _, phase in
            store.setForeground(phase == .active)
        }
        .onOpenURL { url in
            store.handleIncomingURL(url)
        }
    }

    @ViewBuilder
    private var keepsakeOverlay: some View {
        if !(store.hasEntered && store.overlaysReady) || store.isVisitingFriend {
            EmptyView()
        } else if store.showingAdoptionModal {
            AdoptionOverlayView {
                store.dismissAdoptionModal()
            }
            .transition(.opacity.combined(with: .scale(scale: 0.96)))
            .zIndex(24)
        } else if let arrival = store.arrivalModal {
            OutingArrivalOverlayView(arrival: arrival) {
                store.dismissArrivalModal()
            }
            .transition(.opacity.combined(with: .scale(scale: 0.96)))
            .zIndex(23)
        } else if let story = store.currentStoryModal {
            CustomerStoryOverlayView(story: story) {
                store.dismissCurrentStoryModal()
            }
            .transition(.opacity.combined(with: .scale(scale: 0.96)))
            .zIndex(22)
        } else if let milestone = store.milestoneModal {
            let progress = store.photoProgress
            MilestoneOverlayView(
                milestone: milestone,
                daysTogether: store.daysTogether,
                report: milestone.hasCompanionReport ? store.companionReport(for: milestone.milestoneDays ?? store.daysTogether) : nil,
                collagePhotoIDs: store.collagePhotoIDs,
                bondLevel: store.state.primaryCat.level,
                photosCollected: progress.got,
                photosTotal: progress.total,
                currentDate: store.currentDate,
                calendar: store.calendar
            ) {
                store.dismissMilestoneModal()
            }
            .id(milestone)
            .onAppear {
                store.markMilestonePresented(milestone)
            }
            .transition(.opacity.combined(with: .scale(scale: 0.96)))
            .zIndex(21)
        } else if let photoID = store.currentPhotoModalID {
            photoRevealOverlay(for: photoID)
        } else if let festivalCard = store.festivalCardModal {
            FestivalCardOverlayView(
                festival: festivalCard,
                daysTogether: store.daysTogether,
                isDuo: store.hasXueqiu
            ) {
                store.dismissFestivalCardModal()
            }
            .transition(.opacity.combined(with: .scale(scale: 0.96)))
            .zIndex(20)
        } else if let levelUp = store.currentLevelUpModal {
            LevelUpOverlayView(item: levelUp) {
                store.dismissCurrentLevelUpModal()
            }
            .transition(.opacity.combined(with: .scale(scale: 0.96)))
            .zIndex(20)
        } else if store.showingLoftHousewarming {
            LoftHousewarmingOverlayView(
                onViewPoster: { store.dismissLoftHousewarming(openPoster: true) },
                onKeep: { store.dismissLoftHousewarming(openPoster: false) }
            )
            .transition(.opacity.combined(with: .scale(scale: 0.96)))
            .zIndex(20)
        } else if store.shouldShowLoftInviteOverlay {
            LoftInviteOverlayView(
                onGoNow: { store.dismissLoftInvite(enterLoft: true) },
                onLater: { store.dismissLoftInvite(enterLoft: false) }
            )
            .transition(.opacity.combined(with: .scale(scale: 0.96)))
            .zIndex(20)
        } else if let offer = store.activeAdOffer {
            AdOfferOverlayView(
                offer: offer,
                currentCoins: store.state.coins,
                onWatch: { store.watchActiveAd() },
                onRefuse: { store.refuseActiveAd() }
            )
            .transition(.opacity.combined(with: .scale(scale: 0.96)))
            .zIndex(25)
        }
    }

    private func photoRevealOverlay(for photoID: String) -> some View {
        let furnID = DiaryShareContent.firstFurnitureID(forPhotoID: photoID)
        let furnRoom = furnID.map { DiaryShareContent.roomForFurnitureShare($0, in: store.state) }
        let furnSnap: RoomStageSnapshotData? = if let furnID, let furnRoom {
            store.roomStageSnapshot(for: furnRoom, featuredFurniture: furnID)
        } else {
            nil
        }
        let progress = store.photoProgress
        return PhotoRevealOverlayView(
            photoID: photoID,
            capturedAt: store.state.diary.photoDates[photoID],
            createdAt: store.state.createdAt,
            calendar: store.calendar,
            furnitureRoomSnapshot: furnSnap,
            primaryCatName: GameStrings.catName(.primary),
            bondLevel: store.state.primaryCat.level,
            photosCollected: progress.got,
            photosTotal: progress.total,
            homeShareTitle: store.homeShareTitle,
            furnitureVisitURL: furnRoom.flatMap { store.homeVisitURL(for: $0) },
            onKeep: { store.dismissCurrentPhotoModal() }
        )
        .id(photoID)
        .transition(.opacity.combined(with: .scale(scale: 0.96)))
        .zIndex(20)
    }
}
