#!/usr/bin/env bash
# Downloads SAM 2.1 Tiny (Apple Core ML conversion, Hugging Face "apple/coreml-sam2.1-tiny", Apache-2.0)
# into Resources/ML/ for the one-tap countertop selection (v3). Run on the Mac, then `xcodegen`
# (tools/update.sh does both).
#
#   bash tools/fetch_models.sh
#
# ~80 MB. Packages that are already present and verified are skipped. Each model.mlmodel is checked
# against the sha256 below (values from docs/SAM_SPEC.md); weight.bin too once its sha256 is pinned
# (until then only a warning with the computed value).
# REQUIRED: the Xcode project does not build without these files ("Build input file cannot be found").
# Needs only bash (macOS 3.2 is fine), curl and shasum / sha256sum.
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
DEST="$ROOT/Resources/ML"
# Hugging Face revision (QA-P4). Pin it to a commit sha so the files can never change under us:
#   curl -s https://huggingface.co/api/models/apple/coreml-sam2.1-tiny | python3 -c 'import json,sys; print(json.load(sys.stdin)["sha"])'
# TODO(mac): replace "main" with that sha (40 hex chars) after checking the model.mlmodel hashes still match.
REVISION="${SAM_REVISION:-main}"
BASE_URL="https://huggingface.co/apple/coreml-sam2.1-tiny/resolve/$REVISION"

PACKAGES="SAM2_1TinyImageEncoderFLOAT16 SAM2_1TinyPromptEncoderFLOAT16 SAM2_1TinyMaskDecoderFLOAT16"
FILES="Manifest.json Data/com.apple.CoreML/model.mlmodel Data/com.apple.CoreML/weights/weight.bin"
SPEC_FILE="Data/com.apple.CoreML/model.mlmodel"

expected_sha() {
  case "$1" in
    SAM2_1TinyImageEncoderFLOAT16) echo "6cbc50301ee3ff4a9366083f9647e1f06762759542d8dd0fac394ebc3682cce7" ;;
    SAM2_1TinyPromptEncoderFLOAT16) echo "3a83c167d8bd63e80f86349a78c2ab0527ce97eca1f848a4ce57fe5351241fa3" ;;
    SAM2_1TinyMaskDecoderFLOAT16) echo "4601f302d4c6936e15de3a22089c2afe1fa009ef703f82147ff829b4be677577" ;;
    *) echo "unknown package: $1" >&2; exit 1 ;;
  esac
}

# sha256 of weights/weight.bin per package; empty = not pinned yet (only a warning, QA-P4).
# TODO(mac): after the first successful download, paste the printed values here.
expected_weight_sha() {
  case "$1" in
    SAM2_1TinyImageEncoderFLOAT16) echo "" ;;
    SAM2_1TinyPromptEncoderFLOAT16) echo "" ;;
    SAM2_1TinyMaskDecoderFLOAT16) echo "" ;;
    *) echo "unknown package: $1" >&2; exit 1 ;;
  esac
}
WEIGHT_FILE="Data/com.apple.CoreML/weights/weight.bin"

sha256_of() {
  if command -v shasum >/dev/null 2>&1; then
    shasum -a 256 "$1" | awk '{print $1}'
  elif command -v sha256sum >/dev/null 2>&1; then
    sha256sum "$1" | awk '{print $1}'
  else
    echo "shasum / sha256sum not found" >&2
    exit 1
  fi
}

# weight.bin matches its pinned hash; without a pinned hash: warn (prints the value to pin) and pass.
weight_ok() {
  local dir="$1" pkg="$2" expected actual
  expected="$(expected_weight_sha "$pkg")"
  actual="$(sha256_of "$dir/$WEIGHT_FILE")"
  if [ -z "$expected" ]; then
    echo "warning: no pinned sha256 for $pkg weight.bin (computed: $actual) - pin it in tools/fetch_models.sh" >&2
    return 0
  fi
  [ "$actual" = "$expected" ]
}

# Package complete (all files, non-empty) and its model.mlmodel (+ pinned weight.bin) match the expected hashes.
is_complete() {
  local dir="$1" pkg="$2" f
  for f in $FILES; do
    [ -s "$dir/$f" ] || return 1
  done
  [ "$(sha256_of "$dir/$SPEC_FILE")" = "$(expected_sha "$pkg")" ] || return 1
  weight_ok "$dir" "$pkg"
}

command -v curl >/dev/null 2>&1 || { echo "curl not found" >&2; exit 1; }
mkdir -p "$DEST"

for pkg in $PACKAGES; do
  target="$DEST/$pkg.mlpackage"
  if is_complete "$target" "$pkg"; then
    echo "ok (already there): $pkg.mlpackage"
    continue
  fi

  echo "downloading: $pkg.mlpackage"
  tmp="$DEST/.download-$pkg"
  rm -rf "$tmp"
  mkdir -p "$tmp"
  for f in $FILES; do
    mkdir -p "$tmp/$(dirname "$f")"
    curl -fL --retry 3 --retry-delay 2 --progress-bar -o "$tmp/$f" "$BASE_URL/$pkg.mlpackage/$f"
  done

  actual="$(sha256_of "$tmp/$SPEC_FILE")"
  expected="$(expected_sha "$pkg")"
  if [ "$actual" != "$expected" ]; then
    echo "sha256 mismatch for $pkg ($SPEC_FILE): got $actual, expected $expected" >&2
    rm -rf "$tmp"
    exit 1
  fi
  if ! weight_ok "$tmp" "$pkg"; then
    echo "sha256 mismatch for $pkg ($WEIGHT_FILE): got $(sha256_of "$tmp/$WEIGHT_FILE"), expected $(expected_weight_sha "$pkg")" >&2
    rm -rf "$tmp"
    exit 1
  fi

  rm -rf "$target"
  mv "$tmp" "$target"
  echo "ok: $pkg.mlpackage"
done

echo
echo "SAM models ready in Resources/ML (revision $REVISION). Next: xcodegen (then build in Xcode)."
