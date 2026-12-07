# Nueva sesión: buscador propio y varias sesiones por proyecto

Fecha: 2026-12-07 · Tamaño: cambio pequeño (diseño corto) · Aprobado por el usuario.

## Por qué

⌘N abría el panel del Finder en `~/Desarrollo`: lento y "cutre" para algo que se hace muchas
veces sobre los mismos ~40 repos. Además el registro no permitía dos sesiones de la misma carpeta
(`openFolder` deduplicaba por ruta), y el usuario quiere poder abrir otra sesión del mismo proyecto
"para consultas o para lo que sea".

## Objetivos

- ⌘N abre un buscador dentro de la app (estilo ⌘K): **Recientes** (últimos repos abiertos, aunque
  se cerrara su sesión; máx. 8, en local) y **todas las carpetas de primer nivel de
  `~/Desarrollo`**, con la rama si son repos. Filtrar escribiendo, ↑↓, ↵ abre, esc cierra.
  Al final **"Otra carpeta…"** abre el `NSOpenPanel` de siempre.
- Varias sesiones por carpeta. Si el repo ya tiene sesión, la fila lo dice ("1 abierta"); ↵ crea
  **otra en la misma carpeta**, ⌘↵ abre la hoja de worktree existente. Ir a la abierta sigue
  siendo ⌘K.
- Barra lateral y ⌘K: las repetidas se llaman `ACME2`, `ACME2 · 2`, `ACME2 · 3`…

## No objetivos

- Buscar fuera de `~/Desarrollo` (para eso "Otra carpeta…") o recorrer subcarpetas.
- Configurar la carpeta raíz en Ajustes.

## Decisiones (del asistente)

- Restaurar al reabrir: cada sesión retoma **su** conversación (`--resume <id>`). Una sesión que
  comparte carpeta con otra y no tiene id guardado **no** usa `--continue` (retomaría la misma
  conversación que la otra): arranca de cero.
- El número `· N` sale del orden en la lista entre las sesiones de la misma ruta; no se persiste.
- La rama de las carpetas se lee en segundo plano (`GitInspector`); el buscador abre al instante.
- Los argumentos de Claude Code siguen siendo por sesión.

## Enfoques considerados

- **Buscador propio en la app** (elegido): rápido, coherente con ⌘K, sin salir de Taller.
- Mantener el Finder y solo permitir duplicados: no resuelve la queja principal.
- Menú desplegable de recientes en la barra lateral: no escala a ~40 carpetas ni permite filtrar.
