import SwiftUI
import UIKit

// MARK: - Liquid Glass Physics & Pure Math Helpers (Testable)

enum LiquidGlassTokens {
    /// Tactile swell & settle spring inspired by Liquid Glass UI (`press` / `switch` / `slider`).
    static let pressSpring = Animation.spring(response: 0.24, dampingFraction: 0.66)
    /// Sliding optical lens spring for segmented tabs and room switchers.
    static let lensSpring = Animation.spring(response: 0.34, dampingFraction: 0.74)
    /// Quick reduced-motion opacity fallback.
    static let reducedFade = Animation.easeOut(duration: 0.15)
}

enum LiquidGlassMath {
    /// Clamps and snaps a horizontal touch position into `range` using `step` (if > 0).
    static func snappedValue(
        locationX: CGFloat,
        trackWidth: CGFloat,
        in range: ClosedRange<Double>,
        step: Double
    ) -> Double {
        guard trackWidth > 0, range.upperBound > range.lowerBound else { return range.lowerBound }
        let ratio = min(1.0, max(0.0, Double(locationX / trackWidth)))
        let raw = range.lowerBound + ratio * (range.upperBound - range.lowerBound)
        guard step > 0 else { return min(range.upperBound, max(range.lowerBound, raw)) }
        let steps = ((raw - range.lowerBound) / step).rounded()
        let snapped = range.lowerBound + steps * step
        return min(range.upperBound, max(range.lowerBound, snapped))
    }

    /// Normalizes `value` within `range` into `0...1`.
    static func normalizedProgress(_ value: Double, in range: ClosedRange<Double>) -> CGFloat {
        let span = range.upperBound - range.lowerBound
        guard span > 0 else { return 0 }
        return CGFloat(min(1.0, max(0.0, (value - range.lowerBound) / span)))
    }

    /// Computes dynamic stretch/squash for the slider's magnifying glass lens while dragged.
    static func sliderLensStretch(
        isInteracting: Bool,
        horizontalSpeed: CGFloat,
        reduceMotion: Bool
    ) -> CGSize {
        guard isInteracting, !reduceMotion else { return CGSize(width: 1, height: 1) }
        let clamped = min(1.0, abs(horizontalSpeed) / 900.0)
        return CGSize(
            width: 1.0 + 0.12 * clamped,
            height: 1.0 - 0.08 * clamped
        )
    }

    /// Computes switch knob optical swell while held/crossing the track.
    static func switchKnobScale(isInteracting: Bool, reduceMotion: Bool) -> CGSize {
        guard isInteracting, !reduceMotion else { return CGSize(width: 1, height: 1) }
        return CGSize(width: 1.24, height: 1.10)
    }

    enum DragAxis: Equatable {
        case horizontal
        case vertical
    }

    /// Locks a pan gesture to horizontal scrubbing or vertical scrolling once movement crosses the dead-zone,
    /// ensuring vertical page scrolling over a slider or switch never mutates or commits its value.
    static func resolveDragAxis(
        translation: CGSize,
        current: DragAxis?,
        threshold: CGFloat = 8
    ) -> DragAxis? {
        if let current { return current }
        let dx = abs(translation.width)
        let dy = abs(translation.height)
        guard hypot(dx, dy) >= threshold else { return nil }
        return dx >= dy * 1.15 ? .horizontal : .vertical
    }
}

// MARK: - Optical Blown-Glass Surface (iOS 26 Native Liquid Glass + Warm iOS 17–18 Fallback)

/// Warm blown-glass surface tuned for "Sunlit Washi & Cedar Sketchbook" (Light & Dark).
/// Uses native iOS 26 `.glassEffect(.regular.tint(...))` for real GPU backdrop refraction when available
/// (and when Reduce Transparency is off), falling back cleanly on iOS 17–18 / Xcode 16.4 CI to a custom
/// warm blown-glass optical bevel surface (never gray system `.ultraThinMaterial`).
struct LiquidGlassSurface: View {
    var cornerRadius: CGFloat = RoomTheme.Radius.dock
    var tint: Color = RoomTheme.warmIvory
    var tintOpacity: Double = 0.88
    var interactive: Bool = false
    var isPressed: Bool = false

    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency

