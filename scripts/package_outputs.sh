#!/usr/bin/env bash
set -euo pipefail

WORKDIR="${WORKDIR:-$PWD}"
KERNEL_DIR="${KERNEL_DIR:-$WORKDIR/common}"
OUT_DIR="${OUT_DIR:-$WORKDIR/out}"
DIST_DIR="${DIST_DIR:-$WORKDIR/out_dist}"
GKI_VERSION="${GKI_VERSION:?GKI_VERSION is required}"
ROOT_IMPL="${ROOT_IMPL:-sukisu-nova}"
FEATURE_PRESET="${FEATURE_PRESET:-stealth-max}"
ENABLE_SUSFS="${ENABLE_SUSFS:-true}"
ENABLE_KPM="${ENABLE_KPM:-false}"
ENABLE_BBG="${ENABLE_BBG:-true}"
ENABLE_NOMOUNT="${ENABLE_NOMOUNT:-false}"
NOMOUNT_NL_PROTO="${NOMOUNT_NL_PROTO:-29}"
ENABLE_STEALTH_PATCHES="${ENABLE_STEALTH_PATCHES:-true}"
ENABLE_LZ4KD="${ENABLE_LZ4KD:-false}"
ENABLE_BBR="${ENABLE_BBR:-true}"
EXTRA_PACKS="${EXTRA_PACKS:-none}"
LTO_MODE="${LTO_MODE:-thin}"
KPATCH_SUPERKEY="${KPATCH_SUPERKEY:-}"
STOCK_BOOT_URL="${STOCK_BOOT_URL:-}"
CUSTOM_KPM_URLS="${CUSTOM_KPM_URLS:-}"
ANYKERNEL_URL="${ANYKERNEL_URL:-}"
SKIP_BOOT_IMG="${SKIP_BOOT_IMG:-false}"
ARTIFACT_TAG_PREFIX="${ARTIFACT_TAG_PREFIX:-GKI}"
KERNEL_SOURCE_URL="${KERNEL_SOURCE_URL:-}"

IMAGE_SRC=""
for candidate in Image Image.gz-dtb Image.gz; do
  if [[ -s "${OUT_DIR}/arch/arm64/boot/${candidate}" ]]; then
    IMAGE_SRC="${OUT_DIR}/arch/arm64/boot/${candidate}"
    break
  fi
done
if [[ -z "$IMAGE_SRC" ]]; then
  echo "[ERROR] Compiled kernel image (Image / Image.gz-dtb / Image.gz) not found under ${OUT_DIR}/arch/arm64/boot/" >&2
  exit 1
fi
IMAGE_BASENAME="$(basename "$IMAGE_SRC")"

rm -rf "$DIST_DIR"
mkdir -p "$DIST_DIR"

PKG_DIR="${WORKDIR}/pkg_stage"
rm -rf "$PKG_DIR"
mkdir -p "$PKG_DIR"
cp -f "$IMAGE_SRC" "${PKG_DIR}/${IMAGE_BASENAME}"

KERNEL_RELEASE=""
if [[ -f "${OUT_DIR}/include/config/kernel.release" ]]; then
  KERNEL_RELEASE="$(tr -d '[:space:]' < "${OUT_DIR}/include/config/kernel.release")"
else
  KERNEL_RELEASE="$GKI_VERSION"
fi

KERNEL_SUFFIX="${KERNEL_SUFFIX:-}"
if [[ -n "$KERNEL_SUFFIX" && ! "$KERNEL_SUFFIX" =~ ^[A-Za-z0-9._+-]*$ ]]; then
  echo "[ERROR] Invalid KERNEL_SUFFIX '${KERNEL_SUFFIX}'. Allowed characters: A-Za-z0-9._+-" >&2
  exit 1
fi

cfg_is_yes() {
  local sym="$1"
  [[ -f "${OUT_DIR}/.config" ]] && grep -qxE "${sym}=y" "${OUT_DIR}/.config"
}

EFF_SUSFS="false"
[[ "$ENABLE_SUSFS" == "true" && "$ROOT_IMPL" != "none" && "$ROOT_IMPL" != "apatch-kernelpatch" ]] && EFF_SUSFS="true"
if [[ -f "${OUT_DIR}/.config" ]]; then
  cfg_is_yes CONFIG_KSU_SUSFS || EFF_SUSFS="false"
fi

EFF_KPM="false"
[[ "$ENABLE_KPM" == "true" && ( "$ROOT_IMPL" == "sukisu-nova" || "$ROOT_IMPL" == "kazesu" ) ]] && EFF_KPM="true"
if [[ -f "${OUT_DIR}/.config" ]]; then
  cfg_is_yes CONFIG_KPM || EFF_KPM="false"
fi

EFF_BBG="$ENABLE_BBG"
if [[ -f "${OUT_DIR}/.config" ]]; then
  cfg_is_yes CONFIG_BBG && EFF_BBG="true" || EFF_BBG="false"
fi

EFF_NOMOUNT="$ENABLE_NOMOUNT"
if [[ -f "${OUT_DIR}/.config" ]]; then
  cfg_is_yes CONFIG_NOMOUNT && EFF_NOMOUNT="true" || EFF_NOMOUNT="false"
fi

