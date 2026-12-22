# Contributing to FocusDesk

English and Chinese reports are welcome. 欢迎用中文或英文反馈问题、提交改进。

FocusDesk is a local macOS task outliner. Keep common actions fast and preserve existing libraries. For a large interface change, explain the workflow and trade-offs before investing in a rewrite.

## Reproduce first

Use macOS 14+ and Xcode 16 or later. Save your work before using the script, which closes the existing development copy.

```sh
swift test
./script/build_and_run.sh --demo
```

The demo has a temporary task library. Use invented tasks and files. Undo any preference changes you make. Do not post real backups, screenshots containing project names, signing credentials or personal paths. See [Security](SECURITY.md) for sensitive reports.

## Prepare a change

1. Read the [architecture notes](docs/architecture.md) and nearby tests. Keep the patch focused.
2. Add a regression case for a bug. Use isolated temporary directories for persistence tests.
3. Keep UI strings in the existing translation system. Include all languages, check long labels in a narrow window and verify both appearances.
4. Run `swift test` and `swift build -c release`. For packaging changes, follow [installation and signing](docs/install.md).
5. Describe what you observed and what remains untested. For visible changes, include a small screenshot or recording with fictional data.

## Manual regression checks

Choose the cases affected by your change.

- Select a task, reveal details, deselect, double-click to edit and cancel. Verify Return, Shift–Return and Tab in editing and selection modes.
- Drag a nested task above, into and below another task. Compare the preview with the final position. Try a collapsed branch, list edges, cancellation and undo.
- Reorder sidebar projects and tags, then use the context menu to add a nested folder. Confirm alignment and ordering.
- Paste a screenshot and drop a text file. Preview, remove one attachment and check other references.
- Export a sample library to ZIP, restore it in an isolated demo and open an attachment. Check that a damaged copy fails without replacing the library.
- Switch languages, reopen the app and confirm settings persist while user content stays unchanged.

## 中文简要说明

请先在临时库复现问题，保持改动集中。修改交互后用虚构数据检查明暗模式、窄窗口和键盘操作。修改存储逻辑时请补充回归测试，验证恢复失败不会覆盖原库。提交前运行测试和 Release 构建，并说明未验证的部分。不要在公开讨论中上传个人资料库、附件或敏感日志。

## What happens after you open a PR

Include the problem, the smallest reproduction and the result after your change. For a menu or layout fix, include before and after screenshots with fictional data. For a storage change, explain what happens if a write fails. Maintainers review the current revision against the [review checklist](docs/maintenance.md). If you push a follow-up, note which finding it addresses.

## 提交 PR 后

请说明原问题、最短复现步骤和修复结果。菜单或布局变更请提供使用虚构数据的前后对比图，存储变更请说明写入失败时如何保护原数据。维护者会按[审查清单](docs/maintenance.md)复核最新提交。补充提交时请注明解决了哪一条反馈。
