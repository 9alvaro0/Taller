# Taller (terminal para Claude Code) — plan de implementación

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Objetivo:** app nativa de macOS para trabajar con varias sesiones de Claude Code a la vez, una por repo, con estado en vivo, pantalla dividida y buscador ⌘K.

**Arquitectura:** toda la lógica sin interfaz va en un paquete Swift local `TallerCore`, que se prueba con `swift test`: eventos de hook, máquina de estados, git, persistencia, comandos de arranque y settings. El paquete también incluye el ejecutable `taller-hook`. La app SwiftUI (`Taller.xcodeproj`, generado con XcodeGen) muestra la interfaz y aloja las terminales de SwiftTerm. Los hooks de Claude Code llaman a `taller-hook`, que envía el evento a la app por un socket Unix local.

**Stack:** Swift 6 · SwiftUI + AppKit · macOS 14+ · SwiftTerm (SPM) · XcodeGen (herramienta de desarrollo, ya instalada) · Swift Testing.

**Diseño:** `docs/superpowers/specs/2026-12-07-terminal-claude-code-design.md`. Se lee junto con este plan. Bocetos: https://claude.ai/artifact/39y9DsZyDvFgxzh4uayDsi (opción A).

**Raíz del proyecto:** `~/Desarrollo/Taller` (decisión del plan), con repo git propio. Todas las rutas siguientes son relativas a ella.

## Restricciones globales

- macOS 14.0 como mínimo, en todos los targets.
- Única dependencia externa: SwiftTerm (MIT). Nada más en `Package.swift` ni en `project.yml`.
- **Cero código de red** en la app y en `taller-hook`: nada de URLSession, analítica, comprobación de actualizaciones ni crash reporting. La única excepción es abrir URLs en el navegador cuando el usuario hace clic.
- Nunca escribir en `~/.claude/settings.json` sin consentimiento explícito en la UI (diseño 6.3, plan B).
- `taller-hook` siempre termina con código 0 y en menos de 1 s, pase lo que pase.
- Textos de la interfaz en español, en tono de frase, como en los bocetos.
- Commits sin el trailer `Co-Authored-By` ni ninguna atribución de IA.
- Ficheros de la app en `~/Library/Application Support/Taller/`: `sessions.json`, `claude-settings.json` y `taller.sock` (permisos 0600).

## Foco de revisión

1. **Carpetas con espacios, comillas o acentos** (p. ej. `~/Desarrollo/Mi app "v2"`): el comando de arranque debe entrecomillarlas bien. Test en la Tarea 6.
2. **Hook sin la app abierta o con el socket huérfano:** `taller-hook` sale con código 0 en menos de 1 s y Claude Code no se bloquea. Test en la Tarea 3.
3. **Payload de hook inesperado** (evento desconocido, campos ausentes, `tool_input` enorme o JSON roto): se ignora sin cerrar la app. Test en la Tarea 2.
4. **Repo sin commits, HEAD separado o carpeta que no es un repo:** la información de git no rompe nada; se oculta, o la rama muestra el SHA corto. Test en la Tarea 5.
5. **Claude Code se cierra (`/exit` o un fallo) en mitad de "trabajando":** el estado pasa a "Claude Code cerrado" en lugar de quedarse trabajando para siempre. Test en la Tarea 2.

---

### Tarea 0: comprobar si `--settings` suma hooks o los sustituye

El resultado decide si se hace la Tarea 4b (plan B). El usuario ya tiene hooks globales en `SessionStart`, `PreToolUse` y `PostToolUse`.

**Ficheros:**
- Crear: `docs/verificacion-settings.md` (resultado)

- [ ] **Paso 1:** en una carpeta temporal con un `README.md`, crear dos ficheros. El primero, `.claude/settings.json` (settings de proyecto), con un hook `PreToolUse` que haga `cat >> "$TMPDIR/taller-merge-proyecto.log"`; representa los hooks propios del usuario. El segundo, `extra.json`, con hooks `PreToolUse` y `Notification` que hagan `cat >> "$TMPDIR/taller-merge-extra.log"`. No se toca `~/.claude/settings.json`.
- [ ] **Paso 2:** ejecutar `claude -p "lee README.md" --settings extra.json` en esa carpeta y comprobar que se han escrito **los dos** logs.
- [ ] **Paso 3:** anotar en `docs/verificacion-settings.md` el resultado ("se suman" o "se sustituyen"), la versión de `claude --version` y la evidencia observada. Anotar también los campos reales del payload de `Notification` (en especial si existe `notification_type` y qué valores toma), porque la Tarea 2 los usa.
- [ ] **Paso 4:** hacer commit con el mensaje `docs: verificar --settings y payload de hooks`.

