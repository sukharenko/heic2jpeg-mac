#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
PROJECT_PATH="${ROOT_DIR}/HEIC2JPEG.xcodeproj"
SCHEME="HEIC2JPEG"
CONFIGURATION="Release"
DIST_DIR="${ROOT_DIR}/dist"
WORK_DIR="$(mktemp -d "${TMPDIR:-/tmp}/heic2jpeg-package.XXXXXX")"
INSTALL_LOCALLY=false

for arg in "$@"; do
    case "$arg" in
        --install)
            INSTALL_LOCALLY=true
            ;;
        -h|--help)
            echo "Usage: $0 [--install]"
            echo "  Builds Release HEIC2JPEG.app and creates .dmg and .pkg installers in ./dist/"
            echo "  --install   Also copies HEIC2JPEG.app into /Applications"
            exit 0
            ;;
        *)
            echo "Unknown argument: $arg" >&2
            exit 1
            ;;
    esac
done

cleanup() {
    rm -rf "$WORK_DIR"
}
trap cleanup EXIT

DERIVED_DATA="${WORK_DIR}/DerivedData"

echo "==> Building ${SCHEME} (${CONFIGURATION})..."
xcodebuild \
    -project "$PROJECT_PATH" \
    -scheme "$SCHEME" \
    -configuration "$CONFIGURATION" \
    -derivedDataPath "$DERIVED_DATA" \
    -destination 'platform=macOS' \
    build | tail -n 20

APP_PATH="${DERIVED_DATA}/Build/Products/${CONFIGURATION}/HEIC2JPEG.app"
if [[ ! -d "$APP_PATH" ]]; then
    echo "Error: built app not found at ${APP_PATH}" >&2
    exit 1
fi

INFO_PLIST="${APP_PATH}/Contents/Info.plist"
VERSION="$(/usr/libexec/PlistBuddy -c 'Print :CFBundleShortVersionString' "$INFO_PLIST")"
BUNDLE_ID="$(/usr/libexec/PlistBuddy -c 'Print :CFBundleIdentifier' "$INFO_PLIST")"

mkdir -p "$DIST_DIR"
DMG_PATH="${DIST_DIR}/HEIC2JPEG.dmg"
PKG_PATH="${DIST_DIR}/HEIC2JPEG.pkg"
rm -f "${DIST_DIR}"/*.dmg "${DIST_DIR}"/*.pkg "${DIST_DIR}/checksums.txt"

echo "==> Creating DMG (${DMG_PATH})..."
DMG_STAGING="${WORK_DIR}/dmg-staging"
mkdir -p "$DMG_STAGING"
ditto "$APP_PATH" "${DMG_STAGING}/HEIC2JPEG.app"
ln -s /Applications "${DMG_STAGING}/Applications"

hdiutil create \
    -volname "HEIC2JPEG ${VERSION}" \
    -srcfolder "$DMG_STAGING" \
    -ov \
    -format UDZO \
    "$DMG_PATH" >/dev/null

echo "==> Creating PKG (${PKG_PATH})..."
PKG_STAGING="${WORK_DIR}/pkg-root"
mkdir -p "${PKG_STAGING}/Applications"
ditto "$APP_PATH" "${PKG_STAGING}/Applications/HEIC2JPEG.app"

COMPONENT_PLIST="${WORK_DIR}/components.plist"
cat > "$COMPONENT_PLIST" <<'EOF'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<array>
    <dict>
        <key>BundleHasStrictIdentifier</key>
        <true/>
        <key>BundleIsRelocatable</key>
        <false/>
        <key>BundleIsVersionChecked</key>
        <true/>
        <key>BundleOverwriteAction</key>
        <string>upgrade</string>
        <key>RootRelativeBundlePath</key>
        <string>Applications/HEIC2JPEG.app</string>
    </dict>
</array>
</plist>
EOF

COMPONENT_PKG="${WORK_DIR}/HEIC2JPEG-component.pkg"
pkgbuild \
    --root "$PKG_STAGING" \
    --component-plist "$COMPONENT_PLIST" \
    --identifier "$BUNDLE_ID" \
    --version "$VERSION" \
    --install-location "/" \
    "$COMPONENT_PKG" >/dev/null

productbuild \
    --package "$COMPONENT_PKG" \
    "$PKG_PATH" >/dev/null

echo "==> Generating SHA-256 checksums..."
(
    cd "$DIST_DIR"
    shasum -a 256 "$(basename "$DMG_PATH")" "$(basename "$PKG_PATH")" > checksums.txt
)

if [[ "$INSTALL_LOCALLY" == true ]]; then
    echo "==> Installing to /Applications/HEIC2JPEG.app..."
    pkill -x HEIC2JPEG >/dev/null 2>&1 || true
    rm -rf "/Applications/HEIC2JPEG.app"
    ditto "$APP_PATH" "/Applications/HEIC2JPEG.app"
    echo "Installed /Applications/HEIC2JPEG.app"
fi

echo ""
echo "Done! Artifacts created in ${DIST_DIR}:"
ls -lh "$DMG_PATH" "$PKG_PATH" "${DIST_DIR}/checksums.txt"
