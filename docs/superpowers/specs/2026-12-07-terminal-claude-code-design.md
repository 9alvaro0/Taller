# Terminal para Claude Code — diseño

Fecha: 2026-12-07 · Nombre provisional de la app: **Taller** (decisión mía, cambiable).
Bocetos de la interfaz: https://claude.ai/artifact/39y9DsZyDvFgxzh4uayDsi (opción A, prototipo clicable).

## 1. Intención y porqué

El usuario es desarrollador iOS y usaba Warp casi exclusivamente para ejecutar **Claude Code**. Su empresa no permite Warp (cuenta en la nube, telemetría e IA propia que envía datos fuera). Quiere una app suya que conserve lo que valoraba de Warp:

- una interfaz cuidada y agradable;
- tener **varias sesiones de Claude Code abiertas a la vez**, normalmente **una por repo**, y moverse entre ellas cómodamente. Su forma habitual es cambiar de una a otra a mano; a veces quiere dos lado a lado.

No necesita las funciones propias de Warp (IA integrada, bloques de comandos, autocompletado): la inteligencia la pone Claude Code.

**Éxito:** la usa a diario en lugar de Warp para trabajar con Claude Code en los repos de `~/Desarrollo/`, y nunca tiene que volver a la Terminal de macOS por algo que no funcione.

## 2. Objetivos, no objetivos y anti-objetivos

**Objetivos (v1)**
- Barra lateral de sesiones, cada una ligada a una carpeta de repo, con estado en vivo: *trabajando*, *esperando tu respuesta*, *listo*.
- Grupo "Necesitan tu atención" arriba con contador.
- Cambio rápido: ⌘1…⌘9, clic en la barra lateral y buscador ⌘K.
- Pantalla dividida en dos paneles (⌘D); al dividir, el segundo panel muestra la sesión que espera respuesta (si no hay, la siguiente).
- Barra superior con nombre del repo, rama, resumen de cambios de git (`+65 −9 · 3 ficheros`), estado y acciones (dividir, abrir en Xcode, abrir en Finder).
- Notificación de macOS cuando una sesión pasa a *esperando* o *listo* y la app no está en primer plano.
- Recordar las sesiones abiertas entre arranques.

**No objetivos (v1)**
- Reemplazar la Terminal de macOS como terminal de propósito general (se puede usar la shell, pero no se optimiza para ello).
- Rediseñar lo que se ve dentro de Claude Code: el área central es una terminal real que muestra su interfaz tal cual.
- Pestañas (opción B) y panel de tarjetas (opción C) de los bocetos.
- Temas claros o personalizables, SSH, perfiles, Windows/Linux, sincronización.
- Más de dos paneles a la vez.

**Anti-objetivos (fracaso aunque funcione)**
- Cualquier tráfico de red propio de la app: sin cuentas, sin telemetría, sin analítica, sin comprobación de actualizaciones, sin crash reporting remoto. La única red es la que haga el propio Claude Code. **Excepción aprobada (2026-12-07):** la portada del reproductor de Spotify, solo desde `*.scdn.co` (ver 6.9).
- Modificar en silencio la configuración global del usuario (`~/.claude/settings.json`, `.zshrc`, etc.).
- Que Claude Code funcione **peor** que en la Terminal de macOS: retraso al teclear, interfaz mal dibujada, pegar roto, ⇧↵ que no hace salto de línea, colores incorrectos.

## 3. Restricciones

- macOS, app nativa. Objetivo **macOS 14+** (`@Observable`, `NavigationSplitView`), coherente con su norma de código nuevo para iOS 17+.
- Swift y SwiftUI; AppKit donde haga falta (la vista de terminal es un `NSView`).
- Una única dependencia externa: **SwiftTerm** (MIT) por Swift Package Manager. El usuario no ve impedimento para usarla en la empresa; se da por aceptada.
- Uso personal: se compila y firma localmente con Xcode (equipo personal o firma ad hoc). Sin App Store, sin notarización obligatoria. Sin sandbox de App Sandbox (lanza procesos de shell arbitrarios).
- `claude` está en el PATH de la shell de login del usuario (en su máquina es un wrapper en `~/.local/bin/claude`). La app **no** debe asumir otra ruta.

## 4. Enfoques considerados

