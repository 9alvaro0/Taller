# Versiones y actualizaciones (v1.8) — diseño

Fecha: 2026-12-09 · Rama: `feat/actualizaciones-v1-8`

Del usuario: quiere lanzar versiones y que a la gente le lleguen de forma sencilla, sin `git pull`;
el repo `MarioB03/Taller` pasa a ser público. El resto son decisiones mías (delegó el cómo).

## Por qué

Hoy instalar o actualizar Taller es clonar el repo, tener Xcode y XcodeGen y lanzar
`scripts/install.sh`. Nadie se entera de que hay versión nueva, y la versión de la app lleva en
`1.0` desde el principio aunque el trabajo va por la 1.7. No hay tags ni releases.

## Objetivos

- Publicar una versión con **un comando**.
- Quien tiene Taller instalada **se entera sola** de que hay versión nueva y la instala con un clic.
- Instalar por primera vez **sin Xcode**: una línea en la terminal.
- La versión que enseña la app es la real.

## Alcance

Entra todo hasta tener la 1.8 publicada: código, scripts, generar la clave, hacer público el repo y
la primera release. Los tres últimos pasos tocan el llavero y GitHub: se hacen con el usuario
delante y con su confirmación en ese momento.

## Fuera de alcance

- Developer ID y notarización (no hay cuenta de pago): la app sigue firmada ad hoc.
- CI: la release se compila en la máquina de quien publica.
- Homebrew, DMG, canales beta, actualizaciones delta.

## Lo que no debe pasar

- Que una actualización se instale sola y mate sesiones de Claude Code en marcha. Siempre la
  decide el usuario, y la confirmación de salida que ya existe (`applicationShouldTerminate` en
  `Taller/AppDelegate.swift`) sigue aplicando: si se cancela, Taller sigue abierta con sus sesiones
  y la actualización, que el usuario ya aceptó, se aplica la próxima vez que salga (comportamiento
  estándar de Sparkle; decisión mía).
- Que una release a medias (compila pero falla al subir) deje a los usuarios con un aviso de
  actualización que no se puede descargar.
- Que la clave privada de firma acabe en el repo.

## Alternativas

1. **Sparkle** (elegida). Librería estándar en Mac: comprueba, avisa con las notas, descarga,
   sustituye la app y la reabre. Cada actualización va firmada con una clave EdDSA propia, que es
   la garantía que no da la firma ad hoc. Coste: una dependencia y custodiar la clave.
2. **Actualizador propio** contra la API de GitHub Releases. Sin dependencias, pero la parte
   delicada (sustituir la app en marcha y relanzarla) sería nuestra, y la única garantía de la
   descarga sería la cuenta de GitHub.
3. **Homebrew cask**. No avisa de nada y, sin Developer ID, la cuarentena de Homebrew hace que
   macOS bloquee la app. Descartada.

El usuario dejó la elección en mis manos; voy con Sparkle.

## Diseño

### Versión

- `MARKETING_VERSION` (p. ej. `1.8`) y `CURRENT_PROJECT_VERSION` (entero que sube de uno en uno)
  viven en `project.yml`. Sparkle compara `CFBundleVersion`, así que el entero manda.
- La rama deja `project.yml` en `1.7` / build `7` (lo que hay hoy en `main`); `release.sh` pone la
  versión que se le pasa y suma uno al build. La primera release es la **1.8**, build `8`.
- El tag es `v<versión>` (`v1.8`).

### En la app

- Dependencia SwiftPM `https://github.com/sparkle-project/Sparkle`, rama 2.x, en `project.yml`.
- `Info.plist` (vía `project.yml`):
  - `SUFeedURL`: `https://github.com/MarioB03/Taller/releases/latest/download/appcast.xml`
  - `SUPublicEDKey`: la clave pública.
  - `SUEnableAutomaticChecks`: `YES` (sin la pregunta de permiso del segundo arranque).
  - `SUAllowsAutomaticUpdates`: `NO`. Sin descarga ni instalación automáticas, y sin la casilla
    que las ofrece en el aviso: Sparkle avisa y el usuario decide.
- Un `SPUStandardUpdaterController` creado al arrancar, con la interfaz estándar de Sparkle. Para que
  salga en español hay que declarar el idioma de la app (`developmentLanguage: es` en
  `project.yml` o `CFBundleLocalizations`): hoy el bundle se declara en inglés.
- Menú **Taller › Buscar actualizaciones…**, debajo de *Acerca de Taller*; deshabilitado mientras
  Sparkle no pueda comprobar.
- Ajustes: interruptor *Buscar actualizaciones automáticamente* (ligado al updater) y, al lado,
  la versión instalada (`Versión 1.8 (8)`).
- Sin tocar el menú de la barra de menús.

### Publicar: `scripts/release.sh <versión>`

Un comando, p. ej. `scripts/release.sh 1.9`. En orden, y parando al primer fallo:

