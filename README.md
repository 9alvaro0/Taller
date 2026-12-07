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
