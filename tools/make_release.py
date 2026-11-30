"""Assemble a release from the CI build outputs in dist/.

    python tools/make_release.py v0.2.0 owner/repo

Expects in dist/: TableLink.ext, FGUTableLink-Companion executables,
FGUTableLink.apk and the desktop app archives. Writes:
  - FGUTableLink-Host-<version>-<os>.zip   companion + extension + guide, per GM computer type
  - SHA256SUMS.txt
  - release-notes.md
"""

from __future__ import annotations

import hashlib
import sys
import zipfile
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
DIST = ROOT / "dist"
GUIDE = ROOT / "deploy" / "README.md"

HOSTS = [
    # (label, companion file in dist, name inside the zip)
    ("windows", "FGUTableLink-Companion.exe", "FGUTableLink-Companion.exe"),
    ("macos-arm64", "FGUTableLink-Companion-macos-arm64", "FGUTableLink-Companion"),
    ("macos-x86_64", "FGUTableLink-Companion-macos-x86_64", "FGUTableLink-Companion"),
    ("linux-x86_64", "FGUTableLink-Companion-linux-x86_64", "FGUTableLink-Companion"),
]


def zip_write(z: zipfile.ZipFile, name: str, data: bytes, executable: bool = False) -> None:
    info = zipfile.ZipInfo(name, (1980, 1, 1, 0, 0, 0))
    info.compress_type = zipfile.ZIP_DEFLATED
    info.create_system = 3
    info.external_attr = (0o755 if executable else 0o644) << 16
    z.writestr(info, data)


def main(argv: list[str]) -> int:
    tag = argv[1] if len(argv) > 1 else "dev"
    repo = argv[2] if len(argv) > 2 else ""
    version = tag.lstrip("v")
    ext = DIST / "TableLink.ext"
    guide = GUIDE.read_bytes()
    made = []
    for label, src, inner in HOSTS:
        exe = DIST / src
        if not exe.exists():
            print(f"skipping host bundle for {label}: {src} not built")
            continue
        out = DIST / f"FGUTableLink-Host-{version}-{label}.zip"
        with zipfile.ZipFile(out, "w") as z:
            zip_write(z, f"FGUTableLink/{inner}", exe.read_bytes(), executable=True)
            zip_write(z, "FGUTableLink/TableLink.ext", ext.read_bytes())
            zip_write(z, "FGUTableLink/README.md", guide)
        made.append(out.name)

    files = sorted(p for p in DIST.iterdir() if p.is_file() and p.name not in ("SHA256SUMS.txt", "release-notes.md"))
    sums = [f"{hashlib.sha256(p.read_bytes()).hexdigest()}  {p.name}" for p in files]
    (DIST / "SHA256SUMS.txt").write_text("\n".join(sums) + "\n", encoding="utf-8")

    notes = f"""## FGUTableLink {tag}

Player devices for Fantasy Grounds Unity: each player's phone, tablet or computer shows their character sheet, the combat tracker and chat, and the GM's Fantasy Grounds makes every roll.

### GM's computer (runs Fantasy Grounds)

Download the bundle for your system. It has the companion, the FGU extension and the setup guide:

| System | Download |
|---|---|
| Windows 10/11 | `FGUTableLink-Host-{version}-windows.zip` |
| macOS, Apple silicon | `FGUTableLink-Host-{version}-macos-arm64.zip` |
| macOS, Intel | `FGUTableLink-Host-{version}-macos-x86_64.zip` |
| Linux x86-64 | `FGUTableLink-Host-{version}-linux-x86_64.zip` |

### Players

| Device | Download |
|---|---|
| Android 7.0 or newer | `FGUTableLink.apk` |
| Windows | `FGUTableLink-Windows.zip` (unzip, run `FGUTableLink.exe`) |
| macOS | `FGUTableLink-macOS.zip` |
| Linux | `FGUTableLink-Linux.tar.gz` |

See the [README](https://github.com/{repo}#readme) for setup, including the macOS Accessibility permission and Linux `xdotool` for the Shift nudge. `SHA256SUMS.txt` lists checksums for every file.
"""
    (DIST / "release-notes.md").write_text(notes, encoding="utf-8")
    print("Host bundles:", ", ".join(made) or "none")
    print("Wrote SHA256SUMS.txt and release-notes.md")
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv))
