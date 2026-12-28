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
    function f:WrapScript(fr, script, body) fr.__wrap = body; fr.__owner = self end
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


-- ===================== standalone HealAssist (Host.lua + UI.lua + HealAssist.lua) =====================
local DIR = arg[1] or "HealAssist"
SlashCmdList = {}
UISpecialFrames = {}
tinsert = table.insert
function strjoin(sep, ...) return table.concat({ ... }, sep) end
function tostringall(...) local t = {} for i = 1, select("#", ...) do t[i] = tostring(select(i, ...)) end return (table.unpack or unpack)(t) end
C_AddOns = { GetAddOnMetadata = function(_, k) if k == "Version" then return "1.0.0" end end }
function CreateFont(name) local f = mock(); f.__name = name; _G[name] = f; return f end
function GetCursorPosition() return 0, 0 end
Minimap = newFrame("Frame", "Minimap")
-- real scroll frames come with a scroll bar
local baseCreate = CreateFrame
CreateFrame = function(kind, name, parent, tpl)
  local f = baseCreate(kind, name, parent, tpl)
  if kind == "ScrollFrame" then
    f.ScrollBar = baseCreate("Slider")
    f.ScrollBar.ScrollUpButton = baseCreate("Button"); f.ScrollBar.ScrollDownButton = baseCreate("Button")
  end
  if name then _G[name] = _G[name] or f end
  function f:RegisterEvent(e) REG[e] = REG[e] or {}; table.insert(REG[e], self) end   -- r66: events reach every frame that asked
  return f
