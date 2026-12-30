-- Mock harness for HealAssist.lua (texlua / Lua 5.3)
wipe = wipe or function(t) for k in pairs(t) do t[k] = nil end return t end
local errors = 0
local function check(cond, msg) if not cond then errors = errors + 1; print("FAIL: " .. msg) else print("ok   " .. msg) end end

local SECRET = setmetatable({}, { __tostring = function() return "SECRET" end })
-- generic mock object: unknown methods are no-ops
local function mock(extra)
  local o = { __attr = {}, __shown = true, __scripts = {}, __w = 92, __h = 40, __text = "" }
  for k, v in pairs(extra or {}) do o[k] = v end
  return setmetatable(o, { __index = function(t, k)
    if type(k) == "string" and k:match("^%u") then return function() end end
    return nil
  end })
end
local frames = {}
local function newFrame(kind, name, parent, template)
  local f = mock()
  f.__kind, f.__name, f.__tpl = kind, name, template
  function f:SetAttribute(k, v) self.__attr[k] = v; if self.__onattr then self:__onattr(k, v) end end
  function f:GetAttribute(k) return self.__attr[k] end
  function f:IsShown() return self.__shown end
  function f:IsVisible() local o = self; while type(o) == "table" do if not o.__shown then return false end o = o.__parent end return true end
  function f:Show() local was = self.__shown; self.__shown = true; if not was and self.__scripts and self.__scripts.OnShow then self.__scripts.OnShow(self) end end
  function f:Hide() local was = self.__shown; self.__shown = false; if was and self.__scripts and self.__scripts.OnHide then self.__scripts.OnHide(self) end end
  function f:SetShown(v) self.__shown = v and true or false end
  function f:GetName() return self.__name end
  function f:GetWidth() return self.__w end
  function f:GetHeight() return self.__h end
  function f:SetSize(w, h) self.__w, self.__h = w, h end
  function f:SetWidth(w) self.__w = w end
  function f:GetFrameLevel() return 1 end
  function f:GetPoint() return "LEFT", nil, "LEFT", 10, 20 end
  function f:SetScript(k, fn) self.__scripts[k] = fn end
  function f:GetScript(k) return self.__scripts[k] end
  function f:HookScript(k, fn) self.__scripts[k] = fn end
  function f:CreateTexture() return newFrame("Texture") end
  function f:CreateFontString() local fs = newFrame("FontString"); function fs:SetText(t) self.__text = t end; function fs:GetText() return self.__text end; return fs end
  function f:SetText(t) self.__text = t end
  function f:GetText() return self.__text end
  function f:HasFocus() return false end
  function f:GetChecked() return self.__checked end
  function f:SetChecked(v) self.__checked = v end
  f.__parent = parent
  if kind == "StatusBar" then
    f.__v, f.__max = 1, 1
    f.__tex = newFrame("Texture"); f.__tex.__bar = f
    function f:GetStatusBarTexture() return self.__tex end
    function f:SetMinMaxValues(a, b2) if b2 == SECRET then b2 = 1000 end if type(b2) == "table" and b2.v then b2 = b2.v end self.__max = b2 end
    function f:SetValue(v)
      if v == SECRET then local u = self.__parent and self.__parent.__attr.unit; v = units[u] and units[u].hp or 0; self.__max = units[u] and units[u].max or 1 end
      if type(v) == "table" and v.v then v = v.v end
      self.__v = v
    end
  end
  if kind == "Frame" and template == nil then
    function f:SetPoint(pt, rel) if type(rel) == "table" and rel.__bar then self.__tex = rel end end
  end
  if template == "SecureFrameTemplate" then
    -- the game's rule: protected frames can't be anchored to regions (textures)
    function f:SetPoint(pt, rel) if type(rel) == "table" and rel.__kind == "Texture" then error("Action[SetPoint] failed because[Cannot anchor protected frames to regions]") end end
    function f:SetAllPoints(rel)
      if os.getenv("HA_REFUSE") then error("Action[SetPoint] failed because[refused in test]") end
      if rel and rel.__kind == "Texture" then error("Cannot anchor protected frames to regions") end
      if rel and rel.__kind ~= "StatusBar" and rawget(rel, "__tex") then self.__tex = rel.__tex end
    end
    function f:GetWidth()
      local W = 90
      if self.__tex then local bar = self.__tex.__bar; return W * (bar.__v / math.max(1, bar.__max)) end
      return W
    end
  end
  if kind == "AuraContainer" then
    if NO_AURA_CONTAINER then error("Unknown frame type 'AuraContainer'") end
    f.__kids2 = {}
    function f:AddAuraSlot(key, filter, opts)
      self.__filter = filter
      local btn = newFrame("AuraButton")
      btn.__dispel = {}
      function btn:AddDispelTypeTexture(tx, o) table.insert(self.__dispel, { t = tx, o = o }) end
      function btn:SetDispelTypeText(fs, o) self.__dtext = fs end
      table.insert(self.__kids2, btn)
      if opts and opts.initializeFrame then opts.initializeFrame(btn) end
    end
    function f:GetChildren() return (table.unpack or unpack)(self.__kids2) end
    function f:SetUnit(u) self.__unit = u end
  end
  if template == "SecureHandlerBaseTemplate" then
    f.__refs = {}
    function f:SetFrameRef(l, fr) self.__refs[l] = fr end
    function f:GetFrameRef(l) return self.__refs[l] end
    function f:WrapScript(fr, script, body) fr.__wraps = fr.__wraps or {}; fr.__wraps[script] = body; if script == "OnClick" then fr.__clicks = fr.__clicks or {}; table.insert(fr.__clicks, body); fr.__wrap = fr.__wrap or body end; fr.__owner = self end
  end
  frames[#frames + 1] = f
  if name then _G[name] = f end
  -- secure group header: build 40 kids on startingIndex -39
  if template == "SecureGroupHeaderTemplate" then
    f.__onattr = function(self, k, v)
      if k == "startingIndex" and type(v) == "number" and v < 0 and not rawget(self, "__kids") then
        self.__kids = {}
        for i = 1, 1 - v do
          local b = newFrame("Button", name .. "UnitButton" .. i, self, "SecureUnitButtonTemplate")
          b.__shown = false
          self.__attr["child" .. i] = b
          self.__kids[i] = b
        end
      end
    end
  end
  return f
end
CreateFrame = newFrame
-- r51: state drivers ("[group:raid] show; hide", "[nocombat] hide; show") evaluated by the mock
DRIVERS = {}
local function evalDriver(cond)
  for clause in (cond .. ";"):gmatch("%s*([^;]-)%s*;") do
    local c, act = clause:match("^%[([^%]]*)%]%s*(%a+)$")
    if not c then act = clause:match("^(%a+)$"); c = "" end
    local okc = true
    for part in c:gmatch("[^,]+") do
      part = part:gsub("^%s+", ""):gsub("%s+$", "")
      if part == "group:raid" then okc = okc and IsInRaid()
      elseif part == "nocombat" then okc = okc and not InCombatLockdown()
      elseif part == "combat" then okc = okc and InCombatLockdown() end
    end
    if okc and act then return act end
  end
  return "hide"
end
function RegisterStateDriver(f, kind, cond) DRIVERS[f] = cond; if evalDriver(cond) == "show" then f:Show() else f:Hide() end end
function UnregisterStateDriver(f) DRIVERS[f] = nil end
function UpdateDrivers() for f, cond in pairs(DRIVERS) do if evalDriver(cond) == "show" then f:Show() else f:Hide() end end end
UIParent = newFrame("Frame", "UIParent")
GameTooltip = newFrame("GameTooltip")
STANDARD_TEXT_FONT = "x"
function GameTooltip_SetDefaultAnchor() end
time = os.time
function GetTime() return os.clock() end
date = os.date
C_Timer = { After = function(_, fn) fn() end, NewTicker = function() return {} end }

-- world state
local inCombat = false

function InCombatLockdown() return inCombat end
units = {
  player = { name = "Me", hp = 1000, max = 1000, x = 0, y = 0 },
  party1 = { name = "Tank", hp = 1000, max = 1000, x = 5, y = 0 },
  party2 = { name = "Rogue", hp = 1000, max = 1000, x = 8, y = 3 },
  party3 = { name = "Far", hp = 1000, max = 1000, x = 200, y = 0 },
}
local secretMode = false
function issecretvalue(v) return v == SECRET or (type(v) == "table" and getmetatable(v) ~= nil and getmetatable(v).__box == true) end
function UnitExists(u) return units[u] ~= nil end
function UnitHealth(u) if secretMode then return SECRET end return units[u] and units[u].hp end
function UnitHealthMax(u) if secretMode then return SECRET end return units[u] and units[u].max end
function UnitName(u) return units[u] and units[u].name end
function UnitClass(u) return "Shaman", "SHAMAN" end
function UnitIsDeadOrGhost() return false end
function UnitIsDead() return false end
function UnitIsGhost() return false end
function UnitIsConnected() return true end
function UnitIsUnit(a, b) return a == b end
function UnitInRange(u) return true, true end
function UnitPosition(u) local d = units[u]; if not d then return nil end return d.y, d.x, 0, 1 end
function IsInRaid() return false end
function GetNumGroupMembers() return 4 end
local known = { [331] = true, [332] = true, [547] = true, [913] = true, [939] = true, [8004] = true, [8008] = true, [1064] = true, [10622] = true }
function IsPlayerSpell(id) return known[id] or false end
local NAMES = { [331] = "Healing Wave", [8004] = "Lesser Healing Wave", [1064] = "Chain Heal" }
function GetSpellInfo(id) return NAMES[id] or ("Spell" .. id) end
function GetSpellTexture() return 1 end
RAID_CLASS_COLORS = { SHAMAN = { r = 0, g = 0.44, b = 0.87 } }
function print(...) io.write(table.concat((function(...) local t = {} for i = 1, select("#", ...) do t[i] = tostring(select(i, ...)) end return t end)(...), " "), "\n") end
_print = print

-- addon namespace + UI stub
local S = { db = { global = {} } }
local listeners, events, commands = {}, {}, {}
function S:On(e, fn) events[e] = events[e] or {}; table.insert(events[e], fn) end
function S:Listen(m, fn) listeners[m] = listeners[m] or {}; table.insert(listeners[m], fn) end
function S:AddCommand(c, a, d, fn) commands[c] = fn end
function S:Print(m) print("[CC] " .. tostring(m)) end
function S.Trim(s) return (tostring(s or ""):gsub("^%s+", ""):gsub("%s+$", "")) end
function S:ModuleRev(n, r) S.rev = r end
-- (Lua 5.1's xpcall passes no arguments: the handler is called through a closure)
local function fire(e, ...)
  local args = { n = select("#", ...), ... }
  for _, fn in ipairs(events[e] or {}) do
    local ok, err = xpcall(function() return fn(e, (table.unpack or unpack)(args, 1, args.n)) end, debug.traceback)
    if not ok then error(err) end
  end
end
local function listen(m) for _, fn in ipairs(listeners[m] or {}) do fn() end end

local UI = { ICON = setmetatable({}, { __index = function(_, k) return "i_" .. k end }) }
function UI:Theme() return { gold = { 1, 0.8, 0.2 }, text = { 1, 1, 1 }, muted = { 0.5, 0.5, 0.5 } } end
function UI:Text(parent) return parent:CreateFontString() end
function UI:Window(name) local w = newFrame("Frame", name); w.__shown = false; return w end
function UI:Button(parent, text, w, h, onClick) local b = newFrame("Button"); b.click = onClick; return b end
function UI:PrimaryButton(parent, text, w, h, onClick) local b = newFrame("Button"); b.click = onClick; return b end
function UI:Check(parent, label, checked, onChange) local c = newFrame("CheckButton"); c.change = onChange; c.__checked = checked; c.label = c:CreateFontString(); return c end
function UI:Slider(parent, w, label, lo, hi, step, value, onChange)
  local s = newFrame("Slider"); s.v = value; s.change = onChange
  function s:SetValue(v) self.v = v end
  function s:GetValue() return self.v end
  return s
end
function UI:Edit() return newFrame("EditBox") end
function UI:Dropdown(parent, w, options, selected, onSelect)
  local d = newFrame("Button"); d.text = d:CreateFontString(); d.options = options; d.select = onSelect
  function d:SetValue(v) self.value = v end
  return d
end
function UI:Scroll() local sf = newFrame("ScrollFrame"); return sf, newFrame("Frame") end
function UI:SubTabs(parent, names, onSelect)
  local t = newFrame("Frame"); function t:Select(i) self.current = i; onSelect(i) end; return t
end
function UI:Tip() end
function UI:Confirm(text, fn) fn() end
S.UI = UI
S.report = function(e) print("REPORT: " .. tostring(e)) end

-- ===================== class modes: heal / cure (no heals, has a cure) / off =====================
local FILE = arg[1] or "HealAssist.lua"
local CLASS = "SHAMAN"
function UnitClass() return CLASS:sub(1, 1) .. CLASS:sub(2):lower(), CLASS end
NAMES[475] = "Remove Lesser Curse"; NAMES[12345] = "Bandage Toss"
local function newS()
  local s = { db = { global = {} }, UI = UI, report = S.report }
  local ev, li, cm = {}, {}, {}
  function s:On(e, fn) ev[e] = ev[e] or {}; table.insert(ev[e], fn) end
  function s:Listen(m, fn) li[m] = li[m] or {}; table.insert(li[m], fn) end
  function s:AddCommand(c, a, d, fn) cm[c] = fn end
  s.printed = {}
  function s:Print(m) table.insert(self.printed, tostring(m)) end
  s.Trim = S.Trim
  function s:ModuleRev(n, r) s.rev = r end
  s.fire = function(e, ...) for _, fn in ipairs(ev[e] or {}) do fn(e, ...) end end
  s.listen = function(m) for _, fn in ipairs(li[m] or {}) do fn() end end
  s.cmd = cm
  return s
end
local function boot(cls, knownIds)
  CLASS = cls
  for k in pairs(known) do known[k] = nil end
  for _, id in ipairs(knownIds or {}) do known[id] = true end
  _G.CC_HealAssistGroup, _G.CC_HealAssistAnchor, _G.CC_HealAssist = nil, nil, nil
  local s = newS()
  assert(loadfile(FILE))("CommandCenter", s)
  s.listen("LOGIN")
  return s
end
local function anyPrinted(s, pat) for _, m in ipairs(s.printed) do if m:find(pat) then return true end end end

-- Mage with Remove Lesser Curse: decurse frames
local m = boot("MAGE", { 475 })
check(m.HealAssistMode() == "cure", "Mage (no heals, has a cure) -> cure mode")
local binds = m.db.global.healAssist.classes.MAGE.binds
check(binds["|1"].kind == "cure" and binds["|1"].cure == "Remove Lesser Curse", "left click = Remove Lesser Curse")
check(binds["|2"].kind == "menu" and binds["shift|1"].kind == "target", "right click = menu, Shift-left = target")
local hdr = _G.CC_HealAssistGroup
check(hdr ~= nil and hdr:IsShown(), "Mage gets frames")
local kb = hdr.__kids[1]; kb.__attr.unit = "party1"; kb.__shown = true
m.HealAssistRefreshAll()
check(kb.__attr.type1 == "spell" and kb.__attr.spell1 == 475, "the frame's left click casts the cure (spell 475)")
check(anyPrinted(m, "decurse frames"), "tells once that it's in decurse mode")
local t, v, label = m.HealAssistResolve({ kind = "cure", cure = "Remove Lesser Curse" }, "party1")
check(t == "spell" and v == 475 and label:find("Curse"), "cure click resolves with its types (" .. tostring(label) .. ")")
-- not learned yet (low level)
local m0 = boot("MAGE", {})
check(m0.HealAssistMode() == "cure", "Mage before learning the cure is still in cure mode")
local t0, _, l0 = m0.HealAssistResolve({ kind = "cure", cure = "Remove Lesser Curse" }, "party1")
check(t0 == "none" and l0:find("not learned"), "cure not learned yet -> nothing, marked not learned")
-- an existing Mage still on the old target / menu defaults is moved to cure clicks
CLASS = "MAGE"
local m1 = newS()
m1.db.global.healAssist = { classes = { MAGE = { binds = { ["|1"] = { kind = "target" }, ["|2"] = { kind = "menu" }, ["ctrl|1"] = { kind = "target" }, ["ctrl|2"] = { kind = "menu" } } } } }
_G.CC_HealAssistGroup, _G.CC_HealAssistAnchor = nil, nil
assert(loadfile(FILE))("CommandCenter", m1); m1.listen("LOGIN")
check(m1.db.global.healAssist.classes.MAGE.binds["|1"].kind == "cure", "old Mage defaults upgraded to the cure click")
-- but a Mage who set their own clicks keeps them
local m2 = newS()
m2.db.global.healAssist = { classes = { MAGE = { binds = { ["|1"] = { kind = "menu" } } } } }
_G.CC_HealAssistGroup, _G.CC_HealAssistAnchor = nil, nil
assert(loadfile(FILE))("CommandCenter", m2); m2.listen("LOGIN")
check(m2.db.global.healAssist.classes.MAGE.binds["|1"].kind == "menu", "own clicks are kept")

-- Warrior: no heals, no cures -> off
local w = boot("WARRIOR", {})
check(w.HealAssistMode() == "off", "Warrior -> off")
check(_G.CC_HealAssistGroup == nil, "no frames for a Warrior")
check(anyPrinted(w, "off on this character"), "says HealAssist is off on this character")
w.printed = {}; w.listen("LOGIN")
check(not anyPrinted(w, "off on this character"), "says it only once")
-- ...until they add a spell of their own
known[12345] = true
check(w.HealAssistAddSpell(12345) == true, "Warrior adds a spell")
check(w.HealAssistMode() == "heal" and _G.CC_HealAssistGroup ~= nil, "frames appear once the class has a spell")

-- a healer stays a healer
local sh = boot("SHAMAN", { 331, 526 })
check(sh.HealAssistMode() == "heal", "Shaman -> heal mode")
check(sh.db.global.healAssist.classes.SHAMAN.binds["|1"].kind == "smart", "healer clicks: left = rank by where you click (r47: was auto)")

-- a Shaman who had added Riptide as a spell of their own: folded into the built-in Riptide, clicks moved
CLASS = "SHAMAN"
local sr = newS()
sr.db.global.healAssist = { classes = { SHAMAN = { custom = { { id = 1239243, name = "Riptide" } },
  binds = { ["|1"] = { kind = "auto", key = "HW" }, ["shift|2"] = { kind = "smart", key = "X1239243" } } } } }
_G.CC_HealAssistGroup, _G.CC_HealAssistAnchor = nil, nil
assert(loadfile(FILE))("CommandCenter", sr); sr.listen("LOGIN")
local sc = sr.db.global.healAssist.classes.SHAMAN
check(#sc.custom == 0 and sc.binds["shift|2"].key == "RT", "own Riptide folded into the built-in one, its click moved to it")
check(anyPrinted(sr, "built in now"), "tells the player once")
-- heal-over-time timers per class (Mine): Paladin has none, Shaman has Riptide, Druid has Wild Growth
for _, c in ipairs({ { "PALADIN", false }, { "SHAMAN", true }, { "DRUID", true }, { "PRIEST", true } }) do
  local s = boot(c[1], {})
  check(s.HealAssistHotsMine() == c[2], c[1] .. (c[2] and " has" or " has no") .. " heal over time of its own")
end
-- r41: Riptide's ranks as the game numbers them (rune id 408521 = Rank 1, 1239242 = Rank 2)
do
  local sh = boot("SHAMAN", { 408521, 1239242 })
  local k, r = sh.HealAssistIdInfo(1239242)
  check(k == "RT" and r == 2, "r41: Riptide 1239242 is Rank 2 (was read as Rank 1): " .. tostring(k) .. " " .. tostring(r))
  k, r = sh.HealAssistIdInfo(408521)
  check(k == "RT" and r == 1, "r41: Riptide 408521 is Rank 1")
end
-- raid hover key 5 ("group heal"): only classes that have one
for _, c in ipairs({ { "PALADIN", "none" }, { "DRUID", "none" }, { "SHAMAN", "max" }, { "PRIEST", "max" } }) do
  local s = boot(c[1], {})
  local kb = s.HealAssistRaid.keyBind({ key = "5", spell = "group", rank = "smart" })
  check(kb and kb.kind == c[2], c[1] .. ": raid key 5 (group heal) -> " .. tostring(kb and kb.kind))
end
-- r48: which group heal the Shift + hover reach glow uses per class
for _, c in ipairs({ { "PRIEST", { 596 }, "POH" }, { "DRUID", { 408120 }, "WG" }, { "SHAMAN", { 1064 }, "CH" }, { "PALADIN", { 635 }, nil }, { "SHAMAN", { 331 }, nil } }) do
  local s2 = boot(c[1], c[2])
  check(s2.HealAssistReachKey and s2.HealAssistReachKey() == c[3], "r48: " .. c[1] .. " reach spell = " .. tostring(c[3]) .. " (got " .. tostring(s2.HealAssistReachKey and s2.HealAssistReachKey()) .. ")")
end

-- r52: built-in heals per class; "maybe" spells only when known; Penance found by name
do
  C_Spell = { GetSpellInfo = function(n) if n == "Penance" then return { spellID = 47540, name = "Penance" } end end }
  NAMES[17] = "Power Word: Shield"; NAMES[2050] = "Lesser Heal"; NAMES[47540] = "Penance"
  local pr = boot("PRIEST", { 2050, 17 })
  local has = {}
  for _, o in ipairs(pr.HealAssistSpellOptions()) do has[o.value] = o.text end
  check(has.LH and has.PWS and not has.PEN and not has.POM and not has.HW and has.__add, "r52: Priest menu: Lesser Heal + Power Word: Shield, no unknown Penance / Prayer of Mending, no Shaman spells, add-a-spell")
  pr = boot("PRIEST", { 2050, 17, 47540 })
  has = {}
  for _, o in ipairs(pr.HealAssistSpellOptions()) do has[o.value] = o.text end
  check(has.PEN and not has.PEN:find("not learned"), "r52: Penance (found by name) listed once known")
  local kb = _G.CC_HealAssistGroup.__kids[1]; kb.__attr.unit = "party1"; kb.__shown = true
  pr.db.global.healAssist.classes.PRIEST.binds["shift|2"] = { kind = "max", key = "PEN" }
  pr.HealAssistRefreshAll()
  check(kb.__attr["shift-spell2"] == 47540, "r52: a click casts Penance: " .. tostring(kb.__attr["shift-spell2"]))
  local pal = boot("PALADIN", { 635 })
  has = {}
  for _, o in ipairs(pal.HealAssistSpellOptions()) do has[o.value] = true end
  check(has.HL and has.LOH and not has.HS and not has.PWS, "r52: Paladin: Holy Light, Lay on Hands listed; no unknown Holy Shock, no Priest spells")
  C_Spell = nil
end
-- r66 (B3): an imported hover-key list with 3 rows / a hole can't break the Raid tab; one page that errors
-- doesn't take the window down
do
  CLASS = "SHAMAN"
  for k in pairs(known) do known[k] = nil end
  for _, id in ipairs({ 331, 8004, 1064 }) do known[id] = true end
  local s3 = newS()
  s3.db.global.healAssist = { hoverDev = true, look = { raid = { keys = true, keyList = { { key = "1", spell = "main", rank = "top" }, { key = "2", spell = "main", rank = "top" }, [4] = { key = "4", spell = "main", rank = "top" } } } } }
  _G.CC_HealAssistGroup, _G.CC_HealAssistAnchor, _G.CC_HealAssist = nil, nil, nil
  assert(loadfile(FILE))("CommandCenter", s3); s3.listen("LOGIN")
  local okW, errW = pcall(s3.ShowHealAssist, s3)
  local win = _G.CC_HealAssist
  local okT = okW and win and win.tabs and pcall(win.tabs.Select, win.tabs, 5)
  check(okW and okT, "r66: saved hover keys with 3 rows and a hole: the window and its Raid tab build (" .. tostring(errW) .. ")")
  local kl = s3.HealAssistRaid.cfg().keyList
  check(#kl == 5 and kl[3].spell == "none" and kl[3].key == "" and kl[4].key == "4" and kl[5].spell == "none", "r66: the list is padded to 5 rows (the missing ones cast nothing)")
  -- a page builder that errors: the others still build, the error is saved
  local s4 = newS()
  _G.CC_HealAssistGroup, _G.CC_HealAssistAnchor, _G.CC_HealAssist = nil, nil, nil
  assert(loadfile(FILE))("CommandCenter", s4); s4.listen("LOGIN")
  s4.HAP.build = function() error("r66 test: broken page") end
  local okB = pcall(s4.ShowHealAssist, s4)
  local w4 = _G.CC_HealAssist
  local allTabs = okB and w4 and w4.tabs and true
  if allTabs then for i = 1, 6 do if not pcall(w4.tabs.Select, w4.tabs, i) then allTabs = false end end end
  local errs = s4.db.global.healAssist.errs
  check(allTabs and type(errs) == "table" and errs[1] and tostring(errs[1].msg):find("broken page"), "r66: one page that can't be built: the window and its other tabs still work, the error is saved")
end
-- r66 (B6): a class with nothing to cast gets no frames from test mode / the TEST frame / a profile switch;
-- no secure frames are made in a fight
do
  local w6 = boot("WARRIOR", {})
  w6.printed = {}
  w6.cmd.heal("test")
  check(_G.CC_HealAssistAnchor == nil and anyPrinted(w6, "off on this character") and not w6.db.global.healAssist.look.selfTest, "r66: Warrior + /healassist test: no frames, the off line")
  w6.printed = {}
  w6.HealAssistTest(true)
  check(_G.CC_HealAssistAnchor == nil and not w6.HATestState.on and anyPrinted(w6, "off on this character"), "r66: Warrior + test mode: no frames, the off line")
  w6.HAP.applied()
  check(_G.CC_HealAssistAnchor == nil, "r66: Warrior + a profile switch: no frames")
  -- buildFrames in a fight: nothing made
  local s6 = boot("SHAMAN", { 331 })
  _G.CC_HealAssistGroup, _G.CC_HealAssistAnchor = nil, nil
  local s7 = newS()
  CLASS = "SHAMAN"
  assert(loadfile(FILE))("CommandCenter", s7)
  inCombat = true
  s7.HealAssistBuildFrames()
  check(_G.CC_HealAssistAnchor == nil, "r66: no frames are built in a fight")
  inCombat = false
  s7.HealAssistBuildFrames()
  check(_G.CC_HealAssistAnchor ~= nil, "r66: they are after it")
end
-- r66 (B10 + Binding Heal): Penance / Light's Vigil have WoW Forever's rank ids; by-name casting falls back to
-- the id when the spellbook has no "Rank N"; Binding Heal built in (listed once known)
do
  NAMES[402174] = "Penance"; NAMES[1240720] = "Penance"; NAMES[1240721] = "Penance"; NAMES[2050] = "Lesser Heal"
  for i = 1240770, 1240774 do NAMES[i] = "Binding Heal" end
  NAMES[1310911] = "Light's Vigil"; NAMES[1311590] = "Light's Vigil"; NAMES[635] = "Holy Light"
  local pr = boot("PRIEST", { 2050, 402174, 1240720 })
  local R = pr.HARK.get("PEN")
  check(R and #R.list == 2 and R.list[1] == 1 and R.list[2] == 2 and R.max == 2, "r66: Penance ranks 1-2 from its ids")
  local kb = _G.CC_HealAssistGroup.__kids[1]; kb.__attr.unit = "party1"; kb.__shown = true
  local c = pr.db.global.healAssist.classes.PRIEST
  c.binds["shift|2"] = { kind = "max", key = "PEN" }
  pr.db.global.healAssist.look.castBy = "id"; pr.HealAssistRefreshAll()
  check(kb.__attr["shift-spell2"] == 1240720, "r66: by id: the top Penance rank casts 1240720 (" .. tostring(kb.__attr["shift-spell2"]) .. ")")
  pr.db.global.healAssist.look.castBy = "name"; pr.HealAssistRefreshAll()
  check(kb.__attr["shift-spell2"] == 1240720, "r66: by name with no \"Rank N\" in the spellbook: still the id (" .. tostring(kb.__attr["shift-spell2"]) .. ")")
  -- the spellbook does say "Rank N": by name then
  C_SpellBook = { GetNumSpellBookSkillLines = function() return 1 end,
    GetSpellBookSkillLineInfo = function() return { itemIndexOffset = 0, numSpellBookItems = 2 } end,
    GetSpellBookItemInfo = function(j) return { spellID = j == 1 and 402174 or 1240720, name = "Penance" } end,
    GetSpellBookItemName = function(j) return "Penance", "Rank " .. j end }
  local pr2 = boot("PRIEST", { 2050, 402174, 1240720 })
  local kb2 = _G.CC_HealAssistGroup.__kids[1]; kb2.__attr.unit = "party1"; kb2.__shown = true
  pr2.db.global.healAssist.classes.PRIEST.binds["shift|2"] = { kind = "max", key = "PEN" }
  pr2.db.global.healAssist.look.castBy = "name"; pr2.HealAssistRefreshAll()
  check(kb2.__attr["shift-spell2"] == "Penance(Rank 2)", "r66: by name with \"Rank 2\" in the spellbook: Penance(Rank 2) (" .. tostring(kb2.__attr["shift-spell2"]) .. ")")
  C_SpellBook = nil
  -- an own copy of Penance (402174) with raid hover key 4 on it folds into the built-in one
  CLASS = "PRIEST"
  for k in pairs(known) do known[k] = nil end
  for _, id in ipairs({ 2050, 402174 }) do known[id] = true end
  local s3 = newS()
  s3.db.global.healAssist = { classes = { PRIEST = { custom = { { id = 402174, name = "Penance" } }, binds = { ["|3"] = { kind = "smart", key = "X402174" } } } },
    hoverDev = true, look = { raid = { keys = true, keyList = { { key = "1", spell = "main" }, { key = "2", spell = "main" }, { key = "3", spell = "main" }, { key = "4", spell = "X402174", rank = "top" }, { key = "5", spell = "group" } } } } }
  _G.CC_HealAssistGroup, _G.CC_HealAssistAnchor, _G.CC_HealAssist = nil, nil, nil
  assert(loadfile(FILE))("CommandCenter", s3); s3.listen("LOGIN")
  s3.HealAssistRefreshAll()
  local cc = s3.db.global.healAssist.classes.PRIEST
  check(#cc.custom == 0 and cc.binds["|3"].key == "PEN" and s3.HealAssistRaid.cfg().keyList[4].spell == "PEN", "r66: an own Penance copy folds into the built-in one, clicks and hover key 4 follow")
  -- Light's Vigil: its casts are its ranks
  local pal = boot("PALADIN", { 635, 1310911, 1311590 })
  local RL = pal.HARK.get("LV")
  check(RL and #RL.list == 2 and RL.byRank[2] == 1311590, "r66: Light's Vigil ranks from its cast ids")
  -- Binding Heal: listed once known, with its ranks
  local p0 = boot("PRIEST", { 2050 })
  local has = {}
  for _, o in ipairs(p0.HealAssistSpellOptions()) do has[o.value] = true end
  check(not has.BH, "r66: Binding Heal not listed before it is known")
  local p1 = boot("PRIEST", { 2050, 1240770, 1240771, 1240772 })
  has = {}
  for _, o in ipairs(p1.HealAssistSpellOptions()) do has[o.value] = true end
  local RB = p1.HARK.get("BH")
  check(has.BH and RB and RB.max == 3 and RB.byRank[3] == 1240772, "r66: Binding Heal listed once known, ranks 1-3")
  check(p0.HEALASSIST_SPELLS and p0.HEALASSIST_SPELLS.BH and p0.HEALASSIST_SPELLS.BH.maybe and p0.HEALASSIST_SPELLS.BH.class == "PRIEST", "r66: Binding Heal is a priest 'shown once known' spell")
end
-- r66 (user item 4): the Auras page fits for Priests and Druids (3 cures each)
do
  NAMES[527] = "Dispel Magic"; NAMES[552] = "Abolish Disease"; NAMES[528] = "Cure Disease"
  NAMES[2782] = "Remove Curse"; NAMES[2893] = "Abolish Poison"; NAMES[8946] = "Cure Poison"; NAMES[5185] = "Healing Touch"
  for _, c in ipairs({ { "PRIEST", { 2050, 527, 552, 528 } }, { "DRUID", { 5185, 2782, 2893, 8946 } } }) do
    local s = boot(c[1], c[2])
    s:ShowHealAssist()
    local win = _G.CC_HealAssist
    local ap = win.pages[4]
    win.tabs:Select(4)
    check(ap.bottomY and s.HAPaneH and ap.bottomY > -s.HAPaneH, "r66: " .. c[1] .. ": the Auras page fits (ends at " .. tostring(ap.bottomY) .. " of -" .. tostring(s.HAPaneH) .. ")")
    check(ap.list.__text:find("Your cures:", 1, true) and ap.list.__text:find("not used", 1, true), "r66: " .. c[1] .. ": cures on one line with the unused one")
    check(ap.soul.__shown == (c[1] == "PRIEST"), "r66: " .. c[1] .. ": Weakened Soul shown to priests only")
  end
end
print(errors == 0 and "ALL PASSED (modes)" or (errors .. " FAILED (modes)"))
os.exit(errors == 0 and 0 or 1)
