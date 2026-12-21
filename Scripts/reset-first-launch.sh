#!/usr/bin/env bash
set -euo pipefail

# Resets all local Aurelix for macOS user state so the next launch behaves like
# a brand-new first-time installation (unauthenticated, no profiles, no cached geodata,
# default UserDefaults preferences).
#
# Usage:
#   ./Scripts/reset-first-launch.sh                # Reset current user state
#   ./Scripts/reset-first-launch.sh --with-helper  # Also stop root helper mihomo & clear /var/run sockets (uses sudo)

BUNDLE_ID="link.aurelixes.macos"
APP_SUPPORT_DIR="${HOME}/Library/Application Support/Aurelix"
WITH_HELPER=0

for arg in "$@"; do
  case "${arg}" in
    --with-helper)
      WITH_HELPER=1
      ;;
    -h|--help)
      cat <<'EOF'
Usage: ./Scripts/reset-first-launch.sh [--with-helper]

Resets local Aurelix for macOS state to simulate a fresh first-time launch:
  - Quits Aurelix and stops lingering user-mode Mihomo processes
  - Clears UserDefaults (link.aurelixes.macos)
  - Deletes Keychain auth tokens (service: link.aurelixes.macos)
  - Removes ~/Library/Application Support/Aurelix and /tmp/aurelix-core-*.sock

Options:
  --with-helper  Also stop root Mihomo / helper daemon sockets via sudo.
                 (To also test the first-time Login Items approval prompt,
                  uninstall the network service in Settings before running.)
EOF
      exit 0
      ;;
    *)
      echo "[reset-first-launch] Unknown option: ${arg}" >&2
      exit 1
      ;;
  esac
done

echo "[reset-first-launch] Stopping Aurelix and lingering Mihomo processes..."
osascript -e 'tell application "Aurelix" to quit' >/dev/null 2>&1 || true
sleep 0.5
pkill -x Aurelix >/dev/null 2>&1 || true
pkill -u "${USER}" -f 'Contents/Helpers/(aurelix-core|mihomo)' >/dev/null 2>&1 || true

if [[ "${WITH_HELPER}" -eq 1 ]]; then
  echo "[reset-first-launch] Stopping privileged helper Mihomo and cleaning /var/run sockets (sudo)..."
  sudo pkill -f 'Contents/Helpers/(aurelix-core|mihomo)' >/dev/null 2>&1 || true
  sudo rm -f /var/run/aurelix-core.sock /var/run/aurelix-mihomo.sock /var/run/aurelix-helper.sock
fi

echo "[reset-first-launch] Clearing UserDefaults (${BUNDLE_ID})..."
defaults delete "${BUNDLE_ID}" >/dev/null 2>&1 || true

echo "[reset-first-launch] Clearing Keychain items (service: ${BUNDLE_ID})..."
DELETED_KEYCHAIN=0
while security delete-generic-password -s "${BUNDLE_ID}" >/dev/null 2>&1; do
  DELETED_KEYCHAIN=$((DELETED_KEYCHAIN + 1))
done
echo "[reset-first-launch] Removed ${DELETED_KEYCHAIN} Keychain item(s)."

echo "[reset-first-launch] Removing ${APP_SUPPORT_DIR} and temporary sockets..."
rm -rf "${APP_SUPPORT_DIR}"
rm -f /tmp/aurelix-core-*.sock /tmp/aurelix-mihomo-*.sock

# Flush DNS cache so any previous TUN Fake-IP entries do not linger.
/usr/bin/dscacheutil -flushcache >/dev/null 2>&1 || true

echo "[reset-first-launch] Done. Next launch of Aurelix will behave like a fresh install."
if [[ "${WITH_HELPER}" -eq 0 ]]; then
  echo "[reset-first-launch] Tip: To also reset the Privileged TUN Helper prompt, click 'Uninstall' in Settings first or pass --with-helper."
fi
