#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "$0")/.." && pwd)"
DIST_DIR="${ROOT_DIR}/dist"
DMG_PATH="${DIST_DIR}/FuzzyFinder.dmg"
MOUNT_DIR="/tmp/fuzzyfinder-verify-mount-$$"
CLEAN_INSTALL_DIR="/tmp/fuzzyfinder-verify-install-$$"
CLEAN_HOME="/tmp/fuzzyfinder-verify-home-$$"

cleanup() {
    if mount | grep -q "${MOUNT_DIR}"; then
        hdiutil detach "${MOUNT_DIR}" -force >/dev/null 2>&1 || true
    fi
    rm -rf "${MOUNT_DIR}" "${CLEAN_INSTALL_DIR}" "${CLEAN_HOME}"
}
trap cleanup EXIT

echo "==> 1. Verifying DMG checksum and integrity..."
(cd "${DIST_DIR}" && shasum -a 256 -c SHA256SUMS.txt)
hdiutil verify "${DMG_PATH}"

echo "==> 2. Mounting DMG and installing to clean staging directory..."
mkdir -p "${MOUNT_DIR}" "${CLEAN_INSTALL_DIR}" "${CLEAN_HOME}"
hdiutil attach "${DMG_PATH}" -mountpoint "${MOUNT_DIR}" -nobrowse -readonly

test -L "${MOUNT_DIR}/Applications"
test -d "${MOUNT_DIR}/FuzzyFinder.app"
cp -R "${MOUNT_DIR}/FuzzyFinder.app" "${CLEAN_INSTALL_DIR}/FuzzyFinder.app"

APP="${CLEAN_INSTALL_DIR}/FuzzyFinder.app"
MAIN_BIN="${APP}/Contents/MacOS/FuzzyFinder"
FD_BIN="${APP}/Contents/Helpers/fd"
SPARKLE_BIN="${APP}/Contents/Frameworks/Sparkle.framework/Versions/B/Sparkle"

test -f "${SPARKLE_BIN}"

echo "==> 3. Checking architectures (lipo -info)..."
lipo -info "${MAIN_BIN}"
lipo -info "${FD_BIN}"
lipo -info "${SPARKLE_BIN}"

echo "==> 4. Verifying zero non-system dylib links (otool -L)..."
for BIN in "${MAIN_BIN}" "${FD_BIN}" "${SPARKLE_BIN}"; do
    echo "Checking ${BIN}:"
    otool -L "${BIN}"
    BAD_LIBS="$(otool -L "${BIN}" | grep '^[[:space:]]' | awk '{print $1}' | grep -vE '^(/usr/lib/|/System/Library/|@rpath/)' || true)"
    if [[ -n "${BAD_LIBS}" ]]; then
        echo "ERROR: Non-system dylib dependency detected in ${BIN}: ${BAD_LIBS}" >&2
        exit 1
    fi
done

echo "==> 5. Verifying code signature..."
codesign --verify --deep --strict --verbose=2 "${APP}"

echo "==> 6. Stripped-PATH clean-room execution test (PATH=/usr/bin:/bin)..."
FD_VER="$(env -i PATH=/usr/bin:/bin HOME="${CLEAN_HOME}" "${FD_BIN}" --version)"
echo "Bundled fd under stripped PATH: ${FD_VER}"

# Create a sample file in clean HOME and verify bundled fd finds it under stripped PATH
touch "${CLEAN_HOME}/clean_room_probe.txt"
PROBE_HIT="$(env -i PATH=/usr/bin:/bin HOME="${CLEAN_HOME}" "${FD_BIN}" --color never clean_room_probe "${CLEAN_HOME}")"
if [[ "${PROBE_HIT}" != *"clean_room_probe.txt"* ]]; then
    echo "ERROR: Bundled fd failed probe search under stripped PATH" >&2
    exit 1
fi
echo "Bundled fd probe search hit: ${PROBE_HIT}"

if [[ "${SKIP_GUI_LAUNCH:-0}" != "1" ]]; then
    # Launch the GUI app briefly under stripped PATH to verify zero dyld/startup crashes
    env -i PATH=/usr/bin:/bin HOME="${CLEAN_HOME}" USER="${USER:-nobody}" FUZZYFINDER_DISABLE_UPDATER=1 "${MAIN_BIN}" --login-launch >/tmp/fuzzyfinder-launch-$$.log 2>&1 &
    APP_PID=$!
    sleep 2
    if ! kill -0 "${APP_PID}" 2>/dev/null; then
        echo "ERROR: FuzzyFinder.app exited prematurely on clean-room launch!" >&2
        cat "/tmp/fuzzyfinder-launch-$$.log" >&2 || true
        rm -f "/tmp/fuzzyfinder-launch-$$.log"
        exit 1
    fi
    kill "${APP_PID}" 2>/dev/null || true
    wait "${APP_PID}" 2>/dev/null || true
    rm -f "/tmp/fuzzyfinder-launch-$$.log"
fi

echo "==> ALL CLEAN-ROOM DMG VERIFICATION CHECKS PASSED!"