    private var fallbackOpacity: Double {
        if reduceTransparency {
            return max(0.97, tintOpacity)
        }
        return colorScheme == .dark ? max(0.86, min(0.94, tintOpacity)) : max(0.84, min(0.94, tintOpacity))
    }

    private var nativeGlassTintOpacity: Double {
        // Warm enough to guarantee ≥4.5:1 ink readability over sunlit painted rooms while letting light refract.
        // Dark Mode uses a deeper smoked-espresso tint so HUD pills over bright windows match the bottom dock.
        colorScheme == .dark ? 0.78 : 0.68
    }

    private var topHighlightOpacity: Double {
        if colorScheme == .dark {
            return isPressed ? 0.36 : 0.24
        }
        return isPressed ? 0.88 : 0.74
    }

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
        Group {
            #if compiler(>=6.2)
            if #available(iOS 26.0, *), !reduceTransparency {
                Color.clear
                    .glassEffect(
                        .regular
                            .tint(tint.opacity(nativeGlassTintOpacity))
                            .interactive(interactive),
                        in: shape
                    )
                    .overlay {
                        shape.strokeBorder(
                            LinearGradient(
                                colors: [
                                    Color.white.opacity(topHighlightOpacity * 0.75),
                                    RoomTheme.wood.opacity(colorScheme == .dark ? 0.38 : 0.50),
                                    Color.white.opacity(colorScheme == .dark ? 0.08 : 0.22)
                                ],
                                startPoint: .topLeading,
                                endPoint: .bottomTrailing
                            ),
                            lineWidth: 1.0
                        )
                    }
                    .shadow(
                        color: .black.opacity(colorScheme == .dark ? 0.28 : 0.12),
                        radius: isPressed ? 4 : 10,
                        y: isPressed ? 1.5 : 4
                    )
            } else {
                fallbackBlownGlass(shape: shape)
            }
            #else
            fallbackBlownGlass(shape: shape)
            #endif
        }
    }

    private func fallbackBlownGlass(shape: RoundedRectangle) -> some View {
        ZStack {
            shape.fill(tint.opacity(fallbackOpacity))

            // Directional optical sheen: sunlit top meniscus -> clear waist -> warm cedar bottom bounce
            shape.fill(
                LinearGradient(
                    colors: [
                        Color.white.opacity(colorScheme == .dark ? (isPressed ? 0.16 : 0.10) : (isPressed ? 0.52 : 0.38)),
                        Color.clear,
                        RoomTheme.wood.opacity(colorScheme == .dark ? 0.12 : 0.10)
                    ],
                    startPoint: .top,
                    endPoint: .bottom
                )
            )
        }
        .overlay {
            // Crisp blown-glass rim highlight
            shape.strokeBorder(
                LinearGradient(
                    colors: [
                        Color.white.opacity(topHighlightOpacity),
                        RoomTheme.wood.opacity(colorScheme == .dark ? 0.48 : 0.68),
                        RoomTheme.wood.opacity(colorScheme == .dark ? 0.24 : 0.42)
                    ],
                    startPoint: .topLeading,
                    endPoint: .bottomTrailing
                ),
                lineWidth: 1.25
            )
        }
        .shadow(
            color: .black.opacity(colorScheme == .dark ? 0.32 : 0.13),
            radius: isPressed ? 4 : 11,
            y: isPressed ? 1.5 : 4.5
        )
    }
}

// MARK: - Sliding Optical Glass Lens Indicator (for Segmented Tabs & Room Switchers)

