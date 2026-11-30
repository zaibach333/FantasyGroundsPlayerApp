# Layout packs

A layout pack is a JSON file that tells the app how to draw a ruleset's character sheet. The companion sends packs to devices when they connect, so adding or changing a pack needs no new app build.

The companion loads packs from three places, and later folders override earlier ones:
1. the built-in `layouts/` folder,
2. a `layouts/` folder next to the companion program,
3. the `layouts` folder in the user config: `%APPDATA%\TableLink\layouts` on Windows, `~/Library/Application Support/TableLink/layouts` on macOS, `~/.config/tablelink/layouts` on Linux.

A pack applies when the FGU ruleset name is listed in its `rulesets`. With no matching pack, the app uses `generic.json`, which is an editable tree of the whole record plus a dice tray.

```json
{
  "id": "5e", "name": "D&D 5E", "version": 1, "rulesets": ["5E"],
  "header": { "name": "name", "subtitle": [...], "stats": [...] },
  "tabs": [ { "id": "actions", "title": "Actions", "icon": "swords", "widgets": [ ... ] } ]
}
```

All paths are relative to the character record, e.g. `hp.wounds` means `charsheet.id-00001.hp.wounds`. Actions are `{ "kind": ..., ... }` objects sent to FGU (see `docs/protocol.md`). Inside actions, `{node}` becomes the full path of the list item or record, and `{key}` becomes the ability key.

## Widgets

| type | purpose | main fields |
|---|---|---|
| `list` | rows from a list node (weapons, skills, inventory, features) | `path, title, sort, compact, row{title, subtitle, value, format, valueEditable, prof, tap, drag, buttons[{label, icon, action, drag}], counter{label, used | left, max, hideIfMaxZero}, filter, carried, description, detail, detailLabel, detailEditable}` |
| `powers` | spells and abilities grouped by `group`, one chip per action | `path, group, name, level, summary, description, actions, actionOrder, actionKind` |
| `abilities` | ability score cards; tap for a check, the save strip for a save | `items[{key,label}], score, bonus, save, saveProf, checkAction, saveAction` |
| `stats` | labelled values | `items[{label, path, format, text, editable}]` |
| `hp` | HP with Damage / Heal / Temp / Max | `total, wounds, temp` |
| `deathsaves` | 3 + 3 boxes and a Roll button | `success, fail, action` |
| `slots` | spell slot pips | `path, groups[{label, pattern}], from, to, max, used` |
| `field` | a text or formatted-text field | `path, title, multiline, editable` |
| `dice` | free dice tray | |
| `tree` | the whole record as an editable tree | |
| `loot` | party sheet items with Take buttons | `title` |
| `npcpowers` | a creature's traits/actions with a chip per roll FGU found in the text | `lists[{title, path}]` |
| `skillstring` | skills written as text ("Perception +3, Stealth +4"), each rollable | `path` |
| `autoActions` | finds weapons, CoreRPG powers and 3.5E-style spells in any record | `only: weapons/powers/spells` |
| `shapeshift` | Polymorphism extension: pick a form and Transform / Revert (hidden without the extension) | `title` |
| `summon` | 5E summon stats on a companion, with "Fill from" its character | `title` |
| `autoSkills` | finds abilities, saves (`saves.*.total`), initiative and skills (`name` or `label`) | `only: abilities/saves/init/skills` |

`list` takes `filter`: `{field, contains}` and/or `{field, min}` (or a list of them), e.g. Traveller weapons are inventory items whose `type` contains "weapon".

`powers` also takes `cast: {slotsPath, patterns[]}`. Each power then gets a Cast/Use button that spends a slot; the player picks the level when several have slots left.

A pack can list `modifiers: [{key, label, exclusive?}]`. These are FGU desktop modifier keys the player can set for their next roll (5E: ADV/DIS, +2/+5/-2/-5). `exclusive` names a key that's turned off when this one is turned on.

A pack can include an `npc` layout (`header` + `tabs`). It's used for companions, i.e. friendly combat tracker creatures a player controls. The generic pack's `npc` layout is the fallback.

Only buttons for action kinds FGU reports as supported (`status.kinds`) are shown by the auto widgets.

Header `stats` entries take `label, path, format ("signed")` and an optional `action`. An entry with `type: "hp"` takes `total, wounds, temp` instead of `path`.

Icons: `swords, target, burst, skills, person, backpack, star, notes, dice, magic, heal, effect, shield`.

To support another ruleset, copy `5e.json`, change `rulesets`, and point the paths at that ruleset's `charsheet` fields. To find the field names, open the campaign's `db.xml`, or use the generic tree view in the app.