### Tarea 1: esqueleto del proyecto

**Ficheros:**
- Crear: `Packages/TallerCore/Package.swift`, con los productos `TallerCore` (librería) y `taller-hook` (ejecutable), y el target de tests `TallerCoreTests`
- Crear: `Packages/TallerCore/Sources/TallerCore/TallerCore.swift` (vacío salvo `public enum TallerCore {}`)
- Crear: `Packages/TallerCore/Sources/taller-hook/main.swift` (por ahora solo `exit(0)`)
- Crear: `project.yml` con el target `Taller` (app de macOS, `deploymentTarget` 14.0, bundle id `local.taller.app`, sin App Sandbox) y estas dependencias: el paquete local `TallerCore`, SwiftTerm desde `https://github.com/migueldeicaza/SwiftTerm` en la última versión estable, y una fase de copia que meta el ejecutable `taller-hook` en `Contents/Helpers/`
- Crear: `Taller/TallerApp.swift` (ventana vacía con el texto "Taller")
- Crear: `.gitignore` (Xcode, `.build`, `*.xcodeproj` generado)

- [ ] **Paso 1:** `git init`. Crear los ficheros. Ejecutar `xcodegen generate`.
- [ ] **Paso 2:** ejecutar `swift test --package-path Packages/TallerCore`. Se espera que pase sin tests.
- [ ] **Paso 3:** ejecutar `set -o pipefail; xcodebuild -project Taller.xcodeproj -scheme Taller build | tail -5`. Se espera `BUILD SUCCEEDED` y que exista `Taller.app/Contents/Helpers/taller-hook`.
- [ ] **Paso 4:** hacer commit con el mensaje `chore: esqueleto de Taller con TallerCore y SwiftTerm`.

### Tarea 2: eventos de hook y máquina de estados

**Ficheros:**
- Crear: `Packages/TallerCore/Sources/TallerCore/HookEvent.swift`
- Crear: `Packages/TallerCore/Sources/TallerCore/SessionStatus.swift`
- Test: `Packages/TallerCore/Tests/TallerCoreTests/HookEventTests.swift` y `SessionStatusTests.swift`

**Interfaces:**
- Produce:
  - `public struct HookEnvelope: Codable { public let tallerSessionID: UUID; public let event: String; public let payload: Data }`. Es el formato que viaja por el socket; JSON con las claves `taller_session`, `event` y `payload` (el JSON original del hook, en base64).
  - `public enum HookEvent: Equatable { case sessionStart(claudeSessionID: String?), userPromptSubmit, preToolUse(tool: String, activity: String), postToolUse, notification(message: String, isIdleReminder: Bool), stop, processExited }`
  - `public static func HookEvent.parse(event: String, payload: Data) -> HookEvent?`, que devuelve `nil` si el evento es desconocido o el JSON está roto.
  - `public static func HookEvent.activity(tool: String, input: [String: Any]) -> String`
  - `public enum SessionStatus: Equatable { case notStarted, idle(since: Date), working(since: Date, activity: String, provisionalUntil: Date?), waiting(message: String), claudeExited }`
  - `public func SessionStatus.reduce(_ event: HookEvent, now: Date) -> SessionStatus`
  - `public func SessionStatus.keypress(now: Date) -> SessionStatus`
  - `public func SessionStatus.tick(now: Date) -> SessionStatus`

