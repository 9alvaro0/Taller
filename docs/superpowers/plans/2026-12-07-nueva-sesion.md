# Nueva sesión: buscador y varias sesiones por proyecto — plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** ⌘N abre un buscador propio (recientes + carpetas de `~/Desarrollo`) y se pueden abrir varias sesiones de la misma carpeta.

**Architecture:** La lógica pura (listar carpetas, recientes, nombres `· N`, no usar `--continue` en duplicadas) va en `TallerCore` con tests. La app añade una vista `NewSessionPalette` con el estilo de ⌘K y cambia `AppModel.openFolder` para crear siempre una sesión nueva.

**Tech Stack:** Swift 6, SwiftUI/AppKit, Swift Testing, XcodeGen.

**Spec:** `docs/superpowers/specs/2026-12-07-nueva-sesion-design.md`

## Global Constraints

- Sin red. Solo se lee `~/Desarrollo` (primer nivel) y `UserDefaults`; nada en `~/.claude`.
- Recientes: máximo **8**, clave de UserDefaults `recentProjects`.
- Nombres: `ACME2`, `ACME2 · 2`, `ACME2 · 3` (separador ` · `), por orden en la lista.
- Textos en español; "Otra carpeta…" abre el `NSOpenPanel` de siempre.

## Review Focus

- Cerrar la sesión `· 1` de un repo con dos: la restante pasa a llamarse `ACME2` sin número.
- Reabrir Taller con dos sesiones de la misma carpeta sin id guardado: ninguna usa `--continue`.
- Carpetas que son paquetes (`ACT2-localfw.xcworkspace`) u ocultas (`.git`) no salen en la lista.
- `~/Desarrollo` inexistente: el buscador muestra solo recientes y "Otra carpeta…".
- Una ruta reciente que ya no existe no se muestra.

---

### Task 1: Lógica en TallerCore

**Files:**
- Create: `Packages/TallerCore/Sources/TallerCore/ProjectFolders.swift`
- Modify: `Packages/TallerCore/Sources/TallerCore/SessionRegistry.swift` (añadir `addNew`, `records(atPath:)`)
- Modify: `Packages/TallerCore/Sources/TallerCore/LaunchCommand.swift` (parámetro `allowContinue`)
- Test: `Packages/TallerCore/Tests/TallerCoreTests/ProjectFoldersTests.swift`, `SessionRegistryTests.swift`, `LaunchCommandTests.swift`

**Interfaces (Produces):**
- `public struct ProjectFolder: Equatable, Sendable { name: String; path: String; isGitRepo: Bool }`
- `ProjectFolders.list(in root: URL) -> [ProjectFolder]` — directorios de primer nivel, sin ocultos ni paquetes (`xcworkspace`, `xcodeproj`, `app`, `bundle`, `playground`), orden sin distinguir mayúsculas; `[]` si no existe.
- `ProjectFolders.addingRecent(_ path: String, to list: [String], limit: Int = 8) -> [String]` — al principio, sin repetir.
- `ProjectFolders.displayNames(_ records: [SessionRecord]) -> [UUID: String]` — último componente; si la ruta (resuelta) se repite, la 2.ª y siguientes llevan ` · N`.
- `SessionRegistry.addNew(path:) -> SessionRecord` (siempre añade, ruta normalizada) y `records(atPath:) -> [SessionRecord]` (misma carpeta, comparando como `add`).
- `LaunchCommand.make(record:mode:settingsPath:allowContinue: Bool = true)` y `claudeOnly(record:settingsPath:allowContinue:)`: sin id y `allowContinue == false` → `claude --settings …` (conversación nueva) en vez de `--continue`.

- [ ] Tests: `listaSoloCarpetasVisiblesYNoPaquetes` (tmp con `A/`, `b/.git`, `.oculta/`, `X.xcworkspace/`, `f.txt` → `["A","b"]`, `b.isGitRepo`), `raizInexistenteDaVacio`, `recientesAlPrincipioSinRepetirYMax8`, `nombresConNumeroSoloSiSeRepite` (`[A, B, A, A]` → `A, B, A · 2, A · 3`; quitar la primera → `B, A, A · 2`), `addNewDuplicaYRecordsAtPathLasDevuelve`, `restoreSinIdYSinContinueEmpiezaDeCero` (contiene `claude --settings` y no `--continue`).
- [ ] Ejecutar `swift test --package-path Packages/TallerCore` → fallan por símbolos que no existen.
- [ ] Implementar.
- [ ] Ejecutar los tests → todos pasan.

### Task 2: Modelo de la app

**Files:**
- Modify: `Taller/Model/AppModel.swift`, `Taller/Model/SessionModel.swift`

**Interfaces:**
- Consumes: Task 1.
- Produces: `AppModel.openFolder(_ url: URL)` crea siempre sesión nueva (`addNew`), guarda en recientes y selecciona; `AppModel.recentPaths: [String]`; `AppModel.sessionCount(atPath:) -> Int`; `SessionModel.displayName` pasa a ser `var` que `AppModel.refreshNames()` actualiza tras crear, cerrar, mover y al cargar.
- `launchIfNeeded` y `openClaude` pasan `allowContinue: registry.records(atPath:).count == 1`.
- `createWorktree` sigue usando `openFolder`.

- [ ] Implementar y compilar con `xcodebuild … build` → BUILD SUCCEEDED.

### Task 3: Buscador ⌘N

**Files:**
- Create: `Taller/UI/NewSessionPalette.swift`
- Modify: `Taller/UI/CommandPalette.swift` (`PaletteKeyMonitor.Key` gana `.commandEnter`: keyCode 36/76 con solo ⌘), `Taller/UI/RootView.swift` (`WindowState.newSessionOpen`, `AppActions.newSession()` lo abre, `openOtherFolder()` con el `NSOpenPanel`, overlay), `README.md`.

- Secciones "Recientes" (de `recentPaths` que existan) y "En ~/Desarrollo" (las demás de `ProjectFolders.list`), filtrado con `PaletteSearch.matches`, fila con avatar, nombre, rama (cargada en segundo plano con `GitInspector.inspect`, cacheada en `@State`) y "N abierta(s)" si `sessionCount > 0`; última fila "Otra carpeta…".
- ↵ → `openFolder`; ⌘↵ sobre un repo git con sesión → `newWorktree(from:)` de su primera sesión; si no tiene, igual que ↵. Pie con "↵ abrir · ⌘↵ worktree".
- [ ] Implementar, compilar sin avisos, tests de TallerCore en verde, actualizar README (⌘N), instalar en `~/Applications`.