| Enfoque | A favor | En contra |
|---|---|---|
| **SwiftUI + SwiftTerm** (elegido) | Su lenguaje; ligera y nativa; la interfaz es SwiftUI normal | Solo macOS; renderizado sin GPU, algo menos rápido que Ghostty/Warp (suficiente para Claude Code) |
| Tauri/Electron + xterm.js | Motor de terminal más probado (VS Code); UI en React | Electron pesa, Tauri exige Rust; no se siente nativa |
| SwiftUI + libghostty | Mejor rendimiento y compatibilidad | API no estable para embeber, integración C/Zig, riesgo alto |

**Elegido por el usuario: SwiftUI + SwiftTerm.** Organización de la interfaz: opción A (barra lateral), con la pantalla dividida de la B como función.

## 5. Lo que decidió el usuario

- Terminal centrada en Claude Code, varias sesiones, una por repo.
- Interfaz de la opción A del lienzo de bocetos, tal como quedó en el rediseño: barra lateral con grupo de atención, iconos con iniciales por repo, línea de actividad, atajos; barra superior con git, estado y acciones; pantalla dividida; buscador ⌘K.
- SwiftUI + SwiftTerm.

## 6. Diseño

### 6.1 Arquitectura

```
TallerApp (SwiftUI)
├── SessionStore (@Observable)      lista de sesiones, selección, split, persistencia
│   └── Session (@Observable)       repo, PTY/proceso, estado, actividad, info git
├── TerminalHost (NSViewRepresentable sobre LocalProcessTerminalView de SwiftTerm)
├── HookServer                      socket Unix local que recibe eventos de los hooks
├── GitInspector                    rama y diff --shortstat por sesión
└── Notifier                        UNUserNotificationCenter
taller-hook (ejecutable CLI incluido en el bundle)
```

Cada `Session` es dueña de su vista de terminal y de su proceso, y **no se destruyen al cambiar de sesión** (se ocultan), para que Claude Code siga corriendo y el scrollback se conserve.

### 6.2 Arrancar una sesión

1. El usuario elige una carpeta (`NSOpenPanel`, empezando en `~/Desarrollo/`), o una reciente desde ⌘K o "Nueva sesión".
2. La app lanza en un PTY la shell de login del usuario (`$SHELL`, por defecto `/bin/zsh`) como **login + interactiva**, con `cwd` = carpeta del repo, ejecutando:
   `claude --settings <ruta-al-settings-de-taller.json>; exec $SHELL -l`
   Así hereda PATH, alias y el wrapper del usuario, y al salir de Claude Code queda una shell en el repo.
3. Variables de entorno añadidas: `TERM=xterm-256color`, `COLORTERM=truecolor`, `TALLER_SESSION_ID=<uuid>`, `TALLER_SOCKET=<ruta socket>`.

**Una sesión por carpeta.** Si el usuario elige una carpeta que ya tiene sesión, la app salta a esa sesión en lugar de abrir otra. Las sesiones se identifican internamente por UUID, pero la ruta es única.

**Restaurar tras reiniciar la app** (decisión mía, ajustable en Ajustes):
- Se guarda por sesión el `session_id` de Claude Code (llega en cada payload de hook) y si Claude Code seguía abierto al cerrar la app.
- Las sesiones restauradas aparecen en la barra lateral como "Sin abrir" y **se lanzan de forma perezosa** al seleccionarlas por primera vez (no se arrancan N procesos de golpe).
- Al lanzarla: si Claude Code seguía abierto, `claude --resume <session_id>`; si no hay `session_id`, `claude --continue`; si Claude Code ya estaba cerrado, solo la shell en el repo.

### 6.3 Estado de las sesiones (hooks de Claude Code)

El estado sale de los **hooks** de Claude Code, cargados solo para las sesiones de Taller mediante `--settings` (no se toca `~/.claude/settings.json`). El fichero de settings lo genera la app en `~/Library/Application Support/Taller/claude-settings.json` y registra `taller-hook <evento>` en:

