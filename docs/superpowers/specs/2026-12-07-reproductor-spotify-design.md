# Mini reproductor de Spotify — diseño

Fecha: 2026-12-07 · Boceto elegido: artboard **Reproductor-3 "Tarjeta con el color del disco"** en
https://claude.ai/artifact/39y9DsZyDvFgxzh4uayDsi.

## 1. Intención

El usuario trabaja horas en Taller con varias sesiones de Claude Code y escucha música en la app de
Spotify del Mac. Quiere ver qué suena y controlarlo sin salir de Taller, con una tarjeta cuidada al pie
de la barra lateral, encima de "Nueva sesión ⌘N".

**Éxito:** ve canción y portada de un vistazo, pausa, salta y busca dentro de la canción desde Taller,
y nada de eso estorba a las terminales (foco, rendimiento, terminales ocultas vivas).

## 2. Objetivos, no objetivos, anti-objetivos

**Objetivos**
- Tarjeta teñida con el color dominante de la portada (cambia con cada canción).
- Portada de 72 pt; un clic la amplía a 168 pt centrada encima de la fila de texto (no ocupa todo el
  ancho); otro clic la reduce.
- Ecualizador animado de 4 barras con "Sonando" mientras suena; "En pausa" y barras quietas si no.
  Sin animación con "Reducir movimiento".
- Título (15 pt semibold), "artista · álbum" (12 pt), ambos en una línea con elipsis.
- Barra de progreso arrastrable con tiempo transcurrido y duración (monoespaciada 10,5 pt).
- Botones anterior, play/pausa (círculo claro de 44 pt) y siguiente.

**No objetivos**
- Biblioteca, búsqueda, listas, volumen, aleatorio o repetir.
- Otros reproductores (Música de Apple).
- API web de Spotify, cuentas o tokens.

**Anti-objetivos (fracaso aunque funcione)**
- Abrir Spotify por su cuenta (un `tell application "Spotify"` lo lanza si está cerrado).
- Que salga el aviso de permisos del sistema sin que el usuario lo pida.
- Quitar el foco del teclado a la terminal al pulsar la tarjeta, o mostrar errores en rojo.
- Tráfico de red distinto de la descarga de la portada desde los servidores de imágenes de Spotify.
- Polling constante: consultas con la ventana oculta o con la música en pausa.

## 3. Restricciones

- Swift 6, SwiftUI + AppKit, macOS 14+, XcodeGen. Sin dependencias nuevas.
- Lógica pura en `Packages/TallerCore`, con tests de Swift Testing (TDD). Puente AppleScript, descarga
  y vista en la app.
- `NSAppleEventsUsageDescription` en el Info.plist (vía `project.yml`).
- El Mac es de empresa: el permiso de Automatización puede estar bloqueado por MDM.

## 4. Enfoques considerados

| Enfoque | A favor | En contra |
|---|---|---|
| **`NSAppleScript` en un hilo propio** (elegido) | En proceso; el permiso queda a nombre de Taller; sin lanzar procesos | Hay que serializar las llamadas en un hilo dedicado |
| `osascript` como proceso hijo | Aislado | Un proceso por consulta (una vez por segundo); peor rendimiento |
| ScriptingBridge | Tipado | Cabeceras generadas con `sdef`/`sdp`, incómodo en Swift 6 |
| API web de Spotify | Datos ricos | Red, cuenta y token: prohibido por la política |

Una única vía sensata; el usuario no tuvo que elegir.

## 5. Lo que decidió el usuario

- Diseño de la opción 3 del lienzo.
- Control local por AppleScript; portada descargada solo de `i.scdn.co` / `*.scdn.co` (excepción a
  "cero red").
- Notificación distribuida `com.spotify.client.PlaybackStateChanged` en lugar de polling; posición como
  mucho 1 vez/s, solo con la ventana visible y sonando.
- **El aviso de permisos de macOS solo aparece al pulsar "Conectar con Spotify"**, nunca al abrir Taller.

## 6. Diseño

### 6.1 Estados de la tarjeta

| Estado | Cuándo | Qué se ve |
|---|---|---|
| Spotify cerrado | no hay `NSRunningApplication` con `com.spotify.client` | tarjeta neutra compacta: icono de nota, "Spotify no está abierto", "Ábrelo para controlar la música desde aquí." |
| Sin conectar | Spotify abierto, permiso sin decidir | "Controla Spotify desde Taller" + botón **Conectar con Spotify** (lanza el aviso del sistema) |
| Sin permiso | permiso denegado o bloqueado (-1743) | "Taller no tiene permiso para controlar Spotify." + enlace "Abrir Ajustes de Privacidad" (Automatización) + texto "Si tu Mac lo gestiona la empresa, puede que esté bloqueado." |
| Sin canción | conectado, `player state` stopped o sin pista | "Nada sonando" con los botones (play reanuda) |
| Sonando / En pausa | conectado con pista | tarjeta completa del boceto |

Nunca se muestra un error técnico; los fallos de AppleScript se registran con `Logger` y la tarjeta
cae al estado más prudente.

Comprobar el permiso sin aviso: `AEDeterminePermissionToAutomateTarget(..., askUserIfNeeded: false)`.
`noErr` → conectado; `errAEEventWouldRequireUserConsent` (-1744) → sin conectar;
`errAEEventNotPermitted` (-1743) → sin permiso; `procNotFound` (-600) → cerrado. El botón llama a la
misma función con `askUserIfNeeded: true` en el hilo del puente.

### 6.2 Flujo de datos

