import Foundation
import Testing
@testable import TallerCore

@Suite struct FileOpenPolicyTests {
    private func action(_ name: String, kind: FileOpenPolicy.FileKind = .regular, executable: Bool = false,
                        types: Set<String> = []) -> FileOpenPolicy.Action {
        FileOpenPolicy.action(for: .init(name: name, kind: kind, isExecutable: executable, typeIdentifiers: types))
    }

    @Test(arguments: ["notas.txt", "README.md", "App.swift", "index.ts", "view.tsx", "main.js", "config.JSON",
                      "values.yaml", "Package.resolved", "estilo.css", "main.go", "lib.rs", "foto.png", "doc.pdf",
                      "Makefile", "Dockerfile", "LICENSE", ".gitignore", ".env", ".env.local", "Dockerfile.conf"])
    func textoYCodigoSeAbren(name: String) {
        #expect(action(name) == .open)
    }

    @Test(arguments: ["setup.command", "run.tool", "install.sh", "build.zsh", "script.bash", "tarea.py", "x.rb",
                      "x.pl", "x.php", "Demo.app", "auto.scpt", "auto.applescript", "flujo.workflow", "inst.pkg",
                      "imagen.dmg", "lib.jar", "perfil.terminal", "enlace.webloc", "sitio.inetloc", "pagina.html",
                      "dibujo.svg", "datos.zip", "raro.xyz", "atajo.shortcut"])
    func loQueSeEjecutaODesconocidoSeEnsenaEnFinder(name: String) {
        #expect(action(name) == .reveal)
    }

    @Test func sinExtensionSoloLosNombresConocidos() {
        #expect(action("makefile") == .open)
        #expect(action("instalar") == .reveal)
        #expect(action(".oculto") == .reveal)
        #expect(action("") == .reveal)
    }

    @Test func elPermisoDeEjecucionManda() {
        #expect(action("notas.txt", executable: true) == .reveal)
        #expect(action("App.swift", executable: true) == .reveal)
        #expect(action("Makefile", executable: true) == .reveal)
    }

    @Test func soloFicherosNormales() {
        #expect(action("notas.txt", kind: .symlink) == .reveal)
        #expect(action("carpeta.txt", kind: .directory) == .reveal)
        #expect(action("tubo.txt", kind: .other) == .reveal)
    }

    @Test func elTipoDelSistemaPuedeVetar() {
        #expect(action("notas.txt", types: ["public.plain-text", "public.text"]) == .open)
        // JavaScript es `public.executable` y `public.script` para el sistema, pero se abre en un editor.
        #expect(action("main.js", types: ["com.netscape.javascript-source", "public.script", "public.executable"])
                == .open)
        #expect(action("notas.txt", types: ["public.shell-script"]) == .reveal)
        #expect(action("notas.txt", types: ["public.data", "com.apple.bundle"]) == .reveal)
        #expect(action("notas.txt", types: ["public.unix-executable"]) == .reveal)
    }

    @Test func noCuelaUnaExtensionPermitidaEnMedio() {
        #expect(action("notas.txt.command") == .reveal)
        #expect(action("leer.md.app") == .reveal)
    }

    // MARK: Con ficheros de verdad

    private func tempDir() throws -> URL {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }

    @Test func inspeccionaElDisco() throws {
        let dir = try tempDir()
        defer { try? FileManager.default.removeItem(at: dir) }
        let fm = FileManager.default

        let text = dir.appendingPathComponent("notas.txt")
        try Data("hola\n".utf8).write(to: text)
        #expect(FileOpenPolicy.inspect(text).kind == .regular)
        #expect(!FileOpenPolicy.inspect(text).isExecutable)
        #expect(FileOpenPolicy.action(forFileAt: text) == .open)

        // El mismo texto con permiso de ejecución ya no se abre.
        let exec = dir.appendingPathComponent("ejecutable.txt")
        try Data("#!/bin/sh\n".utf8).write(to: exec)
        try fm.setAttributes([.posixPermissions: 0o755], ofItemAtPath: exec.path)
        #expect(FileOpenPolicy.inspect(exec).isExecutable)
        #expect(FileOpenPolicy.action(forFileAt: exec) == .reveal)

        let command = dir.appendingPathComponent("setup.command")
        try Data("echo hola\n".utf8).write(to: command)
        #expect(FileOpenPolicy.action(forFileAt: command) == .reveal)

        // Un enlace a un fichero de texto: no se sigue.
        let link = dir.appendingPathComponent("enlace.txt")
        try fm.createSymbolicLink(atPath: link.path, withDestinationPath: text.path)
        #expect(FileOpenPolicy.inspect(link).kind == .symlink)
        #expect(FileOpenPolicy.action(forFileAt: link) == .reveal)

        let bundle = dir.appendingPathComponent("Demo.app")
        try fm.createDirectory(at: bundle, withIntermediateDirectories: true)
        #expect(FileOpenPolicy.inspect(bundle).kind == .directory)
        #expect(FileOpenPolicy.action(forFileAt: bundle) == .reveal)

        let missing = dir.appendingPathComponent("no-existe.txt")
        #expect(FileOpenPolicy.inspect(missing).kind == .other)
        #expect(FileOpenPolicy.action(forFileAt: missing) == .reveal)
    }
}
