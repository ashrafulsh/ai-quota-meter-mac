#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")/.."

version="$(tr -d '[:space:]' < VERSION)"
app="dist/AI Quota Meter.app"
archs="${ARCHS:-arm64 x86_64}"

pids=()
for arch in $archs; do
  swift build -c release --product App --triple "$arch-apple-macosx13.0" --scratch-path ".build-$arch" &
  pids+=($!)
done
for pid in "${pids[@]}"; do wait "$pid"; done

binaries=()
for arch in $archs; do binaries+=(".build-$arch/release/App"); done

rm -rf "$app"
mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources"
lipo -create -output "$app/Contents/MacOS/AIQuotaMeter" "${binaries[@]}"
cp packaging/AppIcon.icns "$app/Contents/Resources/"
sed "s/__VERSION__/$version/g" packaging/Info.plist > "$app/Contents/Info.plist"
codesign --force --sign - "$app"
codesign --verify --strict "$app"

zip="dist/ai-quota-meter-mac-v$version.zip"
rm -f "$zip"
ditto -c -k --keepParent "$app" "$zip"
echo "$zip"