| Hook | Estado resultante | Actividad mostrada |
|---|---|---|
| `SessionStart` | listo | "Lista" (guarda el `session_id`) |
| `UserPromptSubmit` | trabajando | "Pensando" + cronómetro desde ese momento |
| `PreToolUse` | trabajando | nombre de la herramienta y su objetivo (p. ej. "Bash · xcodebuild…", "Editando PedidosViewModel.swift") + cronómetro |
| `PostToolUse` | trabajando | se mantiene la actividad; refresca git (6.4) |
| `Notification` (petición de permiso o pregunta) | esperando tu respuesta | el mensaje de la notificación (p. ej. "Pide permiso para un comando") |
| `Stop` | listo | "Terminó hace N min" |

Reglas de la máquina de estados:
- **Salir de "esperando":** cualquier `PreToolUse`, `PostToolUse`, `UserPromptSubmit` o `Stop` posterior. Además, si el usuario pulsa una tecla en esa terminal mientras está esperando, pasa de forma provisional a "trabajando" (si no llega ningún evento en 5 s y no hay `Stop`, vuelve a "listo").
- **Recordatorio de inactividad:** el `Notification` que Claude Code envía tras un rato sin actividad ("esperando tu entrada") **no** cambia una sesión "lista" a "esperando" ni genera notificación. Se distingue por el tipo de notificación del payload si existe, y si no, por el mensaje.
- Eventos que llegan para un `session_id` distinto (p. ej. un subagente) se asignan a la sesión por `TALLER_SESSION_ID`, nunca por `session_id`.

`taller-hook` lee el JSON del hook por stdin, añade `TALLER_SESSION_ID` y el evento, y lo envía por el socket Unix. Si `TALLER_SESSION_ID` no existe (Claude Code lanzado fuera de Taller) sale sin hacer nada y **siempre** termina con código 0 y rápido, para no bloquear ni alterar nunca a Claude Code.

Estados de respaldo sin hooks: proceso vivo sin eventos → "listo"; proceso terminado → "Claude Code cerrado" (queda la shell).

**Verificado:** la versión instalada de Claude Code admite `--settings <fichero-o-json>`.
**Por verificar por el constructor (primera tarea):** que los hooks definidos ahí se **suman** a los del usuario en lugar de sustituirlos.
**Si los sustituyen — plan B, aprobado por el usuario:** la app ofrece en una pantalla propia añadir sus hooks a `~/.claude/settings.json`. Solo con su consentimiento explícito, fusionando sin borrar ni reordenar nada de lo existente (copia de seguridad previa), marcando sus entradas para reconocerlas, y con un botón en Ajustes para quitarlas. `taller-hook` ignora los eventos de Claude Code lanzado fuera de Taller (6.3), así que no afecta a otras terminales.

### 6.4 Información de git

`GitInspector` ejecuta, en el `cwd` de la sesión, `git rev-parse --abbrev-ref HEAD` y `git diff --shortstat HEAD` (cambios sin commitear frente a HEAD). Se refresca al seleccionar la sesión, tras cada `PostToolUse`/`Stop` y cada 10 s mientras la sesión está visible. Si la carpeta no es un repo, se ocultan rama y diff.

### 6.5 Interfaz

Sigue el prototipo A:

- **Barra lateral** (≈272 pt): buscador "Ir a sesión… ⌘K"; grupo "Necesitan tu atención (N)" solo si hay alguna; grupo "Sesiones" con el resto; pie con "Nueva sesión ⌘N" y Ajustes. Cada fila: icono con iniciales del repo y color estable derivado del nombre, nombre, rama (monoespaciada), punto de estado + línea de actividad, atajo ⌘n.
- **Grupo de atención:** solo sesiones en "esperando tu respuesta". Las "listas" se quedan en "Sesiones" con su línea "Terminó hace N min" (sí generan notificación si la app no está delante).
- **Numeración ⌘1…⌘9:** fija, por orden de creación de la sesión (reordenable arrastrando). **No** cambia cuando una sesión sube al grupo de atención, para no romper la memoria muscular; cada fila muestra siempre su número.
- **Barra superior**: nombre, rama, `+add −del · N ficheros`, píldora de estado, botones de icono (dividir ⌘D, abrir en Xcode, abrir en Finder) con tooltip y etiqueta accesible.
- **Área de terminal**: SwiftTerm a pantalla completa del panel, fuente JetBrains Mono (o SF Mono si no está instalada) a 13–14 pt, tema oscuro de la app.
- **Pantalla dividida**: dos paneles con una cabecera fina cada uno; el panel con foco lleva una línea de acento arriba. ⌘D abre o cierra; ⌘[ / ⌘] cambia el foco.
- **⌘K**: lista de sesiones con estado y atajo, más acciones (nueva sesión, dividir). Filtrado por texto.
- **Barra de uso de contexto**: **fuera de la v1** salvo que el constructor encuentre una fuente local fiable (por ejemplo, el JSON que recibe la `statusLine` de Claude Code). Si no hay dato, no se muestra.

