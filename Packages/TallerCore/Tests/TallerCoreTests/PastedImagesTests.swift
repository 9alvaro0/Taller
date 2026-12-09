import Foundation
import Testing
import TallerCore

@Suite struct PastedImagesTests {
    private func makeStore(maxAge: TimeInterval = 60) -> PastedImages {
        let dir = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString)
            .appendingPathComponent("imagenes")
        return PastedImages(directory: dir, maxAge: maxAge)
    }

    private func remove(_ store: PastedImages) {
        try? FileManager.default.removeItem(at: store.directory.deletingLastPathComponent())
    }

    @Test func guardaElPNGConNombreDeFechaYSoloLoLeeElUsuario() throws {
        let store = makeStore()
        defer { remove(store) }
        let url = try store.save(png: Data([1, 2, 3]))
        #expect(url.deletingLastPathComponent().standardizedFileURL == store.directory.standardizedFileURL)
        #expect(url.lastPathComponent.hasPrefix("imagen-"))
        #expect(url.pathExtension == "png")
        #expect(try Data(contentsOf: url) == Data([1, 2, 3]))
        let attrs = try FileManager.default.attributesOfItem(atPath: url.path)
        #expect((attrs[.posixPermissions] as? NSNumber)?.intValue == 0o600)
    }

    @Test func dosImagenesEnElMismoSegundoNoSePisan() throws {
        let store = makeStore()
        defer { remove(store) }
        let now = Date()
        let a = try store.save(png: Data([1]), now: now)
        let b = try store.save(png: Data([2]), now: now)
        let c = try store.save(png: Data([3]), now: now)
        #expect(a != b && b != c)
        #expect(b.lastPathComponent.hasSuffix("-2.png"))
        #expect(c.lastPathComponent.hasSuffix("-3.png"))
        #expect(try Data(contentsOf: a) == Data([1]))
    }

    @Test func alGuardarBorraLasCaducadasYNadaMas() throws {
        let store = makeStore(maxAge: 60)
        defer { remove(store) }
        let fm = FileManager.default
        let old = try store.save(png: Data([1]))
        let other = store.directory.appendingPathComponent("notas.txt")
        try Data([9]).write(to: other)
        let past = Date().addingTimeInterval(-3600)
        try fm.setAttributes([.modificationDate: past], ofItemAtPath: old.path)
        try fm.setAttributes([.modificationDate: past], ofItemAtPath: other.path)

        // En el mismo segundo la nueva puede reutilizar el nombre de la borrada: se mira el contenido.
        let fresh = try store.save(png: Data([2]))
        let pngs = try fm.contentsOfDirectory(atPath: store.directory.path).filter { $0.hasSuffix(".png") }
        #expect(pngs == [fresh.lastPathComponent])
        #expect(try Data(contentsOf: fresh) == Data([2]))
        #expect(fm.fileExists(atPath: other.path))
    }

    @Test func elTextoPegadoSoloEntrecomillaLasRutasQueLoNecesitan() {
        #expect(PastedImages.pasteText(paths: ["/tmp/imagen-1.png"]) == "/tmp/imagen-1.png ")
        #expect(PastedImages.pasteText(paths: ["/a b/c.png", "/d'e.png", "/x/$y", "/ñ.png"])
            == #"'/a b/c.png' '/d'\''e.png' '/x/$y' '/ñ.png' "#)
    }
}
