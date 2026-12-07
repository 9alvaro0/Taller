import Foundation
import Testing
@testable import TallerCore

@Suite struct SessionTextTests {
    private let now = Date(timeIntervalSinceReferenceDate: 1_000_000)

    @Test func esperaMuestraDesdeCuandoAPartirDelPrimerMinuto() {
        let waiting = SessionStatus.waiting(message: "Necesita permiso")
        #expect(SessionText.activity(waiting, now: now) == "Necesita permiso")
        #expect(SessionText.activity(waiting, now: now, waitingSince: now.addingTimeInterval(-59)) == "Necesita permiso")
        #expect(SessionText.activity(waiting, now: now, waitingSince: now.addingTimeInterval(-240)) == "Necesita permiso · hace 4 min")
        #expect(SessionText.activity(.waiting(message: ""), now: now, waitingSince: now.addingTimeInterval(-60)) == "Esperando · hace 1 min")
        // Fuera de la espera, `waitingSince` no cambia nada.
        #expect(SessionText.activity(.notStarted, now: now, waitingSince: now.addingTimeInterval(-600)) == "Sin abrir")
    }

    @Test func notStartedYCerrado() {
        #expect(SessionText.activity(.notStarted, now: now) == "Sin abrir")
        #expect(SessionText.activity(.claudeExited, now: now) == "Claude Code cerrado")
    }

    @Test func idleListaMenosDeUnMinuto() {
        #expect(SessionText.activity(.idle(since: now), now: now) == "Lista")
        #expect(SessionText.activity(.idle(since: now.addingTimeInterval(-59)), now: now) == "Lista")
        // Reloj hacia atrás: no da minutos negativos.
        #expect(SessionText.activity(.idle(since: now.addingTimeInterval(30)), now: now) == "Lista")
    }

    @Test func idleTerminoHaceNMin() {
        #expect(SessionText.activity(.idle(since: now.addingTimeInterval(-60)), now: now) == "Terminó hace 1 min")
        #expect(SessionText.activity(.idle(since: now.addingTimeInterval(-12 * 60 - 30)), now: now) == "Terminó hace 12 min")
    }

    @Test func workingConTiempo() {
        let s = SessionStatus.working(since: now.addingTimeInterval(-84), activity: "Bash · xcodebuild")
        #expect(SessionText.activity(s, now: now) == "Bash · xcodebuild · 1:24")
        let t = SessionStatus.working(since: now.addingTimeInterval(-5), activity: "Pensando")
        #expect(SessionText.activity(t, now: now) == "Pensando · 0:05")
    }

    @Test func elapsedSinLimiteDeMinutos() {
        #expect(SessionText.elapsed(from: now.addingTimeInterval(-3725), to: now) == "62:05")
        #expect(SessionText.elapsed(from: now.addingTimeInterval(10), to: now) == "0:00")
    }

    @Test func waitingMuestraElMensaje() {
        #expect(SessionText.activity(.waiting(message: "Claude needs your permission to use Bash"), now: now)
            == "Claude needs your permission to use Bash")
    }

    @Test func etiquetasDeEstado() {
        #expect(SessionText.stateLabel(.notStarted) == "Sin abrir")
        #expect(SessionText.stateLabel(.idle(since: now)) == "Listo")
        #expect(SessionText.stateLabel(.working(since: now, activity: "x")) == "Trabajando")
        #expect(SessionText.stateLabel(.waiting(message: "x")) == "Esperando tu respuesta")
        #expect(SessionText.stateLabel(.claudeExited) == "Claude Code cerrado")
    }

    @Test func resumenDelDiff() {
        #expect(SessionText.diffSummary(added: 65, deleted: 9, files: 3) == "+65 −9 · 3 ficheros")
        #expect(SessionText.diffSummary(added: 1, deleted: 1, files: 1) == "+1 −1 · 1 fichero")
    }

    @Test func accionDeDividirSegunEstado() {
        #expect(SessionText.splitActionTitle(isSplit: false, sessionCount: 0) == nil)
        #expect(SessionText.splitActionTitle(isSplit: false, sessionCount: 1) == nil)
        #expect(SessionText.splitActionTitle(isSplit: false, sessionCount: 2) == "Dividir pantalla")
        #expect(SessionText.splitActionTitle(isSplit: true, sessionCount: 2) == "Quitar pantalla dividida")
    }

    @Test func ayudaDelBotonDeDividir() {
        #expect(SessionText.splitButtonHelp(isSplit: false, sessionCount: 1) == "Abre otra sesión para dividir la pantalla")
        #expect(SessionText.splitButtonHelp(isSplit: false, sessionCount: 3) == "Dividir pantalla ⌘D")
        #expect(SessionText.splitButtonHelp(isSplit: true, sessionCount: 2) == "Quitar pantalla dividida ⌘D")
    }
}

@Suite struct PaletteSearchTests {
    @Test func vaciaCoincideConTodo() {
        #expect(PaletteSearch.matches("", fields: ["ACME2"]))
        #expect(PaletteSearch.matches("   ", fields: []))
    }

    @Test func sinMayusculasNiAcentos() {
        #expect(PaletteSearch.matches("acme", fields: ["ACME2", "develop"]))
        #expect(PaletteSearch.matches("SESION", fields: ["Nueva sesión en otro repo…"]))
        #expect(PaletteSearch.matches("dividir", fields: ["Dividir pantalla"]))
    }

    @Test func todasLasPalabrasEnAlgunCampo() {
        let fields = ["bandeja-front-ios", "develop", "Esperando tu respuesta"]
        #expect(PaletteSearch.matches("bienv develop", fields: fields))
        #expect(PaletteSearch.matches("front esperando", fields: fields))
        #expect(!PaletteSearch.matches("bienv main", fields: fields))
        #expect(!PaletteSearch.matches("tiendas", fields: fields))
    }

    @Test func navegacionAcotada() {
        #expect(PaletteSearch.step(from: nil, by: 1, count: 3) == 0)
        #expect(PaletteSearch.step(from: nil, by: -1, count: 3) == 2)
        #expect(PaletteSearch.step(from: 0, by: 1, count: 3) == 1)
        #expect(PaletteSearch.step(from: 2, by: 1, count: 3) == 2)
        #expect(PaletteSearch.step(from: 0, by: -1, count: 3) == 0)
        #expect(PaletteSearch.step(from: 5, by: 0, count: 3) == 2)
        #expect(PaletteSearch.step(from: 1, by: 1, count: 0) == nil)
    }
}

@Suite struct XcodeProjectTests {
    @Test func prefiereWorkspace() {
        #expect(XcodeProject.pick(from: ["README.md", "App.xcodeproj", "App.xcworkspace"]) == "App.xcworkspace")
    }

    @Test func siNoHayWorkspaceUsaProyecto() {
        #expect(XcodeProject.pick(from: ["Package.swift", "B.xcodeproj", "A.xcodeproj"]) == "A.xcodeproj")
    }

    @Test func ningunoDevuelveNil() {
        #expect(XcodeProject.pick(from: ["Package.swift", "Sources"]) == nil)
        #expect(XcodeProject.pick(from: []) == nil)
    }

    @Test func buscaSoloEnLaRaiz() throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: dir) }
        try FileManager.default.createDirectory(at: dir.appendingPathComponent("sub/Hondo.xcworkspace"), withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: dir.appendingPathComponent("Raiz.xcodeproj"), withIntermediateDirectories: true)
        #expect(XcodeProject.find(in: dir)?.lastPathComponent == "Raiz.xcodeproj")
        #expect(XcodeProject.find(in: dir.appendingPathComponent("no-existe")) == nil)
    }
}
