import AppKit
import TallerCore

/// Abre un fichero citado en una terminal (⌘clic sobre su ruta), en su línea si el editor sabe.
///
/// Nunca ejecuta lo que se pulsa: solo se abre lo que `FileOpenPolicy` da por texto, código o
/// imagen; lo demás (ejecutables, scripts, `.app`, carpetas, enlaces simbólicos, tipos
/// desconocidos) se señala en Finder. El texto de una terminal lo escribe cualquiera.
@MainActor
enum TerminalFileOpener {
    static func open(_ file: TerminalLink.Resolved) {
        let url = URL(fileURLWithPath: file.path)
        guard FileOpenPolicy.action(forFileAt: url) == .open else {
            NSWorkspace.shared.activateFileViewerSelecting([url])
            return
        }
        // Sin línea, o con un editor del que no se sabe cómo pasársela: abrir sin más.
        guard let appURL = NSWorkspace.shared.urlForApplication(toOpen: url),
              let plan = EditorOpener.plan(for: app(at: appURL), path: file.path, line: file.line, column: file.column)
        else {
            NSWorkspace.shared.open(url)
            return
        }
        switch plan {
        case .url(let target):
            // A esa aplicación en concreto: varios editores pueden declarar el mismo esquema.
            NSWorkspace.shared.open([target], withApplicationAt: appURL, configuration: .init()) { _, error in
                guard let error else { return }
                AppLog.error("No se pudo abrir en la línea: \(error.localizedDescription)", category: "Terminal")
                DispatchQueue.main.async { NSWorkspace.shared.open(url) }
            }
        case .tool(let executable, let arguments):
            let process = Process()
            process.executableURL = URL(fileURLWithPath: executable)
            process.arguments = arguments
            process.standardInput = FileHandle.nullDevice
            process.standardOutput = FileHandle.nullDevice
            process.standardError = FileHandle.nullDevice
            process.terminationHandler = { process in
                guard process.terminationStatus != 0 else { return }
                DispatchQueue.main.async { NSWorkspace.shared.open(url) }
            }
            do {
                try process.run()
            } catch {
                AppLog.error("No se pudo lanzar \(executable): \(error.localizedDescription)", category: "Terminal")
                NSWorkspace.shared.open(url)
            }
        }
    }

    /// Identificador y esquemas de URL que declara la aplicación en su `Info.plist`.
    private static func app(at url: URL) -> EditorOpener.App {
        let bundle = Bundle(url: url)
        let types = bundle?.infoDictionary?["CFBundleURLTypes"] as? [[String: Any]] ?? []
        let schemes = types.flatMap { $0["CFBundleURLSchemes"] as? [String] ?? [] }
        return EditorOpener.App(bundleIdentifier: bundle?.bundleIdentifier, urlSchemes: Set(schemes))
    }
}
