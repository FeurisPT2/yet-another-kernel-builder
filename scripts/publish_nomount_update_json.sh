#!/usr/bin/env bash
set -euo pipefail

GITHUB_REPOSITORY="${GITHUB_REPOSITORY:?GITHUB_REPOSITORY is required}"
GITHUB_TOKEN="${GITHUB_TOKEN:?GITHUB_TOKEN is required}"
NOMOUNT_NL_PROTO="${NOMOUNT_NL_PROTO:?NOMOUNT_NL_PROTO is required}"
RELEASE_TAG="${RELEASE_TAG:?RELEASE_TAG is required}"
REPACKED_ZIP_PATH="${REPACKED_ZIP_PATH:?REPACKED_ZIP_PATH is required}"
UPSTREAM_TAG="${UPSTREAM_TAG:-}"

if [[ ! "$NOMOUNT_NL_PROTO" =~ ^[0-9]+$ ]] || (( NOMOUNT_NL_PROTO < 1 || NOMOUNT_NL_PROTO > 31 )); then
  echo "[ERROR] Invalid NOMOUNT_NL_PROTO '${NOMOUNT_NL_PROTO}'. Must be an integer between 1 and 31." >&2
  exit 1
fi

if [[ "$NOMOUNT_NL_PROTO" == "29" ]]; then
  echo "[ERROR] Netlink proto 29 uses upstream NoMount-Suite updateJson; skipping custom feed publish." >&2
  exit 1
fi

if [[ ! -s "$REPACKED_ZIP_PATH" ]]; then
  echo "[ERROR] Repacked NoMount-Suite ZIP not found or empty: ${REPACKED_ZIP_PATH}" >&2
  exit 1
fi

REPACKED_ZIP_NAME="$(basename "$REPACKED_ZIP_PATH")"
ZIP_URL="https://github.com/${GITHUB_REPOSITORY}/releases/download/${RELEASE_TAG}/${REPACKED_ZIP_NAME}"
CHANGELOG_URL="https://raw.githubusercontent.com/${GITHUB_REPOSITORY}/updates/nomount-proto${NOMOUNT_NL_PROTO}-changelog.md"
FEED_FILE="nomount-proto${NOMOUNT_NL_PROTO}.json"
CHANGELOG_FILE="nomount-proto${NOMOUNT_NL_PROTO}-changelog.md"

MODULE_PROP_CONTENT="$(unzip -p "$REPACKED_ZIP_PATH" module.prop)"
if [[ -z "$MODULE_PROP_CONTENT" ]]; then
  echo "[ERROR] Could not read module.prop from ${REPACKED_ZIP_PATH}" >&2
  exit 1
fi

META_LINES="$(
  MODULE_PROP_CONTENT="$MODULE_PROP_CONTENT" python3 - <<'PY'
import os, sys

props = {}
for raw in os.environ["MODULE_PROP_CONTENT"].splitlines():
    line = raw.strip()
    if not line or line.startswith("#") or "=" not in line:
        continue
    k, v = line.split("=", 1)
    props[k.strip()] = v.strip()

version = props.get("version", "").strip()
vc_raw = props.get("versionCode", "").strip()
engine = props.get("engineBuild", "unknown").strip() or "unknown"

if not version:
    print("Missing version= in module.prop", file=sys.stderr)
    sys.exit(1)
try:
    vc = int(vc_raw)
except ValueError:
    print(f"Invalid integer versionCode={vc_raw!r} in module.prop", file=sys.stderr)
    sys.exit(1)

print(f"{version}\t{vc}\t{engine}")
PY
)"
IFS=$'\t' read -r MOD_VERSION MOD_VERSION_CODE MOD_ENGINE_BUILD <<< "$META_LINES"

TMP_REPO="$(mktemp -d)"
cleanup() {
  rm -rf "$TMP_REPO"
}
trap cleanup EXIT

REMOTE_URL="https://x-access-token:${GITHUB_TOKEN}@github.com/${GITHUB_REPOSITORY}.git"

if git clone --depth=1 -b updates "$REMOTE_URL" "$TMP_REPO" >/dev/null 2>&1; then
  echo "[+] Cloned existing 'updates' branch from ${GITHUB_REPOSITORY}."
else
  echo "[+] Creating orphan 'updates' branch for ${GITHUB_REPOSITORY}..."
  rm -rf "$TMP_REPO"
  mkdir -p "$TMP_REPO"
  (
    cd "$TMP_REPO"
    git init >/dev/null
    git checkout --orphan updates >/dev/null 2>&1
    git remote add origin "$REMOTE_URL"
  )
fi

git -C "$TMP_REPO" config user.name "github-actions[bot]"
git -C "$TMP_REPO" config user.email "41898282+github-actions[bot]@users.noreply.github.com"

