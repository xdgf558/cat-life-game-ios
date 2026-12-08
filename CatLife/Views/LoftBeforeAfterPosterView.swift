import SwiftUI
import UIKit
import CatGameCore

// MARK: - Live Before / After Poster Model (Zero State Mutation)

struct LoftBeforeAfterPosterModel: Equatable {
    let beforeSnapshot: RoomStageSnapshotData
    let afterSnapshot: RoomStageSnapshotData
    let title: String
    let subtitle: String
    let beforeDateText: String
    let afterDateText: String
    let warmthScore: Int
    let closingLine: String
    let brandName: String
    let signature: String

    @MainActor
    static func build(
        state: DiaryGameState,
        calendar: Calendar,
        now: Int64,
        balance: DiaryBalance = .default
    ) -> LoftBeforeAfterPosterModel {
        let xiaojuStage = CatGrowthStage.stage(forLevel: state.primaryCat.level)
        let hasXueqiu = state.cats[.xueqiu] != nil
        let xiaojuName = state.primaryCat.customName ?? GameStrings.catName(.primary)
        let xueqiuName = state.cats[.xueqiu].map { $0.customName ?? GameStrings.catName(.xueqiu) }

        let beforeSnapshot = RoomStageSnapshotData(
            room: .loft,
            light: .day,
            activeSkin: .defaultSkin,
            placedFurniture: [],
            xiaojuStage: xiaojuStage,
            xiaojuPose: .idle,
            showsXueqiu: false,
            xueqiuPose: .idle,
            renovation: .empty
        )

        let loftFurniture = RoomStageSkinMath.sortedRoomFurniture(state.home.layout, in: .loft)
        let afterSnapshot = RoomStageSnapshotData(
            room: .loft,
            light: .day,
            activeSkin: state.home.activeSkin,
            placedFurniture: loftFurniture,
            xiaojuStage: xiaojuStage,
            xiaojuPose: .happy,
            showsXueqiu: hasXueqiu,
            xueqiuPose: .happy,
            renovation: state.home.renovation
        )

        let title: String
        if let xueqiuName {
            title = GameStrings.format("beforeAfter.titleTwo", xiaojuName, xueqiuName)
        } else {
            title = GameStrings.format("beforeAfter.titleOne", xiaojuName)
        }

        let comfort = DiaryRenovation.comfort(state, balance: balance)
        let subtitle: String
        if let days = DiaryRenovation.renovationDays(state, now: now, calendar: calendar) {
            subtitle = GameStrings.format("beforeAfter.subtitleFormat", days, comfort.score)
        } else {
            subtitle = GameStrings.format("beforeAfter.subtitleNoDaysFormat", comfort.score)
        }

        let beforeDateText: String
        if let movedInAt = state.home.renovation.movedInAt {
            beforeDateText = formatDateStamp(movedInAt, calendar: calendar)
        } else {
            beforeDateText = GameStrings.text("beforeAfter.beforeDateFallback")
        }
        let afterTs = state.home.renovation.completedAt ?? now
        let afterDateText = formatDateStamp(afterTs, calendar: calendar)

        let equipSig = RenoSlot.allCases
            .map { "\($0.rawValue)=\(state.home.renovation.equipped[$0]?.rawValue ?? "none")" }
            .joined(separator: ",")
        let furnSig = loftFurniture
            .map { "\($0.id.rawValue)@\($0.x),\($0.bottom),\($0.flip)" }
            .joined(separator: ";")
        let signature = "\(title)|\(subtitle)|\(beforeDateText)|\(afterDateText)|\(equipSig)|\(furnSig)|\(state.home.activeSkin.rawValue)|\(GameLocalization.shared.cacheSignature)"

        return LoftBeforeAfterPosterModel(
            beforeSnapshot: beforeSnapshot,
            afterSnapshot: afterSnapshot,
            title: title,
            subtitle: subtitle,
            beforeDateText: beforeDateText,
            afterDateText: afterDateText,
            warmthScore: comfort.score,
            closingLine: GameStrings.text("beforeAfter.closing"),
            brandName: GameStrings.text("app.title"),
            signature: signature
        )
    }

    private static func formatDateStamp(_ epochMs: Int64, calendar: Calendar) -> String {
        let c = DayClock.gregorianComponents(for: epochMs, calendar: calendar)
        return String(format: "%04d.%02d.%02d", c.year, c.month, c.day)
    }
}

