#!/usr/bin/env bash
set -euo pipefail

# Permanent CI helper for Nusantara Rail Sim:
# Checks the exported APK's binary AndroidManifest.xml and ensures
# android.permission.MANAGE_EXTERNAL_STORAGE (and READ_EXTERNAL_STORAGE)
# are present. Only repacks/re-signs when missing.

APK_INPUT="${1:-}"
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="$(cd "$SCRIPT_DIR/../.." && pwd)"

find_apk() {
  if [[ -n "$APK_INPUT" && -f "$APK_INPUT" ]]; then
    echo "$APK_INPUT"
    return 0
  fi
  if [[ -f "$REPO_ROOT/build/NusantaraRailSim-debug.apk" ]]; then
    echo "$REPO_ROOT/build/NusantaraRailSim-debug.apk"
    return 0
  fi
  python3 - "$REPO_ROOT" <<'PY'
import os, sys
root = sys.argv[1]
skip = {".git", "decoded", "node_modules"}
found = []
for dirpath, dirnames, filenames in os.walk(root):
    dirnames[:] = [d for d in dirnames if d not in skip]
    for fn in filenames:
        if fn.lower().endswith(".apk"):
            p = os.path.join(dirpath, fn)
            found.append((os.path.getmtime(p), p))
if not found:
    sys.exit(1)
found.sort()
print(found[-1][1])
PY
}

check_perm() {
  local apk_path="$1"
  local perm="$2"
  python3 - "$apk_path" "$perm" <<'PY'
import sys, zipfile
apk_path, perm = sys.argv[1], sys.argv[2]
with zipfile.ZipFile(apk_path, "r") as zf:
    data = zf.read("AndroidManifest.xml")
ok = (perm.encode("utf-8") in data) or (perm.encode("utf-16le") in data)
sys.exit(0 if ok else 1)
PY
}

APK="$(find_apk)" || {
  echo "ERROR: No APK found under $REPO_ROOT" >&2
  exit 1
}
echo "[manifest-patch] Target APK: $APK"

PERM_MANAGE="android.permission.MANAGE_EXTERNAL_STORAGE"
PERM_READ="android.permission.READ_EXTERNAL_STORAGE"

if check_perm "$APK" "$PERM_MANAGE"; then
  echo "[manifest-patch] OK: $PERM_MANAGE is ALREADY present in AndroidManifest.xml (no repack needed)."
  exit 0
fi

echo "[manifest-patch] $PERM_MANAGE is MISSING in $APK. Patching permanently via apktool..."

WORK="$(mktemp -d)"
trap 'rm -rf "$WORK"' EXIT

# 1. Obtain apktool (prefer latest GitHub release jar so modern targetSdk tables decode cleanly)
APKTOOL_CMD=()
JAR_PATH="$WORK/apktool.jar"
if python3 - "$JAR_PATH" <<'PY'
import json, sys, urllib.request
jar_out = sys.argv[1]
try:
    req = urllib.request.Request(
        "https://api.github.com/repos/iBotPeaches/Apktool/releases/latest",
        headers={"User-Agent": "nusantara-ci-manifest-patch"},
    )
    with urllib.request.urlopen(req, timeout=20) as resp:
        rel = json.loads(resp.read().decode("utf-8"))
    url = ""
    for asset in rel.get("assets", []):
        name = asset.get("name", "")
        if name.startswith("apktool_") and name.endswith(".jar"):
            url = asset.get("browser_download_url", "")
            break
    if not url:
        sys.exit(1)
    print(f"[manifest-patch] Downloading {url}", file=sys.stderr)
    urllib.request.urlretrieve(url, jar_out)
    sys.exit(0)
except Exception as exc:
    print(f"[manifest-patch] Could not fetch latest apktool jar ({exc}); falling back.", file=sys.stderr)
    sys.exit(1)
PY
then
  APKTOOL_CMD=(java -jar "$JAR_PATH")
elif command -v apktool >/dev/null 2>&1; then
  APKTOOL_CMD=(apktool)
else
  sudo apt-get update -qq
  sudo apt-get install -y -qq apktool
  APKTOOL_CMD=(apktool)
fi

echo "[manifest-patch] apktool version: $("${APKTOOL_CMD[@]}" --version 2>&1 | head -n 1)"

# 2. Decode manifest & resources without touching smali/dex
"${APKTOOL_CMD[@]}" d -s -f "$APK" -o "$WORK/decoded"

MANIFEST="$WORK/decoded/AndroidManifest.xml"
if [[ ! -f "$MANIFEST" ]]; then
  echo "ERROR: Decoded AndroidManifest.xml not found." >&2
  exit 1
fi

# 3. Inject permissions cleanly before <application ...>
python3 - "$MANIFEST" "$PERM_MANAGE" "$PERM_READ" <<'PY'
import re, sys
path, perm_manage, perm_read = sys.argv[1], sys.argv[2], sys.argv[3]
xml = open(path, "r", encoding="utf-8").read()

inserts = []
if perm_manage not in xml:
    inserts.append(f'    <uses-permission android:name="{perm_manage}"/>')
if perm_read not in xml:
    inserts.append(f'    <uses-permission android:name="{perm_read}"/>')

if inserts:
    m = re.search(r"<application\b", xml)
    if not m:
        raise SystemExit("ERROR: <application> tag not found in AndroidManifest.xml")
    block = "\n".join(inserts) + "\n    "
    xml = xml[:m.start()] + block + xml[m.start():]