EFF_LZ4KD="$ENABLE_LZ4KD"
if [[ -f "${OUT_DIR}/.config" ]]; then
  cfg_is_yes CONFIG_CRYPTO_LZ4KD && EFF_LZ4KD="true" || EFF_LZ4KD="false"
fi

EFF_BBR="$ENABLE_BBR"
if [[ -f "${OUT_DIR}/.config" ]]; then
  cfg_is_yes CONFIG_DEFAULT_BBR && EFF_BBR="true" || EFF_BBR="false"
fi

EFF_NTSYNC="false"
if [[ "$EXTRA_PACKS" == *"ntsync"* ]]; then
  if [[ -f "${OUT_DIR}/.config" ]]; then
    cfg_is_yes CONFIG_NTSYNC && EFF_NTSYNC="true"
  else
    EFF_NTSYNC="true"
  fi
fi

EFF_DROIDSPACES="false"
if [[ "$EXTRA_PACKS" == *"droidspaces"* ]]; then
  EFF_DROIDSPACES="true"
fi

# Build artifact filename prefix
ARTIFACT_PREFIX="${ARTIFACT_TAG_PREFIX}-${GKI_VERSION}-${KERNEL_RELEASE}-${ROOT_IMPL}"
[[ "$EFF_SUSFS" == "true" ]] && ARTIFACT_PREFIX="${ARTIFACT_PREFIX}-SUSFS"
[[ "$EFF_KPM" == "true" ]] && ARTIFACT_PREFIX="${ARTIFACT_PREFIX}-KPM"
[[ "$ROOT_IMPL" == "apatch-kernelpatch" ]] && ARTIFACT_PREFIX="${ARTIFACT_PREFIX}-KP"
[[ "$EFF_BBG" == "true" ]] && ARTIFACT_PREFIX="${ARTIFACT_PREFIX}-BBG"
if [[ "$EFF_NOMOUNT" == "true" ]]; then
  if [[ "$NOMOUNT_NL_PROTO" != "29" ]]; then
    ARTIFACT_PREFIX="${ARTIFACT_PREFIX}-NMp${NOMOUNT_NL_PROTO}"
  else
    ARTIFACT_PREFIX="${ARTIFACT_PREFIX}-NM"
  fi
fi
[[ "$ENABLE_STEALTH_PATCHES" == "true" ]] && ARTIFACT_PREFIX="${ARTIFACT_PREFIX}-STEALTH"
[[ "$EFF_LZ4KD" == "true" ]] && ARTIFACT_PREFIX="${ARTIFACT_PREFIX}-LZ4KD"
[[ "$EXTRA_PACKS" == *"net"* ]] && ARTIFACT_PREFIX="${ARTIFACT_PREFIX}-NET"
[[ "$EFF_NTSYNC" == "true" ]] && ARTIFACT_PREFIX="${ARTIFACT_PREFIX}-NTSYNC"
[[ "$EFF_DROIDSPACES" == "true" ]] && ARTIFACT_PREFIX="${ARTIFACT_PREFIX}-DS"

KP_PATCH_COMMIT="disabled"

# 1. Binary kernel image patching (requires raw Image)
if [[ "$IMAGE_BASENAME" == "Image" ]]; then
if [[ "$ROOT_IMPL" == "apatch-kernelpatch" ]]; then
  if [[ -z "$KPATCH_SUPERKEY" ]]; then
    echo "[ERROR] KPATCH_SUPERKEY is required when ROOT_IMPL=apatch-kernelpatch" >&2
    exit 1
  fi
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
  echo "[+] KernelPatch applied successfully."
elif [[ "$EFF_KPM" == "true" ]]; then
  echo "[+] Building SukiSU kpimg & kptools from HEAD (includes ARM64 BTI & MTE fixes)..."
  KP_SRC_DIR="${WORKDIR}/SukiSU_KernelPatch_patch"
  rm -rf "$KP_SRC_DIR"
  git clone --depth=1 https://github.com/SukiSU-Nova/SukiSU_KernelPatch_patch.git "$KP_SRC_DIR"
  KP_PATCH_COMMIT="$(git -C "$KP_SRC_DIR" rev-parse --short HEAD 2>/dev/null || echo 'unknown')"
  echo "[+] SukiSU_KernelPatch_patch commit: ${KP_PATCH_COMMIT}"

  # Ubuntu cross-gcc defaults (stack-protector, PIE, branch-protection) differ from the
  # bare-metal aarch64-none-elf toolchain upstream uses; kpimg is -nostdlib -no-pie.
  sed -i '/^CFLAGS += -Wall/a CFLAGS += -fno-stack-protector -fno-stack-clash-protection -fno-pie -fno-pic -mbranch-protection=none' "${KP_SRC_DIR}/kernel/Makefile"
  make -C "${KP_SRC_DIR}/kernel" -j"$(nproc)" ANDROID=1 TARGET_COMPILE=aarch64-linux-gnu- kpimg
  cmake -S "${KP_SRC_DIR}/tools" -B "${KP_SRC_DIR}/tools/build"
  cmake --build "${KP_SRC_DIR}/tools/build" -j"$(nproc)"

  cp -f "${KP_SRC_DIR}/kernel/kpimg" "${PKG_DIR}/kpimg"
  cp -f "${KP_SRC_DIR}/tools/build/kptools" "${PKG_DIR}/kptools"
  chmod +x "${PKG_DIR}/kptools"

  kpimg_size="$(stat -c%s "${PKG_DIR}/kpimg")"
  if [[ "$kpimg_size" -lt 1024 ]]; then
    echo "[ERROR] Built kpimg is too small (${kpimg_size} bytes)" >&2
    exit 1
  fi

  (
    cd "$PKG_DIR"
    ./kptools -p -s 123 -i Image -k kpimg -o oImage
  )
  if [[ ! -s "${PKG_DIR}/oImage" ]]; then
    echo "[ERROR] kptools did not produce oImage" >&2
    exit 1
  fi
  mv -f "${PKG_DIR}/oImage" "${PKG_DIR}/Image"
  echo "[+] KPM patch applied successfully (kpimg=${kpimg_size} bytes, commit=${KP_PATCH_COMMIT})."
