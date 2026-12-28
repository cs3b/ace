"""Local, opt-in retention. Preview unless --apply. Standard library only."""
import argparse
import collections
import contextlib
import datetime
import fcntl
import json
import os
from pathlib import Path
import re
import shutil
import stat
import subprocess
import time
import uuid

KEEP = 3
GRACE = 3 * 3600
UUID = re.compile(r"[0-9a-f]{8}(?:-[0-9a-f]{4}){3}-[0-9a-f]{12}")
SHA = re.compile(r"[a-f0-9]{40}")
HASH = re.compile(r"[a-f0-9]{64}")


def run(root, *args):
    return subprocess.check_output(args, cwd=root, text=True, timeout=90)


def git(root, *args):
    return run(root, "git", "--no-optional-locks", *args).rstrip("\n")


def timestamp(value):
    dt = datetime.datetime.fromisoformat(value.replace("Z", "+00:00"))
    if not dt.tzinfo:
        raise ValueError("ambiguous timestamp")
    return dt.timestamp()


def physical(p):
    return p.resolve(strict=True) == p


def read(path):
    if not physical(path) or not path.is_file():
        raise ValueError(f"unsafe receipt {path}")
    return json.loads(path.read_text())


def older(rows):
    """Rank distinct completed owners before applying age or activity guards."""
    return sorted(rows, key=lambda row: (row[0], str(row[1])), reverse=True)[KEEP:]


def unchanged_tree(path, cutoff):
    if not physical(path):
        return False
    info = path.lstat()
    if info.st_mtime >= cutoff or info.st_ctime >= cutoff:
        return False
    if stat.S_ISREG(info.st_mode):
        return info.st_nlink == 1
    if not stat.S_ISDIR(info.st_mode) or path.name == ".git":
        return False
    return all(unchanged_tree(child, cutoff) for child in path.iterdir())


@contextlib.contextmanager
def lock(path):
    if not physical(path.parent):
        raise ValueError("unsafe lock parent")
    fd = os.open(path, os.O_CREAT | os.O_RDWR | os.O_NOFOLLOW, 0o600)
    try:
        if not stat.S_ISREG(os.fstat(fd).st_mode):
            raise ValueError("unsafe lock")
        fcntl.flock(fd, fcntl.LOCK_EX | fcntl.LOCK_NB)
        yield
    finally:
        os.close(fd)


def process_paths(root):
    return run(root, "lsof", "-nP", "-Fn", "-u", str(os.getuid())) + run(root, "ps", "-ax", "-o", "command=")


def pull_requests(root):
    prs = json.loads(run(root, "gh", "pr", "list", "--state", "open", "--limit", "500",
                         "--json", "number,headRefName,headRefOid,baseRefOid,title,body"))
    if not isinstance(prs, list) or len(prs) >= 500:
        raise ValueError("incomplete PR inventory")
    for pr in prs:
        if not pr["headRefName"] or not all(SHA.fullmatch(pr[k]) for k in ("headRefOid","baseRefOid")):
            raise ValueError("missing PR identity")
    return json.dumps(prs)


class Pass:
    def __init__(self, root, apply):
        self.root = root
        self.local = root / ".ace-local"
        self.apply = apply
        self.cutoff = time.time() - GRACE
        self.processes = process_paths(root)
        self.prs = pull_requests(root)
        self.events = []
        self.observed = -10.0

    def record(self, action, path):
        event = {"action": action, "path": str(path), "time": time.time()}
        self.events.append(event)
        print(json.dumps(event), flush=True)
        if self.apply:
            fd = os.open(self.local / "retention.jsonl", os.O_CREAT | os.O_APPEND | os.O_WRONLY | os.O_NOFOLLOW, 0o600)
            with os.fdopen(fd, "a") as log:
                print(json.dumps(event), file=log)

    def expire(self, path, finished, owner=None, verify=lambda: True, reservation=None):
        owner = owner or path
        if self.local not in path.parents or '..' in path.parts or not 0 < finished < self.cutoff or not path.exists():
            return
        if str(owner) in self.processes or owner.name in self.prs or not unchanged_tree(path, self.cutoff):
            return
        if not verify():
            return
        if not self.apply:
            self.record("eligible", path)
            return
        if time.monotonic() - self.observed > 1:
            self.recent_processes = process_paths(self.root)
            self.observed = time.monotonic()
        if str(owner) in self.recent_processes:
            return
        # Never hold a producer's lock while waiting for the OS process inventory.
        with lock(reservation) if reservation else contextlib.nullcontext():
            if not unchanged_tree(path, self.cutoff) or not verify():
                return
            self.record("removing", path)
            if path.is_dir():
                shutil.rmtree(path)
            else:
                path.unlink()
            self.record("removed", path)