- [ ] **Paso 1: escribir los tests que fallan**
  - `activity(tool:"Bash", input:["command":"xcodebuild -scheme ACME2 build"])` devuelve `"Bash · xcodebuild -scheme ACME2 build"`. Si el comando pasa de 40 caracteres, se corta a 40 y se añade `"…"`.
  - Para `Edit`, `MultiEdit` y `Write` con `file_path:"/a/b/PedidosViewModel.swift"`, devuelve `"Editando PedidosViewModel.swift"`. Para `Read`, devuelve `"Leyendo PedidosListView.swift"`. Cualquier otra herramienta devuelve su nombre.
  - `parse(event:"Notification", payload:{"message":"Claude needs your permission to use Bash"})` devuelve `isIdleReminder == false`.
  - Con `notification_type == "idle_prompt"`, o un mensaje que contenga `"waiting for your input"`, `isIdleReminder == true`. Ajustar a lo que registró la Tarea 0.
  - `parse` con un evento `"Foo"`, con JSON roto o con un `tool_input` de 1 MB devuelve `nil` o un evento válido, sin fallar.
  - Transiciones (todas con un `now` fijo):
    - `idle` + `userPromptSubmit` → `working(activity:"Pensando")`
    - `working` + `preToolUse` → `working` con la actividad de la herramienta, conservando el `since` original
    - `working` + `notification(isIdleReminder:false)` → `waiting(message)`
    - `idle` + `notification(isIdleReminder:true)` → sigue en `idle`
    - `waiting` + `postToolUse` → `working`
    - `waiting` + `stop` → `idle(since:now)`
    - cualquier estado + `processExited` → `claudeExited`
    - `waiting.keypress(now)` → `working(provisionalUntil: now+5s)`
    - `tick(now+6s)` sin eventos → `idle`
    - un evento real antes del plazo borra `provisionalUntil`
- [ ] **Paso 2:** ejecutar `swift test --package-path Packages/TallerCore --filter "HookEvent|SessionStatus"`. Se espera que falle por tipos no definidos.
- [ ] **Paso 3:** implementar los tipos de la sección Interfaces. Usar `JSONSerialization` para leer el payload (sus campos varían por evento) y tomar `session_id`, `tool_name`, `tool_input`, `message` y `notification_type`.
- [ ] **Paso 4:** volver a ejecutar los tests. Se espera que pasen.
- [ ] **Paso 5:** hacer commit con el mensaje `feat(core): eventos de hook y máquina de estados de sesión`.

### Tarea 3: `taller-hook` y servidor de socket

**Ficheros:**
- Modificar: `Packages/TallerCore/Sources/taller-hook/main.swift`
- Crear: `Packages/TallerCore/Sources/TallerCore/HookServer.swift`
- Crear: `Packages/TallerCore/Sources/TallerCore/UnixSocket.swift`, con helpers POSIX compartidos (`socket`, `bind`, `connect` con timeout)
- Test: `Packages/TallerCore/Tests/TallerCoreTests/HookServerTests.swift`

**Interfaces:**
- Consume: `HookEnvelope` (Tarea 2).
- Produce:
  - `public final class HookServer { public init(socketPath: String) throws; public var envelopes: AsyncStream<HookEnvelope> { get }; public func stop() }`. Borra el socket huérfano al arrancar y crea el nuevo con permisos 0600. Recibe un mensaje JSON por conexión.
  - CLI: `taller-hook <Evento>`. Lee stdin (máximo 1 MB) y las variables de entorno `TALLER_SESSION_ID` y `TALLER_SOCKET`. Si falta alguna, o la conexión falla o tarda más de 500 ms, sale con código 0 sin escribir nada.

- [ ] **Paso 1: escribir los tests que fallan.** Los tests localizan el binario con `swift build --show-bin-path`.
  - `envioLlegaAlServidor`: arrancar `HookServer` en un directorio temporal y ejecutar `taller-hook PreToolUse` con las variables de entorno y el stdin `{"tool_name":"Read"}`. Se recibe un envelope con `event == "PreToolUse"` y el UUID correcto.
  - `sinEntornoSaleCero`: sin variables de entorno, el código de salida es 0 en menos de 1 s.
  - `servidorCaidoSaleCero`: con `TALLER_SOCKET` apuntando a una ruta sin servidor, el código de salida es 0 en menos de 1 s.
  - `socketConPermisos0600`: los permisos del fichero de socket son `0o600`.
- [ ] **Paso 2:** ejecutar `swift test --package-path Packages/TallerCore --filter HookServer`. Se espera que falle.
- [ ] **Paso 3:** implementar `HookServer` y `taller-hook` según la sección Interfaces.
- [ ] **Paso 4:** volver a ejecutar los tests. Se espera que pasen.
- [ ] **Paso 5:** hacer commit con el mensaje `feat(core): taller-hook y servidor de socket local`.

