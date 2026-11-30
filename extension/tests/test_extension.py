"""Tests for the TableLink FGU extension, run outside FGU with a Lua runtime (lupa).

FGU APIs are stubbed in fgu_stubs.lua, including a small in-memory database.
Run:  companion/.venv/Scripts/python -m pytest extension/tests
"""

import json
import time
import unittest
from pathlib import Path

from lupa import LuaRuntime

HERE = Path(__file__).parent
SCRIPTS = HERE.parent / "TableLink" / "scripts"
STUBS = HERE / "fgu_stubs.lua"
# Global script name -> file, in extension.xml order.
GLOBAL_SCRIPTS = [
    ("TableLinkExport", "tablelink_export.lua"),
    ("TableLinkActions", "tablelink_actions.lua"),
    ("TableLinkRR", "tablelink_rr.lua"),
    ("TableLink", "manager_tablelink.lua"),
]
OUTBOX = "C:/FG/TableLink_outbox.json"
SNAPSHOT = "C:/FG/TableLink_snapshot.json"


class Harness:
    def __init__(self, initial_commands=None):
        self.lua = LuaRuntime(unpack_returned_tuples=True)
        make_env = self.lua.execute(STUBS.read_text(encoding="utf-8"))
        self.E = make_env(self._encode_json, self._decode_json)
        self.T = self.E.T
        self.commands = list(initial_commands or [])
        self.cmd_seq = len(self.commands)
        lua_globals = self.lua.globals()
        envs = []
        # Each FGU global script runs in its own environment; its globals are
        # reachable from other scripts as ScriptName.fn.
        for name, file in GLOBAL_SCRIPTS:
            env = self.lua.eval("function(E) return setmetatable({}, { __index = E }) end")(self.E)
            self.E[name] = env
            chunk = lua_globals.load(
                (SCRIPTS / file).read_text(encoding="latin-1"), "@" + file, "t", env)
            chunk()
            envs.append(env)
        self.seed_db()
        self.publish()
        for env in envs:
            if env.onInit:
                env.onInit()
        for env in envs:
            if env.onTabletopInit:
                env.onTabletopInit()

    # --- conversions

    def _py(self, v):
        if self.lua.eval("type")(v) == "table":
            keys = list(v.keys())
            if not keys:
                return []
            if all(isinstance(k, int) for k in keys) and sorted(keys) == list(range(1, len(keys) + 1)):
                return [self._py(v[i]) for i in range(1, len(keys) + 1)]
            return {str(k): self._py(v[k]) for k in keys}
        return v

    def _encode_json(self, t):
        return json.dumps(self._py(t))

    def _to_lua(self, v):
        if isinstance(v, dict):
            return self.lua.table_from({k: self._to_lua(x) for k, x in v.items()})
        if isinstance(v, list):
            return self.lua.table_from([self._to_lua(x) for x in v])
        return v

    def _decode_json(self, s):
        return self._to_lua(json.loads(s))

    # --- fixtures

    def set(self, path, vtype, value):
        self.E.DB.setValue(path, vtype, value)

    def seed_db(self):
        s = self.set
        s("charsheet.id-00001.name", "string", "Ruven")
        s("charsheet.id-00001.hp.total", "number", 25)
        s("charsheet.id-00001.hp.wounds", "number", 0)
        s("charsheet.id-00001.weaponlist.id-00001.name", "string", "Longbow")
        s("charsheet.id-00001.weaponlist.id-00001.type", "number", 1)
        s("charsheet.id-00001.weaponlist.id-00001.ammo", "number", 0)
        s("charsheet.id-00001.skilllist.id-00001.name", "string", "Stealth")
        s("charsheet.id-00002.name", "string", "Other")
        s("combattracker.list.id-00001.name", "string", "Ruven")
        s("combattracker.list.id-00001.link", "windowreference",
          self.lua.table_from(["charsheet", "charsheet.id-00001"]))
        s("combattracker.list.id-00002.name", "string", "Goblin")
        s("combattracker.list.id-00003.name", "string", "Goblin 2")
        s("charsheet.id-00001.powers.id-00001.name", "string", "Guiding Bolt")
        s("charsheet.id-00001.powers.id-00001.level", "number", 1)
        s("combattracker.list.id-00004.name", "string", "Wolf")
        s("combattracker.list.id-00004.friendfoe", "string", "friend")
        s("combattracker.list.id-00004.actions.id-00001.name", "string", "Bite")
        s("combattracker.list.id-00004.actions.id-00001.desc", "string", "Melee Attack: +5 to hit, reach 5 ft.")
        s("partysheet.treasureparcelitemlist.id-00001.name", "string", "Potion of Healing")
        s("partysheet.treasureparcelitemlist.id-00001.count", "number", 3)

    def publish(self):
        self.T.inbox = json.dumps({
            "version": 1, "session": "c1", "updated": time.time(), "running": True,
            "lastseq": self.cmd_seq, "commands": self.commands,
        })

    def command(self, ctype, **fields):
        self.cmd_seq += 1
        cmd = {"seq": self.cmd_seq, "id": f"c{self.cmd_seq}", "type": ctype, **fields}
        self.commands.append(cmd)
        self.publish()
        self.E.TableLink.onWakeup()
        return cmd["id"]

    # --- reading output

    def outbox(self):
        return json.loads(self.T.files[OUTBOX])

    def events(self, etype=None):
        return [e for e in self.outbox()["events"] if etype is None or e["type"] == etype]

    def ack(self, cid):
        return next(e for e in self.events("ack") if e["id"] == cid)

    def snapshot(self):
        return json.loads(self.T.files[SNAPSHOT])


