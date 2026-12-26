#!/usr/bin/env bash
# Copyright (C) 2026 Paul Lambert
# SPDX-License-Identifier: GPL-3.0-or-later OR LicenseRef-Commercial
#
# Fetches nymble/trillium-dsp at a pinned commit and builds
# TrilliumDSP.xcframework into apple/TrillKit/Frameworks/.
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "$0")/../.." && pwd)"
TRILLIUM_DSP_REPO="https://github.com/nymble/trillium-dsp.git"
TRILLIUM_DSP_REV="f817578964439d5e3540e5fef431b737a77af0e5"
SRC_DIR="$ROOT_DIR/build/trillium-dsp-src"
OUT_DIR="$ROOT_DIR/apple/TrillKit/Frameworks"

if [ -d "$OUT_DIR/TrilliumDSP.xcframework" ] && [ "${FORCE_REBUILD:-0}" != "1" ]; then
  echo "TrilliumDSP.xcframework already present at $OUT_DIR/TrilliumDSP.xcframework"
  exit 0
fi

mkdir -p "$ROOT_DIR/build" "$OUT_DIR"
if [ ! -d "$SRC_DIR/.git" ]; then
  git clone "$TRILLIUM_DSP_REPO" "$SRC_DIR"
fi

git -C "$SRC_DIR" fetch --depth 1 origin "$TRILLIUM_DSP_REV"
git -C "$SRC_DIR" checkout --detach "$TRILLIUM_DSP_REV"

chmod +x "$SRC_DIR/scripts/build-xcframework.sh"
"$SRC_DIR/scripts/build-xcframework.sh" "$OUT_DIR"
