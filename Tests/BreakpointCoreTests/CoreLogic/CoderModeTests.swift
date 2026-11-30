import Foundation
import Testing
@testable import BreakpointCore

/// Coder mode off (Timer, SPEC §2.5): a plain break timer. Agent and shell events never time, delay
/// or offer a break; a due break is offered at the next pause in typing (at 1 × its cadence, not
/// 1.5 ×), and every other guard still applies.
@Suite("Coder mode off: Timer timing (SPEC §2.5)")
struct CoderModeTests {
    let now = Fixture.date(14)

    var timer: Settings {
        var settings = Settings.defaults
        settings.coderMode = false
        return settings
    }

    /// Still time 55 min of 50 (due, below 1.5 ×), screen 12 of 20; quiet input.
    func dueStretch(_ settings: Settings, input: InputSample? = nil) -> EngineSnapshot {
        Make.snapshot(at: now, screen: 12 * 60, still: 55 * 60, settings: settings, input: input)
    }

    func agent() -> Opportunity { Make.opportunity(.agentStarted, source: .claudeCode, session: "s1", at: now) }
    func shell() -> Opportunity { Make.opportunity(.longCommand, source: .shell, session: "4242", at: now) }
    func pause() -> Opportunity { Make.opportunity(.typingPause, at: now) }

    // MARK: Engine

    @Test func agentAndShellOpportunitiesNeverOffer() {
        for opportunity in [agent(), shell()] {
            #expect(BreakEngine.decide(dueStretch(timer), opportunity: opportunity, now: now) == .suppress(.timerMode))
            // Not even well overdue, and not held while typing: they are simply not used.
            var typing = Make.snapshot(at: now, screen: 40 * 60, still: 90 * 60, settings: timer)
            typing.input.secondsSinceKey = 0
            #expect(BreakEngine.decide(typing, opportunity: opportunity, now: now) == .suppress(.timerMode))
        }
        // Coder mode, the same snapshot: the agent's run offers the stretch.
        #expect(BreakEngine.decide(dueStretch(.defaults), opportunity: agent(), now: now).offer?.kind == .move)
    }

    @Test func aPauseInTypingOffersADueBreakAtItsCadence() throws {
        let offer = try #require(BreakEngine.decide(dueStretch(timer), opportunity: pause(), now: now).offer)
        #expect(offer.kind == .move && offer.length == 120 && offer.overdueBy == 5 * 60)
        #expect(offer.expectedRunLength == nil)
        #expect(Copy.nudgeSubtitle(for: offer) == "55 min since you moved")
        // Coder mode waits for 1.5 × the cadence before a pause may offer it.
        #expect(BreakEngine.decide(dueStretch(.defaults), opportunity: pause(), now: now) == .nothing)
        // Exactly at the cadence counts; a second before does not.
        let atCadence = Make.snapshot(at: now, screen: 0, still: 50 * 60, settings: timer)
        #expect(BreakEngine.decide(atCadence, opportunity: pause(), now: now).offer?.kind == .move)
        let before = Make.snapshot(at: now, screen: 20 * 60 - 1, still: 50 * 60 - 1, settings: timer)
        #expect(BreakEngine.decide(before, opportunity: pause(), now: now) == .nothing)
        // An eye rest the same way.
        let eyes = Make.snapshot(at: now, screen: 21 * 60, still: 10 * 60, settings: timer)
        #expect(BreakEngine.decide(eyes, opportunity: pause(), now: now).offer?.kind == .eyes)
        #expect(BreakEngine.dueFactor(.typingPause, settings: timer) == 1)
        #expect(BreakEngine.dueFactor(.typingPause, settings: .defaults) == Timing.typingPauseCadenceFactor)
    }

    @Test func strictModeDoesNotApply() {
        var strict = timer
        strict.strictAgentOnly = true
        #expect(BreakEngine.decide(dueStretch(strict), opportunity: pause(), now: now).offer?.kind == .move)
        var coder = Settings.defaults
        coder.strictAgentOnly = true
        let wellOverdue = Make.snapshot(at: now, screen: 0, still: 80 * 60, settings: coder)
        #expect(BreakEngine.decide(wellOverdue, opportunity: pause(), now: now) == .suppress(.strictMode))
    }

