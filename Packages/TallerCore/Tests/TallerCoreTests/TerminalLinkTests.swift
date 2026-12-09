import Foundation
import Testing
@testable import TallerCore

@Suite struct TerminalLinkTests {
    private let base = "/repo"
    private let home = "/Users/ana"

    private func resolve(_ text: String, existing: Set<String>, bases: [String]? = nil) -> TerminalLink.Resolved? {
        TerminalLink.resolve(text, baseDirectories: bases ?? [base], homeDirectory: home) { existing.contains($0) }
    }

    // MARK: Qué es una ruta

    @Test(arguments: ["Sources/App.swift", "/etc/hosts", "~/notas.txt", "./a.txt", "../b/c.txt", "Makefile:12",
                      "main.swift:12:4", "docs/con espacios/a.md", "a/b.swift:3."])
    func lasRutasLocalesSeAceptan(text: String) {
        #expect(TerminalLink.isLocalPath(text))
        #expect(!TerminalLink.candidates(from: text).isEmpty)
    }

    @Test(arguments: ["", "https://example.com/a.swift:12", "http://localhost:3000", "file:///etc/hosts",
                      "mailto:ana@example.com", "tel:5551234", "ssh://host/ruta", "vscode://file/x:1", "foo:bar",
                      "C:\\Users\\ana\\a.txt", "C:/Users/ana/a.txt", "C:12", "src\\a.swift", "//servidor/recurso/a.txt",
                      "a\u{1B}[0m.txt", "a\nb.txt"])
    func loQueNoEsUnaRutaLocalSeRechaza(text: String) {
        #expect(!TerminalLink.isLocalPath(text))
        #expect(TerminalLink.candidates(from: text).isEmpty)
        #expect(resolve(text, existing: [text, "/repo/" + text]) == nil)
    }

    // MARK: Lecturas

