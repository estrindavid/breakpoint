import SwiftUI
import BreakpointCore
import BreakpointRuntime

/// The popover's mode pill (SPEC §3.8): a small two-segment capsule in the top bar, beside the gear,
/// with a terminal glyph for Coder and a timer glyph for Timer, and a thumb that slides under the
/// selected one.
///
/// - Knowing the mode at a glance: the selected glyph is white on the thumb and the other is dim;
///   in Coder the thumb carries the agent colour (indigo, the colour of agent activity everywhere
///   in Breakpoint), in Timer it is neutral glass. The panel says it too: Agents show in Coder only.
/// - Hover explains it: resting on a segment for `Theme.Motion.modeTooltipDelay` shows
///   `ModeTooltip` under the pill (bold name · one sentence), drawn over the panel, never moving it.
///   Keyboard focus shows the current mode's tooltip. `.help` and the accessibility value carry the
///   same words.
/// - Motion: `Theme.Motion.modeSwitch` (the system spring, no visible overshoot); the thumb's tint
///   cross-fades as it travels. Reduce Motion: the thumb cross-fades between the two segments.
/// - Reduce Transparency: solid track and thumbs. Increase Contrast: stronger rims, the dim glyph
///   at 75%.
///
/// `previewPosition`, `previewHover` and `previewTooltip` (films and snapshots only) draw the pill
/// at a fixed moment.
public struct ModeSwitch: View {
    public typealias Mode = PopoverModel.Mode

    private let mode: Mode
    private let focused: Bool
    private let previewPosition: Double?
    private let previewHover: Mode?
    private let previewTooltip: (mode: Mode, opacity: Double)?
    private let onSelect: (Mode) -> Void
    private let traits = DesignTraits()
    @State private var hovered: Mode?
    @State private var tooltip: Mode?
    @State private var tooltipTask: Task<Void, Never>?

    public init(mode: Mode, focused: Bool = false, previewPosition: Double? = nil, previewHover: Mode? = nil,
                previewTooltip: (mode: Mode, opacity: Double)? = nil, onSelect: @escaping (Mode) -> Void) {
        self.mode = mode
        self.focused = focused
        self.previewPosition = previewPosition
        self.previewHover = previewHover
        self.previewTooltip = previewTooltip
        self.onSelect = onSelect
    }

    static var segment: CGSize { Theme.Layout.modePillSegment }
    static var inset: CGFloat { Theme.Layout.modePillInset }
    /// The whole pill: two segments and the inset around them.
    public static var size: CGSize {
        CGSize(width: 2 * segment.width + 2 * inset, height: segment.height + 2 * inset)
    }

    public var body: some View {
        ZStack(alignment: .topLeading) {
            ModeSwitchTrack()
            thumbs
            glyphs
            hitAreas
        }
        .frame(width: Self.size.width, height: Self.size.height)
        .overlay(alignment: .topTrailing) { tooltipOverlay }
        .animation(traits.animation(.modeSwitch), value: mode)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(PopoverModel.modeAccessibilityLabel)
        .accessibilityValue("\(mode.title). \(mode.caption)")
        .accessibilityHint("Switches to \(mode.toggled.title).")
        .accessibilityAddTraits(.isButton)
        .accessibilityAction { onSelect(mode.toggled) }
        .accessibilityAdjustableAction { direction in
            switch direction {
            case .increment: onSelect(.timer)
            case .decrement: onSelect(.coder)
            @unknown default: break
            }
        }
    }

    /// The thumb's position, 0 (Coder) … 1 (Timer).
    private var position: Double {
        if let previewPosition { return min(max(previewPosition, 0), 1) }
        return mode == .coder ? 0 : 1
    }

    private func origin(_ position: Double) -> CGPoint {
        CGPoint(x: Self.inset + CGFloat(position) * Self.segment.width, y: Self.inset)
    }

    /// One thumb that slides (its tint following its position), or, under Reduce Motion, one
    /// resting in each segment whose opacities cross-fade.
    @ViewBuilder
    private var thumbs: some View {
        if traits.reduceMotion && previewPosition == nil {
            ForEach(Mode.allCases, id: \.self) { candidate in
                ModeSwitchThumb(agentTint: candidate == .coder ? 1 : 0)
                    .frame(width: Self.segment.width, height: Self.segment.height)
                    .offset(x: origin(candidate == .coder ? 0 : 1).x, y: Self.inset)
                    .opacity(candidate == mode ? 1 : 0)
            }
        } else {
            ModeSwitchThumb(agentTint: 1 - position)
                .frame(width: Self.segment.width, height: Self.segment.height)
                .offset(x: origin(position).x, y: Self.inset)
        }
    }

