import AppKit
import SwiftUI
import BreakpointCore
import BreakpointKit

// The popover's mode pill, Coder / Timer (SPEC §3.8): the popover in both modes, with each
// segment's tooltip, with keyboard focus, over light glass; the pill on its own at 3×; the two
// always-visible cues considered; and the pitch picture.
//
//   BreakpointSnapshots menubar/popover-coder-mode menubar/popover-timer-mode menubar/popover-mode-tooltip
//   BreakpointSnapshots menubar/mode-pill menubar/mode-pill-cues menubar/mode-overview

enum ModeSwitchSnapshots {
    @MainActor static var all: [Snapshot] {
        var list: [Snapshot] = []
        for (name, coder) in [("coder", true), ("timer", false)] {
            list.append(Snapshot("menubar/popover-\(name)-mode", scenes: SnapshotScene.popupBackdrops,
                                 variants: SnapshotVariant.accessibility, renderer: .imageRenderer, padding: 32) {
                PopoverChrome { PopoverView(state: ModeStates.popover(coder: coder), actions: .noop) }
            })
            // Light glass: the real popover over a drawn, bright desktop that its glass blurs.
            list.append(Snapshot("menubar/glass-popover-\(name)-mode", size: CGSize(width: 520, height: 600),
                                 scenes: SnapshotScene.darkOnly, variants: [.standard, .increaseContrast]) {
                GlassStage { GlassDesktop(canvas: CGSize(width: 900, height: 600), viewport: CGRect(x: 380, y: 0, width: 520, height: 600)) } content: {
                    PopoverChrome(arrow: false) { PopoverView(state: ModeStates.popover(coder: coder), actions: .noop) }
                        .frame(width: 320)
                        .padding(.top, 24)
                        .frame(maxHeight: .infinity, alignment: .top)
                }
            })
            // The pointer resting on a segment: its tooltip under the pill, over the status.
            list.append(Snapshot("menubar/popover-mode-tooltip-\(name)", scenes: SnapshotScene.popupBackdrops,
                                 variants: [.standard, .increaseContrast], renderer: .imageRenderer, padding: 32) {
                ModeStates.withTooltip(coder: true, over: coder ? .coder : .timer)
            })
        }
        list.append(Snapshot("menubar/popover-timer-mode-keyboard-focus", scenes: SnapshotScene.popupBackdrops,
                             renderer: .imageRenderer, padding: 32) {
            // Take a break, Pause, the pill: its focus ring and the current mode's tooltip.
            PopoverChrome { PopoverView(state: ModeStates.popover(coder: false), actions: .noop, previewFocusIndex: 2) }
        })
        list.append(Snapshot("menubar/mode-pill", scenes: SnapshotScene.popupBackdrops,
                             variants: [.standard, .increaseContrast, .reduceTransparency], renderer: .imageRenderer, padding: 24) {
            ModePillSheet()
        })
        list.append(Snapshot("menubar/mode-pill-cues", scenes: [SnapshotScene(appearance: .dark, backdrop: .dark)],
                             renderer: .imageRenderer, padding: 24) {
            ModeCueSheet()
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

    /// The popover with the pointer resting on `segment` and its tooltip showing.
    static func withTooltip(coder: Bool, over segment: PopoverModel.Mode) -> some View {
        PopoverChrome { PopoverView(state: popover(coder: coder), actions: .noop) }
            .environment(\.modeMotionPreview, ModeMotionPreview(position: coder ? 0 : 1, fold: coder ? 1 : 0,
                                                                 hover: segment, tooltip: segment))
    }
}

// MARK: - Parts

/// The popover's glass approximation, for sheets of parts.
struct PopoverPanel: View {
    var body: some View {
        RoundedRectangle(cornerRadius: 12, style: .continuous)
            .fill(Theme.Colors.glassApproximation)
            .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(Color.white.opacity(0.12), lineWidth: 1))
    }
}

private struct SheetLabel: View {
    let text: String
    init(_ text: String) { self.text = text }
    var body: some View {
        Text(text.uppercased())
            .font(.system(size: 9, weight: .semibold)).tracking(0.6)
            .foregroundStyle(Color.white.opacity(0.5))
    }
}

/// The pill enlarged: every state it can be in.
private struct ModePillSheet: View {
    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(alignment: .top, spacing: 28) {
                cell("Coder", ModeSwitch(mode: .coder) { _ in })
                cell("Timer", ModeSwitch(mode: .timer) { _ in })
                cell("Coder, pointer on Timer", ModeSwitch(mode: .coder, previewHover: .timer) { _ in })
                cell("Mid-slide", ModeSwitch(mode: .timer, previewPosition: 0.5) { _ in })
            }
            HStack(alignment: .top, spacing: 18) {
                tooltip("Tooltip, Coder segment", .coder)
                tooltip("Tooltip, Timer segment", .timer)
            }
        }
        .padding(18)
        .background(PopoverPanel())
        .environment(\.colorScheme, .dark)
    }

