import Foundation
import Testing
@testable import TallerCore

@Suite struct SessionLayoutTests {
    let a = UUID(), b = UUID(), c = UUID(), d = UUID()
    var order: [UUID] { [a, b, c, d] }
    let now = Date(timeIntervalSince1970: 1_000)

    // MARK: secondary

    @Test func secundariaEsLaPrimeraEsperandoDistintaDeLaSeleccionada() {
        #expect(SessionLayout.secondary(order: order, selected: b, waiting: [b, d, c]) == c)
    }

    @Test func secundariaSinEsperandoEsLaSiguienteEnOrden() {
        #expect(SessionLayout.secondary(order: order, selected: b, waiting: []) == c)
    }

    @Test func secundariaDaLaVueltaAlFinal() {
        #expect(SessionLayout.secondary(order: order, selected: d, waiting: []) == a)
    }

    @Test func secundariaIgnoraQueLaSeleccionadaEspere() {
        #expect(SessionLayout.secondary(order: order, selected: a, waiting: [a]) == b)
    }

    @Test func secundariaNilConUnaSolaSesion() {
        #expect(SessionLayout.secondary(order: [a], selected: a, waiting: [a]) == nil)
        #expect(SessionLayout.secondary(order: [], selected: nil, waiting: []) == nil)
    }

    @Test func secundariaSinSeleccionEsLaPrimera() {
        #expect(SessionLayout.secondary(order: order, selected: nil, waiting: []) == a)
    }

    // MARK: secondaryAfterSelecting

    @Test func seleccionarOtraConservaLaSecundaria() {
        let s = SessionLayout.secondaryAfterSelecting(
            c, previousSelected: a, currentSecondary: b, order: order, waiting: [])
        #expect(s == b)
    }

    @Test func seleccionarLaSecundariaIntercambiaPaneles() {
        let s = SessionLayout.secondaryAfterSelecting(
            b, previousSelected: a, currentSecondary: b, order: order, waiting: [d])
        #expect(s == a)
    }

    @Test func seleccionarLaSecundariaSinAnteriorEligeOtra() {
        let s = SessionLayout.secondaryAfterSelecting(
            b, previousSelected: nil, currentSecondary: b, order: order, waiting: [d])
        #expect(s == d)
    }

    @Test func anteriorYaQuitadaEligeOtra() {
        let s = SessionLayout.secondaryAfterSelecting(
            b, previousSelected: UUID(), currentSecondary: b, order: order, waiting: [])
        #expect(s == c)
    }

    // MARK: selectionAfterRemoving

    @Test func quitarOtraNoCambiaLaSeleccion() {
        #expect(SessionLayout.selectionAfterRemoving(c, from: order, selected: a) == a)
    }

    @Test func quitarLaSeleccionadaPasaALaSiguiente() {
        #expect(SessionLayout.selectionAfterRemoving(b, from: order, selected: b) == c)
    }

    @Test func quitarLaUltimaSeleccionadaPasaALaAnterior() {
        #expect(SessionLayout.selectionAfterRemoving(d, from: order, selected: d) == c)
    }

    @Test func quitarLaUnicaDejaSinSeleccion() {
        #expect(SessionLayout.selectionAfterRemoving(a, from: [a], selected: a) == nil)
    }

    // MARK: partition

    @Test func particionSoloEsperandoVaAAtencionYConservaOrden() {
        let statuses: [(UUID, SessionStatus)] = [
            (a, .idle(since: now)),
            (b, .waiting(message: "permiso")),
            (c, .working(since: now, activity: "Pensando", provisionalUntil: nil)),
            (d, .waiting(message: "pregunta")),
        ]
        let (attention, others) = SessionLayout.partition(statuses) { $0.1 }
        #expect(attention.map(\.0) == [b, d])
        #expect(others.map(\.0) == [a, c])
    }

    // MARK: closeNeedsConfirmation

    @Test func cerrarPideConfirmacionSoloTrabajando() {
        #expect(SessionLayout.closeNeedsConfirmation(.working(since: now, activity: "x", provisionalUntil: nil)))
        #expect(!SessionLayout.closeNeedsConfirmation(.idle(since: now)))
        #expect(!SessionLayout.closeNeedsConfirmation(.waiting(message: "m")))
        #expect(!SessionLayout.closeNeedsConfirmation(.notStarted))
        #expect(!SessionLayout.closeNeedsConfirmation(.claudeExited))
    }

    // MARK: statusAfterLaunch / launchesClaude

    @Test func estadoTrasLanzar() {
        #expect(SessionLayout.statusAfterLaunch(launchesClaude: true, now: now) == .idle(since: now))
        #expect(SessionLayout.statusAfterLaunch(launchesClaude: false, now: now) == .claudeExited)
    }

    @Test func launchesClaudeSegunModoYRegistro() {
        let off = SessionRecord(path: "/r", claudeWasRunning: false)
        let on = SessionRecord(path: "/r", claudeWasRunning: true)
        #expect(LaunchCommand.launchesClaude(record: off, mode: .fresh))
        #expect(!LaunchCommand.launchesClaude(record: off, mode: .restore))
        #expect(LaunchCommand.launchesClaude(record: on, mode: .restore))
    }

    // MARK: SessionEnd

    @Test func sessionEndCierraClaude() {
        let event = HookEvent.parse(event: "SessionEnd", payload: Data(#"{"reason":"other"}"#.utf8))
        #expect(event == .processExited)
        let s = SessionStatus.working(since: now, activity: "x", provisionalUntil: nil).reduce(event!, now: now)
        #expect(s == .claudeExited)
    }
}