fi

# 2. Compressed kernel images
echo "[+] Generating Image.gz, Image.lz4 (legacy), and Image.lz4-frame..."
(
  cd "$PKG_DIR"
  gzip -9 -k -f Image
  lz4 -l -12 --favor-decSpeed -f Image Image.lz4
  lz4 -12 --favor-decSpeed -f Image Image.lz4-frame
)
else
  echo "[WARN] Compiled output is ${IMAGE_BASENAME} (not raw Image); skipping KernelPatch/KPM/boot.img compression."
fi

# 3. AnyKernel3 zip (custom ANYKERNEL_URL or WildKernels/AnyKernel3 branch gki-2.0)
echo "[+] Packaging AnyKernel3 zip..."
AK3_CACHE="${WORKDIR}/Wild_AnyKernel3"
rm -rf "$AK3_CACHE"
if [[ -n "$ANYKERNEL_URL" ]]; then
  echo "[+] Cloning custom AnyKernel3 from ${ANYKERNEL_URL}..."
  git clone --depth=1 "$ANYKERNEL_URL" "$AK3_CACHE"
elif ! git clone --depth=1 -b gki-2.0 https://github.com/WildKernels/AnyKernel3.git "$AK3_CACHE"; then
  echo "[WARN] Failed to clone WildKernels/AnyKernel3 (gki-2.0); falling back to SukiSU_patch/AnyKernel3"
  if [[ ! -d "${WORKDIR}/SukiSU_patch/AnyKernel3" ]]; then
    git clone --depth=1 https://github.com/SukiSU-Ultra/SukiSU_patch.git "${WORKDIR}/SukiSU_patch"
  fi
  cp -r "${WORKDIR}/SukiSU_patch/AnyKernel3" "$AK3_CACHE"
fi

AK3_DIR="${PKG_DIR}/AnyKernel3"
cp -r "$AK3_CACHE" "$AK3_DIR"
rm -rf "${AK3_DIR}/.git"

KERNEL_STR="${ARTIFACT_TAG_PREFIX} ${KERNEL_RELEASE} (${ROOT_IMPL}"
[[ "$EFF_SUSFS" == "true" ]] && KERNEL_STR="${KERNEL_STR}+SUSFS"
[[ "$EFF_KPM" == "true" ]] && KERNEL_STR="${KERNEL_STR}+KPM"
[[ "$ROOT_IMPL" == "apatch-kernelpatch" ]] && KERNEL_STR="${KERNEL_STR}+KP"
[[ "$EFF_BBG" == "true" ]] && KERNEL_STR="${KERNEL_STR}+BBG"
if [[ "$EFF_NOMOUNT" == "true" ]]; then
  if [[ "$NOMOUNT_NL_PROTO" != "29" ]]; then
    KERNEL_STR="${KERNEL_STR}+NMp${NOMOUNT_NL_PROTO}"
  else
    KERNEL_STR="${KERNEL_STR}+NM"
  fi
fi
[[ "$EXTRA_PACKS" == *"net"* ]] && KERNEL_STR="${KERNEL_STR}+NET"
[[ "$EFF_NTSYNC" == "true" ]] && KERNEL_STR="${KERNEL_STR}+NTSYNC"
[[ "$EFF_DROIDSPACES" == "true" ]] && KERNEL_STR="${KERNEL_STR}+DS"
KERNEL_STR="${KERNEL_STR})"

if [[ -z "$ANYKERNEL_URL" ]]; then
  cat > "${AK3_DIR}/banner" <<'BANNEREOF'
==================================================
  Yet Another Kernel Builder
==================================================
BANNEREOF

  cat > "${AK3_DIR}/anykernel.sh" <<'AK3EOF'
### AnyKernel3 Ramdisk Mod Script
## osm0sis @ xda-developers

