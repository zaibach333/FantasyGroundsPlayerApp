"""Assemble a release from the CI build outputs in dist/.

    python tools/make_release.py v0.2.0 owner/repo

Expects in dist/: TableLink.ext, FGUTableLink-Companion executables,
FGUTableLink.apk and the desktop app archives. Writes:
  - FGUTableLink-Host-<version>-<os>.zip      companion + extension + guide, per GM computer type
  - FGUTableLink-Host-Web-<version>-<os>.zip  the same with the -Web companion (hosts the app for browsers)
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


def web_name(companion: str) -> str:
    """The -Web companion: the same program with the player app inside, for browsers."""
    return companion.replace("FGUTableLink-Companion", "FGUTableLink-Companion-Web", 1)


def zip_write(z: zipfile.ZipFile, name: str, data: bytes, executable: bool = False) -> None:
    info = zipfile.ZipInfo(name, (1980, 1, 1, 0, 0, 0))
    info.compress_type = zipfile.ZIP_DEFLATED
    info.create_system = 3
    info.external_attr = (0o755 if executable else 0o644) << 16
    z.writestr(info, data)


SYSTEMS = [
    ("Windows 10 / 11", "windows"),
    ("macOS, Apple silicon (M1 and newer)", "macos-arm64"),
    ("macOS, Intel", "macos-x86_64"),
    ("Linux x86-64", "linux-x86_64"),
]


def release_notes(tag: str, repo: str) -> str:
    """The download guide at the top of the release: every file is a direct
    link, grouped by who needs it, so nobody has to dig through Assets."""
    version = tag.lstrip("v")
    base = f"https://github.com/{repo}/releases/download/{tag}"

    def link(name: str, label: str | None = None) -> str:
        return f"[{label or name}]({base}/{name})"

    hosts = "\n".join(
        f"| {system} | {link(f'FGUTableLink-Host-{version}-{label}.zip', 'Download')} "
        f"| {link(f'FGUTableLink-Host-Web-{version}-{label}.zip', 'Download')} |"
        for system, label in SYSTEMS)
    return f"""## FGUTableLink {tag}

Player devices for Fantasy Grounds Unity: each player's phone, tablet, computer or web browser shows their character sheet, the combat tracker and chat, and the GM's Fantasy Grounds makes every roll.

### 🖥️ GM's computer

The computer that runs Fantasy Grounds. Download **one** zip for your system. Each has the companion, the FGU extension (`TableLink.ext`) and the setup guide.

| System | Standard | With web browser hosting |
|---|---|---|
{hosts}

**With web browser hosting** is the same companion, but it also hosts the player app, so players can join from any web browser with nothing to install. It's the way in for iPhones and iPads.

### 🎲 Players

| Device | Download |
|---|---|
| 📱 Android phone or tablet (7.0 or newer) | {link("FGUTableLink.apk")} |
| 🪟 Windows | {link("FGUTableLink-Windows.zip")}: unzip, run `FGUTableLink.exe` |
| 🍎 macOS | {link("FGUTableLink-macOS.zip")}: unzip, right-click → Open the first time |
| 🐧 Linux | {link("FGUTableLink-Linux.tar.gz")}: unpack, run `./FGUTableLink` |
| 🌐 Web browser (iPhone, iPad, Chromebook, anything) | Nothing to download: open the `http://` address the GM's companion shows (needs the **with web browser hosting** zip) |

### 🔄 Updating

- **GM:** close FGU and the companion, then unzip the new Host zip over the old one, and copy `TableLink.ext` into FGU's `extensions` folder again.
- **Players:** install the new app over the old one; pairing and settings are kept. Browsers get the new version by themselves.

### 📦 Other files

- {link("TableLink.ext")}: the FGU extension on its own (it's also in every Host zip)
- {link("SHA256SUMS.txt")}: checksums for every file; each file also has signed build provenance
- [Setup guide and troubleshooting](https://github.com/{repo}/blob/{tag}/deploy/README.md) (also in every Host zip). macOS hosts need the Accessibility permission and Linux hosts need `xdotool` for the Shift nudge.

---
"""


def main(argv: list[str]) -> int:
    tag = argv[1] if len(argv) > 1 else "dev"
    repo = argv[2] if len(argv) > 2 else ""
    version = tag.lstrip("v")
    ext = DIST / "TableLink.ext"
    guide = GUIDE.read_bytes()
    made = []
    bundles = [(f"FGUTableLink-Host-{version}-{label}.zip", src, inner) for label, src, inner in HOSTS]
    bundles += [(f"FGUTableLink-Host-Web-{version}-{label}.zip", web_name(src), web_name(inner))
                for label, src, inner in HOSTS]
    for zip_name, src, inner in bundles:
        exe = DIST / src
        if not exe.exists():
            print(f"skipping {zip_name}: {src} not built")
            continue
        out = DIST / zip_name
        with zipfile.ZipFile(out, "w") as z:
            zip_write(z, f"FGUTableLink/{inner}", exe.read_bytes(), executable=True)
            zip_write(z, "FGUTableLink/TableLink.ext", ext.read_bytes())
            zip_write(z, "FGUTableLink/README.md", guide)
        made.append(out.name)

    # Only what players and GMs download goes on the release page: the bare
    # companions are inside the Host zips.
    files = sorted(p for p in DIST.iterdir() if p.is_file() and p.name not in ("SHA256SUMS.txt", "release-notes.md")
                   and not p.name.startswith("FGUTableLink-Companion"))
    sums = [f"{hashlib.sha256(p.read_bytes()).hexdigest()}  {p.name}" for p in files]
    (DIST / "SHA256SUMS.txt").write_text("\n".join(sums) + "\n", encoding="utf-8")

    notes = release_notes(tag, repo)
    (DIST / "release-notes.md").write_text(notes, encoding="utf-8")
    print("Host bundles:", ", ".join(made) or "none")
    print("Wrote SHA256SUMS.txt and release-notes.md")
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv))
