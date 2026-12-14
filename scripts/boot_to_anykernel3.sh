#!/usr/bin/env bash
set -euo pipefail

WORKDIR="${WORKDIR:-$PWD}"
DIST_DIR="${DIST_DIR:-$WORKDIR/out_dist}"
BOOT_IMG_URL="${BOOT_IMG_URL:-}"
PATCH_KERNELPATCH="${PATCH_KERNELPATCH:-false}"
KPATCH_SUPERKEY="${KPATCH_SUPERKEY:-}"
PATCH_SUKISU_KPM="${PATCH_SUKISU_KPM:-false}"
CUSTOM_KPM_URLS="${CUSTOM_KPM_URLS:-}"
ANYKERNEL_BANNER="${ANYKERNEL_BANNER:-}"
OUTPUT_REPACKED_BOOT="${OUTPUT_REPACKED_BOOT:-true}"
OUTPUT_NAME_PREFIX="${OUTPUT_NAME_PREFIX:-}"

if [[ -z "$BOOT_IMG_URL" ]]; then
  echo "[ERROR] BOOT_IMG_URL is required." >&2
  exit 1
fi

if [[ "$PATCH_KERNELPATCH" == "true" && "$PATCH_SUKISU_KPM" == "true" ]]; then
  echo "[ERROR] PATCH_KERNELPATCH and PATCH_SUKISU_KPM are mutually exclusive; enable only one." >&2
  exit 1
fi

if [[ "$PATCH_KERNELPATCH" == "true" && -z "$KPATCH_SUPERKEY" ]]; then
  echo "[ERROR] KPATCH_SUPERKEY is required when PATCH_KERNELPATCH=true." >&2
  exit 1
fi

rm -rf "$DIST_DIR"
mkdir -p "$DIST_DIR"

PKG_DIR="${WORKDIR}/ak3_stage"
UNPACK_DIR="${PKG_DIR}/unpacked"
rm -rf "$PKG_DIR"
mkdir -p "$PKG_DIR" "$UNPACK_DIR"

echo "[+] Downloading boot.img from ${BOOT_IMG_URL}..."
curl -fL --retry 3 --retry-delay 3 "$BOOT_IMG_URL" -o "${PKG_DIR}/input_boot.img"

MKBOOTIMG_DIR="${WORKDIR}/mkbootimg"
if [[ ! -d "$MKBOOTIMG_DIR" ]]; then
  git clone --depth=1 https://android.googlesource.com/platform/system/tools/mkbootimg "$MKBOOTIMG_DIR"
fi

echo "[+] Unpacking input_boot.img..."
python3 "${MKBOOTIMG_DIR}/unpack_bootimg.py" \
  --boot_img "${PKG_DIR}/input_boot.img" \
  --out "$UNPACK_DIR" > "${PKG_DIR}/boot_header.txt"

python3 "${MKBOOTIMG_DIR}/unpack_bootimg.py" \
  --boot_img "${PKG_DIR}/input_boot.img" \
  --out "$UNPACK_DIR" \
  --format=mkbootimg -0 > "${PKG_DIR}/mkboot_args.bin"

KERNEL_BIN="${UNPACK_DIR}/kernel"
if [[ ! -s "$KERNEL_BIN" ]]; then
  echo "[ERROR] Unpacked kernel not found inside boot.img" >&2
  exit 1
fi

MAGIC_HEX="$(python3 -c 'import sys; print(open(sys.argv[1], "rb").read(4).hex())' "$KERNEL_BIN")"
if [[ "$MAGIC_HEX" == 1f8b* ]]; then
  DETECTED_COMPRESSION="gz"
  gzip -dc "$KERNEL_BIN" > "${PKG_DIR}/Image"
elif [[ "$MAGIC_HEX" == "02214c18" ]]; then
  DETECTED_COMPRESSION="lz4"
  lz4 -dc "$KERNEL_BIN" > "${PKG_DIR}/Image"
else
  DETECTED_COMPRESSION="raw"
  cp -f "$KERNEL_BIN" "${PKG_DIR}/Image"
fi

if [[ ! -s "${PKG_DIR}/Image" ]]; then
  echo "[ERROR] Failed to extract raw kernel Image" >&2
  exit 1
fi

DETECTED_UNAME="$(python3 - "${PKG_DIR}/Image" <<'PYEOF'
import re
import sys

