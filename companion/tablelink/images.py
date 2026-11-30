"""Finding portrait and token images in FGU's data folder for devices.

FGU token values look like:
    portrait_id-00001_token              a character portrait: campaigns/<campaign>/portraits/id-00001
    tokens/Goblin.png                    a file under the data folder (or the campaign folder)
    tokens/G.png@DD MM Monster Manual    a file inside a module (.mod is a zip); found by module name

Modules in FGU's encrypted vault can't be read; those tokens just show no image.
"""

from __future__ import annotations

import logging
import re
import zipfile
from pathlib import Path

log = logging.getLogger("tablelink")

PORTRAIT_RE = re.compile(r"^portrait_(id-\d+)_token$")
MAX_IMAGE_BYTES = 6 * 1024 * 1024
MIME = {
    b"\x89PNG": "image/png",
    b"\xff\xd8\xff": "image/jpeg",
    b"GIF8": "image/gif",
    b"RIFF": "image/webp",
}


def sniff_mime(data: bytes) -> str | None:
    for magic, mime in MIME.items():
        if data.startswith(magic):
            if mime == "image/webp" and data[8:12] != b"WEBP":
                continue
            return mime
    return None


def _safe_rel(path: str) -> str | None:
    path = path.replace("\\", "/").lstrip("/")
    if not path or ".." in path.split("/") or ":" in path:
        return None
    return path


class ImageResolver:
    def __init__(self, data_dir: Path):
        self.data_dir = Path(data_dir)
        self.campaign: str = ""
        self._module_index: dict[str, Path] | None = None
        self._cache: dict[str, tuple[bytes, str] | None] = {}

    @property
    def campaign_dir(self) -> Path | None:
        if not self.campaign:
            return None
        d = self.data_dir / "campaigns" / self.campaign
        return d if d.is_dir() else None

    def set_campaign(self, name: str) -> None:
        name = (name or "").strip()
        if name and name != self.campaign and _safe_rel(name) and "/" not in name:
            self.campaign = name
            self._cache.clear()
            log.info("Campaign folder: %s", name)

    def guess_campaign(self, char_ids: list[str]) -> None:
        """FGU doesn't tell us the campaign; pick the folder whose portraits
        match the synced characters best (newest wins a tie)."""
        if self.campaign or not char_ids:
            return
        root = self.data_dir / "campaigns"
        best: tuple[int, float, str] | None = None
        try:
            folders = [d for d in root.iterdir() if d.is_dir()]
        except OSError:
            return
        for d in folders:
            portraits = d / "portraits"
            if not portraits.is_dir():
                continue
            names = {p.stem for p in portraits.iterdir()}
            score = sum(1 for cid in char_ids if cid in names)
            if score == 0:
                continue
            try:
                mtime = max((p.stat().st_mtime for p in d.iterdir() if p.is_file()), default=0.0)
            except OSError:
                mtime = 0.0
            cand = (score, mtime, d.name)
            if best is None or cand > best:
                best = cand
        if best:
            self.set_campaign(best[2])

    def _modules(self) -> dict[str, Path]:
        if self._module_index is None:
            index: dict[str, Path] = {}
            for f in sorted((self.data_dir / "modules").glob("*.mod")):
                index.setdefault(f.stem.lower(), f)
                try:
                    with zipfile.ZipFile(f) as z:
                        if "definition.xml" in z.namelist():
                            text = z.read("definition.xml")[:2000].decode("utf-8", "replace")
                            m = re.search(r"<name>([^<]*)</name>", text)
                            if m:
                                index.setdefault(m.group(1).strip().lower(), f)
                except (OSError, zipfile.BadZipFile):
                    continue
            self._module_index = index
        return self._module_index

    def _read_file(self, path: Path) -> bytes | None:
        try:
            if path.is_file() and path.stat().st_size <= MAX_IMAGE_BYTES:
                return path.read_bytes()
        except OSError:
            pass
        return None

    def _resolve(self, key: str) -> bytes | None:
        m = PORTRAIT_RE.match(key)
        if m:
            cdir = self.campaign_dir
            if not cdir:
                return None
            folder = cdir / "portraits"
            for cand in [folder / m.group(1), *folder.glob(m.group(1) + ".*")]:
                data = self._read_file(cand)
                if data:
                    return data
            return None
        path, _, module = key.partition("@")
        rel = _safe_rel(path)
        if not rel:
            return None
        if module:
            mod = self._modules().get(module.strip().lower())
            if not mod:
                return None
            try:
                with zipfile.ZipFile(mod) as z:
                    info = z.getinfo(rel)
                    if info.file_size <= MAX_IMAGE_BYTES:
                        return z.read(info)
            except (KeyError, OSError, zipfile.BadZipFile):
                return None
            return None
        for base in (self.campaign_dir, self.data_dir):
            if base:
                data = self._read_file(base / rel)
                if data:
                    return data
        return None

    def get(self, key: str) -> tuple[bytes, str] | None:
        if key in self._cache:
            return self._cache[key]
        data = self._resolve(key)
        result = None
        if data:
            mime = sniff_mime(data)
            if mime:
                result = (data, mime)
        self._cache[key] = result
        return result
