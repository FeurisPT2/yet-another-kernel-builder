#!/usr/bin/env bash
set -euo pipefail

WORKDIR="${WORKDIR:-$PWD}"
KERNEL_DIR="${KERNEL_DIR:-$WORKDIR/common}"
GKI_VERSION="${GKI_VERSION:?GKI_VERSION is required}"
ROOT_IMPL="${ROOT_IMPL:-sukisu-nova}"
ROOT_BRANCH_OVERRIDE="${ROOT_BRANCH_OVERRIDE:-}"
ENABLE_SUSFS="${ENABLE_SUSFS:-true}"
SUSFS_COMMIT_OVERRIDE="${SUSFS_COMMIT_OVERRIDE:-}"
ENABLE_BBG="${ENABLE_BBG:-true}"
ENABLE_NOMOUNT="${ENABLE_NOMOUNT:-false}"
NOMOUNT_NL_PROTO="${NOMOUNT_NL_PROTO:-29}"
ENABLE_STEALTH_PATCHES="${ENABLE_STEALTH_PATCHES:-true}"
ENABLE_LZ4KD="${ENABLE_LZ4KD:-false}"
EXTRA_PACKS="${EXTRA_PACKS:-none}"

VERSIONS_FILE="${WORKDIR}/versions.env"
: > "$VERSIONS_FILE"

record_version() {
  printf '%s=%q\n' "$1" "$2" >> "$VERSIONS_FILE"
}

if [[ ! -d "${KERNEL_DIR}/drivers" ]]; then
  echo "[ERROR] Kernel source directory invalid: ${KERNEL_DIR}" >&2
  exit 1
fi

KERNEL_COMMIT="$(git -C "$KERNEL_DIR" rev-parse --short HEAD 2>/dev/null || echo 'unknown')"
record_version "KERNEL_COMMIT" "$KERNEL_COMMIT"

resolve_kver() {
  case "$GKI_VERSION" in
    kernel-4.19)                   echo "4.19" ;;
    kernel-5.4)                    echo "5.4" ;;
    android12-5.10|android13-5.10) echo "5.10" ;;
    android13-5.15|android14-5.15) echo "5.15" ;;
    android14-6.1)                 echo "6.1" ;;
    android15-6.6)                 echo "6.6" ;;
    android16-6.12)                echo "6.12" ;;
    android17-6.18)                echo "6.18" ;;
    *)
      echo "[ERROR] Unsupported GKI_VERSION: $GKI_VERSION" >&2
      return 1
      ;;
  esac
}

KVER="$(resolve_kver)"

link_ksu_driver() {
  local driver_dir="${KERNEL_DIR}/drivers"
  local ksu_kernel_dir="${WORKDIR}/KernelSU/kernel"
  local driver_makefile="${driver_dir}/Makefile"
  local driver_kconfig="${driver_dir}/Kconfig"

  if [[ ! -d "$ksu_kernel_dir" ]]; then
    echo "[ERROR] KernelSU kernel directory not found at ${ksu_kernel_dir}" >&2
    exit 1
  fi

  local rel_path
  rel_path="$(realpath --relative-to="$driver_dir" "$ksu_kernel_dir")"
  rm -rf "${driver_dir}/kernelsu"
  ln -sfn "$rel_path" "${driver_dir}/kernelsu"
  echo "[+] Linked ${driver_dir}/kernelsu -> ${rel_path}"

  if ! grep -q 'kernelsu' "$driver_makefile"; then
    printf '\nobj-$(CONFIG_KSU) += kernelsu/\n' >> "$driver_makefile"
    echo "[+] Added kernelsu to drivers/Makefile"
  fi

  if ! grep -q 'drivers/kernelsu/Kconfig' "$driver_kconfig"; then
    KCONFIG_PATH="$driver_kconfig" python3 - <<'PY'
import os, pathlib

p = pathlib.Path(os.environ["KCONFIG_PATH"])
lines = p.read_text(encoding="utf-8").splitlines(keepends=True)
end_idx = None
for i, line in enumerate(lines):
    if line.strip() == "endmenu":
        end_idx = i
insert_line = 'source "drivers/kernelsu/Kconfig"\n'
if end_idx is not None:
    lines.insert(end_idx, insert_line)
else:
    lines.append(insert_line)
p.write_text("".join(lines), encoding="utf-8")
PY
    echo "[+] Added kernelsu Kconfig to drivers/Kconfig"
  fi
}

_apply_patch_checked() {
  local label="$1"
  local patch_file="$2"
  local target_dir="${3:-$KERNEL_DIR}"

  if [[ ! -f "$patch_file" ]]; then
    echo "[WARN] ${label}: patch not found at ${patch_file}; skipping."
    return 1
  fi

  echo "[+] Testing ${label} (${patch_file})..."
  if (cd "$target_dir" && patch -p1 --dry-run --forward --batch --fuzz=3 < "$patch_file" >/dev/null 2>&1); then
    echo "[+] Applying ${label}..."
    (cd "$target_dir" && patch -p1 --forward --batch --fuzz=3 < "$patch_file")
    return 0
  else
    echo "[WARN] ${label} dry-run failed or already applied; skipping cleanly."
    return 1
  fi
}

