#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "$0")/.." && pwd)"
APP_NAME="FuzzyFinder"
DIST_DIR="${ROOT_DIR}/dist"
STAGE_DIR="/tmp/fuzzyfinder-stage-$$"
SCRATCH_DIR="${SCRATCH_DIR:-/tmp/fuzzyfinder-build}"
CODESIGN_IDENTITY="${CODESIGN_IDENTITY:--}"

cleanup() {
    rm -rf "${STAGE_DIR}"
}
trap cleanup EXIT

# Locate fd binary to bundle (zero Homebrew runtime dependency after bundling)
FD_SOURCE="${FD_BINARY_PATH:-}"
if [[ -z "${FD_SOURCE}" ]]; then
    if command -v fd >/dev/null 2>&1; then
        FD_SOURCE="$(command -v fd)"
    elif [[ -x "/opt/homebrew/bin/fd" ]]; then
        FD_SOURCE="/opt/homebrew/bin/fd"
    elif [[ -x "/usr/local/bin/fd" ]]; then
        FD_SOURCE="/usr/local/bin/fd"
    else
        echo "Error: Could not find 'fd' binary. Install with 'brew install fd' or set FD_BINARY_PATH." >&2
        exit 1
    fi
fi

# Resolve symlinks so we copy the actual Mach-O binary
FD_REAL="$(python3 -c 'import os,sys; print(os.path.realpath(sys.argv[1]))' "${FD_SOURCE}")"
echo "==> Bundling fd from: ${FD_REAL}"

# Verify fd only links system dylibs before bundling
if otool -L "${FD_REAL}" | tail -n +2 | awk '{print $1}' | grep -vE '^(/usr/lib/|/System/Library/)' ; then
    echo "Error: fd binary links non-system libraries!" >&2
    exit 1
fi

echo "==> Building ${APP_NAME} (Release)..."
swift build -c release --package-path "${ROOT_DIR}" --scratch-path "${SCRATCH_DIR}"
BIN_DIR="$(swift build -c release --package-path "${ROOT_DIR}" --scratch-path "${SCRATCH_DIR}" --show-bin-path)"
BIN_PATH="${BIN_DIR}/${APP_NAME}"

if [[ ! -x "${BIN_PATH}" ]]; then
    echo "Error: Built executable not found at ${BIN_PATH}" >&2
    exit 1
fi

SPARKLE_FRAMEWORK=""
for CANDIDATE in \
    "${BIN_DIR}/Sparkle.framework" \
    "${SCRATCH_DIR}/artifacts/sparkle/Sparkle/Sparkle.xcframework/macos-arm64_x86_64/Sparkle.framework"; do
    if [[ -d "${CANDIDATE}" ]]; then
        SPARKLE_FRAMEWORK="${CANDIDATE}"
        break
    fi
done

if [[ -z "${SPARKLE_FRAMEWORK}" ]]; then
    echo "Error: Sparkle.framework not found in ${BIN_DIR} or ${SCRATCH_DIR}/artifacts." >&2
    exit 1
fi
echo "==> Bundling Sparkle.framework from: ${SPARKLE_FRAMEWORK}"

echo "==> Generating AppIcon.icns..."
mkdir -p "${STAGE_DIR}/AppIcon.iconset"
swift "${ROOT_DIR}/scripts/generate_icon.swift" "${STAGE_DIR}/AppIcon.iconset"
iconutil -c icns "${STAGE_DIR}/AppIcon.iconset" -o "${STAGE_DIR}/AppIcon.icns"

echo "==> Assembling ${APP_NAME}.app bundle..."
APP_BUNDLE="${STAGE_DIR}/${APP_NAME}.app"
mkdir -p "${APP_BUNDLE}/Contents/MacOS" \
         "${APP_BUNDLE}/Contents/Frameworks" \
         "${APP_BUNDLE}/Contents/Helpers" \
         "${APP_BUNDLE}/Contents/Resources"

cp "${BIN_PATH}" "${APP_BUNDLE}/Contents/MacOS/${APP_NAME}"
cp "${FD_REAL}" "${APP_BUNDLE}/Contents/Helpers/fd"
ditto "${SPARKLE_FRAMEWORK}" "${APP_BUNDLE}/Contents/Frameworks/Sparkle.framework"
chmod 755 "${APP_BUNDLE}/Contents/MacOS/${APP_NAME}" "${APP_BUNDLE}/Contents/Helpers/fd"

