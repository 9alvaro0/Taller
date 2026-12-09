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

    let bash = "Claude needs your permission to use Bash"

    private func pending(
        _ message: String, last: (String, String)? = ("Bash", "Bash · git push"),
        inFlight: Int = 1, answered: Bool = false
    ) -> PendingPermission? {
        PendingPermission.from(message: message, lastTool: last.map { (tool: $0.0, activity: $0.1) },
                               toolsInFlight: inFlight, answeredSinceToolStart: answered)
    }

    @Test func conUnaSolaHerramientaQueCoincideEnseñaSuActividad() {
        let p = pending(bash)
        #expect(p?.activity == "Bash · git push")
        #expect(p?.summary == "Bash · git push")
        // Sin nombre en el aviso (otro texto) también vale si solo hay una en curso.
        #expect(pending("needs your permission")?.activity == "Bash · git push")
    }

    @Test func siHayDudaSobreQueHerramientaEsSoloEnseñaElMensaje() {
        // Varias en paralelo: la última podría no ser la que pide permiso.
        #expect(pending(bash, inFlight: 2)?.activity == nil)
        #expect(pending(bash, inFlight: 2)?.summary == bash)
        // El aviso nombra otra herramienta.
        #expect(pending(bash, last: ("Edit", "Editando A.swift"))?.activity == nil)
        // No se sabe cuál es.
        #expect(pending(bash, last: nil)?.activity == nil)
    }

    @Test func siYaSeContestoEnLaTerminalNoHayBotones() {
        #expect(pending(bash, answered: true) == nil)
    }

    @Test func elPlanYLasPreguntasSeContestanEnLaTerminal() {
        #expect(pending("Claude needs your permission to use ExitPlanMode", last: nil) == nil)
        #expect(pending(bash, last: ("AskUserQuestion", "AskUserQuestion")) == nil)
    }

    @Test func leeElNombreDeLaHerramientaDelAviso() {
        #expect(PendingPermission.toolName(in: bash) == "Bash")
        #expect(PendingPermission.toolName(in: "Claude needs your permission to use mcp__gh__create_pr.") == "mcp__gh__create_pr")
        #expect(PendingPermission.toolName(in: "otra cosa") == nil)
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
