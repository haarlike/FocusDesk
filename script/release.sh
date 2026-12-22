#!/usr/bin/env bash
# Build without launching or stopping FocusDesk. Ad hoc by default.
set -euo pipefail
cd "$(dirname "$0")/.."
OUT="$PWD/dist/release"
VERSION=$(cat VERSION)
IDENTITY=${SIGNING_IDENTITY:--}
if [[ -n "${NOTARY_PROFILE:-}" && "$IDENTITY" == "-" ]]; then
  echo "Notarization requires a Developer ID Application signing identity." >&2
  exit 1
fi
case "${1:-}" in
  "") PLATFORM=$(uname -m); ARCHS=("$PLATFORM") ;;
  --universal) PLATFORM=universal; ARCHS=(arm64 x86_64) ;;
  *) echo "usage: $0 [--universal]" >&2; exit 2 ;;
esac
# Keep local checkout paths and incremental build products out of the archive.
WORK=$(mktemp -d /private/tmp/focusdesk.XXXXXXXX)
trap 'rm -rf "$WORK"' EXIT
cp -R Sources Tests script VERSION LICENSE Package.swift "$WORK/"
cd "$WORK"
APP="$WORK/FocusDesk.app"
BINS=()
for arch in "${ARCHS[@]}"; do
  args=(-c release --arch "$arch")
  swift build "${args[@]}"
  bin=$(swift build "${args[@]}" --show-bin-path)
  # SwiftPM may reuse the same output path for each architecture.
  cp "$bin/FocusDesk" "$WORK/FocusDesk-$arch"
  BINS+=("$WORK/FocusDesk-$arch")
done
if [[ "$PLATFORM" == universal ]]; then
  lipo -create "${BINS[@]}" -output "$WORK/FocusDesk"
else
  cp "${BINS[0]}" "$WORK/FocusDesk"
fi
for arch in "${ARCHS[@]}"; do
  lipo "$WORK/FocusDesk" -verify_arch "$arch"
done
bash script/assemble.sh "$WORK/FocusDesk" "$bin/FocusDesk_FocusDesk.bundle" "$APP" "$IDENTITY"
for file in Sources/FocusDesk/Translations/*.json; do
  cmp "$file" "$APP/Contents/Resources/FocusDesk_FocusDesk.bundle/Contents/Resources/Translations/${file##*/}"
done
if [[ -n "${NOTARY_PROFILE:-}" ]]; then
  ditto -c -k --keepParent "$APP" submission.zip
  xcrun notarytool submit submission.zip --keychain-profile "$NOTARY_PROFILE" --wait
  xcrun stapler staple "$APP"
  xcrun stapler validate "$APP"
fi
ZIP="FocusDesk-$VERSION-$PLATFORM.zip"
ditto -c -k --keepParent "$APP" "$ZIP"
ditto -x -k "$ZIP" extracted
codesign --verify --strict --all-architectures extracted/FocusDesk.app
shasum -a 256 "$ZIP" > "$ZIP.sha256"
mkdir -p "$OUT"
mv "$ZIP" "$ZIP.sha256" "$OUT/"
cd "$OUT"
shasum -a 256 -c "$ZIP.sha256"
echo "$OUT/$ZIP"
