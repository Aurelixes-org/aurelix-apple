#!/usr/bin/env bash
set -euo pipefail

# Aurelix for macOS — Universal Release Build, Developer ID Signing, Notarization & DMG Packaging
#
# Required environment variables for signed + notarized distribution:
#   AURELIX_SIGN_IDENTITY        e.g. "Developer ID Application: Your Name (TEAMID)"
#   AURELIX_NOTARY_PROFILE       Keychain profile name created via `xcrun notarytool store-credentials`
#
# Optional flags:
#   --ad-hoc                          Sign ad-hoc (local/unsigned CI testing, skips notarization)
#   --skip-notarize                   Sign with Developer ID but skip notarytool & stapler
#   --output-dir <path>               Output directory (default: ./dist)
#   --version <X.Y.Z>                 Override MARKETING_VERSION (defaults to version.json)
#   --build-number <N>                Override CURRENT_PROJECT_VERSION (defaults to version.json)
#   --source-packages-dir <path>      Optional xcodebuild -clonedSourcePackagesDirPath for CI caching

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
ROOT_DIR="$(cd "${SCRIPT_DIR}/.." && pwd)"

AD_HOC=0
SKIP_NOTARIZE=0
OUTPUT_DIR="${ROOT_DIR}/dist"
VERSION_OVERRIDE=""
BUILD_NUMBER_OVERRIDE=""
SOURCE_PACKAGES_DIR=""

while [[ $# -gt 0 ]]; do
  case "$1" in
    --ad-hoc)
      AD_HOC=1
      SKIP_NOTARIZE=1
      shift
      ;;
    --skip-notarize)
      SKIP_NOTARIZE=1
      shift
      ;;
    --output-dir)
      OUTPUT_DIR="$2"
      shift 2
      ;;
    --version)
      VERSION_OVERRIDE="$2"
      shift 2
      ;;
    --build-number)
      BUILD_NUMBER_OVERRIDE="$2"
      shift 2
      ;;
    --source-packages-dir)
      SOURCE_PACKAGES_DIR="$2"
      shift 2
      ;;
    *)
      echo "Unknown option: $1" >&2
      exit 1
      ;;
  esac
done

if [[ -z "${VERSION_OVERRIDE}" && -f "${ROOT_DIR}/version.json" ]]; then
  VERSION_OVERRIDE="$(node -p 'JSON.parse(require("fs").readFileSync(process.argv[1], "utf8")).version' "${ROOT_DIR}/version.json")"
fi
if [[ -z "${BUILD_NUMBER_OVERRIDE}" && -f "${ROOT_DIR}/version.json" ]]; then
  BUILD_NUMBER_OVERRIDE="$(node -p 'String(JSON.parse(require("fs").readFileSync(process.argv[1], "utf8")).build)' "${ROOT_DIR}/version.json")"
fi

MIHOMO_BIN="${ROOT_DIR}/App/Resources/Binaries/mihomo"
if [[ ! -x "${MIHOMO_BIN}" ]]; then
  echo "[package-dmg] Mihomo binary missing; fetching v1.19.35 Universal Binary..."
  "${ROOT_DIR}/Scripts/fetch-mihomo.sh"
fi

GEOSITE_DAT="${ROOT_DIR}/App/Resources/Geodata/GeoSite.dat"
GEOIP_DAT="${ROOT_DIR}/App/Resources/Geodata/GeoIP.dat"
if [[ ! -f "${GEOSITE_DAT}" || ! -f "${GEOIP_DAT}" ]] \
  || [[ "$(wc -c < "${GEOSITE_DAT}" | tr -d '[:space:]')" -lt 65536 ]] \
  || [[ "$(wc -c < "${GEOIP_DAT}" | tr -d '[:space:]')" -lt 65536 ]]; then
  echo "[package-dmg] GeoSite.dat / GeoIP.dat missing or corrupt; fetching from MetaCubeX/meta-rules-dat..."
  "${ROOT_DIR}/Scripts/fetch-geodata.sh"
fi

if [[ "${AD_HOC}" -eq 0 ]]; then
  : "${AURELIX_SIGN_IDENTITY:?Set AURELIX_SIGN_IDENTITY (e.g. 'Developer ID Application: ...') or pass --ad-hoc}"
  if [[ "${SKIP_NOTARIZE}" -eq 0 ]]; then
    : "${AURELIX_NOTARY_PROFILE:?Set AURELIX_NOTARY_PROFILE (xcrun notarytool profile) or pass --skip-notarize}"
  fi
fi

mkdir -p "${OUTPUT_DIR}"
OUTPUT_DIR="$(cd "${OUTPUT_DIR}" && pwd)"