### Tarea 4: settings de Claude Code para Taller

**Ficheros:**
- Crear: `Packages/TallerCore/Sources/TallerCore/ClaudeSettings.swift`
- Test: `Packages/TallerCore/Tests/TallerCoreTests/ClaudeSettingsTests.swift`

**Interfaces:**
- Produce:
  - `public static let ClaudeSettings.hookEvents = ["SessionStart","UserPromptSubmit","PreToolUse","PostToolUse","Notification","Stop"]`
  - `public static func ClaudeSettings.tallerHooks(hookPath: String) -> [String: Any]` devuelve `{"hooks": {Evento: [{"matcher": "*", "hooks": [{"type":"command","command":"'<hookPath>' Evento"}]}]}}`. El `matcher` solo va en `PreToolUse` y `PostToolUse`.
  - `public static func ClaudeSettings.writeSessionSettings(hookPath: String, to url: URL) throws`

- [ ] **Paso 1: escribir los tests que fallan.**
  - El JSON generado tiene las 6 claves de evento.
  - Cada `command` empieza por la ruta entrecomillada, también cuando la ruta contiene espacios (como `Application Support`).
  - `writeSessionSettings` escribe un JSON válido que se puede volver a leer.
- [ ] **Paso 2:** ejecutar los tests. Se espera que fallen.
- [ ] **Paso 3:** implementar.
- [ ] **Paso 4:** ejecutar los tests. Se espera que pasen.
- [ ] **Paso 5:** hacer commit con el mensaje `feat(core): settings de hooks para las sesiones`.

### Tarea 4b (solo si la Tarea 0 dio "se sustituyen"): instalador global con consentimiento

**Ficheros:**
- Crear: `Packages/TallerCore/Sources/TallerCore/GlobalHookInstaller.swift`
- Test: `Packages/TallerCore/Tests/TallerCoreTests/GlobalHookInstallerTests.swift`

**Interfaces:**
- Produce:
  - `public struct GlobalHookInstaller { public init(settingsURL: URL, hookPath: String); public func isInstalled() -> Bool; public func install() throws; public func uninstall() throws }`
  - Las entradas propias se reconocen porque su `command` contiene `taller-hook`.
  - `install()` crea primero una copia `settings.json.taller-backup-<fecha ISO>`.

- [ ] **Paso 1: escribir los tests que fallan.** Todos trabajan sobre ficheros temporales, nunca sobre el real.
  - `install` conserva intactas todas las claves y hooks existentes y añade los 6 propios.
  - Llamar a `install` dos veces no duplica entradas.
  - `uninstall` deja el JSON igual que antes de instalar.
  - Con un `settings.json` inexistente, se crea uno solo con los hooks.
  - Con un `settings.json` con JSON inválido, lanza un error y **no** escribe nada.
  - Se crea la copia de seguridad.
- [ ] **Paso 2:** ejecutar los tests. Se espera que fallen.
- [ ] **Paso 3:** implementar.
- [ ] **Paso 4:** ejecutar los tests. Se espera que pasen.
- [ ] **Paso 5:** hacer commit con el mensaje `feat(core): instalador de hooks global con consentimiento`.

### Tarea 5: información de git

**Ficheros:**
- Crear: `Packages/TallerCore/Sources/TallerCore/GitInspector.swift`
- Test: `Packages/TallerCore/Tests/TallerCoreTests/GitInspectorTests.swift`

**Interfaces:**
- Produce:
  - `public struct GitInfo: Equatable { public let branch: String; public let files: Int; public let added: Int; public let deleted: Int }`
  - `public static func GitInspector.parseShortstat(_ s: String) -> (files: Int, added: Int, deleted: Int)`
  - `public static func GitInspector.inspect(at url: URL) async -> GitInfo?` ejecuta `/usr/bin/git` con `Process`, usando `rev-parse --abbrev-ref HEAD` y `diff --shortstat HEAD`. Si sale `HEAD`, usa `rev-parse --short HEAD`. En un repo sin commits, la rama es la de `symbolic-ref --short HEAD` y los contadores son 0. Si no es un repo, devuelve `nil`.

