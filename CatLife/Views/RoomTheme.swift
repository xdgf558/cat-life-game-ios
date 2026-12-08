import SwiftUI
import UIKit
import CatGameCore

// MARK: - Sunlit Washi & Cedar Sketchbook Design System
// Dual-appearance semantic palette:
// - Light ("Sunlit Washi"): warm cotton paper (#FFFAF2), straw cream (#F5E9D6), roasted espresso ink (#4E3524)
// - Dark ("Warm Cedar Lamp"): hearth walnut (#211914), lamp-lit cedar (#2D231C), warm ivory ink (#F6ECE0)
// Persimmon (`coral`) is the sole primary CTA color; sage (`mint`) is reserved for completed / deliverable states.

enum RoomTheme {
    private static func adaptive(light: (CGFloat, CGFloat, CGFloat), dark: (CGFloat, CGFloat, CGFloat)) -> Color {
        Color(
            uiColor: UIColor { traits in
                let rgb = traits.userInterfaceStyle == .dark ? dark : light
                return UIColor(red: rgb.0, green: rgb.1, blue: rgb.2, alpha: 1.0)
            }
        )
    }

    // MARK: Semantic Surfaces & Ink
    static let cream = adaptive(light: (0.961, 0.914, 0.839), dark: (0.129, 0.098, 0.078))       // #F5E9D6 / #211914
    static let paper = adaptive(light: (1.000, 0.980, 0.949), dark: (0.176, 0.137, 0.110))       // #FFFAF2 / #2D231C
    static let warmIvory = adaptive(light: (0.996, 0.973, 0.925), dark: (0.204, 0.157, 0.125))   // #FEF8EC / #342820
    static let recessedLinen = adaptive(light: (0.929, 0.878, 0.792), dark: (0.235, 0.180, 0.145)) // #EDE0CA / #3C2E25
    static let track = recessedLinen
    static let chipBg = adaptive(light: (0.949, 0.902, 0.827), dark: (0.224, 0.173, 0.137))      // #F2E6D3 / #392C23

    static let ink = adaptive(light: (0.306, 0.208, 0.141), dark: (0.965, 0.925, 0.878))         // #4E3524 / #F6ECE0
    static let secondary = adaptive(light: (0.431, 0.314, 0.235), dark: (0.831, 0.745, 0.667))   // #6E503C / #D4BEAA

    static let wood = adaptive(light: (0.871, 0.753, 0.608), dark: (0.376, 0.290, 0.227))        // #DEC09B / #604A3A
    static let woodDeep = adaptive(light: (0.525, 0.384, 0.255), dark: (0.635, 0.510, 0.404))    // #866241 / #A28267

    // MARK: Semantic Accents & States (WCAG AA ≥4.5:1 verified)
    // `coral` & `mint` guarantee ≥4.5:1 with `.white` button labels in both Light & Dark.
    // `coralDeep` & `darkMint` guarantee ≥4.5:1 as foreground text/icons on `paper`, `cream`, and pale tints.
    static let coral = adaptive(light: (0.776, 0.298, 0.102), dark: (0.784, 0.306, 0.110))       // #C64C1A / #C84E1C
    static let coralDeep = adaptive(light: (0.702, 0.259, 0.078), dark: (0.957, 0.604, 0.392))   // #B34214 / #F49A64
    static let coralShadow = Color(red: 0.46, green: 0.17, blue: 0.05)
    static let paleCoral = adaptive(light: (0.988, 0.918, 0.851), dark: (0.290, 0.184, 0.129))   // #FCEAD9 / #4A2F21
    static let coralBorder = adaptive(light: (0.918, 0.690, 0.525), dark: (0.620, 0.380, 0.247))