try_apply_patch() {
  _apply_patch_checked "$@" || true
}

require_apply_patch() {
  if ! _apply_patch_checked "$@"; then
    echo "[ERROR] Required patch '$1' failed to apply." >&2
    exit 1
  fi
}

ROOT_REPO=""
ROOT_BRANCH=""
NATIVE_SUSFS="false"

setup_root_impl() {
  rm -rf "${WORKDIR}/KernelSU"

  case "$ROOT_IMPL" in
    sukisu-nova)
      ROOT_REPO="https://github.com/SukiSU-Nova/SukiSU-Nova.git"
      ROOT_BRANCH="builtin-new"
      NATIVE_SUSFS="true"
      ;;
    kernelsu-next)
      if [[ "$ENABLE_SUSFS" == "true" ]]; then
        ROOT_REPO="https://github.com/pershoot/KernelSU-Next.git"
        ROOT_BRANCH="dev-susfs"
        NATIVE_SUSFS="true"
      else
        ROOT_REPO="https://github.com/KernelSU-Next/KernelSU-Next.git"
        ROOT_BRANCH="dev"
        NATIVE_SUSFS="false"
      fi
      ;;
    bakasu)
      ROOT_REPO="https://github.com/Baka-SU/BakaSU.git"
      ROOT_BRANCH="main"
      NATIVE_SUSFS="true"
      ;;
    finasu)
      ROOT_REPO="https://github.com/LyraVoid/FinaSU.git"
      ROOT_BRANCH="master"
      NATIVE_SUSFS="true"
      ;;
    kazesu)
      ROOT_REPO="https://github.com/KazeSU/KazeSU.git"
      ROOT_BRANCH="main"
      NATIVE_SUSFS="false"
      ;;
    kowsu)
      ROOT_REPO="https://github.com/KOWX712/KernelSU.git"
      ROOT_BRANCH="master"
      NATIVE_SUSFS="false"
      ;;
    rksu)
      ROOT_REPO="https://github.com/rksuorg/KernelSU.git"
      if [[ "$ENABLE_SUSFS" == "true" ]]; then
        ROOT_BRANCH="susfs-rksu-master"
        NATIVE_SUSFS="true"
      else
        ROOT_BRANCH="main"
        NATIVE_SUSFS="false"
      fi
      ;;
    rexxsu)
      ROOT_REPO="https://github.com/RexxSU/KernelSU.git"
      ROOT_BRANCH="rebase"
      NATIVE_SUSFS="false"
      ;;
    samsung-ksu)
      ROOT_REPO="https://github.com/diabl0w/KernelSU.git"
      ROOT_BRANCH="main"
      NATIVE_SUSFS="false"
      ;;
    xeckernel)
      ROOT_REPO="https://github.com/byBOOK10086/XECKernelPro.git"
      ROOT_BRANCH="main"
      NATIVE_SUSFS="true"
      ;;
    yukisu)
      ROOT_REPO="https://github.com/Rouyashiki/YukiSU.git"
      ROOT_BRANCH="main"
      NATIVE_SUSFS="false"
      ;;
    sakisu)
      ROOT_REPO="https://github.com/XingChenRS/SakiSU.git"
      ROOT_BRANCH="main"
      NATIVE_SUSFS="true"
      ;;
    wild-ksu)
      ROOT_REPO="https://github.com/WildKernels/Wild_KSU.git"
      ROOT_BRANCH="dev"
      NATIVE_SUSFS="false"
      ;;
    kernelsu)
      ROOT_REPO="https://github.com/tiann/KernelSU.git"
      ROOT_BRANCH="main"
      NATIVE_SUSFS="false"
      ;;
    mksu)
      ROOT_REPO="https://github.com/5ec1cff/KernelSU.git"
      ROOT_BRANCH="main"
      NATIVE_SUSFS="false"
      ;;
    apatch-kernelpatch)
      echo "[+] Selected apatch-kernelpatch (APatch/Aster/FolkPatch); Image will be patched during packaging."
      record_version "ROOT_REPO" "https://github.com/bmax121/KernelPatch"
      record_version "ROOT_BRANCH" "latest-release"
      record_version "ROOT_COMMIT" "kernelpatch-binary"
      record_version "NATIVE_SUSFS" "false"
      return 0
      ;;
    none)
      echo "[+] Skipping root implementation (ROOT_IMPL=none)"
      record_version "ROOT_REPO" "none"
      record_version "ROOT_BRANCH" "none"
      record_version "ROOT_COMMIT" "none"
      record_version "NATIVE_SUSFS" "false"
      return 0
      ;;
    *)
      echo "[ERROR] Unsupported ROOT_IMPL: $ROOT_IMPL" >&2
      exit 1
      ;;
  esac

  local target_ref="${ROOT_BRANCH_OVERRIDE:-$ROOT_BRANCH}"
  echo "[+] Cloning ${ROOT_IMPL} from ${ROOT_REPO} (ref: ${target_ref})..."
  if [[ -n "$ROOT_BRANCH_OVERRIDE" ]]; then
    if ! git clone --depth=1 -b "$ROOT_BRANCH_OVERRIDE" "$ROOT_REPO" "${WORKDIR}/KernelSU" 2>/dev/null; then
      echo "[+] Ref ${ROOT_BRANCH_OVERRIDE} is not a branch; cloning ${ROOT_BRANCH} and checking out commit..."
      rm -rf "${WORKDIR}/KernelSU"
      git clone --depth=50 -b "$ROOT_BRANCH" "$ROOT_REPO" "${WORKDIR}/KernelSU"
      (
        cd "${WORKDIR}/KernelSU"
        git fetch --depth=50 origin "$ROOT_BRANCH_OVERRIDE" || true
        git checkout "$ROOT_BRANCH_OVERRIDE"
      )
    fi
  else
    git clone --depth=1 -b "$ROOT_BRANCH" "$ROOT_REPO" "${WORKDIR}/KernelSU"
  fi

  local root_commit
  root_commit="$(git -C "${WORKDIR}/KernelSU" rev-parse --short HEAD 2>/dev/null || echo 'unknown')"
  record_version "ROOT_REPO" "$ROOT_REPO"
  record_version "ROOT_BRANCH" "$target_ref"
  record_version "ROOT_COMMIT" "$root_commit"
  record_version "NATIVE_SUSFS" "$NATIVE_SUSFS"

  link_ksu_driver
}