if [[ -f "${TMP_REPO}/${FEED_FILE}" ]]; then
  EXISTING_CHECK="$(
    FEED_PATH="${TMP_REPO}/${FEED_FILE}" NEW_VC="$MOD_VERSION_CODE" python3 - <<'PY'
import json, os, sys
try:
    data = json.load(open(os.environ["FEED_PATH"], "r", encoding="utf-8"))
    old_vc = int(data.get("versionCode", 0))
    new_vc = int(os.environ["NEW_VC"])
    if old_vc > new_vc:
        print(f"SKIP:{old_vc}")
    else:
        print(f"UPDATE:{old_vc}")
except Exception:
    print("UPDATE:0")
PY
  )"
  if [[ "$EXISTING_CHECK" == SKIP:* ]]; then
    OLD_VC="${EXISTING_CHECK#SKIP:}"
    echo "[WARN] Existing updates/${FEED_FILE} has newer versionCode (${OLD_VC} > ${MOD_VERSION_CODE}); skipping downgrade."
    exit 0
  fi
fi

FEED_PATH="${TMP_REPO}/${FEED_FILE}" \
MOD_VERSION="$MOD_VERSION" \
MOD_VERSION_CODE="$MOD_VERSION_CODE" \
ZIP_URL="$ZIP_URL" \
CHANGELOG_URL="$CHANGELOG_URL" \
python3 - <<'PY'
import json, os, pathlib

payload = {
    "version": os.environ["MOD_VERSION"],
    "versionCode": int(os.environ["MOD_VERSION_CODE"]),
    "zipUrl": os.environ["ZIP_URL"],
    "changelog": os.environ["CHANGELOG_URL"],
}
text = json.dumps(payload, indent=2, ensure_ascii=False) + "\n"
pathlib.Path(os.environ["FEED_PATH"]).write_text(text, encoding="utf-8", newline="\n")
PY

UPSTREAM_CHANGELOG="$(
  python3 - <<'PY'
import urllib.request

url = "https://raw.githubusercontent.com/Bouteillepleine/NoMount-Suite/main/docs/changelog-latest.md"
try:
    req = urllib.request.Request(url, headers={"User-Agent": "yet-another-kernel-builder"})
    with urllib.request.urlopen(req, timeout=15) as resp:
        txt = resp.read().decode("utf-8", errors="replace").replace("\r\n", "\n").strip()
        if txt:
            print(txt)
except Exception:
    pass
PY
)"

{
  printf '# NoMount-Suite %s (Netlink proto %s)\n\n' "$MOD_VERSION" "$NOMOUNT_NL_PROTO"
  printf -- '- **Module Version**: `%s` (`versionCode`: `%s`)\n' "$MOD_VERSION" "$MOD_VERSION_CODE"
  printf -- '- **Engine Build**: `%s`\n' "$MOD_ENGINE_BUILD"
  printf -- '- **Netlink Protocol**: `%s` (`bin/arm64-v8a/nm` recompiled with `-DNOMOUNT_NL_PROTO=%s`)\n' "$NOMOUNT_NL_PROTO" "$NOMOUNT_NL_PROTO"
  printf -- '- **Release Tag**: `%s`\n' "$RELEASE_TAG"
  printf -- '- **Package**: `%s`\n' "$REPACKED_ZIP_NAME"
  if [[ -n "$UPSTREAM_TAG" ]]; then
    printf -- '- **Upstream Tag**: `Bouteillepleine/NoMount-Suite` @ `%s`\n' "$UPSTREAM_TAG"
  fi
  if [[ -n "$UPSTREAM_CHANGELOG" ]]; then
    printf '\n---\n\n## Upstream Changelog\n\n%s\n' "$UPSTREAM_CHANGELOG"
  else
    printf '\n---\n\nSee upstream release notes at https://github.com/Bouteillepleine/NoMount-Suite/releases\n'
  fi
} > "${TMP_REPO}/${CHANGELOG_FILE}"

(
  cd "$TMP_REPO"
  git add "$FEED_FILE" "$CHANGELOG_FILE"
  if git diff --cached --quiet; then
    echo "[+] No changes to updates/${FEED_FILE} or updates/${CHANGELOG_FILE}."
    exit 0
  fi
  git commit -m "Update NoMount-Suite proto ${NOMOUNT_NL_PROTO} feed to ${MOD_VERSION} (${RELEASE_TAG})" >/dev/null
  if ! git push origin updates >/dev/null 2>&1; then
    echo "[WARN] Initial push to updates failed; retrying after pull --rebase..."
    git pull --rebase origin updates >/dev/null
    git push origin updates >/dev/null
  fi
)

echo "[+] Published updateJson feed: https://raw.githubusercontent.com/${GITHUB_REPOSITORY}/updates/${FEED_FILE}"
echo "[+] Published changelog:       ${CHANGELOG_URL}"