class ExportTests(unittest.TestCase):
    def setUp(self):
        self.h = Harness()

    def test_startup_hello_and_snapshot(self):
        out = self.h.outbox()
        self.assertEqual(out["ruleset"], "5E")
        self.assertIn("attack", out["kinds"])          # in every outbox write, not only in "hello"
        types = [e["type"] for e in out["events"]]
        self.assertEqual(types[:2], ["hello", "snapshot"])
        snap = self.h.snapshot()
        items = {i["path"]: i.get("v") for i in snap["items"]}
        char = items["charsheet"]["id-00001"]
        self.assertEqual(char["name"], ["string", "Ruven"])
        self.assertEqual(char["hp"]["total"], ["number", 25])
        link = items["combattracker"]["list"]["id-00001"]["link"]
        self.assertEqual(link, ["windowreference", ["charsheet", "charsheet.id-00001"]])

    def test_leaf_change_journals_one_set_event(self):
        before = len(self.h.events())
        self.h.set("charsheet.id-00001.hp.wounds", "number", 7)
        new = self.h.events()[before:]
        self.assertEqual(new, [{"type": "set", "path": "charsheet.id-00001.hp.wounds",
                                "v": ["number", 7], "seq": new[0]["seq"]}])

    def test_add_and_delete(self):
        before = len(self.h.events())
        self.h.set("charsheet.id-00001.inventorylist.id-00009.name", "string", "Rope")
        new = self.h.events()[before:]
        self.assertEqual([e["type"] for e in new], ["add", "add", "add", "set"])
        self.assertEqual(new[0]["path"], "charsheet.id-00001.inventorylist")
        self.h.E.DB.deleteNode("charsheet.id-00001.inventorylist.id-00009")
        self.assertEqual(self.h.events()[-1]["type"], "del")
        self.assertEqual(self.h.events()[-1]["path"], "charsheet.id-00001.inventorylist.id-00009")

    def test_chat_mirror(self):
        self.h.E.Comm.deliverChatMessage(self.h._to_lua({
            "sender": "Ruven", "text": "hello", "dice": [{"type": "d20", "result": 14}],
            "diemodifier": 3}))
        msg = self.h.events("chat")[-1]["msg"]
        self.assertEqual(msg["total"], 17)
        self.assertEqual(msg["dice"], [{"type": "d20", "result": 14}])

    def test_chat_dice_restored_when_fgu_strips_them(self):
        """FGU's receive callback gets no dice (just hasdice); dice come from the built action message."""
        h = self.h
        h.T.stripDice = True
        roll = h._to_lua({"sType": "skill", "sDesc": "[SKILL] Insight", "aDice": [{"type": "d20", "result": 15}], "nMod": 3})
        rActor = h.E.ActorManager.resolveActor("charsheet.id-00001")
        built = h.E.ActionsManager.createActionMessage(rActor, roll)
        built.dice = roll.aDice
        built.diemodifier = 3
        built.text = built.text + " [SUCCESS]"   # result handler appends before delivering
        h.E.TableLinkExport.rememberMessageDice(h._to_lua({"sender": "Ruven", "text": "[SKILL] Insight",
                                                          "dice": [{"type": "d20", "result": 15}], "diemodifier": 3}))
        h.E.Comm.deliverChatMessage(h._to_lua({"sender": "Ruven", "text": "[SKILL] Insight [SUCCESS]",
                                               "dice": [{"type": "d20", "result": 15}], "diemodifier": 3}))
        msg = h.events("chat")[-1]["msg"]
        self.assertEqual((msg.get("total"), msg.get("mod")), (18, 3))
        self.assertNotIn("fields", msg)

    def test_chat_dice_in_other_shapes(self):
        # keyed (non-list) dice table, coloured die names, "value" instead of "result"
        self.h.E.Comm.deliverChatMessage(self.h._to_lua({
            "sender": "Ruven", "text": "[SKILL] Insight",
            "dice": {"a": {"type": "gd20", "value": 12}, "b": {"type": "d20", "result": 4, "dropped": True}},
            "diemodifier": 2}))
        msg = self.h.events("chat")[-1]["msg"]
        self.assertEqual(msg["total"], 14)
        self.assertEqual([d["type"] for d in msg["dice"]], ["d20", "d20"])

    def test_chat_without_readable_dice_reports_fields(self):
        self.h.E.Comm.deliverChatMessage(self.h._to_lua({"sender": "Ruven", "text": "x", "dice": "weird", "diemodifier": 1}))
        msg = self.h.events("chat")[-1]["msg"]
        self.assertIn("dice:string", msg["fields"])

    def test_requested_snapshot(self):
        cid = self.h.command("snapshot", paths=["charsheet.id-00002", "charsheet.id-00099", "../evil"])
        self.assertTrue(self.h.ack(cid)["ok"])
        items = self.h.snapshot()["items"]
        self.assertEqual([i["path"] for i in items], ["charsheet.id-00002", "charsheet.id-00099"])
        self.assertNotIn("v", items[1])


