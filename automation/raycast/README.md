# Weekly Raycast backup

Run `./install` on the Mac that owns the backup. This is opt-in. It needs
Raycast with a saved export password, Swift, jq and GitHub CLI signed in to
github.com with write access to the private nathanrawle/pportables repository.
Keep the password separately for recovery.

Allow `~/Library/Application Support/Portables/Raycast/ExportRaycast` in
System Settings → Privacy & Security → Device Control and Data Access. Recheck after rebuilding.

Before scheduling a backup, open the export command once from Terminal with
`open raycast://extensions/raycast/raycast/export-settings-data`. Raycast
may ask to confirm the external request. Unattended operation requires
**Always Run Command** for this command. This also lets other apps open the
export screen via the same link. Leave App Management disabled.

The export picker must remember the private destination. Use ⇧⌘G in the
picker to visit `~/Library/Application Support/Portables/Raycast/staging`
in list view, then cancel. If you export manually elsewhere, repeat this step.
The helper checks for a newly created, uniquely named empty folder inside
staging before clicking Export. A different destination stops the job.
It never types or issues keyboard shortcuts.

The agent checks every five minutes. After seven days it waits for two idle
minutes on an unlocked desktop. Raycast must be running. Its window and folder
picker may appear briefly. UI changes can break this workflow.

The GitHub Contents API updates only `raycast.rayconfig` on private main.
The full encrypted export can contain clipboard history, notes and chats.
Git retains previous versions. Pull before using the local copy. Restore via
Raycast’s Import Settings & Data command.

The installation folder contains `error.log`, the `last-success` timestamp
and any pending upload. Failed uploads retry without a fresh export. Inspect
any incomplete files in staging and move them aside before retrying.
From the repository root, run `tests/run tests/raycast_backup_test.bash` for offline checks.

To disable, run

```bash
launchctl bootout "gui/$(id -u)/net.nathanrawle.raycast-backup"
rm ~/Library/LaunchAgents/net.nathanrawle.raycast-backup.plist
```