### AnyKernel setup
# global properties
properties() { '
kernel.string=Yet Another Kernel Builder
do.devicecheck=0
do.modules=0
do.systemless=0
do.cleanup=1
do.cleanuponabort=0
do.check_boot_version=0
device.name1=
device.name2=
device.name3=
device.name4=
device.name5=
supported.versions=
supported.patchlevels=
supported.vendorpatchlevels=
keycheck.timeout=10
'; } # end properties

### AnyKernel install
## boot shell variables
block=boot
is_slot_device=auto
ramdisk_compression=auto
patch_vbmeta_flag=auto
no_magisk_check=1

# import functions/variables and setup patching - see for reference (DO NOT REMOVE)
. tools/ak3-core.sh

ui_print " "
ui_print "  -> Flashing kernel image..."

# boot install
split_boot

if [ -f "$SPLITIMG/ramdisk.cpio" ]; then
    unpack_ramdisk
    write_boot
else
    flash_boot
fi

ui_print " "
ui_print "Done! Built with yet-another-kernel-builder."
ui_print " "
AK3EOF
fi

KERNEL_STR="$KERNEL_STR" AK3_SH="${AK3_DIR}/anykernel.sh" python3 - <<'PYEOF'
import os, pathlib

p = pathlib.Path(os.environ["AK3_SH"])
kstr = os.environ["KERNEL_STR"].replace("'", "").replace("\r", "").replace("\n", "")
lines = p.read_text(encoding="utf-8", errors="replace").splitlines(keepends=True)
out = []
for line in lines:
    if line.startswith("kernel.string="):
        out.append(f"kernel.string={kstr}\n")
    else:
        out.append(line)
p.write_text("".join(out), encoding="utf-8")
PYEOF
cp -f "${PKG_DIR}/${IMAGE_BASENAME}" "${AK3_DIR}/${IMAGE_BASENAME}"
(
  cd "$AK3_DIR"
  zip -r9 "${DIST_DIR}/${ARTIFACT_PREFIX}-AnyKernel3.zip" . -x '*.git*' 'README.md' '*placeholder'
)

if [[ "$SKIP_BOOT_IMG" != "true" && "$IMAGE_BASENAME" == "Image" ]]; then
# 4. GKI boot.img (header v4)
echo "[+] Generating GKI v4 boot images..."
MKBOOTIMG_DIR="${WORKDIR}/mkbootimg"
if [[ ! -d "$MKBOOTIMG_DIR" ]]; then
  git clone --depth=1 https://android.googlesource.com/platform/system/tools/mkbootimg "$MKBOOTIMG_DIR"
fi

case "$GKI_VERSION" in
  android12-*) OS_VERSION="12.0.0" ;;
  android13-*) OS_VERSION="13.0.0" ;;
  android14-*) OS_VERSION="14.0.0" ;;
  android15-*) OS_VERSION="15.0.0" ;;
  android16-*) OS_VERSION="16.0.0" ;;
  *)           OS_VERSION="14.0.0" ;;
esac
OS_PATCH_LEVEL="$(date -u +%Y-%m)"

python3 "${MKBOOTIMG_DIR}/mkbootimg.py" \
  --header_version 4 \
  --kernel "${PKG_DIR}/Image" \
  --os_version "$OS_VERSION" \
  --os_patch_level "$OS_PATCH_LEVEL" \
  -o "${DIST_DIR}/${ARTIFACT_PREFIX}-boot.img"

python3 "${MKBOOTIMG_DIR}/mkbootimg.py" \
  --header_version 4 \
  --kernel "${PKG_DIR}/Image.lz4" \
  --os_version "$OS_VERSION" \
  --os_patch_level "$OS_PATCH_LEVEL" \
  -o "${DIST_DIR}/${ARTIFACT_PREFIX}-boot-lz4.img"

python3 "${MKBOOTIMG_DIR}/mkbootimg.py" \
  --header_version 4 \
  --kernel "${PKG_DIR}/Image.gz" \
  --os_version "$OS_VERSION" \
  --os_patch_level "$OS_PATCH_LEVEL" \
  -o "${DIST_DIR}/${ARTIFACT_PREFIX}-boot-gz.img"

# 5. Pure-Python AOSP Stock boot.img repack
if [[ -n "$STOCK_BOOT_URL" ]]; then
  echo "[+] Repacking stock boot.img from STOCK_BOOT_URL using AOSP unpack_bootimg/mkbootimg..."
  REPACK_DIR="${PKG_DIR}/repack"
  UNPACK_DIR="${REPACK_DIR}/unpacked"
  mkdir -p "$REPACK_DIR" "$UNPACK_DIR"
  HAVE_STOCK_BOOT="false"
  if [[ -s "${WORKDIR}/stock_boot.img" ]]; then
    cp -f "${WORKDIR}/stock_boot.img" "${REPACK_DIR}/stock_boot.img"
    HAVE_STOCK_BOOT="true"
  elif curl -fL --retry 3 --retry-delay 3 "$STOCK_BOOT_URL" -o "${REPACK_DIR}/stock_boot.img"; then
    HAVE_STOCK_BOOT="true"
  else
    echo "[WARN] Failed to download STOCK_BOOT_URL (${STOCK_BOOT_URL}); skipping stock boot repack."
  fi

  if [[ "$HAVE_STOCK_BOOT" == "true" ]]; then
    python3 - "$MKBOOTIMG_DIR" "${REPACK_DIR}/stock_boot.img" "$UNPACK_DIR" "$PKG_DIR" "${DIST_DIR}/${ARTIFACT_PREFIX}-stock-repacked-boot.img" <<'PYEOF'
import os
import shutil
import subprocess
import sys

mkbootimg_dir, stock_img, unpack_dir, pkg_dir, out_img = sys.argv[1:6]
unpack_py = os.path.join(mkbootimg_dir, "unpack_bootimg.py")
mkbootimg_py = os.path.join(mkbootimg_dir, "mkbootimg.py")

