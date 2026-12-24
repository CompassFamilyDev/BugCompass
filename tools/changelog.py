#!/usr/bin/env python3
"""Writes the changelog of a release from the commit messages since the last tag.

    python tools/changelog.py 1.0.1

Write commit messages as "English || Deutsch". GitHub's default texts
("Add files via upload", "Update X.lua", ...) are skipped.
- CHANGELOG.md      full history (newest on top)
- RELEASE_NOTES.md  only this release - this is what CurseForge shows
Run it before the release commit.
"""
import datetime
import os
import re
import subprocess
import sys

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
FALLBACK = "- Small improvements and fixes / Kleine Verbesserungen und Fehlerbehebungen"

# GitHub's default commit texts and the workflows' own commits are not changelog lines
SKIP = re.compile(
    r"^(Add files via upload|Update \S+|Create \S+|Delete \S+|Rename .*|Merge .*|Revert .*|"
    r"Initial commit|Release .*|v?\d+(\.\d+)+( .*)?)$",
    re.I,
)


def read(name, default=""):
    p = os.path.join(ROOT, name)
    return open(p, encoding="utf-8").read() if os.path.exists(p) else default


def write(name, text):
    with open(os.path.join(ROOT, name), "w", encoding="utf-8", newline="\n") as f:
        f.write(text)


def git(*args):
    return subprocess.run(["git", *args], cwd=ROOT, capture_output=True, text=True).stdout.strip()


def commit_notes():
    """Commit messages since the last tag -> changelog lines."""
    last = git("describe", "--tags", "--abbrev=0")
    lines, seen = [], set()
    for msg in git("log", "--reverse", "--no-merges", "--format=%s", f"{last}..HEAD" if last else "HEAD").splitlines():
        msg = msg.strip()
        if not msg or SKIP.match(msg) or msg.lower() in seen:
            continue
        seen.add(msg.lower())
        en, _, de = msg.partition("||")
        en, de = en.strip(), de.strip()
        lines.append(f"- {en} / {de}" if de else f"- {en}")
    return "\n".join(lines)


def main():
    version = "v" + sys.argv[1].lstrip("v")
    notes = commit_notes()
    notes = notes or FALLBACK
    section = f"## {version} ({datetime.date.today().isoformat()})\n\n{notes}\n"

    old = read("CHANGELOG.md", "# BugCompass - Changelog\n").replace("\r\n", "\n")
    head, _, rest = old.partition("\n")
    write("CHANGELOG.md", head + "\n\n" + section + ("\n" + rest.lstrip("\n") if rest.strip() else ""))
    write("RELEASE_NOTES.md", f"# BugCompass {version}\n\n{notes}\n")
    print(section)


if __name__ == "__main__":
    main()