if ! otool -l "${APP_BUNDLE}/Contents/MacOS/${APP_NAME}" | grep -q '@executable_path/../Frameworks'; then
    install_name_tool -add_rpath "@executable_path/../Frameworks" "${APP_BUNDLE}/Contents/MacOS/${APP_NAME}"
fi

cp "${ROOT_DIR}/Resources/Info.plist" "${APP_BUNDLE}/Contents/Info.plist"
cp "${STAGE_DIR}/AppIcon.icns" "${APP_BUNDLE}/Contents/Resources/AppIcon.icns"
cp "${ROOT_DIR}/THIRD_PARTY_NOTICES.md" "${APP_BUNDLE}/Contents/Resources/THIRD_PARTY_NOTICES.md"

# Strip macOS provenance/FinderInfo xattrs so codesign never fails with detritus errors
xattr -cr "${APP_BUNDLE}"

echo "==> Signing ${APP_NAME}.app (identity: ${CODESIGN_IDENTITY})..."
SIGN_OPTS=(--force --sign "${CODESIGN_IDENTITY}")
if [[ "${CODESIGN_IDENTITY}" != "-" ]]; then
    SIGN_OPTS+=(--options runtime --timestamp)
fi

SPARKLE_DEST="${APP_BUNDLE}/Contents/Frameworks/Sparkle.framework"
for NESTED in \
    "${SPARKLE_DEST}/Versions/B/XPCServices/Installer.xpc" \
    "${SPARKLE_DEST}/Versions/B/XPCServices/Downloader.xpc" \
    "${SPARKLE_DEST}/Versions/B/Autoupdate" \
    "${SPARKLE_DEST}/Versions/B/Updater.app"; do
    if [[ -e "${NESTED}" ]]; then
        codesign "${SIGN_OPTS[@]}" "${NESTED}"
    fi
done
codesign "${SIGN_OPTS[@]}" "${SPARKLE_DEST}"
codesign "${SIGN_OPTS[@]}" "${APP_BUNDLE}/Contents/Helpers/fd"
codesign "${SIGN_OPTS[@]}" "${APP_BUNDLE}"
codesign --verify --deep --strict --verbose=2 "${APP_BUNDLE}"

echo "==> Packaging ${APP_NAME}.dmg..."
mkdir -p "${DIST_DIR}"
rm -rf "${DIST_DIR}/${APP_NAME}.app" "${DIST_DIR}/${APP_NAME}.dmg" "${DIST_DIR}/SHA256SUMS.txt"

DMG_STAGE="${STAGE_DIR}/dmg-root"
mkdir -p "${DMG_STAGE}"
cp -R "${APP_BUNDLE}" "${DMG_STAGE}/${APP_NAME}.app"
ln -s /Applications "${DMG_STAGE}/Applications"

cat > "${DMG_STAGE}/INSTALL.txt" <<'EOF'
FuzzyFinder — Installation
==========================
1. Drag FuzzyFinder.app into the Applications folder.
2. Open FuzzyFinder from Applications (press Control+Space anytime for Quick Search).

Note on ad-hoc signed builds:
If macOS Gatekeeper warns on first launch, right-click FuzzyFinder.app -> Open,
or run: xattr -dr com.apple.quarantine /Applications/FuzzyFinder.app
EOF

hdiutil create \
    -volname "${APP_NAME}" \
    -srcfolder "${DMG_STAGE}" \
    -ov \
    -format UDZO \
    -imagekey zlib-level=9 \
    "${DIST_DIR}/${APP_NAME}.dmg"

cp -R "${APP_BUNDLE}" "${DIST_DIR}/${APP_NAME}.app"

(cd "${DIST_DIR}" && shasum -a 256 "${APP_NAME}.dmg" > SHA256SUMS.txt)

echo "==> Done!"
ls -lh "${DIST_DIR}/${APP_NAME}.dmg"
cat "${DIST_DIR}/SHA256SUMS.txt"
