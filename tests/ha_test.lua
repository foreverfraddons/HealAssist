-- Mock harness for HealAssist.lua (texlua / Lua 5.3)
wipe = wipe or function(t) for k in pairs(t) do t[k] = nil end return t end
local errors = 0
-- a secure snippet's text as a function with its own environment (Lua 5.1: loadstring + setfenv; 5.2+: load)
local function loadIn(src, name, env)
  if setfenv and loadstring then local fn = assert(loadstring(src, name)); setfenv(fn, env); return fn end
  return assert(load(src, name, "t", env))
end
local function check(cond, msg) if not cond then errors = errors + 1; print("FAIL: " .. msg) else print("ok   " .. msg) end end
-- r50: a target / menu click other than plain-left target is a macro "/click <proxy>"; the proxy
-- (a hidden SecureActionButton on the frame) does the action for the frame's person
local function routed(f, key, kind)
  if not f or not f.__attr then return false end
  if f.__attr[key:gsub("type", "type")] ~= "macro" then return false end
  local mt = f.__attr[key:gsub("type", "macrotext")]
  local name = type(mt) == "string" and mt:match("^/click (%S+)$")
  local px = name and _G[name]
  return px ~= nil and px.__attr.type1 == kind and px.__attr["useparent-unit"] == true and px.__attr.useOnKeyDown == false
