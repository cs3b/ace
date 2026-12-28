"""Install a pinned copy as a per-user hourly macOS job."""
import argparse
import os
from pathlib import Path
import plistlib
import shutil
import subprocess
import sys
import tempfile


def install():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("root", type=Path)
    parser.add_argument("--playago-adapter", type=Path)
    args = parser.parse_args()
    root = args.root.resolve(strict=True)
    adapter = args.playago_adapter
    project = "playago.travel" if adapter else "ace"
    if root.name != project or not (root / ".git").is_dir():
        parser.error("Expected the project primary checkout")
    label = "local.ace.retention." + project
    domain = "gui/" + str(os.getuid())
    base = Path.home() / ".local/share/ace-retention" / project
    base.mkdir(parents=True, mode=0o700, exist_ok=True)
    target = Path(tempfile.mkdtemp(dir=base))
    shutil.copyfile(Path(__file__).with_name("local_retention.py"), target / "local_retention.py")
    if adapter:
        for name in ("playago_retention.py", "fingerprint.mjs"):
            shutil.copyfile(adapter / name, target / name)
    script = target / ("playago_retention.py" if adapter else "local_retention.py")
    paths = [str(Path(sys.executable).parent), "/opt/homebrew/bin", "/usr/local/bin",
             "/usr/bin", "/bin", "/usr/sbin", "/sbin"]
    if adapter:
        node = subprocess.check_output(["mise", "which", "node"], cwd=root, text=True).strip()
        paths.insert(0, str(Path(node).parent))
    plist = Path.home() / "Library/LaunchAgents" / (label + ".plist")
    plist.parent.mkdir(exist_ok=True)
    spec = dict(Label=label, StartInterval=3600, WorkingDirectory=str(root),
                ProgramArguments=[sys.executable, "-B", "-E", "-s", str(script), str(root), "--apply"],
                EnvironmentVariables={"PATH": os.pathsep.join(paths)},
                StandardOutPath=str(base / "events.log"), StandardErrorPath=str(base / "errors.log"))
    if subprocess.run(["launchctl", "print", domain + "/" + label],
                      stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL).returncode == 0:
        subprocess.run(["launchctl", "bootout", domain + "/" + label], check=True)
    with tempfile.NamedTemporaryFile(dir=plist.parent, delete=False) as tmp:
        plistlib.dump(spec, tmp)
    os.replace(tmp.name, plist)
    subprocess.run(["launchctl", "bootstrap", domain, plist], check=True)
    print(label, script)


if __name__ == "__main__":
    install()