    static let mint = adaptive(light: (0.157, 0.506, 0.369), dark: (0.165, 0.514, 0.376))        // #28815E / #2A8360
    static let darkMint = adaptive(light: (0.106, 0.388, 0.278), dark: (0.549, 0.878, 0.745))    // #1B6347 / #8CE0BE
    static let paleMint = adaptive(light: (0.890, 0.957, 0.922), dark: (0.122, 0.231, 0.188))    // #E3F4EB / #1F3B30
    static let mintShadow = Color(red: 0.08, green: 0.30, blue: 0.21)

    static let polaroidPaper = adaptive(light: (1.000, 0.996, 0.988), dark: (0.216, 0.169, 0.133)) // #FFFEFC / #372B22
    static let rewardPaper = adaptive(light: (1.000, 0.965, 0.894), dark: (0.224, 0.173, 0.122)) // #FFF6E4 / #392C1F
    static let rewardBorder = adaptive(light: (0.898, 0.745, 0.514), dark: (0.520, 0.400, 0.240))
    static let festivePaper = adaptive(light: (0.992, 0.965, 0.925), dark: (0.239, 0.176, 0.145)) // #FDF6EC / #3D2D25
    static let festiveBerry = adaptive(light: (0.659, 0.239, 0.278), dark: (0.690, 0.267, 0.306)) // #A83D47 / #B0444E
    static let festiveBerryText = adaptive(light: (0.635, 0.220, 0.259), dark: (0.949, 0.576, 0.608))
    static let festivePine = adaptive(light: (0.220, 0.459, 0.318), dark: (0.243, 0.490, 0.345))  // #387551 / #3E7D58
    static let festivePineText = adaptive(light: (0.200, 0.431, 0.298), dark: (0.580, 0.855, 0.686))

    static let gold = adaptive(light: (0.745, 0.490, 0.086), dark: (0.929, 0.714, 0.275))        // #BE7D16 / #EDB646
    static let sky = adaptive(light: (0.220, 0.486, 0.675), dark: (0.510, 0.769, 0.925))
    static let lilac = adaptive(light: (0.490, 0.337, 0.604), dark: (0.757, 0.627, 0.867))
    static let heartPink = adaptive(light: (0.835, 0.310, 0.412), dark: (0.949, 0.529, 0.608))

    // MARK: Physical Scene & Export-Invariant Tokens
    // Painted workbench mat & exported Polaroids keep physical daylight linen/paper hues across OS appearances.
    static let rareBadgeFill = Color(red: 242 / 255, green: 193 / 255, blue: 78 / 255)           // #F2C14E
    static let rareBadgeInk = Color(red: 82 / 255, green: 54 / 255, blue: 32 / 255)              // #523620 (6.69:1)
    static let matTileLight = Color(red: 0.985, green: 0.953, blue: 0.886)
    static let matTileAlt = Color(red: 0.957, green: 0.912, blue: 0.824)
    static let matSelectedFill = Color(red: 0.992, green: 0.902, blue: 0.820)
    static let matMergeFill = Color(red: 0.855, green: 0.953, blue: 0.890)
    static let matLine = Color(red: 0.80, green: 0.68, blue: 0.52)
    static let matInk = Color(red: 0.306, green: 0.208, blue: 0.141)

    static func edgeBackdrop(for light: SceneLight) -> Color {
        switch light {
        case .day: Color(red: 0.957, green: 0.855, blue: 0.710)
        case .night: Color(red: 0.255, green: 0.184, blue: 0.133)
        case .rain: Color(red: 0.820, green: 0.745, blue: 0.655)
        }
    }

    // MARK: Corner & Spacing Hierarchy
    enum Radius {
        static let dock: CGFloat = 22
        static let panel: CGFloat = 24
        static let card: CGFloat = 15
        static let control: CGFloat = 13
        static let tile: CGFloat = 10
    }

    enum Space {
        static let xs: CGFloat = 4
        static let sm: CGFloat = 8
        static let md: CGFloat = 12
        static let lg: CGFloat = 16
        static let xl: CGFloat = 24
    }

