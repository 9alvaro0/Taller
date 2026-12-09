# Taller

App nativa de macOS (SwiftUI) para lanzar y gestionar varias sesiones de Claude Code a la vez.

## Instalar

Con macOS 14 o superior, en la Terminal:

```sh
curl -fsSL https://raw.githubusercontent.com/MarioB03/Taller/main/scripts/get.sh | bash
```

Descarga la última versión y la deja en `/Applications/Taller.app`, o en `~/Applications/Taller.app`
si tu usuario no puede escribir en `/Applications` (no es administrador). No hace falta Xcode.

### Actualizaciones

Taller comprueba sola si hay versión nueva y avisa con las novedades; también desde
*Taller › Buscar actualizaciones…*. Nunca se instala sola: al actualizar se reabre, y las
sesiones se retoman como al reabrirla a mano. Se desactiva en Ajustes › *Buscar actualizaciones
automáticamente*.

- La app no está firmada con una cuenta de desarrollador de Apple, sino con un certificado propio
  que es siempre el mismo: macOS conserva el permiso de Spotify o Música entre actualizaciones.
  Solo lo vuelve a pedir una vez, en la primera versión firmada así.
- Si la instaló un administrador en `/Applications` y la usa otro usuario, actualizar pide
  credenciales de administrador.

## Desarrollo

