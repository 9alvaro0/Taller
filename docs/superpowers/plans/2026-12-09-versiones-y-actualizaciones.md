# Versiones y actualizaciones (v1.8) Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Publicar versiones de Taller con un comando y que las instalaciones existentes se actualicen solas con Sparkle.

**Architecture:** Sparkle 2 embebido en la app (controlador estándar, appcast servido como fichero de la última release de GitHub). Un script local `release.sh` compila, firma con EdDSA y publica la release; `get.sh` instala la última release sin Xcode.

**Tech Stack:** Swift 6 / SwiftUI, XcodeGen, Sparkle 2 (SwiftPM), bash, `gh`.

**Spec:** `docs/superpowers/specs/2026-12-09-versiones-y-actualizaciones-design.md`

## Global Constraints

- Rama `feat/actualizaciones-v1-8`. Commits sin trailer de autoría de IA.
- macOS 14+, Swift 6, firma ad hoc (`CODE_SIGN_IDENTITY: "-"`); no cambiar `PRODUCT_BUNDLE_IDENTIFIER`.
- `SUFeedURL`: `https://github.com/MarioB03/Taller/releases/latest/download/appcast.xml`
- Descarga: `https://github.com/MarioB03/Taller/releases/download/v<versión>/Taller.zip`; el fichero se llama siempre `Taller.zip`.
- `SUEnableAutomaticChecks: YES`, `SUAllowsAutomaticUpdates: NO`.
- `project.yml` queda en `MARKETING_VERSION: "1.7"`, `CURRENT_PROJECT_VERSION: "7"`; `release.sh` pone la versión pedida y suma 1 al build.
- La clave privada nunca entra en el repo. Nada de `git push`, cambio de visibilidad ni release sin confirmación del usuario en ese momento.
- Textos de interfaz y mensajes de scripts en español.
- `project.yml`, Swift y plists se editan con Edit/Write, no con heredocs.

## Review Focus

1. `get.sh` cuando aún no hay ninguna release (404): mensaje claro y salida ≠ 0, sin tocar la app instalada.
2. `get.sh` o `release.sh` con Taller abierta: `get.sh` avisa y no pisa nada; `release.sh` no depende de ello.
3. `release.sh` con versión no mayor que la actual (`1.8` → `1.8`, `1.10` frente a `1.9`): rechaza `1.8`, acepta `1.10` (comparación por componentes, no de texto).
4. `release.sh` sin clave en el llavero o sin `gh` autenticado: falla en las comprobaciones, antes de cambiar `project.yml`.
5. Comprobación de actualizaciones sin red: la automática no muestra nada; la manual muestra el error estándar de Sparkle y la app sigue funcionando.

---

### Task 1: Sparkle en la app

**Files:**
- Modify: `project.yml`
- Create: `Taller/Model/UpdaterModel.swift`
- Modify: `Taller/TallerApp.swift` (crear el modelo, pasarlo a `TallerCommands` y `SettingsView`; `CommandGroup(after: .appInfo)`)
- Modify: `Taller/UI/SettingsView.swift` (primera sección)
- Create: `Packages/TallerCore/Sources/TallerCore/AppVersion.swift`
- Test: `Packages/TallerCore/Tests/TallerCoreTests/AppVersionTests.swift`

**Interfaces:**
- Produces: `AppVersion.text(short: String?, build: String?) -> String`; build setting `SPARKLE_PUBLIC_KEY` (lo consumen Tasks 2 y 5); `UpdaterModel`.

- [ ] **Step 1: Test que falla** (framework de tests: el que ya use `TallerCoreTests`)

```swift
AppVersion.text(short: "1.8", build: "8") == "Versión 1.8 (8)"
AppVersion.text(short: "1.8", build: nil) == "Versión 1.8"
AppVersion.text(short: nil, build: nil) == "Versión desconocida"
```

- [ ] **Step 2:** `swift test --package-path Packages/TallerCore --filter AppVersion` → FAIL (no existe `AppVersion`).
- [ ] **Step 3:** Implementar `public enum AppVersion { public static func text(short: String?, build: String?) -> String }`.
- [ ] **Step 4:** mismo comando → PASS.
- [ ] **Step 5: `project.yml`**
  - `options.developmentLanguage: es`
  - `packages.Sparkle`: `url: https://github.com/sparkle-project/Sparkle`, `from:` la 2.x estable más reciente.
  - `settings.base`: `MARKETING_VERSION: "1.7"`, `CURRENT_PROJECT_VERSION: "7"`, `SPARKLE_PUBLIC_KEY: ""`.
  - Target `Taller`: dependencia `package: Sparkle, product: Sparkle`; en `info.properties`: `SUFeedURL` (valor de Global Constraints), `SUPublicEDKey: $(SPARKLE_PUBLIC_KEY)`, `SUEnableAutomaticChecks: true`, `SUAllowsAutomaticUpdates: false`.