- [ ] **Paso 1: escribir los tests que fallan.**
  - `" 3 files changed, 65 insertions(+), 9 deletions(-)"` → `(3,65,9)`
  - `" 1 file changed, 1 insertion(+)"` → `(1,1,0)`
  - `" 1 file changed, 2 deletions(-)"` → `(1,0,2)`
  - `""` → `(0,0,0)`
  - Integración en un directorio temporal:
    - una carpeta que no es repo devuelve `nil`
    - tras `git init` sin commits, devuelve la rama y ceros
    - con un commit y un fichero modificado, devuelve los contadores correctos
    - con HEAD separado, la rama es el SHA corto
- [ ] **Paso 2:** ejecutar los tests. Se espera que fallen.
- [ ] **Paso 3:** implementar.
- [ ] **Paso 4:** ejecutar los tests. Se espera que pasen.
- [ ] **Paso 5:** hacer commit con el mensaje `feat(core): inspector de git`.

### Tarea 6: registro de sesiones, persistencia y comando de arranque

**Ficheros:**
- Crear: `Packages/TallerCore/Sources/TallerCore/SessionRecord.swift`
- Crear: `Packages/TallerCore/Sources/TallerCore/SessionRegistry.swift`
- Crear: `Packages/TallerCore/Sources/TallerCore/LaunchCommand.swift`
- Crear: `Packages/TallerCore/Sources/TallerCore/RepoAvatar.swift`
- Test: `SessionRegistryTests.swift`, `LaunchCommandTests.swift` y `RepoAvatarTests.swift`

**Interfaces:**
- Consume: `SessionStatus` (Tarea 2).
- Produce:
  - `public struct SessionRecord: Codable, Identifiable { public let id: UUID; public var path: String; public var claudeSessionID: String?; public var claudeWasRunning: Bool }`
  - `public struct SessionRegistry: Codable { public private(set) var records: [SessionRecord]; public var isSplit: Bool }` con:
    - `mutating func add(path: String) -> (record: SessionRecord, isNew: Bool)`: rutas normalizadas (`standardizedFileURL`, sin `/` final). Si la ruta ya existe, devuelve la existente con `isNew == false`.
    - `mutating func remove(id: UUID)`
    - `mutating func move(fromOffsets: IndexSet, toOffset: Int)`
    - `func shortcutNumber(for id: UUID) -> Int?`: posición fija 1…9 en `records`; `nil` a partir de la décima.
    - `static func load(from: URL) -> SessionRegistry`: devuelve un registro vacío si el fichero falta o está corrupto.
    - `func save(to: URL) throws`: escritura atómica.
  - `public enum LaunchMode { case fresh, restore }`
  - `public static func LaunchCommand.make(record: SessionRecord, mode: LaunchMode, settingsPath: String) -> String`:
    - `fresh` → `claude --settings '<p>'; exec "$SHELL" -l`
    - `restore` con `claudeWasRunning` e id → `claude --resume '<id>' --settings '<p>'; exec "$SHELL" -l`
    - `restore` con `claudeWasRunning` sin id → `claude --continue --settings '<p>'; exec "$SHELL" -l`
    - `restore` sin `claudeWasRunning` → `exec "$SHELL" -l`
    - Todos los valores entrecomillados para POSIX `sh`.
  - `public static func RepoAvatar.initials(_ name: String) -> String` y `public static func RepoAvatar.paletteIndex(_ name: String) -> Int` (FNV-1a de 32 bits módulo 6).

- [ ] **Paso 1: escribir los tests que fallan.**
  - `add` de la misma ruta dos veces, una con `/` final y otra sin él, da un solo registro y `isNew == false` la segunda vez.
  - Tras `move`, los números de atajo siguen el nuevo orden.
  - `shortcutNumber` devuelve 1 para la primera sesión y `nil` para la décima.
  - Guardar y cargar devuelve lo mismo.
  - Cargar un fichero corrupto devuelve un registro vacío.
  - Los cuatro casos de `LaunchCommand` dan las cadenas exactas de arriba.
  - Con una ruta de settings `/tmp/a b/it's.json`, la cadena entrecomillada resultante, ejecutada con `sh -c 'printf %s …'`, imprime la ruta original.
  - `initials`: `"bandeja-front-ios"`→`"BF"`, `"MundoTiendas"`→`"MT"`, `"ACME2"`→`"AC"`, `"x"`→`"X"`.
  - `paletteIndex` es estable (mismo valor en dos llamadas) y está en `0..<6`.
