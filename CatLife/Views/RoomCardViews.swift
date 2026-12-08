import SwiftUI
import UIKit
import CatGameCore

// MARK: - Shared Room Stage Geometry & Skin Styling (Home + Room Card + M4 Visitor)

enum RoomStageSkinMath {
    static func tintColor(_ skin: RoomSkinID) -> Color? {
        switch skin {
        case .defaultSkin: nil
        case .honey: Color(red: 214 / 255, green: 138 / 255, blue: 58 / 255).opacity(0.11)
        case .mint: Color(red: 118 / 255, green: 196 / 255, blue: 156 / 255).opacity(0.10)
        case .sakura: Color(red: 240 / 255, green: 150 / 255, blue: 172 / 255).opacity(0.10)
        }
    }

    static func decoSpot(for room: RoomID) -> (x: Double, bottom: Double, w: Double) {
        switch room {
        case .livingroom: (0.68, 0.31, 0.20)
        case .bedroom: (0.20, 0.25, 0.18)
        case .entrance: (0.46, 0.36, 0.16)
        case .balcony: (0.36, 0.47, 0.18)
        case .loft: (0.18, 0.38, 0.16)
        }
    }

    static func layerOrder(_ layer: FurnitureLayer) -> Int {
        switch layer {
        case .flat: 0
        case .wall: 1
        case .floor: 2
        }
    }

    static func sortedRoomFurniture(_ layout: [PlacedFurniture], in room: RoomID) -> [PlacedFurniture] {
        layout
            .filter { $0.room == room }
            .sorted { lhs, rhs in
                let lLayer = layerOrder(DiaryCatalog.furnitureDef(lhs.id)?.layer ?? .floor)
                let rLayer = layerOrder(DiaryCatalog.furnitureDef(rhs.id)?.layer ?? .floor)
                if lLayer != rLayer { return lLayer < rLayer }
                return lhs.bottom < rhs.bottom
            }
    }

    static func furnitureSize(_ id: FurnitureID, frameWidth: CGFloat) -> CGFloat {
        switch id {
        case .xmasStocking: return frameWidth * 0.28
        case .xmasTree: return frameWidth * 0.30
        case .xmasGiftbed: return frameWidth * 0.31
        default: break
        }
        switch DiaryCatalog.furnitureDef(id)?.layer ?? .floor {
        case .flat: return frameWidth * 0.42
        case .wall: return frameWidth * 0.30
        case .floor: return frameWidth * 0.31
        }
    }
}

struct RoomStageSnapshotData: Equatable {
    let room: RoomID
    let light: SceneLight
    let activeSkin: RoomSkinID
    let placedFurniture: [PlacedFurniture]
    let xiaojuStage: CatGrowthStage?
    let xiaojuPose: CatHomePose
    let showsXueqiu: Bool
    let xueqiuPose: CatHomePose
    var featuredFurniture: FurnitureID? = nil
    var renovation: RenovationState? = nil
}

/// Reusable static/interactive room canvas renderer shared by `HomeRoomCardPosterView` (M3) and `VisitorOverlayView` (M4).
struct RoomStageSnapshotView: View {
    let data: RoomStageSnapshotData

    private enum StageActor: Identifiable {
        case furniture(PlacedFurniture)
        case xiaoju(stage: CatGrowthStage, pose: CatHomePose, x: Double, y: Double)
        case xueqiu(pose: CatHomePose, x: Double, y: Double)

        var id: String {
            switch self {
            case .furniture(let p): "furn_\(p.id.rawValue)"
            case .xiaoju: "cat_xiaoju"
            case .xueqiu: "cat_xueqiu"
            }
        }

        var sortLayer: Int {
            switch self {
            case .furniture(let p):
                RoomStageSkinMath.layerOrder(DiaryCatalog.furnitureDef(p.id)?.layer ?? .floor)
            case .xiaoju, .xueqiu:
                RoomStageSkinMath.layerOrder(.floor)
            }
        }

