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

Registered ~/.codex/worktrees/<project> and .ace-wt development checkouts
have no minimum count. Require an exact same-repository merged PR head and
its merge commit on origin/main (including squash), clean status, no lock,
no active reference and a quiet tree. Fetch origin/main to make new merges
visible. Detached releases still need terminal receipts and must fall outside
the newest three for every participating unit. Retain branches and archive
ignored data under .ace-local/retired-*/ignored.tar.gz except verified npm
installs. Check the accompanying receipt before extracting into a new directory.

Independently, clean idle Codex checkouts may lose root node_modules after
three hours even with an open PR. Require matching installed and tracked npm
lock entries, no unknown top-level packages, no tracked dependencies, and
recheck process and queue state. Local edits inside installed packages are
not detected by comparing lockfiles. Lock a worktree with git worktree lock
to preserve a custom installation. Use npm ci to recreate dependencies.
