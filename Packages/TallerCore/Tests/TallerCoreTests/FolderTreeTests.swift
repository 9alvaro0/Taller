import Foundation
import Testing
@testable import TallerCore

@Suite("FolderTree")
struct FolderTreeTests {
    private func makeDir() throws -> URL {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }

    private func makeTree(_ root: URL, _ folders: [String]) throws {
        for folder in folders {
            try FileManager.default.createDirectory(at: root.appendingPathComponent(folder), withIntermediateDirectories: true)
        }
    }

    private func folder(_ path: String, git: Bool = false) -> ProjectFolder {
        ProjectFolder(name: (path as NSString).lastPathComponent, path: path, isGitRepo: git)
    }

    // MARK: Árbol

    /// Empresa (desplegada) › iOS (desplegada) › App (repo) y Web (plegada); Suelto es un repo.
    private var sample: (roots: [ProjectFolder], children: [String: [ProjectFolder]]) {
        (
            [folder("/r/Empresa"), folder("/r/Suelto", git: true)],
            [
                "/r/Empresa": [folder("/r/Empresa/iOS"), folder("/r/Empresa/Web")],
                "/r/Empresa/iOS": [folder("/r/Empresa/iOS/App", git: true)],
            ]
        )
    }

    private func sampleRows(expanded: Set<String>) -> [FolderTreeRow] {
        FolderTree.rows(roots: sample.roots, children: sample.children, expanded: expanded)
    }

    @Test("Un repo reciente no se repite en el árbol; una carpeta que no es repo se queda aunque sea reciente")
    func raicesFrenteARecientes() {
        let listed = [folder("/r/Empresa"), folder("/r/Personal"), folder("/r/Suelto", git: true), folder("/r/Otro", git: true)]
        let roots = FolderTree.roots(listed, recentKeys: ["/r/Empresa", "/r/Suelto"], key: { $0 })
        #expect(roots.map(\.name) == ["Empresa", "Personal", "Otro"])
        // Con todo el primer nivel en recientes, las carpetas siguen pudiéndose desplegar.
        let all = FolderTree.roots(listed, recentKeys: Set(listed.map(\.path)), key: { $0 })
        #expect(all.map(\.name) == ["Empresa", "Personal"])
        #expect(FolderTree.rows(roots: all, children: [:], expanded: []).allSatisfy { $0.isExpandable })
        #expect(FolderTree.roots(listed, recentKeys: [], key: { $0 }) == listed)
    }

    @Test("La clave por defecto iguala la ruta con barra final a la del reciente")
    func raicesConClaveDeCarpeta() throws {
        let root = try makeDir()
        defer { try? FileManager.default.removeItem(at: root) }
        try makeTree(root, ["grupo", "repo/.git"])
        let recentKeys = Set(["grupo/", "repo/"].map { ProjectFolders.folderKey(root.appendingPathComponent($0).path + "/") })
        #expect(FolderTree.roots(ProjectFolders.list(in: root), recentKeys: recentKeys).map(\.name) == ["grupo"])
    }

    @Test("Sin nada desplegado sale el primer nivel, y solo las que no son repo se pueden desplegar")
    func primerNivel() {
        let rows = sampleRows(expanded: [])
        #expect(rows.map(\.folder.name) == ["Empresa", "Suelto"])
        #expect(rows.map(\.depth) == [0, 0])
        #expect(rows.map(\.isExpandable) == [true, false])
        #expect(rows.map(\.isExpanded) == [false, false])
    }

    @Test("Las hijas salen justo debajo de su carpeta, con un nivel más")
    func desplegadas() {
        let rows = sampleRows(expanded: ["/r/Empresa", "/r/Empresa/iOS"])
        #expect(rows.map(\.folder.name) == ["Empresa", "iOS", "App", "Web", "Suelto"])
        #expect(rows.map(\.depth) == [0, 1, 2, 1, 0])
        #expect(rows.map(\.isExpanded) == [true, true, false, false, false])
    }

