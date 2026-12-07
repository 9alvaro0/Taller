# Mini reproductor de Spotify — plan de implementación

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Tarjeta de reproductor al pie de la barra lateral que controla la app de Spotify del Mac, con el diseño Reproductor-3.

**Architecture:** Lógica pura (parseo, estado, tiempos, lista blanca de hosts, color dominante y paleta) en `Packages/TallerCore/Sources/TallerCore/Spotify/`, con TDD. En la app, `Taller/Spotify/` contiene el puente AppleScript (hilo serie propio), el cargador de portadas (única red) y `PlayerModel` (@Observable); `Taller/UI/PlayerCard.swift` es la vista.

**Tech Stack:** Swift 6, SwiftUI + AppKit, macOS 14, Swift Testing, XcodeGen, `NSAppleScript`, `AEDeterminePermissionToAutomateTarget`, `URLSession` efímera.

**Spec:** `docs/superpowers/specs/2026-12-07-reproductor-spotify-design.md`

## Global Constraints

- macOS 14+, Swift 6 (concurrencia estricta), sin dependencias nuevas; compila sin avisos.
- Bundle id de Spotify: `com.spotify.client`. Notificación: `com.spotify.client.PlaybackStateChanged`.
- Nunca ejecutar un script de Spotify si `NSRunningApplication.runningApplications(withBundleIdentifier: "com.spotify.client")` está vacío.
- El aviso de permisos solo con `askUserIfNeeded: true` desde el botón "Conectar con Spotify".
- Red: solo `ArtworkLoader`, solo `https` a `scdn.co` / `*.scdn.co`, sin cookies, sin caché en disco, máx. 2 MB, `NSCache` de 20.
- Posición: como mucho 1 consulta/s, solo con la ventana en pantalla y sonando.
- Controles de la tarjeta `.focusable(false)` y `.buttonStyle(.plain)`; nunca tocar el primer respondedor.
- Textos en español tal cual el spec (6.1). Sin errores técnicos en la interfaz; fallos a `Logger(subsystem: "local.taller.app", category: "Spotify")`.
- Commits sin `Co-Authored-By` ni atribución de IA.

## Review Focus

1. Spotify se cierra mientras la tarjeta muestra una canción → pasa a "Spotify no está abierto" sin lanzar ningún script (Task 3: `setAvailability(.notRunning)` borra pista; Task 8 lo dispara en `didTerminate`).
2. Salida de AppleScript con coma decimal (`"72,5"`) o campos vacíos (anuncios, pistas locales sin portada) → se parsea sin romper (Task 2).
3. URL de portada maliciosa o rara (`https://scdn.co.evil.com`, `http://i.scdn.co`, `https://user@i.scdn.co`, puerto 8443) → rechazada (Task 4).
4. Portada casi blanca, casi negra o en escala de grises → paleta neutra con contraste suficiente (Task 5).
5. Posición interpolada que supera la duración o arrastre fuera de la barra → acotada a `0...duration` (Tasks 1 y 3).

---

### Task 1: Tiempos y arrastre

**Files:**
- Create: `Packages/TallerCore/Sources/TallerCore/Spotify/PlaybackTime.swift`
- Test: `Packages/TallerCore/Tests/TallerCoreTests/PlaybackTimeTests.swift`

**Interfaces:**
- Produces: `PlaybackTime.format(_ seconds: Double) -> String`; `PlaybackTime.seconds(forFraction: Double, duration: Double) -> Double`; `PlaybackTime.fraction(position: Double, duration: Double) -> Double`.

