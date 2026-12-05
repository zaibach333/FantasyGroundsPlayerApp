"""Companion tests for companions (NPCs), party loot, spell casting, manual dice and images."""

from __future__ import annotations

import base64
import sys
import zipfile
from pathlib import Path

import pytest

sys.path.insert(0, str(Path(__file__).resolve().parent))
sys.path.insert(0, str(Path(__file__).resolve().parent.parent))

from test_hub import RUVEN, Rig, all_of, last  # noqa: E402

from tablelink.images import ImageResolver  # noqa: E402

WOLF = "combattracker.list.id-00006"
GOBLIN = "combattracker.list.id-00003"
POTION = "partysheet.treasureparcelitemlist.id-00001"
RING = "partysheet.treasureparcelitemlist.id-00002"


@pytest.fixture
def rig(tmp_path):
    r = Rig(tmp_path)
    r.step()
    assert r.hub.synced
    return r


def claimed(rig, *actors):
    c = rig.client()
    for a in actors:
        rig.hub.handle(c, {"t": "claim", "actor": a})
    rig.step()
    return c


def cmd(rig, c, n, **command):
    rig.hub.handle(c, {"t": "cmd", "id": n, "cmd": command})
    rig.step()
    return [m for m in c.sent if m["t"] == "cmd_status" and m["id"] == n][-1]


def test_companions_listed_and_claimable(rig):
    c = rig.client()
    chars = last(c, "characters")
    assert [x["name"] for x in chars["companions"]] == ["Wolf"]
    rig.hub.handle(c, {"t": "claim", "actor": GOBLIN})
    assert "friendly" in last(c, "error")["error"]
    rig.hub.handle(c, {"t": "claim", "actor": WOLF})
    rig.step()
    assert last(c, "tree")["v"]["name"] == ["string", "Wolf"]
    acts = last(c, "actor_actions")
    assert acts["actor"] == WOLF
    assert acts["powers"][WOLF + ".actions.id-00001"][0] == {"type": "attack", "label": "+4 to hit"}


def test_companion_attack_and_skill(rig):
    c = claimed(rig, WOLF)
    st = cmd(rig, c, 1, type="perform", actor=WOLF, kind="npcpower", node=WOLF + ".actions.id-00001", index=1,
             targets=[GOBLIN])
    assert st["state"] == "ok"
    st = cmd(rig, c, 2, type="perform", actor=WOLF, kind="npcskill", skill="Stealth", bonus=4)
    assert st["state"] == "ok"
    assert last(c, "chat")["msgs"][-1]["text"].startswith("[SKILL] Stealth")
    # companions can be edited (e.g. HP) like characters
    st = cmd(rig, c, 3, type="set_value", actor=WOLF, path=WOLF + ".wounds", vtype="number", value=3)
    assert st["state"] == "ok"


def test_loot_listed_and_taken(rig):
    c = claimed(rig, RUVEN)
    loot = last(c, "loot")["items"]
    assert [(i["name"], i["count"]) for i in loot] == [("Plain ring", 1), ("Potion of Healing", 3)]
    st = cmd(rig, c, 1, type="take_item", actor=RUVEN, source=POTION, count=2)
    assert st["state"] == "ok"
    loot = last(c, "loot")["items"]
    assert ("Potion of Healing", 1) in [(i["name"], i["count"]) for i in loot]
    inv = rig.hub.store.children(RUVEN + ".inventorylist")
    assert any(v.get("name") == ["string", "Potion of Healing"] and v.get("count") == ["number", 2] for v in inv.values())
    st = cmd(rig, c, 2, type="take_item", actor=RUVEN, source=RING, count=1)
    assert st["state"] == "ok"
    assert "Plain ring" not in [i["name"] for i in last(c, "loot")["items"]]
    st = cmd(rig, c, 3, type="take_item", actor=RUVEN, source=RING, count=1)
    assert st["state"] == "error"
    st = cmd(rig, c, 4, type="take_item", actor=RUVEN, source=RUVEN + ".inventorylist.id-00001")
    assert st["state"] == "error"


