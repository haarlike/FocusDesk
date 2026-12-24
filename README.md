<p align="center"><img src="docs/images/icon.png" alt="" width="100"></p>

# FocusDesk

**Pick up any project right where you left off.**

FocusDesk is a native Mac app for solo developers and freelancers. Keep a bug report, screenshots and test checklist on the same task. Come back days later, select the task and see what to try next. Everything stays on your Mac.

macOS 14+ · SwiftUI · No account required · Works offline · Eight languages

[Website & demos](https://haarlike.github.io/FocusDesk/) · **English** · [简体中文](README.zh-CN.md) · [Get started](#get-started) · [Changes](CHANGELOG.md) · [Contribute](CONTRIBUTING.md)

**[Download for Mac · v0.9.1-beta (ZIP)](https://github.com/haarlike/FocusDesk/releases/download/v0.9.1-beta/FocusDesk-0.9.1-beta-universal.zip)** · [SHA-256 file](https://github.com/haarlike/FocusDesk/releases/download/v0.9.1-beta/FocusDesk-0.9.1-beta-universal.zip.sha256) · [Release notes](https://github.com/haarlike/FocusDesk/releases/tag/v0.9.1-beta)

Apple silicon and Intel. This beta is not notarized by Apple. [Verify and install](#get-started) · [Blocked on first launch?](#if-macos-blocks-focusdesk)

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="docs/images/main-dark.png">
  <img src="docs/images/main-light.png" alt="FocusDesk with a project tree, nested tasks, completion counts and filters">
</picture>

## Work in one outline

- **See the whole project.** Select a folder to include everything beneath it. Collapse finished branches or use tags to find related work across projects.
- **Stay on the keyboard.** Edit inline with Return. Add a sibling with Shift–Return and indent with Tab. Drag a branch to move its subtasks together.
- **Keep context nearby.** Paste a screenshot, drop a file or write a Markdown note. Select a task to reveal its details. Press Space to preview its first attachment.
- **Recover earlier work.** Browse local snapshots, recover a task as a copy or move the library to another Mac with a complete ZIP.

### Watch a bug fix take shape in 24 seconds

Read the reproduction steps, add a regression test, nest the release notes, attach a Markdown file and filter by flag.

![Organizing a FocusDesk patch from bug report to release checklist](docs/images/workflow.gif)

## Get started

1. Save the [Mac ZIP](https://github.com/haarlike/FocusDesk/releases/download/v0.9.1-beta/FocusDesk-0.9.1-beta-universal.zip) and [checksum](https://github.com/haarlike/FocusDesk/releases/download/v0.9.1-beta/FocusDesk-0.9.1-beta-universal.zip.sha256) in the same folder. Open Terminal there and run `shasum -a 256 -c FocusDesk-0.9.1-beta-universal.zip.sha256`. Check for `OK`. [Verification details](docs/install.md#check-a-zip--校验安装包)
2. If upgrading, export a complete library ZIP and quit the old app first. Unzip the download, drag **FocusDesk.app** to **Applications** and open it.
3. In an empty library, choose **Add sample project**. Read the selected task’s note, then drag **Write release notes** onto the center of **Publish the patch**. Press ⌘Z to undo the move and again to remove the sample.

FocusDesk follows your Mac’s preferred languages unless you saved a choice. If none match, it uses English. Change it under **… → Language**. Existing project text stays as written.

### If macOS blocks FocusDesk

This beta is ad hoc signed and has not been notarized by Apple. If macOS says it cannot verify the developer or check FocusDesk for malicious software, proceed only if you trust the source and the checksum returned `OK`.

1. Open **Applications** and double-click **FocusDesk**. Dismiss the warning without moving the app to the Trash.
2. Open **Apple menu → System Settings → Privacy & Security**. Scroll down to **Security**.
3. Find the message about **FocusDesk**, click **Open Anyway**, then confirm **Open**. Authenticate if prompted.

If **Open Anyway** is missing, try opening FocusDesk again and return to **Privacy & Security**. On a managed Mac, contact your administrator if the option is unavailable.

**Stop if the checksum fails or macOS says the app is damaged or will harm your Mac.** Discard that copy and download it again from the release page. Keep Gatekeeper enabled. [Apple’s guide to opening apps safely](https://support.apple.com/en-us/102445).

### Build from source

FocusDesk requires macOS 14 or later. We recommend Xcode 16 or newer. Save your edits first. The script closes the development copy in the same checkout. To try the demo from a fresh checkout, run the following commands.

```sh
git clone https://github.com/haarlike/FocusDesk.git
cd FocusDesk
./script/build_and_run.sh --demo
```

[Data and recovery](docs/data.md) · [MIT license](LICENSE)

Demo mode uses a temporary library. Appearance and language preferences can carry over. For everyday use, run `./script/build_and_run.sh` to open `dist/FocusDesk.app`. Adding the example to a regular library is an undoable edit.

### Make it yours

- **Folder colors.** Right-click a project or folder and choose **Folder color**. Choose **Default** on a subfolder to follow its parent’s color again.
- **Tags.** Right-click a sidebar tag and choose **Tag color**. Each dot and name previews a color. A checkmark identifies the current choice. Drag tags to reorder them.
- **Appearance.** Settings and Language are at the bottom of the **…** menu. Press ⌘, to adjust the accent color, font size, row spacing and strikethrough for completed tasks.

### First project

1. Press **⇧⌘N**, name your project and press Return.
2. Press **⌘N** to add a task. Type a title and press Return to save.
3. With the task selected, press **⇧Return** and add another. With the second task selected, press **Tab** to nest it under the first.
4. Select the parent to attach a file. Click the disclosure arrow to fold the branch.

| Action | Shortcut |
| --- | --- |
| Switch project or tag | ⌘K |
| Find here / search all active projects | ⌘F / ⇧⌘F |
| Edit / save / cancel | Return / Return / Esc |
| Add sibling / child while selected | ⇧Return / ⇧⌘Return |
| Insert line break while editing | ⇧Return |
| Indent / outdent | Tab / ⇧Tab |
| Toggle completion / flag | ⌘Return / ⇧⌘L |
| Undo / redo | ⌘Z / ⇧⌘Z |
| Settings / Data & Backups | ⌘, / ⇧⌘, |

## Your data

The library lives in `~/Library/Application Support/FocusDesk/`. Automatic backups default to the same disk. Save edits and export a complete ZIP to a separate drive before moving Macs or testing a new beta. **Backups and exports are unencrypted.** JSON alone contains references to attachments. A full restore replaces the current library.

[Backup and privacy guide](docs/data.md) · [Reporting a security issue](SECURITY.md)

## Development

The Swift package has no third-party dependencies. Run `swift test` for the test suite and `swift build -c release` for an optimized executable. Use the packaging script to include the icon, app metadata and translations.

[Architecture](docs/architecture.md) · [Contribution guide](CONTRIBUTING.md) · [Maintainer checklist](docs/maintenance.md) · [MIT License](LICENSE)

### Roadmap

The beta prioritizes reliable outline editing, recovery and accessibility. Next areas for feedback include large libraries, keyboard navigation and translations. Please use fictional projects in screenshots and [bug reports](https://github.com/haarlike/FocusDesk/issues/new/choose).