- [ ] **Step 1: tests**
```swift
#expect(PlaybackTime.format(0) == "0:00")
#expect(PlaybackTime.format(72.9) == "1:12")
#expect(PlaybackTime.format(188) == "3:08")
#expect(PlaybackTime.format(3725) == "1:02:05")
#expect(PlaybackTime.format(-3) == "0:00")
#expect(PlaybackTime.format(.nan) == "0:00")
#expect(PlaybackTime.format(.infinity) == "0:00")
#expect(PlaybackTime.seconds(forFraction: 0.5, duration: 188) == 94)
#expect(PlaybackTime.seconds(forFraction: -0.2, duration: 188) == 0)
#expect(PlaybackTime.seconds(forFraction: 1.4, duration: 188) == 188)
#expect(PlaybackTime.fraction(position: 47, duration: 188) == 0.25)
#expect(PlaybackTime.fraction(position: 10, duration: 0) == 0)
#expect(PlaybackTime.fraction(position: 500, duration: 188) == 1)
```
- [ ] **Step 2:** `swift test --package-path Packages/TallerCore --filter PlaybackTime` → falla (no existe).
- [ ] **Step 3:** implementar (`format` trunca a segundos enteros).
- [ ] **Step 4:** el mismo comando → PASS.
- [ ] **Step 5:** commit `feat(core): tiempos y arrastre del reproductor`.

### Task 2: Instantánea de Spotify

**Files:**
- Create: `Packages/TallerCore/Sources/TallerCore/Spotify/SpotifySnapshot.swift`
- Test: `Packages/TallerCore/Tests/TallerCoreTests/SpotifySnapshotTests.swift`

**Interfaces:**
- Produces:
```swift
public enum PlayerState: Equatable, Sendable { case playing, paused, stopped }
public struct TrackInfo: Equatable, Sendable {
    public var id, name, artist, album: String
    public var duration: Double      // segundos
    public var artworkURL: URL?
}
public struct SpotifySnapshot: Equatable, Sendable {
    public var state: PlayerState
    public var position: Double      // segundos
    public var track: TrackInfo?
    public static let separator: Character = "\u{1F}"
    public static func parse(_ raw: String) -> SpotifySnapshot?
}
```
Formato que produce el script (Task 6): `estado␟posición[␟id␟nombre␟artista␟álbum␟duración_ms␟artwork_url]`, con `␟` = U+001F. Con `stopped` solo van los dos primeros campos.

- [ ] **Step 1: tests** (construir la cadena con `[..].joined(separator: "\u{1F}")`)
  - `"playing␟72.5␟spotify:track:1␟Luz de agosto␟Los Faros␟Mareas␟188000␟https://i.scdn.co/image/ab"` → `.playing`, `position == 72.5`, `duration == 188`, `artworkURL?.host == "i.scdn.co"`.
  - `"paused␟72,5␟…"` (coma decimal) → `position == 72.5`.
  - `"stopped␟0"` → `.stopped`, `track == nil`.
  - campo de portada vacío → `artworkURL == nil`; artista vacío → `artist == ""`.
  - `"buffering␟1"` o `""` o menos de 8 campos con `playing` → `nil`.
  - duración `"0"` → `duration == 0`.
- [ ] **Step 2:** `--filter SpotifySnapshot` → falla.
- [ ] **Step 3:** implementar; números con `replacingOccurrences(of: ",", with: ".")` y `Double(_:)`; `URL(string:)` solo si no está vacío.
- [ ] **Step 4:** PASS.
- [ ] **Step 5:** commit `feat(core): parseo de la instantánea de Spotify`.

### Task 3: Estado de la tarjeta

**Files:**
- Create: `Packages/TallerCore/Sources/TallerCore/Spotify/NowPlayingState.swift`
- Test: `Packages/TallerCore/Tests/TallerCoreTests/NowPlayingStateTests.swift`