def test_cast_spends_chosen_slot(rig):
    c = claimed(rig, RUVEN)
    st = cmd(rig, c, 1, type="perform", actor=RUVEN, kind="cast", node=RUVEN + ".powers.id-00001", level=2)
    assert st["state"] == "ok"
    assert rig.hub.store.value(RUVEN + ".powermeta.spellslots2.used") == 1
    st = cmd(rig, c, 2, type="perform", actor=RUVEN, kind="cast", node=RUVEN + ".powers.id-00001", level=2)
    assert st["state"] == "error" and "slots" in st["error"]


def test_manual_dice_entry(rig):
    c = claimed(rig, RUVEN)
    cmd(rig, c, 1, type="perform", actor=RUVEN, kind="skill", node=RUVEN + ".skilllist.id-00001", manual=True)
    sent = [m for m in rig.inbox.commands if m.get("type") == "perform"][-1]
    assert sent["manual"] is True
    prompt = last(c, "rr")
    assert prompt["op"] == "open" and prompt["manual"] and prompt["slots"] == ["d20"]
    st = cmd(rig, c, 2, type="rr_fill", rr=prompt["id"], values=[1, 2])
    assert "each die" in st["error"]
    st = cmd(rig, c, 3, type="rr_fill", rr=prompt["id"], values=[18])
    assert st["state"] == "ok"
    msg = last(c, "chat")["msgs"][-1]
    assert msg["dice"] == [{"type": "d20", "result": 18}] and msg["total"] == 21
    assert last(c, "rr")["op"] == "close"


PNG = b"\x89PNG\r\n\x1a\n" + b"\0" * 20


def test_images(tmp_path):
    data = tmp_path / "fg"
    (data / "campaigns" / "Old" / "portraits").mkdir(parents=True)
    (data / "campaigns" / "Mine" / "portraits").mkdir(parents=True)
    (data / "campaigns" / "Mine" / "portraits" / "id-00001").write_bytes(PNG)
    (data / "campaigns" / "Mine" / "portraits" / "id-00002").write_bytes(PNG)
    (data / "campaigns" / "Old" / "portraits" / "id-00001").write_bytes(PNG)
    (data / "tokens").mkdir()
    (data / "tokens" / "Wolf.png").write_bytes(PNG)
    (data / "modules").mkdir()
    with zipfile.ZipFile(data / "modules" / "mm.mod", "w") as z:
        z.writestr("definition.xml", "<root><name>DD MM Monster Manual</name></root>")
        z.writestr("tokens/G.png", PNG)
    r = ImageResolver(data)
    r.guess_campaign(["id-00001", "id-00002"])
    assert r.campaign == "Mine"
    assert r.get("portrait_id-00001_token") == (PNG, "image/png")
    assert r.get("tokens/Wolf.png")[1] == "image/png"
    assert r.get("tokens/G.png@DD MM Monster Manual")[0] == PNG
    assert r.get("../../secret.png") is None
    assert r.get("tokens/missing.png") is None


def test_guess_campaign_by_character_names(tmp_path):
    # Every campaign has an id-00001 portrait; the names in db.xml decide.
    for camp, name in (("Old", "Somebody"), ("Mine", "Ruven & Co")):
        (tmp_path / "campaigns" / camp / "portraits").mkdir(parents=True)
        (tmp_path / "campaigns" / camp / "portraits" / "id-00001").write_bytes(PNG)
        (tmp_path / "campaigns" / camp / "db.xml").write_text(
            f'<root><charsheet><id-00001><name type="string">{name.replace("&", "&amp;")}</name>'
            "</id-00001></charsheet></root>", encoding="utf-8")
    r = ImageResolver(tmp_path)
    r.guess_campaign({"id-00001": "Ruven & Co"})
    assert r.campaign == "Mine"
    r.reset()
    r.guess_campaign({"id-00001": "Somebody"})
    assert r.campaign == "Old"


