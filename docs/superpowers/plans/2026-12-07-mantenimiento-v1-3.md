# Mantenimiento v1.3 Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Partir `AppModel.swift` por temas sin cambiar comportamiento, añadir `scripts/install.sh` y una lista de comprobación manual.

**Architecture:** `AppModel` se queda con el estado almacenado, el `init`, las acciones de sesión y las utilidades; el resto se mueve tal cual a extensiones `AppModel+<Tema>.swift` en `Taller/Model/`. XcodeGen recoge los ficheros nuevos de `Taller/` solo. El script de instalación compila en Release con `xcodebuild` y copia a `/Applications` con `ditto`.

**Tech Stack:** Swift 6 / SwiftUI / Observation, XcodeGen, `xcodebuild`, bash.

**Spec:** `docs/superpowers/specs/2026-12-07-mantenimiento-v1-3-design.md`

## Global Constraints

- Ningún cambio de comportamiento ni de interfaz en la app.
- Nada de código de red, cuentas ni telemetría.
- Código, `project.yml` y docs se editan con Edit/Write; nunca con heredocs ni redirecciones.
- Commits sin trailer `Co-Authored-By` ni atribución de IA. Mensajes en español, estilo `tipo: descripción`.
- Sin flags `-skip…` en `xcodebuild` (README, sección del plugin de SwiftTerm).
- El script no usa `sudo` ni toca `~/Library/Application Support/Taller`.

## Comandos de verificación (se citan en las tareas)

- **Tests:** `swift test --package-path Packages/TallerCore` → termina con `Test run with N tests passed` / sin fallos.
- **Build:** `xcodegen generate && xcodebuild -project Taller.xcodeproj -scheme Taller -configuration Debug -derivedDataPath build/debug build -quiet` → sale con código 0 y sin `error:`.

## Review Focus

1. **Taller abierta al instalar** (incluida una copia Debug de `build/`): el script debe avisar y salir con código ≠ 0 sin tocar `/Applications/Taller.app`. Paso en Task 2.
2. **Compilación fallida**: `/Applications/Taller.app` debe quedar como estaba (nada de copia a medias). Paso en Task 2.
3. **`xcodegen` no instalado**: mensaje claro con `brew install xcodegen` en vez de un error críptico. Paso en Task 2.
4. **Visibilidad relajada al partir**: al pasar miembros de `private` a interno, ninguna vista debe empezar a llamar a algo que antes no veía; el diff de `Taller/UI/` tiene que ser vacío. Paso en Task 1.
5. **Plugin de SwiftTerm sin confianza en Release** (otra `derivedDataPath`): si `xcodebuild` falla por la validación del plugin, el script debe decir que se abra el proyecto en Xcode y se pulse *Trust & Enable*. Paso en Task 2.

---

### Task 1: Partir `AppModel` en extensiones

**Files:**
- Modify: `Taller/Model/AppModel.swift`
- Create: `Taller/Model/AppModel+Hooks.swift`, `AppModel+Monitoring.swift`, `AppModel+Terminal.swift`, `AppModel+Worktrees.swift`, `AppModel+Settings.swift`

**Interfaces:**
- Produces: la misma API que hoy usa `Taller/UI/` (ninguna firma cambia de nombre ni de tipo).
- Reparto (por las secciones `// MARK:` actuales):
  - `AppModel.swift`: propiedades almacenadas (las extensiones no pueden tenerlas), `init`, `defaultSupportURL`, sección Acciones (`openFolder` … `openClaude`), `hasActiveSessions`, `prepareForTermination`, Utilidades (`order`, `waitingIDs`, `visibleIDs`, `launchVisible`, `setSplit`, `save`).
  - `+Hooks`: `startHookServer`, `liveStatusLost`, `handle(_:)`, `claudeExited`, `setClaudeWasRunning`, `setStatus`, `updateDockBadge`.
  - `+Monitoring`: `startLoops`, `refreshGit`, `refreshUsage`.
  - `+Terminal`: shell auxiliar (`toggleAuxShell`, `setAuxFocused`), prompts rápidos (`sendPrompt`, `canSendPrompt`), tamaño de letra (`adjustFontSize`, `resetFontSize`).
  - `+Worktrees`: `createWorktree`, `removeWorktree`.
  - `+Settings`: `observeSettings`, `applyTerminalSettings`.
- Visibilidad: un miembro `private` que pase a usarse desde otro fichero pierde el `private` (queda interno). Nada más cambia de visibilidad. `private(set)` se mantiene. Cada extensión lleva `extension AppModel {` con los mismos imports que necesite (`AppKit`, `Foundation`, `TallerCore`) y su comentario `///` de cabecera de una línea.

- [ ] **Step 1: Línea base.** Ejecutar Tests y Build. Ambos pasan. Si el Build falla por el plugin de SwiftTerm, parar y pedir al usuario que pulse *Trust & Enable* en Xcode.
- [ ] **Step 2: Mover el código.** Cortar cada bloque de su sección a su fichero, sin reescribir cuerpos ni comentarios. Quitar `private` solo donde el compilador lo exija.
- [ ] **Step 3: Comprobar que es solo un movimiento.**
  Run: `git diff --stat -- Taller/UI` → vacío.
  Run: `wc -l Taller/Model/AppModel*.swift` → `AppModel.swift` por debajo de ~330 líneas; la suma, parecida a las 698 de partida (más cabeceras).
  Run: `git diff -U0 Taller/Model/AppModel.swift | grep '^+' | grep -v '^+++'` → solo líneas con `private` quitado o espacios; ninguna lógica nueva.
- [ ] **Step 4: Tests y Build.** Ambos pasan igual que en el Step 1.
- [ ] **Step 5: Commit**