    private func cell(_ title: String, _ pill: some View) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            SheetLabel(title)
            pill.scaleEffect(3, anchor: .topLeading)
                .frame(width: 3 * ModeSwitch.size.width, height: 3 * ModeSwitch.size.height, alignment: .topLeading)
        }
    }

    private func tooltip(_ title: String, _ mode: PopoverModel.Mode) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            SheetLabel(title)
            ModeTooltip(mode: mode).fixedSize()
        }
    }
}

/// The always-visible cues considered: the agent colour on Coder's thumb (chosen), and a word
/// beside the pill for two seconds after switching (not chosen: gone after two seconds).
private struct ModeCueSheet: View {
    var body: some View {
        HStack(alignment: .top, spacing: 36) {
            VStack(alignment: .leading, spacing: 10) {
                SheetLabel("Chosen · agent colour on Coder's thumb")
                HStack(spacing: 24) {
                    big(ModeSwitch(mode: .coder) { _ in })
                    big(ModeSwitch(mode: .timer) { _ in })
                }
            }
            VStack(alignment: .leading, spacing: 10) {
                SheetLabel("Considered · a word for 2 s after switching")
                HStack(spacing: 8) {
                    Text("Timer").font(.system(size: 11, weight: .semibold)).foregroundStyle(.white.opacity(0.75))
                    ModeSwitch(mode: .timer) { _ in }
                }
                .scaleEffect(3, anchor: .topLeading)
                .frame(width: 3 * (ModeSwitch.size.width + 40), height: 3 * ModeSwitch.size.height, alignment: .topLeading)
            }
        }
        .padding(18)
        .background(PopoverPanel())
        .environment(\.colorScheme, .dark)
    }

    private func big(_ pill: some View) -> some View {
        pill.scaleEffect(3, anchor: .topLeading)
            .frame(width: 3 * ModeSwitch.size.width, height: 3 * ModeSwitch.size.height, alignment: .topLeading)
    }
}

// MARK: - The pitch picture

/// Coder and Timer side by side, each segment's tooltip, the pill at 3× in each state.
private struct ModeOverview: View {
    var body: some View {
        VStack(alignment: .leading, spacing: 22) {
            VStack(alignment: .leading, spacing: 4) {
                Text("Coder mode")
                    .font(.system(size: 30, weight: .bold, design: .rounded)).foregroundStyle(.white)
                Text("A two-icon pill beside the gear. Coder: breaks wait for your agent. Timer: a plain break timer.")
                    .font(.system(size: 15)).foregroundStyle(.white.opacity(0.7))
            }
            HStack(alignment: .top, spacing: 32) {
                labelled("Coder", PopoverChrome { PopoverView(state: ModeStates.popover(coder: true), actions: .noop) })
                labelled("Timer", PopoverChrome { PopoverView(state: ModeStates.popover(coder: false), actions: .noop) })
                VStack(alignment: .leading, spacing: 26) {
                    labelled("The pill, 3×", HStack(alignment: .top, spacing: 30) {
                        large("Coder", .coder)
                        large("Timer", .timer)
                    })
                    labelled("Hover a segment (after 0.4 s)", VStack(alignment: .leading, spacing: 12) {
                        hover(.coder)
                        hover(.timer)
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

    private func large(_ title: String, _ mode: PopoverModel.Mode) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            ModeSwitch(mode: mode) { _ in }
                .scaleEffect(3, anchor: .topLeading)
                .frame(width: 3 * ModeSwitch.size.width, height: 3 * ModeSwitch.size.height, alignment: .topLeading)
            Text(title).font(.system(size: 12, weight: .medium)).foregroundStyle(.white.opacity(0.6))
        }
        .padding(16)
        .background(PopoverPanel())
    }

    /// The top of the popover with the pointer on `segment`, its tooltip under the pill.
    private func hover(_ segment: PopoverModel.Mode) -> some View {
        ModeStates.withTooltip(coder: true, over: segment)
            .frame(width: 322, height: 150, alignment: .top)
            .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
            .overlay(alignment: .topLeading) {
                // The pill's segments in the popover: 16 pt padding, 26 pt gear, 6 pt gap; the arrow is 11 pt.
                FilmPointer().offset(x: 320 - 16 - 26 - 6 - 64 + (segment == .coder ? 17 : 47), y: 11 + 12 + 14)
            }
    }
}