// MARK: - Vertical 600x820 Diptych Poster Canvas (for Preview & ImageRenderer Export)

struct LoftBeforeAfterPosterCanvas: View {
    let model: LoftBeforeAfterPosterModel

    static let canvasSize = CGSize(width: 600, height: 820)

    private let paperBg = Color(red: 251 / 255, green: 246 / 255, blue: 236 / 255)
    private let cardBg = Color(red: 255 / 255, green: 252 / 255, blue: 245 / 255)
    private let inkColor = Color(red: 74 / 255, green: 52 / 255, blue: 38 / 255)
    private let secondaryColor = Color(red: 138 / 255, green: 112 / 255, blue: 92 / 255)
    private let woodBorder = Color(red: 215 / 255, green: 194 / 255, blue: 168 / 255)
    private let accentCoral = Color(red: 214 / 255, green: 102 / 255, blue: 62 / 255)
    private let rawBadgeBg = Color(red: 112 / 255, green: 106 / 255, blue: 100 / 255)
    private let warmthBg = Color(red: 255 / 255, green: 244 / 255, blue: 218 / 255)

    var body: some View {
        VStack(spacing: 14) {
            // Editorial header
            VStack(spacing: 5) {
                Text(model.title)
                    .font(.system(size: 26, weight: .heavy, design: .rounded))
                    .foregroundStyle(inkColor)
                    .lineLimit(1)
                    .minimumScaleFactor(0.75)

                Text(model.subtitle)
                    .font(.system(size: 13.5, weight: .bold, design: .rounded))
                    .foregroundStyle(secondaryColor)
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
            }
            .padding(.top, 2)

            // Side-by-side full-height architectural BEFORE -> AFTER portrait diptych
            // (262x564 matches the 9:19.5 loft canvas so ALL 5 renovation layers — ceiling light,
            // window, wall, floor, boxes/furniture & cats — shine with zero vertical crop!)
            ZStack {
                HStack(spacing: 24) {
                    portraitRoomFrame(
                        snapshot: model.beforeSnapshot,
                        badgeText: GameStrings.text("beforeAfter.beforeBadge"),
                        badgeBg: rawBadgeBg.opacity(0.92),
                        bottomStamp: model.beforeDateText,
                        bottomBg: cardBg.opacity(0.92),
                        bottomFg: inkColor,
                        borderColor: woodBorder
                    )

                    portraitRoomFrame(
                        snapshot: model.afterSnapshot,
                        badgeText: GameStrings.text("beforeAfter.afterBadge"),
                        badgeBg: accentCoral.opacity(0.94),
                        bottomStamp: GameStrings.format("beforeAfter.warmthStamp", model.warmthScore),
                        bottomBg: warmthBg.opacity(0.96),
                        bottomFg: Color(red: 175 / 255, green: 74 / 255, blue: 38 / 255),
                        borderColor: accentCoral.opacity(0.60)
                    )
                }

                // Centered transformation arrow badge bridging BEFORE -> AFTER
                Image(systemName: "arrow.right")
                    .font(.system(size: 15, weight: .black))
                    .foregroundStyle(.white)
                    .frame(width: 34, height: 34)
                    .background(accentCoral, in: Circle())
                    .overlay(Circle().strokeBorder(paperBg, lineWidth: 3))
                    .shadow(color: accentCoral.opacity(0.35), radius: 6, y: 2)
            }

            // Poetic footer & brand imprint
            VStack(spacing: 4) {
                Text(model.closingLine)
                    .font(.system(size: 15, weight: .bold, design: .rounded))
                    .foregroundStyle(inkColor.opacity(0.90))
                    .lineLimit(1)
                    .minimumScaleFactor(0.75)

                Text("\(model.brandName) · \(model.afterDateText)")
                    .font(.system(size: 12, weight: .heavy, design: .rounded))
                    .foregroundStyle(secondaryColor)
                    .lineLimit(1)
            }
            .padding(.top, 2)
        }
        .padding(.horizontal, 26)
        .padding(.vertical, 24)
        .frame(width: Self.canvasSize.width, height: Self.canvasSize.height)
        .background(paperBg)
        .overlay(
            RoundedRectangle(cornerRadius: 24, style: .continuous)
                .strokeBorder(woodBorder, lineWidth: 2)
                .padding(10)
        )
    }