    @Test("Plegar una carpeta oculta a sus descendientes aunque sigan marcadas como desplegadas")
    func plegarOcultaDescendientes() {
        let rows = sampleRows(expanded: ["/r/Empresa/iOS"])
        #expect(rows.map(\.folder.name) == ["Empresa", "Suelto"])
    }

    @Test("Una carpeta marcada pero sin hijas cargadas sale plegada; una que se sabe vacía no se despliega")
    func cargandoYVacia() {
        let roots = [folder("/r/Cargando"), folder("/r/Vacia")]
        let rows = FolderTree.rows(roots: roots, children: ["/r/Vacia": []], expanded: ["/r/Cargando", "/r/Vacia"])
        #expect(rows.map(\.folder.name) == ["Cargando", "Vacia"])
        #expect(rows.map(\.isExpanded) == [false, false])
        #expect(rows.map(\.isExpandable) == [true, false])
    }

    @Test("Un repo no se despliega aunque esté marcado y tenga hijas")
    func repoNoSeDespliega() {
        let roots = [folder("/r/Repo", git: true)]
        let rows = FolderTree.rows(roots: roots, children: ["/r/Repo": [folder("/r/Repo/Sources")]], expanded: ["/r/Repo"])
        #expect(rows.map(\.folder.name) == ["Repo"])
        #expect(!FolderTree.canExpand(roots[0]))
    }

    @Test("El límite de niveles corta una cadena que se contiene a sí misma")
    func limiteDeNiveles() {
        // Como un symlink que apunta hacia arriba: cada nivel vuelve a tener una carpeta `a`.
        var children: [String: [ProjectFolder]] = [:]
        var expanded: Set<String> = []
        var path = "/r/a"
        for _ in 0..<20 {
            children[path] = [folder(path + "/a")]
            expanded.insert(path)
            path += "/a"
        }
        let rows = FolderTree.rows(roots: [folder("/r/a")], children: children, expanded: expanded, maxDepth: 3)
        #expect(rows.map(\.depth) == [0, 1, 2, 3])
        #expect(rows.last?.isExpandable == false)
    }

    @Test("→ despliega; sobre una desplegada baja a la primera hija; sobre un repo no hace nada")
    func flechaDerecha() {
        let collapsed = sampleRows(expanded: [])
        #expect(FolderTree.right(at: 0, in: collapsed) == .expand("/r/Empresa"))
        #expect(FolderTree.right(at: 1, in: collapsed) == .nothing)
        let open = sampleRows(expanded: ["/r/Empresa"])
        #expect(FolderTree.right(at: 0, in: open) == .highlight("/r/Empresa/iOS"))
        #expect(FolderTree.right(at: nil, in: open) == .nothing)
        #expect(FolderTree.right(at: 99, in: open) == .nothing)
    }

    @Test("← pliega; sobre una hija sube a su carpeta; en el primer nivel plegado no hace nada")
    func flechaIzquierda() {
        let rows = sampleRows(expanded: ["/r/Empresa", "/r/Empresa/iOS"])
        // Empresa, iOS, App, Web, Suelto
        #expect(FolderTree.left(at: 0, in: rows) == .collapse("/r/Empresa"))
        #expect(FolderTree.left(at: 1, in: rows) == .collapse("/r/Empresa/iOS"))
        #expect(FolderTree.left(at: 2, in: rows) == .highlight("/r/Empresa/iOS"))
        #expect(FolderTree.left(at: 3, in: rows) == .highlight("/r/Empresa"))
        #expect(FolderTree.left(at: 4, in: rows) == .nothing)
        #expect(FolderTree.left(at: nil, in: rows) == .nothing)
    }

    // MARK: Búsqueda de repositorios