class CommandTests(unittest.TestCase):
    def setUp(self):
        self.h = Harness()

    def test_startup_runs_fresh_commands_but_skips_old_ones(self):
        now = time.time()
        h = Harness([
            {"seq": 1, "id": "old", "type": "ping", "time": now - 300},
            {"seq": 2, "id": "new", "type": "ping", "time": now - 2},
            {"seq": 3, "id": "untimed", "type": "ping"},
        ])
        acked = [e["id"] for e in h.events("ack")]
        self.assertEqual(acked, ["new"])

    def test_unknown_command_nacks(self):
        cid = self.h.command("explode")
        self.assertFalse(self.h.ack(cid)["ok"])

    def test_set_value_whitelist(self):
        ok = self.h.command("set_value", path="charsheet.id-00001.hp.wounds", vtype="number", value=4)
        self.assertTrue(self.h.ack(ok)["ok"])
        self.assertEqual(self.h.E.DB.getValue("charsheet.id-00001.hp.wounds"), 4)
        bad = self.h.command("set_value", path="options.REVL", vtype="string", value="on")
        self.assertFalse(self.h.ack(bad)["ok"])
        mismatch = self.h.command("set_value", path="charsheet.id-00001.name", vtype="number", value=1)
        self.assertFalse(self.h.ack(mismatch)["ok"])
        badtype = self.h.command("set_value", path="charsheet.id-00001.link", vtype="windowreference", value="x")
        self.assertFalse(self.h.ack(badtype)["ok"])

    def test_attack_with_dropped_targets_and_device_tag(self):
        cid = self.h.command("perform", actor="charsheet.id-00001", kind="attack",
                             node="charsheet.id-00001.weaponlist.id-00001", device="Tablet 1",
                             targets=["combattracker.list.id-00002", "combattracker.list.id-00003"])
        self.assertTrue(self.h.ack(cid)["ok"], self.h.ack(cid))
        rolls = list(self.h.T.rolls.values())
        self.assertEqual(len(rolls), 2)  # attack targets "each": one roll per target
        self.assertEqual(rolls[0].vTargets[1].sName, "Goblin")
        self.assertEqual(rolls[1].vTargets[1].sName, "Goblin 2")
        self.assertNotIn("[via", rolls[0].rRoll.sDesc)          # roll data untouched
        self.assertIn("[via Tablet 1]", list(self.h.T.messages.values())[0].text)
        self.assertEqual(rolls[0].rSource.sName, "Ruven")
        # ranged weapon used ammo
        self.assertEqual(self.h.E.DB.getValue("charsheet.id-00001.weaponlist.id-00001.ammo"), 1)

    def test_device_rolls_visible_when_gm_rolls_hidden(self):
        self.h.T.hideGMRolls = True
        self.h.command("perform", actor="charsheet.id-00001", kind="save", stat="dexterity", device="T")
        self.assertFalse(list(self.h.T.messages.values())[-1].secret)

    def test_skill_ignores_targets(self):
        cid = self.h.command("perform", actor="charsheet.id-00001", kind="skill",
                             node="charsheet.id-00001.skilllist.id-00001", device="T",
                             targets=["combattracker.list.id-00002"])
        self.assertTrue(self.h.ack(cid)["ok"])
        self.assertIsNone(list(self.h.T.targeting.values())[-1].vPreTargeted)

    def test_cannot_use_other_characters_records(self):
        cid = self.h.command("perform", actor="charsheet.id-00002", kind="attack",
                             node="charsheet.id-00001.weaponlist.id-00001", device="T")
        self.assertFalse(self.h.ack(cid)["ok"])

    def test_unsupported_kind(self):
        cid = self.h.command("perform", actor="charsheet.id-00001", kind="init", device="T")
        ack = self.h.ack(cid)
        self.assertFalse(ack["ok"])
        self.assertIn("not supported", ack["error"])

    def test_dice_expression(self):
        cid = self.h.command("perform", actor="charsheet.id-00001", kind="dice", expr="2d6+3",
                             desc="Fireball?", device="T")
        self.assertTrue(self.h.ack(cid)["ok"])
        roll = list(self.h.T.rolls.values())[-1].rRoll
        self.assertEqual(roll.nMod, 3)
        self.assertEqual(len(list(roll.aDice.values())), 2)

    def test_set_targets(self):
        cid = self.h.command("set_targets", actor="charsheet.id-00001",
                             targets=["combattracker.list.id-00003"])
        self.assertTrue(self.h.ack(cid)["ok"])
        self.assertEqual(list(self.h.T.ctTargets["combattracker.list.id-00001"].values()),
                         ["combattracker.list.id-00003"])

    def test_chat_as_character(self):
        self.h.command("chat", actor="charsheet.id-00001", text="I hide!", device="T")
        msg = list(self.h.T.chat.values())[-1]
        self.assertEqual(msg.sender, "Ruven")
        self.assertEqual(msg.text, "I hide!")


