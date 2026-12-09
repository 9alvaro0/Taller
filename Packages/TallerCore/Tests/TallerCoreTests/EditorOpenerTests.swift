import Foundation
import Testing
@testable import TallerCore

@Suite struct EditorOpenerTests {
    private func plan(id: String? = nil, schemes: Set<String> = [], path: String = "/repo/src/a.swift",
                      line: Int? = 42, column: Int? = nil) -> EditorOpener.Plan? {
        EditorOpener.plan(for: .init(bundleIdentifier: id, urlSchemes: schemes), path: path, line: line, column: column)
    }

    private func url(_ plan: EditorOpener.Plan?) -> String? {
        if case .url(let url) = plan { return url.absoluteString }
        return nil
    }

    @Test(arguments: ["vscode", "vscode-insiders", "vscodium", "vscodium-insiders", "cursor", "zed"])
    func losEditoresConEsquemaFile(scheme: String) {
        #expect(url(plan(schemes: [scheme])) == "\(scheme)://file/repo/src/a.swift:42")
        #expect(url(plan(schemes: [scheme], column: 7)) == "\(scheme)://file/repo/src/a.swift:42:7")
    }

    @Test func laRutaVaCodificada() {
        let plan = plan(schemes: ["vscode"], path: "/repo/mis notas/año #1?.md", column: 3)
        #expect(url(plan) == "vscode://file/repo/mis%20notas/a%C3%B1o%20%231%3F.md:42:3")
        // Quien la recibe recupera la ruta tal cual.
        guard case .url(let url) = plan else { Issue.record("sin URL"); return }
        #expect(url.host == "file")
        #expect(url.path == "/repo/mis notas/año #1?.md:42:3")
    }

    @Test func elEsquemaSeComparaSinMayusculas() {
        #expect(url(plan(schemes: ["VSCode"])) == "vscode://file/repo/src/a.swift:42")
    }

    @Test func jetBrainsSinColumna() {
        #expect(url(plan(id: "com.google.android.studio", schemes: ["idea"], column: 7))
            == "idea://open?file=/repo/src/a.swift&line=42")
        #expect(url(plan(schemes: ["idea"], path: "/repo/a b/c&d=e+f.kt"))
            == "idea://open?file=/repo/a%20b/c%26d%3De%2Bf.kt&line=42")
    }

    @Test func xcodeConXed() {
        #expect(plan(id: "com.apple.dt.Xcode", schemes: ["xcode"], column: 7)
            == .tool(executable: "/usr/bin/xed", arguments: ["--line", "42", "/repo/src/a.swift"]))
    }

    @Test func sinLineaOSinMecanismoNoHayPlan() {
        #expect(plan(schemes: ["vscode"], line: nil) == nil)
        #expect(plan(schemes: ["vscode"], line: 0) == nil)
        #expect(plan(id: "com.apple.dt.Xcode", line: nil) == nil)
        #expect(plan(id: "com.apple.TextEdit") == nil)
        #expect(plan(id: nil, schemes: ["windsurf", "subl"]) == nil)
        #expect(plan(schemes: ["vscode"], path: "src/a.swift") == nil)
    }

    @Test func unaColumnaNoValidaSeDescarta() {
        #expect(url(plan(schemes: ["zed"], column: 0)) == "zed://file/repo/src/a.swift:42")
    }
}
