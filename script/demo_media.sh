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
  # One captioned frame every three seconds, including the final frame.
  index=0
  frame() {
    index=$((index + 1))
    ffmpeg -v error -y -i "$1.png" -vf \
      "scale=960:-1:flags=lanczos,pad=iw:ih+64:0:64:color=0x211d32,drawtext=fontfile=/System/Library/Fonts/Helvetica.ttc:text='0$index / 08':fontsize=17:fontcolor=0xd2b1ff:x=24:y=25,drawtext=fontfile=/System/Library/Fonts/Helvetica.ttc:text='$2':fontsize=22:fontcolor=white:x=116:y=22" \
      -frames:v 1 "step-$index.png"
  }
  frame list 'Pick up a bug fix and see what is left to ship.'
  frame main-light 'Select the flagged task to read the reproduction steps.'
  frame editor 'Press Shift + Return to add a task after the branch.'
  frame drag 'Drag release notes onto the patch task. Look for the drop guide.'
  frame dropped 'Release to make the notes a subtask.'
  frame attached 'Outdent with Shift + Tab and drop a Markdown file on the task.'
  frame fold 'Collapse the bug fix to hide its checklist.'
  frame flags 'Filter by Flagged to focus on the next two actions.'
  ffmpeg -v error -y -framerate 1/3 -start_number 1 -i step-%d.png -frames:v 8 -filter_complex \
    'split[a][b];[a]palettegen[p];[b][p]paletteuse=dither=bayer:bayer_scale=4' \
    -fps_mode vfr -loop 0 -final_delay 300 workflow.gif

)
cp "$FOCUSDESK_RENDER/workflow.gif" docs/images/
