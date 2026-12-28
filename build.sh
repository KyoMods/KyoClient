#!/usr/bin/env bash
set -euo pipefail

ROOT="$(cd "$(dirname "$0")" && pwd)"
cd "$ROOT"

echo "==> Building KyoClient (release) via xtool..."
BUILD_OUT="$(mktemp)"
set +e
xtool dev build -c release 2>&1 | tee "$BUILD_OUT"
XTOOL_RC=${PIPESTATUS[0]}
set -e

APP_DIR="$ROOT/xtool/KyoClient.app"
if [ "$XTOOL_RC" -ne 0 ]; then
  # Known xtool quirk: static fat-archive xcframeworks (e.g. Libbox.framework) get copied into
  # Frameworks/, causing xtool's internal ad-hoc zsign pass to fail. If compilation succeeded
  # and the app bundle exists, strip static Frameworks and continue cleanly.
  if grep -q "Build complete!" "$BUILD_OUT" && [ -d "$APP_DIR" ]; then
    echo "==> Build succeeded; removing static Libbox.framework from bundle before packaging..."
    rm -f "$BUILD_OUT"
  else
    rm -f "$BUILD_OUT"
    exit "$XTOOL_RC"
  fi
else
  rm -f "$BUILD_OUT"
fi

# Never ship a static ar-archive framework inside Frameworks/
rm -rf "$APP_DIR/PlugIns/KyoTunnel.appex/Frameworks/Libbox.framework"
rm -rf "$APP_DIR/Frameworks/Libbox.framework"
rmdir "$APP_DIR/PlugIns/KyoTunnel.appex/Frameworks" 2>/dev/null || true
rmdir "$APP_DIR/Frameworks" 2>/dev/null || true

# Verify the extension binary actually linked PacketTunnelProvider and Libbox
python3 - "$APP_DIR/PlugIns/KyoTunnel.appex/KyoTunnel" <<'PY'
import sys
path = sys.argv[1]
data = open(path, "rb").read()
size_mb = len(data) / (1024 * 1024)
has_provider = b"KyoPacketTunnelProvider" in data
has_libbox = b"LibboxSetup" in data
print(f"KyoTunnel binary: {size_mb:.2f} MB | KyoPacketTunnelProvider={has_provider} | LibboxSetup={has_libbox}")
if not (has_provider and has_libbox):
    sys.exit("ERROR: KyoTunnel executable is missing linked provider/Libbox symbols!")
PY

# Bundle primary + alternate KyoClient app icons and verify Info.plist references
python3 "$ROOT/icon.py" add "$APP_DIR"

echo "==> Packaging KyoClient.ipa..."
rm -rf "$ROOT/xtool/Payload" "$ROOT/KyoClient.ipa"
mkdir -p "$ROOT/xtool/Payload"
cp -R "$APP_DIR" "$ROOT/xtool/Payload/"
(cd "$ROOT/xtool" && zip -qry "$ROOT/KyoClient.ipa" Payload)
rm -rf "$ROOT/xtool/Payload"

ls -lh "$ROOT/KyoClient.ipa"