/// Persimmon (or sage) tinted blown-glass selection lens with crisp Fresnel rim bevel & diffuse warm shadow.
/// Keeps the text band deeply saturated (WCAG AA >= 4.5:1 against white labels) by confining specular gleam
/// to the outer bevel rim rather than washing white highlight over the label region.
struct LiquidGlassLensIndicator: View {
    var cornerRadius: CGFloat = 14
    var fill: Color = RoomTheme.coral
    var shadowColor: Color = RoomTheme.coralShadow

    @Environment(\.colorScheme) private var colorScheme

    static func depthTopShadeOpacity(isDark: Bool) -> Double { isDark ? 0.08 : 0.06 }
    static func depthBottomShadeOpacity(isDark: Bool) -> Double { isDark ? 0.20 : 0.16 }

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
        let isDark = colorScheme == .dark
        ZStack {
            shape.fill(fill)
            shape.fill(
                LinearGradient(
                    colors: [
                        Color.black.opacity(Self.depthTopShadeOpacity(isDark: isDark)),
                        Color.black.opacity(isDark ? 0.12 : 0.10),
                        Color.black.opacity(Self.depthBottomShadeOpacity(isDark: isDark))
                    ],
                    startPoint: .top,
                    endPoint: .bottom
                )
            )
        }
        .overlay {
            shape.strokeBorder(
                LinearGradient(
                    colors: [
                        Color.white.opacity(isDark ? 0.40 : 0.50),
                        Color.white.opacity(0.10)
                    ],
                    startPoint: .topLeading,
                    endPoint: .bottomTrailing
                ),
                lineWidth: 1.15
            )
        }
        .shadow(color: shadowColor.opacity(0.32), radius: 5, y: 2)
    }
}

extension View {
    /// Applies `.matchedGeometryEffect` only when Reduce Motion is disabled so selection backgrounds
    /// cross-fade in place instead of sliding across tab bars for Reduce Motion users.
    @ViewBuilder
    func liquidGlassMatchedLens(
        id: String,
        in namespace: Namespace.ID,
        reduceMotion: Bool
    ) -> some View {
        if reduceMotion {
            self
        } else {
            self.matchedGeometryEffect(id: id, in: namespace)
        }
    }
}

// MARK: - Liquid Glass Segmented Tabs (GlassTabs Equivalent)

struct LiquidGlassTabOption<Value: Hashable>: Identifiable {
    let value: Value
    let title: String
    var badge: String? = nil
    var accessibilityIdentifier: String? = nil
    var id: Value { value }
}

/// Segmented tab control whose selection travels as a warm optical glass lens (`GlassTabs`).
struct LiquidGlassSegmentedTabs<Selection: Hashable>: View {
    @Binding var selection: Selection
    let options: [LiquidGlassTabOption<Selection>]
    var cornerRadius: CGFloat = 16
    var tint: Color = RoomTheme.coral
    var shadowColor: Color = RoomTheme.coralShadow

    @Namespace private var lensNamespace
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        HStack(spacing: 4) {
            ForEach(options) { option in
                let active = selection == option.value
                Button {
                    guard selection != option.value else { return }
                    withAnimation(reduceMotion ? LiquidGlassTokens.reducedFade : LiquidGlassTokens.lensSpring) {
                        selection = option.value
                    }
                } label: {
                    VStack(spacing: 1) {
                        Text(option.title)
                            .font(RoomTheme.font(13, weight: .heavy, relativeTo: .footnote, maxScale: 1.22))
                            .lineLimit(1)
                            .minimumScaleFactor(0.75)
                        if let badge = option.badge {
                            Text(badge)
                                .font(RoomTheme.badgeFont)
                                .monospacedDigit()
                                .opacity(0.92)
                        }
                    }
                    .foregroundStyle(active ? .white : RoomTheme.ink)
                    .padding(.horizontal, 6)
                    .frame(maxWidth: .infinity, minHeight: 44)
                    .background {
                        if active {
                            LiquidGlassLensIndicator(
                                cornerRadius: max(10, cornerRadius - 4),
                                fill: tint,
                                shadowColor: shadowColor
                            )
                            .liquidGlassMatchedLens(
                                id: "liquidGlassTabLens",
                                in: lensNamespace,
                                reduceMotion: reduceMotion
                            )
                        }
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(active ? .isSelected : [])
                .modifier(OptionalAccessibilityIdentifier(id: option.accessibilityIdentifier))
            }
        }
        .padding(4)
        .background {
            LiquidGlassSurface(
                cornerRadius: cornerRadius,
                tint: RoomTheme.chipBg,
                tintOpacity: 0.90
            )
        }
    }
}

private struct OptionalAccessibilityIdentifier: ViewModifier {
    let id: String?
    func body(content: Content) -> some View {
        if let id {
            content.accessibilityIdentifier(id)
        } else {
            content
        }
    }
}

// MARK: - Clear Glass Droplet Thumb Helper (Shared by Switch & Slider)

private struct LiquidGlassDropletThumb: View {
    let size: CGSize
    let lensActive: Bool
    let colorScheme: ColorScheme
    let reduceTransparency: Bool

