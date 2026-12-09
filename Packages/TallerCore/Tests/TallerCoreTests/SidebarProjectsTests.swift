import Foundation
import Testing
@testable import TallerCore

@Suite("SidebarProjects")
struct SidebarProjectsTests {
    private func makeDir() throws -> URL {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }

    private func folder(_ path: String, git: Bool = false) -> ProjectFolder {
        ProjectFolder(name: (path as NSString).lastPathComponent, path: path, isGitRepo: git)
    }

    private func row(_ path: String, git: Bool = false, expandable: Bool = false, expanded: Bool = false) -> FolderTreeRow {
        FolderTreeRow(folder: folder(path, git: git), depth: 0, isExpandable: expandable, isExpanded: expanded)
    }

    // MARK: Ajuste

    @Test("La sección está plegada mientras nadie la abra")
    func plegadaPorDefecto() throws {
        let suite = "taller.tests." + UUID().uuidString
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        #expect(SidebarProjects.expandedKey == "sidebarProjectsExpanded")
        #expect(defaults.bool(forKey: SidebarProjects.expandedKey) == false)
        defaults.set(true, forKey: SidebarProjects.expandedKey)
        #expect(defaults.bool(forKey: SidebarProjects.expandedKey))
    }

    // MARK: Sangría

    @Test("La sangría crece por nivel, cada vez menos, y no pasa de 60 puntos")
    func sangria() {
        #expect(SidebarProjects.indent(depth: 0) == 0)
        #expect(SidebarProjects.indent(depth: 1) == 12)
        #expect(SidebarProjects.indent(depth: 4) == 48)
        #expect(SidebarProjects.indent(depth: 5) == 51)
        #expect(SidebarProjects.indent(depth: FolderTree.maxDepth) == 60)
        #expect(SidebarProjects.indent(depth: -3) == 0)
        // Cada nivel entra más que el anterior: se sigue viendo de quién cuelga.
        let all = (0...FolderTree.maxDepth).map(SidebarProjects.indent(depth:))
        #expect(zip(all, all.dropFirst()).allSatisfy { $0 < $1 })
    }

    // MARK: Clic

    @Test("Un clic sencillo despliega o va a la sesión abierta, pero nunca lanza una sesión")
    func clic() {
        #expect(SidebarProjects.click(on: row("/r/Empresa", expandable: true), openSessions: 0) == .toggle)
        #expect(SidebarProjects.click(on: row("/r/Empresa", expandable: true, expanded: true), openSessions: 0) == .toggle)
        // Una carpeta con sesión abierta sigue siendo, ante todo, una carpeta que se despliega.
        #expect(SidebarProjects.click(on: row("/r/Empresa", expandable: true), openSessions: 1) == .toggle)
        #expect(SidebarProjects.click(on: row("/r/App", git: true), openSessions: 0) == .nothing)
        #expect(SidebarProjects.click(on: row("/r/App", git: true), openSessions: 2) == .goToSession)
        // Carpeta vacía (o en el nivel límite): ni se despliega ni lleva a ningún sitio.
        #expect(SidebarProjects.click(on: row("/r/Vacia"), openSessions: 0) == .nothing)
        #expect(SidebarProjects.click(on: row("/r/Vacia"), openSessions: 1) == .nothing)
    }

    @Test("El doble clic solo abre sesión en un repo")
    func dobleClic() {
        #expect(SidebarProjects.doubleClickOpensSession(row("/r/App", git: true)))
        #expect(!SidebarProjects.doubleClickOpensSession(row("/r/Empresa", expandable: true)))
        #expect(!SidebarProjects.doubleClickOpensSession(row("/r/Vacia")))
    }

    // MARK: Refresco

    @Test("Se refrescan la raíz y las carpetas desplegadas que se ven")
    func rutasQueRefrescar() {
        let roots = [folder("/r/Empresa"), folder("/r/Personal"), folder("/r/Suelto", git: true)]
        let children = [
            "/r/Empresa": [folder("/r/Empresa/iOS"), folder("/r/Empresa/Web")],
            "/r/Empresa/iOS": [folder("/r/Empresa/iOS/App", git: true)],
            "/r/Personal": [folder("/r/Personal/Notas")],
        ]
        func paths(_ expanded: Set<String>) -> [String] {
            SidebarProjects.pathsToRefresh(
                root: "/r", rows: FolderTree.rows(roots: roots, children: children, expanded: expanded))
        }
        #expect(paths([]) == ["/r"])
        #expect(paths(["/r/Empresa", "/r/Empresa/iOS"]) == ["/r", "/r/Empresa", "/r/Empresa/iOS"])
        // iOS está desplegada dentro de Empresa, que está plegada: no se ve y no se lista.
        #expect(paths(["/r/Empresa/iOS", "/r/Personal"]) == ["/r", "/r/Personal"])
    }

    // MARK: Lectura de un nivel

    @Test("Un nivel trae sus carpetas, la rama de los repos y la clave de cada una")
    func nivel() throws {
        let root = try makeDir()
        defer { try? FileManager.default.removeItem(at: root) }
        let fm = FileManager.default
        for path in ["grupo/dentro", "repo/.git", ".oculta", "Proyecto.xcodeproj"] {
            try fm.createDirectory(at: root.appendingPathComponent(path), withIntermediateDirectories: true)
        }
        try "ref: refs/heads/feat/arbol\n".write(
            to: root.appendingPathComponent("repo/.git/HEAD"), atomically: true, encoding: .utf8)
        try "suelto".write(to: root.appendingPathComponent("fichero.txt"), atomically: true, encoding: .utf8)

        let level = FolderTree.level(atPath: root.path)
        #expect(level.folders.map(\.name) == ["grupo", "repo"])
        #expect(level.folders.map(\.isGitRepo) == [false, true])
        let repo = try #require(level.folders.last)
        #expect(level.branches == [repo.path: "feat/arbol"])
        #expect(Set(level.keys.keys) == Set(level.folders.map(\.path)))
        #expect(level.keys[repo.path] == ProjectFolders.folderKey(repo.path))
    }

    @Test("Una carpeta que no existe da un nivel vacío")
    func nivelInexistente() {
        let missing = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString).path
        #expect(FolderTree.level(atPath: missing) == FolderLevel(folders: [], branches: [:], keys: [:]))
    }

    // MARK: Sesiones abiertas

    @Test("Las sesiones abiertas se cuentan por carpeta")
    func sesionesAbiertas() {
        let counts = ProjectFolders.openCounts(["/r/App", "/r/Web", "/r/App/"], key: {
            $0.hasSuffix("/") ? String($0.dropLast()) : $0
        })
        #expect(counts == ["/r/App": 2, "/r/Web": 1])
        #expect(ProjectFolders.openCounts([]).isEmpty)
    }

    @Test("La clave por defecto iguala la misma carpeta escrita con barra final")
    func sesionesAbiertasConClaveDeCarpeta() throws {
        let root = try makeDir()
        defer { try? FileManager.default.removeItem(at: root) }
        let counts = ProjectFolders.openCounts([root.path, root.path + "/"])
        #expect(counts == [ProjectFolders.folderKey(root.path): 2])
    }
}
