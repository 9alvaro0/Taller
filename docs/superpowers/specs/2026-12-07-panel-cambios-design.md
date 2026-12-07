# Panel de cambios (v1.5) — diseño

Fecha: 2026-12-07 · Rama: `feat/cambios-v1-5` · Decisiones mías (el usuario delegó el diseño).

## Por qué

Claude Code edita ficheros en varias sesiones a la vez. Hoy, para ver qué ha tocado, hay que ir a
la shell (⌘J) o a otra app. La barra superior ya dice `+N −M · K ficheros`, pero no cuáles ni qué.

## Qué es

Un panel a la derecha de la ventana, de solo lectura, con los cambios sin commitear de la sesión
con foco respecto a `HEAD`: arriba la lista de ficheros, abajo el diff del elegido.

```
┌ Cambios · ACME2 ──────────── ↻ ✕ ┐
│ M  Sources/Login/LoginView.swift  +12 −3 │
│ A  Sources/Login/LoginModel.swift    +40 │
│ D  Old.swift                          −8 │
│ ?  notas.md                       nuevo  │
├────────────────────────────────────┤
│ @@ -10,6 +10,8 @@                  │
│   let a = 1                        │
│ − let b = 2                        │
│ + let b = 3                        │
└────────────────────────────────────┘
```

## Objetivos

- Ver de un vistazo qué ficheros cambió cada sesión y el diff de cada uno.
- Abrir: ⌘⇧D (menú Sesión, "Mostrar cambios"), o clic en `+N −M · K ficheros` de la barra superior.
- Sigue al foco: al cambiar de sesión o de panel, muestra la nueva.
- Se refresca solo cuando cambia el estado de git de la sesión (ya se mira tras cada herramienta,
  cada `Stop` y cada 10 s) y con el botón ↻.
- Doble clic en un fichero: lo abre con la app por defecto. Menú contextual: Abrir, Mostrar en Finder.

## No objetivos / anti-objetivos

- Nada de stage, commit, descartar ni editar: es para mirar. Cualquier acción que cambie el repo
  queda fuera (una pulsación mal dada no debe perder trabajo).
- Sin red (`fetch`) y sin tocar el índice: `GIT_OPTIONAL_LOCKS=0` como en `GitInspector`.
- No bloquear el hilo principal: todo git fuera, con tiempo máximo.

## Enfoques considerados

- **Panel lateral en la ventana (elegido).** Se ve junto a la terminal mientras Claude trabaja;
  la zona de terminales se estrecha sola (ya se coloca por geometría).
- **Ventana aparte.** Más sitio, pero hay que llevarla y traerla; se pierde el "de un vistazo".
- **Hoja (sheet).** Tapa la terminal y bloquea la ventana: malo para mirar mientras trabaja.

## Decisiones

- Datos (`GitChanges` en TallerCore):
  - Lista: `git status --porcelain=v1 -z --untracked-files=all --no-renames` + `git diff
    --numstat -z --no-renames HEAD` para los `+/−`. Sin renombres (un renombre sale como borrado y
    nuevo): más simple y coherente entre lista y diff.
  - Estado por fichero: `?` nuevo sin seguimiento, `D` borrado (X o Y), `A` añadido, `U`/`AA`/`DD`
    conflicto, el resto modificado. Binarios: numstat `-\t-`.
  - Diff: `git diff --no-renames --no-ext-diff --no-color HEAD -- <ruta>`. Sin seguimiento: se lee
    el fichero y se muestra entero como añadido. Repo sin commits: igual que sin seguimiento.
  - Límites: 3 000 líneas o 512 KB por diff; si se pasa, se corta con aviso. Binarios: "Fichero binario".
  - Tiempo máximo: 5 s por orden de git (los diffs grandes tardan más que el `--shortstat`).
- Interfaz (`ChangesPanel`), 420 pt de ancho, colores del tema (`Theme.added`/`Theme.deleted`),
  monoespaciada 11 pt, sin cajas con borde. Estado vacío: "Sin cambios respecto a HEAD".
  No es repo: "La carpeta no es un repositorio git".
- Estado (`ChangesModel`, `@Observable @MainActor`, uno por ventana) con sesión, lista, fichero
  elegido, diff, cargando y error; carga sin solapes como el resto.
- Abrir el panel no cambia el foco del teclado: sigue en la terminal.

## Cambios tras la revisión

- Rutas desde la raíz del repo (`rev-parse --show-toplevel`): la sesión puede estar en una
  subcarpeta. Diff con `:(top,literal)<ruta>` (los corchetes de `app/[slug]` no son un patrón) y
  `--no-textconv`.
- Recarga tras cada comprobación de git de la sesión (`SessionModel.gitChecks`), no solo cuando
  cambian los totales: un fichero nuevo o una edición con los mismos `+/−` también se ven.
- Líneas cortadas a 2 000 caracteres (un `.min.js` de una línea bloquearía la maquetación).
- Si no quedan 520 pt para las terminales, el panel se superpone por la derecha en vez de
  estrecharlas.
- Sin selección de texto en el diff: se llevaba el teclado y la terminal se lo quitaba.

## A criterio de quien implemente

- La proporción lista/diff (p. ej. lista hasta 40 % del alto).
- Si el fichero elegido desaparece de la lista, elegir el primero.
