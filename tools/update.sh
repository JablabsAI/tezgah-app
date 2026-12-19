#!/usr/bin/env bash
# One command after every change on GitHub (Mac): latest code + models + regenerated Xcode project.
#
#   bash tools/update.sh
#
# Then in Xcode: Product > Run. Without `xcodegen` new source files are NOT compiled and the phone
# keeps running an old build (QA-P1). The diagnostics overlay's first line shows the built commit.
# Needs bash (macOS 3.2 is fine), git, curl, xcodegen (brew install xcodegen).
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$ROOT"

command -v git >/dev/null 2>&1 || { echo "git not found (xcode-select --install)" >&2; exit 1; }
command -v xcodegen >/dev/null 2>&1 || { echo "xcodegen not found: brew install xcodegen" >&2; exit 1; }

echo "== git pull"
git pull --ff-only

echo "== models"
bash tools/fetch_models.sh

echo "== xcodegen"
xcodegen

if [ ! -f Config/Local.xcconfig ]; then
  echo
  echo "Note: Config/Local.xcconfig is missing - Xcode asks for a Team on every build."
  echo "      cp Config/Local.xcconfig.example Config/Local.xcconfig  (then enter your Team ID)"
fi

echo
echo "Ready: $(git rev-parse --short HEAD). Open TezgahAR.xcodeproj and press Run;"
echo "diagnostics (long press on the top bar) must show: sürüm $(git rev-parse --short HEAD)"