setup_susfs() {
  if [[ "$ENABLE_SUSFS" != "true" || "$ROOT_IMPL" == "none" || "$ROOT_IMPL" == "apatch-kernelpatch" ]]; then
    echo "[+] Skipping SUSFS integration"
    record_version "SUSFS_COMMIT" "disabled"
    return 0
  fi

  local susfs_branch
  if [[ "$GKI_VERSION" == kernel-* ]]; then
    susfs_branch="${GKI_VERSION}"
  else
    susfs_branch="gki-${GKI_VERSION}"
  fi
  rm -rf "${WORKDIR}/susfs4ksu"
  if ! git ls-remote --exit-code --heads https://gitlab.com/simonpunk/susfs4ksu.git "refs/heads/${susfs_branch}" >/dev/null 2>&1; then
    echo "[WARN] Upstream susfs4ksu branch '${susfs_branch}' does not exist yet; skipping SUSFS integration."
    record_version "SUSFS_COMMIT" "unavailable (${susfs_branch})"
    return 0
  fi
  echo "[+] Cloning susfs4ksu (branch: ${susfs_branch})..."
  if [[ -n "$SUSFS_COMMIT_OVERRIDE" ]]; then
    git clone -b "$susfs_branch" https://gitlab.com/simonpunk/susfs4ksu.git "${WORKDIR}/susfs4ksu"
    (
      cd "${WORKDIR}/susfs4ksu"
      git fetch origin "$SUSFS_COMMIT_OVERRIDE" || true
      git checkout "$SUSFS_COMMIT_OVERRIDE"
    )
  else
    git clone --depth=1 -b "$susfs_branch" https://gitlab.com/simonpunk/susfs4ksu.git "${WORKDIR}/susfs4ksu"
  fi

  local susfs_commit
  susfs_commit="$(git -C "${WORKDIR}/susfs4ksu" rev-parse --short HEAD 2>/dev/null || echo 'unknown')"
  record_version "SUSFS_COMMIT" "$susfs_commit"

  echo "[+] Copying SUSFS kernel source files..."
  cp -rf "${WORKDIR}/susfs4ksu/kernel_patches/fs/"* "${KERNEL_DIR}/fs/"
  cp -rf "${WORKDIR}/susfs4ksu/kernel_patches/include/linux/"* "${KERNEL_DIR}/include/linux/"

  if [[ "$NATIVE_SUSFS" != "true" ]]; then
    local ksu_patch="${WORKDIR}/susfs4ksu/kernel_patches/KernelSU/10_enable_susfs_for_ksu.patch"
    if [[ -f "$ksu_patch" ]]; then
      echo "[+] Testing 10_enable_susfs_for_ksu.patch on ${ROOT_IMPL}..."
      if (cd "${WORKDIR}/KernelSU" && patch -p1 --dry-run --forward --batch --fuzz=3 < "$ksu_patch" >/dev/null 2>&1); then
        echo "[+] Applying 10_enable_susfs_for_ksu.patch..."
        (cd "${WORKDIR}/KernelSU" && patch -p1 --forward --batch --fuzz=3 < "$ksu_patch")
      else
        echo "[WARN] 10_enable_susfs_for_ksu.patch does not apply cleanly on ${ROOT_IMPL} (fork may have diverged from upstream KernelSU); continuing without it."
      fi
    else
      echo "[WARN] 10_enable_susfs_for_ksu.patch not found at ${ksu_patch}"
    fi
  else
    echo "[+] ${ROOT_IMPL} already includes native SUSFS integration; skipping 10_enable_susfs_for_ksu.patch."
  fi

  local gki_patch
  gki_patch="$(find "${WORKDIR}/susfs4ksu/kernel_patches" -maxdepth 1 -name '50_add_susfs_*.patch' | head -n1)"
  if [[ -z "$gki_patch" || ! -f "$gki_patch" ]]; then
    echo "[ERROR] 50_add_susfs_*.patch not found in susfs4ksu/kernel_patches (branch: ${susfs_branch})" >&2
    exit 1
  fi
  echo "[+] Applying ${gki_patch}..."
  (cd "$KERNEL_DIR" && patch -p1 --forward --batch --fuzz=3 < "$gki_patch")
}

