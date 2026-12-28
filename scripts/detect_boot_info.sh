#!/usr/bin/env bash
set -euo pipefail

WORKDIR="${WORKDIR:-$PWD}"
STOCK_BOOT_URL="${STOCK_BOOT_URL:-}"
GKI_VERSION="${GKI_VERSION:-android14-6.1}"
KERNEL_BRANCH_OVERRIDE="${KERNEL_BRANCH_OVERRIDE:-}"
AUTO_MATCH_KMI_BRANCH="${AUTO_MATCH_KMI_BRANCH:-true}"

emit_outputs() {
  local resolved_gki="$1"
  local resolved_branch="$2"
  local detected_uname="$3"
  local detected_comp="$4"
  local detected_patch_level="$5"
  local detected_gki="$6"

  {
    printf '%s=%q\n' "DETECTED_UNAME" "$detected_uname"
    printf '%s=%q\n' "DETECTED_COMPRESSION" "$detected_comp"
    printf '%s=%q\n' "DETECTED_GKI_VERSION" "$detected_gki"
    printf '%s=%q\n' "DETECTED_OS_PATCH_LEVEL" "$detected_patch_level"
    printf '%s=%q\n' "RESOLVED_GKI_VERSION" "$resolved_gki"
    printf '%s=%q\n' "RESOLVED_KERNEL_BRANCH" "$resolved_branch"
  } > "${WORKDIR}/boot_detect.env"

  if [[ -n "${GITHUB_OUTPUT:-}" ]]; then
    {
      echo "gki_version=${resolved_gki}"
      echo "kernel_branch=${resolved_branch}"
      echo "detected_uname=${detected_uname}"
      echo "detected_compression=${detected_comp}"
    } >> "$GITHUB_OUTPUT"
  fi

  if [[ -n "${GITHUB_ENV:-}" ]]; then
    {
      echo "GKI_VERSION=${resolved_gki}"
      echo "RESOLVED_KERNEL_BRANCH=${resolved_branch}"
      echo "DETECTED_UNAME=${detected_uname}"
      echo "DETECTED_COMPRESSION=${detected_comp}"
      echo "DETECTED_OS_PATCH_LEVEL=${detected_patch_level}"
    } >> "$GITHUB_ENV"
  fi
}

if [[ -z "$STOCK_BOOT_URL" ]]; then
  if [[ "$GKI_VERSION" == "auto" ]]; then
    echo "[ERROR] gki_version=auto requires stock_boot_url to be set." >&2
    exit 1
  fi
  RESOLVED_GKI_VERSION="$GKI_VERSION"
  RESOLVED_KERNEL_BRANCH="${KERNEL_BRANCH_OVERRIDE:-${GKI_VERSION}-lts}"
  echo "[+] No stock_boot_url provided; using GKI_VERSION=${RESOLVED_GKI_VERSION}, branch=${RESOLVED_KERNEL_BRANCH}"
  emit_outputs "$RESOLVED_GKI_VERSION" "$RESOLVED_KERNEL_BRANCH" "" "" "" ""
  exit 0
fi

echo "[+] Downloading stock boot.img from ${STOCK_BOOT_URL}..."
curl -fL --retry 3 --retry-delay 3 "$STOCK_BOOT_URL" -o "${WORKDIR}/stock_boot.img"

MKBOOTIMG_DIR="${WORKDIR}/mkbootimg"
if [[ ! -d "$MKBOOTIMG_DIR" ]]; then
  git clone --depth=1 https://android.googlesource.com/platform/system/tools/mkbootimg "$MKBOOTIMG_DIR"
fi

UNPACK_DIR="${WORKDIR}/stock_unpacked"
rm -rf "$UNPACK_DIR"
mkdir -p "$UNPACK_DIR"

HEADER_INFO="$(python3 "${MKBOOTIMG_DIR}/unpack_bootimg.py" --boot_img "${WORKDIR}/stock_boot.img" --out "$UNPACK_DIR")"
echo "$HEADER_INFO"

DETECTED_OS_PATCH_LEVEL="$(printf '%s\n' "$HEADER_INFO" | sed -nE 's/.*os patch level[[:space:]]*:[[:space:]]*([0-9]{4}-[0-9]{2}).*/\1/ip' | head -n1 || true)"

KERNEL_BIN="${UNPACK_DIR}/kernel"
if [[ ! -s "$KERNEL_BIN" ]]; then
  echo "[ERROR] Unpacked kernel not found in stock_boot.img" >&2
  exit 1
fi

