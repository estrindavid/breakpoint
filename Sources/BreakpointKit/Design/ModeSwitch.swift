import SwiftUI
import BreakpointCore
import BreakpointRuntime

/// The popover's mode switch (SPEC §3.8): one capsule with two labelled positions, Coder and
/// Timer, and a glass thumb that slides between them.
///
/// - At rest it is quiet: a recessed track, both labels at the secondary step; only the label under
///   the thumb is white. The bright labels are masked by the thumb itself, so as it slides the
///   label it reaches lights up and the one it leaves dims, letter by letter (the cross-fade).
/// - Motion: `Theme.Motion.modeSwitch` (the system spring, no visible overshoot). Reduce Motion:
///   the thumb cross-fades between the two positions (0.2 s) instead of sliding.
/// - Reduce Transparency: solid track and thumb. Increase Contrast: stronger rims, labels at 75%.
/// - Click a position to choose it. Keyboard: the popover's focus ring and Return / Space
///   (`PopoverCommands`). VoiceOver: one element, "Break timing", value "Coder" or "Timer" with
///   what it does, activate to switch, swipe up or down to adjust.
///
/// `previewPosition` (films only) draws the thumb at a fixed point, 0 = Coder … 1 = Timer.
public struct ModeSwitch: View {
    public typealias Mode = PopoverModel.Mode

    private let mode: Mode
    private let previewPosition: Double?
    private let previewHover: Mode?
    private let onSelect: (Mode) -> Void
    private let traits = DesignTraits()
    @State private var hovered: Mode?

    public init(mode: Mode, previewPosition: Double? = nil, previewHover: Mode? = nil,
                onSelect: @escaping (Mode) -> Void) {
        self.mode = mode
        self.previewPosition = previewPosition
        self.previewHover = previewHover
        self.onSelect = onSelect
    }

    public var body: some View {
        GeometryReader { geo in
            let inset = Theme.Layout.modeSwitchThumbInset
            let segment = max(0, (geo.size.width - 2 * inset) / 2)
            let thumbHeight = max(0, geo.size.height - 2 * inset)
            ZStack(alignment: .topLeading) {
                ModeSwitchTrack()
                thumbs(segment: segment, height: thumbHeight)
                labels(segment: segment, bright: false)
                labels(segment: segment, bright: true)
                    .mask(alignment: .topLeading) { thumbs(segment: segment, height: thumbHeight, mask: true) }
                    .allowsHitTesting(false)
                hitAreas(segment: segment)
            }
        }
        .frame(height: Theme.Layout.modeSwitchHeight)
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
    private var position: CGFloat {
        if let previewPosition { return CGFloat(min(max(previewPosition, 0), 1)) }
        return mode == .coder ? 0 : 1
    }

    /// One thumb that slides, or, under Reduce Motion, one resting on each position whose
    /// opacities cross-fade.
    @ViewBuilder
    private func thumbs(segment: CGFloat, height: CGFloat, mask: Bool = false) -> some View {
        let inset = Theme.Layout.modeSwitchThumbInset
        if traits.reduceMotion && previewPosition == nil {
            ForEach(Mode.allCases, id: \.self) { candidate in
                thumb(mask: mask)
                    .frame(width: segment, height: height)
                    .offset(x: inset + (candidate == .coder ? 0 : segment), y: inset)
                    .opacity(candidate == mode ? 1 : 0)
            }
        } else {
            thumb(mask: mask)
                .frame(width: segment, height: height)
                .offset(x: inset + position * segment, y: inset)
        }
    }

    @ViewBuilder
    private func thumb(mask: Bool) -> some View {
        if mask {
            Capsule(style: .continuous).fill(Color.white)
        } else {
            ModeSwitchThumb()
        }
    }

    private func labels(segment: CGFloat, bright: Bool) -> some View {
        HStack(spacing: 0) {
            ForEach(Mode.allCases, id: \.self) { candidate in
                label(candidate, bright: bright)
                    .frame(width: segment)
            }
        }
        .padding(.horizontal, Theme.Layout.modeSwitchThumbInset)
        .frame(maxHeight: .infinity)
    }

    private func label(_ candidate: Mode, bright: Bool) -> some View {
        let hover = (previewHover ?? hovered) == candidate && candidate != mode
        let resting = traits.secondaryOpacity
        let opacity = bright ? 1 : (hover ? min(1, resting + 0.2) : resting)
        return HStack(spacing: 5) {
            Image(systemName: candidate.symbol)
                .font(.system(size: 10.5, weight: .semibold))
            Text(candidate.title)
                .font(Theme.Typography.cueChip)
                .lineLimit(1)
        }
        .foregroundStyle(Color.white.opacity(opacity))
    }

    private func hitAreas(segment: CGFloat) -> some View {
        HStack(spacing: 0) {
            ForEach(Mode.allCases, id: \.self) { candidate in
                Button {
                    if candidate != mode { onSelect(candidate) }
                } label: {
                    Color.clear.contentShape(Capsule(style: .continuous))
                }
                .buttonStyle(.plain)
                .frame(width: segment)
                .onHover { inside in
                    withAnimation(Theme.Motion.hoverAnimation(inside, reduceMotion: traits.reduceMotion)) {
                        if inside { hovered = candidate } else if hovered == candidate { hovered = nil }
                    }
                }
            }
        }
        .padding(.horizontal, Theme.Layout.modeSwitchThumbInset)
        .frame(maxHeight: .infinity)
    }
}

/// The switch's track: recessed into the glass (a dark fill and a faint rim), solid under Reduce
/// Transparency, a stronger rim under Increase Contrast.
struct ModeSwitchTrack: View {
    private let traits = DesignTraits()