setup_sukisu_patch_repo() {
  rm -rf "${WORKDIR}/SukiSU_patch"
  echo "[+] Cloning SukiSU_patch..."
  git clone --depth=1 https://github.com/SukiSU-Ultra/SukiSU_patch.git "${WORKDIR}/SukiSU_patch"
  local patch_commit
  patch_commit="$(git -C "${WORKDIR}/SukiSU_patch" rev-parse --short HEAD 2>/dev/null || echo 'unknown')"
  record_version "SUKISU_PATCH_COMMIT" "$patch_commit"
}

ensure_wild_patches_repo() {
  if [[ -d "${WORKDIR}/Wild_patches/.git" ]]; then
    return 0
  fi
  rm -rf "${WORKDIR}/Wild_patches"
  echo "[+] Cloning WildKernels/kernel_patches..."
  git clone --depth=1 https://github.com/WildKernels/kernel_patches.git "${WORKDIR}/Wild_patches"
  local wild_commit
  wild_commit="$(git -C "${WORKDIR}/Wild_patches" rev-parse --short HEAD 2>/dev/null || echo 'unknown')"
  record_version "WILD_PATCHES_COMMIT" "$wild_commit"
}

setup_stealth_patches() {
  if [[ "$ENABLE_STEALTH_PATCHES" != "true" ]]; then
    echo "[+] Skipping WildKernels stealth patches"
    if [[ "$EXTRA_PACKS" != *"ntsync"* ]]; then
      record_version "WILD_PATCHES_COMMIT" "disabled"
    fi
    return 0
  fi

  ensure_wild_patches_repo

  try_apply_patch "fake_config" "${WORKDIR}/Wild_patches/common/fake_config.patch"
  try_apply_patch "hide_adb_jdwp_sockets" "${WORKDIR}/Wild_patches/common/hide_adb_jdwp_sockets.patch"

  if [[ "$KVER" == "4.19" || "$KVER" == "5.4" || "$KVER" == "5.10" || "$KVER" == "5.15" ]]; then
    try_apply_patch "unicode_bypass_fix_6.1-" "${WORKDIR}/Wild_patches/common/unicode_bypass_fix_6.1-.patch"
    try_apply_patch "gki_ptrace" "${WORKDIR}/Wild_patches/gki_ptrace.patch"
  else
    try_apply_patch "unicode_bypass_fix_6.1+" "${WORKDIR}/Wild_patches/common/unicode_bypass_fix_6.1+.patch"
  fi

  if [[ "$ENABLE_SUSFS" == "true" && "$ROOT_IMPL" != "none" && "$ROOT_IMPL" != "apatch-kernelpatch" ]]; then
    # SUSFS gki-android13-5.15 OPEN_REDIRECT block contains a second `pgoff = ...`
    # line inside show_map_vma(); park it so 69_hide_stuff.patch cannot mis-apply
    # with fuzz onto the wrong site.
    KERNEL_DIR="$KERNEL_DIR" WORKDIR="$WORKDIR" python3 - <<'PY'
import os, pathlib, re

mmu = pathlib.Path(os.environ["KERNEL_DIR"]) / "fs/proc/task_mmu.c"
snippet_path = pathlib.Path(os.environ["WORKDIR"]) / ".susfs_open_redirect_task_mmu.snippet"
if mmu.is_file():
    text = mmu.read_text(encoding="utf-8")
    pattern = re.compile(
        r"(\t\tstruct inode \*inode = file_inode\(vma->vm_file\);\n)"
        r"(#ifdef CONFIG_KSU_SUSFS_OPEN_REDIRECT\n.*?SUSFS_IS_INODE_OPEN_REDIRECT.*?#endif[^\n]*\n)",
        re.DOTALL,
    )
    m = pattern.search(text)
    if m:
        snippet_path.write_text(m.group(2), encoding="utf-8")
        new_text, count = pattern.subn(r"\1", text, count=1)
        assert count == 1, f"Expected 1 SUSFS OPEN_REDIRECT removal, got {count}"
        mmu.write_text(new_text, encoding="utf-8")
PY

    try_apply_patch "69_hide_stuff" "${WORKDIR}/SukiSU_patch/69_hide_stuff.patch"

    KERNEL_DIR="$KERNEL_DIR" WORKDIR="$WORKDIR" python3 - <<'PY'
import os, pathlib, re

mmu = pathlib.Path(os.environ["KERNEL_DIR"]) / "fs/proc/task_mmu.c"
snippet_path = pathlib.Path(os.environ["WORKDIR"]) / ".susfs_open_redirect_task_mmu.snippet"
if mmu.is_file():
    text = mmu.read_text(encoding="utf-8")
    if snippet_path.is_file():
        anchor = "\t\tstruct inode *inode = file_inode(vma->vm_file);\n"
        count = text.count(anchor)
        assert count == 1, f"Expected 1 SUSFS OPEN_REDIRECT restore target, got {count}"
        text = text.replace(anchor, anchor + snippet_path.read_text(encoding="utf-8"), 1)
        snippet_path.unlink(missing_ok=True)
    text = text.replace("\tstruct dentry *dentry;\n", "\tstruct dentry *dentry = NULL;\n")
    text = re.sub(
        r"\bdentry\s*=\s*file->f_path\.dentry;",
        "dentry = file ? file->f_path.dentry : NULL;",
        text,
    )
    text = re.sub(
        r"if\s*\(\s*dentry\s*\)\s*\{(\s*const char \*path = \(const char \*\)dentry->d_name\.name;)",
        r"if (dentry && dentry->d_name.name) {\1",
        text,
    )
    assert not re.search(r"\bdentry\s*=\s*file->f_path\.dentry;", text), (
        "Unguarded file->f_path.dentry remains in task_mmu.c"
    )
    mmu.write_text(text, encoding="utf-8")

base = pathlib.Path(os.environ["KERNEL_DIR"]) / "fs/proc/base.c"
if base.is_file():
    btext = base.read_text(encoding="utf-8")
    btext = btext.replace(
        'if (strstr(vma->vm_file->f_path.dentry->d_name.name, "lineage"))',
        'if (vma->vm_file->f_path.dentry && vma->vm_file->f_path.dentry->d_name.name && strstr(vma->vm_file->f_path.dentry->d_name.name, "lineage"))',
    )
    base.write_text(btext, encoding="utf-8")
PY
  fi
}

