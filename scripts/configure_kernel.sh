#!/usr/bin/env bash
set -euo pipefail

WORKDIR="${WORKDIR:-$PWD}"
KERNEL_DIR="${KERNEL_DIR:-$WORKDIR/common}"
OUT_DIR="${OUT_DIR:-$WORKDIR/out}"
GKI_VERSION="${GKI_VERSION:-}"
ROOT_IMPL="${ROOT_IMPL:-sukisu-nova}"
ENABLE_SUSFS="${ENABLE_SUSFS:-true}"
ENABLE_KPM="${ENABLE_KPM:-true}"
ENABLE_BBG="${ENABLE_BBG:-true}"
ENABLE_NOMOUNT="${ENABLE_NOMOUNT:-false}"
ENABLE_STEALTH_PATCHES="${ENABLE_STEALTH_PATCHES:-true}"
ENABLE_LZ4KD="${ENABLE_LZ4KD:-false}"
ENABLE_BBR="${ENABLE_BBR:-true}"
EXTRA_PACKS="${EXTRA_PACKS:-none}"
LTO_MODE="${LTO_MODE:-thin}"
KERNEL_SUFFIX="${KERNEL_SUFFIX:-}"
DEFCONFIG_NAME="${DEFCONFIG_NAME:-gki_defconfig}"

if [[ -n "$KERNEL_SUFFIX" && ! "$KERNEL_SUFFIX" =~ ^[A-Za-z0-9._+-]*$ ]]; then
  echo "[ERROR] Invalid KERNEL_SUFFIX '${KERNEL_SUFFIX}'. Allowed characters: A-Za-z0-9._+-" >&2
  exit 1
fi

read -ra DEFCONFIG_ARR <<< "$DEFCONFIG_NAME"
PRIMARY_DEFCONFIG="${DEFCONFIG_ARR[0]:-gki_defconfig}"
CFG_TOOL="${KERNEL_DIR}/scripts/config"

if [[ -f "${OUT_DIR}/.config" ]]; then
  DEFCONFIG="${OUT_DIR}/.config"
else
  DEFCONFIG="${KERNEL_DIR}/arch/arm64/configs/${PRIMARY_DEFCONFIG}"
  if [[ ! -f "$DEFCONFIG" ]]; then
    echo "[ERROR] ${PRIMARY_DEFCONFIG} not found at ${DEFCONFIG}" >&2
    if [[ -d "${KERNEL_DIR}/arch/arm64/configs" ]]; then
      echo "[HINT] Available defconfigs under arch/arm64/configs/ (first 60):" >&2
      find "${KERNEL_DIR}/arch/arm64/configs" -type f -printf '%P\n' | sort | head -n 60 >&2
    fi
    exit 1
  fi
fi

if [[ ! -x "$CFG_TOOL" ]]; then
  chmod +x "$CFG_TOOL"
fi

echo "[+] Configuring ${DEFCONFIG}..."

# Keep vendor module symbol compatibility when adding out-of-tree features
"$CFG_TOOL" --file "$DEFCONFIG" --disable CONFIG_TRIM_UNUSED_KSYMS

# WildKernels Misc Configs for GKI stability, containers, and module compatibility
"$CFG_TOOL" --file "$DEFCONFIG" \
  --enable CONFIG_OVERLAY_FS \
  --enable CONFIG_TMPFS_XATTR \
  --enable CONFIG_TMPFS_POSIX_ACL \
  --enable CONFIG_KALLSYMS \
  --enable CONFIG_KALLSYMS_ALL \
  --enable CONFIG_BPF_EVENTS \
  --enable CONFIG_FUSE_BPF

