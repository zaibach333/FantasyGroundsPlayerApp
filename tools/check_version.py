"""Keep every version number in the source the same.

    python tools/check_version.py              list them; fail if they differ (CI, every push)
    python tools/check_version.py v0.3.0       fail unless they all equal the release tag
    python tools/check_version.py --set 0.3.0  set them all (pubspec's +build number goes up by one)

The versions: the app (app/pubspec.yaml, and appVersion in connection.dart,
which the app reports to the companion), the companion
(companion/tablelink/__init__.py), and the FGU extension (extension.xml, and
EXTENSION_VERSION in manager_tablelink.lua, which it compares with the
companion's). To release: --set, commit, then tag.
"""

from __future__ import annotations

import re
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent


# file -> (pattern whose group 1 is the version, encoding)
SOURCES: dict[str, tuple[str, str]] = {
    "app/pubspec.yaml": (r"^version:\s*([\d.]+)", "utf-8"),
    "app/lib/src/connection.dart": (r"appVersion = '([\d.]+)'", "utf-8"),
    "companion/tablelink/__init__.py": (r'__version__\s*=\s*"([\d.]+)"', "utf-8"),
    "extension/TableLink/extension.xml": (r"<version>([\d.]+)</version>", "latin-1"),
    "extension/TableLink/scripts/manager_tablelink.lua": (r'EXTENSION_VERSION = "([\d.]+)"', "latin-1"),
}


def versions() -> dict[str, str]:
    out = {}
    for rel, (pattern, enc) in SOURCES.items():
        m = re.search(pattern, (ROOT / rel).read_text(encoding=enc), re.M)
        out[rel] = m.group(1) if m else "MISSING"
    return out


def set_version(new: str) -> None:
    if not re.fullmatch(r"\d+\.\d+\.\d+", new):
        raise SystemExit(f"Not a version: {new} (want e.g. 0.3.0)")
    for rel, (pattern, enc) in SOURCES.items():
        path = ROOT / rel
        with open(path, encoding=enc, newline="") as f:   # keep its line endings
            text = f.read()
        m = re.search(pattern, text, re.M)
        if not m:
            raise SystemExit(f"No version found in {rel}")
        text = text[:m.start(1)] + new + text[m.end(1):]
        if rel == "app/pubspec.yaml":   # Android needs a higher build number for every release
            text = re.sub(r"^(version:\s*[\d.]+)\+(\d+)", lambda b: f"{b.group(1)}+{int(b.group(2)) + 1}",
                          text, count=1, flags=re.M)
        with open(path, "w", encoding=enc, newline="") as f:
            f.write(text)
        print(f"{new:10} {rel}")


def main(argv: list[str]) -> int:
    if len(argv) >= 3 and argv[1] == "--set":
        set_version(argv[2].lstrip("v"))
        return 0
    found = versions()
    if len(argv) < 2:
        for k, v in found.items():
            print(f"{v:10} {k}")
        if len(set(found.values())) > 1:
            print("::error::The versions differ. Fix with: python tools/check_version.py --set X.Y.Z")
            return 1
        return 0
    want = argv[1].lstrip("v")
    bad = {k: v for k, v in found.items() if v != want}
    for k, v in bad.items():
        print(f"::error::{k} has version {v}, but the tag is {argv[1]}")
    if bad:
        print(f"Run: python tools/check_version.py --set {want}, commit, then tag again.")
        return 1
    print(f"All versions are {want}.")
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv))