    private func portraitRoomFrame(
        snapshot: RoomStageSnapshotData,
        badgeText: String,
        badgeBg: Color,
        bottomStamp: String,
        bottomBg: Color,
        bottomFg: Color,
        borderColor: Color
    ) -> some View {
        ZStack {
            RoomStageSnapshotView(data: snapshot)
                .frame(width: 262, height: 564)
                .clipped()

            VStack {
                HStack {
                    Text(badgeText)
                        .font(.system(size: 12, weight: .heavy, design: .rounded))
                        .foregroundStyle(.white)
                        .lineLimit(1)
                        .minimumScaleFactor(0.8)
                        .padding(.horizontal, 10)
                        .padding(.vertical, 5)
                        .background(badgeBg, in: Capsule())
                    Spacer(minLength: 4)
                }

                Spacer()

                HStack {
                    Spacer(minLength: 4)
                    Text(bottomStamp)
                        .font(.system(size: 12, weight: .heavy, design: .rounded))
                        .monospacedDigit()
                        .foregroundStyle(bottomFg)
                        .padding(.horizontal, 10)
                        .padding(.vertical, 4.5)
                        .background(bottomBg, in: Capsule())
                        .overlay(Capsule().strokeBorder(woodBorder.opacity(0.65), lineWidth: 0.9))
                }
            }
            .padding(10)
        }
        .frame(width: 262, height: 564)
        .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 18, style: .continuous)
                .strokeBorder(borderColor, lineWidth: 1.8)
        )
        .shadow(color: Color.black.opacity(0.08), radius: 8, y: 4)
    }

    @MainActor
    static func renderUIImage(model: LoftBeforeAfterPosterModel) -> UIImage? {
        let renderer = ImageRenderer(
            content: LoftBeforeAfterPosterCanvas(model: model)
                .environment(\.colorScheme, .light)
        )
        renderer.scale = 2.0
        return renderer.uiImage
    }
}

// MARK: - 5:4 Side-by-Side Friend Share Card (500x400)

struct LoftBeforeAfterShareCardCanvas: View {
    let model: LoftBeforeAfterPosterModel

    private let paperBg = Color(red: 251 / 255, green: 246 / 255, blue: 236 / 255)
    private let inkColor = Color(red: 74 / 255, green: 52 / 255, blue: 38 / 255)
    private let secondaryColor = Color(red: 138 / 255, green: 112 / 255, blue: 92 / 255)
    private let woodBorder = Color(red: 215 / 255, green: 194 / 255, blue: 168 / 255)
    private let accentCoral = Color(red: 214 / 255, green: 102 / 255, blue: 62 / 255)
    private let rawBadgeBg = Color(red: 112 / 255, green: 106 / 255, blue: 100 / 255)

    var body: some View {
        VStack(spacing: 12) {
            VStack(spacing: 3) {
                Text(model.title)
                    .font(.system(size: 20, weight: .heavy, design: .rounded))
                    .foregroundStyle(inkColor)
                    .lineLimit(1)
                    .minimumScaleFactor(0.75)
                Text(model.subtitle)
                    .font(.system(size: 12, weight: .bold, design: .rounded))
                    .foregroundStyle(secondaryColor)
                    .lineLimit(1)
                    .minimumScaleFactor(0.75)
            }

            HStack(spacing: 10) {
                sideCard(
                    snapshot: model.beforeSnapshot,
                    tag: "BEFORE",
                    tagBg: rawBadgeBg.opacity(0.92),
                    border: woodBorder
                )
                sideCard(
                    snapshot: model.afterSnapshot,
                    tag: "AFTER",
                    tagBg: accentCoral.opacity(0.94),
                    border: accentCoral.opacity(0.55)
                )
            }

            HStack {
                Text(model.closingLine)
                    .font(.system(size: 12, weight: .bold, design: .rounded))
                    .foregroundStyle(inkColor.opacity(0.85))
                    .lineLimit(1)
                    .minimumScaleFactor(0.75)
                Spacer(minLength: 6)
                Text(model.brandName)
                    .font(.system(size: 11, weight: .heavy, design: .rounded))
                    .foregroundStyle(secondaryColor)
            }
        }
        .padding(18)
        .frame(width: 500, height: 400)
        .background(paperBg)
        .overlay(
            RoundedRectangle(cornerRadius: 20, style: .continuous)
                .strokeBorder(woodBorder, lineWidth: 1.8)
                .padding(8)
        )
    }