if [[ "$ROOT_IMPL" != "none" && "$ROOT_IMPL" != "apatch-kernelpatch" ]]; then
  "$CFG_TOOL" --file "$DEFCONFIG" \
    --enable CONFIG_KSU \
    --enable CONFIG_KPROBES

  if [[ "$ROOT_IMPL" == "sukisu-nova" && -f "${KERNEL_DIR}/drivers/kernelsu/Kconfig" ]]; then
    KSU_KCFG="${KERNEL_DIR}/drivers/kernelsu/Kconfig"
    for ksu_sym in CONFIG_KSU_LSM_SECURITY_HOOKS CONFIG_KSU_FEATURE_ADBROOT CONFIG_KSU_HOSTSREDIRECT; do
      sym_name="${ksu_sym#CONFIG_}"
      if grep -q "config ${sym_name}" "$KSU_KCFG"; then
        "$CFG_TOOL" --file "$DEFCONFIG" --enable "$ksu_sym"
      fi
    done
    if [[ "$ENABLE_SUSFS" != "true" ]] && grep -q 'config KSU_HACK_ARM64_BRANCH_LINK' "$KSU_KCFG"; then
      "$CFG_TOOL" --file "$DEFCONFIG" --enable CONFIG_KSU_HACK_ARM64_BRANCH_LINK
    fi
    echo "[+] Enabled SukiSU-Nova builtin-new feature options."
  fi

  if [[ "$ROOT_IMPL" == "kazesu" && "$ENABLE_STEALTH_PATCHES" == "true" && -f "${KERNEL_DIR}/drivers/kernelsu/Kconfig" ]]; then
    KSU_KCFG="${KERNEL_DIR}/drivers/kernelsu/Kconfig"
    for ksu_sym in CONFIG_KSU_STEALTH CONFIG_KSU_KPROBES_HIDE; do
      sym_name="${ksu_sym#CONFIG_}"
      if grep -q "config ${sym_name}" "$KSU_KCFG"; then
        "$CFG_TOOL" --file "$DEFCONFIG" --enable "$ksu_sym"
      fi
    done
    echo "[+] Enabled KazeSU stealth feature options."
  fi
fi

if [[ "$ENABLE_SUSFS" == "true" && "$ROOT_IMPL" != "none" && "$ROOT_IMPL" != "apatch-kernelpatch" ]]; then
  "$CFG_TOOL" --file "$DEFCONFIG" \
    --enable CONFIG_KSU_SUSFS \
    --enable CONFIG_KSU_SUSFS_INLINE_HOOK \
    --enable CONFIG_KSU_SUSFS_SUS_PATH \
    --enable CONFIG_KSU_SUSFS_SUS_MOUNT \
    --enable CONFIG_KSU_SUSFS_SUS_KSTAT \
    --enable CONFIG_KSU_SUSFS_SPOOF_UNAME \
    --enable CONFIG_KSU_SUSFS_ENABLE_LOG \
    --enable CONFIG_KSU_SUSFS_HIDE_KSU_SUSFS_SYMBOLS \
    --enable CONFIG_KSU_SUSFS_SPOOF_CMDLINE_OR_BOOTCONFIG \
    --enable CONFIG_KSU_SUSFS_OPEN_REDIRECT \
    --enable CONFIG_KSU_SUSFS_SUS_MAP \
    --enable CONFIG_KSU_SUSFS_PRIORITY_UID_FILTER

  if [[ "$ROOT_IMPL" == "finasu" && -f "${KERNEL_DIR}/drivers/kernelsu/Kconfig" ]]; then
    if grep -q 'config KSU_HOOK_SUSFS_INLINE' "${KERNEL_DIR}/drivers/kernelsu/Kconfig"; then
      "$CFG_TOOL" --file "$DEFCONFIG" --enable CONFIG_KSU_HOOK_SUSFS_INLINE
      echo "[+] Enabled FinaSU SUSFS inline hook backend."
    fi
  fi

  if [[ "$ROOT_IMPL" == "kernelsu-next" && -f "${KERNEL_DIR}/drivers/kernelsu/Kconfig" ]]; then
    KSU_KCFG="${KERNEL_DIR}/drivers/kernelsu/Kconfig"
    for sym in \
      CONFIG_KSU_SUSFS_AUTO_ADD_SUS_KSU_DEFAULT_MOUNT \
      CONFIG_KSU_SUSFS_AUTO_ADD_SUS_BIND_MOUNT \
      CONFIG_KSU_SUSFS_TRY_UMOUNT \
      CONFIG_KSU_SUSFS_AUTO_ADD_TRY_UMOUNT_FOR_BIND_MOUNT; do
      sym_name="${sym#CONFIG_}"
      if grep -q "config ${sym_name}" "$KSU_KCFG"; then
        "$CFG_TOOL" --file "$DEFCONFIG" --enable "$sym"
      fi
    done
    if grep -q 'config KSU_SUSFS_SUS_SU' "$KSU_KCFG"; then
      "$CFG_TOOL" --file "$DEFCONFIG" --disable CONFIG_KSU_SUSFS_SUS_SU
    fi
  fi