setup_baseband_guard() {
  if [[ "$ENABLE_BBG" != "true" ]]; then
    echo "[+] Skipping Baseband-guard"
    record_version "BBG_COMMIT" "disabled"
    return 0
  fi

  rm -rf "${KERNEL_DIR}/Baseband-guard"
  echo "[+] Cloning Baseband-guard..."
  git clone --depth=1 https://github.com/vc-teahouse/Baseband-guard.git "${KERNEL_DIR}/Baseband-guard"

  local bbg_commit
  bbg_commit="$(git -C "${KERNEL_DIR}/Baseband-guard" rev-parse --short HEAD 2>/dev/null || echo 'unknown')"
  record_version "BBG_COMMIT" "$bbg_commit"

  echo "[+] Running Baseband-guard setup.sh..."
  (cd "$KERNEL_DIR" && bash "${KERNEL_DIR}/Baseband-guard/setup.sh")
}

setup_lz4kd() {
  if [[ "$ENABLE_LZ4KD" != "true" ]]; then
    echo "[+] Skipping ZRAM/LZ4KD"
    return 0
  fi

  local lz4k_src="${WORKDIR}/SukiSU_patch/other/zram/lz4k"
  local lz4kd_patch="${WORKDIR}/SukiSU_patch/other/zram/zram_patch/${KVER}/lz4kd.patch"

  if [[ ! -f "$lz4kd_patch" ]]; then
    echo "[WARN] lz4kd.patch not available for kernel ${KVER} (e.g. 6.12); skipping ZRAM/LZ4KD."
    return 0
  fi

  echo "[+] Testing lz4kd (${KVER}) dry-run before copying lz4k files..."
  if ! (cd "$KERNEL_DIR" && patch -p1 --dry-run --forward --batch --fuzz=3 < "$lz4kd_patch" >/dev/null 2>&1); then
    echo "[WARN] lz4kd (${KVER}) dry-run failed; skipping ZRAM/LZ4KD cleanly."
    return 0
  fi

  echo "[+] Copying LZ4K crypto/include/lib sources..."
  cp -rf "${lz4k_src}/crypto/"* "${KERNEL_DIR}/crypto/"
  cp -rf "${lz4k_src}/include/"* "${KERNEL_DIR}/include/"
  cp -rf "${lz4k_src}/lib/"* "${KERNEL_DIR}/lib/"

  echo "[+] Applying lz4kd (${KVER})..."
  (cd "$KERNEL_DIR" && patch -p1 --forward --batch --fuzz=3 < "$lz4kd_patch")
}