def _restart_fgu(rig, tmp_path, campaign):
    from tablelink.fake_fgu import FakeFGU, demo_party
    fgu = FakeFGU(tmp_path, demo_party())
    fgu.campaign = campaign
    fgu.store.put(RUVEN + ".token", ["token", "portrait_id-00001_token"])
    fgu.start()
    rig.fake = fgu
    rig.step()
    assert rig.hub.synced


def test_campaign_change_frees_characters_and_images(tmp_path):
    pics = {"A": PNG + b"A", "B": PNG + b"B"}
    for camp, data in pics.items():
        (tmp_path / "campaigns" / camp / "portraits").mkdir(parents=True)
        (tmp_path / "campaigns" / camp / "portraits" / "id-00001").write_bytes(data)
    rig = Rig(tmp_path)
    rig.hub.images = ImageResolver(tmp_path)
    _restart_fgu(rig, tmp_path, "A")
    c = claimed(rig, RUVEN, WOLF)
    rig.hub.handle(c, {"t": "link_companion", "companion": WOLF, "actor": RUVEN})
    rig.hub.handle(c, {"t": "image", "key": "portrait_id-00001_token"})
    assert base64.b64decode(last(c, "image")["data"]) == pics["A"]
    assert rig.registry.campaign == "A"

    # FGU restarts with the same campaign: everything is kept.
    _restart_fgu(rig, tmp_path, "A")
    assert set(rig.registry.get("dev1").actors) == {RUVEN, WOLF}

    # Another campaign: charsheet.id-00001 is someone else now.
    _restart_fgu(rig, tmp_path, "B")
    assert rig.registry.get("dev1").actors == []
    assert last(c, "actors")["actors"] == []
    assert last(c, "status")["campaign"] == "B"
    assert rig.registry.links == {}
    rig.hub.handle(c, {"t": "image", "key": "portrait_id-00001_token"})
    assert base64.b64decode(last(c, "image")["data"]) == pics["B"]

    # Back to A: its companion link is still there.
    _restart_fgu(rig, tmp_path, "A")
    assert rig.registry.links


def test_status_follows_fgu_sync(tmp_path):
    rig = Rig(tmp_path)
    c = rig.client()            # connected before FGU is synced
    assert last(c, "welcome")["status"]["synced"] is False
    rig.step()
    assert last(c, "status")["synced"] is True


def test_image_requests_limited_to_visible_tokens(tmp_path):
    rig = Rig(tmp_path)
    rig.fake.store.put(RUVEN + ".token", ["token", "portrait_id-00001_token"])
    (tmp_path / "campaigns" / "C" / "portraits").mkdir(parents=True)
    (tmp_path / "campaigns" / "C" / "portraits" / "id-00001").write_bytes(PNG)
    rig.fake.start()
    rig.hub.images = ImageResolver(tmp_path)
    rig.hub.outbox.session = None
    rig.step()
    c = rig.client()
    rig.hub.handle(c, {"t": "image", "key": "portrait_id-00001_token"})
    img = last(c, "image")
    assert img["mime"] == "image/png" and base64.b64decode(img["data"]) == PNG
    rig.hub.handle(c, {"t": "image", "key": "tokens/notshown.png"})
    assert last(c, "image")["missing"] is True
    assert all_of(c, "image")


