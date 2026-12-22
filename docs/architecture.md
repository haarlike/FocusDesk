# Architecture

[Contribution guide](../CONTRIBUTING.md) · [Data formats](data.md)

FocusDesk is a Swift Package Manager executable targeting macOS 14+. The package contains one application and a test target. Start with [Package.swift](../Package.swift).

| Location under Sources/FocusDesk | Responsibility |
| --- | --- |
| [App](../Sources/FocusDesk/App) | SwiftUI entry point, application lifecycle and language selection |
| [Views](../Sources/FocusDesk/Views) | Project and task outlines, selection, editors, drag targets and panels |
| [Models](../Sources/FocusDesk/Models) | Library records, project hierarchy, task ordering and tree operations |
| [Stores](../Sources/FocusDesk/Stores) | Mutations, undo, library writes, recovery, task history and workspace state |
| [Backups](../Sources/FocusDesk/Backups) | Snapshot policies, validation, restore, migration and Markdown export |
| [Translations](../Sources/FocusDesk/Translations) | JSON tables for seven languages in addition to the Simplified Chinese source |

## Tracing a change

- **Task moves.** Start with `TaskRow` and `TaskDrag`, then follow the commands into the library model. Keep insertion feedback and committed placement consistent. Check both filtered and collapsed trees. Moving a parent carries its descendants.
- **Persistence.** Follow `Store` mutations to `LibraryWriter`. Test pending writes around restore, retries and shutdown. Keep task history and workspace preferences separate from portable library data.
- **Backup and restore.** `BackupController` coordinates background work and UI status. `BackupEngine` handles the on-disk representation. Existing format versions, reference checks, attachment validation and safety snapshots must survive changes.
- **Translations.** Use `tr(...)` from `App/Localization.swift` and update all seven tables. Use indexed placeholders such as `{0}` to allow reordering. Do not translate user text, filenames, identifiers or stored enum values. Package the SwiftPM resource bundle with the application.

## Tests

[Tests/FocusDeskTests](../Tests/FocusDeskTests) covers model operations, library persistence, backup round trips, drag decisions and localization. Run `swift test` from the repository root. A model test cannot check mouse hit targets, focus, native paste handling or actual scrolling. Exercise those in a running demo with fictional data.

## Release checks

The version lives in [VERSION](../VERSION). The local release script builds in a temporary directory, bundles translations, checks the signature on an extracted copy and verifies the ZIP checksum. See [installation](install.md) for commands.

The [workflows](../.github/workflows) separate branch and pull-request checks from candidate packaging. A manual packaging run or a matching `v`-prefixed version tag builds a universal ad hoc artifact. This workflow does not create a public release. Before distribution, verify the checksum, open a fresh copy on each supported architecture, test a backup round trip with sample data and review signing status.

### Rendering and interaction checks

Run `swift test --filter WorkspaceRenderingTests` from a macOS desktop session. The test mounts the SwiftUI workspace with a temporary library, checks selection, folding, undo, sibling insertion, drag placement, attachment import and the last row of a 10,000-item fixture. It also renders eight locales at the minimum window width. The test exercises view actions directly. Verify OS-level pointer and keyboard routing separately in demo mode.

To regenerate the README images, run `./script/demo_media.sh` with ffmpeg installed. Review the snapshots in `.build/previews/` before committing. The animation uses a sequence of rendered app states with fictional data.
