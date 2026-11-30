"""What players may see of the combat tracker.

Mirrors what FGU shows player clients: hidden non-friendly tokens are left
out, unidentified NPCs use their non-ID name, and only friends show hit
points (others show a health status word). GM-only effects are dropped.
Field names follow CoreRPG/5E; other rulesets fall back gracefully.
"""

from __future__ import annotations

from typing import Any

from .state import Store, is_leaf


def _v(entry: dict, key: str, default: Any = None) -> Any:
    x = entry.get(key)
    return x[1] if is_leaf(x) else default


def _num(entry: dict, key: str) -> float | None:
    v = _v(entry, key)
    return v if isinstance(v, (int, float)) and not isinstance(v, bool) else None


def health_status(total: float | None, wounds: float | None) -> str:
    if not total:
        return ""
    if wounds is None or wounds <= 0:
        return "Healthy"
    pct = wounds / total
    if pct >= 1:
        return "Dying"
    if pct >= 0.75:
        return "Critical"
    if pct >= 0.5:
        return "Heavy"
    if pct >= 0.25:
        return "Moderate"
    return "Light"


def link_record(entry: dict) -> str:
    link = _v(entry, "link")
    if isinstance(link, list) and len(link) == 2:
        return str(link[1] or "")
    return ""


def entry_view(path: str, entry: dict) -> dict | None:
    friendfoe = str(_v(entry, "friendfoe", "") or "")
    record = link_record(entry)
    # Polymorphism extension: a character's shapeshifted form has its own CT
    # entry pointing back to the character; treat it as that character's entry.
    originator = str(_v(entry, "polymorphism_originator", "") or "")
    if originator:
        record = originator
    is_pc = record.startswith("charsheet.")
    friend = friendfoe == "friend" or is_pc
    if not friend and _v(entry, "tokenvis", 1) == 0:
        return None
    name = str(_v(entry, "name", "") or "")
    if not friend and _v(entry, "isidentified", 1) == 0:
        name = str(_v(entry, "nonid_name", "") or "") or "Unidentified"
    total = _num(entry, "hptotal")
    wounds = _num(entry, "wounds")
    view: dict[str, Any] = {
        "path": path,
        "name": name,
        "record": record if friend else "",
        "pc": is_pc,
        "faction": friendfoe or ("friend" if is_pc else ""),
        "active": _v(entry, "active", 0) == 1,
        "init": _num(entry, "initresult"),
        "status": str(_v(entry, "status", "") or "") or health_status(total, wounds),
        "token": str(_v(entry, "token", "") or ""),
        "form": bool(originator),
    }
    if friend:
        view["hp"] = {"total": total, "wounds": wounds, "temp": _num(entry, "hptemp")}
        view["ac"] = _num(entry, "ac")
    effects = []
    for eff in (entry.get("effects") or {}).values():
        if not isinstance(eff, dict):
            continue
        if _v(eff, "isgmonly", 0) == 1 or _v(eff, "isactive", 1) == 0:
            continue
        label = str(_v(eff, "label", "") or "")
        if label:
            effects.append(label)
    view["effects"] = effects
    view["targets"] = [str(_v(t, "noderef", "")) for t in (entry.get("targets") or {}).values()
                       if isinstance(t, dict) and _v(t, "noderef")]
    return view


def ct_view(store: Store) -> dict:
    entries = []
    for key, entry in store.children("combattracker.list").items():
        if not isinstance(entry, dict):
            continue
        view = entry_view(f"combattracker.list.{key}", entry)
        if view:
            entries.append(view)
    visible = {e["path"] for e in entries}
    for e in entries:
        e["targets"] = [t for t in e["targets"] if t in visible]
    # Initiative order, highest first; ties by name. Entries without initiative last.
    entries.sort(key=lambda e: (e["init"] is None, -(e["init"] or 0), e["name"].lower()))
    return {"round": store.value("combattracker.round", 0), "entries": entries}


def visible_ct_paths(view: dict) -> set[str]:
    return {e["path"] for e in view["entries"]}
