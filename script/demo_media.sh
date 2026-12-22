#!/usr/bin/env bash
# Render synthetic data in a private SwiftUI host. Never capture a user's screen.
set -euo pipefail
cd "$(dirname "$0")/.."
command -v ffmpeg >/dev/null || { echo "Install ffmpeg to encode the demo GIF." >&2; exit 1; }
export FOCUSDESK_RENDER="$PWD/.build/previews"
mkdir -p .build/FocusDesk.iconset "$FOCUSDESK_RENDER" docs/images
swift test --filter WorkspaceRenderingTests
swift script/Icon.swift
cp .build/FocusDesk.iconset/icon_256x256.png docs/images/icon.png
cp "$FOCUSDESK_RENDER"/main-{light,dark}.png docs/images/
(
  cd "$FOCUSDESK_RENDER"
  for name in list main-light editor list drag dropped attached fold flags list; do
    printf "file '%s.png'\nduration 1.6\n" "$name"
  done > frames.txt
  ffmpeg -v error -y -f concat -i frames.txt -filter_complex \
    'scale=960:-1:flags=lanczos,split[a][b];[a]palettegen[p];[b][p]paletteuse=dither=bayer:bayer_scale=4' \
    -fps_mode vfr -loop 0 workflow.gif
)
cp "$FOCUSDESK_RENDER/workflow.gif" docs/images/