    private var glyphs: some View {
        HStack(spacing: 0) {
            ForEach(Mode.allCases, id: \.self) { candidate in
                Image(systemName: candidate.symbol)
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(Color.white.opacity(glyphOpacity(candidate)))
                    .frame(width: Self.segment.width, height: Self.segment.height)
            }
        }
        .padding(Self.inset)
        .allowsHitTesting(false)
    }

    /// White on the thumb, dim beside it; brighter under the pointer. Follows the thumb mid-slide.
    private func glyphOpacity(_ candidate: Mode) -> Double {
        let dim = traits.increaseContrast ? 0.75 : 0.45
        let under = candidate == .coder ? 1 - position : position
        let hover = (previewHover ?? hovered) == candidate ? 0.25 : 0
        return min(1, dim + hover + (1 - dim) * under)
    }

    private var hitAreas: some View {
        HStack(spacing: 0) {
            ForEach(Mode.allCases, id: \.self) { candidate in
                Button {
                    if candidate != mode { onSelect(candidate) }
                } label: {
                    Color.clear.contentShape(Capsule(style: .continuous))
                }
                .buttonStyle(.plain)
                .frame(width: Self.segment.width + Self.inset, height: Self.size.height)
                .help(PopoverModel.modeTooltip(candidate))
                .onHover { inside in hover(candidate, inside: inside) }
            }
        }
    }

    // MARK: Tooltip

    private func hover(_ candidate: Mode, inside: Bool) {
        withAnimation(Theme.Motion.hoverAnimation(inside, reduceMotion: traits.reduceMotion)) {
            if inside { hovered = candidate } else if hovered == candidate { hovered = nil }
        }
        tooltipTask?.cancel()
        if inside {
            // Already showing (moving from one segment to the other): swap at once.
            if tooltip != nil {
                tooltip = candidate
                return
            }
            tooltipTask = Task { @MainActor in
                try? await Task.sleep(nanoseconds: UInt64(Theme.Motion.modeTooltipDelay * 1_000_000_000))
                guard !Task.isCancelled else { return }
                withAnimation(traits.animation(.subtitleSwap)) { tooltip = candidate }
            }
        } else if hovered == nil || hovered == candidate {
            withAnimation(traits.animation(.subtitleSwap)) { tooltip = nil }
        }
    }

    @ViewBuilder
    private var tooltipOverlay: some View {
        let shown = previewTooltip.map { ($0.mode, $0.opacity) }
            ?? (tooltip ?? (focused ? mode : nil)).map { ($0, 1.0) }
        if let (candidate, opacity) = shown {
            ModeTooltip(mode: candidate)
                .fixedSize()
                .opacity(opacity)
                // Just under the pill, settling 2 pt down as it fades in.
                .offset(y: Self.size.height + Theme.Spacing.xs - (traits.reduceMotion ? 0 : (1 - opacity) * 2))
                .transition(.opacity)
                .allowsHitTesting(false)
                .accessibilityHidden(true)
        }
    }
}

/// The pill's track: recessed into the glass (a dark fill and a faint rim), solid under Reduce
/// Transparency, a stronger rim under Increase Contrast.
struct ModeSwitchTrack: View {
    private let traits = DesignTraits()

    var body: some View {
        let shape = Capsule(style: .continuous)
        shape.fill(traits.reduceTransparency ? Color(hex: 0x0E1218) : Color.black.opacity(0.22))
            .overlay(shape.strokeBorder(Color.white.opacity(traits.increaseContrast ? 0.30 : 0.08), lineWidth: 1))
    }
}

/// The thumb: a small piece of lit glass, its rim catching the light at the top, on a soft contact
/// shadow. `agentTint` (0…1) lays the agent colour over it: 1 in Coder, 0 in Timer.
struct ModeSwitchThumb: View {
    var agentTint: Double
    private let traits = DesignTraits()

    var body: some View {
        let shape = Capsule(style: .continuous)
        ZStack {
            if traits.reduceTransparency {
                shape.fill(Color(hex: 0x3A414C))
                shape.fill(Color(hex: 0x3E4796)).opacity(agentTint)
            } else {
                shape.fill(Color.white.opacity(traits.increaseContrast ? 0.22 : 0.15))
                shape.fill(Theme.Colors.indigo.opacity(traits.increaseContrast ? 0.62 : 0.48)).opacity(agentTint)
                shape.fill(LinearGradient(colors: [Color.white.opacity(0.12), .clear], startPoint: .top, endPoint: .center))
            }
        }
        .overlay(shape.strokeBorder(rim, lineWidth: 1))
        .shadow(color: .black.opacity(traits.reduceTransparency ? 0 : 0.30), radius: 2, y: 1)
    }

