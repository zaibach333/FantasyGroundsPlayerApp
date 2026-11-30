# TableLink protocol

```
[Player app] --WebSocket (LAN)--> [Companion, host PC] --JSON files + Shift nudge--> [FGU extension, host]
```

## 1. Companion ↔ FGU extension (files in FGU's data folder)

FGU's Lua has no sockets or timers. The two sides talk through files instead; this approach is inherited from PixelsFGU.

### `TableLink_inbox.json` (companion writes, FGU reads)

The companion rewrites the whole file atomically on every change, then taps **Shift** while FGU is the foreground window. The extension polls the file on the `onShift`, `onControl` and `onAlt` input events.

```json
{"version":1, "session":"<companion run id>", "updated":1764460000.1, "running":true, "lastseq":12,
 "devices":[{"name":"Sam's tablet","actors":"Ruven"}],
 "commands":[{"seq":12, "id":"d7", "time":1764460000.0, "type":"perform", "device":"Sam's tablet", ...}]}
```

- The last 50 commands are kept.
- A new `session` restarts the `seq` numbering.
- On FGU's first read, commands older than 30 seconds are skipped, so nothing queued while FGU was closed is replayed.

| type | fields | does |
|---|---|---|
| `snapshot` | `paths[]` | writes the snapshot file (below) |
| `perform` | `actor, kind, node?, stat?, expr?, desc?, level?, ritual?, index?, skill?, bonus?, targets[], manual?, device` | runs a sheet action (see kinds). `manual`: the device enters its own dice; `keys`: desktop modifier keys for this roll (5E `ADV`, `DIS`, `PLUS2`, `MINUS2`, `PLUS5`, `MINUS5`), cleared afterwards |
| `set_targets` | `actor, targets[]` | sets the actor's combat tracker targets |
| `set_value` | `path, vtype (number/string/formattedtext), value` | edits a value under `charsheet.` / `combattracker.list.` |
| `chat` | `actor?, text, emote?` | speaks as the character |
| `rr_roll` | `rr, actor` | rolls a pending manual-roll / Requested Rolls entry with the host's dice |
| `rr_fill` | `rr, actor, values[]` | submits typed physical dice results, one per slot (checked against each die's sides) |
| `take_item` | `actor, source, count` | moves an item (or part of a stack) from `partysheet.treasureparcelitemlist` to the actor's inventory |
| `actor_actions` | `actor` | journals the rollable abilities parsed from an NPC's text |
| `action_texts` | `actor` | journals the texts FGU shows next to action buttons (damage dice, attack bonus, save DC) |
| `shape_info` | `actor` | Polymorphism extension only: journals the spells/features the character can shapeshift with |
| `rr_list` | | re-announces open prompts |
| `ping` | | |

Each `perform` `kind` is enabled only when the ruleset has the functions it needs:

| kind | calls |
|---|---|
| `attack` | 5E: `CharWeaponManager.buildAttackAction` (decrements ammo for ranged weapons). 3.5E family (3.5E, PFRPG, SFRPG): `CharManager.getWeaponAttackRollStructures` plus the sheet's bonus sum (or SFRPG's stored `attack0`). Then `ActionAttack.performRoll` |
| `damage` | `CharWeaponManager.buildDamageAction` or `CharManager.getWeaponDamageRollStructures`, then `ActionDamageD20` / `ActionDamage.performRoll` |
| `power` | `PowerManager.performPCPowerAction` or `PowerActionManagerCore.performAction` (one action of a spell or feature) |
| `cast` | 5E: `PowerManager5E.performPowerInternal` for the whole power. Spends a slot of the chosen `level` (or none with `ritual`) and runs all its actions, so FGU's slot dialog never opens on the host |
| `spell` | 3.5E family: `SpellManager.onSpellAction` (one action of a `spellset` spell) |
| `npcpower` | 5E NPC text: `PowerManager.parseNPCPowerDesc` → `convertParseAbilityToAction` → `PowerManager.performAction`. `index` is the ability's position in the `actor_actions` list |
| `npcskill` | `ActionSkill.performNPCRoll(skill, bonus)` |
| `shapeshift` | Polymorphism extension only (`PolymorphismManager` present): `op` on (with `form` = the form's DisplayText, `filter`) or off. Does what its Active button does: sets `polymorphism.active` and calls `NotifyHostPolymorphismActivated`, so the extension swaps the CT entry |
| `skill`, `save`, `check`, `init`, `death` | `ActionSkill.performPCRoll`/`performRoll`, `ActionSave`, `ActionCheck`/`ActionAbility`, `ActionInit`, `ActionSave.performDeathRoll` |
| `dice` | `DiceManager.convertStringToDice` + `ActionsManager.performAction` |

Targets: while an action runs, dropped targets replace the actor's targets for `TargetingManager.getFullTargets`, and `ActionsManager.actionDirect` gets them as pre-targeted groups. If the action type targets `each`, every target gets its own roll. The actor's own CT targets are left unchanged.

Impersonation: the roll's source is the character, so the chat sender is the character name. ` [via <device>]` is added to the description. `createActionMessage` keeps device rolls visible to players even when GM rolls are hidden. 5E runs spell actions as a queue (attack first, damage after the result lands), so the device and the `manual` flag are remembered per actor for 20 seconds; follow-up rolls are tagged too.

Physical dice: with `manual`, the actor's rolls go to CoreRPG's manual-roll window instead of the 3D dice (dice expressions excepted). The resulting `rr` prompt is marked `manual`, and the device answers it with `rr_fill`.

### `TableLink_outbox.json` (FGU writes, companion reads)

```json
{"version":1, "session":"<FGU run id>", "wakeups":31, "lastseq":905, "commandseq":12, "ruleset":"5E",
 "events":[{"seq":905, "type":"set", "path":"charsheet.id-00001.hp.wounds", "v":["number",6]}]}
```

The journal keeps the newest 400 events. The companion resyncs (requests a snapshot) in three cases:
- `session` changed,
- the first new event isn't `lastSeenSeq + 1`,
- it's the companion's first read.

`wakeups` lets the nudger confirm that its Shift tap arrived.

| event | fields |
|---|---|
| `hello` | `ruleset, campaign?, kinds[]` (the action kinds this ruleset supports) |
| `snapshot` | `snap, paths` (the data is in the snapshot file) |
| `set` | `path, v` (a value node changed) |
| `add` | `path, v` (a node was created) |
| `del` | `path` |
| `chat` | `msg {sender, text, font, mode, secret, icon, dice[{type,result,dropped?}], mod, total}` |
| `ack` | `id, cmd, ok, error?` |
| `rr` | `op: open/close, id, actor, desc?, dice?, rolltype?, slots[]? (die per slot), manual?` |
| `actor_actions` | `actor, powers {power path: [{type, label}]}` |
| `action_texts` | `actor, texts {node path or path#attack/#damage/#save: text}` |
| `shape_info` | `actor, filters[]` |

### `TableLink_snapshot.json` (FGU writes)

`{"snap":3, "session":"...", "items":[{"path":"charsheet", "v":<tree>}, {"path":"charsheet.id-00009"}]}`. An item with no `v` means the node doesn't exist. The file is written before its `snapshot` event, so a reader that sees a newer `snap` than its event skips it and waits for the later event.

### Tree encoding

- An intermediate node is an object of children.
- A value node is `[type, value]`:
  - `number`, `string`, `formattedtext`, `token`: the plain value
  - `dice`: an array of die strings
  - `windowreference`: `[class, record]`
  - anything else: `""`
- `[]` (no children) is an empty node, because Lua can't tell `{}` from `[]`.

Change tracking covers `charsheet`, `combattracker` and `partysheet`, down to 8 levels below the root. Paths containing `@` (module data) are skipped.

## 2. Device ↔ Companion (WebSocket, default port 8765)

Discovery: the device broadcasts the UDP datagram `TABLELINK?` to port 47821. The companion replies `{"tablelink":1,"name":"...","port":8765}`.

Every message is a JSON object with a `t` (type) field.

**Device → companion**

| t | fields |
|---|---|
| `hello` | `device_id, name, token?, proto, fresh?` (`fresh`: a new login, so the device starts with no characters; automatic reconnects omit it) |
| `release_all` | (sent when leaving: frees all the device's characters) |
| `pair` | `pin` |
| `claim` / `release` | `actor`: a character (`charsheet.id-…`) or a friendly non-PC combat tracker entry (`combattracker.list.id-…`, a companion) |
| `image` | `key` (a token value the device can see) |
| `link_companion` | `companion` (a CT companion the device controls), `actor` (one of its characters, or `""` to unlink) |
| `cmd` | `id` (device-chosen int), `cmd` (an inbox command without `seq`/`id`/`device`) |
| `rename`, `resync`, `ping` | |

**Companion → device**

| t | fields |
|---|---|
| `auth` | `need: "pin"`, `error?` |
| `welcome` | `device, actors, token?, server, status {fgu, synced, ruleset, kinds[]}` |
| `layouts` | `ruleset, pack, generic` |
| `characters` | `list[{path, name, token, holders[]}]`, `companions[...]` (claimable friendly CT creatures) |
| `loot` | `items[{path, name, count, type}]` (party sheet inventory; unidentified items show their non-ID name) |
| `actor_actions` | `actor, powers` (a companion's parsed abilities) |
| `action_texts` | `actor, texts` (button details; refreshed about 1.5 s after the character changes) |
| `image` | `key, mime, data` (base64), or `missing: true` |
| `actors` | `actors[]` |
| `tree` | `path, v` (a full actor record) |
| `patch` | `ops[{op: set/add/del, path, v?}]` (only for the device's actors) |
| `ct` | `v {round, entries[{path, name, record, pc, faction, active, init, status, hp?, ac?, effects[], targets[]}]}` (player-safe view) |
| `chat` | `msgs[]`, `history?` |
| `rr` | `op, id, actor, desc, dice` |
| `cmd_status` | `id, state: sent/ok/error, error?` |

If a device disconnects and doesn't come back within 60 seconds, the companion frees its characters.

A device's actors (`welcome.actors`, `actors`) are the ones it took, plus:
- **Shapeshifted forms:** with the Polymorphism extension, a form's CT entry has `polymorphism_originator` = the character. The player CT view marks it `form: true`, with `record` = the character.
- **Linked companions:** companions linked to its characters, remembered by the companion's NPC record and saved in `devices.json` → `companion_links`.

The companion sends a new `actors` message whenever this set changes.

**What the companion enforces:**
- A device can only act as, edit, or answer prompts for characters it has claimed.
- Action nodes must be inside the actor's record.
- Targets must be visible in the player CT view: hidden non-friendly tokens are excluded, and only friends show HP and AC.
- Secret chat messages are never forwarded.