if "requestLegacyExternalStorage" not in xml:
    xml, count = re.subn(
        r"<application(\s)",
        r'<application android:requestLegacyExternalStorage="true"\1',
        xml,
        count=1,
    )
    if count:
        print("[manifest-patch] Added android:requestLegacyExternalStorage=\"true\"")

open(path, "w", encoding="utf-8").write(xml)
print("[manifest-patch] Updated AndroidManifest.xml with:", ", ".join(inserts) if inserts else "(no new tags)")
PY

# 4. Rebuild APK
REPACKED="$WORK/repacked.apk"
if ! "${APKTOOL_CMD[@]}" b -f "$WORK/decoded" -o "$REPACKED"; then
  echo "[manifest-patch] Retrying apktool build with --use-aapt2..."
  "${APKTOOL_CMD[@]}" b -f --use-aapt2 "$WORK/decoded" -o "$REPACKED"
fi

# 5. Locate Android build-tools (zipalign + apksigner)
find_tool() {
  local tool_name="$1"
  if command -v "$tool_name" >/dev/null 2>&1; then
    command -v "$tool_name"
    return 0
  fi
  local sdk_dir
  for sdk_dir in "${ANDROID_HOME:-}" "${ANDROID_SDK_ROOT:-}" "/usr/local/lib/android/sdk" "$HOME/Android/Sdk"; do
    [[ -n "$sdk_dir" && -d "$sdk_dir/build-tools" ]] || continue
    local bt_dir
    bt_dir="$(find "$sdk_dir/build-tools" -mindepth 1 -maxdepth 1 -type d | sort -V | tail -n 1 || true)"
    if [[ -n "$bt_dir" && -x "$bt_dir/$tool_name" ]]; then
      echo "$bt_dir/$tool_name"
      return 0
    fi
  done
  return 1
}

ZIPALIGN="$(find_tool zipalign)" || {
  echo "ERROR: zipalign not found in PATH or Android SDK build-tools." >&2
  exit 1
}
APKSIGNER="$(find_tool apksigner)" || {
  echo "ERROR: apksigner not found in PATH or Android SDK build-tools." >&2
  exit 1
}

echo "[manifest-patch] zipalign: $ZIPALIGN"
echo "[manifest-patch] apksigner: $APKSIGNER"

# 6. Align APK (prefer 16 KB page alignment for newer Android devices if build-tools supports -P 16)
ALIGNED="$WORK/aligned.apk"
if "$ZIPALIGN" -f -P 16 4 "$REPACKED" "$ALIGNED" >/dev/null 2>&1; then
  echo "[manifest-patch] Aligned with -P 16 4 (16 KB page compatible)"
else
  "$ZIPALIGN" -f -p 4 "$REPACKED" "$ALIGNED"
  echo "[manifest-patch] Aligned with -p 4"
fi

# 7. Sign APK (reuse Godot/workflow debug keystore whenever available)
KS_PATH=""
for cand in \
  "${KEYSTORE_PATH:-}" \
  "${ANDROID_KEYSTORE_PATH:-}" \
  "${GODOT_ANDROID_KEYSTORE_DEBUG_PATH:-}" \
  "${ANDROID_USER_HOME:-$HOME/.android}/debug.keystore" \
  "$HOME/.android/debug.keystore" \
  "/root/.android/debug.keystore"; do
  if [[ -n "$cand" && -f "$cand" ]]; then
    KS_PATH="$cand"
    break
  fi
done

KS_PASS="${KEYSTORE_PASS:-${GODOT_ANDROID_KEYSTORE_DEBUG_PASSWORD:-android}}"
KS_ALIAS="${KEY_ALIAS:-${GODOT_ANDROID_KEYSTORE_DEBUG_USER:-androiddebugkey}}"
KEY_PASS="${KEY_PASS:-$KS_PASS}"

if [[ -z "$KS_PATH" ]]; then
  KS_PATH="$HOME/.android/debug.keystore"
  mkdir -p "$(dirname "$KS_PATH")"
  echo "[manifest-patch] WARNING: No existing debug.keystore found; generating $KS_PATH (uninstall old APK once if signature differs)."
  keytool -genkeypair -v -keystore "$KS_PATH" -alias "$KS_ALIAS" \
    -storepass "$KS_PASS" -keypass "$KEY_PASS" \
    -keyalg RSA -keysize 2048 -validity 10000 \
    -dname "CN=Android Debug,O=Android,C=US" >/dev/null 2>&1
else
  echo "[manifest-patch] Re-signing with keystore: $KS_PATH (alias: $KS_ALIAS)"
fi

SIGNED="$WORK/signed.apk"
"$APKSIGNER" sign \
  --ks "$KS_PATH" \
  --ks-pass "pass:$KS_PASS" \
  --ks-key-alias "$KS_ALIAS" \
  --key-pass "pass:$KEY_PASS" \
  --v1-signing-enabled true \
  --v2-signing-enabled true \
  --v3-signing-enabled true \
  --out "$SIGNED" \
  "$ALIGNED"

# 8. Verify signature and manifest content BEFORE replacing original APK
"$APKSIGNER" verify --print-certs "$SIGNED" | head -n 4
check_perm "$SIGNED" "$PERM_MANAGE" || {
  echo "ERROR: Verification failed — $PERM_MANAGE still missing after patch!" >&2
  exit 1
}

mv -f "$SIGNED" "$APK"
echo "[manifest-patch] SUCCESS: $APK patched, aligned, signed, and verified with $PERM_MANAGE!"