    // MARK: Dynamic Type Rounded Font Scale (11pt HIG Floor)
    private static func swiftUITextStyle(for baseSize: CGFloat, relativeTo textStyle: UIFont.TextStyle) -> Font.TextStyle {
        let clamped = max(11.0, baseSize)
        if textStyle != .body {
            switch textStyle {
            case .largeTitle: return .largeTitle
            case .title1: return .title
            case .title2: return .title2
            case .title3: return .title3
            case .headline: return .headline
            case .subheadline: return clamped < 14.0 ? .footnote : .subheadline
            case .callout: return .callout
            case .footnote: return .footnote
            case .caption1: return .caption
            case .caption2: return .caption2
            default: break
            }
        }
        switch clamped {
        case ..<11.5: return .caption2
        case ..<12.5: return .caption
        case ..<14.0: return .footnote
        case ..<15.8: return .subheadline
        case ..<16.8: return .callout
        case ..<19.0: return .body
        case ..<21.5: return .title3
        case ..<25.0: return .title2
        default: return .title
        }
    }

    static func font(
        _ baseSize: CGFloat,
        weight: Font.Weight = .bold,
        relativeTo textStyle: UIFont.TextStyle = .body,
        maxScale: CGFloat = 1.32
    ) -> Font {
        _ = maxScale
        let style = swiftUITextStyle(for: baseSize, relativeTo: textStyle)
        return .system(style, design: .rounded, weight: weight)
    }

    static var displayFont: Font { .system(.title, design: .rounded, weight: .black) }
    static var headlineFont: Font { .system(.headline, design: .rounded, weight: .heavy) }
    static var titleFont: Font { .system(.subheadline, design: .rounded, weight: .heavy) }
    static var bodyFont: Font { .system(.body, design: .rounded, weight: .medium) }
    static var controlFont: Font { .system(.footnote, design: .rounded, weight: .heavy) }
    static var badgeFont: Font { .system(.caption2, design: .rounded, weight: .heavy) }
}

// MARK: - Precision Art-Aligned Scene Geometry (13:6 artwork ratio)

enum SceneCanvasLayout {
    static let backgroundRatio: CGFloat = 13.0 / 6.0

    /// Exact normalized inner cream mat coordinates measured on `bg_workshop.jpg`.
    static let workshopMat = (left: CGFloat(0.062), top: CGFloat(0.384), right: CGFloat(0.938), bottom: CGFloat(0.819))
    static let workshopTableBottom: CGFloat = 0.876

    static func sceneFrame(in size: CGSize, maxCropTop: CGFloat) -> CGRect {
        var w = min(size.width, size.height / ((1 - maxCropTop) * backgroundRatio))
        if w * backgroundRatio < size.height {
            w = size.height / backgroundRatio
        }
        let h = w * backgroundRatio
        return CGRect(x: (size.width - w) / 2, y: size.height - h, width: w, height: h)
    }

    /// Guarantees space for both the top HUD + order strip above the mat and the unified craft dock at the bottom.
    static func workshopFrame(in size: CGSize, safeTop: CGFloat, safeBottom: CGFloat = 0, headerHeight: CGFloat = 64) -> CGRect {
        let base = sceneFrame(in: size, maxCropTop: 0.24)
        let minMatTop = safeTop + 48 + headerHeight + 8
        let maxMatBottom = size.height - max(10, safeBottom) - 82
        if base.minY + base.height * workshopMat.top >= minMatTop &&
           base.minY + base.height * workshopMat.bottom <= maxMatBottom {
            return base
        }
        let availableMatSpan = max(210, maxMatBottom - minMatTop)
        let naturalMatSpan = workshopMat.bottom - workshopMat.top
        let maxHForMat = availableMatSpan / naturalMatSpan
        let finalH = max(size.height * 0.86, min(base.height, maxHForMat))
        let w = finalH / backgroundRatio
        let minAllowedY = minMatTop - finalH * workshopMat.top
        let maxAllowedY = maxMatBottom - finalH * workshopMat.bottom
        let idealY = (minAllowedY + maxAllowedY) / 2
        let clampedToMat = min(maxAllowedY, max(minAllowedY, idealY))
        let y = finalH >= size.height
            ? max(size.height - finalH, min(0, clampedToMat))
            : clampedToMat
        return CGRect(x: (size.width - w) / 2, y: y, width: w, height: finalH)
    }