res = subprocess.run(
    [sys.executable, unpack_py, "--boot_img", stock_img, "--out", unpack_dir, "--format=mkbootimg", "-0"],
    check=True,
    stdout=subprocess.PIPE,
)
text = res.stdout.decode("utf-8")
if text.endswith("\0"):
    text = text[:-1]
raw_args = text.split("\0") if text else []

stock_kernel = os.path.join(unpack_dir, "kernel")
if not os.path.exists(stock_kernel):
    raise RuntimeError(f"Unpacked kernel not found at {stock_kernel}")

with open(stock_kernel, "rb") as f:
    magic = f.read(4)

if magic.startswith(b"\x1f\x8b"):
    replacement = os.path.join(pkg_dir, "Image.gz")
    print("[+] Detected gzip-compressed stock kernel -> replacing with Image.gz")
elif magic == b"\x02\x21\x4c\x18":
    replacement = os.path.join(pkg_dir, "Image.lz4")
    print("[+] Detected lz4-legacy stock kernel -> replacing with Image.lz4")
elif magic == b"\x04\x22\x4d\x18":
    replacement = os.path.join(pkg_dir, "Image.lz4-frame")
    print("[+] Detected lz4-frame stock kernel -> replacing with Image.lz4-frame")
else:
    replacement = os.path.join(pkg_dir, "Image")
    print("[+] Detected raw/uncompressed stock kernel -> replacing with Image")

shutil.copyfile(replacement, stock_kernel)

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

cmd = [sys.executable, mkbootimg_py, *filtered_args, "--output", out_img]
subprocess.run(cmd, check=True)
print(f"[+] Repacked stock boot.img -> {out_img}")
PYEOF
  fi
fi
else
  echo "[+] Skipping boot.img generation (SKIP_BOOT_IMG=${SKIP_BOOT_IMG}, IMAGE_BASENAME=${IMAGE_BASENAME})"
fi

# 6. Optional custom .kpm modules
if [[ -n "$CUSTOM_KPM_URLS" ]]; then
  echo "[+] Downloading custom KPM modules..."
  while IFS= read -r url; do
    url="${url#"${url%%[![:space:]]*}"}"
    url="${url%"${url##*[![:space:]]}"}"
    [[ -z "$url" ]] && continue
    fname="$(basename "${url%%\?*}")"
    fname="${fname//[^A-Za-z0-9._-]/_}"
    [[ -z "$fname" ]] && fname="custom.kpm"
    [[ "$fname" != *.kpm ]] && fname="${fname}.kpm"
    echo "[+] Fetching KPM module: ${url} -> ${fname}"
    tmp_kpm="${PKG_DIR}/${fname}.tmp"
    curl -fL --retry 3 --retry-delay 3 "$url" -o "$tmp_kpm"
    mv -f "$tmp_kpm" "${DIST_DIR}/${fname}"
  done < <(printf '%s\n' "$CUSTOM_KPM_URLS" | tr ', \t\r' '\n')
fi

# 6b. Optional companion packages (NoMount-Suite built-in module + Root Manager APK)
NOMOUNT_MODULE_ASSET="disabled"
ROOT_MANAGER_ASSET="disabled"

fetch_github_release_asset() {
  local repo="$1"
  local mode="$2"
  local out_dir="$3"
  local meta
  meta="$(REPO="$repo" MODE="$mode" python3 - <<'PY'
import json, os, sys, urllib.request

repo = os.environ["REPO"]
mode = os.environ["MODE"]
url = f"https://api.github.com/repos/{repo}/releases?per_page=10"
headers = {
    "Accept": "application/vnd.github+json",
    "User-Agent": "yet-another-kernel-builder",
}
token = os.environ.get("GITHUB_TOKEN", "").strip()
if token:
    headers["Authorization"] = f"Bearer {token}"

req = urllib.request.Request(url, headers=headers)
with urllib.request.urlopen(req, timeout=20) as resp:
    releases = json.loads(resp.read().decode("utf-8"))

candidates = sorted(
    (r for r in releases if not r.get("draft")),
    key=lambda r: bool(r.get("prerelease")),
)

def score_apk(name: str) -> int:
    low = name.lower()
    if any(arch in low for arch in ("armeabi-v7a", "x86_64", "x86", "riscv64")):
        return -100
    score = 0
    if "arm64-v8a" in low:
        score += 30
    elif "universal" in low:
        score += 20
    else:
        score += 10
    if "release" in low:
        score += 10
    if "debug" in low:
        score -= 50
    if "spoofed" in low:
        score -= 10
    return score

chosen = None
chosen_tag = None
for rel in candidates:
    assets = rel.get("assets") or []
    if mode == "nomount":
        exact = [a for a in assets if a["name"].startswith("00_NoMount-Module") and a["name"].endswith(".zip")]
        if not exact:
            exact = [
                a for a in assets
                if a["name"].lower().endswith(".zip")
                and "nomount" in a["name"].lower()
                and "module" in a["name"].lower()
                and "lkm" not in a["name"].lower()
            ]
        if exact:
            chosen = exact[0]
            chosen_tag = rel.get("tag_name", "unknown")
            break
    elif mode == "manager_apk":
        apks = [a for a in assets if a["name"].lower().endswith(".apk") and score_apk(a["name"]) > -100]
        if apks:
            chosen = max(apks, key=lambda a: (score_apk(a["name"]), a["name"]))
            chosen_tag = rel.get("tag_name", "unknown")
            break

if not chosen:
    sys.exit(1)

print(f"{chosen['name']}\t{chosen['browser_download_url']}\t{chosen_tag}")
PY
)" || return 1

  local asset_name download_url asset_tag tmp_asset
  IFS=$'\t' read -r asset_name download_url asset_tag <<< "$meta"
  [[ -n "$asset_name" && -n "$download_url" ]] || return 1
  asset_name="$(basename "$asset_name")"
  tmp_asset="${PKG_DIR}/${asset_name}.tmp"
  echo "[+] Downloading ${asset_name} (${repo} @ ${asset_tag})..." >&2
  if ! curl -fL --retry 3 --retry-delay 3 "$download_url" -o "$tmp_asset" >&2; then
    rm -f "$tmp_asset"
    return 1
  fi
  if [[ ! -s "$tmp_asset" ]]; then
    rm -f "$tmp_asset"
    return 1
  fi
  mv -f "$tmp_asset" "${out_dir}/${asset_name}"
  printf '%s (%s @ %s)\n' "$asset_name" "$repo" "$asset_tag"
}