- [ ] **Paso 2:** ejecutar los tests. Se espera que fallen.
- [ ] **Paso 3:** implementar. Reglas de `initials`: dividir por `-`, `_`, espacio y fronteras minúscula→mayúscula. Con 2 palabras o más, primeras letras de las dos primeras; si no, los dos primeros caracteres. Todo en mayúsculas.
- [ ] **Paso 4:** ejecutar los tests. Se espera que pasen.
- [ ] **Paso 5:** hacer commit con el mensaje `feat(core): registro de sesiones, persistencia y comando de arranque`.

### Tarea 7: terminal embebida con SwiftTerm

**Ficheros:**
- Crear: `Taller/Terminal/TerminalSession.swift`
- Crear: `Taller/Terminal/TerminalHostView.swift`

**Interfaces:**
- Consume: `LaunchCommand.make`, `SessionRecord`.
- Produce:
  - `@MainActor final class TerminalSession` con:
    - `init(record: SessionRecord, command: String, extraEnv: [String: String])`
    - `let view: LocalProcessTerminalView`
    - `func start()`
    - `func terminate()`
    - `var onProcessExit: (() -> Void)?`
    - `var onKeypress: (() -> Void)?`
  - `struct TerminalHostView: NSViewRepresentable`, que recibe la `TerminalSession` y devuelve su `view` sin recrearla.

- [ ] **Paso 1:** implementar `start()`:
  - lanzar `$SHELL` (por defecto `/bin/zsh`) con los argumentos `["-l","-i","-c", command]` y `currentDirectory = record.path`;
  - entorno: el del proceso más `TERM=xterm-256color`, `COLORTERM=truecolor`, `TALLER_SESSION_ID`, `TALLER_SOCKET` y `extraEnv`;
  - `optionAsMetaKey = true`;
  - fuente JetBrains Mono 13,5 pt si está instalada, si no SF Mono;
  - colores del tema oscuro de los bocetos: fondo `#0E0F11`, texto `#CFD2D6`;
  - ⇧↵ envía `ESC CR` (`"\u{1b}\r"`);
  - arrastrar ficheros pega sus rutas entrecomilladas y separadas por espacios;
  - los clics en URLs las abren con `NSWorkspace`;
  - `onKeypress` se dispara al enviar datos desde el teclado.
- [ ] **Paso 2:** comprobarlo con una ventana de prueba temporal en `TallerApp` que abra una sesión en `~/Desarrollo/ACME2`. Compilar con `set -o pipefail; xcodebuild -project Taller.xcodeproj -scheme Taller build | tail -3` (se espera `BUILD SUCCEEDED`), abrir la app y revisar a mano la lista del diseño 6.6:
  - Claude Code arranca;
  - ⇧↵ hace salto de línea (si no, probar `"\\\r"` y anotar cuál funciona);
  - pegar 200 líneas llega completo;
  - arrastrar un fichero pega su ruta;
  - redimensionar no rompe la interfaz;
  - los colores son correctos;
  - `/exit` deja una shell en el repo.
- [ ] **Paso 3:** hacer commit con el mensaje `feat(app): terminal embebida con SwiftTerm`.

### Tarea 8: estado de la app y conexión con los hooks

**Ficheros:**
- Crear: `Taller/Model/AppModel.swift`
- Crear: `Taller/Model/SessionModel.swift`

**Interfaces:**
- Consume: `SessionRegistry`, `HookServer`, `HookEvent`, `SessionStatus`, `GitInspector`, `ClaudeSettings`, `TerminalSession`.
- Produce:
  - `@Observable @MainActor final class SessionModel` con:
    - `let record`
    - `var status: SessionStatus`
    - `var git: GitInfo?`
    - `var terminal: TerminalSession?` (`nil` hasta que se lanza)
    - `var displayName: String` (último componente de la ruta)
  - `@Observable @MainActor final class AppModel` con:
    - `var sessions: [SessionModel]`
    - `var selectedID: UUID?`
    - `var isSplit: Bool`
    - `var secondaryID: UUID?`
    - `var attention: [SessionModel]` (estado `waiting`)
    - `var others: [SessionModel]`
    - `func openFolder(_ url: URL)`
    - `func select(_ id: UUID)`
    - `func toggleSplit()`
    - `func close(_ id: UUID)`
    - `func launchIfNeeded(_ id: UUID)`