**Interfaces:**
- Consumes: Task 1 y 2.
- Produces:
```swift
public enum PlayerAvailability: Equatable, Sendable { case notRunning, notConnected, denied, connected }
public enum PlayerDisplay: Equatable, Sendable { case notRunning, notConnected, denied, nothingPlaying, track }
public struct NowPlayingState: Equatable, Sendable {
    public init()                                   // availability .notRunning
    public private(set) var availability: PlayerAvailability
    public private(set) var state: PlayerState      // .stopped al inicio
    public private(set) var track: TrackInfo?
    public var display: PlayerDisplay { get }
    public var isPlaying: Bool { get }              // connected && .playing && track != nil
    public var subtitle: String { get }             // "artista · álbum", omite vacíos
    public var isSeeking: Bool { get }
    public mutating func setAvailability(_ a: PlayerAvailability)   // != .connected → borra pista, .stopped
    public mutating func apply(_ s: SpotifySnapshot, at date: Date)
    public mutating func applyPosition(_ seconds: Double, at date: Date)
    public mutating func updateSeek(fraction: Double)
    public mutating func endSeek(fraction: Double, at date: Date) -> Double   // segundos a enviar
    public func position(at date: Date) -> Double
}
```
`position(at:)`: si hay arrastre, la del arrastre; si suena, `anchor + date - anchorDate`; si no, `anchor`; siempre acotada a `0...duration` (sin pista → 0).

- [ ] **Step 1: tests**
  - `init` → `display == .notRunning`.
  - `setAvailability(.connected)` + `apply(stopped)` → `.nothingPlaying`; con pista → `.track`.
  - `apply(playing, position 10, t0)`; `position(at: t0+5) == 15`; en pausa no avanza.
  - interpolación acotada: posición 185, duración 188, `at: t0+10` → `188`.
  - `applyPosition(30, at: t1)` → `position(at: t1) == 30`.
  - `updateSeek(fraction: 0.5)` → `isSeeking`, `position(at: cualquiera) == 94`; `endSeek(fraction: 0.25, at: t2)` devuelve `47`, `isSeeking == false`, `position(at: t2) == 47`.
  - `setAvailability(.notRunning)` con pista → `track == nil`, `display == .notRunning`; lo mismo con `.denied`, `.notConnected`.
  - `subtitle`: `("Los Faros","Mareas")` → `"Los Faros · Mareas"`; `("", "Mareas")` → `"Mareas"`; ambos vacíos → `""`.
- [ ] **Step 2:** `--filter NowPlayingState` → falla.
- [ ] **Step 3:** implementar.
- [ ] **Step 4:** PASS.
- [ ] **Step 5:** commit `feat(core): estado del reproductor`.

### Task 4: Lista blanca de portadas

**Files:**
- Create: `Packages/TallerCore/Sources/TallerCore/Spotify/ArtworkPolicy.swift`
- Test: `Packages/TallerCore/Tests/TallerCoreTests/ArtworkPolicyTests.swift`

**Interfaces:**
- Produces: `ArtworkPolicy.allows(_ url: URL) -> Bool`; `ArtworkPolicy.maxBytes = 2 * 1024 * 1024`.

- [ ] **Step 1: tests** — permitidas: `https://i.scdn.co/image/ab67`, `https://mosaic.scdn.co/640/x`, `https://I.SCDN.CO/image/x`. Rechazadas: `http://i.scdn.co/x`, `https://scdn.co.evil.com/x`, `https://evilscdn.co/x`, `https://i.scdn.co:8443/x`, `https://user:pw@i.scdn.co/x`, `https://1.2.3.4/x`, `file:///tmp/x`, `https://i.scdn.co.` (punto final).
- [ ] **Step 2:** `--filter ArtworkPolicy` → falla.
- [ ] **Step 3:** implementar: esquema `https`, sin `user`/`password`, puerto `nil` o 443, host en minúsculas `== "scdn.co"` o `hasSuffix(".scdn.co")`.
- [ ] **Step 4:** PASS.
- [ ] **Step 5:** commit `feat(core): lista blanca de hosts para la portada`.

### Task 5: Color dominante y paleta