data = open(sys.argv[1], "rb").read()
m = re.search(rb"Linux version ([^\x00\r\n ]+)", data)
print(m.group(1).decode("utf-8", errors="replace") if m else "unknown-kernel")
PYEOF
)"
echo "[+] Detected kernel release: ${DETECTED_UNAME} (compression: ${DETECTED_COMPRESSION})"

PATCH_MODE="none"
if [[ "$PATCH_KERNELPATCH" == "true" ]]; then
  PATCH_MODE="KernelPatch"
  echo "[+] Patching Image with bmax121/KernelPatch (APatch / Aster / FolkPatch)..."
  curl -fL --retry 3 --retry-delay 3 \
    "https://github.com/bmax121/KernelPatch/releases/latest/download/kptools-linux" \
    -o "${PKG_DIR}/kptools-linux"
  curl -fL --retry 3 --retry-delay 3 \
    "https://github.com/bmax121/KernelPatch/releases/latest/download/kpimg-android" \
    -o "${PKG_DIR}/kpimg-android"
  chmod +x "${PKG_DIR}/kptools-linux"
  (
    cd "$PKG_DIR"
    ./kptools-linux -p -i Image -k kpimg-android -s "$KPATCH_SUPERKEY" -o oImage
  )
  if [[ ! -s "${PKG_DIR}/oImage" ]]; then
    echo "[ERROR] kptools-linux did not produce oImage" >&2
    exit 1
  fi
  mv -f "${PKG_DIR}/oImage" "${PKG_DIR}/Image"
elif [[ "$PATCH_SUKISU_KPM" == "true" ]]; then
  PATCH_MODE="SukiSU-KPM"
  echo "[+] Patching Image with SukiSU patch_linux (KPM)..."
  if ! curl -fL --retry 3 --retry-delay 3 \
    "https://github.com/SukiSU-Ultra/SukiSU_KernelPatch_patch/releases/latest/download/patch_linux" \
    -o "${PKG_DIR}/patch_linux"; then
    echo "[WARN] Failed to download latest patch_linux release; cloning SukiSU_patch fallback..."
    git clone --depth=1 https://github.com/SukiSU-Ultra/SukiSU_patch.git "${WORKDIR}/SukiSU_patch"
    cp -f "${WORKDIR}/SukiSU_patch/kpm/patch_linux" "${PKG_DIR}/patch_linux"
  fi
  chmod +x "${PKG_DIR}/patch_linux"
  (
    cd "$PKG_DIR"
    ./patch_linux
  )
  if [[ ! -s "${PKG_DIR}/oImage" ]]; then
    echo "[ERROR] patch_linux did not produce oImage" >&2
    exit 1
  fi
  mv -f "${PKG_DIR}/oImage" "${PKG_DIR}/Image"
fi

SAFE_UNAME="$(printf '%s' "$DETECTED_UNAME" | tr -cs 'A-Za-z0-9._-' '-' | sed 's/^-*//;s/-*$//')"
if [[ -n "$OUTPUT_NAME_PREFIX" ]]; then
  OUT_PREFIX="$(printf '%s' "$OUTPUT_NAME_PREFIX" | tr -cs 'A-Za-z0-9._-' '-' | sed 's/^-*//;s/-*$//')"
else
  OUT_PREFIX="AK3-${SAFE_UNAME}"
  [[ "$PATCH_KERNELPATCH" == "true" ]] && OUT_PREFIX="${OUT_PREFIX}-KernelPatch"
  [[ "$PATCH_SUKISU_KPM" == "true" ]] && OUT_PREFIX="${OUT_PREFIX}-KPM"
fi

# Clone WildKernels/AnyKernel3 (gki-2.0)
AK3_CACHE="${WORKDIR}/Wild_AnyKernel3"
rm -rf "$AK3_CACHE"
if ! git clone --depth=1 -b gki-2.0 https://github.com/WildKernels/AnyKernel3.git "$AK3_CACHE"; then
  echo "[WARN] Failed to clone WildKernels/AnyKernel3 (gki-2.0); falling back to SukiSU_patch/AnyKernel3"
  git clone --depth=1 https://github.com/SukiSU-Ultra/SukiSU_patch.git "${WORKDIR}/SukiSU_patch_ak3"
  cp -r "${WORKDIR}/SukiSU_patch_ak3/AnyKernel3" "$AK3_CACHE"
fi

AK3_DIR="${PKG_DIR}/AnyKernel3"
cp -r "$AK3_CACHE" "$AK3_DIR"
rm -rf "${AK3_DIR}/.git"

