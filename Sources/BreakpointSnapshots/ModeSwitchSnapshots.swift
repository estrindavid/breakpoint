import AppKit
import SwiftUI
import BreakpointCore
import BreakpointKit

// The popover's mode switch, Coder / Timer (SPEC §3.8): the popover in both modes, the switch on
// its own in every state, and, for design review, the two placements that were not chosen (drawn
// here only; the app has just the strip in the main panel).
//
//   BreakpointSnapshots menubar/popover-coder-mode menubar/popover-timer-mode menubar/mode-switch
//   BreakpointSnapshots menubar/mode-variant      the three designs side by side, on and off
//   BreakpointSnapshots menubar/mode-overview     the pitch picture

enum ModeSwitchSnapshots {
    @MainActor static var all: [Snapshot] {
        var list: [Snapshot] = []
        for (name, coder) in [("coder", true), ("timer", false)] {
            list.append(Snapshot("menubar/popover-\(name)-mode", scenes: SnapshotScene.popupBackdrops,
                                 variants: SnapshotVariant.accessibility, renderer: .imageRenderer, padding: 32) {
                PopoverChrome { PopoverView(state: ModeStates.popover(coder: coder), actions: .noop) }
            })
            // Light glass: the real popover over a drawn, bright desktop that its glass blurs.
            list.append(Snapshot("menubar/glass-popover-\(name)-mode", size: CGSize(width: 520, height: 640),
                                 scenes: SnapshotScene.darkOnly, variants: [.standard, .increaseContrast]) {
                GlassStage { GlassDesktop(canvas: CGSize(width: 900, height: 640), viewport: CGRect(x: 380, y: 0, width: 520, height: 640)) } content: {
                    PopoverChrome(arrow: false) { PopoverView(state: ModeStates.popover(coder: coder), actions: .noop) }
                        .frame(width: 320)
                        .padding(.top, 24)
                        .frame(maxHeight: .infinity, alignment: .top)
                }
            })
        }
        list.append(Snapshot("menubar/popover-timer-mode-keyboard-focus", scenes: SnapshotScene.popupBackdrops,
                             renderer: .imageRenderer, padding: 32) {
            // The focus ring on the switch (third control: Take a break, Pause, the switch).
            PopoverChrome { PopoverView(state: ModeStates.popover(coder: false), actions: .noop, previewFocusIndex: 2) }
        })
        list.append(Snapshot("menubar/mode-switch", scenes: SnapshotScene.popupBackdrops,
                             variants: [.standard, .increaseContrast, .reduceTransparency], renderer: .imageRenderer, padding: 24) {
            ModeSwitchSheet()
        })
        list.append(Snapshot("menubar/mode-variant", scenes: [SnapshotScene(appearance: .dark, backdrop: .dark)],
                             renderer: .imageRenderer, padding: 28) {
            ModeVariantSheet()
        })
        list.append(Snapshot("menubar/mode-overview", scenes: [SnapshotScene(appearance: .dark, backdrop: .dark)],
                             renderer: .imageRenderer, padding: 36) {
            ModeOverview()
        })
        return list
    }
}

// MARK: - States

@MainActor
enum ModeStates {
    /// The popover with an agent working, in Coder mode or Timer mode.
    static func popover(coder: Bool) -> AppState {
        let state = AppState.preview(.agentWorking)
        state.settings.coderMode = coder
        if !coder { state.menuBar.badge = .none }
        return state
    }
}

// MARK: - The switch on its own

/// Both positions, under the pointer and with the keyboard focus ring, at the popover's width.
private struct ModeSwitchSheet: View {
    private let width: CGFloat = 288

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            row("Coder", ModeSwitch(mode: .coder) { _ in }, caption: .coder)
            row("Timer", ModeSwitch(mode: .timer) { _ in }, caption: .timer)
            row("Coder, pointer on Timer", ModeSwitch(mode: .coder, previewHover: .timer) { _ in }, caption: .coder)
            row("Mid-slide (film frame)", ModeSwitch(mode: .timer, previewPosition: 0.45) { _ in }, caption: nil)
            row("Keyboard focus", ModeSwitch(mode: .timer) { _ in }
                .overlay(Capsule(style: .circular).strokeBorder(Theme.Colors.mint.opacity(0.6), lineWidth: 2).padding(-3)),
                caption: .timer)
        }
        .padding(16)
        .frame(width: width + 32)
        .background(PopoverPanel())
        .environment(\.colorScheme, .dark)
    }

    private func row(_ title: String, _ control: some View, caption: PopoverModel.Mode?) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(title.uppercased())
                .font(.system(size: 9, weight: .semibold)).tracking(0.6)
                .foregroundStyle(Color.white.opacity(0.45))
            control.frame(width: width)
            if let caption { ModeCaption(mode: caption).padding(.horizontal, 4).frame(width: width) }
        }
    }
}