- [ ] **Step 6: `UpdaterModel`**

```swift
@MainActor @Observable
final class UpdaterModel {
    init()                                  // SPUStandardUpdaterController(startingUpdater: true, ...)
    private(set) var canCheckForUpdates: Bool   // KVO/Combine sobre updater.canCheckForUpdates
    var automaticallyChecks: Bool               // lee y escribe updater.automaticallyChecksForUpdates
    func checkForUpdates()
    static var versionText: String              // AppVersion.text con las claves del Bundle principal
}
```

- [ ] **Step 7: Menú y Ajustes**
  - `CommandGroup(after: .appInfo)`: `Button("Buscar actualizaciones…")`, `.disabled(!updater.canCheckForUpdates)`.
  - `SettingsView`, primera sección: `Toggle("Buscar actualizaciones automáticamente", …)` y `LabeledContent` con `UpdaterModel.versionText` y un botón `Buscar ahora`.
- [ ] **Step 8:** `xcodegen generate && xcodebuild -project Taller.xcodeproj -scheme Taller build -quiet` → sin errores; `swift test --package-path Packages/TallerCore` → todo PASS.
- [ ] **Step 9:** Commit `feat: Sparkle en la app, menú Buscar actualizaciones y versión en Ajustes`.

### Task 2: Prueba de punta a punta en local (firma ad hoc)

No deja ficheros en el repo; todo en el directorio temporal de la sesión. Si falla, parar y volver al diseño.

**Interfaces:**
- Consumes: `SPARKLE_PUBLIC_KEY`; herramientas de Sparkle en `<derivedData>/SourcePackages/artifacts/sparkle/Sparkle/bin/` (`generate_keys`, `generate_appcast`).

- [ ] **Step 1:** Clave de prueba: `generate_keys --account taller-prueba` (llavero; avisar al usuario de que puede salir un diálogo). Apuntar la pública.
- [ ] **Step 2:** Compilar dos Release con `SPARKLE_PUBLIC_KEY=<pública de prueba>`: A con `MARKETING_VERSION=0.1 CURRENT_PROJECT_VERSION=1`, B con `0.2` / `2` (sobrescritos en la línea de `xcodebuild`).
- [ ] **Step 3:** `ditto -c -k --keepParent` de B a `Taller.zip`; `generate_appcast --account taller-prueba` sobre su carpeta, con URL `file://`.
- [ ] **Step 4:** Instalar A en una carpeta temporal, `defaults write local.taller.app SUFeedURL file://…/appcast.xml`, abrirla y pulsar *Buscar actualizaciones…*.
- [ ] **Step 5:** Esperado: aviso en español con la 0.2, sin casilla de instalación automática; *Instalar* sustituye y reabre; Ajustes muestra `Versión 0.2 (2)`; `codesign --verify --deep` de la app resultante sin errores.
- [ ] **Step 6:** Limpieza: `defaults delete local.taller.app SUFeedURL`, borrar la clave `taller-prueba` del llavero y la carpeta temporal.

### Task 3: `scripts/release.sh` y `scripts/get.sh`

**Files:**
- Create: `scripts/release.sh`, `scripts/get.sh` (ejecutables)
- Modify: `scripts/install.sh` solo si hace falta compartir algo; `get.sh` debe ser autónomo (se ejecuta con `curl | bash`).

**Interfaces:**
- `scripts/release.sh <versión> [--notas <fichero>] [--dry-run] [--reanudar]`
- `scripts/get.sh` — respeta `TALLER_INSTALL_DIR` (como `install.sh`) y `TALLER_ZIP_URL` (solo para pruebas; por defecto `https://github.com/MarioB03/Taller/releases/latest/download/Taller.zip`).

