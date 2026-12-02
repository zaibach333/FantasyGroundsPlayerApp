"""Companion tests for the library: shared records, read-only lookups, adding to a character."""

from __future__ import annotations

import sys
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
sys.path.insert(0, str(Path(__file__).resolve().parent.parent))

from test_features import claimed, cmd, rig  # noqa: E402,F401  (rig is a fixture)
from test_hub import RUVEN, last  # noqa: E402

SWORD = "item.id-00001@Player's Handbook"
BAG = "item.id-00001"
FIRE_BOLT = "spell.id-00001@Player's Handbook"
RANGER = "class.id-00001@Player's Handbook"


def open_library(rig, c, **extra):
    rig.hub.handle(c, {"t": "library", **extra})
    rig.step()
    rig.step()
    return last(c, "library")


def test_index_is_fetched_once_and_cached(rig):
    c = claimed(rig, RUVEN)
    lib = open_library(rig, c)
    names = {r["n"] for r in lib["records"]}
    assert {"Bag of Holding", "Longsword", "Fire Bolt", "Ranger", "Grey cloak"} <= names
    assert {t["type"]: t["add"] for t in lib["types"]} == {"item": True, "spell": True, "class": False, "feat": False,
                                                         "race": False, "npc": False, "story": False}
    asked = [m for m in rig.inbox.commands if m["type"] == "library_index"]
    assert len(asked) == 1
    # A second device opening it within the cache time doesn't ask FGU again.
    d = rig.client("dev2", "Tablet 2")
    lib2 = open_library(rig, d)
    assert lib2["records"] == lib["records"]
    assert len([m for m in rig.inbox.commands if m["type"] == "library_index"]) == 1
    # Pull to refresh does.
    open_library(rig, d, refresh=True)
    assert len([m for m in rig.inbox.commands if m["type"] == "library_index"]) == 2


def test_record_lookup(rig):
    c = claimed(rig, RUVEN)
    open_library(rig, c)
    rig.hub.handle(c, {"t": "library_record", "path": FIRE_BOLT})
    rig.step()
    rig.step()
    rec = last(c, "library_record")
    assert rec["path"] == FIRE_BOLT
    assert rec["v"]["school"] == ["string", "Evocation"]
    # Paths that aren't in the index are refused without asking FGU.
    rig.hub.handle(c, {"t": "library_record", "path": "charsheet.id-00002"})
    assert last(c, "library_record") == {"t": "library_record", "path": "charsheet.id-00002", "missing": True}


def test_add_item_and_spell_to_character(rig):
    c = claimed(rig, RUVEN)
    open_library(rig, c)
    st = cmd(rig, c, 1, type="library_add", actor=RUVEN, source=SWORD)
    assert st["state"] == "ok"
    rig.step()
    inv = rig.hub.store.children(RUVEN + ".inventorylist")
    assert "Longsword" in [i["name"][1] for i in inv.values()]
    st = cmd(rig, c, 2, type="library_add", actor=RUVEN, source=FIRE_BOLT, group="Spells")
    assert st["state"] == "ok"


def test_add_is_validated(rig):
    c = claimed(rig, RUVEN)
    # Before the index is known, nothing can be added.
    assert cmd(rig, c, 1, type="library_add", actor=RUVEN, source=BAG)["state"] == "error"
    open_library(rig, c)
    assert "can't be added" in cmd(rig, c, 2, type="library_add", actor=RUVEN, source=RANGER)["error"]
    assert cmd(rig, c, 3, type="library_add", actor=RUVEN, source="item.id-99999")["state"] == "error"
    assert "control" in cmd(rig, c, 4, type="library_add", actor="charsheet.id-00002", source=BAG)["error"]


def test_sheet_links_open_without_the_index(rig):
    """A link on the device's own sheet can be read before the library is opened."""
    c = claimed(rig, RUVEN)
    race = "race.id-00001@Player's Handbook"
    rig.hub.handle(c, {"t": "library_record", "path": race})
    rig.step()
    rig.step()
    assert last(c, "library_record")["v"]["speed"] == ["string", "30 ft."]
    # A part of a linked record (e.g. a class feature) is allowed too.
    rig.hub.handle(c, {"t": "library_record", "path": "race.id-00001.traits.id-00001@Player's Handbook"})
    assert rig.hub._record_waiters.get("race.id-00001.traits.id-00001@Player's Handbook")
    # ...but not a lookalike in another module.
    rig.hub.handle(c, {"t": "library_record", "path": "race.id-00001.traits.id-00001@Other Book"})
    assert last(c, "library_record")["missing"] is True
    # Not linked from this device's sheets and not in an index: refused.
    d = rig.client("dev2", "Tablet 2")
    rig.hub.handle(d, {"t": "library_record", "path": "feat.id-00001@Player's Handbook"})
    assert last(d, "library_record")["missing"] is True
    # The device's own records aren't library records.
    rig.hub.handle(c, {"t": "library_record", "path": RUVEN + ".featlist"})
    assert last(c, "library_record")["missing"] is True