    static func subrect(of frame: CGRect, left: CGFloat, top: CGFloat, right: CGFloat, bottom: CGFloat) -> CGRect {
        CGRect(
            x: frame.minX + frame.width * left,
            y: frame.minY + frame.height * top,
            width: frame.width * (right - left),
            height: frame.height * (bottom - top)
        )
    }
}

// MARK: - Reusable Handcrafted Surfaces & Controls

/// Warm blown-glass container (never uses gray `.ultraThinMaterial`; combines translucent sunlit paper/cedar body,
/// directional Fresnel specular bevel, and `LiquidGlass.metal` optical rim refraction).
struct WarmGlassBackground: View {
    var cornerRadius: CGFloat = RoomTheme.Radius.dock
    var tintOpacity: Double = 0.88

    var body: some View {
        LiquidGlassSurface(
            cornerRadius: cornerRadius,
            tint: RoomTheme.warmIvory,
            tintOpacity: tintOpacity
        )
    }
}

/// Paper card used behind celebration and keepsake overlays.
struct WatercolorPanelBackground: View {
    var body: some View {
        RoundedRectangle(cornerRadius: RoomTheme.Radius.panel, style: .continuous)
            .fill(
                LinearGradient(
                    colors: [RoomTheme.paper, RoomTheme.rewardPaper],
                    startPoint: .top,
                    endPoint: .bottom
                )
            )
            .overlay(
                RoundedRectangle(cornerRadius: RoomTheme.Radius.panel, style: .continuous)
                    .strokeBorder(RoomTheme.wood, lineWidth: 1.5)
            )
            .overlay(
                RoundedRectangle(cornerRadius: RoomTheme.Radius.panel - 6, style: .continuous)
                    .strokeBorder(RoomTheme.wood.opacity(0.45), style: StrokeStyle(lineWidth: 1, dash: [5, 4]))
                    .padding(7)
            )
            .shadow(color: .black.opacity(0.22), radius: 18, y: 8)
    }
}

/// Plain washi surface for sections and standalone information blocks.
struct PaperCard<Content: View>: View {
    var cornerRadius: CGFloat = RoomTheme.Radius.card
    var padding: CGFloat = 14
    @ViewBuilder var content: Content

    var body: some View {
        content
            .padding(padding)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(RoomTheme.paper, in: RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                    .stroke(RoomTheme.wood.opacity(0.65), lineWidth: 1)
            )
            .shadow(color: .black.opacity(0.06), radius: 6, y: 2)
    }
}

struct WashiTapeStrip: View {
    var tint: Color = RoomTheme.coral.opacity(0.45)
    var width: CGFloat = 46

    var body: some View {
        RoundedRectangle(cornerRadius: 3, style: .continuous)
            .fill(tint)
            .overlay(
                RoundedRectangle(cornerRadius: 3, style: .continuous)
                    .stroke(.white.opacity(0.40), lineWidth: 0.8)
            )
            .frame(width: width, height: 13)
            .rotationEffect(.degrees(-2.2))
    }
}

struct GameIconTile: View {
    let symbol: String
    let tint: Color
    let background: Color
    var size: CGFloat = 36

    var body: some View {
        ZStack {
            RoundedRectangle(cornerRadius: size * 0.30, style: .continuous).fill(background)
            Image(systemName: symbol)
                .font(.system(size: size * 0.48, weight: .bold))
                .foregroundStyle(tint)
        }
        .frame(width: size, height: size)
        .accessibilityHidden(true)
    }
}