- [ ] **Step 1: `release.sh`**, pasos 1 a 8 del diseño en ese orden, `set -euo pipefail`:
  - Comprobaciones (todas antes de tocar nada): rama `main`, árbol limpio, `git fetch` y sin diferencias con `origin/main`, `gh auth status`, no existe `v<versión>` ni en local ni en remoto, versión mayor que la actual comparando por componentes numéricos, `generate_keys -p` devuelve la pública y coincide con `SPARKLE_PUBLIC_KEY` de `project.yml`.
  - Edita `MARKETING_VERSION` y `CURRENT_PROJECT_VERSION` (+1) en `project.yml`.
  - Tests, `xcodegen generate`, Release en `build/release` (mismo mensaje del plugin de SwiftTerm que `install.sh`).
  - `build/dist/Taller.zip` con `ditto -c -k --keepParent`; `generate_appcast` con `--download-url-prefix https://github.com/MarioB03/Taller/releases/download/v<versión>/` y las notas embebidas.
  - Notas: asuntos de commits `feat:`/`fix:` desde el tag anterior (desde el primer commit si no hay tag), sin el prefijo, como lista; o el fichero de `--notas`. Las mismas notas van a `gh release create --notes-file`.
  - Commit `release: <versión>`, `git push origin main`, `gh release create v<versión> --target main --title "Taller <versión>" build/dist/Taller.zip build/dist/appcast.xml`, `git fetch --tags`.
  - `--dry-run`: hace todo hasta el appcast, enseña las notas y restaura `project.yml`; no hace commit ni push ni release.
  - `--reanudar`: exige que `project.yml` ya esté en `<versión>` y commiteado; salta la edición y el commit, repite compilación, zip, appcast y release.
- [ ] **Step 2: `get.sh`**: descarga a un temporal con `curl -fL`; si falla (404, sin red) → `No se ha podido descargar Taller (¿hay alguna versión publicada?)` y salida 1. Descomprime con `ditto -x -k`; comprueba que hay `Taller.app`; mismas reglas de destino, `fail_if_running` y sustitución por *staging* que `install.sh`; imprime `Instalada en <ruta> (versión X)`.
- [ ] **Step 3: Verificar `get.sh`** con el zip de la Task 2 o uno nuevo: `TALLER_ZIP_URL=file://… TALLER_INSTALL_DIR=<tmp> scripts/get.sh` → instala; con URL inexistente → mensaje y salida 1, carpeta intacta.
- [ ] **Step 4: Verificar comprobaciones de `release.sh`** en la rama (no es `main`) → falla en la primera comprobación sin tocar `project.yml` (`git status` limpio). La comparación de versiones se extrae a una función y se prueba a mano: `1.8` frente a `1.8` rechaza, `1.10` frente a `1.9` acepta, `2.0` frente a `1.9` acepta, `1.7` frente a `1.8` rechaza. El `--dry-run` completo se hace en la Task 5, ya en `main`.
- [ ] **Step 5:** `bash -n` de los dos scripts; commit `feat: scripts para publicar versiones e instalar sin Xcode`.

### Task 4: README y lista de comprobación

**Files:**
- Modify: `README.md`, `docs/checklist-manual.md`

- [ ] **Step 1: README**: "Instalar" con la línea de `get.sh` primero y la nota de actualizaciones automáticas; "Compilar"/`install.sh` bajo "Desarrollo"; sección "Publicar una versión" (`scripts/release.sh 1.9`, `--dry-run`, `--notas`, `--reanudar`, la clave en el llavero y su copia de seguridad, limitaciones conocidas del diseño).
- [ ] **Step 2: Checklist**: *Buscar actualizaciones…* responde; Ajustes muestra la versión; interruptor de comprobación automática persiste; tras actualizar, las sesiones se retoman.
- [ ] **Step 3:** Commit `docs: instalación con get.sh y cómo publicar una versión`.

### Task 5: Clave, repo público y release 1.8 (con el usuario, confirmando cada paso)

- [ ] **Step 1:** `generate_keys` (clave real, llavero del usuario); pública en `SPARKLE_PUBLIC_KEY` de `project.yml`; commit. Recordar al usuario la copia con `generate_keys -x <fichero>` fuera del repo.
- [ ] **Step 2:** Merge de la rama a `main` (como los merges anteriores: `Merge feat/actualizaciones-v1-8: …`).
- [ ] **Step 3:** Repaso antes de publicar el repo: `git log -p --all` y ficheros seguidos, buscando credenciales, tokens, correos, rutas internas y "mercadona" (sin distinguir mayúsculas). Enseñar al usuario lo encontrado.
- [ ] **Step 4:** Con su sí: `git push origin main`, `gh repo edit MarioB03/Taller --visibility public --accept-visibility-change-consequences`.
- [ ] **Step 5:** `scripts/release.sh 1.8 --dry-run`, enseñar las notas; con su sí, `scripts/release.sh 1.8`.
- [ ] **Step 6:** Comprobar: `curl -fsIL` del `appcast.xml` y del zip en `releases/latest/download/` → 200; `get.sh` real en una carpeta temporal instala la 1.8.
