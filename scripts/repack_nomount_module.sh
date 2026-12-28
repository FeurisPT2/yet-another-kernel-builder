#!/usr/bin/env bash
set -euo pipefail

NOMOUNT_NL_PROTO="${NOMOUNT_NL_PROTO:-27}"
INPUT_ZIP="${INPUT_ZIP:?INPUT_ZIP is required}"
OUTPUT_DIR="${OUTPUT_DIR:?OUTPUT_DIR is required}"
NOMOUNT_TAG="${NOMOUNT_TAG:-}"
WORK_DIR="${WORK_DIR:-}"
NOMOUNT_UPDATE_JSON_URL="${NOMOUNT_UPDATE_JSON_URL:-}"

if [[ ! "$NOMOUNT_NL_PROTO" =~ ^[0-9]+$ ]] || (( NOMOUNT_NL_PROTO < 1 || NOMOUNT_NL_PROTO > 31 )); then
  echo "[ERROR] Invalid NOMOUNT_NL_PROTO '${NOMOUNT_NL_PROTO}'. Must be an integer between 1 and 31." >&2
  exit 1
fi

if [[ ! -s "$INPUT_ZIP" ]]; then
  echo "[ERROR] Input NoMount-Suite ZIP not found or empty: ${INPUT_ZIP}" >&2
  exit 1
fi

CREATED_WORK_DIR="false"
if [[ -z "$WORK_DIR" ]]; then
  WORK_DIR="$(mktemp -d)"
  CREATED_WORK_DIR="true"
else
  rm -rf "$WORK_DIR"
  mkdir -p "$WORK_DIR"
fi

cleanup() {
  if [[ "$CREATED_WORK_DIR" == "true" && -n "$WORK_DIR" && -d "$WORK_DIR" ]]; then
    rm -rf "$WORK_DIR"
  fi
}
trap cleanup EXIT

NOMOUNT_SRC_DIR="${NOMOUNT_SRC_DIR:-${WORK_DIR}/NoMount-Suite}"

if [[ ! -f "${NOMOUNT_SRC_DIR}/userspace/src/nm.c" ]]; then
  rm -rf "$NOMOUNT_SRC_DIR"
  if [[ -n "$NOMOUNT_TAG" ]]; then
    echo "[+] Cloning Bouteillepleine/NoMount-Suite (${NOMOUNT_TAG})..." >&2
    if ! git clone --depth=1 -b "$NOMOUNT_TAG" https://github.com/Bouteillepleine/NoMount-Suite.git "$NOMOUNT_SRC_DIR" >&2 2>/dev/null; then
      echo "[WARN] Tag/branch '${NOMOUNT_TAG}' not found directly; falling back to default branch..." >&2
      rm -rf "$NOMOUNT_SRC_DIR"
      git clone --depth=1 https://github.com/Bouteillepleine/NoMount-Suite.git "$NOMOUNT_SRC_DIR" >&2
    fi
  else
    echo "[+] Cloning Bouteillepleine/NoMount-Suite (default branch)..." >&2
    git clone --depth=1 https://github.com/Bouteillepleine/NoMount-Suite.git "$NOMOUNT_SRC_DIR" >&2
  fi
fi

if [[ ! -f "${NOMOUNT_SRC_DIR}/userspace/src/nm.c" ]]; then
  echo "[ERROR] userspace/src/nm.c not found in ${NOMOUNT_SRC_DIR}" >&2
  exit 1
fi

NM_BIN="${WORK_DIR}/nm-arm64-proto${NOMOUNT_NL_PROTO}"
echo "[+] Compiling freestanding ARM64 nm with NOMOUNT_NL_PROTO=${NOMOUNT_NL_PROTO}..." >&2
aarch64-linux-gnu-gcc -Os -static -nostdlib -ffreestanding \
  -fno-stack-protector -fno-asynchronous-unwind-tables -fno-unwind-tables -fno-ident \
  -Wl,--entry=_start \
  -DNOMOUNT_NL_PROTO="${NOMOUNT_NL_PROTO}" \
  "${NOMOUNT_SRC_DIR}/userspace/src/nm.c" \
  -o "$NM_BIN"
