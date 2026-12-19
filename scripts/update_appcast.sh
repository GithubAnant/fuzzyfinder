#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "$0")/.." && pwd)"
SCRATCH_DIR="${SCRATCH_DIR:-/tmp/fuzzyfinder-build}"
DMG_PATH="${1:-${ROOT_DIR}/dist/FuzzyFinder.dmg}"
ACCOUNT="${SPARKLE_KEYCHAIN_ACCOUNT:-com.akshat2474.FuzzyFinder}"

SIGN_UPDATE="${SCRATCH_DIR}/artifacts/sparkle/Sparkle/bin/sign_update"
if [[ ! -x "${SIGN_UPDATE}" ]]; then
    echo "Error: Sparkle sign_update not found at ${SIGN_UPDATE}. Run 'swift package resolve --scratch-path ${SCRATCH_DIR}' first." >&2
    exit 1
fi
if [[ ! -f "${DMG_PATH}" ]]; then
    echo "Error: DMG not found at ${DMG_PATH}. Run 'make dmg' first." >&2
    exit 1
fi

SHORT_VERSION="$(/usr/libexec/PlistBuddy -c 'Print :CFBundleShortVersionString' "${ROOT_DIR}/Resources/Info.plist")"
BUILD_VERSION="$(/usr/libexec/PlistBuddy -c 'Print :CFBundleVersion' "${ROOT_DIR}/Resources/Info.plist")"
MIN_MACOS="$(/usr/libexec/PlistBuddy -c 'Print :LSMinimumSystemVersion' "${ROOT_DIR}/Resources/Info.plist")"
PUB_DATE="$(LC_ALL=C date -u '+%a, %d %b %Y %H:%M:%S +0000')"
DOWNLOAD_URL="https://github.com/akshat2474/fuzzyfinder/releases/download/v${SHORT_VERSION}/FuzzyFinder.dmg"
RELEASE_NOTES_URL="https://github.com/akshat2474/fuzzyfinder/releases/tag/v${SHORT_VERSION}"

echo "==> Signing ${DMG_PATH} with Sparkle EdDSA (account: ${ACCOUNT})..."
SIGN_OUTPUT="$("${SIGN_UPDATE}" --account "${ACCOUNT}" "${DMG_PATH}")"
echo "${SIGN_OUTPUT}"

ED_SIG="$(echo "${SIGN_OUTPUT}" | sed -n 's/.*sparkle:edSignature="\([^"]*\)".*/\1/p')"
LENGTH="$(echo "${SIGN_OUTPUT}" | sed -n 's/.*length="\([^"]*\)".*/\1/p')"

if [[ -z "${ED_SIG}" || -z "${LENGTH}" ]]; then
    echo "Error: Failed to parse EdDSA signature or length from sign_update output." >&2
    exit 1
fi

cat > "${ROOT_DIR}/appcast.xml" <<EOF
<?xml version="1.0" encoding="utf-8"?>
<rss version="2.0" xmlns:sparkle="http://www.andymatuschak.org/xml-namespaces/sparkle" xmlns:dc="http://purl.org/dc/elements/1.1/">
  <channel>
    <title>FuzzyFinder Updates</title>
    <link>https://github.com/akshat2474/fuzzyfinder</link>
    <description>Latest releases of FuzzyFinder for macOS.</description>
    <language>en</language>
    <item>
      <title>Version ${SHORT_VERSION}</title>
      <pubDate>${PUB_DATE}</pubDate>
      <sparkle:version>${BUILD_VERSION}</sparkle:version>
      <sparkle:shortVersionString>${SHORT_VERSION}</sparkle:shortVersionString>
      <sparkle:minimumSystemVersion>${MIN_MACOS}</sparkle:minimumSystemVersion>
      <sparkle:releaseNotesLink>${RELEASE_NOTES_URL}</sparkle:releaseNotesLink>
      <enclosure
        url="${DOWNLOAD_URL}"
        sparkle:edSignature="${ED_SIG}"
        length="${LENGTH}"
        type="application/octet-stream" />
    </item>
  </channel>
</rss>
EOF

xmllint --noout "${ROOT_DIR}/appcast.xml"
echo "==> Wrote and validated ${ROOT_DIR}/appcast.xml for v${SHORT_VERSION} (build ${BUILD_VERSION})."