end
REG = {}
local function fireAll(e, ...) for _, f in ipairs(REG[e] or {}) do local fn = f:GetScript("OnEvent"); if fn then fn(f, e, ...) end end end
Enum = Enum or {}
local chatLines = {}
DEFAULT_CHAT_FRAME = { AddMessage = function(_, m) chatLines[#chatLines + 1] = m end }
function geterrorhandler() return function(e) print("ERROR: " .. tostring(e)); errors = errors + 1 end end

local function load(S, file, addon)
  local chunk = assert(loadfile(DIR .. "/" .. file))
  chunk(addon or "HealAssist", S)
end
-- fire a game event through the host's event frame
local function event(S, e, ...)
  local fn = S.eventFrame and S.eventFrame:GetScript("OnEvent")
  if fn then fn(S.eventFrame, e, ...) end
end

-- 1) alone (no Command Center)
_G.CommandCenter = nil
local S = {}
load(S, "Host.lua"); load(S, "UI.lua"); load(S, "Look.lua"); load(S, "Changelog.lua"); load(S, "News.lua"); load(S, "HealAssist.lua")
check(S.yield == false, "standalone runs when Command Center isn't there")
check(S.UI and S.UI.Window, "UI kit loaded")
check(S.UI.NavTabs and S.UIBase and S.UI ~= S.UIBase and S.HALook, "r62: Questicus' look kit in front of the UI kit")
check(S.UI.ICON == S.UIBase.ICON and S.UI.THEMES == S.UIBase.THEMES, "r62: the rest still comes from the UI kit")
check(S.UI:Theme() == S.UIBase:Theme() or (S.UI:Theme().gold == S.UIBase:Theme().gold), "r62: the healing frames keep the UI kit's colours")
check(S.HEALASSIST_SPELLS ~= nil and S.HEALASSIST_REV, "HealAssist loaded (rev " .. tostring(S.HEALASSIST_REV) .. ")")
check(S.UI.MEDIA == "Interface\\AddOns\\HealAssist\\Media\\", "media points at the HealAssist folder")
event(S, "ADDON_LOADED", "HealAssist")
check(type(HealAssistDB) == "table" and S.db == HealAssistDB, "own saved settings (HealAssistDB)")
local compart
AddonCompartmentFrame = { RegisterAddon = function(self, info) compart = info end }
event(S, "PLAYER_LOGIN")
check(_G.CC_HealAssistGroup ~= nil, "healing frames built at login")
-- r66: HealAssist in the game's addon compartment: left = settings, right = test mode (as the minimap button)
do
  check(compart and compart.text == "HealAssist" and type(compart.func) == "function" and compart.funcOnEnter and compart.funcOnLeave, "r66: HealAssist is in the addon compartment")
  local tests = 0
  local realT = S.HealAssistTest
  S.HealAssistTest = function() tests = tests + 1 end
  local w0 = _G.CC_HealAssist
  if w0 then w0:Hide() end
  compart.func(nil, { buttonName = "LeftButton" })
  check(_G.CC_HealAssist and _G.CC_HealAssist:IsShown() and tests == 0, "r66: compartment left click opens the settings")
  compart.func("HealAssist", "RightButton")
  check(tests == 1, "r66: compartment right click = the minimap button's right click (test mode)")
  S.HealAssistTest = realT
  check(pcall(compart.funcOnEnter, Minimap) and pcall(compart.funcOnLeave, Minimap), "r66: its tooltip opens and closes")
  _G.CC_HealAssist:Hide()
end
check(S.db.global.healAssist ~= nil, "settings stored under HealAssistDB.global.healAssist")
check(S.MinimapButton ~= nil, "minimap button made")
-- What's new
check(S.Changelog and S.Changelog[1].v == "next", "patch notes loaded, \"next\" on top")
check(_G.HealAssist_News ~= nil and _G.HealAssist_News:IsShown(), "first login opens What's new")
check(S.db.global.newsSeen == "1.0.0", "remembers the version it showed")
_G.HealAssist_News:Hide()
S.News.AfterLogin()
check(not _G.HealAssist_News:IsShown(), "not again on the next login")
S.db.global.newsSeen = "0.9.0"
S.News.AfterLogin()
check(_G.HealAssist_News:IsShown(), "opens again after an update")
check(S.News.Newer("1.0.10", "1.0.9") and not S.News.Newer("1.0.0", "1.0.0") and S.News.Newer("1.1.0", "1.0.99"), "version compare")
-- r66: a newer version is believed once 2 different players reported it (you never count; nor one player twice)
S.db.global.newestSeen, S.db.global.verSeen = nil, nil
S.News.OnMessage("HealAssist", "V:9.9.9", "GUILD", "Spoofer-Realm")
S.News.OnMessage("HealAssist", "V:9.9.9", "GUILD", "Spoofer-Realm")
check(S.db.global.newestSeen == nil, "r66: one player saying 9.9.9 (twice) isn't believed")
S.News.OnMessage("HealAssist", "V:1.0.5", "GUILD", "Alpha-Realm")
S.News.OnMessage("HealAssist", "V:1.0.5", "GUILD", "Me")
check(S.db.global.newestSeen == nil, "r66: your own message doesn't count as a second player")
S.News.OnMessage("HealAssist", "V:1.0.5", "GUILD", "Beta-Realm")
check(S.db.global.newestSeen == "1.0.5", "hears about a newer version from guild / group (r66: from 2 players)")
S.News.OnMessage("HealAssist", "V:1.0.7", "GUILD", "Gamma-Realm")
check(S.db.global.newestSeen == "1.0.5", "r66: a newer one from a single player doesn't win yet")
S.News.OnMessage("HealAssist", "V:1.0.7", "PARTY", "Delta-Realm")
check(S.db.global.newestSeen == "1.0.7", "r66: the newest version that 2 players reported wins")
S.News.OnMessage("HealAssist", "V:0.5.0", "GUILD", "Old-Realm")
check(S.db.global.newestSeen == "1.0.7", "an older version doesn't count")
-- an old (pre-r66) reminder believed from one player is dropped once at login
S.db.global.newestSeen, S.db.global.verSeen, S.db.global.verV2 = "8.8.8", nil, nil
S.News.Prune()
check(S.db.global.newestSeen == nil and S.db.global.verV2, "r66: an old reminder believed from one player goes once")
S.db.global.verSeen = { ["0.0.1"] = { a = true, b = true }, ["9.0.0"] = { a = true } }
S.News.Prune()
check(S.db.global.verSeen["0.0.1"] == nil and S.db.global.verSeen["9.0.0"], "r66: versions you already have are forgotten")
_G.HealAssist_News:Hide()
SlashCmdList.HEALASSIST("news")
check(_G.HealAssist_News:IsShown(), "/healassist news opens the patch notes")
SlashCmdList.HEALASSIST("newsoff")
check(S.db.global.newsOff == true, "/healassist newsoff")
check(SlashCmdList.HEALASSIST ~= nil and SLASH_HEALASSIST1 == "/healassist", "/healassist registered")
SlashCmdList.HEALASSIST("")
check(_G.CC_HealAssist ~= nil and _G.CC_HealAssist:IsShown(), "/healassist opens the settings window")
do
  local w = _G.CC_HealAssist
  check(w.nav and w.tabs == w.nav and #w.nav.buttons == 6 and w.nav.current == 1, "r62: the sections down the left (Questicus' nav)")
  check(w.search and w.search.__parent == w.nav, "r62: the search box on top of the sections")
  check(w.bar and w.headBtns and #w.headBtns == 2, "r62: Questicus' title band, with the Test mode button")
  w.nav.buttons[3].__scripts.OnClick(w.nav.buttons[3])
  check(w.nav.current == 3 and w.pages[3]:IsShown() and not w.pages[1]:IsShown(), "r62: picking a section shows its page")
end
local before = #chatLines
SlashCmdList.HEALASSIST("check")
check(#chatLines > before, "/healassist check runs HealAssist's command")
local helpTxt = ""
SlashCmdList.HEALASSIST("help")
local th0 = S.db.global.theme
SlashCmdList.HEALASSIST("theme fel"); check(S.db.global.theme == th0, "r66: /healassist theme is gone (the theme stays as it was)")
local helpHas = false
do
  local rp = print
  print = function(...) local t = { ... }; for i = 1, select("#", ...) do if tostring(t[i]):find("healassist theme", 1, true) then helpHas = true end end end
  SlashCmdList.HEALASSIST("help")
  print = rp
end
check(not helpHas, "r66: the help no longer lists /healassist theme")
-- r66: Look.lua menus / are-you-sure boxes pass keys on from the start, and a fight closes them
do
  local LK = S.HALook
  LK.Menu(nil, { { text = "a" } })
  local m = _G.HealAssist_LookMenu
  local prop
  m.SetPropagateKeyboardInput = function(_, v) prop = v end
  LK.Menu(nil, { { text = "a" } })
  check(prop == true, "r66: an open menu passes movement keys on (set at open, out of combat)")
  S.UI:Confirm("Sure?", function() end)
  local cw = _G.HealAssist_Confirm2
  local cprop
  cw.SetPropagateKeyboardInput = function(_, v) cprop = v end
  S.UI:Confirm("Sure?", function() end)
  check(cprop == true, "r66: an are-you-sure box too")
  S.UI:Prompt("Name?", "", function() end)
  local pw = _G.HealAssist_Prompt2
  check(m:IsShown() and cw:IsShown() and pw and pw:IsShown(), "r66: menu, box and name box open")
  fireAll("PLAYER_REGEN_DISABLED")
  check(not m:IsShown() and not cw:IsShown() and not pw:IsShown(), "r66: a fight starting closes them")
  fireAll("PLAYER_REGEN_ENABLED")
  -- a long menu line widens the menu (the row's own string is bounded, so the full width is asked for)
  m.rows[1].t.GetUnboundedStringWidth = function() return 300 end
  m.rows[1].t.GetStringWidth = function() return 120 end
  LK.Menu(nil, { { text = "a long line" } })
  check(m.__w >= 300, "r66: the menu grows to a long line's full width (" .. tostring(m.__w) .. ")")
  LK.CloseMenu()
end
-- r66: the Auras page fits the standalone window too (Questicus' look, sections down the left)
do
  local w = _G.CC_HealAssist
  local ap = w.pages[4]
  check(S.HAPaneH == 610 and ap.bottomY > -S.HAPaneH and ap.card1 and ap.card2, "r66: Auras page in two cards, ends at " .. tostring(ap.bottomY) .. " of -" .. tostring(S.HAPaneH))
end
-- r66: unused pictures are no longer shipped; the ones in use are there
do
  local function has(f) local h = io.open(DIR .. "/" .. f, "rb"); if h then h:close() return true end return false end
  check(not has("Media/UI/noise.tga") and not has("Media/UI/ring.tga") and not has("Media/Round/e0.tga"), "r66: noise / ring / e0 textures removed")
  check(has("Media/Round/e1.tga") and has("Media/Round/q8.tga") and has("Media/UI/rfill.tga") and has("icon.tga"), "r66: the textures in use are still there")
end
-- r66: an exported string carries the revision on its own too (S.rev is Command Center's)
do
  local P = S.HAP
  local data = P.decode(P.export(S.db.global.healAssist.profLoaded, { look = true }))
  check(data and data.rev == S.HEALASSIST_REV and S.rev == nil, "r66: export says HealAssist r" .. tostring(data and data.rev))
end
SlashCmdList.HEALASSIST("minimap"); check(S.db.global.minimap.hide == true and not S.MinimapButton:IsShown(), "/healassist minimap hides the button")
local saw = false
for _, l in ipairs(chatLines) do if l:find("/healassist") then saw = true end end
S:Print("HealAssist: x"); check(chatLines[#chatLines]:find("HealAssist|r: x"), "chat prefix not doubled")

-- 2) with Command Center (it already ran HealAssist): step aside
local ranCC = nil
_G.CommandCenter = { HEALASSIST_SPELLS = {}, commands = { { cmd = "heal", fn = function(r) ranCC = r end } },
  Print = function() end, ShowHealAssist = function() ranCC = "show" end }
_G.CC_HealAssistGroup = nil
local S2 = {}
load(S2, "Host.lua"); load(S2, "UI.lua"); load(S2, "Look.lua"); load(S2, "Changelog.lua"); load(S2, "News.lua"); load(S2, "HealAssist.lua")
check(S2.yield == true, "steps aside when Command Center has HealAssist")
check(S2.UI == nil and S2.HEALASSIST_SPELLS == nil and S2.News == nil, "UI kit, patch notes and HealAssist don't run twice")
check(_G.CC_HealAssistGroup == nil, "no second set of frames")
SlashCmdList.HEALASSIST("ladder"); check(ranCC == "ladder", "/healassist forwards to /ccenter heal")
SlashCmdList.HEALASSIST(""); check(ranCC == "show", "/healassist opens Command Center's HealAssist")

-- 3) Command Center without HealAssist (older version): standalone runs
_G.CommandCenter = { commands = {} }
local S3 = {}
load(S3, "Host.lua")
check(S3.yield == false, "runs next to a Command Center that has no HealAssist")

print(errors == 0 and "ALL PASSED (standalone)" or (errors .. " FAILED (standalone)"))
os.exit(errors == 0 and 0 or 1)
