import Foundation
import Testing
@testable import TallerCore

@Suite struct SessionStatusTests {
    let t0 = Date(timeIntervalSince1970: 1_000)
    let now = Date(timeIntervalSince1970: 2_000)

    @Test func idlePromptStartsWorking() {
        let s = SessionStatus.idle(since: t0).reduce(.userPromptSubmit, now: now)
        #expect(s == .working(since: now, activity: "Pensando"))
    }

    @Test func workingPreToolKeepsSince() {
        let s = SessionStatus.working(since: t0, activity: "Pensando")
            .reduce(.preToolUse(tool: "Read", activity: "Leyendo A.swift"), now: now)
        #expect(s == .working(since: t0, activity: "Leyendo A.swift"))
    }

    @Test func workingNotificationWaits() {
        let s = SessionStatus.working(since: t0, activity: "x")
            .reduce(.notification(message: "permiso", isIdleReminder: false), now: now)
        #expect(s == .waiting(message: "permiso"))
    }

    @Test func idleReminderKeepsIdle() {
        let idle = SessionStatus.idle(since: t0)
        #expect(idle.reduce(.notification(message: "m", isIdleReminder: true), now: now) == idle)
    }

    @Test func waitingPostToolWorks() {
        let s = SessionStatus.waiting(message: "m").reduce(.postToolUse, now: now)
        #expect(s == .working(since: now, activity: "Pensando"))
    }

    @Test func latePostToolUseDoesNotChangeState() {
        let idle = SessionStatus.idle(since: t0)
        #expect(idle.reduce(.postToolUse, now: now) == idle)
        #expect(SessionStatus.notStarted.reduce(.postToolUse, now: now) == .notStarted)
        #expect(SessionStatus.claudeExited.reduce(.postToolUse, now: now) == .claudeExited)
    }

    @Test func waitingStopIdle() {
        #expect(SessionStatus.waiting(message: "m").reduce(.stop, now: now) == .idle(since: now))
    }

    @Test func processExitedFromAnyState() {
        let all: [SessionStatus] = [
            .notStarted, .idle(since: t0),
            .working(since: t0, activity: "x"),
            .waiting(message: "m"), .claudeExited,
        ]
        for s in all { #expect(s.reduce(.processExited, now: now) == .claudeExited) }
    }

    @Test func sessionStartFromIdleLikeStates() {
        let ev = HookEvent.sessionStart(claudeSessionID: "a")
        #expect(SessionStatus.notStarted.reduce(ev, now: now) == .idle(since: now))
        #expect(SessionStatus.idle(since: t0).reduce(ev, now: now) == .idle(since: now))
        #expect(SessionStatus.claudeExited.reduce(ev, now: now) == .idle(since: now))
    }

    @Test func sessionStartKeepsWorkingAndWaiting() {
        let ev = HookEvent.sessionStart(claudeSessionID: nil)
        let w = SessionStatus.working(since: t0, activity: "x")
        #expect(w.reduce(ev, now: now) == w)
        let wt = SessionStatus.waiting(message: "m")
        #expect(wt.reduce(ev, now: now) == wt)
    }

    @Test func keypressWhileWaitingStartsWorkingWithoutExpiry() {
        let s = SessionStatus.waiting(message: "m").keypress(now: now)
        #expect(s == .working(since: now, activity: "Pensando"))
    }

    @Test func keypressOutsideWaitingNoChange() {
        let idle = SessionStatus.idle(since: t0)
        #expect(idle.keypress(now: now) == idle)
    }

    @Test func realEventAfterKeypressKeepsSince() {
        let s = SessionStatus.waiting(message: "m").keypress(now: now)
        let later = now.addingTimeInterval(2)
        #expect(s.reduce(.preToolUse(tool: "Bash", activity: "Bash · ls"), now: later)
            == .working(since: now, activity: "Bash · ls"))
        #expect(s.reduce(.postToolUse, now: later) == .working(since: now, activity: "Pensando"))
    }

    @Test func stopAfterKeypressGoesIdle() {
        let s = SessionStatus.waiting(message: "m").keypress(now: now)
        #expect(s.reduce(.stop, now: now.addingTimeInterval(60)) == .idle(since: now.addingTimeInterval(60)))
    }

    @Test func stopFromWorkingGoesIdle() {
        let s = SessionStatus.working(since: t0, activity: "x").reduce(.stop, now: now)
        #expect(s == .idle(since: now))
    }

    @Test func compactarEnMitadDelTurnoConservaSinceYVuelveAPensar() {
        let compacting = SessionStatus.working(since: t0, activity: "x").reduce(.preCompact, now: now)
        #expect(compacting == .working(since: t0, activity: "Compactando"))
        #expect(compacting.reduce(.postCompact(manual: false), now: now) == .working(since: t0, activity: "Pensando"))
    }

    @Test func compactarAManoTerminaParada() {
        let compacting = SessionStatus.idle(since: t0).reduce(.preCompact, now: now)
        #expect(compacting == .working(since: now, activity: "Compactando"))
        #expect(compacting.reduce(.postCompact(manual: true), now: now) == .idle(since: now))
    }

    @Test func postCompactSinCompactarNoCambiaNada() {
        let idle = SessionStatus.idle(since: t0)
        #expect(idle.reduce(.postCompact(manual: true), now: now) == idle)
        #expect(SessionStatus.claudeExited.reduce(.preCompact, now: now) == .claudeExited)
    }

    @Test func stopFailurePideAtencion() {
        let s = SessionStatus.working(since: t0, activity: "x").reduce(.stopFailure(message: "límite"), now: now)
        #expect(s == .waiting(message: "límite"))
        #expect(SessionStatus.claudeExited.reduce(.stopFailure(message: "límite"), now: now) == .claudeExited)
    }
}