if [[ -n "$ANYKERNEL_BANNER" ]]; then
  KERNEL_STR="$ANYKERNEL_BANNER"
else
  KERNEL_STR="GKI ${DETECTED_UNAME}"
  [[ "$PATCH_MODE" != "none" ]] && KERNEL_STR="${KERNEL_STR} (${PATCH_MODE})"
fi

if grep -q '^kernel\.string=' "${AK3_DIR}/anykernel.sh"; then
  sed -i "s|^kernel\.string=.*|kernel.string=${KERNEL_STR}|" "${AK3_DIR}/anykernel.sh"
fi
cp -f "${PKG_DIR}/Image" "${AK3_DIR}/Image"

(
  cd "$AK3_DIR"
  zip -r9 "${DIST_DIR}/${OUT_PREFIX}-AnyKernel3.zip" . -x '*.git*' 'README.md' '*placeholder'
)

if [[ "$OUTPUT_REPACKED_BOOT" == "true" ]]; then
  echo "[+] Repacking boot.img using original compression (${DETECTED_COMPRESSION})..."
  case "$DETECTED_COMPRESSION" in
    gz)
      gzip -9 -k -f "${PKG_DIR}/Image"
      cp -f "${PKG_DIR}/Image.gz" "${UNPACK_DIR}/kernel"
      ;;
    lz4)
      lz4 -l -12 --favor-decSpeed -f "${PKG_DIR}/Image" "${PKG_DIR}/Image.lz4"
      cp -f "${PKG_DIR}/Image.lz4" "${UNPACK_DIR}/kernel"
      ;;
    raw)
      cp -f "${PKG_DIR}/Image" "${UNPACK_DIR}/kernel"
      ;;
  esac

  python3 - "$MKBOOTIMG_DIR" "${PKG_DIR}/mkboot_args.bin" "${DIST_DIR}/${OUT_PREFIX}-repacked-boot.img" <<'PYEOF'
import os
import subprocess
import sys

mkbootimg_dir, args_file, out_img = sys.argv[1:4]
mkbootimg_py = os.path.join(mkbootimg_dir, "mkbootimg.py")

with open(args_file, "rb") as f:
    raw_args = [a for a in f.read().decode("utf-8").split("\0") if a != ""]

filtered_args = []
skip_next = False
for arg in raw_args:
    if skip_next:
        skip_next = False
        continue
    if arg in ("-o", "--output"):
        skip_next = True
        continue
    filtered_args.append(arg)

subprocess.run([sys.executable, mkbootimg_py, *filtered_args, "--output", out_img], check=True)
print(f"[+] Repacked boot.img -> {out_img}")
PYEOF
fi

if [[ -n "$CUSTOM_KPM_URLS" ]]; then
  echo "[+] Downloading custom KPM modules..."
  KPM_DIR="${DIST_DIR}/kpm"
  mkdir -p "$KPM_DIR"
  for raw_url in ${CUSTOM_KPM_URLS//,/ }; do
    url="$(echo "$raw_url" | xargs)"
    [[ -z "$url" ]] && continue
    fname="$(basename "${url%%\?*}")"
    [[ "$fname" != *.kpm ]] && fname="${fname}.kpm"
    echo "[+] Fetching KPM module: ${url} -> ${fname}"
    curl -fL --retry 3 --retry-delay 3 "$url" -o "${KPM_DIR}/${fname}"
    cp -f "${KPM_DIR}/${fname}" "${DIST_DIR}/${fname}"
  done
fi

(
  cd "$DIST_DIR"
  find . -maxdepth 1 -type f ! -name SHA256SUMS.txt -printf '%f\n' | sort | xargs -r sha256sum > SHA256SUMS.txt
)

cat > "${DIST_DIR}/BUILD_INFO.md" <<EOF
# boot.img -> AnyKernel3 Conversion Report

- **Detected Kernel Release**: \`${DETECTED_UNAME}\`
- **Original Compression**: \`${DETECTED_COMPRESSION}\`
- **Binary Patch Mode**: \`${PATCH_MODE}\`
- **Repacked Boot Output**: \`${OUTPUT_REPACKED_BOOT}\`

## Boot Header Info
\`\`\`
$(cat "${PKG_DIR}/boot_header.txt")
\`\`\`

## Artifacts & SHA256 Checksums
\`\`\`
$(cat "${DIST_DIR}/SHA256SUMS.txt")
\`\`\`
EOF

echo "[+] Conversion complete. Output files in ${DIST_DIR}:"
ls -lh "$DIST_DIR"