**Files:**
- Create: `Packages/TallerCore/Sources/TallerCore/Spotify/CardPalette.swift`
- Test: `Packages/TallerCore/Tests/TallerCoreTests/CardPaletteTests.swift`

**Interfaces:**
- Produces:
```swift
public struct RGB: Equatable, Sendable {
    public var r, g, b: Double            // 0...1
    public init(r: Double, g: Double, b: Double)
    public init(hex: UInt32)
    public var luminance: Double { get }  // luminancia relativa WCAG
    public static func contrast(_ a: RGB, _ b: RGB) -> Double
}
public enum DominantColor {
    /// `rgba`: píxeles RGBA de 8 bits, fila a fila. `nil` si no hay color suficiente.
    public static func from(rgba: [UInt8], width: Int, height: Int) -> RGB?
}
public struct CardPalette: Equatable, Sendable {
    public var background, border, primaryText, secondaryText, track, accent: RGB
    public static let neutral: CardPalette
    public static func make(from base: RGB?) -> CardPalette   // nil → .neutral
}
```
Algoritmo de `DominantColor` (el spec lo deja al constructor; decidido aquí): ignorar alfa < 128; pasar a HSB; descartar `s < 0.2`, `b < 0.15`, `b > 0.97 && s < 0.25`; 12 cubos de matiz; peso `s * b`; ganador = cubo de más peso; devolver la media de RGB ponderada de ese cubo; `nil` si los píxeles útiles son < 5 % del total.
`CardPalette.make`: mismo matiz que la base; `background` con saturación `min(s, 0.55)` y brillo 0,26, bajando el brillo de 0,02 en 0,02 hasta que `contrast(primaryText, background) >= 7`; `primaryText = RGB(hex: 0xFFF3E0)`; `secondaryText` s 0,25 b 0,88; `border` b 0,40; `track` b 0,42; `accent` s `min(max(s,0.45),0.65)` b 0,96. `neutral`: fondo `0x1B1D21`, borde `0x2A2D33`, texto `0xE8E9EB`, secundario `0x9DA0A7`, pista `0x3A3D44`, acento `0xC9CCD1`.

- [ ] **Step 1: tests**
  - `RGB.contrast(RGB(hex: 0xFFFFFF), RGB(hex: 0x000000))` ≈ 21 (±0,01); simétrico.
  - imagen 4×4 toda `0xD0587E` → color devuelto cercano (cada canal ±0,02).
  - imagen mitad blanca, mitad negra → `nil`; toda gris `0x808080` → `nil`.
  - 12 píxeles azules `0x3D5BC9` + 4 rojos `0xD03030` → domina el azul (`b > r`).
  - para bases `[0xD0587E, 0xF6C177, 0x3D5BC9, 0x62D394, 0xFFFF00, 0x101010, 0xFFFFFF]` y `nil`: `contrast(primaryText, background) >= 4.5`, `contrast(secondaryText, background) >= 4.5`, `contrast(accent, background) >= 3`, `contrast(track, background) >= 1.2`.
  - `make(from: nil) == .neutral`.
- [ ] **Step 2:** `--filter CardPalette` → falla.
- [ ] **Step 3:** implementar (HSB↔RGB a mano, sin AppKit).
- [ ] **Step 4:** PASS; después `swift test --package-path Packages/TallerCore` completo → todo verde.
- [ ] **Step 5:** commit `feat(core): color dominante y paleta de la tarjeta`.

### Task 6: Puente AppleScript y permiso

**Files:**
- Create: `Taller/Spotify/SpotifyBridge.swift`
- Modify: `project.yml` (en `targets.Taller.info.properties` añadir `NSAppleEventsUsageDescription: "Taller controla la reproducción de Spotify (reproducir, pausar, cambiar de canción) y muestra lo que suena."`), y regenerar `Taller/Info.plist` con `xcodegen generate`.