BUILD_DIR="${OUTPUT_DIR}/build"
STAGE_DIR="${OUTPUT_DIR}/dmg-stage"
rm -rf "${BUILD_DIR}" "${STAGE_DIR}"
mkdir -p "${BUILD_DIR}" "${STAGE_DIR}"

echo "[package-dmg] Building Universal Release (arm64 + x86_64) of Aurelix.app..."
API_BASE_URL="${AURELIX_API_BASE_URL:-https://portal.aurelixes.com}"
XCODEBUILD_EXTRA_ARGS=()
if [[ -n "${VERSION_OVERRIDE}" ]]; then
  XCODEBUILD_EXTRA_ARGS+=("MARKETING_VERSION=${VERSION_OVERRIDE}")
fi
if [[ -n "${BUILD_NUMBER_OVERRIDE}" ]]; then
  XCODEBUILD_EXTRA_ARGS+=("CURRENT_PROJECT_VERSION=${BUILD_NUMBER_OVERRIDE}")
fi
if [[ -n "${SOURCE_PACKAGES_DIR}" ]]; then
  XCODEBUILD_EXTRA_ARGS+=("-clonedSourcePackagesDirPath" "${SOURCE_PACKAGES_DIR}")
fi

if [[ "${AD_HOC}" -eq 1 ]]; then
  xcodebuild \
    -project "${ROOT_DIR}/Aurelix.xcodeproj" \
    -scheme Aurelix \
    -configuration Release \
    ARCHS="arm64 x86_64" \
    ONLY_ACTIVE_ARCH=NO \
    AURELIX_API_BASE_URL="${API_BASE_URL}" \
    CONFIGURATION_BUILD_DIR="${BUILD_DIR}" \
    CODE_SIGN_IDENTITY="-" \
    CODE_SIGNING_REQUIRED=NO \
    "${XCODEBUILD_EXTRA_ARGS[@]}" \
    build
else
  xcodebuild \
    -project "${ROOT_DIR}/Aurelix.xcodeproj" \
    -scheme Aurelix \
    -configuration Release \
    ARCHS="arm64 x86_64" \
    ONLY_ACTIVE_ARCH=NO \
    AURELIX_API_BASE_URL="${API_BASE_URL}" \
    CONFIGURATION_BUILD_DIR="${BUILD_DIR}" \
    CODE_SIGN_STYLE=Manual \
    CODE_SIGN_IDENTITY="${AURELIX_SIGN_IDENTITY}" \
    OTHER_CODE_SIGN_FLAGS="--timestamp --options runtime" \
    "${XCODEBUILD_EXTRA_ARGS[@]}" \
    build
fi

APP_PATH="${BUILD_DIR}/Aurelix.app"
if [[ ! -d "${APP_PATH}" ]]; then
  echo "[package-dmg] ERROR: Aurelix.app not found at ${APP_PATH}" >&2
  exit 1
fi

VERSION="$(/usr/libexec/PlistBuddy -c 'Print :CFBundleShortVersionString' "${APP_PATH}/Contents/Info.plist" 2>/dev/null || echo '0.1.0')"
DMG_NAME="Aurelix-${VERSION}-universal.dmg"
DMG_PATH="${OUTPUT_DIR}/${DMG_NAME}"
ZIP_NAME="Aurelix-${VERSION}-universal.zip"
ZIP_PATH="${OUTPUT_DIR}/${ZIP_NAME}"
rm -f "${DMG_PATH}" "${DMG_PATH}.sha256" "${ZIP_PATH}" "${ZIP_PATH}.sha256"

sign_item() {
  local target="$1"
  shift
  if [[ "${AD_HOC}" -eq 1 ]]; then
    codesign --force --sign - --timestamp=none "$@" "${target}"
  else
    codesign --force --sign "${AURELIX_SIGN_IDENTITY}" --options runtime --timestamp "$@" "${target}"
  fi
}

echo "[package-dmg] Signing embedded helpers and app bundle..."
if [[ -f "${APP_PATH}/Contents/Helpers/aurelix-core" ]]; then
  sign_item "${APP_PATH}/Contents/Helpers/aurelix-core"
fi
if [[ -f "${APP_PATH}/Contents/Helpers/aurelix-watchdog" ]]; then
  sign_item "${APP_PATH}/Contents/Helpers/aurelix-watchdog"
fi
if [[ -f "${APP_PATH}/Contents/Library/LaunchDaemons/link.aurelixes.macos.helper" ]]; then
  sign_item "${APP_PATH}/Contents/Library/LaunchDaemons/link.aurelixes.macos.helper"