def worktrees(root):
    records = git(root, "worktree", "list", "--porcelain", "-z").strip("\0").split("\0\0")
    result = {}
    for record in records:
        fields = dict(line.partition(" ")[::2] for line in record.split("\0"))
        path = Path(fields["worktree"])
        if "prunable" in fields:
            continue
        if not physical(path) or not SHA.fullmatch(fields["HEAD"]):
            raise ValueError("unavailable worktree")
        result[path] = fields
    return result


def submodule_safe(path, root):
    links = [line for line in git(path, "ls-files", "--stage").splitlines() if line.startswith("160000 ")]
    if not links:
        return True
    sub = path / "dataseed"
    if len(links) != 1 or not links[0].endswith("\tdataseed") or not sub.is_dir() or not physical(sub):
        return False
    if not (sub / ".git").exists():
        return not any(sub.iterdir())
    admin = Path(git(path, "rev-parse", "--absolute-git-dir"))
    return (admin.parent == root / ".git/worktrees" and
            Path(git(sub, "rev-parse", "--absolute-git-dir")) == admin / "modules/dataseed" and
            git(sub, "rev-parse", "HEAD") == links[0].split()[1] and
            not git(sub, "branch", "--show-current") and not git(sub, "stash", "list") and
            not git(sub, "status", "--porcelain", "--ignored", "-uall") and
            git(sub, "rev-list", "--count", "--all", "--reflog", "--not", "--remotes") == "0")


def quiet(path, cutoff):
    with os.scandir(path) as entries:
        for entry in entries:
            info = entry.stat(follow_symlinks=False)
            if max(info.st_mtime, info.st_ctime) >= cutoff:
                return False
            if stat.S_ISDIR(info.st_mode) and not quiet(entry.path, cutoff):
                return False
    return True


def merged_at(root, record):
    """Match the exact head, including squash merges, against published main."""
    branch = record["branch"].removeprefix("refs/heads/")
    merged = json.loads(run(root, "gh", "pr", "list", "--state", "merged",
                            "--head", branch, "--base", "main", "--limit", "20",
                            "--json", "headRefName,headRefOid,mergedAt,mergeCommit,isCrossRepository"))
    dates = []
    for pr in merged:
        commit = (pr.get("mergeCommit") or {}).get("oid", "")
        if (pr.get("isCrossRepository") is False and pr["headRefName"] == branch
                and pr["headRefOid"] == record["HEAD"] and SHA.fullmatch(commit)
                and subprocess.run(["git", "merge-base", "--is-ancestor", commit, "origin/main"],
                                   cwd=root).returncode == 0):
            dates.append(timestamp(pr["mergedAt"]))
    return max(dates, default=None)


def can_retire(job, path, record, prs, processes):
    sha = record["HEAD"]
    branch = record.get("branch", "").removeprefix("refs/heads/")
    if path == job.root or "locked" in record or "prunable" in record or branch == "main":
        return False
    if json.dumps(path.name) in prs or sha in prs or (branch and json.dumps(branch) in prs) or str(path) in processes or str(path) in prs:
        return False
    if worktrees(job.root).get(path) != record or path.stat().st_mtime >= job.cutoff:
        return False
    if git(path, "rev-parse", "--show-toplevel") != str(path) or git(path, "rev-parse", "HEAD") != sha:
        return False
    if git(path, "status", "--porcelain", "-uall") or not submodule_safe(path, job.root):
        return False
    if branch:
        date = merged_at(job.root, record)
        return date is not None and date < job.cutoff and quiet(path, job.cutoff)
    if not quiet(path, job.cutoff):
        return False
    return subprocess.run(["git", "merge-base", "--is-ancestor", sha, "origin/main"],
                          cwd=job.root).returncode == 0