if [[ "$ENABLE_NOMOUNT" == "true" ]]; then
  if nomount_info="$(fetch_github_release_asset "Bouteillepleine/NoMount-Suite" "nomount" "$DIST_DIR")"; then
    NOMOUNT_MODULE_ASSET="$nomount_info"
    if [[ "$EFF_NOMOUNT" == "true" && "$NOMOUNT_NL_PROTO" != "29" ]]; then
      nm_zip_name="${nomount_info%% (*}"
      if [[ ! -s "${DIST_DIR}/${nm_zip_name}" ]]; then
        echo "[ERROR] Downloaded NoMount-Suite ZIP missing at ${DIST_DIR}/${nm_zip_name}" >&2
        exit 1
      fi
      if [[ ! -f "${WORKDIR}/NoMount-Suite/userspace/src/nm.c" ]]; then
        rm -rf "${WORKDIR}/NoMount-Suite"
        git clone --depth=1 https://github.com/Bouteillepleine/NoMount-Suite.git "${WORKDIR}/NoMount-Suite"
      fi
      NM_BIN="${PKG_DIR}/nm-arm64-proto${NOMOUNT_NL_PROTO}"
      aarch64-linux-gnu-gcc -Os -static -nostdlib -ffreestanding \
        -fno-stack-protector -fno-asynchronous-unwind-tables \
        -Wl,--entry=_start \
        -DNOMOUNT_NL_PROTO="${NOMOUNT_NL_PROTO}" \
        "${WORKDIR}/NoMount-Suite/userspace/src/nm.c" \
        -o "$NM_BIN"
      chmod 0755 "$NM_BIN"
      if [[ ! -s "$NM_BIN" ]] || ! head -c 4 "$NM_BIN" | grep -q 'ELF'; then
        echo "[ERROR] Compiled NoMount nm binary is invalid at ${NM_BIN}" >&2
        exit 1
      fi
      NM_REPACK="${PKG_DIR}/nomount_repack"
      rm -rf "$NM_REPACK"
      mkdir -p "$NM_REPACK"
      unzip -q "${DIST_DIR}/${nm_zip_name}" -d "$NM_REPACK"
      if [[ ! -f "${NM_REPACK}/bin/arm64-v8a/nm" ]]; then
        echo "[ERROR] bin/arm64-v8a/nm not found inside ${nm_zip_name}" >&2
        exit 1
      fi
      cp -f "$NM_BIN" "${NM_REPACK}/bin/arm64-v8a/nm"
      chmod 0755 "${NM_REPACK}/bin/arm64-v8a/nm"
      (
        cd "$NM_REPACK"
        find . -type f \
          ! -path './META-INF/*' \
          ! -name 'nomount.sha256sums' \
          -print0 | sort -z | xargs -0 sha256sum \
          | sed 's/^\([0-9a-f]\{64\}\) \*/\1  /' > nomount.sha256sums
        sha256sum -c nomount.sha256sums >/dev/null
      )
      nm_custom_zip="${nm_zip_name%.zip}-proto${NOMOUNT_NL_PROTO}.zip"
      (
        cd "$NM_REPACK"
        zip -r9 "${DIST_DIR}/${nm_custom_zip}" .
      )
      rm -f "${DIST_DIR}/${nm_zip_name}"
      NOMOUNT_MODULE_ASSET="${nm_custom_zip} (repacked bin/arm64-v8a/nm for netlink proto ${NOMOUNT_NL_PROTO}; ${nomount_info#*(}"
      echo "[+] Repacked NoMount-Suite module for netlink proto ${NOMOUNT_NL_PROTO}: ${nm_custom_zip}"
    fi
  else
    echo "[WARN] Could not fetch NoMount-Suite module ZIP from upstream releases; continuing."
    NOMOUNT_MODULE_ASSET="unavailable (fetch skipped)"
  fi
fi

