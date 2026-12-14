#!/usr/bin/env bash
set -euo pipefail

GKI_VERSION="${GKI_VERSION:?GKI_VERSION is required}"
TOOLCHAIN_DIR="${TOOLCHAIN_DIR:-$PWD/toolchains/clang}"
CLANG_OVERRIDE="${CLANG_OVERRIDE:-}"

resolve_clang_revision() {
  if [[ -n "$CLANG_OVERRIDE" ]]; then
    echo "$CLANG_OVERRIDE"
    return 0
  fi

  case "$GKI_VERSION" in
    kernel-4.19|kernel-5.4|android12-5.10|android13-5.10) echo "clang-r416183b" ;;
    android13-5.15|android14-5.15) echo "clang-r450784e" ;;
    android14-6.1)                 echo "clang-r487747c" ;;
    android15-6.6)                 echo "clang-r510928" ;;
    android16-6.12)                echo "clang-r536225" ;;
    *)
      echo "[ERROR] Unsupported GKI_VERSION: $GKI_VERSION" >&2
      return 1
      ;;
  esac
}

CLANG_REV="$(resolve_clang_revision)"
echo "[+] Using AOSP Clang revision: ${CLANG_REV} for ${GKI_VERSION}"

if [[ ! -x "${TOOLCHAIN_DIR}/bin/clang" ]]; then
  echo "[+] Downloading ${CLANG_REV}..."
  mkdir -p "${TOOLCHAIN_DIR}"
  TMP_ARCHIVE="$(mktemp --suffix=.tar.gz)"
  trap 'rm -f "$TMP_ARCHIVE"' EXIT

  URL="https://android.googlesource.com/platform/prebuilts/clang/host/linux-x86/+archive/refs/heads/main/${CLANG_REV}.tar.gz"
  curl -fL --retry 3 --retry-delay 5 "$URL" -o "$TMP_ARCHIVE"
  tar -xzf "$TMP_ARCHIVE" -C "${TOOLCHAIN_DIR}"
  rm -f "$TMP_ARCHIVE"
  trap - EXIT
else
  echo "[+] Reusing cached Clang at ${TOOLCHAIN_DIR}"
fi

if [[ ! -x "${TOOLCHAIN_DIR}/bin/clang" ]]; then
  echo "[ERROR] clang binary not found at ${TOOLCHAIN_DIR}/bin/clang" >&2
  exit 1
fi

echo "[+] Verifying toolchain binaries..."
"${TOOLCHAIN_DIR}/bin/clang" --version
"${TOOLCHAIN_DIR}/bin/ld.lld" --version