cleanup_protected_exports() {
  if compgen -G "${KERNEL_DIR}/android/abi_gki_protected_exports_*" >/dev/null; then
    echo "[+] Removing abi_gki_protected_exports_* to avoid symbol export conflicts..."
    rm -f "${KERNEL_DIR}/android/abi_gki_protected_exports_"*
  fi
}

setup_nomount() {
  if [[ "$ENABLE_NOMOUNT" != "true" ]]; then
    echo "[+] Skipping NoMount-Suite integration"
    record_version "NOMOUNT_COMMIT" "disabled"
    return 0
  fi

  rm -rf "${WORKDIR}/NoMount-Suite"
  echo "[+] Cloning Bouteillepleine/NoMount-Suite..."
  git clone --depth=1 https://github.com/Bouteillepleine/NoMount-Suite.git "${WORKDIR}/NoMount-Suite"

  local nomount_commit
  nomount_commit="$(git -C "${WORKDIR}/NoMount-Suite" rev-parse --short HEAD 2>/dev/null || echo 'unknown')"
  record_version "NOMOUNT_COMMIT" "$nomount_commit"

  local nm_int_patch="${WORKDIR}/NoMount-Suite/hookless/patches/nomount_kernel_integration.patch"
  local nm_fionread_patch
  if [[ "$KVER" == "4.19" || "$KVER" == "5.4" ]]; then
    nm_fionread_patch="${WORKDIR}/NoMount-Suite/hookless/patches/nomount_fionread_file_ioctl.patch"
  else
    nm_fionread_patch="${WORKDIR}/NoMount-Suite/hookless/patches/nomount_fionread_do_vfs_ioctl.patch"
  fi

  echo "[+] Applying NoMount kernel integration patch (--fuzz=0, before SUSFS)..."
  (cd "$KERNEL_DIR" && patch -p1 --fuzz=0 --forward --batch < "$nm_int_patch")

  echo "[+] Applying NoMount FIONREAD/FIOQSIZE/locks/open_gate patch (--fuzz=0, before SUSFS)..."
  (cd "$KERNEL_DIR" && patch -p1 --fuzz=0 --forward --batch < "$nm_fionread_patch")

  echo "[+] Copying NoMount Prism engine sources (nomount.c / nomount.h) to fs/..."
  cp -f "${WORKDIR}/NoMount-Suite/hookless/src/nomount.c" "${KERNEL_DIR}/fs/nomount.c"
  cp -f "${WORKDIR}/NoMount-Suite/hookless/src/nomount.h" "${KERNEL_DIR}/fs/nomount.h"

  NOMOUNT_NL_PROTO="${NOMOUNT_NL_PROTO:-29}"
  if [[ ! "$NOMOUNT_NL_PROTO" =~ ^[0-9]+$ ]] || (( NOMOUNT_NL_PROTO < 1 || NOMOUNT_NL_PROTO > 31 )); then
    echo "[ERROR] Invalid NOMOUNT_NL_PROTO '${NOMOUNT_NL_PROTO}'. Must be an integer between 1 and 31." >&2
    exit 1
  fi
  if [[ "$NOMOUNT_NL_PROTO" != "29" ]]; then
    sed -i -E "s/^#define NOMOUNT_NL_PROTO[[:space:]]+29$/#define NOMOUNT_NL_PROTO ${NOMOUNT_NL_PROTO}/" "${KERNEL_DIR}/fs/nomount.h"
    if ! grep -qxE "#define NOMOUNT_NL_PROTO ${NOMOUNT_NL_PROTO}" "${KERNEL_DIR}/fs/nomount.h"; then
      echo "[ERROR] Failed to patch NOMOUNT_NL_PROTO=${NOMOUNT_NL_PROTO} in ${KERNEL_DIR}/fs/nomount.h" >&2
      exit 1
    fi
    echo "[+] Patched fs/nomount.h: NOMOUNT_NL_PROTO=${NOMOUNT_NL_PROTO}"
  fi
  record_version "NOMOUNT_NL_PROTO" "$NOMOUNT_NL_PROTO"
}

