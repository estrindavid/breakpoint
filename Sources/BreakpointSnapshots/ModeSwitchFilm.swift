import AppKit
import SwiftUI
import BreakpointCore
import BreakpointKit

// The popover's mode pill in motion (SPEC §3.8, §4.6), frame by frame, for review:
//
//   BreakpointSnapshots --mode-film [reduce-motion]
//       raw RGBA frames (2200 × 1280, 60 fps) on stdout, for ffmpeg:
//       … | ffmpeg -f rawvideo -pix_fmt rgba -s 2200x1280 -r 60 -i - …
//   BreakpointSnapshots --mode-still SECONDS OUT.png
//   BreakpointSnapshots --mode-strip DIR        key frames as PNGs
//
// Every frame is a pure function of the film's time: the real `PopoverView` and `ModeSwitch`,
// driven through `modeMotionPreview` by the app's own springs and delays (`Theme.Motion.modeSwitch`,
// `.modeFold`, `modeTooltipDelay`, the 0.2 s tooltip fade). A drawn pointer rests on Timer until
// its tooltip comes up, clicks it, moves to Coder (the tooltip follows), clicks it and leaves.
// The popover follows the clicks; the close-up on the right shows the pill at 2.5× under the
// pointer. Nothing is captured from a screen.

enum ModeSwitchFilm {
    static let scene = CGSize(width: 1100, height: 640)
    static let scale: CGFloat = 2
    static let fps: Double = 60
    static let length: TimeInterval = 5.6
    /// When the mode changes: to Timer, then back to Coder.
    static let switches: [(at: TimeInterval, toTimer: Bool)] = [(1.8, true), (4.0, false)]
    /// When the pointer is on each segment of the close-up (enter, leave).
    static let onTimer: ClosedRange<TimeInterval> = 0.7...2.95
    static let onCoder: ClosedRange<TimeInterval> = 2.95...4.6
    /// The close-up pill: its top-left corner and magnification.
    static let closeUp = CGPoint(x: 900, y: 150)
    static let zoom: CGFloat = 2.5

    @MainActor
    static func run(_ args: [String]) -> Int32? {
        if let i = args.firstIndex(of: "--mode-film") {
            let reduceMotion = args.dropFirst(i + 1).first == "reduce-motion"
            return Film.stream(Int((length * fps).rounded()), of: "mode pill") { index in
                frame(at: Double(index) / fps, reduceMotion: reduceMotion)
            }
        }
        if let i = args.firstIndex(of: "--mode-still") {
            guard i + 2 < args.count, let t = Double(args[i + 1]) else { return Film.usage("--mode-still SECONDS OUT.png") }
            return Film.writeStill(frame(at: t, reduceMotion: false), to: args[i + 2])
        }
        if let i = args.firstIndex(of: "--mode-strip") {
            guard i + 1 < args.count else { return Film.usage("--mode-strip DIR") }
            let directory = URL(fileURLWithPath: args[i + 1], isDirectory: true)
            try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
            let times: [TimeInterval] = [0.5, 1.0, 1.2, 1.75, 1.85, 1.9, 1.95, 2.05, 2.3, 3.2, 4.1, 4.4, 5.2]
            for (index, t) in times.enumerated() {
                let path = directory.appendingPathComponent(String(format: "mode-pill-%02d-%.2fs.png", index + 1, t)).path
                if Film.writeStill(frame(at: t, reduceMotion: false), to: path) != 0 { return 1 }
            }
            return 0
        }
        return nil
    }

    // MARK: Motion

    /// SwiftUI's `spring(response:dampingFraction:)` from 0 to 1, `t` seconds after it starts.
    static func spring(_ t: TimeInterval, response: Double, damping: Double) -> Double {
        guard t > 0 else { return 0 }
        let omega = 2 * Double.pi / response
        if damping >= 1 { return 1 - exp(-omega * t) * (1 + omega * t) }
        let decay = damping * omega
        let damped = omega * (1 - damping * damping).squareRoot()
        return 1 - exp(-decay * t) * (cos(damped * t) + decay / damped * sin(damped * t))
    }

    static func easeInOut(_ x: Double) -> Double {
        let x = min(max(x, 0), 1)
        return x * x * (3 - 2 * x)
    }

