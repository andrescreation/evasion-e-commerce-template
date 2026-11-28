#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$ROOT_DIR"

echo "=== [1/4] Scanning for Forbidden Dropped Files & Directories ==="
if [ -d ".vscode" ] || [ -d ".idea" ]; then
  echo "FAIL: Forbidden IDE directory (.vscode/ or .idea/) detected."
  exit 1
fi

FORBIDDEN_FILES="$(find . -path ./node_modules -prune -o -path ./.next -prune -o -path ./.git -prune -o -type f \( -iname "*.bat" -o -iname "*.cmd" -o -iname "*.ps1" -o -iname "*.vbs" -o -iname "*.exe" -o -iname "*.dll" -o -iname "*.scr" -o -iname "*.msi" -o -iname "*.com" -o -iname "*.pif" \) -print)"
if [ -n "$FORBIDDEN_FILES" ]; then
  echo "FAIL: Forbidden executable/script files detected:"
  echo "$FORBIDDEN_FILES"
  exit 1
fi

UNAUTHORIZED_SH="$(find . -path ./node_modules -prune -o -path ./.next -prune -o -path ./.git -prune -o -path ./scripts -prune -o -type f -iname "*.sh" -print)"
if [ -n "$UNAUTHORIZED_SH" ]; then
  echo "FAIL: Unauthorized .sh script outside scripts/ detected:"
  echo "$UNAUTHORIZED_SH"
  exit 1
fi

echo "=== [2/4] Scanning for Remote Code Injection & Arbitrary Execution ==="
SCAN_DIRS=(app components hooks lib public styles)
EXISTING_DIRS=()
for d in "${SCAN_DIRS[@]}"; do
  [ -d "$d" ] && EXISTING_DIRS+=("$d")
done

if [ "${#EXISTING_DIRS[@]}" -gt 0 ]; then
  if grep -RInE '\beval\s*\(|new\s+Function\s*\(|child_process|\bexecSync\b|\bspawnSync\b|setTimeout\s*\(\s*["'\''`]|setInterval\s*\(\s*["'\''`]|curl\s+[^|]*\|\s*(ba)?sh|wget\s+[^|]*\|\s*(ba)?sh|dangerouslySetInnerHTML' "${EXISTING_DIRS[@]}"; then
    echo "FAIL: Dangerous code execution or injection sink detected."
    exit 1
  fi
fi

echo "=== [3/4] Scanning for Obfuscated or Malformed Code ==="
if [ "${#EXISTING_DIRS[@]}" -gt 0 ]; then
  if grep -RInE '(\\x[0-9a-fA-F]{2}){8,}|(\\u00[0-9a-fA-F]{2}){8,}|atob\s*\([^)]*\)\s*\)|Buffer\.from\s*\([^,]+,\s*["'\'']base64["'\'']\s*\)\.toString[^;]*eval' "${EXISTING_DIRS[@]}"; then
    echo "FAIL: Obfuscated escape chain or base64 execution detected."
    exit 1
  fi

  if grep -RInP '[\x{202A}-\x{202E}\x{2066}-\x{2069}]' "${EXISTING_DIRS[@]}"; then
    echo "FAIL: Trojan-Source bidirectional Unicode characters detected."
    exit 1
  fi

  while IFS= read -r -d '' file; do
    MAX_LEN="$(awk '{ if (length($0) > max) max = length($0) } END { print max+0 }' "$file")"
    if [ "$MAX_LEN" -gt 4000 ]; then
      echo "FAIL: Single-line obfuscated blob (>4000 chars) in $file (length: $MAX_LEN)"
      exit 1
    fi
  done < <(find "${EXISTING_DIRS[@]}" -type f \( -name "*.ts" -o -name "*.tsx" -o -name "*.js" -o -name "*.jsx" -o -name "*.mjs" -o -name "*.css" \) -print0)
fi

echo "=== [4/4] Scanning Supply-Chain & Secret Leaks ==="
if grep -InE '"(preinstall|install|postinstall)"\s*:' package.json; then
  echo "FAIL: Forbidden lifecycle hook in package.json."
  exit 1
fi

if [ -f "pnpm-lock.yaml" ]; then
  if grep -InE 'tarball:\s*http://|git\+http://|git://' pnpm-lock.yaml; then
    echo "FAIL: Non-HTTPS or insecure tarball URL in pnpm-lock.yaml."
    exit 1
  fi
fi

if grep -RInE 'sk_live_[0-9a-zA-Z]+|service_role\s*[:=]\s*["'\'']eyJ|ghp_[0-9a-zA-Z]{30,}|AIza[0-9A-Za-z_-]{35}|-----BEGIN (RSA |EC |OPENSSH )?PRIVATE KEY-----' "${EXISTING_DIRS[@]}" package.json next.config.mjs 2>/dev/null; then
  echo "FAIL: Hardcoded secret prefix detected."
  exit 1
fi

echo "PASS: Zero malicious, obfuscated, or unsafe code patterns detected."
