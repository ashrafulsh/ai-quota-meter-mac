#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")/.."

ARCHS="$(uname -m)" scripts/build.sh

target="/Applications/AI Quota Meter.app"
options=()
[ -e "$target" ] || options=(--args --open-at-login)
while pkill -x AIQuotaMeter; do sleep 0.2; done
rm -rf "$target"
ditto "dist/AI Quota Meter.app" "$target"
open "$target" ${options[@]+"${options[@]}"}
echo "Installed $target"