        var sortBottom: Double {
            switch self {
            case .furniture(let p): p.bottom
            case .xiaoju(_, _, _, let y): y + 0.08
            case .xueqiu(_, _, let y): y + 0.08
            }
        }
    }

    private var orderedActors: [StageActor] {
        var actors: [StageActor] = data.placedFurniture.map { .furniture($0) }
        let feet = data.room.defaultXiaojuSpot
        let xiaojuX = data.showsXueqiu ? min(feet.x, RoomID.maxXiaojuXWithXueqiu) : feet.x
        if let stage = data.xiaojuStage {
            actors.append(.xiaoju(stage: stage, pose: data.xiaojuPose, x: xiaojuX, y: feet.y))
        }
        if data.showsXueqiu {
            let xqSpot = RoomID.defaultXueqiuSpot
            actors.append(.xueqiu(pose: data.xueqiuPose, x: xqSpot.x, y: xqSpot.y))
        }
        return actors.sorted { lhs, rhs in
            if lhs.sortLayer != rhs.sortLayer { return lhs.sortLayer < rhs.sortLayer }
            return lhs.sortBottom < rhs.sortBottom
        }
    }

    static func stageFrame(for data: RoomStageSnapshotData, in size: CGSize) -> CGRect {
        let W = max(1, size.width)
        let H = max(1, size.height)
        if H >= W * 1.4 {
            return SceneCanvasLayout.sceneFrame(in: size, maxCropTop: 0.16)
        }
        // 5:4 landscape room-card framing (`shareCards.ts:drawHomeCard`):
        // focus on the warm floor, furniture, and resident cats, panning or zooming to keep cats and `featuredFurniture` fully inside the frame.
        let baseH = W * SceneCanvasLayout.backgroundRatio
        let feetYTarget = H * (218.0 / 336.0)
        let defaultBaseY = min(0, max(H - baseH, feetYTarget - baseH * CGFloat(data.room.defaultXiaojuSpot.y)))
        var winTop = -defaultBaseY
        var winBottom = winTop + H

        let pad = 11.5 * (W / 500.0)
        var reqTop: CGFloat?
        var reqBottom: CGFloat?
        func includeVerticalBounds(top: CGFloat, bottom: CGFloat) {
            let clampedTop = max(0, top)
            let clampedBottom = min(baseH, bottom)
            reqTop = reqTop.map { min($0, clampedTop) } ?? clampedTop
            reqBottom = reqBottom.map { max($0, clampedBottom) } ?? clampedBottom
        }

        if let stage = data.xiaojuStage {
            let catSize = W * 0.41 * stage.displayScale
            let catCenterY = baseH * CGFloat(data.room.defaultXiaojuSpot.y)
            includeVerticalBounds(
                top: catCenterY - catSize * 0.45 - pad,
                bottom: catCenterY + catSize * 0.45 + pad
            )
        }
        if data.showsXueqiu {
            let xqSize = W * 0.37
            let xqCenterY = baseH * CGFloat(RoomID.defaultXueqiuSpot.y)
            includeVerticalBounds(
                top: xqCenterY - xqSize * 0.45 - pad,
                bottom: xqCenterY + xqSize * 0.45 + pad
            )
        }
        if let featured = data.featuredFurniture,
           let def = DiaryCatalog.furnitureDef(featured) {
            let placed = data.placedFurniture.first(where: { $0.id == featured })
            let fBottom = placed?.bottom ?? def.defaultBottom
            let furnSide = RoomStageSkinMath.furnitureSize(featured, frameWidth: W)
            let centerY = baseH * CGFloat(fBottom) - furnSide * 0.42
            includeVerticalBounds(
                top: centerY - furnSide * 0.44 - pad,
                bottom: centerY + furnSide * 0.44 + pad
            )
        }

        if let reqTop, let reqBottom {
            let reqSpan = reqBottom - reqTop
            if reqSpan > H {
                let scale = H / reqSpan
                let finalW = W * scale
                let finalH = baseH * scale
                let finalY = -reqTop * scale
                return CGRect(x: (W - finalW) / 2, y: finalY, width: finalW, height: finalH)
            }
            if reqBottom > winBottom {
                winBottom = reqBottom
                winTop = max(0, winBottom - H)
            }
            if reqTop < winTop {
                winTop = reqTop
                winBottom = min(baseH, winTop + H)
            }
            winTop = max(0, min(baseH - H, winTop))
        }

        return CGRect(x: 0, y: -winTop, width: W, height: baseH)
    }

