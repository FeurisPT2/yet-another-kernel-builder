#!/usr/bin/env bash
set -euo pipefail

WORKDIR="${WORKDIR:-$PWD}"
KERNEL_SOURCE_URL="${KERNEL_SOURCE_URL:-}"
KERNEL_BRANCH="${KERNEL_BRANCH:-}"
KERNEL_SUBDIR="${KERNEL_SUBDIR:-}"
CLONE_SUBMODULES="${CLONE_SUBMODULES:-true}"
EXTRA_CLONE_SPECS="${EXTRA_CLONE_SPECS:-}"
CUSTOM_REPO_TOKEN="${CUSTOM_REPO_TOKEN:-}"

if [[ -z "$KERNEL_SOURCE_URL" ]]; then
  echo "[ERROR] KERNEL_SOURCE_URL is required." >&2
  exit 1
fi

cleanup_git_auth() {
  if [[ -n "${CUSTOM_REPO_TOKEN:-}" ]]; then
    git config --global --unset-all "url.https://x-access-token:${CUSTOM_REPO_TOKEN}@github.com/.insteadOf" 2>/dev/null || true
  fi
}
trap cleanup_git_auth EXIT

if [[ -n "$CUSTOM_REPO_TOKEN" ]]; then
  echo "::add-mask::${CUSTOM_REPO_TOKEN}"
  git config --global "url.https://x-access-token:${CUSTOM_REPO_TOKEN}@github.com/.insteadOf" "https://github.com/"
  echo "[+] Configured GitHub token authentication for private repositories."
fi

clone_repo_ref() {
  local url="$1"
  local ref="$2"
  local dest_dir="$3"

  rm -rf "$dest_dir"
  if [[ -z "$ref" ]]; then
    echo "[+] Cloning ${url} (default branch) -> ${dest_dir}..."
    git clone --depth=1 "$url" "$dest_dir"
    return 0
  fi

  echo "[+] Cloning ${url} (ref: ${ref}) -> ${dest_dir}..."
  if ! git clone --depth=1 -b "$ref" "$url" "$dest_dir" 2>/dev/null; then
    echo "[+] Ref '${ref}' is not a branch/tag; cloning default branch and checking out commit..."
    rm -rf "$dest_dir"
    git clone --depth=50 "$url" "$dest_dir"
    (
      cd "$dest_dir"
      git fetch --depth=50 origin "$ref" || true
      git checkout "$ref"
    )
  fi
}

SRC_REPO="${WORKDIR}/src_repo"
clone_repo_ref "$KERNEL_SOURCE_URL" "$KERNEL_BRANCH" "$SRC_REPO"

if [[ "$CLONE_SUBMODULES" == "true" && -f "${SRC_REPO}/.gitmodules" ]]; then
  echo "[+] Initializing git submodules (safe fallback enabled)..."
  if ! (
    cd "$SRC_REPO"
    git submodule sync --recursive
    git submodule update --init --recursive --depth=1
  ); then
    echo "[WARN] One or more submodules failed to initialize; continuing build."
  fi
fi

if [[ -n "$KERNEL_SUBDIR" ]]; then
  CLEAN_SUBDIR="${KERNEL_SUBDIR#./}"
  CLEAN_SUBDIR="${CLEAN_SUBDIR#/}"
  if [[ "$CLEAN_SUBDIR" == *".."* ]]; then
    echo "[ERROR] Invalid KERNEL_SUBDIR: ${KERNEL_SUBDIR}" >&2
    exit 1
  fi
  RESOLVED_KERNEL_DIR="${SRC_REPO}/${CLEAN_SUBDIR}"
else
  RESOLVED_KERNEL_DIR="$SRC_REPO"
fi

if [[ ! -d "$RESOLVED_KERNEL_DIR" ]]; then
  echo "[ERROR] Kernel directory not found at ${RESOLVED_KERNEL_DIR}" >&2
  exit 1
fi

if [[ -n "$EXTRA_CLONE_SPECS" ]]; then
  echo "[+] Processing EXTRA_CLONE_SPECS..."
  SPEC_LINES="$(printf '%s\n' "$EXTRA_CLONE_SPECS" | tr ';' '\n')"
  while IFS= read -r raw_line; do
    line="$(printf '%s' "$raw_line" | sed -E 's/^[[:space:]]+//; s/[[:space:]]+$//')"
    [[ -z "$line" ]] && continue

    if [[ "$line" != *"->"* ]]; then
      echo "[ERROR] Invalid extra_clone_specs entry (missing '->'): ${line}" >&2
      exit 1
    fi

    left="$(printf '%s' "${line%%->*}" | sed -E 's/^[[:space:]]+//; s/[[:space:]]+$//')"
    right="$(printf '%s' "${line#*->}" | sed -E 's/^[[:space:]]+//; s/[[:space:]]+$//')"

    if [[ -z "$left" || -z "$right" ]]; then
      echo "[ERROR] Empty URL or destination path in extra_clone_specs: ${line}" >&2
      exit 1
    fi

    dest_rel="${right#./}"
    if [[ -z "$dest_rel" || "$dest_rel" == /* || "$dest_rel" =~ (^|/)\.\.(/|$) ]]; then
      echo "[ERROR] Unsafe destination path in extra_clone_specs: ${right}" >&2
      exit 1
    fi

    extra_url="$left"
    extra_ref=""
    if [[ "$left" =~ ^(https?://[^/]+/[^@]+)@(.+)$ ]]; then
      extra_url="${BASH_REMATCH[1]}"
      extra_ref="${BASH_REMATCH[2]}"
    fi

    target_dir="${RESOLVED_KERNEL_DIR}/${dest_rel}"
    mkdir -p "$(dirname "$target_dir")"
    clone_repo_ref "$extra_url" "$extra_ref" "$target_dir"
  done <<< "$SPEC_LINES"
fi

if [[ -n "${GITHUB_ENV:-}" ]]; then
  echo "KERNEL_DIR=${RESOLVED_KERNEL_DIR}" >> "$GITHUB_ENV"
fi

KERNEL_HEAD="$(git -C "$RESOLVED_KERNEL_DIR" rev-parse --short HEAD 2>/dev/null || echo 'unknown')"
echo "[+] Custom kernel source ready at ${RESOLVED_KERNEL_DIR} (commit: ${KERNEL_HEAD})"