    @Test func everyOtherGuardStays() {
        // Typing and the pointer hold it; a microphone not yet a call holds it.
        var typing = dueStretch(timer)
        typing.input.secondsSinceKey = 1
        #expect(BreakEngine.decide(typing, opportunity: pause(), now: now) == .hold(.typing))
        var dragging = dueStretch(timer)
        dragging.input.mouseButtonDown = true
        #expect(BreakEngine.decide(dragging, opportunity: pause(), now: now) == .hold(.pointer))
        var dictating = dueStretch(timer)
        dictating.microphonePending = true
        #expect(BreakEngine.decide(dictating, opportunity: pause(), now: now) == .hold(.microphone))
        // Calls and pauses.
        var call = dueStretch(timer)
        call.pause = PauseState(reasons: [.call(.camera)])
        #expect(BreakEngine.decide(call, opportunity: pause(), now: now) == .suppress(.paused(.call(.camera))))
        // Away, cool-down, nudge spacing.
        var away = dueStretch(timer)
        away.presence = .away(since: now, cause: .locked)
        #expect(BreakEngine.decide(away, opportunity: pause(), now: now) == .suppress(.away))
        var cooling = dueStretch(timer)
        cooling.pause = PauseState(cooldownUntil: now.plus(seconds: 30))
        #expect(BreakEngine.decide(cooling, opportunity: pause(), now: now) == .suppress(.cooldown(until: now.plus(seconds: 30))))
        var spaced = dueStretch(timer)
        spaced.lastNudgeAt = now.plus(minutes: -4)
        #expect(BreakEngine.decide(spaced, opportunity: pause(), now: now) == .suppress(.spacing(until: now.plus(minutes: 6))))
        // Refusal pacing: a declined stretch is spaced; the third no in a row spaces it a cadence.
        var declined = dueStretch(timer)
        declined.kindSpacedUntil[.move] = now.plus(minutes: 8)
        #expect(BreakEngine.decide(declined, opportunity: pause(), now: now) == .nothing)
        #expect(BreakEngine.spacingAfterRefusal(.move, refusalsInARow: 3, cadence: timer.cadence) == 50 * 60)
        // Two refused stretches in a row: a breather instead.
        var refused = dueStretch(timer)
        refused.consecutiveMoveRefusals = 2
        #expect(BreakEngine.decide(refused, opportunity: pause(), now: now).offer?.kind == .breathe)
    }

    @Test func onlyAMirroredDisplayKeepsItQuiet() {
        var mirrored = dueStretch(timer)
        mirrored.input.displayMirrored = true
        #expect(BreakEngine.decide(mirrored, opportunity: pause(), now: now) == .suppress(.presenting(.displayMirrored)))
        // A keep-awake tool can hold the assertion all day: the pause still offers (a plain nudge,
        // never a countdown: `AutoStartRules`).
        var keptAwake = dueStretch(timer)
        keptAwake.input.displaySleepPrevented = true
        #expect(BreakEngine.decide(keptAwake, opportunity: pause(), now: now).offer?.kind == .move)
        #expect(!AutoStartRules.allows(keptAwake.input, microphonePending: false))
        // Coder mode keeps both quiet (agent runs still offer there).
        var coder = Make.snapshot(at: now, screen: 0, still: 80 * 60)
        coder.input.displaySleepPrevented = true
        #expect(BreakEngine.decide(coder, opportunity: pause(), now: now) == .suppress(.presenting(.displayKeptAwake)))
    }

    @Test func neverAWalk() {
        // A walk follows an agent's expected run; no agent opportunity reaches the engine.
        var snapshot = dueStretch(timer)
        snapshot.expectedRunLengths = [.claudeCode: 15 * 60]
        #expect(BreakEngine.decide(snapshot, opportunity: pause(), now: now).offer?.kind == .move)
    }

    // MARK: Detector

    func detectorSnapshot(_ settings: Settings, keyIdle: TimeInterval, still: TimeInterval = 55 * 60,
                          commands: [RunningCommand] = [], at time: Date) -> EngineSnapshot {
        var s = Make.snapshot(at: time, screen: 0, still: still, settings: settings,
                              input: InputSample(takenAt: time, secondsSinceKey: keyIdle, secondsSinceAnyInput: min(keyIdle, 1)))
        s.commands = commands
        return s
    }

