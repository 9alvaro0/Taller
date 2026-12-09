#!/bin/bash
# Publica una versión de Taller: sube la versión, compila en Release, firma la actualización con
# la clave EdDSA del llavero y crea la release en GitHub con Taller.zip y appcast.xml. Las
# instalaciones existentes la ven en Taller › Buscar actualizaciones… (o solas, al rato).
#
#   scripts/release.sh 1.9                  publica la 1.9
#   scripts/release.sh 1.9 --notas n.md     con notas propias (Markdown) en vez de las de los commits
#   scripts/release.sh 1.9 --dry-run        lo hace todo menos commit, push y release
#   scripts/release.sh 1.9 --reanudar       si falló al crear la release con la versión ya subida
#
# Hasta el commit no se toca nada fuera de esta máquina; si algo falla antes, project.yml vuelve
# a como estaba.
set -euo pipefail

cd "$(dirname "$0")/.."

repo="MarioB03/Taller"
derived="build/release"
dist="build/dist"
tools="$derived/SourcePackages/artifacts/sparkle/Sparkle/bin"

usage() {
    echo "Uso: scripts/release.sh <versión> [--notas <fichero>] [--dry-run] [--reanudar]" >&2
    exit 2
}

fail() {
    echo "$*" >&2
    exit 1
}