    private func sideCard(
        snapshot: RoomStageSnapshotData,
        tag: String,
        tagBg: Color,
        border: Color
    ) -> some View {
        ZStack(alignment: .topLeading) {
            RoomStageSnapshotView(data: snapshot)
                .frame(width: 227, height: 274)
                .clipped()
            Text(tag)
                .font(.system(size: 11, weight: .heavy, design: .rounded))
                .foregroundStyle(.white)
                .padding(.horizontal, 9)
                .padding(.vertical, 4)
                .background(tagBg, in: Capsule())
                .padding(8)
        }
        .frame(width: 227, height: 274)
        .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).strokeBorder(border, lineWidth: 1.5))
    }

    @MainActor
    static func renderUIImage(model: LoftBeforeAfterPosterModel) -> UIImage? {
        let renderer = ImageRenderer(
            content: LoftBeforeAfterShareCardCanvas(model: model)
                .environment(\.colorScheme, .light)
        )
        renderer.scale = 2.0
        return renderer.uiImage
    }
}

// MARK: - Interactive Before / After Sheet

struct LoftBeforeAfterSheetView: View {
    private enum RenderState {
        case rendering
        case ready(poster: Image, card: Image)
        case failed
    }

    @Bindable var store: DiaryAppStore
    @Environment(\.dismiss) private var dismiss

    @State private var renderState: RenderState = .rendering
    @State private var renderedSignature: String = ""
    @State private var renderAttempt: Int = 0

    private var posterModel: LoftBeforeAfterPosterModel {
        LoftBeforeAfterPosterModel.build(
            state: store.state,
            calendar: store.calendar,
            now: store.nowMs,
            balance: DiaryBalance.default
        )
    }