# Preserve ignored data except verified npm installs.
def inventory(path, cutoff):
    raw = run(path, "git", "--no-optional-locks", "status", "--ignored", "--short", "-z", "--untracked-files=normal")
    saved = []
    for line in raw.split("\0"):
        if not line:
            continue
        name = line[3:].rstrip("/")
        if not line.startswith("!! ") or not name or Path(name).is_absolute() or ".." in Path(name).parts:
            raise ValueError("checkout changed")
        src = path / name
        if not physical(src.parent) or src.lstat().st_mtime >= cutoff:
            raise ValueError("recent or unsafe ignored path")
        if name != "node_modules" or not npm_install(path):
            saved.append(name)
    return raw, saved


def retire(job, path, record, allowed):
    if not allowed() or not can_retire(job, path, record, job.prs, job.processes):
        return
    initial, saved = inventory(path, job.cutoff)
    if not job.apply:
        job.record("eligible-worktree", path)
        return
    backup = job.local / ("retired-" + str(uuid.uuid4()))
    backup.mkdir(mode=0o700)
    if saved:
        archive = backup / "ignored.tar.gz"
        subprocess.run(["/usr/bin/tar", "-czf", archive, "--", *saved], cwd=path, check=True)
        subprocess.run(["/usr/bin/gzip", "-t", archive], check=True)
    (backup / "retention-receipt.json").write_text(json.dumps(dict(record, saved=saved)))
    if (inventory(path, job.cutoff)[0] != initial or not allowed() or
            not can_retire(job, path, record, pull_requests(job.root), process_paths(job.root))):
        job.record("deferred", path)
        return
    job.record("removing-worktree", path)
    cmd = ["mise","exec","--","bundle","exec","ace-git-worktree","remove",str(path)]
    if (path / "dataseed/.git").is_file():
        cmd.append("--force")  # Git requires this for an initialized, separately checked submodule.
    subprocess.run(cmd, cwd=job.root, check=True)
    if path.exists() or path in worktrees(job.root):
        raise ValueError("removal not confirmed")
    job.record("removed-worktree", path)


def npm_install(path):
    modules = path / "node_modules"
    if (not modules.is_dir() or not physical(modules) or
            not (modules / ".package-lock.json").is_file() or
            git(path, "ls-files", "package-lock.json", "node_modules") != "package-lock.json" or
            git(path, "check-ignore", "node_modules/") != "node_modules/"):
        return False
    locked = read(path / "package-lock.json")["packages"]
    installed = read(modules / ".package-lock.json")["packages"]
    fields = ("version", "integrity", "resolved", "link")
    if not installed or any(key not in locked or any(value.get(k) != locked[key].get(k)
                            for k in fields) for key, value in installed.items()):
        return False
    for child in modules.iterdir():
        if child.name in {".package-lock.json", ".bin", ".vite", ".vite-temp", ".mf"}:
            continue
        if child.name.startswith("@") and (child.is_symlink() or not child.is_dir()):
            return False
        for package in child.iterdir() if child.name.startswith("@") else [child]:
            entry = installed.get(str(package.relative_to(path)))
            if not entry or package.is_symlink() != bool(entry.get("link")):
                return False
            if not package.is_symlink() and not package.is_dir():
                return False
    return True


def prune_dependencies(job, path, record, idle):
    modules = path / "node_modules"
    if path.is_symlink() or not modules.is_dir() or not record.get("branch") or record["branch"] == "refs/heads/main":
        return

    def safe(processes):
        return ("locked" not in record and str(path) not in processes and idle(path, record)
                and worktrees(job.root).get(path) == record
                and git(path, "rev-parse", "--show-toplevel") == str(path)
                and git(path, "rev-parse", "HEAD") == record["HEAD"]
                and not git(path, "status", "--porcelain", "-uall")
                and npm_install(path) and quiet(path, job.cutoff)
                and str(path) not in process_paths(job.root) and idle(path, record))

    if not safe(job.processes):
        return
    if not job.apply:
        job.record("eligible-dependencies", modules)
    elif safe(process_paths(job.root)):
        job.record("removing-dependencies", modules)
        shutil.rmtree(modules)
        job.record("removed-dependencies", modules)