fi

if [[ "$ENABLE_KPM" == "true" && ( "$ROOT_IMPL" == "sukisu-nova" || "$ROOT_IMPL" == "kazesu" ) ]]; then
  "$CFG_TOOL" --file "$DEFCONFIG" \
    --enable CONFIG_KPM \
    --disable CONFIG_ARM64_BTI_KERNEL
  echo "[+] Enabled CONFIG_KPM and disabled CONFIG_ARM64_BTI_KERNEL for kpimg/KPM compatibility on ARMv9 CPUs"
elif [[ "$ROOT_IMPL" == "apatch-kernelpatch" ]]; then
  "$CFG_TOOL" --file "$DEFCONFIG" --disable CONFIG_ARM64_BTI_KERNEL
  echo "[+] Disabled CONFIG_ARM64_BTI_KERNEL for KernelPatch compatibility on ARMv9 CPUs"
fi

if [[ "$ENABLE_BBG" == "true" ]]; then
  "$CFG_TOOL" --file "$DEFCONFIG" --enable CONFIG_BBG
  if [[ -f "${KERNEL_DIR}/security/Kconfig" ]]; then
    sed -i '/^config LSM$/,/^[[:space:]]*help$/{ /^[[:space:]]*default/ { /baseband_guard/! s/selinux/selinux,baseband_guard/ } }' "${KERNEL_DIR}/security/Kconfig"
    echo "[+] Added baseband_guard to default CONFIG_LSM in security/Kconfig (preserving landlock)"
  fi
  CURRENT_LSM="$(grep -E '^CONFIG_LSM=' "$DEFCONFIG" | head -n1 | sed -E 's/^CONFIG_LSM="(.*)"$/\1/' || true)"
  if [[ -n "$CURRENT_LSM" && ",${CURRENT_LSM}," != *",baseband_guard,"* ]]; then
    if [[ ",${CURRENT_LSM}," == *",selinux,"* ]]; then
      NEW_LSM="$(printf '%s' "$CURRENT_LSM" | sed -E 's/(^|,)selinux(,|$)/\1selinux,baseband_guard\2/')"
    else
      NEW_LSM="${CURRENT_LSM},baseband_guard"
    fi
    "$CFG_TOOL" --file "$DEFCONFIG" --set-str CONFIG_LSM "$NEW_LSM"
    echo "[+] Updated explicit CONFIG_LSM=${NEW_LSM}"
  fi
fi

if [[ "$ENABLE_NOMOUNT" == "true" ]]; then
  if ! grep -q 'config NOMOUNT' "${KERNEL_DIR}/fs/Kconfig"; then
    echo "[ERROR] CONFIG_NOMOUNT missing in fs/Kconfig; ensure NoMount-Suite patches were applied." >&2
    exit 1
  fi
  "$CFG_TOOL" --file "$DEFCONFIG" --enable CONFIG_NOMOUNT
  echo "[+] Enabled CONFIG_NOMOUNT=y"
fi

if [[ "$ENABLE_LZ4KD" == "true" ]]; then
  if grep -q 'CRYPTO_LZ4KD' "${KERNEL_DIR}/crypto/Kconfig"; then
    "$CFG_TOOL" --file "$DEFCONFIG" \
      --enable CONFIG_ZSMALLOC \
      --enable CONFIG_ZRAM \
      --enable CONFIG_CRYPTO_LZ4KD \
      --enable CONFIG_ZRAM_DEF_COMP_LZ4KD \
      --enable CONFIG_ZRAM_WRITEBACK \
      --enable CONFIG_ZRAM_MEMORY_TRACKING
  else
    echo "[WARN] CRYPTO_LZ4KD not found in crypto/Kconfig; skipping ZRAM/LZ4KD flags."
  fi