setup_ntsync() {
  if [[ "$EXTRA_PACKS" != *"ntsync"* ]]; then
    echo "[+] Skipping NTSync"
    return 0
  fi

  if [[ "$GKI_VERSION" == kernel-* ]]; then
    echo "[WARN] NTSync patches target GKI 5.10-6.12; skipping for ${GKI_VERSION}."
    return 0
  fi

  if [[ "$GKI_VERSION" == "android17-6.18" ]]; then
    echo "[+] ${GKI_VERSION} already includes mainline NTSync (drivers/misc/ntsync.c); skipping WildKernels backport patches."
    return 0
  fi

  ensure_wild_patches_repo

  local ntsync_bak=""
  if [[ "$GKI_VERSION" == "android16-6.12" ]]; then
    ntsync_bak="$(mktemp -d)"
    if [[ -f "${KERNEL_DIR}/include/uapi/linux/ntsync.h" ]]; then
      cp -a "${KERNEL_DIR}/include/uapi/linux/ntsync.h" "${ntsync_bak}/ntsync.h"
    fi
    if [[ -f "${KERNEL_DIR}/drivers/misc/ntsync.c" ]]; then
      cp -a "${KERNEL_DIR}/drivers/misc/ntsync.c" "${ntsync_bak}/ntsync.c"
    fi
    echo "[+] Temporarily removing pre-existing ntsync files for android16-6.12..."
    rm -f "${KERNEL_DIR}/include/uapi/linux/ntsync.h" "${KERNEL_DIR}/drivers/misc/ntsync.c"
  fi

  local compat_patch
  case "$GKI_VERSION" in
    android12-5.10|android13-5.10)
      compat_patch="${WORKDIR}/Wild_patches/common/ntsync/ntsync_compat_android12-5.10.patch"
      ;;
    android13-5.15|android14-5.15)
      compat_patch="${WORKDIR}/Wild_patches/common/ntsync/ntsync_compat_android13-5.15.patch"
      ;;
    android14-6.1|android15-6.6|android16-6.12)
      compat_patch="${WORKDIR}/Wild_patches/common/ntsync/ntsync_compat_${GKI_VERSION}.patch"
      ;;
    *)
      echo "[WARN] Unsupported GKI_VERSION for NTSync: ${GKI_VERSION}; skipping."
      if [[ -n "$ntsync_bak" ]]; then
        rm -rf "$ntsync_bak"
      fi
      return 0
      ;;
  esac

  try_apply_patch "ntsync compat (${GKI_VERSION})" "$compat_patch"
  if ! _apply_patch_checked "ntsync base" "${WORKDIR}/Wild_patches/common/ntsync/ntsync_base.patch"; then
    if [[ -n "$ntsync_bak" ]]; then
      echo "[WARN] Restoring original 6.12 ntsync files after ntsync base failure..."
      if [[ -f "${ntsync_bak}/ntsync.h" ]]; then
        cp -a "${ntsync_bak}/ntsync.h" "${KERNEL_DIR}/include/uapi/linux/ntsync.h"
      fi
      if [[ -f "${ntsync_bak}/ntsync.c" ]]; then
        cp -a "${ntsync_bak}/ntsync.c" "${KERNEL_DIR}/drivers/misc/ntsync.c"
      fi
    fi
  fi
  if [[ -n "$ntsync_bak" ]]; then
    rm -rf "$ntsync_bak"
  fi
  return 0
}

setup_droidspaces() {
  if [[ "$EXTRA_PACKS" != *"droidspaces"* ]]; then
    echo "[+] Skipping DroidSpaces-OSS"
    record_version "DROIDSPACES_COMMIT" "disabled"
    return 0
  fi

  rm -rf "${WORKDIR}/Droidspaces-OSS"
  echo "[+] Cloning ravindu644/Droidspaces-OSS..."
  git clone --depth=1 https://github.com/ravindu644/Droidspaces-OSS.git "${WORKDIR}/Droidspaces-OSS"

  local ds_commit
  ds_commit="$(git -C "${WORKDIR}/Droidspaces-OSS" rev-parse --short HEAD 2>/dev/null || echo 'unknown')"
  record_version "DROIDSPACES_COMMIT" "$ds_commit"

  local ds_patches="${WORKDIR}/Droidspaces-OSS/Documentation/resources/kernel-patches/GKI"
  case "$GKI_VERSION" in
    android16-6.12)
      require_apply_patch "DroidSpaces sysvipc kABI (6.12)" "${ds_patches}/kernel-6.12/001.GKI-6.12-or-above-fix_sysvipc_kabi.patch"
      if [[ -f "${KERNEL_DIR}/ipc/namespace.c" ]] && ! grep -q 'EXPORT_SYMBOL_GPL(put_ipc_ns);' "${KERNEL_DIR}/ipc/namespace.c"; then
        printf '\nEXPORT_SYMBOL_GPL(put_ipc_ns);\n' >> "${KERNEL_DIR}/ipc/namespace.c"
      fi
      if [[ -f "${KERNEL_DIR}/ipc/msgutil.c" ]] && ! grep -q 'EXPORT_SYMBOL_GPL(init_ipc_ns);' "${KERNEL_DIR}/ipc/msgutil.c"; then
        printf '\nEXPORT_SYMBOL_GPL(init_ipc_ns);\n' >> "${KERNEL_DIR}/ipc/msgutil.c"
      fi
      ;;
    android17-6.18)
      try_apply_patch "DroidSpaces sysvipc kABI (6.18)" "${ds_patches}/kernel-6.12/001.GKI-6.12-or-above-fix_sysvipc_kabi.patch"
      if [[ -f "${KERNEL_DIR}/ipc/namespace.c" ]] && ! grep -q 'EXPORT_SYMBOL_GPL(put_ipc_ns);' "${KERNEL_DIR}/ipc/namespace.c"; then
        printf '\nEXPORT_SYMBOL_GPL(put_ipc_ns);\n' >> "${KERNEL_DIR}/ipc/namespace.c"
      fi
      if [[ -f "${KERNEL_DIR}/ipc/msgutil.c" ]] && ! grep -q 'EXPORT_SYMBOL_GPL(init_ipc_ns);' "${KERNEL_DIR}/ipc/msgutil.c"; then
        printf '\nEXPORT_SYMBOL_GPL(init_ipc_ns);\n' >> "${KERNEL_DIR}/ipc/msgutil.c"
      fi
      ;;
    android15-6.6|android14-6.1|android14-5.15|android13-5.15)
      require_apply_patch "DroidSpaces sysvipc kABI" "${ds_patches}/below-kernel-6.12/001.GKI-below-6.12-fix_sysvipc_kabi_6_7_8.patch"
      ;;
    android12-5.10|android13-5.10)
      require_apply_patch "DroidSpaces sysvipc kABI" "${ds_patches}/below-kernel-6.12/001.GKI-below-6.12-fix_sysvipc_kabi_6_7_8.patch"
      require_apply_patch "DroidSpaces posix_mqueue kABI (5.10)" "${ds_patches}/below-kernel-6.12/002.5.10_or_lower_use_android_abi_padding_for_posix_mqueue.patch"
      ;;
    kernel-4.19|kernel-5.4)
      echo "[+] Non-GKI series ${GKI_VERSION}: skipping GKI kABI padding patches for DroidSpaces."
      ;;
  esac
}