    static func primaryCatRect(for data: RoomStageSnapshotData, in size: CGSize) -> CGRect {
        let frame = stageFrame(for: data, in: size)
        let feet = data.room.defaultXiaojuSpot
        let xiaojuX = data.showsXueqiu ? min(feet.x, RoomID.maxXiaojuXWithXueqiu) : feet.x
        let stage = data.xiaojuStage ?? .kitten
        let catSize = frame.width * 0.41 * stage.displayScale
        let cx = frame.minX + frame.width * CGFloat(xiaojuX)
        let cy = frame.minY + frame.height * CGFloat(feet.y)
        return CGRect(x: cx - catSize / 2, y: cy - catSize / 2, width: catSize, height: catSize)
    }

    var body: some View {
        GeometryReader { geo in
            let frame = Self.stageFrame(for: data, in: geo.size)
            ZStack {
                RoomTheme.edgeBackdrop(for: data.light)

                Image(decorative: data.light.backgroundAssetName(base: data.room.backgroundBaseKey))
                    .resizable()
                    .frame(width: frame.width, height: frame.height)
                    .position(x: frame.midX, y: frame.midY)

                if data.room == .loft {
                    LoftRoomLayersView(
                        renovation: data.renovation ?? .empty,
                        light: data.light,
                        frame: frame
                    )
                }

                if let tint = RoomStageSkinMath.tintColor(data.activeSkin) {
                    tint
                        .frame(width: frame.width, height: frame.height)
                        .position(x: frame.midX, y: frame.midY)
                }

                if let decoAsset = data.activeSkin.decoAssetName {
                    let spot = RoomStageSkinMath.decoSpot(for: data.room)
                    let dw = frame.width * CGFloat(spot.w)
                    Image(decorative: decoAsset)
                        .resizable()
                        .scaledToFit()
                        .frame(width: dw, height: dw)
                        .position(
                            x: frame.minX + frame.width * CGFloat(spot.x),
                            y: frame.minY + frame.height * CGFloat(spot.bottom) - dw * 0.45
                        )
                }

                if data.light == .night {
                    RadialGradient(
                        colors: [.clear, Color.black.opacity(0.20)],
                        center: .center,
                        startRadius: frame.width * 0.30,
                        endRadius: frame.height * 0.62
                    )
                }

                ForEach(orderedActors) { actor in
                    switch actor {
                    case .furniture(let placed):
                        let size = RoomStageSkinMath.furnitureSize(placed.id, frameWidth: frame.width)
                        let rawPx = frame.minX + frame.width * CGFloat(placed.x)
                        let minXBound = max(0, frame.minX) + size * 0.45
                        let maxXBound = min(geo.size.width, frame.maxX) - size * 0.45
                        let px = minXBound <= maxXBound
                            ? min(maxXBound, max(minXBound, rawPx))
                            : (minXBound + maxXBound) / 2
                        let py = frame.minY + frame.height * CGFloat(placed.bottom) - size * 0.42
                        ZStack {
                            if (DiaryCatalog.furnitureDef(placed.id)?.layer ?? .floor) == .floor {
                                Ellipse()
                                    .fill(Color.black.opacity(0.14))
                                    .frame(width: size * 0.68, height: size * 0.14)
                                    .blur(radius: 4)
                                    .offset(y: size * 0.26)
                            }
                            Image(decorative: placed.id.assetName)
                                .resizable()
                                .scaledToFit()
                                .frame(width: size, height: size)
                                .scaleEffect(x: placed.flip ? -1 : 1, y: 1)
                        }
                        .position(x: px, y: py)

                    case .xiaoju(let stage, let pose, let x, let y):
                        let catSize = frame.width * 0.41 * stage.displayScale
                        let cx = frame.minX + frame.width * CGFloat(x)
                        let cy = frame.minY + frame.height * CGFloat(y)
                        ZStack {
                            Ellipse()
                                .fill(Color.black.opacity(0.18))
                                .frame(width: catSize * 0.68, height: catSize * 0.16)
                                .blur(radius: 5)
                                .offset(y: catSize * 0.38)
                            Image(decorative: pose.assetName(stage: stage, cat: .primary))
                                .resizable()
                                .scaledToFit()
                                .frame(width: catSize, height: catSize)
                        }
                        .position(x: cx, y: cy)

                    case .xueqiu(let pose, let x, let y):
                        let catSize = frame.width * 0.37
                        let rawX = frame.minX + frame.width * CGFloat(x)
                        let minCatX = max(0, frame.minX) + catSize * 0.44
                        let maxCatX = min(geo.size.width, frame.maxX) - catSize * 0.44
                        let clampedX = minCatX <= maxCatX
                            ? min(maxCatX, max(minCatX, rawX))
                            : (minCatX + maxCatX) / 2
                        let rawY = frame.minY + frame.height * CGFloat(y)
                        let clampedY = min(geo.size.height - catSize * 0.46, max(catSize * 0.46, rawY))
                        ZStack {
                            Ellipse()
                                .fill(Color.black.opacity(0.16))
                                .frame(width: catSize * 0.65, height: catSize * 0.15)
                                .blur(radius: 5)
                                .offset(y: catSize * 0.38)
                            Image(decorative: pose.assetName(cat: .xueqiu))
                                .resizable()
                                .scaledToFit()
                                .frame(width: catSize, height: catSize)
                        }
                        .position(x: clampedX, y: clampedY)
                    }
                }
            }
            .frame(width: geo.size.width, height: geo.size.height)
            .clipped()
            .accessibilityHidden(true)
        }
    }
}

