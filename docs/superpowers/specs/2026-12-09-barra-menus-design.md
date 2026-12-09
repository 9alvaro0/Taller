# Icono en la barra de menús (v1.7) — diseño corto

Fecha: 2026-12-09 · Rama: `feat/barra-menus-v1-7` · Decisiones mías (el usuario delegó el diseño).

## Por qué

La insignia del Dock no se ve en pantalla completa ni con el Dock oculto, y con Taller detrás de
otras ventanas no hay forma rápida de saber qué sesión espera ni de ir a ella.

## Qué es

Un icono de terminal en la barra de menús (`MenuBarExtra`, estilo menú nativo):

- Icono `terminal` sin nada pendiente; `terminal.fill` y el número cuando alguna sesión espera
  tu respuesta (el mismo número que el Dock).
- Al pulsarlo, un menú:
  - **Necesitan tu atención**: cada sesión que espera, `Nombre — Esperando · hace 4 min`.
  - **Sesiones**: el resto, `Nombre — Editando X · 2 min` / `Terminó hace 3 min`…
  - Elegir una muestra la ventana de Taller (aunque esté cerrada o detrás) y va a esa sesión.
  - *Nueva sesión…*, *Mostrar Taller*, la línea de uso del día (`Hoy 3,4 M`, informativa) y
    *Salir de Taller*.
- Ajustes › *Mostrar icono en la barra de menús* (activado por defecto).

## Decisiones

- `MenuBarExtra` de SwiftUI con `isInserted` ligado al ajuste; estilo `.menu` (menú del sistema,
  sin ventana propia: nada que mantener ni foco que robar a la terminal).
- El texto de cada sesión reutiliza `SessionText.activity`; el número, `SessionText.dockBadge`.
- El orden de las sesiones es el de la barra lateral (atención primero).
- Sin red y sin escribir nada fuera de `UserDefaults`.

## Fuera de alcance

- Enviar prompts o aprobar permisos desde el menú (aprobar sin ver la terminal es justo lo que
  se evitó en la v1.4).
