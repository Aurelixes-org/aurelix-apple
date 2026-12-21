#!/usr/bin/env bash
set -euo pipefail

# Fetches official GeoSite.dat and GeoIP.dat from MetaCubeX/meta-rules-dat (release branch),
# verifies SHA-256 checksums when published and ensures non-corrupt size (>= 64 KiB),
# and places them into App/Resources/Geodata/.

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="$(cd "${SCRIPT_DIR}/.." && pwd)"
OUT_DIR="${REPO_ROOT}/App/Resources/Geodata"
MIN_BYTES=65536
BASE_URL="${GEODATA_BASE_URL:-https://raw.githubusercontent.com/MetaCubeX/meta-rules-dat/release}"
TMP_DIR="$(mktemp -d)"

cleanup() {
  rm -rf "${TMP_DIR}"
}
trap cleanup EXIT

mkdir -p "${OUT_DIR}"

fetch_dat() {
  local remote_name="$1"
  local local_name="$2"
  local tmp_file="${TMP_DIR}/${local_name}"
  local tmp_sha="${TMP_DIR}/${local_name}.sha256sum"
  local dest_file="${OUT_DIR}/${local_name}"

  echo "[fetch-geodata] Downloading ${remote_name} -> ${local_name}..."
  curl -fL --retry 3 --connect-timeout 15 -o "${tmp_file}" "${BASE_URL}/${remote_name}"

  local size
  size="$(wc -c < "${tmp_file}" | tr -d '[:space:]')"
  if [[ "${size}" -lt "${MIN_BYTES}" ]]; then
    echo "[fetch-geodata] ERROR: ${local_name} is too small (${size} bytes < ${MIN_BYTES} bytes)." >&2
    exit 1
  fi

  if curl -fsSL --retry 2 --connect-timeout 10 -o "${tmp_sha}" "${BASE_URL}/${remote_name}.sha256sum"; then
    local expected actual
    expected="$(awk '{print $1}' "${tmp_sha}" | head -n 1)"
    actual="$(shasum -a 256 "${tmp_file}" | awk '{print $1}')"
    if [[ -n "${expected}" && "${expected}" != "${actual}" ]]; then
      echo "[fetch-geodata] ERROR: SHA-256 mismatch for ${local_name}!" >&2
      echo "  expected: ${expected}" >&2
      echo "  actual:   ${actual}" >&2
      exit 1
    fi
    echo "[fetch-geodata] Verified ${local_name} (${size} bytes, sha256=${actual:0:16}...)"
  else
    echo "[fetch-geodata] Downloaded ${local_name} (${size} bytes; sha256sum not found, skipped checksum)."
  fi

  mv -f "${tmp_file}" "${dest_file}"
}

fetch_dat "geosite.dat" "GeoSite.dat"
fetch_dat "geoip.dat" "GeoIP.dat"

echo "[fetch-geodata] Ready in ${OUT_DIR}:"
ls -lh "${OUT_DIR}/GeoSite.dat" "${OUT_DIR}/GeoIP.dat"