class NewFeatureTests(unittest.TestCase):
    def setUp(self):
        self.h = Harness()

    def rolls(self):
        return list(self.h.T.rolls.values())

    def test_cast_with_chosen_slot_and_dropped_target(self):
        cid = self.h.command("perform", actor="charsheet.id-00001", kind="cast", level=3,
                             node="charsheet.id-00001.powers.id-00001", device="Tab",
                             targets=["combattracker.list.id-00002"])
        self.assertTrue(self.h.ack(cid)["ok"], self.h.ack(cid))
        cast = self.h.T.cast
        self.assertEqual((cast.level, cast.bSlotSelected, cast.nTargets), (3, True, 1))
        # the queued damage roll arrives later, outside the command, and is still tagged
        self.h.T.queue()
        last = self.rolls()[-1].rRoll
        self.assertIn("[DAMAGE]", last.sDesc)
        self.assertEqual(last.sTableLink, "Tab")
        self.assertIn("[via Tab]", list(self.h.T.messages.values())[-1].text)

    def test_legacy_power_use_spends_slot_and_posts_power(self):
        s = self.h.set
        s("charsheet.id-00001.powers.id-00002.name", "string", "Sacred Flame")
        s("charsheet.id-00001.powers.id-00002.level", "number", 1)
        s("charsheet.id-00001.powers.id-00002.legacy", "number", 1)
        s("charsheet.id-00001.powermeta.spellslots1.max", "number", 1)
        s("charsheet.id-00001.powermeta.spellslots1.used", "number", 0)
        cid = self.h.command("perform", actor="charsheet.id-00001", kind="cast", level=1,
                             node="charsheet.id-00001.powers.id-00002", device="T")
        self.assertTrue(self.h.ack(cid)["ok"], self.h.ack(cid))
        self.assertEqual(self.h.E.DB.getValue("charsheet.id-00001.powermeta.spellslots1.used"), 1)
        self.assertEqual(list(self.h.T.chat.values())[-1].text, "Sacred Flame")
        cid = self.h.command("perform", actor="charsheet.id-00001", kind="cast", level=1,
                             node="charsheet.id-00001.powers.id-00002", device="T")
        self.assertIn("no level 1 spell slots", self.h.ack(cid)["error"])

    def test_legacy_cast_save_rolls_against_targets(self):
        s = self.h.set
        s("charsheet.id-00001.powers.id-00002.actions.id-00001.type", "string", "cast")
        s("charsheet.id-00001.powers.id-00002.actions.id-00001.savetype", "string", "dexterity")
        cid = self.h.command("perform", actor="charsheet.id-00001", kind="power", sub="save",
                             node="charsheet.id-00001.powers.id-00002.actions.id-00001", device="T",
                             targets=["combattracker.list.id-00002", "combattracker.list.id-00003"])
        self.assertTrue(self.h.ack(cid)["ok"], self.h.ack(cid))
        saves = [r for r in self.rolls() if r.rRoll.sType == "powersave"]
        self.assertEqual([r.vTargets[1].sName for r in saves], ["Goblin", "Goblin 2"])
        self.assertEqual(saves[0].rRoll.sTableLink, "T")

    def test_action_texts(self):
        s = self.h.set
        base = "charsheet.id-00001.powers.id-00001.actions."
        s(base + "id-00001.type", "string", "heal")
        s(base + "id-00002.type", "string", "cast")
        s(base + "id-00002.savetype", "string", "dexterity")
        cid = self.h.command("action_texts", actor="charsheet.id-00001")
        self.assertTrue(self.h.ack(cid)["ok"], self.h.ack(cid))
        texts = self.h.events("action_texts")[-1]["texts"]
        self.assertEqual(texts[base + "id-00001"], "1d8+3")
        self.assertEqual(texts[base + "id-00002#save"], "Dex DC 13")
        self.assertNotIn(base + "id-00002", texts)          # empty texts are left out
        w = "charsheet.id-00001.weaponlist.id-00001"
        self.assertEqual(texts[w + "#attack"], "+5")
        self.assertEqual(texts[w + "#damage"], "1d8+3 piercing + 1d6 fire")

    def test_effect_description_is_not_changed(self):
        """5E encodes effects in the roll description; the device tag must not end up in the effect."""
        E, lua = self.h.E, self.h.lua
        E.ActionSave.performRoll = lua.eval("""function(AM) return function(_, rActor)
            AM.performAction(nil, rActor, { sType = "effect", sDesc = "[EFFECT] Sneak Attack; DMG: 2d6 [ROLL]", aDice = {}, nMod = 0, bSelfTarget = true });
        end end""")(E.ActionsManager)
        self.h.command("perform", actor="charsheet.id-00001", kind="save", stat="x", device="T",
                       targets=["combattracker.list.id-00002"])
        roll = self.rolls()[-1]
        self.assertEqual(roll.rRoll.sDesc, "[EFFECT] Sneak Attack; DMG: 2d6 [ROLL]")
        self.assertEqual(len(list(roll.vTargets.values())), 0)   # self effect: dropped targets not applied

    def test_shapeshift_only_with_polymorphism(self):
        cid = self.h.command("perform", actor="charsheet.id-00001", kind="shapeshift", op="on", device="T")
        self.assertIn("not supported", self.h.ack(cid)["error"])
        self.assertNotIn("shapeshift", self.h.events("hello")[0].get("kinds", []))
        cid = self.h.command("shape_info", actor="charsheet.id-00001")
        self.assertFalse(self.h.ack(cid)["ok"])

    def test_shapeshift_with_polymorphism(self):
        E, lua, s = self.h.E, self.h.lua, self.h.set
        E.CombatManager = lua.eval("""function(E) return { getCombatantNodes = function()
            return E.DB.getChildren("combattracker.list"); end } end""")(E)
        E.PolymorphismManager = lua.eval("""function(E, T) return {
            ClearInternalFlags = function() T.polyCleared = true; end,
            NotifyHostPolymorphismActivated = function(nodeCT, bHost, nHP, bRevert)
                T.poly = { ct = E.DB.getPath(nodeCT), revert = bRevert,
                           selected = E.DB.getValue("charsheet.id-00001.polymorphism_selected", ""),
                           active = E.DB.getValue("charsheet.id-00001.polymorphism.active", -1) };
            end,
            buildPolyFilterList = function() return { "Wild Shape" }; end,
        } end""")(E, self.h.T)
        cid = self.h.command("perform", actor="charsheet.id-00001", kind="shapeshift", op="on", device="T")
        self.assertIn("pick a form", self.h.ack(cid)["error"])
        cid = self.h.command("perform", actor="charsheet.id-00001", kind="shapeshift", op="on",
                             form="Wolf (beast)", filter="Wild Shape", device="T")
        self.assertTrue(self.h.ack(cid)["ok"], self.h.ack(cid))
        p = self.h.T.poly
        self.assertEqual((p.ct, p.revert, p.selected, p.active), ("combattracker.list.id-00001", False, "Wolf (beast)", 1))
        self.assertEqual(self.h.E.DB.getValue("charsheet.id-00001.polymorphism_filter"), "Wild Shape")
        # the form's CT entry now stands in for the character
        self.h.E.DB.deleteNode("combattracker.list.id-00001")
        s("combattracker.list.id-00009.name", "string", "Wolf")
        s("combattracker.list.id-00009.polymorphism_originator", "string", "charsheet.id-00001")
        cid = self.h.command("set_targets", actor="charsheet.id-00001", targets=["combattracker.list.id-00002"])
        self.assertTrue(self.h.ack(cid)["ok"], self.h.ack(cid))
        self.assertEqual(list(self.h.T.ctTargets["combattracker.list.id-00009"].values()), ["combattracker.list.id-00002"])
        cid = self.h.command("perform", actor="charsheet.id-00001", kind="shapeshift", op="off", device="T")
        self.assertTrue(self.h.ack(cid)["ok"], self.h.ack(cid))
        self.assertEqual((self.h.T.poly.ct, self.h.T.poly.revert, self.h.T.poly.active),
                         ("combattracker.list.id-00009", True, 0))
        cid = self.h.command("shape_info", actor="charsheet.id-00001")
        self.assertEqual(self.h.events("shape_info")[-1]["filters"], ["Wild Shape"])

    def test_modifier_keys_apply_once_and_never_leak(self):
        cid = self.h.command("perform", actor="charsheet.id-00001", kind="attack", device="T",
                             node="charsheet.id-00001.weaponlist.id-00001", keys=["ADV", "PLUS2", "MINUS5", "bad key"])
        self.assertTrue(self.h.ack(cid)["ok"], self.h.ack(cid))
        roll = self.rolls()[-1].rRoll
        self.assertTrue(roll.bADV)
        self.assertEqual((len(list(roll.aDice.values())), roll.nMod), (2, 7))
        # MINUS5 wasn't read by this roll; it must not stay on for the GM's next roll
        self.assertEqual(dict(self.h.T["keys"].items()), {})

    def test_dropped_targets_do_not_leak_to_other_actors(self):
        self.h.command("perform", actor="charsheet.id-00001", kind="save", stat="dex", device="T",
                       targets=["combattracker.list.id-00002"])
        rOther = self.h.E.ActorManager.resolveActor("charsheet.id-00002")
        self.assertEqual(len(list(self.h.E.TargetingManager.getFullTargets(rOther).values())), 0)

    def test_manual_dice_entry(self):
        cid = self.h.command("perform", actor="charsheet.id-00001", kind="skill", manual=True,
                             node="charsheet.id-00001.skilllist.id-00001", device="T")
        self.assertTrue(self.h.ack(cid)["ok"])
        self.assertEqual(len(self.rolls()), 0)          # nothing thrown with the 3D dice
        prompt = self.h.events("rr")[-1]
        self.assertEqual((prompt["op"], prompt["slots"], prompt.get("manual")), ("open", ["d20"], True))
        bad = self.h.command("rr_fill", rr=prompt["id"], values=[25])
        self.assertIn("isn't possible", self.h.ack(bad)["error"])
        ok = self.h.command("rr_fill", rr=prompt["id"], values=[17], actor="charsheet.id-00001")
        self.assertTrue(self.h.ack(ok)["ok"])
        entry = list(self.h.T.manual.values())[-1]
        self.assertTrue(entry.submitted)
        self.assertEqual(entry.slots[1].value.getValue(), 17)
        self.assertEqual(self.h.events("rr")[-1]["op"], "close")

    def test_npc_companion_abilities(self):
        cid = self.h.command("actor_actions", actor="combattracker.list.id-00004")
        self.assertTrue(self.h.ack(cid)["ok"])
        ev = self.h.events("actor_actions")[-1]
        self.assertEqual(ev["powers"], {"combattracker.list.id-00004.actions.id-00001": [{"type": "attack", "label": "+5 to hit"}]})
        cid = self.h.command("perform", actor="combattracker.list.id-00004", kind="npcpower",
                             node="combattracker.list.id-00004.actions.id-00001", index=1, device="T")
        self.assertTrue(self.h.ack(cid)["ok"], self.h.ack(cid))
        self.assertEqual(self.rolls()[-1].rRoll.nMod, 5)
        cid = self.h.command("perform", actor="combattracker.list.id-00004", kind="npcskill",
                             skill="Stealth", bonus=4, device="T")
        self.assertEqual(self.rolls()[-1].rRoll.sDesc, "[SKILL] Stealth")
        self.assertEqual(list(self.h.T.messages.values())[-1].text, "[SKILL] Stealth [via T]")

    def test_take_item_from_party_sheet(self):
        cid = self.h.command("take_item", actor="charsheet.id-00001",
                             source="partysheet.treasureparcelitemlist.id-00001", count=5)
        self.assertTrue(self.h.ack(cid)["ok"])
        t = self.h.T.transfer
        self.assertEqual((t.list, t.source, t.all, t.count),
                         ("charsheet.id-00001.inventorylist", "partysheet.treasureparcelitemlist.id-00001", True, 3))
        bad = self.h.command("take_item", actor="charsheet.id-00001", source="charsheet.id-00002.inventorylist.id-00001")
        self.assertFalse(self.h.ack(bad)["ok"])

    def test_d20_family_attack_and_skill(self):
        """3.5E/PFRPG/SFRPG: no CharWeaponManager; attack bonus summed or read from attack0."""
        E = self.h.E
        E.CharWeaponManager = None
        lua = self.h.lua
        E.CharManager = lua.eval("""function(E) return {
            getWeaponAttackRollStructures = function(nodeWeapon)
                return nil, { label = E.DB.getValue(nodeWeapon, "name", ""), range = "R", stat = "dexterity" };
            end,
        } end""")(E)
        E.ActionAttack = lua.eval("""function(E, AM) return {
            performRoll = function(_, rActor, r)
                AM.performAction(nil, rActor, { sType = "attack", sDesc = "[ATTACK] " .. r.label, aDice = { { type = "d20" } }, nMod = r.modifier });
            end,
        } end""")(E, E.ActionsManager)
        s = self.h.set
        s("charsheet.id-00001.attackbonus.base", "number", 6)
        s("charsheet.id-00001.abilities.dexterity.bonus", "number", 3)
        s("charsheet.id-00001.attackbonus.ranged.misc", "number", 1)
        s("charsheet.id-00001.weaponlist.id-00001.bonus", "number", 2)
        cid = self.h.command("perform", actor="charsheet.id-00001", kind="attack",
                             node="charsheet.id-00001.weaponlist.id-00001", device="T")
        self.assertTrue(self.h.ack(cid)["ok"], self.h.ack(cid))
        self.assertEqual(self.rolls()[-1].rRoll.nMod, 12)  # 6 base + 3 dex + 1 ranged misc + 2 weapon
        s("charsheet.id-00001.weaponlist.id-00001.attack0", "number", 9)   # SFRPG stores the total
        self.h.command("perform", actor="charsheet.id-00001", kind="attack",
                       node="charsheet.id-00001.weaponlist.id-00001", device="T")
        self.assertEqual(self.rolls()[-1].rRoll.nMod, 9)
        # skills via performPCRoll when the ruleset has it
        E.ActionSkill.performPCRoll = lua.eval("""function(E, AM) return function(_, rActor, node)
            AM.performAction(nil, rActor, { sType = "skill", sDesc = "[PC SKILL]", aDice = { { type = "d20" } }, nMod = 0 });
        end end""")(E, E.ActionsManager)
        s("charsheet.id-00001.skilllist.id-00001.label", "string", "Acrobatics")   # 3.5E-family skills have labels
        self.h.command("perform", actor="charsheet.id-00001", kind="skill",
                       node="charsheet.id-00001.skilllist.id-00001", device="T")
        self.assertIn("[PC SKILL]", self.rolls()[-1].rRoll.sDesc)

    def test_traveller_skills_actions_and_characteristics(self):
        """MGT2: skills/misc actions rolled by name and total; characteristics via ActionCharacteristics."""
        E, lua, s = self.h.E, self.h.lua, self.h.set
        E.ActionCheck = None
        E.ActionSkill.performPCRoll = lua.eval("function() return function() error('legacy performPCRoll must not be used') end end")()
        E.ActionSkill.performRoll = lua.eval("""function(E, AM) return function(_, rActor, sName, nTotal, sStat, nDM)
            AM.performAction(nil, rActor, { sType = "skill", sDesc = "[SKILL] " .. tostring(sName) .. " " .. tostring(sStat), aDice = { { type = "d6" }, { type = "d6" } }, nMod = nTotal });
        end end""")(E, E.ActionsManager)
        E.ActionTactics = lua.eval("""function(E, AM) return { performRoll = function(_, rActor, sName, nTotal)
            AM.performAction(nil, rActor, { sType = "tactics", sDesc = "[TACTICS] " .. sName, aDice = { { type = "d6" }, { type = "d6" } }, nMod = nTotal });
        end } end""")(E, E.ActionsManager)
        E.ActionCharacteristics = lua.eval("""function(E, AM) return { performRoll = function(_, rActor, nDice, sStat, nDM)
            AM.performAction(nil, rActor, { sType = "ability", sDesc = "[CHARACTERISTIC] " .. sStat, aDice = { { type = "d6" }, { type = "d6" } }, nMod = nDM });
        end } end""")(E, E.ActionsManager)
        s("charsheet.id-00001.skilllist.id-00002.name", "string", "Pilot")
        s("charsheet.id-00001.skilllist.id-00002.total", "number", 3)
        s("charsheet.id-00001.skilllist.id-00002.characteristic", "string", "dex")
        s("charsheet.id-00001.skilllist.id-00002.characteristicDM", "number", 1)
        cid = self.h.command("perform", actor="charsheet.id-00001", kind="skill",
                             node="charsheet.id-00001.skilllist.id-00002", device="T")
        self.assertTrue(self.h.ack(cid)["ok"], self.h.ack(cid))
        roll = self.rolls()[-1].rRoll
        self.assertEqual((roll.sDesc, roll.nMod), ("[SKILL] Pilot dex", 3))
        s("charsheet.id-00001.miscactions.id-00001.name", "string", "Leadership")
        s("charsheet.id-00001.miscactions.id-00001.total", "number", 2)
        s("charsheet.id-00001.miscactions.id-00001.action", "string", "Tactics")
        cid = self.h.command("perform", actor="charsheet.id-00001", kind="miscaction",
                             node="charsheet.id-00001.miscactions.id-00001", device="T")
        self.assertTrue(self.h.ack(cid)["ok"], self.h.ack(cid))
        self.assertIn("[TACTICS] Leadership", self.rolls()[-1].rRoll.sDesc)
        s("charsheet.id-00001.attributes.str_mod", "number", 2)
        cid = self.h.command("perform", actor="charsheet.id-00001", kind="check", stat="strength", device="T")
        self.assertTrue(self.h.ack(cid)["ok"], self.h.ack(cid))
        self.assertEqual(self.rolls()[-1].rRoll.nMod, 2)

    def test_party_sheet_is_exported(self):
        items = {i["path"]: i.get("v") for i in self.h.snapshot()["items"]}
        self.assertEqual(items["partysheet"]["treasureparcelitemlist"]["id-00001"]["count"], ["number", 3])