fi

# Re-sign Sparkle XPC services / Updater.app inside Frameworks if present
if [[ -d "${APP_PATH}/Contents/Frameworks/Sparkle.framework" ]]; then
  SPARKLE_FW="${APP_PATH}/Contents/Frameworks/Sparkle.framework/Versions/B"
  for nested in \
    "${SPARKLE_FW}/XPCServices/Installer.xpc" \
    "${SPARKLE_FW}/XPCServices/Downloader.xpc" \
    "${SPARKLE_FW}/Autoupdate" \
    "${SPARKLE_FW}/Updater.app" \
    "${APP_PATH}/Contents/Frameworks/Sparkle.framework"; do
    if [[ -e "${nested}" ]]; then
      sign_item "${nested}"
    fi
  done
fi

sign_item "${APP_PATH}" --entitlements "${ROOT_DIR}/App/Support/Aurelix.entitlements"

echo "[package-dmg] Verifying app bundle signature..."
codesign --verify --deep --strict --verbose=2 "${APP_PATH}"

echo "[package-dmg] Creating DMG at ${DMG_PATH}..."
cp -R "${APP_PATH}" "${STAGE_DIR}/Aurelix.app"
ln -s /Applications "${STAGE_DIR}/Applications"

hdiutil create \
  -volname "Aurelix" \
  -srcfolder "${STAGE_DIR}" \
  -ov \
  -format UDZO \
  "${DMG_PATH}"

if [[ "${AD_HOC}" -eq 0 ]]; then
  echo "[package-dmg] Signing DMG..."
  codesign --force --sign "${AURELIX_SIGN_IDENTITY}" --timestamp "${DMG_PATH}"
fi

if [[ "${SKIP_NOTARIZE}" -eq 0 ]]; then
  echo "[package-dmg] Submitting DMG for Apple notarization (covers both DMG and embedded Aurelix.app)..."
  NOTARY_MAX_ATTEMPTS="${AURELIX_NOTARY_MAX_ATTEMPTS:-2}"
  NOTARY_WAIT_TIMEOUT="${AURELIX_NOTARY_WAIT_TIMEOUT:-15m}"
  NOTARY_HARD_TIMEOUT_SEC="${AURELIX_NOTARY_HARD_TIMEOUT_SEC:-1200}"
  NOTARY_OK=0
  for attempt in $(seq 1 "${NOTARY_MAX_ATTEMPTS}"); do
    echo "[package-dmg] Notarization attempt ${attempt}/${NOTARY_MAX_ATTEMPTS} (wait timeout=${NOTARY_WAIT_TIMEOUT}, hard timeout=${NOTARY_HARD_TIMEOUT_SEC}s)..."
    if perl -e 'alarm shift; exec @ARGV' "${NOTARY_HARD_TIMEOUT_SEC}" \
      xcrun notarytool submit "${DMG_PATH}" \
        --keychain-profile "${AURELIX_NOTARY_PROFILE}" \
        --wait \
        --timeout "${NOTARY_WAIT_TIMEOUT}"; then
      NOTARY_OK=1
      break
    fi
    if [[ "${attempt}" -lt "${NOTARY_MAX_ATTEMPTS}" ]]; then
      echo "[package-dmg] Notarization attempt ${attempt} failed or timed out; retrying in 15s..." >&2
      sleep 15
    fi
  done
  if [[ "${NOTARY_OK}" -ne 1 ]]; then
    echo "[package-dmg] ERROR: Apple notarization failed after ${NOTARY_MAX_ATTEMPTS} attempt(s)." >&2
    exit 1
  fi

  echo "[package-dmg] Stapling notarization ticket to DMG and Aurelix.app..."
  xcrun stapler staple "${DMG_PATH}"
  xcrun stapler staple "${APP_PATH}"

  echo "[package-dmg] Assessing Gatekeeper acceptance..."
  spctl --assess --type open --context context:primary-signature --verbose=2 "${DMG_PATH}"
fi

echo "[package-dmg] Creating Sparkle ZIP archive at ${ZIP_PATH}..."
ditto -c -k --sequesterRsrc --keepParent "${APP_PATH}" "${ZIP_PATH}"

shasum -a 256 "${DMG_PATH}" > "${DMG_PATH}.sha256"
shasum -a 256 "${ZIP_PATH}" > "${ZIP_PATH}.sha256"
echo "[package-dmg] Done:"
echo "  DMG: ${DMG_PATH}"
echo "  ZIP: ${ZIP_PATH}"
cat "${DMG_PATH}.sha256" "${ZIP_PATH}.sha256"
