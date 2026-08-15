#!/bin/bash
set -euo pipefail

project_dir="$(cd "$(dirname "$0")/.." && pwd)"

if rg -n --hidden \
  --glob '!node_modules/**' \
  --glob '!dist/**' \
  --glob '!native/.build/**' \
  --glob '!native/build/**' \
  --glob '!package-lock.json' \
  --glob '!scripts/check-no-secrets.sh' \
  '(/Users/[^/[:space:]]+|gh[opusr]_[A-Za-z0-9_]{20,}|sk-[A-Za-z0-9_-]{20,}|BEGIN (RSA |EC |OPENSSH )?PRIVATE KEY)' \
  "$project_dir"; then
  echo "Potential secret or personal absolute path found."
  exit 1
fi

echo "NO_SECRETS_FOUND"
