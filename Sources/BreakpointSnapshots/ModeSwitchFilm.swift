import AppKit
import SwiftUI
import BreakpointCore
import BreakpointKit

// The popover's mode switch in motion (SPEC §3.8, §4.6), frame by frame, for review:
//
//   BreakpointSnapshots --mode-film [reduce-motion]
//       raw RGBA frames (1640 × 1280, 60 fps) on stdout, for ffmpeg:
//       … | ffmpeg -f rawvideo -pix_fmt rgba -s 1640x1280 -r 60 -i - …
//   BreakpointSnapshots --mode-still SECONDS OUT.png
//   BreakpointSnapshots --mode-strip DIR        key frames of the first switch as PNGs
//
// Every frame is a pure function of the film's time: the real `PopoverView` and `ModeSwitch`,
// driven through `modeMotionPreview` by the same springs the app uses (`Theme.Motion.modeSwitch`,
// `.modeFold`, the caption's 0.2 s cross-fade), and a drawn pointer that clicks Timer, then Coder.
// Nothing is captured from a screen.

enum ModeSwitchFilm {
    static let scene = CGSize(width: 820, height: 640)
    static let scale: CGFloat = 2
    static let fps: Double = 60
    static let length: TimeInterval = 4.6
    /// When the mode changes: to Timer, then back to Coder.
    static let switches: [(at: TimeInterval, toTimer: Bool)] = [(0.85, true), (3.15, false)]
    /// The close-up of the switch: its top-left corner and magnification.
    static let closeUp = CGPoint(x: 392, y: 150)
    static let zoom: CGFloat = 1.3

    @MainActor
    static func run(_ args: [String]) -> Int32? {
        if let i = args.firstIndex(of: "--mode-film") {
            let reduceMotion = args.dropFirst(i + 1).first == "reduce-motion"
            return Film.stream(Int((length * fps).rounded()), of: "mode switch") { index in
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
            let times: [TimeInterval] = [0.7, 0.9, 0.95, 1.0, 1.05, 1.12, 1.2, 1.35, 1.6]
            for (index, t) in times.enumerated() {
                let path = directory.appendingPathComponent(String(format: "mode-switch-%02d-%.2fs.png", index + 1, t)).path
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

    /// Whether the mode is Timer at `t`, and the motion of the switch, caption and fold.
    static func motion(at t: TimeInterval, reduceMotion: Bool) -> (timer: Bool, preview: ModeMotionPreview) {
        var position = 0.0, caption = 0.0, fold = 1.0, timer = false
        for change in switches where t >= change.at {
            let from = timer ? 1.0 : 0.0, to = change.toTimer ? 1.0 : 0.0
            let since = t - change.at
            let fade = easeInOut(since / Theme.Motion.reduceMotionFade)
            let slide = reduceMotion ? fade
                : spring(since, response: Theme.Motion.modeSwitchResponse, damping: Theme.Motion.modeSwitchDamping)
            let folding = reduceMotion ? fade : spring(since, response: Theme.Motion.modeFoldResponse, damping: 0.9)
            position = from + (to - from) * slide
            caption = from + (to - from) * easeInOut(since / Theme.Motion.subtitleSwapDuration)
            fold = (1 - from) + ((1 - to) - (1 - from)) * folding
            timer = change.toTimer
        }
        return (timer, ModeMotionPreview(position: position, captionMix: caption, fold: fold))
    }

    // MARK: Pointer

    /// The centre of a position of the close-up switch, in the scene.
    static func target(_ mode: PopoverModel.Mode) -> CGPoint {
        let inset = Theme.Layout.modeSwitchThumbInset
        let segment = (288 - 2 * inset) / 2
        let local = CGPoint(x: 16 + inset + segment * (mode == .coder ? 0.5 : 1.5), y: 16 + Theme.Layout.modeSwitchHeight / 2)
        return CGPoint(x: closeUp.x + zoom * local.x, y: closeUp.y + zoom * local.y)
    }

    static func pointer(at t: TimeInterval) -> CGPoint {
        let rest = CGPoint(x: 640, y: 330)
        let stops: [(TimeInterval, CGPoint)] = [(0, rest), (0.15, rest), (0.65, target(.timer)), (2.3, target(.timer)),
                                                (2.95, target(.coder)), (3.9, target(.coder)), (4.5, rest)]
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
        let point = pointer(at: t)
        var hover: PopoverModel.Mode?
        for mode in PopoverModel.Mode.allCases where abs(point.x - target(mode).x) < 90 && abs(point.y - target(mode).y) < 20 {
            hover = mode
        }
        var shown = preview
        shown.hover = hover
        let pressed = switches.contains { t >= $0.at - 0.1 && t < $0.at }
        let view = FilmFrame(timer: timer, preview: shown, pointer: point, pressed: pressed, reduceMotion: reduceMotion)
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
            PopoverChrome { PopoverView(state: ModeStates.popover(coder: !timer), actions: .noop) }
                .environment(\.modeMotionPreview, preview)
                .padding(.leading, 36).padding(.top, 24)
            VStack(alignment: .leading, spacing: 8) {
                ModeSwitch(mode: mode, previewPosition: preview.position, previewHover: preview.hover) { _ in }
                ModeCaption(mode: mode, previewTimerMix: preview.captionMix).padding(.horizontal, 4)
            }
            .frame(width: 288)
            .padding(16)
            .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(Theme.Colors.glassApproximation)
                .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(Color.white.opacity(0.12), lineWidth: 1)))
            .scaleEffect(ModeSwitchFilm.zoom, anchor: .topLeading)
            .offset(x: ModeSwitchFilm.closeUp.x, y: ModeSwitchFilm.closeUp.y)
            FilmCaption(reduceMotion ? "Coder mode · Reduce Motion" : "Coder mode")
                .offset(x: ModeSwitchFilm.closeUp.x, y: 96)
            FilmPointer()
                .scaleEffect(pressed ? 0.9 : 1, anchor: .topLeading)
                .offset(x: pointer.x, y: pointer.y)
        }
    }
}
