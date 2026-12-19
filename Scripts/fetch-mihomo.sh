#!/usr/bin/env bash
set -euo pipefail

# Fetches official unmodified Mihomo v1.19.35 for macOS (arm64 + amd64),
# verifies SHA-256 checksums when published, and merges them into a Universal Binary
# at App/Resources/Binaries/mihomo.

MIHOMO_VERSION="${MIHOMO_VERSION:-v1.19.35}"
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="$(cd "${SCRIPT_DIR}/.." && pwd)"
OUT_DIR="${REPO_ROOT}/App/Resources/Binaries"
OUT_BIN="${OUT_DIR}/mihomo"
TMP_DIR="$(mktemp -d)"

cleanup() {
  rm -rf "${TMP_DIR}"
}
trap cleanup EXIT

mkdir -p "${OUT_DIR}"

BASE_URL="https://github.com/MetaCubeX/mihomo/releases/download/${MIHOMO_VERSION}"
ARM64_ASSET="mihomo-darwin-arm64-${MIHOMO_VERSION}.gz"
AMD64_ASSET="mihomo-darwin-amd64-compatible-${MIHOMO_VERSION}.gz"
FALLBACK_AMD64_ASSET="mihomo-darwin-amd64-${MIHOMO_VERSION}.gz"

echo "[fetch-mihomo] Downloading Mihomo ${MIHOMO_VERSION}..."
curl -fL --retry 3 -o "${TMP_DIR}/${ARM64_ASSET}" "${BASE_URL}/${ARM64_ASSET}"

if curl -fL --retry 3 -o "${TMP_DIR}/${AMD64_ASSET}" "${BASE_URL}/${AMD64_ASSET}"; then
  SELECTED_AMD64="${AMD64_ASSET}"
else
  echo "[fetch-mihomo] Falling back to ${FALLBACK_AMD64_ASSET}..."
  curl -fL --retry 3 -o "${TMP_DIR}/${FALLBACK_AMD64_ASSET}" "${BASE_URL}/${FALLBACK_AMD64_ASSET}"
  SELECTED_AMD64="${FALLBACK_AMD64_ASSET}"
fi

# Verify SHA-256 against official checksums if available in the release
if curl -fsSL -o "${TMP_DIR}/sha256sums.txt" "${BASE_URL}/sha256sums.txt"; then
  echo "[fetch-mihomo] Verifying SHA-256 checksums..."
  for asset in "${ARM64_ASSET}" "${SELECTED_AMD64}"; do
    expected="$(grep -E "  ${asset}$" "${TMP_DIR}/sha256sums.txt" | awk '{print $1}' || true)"
    if [[ -n "${expected}" ]]; then
      actual="$(shasum -a 256 "${TMP_DIR}/${asset}" | awk '{print $1}')"
      if [[ "${expected}" != "${actual}" ]]; then
        echo "[fetch-mihomo] ERROR: SHA-256 mismatch for ${asset}!" >&2
        echo "  expected: ${expected}" >&2
        echo "  actual:   ${actual}" >&2
        exit 1
      fi
      echo "[fetch-mihomo] Verified ${asset} (${actual:0:16}...)"
    fi
  done
else
  echo "[fetch-mihomo] Warning: sha256sums.txt not found in release; skipping checksum verification."
fi

gunzip -c "${TMP_DIR}/${ARM64_ASSET}" > "${TMP_DIR}/mihomo-arm64"
gunzip -c "${TMP_DIR}/${SELECTED_AMD64}" > "${TMP_DIR}/mihomo-amd64"
chmod +x "${TMP_DIR}/mihomo-arm64" "${TMP_DIR}/mihomo-amd64"

lipo -create -output "${OUT_BIN}" "${TMP_DIR}/mihomo-arm64" "${TMP_DIR}/mihomo-amd64"
chmod +x "${OUT_BIN}"

echo "[fetch-mihomo] Built Universal Binary at ${OUT_BIN}:"
lipo -info "${OUT_BIN}"
"${OUT_BIN}" -v
