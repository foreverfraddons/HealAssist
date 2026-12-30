-- HealAssist: patch notes shown in game ("What's new") and on CurseForge.
-- Newest first. Put changes for the coming release in the "next" entry: the release workflow
-- (tools/changelog.py) turns "next" into the real version number and writes CHANGELOG.md from this file.
-- Write for players: what was added, what changed, what was fixed - no code talk.
-- One line per change: another try at the same fix rewords its line, it doesn't add one. A CurseForge
-- update goes out once "next" holds 3 lines (release.yml, MIN_CHANGES).
local _, S = ...
if S.yield then return end
S.Changelog = {
  { v = "next",
    fixed = {
      "When someone joined the raid in the middle of a fight, the rank areas and cure buttons on a frame could still act on the person who was there before (so an alive player's frame could try to revive). They now always act on whoever the frame shows.",
    },
    changed = {
      "No more \"the game cast Rank N even by name\" chat lines when you click quickly across the rank areas (it happened when a new click landed while the last heal was still going out). /healassist check still shows it.",
    },
  },
  { v = "1.1.2",
    added = {
      "HealAssist is in the game's addons menu next to the minimap: left click opens the settings, right click turns test mode on or off.",
      "Binding Heal is built in for priests (it shows once you know it).",
      "/healassist tanks shows who counts as a tank in your group, and why.",
      "Hover keys work on party frames too (not only in a raid): point at someone and press a key to heal them. Find them on the Raid page, or with \"Hover keys...\" on the Clicks page.",
      "Hover keys can cast \"Where you point\": the rank for the spot of the bar under your mouse, just like \"rank by where you click\".",
    },
    changed = {
      "/healassist theme is gone (the windows have their own look now).",
      "Penance and Light's Vigil now have their WoW Forever ranks, so rank steps and \"rank by where you click\" work for them.",
      "Rank steps can no longer be moved during a fight (as with the rank on / off buttons): the clicks couldn't follow until the fight ended.",
      "Frames tab size sliders: your frames follow a moment after you stop dragging, so it no longer stutters in a raid.",
      "The \"Your spells\" window lists all your own spells in a scrolling list, with a search box on top.",
      "The Auras page is tidier and fits on every class.",
      "Shift reach glow: Prayer of Healing and Wild Growth now light the hovered person's party (in a raid, their group) around that person, as they heal on WoW Forever. Wild Growth's reach starts at 43.5 yards (a reach you set yourself stays).",
    },
    fixed = {
      "Tank steps now work in dungeons: \"Treat as tank\" marks and tank roles are recognised there too (the game hides names and roles inside instances; a role it showed outside is remembered).",
      "Test mode can no longer be turned on during a fight (its stand-in frames swallowed your heals), and the TEST frame keeps updating in test mode. Classes with nothing to cast get the \"off on this character\" line instead of empty test frames.",
      "A dropdown menu or are-you-sure box that is open when a fight starts now closes, and it no longer stops your movement keys.",
      "The \"new version is out\" reminder now needs two different players to report a version, so one wrong message can't make it show at every login.",
      "The rank ladder's tooltip no longer says a plain left click casts your top rank in a fight.",
      "Look editor: picking another group size updates the preview at once, colour changes reach your frames once you stop picking (as the sliders do), and the colour picker closes with the editor.",
      "Settings: the Profiles list always shows the profile in use, the search highlight goes round the whole setting and its list closes when you move away, a click with no spell says \"Pick a spell\", the Auras page counts the frames really shown, menus widen for long names, shared profile strings say which HealAssist version made them, and the Clicks page's \"Rank zones\" tick box no longer runs past the window's edge.",
      "Heal-over-time timers could stay missing after a /reload inside a dungeon - they show again.",
      "A shared profile string with odd values (a frame size of 0, a broken hover-key list) can no longer break your frames or the settings window; if one settings page can't be built, the others still open.",
      "When your own copy of a spell becomes built in, or you remove one of your spells, the raid hover keys on it follow (they kept the old spell's code).",
      "Raid group frames now have their raid size already while you're in a party, so a raid formed during a fight doesn't show overlapping groups.",
      "Ranks switched off for tanks are now also skipped by the raid click areas, hover keys and letter badges on a tank's frame.",
      "Cure buttons fit on small raid frames, and cure icons made bigger in the look editor no longer overlap on EllesmereUI's frames. Rank marks and the health text are placed right from the first moment.",
    },
  },
  { v = "1.1.1",
    fixed = {
      "No more lag when a druid changes form: HealAssist only redoes its frames when your spells really changed, and the round corners only when a frame's size changed.",
    },
  },
  { v = "1.1.0",
    changed = {
      "HealAssist is out of beta: this is its first full release.",
      "Using HealAssist on EllesmereUI's frames is no longer a test feature (Frames tab, \"Use on EllesmereUI's frames\").",
    },
  },
  { v = "1.0.5",
    added = {
      "Every HealAssist window now has Questicus' look: its window, buttons, tick boxes, sliders and dropdowns, and the settings sections down the left with the search box on top. With Questicus installed it takes Questicus' colours, corners and font, and follows them when you change them there. The healing frames keep their own look. Windows move by their title bar, as in Questicus.",
      "Out of range or out of line of sight: HealAssist's frames fade and show OOR or LOS in red in the middle, so you know which it is. Line of sight shows for a few seconds after a heal you click fails with \"not in line of sight\" (the game doesn't tell addons otherwise). Frames tab: \"Red OOR / LOS text in the middle\".",
      "Edit the look (Frames tab or /healassist edit): click any part of the frames in a big preview - name, health text, role icon, timers, debuff icons, each cure button on its own, OOR / LOS and more - then drag it, size it, fade it, hide it, colour it or show it only in or out of a fight. Party frames and raids of 10, 20 and 40 each keep their own changes (a raid size uses the party's until you change it). With HealAssist on EllesmereUI's frames, a switch edits the cure buttons on their frames separately.",
      "Round corners for the frames, bars and icons: Frames tab, Corner roundness (0-12, 5 to start). When CollectiveUI sets one roundness for all its addons, that one is used.",
      "Profiles (new Profiles tab): save whole setups, switch between them, let them switch by themselves with the group size (solo or party, raid up to 10, 20 or 40), and share one as a text string - export what you choose, import with a preview of what it holds.",
      "Tank steps: tanks can get their own rank steps (Ranks tab, \"Steps for: Tanks\"), used on the frames of tanks - their tank role, the raid's Main Tank, or names on your list (also \"treat as tank\" in the right-click menu). Their rank marks show blue.",
      "Cure buttons on EllesmereUI's frames (with \"Use on EllesmereUI's frames\" on): beside their frames, or inside the bottom-right corner of their health bar with their whole frame lighting up in the debuff's colour (\"Edge\") - chosen separately for a party and raids of 10, 20 and 40 (Auras tab, \"On EllesmereUI\"). They follow the person when EllesmereUI moves people around.",
    },
    fixed = {
      "A click on a dead person's frame now casts the highest rank of your revive you know (it took Rank 1); druids get the highest Rebirth whose seed is in their bags.",
      "Group frames after the first one stayed white with no name (and test mode broke) - fixed. A frame that can't be drawn no longer stops the others.",
    },
  },
  { v = "1.0.4",
    added = {
      "Every healing spell of your class is built in, shown only to that class: Power Word: Shield, Penance, Prayer of Mending, Lay on Hands, Holy Shock, Light's Vigil, Beacon of Light, Earth Shield, Swiftmend, Lifebloom, Nourish (talent and WoW Forever spells appear once you know them).",
      "Weakened Soul marker for priests: a red-ringed icon with the time left on anyone who has it, drawn by the game - also in combat. Power Word: Shield and Earth Shield show with the heal-over-time timers.",
      "Adding your own spells is easier to find: a \"+ Add a spell...\" button on the Clicks tab, and at the bottom of every spell menu.",
      "Experimental: your HealAssist clicks, rank areas and rank marks on EllesmereUI's raid and party frames, and other raid frames that hand their clicks over the way Clique works (Frames tab, \"Use on EllesmereUI's frames\" - EllesmereUI's own click-casting must be off).",
    },
  },
  { v = "1.0.3",
    added = {
      "Layout mode (Frames tab or /healassist layout): move your frames on a grid like EverArrow - each raid group is its own block, Ctrl or Shift + click picks several to drag together, and the party, 10, 20 and 40 sizes each keep their own layout, picked by your group size. It replaces Lock the frames and the drag bar.",
      "Tanks at the top and healers at the bottom of every group - or the whole raid in one sorted list, or off (Frames tab, Sort).",
      "Group names above each raid group, and you can give each group your own nickname (Raid tab).",
      "Out of combat: keep the frames shown, fade them or hide them until a fight starts (Frames tab).",
    },
    fixed = {
      "Alt + left click targets again, and so do the other target and menu clicks besides a plain left click (Ctrl + left click, right-click menus, raid hover keys) - the game had started ignoring them on frames.",
      "The debuff tint on the health bar is really see-through now: it stayed solid whatever Bar tint strength was set to.",
    },
  },
  { v = "1.0.2",
    added = {
      "Heal-over-time timers: Riptide, Renew, Prayer of Mending, Rejuvenation, Regrowth and Wild Growth show on each frame as a small icon with the seconds left - yours or everyone's, also in combat. Settings on the new Auras tab, and /healassist hots checks what your target has. Riptide and Wild Growth can also be put on your clicks.",
      "Raid mode: smaller frames in group columns when you're in a raid (or always, or never), with four ways to pick a rank that you can mix freely - three click areas (heavy, medium, light), hover a frame and press 1-5, a magnifier that pops up a full-size frame with all the rank zones, and letter badges (S, C, L) that say which click fits. Settings on the new Raid tab, and the heal-over-time icons get their own corner and size for raid frames.",
      "Role icons: a tank, healer or damage icon in the top-left corner of each frame (main tank / main assist in raids without roles), also where the game keeps roles hidden from addons. Switch it off on the Frames tab.",
      "Debuff icons: up to 3 debuffs in the bottom-left corner of each frame with the time left, each bordered in its type's colour (Magic blue, Curse purple, Poison green, Disease brown) - also in combat. On the Auras tab.",
      "Click to revive: any click on a dead person's frame casts your revive (Ancestral Spirit, Resurrection, Redemption or Rebirth) - any button or modifier except Alt + left click, also in combat. Switch it off on the Frames tab.",
      "Search box at the top of the settings window: type a word (\"range\", \"role\", \"debuff\"...) and click a result to jump straight to that setting.",
      "Ranks tab: switch single ranks off - for example only use Ranks 3, 5 and 8. A switched-off rank disappears from the rank bar, its part of the health bar goes to the next rank down, and Max / set-rank clicks skip it.",
      "Hold Shift with the mouse over a frame to see who your group heal could reach from that person: they glow green, also in combat. Chain Heal shows its first and second jumps, Wild Growth everyone around them (both in the open world - the game hides positions in dungeons and raids), Prayer of Healing your party group in range of you (everywhere). Jump distance and on / off on the Frames tab.",
    },
    changed = {
      "A debuff no longer hides the health: the bar gets a faint tint plus a border in the debuff's colour, so you can still see how much health is left. Bar tint strength on the Auras tab (0% = border only).",
      "Smart heal and Auto heal are gone - they guessed the rank from the person's health, which the game hides in combat. Those clicks are now \"Rank by where you click\": click where the green bar ends and that part of the bar casts its rank, also in combat. The Group heal tab is gone with them.",
      "Hovering a click area on a frame shows its edges much more clearly: a thicker gold line on both sides, easy to see on small raid frames.",
      "The minimap button shows HealAssist's own icon.",
      "Alt + left click always targets the person now (it can't be changed on the Clicks tab). The rank ladder uses Shift and Ctrl + left click for two ranks, with plain left click casting the rank by where you click on the bar.",
      "The rank badge (R#) on the frames is gone - the game hides health in combat, so it couldn't follow there. The rank marks on the bar stay, and raid frames can still show letter badges.",
    },
  },
  { v = "1.0.1",
    added = {
      "Classes without heals: a class with a cure (Mage) gets decurse frames - left-click someone to remove a curse, the bar shows the debuff's colour and the cure button lights up. Classes with no heals or cures (Warrior, Rogue, Hunter, Warlock) have HealAssist switched off.",
    },
    fixed = {
      "Debuff colours work again: a poisoned, diseased or cursed person's bar now turns that colour and the right cure button lights up - also in combat and in raids.",
      "Less lag and stutter: switching specs no longer freezes the game for a moment, and the frames make much less work for the game while they update.",
    },
  },
  { v = "1.0.0",
    added = {
      "HealAssist on its own: the healing frames now come as their own addon. Type /healassist or click the minimap button.",
      "Click casting on group frames: every mouse button with Shift, Ctrl or Alt can cast a heal, a fixed rank, the best rank, a group heal, target or open the menu.",
      "Rank gauging: drag the pins on the rank bar to choose which rank to cast for how much health someone is missing.",
      "Rank zones: click along a health bar to cast the rank that fits that much health - also in combat.",
      "Cure buttons next to every frame, and debuffs you can remove colour the bar and light up the right button, also in combat.",
      "Test mode (right-click the minimap button) shows a made-up group so you can try every setting.",
      "A \"What's new\" window after each update, and a message when someone in your guild or group has a newer HealAssist.",
    },
  },
}