MAGIC_HEX="$(python3 -c 'import sys; print(open(sys.argv[1], "rb").read(4).hex())' "$KERNEL_BIN")"
RAW_KERNEL="${WORKDIR}/stock_kernel_raw"
if [[ "$MAGIC_HEX" == 1f8b* ]]; then
  DETECTED_COMPRESSION="gz"
  gzip -dc "$KERNEL_BIN" > "$RAW_KERNEL"
elif [[ "$MAGIC_HEX" == "02214c18" ]]; then
  DETECTED_COMPRESSION="lz4"
  lz4 -dc "$KERNEL_BIN" > "$RAW_KERNEL"
elif [[ "$MAGIC_HEX" == "04224d18" ]]; then
  DETECTED_COMPRESSION="lz4-frame"
  lz4 -dc "$KERNEL_BIN" > "$RAW_KERNEL"
else
  DETECTED_COMPRESSION="raw"
  cp -f "$KERNEL_BIN" "$RAW_KERNEL"
fi

DETECT_RESULT="$(python3 - "$RAW_KERNEL" <<'PYEOF'
import re
import sys

data = open(sys.argv[1], "rb").read()
m = re.search(rb"Linux version ((\d+\.\d+)\.\d+-(android\d+)[A-Za-z0-9._+-]*)", data)
if not m:
    print("|")
else:
    uname = m.group(1).decode("utf-8", errors="replace")
    kver = m.group(2).decode("utf-8", errors="replace")
    agen = m.group(3).decode("utf-8", errors="replace")
    print(f"{uname}|{agen}-{kver}")
PYEOF
)"

IFS='|' read -r DETECTED_UNAME DETECTED_GKI_VERSION <<< "$DETECT_RESULT"
echo "[+] Detected uname: ${DETECTED_UNAME:-unknown}"
echo "[+] Detected compression: ${DETECTED_COMPRESSION}"
echo "[+] Detected GKI version: ${DETECTED_GKI_VERSION:-unknown}"
echo "[+] Detected os_patch_level: ${DETECTED_OS_PATCH_LEVEL:-unknown}"

if [[ "$GKI_VERSION" == "auto" ]]; then
  case "${DETECTED_GKI_VERSION:-}" in
    android12-5.10|android13-5.10|android13-5.15|android14-5.15|android14-6.1|android15-6.6|android16-6.12|android17-6.18)
      RESOLVED_GKI_VERSION="$DETECTED_GKI_VERSION"
      ;;
    *)
      echo "[ERROR] Could not map detected GKI version '${DETECTED_GKI_VERSION:-unknown}' (uname: '${DETECTED_UNAME:-unknown}') to a supported GKI target. Please select gki_version manually." >&2
      exit 1
      ;;
  esac
else
  RESOLVED_GKI_VERSION="$GKI_VERSION"
fi

if [[ -n "$KERNEL_BRANCH_OVERRIDE" ]]; then
  RESOLVED_KERNEL_BRANCH="$KERNEL_BRANCH_OVERRIDE"
elif [[ "$AUTO_MATCH_KMI_BRANCH" == "true" && "${DETECTED_OS_PATCH_LEVEL:-}" =~ ^[0-9]{4}-[0-9]{2}$ ]]; then
  CANDIDATE_BRANCH="${RESOLVED_GKI_VERSION}-${DETECTED_OS_PATCH_LEVEL}"
  echo "[+] Checking AOSP KMI branch: ${CANDIDATE_BRANCH}..."
  if git ls-remote --exit-code --heads https://android.googlesource.com/kernel/common "refs/heads/${CANDIDATE_BRANCH}" >/dev/null; then
    RESOLVED_KERNEL_BRANCH="$CANDIDATE_BRANCH"
  else
    echo "[WARN] Branch ${CANDIDATE_BRANCH} not found on AOSP; falling back to ${RESOLVED_GKI_VERSION}-lts"
    RESOLVED_KERNEL_BRANCH="${RESOLVED_GKI_VERSION}-lts"
  fi
else
  RESOLVED_KERNEL_BRANCH="${RESOLVED_GKI_VERSION}-lts"
fi

echo "[+] Resolved GKI_VERSION=${RESOLVED_GKI_VERSION}, RESOLVED_KERNEL_BRANCH=${RESOLVED_KERNEL_BRANCH}"
emit_outputs "$RESOLVED_GKI_VERSION" "$RESOLVED_KERNEL_BRANCH" "${DETECTED_UNAME:-unknown}" "$DETECTED_COMPRESSION" "${DETECTED_OS_PATCH_LEVEL:-}" "${DETECTED_GKI_VERSION:-}"
