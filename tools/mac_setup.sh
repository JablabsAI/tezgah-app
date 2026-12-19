#!/usr/bin/env bash
# One-line Mac setup (no Homebrew needed). Paste into Terminal:
#
#   curl -fsSL https://raw.githubusercontent.com/JablabsAI/tezgah-app/main/tools/mac_setup.sh | bash
#
# - installs the official prebuilt XcodeGen into ~/xcodegen (if xcodegen is missing)
# - clones the project to ~/Desktop/tezgah-app (or updates it)
# - creates Config/Local.xcconfig with a personal bundle id (if missing)
# - runs tools/update.sh (models + xcodegen) and opens the Xcode project
# Safe to run again. Needs Xcode (git comes with it).
set -euo pipefail

XCODEGEN_VERSION="2.49.1"
REPO_URL="https://github.com/JablabsAI/tezgah-app.git"
DEST="$HOME/Desktop/tezgah-app"

echo "== XcodeGen"
if ! command -v xcodegen >/dev/null 2>&1 && [ ! -x "$HOME/xcodegen/bin/xcodegen" ]; then
  tmp="$(mktemp -d)"
  curl -fL -o "$tmp/xcodegen.zip" \
    "https://github.com/yonaskolb/XcodeGen/releases/download/${XCODEGEN_VERSION}/xcodegen.zip" </dev/null
  rm -rf "$HOME/xcodegen"
  unzip -q -o "$tmp/xcodegen.zip" -d "$HOME" </dev/null
  rm -rf "$tmp"
fi
if [ -x "$HOME/xcodegen/bin/xcodegen" ]; then
  export PATH="$HOME/xcodegen/bin:$PATH"
  if ! grep -q 'xcodegen/bin' "$HOME/.zshrc" 2>/dev/null; then
    echo 'export PATH="$HOME/xcodegen/bin:$PATH"' >> "$HOME/.zshrc"
  fi
fi
command -v xcodegen >/dev/null 2>&1 || { echo "XcodeGen could not be installed (see ~/xcodegen)" >&2; exit 1; }
xcodegen --version </dev/null || true

echo "== Project"
if [ -d "$DEST/.git" ]; then
  echo "already cloned: $DEST"
else
  git clone "$REPO_URL" "$DEST" </dev/null
fi
cd "$DEST"

if [ ! -f Config/Local.xcconfig ]; then
  user="$(whoami | tr '[:upper:]' '[:lower:]' | tr -cd 'a-z0-9')"
  [ -n "$user" ] || user="dev"
  echo "BRAND_BUNDLE_ID = com.${user}.tezgahar" > Config/Local.xcconfig
  echo "created Config/Local.xcconfig (bundle id com.${user}.tezgahar)"
fi

bash tools/update.sh </dev/null

open TezgahAR.xcodeproj
echo
echo "Xcode: TezgahAR target > Signing & Capabilities > Team = your Apple ID; pick your iPhone; press Run."