    var body: some View {
        let model = posterModel
        let activeRenderState: RenderState = (renderedSignature == model.signature) ? renderState : .rendering
        let shareMessage = "\(model.title)\n\(GameStrings.text("beforeAfter.shareMessage"))"
        let renderTaskID = "\(model.signature)#\(renderAttempt)"

        NavigationStack {
            ScrollView {
                VStack(spacing: 16) {
                    // Responsive scaled live preview of the 600x820 poster
                    GeometryReader { geo in
                        let availW = min(geo.size.width, 390)
                        let scale = availW / LoftBeforeAfterPosterCanvas.canvasSize.width
                        LoftBeforeAfterPosterCanvas(model: model)
                            .scaleEffect(scale, anchor: .topLeading)
                            .frame(
                                width: LoftBeforeAfterPosterCanvas.canvasSize.width * scale,
                                height: LoftBeforeAfterPosterCanvas.canvasSize.height * scale,
                                alignment: .topLeading
                            )
                            .clipShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
                            .shadow(color: .black.opacity(0.14), radius: 12, y: 6)
                            .frame(maxWidth: .infinity, alignment: .center)
                    }
                    .aspectRatio(
                        LoftBeforeAfterPosterCanvas.canvasSize.width / LoftBeforeAfterPosterCanvas.canvasSize.height,
                        contentMode: .fit
                    )
                    .frame(maxWidth: 390)
                    .accessibilityIdentifier("loftBeforeAfterPosterPreview")

                    VStack(spacing: 10) {
                        switch activeRenderState {
                        case .ready(let activePoster, let activeCard):
                            ShareLink(
                                item: activePoster,
                                subject: Text(model.title),
                                message: Text(shareMessage),
                                preview: SharePreview(model.title, image: activePoster)
                            ) {
                                HStack(spacing: 6) {
                                    Image(systemName: "square.and.arrow.up")
                                        .font(.system(size: 14, weight: .bold))
                                    Text(GameStrings.text("beforeAfter.sharePoster"))
                                        .font(RoomTheme.font(15, weight: .heavy, relativeTo: .subheadline, maxScale: 1.2))
                                        .lineLimit(1)
                                        .minimumScaleFactor(0.8)
                                }
                                .foregroundStyle(.white)
                                .frame(maxWidth: .infinity, minHeight: 46)
                                .background {
                                    LiquidGlassLensIndicator(cornerRadius: 23)
                                }
                                .contentShape(Rectangle())
                            }
                            .buttonStyle(CraftIconBadgeButtonStyle())
                            .accessibilityIdentifier("loftBeforeAfterSharePosterButton")

                            ShareLink(
                                item: activeCard,
                                subject: Text(model.title),
                                message: Text(shareMessage),
                                preview: SharePreview(model.title, image: activeCard)
                            ) {
                                HStack(spacing: 6) {
                                    Image(systemName: "rectangle.split.2x1.fill")
                                        .font(.system(size: 13, weight: .bold))
                                    Text(GameStrings.text("beforeAfter.shareCard"))
                                        .font(RoomTheme.font(14, weight: .heavy, relativeTo: .footnote, maxScale: 1.2))
                                        .lineLimit(1)
                                        .minimumScaleFactor(0.8)
                                }
                                .foregroundStyle(RoomTheme.ink)
                                .frame(maxWidth: .infinity, minHeight: 44)
                                .background {
                                    Capsule()
                                        .fill(RoomTheme.paper)
                                        .overlay(Capsule().strokeBorder(RoomTheme.wood.opacity(0.75), lineWidth: 1.1))
                                }
                                .contentShape(Rectangle())
                            }
                            .buttonStyle(CraftIconBadgeButtonStyle())
                            .accessibilityIdentifier("loftBeforeAfterShareCardButton")

                        case .rendering:
                            HStack(spacing: 8) {
                                ProgressView()
                                    .controlSize(.small)
                                    .tint(RoomTheme.ink)
                                Text(GameStrings.text("beforeAfter.rendering"))
                                    .font(RoomTheme.font(14, weight: .bold, relativeTo: .subheadline, maxScale: 1.2))
                                    .foregroundStyle(RoomTheme.secondary)
                                    .lineLimit(1)
                                    .minimumScaleFactor(0.8)
                            }
                            .frame(maxWidth: .infinity, minHeight: 46)
                            .background {
                                Capsule()
                                    .fill(RoomTheme.paper)
                                    .overlay(Capsule().strokeBorder(RoomTheme.wood.opacity(0.55), lineWidth: 1))
                            }
                            .accessibilityIdentifier("loftBeforeAfterRenderingStatus")

                        case .failed:
                            Button {
                                renderAttempt &+= 1
                            } label: {
                                HStack(spacing: 6) {
                                    Image(systemName: "arrow.clockwise")
                                        .font(.system(size: 14, weight: .bold))
                                    Text(GameStrings.text("beforeAfter.renderFailedRetry"))
                                        .font(RoomTheme.font(14.5, weight: .heavy, relativeTo: .subheadline, maxScale: 1.2))
                                        .lineLimit(1)
                                        .minimumScaleFactor(0.8)
                                }
                                .frame(maxWidth: .infinity, minHeight: 46)
                            }
                            .buttonStyle(WarmButtonStyle())
                            .accessibilityIdentifier("loftBeforeAfterRetryButton")
                        }
                    }
                    .frame(maxWidth: 390)
                }
                .padding(.horizontal, 16)
                .padding(.top, 12)
                .padding(.bottom, 24)
            }
            .background(RoomTheme.cream.ignoresSafeArea())
            .navigationTitle(GameStrings.text("beforeAfter.sheetTitle"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button(GameStrings.text("beforeAfter.keep")) { dismiss() }
                        .fontWeight(.bold)
                        .foregroundStyle(RoomTheme.coralDeep)
                        .accessibilityIdentifier("loftBeforeAfterDoneButton")
                }
            }
            .task(id: renderTaskID) {
                if renderedSignature == model.signature, case .ready = renderState {
                    return
                }
                renderState = .rendering
                let posterUI = LoftBeforeAfterPosterCanvas.renderUIImage(model: model)
                let cardUI = LoftBeforeAfterShareCardCanvas.renderUIImage(model: model)
                guard !Task.isCancelled else { return }
                if let posterUI, let cardUI {
                    renderState = .ready(poster: Image(uiImage: posterUI), card: Image(uiImage: cardUI))
                } else {
                    renderState = .failed
                }
                renderedSignature = model.signature
            }
        }
        .dynamicTypeSize(...DynamicTypeSize.xxxLarge)
    }
}

