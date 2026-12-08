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

/// Persimmon (or sage) tinted blown-glass selection lens with specular top bevel & diffuse warm shadow.
/// Pair with `.matchedGeometryEffect(id:in:)` so the lens travels smoothly like liquid between options.
struct LiquidGlassLensIndicator: View {
    var cornerRadius: CGFloat = 14
    var fill: Color = RoomTheme.coral
    var shadowColor: Color = RoomTheme.coralShadow

    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
        ZStack {
            shape.fill(fill)
            shape.fill(
                LinearGradient(
                    colors: [
                        Color.white.opacity(colorScheme == .dark ? 0.26 : 0.32),
                        Color.white.opacity(0.04),
                        Color.black.opacity(0.08)
                    ],
                    startPoint: .top,
                    endPoint: .bottom
                )
            )
        }
        .overlay {
            #if compiler(>=6.2)
            if #available(iOS 26.0, *), !reduceTransparency {
                Color.clear
                    .glassEffect(.clear.tint(fill.opacity(0.22)), in: shape)
                    .allowsHitTesting(false)
            }
            #endif
        }
        .overlay {
            shape.strokeBorder(
                LinearGradient(
                    colors: [
                        Color.white.opacity(colorScheme == .dark ? 0.46 : 0.60),
                        Color.white.opacity(0.12)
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
                            .matchedGeometryEffect(id: "liquidGlassTabLens", in: lensNamespace)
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

// MARK: - Liquid Glass Switch (Switch Equivalent)

/// On/off toggle whose knob swells into a clear refractive glass lens while held or dragged across the track.
/// Supports tap-to-flip, press-and-drag across the track, Reduce Motion, Reduce Transparency, and VoiceOver.
struct LiquidGlassSwitch<Label: View>: View {
    @Binding var isOn: Bool
    var tint: Color = RoomTheme.coral
    @ViewBuilder var label: () -> Label

    @Environment(\.isEnabled) private var isEnabled
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency

    @State private var isDragging = false
    @State private var isPressing = false
    @State private var dragProgress: CGFloat? = nil

    private let trackWidth: CGFloat = 54
    private let trackHeight: CGFloat = 32
    private let knobDiameter: CGFloat = 26

    private var isInteracting: Bool { isDragging || isPressing }

    private var effectiveProgress: CGFloat {
        dragProgress ?? (isOn ? 1.0 : 0.0)
    }

    private var visualOn: Bool {
        effectiveProgress >= 0.5
    }

    var body: some View {
        Button {
            guard isEnabled else { return }
            commitToggle(!isOn)
        } label: {
            HStack(spacing: 12) {
                label()
                    .frame(maxWidth: .infinity, alignment: .leading)
                switchControl
            }
            .frame(minHeight: 44)
            .contentShape(Rectangle())
        }
        .buttonStyle(LiquidGlassPressObserverStyle(isPressed: $isPressing))
        .accessibilityValue(isOn ? "1" : "0")
    }

    private var switchControl: some View {
        let travel = trackWidth - trackHeight
        let knobCenterX = trackHeight / 2 + travel * effectiveProgress
        let knobScale = LiquidGlassMath.switchKnobScale(isInteracting: isInteracting, reduceMotion: reduceMotion)
        let lensActive = isInteracting && !reduceMotion && !reduceTransparency

        return ZStack {
            // Track capsule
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

            // Knob: warm-white pill at rest -> blooms into clear refractive glass lens while crossing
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
        .highPriorityGesture(
            DragGesture(minimumDistance: 4)
                .onChanged { value in
                    guard isEnabled else { return }
                    if !isDragging {
                        withAnimation(reduceMotion ? LiquidGlassTokens.reducedFade : LiquidGlassTokens.pressSpring) {
                            isDragging = true
                        }
                    }
                    let start: CGFloat = isOn ? 1.0 : 0.0
                    let delta = value.translation.width / max(1, travel)
                    dragProgress = min(1.0, max(0.0, start + delta))
                }
                .onEnded { _ in
                    guard isEnabled else { return }
                    let target = (dragProgress ?? (isOn ? 1 : 0)) >= 0.5
                    dragProgress = nil
                    commitToggle(target)
                    withAnimation(reduceMotion ? LiquidGlassTokens.reducedFade : LiquidGlassTokens.pressSpring) {
                        isDragging = false
                    }
                }
        )
        .animation(reduceMotion ? LiquidGlassTokens.reducedFade : LiquidGlassTokens.pressSpring, value: isOn)
        .animation(reduceMotion ? LiquidGlassTokens.reducedFade : LiquidGlassTokens.pressSpring, value: isInteracting)
    }

    private func commitToggle(_ newValue: Bool) {
        guard isOn != newValue else { return }
        withAnimation(reduceMotion ? LiquidGlassTokens.reducedFade : LiquidGlassTokens.pressSpring) {
            isOn = newValue
        }
    }
}

private struct LiquidGlassPressObserverStyle: ButtonStyle {
    @Binding var isPressed: Bool

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .onChange(of: configuration.isPressed) { _, pressed in
                isPressed = pressed
            }
    }
}

// MARK: - Liquid Glass Range Slider (RangeSlider Equivalent)

/// Range slider whose thumb is a compact warm glass pill at rest and blooms into a wide magnifying glass lens
/// while held or dragged, stretching smoothly with velocity and bending the track beneath it on iOS 26+.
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
    @State private var lastDragX: CGFloat? = nil
    @State private var lastDragTime: Date? = nil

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

                // Glass thumb pill -> expands into clear optical lens while held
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
            .gesture(
                DragGesture(minimumDistance: 0)
                    .onChanged { drag in
                        guard isEnabled else { return }
                        if !isDragging {
                            withAnimation(reduceMotion ? LiquidGlassTokens.reducedFade : LiquidGlassTokens.pressSpring) {
                                isDragging = true
                            }
                            onEditingChanged(true)
                        }
                        let now = Date()
                        if let prevX = lastDragX, let prevT = lastDragTime {
                            let dt = max(0.008, now.timeIntervalSince(prevT))
                            let instant = (drag.location.x - prevX) / CGFloat(dt)
                            horizontalSpeed = horizontalSpeed * 0.55 + instant * 0.45
                        }
                        lastDragX = drag.location.x
                        lastDragTime = now

                        let localX = drag.location.x - halfThumbW
                        let next = LiquidGlassMath.snappedValue(
                            locationX: localX,
                            trackWidth: usableWidth,
                            in: bounds,
                            step: step
                        )
                        if next != value {
                            value = next
                        }
                    }
                    .onEnded { _ in
                        guard isEnabled else { return }
                        lastDragX = nil
                        lastDragTime = nil
                        withAnimation(reduceMotion ? LiquidGlassTokens.reducedFade : LiquidGlassTokens.pressSpring) {
                            isDragging = false
                            horizontalSpeed = 0
                        }
                        onEditingChanged(false)
                    }
            )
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