def test_fresh_login_and_exit_free_characters(rig):
    now = [1000.0]
    rig.hub.clock = lambda: now[0]
    c = claimed(rig, RUVEN, WOLF)
    assert set(rig.registry.get("dev1").actors) == {RUVEN, WOLF}
    # a reconnect (not fresh) keeps the characters
    rig.hub.disconnect(c)
    c2 = rig.client()
    assert last(c2, "welcome")["actors"] == [RUVEN, WOLF]
    # a fresh login starts empty
    rig.hub.disconnect(c2)
    from tablelink.hub import Client
    c3 = Client()
    rig.hub.connect(c3)
    rig.hub.handle(c3, {"t": "hello", "device_id": "dev1", "name": "Tablet 1",
                        "token": rig.registry.get("dev1").token, "fresh": True})
    assert last(c3, "welcome")["actors"] == []
    # leaving explicitly frees them
    rig.hub.handle(c3, {"t": "claim", "actor": RUVEN})
    rig.hub.handle(c3, {"t": "release_all"})
    assert rig.registry.get("dev1").actors == []
    assert last(c3, "actors")["actors"] == []


def test_characters_freed_when_device_stays_away(rig):
    now = [1000.0]
    rig.hub.clock = lambda: now[0]
    c = claimed(rig, RUVEN)
    other = rig.client("dev2", "Tablet 2")
    rig.hub.disconnect(c)
    now[0] += 30
    rig.hub.tick()
    assert rig.registry.get("dev1").actors == [RUVEN]      # still within the grace period
    now[0] += 31
    rig.hub.tick()
    assert rig.registry.get("dev1").actors == []
    chars = last(other, "characters")["list"]
    assert all(ch["holders"] == [] for ch in chars)


def test_action_texts_sent_and_refreshed(rig):
    now = [1000.0]
    rig.hub.clock = lambda: now[0]
    c = claimed(rig, RUVEN)
    rig.step()
    texts = last(c, "action_texts")
    assert texts["texts"][RUVEN + ".weaponlist.id-00001#attack"] == "+5"
    assert texts["texts"][RUVEN + ".powers.id-00001.actions.id-00001"] == "1d8+3"
    n = len(all_of(c, "action_texts"))
    cmd(rig, c, 9, type="set_value", actor=RUVEN, path=RUVEN + ".abilities.strength.score", vtype="number", value=18)
    rig.step()
    assert len(all_of(c, "action_texts")) == n          # debounced: not yet
    now[0] += 2
    rig.step()
    assert len(all_of(c, "action_texts")) == n + 1


def test_shapeshift_gives_the_form_to_the_device(rig):
    c = claimed(rig, RUVEN)
    rig.step()
    assert last(c, "shape_info")["filters"] == ["Wild Shape"]
    st = cmd(rig, c, 1, type="perform", actor=RUVEN, kind="shapeshift", op="on", form="Wolf (beast)")
    assert st["state"] == "ok", st
    form = "combattracker.list.id-00099"
    assert last(c, "actors")["actors"] == [RUVEN, form]
    assert last(c, "tree")["path"] == form or any(m["path"] == form for m in all_of(c, "tree"))
    ct = last(c, "ct")["v"]["entries"]
    wolf_form = next(e for e in ct if e["path"] == form)
    assert wolf_form["record"] == RUVEN and wolf_form["form"] is True
    # the form isn't offered to other players as a companion
    assert form not in [x["path"] for x in last(c, "characters")["companions"]]
    # the device can act as the form and target with it
    st = cmd(rig, c, 2, type="perform", actor=form, kind="npcpower", node=form + ".actions.id-00001", index=1)
    assert st["state"] == "ok", st
    st = cmd(rig, c, 3, type="perform", actor=RUVEN, kind="shapeshift", op="off")
    assert st["state"] == "ok", st
    assert last(c, "actors")["actors"] == [RUVEN]


def test_shapeshift_needs_polymorphism(rig):
    rig.fake.KINDS = ["attack"]          # FGU without the Polymorphism extension
    rig.fake.flush()
    rig.step()
    assert "shapeshift" not in rig.hub.kinds
    c = claimed(rig, RUVEN)
    st = cmd(rig, c, 1, type="perform", actor=RUVEN, kind="shapeshift", op="on", form="Wolf (beast)")
    assert "Polymorphism" in st["error"]


