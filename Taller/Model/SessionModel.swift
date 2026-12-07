import Foundation
import Observation
import TallerCore

/// Estado vivo de una sesión en la interfaz. Lo persistente vive en `SessionRegistry`.
@Observable @MainActor
final class SessionModel: Identifiable {
    /// Instantánea del registro al crear el modelo (id y ruta no cambian). Los campos de
    /// Claude actualizados (`claudeSessionID`, `claudeWasRunning`) están en el registro de `AppModel`.
    let record: SessionRecord
    var status: SessionStatus = .notStarted
    var git: GitInfo?
    /// `nil` hasta que se lanza.
    var terminal: TerminalSession?
    /// La carpeta del repo no existía la última vez que se intentó lanzar.
    var folderMissing = false
    /// La shell de la terminal ha terminado: la terminal está muerta y hay que reabrirla.
    var shellExited = false
    /// `.xcworkspace` o `.xcodeproj` de la raíz del repo, si hay.
    var xcodeProject: URL?

    /// Modo con el que se lanzará: `.fresh` si se creó en esta ejecución, `.restore` si vino
    /// de disco o se reabre tras terminar la shell.
    @ObservationIgnored var launchMode: LaunchMode
    /// Evita refrescos de git solapados.
    @ObservationIgnored var gitRefreshInFlight = false
    /// Llegó una petición de refresco mientras había otro en curso: se repite al terminar.
    @ObservationIgnored var gitRefreshPending = false

    nonisolated var id: UUID { record.id }

    var displayName: String { (record.path as NSString).lastPathComponent }

    init(record: SessionRecord, launchMode: LaunchMode) {
        self.record = record
        self.launchMode = launchMode
    }
}