Requisitos: Xcode (con Swift 6) y [XcodeGen](https://github.com/yonaskolb/XcodeGen)
(`brew install xcodegen`).

```sh
xcodegen generate
xcodebuild -project Taller.xcodeproj -scheme Taller build
```

O abrir `Taller.xcodeproj` en Xcode y ejecutar el esquema `Taller`.

Tests de la lógica: `swift test --package-path Packages/TallerCore`.

### Instalar desde el código

```sh
scripts/install.sh
```

Compila en Release y sustituye la Taller instalada (mismas carpetas que arriba). Si Taller está
abierta, avisa y no toca nada; si la compilación falla, la versión instalada se queda como estaba.

Después de cada ronda de cambios, pasa la [lista de comprobación manual](docs/checklist-manual.md).

### Publicar una versión

El trabajo se junta en la rama `develop`; `main` es lo publicado. Para sacar una versión se lleva
`develop` a `main` y se publica desde ahí:

```sh
git checkout main && git pull
git merge develop
git push
scripts/release.sh 1.9
```

Al terminar, el script deja `develop` al nivel de `main` para seguir trabajando sobre la versión
recién publicada.

`release.sh`, desde `main`, limpio y al día: sube la versión en `project.yml`, pasa los tests, compila en Release
(universal), firma la actualización y crea la release en GitHub con `Taller.zip` y `appcast.xml`.
Quien tiene Taller instalada la recibe sola.

- `--dry-run` lo hace todo menos el commit, el push y la release: sirve para ver las notas.
- Las notas salen de los commits `feat:` y `fix:` desde la versión anterior; `--notas fichero.md`
  usa las tuyas (una lista con `- `).
- Si falla al crear la release con la versión ya subida a `main`: `scripts/release.sh 1.9 --reanudar`.

Las actualizaciones van firmadas con una clave EdDSA de [Sparkle](https://sparkle-project.org): la
pública está en `project.yml` (`SPARKLE_PUBLIC_KEY`) y la privada, en el llavero de quien publica
(se creó con `generate_keys`, que viene con el paquete de Sparkle). Guarda una copia fuera del
repo (`generate_keys -x fichero`): si se pierde, las instalaciones existentes no aceptan más
actualizaciones y hay que reinstalar con la orden de arriba.

La app se firma con un certificado autofirmado, `Taller (firma local)`, que vive en el llavero de
quien publica. Siempre debe ser el mismo: con otro, macOS ve una app distinta y vuelve a pedir los
permisos de Automatización a quien actualice. Se crea una vez y deja una copia con contraseña:

```sh
scripts/crear-certificado.sh ~/taller-firma.p12
```

Guarda esa copia junto a la de la clave de Sparkle, nunca en el repo. En otro Mac:
`scripts/crear-certificado.sh --importar ~/taller-firma.p12`. `release.sh` no publica sin el
certificado; `install.sh` lo usa si lo tienes y, si no, deja la firma ad-hoc de Xcode.

## Atajos y funciones

| Atajo | Qué hace |
|---|---|
| ⌘N | Nueva sesión: buscador con tus recientes y las subcarpetas de la carpeta de proyectos elegida en Ajustes (por defecto `~/Desarrollo`; ↵ abre, ⌘↵ en un worktree, → y ← despliegan y pliegan una carpeta que no es un repo, escribir busca también los repos de más adentro, "Otra carpeta…" abre el Finder) |
| ⌘1…⌘9 | Ir a la sesión N |
| ⌘K | Buscador de sesiones y acciones |
| ⌘⇧A | Ir a la siguiente sesión que espera tu respuesta |
| ⌘D | Dividir pantalla (⌘[ ⌘] o ⌘⌥← ⌘⌥→ cambian de panel) |
| ⌘J | Mostrar u ocultar una shell en la carpeta de la sesión, debajo de Claude Code |
| ⌘⇧D | Mostrar u ocultar el panel de cambios de la sesión con foco |
| ⌘⇧R | Retomar una conversación antigua de la carpeta de la sesión con foco |
| ⌘⇧U | Estadísticas (otra vez para volver a las sesiones): uso de Claude Code por días, horas, proyectos, modelos y herramientas |
| ⌘F | Buscar en el scrollback de la terminal con foco (↵ / ⌘G más arriba, ⇧↵ / ⌘⇧G más abajo, esc cierra) |
| ⌘+ ⌘− ⌘0 | Tamaño del texto de las terminales |
| ⌘clic | Abrir la ruta o la URL que hay bajo el puntero en una terminal (con ⌘ pulsado se subraya) |
| ⌘W | Cerrar la sesión con foco |

- **Repos a varios niveles (⌘N)**: si tus repos no cuelgan directamente de la carpeta de
  proyectos (`Empresa/iOS/Apps/tienda`), con el buscador vacío → despliega la carpeta resaltada
  y ← la pliega o sube a la que la contiene; ↵ abre la sesión en la carpeta resaltada, sea o no
  un repo. Al escribir salen además, bajo *Más adentro*, los repos que coincidan por nombre,
  ruta o rama. Esa búsqueda se hace una vez al empezar a escribir: baja hasta 6 niveles, no
  entra en un repo ni en carpetas ocultas, paquetes, `node_modules`, `Pods`, `build` y
  parecidas, y no sigue symlinks. Todo es de solo lectura.
- **Proyectos en la barra lateral**: debajo de las sesiones, una sección con la ruta de la
  carpeta de proyectos (`~/Desarrollo`) que se despliega con un clic y enseña el mismo árbol de
  ⌘N. Un clic despliega o pliega una carpeta; doble clic sobre un repo abre una sesión nueva ahí,
  igual que el botón + que sale al pasar el ratón o clic derecho › *Nueva sesión aquí* (también
  en una carpeta que no es un repo). Un repo con sesión abierta lleva un punto y un clic va a
  ella. Viene plegada y así no lee nada del disco; cada nivel se lista al abrirlo y se pone al
  día al volver a abrirlo o al volver a Taller. Solo lectura.
- **Varias sesiones del mismo proyecto**: ⌘N sobre una carpeta que ya tiene sesión abre otra en la
  misma carpeta; en la barra lateral salen como `ACME2`, `ACME2 · 2`… Al reabrir Taller cada una
  retoma su conversación; una que comparte carpeta y no tiene conversación guardada empieza de cero.
- **Renombrar**: clic derecho en una sesión › *Renombrar…* (o menú Sesión) le da un nombre
  propio en la barra lateral, los menús y los avisos; vacío vuelve al de la carpeta. La ayuda de
  la fila sigue diciendo la carpeta.
- **Grupo "Necesitan tu atención"**: cada sesión muestra desde cuándo espera ("· hace 4 min").
  También entra una sesión cuyo turno ha fallado por un error de la API (límite de uso,
  autenticación…), con el motivo y su aviso.
- **Permisos sin ir a la terminal**: cuando Claude Code pide permiso para una herramienta, la
  fila de la sesión dice qué pide (`Bash · git push`) y trae *Permitir* y *Denegar*; el aviso del
  sistema, los mismos botones. Taller escribe en la terminal lo que pulsarías tú: ↵ (la opción
  "Yes" del diálogo, solo esta vez) o Esc ("No"). Cada botón responde solo a su petición: si ya la
  contestaste en la terminal o llegó otra, no hace nada, y el aviso se retira solo. El comando
  solo se enseña si no hay duda de que es el que pide permiso (con varias herramientas a la vez,
  sale el texto de Claude Code). Sin botones, y hay que ir a la terminal: para "Yes, and don't ask
  again", para aprobar un plan o responder una pregunta (ahí ↵ haría otra cosa) y si pulsaste una
  tecla en la terminal desde que empezó la herramienta (el aviso podría ser de un diálogo ya
  contestado).
- **Compactando**: mientras Claude Code compacta la conversación (`/compact` o automático), la
  sesión lo dice en vez de "Pensando", y el % de contexto se actualiza al terminar.
- **Argumentos por repo**: clic derecho en una sesión › *Argumentos de Claude Code…* (p. ej.
  `--model opus`). Se añaden tal cual a la orden `claude` y se aplican la próxima vez que se abra.
- **Contexto**: la barra superior muestra el % de la ventana de contexto que ocupa la
  conversación, en amarillo desde el 50 %, naranja desde el 70 % y rojo desde el 85 %; desde el
  70 % también sale en la fila de la barra lateral. La ayuda da el desglose de tokens (entrada,
  salida, caché). Se lee del transcript local de Claude Code, solo lectura. La ventana (200k o 1M)
  se elige en Ajustes; si una conversación pasa de 200k se cuenta sobre 1M.
  Desde el 70 % ese chip es un menú: *Compactar* (`/compact`) y, desde el 85 %, *Guardar un
  handoff* (`/handoff`, si tienes esa skill u orden en `~/.claude`) y *Empezar conversación nueva*
  (`/clear`, pide confirmación).
- **Tema de la sesión**: debajo del nombre, el título que Claude Code le pone a la conversación
  o, si aún no tiene, tu último prompt. La ayuda de la fila muestra los dos completos.
- **Uso del día**: en el pie de la barra lateral, `Hoy 3,4 M` son los tokens nuevos (entrada,
  salida y caché escrita) de Claude Code desde las 00:00, también lo lanzado fuera de Taller y los
  subagentes. La ayuda da el desglose y los proyectos con más uso. Se lee de `~/.claude/projects`,
  solo lectura. Un clic abre las Estadísticas.
- **Estadísticas (⌘⇧U, menú Ver, ⌘K, clic en `Hoy N` o la barra de menús)**: ocupan la zona de
  las terminales (que siguen vivas debajo; Esc, la ✕, ⌘⇧U o elegir una sesión vuelven a ellas)
  con el uso de Claude Code en este Mac (también fuera de Taller y los subagentes) para
  Hoy, 7 días, 30 días o el último año: tokens nuevos frente al periodo anterior hasta la misma
  hora, caché leída, prompts, conversaciones, tiempo con Claude trabajando y parte de subagentes;
  heatmap del último año con rachas y día récord; barras por hora, día o mes; a qué horas
  trabajas (últimos 90 días); reparto por proyecto, modelo y herramienta; el bloque de 5 h en
  curso; y las conversaciones más grandes (doble clic la retoma en una sesión). Todo sale de
  `~/.claude/projects`, solo lectura y sin red; la primera vez tarda unos segundos en leerlo y
  luego solo lee lo añadido. Lo leído se guarda en
  `~/Library/Application Support/Taller/usage-stats-cache.plist` (nunca en `~/.claude`), así que
  al volver a abrir Taller las cifras salen al momento; borrarla solo hace que se lea todo otra
  vez. Algunas cifras son aproximadas:
  - *Proyecto*: la carpeta donde se abrió la conversación, aunque Claude haga `cd` después.
  - *Claude trabajando*: de cada prompt al último mensaje de Claude antes del siguiente prompt,
    cortando en huecos de más de 10 min sin mensajes (esperas de permisos, pausas).
  - *Bloque de 5 h*: como ccusage, empieza en la hora en punto del primer mensaje sin bloque
    activo; no es el límite oficial del plan.
- **Dock**: el icono muestra cuántas sesiones esperan tu respuesta.
- **Barra de menús**: un icono de terminal (relleno y con el número cuando alguna sesión espera
  tu respuesta). Su menú lista las sesiones, las que esperan primero, con lo que hace cada una;
  elegir una trae la ventana delante y va a ella. También *Nueva sesión…*, *Mostrar Taller*, el
  uso del día, *Estadísticas…* y *Salir*. Se quita en Ajustes › *Mostrar icono en la barra de menús*.
- **Git**: junto a la rama, `●` si hay cambios sin commitear y `↑2 ↓1` con los commits por subir y
  por bajar respecto a la rama remota (sin `fetch`: con lo que git ya sabe).
- **Retomar conversaciones (⌘⇧R, ⌘K o clic derecho › *Retomar otra conversación…*)**: lista
  las conversaciones guardadas de la carpeta de la sesión (título y último prompt, de la más
  reciente a la más antigua) y abre la elegida en una sesión nueva con `claude --resume`. Si ya
  está abierta en otra sesión, va a ella. Se lee de `~/.claude/projects`, solo lectura.
- **Panel de cambios (⌘⇧D, o clic en `+N −M · K ficheros`)**: a la derecha, los ficheros sin
  commitear de la sesión con foco respecto a `HEAD` y el diff del elegido. Sigue al foco y se
  actualiza cuando cambia el estado de git de la sesión (↻ para forzarlo). Solo para mirar: no
  hace stage, commit ni descarta. Doble clic abre el fichero; clic derecho › Mostrar en Finder.
  Los renombres salen como borrado + nuevo; diffs de más de 3 000 líneas o 512 KB se cortan.
- **Shell auxiliar (⌘J)**: una shell normal en la carpeta de la sesión, debajo de Claude Code,
  para tests o git. Ocultarla no la cierra; se cierra con la sesión o con `exit`. Un clic elige
  qué terminal tiene el teclado.
- **Rutas y URL en la terminal (⌘clic)**: con ⌘ pulsado, la ruta o la URL bajo el puntero se
  subraya y un clic la abre. Las rutas relativas (`Sources/App.swift`) se buscan en la carpeta de
  la sesión, o en la que diga la shell si la anuncia con OSC 7; solo las que existen son enlaces,
  y hacen falta una `/` o un `~` para que se detecten (`App.swift:42` a secas no). Con línea
  (`Sources/App.swift:42` o `:42:7`), el fichero se abre en esa línea si tu editor por defecto
  para ese tipo es VS Code (o VSCodium o Cursor), Zed, Xcode, IntelliJ IDEA o Android Studio; con
  otro editor se abre sin la línea. Un clic nunca ejecuta nada: solo se abren texto, código e imágenes
  (la misma regla que en el panel de cambios); ejecutables, scripts, `.app`, carpetas y tipos
  desconocidos se señalan en Finder. Las URL `http(s)` y `mailto` van a su aplicación; otros
  esquemas piden confirmación.
- **Ficheros e imágenes en la terminal**: arrastrar ficheros o pegarlos con ⌘V después de
  copiarlos en Finder escribe sus rutas. Una imagen que no es un fichero (la miniatura de una
  captura, una imagen arrastrada o copiada de un navegador) se guarda en PNG en
  `$TMPDIR/Taller/imagenes` y se pega su ruta, que Claude Code adjunta como imagen. Esas copias se
  borran a los 7 días (y macOS vacía la carpeta al reiniciar). Con texto en el portapapeles, ⌘V
  pega el texto como siempre.
- **Prompts rápidos (⌘K)**: con Claude Code abierto, ⌘K ofrece enviar `/compact`, `/clear`,
  `/cost` y los prompts que guardes en Ajustes (uno por línea) a la sesión con foco.
- **Worktrees**: clic derecho en una sesión › *Nueva sesión en un worktree…* (o menú Sesión, o
  ⌘K) crea `git worktree add` en una carpeta hermana (`ACME2` + `feat/login` →
  `ACME2-feat-login`), con la rama nueva desde la actual si no existe (si solo está en el
  remoto, parte de ella y la sigue; no hace `fetch`), y abre una sesión en él con los mismos
  argumentos de Claude Code. *Cerrar y eliminar worktree…* cierra la sesión y
  hace `git worktree remove` (git se niega si hay cambios sin commitear; la rama se conserva).
- **Historial de la terminal** (Ajustes): cada terminal guarda 10.000 líneas para subir a leer y
  buscar con ⌘F (1.000, 5.000, 10.000 o 50.000). Se aplica sin reabrir; al reducirlo se pierden
  las más antiguas.
- **Apariencia** (Ajustes): oscura (por defecto), clara o la del sistema.
- **Registro de errores**: `~/Library/Application Support/Taller/taller.log` (Ajustes › Mostrar en
  Finder). Solo local; rota a `taller.log.1` al pasar de 512 KB.
- **Sesiones guardadas**: `sessions.json` deja la versión anterior en `sessions.json.bak`; si el
  fichero se corrompe, Taller lo aparta y recupera esa copia.
- **Cerrar una sesión** mata todos los procesos de la terminal, también los que se separaron con
  `setsid()` mientras sigan colgando de ella. Lo que se desliga del todo (un demonio con doble
  `fork`) queda fuera.

## Icono

`Taller/Assets.xcassets/AppIcon.appiconset` se genera con `swift scripts/make-icon.swift`
(ventanas de terminal superpuestas, dibujadas con CoreGraphics). Para cambiarlo, edita el script y
vuelve a ejecutarlo.

## Plugin de SwiftTerm (confianza)

SwiftTerm incluye el plugin de build `SwiftTermBuildInfoPlugin`. La primera vez
que se compila en Xcode pide confiar en él: pulsar **Trust & Enable** (una sola vez).
Hasta que se haga, las compilaciones por línea de comandos fallan en la validación
del plugin. No se usan flags `-skip...`.

## Reproductor de música (Spotify y Apple Music)

Al pie de la barra lateral hay una tarjeta que controla la app de Spotify o la de Música (Apple
Music) instalada en el Mac:
portada (clic para ampliarla), canción, artista y álbum, barra de progreso arrastrable y botones
anterior, reproducir/pausar y siguiente. La tarjeta toma el color dominante de la portada.

- Funciona con **Apple Events** (AppleScript) contra la app local; no usa ninguna API web ni
  ninguna cuenta.
- **Ajustes › Música** elige qué se controla: Ninguno, Spotify, Apple Music o los dos (por
  defecto). Con los dos, la tarjeta muestra el que suena; si suenan ambos, el último que empezó.
- **La tarjeta solo aparece cuando hay algo que mostrar**: la app de música abierta y conectada.
  Con la app cerrada, sin permiso o con «Ninguno», no ocupa sitio.
- La primera vez, con la app de música abierta, la tarjeta ofrece **Conectar con…** (macOS pide
  permiso de Automatización). La ✕ quita esa invitación para siempre; se puede conectar después
  desde Ajustes › Música, que también enlaza a Ajustes del Sistema › Privacidad y seguridad ›
  Automatización si el permiso está denegado (o bloqueado por la gestión del Mac de empresa).
- Taller **nunca abre la app de música**: si está cerrada no le envía nada.
- No hace polling de fondo: escucha las notificaciones `com.spotify.client.PlaybackStateChanged`
  y `com.apple.Music.playerInfo`, y solo consulta la posición una vez por segundo mientras la
  ventana está a la vista y suena.
- La portada de Apple Music la entrega la propia app en local (sin red). Algunas canciones de
  streaming que no están en la biblioteca no la dan: la tarjeta sale con una portada neutra.

## Red

Taller no hace tráfico de red propio, con dos excepciones.

### Actualizaciones

Para saber si hay versión nueva, Taller descarga de vez en cuando (y al pulsar *Buscar
actualizaciones…*) el fichero `appcast.xml` de la última release de `github.com/MarioB03/Taller`.
El zip de la versión solo se descarga cuando aceptas instalarla. No se envía ningún dato tuyo ni
del Mac (el perfil de sistema de Sparkle está desactivado). La comprobación automática se quita en
Ajustes. El código está en `Taller/Model/UpdaterModel.swift`. Diseño:
`docs/superpowers/specs/2026-12-09-versiones-y-actualizaciones-design.md`.

### Portadas de Spotify

La otra **excepción aprobada**: descargar la portada del
disco que suena en Spotify desde la URL que da su app, y solo si el host es `i.scdn.co` o termina en
`.scdn.co` (cualquier otro host se ignora). Se descarga sin cookies, sin credenciales, sin caché en
disco y con un máximo de 2 MB, y se guarda solo en memoria. El código está en
`Taller/Spotify/ArtworkLoader.swift` y la lista blanca en `TallerCore` (`ArtworkPolicy`). Diseño:
`docs/superpowers/specs/2026-12-07-reproductor-spotify-design.md`.

## Contribuir

Las PRs son bienvenidas. Cómo preparar el entorno, dónde va cada cosa y qué se espera de una PR
está en [CONTRIBUTING.md](CONTRIBUTING.md). Para una idea grande, abre antes un issue.
