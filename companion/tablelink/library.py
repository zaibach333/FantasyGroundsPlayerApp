"""Library lookups: records the GM lets players see (shared campaign records,
records from player-allowed modules), fetched from FGU on demand and cached.

FGU writes the big replies to their own files (see tablelink_library.lua):
    TableLink_library.json          {lib, session, types[], records[]}
    TableLink_library_records.json  {session, records: [{rec, path, rtype, v}]}
and journals small "library" / "library_record" events pointing at them.
"""

from __future__ import annotations

from dataclasses import dataclass, field
from pathlib import Path
from typing import Any

from .fgu_link import read_json

INDEX_FILENAME = "TableLink_library.json"
RECORDS_FILENAME = "TableLink_library_records.json"
INDEX_MAX_AGE = 30.0      # seconds before a device asking again triggers a fresh index
RECORD_MAX_AGE = 60.0
REQUEST_TIMEOUT = 15.0


@dataclass
class LibraryCache:
    data_dir: Path
    index: dict | None = None              # {types, records}
    index_at: float = 0.0
    index_requested_at: float | None = None
    records: dict[str, tuple[float, dict]] = field(default_factory=dict)   # path -> (time, value)
    record_requests: dict[str, float] = field(default_factory=dict)        # path -> when asked
    by_path: dict[str, dict] = field(default_factory=dict)

    # ---------------------------------------------------------------- index

    def index_fresh(self, now: float) -> bool:
        return self.index is not None and now - self.index_at < INDEX_MAX_AGE

    def should_request_index(self, now: float) -> bool:
        return self.index_requested_at is None or now - self.index_requested_at > REQUEST_TIMEOUT

    def load_index(self, ev: dict, now: float) -> bool:
        doc = read_json(Path(self.data_dir) / INDEX_FILENAME)
        if not isinstance(doc, dict) or doc.get("lib") != ev.get("lib"):
            return False      # overwritten by a newer index; its event follows
        records = []
        for r in doc.get("records") or []:
            if isinstance(r, dict) and isinstance(r.get("p"), str) and isinstance(r.get("t"), str):
                records.append(r)
        types = [t for t in doc.get("types") or [] if isinstance(t, dict) and isinstance(t.get("type"), str)]
        self.index = {"types": types, "records": records}
        self.index_at = now
        self.index_requested_at = None
        self.by_path = {r["p"]: r for r in records}
        return True

    def entry(self, path: str) -> dict | None:
        """The index entry for a path: only records in the index may be read or added."""
        if self.index is None:
            return None
        return self.by_path.get(path)

    def covers(self, path: str) -> bool:
        """The path is a record in the index, or a part of one (FGU writes a
        node inside a module record as "type.id-1.sub.id-2@Module")."""
        base, at, module = path.partition("@")
        suffix = at + module
        parts = base.split(".")
        for n in range(len(parts), 1, -1):
            if ".".join(parts[:n]) + suffix in self.by_path:
                return True
        return False

    def addable(self, path: str) -> bool:
        e = self.entry(path)
        if not e:
            return False
        return any(t.get("type") == e["t"] and t.get("add") for t in self.index["types"])

    # ---------------------------------------------------------------- records

    def cached_record(self, path: str, now: float) -> dict | None:
        hit = self.records.get(path)
        if hit and now - hit[0] < RECORD_MAX_AGE:
            return hit[1]
        return None

    def should_request_record(self, path: str, now: float) -> bool:
        asked = self.record_requests.get(path)
        return asked is None or now - asked > REQUEST_TIMEOUT

    def load_record(self, ev: dict, now: float) -> tuple[str, Any] | None:
        doc = read_json(Path(self.data_dir) / RECORDS_FILENAME)
        if not isinstance(doc, dict):
            return None
        for r in doc.get("records") or []:
            if isinstance(r, dict) and r.get("rec") == ev.get("rec") and isinstance(r.get("path"), str):
                path = r["path"]
                value = r.get("v") if isinstance(r.get("v"), dict) else {}
                self.records[path] = (now, value)
                self.record_requests.pop(path, None)
                # Keep the cache small.
                if len(self.records) > 200:
                    oldest = sorted(self.records, key=lambda p: self.records[p][0])[:50]
                    for p in oldest:
                        del self.records[p]
                return path, value
        return None


LINK_RE = None


def resolve_link(link: str, base: str) -> str:
    """FGU links can be relative to the record they're in: "..features.x@M"
    inside "reference.class.envoy@M" is "reference.class.envoy.features.x@M"
    (each dot after the first goes up one level from the text field)."""
    if not link.startswith(".") or not base:
        return link
    l_body, l_at, l_mod = link.partition("@")
    b_body, b_at, b_mod = base.partition("@")
    module = (l_at + l_mod) if l_at else (b_at + b_mod)
    dots = len(l_body) - len(l_body.lstrip("."))
    rest = l_body[dots:]
    parts = b_body.split(".") + ["<field>"]
    for _ in range(dots - 1):
        if parts:
            parts.pop()
    parts = [x for x in parts if x != "<field>"]
    return ".".join(parts + ([rest] if rest else [])) + module


def links_in(value, base: str) -> set[str]:
    """Every record a library record links to: windowreference fields and
    <link recordname="..."> in its formatted text (relative ones resolved
    against the part of the record they're in)."""
    import re
    global LINK_RE
    if LINK_RE is None:
        LINK_RE = re.compile(r"""recordname\s*=\s*(["'])(.*?)\1""")   # "Player's Handbook" has a quote
    found: set[str] = set()

    def child(path: str, key: str) -> str:
        b, at, m = path.partition("@")
        return f"{b}.{key}{at}{m}"

    def walk(node, here: str) -> None:
        if isinstance(node, list) and len(node) == 2 and isinstance(node[0], str):
            kind, v = node
            if kind == "windowreference" and isinstance(v, list) and len(v) == 2 and isinstance(v[1], str) and v[1]:
                found.add(resolve_link(v[1], here))
            elif kind == "formattedtext" and isinstance(v, str):
                for m in LINK_RE.finditer(v):
                    found.add(resolve_link(m.group(2), here))
            return
        if isinstance(node, dict):
            for k, v in node.items():
                walk(v, child(here, k) if isinstance(v, dict) else here)

    walk(value, base)
    return found


def pictures_in(value) -> set[str]:
    """Image assets in a record: token fields (an NPC's token) and "picture"
    fields (FGU's picture tokenfield)."""
    found: set[str] = set()

    def walk(node, key: str) -> None:
        if isinstance(node, list) and len(node) == 2 and isinstance(node[0], str):
            kind, v = node
            if isinstance(v, str) and v and (kind == "token" or (key == "picture" and kind in ("string", "image"))):
                found.add(v)
            return
        if isinstance(node, dict):
            for k, v in node.items():
                walk(v, k)

    walk(value, "")
    return found