if [[ "$ROOT_IMPL" != "none" ]]; then
  MANAGER_REPO=""
  case "$ROOT_IMPL" in
    sukisu-nova) MANAGER_REPO="SukiSU-Nova/SukiSU-Nova" ;;
    kernelsu-next) MANAGER_REPO="KernelSU-Next/KernelSU-Next" ;;
    bakasu) MANAGER_REPO="Baka-SU/BakaSU" ;;
    finasu) MANAGER_REPO="LyraVoid/FinaSU" ;;
    kazesu) MANAGER_REPO="KazeSU/KazeSU" ;;
    kowsu) MANAGER_REPO="KOWX712/KernelSU" ;;
    rksu) MANAGER_REPO="rksuorg/KernelSU" ;;
    xeckernel) MANAGER_REPO="byBOOK10086/XECKernelPro" ;;
    yukisu) MANAGER_REPO="Rouyashiki/YukiSU" ;;
    sakisu) MANAGER_REPO="XingChenRS/SakiSU" ;;
    wild-ksu) MANAGER_REPO="WildKernels/Wild_KSU" ;;
    kernelsu) MANAGER_REPO="tiann/KernelSU" ;;
    mksu) MANAGER_REPO="5ec1cff/KernelSU" ;;
    apatch-kernelpatch) MANAGER_REPO="bmax121/APatch" ;;
  esac
  if [[ -n "$MANAGER_REPO" ]]; then
    if manager_info="$(fetch_github_release_asset "$MANAGER_REPO" "manager_apk" "$DIST_DIR")"; then
      ROOT_MANAGER_ASSET="$manager_info"
    else
      echo "[WARN] Could not fetch Root Manager APK from ${MANAGER_REPO}; continuing."
      ROOT_MANAGER_ASSET="unavailable (${MANAGER_REPO})"
    fi
  fi
fi

# 7. Copy raw Image & config
cp -f "${PKG_DIR}/${IMAGE_BASENAME}" "${DIST_DIR}/${ARTIFACT_PREFIX}-${IMAGE_BASENAME}"
cp -f "${OUT_DIR}/.config" "${DIST_DIR}/${ARTIFACT_PREFIX}.config"

# 8. Generate SHA256SUMS.txt & BUILD_INFO.md
(
  cd "$DIST_DIR"
  find . -maxdepth 1 -type f ! -name SHA256SUMS.txt -printf '%f\0' | sort -z | xargs -0 -r sha256sum > SHA256SUMS.txt
)

KERNEL_COMMIT="unknown"
ROOT_REPO="unknown"
ROOT_BRANCH="unknown"
ROOT_COMMIT="unknown"
NATIVE_SUSFS="unknown"
SUSFS_COMMIT="unknown"
SUKISU_PATCH_COMMIT="unknown"
WILD_PATCHES_COMMIT="unknown"
BBG_COMMIT="unknown"
NOMOUNT_COMMIT="unknown"
DROIDSPACES_COMMIT="unknown"
DETECTED_UNAME=""
DETECTED_COMPRESSION=""
DETECTED_OS_PATCH_LEVEL=""

load_safe_env() {
  local env_file="$1"
  [[ -f "$env_file" ]] || return 0
  while IFS= read -r -d '' k && IFS= read -r -d '' v; do
    case "$k" in
      KERNEL_COMMIT) KERNEL_COMMIT="$v" ;;
      ROOT_REPO) ROOT_REPO="$v" ;;
      ROOT_BRANCH) ROOT_BRANCH="$v" ;;
      ROOT_COMMIT) ROOT_COMMIT="$v" ;;
      NATIVE_SUSFS) NATIVE_SUSFS="$v" ;;
      SUSFS_COMMIT) SUSFS_COMMIT="$v" ;;
      SUKISU_PATCH_COMMIT) SUKISU_PATCH_COMMIT="$v" ;;
      WILD_PATCHES_COMMIT) WILD_PATCHES_COMMIT="$v" ;;
      BBG_COMMIT) BBG_COMMIT="$v" ;;
      NOMOUNT_COMMIT) NOMOUNT_COMMIT="$v" ;;
      DROIDSPACES_COMMIT) DROIDSPACES_COMMIT="$v" ;;
      DETECTED_UNAME) DETECTED_UNAME="$v" ;;
      DETECTED_COMPRESSION) DETECTED_COMPRESSION="$v" ;;
      DETECTED_OS_PATCH_LEVEL) DETECTED_OS_PATCH_LEVEL="$v" ;;
    esac
  done < <(ENV_PATH="$env_file" python3 - <<'PYEOF'
import os, pathlib, shlex, sys

p = pathlib.Path(os.environ["ENV_PATH"])
for raw in p.read_text(encoding="utf-8", errors="replace").splitlines():
    line = raw.strip()
    if not line or line.startswith("#") or "=" not in line:
        continue
    k, v = line.split("=", 1)
    k = k.strip()
    if not k.isidentifier():
        continue
    try:
        parts = shlex.split(v)
        val = parts[0] if len(parts) == 1 else v.strip()
    except ValueError:
        val = v.strip()
    val = val.replace("\r", "").replace("\n", "")
    sys.stdout.buffer.write(k.encode("utf-8") + b"\x00" + val.encode("utf-8") + b"\x00")
PYEOF
)
}

load_safe_env "${WORKDIR}/versions.env"
load_safe_env "${WORKDIR}/boot_detect.env"

