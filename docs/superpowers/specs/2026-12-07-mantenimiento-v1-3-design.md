# Mantenimiento v1.3 (bloque 3) — diseño corto

Fecha: 2026-12-07 · Rama: `feat/mantenimiento-v1-3`

## Por qué

Las funciones nuevas que vienen después (resumen en la barra lateral, avisos de contexto, uso del
día, panel de cambios, reanudar conversaciones, barra de menús) se apoyan en `AppModel`, que ya
tiene ~700 líneas y mezcla hooks, git, tokens, worktrees, shell auxiliar, Dock y ajustes. Antes de
crecer, conviene ordenarlo. Además, la v1.1 y la v1.2 se mergearon sin probar a mano y la app no
se instala en `/Applications`, así que no se usa a diario y los fallos tardan en salir.

## Objetivos

1. **Partir `AppModel`** en piezas por tema, sin cambiar ningún comportamiento.
2. **`scripts/install.sh`**: compilar en Release e instalar en `/Applications`.
3. **`docs/checklist-manual.md`**: qué probar a mano tras cada ronda.

## No objetivos

- Ninguna función nueva ni cambio visible en la app.
- No se mueve lógica a `TallerCore` salvo que caiga sola al partir (la lógica pura ya vive allí).
- Sin firma con Developer ID ni notarización: sigue siendo firma ad hoc.

## Anti-objetivos

- Que algo deje de funcionar igual que antes (hooks, estado, worktrees, ⌘J, tokens, git, Dock).
- Código de red, cuentas o telemetría (requisito duro de la app).
- Que el script machaque una `Taller.app` en ejecución o borre datos de `~/Library/Application Support/Taller`.

## Enfoques considerados

- **Extensiones de `AppModel` en ficheros separados** (`AppModel+Hooks.swift`, `+Git`, `+Usage`,
  `+Worktrees`, `+AuxShell`, `+Dock`, `+Settings`). Mínimo riesgo: el estado y la API pública no
  cambian, las vistas no se tocan. Limitación: las propiedades almacenadas siguen en el fichero
  principal (las extensiones no pueden tenerlas), y el tipo sigue siendo uno solo.
- **Servicios separados** (`GitMonitor`, `UsageMonitor`, `HookCoordinator`…) que `AppModel` posee
  y a los que delega. Mejor separación y más testeable, pero cambia flujos (quién escribe en
  `SessionModel`, orden de actualizaciones) y es donde se cuelan regresiones.
- **Elegido: extensiones por tema.** Al leer el código, el estado propio de git y del transcript
  (lectores, banderas de "en curso") ya vive en `SessionModel`, no en `AppModel`, así que no hay
  nada que justifique tipos nuevos todavía. Si el bloque 2 añade estado propio (p. ej. el uso del
  día), ese será el momento de sacarlo a un tipo `@MainActor` que `AppModel` posea.

## Decisiones

- **Comprobación del refactor:** `swift test --package-path Packages/TallerCore` y
  `xcodebuild … build` deben pasar antes y después; además una pasada de la checklist manual.
- **`install.sh`:** `set -euo pipefail`; `xcodegen generate`; `xcodebuild -configuration Release`
  con `-derivedDataPath build/release`; si `pgrep -x Taller` encuentra la app abierta, avisa y sale
  sin copiar; si no, sustituye `/Applications/Taller.app` (con `ditto`), o `~/Applications/Taller.app`
  si `/Applications` no es escribible (usuario sin permisos de administrador, decidido con el
  usuario tras probarlo en el portátil del trabajo). No usa `sudo`. Mensajes en
  español. Se documenta en el README.
- **Checklist:** un fichero con secciones por área (sesiones y estado, hooks y notificaciones,
  terminal y ⌘F/⌘J, worktrees, git, contexto/tokens, Dock, Spotify, ajustes y apariencia), casillas
  `- [ ]`, e incluye lo pendiente de la v1.2 y de Spotify. Se enlaza desde el README.

## Lo que queda a criterio de quien implemente

- El corte exacto de cada extensión y los nombres de los tipos auxiliares.
- Si `startLoops()` se reparte entre los temas o queda como orquestador.
