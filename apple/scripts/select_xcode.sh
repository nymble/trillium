#!/usr/bin/env bash
# Copyright (C) 2026 Paul Lambert
# SPDX-License-Identifier: GPL-3.0-or-later OR LicenseRef-Commercial
#
# Select Xcode 27 on a GitHub-hosted `xcode-27` runner and fail loudly if it
# is not available, so a build can never silently fall back to an older
# toolchain (App Store Connect ITMS-90725: iOS apps must be built with the
# iOS 27 SDK or later from April 2027).
#
# Usage: apple/scripts/select_xcode.sh [VERSION]   (default 27.2)
# Exports DEVELOPER_DIR to later workflow steps when GITHUB_ENV is set.
set -euo pipefail

want="${1:-27.2}"
app="/Applications/Xcode_${want}.app"
if [ ! -d "$app" ]; then
  echo "Xcode $want not found at $app" >&2
  ls -d /Applications/Xcode*.app >&2 || true
  exit 1
fi

sudo xcode-select -s "$app"
export DEVELOPER_DIR="$app/Contents/Developer"
if [ -n "${GITHUB_ENV:-}" ]; then
  echo "DEVELOPER_DIR=$DEVELOPER_DIR" >> "$GITHUB_ENV"
fi

xcodebuild -version
xcodebuild -showsdks | grep -E 'iOS|Simulator - iOS|macOS' || true

ver="$(xcodebuild -version | awk '/^Xcode / {print $2; exit}')"
if [ "${ver%%.*}" != "${want%%.*}" ]; then
  echo "Expected Xcode ${want%%.*}.x but got ${ver:-unknown}" >&2
  exit 1
fi
if ! xcodebuild -showsdks | grep -q "iphoneos${want%%.*}\."; then
  echo "The iOS ${want%%.*} SDK is not present in $app" >&2
  exit 1
fi
echo "Using Xcode $ver with the iOS ${want%%.*} SDK"
