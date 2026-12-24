#!/usr/bin/env python3
"""Checks Locales/*.lua against enUS.lua.

Missing translations are only reported (the addon then shows English). A changed placeholder
(%d, %s ...) or a text that the code uses but enUS.lua lacks is an error.
"""
import pathlib
import re
import sys

ROOT = pathlib.Path(__file__).resolve().parent.parent
FMT = re.compile(r"%[-0-9.]*[sdif]")


def read(path):
    return dict(re.findall(r'^L\.(\w+)\s*=\s*"((?:[^"\\]|\\.)*)"', path.read_text(encoding="utf-8"), re.M))


def main():
    base = read(ROOT / "Locales" / "enUS.lua")
    used = set(re.findall(r"\bL\.([A-Z]+)\b", (ROOT / "Core.lua").read_text(encoding="utf-8")))
    errors = 0
    if used - set(base):
        errors += 1
        print("FEHLER fehlt in enUS: " + "; ".join(sorted(used - set(base))))
    for path in sorted((ROOT / "Locales").glob("*.lua")):
        if path.name == "enUS.lua":
            continue
        loc = read(path)
        missing = [k for k in base if k not in loc]
        unknown = [k for k in loc if k not in base]
        bad = [k for k, v in loc.items() if k in base and sorted(FMT.findall(v)) != sorted(FMT.findall(base[k]))]
        print(f"{path.stem}: {len(base) - len(missing)}/{len(base)}")
        if missing:
            print("   fehlt (zeigt Englisch): " + "; ".join(missing))
        if unknown:
            print("   unbekannt: " + "; ".join(unknown))
        if bad:
            errors += 1
            print("   FEHLER Platzhalter: " + "; ".join(bad))
    sys.exit(1 if errors else 0)


if __name__ == "__main__":
    main()
