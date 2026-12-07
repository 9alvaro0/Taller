# Funciones del transcript (v1.4) — diseño

Fecha: 2026-12-07 · Rama: `feat/transcript-v1-4` · El usuario delegó las decisiones ("mejora todo
como mejor veas"); todo lo de aquí son decisiones mías, a revisar en la app.

## Por qué

Con varias sesiones abiertas, la barra lateral dice *qué hace* cada una ahora (hooks: "Editando
X · 2 min") pero no *de qué va*. El medidor de contexto avisa con colores, pero para actuar hay que
ir a ⌘K o escribir la orden. Y no hay forma de saber cuánto se ha usado en el día.

## Restricciones

- Solo lectura de `~/.claude` (transcripts y skills). Nada de red.
- Fuera del hilo principal todo lo que lea ficheros.
- Línea visual actual: pocos colores, sin cajas con borde, texto terciario para lo secundario.

## 1. Tema de la sesión en la barra lateral

- Fuente: el transcript que ya se lee para los tokens (`TranscriptUsageReader`). Se recogen las
  líneas `{"type":"custom-title","customTitle":…}` (título que pone Claude Code) y
  `{"type":"last-prompt","lastPrompt":…}`; gana la última de cada una. Tras la revisión también
  `{"type":"ai-title","aiTitle":…}` (título automático), por debajo de `custom-title`.
- Se muestra el título; si no hay, el último prompt. En una línea, sin saltos ni espacios dobles,
  cortado a 120 caracteres (`SessionText.topic(title:lastPrompt:)`).
- Dónde: `SessionRow`, línea nueva bajo el nombre, texto terciario de 12 pt, una línea con
  truncado. La ayuda de la fila añade "Último prompt: …".
- También se refresca en `UserPromptSubmit` (además de `SessionStart` y `Stop`).
- Descartado: resumir con un modelo (red) y leer el `prompt` del hook (el transcript ya lo trae).

## 2. Avisos de contexto con acción

- El chip de contexto de la barra superior (`SessionToolbar`) pasa a ser un menú desde el 70 %
  (`warning`). Acciones (`ContextActions.actions(level:handoffAvailable:)`):
  - `warning`: "Compactar (/compact)".
  - `critical` (85 %): además "Guardar handoff (/handoff)" si existe la skill
    (`~/.claude/skills/handoff/` o `~/.claude/commands/handoff.md`) y "Empezar de cero (/clear)".
- `/clear` pide confirmación (se pierde la conversación en curso). Las demás se envían directas.
- Tras la revisión: se envían a la sesión que mostraba el menú (no a la que tenga el foco al
  pulsar) con `AppModel.sendCommand`, y solo con Claude Code parado (`QuickPrompts.acceptsCommands`:
  `.idle`). Trabajando o con un permiso a la vista, el menú se ve pero con las entradas
  deshabilitadas ("Disponible cuando Claude termine"); se vuelve a comprobar al enviar. Con un
  permiso o pregunta a la vista (`.waiting`) tampoco se envían prompts de ⌘K: el ↵ final
  confirmaría la opción resaltada. Las órdenes fijas de ⌘K siguen la misma regla que el menú.
- Descartado: encadenar handoff y `/clear` automáticamente (hay que esperar a que el handoff
  termine; mejor dos clics conscientes) y un aviso flotante sobre la terminal (taparía la
  entrada de Claude Code).

## 3. Uso del día

- `DailyUsageScanner` (TallerCore): recorre `~/.claude/projects/**/*.jsonl` modificados desde
  las 00:00 locales; suma el `usage` de las líneas `assistant` con `timestamp` de hoy, una vez por
  `message.id`, **incluidos subagentes** (también gastan). Incremental por fichero (offset); al
  cambiar de día empieza de cero. Agrupa por proyecto (último componente de `cwd`).
- Incluye lo lanzado fuera de Taller: es "uso de Claude Code hoy", no solo de Taller.
- Cifra principal: tokens nuevos = entrada + salida + caché escrita (la caché leída se cuenta
  aparte en la ayuda; sumada daría cifras de cientos de millones que no dicen nada).
- Dónde: pie de la barra lateral, a la derecha de "Nueva sesión": `Hoy 3,4 M`. Ayuda con desglose
  y los 5 proyectos con más uso.
- Cuándo: al arrancar, cada 60 s y tras cada `Stop`, sin solapes. Vive en `DailyUsageModel`
  (`@Observable @MainActor`), que posee `AppModel`.
- Sin coste en euros: los precios dependen del gateway y no hay forma fiable de saberlos offline.

## Tareas

1. Core: `TranscriptUsageReader` recoge `title` y `lastPrompt`; `SessionText.topic`. Tests.
2. Core: `ContextActions`. Tests.
3. Core: `DailyUsageScanner`. Tests.
4. App: tema en `SessionModel`/`SessionRow`; refresco en `UserPromptSubmit`.
5. App: menú del chip de contexto con confirmación de `/clear`.
6. App: `DailyUsageModel` y su texto en el pie.
7. Checklist manual y README.