    @Test("Encuentra repos a varios niveles con la ruta relativa de su carpeta, en orden")
    func reposConRutaRelativa() throws {
        let root = try makeDir()
        defer { try? FileManager.default.removeItem(at: root) }
        try makeTree(root, [
            "Empresa/iOS/Apps/tienda/.git",
            "Empresa/iOS/Apps/almacen/.git",
            "Empresa/Web/portal/.git",
            "suelto/.git",
            "Empresa/iOS/Notas",
        ])
        let repos = FolderTree.repositories(under: root)
        #expect(repos.map(\.folder.name) == ["almacen", "tienda", "portal", "suelto"])
        #expect(repos.map(\.parent) == ["Empresa/iOS/Apps", "Empresa/iOS/Apps", "Empresa/Web", ""])
        #expect(repos.map(\.depth) == [4, 4, 3, 1])
        #expect(repos.allSatisfy { $0.folder.isGitRepo })
        #expect(repos[0].folder.path == root.appendingPathComponent("Empresa/iOS/Apps/almacen").path)
    }

    @Test("No entra en un repo, ni en ocultas, paquetes o carpetas de dependencias")
    func noEntraDondeNoDebe() throws {
        let root = try makeDir()
        defer { try? FileManager.default.removeItem(at: root) }
        try makeTree(root, [
            "repo/.git",
            "repo/Packages/dentro/.git",
            ".oculta/x/.git",
            "App.xcodeproj/x/.git",
            "grupo/node_modules/x/.git",
            "grupo/Pods/x/.git",
            "grupo/build/x/.git",
            "grupo/bueno/.git",
        ])
        let repos = FolderTree.repositories(under: root)
        #expect(repos.map(\.folder.name) == ["bueno", "repo"])
    }

    @Test("Respeta el límite de niveles")
    func limiteDeNivelesAlBuscar() throws {
        let root = try makeDir()
        defer { try? FileManager.default.removeItem(at: root) }
        try makeTree(root, ["a/b/dos/.git", "a/b/c/tres/.git"])
        #expect(FolderTree.repositories(under: root, maxDepth: 3).map(\.folder.name) == ["dos"])
        #expect(FolderTree.repositories(under: root, maxDepth: 4).map(\.folder.name) == ["tres", "dos"])
        #expect(FolderTree.repositories(under: root, maxDepth: 0).isEmpty)
    }

    @Test("Con el tope de carpetas se queda con lo más cercano a la raíz")
    func topeDeCarpetas() throws {
        let root = try makeDir()
        defer { try? FileManager.default.removeItem(at: root) }
        try makeTree(root, ["cerca/.git", "a/medio/.git", "a/b/lejos/.git"])
        // La raíz y `a`: no llega a listar `a/b`.
        #expect(FolderTree.repositories(under: root, maxFolders: 2).map(\.folder.name) == ["medio", "cerca"])
        #expect(FolderTree.repositories(under: root, maxFolders: 0).isEmpty)
    }

    @Test("No sigue symlinks a carpetas: un bucle no cuelga ni duplica")
    func symlinks() throws {
        let root = try makeDir()
        defer { try? FileManager.default.removeItem(at: root) }
        try makeTree(root, ["grupo/repo/.git"])
        let fm = FileManager.default
        try fm.createSymbolicLink(at: root.appendingPathComponent("grupo/arriba"), withDestinationURL: root)
        try fm.createSymbolicLink(at: root.appendingPathComponent("otro-grupo"), withDestinationURL: root.appendingPathComponent("grupo"))
        // Un symlink directo a un repo sí se ofrece.
        try fm.createSymbolicLink(at: root.appendingPathComponent("atajo"), withDestinationURL: root.appendingPathComponent("grupo/repo"))
        let repos = FolderTree.repositories(under: root)
        #expect(repos.map(\.folder.name) == ["atajo", "repo"])
        #expect(repos.map(\.parent) == ["", "grupo"])
    }

    @Test("Cancelada, deja de listar")
    func cancelada() throws {
        let root = try makeDir()
        defer { try? FileManager.default.removeItem(at: root) }
        try makeTree(root, ["a/repo/.git"])
        #expect(FolderTree.repositories(under: root, isCancelled: { true }).isEmpty)
    }

    @Test("Una raíz que no existe no da nada")
    func raizInexistente() {
        #expect(FolderTree.repositories(under: URL(fileURLWithPath: "/no/existe/\(UUID())")).isEmpty)
    }
}