/// The popover's glass approximation, for sheets of parts.
private struct PopoverPanel: View {
    var body: some View {
        RoundedRectangle(cornerRadius: 12, style: .continuous)
            .fill(Theme.Colors.glassApproximation)
            .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(Color.white.opacity(0.12), lineWidth: 1))
    }
}

// MARK: - The designs that were not chosen (design review only)

/// B. Header pill: a compact pill in the top bar, beside the gear, text only; the thumb is a solid
/// light chip with dark text. Its caption sits under the top bar at the trailing edge.
struct HeaderPillSwitch: View {
    let mode: PopoverModel.Mode

    var body: some View {
        HStack(spacing: 0) {
            ForEach(PopoverModel.Mode.allCases, id: \.self) { candidate in
                Text(candidate.title)
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(candidate == mode ? Theme.Colors.onAccent : Color.white.opacity(0.6))
                    .frame(width: 46, height: 20)
                    .background {
                        if candidate == mode {
                            Capsule(style: .continuous).fill(Color.white.opacity(0.92))
                        }
                    }
            }
        }
        .padding(2)
        .background(Capsule(style: .continuous).fill(Color.white.opacity(0.08))
            .overlay(Capsule(style: .continuous).strokeBorder(Color.white.opacity(0.10), lineWidth: 1)))
    }
}

/// C. Card row: an inset card above the agents; the mode as a sentence on the leading side, a small
/// knob track between two words on the trailing side, the caption under the sentence.
struct CardRowSwitch: View {
    let mode: PopoverModel.Mode

    var body: some View {
        HStack(alignment: .center, spacing: 10) {
            VStack(alignment: .leading, spacing: 2) {
                Text(mode == .coder ? "Breaks follow your agent" : "Breaks follow the clock")
                    .font(Theme.Typography.bodySemibold)
                    .foregroundStyle(Theme.Colors.white(.body))
                Text(mode.caption)
                    .font(.system(size: 11))
                    .foregroundStyle(Color.white.opacity(0.6))
                    .lineLimit(2)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 0)
            HStack(spacing: 6) {
                Image(systemName: PopoverModel.Mode.coder.symbol)
                    .foregroundStyle(Color.white.opacity(mode == .coder ? 1 : 0.45))
                ZStack(alignment: mode == .coder ? .leading : .trailing) {
                    Capsule(style: .continuous).fill(Color.black.opacity(0.25))
                        .overlay(Capsule(style: .continuous).strokeBorder(Color.white.opacity(0.12), lineWidth: 1))
                    Circle().fill(Theme.Colors.mint).padding(3)
                }
                .frame(width: 38, height: 20)
                Image(systemName: PopoverModel.Mode.timer.symbol)
                    .foregroundStyle(Color.white.opacity(mode == .timer ? 1 : 0.45))
            }
            .font(.system(size: 11, weight: .semibold))
        }
        .padding(12)
        .background(RoundedRectangle(cornerRadius: Theme.Radius.insetCard, style: .continuous).fill(Color.white.opacity(0.06))
            .overlay(RoundedRectangle(cornerRadius: Theme.Radius.insetCard, style: .continuous)
                .strokeBorder(Color.white.opacity(0.07), lineWidth: 1)))
    }
}

/// One popover with one of the three designs, in either mode.
struct ModeVariantPopover: View {
    enum Design: CaseIterable { case strip, header, card }
    let design: Design
    let coder: Bool

