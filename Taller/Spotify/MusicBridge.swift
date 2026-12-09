import AppKit
import CoreServices
import TallerCore

/// Órdenes que se envían a la app de música.
enum MusicCommand: Sendable {
    case playPause, next, previous
    /// Segundos desde el principio de la canción.
    case seek(Double)
}

/// Puente local con una app de música (Spotify o Apple Music) por Apple Events (`NSAppleScript`).
///
/// Todo el trabajo va en una cola serie propia: `NSAppleScript` no es seguro entre hilos y un
/// script puede tardar si la app está ocupada; la interfaz nunca espera. Antes de cada script se
/// comprueba que la app esté abierta, porque un `tell` la lanzaría.
final class MusicBridge: @unchecked Sendable {
    let service: MusicService
    private let scripts: MusicScripts
    private let queue: DispatchQueue

    init(service: MusicService) {
        self.service = service
        scripts = service.scripts
        queue = DispatchQueue(label: "local.taller.music.\(service.rawValue)", qos: .userInitiated)
    }

    /// La app está abierta ahora mismo (y no cerrándose). Es una primera criba: los scripts
    /// vuelven a comprobarlo en el momento de ejecutarse.
    var isRunning: Bool {
        NSRunningApplication.runningApplications(withBundleIdentifier: service.bundleID).contains { !$0.isTerminated }
    }

    /// Scripts compilados; solo se tocan desde `queue`.
    private var compiled: [String: NSAppleScript] = [:]

    // MARK: Permiso

    /// Estado del permiso de Automatización. Con `ask` y sin decidir, macOS muestra su aviso
    /// (bloquea la cola hasta que el usuario responde).
    func availability(ask: Bool) async -> PlayerAvailability {
        await run {
            guard self.isRunning else { return .notRunning }
            let target = NSAppleEventDescriptor(bundleIdentifier: self.service.bundleID)
            guard let desc = target.aeDesc else { return .notConnected }
            let status = AEDeterminePermissionToAutomateTarget(desc, typeWildCard, typeWildCard, ask)
            switch status {
            case noErr: return .connected
            case OSStatus(errAEEventWouldRequireUserConsent): return .notConnected
            case OSStatus(errAEEventNotPermitted): return .denied
            case OSStatus(procNotFound): return .notRunning
            default:
                AppLog.error("Permiso de Automatización: estado \(status)", category: "Música")
                return .notConnected
            }
        }
    }

    // MARK: Consultas

    /// Consulta completa: estado, posición y pista.
    func snapshot() async -> SpotifySnapshot? {
        await run {
            self.execute(self.scripts.snapshot)?.stringValue.flatMap {
                SpotifySnapshot.parse($0, durationInMilliseconds: self.service.durationInMilliseconds)
            }
        }
    }

    /// Solo la posición, en segundos.
    func position() async -> Double? {
        await run {
            self.execute(self.scripts.position)?.stringValue.flatMap(SpotifySnapshot.number)
        }
    }

    /// Bytes de la portada de la pista actual, para los servicios que la dan en local (Apple
    /// Music). `nil` si el servicio da una URL o la pista no tiene portada.
    func artworkData() async -> Data? {
        guard let source = scripts.artwork else { return nil }
        return await run {
            guard let data = self.execute(source)?.data, !data.isEmpty else { return nil }
            return data
        }
    }

    // MARK: Órdenes

    func send(_ command: MusicCommand) async {
        let source = switch command {
        case .playPause: scripts.playPause
        case .next: scripts.next
        case .previous: scripts.previous
        case .seek(let seconds): scripts.seek(seconds)
        }
        // El de seek cambia con cada valor: no se guarda compilado.
        let cache: Bool
        if case .seek = command { cache = false } else { cache = true }
        await run { _ = self.execute(source, cache: cache) }
    }

    // MARK: Privado

    private func run<T: Sendable>(_ work: @escaping @Sendable () -> T) async -> T {
        await withCheckedContinuation { continuation in
            queue.async { continuation.resume(returning: work()) }
        }
    }

    /// Solo desde `queue`. Devuelve el resultado, o `nil` si la app no está abierta o
    /// el script falla (el fallo se registra, no se muestra).
    private func execute(_ source: String, cache: Bool = true) -> NSAppleEventDescriptor? {
        dispatchPrecondition(condition: .onQueue(queue))
        guard self.isRunning else { return nil }
        let script: NSAppleScript
        if cache, let existing = compiled[source] {
            script = existing
        } else {
            guard let new = NSAppleScript(source: source) else { return nil }
            var compileError: NSDictionary?
            guard new.compileAndReturnError(&compileError) else {
                AppLog.error("No se pudo compilar el script de \(service.displayName): \(Self.describe(compileError))", category: "Música")
                return nil
            }
            if cache { compiled[source] = new }
            script = new
        }
        var error: NSDictionary?
        let result = script.executeAndReturnError(&error)
        if let error {
            AppLog.error("Script de \(service.displayName): \(Self.describe(error))", category: "Música")
            return nil
        }
        return result
    }

    private static func describe(_ error: NSDictionary?) -> String {
        guard let error else { return "desconocido" }
        let number = error[NSAppleScript.errorNumber] as? Int ?? 0
        let message = error[NSAppleScript.errorMessage] as? String ?? ""
        return "\(number) \(message)"
    }
}
