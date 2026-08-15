#!/bin/bash
set -euo pipefail

script_dir="$(cd "$(dirname "$0")" && pwd)"
plugin_dir="$(cd "$script_dir/.." && pwd)"
native_dir="$plugin_dir/native"
app_dir="$native_dir/build/GestureMouse.app"

swift build --package-path "$native_dir" -c release
binary_path="$(swift build --package-path "$native_dir" -c release --show-bin-path)/GestureMouse"

mkdir -p "$app_dir/Contents/MacOS" "$app_dir/Contents/Resources"
cp "$binary_path" "$app_dir/Contents/MacOS/GestureMouse"
cp "$native_dir/Info.plist" "$app_dir/Contents/Info.plist"
codesign --force --deep --sign - "$app_dir"
echo "$app_dir"