```
DistributedNotificationCenter "com.spotify.client.PlaybackStateChanged"
NSWorkspace didLaunch / didTerminate (com.spotify.client)
Ventana visible + sonando → temporizador 1 s (solo posición)
        │
        ▼
SpotifyBridge (app, hilo serie propio, NSAppleScript)  ──► SpotifySnapshot (TallerCore)
        │                                                   │
        ▼                                                   ▼
PlayerModel (@Observable, @MainActor) ◄── NowPlayingState.reduce (TallerCore)
        │                  │
        ▼                  ▼
  PlayerCard (SwiftUI)   ArtworkLoader (app) ── ArtworkPolicy (TallerCore) + DominantColor (TallerCore)
```

- Al recibir la notificación (o al aparecer Spotify, o al conectar) se hace **una** consulta completa:
  estado, posición y pista (id, nombre, artista, álbum, duración, artwork url) en un único script que
  devuelve los campos separados por un delimitador; `SpotifySnapshot.parse` lo convierte.
- Antes de cualquier script se comprueba que Spotify esté abierto; si no, no se ejecuta nada.
- Con la ventana visible (`occlusionState.contains(.visible)` y no minimizada) y sonando, un temporizador
  de 1 s consulta solo `player position`. Entre consultas la barra avanza por interpolación local
  (`NowPlayingState.position(at:)`), para que se mueva fluida sin más consultas. Al ocultarse la ventana
  o pausarse, el temporizador se para.

### 6.3 Lógica pura en TallerCore (con tests)

- `SpotifySnapshot`: parseo de la salida del script (campos vacíos, comas decimales, duración en ms,
  estados desconocidos).
- `NowPlayingState`: estado de la tarjeta, posición interpolada y acotada a la duración, cambio de pista
  (reinicia posición), aplicar arrastre de forma optimista (la posición mostrada es la del arrastre
  hasta que llega el dato real).
- `PlaybackTime.format`: `m:ss` y `h:mm:ss`; valores negativos o no finitos → `0:00`.
- `SeekMath`: fracción de la barra → segundos, acotada.
- `ArtworkPolicy.allows(URL)`: solo `https`, host `scdn.co` o que termine en `.scdn.co`; rechaza
  `scdn.co.evil.com`, `http`, IPs, puertos raros y credenciales en la URL.
- `DominantColor`: a partir de píxeles RGBA (muestra reducida, p. ej. 32×32) elige el color
  dominante descartando casi blancos, casi negros y grises; si no queda nada, gris oscuro neutro.
  `CardPalette` deriva fondo (oscurecido para que el texto claro cumpla 4,5:1), borde, texto
  secundario, pista de la barra y acento, con contraste comprobado en los tests.

### 6.4 Portada y red (excepción documentada)

`ArtworkLoader` descarga la imagen solo si `ArtworkPolicy` la permite, con una `URLSession` efímera:
sin cookies (`httpCookieStorage = nil`, `httpShouldSetCookies = false`), sin caché en disco
(`urlCache = nil`), sin credenciales, timeout corto y tamaño máximo (p. ej. 2 MB). Caché en memoria
(`NSCache`, unas 20 entradas) por URL. Si falla o el host no está permitido: portada de reserva
(degradado neutro con icono de nota) y color neutro. Es el **único** código de red de Taller; se
documenta en el README y en la sección 6.9 del diseño general.

### 6.5 Vista

`PlayerCard` en `Taller/UI/PlayerCard.swift`, insertada en `SidebarView` entre la lista (y el aviso de
estado en vivo) y el pie. Medidas del boceto: margen 0 12 10, relleno 12, radio 14, separación 12;
portada 72/168 con radio 8/10; botones 36 y 44. La ampliación usa una transición corta (sin animación
con Reducir movimiento). El ecualizador usa `TimelineView(.animation)` solo mientras suena y la ventana
es visible.

Barra de progreso: `DragGesture(minimumDistance: 0)`; durante el arrastre solo se mueve la barra; al
soltar se envía `set player position` una vez.

Accesibilidad: portada como botón ("Ampliar portada" / "Reducir portada"), botones con etiqueta,
barra con `accessibilityValue` ("1:12 de 3:08") y `accessibilityAdjustableAction` (±10 s).

### 6.6 Foco del teclado y terminales

- Todos los controles de la tarjeta son `.focusable(false)` y botones `.plain`: un clic no roba el
  primer respondedor a la terminal. Tras cada acción no se toca el foco.
- La tarjeta no cambia la jerarquía de `PaneView`: las terminales ocultas siguen vivas.
- El trabajo de AppleScript va fuera del hilo principal; la interfaz nunca espera a Spotify.

### 6.7 Ciclo de vida

`PlayerModel` vive en `AppModel` (o al lado, creado en `TallerApp`), se suscribe al arrancar y deja de
consultar al cerrar la ventana; con la ventana reabierta vuelve a hacer una consulta completa.

## 7. Pruebas

- Unitarias (Swift Testing) para todo 6.3.
- Manuales (lista para el usuario): Spotify cerrado/abierto, conectar y denegar, bloqueo MDM, cambio de
  canción y color, ampliar/reducir portada, arrastre, Reducir movimiento, foco en la terminal tras
  cada clic, sin consultas con la ventana minimizada (Console/Logger).
- Verificación de red: `grep` de `URLSession|URLRequest|NSURLConnection|Network` en `Taller/` solo
  debe dar `ArtworkLoader.swift`.

## 8. Qué queda para el constructor

- Delimitador del script y orden exacto de campos.
- Algoritmo concreto del color dominante (cubos de matiz ponderados por saturación es suficiente).
- Nombres de tipos auxiliares y reparto en ficheros.

## 9. Decisiones mías (revisables)

- Estados vacíos y sus textos de 6.1.
- Interpolación local de la posición entre consultas.
- `NSAppleScript` en un hilo serie propio.
- Portada de reserva y color neutro cuando no hay imagen.
- Límite de 2 MB y caché de 20 portadas en memoria.