def checkout_policy(job, project, releases, terminal, idle=lambda path, record: True):
    groups = collections.defaultdict(list)
    codex = Path.home() / ".codex/worktrees" / project
    for path, record in worktrees(job.root).items():
        if path == job.root or "locked" in record:
            continue
        sha = record["HEAD"]
        if (path.parent in (codex, job.root / ".ace-wt") and record.get("branch")
                and sha not in job.prs and "prunable" not in record):
            if str(path) in job.processes or git(path, "status", "--porcelain", "-uall"):
                continue
            try:
                retire(job, path, record, lambda: idle(path, record))
            except (OSError, ValueError, subprocess.SubprocessError) as error:
                print("deferred", path, error)
        if path.parent == codex and path.exists():
            try:
                prune_dependencies(job, path, record, idle)
            except (OSError, ValueError, KeyError, subprocess.SubprocessError) as error:
                print("deferred dependencies", path, error)
        elif (path == job.root / ".ace-wt" / ("live-release-" + sha) and
              "detached" in record and sha in releases):
            finished, modules = releases[sha]
            for module in modules:
                groups[("live", module)].append((finished, path, record))
    protected = {row[1] for rows in groups.values() for row in rows
                 if row not in older(rows)}
    seen = set()
    for group, rows in groups.items():
        for finished, path, record in older(rows):
            if path in protected or path in seen or finished >= job.cutoff:
                continue
            seen.add(path)
            if str(path) in job.prs:
                continue
            try:
                retire(job, path, record, lambda: idle(path, record) and (
                    terminal(job.root, record["HEAD"]) == releases[record["HEAD"]]))
            except (OSError, ValueError, subprocess.SubprocessError) as error:
                print("deferred", path, error)


def ace(job):
    # The test runner keeps one latest link per package. Never follow it.
    for module in (job.local / "test/reports").glob("*"):
        rows = []
        for folder in module.glob("*"):
            if not UUID.fullmatch(folder.name) or not (folder / "summary.json").is_file():
                continue
            data = read(folder / "summary.json")
            if data.get("execution_id") == folder.name and isinstance(data.get("success"), bool):
                rows.append((timestamp(data["timestamp"]), folder))
        for finished, folder in older(rows):
            if (module / "latest").resolve() == folder:
                continue
            # Keep raw diagnostics, summary and completion records.
            for name in ("report.json", "report.md"):
                job.expire(folder / name, finished, folder,
                           lambda: (module / "latest").resolve() != folder)

    suites = collections.defaultdict(list)
    for reports in (job.local / "test-e2e").glob("*-reports"):
        markers = list(reports.glob(".host-pipeline-*.json"))
        if len(markers) != 1 or markers[0].name not in {".host-pipeline-complete.json", ".host-pipeline-failed.json"}:
            continue
        data = read(markers[0])
        sandbox = reports.with_name(reports.name.removesuffix("-reports"))
        if sandbox.is_dir() and physical(sandbox) and data.get("scenario"):
            suites[data["scenario"]].append((timestamp(data["completed_at"]), sandbox))
    for rows in suites.values():
        for finished, sandbox in older(rows):
            for case in (sandbox / "results/tc").glob("*"):
                receipt = case / "install-receipt.json"
                if not receipt.is_file() or read(receipt).get("kind") != "activated-receipt":
                    continue
                for target in [case, *case.glob("consumer/ace-*")]:
                    for name in (".bundle/ruby", "bundler-cache"):
                        job.expire(target / name, finished, sandbox)

    for package in (job.local / "test/artifacts").glob("*"):
        rows = []
        for proof in package.glob("installed-*/proof.json"):
            data = read(proof)
            if data.get("schema", "").endswith(".local-installed-proof/v1") and data.get("package"):
                rows.append((proof.stat().st_mtime, proof.parent, data))
        for finished, folder, data in older(rows):
            for name in data.get("dependencies", []):
                if re.fullmatch(r"[\w.-]+", name):
                    job.expire(folder / "packages" / (name + ".gem"), finished, folder)
            job.expire(folder / "installed-home/cache", finished, folder)
    checkout_policy(job, "ace", {}, None)


def main(handler=ace):
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("root", type=Path)
    parser.add_argument("--apply", action="store_true")
    args = parser.parse_args()
    root = args.root.resolve(strict=True)
    if (git(root, "rev-parse", "--show-toplevel") != str(root) or
            git(root, "rev-parse", "--git-common-dir") != ".git" or
            git(root, "branch", "--show-current") != "main"):
        raise ValueError("expected primary main checkout")
    local = root / ".ace-local"
    if (not physical(local) or git(root, "ls-files", ".ace-local") or
            not git(root, "check-ignore", ".ace-local/")):
        raise ValueError("unsafe local store")
    with lock(local / "retention.lock") if args.apply else contextlib.nullcontext():
        job = Pass(root, args.apply)
        handler(job)
        print("retention events:", len(job.events))


if __name__ == "__main__":
    main()
