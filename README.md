# TableLink: player devices for Fantasy Grounds Unity

Players at a physical table use Android tablets/phones (or Windows/macOS/Linux machines) as their character sheet, combat tracker and chat. The GM's Fantasy Grounds Unity resolves every roll.

**Ready-to-use builds and the GM/player guide are in [deploy/](deploy/README.md).**

```
[Player app (Flutter)] --WebSocket/LAN--> [Companion (Python, GM PC)] --JSON files + Shift nudge--> [TableLink.ext (FGU Lua)]
```

| Folder | What |
|---|---|
| `extension/TableLink/` | FGU extension: exports `charsheet`/`combattracker` and chat, runs device actions with targets and a device tag, and forwards Requested Rolls prompts |
| `extension/tests/` | Lua tests run outside FGU with `lupa` against an in-memory FGU stub |
| `companion/` | Host service: file link to FGU, Shift nudger (from PixelsFGU), WebSocket server, UDP discovery, device pairing, player-safe CT view, `--fake-fgu` simulator |
| `layouts/` | Data-driven sheet layouts (`5e.json`, `generic.json`); see [docs/layout-packs.md](docs/layout-packs.md) |
| `app/` | Flutter player app (Android 7.0+, Windows, macOS, Linux) |
| `docs/protocol.md` | Every message and file format |
| `tools/` | `package_ext.py`, `build_deploy.ps1` (Windows: ext, companion .exe, APK, Windows app), `build_deploy.sh` (macOS/Linux builds) |

## Develop

```powershell
python -m venv companion\.venv
companion\.venv\Scripts\python -m pip install -r companion\requirements-dev.txt
companion\.venv\Scripts\python -m pytest extension\tests companion\tests     # Lua + companion tests
cd app; flutter test; cd ..                                                  # app tests

# Run against a simulated FGU (demo party, or any campaign's db.xml):
companion\.venv\Scripts\python companion\tablelink_companion.py --fake-fgu demo --no-pin
cd app; flutter run -d windows          # or an Android device

# Build everything into deploy\
powershell -ExecutionPolicy Bypass -File tools\build_deploy.ps1
```

For a real FGU test, copy `build/TableLink.ext` (from `tools/package_ext.py`) into FGU's `extensions` folder.

## Status and roadmap

- [x] Read-only sync of the character sheet, combat tracker and chat
- [x] Rolls: attacks, damage, spells/feature actions, skills, saves, checks, initiative, death saves, free dice; tap with current targets, or drag onto CT targets
- [x] Editing (HP, temp HP, slots, ammo, counts, coins, carried state, notes, death saves) and chat as the character
- [x] Requested Rolls prompts on the device
- [x] Several characters per device (claim with **+**)
- [x] Spell Cast with slot choice (5E)
- [x] Take party loot; control companion NPCs from the combat tracker
- [x] Portraits/tokens (campaign portraits, data-folder tokens, unencrypted modules)
- [x] Physical dice entry on the device
- [x] Starfinder pack; generic layout that auto-detects weapons/powers/spells/abilities/saves/skills (3.5E-family actions supported in the extension)
- [ ] 5E power "use" counters; Pathfinder/3.5E packs; NPC companions in non-5E rulesets (text parsing is 5E only)

Not yet tested inside a live FGU session. The Lua is written against the CoreRPG/5E sources and tested with stubs, so expect some fixes on the first real run. Typing `/tablelink` in FGU shows its status.
