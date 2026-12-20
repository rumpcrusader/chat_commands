#!/usr/bin/env python3
"""Print the exact runtime files a Chat Commands release pack must contain.

The list is the repository's tracked and untracked-but-not-ignored files, filtered to the
runtime tree. The packer requires the packed files to equal this list plus mod.built.json, so
tests, tools, CI, docs and build output can never drift into a release.

Usage: scripts/build_manifest.py [ROOT]
"""
import json
import pathlib
import subprocess
import sys

sys.dont_write_bytecode = True

ALLOWED_SUFFIXES = {".gd", ".json", ".txt"}
CRITICAL = ["mod.json", "changelog.txt"]
SKIP_PREFIXES = (".git/", ".github/", ".opencode/", "dist/", "docs/", "scripts/", "tests/", "tools/")
SKIP_NAMES = {
    "README.md", "AGENTS.md", "WORKFLOW.md", "build.sh", "lab.sh",
    ".pckignore", ".gitignore", ".gdlintrc", "last-run.log",
}


def fail(why):
    raise SystemExit("BUILD_MANIFEST_FAIL " + why)


def runtime_source(path):
    if any(part.startswith(".") for part in path.split("/")):
        return False
    if path in SKIP_NAMES or path.startswith(SKIP_PREFIXES):
        return False
    return pathlib.PurePosixPath(path).suffix in ALLOWED_SUFFIXES


def main():
    root = pathlib.Path(sys.argv[1] if len(sys.argv) > 1 else pathlib.Path.cwd())
    try:
        raw = subprocess.check_output(
            ["git", "-C", str(root), "ls-files", "-z", "--cached", "--others", "--exclude-standard"],
            stderr=subprocess.PIPE,
        )
    except (OSError, subprocess.CalledProcessError) as error:
        if isinstance(error, subprocess.CalledProcessError):
            fail("git ls-files failed: " + error.stderr.decode("utf-8", "replace").strip())
        fail("git ls-files failed: " + str(error))
    files = {str(pathlib.PurePosixPath(p)) for p in raw.decode("utf-8", "replace").split("\0") if p}

    for path in CRITICAL:
        if path not in files:
            fail("critical runtime file is missing or ignored: " + path)

    mod = json.loads((root / "mod.json").read_text(encoding="utf-8"))
    mod_id = str(mod.get("id", ""))
    entry = str(mod.get("entry", ""))
    prefix = "res://mods/%s/" % mod_id
    if not mod_id or not entry.startswith(prefix):
        fail("mod.json entry is not under " + prefix)
    entry_rel = entry[len(prefix):]
    if entry_rel not in files:
        fail("entry script is missing or ignored: " + entry_rel)
    if not runtime_source(entry_rel):
        fail("entry script is not a runtime file: " + entry_rel)

    expected = sorted(path for path in files if runtime_source(path))
    if not expected:
        fail("the runtime file list is empty")
    print("\n".join(expected))


if __name__ == "__main__":
    main()
