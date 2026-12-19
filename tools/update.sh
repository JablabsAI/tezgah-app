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

echo "== signing team"
# Fill DEVELOPMENT_TEAM in Config/Local.xcconfig (git-ignored) once, from the "Apple Development"
# certificate Xcode created in the login keychain (its OU field is the Team ID). Without it Xcode
# forgets the Team after every xcodegen run. Skipped when already set or when the choice is ambiguous.
if ! grep -qE '^[[:space:]]*DEVELOPMENT_TEAM[[:space:]]*=[[:space:]]*[A-Z0-9]{10}' Config/Local.xcconfig 2>/dev/null; then
  certdir="$(mktemp -d)"
  security find-certificate -a -c "Apple Development" -p 2>/dev/null \
    | awk -v d="$certdir" '/BEGIN CERTIFICATE/{n++} n{print > (d "/c" n ".pem")}' || true
  teams=""
  for f in "$certdir"/c*.pem; do
    [ -f "$f" ] || continue
    t="$(openssl x509 -noout -subject -in "$f" 2>/dev/null | grep -oE 'OU ?= ?[A-Z0-9]{10}' | grep -oE '[A-Z0-9]{10}$' || true)"
    [ -n "$t" ] && teams="$teams $t"
  done
  rm -rf "$certdir"
  teams="$(echo $teams | tr ' ' '\n' | sort -u | tr '\n' ' ')"
  set -- $teams
  if [ "$#" -eq 1 ]; then
    echo "DEVELOPMENT_TEAM = $1" >> Config/Local.xcconfig
    echo "Team ID $1 written to Config/Local.xcconfig"
  elif [ "$#" -eq 0 ]; then
    echo "No Apple Development certificate yet: pick the Team once in Xcode (Signing & Capabilities),"
    echo "press Run once, then run this script again."
  else
    echo "Several teams found ($teams): add the right one to Config/Local.xcconfig as"
    echo "  DEVELOPMENT_TEAM = XXXXXXXXXX"
  fi
else
  echo "already set in Config/Local.xcconfig"
fi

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
