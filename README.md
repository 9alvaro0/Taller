# Taller

App nativa de macOS (SwiftUI) para lanzar y gestionar varias sesiones de Claude Code a la vez.

## Requisitos

- macOS 14 o superior
- Xcode (con Swift 6)
- [XcodeGen](https://github.com/yonaskolb/XcodeGen) (`brew install xcodegen`)

## Compilar

```sh
xcodegen generate
xcodebuild -project Taller.xcodeproj -scheme Taller build
```

O abrir `Taller.xcodeproj` en Xcode y ejecutar el esquema `Taller`.

Tests de la lógica: `swift test --package-path Packages/TallerCore`.

## Atajos y funciones

| Atajo | Qué hace |
|---|---|
| ⌘N | Nueva sesión en una carpeta |
| ⌘1…⌘9 | Ir a la sesión N |
| ⌘K | Buscador de sesiones y acciones |
| ⌘⇧A | Ir a la siguiente sesión que espera tu respuesta |
| ⌘D | Dividir pantalla (⌘[ ⌘] o ⌘⌥← ⌘⌥→ cambian de panel) |
| ⌘F | Buscar en el scrollback de la terminal con foco (↵ / ⌘G más arriba, ⇧↵ / ⌘⇧G más abajo, esc cierra) |
| ⌘+ ⌘− ⌘0 | Tamaño del texto de las terminales |
| ⌘W | Cerrar la sesión con foco |

- **Grupo "Necesitan tu atención"**: cada sesión muestra desde cuándo espera ("· hace 4 min").
- **Argumentos por repo**: clic derecho en una sesión › *Argumentos de Claude Code…* (p. ej.
  `--model opus`). Se añaden tal cual a la orden `claude` y se aplican la próxima vez que se abra.
- **Tokens**: la barra superior muestra el contexto actual de la conversación; la ayuda da el
  desglose (entrada, salida, caché). Se lee del transcript local de Claude Code, solo lectura.
- **Apariencia** (Ajustes): oscura (por defecto), clara o la del sistema.
- **Registro de errores**: `~/Library/Application Support/Taller/taller.log` (Ajustes › Mostrar en
  Finder). Solo local; rota a `taller.log.1` al pasar de 512 KB.
- **Sesiones guardadas**: `sessions.json` deja la versión anterior en `sessions.json.bak`; si el
  fichero se corrompe, Taller lo aparta y recupera esa copia.
- **Cerrar una sesión** mata todos los procesos de la terminal, también los que se separaron con
  `setsid()` mientras sigan colgando de ella. Lo que se desliga del todo (un demonio con doble
  `fork`) queda fuera.

## Plugin de SwiftTerm (confianza)

SwiftTerm incluye el plugin de build `SwiftTermBuildInfoPlugin`. La primera vez
que se compila en Xcode pide confiar en él: pulsar **Trust & Enable** (una sola vez).
Hasta que se haga, las compilaciones por línea de comandos fallan en la validación
del plugin. No se usan flags `-skip...`.

## Reproductor de Spotify

Al pie de la barra lateral hay una tarjeta que controla la app de Spotify instalada en el Mac:
portada (clic para ampliarla), canción, artista y álbum, barra de progreso arrastrable y botones
anterior, reproducir/pausar y siguiente. La tarjeta toma el color dominante de la portada.

- Funciona con **Apple Events** (AppleScript) contra la app local; no usa la API web de Spotify ni
  ninguna cuenta.
- La primera vez hay que pulsar **Conectar con Spotify**: macOS pide permiso de Automatización. Si
  se deniega (o lo bloquea la gestión del Mac de empresa) la tarjeta lo explica y enlaza a
  Ajustes del Sistema › Privacidad y seguridad › Automatización.
- Taller **nunca abre Spotify**: si está cerrado, la tarjeta lo dice y no le envía nada.
- No hace polling de fondo: escucha la notificación `com.spotify.client.PlaybackStateChanged` y
  solo consulta la posición una vez por segundo mientras la ventana está a la vista y suena.

### Única excepción a "cero red"

Taller no hace tráfico de red propio, con **una excepción aprobada**: descargar la portada del
disco que suena desde la URL que da Spotify, y solo si el host es `i.scdn.co` o termina en
`.scdn.co` (cualquier otro host se ignora). Se descarga sin cookies, sin credenciales, sin caché en
disco y con un máximo de 2 MB, y se guarda solo en memoria. El código está en
`Taller/Spotify/ArtworkLoader.swift` y la lista blanca en `TallerCore` (`ArtworkPolicy`). Diseño:
`docs/superpowers/specs/2026-12-07-reproductor-spotify-design.md`.
