import Foundation
import Testing
@testable import TallerCore

@Suite struct SessionLayoutTests {
    let a = UUID(), b = UUID(), c = UUID(), d = UUID()
    var order: [UUID] { [a, b, c, d] }
    let now = Date(timeIntervalSince1970: 1_000)

    // MARK: nextWaiting

    @Test func siguienteEsperandoDaLaVueltaYNoDevuelveLaActual() {
        #expect(SessionLayout.nextWaiting(after: b, order: order, waiting: [a, d]) == d)
        #expect(SessionLayout.nextWaiting(after: d, order: order, waiting: [a, d]) == a)
        #expect(SessionLayout.nextWaiting(after: a, order: order, waiting: [a]) == nil)
        #expect(SessionLayout.nextWaiting(after: a, order: order, waiting: []) == nil)
    }

    @Test func siguienteEsperandoSinActualEmpiezaPorElPrincipio() {
        #expect(SessionLayout.nextWaiting(after: nil, order: order, waiting: [c, d]) == c)
        #expect(SessionLayout.nextWaiting(after: UUID(), order: order, waiting: [c]) == c)
        #expect(SessionLayout.nextWaiting(after: nil, order: [], waiting: [a]) == nil)
    }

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
            (c, .working(since: now, activity: "Pensando")),
            (d, .waiting(message: "pregunta")),
        ]
        let (attention, others) = SessionLayout.partition(statuses) { $0.1 }
        #expect(attention.map(\.0) == [b, d])
        #expect(others.map(\.0) == [a, c])
    }

    // MARK: closeNeedsConfirmation

    @Test func cerrarPideConfirmacionSoloTrabajando() {
        #expect(SessionLayout.closeNeedsConfirmation(.working(since: now, activity: "x")))
        #expect(!SessionLayout.closeNeedsConfirmation(.idle(since: now)))
        #expect(!SessionLayout.closeNeedsConfirmation(.waiting(message: "m")))
        #expect(!SessionLayout.closeNeedsConfirmation(.notStarted))
        #expect(!SessionLayout.closeNeedsConfirmation(.claudeExited))
    }

    // MARK: moveOffsets (arrastrar en la barra lateral)

    /// Registro con `n` sesiones; aplica el movimiento calculado y devuelve el orden nuevo
    /// como índices del orden original.
    private func reorder(_ n: Int, moving: Int, onto: Int) throws -> [Int] {
        var reg = SessionRegistry()
        let ids = (0..<n).map { reg.add(path: "/tmp/mv-\($0)").record.id }
        let m = try #require(SessionLayout.moveOffsets(moving: ids[moving], onto: ids[onto], order: ids))
        reg.move(fromOffsets: m.fromOffsets, toOffset: m.toOffset)
        return reg.records.map { r in ids.firstIndex(of: r.id)! }
    }

    @Test func arrastrarHaciaArribaQuedaEnElSitioDelDestino() throws {
        #expect(try reorder(4, moving: 3, onto: 1) == [0, 3, 1, 2])
    }

    @Test func arrastrarHaciaAbajoQuedaEnElSitioDelDestino() throws {
        #expect(try reorder(4, moving: 0, onto: 2) == [1, 2, 0, 3])
    }

    @Test func arrastrarAlUltimoLoDejaAlFinal() throws {
        #expect(try reorder(3, moving: 0, onto: 2) == [1, 2, 0])
        #expect(try reorder(3, moving: 2, onto: 0) == [2, 0, 1])
    }

    @Test func arrastrarSobreSiMismaODesconocidaNoHaceNada() {
        let ids = (0..<3).map { _ in UUID() }
        #expect(SessionLayout.moveOffsets(moving: ids[1], onto: ids[1], order: ids) == nil)
        #expect(SessionLayout.moveOffsets(moving: UUID(), onto: ids[1], order: ids) == nil)
        #expect(SessionLayout.moveOffsets(moving: ids[1], onto: UUID(), order: ids) == nil)
    }

    // MARK: closeCommand (⌘W)

    @Test func cmdWCierraSesionSoloSiLaVentanaPrincipalEsLaClave() {
        #expect(SessionLayout.closeCommand(mainVisible: true, keyIsMain: true, hasKeyWindow: true) == .closeSession)
    }

    @Test func cmdWCierraOtraVentanaClave() {
        // Ajustes delante con la principal visible o cerrada.
        #expect(SessionLayout.closeCommand(mainVisible: true, keyIsMain: false, hasKeyWindow: true) == .closeKeyWindow)
        #expect(SessionLayout.closeCommand(mainVisible: false, keyIsMain: false, hasKeyWindow: true) == .closeKeyWindow)
    }

    @Test func cmdWNoHaceNadaSinVentanaOConLaPrincipalOculta() {
        #expect(SessionLayout.closeCommand(mainVisible: false, keyIsMain: false, hasKeyWindow: false) == .nothing)
        #expect(SessionLayout.closeCommand(mainVisible: true, keyIsMain: false, hasKeyWindow: false) == .nothing)
        // Clave pero no visible (minimizada o cerrando): nunca se cierra una sesión.
        #expect(SessionLayout.closeCommand(mainVisible: false, keyIsMain: true, hasKeyWindow: true) == .nothing)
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
        let s = SessionStatus.working(since: now, activity: "x").reduce(event!, now: now)
        #expect(s == .claudeExited)
    }
}