// MARK: - 5:4 HD Cat Room Keepsake Card (`500×400` @2x = `1000×800 px`)

struct HomeRoomCardPosterView: View {
    static let exportWidth: CGFloat = 500
    static let exportHeight: CGFloat = 400
    private static let footerRatio: CGFloat = 64.0 / 400.0

    let snapshot: RoomStageSnapshotData
    let primaryCatName: String
    let bondLevel: Int
    let photosCollected: Int
    let photosTotal: Int
    /// Reserved for M4 Universal Links QR code (`nil` in M3).
    var qrImage: Image? = nil
    var compact: Bool = false

    private static let creamFooter = Color(red: 1.000, green: 0.980, blue: 0.949)
    private static let espressoInk = Color(red: 0.306, green: 0.208, blue: 0.141)
    private static let walnutMuted = Color(red: 0.431, green: 0.314, blue: 0.235)
    private static let cedarRule = Color(red: 0.871, green: 0.753, blue: 0.608)
    private static let persimmonHeart = Color(red: 0.776, green: 0.298, blue: 0.102)

    var accessibilitySummary: String {
        let roomLabel = GameStrings.roomName(snapshot.room)
        var catsPresent: [String] = []
        if snapshot.xiaojuStage != nil {
            catsPresent.append(primaryCatName)
        }
        if snapshot.showsXueqiu {
            catsPresent.append(GameStrings.catName(.xueqiu))
        }
        if catsPresent.count == 2 {
            let pair = GameStrings.format("roomCard.a11yCatsPair", catsPresent[0], catsPresent[1])
            return GameStrings.format("roomCard.a11yWithCats", roomLabel, pair, bondLevel, photosCollected, photosTotal)
        } else if let onlyCat = catsPresent.first {
            return GameStrings.format("roomCard.a11yWithCats", roomLabel, onlyCat, bondLevel, photosCollected, photosTotal)
        } else {
            return GameStrings.format("roomCard.a11yNoCats", roomLabel, bondLevel, photosCollected, photosTotal)
        }
    }

