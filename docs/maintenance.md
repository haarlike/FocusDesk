# Maintaining FocusDesk

[Contributing](../CONTRIBUTING.md) · [Architecture](architecture.md) · [Security](../SECURITY.md) · [Changelog](../CHANGELOG.md)

## Triage

Reproduce reports in a disposable library with the reported macOS version, language and appearance when possible. Record the smallest failing example and whether it worked in a previous version. Link duplicates to the issue with the clearest reproduction.

| Priority | Examples | First response |
| --- | --- | --- |
| Release blocker | Data loss, a restore that overwrites the wrong library, a crash on open | Pause distribution of the affected build. Preserve a copy of the failing fixture. Follow the [private reporting process](../SECURITY.md) for sensitive details. |
| Regression | A drop ends up in the wrong folder, a key no longer works, an attachment cannot be opened | Identify the last known good revision and add a regression test or a repeatable demo before fixing. |
| Improvement | Translation, layout, new workflow | Ask which task becomes easier. Check existing settings and shortcuts before adding a control. |

Use invented data for public reports. Remove personal file paths and unrelated system messages from logs. Never ask someone to attach their real library.

## Review a pull request

1. Read the proposed behavior, changed files and linked issue. Inspect changes to scripts, workflows, dependencies and permissions before running contributor code. Use an isolated checkout without credentials or a real library.
2. Verify the base and head revisions. Reproduce the bug on the base, then repeat on the proposed change. Check the diff again after new commits.
3. Match the change to the checks below. Record the environment and distinguish successful checks from untested cases.
4. Report actionable findings with file, affected behavior and reproduction steps. Separate blockers from optional suggestions. Recheck the final revision and its CI results before merging.
5. Link the fix to its issue and add user-visible changes to the unreleased changelog. Document any change to keyboard shortcuts, data formats or minimum system requirements.

| Change | Checks beyond the standard suite |
| --- | --- |
| Sidebar or task outline | Select, click again, edit, indent, reorder, cancel a drag and undo. Repeat with collapsed and filtered branches. |
| Tag menu | Try right-click and Control-click. Change color twice, check the selected mark, reorder and rename the tag, undo, then reopen the library. |
| Translation or appearance | Inspect narrow windows in both appearances. Verify system language selection and keep filenames and user text unchanged. |
| Data, attachments or backups | Test old data, a round trip into a fresh library, missing files, failed writes and an interrupted restore. Check the original library and safety snapshot. |
| Attachment Save As | In a demo library with multiple tasks, preview PNG and RTF with Quick Look on and off. Click inside the filename, press ⌘A and type x. Expect only x, including no leftover extension. Cancel and check that the preview and original task selection remain. Close the preview and verify ⌘A selects tasks again. |
| Build or CI | Review permissions, check a clean source build, inspect archive contents and verify the extracted app. |

## Local checks

Run in a reviewed checkout on macOS. The demo command closes the development copy from the same directory. Save your edits first.

```sh
swift format lint --strict --recursive Sources Tests
swift test
./script/build_and_run.sh --demo
```

The [macOS checks](../.github/workflows/ci.yml) workflow tests and builds a local package for pull requests and branch pushes. The [candidate workflow](../.github/workflows/release.yml) builds a universal ZIP on manual dispatch or a matching version tag. Its output is a workflow artifact. Publishing a GitHub Release is a separate action.

## Cut a candidate

- Update [VERSION](../VERSION), [CHANGELOG.md](../CHANGELOG.md) and the two README files. Use a new version for any replacement of a public build. Check screenshots and links. Regenerate media with `./script/demo_media.sh` only if the shown workflows changed.
- Start from a reviewed revision. Run `./script/release.sh --universal` for an ad hoc build with signing and notarization variables unset. See [installation](install.md) for supported signing options.
- Check the ZIP and its checksum in `dist/release/`. Unzip into a new directory. Verify both architectures, the app icon, MIT license, translation bundle and signature. Test on clean Macs where available. Document missing hardware checks and whether the build is notarized.
- Before a public release, verify the intended repository, tag, commit and release notes. Include the app archive, matching checksum, signing status and an upgrade note. Keep previous releases accessible.
- If a serious regression escapes, mark the affected build in the release notes, pause rollout and prepare a tested patch. Reproduce recovery with a copy of the data before advising a downgrade.

## 中文维护要点

先处理数据丢失、启动崩溃和恢复错误，再处理交互回归。用临时资料库复现，公开日志应去掉个人路径、任务、附件和无关系统信息。安全问题走[私密反馈渠道](../SECURITY.md)。

审查 PR 时，对比修改前后的行为，检查脚本、依赖和权限变化，记录通过的测试与未验证范围。新的提交需要重新检查。涉及存储时，要在独立资料库验证旧数据、导入导出和写入失败后的恢复。

发布前核对版本号、提交、安装包、校验值和签名状态。工作流只构建候选包，正式发布需要单独操作。发现严重回归时，暂停分发受影响版本，在数据副本上验证恢复与修复步骤。

## Product site

GitHub Pages serves the static files in `main:/docs`. Keep personal drafts and real libraries outside this directory. Update both `index.html` and `zh.html` with each release, including the ZIP and checksum URLs. Verify the English and Chinese pages with a local HTTP server. Check light and dark themes, narrow widths, all three videos and the installation link.

Run `./script/demo_media.sh` followed by `./script/site_media.sh` to regenerate the screenshot-based videos and Chinese screenshots on macOS with ffmpeg. Keep each MP4 with its English and Chinese WebVTT files. The landing page and social preview use a generated landscape. All app screenshots use example data. The 1280 × 640 social image lives at `assets/social.jpg`. Update the repository social preview separately in Settings.
