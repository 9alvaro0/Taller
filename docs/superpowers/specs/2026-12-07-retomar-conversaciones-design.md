# Retomar conversaciones antiguas (v1.6) — diseño

Fecha: 2026-12-07 · Rama: `feat/retomar-v1-6` · Decisiones mías (el usuario delegó el diseño).

## Por qué

Cada sesión de Taller retoma su última conversación al reabrir, pero las anteriores de ese repo
solo se recuperan escribiendo `claude --resume` en la terminal y eligiendo en una lista sin
contexto. Con varias conversaciones por repo al día, se pierde trabajo de vista.

## Qué es

Una hoja "Retomar una conversación de <repo>" con las conversaciones guardadas de la carpeta de
la sesión, de la más reciente a la más antigua:

```
Retomar una conversación de ACME2
┌──────────────────────────────────────────────┐
│ Arreglar el login                  hace 2 h  │
│ y ahora los tests del interactor             │
│ HANDOFF.md paso 1              ayer · abierta│
│ …                                            │
└──────────────────────────────────────────────┘
                         Cancelar   Retomar ↵
```

Al elegir una, se abre una **sesión nueva** de Taller en esa carpeta con
`claude --resume <id>`. Si esa conversación ya está abierta en otra sesión, se va a ella.

## Dónde

- Clic derecho en una sesión › *Retomar otra conversación…*
- Menú Sesión › *Retomar conversación…* (⌘⇧R), para la sesión con foco.
- ⌘K: acción "Retomar conversación de <repo>…".

## Decisiones

- Fuente: `~/.claude/projects/<carpeta codificada>/<id>.jsonl`, solo lectura. Carpeta codificada
  = ruta con todo lo que no sea letra o número ASCII cambiado por `-` (verificado con las carpetas
  reales: `/Users/x/.claude/a` → `-Users-x--claude-a`). Solo los `.jsonl` de primer nivel (los de
  subcarpetas son subagentes). Si la carpeta codificada no existe, la lista sale vacía.
- Por conversación (`ConversationHistory`, TallerCore): id (nombre del fichero), fecha (de
  modificación), tamaño, y tema = `custom-title` > `ai-title` > `last-prompt` > primer prompt de
  usuario. Para no leer ficheros de decenas de MB: los últimos 256 KB (títulos y último prompt se
  reescriben a menudo) y, si no hay nada, los primeros 64 KB (primer prompt).
- Se ignoran conversaciones sin ningún prompt (vacías). Máximo 100, las más recientes.
- La hoja: lista con tema (o "Sin título"), segunda línea con el último prompt si difiere del
  tema, fecha relativa y "abierta" si ya está en una sesión. ↵ retoma, doble clic también.
- Nueva sesión con `AppModel.openConversation(folder:claudeSessionID:)`: registro nuevo con ese
  `claudeSessionID` y `claudeWasRunning = true`, lanzado en modo `.restore` (el comando ya existe:
  `claude --resume <id> --settings …`). No se apunta en recientes (la carpeta ya está).
- Sin red, sin escribir en `~/.claude`.

## Fuera de alcance

- Cambiar la conversación de una sesión existente (habría que cerrar Claude Code en ella).
- Buscar dentro del texto de las conversaciones.
- Borrar conversaciones.
