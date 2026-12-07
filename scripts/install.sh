#!/bin/bash
# Compila Taller en Release y la instala en /Applications/Taller.app (o en ~/Applications si
# /Applications no es escribible).
# No reemplaza una Taller abierta y, si algo falla, deja la instalada como estaba.
set -euo pipefail

cd "$(dirname "$0")/.."

if ! command -v xcodegen >/dev/null 2>&1; then
    echo "Falta xcodegen: brew install xcodegen" >&2
    exit 1
fi

fail_if_running() {
    if pgrep -x Taller >/dev/null; then
        echo "Taller está abierta. Ciérrala y vuelve a ejecutar el script." >&2
        exit 1
    fi
}

fail_if_running

echo "Generando el proyecto…"
xcodegen generate --quiet

echo "Compilando en Release…"
if ! xcodebuild -project Taller.xcodeproj -scheme Taller -configuration Release \
        -derivedDataPath build/release build -quiet; then
    echo "La compilación ha fallado. Si el error habla del plugin SwiftTermBuildInfoPlugin," \
         "abre Taller.xcodeproj en Xcode y pulsa Trust & Enable." >&2
    exit 1
fi

built="build/release/Build/Products/Release/Taller.app"
if [[ ! -d "$built" ]]; then
    echo "No se encuentra $built tras compilar." >&2
    exit 1
fi

# /Applications si se puede escribir en ella (usuario administrador); si no, ~/Applications,
# que no necesita permisos y macOS trata igual (Spotlight, Launchpad, Dock).
# TALLER_INSTALL_DIR solo para probar el script sin tocar ninguna de las dos.
if [[ -n "${TALLER_INSTALL_DIR:-}" ]]; then
    install_dir="$TALLER_INSTALL_DIR"
elif [[ -w /Applications ]]; then
    install_dir="/Applications"
else
    install_dir="$HOME/Applications"
    mkdir -p "$install_dir"
fi
target="$install_dir/Taller.app"
staging="$install_dir/Taller.app.nueva"
# La compilación tarda minutos: puede que se haya abierto entretanto.
fail_if_running
rm -rf "$staging"
ditto "$built" "$staging"
rm -rf "$target"
mv "$staging" "$target"

version=$(defaults read "$target/Contents/Info" CFBundleShortVersionString 2>/dev/null || echo "?")
echo "Instalada en $target (versión $version)"
