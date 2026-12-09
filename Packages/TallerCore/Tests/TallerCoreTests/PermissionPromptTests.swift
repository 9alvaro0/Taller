import Foundation
import Testing
@testable import TallerCore

@Suite struct PermissionPromptTests {
    let t0 = Date(timeIntervalSince1970: 1_000)

    @Test func elPermisoPoneLaSesionAEsperar() {
        let s = SessionStatus.working(since: t0, activity: "Bash · git push")
            .reduce(.permissionPrompt(message: "Claude needs your permission to use Bash"), now: t0)
        #expect(s == .waiting(message: "Claude needs your permission to use Bash"))
        #expect(SessionStatus.claudeExited.reduce(.permissionPrompt(message: "m"), now: t0) == .claudeExited)
    }

    @Test func tomaLaActividadDeLaHerramientaQueEstabaEnCurso() {
        let p = PendingPermission.from(previous: .working(since: t0, activity: "Bash · git push"), message: "m")
        #expect(p.activity == "Bash · git push")
        #expect(p.summary == "Bash · git push")
    }

    @Test func sinHerramientaEnCursoSeQuedaConElMensaje() {
        let thinking = PendingPermission.from(previous: .working(since: t0, activity: "Pensando"), message: "m")
        #expect(thinking.activity == nil)
        #expect(thinking.summary == "m")
        #expect(PendingPermission.from(previous: .idle(since: t0), message: "m").activity == nil)
    }

    @Test func lasTeclasSonIntroParaPermitirYEscParaDenegar() {
        #expect(PermissionAnswer.allow.keystrokes == "\r")
        #expect(PermissionAnswer.deny.keystrokes == "\u{1B}")
    }

    @Test func soloSeRespondeALaPeticionPendienteMientrasEspera() {
        let pending = PendingPermission(activity: nil, message: "m")
        let waiting = SessionStatus.waiting(message: "m")
        #expect(PermissionAnswer.canAnswer(requestID: pending.id, pending: pending, status: waiting))
        // Otra petición (un aviso antiguo), ya contestada o la sesión ya no espera.
        #expect(!PermissionAnswer.canAnswer(requestID: UUID(), pending: pending, status: waiting))
        #expect(!PermissionAnswer.canAnswer(requestID: pending.id, pending: nil, status: waiting))
        #expect(!PermissionAnswer.canAnswer(requestID: pending.id, pending: pending,
                                            status: .working(since: t0, activity: "Pensando")))
    }
}