1. Comprobaciones: rama `main`, árbol limpio, al día con `origin`, `gh` autenticado, el tag no
   existe, la versión es mayor que la actual, la clave privada está en el llavero.
2. Sube versión y build en `project.yml`.
3. Tests (`swift test --package-path Packages/TallerCore`) y compilación Release, como
   `install.sh`.
4. Empaqueta `Taller.zip` con `ditto -c -k --keepParent` (conserva firma y enlaces simbólicos).
5. Genera `appcast.xml` con las herramientas de Sparkle (vienen con el paquete, en los artefactos
   de SwiftPM): firma EdDSA del zip, URL de descarga
   `https://github.com/MarioB03/Taller/releases/download/v<versión>/Taller.zip` y las notas.
   El appcast solo lleva la última versión.
6. Notas: los asuntos de los commits `feat:` y `fix:` desde el tag anterior, o un fichero si se
   pasa `--notas <fichero>`.
7. Commit `release: <versión>` y `git push` de la rama.
8. `gh release create v<versión> --target main` con `Taller.zip` y `appcast.xml`: crea el tag en
   GitHub al publicar. Después, `git fetch --tags`.

Solo a partir del paso 7 se toca algo fuera de la máquina. `--dry-run` hace los pasos 1 a 6 sobre
una copia y no deja nada cambiado.

Como `releases/latest` solo apunta a una release cuando ya existe con sus ficheros, una release
que falle en el paso 8 no llega a ofrecerse a nadie. Si el 7 sale bien y el 8 falla, no hay tag:
`release.sh <versión> --reanudar` repite los pasos 3 a 6 y el 8 sin volver a subir la versión.

### Instalar por primera vez: `scripts/get.sh`

```sh
curl -fsSL https://raw.githubusercontent.com/MarioB03/Taller/main/scripts/get.sh | bash
```

Descarga `releases/latest/download/Taller.zip`, lo descomprime con `ditto` y lo deja en
`/Applications` o, si no se puede escribir ahí, en `~/Applications`: las mismas reglas que
`install.sh` (no pisa una Taller abierta; si algo falla, la instalada queda como estaba).
Al bajarlo con `curl` no lleva cuarentena y macOS no lo bloquea.

`scripts/install.sh` se queda para desarrollo (compilar e instalar desde el código).

### Clave de firma

- Se genera una vez con `generate_keys` de Sparkle: la privada queda en el llavero de sesión de
  quien publica; la pública va en `project.yml`.
- Copia de seguridad fuera del repo (exportada con `generate_keys -x`), a cargo del usuario.
- Si se pierde, las instalaciones existentes no pueden validar más actualizaciones: tocaría
  cambiar la clave pública y que cada uno reinstale una vez con `get.sh`.

### Repo público

Último paso antes de la primera release, con confirmación expresa del usuario en ese momento:

1. Repaso del historial y de los ficheros seguidos por git (incluidos `docs/superpowers`) en
   busca de credenciales, rutas internas o referencias a Mercadona.
2. `gh repo edit MarioB03/Taller --visibility public`.

### Paso de los usuarios actuales

Quien hoy compila desde git hace un último `git pull && scripts/install.sh` (o `get.sh`). Desde
esa versión, Taller se actualiza sola.

### README

Sección de instalación con la línea de `get.sh` primero; compilar desde código pasa a "Desarrollo";
sección nueva "Publicar una versión".

## Limitaciones conocidas

- **Permiso de Automatización**: con firma ad hoc macOS no reconoce la app nueva como la misma,
  así que es probable que vuelva a pedir permiso para Spotify/Música tras cada actualización.
- **/Applications sin ser administrador**: si la instaló un administrador y la usa otro usuario,
  Sparkle pedirá credenciales de administrador para actualizar.

## Cómo se comprueba

- Tests y compilación en verde.
- Prueba de punta a punta **antes** de publicar: instalar una build con versión baja, servir en
  local un appcast y un zip de la versión siguiente (`SUFeedURL` sobreescrito con `defaults`; con `file://` o HTTPS, porque Sparkle rechaza `http://`),
  y ver que avisa, descarga, valida la firma, sustituye y reabre. Esto también confirma que
  Sparkle y sus ayudantes funcionan con la firma ad hoc; si no, se vuelve al diseño antes de
  seguir.
- `release.sh --dry-run` y `get.sh` con `TALLER_INSTALL_DIR` a una carpeta temporal.
- Añadir a `docs/checklist-manual.md` lo que haya que mirar a mano.

## A criterio de quien lo implemente

- Dónde vive el controlador del updater y cómo llega a los menús y a Ajustes.
- Versión exacta de Sparkle (la 2.x estable más reciente) y cómo localizar sus herramientas.
- Forma interna de `release.sh` (funciones, mensajes) y cómo edita `project.yml`.
- Formato de las notas dentro del appcast.