- [ ] **Paso 1:** implementar el arranque de `AppModel`:
  - crear `~/Library/Application Support/Taller/`;
  - escribir `claude-settings.json` con la ruta de `Contents/Helpers/taller-hook`;
  - arrancar `HookServer` en `taller.sock`;
  - cargar `sessions.json` (todas las sesiones en `notStarted`);
  - consumir `envelopes` y aplicar `HookEvent.parse`, luego `status.reduce`;
  - con `sessionStart`, guardar `claudeSessionID` y `claudeWasRunning = true`, y persistir;
  - con `processExited` (al salir el proceso de Claude Code, que se detecta por `onProcessExit` o por la shell que queda), poner `claudeWasRunning = false`;
  - lanzar un temporizador de 1 s que llame a `tick`;
  - refrescar git al seleccionar una sesión, tras `postToolUse` y `stop`, y cada 10 s en la sesión visible.
- [ ] **Paso 2:** `launchIfNeeded` usa `LaunchMode.fresh` para las sesiones creadas en esta ejecución y `.restore` para las cargadas de disco. `openFolder` sobre una ruta existente solo selecciona la sesión. `toggleSplit` pone como `secondaryID` la primera sesión en `waiting` distinta de la seleccionada, o la siguiente en orden si no hay ninguna. `close` pide confirmación si la sesión está en `working`.
- [ ] **Paso 3:** compilar (`BUILD SUCCEEDED`) y comprobar a mano, con dos repos abiertos, que al escribir un prompt en Claude Code el estado pasa a "Trabajando" con la herramienta actual. Al pedir permiso para un comando debe pasar a "Esperando tu respuesta" y al acabar a "Listo".
- [ ] **Paso 4:** hacer commit con el mensaje `feat(app): modelo de sesiones conectado a los hooks`.

### Tarea 9: interfaz (barra lateral, barra superior, pantalla dividida, ⌘K)

**Ficheros:**
- Crear: `Taller/UI/RootView.swift`
- Crear: `Taller/UI/SidebarView.swift`
- Crear: `Taller/UI/SessionRow.swift`
- Crear: `Taller/UI/SessionToolbar.swift`
- Crear: `Taller/UI/PaneView.swift`
- Crear: `Taller/UI/CommandPalette.swift`
- Crear: `Taller/UI/Theme.swift` (colores y tipos de los bocetos)
- Modificar: `Taller/TallerApp.swift` (quitar la ventana de prueba de la Tarea 7 y añadir comandos de menú)

**Interfaces:**
- Consume: `AppModel`, `SessionModel`, `TerminalHostView`, `RepoAvatar`.

- [ ] **Paso 1:** construir la interfaz siguiendo la opción A del lienzo de bocetos.
  - **Ventana:** barra de título unificada; la barra lateral (272 pt) llega hasta arriba.
  - **Barra lateral:**
    - botón "Ir a sesión… ⌘K";
    - grupo "Necesitan tu atención", con contador, solo si hay sesiones esperando;
    - grupo "Sesiones";
    - pie con "Nueva sesión ⌘N" y Ajustes.
  - **Cada fila:** icono con iniciales y color de `RepoAvatar`, nombre, rama en monoespaciada, punto de estado, actividad y "⌘n".
  - **Texto de actividad por estado:**
    - `notStarted`: "Sin abrir"
    - `idle`: "Terminó hace N min", o "Lista" si hace menos de 1 min
    - `working`: actividad + " · m:ss"
    - `waiting`: el mensaje
    - `claudeExited`: "Claude Code cerrado"
  - **Barra superior:** nombre, rama, `+add −del · N ficheros` (oculto si `git == nil`), píldora de estado, y botones de icono con `help` y etiqueta de accesibilidad: "Dividir pantalla", "Abrir en Xcode" y "Abrir en Finder".
  - **Panel o pantalla dividida:**
    - en modo dividido, cada panel tiene una cabecera fina y el panel con foco una línea de acento `#4D7CC9`;
    - una sesión nunca aparece en los dos paneles;
    - las vistas de terminal de las sesiones no visibles se mantienen vivas (en un `ZStack` con `opacity` 0 y sin hit testing, o con el `NSView` desenganchado y reenganchado), nunca se recrean.
  - **⌘K:** superposición con un campo de texto, la lista filtrada de sesiones (nombre, rama, estado y atajo), las acciones "Nueva sesión en otro repo… ⌘N" y "Dividir pantalla ⌘D", navegación con ↑↓, ↵ para elegir y esc para cerrar.
  - **Atajos:** ⌘1…⌘9, ⌘N (`NSOpenPanel` en `~/Desarrollo`), ⌘K, ⌘D, ⌘[ y ⌘] (foco entre paneles), ⌘W.
  - **Abrir en Xcode:** el primer `.xcworkspace` de la raíz, si no el primer `.xcodeproj`, con `NSWorkspace`. El botón se oculta si no hay ninguno.
