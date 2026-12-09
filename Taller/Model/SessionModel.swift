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
    /// Cuándo pasó a esperar respuesta; `nil` si no está esperando. Lo mantiene `AppModel`.
    var waitingSince: Date?
    /// El permiso que Claude Code pide ahora, para responderlo desde la barra lateral o el aviso.
    /// `nil` si no espera un permiso (o espera otra cosa). Lo mantiene `AppModel`.
    var pendingPermission: PendingPermission?
    /// Para saber qué pide un permiso (ver `PendingPermission.from`): la última herramienta que
    /// empezó, cuántas siguen en curso en este turno y si el usuario pulsó una tecla en la
    /// terminal desde que empezó la última.
    @ObservationIgnored var lastTool: (tool: String, activity: String)?
    @ObservationIgnored var toolsInFlight = 0
    @ObservationIgnored var answeredSinceToolStart = false
    var git: GitInfo?
    /// Sube cada vez que termina una comprobación de git (tras cada herramienta, cada `Stop` y
    /// cada 10 s si está a la vista): el panel de cambios se recarga con ella aunque los totales
    /// de `git` no cambien.
    var gitChecks = 0
    /// Conversación que se pidió retomar al abrir la sesión (⌘⇧R). Si Claude Code la retoma con
    /// otro id (bifurcada), el registro pasa a tener el nuevo; con este se sigue sabiendo que la
    /// original está abierta aquí.
    @ObservationIgnored var requestedConversationID: String?
    /// `nil` hasta que se lanza.
    var terminal: TerminalSession?
    /// Shell auxiliar (⌘J) en la misma carpeta, debajo de Claude Code. `nil` hasta abrirla y
    /// cuando su shell termina; oculta (`auxVisible == false`) sigue viva.
    var auxTerminal: TerminalSession?
    var auxVisible = false
    /// Dentro del panel, el teclado lo tiene la shell auxiliar y no Claude Code.
    var auxFocused = false
    /// La carpeta del repo no existía la última vez que se intentó lanzar.
    var folderMissing = false
    /// La shell de la terminal ha terminado: la terminal está muerta y hay que reabrirla.
    var shellExited = false
    /// `.xcworkspace` o `.xcodeproj` de la raíz del repo, si hay.
    var xcodeProject: URL?
    /// Tokens de la conversación actual de Claude Code (del transcript); `nil` hasta el primer
    /// `Stop` o `SessionStart` con transcript.
    var tokenUsage: TokenUsage?
    /// Lo que ocupa ahora la conversación (contexto de la última respuesta).
    var contextTokens: Int?
    /// Contexto respecto a la ventana del modelo; `nil` sin datos de tokens.
    var contextGauge: ContextGauge? {
        contextTokens.map { ContextGauge(context: $0, window: compactWindow ?? Self.contextWindow) }
    }
    /// Ventana de auto-compactado de Claude Code para el modelo de la conversación (de
    /// `~/.claude/settings.json`); `nil` si no hay: se usa la de Ajustes.
    var compactWindow: Int?
    /// Título de la conversación que pone Claude Code (del transcript).
    var conversationTitle: String?
    /// Último prompt del usuario en la conversación (del transcript).
    var lastPrompt: String?
    /// De qué va la sesión, en una línea: el título o, si no hay, el último prompt.
    var topic: String? { SessionText.topic(title: conversationTitle, lastPrompt: lastPrompt) }

    /// Clave de UserDefaults de la ventana de contexto (200k o 1M).
    static let contextWindowKey = "contextWindow"
    static var contextWindow: Int {
        let stored = UserDefaults.standard.integer(forKey: contextWindowKey)
        return stored > 0 ? stored : ContextGauge.standardWindow
    }

    /// Lector incremental del transcript; cambia si cambia la ruta (otra conversación).
    @ObservationIgnored var usageReader: TranscriptUsageReader?
    @ObservationIgnored var usageRefreshInFlight = false
    @ObservationIgnored var usageRefreshPending = false

    /// Modo con el que se lanzará: `.fresh` si se creó en esta ejecución, `.restore` si vino
    /// de disco o se reabre tras terminar la shell.
    @ObservationIgnored var launchMode: LaunchMode
    /// Evita refrescos de git solapados.
    @ObservationIgnored var gitRefreshInFlight = false
    /// Llegó una petición de refresco mientras había otro en curso: se repite al terminar.
    @ObservationIgnored var gitRefreshPending = false

    nonisolated var id: UUID { record.id }

    /// Nombre de la carpeta y, si hay otra sesión de la misma antes en la lista, ` · N`. Lo
    /// mantiene `AppModel.refreshNames()`.
    var displayName: String

    init(record: SessionRecord, launchMode: LaunchMode) {
        self.record = record
        self.launchMode = launchMode
        self.displayName = (record.path as NSString).lastPathComponent
    }
}
