"""Fail unless a release tag matches every version in the source.

    python tools/check_version.py v0.2.0

Checks the app (app/pubspec.yaml), the companion (companion/tablelink/__init__.py)
and the FGU extension (extension/TableLink/extension.xml).
"""

from __future__ import annotations

import re
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent


def versions() -> dict[str, str]:
    pubspec = (ROOT / "app" / "pubspec.yaml").read_text(encoding="utf-8")
    init = (ROOT / "companion" / "tablelink" / "__init__.py").read_text(encoding="utf-8")
    ext = (ROOT / "extension" / "TableLink" / "extension.xml").read_text(encoding="latin-1")
    return {
        "app/pubspec.yaml": re.search(r"^version:\s*([\d.]+)", pubspec, re.M).group(1),
        "companion/tablelink/__init__.py": re.search(r'__version__\s*=\s*"([\d.]+)"', init).group(1),
        "extension/TableLink/extension.xml": re.search(r"<version>([\d.]+)</version>", ext).group(1),
    }


def main(argv: list[str]) -> int:
    found = versions()
    if len(argv) < 2:
        for k, v in found.items():
            print(f"{v:10} {k}")
        return 0
    want = argv[1].lstrip("v")
    bad = {k: v for k, v in found.items() if v != want}
    for k, v in bad.items():
        print(f"::error::{k} has version {v}, but the tag is {argv[1]}")
    if bad:
        print("Set the same version in all three files (pubspec keeps its +build number), commit, then tag.")
        return 1
    print(f"All versions are {want}.")
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv))