chmod 0755 "$NM_BIN"

if [[ ! -s "$NM_BIN" ]] || ! head -c 4 "$NM_BIN" | grep -q 'ELF'; then
  echo "[ERROR] Compiled NoMount nm binary is invalid at ${NM_BIN}" >&2
  exit 1
fi

REPACK_DIR="${WORK_DIR}/repack"
mkdir -p "$REPACK_DIR"
unzip -q "$INPUT_ZIP" -d "$REPACK_DIR"

if [[ ! -f "${REPACK_DIR}/bin/arm64-v8a/nm" ]]; then
  echo "[ERROR] bin/arm64-v8a/nm not found inside ${INPUT_ZIP}" >&2
  exit 1
fi

cp -f "$NM_BIN" "${REPACK_DIR}/bin/arm64-v8a/nm"
chmod 0755 "${REPACK_DIR}/bin/arm64-v8a/nm"

if [[ "$NOMOUNT_NL_PROTO" != "29" && -f "${REPACK_DIR}/module.prop" ]]; then
  sed -i '/^updateJson=/d' "${REPACK_DIR}/module.prop"
  if [[ -n "$NOMOUNT_UPDATE_JSON_URL" ]]; then
    # Ensure trailing newline before appending updateJson=
    if [[ -s "${REPACK_DIR}/module.prop" && "$(tail -c1 "${REPACK_DIR}/module.prop" | wc -l)" -eq 0 ]]; then
      printf '\n' >> "${REPACK_DIR}/module.prop"
    fi
    printf 'updateJson=%s\n' "$NOMOUNT_UPDATE_JSON_URL" >> "${REPACK_DIR}/module.prop"
  fi
  if ! grep -q "Netlink proto ${NOMOUNT_NL_PROTO}" "${REPACK_DIR}/module.prop"; then
    sed -i -E "s|^(description=.*)|\1 [Netlink proto ${NOMOUNT_NL_PROTO}]|" "${REPACK_DIR}/module.prop"
  fi
  if [[ -n "$NOMOUNT_UPDATE_JSON_URL" ]]; then
    echo "[+] Set updateJson=${NOMOUNT_UPDATE_JSON_URL} and tagged module.prop for Netlink proto ${NOMOUNT_NL_PROTO}" >&2
  else
    echo "[+] Stripped updateJson= and tagged module.prop for Netlink proto ${NOMOUNT_NL_PROTO}" >&2
  fi
fi

(
  cd "$REPACK_DIR"
  find . -type f \
    ! -path './META-INF/*' \
    ! -name 'nomount.sha256sums' \
    -print0 | sort -z | xargs -0 sha256sum \
    | sed 's/^\([0-9a-f]\{64\}\) \*/\1  /' > nomount.sha256sums
  sha256sum -c nomount.sha256sums >/dev/null
)

mkdir -p "$OUTPUT_DIR"
OUTPUT_DIR_ABS="$(cd "$OUTPUT_DIR" && pwd)"
base_zip="$(basename "$INPUT_ZIP")"
out_zip_name="${base_zip%.zip}-proto${NOMOUNT_NL_PROTO}.zip"
out_zip_path="${OUTPUT_DIR_ABS}/${out_zip_name}"
rm -f "$out_zip_path"

(
  cd "$REPACK_DIR"
  zip -r9 -q "$out_zip_path" .
)

if [[ ! -s "$out_zip_path" ]]; then
  echo "[ERROR] Failed to create repacked NoMount ZIP at ${out_zip_path}" >&2
  exit 1
fi

echo "[+] Repacked NoMount-Suite ZIP -> ${out_zip_path}" >&2
printf '%s\n' "$out_zip_name"