def test_refused_link_reports_missing(rig):
    """FGU refuses records players can't see; the device is told."""
    c = claimed(rig, RUVEN)
    open_library(rig, c)
    rig.fake.library = {k: v for k, v in rig.fake.library.items() if not k.startswith("spell.")}
    rig.hub.handle(c, {"t": "library_record", "path": FIRE_BOLT})
    rig.step()
    rig.step()
    assert last(c, "library_record") == {"t": "library_record", "path": FIRE_BOLT, "missing": True}


def test_parts_of_indexed_records_are_allowed(rig):
    c = claimed(rig, RUVEN)
    open_library(rig, c)
    assert rig.hub.library.covers("class.id-00001.features.id-00002@Player's Handbook")
    assert not rig.hub.library.covers("class.id-00009.features.id-00002@Player's Handbook")
    assert not rig.hub.library.covers("charsheet.id-00001")


def test_handouts_are_broadcast_remembered_and_readable(rig):
    c = claimed(rig, RUVEN)
    rig.fake.emit({"type": "handout", "path": "encounter.id-00001", "name": "A Letter from the Mayor",
                   "rtype": "story", "picture": ""})
    rig.fake.emit({"type": "handout", "path": "picture.id-00001", "name": "Wanted Poster",
                   "rtype": "", "picture": "images/wanted.png@Adventure"})
    rig.fake.flush()
    rig.step()
    got = [m for m in c.sent if m["t"] == "handout"]
    assert [h["name"] for h in got] == ["A Letter from the Mayor", "Wanted Poster"]
    # The shared story can be read without the library index.
    rig.hub.handle(c, {"t": "library_record", "path": "encounter.id-00001"})
    rig.step()
    rig.step()
    assert "village" in last(c, "library_record")["v"]["text"][1]
    # Shared pictures may be fetched like tokens.
    assert "images/wanted.png@Adventure" in rig.hub.visible_tokens(c.device)
    # A device that connects later gets the list.
    d = rig.client("dev2", "Tablet 2")
    assert [h["name"] for h in last(d, "handouts")["list"]] == ["A Letter from the Mayor", "Wanted Poster"]
    # Records under the live roots are never handouts.
    rig.fake.emit({"type": "handout", "path": "charsheet.id-00002", "name": "x", "rtype": "", "picture": ""})
    rig.fake.flush()
    rig.step()
    assert len(rig.hub.handouts) == 2


def test_links_in_a_shown_record_can_be_followed(rig):
    """Rules records link to others (a class to its features, some of a hidden type)."""
    from tablelink.library import links_in, resolve_link
    envoy = "reference.class.envoy@SCR"
    assert resolve_link("..features.trueexpertise@SCR", envoy) == "reference.class.envoy.features.trueexpertise@SCR"
    value = {"text": ["formattedtext", '<linklist><link class="class_feature" recordname="reference.classfeature.extra@SCR">'
                                       'Extra</link><link recordname="..features.trueexpertise@SCR">True</link></linklist>'],
             "features": {"a": {"link": ["windowreference", ["class_feature", "reference.classfeature.other@SCR"]]}}}
    assert links_in(value, envoy) == {"reference.classfeature.extra@SCR", "reference.class.envoy.features.trueexpertise@SCR",
                                      "reference.classfeature.other@SCR"}

    c = claimed(rig, RUVEN)
    feat = "feat.id-00001@Player's Handbook"
    rig.fake.library[feat] = ("feat", {"name": ["string", "Alert"],
                                       "text": ["formattedtext", "<link recordname=\"reference.classfeature.x@Player's Handbook\">x</link>"]})
    rig.fake.library["reference.classfeature.x@Player's Handbook"] = ("", {"name": ["string", "Hidden-type feature"]})
    # Before seeing a record that links to it, the hidden-type feature is refused...
    rig.hub.handle(c, {"t": "library_record", "path": "reference.classfeature.x@Player's Handbook"})
    assert last(c, "library_record")["missing"] is True
    # ...after opening the feat (linked from Ruven's sheet), its link can be followed.
    rig.hub.handle(c, {"t": "library_record", "path": feat})
    rig.step()
    rig.step()
    rig.hub.handle(c, {"t": "library_record", "path": "reference.classfeature.x@Player's Handbook"})
    rig.step()
    rig.step()
    assert last(c, "library_record")["v"]["name"] == ["string", "Hidden-type feature"]


def test_pictures_in_shown_records_can_be_fetched(rig):
    from tablelink.library import pictures_in
    assert pictures_in({"name": ["string", "Valkor"], "token": ["token", "tokens/Valkor.png@Tech"],
                        "picture": ["string", "images/valkor.jpg@Tech"], "text": ["formattedtext", "x"]}) ==         {"tokens/Valkor.png@Tech", "images/valkor.jpg@Tech"}
    c = claimed(rig, RUVEN)
    open_library(rig, c)
    npc = "npc.id-00001"
    rig.fake.library[npc][1]["token"] = ["token", "tokens/mira.png"]
    rig.hub.handle(c, {"t": "image", "key": "tokens/mira.png"})
    assert "tokens/mira.png" not in rig.hub._record_pictures.get(c, set())     # not shown yet: refused
    rig.hub.handle(c, {"t": "library_record", "path": npc})
    rig.step()
    rig.step()
    assert "tokens/mira.png" in rig.hub._record_pictures[c]