**Interfaces:**
- Consumes: `SpotifySnapshot`, `PlayerAvailability`.
- Produces:
```swift
enum SpotifyCommand: Sendable { case playPause, next, previous, seek(Double) }
final class SpotifyBridge: @unchecked Sendable {   // estado confinado a `queue`
    static let bundleID = "com.spotify.client"
    static var isRunning: Bool { get }               // NSRunningApplication
    func availability(ask: Bool) async -> PlayerAvailability
    func snapshot() async -> SpotifySnapshot?
    func position() async -> Double?
    func send(_ command: SpotifyCommand) async
}
```
- Cada método salta a una `DispatchQueue(label: "local.taller.spotify")` serie con `withCheckedContinuation`; los `NSAppleScript` se compilan una vez dentro de esa cola. Todo método devuelve `.notRunning`/`nil`/no hace nada si `!isRunning`, comprobándolo dentro de la cola justo antes de ejecutar.
- `availability`: `NSAppleEventDescriptor(bundleIdentifier:)` + `AEDeterminePermissionToAutomateTarget(desc.aeDesc, typeWildCard, typeWildCard, ask)`: `noErr` → `.connected`, `-1744` → `.notConnected`, `-1743` → `.denied`, `-600` → `.notRunning`, otro → `.notConnected` (y `Logger`).
- Script de instantánea: el de la sección "Formato" de Task 2, con `set sep to ASCII character 31`, `player state as string`, `player position as string`, `duration of t as string`.
- `seek`: `set player position to <n>` con `String(format: "%.2f", locale: Locale(identifier: "en_US_POSIX"), n)`.
- Errores de AppleScript → `Logger` y `nil`; el error `-1743` además se refleja en la siguiente `availability(ask: false)`.

- [ ] **Step 1:** implementar y añadir la clave en `project.yml`.
- [ ] **Step 2:** `xcodegen generate && xcodebuild -project Taller.xcodeproj -scheme Taller build 2>&1 | grep -E "warning:|error:|BUILD"` → `** BUILD SUCCEEDED **` sin avisos; `plutil -p Taller/Info.plist | grep NSAppleEvents` muestra el texto.
- [ ] **Step 3:** commit `feat: puente AppleScript con Spotify y permiso de Automatización`.

### Task 7: Cargador de portadas (única red)

**Files:**
- Create: `Taller/Spotify/ArtworkLoader.swift`

**Interfaces:**
- Consumes: `ArtworkPolicy`, `DominantColor`, `RGB`.
- Produces:
```swift
struct Artwork: @unchecked Sendable { let image: NSImage; let dominant: RGB? }
actor ArtworkLoader {
    func load(_ url: URL) async -> Artwork?
}
```
- `URLSessionConfiguration.ephemeral` con `httpCookieStorage = nil`, `httpShouldSetCookies = false`, `urlCache = nil`, `requestCachePolicy = .reloadIgnoringLocalCacheData`, `urlCredentialStorage = nil`, `timeoutIntervalForRequest = 10`. Petición `GET` sin cabeceras extra. Rechazar si `!ArtworkPolicy.allows(url)`, si la respuesta no es 200, si `expectedContentLength` o los datos superan `ArtworkPolicy.maxBytes`, o si la redirección sale de la lista blanca (delegado de tarea `willPerformHTTPRedirection` que solo sigue si `allows`).
- `NSCache<NSURL, …>` con `countLimit = 20`; peticiones en vuelo deduplicadas por URL.
- `dominant`: reducir la imagen a 32×32 en un `CGContext` RGBA de 8 bits y pasar los bytes a `DominantColor.from`.
- Cabecera del fichero: comentario que explica la excepción de red y enlaza el spec.

- [ ] **Step 1:** implementar.
- [ ] **Step 2:** compilar como en Task 6 → sin avisos. `grep -rnE "URLSession|URLRequest|NSURLConnection|import Network" Taller Packages/TallerCore/Sources` → solo `Taller/Spotify/ArtworkLoader.swift`.
- [ ] **Step 3:** commit `feat: descarga de portadas de Spotify con lista blanca`.