    private var cardBody: some View {
        GeometryReader { geo in
            let w = geo.size.width
            let h = geo.size.height
            let footerH = round(h * Self.footerRatio)
            let artH = max(1, h - footerH)
            let scale = w / Self.exportWidth

            VStack(spacing: 0) {
                RoomStageSnapshotView(data: snapshot)
                    .frame(width: w, height: artH)

                HStack(alignment: .center, spacing: 10 * scale) {
                    Text(GameStrings.format("roomCard.bondFormat", primaryCatName, bondLevel))
                        .font(.system(size: max(13, 21 * scale), weight: .heavy, design: .rounded))
                        .foregroundStyle(Self.espressoInk)
                        .lineLimit(1)
                        .minimumScaleFactor(0.72)

                    Spacer(minLength: 6 * scale)

                    VStack(alignment: .trailing, spacing: 2 * scale) {
                        Text(GameStrings.format("roomCard.diaryFormat", photosCollected, photosTotal))
                            .font(.system(size: max(12, 18 * scale), weight: .heavy, design: .rounded))
                            .monospacedDigit()
                            .foregroundStyle(Self.persimmonHeart)
                            .lineLimit(1)
                        Text(GameStrings.text("app.title"))
                            .font(.system(size: max(11, 12.5 * scale), weight: .bold, design: .rounded))
                            .foregroundStyle(Self.walnutMuted)
                            .lineLimit(1)
                    }

                    if let qrImage {
                        qrImage
                            .interpolation(.none)
                            .resizable()
                            .scaledToFit()
                            .frame(width: 48 * scale, height: 48 * scale)
                            .padding(3 * scale)
                            .background(Color.white, in: RoundedRectangle(cornerRadius: 6 * scale, style: .continuous))
                            .overlay(
                                RoundedRectangle(cornerRadius: 6 * scale, style: .continuous)
                                    .stroke(Self.cedarRule, lineWidth: 1)
                            )
                            .accessibilityHidden(true)
                    }
                }
                .padding(.horizontal, 18 * scale)
                .frame(width: w, height: footerH)
                .background(Self.creamFooter)
                .overlay(alignment: .top) {
                    Rectangle()
                        .fill(Self.cedarRule.opacity(0.85))
                        .frame(height: 1)
                }
                .accessibilityHidden(true)
            }
        }
        .aspectRatio(5.0 / 4.0, contentMode: .fit)
        .clipShape(RoundedRectangle(cornerRadius: compact ? 16 : 0, style: .continuous))
        .overlay {
            if compact {
                RoundedRectangle(cornerRadius: 16, style: .continuous)
                    .strokeBorder(Self.cedarRule, lineWidth: 1.4)
            }
        }
        .environment(\.colorScheme, .light)
        .dynamicTypeSize(.large)
    }

