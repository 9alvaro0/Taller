# Firma de Taller con un certificado propio. Lo cargan install.sh, release.sh y
# crear-certificado.sh con `source`.
#
# Sin una identidad fija, Xcode firma "ad-hoc" y cada compilación es, para macOS, una app
# distinta: tras cada actualización vuelve a pedir los permisos de Automatización (Spotify,
# Música). Con un certificado propio y siempre el mismo, el requisito de firma no cambia y los
# permisos se conservan. Se crea una vez con scripts/crear-certificado.sh.
#
# Xcode sigue compilando con firma ad-hoc y después se vuelve a firmar la app entera con
# codesign: Xcode puede rechazar un certificado autofirmado que macOS no da por de confianza;
# codesign firma igual con él.

# Nombre (CN) del certificado. TALLER_SIGN_IDENTITY lo cambia, p. ej. para probar.
taller_sign_name="${TALLER_SIGN_IDENTITY:-Taller (firma local)}"

# ¿Hay en los llaveros un certificado de firma de código con ese nombre y su clave privada?
# Sin `-v`: es autofirmado y macOS no lo da por "válido", pero sirve para firmar.
#
# Las comprobaciones guardan la salida antes de buscar en ella: con `cmd | grep -q` y
# `set -o pipefail` (install.sh, release.sh), grep sale al encontrar la línea, `cmd` recibe
# SIGPIPE y la tubería cuenta como fallo aunque lo buscado esté.
taller_has_sign_identity() {
    # TALLER_KEYCHAIN: buscar solo en ese llavero (para probar sin tocar el de inicio de sesión).
    local identities
    identities=$(security find-identity -p codesigning ${TALLER_KEYCHAIN:+"$TALLER_KEYCHAIN"} 2>/dev/null || true)
    [[ "$identities" == *"\"$taller_sign_name\""* ]]
}

# Vuelve a firmar la app $1 con el certificado: primero lo de dentro (Sparkle, taller-hook) y
# después el paquete. Conserva los entitlements y opciones que puso Xcode, pero no el requisito
# de firma: el ad-hoc va atado al hash de cada compilación, justo lo que se quiere evitar.
# Falla si no queda una firma válida.
taller_sign_app() {
    local app="$1"
    codesign --force --deep --timestamp=none --preserve-metadata=entitlements,flags \
        ${TALLER_KEYCHAIN:+--keychain "$TALLER_KEYCHAIN"} \
        --sign "$taller_sign_name" "$app" \
        && codesign --verify --deep --strict "$app" \
        && taller_signed_with_identity "$app"
}

# ¿La app $1 está firmada con el certificado y no ad-hoc?
taller_signed_with_identity() {
    local details
    details=$(codesign -dvv "$1" 2>&1 || true)
    [[ "$details" == *"Authority=$taller_sign_name"* ]]
}