    var body: some View {
        Group {
            #if compiler(>=6.2)
            if #available(iOS 26.0, *), lensActive, !reduceTransparency {
                Color.clear
                    .glassEffect(.clear.interactive(), in: Capsule())
                    .overlay {
                        Capsule()
                            .strokeBorder(
                                LinearGradient(
                                    colors: [
                                        Color.white.opacity(0.94),
                                        Color.white.opacity(0.32)
                                    ],
                                    startPoint: .topLeading,
                                    endPoint: .bottomTrailing
                                ),
                                lineWidth: 1.35
                            )
                    }
            } else {
                fallbackDroplet
            }
            #else
            fallbackDroplet
            #endif
        }
        .frame(width: size.width, height: size.height)
        .shadow(
            color: .black.opacity(lensActive ? 0.22 : 0.16),
            radius: lensActive ? 7 : 3.5,
            y: lensActive ? 3.5 : 1.5
        )
    }

    private var fallbackDroplet: some View {
        Capsule()
            .fill(
                lensActive
                    ? Color.white.opacity(colorScheme == .dark ? 0.24 : 0.36)
                    : Color(red: 1.0, green: 0.992, blue: 0.976)
            )
            .overlay {
                Capsule()
                    .fill(
                        LinearGradient(
                            colors: [
                                Color.white.opacity(lensActive ? 0.72 : 0.45),
                                Color.clear,
                                RoomTheme.wood.opacity(lensActive ? 0.16 : 0.08)
                            ],
                            startPoint: .top,
                            endPoint: .bottom
                        )
                    )
            }
            .overlay {
                Capsule()
                    .strokeBorder(
                        LinearGradient(
                            colors: [
                                Color.white.opacity(lensActive ? 0.95 : 0.74),
                                RoomTheme.wood.opacity(lensActive ? 0.34 : 0.48)
                            ],
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        ),
                        lineWidth: lensActive ? 1.5 : 1.05
                    )
            }
    }
}

// MARK: - Liquid Glass Switch (Native SwiftUI Toggle + Custom Blown-Glass ToggleStyle)

/// On/off toggle backed by a genuine SwiftUI `Toggle` so VoiceOver, Switch Control, and UI automation
/// preserve native iOS switch semantics (`.isToggle`, localized On/Off state) while rendering the
/// blown-glass droplet track and horizontal-only drag interaction.
struct LiquidGlassSwitch<Label: View>: View {
    @Binding var isOn: Bool
    var tint: Color = RoomTheme.coral
    @ViewBuilder var label: () -> Label

    var body: some View {
        Toggle(isOn: $isOn, label: label)
            .toggleStyle(LiquidGlassToggleStyle(tint: tint))
    }
}

private struct LiquidGlassToggleStyle: ToggleStyle {
    var tint: Color = RoomTheme.coral