fi

if [[ "$ENABLE_BBR" == "true" ]]; then
  "$CFG_TOOL" --file "$DEFCONFIG" \
    --enable CONFIG_TCP_CONG_ADVANCED \
    --enable CONFIG_TCP_CONG_BBR \
    --enable CONFIG_NET_SCH_FQ \
    --enable CONFIG_DEFAULT_BBR \
    --set-str CONFIG_DEFAULT_TCP_CONG bbr
fi

if [[ "$EXTRA_PACKS" == *"net"* ]]; then
  echo "[+] Enabling GKI KMI-safe networking configs (WireGuard, TTL/HL, TPROXY, IPSet, CAKE, CIFS; skipping NF_TABLES to preserve struct net ABI)..."
  "$CFG_TOOL" --file "$DEFCONFIG" \
    --enable CONFIG_WIREGUARD \
    --enable CONFIG_NETFILTER_XT_TARGET_HL \
    --enable CONFIG_IP_NF_TARGET_TTL \
    --enable CONFIG_IP6_NF_TARGET_HL \
    --enable CONFIG_NETFILTER_XT_TARGET_TPROXY \
    --enable CONFIG_NETFILTER_XT_MATCH_SOCKET \
    --enable CONFIG_NF_TPROXY_IPV4 \
    --enable CONFIG_NF_TPROXY_IPV6 \
    --enable CONFIG_IP_SET \
    --enable CONFIG_IP_SET_HASH_IP \
    --enable CONFIG_IP_SET_HASH_NET \
    --enable CONFIG_NET_SCH_CAKE \
    --enable CONFIG_NET_SCH_FQ_CODEL \
    --enable CONFIG_CIFS \
    --enable CONFIG_CIFS_XATTR
fi

if [[ "$EXTRA_PACKS" == *"ntsync"* ]]; then
  if grep -q 'config NTSYNC' "${KERNEL_DIR}/drivers/misc/Kconfig"; then
    "$CFG_TOOL" --file "$DEFCONFIG" --enable CONFIG_NTSYNC
    echo "[+] Enabled CONFIG_NTSYNC=y"
  else
    echo "[WARN] config NTSYNC not found in drivers/misc/Kconfig; skipping CONFIG_NTSYNC."
  fi
fi

if [[ "$EXTRA_PACKS" == *"droidspaces"* ]]; then
  echo "[+] Enabling Docker / LXC / DroidSpaces container configs..."
  "$CFG_TOOL" --file "$DEFCONFIG" \
    --enable CONFIG_PID_NS \
    --enable CONFIG_SYSVIPC \
    --enable CONFIG_POSIX_MQUEUE \
    --enable CONFIG_IPC_NS \
    --enable CONFIG_USER_NS \
    --enable CONFIG_NET_NS \
    --enable CONFIG_UTS_NS \
    --enable CONFIG_DEVTMPFS \
    --enable CONFIG_BINFMT_MISC \
    --enable CONFIG_BINFMT_SCRIPT \
    --enable CONFIG_BINFMT_ELF \
    --enable CONFIG_CGROUPS \
    --enable CONFIG_MEMCG \
    --enable CONFIG_BRIDGE \
    --enable CONFIG_VETH \
    --enable CONFIG_MACVLAN \
    --enable CONFIG_NETFILTER_XT_MATCH_ADDRTYPE \
    --enable CONFIG_NETFILTER_XT_MATCH_CONNTRACK \
    --enable CONFIG_TMPFS_POSIX_ACL \
    --enable CONFIG_TMPFS_XATTR \
    --enable CONFIG_IP6_NF_NAT \
    --enable CONFIG_IP6_NF_TARGET_MASQUERADE \
    --enable CONFIG_IP_NF_TARGET_REJECT \
    --enable CONFIG_IP6_NF_TARGET_REJECT \
    --enable CONFIG_NETFILTER_XT_TARGET_LOG \
    --enable CONFIG_NETFILTER_XT_MATCH_RECENT \
    --enable CONFIG_IP_SET \
    --enable CONFIG_IP_SET_HASH_IP \
    --enable CONFIG_IP_SET_HASH_NET \
    --enable CONFIG_NETFILTER_XT_SET
  # CGROUP_DEVICE / CGROUP_PIDS change struct css_set / task_struct -> break GKI KMI
  if [[ "$GKI_VERSION" == kernel-* ]]; then
    "$CFG_TOOL" --file "$DEFCONFIG" \
      --enable CONFIG_CGROUP_DEVICE \
      --enable CONFIG_CGROUP_PIDS
  fi
