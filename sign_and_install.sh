#!/usr/bin/env bash
set -euo pipefail

ROOT="$(cd "$(dirname "$0")" && pwd)"
IPA="${1:-$ROOT/KyoClient.ipa}"
P12="${P12_PATH:-$HOME/Рабочий стол/00008101-000808263422001E.p12}"
PROV="${PROV_PATH:-$HOME/Рабочий стол/00008101-000808263422001E.mobileprovision}"
PASS="${SIGN_PASSWORD:?Set SIGN_PASSWORD env var}"
OUT="${2:-$ROOT/KyoClient-signed.ipa}"
WORK="$ROOT/.xtool-tmp/sign"

if [ ! -f "$IPA" ]; then
  echo "ERROR: IPA not found: $IPA" >&2
  exit 1
fi

rm -rf "$WORK"
mkdir -p "$WORK"

# Extract profile metadata & entitlements to align app + appex cleanly
openssl smime -inform der -verify -noverify -in "$PROV" 2>/dev/null > "$WORK/profile.plist"
PROFILE_APP_ID="$(python3 -c '
import plistlib, sys
p = plistlib.load(open(sys.argv[1], "rb"))
app_id = p["Entitlements"]["application-identifier"]
team = p["TeamIdentifier"][0]
prefix = team + "."
print(app_id[len(prefix):] if app_id.startswith(prefix) else app_id)
' "$WORK/profile.plist")"
PROFILE_GROUP="$(python3 -c '
import plistlib, sys
p = plistlib.load(open(sys.argv[1], "rb"))
groups = p["Entitlements"].get("com.apple.security.application-groups", [])
print(groups[0] if groups else "")
' "$WORK/profile.plist")"

echo "==> Signing with profile App ID: $PROFILE_APP_ID"
echo "==> Active App Group from profile: ${PROFILE_GROUP:-none}"

unzip -q "$IPA" -d "$WORK/unzipped"
APP="$(find "$WORK/unzipped/Payload" -maxdepth 1 -name '*.app' | head -n 1)"

if [ -n "$PROFILE_GROUP" ]; then
  python3 - "$APP/Info.plist" "$PROFILE_APP_ID" "$PROFILE_GROUP" <<'PY'
import plistlib, sys
path, app_id, group = sys.argv[1], sys.argv[2], sys.argv[3]
with open(path, "rb") as f:
    info = plistlib.load(f)
info["KyoAppGroupID"] = group
info["KyoTunnelBundleID"] = app_id + ".tunnel"
with open(path, "wb") as f:
    plistlib.dump(info, f)
PY
fi

# Generate entitlements matching the profile capabilities
python3 - "$WORK/profile.plist" "$WORK/entitlements.plist" "$PROFILE_GROUP" <<'PY'
import plistlib, sys
prov = plistlib.load(open(sys.argv[1], "rb"))
src = prov["Entitlements"]
group = sys.argv[3]
out = {
    "application-identifier": src["application-identifier"],
    "com.apple.developer.team-identifier": src["com.apple.developer.team-identifier"],
    "get-task-allow": src.get("get-task-allow", False),
    "com.apple.developer.kernel.increased-memory-limit": src.get("com.apple.developer.kernel.increased-memory-limit", True),
    "com.apple.developer.networking.networkextension": ["packet-tunnel-provider"],
    "com.apple.developer.networking.vpn.api": ["allow-vpn"],
    "keychain-access-groups": src.get("keychain-access-groups", []),
}
if group:
    out["com.apple.security.application-groups"] = [group]
with open(sys.argv[2], "wb") as f:
    plistlib.dump(out, f)
PY

EXTRA_ARGS=()
if [ "${DROP_EXTENSIONS:-0}" = "1" ]; then
  EXTRA_ARGS+=(-E)
  echo "==> DROP_EXTENSIONS=1: stripping PlugIns/"
fi

zsign -f \
  -k "$P12" \
  -p "$PASS" \
  -m "$PROV" \
  -b "$PROFILE_APP_ID" \
  -e "$WORK/entitlements.plist" \
  "${EXTRA_ARGS[@]}" \
  -o "$OUT" \
  "$APP"

rm -rf "$WORK"
ls -lh "$OUT"

if [ "${INSTALL:-1}" = "1" ]; then
  echo "==> Installing $OUT to connected device..."
  ideviceinstaller -i "$OUT"
fi