    @Environment(\.isEnabled) private var isEnabled
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency

    @State private var isDragging = false
    @State private var dragAxis: LiquidGlassMath.DragAxis? = nil
    @State private var dragProgress: CGFloat? = nil

    private let trackWidth: CGFloat = 54
    private let trackHeight: CGFloat = 32
    private let knobDiameter: CGFloat = 26

    func makeBody(configuration: Configuration) -> some View {
        let effectiveProgress = dragProgress ?? (configuration.isOn ? 1.0 : 0.0)
        let visualOn = effectiveProgress >= 0.5
        let travel = trackWidth - trackHeight
        let knobCenterX = trackHeight / 2 + travel * effectiveProgress
        let knobScale = LiquidGlassMath.switchKnobScale(isInteracting: isDragging, reduceMotion: reduceMotion)
        let lensActive = isDragging && !reduceMotion && !reduceTransparency

        Button {
            guard isEnabled else { return }
            withAnimation(reduceMotion ? LiquidGlassTokens.reducedFade : LiquidGlassTokens.pressSpring) {
                configuration.isOn.toggle()
            }
        } label: {
            HStack(spacing: 12) {
                configuration.label
                    .frame(maxWidth: .infinity, alignment: .leading)

                ZStack {
                    ZStack {
                        Capsule()
                            .fill(visualOn ? tint : RoomTheme.recessedLinen)
                        Capsule()
                            .fill(
                                LinearGradient(
                                    colors: [
                                        Color.black.opacity(visualOn ? 0.10 : 0.06),
                                        Color.clear,
                                        Color.white.opacity(colorScheme == .dark ? 0.08 : 0.22)
                                    ],
                                    startPoint: .top,
                                    endPoint: .bottom
                                )
                            )
                        Capsule()
                            .strokeBorder(
                                visualOn ? Color.white.opacity(0.28) : RoomTheme.wood.opacity(0.75),
                                lineWidth: 1.1
                            )
                    }
                    .frame(width: trackWidth, height: trackHeight)

                    LiquidGlassDropletThumb(
                        size: CGSize(width: knobDiameter, height: knobDiameter),
                        lensActive: lensActive,
                        colorScheme: colorScheme,
                        reduceTransparency: reduceTransparency
                    )
                    .scaleEffect(x: knobScale.width, y: knobScale.height)
                    .position(x: knobCenterX, y: 22)
                }
                .frame(width: trackWidth, height: 44)
                .contentShape(Rectangle())
                .opacity(isEnabled ? 1 : 0.45)
                .gesture(
                    DragGesture(minimumDistance: 8)
                        .onChanged { value in
                            guard isEnabled else { return }
                            let resolved = LiquidGlassMath.resolveDragAxis(
                                translation: value.translation,
                                current: dragAxis
                            )
                            dragAxis = resolved
                            guard resolved == .horizontal else { return }
                            if !isDragging {
                                withAnimation(reduceMotion ? LiquidGlassTokens.reducedFade : LiquidGlassTokens.pressSpring) {
                                    isDragging = true
                                }
                            }
                            let start: CGFloat = configuration.isOn ? 1.0 : 0.0
                            let delta = value.translation.width / max(1, travel)
                            dragProgress = min(1.0, max(0.0, start + delta))
                        }
                        .onEnded { _ in
                            let wasHorizontal = dragAxis == .horizontal
                            dragAxis = nil
                            guard isEnabled, wasHorizontal else {
                                dragProgress = nil
                                isDragging = false
                                return
                            }
                            let target = (dragProgress ?? (configuration.isOn ? 1 : 0)) >= 0.5
                            dragProgress = nil
                            if configuration.isOn != target {
                                withAnimation(reduceMotion ? LiquidGlassTokens.reducedFade : LiquidGlassTokens.pressSpring) {
                                    configuration.isOn = target
                                }
                            }
                            withAnimation(reduceMotion ? LiquidGlassTokens.reducedFade : LiquidGlassTokens.pressSpring) {
                                isDragging = false
                            }
                        }
                )
                .animation(reduceMotion ? LiquidGlassTokens.reducedFade : LiquidGlassTokens.pressSpring, value: configuration.isOn)
                .animation(reduceMotion ? LiquidGlassTokens.reducedFade : LiquidGlassTokens.pressSpring, value: isDragging)
            }
            .frame(minHeight: 44)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}

// MARK: - Liquid Glass Range Slider (RangeSlider Equivalent)

/// Range slider whose thumb is a compact warm glass pill at rest and blooms into a wide magnifying glass lens
/// while scrubbed horizontally. Locks drag axis so vertical page scrolling over the slider never changes or
/// commits volume, while deliberate taps on the track jump cleanly.
struct LiquidGlassSlider: View {
    @Binding var value: Double
    let bounds: ClosedRange<Double>
    var step: Double = 0.05
    var tint: Color = RoomTheme.coral
    var onEditingChanged: (Bool) -> Void = { _ in }

    @Environment(\.isEnabled) private var isEnabled
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency

    @State private var isDragging = false
    @State private var horizontalSpeed: CGFloat = 0

    private let trackHeight: CGFloat = 7
    private let restThumbSize = CGSize(width: 26, height: 18)
    private let activeThumbSize = CGSize(width: 40, height: 26)

    var body: some View {
        GeometryReader { geo in
            let width = max(1, geo.size.width)
            let progress = LiquidGlassMath.normalizedProgress(value, in: bounds)
            let thumbSize = (isDragging && !reduceMotion) ? activeThumbSize : restThumbSize
            let halfThumbW = restThumbSize.width / 2
            let usableWidth = max(1, width - restThumbSize.width)
            let thumbCenterX = halfThumbW + usableWidth * progress
            let stretch = LiquidGlassMath.sliderLensStretch(
                isInteracting: isDragging,
                horizontalSpeed: horizontalSpeed,
                reduceMotion: reduceMotion
            )
            let lensActive = isDragging && !reduceMotion && !reduceTransparency

            ZStack {
                // Track + active persimmon fill
                ZStack(alignment: .leading) {
                    Capsule()
                        .fill(RoomTheme.recessedLinen)
                        .overlay(
                            Capsule().strokeBorder(RoomTheme.wood.opacity(0.55), lineWidth: 0.9)
                        )
                        .frame(height: trackHeight)

                    Capsule()
                        .fill(
                            LinearGradient(
                                colors: [tint, tint.opacity(0.88)],
                                startPoint: .leading,
                                endPoint: .trailing
                            )
                        )
                        .frame(width: max(trackHeight, thumbCenterX), height: trackHeight)
                }
                .frame(width: width, height: 44)

                // Glass thumb pill -> expands into clear optical lens while scrubbed horizontally
                LiquidGlassDropletThumb(
                    size: thumbSize,
                    lensActive: lensActive,
                    colorScheme: colorScheme,
                    reduceTransparency: reduceTransparency
                )
                .scaleEffect(x: stretch.width, y: stretch.height)
                .position(x: thumbCenterX, y: 22)
            }
            .frame(width: width, height: 44)
            .contentShape(Rectangle())
            .overlay {
                LiquidGlassSliderGestureOverlay(
                    isEnabled: isEnabled,
                    onTap: { x in
                        let localX = x - halfThumbW
                        let next = LiquidGlassMath.snappedValue(
                            locationX: localX,
                            trackWidth: usableWidth,
                            in: bounds,
                            step: step
                        )
                        if next != value {
                            onEditingChanged(true)
                            value = next
                            onEditingChanged(false)
                        }
                    },
                    onDragChanged: { x, velocityX in
                        if !isDragging {
                            withAnimation(reduceMotion ? LiquidGlassTokens.reducedFade : LiquidGlassTokens.pressSpring) {
                                isDragging = true
                            }
                            onEditingChanged(true)
                        }
                        horizontalSpeed = horizontalSpeed * 0.55 + velocityX * 0.45
                        let localX = x - halfThumbW
                        let next = LiquidGlassMath.snappedValue(
                            locationX: localX,
                            trackWidth: usableWidth,
                            in: bounds,
                            step: step
                        )
                        if next != value {
                            value = next
                        }
                    },
                    onDragEnded: {
                        guard isDragging else { return }
                        withAnimation(reduceMotion ? LiquidGlassTokens.reducedFade : LiquidGlassTokens.pressSpring) {
                            isDragging = false
                            horizontalSpeed = 0
                        }
                        onEditingChanged(false)
                    }
                )
            }
        }
        .frame(height: 44)
        .opacity(isEnabled ? 1 : 0.45)
        .accessibilityElement(children: .ignore)
        .accessibilityAdjustableAction { direction in
            guard isEnabled else { return }
            let delta = step > 0 ? step : (bounds.upperBound - bounds.lowerBound) / 10
            let next: Double
            switch direction {
            case .increment:
                next = min(bounds.upperBound, value + delta)
            case .decrement:
                next = max(bounds.lowerBound, value - delta)
            @unknown default:
                return
            }
            if next != value {
                onEditingChanged(true)
                value = next
                onEditingChanged(false)
            }
        }
    }
}

/// UIKit gesture overlay for `LiquidGlassSlider` so vertical pans in an enclosing `ScrollView`
/// fail `gestureRecognizerShouldBegin` immediately (never stealing scroll or firing accidental taps),
/// while horizontal drags scrub smoothly and deliberate taps jump to the tapped position.
private struct LiquidGlassSliderGestureOverlay: UIViewRepresentable {
    let isEnabled: Bool
    let onTap: (CGFloat) -> Void
    let onDragChanged: (CGFloat, CGFloat) -> Void
    let onDragEnded: () -> Void

    func makeCoordinator() -> Coordinator {
        Coordinator(isEnabled: isEnabled, onTap: onTap, onDragChanged: onDragChanged, onDragEnded: onDragEnded)
    }

    func makeUIView(context: Context) -> UIView {
        let view = UIView()
        view.backgroundColor = .clear
        view.isAccessibilityElement = false

        let pan = UIPanGestureRecognizer(target: context.coordinator, action: #selector(Coordinator.handlePan(_:)))
        pan.delegate = context.coordinator
        pan.maximumNumberOfTouches = 1
        pan.cancelsTouchesInView = true

        let tap = UITapGestureRecognizer(target: context.coordinator, action: #selector(Coordinator.handleTap(_:)))
        tap.delegate = context.coordinator
        tap.cancelsTouchesInView = false
        tap.require(toFail: pan)

        context.coordinator.panRecognizer = pan
        context.coordinator.tapRecognizer = tap
        view.addGestureRecognizer(pan)
        view.addGestureRecognizer(tap)
        return view
    }

    func updateUIView(_ uiView: UIView, context: Context) {
        context.coordinator.isEnabled = isEnabled
        context.coordinator.onTap = onTap
        context.coordinator.onDragChanged = onDragChanged
        context.coordinator.onDragEnded = onDragEnded
        uiView.isUserInteractionEnabled = isEnabled
    }

    final class Coordinator: NSObject, UIGestureRecognizerDelegate {
        var isEnabled: Bool
        var onTap: (CGFloat) -> Void
        var onDragChanged: (CGFloat, CGFloat) -> Void
        var onDragEnded: () -> Void
        weak var panRecognizer: UIPanGestureRecognizer?
        weak var tapRecognizer: UITapGestureRecognizer?

        init(
            isEnabled: Bool,
            onTap: @escaping (CGFloat) -> Void,
            onDragChanged: @escaping (CGFloat, CGFloat) -> Void,
            onDragEnded: @escaping () -> Void
        ) {
            self.isEnabled = isEnabled
            self.onTap = onTap
            self.onDragChanged = onDragChanged
            self.onDragEnded = onDragEnded
        }

        private func enclosingScrollView(for view: UIView?) -> UIScrollView? {
            var cursor = view?.superview
            while let current = cursor {
                if let scroll = current as? UIScrollView { return scroll }
                cursor = current.superview
            }
            return nil
        }

        func gestureRecognizerShouldBegin(_ gestureRecognizer: UIGestureRecognizer) -> Bool {
            guard isEnabled else { return false }
            if gestureRecognizer === panRecognizer, let pan = gestureRecognizer as? UIPanGestureRecognizer {
                let vel = pan.velocity(in: pan.view)
                return LiquidGlassMath.resolveDragAxis(
                    translation: CGSize(width: vel.x, height: vel.y),
                    current: nil,
                    threshold: 1
                ) == .horizontal
            }
            if gestureRecognizer === tapRecognizer {
                if let scroll = enclosingScrollView(for: gestureRecognizer.view),
                   scroll.isDragging || scroll.isDecelerating {
                    return false
                }
            }
            return true
        }

        func gestureRecognizer(
            _ gestureRecognizer: UIGestureRecognizer,
            shouldRequireFailureOf otherGestureRecognizer: UIGestureRecognizer
        ) -> Bool {
            if gestureRecognizer === tapRecognizer,
               let scroll = enclosingScrollView(for: gestureRecognizer.view),
               otherGestureRecognizer === scroll.panGestureRecognizer {
                return true
            }
            return false
        }

        @objc func handlePan(_ pan: UIPanGestureRecognizer) {
            guard isEnabled, let view = pan.view else { return }
            let x = pan.location(in: view).x
            let vx = pan.velocity(in: view).x
            switch pan.state {
            case .began, .changed:
                onDragChanged(x, vx)
            case .ended, .cancelled, .failed:
                onDragEnded()
            default:
                break
            }
        }

        @objc func handleTap(_ tap: UITapGestureRecognizer) {
            guard isEnabled, tap.state == .ended, let view = tap.view else { return }
            onTap(tap.location(in: view).x)
        }
    }
}

// MARK: - Shared Editorial Filter Pill (Shop Room Filter & Diary Category Filter)

/// Quiet Japanese-stationery filter pill shared across Shop and Diary.
/// Active state uses crisp inverted ink-on-cream contrast so it harmonizes with the persimmon Liquid Glass tab lens above it.
struct EditorialFilterPill: View {
    let title: String
    let active: Bool
    var accessibilityIdentifier: String? = nil
    let action: () -> Void

    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        Button(action: action) {
            Text(title)
                .font(RoomTheme.font(13, weight: .heavy, relativeTo: .footnote, maxScale: 1.2))
                .foregroundStyle(active ? RoomTheme.cream : RoomTheme.ink)
                .padding(.horizontal, 14)
                .frame(minHeight: 34)
                .background {
                    Capsule()
                        .fill(active ? RoomTheme.ink : RoomTheme.paper)
                        .overlay {
                            Capsule()
                                .strokeBorder(
                                    active
                                        ? Color.white.opacity(colorScheme == .dark ? 0.14 : 0.22)
                                        : RoomTheme.wood.opacity(colorScheme == .dark ? 0.55 : 0.72),
                                    lineWidth: 1.05
                                )
                        }
                        .shadow(
                            color: .black.opacity(active ? 0.12 : 0.04),
                            radius: active ? 4 : 2,
                            y: active ? 2 : 1
                        )
                }
                .frame(minHeight: 44)
                .contentShape(Rectangle())
        }
        .buttonStyle(CraftIconBadgeButtonStyle())
        .accessibilityAddTraits(active ? .isSelected : [])
        .modifier(OptionalAccessibilityIdentifier(id: accessibilityIdentifier))
        .dynamicTypeSize(...DynamicTypeSize.xxxLarge)
    }
}