should_bridge_nomount_susfs() {
  [[ "$ENABLE_NOMOUNT" == "true" && "$ENABLE_SUSFS" == "true" && "$ROOT_IMPL" != "none" && "$ROOT_IMPL" != "apatch-kernelpatch" ]]
}

park_nomount_task_mmu() {
  should_bridge_nomount_susfs || return 0
  echo "[+] Temporarily parking NoMount show_map_vma block so SUSFS Hunk #3 applies cleanly..."
  KERNEL_DIR="$KERNEL_DIR" WORKDIR="$WORKDIR" python3 - <<'PY'
import os, pathlib, re

mmu = pathlib.Path(os.environ["KERNEL_DIR"]) / "fs/proc/task_mmu.c"
snippet_path = pathlib.Path(os.environ["WORKDIR"]) / ".nomount_task_mmu.snippet"
text = mmu.read_text(encoding="utf-8")

pattern = re.compile(
    r"(\t\tdev = inode->i_sb->s_dev;\n\t\tino = inode->i_ino;\n)"
    r"(#ifdef CONFIG_NOMOUNT\n.*?vfs_map_meta_override.*?\n#endif\n)"
    r"(\t\tpgoff = \(\(loff_t\)vma->vm_pgoff\) << PAGE_SHIFT;)",
    re.DOTALL,
)
matches = pattern.findall(text)
assert len(matches) == 1, f"Expected 1 NoMount show_map_vma block, found {len(matches)}"
snippet_path.write_text(matches[0][1], encoding="utf-8")
new_text, count = pattern.subn(r"\1\3", text, count=1)
assert count == 1, f"Expected 1 substitution removing NoMount block, got {count}"
mmu.write_text(new_text, encoding="utf-8")
PY
}

restore_nomount_task_mmu() {
  should_bridge_nomount_susfs || return 0
  echo "[+] Restoring NoMount show_map_vma block alongside SUSFS in fs/proc/task_mmu.c..."
  KERNEL_DIR="$KERNEL_DIR" WORKDIR="$WORKDIR" python3 - <<'PY'
import os, pathlib

mmu = pathlib.Path(os.environ["KERNEL_DIR"]) / "fs/proc/task_mmu.c"
snippet_path = pathlib.Path(os.environ["WORKDIR"]) / ".nomount_task_mmu.snippet"
text = mmu.read_text(encoding="utf-8")
snippet = snippet_path.read_text(encoding="utf-8")

anchor = "\t\tdev = inode->i_sb->s_dev;\n\t\tino = inode->i_ino;\n"
pgoff = "\t\tpgoff = ((loff_t)vma->vm_pgoff) << PAGE_SHIFT;"
target = anchor + pgoff
count = text.count(target)
assert count == 1, f"Expected 1 restore target in fs/proc/task_mmu.c, found {count}"
new_text = text.replace(target, anchor + snippet + pgoff, 1)
mmu.write_text(new_text, encoding="utf-8")
snippet_path.unlink(missing_ok=True)
PY
}

setup_root_impl
setup_nomount
park_nomount_task_mmu
setup_susfs
restore_nomount_task_mmu
setup_sukisu_patch_repo
setup_stealth_patches
setup_baseband_guard
setup_lz4kd
setup_ntsync
setup_droidspaces
cleanup_protected_exports

echo "[+] Root and patch integration complete. Recorded versions:"
cat "$VERSIONS_FILE"