Atajos: ⌘1…⌘9 sesiones, ⌘N nueva, ⌘K buscador, ⌘D dividir, ⌘W cerrar sesión (pide confirmación si está trabajando), ⌘F buscar en el scrollback si SwiftTerm lo permite sin esfuerzo.

### 6.6 Compatibilidad con Claude Code (crítico)

Debe funcionar al menos igual que en la Terminal de macOS:
- ⇧↵ inserta salto de línea en el prompt de Claude Code (mapear ⇧↵ a la secuencia que Claude Code espera; comprobar con `/terminal-setup`).
- Option como Meta configurable.
- Pegado con corchetes (bracketed paste), pegar texto largo sin cortes.
- Arrastrar ficheros a la terminal inserta su ruta entre comillas.
- Color de 24 bits, caracteres Unicode y anchos dobles correctos.
- Redimensionar la ventana o dividir pantalla reenvía el tamaño al PTY (SIGWINCH) sin romper la interfaz de Claude Code.
- Clics en URLs las abren en el navegador.

### 6.7 Persistencia

En `~/Library/Application Support/Taller/sessions.json`: lista de sesiones (ruta, orden, nombre visible) y si la pantalla estaba dividida. No se guarda el contenido de las terminales.

### 6.8 Notificaciones

Cuando una sesión pasa a *esperando* o *listo* y la app no está en primer plano (o la sesión no es visible), notificación local con el nombre del repo y la actividad. Al pulsarla se abre esa sesión. Se pueden desactivar en Ajustes.

### 6.9 Privacidad

Sin código de red en la app, salvo una excepción aprobada por el usuario: el reproductor de Spotify descarga la portada del disco desde `i.scdn.co` o `*.scdn.co` (lista blanca), sin cookies ni caché en disco (`Taller/Spotify/ArtworkLoader.swift`; diseño en `2026-12-07-reproductor-spotify-design.md`). El socket Unix tiene permisos 0600 y vive en el contenedor de Application Support del usuario. `taller-hook` solo habla con ese socket.

## 7. Pruebas

- Unitarias (Swift Testing): parseo de eventos de hook → transiciones de estado; parseo de `git diff --shortstat`; derivación de iniciales y color; persistencia.
- Manuales, con Claude Code real: lista de la sección 6.6 en cada una de las tres sesiones a la vez, más cambio rápido y pantalla dividida.

## 8. Qué queda para el constructor

- Estructura de módulos y nombres de tipos concretos.
- Cómo empaquetar `taller-hook` en el bundle (target de herramienta de línea de comandos copiado a `Contents/MacOS` o `Contents/Helpers`).
- Detalles de SwiftTerm: cómo ocultar/mostrar vistas sin perder estado, mapeo de teclas, búsqueda.
- Paleta exacta de colores y tipografía, tomando los bocetos como referencia.
- Verificar `--settings` (sección 6.3) y la fuente para el uso de contexto (6.5).

## 9. Decisiones mías (revisables)

- Nombre provisional "Taller".
- macOS 14+ como mínimo.
- Una sesión por carpeta; elegir una carpeta con sesión salta a ella.
- Restaurar con `claude --resume <session_id>` (o `--continue` / solo shell), lanzando cada sesión al seleccionarla por primera vez.
- Grupo de atención solo con "esperando"; numeración ⌘n fija por orden de creación.
- Máquina de estados de 6.3, incluido ignorar el recordatorio de inactividad y el paso provisional a "trabajando" al teclear.
- Hooks por `--settings` en lugar de tocar la configuración global.
- Notificaciones de macOS activadas por defecto.
- Barra de contexto fuera de la v1 si no hay dato local fiable.
- Máximo dos paneles.
