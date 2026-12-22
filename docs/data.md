# Data, privacy and recovery

[Home](../README.md) · [中文说明](guide.zh-CN.md#数据与备份)

## Where your files go

FocusDesk runs locally without an account. The app stores tasks, attachment copies, drafts, task history and workspace state under `~/Library/Application Support/FocusDesk/`. Interface preferences also use macOS defaults. Importing a file copies it into the library. Removing a reference leaves other tasks that share that file intact.

The default backup location is `FocusDesk-Backups/` inside the library folder. Choose another parent folder in **Data & Backups** (⇧⌘,) to keep a copy on another disk. Earlier backups stay where they were. If you choose a cloud-synced folder, its provider may upload your files independently.

**Backups and exports are unencrypted.** Treat them as private documents. Full snapshots include archived projects and tasks in Trash. Emptying Trash does not remove older backups. Scrub screenshots and logs before sharing them.

## Choose a format

| Goal | Choose | Contents |
| --- | --- | --- |
| Move to another Mac | All data → ZIP | Library and associated files |
| Include history and workspace preferences | Migration option with a full ZIP | Adds task history and settings, excluding machine-specific options |
| Read tasks outside the app | Markdown folder | Relative links and attachment files |
| Process task metadata | JSON | Task records and attachment references only |
| Maintain a browsable copy | Markdown mirror | One-way output refreshed after saves |
| Recover an earlier state | Backup history | Snapshots with a shared attachment pool |

Save pending edits before backing up. A snapshot omits uncommitted drafts. To copy a complete backup history, copy the entire backup directory, including its shared `Attachments/` folder. The mirror stops overwriting if it detects external changes. It does not import edits or keep versions.

## Practice a restore

1. Export all data as ZIP and keep the original on a separate disk.
2. Launch `./script/build_and_run.sh --demo` after saving your work.
3. Open **Data & Backups → Import & Export**. Select the trusted ZIP and inspect its preview.
4. Try importing a project as a copy. Check nested tasks and open a sample attachment. A partial ZIP can be used for this.
5. For a full test, restore a full ZIP in the temporary library. Check the result before relying on the backup. **A full restore replaces the current library**, clears undo history and makes a safety snapshot before replacement. Settings from a migration package require separate confirmation.

For a single task, open **Backup history → Preview & restore** and inspect task differences. Recovering a task creates a copy with its attachments. Child tasks are separate. For accidental deletion, check Trash first. Tasks normally remain there for 30 days.