STOCK_DETECT_LINE=""
if [[ -n "${DETECTED_UNAME:-}" ]]; then
  STOCK_DETECT_LINE="- **Detected Stock Kernel**: \`${DETECTED_UNAME}\` (compression: \`${DETECTED_COMPRESSION:-unknown}\`, patch level: \`${DETECTED_OS_PATCH_LEVEL:-unknown}\`)"
fi

SOURCE_URL_LINE=""
if [[ -n "${KERNEL_SOURCE_URL:-}" ]]; then
  SOURCE_URL_LINE="- **Kernel Source URL**: \`${KERNEL_SOURCE_URL}\`"
fi

# Extra metadata for Kernel Health. Keep URLs, free-form input and keys out of this section.
report_builder_options() {
  local name
  local -a optional=(CLANG_OVERRIDE ROOT_BRANCH_OVERRIDE KERNEL_SUFFIX)
  local -a choices=(CREATE_RELEASE)
  if [[ "$SKIP_BOOT_IMG" == "true" ]]; then
    optional+=(KERNEL_SOURCE_URL KERNEL_BRANCH KERNEL_SUBDIR EXTRA_CLONE_SPECS ANYKERNEL_URL)
    choices+=(CLONE_SUBMODULES)
    if [[ "${DEFCONFIG_NAME:-}" =~ ^[a-zA-Z0-9_./+[:space:]-]+$ && "${DEFCONFIG_NAME:-}" != *$'\n'* && "${DEFCONFIG_NAME:-}" != *$'\r'* ]]; then
      printf -- '- **defconfig**: `%s`\n' "$DEFCONFIG_NAME"
    fi
  else
    optional+=(KERNEL_BRANCH_OVERRIDE SUSFS_COMMIT_OVERRIDE STOCK_BOOT_URL CUSTOM_KPM_URLS)
    choices+=(AUTO_MATCH_KMI_BRANCH)
    if [[ "${REQUESTED_GKI:-}" == auto ]]; then
      printf -- '- **gki_version**: `auto`\n'
    fi
  fi
  for name in "${optional[@]}"; do
    if [[ -n "${!name:-}" ]]; then
      printf -- '- **%s**: `provided`\n' "${name,,}"
    else
      printf -- '- **%s**: `unset`\n' "${name,,}"
    fi
  done
  for name in "${choices[@]}"; do
    case "${!name:-}" in
      true|false) printf -- '- **%s**: `%s`\n' "${name,,}" "${!name}" ;;
    esac
  done
}

NOMOUNT_REPORT="\`${EFF_NOMOUNT}\`"
if [[ "$EFF_NOMOUNT" == "true" ]]; then
  NOMOUNT_REPORT="\`${EFF_NOMOUNT}\` (netlink proto: \`${NOMOUNT_NL_PROTO}\`)"
fi

cat > "${DIST_DIR}/BUILD_INFO.md" <<EOF
# Kernel Build Report

${SOURCE_URL_LINE}
- **Target Series**: \`${GKI_VERSION}\`
- **Kernel Release**: \`${KERNEL_RELEASE}\`
${STOCK_DETECT_LINE}
- **Feature Preset**: \`${FEATURE_PRESET}\`
- **Root Implementation**: \`${ROOT_IMPL}\` (\`${ROOT_REPO}\` @ \`${ROOT_BRANCH}\`)
- **Native SUSFS in Root**: \`${NATIVE_SUSFS}\`
- **SUSFS**: \`${EFF_SUSFS}\`
- **KPM (patch_linux)**: \`${EFF_KPM}\`
- **Baseband-guard**: \`${EFF_BBG}\`
- **NoMount-Suite (CONFIG_NOMOUNT)**: ${NOMOUNT_REPORT}
- **Stealth Patches (WildKernels)**: \`${ENABLE_STEALTH_PATCHES}\`
- **ZRAM / LZ4KD**: \`${EFF_LZ4KD}\`
- **TCP BBR**: \`${EFF_BBR}\`
- **Extra Packs**: \`${EXTRA_PACKS}\` (ntsync: \`${EFF_NTSYNC}\`, droidspaces: \`${EFF_DROIDSPACES}\`)
- **LTO Mode**: \`${LTO_MODE}\`

## Builder options
$(report_builder_options)

## Upstream Commits
- **Kernel Source**: \`${KERNEL_COMMIT}\`
- **Root Repo**: \`${ROOT_COMMIT}\`
- **SUSFS4KSU**: \`${SUSFS_COMMIT}\`
- **SukiSU_patch**: \`${SUKISU_PATCH_COMMIT}\`
- **SukiSU_KernelPatch_patch**: \`${KP_PATCH_COMMIT}\`
- **WildKernels/kernel_patches**: \`${WILD_PATCHES_COMMIT}\`
- **Baseband-guard**: \`${BBG_COMMIT}\`
- **NoMount-Suite**: \`${NOMOUNT_COMMIT}\`
- **DroidSpaces-OSS**: \`${DROIDSPACES_COMMIT}\`

## Companion Packages
- **NoMount-Suite Module**: \`${NOMOUNT_MODULE_ASSET}\`
- **Root Manager APK**: \`${ROOT_MANAGER_ASSET}\`

## Artifacts & SHA256 Checksums
\`\`\`
$(cat "${DIST_DIR}/SHA256SUMS.txt")
\`\`\`
EOF

echo "[+] Packaging complete. Output files in ${DIST_DIR}:"
ls -lh "$DIST_DIR"
