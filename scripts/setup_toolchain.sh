#!/usr/bin/env bash
set -euo pipefail

GKI_VERSION="${GKI_VERSION:?GKI_VERSION is required}"
TOOLCHAIN_DIR="${TOOLCHAIN_DIR:-$PWD/toolchains/clang}"
CLANG_OVERRIDE="${CLANG_OVERRIDE:-}"

resolve_default_clang() {
  case "$GKI_VERSION" in
    kernel-4.19|kernel-5.4|android12-5.10|android13-5.10)
      echo "clang-r416183b|refs/tags/android-12.0.0_r1"
      ;;
    android13-5.15|android14-5.15)
      echo "clang-r450784d|refs/heads/android13-release"
      ;;
    android14-6.1)
      echo "clang-r487747c|refs/heads/android14-release"
      ;;
    android15-6.6)
      echo "clang-r510928|refs/heads/android15-release"
      ;;
    android16-6.12)
      echo "clang-r536225|refs/heads/main"
      ;;
    android17-6.18)
      echo "clang-r596125|refs/heads/android17-release"
      ;;
    *)
      echo "[ERROR] Unsupported GKI_VERSION: $GKI_VERSION" >&2
      return 1
      ;;
  esac
}

download_and_extract() {
  local url="$1"
  local tmp_archive
  tmp_archive="$(mktemp)"
  if curl -fL --retry 3 --retry-delay 5 "$url" -o "$tmp_archive"; then
    mkdir -p "${TOOLCHAIN_DIR}"
    if tar -xf "$tmp_archive" -C "${TOOLCHAIN_DIR}"; then
      rm -f "$tmp_archive"
      if [[ ! -x "${TOOLCHAIN_DIR}/bin/clang" ]]; then
        local nested_clang
        nested_clang="$(find "${TOOLCHAIN_DIR}" -maxdepth 3 -type f -path '*/bin/clang' 2>/dev/null | head -n1 || true)"
        if [[ -n "$nested_clang" ]]; then
          local nested_root
          nested_root="$(dirname "$(dirname "$nested_clang")")"
          if [[ "$nested_root" != "${TOOLCHAIN_DIR}" ]]; then
            cp -a "${nested_root}/." "${TOOLCHAIN_DIR}/"
            rm -rf "$nested_root"
          fi
        fi
      fi
      return 0
    fi
  fi
  rm -f "$tmp_archive"
  return 1
}

if [[ ! -x "${TOOLCHAIN_DIR}/bin/clang" ]]; then
  if [[ -n "$CLANG_OVERRIDE" ]]; then
    if [[ "$CLANG_OVERRIDE" == http://* || "$CLANG_OVERRIDE" == https://* ]]; then
      echo "[+] Downloading custom Clang tarball: ${CLANG_OVERRIDE}"
      if ! download_and_extract "$CLANG_OVERRIDE"; then
        echo "[ERROR] Failed to download Clang from ${CLANG_OVERRIDE}" >&2
        exit 1
      fi
    else
      echo "[+] Searching AOSP prebuilts for ${CLANG_OVERRIDE}..."
      downloaded="false"
      for ref in \
        refs/heads/main \
        refs/heads/android17-release \
        refs/heads/android16-release \
        refs/heads/android15-release \
        refs/heads/android14-release \
        refs/heads/android13-release \
        refs/tags/android-12.0.0_r1
      do
        candidate_url="https://android.googlesource.com/platform/prebuilts/clang/host/linux-x86/+archive/${ref}/${CLANG_OVERRIDE}.tar.gz"
        echo "[+] Trying ${candidate_url}..."
        if download_and_extract "$candidate_url"; then
          downloaded="true"
          break
        fi
      done
      if [[ "$downloaded" != "true" ]]; then
        echo "[ERROR] Could not locate ${CLANG_OVERRIDE} in AOSP clang prebuilts" >&2
        exit 1
      fi
    fi
  else
    IFS='|' read -r CLANG_REV CLANG_REF <<< "$(resolve_default_clang)"
    echo "[+] Using AOSP Clang ${CLANG_REV} (${CLANG_REF}) for ${GKI_VERSION}"
    URL="https://android.googlesource.com/platform/prebuilts/clang/host/linux-x86/+archive/${CLANG_REF}/${CLANG_REV}.tar.gz"
    if ! download_and_extract "$URL"; then
      echo "[ERROR] Failed to download ${URL}" >&2
      exit 1
    fi
  fi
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
