-- HealAssist: HealBot-style healing frames with click casting and rank click areas.
--   * one frame per group member (party and raid), click a frame to heal that person
--   * every mouse button + Shift / Ctrl / Alt can be bound: "rank by where you click",
--     a fixed rank, the max rank, target, or the unit menu (Alt + left click always targets)
--   * rank by where you click: the health bar is cut into one click area per rank (your
--     own steps per spell, Ranks tab); clicking where the green bar ends casts that
--     area's rank - also in combat. Ranks can be switched off (only use 3, 5 and 8 ...).
-- What the game allows: an addon may only change what a click casts OUT of combat, and
-- WoW Forever hides health from addon code. r47 removed every health-based rank guess
-- (the old smart / auto heals, the group-heal switch, the live rank): the rank always
-- comes from where you click; a click outside the bar areas casts your chosen fallback.
-- The same file runs in two homes: inside Command Center (CommandCenter\HealAssist.lua)
-- and as the standalone HealAssist addon (HealAssist\HealAssist.lua, with Host.lua and UI.lua
-- giving it what Command Center normally provides). When both are installed the
-- standalone copy steps aside (S.yield) so the frames never show twice.
local _, S = ...
if S.yield then return end
local REV = 73
if S.ModuleRev then S:ModuleRev("HealAssist", REV) end
S.HEALASSIST_REV = REV
local CMD = S.HA_CMD or "/ccenter heal"     -- slash command shown in texts
local UI = S.UI

local WHITE = "Interface\\Buttons\\WHITE8x8"
local BACKDROP_T = BackdropTemplateMixin and "BackdropTemplate" or nil
local floor, max, min, ceil = math.floor, math.max, math.min, math.ceil

local isSecret = issecretvalue or function() return false end
local function sec(a, b, c, d) return isSecret(a) or isSecret(b) or isSecret(c) or isSecret(d) end
local function try(fn, ...)
  if not fn then return end
  local ok, a, b, c, d, e = pcall(fn, ...)
  if ok then return a, b, c, d, e end
end
local function bool(v) if isSecret(v) then return false end return v and true or false end
local function combat() return InCombatLockdown and InCombatLockdown() end
local function G() return S.db.global end
local function myClass() local _, c = UnitClass("player"); return c or "UNKNOWN" end
local function C(t) return t[1], t[2], t[3], t[4] or 1 end

---------------------------------------------------------------------------
-- Healing spells (classic rank spell IDs; Forever extras are found in the spellbook)
---------------------------------------------------------------------------
local SPELLS = {
  HW    = { class = "SHAMAN",  name = "Healing Wave",        ids = { 331, 332, 547, 913, 939, 959, 8005, 10395, 10396, 25357 } },
  LHW   = { class = "SHAMAN",  name = "Lesser Healing Wave", ids = { 8004, 8008, 8010, 10466, 10467, 10468 } },
  CH    = { class = "SHAMAN",  name = "Chain Heal",          ids = { 1064, 10622, 10623 }, group = "chain", jumps = 3 },
  RT    = { class = "SHAMAN",  name = "Riptide",             hot = true, ids = { 408521, 1239242, 1239243 } },     -- WoW Forever (rank 1 = the rune id; your spellbook shows 1=408521, 2=1239242)
  LH    = { class = "PRIEST",  name = "Lesser Heal",         ids = { 2050, 2052, 2053 } },
  HEAL  = { class = "PRIEST",  name = "Heal",                ids = { 2054, 2055, 6063, 6064 } },
  GH    = { class = "PRIEST",  name = "Greater Heal",        ids = { 2060, 10963, 10964, 10965, 25314 } },
  FH    = { class = "PRIEST",  name = "Flash Heal",          ids = { 2061, 9472, 9473, 9474, 10915, 10916, 10917 } },
  RENEW = { class = "PRIEST",  name = "Renew",               hot = true, ids = { 139, 6074, 6075, 6076, 6077, 6078, 10927, 10928, 10929, 25315 } },
  POH   = { class = "PRIEST",  name = "Prayer of Healing",   ids = { 596, 996, 10960, 10961, 25316 }, group = "party", jumps = 5 },
  HT    = { class = "DRUID",   name = "Healing Touch",       ids = { 5185, 5186, 5187, 5188, 5189, 6778, 8903, 9758, 9888, 9889, 25297 } },
  RG    = { class = "DRUID",   name = "Regrowth",            hot = true, ids = { 8936, 8938, 8939, 8940, 8941, 9750, 9856, 9857, 9858 } },
  WG    = { class = "DRUID",   name = "Wild Growth",         hot = true, ids = { 408120, 1238214, 1238215 } },     -- WoW Forever (rank 1 = the rune id, as EllesmereUI's presets)
  REJ   = { class = "DRUID",   name = "Rejuvenation",        hot = true, ids = { 774, 1058, 1430, 2090, 2091, 3627, 8910, 9839, 9840, 9841, 25299 } },
  HL    = { class = "PALADIN", name = "Holy Light",          ids = { 635, 639, 647, 1026, 1042, 3472, 10328, 10329, 25292 } },
  FOL   = { class = "PALADIN", name = "Flash of Light",      ids = { 19750, 19939, 19940, 19941, 19942, 19943 } },
  -- r52: every class's healing spells built in (user: "make all class base healing spells added by default, but
  -- only show them to the respective class"). aura = its buff shows with the timers (not a heal over time);
  -- maybe = talent / WoW Forever spell: listed only once you know it; byName = WoW Forever's own ids are
  -- found in your spellbook by name (ranks "Rank N" when it lists them). Prayer of Mending / Light's Vigil's
  -- timers are their buffs' ids (HOT_AURAS), not the casts'.
  PWS   = { class = "PRIEST",  name = "Power Word: Shield",  aura = true, ids = { 17, 592, 600, 3747, 6065, 6066, 10898, 10899, 10900, 10901 } },
  PEN   = { class = "PRIEST",  name = "Penance",             maybe = true, byName = true, ids = { 402174, 1240720, 1240721 } },   -- r66: WoW Forever's ranks (Wowhead Forever)
  BH    = { class = "PRIEST",  name = "Binding Heal",        maybe = true, byName = true, ids = { 1240770, 1240771, 1240772, 1240773, 1240774 } },   -- r66: WoW Forever (L32-56), you + your target
  POM   = { class = "PRIEST",  name = "Prayer of Mending",   maybe = true, byName = true,       ids = { 401859, 1240826, 1240827 } },
  HS    = { class = "PALADIN", name = "Holy Shock",          maybe = true, ids = { 20473, 20929, 20930 } },
  LOH   = { class = "PALADIN", name = "Lay on Hands",        ids = { 633, 2800, 10310 } },
  LV    = { class = "PALADIN", name = "Light's Vigil",       maybe = true, byName = true,       ids = { 1310911, 1311590, 1311595 } },   -- r66: the casts (the buffs are in HOT_AURAS)
  BOL   = { class = "PALADIN", name = "Beacon of Light",     maybe = true, aura = true, byName = true, ids = {} },
  ES    = { class = "SHAMAN",  name = "Earth Shield",        maybe = true, aura = true, byName = true, ids = { 974 } },
  SWM   = { class = "DRUID",   name = "Swiftmend",           maybe = true, ids = { 18562 } },
  LB    = { class = "DRUID",   name = "Lifebloom",           maybe = true, hot = true, byName = true, ids = {} },
  NOU   = { class = "DRUID",   name = "Nourish",             maybe = true, byName = true, ids = {} },
}
local ORDER = { "HW", "LHW", "CH", "RT", "ES", "GH", "HEAL", "LH", "FH", "RENEW", "POH", "PWS", "PEN", "BH", "POM", "HT", "RG", "REJ", "WG", "LB", "SWM", "NOU",
  "HL", "FOL", "HS", "LOH", "LV", "BOL" }
-- auras that heal over time but aren't a spell above (other spell IDs of the same effect):
-- Riptide / Wild Growth's Season of Discovery IDs, Prayer of Mending's buff on its target (Forever + SoD)
local HOT_AURAS = { 408521, 408120, 1240848, 1240849, 401877,
  -- every rank of the others' heals over time (another healer's show with "everyone's"); lists as in EllesmereUI's presets
  139, 6074, 6075, 6076, 6077, 6078, 10927, 10928, 10929, 25315,                   -- Renew
  425268, 425269, 425270, 425271, 425272, 425273, 425274, 425275, 425276, 425277,   -- Renew (WoW Forever's second ranks)
  774, 1058, 1430, 2090, 2091, 3627, 8910, 9839, 9840, 9841, 25299,                -- Rejuvenation
  8936, 8938, 8939, 8940, 8941, 9750, 9856, 9857, 9858,                            -- Regrowth
  1239242, 1239243, 1238214, 1238215,                                              -- Riptide / Wild Growth ranks
  1310909, 1311593, 1311597 }                                                      -- Light's Vigil (Paladin)
S.HEALASSIST_SPELLS = SPELLS

-- custom spells (any class) live in SPELLS too, keyed "X<spellID>", custom = true
local syncCustom, customKeys, customSynced = nil, {}, false
-- r52: S.HARK.off[key] = a "maybe" spell you don't know (left out of the menus); all = true: every key of your class
S.HARK = { off = {} }
local function classKeys(all)
  if syncCustom and not customSynced then syncCustom() end
  if not all and S.HARK.ensure then S.HARK.ensure() end
  local out, cls, off = {}, myClass(), S.HARK.off
  for _, k in ipairs(ORDER) do if SPELLS[k].class == cls and (all or not off[k]) then out[#out + 1] = k end end
  for _, k in ipairs(customKeys) do if SPELLS[k] then out[#out + 1] = k end end
  return out
end

-- what HealAssist does for this class:
--   "heal" - the class has heals (built in or added on the Clicks tab's "+ Add a spell...")
--   "cure" - no heals, but the class has a built-in cure (Mage: Remove Lesser Curse): the
--            frames become decurse frames - left click cures, cure buttons + debuff colours
--   "off"  - no heals and no cures (Warrior, Rogue, Hunter, Warlock): no frames
local function classMode()
  if #classKeys() > 0 then return "heal" end
  local d = S.HEALASSIST_DISPELS
  if d and d[myClass()] then return "cure" end
  return "off"
end
S.HealAssistMode = classMode

local function spellName(id)
  if C_Spell and C_Spell.GetSpellName then local n = try(C_Spell.GetSpellName, id); if type(n) == "string" then return n end end
  if C_Spell and C_Spell.GetSpellInfo then local t = try(C_Spell.GetSpellInfo, id); if type(t) == "table" and t.name then return t.name end end
  if GetSpellInfo then local n = try(GetSpellInfo, id); if type(n) == "string" then return n end end
end
local function spellIcon(id)
  if C_Spell and C_Spell.GetSpellTexture then local t = try(C_Spell.GetSpellTexture, id); if t then return t end end
  if GetSpellTexture then local t = try(GetSpellTexture, id); if t then return t end end
  return 134400
end
local function knownID(id)
  if IsPlayerSpell and bool(try(IsPlayerSpell, id)) then return true end
  if IsSpellKnown and bool(try(IsSpellKnown, id)) then return true end
  return false
end

-- spellbook: { [lower name] = { [rank] = spellID } } for spells with "Rank N"
local function rankOf(sub, id)
  local r = type(sub) == "string" and tonumber(sub:match("(%d+)")) or nil
  if not r and id then
    local s = (C_Spell and C_Spell.GetSpellSubtext and try(C_Spell.GetSpellSubtext, id)) or (GetSpellSubtext and try(GetSpellSubtext, id))
    if type(s) == "string" then r = tonumber(s:match("(%d+)")) end
  end
  return r
end
local function scanBook()
  local out = {}
  local function add(name, sub, id)
    if type(name) ~= "string" or type(id) ~= "number" or isSecret(name) then return end
    local r = rankOf(sub, id)
    if r then local t = out[name:lower()] or {}; out[name:lower()] = t; t[r] = id end
  end
  if C_SpellBook and C_SpellBook.GetNumSpellBookSkillLines then
    local bank = (Enum and Enum.SpellBookSpellBank and Enum.SpellBookSpellBank.Player) or 0
    local n = try(C_SpellBook.GetNumSpellBookSkillLines) or 0
    for i = 1, n do
      local info = try(C_SpellBook.GetSpellBookSkillLineInfo, i)
      if type(info) == "table" and info.itemIndexOffset and info.numSpellBookItems then
        for j = info.itemIndexOffset + 1, info.itemIndexOffset + info.numSpellBookItems do
          local it = try(C_SpellBook.GetSpellBookItemInfo, j, bank)
          local nm, sub = try(C_SpellBook.GetSpellBookItemName, j, bank)
          if type(it) == "table" then add(nm or it.name, sub or it.subName, it.spellID or it.actionID) end
        end
      end
    end
  elseif GetNumSpellTabs and GetSpellTabInfo and GetSpellBookItemName then
    local book = BOOKTYPE_SPELL or "spell"
    for i = 1, (try(GetNumSpellTabs) or 0) do
      local _, _, off, num = try(GetSpellTabInfo, i)
      for j = (off or 0) + 1, (off or 0) + (num or 0) do
        local nm, sub = try(GetSpellBookItemName, j, book)
        local _, id = try(GetSpellBookItemInfo, j, book)
        add(nm, sub, id)
      end
    end
  end
  return out
end

-- ranks you know: rankCache[key] = { name, byRank = { [r] = id }, list = { r... sorted }, max }
-- r47: list / max leave out the ranks switched off on the Ranks tab (all = every known rank);
-- byRank keeps them all (the cast check still knows their spell IDs)
local rankCache
local rankOff = function() return nil end        -- set once the settings exist (below spellCfg)
local function buildRanks()
  rankCache = {}
  S.HAResCache = nil                     -- r63: the revive's rank is worked out again too
  S.HealAssistHotDirty = true            -- the heal-over-time spell list follows the ranks
  local book = scanBook()
  local off = {}
  S.HARK.off = off
  for _, key in ipairs(classKeys(true)) do
    local sp = SPELLS[key]
    local name = spellName(sp.ids[1] or sp.baseID) or sp.name
    local by = {}
    for r, id in ipairs(sp.ids) do if knownID(id) then by[r] = id end end
    local b = book[name:lower()] or book[sp.name:lower()]
    if b then for r, id in pairs(b) do by[r] = id end end
    local unranked = false
    if sp.custom and next(by) == nil and sp.baseID then
      -- a spell without ranks (Cleanse, Power Word: Shield...) or one the spellbook lists without "Rank N"
      by[1] = sp.baseID; unranked = true
    end
    if sp.byName and next(by) == nil then
      -- r52: a WoW Forever spell the spellbook lists without "Rank N": the game finds its id by name
      local id
      if C_Spell and C_Spell.GetSpellInfo then local t = try(C_Spell.GetSpellInfo, sp.name); if type(t) == "table" then id = t.spellID end end
      if not id and GetSpellInfo then
        local ok, _, _, _, _, _, _, sid = pcall(GetSpellInfo, sp.name)
        if ok then id = sid end
      end
      if type(id) == "number" and not isSecret(id) and knownID(id) then by[1] = id; unranked = true end
    end
    if sp.maybe and next(by) == nil then off[key] = true end
    local list = {}
    for r in pairs(by) do list[#list + 1] = r end
    table.sort(list)
    local all, offR = list, rankOff(key)        -- r66: (was "off", which hid the hidden-spells set above)
    if offR then
      local use = {}
      for _, r in ipairs(all) do if not offR[r] then use[#use + 1] = r end end
      if #use > 0 then list = use end           -- every rank off: ignore the switches (never "not learned")
    end
    -- r66: bookRanked = the spellbook gave "Rank N" for it (casting "Name(Rank N)" only works then)
    rankCache[key] = { name = name, byRank = by, list = list, all = all, max = list[#list], unranked = unranked, bookRanked = b ~= nil,
      icon = spellIcon(by[list[#list] or 0] or sp.ids[1] or sp.baseID) }
  end
end
local function ranks(key)
  if not rankCache then buildRanks() end
  return rankCache[key]
end
S.HARK.ensure = function() if not rankCache then buildRanks() end end
local function knownKey(key) local R = ranks(key); return R and R.max ~= nil end
local function sname(key) local R = ranks(key); return (R and R.name) or (SPELLS[key] and SPELLS[key].name) or tostring(key) end
local function topRank(key)        -- highest rank there is (switched-off ranks count: their chip / pin must stay)
  local R = ranks(key); local n = SPELLS[key] and #SPELLS[key].ids or 0
  local all = R and R.all
  return max(n, (all and all[#all]) or (R and R.max) or 0)
end

---------------------------------------------------------------------------
-- Settings
---------------------------------------------------------------------------
local MODS = { "", "shift", "ctrl", "alt" }
local MODLABEL = { [""] = "", shift = "Shift-", ctrl = "Ctrl-", alt = "Alt-" }
local BTNLABEL = { "Left", "Right", "Middle", "Button 4", "Button 5" }
local BTNSHORT = { "L", "R", "M", "B4", "B5" }
local function bindKey(mod, btn) return mod .. "|" .. btn end
local function bindLabel(mod, btn) return MODLABEL[mod] .. BTNLABEL[btn] end
-- r45: Alt + left click always targets the person (user: "Reserve alt left click to target the player").
-- Not rebindable, the rank ladder leaves it alone and a click on a dead person still targets them.
local RESERVED = { ["alt|1"] = "target" }
local function bindShort(mod, btn) return MODLABEL[mod] .. BTNSHORT[btn] end

local LOOK = {
  on = true, solo = true, w = 92, h = 40, perCol = 5, spacing = 4, scale = 1, orient = "cols",
  marks = true, markNums = false, badge = false, combatBadge = false,
  rangeFade = true, rangeAlpha = 0.4, rangeText = true, classColor = true, castBy = "id", at = nil, healthText = "percent", selfTest = false, zones = true,
  dispel = "right", dispelSize = 16, dispelColor = true, dispelText = true, dispelMine = true, dispelIdle = 0.3, dispelEngine = true, dispelWash = 0.15, rankRange = 50, hots = true, hotWho = "mine", hotSize = 14, hotMax = 3, hotPos = "TOPLEFT", roles = true, roleSize = 16, debuffs = true, debuffSize = 14, debuffMax = 3, deadRes = true,
  reach = true, reachCH = 12.5, reachWG = 43.5,   -- r66: Forever's Wild Growth reaches 43.5 yd from its target
  soul = true, eui = false, round = 5, euiCure = "beside",
  sortScope = "group", combatVis = "off", fadeAlpha = 0.35, groupLabels = true, lgrid = true, lsnap = true, lgridSize = 16,
}

local function defaultBinds(cls)
  local function first(list) for _, k in ipairs(list) do if knownKey(k) then return k end end return list[1] end
  local b = {}
  if cls == "SHAMAN" then
    b["|1"] = { kind = "smart", key = "HW" }; b["|2"] = { kind = "smart", key = "LHW" }
    b["shift|1"] = { kind = "max", key = "HW" }; b["shift|2"] = { kind = "smart", key = "CH" }
  elseif cls == "PRIEST" then
    b["|1"] = { kind = "smart", key = first({ "GH", "HEAL", "LH" }) }; b["|2"] = { kind = "smart", key = first({ "FH", "LH" }) }
    b["shift|1"] = { kind = "smart", key = "RENEW" }; b["shift|2"] = { kind = "smart", key = "POH" }
  elseif cls == "DRUID" then
    b["|1"] = { kind = "smart", key = "HT" }; b["|2"] = { kind = "smart", key = "RG" }; b["shift|1"] = { kind = "smart", key = "REJ" }
  elseif cls == "PALADIN" then
    b["|1"] = { kind = "smart", key = "HL" }; b["|2"] = { kind = "smart", key = "FOL" }; b["shift|1"] = { kind = "max", key = "HL" }
  else
    local cures = S.HEALASSIST_DISPELS and S.HEALASSIST_DISPELS[cls]
    if cures and cures[1] then          -- no heals: decurse frames (left click = the first cure)
      b["|1"] = { kind = "cure", cure = cures[1].name }
      b["|2"] = cures[2] and { kind = "cure", cure = cures[2].name } or { kind = "menu" }
      b["shift|1"] = { kind = "target" }
    else
      b["|1"] = { kind = "target" }; b["|2"] = { kind = "menu" }
    end
  end
  b["ctrl|1"] = { kind = "target" }; b["ctrl|2"] = { kind = "menu" }
  for k, kind in pairs(RESERVED) do b[k] = { kind = kind } end
  return b
end
-- the defaults before cure mode existed (no-heal classes): only target / menu clicks
local function oldPlainBinds(binds)
  local n = 0
  for k, v in pairs(binds) do
    if type(v) == "table" and v.kind ~= "none" and not RESERVED[k] then
      n = n + 1
      local want = (k == "|1" or k == "ctrl|1") and "target" or ((k == "|2" or k == "ctrl|2") and "menu" or nil)
      if v.kind ~= want then return false end
    end
  end
  return n == 4
end

-- r57: profiles (user 2026-12-28: "build a profile system with import export"; switching by group size).
-- A profile = { look = {...}, classes = {...} }, kept in healAssist.profiles. The one in use is ALSO
-- reachable as healAssist.look / .classes (the same tables), so every other part of HealAssist keeps
-- reading store().look / store().classes as before. The saved file writes it twice (WoW doesn't keep
-- shared tables); on the next load the copy in look / classes is taken as the newest (so an older
-- HealAssist, which only knows look / classes, still reads and keeps the settings in use).
do
local P = { ready = nil }
S.HAP = P
local floor = math.floor
local function secret(v) return issecretvalue and issecretvalue(v) or false end
local function inFight() return InCombatLockdown and InCombatLockdown() and true or false end
function P.me()
  local n = UnitName and UnitName("player")
  local r = GetRealmName and GetRealmName()
  if type(n) ~= "string" or n == "" or secret(n) then return nil end
  if type(r) ~= "string" or secret(r) then r = "?" end
  return n .. "-" .. r
end
function P.copy(v, depth)
  depth = depth or 0
  if type(v) ~= "table" then return v end
  if depth > 30 then return {} end
  local o = {}
  for k, x in pairs(v) do o[k] = P.copy(x, depth + 1) end
  return o
end
local function fix(p)
  if type(p) ~= "table" then p = {} end
  if type(p.look) ~= "table" then p.look = {} end
  if type(p.classes) ~= "table" then p.classes = {} end
  return p
end
P.fix = fix
-- r66: the first n letters of a text (UTF-8 safe: a letter is never cut in half), as RAID.name does
function P.cut(t, n)
  if type(t) ~= "string" then return t end
  local out, c = {}, 0
  for ch in t:gmatch("[%z\1-\127\194-\244][\128-\191]*") do
    c = c + 1
    if c > n then break end
    out[c] = ch
  end
  return table.concat(out)
end
function P.letters(t) local c = 0; for _ in t:gmatch("[%z\1-\127\194-\244][\128-\191]*") do c = c + 1 end return c end
-- once per session: profiles set up, the one in use pointed at by h.look / h.classes
function P.init(h)
  if P.ready == h then
    local p = h.profiles[h.profLoaded]
    if p then h.look, h.classes = p.look, p.classes end     -- (keeps them pointed at the profile in use)
    return
  end
  if type(h.profiles) ~= "table" then h.profiles = {} end
  local pr = h.profiles
  for k, p in pairs(pr) do if type(k) ~= "string" or k == "" then pr[k] = nil else pr[k] = fix(p) end end
  local cur = (type(h.profLoaded) == "string" and pr[h.profLoaded]) and h.profLoaded or nil
  if not cur then
    local cp = { look = type(h.look) == "table" and h.look or nil, classes = type(h.classes) == "table" and h.classes or nil }
    if not pr.Default then
      -- first time with profiles: the settings as they are become "Default"
      cur = "Default"
      pr[cur] = fix(cp)
    elseif cp.look or cp.classes then
      -- the profile in use went missing: its settings are kept as a profile of their own (Default stays)
      cur = "Recovered"
      local i = 1
      while pr[cur] do i = i + 1; cur = "Recovered " .. i end
      pr[cur] = fix(cp)
    else
      cur = "Default"
    end
  else
    if type(h.look) == "table" then pr[cur].look = h.look end
    if type(h.classes) == "table" then pr[cur].classes = h.classes end
  end
  if not pr.Default then pr.Default = fix({}) end
  h.profLoaded = cur
  if type(h.profChar) ~= "table" then h.profChar = {} end
  if type(h.profAuto) ~= "table" then h.profAuto = {} end
  if type(h.tanks) ~= "table" then h.tanks = {} end
  if type(h.tankIds) ~= "table" then h.tankIds = {} end     -- r67: [player id] = name key (marks that work where names are hidden)
  if type(h.roleSeen) ~= "table" then h.roleSeen = {} end   -- r67: [player id or name key] = { role, time } the game showed
  h.look, h.classes = pr[cur].look, pr[cur].classes
  P.ready, P.h = h, h
  P.claim()
  local w = P.want()
  if w and w ~= cur then P.point(w) end                    -- (nothing is built yet: just point at it)
end
-- this character's own profile (a new character starts on Default)
function P.claim()
  local h, me = P.h, P.me()
  if not h or not me then return end
  local c = h.profChar[me]
  if type(c) ~= "string" or not h.profiles[c] then h.profChar[me] = "Default" end
end
function P.auto()
  local h, me = P.h, P.me()
  if not h or not me then return nil end
  local a = h.profAuto[me]
  if type(a) ~= "table" then a = {}; h.profAuto[me] = a end
  return a
end
-- the group-size key used by the layouts: "5" (solo / party), "10", "20", "40"
function P.size()
  if S.HAG and S.HAG.sizeKey then local ok, k = pcall(S.HAG.sizeKey); if ok and k then return k end end
  return "5"
end
-- r58: the cure-button style on EllesmereUI's frames for the group you're in (user: "they can choose which
-- style of cure in each size of group separately"): look.euiCureBy["5"|"10"|"20"|"40"], else look.euiCure
function P.euiCure(key)
  local l = P.h and P.h.look
  if type(l) ~= "table" then return "beside" end
  local by = l.euiCureBy
  local v = type(by) == "table" and by[key or P.size()] or nil
  if v ~= "beside" and v ~= "edge" and v ~= "off" then v = l.euiCure end
  if v ~= "beside" and v ~= "edge" and v ~= "off" then v = "beside" end
  return v
end
-- the profile this character should be on now
function P.want()
  local h, me = P.h, P.me()
  if not h then return nil end
  local a = me and h.profAuto[me]
  if type(a) == "table" and a.on then
    local n = a[P.size()]
    if type(n) == "string" and h.profiles[n] then return n end
  end
  local c = me and h.profChar[me]
  if type(c) == "string" and h.profiles[c] then return c end
  return h.profiles[h.profLoaded] and h.profLoaded or "Default"
end
function P.point(name)
  local h = P.h
  local p = h.profiles[name]
  h.profLoaded = name
  h.look, h.classes = p.look, p.classes
  P.gen = (P.gen or 0) + 1
end
-- switch now (out of a fight); in a fight it happens once the fight is over. Returns true when done now
function P.switch(name)
  local h = P.h
  if not h or type(name) ~= "string" or not h.profiles[name] then return false end
  if name == h.profLoaded then return true end
  if inFight() then P.pending = true; return false end
  P.point(name)
  if P.applied then local ok, err = pcall(P.applied); if not ok and S.HANoteErr then pcall(S.HANoteErr, err) end end
  return true
end
function P.check()
  if not P.h then return end
  if inFight() then P.pending = true return end
  P.pending = nil
  P.claim()
  local w = P.want()
  if w and w ~= P.h.profLoaded then P.switch(w) end
end
-- this character picks a profile (the switch-by-itself rules still win where one is set)
function P.use(name)
  local h, me = P.h, P.me()
  if not h or not me or not h.profiles[name] then return false end
  h.profChar[me] = name
  P.check()
  return true
end
function P.names()
  local out = {}
  for k in pairs(P.h and P.h.profiles or {}) do if k ~= "Default" then out[#out + 1] = k end end
  table.sort(out, function(a, b) return a:lower() < b:lower() end)
  table.insert(out, 1, "Default")
  return out
end
-- a name typed by the player: trimmed, 1-32 letters, no "|" (colour codes) - nil + why when not usable
function P.okName(n, except)
  if type(n) ~= "string" then return nil, "no name" end
  n = n:gsub("^%s+", ""):gsub("%s+$", ""):gsub("|", "")
  if n == "" then return nil, "no name" end
  if P.letters(n) > 32 then return nil, "too long (32 letters at most)" end   -- r66: letters, not bytes
  if P.h.profiles[n] and n ~= except then return nil, "a profile with that name exists" end
  return n
end
-- a free name like "Raid healing 2"
function P.freeName(base)
  base = (type(base) == "string" and base ~= "") and P.cut(base, 28) or "Profile"
  if not P.h.profiles[base] then return base end
  for i = 2, 99 do local n = base .. " " .. i; if not P.h.profiles[n] then return n end end
  return base .. " " .. tostring(floor((GetTime and GetTime() or 0) % 10000))
end
function P.new(name, copyOf)
  local n, why = P.okName(name)
  if not n then return nil, why end
  local src = copyOf and P.h.profiles[copyOf]
  P.h.profiles[n] = src and fix(P.copy(src)) or fix({})
  return n
end
function P.rename(old, new)
  local h = P.h
  if old == "Default" then return nil, "Default keeps its name" end
  if not h.profiles[old] then return nil, "no such profile" end
  local n, why = P.okName(new, old)
  if not n then return nil, why end
  if n == old then return n end
  h.profiles[n], h.profiles[old] = h.profiles[old], nil
  if h.profLoaded == old then h.profLoaded = n end
  for k, v in pairs(h.profChar) do if v == old then h.profChar[k] = n end end
  for _, a in pairs(h.profAuto) do if type(a) == "table" then for k, v in pairs(a) do if v == old then a[k] = n end end end end
  return n
end
function P.delete(name)
  local h = P.h
  if name == "Default" then return nil, "Default can't be deleted" end
  if not h.profiles[name] then return nil, "no such profile" end
  if inFight() then return nil, "after the fight" end
  for k, v in pairs(h.profChar) do if v == name then h.profChar[k] = "Default" end end
  for _, a in pairs(h.profAuto) do if type(a) == "table" then for k, v in pairs(a) do if v == name then a[k] = nil end end end end
  if h.profLoaded == name then
    local w = P.want()
    P.switch((w and w ~= name) and w or "Default")
  end
  h.profiles[name] = nil
  return true
end
-- which characters use a profile ("Baelgor, Zugzug")
function P.users(name)
  local out = {}
  for k, v in pairs(P.h.profChar) do if v == name then out[#out + 1] = (k:match("^(.-)%-") or k) end end
  table.sort(out)
  return out
end

-- the string: "!HA1!" .. base64(data) .. "!" .. adler32(data). Only plain values (text, numbers,
-- true / false, tables) go in and come out: a string can never run code; a broken or changed one is refused.
local function ser(v, out, depth)
  local t = type(v)
  if secret(v) then out[#out + 1] = "F"
  elseif t == "string" then out[#out + 1] = "s" .. #v .. ":" .. v
  elseif t == "number" then
    if v ~= v or v == math.huge or v == -math.huge then v = 0 end
    out[#out + 1] = "n" .. string.format("%.15g", v) .. ";"
  elseif t == "boolean" then out[#out + 1] = v and "T" or "F"
  elseif t == "table" then
    out[#out + 1] = "{"
    if depth < 20 then
      for k, x in pairs(v) do
        local kt, xt = type(k), type(x)
        if (kt == "string" or kt == "number") and not secret(k) and (xt == "string" or xt == "number" or xt == "boolean" or xt == "table") then
          ser(k, out, depth + 1); ser(x, out, depth + 1)
        end
      end
    end
    out[#out + 1] = "}"
  else out[#out + 1] = "F" end
end
function P.ser(v) local out = {}; ser(v, out, 0); return table.concat(out) end
function P.parse(s)
  if type(s) ~= "string" then return nil end
  local pos, n, len = 1, 0, #s
  local sub, find = string.sub, string.find
  local function val(depth)
    n = n + 1
    if n > 60000 or depth > 22 then error("too big", 0) end
    local c = sub(s, pos, pos)
    if c == "s" then
      local colon = find(s, ":", pos + 1, true)
      local l = colon and tonumber(sub(s, pos + 1, colon - 1))
      if not l or l < 0 or l % 1 ~= 0 or colon + l > len then error("bad", 0) end
      local v = sub(s, colon + 1, colon + l)
      pos = colon + l + 1
      return v
    elseif c == "n" then
      local semi = find(s, ";", pos + 1, true)
      local v = semi and tonumber(sub(s, pos + 1, semi - 1))
      if not v or v ~= v or v == math.huge or v == -math.huge then error("bad", 0) end
      pos = semi + 1
      return v
    elseif c == "T" then pos = pos + 1; return true
    elseif c == "F" then pos = pos + 1; return false
    elseif c == "{" then
      pos = pos + 1
      local t = {}
      while true do
        if pos > len then error("bad", 0) end
        if sub(s, pos, pos) == "}" then pos = pos + 1; return t end
        local k = val(depth + 1)
        if type(k) ~= "string" and type(k) ~= "number" then error("bad", 0) end
        t[k] = val(depth + 1)
      end
    end
    error("bad", 0)
  end
  local ok, v = pcall(val, 0)
  if not ok or pos ~= len + 1 then return nil end
  return v
end
local B64 = "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789+/"
local B64I = {}
for i = 1, 64 do B64I[B64:byte(i)] = i - 1 end
function P.enc(s)
  local out, sub = {}, string.sub
  for i = 1, #s, 3 do
    local a, b, c = s:byte(i, i + 2)
    local n = a * 65536 + (b or 0) * 256 + (c or 0)
    local c1, c2, c3, c4 = floor(n / 262144) % 64, floor(n / 4096) % 64, floor(n / 64) % 64, n % 64
    out[#out + 1] = sub(B64, c1 + 1, c1 + 1) .. sub(B64, c2 + 1, c2 + 1) .. (b and sub(B64, c3 + 1, c3 + 1) or "=") .. (c and sub(B64, c4 + 1, c4 + 1) or "=")
  end
  return table.concat(out)
end
function P.dec(s)
  if type(s) ~= "string" or #s % 4 ~= 0 then return nil end
  local out, char = {}, string.char
  for i = 1, #s, 4 do
    local w, x, y, z = s:byte(i, i + 3)
    local a, b = B64I[w], B64I[x]
    local c = (y == 61) and 0 or B64I[y]
    local d = (z == 61) and 0 or B64I[z]
    if not (a and b and c and d) then return nil end
    if (y == 61 or z == 61) and i + 3 ~= #s then return nil end
    if y == 61 and z ~= 61 then return nil end
    local n = a * 262144 + b * 4096 + c * 64 + d
    local o1, o2, o3 = floor(n / 65536) % 256, floor(n / 256) % 256, n % 256
    if y == 61 then out[#out + 1] = char(o1)
    elseif z == 61 then out[#out + 1] = char(o1, o2)
    else out[#out + 1] = char(o1, o2, o3) end
  end
  return table.concat(out)
end
function P.sum(s)
  local a, b = 1, 0
  for i = 1, #s do a = (a + s:byte(i)) % 65521; b = (b + a) % 65521 end
  return string.format("%04x%04x", b, a)            -- (two halves: WoW's %x is 32-bit signed on Windows)
end
-- what goes in a string (want: clicks, ranks, look, pos, spells = true / false)
local LOOKPOS = { at = true, layouts = true }
function P.pack(p, want)
  local out = {}
  if want.look then
    local l = {}
    for k, v in pairs(p.look) do if not LOOKPOS[k] then l[k] = P.copy(v) end end
    out.look = l
  end
  if want.pos then out.pos = { at = P.copy(p.look.at), layouts = P.copy(p.look.layouts) } end
  for cls, c in pairs(p.classes) do
    if type(cls) == "string" and type(c) == "table" then
      local e = {}
      if want.clicks and type(c.binds) == "table" then e.binds = P.copy(c.binds); e.combat = c.combat end
      if want.ranks and type(c.spells) == "table" then e.spells = P.copy(c.spells) end
      if want.spells and type(c.custom) == "table" then e.custom = P.copy(c.custom) end
      if next(e) then out.classes = out.classes or {}; out.classes[cls] = e end
    end
  end
  return out
end
function P.export(name, want)
  local h = P.h
  local p = h and h.profiles[name]
  if not p then return nil end
  local cls = UnitClass and select(2, UnitClass("player"))
  local data = { v = 1, name = name, class = cls, rev = REV, parts = P.pack(p, want) }
  local raw = P.ser(data)
  return "!HA1!" .. P.enc(raw) .. "!" .. P.sum(raw)
end
-- a pasted string -> its data, or nil + why
function P.decode(str)
  if type(str) ~= "string" then return nil, "nothing pasted" end
  str = str:gsub("%s+", "")
  if str == "" then return nil, "nothing pasted" end
  if #str > 400000 then return nil, "too long" end
  local body, sum = str:match("^!HA1!([A-Za-z0-9+/=]+)!(%x%x%x%x%x%x%x%x)$")
  if not body then return nil, "not a HealAssist string" end
  local raw = P.dec(body)
  if not raw then return nil, "the string is broken" end
  if P.sum(raw) ~= sum:lower() then return nil, "the string was changed or cut off" end
  local data = P.parse(raw)
  if type(data) ~= "table" or type(data.parts) ~= "table" then return nil, "the string is broken" end
  if type(data.name) ~= "string" then data.name = "Imported" end
  data.name = P.cut((data.name:gsub("|", "")), 32)      -- r66: never half a letter
  if data.name == "" then data.name = "Imported" end
  return data
end
-- values of the wrong kind are left out (the defaults fill them in), at every level a string can reach
local function num(v) return type(v) == "number" and v or nil end
local function cleanEd(v)
  local out = {}
  if type(v) ~= "table" then return out end
  for id, e in pairs(v) do
    if type(id) == "string" and type(e) == "table" then
      local o = { x = num(e.x), y = num(e.y), s = num(e.s), o = num(e.o) }
      if e.hide == true then o.hide = true end
      if e.when == "fight" or e.when == "calm" then o.when = e.when end
      if type(e.col) == "table" and num(e.col[1]) and num(e.col[2]) and num(e.col[3]) then o.col = { e.col[1], e.col[2], e.col[3] } end
      if o.s then o.s = math.max(0.3, math.min(3, o.s)) end
      if o.o then o.o = math.max(0, math.min(1, o.o)) end
      if next(o) then out[id] = o end
    end
  end
  return out
end
local ANCHORS = { TOPLEFT = true, TOP = true, TOPRIGHT = true, LEFT = true, CENTER = true, RIGHT = true, BOTTOMLEFT = true, BOTTOM = true, BOTTOMRIGHT = true }
local function cleanAt(v)
  if type(v) ~= "table" or not ANCHORS[v[1]] then return nil end
  return { v[1], ANCHORS[v[2]] and v[2] or v[1], num(v[3]) or 0, num(v[4]) or 0 }
end
local function cleanLayouts(v)
  local out = {}
  if type(v) ~= "table" then return out end
  for k, t in pairs(v) do
    if type(k) == "string" and type(t) == "table" then
      local o = {}
      for id, pt in pairs(t) do if type(id) == "string" and type(pt) == "table" and num(pt[1]) and num(pt[2]) then o[id] = { pt[1], pt[2] } end end
      out[k] = o
    end
  end
  return out
end
-- r66: numbers kept inside what the settings' own sliders can make, words only from their menus
-- (an imported scale 0 or width -5 broke the frames)
local CORNER = { TOPLEFT = true, TOPRIGHT = true, BOTTOMLEFT = true, BOTTOMRIGHT = true, CENTER = true }
P.LOOKRANGE = { w = { 50, 200 }, h = { 20, 80 }, perCol = { 1, 10 }, spacing = { 0, 20 }, scale = { 0.5, 2 }, rangeAlpha = { 0.1, 1 },
  roleSize = { 8, 28 }, round = { 0, 12 }, dispelSize = { 10, 30 }, dispelIdle = { 0, 1 }, dispelWash = { 0, 1 }, hotSize = { 8, 24 },
  hotMax = { 1, 6 }, debuffSize = { 8, 24 }, debuffMax = { 1, 6 }, reachCH = { 5, 45 }, reachWG = { 5, 45 }, lgridSize = { 8, 64 }, fadeAlpha = { 0.05, 1 } }
P.LOOKENUM = { orient = { cols = true, rows = true }, sortScope = { group = true, raid = true, off = true },
  healthText = { percent = true, deficit = true, current = true, none = true }, combatVis = { off = true, fade = true, hide = true },
  dispel = { right = true, left = true, off = true }, euiCure = { beside = true, edge = true, off = true }, hotWho = { mine = true, all = true },
  castBy = { id = true, name = true }, hotPos = CORNER, debuffPos = CORNER }
P.RAIDRANGE = { w = { 40, 140 }, h = { 18, 60 }, perCol = { 1, 10 }, spacing = { 0, 10 }, names = { 0, 12 }, magScale = { 1, 2 }, hotSize = { 8, 24 } }
P.RAIDENUM = { when = { raid = true, always = true, never = true }, magSide = { RIGHT = true, LEFT = true }, hotPos = CORNER }
local function inRange(v, r) if v ~= v then return nil end return math.max(r[1], math.min(r[2], v)) end   -- (NaN dropped)
local BADKEY = { ESCAPE = true }
-- a hover key's name (SHIFT-1, NUMPAD3, BUTTON4, ",", "SHIFT-;"...): what the Raid tab lets you type; never Escape,
-- no "|", spaces or control characters
local function okKey(k)
  if type(k) ~= "string" then return "" end
  k = k:gsub("^%s+", ""):gsub("%s+$", ""):upper()
  if #k > 24 or k:find("[|%s%c]") or BADKEY[k] then return "" end
  return k
end
P.okKey = okKey
local function cleanRaid(v)
  local out, d = {}, P.raidDefaults or {}
  if type(v) ~= "table" then return out end
  for k, x in pairs(v) do
    if type(k) == "string" and d[k] ~= nil and type(d[k]) == type(x) then
      if type(x) == "number" and P.RAIDRANGE[k] then x = inRange(x, P.RAIDRANGE[k]) end
      if type(x) == "string" and P.RAIDENUM[k] and not P.RAIDENUM[k][x] then x = nil end
      out[k] = x
    end
  end
  if type(v.keyList) == "table" then
    -- r66: always 5 rows (a short list or one with holes broke the Raid tab); a missing row casts nothing
    out.keyList = {}
    for i = 1, 5 do
      local row = v.keyList[i]
      if type(row) == "table" and type(row.key) == "string" then
        out.keyList[i] = { key = okKey(row.key), spell = (type(row.spell) == "string") and row.spell or nil, rank = (type(row.rank) == "string" or type(row.rank) == "number") and row.rank or nil }
      else
        out.keyList[i] = { key = "", spell = "none", rank = "top" }
      end
    end
  end
  if type(v.tier) == "table" then out.tier = {}; for k, x in pairs(v.tier) do if (type(k) == "number" or type(k) == "string") and (type(x) == "number" or type(x) == "string") then out.tier[k] = x end end end
  return out
end
local LOOKTABLE = { ed = cleanEd, layouts = cleanLayouts, raid = cleanRaid,
  edBy = function(v) local o = {}; if type(v) == "table" then for _, k in ipairs({ "10", "20", "40" }) do if type(v[k]) == "table" then o[k] = cleanEd(v[k]) end end end return o end,
  edEui = function(v) local o = {}; if type(v) == "table" then for _, k in ipairs({ "5", "10", "20", "40" }) do if type(v[k]) == "table" then o[k] = cleanEd(v[k]) end end end return o end,
  euiCureBy = function(v) local o = {}; if type(v) == "table" then for _, k in ipairs({ "5", "10", "20", "40" }) do if v[k] == "beside" or v[k] == "edge" or v[k] == "off" then o[k] = v[k] end end end return o end,
  groupNick = function(v) local o = {}; if type(v) == "table" then for k, x in pairs(v) do if type(k) == "number" and type(x) == "string" then o[k] = P.cut((x:gsub("|", "")), 24) end end end return o end }
local function cleanLook(src)
  local out = {}
  local d = P.defaults or {}
  for k, v in pairs(src) do
    if type(k) == "string" and not LOOKPOS[k] then
      if LOOKTABLE[k] then out[k] = LOOKTABLE[k](v)
      elseif type(v) ~= "table" and (d[k] == nil or type(d[k]) == type(v)) then
        if type(v) == "number" and P.LOOKRANGE[k] then v = inRange(v, P.LOOKRANGE[k]) end   -- r66
        if type(v) == "string" and P.LOOKENUM[k] and not P.LOOKENUM[k][v] then v = nil end
        out[k] = v
      end
    end
  end
  return out
end
local function scalars(t)
  local o = {}
  for k, v in pairs(t) do if type(k) == "string" and (type(v) == "string" or type(v) == "number" or type(v) == "boolean") then o[k] = v end end
  return o
end
local function cleanSteps(v)
  local o = { th = {}, off = {} }
  if type(v.th) == "table" then for r, x in pairs(v.th) do if type(r) == "number" and type(x) == "number" then o.th[r] = math.max(0, math.min(100, x)) end end end
  if type(v.off) == "table" then for r, x in pairs(v.off) do if type(r) == "number" and x == true then o.off[r] = true end end end
  if v.below == "skip" or v.below == "low" then o.below = v.below end
  return o
end
local function cleanClass(e, c)
  if type(e.binds) == "table" then
    local b = {}
    for k, v in pairs(e.binds) do if type(k) == "string" and type(v) == "table" and type(v.kind) == "string" then b[k] = scalars(v) end end
    c.binds = b
    if type(e.combat) == "string" then c.combat = e.combat end
  end
  if type(e.spells) == "table" then
    local sp = {}
    for k, v in pairs(e.spells) do
      if type(k) == "string" and type(v) == "table" then
        local o = cleanSteps(v)
        if type(v.tank) == "table" then o.tank = cleanSteps(v.tank) end
        sp[k] = o
      end
    end
    c.spells = sp
  end
  if type(e.custom) == "table" then
    local list = {}
    for _, v in ipairs(e.custom) do
      if type(v) == "table" and (type(v.id) == "number" or type(v.name) == "string") then
        list[#list + 1] = { id = num(v.id), name = type(v.name) == "string" and v.name:gsub("|", "") or nil }
      end
    end
    c.custom = list
  end
end
P.cleanLook = cleanLook
-- write a string's parts into a profile (in place: the profile in use keeps its tables)
function P.put(p, parts)
  P.gen = (P.gen or 0) + 1                              -- r66: store() / CL() fill in the defaults again
  if type(parts.look) == "table" then
    local at, lay = p.look.at, p.look.layouts
    for k in pairs(p.look) do p.look[k] = nil end
    for k, v in pairs(cleanLook(parts.look)) do p.look[k] = v end
    p.look.at, p.look.layouts = at, lay
  end
  if type(parts.pos) == "table" then
    local at = cleanAt(parts.pos.at)
    if at then p.look.at = at end
    if type(parts.pos.layouts) == "table" then p.look.layouts = cleanLayouts(parts.pos.layouts) end
  end
  if type(parts.classes) == "table" then
    for cls, e in pairs(parts.classes) do
      if type(cls) == "string" and type(e) == "table" then
        local c = p.classes[cls]
        if type(c) ~= "table" then c = {}; p.classes[cls] = c end
        cleanClass(e, c)
      end
    end
  end
end
-- import: as a new profile (asNew = its name) or into the profile in use
function P.import(data, asNew)
  local h = P.h
  if inFight() then return nil, "after the fight" end
  local target
  if asNew then
    local n, why = P.okName(asNew)
    if not n then return nil, why end
    h.profiles[n] = fix({})
    P.put(h.profiles[n], data.parts)
    return n
  end
  target = h.profLoaded
  P.put(h.profiles[target], data.parts)
  if P.applied then local ok, err = pcall(P.applied); if not ok and S.HANoteErr then pcall(S.HANoteErr, err) end end
  return target
end
-- the preview lines for a pasted string (myClass: the reader's class)
function P.describe(data, myCls)
  local parts = data.parts
  local cn = function(c) return (LOCALIZED_CLASS_NAMES_MALE and LOCALIZED_CLASS_NAMES_MALE[c]) or (type(c) == "string" and (c:sub(1, 1) .. c:sub(2):lower())) or "?" end
  local lines = { "\"" .. data.name .. "\" from a " .. cn(data.class) .. (type(data.rev) == "number" and (" - HealAssist r" .. data.rev) or "") }
  local holds = {}
  local c = type(parts.classes) == "table" and parts.classes[myCls]
  if type(c) == "table" and type(c.binds) == "table" then
    local n = 0
    for _, v in pairs(c.binds) do if type(v) == "table" and v.kind and v.kind ~= "none" then n = n + 1 end end
    holds[#holds + 1] = n .. " clicks"
  end
  if type(c) == "table" and type(c.spells) == "table" then
    local n, tank = 0, false
    for _, v in pairs(c.spells) do if type(v) == "table" then n = n + 1; if type(v.tank) == "table" then tank = true end end end
    holds[#holds + 1] = "ranks for " .. n .. " spells" .. (tank and " (+ tank steps)" or "")
  end
  if type(c) == "table" and type(c.custom) == "table" and #c.custom > 0 then holds[#holds + 1] = #c.custom .. " own spells" end
  if type(parts.look) == "table" then
    local e = 0
    if type(parts.look.ed) == "table" then for _ in pairs(parts.look.ed) do e = e + 1 end end
    holds[#holds + 1] = "the look" .. (e > 0 and (" with " .. e .. " edited parts") or "")
  end
  if type(parts.pos) == "table" then holds[#holds + 1] = "frame positions" end
  lines[#lines + 1] = #holds > 0 and ("Holds: " .. table.concat(holds, ", ")) or "Holds nothing for your class"
  if not c and type(parts.classes) == "table" and next(parts.classes) then
    lines[#lines + 1] = "|cffff9933Its clicks and ranks are for another class: they apply when you play that class.|r"
  end
  -- clicks with spells you don't know yet
  if type(c) == "table" and type(c.binds) == "table" and P.known then
    local miss, seen = {}, {}
    for _, v in pairs(c.binds) do
      if type(v) == "table" and type(v.key) == "string" and not seen[v.key] and not P.known(v.key) then seen[v.key] = true; miss[#miss + 1] = P.spellName(v.key) end
    end
    table.sort(miss)
    if #miss > 0 then lines[#lines + 1] = "|cffff9933" .. #miss .. " spell" .. (#miss > 1 and "s" or "") .. " you don't know (" .. table.concat(miss, ", ") .. ") stay unused until you learn them.|r" end
  end
  return lines
end
P.defaults = LOOK
P.known = knownKey
P.spellName = sname
S:On("PLAYER_ENTERING_WORLD", function() pcall(P.check) end)
S:On("GROUP_ROSTER_UPDATE", function() pcall(P.check) end)
S:On("PLAYER_REGEN_ENABLED", function() if P.pending then pcall(P.check) end end)
-- r58: the cure style can differ per group size: when the size changes, their frames follow
local lastSize
local function sizeChanged()
  local k = P.size()
  if k == lastSize or inFight() then return end
  lastSize = k
  if S.HAX and S.HAX.installed and S.HAX.refresh then pcall(S.HAX.refresh) end
  if S.HAE and S.HAE.sizeChanged then pcall(S.HAE.sizeChanged) end      -- r60: each group size has its own editor changes
  if S.HAERefreshCure then pcall(S.HAERefreshCure) end
end
S:On("GROUP_ROSTER_UPDATE", function() pcall(sizeChanged) end)
S:On("PLAYER_REGEN_ENABLED", function() pcall(sizeChanged) end)
end

local function store()
  local g = G()
  local P, h = S.HAP, g.healAssist
  -- r66: fast path (about 30 calls per frame per paint): the defaults loop below runs only when the saved
  -- tables are new or were rewritten (P.gen: P.put / P.point bump it); one-time migrations still checked
  if h ~= nil and h == P.sh and P.ready == h then
    P.init(h)
    local l = h.look
    if l == P.sl and h.classes == P.sc and P.sgen == P.gen and l.cleanV1 and l.badgeV2 and l.washV2 and l.roleV2 and l.wgV2 then return h end
  end
  g.healAssist = type(g.healAssist) == "table" and g.healAssist or {}
  h = g.healAssist
  S.HAP.init(h)                                    -- r57: the profile in use is h.look / h.classes
  h.look = type(h.look) == "table" and h.look or {}
  for k, v in pairs(LOOK) do if h.look[k] == nil then h.look[k] = v end end
  if not h.look.cleanV1 then h.look.cleanV1 = true; h.look.markNums = false end   -- r7: rank numbers off (too busy)
  -- r42: the R# rank badge is gone (user: it doesn't work in combat anyway); raid letter badges stay
  if not h.look.badgeV2 then h.look.badgeV2 = true; h.look.badge = false; h.look.combatBadge = false end
  -- r49: the debuff tint covered the health (user: "Can't see threw the color change when poisened or
  -- diseased"): a faint wash + a coloured border around the bar instead. Old strong settings come down once.
  if not h.look.washV2 then h.look.washV2 = true; if (tonumber(h.look.dispelWash) or 0) > 0.15 then h.look.dispelWash = 0.15 end end
  if not h.look.roleV2 then h.look.roleV2 = true; if h.look.roleSize == 12 then h.look.roleSize = 16 end end   -- r40: bigger role icons
  -- r66: Wild Growth's reach on Forever: the old 15 yd default becomes 43.5 (a value you set yourself stays)
  if not h.look.wgV2 then h.look.wgV2 = true; if h.look.reachWG == 15 then h.look.reachWG = 43.5 end end
  h.classes = type(h.classes) == "table" and h.classes or {}
  P.sh, P.sl, P.sc, P.sgen = h, h.look, h.classes, P.gen
  return h
end
local function L() return store().look end
local RAID = {}          -- raid mode (filled in before updateClicks)
S.HealAssistRaid = RAID
local function CL()
  local h, cls = store(), myClass()
  local c = h.classes[cls]
  -- r66: fast path: the same class table, untouched since its last full check (P.gen, binds table)
  local P = S.HAP
  if c ~= nil and c == P.ccl and P.cgen == P.gen and c.binds == P.cbd and c.binds ~= nil and c.noGuessV1 and c.live == nil and c.group == nil then
    local cb = c.combat
    local fine = cb == "max" or cb == "mid" or cb == "low"
    for k, kind in pairs(RESERVED) do            -- (RESERVED clicks: still forced on every read)
      local x = c.binds[k]
      if type(x) ~= "table" or x.kind ~= kind then fine = false end
    end
    if fine then return c end
  end
  if type(c) ~= "table" then c = {}; h.classes[cls] = c end
  if type(c.binds) ~= "table" then c.binds = defaultBinds(cls) end
  -- r26: a no-heal class with a cure still on the old target / menu defaults gets the cure clicks
  if not c.cureV1 then
    c.cureV1 = true
    local d = S.HEALASSIST_DISPELS
    if d and d[cls] and #classKeys() == 0 and oldPlainBinds(c.binds) then c.binds = defaultBinds(cls) end
  end
  for k, kind in pairs(RESERVED) do
    local x = c.binds[k]
    if type(x) ~= "table" or x.kind ~= kind then
      -- a click of the player's own (an old rank ladder step, a heal) gets replaced: say so once
      if type(x) == "table" and x.kind and x.kind ~= "none" and S.Print then
        S:Print("HealAssist: Alt + left click now always targets - your old Alt-Left click was replaced. Run " .. CMD .. " ladder again if you used the rank ladder.")
      end
      c.binds[k] = { kind = kind }
    end
  end
  c.spells = type(c.spells) == "table" and c.spells or {}
  c.combat = c.combat or "max"
  c.custom = type(c.custom) == "table" and c.custom or {}
  -- r47: no more health-based rank guessing (user: smart / auto heal don't work in combat).
  -- Auto clicks become "rank by where you click" (smart); "the rank gauged before the fight" -> max.
  if not c.noGuessV1 then
    c.noGuessV1 = true
    for _, x in pairs(c.binds) do if type(x) == "table" and x.kind == "auto" then x.kind = "smart" end end
  end
  if c.combat ~= "max" and c.combat ~= "mid" and c.combat ~= "low" then c.combat = "max" end
  c.live, c.group = nil, nil                       -- r66: old keys of the live rank / group heal tab (gone in r47)
  P.ccl, P.cgen, P.cbd = c, P.gen, c.binds
  return c
end
-- per spell: th[rank] = "heal with this rank when missing at least th %", below = "low" / "skip"
local function defaultTh(key, r)
  if SPELLS[key] and SPELLS[key].group then local d = { 5, 10, 20, 30, 40 }; return d[r] or (r * 10) end
  return r * 5
end
local function spellCfg(key)
  local c = CL()
  local s = c.spells[key]
  if type(s) ~= "table" then s = {}; c.spells[key] = s end
  s.th = type(s.th) == "table" and s.th or {}
  s.below = s.below or "low"
  return s
end
local function th(key, r) local v = tonumber(S.HARL.cfg(key).th[r]); if v then return v end return defaultTh(key, r) end   -- r57: the tank's steps on tanks
-- the ranks switched off for a spell (read straight from the saved settings: the rank cache is
-- built from inside CL(), so it must not call CL() itself)
rankOff = function(key)
  local h = store()
  local c = h and type(h.classes) == "table" and h.classes[myClass()]
  local sp = type(c) == "table" and type(c.spells) == "table" and c.spells[key]
  local off = type(sp) == "table" and sp.off
  return type(off) == "table" and next(off) ~= nil and off or nil
end
-- switch one rank on / off; refuses to switch off the last rank in use. Returns ok, why
local refreshRanks
function S.HealAssistToggleRank(key, r)
  local R = key and ranks(key)
  if not R or not R.byRank[r] then return false, "not learned" end
  if combat() then return false, "combat" end
  local cfg = S.HARL.cfgW(key)                     -- r57: in the Tanks view: the tank's own switches
  cfg.off = type(cfg.off) == "table" and cfg.off or {}
  if not cfg.off[r] then
    local left = 0
    for _, x in ipairs(R.all or R.list) do if x ~= r and not cfg.off[x] then left = left + 1 end end
    if left == 0 then return false, "last" end
    cfg.off[r] = true
  else
    cfg.off[r] = nil
  end
  if refreshRanks then refreshRanks() else rankCache = nil end
  return true
end

---------------------------------------------------------------------------
-- Gauging
---------------------------------------------------------------------------
local function exists(u) return u and bool(try(UnitExists, u)) end
-- r66: offline only on a readable "no" from the game (a hidden answer counted as offline)
function S.HAOffline(u)
  if not UnitIsConnected then return false end
  local c = try(UnitIsConnected, u)
  if isSecret(c) then return false end
  return c == false
end
local function missingPct(u)
  if not exists(u) then return nil end
  -- r66: offline only on a readable "no" (a hidden answer read as offline)
  if bool(try(UnitIsDeadOrGhost, u)) or (S.HAOffline(u)) then return nil end
  local cur, mx = try(UnitHealth, u), try(UnitHealthMax, u)
  if not sec(cur, mx) and type(cur) == "number" and type(mx) == "number" and mx > 0 then return max(0, (mx - cur) / mx * 100) end
  -- the game hid the numbers: try the percent API (may still be readable)
  if UnitHealthPercent then
    local p = try(UnitHealthPercent, u)
    if type(p) == "number" and not isSecret(p) then
      -- r66: the scale the game uses (S.HACurveScale, found out of combat by detectScale); the old guess
      -- (<= 1.0001 = 0-1) only while it isn't known yet - it read 1% health as full on a 0-100 client
      local sc = S.HACurveScale
      if sc == 1 or (sc ~= 100 and p <= 1.0001) then p = p * 100 end
      return max(0, 100 - p)
    end
  end
  -- last: measure the frame's own health bar (filled by the game)
  if S.HealAssistMeasure then return S.HealAssistMeasure(u) end
  return nil
end
S.HealAssistMissing = missingPct
-- r57: a second set of rank steps for tanks (user: "a role specific ranks layout that can detect that
-- they are a tank and apply a different configuration of ranks as they have significant more health").
-- spellCfg(key).tank = { th, off, below }: made by the first change in the Ranks tab's Tanks view (a copy
-- of Everyone's), used on the frames of tanks. RL.ctx says which steps the code is working with right
-- now: "tank" / false while a frame is worked out (RL.run), nil = the Ranks tab's view (RL.view).
do
local RL = { ctx = nil, view = false }
S.HARL = RL
function RL.on() local c = RL.ctx; if c == nil then c = RL.view end; return c == "tank" end
local function tankOf(s)
  local t = s.tank
  if type(t) ~= "table" then return nil end
  if type(t.th) ~= "table" then t.th = {} end
  if type(t.off) ~= "table" then t.off = {} end
  if t.below ~= "skip" and t.below ~= "low" then t.below = s.below end
  return t
end
-- the steps to read: the tank's own (on a tank's frame / in the Tanks view) when the spell has them
function RL.cfg(key) local s = spellCfg(key); if RL.on() then return tankOf(s) or s end return s end
-- the steps to change: in the Tanks view the first change copies Everyone's, after that only the tank's change
function RL.cfgW(key)
  local s = spellCfg(key)
  if not RL.on() then return s end
  if not tankOf(s) then
    local off, thc = {}, {}
    for r, v in pairs(type(s.off) == "table" and s.off or {}) do off[r] = v end
    for r, v in pairs(s.th) do thc[r] = v end
    s.tank = { th = thc, off = off, below = s.below }
  end
  return tankOf(s)
end
function RL.has(key) return type(spellCfg(key).tank) == "table" end
function RL.reset(key) spellCfg(key).tank = nil end
-- the ranks in use for these steps (a tank's switched-off ranks are its own)
function RL.list(key, R)
  if not RL.on() then return R.list end
  local t = tankOf(spellCfg(key))
  if not t then return R.list end
  local use = {}
  for _, r in ipairs(R.all or R.list) do if not t.off[r] then use[#use + 1] = r end end
  return #use > 0 and use or (R.all or R.list)
end
-- your own list of tanks, by name (lower case, no realm): store().tanks[name] = true
function RL.key(n)
  if type(n) ~= "string" or isSecret(n) then return nil end
  n = n:gsub("%-.*$", ""):gsub("^%s+", ""):gsub("%s+$", "")
  if n == "" or n:find("|", 1, true) then return nil end
  return n:lower()
end
function RL.unitKey(u) return RL.key(try(UnitName, u)) end
function RL.names()
  local out = {}
  for n in pairs(store().tanks) do if type(n) == "string" then out[#out + 1] = n end end
  table.sort(out)
  return out
end
-- r67 (user: "I marked treat as tank and its still not using the tank profile" - in a dungeon): inside instances
-- WoW Forever hides names (and roles) from addon code, so a mark kept only by name never matched there. A mark
-- now also keeps the person's player id (when readable) and, for this session, the frame's unit (party1, raid7...)
-- when nothing else can be read; roles the game did show (outside) are remembered and used where it hides them.
RL.units = {}                                         -- [unit token] = name key, this session only
-- (someone joined or left: the slots move, so slot marks go - name and id marks stay)
S:On("GROUP_ROSTER_UPDATE", function()
  local n = GetNumGroupMembers and try(GetNumGroupMembers) or 0
  if isSecret(n) then wipe(RL.units); RL.lastN = nil; return end   -- (can't tell who came or went: slot marks go)
  if RL.lastN and n ~= RL.lastN then wipe(RL.units) end
  RL.lastN = n
end)
local function readable(v) return type(v) == "string" and not isSecret(v) and v ~= "" end   -- (secret first: comparing one errors)
function RL.guid(u) local g = try(UnitGUID, u); return readable(g) and g or nil end
function RL.mark(n, on, u)
  local k = RL.key(n)
  if not k then return nil end
  local h = store()
  h.tanks[k] = on and true or nil
  local g = type(u) == "string" and RL.guid(u)
  if g then h.tankIds[g] = on and k or nil end
  if not on then
    for id, kk in pairs(h.tankIds) do if kk == k then h.tankIds[id] = nil end end
    for tok, kk in pairs(RL.units) do if kk == k then RL.units[tok] = nil end end
  elseif type(u) == "string" and not g and (u:match("^party%d$") or u:match("^raid%d%d?$")) then
    RL.units[u] = k
  end
  return k
end
-- the role the game showed for this person, kept for when it hides it (newest 300)
function RL.seen(u, k, r)
  local h = store()
  local id = RL.guid(u) or k
  if not id then return nil end
  if r then
    local e = h.roleSeen[id]
    if e and e[1] == r then e[2] = time and time() or 0       -- (still that role: the 4 hours count from the last read)
    else
      h.roleSeen[id] = { r, time and time() or 0 }
      local n, oldest, ot = 0, nil, nil
      for i, v in pairs(h.roleSeen) do n = n + 1; if type(v) == "table" and (not ot or (v[2] or 0) < ot) then oldest, ot = i, v[2] or 0 end end
      if n > 300 and oldest then h.roleSeen[oldest] = nil end
    end
    return r
  end
  local e = h.roleSeen[id] or (k and h.roleSeen[k])
  if type(e) ~= "table" then return nil end
  if time and (time() - (e[2] or 0)) > 4 * 3600 then return nil end   -- (older than 4 hours: another group, maybe another role)
  return e[1]
end
-- is the person on this frame a tank? Their tank role (when the game lets addons read it), the raid's
-- Main Tank, or a name on your list. No guessing from class or form (user, r39).
function RL.isTank(b)
  local u = b and b:GetAttribute("unit")
  if type(u) ~= "string" or isSecret(u) then return false end
  local ex = try(UnitExists, u)
  if not isSecret(ex) and not ex then return false end   -- r67: a hidden "exists" (instances) is not "nobody there"
  return RL.why(u) ~= nil
end
-- why this person counts as a tank (nil = not one): "list", "id", "slot", "role", "seen"
function RL.why(u)
  local h = store()
  local k = RL.unitKey(u)
  local g = RL.guid(u)
  if k and h.tanks[k] then
    if g and h.tankIds[g] ~= k then h.tankIds[g] = k end   -- (learnt while the name reads: matches inside too)
    return "list"
  end
  if g and h.tankIds[g] and h.tanks[h.tankIds[g]] then return "id" end
  if not k and not g and RL.units[u] and h.tanks[RL.units[u]] then return "slot" end
  local r = RAID.roleRead and RAID.roleRead(u)        -- (a fresh read: the role icon's cache stays its own)
  if r == "SECRET" then                               -- hidden here: the role the game showed before
    local s = RL.seen(u, k)
    return (s == "TANK" or s == "MAINTANK") and "seen" or nil
  end
  RL.seen(u, k, type(r) == "string" and r or "NONE")  -- (readable: what it says now, "no role" included)
  return (r == "TANK" or r == "MAINTANK") and "role" or nil
end
-- run fn for one frame with that frame's steps
function RL.run(b, fn, ...)
  local prev = RL.ctx
  RL.ctx = (b and b.haTank) and "tank" or false
  local ok, a = pcall(fn, ...)
  RL.ctx = prev
  if not ok then error(a, 0) end
  return a
end
end

-- the rank for a missing amount (highest known rank whose step is reached)
local function pickRank(key, miss)
  local R = ranks(key)
  if not R or not R.max then return nil end
  local best, floorTh = nil, 0
  local list = S.HARL.list(key, R)
  for _, r in ipairs(list) do
    floorTh = max(floorTh, th(key, r))     -- steps never go down (a higher rank needs at least as much)
    if (miss or 0) >= floorTh then best = r end
  end
  if not best then
    if S.HARL.cfg(key).below == "skip" then return nil end
    best = list[1]
  end
  return best
end
S.HealAssistPickRank = pickRank

local function same(a, b) return a == b or bool(try(UnitIsUnit, a, b)) end
local function pos(u)
  if not UnitPosition then return nil end
  local y, x, _, inst = try(UnitPosition, u)
  if sec(y, x, inst) or type(x) ~= "number" or type(y) ~= "number" then return nil end
  return x, y, inst
end
local function inMyRange(u)
  if same(u, "player") then return true end
  local inR, checked = try(UnitInRange, u)
  if sec(inR, checked) then return false end
  if checked == false then return true end   -- the game couldn't check: count it
  return inR and true or false
end
local function subgroupOf(u)
  if not (IsInRaid and IsInRaid()) or not GetRaidRosterInfo then return 1 end
  for i = 1, (GetNumGroupMembers() or 0) do
    if same("raid" .. i, u) then local _, _, grp = try(GetRaidRosterInfo, i); return grp or 1 end
  end
  return 1
end
-- what a binding casts on unit u right now.
-- returns type, spell, label, badge ("R3" / "CH2"), key, rank
local function castValue(key, r)
  local R = ranks(key)
  if not R or not r then return nil end
  if R.unranked then return (L().castBy == "name") and R.name or R.byRank[1] end
  if L().castBy == "name" then
    -- r66: a WoW Forever spell whose ranks come from its ids (the spellbook says no "Rank N"): by its id
    if SPELLS[key] and SPELLS[key].byName and not R.bookRanked and R.byRank[r] then return R.byRank[r] end
    return R.name .. "(Rank " .. r .. ")"
  end
  return R.byRank[r] or (R.name .. "(Rank " .. r .. ")")
end
local function rankLabel(key, r) return sname(key) .. " |cffaaaaaa(Rank " .. tostring(r) .. ")|r" end
local function resolve(b, u, forCombat)
  if type(b) ~= "table" or not b.kind or b.kind == "none" then return "none", nil, "|cff777777nothing|r" end
  if b.kind == "target" then return "target", nil, "Target" end
  if b.kind == "menu" then return "togglemenu", nil, "Menu" end
  if b.kind == "cure" then
    local list = S.HealAssistDispelButtonsList and S.HealAssistDispelButtonsList() or {}
    for _, c in ipairs(list) do
      if not b.cure or c.name == b.cure or (S.HealAssistCureBase and S.HealAssistCureBase(c) == b.cure) then
        return "spell", (L().castBy == "name") and c.name or c.id, c.name .. " |cffaaaaaa(" .. c.typeList .. ")|r"
      end
    end
    return "none", nil, tostring(b.cure or "Cure") .. " |cffff5555(not learned)|r"
  end
  local key = b.key
  local R = ranks(key)
  if not R or not R.max then return "none", nil, sname(key) .. " |cffff5555(not learned)|r" end
  local r, badge
  local list = S.HARL.list(key, R)                 -- r57: a tank's own ranks in use on a tank's frame
  local top = list[#list] or R.max
  if b.kind == "max" then r = top
  elseif b.kind == "rank" then
    local want = tonumber(b.rank) or 1
    for _, x in ipairs(list) do if x <= want then r = x end end
    r = r or list[1]
  else  -- smart = rank by where you click: the frame itself (a click outside the bar areas,
        -- or with the areas off) casts the fallback rank; the rank zones cast their own ranks
    local cm = CL().combat
    if cm == "mid" then r = list[ceil(#list / 2)] elseif cm == "low" then r = list[1] else r = top end
  end
  local short = SPELLS[key].group and (key == "CH" and "CH" or "G") or "R"
  badge = short .. r
  return "spell", castValue(key, r), rankLabel(key, r), badge, key, r
end
S.HealAssistResolve = resolve
function S.HealAssistRanksForTest(key) local R = ranks(key); return R and R.list or {} end
S.HARK.get = function(key) return ranks(key) end      -- r66: (tests: the whole rank entry)

-- the binding whose spell the frame marks show (left click, else the first spell binding)
local function primaryKey()
  local binds = CL().binds
  local b = binds["|1"]
  if type(b) == "table" and b.key and b.kind == "smart" and knownKey(b.key) then return b.key end
  for _, mod in ipairs(MODS) do for btn = 1, 5 do
    local x = binds[bindKey(mod, btn)]
    if type(x) == "table" and x.key and x.kind == "smart" and knownKey(x.key) then return x.key end
  end end
end
-- the click that casts exactly this rank of this spell (for the combat badge)
-- in combat: the click that casts the best rank for r (the highest bound rank not above r,
-- else the lowest bound one). "By where you click" clicks count with their fallback rank.
-- returns combo text ("Shift-L"), the rank that click casts
local function comboFor(key, r)
  local R = ranks(key)
  if not R or not R.max then return nil end
  local binds = CL().binds
  local cm = CL().combat
  local best, bestRank, low, lowRank
  -- r66: the ranks in use for these steps (a tank's own switches), as resolve() does
  local list = S.HARL.list(key, R)
  local top = list[#list] or R.max
  for _, mod in ipairs(MODS) do for btn = 1, 5 do
    local x = binds[bindKey(mod, btn)]
    if type(x) == "table" and x.key == key then
      local c
      if x.kind == "rank" then
        for _, k in ipairs(list) do if k <= (tonumber(x.rank) or 1) then c = k end end
        c = c or list[1]
      elseif x.kind == "max" then c = top
      elseif x.kind == "smart" then
        c = (cm == "mid" and list[ceil(#list / 2)]) or (cm == "low" and list[1]) or top
      end
      if c then
        local combo = bindShort(mod, btn)
        if c <= r and (not bestRank or c > bestRank) then best, bestRank = combo, c end
        if not lowRank or c < lowRank then low, lowRank = combo, c end
      end
    end
  end end
  if best then return best, bestRank end
  return low, lowRank
end

---------------------------------------------------------------------------
-- In-combat rank badge: the game hides health from addon code in combat, but it can
-- evaluate a curve on the health percent for us and hand the result straight to a
-- widget. One step curve per rank -> only the right "R3" label is visible.
---------------------------------------------------------------------------
local curveState = { ok = nil, scale = 1, sig = nil, list = {} }
S.HACurveState = curveState                        -- r66: (tests / missingPct read the scale)
local function newCurve(points)
  if not (C_CurveUtil and C_CurveUtil.CreateCurve) then return nil end
  local c = try(C_CurveUtil.CreateCurve)
  if not c then return nil end
  if c.SetType and Enum and Enum.LuaCurveType and Enum.LuaCurveType.Step then pcall(c.SetType, c, Enum.LuaCurveType.Step) end
  for _, p in ipairs(points) do pcall(c.AddPoint, c, p[1], p[2]) end
  return c
end
-- health-fraction window [lo, hi] -> points that are 1 inside, 0 outside
local function windowPoints(lo, hi, scale)
  local e = 0.0005
  local pts = {}
  if lo <= 0 then pts[#pts + 1] = { 0, 1 } else pts[#pts + 1] = { 0, 0 }; pts[#pts + 1] = { lo - e, 0 }; pts[#pts + 1] = { lo, 1 } end
  if hi < 1 then pts[#pts + 1] = { hi, 1 }; pts[#pts + 1] = { hi + e, 0 }; pts[#pts + 1] = { 1, 0 } else pts[#pts + 1] = { 1, 1 } end
  for _, p in ipairs(pts) do p[1] = p[1] * scale end
  return pts
end
-- rank windows of a spell: { { r, lo, hi } } in health fraction
local function computeWindows(key)
  local R = ranks(key)
  local out = {}
  if not R or not R.max then return out end
  local eff, f = {}, 0
  local list = S.HARL.list(key, R)                 -- r57: a tank's ranks in use on a tank's frame
  for i, r in ipairs(list) do f = max(f, th(key, r)); eff[i] = f end
  local below = S.HARL.cfg(key).below
  for i, r in ipairs(list) do
    local nextTh = eff[i + 1]
    local lo = nextTh and (1 - nextTh / 100) or 0
    local hi = 1 - eff[i] / 100
    if i == 1 and below ~= "skip" then hi = 1 end
    if hi > lo then out[#out + 1] = { r = r, lo = max(0, lo), hi = min(1, hi) } end
  end
  return out
end
-- rank windows + their signatures, worked out once per frame per spell: every frame's paint asked for
-- them several times (new tables each time = HealAssist's steady garbage); settings can only change
-- between frames, so this is always current
local rwCache, rwAt = {}, nil
local function rwEntry(key)
  if key == nil then return { list = computeWindows(key), marks = "", curves = "" } end
  local now = GetTime()
  if rwAt ~= now then wipe(rwCache); rwAt = now end
  local ck = (S.HARL.on() and S.HARL.has(key)) and (key .. "#T") or key     -- r57: a tank's steps cached apart
  local e = rwCache[ck]
  if not e then
    local list = computeWindows(key)
    local a, b = {}, {}
    for i, w in ipairs(list) do a[i] = w.r .. "/" .. w.hi; b[i] = w.r .. "/" .. w.lo .. "/" .. w.hi end
    e = { list = list, marks = table.concat(a, ","), curves = table.concat(b, ",") }
    rwCache[ck] = e
  end
  return e
end
-- (a copy of the list: some callers sort it in place; the windows themselves are never changed)
local function rankWindows(key)
  local src, out = rwEntry(key).list, {}
  for i = 1, #src do out[i] = src[i] end
  return out
end
-- does the game give 0-1 or 0-100 to a curve? (checked out of combat)
local function detectScale()
  if curveState.scaleChecked or combat() or not UnitHealthPercent then return end
  local p = try(UnitHealthPercent, "player")
  if type(p) == "number" and not isSecret(p) and p > 0 then
    curveState.scale = p > 1.5 and 100 or 1
    curveState.scaleChecked = true
    S.HACurveScale = curveState.scale              -- r66: missingPct reads it (curveState is declared after it)
  end
end
local function buildCurves(key)
  if S.HARL.on() then return S.HARL.run(nil, buildCurves, key) end   -- r57: one set of badge curves (Everyone's steps)
  -- r66: the scale is part of it: curves first built in combat (scale 1) are rebuilt once it is known
  local sig = key and (key .. ":" .. rwEntry(key).curves .. ":" .. curveState.scale) or ""
  if curveState.sig == sig then return curveState.list end
  curveState.sig, curveState.list = sig, {}
  if not key or curveState.ok == false then return curveState.list end
  if not UnitHealthPercent then curveState.ok = false; return curveState.list end
  for _, w in ipairs(rankWindows(key)) do
    local c = newCurve(windowPoints(w.lo, w.hi, curveState.scale))
    if not c then curveState.ok = false; curveState.list = {}; return curveState.list end
    curveState.list[#curveState.list + 1] = { r = w.r, curve = c, lo = w.lo, hi = w.hi }
  end
  -- check it once out of combat against our own numbers
  if curveState.ok == nil and not combat() and #curveState.list > 0 then
    local m = missingPct("player")
    local good = true
    if m then
      local f = 1 - m / 100
      for _, cv in ipairs(curveState.list) do
        local got = try(UnitHealthPercent, "player", false, cv.curve)
        if type(got) ~= "number" or isSecret(got) then good = false break end
        local want = (f >= cv.lo and f <= cv.hi) and 1 or 0
        if math.abs(got - want) > 0.5 then good = false break end
      end
      curveState.ok = good
    end
  end
  return curveState.list
end

---------------------------------------------------------------------------
-- Frames
---------------------------------------------------------------------------
local anchor, header, kids = nil, nil, {}
local test = { on = false, size = 5, frames = {}, data = {} }   -- test mode (see below)
S.HATestState = test                               -- r66: (tests)
local placeTest
local pending = false
local function classRGB(u)
  local _, cls = try(UnitClass, u)
  if type(cls) == "string" and not isSecret(cls) then
    local c = (C_ClassColor and C_ClassColor.GetClassColor and try(C_ClassColor.GetClassColor, cls)) or (RAID_CLASS_COLORS and RAID_CLASS_COLORS[cls])
    if c then return c.r, c.g, c.b end
  end
  return 0.3, 0.85, 0.4
end

---------------------------------------------------------------------------
-- r55 (broadcast B-18): round corners for every box, bar, icon and button on the frames (0-12, or
-- CollectiveUI's number when it sets one) and an editor for the frame's parts (user, via B-18: "make sure
-- all squares have a roundness on them and the roundness is adjustable for all things in every look, also
-- every addon that has a ui aspect should have a full editor like the toque").
-- Editor: each part (name, health text, role icon, timers, cure buttons ...) is "wrapped" where it is made:
-- where the addon puts it is noted, and the part's own offset, size, strength, colour and "when it shows"
-- are laid over that - on every frame at once (also test mode and the editor's preview).
-- Saved in look.ed[part] = { x, y, s (size, 1 = as it came), o (strength), hide, col = { r, g, b }, when }.
---------------------------------------------------------------------------
do
local E = { regs = setmetatable({}, { __mode = "k" }), byId = {} }
S.HAE = E
E.PARTS = {
  { id = "name", label = "Name", kind = "text" },
  { id = "health", label = "Health text", kind = "text" },
  { id = "status", label = "Dead / offline", kind = "text" },
  { id = "range", label = "OOR / LOS", kind = "text" },
  { id = "cure", label = "Debuff type text", kind = "text", noColour = true },     -- (its text carries the type's colour)
  { id = "role", label = "Role icon", kind = "art" },
  { id = "timers", label = "Timers", kind = "frame" },
  { id = "debuffs", label = "Debuff icons", kind = "frame" },
  { id = "soul", label = "Weakened Soul", kind = "frame" },
}
for _, p in ipairs(E.PARTS) do E.PARTS[p.id] = p end
-- the old all-cure-buttons part: not listed any more, still read as the starting point of each cure button
E.PARTS.curebtns = { id = "curebtns", label = "Cure buttons", kind = "button", cure = true }
-- r60: each cure button is a part of its own ("cure:<spell name>", user: "all the cure buttons should be
-- separate not grouped in the editor"); "curebtns" still counts for any cure without its own settings
function E.curePart(info)
  local id = "cure:" .. info.name
  if not E.PARTS[id] then E.PARTS[id] = { id = id, label = info.name, kind = "button", cure = true } end
  return id
end
local function isCure(id) return type(id) == "string" and (id == "curebtns" or id:sub(1, 5) == "cure:") end
E.isCure = isCure
-- r60: the edits for each group size (user: "a drop down to select group/raid frames 10/20/40, since they are
-- all different sizes"). Party's are look.ed (as before); a raid size uses Party's until it gets its own
-- (look.edBy[size], made by its first change as a copy of Party's).
E.SIZES = { { "5", "Party" }, { "10", "Raid of 10" }, { "20", "Raid of 20" }, { "40", "Raid of 40" } }
-- real frames: the size taken on out of a fight (a raid that grows past 10 / 20 in a fight changes after it)
function E.keyFor(b)
  if b and b.haPreview then return E.pvKey or "5" end
  if not E.liveKey then E.liveKey = S.HAP.size() end
  return E.liveKey
end
-- r61: EllesmereUI's frames have their own changes (user: "a toggle to edit the ellesmere look, cause our
-- frames and the ellesmere frames are different"): look.edEui[size]; a raid size uses the party's EllesmereUI
-- changes until it gets its own; nothing is taken from HealAssist's own frames (presets to start)
local NOED = {}
function E.euiOf(b) return b and (b.haForeign or (b.haPreview and E.pvEui)) and true or false end
function E.setFor(key, create, eui)
  local l = L()
  if eui then
    key = key or "5"
    local t = type(l.edEui) == "table" and l.edEui or nil
    if t and type(t[key]) == "table" then return t[key] end
    if not create then return (t and key ~= "5" and type(t["5"]) == "table") and t["5"] or NOED end
    if not t then t = {}; l.edEui = t end
    t[key] = (key ~= "5" and type(t["5"]) == "table") and S.HAP.copy(t["5"]) or {}
    return t[key]
  end
  if type(l.ed) ~= "table" then l.ed = {} end
  if key == "5" or key == nil then return l.ed end
  local by = l.edBy
  if type(by) == "table" and type(by[key]) == "table" then return by[key] end
  if not create then return l.ed end
  if type(by) ~= "table" then by = {}; l.edBy = by end
  by[key] = S.HAP.copy(l.ed)
  return by[key]
end
function E.own(key, eui)
  local by = eui and L().edEui or L().edBy
  return (key == "5" and not eui) or (type(by) == "table" and type(by[key]) == "table")
end
-- the set the editor changes (the size picked in it, HealAssist's or EllesmereUI's frames)
function E.eds() return E.setFor(E.pvKey or "5", true, E.pvEui) end
function E.get(id, b)
  local t = E.setFor(E.keyFor(b), false, E.euiOf(b))
  local v = t[id]
  if type(v) ~= "table" and id ~= "curebtns" and isCure(id) then v = t.curebtns end
  return type(v) == "table" and v or nil
end
-- pvOnly: only the editor's preview now (while dragging); the real frames follow on mouse-up
function E.set(id, k, v, pvOnly)
  local t = E.eds()
  if type(t[id]) ~= "table" and id ~= "curebtns" and isCure(id) and type(t.curebtns) == "table" then t[id] = S.HAP.copy(t.curebtns) end   -- (keeps what all buttons had)
  t[id] = type(t[id]) == "table" and t[id] or {}
  t[id][k] = v
  if next(t[id]) == nil and not (id ~= "curebtns" and isCure(id)) then t[id] = nil end   -- (a cure button keeps its own, even empty)
  E.refresh(id, pvOnly)
end
local function fight() return (S.HAG and S.HAG.fighting) or combat() end
local function plain(v) return type(v) == "number" and not isSecret(v) end
-- how strong a part shows: hidden 0, "only in fights" outside one 0 (the editor's preview shows everything)
function E.k(m)
  local pv = m.owner and m.owner.haPreview
  if pv and E.pvEui and not isCure(m.id) then return 0 end   -- r61: their frame draws its own name, health...
  local v = E.get(m.id, m.owner)
  if not v then return 1 end
  if v.hide then return pv and 0.25 or 0 end
  if not pv and ((v.when == "fight" and not fight()) or (v.when == "calm" and fight())) then return 0 end
  return tonumber(v.o) or 1
end
function E.hidden(id, b) local v = E.get(id, b); return v and v.hide and true or false end
function E.apply(r)
  local m = E.regs[r]
  if not m then return end
  local v = E.get(m.id, m.owner) or {}
  local s = tonumber(v.s) or 1
  local cls = m.cls
  -- in a fight nothing but text and pictures moves (frames hanging off the secure buttons are locked then)
  local locked = combat() and (m.protected or m.kind == "frame" or m.kind == "button")
  if m.kind ~= "button" and m.kind ~= "alpha" and not locked then
    if #m.at > 0 then
      cls.ClearAllPoints(r)
      for _, q in ipairs(m.at) do
        local x, y = (q[4] or 0) + (tonumber(v.x) or 0), (q[5] or 0) + (tonumber(v.y) or 0)
        if m.kind == "frame" then x, y = x / s, y / s end
        pcall(cls.SetPoint, r, q[1], q[2], q[3], x, y)
      end
    end
    if m.kind == "frame" then pcall(cls.SetScale, r, s)
    elseif m.kind == "text" then
      if m.font and m.font[1] then pcall(cls.SetFont, r, m.font[1], max(4, (m.font[2] or 10) * s), m.font[3]) end
    elseif m.size then pcall(cls.SetSize, r, m.size[1] * s, m.size[2] * s) end
  end
  local col = type(v.col) == "table" and v.col or nil
  if m.kind == "text" then
    if col then pcall(cls.SetTextColor, r, col[1] or 1, col[2] or 1, col[3] or 1, (m.col and m.col[4]) or 1)
    elseif m.col then pcall(cls.SetTextColor, r, m.col[1], m.col[2], m.col[3], m.col[4]) end
  elseif m.kind == "art" then
    if col then pcall(cls.SetVertexColor, r, col[1] or 1, col[2] or 1, col[3] or 1)
    elseif m.vcol then pcall(cls.SetVertexColor, r, m.vcol[1], m.vcol[2], m.vcol[3], m.vcol[4]) end
  end
  local k = E.k(m)
  if m.bool then pcall(cls.SetAlphaFromBoolean, r, m.bool[1], (m.bool[2] or 1) * k, (m.bool[3] or 0) * k)
  else pcall(cls.SetAlpha, r, (m.want or 1) * k) end
end
function E.refresh(id, pvOnly)
  local pv = E.win and E.win.pv
  -- r66: only this part's regions (E.byId), not a walk over every region of every frame
  local set = E.byId[id]
  if set then
    for r in pairs(set) do
      local m = E.regs[r]
      if m and m.id == id and (not pvOnly or m.owner == pv) then pcall(E.apply, r) end
    end
  end
  if isCure(id) then
    if pvOnly then if pv then pcall(S.HealAssistDispelButtons, pv) end
    elseif S.HAERefreshCure then pcall(S.HAERefreshCure) end
  end
end
function E.refreshAll()
  local seen = {}
  for _, m in pairs(E.regs) do if not seen[m.id] then seen[m.id] = true; E.refresh(m.id) end end
  for _, p in ipairs(E.PARTS) do if not seen[p.id] then E.refresh(p.id) end end
  if not seen.curebtns then E.refresh("curebtns") end
end
-- the group size changed: the real frames take that size's edits (out of a fight)
function E.sizeChanged() if not combat() then E.liveKey = S.HAP.size(); E.refreshAll() end end
-- a region taken on as one part now belongs to another (a cure button that got another spell)
function E.reid(r, id)
  local m = E.regs[r]
  if not m or m.id == id then return end
  if E.byId[m.id] then E.byId[m.id][r] = nil end
  m.id = id
  E.byId[id] = E.byId[id] or setmetatable({}, { __mode = "k" })
  E.byId[id][r] = true
  pcall(E.apply, r)
end
-- a fight started / ended: only the strength changes (allowed in combat)
function E.fightChanged()
  for r, m in pairs(E.regs) do
    local v = E.get(m.id, m.owner)
    if v and v.when then
      local k = E.k(m)
      if m.bool then pcall(m.cls.SetAlphaFromBoolean, r, m.bool[1], (m.bool[2] or 1) * k, (m.bool[3] or 0) * k)
      else pcall(m.cls.SetAlpha, r, (m.want or 1) * k) end
    end
  end
end
-- take a part on: from now on its place, size, strength and colour go through here
-- kind: as the part says; "alpha" = only its strength (a second region of a part: the badge's pill)
-- cure buttons ("button") only get their strength here: their place and size come from their own layout
function E.wrap(r, id, owner, kind)
  if not r or E.regs[r] then return r end
  local p = E.PARTS[id]
  if not p then return r end
  local mt = getmetatable(r)
  local cls = mt and mt.__index
  if type(cls) ~= "table" then return r end
  kind = kind or p.kind
  local m = { id = id, owner = owner, at = {}, want = 1, cls = cls, kind = kind }
  local okp, prot = pcall(r.IsProtected, r)
  m.protected = okp and prot and true or false
  for i = 1, (r.GetNumPoints and r:GetNumPoints() or 0) do
    local a, rel, b, x, y = r:GetPoint(i)
    if a and not isSecret(a) and plain(x or 0) and plain(y or 0) then m.at[#m.at + 1] = { a, rel, b, x or 0, y or 0 } end
  end
  local a0 = r.GetAlpha and r:GetAlpha()
  if plain(a0) then m.want = a0 end
  if kind == "button" or kind == "alpha" then
  elseif kind == "text" then
    local f, sz, fl = r:GetFont()
    if f and plain(sz) then m.font = { f, sz, fl } end
    local cr, cg, cb, ca = r:GetTextColor()
    if plain(cr) and plain(cg) and plain(cb) then m.col = { cr, cg, cb, plain(ca) and ca or 1 } end
    r.SetFont = function(o, f2, size, flags) m.font = { f2, size, flags }; local s = tonumber((E.get(m.id, owner) or {}).s) or 1; return cls.SetFont(o, f2, max(4, (size or 10) * s), flags) end
    r.SetTextColor = function(o, R, G, B, A)
      if not (isSecret(R) or isSecret(G) or isSecret(B) or isSecret(A)) then m.col = { R, G, B, A or 1 } end
      local c = (E.get(m.id, owner) or {}).col
      if type(c) == "table" then return cls.SetTextColor(o, c[1] or 1, c[2] or 1, c[3] or 1, (not isSecret(A) and A) or 1) end
      return cls.SetTextColor(o, R, G, B, A)
    end
  else
    local w, h = r:GetSize()
    if plain(w) and plain(h) and kind ~= "frame" then m.size = { w, h } end
    if kind ~= "frame" then
      r.SetSize = function(o, w2, h2) if plain(w2) and plain(h2) then m.size = { w2, h2 } end local s = tonumber((E.get(m.id, owner) or {}).s) or 1
        if plain(w2) and plain(h2) then return cls.SetSize(o, w2 * s, h2 * s) end return cls.SetSize(o, w2, h2) end
    end
    if kind == "art" then
      m.vcol = { 1, 1, 1, 1 }
      r.SetVertexColor = function(o, R, G, B, A)
        if not (isSecret(R) or isSecret(G) or isSecret(B) or isSecret(A)) then m.vcol = { R, G, B, A or 1 } end
        local c = (E.get(m.id, owner) or {}).col
        if type(c) == "table" then return cls.SetVertexColor(o, c[1] or 1, c[2] or 1, c[3] or 1, (not isSecret(A) and A) or 1) end
        return cls.SetVertexColor(o, R, G, B, A)
      end
    end
  end
  if kind ~= "button" and kind ~= "alpha" then
  r.ClearAllPoints = function(o) wipe(m.at); return cls.ClearAllPoints(o) end
  r.SetAllPoints = function(o, to)
    to = to or o:GetParent(); wipe(m.at)
    m.at[1], m.at[2] = { "TOPLEFT", to, "TOPLEFT", 0, 0 }, { "BOTTOMRIGHT", to, "BOTTOMRIGHT", 0, 0 }
    return E.apply(o)
  end
  r.SetPoint = function(o, a, b, c, x, y)
    if type(b) == "number" then b, c, x, y = nil, nil, b, c elseif type(c) == "number" then c, x, y = nil, c, x end
    b = b or o:GetParent(); c = c or a; x, y = x or 0, y or 0
    if type(b) == "string" then b = _G[b] end
    local e
    for _, q in ipairs(m.at) do if q[1] == a then e = q end end
    if not e then e = {}; m.at[#m.at + 1] = e end
    e[1], e[2], e[3], e[4], e[5] = a, b, c, x, y
    local v = E.get(m.id, owner) or {}
    local s = tonumber(v.s) or 1
    local ax, ay = x + (tonumber(v.x) or 0), y + (tonumber(v.y) or 0)
    if m.kind == "frame" then ax, ay = ax / s, ay / s end
    return cls.SetPoint(o, a, b, c, ax, ay)
  end
  end
  r.SetAlpha = function(o, a)
    m.bool = nil
    if isSecret(a) then if E.k(m) > 0 then return cls.SetAlpha(o, a) end return cls.SetAlpha(o, 0) end
    m.want = a
    return cls.SetAlpha(o, (a or 1) * E.k(m))
  end
  if cls.SetAlphaFromBoolean then
    r.SetAlphaFromBoolean = function(o, val, a, b2) m.bool = { val, a, b2 }; local k = E.k(m); return cls.SetAlphaFromBoolean(o, val, (a or 1) * k, (b2 or 0) * k) end
  end
  E.regs[r] = m
  E.byId[id] = E.byId[id] or setmetatable({}, { __mode = "k" })
  E.byId[id][r] = true
  pcall(E.apply, r)
  return r
end

-- round corners ------------------------------------------------------------
local RD = { clips = setmetatable({}, { __mode = "k" }), rings = setmetatable({}, { __mode = "k" }), last = 0 }
S.HARD = RD
-- the corner pictures live in the HealAssist folder (also when Command Center runs this file)
function RD.media()
  if RD.path ~= nil then return RD.path or nil end
  local A = C_AddOns
  local ok = true
  if A and A.DoesAddOnExist then local o, e = pcall(A.DoesAddOnExist, "HealAssist"); ok = o and e and true or false
  elseif A and A.GetAddOnInfo then local o, n, _, _, _, why = pcall(A.GetAddOnInfo, "HealAssist"); ok = o and n ~= nil and why ~= "MISSING" end
  RD.path = ok and "Interface\\AddOns\\HealAssist\\Media\\Round\\" or false
  return RD.path or nil
end
-- 0 (square) to 12; CollectiveUI's number wins when it sets one
function RD.value()
  local hub = rawget(_G, "TheCollectiveHub")
  local r = type(hub) == "table" and hub.round
  if plain(r) then return max(0, min(12, floor(r + 0.5))), true end
  return max(0, min(12, floor((tonumber(L().round) or 5) + 0.5))), false
end
local function sizeOf(o) local w, h = o:GetSize(); return plain(w) and w or 0, plain(h) and h or 0 end
local function doClip(c)
  local t = c.t
  local w0, h0 = c.host:GetSize()
  if not c.size and (isSecret(w0) or isSecret(h0)) then return end   -- size hidden from us: keep the corners it has
  local w, h = sizeOf(c.host)
  if c.size then w, h = c.size, c.size end
  local m, r, path = min(w, h), RD.value(), RD.media()
  local k = (r > 0 and m > 0 and path) and max(1, min(8, floor(r / (m / 2) * 8 + 0.5))) or 0
  local tall = h > w
  if c.k == k and c.m == m and c.tall == tall then return end
  c.k, c.m, c.tall = k, m, tall
  if k == 0 then
    if c.on then c.on = nil; pcall(t.RemoveMaskTexture, t, c.a); pcall(t.RemoveMaskTexture, t, c.b) end
    return
  end
  if not c.a then local p = c.parent or t:GetParent(); c.a, c.b = p:CreateMaskTexture(), p:CreateMaskTexture() end
  c.a:SetTexture(path .. (tall and "cT" or "cL") .. k, "CLAMPTOWHITE", "CLAMPTOWHITE")
  c.b:SetTexture(path .. (tall and "cB" or "cR") .. k, "CLAMPTOWHITE", "CLAMPTOWHITE")
  c.a:ClearAllPoints(); c.b:ClearAllPoints()
  c.a:SetPoint("TOPLEFT", c.host); c.b:SetPoint("BOTTOMRIGHT", c.host)
  if tall then c.a:SetPoint("TOPRIGHT", c.host); c.b:SetPoint("BOTTOMLEFT", c.host); c.a:SetHeight(m); c.b:SetHeight(m)
  else c.a:SetPoint("BOTTOMLEFT", c.host); c.b:SetPoint("TOPRIGHT", c.host); c.a:SetWidth(m); c.b:SetWidth(m) end
  if not c.on then c.on = true; pcall(t.AddMaskTexture, t, c.a); pcall(t.AddMaskTexture, t, c.b) end
end
-- a host frame that changes size gets its corners again (a texture host is sized with its frame)
RD.hosts = setmetatable({}, { __mode = "k" })
local function follow(host, c)
  if not host or not host.HookScript or (host.GetObjectType and host:GetObjectType() == "Texture") then return end
  local set = RD.hosts[host]
  if not set then
    set = setmetatable({}, { __mode = "k" }); RD.hosts[host] = set
    pcall(host.HookScript, host, "OnSizeChanged", function(h)
      if combat() then RD.dirty = true return end
      for q in pairs(RD.hosts[h] or {}) do pcall(doClip, q) end
      if RD.rings[h] then pcall(RD.ring, h) end
    end)
  end
  set[c] = true
end
-- cut the corners of a texture (host: whose corners; size: when it is a square of known size)
function RD.clip(t, host, size, parent)
  if not t or not t.AddMaskTexture then return t end
  local c = RD.clips[t] or { t = t }
  c.host, c.size, c.parent, c.k = host or t, size, parent, nil
  RD.clips[t] = c
  follow(c.host, c)
  pcall(doClip, c)
  return t
end
-- the dark sweep of a cooldown (timer icons) gets the same corners
RD.sweeps = setmetatable({}, { __mode = "k" })
local function doSweep(cd, size)
  local r, path = RD.value(), RD.media()
  local k = (r > 0 and path and size > 0) and max(1, min(8, floor(r / (size / 2) * 8 + 0.5))) or 0
  if RD.sweeps[cd] == k then return end
  RD.sweeps[cd] = k
  pcall(cd.SetSwipeTexture, cd, k > 0 and (path .. "q" .. k) or "Interface\\Buttons\\WHITE8X8", 0, 0, 0, 0.72)
end
function RD.sweep(cd, size) if cd and cd.SetSwipeTexture then cd.haSweepSize = size; RD.sweeps[cd] = -1; doSweep(cd, size) end end
-- a thin rounded line round something (the target outline): the square line shows while the roundness is 0
function RD.ring(f, square, r1, g1, b1, a1)
  local ring = RD.rings[f]
  if not ring then
    ring = { t = f:CreateTexture(nil, "OVERLAY"), square = square, col = { r1 or 1, g1 or 1, b1 or 1, a1 or 1 } }
    ring.t:SetPoint("TOPLEFT"); ring.t:SetPoint("BOTTOMRIGHT")
    RD.rings[f] = ring
  end
  local r, path = RD.value(), RD.media()
  local w, h = sizeOf(f)
  local m = min(w, h)
  if m > 0 then r = min(r, max(0, floor(m / 2) - 1)) end
  if r > 0 and path then
    if ring.r ~= r then
      ring.r = r
      ring.t:SetTexture(path .. "e" .. r)
      local g = min(r + 3, 15)
      if ring.t.SetTextureSliceMargins then pcall(ring.t.SetTextureSliceMargins, ring.t, g, g, g, g) end
    end
    ring.t:SetVertexColor(ring.col[1], ring.col[2], ring.col[3], ring.col[4]); ring.t:Show()
    if ring.square and ring.square.SetBackdropBorderColor then ring.square:SetBackdropBorderColor(0, 0, 0, 0) end
  else
    ring.r = nil; ring.t:Hide()
    if ring.square and ring.square.SetBackdropBorderColor then ring.square:SetBackdropBorderColor(ring.col[1], ring.col[2], ring.col[3], ring.col[4]) end
  end
end
function RD.reclip(t) local c = t and RD.clips[t]; if c then c.k = nil; pcall(doClip, c) end end
-- a piece sized by its text or its icons (no size event for those): looked at again; in a fight after it
function RD.fit(t) local c = t and RD.clips[t]; if not c then return end if combat() then RD.dirty = true else pcall(doClip, c) end end
-- every corner whose host is this frame or one of its pieces (the editor's preview, fake icons)
function RD.under(f)
  if combat() then RD.dirty = true return end
  for _, c in pairs(RD.clips) do
    local h = c.host
    local ok, par = pcall(h.GetParent, h)
    if h == f or (ok and (par == f or (par and par.GetParent and par:GetParent() == f))) then pcall(doClip, c) end
  end
end
-- every corner again where the size or the number changed (each one checks; unchanged ones cost nothing)
function RD.all()
  if combat() then RD.dirty = true return end
  for _, c in pairs(RD.clips) do pcall(doClip, c) end
  for f in pairs(RD.rings) do pcall(RD.ring, f) end
  for cd in pairs(RD.sweeps) do pcall(doSweep, cd, cd.haSweepSize or 14) end
  RD.last, RD.dirty = RD.value(), nil
end
-- CollectiveUI's number can change while playing: looked at with the frames' tick (in a fight: after it)
function RD.watch() if RD.value() ~= RD.last then RD.all() end end
function RD.afterFight() if RD.dirty then RD.all() end end
-- a frame: its background, bar, highlight, target line
function RD.frame(b)
  if b.haRounded then return end
  b.haRounded = true
  RD.clip(b.bg, b); RD.clip(b.hl, b)
  if b.badgeBg then RD.clip(b.badgeBg, b.badgeBg) end
  if b.hp then RD.clip(b.hp:GetStatusBarTexture(), b.hp, nil, b.hp); RD.clip(b.hp.bg, b.hp) end
  if b.tgt then local th = UI:Theme(); local g = th.gold or { 1, 0.82, 0 }; RD.ring(b.tgt, b.tgt, g[1], g[2], g[3], 1) end
end
-- an icon (timers, debuffs, cure buttons): the picture and the dark edge round it
function RD.icon(icon, edge, host, size)
  RD.clip(icon, host or icon, size)
  if edge then RD.clip(edge, edge, size and size + 2 or nil) end
end
end

local function styleKid(b)
  if b.haStyled then return end
  b.haStyled = true
  b:RegisterForClicks("AnyUp")
  local th0 = UI:Theme()
  b.bg = b:CreateTexture(nil, "BACKGROUND"); b.bg:SetAllPoints(); b.bg:SetColorTexture(0, 0, 0, 0.75)
  b.hp = CreateFrame("StatusBar", nil, b)
  b.hp:SetPoint("TOPLEFT", 1, -1); b.hp:SetPoint("BOTTOMRIGHT", -1, 1)
  b.hp:SetStatusBarTexture(WHITE); b.hp:SetMinMaxValues(0, 1); b.hp:SetValue(1)
  b.hp.bg = b.hp:CreateTexture(nil, "BACKGROUND"); b.hp.bg:SetAllPoints(); b.hp.bg:SetColorTexture(0.12, 0.05, 0.05, 0.9)
  b.over = CreateFrame("Frame", nil, b); b.over:SetAllPoints(); b.over:SetFrameLevel(b.hp:GetFrameLevel() + 3)
  b.name = UI:Text(b.over, "", "small", "CENTER"); b.name:SetPoint("TOP", 0, -6); b.name:SetPoint("LEFT", 5, 0); b.name:SetPoint("RIGHT", -5, 0); b.name:SetWordWrap(false)
  b.status = UI:Text(b.over, "", "small", "CENTER"); b.status:SetPoint("BOTTOM", 0, 5); b.status:SetTextColor(0.8, 0.8, 0.8)
  b.dispelText = UI:Text(b.over, "", "small", "CENTER"); b.dispelText:SetPoint("CENTER", 0, -1)
  b.hpText = UI:Text(b.over, "", "small", "LEFT"); b.hpText:SetPoint("BOTTOMLEFT", 5, 5); b.hpText:SetTextColor(1, 1, 1)
  b.badge = UI:Text(b.over, "", "small", "RIGHT"); b.badge:SetPoint("BOTTOMRIGHT", -6, 5)
  -- a small dark pill behind the rank badge so it reads on any class colour
  b.badgeBg = b.over:CreateTexture(nil, "ARTWORK")
  b.badgeBg:SetColorTexture(0, 0, 0, 0.55)
  b.badgeBg:SetPoint("TOPLEFT", b.badge, "TOPLEFT", -3, 2); b.badgeBg:SetPoint("BOTTOMRIGHT", b.badge, "BOTTOMRIGHT", 3, -2)
  b.badgeBg:Hide()
  -- outlined text: readable on bright bars (priest white, rogue yellow)
  for _, fs in ipairs({ b.name, b.status, b.hpText, b.badge }) do
    local font, size = fs:GetFont()
    if font then fs:SetFont(font, size, "OUTLINE") end
    fs:SetShadowOffset(0, 0)
  end
  b.cbadges = {}
  b.marks, b.markNums = {}, {}
  b.hl = b:CreateTexture(nil, "HIGHLIGHT"); b.hl:SetAllPoints(); b.hl:SetColorTexture(1, 1, 1, 0.12)
  b.tgt = CreateFrame("Frame", nil, b, BACKDROP_T); b.tgt:SetPoint("TOPLEFT", -1, 1); b.tgt:SetPoint("BOTTOMRIGHT", 1, -1)
  if b.tgt.SetBackdrop then b.tgt:SetBackdrop({ edgeFile = WHITE, edgeSize = 1 }); b.tgt:SetBackdropBorderColor(C(th0.gold)) end
  b.tgt:SetFrameLevel(b.over:GetFrameLevel() + 1); b.tgt:Hide()
  b.haLabel = {}
  b:HookScript("OnEnter", function(self) S.HealAssistTooltip(self) end)
  b:HookScript("OnLeave", function(self) GameTooltip:Hide(); if S.HealAssistReachLeave then S.HealAssistReachLeave(self) end end)
  b:HookScript("PostClick", function(self, button) if S.HealAssistNoteClick then S.HealAssistNoteClick(self, button) end end)
  b:HookScript("PreClick", function(self, button) if S.HALOS then pcall(S.HALOS.clicked, self, button) end end)   -- r53: before the cast
  -- r55: the editor's parts and the round corners
  local E = S.HAE
  E.wrap(b.name, "name", b); E.wrap(b.hpText, "health", b); E.wrap(b.status, "status", b)
  E.wrap(b.dispelText, "cure", b)                   -- (r60: no rank badge part: that badge went in r42)
  S.HARD.frame(b)
end

-- rank marks on the health bar: a thin line where each rank's step starts
local function layoutMarks(b, key)
  -- r57: with this frame's steps (paint already runs that way; other addons' frames are drawn from elsewhere)
  if S.HARL.ctx == nil and not b.fakeIndex then return S.HARL.run(b, layoutMarks, b, key) end
  local l = L()
  local tankSteps = key and S.HARL.on() and S.HARL.has(key) or false   -- r57: blue marks = the tank's steps
  local sig = (key or "") .. ":" .. tostring(l.marks) .. ":" .. tostring(l.markNums) .. ":" .. floor(b:GetWidth() + 0.5) .. ":" .. (curveState.sig or "") .. ":" .. tostring(tankSteps)
  if key then sig = sig .. rwEntry(key).marks end
  if b.haMarkSig == sig then return end
  b.haMarkSig = sig
  for _, m in ipairs(b.haMarks or b.marks) do m:Hide() end
  for _, m in ipairs(b.haMarkNums or b.markNums) do m:Hide() end
  if not key or not l.marks or b.haNoRanks then return end
  local hp, over, marks, nums = b.haHp or b.hp, b.haOver or b.over, b.haMarks or b.marks, b.haMarkNums or b.markNums   -- r52: ha- fields on other addons' frames
  local w = hp:GetWidth()
  if isSecret(w) then w = nil end
  -- r66: no width yet (a bar not laid out): drawn from the look's width, but done again on the next paint
  if not w or w <= 0 then w = (l.w or 90) - 2; b.haMarkSig = nil end
  local i, lastX = 0, nil
  for idx, win in ipairs(rankWindows(key)) do
    local x = floor(w * win.hi + 0.5)
    -- one short tick per rank step at the top edge; steps closer than 6 px share one tick
    if (idx > 1 or win.hi < 1) and x > 2 and x < w - 1 and (not lastX or math.abs(lastX - x) >= 6) then
      lastX = x
      i = i + 1
      local m = marks[i]
      if not m then m = over:CreateTexture(nil, "OVERLAY"); m:SetSize(2, 4); marks[i] = m end
      if tankSteps then m:SetColorTexture(0.3, 0.6, 1, 0.95) else m:SetColorTexture(0, 0, 0, 0.6) end
      m:ClearAllPoints(); m:SetPoint("TOP", hp, "TOPLEFT", x, 0); m:Show()
      if l.markNums then
        local n = nums[i]
        if not n then n = over:CreateFontString(nil, "OVERLAY"); n:SetFont(STANDARD_TEXT_FONT, 8, "OUTLINE"); n:SetTextColor(1, 1, 1, 0.8); nums[i] = n end
        n:ClearAllPoints(); n:SetPoint("TOP", m, "BOTTOM", 0, -1); n:SetText(win.r); n:Show()
      end
    end
  end
end


---------------------------------------------------------------------------
-- Health hidden from addons (WoW Forever hides UnitHealth even out of combat - seen in
-- the user's click log 2026-11-20: hp/percent "secret", only max health readable).
-- r66: the old "game picks the rank from a curve" click / badge (unused since r42 / r47) is gone;
-- the raid letter badges still use curves (buildCurves).
---------------------------------------------------------------------------
local function healthHidden(u)
  local cur = try(UnitHealth, u)
  return isSecret(cur) or (u and exists(u) and type(cur) ~= "number")
end

local function setAttr(b, k, v)
  -- compare with the real attribute: the secure click snippet changes some in combat
  local cur = b:GetAttribute(k)
  if not isSecret(cur) and not isSecret(v) and cur == v then return end
  b:SetAttribute(k, v)
  b.haWrites = (b.haWrites or 0) + 1         -- r66: lets the EllesmereUI tick skip remember() when nothing was written
end
-- point the clicks of one frame at the right spells (out of combat only)

---------------------------------------------------------------------------
-- Raid mode: smaller frames in group columns, and four ways to pick a rank that fit small
-- frames - mixed however the player likes (each one is its own switch):
--   tiers   three click areas on the bar: heavy (left third, where a low bar ends), medium,
--           light (right third) - each casts a rank of your main heal you pick (or auto)
--   keys    hover a frame and press a key (1-5 by default) = cast that key's spell / rank on them
--           (override bindings set by a secure OnEnter snippet, like Clique - works in combat)
--   mag     magnifier: hovering a small frame pops up a full-size frame beside it with the
--           normal rank zones and badges; click on the big one (secure snippet, works in combat)
--   badges  a letter on the frame says which modifier click fits their missing health
--           (S = Shift, C = Ctrl, L = plain left click; Alt + left click always targets), drawn from the game's health
-- When: in a raid group (default), always, or never. The heal-over-time icons have their own
-- corner and size for raid frames.
---------------------------------------------------------------------------
do
local RDEF = { when = "raid", w = 72, h = 34, perCol = 5, spacing = 2, names = 6,
  tiers = true, keys = false, mag = false, badges = false, magScale = 1.3, magSide = "RIGHT",
  hotPos = "TOPRIGHT", hotSize = 10 }
S.HAP.raidDefaults = RDEF                 -- r57: imported raid settings are checked against these
local KEYDEF = { { key = "1", spell = "main", rank = "tier1" }, { key = "2", spell = "main", rank = "tier2" },
  { key = "3", spell = "main", rank = "tier3" }, { key = "4", spell = "main", rank = "top" }, { key = "5", spell = "group", rank = "top" } }
local GROUPKEY = { SHAMAN = "CH", PRIEST = "POH" }
RAID.TIERNAME = { "Light", "Medium", "Heavy" }
function RAID.cfg()
  local l = L()
  local r = type(l.raid) == "table" and l.raid or {}
  l.raid = r
  for k, v in pairs(RDEF) do if r[k] == nil then r[k] = v end end
  if type(r.keyList) ~= "table" then
    r.keyList = {}
    for i, d in ipairs(KEYDEF) do r.keyList[i] = { key = d.key, spell = d.spell, rank = d.rank } end
  end
  for i = 1, 5 do                                  -- r66: always 5 rows (the Raid tab and hover keys read all 5)
    if type(r.keyList[i]) ~= "table" then r.keyList[i] = { key = "", spell = "none", rank = "top" } end
  end
  if type(r.tier) ~= "table" then r.tier = {} end
  for _, row in ipairs(r.keyList) do if type(row) == "table" and row.rank == "smart" then row.rank = "top" end end   -- r47: no health guess
  return r
end
-- is raid mode on? forTest: test mode with a raid-sized made-up group previews it
function RAID.on(forTest)
  local r = RAID.cfg()
  if r.when == "never" then return false end
  if r.when == "always" or forTest then return true end
  return (IsInRaid and IsInRaid()) and true or false
end
-- raid look as laid out right now (the layout waits for the end of a fight, so the rest waits with it)
RAID.applied = false
function RAID.frame(b)
  if b and b.haPreview then local k = S.HAE and S.HAE.pvKey; return (k and k ~= "5") and true or false end   -- r60: the editor's size
  return RAID.applied and b and not b.haMag and not b.haForeign and b ~= S.HealAssistSelfBtn and true or false
end
function RAID.dims(forTest)
  local l = L()
  if RAID.on(forTest) then local r = RAID.cfg(); return r.w, r.h, r.perCol, r.spacing, "cols" end
  return l.w, l.h, l.perCol, l.spacing, l.orient
end
-- the three tier ranks of a spell: chosen ones (snapped to a rank you know) or auto
local trCache = {}
function RAID.tierRanks(key)
  local R = key and ranks(key)
  if not R or not R.max then return nil end
  -- r66: a tank's own rank switches count (S.HARL.list), so tanks get their own cache entry ("#T")
  local list = S.HARL.list(key, R)
  local n, t = #list, RAID.cfg().tier
  local ck = S.HARL.on() and (key .. "#T") or key
  local c = trCache[ck]
  local ls = (list == R.list) and "" or table.concat(list, ",")   -- (a tank's list is made new each time)
  if c and c.R == R and c.ls == ls and c.t1 == t[1] and c.t2 == t[2] and c.t3 == t[3] then return c.out, c.auto end
  local auto = { list[max(1, ceil(n * 0.3))], list[max(1, ceil(n * 0.65))], list[n] or R.max }
  local out = {}
  for i = 1, 3 do
    local want = tonumber(t[i]) or auto[i]
    local got = list[1]
    for _, x in ipairs(list) do if x <= want then got = x end end
    out[i] = got
  end
  trCache[ck] = { R = R, ls = ls, t1 = t[1], t2 = t[2], t3 = t[3], out = out, auto = auto }
  return out, auto
end
function RAID.groupKey() local k = GROUPKEY[myClass()]; return k and SPELLS[k] and k or nil end
-- a hover-key row { key, spell = "main" | "group" | <spell key> | "cure:<name>" | "target" | "none",
-- rank = "top" | "tier1..3" | "point" | number } -> a normal click binding (an old "smart" = top)
function RAID.keyBind(row)
  if type(row) ~= "table" then return nil end
  local sp = row.spell
  if sp == nil or sp == "none" then return { kind = "none" } end
  if sp == "target" then return { kind = "target" } end
  if type(sp) == "string" and sp:sub(1, 5) == "cure:" then return { kind = "cure", cure = sp:sub(6) } end
  local key = sp
  if sp == "main" then key = primaryKey() elseif sp == "group" then key = RAID.groupKey() end
  if not key or not SPELLS[key] then return { kind = "none" } end
  local rk = row.rank
  if rk == "top" or rk == "smart" then return { kind = "max", key = key } end
  -- r69: "where you point" = rank by where the mouse is on the bar, like a "rank by where you click" click:
  -- over a rank zone the zone's rank (the zone owns the key then), elsewhere the fallback rank
  if rk == "point" then return { kind = "smart", key = key, point = true } end
  local tn = type(rk) == "string" and tonumber(rk:match("^tier(%d)$"))
  if tn then
    local tr = RAID.tierRanks(key)
    return tr and { kind = "rank", key = key, rank = tr[tn] } or { kind = "none" }
  end
  return { kind = "rank", key = key, rank = tonumber(rk) or 1 }
end
-- "Shift-L" -> "S", "Ctrl-R" -> "CR", "L" -> "L"
function RAID.short(combo)
  if type(combo) ~= "string" then return nil end
  local t = combo:gsub("Shift%-", "S"):gsub("Ctrl%-", "C"):gsub("Alt%-", "A")
  if #t > 1 then t = t:gsub("L$", "") end
  return t
end
-- first n letters of a name (UTF-8 safe); 0 = whole name
local nameCache, nameN = {}, nil
function RAID.name(nm)
  local n = tonumber(RAID.cfg().names) or 0
  if n <= 0 or type(nm) ~= "string" or isSecret(nm) then return nm end
  if nameN ~= n then wipe(nameCache); nameN = n end
  local hit = nameCache[nm]
  if hit then return hit end
  local out, c = {}, 0
  for ch in nm:gmatch("[%z\1-\127\194-\244][\128-\191]*") do
    c = c + 1
    if c > n then break end
    out[c] = ch
  end
  hit = table.concat(out)
  nameCache[nm] = hit
  return hit
end
-- r69 (user: "build it for both raid and party"): hover keys on HealAssist's own frames in a party too, not only on
-- raid frames. r70: tested in game - holding a hover key casts ONCE (Blizzard's Press and Hold Casting repeats only
-- its own action bar buttons), so nothing here promises a repeat
-- r73 (user: "Hide feature from public release for now"): hover keys are off and their settings hidden unless this
-- account unlocked them (/healassist hoverkeys, not in the help; saved account-wide, not in profiles)
function S.HAKeysOK()
  return store().hoverDev == true
end
function RAID.keysOn(b)
  return (S.HAKeysOK() and RAID.cfg().keys and b and not b.haForeign and not b.haPreview and not b.fakeIndex) and true or false
end
-- a hover key row's name, or nil (empty / switched off)
function RAID.keyName(row)
  return type(row) == "table" and type(row.key) == "string" and S.Trim(row.key) ~= "" and S.Trim(row.key):upper() or nil
end
-- what the zones depend on from the key rows (their signature)
function RAID.keySig()
  local r, t = RAID.cfg(), {}
  for i = 1, 5 do local row = r.keyList[i] or {}; t[i] = tostring(row.key) .. "/" .. tostring(row.spell) .. "/" .. tostring(row.rank) end
  return (r.keys and "K" or "k") .. (S.HAKeysOK() and "U" or "u") .. table.concat(t, ";")
end
-- hover keys: which key casts what on this frame (out of combat; zones and the magnifier copy it)
function RAID.keyAttrs(b, u, forCombat)
  -- r66: over the magnifier the keys click the frame it shows (ENTER binds that one): nothing to write on it
  if b.haMag then return end
  local r = RAID.cfg()
  local on = RAID.keysOn(b)
  for i = 1, 5 do
    local row = r.keyList[i]
    local kname = on and RAID.keyName(row) or nil
    local kb = kname and RAID.keyBind(row)
    if kb and kb.kind == "none" then kname, kb = nil, nil end     -- nothing to cast: leave the key alone
    setAttr(b, "ha-key" .. i, kname)
    if kname and u then
      local typ, spell = resolve(kb, u, forCombat)
      if typ ~= nil then
        local mt
        if typ == "target" or typ == "togglemenu" then typ, mt = S.HealAssistUngate(b, typ, "-", 0) end    -- a key is never a plain left click
        setAttr(b, "type-hakey" .. i, typ); setAttr(b, "spell-hakey" .. i, spell); setAttr(b, "macrotext-hakey" .. i, mt)
      end
    end
  end
end
-- secure snippets on every frame, zone and the magnifier (run as secure code, also in combat)
local ENTER = [=[
  local f = self
  if self:GetAttribute("ha-zone") then f = self:GetParent() end
  -- keys click the frame itself; over the magnifier: the frame it shows
  local nm, kf = f:GetName(), f
  if f:GetAttribute("ha-ismag") then
    nm = f:GetAttribute("ha-src")
    kf = nm and owner:GetFrameRef("ha-src-" .. nm)
  end
  if nm and kf then
    for i = 1, 5 do
      local k = kf:GetAttribute("ha-key" .. i)
      if k then
        -- r69: a "where you point" key over a rank zone clicks the zone (it holds that zone's rank)
        if self:GetAttribute("ha-zone") and self:GetAttribute("ha-pt" .. i) and self:GetName() then
          self:SetBindingClick(true, k, self:GetName(), "hakey" .. i)
        else
          self:SetBindingClick(true, k, nm, "hakey" .. i)
        end
      end
    end
  end
  local mag = owner:GetFrameRef("ha-mag")
  if mag and owner:GetAttribute("ha-mag-on") and not f:GetAttribute("ha-ismag") and f:GetAttribute("ha-raid") then
    mag:SetAttribute("unit", f:GetAttribute("unit"))
    mag:SetAttribute("ha-src", f:GetName())
    mag:ClearAllPoints()
    if owner:GetAttribute("ha-mag-left") then mag:SetPoint("RIGHT", f, "LEFT", 2, 0) else mag:SetPoint("LEFT", f, "RIGHT", -2, 0) end
    mag:Show()
  end
]=]
local LEAVE = [=[
  self:ClearBindings()
  local mag = owner:GetFrameRef("ha-mag")
  if mag and mag:IsShown() and not mag:IsUnderMouse(true) then mag:Hide() end
]=]
-- a click on a dead person's frame (any button, any modifier, a hover key, any zone) casts your revive.
-- Runs as secure code before the click, so it also works in combat. It swaps the attribute this click
-- reads for the revive and remembers the old one; the first click after they're back restores it.
local RES = [=[
  local f = self
  if self:GetAttribute("ha-zone") then f = self:GetParent() end
  local res = f:GetAttribute("ha-res")
  -- r72: a zone asks its frame (the frame's unit is moved by the group header in combat; the zone has none)
  local u = f:GetAttribute("unit") or self:GetAttribute("unit")
  local dead = false
  if res and u then
    dead = SecureCmdOptionParse("[@" .. u .. ",dead] 1; 0") == "1"
  end
  local btn = (button == "LeftButton" and "1") or (button == "RightButton" and "2") or (button == "MiddleButton" and "3")
    or (button == "Button4" and "4") or (button == "Button5" and "5")
  local mod = ""
  if btn then
    -- the game's own prefix order (alt-ctrl-shift-), so modifier combos are covered too
    mod = (IsAltKeyDown() and "alt-" or "") .. (IsControlKeyDown() and "ctrl-" or "") .. (IsShiftKeyDown() and "shift-" or "")
  elseif button == "hakey1" or button == "hakey2" or button == "hakey3" or button == "hakey4" or button == "hakey5" then
    btn = "-" .. button                         -- raid hover key
  else
    return
  end
  -- Alt + left click is reserved for targeting: it targets a dead person too (no revive)
  if btn == "1" and mod == "alt-" then self:SetAttribute("ha-deadclick", nil) return end
  local tk, sk = mod .. "type" .. btn, mod .. "spell" .. btn
  if dead then
    self:SetAttribute("ha-deadclick", true)
    if self:GetAttribute("ha-sv-" .. tk) == nil then
      self:SetAttribute("ha-sv-" .. tk, self:GetAttribute(tk) or "!")
      self:SetAttribute("ha-sv-" .. sk, self:GetAttribute(sk) or "!")
    end
    self:SetAttribute(tk, "spell")
    self:SetAttribute(sk, res)
  else
    self:SetAttribute("ha-deadclick", nil)
    local st = self:GetAttribute("ha-sv-" .. tk)
    if st ~= nil then
      -- put the old click back only if the revive is still in place (out of combat the addon rewrites
      -- the clicks itself, maybe with a changed bind - then that newer value stays)
      if self:GetAttribute(sk) == res then
        local ss = self:GetAttribute("ha-sv-" .. sk)
        self:SetAttribute(tk, st ~= "!" and st or nil)
        self:SetAttribute(sk, ss ~= "!" and ss or nil)
      end
      self:SetAttribute("ha-sv-" .. tk, nil)
      self:SetAttribute("ha-sv-" .. sk, nil)
    end
  end
]=]
RAID.RES = RES
local HIDE = [=[
  self:ClearBindings()
  local mag = owner:GetFrameRef("ha-mag")
  if mag and mag:IsShown() and mag:GetAttribute("ha-src") == self:GetName() then mag:Hide() end
]=]
RAID.ENTER, RAID.LEAVE, RAID.HIDE = ENTER, LEAVE, HIDE
function RAID.wrap(f)
  local sec = S.HealAssistSecureFrame
  if not sec or not f or f.haWrapped or combat() then return end
  f.haWrapped = true
  local ok, err = pcall(sec.WrapScript, sec, f, "OnEnter", ENTER)
  if ok then ok, err = pcall(sec.WrapScript, sec, f, "OnLeave", LEAVE) end
  if ok then ok, err = pcall(sec.WrapScript, sec, f, "OnHide", HIDE) end
  if ok then ok, err = pcall(sec.WrapScript, sec, f, "OnClick", RES) end   -- dead person: click = revive
  if ok and f:GetName() and not f.haMag and not f:GetAttribute("ha-zone") then sec:SetFrameRef("ha-src-" .. f:GetName(), f) end
  if not ok then RAID.wrapWhy = tostring(err) end
end
-- your class's revive (any rank you know; cast by name = your highest rank)
local REVIVE = {
  SHAMAN = { 2008, 20609, 20610, 20776, 20777 },     -- Ancestral Spirit
  PRIEST = { 2006, 2010, 10880, 10881, 20770 },      -- Resurrection
  PALADIN = { 7328, 10322, 10324, 20772, 20773 },    -- Redemption
  DRUID = { 20484, 20739, 20742, 20747, 20748 },     -- Rebirth (also in combat)
}
RAID.RESEEDS = { DRUID = { 17034, 17035, 17036, 17037, 17038 } }   -- Maple, Stranglethorn, Ashwood, Hornbeam, Ironwood Seed
-- r63 (user: "should use highest rank of revive available, they all have the same mana cost"): the highest rank
-- you know (it went by the first rank found before, so it cast Rank 1), as "Name(Rank N)" or its spell id like the heals
function RAID.revive()
  if not L().deadRes then return nil end
  local c = S.HAResCache
  if c == nil or c.by ~= L().castBy then
    c = { by = L().castBy }
    local ids = REVIVE[myClass()] or {}
    local best, bestR, name
    -- the spellbook first (WoW Forever may number them differently), then the known ids, highest first
    for _, id0 in ipairs(ids) do name = name or spellName(id0) end
    local book = name and scanBook()[name:lower()]
    -- druids: each Rebirth rank takes its own seed - the highest rank whose seed is in your bags (else the highest)
    local seeds = RAID.RESEEDS[myClass()]
    local function have(r)
      if not seeds or not seeds[r] then return true end
      local n = (C_Item and C_Item.GetItemCount and try(C_Item.GetItemCount, seeds[r])) or (GetItemCount and try(GetItemCount, seeds[r])) or 0
      return type(n) == "number" and not isSecret(n) and n > 0
    end
    local all = {}
    if book then for r, id in pairs(book) do all[#all + 1] = { r, id } end end
    if #all == 0 then for i = 1, #ids do if knownID(ids[i]) then all[#all + 1] = { i, ids[i] } end end end
    table.sort(all, function(a, b) return a[1] > b[1] end)
    for _, e in ipairs(all) do if have(e[1]) then best, bestR = e[2], e[1]; break end end
    if not best and all[1] then best, bestR = all[1][2], all[1][1] end
    c.seeds = seeds and true or nil
    if best then
      local nm = spellName(best) or name
      if c.by == "name" and nm then c.v = nm .. "(Rank " .. bestR .. ")" else c.v = best end
      c.rank = bestR
    end
    S.HAResCache = c
  end
  return c.v
end
-- the magnifier's size / side / on-off (out of combat)
function RAID.layoutMag()
  local m, sec = RAID.mag, S.HealAssistSecureFrame
  if not m or not sec or combat() then return end
  local l, r = L(), RAID.cfg()
  local sc = max(1, min(2, tonumber(r.magScale) or 1.3))
  m:SetSize(floor(l.w * sc + 0.5), floor(l.h * sc + 0.5))
  m.haMarkSig = nil
  local on = r.mag and RAID.applied and l.on and true or false
  setAttr(sec, "ha-mag-on", on or nil)
  setAttr(sec, "ha-mag-left", (r.magSide == "LEFT") or nil)
  if not on then m:Hide() end
end
-- raid on/off follows the group (layout waits for the end of combat)
-- role icons in the top-left corner: tank / healer / damage (group finder or raid roles),
-- else the raid's main tank / main assist
local ROLETEX = "Interface\\LFGFrame\\UI-LFG-ICON-PORTROLES"
local ROLES = {
  TANK = { ROLETEX, 0, 19 / 64, 22 / 64, 41 / 64 },
  HEALER = { ROLETEX, 20 / 64, 39 / 64, 1 / 64, 20 / 64 },
  DAMAGER = { ROLETEX, 20 / 64, 39 / 64, 22 / 64, 41 / 64 },
  MAINTANK = { "Interface\\GroupFrame\\UI-Group-MainTankIcon", 0, 1, 0, 1 },
  MAINASSIST = { "Interface\\GroupFrame\\UI-Group-MainAssistIcon", 0, 1, 0, 1 },
}
RAID.ROLES = ROLES
-- test mode's made-up debuffs: a classic icon per type
RAID.FAKE_DEB = { Magic = "Interface\\Icons\\Spell_Holy_DispelMagic", Curse = "Interface\\Icons\\Spell_Shadow_CurseOfTounges",
  Poison = "Interface\\Icons\\Spell_Nature_CorrosiveBreath", Disease = "Interface\\Icons\\Spell_Nature_NullifyDisease" }
-- the game's own role atlases, as EllesmereUI uses on WoW Forever (the old LFG texture file draws nothing
-- there - seen in game 2026-12-19); the first one this client knows wins, else the texture above
local ROLE_ATLAS = {
  TANK = { "UI-LFG-RoleIcon-Tank", "roleicon-tiny-tank", "GM-icon-role-tank" },
  HEALER = { "UI-LFG-RoleIcon-Healer", "roleicon-tiny-healer", "GM-icon-role-healer" },
  DAMAGER = { "UI-LFG-RoleIcon-DPS", "roleicon-tiny-dps", "GM-icon-role-dps" },
}
local atlasPick = {}
local function roleAtlas(role)
  local hit = atlasPick[role]
  if hit ~= nil then return hit or nil end
  local info = C_Texture and C_Texture.GetAtlasInfo
  if not info then return nil end                  -- can't tell yet: ask again next time
  hit = false
  for _, name in ipairs(ROLE_ATLAS[role] or {}) do
    local ok, a = pcall(info, name)
    if ok and a then hit = name; break end
  end
  atlasPick[role] = hit
  return hit or nil
end
RAID.roleAtlas = roleAtlas
local roleCache, roleAt = {}, {}  -- unit -> role or false; cleared when the group changes, re-read every 2 s
function RAID.roleReset() wipe(roleCache) end
function RAID.role(u)
  if not u then return nil end
  local c, now = roleCache[u], GetTime()
  if c ~= nil and (roleAt[u] or 0) > now then return c or nil end
  c = RAID.roleRead(u)
  roleCache[u], roleAt[u] = c or false, now + 2       -- roleAt doubles as the read's stamp (a hidden role
  return c                                               -- is repainted only after a new read of that unit)
end
function RAID.roleStamp(u) return roleAt[u] or 0
end
function RAID.roleRead(u)
  if UnitGroupRolesAssigned then
    local ok, r = pcall(UnitGroupRolesAssigned, u)
    if ok and isSecret(r) then                            -- the game hides it from addons here (it can still draw it)
      local mt = RAID.assignment(u)
      return mt or "SECRET"
    end
    if ok and type(r) == "string" and ROLES[r] then return r end
  end
  return RAID.assignment(u)
end
function RAID.assignment(u)
  if GetPartyAssignment then
    local ok, t = pcall(GetPartyAssignment, "MAINTANK", u)
    if ok and not isSecret(t) and t == true then return "MAINTANK" end
    ok, t = pcall(GetPartyAssignment, "MAINASSIST", u)
    if ok and not isSecret(t) and t == true then return "MAINASSIST" end
  end
  return nil
end
-- the icon's size on this frame (0 = off)
function RAID.roleSize(b)
  local l = L()
  if not l.roles then return 0 end
  return max(8, min(tonumber(l.roleSize) or 16, floor((b:GetHeight() or 36) - 6)))
end
-- a hidden role: Blizzard's own unit-frame code paints it (as EllesmereUI does on Forever)
local SECRET_MAP = { TANK = "UI-LFG-RoleIcon-Tank", HEALER = "UI-LFG-RoleIcon-Healer", DAMAGER = "UI-LFG-RoleIcon-DPS", VEHICLE = "" }
local function paintSecretRole(b, size, u)
  local paint = UnitFrameUtil and UnitFrameUtil.UpdateUnitFrameRoleIcon
  if not paint or not u then return false end
  local tex = b.roleSecret
  if not tex then
    tex = b.over:CreateTexture(nil, "OVERLAY")
    b.roleSecret = tex
    S.HAE.wrap(tex, "role", b)
    b.roleProxy = { roleIcon = tex, optionTable = { displayRoleIcon = true, displayRaidRoleIcon = false, textureMap = SECRET_MAP } }
  end
  if b.haSecretS ~= size then
    b.haSecretS = size
    tex:SetSize(size, size); tex:ClearAllPoints(); tex:SetPoint("TOPLEFT", b, "TOPLEFT", 2, -2)
  end
  b.roleProxy.unit = u
  return pcall(paint, b.roleProxy)
end
RAID.paintSecretRole = paintSecretRole
-- show / hide the icon and keep the name clear of it
function RAID.paintRole(b, role, u)
  local size = RAID.roleSize(b)
  if role == "SECRET" then
    if b.roleIcon then b.roleIcon:Hide() end
    local stamp = tostring(u) .. "|" .. RAID.roleStamp(u) .. "|" .. size
    if size <= 0 then role = nil; if b.roleSecret then b.roleSecret:Hide() end
    elseif b.haSecretStamp ~= stamp then               -- Blizzard's painter: once per new read, not every tick
      b.haSecretStamp = stamp
      if not paintSecretRole(b, size, u) then b.haSecretFail = true; if b.roleSecret then b.roleSecret:Hide() end else b.haSecretFail = nil end
    end
    if b.haSecretFail then role = nil end
  else
    b.haSecretStamp = nil
    if b.roleSecret then b.roleSecret:Hide() end
  end
  local t = (size > 0) and role ~= "SECRET" and role and ROLES[role] or nil
  if t and not b.roleIcon then b.roleIcon = b.over:CreateTexture(nil, "OVERLAY"); S.HAE.wrap(b.roleIcon, "role", b) end
  local ic = b.roleIcon
  if not ic then
  elseif not t then ic:Hide()
  else
    if b.haRoleK ~= role or b.haRoleS ~= size then
      b.haRoleK, b.haRoleS = role, size
      local atlas = roleAtlas(role)
      if not (atlas and ic.SetAtlas and pcall(ic.SetAtlas, ic, atlas)) then
        atlas = nil
        ic:SetTexture(t[1]); ic:SetTexCoord(t[2], t[3], t[4], t[5])
      end
      b.haRoleArt = atlas or t[1]
      ic:SetSize(size, size); ic:ClearAllPoints(); ic:SetPoint("TOPLEFT", b, "TOPLEFT", 2, -2)
    end
    ic:Show()
  end
  local inset = (size > 0) and (size + 4) or 5            -- same on both sides: the name stays centred
  if b.haNameInset ~= inset then
    b.haNameInset = inset
    b.name:ClearAllPoints(); b.name:SetPoint("TOP", 0, -6); b.name:SetPoint("LEFT", inset, 0); b.name:SetPoint("RIGHT", -inset, 0)
  end
end
-- heal-over-time corner / size: party frames and raid frames each have their own
local CORNER = { TOPLEFT = { 2, -2 }, TOPRIGHT = { -2, -2 }, BOTTOMLEFT = { 2, 2 }, BOTTOMRIGHT = { -2, 2 }, CENTER = { 0, 0 } }
RAID.CORNERS = { { value = "TOPLEFT", text = "Top left" }, { value = "TOPRIGHT", text = "Top right" },
  { value = "BOTTOMLEFT", text = "Bottom left" }, { value = "BOTTOMRIGHT", text = "Bottom right" }, { value = "CENTER", text = "Middle" } }
function RAID.hotSpot(b, forTest)
  local l = L()
  local raid
  if forTest then raid = RAID.on(true) else raid = RAID.frame(b) end
  local r = raid and RAID.cfg() or nil
  local pos = raid and r.hotPos or l.hotPos
  if not CORNER[pos] then pos = "TOPLEFT" end
  return pos, (raid and r.hotSize or l.hotSize or 14)
end
function RAID.placeCorner(f, b, pos)
  local o = CORNER[pos] or CORNER.TOPLEFT
  local x = o[1]
  if pos == "TOPLEFT" then local rs = RAID.roleSize(b); if rs > 0 then x = x + rs + 2 end end   -- after the role icon
  f:SetPoint(pos, b.hp or b, pos, x, o[2])
end
RAID.lastOn = nil
function RAID.check()
  local on = RAID.on()
  if on ~= RAID.lastOn then
    RAID.lastOn = on
    if S.HealAssistLayout then S.HealAssistLayout() end
  end
end
end

-- r50: WoW 12.0.7+ silently drops a "target" or "togglemenu" click on a unit button unless the game's own
-- click bindings allow that button - only a plain left click (= Target) has one. So Alt + left click
-- (user 2026-12-22: "Alt targeting not working"), Ctrl + left click, target / menu hover keys and modified
-- menus did nothing. They go through a hidden SecureActionButton (not gated) instead, reached with a
-- "/click <name>" macro (EllesmereUI's fix, EllesmereUI_Kick.lua GetSecureTargetProxy / GetSecureMenuProxy).
-- One proxy per kind per frame; zones use their frame's (same person), the magnifier its own.
do
local proxyN = 0
local function proxyMacro(f, kind)
  f = f.haParent or f
  f.haProxy = f.haProxy or {}
  local p = f.haProxy[kind]
  if not p then
    if combat() then return nil end
    proxyN = proxyN + 1
    local name = "CC_HealAssistProxy" .. proxyN
    p = CreateFrame("Button", name, f, "SecureActionButtonTemplate")
    p:SetAllPoints(f); p:SetAlpha(0)          -- sits on the frame (a menu opens beside it), invisible
    p:EnableMouse(false)                       -- never takes a real click, only the /click from the macro
    p:RegisterForClicks("AnyUp")
    p:SetAttribute("type", kind)
    for i = 1, 5 do p:SetAttribute("type" .. i, kind) end
    p:SetAttribute("useparent-unit", true)     -- the frame's person, also after the group changes
    p:SetAttribute("useOnKeyDown", false)      -- act on the /click's up-click whatever "cast on key down" says
    p.haMacro = "/click " .. name
    f.haProxy[kind] = p
  end
  return p.haMacro
end
S.HealAssistProxyMacro = proxyMacro
-- a target / menu click the game would drop -> a macro clicking the proxy; returns type, macrotext
local function ungate(f, typ, pre, btn)
  if (typ == "target" and not (pre == "" and btn == 1)) or typ == "togglemenu" then
    local m = proxyMacro(f, typ)
    if m then return "macro", m end
  end
  return typ, nil
end
S.HealAssistUngate = ungate
end
local function updateClicks(b, forCombat)
  if combat() then return end
  -- r57: worked out with this frame's steps (a tank's own on a tank)
  local RLx = S.HARL
  if RLx.busyU ~= b then
    b.haTank = RLx.isTank(b) or nil
    local prevB = RLx.busyU
    RLx.busyU = b
    local ok, err = pcall(RLx.run, b, updateClicks, b, forCombat)
    RLx.busyU = prevB
    if not ok then error(err, 0) end
    return
  end
  local u = b:GetAttribute("unit")
  -- the magnifier gets its person in combat: its clicks must be ready anyway. r51: so must a button that
  -- has nobody yet at the pull (someone joins in the fight, a raid group block the game fills in combat)
  local stand = not u and (b.haMag or forCombat) and true or false
  if stand then u = "player" end
  local binds = CL().binds
  b.haBadgeText = nil
  for _, mod in ipairs(MODS) do
    local pre = mod ~= "" and (mod .. "-") or ""
    for btn = 1, 5 do
      local bk = bindKey(mod, btn)
      local bind = binds[bk]
      local typ, spell, label, badge = "none", nil, nil, nil
      if u then typ, spell, label, badge = resolve(bind, u, forCombat) end
      if typ ~= nil then   -- nil = keep what's there (in combat: "keep the last rank")
        local mt
        typ, mt = S.HealAssistUngate(b, typ, pre, btn)
        setAttr(b, pre .. "type" .. btn, typ)
        setAttr(b, pre .. "spell" .. btn, spell)
        setAttr(b, pre .. "macrotext" .. btn, mt)
        b.haLabel[bk] = label
      end
      if bk == "|1" then b.haBadgeText = badge end
    end
  end
  setAttr(b, "ha-raid", RAID.frame(b) or nil)
  setAttr(b, "ha-res", RAID.revive())
  RAID.keyAttrs(b, u, forCombat)
  if S.HealAssistZones then S.HealAssistZones(b) end
  if b.haMag then return end   -- the magnifier changes person in combat: no fixed-unit parts
  if b.haForeign then                -- r57: other addons' frames get cure buttons that follow their person (useparent-unit)
    if S.HealAssistDispelButtons then S.HealAssistDispelButtons(b) end
    if S.HealAssistCureWatch then pcall(S.HealAssistCureWatch, b) end
    if S.HealAssistEuiWash then pcall(S.HealAssistEuiWash, b) end
    return
  end
  if S.HealAssistDispelButtons then S.HealAssistDispelButtons(b) end
  if S.HealAssistAuraWatch then pcall(S.HealAssistAuraWatch, b) end
end

---------------------------------------------------------------------------
-- Rank zones: invisible click areas along the health bar, one per rank of your main
-- "rank by where you click" heal. The bar fills left to right with health, so the spot where the bar ends
-- lies in the zone of the rank that health needs: click there and that rank is cast.
-- Each zone's spells are fixed (set out of combat), so this works in combat too - no
-- health reading needed. Every other click (right click, Shift / Ctrl / Alt, target,
-- menu) is copied from the frame, so the zones behave like the frame everywhere else.
---------------------------------------------------------------------------
local function zoneTooltip(z)
  local b = z.haParent
  S.HealAssistTooltip(b)
  if z.haRankText then
    GameTooltip:AddLine("Zone: " .. z.haRankText .. " |cffaaaaaa(click where the bar ends)|r", 1, 0.82, 0)
    GameTooltip:Show()
  end
end
local function makeZone(b, i)
  -- same template and click registration as the frame itself (that one casts fine);
  -- the plain action-button template ignored mouse-up clicks on this client
  local zname = (b:GetName() or ("CC_HealAssistFrame" .. tostring(b.haIndex or 0))) .. "Zone" .. i
  local z = CreateFrame("Button", zname, b, "SecureUnitButtonTemplate")
  z.haParent = b
  z:SetAttribute("ha-zone", true)
  z:SetAttribute("useparent-unit", true)   -- r72: no own unit - it asks its frame who it is on (see S.HealAssistZones)
  z:RegisterForClicks("AnyUp")
  z:SetFrameLevel(((b.haForeign and b.over) and b.over:GetFrameLevel() or b:GetFrameLevel()) + 8)   -- r52: above another addon's bar
  local hl = z:CreateTexture(nil, "HIGHLIGHT"); hl:SetAllPoints(); hl:SetColorTexture(1, 1, 1, 0.16)
  -- r46: the hovered zone's sides drawn clearly (user: "hard to see the dividing line" on raid frames):
  -- a 2 px gold line on each side with a dark 1 px shadow inside it, readable on a green bar too
  z.haEdges = {}
  for _, side in ipairs({ "LEFT", "RIGHT" }) do
    local dir = side == "LEFT" and 1 or -1
    local sh = z:CreateTexture(nil, "HIGHLIGHT", nil, 1); sh:SetColorTexture(0, 0, 0, 0.85)
    sh:SetPoint("TOP" .. side, z, "TOP" .. side, 2 * dir, 0); sh:SetPoint("BOTTOM" .. side, z, "BOTTOM" .. side, 2 * dir, 0); sh:SetWidth(1)
    local ln = z:CreateTexture(nil, "HIGHLIGHT", nil, 2); ln:SetColorTexture(1, 0.82, 0, 1)
    ln:SetPoint("TOP" .. side); ln:SetPoint("BOTTOM" .. side); ln:SetWidth(2)
    z.haEdges[#z.haEdges + 1] = ln
  end
  z:HookScript("OnEnter", zoneTooltip)
  z:HookScript("OnLeave", function(self) GameTooltip:Hide(); if S.HealAssistReachLeave then S.HealAssistReachLeave(self.haParent) end end)
  z:HookScript("PostClick", function(self, button) if S.HealAssistNoteClick then S.HealAssistNoteClick(self, button) end end)
  z:HookScript("PreClick", function(self, button) if S.HALOS then pcall(S.HALOS.clicked, self, button) end end)   -- r53: before the cast
  b.haZones[i] = z
  RAID.wrap(z)
  return z
end
function S.HealAssistZones(b)
  if combat() or not b or b.fakeIndex then return end
  b.haZones = b.haZones or {}
  local l = L()
  local key = primaryKey()
  local raidOn = RAID.frame(b)
  local rc = RAID.cfg()
  local tierR = raidOn and rc.tiers and key and RAID.tierRanks(key) or nil
  -- nothing it depends on changed (spell, ranks, unit, size, on/off): skip - it ran with every click
  -- update (3 times a second per frame); a click you edit shows within a second (the time check)
  local pre = tostring(key) .. "|" .. (key and rwEntry(key).curves or "") .. "|" .. tostring(b:GetAttribute("unit")) .. "|"
    .. floor((b:GetWidth() or 0) + 0.5) .. "x" .. floor((b:GetHeight() or 0) + 0.5) .. "|" .. tostring(l.zones)
    .. "|" .. (raidOn and ("R" .. (tierR and table.concat(tierR, ",") or "-")) or "N") .. "|" .. tostring(b:GetAttribute("ha-key1")) .. RAID.keySig()
    .. "|" .. tostring(b.haTank)
  local nowT = GetTime()
  if b.haZonePre == pre and nowT - (b.haZoneAt or 0) < 1 then return end
  b.haZonePre, b.haZoneAt = pre, nowT
  local zonesDef = {}
  if b.haNoRanks then
    -- r52: another addon's bar that fills up / down or right to left: no rank areas (they'd be wrong)
  elseif raidOn then
    -- raid: three tiers (heavy on the left, where a low bar ends) or no zones at all
    if tierR then
      for i = 1, 3 do
        local t = 4 - i                                    -- left third = heavy (3), right third = light (1)
        zonesDef[i] = { lo = (i - 1) / 3, hi = i / 3, r = tierR[t], tier = RAID.TIERNAME[t] }
      end
    end
  elseif l.zones or b.haMag then
    local wins = key and rankWindows(key) or {}
    if #wins > 0 then
      -- health above the first rank's step with "don't cast": a zone that casts nothing
      table.sort(wins, function(a, c) return a.lo < c.lo end)
      local top = wins[#wins].hi
      for _, w in ipairs(wins) do zonesDef[#zonesDef + 1] = { lo = w.lo, hi = w.hi, r = w.r } end
      if top < 1 then zonesDef[#zonesDef + 1] = { lo = top, hi = 1, r = nil } end
    end
  end
  if #zonesDef == 0 then
    for _, z in ipairs(b.haZones) do z:Hide() end
    b.haZoneSig = nil
    return
  end
  -- layout (only when something changed)
  local W = max(1, (((b.haForeign and b.haHp) or b):GetWidth() or l.w) - 2)
  local parts = { key, floor(W + 0.5), floor((b:GetHeight() or l.h) + 0.5) }
  for _, zd in ipairs(zonesDef) do parts[#parts + 1] = tostring(zd.r) .. "/" .. zd.lo .. "/" .. zd.hi end
  local sig = table.concat(parts, ":")
  if b.haZoneSig ~= sig then
    b.haZoneSig = sig
    for i, zd in ipairs(zonesDef) do
      local z = b.haZones[i] or makeZone(b, i)
      z:ClearAllPoints()
      local x1, x2 = floor(1 + zd.lo * W + 0.5), floor(1 + zd.hi * W + 0.5)
      if i == 1 then x1 = 0 end
      if i == #zonesDef then x2 = W + 2 end
      local zb = (b.haForeign and b.haHp) or b                -- r52: on another addon's frame: over its health bar
      z:SetPoint("TOPLEFT", zb, "TOPLEFT", x1, 0)
      z:SetPoint("BOTTOMLEFT", zb, "BOTTOMLEFT", x1, 0)
      z:SetWidth(max(1, x2 - x1))
      z:Show()
    end
    for i = #zonesDef + 1, #b.haZones do b.haZones[i]:Hide() end
  end
  -- clicks: copy the frame's, the main smart heal (and other smart heals) cast the zone's rank
  local binds = CL().binds
  for i, zd in ipairs(zonesDef) do
    local z = b.haZones[i]
    -- r72 (user: someone joined the raid mid-fight dead, and an alive person's frame acted dead): a zone kept the
    -- unit it was given out of combat, but the group header moves people between frames in combat, so the zone
    -- still pointed at whoever sat in that frame before. Zones keep no unit of their own now: useparent-unit
    -- asks the frame, which always has the right person (as other addons' frames and the magnifier did already).
    setAttr(z, "unit", nil)
    local miss = (1 - (zd.lo + zd.hi) / 2) * 100
    z.haRankText = zd.r and ((zd.tier and (zd.tier .. ": ") or "") .. sname(key) .. " Rank " .. zd.r) or "nothing (not hurt enough)"
    for _, mod in ipairs(MODS) do
      local pre = mod ~= "" and (mod .. "-") or ""
      for btn = 1, 5 do
        local bind = binds[bindKey(mod, btn)]
        local typ, spell = b:GetAttribute(pre .. "type" .. btn), b:GetAttribute(pre .. "spell" .. btn)
        if isSecret(spell) then spell = nil end
        if type(bind) == "table" and bind.kind == "smart" and bind.key and knownKey(bind.key) then
          local r
          if bind.key == key then r = zd.r
          elseif zd.r then r = pickRank(bind.key, miss) end
          if r then typ, spell = "spell", castValue(bind.key, r) else typ, spell = "none", nil end
        end
        setAttr(z, pre .. "type" .. btn, typ)
        setAttr(z, pre .. "spell" .. btn, spell)
        setAttr(z, pre .. "macrotext" .. btn, typ == "macro" and b:GetAttribute(pre .. "macrotext" .. btn) or nil)   -- r50: target / menu proxy
      end
    end
    -- r69: hover keys set to "where you point": over this zone the key casts the zone's rank (the zone owns the
    -- key then, see ENTER). Over the magnifier the keys belong to the frame it shows (its keys are read there).
    local kon = (b.haMag and S.HAKeysOK()) or RAID.keysOn(b)
    for k = 1, 5 do
      local row = rc.keyList[k]
      local kb = kon and RAID.keyName(row) and RAID.keyBind(row) or nil
      local pt, typ, spell = nil, nil, nil
      if kb and kb.point and kb.key and knownKey(kb.key) then
        local r
        if kb.key == key then r = zd.r
        elseif zd.r then r = pickRank(kb.key, miss) end
        pt = true
        if r then typ, spell = "spell", castValue(kb.key, r) else typ = "none" end
      end
      setAttr(z, "ha-pt" .. k, pt)
      setAttr(z, "type-hakey" .. k, typ)
      setAttr(z, "spell-hakey" .. k, spell)
      setAttr(z, "macrotext-hakey" .. k, nil)
    end
  end
end

---------------------------------------------------------------------------
-- Health probes: an invisible StatusBar fed the (hidden) health + a frame on its fill's right edge;
-- their widths give the missing % where the game hides the numbers (missingPct's last way).
-- r66: the old "live rank" (a secure OnClick snippet that measured them on the click, switched off for
-- good in r47) and everything that only fed it are gone.
---------------------------------------------------------------------------
local secure
S.HealAssistLiveHandler = function() end           -- (kept as a no-op: Command Center's core may call it)
-- missing % of a unit from its frame's probe (when the game hides the numbers)
function S.HealAssistMeasure(u)
  for _, b in ipairs(kids) do
    if b.probe and b:IsVisible() and b:GetAttribute("unit") == u then
      local fw, w = b.full:GetWidth(), b.probe:GetWidth()
      if fw and w and not isSecret(fw) and not isSecret(w) and fw > 0 then return max(0, min(100, (1 - w / fw) * 100)) end
    end
  end
end
-- out of combat: does the probe measure what the game says?
function S.HealAssistProbe(b)
  if not b or not b.probe then return nil end
  local fw = b.full:GetWidth()
  if not fw or fw <= 0 then return nil end
  local w = b.probe:GetWidth()
  if isSecret(w) or isSecret(fw) then return nil end
  return (1 - w / fw) * 100
end
-- the live-rank parts of one frame. The game refuses to anchor a protected frame to a
-- texture ("Cannot anchor protected frames to regions" - seen in game), so a plain frame
-- follows the bar's fill and the protected probe is anchored to that frame instead.
-- Any refusal only switches live rank off (S.HealAssistLiveBroken); the frame still works.
S.HealAssistLiveBroken = nil
local function buildProbe(b, i)
  b.pbar = b.pbar or CreateFrame("StatusBar", nil, b)
  b.pbar:SetPoint("TOPLEFT", b, "TOPLEFT", 1, -1); b.pbar:SetPoint("BOTTOMRIGHT", b, "BOTTOMRIGHT", -1, 1)
  b.pbar:SetStatusBarTexture(WHITE); b.pbar:SetMinMaxValues(0, 1); b.pbar:SetValue(1)
  b.pbar:SetAlpha(0)
  b.pbar:EnableMouse(false)
  b.follow = b.follow or CreateFrame("Frame", nil, b.pbar)
  b.follow:SetPoint("TOPLEFT", b.pbar, "TOPLEFT", 0, 0)
  b.follow:SetPoint("BOTTOMRIGHT", b.pbar:GetStatusBarTexture(), "BOTTOMRIGHT", 0, 0)
  local probe = CreateFrame("Frame", nil, b, "SecureFrameTemplate")
  probe:SetAllPoints(b.follow)
  local full = CreateFrame("Frame", nil, b, "SecureFrameTemplate")
  full:SetAllPoints(b.pbar)
  b.probe, b.full = probe, full
end
local function makeProbe(b, i)
  if b.probe or not secure or S.HealAssistLiveBroken then return end
  local ok, err = pcall(buildProbe, b, i)
  if not ok then
    S.HealAssistLiveBroken = tostring(err)
    b.probe, b.full = nil, nil
    if S.HealAssistDebug then S:Print("HealAssist: health probe refused (" .. tostring(err):gsub("^.-:%d+: ", "") .. ").") end   -- r47: nothing uses it for casting any more
  end
end

---------------------------------------------------------------------------
-- Health text, live in combat. In combat the game hands addons "secret" numbers:
-- our code can't read or do maths on them, but the client can format them and the
-- game's own widgets can show them. So the secret value goes straight from the API
-- (UnitHealthPercent with the 0-100 curve constant, UnitHealthMissing, UnitHealth)
-- through string.format / AbbreviateNumbers into the FontString - the same client-side
-- path Blizzard's status-bar text uses - and never into a comparison or sum of ours.
-- Last resort: Blizzard's TextStatusBar_UpdateTextStringWithValues on the bar.
---------------------------------------------------------------------------
local textState = { blizz = nil }
local function fmt(pattern, ...)
  local ok, out = pcall(string.format, pattern, ...)
  if ok then return out end
end
local function abbrev(v)
  if v == nil then return nil end
  if AbbreviateNumbers then local ok, out = pcall(AbbreviateNumbers, v); if ok and out ~= nil then return out end end
  if not isSecret(v) and type(v) == "number" then
    if v >= 1000000 then return string.format("%.1fm", v / 1000000) elseif v >= 10000 then return string.format("%.1fk", v / 1000) end
    return tostring(floor(v + 0.5))
  end
  return fmt("%d", v) or fmt("%s", v)
end
local function setFS(fs, text) if text == nil or not pcall(fs.SetText, fs, text) then fs:SetText("") return false end return true end
local function blizzText(b, u, cur, mx, mode)
  if textState.blizz == false or not TextStatusBar_UpdateTextStringWithValues then return false end
  local bar = b.hp
  bar.TextString = b.hpText
  bar.showPercentage = mode == "percent"; bar.showNumeric = mode ~= "percent"
  bar.lockShow = 1; bar.forceShow = true; bar.capNumericDisplay = true
  local ok = pcall(TextStatusBar_UpdateTextStringWithValues, bar, b.hpText, cur, 0, mx)
  if not ok then textState.blizz = false end
  return ok
end
local function healthText(b, u, cur, mx, dead)
  local l = L()
  local mode = l.healthText or "percent"
  local fs = b.hpText
  -- debuff icons own the bottom-left corner: the health text moves to the bottom right (the old badge spot)
  -- (raid letter badges sit in the bottom right: then it goes to the bottom centre)
  local side = (l.debuffs and (l.debuffPos or "BOTTOMLEFT") == "BOTTOMLEFT") and "RIGHT" or "LEFT"
  if side == "RIGHT" and b.haLetters then side = "CENTER" end
  if b.haHpSide ~= side then
    b.haHpSide = side
    fs:ClearAllPoints()
    if side == "CENTER" then fs:SetPoint("BOTTOM", 0, 5); fs:SetJustifyH("CENTER")
    elseif side == "RIGHT" then fs:SetPoint("BOTTOMRIGHT", -5, 5); fs:SetJustifyH("RIGHT")
    else fs:SetPoint("BOTTOMLEFT", 5, 5); fs:SetJustifyH("LEFT") end
  end
  fs:SetAlpha(1)
  if mode == "none" or dead then fs:SetText("") return end
  if not sec(cur, mx) and type(cur) == "number" and type(mx) == "number" then
    if mode == "percent" then fs:SetText(mx > 0 and (floor(cur / mx * 100 + 0.5) .. "%") or "")
    elseif mode == "deficit" then local d = mx - cur; fs:SetText(d > 0 and ("-" .. abbrev(d)) or "")
    else fs:SetText(abbrev(cur) or "") end
    return
  end
  -- hidden numbers (in combat)
  local done
  if mode == "percent" then
    local p = UnitHealthPercent and try(UnitHealthPercent, u, false, CurveConstants and CurveConstants.ScaleTo100)
    if p ~= nil then done = setFS(fs, fmt("%.0f%%", p) or fmt("%d%%", p)) end
  elseif mode == "deficit" then
    local miss = UnitHealthMissing and try(UnitHealthMissing, u)
    if miss ~= nil then
      local a = abbrev(miss)
      done = setFS(fs, a ~= nil and (fmt("-%s", a)) or nil)
      if done and UnitHealthPercent then
        -- 1 when hurt, 0 at full health (hides "-0" in combat); r66: kept on curveState with its scale,
        -- made again when the scale changes (it was cached at 0-1 before the scale was known)
        if curveState.full == nil or curveState.fullScale ~= curveState.scale then
          curveState.full = newCurve(windowPoints(0, 0.999, curveState.scale)) or false
          curveState.fullScale = curveState.scale
        end
        local fc = curveState.full
        if fc then local v = try(UnitHealthPercent, u, false, fc); if v ~= nil then pcall(fs.SetAlpha, fs, v) end end
      end
    end
  else
    done = setFS(fs, abbrev(cur))
  end
  if not done then done = blizzText(b, u, cur, mx, mode) end
  if not done then fs:SetText("") end
end

-- the live part of a frame: bar, health text, combat rank badge
local function paintHealth(b, u)
  local cur, mx = try(UnitHealth, u), try(UnitHealthMax, u)
  pcall(b.hp.SetMinMaxValues, b.hp, 0, mx or 1)
  pcall(b.hp.SetValue, b.hp, cur or 0)
  if b.pbar then
    pcall(b.pbar.SetMinMaxValues, b.pbar, 0, mx or 1)
    pcall(b.pbar.SetValue, b.pbar, cur or 0)
  end
  local dead = bool(try(UnitIsDeadOrGhost, u)) or (S.HAOffline(u))   -- r66: readable "no" only
  healthText(b, u, cur, mx, dead)
  return cur, mx
end


---------------------------------------------------------------------------
-- Dispels: a small button per cure your class has (Cure Poison, Remove Curse, Cleanse...)
-- at the end or the start of each bar. The game decides nothing here: each button always
-- casts its own spell on that person (also in combat). Out of combat the debuffs are read
-- and the button you need lights up, the bar takes the debuff colour and shows its name.
-- In combat WoW Forever refuses debuff data to addons; HealAssist still tries every read,
-- and when refused keeps what it saw last.
---------------------------------------------------------------------------
local DTYPES = { "Magic", "Curse", "Poison", "Disease" }
local DCOLOR = { Magic = { 0.2, 0.6, 1 }, Curse = { 0.64, 0.19, 0.79 }, Poison = { 0.1, 0.65, 0.1 }, Disease = { 0.6, 0.4, 0 } }
local DISPELS = {     -- per class, best first for each type
  PRIEST  = { { name = "Dispel Magic", ids = { 527, 988 }, types = { Magic = true } },
              { name = "Abolish Disease", ids = { 552 }, types = { Disease = true } },
              { name = "Cure Disease", ids = { 528 }, types = { Disease = true } } },
  PALADIN = { { name = "Cleanse", ids = { 4987 }, types = { Poison = true, Disease = true, Magic = true } },
              { name = "Purify", ids = { 1152 }, types = { Poison = true, Disease = true } } },
  SHAMAN  = { { name = "Cure Poison", ids = { 526 }, types = { Poison = true } },
              { name = "Cure Disease", ids = { 2870 }, types = { Disease = true } } },
  DRUID   = { { name = "Remove Curse", ids = { 2782 }, types = { Curse = true } },
              { name = "Abolish Poison", ids = { 2893 }, types = { Poison = true } },
              { name = "Cure Poison", ids = { 8946 }, types = { Poison = true } } },
  MAGE    = { { name = "Remove Lesser Curse", ids = { 475 }, types = { Curse = true } } },
}
S.HEALASSIST_DISPELS = DISPELS
local dispelCache
local function knownByName(name)
  if not name then return nil end
  local id
  if C_Spell and C_Spell.GetSpellInfo then local t = try(C_Spell.GetSpellInfo, name); if type(t) == "table" and not isSecret(t.spellID) then id = t.spellID end end
  -- r66: GetSpellInfo's 7th return is the id; try() hands back only 5, so a direct pcall
  if not id and GetSpellInfo then local ok, _, _, _, _, _, _, x = pcall(GetSpellInfo, name); if ok and not isSecret(x) then id = x end end
  if id and knownID(id) then return id end
end
-- the cure buttons your class has right now: { { name, id, icon, types, typeList } }
local function dispelButtons()
  if dispelCache then return dispelCache end
  local out, bySpell = {}, {}
  for _, t in ipairs(DTYPES) do
    for _, e in ipairs(DISPELS[myClass()] or {}) do
      if e.types[t] then
        local id
        for k = #e.ids, 1, -1 do if knownID(e.ids[k]) then id = e.ids[k] break end end
        local nm = spellName(e.ids[1]) or e.name
        id = id or knownByName(nm)
        if id then
          local btn = bySpell[e.name]
          if not btn then btn = { name = spellName(id) or nm, base = e.name, id = id, icon = spellIcon(id), types = {} }; bySpell[e.name] = btn; out[#out + 1] = btn end
          btn.types[t] = true
          break
        end
      end
    end
  end
  for _, btn in ipairs(out) do
    local t = {}
    for _, x in ipairs(DTYPES) do if btn.types[x] then t[#t + 1] = x end end
    btn.typeList = table.concat(t, ", ")
  end
  dispelCache = out
  return out
end
S.HealAssistDispelButtonsList = dispelButtons
S.HealAssistCureBase = function(c) return c.base end
local function canCure(t) for _, btn in ipairs(dispelButtons()) do if btn.types[t] then return true end end return false end
-- debuff types on a unit; nil when the game won't tell (in combat on Forever)
local readDebuffs
do
-- r66: one reader made once (r65 made a new closure for every aura read); a hidden aura is never indexed
local function dispelOf(a) return a.dispelName end
readDebuffs = function(u)
  local out = {}
  for i = 1, 40 do
    local t
    if C_UnitAuras and C_UnitAuras.GetAuraDataByIndex then
      local ok, a = pcall(C_UnitAuras.GetAuraDataByIndex, u, i, "HARMFUL")
      if not ok then return nil end
      if a == nil then break end
      if isSecret(a) then return nil end
      local ok2, v = pcall(dispelOf, a)
      if not ok2 or isSecret(v) then return nil end
      t = v
    elseif UnitDebuff then
      local ok, name, _, _, dtype = pcall(UnitDebuff, u, i)
      if not ok then return nil end
      if not name then break end
      if isSecret(dtype) then return nil end
      t = dtype
    else return nil end
    if type(t) == "string" and DCOLOR[t] then out[t] = true end
  end
  return out
end
end
S.HealAssistReadDebuffs = readDebuffs

local function dispelTooltip(d)
  local info = d.haInfo
  if not info then return end
  GameTooltip:SetOwner(d, "ANCHOR_RIGHT")
  GameTooltip:AddLine(info.name, 1, 0.82, 0)
  GameTooltip:AddLine("Removes: " .. info.typeList, 1, 1, 1)
  GameTooltip:AddLine("Lights up when they have one (out of combat - the game hides debuffs in a fight).", 0.6, 0.6, 0.6, true)
  GameTooltip:Show()
end
local function makeDispelButton(b, i)
  local fake = b.fakeIndex ~= nil
  local d = CreateFrame("Button", nil, b, (not fake) and "SecureUnitButtonTemplate" or nil)
  d:RegisterForClicks("AnyUp")
  d:SetFrameLevel(b:GetFrameLevel() + 14)
  d.edge = d:CreateTexture(nil, "BACKGROUND"); d.edge:SetAllPoints(); d.edge:SetColorTexture(0, 0, 0, 0.9)
  d.icon = d:CreateTexture(nil, "ARTWORK"); d.icon:SetPoint("TOPLEFT", 1, -1); d.icon:SetPoint("BOTTOMRIGHT", -1, 1); d.icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
  local hl = d:CreateTexture(nil, "HIGHLIGHT"); hl:SetAllPoints(d.icon); hl:SetColorTexture(1, 1, 1, 0.25)
  S.HAE.wrap(d, "curebtns", b)                              -- r55: the editor's part + round corners (r60: re-named to its own cure part when laid out)
  S.HARD.icon(d.icon, d.edge, d); S.HARD.clip(hl, d)
  d:HookScript("OnEnter", dispelTooltip)
  d:HookScript("OnLeave", function() GameTooltip:Hide() end)
  if fake then
    d:SetScript("OnClick", function(self)
      local data = S.HealAssistFakeData and S.HealAssistFakeData(b.fakeIndex)
      if data and data.debuff and self.haTypes and self.haTypes[data.debuff] then data.debuff = nil end
    end)
  end
  b.haDispel[i] = d
  return d
end
-- buttons: layout and spells (out of combat; test frames any time)
-- size of the cure buttons and the room they take beside a frame (0 when off)
-- buttons sit OUTSIDE the frame, stacked top to bottom, together as tall as the frame at most
-- r60: returns the preset size (each button then takes its own editor size), the room the biggest one needs
-- r66: fh = the height of the frames being laid out (callers without a frame); with a frame: its own height
-- (raid frames are smaller than l.h: the stack ran past a 24 px raid frame)
local function dispelRoom(b, fh)
  local l = L()
  local list = (l.dispel ~= "off") and dispelButtons() or {}
  local n = #list
  if n == 0 then return 0, 0, 0 end
  local h = tonumber(fh)
  if not h and b then
    local bh = b:GetHeight()
    if type(bh) == "number" and not isSecret(bh) and bh > 0 then h = bh
    elseif RAID.frame(b) then h = RAID.cfg().h end
  end
  h = h or l.h or 40
  local size = max(8, min(l.dispelSize or 16, floor((h - 2 * (n - 1)) / n)))
  local big = size
  for _, info in ipairs(list) do
    local ed = S.HAE.get(S.HAE.curePart(info), b)
    if ed and tonumber(ed.s) then big = max(big, max(6, floor(size * tonumber(ed.s) + 0.5))) end
  end
  return size, big + 3, n
end
S.HealAssistDispelRoom = dispelRoom
function S.HealAssistDispelButtons(b)
  if not b or (combat() and not b.fakeIndex) then return end
  b.haDispel = b.haDispel or {}
  local l = L()
  -- r57: on another addon's frame (EllesmereUI): beside it like on ours, inside its bar's right edge, or none
  local foreign = (b.haForeign or (b.haPreview and S.HAE.pvEui)) and true or false   -- r61: the editor's EllesmereUI preview
  local mode = foreign and S.HAP.euiCure(b.haPreview and S.HAE.pvKey or nil) or "beside"
  if mode ~= "edge" and mode ~= "off" then mode = "beside" end
  local list = (l.dispel ~= "off" and mode ~= "off") and dispelButtons() or {}
  local size, _, n = dispelRoom(b)
  if foreign and n > 0 then                                  -- sized to their frame
    local fh = b:GetHeight()
    fh = (type(fh) == "number" and not isSecret(fh) and fh > 0) and fh or (l.h or 40)
    size = max(8, min(l.dispelSize or 16, floor((fh - 2 * (n - 1)) / n)))
  end
  local total = n * size + (n - 1) * 2
  local hp = b.haHp or b.hp or b
  for i, info in ipairs(list) do
    local d = b.haDispel[i] or makeDispelButton(b, i)
    local cid = S.HAE.curePart(info)                       -- r60: each cure button its own part
    S.HAE.reid(d, cid)
    local ed = S.HAE.get(cid, b) or {}
    local sc = tonumber(ed.s) or 1
    local ox, oy = tonumber(ed.x) or 0, tonumber(ed.y) or 0
    -- r66: the final spot / size / level / picture are worked out first; the game's layout calls (and the
    -- corner re-cut) run only when one of them changed (r65 re-anchored every button on every pass)
    local own, pt, rel, rp, x, y, lvl
    if mode == "edge" then
      -- r59 (user: "both the normal icons in this corner and light up the whole frame like it normally does
      -- in our frames"): the cure icons inside the bottom-right corner of their health bar, side by side
      -- going left; the frame itself gets the debuff colour (S.HealAssistEuiWash)
      local hh = hp:GetHeight()
      hh = (type(hh) == "number" and not isSecret(hh) and hh > 0) and hh or 30
      local cs = max(8, min(l.dispelSize or 16, floor(hh * 0.6)))
      own = max(6, floor(cs * sc + 0.5))
      -- r66: each icon steps left by the real widths of the ones before it (an editor size made them overlap)
      if i == 1 then b.haEdgeX = 0 end
      local ex = b.haEdgeX or 0
      b.haEdgeX = ex + own + 2
      pt, rel, rp, x, y = "BOTTOMRIGHT", hp, "BOTTOMRIGHT", -2 - ex + ox, 2 + oy
      lvl = max((hp.GetFrameLevel and hp:GetFrameLevel() or 0) + 12, b:GetFrameLevel() + 14)   -- above the rank areas
    else
      own = max(6, floor(size * sc + 0.5))
      local yy = total / 2 - (i - 1) * (size + 2)          -- stacked, centred on the frame's height (the preset spot)
      if l.dispel == "left" then pt, rel, rp, x, y = "TOPRIGHT", b, "LEFT", -2 + ox, yy + oy
      else pt, rel, rp, x, y = "TOPLEFT", b, "RIGHT", 2 + ox, yy + oy end
      lvl = b:GetFrameLevel() + 14
    end
    local lay, rv = d.haLay, S.HARD.value()
    if not lay or lay[1] ~= pt or lay[2] ~= rel or lay[3] ~= rp or lay[4] ~= x or lay[5] ~= y or lay[6] ~= own or lay[7] ~= lvl or lay[8] ~= info.icon or lay[9] ~= rv then
      d:ClearAllPoints()
      d:SetSize(own, own)
      d:SetPoint(pt, rel, rp, x, y)
      d:SetFrameLevel(lvl)
      d.icon:SetTexture(info.icon)
      S.HARD.reclip(d.icon); S.HARD.reclip(d.edge)
      lay = lay or {}
      lay[1], lay[2], lay[3], lay[4], lay[5], lay[6], lay[7], lay[8], lay[9] = pt, rel, rp, x, y, own, lvl, info.icon, rv
      d.haLay = lay
    end
    d.icon:Show(); d.edge:SetAlpha(1)
    d.haEdgeMode = (mode == "edge") or nil
    d.haInfo, d.haTypes = info, info.types
    if not b.fakeIndex then
      -- r72: the group header moves people around in a fight (ours and other addons'): the button asks its frame
      -- who it's on instead of keeping the unit it was given before the fight
      setAttr(d, "unit", nil); setAttr(d, "useparent-unit", true)
      setAttr(d, "type1", "spell"); setAttr(d, "spell1", info.name)
      setAttr(d, "type2", "spell"); setAttr(d, "spell2", info.name)
    end
    d:SetShown(b.haPreview or not S.HAE.hidden(cid, b))   -- r55: "Hide it" in the editor (hidden ones take no clicks)
  end
  for i = #list + 1, #b.haDispel do b.haDispel[i]:Hide() end
end

---------------------------------------------------------------------------
-- Debuffs drawn by the game (works in combat). WoW Forever ships Blizzard's AuraContainer
-- system (CustomAuraContainerTemplate): an addon creates a container and points it at a
-- unit; the game reads the auras in its own code and fills the container's buttons - the
-- addon only decides how they look and never sees the aura. Same route as Decursive's
-- Forever build and other Forever frame addons.
--   * per frame: one slot with the filter HARMFUL|RAID_PLAYER_DISPELLABLE (only debuffs
--     you can remove); its button covers the frame and carries a wash over the bar,
--     tinted by the game in the debuff type's colour, plus the type name (SetDispelTypeText)
--   * per cure button: the same slot on a tiny container; its glow uses a colour map where
--     the types that button can't cure are black on an ADD blend = invisible, so only the
--     right button lights up
-- If the client lacks the template, the old (out-of-combat only) reading is used.
---------------------------------------------------------------------------
local engine = { ok = nil }
do
local EMPTY_W = {}
local STYLE = Enum and Enum.CustomAuraButtonDispelTypeTextureStyle or {}
local DICON = { Magic = "Interface\\RaidFrame\\Raid-Icon-DebuffMagic", Curse = "Interface\\RaidFrame\\Raid-Icon-DebuffCurse",
  Poison = "Interface\\RaidFrame\\Raid-Icon-DebuffPoison", Disease = "Interface\\RaidFrame\\Raid-Icon-DebuffDisease" }
local function colorObj(c) if CreateColor then return CreateColor(c[1], c[2], c[3], 1) end return { r = c[1], g = c[2], b = c[3] } end
local function dispelColorMap(onlyTypes)
  local m = {}
  for _, t in ipairs(DTYPES) do
    if not onlyTypes or onlyTypes[t] then m[t] = colorObj(DCOLOR[t]) else m[t] = colorObj({ 0, 0, 0 }) end
  end
  return m
end
local function iconAssetMap()
  local m = {}
  for t, path in pairs(DICON) do m[t] = { asset = path } end
  return m
end
-- The game only lets addons set up aura buttons while aura data is readable: out of combat and
-- not while C_Secrets.ShouldAurasBeSecret() says so (inside instances it can stay true). Built
-- buttons keep working afterwards - in combat too. (KstyleUI on Forever does the same.)
local function auraOpen()
  if combat() then return false end
  if C_Secrets and C_Secrets.ShouldAurasBeSecret then
    local ok, secret = pcall(C_Secrets.ShouldAurasBeSecret)
    if not ok or isSecret(secret) then return false end
    return secret ~= true
  end
  return true
end
engine.open = auraOpen
local function newContainer(parent)
  if engine.ok == false then return nil end
  -- the containers' template lives in a load-on-demand Blizzard addon (EllesmereUI / KstyleUI load it too)
  local A = C_AddOns
  if not engine.loaded and A and A.IsAddOnLoaded and A.LoadAddOn then
    engine.loaded = true
    if not A.IsAddOnLoaded("Blizzard_AuraContainer") then pcall(A.LoadAddOn, "Blizzard_AuraContainer") end
  end
  local ok, c = pcall(CreateFrame, "AuraContainer", nil, parent, "CustomAuraContainerTemplate")
  if not ok or type(c) ~= "table" or type(c.AddAuraSlot) ~= "function" or type(c.SetUnit) ~= "function" then
    engine.ok = false; engine.why = ok and "the aura container has no slots on this client" or tostring(c); return nil
  end
  engine.ok = true
  if c.EnableMouse then pcall(c.EnableMouse, c, false) end
  return c
end
-- add the one slot to a container; initializeFrame hands us its button: pin it over `over`
-- (the game doesn't place a slot's button - unplaced it never shows), let clicks through,
-- then dress it. Returns the dressed button or nil (+ reason).
local function addSlot(c, key, over, dress)
  local slotBtn, why
  local ok, err = pcall(c.AddAuraSlot, c, key, "HARMFUL|RAID_PLAYER_DISPELLABLE", {
    initializeFrame = function(btn)
      if type(btn) ~= "table" or type(btn.AddDispelTypeTexture) ~= "function" then why = "the slot button has no dispel textures"; return end
      pcall(btn.EnableMouse, btn, false)
      if btn.SetMouseClickEnabled then pcall(btn.SetMouseClickEnabled, btn, false) end
      if btn.SetMouseMotionEnabled then pcall(btn.SetMouseMotionEnabled, btn, false) end
      btn:ClearAllPoints()
      btn:SetAllPoints(over)
      local fine, e = pcall(dress, btn)
      if fine then slotBtn = btn else why = tostring(e) end
    end,
  })
  if not ok then why = tostring(err) end
  if not slotBtn then
    if c.SetAuraSlotEnabled then pcall(c.SetAuraSlotEnabled, c, key, false) end
    c:Hide()
    engine.why = why or "the slot was refused"
  end
  return slotBtn
end
-- frame: a wash over the health bar + a small type icon, both tinted / picked by the game
local function makeFrameWatch(b)
  local hp = b.haHp or b.hp or b                     -- r59: also another addon's frame (their health bar, haHp)
  local c = newContainer(b)
  if not c then return nil end
  c:SetAllPoints(b)
  c:SetFrameLevel(hp:GetFrameLevel() + 1)
  local btn = addSlot(c, "hadispel", b, function(btn)
    local hold = CreateFrame("Frame", nil, btn)          -- textures live on a child placed on the bar
    hold:SetAllPoints(hp)
    hold:SetFrameLevel(hp:GetFrameLevel() + 2)         -- (r50: above the wash frame: icon + border stay on top)
    -- r50: the game owns the alpha of every texture it tints (AddDispelTypeTexture stamps Alpha, VertexColor
    -- and Shown - EllesmereUI_AuraKit notes), so a texture's own SetAlpha was ignored and the wash stayed
    -- solid (user 2026-12-22, tint strength 5%). The wash sits on its own frame and that FRAME's alpha sets
    -- how strong it is.
    local washF = CreateFrame("Frame", nil, btn)
    washF:SetAllPoints(hp)
    washF:SetFrameLevel(hp:GetFrameLevel() + 1)
    washF:SetAlpha(L().dispelWash or 0.15)
    local wash = washF:CreateTexture(nil, "ARTWORK")
    wash:SetAllPoints(washF)
    wash:SetTexture(WHITE)
    btn.haWashF = washF
    btn:AddDispelTypeTexture(wash, { style = STYLE.PreserveAsset or 3, showWhenHarmful = true, customDispelColorMap = dispelColorMap(nil) })
    if not b.haForeign then pcall(S.HARD.clip, wash, washF) end   -- r55: round corners like the bar (r59: their bars stay square)
    local icon = hold:CreateTexture(nil, "OVERLAY")
    icon:SetSize(14, 14); icon:SetPoint("CENTER", hold, "CENTER", 0, 0)
    btn:AddDispelTypeTexture(icon, { style = STYLE.CustomAsset or 4, showWhenHarmful = true, customDispelAssetMap = iconAssetMap() })
    -- r49: a 2 px border in the debuff's colour around the bar: the type stays easy to see while the
    -- wash is faint enough to read the health through it
    local edges = {}
    for k = 1, 4 do
      local e = hold:CreateTexture(nil, "OVERLAY", nil, 2)
      e:SetTexture(WHITE)
      if k == 1 then e:SetPoint("TOPLEFT"); e:SetPoint("TOPRIGHT"); e:SetHeight(2)
      elseif k == 2 then e:SetPoint("BOTTOMLEFT"); e:SetPoint("BOTTOMRIGHT"); e:SetHeight(2)
      elseif k == 3 then e:SetPoint("TOPLEFT"); e:SetPoint("BOTTOMLEFT"); e:SetWidth(2)
      else e:SetPoint("TOPRIGHT"); e:SetPoint("BOTTOMRIGHT"); e:SetWidth(2) end
      if pcall(btn.AddDispelTypeTexture, btn, e, { style = STYLE.PreserveAsset or 3, showWhenHarmful = true, customDispelColorMap = dispelColorMap(nil) }) then
        edges[#edges + 1] = e
        if not b.haForeign then pcall(S.HARD.clip, e, hold) end   -- r55: the line follows the round corners
      else e:Hide() end
    end
    btn.haHold, btn.haWash, btn.haIcon, btn.haEdges = hold, wash, icon, edges
  end)
  if not btn then return c, nil end
  b.haWatchBtn = btn
  engine.built = (engine.built or 0) + 1
  return c, btn
end
-- r66: the frames whose debuff colour watcher is shown now (engine.built counts every one ever made)
engine.washFrames = function()
  local n = 0
  for _, b in ipairs(kids or EMPTY_W) do if b.haWatch and b.haWatch:IsShown() then n = n + 1 end end
  return n
end
-- glow on a cure button, only for the types it cures
local function makeCureWatch(d, types)
  local c = newContainer(d)
  if not c then return nil end
  c:SetAllPoints(d)
  c:SetFrameLevel(d:GetFrameLevel() + 2)
  local btn = addSlot(c, "hacure", d, function(btn)
    local hold = CreateFrame("Frame", nil, btn)
    hold:SetPoint("TOPLEFT", d, "TOPLEFT", -2, 2); hold:SetPoint("BOTTOMRIGHT", d, "BOTTOMRIGHT", 2, -2)
    local glow = hold:CreateTexture(nil, "OVERLAY")
    glow:SetAllPoints(hold)
    glow:SetTexture(WHITE); glow:SetBlendMode("ADD"); glow:SetAlpha(0.55)
    btn:AddDispelTypeTexture(glow, { style = STYLE.PreserveAsset or 3, showWhenHarmful = true, customDispelColorMap = dispelColorMap(types) })
  end)
  -- r66: refused once = for good (as the timer / debuff rows): r65 made a new container on every pass
  if not btn then engine.cureFail, engine.cureWhy = true, engine.why; return nil end
  return c
end
-- frames waiting for aura data to be readable before their watchers can be set up
local waiting = {}
local waitFrame
local function retryWaiting()
  if not auraOpen() then return end
  local list = {}
  for b in pairs(waiting) do list[#list + 1] = b end
  for _, b in ipairs(list) do waiting[b] = nil; if S.HealAssistAuraWatch then pcall(S.HealAssistAuraWatch, b) end end
end
local function waitFor(b)
  waiting[b] = true
  if not waitFrame then
    waitFrame = CreateFrame("Frame")
    pcall(waitFrame.RegisterEvent, waitFrame, "PLAYER_REGEN_ENABLED")
    pcall(waitFrame.RegisterEvent, waitFrame, "ADDON_RESTRICTION_STATE_CHANGED")
    pcall(waitFrame.RegisterEvent, waitFrame, "ZONE_CHANGED_NEW_AREA")
    pcall(waitFrame.RegisterEvent, waitFrame, "PLAYER_ENTERING_WORLD")
    waitFrame:SetScript("OnEvent", function() if C_Timer and C_Timer.After then C_Timer.After(0.5, retryWaiting) else retryWaiting() end end)
  end
end
engine.waiting = waiting

-- Heal over time: a row of the game's own aura buttons (icon, swipe, seconds left, stacks) for
-- the heal-over-time spells only (candidateFilters.includeSpellIDs: Renew, Regrowth, Rejuvenation,
-- every rank, + every rank of your own added spells). Mine only ("HELPFUL|PLAYER") or everyone's
-- ("HELPFUL"). Same rules as the debuff wash: set up only while auras are readable, then live in
-- combat. One row per look (size, count, whose, corner, spell list) is kept and switched, never rebuilt.
local hotCache = { set = nil, n = 0, mine = false, ver = 0 }
local function hotIDs()
  if S.HealAssistHotDirty or not hotCache.set then
    local myKeys = classKeys()               -- first: it may rebuild SPELLS' custom entries (not mid-loop)
    for _, key in ipairs(myKeys) do ranks(key) end
    S.HealAssistHotDirty = nil
    local set, n = {}, 0
    local function add(id) if id and not set[id] then set[id] = true; n = n + 1 end end
    for _, id in ipairs(HOT_AURAS) do add(id) end
    for key, sp in pairs(SPELLS) do
      if sp.hot or sp.custom or sp.aura then         -- r52: aura = shields (Power Word: Shield, Earth Shield...)
        for _, id in ipairs(sp.ids or EMPTY_W) do add(id) end
        add(sp.baseID)
        -- the ids the spellbook really has (WoW Forever has second sets of ranks, e.g. Renew 425268-425277)
        local R = ranks(key); if R and R.byRank then for _, id in pairs(R.byRank) do add(id) end end
      end
    end
    local mine = false                       -- does my class have a heal over time (or a spell of my own)?
    for _, key in ipairs(myKeys) do if SPELLS[key] and (SPELLS[key].hot or SPELLS[key].custom or SPELLS[key].aura) then mine = true end end
    -- r66: the version moves only when the id set itself changed (a refresh with the same spells used to
    -- give every frame a new row each time: the settings window's OnShow, buildRanks, profile switches)
    local list = {}
    for id in pairs(set) do list[#list + 1] = id end
    table.sort(list, function(a, z) return tostring(a) < tostring(z) end)
    local key = table.concat(list, ",")
    if key ~= hotCache.key then hotCache.key, hotCache.ver = key, hotCache.ver + 1 end
    hotCache.set, hotCache.n, hotCache.mine = set, n, mine
  end
  return hotCache.set, hotCache.ver, hotCache.mine
end
S.HealAssistHotsMine = function() local _, _, mine = hotIDs(); return mine end
S.HealAssistHotIDs = function() local set = hotIDs(); return set, hotCache.n end
-- seconds-left text: the engine needs a formatter (as KstyleUI passes); nil = use the swipe's numbers
local hotFormatter                         -- only a found formatter is kept (the engine may load later)
S.HealAssistHasFormatter = function() return hotFormatter ~= nil end
local function durationFormatter()
  if not hotFormatter then
    local ok, f
    if AuraContainerInbound and AuraContainerInbound.GetDefaultAuraDurationFormatter then
      ok, f = pcall(AuraContainerInbound.GetDefaultAuraDurationFormatter)
      if ok and f then hotFormatter = f end
    end
    if not hotFormatter and C_StringUtil and C_StringUtil.CreateSecondsFormatter then
      ok, f = pcall(C_StringUtil.CreateSecondsFormatter)
      if ok and f then hotFormatter = f end
    end
  end
  return hotFormatter
end
local function hotLook(b)
  local l = L()
  local pos, want = RAID.hotSpot(b)                 -- party and raid frames each have their own corner / size
  local size = max(8, min(want, floor((b:GetHeight() or 36) - 6)))
  local width = (b.hp and b.hp:GetWidth() or b:GetWidth() or 90) - 4
  if pos == "TOPLEFT" then local rs = RAID.roleSize(b); if rs > 0 then width = width - rs - 2 end end   -- after the role icon
  local room = max(1, floor(width / (size + 2)))
  return size, max(1, min(6, l.hotMax or 3, room)), (l.hotWho == "all") and "HELPFUL" or "HELPFUL|PLAYER", pos
end
local function dressHot(btn, size)
  -- the engine only POSITIONS group buttons; their size is ours, and an unsized button draws nothing
  -- (EllesmereUI_AuraKit ApplyStyleToRegions). Only allowed here, while the button is being made.
  pcall(btn.SetSize, btn, size, size)
  pcall(btn.EnableMouse, btn, false)
  if btn.SetMouseClickEnabled then pcall(btn.SetMouseClickEnabled, btn, false) end
  if btn.SetMouseMotionEnabled then pcall(btn.SetMouseMotionEnabled, btn, false) end
  local edge = btn:CreateTexture(nil, "BACKGROUND")
  edge:SetPoint("TOPLEFT", -1, 1); edge:SetPoint("BOTTOMRIGHT", 1, -1); edge:SetColorTexture(0, 0, 0, 0.9)
  local icon = btn:CreateTexture(nil, "ARTWORK")
  icon:SetAllPoints(btn); icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
  pcall(S.HARD.icon, icon, edge, btn, size)                 -- r55: round corners
  local cd = CreateFrame("Cooldown", nil, btn, "CooldownFrameTemplate")
  cd:SetAllPoints(icon); cd:SetReverse(true); cd:SetDrawEdge(false); cd:SetHideCountdownNumbers(true)
  pcall(S.HARD.sweep, cd, size)
  local over = CreateFrame("Frame", nil, btn)
  over:SetAllPoints(btn); over:SetFrameLevel(cd:GetFrameLevel() + 1)
  local tm = over:CreateFontString(nil, "OVERLAY")
  tm:SetFont(STANDARD_TEXT_FONT, max(7, floor(size * 0.62)), "OUTLINE"); tm:SetPoint("CENTER", 0, 0)
  local ct = over:CreateFontString(nil, "OVERLAY")
  ct:SetFont(STANDARD_TEXT_FONT, max(6, floor(size * 0.5)), "OUTLINE"); ct:SetPoint("BOTTOMRIGHT", 2, -1)
  btn:SetIcon(icon)
  btn:SetDurationCooldown(cd)
  if btn.SetApplicationCount then
    if not pcall(btn.SetApplicationCount, btn, ct, {}) then pcall(btn.SetApplicationCount, btn, ct) end
  end
  -- seconds left written by the game (with a formatter); else the cooldown swipe's own numbers
  local f = durationFormatter()
  local ok = f and btn.SetDurationText and pcall(btn.SetDurationText, btn, tm, { textFormatter = f })
  if not ok then tm:Hide(); cd:SetHideCountdownNumbers(false) end
end
-- on: group, its count, container (EllesmereUI's order); off: count 0, group, container
local function hotSwitch(c, on)
  if not c then return end
  local gk = c.haKey or "hahots"                 -- the row's group (heal over time / debuffs)
  local cap = c.SetAuraGroupMaxFrameCount and c.haHotN
  if on then
    if c.SetAuraGroupEnabled then pcall(c.SetAuraGroupEnabled, c, gk, true) end
    if cap then pcall(c.SetAuraGroupMaxFrameCount, c, gk, c.haHotN) end
    if c.SetEnabled then pcall(c.SetEnabled, c, true) end
  else
    if cap then pcall(c.SetAuraGroupMaxFrameCount, c, gk, 0) end
    if c.SetAuraGroupEnabled then pcall(c.SetAuraGroupEnabled, c, gk, false) end
    if c.SetEnabled then pcall(c.SetEnabled, c, false) end
  end
  c:SetShown(on)
end
S.HealAssistHotSwitchForTest = function(c, on) return hotSwitch(c, on) end
-- r55: the editor changed the cure buttons: lay them out again (out of combat)
S.HAERefreshCure = function()
  if combat() then return end
  if S.HealAssistLayout then pcall(S.HealAssistLayout) end   -- their size changes the room beside the frames
  for _, b in pairs(test.frames) do if b.haDispel then pcall(S.HealAssistDispelButtons, b) end end
  local pv = S.HAE.win and S.HAE.win.pv
  if pv then pcall(S.HealAssistDispelButtons, pv) end
end

-- one row of aura icons in a corner of the frame (heal over time, debuffs): returns the container, or
-- nil + why when the game refuses it. ids = only these spells (nil = every aura the filter passes).
local function makeRow(b, gk, size, n, filter, pos, ids, dress, gap)
  gap = gap or 2
  local c = newContainer(b)
  if not c then return nil, "no container" end
  if type(c.AddAuraGroup) ~= "function" then
    hotSwitch(c, false); return nil, "this client's aura containers have no groups"
  end
  c.haKey = gk
  -- r55: the editor moves / sizes a holder of ours, never the game's container itself (its own code may
  -- call its methods: they stay untouched)
  local part = (gk == "hahots" and "timers") or (gk == "hadebuffs" and "debuffs") or (gk == "hasoul" and "soul") or nil
  local place = c
  if part then
    local h = CreateFrame("Frame", nil, b)
    h:SetFrameLevel(b.hp:GetFrameLevel() + 5)
    c:SetParent(h); c.haHolder = h
    S.HAE.wrap(h, part, b)
    place = h
  end
  place:SetSize(n * (size + gap), size)
  c:SetSize(n * (size + gap), size)
  place:ClearAllPoints()
  RAID.placeCorner(place, b, pos)
  -- the game sizes the container to its icons: pin it by the same corner, or one icon sits at the holder's
  -- far side (r56: Riptide showed mid-frame on the right corner)
  if place ~= c then c:ClearAllPoints(); c:SetPoint(pos, place, pos, 0, 0) end
  -- lay the icons out from that corner (left corners grow right, right corners grow left)
  local setA = c.SetFlowLayoutAnchorPoint or c.SetAuraLayoutAnchorPoint
  local setG = c.SetFlowLayoutGrowthDirection or c.SetAuraLayoutGrowthDirection
  local FD = AnchorUtil and AnchorUtil.FlowDirection or { Left = -1, Right = 1, Up = 1, Down = -1 }
  local anchorAt = (pos == "CENTER") and "LEFT" or pos
  if setA then pcall(setA, c, anchorAt) end
  if setG and FD then
    local right = not pos:find("RIGHT")
    pcall(setG, c, right and FD.Right or FD.Left, pos:find("BOTTOM") and FD.Up or FD.Down)
  end
  c:SetFrameLevel(b.hp:GetFrameLevel() + 5)
  -- the order EllesmereUI's raid frames use on WoW Forever (its working HoT "chains"): declare the group
  -- empty (count 0, default sort), then set its spell list, switch it on and give it its count
  -- (a client without those setters gets the group the old way: count and spell list inline)
  local sortM = AuraContainerSortMethod and AuraContainerSortMethod.Default
  local late = c.SetAuraGroupMaxFrameCount and c.SetAuraGroupEnabled and (not ids or c.SetAuraGroupCandidateFilters) and true or false
  local ok, err = pcall(c.AddAuraGroup, c, gk, filter, {
    maxFrameCount = late and 0 or n, sortMethod = sortM,
    candidateFilters = (ids and not late) and { includeSpellIDs = ids } or nil,
    layout = { elementWidth = size, elementHeight = size, elementSpacing = gap, lineSpacing = gap },
    initializeFrame = function(btn) pcall(dress, btn, size) end,
  })
  if ok and late and ids then ok, err = pcall(c.SetAuraGroupCandidateFilters, c, gk, { includeSpellIDs = ids }) end
  if ok and late then ok, err = pcall(c.SetAuraGroupEnabled, c, gk, true) end
  if ok and late then ok, err = pcall(c.SetAuraGroupMaxFrameCount, c, gk, n) end
  if not ok then
    hotSwitch(c, false)
    if c.haHolder then c.haHolder:Hide() end     -- r66: the holder of a refused row goes too
    return nil, tostring(err)
  end
  c.haHotN = n
  if c.SetEnabled then pcall(c.SetEnabled, c, true) end
  return c
end
local function makeHots(b, size, n, filter, pos)
  local ids = hotIDs()
  if hotCache.n == 0 or engine.hotFail then return nil end
  local c, why = makeRow(b, "hahots", size, n, filter, pos, ids, dressHot)
  if not c and why ~= "no container" then engine.hotFail, engine.hotWhy = true, why end   -- refused once = for good
  return c
end
-- debuff icons: the heal-over-time look plus a border the game colours by the debuff's type
-- (Magic / Curse / Poison / Disease, same colours as the bar wash; typeless ones keep the black edge)
local function dressDebuff(btn, size)
  dressHot(btn, size)
  local tint = btn:CreateTexture(nil, "BACKGROUND", nil, 1)
  tint:SetPoint("TOPLEFT", -2, 2); tint:SetPoint("BOTTOMRIGHT", 2, -2)
  tint:SetTexture(WHITE); tint:SetVertexColor(0, 0, 0)   -- black until the game tints it (typeless debuffs)
  if btn.AddDispelTypeTexture then
    if not pcall(btn.AddDispelTypeTexture, btn, tint, { style = STYLE.PreserveAsset or 3, showWhenHarmful = true, customDispelColorMap = dispelColorMap(nil) }) then
      tint:Hide()
    end
  else tint:Hide() end
end
-- the debuff row's look on this frame: size, count, corner
local function debuffLook(b)
  local l = L()
  local want = RAID.frame(b) and RAID.cfg().hotSize or l.debuffSize or 14
  local size = max(8, min(want, floor((b:GetHeight() or 36) - 6)))
  local pos = l.debuffPos or "BOTTOMLEFT"
  local width = (b.hp and b.hp:GetWidth() or b:GetWidth() or 90) - 4
  if pos == "TOPLEFT" then local rs = RAID.roleSize(b); if rs > 0 then width = width - rs - 2 end end
  local room = max(1, floor(width / (size + 4)))
  return size, max(1, min(6, l.debuffMax or 3, room)), pos
end
local function watchDebuffs(b, u, open)
  local l = L()
  if not l.debuffs or engine.ok == false or engine.debuffFail then
    if b.haDebuffs and b.haDebuffs:IsShown() then hotSwitch(b.haDebuffs, false) end
    return
  end
  local size, n, pos = debuffLook(b)
  local sig = size .. "|" .. n .. "|" .. pos .. (pos == "TOPLEFT" and ("+" .. RAID.roleSize(b)) or "")
  b.haDebBy = b.haDebBy or {}
  if b.haDebSig ~= sig then
    local c = b.haDebBy[sig]
    if not c then
      if not open then waitFor(b) return end
      local why
      c, why = makeRow(b, "hadebuffs", size, n, "HARMFUL", pos, nil, dressDebuff, 4)   -- rings stick out 2 px
      if not c then
        if why ~= "no container" then engine.debuffFail, engine.debuffWhy = true, why end
        return
      end
      b.haDebBy[sig] = c
    end
    if b.haDebuffs and b.haDebuffs ~= c then hotSwitch(b.haDebuffs, false) end
    b.haDebuffs, b.haDebSig, b.haDebUnit = c, sig, nil
  end
  local fresh = false
  if b.haDebUnit ~= u then b.haDebUnit = u; pcall(b.haDebuffs.SetUnit, b.haDebuffs, u); fresh = true end
  if not b.haDebuffs:IsShown() then hotSwitch(b.haDebuffs, true); fresh = true end
  if fresh and b.haDebuffs.UpdateAllAuras then pcall(b.haDebuffs.UpdateAllAuras, b.haDebuffs) end
end
-- r52: Weakened Soul (anyone's) as one icon with its time left, in the top corner the heal-over-time row
-- doesn't use - drawn by the game, so also in combat (user: "option a": see it, then pick the click)
S.HEALASSIST_SOUL = { 6788 }
local function dressSoul(btn, size)
  dressHot(btn, size)
  local ring = btn:CreateTexture(nil, "BACKGROUND", nil, 1)
  ring:SetPoint("TOPLEFT", -2, 2); ring:SetPoint("BOTTOMRIGHT", 2, -2); ring:SetColorTexture(0.9, 0.15, 0.15, 1)
end
local function soulLook(b)
  local hpos, want = RAID.hotSpot(b)
  local pos = (hpos == "TOPRIGHT") and "TOPLEFT" or "TOPRIGHT"
  local size = max(8, min(want, floor((b:GetHeight() or 36) - 6)))
  return size, pos
end
S.HealAssistSoulLook = soulLook
local function watchSoul(b, u, open)
  local l = L()
  if not l.soul or myClass() ~= "PRIEST" or engine.ok == false or engine.soulFail then
    if b.haSoul and b.haSoul:IsShown() then hotSwitch(b.haSoul, false) end
    return
  end
  local size, pos = soulLook(b)
  local sig = size .. "|" .. pos .. (pos == "TOPLEFT" and ("+" .. RAID.roleSize(b)) or "")
  b.haSoulBy = b.haSoulBy or {}
  if b.haSoulSig ~= sig then
    local c = b.haSoulBy[sig]
    if not c then
      if not open then waitFor(b) return end
      local why
      c, why = makeRow(b, "hasoul", size, 1, "HARMFUL", pos, S.HEALASSIST_SOUL, dressSoul, 4)
      if not c then
        if why ~= "no container" then engine.soulFail, engine.soulWhy = true, why end
        return
      end
      b.haSoulBy[sig] = c
    end
    if b.haSoul and b.haSoul ~= c then hotSwitch(b.haSoul, false) end
    b.haSoul, b.haSoulSig, b.haSoulUnit = c, sig, nil
  end
  local fresh = false
  if b.haSoulUnit ~= u then b.haSoulUnit = u; pcall(b.haSoul.SetUnit, b.haSoul, u); fresh = true end
  if not b.haSoul:IsShown() then hotSwitch(b.haSoul, true); fresh = true end
  if fresh and b.haSoul.UpdateAllAuras then pcall(b.haSoul.UpdateAllAuras, b.haSoul) end
end
engine.debuffFrames = function()
  local n = 0
  for _, b in ipairs(kids) do if b.haDebuffs and b.haDebuffs:IsShown() then n = n + 1 end end
  return n
end
-- create / switch the heal-over-time row of a frame (out of combat)
local function watchHots(b, u, open)
  local l = L()
  local _, count, mine = hotIDs()             -- count = the spell list's version (changes on any edit)
  if not l.hots or engine.ok == false or engine.hotFail or hotCache.n == 0 or (l.hotWho ~= "all" and not mine) then
    if b.haHots and b.haHots:IsShown() then hotSwitch(b.haHots, false) end
    return
  end
  local size, n, filter, pos = hotLook(b)
  local posK = (pos == "TOPLEFT") and (pos .. "+" .. RAID.roleSize(b)) or pos   -- moved over by a role icon
  -- r66: worked out on every call (as the debuff / Weakened Soul rows do): r65 kept the inputs before the
  -- build, so a first try that had to wait (auras closed) never built the row afterwards
  local sig = size .. "|" .. n .. "|" .. filter .. "|" .. posK .. "|" .. count
  b.haHotsBy = b.haHotsBy or {}
  if b.haHotsSig ~= sig then
    local c = b.haHotsBy[sig]
    if not c then
      if not open then waitFor(b) return end
      c = makeHots(b, size, n, filter, pos)
      if not c then return end
      b.haHotsBy[sig] = c
    end
    if b.haHots and b.haHots ~= c then hotSwitch(b.haHots, false) end
    b.haHots, b.haHotsSig, b.haHotsUnit = c, sig, nil
  end
  if not b.haHots then return end
  local fresh = false
  -- person first, then switch on / show (EllesmereUI shows last), then a full read
  if b.haHotsUnit ~= u then b.haHotsUnit = u; pcall(b.haHots.SetUnit, b.haHots, u); fresh = true end
  if not b.haHots:IsShown() then hotSwitch(b.haHots, true); fresh = true end
  -- the engine only follows changes after a full read: ask for one whenever it gets a person or is shown
  if fresh and b.haHots.UpdateAllAuras then pcall(b.haHots.UpdateAllAuras, b.haHots) end
end
engine.hotFrames = function()
  local n = 0
  for _, b in ipairs(kids or EMPTY_W) do if b.haHots and b.haHots:IsShown() then n = n + 1 end end
  return n
end
-- create / point the watchers of a frame (out of combat)
function S.HealAssistAuraWatch(b)
  if not b or b.fakeIndex or combat() then return end
  local l = L()
  local u = b:GetAttribute("unit")
  local open = auraOpen()                          -- r66: asked once per frame (was 4 times)
  pcall(watchHots, b, u, open)
  pcall(watchDebuffs, b, u, open)
  pcall(watchSoul, b, u, open)
  local want = l.dispelEngine and (l.dispelColor or l.dispel ~= "off")
  if not want or engine.ok == false then
    if b.haWatch then b.haWatch:Hide() end
    for _, d in ipairs(b.haDispel or EMPTY_W) do if d.haWatch then d.haWatch:Hide() end end
    return
  end
  if not b.haWatch then
    if not open then waitFor(b) return end
    b.haWatch = makeFrameWatch(b)
  end
  local c = b.haWatch
  if c and b.haWatchBtn then
    c:SetShown(l.dispelColor and true or false)
    if b.haWatchUnit ~= u then b.haWatchUnit = u; pcall(c.SetUnit, c, u); if c.UpdateAllAuras then pcall(c.UpdateAllAuras, c) end end
    local w = b.haWatchBtn
    if w.haWashF then w.haWashF:SetAlpha(l.dispelWash or 0.15) end
    if w.haIcon then w.haIcon:SetShown(l.dispelText and true or false) end
  end
  S.HealAssistCureWatch(b, u, open)
end
-- r59: another addon's frame in the "Edge" style gets the debuff colour over its health bar, as ours do
-- (the wash + the coloured border; no type icon in the middle - their name is there). Tried again by
-- their frames' own tick while the game keeps aura data closed.
function S.HealAssistEuiWash(f)
  if not f or not f.haForeign or combat() then return end
  local l = L()
  local want = S.HAP.euiCure() == "edge" and l.dispelEngine and l.dispelColor and engine.ok ~= false
  if not want then if f.haWatch then f.haWatch:Hide() end return end
  if not f.haWatch then
    if not auraOpen() then return end
    f.haWatch = makeFrameWatch(f)
  end
  local c, w = f.haWatch, f.haWatchBtn
  if not c or not w then return end
  c:Show()
  local u = f:GetAttribute("unit")
  if f.haWatchUnit ~= u then f.haWatchUnit = u; pcall(c.SetUnit, c, u); if c.UpdateAllAuras then pcall(c.UpdateAllAuras, c) end end
  if w.haWashF then w.haWashF:SetAlpha(l.dispelWash or 0.15) end
  if w.haIcon then w.haIcon:Hide() end
end
-- the glow on a frame's cure buttons (r57: also on other addons' frames)
function S.HealAssistCureWatch(b, u, open)
  if not b or b.fakeIndex or combat() then return end
  if u == nil then u = b:GetAttribute("unit") end
  if open == nil then open = auraOpen() end
  local l = L()
  local want = l.dispelEngine and (l.dispelColor or l.dispel ~= "off") and engine.ok ~= false
  for _, d in ipairs(b.haDispel or EMPTY_W) do
    if want and d:IsShown() and d.haTypes then
      local sig = d.haInfo and d.haInfo.typeList or ""
      if d.haWatch and d.haWatchSig ~= sig then
        -- r66: the old watch is let go of properly (no person, switched off), not just hidden
        local old = d.haWatch
        pcall(old.SetUnit, old, nil)
        if old.SetEnabled then pcall(old.SetEnabled, old, false) end
        old:Hide(); d.haWatch = nil; d.haWatchUnit = nil
      end
      if not d.haWatch and not engine.cureFail then
        if open then d.haWatch = makeCureWatch(d, d.haTypes); d.haWatchSig = sig elseif not b.haForeign then waitFor(b) end
      end
      if d.haWatch then
        d.haWatch:Show()
        if d.haWatchUnit ~= u then
          d.haWatchUnit = u; pcall(d.haWatch.SetUnit, d.haWatch, u)
          if d.haWatch.UpdateAllAuras then pcall(d.haWatch.UpdateAllAuras, d.haWatch) end
        end
      end
    elseif d.haWatch then d.haWatch:Hide() end
  end
end
end
-- the game draws this frame's debuffs (its watcher is set up and showing)
local function engineOn(b) return L().dispelEngine and engine.ok and b and b.haWatchBtn ~= nil and b.haWatch and b.haWatch:IsShown() end
S.HealAssistEngine = engine

-- colour / text / which button is needed (in and out of combat, display only)
local EMPTY = {}       -- (read only: instead of a new {} on every paint)
local dnames = {}      -- (reused for the debuff names line)
local function paintDispel(b, u, fake)
  local l = L()
  local deb
  local eng = not fake and engineOn(b)
  if fake then deb = fake.debuff and { [fake.debuff] = true } or {}
  else
    local nowT = GetTime()
    if b.haDebDirty or not b.haDebAt or nowT - b.haDebAt > 1 then
      b.haDebDirty, b.haDebAt = nil, nowT
      local d = readDebuffs(u)
      if d then b.haDeb = d
      elseif eng then b.haDeb = nil end -- refused: the game's wash shows it; no stale colour of ours
      -- (no engine: keep what we saw last)
    end
    deb = b.haDeb or EMPTY
  end
  for i = #dnames, 1, -1 do dnames[i] = nil end
  local show, names = nil, dnames
  for _, t in ipairs(DTYPES) do
    if deb[t] and (not l.dispelMine or canCure(t)) then
      show = show or t
      local c = DCOLOR[t]
      names[#names + 1] = string.format("|cff%02x%02x%02x%s|r", floor(c[1] * 255), floor(c[2] * 255), floor(c[3] * 255), t)
    end
  end
  if show and l.dispelColor then
    local c = DCOLOR[show]
    b.hp:SetStatusBarColor(c[1], c[2], c[3])
    b.hp.bg:SetColorTexture(c[1] * 0.18, c[2] * 0.18, c[3] * 0.18, 0.95)
  end
  if b.dispelText then
    b.dispelText:SetText((show and l.dispelText) and table.concat(names, " ") or "")
  end
  for _, d in ipairs(b.haDispel or EMPTY) do
    if d:IsShown() then
      local need
      for _, t in ipairs(DTYPES) do if d.haTypes and d.haTypes[t] and deb[t] then need = need or t end end
      pcall(d.SetAlpha, d, (need or (eng and not b.haDeb)) and 1 or l.dispelIdle)
      if need then local c = DCOLOR[need]; d.edge:SetColorTexture(c[1], c[2], c[3], 1) else d.edge:SetColorTexture(0, 0, 0, 0.9) end
    end
  end
end

---------------------------------------------------------------------------
-- r53: out of range / out of line of sight (user: "Make player boxes fade when out of range or not in line of
-- sight and display OOR or LOS in red text in the center to clarify which is the case").
-- Range: the game's UnitInRange (may come back hidden: then the game itself sets the fade / text strength).
-- Line of sight: no game function tells it, so - like other healing frames - a heal you click that fails with
-- "Target not in line of sight" marks that person for a few seconds (a heal that lands clears it).
---------------------------------------------------------------------------
do
local LOS = { till = {}, SECS = 4 }
S.HALOS = LOS
-- the words keep full strength on a faded frame (they say why it's faded) - only the out-of-combat fade
-- of the whole block applies; size follows the frame's height so small raid frames keep their name readable
local function texts(b)
  local par = b.over or b
  if not b.haOOR then
    local function mk(t)
      local f = par:CreateFontString(nil, "OVERLAY")
      f:SetFont(STANDARD_TEXT_FONT, 10, "OUTLINE")        -- r54: a font before any SetText ("Font not set" broke every frame after the first)
      f:SetTextColor(1, 0.15, 0.15, 1)
      f:SetPoint("CENTER", par, "CENTER", 0, -1); f:SetText(t); f:Hide()
      if f.SetIgnoreParentAlpha then f:SetIgnoreParentAlpha(true) end
      return f
    end
    b.haOOR, b.haLOS = mk("OOR"), mk("LOS")
    S.HAE.wrap(b.haOOR, "range", b); S.HAE.wrap(b.haLOS, "range", b)   -- r55: the editor's part
  end
  local hh = b:GetHeight()
  if type(hh) ~= "number" or isSecret(hh) then hh = 36 end
  local size = max(8, min(12, floor(hh * 0.33)))
  if b.haLosSize ~= size then
    b.haLosSize = size
    b.haOOR:SetFont(STANDARD_TEXT_FONT, size, "OUTLINE"); b.haLOS:SetFont(STANDARD_TEXT_FONT, size, "OUTLINE")
  end
  return b.haOOR, b.haLOS
end
LOS.texts = texts
-- the strength the words should have: the block's own (out-of-combat fade), not the frame's range fade
local function blockAlpha(b)
  local pa = b.GetParent and b:GetParent()
  local a = pa and pa.GetEffectiveAlpha and pa:GetEffectiveAlpha()
  if type(a) ~= "number" or isSecret(a) then return 1 end
  return a
end
function LOS.has(u)
  local t = u and LOS.till[u]
  if not t then return false end
  if GetTime() < t then return true end
  LOS.till[u] = nil
  return false
end
-- the frame being clicked (a rank area counts as its frame), noted before the cast (PreClick) for the error
-- that may follow; only clicks that cast or target (a keybind heal on your target counts then)
local DOES = { spell = true, macro = true, target = true }
function LOS.clicked(b, button)
  local f = b and (b.haParent or b)
  local u = f and f.GetAttribute and f:GetAttribute("unit")
  if type(u) ~= "string" or isSecret(u) then return end
  if button and SecureButton_GetModifiedAttribute then
    local ok, typ = pcall(SecureButton_GetModifiedAttribute, b, "type", button)
    if ok and type(typ) == "string" and not isSecret(typ) and not DOES[typ] then return end
    if ok and typ == "macro" then
      -- the right-click menu goes through a hidden "/click" button (12.0.7 click gate): still a menu, not a cast
      local okm, mt = pcall(SecureButton_GetModifiedAttribute, b, "macrotext", button)
      local mp = f.haProxy and f.haProxy.togglemenu
      if okm and mp and mt == mp.haMacro then return end
    end
  end
  LOS.click = { u = u, t = GetTime() }
end
local MSGS = {}
local function isLOS(msg)
  if isSecret(msg) or type(msg) ~= "string" then return false end
  if not MSGS[1] then
    for _, k in ipairs({ "SPELL_FAILED_LINE_OF_SIGHT", "ERR_OUT_OF_LINE_OF_SIGHT", "ERR_SPELL_FAILED_LINE_OF_SIGHT" }) do
      local v = rawget(_G, k); if type(v) == "string" then MSGS[#MSGS + 1] = v end
    end
    MSGS[#MSGS + 1] = "Target not in line of sight"
  end
  for _, m in ipairs(MSGS) do if msg == m then return true end end
  return false
end
LOS.isLOS = isLOS
function LOS.error(msg)
  local c = LOS.click
  if isSecret(msg) then LOS.lastErr = "hidden" end
  if not c or GetTime() - c.t > 1.5 then return end
  if isLOS(msg) then LOS.till[c.u] = GetTime() + LOS.SECS; c.hit = true end
end
-- your cast started / went off right after a click that didn't fail: that person is in sight after all
-- (a click that just failed for sight can't be the cast that worked - that's another spell)
function LOS.cast(unit)
  local c = LOS.click
  if unit == "player" and c and not c.hit and GetTime() - c.t <= 1.5 then LOS.till[c.u] = nil end
end
function LOS.roster() wipe(LOS.till) end   -- unit tokens move to other people
-- fade + red text on one of our frames. inR / checked: UnitInRange's answers (may be hidden values)
function LOS.paint(b, u, inR, checked, hidden, off, l)
  l = l or L()
  local oor, los = texts(b)
  local dt = b.dispelText
  if hidden and not isSecret(checked) and checked == false then hidden, inR = false, true end   -- the game couldn't check: in range
  local pa = blockAlpha(b)
  local me = same(u, "player")
  local blocked = (not me) and (not off) and LOS.has(u)
  local fadeOn = l.rangeFade and not me
  local txtOn = l.rangeText ~= false and l.rangeFade and not me and not off
  if hidden then
    -- the game knows, we can't read it: let it set the strength itself
    if fadeOn then
      if blocked then b:SetAlpha(l.rangeAlpha)
      elseif b.SetAlphaFromBoolean then pcall(b.SetAlphaFromBoolean, b, inR, 1, l.rangeAlpha) else b:SetAlpha(1) end
    else b:SetAlpha(1) end
    if txtOn and oor.SetAlphaFromBoolean and los.SetAlphaFromBoolean then
      oor:Show(); pcall(oor.SetAlphaFromBoolean, oor, inR, 0, pa)                -- "OOR" only when out of range
      if blocked then los:Show(); pcall(los.SetAlphaFromBoolean, los, inR, pa, 0) else los:Hide() end
      -- the cure text shares the middle: only while neither word shows
      if dt then if blocked then dt:SetAlpha(0) elseif dt.SetAlphaFromBoolean then pcall(dt.SetAlphaFromBoolean, dt, inR, 1, 0) end end
    else
      oor:Hide(); los:SetShown(txtOn and blocked); los:SetAlpha(pa)
      if dt then dt:SetAlpha((txtOn and blocked) and 0 or 1) end
    end
    return
  end
  local out = (checked and not inR) and true or false       -- the game couldn't check: count it as in range
  if fadeOn then b:SetAlpha((out or blocked) and l.rangeAlpha or 1) else b:SetAlpha(1) end
  oor:SetAlpha(pa); los:SetAlpha(pa)
  local showO, showL = txtOn and out, txtOn and blocked and not out   -- out of range says it first
  oor:SetShown(showO); los:SetShown(showL)
  if dt then dt:SetAlpha((showO or showL) and 0 or 1) end   -- the cure text shares the middle
end
-- test mode: one frame shows each
function LOS.test(b, kind)
  local l = L()
  local oor, los = texts(b)
  local pa = blockAlpha(b)
  oor:SetAlpha(pa); los:SetAlpha(pa)
  local on = l.rangeFade and kind ~= nil
  if b.dispelText then b.dispelText:SetAlpha((on and l.rangeText ~= false) and 0 or 1) end
  b:SetAlpha(on and l.rangeAlpha or 1)
  oor:SetShown(on and l.rangeText ~= false and kind == "oor")
  los:SetShown(on and l.rangeText ~= false and kind == "los")
end
end

local paintBadges
local function paint(b)
  local RLx = S.HARL                                -- r57: drawn with this frame's steps (rank marks)
  if RLx.busyP ~= b then
    local prevB = RLx.busyP
    RLx.busyP = b
    local ok, err = pcall(RLx.run, b, paint, b)
    RLx.busyP = prevB
    if not ok then error(err, 0) end
    return
  end
  local u = b:GetAttribute("unit")
  if not u or not exists(u) then return end
  local l = L()
  b.haLetters = RAID.frame(b) and RAID.cfg().badges and true or nil   -- r66: before the health text is placed (it reads it)
  paintHealth(b, u)
  local r, g, bl = 0.3, 0.85, 0.4
  if l.classColor then r, g, bl = classRGB(u) end
  b.hp:SetStatusBarColor(r, g, bl)
  b.hp.bg:SetVertexColor(1, 1, 1, 1); b.hp.bg:SetColorTexture(r * 0.18, g * 0.18, bl * 0.18, 0.95)
  local nm = try(UnitName, u)
  local raidOn = RAID.frame(b)
  if raidOn then nm = RAID.name(nm) end
  if not pcall(b.name.SetText, b.name, nm or "") then b.name:SetText("") end
  pcall(RAID.paintRole, b, RAID.role(u), u)
  local dead, ghost, off = bool(try(UnitIsDead, u)), bool(try(UnitIsGhost, u)), S.HAOffline(u)   -- r66: a hidden answer isn't "Offline"
  local st = off and "Offline" or ghost and "Ghost" or dead and "Dead" or nil
  b.status:SetText(st or "")
  b.tgt:SetShown(same(u, "target"))
  pcall(paintDispel, b, u)
  -- range + line of sight (r53: also the red OOR / LOS text)
  do
    local inR, checked
    if not same(u, "player") then inR, checked = try(UnitInRange, u) end
    S.HALOS.paint(b, u, inR, checked, sec(inR, checked), st ~= nil, l)
  end
  -- rank marks + badges (raid frames: no marks; letter badges if picked)
  local key = primaryKey()
  layoutMarks(b, (not raidOn) and key or nil)
  local fight = combat()
  b.haLetters = raidOn and RAID.cfg().badges and true or nil
  if b.haLetters then
    b.badge:Hide(); b.badgeBg:Hide()
    paintBadges(b, u, key, not st)
    return
  end
  b.badge:SetShown(l.badge and not fight and not st and b.haBadgeText ~= nil)
  b.badgeBg:SetShown(b.badge:IsShown())
  if b.badge:IsShown() then pcall(S.HARD.fit, b.badgeBg) end
  if l.badge and not fight then
    local t = b.haBadgeText or ""
    if t:sub(1, 1) ~= "R" then t = "|cff66ddff" .. t .. "|r" else t = "|cffffd100" .. t .. "|r" end
    b.badge:SetText(t)
  end
  paintBadges(b, u, key, fight and not st)
end
paintBadges = function(b, u, key, show)
  local l = L()
  if not combat() then
    detectScale()
    if key and (l.combatBadge or RAID.cfg().badges) and curveState.ok == nil then buildCurves(key) end   -- builds + checks the curves before the fight
  end
  local letters = b.haLetters
  local list = ((l.combatBadge or letters) and key and show) and buildCurves(key) or nil
  for i = 1, max(#b.cbadges, list and #list or 0) do
    local cv = list and list[i]
    local fs = b.cbadges[i]
    if cv and curveState.ok ~= false then
      if not fs then
        fs = UI:Text(b.over, "", "small", "RIGHT"); fs:SetPoint("BOTTOMRIGHT", -6, 5)
        local font, size = fs:GetFont(); if font then fs:SetFont(font, size, "OUTLINE") end
        b.cbadges[i] = fs
      end
      local combo, castR = comboFor(key, cv.r)
      if letters then
        -- raid letter badge: just which click (S / C / L) - the rank is in the click
        fs:SetText("|cffffffff" .. (RAID.short(combo) or ("R" .. cv.r)) .. "|r")
      elseif combo then
        -- what to press for this health: the click and the rank it casts
        fs:SetText("|cffffffff" .. combo .. "|r |cffffd100R" .. castR .. "|r")
      else
        fs:SetText("|cffffd100R" .. cv.r .. "|r")
      end
      local v = try(UnitHealthPercent, u, false, cv.curve)
      if v == nil or not pcall(fs.SetAlpha, fs, v) then curveState.ok = false; fs:Hide() else fs:Show() end
    elseif fs then fs:Hide() end
  end
end

-- unit token -> frame, for instant health updates between ticks
local byUnit = {}
local function mapUnits()
  for k in pairs(byUnit) do byUnit[k] = nil end
  for _, b in ipairs(kids) do
    if b:IsVisible() then local u = b:GetAttribute("unit"); if u then byUnit[u] = b end end
  end
end
local function collectKids()
  if not header then return end
  for i = 1, 40 do
    local b = header:GetAttribute("child" .. i) or _G[header:GetName() .. "UnitButton" .. i]
    if b and not b.haIndex then
      b.haIndex = i
      local ok, err = pcall(styleKid, b)
      if not ok and S.report then S.report(err) end
      makeProbe(b, i)
      RAID.wrap(b)                          -- raid hover keys / magnifier (no-op until the secure frame exists)
      kids[#kids + 1] = b
    end
  end
end

---------------------------------------------------------------------------
-- r51: raid groups as their own blocks + layout mode (user: "Always sort tanks to top of group list
-- and healers to bottom / Update moving it around to layout mode like everarrow has / in layout mode
-- allow choice of 5/10/20/40 man group configurations / Allow moving of groups around individually
-- and grouping them to move together with a multi select system / Add setting to display group
-- name/number / Allow setting custom nickname to groups in raids / Hide when not in combat option").
--   * In a raid each group 1-8 is its own secure group header (own block, own spot) - unless the
--     sort is "whole raid", then the one big header shows everyone in one role-sorted list.
--   * Sort: tanks first, healers last (the header's own ASSIGNEDROLE grouping - no addon code in combat).
--   * One saved layout per group size: 5 (party), 10, 20 and 40 - picked by how many are in the group.
--   * Which block shows is a state driver ("[group:raid]"), so joining a raid in combat still works;
--     "Hide out of combat" adds "[nocombat] hide". Spots only move out of combat (the game's rule).
--   * Layout mode: a mover per block (teal like EverArrow's), grid + snap, Ctrl/Shift-click to pick
--     several and drag them together. Real frames step aside while it's open; it closes in combat.
---------------------------------------------------------------------------
do
local G = { heads = {}, anchors = {}, kidsOf = {} }
S.HAG = G
local NONE = {}
local ORDER = "TANK,DAMAGER,NONE,HEALER"
local SIZES = { "5", "10", "20", "40" }
G.SIZES, G.ORDER = SIZES, ORDER
local function inRaid() return (IsInRaid and IsInRaid()) and true or false end
function G.sizeKey()
  if not inRaid() then return "5" end
  local n = tonumber(GetNumGroupMembers and GetNumGroupMembers()) or 0
  if n <= 10 then return "10" elseif n <= 20 then return "20" end
  return "40"
end
function G.groupsFor(k) return (k == "10" and 2) or (k == "20" and 4) or (k == "40" and 8) or 0 end
function G.sortMode() local v = L().sortScope; return (v == "raid" or v == "off") and v or "group" end
function G.split() return G.sortMode() ~= "raid" end          -- raid groups as their own blocks
local function lays() local l = L(); if type(l.layouts) ~= "table" then l.layouts = {} end return l.layouts end
local function nicks() local l = L(); if type(l.groupNick) ~= "table" then l.groupNick = {} end return l.groupNick end
G.nicks = nicks
function G.nick(g)
  local n = nicks()[g]
  return (type(n) == "string" and n ~= "") and n or ("Group " .. g)
end
-- first `n` letters (not bytes: an accented letter is 2 bytes)
local function letters(t, n)
  local out, c = {}, 0
  for ch in t:gmatch("[\1-\127\192-\253][\128-\191]*") do
    c = c + 1
    if c > n then break end
    out[c] = ch
  end
  return table.concat(out)
end
function G.setNick(g, text)
  text = type(text) == "string" and text:gsub("^%s+", ""):gsub("%s+$", "") or ""
  text = letters(text, 24):gsub("%s+$", "")
  nicks()[g] = (text ~= "") and text or nil
end
-- frame size / shape of a size's layout (10/20/40 look like a raid, 5 like a party)
local function dimsFor(k)
  local r, l = RAID.cfg(), L()
  if r.when == "always" or (r.when ~= "never" and k ~= "5") then return r.w, r.h, r.perCol, r.spacing, "cols" end
  return l.w, l.h, l.perCol, l.spacing, l.orient
end
-- r66: frame size / shape of the raid group blocks right now (in a party: the 10 layout's, where they wait)
function G.dims() local k = G.sizeKey(); return dimsFor(k == "5" and "10" or k) end
local function blockWH(k, n)
  local fw, fh, per, sp, orient = dimsFor(k)
  local room = select(2, dispelRoom(nil, fh))
  per = max(1, per or 5)
  local a, b = min(n, per), ceil(n / per)
  if orient == "rows" then return a * (fw + sp + room) - sp, b * fh + (b - 1) * sp end
  return b * (fw + room) + (b - 1) * sp, a * fh + (a - 1) * sp
end
G.blockWH = blockWH
-- the old single spot (Frames tab drag, before r51) - read through a hidden frame placed the same way
local probe
local function atAbs()
  local s = L().scale or 1
  if not probe then
    probe = CreateFrame("Frame", nil, UIParent); probe:SetSize(20, 20); probe:SetAlpha(0)
    if probe.EnableMouse then probe:EnableMouse(false) end
  end
  probe:SetScale(s); probe:ClearAllPoints()
  local at = L().at
  if type(at) == "table" and at[1] then probe:SetPoint(at[1], UIParent, at[2] or at[1], at[3] or 0, at[4] or 0)
  else probe:SetPoint("LEFT", UIParent, "LEFT", 260, 80) end
  local x, y = probe:GetLeft(), probe:GetTop()
  if type(x) ~= "number" or type(y) ~= "number" then return 300, 600 end
  return x * s, y * s
end
local function stored(k, id)
  local t = lays()[k]; local p = type(t) == "table" and t[id]
  if type(p) == "table" and tonumber(p[1]) and tonumber(p[2]) then return p[1], p[2] end
end
-- top-left corner of a block in UIParent units (from the screen's bottom left)
function G.spot(k, id)
  local x, y = stored(k, id)
  if x then return x, y, true end
  local mx, my = stored(k, "main")
  if not mx then mx, my = stored("5", "main") end      -- the raid starts where you put the party block
  if not mx then mx, my = atAbs() end
  if id == "main" then return mx, my, false end
  local g = tonumber(tostring(id):match("^g(%d)$")) or 1
  local s = L().scale or 1
  local w, h = blockWH(k, 5)
  local _, _, _, sp, orient = dimsFor(k)
  local gap = max(6, (sp or 2) * 2)
  if orient == "rows" then return mx, my - (g - 1) * (h + gap + (L().groupLabels and 14 or 0)) * s, false end
  return mx + (g - 1) * (w + gap) * s, my, false
end
function G.store(k, id, x, y)
  local t = lays()
  t[k] = type(t[k]) == "table" and t[k] or {}
  t[k][id] = { floor(x + 0.5), floor(y + 0.5) }
end
local function place(f, k, id)
  local x, y = G.spot(k, id)
  local s = L().scale or 1
  f:SetScale(s); f:ClearAllPoints()
  f:SetPoint("TOPLEFT", UIParent, "BOTTOMLEFT", x / s, y / s)
end
local INIT = [[
    local h = self:GetParent()
    self:SetWidth(h:GetAttribute("haW") or 92)
    self:SetHeight(h:GetAttribute("haH") or 40)
  ]]
G.INIT = INIT
function G.collect()
  for g = 1, 8 do
    local h = G.heads[g]
    if h then
      G.kidsOf[g] = G.kidsOf[g] or {}
      for i = 1, 5 do
        local b = h:GetAttribute("child" .. i) or _G[h:GetName() .. "UnitButton" .. i]
        if b and not b.haIndex then
          b.haIndex = 42 + (g - 1) * 5 + i            -- 43..82 (1-40 main, 41 test frame, 42 magnifier)
          local ok, err = pcall(styleKid, b)
          if not ok and S.report then S.report(err) end
          makeProbe(b, b.haIndex)
          RAID.wrap(b)
          kids[#kids + 1] = b
          G.kidsOf[g][i] = b
        end
      end
    end
  end
end
function G.build()
  if G.heads[1] or not anchor or combat() then return end
  local l = L()
  for g = 1, 8 do
    local a = CreateFrame("Frame", "CC_HealAssistGA" .. g, UIParent)
    a:SetSize(20, 20); a:SetClampedToScreen(true)
    a:SetPoint("TOPLEFT", anchor, "TOPLEFT", 0, 0)
    local h = CreateFrame("Frame", "CC_HealAssistG" .. g, a, "SecureGroupHeaderTemplate")
    h:SetPoint("TOPLEFT", a, "TOPLEFT", 0, 0)
    h:SetAttribute("template", "SecureUnitButtonTemplate")
    h:SetAttribute("initialConfigFunction", INIT)
    h:SetAttribute("showRaid", true)
    h:SetAttribute("showParty", false); h:SetAttribute("showPlayer", false); h:SetAttribute("showSolo", false)
    h:SetAttribute("groupFilter", tostring(g))
    h:SetAttribute("haW", l.w); h:SetAttribute("haH", l.h)
    h:SetAttribute("unitsPerColumn", 5); h:SetAttribute("maxColumns", 1)
    h:SetAttribute("startingIndex", -4)             -- make the 5 buttons now, never in combat
    h:Show()
    h:SetAttribute("startingIndex", 1)
    h:Hide()
    a.lbl = UI:Text(a, "", "small", "LEFT"); a.lbl:SetPoint("BOTTOMLEFT", a, "TOPLEFT", 1, 2); a.lbl:Hide()
    G.anchors[g], G.heads[g] = a, h
  end
  G.collect()
end
-- show / hide by state driver: the game flips it at once (also in combat) when you join or leave a raid
local function drive(f, cond)
  if f.haVis == cond then return end
  if RegisterStateDriver then
    if UnregisterStateDriver then UnregisterStateDriver(f, "visibility") end
    RegisterStateDriver(f, "visibility", cond)
  elseif cond == "hide" then f:Hide() else f:Show() end
  f.haVis = cond
end
G.drive = drive
function G.vis()
  if not header or combat() then return end
  local l = L()
  local base = l.on and not test.on and classMode() ~= "off" and not G.editing
  local pre = (l.combatVis == "hide") and "[nocombat] hide; " or ""
  local split = G.split()
  drive(header, base and (pre .. (split and "[group:raid] hide; show" or "show")) or "hide")
  for g = 1, 8 do
    local h = G.heads[g]
    if h then drive(h, (base and split) and (pre .. "[group:raid] show; hide") or "hide") end
  end
  local me = S.HealAssistSelfBtn
  if me then drive(me, (l.on and l.selfTest and not G.editing) and (pre .. "show") or "hide") end
end
function G.fade(fighting)
  local l = L()
  if fighting == nil then fighting = G.fighting or combat() end
  local a = (l.combatVis == "fade" and not fighting and not test.on and not G.editing) and max(0.05, min(1, tonumber(l.fadeAlpha) or 0.35)) or 1
  if anchor then anchor:SetAlpha(a) end
  for g = 1, 8 do if G.anchors[g] then G.anchors[g]:SetAlpha(a) end end
end
-- sort attributes: changed on a hidden header (the header re-sorts when it shows again)
local function setSort(h, main)
  local role = G.sortMode() ~= "off" and not G.roleBroken
  local sig = role and "role" or "plain"
  if h.haSortSig == sig then return end
  if UnregisterStateDriver then UnregisterStateDriver(h, "visibility") end
  h.haVis = nil
  h:Hide()
  if role then h:SetAttribute("groupBy", "ASSIGNEDROLE"); h:SetAttribute("groupingOrder", ORDER)
  elseif main then h:SetAttribute("groupBy", "GROUP"); h:SetAttribute("groupingOrder", "1,2,3,4,5,6,7,8")
  else h:SetAttribute("groupBy", nil); h:SetAttribute("groupingOrder", nil) end
  h:SetAttribute("sortMethod", "INDEX")
  h.haSortSig = sig
end
-- out of combat only (from applyLayout): spots, shapes, sorting, visibility, fade
function G.apply()
  if not anchor or combat() then return end
  if not G.heads[1] then
    local ok, err = pcall(G.build)
    if not ok then if S.report then S.report(err) end end
  end
  local l = L()
  local k = G.sizeKey()
  G.lastKey = k
  local s = l.scale or 1
  if stored(k, "main") or stored("5", "main") then place(anchor, k, "main")
  else
    anchor:SetScale(s); anchor:ClearAllPoints()
    local at = l.at
    if type(at) == "table" and at[1] then anchor:SetPoint(at[1], UIParent, at[2] or at[1], at[3] or 0, at[4] or 0)
    else anchor:SetPoint("LEFT", UIParent, "LEFT", 260, 80) end
  end
  setSort(header, true)
  -- r66: the group blocks are sized like the layout they wait at (the 10 one in a party), not the party look
  local fw, fh, per, sp, orient = G.dims()
  local room = select(2, dispelRoom(nil, fh))
  per = max(1, per or 5)
  for g = 1, 8 do
    local a, h = G.anchors[g], G.heads[g]
    if a and h then
      -- in a party the group blocks wait at the 10 layout's spots: joining a raid in combat shows them there
      place(a, k == "5" and "10" or k, "g" .. g)
      setSort(h, false)
      -- r66: through setAttr (compare first): every write to a shown header re-sorts it, changed or not
      setAttr(h, "haW", fw); setAttr(h, "haH", fh)
      if orient == "rows" then
        setAttr(h, "point", "LEFT"); setAttr(h, "xOffset", sp + room); setAttr(h, "yOffset", 0)
        setAttr(h, "columnAnchorPoint", "TOP"); setAttr(h, "columnSpacing", sp)
      else
        setAttr(h, "point", "TOP"); setAttr(h, "xOffset", 0); setAttr(h, "yOffset", -sp)
        setAttr(h, "columnAnchorPoint", "LEFT"); setAttr(h, "columnSpacing", sp + room)
      end
      setAttr(h, "unitsPerColumn", per)
      setAttr(h, "maxColumns", ceil(5 / per))
    end
  end
  G.vis()
  G.fade()
  G.roleCheck()
end
-- Forever can keep roles secret from addons: if the game's role sort then can't lay the frames out,
-- go back to plain group order (once, with a note) rather than show nothing
function G.roleCheck()
  if G.roleBroken or G.sortMode() == "off" or combat() then return end
  local n = tonumber(GetNumGroupMembers and GetNumGroupMembers()) or 0
  if n < 1 then return end
  local hs = { header }
  for g = 1, 8 do hs[#hs + 1] = G.heads[g] end
  local any, filled = false, false
  for _, h in ipairs(hs) do
    if h and h:IsVisible() then
      any = true
      local c = h:GetAttribute("child1")
      if c and c:GetAttribute("unit") then filled = true break end
    end
  end
  if any and not filled then
    G.roleBroken = true
    S:Print("HealAssist: the game didn't lay out the frames sorted by role here - showing them in group order instead.")
    if S.HealAssistLayout then S.HealAssistLayout() end
  end
end
-- r51 Hide out of combat: at the pull (the last moment before the lock) the blocks are shown by hand,
-- so the game fills in who is in them and the clicks / cure buttons below get real people
function G.preCombat()
  local l = L()
  if l.combatVis ~= "hide" or not header or not l.on or test.on or classMode() == "off" or G.editing then return end
  local split = G.split() and inRaid()
  if not split then header:Show() end
  for g = 1, 8 do local h = G.heads[g]; if h then h:SetShown(split) end end
  G.roleCheck()                        -- hidden till now, so the role sort is first seen here (still before the lock)
end
-- joined / left a raid or it grew past 10 / 20: that size's layout (after combat if needed)
function G.roster()
  if not anchor then return end
  if G.sizeKey() ~= G.lastKey and S.HealAssistLayout then S.HealAssistLayout() end
end
function G.anyVisible()
  for g = 1, 8 do local h = G.heads[g]; if h and h:IsVisible() then return true end end
  return false
end
-- group names above each block (display only, so also in combat)
function G.labels()
  local on = L().groupLabels and inRaid()
  for g = 1, 8 do
    local a, h = G.anchors[g], G.heads[g]
    if a and a.lbl then
      local show = false
      if on and h:IsVisible() then
        for _, b in ipairs(G.kidsOf[g] or NONE) do if b:IsVisible() and b:GetAttribute("unit") then show = true break end end
      end
      if show then
        local t = G.nick(g)
        if a.lbl.haText ~= t then a.lbl:SetText(t); a.lbl.haText = t end
      end
      if a.lbl:IsShown() ~= show then a.lbl:SetShown(show) end
    end
  end
end

-- layout mode ---------------------------------------------------------------
local LM = { movers = {}, sel = {}, shown = {} }
G.LM = LM
local function gridSize() return max(8, min(64, tonumber(L().lgridSize) or 16)) end
local function moverIds(k)
  if k == "5" or not G.split() then return { "main" } end
  local t = {}
  for g = 1, 8 do t[#t + 1] = "g" .. g end      -- all 8: a 10 can still have someone in group 3
  return t
end
G.moverIds = moverIds
local function extra(k, id)
  local g = tonumber(tostring(id):match("^g(%d)$"))
  return g ~= nil and g > G.groupsFor(k)
end
local function moverLabel(k, id)
  if id == "main" then return (k == "5") and "Party" or "Raid (one sorted list)" end
  local t = G.nick(tonumber(id:sub(2)) or 1)
  if extra(k, id) then return "|cff888888" .. t .. " (spare in a " .. k .. ")|r" end
  return "|cff4fd1c5" .. t .. "|r"
end
local function paintMovers()
  for _, m in ipairs(LM.shown) do
    local on, ex = LM.sel[m.id], extra(LM.k, m.id)
    if on then m.fill:SetColorTexture(1, 0.82, 0, 0.18)
    elseif ex then m.fill:SetColorTexture(0.5, 0.5, 0.5, 0.05)
    else m.fill:SetColorTexture(0.31, 0.82, 0.77, 0.08) end
    for _, e in ipairs(m.edges) do
      if on then e:SetColorTexture(1, 0.82, 0, 1)
      elseif ex then e:SetColorTexture(0.5, 0.5, 0.5, 0.6)
      else e:SetColorTexture(0.31, 0.82, 0.77, 0.9) end
    end
  end
end
LM.paint = paintMovers
local function slots(m, k, n)
  local fw, fh, per, sp, orient = dimsFor(k)
  local room = select(2, dispelRoom(nil, fh))
  per = max(1, per or 5)
  for i = 1, max(n, #m.slots) do
    local t = m.slots[i]
    if i <= n then
      if not t then t = m:CreateTexture(nil, "BORDER"); m.slots[i] = t end
      local q = i - 1
      local col, row = floor(q / per), q % per
      local x, y
      if orient == "rows" then x, y = row * (fw + sp + room), -col * (fh + sp)
      else x, y = col * (fw + room + sp), -row * (fh + sp) end
      t:ClearAllPoints(); t:SetPoint("TOPLEFT", m, "TOPLEFT", x + 1, y - 1); t:SetSize(max(1, fw - 2), max(1, fh - 2))
      t:SetColorTexture(0.6, 0.6, 0.6, 0.18); t:Show()
    elseif t then t:Hide() end
  end
end
local function dropMovers(m)
  local s = LM.root:GetScale() or 1
  local x, y = m:GetLeft(), m:GetTop()
  if type(x) ~= "number" or type(y) ~= "number" then return end
  local ax, ay = x * s, y * s
  if L().lsnap ~= false then local gs = gridSize(); ax, ay = floor(ax / gs + 0.5) * gs, floor(ay / gs + 0.5) * gs end
  local dx, dy = ax - x * s, ay - y * s
  local moves = {}                                -- read every spot first: the others hang on this one
  for _, o in ipairs(LM.shown) do
    if o == m or LM.sel[o.id] then
      local ox, oy = o:GetLeft(), o:GetTop()
      if type(ox) == "number" and type(oy) == "number" then moves[#moves + 1] = { o, ox * s + dx, oy * s + dy } end
    end
  end
  for _, mv in ipairs(moves) do
    local o, nx, ny = mv[1], mv[2], mv[3]
    G.store(LM.k, o.id, nx, ny)
    o:ClearAllPoints(); o:SetPoint("TOPLEFT", UIParent, "BOTTOMLEFT", nx / s, ny / s)
  end
end
LM.drop = dropMovers
local function modDown() return (IsControlKeyDown and IsControlKeyDown()) or (IsShiftKeyDown and IsShiftKeyDown()) end
local function mover(i)
  local m = LM.movers[i]
  if m then return m end
  m = CreateFrame("Button", "CC_HealAssistMover" .. i, LM.root)
  m:SetMovable(true); m:SetClampedToScreen(true); m:EnableMouse(true)
  if m.SetDontSavePosition then m:SetDontSavePosition(true) end
  m:RegisterForClicks("LeftButtonUp"); m:RegisterForDrag("LeftButton")
  m.fill = m:CreateTexture(nil, "BACKGROUND"); m.fill:SetAllPoints()
  m.edges = {}
  for e = 1, 4 do m.edges[e] = m:CreateTexture(nil, "BORDER") end
  local E = m.edges
  E[1]:SetPoint("TOPLEFT"); E[1]:SetPoint("TOPRIGHT"); E[1]:SetHeight(1)
  E[2]:SetPoint("BOTTOMLEFT"); E[2]:SetPoint("BOTTOMRIGHT"); E[2]:SetHeight(1)
  E[3]:SetPoint("TOPLEFT"); E[3]:SetPoint("BOTTOMLEFT"); E[3]:SetWidth(1)
  E[4]:SetPoint("TOPRIGHT"); E[4]:SetPoint("BOTTOMRIGHT"); E[4]:SetWidth(1)
  m.slots = {}
  S.HARD.clip(m.fill, m)                                    -- r55: round corners
  for _, e in ipairs(m.edges) do S.HARD.clip(e, m) end
  m.label = UI:Text(m, "", "small", "LEFT"); m.label:SetPoint("BOTTOMLEFT", m, "TOPLEFT", 1, 2)
  m:SetScript("OnClick", function(self)
    if self.haDropAt and (GetTime() - self.haDropAt) < 0.3 then self.haDropAt = nil return end   -- the click that ends a drag
    if modDown() then LM.sel[self.id] = (not LM.sel[self.id]) or nil
    else wipe(LM.sel); LM.sel[self.id] = true end
    paintMovers()
  end)
  m:SetScript("OnDragStart", function(self)
    if combat() then return end
    if not LM.sel[self.id] then
      if not modDown() then wipe(LM.sel) end
      LM.sel[self.id] = true
    end
    paintMovers()
    local x0, y0 = self:GetLeft(), self:GetTop()
    for _, o in ipairs(LM.shown) do                -- the rest of the pick follows this one
      if o ~= self and LM.sel[o.id] then
        local ox, oy = o:GetLeft(), o:GetTop()
        if type(x0) == "number" and type(ox) == "number" then
          o:ClearAllPoints(); o:SetPoint("TOPLEFT", self, "TOPLEFT", ox - x0, oy - y0)
        end
      end
    end
    self.haMoving = true
    self:StartMoving()
  end)
  m:SetScript("OnDragStop", function(self)
    if not self.haMoving then return end
    self.haMoving = nil
    self:StopMovingOrSizing()
    self.haDropAt = GetTime()
    dropMovers(self)
  end)
  LM.movers[i] = m
  return m
end
local function drawGrid()
  local on = LM.on and L().lgrid ~= false
  if not LM.gridF then
    if not on then return end
    local gf = CreateFrame("Frame", "CC_HealAssistLayoutGrid", UIParent)
    gf:SetAllPoints(UIParent); gf:SetFrameStrata("BACKGROUND")
    if gf.EnableMouse then gf:EnableMouse(false) end
    gf.lines = {}
    LM.gridF = gf
  end
  local gf = LM.gridF
  for _, t in ipairs(gf.lines) do t:Hide() end
  if not on then gf:Hide() return end
  gf:Show()
  local W2, H2 = tonumber(UIParent:GetWidth()) or 1920, tonumber(UIParent:GetHeight()) or 1080
  local gs, n = gridSize(), 0
  local function line(vert, at, strong)
    n = n + 1
    local t = gf.lines[n]
    if not t then t = gf:CreateTexture(nil, "BACKGROUND"); gf.lines[n] = t end
    t:ClearAllPoints()
    if strong then t:SetColorTexture(0.31, 0.82, 0.77, 0.5) else t:SetColorTexture(1, 1, 1, 0.1) end
    if vert then t:SetPoint("BOTTOMLEFT", gf, "BOTTOMLEFT", at, 0); t:SetSize(strong and 2 or 1, H2)
    else t:SetPoint("BOTTOMLEFT", gf, "BOTTOMLEFT", 0, at); t:SetSize(W2, strong and 2 or 1) end
    t:Show()
  end
  for x = gs, W2, gs do line(true, x) end
  for y = gs, H2, gs do line(false, y) end
  line(true, floor(W2 / 2), true); line(false, floor(H2 / 2), true)
end
LM.drawGrid = drawGrid
local panelRefresh
function LM.refresh()
  if not LM.on or not LM.root then return end
  local k = LM.k or G.sizeKey()
  LM.k = k
  local ids = moverIds(k)
  local s = L().scale or 1
  LM.root:SetScale(s)
  wipe(LM.shown)
  local keep = {}
  for i, id in ipairs(ids) do
    local m = mover(i)
    m.id = id
    local n = (id == "main") and ((k == "5") and 5 or (tonumber(k) or 5)) or 5
    local w, h = blockWH(k, n)
    m:SetSize(w, h)
    local x, y = G.spot(k, id)
    m:ClearAllPoints(); m:SetPoint("TOPLEFT", UIParent, "BOTTOMLEFT", x / s, y / s)
    m.label:SetText(moverLabel(k, id))
    slots(m, k, n)
    m:Show()
    LM.shown[#LM.shown + 1] = m
    keep[id] = true
  end
  for i = #ids + 1, #LM.movers do LM.movers[i]:Hide() end
  for id in pairs(LM.sel) do if not keep[id] then LM.sel[id] = nil end end
  paintMovers()
  drawGrid()
  if panelRefresh then panelRefresh() end
end
local function panel()
  if LM.box then return LM.box end
  local f = CreateFrame("Frame", "CC_HealAssistLayoutBox", UIParent, BACKDROP_T)
  f:SetSize(320, 272); f:SetPoint("TOP", UIParent, "TOP", 0, -110)
  f:SetFrameStrata("DIALOG"); f:SetClampedToScreen(true)
  f:SetMovable(true); f:EnableMouse(true); f:RegisterForDrag("LeftButton")
  f:SetScript("OnDragStart", function(self) self:StartMoving() end)
  f:SetScript("OnDragStop", function(self) self:StopMovingOrSizing() end)
  if UI.Popup then UI:Popup(f)                      -- r62: Questicus' look
  elseif f.SetBackdrop then
    f:SetBackdrop({ bgFile = WHITE, edgeFile = WHITE, edgeSize = 1 })
    f:SetBackdropColor(0.05, 0.05, 0.06, 0.95); f:SetBackdropBorderColor(0.31, 0.82, 0.77, 1)
  end
  local title = UI:Text(f, S.HALook and S.HALook.In("gold", "HealAssist layout") or "|cff4fd1c5HealAssist layout|r", "normal"); title:SetPoint("TOP", 0, -10)
  f.which = UI:Text(f, "", "small"); f.which:SetPoint("TOPLEFT", 14, -32); f.which:SetWidth(292); f.which:SetJustifyH("LEFT")
  if f.which.SetWordWrap then f.which:SetWordWrap(false) end
  f.sizes = {}
  for i, k in ipairs(SIZES) do
    local b = UI:Button(f, k == "5" and "5 (party)" or k, 68, 22, function()
      LM.k = k; wipe(LM.sel); LM.refresh()
    end, (k == "5") and "The layout for a party (and when you're on your own)." or ("The layout for a raid of up to " .. k .. " people."))
    b:SetPoint("TOPLEFT", 14 + (i - 1) * 74, -54)
    f.sizes[k] = b
  end
  f.grid = UI:Check(f, "Show grid", L().lgrid ~= false, function(v) L().lgrid = v; drawGrid() end)
  f.grid:SetPoint("TOPLEFT", 14, -86)
  f.snap = UI:Check(f, "Snap to grid", L().lsnap ~= false, function(v) L().lsnap = v end, "On: a block lands on the nearest grid line when you let go.")
  f.snap:SetPoint("TOPLEFT", 160, -86)
  f.gs = UI:Slider(f, 290, "Grid size", 8, 64, 4, gridSize(), function(v) L().lgridSize = v; drawGrid() end)
  f.gs:SetPoint("TOPLEFT", 14, -116)
  local hint = UI:Text(f, "|cffaaaaaaDrag a block to move it. Ctrl or Shift + click picks several (gold) - drag one of them and the rest come along. Each size keeps its own layout.|r", "small")
  hint:SetPoint("TOPLEFT", 14, -150); hint:SetWidth(292); hint:SetJustifyH("LEFT")
  f.note = UI:Text(f, "", "small"); f.note:SetPoint("TOPLEFT", 14, -192); f.note:SetWidth(292); f.note:SetJustifyH("LEFT")
  local all = UI:Button(f, "Select all", 90, 22, function() for _, m in ipairs(LM.shown) do LM.sel[m.id] = true end paintMovers() end)
  all:SetPoint("BOTTOMLEFT", 12, 12)
  local reset = UI:Button(f, "Reset size", 90, 22, function()
    local t = lays(); t[LM.k] = nil; LM.refresh()
  end, "Puts this size's blocks back in their starting spots (next to each other).")
  reset:SetPoint("LEFT", all, "RIGHT", 8, 0)
  local done = UI:PrimaryButton(f, "Done", 90, 22, function() G.layout(false) end)
  done:SetPoint("BOTTOMRIGHT", -12, 12)
  f:SetScript("OnHide", function() if LM.on then G.layout(false) end end)   -- Escape closes it too
  if UISpecialFrames then table.insert(UISpecialFrames, "CC_HealAssistLayoutBox") end
  LM.box = f
  return f
end
panelRefresh = function()
  local f = LM.box
  if not f then return end
  local k, now = LM.k, G.sizeKey()
  local name = (k == "5") and "party (5)" or (k .. "-person raid")
  f.which:SetText("Editing the |cffffd100" .. name .. "|r layout" .. (k == now and " |cff55ff55(your group now)|r" or ""))
  f.note:SetText((k ~= "5" and not G.split()) and "|cffffd100Sort is \"Same, whole raid in one list\", so the raid is one block. Pick \"Tanks top, healers bottom\" or \"Off\" (Frames tab) to move groups one by one.|r" or "")
  for kk, b in pairs(f.sizes) do
    local t = (kk == "5") and "5 (party)" or kk
    if b.SetKind then b:SetKind(kk == k and "sel" or nil); b:SetText(t)      -- r62: the picked one as Questicus shows it
    else b:SetText(kk == k and ("|cffffd100> " .. t .. " <|r") or t) end
  end
end
function G.layout(on)
  if on == nil then on = not LM.on end
  on = on and true or false
  if on and combat() then S:Print("HealAssist: layout mode works out of combat only.") return end
  if on == LM.on then return end
  if on and not anchor and S.HealAssistBuildFrames then S.HealAssistBuildFrames() end
  if not anchor then return end
  if on and test.on and S.HealAssistTest then S.HealAssistTest(false) end
  LM.on = on
  G.editing = on
  if on then
    if not LM.root then
      LM.root = CreateFrame("Frame", "CC_HealAssistLayoutRoot", UIParent)
      LM.root:SetAllPoints(UIParent); LM.root:SetFrameStrata("HIGH")
    end
    LM.k = G.sizeKey(); wipe(LM.sel)
    LM.root:Show()
    panel():Show()
    LM.refresh()
    S:Print("HealAssist layout mode: drag the blocks, then Done (or Escape).")
  else
    for _, m in ipairs(LM.shown) do      -- let go of a block still being dragged (and keep where it is)
      if m.haMoving then m.haMoving = nil; m:StopMovingOrSizing(); pcall(dropMovers, m) end
    end
    if LM.root then LM.root:Hide() end
    if LM.box and LM.box:IsShown() then LM.box:Hide() end
    drawGrid()
  end
  if S.HealAssistLayout then S.HealAssistLayout() end
  if S.RefreshHealAssist then S:RefreshHealAssist() end
end
end


local function applyLayout()
  if not header then return end
  if combat() then pending = true return end
  pending = false
  local l = L()
  RAID.lastOn = RAID.on()
  RAID.applied = RAID.lastOn
  local fw, fh, perCol, spacing, orient = RAID.dims()      -- raid mode: smaller frames in group columns
  local gw, gh = S.HAG.dims()                              -- r66: raid group blocks (also while in a party)
  anchor:SetScale(l.scale or 1)
  for _, b in ipairs(kids) do
    if b == S.HealAssistSelfBtn then b:SetSize(l.w, l.h)
    elseif b.haIndex and b.haIndex >= 43 and b.haIndex <= 82 then b:SetSize(gw, gh)
    else b:SetSize(fw, fh) end
    b.haMarkSig = nil; b.haZonePre = nil
    RAID.wrap(b)
  end
  -- r66: through setAttr (compare first): each write to the shown header re-sorted it, changed or not
  setAttr(header, "haW", fw); setAttr(header, "haH", fh)
  if orient == "rows" then
    setAttr(header, "point", "LEFT"); setAttr(header, "xOffset", spacing + select(2, dispelRoom(nil, fh))); setAttr(header, "yOffset", 0)
    setAttr(header, "columnAnchorPoint", "TOP")
  else
    setAttr(header, "point", "TOP"); setAttr(header, "xOffset", 0); setAttr(header, "yOffset", -spacing)
    setAttr(header, "columnAnchorPoint", "LEFT")
  end
  setAttr(header, "columnSpacing", spacing + (orient == "rows" and 0 or select(2, dispelRoom(nil, fh))))
  if S.HealAssistSelfBtn then
    local room = select(2, dispelRoom(nil, l.h))      -- (the self frame has the party look)
    S.HealAssistSelfBtn:ClearAllPoints()
    S.HealAssistSelfBtn:SetPoint("TOPRIGHT", anchor, "TOPLEFT", -10 - room - ((l.dispel == "left") and room or 0), 0)
  end
  setAttr(header, "unitsPerColumn", perCol)
  setAttr(header, "maxColumns", ceil(40 / max(1, perCol)))
  RAID.layoutMag()
  setAttr(header, "showSolo", l.solo and true or false)
  S.HAG.apply()                      -- r51: spot per group size, raid group blocks, sorting, show / hide / fade
  if test.on then placeTest() end
  for _, b in ipairs(kids) do updateClicks(b) end
  if S.HAG.LM.on then S.HAG.LM.refresh() end   -- sizes / scale / sort changed while layout mode is open
  -- r55: frame sizes changed: corners again. r65: only when a size, the scale or the roundness really changed
  -- (every texture of every frame: it made druids' form changes lag, they re-ran this each time)
  local rsig = table.concat({ fw, fh, l.w, l.h, l.scale or 1, tostring(RAID.lastOn), select(2, dispelRoom(nil, fh)), gw, gh, tostring(S.HARD.value and S.HARD.value()), tostring(test.on and test.size) }, "|")
  if rsig ~= S.HARDSig then S.HARDSig = rsig; pcall(S.HARD.all) end
  if S.HAE.win.on then pcall(S.HAE.win.paint) end
end
S.HealAssistLayout = applyLayout
-- r66 (user-approved): the Frames tab's size sliders: the setting (and the slider) move at once, the frames
-- are laid out 0.3 s after the last move (each step redid every frame; it stuttered in raids). after = run then too
function S.HALaySoon(after)
  S.HALayTok = (S.HALayTok or 0) + 1
  local tok = S.HALayTok
  local function run() if tok == S.HALayTok then applyLayout(); if after then after() end end end
  if C_Timer and C_Timer.After then C_Timer.After(0.3, run) else run() end
end

---------------------------------------------------------------------------
-- r52 (experimental): HealAssist's clicks and rank zones on other addons' raid frames - EllesmereUI's
-- (user: "build 3 as experimental, is there anyway we can draw the ranks").
-- The standard hand-off (as Clique): frames that want click-casting are put in the global table
-- ClickCastFrames. EllesmereUI does that for its raid / party frames while its own click-casting is off.
-- We become that table's reader: each group frame handed over gets HealAssist's clicks (spells, ranks,
-- target / menu routing, revive on a dead person), the rank areas on its bar and the rank marks. Any addon
-- handing group frames over this way gets them (Clique's protocol). Our own frames are untouched.
---------------------------------------------------------------------------
do
local X = { known = {}, frames = {}, list = {}, add = {}, drop = {}, n = 0 }
S.HAX = X
local NONE = {}
-- only group frames (a party / raid header's buttons), not player / target frames
local function groupish(f)
  local p = f.GetParent and f:GetParent()
  if not p or not p.GetAttribute then return false end
  return p:GetAttribute("showRaid") ~= nil or p:GetAttribute("showParty") ~= nil or p:GetAttribute("groupFilter") ~= nil
end
X.groupish = groupish
local function usable(f)
  return type(f) == "table" and type(f.GetAttribute) == "function" and type(f.SetAttribute) == "function"
end
local function relist()
  wipe(X.list)
  for f in pairs(X.frames) do X.list[#X.list + 1] = f end
end
-- what the frame had before us: put back when it leaves (or the feature is switched off)
local function keepOrig(f)
  if f.haOrig then return end
  local o = {}
  for _, mod in ipairs(MODS) do
    local pre = mod ~= "" and (mod .. "-") or ""
    for btn = 1, 5 do
      for _, a in ipairs({ "type", "spell", "macrotext" }) do local k = pre .. a .. btn; o[k] = f:GetAttribute(k) or false end
    end
  end
  f.haOrig = o
end
-- the snippets (revive, hover) need HealAssist's secure handler - made here when our own frames are off
local function secureReady()
  if not S.HealAssistSecureFrame and not combat() then
    S.HealAssistSecureFrame = CreateFrame("Frame", "CC_HealAssistSecure", UIParent, "SecureHandlerBaseTemplate")
  end
  return S.HealAssistSecureFrame
end
local function wrapAll(f)
  if not secureReady() then return end
  RAID.wrap(f)                                     -- does nothing once done
  for _, z in ipairs(f.haZones or NONE) do RAID.wrap(z) end
end
-- our parts on their frame use ha- names only (never their own fields)
-- what we wrote last (to tell later whether another addon has written over it since)
local function remember(f)
  if not f.haOrig then return end
  f.haMine = f.haMine or {}
  for k in pairs(f.haOrig) do f.haMine[k] = f:GetAttribute(k) end
end
local function prep(f)
  if f.haForeignPrep then return end
  f.haForeignPrep = true
  f.haLabel = f.haLabel or {}
  f.haZones = f.haZones or {}
  local hp = f.Health or f.health or f.HealthBar or f.healthBar
  if type(hp) ~= "table" or type(hp.GetWidth) ~= "function" then hp = f end
  f.haHp = hp
  -- a bar filling up / down or right to left: clicks yes, rank areas and marks no
  local vert = hp.GetOrientation and hp:GetOrientation() == "VERTICAL"
  local rev = hp.GetReverseFill and hp:GetReverseFill()
  f.haNoRanks = (vert or rev) and true or nil
  f.haOver = CreateFrame("Frame", nil, f)
  f.haOver:SetAllPoints(hp)
  f.haOver:SetFrameLevel((hp.GetFrameLevel and hp:GetFrameLevel() or 1) + 6)
  f.haMarks, f.haMarkNums = {}, {}
end
local function bind(f)
  if X.frames[f] then return end
  keepOrig(f); prep(f)
  f.haForeign = true
  X.frames[f] = true
  relist()
  local ok, err = pcall(updateClicks, f)
  if not ok and S.report then S.report(err) end
  remember(f)
  wrapAll(f)
  pcall(layoutMarks, f, primaryKey())
end
local function unbind(f)
  if not X.frames[f] then return end
  X.frames[f] = nil
  relist()
  -- their clicks back - unless another addon has written its own since (then those stay as they are)
  local o, mine, ours = f.haOrig or {}, f.haMine or {}, true
  for k in pairs(o) do if f:GetAttribute(k) ~= mine[k] then ours = false break end end
  if ours then for k, v in pairs(o) do setAttr(f, k, v or nil) end end
  f.haMine = nil
  for i = 1, 5 do
    setAttr(f, "ha-key" .. i, nil)
    -- r66: our hover-key clicks go too (left on their frame before); one that was theirs first was put back above
    for _, k in ipairs({ "type-hakey" .. i, "spell-hakey" .. i, "macrotext-hakey" .. i }) do if o[k] == nil then setAttr(f, k, nil) end end
  end
  setAttr(f, "ha-res", nil); setAttr(f, "ha-raid", nil)
  -- the revive snippet's saved clicks: left there, it would put our heal back on their next click
  f:SetAttribute("ha-deadclick", nil)
  for _, mod in ipairs(MODS) do
    local pre = mod ~= "" and (mod .. "-") or ""
    for btn = 1, 5 do f:SetAttribute("ha-sv-" .. pre .. "type" .. btn, nil); f:SetAttribute("ha-sv-" .. pre .. "spell" .. btn, nil) end
  end
  for i = 1, 5 do f:SetAttribute("ha-sv-type-hakey" .. i, nil); f:SetAttribute("ha-sv-spell-hakey" .. i, nil) end
  for _, z in ipairs(f.haZones or NONE) do z:Hide() end
  for _, d in ipairs(f.haDispel or NONE) do d:Hide(); if d.haWatch then d.haWatch:Hide() end end   -- r57: our cure buttons
  if f.haWatch then f.haWatch:Hide(); f.haWatchUnit = nil end   -- r59: our debuff colour on their frame
  f.haZoneSig, f.haZonePre, f.haMarkSig = nil, nil, nil
  for _, m in ipairs(f.haMarks or NONE) do m:Hide() end
  for _, m in ipairs(f.haMarkNums or NONE) do m:Hide() end
  f.haForeign, f.haOrig = nil, nil
end
-- a frame handed over / taken back (from the ClickCastFrames table); in combat: after the fight
local function handed(f, on)
  if not usable(f) then return end
  X.known[f] = on and true or nil
  if combat() then
    if on then X.add[f], X.drop[f] = true, nil else X.drop[f], X.add[f] = true, nil end
    return
  end
  if on and L().eui and groupish(f) then bind(f) else unbind(f) end
end
-- called by the other addon (through the table): never let our error reach their code
function X.handed(f, on)
  local ok, err = pcall(handed, f, on)
  if not ok and S.report then S.report(err) end
end
-- another addon took the table over (e.g. EllesmereUI's own click-casting switched on): step back -
-- their clicks win, and we never write the table again
function X.lost()
  if not X.installed or rawget(_G, "ClickCastFrames") == X.proxy then return false end
  if combat() then return true end
  local all = {}
  for i, f in ipairs(X.list) do all[i] = f end
  for _, f in ipairs(all) do pcall(unbind, f) end
  X.installed, X.proxy = false, nil
  if X.ticker and X.ticker.Cancel then X.ticker:Cancel() end   -- r66: (install makes a new one)
  X.ticker = nil
  L().eui = false
  S:Print("HealAssist: another addon took over click-casting on those frames (EllesmereUI's own click-casting?) - HealAssist's clicks are off there now.")
  if S.RefreshHealAssist then pcall(S.RefreshHealAssist, S) end      -- the Frames tab's tick box follows
  return true
end
function X.flush()
  if combat() then return end
  for f in pairs(X.add) do if X.known[f] and L().eui and groupish(f) then pcall(bind, f) end end
  for f in pairs(X.drop) do pcall(unbind, f) end
  wipe(X.add); wipe(X.drop)
end
function X.count() return #X.list end
-- refresh every frame's clicks (forCombat: the pull - empty frames get clicks ready too)
function X.update(forCombat, reset)
  if combat() or X.lost() then return end
  local key = primaryKey()
  for _, f in ipairs(X.list) do
    if reset then f.haMarkSig, f.haZonePre = nil, nil end
    pcall(updateClicks, f, forCombat)
    remember(f)
    wrapAll(f)
    pcall(layoutMarks, f, key)
  end
end
function X.refresh() X.update(false, true) end
-- every 0.3 s out of combat (people move between frames)
function X.tick()
  if combat() or #X.list == 0 or X.lost() then return end
  local key = primaryKey()
  for _, f in ipairs(X.list) do
    if f:IsVisible() then
      local w0 = f.haWrites
      pcall(updateClicks, f)
      if f.haWrites ~= w0 or not f.haMine then remember(f) end   -- r66: only after a write of ours (60 reads a frame)
      wrapAll(f)
      pcall(layoutMarks, f, key)
    end
  end
end
-- take over the ClickCastFrames table (refused when another addon reads it: EllesmereUI's own
-- click-casting or Clique - then theirs runs and ours stays off)
function X.install()
  if X.installed then return true end
  local cur = rawget(_G, "ClickCastFrames")
  if type(cur) == "table" and getmetatable(cur) ~= nil then
    X.why = "another addon already does click-casting on those frames (EllesmereUI's own click-casting, or Clique) - switch that off first."
    return false
  end
  if combat() then X.why = "after this fight."; return false end
  X.installed = true
  X.proxy = setmetatable({}, {
    __newindex = function(_, f, v) X.handed(f, not (v == nil or v == false)) end,
    __index = function(_, f) return X.known[f] end,
  })
  _G.ClickCastFrames = X.proxy
  if type(cur) == "table" then for f, v in pairs(cur) do if v then X.handed(f, true) end end end
  if not X.ticker and C_Timer and C_Timer.NewTicker then
    X.ticker = C_Timer.NewTicker(0.3, function() local ok, err = pcall(X.tick); if not ok and S.report then S.report(err) end end)
  end
  if not X.ev then
    X.ev = CreateFrame("Frame")
    X.ev:RegisterEvent("PLAYER_REGEN_DISABLED"); X.ev:RegisterEvent("PLAYER_REGEN_ENABLED"); X.ev:RegisterEvent("GROUP_ROSTER_UPDATE")
    X.ev:SetScript("OnEvent", function(_, e) X.onEvent(e) end)
  end
  return true
end
function X.onEvent(e)
  if not X.installed then return end
  if e == "PLAYER_REGEN_DISABLED" then X.update(true)          -- the last moment clicks may change
  elseif e == "PLAYER_REGEN_ENABLED" then X.flush(); X.update()
  elseif e == "GROUP_ROSTER_UPDATE" then X.update() end
end
-- switch off: every frame gets its own clicks back; the table becomes a plain one again (with the
-- frames still in it) so the frames' addon, or another click-caster, finds them
function X.uninstall()
  if not X.installed then return true end
  if combat() then X.why = "after this fight."; return false end
  if X.lost() then return true end                 -- not ours any more: leave their table alone
  local all = {}
  for i, f in ipairs(X.list) do all[i] = f; pcall(updateClicks, f); remember(f) end   -- a revive swap just now counts as ours
  for _, f in ipairs(all) do pcall(unbind, f) end
  local plain = {}
  for f in pairs(X.known) do plain[f] = true end
  _G.ClickCastFrames = plain
  X.installed, X.proxy = false, nil
  if X.ticker and X.ticker.Cancel then X.ticker:Cancel() end   -- r66: (install makes a new one)
  X.ticker = nil
  return true
end
-- the setting (Frames tab / login)
function X.set(on)
  if on then
    if not X.install() then S:Print("HealAssist: can't use EllesmereUI's frames yet: " .. tostring(X.why)); return false end
    L().eui = true
    for f in pairs(X.known) do if groupish(f) then pcall(bind, f) end end
    if #X.list == 0 then S:Print("HealAssist: on - no EllesmereUI raid frames handed over yet. Its own click-casting must be off (EllesmereUI raid frames > Click casting).") end
  else
    if not X.uninstall() then S:Print("HealAssist: " .. tostring(X.why)); return false end
    L().eui = false
  end
  return true
end
-- at login: after our own LOGIN work (so the secure handler exists); in combat (a /reload in a fight):
-- after it; another click-caster owns the table: off, said once
local function loginInstall()
  if not L().eui or X.installed then return end
  if combat() then
    local w = CreateFrame("Frame")
    w:RegisterEvent("PLAYER_REGEN_ENABLED")
    w:SetScript("OnEvent", function(self) self:UnregisterAllEvents(); loginInstall() end)
    return
  end
  if X.install() then
    for f in pairs(X.known) do if groupish(f) then pcall(bind, f) end end
  else
    L().eui = false
    S:Print("HealAssist: EllesmereUI frames switched off: " .. tostring(X.why))
  end
end
X.loginInstall = loginInstall
S:Listen("LOGIN", function() if C_Timer and C_Timer.After then C_Timer.After(0, loginInstall) else loginInstall() end end)
end

local ticker
local tickN = 0
local testTickRef
-- r54: one frame that can't be drawn must not stop the others (white, empty frames in a 5-player dungeon,
-- 2026-12-24): each frame on its own; the first time an error is seen it's saved (healAssist.errs) and said once
S.HATickOne = function(b, clicks)
  if clicks then updateClicks(b) end
  paint(b)
end
S.HANoteErr = function(b, err)
  if isSecret(err) then err = "(hidden error text)" end
  err = tostring(err)
  local h = store()
  h.errs = type(h.errs) == "table" and h.errs or {}
  for _, e in ipairs(h.errs) do
    if e.msg == err then e.n = (e.n or 1) + 1; e.last = date and date("%Y-%m-%d %H:%M:%S") or nil; return end
  end
  local u = b and b.GetAttribute and b:GetAttribute("unit")
  table.insert(h.errs, 1, { msg = err, n = 1, rev = REV, frame = b and b.GetName and b:GetName() or "?", unit = (type(u) == "string" and not isSecret(u)) and u or "?",
    combat = combat() and true or false, at = date and date("%Y-%m-%d %H:%M:%S") or nil })
  while #h.errs > 10 do table.remove(h.errs) end
  -- r66: at most 3 of these in chat a session (an error storm flooded it); every one is still saved
  S.HAErrSaid = (S.HAErrSaid or 0) + 1
  if S.HAErrSaid <= 3 then
    S:Print("HealAssist: a frame couldn't be drawn (" .. err .. "). The others carry on - please tell Claude (it's saved at your next /reload).")
  elseif S.HAErrSaid == 4 then
    S:Print("HealAssist: more errors were saved (not said in chat any more this session).")
  end
  if S.report then S.report(err) end
end
-- r66: every frame's clicks on its own (one that errors doesn't stop the others; the error is saved)
function S.HAClickAll(forCombat)
  local note = S.HANoteErr
  for _, b in ipairs(kids) do
    local ok, err = pcall(updateClicks, b, forCombat)
    if not ok then pcall(note, b, err) end
  end
end
-- r66: a step that may fail without stopping the ones after it (the error is saved)
function S.HASafe(fn, ...)
  local ok, err = pcall(fn, ...)
  if not ok then pcall(S.HANoteErr, nil, err) end
  return ok
end
local function tick()
  if testTickRef then
    local ok, err = pcall(testTickRef)              -- r66: a bad test frame can't stop the real frames' paint
    if not ok then pcall(S.HANoteErr, nil, err) end
  end
  if S.HealAssistReachTick then pcall(S.HealAssistReachTick) end      -- display only: never stops the paint
  if header then S.HAG.labels() end
  pcall(S.HARD.watch)                                -- r55: CollectiveUI's roundness can change while playing
  -- r66: the self TEST frame alone (header hidden, e.g. test mode) is painted too
  local me = S.HealAssistSelfBtn
  if not header or not (header:IsVisible() or S.HAG.anyVisible() or (me and me:IsVisible())) then return end
  local fight = combat()
  tickN = tickN + 1
  mapUnits()
  local clicks = not fight and (tickN % 2 == 1)    -- clicks every 0.3 s, the look every 0.15 s
  local one, note = S.HATickOne, S.HANoteErr
  for _, b in ipairs(kids) do                       -- (a plain loop: no new function every tick)
    if b:IsVisible() then
      local ok, err = pcall(one, b, clicks)
      if not ok then pcall(note, b, err) end
    end
  end
  local m = RAID.mag
  if m and m:IsShown() then
    local ok, err = pcall(one, m, clicks)
    if not ok then pcall(note, m, err) end
  end
end

S.HealAssistTick = function() local ok, err = pcall(tick); if not ok and S.report then S.report(err) end return ok, err end
local buildFrames

---------------------------------------------------------------------------
-- Test mode: a made-up group with health that changes on its own, drawn with the
-- same look, rank marks, badges and health text - every setting you change shows at
-- once. Left-click a test frame = heal it with the rank the badge shows, right-click =
-- hit it. Plain (not secure) frames, so it's out-of-combat only; the real group frames
-- step aside while it runs.
---------------------------------------------------------------------------
local FAKE = {
  { "Grumbash", "WARRIOR" }, { nil, nil }, { "Shadowkiss", "ROGUE" }, { "Frostella", "MAGE" }, { "Lightwell", "PRIEST" },
  { "Ironhide", "PALADIN" }, { "Thornpaw", "DRUID" }, { "Bolttusk", "SHAMAN" }, { "Darkpact", "WARLOCK" }, { "Hawkeye", "HUNTER" },
}
local function fakeRGB(cls)
  local c = cls and ((C_ClassColor and C_ClassColor.GetClassColor and try(C_ClassColor.GetClassColor, cls)) or (RAID_CLASS_COLORS and RAID_CLASS_COLORS[cls]))
  if c then return c.r, c.g, c.b end
  return 0.3, 0.85, 0.4
end
local function fakeData(i)
  local d = test.data[i]
  if d then return d end
  local f = FAKE[((i - 1) % #FAKE) + 1]
  local name, cls = f[1], f[2]
  if not name then
    if i == 2 then name = (try(UnitName, "player") or "You"); cls = myClass() else name, cls = "Brightmend", "PRIEST" end
  end
  if i > #FAKE then name = name .. " " .. ceil(i / #FAKE) end
  d = { name = name, cls = cls, max = 4000 + ((i * 937) % 3000), tank = (i == 1) }
  d.role = (i == 1 or i == 11 or i == 21) and "TANK" or (cls == "PRIEST" or cls == "DRUID" or cls == "PALADIN" or cls == "SHAMAN") and (i % 3 ~= 0) and "HEALER" or "DAMAGER"
  d.hp = d.max * (0.6 + ((i * 53) % 40) / 100)
  test.data[i] = d
  return d
end
local function fakeMiss(d) return (d.max - d.hp) / d.max * 100 end
S.HealAssistFakeData = function(i) return fakeData(i) end
-- what a left click would cast on fake i (same rules as the real frames)
local function fakeResolve(i)
  local b = CL().binds["|1"]
  if type(b) ~= "table" or not b.key or not (b.kind == "smart" or b.kind == "max" or b.kind == "rank") then return nil end
  local key = b.key
  local R = ranks(key)
  if not R or not R.max then return nil end
  if b.kind == "max" then return key, R.max end
  if b.kind == "rank" then local r; for _, x in ipairs(R.list) do if x <= (tonumber(b.rank) or 1) then r = x end end return key, r or R.list[1] end
  local cm = CL().combat     -- by where you click: the fallback rank (test frames have no click areas)
  return key, (cm == "mid" and R.list[ceil(#R.list / 2)]) or (cm == "low" and R.list[1]) or R.max
end
local function badgeFor(key, r)
  if not key or not r then return nil end
  return (SPELLS[key].group and (key == "CH" and "CH" or "G") or "R") .. r
end

placeTest = function()
  local fw, fh, perCol, spacing, orient = RAID.dims(test.size >= 10)
  for i, b in ipairs(test.frames) do
    b:SetSize(fw, fh); b.haMarkSig = nil
    b:ClearAllPoints()
    if i <= test.size then
      local k = i - 1
      local col, row = floor(k / max(1, perCol)), k % max(1, perCol)
      local x, y
      local room = select(2, dispelRoom(nil, fh))
      if orient == "rows" then x, y = row * (fw + spacing + room), -col * (fh + spacing)
      else x, y = col * (fw + spacing + room), -row * (fh + spacing) end
      b:SetPoint("TOPLEFT", anchor, "TOPLEFT", x, y)
      b:Show()
      if S.HealAssistDispelButtons then S.HealAssistDispelButtons(b) end
    else b:Hide() end
  end
end
local function paintTest(b, i)
  local l, d = L(), fakeData(i)
  b.hp:SetMinMaxValues(0, d.max); b.hp:SetValue(d.hp)
  local r, g, bl = 0.3, 0.85, 0.4
  if l.classColor then r, g, bl = fakeRGB(d.cls) end
  b.hp:SetStatusBarColor(r, g, bl)
  b.hp.bg:SetColorTexture(r * 0.18, g * 0.18, bl * 0.18, 0.95)
  b.name:SetText(RAID.on(test.size >= 10) and RAID.name(d.name) or d.name)
  pcall(RAID.paintRole, b, d.role)
  b.status:SetText("")
  b.tgt:SetShown(i == 1)
  pcall(paintDispel, b, nil, d)
  -- the last one shows out of range, the one before it out of line of sight (r53)
  S.HALOS.test(b, (i == test.size and test.size > 3) and "oor" or (i == test.size - 1 and test.size > 4) and "los" or nil)
  healthText(b, nil, d.hp, d.max, false)
  -- r66: the editor's preview takes the look of the size being edited (not the test group's size)
  local raidT
  if b.haPreview then raidT = RAID.frame(b) else raidT = RAID.on(test.size >= 10) end
  layoutMarks(b, (not raidT) and primaryKey() or nil)
  local key, rk = fakeResolve(i)
  local t = badgeFor(key, rk)
  if raidT and RAID.cfg().badges and key and rk then t = RAID.short((comboFor(key, rk))) or t end
  b.badge:SetShown((l.badge or (raidT and RAID.cfg().badges)) and t ~= nil)
  b.badgeBg:SetShown(b.badge:IsShown())
  if t then b.badge:SetText((t:sub(1, 1) == "R" and "|cffffd100" or "|cff66ddff") .. t .. "|r") end
  b.fakeKey, b.fakeRank = key, rk
  for _, fs in ipairs(b.cbadges) do fs:Hide() end
  -- made-up heal over time: icon + seconds left, like the game's row on the real frames
  local fh = b.fakeHot
  if (l.hots or b.haPreview) and d.hotEnd and (b.haPreview or l.hotWho == "all" or (S.HealAssistHotsMine and S.HealAssistHotsMine())) then
    if not fh then
      fh = CreateFrame("Frame", nil, b); fh:SetFrameLevel(b.hp:GetFrameLevel() + 5)
      fh.edge = fh:CreateTexture(nil, "BACKGROUND"); fh.edge:SetPoint("TOPLEFT", -1, 1); fh.edge:SetPoint("BOTTOMRIGHT", 1, -1); fh.edge:SetColorTexture(0, 0, 0, 0.9)
      fh.icon = fh:CreateTexture(nil, "ARTWORK"); fh.icon:SetAllPoints(); fh.icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
      fh.text = fh:CreateFontString(nil, "OVERLAY")
      b.fakeHot = fh
      S.HAE.wrap(fh, "timers", b); S.HARD.icon(fh.icon, fh.edge, fh)
    end
    local hpos, want = RAID.hotSpot(b, test.size >= 10)
    local size = max(8, min(want, floor((b:GetHeight() or 36) - 6)))
    fh:SetSize(size, size); fh:ClearAllPoints()
    RAID.placeCorner(fh, b, hpos)
    if not fh.hk then
      for _, k in ipairs(classKeys()) do if SPELLS[k] and SPELLS[k].hot then fh.hk = k; break end end
      fh.hk = fh.hk or "RENEW"
    end
    fh.icon:SetTexture(spellIcon(SPELLS[fh.hk].ids[1]))
    fh.text:SetFont(STANDARD_TEXT_FONT, max(7, floor(size * 0.62)), "OUTLINE"); fh.text:SetPoint("CENTER", 0, 0)
    fh.text:SetText(tostring(max(0, ceil(d.hotEnd - GetTime()))))
    fh:Show()
  elseif fh then fh:Hide() end
  -- made-up debuff: icon in the bottom left with its type's colour around it
  local fd = b.fakeDeb
  if (l.debuffs or b.haPreview) and d.debuff then
    if not fd then
      fd = CreateFrame("Frame", nil, b); fd:SetFrameLevel(b.hp:GetFrameLevel() + 5)
      fd.ring = fd:CreateTexture(nil, "BACKGROUND"); fd.ring:SetPoint("TOPLEFT", -2, 2); fd.ring:SetPoint("BOTTOMRIGHT", 2, -2); fd.ring:SetTexture(WHITE)
      fd.icon = fd:CreateTexture(nil, "ARTWORK"); fd.icon:SetAllPoints(); fd.icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
      b.fakeDeb = fd
      S.HAE.wrap(fd, "debuffs", b); S.HARD.icon(fd.icon, fd.ring, fd)
    end
    local want = (test.size >= 10 and RAID.on(true)) and RAID.cfg().hotSize or l.debuffSize or 14
    local size = max(8, min(want, floor((b:GetHeight() or 36) - 6)))
    fd:SetSize(size, size); fd:ClearAllPoints(); RAID.placeCorner(fd, b, l.debuffPos or "BOTTOMLEFT")
    local c = DCOLOR[d.debuff] or { 0, 0, 0 }
    fd.ring:SetVertexColor(c[1], c[2], c[3])
    fd.icon:SetTexture(RAID.FAKE_DEB[d.debuff] or "Interface\\Icons\\INV_Misc_QuestionMark")
    fd:Show()
  elseif fd then fd:Hide() end
end
-- health drifts: hits on the tank, random hits, now and then a hit on everyone
local function driftTest()
  for i = 1, test.size do
    local d = fakeData(i)
    local roll = math.random()
    if roll < (d.tank and 0.10 or 0.025) then d.hp = d.hp - d.max * (0.04 + math.random() * (d.tank and 0.18 or 0.25)) end
    d.hp = d.hp + d.max * 0.004
  end
  if math.random() < 0.012 then
    for i = 1, test.size do local d = fakeData(i); d.hp = d.hp - d.max * (0.08 + math.random() * 0.17) end
  end
  -- now and then a debuff (any type, so "only ones I can remove" shows too); fades after a while
  for i = 1, test.size do
    local d = fakeData(i)
    if not d.debuff and math.random() < 0.006 then d.debuff = ({ "Magic", "Curse", "Poison", "Disease" })[math.random(1, 4)]; d.debuffT = 0 end
    if d.debuff then d.debuffT = (d.debuffT or 0) + 1; if d.debuffT > 140 then d.debuff = nil end end
    -- now and then a heal over time (shows the timer icons)
    local now = GetTime()
    if d.hotEnd and d.hotEnd <= now then d.hotEnd = nil end
    if not d.hotEnd and math.random() < 0.01 then d.hotEnd = now + 12 + math.random(0, 9) end
  end
  for i = 1, test.size do local d = fakeData(i); d.hp = max(d.max * 0.05, min(d.max, d.hp)) end
end
local function testTick()
  if not test.on then return end
  driftTest()
  for i = 1, test.size do local b = test.frames[i]; if b then paintTest(b, i) end end
end
local function testFrame(i)
  local b = test.frames[i]
  if b then return b end
  b = CreateFrame("Button", nil, anchor)
  b.fakeIndex = i
  styleKid(b)
  b:RegisterForClicks("LeftButtonUp", "RightButtonUp")
  b:SetScript("OnClick", function(self, btn)
    local d = fakeData(self.fakeIndex)
    if btn == "RightButton" then d.hp = max(d.max * 0.05, d.hp - d.max * 0.15)
    else
      -- heal with what the badge says: a bigger rank heals more (rank x 6% of max health here)
      local r = self.fakeRank or 1
      local amt = d.max * 0.06 * r
      if self.fakeKey and SPELLS[self.fakeKey].group then
        local hit = { self.fakeIndex }
        local list = {}
        for j = 1, test.size do if j ~= self.fakeIndex then list[#list + 1] = j end end
        table.sort(list, function(a, c) return fakeMiss(fakeData(a)) > fakeMiss(fakeData(c)) end)
        for k = 1, min(#list, (SPELLS[self.fakeKey].jumps or 3) - 1) do hit[#hit + 1] = list[k] end
        for _, j in ipairs(hit) do local x = fakeData(j); x.hp = min(x.max, x.hp + amt) end
      else d.hp = min(d.max, d.hp + amt) end
    end
    paintTest(self, self.fakeIndex)
  end)
  test.frames[i] = b
  return b
end
---------------------------------------------------------------------------
-- r55: the frame editor window (B-18): one frame, big, on a grid. Click a part (or pick it in the list),
-- drag it, turn the mouse wheel to size it, set it exactly at the side. Out of combat only.
---------------------------------------------------------------------------
do
local E = S.HAE
local EW = { sel = nil }
E.win = EW
local PSCALE = 2
-- the preview: a frame of the same make as the real ones, painted with made-up numbers
local DATA = { name = "Grumbash", cls = "WARRIOR", hp = 6200, max = 8000, role = "TANK", tank = true, debuff = "Magic", hotEnd = 0 }
-- r61: the size of EllesmereUI's frames on screen now (the first one HealAssist works on), else ours
function EW.euiSize(pw, ph)
  if (E.pvKey or "5") ~= S.HAP.size() then return pw, ph end   -- (only the group you're in is on screen)
  for _, f in ipairs((S.HAX and S.HAX.list) or {}) do
    local ok, w, h = pcall(f.GetSize, f)
    if ok and type(w) == "number" and type(h) == "number" and not isSecret(w) and not isSecret(h) and w > 10 and h > 8 then return w, h end
  end
  return pw, ph
end
-- the preview's parts again (HealAssist's / EllesmereUI's frames switched)
function EW.reapply()
  for r, m in pairs(E.regs) do if m.owner == EW.pv then pcall(E.apply, r) end end
end
local function paintPreview()
  local b = EW.pv
  if not b then return end
  local l = L()
  local pw, ph = l.w, l.h
  if E.pvKey and E.pvKey ~= "5" then local r = RAID.cfg(); pw, ph = r.w, r.h end   -- r60: raid frames are their own size
  if E.pvEui then pw, ph = EW.euiSize(pw, ph) end                                   -- r61: as big as their frames
  b:SetSize(pw, ph)
  local room = select(2, dispelRoom(b))
  b:SetScale(max(1, min(PSCALE, 380 / ((pw or 200) + room * 2 + 10), 300 / (ph or 40))))
  test.data[99] = test.data[99] or DATA
  DATA.hotEnd = GetTime() + 30; DATA.debuff = "Magic"
  pcall(paintTest, b, 99)
  b:SetAlpha(1)
  -- everything at once, so every part can be picked: status, the red word, the debuff type
  b.status:SetText("Offline")
  local oor = S.HALOS.texts(b); oor:Show(); oor:SetAlpha(1)
  b.dispelText:SetText("|cff3399ffMagic|r"); b.dispelText:Show(); b.dispelText:SetAlpha(1)
  b.badge:Hide(); b.badgeBg:Hide()                   -- (r60: the rank badge went in r42)
  -- a Weakened Soul placeholder where the real one goes
  local fs = b.fakeSoul
  if not fs then
    fs = CreateFrame("Frame", nil, b); fs:SetFrameLevel(b.hp:GetFrameLevel() + 5)
    fs.ring = fs:CreateTexture(nil, "BACKGROUND"); fs.ring:SetPoint("TOPLEFT", -2, 2); fs.ring:SetPoint("BOTTOMRIGHT", 2, -2); fs.ring:SetColorTexture(0.9, 0.15, 0.15, 1)
    fs.icon = fs:CreateTexture(nil, "ARTWORK"); fs.icon:SetAllPoints(); fs.icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
    fs.icon:SetTexture(spellIcon(6788))
    b.fakeSoul = fs
    E.wrap(fs, "soul", b)
    S.HARD.icon(fs.icon, nil, fs)
  end
  local size, pos = S.HealAssistSoulLook(b)
  fs:SetSize(size, size); fs:ClearAllPoints(); RAID.placeCorner(fs, b, pos); fs:Show()
  b.tgt:SetShown(not E.pvEui)                         -- the target outline too (its round line)
  -- r61: on EllesmereUI's frames HealAssist only adds the cure buttons (and the debuff colour in "Edge")
  local el = b.euiLabel
  if not el and E.pvEui then
    el = (b.over or b):CreateFontString(nil, "OVERLAY")
    local fnt, fsz = b.name:GetFont()
    el:SetFont(fnt or STANDARD_TEXT_FONT or "Fonts\\FRIZQT__.TTF", max(8, min(11, (fsz or 10))), "OUTLINE")
    el:SetPoint("CENTER", b.hp or b, "CENTER", 0, 0)
    el:SetTextColor(0.85, 0.85, 0.85, 1)
    el:SetText("EllesmereUI frame")
    b.euiLabel = el
  end
  if el then el:SetShown(E.pvEui and true or false) end
  -- cure buttons: shown, but the catcher takes the clicks
  pcall(S.HealAssistDispelButtons, b)
  for _, d in ipairs(b.haDispel or {}) do d:EnableMouse(false) end
  pcall(S.HARD.under, b)                                -- its pieces got their sizes just now
end
EW.paint = paintPreview
-- the parts on the preview (all regions wrapped with that id whose owner is the preview)
local function regionsOf(id)
  local out = {}
  for r in pairs(E.byId[id] or {}) do local m = E.regs[r]; if m and m.owner == EW.pv and r:IsShown() then out[#out + 1] = r end end
  return out
end
local function rectOf(r)
  local okL, L1 = pcall(r.GetLeft, r); local okR, R1 = pcall(r.GetRight, r)
  local okT, T1 = pcall(r.GetTop, r); local okB, B1 = pcall(r.GetBottom, r)
  if not (okL and okR and okT and okB) then return nil end
  if not (type(L1) == "number" and type(R1) == "number" and type(T1) == "number" and type(B1) == "number") then return nil end
  if isSecret(L1) or isSecret(R1) or isSecret(T1) or isSecret(B1) then return nil end
  local s = r:GetEffectiveScale()
  return L1 * s, R1 * s, T1 * s, B1 * s
end
-- what's under the mouse: the smallest part there
local function pick()
  local cx, cy = GetCursorPosition()
  local best, area
  for _, p in ipairs(EW.parts or E.PARTS) do
    for _, r in ipairs(regionsOf(p.id)) do
      local l1, r1, t1, b1 = rectOf(r)
      if l1 and cx >= l1 - 2 and cx <= r1 + 2 and cy <= t1 + 2 and cy >= b1 - 2 then
        local a = (r1 - l1) * (t1 - b1)
        if not area or a < area then best, area = p.id, a end
      end
    end
  end
  return best
end
local function choose(id)
  EW.sel = id
  local box = EW.box
  box:ClearAllPoints(); box:Hide()
  if id then
    local L0, R0, T0, B0
    for _, r in ipairs(regionsOf(id)) do
      local l1, r1, t1, b1 = rectOf(r)
      if l1 then L0, R0, T0, B0 = min(L0 or l1, l1), max(R0 or r1, r1), max(T0 or t1, t1), min(B0 or b1, b1) end
    end
    local st = EW.stage
    local sl, _, stp = rectOf(st)
    if L0 and sl then
      local sc = st:GetEffectiveScale()
      box:SetPoint("TOPLEFT", st, "TOPLEFT", (L0 - sl) / sc - 3, (T0 - stp) / sc + 3)
      box:SetSize((R0 - L0) / sc + 6, (T0 - B0) / sc + 6)
      box:Show()
    end
  end
  for pid, btn in pairs(EW.list) do
    if btn.SetKind then btn:SetKind(pid == id and "sel" or nil); btn:SetText(E.PARTS[pid].label)   -- r62: Questicus' picked look
    else btn:SetText(pid == id and ("|cffffd100> " .. E.PARTS[pid].label .. " <|r") or E.PARTS[pid].label) end
  end
  if EW.side then EW.side:Refresh() end
end
EW.choose = choose
local function after() paintPreview(); choose(EW.sel); if S.RefreshHealAssist then pcall(S.RefreshHealAssist, S) end end
function EW.set(k, v) if not EW.sel then return end E.set(EW.sel, k, v); after(); EW.hintSize() end
-- sliders and the mouse wheel: the preview at once, the real frames once it stops moving (or on closing)
EW.wait = {}
function EW.commit()
  if combat() then EW.later = true return end
  for id in pairs(EW.wait) do E.refresh(id) end
  wipe(EW.wait)
  if S.RefreshHealAssist then pcall(S.RefreshHealAssist, S) end
end
function EW.soon(k, v, forId)
  local id = forId or EW.sel                       -- r66: forId = the part the colour picker was opened for
  if not id then return end
  E.set(id, k, v, true); EW.wait[id] = true
  paintPreview(); choose(id); EW.hintSize()
  EW.tok = (EW.tok or 0) + 1
  local tok = EW.tok
  if C_Timer and C_Timer.After then C_Timer.After(0.3, function() if tok == EW.tok then EW.commit() end end) else EW.commit() end
end
function EW.afterFight() if EW.later then EW.later = nil; E.refreshAll(); wipe(EW.wait) end end
local function build()
  local f = UI:Window("CC_HealAssistEditor", "HealAssist - edit the look", 700, 470)
  EW.f = f
  f:SetScript("OnHide", function()
    EW.on = false
    -- r66 (user-approved): the colour picker the editor opened closes with it (it stayed open into fights)
    local cp = ColorPickerFrame
    if EW.pickFn and cp and cp.IsShown and cp:IsShown() and (cp.swatchFunc == nil or cp.swatchFunc == EW.pickFn) then pcall(cp.Hide, cp) end
    EW.pickFn = nil
    local d = EW.drag
    EW.drag = nil
    if d and d.moved then EW.wait[d.id] = true end     -- a drag cut short still reaches the real frames
    if next(EW.wait) then EW.commit() end
  end)
  -- the stage: a dark grid with the frame in the middle
  local stage = CreateFrame("Frame", nil, f)
  stage:SetPoint("TOPLEFT", 14, -44); stage:SetSize(430, 360)
  local bg = stage:CreateTexture(nil, "BACKGROUND"); bg:SetAllPoints(); bg:SetColorTexture(0.04, 0.04, 0.05, 1)
  if UI.Inset then UI:Inset(stage); bg:SetColorTexture(0, 0, 0, 0) end   -- r62: Questicus' dark inset box
  for i = 1, 21 do
    local v = stage:CreateTexture(nil, "BORDER"); v:SetColorTexture(1, 1, 1, i == 11 and 0.12 or 0.05); v:SetWidth(1)
    v:SetPoint("TOP", stage, "TOPLEFT", (i - 1) * 21.5, 0); v:SetPoint("BOTTOM", stage, "BOTTOMLEFT", (i - 1) * 21.5, 0)
  end
  for i = 1, 17 do
    local h = stage:CreateTexture(nil, "BORDER"); h:SetColorTexture(1, 1, 1, i == 9 and 0.12 or 0.05); h:SetHeight(1)
    h:SetPoint("LEFT", stage, "TOPLEFT", 0, -(i - 1) * 22.5); h:SetPoint("RIGHT", stage, "TOPRIGHT", 0, -(i - 1) * 22.5)
  end
  EW.stage = stage
  local pv = CreateFrame("Button", nil, stage)
  pv.fakeIndex = 99; pv.haPreview = true
  styleKid(pv)
  pv:SetScale(PSCALE); pv:SetPoint("CENTER", stage, "CENTER", 0, 0)
  pv:EnableMouse(false)
  EW.pv = pv
  -- the catcher: takes every click on the stage (the preview's own buttons stay still)
  local catch = CreateFrame("Button", nil, stage)
  catch:SetAllPoints(stage); catch:SetFrameLevel(pv:GetFrameLevel() + 40)
  catch:RegisterForClicks("LeftButtonUp")
  catch:EnableMouseWheel(true)
  catch:SetScript("OnMouseDown", function(_, btn)
    if btn ~= "LeftButton" then return end
    local id = pick()
    choose(id)
    if id then
      local v = E.get(id, EW.pv) or {}
      local cx, cy = GetCursorPosition()
      EW.drag = { id = id, cx = cx, cy = cy, x = tonumber(v.x) or 0, y = tonumber(v.y) or 0 }
    end
  end)
  catch:SetScript("OnMouseUp", function()
    local d = EW.drag
    EW.drag = nil
    if d and d.moved then E.refresh(d.id); after() end      -- the real frames follow once, on letting go
  end)
  catch:SetScript("OnUpdate", function()
    local d = EW.drag
    if not d then return end
    local cx, cy = GetCursorPosition()
    local s = pv:GetEffectiveScale()
    local nx, ny = floor(d.x + (cx - d.cx) / s + 0.5), floor(d.y + (cy - d.cy) / s + 0.5)
    local v = E.get(d.id, EW.pv) or {}
    if (tonumber(v.x) or 0) ~= nx or (tonumber(v.y) or 0) ~= ny then
      d.moved = true
      E.set(d.id, "x", nx ~= 0 and nx or nil, true); E.set(d.id, "y", ny ~= 0 and ny or nil, true)
      choose(EW.sel)
    end
  end)
  catch:SetScript("OnMouseWheel", function(_, delta)
    if not EW.sel then return end
    local v = E.get(EW.sel, EW.pv) or {}
    local s = max(0.5, min(2.5, (tonumber(v.s) or 1) + delta * 0.05))
    s = floor(s * 100 + 0.5) / 100
    EW.soon("s", s ~= 1 and s or nil)
  end)
  local box = CreateFrame("Frame", nil, stage, BACKDROP_T)
  box:SetFrameLevel(catch:GetFrameLevel() + 1)
  if box.SetBackdrop then box:SetBackdrop({ edgeFile = WHITE, edgeSize = 1 }); box:SetBackdropBorderColor(1, 0.82, 0, 1) end
  box:EnableMouse(false); box:Hide()
  EW.box = box
  local hint = UI:Text(f, "", "small")
  hint:SetPoint("TOPLEFT", stage, "BOTTOMLEFT", 0, -6); hint:SetWidth(430); hint:SetJustifyH("LEFT")
  EW.hint = hint
  -- the side: the parts, then the chosen part's settings
  local side = CreateFrame("Frame", nil, f)
  side:SetPoint("TOPLEFT", stage, "TOPRIGHT", 12, 0); side:SetPoint("BOTTOMRIGHT", -14, 50)
  EW.side = side
  EW.list, EW.btns = {}, {}
  -- the controls of the chosen part sit under the list (moved when the list changes: r60 one button per cure)
  local ctl = CreateFrame("Frame", nil, side)
  ctl:SetPoint("TOPLEFT", 0, 0); ctl:SetPoint("RIGHT", side, "RIGHT", 0, 0); ctl:SetHeight(300)
  side.ctl = ctl
  local y = 0
  side.title = UI:Text(ctl, "", "normal"); side.title:SetPoint("TOPLEFT", 0, y); y = y - 22
  local function sld(label, k, lo, hi, step, def, fmt)
    local s = UI:Slider(ctl, 226, label, lo, hi, step, def, function(v)
      if EW.lock then return end
      v = floor(v / step + 0.5) * step                    -- (no 1.0000000002 saved)
      if step < 1 then v = floor(v * 100 + 0.5) / 100 end
      if math.abs(v - def) < 1e-6 then v = nil end
      EW.soon(k, v)
    end, fmt)
    s:SetPoint("TOPLEFT", 0, y); y = y - 28
    return s
  end
  side.x = sld("Across", "x", -80, 80, 1, 0)
  side.y = sld("Up / down", "y", -60, 60, 1, 0)
  side.s = sld("Size", "s", 0.5, 2.5, 0.05, 1, function(v) return floor(v * 100 + 0.5) .. "%" end)
  side.o = sld("Strength", "o", 0, 1, 0.05, 1, function(v) return floor(v * 100 + 0.5) .. "%" end)
  side.hide = UI:Check(ctl, "Hide it", false, function(v) if not EW.lock then EW.set("hide", v or nil) end end)
  side.hide:SetPoint("TOPLEFT", 0, y); y = y - 26
  local wl = UI:Text(ctl, "Shows:", "small"); wl:SetPoint("TOPLEFT", 0, y - 5)
  side.wl = wl
  side.when = UI:Dropdown(ctl, 160, { { value = "always", text = "Always" }, { value = "fight", text = "Only in a fight" }, { value = "calm", text = "Only out of a fight" } }, "always",
    function(v) if not EW.lock then EW.set("when", v ~= "always" and v or nil) end end)
  side.when:SetPoint("TOPLEFT", 64, y); y = y - 30
  side.col = UI:Button(ctl, "Colour...", 110, 20, function()
    if not EW.sel then return end
    local v = E.get(EW.sel, EW.pv) or {}
    local was = type(v.col) == "table" and { v.col[1], v.col[2], v.col[3] } or nil    -- (nil: the part's own colour)
    local c = was or { 1, 1, 1 }
    local id = EW.sel
    -- r66: the preview follows the picker at once, the real frames 0.3 s after it stops (as the sliders)
    local function got()
      local r, g, b2 = ColorPickerFrame:GetColorRGB()
      local nc = { floor(r * 1000 + 0.5) / 1000, floor(g * 1000 + 0.5) / 1000, floor(b2 * 1000 + 0.5) / 1000 }
      -- (12.x fires this once when the picker opens: the starting colour is no change - a part on its own colour keeps it)
      if nc[1] == floor(c[1] * 1000 + 0.5) / 1000 and nc[2] == floor(c[2] * 1000 + 0.5) / 1000 and nc[3] == floor(c[3] * 1000 + 0.5) / 1000 then
        EW.soon("col", was, id); return
      end
      EW.soon("col", nc, id)
    end
    if ColorPickerFrame and ColorPickerFrame.SetupColorPickerAndShow then
      EW.pickFn = got
      if not EW.pickHooked and ColorPickerFrame.HookScript then   -- (closed by any means: not ours any more)
        EW.pickHooked = true
        pcall(ColorPickerFrame.HookScript, ColorPickerFrame, "OnHide", function() EW.pickFn = nil end)
      end
      pcall(ColorPickerFrame.SetupColorPickerAndShow, ColorPickerFrame, { r = c[1], g = c[2], b = c[3], hasOpacity = false, swatchFunc = got,
        cancelFunc = function() EW.soon("col", was, id) end })
    end
  end)
  side.col:SetPoint("TOPLEFT", 0, y)
  side.nocol = UI:Button(ctl, "Own colour", 110, 20, function() EW.set("col", nil) end)
  side.nocol:SetPoint("TOPLEFT", 116, y); y = y - 26
  side.reset = UI:Button(ctl, "Reset this part", 226, 20, function()
    if not EW.sel then return end
    local t = E.eds()
    t[EW.sel] = (EW.sel ~= "curebtns" and E.isCure(EW.sel)) and {} or nil   -- (a cure button back to the preset, not the old all-buttons settings)
    E.refresh(EW.sel); after()
  end)
  side.reset:SetPoint("TOPLEFT", 0, y)
  function side:Refresh()
    local id = EW.sel
    local p = id and E.PARTS[id]
    local v = (id and E.get(id, EW.pv)) or {}
    self.title:SetText(p and ("|cffffd100" .. p.label .. "|r") or "|cffaaaaaaPick a part|r")
    EW.lock = true
    self.x:SetValue(tonumber(v.x) or 0); self.y:SetValue(tonumber(v.y) or 0)
    self.s:SetValue(tonumber(v.s) or 1); self.o:SetValue(tonumber(v.o) or 1)
    self.hide:SetChecked(v.hide and true or false); self.when:SetValue(v.when or "always")
    EW.lock = false
    local colours = p and (p.kind == "text" or p.kind == "art") and not p.noColour
    for _, w in ipairs({ self.x, self.y, self.s, self.o, self.hide, self.when, self.reset }) do w:SetShown(p ~= nil) end
    -- cure buttons can't be taken away in a fight (only faded): an unseen button would still cure on a click
    local whenOk = p and p.kind ~= "button"
    self.when:SetShown(whenOk and true or false); self.wl:SetShown(whenOk and true or false)
    self.col:SetShown(colours and true or false); self.nocol:SetShown(colours and true or false)
  end
  local all = UI:Button(f, "Reset this size", 130, 24, function()
    local key = E.pvKey or "5"
    local eui = E.pvEui
    local msg = key == "5" and "Put every part of the party frames back as it came? (Raid sizes without changes of their own use these.)"
      or "Drop this raid size's own changes? It uses the party frames' changes again."
    if eui then msg = "On EllesmereUI's frames: " .. msg end
    UI:Confirm(msg, function()
      if combat() then S:Print("HealAssist: after this fight."); return end
      if eui then if type(L().edEui) == "table" then L().edEui[key] = nil end
      elseif key == "5" then L().ed = nil elseif type(L().edBy) == "table" then L().edBy[key] = nil end
      E.refreshAll(); after(); EW.hintSize()
    end, "Reset")
  end)
  all:SetPoint("BOTTOMLEFT", 14, 14)
  EW.resetSize = all
  -- r60: which frames are edited (a raid size uses the party's changes until it gets its own)
  local szl = UI:Text(f, "Frames:", "small"); szl:SetPoint("LEFT", all, "RIGHT", 12, 0)
  local szo = {}
  for _, e in ipairs(E.SIZES) do szo[#szo + 1] = { value = e[1], text = e[2] } end
  EW.size = UI:Dropdown(f, 140, szo, "5", function(v)
    E.pvKey = v
    EW.reapply()                                   -- r66: the preview's parts take that size's changes (as setKind)
    EW.hintSize(); paintPreview(); choose(EW.sel)
  end)
  EW.size:SetPoint("LEFT", szl, "RIGHT", 8, 0)
  -- r61: HealAssist's own frames or EllesmereUI's (shown while HealAssist works on EllesmereUI's frames)
  EW.kind = UI:Dropdown(f, 150, { { value = "ha", text = "HealAssist frames" }, { value = "eui", text = "EllesmereUI frames" } }, "ha", function(v)
    EW.setKind(v == "eui")
  end)
  EW.kind:SetPoint("LEFT", EW.size, "RIGHT", 10, 0)
  local done = UI:PrimaryButton(f, "Done", 100, 24, function() f:Hide() end)
  done:SetPoint("BOTTOMRIGHT", -14, 14)
  f:Hide()
end
-- the parts list: the fixed parts, then one button per cure your class knows (r60)
function EW.relist()
  local side = EW.side
  if not side then return end
  local parts = {}
  if not E.pvEui then for _, p in ipairs(E.PARTS) do parts[#parts + 1] = p end end   -- r61: on EllesmereUI's frames only the cure buttons are ours
  for _, info in ipairs(dispelButtons()) do parts[#parts + 1] = E.PARTS[E.curePart(info)] end
  EW.parts = parts
  wipe(EW.list)
  for i, p in ipairs(parts) do
    local btn = EW.btns[i]
    if not btn then
      btn = UI:Button(side, "", 112, 20, function(self) if self.partId then choose(self.partId) end end)
      EW.btns[i] = btn
    end
    local col, row = (i - 1) % 2, floor((i - 1) / 2)
    btn:ClearAllPoints(); btn:SetPoint("TOPLEFT", col * 116, -row * 23)
    btn.partId = p.id; btn:SetText(p.label); btn:Show()
    EW.list[p.id] = btn
  end
  for i = #parts + 1, #EW.btns do EW.btns[i]:Hide(); EW.btns[i].partId = nil end
  side.ctl:ClearAllPoints()
  side.ctl:SetPoint("TOPLEFT", side, "TOPLEFT", 0, -floor((#parts + 1) / 2) * 23 - 8)
  side.ctl:SetPoint("RIGHT", side, "RIGHT", 0, 0)
  if EW.sel and not EW.list[EW.sel] then EW.sel = nil end
end
function EW.hintSize()
  if not EW.hint then return end
  local key = E.pvKey or "5"
  local name = "the party frames"
  for _, e in ipairs(E.SIZES) do if e[1] == key and key ~= "5" then name = e[2]:lower() .. " frames" end end
  local eui = E.pvEui
  local tail = (key ~= "5" and not E.own(key, eui)) and " |cffffd100Uses the party frames' changes until you change something here.|r" or ""
  if eui then
    local style = ({ beside = "Beside", edge = "Edge", off = "Off" })[S.HAP.euiCure(key)] or "Beside"
    local none = #(EW.parts or {}) == 0 and " Your class has no cure buttons." or ""
    if style == "Off" then none = none .. " |cffffd100The cure buttons are off for this size (Auras tab).|r" end
    local which = (key == "5") and "party frames" or name
    EW.hint:SetText("|cffaaaaaaEllesmereUI's " .. which .. " (cure style: " .. style .. ", set in the Auras tab): only HealAssist's cure buttons are yours to move here - EllesmereUI draws the rest." .. none .. tail .. "|r")
    return
  end
  EW.hint:SetText("|cffaaaaaaEditing " .. name .. ": click a part (or pick it on the right), drag it, mouse wheel = size." .. tail .. "|r")
end
function EW.setKind(eui)
  E.pvEui = (eui and L().eui) and true or nil
  if EW.kind then EW.kind:SetValue(E.pvEui and "eui" or "ha"); EW.kind:SetShown(L().eui and true or false) end
  if not EW.f then return end
  EW.relist()
  if EW.sel and not EW.list[EW.sel] then EW.sel = nil end   -- (a part of the other kind isn't there)
  EW.hintSize(); EW.reapply(); EW.paint(); choose(EW.sel)
end
function EW.open()
  if combat() then S:Print("HealAssist: the editor opens out of combat only."); return end
  if not EW.f then build() end
  EW.on = true
  E.pvKey = S.HAP.size()
  EW.size:SetValue(E.pvKey)
  E.pvEui = (E.pvEui and L().eui) and true or nil        -- (stays on EllesmereUI's frames while that's on)
  EW.kind:SetValue(E.pvEui and "eui" or "ha"); EW.kind:SetShown(L().eui and true or false)
  EW.relist(); EW.hintSize()
  EW.f:Show()
  EW.reapply()
  paintPreview(); choose(EW.sel)
end
function EW.close() if EW.f and EW.f:IsShown() then EW.f:Hide() end end
end

function S.HealAssistTestOn() return test.on end
function S.HealAssistTest(on, size)
  -- r66: what the toggle means is worked out first (every button passes nil): test frames made in a fight
  -- lay plain buttons over the real frames and eat heals
  if on == nil then on = not test.on end
  if on and combat() then S:Print("HealAssist: test mode works out of combat only.") return end
  if on and classMode() == "off" then S.HAOffLine() return end   -- r66: nothing to cast: no frames, the usual line
  if size then test.size = size end
  if on and not anchor then buildFrames() end
  if not anchor then return end
  test.on = on and true or false
  if test.on then
    for i = 1, test.size do testFrame(i) end
    placeTest()
    S.HAG.vis(); S.HAG.fade()          -- the real frames step aside (state drivers: "hide")
    testTick()
  else
    for _, b in ipairs(test.frames) do b:Hide() end
    applyLayout()     -- brings the real group frames back
  end
  if S.RefreshHealAssist then S:RefreshHealAssist() end
end
S.HealAssistTestTick = testTick
testTickRef = testTick

buildFrames = function()
  if anchor or combat() then return end            -- r66: never a half-made secure header in a fight
  anchor = CreateFrame("Frame", "CC_HealAssistAnchor", UIParent)
  anchor:SetSize(20, 20); anchor:SetClampedToScreen(true); anchor:SetMovable(true)
  local at = L().at
  if type(at) == "table" and at[1] then anchor:SetPoint(at[1], UIParent, at[2] or at[1], at[3] or 0, at[4] or 0)
  else anchor:SetPoint("LEFT", UIParent, "LEFT", 260, 80) end
  -- (r66: the old drag bar, hidden since r51's layout mode, is gone)

  secure = S.HealAssistSecureFrame or CreateFrame("Frame", "CC_HealAssistSecure", UIParent, "SecureHandlerBaseTemplate")   -- r52: may exist already (EllesmereUI frames)
  S.HealAssistSecureFrame = secure
  header = CreateFrame("Frame", "CC_HealAssistGroup", anchor, "SecureGroupHeaderTemplate")
  header:SetPoint("TOPLEFT", anchor, "TOPLEFT", 0, 0)
  header:SetAttribute("template", "SecureUnitButtonTemplate")
  header:SetAttribute("initialConfigFunction", S.HAG.INIT)   -- r66: the one size snippet (the group blocks' too)
  header:SetAttribute("showRaid", true)
  header:SetAttribute("showParty", true)
  header:SetAttribute("showPlayer", true)
  header:SetAttribute("groupBy", "GROUP")
  header:SetAttribute("groupingOrder", "1,2,3,4,5,6,7,8")
  local l = L()
  header:SetAttribute("haW", l.w); header:SetAttribute("haH", l.h)
  -- make all 40 buttons now so nothing has to be built in combat
  header:SetAttribute("startingIndex", -39)
  header:Show()
  header:SetAttribute("startingIndex", 1)
  collectKids()
  local okG, errG = pcall(S.HAG.build)      -- r51: the 8 raid group blocks (5 buttons each, made now)
  if not okG and S.report then S.report(errG) end
  -- the updates start first, so nothing below can leave the frames blank
  if not ticker then ticker = C_Timer.NewTicker(0.15, S.PerfWrap and S.PerfWrap("HealAssist  0.15 s tick", S.HealAssistTick) or S.HealAssistTick) end
  -- test frame: always you, even in a group (index 41 = outside the group heal count)
  local okMe, errMe = pcall(function()
    local me = CreateFrame("Button", "CC_HealAssistSelf", anchor, "SecureUnitButtonTemplate")
    me:SetSize(l.w, l.h)
    me:SetPoint("TOPRIGHT", anchor, "TOPLEFT", -10, 0)
    me:SetAttribute("unit", "player")
    me.haIndex = 41
    styleKid(me); makeProbe(me, 41); RAID.wrap(me)
    me.testTag = UI:Text(me.over, "|cffff9933TEST|r", "small", "LEFT"); me.testTag:SetPoint("BOTTOMLEFT", me, "TOPLEFT", 0, 2)
    me:Hide()
    kids[#kids + 1] = me
    S.HealAssistSelfBtn = me
  end)
  if not okMe and S.report then S.report(errMe) end
  -- raid magnifier: one full-size frame that pops up beside the hovered small frame (secure snippet)
  local okMag, errMag = pcall(function()
    local m = CreateFrame("Button", "CC_HealAssistMag", anchor, "SecureUnitButtonTemplate")   -- same scale as the frames
    m.haMag, m.haIndex = true, 42
    m:SetAttribute("ha-ismag", true)
    m:SetFrameStrata("DIALOG"); m:SetClampedToScreen(true)
    m:SetSize(l.w, l.h)
    styleKid(m)
    m:Hide()
    RAID.mag = m
    secure:SetFrameRef("ha-mag", m)
  end)
  if not okMag and S.report then S.report(errMag) end
  for _, b in ipairs(kids) do RAID.wrap(b) end
  if RAID.mag then RAID.wrap(RAID.mag) end
  applyLayout()
end
S.HealAssistBuildFrames = function() buildFrames() end
-- r66: said instead of making frames for a class with nothing to cast (test / "on" / profile switch)
function S.HAOffLine()
  S:Print("HealAssist is off on this character: your class has no heals or cures. (Add a spell with " .. CMD .. " spells to use it anyway.)")
end

---------------------------------------------------------------------------
-- r48: group-heal reach (user: "anyone that could be hit to glow so I can find a target within
-- range of everyone I'm trying to heal"). Hold Shift over a frame: every frame your group heal
-- COULD reach from that person glows green - display only, so it works in combat.
--   Chain Heal: up to 2 jumps of `reachCH` yards (bright = first jump, dim = second jump only)
--   r66 (user-approved, WoW Forever's tooltips): Wild Growth and Prayer of Healing heal the target and
--   THEIR party: the hovered person's party (raid: their group) within `reachWG` (43.5) / 40 yards of them
-- Positions: the game gives them in the open world only (inside dungeons and raids UnitPosition is
-- empty - EverArrow's probe saw it in Blackrock Spire). Without them Chain Heal / Wild Growth say so on
-- the hovered frame; Prayer of Healing then lights their party members in your healing range.
---------------------------------------------------------------------------
do
local REACH = { hover = nil, any = false }
local REACHKEY = { SHAMAN = "CH", PRIEST = "POH", DRUID = "WG" }
S.HealAssistReachState = REACH
function S.HealAssistReachKey()
  local k = REACHKEY[myClass()]
  if k and SPELLS[k] and (knownKey(k) or test.on) then return k end
end
local function reachPos(b)
  if b.fakeIndex then
    local d = fakeData(b.fakeIndex)
    if not d.px then
      local i = b.fakeIndex
      d.px, d.py = ((i * 7919) % 41) - 20, ((i * 104729) % 41) - 20       -- a made-up spread over 40 x 40 yards
    end
    return d.px, d.py, 0
  end
  local u = b:GetAttribute("unit")
  if not u then return nil end
  return pos(u)            -- (not "u and pos(u)": that keeps only the first of the three values)
end
local function reachAlive(b)
  if b.fakeIndex then return true end
  local u = b:GetAttribute("unit")
  return u and exists(u) and not bool(try(UnitIsDeadOrGhost, u)) and not (S.HAOffline(u))
end
-- party group of a unit: a raid token's index reads it straight (no roster walk per frame)
local function grpOf(u)
  local idx = type(u) == "string" and IsInRaid and IsInRaid() and tonumber(u:match("^raid(%d+)$"))
  if idx and GetRaidRosterInfo then
    local _, _, g = try(GetRaidRosterInfo, idx)
    if type(g) == "number" and not isSecret(g) then return g end
  end
  return subgroupOf(u)
end
-- r66: the party group of a frame's person (test frames: 5 to a group); outside a raid everyone is one party
local function partyOf(b)
  if b.fakeIndex then return ceil(b.fakeIndex / 5) end
  local u = b:GetAttribute("unit")
  if not u then return nil end
  return grpOf(u)
end
-- r66: in the reach of a party heal cast on `center`: same party, within R yards of them. Positions where the
-- game gives them; without: Prayer of Healing falls back to your healing range (as it did), Wild Growth to nothing
local function partyReach(b, center, grp, cx, cy, ci, R2, fallback)
  if b == center then return true end
  if partyOf(b) ~= grp then return false end
  local x, y, i = reachPos(b)
  if cx and x then return i == ci and (x - cx) ^ 2 + (y - cy) ^ 2 <= R2 end
  if not fallback or b.fakeIndex then return false end
  local u = b:GetAttribute("unit")
  return u and inMyRange(u) or false
end
local function glowOf(b)
  local g = b.haReach
  if g then return g end
  local host = b.over or b
  g = { edges = {} }
  g.fill = host:CreateTexture(nil, "OVERLAY", nil, 5); g.fill:SetAllPoints(b)
  for k = 1, 4 do g.edges[k] = host:CreateTexture(nil, "OVERLAY", nil, 6) end
  local e = g.edges
  e[1]:SetPoint("TOPLEFT", b, "TOPLEFT"); e[1]:SetPoint("TOPRIGHT", b, "TOPRIGHT"); e[1]:SetHeight(2)
  e[2]:SetPoint("BOTTOMLEFT", b, "BOTTOMLEFT"); e[2]:SetPoint("BOTTOMRIGHT", b, "BOTTOMRIGHT"); e[2]:SetHeight(2)
  e[3]:SetPoint("TOPLEFT", b, "TOPLEFT"); e[3]:SetPoint("BOTTOMLEFT", b, "BOTTOMLEFT"); e[3]:SetWidth(2)
  e[4]:SetPoint("TOPRIGHT", b, "TOPRIGHT"); e[4]:SetPoint("BOTTOMRIGHT", b, "BOTTOMRIGHT"); e[4]:SetWidth(2)
  g.msg = UI:Text(host, "", "small", "CENTER"); g.msg:SetPoint("CENTER", b, "CENTER", 0, 0)
  b.haReach = g
  return g
end
-- lvl: nil = off, 1 = bright (can be hit / first jump), 2 = dim (second jump only); msg = a note on the frame
local function setGlow(b, lvl, msg)
  local g = b.haReach
  if not lvl and not msg then
    b.haReachLvl = nil
    if g and g.on then g.fill:Hide(); for _, e in ipairs(g.edges) do e:Hide() end; g.msg:Hide(); g.on = false end
    return
  end
  g = glowOf(b)
  g.on = true
  if lvl then
    local a = lvl == 1 and 1 or 0.55
    g.fill:SetColorTexture(0.2, 1, 0.35, lvl == 1 and 0.22 or 0.1); g.fill:Show()
    for _, e in ipairs(g.edges) do e:SetColorTexture(0.25, 1, 0.4, a); e:Show() end
  else
    g.fill:Hide(); for _, e in ipairs(g.edges) do e:Hide() end
  end
  if msg then g.msg:SetText(msg); g.msg:Show() else g.msg:Hide() end
  b.haReachLvl = lvl
end
local function reachFrames()
  local out = {}
  if test.on then
    for i = 1, test.size do local b = test.frames[i]; if b and b:IsShown() then out[#out + 1] = b end end
  else
    for _, b in ipairs(kids) do if b:IsVisible() and b:GetAttribute("unit") then out[#out + 1] = b end end
  end
  return out
end
local function reachClear()
  if not REACH.any then return end
  for _, b in ipairs(kids) do setGlow(b, nil) end
  for _, b in ipairs(test.frames) do setGlow(b, nil) end
  REACH.any = false
end
function S.HealAssistReachTick()
  -- r66: the cheap tests (hover, Shift) first; the spell key (a spellbook look-up) only when they pass
  local hov = REACH.hover
  if not hov or not (IsShiftKeyDown and IsShiftKeyDown()) or not hov:IsVisible() then reachClear() return end
  local key = L().reach and S.HealAssistReachKey()
  if not key then reachClear() return end
  -- the magnifier stands for the frame of the same person
  local frames = reachFrames()
  local center = hov
  if hov.haMag then
    local u = hov:GetAttribute("unit")
    center = nil
    for _, b in ipairs(frames) do if u and b:GetAttribute("unit") == u then center = b end end
    if not center then reachClear() return end
  end
  local lvl = {}
  local note
  if key == "POH" or key == "WG" then
    -- r66: the target's party (raid: their group) within 40 yd (PoH) / reachWG (WG) of the target
    local grp = partyOf(center)
    local cx, cy, ci = reachPos(center)
    local R = key == "POH" and 40 or (tonumber(L().reachWG) or 43.5)
    if not cx and key == "WG" then
      note = "|cffffd100no positions here|r"          -- dungeon / raid: the game hides where people stand
    elseif grp then
      for _, b in ipairs(frames) do
        if reachAlive(b) and partyReach(b, center, grp, cx, cy, ci, R * R, key == "POH") then lvl[b] = 1 end
      end
    end
  else
    local cx, cy, ci = reachPos(center)
    if not cx then
      note = "|cffffd100no positions here|r"          -- dungeon / raid: the game hides where people stand
    else
      local R = tonumber(key == "CH" and L().reachCH or L().reachWG) or 12.5
      local R2 = R * R
      local hops = key == "CH" and max(1, (SPELLS.CH.jumps or 3) - 1) or 1
      local P = {}
      for _, b in ipairs(frames) do
        if reachAlive(b) then local x, y, i = reachPos(b); if x and i == ci then P[b] = { x, y } end end
      end
      lvl[center] = 1
      local frontier = { center }
      if not P[center] then P[center] = { cx, cy } end
      for h = 1, hops do
        local nextF = {}
        for _, a in ipairs(frontier) do
          local pa = P[a]
          for b, pb in pairs(P) do
            if not lvl[b] and (pa[1] - pb[1]) ^ 2 + (pa[2] - pb[2]) ^ 2 <= R2 then
              lvl[b] = (key == "WG" or h == 1) and 1 or 2
              nextF[#nextF + 1] = b
            end
          end
        end
        frontier = nextF
      end
    end
  end
  for _, b in ipairs(frames) do setGlow(b, lvl[b], (b == center) and note or nil) end
  REACH.any = true
end
function S.HealAssistReachLeave(f)
  if f and (REACH.hover == f or (f.haParent and REACH.hover == f.haParent)) then REACH.hover = nil; pcall(S.HealAssistReachTick) end
end
S:On("MODIFIER_STATE_CHANGED", function() if REACH.hover or REACH.any then pcall(S.HealAssistReachTick) end end)
end

function S.HealAssistTooltip(b)
  S.HealAssistReachState.hover = b
  if IsShiftKeyDown and IsShiftKeyDown() then pcall(S.HealAssistReachTick) end     -- display only: never breaks the tooltip
  if b.fakeIndex then
    local d = fakeData(b.fakeIndex)
    GameTooltip_SetDefaultAnchor(GameTooltip, b)
    GameTooltip:AddLine(d.name .. "  |cffff9933(test)|r")
    GameTooltip:AddLine(string.format("Missing %d%%", floor(fakeMiss(d) + 0.5)), 1, 1, 1)
    GameTooltip:AddDoubleLine("Left click", b.fakeKey and rankLabel(b.fakeKey, b.fakeRank) or "|cff777777nothing|r", 0.9, 0.8, 0.5, 1, 1, 1)
    GameTooltip:AddLine("Right click: hit them for 15%", 0.6, 0.6, 0.6)
    GameTooltip:Show()
    return
  end
  local u = b:GetAttribute("unit")
  if not u then return end
  GameTooltip_SetDefaultAnchor(GameTooltip, b)
  pcall(GameTooltip.SetUnit, GameTooltip, u)
  local m = missingPct(u)
  GameTooltip:AddLine(" ")
  GameTooltip:AddLine("HealAssist" .. (m and string.format("  |cffaaaaaamissing %d%%|r", floor(m + 0.5)) or ""), 0.31, 0.82, 0.77)
  local binds = CL().binds
  for _, mod in ipairs(MODS) do for btn = 1, 5 do
    local bk = bindKey(mod, btn)
    local bd = binds[bk]
    if type(bd) == "table" and bd.kind and bd.kind ~= "none" then
      local label = b.haLabel[bk] or "?"
      local extra = ""
      if bd.kind == "smart" and b.haZones and b.haZones[1] and b.haZones[1]:IsShown() then extra = " |cffaaaaaa(on the bar: by where you click)|r" end
      GameTooltip:AddDoubleLine(bindLabel(mod, btn), label .. extra, 0.9, 0.8, 0.5, 1, 1, 1)
    end
  end end
  GameTooltip:Show()
end

---------------------------------------------------------------------------
-- Cast check: after a click, compare the rank we asked for with the rank the game
-- actually cast. If casting by spell ID gives a different rank (newer clients may
-- "upgrade" a low rank ID to your best rank), switch to casting by name (Rank N).
---------------------------------------------------------------------------
local lastClick, lastCast, lastLog
local BTNNUM = { LeftButton = 1, RightButton = 2, MiddleButton = 3, Button4 = 4, Button5 = 5 }
-- spell ID -> key, rank (for every rank we know of)
local function idInfo(id)
  if type(id) ~= "number" or isSecret(id) then return nil end
  -- your spellbook's ranks first (what the game really calls Rank N), the built-in list only as a fallback
  for _, key in ipairs(classKeys()) do
    local R = ranks(key)
    if R then for r, x in pairs(R.byRank) do if x == id then return key, r end end end
  end
  for _, key in ipairs(classKeys()) do
    for r, x in ipairs(SPELLS[key].ids) do if x == id then return key, r end end
  end
end
local function valueInfo(v)
  if isSecret(v) then return nil end
  if type(v) == "number" then return idInfo(v) end
  if type(v) == "string" then
    local name, r = v:match("^(.-)%(Rank (%d+)%)$")
    if name then
      for _, key in ipairs(classKeys()) do if sname(key) == name or SPELLS[key].name == name then return key, tonumber(r) end end
    end
  end
end
-- click log (saved, last 25): what we saw and set on each click, for bug reports
local function raw(v) if v == nil then return "nil" end if isSecret(v) then return "secret" end return tostring(v) end
local function logClick(b, button, mod, n)
  local h = store()
  h.diag = type(h.diag) == "table" and h.diag or {}
  local u = (b.haParent or b):GetAttribute("unit")   -- r72: a zone has no unit of its own (it follows its frame)
  local e = {
    t = date and date("%H:%M:%S") or "", frame = b:GetName() or ("#" .. tostring(b.haIndex)), unit = tostring(u), btn = mod .. n,
    combat = combat() and true or false, type = raw(b:GetAttribute(mod .. "type" .. n)), spell = raw(b:GetAttribute(mod .. "spell" .. n)),
    castBy = L().castBy, broken = S.HealAssistLiveBroken,   -- r66: the old live-rank fields are gone
    badge = raw(b.badge and b.badge:GetText()), curveScale = curveState.scale,
  }
  if u then
    e.hp = raw(try(UnitHealth, u)); e.hpmax = raw(try(UnitHealthMax, u))
    e.pct = raw(UnitHealthPercent and try(UnitHealthPercent, u))
    e.missing = raw(missingPct(u))
    if b.probe then e.probeW = raw(b.probe:GetWidth()); e.fullW = raw(b.full:GetWidth()); e.followW = raw(b.follow and b.follow:GetWidth()) end
    if b.pbar then local okv, v = pcall(b.pbar.GetValue, b.pbar); e.pbarV = okv and raw(v) or "err" end
  end
  table.insert(h.diag, 1, e)
  while #h.diag > 25 do table.remove(h.diag) end
  return e
end
function S.HealAssistNoteClick(b, button)
  local n = BTNNUM[button]
  if not n then return end
  do
    local m0 = (IsShiftKeyDown() and "shift-") or (IsControlKeyDown() and "ctrl-") or (IsAltKeyDown() and "alt-") or ""
    local ok, e = pcall(logClick, b, button, m0, n)
    if ok then lastLog = e end
  end
  local mod = (IsShiftKeyDown() and "shift-") or (IsControlKeyDown() and "ctrl-") or (IsAltKeyDown() and "alt-") or ""
  if (IsShiftKeyDown() and 1 or 0) + (IsControlKeyDown() and 1 or 0) + (IsAltKeyDown() and 1 or 0) > 1 then return end
  if b:GetAttribute(mod .. "type" .. n) ~= "spell" then return end
  local v = b:GetAttribute(mod .. "spell" .. n)
  if isSecret(v) then return end                    -- r66: (no click casts a hidden value since r47)
  local key, r = valueInfo(v)
  if key then lastClick = { key = key, rank = r, t = GetTime(), value = v } end
end
-- WoW Forever's rune spells (Season of Discovery ids) are the base that the trained ranks replace: an event
-- naming the base (or any id the game swaps for another) says nothing about the rank, so it raises no alarm.
-- (The 2026-12-19 "Riptide Rank 1" alarm itself came from the built-in id list calling 1239242 Rank 1.)
local RUNE_BASE = { [408521] = true, [408120] = true, [401859] = true, [402174] = true }
local function rankless(id)
  if RUNE_BASE[id] then return true end
  local get = (C_Spell and C_Spell.GetOverrideSpell) or FindSpellOverrideByID
  if get then
    local ok, o = pcall(get, id)
    if ok and type(o) == "number" and not isSecret(o) and o ~= id and o ~= 0 then return true end
  end
  return false
end
S.HealAssistRankless = rankless
S.HealAssistIdInfo = function(id) return idInfo(id) end
local function onCast(_, unit, a2, a3, a4)
  if unit ~= "player" or not lastClick or GetTime() - lastClick.t > 1.5 then return end
  -- UNIT_SPELLCAST_SENT: unit, target, castGUID, spellID   /   SUCCEEDED: unit, castGUID, spellID
  local id = (type(a4) == "number" and a4) or (type(a3) == "number" and a3) or nil
  if isSecret(id) then return end
  if lastLog and not lastLog.castID then lastLog.castID = id end
  local key, r = idInfo(id)
  if not key or key ~= lastClick.key then return end
  if r ~= lastClick.rank and rankless(id) then return end   -- a base id: wait for the next event, no alarm
  local want = lastClick
  lastClick = nil
  lastCast = { want = want.rank, got = r, key = key, by = L().castBy, t = time() }
  if r == want.rank then return end
  if L().castBy ~= "name" then
    L().castBy = "name"
    if not combat() then S.HAClickAll() end        -- r66: each frame on its own
    S:Print(string.format("HealAssist: you asked for %s Rank %d but the game cast Rank %d - switched to casting by name (\"%s(Rank N)\"). Try again%s.",
      sname(key), want.rank, r, sname(key), combat() and " after this fight" or ""))
    if S.RefreshHealAssist then S:RefreshHealAssist() end
  else
    -- r71 (user: "make these messages silent", spamming clicks on different rank zones): clicking another zone
    -- while a heal is still going out pairs the new click with the earlier cast, so this was mostly a false
    -- alarm. Kept quiet: /healassist check shows the last cast check and how many did not match.
    lastCast.odd = true
    S.HAOddCasts = (S.HAOddCasts or 0) + 1
  end
end
S:On("UNIT_SPELLCAST_SENT", onCast)
-- out of range / out of mana etc. still means the click tried to cast
S:On("UI_ERROR_MESSAGE", function(_, errType, msg)
  pcall(S.HALOS.error, msg)                        -- r53: line of sight
end)
S:On("UNIT_SPELLCAST_SUCCEEDED", function(e, unit, ...)
  if unit ~= "player" then return end               -- r66: everyone's casts fire this; only ours matter
  pcall(S.HALOS.cast, unit)
  return onCast(e, unit, ...)
end)
S:On("UNIT_SPELLCAST_START", function(_, unit) if unit == "player" then pcall(S.HALOS.cast, unit) end end)   -- r53: a heal with a cast time started = in sight
function S.HealAssistLastCast() return lastCast end

---------------------------------------------------------------------------
-- Events
---------------------------------------------------------------------------
refreshRanks = function()
  rankCache = nil
  S.HAResCache = nil                 -- r63: the revive's rank too
  wipe(rwCache); rwAt = nil          -- rank windows follow the ranks in use at once (not next frame)
  dispelCache = nil
  curveState.sig = nil
  -- (applyLayout re-does every frame's clicks and marks - r65: no second pass over them after it)
  if header and not combat() then applyLayout() end
  if S.RefreshHealAssist then S:RefreshHealAssist() end
end
-- r65 (user: "Lagging since last update while druid shape shifting"): a form change fires SPELLS_CHANGED
-- several times without changing a single rank or cure. The spells the frames use are compared; nothing
-- known changed -> nothing is redone.
function S.HARanksSig()
  rankCache = nil; dispelCache = nil
  buildRanks()
  local keys = {}
  for k in pairs(rankCache) do keys[#keys + 1] = tostring(k) end
  table.sort(keys)
  local out = {}
  for _, k in ipairs(keys) do
    local R = rankCache[k]
    local ids = {}
    for _, r in ipairs(R.all or {}) do ids[#ids + 1] = r .. "=" .. tostring(R.byRank[r]) end
    out[#out + 1] = k .. ":" .. table.concat(ids, ",") .. "/" .. table.concat(R.list or {}, ",")
  end
  for _, d in ipairs(dispelButtons()) do out[#out + 1] = "cure:" .. tostring(d.name) .. "=" .. tostring(d.id) .. "/" .. tostring(d.typeList) end
  return table.concat(out, ";")
end
S:On("PLAYER_REGEN_DISABLED", function()
  -- the last moment we may still change clicks (they keep what they cast; nothing depends on health)
  S.HAG.fighting = true                  -- (InCombatLockdown is still false here)
  -- r66: each step on its own: an error in one (the editor closing) can't skip the last click pass below
  local safe = S.HASafe
  if S.HAE.win.on then safe(S.HAE.win.close); S:Print("HealAssist: the editor closed (combat).") end
  pcall(S.HAE.fightChanged)                         -- r55: parts set to show only in / out of a fight
  if not header then return end
  if S.HAG.LM.on then safe(S.HAG.layout, false); S:Print("HealAssist: layout mode closed (combat).") end
  if test.on then safe(S.HealAssistTest, false); S:Print("HealAssist: test mode ended (combat).") end
  safe(S.HAG.preCombat)
  safe(S.HAG.fade, true)
  S.HAClickAll(true)
  if RAID.mag then pcall(updateClicks, RAID.mag, true) end
end)
S:On("PLAYER_REGEN_ENABLED", function()
  S.HAG.fighting = false
  pcall(S.HAE.fightChanged)
  pcall(S.HARD.afterFight)                          -- r55: corners that had to wait for the fight
  pcall(S.HAE.win.afterFight)                       -- r55: editor changes that had to wait
  if not header then return end
  if pending then S.HASafe(applyLayout) end
  S.HASafe(S.HAG.fade, false)
  S.HAClickAll()                                    -- r66: each frame on its own
end)
-- these come in bursts (switching specs fires SPELLS_CHANGED many times): one refresh for all of them
local ranksPending
local timedRanks = S.PerfWrap and S.PerfWrap("HealAssist  spell ranks refresh", function() refreshRanks() end) or function() refreshRanks() end
local function ranksSoon()
  if not C_Timer then refreshRanks() return end
  if ranksPending then return end
  ranksPending = true
  C_Timer.After(0.5, function()
    ranksPending = nil
    local hot = S.HealAssistHotDirty
    local ok, sig = pcall(S.HARanksSig)
    if ok and sig and sig == S.HARanksLast then S.HealAssistHotDirty = hot; return end   -- r65: the same spells as before (a form change)
    if ok then S.HARanksLast = sig end
    timedRanks()
  end)
end
for _, ev in ipairs({ "SPELLS_CHANGED", "LEARNED_SPELL_IN_TAB", "PLAYER_LEVEL_UP" }) do
  S:On(ev, ranksSoon)
end
-- r63: a druid's seeds came or went: Rebirth's rank again (the frames pick it up on their next out-of-combat pass)
S:On("BAG_UPDATE_DELAYED", function() local c = S.HAResCache; if c and c.seeds then S.HAResCache = nil end end)
-- health changes repaint that frame at once (bar + text + combat badge), in and out of combat
local function onHealth(_, u)
  if u == "player" and S.HealAssistSelfBtn and S.HealAssistSelfBtn:IsShown() then
    local me = S.HealAssistSelfBtn
    paintHealth(me, "player")
    if combat() then paintBadges(me, "player", primaryKey(), not bool(try(UnitIsDeadOrGhost, "player"))) end
  end
  local b = u and byUnit[u]
  if not b or not b:IsVisible() or b:GetAttribute("unit") ~= u then return end
  paintHealth(b, u)
  if combat() then
    local st = bool(try(UnitIsDeadOrGhost, u))
    paintBadges(b, u, primaryKey(), not st)
  end
end
for _, ev in ipairs({ "UNIT_HEALTH", "UNIT_HEALTH_FREQUENT", "UNIT_MAXHEALTH", "UNIT_CONNECTION" }) do S:On(ev, onHealth) end
S:On("UNIT_AURA", function(_, u) local b = u and byUnit[u]; if b then b.haDebDirty = true end end)
for _, ev in ipairs({ "PLAYER_ROLES_ASSIGNED", "PARTY_LEADER_CHANGED", "PLAYER_ENTERING_WORLD" }) do
  S:On(ev, function() RAID.roleReset() end)
end
S:On("GROUP_ROSTER_UPDATE", function()
  RAID.roleReset()                                -- who is in which frame / which role may have changed
  S.HALOS.roster()                                -- r53: line-of-sight marks go by unit, which may be someone else now
  if not header then return end
  RAID.check()                                    -- joined / left a raid: raid layout (after combat if needed)
  S.HAG.roster()                                  -- r51: grew past 10 / 20, joined or left: that size's layout
  if not combat() then S.HAClickAll() end          -- r66: each frame on its own
end)
S:Listen("LOGIN", function()
  local c = CL()
  if not L().on then return end
  if classMode() == "off" then
    if not c.offNote then
      c.offNote = true
      S:Print("HealAssist is off on this character: your class has no heals or cures. (Add a spell with " .. CMD .. " spells to use it anyway.)")
    end
    return
  end
  if classMode() == "cure" and not c.cureNote then
    c.cureNote = true
    S:Print("HealAssist: your class has no heals, so the frames are decurse frames - left-click a frame to remove a curse / poison / disease, or use the cure buttons beside it.")
  end
  if combat() then
    local f = CreateFrame("Frame")
    f:RegisterEvent("PLAYER_REGEN_ENABLED")
    f:SetScript("OnEvent", function(self) self:UnregisterAllEvents(); buildFrames() end)
  else buildFrames() end
end)

-- In-combat rank ladder: Shift / Ctrl + left click get two ranks spread over what you know
-- (Alt + left click is reserved for targeting since r45); left click = rank by where you click
-- (the bar's rank areas; outside them your fallback rank - the top rank by default).
-- The badge then shows which click to press for the health you see.
function S.HealAssistLadder(key)
  key = key or primaryKey()
  local R = key and ranks(key)
  if not R or not R.max then S:Print("HealAssist: no known ranks for a rank ladder yet.") return end
  local L0, n = R.list, #R.list
  local function at(f) return L0[max(1, min(n, ceil(n * f)))] end
  local b = CL().binds
  b["|1"] = { kind = "smart", key = key }
  b["shift|1"] = { kind = "rank", key = key, rank = at(1 / 3) }
  b["ctrl|1"] = { kind = "rank", key = key, rank = at(2 / 3) }
  if not combat() then for _, x in ipairs(kids) do x.haMarkSig = nil; x.haZonePre = nil; updateClicks(x) end end
  local c = CL().combat
  local fb = (c == "mid" and R.list[ceil(n / 2)]) or (c == "low" and R.list[1]) or R.max
  S:Print(string.format("HealAssist rank ladder for %s: Shift-Left = Rank %d, Ctrl-Left = Rank %d, Left = rank by where you click on the bar, Rank %d elsewhere (Alt-Left stays Target). The rank marks on the bar show where each step starts (raid frames: letter badges, Raid tab).",
    sname(key), at(1 / 3), at(2 / 3), fb))
  if S.RefreshHealAssist then S:RefreshHealAssist() end
end

---------------------------------------------------------------------------
-- Custom spells: any spell you add (by name, spell ID or dragged from the spellbook)
-- can be bound to clicks and gets rank steps like the built-in heals. Ranks come from
-- your spellbook ("Rank N"); spells without ranks act as one rank. Saved per class.
---------------------------------------------------------------------------
syncCustom = function()
  if not S.db then return end
  customSynced = true
  local cls = myClass()
  for i = #customKeys, 1, -1 do SPELLS[customKeys[i]] = nil; customKeys[i] = nil end
  -- a spell of your own that HealAssist now knows itself (Riptide, Wild Growth since r32): folded
  -- into the built-in one, its clicks moved over, so it doesn't show twice
  local list, c = CL().custom, CL()
  for i = #list, 1, -1 do
    local e = list[i]
    local id, nm = tonumber(e.id), tostring(e.name or ""):lower()
    local into
    for _, k in ipairs(ORDER) do
      local sp = SPELLS[k]
      if sp.class == cls and not into then
        -- r52: a by-name built-in (WoW Forever spell) only takes your copy when it already knows its id
        if sp.name:lower() == nm and not sp.byName then into = k end
        for _, x in ipairs(sp.ids) do if x == id then into = k end end
      end
    end
    if into then
      table.remove(list, i)
      local xk = "X" .. tostring(id)
      for _, bd in pairs(c.binds or {}) do
        if type(bd) == "table" and bd.key == xk then bd.key = into end
      end
      -- r66: the raid hover keys follow too, and the copy's steps move over when the built-in has none yet
      local rl = type(L().raid) == "table" and L().raid.keyList
      for _, row in ipairs(type(rl) == "table" and rl or {}) do if type(row) == "table" and row.spell == xk then row.spell = into end end
      local sp = type(c.spells) == "table" and c.spells
      if sp and type(sp[xk]) == "table" then
        local have = sp[into]
        if type(have) ~= "table" or ((type(have.th) ~= "table" or next(have.th) == nil) and type(have.tank) ~= "table") then sp[into] = sp[xk] end
        sp[xk] = nil
      end
      if S.Print then S:Print("HealAssist: " .. SPELLS[into].name .. " is built in now - your own copy was folded into it (your clicks keep working).") end
    end
  end
  for _, e in ipairs(CL().custom) do
    local id = tonumber(e.id)
    if id then
      local key = "X" .. id
      if not SPELLS[key] then
        SPELLS[key] = { class = cls, name = e.name or spellName(id) or ("Spell " .. id), ids = {}, custom = true, baseID = id }
        customKeys[#customKeys + 1] = key
      end
    end
  end
end
local function findSpell(text)
  text = S.Trim(text or "")
  if text == "" then return nil end
  local n = tonumber(text)
  if n then return spellName(n) and n or nil end
  if C_Spell and C_Spell.GetSpellInfo then
    local t = try(C_Spell.GetSpellInfo, text)
    if type(t) == "table" and t.spellID then return t.spellID end
  end
  -- r66: the 7th return (try() hands back only 5)
  if GetSpellInfo then local ok, _, _, _, _, _, _, id = pcall(GetSpellInfo, text); if ok and type(id) == "number" and not isSecret(id) then return id end end
end
S.HealAssistFindSpell = findSpell                  -- r66: (tests)
local function customChanged()
  S.HealAssistHotDirty = true
  customSynced = false
  rankCache = nil
  curveState.sig = nil
  if S.HealAssistRefreshAll then S.HealAssistRefreshAll() end
  if S.RefreshHealAssist then S:RefreshHealAssist() end
  if S.HealAssistRefreshCustom then S.HealAssistRefreshCustom() end
  -- a class that was off (no heals, no cures) gets its frames once it has a spell
  if L().on and not anchor and not combat() and classMode() ~= "off" then buildFrames() elseif anchor and not combat() then applyLayout() end
end
function S.HealAssistAddSpell(id)
  id = tonumber(id)
  if not id then return false end
  local name = spellName(id)
  if not name then return false end
  for _, e in ipairs(CL().custom) do
    local en = e.name or spellName(e.id)
    if tonumber(e.id) == id or (en and en:lower() == name:lower()) then return false, "already added" end
  end
  for _, k in ipairs(ORDER) do
    if SPELLS[k].class == myClass() and (SPELLS[k].name:lower() == name:lower() or (spellName(SPELLS[k].ids[1]) or ""):lower() == name:lower()) then
      return false, "already built in"
    end
  end
  table.insert(CL().custom, { id = id, name = name })
  customChanged()
  return true
end
function S.HealAssistRemoveSpell(id)
  id = tonumber(id)
  local key = "X" .. tostring(id)
  local list = CL().custom
  for i = #list, 1, -1 do if tonumber(list[i].id) == id then table.remove(list, i) end end
  for _, b in pairs(CL().binds) do if type(b) == "table" and b.key == key then b.kind = "none"; b.key = nil end end
  -- r66: a raid hover key on it casts nothing now (it showed "X<id>")
  local rl = type(L().raid) == "table" and L().raid.keyList
  for _, row in ipairs(type(rl) == "table" and rl or {}) do if type(row) == "table" and row.spell == key then row.spell = "none" end end
  CL().spells[key] = nil
  customChanged()
end

local cwin
function S.HealAssistRefreshCustom()
  if not cwin or not cwin:IsShown() then return end
  -- r66 (user-approved): every spell of your own in a scrolling list, filtered by the search box (by name)
  local all, list = CL().custom, {}
  local q = cwin.find and cwin.find:GetText() or ""
  q = (type(q) == "string" and not isSecret(q)) and q:gsub("^%s+", ""):gsub("%s+$", ""):lower() or ""
  for _, e in ipairs(all) do
    local nm = tostring(e.name or spellName(e.id) or "")
    if q == "" or nm:lower():find(q, 1, true) then list[#list + 1] = e end
  end
  for i = #cwin.rows + 1, #list do cwin.newRow(i) end
  cwin.child:SetHeight(max(10, #list * 28))
  for i, row in ipairs(cwin.rows) do
    local e = list[i]
    if e then
      local key = "X" .. tostring(e.id)
      local R = ranks(key)
      local info = (R and R.max) and (R.unranked and "no ranks" or (#R.list .. " rank" .. (#R.list > 1 and "s" or "") .. " known")) or "|cffff7777not known by you|r"
      row.icon:SetTexture((R and R.icon) or spellIcon(e.id)); row.icon:Show()
      row.text:SetText((e.name or spellName(e.id) or "?") .. "  |cffaaaaaa" .. info .. "|r")
      row.rm.id = e.id; row.rm:Show()
    else
      row.icon:Hide(); row.text:SetText(""); row.rm:Hide()
    end
  end
  cwin.empty:SetText(#all == 0 and "|cff888888No spells added yet.|r" or "|cff888888None of your spells has that in its name.|r")
  cwin.empty:SetShown(#list == 0)
end
function S:ShowHealAssistSpells()
  if not cwin then
    cwin = UI:Window("CC_HealAssistSpells", "HealAssist - your spells", 420, 430)
    local hint = UI:Text(cwin, "|cffaaaaaaAdd any spell to use it in click bindings (any class: Holy Light, Flash Heal, Rejuvenation, Cleanse...). Type its name or spell ID, or drag it here from your spellbook. Its ranks come from your spellbook; \"rank by where you click\" uses its steps on the Ranks tab.|r", "small")
    hint:SetPoint("TOPLEFT", 16, -40); hint:SetWidth(388); hint:SetJustifyH("LEFT")
    local function add(id)
      local ok, why = S.HealAssistAddSpell(id)
      if not ok then UI:Alert(why == "already added" and "That spell is already in your list." or why == "already built in" and "That spell is already built in - pick it straight from the click menus." or "Couldn't find that spell.") end
    end
    local box
    if S.RotKit and S.RotKit.spellBox then
      box = S.RotKit.spellBox(cwin, 280, "Spell name or ID, or drag one here", add)
    else
      box = UI:Edit(cwin, 280, 24, "Spell name or ID", function(_, text) local id = findSpell(text); if id then add(id) else UI:Alert("Couldn't find \"" .. tostring(text) .. "\".") end end)
    end
    box:SetPoint("TOPLEFT", 16, -96)
    local addB = UI:PrimaryButton(cwin, "Add", 80, 24, function()
      local h = box:GetScript("OnEnterPressed"); if h then h(box) end
    end)
    addB:SetPoint("LEFT", box, "RIGHT", 8, 0)
    -- r66: a search box over a scrolling list (was 10 fixed rows: an 11th spell couldn't be seen or removed)
    cwin.find = UI:Edit(cwin, 388, 22, "Search your spells...", function() end)
    cwin.find:SetPoint("TOPLEFT", 16, -130)
    cwin.find:HookScript("OnTextChanged", function() S.HealAssistRefreshCustom() end)
    local sf, child = UI:Scroll(cwin, 412, 254)
    sf:SetPoint("TOPLEFT", 10, -160)
    cwin.scroll, cwin.child = sf, child
    cwin.rows = {}
    function cwin.newRow(i)
      local y = -(i - 1) * 28
      local row = {}
      row.icon = child:CreateTexture(nil, "ARTWORK"); row.icon:SetSize(20, 20); row.icon:SetPoint("TOPLEFT", 8, y - 4)
      row.text = UI:Text(child, "", "normal"); row.text:SetPoint("LEFT", row.icon, "RIGHT", 8, 0); row.text:SetWidth(250); row.text:SetWordWrap(false)
      row.rm = UI:Button(child, "|cffff7777Remove|r", 72, 20, function(self) if self.id then S.HealAssistRemoveSpell(self.id) end end)
      row.rm:SetPoint("TOPRIGHT", child, "TOPRIGHT", -4, y - 2)
      cwin.rows[i] = row
      return row
    end
    cwin.empty = UI:Text(cwin, "|cff888888No spells added yet.|r", "small"); cwin.empty:SetPoint("TOPLEFT", 18, -166)
    cwin:HookScript("OnShow", function() rankCache = nil; S.HealAssistRefreshCustom() end)
  end
  cwin:Show(); cwin:Raise()
  S.HealAssistRefreshCustom()
end

---------------------------------------------------------------------------
-- Settings window
---------------------------------------------------------------------------
local win, panes = nil, {}
local W, H = 600, 680
local KINDS = {
  { value = "none", text = "Nothing" },
  { value = "smart", text = "Rank by where you click" },
  { value = "max", text = "Max rank" },
  { value = "rank", text = "A set rank" },
  { value = "target", text = "Target" },
  { value = "menu", text = "Unit menu" },
  { value = "cure", text = "Cure / cleanse" },
}
-- the click kinds this class can use (no heals: no heal kinds; no cures: no cure kind)
local function kindOptions()
  local mode, hasCure = classMode(), S.HEALASSIST_DISPELS and S.HEALASSIST_DISPELS[myClass()]
  local out = {}
  for _, k in ipairs(KINDS) do
    local heal = k.value == "smart" or k.value == "max" or k.value == "rank"
    if (not heal or mode == "heal") and (k.value ~= "cure" or hasCure) then out[#out + 1] = k end
  end
  return out
end
local function cureOptions()
  local out = {}
  for _, e in ipairs((S.HEALASSIST_DISPELS or {})[myClass()] or {}) do
    local known
    for _, c in ipairs(S.HealAssistDispelButtonsList and S.HealAssistDispelButtonsList() or {}) do if c.base == e.name then known = c end end
    out[#out + 1] = { value = e.name, text = (known and known.name or e.name) .. (known and "" or " |cff777777(not learned)|r") }
  end
  return out
end
local function refreshAll()
  curveState.sig = nil
  if header and not combat() then for _, b in ipairs(kids) do b.haMarkSig = nil; b.haZonePre = nil; updateClicks(b) end end
  if S.HAX and S.HAX.installed then S.HAX.refresh() end      -- r52: other addons' frames too
end
S.HealAssistRefreshAll = function() refreshAll() end
local function spellOptions()
  local out = {}
  for _, k in ipairs(classKeys()) do
    out[#out + 1] = { value = k, text = sname(k) .. (knownKey(k) and "" or " |cff777777(not learned)|r") }
  end
  out[#out + 1] = { value = "__add", text = "|cff55ff55+ Add another spell...|r" }   -- r52: adding your own spells, in reach
  return out
end
S.HealAssistSpellOptions = spellOptions
local function rankOptions(key)
  local out = {}
  local R = ranks(key)
  for r = 1, max(1, topRank(key)) do
    out[#out + 1] = { value = r, text = "Rank " .. r .. ((R and R.byRank[r]) and "" or " |cff777777-|r") }
  end
  return out
end

local function buildClicks(p)
  local hint = UI:Text(p, "|cffaaaaaaPick what each click does on a HealAssist frame. |cffffd100Rank by where you click|r|cffaaaaaa = the health bar is cut into one area per rank (steps on the Ranks tab): click where the green bar ends and that area's rank is cast - also in combat. A spell missing? |cff55ff55+ Add a spell...|r |cffaaaaaa(bottom left).|r", "small")
  hint:SetPoint("TOPLEFT", 14, -6); hint:SetWidth(W - 28); hint:SetJustifyH("LEFT")
  p.hint, p.hintHeal = hint, hint:GetText()
  local sf, child = UI:Scroll(p, W - 16, 320)
  sf:SetPoint("TOPLEFT", 8, -50)
  child:SetHeight(20 * 28 + 8)
  p.rows = {}
  local y = -4
  for _, mod in ipairs(MODS) do for btn = 1, 5 do
    local bk = bindKey(mod, btn)
    local row = { key = bk }
    row.label = UI:Text(child, bindLabel(mod, btn), "small"); row.label:SetPoint("TOPLEFT", 6, y - 6); row.label:SetWidth(100)
    local function cur() local b = CL().binds[bk]; if type(b) ~= "table" then b = { kind = "none" }; CL().binds[bk] = b end return b end
    local function changed() refreshAll(); S:RefreshHealAssist() end
    row.kind = UI:Dropdown(child, 210, kindOptions, "none", function(v)
      local b = cur(); b.kind = v
      if (v == "smart" or v == "max" or v == "rank") and not b.key then b.key = classKeys()[1] end
      if v == "cure" and not b.cure then local o = cureOptions()[1]; b.cure = o and o.value end
      if v == "rank" and not b.rank then b.rank = 1 end
      changed()
    end)
    row.kind:SetPoint("TOPLEFT", 108, y)
    row.spell = UI:Dropdown(child, 150, spellOptions, nil, function(v)
      if v == "__add" then row:Refresh(); S:ShowHealAssistSpells() return end   -- opens "Your spells"; the click stays
      cur().key = v; changed()
    end)
    row.spell:SetPoint("LEFT", row.kind, "RIGHT", 6, 0)
    -- r66: reading the menu's options doesn't make an empty click (16 { kind = "none" } binds were saved)
    row.rank = UI:Dropdown(child, 80, function() local b = CL().binds[bk]; return rankOptions(type(b) == "table" and b.key or nil) end, 1, function(v) cur().rank = v; changed() end)
    row.rank:SetPoint("LEFT", row.spell, "RIGHT", 6, 0)
    row.cure = UI:Dropdown(child, 150, cureOptions, nil, function(v) cur().cure = v; changed() end)
    row.cure:SetPoint("LEFT", row.kind, "RIGHT", 6, 0)
    if RESERVED[bk] then
      -- reserved click: no menus, just what it does
      row.kind:Hide(); row.spell:Hide(); row.rank:Hide(); row.cure:Hide()
      row.fixed = UI:Text(child, "|cffffd100Target them|r |cffaaaaaa(always - reserved, also on a dead person)|r", "small")
      row.fixed:SetPoint("TOPLEFT", 112, y - 6)
    end
    function row:Refresh()
      if RESERVED[bk] then self.kind:Hide(); self.spell:Hide(); self.rank:Hide(); self.cure:Hide() return end
      local b = CL().binds[bk]
      local kind = type(b) == "table" and b.kind or "none"
      self.kind:SetValue(kind)
      local spelly = kind == "smart" or kind == "max" or kind == "rank"
      self.spell:SetShown(spelly); self.rank:SetShown(kind == "rank"); self.cure:SetShown(kind == "cure")
      if kind == "cure" then
        self.cure:SetValue(b.cure)
        for _, o in ipairs(cureOptions()) do if o.value == b.cure then self.cure.text:SetText(o.text) end end
      end
      if spelly then
        self.spell:SetValue(b.key)
        -- r66: no spell picked yet says so (it read "nil (not learned)")
        if b.key == nil then self.spell.text:SetText("|cff777777Pick a spell|r")
        else self.spell.text:SetText(sname(b.key) .. (knownKey(b.key) and "" or " |cff777777(not learned)|r")) end
      end
      if kind == "rank" then self.rank:SetValue(tonumber(b.rank) or 1); self.rank.text:SetText("Rank " .. tostring(b.rank or 1)) end
    end
    p.rows[#p.rows + 1] = row
    y = y - 28
  end end
  local yb = -378
  local cl = UI:Text(p, "Outside the bar areas, cast:", "small"); cl:SetPoint("TOPLEFT", 14, yb - 5)
  p.healLabels = { cl }
  p.combat = UI:Dropdown(p, 150, { { value = "max", text = "The max rank" }, { value = "mid", text = "The middle rank" },
    { value = "low", text = "Rank 1" } }, CL().combat, function(v) CL().combat = v; refreshAll() end)
  p.combat:SetPoint("TOPLEFT", 250, yb)
  UI:Tip(p.combat, "Outside the bar areas", { "What a \"rank by where you click\" click casts when it doesn't land on the health bar's rank areas (the name, the edges), or when the areas are off." })
  -- r68: shorter label (the old one ran past the window's edge)
  p.zones = UI:Check(p, "Rank zones on the bar", L().zones, function(v) L().zones = v; refreshAll() end,
    { "Click where the green bar ends: each part of the bar casts the rank for that health - also in combat.", "Shift / Ctrl / Alt clicks and right clicks still do what you set here (Alt + left click always targets)." })
  p.zones:SetPoint("LEFT", p.combat, "RIGHT", 12, 0)
  yb = yb - 30
  local cb = UI:Text(p, "Cast ranks by:", "small"); cb:SetPoint("TOPLEFT", 14, yb - 5)
  p.healLabels[#p.healLabels + 1] = cb
  p.castBy = UI:Dropdown(p, 200, { { value = "id", text = "Spell ID (default)" }, { value = "name", text = "Name (Rank N)" } }, L().castBy,
    function(v) L().castBy = v; refreshAll() end)
  p.castBy:SetPoint("TOPLEFT", 250, yb)
  UI:Tip(p.castBy, "Cast ranks by", { "Switch to \"Name (Rank N)\" only if a click casts the wrong rank or nothing at all." })
  yb = yb - 32
  local note = UI:Text(p, "|cffff9933Picking the rank|r |cffaaaaaaWoW Forever hides health from addons and locks what a click casts. Two ways that work, also in combat: |cffffd100Rank zones|r|cffaaaaaa - click where the green bar ends and that part of the bar casts the rank for that health; |cffffd100Rank ladder|r|cffaaaaaa - Shift / Ctrl + left click cast set ranks and the marks show where each starts. |cffffd100Alt + left click|r|cffaaaaaa always targets.|r", "small")
  note:SetPoint("TOPLEFT", 14, yb); note:SetWidth(W - 28); note:SetJustifyH("LEFT")
  local lad = UI:Button(p, "Rank ladder", 120, 22, function()
    UI:Confirm("Set Shift / Ctrl + left click to two ranks of your main heal, for picking the rank in combat?\n(Your current Shift / Ctrl + left clicks are replaced. Alt + left click stays Target.)", function() S.HealAssistLadder() end, "Set")
  end, "In combat the game won't let a click change rank by itself. This binds two ranks to Shift / Ctrl + left click (plain left click still casts by where you click on the bar); the rank marks show where each step starts (raid frames can show S / C / L letters - Raid tab).")
  lad:SetPoint("BOTTOMRIGHT", -140, 14)
  local cus = UI:PrimaryButton(p, "+ Add a spell...", 140, 22, function() S:ShowHealAssistSpells() end,
    { "Add any spell that isn't in the menus (any class) - by name, spell ID or dragged from your spellbook.", "It then shows in every spell menu here, with its ranks. Also at the bottom of each spell menu." })
  cus:SetPoint("BOTTOMLEFT", 14, 14)
  p.addSpell = cus
  -- r69: the hover keys (party and raid) live on the Raid page: a way there from the clicks
  local hk = S.HAKeysOK() and UI:Button(p, "Hover keys...", 110, 22, function()
    local rp = win and win.pages and win.pages[5]
    if rp and rp.c_keys and S.HealAssistSearchGo then S.HealAssistSearchGo({ tab = 5, obj = rp.c_keys.label or rp.c_keys }) end
  end, "Keys that cast on the frame under the mouse, in a party and in a raid (Raid page).")
  if hk then hk:SetPoint("BOTTOMLEFT", 168, 14) end      -- r73: only when unlocked
  p.hoverKeys = hk or nil
  local def = UI:Button(p, "Default clicks", 120, 22, function()
    UI:Confirm("Put every click back to the defaults for your class?", function() CL().binds = defaultBinds(myClass()); refreshAll(); S:RefreshHealAssist() end, "Reset")
  end)
  def:SetPoint("BOTTOMRIGHT", -14, 14)
  function p:Refresh()
    local mode = classMode()
    if mode == "cure" then
      self.hint:SetText("|cffffd100Decurse mode:|r |cffaaaaaayour class has no heals, so HealAssist frames are for removing debuffs. |cffffd100Cure / cleanse|r|cffaaaaaa casts the cure you pick on that person. The bar turns the debuff's colour and the right cure button lights up - also in combat.|r")
    elseif mode == "off" then
      self.hint:SetText("|cffff7777HealAssist is off on this character:|r |cffaaaaaayour class has no heals or cures. Add a spell with \"+ Add a spell...\" to use the frames anyway.|r")
    else
      self.hint:SetText(self.hintHeal)
    end
    for _, w in ipairs({ self.combat, self.castBy, self.zones }) do w:SetShown(mode == "heal") end
    if self.healLabels then for _, w in ipairs(self.healLabels) do w:SetShown(mode == "heal") end end
    for _, r in ipairs(self.rows) do r:Refresh() end
    self.combat:SetValue(CL().combat); self.castBy:SetValue(L().castBy)
    self.zones:SetChecked(L().zones and true or false)
  end
end


---------------------------------------------------------------------------
-- Ranks page, visual view: a health bar laid out like the frames (full health on the
-- right, empty on the left). Each rank's step is a tick on the bar with a pin above it;
-- drag a pin left/right to move the step. Coloured bands show which rank each part of
-- the bar casts. Hover the bar to read "missing X% -> Rank N". Right-click a pin = default.
---------------------------------------------------------------------------
local BAND = { { 0.25, 0.75, 0.35 }, { 0.2, 0.55, 0.9 }, { 0.85, 0.65, 0.15 }, { 0.75, 0.3, 0.8 }, { 0.9, 0.4, 0.3 }, { 0.3, 0.8, 0.8 } }
-- clamp a step between its neighbours (steps never go down with rank)
-- (r48: the neighbours are the nearest ranks still in use - a switched-off rank is hidden, so it can't block a pin)
local function clampStep(key, r, v)
  v = max(0, min(100, floor(v + 0.5)))
  local offT = S.HARL.cfg(key).off
  local function isOff(x) return type(offT) == "table" and offT[x] end
  for x = r - 1, 1, -1 do if not isOff(x) then v = max(v, th(key, x)); break end end
  for x = r + 1, topRank(key) do if not isOff(x) then v = min(v, th(key, x)); break end end
  return v
end
local function setStep(key, r, v)
  if not key or not r or combat() then return end   -- r66: steps don't change in a fight (the clicks couldn't follow)
  local v2 = clampStep(key, r, v)
  S.HARL.cfgW(key).th[r] = v2                    -- r57: in the Tanks view: the tank's step
end
S.HealAssistSetStep = setStep
local function buildRankVisual(p, top, height)
  local v = CreateFrame("Frame", nil, p)
  v:SetPoint("TOPLEFT", 14, top); v:SetPoint("TOPRIGHT", -14, top); v:SetHeight(height)
  p.vis = v
  local BW = W - 28 - 40
  local hint = UI:Text(v, "|cffaaaaaaDrag a pin to move that rank's step. The bar looks like a heal frame: full health on the right, empty on the left. Right-click a pin to reset it.|r", "small")
  hint:SetPoint("TOPLEFT", 6, -2); hint:SetWidth(W - 40); hint:SetJustifyH("LEFT")
  -- zoom
  local zl = UI:Text(v, "Show up to:", "small"); zl:SetPoint("TOPLEFT", 6, -38)
  v.zoom = UI:Dropdown(v, 170, { { value = 25, text = "25% missing" }, { value = 50, text = "50% missing" }, { value = 100, text = "100% missing (whole bar)" } }, L().rankRange,
    function(val) L().rankRange = val; p:Refresh() end)
  v.zoom:SetPoint("TOPLEFT", 80, -32)
  -- the bar
  local bar = CreateFrame("Frame", nil, v)
  bar:SetSize(BW, 30); bar:SetPoint("TOPLEFT", 20, -170)
  local bg = bar:CreateTexture(nil, "BACKGROUND"); bg:SetAllPoints(); bg:SetColorTexture(0.06, 0.06, 0.06, 0.95)
  local edge = bar:CreateTexture(nil, "BORDER"); edge:SetPoint("TOPLEFT", -1, 1); edge:SetPoint("BOTTOMRIGHT", 1, -1); edge:SetColorTexture(0, 0, 0, 1)
  bg:SetDrawLayer("BACKGROUND", 1)
  v.bar, v.BW = bar, BW
  v.bands, v.pins = {}, {}
  -- scale under the bar
  v.scale = {}
  for i = 1, 5 do
    local fs = UI:Text(v, "", "small"); fs:SetTextColor(0.6, 0.6, 0.6)
    v.scale[i] = fs
  end
  v.leftLab = UI:Text(v, "", "small"); v.leftLab:SetPoint("TOPLEFT", bar, "BOTTOMLEFT", 0, -22)
  v.rightLab = UI:Text(v, "|cff55ff55full health|r", "small"); v.rightLab:SetPoint("TOPRIGHT", bar, "BOTTOMRIGHT", 0, -22)
  -- hover readout
  v.cursor = bar:CreateTexture(nil, "OVERLAY"); v.cursor:SetWidth(1); v.cursor:SetColorTexture(1, 1, 1, 0.8)
  v.cursor:SetPoint("TOP", bar, "TOPLEFT", 0, 0); v.cursor:SetHeight(30); v.cursor:Hide()
  v.read = UI:Text(v, "", "small"); v.read:SetPoint("TOP", bar, "BOTTOM", 0, -40)
  local range = function() return L().rankRange or 50 end
  -- missing % <-> x on the bar (missing 0 = right edge, missing = range at the left edge)
  function v:XFor(miss) return BW * (1 - min(miss, range()) / range()) end
  function v:MissAt(x) return (1 - max(0, min(BW, x)) / BW) * range() end
  local function cursorX()
    local cx = GetCursorPosition and GetCursorPosition() or 0
    local sc = bar:GetEffectiveScale() or 1
    return cx / sc - (bar:GetLeft() or 0)
  end
  bar:EnableMouse(true)
  bar:SetScript("OnUpdate", function()
    if not bar:IsMouseOver() or v.dragging then if not v.dragging then v.cursor:Hide() end return end
    local x = cursorX()
    local m = floor(v:MissAt(x) + 0.5)
    v.cursor:ClearAllPoints(); v.cursor:SetPoint("TOP", bar, "TOPLEFT", x, 0); v.cursor:Show()
    local r = p.key and pickRank(p.key, m)
    v.read:SetText("Missing " .. m .. "% -> " .. (r and ("|cffffd100Rank " .. r .. "|r") or "|cff777777no cast|r"))
  end)
  bar:SetScript("OnLeave", function() v.cursor:Hide(); v.read:SetText("") end)
  local function pin(i)
    if v.pins[i] then return v.pins[i] end
    local pn = CreateFrame("Button", nil, v)
    pn:SetSize(30, 20)
    pn:RegisterForClicks("LeftButtonUp", "RightButtonUp")
    pn.bg = pn:CreateTexture(nil, "BACKGROUND"); pn.bg:SetAllPoints(); pn.bg:SetColorTexture(0.15, 0.15, 0.15, 1)
    pn.bd = pn:CreateTexture(nil, "BORDER"); pn.bd:SetPoint("TOPLEFT", -1, 1); pn.bd:SetPoint("BOTTOMRIGHT", 1, -1); pn.bd:SetColorTexture(0, 0, 0, 1)
    pn.bg:SetDrawLayer("BACKGROUND", 1)
    pn.text = UI:Text(pn, "", "small"); pn.text:SetPoint("CENTER", 0, 0)
    pn.stem = v:CreateTexture(nil, "ARTWORK"); pn.stem:SetWidth(1)
    pn.tick = bar:CreateTexture(nil, "OVERLAY"); pn.tick:SetSize(2, 30)
    pn.val = UI:Text(v, "", "small")
    -- drag ends on release anywhere: the pin's own OnMouseUp / OnDragStop, or the game's
    -- GLOBAL_MOUSE_UP (the release often happens off the pin when it stopped at a
    -- neighbour / the edge). (r20 polled IsMouseButtonDown - that reads "not held" on
    -- Forever and dropped the pin at once.)
    -- tooltip: shown on hover and kept up to date while dragging
    local function pinTip(self)
      if not GameTooltip or not p.key then return end
      GameTooltip:SetOwner(self, "ANCHOR_TOP")
      local val = th(p.key, self.rank)
      GameTooltip:AddLine("Rank " .. self.rank .. ": " .. val .. "% missing or more", 1, 0.82, 0)
      if v.dragging == self then
        GameTooltip:AddLine("Release to set it.", 0.6, 1, 0.6)
      else
        GameTooltip:AddLine("Drag left/right to move. Right-click: default.", 0.8, 0.8, 0.8)
      end
      self.tipVal = val
      GameTooltip:Show()
    end
    local function stopDrag(self)
      if v.dragging ~= self then return end
      self:SetScript("OnUpdate", nil)
      v.dragging = nil
      refreshAll(); p:Refresh()
      if GameTooltip and GameTooltip.GetOwner and GameTooltip:GetOwner() == self then
        if self:IsMouseOver() then pinTip(self) else GameTooltip:Hide() end
      end
    end
    pn.StopDrag = stopDrag
    pn:SetScript("OnMouseDown", function(self, btn)
      if btn ~= "LeftButton" or not p.key then return end
      -- r66 (user-approved): like the rank chips, the steps refuse in a fight (the marks moved, the clicks couldn't)
      if combat() then S:Print("HealAssist: change ranks after the fight.") return end
      if v.dragging and v.dragging ~= self then v.dragging:StopDrag() end
      v.dragging = self
      pinTip(self)
      self:SetScript("OnUpdate", function()
        if combat() then stopDrag(self) return end   -- r66: a fight started mid-drag: the step stays where it was set
        local m = v:MissAt(cursorX())
        setStep(p.key, self.rank, m)
        v:Layout(true)
        p:RefreshText()
        if th(p.key, self.rank) ~= self.tipVal then pinTip(self) end   -- live % while dragging
      end)
    end)
    pn:SetScript("OnMouseUp", function(self, btn)
      if btn == "RightButton" and p.key and not v.dragging then
        if combat() then S:Print("HealAssist: change ranks after the fight.") return end   -- r66
        S.HARL.cfgW(p.key).th[self.rank] = nil
        refreshAll(); p:Refresh()
        return
      end
      stopDrag(self)
    end)
    pn:SetScript("OnHide", function(self) stopDrag(self) end)
    pn:RegisterForDrag("LeftButton")
    pn:SetScript("OnDragStart", function() end)            -- keeps the mouse captured by the pin
    pn:SetScript("OnDragStop", function(self) stopDrag(self) end)
    pn:SetScript("OnEnter", function(self) if not v.dragging then pinTip(self) end end)
    pn:SetScript("OnLeave", function(self) if GameTooltip and v.dragging ~= self then GameTooltip:Hide() end end)
    v.pins[i] = pn
    return pn
  end
  local function band(i)
    if v.bands[i] then return v.bands[i] end
    local t = bar:CreateTexture(nil, "ARTWORK")
    t.label = UI:Text(v, "", "small")
    v.bands[i] = t
    return t
  end
  -- place everything; dragOnly = skip the scale (cheaper while dragging)
  function v:Layout(dragOnly)
    local key = p.key
    -- never Hide() a pin that stays on screen: hiding the pin being dragged makes the game
    -- drop it (and lose its mouse-up). Only pins past the last rank are hidden.
    local n = key and min(12, topRank(key)) or 0
    for i, pn in ipairs(self.pins) do if i > n then pn:Hide(); pn.stem:Hide(); pn.tick:Hide(); pn.val:Hide() end end
    for _, t in ipairs(self.bands) do t:Hide(); t.label:Hide() end
    if not key then return end
    local R = ranks(key)
    local rg = range()
    -- bands: what each part of the bar casts
    local wins = rankWindows(key)
    local bi = 0
    for _, w in ipairs(wins) do
      local mLo, mHi = (1 - w.hi) * 100, (1 - w.lo) * 100         -- missing range of this window
      if mLo < rg then
        local x1, x2 = self:XFor(min(mHi, rg)), self:XFor(mLo)
        if x2 - x1 >= 1 then
          bi = bi + 1
          local t = band(bi)
          local c = BAND[((w.r - 1) % #BAND) + 1]
          t:ClearAllPoints(); t:SetPoint("TOPLEFT", bar, "TOPLEFT", x1, 0); t:SetSize(x2 - x1, 30)
          t:SetColorTexture(c[1], c[2], c[3], 0.75); t:Show()
          if x2 - x1 >= 22 then t.label:ClearAllPoints(); t.label:SetPoint("CENTER", bar, "LEFT", (x1 + x2) / 2, 0); t.label:SetText("R" .. w.r); t.label:Show() end
        end
      end
    end
    local first = wins[1] and wins[1].hi or 0
    if first < 1 and S.HARL.cfg(key).below == "skip" then
      local mTop = (1 - first) * 100
      local x1 = self:XFor(min(mTop, rg))
      if BW - x1 >= 1 then
        bi = bi + 1
        local t = band(bi)
        t:ClearAllPoints(); t:SetPoint("TOPLEFT", bar, "TOPLEFT", x1, 0); t:SetSize(BW - x1, 30)
        t:SetColorTexture(0.25, 0.25, 0.25, 0.9); t:Show()
        if BW - x1 >= 40 then t.label:ClearAllPoints(); t.label:SetPoint("CENTER", bar, "LEFT", (x1 + BW) / 2, 0); t.label:SetText("|cff999999no cast|r"); t.label:Show() end
      end
    end
    -- pins: two staggered rows so close steps don't overlap
    -- r48: a switched-off rank has no pin at all (user: "it shouldn't show up in the slide bar")
    local lastX = { -100, -100 }
    local cfgOff = S.HARL.cfg(key).off
    for r = 1, n do
     local pn = pin(r)
     pn.rank = r
     if type(cfgOff) == "table" and cfgOff[r] then
      if v.dragging == pn then pn:StopDrag() end
      pn:Hide(); pn.stem:Hide(); pn.tick:Hide(); pn.val:Hide()
     else
      local val = th(key, r)
      local have = R and R.byRank[r]
      local x = self:XFor(val)
      local off = val > rg
      local row = (math.abs(x - lastX[1]) < 34) and 2 or 1
      if row == 2 and math.abs(x - lastX[2]) < 34 then row = 1 end
      lastX[row] = x
      local py = row == 1 and -80 or -112
      pn:ClearAllPoints(); pn:SetPoint("TOP", v, "TOPLEFT", 20 + x, py)
      local c = BAND[((r - 1) % #BAND) + 1]
      if have then pn.bg:SetColorTexture(c[1] * 0.6, c[2] * 0.6, c[3] * 0.6, 1) else pn.bg:SetColorTexture(0.2, 0.2, 0.2, 1) end
      pn.text:SetText((have and "|cffffffff" or "|cff888888") .. "R" .. r .. "|r" .. (off and "<" or ""))
      pn:SetAlpha(off and 0.5 or 1)
      pn:Show()
      -- stem from the pin to the bar, tick on the bar
      pn.stem:ClearAllPoints(); pn.stem:SetPoint("TOP", pn, "BOTTOM", 0, 0); pn.stem:SetPoint("BOTTOM", bar, "TOPLEFT", x, 0)
      pn.stem:SetColorTexture(have and 0.9 or 0.5, have and 0.9 or 0.5, have and 0.9 or 0.5, 0.8); pn.stem:Show()
      pn.tick:ClearAllPoints(); pn.tick:SetPoint("TOP", bar, "TOPLEFT", x, 0); pn.tick:SetColorTexture(1, 1, 1, have and 0.95 or 0.4); pn.tick:Show()
      pn.val:ClearAllPoints(); pn.val:SetPoint("BOTTOM", pn, "TOP", 0, 1); pn.val:SetText(val .. "%"); pn.val:Show()
     end
    end
    if dragOnly then return end
    for i = 1, 5 do
      local m = rg * (i - 1) / 4
      local fs = self.scale[i]
      fs:ClearAllPoints(); fs:SetPoint("TOP", bar, "BOTTOMLEFT", self:XFor(m), -3)
      fs:SetText(floor(m + 0.5) .. "%")
    end
    self.leftLab:SetText(rg >= 100 and "|cffff5555empty|r" or ("|cffaaaaaa" .. rg .. "% missing|r"))
    self.zoom:SetValue(rg)
  end
  v:SetScript("OnHide", function() if v.dragging then v.dragging:StopDrag() end end)
  -- release anywhere on screen
  pcall(v.RegisterEvent, v, "GLOBAL_MOUSE_UP")
  v:SetScript("OnEvent", function(_, ev, btn)
    if ev == "GLOBAL_MOUSE_UP" and v.dragging and (btn == nil or btn == "LeftButton") then v.dragging:StopDrag() end
  end)
  v:Hide()
  return v
end

local function buildRanks(p)
  p.key = nil
  local hint = UI:Text(p, "|cffaaaaaaEach rank's step is where its click area on the health bar starts: a click where the green bar ends casts that area's rank. Switch ranks off below to leave them out (their area goes to the next rank down).|r", "small")
  hint:SetPoint("TOPLEFT", 14, -6); hint:SetWidth(W - 28); hint:SetJustifyH("LEFT")
  p.hint, p.hintAll = hint, hint:GetText()
  local sl = UI:Text(p, "Spell:", "small"); sl:SetPoint("TOPLEFT", 14, -52)
  p.spell = UI:Dropdown(p, 220, spellOptions, nil, function(v)
    if v == "__add" then p:Refresh(); S:ShowHealAssistSpells() return end   -- r52: the spell shown stays
    p.key = v; p:Refresh()
  end)
  p.spell:SetPoint("TOPLEFT", 60, -46)
  p.icon = p:CreateTexture(nil, "ARTWORK"); p.icon:SetSize(22, 22); p.icon:SetPoint("LEFT", p.spell, "RIGHT", 8, 0)
  -- r57: Everyone's steps, or the tanks' own (used on tanks' frames)
  local vl = UI:Text(p, "Steps for:", "small"); vl:SetPoint("TOPLEFT", 330, -52)
  p.view = UI:Dropdown(p, 130, { { value = "all", text = "Everyone" }, { value = "tank", text = "Tanks" } }, "all", function(v)
    S.HARL.view = (v == "tank") and "tank" or false
    p:Refresh()
    if test.on then for _, b in pairs(test.frames) do b.haMarkSig = nil end end
  end)
  p.view:SetPoint("TOPLEFT", 398, -46)
  p:HookScript("OnHide", function() S.HARL.view = false; p.view:SetValue("all") end)
  -- the steps are set only by dragging the pins on the bar
  buildRankVisual(p, -80, 320)
  local yb = -408
  -- r47: switch ranks on / off (user: "only use 3, 5 and 8")
  local ul = UI:Text(p, "Use ranks:", "small"); ul:SetPoint("TOPLEFT", 14, yb - 4)
  p.chips = {}
  for r = 1, 12 do
    local c = CreateFrame("Button", nil, p)
    c:SetSize(36, 20); c:SetPoint("TOPLEFT", 100 + (r - 1) * 40, yb)
    c.bg = c:CreateTexture(nil, "BACKGROUND"); c.bg:SetAllPoints()
    c.text = UI:Text(c, "R" .. r, "small"); c.text:SetPoint("CENTER", 0, 0)
    c.rank = r
    c:SetScript("OnClick", function(self)
      local ok, why = S.HealAssistToggleRank(p.key, self.rank)
      if not ok and why == "last" then S:Print("HealAssist: keep at least one rank of " .. sname(p.key) .. " on.")
      elseif not ok and why == "combat" then S:Print("HealAssist: change ranks after the fight.") end
      p:Refresh()
      if GameTooltip and GameTooltip.GetOwner and GameTooltip:GetOwner() == self and self:GetScript("OnEnter") then self:GetScript("OnEnter")(self) end
    end)
    c:SetScript("OnEnter", function(self)
      if not GameTooltip or not p.key then return end
      GameTooltip:SetOwner(self, "ANCHOR_TOP")
      local R = ranks(p.key)
      local offT = S.HARL.cfg(p.key).off
      if not (R and R.byRank[self.rank]) then GameTooltip:AddLine("Rank " .. self.rank .. ": not learned", 0.7, 0.7, 0.7)
      elseif type(offT) == "table" and offT[self.rank] then GameTooltip:AddLine("Rank " .. self.rank .. ": off", 1, 0.5, 0.5); GameTooltip:AddLine("Click to use it again.", 0.8, 0.8, 0.8)
      else GameTooltip:AddLine("Rank " .. self.rank .. ": used", 0.4, 1, 0.4); GameTooltip:AddLine("Click to switch it off: its part of the bar goes to the next rank down, and rank picks skip it.", 0.8, 0.8, 0.8, true) end
      GameTooltip:Show()
    end)
    c:SetScript("OnLeave", function() if GameTooltip then GameTooltip:Hide() end end)
    p.chips[r] = c
  end
  function p:RefreshChips()
    local key = self.key
    local R = key and ranks(key)
    local n = key and min(12, topRank(key)) or 0
    local offT = key and S.HARL.cfg(key).off
    for r, c in ipairs(self.chips) do
      if r > n then c:Hide() else
        c:Show()
        local known = R and R.byRank[r]
        local off = type(offT) == "table" and offT[r]
        local col = BAND[((r - 1) % #BAND) + 1]
        if known and not off then c.bg:SetColorTexture(col[1] * 0.7, col[2] * 0.7, col[3] * 0.7, 1); c.text:SetText("|cffffffffR" .. r .. "|r")
        elseif known then c.bg:SetColorTexture(0.12, 0.12, 0.12, 1); c.text:SetText("|cff777777R" .. r .. "|r")
        else c.bg:SetColorTexture(0.06, 0.06, 0.06, 0.8); c.text:SetText("|cff444444R" .. r .. "|r") end
        c.isOff = off and true or false
      end
    end
  end
  yb = yb - 34
  local bl = UI:Text(p, "Missing less than the first step:", "small"); bl:SetPoint("TOPLEFT", 14, yb - 5)
  p.below = UI:Dropdown(p, 200, { { value = "low", text = "Cast the lowest rank" }, { value = "skip", text = "Don't cast" } }, "low",
    function(v)
      if combat() then S:Print("HealAssist: change ranks after the fight."); p:Refresh() return end   -- r66: as the rank chips
      if p.key then S.HARL.cfgW(p.key).below = v; refreshAll(); p:Refresh() end
    end)
  p.below:SetPoint("TOPLEFT", 230, yb)
  yb = yb - 30
  p.example = UI:Text(p, "", "small"); p.example:SetPoint("TOPLEFT", 14, yb); p.example:SetWidth(W - 28); p.example:SetJustifyH("LEFT")
  -- r57: who counts as a tank (shown in the Tanks view)
  local tk = CreateFrame("Frame", nil, p)
  tk:SetPoint("TOPLEFT", 0, yb - 34); tk:SetSize(W, 96)
  p.tank = tk
  local tl = UI:Text(tk, "Always a tank:", "small"); tl:SetPoint("TOPLEFT", 14, -5)
  local function addTank(name, u)
    local k = S.HARL.mark(name, true, u)
    if not k then S:Print("HealAssist: type a name first.") return end
    p.tankEdit:SetText(""); p.tankEdit:ClearFocus()
    refreshAll(); p:Refresh()
  end
  p.tankEdit = UI:Edit(tk, 130, 24, "Name", function(_, t) addTank(t) end)
  p.tankEdit:SetPoint("TOPLEFT", 108, 0)
  p.tankAdd = UI:Button(tk, "Add", 56, 24, function() addTank(p.tankEdit:GetText()) end)
  p.tankAdd:SetPoint("TOPLEFT", 244, 0)
  p.tankTarget = UI:Button(tk, "Add my target", 110, 24, function()
    local k = exists("target") and bool(try(UnitIsPlayer, "target")) and S.HARL.unitKey("target")
    if not k then S:Print("HealAssist: target a player first.") return end
    addTank(k, "target")
  end)
  p.tankTarget:SetPoint("TOPLEFT", 306, 0)
  p.tankDrop = UI:Dropdown(tk, 150, function()
    local o = {}
    for _, n in ipairs(S.HARL.names()) do o[#o + 1] = { value = n, text = n } end
    if #o == 0 then o[1] = { value = "", text = "(nobody yet)" } end
    return o
  end, nil, function(v)
    if v ~= "" then S.HARL.mark(v, false); refreshAll() end
    p:Refresh()
  end)
  p.tankDrop:SetPoint("TOPLEFT", 424, 0)
  p.tankList = UI:Text(tk, "", "small"); p.tankList:SetPoint("TOPLEFT", 14, -32); p.tankList:SetWidth(W - 28); p.tankList:SetJustifyH("LEFT")
  p.tankReset = UI:Button(tk, "Use Everyone's steps again", 200, 22, function()
    if not p.key then return end
    if combat() then S:Print("HealAssist: after this fight.") return end
    S.HARL.reset(p.key); refreshAll(); p:Refresh()
  end, "Drops this spell's tank steps: tanks get Everyone's steps again (the next change here makes a new copy).")
  p.tankReset:SetPoint("TOPLEFT", 14, -64)
  function p:Refresh()
    local keys = classKeys()
    if not self.key or not SPELLS[self.key] or SPELLS[self.key].class ~= myClass() then self.key = primaryKey() or keys[1] end
    local key = self.key
    self.vis:Show()
    if not key then self.spell:SetValue(nil); self.spell.text:SetText("|cff777777No healing spells for your class|r"); self.example:SetText(""); self.vis:Layout(); self:RefreshChips(); self:RefreshTank(); return end
    self.spell:SetValue(key)
    self.spell.text:SetText(sname(key) .. (knownKey(key) and "" or " |cff777777(not learned)|r"))
    local R = ranks(key)
    self.icon:SetTexture((R and R.icon) or spellIcon(SPELLS[key].ids[1]))
    self.vis:Layout()
    self:RefreshChips()
    self.below:SetValue(S.HARL.cfg(key).below)
    self:RefreshText()
    self:RefreshTank()
  end
  function p:RefreshTank()
    local tankView = S.HARL.view == "tank"
    self.view:SetValue(tankView and "tank" or "all")
    self.tank:SetShown(tankView)
    if tankView then
      local own = self.key and S.HARL.has(self.key)
      self.hint:SetText("|cff4d99ffTank steps|r|cffaaaaaa: used on tanks (tank role, raid Main Tank, or your list below); their rank marks show blue. "
        .. (own and "This spell has its own tank steps." or "Same as Everyone's until you change something here.") .. "|r")
      local names = S.HARL.names()
      local shown = {}
      for i = 1, min(8, #names) do shown[i] = names[i] end
      local more = (#names > 8) and (" |cff777777and " .. (#names - 8) .. " more|r") or ""
      self.tankList:SetText(#names > 0 and ("|cffaaaaaaYour list:|r " .. table.concat(shown, ", ") .. more)
        or "|cff777777Nobody on your list yet. Tank roles and the raid's Main Tank count by themselves.|r")
      self.tankDrop:SetValue(nil); self.tankDrop.text:SetText("Remove a name...")
      self.tankReset:SetShown(own and true or false)
    else
      self.hint:SetText(self.hintAll)
    end
  end
  function p:RefreshText()
    local key = self.key
    if not key then return end
    -- examples
    local ex = {}
    for _, m in ipairs({ 3, 8, 12, 18, 25, 40 }) do
      local r = pickRank(key, m)
      ex[#ex + 1] = m .. "% -> " .. (r and ("|cffffd100R" .. r .. "|r") or "|cff777777none|r")
    end
    self.example:SetText("|cffaaaaaaA click where the bar shows this much missing casts:|r  " .. table.concat(ex, "   "))
  end
end

local function buildLook(p)
  local y = -10
  local function chk(label, key, tip, after)
    local c = UI:Check(p, label, L()[key], function(v) L()[key] = v; if after then after(v) end; applyLayout(); refreshAll() end, tip)
    c:SetPoint("TOPLEFT", 16, y); y = y - 26
    return c
  end
  p.checks = {}
  p.checks.on = chk("Show the HealAssist frames", "on", nil, function(v) if v and not anchor then if combat() then S:Print("HealAssist: the frames appear after combat.") elseif classMode() == "off" then S.HAOffLine() else buildFrames() end end end)
  -- r52: HealAssist clicks + rank areas on EllesmereUI's raid frames (r64, user: "Unmark ellesmere mode as experimental")
  p.eui = UI:Check(p, "Use on EllesmereUI's frames", L().eui, function(v)
    if combat() then S:Print("HealAssist: after this fight."); p.eui:SetChecked(L().eui and true or false) return end
    S.HAX.set(v); p.eui:SetChecked(L().eui and true or false)
  end, { "Your HealAssist clicks (spells, ranks, rank areas on the bar, rank marks, target / menu, revive) on EllesmereUI's raid and party frames.",
    "EllesmereUI's own click-casting must be off. Untick \"Show the HealAssist frames\" to use only theirs.", "Their frames keep their own look and get your cure buttons too (beside them or in the corner of their bar: Auras tab); timers and the magnifier stay on HealAssist's frames.",
    "Other raid frame addons that hand their frames to click-casters (the way Clique works) get them too." })
  p.eui:SetPoint("TOPLEFT", 300, y + 26)
  p.layoutBtn = UI:Button(p, "Layout mode...", 150, 22, function() if not combat() and win then win:Hide() end; S.HAG.layout(true) end,
    { "Move the frames: a block for the party, or one per raid group, on a grid.", "Ctrl or Shift + click picks several blocks to drag together. The 5, 10, 20 and 40 sizes each keep their own layout.", CMD .. " layout" })
  p.layoutBtn:SetPoint("TOPLEFT", 16, y)
  -- r55 (B-18): the editor
  p.editBtn = UI:Button(p, "Edit the look...", 120, 22, function() if not combat() and win then win:Hide() end; S.HAE.win.open() end,
    { "Every part of the frames: click it in a big preview, drag it, size it, fade it, hide it, colour it, show it only in or out of a fight.", "It changes on every frame at once.", CMD .. " edit" })
  p.editBtn:SetPoint("TOPLEFT", 172, y); y = y - 26
  p.checks.deadRes = UI:Check(p, "Click a dead person to revive", L().deadRes, function(v) L().deadRes = v; refreshAll() end,
    "Any click on a dead person's frame casts your revive (Ancestral Spirit, Resurrection, Redemption or Rebirth) - any button, any modifier, also in combat.")
  p.checks.deadRes:SetPoint("TOPLEFT", 300, y + 26)
  p.checks.solo = chk("Show my own frame when I'm not in a group", "solo")
  p.checks.selfTest = chk("Test frame for me (always shown, also in a group)", "selfTest",
    "An extra frame for yourself, left of the group, marked TEST - heal yourself to try your clicks and ranks. " .. CMD .. " test")
  p.checks.classColor = chk("Class colours", "classColor")
  p.checks.roles = UI:Check(p, "Role icons (top left)", L().roles, function(v) L().roles = v; applyLayout(); refreshAll(); if test.on then placeTest() end end,
    "Tank, healer or damage icon in the top-left corner of each frame (the group finder or raid role; in a raid without roles: main tank / main assist). Heal-over-time icons in that corner move over to make room.")
  p.checks.roles:SetPoint("TOPLEFT", 300, y + 26)
  p.checks.marks = chk("Rank marks on the health bar", "marks", "A small tick on the top edge where each rank's step starts: once the bar ends left of a tick, that rank is earned.")
  p.checks.markNums = chk("Rank numbers under the marks", "markNums")
  -- r48: group-heal reach glow
  p.checks.reach = UI:Check(p, "Shift: show group heal reach", L().reach, function(v) L().reach = v; S.HealAssistReachTick() end,
    { "Hold Shift with the mouse over a frame: everyone your group heal could hit from that person glows green - also in combat.",
      "Chain Heal: bright = first jump, dim = second jump. Wild Growth and Prayer of Healing: that person's party (in a raid, their group) within reach of them - 40 yards for Prayer of Healing.",
      "Positions come from the game only in the open world (not in dungeons or raids): there Chain Heal and Wild Growth can't show it, and Prayer of Healing lights their party members in your healing range." })
  p.checks.reach:SetPoint("TOPLEFT", 300, y + 52)
  p.reachYd = UI:Slider(p, 270, "Jump / reach (yards)", 5, 45, 0.5, 12.5, function(v)   -- r66: up to 45 (Wild Growth 43.5)
    local k = S.HealAssistReachKey and S.HealAssistReachKey()
    if k == "WG" then L().reachWG = v else L().reachCH = v end
  end, function(v) return string.format("%.1f", v) end)
  p.reachYd:SetPoint("TOPLEFT", 300, y + 24)
  p.checks.rangeFade = chk("Fade people out of range or line of sight", "rangeFade", { "Faded with the strength set by \"Out of range / line of sight opacity\" below. HealAssist's own frames only.",
    "Line of sight: the game doesn't tell addons, so a heal you click that fails with \"not in line of sight\" at once marks that person for a few seconds." })
  p.checks.rangeText = UI:Check(p, "Red OOR / LOS text in the middle", L().rangeText ~= false, function(v) L().rangeText = v end,
    "OOR = out of range, LOS = out of line of sight - on a faded frame, so you know which it is.")
  p.checks.rangeText:SetPoint("TOPLEFT", 300, y + 26)
  y = y - 6
  local function sld(label, key, lo, hi, step, fmt)
    local s = UI:Slider(p, W - 40, label, lo, hi, step, L()[key], function(v) L()[key] = v; S.HALaySoon() end, fmt)
    s:SetPoint("TOPLEFT", 16, y); y = y - 28
    return s
  end
  p.sliders = {
    w = sld("Width", "w", 50, 200, 1), h = sld("Height", "h", 20, 80, 1), perCol = sld("People per column / row", "perCol", 1, 10, 1),
    spacing = sld("Spacing", "spacing", 0, 20, 1), scale = sld("Scale", "scale", 0.5, 2, 0.05, function(v) return string.format("%.2f", v) end),
    rangeAlpha = sld("Out of range / line of sight opacity", "rangeAlpha", 0.1, 1, 0.05, function(v) return floor(v * 100 + 0.5) .. "%" end),
  }
  -- role icon size: the heal-over-time row in the top left moves with it, so its frames are refreshed too
  p.sliders.roleSize = UI:Slider(p, W - 40, "Role icon size", 8, 28, 1, L().roleSize, function(v)
    L().roleSize = v
    S.HALaySoon(function() refreshAll(); if test.on then placeTest() end end)   -- r66: 0.3 s after the last move
  end)
  p.sliders.roleSize:SetPoint("TOPLEFT", 16, y); y = y - 28
  -- r55 (B-18): round corners for the frames' boxes, bars and icons; CollectiveUI's number wins when it sets one
  p.round = UI:Slider(p, W - 40, "Corner roundness", 0, 12, 1, (S.HARD.value()), function(v)
    local cur, hub = S.HARD.value()
    if hub then p.round:SetValue(cur) return end       -- CollectiveUI's number is the one used: the slider shows it
    L().round = v; S.HARD.all()
  end)
  p.round:SetPoint("TOPLEFT", 16, y); y = y - 28
  local ol = UI:Text(p, "Layout:", "small"); ol:SetPoint("TOPLEFT", 16, y - 5)
  p.orient = UI:Dropdown(p, 140, { { value = "cols", text = "Columns (down)" }, { value = "rows", text = "Rows (across)" } }, L().orient,
    function(v) L().orient = v; applyLayout(); if S.HAG.LM.on then S.HAG.LM.refresh() end end)
  p.orient:SetPoint("TOPLEFT", 152, y)
  -- r51: tanks first, healers last
  local so = UI:Text(p, "Sort:", "small"); so:SetPoint("TOPLEFT", 304, y - 5)
  p.sort = UI:Dropdown(p, 220, { { value = "group", text = "Tanks top, healers bottom" }, { value = "raid", text = "Same, whole raid in one list" }, { value = "off", text = "Off (group order)" } }, S.HAG.sortMode(),
    function(v) L().sortScope = v; applyLayout(); if S.HAG.LM.on then S.HAG.LM.refresh() end; p:Refresh() end)
  p.sort:SetPoint("TOPLEFT", 350, y)
  UI:Tip(p.sort, "Sort", { "Tanks top, healers bottom: inside every group (in a raid each group is its own block you can move).",
    "Whole raid in one list: everyone in one block, sorted by role - groups can't be moved one by one then.", "Off: the game's group order." })
  y = y - 30
  local hl = UI:Text(p, "Health text:", "small"); hl:SetPoint("TOPLEFT", 16, y - 5)
  p.htext = UI:Dropdown(p, 140, { { value = "percent", text = "Percent (87%)" }, { value = "deficit", text = "Missing (-1.2k)" },
    { value = "current", text = "Current health" }, { value = "none", text = "None" } }, L().healthText,
    function(v) L().healthText = v end)
  p.htext:SetPoint("TOPLEFT", 152, y)
  -- r51: out of combat
  local oc = UI:Text(p, "Out of combat:", "small"); oc:SetPoint("TOPLEFT", 304, y - 5)
  p.ooc = UI:Dropdown(p, 150, { { value = "off", text = "Show" }, { value = "fade", text = "Fade" }, { value = "hide", text = "Hide" } }, L().combatVis,
    function(v) L().combatVis = v; applyLayout() end)
  p.ooc:SetPoint("TOPLEFT", 400, y)
  UI:Tip(p.ooc, "Out of combat", { "Show: always there. Fade: see-through until a fight starts. Hide: the frames only come up in combat.", "In combat they're always fully shown." })
  y = y - 30
  p.test = UI:PrimaryButton(p, "Test mode", 130, 24, function() S.HealAssistTest() end,
    "A made-up group whose health changes on its own: watch the marks and text follow your settings live. Left-click a test frame to heal it with the shown rank, right-click to hit it.")
  p.test:SetPoint("BOTTOMLEFT", 14, 14)
  local sz = UI:Text(p, "Group size:", "small"); sz:SetPoint("LEFT", p.test, "RIGHT", 14, 0)
  p.tsize = UI:Dropdown(p, 90, { { value = 5, text = "5" }, { value = 10, text = "10" }, { value = 25, text = "25" }, { value = 40, text = "40" } }, 5,
    function(v) S.HealAssistTest(test.on, v) end)
  p.tsize:SetPoint("LEFT", sz, "RIGHT", 8, 0)
  function p:Refresh()
    for k, c in pairs(self.checks) do c:SetChecked(L()[k] and true or false) end
    self.eui:SetChecked(L().eui and true or false)
    for k, s in pairs(self.sliders) do s:SetValue(L()[k]) end
    self.orient:SetValue(L().orient); self.htext:SetValue(L().healthText)
    self.sort:SetValue(S.HAG.sortMode()); self.ooc:SetValue(L().combatVis or "off")
    local rk = S.HealAssistReachKey and S.HealAssistReachKey()
    self.reachYd:SetShown(rk == "CH" or rk == "WG")
    if rk == "WG" then self.reachYd:SetValue(L().reachWG) else self.reachYd:SetValue(L().reachCH) end
    if self.reachYd.label then self.reachYd.label:SetText(rk == "WG" and "Wild Growth reach (yd)" or "Chain Heal jump (yd)") end
    self.test:SetText(test.on and "Stop test mode" or "Test mode"); self.tsize:SetValue(test.size)
    local rv, hub = S.HARD.value()
    self.round:SetValue(rv)
    if self.round.label then self.round.label:SetText(hub and "Roundness |cffaaaaaa(CollectiveUI)|r" or "Corner roundness") end
  end
end

local function buildDispels(p)
  -- r66 (user-approved layout): a short hint, two cards ("Cures and debuffs", "Timers and debuff icons"),
  -- controls two to a row, and one status line with a coloured dot each (the full texts in its tooltip).
  -- Every setting, key and callback is the one it was; old labels stay findable through the search (haSearch).
  local y = -10
  local hint = UI:Text(p, "|cffaaaaaaCure buttons sit beside every bar and work in combat. The game draws debuffs, timers and the button glow for you.|r", "small")
  hint:SetPoint("TOPLEFT", 14, y); hint:SetWidth(W - 28); hint:SetJustifyH("LEFT")
  y = y - 30
  local LKc = S.HALook
  local function card(top, title)
    local f = CreateFrame("Frame", nil, p)
    f:SetPoint("TOPLEFT", 8, top); f:SetPoint("RIGHT", p, "RIGHT", -8, 0)
    if LKc and LKc.Panel then pcall(LKc.Panel, f, "card") end      -- Questicus' card (standalone); plain in Command Center
    local t = UI:Text(f, "|cffffd100" .. title .. "|r", "normal"); t:SetPoint("TOPLEFT", 10, -8)
    f.title = t
    return f
  end
  local HALF = floor((W - 56) / 2)                -- two controls side by side in a card
  local X2 = 18 + HALF + 12
  ------------------------------------------------------------------ card 1
  local c1 = card(y, "Cures and debuffs")
  p.card1 = c1
  local cy = -32
  local pl = UI:Text(c1, "Cure buttons:", "small"); pl:SetPoint("TOPLEFT", 10, cy - 5)
  p.pos = UI:Dropdown(c1, 200, { { value = "right", text = "Outside, after the bar" }, { value = "left", text = "Outside, before the bar" }, { value = "off", text = "Off" } }, L().dispel,
    function(v) L().dispel = v; applyLayout(); refreshAll(); if test.on then placeTest() end end)
  p.pos:SetPoint("TOPLEFT", 134, cy); cy = cy - 30
  -- r57 / r58: cure buttons on EllesmereUI's frames, a style for each group size
  local el = UI:Text(c1, "On EllesmereUI:", "small"); el:SetPoint("TOPLEFT", 10, cy - 5)
  p.euiBy = {}
  local SZ = { { "5", "Party" }, { "10", "10" }, { "20", "20" }, { "40", "40" } }
  for i, e in ipairs(SZ) do
    local d = UI:Dropdown(c1, 104, { { value = "beside", text = e[2] .. ": Beside" }, { value = "edge", text = e[2] .. ": Edge" }, { value = "off", text = e[2] .. ": Off" } }, nil,
      function(v)
        if combat() then S:Print("HealAssist: after this fight."); p:Refresh() return end
        local l = L()
        if type(l.euiCureBy) ~= "table" then l.euiCureBy = {} end
        l.euiCureBy[e[1]] = v; refreshAll()
      end)
    d:SetPoint("TOPLEFT", 134 + (i - 1) * 108, cy)
    UI:Tip(d, "Cure buttons on EllesmereUI's frames - " .. (e[1] == "5" and "solo or party" or ("raid of up to " .. e[1])), { "With \"Use on EllesmereUI's frames\" on (Frames tab). Each group size keeps its own choice.",
      "Beside: the same buttons as on HealAssist's frames, beside theirs.", "Edge: the cure icons sit inside the bottom-right corner of their health bar, and their frame lights up in the debuff's colour like HealAssist's frames do. That corner casts the cure, not a heal.",
      "Off: no cure buttons on their frames.", "They follow the person when EllesmereUI moves people around, also in a fight." })
    p.euiBy[e[1]] = d
  end
  cy = cy - 34
  p.size = UI:Slider(c1, HALF, "Button size (max)", 10, 30, 1, L().dispelSize, function(v) L().dispelSize = v; applyLayout(); refreshAll(); if test.on then placeTest() end end)
  p.size:SetPoint("TOPLEFT", 10, cy)
  p.idle = UI:Slider(c1, HALF, "When not needed", 0, 1, 0.05, L().dispelIdle, function(v) L().dispelIdle = v end, function(v) return floor(v * 100 + 0.5) .. "%" end)
  p.idle:SetPoint("TOPLEFT", X2, cy); p.idle.haSearch = "Button when not needed"
  UI:Tip(p.idle, "Button when not needed", { "How visible a cure button is while that person has nothing it can cure." })
  cy = cy - 34
  local col = 0
  local function chk(label, key, tip, old)
    local c = UI:Check(c1, label, L()[key], function(v) L()[key] = v end, tip or old)
    c:SetPoint("TOPLEFT", col == 0 and 10 or X2, cy)
    c.haSearch = old                                  -- the old, longer label: still found by the search
    if col == 1 then cy = cy - 26 end
    col = 1 - col
    return c
  end
  p.c1 = chk("Colour the bar", "dispelColor", { "Colour the bar for a debuff", "Poison green, curse purple, disease brown, magic blue." }, "Colour the bar for a debuff")
  p.c2 = chk("Write the type", "dispelText", { "Write the debuff type on the bar" }, "Write the debuff type on the bar")
  p.c3 = chk("Only mine to remove", "dispelMine", { "Only debuffs my class can remove" }, "Only debuffs my class can remove")
  p.c4 = chk("Game draws debuffs", "dispelEngine",
    { "Let the game draw debuffs (works in combat)",
      "A button for each cure your class knows sits beside every bar - click it to cure that person (works in combat). Out of combat the button you need lights up and the bar shows the debuff's colour and name.",
      "With this on, the game itself does the colouring, the type name and the button glow - also in combat (WoW Forever hides debuffs from addon code, but not from its own aura containers): Blizzard's aura containers tint the bar, write the type and light the right cure button.",
      "Off: HealAssist reads debuffs itself (out of combat only)." }, "Let the game draw debuffs (works in combat)")
  p.wash = UI:Slider(c1, W - 56, "Bar tint strength", 0, 1, 0.05, L().dispelWash, function(v) L().dispelWash = v; refreshAll() end, function(v) return floor(v * 100 + 0.5) .. "%" end)
  UI:Tip(p.wash, "Bar tint strength", { "How strongly a debuff tints the whole health bar. Low = you can still see the health through it; the coloured border around the bar shows the type (when the game draws debuffs). 0% = border only." })
  p.wash:SetPoint("TOPLEFT", 10, cy); cy = cy - 34
  -- your cures: one line of small icon + name chips
  p.list = UI:Text(c1, "", "small"); p.list:SetPoint("TOPLEFT", 10, cy); p.list:SetWidth(W - 56); p.list:SetJustifyH("LEFT")
  cy = cy - 30                                        -- (room for 2 lines)
  c1:SetHeight(-cy + 6)
  y = y + cy - 6 - 8
  ------------------------------------------------------------------ card 2
  local c2 = card(y, "Timers and debuff icons")
  p.card2 = c2
  cy = -32
  local function hotChanged() if test.on then placeTest() end; refreshAll() end
  p.h1 = UI:Check(c2, "Heal-over-time timers", L().hots, function(v) L().hots = v; hotChanged() end,
    { "Show heal-over-time timers on the frames", "Renew, Prayer of Mending, Rejuvenation, Regrowth, Lifebloom, Wild Growth, Riptide (every rank), shields (Power Word: Shield, Earth Shield) and your own added spells: an icon with the time left, drawn by the game - also in combat." })
  p.h1:SetPoint("TOPLEFT", 10, cy); p.h1.haSearch = "Show heal-over-time timers on the frames"
  p.soul = UI:Check(c2, "Weakened Soul marker", L().soul, function(v) L().soul = v; hotChanged() end,
    { "Priests: a red-ringed icon with the time left while someone has Weakened Soul (anyone's), in the other top corner - drawn by the game, also in combat.",
      "Then use the click you set for it (for example Shift + left click = Lesser Heal Rank 1). The game won't let a click switch spells by itself in combat." })
  p.soul:SetPoint("TOPLEFT", X2, cy); cy = cy - 28
  local wl = UI:Text(c2, "Whose:", "small"); wl:SetPoint("TOPLEFT", 10, cy - 5)
  p.hwho = UI:Dropdown(c2, 150, { { value = "mine", text = "Mine" }, { value = "all", text = "Everyone's" } }, L().hotWho,
    function(v) L().hotWho = v; hotChanged() end)
  p.hwho:SetPoint("TOPLEFT", 64, cy)
  local ql = UI:Text(c2, "Corner (party):", "small"); ql:SetPoint("TOPLEFT", X2, cy - 5)
  p.hpos = UI:Dropdown(c2, 130, RAID.CORNERS, L().hotPos,
    function(v) L().hotPos = v; hotChanged() end)
  p.hpos:SetPoint("TOPLEFT", X2 + 96, cy); cy = cy - 34
  p.hsize = UI:Slider(c2, HALF, "Icon size (party)", 8, 24, 1, L().hotSize, function(v) L().hotSize = v; hotChanged() end)
  p.hsize:SetPoint("TOPLEFT", 10, cy); p.hsize.haSearch = "Timer icon size (party)"
  p.hmax = UI:Slider(c2, HALF, "Most icons", 1, 6, 1, L().hotMax, function(v) L().hotMax = v; hotChanged() end)
  p.hmax:SetPoint("TOPLEFT", X2, cy); p.hmax.haSearch = "Most icons per frame"; cy = cy - 34
  -- debuff icons in the bottom-left corner, bordered in their type's colour (one row: switch + size)
  p.d1 = UI:Check(c2, "Debuff icons (bottom left)", L().debuffs, function(v) L().debuffs = v; hotChanged() end,
    "Up to 3 debuffs on each frame as icons with the time left, each with a border in its type's colour (Magic blue, Curse purple, Poison green, Disease brown). Drawn by the game - also in combat. Raid frames use the raid icon size.")
  p.d1:SetPoint("TOPLEFT", 10, cy)
  p.dsize = UI:Slider(c2, HALF, "Debuff icon size", 8, 24, 1, L().debuffSize, function(v) L().debuffSize = v; hotChanged() end)
  p.dsize:SetPoint("TOPLEFT", X2, cy); cy = cy - 34
  c2:SetHeight(-cy + 4)
  y = y + cy - 4 - 10
  ------------------------------------------------------------------ status: one line, a dot each
  local st = CreateFrame("Frame", nil, p)
  st:SetPoint("TOPLEFT", 14, y); st:SetSize(W - 28, 18)
  if st.EnableMouse then st:EnableMouse(true) end
  st.text = UI:Text(st, "|cffaaaaaaDrawn by the game:|r", "small"); st.text:SetPoint("LEFT", 0, 0)
  st.dots, st.names = {}, {}
  local NAMES3 = { "debuffs", "timers", "icons" }
  local prev = st.text
  for i = 1, 3 do
    local d = st:CreateTexture(nil, "ARTWORK"); d:SetSize(9, 9); d:SetPoint("LEFT", prev, "RIGHT", 10, 0)
    d:SetColorTexture(0.5, 0.5, 0.5, 1)
    local n = UI:Text(st, "|cffaaaaaa" .. NAMES3[i] .. "|r", "small"); n:SetPoint("LEFT", d, "RIGHT", 4, 0)
    st.dots[i], st.names[i] = d, n
    prev = n
  end
  st:SetScript("OnEnter", function(self)
    if not GameTooltip then return end
    GameTooltip:SetOwner(self, "ANCHOR_TOP")
    GameTooltip:AddLine("Drawn by the game", 1, 0.82, 0)
    for _, line in ipairs(self.tip or {}) do GameTooltip:AddLine(line, 1, 1, 1, true) end
    GameTooltip:Show()
  end)
  st:SetScript("OnLeave", function() if GameTooltip then GameTooltip:Hide() end end)
  p.status = st
  y = y - 18
  p.bottomY = y                                        -- (the lowest point of the page: tests check it fits)
  local DOT = { green = { 0.33, 1, 0.33 }, yellow = { 1, 0.82, 0 }, red = { 1, 0.47, 0.47 }, grey = { 0.5, 0.5, 0.5 } }
  function p:Refresh()
    dispelCache = nil
    self.pos:SetValue(L().dispel); self.size:SetValue(L().dispelSize); self.idle:SetValue(L().dispelIdle)
    for k, d in pairs(self.euiBy) do local by = L().euiCureBy; d:SetValue((type(by) == "table" and by[k]) or L().euiCure or "beside") end
    self.c1:SetChecked(L().dispelColor and true or false); self.c2:SetChecked(L().dispelText and true or false); self.c3:SetChecked(L().dispelMine and true or false)
    self.c4:SetChecked(L().dispelEngine and true or false); self.wash:SetValue(L().dispelWash or 0.15)
    self.h1:SetChecked(L().hots and true or false); self.soul:SetChecked(L().soul and true or false); self.soul:SetShown(myClass() == "PRIEST"); self.hwho:SetValue(L().hotWho or "mine"); self.hpos:SetValue(L().hotPos or "TOPLEFT")
    self.hsize:SetValue(L().hotSize or 14); self.hmax:SetValue(L().hotMax or 3)
    self.d1:SetChecked(L().debuffs and true or false); self.dsize:SetValue(L().debuffSize or 14)
    -- your cures: icon + name chips on one line, then the ones not used
    local chips = {}
    local have = dispelButtons()
    for _, info in ipairs(have) do chips[#chips + 1] = "|T" .. tostring(info.icon) .. ":14:14:0:0:64:64:5:59:5:59|t " .. info.name end
    local line = "|cffffd100Your cures:|r  " .. (#have > 0 and table.concat(chips, "    ") or (DISPELS[myClass()] and "|cff888888none learned yet|r" or "|cff888888your class has no cures|r"))
    local all = {}
    for _, e in ipairs(DISPELS[myClass()] or {}) do
      local got = false
      for _, info in ipairs(have) do if info.name == (spellName(e.ids[1]) or e.name) then got = true end end
      if not got then all[#all + 1] = e.name end
    end
    if #all > 0 then line = line .. "    |cff888888(not used: " .. table.concat(all, ", ") .. ")|r" end
    self.list:SetText(line)
    -- the three game-drawn parts: the same texts as before (now in the tooltip), and a dot colour each
    local eng = S.HealAssistEngine
    local nWait = 0; for _ in pairs(eng.waiting or {}) do nWait = nWait + 1 end
    local st1, k1
    if not L().dispelEngine then st1, k1 = "off", "grey"
    elseif eng.ok == false then st1, k1 = "|cffff7777not available on this client|r - " .. tostring(eng.why or ""), "red"
    elseif (eng.built or 0) > 0 then st1, k1 = "|cff55ff55working on " .. eng.washFrames() .. " frame(s), also in combat|r" .. (nWait > 0 and (" - " .. nWait .. " waiting") or ""), "green"
    elseif nWait > 0 then st1, k1 = "|cffffd100waiting until auras are readable (after combat / outside the instance)|r", "yellow"
    elseif eng.why then st1, k1 = "|cffff7777refused|r - " .. tostring(eng.why), "red"
    else st1, k1 = "|cffffd100starting...|r", "yellow" end
    local st2, k2
    if not L().hots then st2, k2 = "off", "grey"
    elseif eng.ok == false then st2, k2 = "|cffff7777not available on this client|r", "red"
    elseif eng.hotFrames() > 0 then st2, k2 = "|cff55ff55working on " .. eng.hotFrames() .. " frame(s), also in combat|r", "green"
    elseif eng.hotWhy then st2, k2 = "|cffff7777refused|r - " .. tostring(eng.hotWhy), "red"
    elseif nWait > 0 then st2, k2 = "|cffffd100waiting until auras are readable|r", "yellow"
    else st2, k2 = "|cffffd100starting...|r", "yellow" end
    local st3, k3
    if not L().debuffs then st3, k3 = "off", "grey"
    elseif eng.ok == false then st3, k3 = "|cffff7777not available on this client|r", "red"
    elseif eng.debuffFrames() > 0 then st3, k3 = "|cff55ff55working on " .. eng.debuffFrames() .. " frame(s), also in combat|r", "green"
    elseif eng.debuffWhy then st3, k3 = "|cffff7777refused|r - " .. tostring(eng.debuffWhy), "red"
    elseif nWait > 0 then st3, k3 = "|cffffd100waiting until auras are readable|r", "yellow"
    else st3, k3 = "|cffffd100starting...|r", "yellow" end
    local s = self.status
    s.tip = { "Game-drawn debuffs: " .. st1, "Heal-over-time timers: " .. st2, "Debuff icons: " .. st3 }
    s.kinds = { k1, k2, k3 }
    for i, k in ipairs(s.kinds) do local c = DOT[k]; s.dots[i]:SetColorTexture(c[1], c[2], c[3], 1) end
  end
end

-- Raid tab: raid-mode frames and the four ways to pick ranks on small frames (mix any of them)
local function buildRaid(p)
  local R = RAID.cfg
  local function changed() applyLayout(); refreshAll(); if test.on then placeTest() end; p:Refresh() end
  local sf, c = UI:Scroll(p, W - 16, H - 90)
  sf:SetPoint("TOPLEFT", 8, -4)
  local y = -6
  local hint = UI:Text(c, "|cffaaaaaaRaid frames are small, so the rank pins and 8 zones don't fit. Turn on any mix of the " .. (S.HAKeysOK() and "four" or "three") .. " helpers below - they all work in combat. Test mode with 10 or more made-up people shows the raid layout.|r", "small")
  hint:SetPoint("TOPLEFT", 6, y); hint:SetWidth(W - 50); hint:SetJustifyH("LEFT"); y = y - 44
  local wl = UI:Text(c, "Raid mode:", "small"); wl:SetPoint("TOPLEFT", 8, y - 5)
  p.when = UI:Dropdown(c, 220, { { value = "raid", text = "When in a raid group" }, { value = "always", text = "Always (also in a party)" }, { value = "never", text = "Never" } }, R().when,
    function(v) R().when = v; changed() end)
  p.when:SetPoint("TOPLEFT", 110, y); y = y - 34
  local function slider(label, key, lo, hi, step, fmt)
    local s2 = UI:Slider(c, W - 60, label, lo, hi, step, R()[key], function(v) R()[key] = v; changed() end, fmt)
    s2:SetPoint("TOPLEFT", 8, y); y = y - 28
    p[key] = s2
  end
  slider("Frame width", "w", 40, 140, 1)
  slider("Frame height", "h", 18, 60, 1)
  slider("People per column", "perCol", 1, 10, 1)
  slider("Spacing", "spacing", 0, 10, 1)
  slider("Name letters (0 = all)", "names", 0, 12, 1)
  y = y - 6
  local function check(label, key, tip)
    local ch = UI:Check(c, label, R()[key], function(v) R()[key] = v; changed() end, tip)
    ch:SetPoint("TOPLEFT", 8, y); y = y - 26
    p["c_" .. key] = ch
  end
  -- 1) tiers
  check("1) Three click areas: heavy / medium / light", "tiers", "Left third of the bar = heavy heal, middle = medium, right third = light. Each casts the rank of your main heal picked below (Auto = about 30% / 65% / top rank).")
  p.tiers = {}
  for t = 3, 1, -1 do
    local lab = UI:Text(c, RAID.TIERNAME[t] .. ":", "small"); lab:SetPoint("TOPLEFT", 34, y - 5)
    local dd = UI:Dropdown(c, 150, function()
      local out = { { value = "auto", text = "Auto" } }
      local key = primaryKey()
      if key then for _, o in ipairs(rankOptions(key)) do out[#out + 1] = o end end
      return out
    end, R().tier[t] or "auto", function(v) R().tier[t] = (v ~= "auto") and v or nil; changed() end)
    dd:SetPoint("TOPLEFT", 110, y)
    p.tiers[t] = dd; y = y - 30
  end
  -- 2) hover keys (r73: only built when this account unlocked them; the next steps number on)
  local kn = 2
  if S.HAKeysOK() then
    kn = 3
    check("2) Hover + key: point at a frame and press a key (party and raid)", "keys", { "While the mouse is over a frame, these keys cast on that person (also in combat), on party and raid frames. Your normal key bindings come back when the mouse leaves.", "One press, one cast: the game's Press and Hold Casting only repeats its own action bar keys.", "\"Where you point\" casts the rank for the spot of the bar under the mouse, like \"rank by where you click\"." })
    local spellOpts = function()
      local out = { { value = "main", text = "Main heal" } }
      if RAID.groupKey() then out[#out + 1] = { value = "group", text = "Group heal" } end
      for _, k in ipairs(classKeys()) do out[#out + 1] = { value = k, text = sname(k) } end
      for _, o in ipairs(cureOptions()) do out[#out + 1] = { value = "cure:" .. o.value, text = o.text } end
      out[#out + 1] = { value = "target", text = "Target them" }
      out[#out + 1] = { value = "none", text = "Nothing" }
      out[#out + 1] = { value = "__add", text = "|cff55ff55+ Add another spell...|r" }
      return out
    end
    local rankOpts = { { value = "point", text = "Where you point" }, { value = "top", text = "Top rank" }, { value = "tier3", text = "Heavy tier" },
      { value = "tier2", text = "Medium tier" }, { value = "tier1", text = "Light tier" } }
    p.keyRows = {}
    for i = 1, 5 do
      local row = {}
      row.key = UI:Edit(c, 50, 24, "key", function(_, txt)
        R().keyList[i].key = S.Trim(txt or ""):upper(); changed()
      end)
      row.key:SetPoint("TOPLEFT", 34, y)
      row.spell = UI:Dropdown(c, 170, spellOpts, R().keyList[i].spell, function(v)
        if v == "__add" then if p.Refresh then p:Refresh() end; S:ShowHealAssistSpells() return end
        R().keyList[i].spell = v; changed()
      end)
      row.spell:SetPoint("TOPLEFT", 92, y)
      row.rank = UI:Dropdown(c, 140, rankOpts, R().keyList[i].rank, function(v) R().keyList[i].rank = v; changed() end)
      row.rank:SetPoint("TOPLEFT", 270, y)
      p.keyRows[i] = row; y = y - 30
    end
  end
  -- 3) magnifier
  check(kn .. ") Magnifier: hovering pops up a big frame with the full rank zones", "mag", "Click the big frame to cast - its zones and badges work like the party frames. Works in combat.")
  local sl = UI:Text(c, "Side:", "small"); sl:SetPoint("TOPLEFT", 34, y - 5)
  p.magSide = UI:Dropdown(c, 120, { { value = "RIGHT", text = "Right" }, { value = "LEFT", text = "Left" } }, R().magSide, function(v) R().magSide = v; changed() end)
  p.magSide:SetPoint("TOPLEFT", 110, y); y = y - 32
  slider("Magnifier size", "magScale", 1, 2, 0.05, function(v) return string.format("%.2f", v) end)
  -- 4) letter badges
  check((kn + 1) .. ") Letter badges: S / C / L shows which click fits", "badges", "A letter on each frame tells you which modifier click casts the right rank for their missing health (S = Shift, C = Ctrl, L = plain click). Also in combat.")
  y = y - 6
  local hl = UI:Text(c, "Heal-over-time corner (raid):", "small"); hl:SetPoint("TOPLEFT", 8, y - 5)
  p.hotPos = UI:Dropdown(c, 140, RAID.CORNERS, R().hotPos, function(v) R().hotPos = v; changed() end)
  p.hotPos:SetPoint("TOPLEFT", 200, y); y = y - 32
  slider("Raid HoT icon size", "hotSize", 8, 24, 1)
  -- r51: group names above each raid group block, with your own nicknames
  y = y - 6
  p.c_groupLabels = UI:Check(c, "Show group names above the raid groups", L().groupLabels, function(v) L().groupLabels = v; applyLayout() end,
    "\"Group 1\", \"Group 2\"... above each group's block - or the nickname you give it below. Also in layout mode.")
  p.c_groupLabels:SetPoint("TOPLEFT", 8, y); y = y - 28
  p.nicks = {}
  for g = 1, 8 do
    local col, row = (g - 1) % 2, floor((g - 1) / 2)
    local lt = UI:Text(c, "Group " .. g .. ":", "small"); lt:SetPoint("TOPLEFT", 12 + col * 270, y - row * 28 - 5)
    local e = UI:Edit(c, 170, 22, "Group " .. g, function(self) S.HAG.setNick(g, self:GetText()); if S.HAG.LM.on then S.HAG.LM.refresh() end end)
    e:SetPoint("TOPLEFT", 80 + col * 270, y - row * 28)
    if e.SetMaxLetters then e:SetMaxLetters(24) end
    e:SetScript("OnEscapePressed", function(self)             -- Escape = keep the old name
      self.haCancel = true
      local n = S.HAG.nicks()[g]; self:SetText(type(n) == "string" and n or "")
      self:ClearFocus()
    end)
    e:HookScript("OnEditFocusLost", function(self)
      if self.haCancel then self.haCancel = nil return end
      S.HAG.setNick(g, self:GetText()); if S.HAG.LM.on then S.HAG.LM.refresh() end
    end)
    p.nicks[g] = e
  end
  y = y - 4 * 28 - 6
  p.status = UI:Text(c, "", "small"); p.status:SetPoint("TOPLEFT", 8, y); p.status:SetWidth(W - 50); p.status:SetJustifyH("LEFT")
  y = y - 40
  c:SetHeight(-y)
  function p:Refresh()
    local r = R()
    self.when:SetValue(r.when)
    for _, k in ipairs({ "w", "h", "perCol", "spacing", "names", "magScale", "hotSize" }) do self[k]:SetValue(r[k]) end
    for _, k in ipairs({ "tiers", "keys", "mag", "badges" }) do if self["c_" .. k] then self["c_" .. k]:SetChecked(r[k] and true or false) end end
    local key = primaryKey()
    local tr, auto = RAID.tierRanks(key)
    for t = 1, 3 do
      local dd = self.tiers[t]
      dd:SetValue(r.tier[t] or "auto")
      dd.text:SetText(r.tier[t] and ("Rank " .. tostring(tr and tr[t] or r.tier[t])) or ("Auto" .. (auto and (" (Rank " .. auto[t] .. ")") or "")))
    end
    for i, row in ipairs(self.keyRows or {}) do
      local kr = r.keyList[i]
      row.key:SetText(kr.key or "")
      row.spell:SetValue(kr.spell); row.rank:SetValue(kr.rank)
      local sp = kr.spell
      row.rank:SetShown(sp ~= "target" and sp ~= "none" and not (type(sp) == "string" and sp:sub(1, 5) == "cure:"))
    end
    self.magSide:SetValue(r.magSide); self.hotPos:SetValue(r.hotPos)
    self.c_groupLabels:SetChecked(L().groupLabels and true or false)
    for g, e in ipairs(self.nicks) do
      if not e:HasFocus() then local n = S.HAG.nicks()[g]; e:SetText(type(n) == "string" and n or "") end
    end
    local on = RAID.on()
    local st = "Raid mode is " .. (on and "|cff55ff55on|r" or "|cff888888off|r") .. " right now."
    if RAID.wrapWhy then st = st .. "\n|cffff7777" .. (S.HAKeysOK() and "Hover keys / magnifier" or "Magnifier") .. " refused:|r " .. RAID.wrapWhy end
    if not key then st = st .. "\n|cffffd100No main heal on your clicks - tiers and \"Main heal\" keys do nothing.|r" end
    self.status:SetText(st)
  end
end

function S:RefreshHealAssist()
  if not win or not win:IsShown() then return end
  for _, p in ipairs(panes) do if p.Refresh and p:IsShown() then p:Refresh() end end
end

---------------------------------------------------------------------------
-- r47: settings search (user: "Add search at top to find settings"). Walks the tabs' visible
-- labels (checks, sliders, dropdown captions, buttons, headings); picking a hit opens its tab,
-- scrolls it into view and flashes a gold box around it.
---------------------------------------------------------------------------
local TABNAMES
-- r73: icons (|T...|t) and runs of spaces are dropped too, so a line with spell icons is found by its words
local function plainText(t) return (t:gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", ""):gsub("|T.-|t", ""):gsub("%s+", " "):gsub("^%s+", ""):gsub("%s+$", "")) end
local function shownUpTo(obj, top)
  local o, n = obj, 0
  while o and o ~= top and n < 30 do
    if o.IsShown and not o:IsShown() then return false end
    o = o.GetParent and o:GetParent()
    n = n + 1
  end
  return o == top
end
local function searchSettings(q)
  local out = {}
  q = type(q) == "string" and plainText(q):lower() or ""
  if #q < 2 or not win or not win.pages then return out end
  local seen = {}
  local function visit(f, i, pane, depth)
    if depth > 12 or #out >= 60 then return end
    -- r66: a control's older / longer name (haSearch) is found too (the Auras page got shorter labels)
    local al = type(f) == "table" and rawget(f, "haSearch")
    if type(al) == "string" and #al <= 80 and al:lower():find(q, 1, true) and not seen[i .. ":" .. al] and shownUpTo(f, pane) then
      seen[i .. ":" .. al] = true
      out[#out + 1] = { text = al, tab = i, tabName = TABNAMES and TABNAMES[i] or tostring(i), obj = f.label or f }
      if #out >= 60 then return end
    end
    local regs = { pcall(function() return f:GetRegions() end) }
    for j = 2, #regs do
      local r = regs[j]
      if type(r) == "table" and r.GetObjectType and r:GetObjectType() == "FontString" then
        local t = r:GetText()
        if type(t) == "string" and not isSecret(t) then
          t = plainText(t)
          local k = i .. ":" .. t
          if #t >= 2 and #t <= 80 and not seen[k] and t:lower():find(q, 1, true) and shownUpTo(r, pane) then
            seen[k] = true
            out[#out + 1] = { text = t, tab = i, tabName = TABNAMES and TABNAMES[i] or tostring(i), obj = r }
            if #out >= 60 then return end
          end
        end
      end
    end
    local kids = { pcall(function() return f:GetChildren() end) }
    for j = 2, #kids do if type(kids[j]) == "table" then visit(kids[j], i, pane, depth + 1) end end
  end
  for i, pane in ipairs(win.pages) do visit(pane, i, pane, 0) end
  -- exact / starting matches first, then by tab
  table.sort(out, function(a, b)
    local as, bs = a.text:lower():sub(1, #q) == q, b.text:lower():sub(1, #q) == q
    if as ~= bs then return as end
    if a.tab ~= b.tab then return a.tab < b.tab end
    return a.text < b.text
  end)
  for k = #out, 13, -1 do out[k] = nil end      -- the list shows 12
  return out
end
S.HealAssistSearch = searchSettings
local flashBox
local function goToHit(hit)
  if not hit or not win then return end
  win.tabs:Select(hit.tab)
  local obj = hit.obj
  -- a check / slider label: box the whole control
  local par = obj.GetParent and obj:GetParent()
  local from = (par and par.label == obj) and par or obj
  -- inside a scroll frame: scroll it into view
  local o, n = obj, 0
  while o and n < 12 do
    if o.GetObjectType and o:GetObjectType() == "ScrollFrame" then
      local top, it = o:GetTop(), obj:GetTop()
      if type(top) == "number" and type(it) == "number" and o.SetVerticalScroll then
        local cur = o.GetVerticalScroll and o:GetVerticalScroll() or 0
        local range = o.GetVerticalScrollRange and o:GetVerticalScrollRange() or 0
        o:SetVerticalScroll(max(0, min(range, cur + (top - it) - 20)))
      end
      break
    end
    o = o.GetParent and o:GetParent(); n = n + 1
  end
  if not flashBox then
    flashBox = CreateFrame("Frame", nil, win)
    flashBox.edges = {}
    for k = 1, 4 do local t = flashBox:CreateTexture(nil, "OVERLAY"); t:SetColorTexture(1, 0.82, 0, 1); flashBox.edges[k] = t end
    local e = flashBox.edges
    e[1]:SetPoint("TOPLEFT"); e[1]:SetPoint("TOPRIGHT"); e[1]:SetHeight(2)
    e[2]:SetPoint("BOTTOMLEFT"); e[2]:SetPoint("BOTTOMRIGHT"); e[2]:SetHeight(2)
    e[3]:SetPoint("TOPLEFT"); e[3]:SetPoint("BOTTOMLEFT"); e[3]:SetWidth(2)
    e[4]:SetPoint("TOPRIGHT"); e[4]:SetPoint("BOTTOMRIGHT"); e[4]:SetWidth(2)
  end
  flashBox:SetFrameLevel((win:GetFrameLevel() or 1) + 50)
  flashBox:ClearAllPoints()
  flashBox:SetPoint("TOPLEFT", from, "TOPLEFT", -5, 4)
  flashBox:SetPoint("BOTTOMRIGHT", from, "BOTTOMRIGHT", 5, -4)   -- r66: round the whole control (was the label's corner)
  flashBox.left = 2
  flashBox:SetAlpha(1); flashBox:Show()
  flashBox:SetScript("OnUpdate", function(self, el)
    self.left = self.left - (el or 0)
    if self.left <= 0 then self:Hide(); self:SetScript("OnUpdate", nil) return end
    self:SetAlpha(0.45 + 0.55 * math.abs(math.sin(self.left * 4)))
  end)
end
S.HealAssistSearchGo = goToHit
local function buildSearch()
  local nav = win.nav
  local box = UI:Edit(nav or win, nav and (nav:GetWidth() - 12) or 170, nav and 24 or 22, "Search settings...", function(self) local hits = searchSettings(self:GetText()); if hits[1] then goToHit(hits[1]); win.searchList:Hide() end end)
  if nav then box:SetPoint("TOPLEFT", 6, -6) else box:SetPoint("TOPRIGHT", -14, -40) end   -- r62: on top of the sections
  box:SetFrameLevel((win.tabs:GetFrameLevel() or 1) + 5)
  win.search = box
  local list = CreateFrame("Frame", nil, win, BACKDROP_T)
  if nav then list:SetPoint("TOPLEFT", box, "BOTTOMLEFT", 0, -2) else list:SetPoint("TOPRIGHT", box, "BOTTOMRIGHT", 0, -2) end
  list:SetWidth(300)
  list:SetFrameLevel((win:GetFrameLevel() or 1) + 60)
  if UI.Popup then UI:Popup(list)
  elseif list.SetBackdrop then
    list:SetBackdrop({ bgFile = WHITE, edgeFile = WHITE, edgeSize = 1 })
    list:SetBackdropColor(0.05, 0.05, 0.06, 0.97); list:SetBackdropBorderColor(C(UI:Theme().gold))
  end
  list:EnableMouse(true)
  list:Hide()
  list.rows = {}
  win.searchList = list
  -- r66: closed once the box lost its focus and the mouse isn't over the list (it stayed open when the
  -- mouse was over it at that moment and then left)
  local function close() if not (box.HasFocus and box:HasFocus()) and not (list.IsMouseOver and list:IsMouseOver()) then list:Hide() end end
  local function soon() if C_Timer and C_Timer.After then C_Timer.After(0.2, close) else close() end end
  list.tryClose = close
  local function show(hits)
    for _, r in ipairs(list.rows) do r:Hide() end
    local n = max(1, #hits)
    for i = 1, n do
      local r = list.rows[i]
      if not r then
        r = CreateFrame("Button", nil, list)
        r:SetHeight(20); r:SetPoint("TOPLEFT", 4, -4 - (i - 1) * 20); r:SetPoint("TOPRIGHT", -4, -4 - (i - 1) * 20)
        r.hl = r:CreateTexture(nil, "HIGHLIGHT"); r.hl:SetAllPoints(); r.hl:SetColorTexture(1, 0.82, 0, 0.15)
        if S.HALook then local a = S.HALook.c.accent; r.hl:SetColorTexture(a[1], a[2], a[3], 0.15) end   -- r62
        r.text = UI:Text(r, "", "small"); r.text:SetPoint("LEFT", 6, 0); r.text:SetPoint("RIGHT", -6, 0); r.text:SetJustifyH("LEFT")
        if r.text.SetWordWrap then r.text:SetWordWrap(false) end
        r:SetScript("OnClick", function(self) if self.hit then goToHit(self.hit); list:Hide(); box:ClearFocus() end end)
        r:SetScript("OnLeave", soon)                 -- r66: (the rows take the mouse: leaving the list goes through them)
        list.rows[i] = r
      end
      local h = hits[i]
      r.hit = h
      r.text:SetText(h and (h.text .. "  |cff888888- " .. h.tabName .. "|r") or "|cff888888No setting matches that.|r")
      r:Show()
    end
    list:SetHeight(8 + n * 20)
    list:Show()
  end
  box:HookScript("OnTextChanged", function(self, user)
    local t = self:GetText() or ""
    if #plainText(t) < 2 then list:Hide() return end
    show(searchSettings(t))
  end)
  box:HookScript("OnEscapePressed", function() list:Hide() end)
  box:HookScript("OnEditFocusLost", soon)
  list:SetScript("OnLeave", soon)
  win:HookScript("OnHide", function() list:Hide() end)
end

-- r57: a new profile in use: everything that read the old settings is worked out again
S.HAP.applied = function()
  -- settings that switch whole parts on or off follow the profile too
  if L().on and not anchor and not combat() and classMode() ~= "off" then pcall(buildFrames) end   -- r66: not for a class with nothing to cast
  local wantEui = L().eui and true or false
  if S.HAX and (S.HAX.installed and true or false) ~= wantEui then
    local ok, done = pcall(S.HAX.set, wantEui)
    if wantEui and not (ok and done) then L().eui = false end   -- (another click-caster has their frames: not tried again each switch)
  end
  customSynced = false
  S.HealAssistHotDirty = true
  dispelCache = nil
  refreshRanks()
  refreshAll()
  pcall(S.HARD.all)
  if S.HAE and S.HAE.refreshAll then pcall(S.HAE.refreshAll) end
  if test.on then pcall(placeTest) end
  S:Print("HealAssist: profile \"" .. tostring(store().profLoaded) .. "\" in use.")
end
-- r57: "Treat as tank" in the game's right-click menu on a person (where the game lets addons add to it).
-- (Inside a function: the main chunk is at Lua's 200-locals limit here.)
;(function()
  local function add(tag)
    if not (Menu and Menu.ModifyMenu) then return end
    pcall(Menu.ModifyMenu, tag, function(_, root, ctx)
      pcall(function()
        if type(ctx) ~= "table" or not root or not root.CreateCheckbox then return end
        local k = S.HARL.key(ctx.name) or (type(ctx.unit) == "string" and S.HARL.unitKey(ctx.unit))
        if not k then return end
        if root.CreateDivider then root:CreateDivider() end
        root:CreateCheckbox("HealAssist: treat as tank", function() return store().tanks[k] and true or false end, function()
          S.HARL.mark(k, not store().tanks[k], type(ctx.unit) == "string" and ctx.unit or nil)
          refreshAll(); S:RefreshHealAssist()
        end)
      end)
    end)
  end
  for _, t in ipairs({ "MENU_UNIT_PARTY", "MENU_UNIT_RAID_PLAYER", "MENU_UNIT_RAID", "MENU_UNIT_PLAYER", "MENU_UNIT_FRIEND" }) do add(t) end
end)()
-- r57: the Profiles tab
function S.HAP.build(p)
  local P = S.HAP
  local sf, c = UI:Scroll(p, W - 16, H - 90)
  sf:SetPoint("TOPLEFT", 8, -4)
  local y = -6
  local hint = UI:Text(c, "|cffaaaaaaA profile holds all of HealAssist's settings: clicks, ranks (with the tank steps), the look and the frame positions. Each character picks one; it can also switch by itself with the group size. Share one as a text string.|r", "small")
  hint:SetPoint("TOPLEFT", 6, y); hint:SetWidth(W - 50); hint:SetJustifyH("LEFT"); y = y - 46
  p.useLbl = UI:Text(c, "", "small"); p.useLbl:SetPoint("TOPLEFT", 8, y - 5)
  local function opts(withNone)
    local o = {}
    if withNone then o[1] = { value = "", text = "This character's profile" } end
    for _, n in ipairs(P.names()) do o[#o + 1] = { value = n, text = n } end
    return o
  end
  p.use = UI:Dropdown(c, 220, function() return opts(false) end, nil, function(v)
    if combat() then S:Print("HealAssist: after this fight."); p:Refresh() return end
    local okU = P.use(v)
    local now = store().profLoaded
    if okU and now ~= v then S:Print("HealAssist: \"" .. v .. "\" is this character's profile now; \"" .. now .. "\" stays in use while the switch-by-itself rule for this group size says so.") end
    p:Refresh()
  end)
  p.use:SetPoint("TOPLEFT", 170, y); y = y - 32
  p.list = UI:Text(c, "", "small"); p.list:SetPoint("TOPLEFT", 8, y); p.list:SetWidth(W - 50); p.list:SetJustifyH("LEFT")
  y = y - 96
  local function after(ok, why) if not ok and why then S:Print("HealAssist: " .. why .. ".") end; p:Refresh() end
  local bx = 8
  local function btn(label, w, fn, tip)
    local b = UI:Button(c, label, w, 24, fn, tip)
    b:SetPoint("TOPLEFT", bx, y); bx = bx + w + 6
    return b
  end
  p.bNew = btn("New", 64, function()
    UI:Prompt("Name of the new profile (it starts with HealAssist's own settings):", P.freeName("New profile"), function(n) after(P.new(n)) end)
  end)
  p.bCopy = btn("Copy", 64, function()
    local cur = store().profLoaded
    UI:Prompt("Name of the copy of \"" .. cur .. "\":", P.freeName(cur .. " copy"), function(n) after(P.new(n, cur)) end)
  end)
  p.bRename = btn("Rename", 76, function()
    local cur = store().profLoaded
    if cur == "Default" then S:Print("HealAssist: Default keeps its name - make a copy to get one with your name.") return end
    UI:Prompt("New name for \"" .. cur .. "\":", cur, function(n) after(P.rename(cur, n)) end)
  end)
  p.bDelete = btn("Delete", 70, function()
    local cur = store().profLoaded
    if cur == "Default" then S:Print("HealAssist: Default can't be deleted.") return end
    UI:Confirm("Delete the profile \"" .. cur .. "\"? Characters using it go back to Default.", function()
      if combat() then S:Print("HealAssist: after this fight.") return end
      after(P.delete(cur))
    end, "Delete")
  end)
  y = y - 36
  -- switch by itself, per group size (the sizes the layouts use)
  p.auto = UI:Check(c, "Switch by itself with the group size", false, function(v)
    local a = P.auto(); if not a then return end
    a.on = v and true or nil
    P.check(); p:Refresh()
  end, "Picks the profile set for the group you're in: solo or party, a raid of up to 10, up to 20, or bigger. Waits for the end of a fight if your group changes during one.")
  p.auto:SetPoint("TOPLEFT", 8, y); y = y - 28
  p.sizes = {}
  local SIZES = { { "5", "Solo or party" }, { "10", "Raid up to 10" }, { "20", "Raid up to 20" }, { "40", "Raid of 40" } }
  for i, e in ipairs(SIZES) do
    local col, row = (i - 1) % 2, floor((i - 1) / 2)
    local lx, ly = 26 + col * 278, y - row * 30
    local l = UI:Text(c, e[2] .. ":", "small"); l:SetPoint("TOPLEFT", lx, ly - 5)
    local d = UI:Dropdown(c, 150, function() return opts(true) end, "", function(v)
      local a = P.auto(); if not a then return end
      a[e[1]] = (v ~= "") and v or nil
      P.check(); p:Refresh()
    end)
    d:SetPoint("TOPLEFT", lx + 100, ly)
    p.sizes[e[1]] = d
  end
  y = y - 66
  -- export
  local eh = UI:Text(c, "|cffffd100Export|r", "normal"); eh:SetPoint("TOPLEFT", 8, y); y = y - 24
  p.want = { clicks = true, ranks = true, look = true, spells = true, pos = false }
  local PARTS = { { "clicks", "Clicks" }, { "ranks", "Ranks (with tank steps)" }, { "look", "Look + editor" }, { "spells", "Own spells" }, { "pos", "Frame positions" } }
  p.wantBox = {}
  for i, e in ipairs(PARTS) do
    local col, row = (i - 1) % 3, floor((i - 1) / 3)
    local ck = UI:Check(c, e[2], p.want[e[1]], function(v) p.want[e[1]] = v and true or false end,
      e[1] == "pos" and "Left out by default: every screen is different." or nil)
    ck:SetPoint("TOPLEFT", 8 + col * 186, y - row * 24)
    p.wantBox[e[1]] = ck
  end
  y = y - 52
  p.make = UI:PrimaryButton(c, "Make the string", 140, 24, function()
    local str = P.export(store().profLoaded, p.want)
    if not str then return end
    p.out:SetText(str); p.out:SetFocus(); p.out:HighlightText()
    p.outHint:SetText("|cffaaaaaaCtrl+C to copy (" .. #str .. " letters). Profile \"" .. store().profLoaded .. "\".|r")
  end)
  p.make:SetPoint("TOPLEFT", 8, y)
  p.outHint = UI:Text(c, "", "small"); p.outHint:SetPoint("LEFT", p.make, "RIGHT", 10, 0)
  y = y - 30
  p.out = UI:Edit(c, W - 60, 24)
  if p.out.SetMaxLetters then p.out:SetMaxLetters(0) end
  if p.out.SetMaxBytes then p.out:SetMaxBytes(0) end
  p.out:SetPoint("TOPLEFT", 8, y); y = y - 40
  -- import
  local ih = UI:Text(c, "|cffffd100Import|r", "normal"); ih:SetPoint("TOPLEFT", 8, y); y = y - 24
  p.inp = UI:Edit(c, W - 60, 24, "Paste a HealAssist string here")
  if p.inp.SetMaxLetters then p.inp:SetMaxLetters(0) end
  if p.inp.SetMaxBytes then p.inp:SetMaxBytes(0) end
  p.inp:SetPoint("TOPLEFT", 8, y); y = y - 32
  p.prev = UI:Text(c, "", "small"); p.prev:SetPoint("TOPLEFT", 8, y); p.prev:SetWidth(W - 50); p.prev:SetJustifyH("LEFT")
  y = y - 62
  p.addNew = UI:PrimaryButton(c, "Add as a new profile", 170, 24, function()
    local data = p.data
    if not data then return end
    UI:Prompt("Name of the new profile:", P.freeName(data.name), function(n)
      local done, why = P.import(data, n)
      if not done then S:Print("HealAssist: " .. tostring(why) .. ".") return end
      p.inp:SetText(""); p.data = nil
      S:Print("HealAssist: profile \"" .. done .. "\" added - pick it at the top to use it.")
      p:Refresh()
    end)
  end)
  p.addNew:SetPoint("TOPLEFT", 8, y)
  p.replace = UI:Button(c, "Replace the profile in use", 190, 24, function()
    local data = p.data
    if not data then return end
    local cur = store().profLoaded
    UI:Confirm("Put what the string holds into \"" .. cur .. "\"? Its other parts stay as they are.", function()
      local done, why = P.import(data, nil)
      if not done then S:Print("HealAssist: " .. tostring(why) .. ".") return end
      p.inp:SetText(""); p.data = nil
      S:Print("HealAssist: \"" .. done .. "\" updated from the string.")
      p:Refresh()
    end, "Replace")
  end)
  p.replace:SetPoint("TOPLEFT", 186, y); y = y - 34
  c:SetHeight(-y + 10)
  p.inp:HookScript("OnTextChanged", function(self)
    local t = self:GetText() or ""
    if t == "" then p.data = nil; p.prev:SetText(""); p.addNew:SetEnabled(false); p.replace:SetEnabled(false) return end
    local data, why = P.decode(t)
    p.data = data
    if not data then p.prev:SetText("|cffff5555Can't use this string: " .. tostring(why) .. ".|r")
    else p.prev:SetText(table.concat(P.describe(data, myClass()), "\n")) end
    p.addNew:SetEnabled(data and true or false); p.replace:SetEnabled(data and true or false)
  end)
  p.addNew:SetEnabled(false); p.replace:SetEnabled(false)
  function p:Refresh()
    local h = store()
    local cur = h.profLoaded
    local me = P.me()
    self.useLbl:SetText("In use" .. (me and (" on " .. (me:match("^(.-)%-") or me)) or "") .. ":")
    self.use:SetValue(cur)
    -- r66: at most 6 lines; the profile in use is always one of them; "..." only when some are left out
    local lines, names = {}, P.names()
    local shown = {}
    for i = 1, min(6, #names) do shown[i] = names[i] end
    if #names > 6 then
      local inList = false
      for i = 1, 6 do if shown[i] == cur then inList = true end end
      if not inList then shown[6] = cur end
    end
    for _, n in ipairs(shown) do
      local who = P.users(n)
      local tag = (#who > 0) and table.concat(who, ", ") or "|cff777777not picked by a character|r"
      if n == "Default" then tag = tag .. " |cff777777(new characters start here)|r" end
      lines[#lines + 1] = (n == cur and "|cffffd100> " or "|cffffffff  ") .. n .. "|r  |cffaaaaaa- " .. tag .. "|r"
    end
    if #names > 6 then lines[#lines + 1] = "|cff777777  ... (" .. (#names - 6) .. " more in the menu above)|r" end
    self.list:SetText(table.concat(lines, "\n"))
    self.bRename:SetEnabled(cur ~= "Default"); self.bDelete:SetEnabled(cur ~= "Default")
    local a = P.auto() or {}
    self.auto:SetChecked(a.on and true or false)
    for k, d in pairs(self.sizes) do
      d:SetEnabled(a.on and true or false)
      local v = a[k]
      d:SetValue((type(v) == "string" and h.profiles[v]) and v or "")
    end
  end
end

local function build()
  -- r62 (user: "all the menus need the same looks as questicus"): with Questicus' kit (Look.lua, standalone) the
  -- sections go down the left as in Questicus' big window, the search box on top of them; the pages keep their size
  local navW = UI.NavTabs and 150 or 0
  win = UI:Window("CC_HealAssist", "HealAssist", W + navW, navW > 0 and (H - 36) or H)
  S.HAPaneH = navW > 0 and (H - 36 - 34) or (H - 70)   -- r66: a page's height (window minus the header): pages must fit
  local names = { "Clicks", "Ranks", "Frames", "Auras", "Raid", "Profiles" }
  local builders = { buildClicks, buildRanks, buildLook, buildDispels, buildRaid, S.HAP.build }
  for i = 1, #names do
    local p = CreateFrame("Frame", nil, win)
    if navW > 0 then p:SetPoint("TOPLEFT", navW, -34) else p:SetPoint("TOPLEFT", 0, -70) end
    p:SetPoint("BOTTOMRIGHT", 0, 0)
    p:Hide()
    -- r66: one page that can't be built (a bad import) must not break the whole window: it's saved and said
    local ok, err = pcall(builders[i], p)
    if not ok then
      p.Refresh = nil
      pcall(S.HANoteErr, nil, err)
      local t = UI:Text(p, "|cffff7777This page couldn't be built (the error is saved). The other pages work.|r", "small")
      t:SetPoint("TOPLEFT", 14, -10)
    end
    panes[i] = p
  end
  win.pages = panes
  local function pick(i)
    for j, p in ipairs(panes) do p:SetShown(i == j) end
    if panes[i].Refresh then panes[i]:Refresh() end
  end
  if navW > 0 then
    win.tabs = UI:NavTabs(win, names, pick, navW - 14, 40)
    win.tabs:SetPoint("TOPLEFT", 10, -34); win.tabs:SetPoint("BOTTOMLEFT", 10, 12)
    win.nav = win.tabs
  else
    win.tabs = UI:SubTabs(win, names, pick)
    win.tabs:SetPoint("TOPLEFT", 14, -38); win.tabs:SetPoint("TOPRIGHT", -14, -38)
  end
  TABNAMES = names
  win.tabs:Select(1)
  buildSearch()
  win:HeaderButton("heal", "Test mode", "A made-up group with changing health, so you see every setting live. Click again to stop.", function() S.HealAssistTest() end)
  win:HookScript("OnShow", function() rankCache = nil; S:RefreshHealAssist() end)
end
function S:ShowHealAssist()
  if not win then build() end
  win:Show(); win:Raise()
  S:RefreshHealAssist()
end
function S:HideHealAssist() if win then win:Hide() end end

-- /heal hots: what the heal-over-time rows and role icons see on your target (out of combat)
local hotReportBody
function S.HealAssistHotReport()
  -- every line is printed and also kept in the saved settings (healAssist.report), so it can be read after a /reload
  local lines = {}
  local function out(fmt, ...)
    local ok, txt = pcall(string.format, fmt, ...)
    if not ok or type(txt) ~= "string" or isSecret(txt) then txt = "(line failed: " .. (ok and "secret" or tostring(txt)) .. ")" end
    lines[#lines + 1] = (txt:gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", ""))
    print("  " .. txt)
  end
  local ok, err = pcall(hotReportBody, out)
  if not ok then out("report stopped: %s", tostring(err)) end
  store().report = { at = date and date("%Y-%m-%d %H:%M:%S") or "?", lines = lines }
end
hotReportBody = function(out)
  local function v(x) if isSecret(x) then return "<secret>" end return tostring(x) end
  local function call(obj, m, ...)
    if not obj then return "<none>" end
    local args = { ... }
    local ok, r = pcall(function() local f = obj[m]; if type(f) ~= "function" then return "<no " .. m .. ">" end return f(obj, (unpack or table.unpack)(args)) end)
    if not ok then return "<err " .. tostring(r) .. ">" end
    return v(r)
  end
  local u = exists("target") and "target" or "player"
  local set, n = S.HealAssistHotIDs()
  local l = L()
  local nm = try(UnitName, u)
  if isSecret(nm) or not nm then nm = u end
  S:Print("HealAssist heal-over-time check on " .. tostring(nm) .. " (saved for a /reload):")
  out("rev %s, unit %s, in raid %s, combat %s, auras readable %s", tostring(S.rev or REV), u, tostring(IsInRaid and IsInRaid()),
    tostring(combat()), tostring(engine.open()))
  out("spells watched: %d, whose: %s, on: %s, engine: %s%s, formatter: %s", n or 0, tostring(l.hotWho), tostring(l.hots),
    tostring(engine.ok), engine.hotFail and (" refused: " .. tostring(engine.hotWhy)) or "", tostring(S.HealAssistHasFormatter and S.HealAssistHasFormatter()))
  out("frames with a timer row: %s; AuraContainer engine loaded: %s", tostring(engine.hotFrames()),
    tostring(C_AddOns and C_AddOns.IsAddOnLoaded and C_AddOns.IsAddOnLoaded("Blizzard_AuraContainer")))
  if C_UnitAuras and C_UnitAuras.GetAuraDataByIndex then
    local any = false
    local seen = {}
    for pass, filter in ipairs({ "HELPFUL|PLAYER", "HELPFUL" }) do
      for i = 1, 40 do
        local ok, a = pcall(C_UnitAuras.GetAuraDataByIndex, u, i, filter)
        if not ok then out("aura read refused: %s", tostring(a)); break end
        if not a then break end
        if isSecret(a) then out("aura %d of %s: <secret>", i, filter); break end
        local id, iid, dur, an = a.spellId, a.auraInstanceID or a.spellId, a.duration, a.name
        if isSecret(id) or isSecret(iid) then
          if pass == 1 then any = true; out("one of your buffs: id <secret>") end
        elseif not seen[iid] and (pass == 1 or set[id]) then
          seen[iid] = true
          any = true
          if isSecret(an) then an = "?" end
          out("%s (%s) %s, duration %s - %s", tostring(an), tostring(id), pass == 1 and "yours" or "someone else's", v(dur),
            set[id] and "watched" or "NOT in the list")
        end
      end
    end
    if not any then out("no buffs from you on them right now") end
  end
  -- the target's own frame (or yours): its timer row and role icon, as the game sees them
  local found
  for _, b in ipairs(kids or {}) do
    local bu = b:GetAttribute("unit")
    if bu and b:IsVisible() and same(bu, u) then
      found = b
      local c = b.haHots
      out("frame %s: unit %s, size %sx%s, shown %s, visible %s", tostring(b:GetName()), tostring(bu), call(b, "GetWidth"), call(b, "GetHeight"),
        call(b, "IsShown"), call(b, "IsVisible"))
      if c then
        local _, pt, rel, rp, x, y = pcall(c.GetPoint, c, 1)
        out("row: watching %s, look %s, shown %s, visible %s, enabled %s, alpha %s, size %sx%s, level %s (bar %s), point %s %s %s %s",
          tostring(b.haHotsUnit), tostring(b.haHotsSig), call(c, "IsShown"), call(c, "IsVisible"), call(c, "IsEnabled"),
          call(c, "GetEffectiveAlpha"), call(c, "GetWidth"), call(c, "GetHeight"), call(c, "GetFrameLevel"), call(b.hp, "GetFrameLevel"),
          v(pt), v(rp), v(x), v(y))
        local ch = { pcall(c.GetChildren, c) }
        local kidsN = ch[1] and (#ch - 1) or 0
        out("row buttons: %d%s", kidsN, ch[1] and "" or (" (" .. tostring(ch[2]) .. ")"))
        for i = 1, math.min(kidsN, 4) do
          local k = ch[i + 1]
          out("  button %d: %s shown %s visible %s size %sx%s", i, call(k, "GetObjectType"), call(k, "IsShown"), call(k, "IsVisible"),
            call(k, "GetWidth"), call(k, "GetHeight"))
        end
        if c.UpdateAllAuras and engine.open() then local ok, err = pcall(c.UpdateAllAuras, c); out("full aura read asked: %s", ok and "ok" or tostring(err)) end
      else
        out("row: none (built frames: %s)", tostring(engine.hotFrames()))
      end
      out("role icon: size %s, ours shown %s (%s), game's shown %s, game's paint failed %s, name inset %s", tostring(RAID.roleSize(b)),
        b.roleIcon and call(b.roleIcon, "IsShown") or "none", tostring(b.haRoleK), b.roleSecret and call(b.roleSecret, "IsShown") or "none",
        tostring(b.haSecretFail), tostring(b.haNameInset))
      if b.roleIcon then out("our icon: art %s, atlas now %s, texture %s, alpha %s, size %sx%s, visible %s, layer %s",
        tostring(b.haRoleArt), call(b.roleIcon, "GetAtlas"), call(b.roleIcon, "GetTexture"), call(b.roleIcon, "GetAlpha"),
        call(b.roleIcon, "GetWidth"), call(b.roleIcon, "GetHeight"), call(b.roleIcon, "IsVisible"), call(b.roleIcon, "GetDrawLayer")) end
      if b.roleSecret then out("game's icon: atlas %s, alpha %s, size %sx%s", call(b.roleSecret, "GetAtlas"), call(b.roleSecret, "GetAlpha"),
        call(b.roleSecret, "GetWidth"), call(b.roleSecret, "GetHeight")) end
      break
    end
  end
  if not found then out("no HealAssist frame shows %s (target someone in your group)", u) end
  local okR, raw = false, nil
  if UnitGroupRolesAssigned then okR, raw = pcall(UnitGroupRolesAssigned, u) end
  out("role: raw %s (%s), we read %s, UnitFrameUtil %s, painter %s", v(raw), UnitGroupRolesAssigned and (okR and "read" or "err") or "no API",
    tostring(RAID.roleRead(u)), tostring(UnitFrameUtil ~= nil), tostring(UnitFrameUtil and UnitFrameUtil.UpdateUnitFrameRoleIcon ~= nil))
  local counts = {}
  local inRaid = IsInRaid and IsInRaid()
  for i = 1, inRaid and 40 or 5 do
    local uu = inRaid and ("raid" .. i) or (i == 1 and "player" or ("party" .. (i - 1)))
    if exists(uu) then
      local ok2, r2 = pcall(UnitGroupRolesAssigned or function() return nil end, uu)
      local key = (not ok2) and "err" or isSecret(r2) and "secret" or tostring(r2)
      counts[key] = (counts[key] or 0) + 1
    end
  end
  local parts = {}
  for k, c2 in pairs(counts) do parts[#parts + 1] = k .. "=" .. c2 end
  out("roles in the group: %s", table.concat(parts, ", "))
end
S:AddCommand("heal", "[layout|edit|check|tanks|test|preview|ladder|spells|hots]", "HealAssist: healing frames with click casting and rank click areas", function(rest)
  rest = S.Trim(rest or ""):lower()
  if rest == "preview" then S.HealAssistTest() return end
  if rest == "layout" or rest == "move" then S.HAG.layout() return end
  if rest == "edit" or rest == "editor" then S.HAE.win.open() return end
  if rest == "spells" then S:ShowHealAssistSpells() return end
  if rest == "hoverkeys" then                       -- r73: hidden switch (not in the help)
    if combat() then S:Print("HealAssist: after combat.") return end
    local h = store(); h.hoverDev = (h.hoverDev ~= true) or nil
    refreshAll()
    S:Print("HealAssist hover keys " .. (h.hoverDev and "|cff55ff55unlocked|r" or "|cffff7777hidden|r") .. " on this account - /reload to update the settings window.")
    return
  end
  if rest == "hots" then S.HealAssistHotReport() return end
  if rest == "ladder" then if combat() then S:Print("HealAssist: after combat.") else S.HealAssistLadder() end return end
  if rest == "test" then
    local l = L()
    if combat() then S:Print("HealAssist: change the test frame after combat.") return end
    if not l.selfTest and classMode() == "off" then S.HAOffLine() return end   -- r66: no frames to test with
    l.selfTest = not l.selfTest
    if l.selfTest then l.on = true end
    if not anchor then buildFrames() else applyLayout() end
    S:Print("HealAssist test frame " .. (l.selfTest and "|cff55ff55on|r - heal yourself on the TEST frame (move the frames with " .. CMD .. " layout)." or "|cffff7777off|r."))
    S:RefreshHealAssist()
    return
  end
  -- r67: who counts as a tank here, and why (also saved as healAssist.tankReport for a bug report)
  if rest == "tanks" then
    local units = {}
    if IsInRaid and IsInRaid() then for i = 1, 40 do units[#units + 1] = "raid" .. i end
    else units[1] = "player"; for i = 1, 4 do units[#units + 1] = "party" .. i end end
    local rep = { at = date and date("%Y-%m-%d %H:%M") or "", rev = REV, inInstance = select(1, try(IsInInstance)) and true or false, rows = {} }
    S:Print("HealAssist - who counts as a tank (and why):")
    for _, u in ipairs(units) do
      local ex = try(UnitExists, u)
      if isSecret(ex) or ex then
        local nm = try(UnitName, u)
        local nameOk = type(nm) == "string" and not isSecret(nm)
        local gOk = S.HARL.guid(u) ~= nil
        local ok, r = pcall(UnitGroupRolesAssigned or function() return nil end, u)
        local role = (ok and isSecret(r)) and "hidden" or tostring(ok and r or "?")
        local why = S.HARL.why(u)
        rep.rows[#rep.rows + 1] = { unit = u, name = nameOk, id = gOk, role = role, tank = why or false }
        S:Print(string.format("  %s: name %s, player id %s, role %s -> %s", u, nameOk and "readable" or "hidden", gOk and "readable" or "hidden", role,
          why and ("|cff55ff55tank|r (" .. why .. ")") or "not a tank"))
      end
    end
    store().tankReport = rep
    return
  end
  if rest == "check" then
    rankCache = nil
    S:Print("HealAssist ranks you know:")
    for _, k in ipairs(classKeys()) do
      local R = ranks(k)
      local t = {}
      for _, r in ipairs(R.list) do t[#t + 1] = r .. "=" .. tostring(R.byRank[r]) end
      print("  " .. sname(k) .. ": " .. (#t > 0 and table.concat(t, ", ") or "|cff777777none|r"))
    end
    local u = exists("target") and "target" or "player"
    local m = missingPct(u)
    print("  " .. (try(UnitName, u) or u) .. " missing: " .. (m and string.format("%.1f%%", m) or "hidden"))
    for _, mod in ipairs(MODS) do for btn = 1, 5 do
      local b = CL().binds[bindKey(mod, btn)]
      if type(b) == "table" and b.kind and b.kind ~= "none" then
        local typ, spell, label = resolve(b, u)
        print("  " .. bindLabel(mod, btn) .. ": " .. tostring(label) .. " |cff888888[" .. tostring(typ) .. " " .. tostring(spell) .. "]|r")
      end
    end end
    print("  in-combat marks / badges: " .. tostring(curveState.ok) .. ", rank click areas: " .. tostring(L().zones and true or false))
    print("  health hidden from addons: " .. tostring(healthHidden(u)) .. " (ranks come from where you click, not from health)")
    local lc = S.HealAssistLastCast and S.HealAssistLastCast()
    if lc then print(string.format("  last cast check: asked Rank %s, game cast Rank %s (%s, by %s)", tostring(lc.want), tostring(lc.got), sname(lc.key), tostring(lc.by))) end
    if (S.HAOddCasts or 0) > 0 then print(string.format("  casts that came out at another rank this session: %d (often a click on another rank area while a heal was still going out)", S.HAOddCasts)) end
    for _, b in ipairs(kids) do
      local bu = b:GetAttribute("unit")
      if b:IsVisible() and bu then
        local pm, rm = S.HealAssistProbe(b), missingPct(bu)
        print(string.format("  probe %s: measures %s missing (game: %s)", tostring(try(UnitName, bu) or bu),
          pm and string.format("%.1f%%", pm) or "?", rm and string.format("%.1f%%", rm) or "?"))
      end
    end
    return
  end
  S:ShowHealAssist()
end)