- [ ] **Paso 2:** compilar (`BUILD SUCCEEDED`) y recorrer a mano los flujos de los bocetos con tres repos reales:
  - cambiar de sesión con clic, ⌘n y ⌘K;
  - dividir y comprobar que el segundo panel es la sesión que espera;
  - comprobar que Claude Code sigue trabajando en una sesión oculta y que su scrollback se conserva al volver.
- [ ] **Paso 3:** hacer commit con el mensaje `feat(app): interfaz de sesiones, pantalla dividida y ⌘K`.

### Tarea 10: notificaciones, restauración y ajustes

**Ficheros:**
- Crear: `Taller/Model/Notifier.swift`
- Crear: `Taller/UI/SettingsView.swift`
- Crear: `Taller/UI/HookInstallView.swift` (solo si se hizo la Tarea 4b)
- Modificar: `Taller/Model/AppModel.swift`

**Interfaces:**
- Consume: `AppModel`, `GlobalHookInstaller` (si existe).
- Produce: `@MainActor final class Notifier { func notifyIfNeeded(session: SessionModel, old: SessionStatus, new: SessionStatus, appIsActive: Bool, isVisible: Bool) }`.

- [ ] **Paso 1:** implementar las notificaciones. Se notifica al pasar a `waiting` (título: nombre del repo; texto: el mensaje) y de `working` a `idle` (texto: "Ha terminado"), siempre que la app no esté activa o la sesión no sea visible. Al pulsar la notificación se selecciona esa sesión. El permiso se pide la primera vez que haría falta notificar.
- [ ] **Paso 2:** crear Ajustes con `@AppStorage`:
  - "Avisarme cuando una sesión espera o termina" (activado por defecto);
  - "Retomar conversaciones al reabrir" (activado por defecto; si está desactivado, `restore` se trata como `fresh`);
  - con la Tarea 4b hecha, una sección "Estado en vivo" que explique que hace falta añadir los hooks de Taller a `~/.claude/settings.json`, con los botones "Añadir hooks" y "Quitar hooks" y la ruta de la copia de seguridad. La app nunca llama a `install()` sin pulsar ese botón.
- [ ] **Paso 3:** comprobar a mano:
  - con la app en segundo plano, una petición de permiso muestra la notificación y al pulsarla se abre la sesión;
  - al salir y volver a abrir la app, las sesiones aparecen como "Sin abrir" y al seleccionar una retoma su conversación;
  - una sesión en la que se hizo `/exit` reabre solo la shell.
- [ ] **Paso 4:** hacer commit con el mensaje `feat(app): notificaciones, restauración y ajustes`.

### Tarea 11: comprobación final

- [ ] **Paso 1:** `swift test --package-path Packages/TallerCore`: todo en verde.
- [ ] **Paso 2:** `set -o pipefail; xcodebuild -project Taller.xcodeproj -scheme Taller -configuration Release build | tail -3`: se espera `BUILD SUCCEEDED`.
- [ ] **Paso 3:** `grep -rnE "URLSession|URLRequest|NWConnection|http(s)?://" Taller Packages/TallerCore/Sources`: ningún resultado salvo la apertura de URLs con clic en la terminal.
- [ ] **Paso 4:** repetir con la build de Release la lista manual del diseño 6.6 en tres sesiones a la vez.
- [ ] **Paso 5:** hacer commit con el mensaje `chore: verificación final v1`, si hay cambios.
