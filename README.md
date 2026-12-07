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
