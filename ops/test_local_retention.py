import json
from pathlib import Path
import tempfile
import time
import unittest
from unittest.mock import patch
import uuid

import local_retention as core


class Policy(unittest.TestCase):
    def setUp(self):
        temp = tempfile.TemporaryDirectory()
        self.addCleanup(temp.cleanup)
        self.root = Path(temp.name).resolve()
        with patch.object(core, "process_paths", return_value=""), patch.object(core, "pull_requests", return_value="[]"):
            self.job = core.Pass(self.root, True)
        self.job.cutoff = time.time() + 60

    def reports(self, module):
        paths = []
        for n in range(5):
            folder = self.job.local / "test/reports" / module / str(uuid.uuid4())
            folder.mkdir(parents=True)
            (folder / "summary.json").write_text(json.dumps(dict(
                timestamp=f"2026-01-0{n+1}T00:00:00Z", execution_id=folder.name, success=True)))
            (folder / "report.md").touch()
            paths.append(folder)
        return paths

    @patch.object(core, "process_paths", return_value="")
    @patch.object(core, "worktrees", return_value={})
    def test_scoped_idempotent(self, *_):
        a, b = self.reports("a"), self.reports("b")
        (a[0].parent / "latest").symlink_to(a[0])
        self.job.processes = str(b[0])
        self.job.apply = False
        core.ace(self.job)
        self.assertTrue(all((p / "report.md").exists() for p in a + b))
        self.job.apply = True
        core.ace(self.job)
        count = len(self.job.events)
        core.ace(self.job)
        self.assertEqual(len(self.job.events), count)
        for group in (a, b):
            self.assertEqual([p for p in group if not (p / "report.md").exists()], [group[1]])
            self.assertTrue(all((p / "summary.json").exists() for p in group))

    def test_reservation_covers_only_final_check_and_removal(self):
        item = self.reports("active")[0] / "report.md"
        reservation = self.root / "producer.lock"

        def inspect(root):
            with core.lock(reservation):
                return ""

        with patch.object(core, "process_paths", inspect):
            self.job.expire(item, 1, reservation=reservation)
        self.assertFalse(item.exists())
        item.touch()
        self.job.cutoff = time.time() + 60
        with core.lock(reservation), self.assertRaises(BlockingIOError):
            self.job.expire(item, 1, reservation=reservation)
        self.assertTrue(item.exists())

    def test_recent_link_and_lock(self):
        item = self.reports("a")[0] / "report.md"
        self.assertFalse(core.unchanged_tree(item, time.time() - core.GRACE))
        link = item.with_suffix(".json")
        link.symlink_to(item)
        self.assertFalse(core.unchanged_tree(link, self.job.cutoff))
        with core.lock(self.root / "lock"), self.assertRaises(BlockingIOError):
            with core.lock(self.root / "lock"):
                self.fail()

    @patch.object(core, "retire")
    @patch.object(core, "worktrees")
    def test_shared_checkout(self, trees, retire):
        releases = {}
        trees.return_value = {}
        for n in range(5):
            sha = str(n) * 40
            path = self.root / ".ace-wt" / ("live-release-" + sha)
            trees.return_value[path] = {"HEAD": sha, "detached": ""}
            releases[sha] = (n + 1, {"web", "admin"} if n == 0 else {"web"})
        core.checkout_policy(self.job, "example", releases, None)
        retire.assert_called_once()
        self.assertEqual(retire.call_args.args[2]["HEAD"], "1" * 40)

    @patch.object(core.subprocess, "run")
    @patch.object(core, "run")
    def test_squash_requires_published_merge_and_exact_head(self, query, command):
        record = {"HEAD": "f" * 40, "branch": "refs/heads/topic"}
        pr = dict(headRefName="topic", headRefOid=record["HEAD"], isCrossRepository=False,
                  mergedAt="2026-01-01T00:00:00Z", mergeCommit={"oid": "a" * 40})
        query.return_value = json.dumps([pr])
        command.return_value.returncode = 0
        self.assertTrue(core.merged_at(self.root, record))
        self.assertEqual(command.call_args.args[0][-2:], ["a" * 40, "origin/main"])
        command.return_value.returncode = 1
        self.assertIsNone(core.merged_at(self.root, record))
        command.return_value.returncode = 0
        for changes in (dict(headRefOid="c" * 40), dict(isCrossRepository=True), dict(mergeCommit=None)):
            query.return_value = json.dumps([dict(pr, **changes)])
            self.assertIsNone(core.merged_at(self.root, record))

    @patch.object(core, "git")
    def test_npm_ownership(self, git):
        git.side_effect = lambda _, cmd, *args: "package-lock.json" if cmd == "ls-files" else "node_modules/"
        modules = self.root / "node_modules"
        (modules / "demo").mkdir(parents=True)
        data = json.dumps({"packages": {"node_modules/demo": {"version": "1"}}})
        (self.root / "package-lock.json").write_text(data)
        (modules / ".package-lock.json").write_text(data)
        self.assertTrue(core.npm_install(self.root))
        (modules / "notes").touch()
        self.assertFalse(core.npm_install(self.root))
        (modules / "notes").unlink()
        (self.root / "package-lock.json").write_text('{"packages": {}}')
        self.assertFalse(core.npm_install(self.root))

    @patch.object(core, "worktrees")
    @patch.object(core, "git", return_value="")
    @patch.object(core, "retire")
    def test_one_completed_development_checkout_can_retire(self, retire, git, trees):
        path = Path.home() / ".codex/worktrees/example/topic"
        trees.return_value = {path: {"branch": "refs/heads/topic", "HEAD": "f" * 40}}
        core.checkout_policy(self.job, "example", {}, None)
        retire.assert_called_once()

    def test_codex_locked_or_open(self):
        path = Path.home() / ".codex/worktrees/ace/test"
        record = {"HEAD": "f" * 40, "branch": "refs/heads/topic"}
        self.assertFalse(core.can_retire(self.job, path, record, '["topic"]', ""))
        self.assertFalse(core.can_retire(self.job, path, dict(record, locked=""), "[]", ""))


if __name__ == "__main__":
    unittest.main()