    /// Whether the mode is Timer at `t`, and the pill's motion.
    static func motion(at t: TimeInterval, reduceMotion: Bool) -> (timer: Bool, preview: ModeMotionPreview) {
        var position = 0.0, fold = 1.0, timer = false
        for change in switches where t >= change.at {
            let from = timer ? 1.0 : 0.0, to = change.toTimer ? 1.0 : 0.0
            let since = t - change.at
            let fade = easeInOut(since / Theme.Motion.reduceMotionFade)
            let slide = reduceMotion ? fade
                : spring(since, response: Theme.Motion.modeSwitchResponse, damping: Theme.Motion.modeSwitchDamping)
            let folding = reduceMotion ? fade : spring(since, response: Theme.Motion.modeFoldResponse, damping: 0.9)
            position = from + (to - from) * slide
            fold = (1 - from) + ((1 - to) - (1 - from)) * folding
            timer = change.toTimer
        }
        var preview = ModeMotionPreview(position: position, fold: fold)
        // Hover and tooltip: up `modeTooltipDelay` after the pointer first rests, fading in over
        // 0.2 s; it follows the pointer to the other segment at once and fades out when it leaves.
        let hoverStart = onTimer.lowerBound, hoverEnd = onCoder.upperBound
        if t >= hoverStart, t < hoverEnd {
            preview.hover = t < onTimer.upperBound ? .timer : .coder
        }
        let shown = hoverStart + Theme.Motion.modeTooltipDelay
        if t >= shown {
            let fadeIn = easeInOut((t - shown) / Theme.Motion.subtitleSwapDuration)
            let fadeOut = t >= hoverEnd ? 1 - easeInOut((t - hoverEnd) / Theme.Motion.subtitleSwapDuration) : 1
            let opacity = min(fadeIn, fadeOut)
            if opacity > 0 {
                preview.tooltip = t < onTimer.upperBound ? .timer : .coder
                preview.tooltipOpacity = opacity
            }
        }
        return (timer, preview)
    }

    // MARK: Pointer

    /// The centre of a segment of the close-up pill, in the scene.
    static func target(_ mode: PopoverModel.Mode) -> CGPoint {
        let segment = Theme.Layout.modePillSegment, inset = Theme.Layout.modePillInset
        let local = CGPoint(x: inset + segment.width * (mode == .coder ? 0.5 : 1.5), y: inset + segment.height / 2)
        return CGPoint(x: closeUp.x + zoom * local.x, y: closeUp.y + zoom * local.y)
    }

    static func pointer(at t: TimeInterval) -> CGPoint {
        let rest = CGPoint(x: 1000, y: 470)
        let stops: [(TimeInterval, CGPoint)] = [(0, rest), (0.15, rest), (0.7, target(.timer)), (2.6, target(.timer)),
                                                (3.2, target(.coder)), (4.6, target(.coder)), (5.3, rest)]
        for (a, b) in zip(stops, stops.dropFirst()) where t <= b.0 {
            let k = easeInOut((t - a.0) / (b.0 - a.0))
            return CGPoint(x: a.1.x + (b.1.x - a.1.x) * k, y: a.1.y + (b.1.y - a.1.y) * k)
        }
        return rest
    }

    // MARK: Frame

    @MainActor
    static func frame(at t: TimeInterval, reduceMotion: Bool) -> CGImage? {
        let (timer, preview) = motion(at: t, reduceMotion: reduceMotion)
        let pressed = switches.contains { t >= $0.at - 0.1 && t < $0.at }
        let view = FilmFrame(timer: timer, preview: preview, pointer: pointer(at: t), pressed: pressed, reduceMotion: reduceMotion)
            .frame(width: scene.width, height: scene.height)
            .environment(\.colorScheme, .dark)
            .glassRendering(.opaque)
            .designOverrides(DesignOverrides(reduceMotion: reduceMotion, reduceTransparency: false, increaseContrast: false,
                                             freezeContinuousAnimations: true))
        let renderer = ImageRenderer(content: view)
        renderer.scale = scale
        return renderer.cgImage
    }
}

private struct FilmFrame: View {
    let timer: Bool
    let preview: ModeMotionPreview
    let pointer: CGPoint
    let pressed: Bool
    let reduceMotion: Bool

    var body: some View {
        let mode = PopoverModel.Mode(coderMode: !timer)
        ZStack(alignment: .topLeading) {
            LinearGradient(colors: [Color(hex: 0x2A3040), Color(hex: 0x141821)], startPoint: .topLeading, endPoint: .bottomTrailing)
            // The popover follows the clicks (the pointer is in the close-up).
            PopoverChrome { PopoverView(state: ModeStates.popover(coder: !timer), actions: .noop) }
                .environment(\.modeMotionPreview, ModeMotionPreview(position: preview.position, fold: preview.fold))
                .padding(.leading, 36).padding(.top, 24)
            FilmCaption(reduceMotion ? "The pill, 2.5× · Reduce Motion" : "The pill, 2.5×")
                .offset(x: 440, y: 96)
            ModeSwitch(mode: mode, previewPosition: preview.position, previewHover: preview.hover,
                       previewTooltip: preview.tooltip.map { ($0, preview.tooltipOpacity) }) { _ in }
                .scaleEffect(ModeSwitchFilm.zoom, anchor: .topLeading)
                .offset(x: ModeSwitchFilm.closeUp.x, y: ModeSwitchFilm.closeUp.y)
            FilmPointer()
                .scaleEffect(pressed ? 0.9 : 1, anchor: .topLeading)
                .offset(x: pointer.x, y: pointer.y)
        }
    }
}