    @Test func laLecturaLiteralVaPrimero() {
        #expect(TerminalLink.candidates(from: "src/a.swift:12:4") == [
            TerminalLink(path: "src/a.swift:12:4"),
            TerminalLink(path: "src/a.swift", line: 12, column: 4),
        ])
        #expect(TerminalLink.candidates(from: "src/a.swift") == [TerminalLink(path: "src/a.swift")])
    }

    @Test func lineaColumnaYRango() {
        #expect(resolve("src/a.swift:42", existing: ["/repo/src/a.swift"]) == .init(path: "/repo/src/a.swift", line: 42))
        #expect(resolve("src/a.swift:42:7", existing: ["/repo/src/a.swift"])
            == .init(path: "/repo/src/a.swift", line: 42, column: 7))
        #expect(resolve("src/a.swift:42-50", existing: ["/repo/src/a.swift"])
            == .init(path: "/repo/src/a.swift", line: 42))
        #expect(resolve("src/a.swift", existing: ["/repo/src/a.swift"]) == .init(path: "/repo/src/a.swift"))
    }

    @Test func unaPosicionNoValidaNoEsPosicion() {
        // Línea 0, columna 0 o un número que no cabe: el sufijo se queda en la ruta, que no existe.
        #expect(resolve("src/a.swift:0", existing: ["/repo/src/a.swift"]) == nil)
        #expect(resolve("src/a.swift:3:0", existing: ["/repo/src/a.swift"]) == nil)
        #expect(resolve("src/a.swift:12345678901234567890", existing: ["/repo/src/a.swift"]) == nil)
    }

    @Test func unFicheroQueSeLlamaComoUnaPosicionGana() {
        #expect(resolve("out/a:1", existing: ["/repo/out/a:1", "/repo/out/a"]) == .init(path: "/repo/out/a:1"))
    }

    @Test(arguments: ["src/a.swift:42.", "src/a.swift:42,", "src/a.swift:42:", "src/a.swift:42;", "src/a.swift:42?!",
                      "src/a.swift:42..."])
    func laPuntuacionFinalSeQuita(text: String) {
        #expect(resolve(text, existing: ["/repo/src/a.swift"]) == .init(path: "/repo/src/a.swift", line: 42))
    }

    @Test func lasRutasConEspacios() {
        #expect(resolve("docs/mis notas/a.md:3", existing: ["/repo/docs/mis notas/a.md"])
            == .init(path: "/repo/docs/mis notas/a.md", line: 3))
        // El enlace detectado arrastra parte de la frase: se recorta por los espacios.
        #expect(resolve("src/a.swift:9 y tests/b.swift.", existing: ["/repo/src/a.swift"])
            == .init(path: "/repo/src/a.swift", line: 9))
        // La lectura más larga que existe gana.
        #expect(resolve("docs/mis notas/a.md", existing: ["/repo/docs/mis", "/repo/docs/mis notas/a.md"])
            == .init(path: "/repo/docs/mis notas/a.md"))
    }

    @Test func elPrefijoDeUnDiffDeGit() {
        #expect(resolve("b/src/a.swift", existing: ["/repo/src/a.swift"]) == .init(path: "/repo/src/a.swift"))
        #expect(resolve("a/src/a.swift:4", existing: ["/repo/src/a.swift"]) == .init(path: "/repo/src/a.swift", line: 4))
        // Si existe una carpeta `b`, la ruta literal gana.
        #expect(resolve("b/src/a.swift", existing: ["/repo/b/src/a.swift", "/repo/src/a.swift"])
            == .init(path: "/repo/b/src/a.swift"))
    }

    // MARK: Resolver

    @Test func absolutasRelativasYConVirgulilla() {
        #expect(resolve("/etc/hosts:3", existing: ["/etc/hosts"]) == .init(path: "/etc/hosts", line: 3))
        #expect(resolve("~/notas.txt", existing: ["/Users/ana/notas.txt"]) == .init(path: "/Users/ana/notas.txt"))
        #expect(resolve("./src/../src/a.swift", existing: ["/repo/src/a.swift"]) == .init(path: "/repo/src/a.swift"))
        #expect(resolve("../otro/a.swift", existing: ["/otro/a.swift"]) == .init(path: "/otro/a.swift"))
        #expect(resolve("~otra/notas.txt", existing: ["/repo/~otra/notas.txt", "/Users/otra/notas.txt"]) == nil)
    }

    @Test func loQueNoExisteNoSeResuelve() {
        #expect(resolve("src/no-existe.swift:3", existing: []) == nil)
    }

    @Test func lasCarpetasBaseSePruebanEnOrden() {
        let bases = ["/repo/sub", "/repo"]
        #expect(resolve("src/a.swift", existing: ["/repo/src/a.swift"], bases: bases) == .init(path: "/repo/src/a.swift"))
        #expect(resolve("src/a.swift", existing: ["/repo/sub/src/a.swift", "/repo/src/a.swift"], bases: bases)
            == .init(path: "/repo/sub/src/a.swift"))
        #expect(resolve("src/a.swift", existing: ["/repo/src/a.swift"], bases: []) == nil)
        #expect(resolve("/etc/hosts", existing: ["/etc/hosts"], bases: []) == .init(path: "/etc/hosts"))
    }

    @Test func rutaAbsolutaNormalizada() {
        let link = TerminalLink(path: "a//b/./c/../d.txt")
        #expect(link.absolutePath(baseDirectory: "/repo/", homeDirectory: home) == "/repo/a/b/d.txt")
        #expect(link.absolutePath(baseDirectory: "relativa", homeDirectory: home) == nil)
        #expect(TerminalLink(path: "~").absolutePath(baseDirectory: base, homeDirectory: home) == home)
        #expect(TerminalLink(path: "../../..").absolutePath(baseDirectory: base, homeDirectory: home) == "/")
    }

    // MARK: Carpeta de la shell

    @Test func carpetaDeLaShell() {
        func directory(_ value: String?) -> TerminalLink.ShellDirectory {
            TerminalLink.shellDirectory(reported: value, hostName: "Mac-de-Ana.local")
        }
        #expect(directory(nil) == .unknown)
        #expect(directory("") == .unknown)
        #expect(directory("no es una ruta") == .unknown)
        #expect(directory("https://example.com/repo") == .unknown)
        #expect(directory("/repo/sub") == .local("/repo/sub"))
        #expect(directory("file:///repo/sub") == .local("/repo/sub"))
        #expect(directory("file://localhost/repo/sub") == .local("/repo/sub"))
        #expect(directory("file://mac-de-ana/repo/sub") == .local("/repo/sub"))
        #expect(directory("file://Mac-de-Ana.local/repo/mis%20notas") == .local("/repo/mis notas"))
        #expect(directory("file://servidor/home/ana") == .remote)
    }
}
