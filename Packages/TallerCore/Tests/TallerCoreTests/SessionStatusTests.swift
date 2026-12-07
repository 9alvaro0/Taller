import Foundation
import Testing
@testable import TallerCore

@Suite struct SessionStatusTests {
    let t0 = Date(timeIntervalSince1970: 1_000)
    let now = Date(timeIntervalSince1970: 2_000)

    @Test func idlePromptStartsWorking() {
        let s = SessionStatus.idle(since: t0).reduce(.userPromptSubmit, now: now)
        #expect(s == .working(since: now, activity: "Pensando", provisionalUntil: nil))
    }

    @Test func workingPreToolKeepsSince() {
        let s = SessionStatus.working(since: t0, activity: "Pensando", provisionalUntil: nil)
            .reduce(.preToolUse(tool: "Read", activity: "Leyendo A.swift"), now: now)
        #expect(s == .working(since: t0, activity: "Leyendo A.swift", provisionalUntil: nil))
    }

    @Test func workingNotificationWaits() {
        let s = SessionStatus.working(since: t0, activity: "x", provisionalUntil: nil)
            .reduce(.notification(message: "permiso", isIdleReminder: false), now: now)
        #expect(s == .waiting(message: "permiso"))
    }

    @Test func idleReminderKeepsIdle() {
        let idle = SessionStatus.idle(since: t0)
        #expect(idle.reduce(.notification(message: "m", isIdleReminder: true), now: now) == idle)
    }

    @Test func waitingPostToolWorks() {
        let s = SessionStatus.waiting(message: "m").reduce(.postToolUse, now: now)
        #expect(s == .working(since: now, activity: "Pensando", provisionalUntil: nil))
    }

    @Test func waitingStopIdle() {
        #expect(SessionStatus.waiting(message: "m").reduce(.stop, now: now) == .idle(since: now))
    }

    @Test func processExitedFromAnyState() {
        let all: [SessionStatus] = [
            .notStarted, .idle(since: t0),
            .working(since: t0, activity: "x", provisionalUntil: nil),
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
        let w = SessionStatus.working(since: t0, activity: "x", provisionalUntil: nil)
        #expect(w.reduce(ev, now: now) == w)
        let wt = SessionStatus.waiting(message: "m")
        #expect(wt.reduce(ev, now: now) == wt)
    }

    @Test func keypressWhileWaitingIsProvisional() {
        let s = SessionStatus.waiting(message: "m").keypress(now: now)
        #expect(s == .working(since: now, activity: "Pensando", provisionalUntil: now.addingTimeInterval(5)))
    }

    @Test func keypressOutsideWaitingNoChange() {
        let idle = SessionStatus.idle(since: t0)
        #expect(idle.keypress(now: now) == idle)
    }

    @Test func tickExpiresProvisionalToIdle() {
        let s = SessionStatus.waiting(message: "m").keypress(now: now)
        #expect(s.tick(now: now.addingTimeInterval(6)) == .idle(since: now.addingTimeInterval(6)))
        #expect(s.tick(now: now.addingTimeInterval(3)) == s)
    }

    @Test func realEventClearsProvisional() {
        let s = SessionStatus.waiting(message: "m").keypress(now: now)
        let later = now.addingTimeInterval(2)
        let r = s.reduce(.preToolUse(tool: "Bash", activity: "Bash · ls"), now: later)
        #expect(r == .working(since: now, activity: "Bash · ls", provisionalUntil: nil))
        let r2 = s.reduce(.postToolUse, now: later)
        guard case .working(_, _, let p) = r2 else { Issue.record("no working"); return }
        #expect(p == nil)
    }

    @Test func stopFromWorkingGoesIdle() {
        let s = SessionStatus.working(since: t0, activity: "x", provisionalUntil: nil).reduce(.stop, now: now)
        #expect(s == .idle(since: now))
    }
}
