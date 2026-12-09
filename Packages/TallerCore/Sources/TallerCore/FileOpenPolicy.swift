import Foundation
import UniformTypeIdentifiers

/// Decide si un fichero se puede abrir con su aplicación por defecto o si solo se enseña en Finder.
///
/// Los ficheros del panel de cambios los crea muchas veces Claude Code: "abrir" un `setup.command`,
/// un `.app` o un script con permiso de ejecución es EJECUTARLO. La regla es una lista de permitidos:
/// solo se abre lo que se sabe que acaba en un editor o un visor; ante la duda, Finder.
public enum FileOpenPolicy {
    public enum Action: Equatable, Sendable {
        /// Abrir con la aplicación por defecto.
        case open
        /// Solo señalarlo en Finder.
        case reveal
    }

    /// Qué hay en la ruta, sin seguir un enlace simbólico final.
    public enum FileKind: Equatable, Sendable {
        case regular, symlink, directory
        /// FIFO, socket, dispositivo… o no se pudo averiguar.
        case other
    }

    /// Lo que se sabe de un fichero; se saca con `inspect(_:)` y se juzga con `action(for:)`.
    public struct Candidate: Equatable, Sendable {
        /// Nombre del fichero (último componente de la ruta).
        public var name: String
        public var kind: FileKind
        /// Tiene algún bit de ejecución (usuario, grupo u otros).
        public var isExecutable: Bool
        /// Tipo uniforme que el sistema da a la extensión, con todos sus supertipos. Vacío si no
        /// se sabe. Solo sirve para vetar: depende de las aplicaciones instaladas en cada máquina.
        public var typeIdentifiers: Set<String>

        public init(name: String, kind: FileKind, isExecutable: Bool = false, typeIdentifiers: Set<String> = []) {
            self.name = name
            self.kind = kind
            self.isExecutable = isExecutable
            self.typeIdentifiers = typeIdentifiers
        }
    }

    /// Extensiones de texto, datos y código fuente cuyo manejador por defecto es un editor o un
    /// visor. Quedan fuera a propósito: scripts de shell, Python, Ruby, Perl, PHP y AppleScript
    /// (Terminal, Python Launcher o el Editor de Scripts los ejecutan o los pueden ejecutar) y HTML
    /// y SVG (el navegador ejecuta su JavaScript).
    static let safeExtensions: Set<String> = [
        // Texto y documentación
        "txt", "text", "md", "markdown", "mdx", "rst", "adoc", "log", "diff", "patch",
        // Datos y configuración
        "json", "jsonc", "json5", "jsonl", "ndjson", "yml", "yaml", "toml", "ini", "cfg", "conf", "xml", "plist",
        "csv", "tsv", "env", "properties", "lock", "editorconfig", "gitignore", "gitattributes", "graphql", "gql",
        "proto", "sql", "strings", "xcstrings", "entitlements", "xcconfig", "xcprivacy", "resolved",
        // Sufijos de plantilla (`.env.local`, `config.yml.example`): el sistema no les da manejador
        "local", "example", "sample",
        // Código fuente
        "swift", "h", "hh", "hpp", "hxx", "c", "cc", "cpp", "cxx", "m", "mm", "metal",
        "js", "mjs", "cjs", "jsx", "ts", "mts", "cts", "tsx", "vue", "svelte", "astro",
        "css", "scss", "sass", "less",
        "go", "rs", "java", "kt", "kts", "gradle", "groovy", "scala", "dart", "cs", "fs", "vb",
        "lua", "r", "jl", "ex", "exs", "erl", "hs", "ml", "clj", "zig", "nim", "tf", "hcl", "cmake", "mk",
        "tex", "bib",
        // Imágenes de mapa de bits y PDF (se abren en un visor)
        "png", "jpg", "jpeg", "gif", "heic", "webp", "tiff", "bmp", "pdf",
    ]

    /// Ficheros sin extensión que son texto por convenio.
    static let safeNames: Set<String> = [
        "makefile", "dockerfile", "containerfile", "readme", "license", "licence", "copying", "changelog", "authors",
        "contributing", "notice", "todo", "version", "gemfile", "podfile", "rakefile", "procfile", "brewfile",
        "cartfile", "fastfile", "appfile", "matchfile", "codeowners",
        ".gitignore", ".gitattributes", ".gitmodules", ".gitkeep", ".editorconfig", ".dockerignore", ".npmrc",
        ".npmignore", ".nvmrc", ".prettierrc", ".eslintrc", ".eslintignore", ".prettierignore", ".swift-version",
        ".ruby-version", ".node-version", ".python-version", ".clang-format", ".env",
    ]

    /// Tipos que vetan la apertura aunque la extensión esté permitida: el sistema dice que es
    /// algo que se ejecuta, se monta, se instala o lleva a otra parte.
    static let vetoedTypes: Set<String> = [
        "public.unix-executable", "public.shell-script", "com.apple.terminal.shell-script",
        "com.apple.applescript.script", "com.apple.applescript.text", "com.apple.applescript.script-bundle",
        "com.apple.application", "com.apple.application-bundle", "com.apple.application-file",
        "com.apple.bundle", "com.apple.package", "com.apple.framework", "com.apple.plugin",
        "public.archive", "public.disk-image", "com.apple.installer-package-archive",
        "com.apple.internet-location", "public.stored-url", "com.apple.automator-workflow",
        "com.apple.terminal.settings", "com.sun.java-archive",
    ]

    /// La regla, sin tocar el disco.
    public static func action(for candidate: Candidate) -> Action {
        // Un enlace puede apuntar a cualquier cosa; una carpeta puede ser un `.app` o un `.workflow`.
        guard candidate.kind == .regular else { return .reveal }
        // Con permiso de ejecución, Terminal lo corre aunque se llame `notas.txt`… o sin extensión.
        guard !candidate.isExecutable else { return .reveal }
        guard candidate.typeIdentifiers.isDisjoint(with: vetoedTypes) else { return .reveal }

        let name = candidate.name.lowercased()
        // `.env.local`, `Dockerfile.dev`: cuenta solo la última extensión, como hace el sistema.
        let ext = (name as NSString).pathExtension
        if ext.isEmpty {
            return safeNames.contains(name) ? .open : .reveal
        }
        return safeExtensions.contains(ext) ? .open : .reveal
    }

    /// Lee del disco lo que la regla necesita (`lstat` y el tipo que el sistema da a la extensión).
    public static func inspect(_ url: URL) -> Candidate {
        var candidate = Candidate(name: url.lastPathComponent, kind: .other)
        var info = stat()
        guard lstat(url.path, &info) == 0 else { return candidate }
        switch info.st_mode & S_IFMT {
        case S_IFREG: candidate.kind = .regular
        case S_IFLNK: candidate.kind = .symlink
        case S_IFDIR: candidate.kind = .directory
        default: candidate.kind = .other
        }
        candidate.isExecutable = info.st_mode & (S_IXUSR | S_IXGRP | S_IXOTH) != 0
        let ext = url.pathExtension
        if !ext.isEmpty, let type = UTType(filenameExtension: ext) {
            candidate.typeIdentifiers = Set(type.supertypes.map(\.identifier)).union([type.identifier])
        }
        return candidate
    }

    /// Qué hacer con el fichero de `url` tal como está ahora en el disco.
    public static func action(forFileAt url: URL) -> Action {
        action(for: inspect(url))
    }
}