# ¿$1 es una versión mayor que $2? Compara por componentes numéricos: 1.10 > 1.9.
version_gt() {
    local IFS=.
    local -a a=($1) b=($2)
    local i
    for ((i = 0; i < ${#a[@]} || i < ${#b[@]}; i++)); do
        local x=${a[i]:-0} y=${b[i]:-0}
        if ((10#$x > 10#$y)); then return 0; fi
        if ((10#$x < 10#$y)); then return 1; fi
    done
    return 1
}

# Valor de un ajuste de project.yml del tipo `    CLAVE: "valor"`.
setting() {
    sed -n "s/^ *$1: \"\(.*\)\"\$/\1/p" project.yml | head -1
}

# Solo para probar la comparación de versiones sin publicar nada.
if [[ "${1:-}" == "--compara" ]]; then
    if version_gt "$2" "$3"; then echo "mayor"; else echo "no mayor"; fi
    exit 0
fi

version=""
notes_file=""
dry_run=false
resume=false
while (($# > 0)); do
    case "$1" in
        --notas) notes_file="${2:-}"; [[ -n "$notes_file" ]] || usage; shift 2 ;;
        --dry-run) dry_run=true; shift ;;
        --reanudar) resume=true; shift ;;
        -*) usage ;;
        *) [[ -z "$version" ]] || usage; version="$1"; shift ;;
    esac
done
[[ "$version" =~ ^[0-9]+(\.[0-9]+){1,2}$ ]] || usage
tag="v$version"

# --- 1. Comprobaciones: todas antes de cambiar nada ------------------------------------------

for tool in xcodegen gh; do
    command -v "$tool" >/dev/null 2>&1 || fail "Falta $tool: brew install $tool"
done
[[ -z "$notes_file" || -f "$notes_file" ]] || fail "No existe el fichero de notas: $notes_file"

branch=$(git rev-parse --abbrev-ref HEAD)
if [[ "$branch" != "main" ]]; then
    $dry_run || fail "Las versiones se publican desde main (estás en $branch)."
    echo "Aviso: estás en $branch; una publicación real exige main."
fi
[[ -z "$(git status --porcelain)" ]] || fail "Hay cambios sin commitear. Déjalo limpio antes de publicar."

if ! $dry_run; then
    git fetch --quiet origin main
    [[ "$(git rev-parse HEAD)" == "$(git rev-parse origin/main)" ]] \
        || $resume || fail "main no está al día con origin/main (haz pull o push antes)."
    gh auth status >/dev/null 2>&1 || fail "gh no está autenticado: gh auth login"
    if git rev-parse -q --verify "refs/tags/$tag" >/dev/null \
            || [[ -n "$(git ls-remote --tags origin "$tag")" ]]; then
        fail "La versión $version ya está publicada (existe el tag $tag)."
    fi
fi

# Siempre el mismo certificado (scripts/firma.sh): si una versión sale con otra firma, macOS
# vuelve a pedir los permisos de Automatización a quien actualice.
source scripts/firma.sh
sign=true
if ! taller_has_sign_identity; then
    $dry_run || fail "No tienes el certificado \"$taller_sign_name\" en tu llavero. Créalo con" \
        "scripts/crear-certificado.sh o tráelo de su copia con --importar."
    echo "Aviso: sin el certificado \"$taller_sign_name\"; con --dry-run se deja la firma ad-hoc."
    sign=false
fi

current=$(setting MARKETING_VERSION)
build=$(setting CURRENT_PROJECT_VERSION)
public_key=$(setting SPARKLE_PUBLIC_KEY)
[[ -n "$current" && "$build" =~ ^[0-9]+$ ]] || fail "No se ha podido leer la versión de project.yml."
if $resume; then
    [[ "$current" == "$version" ]] \
        || fail "--reanudar es para una versión ya subida en project.yml (está en $current, no en $version)."
else
    version_gt "$version" "$current" || fail "La versión $version no es mayor que la actual ($current)."
fi

# Las herramientas de Sparkle vienen con el paquete; si aún no se ha compilado, se resuelve.
if [[ ! -x "$tools/generate_appcast" ]]; then
    echo "Descargando las herramientas de Sparkle…"
    xcodegen generate --quiet
    xcodebuild -project Taller.xcodeproj -scheme Taller -derivedDataPath "$derived" \
        -resolvePackageDependencies -quiet >/dev/null
fi
[[ -x "$tools/generate_appcast" ]] || fail "No se encuentran las herramientas de Sparkle en $tools."

# TALLER_ED_KEY_FILE (solo con --dry-run): firma con una clave de un fichero para probar el
# script sin la clave real del llavero.
key_args=()
if [[ -n "${TALLER_ED_KEY_FILE:-}" ]]; then
    $dry_run || fail "TALLER_ED_KEY_FILE solo vale con --dry-run."
    key_args=(--ed-key-file "$TALLER_ED_KEY_FILE")
else
    [[ -n "$public_key" ]] || fail "project.yml no tiene SPARKLE_PUBLIC_KEY. Genera la clave con $tools/generate_keys."
    keychain_key=$("$tools/generate_keys" -p 2>/dev/null || true)
    [[ -n "$keychain_key" ]] || fail "No hay clave de firma en tu llavero. Solo puede publicar quien la tiene."
    [[ "$keychain_key" == "$public_key" ]] \
        || fail "La clave de tu llavero no es la de project.yml (SPARKLE_PUBLIC_KEY)."
fi

# --- 2. Versión -----------------------------------------------------------------------------

# Desde HEAD y no desde el índice: si falla el commit, project.yml ya está en el índice.
restore_project() { git checkout --quiet HEAD -- project.yml; }
if ! $resume; then
    build=$((build + 1))
    trap restore_project EXIT
    perl -pi -e "s/^(\\s*MARKETING_VERSION: )\".*\"/\$1\"$version\"/; s/^(\\s*CURRENT_PROJECT_VERSION: )\".*\"/\$1\"$build\"/" project.yml
    [[ "$(setting MARKETING_VERSION)" == "$version" && "$(setting CURRENT_PROJECT_VERSION)" == "$build" ]] \
        || fail "No se ha podido cambiar la versión en project.yml."
fi
echo "Taller $version (build $build)"

# --- 3. Tests y compilación -----------------------------------------------------------------

echo "Pasando los tests…"
swift test --package-path Packages/TallerCore --quiet >/dev/null 2>&1 \
    || fail "Los tests fallan: swift test --package-path Packages/TallerCore"

# Universal (Apple Silicon e Intel): sin el destino genérico solo sale la arquitectura de este Mac.
echo "Compilando en Release…"
xcodegen generate --quiet
if ! xcodebuild -project Taller.xcodeproj -scheme Taller -configuration Release \
        -destination 'generic/platform=macOS' -derivedDataPath "$derived" build -quiet; then
    fail "La compilación ha fallado. Si el error habla del plugin SwiftTermBuildInfoPlugin," \
         "abre Taller.xcodeproj en Xcode y pulsa Trust & Enable."
fi
built="$derived/Build/Products/Release/Taller.app"
[[ -d "$built" ]] || fail "No se encuentra $built tras compilar."
built_version=$(defaults read "$PWD/$built/Contents/Info" CFBundleShortVersionString)
[[ "$built_version" == "$version" ]] || fail "La app compilada dice $built_version, no $version."
archs=$(lipo -archs "$built/Contents/MacOS/Taller")
[[ "$archs" == *arm64* && "$archs" == *x86_64* ]] || fail "La app no ha salido universal (solo $archs)."
if $sign; then
    echo "Firmando con \"$taller_sign_name\"…"
    taller_sign_app "$built" || fail "No se ha podido firmar la app con \"$taller_sign_name\"."
fi

# --- 4. Notas -------------------------------------------------------------------------------

rm -rf "$dist"
mkdir -p "$dist"
notes_md="$dist/notas.md"
if [[ -n "$notes_file" ]]; then
    cp "$notes_file" "$notes_md"
else
    # Asuntos de los commits feat:/fix: desde la versión anterior (o todos si es la primera).
    previous=$(git describe --tags --abbrev=0 --match 'v*' 2>/dev/null || true)
    git log --no-merges --pretty=%s ${previous:+"$previous..HEAD"} \
        | sed -nE 's/^(feat|fix)(\([^)]*\))?: (.*)$/- \3/p' > "$notes_md"
    [[ -s "$notes_md" ]] || echo "- Mejoras y correcciones." > "$notes_md"
fi

# El aviso de Sparkle enseña HTML: una lista con las líneas "- …" y párrafos con el resto.
{
    echo "<ul>"
    sed -e 's/&/\&amp;/g' -e 's/</\&lt;/g' -e 's/>/\&gt;/g' "$notes_md" \
        | sed -nE 's/^[-*] (.*)$/<li>\1<\/li>/p'
    echo "</ul>"
} > "$dist/Taller.html"

# --- 5 y 6. Zip y appcast firmado -----------------------------------------------------------

echo "Empaquetando y firmando…"
ditto -c -k --keepParent "$built" "$dist/Taller.zip"
mv "$notes_md" "$dist/../notas-$version.md"
notes_md="$dist/../notas-$version.md"
# (La expansión rara es por bash 3.2 de macOS: un array vacío con `set -u` da error.)
"$tools/generate_appcast" ${key_args[@]+"${key_args[@]}"} --embed-release-notes \
    --download-url-prefix "https://github.com/$repo/releases/download/$tag/" "$dist" >/dev/null
# generate_appcast solo firma si la clave corresponde al SUPublicEDKey de la app compilada.
if ! grep -q 'sparkle:edSignature=' "$dist/appcast.xml"; then
    [[ -n "${TALLER_ED_KEY_FILE:-}" ]] \
        || fail "El appcast ha salido sin firma: la clave del llavero no corresponde a la app compilada."
    echo "Aviso: appcast sin firma (la clave de prueba no es la de SPARKLE_PUBLIC_KEY)."
fi
grep -q "releases/download/$tag/Taller.zip" "$dist/appcast.xml" || fail "El appcast no apunta a la descarga de $tag."

echo
echo "Notas de la versión:"
cat "$notes_md"
echo

if $dry_run; then
    echo "Prueba terminada: $dist/Taller.zip y $dist/appcast.xml listos. No se ha publicado nada."
    exit 0
fi

# --- 7 y 8. Commit, push y release ----------------------------------------------------------

if ! $resume; then
    git add project.yml
    git commit --quiet -m "release: $version"
    trap - EXIT
fi
git push --quiet origin main \
    || fail "No se ha podido subir main. La versión ya está commiteada:" \
            "cuando esté resuelto, scripts/release.sh $version --reanudar"

# El tag lo crea GitHub al publicar, sobre el commit que se ha compilado: si esto falla no queda
# tag y vale con --reanudar.
if ! gh release create "$tag" --repo "$repo" --target "$(git rev-parse HEAD)" --title "Taller $version" \
        --notes-file "$notes_md" "$dist/Taller.zip" "$dist/appcast.xml"; then
    fail "No se ha podido crear la release. La versión ya está subida a main:" \
         "cuando esté resuelto, scripts/release.sh $version --reanudar"
fi
git fetch --quiet --tags origin

# El trabajo diario va en la rama `develop`: se le devuelve la versión recién publicada. Solo
# avanza si no tiene nada que main no tenga; si no, se avisa y se hace a mano.
if git ls-remote --exit-code --heads origin develop >/dev/null 2>&1; then
    if git push --quiet origin main:develop 2>/dev/null; then
        git fetch --quiet origin develop
        echo "La rama develop ya está al nivel de main."
    else
        echo "Aviso: develop tiene cambios que no están en main; lleva la versión a mano:" \
             "git checkout develop && git pull && git merge main && git push"
    fi
fi

echo "Publicada Taller $version: https://github.com/$repo/releases/tag/$tag"