    @Test func detectorRaisesAPauseOnceTheBreakIsDue() {
        var d = OpportunityDetector()
        // Due, typing: nothing yet.
        #expect(d.evaluate(detectorSnapshot(timer, keyIdle: 3, at: now), now: now).isEmpty)
        // 8 s quiet: one pause.
        let found = d.evaluate(detectorSnapshot(timer, keyIdle: 8, at: now.plus(seconds: 5)), now: now.plus(seconds: 5))
        #expect(found.map(\.kind) == [.typingPause])
        // The same pause raises nothing more.
        #expect(d.evaluate(detectorSnapshot(timer, keyIdle: 20, at: now.plus(seconds: 17)), now: now.plus(seconds: 17)).isEmpty)
        // A key press re-arms it.
        #expect(d.evaluate(detectorSnapshot(timer, keyIdle: 1, at: now.plus(seconds: 30)), now: now.plus(seconds: 30)).isEmpty)
        #expect(d.evaluate(detectorSnapshot(timer, keyIdle: 9, at: now.plus(seconds: 38)), now: now.plus(seconds: 38)).count == 1)

        // Coder mode at the same still time (below 1.5 ×): no pause.
        var coder = OpportunityDetector()
        #expect(coder.evaluate(detectorSnapshot(.defaults, keyIdle: 30, at: now), now: now).isEmpty)
        // Not yet due in Timer mode: no pause either.
        var early = OpportunityDetector()
        #expect(early.evaluate(detectorSnapshot(timer, keyIdle: 30, still: 49 * 60, at: now), now: now).isEmpty)
        // Strict mode does not apply.
        var strict = timer
        strict.strictAgentOnly = true
        var d2 = OpportunityDetector()
        #expect(d2.evaluate(detectorSnapshot(strict, keyIdle: 30, at: now), now: now).count == 1)
    }

    @Test func detectorRaisesNoLongCommand() {
        var d = OpportunityDetector()
        let swift = RunningCommand(shellPID: "4242", command: "swift", cwd: "/Users/dev/breakpoint", startedAt: now)
        let quiet = detectorSnapshot(timer, keyIdle: 1, still: 0, commands: [swift], at: now.plus(seconds: 25))
        #expect(d.evaluate(quiet, now: now.plus(seconds: 25)).isEmpty)
        // Switched back to Coder mode mid-command: a command that passed its delay meanwhile does
        // not raise a late opportunity; the next one does.
        let back = detectorSnapshot(.defaults, keyIdle: 1, still: 0, commands: [swift], at: now.plus(seconds: 40))
        #expect(d.evaluate(back, now: now.plus(seconds: 40)).isEmpty)
        let next = RunningCommand(shellPID: "4242", command: "make", startedAt: now.plus(minutes: 1))
        let later = detectorSnapshot(.defaults, keyIdle: 1, still: 0, commands: [next], at: now.plus(minutes: 1, seconds: 21))
        #expect(d.evaluate(later, now: now.plus(minutes: 1, seconds: 21)).map(\.commandName) == ["make"])
    }

    // MARK: Why not now?

    func line(_ reason: WaitReason) -> String {
        Copy.whyNotNow(reason, now: now, locale: Fixture.posix, timeZone: Fixture.utc)
    }

    @Test func whyNotNowNamesThePauseNeverAnAgent() {
        var snapshot = dueStretch(timer, input: InputSample(takenAt: now, secondsSinceKey: 1, secondsSinceAnyInput: 1))
        snapshot.sessions = [AgentSession(key: SessionKey(source: .claudeCode, sessionID: "s1"), state: .working,
                                          createdAt: now.plus(minutes: -10), lastEventAt: now.plus(minutes: -1))]
        let typing = WhyNotNow.explain(snapshot, held: nil, onBreak: false, now: now)
        #expect(line(typing) == "Waiting for a pause: you are typing")
        // Held by the typing guard.
        let held = pause()
        #expect(line(WhyNotNow.explain(snapshot, held: held, onBreak: false, now: now)) == "Holding the nudge: you are typing")
        // A mirrored display: nothing offers it until the mirroring ends.
        var mirrored = dueStretch(timer)
        mirrored.input.displayMirrored = true
        #expect(line(WhyNotNow.explain(mirrored, held: nil, onBreak: false, now: now)) == "Quiet while a display is mirrored")
        // Coder mode, the same moment, names the agent.
        snapshot.settings = .defaults
        #expect(line(WhyNotNow.explain(snapshot, held: nil, onBreak: false, now: now)) == "Waiting for your next prompt: Claude is working")
    }

    // MARK: Settings

    @Test func olderFilesKeepCoderMode() throws {
        // A settings file from before Coder mode belongs to someone whose breaks follow their agents.
        let old = try JSONFile<Settings>.decoder.decode(Settings.self, from: Data(#"{"version":1,"hasCompletedOnboarding":true}"#.utf8))
        #expect(old.coderMode)
        let off = try JSONFile<Settings>.decoder.decode(Settings.self, from: Data(#"{"version":1,"coderMode":false}"#.utf8))
        #expect(!off.coderMode)
        #expect(try !Fixture.jsonRoundTrip(timer).coderMode)
        #expect(SettingsChange(previous: .defaults, current: timer).changedKeys == ["coderMode"])
    }
}