struct AssetOrSymbol: View {
    let asset: String
    let symbol: String
    var size: CGFloat = 28
    var tint: Color = RoomTheme.ink

    var body: some View {
        Group {
            if !asset.isEmpty, UIImage(named: asset) != nil {
                Image(asset).resizable().scaledToFit()
            } else {
                Image(systemName: symbol)
                    .font(.system(size: size * 0.78, weight: .semibold, design: .rounded))
                    .foregroundStyle(tint)
            }
        }
        .frame(width: size, height: size)
        .accessibilityHidden(true)
    }
}

struct WarmButtonStyle: ButtonStyle {
    var fill: Color = RoomTheme.coral
    var shadowColor: Color = RoomTheme.coralShadow
    var foreground: Color = .white

    @Environment(\.isEnabled) private var isEnabled
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func makeBody(configuration: Configuration) -> some View {
        let shape = RoundedRectangle(cornerRadius: RoomTheme.Radius.card, style: .continuous)
        let pressed = configuration.isPressed
        configuration.label
            .font(RoomTheme.titleFont)
            .foregroundStyle(foreground)
            .padding(.horizontal, 16)
            .padding(.vertical, 11)
            .frame(minHeight: 44)
            .background {
                ZStack {
                    shape.fill(fill)
                    // Sunlit liquid-glass top bevel reflection that brightens cleanly on press
                    shape.fill(
                        LinearGradient(
                            colors: [
                                Color.white.opacity(pressed ? 0.34 : 0.24),
                                Color.white.opacity(0.03),
                                Color.black.opacity(0.08)
                            ],
                            startPoint: .top,
                            endPoint: .bottom
                        )
                    )
                }
                .shadow(
                    color: shadowColor.opacity(isEnabled ? (pressed ? 0.26 : 0.38) : 0.10),
                    radius: pressed ? 3 : 9,
                    y: pressed ? 1 : 4
                )
            }
            .overlay {
                shape.strokeBorder(
                    LinearGradient(
                        colors: [
                            Color.white.opacity(pressed ? 0.62 : 0.44),
                            Color.white.opacity(0.10)
                        ],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    ),
                    lineWidth: 1.2
                )
            }
            .contentShape(Rectangle())
            .offset(y: (pressed && !reduceMotion) ? 1.0 : 0)
            .scaleEffect((pressed && !reduceMotion) ? 0.975 : 1.0)
            .opacity(isEnabled ? 1 : 0.48)
            .animation(reduceMotion ? LiquidGlassTokens.reducedFade : LiquidGlassTokens.pressSpring, value: pressed)
    }
}

struct SoftPaperButtonStyle: ButtonStyle {
    @Environment(\.isEnabled) private var isEnabled
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func makeBody(configuration: Configuration) -> some View {
        let pressed = configuration.isPressed
        configuration.label
            .font(RoomTheme.titleFont)
            .foregroundStyle(RoomTheme.ink)
            .padding(.horizontal, 14)
            .padding(.vertical, 10)
            .frame(minHeight: 44)
            .background {
                LiquidGlassSurface(
                    cornerRadius: RoomTheme.Radius.card,
                    tint: RoomTheme.paper,
                    tintOpacity: 0.92,
                    interactive: true,
                    isPressed: pressed
                )
            }
            .opacity(isEnabled ? 1.0 : 0.48)
            .contentShape(Rectangle())
            .offset(y: (pressed && !reduceMotion) ? 1.0 : 0)
            .scaleEffect((pressed && !reduceMotion) ? 0.978 : 1.0)
            .animation(reduceMotion ? LiquidGlassTokens.reducedFade : LiquidGlassTokens.pressSpring, value: pressed)
    }
}

struct CraftIconBadgeButtonStyle: ButtonStyle {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect((configuration.isPressed && !reduceMotion) ? 0.94 : 1.0)
            .animation(reduceMotion ? LiquidGlassTokens.reducedFade : LiquidGlassTokens.pressSpring, value: configuration.isPressed)
    }
}