class RequestedRollTests(unittest.TestCase):
    def setUp(self):
        self.h = Harness()

    def request(self):
        rActor = self.h.E.ActorManager.resolveActor("charsheet.id-00001")
        rRoll = self.h._to_lua({"sType": "skill", "sDesc": "[SKILL] Stealth", "RR": True,
                                "aDice": [{"type": "d20"}], "nMod": 5})
        self.h.E.ManualRollManager.addRoll(rRoll, rActor, None)
        return self.h.events("rr")[-1]

    def test_prompt_roll_and_close(self):
        ev = self.request()
        self.assertEqual(ev["op"], "open")
        self.assertEqual(ev["actor"], "charsheet.id-00001")
        self.assertEqual(ev["dice"], "d20+5")
        cid = self.h.command("rr_roll", rr=ev["id"], actor="charsheet.id-00001")
        self.assertTrue(self.h.ack(cid)["ok"])
        self.assertTrue(list(self.h.T.manual.values())[-1].rolled)
        close = self.h.events("rr")[-1]
        self.assertEqual((close["op"], close["id"]), ("close", ev["id"]))
        again = self.h.command("rr_roll", rr=ev["id"])
        self.assertFalse(self.h.ack(again)["ok"])

    def test_wrong_actor_cannot_answer(self):
        ev = self.request()
        cid = self.h.command("rr_roll", rr=ev["id"], actor="charsheet.id-00002")
        self.assertFalse(self.h.ack(cid)["ok"])

    def test_list_reannounces(self):
        ev = self.request()
        self.h.command("rr_list")
        self.assertEqual(self.h.events("rr")[-1]["id"], ev["id"])


if __name__ == "__main__":
    unittest.main()
