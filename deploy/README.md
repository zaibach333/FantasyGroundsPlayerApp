# TableLink: player devices for Fantasy Grounds

Players at a real table use phones or tablets as their character sheet. The GM runs Fantasy Grounds Unity (FGU) on one computer. Each player's device shows their character sheet, the combat tracker and the chat. Players can tap an attack, skill or spell, or drag it onto a target in the combat tracker. The GM's FGU makes the roll, and the chat shows it under the character's name with the device's name added, e.g. `[via Sam's tablet]`.

## What's in this folder

| File | Goes on | What it is |
|---|---|---|
| `extension/TableLink.ext` | GM's computer | The FGU extension |
| `companion/TableLink-Companion.exe` | GM's computer (Windows) | Connects devices to FGU |
| `companion/TableLink-Companion-macos`, `-linux` | GM's computer (Mac / Linux) | Same, for those systems, when built there |
| `app/TableLink.apk` | Android phones and tablets (Android 7.0 or newer) | The player app |
| `app/TableLink-Windows.zip` | Windows PCs or laptops | The player app for Windows |
| `app/TableLink-macOS.zip`, `TableLink-Linux.tar.gz` | Mac / Linux | The player app, when built there |

## GM setup (once)

1. Copy `TableLink.ext` into FGU's `extensions` folder. In FGU, go to Settings → Data Folder → Open, and the `extensions` folder is inside it.
2. In FGU's campaign launcher, tick **Feature: TableLink Player Devices** for your campaign. It works with any CoreRPG ruleset; the D&D 5E sheet is the most complete.
3. Run `TableLink-Companion.exe` on the same computer as FGU. A window shows:
   - the address devices connect to, for example `192.168.1.20:8765`
   - the **pairing PIN** that players enter the first time.

   If Windows Firewall asks, allow it on **private networks**.
4. Load the campaign. Typing `/tablelink` in FGU's chat shows the status.

During play, **keep FGU as the active window** on the GM's computer. FGU picks up actions from devices when the companion briefly taps the Shift key, and that only reaches FGU while it is the window in front. If FGU is behind another window, actions wait until you click back into FGU. If an action waits more than 20 seconds, the player sees a "FGU did not respond" message.

## Player setup (once per device)

**Android:** copy `TableLink.apk` to the device, open it, and allow installing from this source when asked.
**Windows:** unzip `TableLink-Windows.zip` anywhere and run `tablelink_player.exe`.

Then:

1. Join the same Wi-Fi as the GM's computer.
2. Open TableLink and type a name for the device, e.g. "Sam's tablet".
3. Tap the GM's computer when it appears. If it doesn't appear, type the address the companion shows.
4. Enter the PIN from the companion window. The device remembers the pairing.
5. Pick your character. Use the **+** button to also control a familiar, companion or second character.

Characters are freed when you leave. Each time you connect you pick your character again; choosing Disconnect or closing the app frees it for someone else. If a device just drops off the network, its characters are freed after 60 seconds. Short Wi-Fi drop-outs reconnect without losing your character.

## Playing

- **Tap** an attack, damage, skill, save, ability check, spell or feature to roll it with your current targets.
- **Drag** (long-press, then move) an attack, damage or spell action onto a creature in the combat tracker to use it against that creature.
  - Tablets in landscape and desktops show the sheet and combat tracker side by side.
  - On phones, the combat tracker slides up while you drag.
- **Tap a creature** in the Combat tab to target it, or tap it again to clear. These are the same targets FGU shows on the map.
- **Requested Rolls:** when the GM requests a roll from your character, a bar with a **Roll** button appears at the top.
- **Editing:** tap HP (Damage / Heal / Temp), spell slots, ammo, item counts, coins, notes and death saves to change them. Changes appear in FGU straight away.
- **Chat:** the Chat tab shows FGU's chat. Messages you type are posted as your character.
- **Spells:** a spell's **Cast** button spends a spell slot and runs the whole spell. When more than one slot level has slots left, you pick the level (upcast or ritual).
- **Companions:** the **+** button also lists friendly creatures in the combat tracker (familiars, pets, summons). Take one to roll its attacks and skills and track its HP.
- **Party loot:** items the GM puts in the Party Sheet's inventory appear under Inventory → Party loot. Tap **Take** to move them to your character.
- **Advantage and modifiers (5E):** the "Next roll" bar under the top bar has ADV, DIS, +2, +5, -2 and -5. These work like FGU's desktop buttons: what you select applies to your next roll and then clears.
- **Your own dice:** tap the dice icon on the top bar. While it's filled in, a "Rolling your own dice" strip shows and your rolls ask you to type in your physical dice results. Tap it again to let FGU roll. On a pending roll, **Roll for me** lets FGU roll that one instead.
- **Portraits:** character portraits and combat tracker tokens show when the image is on the GM's computer. Tokens from encrypted official modules don't show.
- **Other rulesets:** D&D 5E and Starfinder have full sheets. Other rulesets get a generic sheet that finds weapons, powers, spells, abilities, saves and skills by itself, plus an "All data" tab.

## Trying it without Fantasy Grounds

Run `TableLink-Companion.exe --fake-fgu demo --no-pin`. It simulates FGU with two demo characters and a few goblins, so you can try a device. In chat, `/rr` simulates a Requested Roll.

## Troubleshooting

| Problem | Fix |
|---|---|
| Device doesn't find the GM's computer | Use the same Wi-Fi (guest networks often block devices from seeing each other). Type the address shown in the companion window. Allow the companion through the firewall on private networks. |
| "Waiting for Fantasy Grounds…" | Load the campaign with the TableLink extension enabled. Type `/tablelink` in FGU to check. |
| Actions say "FGU did not respond" | Click into FGU so it's the active window. On macOS, allow the companion under System Settings → Privacy & Security → Accessibility. On Linux, install `xdotool`. Run `TableLink-Companion --test-nudge` to check. |
| A device was lost or given away | Run `TableLink-Companion --forget-devices` to unpair all devices; players then enter the PIN again. |
| Something looks out of sync | Type `/tablelink resync` in FGU. |

Companion options: `--port 8765`, `--pin 1234` (set your own PIN), `--no-pin`, `--name "Dragon Table"`, `--data-dir <FGU data folder>`.
