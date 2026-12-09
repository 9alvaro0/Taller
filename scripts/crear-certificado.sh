#!/bin/bash
# Crea, una sola vez, el certificado autofirmado con el que se firma Taller (ver scripts/firma.sh),
# lo guarda en el llavero de inicio de sesión y deja una copia con contraseña para otro Mac. Lo
# necesita quien publica versiones; para instalar desde el código es opcional.
#
#   scripts/crear-certificado.sh <copia.p12>             crea el certificado y su copia
#   scripts/crear-certificado.sh --importar <copia.p12>  lo trae de esa copia (otro Mac)
#
# Guarda la copia fuera del repo, junto a la clave de Sparkle: con otro certificado, macOS ve
# otra app y vuelve a pedir los permisos de Automatización, una vez, a quien actualice.
set -euo pipefail

cd "$(dirname "$0")/.."
source scripts/firma.sh

# TALLER_KEYCHAIN (en firma.sh) solo para probar el script sin tocar el llavero de inicio de sesión.
keychain="${TALLER_KEYCHAIN:-$HOME/Library/Keychains/login.keychain-db}"

fail() {
    echo "$*" >&2
    exit 1
}

usage() {
    echo "Uso: scripts/crear-certificado.sh <copia.p12> | --importar <copia.p12>" >&2
    exit 2
}

# Contraseña de la copia: TALLER_P12_PASSWORD (para probar) o preguntada sin eco.
ask_password() {
    if [[ -n "${TALLER_P12_PASSWORD:-}" ]]; then
        password="$TALLER_P12_PASSWORD"
        return
    fi
    read -r -s -p "$1" password
    echo
    [[ -n "$password" ]] || fail "La contraseña no puede estar vacía."
}

import_p12() {
    # -T: codesign puede usar la clave sin preguntar cada vez.
    security import "$1" -k "$keychain" -f pkcs12 -P "$password" -T /usr/bin/codesign >/dev/null \
        || fail "No se ha podido importar $1 (¿contraseña incorrecta?)."
    taller_has_sign_identity || fail "Se ha importado, pero codesign no ve \"$taller_sign_name\"."
}

case "${1:-}" in
"" | -h | --help)
    usage
    ;;
--importar)
    file="${2:-}"
    [[ -n "$file" ]] || usage
    [[ -f "$file" ]] || fail "No existe $file."
    ! taller_has_sign_identity || fail "Ya tienes el certificado \"$taller_sign_name\"."
    ask_password "Contraseña de la copia: "
    import_p12 "$file"
    echo "Certificado \"$taller_sign_name\" importado."
    ;;
-*)
    usage
    ;;
*)
    backup="$1"
    ! taller_has_sign_identity || fail "Ya tienes el certificado \"$taller_sign_name\". No hace falta crear otro."
    [[ ! -e "$backup" ]] || fail "Ya existe $backup. Elige otro nombre para la copia."
    case "$(cd "$(dirname "$backup")" 2>/dev/null && pwd -P)/" in
        "$(pwd -P)"/*) fail "La copia no puede ir dentro del repo." ;;
        /) fail "No existe la carpeta de $backup." ;;
    esac
    ask_password "Contraseña para la copia: "

    work=$(mktemp -d)
    trap 'rm -rf "$work"' EXIT
    cat > "$work/openssl.cnf" <<EOF
[req]
distinguished_name = dn
x509_extensions = ext
prompt = no
[dn]
CN = $taller_sign_name
[ext]
basicConstraints = critical, CA:false
keyUsage = critical, digitalSignature
extendedKeyUsage = critical, codeSigning
EOF
    # /usr/bin/openssl (LibreSSL): su PKCS#12 lo entiende `security import`; el de OpenSSL 3
    # de Homebrew no, sin -legacy.
    /usr/bin/openssl req -x509 -newkey rsa:2048 -nodes -sha256 -days 3650 \
        -config "$work/openssl.cnf" -keyout "$work/key.pem" -out "$work/cert.pem" 2>/dev/null
    /usr/bin/openssl pkcs12 -export -inkey "$work/key.pem" -in "$work/cert.pem" \
        -name "$taller_sign_name" -passout "pass:$password" -out "$work/copia.p12"
    import_p12 "$work/copia.p12"
    cp "$work/copia.p12" "$backup"
    chmod 600 "$backup"
    echo "Certificado \"$taller_sign_name\" creado en tu llavero (válido 10 años)."
    echo "Copia en $backup: guárdala junto a la clave de Sparkle."
    ;;
esac
