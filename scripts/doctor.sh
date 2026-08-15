#!/bin/bash
set -euo pipefail

project_dir="$(cd "$(dirname "$0")/.." && pwd)"
failed=0

check() {
  if "$@" >/dev/null 2>&1; then
    echo "ok: $*"
  else
    echo "fail: $*"
    failed=1
  fi
}

if [[ "$(uname -s)" != "Darwin" ]]; then
  echo "fail: dsh-gesture-mouse requires macOS"
  exit 1
fi

check command -v node
check command -v npm
check command -v swift
check command -v codesign
check test -f "$project_dir/dist/index.js"
check test -f "$project_dir/native/build/GestureMouse.app/Contents/MacOS/GestureMouse"
check codesign --verify --deep --strict "$project_dir/native/build/GestureMouse.app"
check plutil -lint "$project_dir/native/build/GestureMouse.app/Contents/Info.plist"

if [[ "$failed" -ne 0 ]]; then
  echo "DOCTOR_FAILED"
  exit 1
fi

echo "DOCTOR_OK"
