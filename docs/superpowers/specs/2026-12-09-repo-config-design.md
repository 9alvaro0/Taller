# Configuración del repo para colaborar

Fecha: 2026-12-09

> **Cambio posterior (mismo día): sin CI.** Mario decidió quitar el CI y seguir comprobando en
> local. Al probarlo, los runners de GitHub solo llegaban a Xcode 26.6 y la app se desarrolla con
> Xcode 27: fallaron un `switch` sobre `Bool?` en `GitChanges.swift` y el tipado del `body` de
> `RootView`, y además había que saltarse la validación del plugin de SwiftTerm. Todo lo que este
> documento dice de `ci.yml`, Dependabot, el badge y los checks obligatorios del ruleset **no se
> ha hecho**. La regla de `main` queda solo en: sin force-push y sin borrado.

## Por qué

Taller está en GitHub (`MarioB03/Taller`, público) y Álvaro (`9alvaro0`) ya manda PRs desde su
fork. El repo no tiene CI, ni protección en `main`, ni plantillas, ni descripción. Se quiere que
quede presentable y que una PR de fuera se pueda revisar y mergear con garantías sin trabajo manual.

## Objetivos

- Cada PR pasa sola los tests de `TallerCore` y compila la app.
- `main` no se puede romper por accidente (force-push, borrado, mergear con el CI en rojo).
- Quien llega al repo sabe cómo compilar, cómo proponer un cambio y qué formato lleva una PR.
- Mario sigue trabajando como hasta ahora: ramas locales y push directo a `main`.

## Fuera de alcance

- Licencia: no se añade ninguna hasta que Mario elija.
- Publicar releases y el appcast de Sparkle (es la v1.8, en `feat/actualizaciones-v1-8`).
- Firma y notarización en CI.
- Linter o formateador (SwiftLint, swift-format): no hay ninguno hoy y no se introduce aquí.
- Dar permisos de escritura a Álvaro: sigue con fork.

## Enfoques considerados

1. **PR obligatoria para todos, Mario incluido.** Máxima uniformidad, pero nadie puede aprobarle
   las PRs y le cambia el flujo actual. Descartado.
2. **Regla en `main` con bypass para el administrador** (elegido por Mario). Las PRs de fuera
   necesitan CI en verde; Mario puede seguir haciendo push directo.
3. **Sin reglas, solo CI informativo.** No impide mergear en rojo ni un force-push accidental.
   Descartado.

## Diseño

### Ficheros (rama `chore/repo-config`, desde `main`)

- `.github/workflows/ci.yml`: en `pull_request` y en `push` a `main`. Un job `test`
  (`swift test --package-path Packages/TallerCore`) y un job `build` (`brew install xcodegen`,
  `xcodegen generate`, `xcodebuild -scheme Taller build` en Debug, sin firma). Runner `macos-26`
  con el Xcode más reciente que traiga (Swift 6). Permisos `contents: read`, cancelación de
  ejecuciones antiguas de la misma PR.
- `.github/pull_request_template.md`: Por qué / Cambio / Verificación, el formato que ya usa
  Álvaro, con recordatorio de la lista de comprobación manual.
- `.github/ISSUE_TEMPLATE/`: `bug.yml`, `propuesta.yml` y `config.yml` (sin issues en blanco).
- `.github/CODEOWNERS`: `* @MarioB03`.
- `.github/dependabot.yml`: solo `github-actions`, semanal.
- `CONTRIBUTING.md`: requisitos, compilar, tests, dónde va la lógica (`TallerCore`, testeada) y
  dónde la UI, estilo de commits (`feat:`, `fix:`…), flujo fork → rama → PR.
- `README.md`: badge de CI y sección corta "Contribuir" que enlaza a `CONTRIBUTING.md`.

Todo en español, como el resto del repo.

### Ajustes de GitHub (con `gh`, al final y tras enseñar la lista)

- Descripción: "App nativa de macOS para lanzar y gestionar varias sesiones de Claude Code a la vez".
- Topics: `macos`, `swiftui`, `swift`, `claude-code`, `terminal`.
- Borrar la rama al mergear; proponer actualizar la rama de la PR.
- Desactivar Projects (no se usa). Issues se queda.
- Ruleset en `main`: sin force-push, sin borrado, checks `test` y `build` obligatorios para
  mergear una PR. Bypass para el rol de administrador del repo.
- El ruleset se crea después de que el CI haya corrido una vez en verde, para que los nombres
  de los checks existan.

## Decisiones de quien escribe (no de Mario)

- Dos jobs separados en vez de uno, para ver de un vistazo si falla la lógica o la compilación.
- No se exige aprobación de review en el ruleset: con un solo mantenedor no aporta.
- Dependabot solo para actions; las dependencias de SwiftPM se suben a mano.
