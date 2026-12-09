#!/bin/bash
# Instala la última versión publicada de Taller sin Xcode:
#   curl -fsSL https://raw.githubusercontent.com/MarioB03/Taller/main/scripts/get.sh | bash
# La deja en /Applications/Taller.app (o en ~/Applications si /Applications no es escribible).
# No reemplaza una Taller abierta y, si algo falla, deja la instalada como estaba.
# A partir de ahí Taller se actualiza sola (Taller › Buscar actualizaciones…).
set -euo pipefail

# TALLER_ZIP_URL y TALLER_INSTALL_DIR solo para probar el script.
url="${TALLER_ZIP_URL:-https://github.com/MarioB03/Taller/releases/latest/download/Taller.zip}"

if pgrep -x Taller >/dev/null; then
    echo "Taller está abierta. Ciérrala y vuelve a ejecutar la orden" \
         "(o actualiza desde Taller › Buscar actualizaciones…)." >&2
    exit 1
fi

tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT

echo "Descargando Taller…"
if ! curl -fsSL "$url" -o "$tmp/Taller.zip"; then
    echo "No se ha podido descargar Taller (¿hay alguna versión publicada?)." >&2
    exit 1
fi

# ditto conserva la firma y los enlaces simbólicos de los frameworks; unzip no siempre.
if ! ditto -x -k "$tmp/Taller.zip" "$tmp/app" 2>/dev/null || [[ ! -d "$tmp/app/Taller.app" ]]; then
    echo "La descarga no contiene Taller.app." >&2
    exit 1
fi

# /Applications si se puede escribir en ella (usuario administrador); si no, ~/Applications,
# que no necesita permisos y macOS trata igual (Spotlight, Launchpad, Dock).
if [[ -n "${TALLER_INSTALL_DIR:-}" ]]; then
    install_dir="$TALLER_INSTALL_DIR"
elif [[ -w /Applications ]]; then
    install_dir="/Applications"
else
    install_dir="$HOME/Applications"
fi
mkdir -p "$install_dir"

target="$install_dir/Taller.app"
staging="$install_dir/Taller.app.nueva"
rm -rf "$staging"
ditto "$tmp/app/Taller.app" "$staging"
rm -rf "$target"
mv "$staging" "$target"

version=$(defaults read "$target/Contents/Info" CFBundleShortVersionString 2>/dev/null || echo "?")
echo "Instalada en $target (versión $version)"