    var body: some View {
        Group {
            if compact {
                cardBody
            } else {
                cardBody
                    .frame(width: Self.exportWidth, height: Self.exportHeight)
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(accessibilitySummary)
    }

    @MainActor
    static func renderUIImage(
        snapshot: RoomStageSnapshotData,
        primaryCatName: String,
        bondLevel: Int,
        photosCollected: Int,
        photosTotal: Int,
        qrImage: Image? = nil
    ) -> UIImage? {
        let poster = HomeRoomCardPosterView(
            snapshot: snapshot,
            primaryCatName: primaryCatName,
            bondLevel: bondLevel,
            photosCollected: photosCollected,
            photosTotal: photosTotal,
            qrImage: qrImage,
            compact: false
        )
        let renderer = ImageRenderer(content: poster)
        renderer.scale = 2.0
        return renderer.uiImage
    }
}

struct RoomCardShareButton: View {
    let snapshot: RoomStageSnapshotData
    let primaryCatName: String
    let bondLevel: Int
    let photosCollected: Int
    let photosTotal: Int
    let shareTitle: String
    var visitURL: URL? = nil
    var fallbackAssetName: String? = nil
    var labelKey: String = "roomCard.shareButton"
    var usePrimaryCTAStyle: Bool = false
    var expandHorizontally: Bool = false

    @State private var renderedImage: Image?
    @State private var renderedSignature: String = ""

    private var signature: String {
        let layoutSig = snapshot.placedFurniture.map { "\($0.id.rawValue)@\($0.x),\($0.bottom),\($0.flip)" }.joined(separator: ";")
        return "\(snapshot.room.rawValue)|\(snapshot.light.rawValue)|\(snapshot.activeSkin.rawValue)|\(layoutSig)|\(snapshot.xiaojuStage?.rawValue ?? "none")|\(snapshot.xiaojuPose.rawValue)|\(snapshot.showsXueqiu)|\(snapshot.xueqiuPose.rawValue)|\(snapshot.featuredFurniture?.rawValue ?? "")|\(primaryCatName)|\(bondLevel)|\(photosCollected)/\(photosTotal)|\(visitURL?.absoluteString ?? "")|\(GameLocalization.shared.cacheSignature)"
    }

    private var shareMessageText: String {
        if let visitURL {
            return "\(shareTitle)\n\(visitURL.absoluteString)"
        }
        return shareTitle
    }

    private var fallbackImage: Image {
        if let fallbackAssetName, let uiImg = UIImage(named: fallbackAssetName) {
            return Image(uiImage: uiImg)
        }
        let bgAsset = snapshot.light.backgroundAssetName(base: snapshot.room.backgroundBaseKey)
        if let uiImg = UIImage(named: bgAsset) ?? UIImage(named: DiaryCatalog.tutorialPhotoID) {
            return Image(uiImage: uiImg)
        }
        return Image(DiaryCatalog.tutorialPhotoID)
    }

    var body: some View {
        let currentSig = signature
        let activeImage = (renderedSignature == currentSig ? renderedImage : nil) ?? fallbackImage
        let link = ShareLink(
            item: activeImage,
            subject: Text(shareTitle),
            message: Text(shareMessageText),
            preview: SharePreview(shareTitle, image: activeImage)
        ) {
            HStack(spacing: 6) {
                Image(systemName: "square.and.arrow.up")
                    .font(.system(size: 14, weight: .bold))
                Text(GameStrings.text(labelKey))
                    .font(RoomTheme.font(15, weight: .heavy, relativeTo: .subheadline, maxScale: 1.22))
                    .lineLimit(1)
                    .minimumScaleFactor(0.72)
            }
            .frame(maxWidth: expandHorizontally ? .infinity : nil)
        }
        .onAppear {
            renderIfNeeded(for: currentSig)
        }
        .onChange(of: currentSig) { _, nextSig in
            renderIfNeeded(for: nextSig)
        }

        if usePrimaryCTAStyle {
            link.buttonStyle(WarmButtonStyle(fill: RoomTheme.coral, shadowColor: RoomTheme.coralShadow))
        } else {
            link.buttonStyle(SoftPaperButtonStyle())
        }
    }

    @MainActor
    private func renderIfNeeded(for sig: String) {
        guard renderedSignature != sig || renderedImage == nil else { return }
        if let uiImage = HomeRoomCardPosterView.renderUIImage(
            snapshot: snapshot,
            primaryCatName: primaryCatName,
            bondLevel: bondLevel,
            photosCollected: photosCollected,
            photosTotal: photosTotal,
            qrImage: VisitQRCodeRenderer.makeImage(for: visitURL)
        ) {
            renderedImage = Image(uiImage: uiImage)
        } else {
            renderedImage = nil
        }
        renderedSignature = sig
    }
}

struct RoomCardShareSheetView: View {
    @Bindable var store: DiaryAppStore
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        let snap = store.roomStageSnapshot(for: store.activeRoom)
        let progress = store.photoProgress
        let shareTitle = store.homeShareTitle
        let visitURL = store.homeVisitURL(for: store.activeRoom)

        NavigationStack {
            ScrollView {
                VStack(spacing: 16) {
                    ZStack(alignment: .top) {
                        VStack(spacing: 12) {
                            HomeRoomCardPosterView(
                                snapshot: snap,
                                primaryCatName: GameStrings.catName(.primary),
                                bondLevel: store.state.primaryCat.level,
                                photosCollected: progress.got,
                                photosTotal: progress.total,
                                qrImage: VisitQRCodeRenderer.makeImage(for: visitURL),
                                compact: true
                            )
                            .shadow(color: .black.opacity(0.10), radius: 8, y: 4)
                            .accessibilityIdentifier("roomCardPreviewPoster")

                            Text("“\(shareTitle)”")
                                .font(RoomTheme.font(14, weight: .semibold, relativeTo: .subheadline, maxScale: 1.35))
                                .foregroundStyle(RoomTheme.secondary)
                                .multilineTextAlignment(.center)
                                .fixedSize(horizontal: false, vertical: true)
                                .padding(.horizontal, 6)
                        }
                        .padding(14)
                        .background(RoomTheme.paper, in: RoundedRectangle(cornerRadius: RoomTheme.Radius.panel, style: .continuous))
                        .overlay(
                            RoundedRectangle(cornerRadius: RoomTheme.Radius.panel, style: .continuous)
                                .strokeBorder(RoomTheme.wood.opacity(0.8), lineWidth: 1.2)
                        )
                        .shadow(color: .black.opacity(0.08), radius: 8, y: 3)

                        WashiTapeStrip(tint: RoomTheme.coral.opacity(0.48), width: 58)
                            .offset(y: -6)
                    }
                    .padding(.top, 8)

                    VStack(spacing: 10) {
                        RoomCardShareButton(
                            snapshot: snap,
                            primaryCatName: GameStrings.catName(.primary),
                            bondLevel: store.state.primaryCat.level,
                            photosCollected: progress.got,
                            photosTotal: progress.total,
                            shareTitle: shareTitle,
                            visitURL: visitURL,
                            labelKey: "roomCard.shareButton",
                            usePrimaryCTAStyle: true,
                            expandHorizontally: true
                        )
                        .accessibilityIdentifier("roomCardPrimaryShareButton")

                        if let visitURL {
                            Button {
                                UIPasteboard.general.string = visitURL.absoluteString
                                store.notices.show(GameStrings.text("roomCard.linkCopiedToast"))
                            } label: {
                                HStack(spacing: 6) {
                                    Image(systemName: "link")
                                        .font(.system(size: 14, weight: .bold))
                                    Text(GameStrings.text("roomCard.copyLink"))
                                        .font(RoomTheme.font(14.5, weight: .heavy, relativeTo: .subheadline, maxScale: 1.22))
                                        .lineLimit(1)
                                        .minimumScaleFactor(0.75)
                                }
                                .frame(maxWidth: .infinity)
                            }
                            .buttonStyle(SoftPaperButtonStyle())
                            .accessibilityIdentifier("roomCardCopyLinkButton")
                        }
                    }
                }
                .padding(18)
            }
            .scrollBounceBehavior(.basedOnSize)
            .background(RoomTheme.cream.ignoresSafeArea())
            .navigationTitle(GameStrings.text("roomCard.sheetTitle"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button(GameStrings.text("common.done")) {
                        dismiss()
                    }
                    .fontWeight(.bold)
                    .foregroundStyle(RoomTheme.coralDeep)
                    .accessibilityIdentifier("roomCardDoneButton")
                }
            }
        }
        .presentationDetents([.large])
    }
}
