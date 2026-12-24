#!/usr/bin/env bash
# Run after demo_media.sh. Only use the private SwiftUI host's synthetic scenes.
set -euo pipefail
cd "$(dirname "$0")/.."
out="$PWD/docs/assets"
cd .build/previews
cp cn.png cn-dark.png "$out/"
ffmpeg -nostdin -v error -y -i files.png -i markdown.png -filter_complex \
  "[0]scale=1500:1006,drawbox=color=black@0.32:t=fill[bg];[1]scale=1020:750[fg];[bg][fg]overlay=(W-w)/2:(H-h)/2" -frames:v 1 modal.png
clip() {
  local name=$1 index=0 scene en zh start end
  printf 'WEBVTT\n' > "$out/$name.en.vtt"
  printf 'WEBVTT\n' > "$out/$name.zh.vtt"
  while IFS='|' read -r scene en zh; do
    printf -v start '00:00:%02d.000' "$((index*3))"
    printf -v end '00:00:%02d.000' "$((index*3+3))"
    printf '\n%s --> %s\n%s\n' "$start" "$end" "$en" >> "$out/$name.en.vtt"
    printf '\n%s --> %s\n%s\n' "$start" "$end" "$zh" >> "$out/$name.zh.vtt"
    ffmpeg -nostdin -v error -y -i "$scene.png" -vf 'scale=1400:938:flags=lanczos,pad=1400:1050:0:0:color=0x19172a' -frames:v 1 "$name-$index.png"
    index=$((index+1))
  done
  ffmpeg -nostdin -v error -y -framerate 1/3 -i "$name-%d.png" -vf 'fps=24,format=yuv420p' -t 15 \
    -c:v libx264 -preset fast -crf 16 -movflags +faststart -an "$out/$name.mp4"
}
clip projects <<'STEPS'
studio|Start in the studio website project.|从工作室网站项目开始。
patch|Switch to the FocusDesk patch.|切换到 FocusDesk 修复版。
expanded|Expand Preview to see the test checklist.|展开预览目录，查看测试清单。
folder|Select the folder to focus on one issue.|选中目录，专注处理一个问题。
resumed|Return to the project and read the steps.|回到项目，查看任务里的复现步骤。
STEPS
clip subtasks <<'STEPS'
main-light|Select a task with a checklist.|选择一个带有检查清单的任务。
editor|Shift + Return adds a sibling after the branch.|按 ⇧回车在整组任务后新增同级任务。
drag|Drag the release notes onto the patch task.|把版本说明拖到发布任务中央。
dropped|Release to nest the notes under the patch.|松开鼠标，版本说明成为子任务。
notes|Shift + Tab moves the notes back up.|按 ⇧Tab 让版本说明回到上一级。
STEPS
clip attachments <<'STEPS'
notes|Select the release notes task.|选中撰写版本说明的任务。
attached|Drop a Markdown file on the task.|把 Markdown 文件拖入任务。
files|Paste a screenshot with Command + V.|按 ⌘V 粘贴截图。
modal|Open the Markdown file to review the fix.|打开 Markdown 文件，查看修复说明。
files|Close the preview to return to your files.|关闭预览，回到附件列表。
STEPS
