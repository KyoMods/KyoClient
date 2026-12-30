#!/usr/bin/env bash
# SPDX-License-Identifier: AGPL-3.0-or-later
# Copyright (C) 2026 KyoMods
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
    echo "==> Build succeeded; removing static frameworks from bundle before packaging..."
    rm -f "$BUILD_OUT"
  else
    rm -f "$BUILD_OUT"
    exit "$XTOOL_RC"
  fi
else
  rm -f "$BUILD_OUT"
fi

# Never ship static ar-archive frameworks inside Frameworks/
rm -rf "$APP_DIR/PlugIns/KyoTunnel.appex/Frameworks/Libbox.framework"
rm -rf "$APP_DIR/PlugIns/KyoXrayTunnel.appex/Frameworks/LibXray.framework"
rm -rf "$APP_DIR/Frameworks/Libbox.framework"
rm -rf "$APP_DIR/Frameworks/LibXray.framework"
rmdir "$APP_DIR/PlugIns/KyoTunnel.appex/Frameworks" 2>/dev/null || true
rmdir "$APP_DIR/PlugIns/KyoXrayTunnel.appex/Frameworks" 2>/dev/null || true
rmdir "$APP_DIR/Frameworks" 2>/dev/null || true

# Verify both extension binaries actually linked their provider classes and core libraries
python3 - \
  "$APP_DIR/PlugIns/KyoTunnel.appex/KyoTunnel" \
  "$APP_DIR/PlugIns/KyoXrayTunnel.appex/KyoXrayTunnel" <<'PY'
import os, sys

checks = [
    (sys.argv[1], b"KyoPacketTunnelProvider", b"LibboxSetup", "KyoTunnel"),
    (sys.argv[2], b"KyoXrayPacketTunnelProvider", b"CGoInvoke", "KyoXrayTunnel"),
]
for path, provider_sym, core_sym, label in checks:
    if not os.path.isfile(path):
        sys.exit(f"ERROR: {label} executable not found at {path}")
    data = open(path, "rb").read()
    size_mb = len(data) / (1024 * 1024)
    has_provider = provider_sym in data
    has_core = core_sym in data
    print(f"{label} binary: {size_mb:.2f} MB | {provider_sym.decode()}={has_provider} | {core_sym.decode()}={has_core}")
    if not (has_provider and has_core):
        sys.exit(f"ERROR: {label} executable is missing linked provider/core symbols!")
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