fi

case "$LTO_MODE" in
  thin)
    "$CFG_TOOL" --file "$DEFCONFIG" \
      --enable CONFIG_LTO_CLANG_THIN \
      --disable CONFIG_LTO_CLANG_FULL \
      --disable CONFIG_LTO_NONE
    ;;
  full)
    "$CFG_TOOL" --file "$DEFCONFIG" \
      --enable CONFIG_LTO_CLANG_FULL \
      --disable CONFIG_LTO_CLANG_THIN \
      --disable CONFIG_LTO_NONE
    ;;
  none)
    "$CFG_TOOL" --file "$DEFCONFIG" \
      --enable CONFIG_LTO_NONE \
      --disable CONFIG_LTO_CLANG_THIN \
      --disable CONFIG_LTO_CLANG_FULL
    ;;
  *)
    echo "[ERROR] Unsupported LTO_MODE: $LTO_MODE" >&2
    exit 1
    ;;
esac

KMI_GEN=""
AOSP_BRANCH=""
for kmi_cfg in "${KERNEL_DIR}/bazel/constants.scl" "${KERNEL_DIR}/build.config.constants" "${KERNEL_DIR}/build.config.common"; do
  if [[ -f "$kmi_cfg" ]]; then
    [[ -z "$KMI_GEN" ]] && KMI_GEN="$(grep -E '^KMI_GENERATION=' "$kmi_cfg" | head -n1 | cut -d= -f2 | tr -d "[:space:]\"'" || true)"
    [[ -z "$AOSP_BRANCH" ]] && AOSP_BRANCH="$(grep -E '^BRANCH=' "$kmi_cfg" | head -n1 | cut -d= -f2 | tr -d "[:space:]\"'" || true)"
  fi
done

if [[ -n "$KMI_GEN" && -n "$AOSP_BRANCH" ]]; then
  ANDROID_GEN="${AOSP_BRANCH%%-*}"
  SHORT_SHA="$(git -C "$KERNEL_DIR" rev-parse --short=12 HEAD 2>/dev/null || echo '000000000000')"
  KMI_LOCALVER="-${ANDROID_GEN}-${KMI_GEN}-g${SHORT_SHA}"
  case "$AOSP_BRANCH" in
    *-6.6|*-6.12|*-6.18) KMI_LOCALVER="${KMI_LOCALVER}-4k" ;;
  esac
  "$CFG_TOOL" --file "$DEFCONFIG" \
    --set-str CONFIG_LOCALVERSION "${KMI_LOCALVER}${KERNEL_SUFFIX}" \
    --disable CONFIG_LOCALVERSION_AUTO
  echo "[+] Preserving GKI KMI localversion: ${KMI_LOCALVER}${KERNEL_SUFFIX}"
elif [[ -n "$KERNEL_SUFFIX" ]]; then
  "$CFG_TOOL" --file "$DEFCONFIG" \
    --set-str CONFIG_LOCALVERSION "$KERNEL_SUFFIX" \
    --disable CONFIG_LOCALVERSION_AUTO
else
  "$CFG_TOOL" --file "$DEFCONFIG" \
    --disable CONFIG_LOCALVERSION_AUTO
fi

if [[ -f "${KERNEL_DIR}/scripts/setlocalversion" ]]; then
  sed -i 's/-dirty//g' "${KERNEL_DIR}/scripts/setlocalversion"
fi

echo "[+] ${DEFCONFIG} configuration complete."
