#!/bin/bash
# Instala la última versión publicada de Taller sin Xcode:
#   curl -fsSL https://raw.githubusercontent.com/MarioB03/Taller/main/scripts/get.sh | bash
# La deja en /Applications/Taller.app (o en ~/Applications si /Applications no es escribible).
# No reemplaza una Taller abierta y, si algo falla, deja la instalada como estaba.
# A partir de ahí Taller se actualiza sola (Taller › Buscar actualizaciones…).
set -euo pipefail

fail_if_running() {
    if pgrep -x Taller >/dev/null; then
        echo "Taller está abierta. Ciérrala y vuelve a ejecutar la orden" \
             "(o actualiza desde Taller › Buscar actualizaciones…)." >&2
        exit 1
    fi
}

# Todo dentro de una función que se llama en la última línea: si la descarga del propio script
# se corta a medias (curl | bash), no se ejecuta nada.
main() {
    # TALLER_ZIP_URL y TALLER_INSTALL_DIR solo para probar el script.
    local url="${TALLER_ZIP_URL:-https://github.com/MarioB03/Taller/releases/latest/download/Taller.zip}"

    fail_if_running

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
    local install_dir
    if [[ -n "${TALLER_INSTALL_DIR:-}" ]]; then
        install_dir="$TALLER_INSTALL_DIR"
    elif [[ -w /Applications ]]; then
        install_dir="/Applications"
    else
        install_dir="$HOME/Applications"
        if [[ -d /Applications/Taller.app ]]; then
            echo "Aviso: hay otra Taller en /Applications que tu usuario no puede cambiar;" \
                 "esta se instala en $install_dir."
        fi
    fi
    mkdir -p "$install_dir"

    local target="$install_dir/Taller.app"
    local staging="$install_dir/Taller.app.nueva"
    local old="$install_dir/Taller.app.vieja"
    rm -rf "$staging" "$old"
    ditto "$tmp/app/Taller.app" "$staging"

    # La descarga tarda: puede que se haya abierto entretanto.
    if pgrep -x Taller >/dev/null; then
        rm -rf "$staging"
        fail_if_running
    fi

    # La instalada se aparta en vez de borrarse: si no se puede (es de otro usuario) o falla el
    # cambio, se queda como estaba.
    if [[ -e "$target" ]] && ! mv "$target" "$old" 2>/dev/null; then
        rm -rf "$staging"
        echo "No se puede sustituir $target (¿la instaló otro usuario?)." \
             "Actualízala desde Taller › Buscar actualizaciones…" >&2
        exit 1
    fi
    if ! mv "$staging" "$target"; then
        [[ -e "$old" ]] && mv "$old" "$target"
        echo "No se ha podido instalar en $target." >&2
        exit 1
    fi
    rm -rf "$old"

    local version
    version=$(defaults read "$target/Contents/Info" CFBundleShortVersionString 2>/dev/null || echo "?")
    echo "Instalada en $target (versión $version)"
}

main "$@"