### Task 8: Modelo del reproductor y visibilidad de la ventana

**Files:**
- Create: `Taller/Spotify/PlayerModel.swift`
- Modify: `Taller/UI/RootView.swift` (`WindowState`: añadir `private(set) var isOnScreen = false`, calculado en `refreshVisibility` como `visible && !window.isMiniaturized && window.occlusionState.contains(.visible)`)
- Modify: `Taller/TallerApp.swift` (`@State private var player = PlayerModel()`; pasar a `RootView(model:window:player:)`)

**Interfaces:**
- Consumes: Tasks 3, 5, 6, 7.
- Produces:
```swift
@Observable @MainActor final class PlayerModel {
    private(set) var state: NowPlayingState
    private(set) var artwork: NSImage?
    private(set) var palette: CardPalette
    var artworkExpanded: Bool
    func setOnScreen(_ onScreen: Bool)
    func connect()                       // availability(ask: true) y refresco
    func openPrivacySettings()           // x-apple.systempreferences:com.apple.preference.security?Privacy_Automation
    func playPause(); func next(); func previous()
    func updateSeek(fraction: Double); func endSeek(fraction: Double)
}
```
- Suscripciones en `init`: `DistributedNotificationCenter.default()` a `com.spotify.client.PlaybackStateChanged`; `NSWorkspace.shared.notificationCenter` a `didLaunchApplicationNotification`/`didTerminateApplicationNotification` filtradas por bundle id. Cada una dispara `refresh()`: si `!SpotifyBridge.isRunning` → `setAvailability(.notRunning)` sin script; si no, `availability(ask: false)` y, si `.connected`, `snapshot()` y `apply`. Primer `refresh()` en `init`.
- Al cambiar de pista (`track.id` distinto) y haber `artworkURL`: `ArtworkLoader.load`; descartar el resultado si entretanto cambió de pista; `palette = CardPalette.make(from: artwork?.dominant)`; sin portada → `artwork = nil`, `.neutral`.
- Bucle de posición: un único `Task` que vive solo mientras `onScreen && state.isPlaying && !state.isSeeking`; cada 1 s `position()` → `applyPosition`. Se cancela al dejar de cumplirse.
- `setOnScreen(true)` tras estar oculta → `refresh()` completo.
- Tras `send(...)` de un botón: `refresh()` (la notificación llegará igualmente; el refresco cubre el caso en que no llegue).
- `endSeek`: `send(.seek(segundos))` con lo que devuelve `state.endSeek`.
- `RootView`: `.onChange(of: window.isOnScreen, initial: true) { player.setOnScreen($1) }`.

- [ ] **Step 1:** implementar.
- [ ] **Step 2:** compilar sin avisos.
- [ ] **Step 3:** commit `feat: modelo del reproductor con notificaciones de Spotify`.

### Task 9: Tarjeta en la barra lateral

**Files:**
- Create: `Taller/UI/PlayerCard.swift`
- Modify: `Taller/UI/SidebarView.swift` (nuevo `let player: PlayerModel`; `PlayerCard(player: player)` entre `liveStatusWarning` y `footer`), `Taller/UI/RootView.swift` (pasarlo)
- Modify: `Taller/UI/Theme.swift` (extensión `Color.init(_ rgb: RGB)`)

**Interfaces:**
- Consumes: `PlayerModel`, `PlayerDisplay`, `CardPalette`, `PlaybackTime`.