    var body: some View {
        let mode = PopoverModel.Mode(coderMode: coder)
        PopoverChrome {
            switch design {
            case .strip:
                PopoverView(state: ModeStates.popover(coder: coder), actions: .noop)
            case .header:
                PopoverView(state: ModeStates.popover(coder: coder), actions: .noop)
                    .environment(\.popoverModeDesignSlots, PopoverModeDesignSlots(
                        header: AnyView(HeaderPillSwitch(mode: mode).padding(.trailing, 4)),
                        underHeader: AnyView(Text(mode.caption).font(.system(size: 10.5))
                            .foregroundStyle(Color.white.opacity(0.5)).padding(.trailing, 6))))
            case .card:
                PopoverView(state: ModeStates.popover(coder: coder), actions: .noop)
                    .environment(\.popoverModeDesignSlots, PopoverModeDesignSlots(panel: AnyView(CardRowSwitch(mode: mode))))
            }
        }
    }
}

/// The three designs, Coder and Timer, side by side.
private struct ModeVariantSheet: View {
    var body: some View {
        HStack(alignment: .top, spacing: 28) {
            ForEach(Array(ModeVariantPopover.Design.allCases.enumerated()), id: \.offset) { index, design in
                VStack(alignment: .leading, spacing: 10) {
                    Text(["A · Strip in the main panel", "B · Pill in the top bar", "C · Card row above the agents"][index])
                        .font(.system(size: 13, weight: .semibold)).foregroundStyle(.white.opacity(0.85))
                    HStack(alignment: .top, spacing: 14) {
                        ModeVariantPopover(design: design, coder: true)
                        ModeVariantPopover(design: design, coder: false)
                    }
                }
            }
        }
        .environment(\.colorScheme, .dark)
    }
}

// MARK: - The pitch picture

/// Coder and Timer side by side, the chosen switch large, the two other designs small.
private struct ModeOverview: View {
    var body: some View {
        VStack(alignment: .leading, spacing: 22) {
            VStack(alignment: .leading, spacing: 4) {
                Text("Coder mode")
                    .font(.system(size: 30, weight: .bold, design: .rounded)).foregroundStyle(.white)
                Text("One switch in the menu-bar panel. Coder: breaks wait for your agent. Timer: a plain break timer.")
                    .font(.system(size: 15)).foregroundStyle(.white.opacity(0.7))
            }
            HStack(alignment: .top, spacing: 36) {
                labelled("Coder", PopoverChrome { PopoverView(state: ModeStates.popover(coder: true), actions: .noop) })
                labelled("Timer", PopoverChrome { PopoverView(state: ModeStates.popover(coder: false), actions: .noop) })
                VStack(alignment: .leading, spacing: 26) {
                    labelled("The switch, 2×", VStack(alignment: .leading, spacing: 18) {
                        large(.coder)
                        large(.timer)
                    })
                    labelled("Not chosen", HStack(alignment: .top, spacing: 18) {
                        small("B · Pill in the top bar", .header)
                        small("C · Card row", .card)
                    })
                }
            }
        }
        .environment(\.colorScheme, .dark)
    }

    private func labelled(_ title: String, _ content: some View) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(title.uppercased())
                .font(.system(size: 11, weight: .semibold)).tracking(0.8)
                .foregroundStyle(.white.opacity(0.55))
            content
        }
    }

    private func large(_ mode: PopoverModel.Mode) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            ModeSwitch(mode: mode) { _ in }
            ModeCaption(mode: mode).padding(.horizontal, 4)
        }
        .frame(width: 288)
        .padding(16)
        .background(PopoverPanel())
        .scaleEffect(2, anchor: .topLeading)
        .frame(width: 640, height: 2 * 78, alignment: .topLeading)
    }

    private func small(_ title: String, _ design: ModeVariantPopover.Design) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(title).font(.system(size: 11, weight: .medium)).foregroundStyle(.white.opacity(0.6))
            HStack(alignment: .top, spacing: 8) {
                ModeVariantPopover(design: design, coder: true)
                ModeVariantPopover(design: design, coder: false)
            }
            .scaleEffect(0.45, anchor: .topLeading)
            .frame(width: 0.45 * 660, height: 0.45 * 640, alignment: .topLeading)
        }
    }
}