    var body: some View {
        let shape = Capsule(style: .continuous)
        shape.fill(traits.reduceTransparency ? Color(hex: 0x0E1218) : Color.black.opacity(0.22))
            .overlay(shape.strokeBorder(Color.white.opacity(traits.increaseContrast ? 0.30 : 0.08), lineWidth: 1))
    }
}

/// The thumb: a small piece of lit glass, its rim catching the light at the top, resting on a soft
/// contact shadow. Solid under Reduce Transparency; a bright rim under Increase Contrast.
struct ModeSwitchThumb: View {
    private let traits = DesignTraits()

    var body: some View {
        let shape = Capsule(style: .continuous)
        Group {
            if traits.reduceTransparency {
                shape.fill(Color(hex: 0x3A414C))
            } else {
                shape.fill(Color.white.opacity(traits.increaseContrast ? 0.22 : 0.15))
                    .overlay(shape.fill(LinearGradient(colors: [Color.white.opacity(0.10), .clear],
                                                       startPoint: .top, endPoint: .center)))
            }
        }
        .overlay(shape.strokeBorder(rim, lineWidth: 1))
        .shadow(color: .black.opacity(traits.reduceTransparency ? 0.0 : 0.30), radius: 2, y: 1)
    }

    private var rim: AnyShapeStyle {
        if traits.increaseContrast { return AnyShapeStyle(Color.white.opacity(0.60)) }
        return AnyShapeStyle(LinearGradient(colors: [Color.white.opacity(0.34), Color.white.opacity(0.08)],
                                            startPoint: .top, endPoint: .bottom))
    }
}

/// The one line under the switch: what the current mode does. It cross-fades when the mode changes.
/// `previewTimerMix` (films only) draws both lines at once, 0 = Coder's … 1 = Timer's.
public struct ModeCaption: View {
    private let mode: PopoverModel.Mode
    private let previewTimerMix: Double?
    private let traits = DesignTraits()

    public init(mode: PopoverModel.Mode, previewTimerMix: Double? = nil) {
        self.mode = mode
        self.previewTimerMix = previewTimerMix
    }

    public var body: some View {
        ZStack(alignment: .leading) {
            if let mix = previewTimerMix {
                Text(PopoverModel.Mode.coder.caption).opacity(1 - mix)
                Text(PopoverModel.Mode.timer.caption).opacity(mix)
            } else {
                Text(mode.caption)
                    .id(mode)
                    .transition(.opacity)
            }
        }
        .font(Theme.Typography.detail)
        .foregroundStyle(Color.white.opacity(traits.secondaryOpacity))
        .lineLimit(1)
        .minimumScaleFactor(11.0 / 12.0)
        .frame(maxWidth: .infinity, alignment: .leading)
        .animation(traits.animation(.subtitleSwap), value: mode)
        // The switch's value already says it.
        .accessibilityHidden(true)
    }
}

/// Shows its content at `fraction` (0…1) of its height, from the top, clipped: the Agents section
/// folding away under the mode switch. Animatable, so the popover's height follows the spring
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

/// Films only: the mode switch caught mid-motion, as a pure function of the film's time.
public struct ModeMotionPreview: Equatable, Sendable {
    /// The thumb, 0 (Coder) … 1 (Timer).
    public var position: Double
    /// The caption, 0 (Coder's line) … 1 (Timer's line).
    public var captionMix: Double
    /// Coder mode's sections, 0 (folded away) … 1 (open).
    public var fold: Double
    /// The position under the pointer, if any.
    public var hover: PopoverModel.Mode?

    public init(position: Double, captionMix: Double, fold: Double, hover: PopoverModel.Mode? = nil) {
        self.position = position
        self.captionMix = captionMix
        self.fold = fold
        self.hover = hover
    }
}

private struct ModeMotionPreviewKey: EnvironmentKey {
    static let defaultValue: ModeMotionPreview? = nil
}

extension EnvironmentValues {
    /// Films: the mode switch mid-motion (nil in the app).
    public var modeMotionPreview: ModeMotionPreview? {
        get { self[ModeMotionPreviewKey.self] }
        set { self[ModeMotionPreviewKey.self] = newValue }
    }
}