Medidas (spec 6.5 y boceto): contenedor `padding(12)`, `spacing 12`, `RoundedRectangle(cornerRadius: 14)` con `palette.background` y borde `palette.border`, margen `.horizontal 12`, `.bottom 10`. Portada 72 (radio 8) a la izquierda del texto; ampliada, 168 (radio 10) centrada encima y oculta la pequeña. Ecualizador: 4 barras de 3 pt, separación 2, alto 4…14, color `accent`, `TimelineView(.animation)` solo si `isPlaying && !reduceMotion` (con `@Environment(\.accessibilityReduceMotion)`); si no, barras de 8 pt quietas. Etiqueta "Sonando"/"En pausa" 11 pt `secondaryText`. Título 15 semibold `primaryText`; subtítulo 12 `secondaryText`; ambos `lineLimit(1)`, `truncationMode(.tail)`. Progreso: `Theme.mono(10.5)` tiempos, pista 4 pt `track`, relleno `accent`, mando 10 pt `primaryText`; `DragGesture(minimumDistance: 0)` → `updateSeek`/`endSeek`; la posición se pinta con `TimelineView(.periodic(from: .now, by: 0.5))` solo si suena y la ventana está en pantalla. Botones: anterior/siguiente 36×36 `backward.end.fill`/`forward.end.fill` en `primaryText`; play/pausa círculo 44 de `primaryText` con icono `play.fill`/`pause.fill` en `background`. Portada de reserva: degradado `border`→`background` con `music.note`. Ampliar/reducir con `withAnimation(reduceMotion ? nil : .easeOut(duration: 0.2))`.

Estados vacíos (textos exactos, spec 6.1), mismo contenedor con `.neutral`:
- `.notRunning`: icono `music.note`, "Spotify no está abierto", "Ábrelo para controlar la música desde aquí."
- `.notConnected`: "Controla Spotify desde Taller" y botón "Conectar con Spotify" → `connect()`.
- `.denied`: "Taller no tiene permiso para controlar Spotify.", botón-enlace "Abrir Ajustes de Privacidad" → `openPrivacySettings()`, y "Si tu Mac lo gestiona la empresa, puede que esté bloqueado."
- `.nothingPlaying`: "Nada sonando" y los tres botones.

Todos los controles `.buttonStyle(.plain)`, `.focusable(false)`; etiquetas: "Ampliar portada"/"Reducir portada", "Anterior", "Reproducir"/"Pausar", "Siguiente"; barra con `accessibilityLabel("Progreso")`, `accessibilityValue("1:12 de 3:08")` y `accessibilityAdjustableAction` ±10 s (vía `endSeek`). Tarjeta `accessibilityElement(children: .contain)` con etiqueta "Reproductor de Spotify".

- [ ] **Step 1:** implementar y conectar.
- [ ] **Step 2:** compilar sin avisos; `swift test --package-path Packages/TallerCore` verde.
- [ ] **Step 3:** commit `feat: tarjeta del reproductor de Spotify en la barra lateral`.

### Task 10: Documentación y verificación final

**Files:**
- Modify: `README.md` (sección "Reproductor de Spotify": qué hace, permiso de Automatización, que no abre Spotify, y **la única excepción de red**: portada desde `i.scdn.co`/`*.scdn.co`, sin cookies ni caché en disco).
- Modify: `docs/superpowers/specs/2026-12-07-terminal-claude-code-design.md` §2 (anti-objetivos) y §6.9 (privacidad): nota de la excepción enlazando el spec del reproductor.

- [ ] **Step 1:** escribir la documentación.
- [ ] **Step 2:** `swift test --package-path Packages/TallerCore` → todo verde (167 + nuevos).
- [ ] **Step 3:** `xcodegen generate && xcodebuild -project Taller.xcodeproj -scheme Taller build 2>&1 | grep -cE "warning:"` → `0`, y `BUILD SUCCEEDED`.
- [ ] **Step 4:** grep de red de Task 7 → solo `ArtworkLoader.swift`.
- [ ] **Step 5:** commit `docs: reproductor de Spotify y excepción de red`.
- [ ] **Step 6:** entregar al usuario la lista de comprobaciones manuales del spec §7 (no abrir Taller con `open` desde una terminal de Claude Code).
