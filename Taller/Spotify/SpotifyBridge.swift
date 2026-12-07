import AppKit
import CoreServices
import os
import TallerCore

/// Órdenes que se envían a Spotify.
enum SpotifyCommand: Sendable {
    case playPause, next, previous
    /// Segundos desde el principio de la canción.
    case seek(Double)
}

/// Puente local con la app de Spotify por Apple Events (`NSAppleScript`).
///
/// Todo el trabajo va en una cola serie propia: `NSAppleScript` no es seguro entre hilos y un
/// script puede tardar si Spotify está ocupado; la interfaz nunca espera. Antes de cada script se
/// comprueba que Spotify esté abierto, porque `tell application "Spotify"` lo lanzaría.
final class SpotifyBridge: @unchecked Sendable {
    static let bundleID = "com.spotify.client"

    /// Spotify está abierto ahora mismo.
    static var isRunning: Bool {
        !NSRunningApplication.runningApplications(withBundleIdentifier: bundleID).isEmpty
    }

    private let queue = DispatchQueue(label: "local.taller.spotify", qos: .userInitiated)
    /// Scripts compilados; solo se tocan desde `queue`.
    private var compiled: [String: NSAppleScript] = [:]
    private static let log = Logger(subsystem: "local.taller.app", category: "Spotify")

    // MARK: Permiso

    /// Estado del permiso de Automatización. Con `ask` y sin decidir, macOS muestra su aviso
    /// (bloquea la cola hasta que el usuario responde).
    func availability(ask: Bool) async -> PlayerAvailability {
        await run {
            guard Self.isRunning else { return .notRunning }
            let target = NSAppleEventDescriptor(bundleIdentifier: Self.bundleID)
            guard let desc = target.aeDesc else { return .notConnected }
            let status = AEDeterminePermissionToAutomateTarget(desc, typeWildCard, typeWildCard, ask)
            switch status {
            case noErr: return .connected
            case OSStatus(errAEEventWouldRequireUserConsent): return .notConnected
            case OSStatus(errAEEventNotPermitted): return .denied
            case OSStatus(procNotFound): return .notRunning
            default:
                Self.log.error("Permiso de Automatización: estado \(status, privacy: .public)")
                return .notConnected
            }
        }
    }

    // MARK: Consultas

    private static let snapshotSource = """
        set sep to character id 31
        tell application "Spotify"
            set st to player state as string
            set p to player position as string
            if st is "stopped" then return st & sep & p
            set t to current track
            return st & sep & p & sep & (id of t) & sep & (name of t) & sep & (artist of t) & sep & ¬
                (album of t) & sep & ((duration of t) as string) & sep & (artwork url of t)
        end tell
        """

    private static let positionSource = """
        tell application "Spotify" to return player position as string
        """

    /// Consulta completa: estado, posición y pista.
    func snapshot() async -> SpotifySnapshot? {
        await run {
            self.execute(Self.snapshotSource).flatMap(SpotifySnapshot.parse)
        }
    }

    /// Solo la posición, en segundos.
    func position() async -> Double? {
        await run {
            self.execute(Self.positionSource).flatMap(SpotifySnapshot.number)
        }
    }

    // MARK: Órdenes

    func send(_ command: SpotifyCommand) async {
        let source: String
        switch command {
        case .playPause:
            source = #"tell application "Spotify" to playpause"#
        case .next:
            source = #"tell application "Spotify" to next track"#
        case .previous:
            source = #"tell application "Spotify" to previous track"#
        case .seek(let seconds):
            let value = String(format: "%.2f", locale: Locale(identifier: "en_US_POSIX"), max(seconds, 0))
            source = #"tell application "Spotify" to set player position to "# + value
        }
        // El de seek cambia con cada valor: no se guarda compilado.
        let cache: Bool
        if case .seek = command { cache = false } else { cache = true }
        _ = await run { self.execute(source, cache: cache) }
    }

    // MARK: Privado

    private func run<T: Sendable>(_ work: @escaping @Sendable () -> T) async -> T {
        await withCheckedContinuation { continuation in
            queue.async { continuation.resume(returning: work()) }
        }
    }

    /// Solo desde `queue`. Devuelve el texto del resultado, o `nil` si Spotify no está abierto o
    /// el script falla (el fallo se registra, no se muestra).
    private func execute(_ source: String, cache: Bool = true) -> String? {
        dispatchPrecondition(condition: .onQueue(queue))
        guard Self.isRunning else { return nil }
        let script: NSAppleScript
        if cache, let existing = compiled[source] {
            script = existing
        } else {
            guard let new = NSAppleScript(source: source) else { return nil }
            var compileError: NSDictionary?
            guard new.compileAndReturnError(&compileError) else {
                Self.log.error("No se pudo compilar el script de Spotify: \(Self.describe(compileError), privacy: .public)")
                return nil
            }
            if cache { compiled[source] = new }
            script = new
        }
        var error: NSDictionary?
        let result = script.executeAndReturnError(&error)
        if let error {
            Self.log.error("Script de Spotify: \(Self.describe(error), privacy: .public)")
            return nil
        }
        return result.stringValue
    }

    private static func describe(_ error: NSDictionary?) -> String {
        guard let error else { return "desconocido" }
        let number = error[NSAppleScript.errorNumber] as? Int ?? 0
        let message = error[NSAppleScript.errorMessage] as? String ?? ""
        return "\(number) \(message)"
    }
}
