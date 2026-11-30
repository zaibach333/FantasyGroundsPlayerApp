"""Paired devices and which actors (characters) each one controls. Saved to disk."""

from __future__ import annotations

import json
import logging
import os
import secrets
import sys
from dataclasses import asdict, dataclass, field
from pathlib import Path

log = logging.getLogger("tablelink")


def config_dir() -> Path:
    if sys.platform == "win32":
        base = Path(os.environ.get("APPDATA") or Path.home() / "AppData" / "Roaming")
        return base / "TableLink"
    if sys.platform == "darwin":
        return Path.home() / "Library" / "Application Support" / "TableLink"
    return Path(os.environ.get("XDG_CONFIG_HOME") or Path.home() / ".config") / "tablelink"


@dataclass
class Device:
    id: str
    name: str
    token: str = ""
    actors: list[str] = field(default_factory=list)


class DeviceRegistry:
    def __init__(self, path: Path | None):
        self.path = path
        self.devices: dict[str, Device] = {}
        self.links: dict[str, str] = {}   # companion key (its NPC record) -> character path
        self.load()

    def load(self) -> None:
        if not self.path or not self.path.exists():
            return
        try:
            doc = json.loads(self.path.read_text(encoding="utf-8"))
            self.links = {str(k): str(v) for k, v in (doc.get("companion_links") or {}).items()}
            for d in doc.get("devices", []):
                dev = Device(id=str(d["id"]), name=str(d.get("name") or "Device"),
                             token=str(d.get("token") or ""), actors=[str(a) for a in d.get("actors", [])])
                self.devices[dev.id] = dev
        except (OSError, ValueError, KeyError) as exc:
            log.warning("Could not read %s: %s", self.path, exc)

    def save(self) -> None:
        if not self.path:
            return
        self.path.parent.mkdir(parents=True, exist_ok=True)
        doc = {"devices": [asdict(d) for d in self.devices.values()], "companion_links": self.links}
        tmp = self.path.with_suffix(".tmp")
        tmp.write_text(json.dumps(doc, indent=1), encoding="utf-8")
        os.replace(tmp, self.path)

    def get(self, device_id: str) -> Device | None:
        return self.devices.get(device_id)

    def authorize(self, device_id: str, token: str) -> Device | None:
        dev = self.devices.get(device_id)
        if dev and dev.token and secrets.compare_digest(dev.token, token or ""):
            return dev
        return None

    def pair(self, device_id: str, name: str) -> Device:
        dev = self.devices.get(device_id)
        if not dev:
            dev = Device(id=device_id, name=name)
            self.devices[device_id] = dev
        dev.name = name or dev.name
        dev.token = secrets.token_urlsafe(24)
        self.save()
        return dev

    def rename(self, dev: Device, name: str) -> None:
        name = name.strip()[:40]
        if name and name != dev.name:
            dev.name = name
            self.save()

    def claim(self, dev: Device, actor: str) -> None:
        if actor not in dev.actors:
            dev.actors.append(actor)
            self.save()

    def release(self, dev: Device, actor: str) -> None:
        if actor in dev.actors:
            dev.actors.remove(actor)
            self.save()

    def forget(self, device_id: str) -> None:
        if self.devices.pop(device_id, None):
            self.save()

    def set_link(self, key: str, character: str | None) -> None:
        if character:
            self.links[key] = character
        else:
            self.links.pop(key, None)
        self.save()

    def holders(self, actor: str) -> list[str]:
        return [d.name for d in self.devices.values() if actor in d.actors]
