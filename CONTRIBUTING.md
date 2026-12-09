# Contribuir a Taller

Gracias por echar una mano. Esto es lo que hace falta saber para mandar un cambio.

## Preparar el entorno

- macOS 14 o superior, Xcode con Swift 6 y [XcodeGen](https://github.com/yonaskolb/XcodeGen)
  (`brew install xcodegen`).
- `Taller.xcodeproj` no está en el repo: se genera con `xcodegen generate` a partir de
  `project.yml`. Si añades o mueves ficheros, vuelve a generarlo; los ajustes del proyecto se
  cambian en `project.yml`, no en Xcode.
- La primera vez, abre `Taller.xcodeproj` en Xcode y pulsa *Trust & Enable* cuando pregunte por
  el plugin `SwiftTermBuildInfoPlugin`. Sin eso, `xcodebuild` falla desde la terminal.

```sh
xcodegen generate
xcodebuild -project Taller.xcodeproj -scheme Taller build
swift test --package-path Packages/TallerCore
```

## Dónde va cada cosa

- `Packages/TallerCore`: la lógica, sin SwiftUI ni AppKit de interfaz. Todo lo que se pueda
  decidir sin pantalla (claves de ajustes, parseo, reglas) va aquí **con sus tests**.
- `Taller/`: la app (modelo, terminal, interfaz). No tiene tests; se comprueba a mano.
- `docs/checklist-manual.md`: lo que hay que probar a mano. Si tu cambio se ve o se toca, añade
  su línea.
- `README.md`: atajos y funciones. Si añades uno, apúntalo.

## Mandar un cambio

1. Haz un fork y una rama desde `release`: `feat/…`, `fix/…`, `docs/…`.
2. Commits con prefijo: `feat:`, `fix:`, `docs:`, `test:`, `ci:`, `refactor:`.
3. Abre la PR contra `release` (no contra `main`) y rellena la plantilla (Por qué / Cambio /
   Verificación). Di con claridad qué has probado a mano y qué no.
4. No hay CI: antes de abrir la PR pasa tú los tests de `TallerCore` y compila la app, y dilo en
   la PR. Quien revisa lo vuelve a comprobar en local antes de mergear.

Una PR por cambio. Si dos PRs tuyas tocan las mismas líneas, avísalo en la descripción.

### Ramas

- `release`: aquí se junta todo el trabajo. Las PRs van contra ella.
- `main`: lo publicado. Solo recibe `release` cuando se saca una versión; cada versión es una
  release de GitHub (`v1.8`, `v1.9`…) y es lo que instala y actualiza la gente.

Lo que entra en `release` no le llega a nadie hasta la siguiente versión. Cómo se publica está en
el README, en *Publicar una versión*.

## Límites que no se negocian en una PR

- **Cero red.** Taller no hace tráfico de red propio salvo las excepciones documentadas en el
  README. Una PR que añada otra tiene que proponerse antes en un issue.
- **Solo lectura sobre los datos de Claude Code.** Taller lee los transcripts y `~/.claude/projects`,
  pero no escribe en ellos.
- **Nada privado en el repo**: ni rutas personales, ni nombres de proyectos, ni capturas con
  contenido de terceros.

Para una idea grande, abre primero un issue de tipo *Propuesta* y la hablamos antes de escribir código.