```bash
git add Taller/Model
git commit -m "refactor: partir AppModel en extensiones por tema"
```

### Task 2: `scripts/install.sh`

**Files:**
- Create: `scripts/install.sh` (ejecutable, `chmod +x`)
- Modify: `README.md` (sección "Compilar": subsección "Instalar en /Applications")

**Interfaces:**
- Uso: `scripts/install.sh` desde cualquier carpeta (hace `cd` a la raíz del repo con `dirname "$0"/..`).
- Códigos de salida: 0 instalado; 1 cualquier fallo (falta `xcodegen`, Taller abierta, build fallido).

- [ ] **Step 1: Escribir el script.** Orden fijo:
  1. `set -euo pipefail`.
  2. Si `command -v xcodegen` falla: `echo "Falta xcodegen: brew install xcodegen" >&2; exit 1`.
  3. Si `pgrep -x Taller >/dev/null`: `echo "Taller está abierta. Ciérrala y vuelve a ejecutar el script." >&2; exit 1`.
  4. `xcodegen generate --quiet`.
  5. `xcodebuild -project Taller.xcodeproj -scheme Taller -configuration Release -derivedDataPath build/release build -quiet`. Si falla: mensaje "La compilación ha fallado. Si el error habla del plugin SwiftTermBuildInfoPlugin, abre Taller.xcodeproj en Xcode y pulsa Trust & Enable." y `exit 1`.
  6. App construida: `build/release/Build/Products/Release/Taller.app`; comprobar que existe.
  7. Copiar a `/Applications/Taller.app.nueva` con `ditto`, borrar la `/Applications/Taller.app` anterior y `mv` la nueva en su sitio (si algo falla antes del `mv`, la instalada sigue intacta).
  8. `echo "Instalada en /Applications/Taller.app (versión X)"` con la versión leída por `defaults read …/Contents/Info CFBundleShortVersionString`.
- [ ] **Step 2: Sintaxis.** Run: `bash -n scripts/install.sh` → sin salida.
- [ ] **Step 3: Taller abierta (Review Focus 1).** Con una Taller abierta (la de `build/debug`), Run: `scripts/install.sh; echo $?` → el mensaje de "está abierta", `1`, y `stat -f %m /Applications/Taller.app` igual que antes (o el fichero sigue sin existir).
- [ ] **Step 4: Build fallido (Review Focus 2).** Introducir temporalmente un error de sintaxis en `Taller/TallerApp.swift`, Run: `scripts/install.sh; echo $?` → mensaje de compilación fallida, `1`, `/Applications/Taller.app` sin cambios. Revertir con `git checkout Taller/TallerApp.swift`.
- [ ] **Step 5: Sin xcodegen (Review Focus 3).** Run: `PATH=/usr/bin:/bin scripts/install.sh; echo $?` → "Falta xcodegen…", `1`.
- [ ] **Step 6: Instalación real.** Con Taller cerrada, Run: `scripts/install.sh` → "Instalada en /Applications/Taller.app …"; `open -a /Applications/Taller.app` arranca y retoma las sesiones. (Pedir al usuario que la cierre si está abierta; no matar su proceso.)
- [ ] **Step 7: README.** Subsección con `scripts/install.sh`, qué hace en una línea y que no reemplaza una Taller abierta.
- [ ] **Step 8: Commit**

```bash
git add scripts/install.sh README.md
git commit -m "feat: script de instalación en /Applications"
```

### Task 3: Lista de comprobación manual

**Files:**
- Create: `docs/checklist-manual.md`
- Modify: `README.md` (una línea que la enlace, junto al registro de errores)

- [ ] **Step 1: Escribir la lista.** Cabecera de una frase (qué es y cuándo pasarla: tras cada ronda, con la app instalada por `scripts/install.sh`). Secciones, cada punto `- [ ]` con acción y resultado esperado, sacados de la tabla de atajos y la lista de funciones del README:
  - Sesiones y estado: ⌘N (recientes, `~/Desarrollo`, "Otra carpeta…"), dos sesiones en la misma carpeta (`· 2`), ⌘1…⌘9, ⌘W con confirmación si trabaja, reabrir Taller retoma conversaciones.
  - Hooks y avisos: pasa a "Necesitan tu atención" con "hace N min", notificación con la app en segundo plano, clic en la notificación abre la sesión, ⌘⇧A, insignia del Dock.
  - Terminal: ⌘F (↵, ⇧↵, ⌘G, esc), ⌘+ ⌘− ⌘0, ⌥ como Meta, ⌘D y ⌘[ ⌘], ⌘J (aparece, el clic cambia el foco, ocultar no la cierra, `exit` la cierra).
  - Prompts rápidos: ⌘K ofrece `/compact` `/clear` `/cost` y los de Ajustes; no aparecen con Claude Code cerrado.
  - Worktrees: crear (`ACME2-feat-x`, mismos argumentos), eliminar con cambios (se niega, sesión abierta), eliminar limpio.
  - Git: `●` al editar, `↑N` tras commit sin push.
  - Contexto y tokens: % en la barra superior y colores en 50/70/85; desglose en la ayuda.
  - Spotify: aviso de Automatización al "Conectar con Spotify"; clic en la tarjeta no quita el foco a la terminal; cerrar Spotify no lo relanza.
  - Ajustes y apariencia: oscura/clara/sistema; argumentos por repo se aplican al reabrir; "Mostrar en Finder" del registro.
  - Instalación: `scripts/install.sh` con Taller abierta avisa; cerrada instala.
- [ ] **Step 2: Enlazar desde el README** y comprobar con `grep -n checklist-manual README.md` → una línea.
- [ ] **Step 3: Commit**

```bash
git add docs/checklist-manual.md README.md
git commit -m "docs: lista de comprobación manual"
```