// MARK: - 3-Neighbor Joint Housewarming Card Overlay (on 5/5 Completion)

struct LoftHousewarmingOverlayView: View {
    let onViewPoster: () -> Void
    let onKeep: () -> Void

    @Environment(\.colorScheme) private var colorScheme

    private let neighbors: [(customer: CustomerID, avatar: String, noteKey: String)] = [
        (.ajian, "npc_ajian", "housewarming.note.ajian"),
        (.grandma, "npc_grandma", "housewarming.note.grandma"),
        (.petshop, "npc_petshop", "housewarming.note.petshop"),
    ]

    var body: some View {
        ZStack {
            Color.black.opacity(0.52).ignoresSafeArea()

            VStack(spacing: 14) {
                HStack(spacing: 6) {
                    Image(systemName: "envelope.open.fill")
                        .font(.system(size: 12, weight: .bold))
                    Text(GameStrings.text("housewarming.badge"))
                        .font(RoomTheme.badgeFont)
                }
                .foregroundStyle(RoomTheme.coralDeep)
                .padding(.horizontal, 11)
                .padding(.vertical, 5)
                .background(RoomTheme.rewardPaper, in: Capsule())

                VStack(spacing: 4) {
                    Text(GameStrings.text("housewarming.title"))
                        .font(RoomTheme.font(18, weight: .heavy, relativeTo: .title3, maxScale: 1.2))
                        .foregroundStyle(RoomTheme.ink)
                        .multilineTextAlignment(.center)
                    Text(GameStrings.text("housewarming.subtitle"))
                        .font(RoomTheme.font(12.5, weight: .semibold, relativeTo: .caption1, maxScale: 1.15))
                        .foregroundStyle(RoomTheme.secondary)
                        .multilineTextAlignment(.center)
                }

                VStack(spacing: 10) {
                    ForEach(neighbors, id: \.customer) { entry in
                        HStack(alignment: .top, spacing: 10) {
                            Image(entry.avatar)
                                .resizable()
                                .scaledToFill()
                                .frame(width: 44, height: 44)
                                .clipShape(Circle())
                                .overlay(Circle().strokeBorder(RoomTheme.wood.opacity(0.65), lineWidth: 1.1))
                                .accessibilityHidden(true)

                            VStack(alignment: .leading, spacing: 3) {
                                Text(GameStrings.customerName(entry.customer))
                                    .font(RoomTheme.font(13, weight: .heavy, relativeTo: .footnote, maxScale: 1.15))
                                    .foregroundStyle(RoomTheme.coralDeep)
                                Text(GameStrings.text(entry.noteKey))
                                    .font(RoomTheme.font(12.5, weight: .semibold, relativeTo: .caption1, maxScale: 1.15))
                                    .foregroundStyle(RoomTheme.ink)
                                    .fixedSize(horizontal: false, vertical: true)
                            }
                            .frame(maxWidth: .infinity, alignment: .leading)
                        }
                        .padding(10)
                        .background(RoomTheme.rewardPaper, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                        .overlay(
                            RoundedRectangle(cornerRadius: 14, style: .continuous)
                                .strokeBorder(RoomTheme.wood.opacity(colorScheme == .dark ? 0.42 : 0.55), lineWidth: 0.9)
                        )
                    }
                }

                VStack(spacing: 8) {
                    Button(GameStrings.text("housewarming.viewPoster"), action: onViewPoster)
                        .buttonStyle(WarmButtonStyle())
                        .accessibilityIdentifier("loftHousewarmingViewPosterButton")

                    Button(GameStrings.text("housewarming.keep"), action: onKeep)
                        .buttonStyle(SoftPaperButtonStyle())
                        .accessibilityIdentifier("loftHousewarmingKeepButton")
                }
            }
            .padding(20)
            .frame(maxWidth: 356)
            .background(RoomTheme.paper, in: RoundedRectangle(cornerRadius: 26, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 26, style: .continuous)
                    .strokeBorder(RoomTheme.wood.opacity(0.70), lineWidth: 1.2)
            )
            .shadow(color: .black.opacity(0.24), radius: 18, y: 10)
            .padding(.horizontal, 20)
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("loftHousewarmingOverlay")
        .dynamicTypeSize(...DynamicTypeSize.xxxLarge)
    }
}
