# HealAssist

> **All rights reserved.** You may install HealAssist and use it for your own play. Copying, changing or reusing its code, designs, artwork or texts, or uploading it anywhere else, is not allowed without written permission. See [LICENSE](LICENSE).

HealBot-style healing frames for **World of Warcraft: Forever**, with click casting and **rank click areas**: the health bar is cut into one area per rank, and clicking where the green bar ends casts that area's rank - also in combat.

## Features
- One frame per group member (party and raid), plus an optional frame for yourself. Health text stays live in combat.
- **Click casting:** every mouse button with Shift, Ctrl or Alt can be bound, except Alt + left click, which always targets the person. A click can cast the rank by where you click on the bar, a fixed rank, the max rank, target the person or open their menu.
- **Rank click areas:** each spell has steps, set by dragging pins on a bar; they decide where each rank's click area starts. Single ranks can be switched off (for example only use 3, 5 and 8).
- **Settings search:** a search box at the top of the settings window jumps to any setting.
- **Questicus' look:** every window is drawn like Questicus' (sections down the left, its buttons, ticks, sliders and dropdowns); with Questicus installed it uses Questicus' colours, corners and font.
- **Rank zones:** the health bar is split into click areas, and each area casts its rank. This works in combat. WoW Forever hides health from addons, so nothing guesses the rank from health - the rank comes from where you click.
- **Rank ladder:** Shift and Ctrl + left click are set to two ranks, and plain left click casts the rank by where you click on the bar. Letter badges on raid frames show which click fits the health you see.
- **Hover keys:** point at a party or raid frame and press a key to cast on that person (Raid page, or "Hover keys..." on the Clicks page). A key can cast a fixed rank or the rank for the spot of the bar you point at. (One press, one cast: WoW's Press and Hold Casting only repeats its own action bar keys.)
- **Group heals:** Chain Heal, Prayer of Healing and Wild Growth can go on any click.
- **Cure buttons:** there is one button per cure your class knows, stacked beside each bar.
- **Debuff colours:** the bar takes the debuff's colour, the type is written on it, and the cure button that fits lights up. The game draws these through its aura containers, so they work in combat.
- **Custom spells:** you can add spells, so any class can use HealAssist.
- **Classes without heals:**
  - A class that has a cure (Mage) gets **decurse frames**: left-clicking someone casts the cure, and the debuff colours and cure buttons work as usual.
  - A class with no heals and no cures (Warrior, Rogue, Hunter, Warlock) has HealAssist switched off, until you add a spell of your own.
- **Test mode:** a made-up group with changing health shows every setting live.

## Use
- `/healassist` (or `/hassist`) opens the settings, as does left-clicking the minimap button or HealAssist in the game's addons menu by the minimap.
- `/healassist preview` turns on test mode; right-clicking the minimap button (or the addons-menu entry) does the same.
- Other commands:
  - `/healassist layout` opens layout mode: move the party and raid group blocks on a grid.
  - `/healassist test` toggles a frame for yourself, marked TEST.
  - `/healassist ladder` sets up the rank ladder.
  - `/healassist spells` adds your own spells.
  - `/healassist check` lists the ranks you know.
  - `/healassist hots` checks the heal-over-time timers and the role on your target.
  - `/healassist tanks` shows who counts as a tank in your group, and why.
  - `/healassist minimap` shows or hides the minimap button.
  - `/healassist news` shows What's new; `/healassist newsoff` stops it opening by itself after updates.
- **Edit the look** (`/healassist edit`): click any part of the frames in a big preview and move, size, fade, hide or colour it, or show it only in or out of a fight.
- **Round corners** for the frames, bars and icons (0-12); when CollectiveUI sets one roundness for all its addons, that one is used.
- **Profiles**: save whole setups, switch between them by hand or by group size (solo / party, raid up to 10, 20 or 40), and share one as a text string (export, import with a preview).
- **Tank steps**: tanks get their own rank steps (tank role, the raid's Main Tank, or names on your list); their rank marks show blue.
- **Cure buttons on EllesmereUI's frames** (with their frames in use): beside them, or in the corner of their health bar with the frame lighting up in the debuff's colour - chosen for each group size.
- Settings are saved in `HealAssistDB` and kept per class.

## What's new and the new-version notice
The first login after an update opens **What's new**, which lists every version you haven't seen yet. The notes come from `HealAssist/Changelog.lua`.

Addons can't reach the internet, so HealAssist users in the same guild or group tell each other which version they run (addon messages with the prefix `HealAssist`). When someone has a newer version, you get a chat line saying so.

## Releases (automatic, like Questicus)
- **Patch notes:** every change players would notice goes into the top `{ v = "next" ... }` entry of `HealAssist/Changelog.lua`, under `added`, `changed` or `fixed`. Write them for players, with no code talk. Use one line per change: another try at the same fix rewords its line rather than adding one.
- **When a release happens:** `.github/workflows/release.yml` runs every day at 11:19 UTC, or by hand with Actions → Release → Run workflow (tick *force* to release now). It releases when both of these hold:
  - `HealAssist/` changed since the last tag;
  - the "next" entry holds at least **3** changes (repo variable `MIN_CHANGES`).
- **What a release does:**
  1. Raises the patch number in `HealAssist.toc`.
  2. Stamps "next" with that version.
  3. Tags `vX.Y.Z` (full releases since 1.1.0). The type comes from repo variable `RELEASE_TYPE` (default `release`; `beta` or `alpha` tag `vX.Y.Z-beta` / `-alpha`).
  4. Packages with BigWigsMods/packager and uploads to CurseForge, with the patch notes as the file changelog, and to a GitHub release.
- **Needed once, in Settings → Secrets and variables → Actions:**
  - the variable `CF_PROJECT_ID` (the CurseForge project number);
  - the secret `CF_API_KEY` (a CurseForge API token).

  Nothing is released until `CF_PROJECT_ID` is set.
- **Releases replace the game folder:** a CurseForge update reinstalls `AddOns\HealAssist`. Before a release, take any newer files from the game folder into the repo.

## Layout
```
HealAssist/            the addon folder
  HealAssist.toc
  Host.lua             what Command Center normally provides: events, messages, saved
                       settings, chat, slash command, minimap button
  UI.lua               copy of Command Center's UI kit (generated - tools/sync_ui.py)
  Look.lua             Questicus' drawing kit (a copy of Toque's Look.lua): every window, menu and box
  Changelog.lua        patch notes (newest first, "next" on top) - shown in game and on CurseForge
  News.lua             What's new window + new-version notice (standalone only)
  HealAssist.lua       the module itself - the same file as CommandCenter/HealAssist.lua
  Media/UI/*.tga       the art the UI kit and HealAssist use
  Media/Look/*.tga     Look.lua's corners, glow and close buttons
  Media/Round/*.tga    round-corner masks (corner roundness 1-12)
  icon.tga
tests/
  ha_test.lua          the module as inside Command Center (texlua / lua5.3)
  standalone_test.lua  Host + UI + module alone, and stepping aside for Command Center
  mode_test.lua        class modes: heal / cure (no heals, has a cure) / off
tools/
  sync_ui.py           regenerate UI.lua from Command Center's UI.lua
  check_cc.py          check that HealAssist.lua matches Command Center's copy
  changelog.py         stamp / md / count / check the patch notes (used by the workflows)
```

## Keeping both homes in step
1. Change `HealAssist/HealAssist.lua` and raise `REV`. Then copy the file to `CommandCenter/HealAssist.lua`, with CRLF line endings in the game folder.
2. Run `python3 tools/check_cc.py <CommandCenter/HealAssist.lua>` to confirm they match.
3. If Command Center's UI kit changes, run `python3 tools/sync_ui.py <CommandCenter/UI.lua>`.

## Tests
```
lua5.3 tests/ha_test.lua HealAssist/HealAssist.lua
HA_REFUSE=1 lua5.3 tests/ha_test.lua HealAssist/HealAssist.lua
lua5.3 tests/standalone_test.lua HealAssist
lua5.3 tests/mode_test.lua HealAssist/HealAssist.lua
```
GitHub Actions runs these on every push (`.github/workflows/checks.yml`) under Lua 5.3 and again under Lua 5.1 (the game's Lua), together with a Lua 5.1 syntax check and the patch notes check.

Author: Fatedfr.
