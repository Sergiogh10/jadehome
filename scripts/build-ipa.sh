#!/usr/bin/env bash
# Genera JadeHome.ipa (sin firmar) para instalarlo con SideStore, que lo re-firma con tu Apple ID.
#
# Uso:
#   ./scripts/build-ipa.sh              → build/JadeHome.ipa            (sin entitlements)
#   ./scripts/build-ipa.sh --app-group  → build/JadeHome-appgroup.ipa   (firma ad hoc con App Group)
#
# Configuración Release: apple/Config/Secrets.xcconfig (JH_CLIENT_KEY_RELEASE).
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
APPLE="$ROOT/apple"
BUILD="$ROOT/build"
APP_GROUP=0
for arg in "$@"; do
  case "$arg" in
    --app-group) APP_GROUP=1 ;;
    -h|--help) sed -n '2,8p' "$0"; exit 0 ;;
    *) echo "Opción desconocida: $arg" >&2; exit 2 ;;
  esac
done

# Si xcode-select apunta a las Command Line Tools, usa Xcode.app.
if ! xcodebuild -version >/dev/null 2>&1; then
  export DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer
fi
command -v xcodegen >/dev/null || { echo "Falta XcodeGen: brew install xcodegen" >&2; exit 1; }

SECRETS="$APPLE/Config/Secrets.xcconfig"
if [[ ! -f "$SECRETS" ]]; then
  echo "Falta $SECRETS (copia Secrets.example.xcconfig y rellénalo)." >&2; exit 1
fi
if grep -Eq '^JH_CLIENT_KEY_RELEASE *= *(pon-aqui.*)?$' "$SECRETS"; then
  echo "AVISO: JH_CLIENT_KEY_RELEASE está vacío o con el valor de ejemplo; la app no podrá hablar con producción." >&2
fi

NAME="JadeHome"
[[ $APP_GROUP -eq 1 ]] && NAME="JadeHome-appgroup"
ARCHIVE="$BUILD/$NAME.xcarchive"
IPA="$BUILD/$NAME.ipa"

rm -rf "$ARCHIVE" "$BUILD/Payload" "$IPA"
mkdir -p "$BUILD"

echo "→ Generando proyecto…"
xcodegen generate --spec "$APPLE/project.yml" --quiet

echo "→ Archivando (Release, sin firma)…"
xcodebuild archive \
  -project "$APPLE/JadeHome.xcodeproj" \
  -scheme JadeHome \
  -configuration Release \
  -destination 'generic/platform=iOS' \
  -archivePath "$ARCHIVE" \
  CODE_SIGNING_ALLOWED=NO CODE_SIGNING_REQUIRED=NO CODE_SIGN_IDENTITY="" \
  -quiet

APP="$ARCHIVE/Products/Applications/JadeHome.app"
[[ -d "$APP" ]] || { echo "No se encontró $APP" >&2; exit 1; }

if [[ $APP_GROUP -eq 1 ]]; then
  echo "→ Firma ad hoc con entitlements de App Group (SideStore los lee al re-firmar)…"
  # Primero las extensiones, después la app.
  codesign --force --sign - --entitlements "$APPLE/JadeHomeWidget/JadeHomeWidget.entitlements" "$APP/PlugIns/JadeHomeWidget.appex"
  codesign --force --sign - --entitlements "$APPLE/JadeHomeShare/JadeHomeShare.entitlements" "$APP/PlugIns/JadeHomeShare.appex"
  codesign --force --sign - --entitlements "$APPLE/JadeHome/JadeHome.entitlements" "$APP"
fi

echo "→ Empaquetando IPA…"
mkdir -p "$BUILD/Payload"
cp -R "$APP" "$BUILD/Payload/"
( cd "$BUILD" && zip -qry "$IPA" Payload )
rm -rf "$BUILD/Payload"

echo "✔ $IPA ($(du -h "$IPA" | cut -f1))"