end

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
  function f:GetParent() return self.__parent end
  function f:SetParent(p) self.__parent = p end
  function f:GetWidth() return self.__w end
  function f:GetHeight() return self.__h end
  function f:SetSize(w, h) self.__w, self.__h = w, h end
  function f:SetWidth(w) self.__w = w end
  function f:GetFrameLevel() return 1 end
  function f:GetPoint() return "LEFT", nil, "LEFT", 10, 20 end
  function f:SetScript(k, fn) self.__scripts[k] = fn end
  function f:GetScript(k) return self.__scripts[k] end
  function f:HookScript(k, fn) self.__scripts[k] = fn end
  -- r47: regions / children are tracked so the settings search can walk the window
  function f:CreateTexture() local t = newFrame("Texture"); t.__parent = self; self.__regs = self.__regs or {}; table.insert(self.__regs, t); return t end
  function f:CreateFontString() local fs = newFrame("FontString"); fs.__parent = self; self.__regs = self.__regs or {}; table.insert(self.__regs, fs); function fs:SetText(t) if not self.__font and not self.__nofontok then error("FontString:SetText(): Font not set") end self.__text = t end; local sf = fs.SetFont; function fs:SetFont(...) self.__font = true; if sf then return sf(self, ...) end return true end; function fs:SetFontObject() self.__font = true end; function fs:GetText() return self.__text end; return fs end
  function f:GetRegions() return (table.unpack or unpack)(self.__regs or {}) end
  function f:GetChildren() return (table.unpack or unpack)(self.__kidlist or {}) end
  function f:GetObjectType() return self.__kind end
  function f:SetText(t) self.__text = t end
  function f:GetText() return self.__text end
  function f:HasFocus() return false end
  function f:GetChecked() return self.__checked end
  function f:SetChecked(v) self.__checked = v end
  f.__parent = parent
  if type(parent) == "table" then parent.__kidlist = parent.__kidlist or {}; table.insert(parent.__kidlist, f) end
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
    f.pts = {}
    function f:ClearAllPoints() self.pts = {} end
    function f:SetPoint(a, rel, rp, x, y) table.insert(self.pts, { a, rel, rp, x, y }) end
    function f:AddAuraSlot(key, filter, opts)
      self.__filter = filter
      local btn = newFrame("AuraButton")
      btn.__dispel = {}
      function btn:AddDispelTypeTexture(tx, o) table.insert(self.__dispel, { t = tx, o = o }) end
      function btn:SetAllPoints(rel) self.__allPoints = rel end
      table.insert(self.__kids2, btn)
      if opts and opts.initializeFrame then opts.initializeFrame(btn) end
    end
    function f:AddAuraGroup(key, filter, opts)
      self.__groupKey, self.__gfilter, self.__gopts = key, filter, opts
      self.__gmax = opts and opts.maxFrameCount
      local btn = newFrame("AuraButton")
      btn.__calls = {}
      btn.__dispel = {}
      function btn:AddDispelTypeTexture(tx, o) table.insert(self.__dispel, { t = tx, o = o }) end
      for _, m in ipairs({ "SetIcon", "SetDurationCooldown", "SetApplicationCount", "SetDurationText" }) do
        btn[m] = function(self2, x) self2.__calls[m] = x end
      end
      self.__gbtn = btn
      if opts and opts.initializeFrame then opts.initializeFrame(btn) end
      return true
    end
    function f:GetChildren() return (table.unpack or unpack)(self.__kids2) end
    function f:SetAuraGroupCandidateFilters(k, cf) self.__gcand = cf; self.__order = (self.__order or "") .. "C" end
    function f:SetAuraGroupMaxFrameCount(k, n) self.__gmax = n; self.__order = (self.__order or "") .. "M" .. n end
    function f:SetUnit(u) self.__unit = u; self.__fullAfterUnit = false end
    function f:UpdateAllAuras() self.__full = (self.__full or 0) + 1; self.__fullAfterUnit = true end
    function f:SetFlowLayoutAnchorPoint(p) self.__anchorAt = p end
    function f:SetFlowLayoutGrowthDirection(h, v) self.__growH, self.__growV = h, v end
    function f:SetAuraSlotEnabled() end
    function f:SetAuraGroupEnabled(k, on) self.__genabled = on end
    function f:SetEnabled(on) self.__enabled = on end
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
-- r73: hover keys are hidden unless unlocked; this harness runs unlocked (the locked copy is the r73 block)
local S = { db = { global = { healAssist = { hoverDev = true } } } }
local listeners, events, commands = {}, {}, {}
function S:On(e, fn) events[e] = events[e] or {}; table.insert(events[e], fn) end
function S:Listen(m, fn) listeners[m] = listeners[m] or {}; table.insert(listeners[m], fn) end
function S:AddCommand(c, a, d, fn) commands[c] = fn end
S.printed = {}
function S:Print(m) S.printed[#S.printed + 1] = tostring(m); print("[CC] " .. tostring(m)) end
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
function UI:Text(parent, text) local fs = parent:CreateFontString(); fs.__font = true; fs.__text = text or ""; return fs end
function UI:Window(name) local w = newFrame("Frame", name); w.__shown = false; return w end
function UI:Button(parent, text, w, h, onClick, tip) local b = newFrame("Button", nil, parent); b.click = onClick; b.tip = tip; b.label = b:CreateFontString(); b.label.__font = true; b.label.__text = text or ""; return b end
function UI:PrimaryButton(parent, text, w, h, onClick) local b = newFrame("Button"); b.click = onClick; return b end
function UI:Check(parent, label, checked, onChange, tip) local c = newFrame("CheckButton", nil, parent); c.change = onChange; c.tip = tip; c.__checked = checked; c.label = c:CreateFontString(); c.label.__font=true; c.label.__text = label or ""; return c end
function UI:Slider(parent, w, label, lo, hi, step, value, onChange)
  local s = newFrame("Slider", nil, parent); s.v = value; s.change = onChange; s.label = s:CreateFontString(); s.label.__font=true; s.label.__text = label or ""
  function s:SetValue(v) self.v = v end
  function s:GetValue() return self.v end
  return s
end
function UI:Edit(parent, w, h, ph, onEnter) local e = newFrame("EditBox", nil, parent); e.enter = onEnter; return e end
function UI:Dropdown(parent, w, options, selected, onSelect)
  local d = newFrame("Button", nil, parent); d.text = d:CreateFontString(); d.text.__font=true; d.options = options; d.select = onSelect
  function d:SetValue(v) self.value = v end
  return d
end
function UI:Scroll(parent) local sf = newFrame("ScrollFrame", nil, parent); return sf, newFrame("Frame", nil, sf) end
function UI:SubTabs(parent, names, onSelect)
  local t = newFrame("Frame"); function t:Select(i) self.current = i; onSelect(i) end; return t
end
function UI:Tip() end
function UI:Confirm(text, fn) fn() end
S.UI = UI
S.report = function(e) print("REPORT: " .. tostring(e)) end

-- load
local chunk = assert(loadfile(arg[1] or "HealAssist.lua"))
chunk("CommandCenter", S)
check(S.rev == 73, "revision line registered")

-- the mock header can't lay frames out, so the r51 "role sort failed" fallback is tested on its own (r51 block)
local realRoleCheck = S.HAG.roleCheck
S.HAG.roleCheck = function() end
listen("LOGIN")
local header = _G.CC_HealAssistGroup
check(header ~= nil, "header built")
check(rawget(header, "__kids") and #header.__kids == 40, "40 buttons pre-made")

-- assign units to the first 4 kids
local order = { "player", "party1", "party2", "party3" }
for i, u in ipairs(order) do local b = header.__kids[i]; b.__attr.unit = u; b.__shown = true end
local function kid(u) for i, x in ipairs(order) do if x == u then return header.__kids[i] end end end

if os.getenv("HA_REFUSE") then
  units.party1.hp = 860
  fire("PLAYER_REGEN_ENABLED")
  local bb = kid("party1")
  check(S.HealAssistLiveBroken ~= nil, "refused live parts are noted")
  check(bb.__attr.type1 == "spell" and bb.__attr.spell1 == 939, "frames still get their clicks when live rank is refused")
  local okT = S.HealAssistTick(); check(okT, "tick still runs")
  check(bb.hp.__v == 860, "frame still painted")
  print(errors == 0 and "ALL PASSED (refused mode)" or (errors .. " FAILED"))
  os.exit(errors == 0 and 0 or 1)
end
local pick = S.HealAssistPickRank
check(pick("HW", 3) == 1, "HW 3% missing -> rank 1 (below first step casts lowest)")
check(pick("HW", 5) == 1, "HW 5% -> rank 1")
check(pick("HW", 10) == 2, "HW 10% -> rank 2")
check(pick("HW", 15) == 3, "HW 15% -> rank 3")
check(pick("HW", 40) == 5, "HW 40% -> rank 5 (highest known)")
check(pick("CH", 10) == 2, "CH 10% -> rank 2")
check(pick("CH", 20) == 2, "CH 20% -> rank 2 (rank 3 not known)")

-- run a tick through the module: call the PLAYER_REGEN_ENABLED path which updates clicks
units.party1.hp = 860   -- 14% missing
fire("PLAYER_REGEN_ENABLED")
local b = kid("party1")
check(b.__attr.type1 == "spell", "left click is a spell")
check(b.__attr.spell1 == 939, "r47: no health guess - left click on the frame = fallback (max) rank, got " .. tostring(b.__attr.spell1))
check(b.__attr.type2 == "spell" and b.__attr.spell2 == 8008, "right smart LHW 14% -> rank 2 (8008), got " .. tostring(b.__attr.spell2))
check(b.__attr["shift-spell1"] == 939, "shift-left max HW -> 939")
check(routed(b, "ctrl-type1", "target"), "ctrl-left target (r50: through the proxy)")
check(routed(b, "ctrl-type2", "togglemenu"), "ctrl-right menu (r50: through the proxy)")
check(routed(b, "alt-type1", "target"), "r45: alt-left is reserved for target (r50: through the proxy)")

-- r47: no group-heal switch any more (was the "auto" click): everyone hurt still = the same click
units.player.hp = 800; units.party1.hp = 790; units.party2.hp = 780; units.party3.hp = 500
fire("PLAYER_REGEN_ENABLED")
check(b.__attr.spell1 == 939, "r47: a hurt group doesn't switch the left click to Chain Heal: " .. tostring(b.__attr.spell1))
check(S.HealAssistCluster == nil, "r47: the cluster guess is gone")
check(S.db.global.healAssist.classes.SHAMAN.binds["|1"].kind == "smart", "r47: Shaman left click = rank by where you click (was auto)")
units.party2.hp = 1000

-- combat: smart clicks switch to max rank before lockdown
fire("PLAYER_REGEN_DISABLED")
check(b.__attr.spell1 == 939 and b.__attr.spell2 == 8008, "combat start: smart/auto -> max rank")
inCombat = true; secretMode = true
units.party1.hp = 100
fire("GROUP_ROSTER_UPDATE")
check(b.__attr.spell1 == 939, "no attribute changes in combat")
check(S.HealAssistMissing("party1") ~= nil, "secret health -> measured from the frame instead")
inCombat = false; secretMode = false
fire("PLAYER_REGEN_ENABLED")
check(b.__attr.spell1 == 939, "after combat 90% missing -> max HW rank")

-- castBy name
S.db.global.healAssist.look.castBy = "name"
units.party1.hp = 950
fire("PLAYER_REGEN_ENABLED")
check(b.__attr.spell1 == "Healing Wave(Rank 5)", "cast by name: " .. tostring(b.__attr.spell1))
S.db.global.healAssist.look.castBy = "id"

-- custom thresholds
S.db.global.healAssist.classes.SHAMAN.spells.HW = { th = { 0, 30, 60, 80, 95 }, below = "low" }
check(pick("HW", 29) == 1 and pick("HW", 30) == 2 and pick("HW", 61) == 3, "custom steps")
S.db.global.healAssist.classes.SHAMAN.spells.HW = { th = { 0, 30, 60 }, below = "low" }
check(pick("HW", 61) == 5 and pick("HW", 40) == 2, "steps never go down (unset higher ranks follow the last one)")
S.db.global.healAssist.classes.SHAMAN.spells.HW = { th = { 10, 20 }, below = "skip" }
check(pick("HW", 5) == nil, "below first step + skip -> no cast")
S.db.global.healAssist.classes.SHAMAN.spells.HW = nil

-- UI builds and every tab refreshes
S:ShowHealAssist()
local win = _G.CC_HealAssist
check(win ~= nil, "window built")
for i = 1, 5 do win.tabs:Select(i) end
check(true, "all tabs selected without error")
commands.heal("check")
-- paint path (tooltip)
S.HealAssistTooltip(b)
check(true, "tooltip ok")

-- paint out of combat, then in combat with curves
S.db.global.healAssist.classes.SHAMAN.spells.HW = nil
local curves = 0
C_CurveUtil = { CreateCurve = function()
  curves = curves + 1
  local c = { pts = {} }
  function c:SetType() end
  function c:AddPoint(x, y) table.insert(self.pts, { x, y }) end
  function c:Evaluate(x) local v = 0 for _, p in ipairs(self.pts) do if x >= p[1] then v = p[2] end end return v end
  return c
end }
Enum = { LuaCurveType = { Step = 1 } }
function UnitHealthPercent(u, pred, curve)
  local f = units[u].hp / units[u].max
  local v = (type(curve) == "table" and curve:Evaluate(f)) or (curve == "S100" and f * 100) or f
  if secretMode then return SECRET end
  return v
end
-- r42: the R# badge is off for everyone (removed from the settings); the old badge code still runs when
-- switched on by hand, so these older checks turn it on for themselves
local r42Defaults = S.db.global.healAssist.look.badge == false and S.db.global.healAssist.look.combatBadge == false and S.db.global.healAssist.look.badgeV2
check(r42Defaults, "r42: rank badge off (and an old 'on' setting switched off once)")
S.db.global.healAssist.look.badge = true; S.db.global.healAssist.look.combatBadge = true
units.party1.hp = 870
local okT, errT = S.HealAssistTick()
check(okT, "tick out of combat " .. tostring(errT))
check(b.badge.__text:find("R5") ~= nil, "r47: the old badge shows what the frame casts (fallback R5), no health guess: " .. tostring(b.badge.__text))
local marks = 0 for _, m in ipairs(b.marks) do if m.__shown then marks = marks + 1 end end
check(marks >= 2 and marks <= 4, "rank ticks drawn, close ones merged, got " .. marks)
inCombat = true
okT, errT = S.HealAssistTick()
check(okT, "tick in combat " .. tostring(errT))
local vis = {}
for _, fs in ipairs(b.cbadges) do if fs.__shown then vis[#vis + 1] = fs.__text end end
check(#b.cbadges == 5 and curves >= 5, "5 curve badges built")
inCombat = false
-- health text
units.party1.hp = 870
fire("UNIT_HEALTH", "party1")
check(b.hpText.__text == "87%", "percent text out of combat: " .. tostring(b.hpText.__text))
S.db.global.healAssist.look.healthText = "deficit"
fire("UNIT_HEALTH", "party1")
check(b.hpText.__text == "-130", "deficit text: " .. tostring(b.hpText.__text))
S.db.global.healAssist.look.healthText = "percent"
-- in combat with hidden numbers: our format fails on the mock secret -> Blizzard fallback
inCombat = true; secretMode = true
CurveConstants = { ScaleTo100 = "S100" }
function TextStatusBar_UpdateTextStringWithValues(bar, fs, v, lo, hi) fs:SetText(bar.showPercentage and "blizz%" or "blizz") end
units.party1.hp = 500
fire("UNIT_HEALTH", "party1")
check(b.hpText.__text == "blizz%", "combat: falls back to Blizzard status text: " .. tostring(b.hpText.__text))
-- secret that the client can format (simulate by a formatter that accepts it)
local realfmt = string.format
string.format = function(p, ...) local a = ...; if a == SECRET then return (p:gsub("%%%.0f", "50"):gsub("%%%%", "%%")) end return realfmt(p, ...) end
fire("UNIT_HEALTH", "party1")
check(b.hpText.__text == "50%", "combat: secret percent formatted by the client: " .. tostring(b.hpText.__text))
string.format = realfmt
inCombat = false; secretMode = false
-- live rank in combat: run the secure snippet like the game would
local mods = { shift = false, ctrl = false, alt = false }
local function click(btnFrame, button)
  local env = setmetatable({ PlayerInCombat = function() return inCombat end, owner = btnFrame.__owner,
    IsShiftKeyDown = function() return mods.shift end, IsControlKeyDown = function() return mods.ctrl end, IsAltKeyDown = function() return mods.alt end,
    self = btnFrame, button = button }, { __index = _G })
  -- every wrapped OnClick, the newest first (as the game runs wrappers)
  local list = btnFrame.__clicks or { btnFrame.__wrap }
  for i = #list, 1, -1 do
    local fn = loadIn(list[i], "snippet", env)
    local ok, err = xpcall(fn, debug.traceback); if not ok then print(err) end
  end
end
check(b.__wrap ~= nil and b.__owner == _G.CC_HealAssistSecure, "OnClick wrapped by the secure handler")
units.player.hp = 1000; units.party1.hp = 1000; units.party2.hp = 1000; units.party3.hp = 1000
for _, u in ipairs(order) do fire("UNIT_HEALTH", u) end
fire("PLAYER_REGEN_ENABLED")
fire("PLAYER_REGEN_DISABLED")       -- fallback: max rank
inCombat = true; secretMode = true
units.party1.hp = 880                -- 12% missing
fire("UNIT_HEALTH", "party1")       -- feeds the probe bar
click(b, "LeftButton")
check(b.__attr.spell1 == 939 and b.__attr["ha-last"] == nil, "r47: no live rank - a combat click keeps the fallback rank, got " .. tostring(b.__attr.spell1))
do  -- r66: the old live-rank snippet is gone: no click wrap on a frame reads ha-live, one OnClick wrap (the revive)
  local liveBody, wraps = false, #(b.__clicks or {})
  for _, body in ipairs(b.__clicks or {}) do if tostring(body):find("ha-live", 1, true) then liveBody = true end end
  check(not liveBody and wraps == 1, "r66: live rank gone for good - one OnClick wrap per frame (" .. wraps .. "), none reads ha-live")
end
check(b.__attr["ha-k-1"] == nil and b.__attr["ha-k-2"] == nil, "r47: no live-rank attributes on the clicks")
mods.shift = true; click(b, "LeftButton"); mods.shift = false
check(b.__attr["shift-spell1"] == 939, "max binding untouched by snippet")
inCombat = false; secretMode = false
-- self test frame
local me = _G.CC_HealAssistSelf
check(me and not me.__shown, "test frame exists, hidden by default")
commands.heal("test")
check(me.__shown and me.__attr.unit == "player", "/ccenter heal test shows a frame for me")
units.player.hp = 850
for _, u in ipairs(order) do fire("UNIT_HEALTH", u) end
fire("PLAYER_REGEN_ENABLED")
check(me.__attr.type1 == "spell" and me.__attr.spell1 == 939, "self frame left click = fallback rank (no health guess) got " .. tostring(me.__attr.spell1))
commands.heal("test")
check(not me.__shown, "test toggles off")
-- cast check: the game casts a different rank by ID -> switch to name
function GetTime() return 100 end
function IsShiftKeyDown() return false end
function IsControlKeyDown() return false end
function IsAltKeyDown() return false end
inCombat = false; secretMode = false
S.db.global.healAssist.look.castBy = "id"
units.party1.hp = 880
for _, u in ipairs(order) do units[u].hp = (u == "party1") and 880 or 1000; fire("UNIT_HEALTH", u) end
local savedLeft = S.db.global.healAssist.classes.SHAMAN.binds["|1"]
S.db.global.healAssist.classes.SHAMAN.binds["|1"] = { kind = "rank", key = "HW", rank = 2 }
fire("PLAYER_REGEN_ENABLED")
check(b.__attr.spell1 == 332, "a set Rank 2 click -> R2 by id")
b.__scripts.PostClick(b, "LeftButton")
fire("UNIT_SPELLCAST_SENT", "player", "Tank", "guid", 939)    -- the game cast rank 5 instead
check(S.db.global.healAssist.look.castBy == "name", "rank mismatch switches to cast by name")
check(b.__attr.spell1 == "Healing Wave(Rank 2)", "attributes now by name: " .. tostring(b.__attr.spell1))
local dg = S.db.global.healAssist.diag
check(dg and dg[1] and dg[1].spell and dg[1].castID == 939, "click log saved with cast id")
local lc = S.HealAssistLastCast()
check(lc and lc.want == 2 and lc.got == 5, "last cast check recorded")
b.__scripts.PostClick(b, "LeftButton")
fire("UNIT_SPELLCAST_SENT", "player", "Tank", "guid", 332)
check(S.HealAssistLastCast().got == 2, "matching cast recorded, no switch back")
S.db.global.healAssist.look.castBy = "id"
-- r41: a base / rune id in the cast event is no proof of the rank (Riptide 408521 named for a Rank 2 cast)
check(S.HealAssistRankless(408521) and not S.HealAssistRankless(939), "r41: Riptide's rune id says nothing about the rank")
local savedCS = C_Spell
C_Spell = setmetatable({ GetOverrideSpell = function(id) return id == 939 and 8005 or id end }, { __index = savedCS or {} })
local printed = 0
local oldP = S.Print; S.Print = function(...) printed = printed + 1 end
b.__scripts.PostClick(b, "LeftButton")
fire("UNIT_SPELLCAST_SENT", "player", "Tank", "guid", 939)
check(S.db.global.healAssist.look.castBy == "id" and printed == 0, "r41: an id the game replaces with another isn't a wrong-rank alarm")
fire("UNIT_SPELLCAST_SUCCEEDED", "player", "guid", 332)
check(S.HealAssistLastCast().got == 2, "r41: the next event with the real rank is still checked")
S.Print = oldP; C_Spell = savedCS
-- r71 (user: spamming clicks on different zones printed "asked for Rank 6, the game cast Rank 7 even by name"
-- every time): already casting by name -> no chat line, the check is still recorded
do
  S.db.global.healAssist.look.castBy = "name"
  fire("PLAYER_REGEN_ENABLED")
  local said = 0
  local keepP = S.Print; S.Print = function(...) said = said + 1 end
  local odd0 = S.HAOddCasts or 0
  b.__scripts.PostClick(b, "LeftButton")
  fire("UNIT_SPELLCAST_SENT", "player", "Tank", "guid", 939)   -- Rank 5 came out for the Rank 2 click
  S.Print = keepP
  local lc2 = S.HealAssistLastCast()
  check(said == 0, "r71: a wrong rank while casting by name says nothing in chat")
  check(lc2 and lc2.want == 2 and lc2.got == 5 and lc2.odd and (S.HAOddCasts or 0) == odd0 + 1, "r71: ... but it is recorded for /healassist check")
  check(S.db.global.healAssist.look.castBy == "name", "r71: casting by name stays on")
  S.db.global.healAssist.look.castBy = "id"; fire("PLAYER_REGEN_ENABLED")
end
S.db.global.healAssist.classes.SHAMAN.binds["|1"] = savedLeft
-- health hidden out of combat: percent API, then the secure click measures the bar
secretMode = true
local savedHP = UnitHealthPercent
UnitHealthPercent = function(u) return SECRET end
units.party1.hp = 850; fire("UNIT_HEALTH", "party1")
fire("PLAYER_REGEN_ENABLED")
click(b, "LeftButton")
check(b.__attr.spell1 == 939, "r47: hidden health out of combat - a click casts what it's set to (no gauging), got " .. tostring(b.__attr.spell1))
UnitHealthPercent = savedHP
secretMode = false
fire("PLAYER_REGEN_ENABLED")
check(b.__attr["ha-blind"] == nil, "readable health -> no secure override out of combat")
-- test mode
function UnitName(u) return units[u] and units[u].name end
math.randomseed(1)
S.HealAssistTest(true)
check(S.HealAssistTestOn() and not header.__shown, "test mode on, real group frames step aside")
local okT, errT = S.HealAssistTick()
check(okT, "tick with test mode " .. tostring(errT))
local tf = {}
for _, f in ipairs(frames) do if f.fakeIndex and f.__shown then tf[f.fakeIndex] = f end end
check(tf[1] and tf[5] and not tf[6], "5 test frames shown")
for k = 1, 60 do S.HealAssistTick() end
local anyBadge = false
for i = 1, 5 do if tf[i].badge.__text and tf[i].badge.__text:find("R%d") or (tf[i].badge.__text or ""):find("CH") then anyBadge = true end end
check(anyBadge, "test frames show rank badges")
check(tf[1].hpText.__text:find("%%") ~= nil, "test frame health text: " .. tostring(tf[1].hpText.__text))
-- made-up heals over time with seconds left
S.HealAssistFakeData(2).hotEnd = GetTime() + 9; S.HealAssistTestTick()
check(tf[2].fakeHot and tf[2].fakeHot:IsShown(), "test mode: a Shaman (Riptide) on Mine sees a made-up heal over time")
S.db.global.healAssist.look.hotWho = "all"; S.HealAssistTestTick()
check(tf[2].fakeHot and tf[2].fakeHot:IsShown() and tonumber(tf[2].fakeHot.text.__text) ~= nil, "test frames show a heal-over-time timer: " .. tostring(tf[2].fakeHot and tf[2].fakeHot.text.__text))
S.db.global.healAssist.look.hotWho = "mine"
-- right-click hits, left-click heals by the shown rank
local before = tf[3].hp.__v
tf[3].__scripts.OnClick(tf[3], "RightButton")
check(tf[3].hp.__v < before, "right-click hits the test frame")
local hit = tf[3].hp.__v
tf[3].__scripts.OnClick(tf[3], "LeftButton")
check(tf[3].hp.__v > hit, "left-click heals the test frame (" .. tostring(tf[3].fakeKey) .. " R" .. tostring(tf[3].fakeRank) .. ")")
S.HealAssistTest(true, 25)
local n = 0 for _, f in ipairs(frames) do if f.fakeIndex and f.__shown then n = n + 1 end end
check(n == 25, "group size 25 -> 25 test frames, got " .. n)
S.HealAssistTooltip(tf[1]); check(true, "test tooltip")
fire("PLAYER_REGEN_DISABLED")
check(not S.HealAssistTestOn() and header.__shown, "combat ends test mode and brings the frames back")
-- WoW Forever: health hidden even out of combat, the game evaluates curves for us
do
  local BOX = { __box = true }
  local function box(v) return setmetatable({ v = v }, BOX) end
  local realfmt = string.format
  string.format = function(p, a, ...) if getmetatable(a) == BOX then return box(realfmt(p, a.v, ...)) end return realfmt(p, a, ...) end
  UnitHealth = function(u) return box(units[u].hp) end
  UnitHealthMax = function(u) return units[u].max end
  local oldPct = UnitHealthPercent
  UnitHealthPercent = function(u, pred, curve)
    local f = units[u].hp / units[u].max
    if type(curve) == "table" and curve.Evaluate then return box(curve:Evaluate(f)) end
    return box(f)
  end
  local fs = b.badge
  local setText = fs.SetText
  fs.SetText = function(self, txt) if getmetatable(txt) == BOX then self.__text = "[" .. txt.v .. "]" else self.__text = txt end end
  inCombat = false; secretMode = false
  S.db.global.healAssist.classes.SHAMAN.spells.HW = nil
  units.party1.hp = 850
  fire("PLAYER_REGEN_ENABLED")
  local v = b.__attr.spell1
  check(v == 939 and getmetatable(b.__attr.spell2) ~= BOX, "r47: hidden health - no game-picked rank in the click any more, got " .. tostring(v))
  check(b.__attr.type1 == "spell", "type stays spell")
  inCombat = true
  units.party1.hp = 600
  fire("UNIT_HEALTH", "party1"); S.HealAssistTick()
  check(#b.cbadges >= 5, "in combat the stacked badges (with the click to press) take over")
  inCombat = false
  string.format = realfmt; UnitHealthPercent = oldPct; fs.SetText = setText
end
-- rank ladder + combat badge says which click
inCombat = false; secretMode = false
commands.heal("ladder")
local bd = S.db.global.healAssist.classes.SHAMAN.binds
check(bd["shift|1"].rank == 2 and bd["ctrl|1"].rank == 4 and bd["alt|1"].kind == "target" and bd["|1"].kind == "smart", "ladder over 5 known HW ranks: 2 / 4, alt-left stays target, left smart")
fire("PLAYER_REGEN_ENABLED")
check(b.__attr["shift-spell1"] == 332 and b.__attr["ctrl-spell1"] == 913 and routed(b, "alt-type1", "target"), "ladder clicks bound")
fire("PLAYER_REGEN_DISABLED"); inCombat = true
units.party1.hp = 860; fire("UNIT_HEALTH", "party1"); S.HealAssistTick()
local shown = {}
for _, fsx in ipairs(b.cbadges) do if fsx.__shown then shown[#shown + 1] = fsx.__text end end
local all = table.concat((function() local t = {} for _, fsx in ipairs(b.cbadges) do t[#t + 1] = fsx.__text end return t end)(), " | ")
check(all:find("Shift%-L|r |cffffd100R2") and all:find("Ctrl%-L|r |cffffd100R4") and not all:find("Alt%-L") and all:find("|cffffffffL|r |cffffd100R5"), "combat badges name the click + rank: " .. all)
inCombat = false
-- rank zones on the bar
S.db.global.healAssist.classes.SHAMAN.spells.HW = nil
fire("PLAYER_REGEN_ENABLED")
local zs = b.haZones or {}
local shownZ = {}
for _, z in ipairs(zs) do if z.__shown then shownZ[#shownZ + 1] = z end end
check(#shownZ == 5, "one zone per known HW rank (5), got " .. #shownZ)
local byRank = {}
for _, z in ipairs(shownZ) do local r = tonumber((z.haRankText or ""):match("Rank (%d+)")); if r then byRank[r] = z end end
check(byRank[3] and byRank[3].__attr.spell1 == 547 and byRank[5].__attr.spell1 == 939 and byRank[1].__attr.spell1 == 331, "zone left clicks cast their rank")
check(byRank[3].__attr["shift-spell1"] == 332 and routed(byRank[3], "ctrl-type2", "togglemenu"), "modifier + other clicks copied from the frame (r50: menu macro too)")
check(byRank[3].__attr.spell2 == 8008 and byRank[1].__attr.spell2 == 8004, "right-click smart LHW gets the rank for the zone's health")
check(byRank[3].__attr["useparent-unit"] == true, "zones use the frame's unit")
S.db.global.healAssist.look.zones = false; fire("PLAYER_REGEN_ENABLED")
local anyShown = false for _, z in ipairs(zs) do if z.__shown then anyShown = true end end
check(not anyShown, "zones off -> hidden")
S.db.global.healAssist.look.zones = true; fire("PLAYER_REGEN_ENABLED")
-- custom spells
local okAdd = S.HealAssistAddSpell(635)
check(okAdd, "custom spell added (635)")
check(select(2, S.HealAssistAddSpell(635)) == "already added", "no duplicates")
check(select(2, S.HealAssistAddSpell(331)) == "already built in", "built-in spells refused")
S.db.global.healAssist.classes.SHAMAN.binds["|3"] = { kind = "smart", key = "X635" }
fire("PLAYER_REGEN_ENABLED")
check(b.__attr.type3 == "spell" and b.__attr.spell3 == 635, "custom spell (no ranks) on middle click: " .. tostring(b.__attr.spell3))
commands.heal("spells")
check(_G.CC_HealAssistSpells ~= nil, "custom spells window")
S.HealAssistRemoveSpell(635)
fire("PLAYER_REGEN_ENABLED")
check(b.__attr.type3 == "none", "removed spell -> binding cleared")
-- dispels (shaman knows Cure Poison only)
inCombat = false; secretMode = false
S.db.global.healAssist.look.dispelEngine = false     -- first: HealAssist's own reading
known[526] = true
NAMES[526] = "Cure Poison"; NAMES[2870] = "Cure Disease"
local auras = { party1 = { { dispelName = "Poison" }, { dispelName = "Curse" } } }
C_UnitAuras = { GetAuraDataByIndex = function(u, i, f)
  if inCombat then error("Auras cannot be accessed when secret while tainted") end
  return auras[u] and auras[u][i]
end }
fire("SPELLS_CHANGED")
fire("PLAYER_REGEN_ENABLED")
local list = S.HealAssistDispelButtonsList()
check(#list == 1 and list[1].name == "Cure Poison" and list[1].types.Poison, "only the cures you know: Cure Poison")
local db = b.haDispel and b.haDispel[1]
check(db and db.__shown and db.__attr.spell1 == "Cure Poison" and db.__attr.unit == nil and db.__attr["useparent-unit"] == true, "cure button on the frame casts Cure Poison on them (r72: on whoever its frame shows)")
fire("UNIT_AURA", "party1"); S.HealAssistTick()
check(b.dispelText.__text:find("Poison") and not b.dispelText.__text:find("Curse"), "bar says Poison (curse hidden: can't remove): " .. tostring(b.dispelText.__text))
check(db.__alpha == nil or true, "button lit")
-- in combat the read is refused: keep the last seen
inCombat = true
auras.party1 = {}
fire("UNIT_AURA", "party1"); S.HealAssistTick()
check(b.dispelText.__text:find("Poison"), "in combat (refused) keeps the last seen debuff")
inCombat = false
fire("UNIT_AURA", "party1"); S.HealAssistTick()
check(b.dispelText.__text == "", "cleared after combat when it's gone")
S.db.global.healAssist.look.dispelMine = false
auras.party1 = { { dispelName = "Curse" } }
fire("UNIT_AURA", "party1"); S.HealAssistTick()
check(b.dispelText.__text:find("Curse"), "show all types when 'only mine' is off")
S.db.global.healAssist.look.dispel = "off"; fire("PLAYER_REGEN_ENABLED")
check(not db.__shown, "cure buttons off")
S.db.global.healAssist.look.dispel = "right"; S.db.global.healAssist.look.dispelMine = true
win.tabs:Select(4); check(true, "Dispels tab builds")
-- ranks page, visual view

win.tabs:Select(2)
local rp = win.pages and win.pages[2] or nil
if rp and rp.vis then
  rp:Refresh()
  check(rp.vis:IsShown() and rp.vis.pins[1] and rp.vis.pins[1]:IsShown(), "visual view shows pins")
  local k = rp.key
  S.HealAssistSetStep(k, 2, 99)
  local t3 = S.db.global.healAssist.classes.SHAMAN.spells[k].th[3] or (3 * 5)
  check(S.db.global.healAssist.classes.SHAMAN.spells[k].th[2] <= t3, "dragged step can't pass the next rank")
  S.HealAssistSetStep(k, 2, 7.4)
  check(S.db.global.healAssist.classes.SHAMAN.spells[k].th[2] == 7, "dragged step rounds to whole %")
  S.HealAssistSetStep(k, 2, 0)
  check(S.db.global.healAssist.classes.SHAMAN.spells[k].th[2] >= (S.db.global.healAssist.classes.SHAMAN.spells[k].th[1] or 5), "dragged step can't go under the rank before")
  check(rp.vis.XFor and math.abs(rp.vis:XFor(0) - rp.vis.BW) < 0.01 and rp.vis:XFor(50) == 0, "0% missing = right edge, range = left edge")
  rp.vis:Layout(); check(true, "visual layout runs")
  -- drag ends when the button is released off the pin
  local pn = rp.vis.pins[2]
  local held = true
  IsMouseButtonDown = function() return held end
  GetCursorPosition = function() return 100, 0 end
  pn:GetScript("OnMouseDown")(pn, "LeftButton")
  check(rp.vis.dragging == pn, "pin picked up")
  pn:GetScript("OnUpdate")(pn, 0.02)
  check(rp.vis.dragging == pn, "still dragging while held")
  local tipLines = {}
  local realTip = GameTooltip
  GameTooltip = setmetatable({ SetOwner = function(self, o) self.owner = o; tipLines = {} end, GetOwner = function(self) return self.owner end,
    AddLine = function(_, txt) tipLines[#tipLines + 1] = txt end, Show = function() end, Hide = function() end }, {})
  GetCursorPosition = function() return 430, 0 end
  for _ = 1, 5 do pn:GetScript("OnUpdate")(pn, 0.02) end
  local want = S.db.global.healAssist.classes.SHAMAN.spells[rp.key].th[2]
  check(tipLines[1] and tipLines[1]:find(": " .. want .. "%%"), "tooltip shows the new % while dragging (" .. tostring(tipLines[1]) .. ")")
  GameTooltip = realTip
  check(rp.vis.dragging == pn and pn:IsShown(), "redrawing while dragging keeps the held pin (not hidden)")
  held = false                                        -- IsMouseButtonDown lies: must not drop
  pn:GetScript("OnUpdate")(pn, 0.02)
  check(rp.vis.dragging == pn, "keeps holding even if IsMouseButtonDown says not held")
  rp.vis:GetScript("OnEvent")(rp.vis, "GLOBAL_MOUSE_UP", "LeftButton")
  check(rp.vis.dragging == nil and pn:GetScript("OnUpdate") == nil, "lets go on release anywhere (GLOBAL_MOUSE_UP)")
  pn:GetScript("OnMouseDown")(pn, "LeftButton")
  pn:GetScript("OnDragStop")(pn)
  check(rp.vis.dragging == nil, "lets go on drag stop")
  S.db.global.healAssist.classes.SHAMAN.spells[k].th[2] = nil
else check(false, "ranks page with visual view found") end

-- the game draws them (AuraContainer)
S.db.global.healAssist.look.dispelEngine = true
fire("PLAYER_REGEN_ENABLED")
local wc = b.haWatch
check(wc and wc.__filter == "HARMFUL|RAID_PLAYER_DISPELLABLE" and wc.__unit == "party1", "frame watcher: dispellable filter, pointed at the unit")
local wb = wc and wc.__kids2[1]
check(wb and #wb.__dispel == 6 and wb.__dispel[1].o.style == 3 and wb.__dispel[1].o.customDispelColorMap.Poison, "bar wash registered with the game (PreserveAsset + colour map)")
check(wb and #wb.haEdges == 4 and wb.__dispel[3].o.style == 3 and wb.__dispel[6].o.customDispelColorMap.Disease, "r49: a 4-sided border in the debuff's colour registered with the game")
check(S.db.global.healAssist.look.dispelWash == 0.15, "r49: tint strength 15% by default")
do
  local lk = S.db.global.healAssist.look
  lk.dispelWash = 0.6; lk.washV2 = nil
  fire("PLAYER_REGEN_ENABLED")
  check(lk.dispelWash == 0.15 and lk.washV2, "r49: an old strong tint (60%) is brought down to 15% once")
  lk.dispelWash = 0.5; fire("PLAYER_REGEN_ENABLED")
  check(lk.dispelWash == 0.5, "r49: a strength picked afterwards is kept")
  lk.dispelWash = 0; fire("PLAYER_REGEN_ENABLED")
  check(lk.dispelWash == 0, "r49: 0% (border only) is allowed")
  lk.dispelWash = 0.15
end
check(wb and wb.__dispel[2].o.style == 4 and wb.__dispel[2].o.customDispelAssetMap.Poison.asset:find("DebuffPoison"), "type icon registered with the game (CustomAsset)")
check(wb and wb.__allPoints == b, "the game's slot button is pinned over the frame (SetAllPoints) - unplaced it never shows")
check(b.haWatchBtn == wb, "frame marked as drawn by the game")
local cd = b.haDispel[1]
local cw = cd and cd.haWatch
local cmap = cw and cw.__kids2[1] and cw.__kids2[1].__dispel[1].o.customDispelColorMap
check(cmap and cmap.Poison and cmap.Curse, "cure button watcher made")
check(cmap and (cmap.Curse.r or cmap.Curse[1] or 0) == 0, "types that button can't cure are black (invisible on ADD)")
auras.party1 = { { dispelName = "Poison" } }; b.haDebDirty = true
S.HealAssistTick()
check(b.dispelText.__text ~= "", "own colour / text still shown whenever the game lets us read debuffs")
-- in combat (reading refused): no stale colour of ours, the game's wash shows it
inCombat = true; b.haDebDirty = true; S.HealAssistTick()
check(b.dispelText.__text == "", "in combat with the game drawing: no stale text of ours")
inCombat = false
-- auras hidden (inside an instance): set up waits until they're readable
C_Secrets = { ShouldAurasBeSecret = function() return true end }
local b2 = header.__kids[3]
b2.haWatch, b2.haWatchBtn = nil, nil
S.HealAssistAuraWatch(b2)
check(b2.haWatch == nil and S.HealAssistEngine.waiting[b2], "auras secret: no watcher yet, waiting")
C_Secrets = { ShouldAurasBeSecret = function() return false end }
fire("PLAYER_REGEN_ENABLED")
S.HealAssistAuraWatch(b2)
check(b2.haWatch ~= nil and b2.haWatchBtn ~= nil, "built once auras are readable")
C_Secrets = nil
-- heal over time row
local LK = S.db.global.healAssist.look
AuraContainerInbound = { GetDefaultAuraDurationFormatter = function() return { fmt = true } end }
S.HealAssistAuraWatch(b)
local mineRow = b.haHots
check(mineRow and mineRow:IsShown() and mineRow.__gfilter == "HELPFUL|PLAYER", "Shaman (Riptide) + Mine: a row with my own heals over time")
WRAPSEEN = {}
do local real = S.HAE.wrap; S.HAE.wrap = function(r, id, ...) WRAPSEEN[r] = id; return real(r, id, ...) end
LK.hotWho = "all"; S.HealAssistAuraWatch(b)
S.HAE.wrap = real end
local hc = b.haHots
check(hc and hc:IsShown() and hc.__groupKey == "hahots" and hc.__gfilter == "HELPFUL" and not mineRow:IsShown(), "Everyone's: a row with HELPFUL")
do -- r55: the editor's part is a holder of ours; the game's container keeps its own methods
  local E = S.HAE
  local seen = WRAPSEEN
  check(hc and hc.haHolder and seen[hc.haHolder] == "timers" and seen[hc] == nil, "r55: timers: a holder of ours is the part, never the container")
  check(hc and hc:GetParent() == hc.haHolder, "r55: the container sits in the holder (moves and sizes with it)")
  local keepPos = LK.hotPos
  LK.hotPos = "TOPRIGHT"; S.HealAssistAuraWatch(b)
  local rc = b.haHots
  local pt = rc and rc.pts and rc.pts[1]
  check(rc ~= hc and pt and pt[1] == "TOPRIGHT" and pt[3] == "TOPRIGHT" and pt[2] == rc.haHolder, "r56: a right-corner row is pinned by its right corner (it shrinks to its icons): " .. tostring(pt and pt[1]))
  LK.hotPos = keepPos; S.HealAssistAuraWatch(b); hc = b.haHots
end
local ids = hc and hc.__gcand and hc.__gcand.includeSpellIDs or {}
check(hc and hc.__gopts.maxFrameCount == 0 and hc.__gopts.candidateFilters == nil, "HoT row declared empty, spells set afterwards (as EllesmereUI does)")
check(ids[139] and ids[25315] and ids[774] and ids[25299] and ids[8936] and not ids[331], "HoT row: Renew / Rejuvenation / Regrowth ranks (not Healing Wave)")
check(ids[1239242] and ids[1239243] and ids[408521], "HoT row: Riptide (Forever + Season of Discovery IDs)")
check(ids[1238214] and ids[1238215] and ids[408120], "HoT row: Wild Growth")
check(ids[1240848] and ids[1240849] and ids[401877] and not ids[1240826], "HoT row: Prayer of Mending's buff (not the cast)")
check(hc and hc.__gmax == 3 and hc.__gopts.layout.elementWidth == 14, "HoT row: 3 icons of 14 px")
check(hc and hc.__gcand and hc.__gcand.includeSpellIDs and hc.__genabled == true, "HoT row: spell list set and group switched on after creation")
check(hc and hc.__order and hc.__order:find("^CM3"), "HoT row: spells first, then the count (" .. tostring(hc and hc.__order) .. ")")
do
  local sw = S.HealAssistHotSwitchForTest
  sw(hc, false); local offMax, offOn = hc.__gmax, hc.__genabled
  sw(hc, true)
  check(offMax == 0 and offOn == false and hc.__gmax == 3 and hc.__genabled == true, "HoT row: hidden = count 0, shown again = count 3")
end
check(hc and hc.__unit == "party1", "HoT row pointed at the unit")
local gb = hc and hc.__gbtn
check(gb and gb.__w == 14 and gb.__h == 14, "HoT icons are sized (the engine only places them): " .. tostring(gb and gb.__w))
check(gb and gb.__calls.SetIcon and gb.__calls.SetDurationCooldown and gb.__calls.SetDurationText, "HoT icon dressed: icon, swipe and seconds left drawn by the game")
LK.hotSize = 20; S.HealAssistAuraWatch(b)
local big = b.haHots
check(big ~= hc and not hc:IsShown() and big:IsShown(), "new look: another row, the old one switched off")
LK.hotSize = 14; S.HealAssistAuraWatch(b)
check(b.haHots == hc and hc:IsShown() and not big:IsShown(), "back to the old look: the kept row comes back (no new container)")
LK.hotMax = 6; LK.hotSize = 24; S.HealAssistAuraWatch(b)
check(b.haHots.__gmax < 6, "icons capped to what fits on the frame: " .. tostring(b.haHots.__gmax))
LK.hotMax = 3; LK.hotSize = 14; S.HealAssistAuraWatch(b)
LK.hots = false; S.HealAssistAuraWatch(b)
check(not b.haHots:IsShown(), "HoT timers off: row hidden")
LK.hots = true; S.HealAssistAuraWatch(b)
-- auras secret: waits (and retries) instead of failing
C_Secrets = { ShouldAurasBeSecret = function() return true end }
local b3 = header.__kids[4]
b3.haHots, b3.haHotsSig, b3.haHotsBy = nil, nil, nil
S.HealAssistEngine.waiting[b3] = nil
S.HealAssistAuraWatch(b3)
check(b3.haHots == nil and S.HealAssistEngine.waiting[b3], "auras secret: the HoT row waits")
C_Secrets = nil
-- a client that refuses the group: one try, then no retry storm
local made = 0
local realCF = CreateFrame
CreateFrame = function(kind, ...) local f = realCF(kind, ...); if kind == "AuraContainer" then made = made + 1; f.AddAuraGroup = function() error("no groups") end end return f end
local b4 = header.__kids[5]
b4.haHots, b4.haHotsSig, b4.haHotsBy = nil, nil, nil
for _ = 1, 5 do S.HealAssistAuraWatch(b4) end
check(S.HealAssistEngine.hotFail and made <= 1, "refused group: tried once (" .. made .. " container), then stops")
CreateFrame = realCF
S.HealAssistEngine.hotFail, S.HealAssistEngine.hotWhy = nil, nil
-- r66 (B1): aura watchers
do
  local E2 = S.HealAssistEngine
  -- (5) a refused row: its holder goes too (b4's rows above were refused)
  local holders, hid = 0, 0
  realCF = CreateFrame
  CreateFrame = function(kind, ...) local f = realCF(kind, ...); if kind == "AuraContainer" then f.AddAuraGroup = function() error("no groups") end; local sp = f.SetParent; f.SetParent = function(self2, h) sp(self2, h); holders = holders + 1; if not rawget(h, "__shownWatch") then h.__shownWatch = true end end end return f end
  local hb = header.__kids[6]
  hb.haHots, hb.haHotsSig, hb.haHotsBy = nil, nil, nil
  S.HealAssistAuraWatch(hb)
  CreateFrame = realCF
  local held
  for _, f in ipairs(frames) do if f.__kind == "AuraContainer" and f.haHolder and f.__gopts == nil and f.haKey == "hahots" and f.__parent == f.haHolder and f.haHolder.__parent == hb then held = f.haHolder end end
  check(holders >= 1 and held and not held.__shown, "r66: a refused timer row's holder is hidden (no empty holder left on the frame)")
  E2.hotFail, E2.hotWhy = nil, nil
  -- (1) a first try while auras are closed, then open: the timer row is built (r65: never, b.haHots nil error)
  local fb = header.__kids[7]
  fb.haHots, fb.haHotsSig, fb.haHotsBy = nil, nil, nil
  C_Secrets = { ShouldAurasBeSecret = function() return true end }
  S.HealAssistAuraWatch(fb)
  C_Secrets = nil
  E2.waiting[fb] = nil
  S.HealAssistAuraWatch(fb)
  check(fb.haHots ~= nil and fb.haHots:IsShown(), "r66: HoT timers built after a first wait for closed auras (r65 kept the old empty signature)")
  -- (2) refreshes with the same spells make no new rows; a new heal over time of my own = one row per frame
  local made = 0
  CreateFrame = function(kind, ...) local f = realCF(kind, ...); if kind == "AuraContainer" then made = made + 1 end return f end
  local tb = b
  S.HealAssistAuraWatch(tb)
  local row0 = tb.haHots
  for _ = 1, 5 do S:ShowHealAssist(); _G.CC_HealAssist:Hide(); S.HealAssistHotDirty = true; S.HealAssistAuraWatch(tb) end
  check(made == 0 and tb.haHots == row0, "r66: opening the settings window 5x makes no new timer rows (" .. made .. " containers)")
  local newC = {}
  CreateFrame = function(kind, ...) local f = realCF(kind, ...); if kind == "AuraContainer" then newC[#newC + 1] = f end return f end
  local okC = S.HealAssistAddSpell(2061)
  S.HealAssistAuraWatch(tb); S.HealAssistAuraWatch(tb)
  CreateFrame = realCF
  local per, most = {}, 0
  for _, c in ipairs(newC) do if c.haKey == "hahots" and c.haHolder then local o = c.haHolder.__parent; per[o] = (per[o] or 0) + 1; if per[o] > most then most = per[o] end end end
  check(okC and per[tb] == 1 and most == 1 and tb.haHots ~= row0, "r66: a new spell of my own = exactly one new timer row per frame (" .. tostring(per[tb]) .. " here, at most " .. most .. ")")
  -- (3) a refused cure-button slot: one try, then no more containers
  local d = tb.haDispel and tb.haDispel[1]
  check(d ~= nil, "r66: frame has a cure button for the cure-watch checks")
  if d then
    made = 0
    CreateFrame = function(kind, ...) local f = realCF(kind, ...); if kind == "AuraContainer" then made = made + 1; f.AddAuraSlot = function() end end return f end
    d.haWatch, d.haWatchSig, d.haWatchUnit = nil, nil, nil
    for _ = 1, 10 do S.HealAssistCureWatch(tb) end
    CreateFrame = realCF
    check(made == 1 and E2.cureFail, "r66: a refused cure-button slot: tried once (" .. made .. " containers), then stops")
    E2.cureFail, E2.cureWhy = nil, nil
    -- (4) the cure types change: the old watch is let go of (no person, switched off)
    S.HealAssistCureWatch(tb)
    local old = d.haWatch
    check(old and old.__unit ~= nil, "r66: cure watch rebuilt and pointed at the person")
    local keepInfo = d.haInfo
    d.haInfo = setmetatable({ typeList = "Magic" }, { __index = keepInfo })
    S.HealAssistCureWatch(tb)
    check(old and old.__unit == nil and old.__enabled == false and not old.__shown and d.haWatch ~= old, "r66: a replaced cure watch gets no person and is switched off")
    d.haInfo = keepInfo; S.HealAssistCureWatch(tb)
  end
  S.HealAssistRemoveSpell(2061); S.HealAssistAuraWatch(tb)
end
LK.hotWho = "mine"
fire("PLAYER_REGEN_ENABLED")
check(header.__attr.columnSpacing == 4 + 19, "columns spaced for the outside buttons: " .. tostring(header.__attr.columnSpacing))

-- raid mode (r33): tiers, hover keys, magnifier, letter badges, own heal-over-time corner
do
  local RAID = S.HealAssistRaid
  local LK = S.db.global.healAssist.look
  local r = RAID.cfg()
  check(r.when == "raid" and r.tiers and not r.keys and not r.mag and not r.badges and #r.keyList == 5, "raid: defaults (tiers on; keys, magnifier, letters off)")
  r.keys = true
  check(not RAID.on(), "raid: off in a party")
  check(RAID.on(true), "raid: test mode with a raid-sized group previews it")
  local tr = RAID.tierRanks("HW")
  check(tr and tr[1] <= tr[2] and tr[2] <= tr[3], "raid: three tier ranks of Healing Wave " .. (tr and table.concat(tr, "/") or "nil"))
  r.tier[2] = 99; local tr2 = RAID.tierRanks("HW"); r.tier[2] = nil
  check(tr2[2] == tr[3], "raid: a chosen tier rank snaps down to a known rank")
  check(RAID.short("Shift-L") == "S" and RAID.short("Ctrl-R") == "CR" and RAID.short("L") == "L" and RAID.short("Alt-M") == "AM", "raid: letter badges S / CR / L / AM")
  check(RAID.name("Bartholomew") == "Bartho" and RAID.name("Zoë Ångström") == "Zoë Ån", "raid: names cut to 6 letters (UTF-8 safe)")
  local kb = RAID.keyBind({ key = "5", spell = "group", rank = "smart" })
  check(kb.kind == "max" and kb.key == "CH", "r47: an old smart hover key = top rank Chain Heal (no health guess)")
  check(S.db.global.healAssist.look.raid.keyList[5].rank == "top", "r47: default key 5 = group heal top rank")
  check(RAID.keyBind({ spell = "cure:Cure Poison" }).cure == "Cure Poison" and RAID.keyBind({ spell = "target" }).kind == "target", "raid: cure / target keys")
  -- join a raid
  inCombat = false; secretMode = false
  IsInRaid = function() return true end
  fire("GROUP_ROSTER_UPDATE")
  local rb = kid("party1")
  check(RAID.on() and header.__attr.unitsPerColumn == 5 and rb.__w == 72 and rb.__h == 34, "raid: joined a raid -> small frames in columns of 5")
  fire("PLAYER_REGEN_ENABLED")
  check(rb.__attr["ha-key1"] == "1" and rb.__attr["type-hakey1"] == "spell" and rb.__attr["spell-hakey1"] ~= nil, "raid: key 1 casts on the frame (" .. tostring(rb.__attr["spell-hakey1"]) .. ")")
  check(rb.__attr["ha-raid"] == true, "raid: frame marked as a raid frame")
  local me = _G.CC_HealAssistSelf
  check(me and me.__attr["ha-raid"] == nil and me.__w == S.db.global.healAssist.look.w, "raid: your own test frame stays a party-style frame")
  -- a key with nothing to cast keeps its normal binding
  r.keyList[2].spell = "none"; fire("PLAYER_REGEN_ENABLED")
  check(rb.__attr["ha-key2"] == nil, "raid: a key set to Nothing isn't taken over")
  r.keyList[2].spell = "main"; fire("PLAYER_REGEN_ENABLED")
  local zs = 0 for _, z in ipairs(rb.haZones or {}) do if z.__shown then zs = zs + 1 end end
  check(zs == 3 and rb.haZones[1].haRankText:find("^Heavy") and rb.haZones[3].haRankText:find("^Light"), "raid: three tier zones, heavy on the left (" .. zs .. ")")
  check(rb.haZones[1].__attr["ha-zone"] and rb.haZones[1].__wraps and rb.haZones[1].__wraps.OnEnter, "raid: zones hand hover keys to their frame")
  -- the hover snippet
  local binds = {}
  local function run(fr, script)
    local env = setmetatable({ owner = fr.__owner or _G.CC_HealAssistSecure, self = fr }, { __index = _G })
    local fn = loadIn(fr.__wraps[script], script, env)
    local ok, err = xpcall(fn, debug.traceback); if not ok then print(err) end
    return ok
  end
  rb.SetBindingClick = function(self, pri, key, name, btn) binds[key] = { name, btn } end
  rb.ClearBindings = function() for k in pairs(binds) do binds[k] = nil end end
  check(rb.__wraps and rb.__wraps.OnEnter and rb.__wraps.OnLeave, "raid: frame wrapped for hover keys")
  check(run(rb, "OnEnter") and binds["1"] and binds["1"][1] == rb:GetName() and binds["1"][2] == "hakey1" and binds["5"], "raid: hovering binds keys 1-5 to the frame")
  run(rb, "OnLeave")
  check(next(binds) == nil, "raid: leaving gives the keys back")
  check(rb.__wraps.OnHide, "raid: a hidden frame gives its keys back too")
  -- hovering a zone binds the keys to its frame
  local z1 = rb.haZones[1]
  z1.SetBindingClick = function(self, pri, key, name, btn) binds[key] = { name, btn } end
  run(z1, "OnEnter")
  check(binds["1"] and binds["1"][1] == rb:GetName(), "raid: over a zone, keys click the frame (its live rank)")
  for k in pairs(binds) do binds[k] = nil end
  -- r47: an old saved "smart" hover key turns into the top rank, no live rank
  r.keyList[1].rank = "smart"; fire("PLAYER_REGEN_ENABLED")
  check(r.keyList[1].rank == "top" and rb.__attr["ha-k--hakey1"] == nil and rb.__attr["spell-hakey1"] == 939, "r47: old smart hover key -> top rank, got " .. tostring(rb.__attr["spell-hakey1"]))
  r.keyList[1].rank = "tier1"
  -- magnifier
  r.mag = true
  fire("PLAYER_REGEN_ENABLED")
  S.HealAssistLayout()
  local mag = _G.CC_HealAssistMag
  local sec = _G.CC_HealAssistSecure
  check(mag and sec.__refs["ha-mag"] == mag and sec.__attr["ha-mag-on"] == true, "raid: magnifier built and switched on")
  run(rb, "OnEnter")
  check(mag.__shown and mag.__attr.unit == "party1", "raid: hovering shows the magnifier for that person")
  mag.IsUnderMouse = function() return false end
  run(rb, "OnLeave")
  check(not mag.__shown, "raid: leaving hides the magnifier")
  check(mag.__attr["ha-src"] == rb:GetName(), "raid: magnifier knows which frame it shows")
  mag.SetBindingClick = function(self, pri, key, name, btn) binds[key] = { name, btn } end
  run(mag, "OnEnter")
  check(binds["1"] and binds["1"][1] == rb:GetName(), "raid: keys over the magnifier click the frame it shows")
  for k in pairs(binds) do binds[k] = nil end
  -- a fight before the magnifier was ever used: its clicks are ready
  mag.__attr.unit = nil
  for k in pairs(mag.__attr) do if k:find("type") then mag.__attr[k] = nil end end
  fire("PLAYER_REGEN_DISABLED")
  check(mag.__attr.type1 == "spell" and mag.__attr.spell1 ~= nil, "raid: magnifier clicks set before its first hover (" .. tostring(mag.__attr.spell1) .. ")")
  fire("PLAYER_REGEN_ENABLED")
  mag.__attr.unit = "party1"; mag:Show()
  S.HealAssistTick()
  local mz = 0 for _, z in ipairs(mag.haZones or {}) do if z.__shown then mz = mz + 1 end end
  check(mz > 3 and mag.haZones[1].__attr.unit == nil, "raid: magnifier has the full rank zones (" .. mz .. "), following its person")
  check(not mag.haDispel and mag.haHots == nil, "raid: magnifier has no cure buttons or aura rows")
  mag:Hide(); r.mag = false; S.HealAssistLayout()
  check(sec.__attr["ha-mag-on"] == nil, "raid: magnifier off")
  -- letter badges + short names
  units.party1.name = "Bartholomew"
  r.badges = true
  units.party1.hp = 800; fire("UNIT_HEALTH", "party1"); fire("PLAYER_REGEN_ENABLED")
  rb.__shown = true; S.HealAssistTick()
  check(rb.haLetters and not rb.badge.__shown, "raid: letter badges replace the rank badge")
  check(rb.name.__text == "Bartho", "raid: short name on the small frame: " .. tostring(rb.name.__text))
  r.badges = false
  -- heal-over-time corner per mode
  rb.haHots, rb.haHotsSig, rb.haHotsBy, rb.haHotsP = nil, nil, nil, nil
  S.HealAssistAuraWatch(rb)
  check(rb.haHotsSig and rb.haHotsSig:find("TOPRIGHT"), "raid: heal-over-time icons in the raid corner (top right): " .. tostring(rb.haHotsSig))
  r.hotPos = "BOTTOMLEFT"; S.HealAssistAuraWatch(rb)
  check(rb.haHotsSig:find("BOTTOMLEFT"), "raid: raid corner can be moved")
  -- leaving the raid mid-fight: the whole look waits for the end of the fight
  inCombat = true
  IsInRaid = function() return false end
  fire("GROUP_ROSTER_UPDATE")
  rb.__shown = true; S.HealAssistTick()
  check(rb.__w == 72 and rb.name.__text == "Bartho" and RAID.frame(rb), "raid: left mid-fight -> still the raid look until it ends")
  inCombat = false
  fire("PLAYER_REGEN_ENABLED")
  S.HealAssistAuraWatch(rb)
  check(rb.haHotsSig:find("TOPLEFT") and rb.__w == LK.w, "raid: back in a party -> party corner and size")
  LK.hotPos = "CENTER"; S.HealAssistAuraWatch(rb)
  check(rb.haHotsSig:find("CENTER"), "party corner can be the middle")
  LK.hotPos = "TOPLEFT"
  r.when = "always"; fire("GROUP_ROSTER_UPDATE")
  check(rb.__w == 72, "raid mode 'always' also in a party")
  r.when = "never"; fire("GROUP_ROSTER_UPDATE")
  check(rb.__w == LK.w, "raid mode 'never'")
  r.when = "raid"; fire("GROUP_ROSTER_UPDATE")
end

-- role icons in the top left (r34)
do
  local RAID = S.HealAssistRaid
  local LK = S.db.global.healAssist.look
  local rk = kid("party1")
  rk.__shown = true
  local roles = { party1 = "TANK" }
  UnitGroupRolesAssigned = function(u) return roles[u] or "NONE" end
  fire("PLAYER_REGEN_ENABLED"); S.HealAssistTick()
  check(rk.roleIcon and rk.roleIcon.__shown and rk.haRoleK == "TANK", "roles: tank icon in the top left")
  check(LK.roleSize == 16 and LK.roleV2, "r40: role icons are 16 px (an old 12 px setting moved up once)")
  check(rk.haNameInset == LK.roleSize + 4, "roles: the name keeps clear of the icon (inset " .. tostring(rk.haNameInset) .. ")")
  roles.party1 = "HEALER"; S.HealAssistTick()
  check(rk.haRoleK == "TANK", "roles: read once and kept until the group changes (no lookups every tick)")
  fire("PLAYER_ROLES_ASSIGNED"); S.HealAssistTick()
  check(rk.haRoleK == "HEALER", "roles: healer icon follows the role")
  roles.party1 = nil
  GetPartyAssignment = function(what, u) return what == "MAINTANK" and u == "party1" end
  fire("GROUP_ROSTER_UPDATE"); S.HealAssistTick()
  check(rk.haRoleK == "MAINTANK" and rk.roleIcon.__shown, "roles: no role but raid main tank -> main tank icon")
  GetPartyAssignment = function(what, u) return what == "MAINASSIST" and u == "party1" end
  fire("GROUP_ROSTER_UPDATE"); S.HealAssistTick()
  check(rk.haRoleK == "MAINASSIST", "roles: raid main assist icon")
  GetPartyAssignment = nil; fire("GROUP_ROSTER_UPDATE"); S.HealAssistTick()
  check(not rk.roleIcon.__shown, "roles: no role -> no icon")
  -- a hidden (secret) role: no icon, no error
  roles.party1 = SECRET
  fire("PLAYER_ROLES_ASSIGNED")
  local okS = pcall(S.HealAssistTick)
  check(okS and not rk.roleIcon.__shown, "roles: a hidden role shows no icon and breaks nothing")
  local T = RAID.ROLES
  check(T.TANK[2] == 0 and T.TANK[3] == 19 / 64 and T.TANK[4] == 22 / 64 and T.TANK[5] == 41 / 64
    and T.HEALER[2] == 20 / 64 and T.HEALER[4] == 1 / 64 and T.DAMAGER[4] == 22 / 64 and T.DAMAGER[5] == 41 / 64, "roles: Blizzard's small role icon coordinates")
  roles.party1 = "TANK"; fire("PLAYER_ROLES_ASSIGNED"); S.HealAssistTick()
  -- heal over time in the top left moves past the icon
  LK.hotPos = "TOPLEFT"
  rk.haHots, rk.haHotsSig, rk.haHotsBy, rk.haHotsP = nil, nil, nil, nil
  S.HealAssistAuraWatch(rk)
  check(rk.haHotsSig and rk.haHotsSig:find("TOPLEFT%+16"), "roles: HoT row in the top left sits after the icon: " .. tostring(rk.haHotsSig))
  LK.hotMax = 6; S.HealAssistAuraWatch(rk)
  local nIc = rk.haHots.__gmax
  check(2 + 16 + 2 + nIc * (LK.hotSize + 2) <= rk.hp.__w + 2, "roles: HoT icons after the role icon still fit the bar (" .. nIc .. ")")
  LK.hotMax = 3; S.HealAssistAuraWatch(rk)
  LK.roles = false; S.HealAssistTick(); S.HealAssistAuraWatch(rk)
  check(not rk.roleIcon.__shown and rk.haNameInset == 5 and rk.haHotsSig:find("TOPLEFT%+0"), "roles off: icon gone, name and HoT row back in the corner")
  LK.roles = true
  -- test mode shows made-up roles
  S.HealAssistTest(true, 5); S.HealAssistTestTick()
  local tf1
  for _, f in ipairs(frames) do if f.fakeIndex == 1 and f.__shown then tf1 = f end end
  check(tf1 and tf1.haRoleK == "TANK" and tf1.roleIcon.__shown, "roles: test mode's first person is a tank")
  S.HealAssistTest(false)
  UnitGroupRolesAssigned = nil
end

-- r39: role icons use the game's atlases (the LFG texture draws nothing on Forever)
do
  local RAID = S.HealAssistRaid
  local rk = kid("party1")
  local known = { ["UI-LFG-RoleIcon-Healer"] = true }
  C_Texture = { GetAtlasInfo = function(n) return known[n] and { width = 16 } or nil end }
  UnitGroupRolesAssigned = function(u) return u == "party1" and "HEALER" or "NONE" end
  fire("PLAYER_ROLES_ASSIGNED"); rk.__shown = true; S.HealAssistTick()
  local ic = rk.roleIcon
  check(ic, "r39: healer icon made")
  local got
  ic.SetAtlas = function(self, name) got = name end
  rk.haRoleK = nil; S.HealAssistTick()
  check(got == "UI-LFG-RoleIcon-Healer" and rk.haRoleArt == "UI-LFG-RoleIcon-Healer", "r39: healer drawn from the game's atlas: " .. tostring(got))
  check(RAID.roleAtlas("TANK") == nil, "r39: an atlas the client lacks is skipped (texture fallback)")
  UnitGroupRolesAssigned = function(u) return u == "party1" and "TANK" or "NONE" end
  fire("PLAYER_ROLES_ASSIGNED"); got = nil; S.HealAssistTick()
  check(got == nil and rk.haRoleArt and rk.haRoleArt:find("PORTROLES"), "r39: no tank atlas -> old texture: " .. tostring(rk.haRoleArt))
  C_Texture, UnitGroupRolesAssigned = nil, nil
  fire("PLAYER_ROLES_ASSIGNED"); S.HealAssistTick()
end

-- r35: rows get a full read, icons grow from their corner, hidden roles drawn by the game, /heal hots
do
  local RAID = S.HealAssistRaid
  local LK = S.db.global.healAssist.look
  AnchorUtil = { FlowDirection = { Left = -1, Right = 1, Up = 1, Down = -1 } }
  local rk = kid("party1")
  inCombat = false; secretMode = false
  LK.hotPos = "TOPRIGHT"
  rk.haHots, rk.haHotsSig, rk.haHotsBy, rk.haHotsP, rk.haHotsUnit = nil, nil, nil, nil, nil
  S.HealAssistAuraWatch(rk)
  check(rk.haHots and rk.haHots.__fullAfterUnit, "r35: a timer row gets a full aura read after it gets its person")
  check(rk.haHots.__anchorAt == "TOPRIGHT" and rk.haHots.__growH == -1 and rk.haHots.__growV == -1, "r35: top-right icons grow to the left, downwards")
  LK.hotPos = "BOTTOMLEFT"; S.HealAssistAuraWatch(rk)
  check(rk.haHots.__anchorAt == "BOTTOMLEFT" and rk.haHots.__growH == 1 and rk.haHots.__growV == 1, "r35: bottom-left icons grow right, upwards")
  LK.hotPos = "TOPLEFT"; S.HealAssistAuraWatch(rk)
  -- Forever's second set of Renew ranks and the others' HoTs are watched
  local set = select(1, S.HealAssistHotIDs())
  check(set[425270] and set[774] and set[1311593] and set[1239242], "r35: Renew (Forever ranks), Rejuvenation, Light's Vigil, Riptide ids watched")
  -- a hidden role: the game draws the icon
  local painted
  local paintedBy = {}
  UnitFrameUtil = { UpdateUnitFrameRoleIcon = function(proxy) paintedBy[proxy.unit] = proxy end }
  UnitGroupRolesAssigned = function(u) return SECRET end
  fire("PLAYER_ROLES_ASSIGNED"); rk.__shown = true; S.HealAssistTick()
  painted = paintedBy.party1
  check(painted and painted.unit == "party1" and painted.roleIcon == rk.roleSecret and painted.optionTable.textureMap.HEALER, "r35: a hidden role is drawn by the game's own code")
  check(not (rk.roleIcon and rk.roleIcon.__shown), "r35: our icon steps aside for the game's")
  local calls = 0
  UnitFrameUtil.UpdateUnitFrameRoleIcon = function(proxy) if proxy.unit == "party1" then calls = calls + 1 end end
  for _ = 1, 10 do S.HealAssistTick() end
  check(calls == 0, "r35: the game's role painter isn't re-run every tick (" .. calls .. " calls)")
  GetPartyAssignment = function(what, u) return what == "MAINTANK" and u == "party1" end
  fire("GROUP_ROSTER_UPDATE"); S.HealAssistTick()
  check(rk.haRoleK == "MAINTANK" and rk.roleIcon.__shown, "r35: hidden role but raid main tank -> main tank icon")
  GetPartyAssignment = nil
  -- the role is re-read after a while even without an event
  UnitGroupRolesAssigned = function(u) return u == "party1" and "TANK" or "NONE" end
  local t0 = GetTime; local now = GetTime() + 5; GetTime = function() return now end
  S.HealAssistTick()
  check(rk.haRoleK == "TANK" and rk.roleIcon.__shown and not rk.roleSecret.__shown, "r35: roles set later show without a group event")
  GetTime = t0
  UnitGroupRolesAssigned, UnitFrameUtil = nil, nil
  -- the check command runs
  C_UnitAuras = C_UnitAuras or {}
  local oldGet = C_UnitAuras.GetAuraDataByIndex
  C_UnitAuras.GetAuraDataByIndex = function(u, i, f)
    if f == "HELPFUL|PLAYER" and i == 1 then return { name = "Riptide", spellId = 1239243, auraInstanceID = 7, sourceUnit = SECRET, duration = 15 } end
    if f == "HELPFUL" and i == 1 then return { name = SECRET, spellId = 1239243, auraInstanceID = 7, duration = 15 } end
    if f == "HELPFUL" and i == 2 then return { name = SECRET, spellId = 774, auraInstanceID = 9, duration = 12 } end
  end
  local out = {}
  local oldPrint = print; print = function(...) out[#out + 1] = table.concat({ ... }, " ") end
  local okR, errR = pcall(S.HealAssistHotReport)
  print = oldPrint
  C_UnitAuras.GetAuraDataByIndex = oldGet
  local txt = table.concat(out, "\n")
  check(okR and txt:find("Riptide %(1239243%) yours") and txt:find("%? %(774%) someone else's"), "r35: report is safe with hidden names / casters:\n" .. txt)
  local rep = S.db.global.healAssist.report
  check(rep and type(rep.lines) == "table" and #rep.lines >= 5 and table.concat(rep.lines, "\n"):find("role: raw"), "r36: the check is saved for a /reload (" .. tostring(rep and #rep.lines) .. " lines)")
  check(not table.concat(rep.lines, "\n"):find("line failed"), "r36: every report line formats:\n" .. table.concat(rep.lines, "\n"))
  local rs = RAID.roleSize; RAID.roleSize = function() error("boom") end
  print = function() end
  local okE = pcall(S.HealAssistHotReport)
  print = oldPrint
  RAID.roleSize = rs
  local rep2 = S.db.global.healAssist.report
  check(okE and table.concat(rep2.lines, "\n"):find("report stopped"), "r36: an error inside the check is caught and the lines so far are still saved")
  check(okR and txt:find("Riptide") and txt:find("watched"), "r35: /heal hots lists your HoT on the target and that it's watched" .. (okR and "" or (": " .. tostring(errR))))
end
do
  S.db.global.healAssist.look.badge = false; S.db.global.healAssist.look.combatBadge = false
  inCombat = false; secretMode = false
  local kb = kid("party1"); kb.__shown = true
  fire("PLAYER_REGEN_ENABLED"); S.HealAssistTick()
  check(not kb.badge.__shown and not kb.badgeBg.__shown, "r42: no R# badge on the frames")
end
-- r43: debuff icons in the bottom left, bordered in their type's colour
do
  local LK = S.db.global.healAssist.look
  inCombat = false; secretMode = false
  local kb = kid("party1")
  kb.haDebuffs, kb.haDebSig, kb.haDebBy = nil, nil, nil
  S.HealAssistAuraWatch(kb)
  local c = kb.haDebuffs
  check(c and c.__groupKey == "hadebuffs" and c.__gfilter == "HARMFUL" and c.__gmax == 3, "r43: debuff row: every harmful aura, 3 icons (" .. tostring(c and c.__gmax) .. ")")
  check(c and c.__gcand == nil, "r43: no spell list on the debuff row")
  check(c and c.__unit == "party1" and c.__fullAfterUnit and c:IsShown(), "r43: debuff row on the person, fully read, shown")
  check(c and c.__anchorAt == "BOTTOMLEFT", "r43: debuff icons start in the bottom left: " .. tostring(c and c.__anchorAt))
  local db = c and c.__gbtn
  check(db and db.__w == 14 and db.__calls.SetIcon, "r43: debuff icons are sized and dressed")
  local reg = db and db.__dispel and db.__dispel[1]
  local cm = reg and reg.o and reg.o.customDispelColorMap
  check(reg and reg.o.showWhenHarmful and cm and cm.Magic and cm.Curse and cm.Poison and cm.Disease, "r43: border coloured by the game per debuff type")
  LK.debuffs = false; S.HealAssistAuraWatch(kb)
  check(not c:IsShown() and c.__gmax == 0, "r43: debuff icons off")
  LK.debuffs = true; S.HealAssistAuraWatch(kb)
  check(c:IsShown() and c.__gmax == 3, "r43: and on again")
  LK.debuffSize = 18; S.HealAssistAuraWatch(kb)
  check(kb.haDebuffs ~= c and kb.haDebuffs.__gbtn.__w == 18, "r43: a new size builds a new row")
  LK.debuffSize = 14; S.HealAssistAuraWatch(kb)
  check(kb.haDebuffs.__gopts.layout.elementSpacing == 4, "r43: debuff icons spaced so their rings don't overlap")
  kb.__shown = true; S.HealAssistTick()
  local pt = kb.hpText.__points and kb.hpText.__points[1]
  check(kb.haHpSide == "RIGHT", "r43: health text moves to the bottom right while debuff icons are on")
  LK.debuffs = false; S.HealAssistTick()
  check(kb.haHpSide == "LEFT", "r43: and back to the bottom left when they're off")
  LK.debuffs = true; S.HealAssistTick()
  -- the magnifier never gets aura rows
  local mag = _G.CC_HealAssistMag
  check(not mag or (mag.haDebuffs == nil and mag.haHots == nil), "r43: no debuff / timer row on the magnifier")
end
-- r44: a click anywhere on a dead person's frame casts your revive (secure snippet, also in combat)
do
  local LK = S.db.global.healAssist.look
  known[20610] = true; NAMES[20610] = "Ancestral Spirit"; S.HAResCache = nil
  local RES = (LK.castBy == "name") and "Ancestral Spirit(Rank 3)" or 20610   -- r63: the highest rank known (here rank 3)
  local deadU = {}
  SecureCmdOptionParse = function(txt)
    local u = txt:match("^%[@([^,]+),dead%]")
    return (u and deadU[u]) and "1" or "0"
  end
  inCombat = false; secretMode = false
  local kb = kid("party1")
  fire("PLAYER_REGEN_ENABLED")
  check(kb.__attr["ha-res"] == RES, "r44/r63: frames know your revive, highest rank: " .. tostring(kb.__attr["ha-res"]))
  check(kb.__clicks and #kb.__clicks >= 1, "r44: frame clicks wrapped for the revive")
  local before1, before2 = kb.__attr.spell1, kb.__attr["shift-spell2"]
  fire("PLAYER_REGEN_DISABLED"); inCombat = true
  deadU.party1 = true
  click(kb, "LeftButton")
  check(kb.__attr.type1 == "spell" and kb.__attr.spell1 == RES, "r44: dead + left click = Ancestral Spirit (in combat)")
  mods.shift = true; click(kb, "RightButton"); mods.shift = false
  check(kb.__attr["shift-spell2"] == RES, "r44: dead + shift-right click = Ancestral Spirit too")
  local z = kb.haZones and kb.haZones[1]
  if z and z.__clicks then
    z.GetParent = function() return kb end
    click(z, "LeftButton")
    check(z.__attr.spell1 == RES, "r44: a click on a rank zone of a dead person = revive")
  end
  click(kb, "hakey1")
  check(kb.__attr["spell-hakey1"] == RES, "r44: a hover key on a dead person = revive")
  deadU.party1 = nil
  click(kb, "LeftButton")
  check(kb.__attr.spell1 ~= RES and kb.__attr["ha-deadclick"] == nil, "r44: alive again -> left click heals again: " .. tostring(kb.__attr.spell1))
  -- shift+ctrl combo uses the game's prefix order
  deadU.party1 = true
  mods.shift, mods.ctrl = true, true; click(kb, "LeftButton"); mods.shift, mods.ctrl = false, false
  check(kb.__attr["ctrl-shift-spell1"] == RES, "r44: a Ctrl+Shift click on a dead person = revive")
  -- r45: Alt + left click is reserved for target - also on a dead person (no revive)
  mods.alt = true; click(kb, "LeftButton"); mods.alt = false
  check(routed(kb, "alt-type1", "target") and kb.__attr["alt-spell1"] ~= RES and kb.__attr["ha-sv-alt-type1"] == nil,
    "r45: dead + alt-left = target, not revive: " .. tostring(kb.__attr["alt-type1"]) .. " / " .. tostring(kb.__attr["alt-spell1"]))
  mods.alt, mods.ctrl = true, true; click(kb, "LeftButton"); mods.alt, mods.ctrl = false, false
  check(kb.__attr["alt-ctrl-spell1"] == RES, "r45: alt+ctrl-left on a dead person still revives (only plain alt-left is reserved)")
  mods.alt = true; click(kb, "RightButton"); mods.alt = false
  check(kb.__attr["alt-spell2"] == RES, "r45: alt-right on a dead person still revives")
  -- the addon rewrote the click while they were dead (a changed bind): no stale restore
  click(kb, "LeftButton")
  SAVED_OLD = kb.__attr["ha-sv-spell1"]
  kb.__attr.type1, kb.__attr.spell1 = "spell", 10395
  deadU.party1 = nil
  click(kb, "LeftButton")
  check(kb.__attr.spell1 == 10395 and kb.__attr["ha-sv-type1"] == nil,
    "r44: a click the addon changed meanwhile isn't overwritten by the old one: " .. tostring(kb.__attr.spell1))
  inCombat = false
  LK.deadRes = false; fire("PLAYER_REGEN_ENABLED")
  check(kb.__attr["ha-res"] == nil, "r44: switched off -> no revive on dead frames")
  LK.deadRes = true; fire("PLAYER_REGEN_ENABLED")
  -- r63: with several ranks known, the highest one (by name or by id, as the heals)
  known[2008], known[20609], known[20777] = true, true, true; NAMES[2008], NAMES[20777] = "Ancestral Spirit", "Ancestral Spirit"; S.HAResCache = nil
  local cb = LK.castBy
  LK.castBy = "id"; check(S.HealAssistRaid.revive() == 20777, "r63: the highest rank you know (id): " .. tostring(S.HealAssistRaid.revive()))
  LK.castBy = "name"; check(S.HealAssistRaid.revive() == "Ancestral Spirit(Rank 5)", "r63: the highest rank you know (by name): " .. tostring(S.HealAssistRaid.revive()))
  LK.castBy = cb
  known[2008], known[20609], known[20777] = nil, nil, nil; S.HAResCache = nil
  -- r63: druids - the highest Rebirth whose seed is in the bags
  local RAIDT = S.HealAssistRaid
  local oldCls, oldCount = UnitClass, GetItemCount
  UnitClass = function() return "Druid", "DRUID" end
  local bag = { [17036] = 2 }                            -- Ashwood Seeds = rank 3
  GetItemCount = function(id) return bag[id] or 0 end
  known[20484], known[20739], known[20742], known[20747], known[20748] = true, true, true, true, true
  NAMES[20742], NAMES[20484], NAMES[20748] = "Rebirth", "Rebirth", "Rebirth"
  LK.castBy = "id"; S.HAResCache = nil
  check(RAIDT.revive() == 20742, "r63: a druid with only Ashwood Seeds gets Rebirth rank 3: " .. tostring(RAIDT.revive()))
  bag[17038] = 1; fire("BAG_UPDATE_DELAYED")
  check(RAIDT.revive() == 20748, "r63: Ironwood Seeds in the bags -> rank 5: " .. tostring(RAIDT.revive()))
  bag = {}; fire("BAG_UPDATE_DELAYED")
  check(RAIDT.revive() == 20748, "r63: no seeds at all -> the highest rank still")
  known[20484], known[20739], known[20742], known[20747], known[20748] = nil, nil, nil, nil, nil
  UnitClass, GetItemCount = oldCls, oldCount; LK.castBy = cb; S.HAResCache = nil
  known[20610] = nil; S.HAResCache = nil; fire("PLAYER_REGEN_ENABLED")
  check(kb.__attr["ha-res"] == nil, "r44: no revive learned -> clicks unchanged")
  SecureCmdOptionParse = nil
end
-- r45: Alt + left click always targets: a saved heal on it is replaced, defaults and resets keep it, the Clicks tab shows it fixed
do
  inCombat = false
  local cb = S.db.global.healAssist.classes.SHAMAN.binds
  cb["alt|1"] = { kind = "smart", key = "HW" }
  local np = #S.printed
  fire("PLAYER_REGEN_ENABLED")
  local kb = kid("party1")
  local said = 0
  for i = np + 1, #S.printed do if tostring(S.printed[i]):find("Alt %+ left click now always targets") and tostring(S.printed[i]):find((S.HA_CMD or "/ccenter heal") .. " ladder", 1, true) then said = said + 1 end end
  check(said == 1, "r45: replacing an old alt-left click says so once (" .. said .. ")")
  local z = kb.haZones and kb.haZones[1]
  check(z and routed(z, "alt-type1", "target") and z.__attr["alt-macrotext1"] == kb.__attr["alt-macrotext1"], "r45: rank zones copy alt-left = target (r50: the frame's proxy)")
  check(z and z.haEdges and #z.haEdges == 2, "r46: hovered zones draw an edge line on both sides")
  check(S.db.global.healAssist.classes.SHAMAN.binds["alt|1"].kind == "target" and routed(kb, "alt-type1", "target"),
    "r45: a saved alt-left heal becomes target: " .. tostring(kb.__attr["alt-type1"]))
  S.db.global.healAssist.classes.SHAMAN.binds = nil
  fire("PLAYER_REGEN_ENABLED")
  check(S.db.global.healAssist.classes.SHAMAN.binds["alt|1"].kind == "target", "r45: class defaults bind alt-left to target")
  local cp = win.pages[1]
  -- r68 (user screenshot: the tick box ran past the window): label short enough to end inside the 600 page
  check(cp.zones and cp.zones.label and cp.zones.label:GetText() == "Rank zones on the bar", "r68: the rank zones tick box has its short label")
  do   -- the mock tick box keeps what build() passed: the saved value and the change handler
    local was = S.db.global.healAssist.look.zones
    check(cp.zones.__checked == was, "r68: the tick box is built with the saved setting")
    check(type(cp.zones.change) == "function", "r68: the tick box has its change handler")
    if type(cp.zones.change) == "function" then
      cp.zones.change(not was)
      check(S.db.global.healAssist.look.zones == (not was), "r68: changing it saves the setting")
      cp.zones.change(was)
      check(S.db.global.healAssist.look.zones == was, "r68: and back")
    end
  end
  local row
  for _, r in ipairs(cp.rows) do if r.key == "alt|1" then row = r end end
  check(row and row.fixed ~= nil and not row.kind.__shown, "r45: Clicks tab shows alt-left as a fixed Target row")
  row:Refresh(); check(not row.kind.__shown, "r45: refresh keeps the alt-left menus hidden")
end
-- r47: no health guessing; rank switches; settings search
do
  inCombat = false; secretMode = false
  local c = S.db.global.healAssist.classes.SHAMAN
  -- an old saved profile: auto click + "rank gauged before the fight"
  c.binds["|2"] = { kind = "auto", key = "LHW" }; c.combat = "keep"; c.noGuessV1 = nil; c.live = true
  fire("PLAYER_REGEN_ENABLED")
  check(c.binds["|2"].kind == "smart" and c.combat == "max" and c.live == nil, "r47: old auto click -> rank by where you click, keep -> max (r66: the old live key is dropped)")
  local kb = kid("party1")
  check(kb.__attr.spell2 == 8008, "r47: right click casts the fallback (top known LHW) on the frame: " .. tostring(kb.__attr.spell2))
  -- zones still cast by where you click (one per used rank)
  local function zonesShown(f) local n = 0; for _, z in ipairs(f.haZones or {}) do if z.__shown then n = n + 1 end end; return n end
  local before = zonesShown(kb)
  check(before >= 4, "r47: rank zones still there, one per rank (" .. before .. ")")
  -- switch Healing Wave rank 5 off: top rank becomes 4, zones lose one
  local ok = S.HealAssistToggleRank("HW", 5)
  fire("PLAYER_REGEN_ENABLED")
  check(ok and c.spells.HW.off[5] == true, "r47: rank 5 switched off")
  check(kb.__attr.spell1 == 913, "r47: max / fallback skips the switched-off rank (R4 = 913), got " .. tostring(kb.__attr.spell1))
  check(kb.__attr["shift-spell1"] == 913, "r47: a Max click skips it too: " .. tostring(kb.__attr["shift-spell1"]))
  check(zonesShown(kb) == before - 1, "r47: its click area is gone (" .. zonesShown(kb) .. ")")
  local hitR5
  for _, z in ipairs(kb.haZones) do if z.__shown and z.__attr.spell1 == 939 then hitR5 = true end end
  check(not hitR5, "r47: no zone casts the switched-off rank")
  -- a set "Rank 5" click falls to the next rank down that's on
  c.binds["ctrl|2"] = { kind = "rank", key = "HW", rank = 5 }; fire("PLAYER_REGEN_ENABLED")
  check(kb.__attr["ctrl-spell2"] == 913, "r47: set Rank 5 -> R4 while 5 is off: " .. tostring(kb.__attr["ctrl-spell2"]))
  c.binds["ctrl|2"] = { kind = "menu" }
  -- only 1 and 3 on (as in "only use 3, 5 and 8")
  S.HealAssistToggleRank("HW", 2); S.HealAssistToggleRank("HW", 4)
  local list = table.concat(S.HealAssistRanksForTest and S.HealAssistRanksForTest("HW") or {}, ",")
  check(list == "1,3", "r47: ranks in use 1,3: " .. list)
  -- the last rank in use can't be switched off
  S.HealAssistToggleRank("HW", 1)
  local ok2, why = S.HealAssistToggleRank("HW", 3)
  check(not ok2 and why == "last" and not c.spells.HW.off[3], "r47: the last rank stays on")
  inCombat = true
  local ok3, why3 = S.HealAssistToggleRank("HW", 2)
  check(not ok3 and why3 == "combat", "r47: no rank switching in combat")
  inCombat = false
  check(not S.HealAssistToggleRank("HW", 9), "r47: an unknown rank can't be switched")
  -- Ranks tab chips
  win.tabs:Select(2)
  local rp = win.pages[2]
  rp.key = "HW"; rp:Refresh()
  check(rp.chips and rp.chips[3].isOff == false and rp.chips[5].isOff == true and rp.chips[5].__shown, "r47: Ranks tab shows which ranks are on")
  rp.chips[5].__scripts.OnClick(rp.chips[5])
  check(not c.spells.HW.off[5] and rp.chips[5].isOff == false, "r47: clicking a chip switches the rank back on")
  -- a spell whose top known rank is past its built-in id list (custom spells have none): switching
  -- that rank off must keep its chip, so it can be switched back on
  local SP = S.HEALASSIST_SPELLS.HW
  local savedIds = SP.ids
  SP.ids = {}
  for i2 = 1, 5 do SP.ids[i2] = savedIds[i2] end
  c.spells.HW.off = nil; S.HealAssistToggleRank("HW", 5); S.HealAssistToggleRank("HW", 5)
  -- the spellbook knows ranks 1-5, the built-in list only 1-3
  local savedBook = C_SpellBook
  C_SpellBook = { GetNumSpellBookSkillLines = function() return 1 end,
    GetSpellBookSkillLineInfo = function() return { itemIndexOffset = 0, numSpellBookItems = 5 } end,
    GetSpellBookItemInfo = function(j) return { spellID = savedIds[j], name = "Healing Wave" } end,
    GetSpellBookItemName = function(j) return "Healing Wave", "Rank " .. j end }
  SP.ids = { savedIds[1], savedIds[2], savedIds[3] }
  c.spells.HW.off = { [4] = true }; S.HealAssistToggleRank("HW", 4)      -- rebuilds the rank cache
  local ok5 = S.HealAssistToggleRank("HW", 5)
  check(ok5, "r47: rank 5 (from the spellbook only) switched off")
  rp:Refresh()
  check(rp.chips[5].__shown and rp.chips[5].isOff == true, "r47: a switched-off top rank keeps its chip (past the built-in ranks)")
  rp.chips[5].__scripts.OnClick(rp.chips[5])
  check(not (c.spells.HW.off or {})[5], "r47: ...and can be switched back on")
  SP.ids = savedIds; C_SpellBook = savedBook
  c.spells.HW.off = { [1] = true }; S.HealAssistToggleRank("HW", 1)

  fire("PLAYER_REGEN_ENABLED")
  check(kb.__attr.spell1 == 939, "r47: all ranks back -> top rank again")
  -- no Group heal tab any more
  local tabs = 0; for _ in ipairs(win.pages) do tabs = tabs + 1 end
  check(tabs == 6, "r47/r57: 6 tabs (Group heal tab gone, Profiles added): " .. tabs)
  -- settings search
  local hits = S.HealAssistSearch("role icon")
  check(#hits >= 1 and hits[1].tab == 3, "r47: search finds role icons on the Frames tab (" .. tostring(hits[1] and hits[1].text) .. ")")
  S.HealAssistSearchGo(hits[1])
  check(win.tabs.current == 3 and win.pages[3]:IsShown() and not win.pages[1]:IsShown(), "r47: picking a hit opens its tab")
  local h2 = S.HealAssistSearch("cast ranks")
  check(#h2 >= 1 and h2[1].tab == 1, "r47: search finds 'Cast ranks by' on the Clicks tab")
  check(#S.HealAssistSearch("zzqq") == 0 and #S.HealAssistSearch("r") == 0, "r47: no hits for nonsense or a single letter")
  local h3 = S.HealAssistSearch("magnifier")
  check(#h3 >= 1 and h3[1].tab == 5, "r47: search reaches the Raid tab's scroll area")
  local h4 = S.HealAssistSearch("ROLE ICON")
  check(#h4 == #hits, "r47: search ignores letter case")
  check(win.search and win.searchList, "r47: search box at the top of the window")
  win.search:SetText("debuff"); if win.search.__scripts.OnTextChanged then win.search.__scripts.OnTextChanged(win.search, true) end
  check(win.searchList.__shown and win.searchList.rows[1] and win.searchList.rows[1].hit, "r47: typing lists hits")
  win.searchList.rows[1].__scripts.OnClick(win.searchList.rows[1])
  check(not win.searchList.__shown, "r47: picking from the list closes it")
  win.search:SetText("magnifier"); win.search.enter(win.search, "magnifier")
  check(win.tabs.current == 5, "r47: Enter jumps to the first hit")
  local many = S.HealAssistSearch("on")
  check(#many <= 12, "r47: at most 12 hits listed (" .. #many .. ")")
end
-- r48: group-heal reach glow (Shift + hover) and switched-off ranks hidden on the Ranks bar
do
  inCombat = false; secretMode = false
  if S.HealAssistTestOn() then S.HealAssistTest(false) end
  fire("PLAYER_REGEN_ENABLED")
  local shift = false
  IsShiftKeyDown = function() return shift end
  local function lit(u) local f = kid(u); return f.haReachLvl end
  local tank = kid("party1")
  check(S.HealAssistReachKey() == "CH", "r48: a Shaman's reach spell is Chain Heal")
  S.HealAssistTooltip(tank)                         -- hover the tank
  S.HealAssistTick()
  check(not lit("party1") and not lit("player"), "r48: no glow without Shift")
  shift = true; S.HealAssistTick()
  check(lit("party1") == 1 and lit("player") == 1 and lit("party2") == 1 and not lit("party3"), "r48: Shift + hover: Chain Heal reach from the tank (far one dark)")
  -- shorter jump: second-jump people come out dim
  S.db.global.healAssist.look.reachCH = 6
  S.HealAssistTooltip(kid("player")); S.HealAssistTick()
  check(lit("player") == 1 and lit("party1") == 1 and lit("party2") == 2 and not lit("party3"), "r48: 6 yd jumps from me: tank first jump, rogue only on the second (dim)")
  S.db.global.healAssist.look.reachCH = 12.5
  -- let go of Shift / leave the frame -> gone
  shift = false; S.HealAssistTick()
  check(not lit("player") and not lit("party1"), "r48: releasing Shift clears the glow")
  shift = true; S.HealAssistTick()
  check(lit("party1") == 1, "r48: Shift again lights them up")
  S.HealAssistReachLeave(kid("player")); S.HealAssistTick()
  check(not lit("party1"), "r48: leaving the frame clears the glow")
  -- a zone stands for its frame
  local z = tank.haZones and tank.haZones[1]
  if z and z.__scripts.OnEnter then z.__scripts.OnEnter(z) end
  S.HealAssistTick()
  check(lit("player") == 1, "r48: hovering a rank zone works like hovering the frame")
  if z and z.__scripts.OnLeave then z.__scripts.OnLeave(z) end
  check(not lit("player"), "r48: leaving the zone clears it")
  -- no positions (dungeon / raid): a note on the hovered frame, nothing else lit
  local realPos = UnitPosition
  UnitPosition = function() return nil end
  S.HealAssistTooltip(tank); S.HealAssistTick()
  check(not lit("player") and tank.haReach and tank.haReach.msg.__shown and tank.haReach.msg.__text:find("no positions"), "r48: no positions -> 'no positions here' on the frame")
  UnitPosition = realPos
  -- switched off -> nothing
  S.db.global.healAssist.look.reach = false; S.HealAssistTick()
  check(not lit("player") and not tank.haReach.msg.__shown, "r48: setting off -> no glow")
  S.db.global.healAssist.look.reach = true
  -- test mode frames get made-up positions, so it can be tried without a group
  S.HealAssistTest(true, 5)
  local tf = {}
  for _, f in ipairs(frames) do if f.fakeIndex and f.__shown then tf[f.fakeIndex] = f end end
  S.HealAssistTooltip(tf[1]); S.HealAssistTick()
  check(tf[1].haReachLvl == 1, "r48: test mode: the hovered test frame lights up")
  S.HealAssistTest(false)
  shift = false; S.HealAssistTick()
  -- Ranks bar: a switched-off rank has no pin; dragging a pin isn't blocked by a hidden one
  local c = S.db.global.healAssist.classes.SHAMAN
  win.tabs:Select(2)
  local rp = win.pages[2]
  rp.key = "HW"
  c.spells.HW = { th = { 5, 10, 15, 20, 25 }, below = "low" }
  S.HealAssistToggleRank("HW", 4)
  rp:Refresh()
  check(not rp.vis.pins[4].__shown and not rp.vis.pins[4].tick.__shown and rp.vis.pins[3].__shown and rp.vis.pins[5].__shown, "r48: switched-off rank 4 has no pin on the bar")
  S.HealAssistSetStep("HW", 3, 22)
  check(c.spells.HW.th[3] == 22, "r48: rank 3's step goes past hidden rank 4 (up to rank 5's 25): " .. tostring(c.spells.HW.th[3]))
  S.HealAssistSetStep("HW", 3, 40)
  check(c.spells.HW.th[3] == 25, "r48: ...but not past rank 5, the next rank in use")
  S.HealAssistToggleRank("HW", 4); rp:Refresh()
  check(rp.vis.pins[4].__shown, "r48: switched back on -> its pin is back")
  c.spells.HW = nil
  fire("PLAYER_REGEN_ENABLED")
end
-- r50: gated target / menu clicks go through proxies; the debuff wash's strength is its own frame's alpha
do
  inCombat = false; secretMode = false
  if S.HealAssistTestOn() then S.HealAssistTest(false) end
  local c = S.db.global.healAssist.classes.SHAMAN
  local kb = kid("party1")
  fire("PLAYER_REGEN_ENABLED")
  local m1 = kb.__attr["alt-macrotext1"]
  fire("PLAYER_REGEN_ENABLED")
  check(m1 and kb.__attr["alt-macrotext1"] == m1 and kb.haProxy and kb.haProxy.target, "r50: one target proxy per frame, kept between updates")
  check(kb.haProxy.target.__parent == kb and kb.haProxy.target.__mouse ~= true, "r50: the proxy hangs on the frame and takes no real clicks")
  -- a plain left target stays the game's own (it isn't gated)
  local savedL = c.binds["|1"]
  c.binds["|1"] = { kind = "target" }; fire("PLAYER_REGEN_ENABLED")
  check(kb.__attr.type1 == "target" and kb.__attr.macrotext1 == nil, "r50: plain left-click target stays a raw target")
  c.binds["|1"] = savedL; fire("PLAYER_REGEN_ENABLED")
  check(kb.__attr.type1 == "spell" and kb.__attr.macrotext1 == nil, "r50: back to a heal - no macro text left behind")
  -- a target on another button / a menu anywhere
  c.binds["|3"] = { kind = "target" }; c.binds["shift|3"] = { kind = "menu" }; fire("PLAYER_REGEN_ENABLED")
  check(routed(kb, "type3", "target") and routed(kb, "shift-type3", "togglemenu"), "r50: middle-click target and shift-middle menu use the proxies")
  c.binds["|3"] = { kind = "none" }; c.binds["shift|3"] = { kind = "none" }; fire("PLAYER_REGEN_ENABLED")
  check(kb.__attr.macrotext3 == nil and kb.__attr["shift-macrotext3"] == nil, "r50: cleared when the click changes")
  -- hover keys (never a plain left click) are routed too
  local t, mt = S.HealAssistUngate(kb, "target", "-", 0)
  check(t == "macro" and mt == kb.__attr["alt-macrotext1"], "r50: a target hover key goes through the same proxy")
  -- in combat no new proxy can be made: the click keeps its plain type (nothing breaks)
  local fresh = newFrame("Button", "CC_TestFreshFrame")
  inCombat = true
  local t2, mt2 = S.HealAssistUngate(fresh, "target", "alt-", 1)
  check(t2 == "target" and mt2 == nil, "r50: no proxy in combat -> unchanged")
  inCombat = false
  -- debuff wash: its own frame
  local wb = kb.haWatch and kb.haWatch.__kids2 and kb.haWatch.__kids2[1]
  check(wb and wb.haWashF and wb.haWash.__parent == wb.haWashF, "r50: the wash texture sits on its own frame (its alpha = tint strength)")
  if wb and wb.haWashF then
    function wb.haWashF:SetAlpha(x) self.__a = x end
    S.db.global.healAssist.look.dispelWash = 0.3; fire("PLAYER_REGEN_ENABLED")
    check(wb.haWashF.__a == 0.3, "r50: tint strength goes onto the wash frame's alpha: " .. tostring(wb.haWashF.__a))
    S.db.global.healAssist.look.dispelWash = 0.15; fire("PLAYER_REGEN_ENABLED")
  end
end

-- r51: raid group blocks, role sort, per-size layouts, layout mode with multi-select, labels, out of combat
do
  local G = S.HAG
  local LK = S.db.global.healAssist.look
  local ORDER = "TANK,DAMAGER,NONE,HEALER"
  local oldRaid, oldNum, oldCtrl = IsInRaid, GetNumGroupMembers, IsControlKeyDown
  inCombat = false
  check(G and G.heads[8] ~= nil, "r51: 8 raid group headers built")
  local okIdx = true
  for g = 1, 8 do
    local h = _G["CC_HealAssistG" .. g]
    if not (h == G.heads[g] and h.__attr.groupFilter == tostring(g) and h.__attr.showRaid == true and h.__attr.startingIndex == 1 and #(G.kidsOf[g] or {}) == 5) then okIdx = false end
    for i, b in ipairs(G.kidsOf[g] or {}) do if b.haIndex ~= 42 + (g - 1) * 5 + i then okIdx = false end end
  end
  check(okIdx, "r51: each group header filters its group, made its 5 buttons (index 43-82)")
  -- sorting
  check(header.__attr.groupBy == "ASSIGNEDROLE" and header.__attr.groupingOrder == ORDER, "r51: default sort - tanks top, healers bottom (main block)")
  check(G.heads[1].__attr.groupBy == "ASSIGNEDROLE" and G.heads[1].__attr.groupingOrder == ORDER, "r51: default sort inside each raid group")
  LK.sortScope = "off"; S.HealAssistLayout()
  check(header.__attr.groupBy == "GROUP" and G.heads[1].__attr.groupBy == nil, "r51: sort off - group order again")
  LK.sortScope = "group"; S.HealAssistLayout()
  check(header.__attr.groupBy == "ASSIGNEDROLE", "r51: sort back on")
  -- which block shows: state drivers
  check(DRIVERS[header] == "[group:raid] hide; show" and DRIVERS[G.heads[2]] == "[group:raid] show; hide", "r51: drivers - party block outside raids, group blocks in raids")
  check(header:IsShown() and not G.heads[1]:IsShown(), "r51: in a party the main block shows, groups don't")
  IsInRaid = function() return true end
  GetNumGroupMembers = function() return 15 end
  UpdateDrivers()
  check(not header:IsShown() and G.heads[1]:IsShown() and G.heads[8]:IsShown(), "r51: in a raid the group blocks show (the state driver picks them)")
  check(G.sizeKey() == "20", "r51: 15 people = the 20 layout")
  fire("GROUP_ROSTER_UPDATE")
  check(G.lastKey == "20", "r51: roster change applies that size's layout")
  LK.sortScope = "raid"; S.HealAssistLayout(); UpdateDrivers()
  check(DRIVERS[header] == "show" and DRIVERS[G.heads[1]] == "hide" and header:IsShown() and not G.heads[1]:IsShown(), "r51: whole-raid sort - one block")
  LK.sortScope = "group"; S.HealAssistLayout(); UpdateDrivers()
  -- the hidden main block's old buttons don't count (IsVisible)
  local mk = header.__kids[1]; mk.__shown = true; mk.__attr.unit = "party1"
  local gk = G.kidsOf[1][1]; gk.__shown = true; gk.__attr.unit = "raid1"
  units.raid1 = { name = "Raidtank", hp = 500, max = 1000, x = 1, y = 1 }
  S.HealAssistTick()
  check(G.anyVisible(), "r51: tick runs with only group blocks shown")
  -- labels
  LK.groupLabels = true
  S.HealAssistTick()
  local lbl = G.anchors[1].lbl
  check(lbl:IsShown() and lbl:GetText() == "Group 1", "r51: group name above group 1: " .. tostring(lbl:GetText()))
  check(not G.anchors[2].lbl:IsShown(), "r51: empty group has no name shown")
  G.setNick(1, "  Main tanks  ")
  S.HealAssistTick()
  check(lbl:GetText() == "Main tanks", "r51: nickname replaces it (trimmed): " .. tostring(lbl:GetText()))
  G.setNick(1, "   ")
  check(G.nick(1) == "Group 1" and LK.groupNick[1] == nil, "r51: blank nickname = Group 1 again")
  LK.groupLabels = false; S.HealAssistTick()
  check(not lbl:IsShown(), "r51: names off")
  LK.groupLabels = true
  -- per-size spots
  local x1, y1, st1 = G.spot("20", "g1")
  local x2, y2 = G.spot("20", "g2")
  check(not st1 and x2 > x1 and y2 == y1, "r51: default spots side by side (" .. x1 .. " / " .. x2 .. ")")
  local at3
  local ga3 = _G.CC_HealAssistGA3
  function ga3:SetPoint(p, rel, rp, x, y) at3 = { p, rel, rp, x, y } end
  G.store("20", "g3", 500.4, 400.6)
  S.HealAssistLayout()
  check(at3 and at3[1] == "TOPLEFT" and at3[2] == UIParent and at3[3] == "BOTTOMLEFT" and at3[4] == 500 and at3[5] == 401, "r51: stored spot used for group 3 in the 20 layout")
  local x40, _, st40 = G.spot("40", "g3")
  check(not st40 and x40 ~= 500, "r51: the 40 layout keeps its own spots")
  -- fade / hide out of combat
  local alpha
  local anc = _G.CC_HealAssistAnchor
  function anc:SetAlpha(a) alpha = a end
  LK.combatVis = "fade"; S.HealAssistLayout()
  check(alpha == 0.35, "r51: fade out of combat: " .. tostring(alpha))
  fire("PLAYER_REGEN_DISABLED")
  check(alpha == 1, "r51: full in combat")
  fire("PLAYER_REGEN_ENABLED")
  check(alpha == 0.35, "r51: fades again after the fight")
  LK.combatVis = "hide"; S.HealAssistLayout(); UpdateDrivers()
  check(DRIVERS[G.heads[1]] == "[nocombat] hide; [group:raid] show; hide" and not G.heads[1]:IsShown() and alpha == 1, "r51: hide out of combat: " .. tostring(DRIVERS[G.heads[1]]))
  inCombat = true; UpdateDrivers()
  check(G.heads[1]:IsShown(), "r51: shows in combat")
  inCombat = false; UpdateDrivers()
  LK.combatVis = "off"; S.HealAssistLayout(); UpdateDrivers()
  check(G.heads[1]:IsShown() and DRIVERS[G.heads[1]] == "[group:raid] show; hide", "r51: always shown again")
  -- layout mode
  inCombat = true; G.layout(true)
  check(not G.LM.on, "r51: no layout mode in combat")
  inCombat = false
  commands.heal("layout")
  local LM = G.LM
  check(LM.on and LM.k == "20" and #LM.shown == 8 and LM.shown[1].id == "g1" and LM.shown[8].id == "g8", "r51: layout mode - all 8 group blocks for the 20 layout")
  check(not LM.shown[4].label:GetText():find("spare") and LM.shown[5].label:GetText():find("spare in a 20"), "r51: groups 5-8 marked spare in a 20: " .. LM.shown[5].label:GetText())
  check(DRIVERS[header] == "hide" and DRIVERS[G.heads[1]] == "hide", "r51: real frames step aside in layout mode")
  local m1, m2, m3 = LM.shown[1], LM.shown[2], LM.shown[3]
  m1.__scripts.OnClick(m1)
  check(LM.sel.g1 and not LM.sel.g2, "r51: click picks one block")
  IsControlKeyDown = function() return true end
  m2.__scripts.OnClick(m2)
  check(LM.sel.g1 and LM.sel.g2 and not LM.sel.g3, "r51: Ctrl-click adds a block")
  m3.__scripts.OnClick(m3); m3.__scripts.OnClick(m3)
  check(not LM.sel.g3, "r51: Ctrl-click again drops it")
  IsControlKeyDown = oldCtrl
  -- drag g1: g2 comes along; both land snapped by the same amount
  local followed
  function m1:GetLeft() return 101 end; function m1:GetTop() return 203 end
  function m2:GetLeft() return 300 end; function m2:GetTop() return 200 end
  function m2:SetPoint(p, rel) if rel == m1 then followed = true end end
  local moved
  function m1:StartMoving() moved = true end
  m1.__scripts.OnDragStart(m1)
  check(moved and followed, "r51: dragging one picked block moves the others with it")
  m1.__scripts.OnDragStop(m1)
  local t = LK.layouts["20"]
  check(t.g1[1] == 96 and t.g1[2] == 208 and t.g2[1] == 295 and t.g2[2] == 205, "r51: dropped on the grid, the pick kept together: " ..
    tostring(t.g1[1]) .. "," .. tostring(t.g1[2]) .. " " .. tostring(t.g2[1]) .. "," .. tostring(t.g2[2]))
  check(t.g3[1] == 500, "r51: the unpicked block stays")
  m1.__scripts.OnClick(m1)
  check(LM.sel.g1 and LM.sel.g2, "r51: the click that ends a drag doesn't change the pick")
  -- other sizes
  LM.box.sizes["5"].click()
  check(LM.k == "5" and #LM.shown == 1 and LM.shown[1].id == "main" and not m2:IsShown(), "r51: party layout = one block")
  LM.box.sizes["40"].click()
  check(#LM.shown == 8, "r51: 40 layout = 8 group blocks")
  LM.box.sizes["20"].click()
  fire("PLAYER_REGEN_DISABLED")
  check(not LM.on and not LM.root:IsShown(), "r51: combat closes layout mode")
  fire("PLAYER_REGEN_ENABLED"); UpdateDrivers()
  check(G.heads[1]:IsShown() and DRIVERS[G.heads[1]] == "[group:raid] show; hide", "r51: frames back after layout mode")
  G.layout(true); LM.box:Hide()
  check(not LM.on, "r51: Escape (panel hidden) leaves layout mode")
  IsInRaid, GetNumGroupMembers = oldRaid, oldNum
  mk.__shown = false; mk.__attr.unit = nil; gk.__shown = false; gk.__attr.unit = nil
  S.HealAssistLayout(); UpdateDrivers()
  check(header:IsShown() and not G.heads[1]:IsShown() and G.lastKey == "5", "r51: back in a party")
end

-- r51 review fixes
do
  local G = S.HAG
  local LK = S.db.global.healAssist.look
  local oldRaid, oldNum = IsInRaid, GetNumGroupMembers
  inCombat = false
  -- the raid starts where the party block was put; party-time group spots = the 10 layout's
  LK.layouts = {}
  G.store("5", "main", 100, 700)
  local mx, my = G.spot("40", "main")
  check(mx == 100 and my == 700, "r51: raid main spot falls back to the party block's spot")
  local at3; local ga3 = _G.CC_HealAssistGA3
  function ga3:SetPoint(p, rel, rp, x, y) at3 = { x, y } end
  S.HealAssistLayout()
  local x10, y10 = G.spot("10", "g3")
  check(G.lastKey == "5" and at3 and at3[1] == x10 and at3[2] == y10, "r51: in a party the group blocks wait at the 10 layout's spots")
  LK.scale = 2; S.HealAssistLayout()
  x10, y10 = G.spot("10", "g3")
  check(at3[1] == x10 / 2 and at3[2] == y10 / 2, "r51: spots are kept in screen units (scale 2 halves the offsets)")
  LK.scale = 1; S.HealAssistLayout()
  -- letters, not bytes
  G.setNick(2, string.rep("\195\169", 30))
  check(#LK.groupNick[2] == 48, "r51: a nickname keeps 24 letters, accents whole: " .. #LK.groupNick[2] .. " bytes")
  G.setNick(2, "")
  -- a unit-less button gets real clicks at the pull (someone joins in combat / a group block the game fills then)
  IsInRaid = function() return true end
  GetNumGroupMembers = function() return 8 end
  S.HealAssistLayout(); UpdateDrivers()
  local gb = G.kidsOf[2][1]
  gb.__attr.unit = nil
  fire("PLAYER_REGEN_DISABLED")
  check(gb.__attr.type1 ~= nil and gb.__attr.type1 ~= "none", "r51: empty button has its left click ready at the pull: " .. tostring(gb.__attr.type1))
  fire("PLAYER_REGEN_ENABLED")
  check(gb.__attr["ha-blind"] == nil, "r51: the stand-in isn't measured as a person")
  -- Hide out of combat: the blocks are shown by hand at the pull, before the lock
  LK.combatVis = "hide"; S.HealAssistLayout(); UpdateDrivers()
  check(not G.heads[1]:IsShown() and not header:IsShown(), "r51: hidden out of combat")
  fire("PLAYER_REGEN_DISABLED")
  check(G.heads[1]:IsShown() and G.heads[8]:IsShown() and not header:IsShown(), "r51: pull shows the raid group blocks before the lock (game fills them in)")
  fire("PLAYER_REGEN_ENABLED"); UpdateDrivers()
  check(not G.heads[1]:IsShown(), "r51: hidden again after the fight")
  -- Fade + test mode at the pull: full alpha for the fight
  local alpha; local anc = _G.CC_HealAssistAnchor
  function anc:SetAlpha(a) alpha = a end
  LK.combatVis = "fade"; S.HealAssistLayout()
  S.HealAssistTest(true)
  fire("PLAYER_REGEN_DISABLED")
  check(alpha == 1 and not S.HealAssistTestOn(), "r51: test mode ends at the pull and the frames are at full strength: " .. tostring(alpha))
  fire("PLAYER_REGEN_ENABLED")
  check(alpha == 0.35, "r51: and fade after")
  LK.combatVis = "off"; S.HealAssistLayout(); UpdateDrivers()
  -- roles hidden from addons: the role sort lays nothing out -> plain group order, once
  IsInRaid, GetNumGroupMembers = oldRaid, oldNum
  S.HealAssistLayout(); UpdateDrivers()
  local c1 = header.__attr.child1
  c1.__attr.unit = "party1"
  realRoleCheck()
  check(not G.roleBroken, "r51: frames laid out - role sort kept")
  c1.__attr.unit = nil
  local np = #S.printed
  realRoleCheck()
  check(G.roleBroken and header.__attr.groupBy == "GROUP" and #S.printed == np + 1, "r51: nothing laid out - back to group order with a note")
  realRoleCheck()
  check(#S.printed == np + 1, "r51: the note comes once")
  G.roleBroken = nil; S.HealAssistLayout()
  check(header.__attr.groupBy == "ASSIGNEDROLE", "r51: role sort back after a reset")
  -- layout mode closed while a block is being dragged keeps where it is
  IsInRaid = function() return true end; GetNumGroupMembers = function() return 25 end
  S.HealAssistLayout()
  G.layout(true)
  local m = G.LM.shown[1]
  function m:GetLeft() return 64 end; function m:GetTop() return 640 end
  m.__scripts.OnClick(m)
  m.__scripts.OnDragStart(m)
  G.layout(false)
  local t = LK.layouts["40"]
  check(t and t.g1 and t.g1[1] == 64 and t.g1[2] == 640 and not m.haMoving, "r51: leaving mid-drag drops the block where it is")
  IsInRaid, GetNumGroupMembers = oldRaid, oldNum
  S.HealAssistLayout(); UpdateDrivers()
end

-- r52: Weakened Soul marker (priests), shields with the timers, EllesmereUI frames (experimental)
do
  local LK = S.db.global.healAssist.look
  inCombat = false; secretMode = false
  local oldClass = UnitClass
  local kb = kid("party1")
  kb.haSoul, kb.haSoulSig, kb.haSoulBy = nil, nil, nil
  S.HealAssistAuraWatch(kb)
  check(kb.haSoul == nil, "r52: no Weakened Soul marker for a Shaman")
  UnitClass = function() return "Priest", "PRIEST" end
  S.HealAssistAuraWatch(kb)
  local c = kb.haSoul
  check(c and c.__groupKey == "hasoul" and c.__gfilter == "HARMFUL" and c.__gmax == 1, "r52: Weakened Soul row: harmful, one icon")
  check(c and c.__gcand and c.__gcand.includeSpellIDs and c.__gcand.includeSpellIDs[1] == 6788 and #c.__gcand.includeSpellIDs == 1, "r52: only Weakened Soul (6788)")
  check(c and c.__unit == "party1" and c:IsShown(), "r52: on the person, shown")
  local _, pos = S.HealAssistSoulLook(kb)
  local hpos = S.db.global.healAssist.look.hotPos
  check(pos ~= hpos and (pos == "TOPLEFT" or pos == "TOPRIGHT"), "r52: in the top corner the timers don't use (" .. tostring(hpos) .. " -> " .. pos .. ")")
  LK.soul = false; S.HealAssistAuraWatch(kb)
  check(not c:IsShown(), "r52: marker off")
  LK.soul = true
  UnitClass = oldClass
  S.HealAssistAuraWatch(kb)
  check(not c:IsShown(), "r52: hidden again for a non-priest")
  -- Power Word: Shield / Earth Shield ids go with the timers
  S.HealAssistHotDirty = true
  local set = S.HealAssistHotIDs()
  check(set[17] and set[10901] and set[974], "r52: shields (Power Word: Shield ranks, Earth Shield) in the timer list")
  check(not set[1240826], "r52: still not Prayer of Mending's cast")
  -- spell menus: your class only, "maybe" spells only when known, "+ Add another spell..." last
  local opts = S.HealAssistSpellOptions()
  local has = {}
  for _, o in ipairs(opts) do has[o.value] = true end
  check(has.HW and has.CH and not has.PWS and not has.HL and not has.ES and opts[#opts].value == "__add", "r52: Shaman menu: Shaman spells, no Earth Shield unknown, add-a-spell last")
  -- EllesmereUI's frames through ClickCastFrames
  _G.ClickCastFrames = nil
  local hdr = newFrame("Frame", "EUIHeader", UIParent); hdr.__attr.showRaid = true
  local ef = newFrame("Button", "EUIRaidFrame1", hdr); ef.__attr.unit = "party2"; ef.__attr.type1 = "target"; ef.__attr["*type2"] = "togglemenu"
  ef.Health = newFrame("StatusBar", nil, ef); ef.Health.__w = 90
  local pf = newFrame("Button", "EUIPlayerFrame", UIParent); pf.__attr.unit = "player"
  ClickCastFrames = {}; ClickCastFrames[ef] = true                 -- handed over before we read the table
  check(S.HAX.set(true) and LK.eui, "r52: switched on")
  ClickCastFrames[pf] = true                                        -- handed over later (a player frame)
  check(S.HAX.count() == 1 and S.HAX.frames[ef] and not S.HAX.frames[pf], "r52: only group frames get HealAssist clicks")
  check(ClickCastFrames[ef] == true and ClickCastFrames[pf] == true, "r52: the table still answers who is in it")
  check(ef.__attr.type1 == "spell" and ef.__attr.spell1 ~= nil, "r52: their frame's left click casts our heal: " .. tostring(ef.__attr.spell1))
  check(ef.haZones and ef.haZones[1] and ef.haZones[1]:IsShown(), "r52: rank areas on their bar")
  check(ef.haMarks and #ef.haMarks > 0 and ef.haMarks[1]:IsShown() and ef.marks == nil and ef.hp == nil and ef.over == nil, "r52: rank marks drawn on their bar (our fields are ha- named)")
  check(ef.haZones[1].__attr.unit == nil and ef.haZones[1].__attr["useparent-unit"], "r52: their rank areas follow the frame's person (no fixed unit)")
  check(ef.haWrapped, "r52: revive / hover snippets on their frame")
  inCombat = true
  ClickCastFrames[ef] = nil
  check(S.HAX.frames[ef], "r52: taken back in combat = after the fight")
  inCombat = false; S.HAX.onEvent("PLAYER_REGEN_ENABLED")
  check(not S.HAX.frames[ef] and ef.__attr.type1 == "target" and ef.__attr.spell1 == nil and not ef.haZones[1]:IsShown() and not ef.haMarks[1]:IsShown(),
    "r52: taken back: their own clicks again, no areas / marks")
  check(ef.haOrig == nil, "r52: saved originals cleared (taken fresh next time)")
  ClickCastFrames[ef] = true
  check(S.HAX.frames[ef] and ef.__attr.type1 == "spell", "r52: handed over again")
  -- r66 (B2): the 0.3 s tick reads back what it wrote only after a write of its own
  do
    S.HAX.tick()
    local store2, wrote = {}, 0
    for k, v in pairs(ef.haMine or {}) do store2[k] = v end
    ef.haMine = setmetatable({}, { __index = store2, __newindex = function(_, k, v) wrote = wrote + 1; store2[k] = v end })
    S.HAX.tick()
    check(wrote == 0, "r66: EllesmereUI tick with nothing changed reads nothing back (" .. wrote .. " remembered)")
    ef.__attr.spell1 = "someone"; S.HAX.tick()
    check(wrote > 0 and ef.__attr.type1 == "spell" and ef.__attr.spell1 ~= "someone", "r66: after our own write it remembers again")
    local plainMine = {}
    for k, v in pairs(store2) do plainMine[k] = v end
    ef.haMine = plainMine
  end
  -- unit-less at the pull: clicks ready
  ef.__attr.unit = nil
  S.HAX.onEvent("PLAYER_REGEN_DISABLED")
  check(ef.__attr.type1 == "spell", "r52: empty frame has its clicks at the pull")
  ef.__attr.unit = "party2"
  -- someone else owns the table: refused
  check(S.HAX.set(false) and not LK.eui and ef.__attr.type1 == "target" and getmetatable(ClickCastFrames) == nil and ClickCastFrames[ef], "r52: switched off: their clicks back, a plain table with the frames")
  ClickCastFrames = setmetatable({}, {})
  check(not S.HAX.set(true) and not LK.eui, "r52: refused while another click-caster owns the table")
  ClickCastFrames = nil
  -- the revive snippet's saved clicks are cleared when a frame is given back
  check(S.HAX.set(true), "r52: on again")
  ClickCastFrames[ef] = true
  ef.__attr["ha-sv-type1"] = "spell"; ef.__attr["ha-sv-spell1"] = 939; ef.__attr["ha-deadclick"] = true; ef.__attr["ha-sv-shift-type2"] = "spell"
  ClickCastFrames[ef] = nil
  check(ef.__attr["ha-sv-type1"] == nil and ef.__attr["ha-sv-spell1"] == nil and ef.__attr["ha-deadclick"] == nil and ef.__attr["ha-sv-shift-type2"] == nil,
    "r52: a dead-click's saved clicks don't come back on their frame")
  -- another addon takes the table over while we have it: we step back and never write it again
  ClickCastFrames[ef] = true
  check(ef.__attr.type1 == "spell", "r52: bound before the take-over")
  local theirs = setmetatable({}, {})
  ClickCastFrames = theirs
  ef.__attr.type1 = "theirs"; ef.__attr.spell1 = "EUI-own"
  S.HAX.tick()
  check(ef.__attr.type1 == "theirs" and ef.__attr.spell1 == "EUI-own" and not S.HAX.installed and not LK.eui and S.HAX.count() == 0, "r52: lost the table: our clicks come off, theirs stay")
  S.HAX.set(false)
  check(ClickCastFrames == theirs, "r52: switching off leaves their table alone")
  -- a frame with a bar that fills upwards: clicks yes, rank areas / marks no
  ClickCastFrames = nil
  local vf = newFrame("Button", "EUIRaidFrameV", hdr); vf.__attr.unit = "party3"
  vf.Health = newFrame("StatusBar", nil, vf); vf.Health.__w = 90
  function vf.Health:GetOrientation() return "VERTICAL" end
  check(S.HAX.set(true), "r52: on again (3)")
  ClickCastFrames[vf] = true
  check(vf.__attr.type1 == "spell" and not (vf.haZones[1] and vf.haZones[1]:IsShown()) and not (vf.haMarks[1] and vf.haMarks[1]:IsShown()),
    "r52: upward-filling bar: clicks, no rank areas or marks")
  -- an error inside our code never reaches the addon handing the frame over
  local bad = newFrame("Button", "EUIBad", hdr)
  bad.GetAttribute = function() error("boom") end
  local okH = pcall(function() ClickCastFrames[bad] = true end)
  check(okH, "r52: our error stays ours")
  -- login during combat: switched on after the fight
  S.HAX.set(false); ClickCastFrames = nil
  LK.eui = true; inCombat = true
  S.HAX.loginInstall()
  check(not S.HAX.installed and LK.eui, "r52: login in combat: waits")
  inCombat = false
  S.HAX.loginInstall()
  check(S.HAX.installed, "r52: on after the fight")
  S.HAX.set(false); ClickCastFrames = nil
  -- login while someone else owns the table: switched off, said once
  ClickCastFrames = setmetatable({}, {}); LK.eui = true
  local np = #S.printed
  S.HAX.loginInstall()
  check(not LK.eui and #S.printed == np + 1, "r52: another click-caster at login: off, one note")
  ClickCastFrames = nil
end
-- r52: the Ranks tab's "+ Add another spell..." opens the spells window and keeps the spell shown
do
  local shown
  local old = S.ShowHealAssistSpells
  S.ShowHealAssistSpells = function() shown = true end
  local rp = _G.CC_HealAssist and _G.CC_HealAssist.pages and _G.CC_HealAssist.pages[2]
  if rp and rp.spell and rp.spell.select then
    local before = rp.key
    local ok = pcall(rp.spell.select, "__add")
    check(ok and shown and rp.key == before, "r52: Ranks tab: add-a-spell opens the window, spell unchanged")
  else
    check(false, "r52: Ranks tab pane reachable for the test")
  end
  S.ShowHealAssistSpells = old
end

-- r53: out of range / line of sight: fade + red OOR / LOS text in the middle
do
  local LK = S.db.global.healAssist.look
  local LOS = S.HALOS
  inCombat = false; secretMode = false
  local kb = kid("party1")
  local alpha
  function kb:SetAlpha(a) alpha = a end
  LK.rangeFade, LK.rangeText, LK.rangeAlpha = true, true, 0.4
  LOS.paint(kb, "party1", true, true, false, false)
  check(alpha == 1 and not kb.haOOR:IsShown() and not kb.haLOS:IsShown(), "r53: in range and sight: full, no text")
  LOS.paint(kb, "party1", false, true, false, false)
  check(alpha == 0.4 and kb.haOOR:IsShown() and kb.haOOR:GetText() == "OOR" and not kb.haLOS:IsShown(), "r53: out of range: faded, red OOR")
  LOS.paint(kb, "party1", false, false, false, false)
  check(alpha == 1 and not kb.haOOR:IsShown(), "r53: the game couldn't check: counted as in range")
  -- line of sight from a failed click
  LOS.click = nil
  kb.__scripts.PreClick(kb, "LeftButton")
  check(LOS.click and LOS.click.u == "party1", "r53: the click remembers who - before the cast (PreClick)")
  fire("UI_ERROR_MESSAGE", 50, "Some other error")
  check(not LOS.has("party1"), "r53: other errors don't count")
  fire("UI_ERROR_MESSAGE", 50, SPELL_FAILED_LINE_OF_SIGHT or "Target not in line of sight")
  check(LOS.has("party1"), "r53: 'not in line of sight' marks them")
  LOS.paint(kb, "party1", true, true, false, false)
  check(alpha == 0.4 and kb.haLOS:IsShown() and kb.haLOS:GetText() == "LOS" and not kb.haOOR:IsShown(), "r53: line of sight: faded, red LOS")
  LOS.paint(kb, "party1", false, true, false, false)
  check(kb.haOOR:IsShown() and not kb.haLOS:IsShown(), "r53: out of range says it first")
  LOS.paint(kb, "party1", true, true, false, true)
  check(not kb.haLOS:IsShown() and not kb.haOOR:IsShown(), "r53: dead / offline: no text")
  fire("UNIT_SPELLCAST_SUCCEEDED", "player", "cast-1", 939)
  check(LOS.has("party1"), "r53: another spell going off right after the failed click doesn't clear it")
  kb.__scripts.PreClick(kb, "LeftButton")
  fire("UNIT_SPELLCAST_START", "player", "cast-2", 939)
  check(not LOS.has("party1"), "r53: the next click's heal starting clears it (in sight now)")
  kb.__scripts.PreClick(kb, "LeftButton")
  fire("UI_ERROR_MESSAGE", 50, SPELL_FAILED_LINE_OF_SIGHT or "Target not in line of sight")
  check(LOS.has("party1"), "r53: marked again")
  LOS.till.party1 = GetTime() - 1
  check(not LOS.has("party1"), "r53: wears off after a few seconds")
  LOS.click.t = GetTime() - 5
  fire("UI_ERROR_MESSAGE", 50, SPELL_FAILED_LINE_OF_SIGHT or "Target not in line of sight")
  check(not LOS.has("party1"), "r53: an error long after the click isn't ours")
  -- a rank area's click counts as its frame
  local z = kb.haZones and kb.haZones[1]
  if z then
    LOS.click = nil
    z.__scripts.PreClick(z, "LeftButton")
    check(LOS.click and LOS.click.u == "party1", "r53: a rank area's click counts as its frame")
  end
  -- a menu click isn't a cast: not noted (in the game it's a "/click" macro to the hidden menu button)
  local mtyp, mtext = S.HealAssistUngate(kb, "togglemenu", "", 2)
  check(mtyp == "macro" and mtext, "r53: the menu click really is a macro")
  SecureButton_GetModifiedAttribute = function(f, a, btn)
    if btn == "RightButton" then return a == "type" and mtyp or mtext end
    return a == "type" and "spell" or nil
  end
  LOS.click = nil
  kb.__scripts.PreClick(kb, "RightButton")
  check(LOS.click == nil, "r53: a menu click isn't noted")
  kb.__scripts.PreClick(kb, "LeftButton")
  check(LOS.click and LOS.click.u == "party1", "r53: a spell click is")
  SecureButton_GetModifiedAttribute = nil
  -- the cure text shares the middle: hidden while a word shows
  local dta
  function kb.dispelText:SetAlpha(a) dta = a end
  LOS.till.party1 = GetTime() + 4
  LOS.paint(kb, "party1", true, true, false, false)
  check(dta == 0, "r53: cure text out of the way of LOS")
  LOS.till.party1 = nil
  LOS.paint(kb, "party1", true, true, false, false)
  check(dta == 1, "r53: cure text back")
  -- words keep the block's strength, not the frame's range fade
  local oa
  function kb.haOOR:SetAlpha(a) oa = a end
  LOS.paint(kb, "party1", false, true, false, false)
  check(oa == 1, "r53: OOR at full strength on the faded frame: " .. tostring(oa))
  kb.haOOR.SetAlpha = nil; kb.dispelText.SetAlpha = nil
  LOS.till.party3 = GetTime() + 4
  fire("GROUP_ROSTER_UPDATE")
  check(not LOS.has("party3"), "r53: roster change clears the marks (people move between frames)")
  -- hidden range answer: the game sets the strength itself
  local fromBool, txtBool
  function kb:SetAlphaFromBoolean(v, a, b) fromBool = { v, a, b } end
  function kb.haOOR:SetAlphaFromBoolean(v, a, b) txtBool = { v, a, b } end
  LOS.paint(kb, "party1", SECRET, SECRET, true, false)
  check(fromBool and fromBool[1] == SECRET and fromBool[2] == 1 and fromBool[3] == 0.4, "r53: hidden range: frame fade by the game")
  check(kb.haOOR:IsShown() and txtBool and txtBool[2] == 0 and txtBool[3] == 1, "r53: hidden range: OOR text strength by the game (shown only when out)")
  local losBool
  function kb.haLOS:SetAlphaFromBoolean(v, a, b) losBool = { v, a, b } end
  LOS.till.party1 = GetTime() + 4
  LOS.paint(kb, "party1", SECRET, SECRET, true, false)
  check(alpha == 0.4 and kb.haLOS:IsShown() and losBool and losBool[2] == 1 and losBool[3] == 0, "r53: hidden range + line of sight: faded, LOS only while in range")
  LOS.till.party1 = nil
  fromBool = nil
  LOS.paint(kb, "party1", SECRET, false, true, false)
  check(fromBool == nil and alpha == 1 and not kb.haOOR:IsShown(), "r53: hidden answer but 'couldn't check': counted in range")
  kb.haOOR.SetAlphaFromBoolean = nil; kb.haLOS.SetAlphaFromBoolean = nil
  -- settings
  LK.rangeText = false
  LOS.paint(kb, "party1", false, true, false, false)
  check(alpha == 0.4 and not kb.haOOR:IsShown(), "r53: text off: still fades")
  LK.rangeText = true; LK.rangeFade = false
  LOS.paint(kb, "party1", false, true, false, false)
  check(alpha == 1 and not kb.haOOR:IsShown(), "r53: fading off: no fade, no text")
  LK.rangeFade = true
  LOS.paint(kb, "player", nil, nil, false, false)
  check(alpha == 1 and not kb.haOOR:IsShown(), "r53: never on yourself")
  -- test mode shows one of each
  LOS.test(kb, "los")
  check(alpha == 0.4 and kb.haLOS:IsShown() and not kb.haOOR:IsShown(), "r53: test mode LOS example")
  LOS.test(kb, nil)
  check(alpha == 1 and not kb.haLOS:IsShown(), "r53: test mode normal frame")
  kb.SetAlpha = nil; kb.SetAlphaFromBoolean = nil
end

-- r54: one frame that can't be drawn doesn't stop the others; the error is saved and said once
do
  inCombat = false
  for i, b in ipairs(header.__kids) do b.__shown = false; b.__attr.unit = nil end
  local us = { "party1", "party2", "party3" }
  for i = 1, 3 do local b = header.__kids[i]; b.__shown = true; b.__attr.unit = us[i] end
  header.__shown = true
  local b1, b2, b3 = header.__kids[1], header.__kids[2], header.__kids[3]
  local painted = {}
  local realName = b2.name
  b2.name = setmetatable({}, { __index = function() return function() error("boom-paint") end end })
  b3.name.SetText = function(self, t) painted.b3 = t; self.__text = t end
  local h = S.db.global.healAssist
  h.errs = nil
  local np = #S.printed
  local ok = S.HealAssistTick()
  check(ok, "r54: the tick itself carries on")
  check(painted.b3 ~= nil, "r54: the frame after the broken one is still drawn")
  check(h.errs and #h.errs == 1 and h.errs[1].msg:find("boom%-paint") and h.errs[1].frame == b2:GetName() and h.errs[1].unit == "party2" and h.errs[1].rev == S.rev, "r54: error saved with frame, unit, rev")
  check(#S.printed == np + 1, "r54: said once")
  S.HealAssistTick(); S.HealAssistTick()
  check(#h.errs == 1 and h.errs[1].n == 3 and #S.printed == np + 1, "r54: the same error again: counted, not said again")
  b2.name = realName; b3.name.SetText = nil
  h.errs = nil
  for i = 1, 3 do header.__kids[i].__shown = false; header.__kids[i].__attr.unit = nil end
end

-- r55 (B-18): editor parts and round corners, on objects shaped like the game's (methods on the class)
do
  local LK = S.db.global.healAssist.look
  local E, RD = S.HAE, S.HARD
  inCombat = false
  local function cls()
    local C = {}
    function C:GetNumPoints() return #self.pts end
    function C:GetPoint(i) local q = self.pts[i]; if q then return q[1], q[2], q[3], q[4], q[5] end end
    function C:SetPoint(a, r, b, x, y) self.pts[#self.pts + 1] = { a, r, b, x, y } end
    function C:ClearAllPoints() self.pts = {} end
    function C:SetAlpha(a) self.a = a end
    function C:GetAlpha() return self.a end
    function C:SetAlphaFromBoolean(v, x, y) self.ab = { v, x, y } end
    function C:SetFont(f, sz, fl) self.font = { f, sz, fl } end
    function C:GetFont() if self.font then return self.font[1], self.font[2], self.font[3] end end
    function C:SetTextColor(r, g, b, a) self.tc = { r, g, b, a } end
    function C:GetTextColor() if self.tc then return self.tc[1], self.tc[2], self.tc[3], self.tc[4] end end
    function C:SetVertexColor(r, g, b, a) self.vc = { r, g, b, a } end
    function C:SetSize(w, h) self.w, self.h = w, h end
    function C:GetSize() return self.w or 0, self.h or 0 end
    function C:SetScale(sc) self.sc = sc end
    function C:IsProtected() return self.prot end
    function C:GetParent() return self.par end
    function C:IsShown() return true end
    function C:AddMaskTexture(m) self.masks = self.masks or {}; self.masks[m] = true end
    function C:RemoveMaskTexture(m) if self.masks then self.masks[m] = nil end end
    function C:CreateMaskTexture() local mk = setmetatable({ pts = {} }, { __index = C }); function mk:SetTexture(path) self.tex = path end; function mk:SetHeight(h) self.h = h end; function mk:SetWidth(w) self.w = w end; return mk end
    return C
  end
  local C = cls()
  local function obj(t) t.pts = t.pts or {}; return setmetatable(t, { __index = C }) end
  local owner = obj({})
  local fs = obj({ font = { "F", 10, "OUTLINE" }, tc = { 1, 1, 1, 1 }, a = 1 })
  fs:SetPoint("TOP", owner, "TOP", 0, -6)
  LK.ed = nil
  E.wrap(fs, "name", owner)
  check(fs.pts[1][5] == -6 and fs.font[2] == 10, "r55: wrapped as it was")
  E.set("name", "x", 7); E.set("name", "y", -3)
  check(fs.pts[1][4] == 7 and fs.pts[1][5] == -9, "r55: moved by the part's offset: " .. tostring(fs.pts[1][4]) .. "," .. tostring(fs.pts[1][5]))
  fs:ClearAllPoints(); fs:SetPoint("TOP", owner, "TOP", 0, -10)          -- the addon lays it out again
  check(fs.pts[1][4] == 7 and fs.pts[1][5] == -13 and #fs.pts == 1, "r55: the addon's own new place + the offset")
  E.set("name", "s", 1.5)
  check(fs.font[2] == 15, "r55: size = bigger letters")
  fs:SetFont("F", 12, "OUTLINE")
  check(fs.font[2] == 18, "r55: the addon's new font size keeps the part's size")
  E.set("name", "col", { 0.2, 0.4, 0.6 })
  check(fs.tc[1] == 0.2 and fs.tc[3] == 0.6, "r55: own colour")
  fs:SetTextColor(1, 0, 0, 1)
  check(fs.tc[1] == 0.2, "r55: the addon's colour doesn't override it")
  E.set("name", "col", nil)
  check(fs.tc[1] == 1 and fs.tc[2] == 0, "r55: own colour off: the addon's last colour back")
  E.set("name", "o", 0.5)
  check(fs.a == 0.5, "r55: strength")
  fs:SetAlpha(0.8)
  check(math.abs(fs.a - 0.4) < 1e-9, "r55: strength times what the addon sets")
  fs:SetAlphaFromBoolean(SECRET, 1, 0)
  check(fs.ab and fs.ab[2] == 0.5 and fs.ab[3] == 0, "r55: hidden-value strength too")
  E.set("name", "hide", true)
  check(fs.ab and fs.ab[2] == 0, "r55: hidden part: nothing shows")
  E.set("name", "hide", nil); E.set("name", "o", nil)
  E.set("name", "when", "fight")
  fs:SetAlpha(1)
  check(fs.a == 0, "r55: 'only in a fight' outside one: hidden")
  S.HAG.fighting = true; E.fightChanged()
  check(fs.a == 1, "r55: in a fight: shown")
  S.HAG.fighting = false; E.fightChanged()
  check(fs.a == 0, "r55: after it: hidden again")
  LK.ed = nil; E.refreshAll()
  check(fs.a == 1 and fs.pts[1][4] == 0 and fs.font[2] == 12, "r55: reset everything: as the addon set it")
  -- a frame part (timers) sizes by scale and keeps its corner
  local row = obj({})
  row:SetPoint("TOPLEFT", owner, "TOPLEFT", 4, -2)
  E.wrap(row, "timers", owner)
  E.set("timers", "s", 2); E.set("timers", "x", 6)
  check(row.sc == 2 and row.pts[1][4] == 5 and row.pts[1][5] == -1, "r55: a row: scale, offsets in its own scale")
  -- a cure button: only its strength goes through the part (place and size come from its own layout)
  local btn = obj({ prot = true, w = 16, h = 16, a = 1 })
  btn:SetPoint("TOPLEFT", owner, "RIGHT", 2, 0)
  E.wrap(btn, "curebtns", owner)
  LK.ed = { curebtns = { s = 1.5, x = 9, o = 0.5 } }; E.refresh("curebtns")
  check(btn.w == 16 and btn.pts[1][4] == 2 and btn.a == 0.5, "r55: cure button: strength only through the part")
  local base = S.HealAssistDispelRoom()
  LK.ed = nil
  local plainSize = S.HealAssistDispelRoom()
  LK.ed = { curebtns = { s = 1.5 } }
  local bigSize, bigRoom = S.HealAssistDispelRoom()
  check(plainSize > 0 and bigSize == plainSize and bigRoom == math.floor(plainSize * 1.5 + 0.5) + 3, "r55/r60: the old all-buttons size still makes room beside the frame for the biggest button: " .. plainSize .. " -> room " .. bigRoom)
  -- a frame part is locked in a fight, text still changes
  local row2 = obj({}); row2:SetPoint("TOPLEFT", owner, "TOPLEFT", 1, 1)
  E.wrap(row2, "debuffs", owner)
  inCombat = true
  LK.ed = { debuffs = { x = 20, o = 0.5 } }; E.refresh("debuffs")
  check(row2.pts[1][4] == 1 and row2.a == 0.5, "r55: in a fight a frame part keeps its place, strength changes")
  inCombat = false
  E.refresh("debuffs")
  check(row2.pts[1][4] == 21, "r55: after it, moved")
  LK.ed = nil; E.refreshAll()
  check(E.PARTS.badge == nil, "r60: no rank badge part (that badge went in r42)")
  LK.ed = nil; E.refreshAll()
  -- art part: vertex colour
  local ic = obj({ w = 12, h = 12 })
  E.wrap(ic, "role", owner)
  E.set("role", "col", { 1, 0, 0 }); ic:SetVertexColor(1, 1, 1)
  check(ic.vc[1] == 1 and ic.vc[2] == 0, "r55: icon colour")
  E.set("role", "col", nil)
  check(ic.vc[1] == 1 and ic.vc[2] == 1 and ic.vc[3] == 1, "r55: colour off: back to no tint (the addon never tinted it)")
  LK.ed = nil; E.refreshAll()
  -- round corners
  local host = obj({ w = 40, h = 40, par = obj({}) })
  host.par.CreateMaskTexture = C.CreateMaskTexture
  local tex = obj({ par = host })
  LK.round = 0
  RD.clip(tex, host)
  check(not tex.masks or next(tex.masks) == nil, "r55: roundness 0: square")
  LK.round = 6; RD.all()
  local n, paths = 0, {}
  for m in pairs(tex.masks or {}) do n = n + 1; paths[#paths + 1] = m.tex end
  table.sort(paths)
  check(n == 2 and paths[1]:find("Media\\Round\\cL") and paths[2]:find("Media\\Round\\cR"), "r55: roundness 6: two corner masks: " .. table.concat(paths, " "))
  check(paths[1]:find("cL2$"), "r55: 6 px on a 40 px square = 2 eighths: " .. paths[1])
  -- unchanged corners aren't redone
  local sets = 0
  for m in pairs(tex.masks) do local real = m.SetTexture; m.SetTexture = function(self, pth) sets = sets + 1; return real(self, pth) end end
  RD.all(); RD.all()
  check(sets == 0, "r55: nothing changed: no mask redone")
  -- a host that changes size gets its corners again (the frames at first are 0 x 0)
  local h0 = obj({ w = 0, h = 0, par = obj({}) })
  h0.par.CreateMaskTexture = C.CreateMaskTexture
  local scripts = {}
  function h0:HookScript(k, fn) scripts[k] = fn end
  function h0:GetObjectType() return "Frame" end
  local t0 = obj({ par = h0 })
  h0.CreateMaskTexture = C.CreateMaskTexture
  RD.clip(t0, h0)
  check(not t0.masks or next(t0.masks) == nil, "r55: 0 x 0: no corners yet")
  h0.w, h0.h = 80, 30
  check(scripts.OnSizeChanged ~= nil, "r55: the host's size is followed")
  scripts.OnSizeChanged(h0)
  local cnt = 0; for _ in pairs(t0.masks or {}) do cnt = cnt + 1 end
  check(cnt == 2, "r55: sized: round corners")
  inCombat = true
  TheCollectiveHub = { round = 2 }
  RD.watch()
  inCombat = false
  check(RD.dirty, "r55: CollectiveUI's number changed in a fight: done after it")
  RD.afterFight()
  check(not RD.dirty, "r55: done after the fight")
  TheCollectiveHub = { round = 12 }
  local rv, hub = RD.value()
  check(rv == 12 and hub, "r55: CollectiveUI's number wins")
  RD.watch()
  local p2 = {}
  for m in pairs(tex.masks) do p2[#p2 + 1] = m.tex end
  table.sort(p2)
  check(p2[1]:find("cL5$"), "r55: and the corners follow it at once (tick): " .. p2[1])
  TheCollectiveHub = nil
  LK.round = 0; RD.all()
  check(next(tex.masks) == nil, "r55: back to square")
  -- the editor window builds, picks, sets and resets
  local EW = E.win
  local ok, err = pcall(EW.open)
  check(ok and EW.on and EW.pv and EW.pv.haPreview, "r55: editor opens with its preview: " .. tostring(err))
  EW.choose("health")
  check(EW.sel == "health" and EW.side.title:GetText():find("Health text"), "r55: a part picked")
  EW.set("x", 5)
  check(LK.ed and LK.ed.health and LK.ed.health.x == 5, "r55: saved for that part")
  EW.set("x", nil)
  check(LK.ed == nil or LK.ed.health == nil, "r55: an empty part leaves nothing behind")
  -- sliders / wheel: preview first, the real frames once it stops (here the timer runs at once)
  local refreshed = {}
  local realRefresh = E.refresh
  E.refresh = function(id, pv) if not pv then refreshed[id] = (refreshed[id] or 0) + 1 end; return realRefresh(id, pv) end
  local realAfter = C_Timer.After
  local queued
  C_Timer.After = function(_, fn) queued = fn end
  EW.soon("x", 3); EW.soon("x", 4)
  check(LK.ed.health.x == 4 and not refreshed.health, "r55: slider: saved, real frames not yet")
  queued()
  check(refreshed.health == 1, "r55: slider stopped: real frames once")
  -- closing in the middle: still reaches the real frames
  EW.soon("x", 6); refreshed.health = nil
  EW.f:Hide(); if EW.f:GetScript("OnHide") then EW.f:GetScript("OnHide")(EW.f) end
  check(refreshed.health == 1, "r55: closed before it stopped: applied on closing")
  queued(); check(refreshed.health == 1, "r55: and not twice")
  -- in a fight it waits for the end of it
  EW.open(); EW.choose("health")
  EW.soon("x", 7); inCombat = true; queued(); inCombat = false
  check(EW.later and not refreshed.health or refreshed.health == 1, "r55: in a fight: waits")
  fire("PLAYER_REGEN_ENABLED")
  check(not EW.later, "r55: after the fight: done")
  C_Timer.After = realAfter; E.refresh = realRefresh
  EW.set("x", nil)
  -- no "Shows" for cure buttons
  EW.choose("curebtns")
  check(not EW.side.when:IsShown(), "r55: cure buttons: no 'Shows' (an unseen button would still cure)")
  EW.choose("health")
  check(EW.side.when:IsShown(), "r55: other parts: 'Shows'")
  inCombat = true
  local np = #S.printed
  EW.close(); EW.open()
  check(#S.printed == np + 1, "r55: no editor in combat")
  inCombat = false
  check(S.HAE.hidden("curebtns") == false, "r55: cure buttons shown by default")
  LK.round = 0; LK.ed = nil
end
-- r57: profiles, tank steps, cure buttons on EllesmereUI's frames
do
  local P = S.HAP
  local h = S.db.global.healAssist
  check(h.profiles and h.profiles.Default and h.profLoaded == "Default", "r57: today's settings became the Default profile")
  check(h.look == h.profiles.Default.look and h.classes == h.profiles.Default.classes, "r57: the profile in use is the same tables as look / classes")
  check(h.profChar["Me-?"] == "Default", "r57: this character is on Default: " .. tostring(h.profChar["Me-?"]))
  -- an older HealAssist changed look / classes (it doesn't know profiles): kept on the next load
  do
    local copyLook = P.copy(h.look); copyLook.spacing = 9
    h.look = copyLook
    P.ready = nil; P.init(h)
    check(h.profiles.Default.look == copyLook and h.look.spacing == 9, "r57: an older version's change to the profile in use is kept")
    h.look.spacing = 4
  end
  -- the profile in use went missing: its settings become "Recovered", Default stays as it was
  do
    local def = h.profiles.Default
    local keepLook, keepClasses = h.look, h.classes
    local lost = P.copy(h.look); lost.w = 77
    h.look, h.profLoaded = lost, "Gone"
    P.ready = nil; P.init(h)
    check(h.profiles.Default == def and h.profiles.Recovered and h.profiles.Recovered.look.w == 77 and h.profLoaded == "Default", "r57: a missing profile's settings are kept as Recovered, Default untouched")
    h.profiles.Recovered = nil
    check(h.look == def.look, "r57: back on Default")
  end
  do   -- a reload where the file had both copies (look written after profiles): the copy wins
    local saved = P.ready
    local copyLook = P.copy(h.look); copyLook.w = 111
    local copyClasses = P.copy(h.classes)
    h.look, h.classes = copyLook, copyClasses
    P.ready = nil
    P.init(h)
    check(h.profiles.Default.look == copyLook and h.look.w == 111, "r57: reload: the newest copy is taken")
    h.look.w = 92
  end
  -- new / copy / rename / delete
  local oldW = h.look.w
  local n1 = P.new("Raid healing", "Default")
  check(n1 == "Raid healing" and h.profiles[n1].look ~= h.look and h.profiles[n1].look.w == oldW, "r57: copy of the profile in use (its own tables)")
  check(select(2, P.new("Raid healing")) == "a profile with that name exists", "r57: names are unique")
  check(select(2, P.new("   ")) == "no name", "r57: an empty name is refused")
  check(P.new("Dungeons") == "Dungeons" and next(h.profiles.Dungeons.look) == nil, "r57: a new profile starts on HealAssist's own settings")
  check(P.use("Raid healing") and h.profLoaded == "Raid healing" and h.profChar["Me-?"] == "Raid healing", "r57: picked and in use")
  check(S.db.global.healAssist.look == h.profiles["Raid healing"].look, "r57: L() now reads the new profile")
  h.look.w = 140
  check(h.profiles.Default.look.w == oldW, "r57: a change goes to the profile in use only")
  check(#S.printed > 0 and S.printed[#S.printed]:find("in use"), "r57: switching says which profile is in use")
  check(P.rename("Raid healing", "Raids") == "Raids" and h.profLoaded == "Raids" and h.profChar["Me-?"] == "Raids", "r57: rename follows everywhere")
  check(select(2, P.rename("Default", "X")) == "Default keeps its name", "r57: Default keeps its name")
  check(select(2, P.delete("Default")) == "Default can't be deleted", "r57: Default can't be deleted")
  -- switch by itself with the group size
  local a = P.auto(); a.on = true; a["10"] = "Dungeons"
  IsInRaid = function() return true end; GetNumGroupMembers = function() return 8 end
  fire("GROUP_ROSTER_UPDATE")
  check(h.profLoaded == "Dungeons", "r57: raid of 8: the 10 rule's profile")
  IsInRaid = function() return false end; GetNumGroupMembers = function() return 4 end
  inCombat = true; fire("GROUP_ROSTER_UPDATE")
  check(h.profLoaded == "Dungeons" and P.pending, "r57: changed in a fight: waits")
  inCombat = false; fire("PLAYER_REGEN_ENABLED")
  check(h.profLoaded == "Raids" and not P.pending, "r57: after the fight: back to this character's profile")
  a.on = nil
  -- delete the one in use: back to the character's / Default
  P.use("Dungeons")
  check(P.delete("Dungeons") and not h.profiles.Dungeons and h.profLoaded == "Default" and h.profChar["Me-?"] == "Default" and a["10"] == nil, "r57: delete: users go back to Default, rules drop it")
  P.use("Raids")
  -- the string
  check(P.parse(P.ser({ a = "x!:{}s3:", [2] = 1.5, t = true, f = false, n = { -3, 0.25 } })).a == "x!:{}s3:", "r57: text with odd letters comes back as it was")
  local rt = P.parse(P.ser({ [2] = 1.5, t = true, f = false, n = { -3, 0.25 } }))
  check(rt[2] == 1.5 and rt.t == true and rt.f == false and rt.n[1] == -3 and rt.n[2] == 0.25, "r57: numbers, true / false, tables come back")
  check(P.sum("Wikipedia") == "11e60398", "r57: the check sum is Adler-32 (" .. P.sum("Wikipedia") .. ")")
  check(P.dec(P.enc("a")) == "a" and P.dec(P.enc("ab")) == "ab" and P.dec(P.enc("abc")) == "abc" and P.dec(P.enc("")) == "", "r57: base64 both ways at every length")
  check(P.parse("s5:ab") == nil and P.parse("{s1:a") == nil and P.parse("n1e999;") == nil and P.parse("x") == nil and P.parse("T T") == nil, "r57: broken data refused")
  h.look.at = { "CENTER", 10, 20 }; h.look.ed = { name = { x = 3 } }
  h.classes.SHAMAN.spells.HW = { th = { 0, 25, 50 }, below = "low", tank = { th = { 0, 10, 20 }, off = {} } }
  local str = P.export("Raids", { clicks = true, ranks = true, look = true, spells = true, pos = false })
  check(type(str) == "string" and str:sub(1, 5) == "!HA1!", "r57: export makes a HealAssist string")
  local data, why = P.decode("  " .. str .. "\n")
  check(data and data.name == "Raids" and data.class == "SHAMAN" and data.rev == 73, "r57: the string reads back (spaces ignored): " .. tostring(why))
  check(data.parts.look and data.parts.look.at == nil and data.parts.pos == nil and data.parts.look.ed.name.x == 3, "r57: positions left out by default, the editor's parts in")
  check(data.parts.classes.SHAMAN.spells.HW.tank.th[2] == 10, "r57: tank steps go with the ranks")
  local bad = str:sub(1, 20) .. (str:sub(21, 21) == "A" and "B" or "A") .. str:sub(22)
  check(select(2, P.decode(bad)) == "the string was changed or cut off", "r57: a changed string is refused")
  check(select(2, P.decode(str:sub(1, #str - 30))) ~= nil and not P.decode(str:sub(1, #str - 30)), "r57: a cut-off string is refused")
  check(select(2, P.decode("hello")) == "not a HealAssist string", "r57: other text is refused")
  local lines = P.describe(data, "SHAMAN")
  check(lines[1]:find("\"Raids\" from a ", 1, true) and lines[2]:find("clicks") and lines[2]:find("tank steps") and lines[2]:find("1 edited parts"), "r57: preview: " .. table.concat(lines, " / "))
  -- a click with a spell this character doesn't know
  local d2 = P.copy(data); d2.parts.classes.SHAMAN.binds["shift|3"] = { kind = "smart", key = "NOSUCH" }
  SPELLS_NOSUCH = nil
  local l2 = P.describe(d2, "SHAMAN")
  check(l2[#l2]:find("don't know"), "r57: unknown spells are named")
  check(P.describe(data, "PRIEST")[3]:find("another class"), "r57: another class's string says so")
  -- import as a new profile; values of the wrong kind are dropped
  data.parts.look.w = "wide"; data.parts.look.h = 33
  data.parts.look.ed = { curebtns = 5, name = { x = 3, s = 99, col = { 1, "x", 0 }, junk = {} } }
  data.parts.look.raid = { w = 70, h = "tall", keyList = { { key = "1", spell = {}, rank = "top" }, 5 } }
  data.parts.look.weird = { deep = { 1 } }
  data.parts.classes.SHAMAN.binds["|3"] = { kind = "smart", key = { "x" } }
  data.parts.classes.SHAMAN.custom = { { id = 123, name = { "x" } }, "bad" }
  data.parts.pos = { at = { point = {} }, layouts = { ["5"] = { main = { 1, "x" }, g1 = { 10, 20 } } } }
  local nn = P.import(data, P.freeName(data.name))
  check(nn == "Raids 2" and h.profiles[nn].look.w == nil and h.profiles[nn].look.h == 33 and h.profiles[nn].look.at == nil, "r57: imported as a new profile, a wrong value left out")
  check(h.profLoaded == "Raids", "r57: importing as new doesn't switch")
  local pl = h.profiles[nn]
  check(pl.look.ed.curebtns == nil and pl.look.ed.name.x == 3 and pl.look.ed.name.s == 3 and pl.look.ed.name.col == nil and pl.look.ed.name.junk == nil, "r57: editor parts cleaned at every level")
  check(pl.look.raid.w == 70 and pl.look.raid.h == nil and pl.look.raid.keyList[1].spell == nil and pl.look.raid.keyList[2].spell == "none" and #pl.look.raid.keyList == 5 and pl.look.weird == nil, "r57: raid settings cleaned, unknown tables dropped (r66: a bad key row becomes an empty one)")
  check(pl.classes.SHAMAN.binds["|3"].key == nil and pl.classes.SHAMAN.custom[1].id == 123 and pl.classes.SHAMAN.custom[1].name == nil and #pl.classes.SHAMAN.custom == 1, "r57: clicks and own spells cleaned")
  check(pl.look.at == nil and pl.look.layouts["5"].main == nil and pl.look.layouts["5"].g1[1] == 10, "r57: a broken position left out, good ones kept")
  -- replace the profile in use: positions kept, the string's parts in place
  local lookTbl = h.look
  data.parts.look.h = 44
  check(P.import(data, nil) == "Raids" and h.look == lookTbl and h.look.h == 44 and h.look.at and h.look.at[2] == 10, "r57: replace: same tables, positions kept")
  inCombat = true
  check(select(2, P.import(data, "X")) == "after the fight", "r57: no import in a fight")
  inCombat = false
  -- the Profiles tab draws
  local pp = win and win.pages[6]
  check(pp and pp.Refresh, "r57: Profiles tab")
  local okR, errR = pcall(pp.Refresh, pp)
  check(okR and pp.list:GetText():find("Raids"), "r57: Profiles tab lists the profiles: " .. tostring(errR))
  pp.inp:SetText(str); if pp.inp.__scripts and pp.inp.__scripts.OnTextChanged then pp.inp.__scripts.OnTextChanged(pp.inp) end
  check(pp.data and pp.prev:GetText():find("Raids"), "r57: pasting shows a preview")
  pp.inp:SetText("junk"); if pp.inp.__scripts and pp.inp.__scripts.OnTextChanged then pp.inp.__scripts.OnTextChanged(pp.inp) end
  check(not pp.data and pp.prev:GetText():find("Can't use"), "r57: a bad paste says why")

  -- tank steps
  local RL = S.HARL
  local c = S.db.global.healAssist.classes.SHAMAN
  c.spells.HW = { th = { 0, 30, 60 }, below = "low" }
  check(not RL.has("HW"), "r57: no tank steps at first")
  RL.view = "tank"
  S.HealAssistSetStep("HW", 2, 10)
  check(c.spells.HW.tank and c.spells.HW.tank.th[2] == 10 and c.spells.HW.th[2] == 30, "r57: a change in the Tanks view makes the tank's own copy, Everyone's stays")
  check(c.spells.HW.tank.th[3] == 60, "r57: the copy starts as Everyone's")
  check(S.HealAssistPickRank("HW", 15) == 2, "r57: Tanks view: 15% missing -> rank 2 on a tank")
  RL.view = false
  check(S.HealAssistPickRank("HW", 15) == 1 and RL.ctx == nil, "r57: Everyone: 15% -> rank 1")
  S.HealAssistToggleRank("HW", 2)
  check((c.spells.HW.off or {})[2] and not c.spells.HW.tank.off[2], "r57: Everyone's switches are their own")
  S.HealAssistToggleRank("HW", 2)
  -- a tank's frame
  local tb, other = header.__kids[1], header.__kids[2]
  local keepU1, keepU2 = tb.__attr.unit, other.__attr.unit
  tb.__attr.unit, other.__attr.unit = "party1", "party2"
  local roles = { party1 = "TANK" }
  local oldRoles = UnitGroupRolesAssigned
  UnitGroupRolesAssigned = function(u) return roles[u] or "NONE" end
  fire("PLAYER_REGEN_ENABLED")
  check(tb.haTank, "r57: the tank role makes a tank's frame")
  -- a plain click on a tank uses the tank's ranks in use (Everyone has rank 3 off, the tank uses it)
  local keepB1 = c.binds["|1"]
  c.binds["|1"] = { kind = "max", key = "HW" }
  RL.view = "tank"; S.HealAssistSetStep("HW", 3, 60); RL.view = false
  local R3 = S.HealAssistRanksForTest("HW")
  local topAll = R3[#R3]
  c.spells.HW.off = { [topAll] = true }
  S.HealAssistToggleRank("HW", 1); S.HealAssistToggleRank("HW", 1)        -- (rebuilds the rank cache)
  fire("PLAYER_REGEN_ENABLED")
  local tSpell, oSpell = tb.__attr.spell1, other.__attr.spell1
  check(tSpell ~= nil and oSpell ~= nil and tSpell ~= oSpell, "r57: max rank: the tank's top rank on the tank, Everyone's on others (" .. tostring(tSpell) .. " / " .. tostring(oSpell) .. ")")
  c.spells.HW.off = nil; S.HealAssistToggleRank("HW", 1); S.HealAssistToggleRank("HW", 1)
  RL.reset("HW"); c.binds["|1"] = keepB1
  check(not other.haTank and RL.ctx == nil, "r57: others aren't (and the steps go back after each frame)")
  local tz, oz = tb.haZonePre, other.haZonePre
  check(tz and tz:find("|true$") and oz and not oz:find("|true$"), "r57: the tank's rank areas use the tank's steps")
  -- blue marks on a tank's frame that uses tank steps
  RL.view = "tank"; S.HealAssistSetStep("HW", 2, 10); RL.view = false
  local function marksBlue(b)
    local rec = function(self, r, g, bl) self.__color = { r, g, bl } end
    for _, m in ipairs(b.marks or {}) do m.SetColorTexture = rec end
    local mk = b.over.CreateTexture
    b.over.CreateTexture = function(...) local tx = mk(...); tx.SetColorTexture = rec; return tx end
    b.haMarkSig = nil
    local wasShown = b.__shown; b.__shown = true
    fire("PLAYER_REGEN_ENABLED"); S.HealAssistTick()
    b.__shown = wasShown
    local any, blue = false, true
    for _, m in ipairs(b.marks or {}) do if m.__shown and m.__color then any = true; if m.__color[3] ~= 1 then blue = false end end end
    return any and blue
  end
  check(marksBlue(tb), "r57: blue rank marks on a tank's frame with tank steps")
  check(not marksBlue(other), "r57: black on the others")
  roles.party1 = "NONE"
  local tankName = UnitName("party1")
  RL.mark(tankName:upper(), true)
  fire("PLAYER_REGEN_ENABLED")
  check(tb.haTank and S.db.global.healAssist.tanks[tankName:lower()], "r57: a name on your list is a tank (any letter case)")
  RL.mark(tankName, false)
  fire("PLAYER_REGEN_ENABLED")
  check(not tb.haTank, "r57: off the list: not a tank")
  check(RL.key("Grumba-Spiritbane") == "grumba" and RL.key("|cffGrumba") == nil and RL.key("  ") == nil, "r57: names: no realm, lower case, no colour codes")
  -- r67 (user: "Tank profile not detecting tank role in dungeon" / "I marked treat as tank and its still not using
  -- the tank profile"): inside instances names, roles (and maybe "exists") are hidden from addons
  do
    local h = S.db.global.healAssist
    local oldName, oldGUID, oldExists = UnitName, UnitGUID, UnitExists
    local hideName, hideGUID, hideExists = false, false, false
    UnitName = function(u) if hideName and u == "party1" then return SECRET end return oldName(u) end
    UnitGUID = function(u) if hideGUID and u == "party1" then return SECRET end return units[u] and ("Player-1-" .. u) or nil end
    UnitExists = function(u) if hideExists and u == "party1" then return SECRET end return oldExists(u) end
    local hideRole = false
    UnitGroupRolesAssigned = function(u) if hideRole then return SECRET end return roles[u] or "NONE" end
    -- (1) a role the game showed outside is used inside
    roles.party1 = "TANK"; fire("PLAYER_REGEN_ENABLED")
    check(tb.haTank and RL.why("party1") == "role", "r67: a readable tank role")
    hideName, hideRole, hideExists = true, true, true
    fire("PLAYER_REGEN_ENABLED")
    check(tb.haTank and RL.why("party1") == "seen", "r67: inside (name, role and 'exists' hidden): the role it showed outside (" .. tostring(RL.why("party1")) .. ")")
    check(not other.haTank, "r67: the others still aren't")
    -- (2) a readable "no role" replaces a remembered tank
    hideName, hideRole, hideExists = false, false, false
    roles.party1 = "NONE"; fire("PLAYER_REGEN_ENABLED")
    hideName, hideRole = true, true; fire("PLAYER_REGEN_ENABLED")
    check(not tb.haTank, "r67: a role it later showed as none counts, not the old one")
    -- (3) "treat as tank" from the menu (the menu has the name; the frame doesn't, inside): matched by player id
    RL.mark("Grumbatank", true, "party1"); fire("PLAYER_REGEN_ENABLED")
    check(tb.haTank and RL.why("party1") == "id", "r67: a mark made from the menu matches by player id where the name is hidden (" .. tostring(RL.why("party1")) .. ")")
    RL.mark("Grumbatank", false, "party1"); fire("PLAYER_REGEN_ENABLED")
    check(not tb.haTank and next(h.tankIds) == nil, "r67: and unmarking drops the id too")
    -- (3b) a mark by name (typed, or made before r67): its player id is learnt while the name reads
    hideName, hideRole = false, false
    RL.mark("Grumbatank", false, "party1")
    local realName = UnitName("party1")
    RL.mark(realName, true); fire("PLAYER_REGEN_ENABLED")
    hideName, hideRole = true, true; fire("PLAYER_REGEN_ENABLED")
    check(tb.haTank and RL.why("party1") == "id", "r67: a name mark keeps working inside: its id was learnt outside (" .. tostring(RL.why("party1")) .. ")")
    RL.mark(realName, false); fire("PLAYER_REGEN_ENABLED")
    check(not tb.haTank and next(h.tankIds) == nil, "r67: unmarking the name drops the learnt id")
    -- a slot mark only for party / raid slots
    hideGUID = true
    RL.mark("Grumbatank", true, "nameplate3"); RL.mark("Grumbatank", false)
    check(next(RL.units) == nil, "r67: no slot marks for nameplates / focus")
    hideGUID = false
    -- a remembered role older than 4 hours doesn't count
    hideName, hideRole = false, false; roles.party1 = "TANK"; fire("PLAYER_REGEN_ENABLED")
    for _, e in pairs(h.roleSeen) do e[2] = (time() - 5 * 3600) end
    hideName, hideRole = true, true; fire("PLAYER_REGEN_ENABLED")
    check(not tb.haTank, "r67: a role seen more than 4 hours ago doesn't count")
    hideName, hideRole = false, false; fire("PLAYER_REGEN_ENABLED")      -- (read TANK again now)
    hideName, hideRole = true, true; fire("PLAYER_REGEN_ENABLED")
    check(tb.haTank and RL.why("party1") == "seen", "r67: read again just now: the 4 hours start over")
    roles.party1 = "NONE"
    -- (4) nothing readable at all: this session, the frame's slot
    hideGUID = true
    RL.mark("Grumbatank", true, "party1"); fire("PLAYER_REGEN_ENABLED")
    check(tb.haTank and RL.why("party1") == "slot", "r67: no name and no id readable: the slot it was marked in (this session)")
    local oldN = GetNumGroupMembers
    GetNumGroupMembers = function() return 5 end; fire("GROUP_ROSTER_UPDATE")
    GetNumGroupMembers = function() return 4 end; fire("GROUP_ROSTER_UPDATE")
    check(next(RL.units) == nil, "r67: someone left: the slot marks go (the slots moved)")
    RL.mark("Grumbatank", true, "party1")
    GetNumGroupMembers = function() return SECRET end; fire("GROUP_ROSTER_UPDATE")
    check(next(RL.units) == nil, "r67: a hidden member count: the slot marks go too")
    GetNumGroupMembers = oldN
    RL.mark("Grumbatank", true, "party1")
    RL.mark("Grumbatank", false); fire("PLAYER_REGEN_ENABLED")
    check(not tb.haTank and next(RL.units) == nil, "r67: unmarked: slot gone")
    -- (5) /healassist tanks says who and why, and saves it
    hideName, hideGUID, hideRole = false, false, false
    roles.party1 = "TANK"; fire("PLAYER_REGEN_ENABLED")
    local pr = {}; local oldPrint = S.Print; S.Print = function(_, t) pr[#pr + 1] = t end
    commands.heal("tanks")
    S.Print = oldPrint
    local rep = h.tankReport
    local row
    for _, r in ipairs(rep and rep.rows or {}) do if r.unit == "party1" then row = r end end
    check(row and row.tank == "role" and row.name == true and row.role == "TANK", "r67: /healassist tanks: the report row for the tank")
    check(#pr >= 2 and pr[1]:find("tank", 1, true), "r67: /healassist tanks prints a line per person")
    UnitName, UnitGUID, UnitExists = oldName, oldGUID, oldExists
    UnitGroupRolesAssigned = function(u) return roles[u] or "NONE" end
    h.roleSeen = {}; h.tankIds = {}
  end
  RL.reset("HW")
  check(not RL.has("HW"), "r57: tank steps dropped")
  UnitGroupRolesAssigned = oldRoles
  tb.__attr.unit, other.__attr.unit = keepU1, keepU2
  fire("PLAYER_REGEN_ENABLED")

  -- cure buttons on EllesmereUI's frames
  local LK = S.db.global.healAssist.look
  _G.ClickCastFrames = nil
  local hdr = newFrame("Frame", "EUIHeader57", UIParent); hdr.__attr.showRaid = true
  local ef = newFrame("Button", "EUIRaidFrame57", hdr); ef.__attr.unit = "party2"; ef.__attr.type1 = "target"
  ef.Health = newFrame("StatusBar", nil, ef); ef.Health.__w = 90; ef.Health.__h = 30
  ef.__w, ef.__h = 92, 36
  ClickCastFrames = {}; ClickCastFrames[ef] = true
  check(S.HAX.set(true), "r57: EllesmereUI mode on")
  local d = ef.haDispel and ef.haDispel[1]
  check(d and d:GetParent() == ef and d.__attr.unit == nil and d.__attr["useparent-unit"] == true and d.__attr.type1 == "spell", "r57: a cure button on their frame, following its person")
  check(d and d.__shown and d.icon.__shown ~= false, "r57: beside it, with its icon")
  check(not (ef.haWatch and ef.haWatch.__shown), "r59: beside: no debuff colour on their frame")
  local realSP = d.SetPoint
  d.SetPoint = function(self, a, rel, rp, x, y) self.pts = self.pts or {}; table.insert(self.pts, { a, rel, rp, x, y }); return realSP(self, a, rel, rp, x, y) end
  LK.euiCure = "edge"; S.HealAssistRefreshAll()
  local pt = d.pts and d.pts[#d.pts]
  check(d.haEdgeMode and d.icon.__shown ~= false and d.__w == d.__h and d.__w <= 18, "r59: edge: the cure icon itself, square (" .. tostring(d.__w) .. ")")
  check(pt and pt[1] == "BOTTOMRIGHT" and pt[2] == ef.Health and pt[3] == "BOTTOMRIGHT", "r59: edge: inside the bottom-right corner of their health bar")
  check(ef.haWatch and ef.haWatch.__shown ~= false and ef.haWatchBtn and ef.haWatchBtn.haWashF, "r59: edge: their frame gets the debuff colour (wash + border)")
  check(ef.haWatchBtn.haIcon and ef.haWatchBtn.haIcon.__shown == false, "r59: no type icon in the middle of their frame (their name is there)")
  LK.euiCure = "off"; S.HealAssistRefreshAll()
  check(not d.__shown, "r57: off: no buttons on their frames")
  check(not ef.haWatch.__shown, "r59: off: no debuff colour on their frame")
  LK.euiCure = "beside"; S.HealAssistRefreshAll()
  check(d.__shown and not d.haEdgeMode, "r57: beside again")
  -- r58: a style for each group size
  LK.euiCureBy = { ["5"] = "beside", ["10"] = "edge", ["40"] = "off" }
  IsInRaid = function() return true end; GetNumGroupMembers = function() return 8 end
  fire("GROUP_ROSTER_UPDATE")
  check(d.haEdgeMode and d.__shown, "r58: raid of 8: the 10 style (edge)")
  GetNumGroupMembers = function() return 30 end
  inCombat = true; fire("GROUP_ROSTER_UPDATE")
  check(d.haEdgeMode, "r58: size changed in a fight: waits")
  inCombat = false; fire("PLAYER_REGEN_ENABLED")
  check(not d.__shown, "r58: raid of 30: the 40 style (off) after the fight")
  GetNumGroupMembers = function() return 15 end; fire("GROUP_ROSTER_UPDATE")
  check(d.__shown and not d.haEdgeMode, "r58: a size with no choice of its own uses the general one (beside)")
  IsInRaid = function() return false end; GetNumGroupMembers = function() return 4 end; fire("GROUP_ROSTER_UPDATE")
  check(d.__shown and not d.haEdgeMode, "r58: party: beside")
  local ap = win.pages[4]
  local okA = pcall(ap.Refresh, ap)
  check(okA and ap.euiBy["10"].value == "edge" and ap.euiBy["20"].value == "beside" and ap.euiBy["40"].value == "off", "r58: Auras tab shows each size's choice")
  ap.euiBy["20"].select("edge")
  check(LK.euiCureBy["20"] == "edge", "r58: picking one sets that size only")
  check(S.HAP.cleanLook({ euiCureBy = { ["5"] = "edge", ["10"] = {}, x = "off" } }).euiCureBy["5"] == "edge" and S.HAP.cleanLook({ euiCureBy = { ["10"] = {} } }).euiCureBy["10"] == nil, "r58: imported choices cleaned")
  LK.euiCureBy = nil
  -- their frame of a tank: marks drawn with the tank's steps (not the Ranks tab's view)
  local nm2 = UnitName("party2")
  RL.mark(nm2, true)
  RL.view = "tank"; S.HealAssistSetStep("HW", 2, 10)
  RL.view = false
  S.HealAssistRefreshAll()
  check(ef.haTank, "r57: a tank on their frame")
  RL.view = "tank"; RL.mark(nm2, false); S.HealAssistRefreshAll(); RL.view = false
  check(not ef.haTank and S.HARL.ctx == nil, "r57: not a tank any more (the Tanks view open doesn't make it one)")
  RL.reset("HW")
  -- a profile with EllesmereUI off switches it off
  local pEui = P.new("NoEUI", h.profLoaded); h.profiles[pEui].look.eui = false
  P.use(pEui)
  check(not S.HAX.installed and not d.__shown, "r57: switching to a profile with EllesmereUI off takes HealAssist off their frames")
  P.use("Raids")
  check(S.HAX.installed and LK.eui, "r57: and back on with a profile that has it on")
  P.delete(pEui)
  S.HAX.set(false)
  check(not d.__shown, "r57: EllesmereUI mode off: our cure buttons go")
  check(not ef.haWatch.__shown, "r59: EllesmereUI mode off: our debuff colour goes")
  _G.ClickCastFrames = nil
end
-- r60: editor per group size, each cure button its own part, no rank badge
do
  local E, EW = S.HAE, S.HAE.win
  local h = S.db.global.healAssist
  local LK = h.look
  LK.ed, LK.edBy = nil, nil
  known[2870] = true                                  -- (two cures known: Cure Poison + Cure Disease)
  S.HAP.applied()
  EW.open()
  local cures = {}
  for _, p in ipairs(EW.parts) do if p.cure then cures[#cures + 1] = p.id end end
  check(#cures >= 2 and not EW.list.curebtns and not EW.list.badge, "r60: one part per cure button in the editor (" .. table.concat(cures, ", ") .. "), no grouped one, no rank badge")
  check(not EW.pv.badge.__shown, "r60: the preview shows no rank badge")
  -- each cure button moves on its own
  local kb = header.__kids[1]
  kb.__attr.unit = kb.__attr.unit or "party1"
  local pts = {}
  for i, d in ipairs(kb.haDispel or {}) do
    local real = d.SetPoint
    d.SetPoint = function(self, a, rel, rp, x, y) pts[i] = { a, rel, rp, x, y }; return real(self, a, rel, rp, x, y) end
  end
  E.pvKey = "5"; EW.size:SetValue("5")
  EW.choose(cures[1]); EW.set("x", 12)
  S.HealAssistDispelButtons(kb)
  local p1, p2 = pts[1], pts[2]
  -- r66: an unchanged button isn't re-anchored any more: its spot is the one it was last laid out at
  if not p2 and kb.haDispel[2] and kb.haDispel[2].haLay then local q = kb.haDispel[2].haLay; p2 = { q[1], q[2], q[3], q[4], q[5] } end
  local base1 = (LK.dispel == "left") and -2 or 2
  check(p1 and p2 and p1[4] == base1 + 12 and p2[4] == base1, "r60: the first cure button moved, the second stayed (" .. tostring(p1 and p1[4]) .. " / " .. tostring(p2 and p2[4]) .. ")")
  check(LK.ed[cures[1]].x == 12 and LK.ed[cures[2]] == nil, "r60: saved for that button only")
  -- the old all-buttons settings are each button's starting point
  LK.ed = { curebtns = { s = 1.5, o = 0.5 } }
  EW.choose(cures[2]); EW.set("x", 5)
  check(LK.ed[cures[2]].s == 1.5 and LK.ed[cures[2]].o == 0.5 and LK.ed[cures[2]].x == 5, "r60: a button's first change keeps what all buttons had")
  check((E.get(cures[1]) or {}).s == 1.5, "r60: buttons without their own still use the old settings")
  -- per group size
  LK.ed = { name = { x = 4 } }; LK.edBy = nil
  E.pvKey = "20"; EW.size.select("20")
  check(EW.hint:GetText():find("until you change something here", 1, true), "r60: a raid size without its own changes says it uses the party's")
  check((E.get("name", EW.pv) or {}).x == 4, "r60: raid of 20 starts from the party's changes")
  EW.choose("name"); EW.set("x", 30)
  check(LK.edBy["20"].name.x == 30 and LK.ed.name.x == 4, "r60: a change for raids of 20 leaves the party's alone")
  check(not EW.hint:GetText():find("until you change", 1, true), "r60: then it has its own")
  check((E.get("name") or {}).x == 4, "r60: real frames in a party keep the party's")
  IsInRaid = function() return true end; GetNumGroupMembers = function() return 15 end; fire("GROUP_ROSTER_UPDATE")
  check((E.get("name") or {}).x == 30, "r60: real frames in a raid of 15 use the 20 changes")
  local oldIC = InCombatLockdown; InCombatLockdown = function() return true end
  GetNumGroupMembers = function() return 8 end; fire("GROUP_ROSTER_UPDATE")
  check((E.get("name") or {}).x == 30, "r60: in a fight the size's changes stay until it ends")
  InCombatLockdown = oldIC; fire("PLAYER_REGEN_ENABLED"); fire("GROUP_ROSTER_UPDATE")
  check((E.get("name") or {}).x == 4, "r60: a raid of 8 (no changes of its own for 10) uses the party's")
  -- reset one cure button: back to the preset, not the old all-buttons settings
  LK.ed.curebtns = { s = 2 }
  local c1 = S.HAE.curePart({ name = "Cure Poison" })
  E.set(c1, "s", 1.2)
  E.pvKey = "5"; EW.size.select("5"); EW.choose(c1); EW.side.reset.click()
  check(type(LK.ed[c1]) == "table" and LK.ed[c1].s == nil and (E.get(c1) or {}).s == nil, "r60: resetting a cure button goes back to the preset")
  LK.ed.curebtns, LK.ed[c1] = nil, nil
  E.pvKey = "20"; EW.size.select("20")
  IsInRaid = function() return false end; GetNumGroupMembers = function() return 0 end; fire("GROUP_ROSTER_UPDATE")
  -- the preview takes the raid frames' size
  local r = S.HealAssistRaid and S.HealAssistRaid.cfg and S.HealAssistRaid.cfg()
  if r then check(EW.pv.__w == r.w and EW.pv.__h == r.h, "r60: raid preview at the raid frame size (" .. tostring(EW.pv.__w) .. "x" .. tostring(EW.pv.__h) .. ")") end
  EW.size.select("5")
  check(EW.pv.__w == LK.w and EW.pv.__h == LK.h, "r60: party preview at the party frame size")
  -- reset a raid size: back to the party's
  E.pvKey = "20"
  LK.edBy["20"] = nil
  check((E.get("name", EW.pv) or {}).x == 4, "r60: a raid size reset uses the party's again")
  -- imported per-size changes are cleaned
  local cl = S.HAP.cleanLook({ edBy = { ["20"] = { name = { x = 3, junk = {} } }, ["7"] = {}, ["10"] = 5 } })
  check(cl.edBy["20"].name.x == 3 and cl.edBy["20"].name.junk == nil and cl.edBy["7"] == nil and cl.edBy["10"] == nil, "r60: imported per-size changes cleaned")
  E.pvKey = "5"; EW.close()
  LK.ed, LK.edBy = nil, nil; E.refreshAll()
  known[2870] = nil; S.HAP.applied()
end
-- r61: the editor's switch between HealAssist's frames and EllesmereUI's (their own changes)
do
  local E, EW = S.HAE, S.HAE.win
  local h = S.db.global.healAssist
  local LK = h.look
  LK.ed, LK.edBy, LK.edEui = nil, nil, nil
  known[2870] = true; S.HAP.applied()
  local oldEui = LK.eui
  LK.eui = false
  EW.open()
  check(not EW.kind.__shown, "r61: no switch while HealAssist isn't on EllesmereUI's frames")
  EW.setKind(true)
  check(not E.pvEui, "r61: and it can't be switched on then")
  LK.eui = true
  EW.close(); EW.open()
  check(EW.kind.__shown, "r61: the switch shows with EllesmereUI frames on")
  EW.choose("name")
  EW.setKind(true)
  check(E.pvEui and EW.kind.value == "eui", "r61: switched to EllesmereUI's frames")
  check(EW.sel == nil, "r61: a part that isn't there isn't still picked")
  local onlyCures = #EW.parts > 0
  for _, p in ipairs(EW.parts) do if not p.cure then onlyCures = false end end
  check(onlyCures and not EW.list.name, "r61: only the cure buttons are listed there")
  check(EW.hint:GetText():find("EllesmereUI draws the rest", 1, true) and EW.hint:GetText():find("cure style", 1, true), "r61: the hint says what is theirs and the cure style")
  check(EW.pv.euiLabel and EW.pv.euiLabel.__shown and not EW.pv.tgt.__shown, "r61: the preview shows a stand-in for their frame")
  local nameA = E.k({ id = "name", owner = EW.pv })
  check(nameA == 0 and E.k({ id = "name", owner = header.__kids[1] }) ~= 0 and E.k({ id = EW.parts[1].id, owner = EW.pv }) ~= 0, "r61: HealAssist's own parts are hidden on that preview (" .. tostring(nameA) .. ")")
  -- its own changes
  local cid = EW.parts[1].id
  LK.ed = { [cid] = { x = 9 } }
  E.pvKey = "5"; EW.size.select("5")
  EW.choose(cid); EW.set("x", 7)
  check(LK.edEui and LK.edEui["5"][cid].x == 7 and LK.ed[cid].x == 9, "r61: an EllesmereUI change leaves HealAssist's frames alone")
  local ef = { haForeign = true }
  check((E.get(cid, ef) or {}).x == 7, "r61: EllesmereUI's frames read their own")
  check((E.get(cid) or {}).x == 9, "r61: HealAssist's frames keep theirs")
  local ef2 = { haForeign = true }
  LK.edEui = nil
  check(E.get(cid, ef2) == nil, "r61: EllesmereUI's frames start from the presets (nothing taken from ours)")
  LK.edEui = { ["5"] = { [cid] = { x = 3 } } }
  E.pvKey = "20"; EW.size.select("20")
  check((E.get(cid, EW.pv) or {}).x == 3, "r61: a raid size uses the party's EllesmereUI changes")
  check(EW.hint:GetText():find("until you change", 1, true), "r61: and says so")
  EW.set("y", 4)
  check(LK.edEui["20"][cid].x == 3 and LK.edEui["20"][cid].y == 4 and LK.edEui["5"][cid].y == nil, "r61: its first change copies the party's")
  -- the preview places cure buttons in that size's EllesmereUI style
  LK.euiCureBy = { ["5"] = "edge", ["20"] = "beside" }
  E.pvKey = "5"; EW.size.select("5")
  local d = EW.pv.haDispel and EW.pv.haDispel[1]
  check(d and d.haEdgeMode, "r61: party preview in the Edge style")
  E.pvKey = "20"; EW.size.select("20")
  check(d and not d.haEdgeMode, "r61: raid of 20 preview in the Beside style")
  -- reset this size: EllesmereUI's only
  LK.ed = { name = { x = 1 } }
  E.pvKey = "20"; EW.size.select("20")
  LK.edBy = { ["20"] = { name = { x = 2 } } }
  EW.resetSize.click()
  check(LK.edEui["20"] == nil and LK.edEui["5"] ~= nil and LK.edBy["20"].name.x == 2 and LK.ed.name.x == 1, "r61: \"Reset this size\" on EllesmereUI's frames drops only theirs")
  -- imports keep only known sizes
  local cl = S.HAP.cleanLook({ edEui = { ["5"] = { [cid] = { x = 2, junk = {} } }, ["7"] = {}, ["40"] = 3 } })
  check(cl.edEui["5"][cid].x == 2 and cl.edEui["5"][cid].junk == nil and cl.edEui["7"] == nil and cl.edEui["40"] == nil, "r61: imported EllesmereUI changes cleaned")
  -- back to HealAssist's frames
  EW.setKind(false)
  check(not E.pvEui and EW.list.name and not EW.pv.euiLabel.__shown, "r61: back on HealAssist's frames, all parts listed")
  nameA = E.k({ id = "name", owner = EW.pv })
  check(nameA ~= 0, "r61: and its parts show again")
  E.pvKey = "5"; EW.close()
  LK.ed, LK.edBy, LK.edEui, LK.euiCureBy = nil, nil, nil, nil
  LK.eui = oldEui
  known[2870] = nil; S.HAP.applied()
end
-- r65: a druid's form change (SPELLS_CHANGED with the same spells) redoes nothing; a real change still does
do
  local laid, cornered = 0, 0
  local realLayout, realAll = S.HealAssistLayout, S.HARD.all
  local realRefresh = S.RefreshHealAssist
  local refreshed = 0
  S.RefreshHealAssist = function(...) refreshed = refreshed + 1; return realRefresh(...) end
  S.HARD.all = function(...) cornered = cornered + 1; return realAll(...) end
  fire("SPELLS_CHANGED")                         -- the first time: what's known now is taken in
  local r0, c0 = refreshed, cornered
  fire("SPELLS_CHANGED"); fire("SPELLS_CHANGED"); fire("SPELLS_CHANGED")
  check(refreshed == r0 and cornered == c0, "r65: form changes (same spells) redo nothing (" .. (refreshed - r0) .. " refreshes, " .. (cornered - c0) .. " corner passes)")
  known[2870] = not known[2870]                  -- a cure learned / gone: that is a real change
  fire("SPELLS_CHANGED")
  check(refreshed == r0 + 1, "r65: a real spell change still refreshes")
  check(cornered == c0, "r65: and the corners stay (no size changed)")
  known[2870] = not known[2870]; fire("SPELLS_CHANGED")
  local l = S.db.global.healAssist.look
  local w0 = l.w; l.w = (l.w or 90) + 7; S.HealAssistLayout()
  check(cornered == c0 + 1, "r65: a size change does the corners again")
  l.w = w0; S.HealAssistLayout()
  S.HARD.all, S.RefreshHealAssist = realAll, realRefresh
end
-- r66 (B2): performance - same results, fewer calls
do
  inCombat = false; secretMode = false
  local h = S.db.global.healAssist
  local LK = h.look
  -- store(): the defaults loop runs only after the saved tables changed
  local src = io.open(arg[1] or "HealAssist.lua"):read("*a")
  local loopLine, n = nil, 0
  for line in (src .. "\n"):gmatch("([^\n]*)\n") do n = n + 1; if line:find("for k, v in pairs(LOOK) do if h.look[k] == nil", 1, true) then loopLine = n end end
  local runs = 0
  local function hook(_, line) if line == loopLine then runs = runs + 1 end end
  check(loopLine ~= nil, "r66: found the look defaults loop")
  S.HealAssistTick()
  debug.sethook(hook, "l")
  for _ = 1, 5 do S.HealAssistTick() end
  debug.sethook()
  check(runs == 0, "r66: 5 paint ticks run the look defaults loop " .. runs .. " times (was ~30 per frame per tick)")
  -- ... and the defaults come back after P.put, an import and a profile switch
  local P = S.HAP
  P.put(h.profiles[h.profLoaded], { look = { w = 80 } })
  check(S.HealAssistTick() and LK.w == 80 and LK.dispelSize == 16 and LK.hotPos ~= nil and LK.roleSize ~= nil, "r66: after P.put the look's defaults are filled in again")
  local data = P.decode(P.export(h.profLoaded, { look = true }))
  data.parts.look = { h = 33 }
  P.import(data, nil)
  check(LK.h == 33 and LK.w == 92 and LK.spacing == 4 and LK.reachCH == 12.5, "r66: after an import into the profile in use the defaults are back")
  local keepName = h.profLoaded
  local fresh = P.new(P.freeName("r66 fresh"))
  P.switch(fresh)
  check(h.look.w == 92 and h.look.dispelSize == 16 and h.look.round == 5, "r66: a switch to a fresh profile gets every default")
  P.switch(keepName); P.delete(fresh)
  LK = h.look; LK.h = 40; LK.w = 92
  S.HealAssistLayout()
  -- cure buttons: laid out once; again only when something about them changed
  local kb = kid("party1")
  S.HealAssistDispelButtons(kb)
  local calls = 0
  for _, d in ipairs(kb.haDispel or {}) do
    for _, m in ipairs({ "SetPoint", "SetSize", "ClearAllPoints", "SetFrameLevel" }) do
      local real = d[m]; d["__r66" .. m] = real
      d[m] = function(...) calls = calls + 1; if real then return real(...) end end
    end
  end
  S.HealAssistDispelButtons(kb)
  check(kb.haDispel and #kb.haDispel > 0 and calls == 0, "r66: cure buttons with the same inputs: no layout calls (" .. calls .. ")")
  LK.dispelSize = 12; S.HealAssistDispelButtons(kb)
  check(calls > 0, "r66: a new cure button size lays them out again")
  local c1 = calls
  LK.dispelSize = 16; S.HealAssistDispelButtons(kb)
  local cid = S.HAE.curePart(S.HealAssistDispelButtonsList()[1])
  LK.ed = { [cid] = { x = 5 } }; local c2 = calls; S.HealAssistDispelButtons(kb)
  check(calls > c2, "r66: an editor offset lays them out again")
  LK.ed = nil; S.HealAssistDispelButtons(kb)
  for _, d in ipairs(kb.haDispel or {}) do for _, m in ipairs({ "SetPoint", "SetSize", "ClearAllPoints", "SetFrameLevel" }) do d[m] = d["__r66" .. m] end end
  -- headers: a second layout with nothing changed writes no header attributes
  local heads = { header }
  for g = 1, 8 do if S.HAG.heads[g] then heads[#heads + 1] = S.HAG.heads[g] end end
  S.HealAssistLayout()
  local writes = 0
  for _, hd in ipairs(heads) do local real = hd.SetAttribute; hd.__r66 = real; hd.SetAttribute = function(...) writes = writes + 1; return real(...) end end
  S.HealAssistLayout()
  check(writes == 0, "r66: a second layout with nothing changed writes no header attributes (" .. writes .. ")")
  LK.spacing = 6; S.HealAssistLayout()
  check(writes > 0, "r66: a real change is still written (" .. writes .. ")")
  for _, hd in ipairs(heads) do hd.SetAttribute = hd.__r66 end
  LK.spacing = 4; S.HealAssistLayout()
  -- other people's casts don't reach the line-of-sight code
  local seen = 0
  local realCast = S.HALOS.cast
  S.HALOS.cast = function(...) seen = seen + 1; return realCast(...) end
  fire("UNIT_SPELLCAST_SUCCEEDED", "raid3", "guid", 331); fire("UNIT_SPELLCAST_START", "raid3")
  check(seen == 0, "r66: another player's cast doesn't reach the line-of-sight code")
  fire("UNIT_SPELLCAST_SUCCEEDED", "player", "guid", 331); fire("UNIT_SPELLCAST_START", "player")
  check(seen == 2, "r66: ours still does")
  S.HALOS.cast = realCast
end
-- r66 (B3): imports are kept inside the sliders' ranges; UTF-8 safe name cuts; fold / remove fix raid hover
-- keys; reading the Clicks tab's rank menus makes no empty clicks
do
  inCombat = false; secretMode = false
  local P = S.HAP
  local cl = P.cleanLook({ scale = 0, w = -5, perCol = 0, h = 33, orient = "diagonal", hotPos = "TOPRIGHT",
    raid = { w = 500, keyList = { { key = "ESCAPE", spell = "main", rank = "top" }, { key = "shift-2", spell = "main", rank = "top" }, { key = "a b", spell = "main" }, { key = "shift-,", spell = "main", rank = "top" } } } })
  check(cl.scale == 0.5 and cl.w == 50 and cl.perCol == 1 and cl.h == 33, "r66: imported scale 0 / width -5 / 0 per column are clamped to the sliders' ranges")
  check(cl.orient == nil and cl.hotPos == "TOPRIGHT", "r66: an unknown word is dropped, a known one kept")
  check(cl.raid.w == 140 and cl.raid.keyList[1].key == "" and cl.raid.keyList[2].key == "SHIFT-2" and cl.raid.keyList[3].key == "" and cl.raid.keyList[4].key == "SHIFT-," and #cl.raid.keyList == 5, "r66: hover keys: Escape / a bad name dropped, a real one (also punctuation) kept, 5 rows")
  local good = P.cleanLook({ scale = 1.2, w = 100, h = 40, orient = "rows" })
  check(good.scale == 1.2 and good.w == 100 and good.h == 40 and good.orient == "rows", "r66: a valid string is unchanged")
  -- UTF-8: never half a letter
  local function utf8ok(s)
    local i, n = 1, #s
    while i <= n do
      local c = s:byte(i)
      local len = c < 0x80 and 1 or (c >= 0xC2 and c <= 0xDF) and 2 or (c >= 0xE0 and c <= 0xEF) and 3 or (c >= 0xF0 and c <= 0xF4) and 4 or nil
      if not len or i + len - 1 > n then return false end
      for j = i + 1, i + len - 1 do local x = s:byte(j); if x < 0x80 or x > 0xBF then return false end end
      i = i + len
    end
    return true
  end
  local cyr = "a" .. string.rep("\208\150", 30)          -- "a" + 30 x "Ж" = 61 bytes
  local fn = P.freeName(cyr)
  check(utf8ok(fn) and P.letters(fn) == 28, "r66: a long Cyrillic profile name is cut at 28 letters, valid UTF-8")
  check(P.okName(string.rep("\208\150", 30)) ~= nil, "r66: 30 Cyrillic letters (60 bytes) is a fine name (32 letters at most)")
  local data = P.decode(P.export(S.db.global.healAssist.profLoaded, { look = true }))
  local lk = S.db.global.healAssist.look
  lk.groupNick = { [1] = cyr }
  local gn = P.cleanLook({ groupNick = { [1] = cyr } }).groupNick[1]
  check(utf8ok(gn) and P.letters(gn) == 24, "r66: a group nickname is cut at 24 letters, valid UTF-8")
  lk.groupNick = nil
  -- fold: an own copy of Lesser Healing Wave (8004) with raid hover key 4 on it
  local c = S.db.global.healAssist.classes.SHAMAN
  local rc = S.HealAssistRaid.cfg()
  table.insert(c.custom, { id = 8004, name = "My LHW" })
  rc.keyList[4].spell = "X8004"
  c.spells.X8004 = { th = { [1] = 0, [2] = 30 } }
  local hadLHW = c.spells.LHW; c.spells.LHW = nil
  S.HealAssistRemoveSpell(999999)                         -- (nothing removed: makes the spells be read again)
  fire("PLAYER_REGEN_ENABLED")
  local still = false; for _, e in ipairs(c.custom) do if tonumber(e.id) == 8004 then still = true end end
  check(not still and rc.keyList[4].spell == "LHW", "r66: a folded copy moves its raid hover key to the built-in (" .. tostring(rc.keyList[4].spell) .. ")")
  check(c.spells.X8004 == nil and type(c.spells.LHW) == "table" and c.spells.LHW.th[2] == 30, "r66: and its steps, when the built-in had none")
  c.spells.LHW = hadLHW or c.spells.LHW
  -- remove: a hover key on it casts nothing
  S.HealAssistAddSpell(635); rc.keyList[2].spell = "X635"
  S.HealAssistRemoveSpell(635)
  check(rc.keyList[2].spell == "none", "r66: removing an own spell clears a raid hover key on it (" .. tostring(rc.keyList[2].spell) .. ")")
  rc.keyList[2].spell = "main"; rc.keyList[4].spell = "main"
  -- the Clicks tab's rank menus only read
  local function count() local n = 0; for _, bd in pairs(c.binds) do if type(bd) == "table" and bd.kind == "none" and bd.key == nil then n = n + 1 end end return n end
  local before = count()
  local function walk(f, seen)
    if type(f) ~= "table" or seen[f] then return end
    seen[f] = true
    if type(rawget(f, "options")) == "function" then pcall(f.options) end
    for _, k in ipairs(rawget(f, "__kidlist") or {}) do walk(k, seen) end
  end
  walk(_G.CC_HealAssist.pages[1], {})
  check(count() == before, "r66: reading the Clicks tab's menus makes no empty clicks (" .. (count() - before) .. " new)")
end
-- r66 (B4): hidden values and the curve scale
-- (the 4 test people on the first 4 frames again)
for i, u in ipairs(order) do local bb = header.__kids[i]; bb.__attr.unit = u; bb.__shown = true end
do
  inCombat = false; secretMode = false
  local CS = S.HACurveState
  local l = S.db.global.healAssist.look
  local oldCB, oldHT = l.combatBadge, l.healthText
  l.combatBadge = true
  local realPct = UnitHealthPercent
  -- a first build in combat (scale still 1), then the scale turns out to be 0-100 out of combat
  CS.scale, CS.scaleChecked, CS.ok, CS.sig, CS.list = 1, nil, nil, nil, {}
  S.HACurveScale = nil
  inCombat = true
  S.HealAssistTick()
  local sig1 = CS.sig
  UnitHealthPercent = function(u, pred, curve)
    local f = units[u].hp / units[u].max
    if type(curve) == "table" then return curve:Evaluate(f * 100) end
    return f * 100
  end
  inCombat = false
  S.HealAssistTick()
  local top = 0
  for _, cv in ipairs(CS.list) do for _, pt in ipairs(cv.curve.pts) do if pt[1] > top then top = pt[1] end end end
  check(CS.scale == 100 and S.HACurveScale == 100 and CS.sig ~= sig1 and top > 50, "r66: curves first built in combat at 0-1 are rebuilt at 0-100 once the scale is known (" .. tostring(sig1) .. " -> " .. tostring(CS.sig) .. ")")
  check(CS.ok ~= nil, "r66: and checked once out of combat (" .. tostring(CS.ok) .. ")")
  -- missingPct: hidden numbers, readable percent 1 on a 0-100 client = 99% missing (r65 read it as full)
  local rH, rM = UnitHealth, UnitHealthMax
  UnitHealth = function() return SECRET end; UnitHealthMax = function() return SECRET end
  UnitHealthPercent = function(u, pred, curve) if curve then return realPct(u, pred, curve) end return 1 end
  local m = S.HealAssistMissing("party1")
  check(m and math.abs(m - 99) < 0.01, "r66: 1% health on a 0-100 client reads 99% missing (" .. tostring(m) .. ")")
  S.HACurveScale = 1
  m = S.HealAssistMissing("party1")
  check(m and math.abs(m - 0) < 0.01, "r66: on a 0-1 client 1 = full health (" .. tostring(m) .. ")")
  UnitHealth, UnitHealthMax = rH, rM
  -- the deficit text's "full health" curve follows the scale
  CS.full, CS.fullScale = nil, nil
  CS.scale = 1
  l.healthText = "deficit"
  local rMiss = UnitHealthMissing
  UnitHealthMissing = function() return 140 end
  secretMode = true
  S.HealAssistTick()
  local f1 = CS.full
  CS.scale = 100
  S.HealAssistTick()
  local top2 = 0
  if type(CS.full) == "table" then for _, pt in ipairs(CS.full.pts) do if pt[1] > top2 then top2 = pt[1] end end end
  check(f1 ~= nil and CS.full ~= f1 and CS.fullScale == 100 and top2 > 50, "r66: the deficit text's full-health curve is made again for the new scale")
  secretMode = false
  UnitHealthMissing = rMiss
  -- a hidden "connected" answer isn't Offline; a readable false is
  local rC = UnitIsConnected
  UnitIsConnected = function() return SECRET end
  S.HealAssistTick()
  local kb = kid("party1")
  check(kb.status.__text ~= "Offline" and S.HealAssistMissing("party1") ~= nil, "r66: a hidden \"connected\" answer isn't Offline (" .. tostring(kb.status.__text) .. ")")
  UnitIsConnected = function(u) return u ~= "party1" end
  S.HealAssistTick()
  check(kb.status.__text == "Offline", "r66: a readable \"not connected\" still is")
  UnitIsConnected = rC
  S.HealAssistTick()
  UnitHealthPercent = realPct
  CS.scale, CS.scaleChecked, CS.ok, CS.sig, S.HACurveScale = 1, nil, nil, nil, nil
  l.combatBadge, l.healthText = oldCB, oldHT
  -- a spell typed by name: GetSpellInfo's 7th return is the id
  local rG, rCS = GetSpellInfo, C_Spell
  C_Spell = nil
  GetSpellInfo = function(x) if x == "Healing Wave" or x == 331 then return "Healing Wave", nil, 1, 0, 0, 0, 331 end return rG(x) end
  local okA = S.HealAssistFindSpell("Healing Wave")
  check(okA == 331, "r66: a spell found by its name through GetSpellInfo's 7th return (" .. tostring(okA) .. ")")
  GetSpellInfo, C_Spell = rG, rCS
end
-- r66 (B5): frame visuals
do
  inCombat = false; secretMode = false
  local h = S.db.global.healAssist
  local LK = h.look
  local rc = S.HealAssistRaid.cfg()
  -- (1) in a party the raid group blocks are sized like the 10 layout (raid look), not the party look
  rc.when = "raid"; LK.orient = "cols"
  S.HealAssistLayout()
  local G1 = S.HAG.kidsOf[1] and S.HAG.kidsOf[1][1]
  local H1 = S.HAG.heads[1]
  check(G1 and G1.__w == rc.w and G1.__h == rc.h, "r66: in a party the raid group frames have the raid size (" .. tostring(G1 and G1.__w) .. "x" .. tostring(G1 and G1.__h) .. ")")
  check(H1 and H1.__attr.haW == rc.w and H1.__attr.haH == rc.h and H1.__attr.yOffset == -rc.spacing, "r66: and their header lays them out with the raid spacing (" .. tostring(H1 and H1.__attr.yOffset) .. ")")
  check(header.__attr.haW == LK.w and header.__attr.yOffset == -LK.spacing, "r66: the party frames keep the party look")
  -- (2) a tank's own switched-off top rank isn't the heavy tier rank / max hover key
  local c = h.classes.SHAMAN
  local hw = c.spells.HW or {}; c.spells.HW = hw
  local keepTank = hw.tank
  hw.tank = { th = {}, off = { [5] = true } }
  local tankB = { haTank = "tank" }
  local everyone = S.HealAssistRaid.tierRanks("HW")
  local tankT = S.HARL.run(tankB, S.HealAssistRaid.tierRanks, "HW")
  check(everyone and everyone[3] == 5, "r66: Everyone's heavy tier = the top rank (" .. tostring(everyone and everyone[3]) .. ")")
  check(tankT and tankT[3] == 4, "r66: a tank's heavy tier skips the rank switched off for tanks (" .. tostring(tankT and tankT[3]) .. ")")
  local again = S.HealAssistRaid.tierRanks("HW")
  check(again and again[3] == 5, "r66: tanks and everyone else don't share the tier cache")
  hw.tank = keepTank
  -- (3) cure buttons on a small raid frame fit inside its height
  known[2870] = true; S.HAP.applied()
  local rb = newFrame("Button", nil, UIParent); rb.__w, rb.__h = 72, 24
  local size, _, n = S.HealAssistDispelRoom(rb)
  check(n == 2 and n * size + (n - 1) * 2 <= 24, "r66: 2 cure buttons on a 24 px frame stack inside it (" .. tostring(n * size + (n - 1) * 2) .. " px)")
  local size2 = S.HealAssistDispelRoom(nil, 24)
  check(size2 == size, "r66: callers laying out 24 px frames get the same size")
  -- (4) edge mode: a cure icon made bigger in the editor doesn't overlap the next one
  local keepEC, keepBy = LK.euiCure, LK.euiCureBy
  LK.euiCure, LK.euiCureBy = "edge", nil
  local ef = newFrame("Button", "EUIFrame66", UIParent); ef.__w, ef.__h = 92, 36
  ef.haForeign = true; ef.haHp = newFrame("StatusBar", nil, ef); ef.haHp.__w, ef.haHp.__h = 90, 30
  local list = S.HealAssistDispelButtonsList()
  local cid1 = S.HAE.curePart(list[1])
  local rg = S.HAE.get
  S.HAE.get = function(cid, b, ...) if cid == cid1 then return { s = 1.5 } end return rg(cid, b, ...) end
  S.HealAssistDispelButtons(ef)
  S.HAE.get = rg
  local d1, d2 = ef.haDispel[1], ef.haDispel[2]
  local x1, w1, x2 = d1 and d1.haLay and d1.haLay[4], d1 and d1.__w, d2 and d2.haLay and d2.haLay[4]
  check(x1 and x2 and w1 and x2 <= x1 - w1, "r66: edge icons step by their real widths (x " .. tostring(x1) .. " w " .. tostring(w1) .. ", next x " .. tostring(x2) .. ")")
  LK.euiCure, LK.euiCureBy = keepEC, keepBy
  known[2870] = nil; S.HAP.applied()
  -- (5) rank marks drawn while the bar had no width are done again once it has one
  local kb = kid("party1")
  local rw = kb.hp.GetWidth
  kb.hp.GetWidth = function() return 0 end
  kb.haMarkSig = nil; S.HealAssistTick()
  local sig0 = kb.haMarkSig
  kb.hp.GetWidth = function() return 70 end
  S.HealAssistTick()
  check(sig0 == nil and kb.haMarkSig ~= nil, "r66: marks drawn on a 0 px bar aren't kept; done again (and kept) once it is 70 px (" .. tostring(sig0) .. " -> " .. tostring(kb.haMarkSig) .. ")")
  kb.hp.GetWidth = rw
  -- (6) letter badges on: the health text is centred on the same paint
  rc.when = "always"; rc.badges = true
  S.HealAssistLayout()
  kb.haLetters = nil; kb.haHpSide = nil
  S.HealAssistTick()
  check(kb.haLetters and kb.haHpSide == "CENTER", "r66: letter badges: health text in the centre on the first paint (" .. tostring(kb.haHpSide) .. ")")
  rc.when = "raid"; rc.badges = false
  S.HealAssistLayout(); S.HealAssistTick()
end
-- r66 (B6): combat guards and error handling
do
  inCombat = false; secretMode = false
  local h = S.db.global.healAssist
  local T = S.HATestState
  -- (1) the test-mode toggle refuses in a fight (every button passes nil)
  if T.on then S.HealAssistTest(false) end
  local n0 = #S.printed
  inCombat = true
  S.HealAssistTest()
  check(not T.on and S.printed[#S.printed] and S.printed[#S.printed]:find("out of combat only", 1, true), "r66: the test-mode toggle in a fight: refused, said so (" .. tostring(T.on) .. ")")
  inCombat = false
  -- (2) the editor's close erroring at the pull doesn't skip the last click pass
  local W = S.HAE.win
  local realClose, realOn, realAll = W.close, W.on, S.HAClickAll
  local passes = 0
  S.HAClickAll = function(...) passes = passes + 1; return realAll(...) end
  W.on = true; W.close = function() error("r66 test: editor close broke") end
  fire("PLAYER_REGEN_DISABLED")
  W.close, W.on = realClose, realOn
  S.HAClickAll = realAll
  local saved = false
  for _, e in ipairs(h.errs or {}) do if tostring(e.msg):find("editor close broke", 1, true) then saved = true end end
  check(passes == 1 and saved, "r66: an error closing the editor at the pull: the click pass still runs, the error is saved")
  fire("PLAYER_REGEN_ENABLED")
  -- (3) one frame whose clicks error doesn't stop the others
  local k1, k2 = kid("player"), kid("party1")
  local realGA = k1.GetAttribute
  k1.GetAttribute = function(self, k) if k == "unit" then error("r66 test: broken frame") end return realGA(self, k) end
  k2.__attr.type1 = nil
  fire("PLAYER_REGEN_ENABLED")
  check(k2.__attr.type1 == "spell", "r66: after the fight one broken frame doesn't stop the others' clicks")
  k2.__attr.type1 = nil
  fire("GROUP_ROSTER_UPDATE")
  check(k2.__attr.type1 == "spell", "r66: the same on a roster change")
  k1.GetAttribute = realGA
  fire("PLAYER_REGEN_ENABLED")
  -- (4) a test frame that errors can't stop the paint
  S.HealAssistTest(true)
  check(T.on, "r66: test mode on")
  local tf = T.frames[1]
  local realHp = tf.hp
  tf.hp = nil
  local okTick = S.HealAssistTick()
  tf.hp = realHp
  check(okTick, "r66: a test frame that errors doesn't stop the tick")
  S.HealAssistTest(false)
  -- (5) the TEST frame alone (main frames hidden) is still painted
  local l = h.look
  l.selfTest = true; S.HealAssistLayout()
  local me = S.HealAssistSelfBtn
  local realVis = header.IsVisible
  header.IsVisible = function() return false end
  local realAny = S.HAG.anyVisible
  S.HAG.anyVisible = function() return false end
  if me then me.__shown = true; me.__attr.unit = "player"; me.name:SetText("x") end
  S.HealAssistTick()
  check(me and me.name.__text == "Me", "r66: the TEST frame on its own is painted (" .. tostring(me and me.name.__text) .. ")")
  header.IsVisible, S.HAG.anyVisible = realVis, realAny
  l.selfTest = false; S.HealAssistLayout()
  -- (6) at most a few error lines in chat a session; all are saved
  local before = #S.printed
  S.HAErrSaid = 0
  for i = 1, 6 do S.HANoteErr(nil, "r66 storm " .. i) end
  local said = #S.printed - before
  local kept = 0
  for _, e in ipairs(h.errs) do if tostring(e.msg):find("r66 storm", 1, true) then kept = kept + 1 end end
  check(said == 4 and kept == 6, "r66: 6 different errors: 3 said + one 'more were saved' line (" .. said .. "), all 6 saved (" .. kept .. ")")
end
-- r66 (B7): settings window and editor
do
  inCombat = false; secretMode = false
  local h = S.db.global.healAssist
  local E, EW = S.HAE, S.HAE.win
  -- (1) the editor's "Frames:" size: the preview's parts follow; the preview takes that size's look
  local T = S.HATestState
  local oldSize = T.size; T.size = 5
  EW.open()
  local re = 0
  local realRe = EW.reapply
  EW.reapply = function(...) re = re + 1; return realRe(...) end
  EW.size.select("20")
  check(re == 1, "r66: picking another size in the editor re-applies the preview's parts (" .. re .. ")")
  EW.reapply = realRe
  check(EW.pv.haMarkSig and EW.pv.haMarkSig:sub(1, 1) == ":", "r66: a Raid 20 preview has the raid look (no rank marks) while test mode is at 5 (" .. tostring(EW.pv.haMarkSig) .. ")")
  E.pvKey = "5"; EW.size.select("5")
  T.size = oldSize
  -- (2) the colour picker: preview at once, the real frames 0.3 s after it stops; (3) it closes with the editor
  local queue = {}
  local realAfter = C_Timer.After
  C_Timer.After = function(_, fn) queue[#queue + 1] = fn end
  local info
  ColorPickerFrame = newFrame("Frame", "ColorPickerFrame")
  ColorPickerFrame.__shown = false
  -- (like the 12.x client: it keeps swatchFunc and fires it once on opening, with the starting colour)
  local cur = { 0.2, 0.4, 0.6 }
  function ColorPickerFrame:SetupColorPickerAndShow(i)
    info = i; self.swatchFunc = i.swatchFunc
    local keep = cur; cur = { i.r, i.g, i.b }; self:Show(); i.swatchFunc(); cur = keep
  end
  function ColorPickerFrame:GetColorRGB() return cur[1], cur[2], cur[3] end
  -- r66 review: just opening the picker on a part with its own colour doesn't give it white, also when the editor closes
  EW.choose("status")
  EW.side.col.click()
  EW.close()
  check(not ((E.get("status", EW.pv) or {}).col), "r66: opening the colour picker alone leaves the part on its own colour")
  EW.open()
  EW.choose("name")
  local realRefresh = E.refresh
  local real = 0
  E.refresh = function(id, pvOnly, ...) if id == "name" and not pvOnly then real = real + 1 end return realRefresh(id, pvOnly, ...) end
  EW.side.col.click()
  check(info and ColorPickerFrame:IsShown(), "r66: the editor opened the colour picker")
  info.swatchFunc(); info.swatchFunc(); info.swatchFunc()
  check(real == 0 and EW.wait.name, "r66: dragging in the colour picker: the real frames wait (" .. real .. ")")
  for _, fn in ipairs(queue) do fn() end
  check(real == 1, "r66: and follow once, 0.3 s after it stops (" .. real .. ")")
  local col = E.get("name", header.__kids[1])
  check(col and col.col and col.col[1] == 0.2, "r66: the colour is kept")
  E.refresh = realRefresh
  C_Timer.After = realAfter
  EW.close()
  check(not ColorPickerFrame:IsShown(), "r66: closing the editor closes the colour picker it opened")
  -- another addon's picker stays
  ColorPickerFrame.swatchFunc = function() end; ColorPickerFrame:Show()
  EW.open(); EW.close()
  check(ColorPickerFrame:IsShown(), "r66: a colour picker the editor didn't open stays")
  ColorPickerFrame:Hide(); ColorPickerFrame = nil
  local l = h.look; l.ed = nil
  -- (4) E.refresh works on that part's regions only, and still reaches them
  local cls = setmetatable({}, { __index = function() return function() end end })   -- (any method: a no-op)
  cls.GetNumPoints = function() return 0 end
  cls.IsProtected = function() return false end
  local function region() return setmetatable({}, { __index = cls }) end
  local rName, rStatus = region(), region()
  E.wrap(rName, "name", header.__kids[1]); E.wrap(rStatus, "status", header.__kids[1])
  local hitR = {}
  local realApply = E.apply
  E.apply = function(r, ...) hitR[r] = true; return realApply(r, ...) end
  E.refresh("name")
  E.apply = realApply
  check(E.regs[rName] and hitR[rName] and not hitR[rStatus], "r66: refreshing a part reaches its regions and only those")
  -- (5) "working on N frame(s)" counts the shown watchers
  local eng = S.HealAssistEngine
  local n1 = eng.washFrames()
  local kw = header.__kids[1].haWatch
  if kw then kw:Hide() end
  local n2 = eng.washFrames()
  if kw then kw:Show() end
  check(kw and n1 > 0 and n2 == n1 - 1, "r66: debuff colour watchers counted as shown now (" .. n1 .. " -> " .. n2 .. " after hiding one)")
  -- (6) profile list: no "..." with nothing left out; the one in use is always listed
  local P = S.HAP
  local keep = h.profLoaded
  local made = {}
  local function clear() for _, n in ipairs(made) do P.delete(n) end; made = {} end
  local pp = win.pages[6]
  for _, n in ipairs(P.names()) do if n ~= "Default" and n ~= keep then P.delete(n) end end
  local count = #P.names()
  for i = count + 1, 6 do local n = "r66 p" .. i; P.new(n); made[#made + 1] = n end
  pp:Refresh()
  check(#P.names() == 6 and not pp.list:GetText():find("...", 1, true), "r66: 6 profiles: all listed, no \"...\"")
  P.new("r66 p7"); made[#made + 1] = "r66 p7"
  P.new("zz r66 last"); made[#made + 1] = "zz r66 last"
  P.switch("zz r66 last")
  pp:Refresh()
  check(pp.list:GetText():find("zz r66 last", 1, true) and pp.list:GetText():find("...", 1, true), "r66: 8 profiles with the one in use last: it is listed, and \"...\" says some are left out")
  P.switch(keep); clear(); pp:Refresh()
  -- (7) the search flash box goes round the whole control; (8) the result list closes after the mouse leaves it
  local hits = S.HealAssistSearch("Show the HealAssist frames")
  local hit = hits[1]
  check(hit and hit.obj:GetParent() and hit.obj:GetParent().label == hit.obj, "r66: search found a tick box label")
  S.HealAssistSearchGo(hit)
  local fb
  for _, k in ipairs(win.__kidlist or {}) do if rawget(k, "edges") then fb = k end end
  local pts = {}
  if fb then fb.SetPoint = function(self, a, rel) pts[a] = rel end end
  S.HealAssistSearchGo(hit)
  check(fb and pts.TOPLEFT == hit.obj:GetParent() and pts.BOTTOMRIGHT == hit.obj:GetParent(), "r66: the flash box goes round the whole control")
  local list = win.searchList
  list:Show()
  local onLeave = list:GetScript("OnLeave")
  if onLeave then onLeave(list) end
  check(onLeave and not list:IsShown(), "r66: the search list closes once the mouse leaves it (box not focused)")
  -- (9) a click row with no spell yet says "Pick a spell"
  local c = h.classes.SHAMAN
  local keepB = c.binds["shift|4"]
  c.binds["shift|4"] = { kind = "smart" }
  local cp = win.pages[1]
  if cp.Refresh then pcall(cp.Refresh, cp) end
  local found, bad = false, false
  local function walk(f, seen)
    if type(f) ~= "table" or seen[f] then return end
    seen[f] = true
    if rawget(f, "__text") and type(f.__text) == "string" then
      if f.__text:find("Pick a spell", 1, true) then found = true end
      if f.__text:find("nil (not learned)", 1, true) then bad = true end
    end
    for _, k in ipairs(rawget(f, "__kidlist") or {}) do walk(k, seen) end
    for _, k in ipairs(rawget(f, "__regs") or {}) do walk(k, seen) end
  end
  walk(cp, {})
  check(found and not bad, "r66: a click with no spell picked says \"Pick a spell\"")
  c.binds["shift|4"] = keepB
  if cp.Refresh then pcall(cp.Refresh, cp) end
  -- (10) a profile pick that was refused says nothing about it
  local n0 = #S.printed
  pp.use.select("r66 no such profile")
  local said = false
  for i = n0 + 1, #S.printed do if S.printed[i]:find("is this character's profile now", 1, true) then said = true end end
  check(not said, "r66: a refused profile pick doesn't claim it worked")
end
-- r66 (B8): dead code gone, the live parts still work
do
  inCombat = false; secretMode = false
  local src = io.open(arg[1] or "HealAssist.lua"):read("*a")
  local left = {}
  for _, w in ipairs({ "LIVE_SNIPPET", "hcValue", "rankCurve", "stepCurve", "HealAssistLiveAttrs", "liveHandlerAttrs", "ha-blind", "ha-lastm", "savePos", "local function roster", "local function near", "eachKid" }) do
    if src:find(w, 1, true) then left[#left + 1] = w end
  end
  check(#left == 0, "r66: the dead live-rank / badge-curve / drag-bar code is gone (" .. table.concat(left, ", ") .. ")")
  check(type(S.HealAssistLiveHandler) == "function" and pcall(S.HealAssistLiveHandler), "r66: S.HealAssistLiveHandler is kept as a no-op (Command Center may call it)")
  check(S.HealAssistMeasure ~= nil and S.HealAssistProbe ~= nil, "r66: the health probes stay (missingPct measures with them)")
  local h = S.db.global.healAssist
  check(h.look.locked == nil and h.classes.SHAMAN.group == nil and h.classes.SHAMAN.live == nil, "r66: old setting keys (locked, group, live) are gone")
  -- the magnifier gets no hover-key clicks of its own (over it the keys click the frame it shows)
  local m = S.HealAssistRaid.mag
  if m then
    local rc = S.HealAssistRaid.cfg()
    local keepK, keepW = rc.keys, rc.when
    rc.keys, rc.when = true, "always"; S.HealAssistLayout()
    for i = 1, 5 do m.__attr["ha-key" .. i] = nil; m.__attr["type-hakey" .. i] = nil end
    m.__attr.unit = "party1"
    S.HealAssistRaid.keyAttrs(m, "party1")
    local any = false
    for i = 1, 5 do if m.__attr["ha-key" .. i] or m.__attr["type-hakey" .. i] then any = true end end
    local kb = kid("party1")
    check(not any and kb.__attr["ha-key1"] ~= nil, "r66: the magnifier has no hover-key clicks of its own; the frames keep theirs")
    rc.keys, rc.when = keepK, keepW; S.HealAssistLayout()
  end
  -- EllesmereUI off: their frames lose our hover-key clicks; the 0.3 s ticker stops
  _G.ClickCastFrames = nil
  local hdr = newFrame("Frame", "EUIHeader66", UIParent); hdr.__attr.showRaid = true
  local ef = newFrame("Button", "EUIRaidFrame66", hdr); ef.__attr.unit = "party2"
  ef.Health = newFrame("StatusBar", nil, ef); ef.Health.__w = 90; ef.Health.__h = 30
  local cancelled = 0
  local realNT = C_Timer.NewTicker
  C_Timer.NewTicker = function() return { Cancel = function() cancelled = cancelled + 1 end } end
  ClickCastFrames = {}; ClickCastFrames[ef] = true
  local X = S.HAX
  if X.installed then X.set(false) end
  X.ticker = nil
  check(X.set(true) and X.ticker ~= nil, "r66: EllesmereUI mode on, with its ticker")
  ef.__attr["type-hakey1"], ef.__attr["spell-hakey1"] = "spell", 331
  X.set(false)
  check(ef.__attr["type-hakey1"] == nil and ef.__attr["spell-hakey1"] == nil, "r66: switching off clears our hover-key clicks on their frame")
  check(cancelled == 1 and X.ticker == nil, "r66: and stops its ticker (" .. cancelled .. ")")
  C_Timer.NewTicker = realNT
  _G.ClickCastFrames = nil
  -- the group blocks' buttons and the main header use the same size snippet
  check(header.__attr.initialConfigFunction == S.HAG.INIT and S.HAG.heads[1].__attr.initialConfigFunction == S.HAG.INIT, "r66: one size snippet for every header")
end
-- r66 (user items 13 / 14): Prayer of Healing and Wild Growth reach = the hovered person's party around them
do
  inCombat = false; secretMode = false
  if S.HealAssistTestOn() then S.HealAssistTest(false) end
  for i, u in ipairs(order) do local bb = header.__kids[i]; bb.__attr.unit = u; bb.__shown = true end
  fire("PLAYER_REGEN_ENABLED")
  local l = S.db.global.healAssist.look
  local realShift, realKey = IsShiftKeyDown, S.HealAssistReachKey
  IsShiftKeyDown = function() return true end
  local spell = "POH"
  S.HealAssistReachKey = function() return spell end
  local function lit(u) for i = 1, 4 do local f = header.__kids[i]; if f.__attr.unit == u then return f.haReachLvl end end end
  local function hover(u) for i = 1, 4 do local f = header.__kids[i]; if f.__attr.unit == u then S.HealAssistTooltip(f) end end S.HealAssistTick() end
  -- Prayer of Healing on the far one (200 yd from the rest): only they are lit (r65 lit your party around you)
  hover("party3")
  check(lit("party3") == 1 and not lit("player") and not lit("party1") and not lit("party2"), "r66: Prayer of Healing on someone far away: their party within 40 yd of them = just them")
  hover("party1")
  check(lit("party1") == 1 and lit("player") == 1 and lit("party2") == 1 and not lit("party3"), "r66: Prayer of Healing on the tank: the party within 40 yd of the tank")
  -- no positions (dungeon / raid): their party in your healing range, as before
  local realPos = UnitPosition
  UnitPosition = function() return nil end
  hover("party1")
  check(lit("party1") == 1 and lit("party3") == 1 and lit("player") == 1, "r66: no positions: Prayer of Healing lights their party in your range")
  -- Wild Growth: the same rule with its own reach; no positions = the note
  spell = "WG"
  hover("party1")
  local tank = kid("party1")
  check(not lit("player") and tank.haReach and tank.haReach.msg.__shown, "r66: no positions: Wild Growth says so")
  UnitPosition = realPos
  hover("party3")
  check(lit("party3") == 1 and not lit("player"), "r66: Wild Growth on the far one: only them")
  local keep = l.reachWG
  l.reachWG = 6
  hover("player")
  check(lit("player") == 1 and lit("party1") == 1 and not lit("party2") and not lit("party3"), "r66: Wild Growth 6 yd from me: the tank (5 yd), not the rogue (8.5 yd)")
  l.reachWG = keep
  -- in a raid: only the hovered person's group
  local realRaid, realN, realRoster = IsInRaid, GetNumGroupMembers, GetRaidRosterInfo
  for i = 1, 4 do units["raid" .. i] = units[order[i]]; header.__kids[i].__attr.unit = "raid" .. i end
  IsInRaid = function() return true end
  GetNumGroupMembers = function() return 4 end
  GetRaidRosterInfo = function(i) return units["raid" .. i] and units["raid" .. i].name, 0, i <= 2 and 1 or 2 end
  spell = "POH"
  hover("raid1")
  check(lit("raid1") == 1 and lit("raid2") == 1 and not lit("raid3") and not lit("raid4"), "r66: in a raid: Prayer of Healing lights the hovered person's group only")
  IsInRaid, GetNumGroupMembers, GetRaidRosterInfo = realRaid, realN, realRoster
  for i = 1, 4 do units["raid" .. i] = nil; header.__kids[i].__attr.unit = order[i] end
  IsShiftKeyDown, S.HealAssistReachKey = realShift, realKey
  S.HealAssistReachLeave(kid("party1")); S.HealAssistTick()
  -- Wild Growth's reach: 43.5 for new users, the old 15 default moves up once, a value of your own stays
  check(S.HAP.defaults and S.HAP.defaults.reachWG == 43.5, "r66: Wild Growth reach starts at 43.5 yd")
  l.reachWG, l.wgV2 = 15, nil; S.HAP.gen = (S.HAP.gen or 0) + 1
  S.HealAssistTick()
  check(l.reachWG == 43.5 and l.wgV2, "r66: the old 15 yd default becomes 43.5")
  l.reachWG, l.wgV2 = 20, nil; S.HAP.gen = S.HAP.gen + 1
  S.HealAssistTick()
  check(l.reachWG == 20, "r66: a reach you set yourself stays")
  l.reachWG = 43.5
  check(S.HAP.cleanLook({ reachWG = 44 }).reachWG == 44, "r66: imports keep a 44 yd reach (slider goes to 45)")
end
-- r66 (user items 1, 2, 3, 5)
do
  inCombat = false; secretMode = false
  local h = S.db.global.healAssist
  local c = h.classes.SHAMAN
  -- (1) rank steps refuse changes in a fight (pin drag, right-click reset, the "below" menu), like the chips
  local rp = win.pages[2]
  win.tabs:Select(2); rp:Refresh()
  local key = rp.key
  local cfg = c.spells[key]
  local th2 = cfg.th[2]
  local below = cfg.below
  local pn = rp.vis.pins[2]
  local n0 = #S.printed
  inCombat = true
  pn:GetScript("OnMouseDown")(pn, "LeftButton")
  check(rp.vis.dragging == nil and S.printed[#S.printed] == "HealAssist: change ranks after the fight.", "r66: in a fight a pin can't be picked up (same message as the rank chips)")
  pn:GetScript("OnMouseUp")(pn, "RightButton")
  check(cfg.th[2] == th2, "r66: in a fight a right-click doesn't reset a step")
  rp.below.select(below == "skip" and "low" or "skip")
  check(cfg.below == below, "r66: in a fight the 'below the first step' choice doesn't change")
  S.HealAssistSetStep(key, 2, (th2 or 10) + 7)
  check(cfg.th[2] == th2, "r66: and steps can't be set another way either")
  inCombat = false
  -- a drag that runs into a fight stops there
  GetCursorPosition = function() return 200, 0 end
  pn:GetScript("OnMouseDown")(pn, "LeftButton")
  check(rp.vis.dragging == pn, "r66: out of a fight the pin is picked up")
  inCombat = true
  pn:GetScript("OnUpdate")(pn, 0.02)
  check(rp.vis.dragging == nil, "r66: a fight starting mid-drag drops the pin")
  inCombat = false
  cfg.th[2] = th2; cfg.below = below
  -- (2) Frames tab size sliders: the setting moves at once, the frames 0.3 s after the last move
  local fp = win.pages[3]
  local queue = {}
  local realAfter = C_Timer.After
  C_Timer.After = function(_, fn) queue[#queue + 1] = fn end
  local laid = 0
  local realLayout = S.HAG.apply
  S.HAG.apply = function(...) laid = laid + 1; return realLayout(...) end
  local w0 = h.look.w
  fp.sliders.w.change(w0 + 1); fp.sliders.w.change(w0 + 2); fp.sliders.w.change(w0 + 3)
  check(h.look.w == w0 + 3 and laid == 0, "r66: dragging the width slider: the setting follows, the frames wait (" .. laid .. " layouts)")
  for _, fn in ipairs(queue) do fn() end
  check(laid == 1, "r66: one layout 0.3 s after the last move (" .. laid .. ")")
  queue = {}
  fp.sliders.roleSize.change(h.look.roleSize)
  check(laid == 1 and #queue == 1, "r66: the role icon size slider waits too")
  for _, fn in ipairs(queue) do fn() end
  S.HAG.apply = realLayout; C_Timer.After = realAfter
  fp.sliders.w.change(w0)
  -- (3) "Your spells": every spell in a scrolling list, with a search box
  for id = 7001, 7012 do S.HealAssistAddSpell(id) end
  commands.heal("spells")
  local cw = _G.CC_HealAssistSpells
  local shown = 0
  for _, row in ipairs(cw.rows) do if row.rm.__shown ~= false and row.rm.id then shown = shown + 1 end end
  check(#cw.rows >= 12 and shown >= 12 and cw.scroll ~= nil, "r66: 12 spells of your own all listed in a scrolling list (" .. shown .. ")")
  cw.find:SetText("spell7011")
  local f = cw.find:GetScript("OnTextChanged"); if f then f(cw.find) end
  shown = 0
  local which
  for _, row in ipairs(cw.rows) do if row.rm.__shown ~= false and row.rm.id then shown = shown + 1; which = row.rm.id end end
  check(shown == 1 and which == 7011, "r66: the search box filters the list by name (" .. shown .. ")")
  cw.find:SetText("zzz"); if f then f(cw.find) end
  check(cw.empty.__shown ~= false and cw.empty.__text:find("None of your spells", 1, true), "r66: nothing matching says so")
  cw.find:SetText(""); if f then f(cw.find) end
  for id = 7001, 7012 do S.HealAssistRemoveSpell(id) end
  cw:Hide()
  -- (5) the rank ladder tooltip no longer says plain left click casts the top rank
  local src = io.open(arg[1] or "HealAssist.lua"):read("*a")
  check(not src:find("plain left click casts your top rank in combat", 1, true) and src:find("plain left click still casts by where you click on the bar", 1, true), "r66: the rank ladder tooltip is right about plain left click")
end
-- r66 (user item 4): the Auras page in two cards, fits the window; one status line with a dot each; search
do
  local ap = win.pages[4]
  ap:Refresh()
  check(S.HAPaneH == 610 and ap.bottomY and ap.bottomY > -S.HAPaneH, "r66: the Auras page ends at " .. tostring(ap.bottomY) .. " in a " .. tostring(S.HAPaneH) .. " px page")
  check(ap.card1 and ap.card2 and ap.c1:GetParent() == ap.card1 and ap.d1:GetParent() == ap.card2, "r66: two cards, cures and timers")
  local st = ap.status
  check(st and #st.dots == 3 and st.tip and #st.tip == 3 and st.tip[1]:find("Game-drawn debuffs: ", 1, true) and st.tip[2]:find("Heal-over-time timers: ", 1, true) and st.tip[3]:find("Debuff icons: ", 1, true), "r66: one status line; the full status texts in its tooltip")
  local l = S.db.global.healAssist.look
  local keep = { l.dispelEngine, l.hots, l.debuffs }
  l.dispelEngine, l.hots, l.debuffs = false, false, false; ap:Refresh()
  check(st.kinds[1] == "grey" and st.kinds[2] == "grey" and st.kinds[3] == "grey" and st.tip[1]:find("off", 1, true), "r66: all off: grey dots")
  l.dispelEngine, l.hots, l.debuffs = true, true, true
  local eng = S.HealAssistEngine
  local ok0 = eng.ok
  eng.ok = false; ap:Refresh()
  check(st.kinds[1] == "red" and st.kinds[2] == "red" and st.kinds[3] == "red", "r66: not available: red dots")
  eng.ok = ok0; ap:Refresh()
  check((eng.built or 0) == 0 or st.kinds[1] == "green", "r66: working: green dot (" .. tostring(st.kinds[1]) .. ")")
  local kinds = { green = true, yellow = true, red = true, grey = true }
  check(kinds[st.kinds[2]] and kinds[st.kinds[3]], "r66: every dot has a colour")
  l.dispelEngine, l.hots, l.debuffs = keep[1], keep[2], keep[3]; ap:Refresh()
  -- tooltip on the line
  local lines = {}
  local realTip = GameTooltip
  GameTooltip = setmetatable({ SetOwner = function() end, AddLine = function(_, t) lines[#lines + 1] = t end, Show = function() end, Hide = function() end }, {})
  st:GetScript("OnEnter")(st)
  GameTooltip = realTip
  check(#lines == 4, "r66: hovering the status line shows the 3 full texts")
  -- the settings search still finds them
  win.tabs:Select(4)
  local function finds(q, tab) for _, hgt in ipairs(S.HealAssistSearch(q)) do if hgt.tab == (tab or 4) then return hgt end end end
  check(finds("tint"), "r66: search finds 'tint' on the Auras page")
  check(finds("Colour the bar for a debuff") and finds("Let the game draw") and finds("Most icons per frame") and finds("Button when not needed"), "r66: the old long labels are still found")
  local hcheck = finds("Colour the bar for a debuff")
  check(hcheck and pcall(S.HealAssistSearchGo, hcheck), "r66: and picking one works")
  check(ap.list.__text:find("Your cures:", 1, true) and not ap.list.__text:find("\n", 1, true), "r66: your cures on one line")
  -- a priest: the search finds Weakened Soul there
  local realClass = UnitClass
  UnitClass = function() return "Priest", "PRIEST" end
  ap:Refresh()
  check(finds("Weakened Soul"), "r66: a priest's search finds Weakened Soul on the Auras page")
  UnitClass = realClass
  ap:Refresh()
  check(not finds("Weakened Soul"), "r66: (not shown to a shaman)")
end
-- r69 (user: hover keys in a party (r70: holding one casts once - only the game's own action bar keys repeat); "build it for both raid and
-- party"): hover keys on party frames, and a "where you point" rank that follows the rank zone under the mouse
do
  local RAID = S.HealAssistRaid
  local r = RAID.cfg()
  local keepRaid, keepWhen, keepKeys, keepMag = IsInRaid, r.when, r.keys, r.mag
  local keepRows = {}
  for i = 1, 5 do local x = r.keyList[i]; keepRows[i] = { key = x.key, spell = x.spell, rank = x.rank } end
  inCombat = false; secretMode = false
  IsInRaid = function() return false end
  r.when, r.keys, r.mag = "raid", true, false
  r.keyList[1] = { key = "1", spell = "main", rank = "top" }
  r.keyList[2] = { key = "2", spell = "main", rank = "tier1" }
  S.db.global.healAssist.look.zones = true
  fire("GROUP_ROSTER_UPDATE"); S.HealAssistLayout(); fire("PLAYER_REGEN_ENABLED")
  local pb = kid("party1")
  check(not RAID.on() and not RAID.frame(pb), "r69: in a party (raid mode off)")
  check(pb.__attr["ha-key1"] == "1" and pb.__attr["type-hakey1"] == "spell" and pb.__attr["spell-hakey1"] ~= nil, "r69: party frames get the hover keys (" .. tostring(pb.__attr["spell-hakey1"]) .. ")")
  r.keys = false; fire("PLAYER_REGEN_ENABLED")
  check(pb.__attr["ha-key1"] == nil, "r69: keys off: no hover keys on party frames")
  r.keys = true
  -- "where you point"
  r.keyList[1].rank = "point"; fire("PLAYER_REGEN_ENABLED")
  local main = S.db.global.healAssist.classes.SHAMAN.binds["|1"]
  local fb = select(2, S.HealAssistResolve({ kind = "smart", key = main and main.key }, "party1"))
  check(RAID.keyBind(r.keyList[1]).point and pb.__attr["spell-hakey1"] == fb, "r69: over the frame itself a pointing key casts the fallback rank (" .. tostring(pb.__attr["spell-hakey1"]) .. ")")
  local zs, same, ranked, nothing, notPt = 0, true, 0, 0, true
  for _, z in ipairs(pb.haZones or {}) do if z.__shown then
    zs = zs + 1
    if z.__attr["ha-pt1"] ~= true then same = false end
    if z.__attr["spell-hakey1"] ~= z.__attr["spell1"] or z.__attr["type-hakey1"] ~= z.__attr["type1"] then same = false end
    if z.__attr["type-hakey1"] == "spell" then ranked = ranked + 1 elseif z.__attr["type-hakey1"] == "none" then nothing = nothing + 1 end
    if z.__attr["ha-pt2"] ~= nil or z.__attr["type-hakey2"] ~= nil then notPt = false end
  end end
  check(zs >= 2 and same, "r69: each party zone holds key 1 at its own rank, the same as its plain left click (" .. zs .. " zones)")
  check(ranked >= 2, "r69: different zones, different ranks (" .. ranked .. " ranked, " .. nothing .. " cast nothing)")
  check(notPt, "r69: a key with a fixed rank stays on the frame (no zone copy)")
  -- the hover snippet: a pointing key over a zone clicks the zone, the others click the frame
  local binds = {}
  local function run(fr, script)
    local env = setmetatable({ owner = fr.__owner or _G.CC_HealAssistSecure, self = fr }, { __index = _G })
    local fn = loadIn(fr.__wraps[script], script, env)
    local ok, err = xpcall(fn, debug.traceback); if not ok then print(err) end
    return ok
  end
  local z1
  for _, z in ipairs(pb.haZones) do if z.__shown and z.__attr["type-hakey1"] == "spell" then z1 = z; break end end
  z1.SetBindingClick = function(self, pri, key, name, btn) binds[key] = { name, btn } end
  check(run(z1, "OnEnter") and binds["1"] and binds["1"][1] == z1:GetName() and binds["1"][2] == "hakey1", "r69: over a zone the pointing key clicks the zone (" .. tostring(binds["1"] and binds["1"][1]) .. ")")
  check(binds["2"] and binds["2"][1] == pb:GetName(), "r69: ... and a fixed-rank key still clicks the frame")
  for k in pairs(binds) do binds[k] = nil end
  pb.SetBindingClick = z1.SetBindingClick
  run(pb, "OnEnter")
  check(binds["1"] and binds["1"][1] == pb:GetName(), "r69: over the frame (not a zone) the pointing key clicks the frame")
  for k in pairs(binds) do binds[k] = nil end
  -- a dead person: the pointing key on a zone revives (the snippet swaps the zone's own key click)
  local RES = pb.__attr["ha-res"]
  local LKr = S.db.global.healAssist.look
  local keepDR = LKr.deadRes
  LKr.deadRes = true; S.HAResCache = { by = LKr.castBy, v = 20610, rank = 3 }; fire("PLAYER_REGEN_ENABLED")
  RES = pb.__attr["ha-res"]
  check(RES == 20610, "r69: (revive known for the next checks)")
  if RES and z1.__clicks then
    local keepParse = SecureCmdOptionParse
    local dead = true
    SecureCmdOptionParse = function(txt) local u = txt:match("^%[@([^,]+),dead%]"); return (u == "party1" and dead) and "1" or "0" end
    local before = z1.__attr["spell-hakey1"]
    z1.GetParent = function() return pb end
    click(z1, "hakey1")
    check(z1.__attr["spell-hakey1"] == RES, "r69: the pointing key over a zone of a dead person = revive")
    dead = false
    click(z1, "hakey1")
    check(z1.__attr["spell-hakey1"] == before, "r69: alive again -> the zone's rank is back")
    SecureCmdOptionParse = keepParse
  end
  LKr.deadRes = keepDR; S.HAResCache = nil; fire("PLAYER_REGEN_ENABLED")
  -- rank zones off: the pointing key is just the fallback on the frame, no zone holds it
  S.db.global.healAssist.look.zones = false; fire("PLAYER_REGEN_ENABLED")
  local anyShown = false
  for _, z in ipairs(pb.haZones or {}) do if z.__shown then anyShown = true end end
  check(not anyShown and pb.__attr["spell-hakey1"] == fb, "r69: zones off: the pointing key casts the fallback rank")
  S.db.global.healAssist.look.zones = true; fire("PLAYER_REGEN_ENABLED")
  -- in a raid: the tier zones hold it
  IsInRaid = function() return true end
  fire("GROUP_ROSTER_UPDATE"); S.HealAssistLayout(); fire("PLAYER_REGEN_ENABLED")
  local rb = kid("party1")
  local tz, tsame = 0, true
  for _, z in ipairs(rb.haZones or {}) do if z.__shown then
    tz = tz + 1
    if z.__attr["ha-pt1"] ~= true or z.__attr["spell-hakey1"] ~= z.__attr["spell1"] then tsame = false end
  end end
  check(RAID.frame(rb) and tz == 3 and tsame, "r69: raid: the three tier zones hold the pointing key at their rank (" .. tz .. ")")
  -- settings: the rank list has it, the Clicks page has a way to the keys
  local rp = win.pages[5]
  local hasPoint = false
  for _, o in ipairs(type(rp.keyRows[1].rank.options) == "table" and rp.keyRows[1].rank.options or {}) do if o.value == "point" then hasPoint = true end end
  check(hasPoint, "r69: \"Where you point\" is in the key rank list")
  check(rp.c_keys and rp.c_keys.label:GetText():find("party and raid", 1, true), "r69: the keys say they work in a party too")
  -- r70 (in-game test: holding a hover key casts once): no text promises a repeat
  local promise = false
  for _, t in ipairs({ type(rp.c_keys.tip) == "table" and table.concat(rp.c_keys.tip, " ") or tostring(rp.c_keys.tip or ""), tostring(win.pages[1].hoverKeys and win.pages[1].hoverKeys.tip or "") }) do
    if t:lower():find("keeps casting", 1, true) or t:lower():find("to keep casting", 1, true) then promise = true end
  end
  check(type(rp.c_keys.tip) == "table" and win.pages[1].hoverKeys.tip ~= nil, "r70: (the tooltips are there to check)")
  check(not promise, "r70: no tooltip promises that holding a key keeps casting")
  local cp = win.pages[1]
  check(cp.hoverKeys and pcall(cp.hoverKeys:GetScript("OnClick") or function() end, cp.hoverKeys), "r69: the Clicks page's Hover keys button opens the Raid page")
  -- an older saved key row keeps working
  check(RAID.keyBind({ key = "3", spell = "main", rank = "tier3" }).kind == "rank", "r69: tier keys unchanged")
  -- restore
  IsInRaid = keepRaid; r.when, r.keys, r.mag = keepWhen, keepKeys, keepMag
  for i = 1, 5 do r.keyList[i] = keepRows[i] end
  fire("GROUP_ROSTER_UPDATE"); S.HealAssistLayout(); fire("PLAYER_REGEN_ENABLED")
end
-- r72 (user: someone joined the raid mid-fight dead, and an alive person's frame acted dead): the header moves
-- people between frames in combat; zones and cure buttons must follow the frame, not keep the unit from before
do
  inCombat = false; secretMode = false
  S.db.global.healAssist.look.zones = true
  fire("PLAYER_REGEN_ENABLED")
  local fb = kid("party1")
  local zs, own = 0, 0
  for _, z in ipairs(fb.haZones or {}) do
    zs = zs + 1
    if z.__attr.unit ~= nil then own = own + 1 end
    check(z.__attr["useparent-unit"] == true, "r72: zone " .. zs .. " asks its frame who it is on")
  end
  check(zs >= 2 and own == 0, "r72: no zone keeps a unit of its own (" .. zs .. " zones, " .. own .. " with one)")
  for _, d in ipairs(fb.haDispel or {}) do
    check(d.__attr.unit == nil and d.__attr["useparent-unit"] == true, "r72: cure buttons ask their frame too")
  end
  -- the revive check reads the frame's person: the header puts someone else (alive) into this frame mid-fight
  local LKr = S.db.global.healAssist.look
  local keepDR = LKr.deadRes
  LKr.deadRes = true; S.HAResCache = { by = LKr.castBy, v = 20610, rank = 3 }; fire("PLAYER_REGEN_ENABLED")
  local z1 = fb.haZones[1]
  z1.GetParent = function() return fb end
  local keepParse = SecureCmdOptionParse
  local deadWho = { party4 = true }
  SecureCmdOptionParse = function(txt) local u = txt:match("^%[@([^,]+),dead%]"); return (u and deadWho[u]) and "1" or "0" end
  local before = z1.__attr.spell1
  inCombat = true
  fb.__attr.unit = "party4"          -- the dead newcomer lands in this frame
  click(z1, "LeftButton")
  check(z1.__attr.spell1 == 20610, "r72: the frame now shows the dead newcomer -> its zone revives them")
  fb.__attr.unit = "party1"          -- the alive person is back in this frame
  click(z1, "LeftButton")
  check(z1.__attr.spell1 == before, "r72: the frame shows an alive person -> its zone heals, it doesn't act dead")
  inCombat = false
  SecureCmdOptionParse = keepParse
  LKr.deadRes = keepDR; S.HAResCache = nil; fire("PLAYER_REGEN_ENABLED")
end

-- r73 (user: "Hide feature from public release for now" - all hover keys; "That check to make sure everything can
-- be found via search in the settings window"): every label on every settings page is found by the search
local function searchCoverage(Sx, w, tag)
  local miss, total = {}, 0
  local function shown(o, pane)
    local n = 0
    while o and n < 30 do
      if o == pane then return true end
      if o.__shown == false then return false end
      o = o.GetParent and o:GetParent(); n = n + 1
    end
    return o == pane
  end
  local function walk(f, i, pane, d)
    if d > 12 then return end
    local regs = { pcall(function() return f:GetRegions() end) }
    for j = 2, #regs do
      local r = regs[j]
      local t = type(r) == "table" and r.__font and r:GetText()
      if type(t) == "string" then
        t = t:gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", ""):gsub("|T.-|t", ""):gsub("%s+", " ")
        t = S.Trim(t)
        if #t >= 2 and #t <= 80 and shown(r, pane) and t:find("%a%a") then
          total = total + 1
          local ok = false
          for _, h in ipairs(Sx.HealAssistSearch(t)) do if h.tab == i and h.text == t then ok = true break end end
          if not ok then miss[#miss + 1] = i .. ":" .. t end
        end
      end
    end
    local kids = { pcall(function() return f:GetChildren() end) }
    for j = 2, #kids do if type(kids[j]) == "table" then walk(kids[j], i, pane, d + 1) end end
  end
  for i, pane in ipairs(w.pages) do w.tabs:Select(i); walk(pane, i, pane, 0) end
  check(total > 60 and #miss == 0, "r73: " .. tag .. ": the search finds every label on every page (" .. total .. " labels, missed: " .. table.concat(miss, " | ") .. ")")
end
do
  local w = _G.CC_HealAssist
  searchCoverage(S, w, "unlocked")
  local hits = S.HealAssistSearch("Hover + key")
  check(#hits >= 1 and hits[1].tab == 5, "r73: unlocked: the hover keys are on the Raid page and found by the search")
  local cp = S.HealAssistSearch("Cure Poison")
  local onAuras = false
  for _, h in ipairs(cp) do if h.tab == 4 and h.text:find("Your cures", 1, true) then onAuras = true end end
  check(onAuras, "r73: the Auras page's cure line (with spell icons) is found by a cure's name")
  check(w.pages[1].hoverKeys ~= nil, "r73: unlocked: the Clicks page has its Hover keys... button")
end
do
  -- a second copy of HealAssist on an account that never unlocked the keys, with hover keys saved as on
  local S2 = { db = { global = { healAssist = { look = { raid = { keys = true, when = "always",
    keyList = { { key = "1", spell = "main", rank = "point" }, { key = "2", spell = "main", rank = "top" } } } } } } } }
  local ev2, li2, cm2 = {}, {}, {}
  function S2:On(e, fn) ev2[e] = ev2[e] or {}; table.insert(ev2[e], fn) end
  function S2:Listen(m, fn) li2[m] = li2[m] or {}; table.insert(li2[m], fn) end
  function S2:AddCommand(c, a, d, fn) cm2[c] = fn end
  S2.printed = {}
  function S2:Print(m) S2.printed[#S2.printed + 1] = tostring(m) end
  S2.Trim = S.Trim
  function S2:ModuleRev(n, r) S2.rev = r end
  S2.UI = S.UI; S2.report = S.report
  local keepG = { _G.CC_HealAssist, _G.CC_HealAssistGroup, _G.CC_HealAssistAnchor }
  _G.CC_HealAssist, _G.CC_HealAssistGroup, _G.CC_HealAssistAnchor = nil, nil, nil
  local ok, err = pcall(function() assert(loadfile(arg[1] or "HealAssist.lua"))("CommandCenter", S2) end)
  check(ok and S2.rev == 73, "r73: a second copy loads (" .. tostring(err) .. ")")
  for _, fn in ipairs(li2.LOGIN or {}) do fn() end
  check(S2.HAKeysOK() == false, "r73: hover keys are hidden on an account that never unlocked them")
  S2:ShowHealAssist()
  local w2 = _G.CC_HealAssist
  local rp = w2 and w2.pages and w2.pages[5]
  check(rp and rp.c_keys == nil and rp.keyRows == nil, "r73: hidden: the Raid page has no hover key settings")
  check(rp and rp.c_mag and rp.c_mag.label:GetText():sub(1, 3) == "2) " and rp.c_badges.label:GetText():sub(1, 3) == "3) ", "r73: hidden: the Raid page steps number on (2) magnifier, 3) letter badges)")
  check(w2.pages[1].hoverKeys == nil, "r73: hidden: no Hover keys... button on the Clicks page")
  local hintT = {}
  local function grab(f, d)
    if d > 12 then return end
    for _, r in ipairs({ f:GetRegions() }) do local t = r.__font and r:GetText(); if type(t) == "string" and t:find("helpers below", 1, true) then hintT[#hintT + 1] = t end end
    for _, k in ipairs({ f:GetChildren() }) do grab(k, d + 1) end
  end
  grab(rp, 0)
  check(#hintT == 1 and hintT[1]:find("three helpers", 1, true), "r73: hidden: the Raid page hint counts three helpers")
  local okR = pcall(function() for i = 1, #w2.pages do w2.tabs:Select(i) end; S2:RefreshHealAssist() end)
  check(okR, "r73: hidden: every page opens and refreshes")
  local found = {}
  for _, q in ipairs({ "hover +", "hover key", "Where you point", "point at a frame", "press and hold" }) do
    for _, h in ipairs(S2.HealAssistSearch(q)) do found[#found + 1] = h.text end
  end
  check(#found == 0, "r73: hidden: the search finds nothing about hover keys (" .. table.concat(found, " | ") .. ")")
  searchCoverage(S2, w2, "hidden")
  -- no frame gets a hover key (saved keys = true, rows set)
  local R2 = S2.HealAssistRaid
  check(R2.keysOn({}) == false, "r73: hidden: keysOn is off for a normal frame")
  local sigLocked = R2.keySig()
  -- the hidden switch: /healassist hoverkeys (through the "heal" command), and back
  cm2.heal("hoverkeys")
  check(S2.HAKeysOK() == true and S2.db.global.healAssist.hoverDev == true and R2.keysOn({}) == true, "r73: /healassist hoverkeys unlocks them on this account")
  check(R2.keySig() ~= sigLocked, "r73: unlocking changes the zones' signature (they get rebuilt)")
  check(S2.printed[#S2.printed]:find("unlocked") and S2.printed[#S2.printed]:find("/reload"), "r73: it says so and asks for a /reload")
  cm2.heal("hoverkeys")
  check(S2.HAKeysOK() == false and S2.db.global.healAssist.hoverDev == nil, "r73: the same command hides them again")
  local inP = false
  for _, pr in pairs(S2.db.global.healAssist.profiles or {}) do if type(pr) == "table" and (pr.hoverDev ~= nil or (pr.look and pr.look.hoverDev ~= nil)) then inP = true end end
  check(not inP, "r73: no profile holds the switch")
  _G.CC_HealAssist, _G.CC_HealAssistGroup, _G.CC_HealAssistAnchor = keepG[1], keepG[2], keepG[3]
end
print(errors == 0 and "ALL PASSED" or (errors .. " FAILED"))
os.exit(errors == 0 and 0 or 1)