def test_linked_companion_follows_its_character(rig, tmp_path):
    c = claimed(rig, RUVEN, WOLF)
    rig.hub.handle(c, {"t": "link_companion", "companion": WOLF, "actor": RUVEN})
    wolf = next(x for x in last(c, "characters")["companions"] if x["path"] == WOLF)
    assert wolf["linked_to"] == RUVEN and wolf["linked_name"] == "Ruven"
    # a fresh login on another device: taking Ruven brings the wolf along
    rig.hub.release_all(rig.registry.get("dev1"))
    other = rig.client("dev2", "Tablet 2")
    rig.hub.handle(other, {"t": "claim", "actor": RUVEN})
    assert last(other, "actors")["actors"] == [RUVEN, WOLF]
    st = cmd(rig, other, 1, type="perform", actor=WOLF, kind="npcskill", skill="Stealth", bonus=4)
    assert st["state"] == "ok"
    # the link is saved with the companion's NPC record
    from tablelink.devices import DeviceRegistry
    assert list(DeviceRegistry(tmp_path / "devices.json").links.values()) == [RUVEN]
    # unlinking
    rig.hub.handle(other, {"t": "link_companion", "companion": WOLF, "actor": ""})
    assert last(other, "actors")["actors"] == [RUVEN]


def test_cannot_link_someone_elses_companion(rig):
    c = claimed(rig, RUVEN)
    rig.hub.handle(c, {"t": "link_companion", "companion": WOLF, "actor": RUVEN})
    assert "companion you control" in last(c, "error")["error"]


def test_kinds_come_from_the_outbox_header(rig):
    """The hello event can scroll out of the journal; the header always has the kinds."""
    c = claimed(rig, RUVEN)
    rig.hub.kinds = []
    rig.fake.flush()        # every write carries the kinds
    rig.step()
    assert "shapeshift" in rig.hub.kinds
    status = last(c, "status")
    assert "shapeshift" in status["kinds"]
    rig.step()
    assert last(c, "shape_info")["filters"] == ["Wild Shape"]


def test_kinds_written_as_an_object_by_older_extensions(tmp_path):
    """FGU's JSON encoder turns a bare Lua list into {"1": ..., "2": ...}."""
    from tablelink.fgu_link import OUTBOX_FILENAME, OutboxReader
    (tmp_path / OUTBOX_FILENAME).write_text(
        '{"version":1,"session":"s","wakeups":0,"lastseq":0,"commandseq":0,"ruleset":"SFRPG",'
        '"kinds":{"2":"check","1":"attack","10":"spell"},"events":[]}', encoding="utf-8")
    reader = OutboxReader(tmp_path)
    reader.poll()
    assert reader.kinds == ["attack", "check", "spell"]


def test_own_rolls_are_marked_mine(rig):
    """Each device is told which chat results are its own rolls (for the result overlay)."""
    c = claimed(rig, RUVEN)
    other = rig.client("dev2", "Tablet 2")
    cmd(rig, c, 1, type="perform", actor=RUVEN, kind="skill", node=RUVEN + ".skilllist.id-00001")
    mine = [m for m in all_of(c, "chat") for m in m["msgs"] if "[via Tablet 1]" in m["text"]]
    theirs = [m for m in all_of(other, "chat") for m in m["msgs"] if "[via Tablet 1]" in m["text"]]
    assert mine and all(m.get("mine") for m in mine)
    assert theirs and not any(m.get("mine") for m in theirs)


def test_same_named_devices_get_distinct_roll_tags(rig):
    from tablelink.hub import roll_tag
    a = claimed(rig, RUVEN)
    b = rig.client("dev2", "Tablet 1")          # same name as the first device
    assert rig.hub.tag_for(a.device) != rig.hub.tag_for(b.device)
    assert roll_tag("[SKILL] Stealth [via Tablet 1 (dev2)]") == "Tablet 1 (dev2)"
