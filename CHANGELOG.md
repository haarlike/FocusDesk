# Changelog

## [0.9.1-beta](https://github.com/haarlike/FocusDesk/releases/tag/v0.9.1-beta)

- Follow macOS language preferences when no language is saved. Existing choices and project text are preserved.
- Start with a real bug-fix workflow in an empty library. The sample opens on the reproduction steps and can be undone in one step.
- Display file sizes in the selected interface language.
- Add a captioned 24-second walkthrough and direct links to the universal ZIP and checksum.

## [0.9.0-beta](https://github.com/haarlike/FocusDesk/releases/tag/v0.9.0-beta)

First public beta for macOS 14 and later.

### Interaction fixes

- Return and the confirmation button now save the edited project template name through the same action.
- Route ⌘A to the active Save As panel while keeping the preview and task selection intact. Render RTF formatting in the built-in preview.
- Review a new task’s location before saving. In a tag view, choose a different destination without losing the tag.
- Show search excerpts, missing-file warnings and deletion consequences. Rescan attachments and restore multiple tasks from Trash.
- Compare changed task fields side by side before a ZIP restore. Extraction errors identify the affected entry.

### Highlights

- Organize nested projects and tasks with keyboard shortcuts, drag previews, tags, filters and inline editing.
- Attach files by pasting or dropping them, preview images and text, and find attachments across projects.
- Export Markdown, JSON or a complete ZIP. Browse local snapshots and recover individual tasks.
- Switch between eight interface languages and customize the appearance, accent color and completed-task styling.
- Explore an example project from the welcome screen. Undo removes the added example.
- Use `⌘,` for Settings. The Data & Backups shortcut has moved to `⇧⌘,`.
- Undo outline drops and moves to Trash from a brief on-screen notice.

### Interface refinements

- Use the sidebar or ⇧⌘N to add a project. The toolbar plus adds a task. Inline prompts distinguish projects, subfolders and tags.
- Preview all nine folder and tag colors with matching labels and swatches. The current color keeps its checkmark, and highlighted rows retain contrast.
- Find Settings and Language together at the bottom of the More menu. Existing keyboard shortcuts still work.

### Before upgrading

Save pending edits and export a complete ZIP to another disk. Full restores replace the current library. Backups and exports are unencrypted. See [installation](docs/install.md) for signing and architecture information.
