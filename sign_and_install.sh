#!/usr/bin/env bash
# SPDX-License-Identifier: AGPL-3.0-or-later
# Copyright (C) 2026 KyoMods
set -euo pipefail

ROOT="$(cd "$(dirname "$0")" && pwd)"
IPA="${1:-$ROOT/KyoClient.ipa}"
P12="${P12_PATH:-$HOME/Рабочий стол/00008101-000808263422001E.p12}"
PROV="${PROV_PATH:-$HOME/Рабочий стол/00008101-000808263422001E.mobileprovision}"
PASS="${SIGN_PASSWORD:?Set SIGN_PASSWORD env var}"
OUT="${2:-$ROOT/KyoClient-signed.ipa}"

if [ ! -f "$IPA" ]; then
  echo "ERROR: IPA not found: $IPA" >&2
  exit 1
fi

EXTRA_ARGS=()
if [ "${DROP_EXTENSIONS:-0}" = "1" ]; then
  EXTRA_ARGS+=(-E)
  echo "==> DROP_EXTENSIONS=1: stripping PlugIns/"
fi

# Keep the app's own CFBundleIdentifier (app.kyoclient.ios & app.kyoclient.ios.tunnel);
# zsign embeds the provisioning profile and its entitlements directly.
zsign -f \
  -k "$P12" \
  -p "$PASS" \
  -m "$PROV" \
  "${EXTRA_ARGS[@]}" \
  -o "$OUT" \
  "$IPA"

rm -rf "$ROOT/.zsign_cache"
ls -lh "$OUT"

if [ "${INSTALL:-1}" = "1" ]; then
  echo "==> Installing $OUT to connected device..."
  ideviceinstaller -i "$OUT"
fi