    private var rim: AnyShapeStyle {
        if traits.increaseContrast { return AnyShapeStyle(Color.white.opacity(0.60)) }
        return AnyShapeStyle(LinearGradient(colors: [Color.white.opacity(0.36), Color.white.opacity(0.08)],
                                            startPoint: .top, endPoint: .bottom))
    }
}

/// The pill's tooltip, in the design system's own style: a small dark card, 14 × 10 pt padding, the
/// mode's glyph, its name in bold and, under the name, its one sentence (13 pt, 2 pt line spacing).
public struct ModeTooltip: View {
    private let mode: PopoverModel.Mode
    private let traits = DesignTraits()

    public init(mode: PopoverModel.Mode) { self.mode = mode }

    public var body: some View {
        let shape = RoundedRectangle(cornerRadius: Theme.Radius.tooltip, style: .continuous)
        HStack(alignment: .firstTextBaseline, spacing: Theme.Spacing.xs) {
            Image(systemName: mode.symbol)
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(mode == .coder ? Theme.Colors.indigoLight : Color.white.opacity(0.85))
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 3) {
                Text(mode.title)
                    .font(Theme.Typography.bodySemibold)
                    .foregroundStyle(Color.white)
                Text(mode.caption)
                    .font(Theme.Typography.body)
                    .lineSpacing(2)
                    .foregroundStyle(Theme.Colors.white(traits.increaseContrast ? .title : .body))
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        // A set width, so the sentence wraps the same way however the card is measured.
        .frame(width: Theme.Layout.modeTooltipMaxWidth, alignment: .leading)
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
        .background {
            shape.fill(traits.reduceTransparency ? Theme.Colors.solidPopup : Color(hex: 0x262B35))
                .overlay(shape.strokeBorder(Color.white.opacity(traits.increaseContrast ? 0.45 : 0.14), lineWidth: 1))
                .shadow(color: .black.opacity(0.35), radius: 8, y: 4)
        }
        .environment(\.colorScheme, .dark)
    }
}

/// Shows its content at `fraction` (0…1) of its height, from the top, clipped: the Agents section
/// folding away as the mode changes. Animatable, so the popover's height follows the spring
/// instead of jumping.
public struct FoldLayout: Layout {
    public var fraction: CGFloat

    public init(fraction: CGFloat) { self.fraction = fraction }

    public var animatableData: CGFloat {
        get { fraction }
        set { fraction = newValue }
    }

    public func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        guard let child = subviews.first else { return .zero }
        let size = child.sizeThatFits(ProposedViewSize(width: proposal.width, height: nil))
        return CGSize(width: proposal.width ?? size.width, height: size.height * min(max(fraction, 0), 1))
    }

    public func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        for child in subviews {
            child.place(at: bounds.origin, anchor: .topLeading, proposal: ProposedViewSize(width: bounds.width, height: nil))
        }
    }
}

/// Films and snapshots only: the mode pill caught mid-motion, as a pure function of time.
public struct ModeMotionPreview: Equatable, Sendable {
    /// The thumb, 0 (Coder) … 1 (Timer).
    public var position: Double
    /// Coder mode's sections, 0 (folded away) … 1 (open).
    public var fold: Double
    /// The segment under the pointer, if any.
    public var hover: PopoverModel.Mode?
    /// The tooltip showing, if any, and how far it has faded in.
    public var tooltip: PopoverModel.Mode?
    public var tooltipOpacity: Double

    public init(position: Double, fold: Double, hover: PopoverModel.Mode? = nil,
                tooltip: PopoverModel.Mode? = nil, tooltipOpacity: Double = 1) {
        self.position = position
        self.fold = fold
        self.hover = hover
        self.tooltip = tooltip
        self.tooltipOpacity = tooltipOpacity
    }
}

private struct ModeMotionPreviewKey: EnvironmentKey {
    static let defaultValue: ModeMotionPreview? = nil
}

extension EnvironmentValues {
    /// Films and snapshots: the mode pill at a fixed moment (nil in the app).
    public var modeMotionPreview: ModeMotionPreview? {
        get { self[ModeMotionPreviewKey.self] }
        set { self[ModeMotionPreviewKey.self] = newValue }
    }
}
