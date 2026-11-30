"""Finding FGU's data folder (same logic as the PixelsFGU bridge)."""

from __future__ import annotations

import sys
from pathlib import Path


def data_dir_candidates(platform: str = sys.platform, home: Path | None = None) -> list[Path]:
    """FGU's default data folders, most likely first.

    A custom folder on macOS/Linux isn't discoverable; pass --data-dir for that.
    """
    home = home or Path.home()
    if platform == "win32":
        return [home / "AppData" / "Roaming" / "SmiteWorks" / "Fantasy Grounds"]
    if platform == "darwin":
        return [home / "SmiteWorks" / "Fantasy Grounds",
                home / "Library" / "Application Support" / "SmiteWorks" / "Fantasy Grounds"]
    return [home / ".smiteworks" / "fgdata"]


def default_data_dir() -> Path | None:
    if sys.platform == "win32":
        try:
            import winreg

            with winreg.OpenKey(winreg.HKEY_CURRENT_USER, r"Software\SmiteWorks\Fantasy Grounds") as key:
                value, _ = winreg.QueryValueEx(key, "DataDir")
                return Path(value)
        except OSError:
            pass
    return next((p for p in data_dir_candidates() if p.is_dir()), None)
