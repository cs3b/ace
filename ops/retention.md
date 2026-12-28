# Local retention on macOS

Use Python 3.11+, Git, authenticated gh, mise, lsof and the project's bundled ACE.
From the ACE primary checkout run these commands to preview, test and install.

```sh
python3 ops/local_retention.py "$PWD"
python3 -B ops/test_local_retention.py
python3 ops/install_retention.py "$PWD"
```

The installer copies the reviewed worker under ~/.local/share/ace-retention/ace
and loads ~/Library/LaunchAgents/local.ace.retention.ace.plist every 3600 seconds
during the user session. Reinstall after changes. To stop it, run
`launchctl bootout gui/$(id -u)/local.ace.retention.ace` and remove that plist.
The Playago adapter uses the same installer with --playago-adapter and its own label.
Each install is independent. See events.log and errors.log beside the installed
version directories and .ace-local/retention.jsonl in the primary checkout.

Only --apply removes files. Three completed runs per package or scenario survive,
plus anything under three hours old, in use or protected by latest. Keep raw logs,
summaries and proof receipts. Retire only generated reports, receipted gem packages
and recognized dependency caches. Unknown layouts stay. Missing PR or process
inventory stops the run. The primary checkout must be on main.

Registered ~/.codex/worktrees/<project> and .ace-wt branch checkouts have separate
project-wide limits because they span modules. Require an exact merged PR head,
ancestry on origin/main, clean status, no lock, no active reference and a quiet tree.
Detached releases require a terminal receipt and must fall outside the newest three
for every participating unit. Preserve ignored files outside known generated outputs
under .ace-local/retired-* before invoking ACE removal. Never delete branches.
Unknown or unregistered worktrees are outside this policy.
