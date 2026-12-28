-- HealAssist: the look of every HealAssist menu (r62, user 2026-12-28: "all the menus need the same looks as questicus to
-- match everything else"). Questicus' own drawing kit (Questicus\Theme.lua), as Toque has it (Toque\Look.lua, r42):
-- rounded boxes put together from pixel-exact corner pieces (Media\Look\corners), whole-pixel borders, the window with its
-- shadow, black hairline and dark title band, its buttons, tick boxes, sliders, dropdowns, cards, menus and the thin
-- click-and-drag scroll bars, and the section list down the left of Questicus' big window.
-- Colours: with Questicus installed, its colours themselves (the look you picked there, EllesmereUI's when Questicus
-- follows it) and its corners and font, repainted when you change them there; without it, Questicus' main theme
-- (EllesmereUI: flat dark panels, copper and gold) with slight corners.
-- S.UI becomes LK.UI (the same calls as UI.lua, drawn this way); anything LK.UI doesn't draw comes from UI.lua, and
-- UI:Theme() stays UI.lua's, so the healing frames keep their own colours. Inside Command Center this file isn't
-- loaded: HealAssist there looks like Command Center.
local _, S = ...
if S.yield then return end
local T = { S = S, UI = S.UI }
local own = { T = T, MEDIA = "Interface\\AddOns\\HealAssist\\Media\\" }
local WHITE = "Interface\\Buttons\\WHITE8x8"
local LM = own.MEDIA .. "Look\\"
local floor, max, min = math.floor, math.max, math.min
local isSecret = issecretvalue or function() return false end

local LK = {}
T.LK = LK

---------------------------------------------------------------------------
-- colours
---------------------------------------------------------------------------
local function hexc(h, a)
  return { tonumber(h:sub(1, 2), 16) / 255, tonumber(h:sub(3, 4), 16) / 255, tonumber(h:sub(5, 6), 16) / 255, a }
end
-- Questicus' main theme ("ellesmere"), with the alphas its base colours carry
LK.OWN = {
  bg = hexc("131210", 0.95), bg2 = hexc("1d1e20", 0.97), line = hexc("3a3632", 0.9),
  accent = hexc("e0a87f"), gold = hexc("f0c060"), text = hexc("ffffff"), dim = hexc("a6a6a6"),
  good = hexc("40ff59"), bad = { 1, 0.38, 0.32 }, head1 = hexc("0c0b0a"), head2 = hexc("070707"),
}
LK.c = LK.OWN
local QT                              -- Questicus' kit, when it's there
local function questicus()
  local Q = rawget(_G, "Questicus")
  local t = type(Q) == "table" and rawget(Q, "T")
  if type(t) == "table" and type(t.c) == "table" and type(t.c.bg) == "table" and type(t.c.line) == "table" then return t end
end
-- (called before anything is drawn: Questicus' colour tables are used as they are, so its look is ours)
function LK.Source()
  local qt = questicus()
  if not qt or qt == QT then return end
  QT = qt
  local c = {}
  for k, v in pairs(LK.OWN) do c[k] = v end
  for k, v in pairs(qt.c) do if type(v) == "table" then c[k] = v end end
  LK.c = setmetatable(c, { __index = function(_, k) return qt.c[k] or LK.OWN[k] end })
  if hooksecurefunc and type(qt.Apply) == "function" then
    pcall(hooksecurefunc, qt, "Apply", function() if LK.Repaint then pcall(LK.Repaint) end end)
  end
  if LK.Repaint then pcall(LK.Repaint) end           -- (what was drawn before Questicus was found takes its colours)
end
function LK.FromQuesticus() return QT ~= nil end
function LK.Font()
  local f = QT and QT.FONT
  if type(f) == "string" and f ~= "" then return f end
  return STANDARD_TEXT_FONT or "Fonts\\FRIZQT__.TTF"
end
function LK.Corners()
  if QT and type(QT.Corners) == "function" then
    local ok, v = pcall(QT.Corners)
    if ok and (v == "slight" or v == "round" or v == "square") then return v end
  end
  return "slight"
end
local function col(k) if type(k) == "string" then return LK.c[k] or LK.c.text end return k or LK.c.text end
LK.col = col
local function rgba(t) return t[1], t[2], t[3], t[4] or 1 end
LK.rgba = rgba
-- a colour made darker / lighter: { r*f, g*f, b*f, a }
function LK.Shade(k, f, a) local c = col(k); return { c[1] * f, c[2] * f, c[3] * f, a or 1 } end
-- the selected-row tint Questicus uses: the panel colour warmed by the accent
function LK.SelFill(k1, k2)
  local a, f = LK.c.accent, LK.c.bg2
  return { f[1] + a[1] * (k1 or 0.12), f[2] + a[2] * ((k1 or 0.12) - 0.02), f[3] + a[3] * ((k1 or 0.12) - 0.04), 1 }
end
function LK.EdgeAlpha(a) return (LK.c.line[4] == 0) and 0 or a end
function LK.Hex(k)
  local c = col(k)
  local function b(v) return floor(max(0, min(1, v)) * 255 + 0.5) end
  return ("%02x%02x%02x"):format(b(c[1]), b(c[2]), b(c[3]))
end
-- "|cff<gold>text|r"
function LK.In(k, text) return "|cff" .. LK.Hex(k) .. tostring(text) .. "|r" end

-- things drawn in the look's colours paint themselves again when it changes
local painters = setmetatable({}, { __mode = "k" })
local allSets = {}
local corners
function LK.OnLook(obj, fn) painters[obj] = fn; pcall(fn, obj); return obj end
local repaintBusy
local function repaintNow()
  repaintBusy = false
  local was = corners
  corners = LK.Corners()
  if corners ~= was then for _, s in ipairs(allSets) do pcall(s.Layout, s, true) end end
  for obj, fn in pairs(painters) do pcall(fn, obj) end
end
-- (Questicus' colour wheel applies on every drag: one repaint a moment later, not one per tick)
function LK.Repaint()
  if repaintBusy then return end
  repaintBusy = true
  if C_Timer and C_Timer.After then C_Timer.After(0.05, repaintNow) else repaintNow() end
end

---------------------------------------------------------------------------
-- rounded boxes (Questicus\Theme.lua): a fill = four corners, a strip between the upper two, one between the lower two
-- and the middle; a border = four lines of whole screen pixels and four arcs just as thick. Media\Look\corners has every
-- corner from 1 to 24 pixels, a column each (first row filled, then arcs 1 to 7 pixels thick).
---------------------------------------------------------------------------
local MOST = 24
local FLIP = { TL = { false, false }, TR = { true, false }, BL = { false, true }, BR = { true, true } }
local FILL, EDGE = { "C", "T", "B", "TL", "TR", "BL", "BR" }, { "T", "B", "L", "R", "TL", "TR", "BL", "BR" }
LK.RADIUS = 6
local function scaleOf(f)
  local s = f and f.GetEffectiveScale and f:GetEffectiveScale()
  return type(s) == "number" and not isSecret(s) and s > 0 and s or 1
end
local function pixel(f)
  local h
  if GetPhysicalScreenSize then local _, hh = GetPhysicalScreenSize(); h = hh end
  return 768 / (type(h) == "number" and h > 0 and h or 768) / scaleOf(f)
end
function LK.Px(n, f)
  local one = pixel(f)
  return max(1, floor((n or 1) / one + 0.5)) * one
end
local Set = {}
Set.__index = Set
function Set:Uses(k) if self.n > 0 then return true end if self.fill then return k == "C" end return #k == 1 end
function Set:SetVertexColor(r, g, b, a)
  if scaleOf(self.f) ~= self.scale then self:Layout() end
  for _, t in pairs(self.p) do t:SetVertexColor(r, g, b, a or 1) end
end
function Set:SetAlpha(a) for _, t in pairs(self.p) do t:SetAlpha(a) end end
function Set:SetShown(on) self.on = on and true or false; for k, t in pairs(self.p) do t:SetShown(self.on and self:Uses(k)) end end
function Set:Show() self:SetShown(true) end
function Set:Hide() self:SetShown(false) end
function Set:IsShown() return self.on end
function Set:GetVertexColor() local t = self.p.C or self.p.T; if t then return t:GetVertexColor() end end
function Set:Radius()
  corners = corners or LK.Corners()
  if corners == "square" then return 0 elseif corners == "slight" then return self.r0 >= 9 and 5 or min(4, self.r0) end
  return self.r0
end
function Set:Layout(force)
  local f, i, p = self.f, self.inset, self.p
  local px, r = pixel(f), self:Radius()
  local k = min(3, floor(LK.Px(1, f) / px + 0.5))
  local one = k * px
  local n = r > 0 and max(2 * k, floor(r / px + 0.5)) or 0
  local w, h = f:GetWidth(), f:GetHeight()
  if type(w) == "number" and type(h) == "number" and not isSecret(w) and not isSecret(h) and w > 0 and h > 0 then
    n = max(0, min(n, floor((min(w, h) / 2 - i) / px + 0.001)))
    if n < 2 * k then n = 0 end
  end
  local scale = scaleOf(f)
  if not force and self.n == n and self.scale == scale and self.one == one then return end
  self.n, self.scale, self.one = n, scale, one
  r = n * px
  self.rr = r
  local lines = n > 0 and n <= self.thick * k and 1 or self.thick
  local th = lines * one
  local m = max(1, min(n, MOST))
  local row = self.fill and 0 or max(1, min(7, floor(lines * k * m / max(n, 1) + 0.5)))
  local u0, v0 = (m * (m - 1) / 2 + 2 * (m - 1) + 1) / 512, (row * 32 + 1) / 256
  local u1, v1 = u0 + m / 512, v0 + m / 256
  for part, t in pairs(p) do
    t:ClearAllPoints()
    if FLIP[part] and n > 0 then
      local x, y = FLIP[part][1], FLIP[part][2]
      t:SetTexCoord(x and u1 or u0, x and u0 or u1, y and v1 or v0, y and v0 or v1)
      t:SetSize(r, r)
    end
  end
  if n > 0 then
    p.TL:SetPoint("TOPLEFT", f, "TOPLEFT", i, -i); p.TR:SetPoint("TOPRIGHT", f, "TOPRIGHT", -i, -i)
    p.BL:SetPoint("BOTTOMLEFT", f, "BOTTOMLEFT", i, i); p.BR:SetPoint("BOTTOMRIGHT", f, "BOTTOMRIGHT", -i, i)
  end
  if self.fill then
    p.C:SetPoint("TOPLEFT", f, "TOPLEFT", i, -i - r); p.C:SetPoint("BOTTOMRIGHT", f, "BOTTOMRIGHT", -i, i + r)
    p.T:SetPoint("TOPLEFT", f, "TOPLEFT", i + r, -i); p.T:SetPoint("TOPRIGHT", f, "TOPRIGHT", -i - r, -i); p.T:SetHeight(max(one, r))
    p.B:SetPoint("BOTTOMLEFT", f, "BOTTOMLEFT", i + r, i); p.B:SetPoint("BOTTOMRIGHT", f, "BOTTOMRIGHT", -i - r, i); p.B:SetHeight(max(one, r))
  else
    local e = n > 0 and r or th
    local x = n > 0 and r or 0
    p.T:SetPoint("TOPLEFT", f, "TOPLEFT", i + x, -i); p.T:SetPoint("TOPRIGHT", f, "TOPRIGHT", -i - x, -i); p.T:SetHeight(th)
    p.B:SetPoint("BOTTOMLEFT", f, "BOTTOMLEFT", i + x, i); p.B:SetPoint("BOTTOMRIGHT", f, "BOTTOMRIGHT", -i - x, i); p.B:SetHeight(th)
    p.L:SetPoint("TOPLEFT", f, "TOPLEFT", i, -i - e); p.L:SetPoint("BOTTOMLEFT", f, "BOTTOMLEFT", i, i + e); p.L:SetWidth(th)
    p.R:SetPoint("TOPRIGHT", f, "TOPRIGHT", -i, -i - e); p.R:SetPoint("BOTTOMRIGHT", f, "BOTTOMRIGHT", -i, i + e); p.R:SetWidth(th)
  end
  self:SetShown(self.on)
end
-- kind: "fill", or how many pixels thick the border is; on: the frame that draws it, where f is only the place
local function slices(f, kind, layer, sub, radius, inset, on)
  local fill = kind == "fill"
  local s = setmetatable({ f = f, r0 = radius or LK.RADIUS, inset = inset or 0, p = {}, fill = fill, thick = fill and 1 or kind, on = true, n = -1 }, Set)
  for _, k in ipairs(fill and FILL or EDGE) do
    local t = (on or f):CreateTexture(nil, layer, nil, sub)
    t:SetTexture(FLIP[k] and LM .. "corners" or WHITE)
    s.p[k] = t
  end
  allSets[#allSets + 1] = s
  s:Layout()
  if f.HookScript then f:HookScript("OnSizeChanged", function() s:Layout() end) end
  return s
end
LK.Slices = slices
function LK.Measure() for _, s in ipairs(allSets) do if scaleOf(s.f) ~= s.scale then pcall(s.Layout, s) end end end
do
  local ev = CreateFrame("Frame")
  if ev.RegisterEvent then
    pcall(ev.RegisterEvent, ev, "UI_SCALE_CHANGED"); pcall(ev.RegisterEvent, ev, "DISPLAY_SIZE_CHANGED")
    ev:SetScript("OnEvent", function()
      if ev.busy then return end
      ev.busy = true
      C_Timer.After(0.5, function() ev.busy = false; for _, s in ipairs(allSets) do pcall(s.Layout, s, true) end end)
    end)
  end
end

-- rounded fill: color = a key of the look ("bg2") or { r, g, b, a } or a function giving one; returns the set
local function paintSet(s)
  local c = s.__col
  if type(c) == "function" then c = c() end
  c = col(c)
  local a = s.__a
  if type(a) == "function" then a = a() end
  s:SetVertexColor(c[1], c[2], c[3], a or c[4] or 1)
end
function LK.RFill(f, color, radius, layer, sub, inset, alpha)
  local s = slices(f, "fill", layer or "BACKGROUND", sub or -8, radius, inset)
  s.__col, s.__a = color or "bg2", alpha
  LK.OnLook(s, paintSet)
  return s
end
-- a row or button lights up under the mouse
function LK.Glow(f, alpha, radius, inset)
  local s = slices(f, "fill", "HIGHLIGHT", 0, radius or 4, inset)
  s:SetVertexColor(1, 1, 1, alpha or 0.07)
  return s
end
-- rounded border (thick 2 for windows)
function LK.Border(f, color, radius, thick, alpha)
  local s = slices(f, thick and thick >= 2 and 2 or 1, "BORDER", 7, radius or ((thick and thick >= 2) and 8 or LK.RADIUS), 0)
  s.__col = color or "line"
  s.__a = alpha or function() return LK.EdgeAlpha(col(s.__col)[4] or 1) end
  LK.OnLook(s, paintSet)
  f.__border = f.__border or {}
  f.__border[#f.__border + 1] = s
  return s
end
-- a colour of its own for a set (a hover, a selected card): kept until the next LK.Recolor
function LK.Recolor(s, color, alpha) s.__col, s.__a = color, alpha; paintSet(s) end
function LK.SetBorderColor(f, color, alpha) for _, b in ipairs(f.__border or {}) do LK.Recolor(b, color, alpha) end end
-- a panel the way Questicus draws its side bars (fill only) or its cards (fill + border)
function LK.Panel(f, kind)
  if kind == "card" then
    f.__fill = LK.RFill(f, "bg2", 6, nil, nil, nil, 0.95)
    f.__edge = LK.Border(f, "line", 6, nil, function() return LK.EdgeAlpha(0.8) end)
  elseif kind == "inset" then
    f.__fill = LK.RFill(f, function() return LK.Shade("bg", 0.6, 1) end, 6)
    f.__edge = LK.Border(f, "line", 6)
  else
    -- (Questicus' side rail: the window colour, a thin border)
    f.__fill = LK.RFill(f, "bg", 6, nil, nil, nil, 0.95)
    f.__edge = LK.Border(f, "line", 6)
  end
  return f
end

---------------------------------------------------------------------------
-- text
---------------------------------------------------------------------------
-- a font set safely: a missing file (an EllesmereUI font that's gone) falls back to the game's
function LK.SetFont(obj, font, size, flags)
  local ok, r = pcall(obj.SetFont, obj, font, size, flags or "")
  if ok and r ~= false then return true end
  pcall(obj.SetFont, obj, STANDARD_TEXT_FONT or "Fonts\\FRIZQT__.TTF", size, flags or "")
  return false
end
local function paintText(fs)
  local font, size, flags = LK.Font(), fs.__size or 12, fs.__flags or ""
  if fs.__font ~= font then LK.SetFont(fs, font, size, flags); fs.__font = font end
  if fs.__ck then local c = col(fs.__ck); fs.__raw(fs, c[1], c[2], c[3], fs.__ca or 1) end
end
-- (a colour set straight on a text stays: the look's repaint leaves that text's colour alone from then on)
local function pinColor(self, ...) self.__ck = nil; return self.__raw(self, ...) end
function LK.Text(parent, size, color, flags)
  local fs = parent:CreateFontString(nil, "OVERLAY")
  fs.__size, fs.__flags, fs.__ck = size or 12, flags or "", color or "text"
  fs.__raw = fs.SetTextColor
  fs.SetTextColor = pinColor
  LK.SetFont(fs, LK.Font(), fs.__size, fs.__flags); fs.__font = LK.Font()
  fs:SetJustifyH("LEFT")
  fs:SetShadowColor(0, 0, 0, 0.8)
  fs:SetShadowOffset(1, -1)
  LK.OnLook(fs, paintText)
  return fs
end
-- colour a text in a colour of the look (kept when the look changes); color = a key, alpha optional
function LK.Color(fs, color, alpha)
  if not fs.__raw then fs.__raw = fs.SetTextColor; fs.SetTextColor = pinColor end
  fs.__ck, fs.__ca = color, alpha; paintText(fs)
end
function LK.Size(fs, size) fs.__size = size; fs.__font = nil; paintText(fs) end

-- Questicus' tooltips: the words in white, wrapped; more lines in soft grey
function LK.ShowTip(owner, title, lines, anchor)
  GameTooltip:SetOwner(owner, anchor or "ANCHOR_TOP")
  title = type(title) == "function" and title() or title
  local l = type(lines) == "function" and lines() or lines
  if type(l) == "string" then l = { l } end
  if title and title ~= "" then
    if l and #l > 0 then GameTooltip:SetText(title, 1, 1, 1)
    else GameTooltip:SetText(title, 1, 1, 1, 1, true) end
  end
  for _, line in ipairs(l or {}) do GameTooltip:AddLine(line, 0.8, 0.8, 0.8, true) end
  GameTooltip:Show()
end
function LK.Tip(frame, title, lines, anchor)
  frame:HookScript("OnEnter", function(self) LK.ShowTip(self, title, lines, anchor) end)
  frame:HookScript("OnLeave", function() GameTooltip:Hide() end)
end

---------------------------------------------------------------------------
-- the window: soft drop shadow, rounded body, thick trim and a black hairline outside, a dark title band with a
-- line under it, the title in gold on the left and a small cross on the right (Questicus T.Window)
---------------------------------------------------------------------------
function LK.Window(name, w, h, title)
  LK.Source()
  local f = CreateFrame("Frame", name, UIParent)
  f:SetSize(w, h)
  f:SetPoint("CENTER")
  f:SetFrameStrata("DIALOG")
  if f.SetToplevel then f:SetToplevel(true) end
  f:SetClampedToScreen(true)
  f:EnableMouse(true)
  f:SetMovable(true)
  local sh = CreateFrame("Frame", nil, f)
  sh:SetPoint("TOPLEFT", -18, 18); sh:SetPoint("BOTTOMRIGHT", 18, -20)
  sh:SetFrameLevel(max(0, (f:GetFrameLevel() or 1) - 1))
  local st = sh:CreateTexture(nil, "BACKGROUND")
  st:SetAllPoints(); st:SetTexture(LM .. "glow"); st:SetVertexColor(0, 0, 0, 0.7)
  f.shadow = sh
  f.bg = LK.RFill(f, "bg", 8, nil, nil, nil, 0.97)
  LK.Border(f, "line", 8, 2)
  local outer = CreateFrame("Frame", nil, f)
  outer:SetPoint("TOPLEFT", -1, 1); outer:SetPoint("BOTTOMRIGHT", 1, -1)
  slices(outer, 1, "BORDER", 6, 9, 0):SetVertexColor(0, 0, 0, 1)
  f.outer = outer
  local bar = CreateFrame("Frame", nil, f)
  bar:SetPoint("TOPLEFT"); bar:SetPoint("TOPRIGHT"); bar:SetHeight(24)
  local cap = slices(bar, "fill", "ARTWORK", 0, 6, 2)
  function cap:Uses(k) return self.n > 0 and (k == "T" or k == "TL" or k == "TR") end
  cap:SetShown(true)
  local bt = bar:CreateTexture(nil, "ARTWORK")
  bt:SetTexture(WHITE)
  bt:SetPoint("BOTTOMRIGHT", -2, 0)
  local lay = cap.Layout
  function cap:Layout(force) lay(self, force); bt:SetPoint("TOPLEFT", 2, -2 - (self.rr or 0)) end
  cap:Layout(true)
  local acc = bar:CreateTexture(nil, "OVERLAY")
  acc:SetTexture(WHITE); acc:SetHeight(1)
  acc:SetPoint("BOTTOMLEFT", 2, 0); acc:SetPoint("BOTTOMRIGHT", -2, 0)
  LK.OnLook(bar, function()
    local c = LK.c
    local t1, t2 = c.head1 or c.bg2, c.head2 or c.bg
    for _, k in ipairs({ "TL", "T", "TR" }) do cap.p[k]:SetVertexColor(t1[1], t1[2], t1[3], 1) end
    bt:SetVertexColor(c.bg2[1], c.bg2[2], c.bg2[3], 1)
    if CreateColor and bt.SetGradient then
      pcall(bt.SetGradient, bt, "VERTICAL", CreateColor(t2[1], t2[2], t2[3], 1), CreateColor(t1[1], t1[2], t1[3], 1))
    end
    acc:SetVertexColor(c.line[1], c.line[2], c.line[3], c.line[4] or 1)
  end)
  f.cap, f.band = cap, bt
  f.title = LK.Text(bar, 13, "gold")
  f.title:SetPoint("LEFT", 12, 0)
  f.title:SetText(title or "")
  f.bar = bar
  bar:EnableMouse(true)
  bar:RegisterForDrag("LeftButton")
  bar:SetScript("OnDragStart", function() f:StartMoving() end)
  bar:SetScript("OnDragStop", function() f:StopMovingOrSizing() end)
  local close = CreateFrame("Button", nil, bar)
  close:SetSize(20, 20)
  close.icon = close:CreateTexture(nil, "ARTWORK")
  close.icon:SetSize(12, 12); close.icon:SetPoint("CENTER")
  close:SetPoint("RIGHT", -5, 0)
  local function closePic()
    -- (the file drawn for as many pixels as the cross has on the screen: sharp, never squeezed)
    local px = 12 / pixel(close)
    close.icon:SetTexture(LM .. (px <= 33 and "i_close_32" or px <= 66 and "i_close_64" or "i_close"))
  end
  closePic()
  LK.OnLook(close, function(s) closePic(); local c = col(s.hot and "gold" or "dim"); s.icon:SetVertexColor(c[1], c[2], c[3], 1) end)
  close:SetScript("OnEnter", function(s) s.hot = true; local c = col("gold"); s.icon:SetVertexColor(c[1], c[2], c[3], 1) end)
  close:SetScript("OnLeave", function(s) s.hot = false; local c = col("dim"); s.icon:SetVertexColor(c[1], c[2], c[3], 1) end)
  close:SetScript("OnClick", function() f:Hide() end)
  f.close = close
  f:SetScript("OnShow", function(self)
    LK.Measure(); closePic()
    if PlaySound and SOUNDKIT and SOUNDKIT.IG_CHARACTER_INFO_OPEN then PlaySound(SOUNDKIT.IG_CHARACTER_INFO_OPEN) end
  end)
  if name and UISpecialFrames then table.insert(UISpecialFrames, name) end
  return f
end

---------------------------------------------------------------------------
-- buttons
---------------------------------------------------------------------------
-- kind: nil = Questicus T.Button (panel fill, gold words, the border lights up under the mouse); "sel" = the picked one
-- of its board buttons (warmed fill, accent border)
function LK.Button(parent, text, w, h, kind)
  local b = CreateFrame("Button", nil, parent)
  b:SetSize(w or 90, h or 22)
  b.kind = kind
  b.bg = LK.RFill(b, "bg2")
  LK.Border(b, "line")
  b.label = LK.Text(b, 12, "gold")
  b.label:SetPoint("LEFT", 6, 0); b.label:SetPoint("RIGHT", -6, 0)   -- (long words end in "..." inside the button)
  b.label:SetJustifyH("CENTER")
  b.label:SetWordWrap(false)
  b.label:SetText(text or "")
  b.text = b.label
  local enabled = true
  function b:Paint()
    local hot = self.hot and enabled
    if self.kind == "board" or self.kind == "boardsel" then
      -- (Questicus' board buttons, K:Button: a darker fill, gold words always; the picked one warmed with an accent border)
      if self.kind == "boardsel" then LK.Recolor(self.bg, function() return LK.SelFill(0.14) end)
      else LK.Recolor(self.bg, function() return LK.Shade("bg2", 0.85, 1) end) end
      if hot or self.kind == "boardsel" then LK.SetBorderColor(self, "accent", 1) else LK.SetBorderColor(self, "line", function() return LK.EdgeAlpha(1) end) end
      LK.Color(self.label, enabled and "gold" or "dim")
      self:SetAlpha(enabled and 1 or 0.55)
      return
    elseif self.kind == "sel" then
      LK.Recolor(self.bg, function() return LK.SelFill(0.14) end)
      LK.SetBorderColor(self, "accent", 1)
    else
      LK.Recolor(self.bg, "bg2")
      if hot then LK.SetBorderColor(self, "accent", 1) else LK.SetBorderColor(self, "line", function() return LK.EdgeAlpha(1) end) end
    end
    LK.Color(self.label, not enabled and "dim" or (hot and "text") or "gold")
    self:SetAlpha(enabled and 1 or 0.55)
  end
  LK.OnLook(b, b.Paint)
  b:SetScript("OnEnter", function(s)
    s.hot = true; s:Paint()
    if s.tip then LK.ShowTip(s, s.tipTitle or s.tip, s.tipTitle and s.tip or nil, "ANCHOR_TOP") end
  end)
  b:SetScript("OnLeave", function(s) s.hot = false; s:Paint(); GameTooltip:Hide() end)
  function b:SetText(t) self.label:SetText(t or "") end
  function b:GetText() return self.label:GetText() end
  local nativeEnable = b.SetEnabled
  function b:SetEnabled(v) enabled = v and true or false; if nativeEnable then nativeEnable(self, enabled) end; self:Paint() end
  function b:IsEnabled() return enabled end
  function b:Enable() self:SetEnabled(true) end
  function b:Disable() self:SetEnabled(false) end
  function b:SetKind(k) self.kind = k; self:Paint() end
  return b
end

-- a row of mutually exclusive buttons (Questicus T.Segments): the picked one in the accent, darkened, its words white
function LK.Segments(parent, w, opts, get, set, h)
  local f = CreateFrame("Frame", nil, parent)
  local n = #opts
  local gap = 4
  local bw = (w - gap * (n - 1)) / n
  h = h or 24
  f:SetSize(w, h)
  f.btns = {}
  local function refresh()
    local v = get()
    for _, b in ipairs(f.btns) do
      local on = v == b.value
      if on then LK.Recolor(b.bg, function() return LK.Shade("accent", 0.45, 1) end) else LK.Recolor(b.bg, "bg2", 1) end
      if b.hot then LK.SetBorderColor(b, "accent", 1) else LK.SetBorderColor(b, "line", function() return LK.EdgeAlpha(1) end) end
      b.label.__ck = nil
      b.label:SetTextColor(on and 1 or 0.8, on and 1 or 0.82, on and 1 or 0.86)
    end
  end
  for i, o in ipairs(opts) do
    local b = CreateFrame("Button", nil, f)
    b:SetSize(bw, h)
    b:SetPoint("LEFT", (i - 1) * (bw + gap), 0)
    b.bg = LK.RFill(b, "bg2")
    LK.Border(b, "line")
    b.label = LK.Text(b, 12)
    b.label:SetPoint("CENTER"); b.label:SetJustifyH("CENTER"); b.label:SetWordWrap(false); b.label:SetWidth(bw - 6)
    b.label:SetText(o.text or "")
    b.value = o.value
    b:SetScript("OnClick", function() set(o.value); refresh() end)
    b:SetScript("OnEnter", function(s)
      s.hot = true; refresh()
      if o.tip then LK.ShowTip(s, o.tip, nil, "ANCHOR_TOP") end
    end)
    b:SetScript("OnLeave", function(s) s.hot = false; refresh(); GameTooltip:Hide() end)
    f.btns[i] = b
  end
  f.Sync, f.Refresh = refresh, refresh
  LK.OnLook(f, refresh)
  return f
end

-- a tick box (Questicus T.Check): a dark 14 px box, the tick a rounded square in the accent
function LK.Check(parent, text, get, set, tip)
  local b = CreateFrame("Button", nil, parent)
  b:SetSize(260, 20)
  local box = CreateFrame("Frame", nil, b)
  box:SetSize(14, 14); box:SetPoint("LEFT", 0, 0)
  LK.RFill(box, function() return LK.Shade("bg", 0.6, 1) end, 4)
  LK.Border(box, "line", 4)
  local tick = LK.RFill(box, "accent", 3, "OVERLAY", 0, 3)
  b.box, b.tick = box, tick
  b.label = LK.Text(b, 12)
  b.label:SetPoint("LEFT", box, "RIGHT", 8, 0)
  b.label:SetText(text or "")
  b.tip = tip
  local function fit()
    local tw = b.label:GetStringWidth()
    if type(tw) ~= "number" or isSecret(tw) then tw = 120 end
    b:SetWidth((text and text ~= "") and (22 + tw + 4) or 16)
  end
  fit()
  function b:Refresh() tick:SetShown(get() and true or false) end
  b:SetScript("OnClick", function(s)
    local v = not get()
    if PlaySound and SOUNDKIT and SOUNDKIT.IG_MAINMENU_OPTION_CHECKBOX_ON then
      PlaySound(v and SOUNDKIT.IG_MAINMENU_OPTION_CHECKBOX_ON or SOUNDKIT.IG_MAINMENU_OPTION_CHECKBOX_OFF)
    end
    set(v); s:Refresh()
  end)
  b:SetScript("OnEnter", function(s) if s.tip then LK.ShowTip(s, s.tipTitle or s.tip, s.tipTitle and s.tip or nil, "ANCHOR_RIGHT") end end)
  b:SetScript("OnLeave", function() GameTooltip:Hide() end)
  b:HookScript("OnShow", fit)
  b:Refresh()
  return b
end

-- a slider (Questicus T.Slider): a thin line, the game's slider knob, the value in gold beside it
function LK.Slider(parent, lo, hi, step, get, set, fmt, w)
  local f = CreateFrame("Frame", nil, parent)
  f:SetSize((w or 180) + 50, 20)
  fmt = fmt or function(v) return tostring(v) end
  local s = CreateFrame("Slider", nil, f)
  s:SetOrientation("HORIZONTAL")
  s:SetSize(w or 180, 16)
  s:SetPoint("LEFT", 0, 0)
  s:EnableMouse(true)
  local track = s:CreateTexture(nil, "BACKGROUND")
  track:SetTexture(WHITE)
  track:SetHeight(4)
  track:SetPoint("LEFT"); track:SetPoint("RIGHT")
  LK.OnLook(track, function(t) local c = LK.c.line; t:SetVertexColor(c[1], c[2], c[3], 0.9) end)
  s:SetThumbTexture("Interface\\Buttons\\UI-SliderBar-Button-Horizontal")
  local th = s.GetThumbTexture and s:GetThumbTexture()
  if th and th.SetSize then th:SetSize(22, 22) end
  s:SetMinMaxValues(lo, hi)
  s:SetValueStep(step)
  if s.SetObeyStepOnDrag then s:SetObeyStepOnDrag(true) end
  local v = LK.Text(f, 11, "gold")
  v:SetPoint("LEFT", s, "RIGHT", 8, 0)
  f.val = v
  local busy
  s:SetScript("OnValueChanged", function(_, val)
    if busy or type(val) ~= "number" then return end
    val = lo + floor((val - lo) / step + 0.5) * step
    if step >= 1 then val = floor(val + 0.5) end
    val = max(lo, min(hi, val))
    v:SetText(fmt(val))
    if math.abs((get() or 0) - val) > 0.0001 then set(val) end
  end)
  f.slider = s
  function f.Refresh()
    busy = true
    local cur = get() or lo
    s:SetValue(cur)
    busy = nil
    v:SetText(fmt(cur))
  end
  f.Refresh()
  return f
end

-- a colour swatch (Questicus T.Swatch): black rounded box, the colour inside, a thin border
function LK.Swatch(parent, label, w)
  local b = CreateFrame("Button", nil, parent)
  b:SetSize(w or 20, 20)
  b:RegisterForClicks("LeftButtonUp", "RightButtonUp")
  local box = CreateFrame("Frame", nil, b)
  box:SetSize(20, 20); box:SetPoint("LEFT", 0, 0)
  LK.RFill(box, { 0, 0, 0, 1 }, 4)
  b.color = slices(box, "fill", "ARTWORK", 0, 3, 2)
  LK.Border(box, "line", 4)
  b.label = LK.Text(b, 11)
  b.label:SetPoint("LEFT", box, "RIGHT", 6, 0)
  b.label:SetText(label or "")
  return b
end

-- a typing box (Questicus' search box / board inputs): dark rounded inside, thin border, its hint in soft text
function LK.Input(parent, w, h, hint)
  local e = CreateFrame("EditBox", nil, parent)
  e:SetSize(w or 120, h or 24)
  e:SetAutoFocus(false)
  LK.SetFont(e, LK.Font(), 12, "")
  e:SetTextInsets(6, 6, 0, 0)
  LK.RFill(e, function() return LK.Shade("bg", 0.6, 1) end, 6)
  LK.Border(e, "line", 6, nil, function() return LK.EdgeAlpha(1) end)
  LK.OnLook(e, function(s) local c = LK.c.text; s:SetTextColor(c[1], c[2], c[3]); LK.SetFont(s, LK.Font(), 12, "") end)
  if hint then
    e.ph = LK.Text(e, 12, "dim")
    e.ph:SetPoint("LEFT", 6, 0); e.ph:SetPoint("RIGHT", -6, 0); e.ph:SetWordWrap(false)
    e.ph:SetText(hint)
    local function upd(s) s.ph:SetShown((s:GetText() or "") == "" and not s:HasFocus()) end
    e:HookScript("OnTextChanged", upd)
    e:HookScript("OnEditFocusGained", upd)
    e:HookScript("OnEditFocusLost", upd)
  end
  return e
end

---------------------------------------------------------------------------
-- scroll bars (Questicus T.ScrollBar / T.Scrolls): a thin line with a thumb you drag; a click beside it takes the thumb
-- there; the wheel over it scrolls. 3 px to see, 5 under the mouse, accent coloured.
---------------------------------------------------------------------------
LK.BAR = 10
local function along(b)
  local cx, cy = GetCursorPosition()
  local s = b:GetEffectiveScale()
  local from = b:GetTop()
  if type(cx) ~= "number" or type(from) ~= "number" or type(s) ~= "number" or s <= 0 then return nil end
  return from - cy / s
end
local function barColor(b)
  local a, hot = LK.c.accent, b.grab or b.over
  b.thumb:SetVertexColor(a[1], a[2], a[3], hot and 1 or 0.6)
  b.track:SetVertexColor(1, 1, 1, hot and 0.14 or 0.07)
  b.thumb:SetWidth(hot and 5 or 3)
end
local function letGo(b) b.grab = false; b:SetScript("OnUpdate", nil); barColor(b) end
local function dragTo(b)
  if not b.grab then return end
  if IsMouseButtonDown and not IsMouseButtonDown("LeftButton") then letGo(b) return end
  local p = along(b)
  local way = (b.len or 0) - (b.size or 0)
  if not p or way <= 0 then return end
  local v = max(0, min(1, (p - b.grab) / way)) * b.room
  if math.abs(v - (b.pos or 0)) > 0.01 then b.o.set(v); b:Update() end
end
local function barUpdate(b)
  local o = b.o
  local pos, room, view = o.get()
  local len = (o.area:GetHeight() or 0)
  if not o.area:IsShown() then len = 0 end
  if type(len) ~= "number" or not room or room < 1 or not view or view <= 0 or len < 24 then
    if b.grab then letGo(b) end
    b:Hide()
    return
  end
  b.pos, b.room, b.len = max(0, min(room, pos or 0)), room, len
  b.size = min(len * 0.9, max(20, len * view / (view + room)))
  local at = (len - b.size) * b.pos / room
  b.thumb:ClearAllPoints()
  b.thumb:SetPoint("TOP", 0, -at); b.thumb:SetHeight(b.size)
  b.at = at
  b:SetFrameLevel((o.area:GetFrameLevel() or 1) + 12)
  barColor(b)
  b:Show()
end
function LK.ScrollBar(parent, o)
  local b = CreateFrame("Frame", nil, parent)
  b.o = o
  b.grab, b.over, b.size = false, false, false
  b:EnableMouse(true)
  if b.EnableMouseWheel then b:EnableMouseWheel(true) end
  b.track = b:CreateTexture(nil, "BACKGROUND"); b.track:SetTexture(WHITE)
  b.thumb = b:CreateTexture(nil, "ARTWORK"); b.thumb:SetTexture(WHITE)
  b.track:SetWidth(3); b.track:SetPoint("TOP"); b.track:SetPoint("BOTTOM")
  b.Update = barUpdate
  b:SetScript("OnMouseDown", function(s, btn)
    if btn ~= "LeftButton" or not s.size then return end
    local p = along(s)
    if not p then return end
    s.grab = p >= s.at and p <= s.at + s.size and p - s.at or s.size / 2
    s:SetScript("OnUpdate", dragTo)
    dragTo(s)
    barColor(s)
  end)
  b:SetScript("OnMouseUp", function(s, btn) if btn == "LeftButton" then letGo(s) end end)
  b:SetScript("OnHide", function(s) s.over = false; letGo(s) end)
  b:SetScript("OnEnter", function(s) s.over = true; barColor(s) end)
  b:SetScript("OnLeave", function(s) s.over = false; barColor(s) end)
  b:SetScript("OnMouseWheel", function(s, d) if s.o.wheel then s.o.wheel(d) end end)
  local x = (o.x or 0) - LK.BAR / 2
  b:SetWidth(LK.BAR)
  b:SetPoint("TOPLEFT", o.area, "TOPRIGHT", x, 0)
  b:SetPoint("BOTTOMLEFT", o.area, "BOTTOMRIGHT", x, 0)
  o.area:HookScript("OnHide", function() b:Hide() end)
  o.area:HookScript("OnShow", function() b:Update() end)
  LK.OnLook(b, function(s) if s:IsShown() then barColor(s) end end)
  b:Hide()
  return b
end
-- a plain scroll window: the wheel (step a notch) and the bar beside it (x = its middle, from the window's right edge)
function LK.Scrolls(sf, child, step, x)
  local function room() return max(0, (child:GetHeight() or 0) - (sf:GetHeight() or 0)) end
  function sf:ScrollTo(v) self:SetVerticalScroll(max(0, min(room(), v))); self.bar:Update() end
  local function wheel(d) sf:ScrollTo((sf:GetVerticalScroll() or 0) - d * step) end
  if sf.EnableMouseWheel then sf:EnableMouseWheel(true) end
  sf:SetScript("OnMouseWheel", function(_, d) wheel(d) end)
  sf.bar = LK.ScrollBar(sf:GetParent() or sf, { area = sf, x = x or 3, wheel = wheel, set = function(v) sf:ScrollTo(v) end,
    get = function() return sf:GetVerticalScroll() or 0, room(), sf:GetHeight() or 0 end })
  local function follow() sf.bar:Update() end
  sf:HookScript("OnVerticalScroll", follow)
  sf:HookScript("OnShow", follow)
  local function fit()
    if (sf:GetHeight() or 0) > 1 and (sf:GetVerticalScroll() or 0) > room() then sf:SetVerticalScroll(room()) end
    follow()
  end
  sf:HookScript("OnSizeChanged", fit)
  child:HookScript("OnSizeChanged", fit)
  return sf.bar
end

---------------------------------------------------------------------------
-- a menu (Questicus' step / language menus): a dark rounded box with a thin border, a line each, the row under the
-- mouse lit. items = { { text, func, checked, disabled, title, tip, keep }, ... }
---------------------------------------------------------------------------
local menu, blocker
function LK.CloseMenu() if menu then menu:Hide(); blocker:Hide() end end
function LK.Menu(anchor, items, minW)
  LK.Source()
  if not menu then
    blocker = CreateFrame("Frame", nil, UIParent)
    blocker:SetAllPoints(UIParent)
    blocker:SetFrameStrata("FULLSCREEN_DIALOG")
    blocker:EnableMouse(true)
    blocker:SetScript("OnMouseDown", function() LK.CloseMenu() end)
    blocker:Hide()
    menu = CreateFrame("Frame", "HealAssist_LookMenu", UIParent)
    menu:SetFrameStrata("FULLSCREEN_DIALOG")
    menu:SetClampedToScreen(true)
    menu:EnableMouse(true)
    LK.RFill(menu, "bg", 6, nil, nil, nil, 0.98)
    LK.Border(menu, "line", 6)
    menu.rows = {}
    menu:SetScript("OnHide", function() if blocker then blocker:Hide() end; menu.owner = nil end)
    -- (Escape closes the menu alone, never the window under it as well)
    menu:EnableKeyboard(true)
    menu:SetScript("OnKeyDown", function(self, key)
      if not (InCombatLockdown and InCombatLockdown()) and self.SetPropagateKeyboardInput then self:SetPropagateKeyboardInput(key ~= "ESCAPE") end
      if key == "ESCAPE" then LK.CloseMenu() end
    end)
  end
  -- (in a fight the keys can't be passed on: no keyboard then, or the menu would eat movement)
  local fight = InCombatLockdown and InCombatLockdown()
  menu:EnableKeyboard(not fight)
  -- r66 (HealAssist): keys pass on from the start (only Escape is kept, in OnKeyDown): a menu still open when a
  -- fight starts can't be switched over any more and ate the movement keys
  if not fight and menu.SetPropagateKeyboardInput then menu:SetPropagateKeyboardInput(true) end
  for _, r in ipairs(menu.rows) do r:Hide() end
  local w = max(minW or 0, 140)
  local y = -4
  for i, it in ipairs(items) do
    local r = menu.rows[i]
    if not r then
      r = CreateFrame("Button", nil, menu)
      r:SetHeight(20)
      r.hl = LK.Glow(r, 0.06, 4)
      r.t = LK.Text(r, 12)
      r.t:SetPoint("LEFT", 6, 0); r.t:SetPoint("RIGHT", -6, 0); r.t:SetWordWrap(false)
      menu.rows[i] = r
    end
    r:ClearAllPoints()
    r:SetPoint("TOPLEFT", 6, y); r:SetPoint("RIGHT", menu, "RIGHT", -6, 0)
    local function show()
      local txt = it.text or ""
      if it.title then LK.Size(r.t, 11); LK.Color(r.t, "gold")
      else
        LK.Size(r.t, 12)
        if it.disabled then LK.Color(r.t, "dim", 0.6)
        elseif it.checked then LK.Color(r.t, "gold")
        else LK.Color(r.t, "text") end
        if it.keep then txt = (it.checked and "|cff" .. LK.Hex("accent") .. "x|r  " or "    ") .. txt end
      end
      r.t:SetText(txt)
    end
    show()
    r.hl:SetShown(not it.title and not it.disabled)
    r:EnableMouse(not it.title)
    r:SetScript("OnEnter", it.tip and function(s) LK.ShowTip(s, it.text, type(it.tip) == "function" and it.tip() or it.tip, "ANCHOR_RIGHT") end or nil)
    r:SetScript("OnLeave", it.tip and function() GameTooltip:Hide() end or nil)
    r:SetScript("OnClick", function()
      if it.disabled or it.title then return end
      if it.keep then
        if it.func then it.func() end
        it.checked = not it.checked
        show()
        return
      end
      LK.CloseMenu()
      if it.func then it.func() end
    end)
    r:Show()
    -- r66 (HealAssist): the text's full width (the row's string is bounded by the old menu width, so
    -- GetStringWidth could never ask for more); GetStringWidth where the client has no unbounded one
    local tw = r.t.GetUnboundedStringWidth and r.t:GetUnboundedStringWidth() or r.t:GetStringWidth()
    if type(tw) == "number" and not isSecret(tw) and tw + 24 > w then w = max(w, min(380, floor(tw + 24))) end
    y = y - 22
  end
  menu:SetSize(w + 12, -y + 4)
  menu:ClearAllPoints()
  if anchor then menu:SetPoint("TOPLEFT", anchor, "BOTTOMLEFT", 0, -2)
  else
    local x, yy = GetCursorPosition()
    local s = UIParent:GetEffectiveScale() or 1
    menu:SetPoint("TOPLEFT", UIParent, "BOTTOMLEFT", (x or 0) / s - 4, (yy or 0) / s + 4)
  end
  blocker:Show()
  menu:Show()
  if menu.SetFrameLevel then menu:SetFrameLevel((blocker:GetFrameLevel() or 1) + 10) end
  menu:Raise()
  return menu
end

---------------------------------------------------------------------------
-- LK.UI: the calls HealAssist's windows make (the same as UI.lua's), drawn with the kit above
---------------------------------------------------------------------------
local U = {}
LK.UI = U
local function base() return T.UI end
U.fonts = setmetatable({}, { __index = function(_, k) local b = base(); return b and b.fonts and b.fonts[k] end })
function U:FontList() local b = base(); if b and b.FontList then return b:FontList() end return {} end
-- the look as a theme table (U:Theme stays UI.lua's - see the end - so this one has its own name)
function U:LookTheme()
  local c = LK.c
  return { gold = c.gold, text = c.text, muted = c.dim, dim = c.dim, edge = c.line, line = c.line, panel = c.bg2, panel2 = c.bg2,
    bg = c.bg, field = LK.Shade("bg", 0.6, 1), live = c.good, accent = c.accent, ribbon = LK.Shade("accent", 0.45, 1),
    head1 = c.head1, head2 = c.head2 }
end
function U:Skin(obj, fn) LK.OnLook(obj, function(o) fn(o, U:LookTheme()) end); return obj end
function U:Tip(frame, title, lines) LK.Tip(frame, title, lines, "ANCHOR_RIGHT") end
-- sizes: small 11, normal 12, large / title 18 in the accent (Questicus' page titles, K:Head), muted 11 soft
local SIZES = { small = { 11, "text" }, normal = { 12, "text" }, large = { 18, "accent" }, title = { 18, "accent" }, muted = { 11, "dim" } }
function U:Text(parent, text, size, justify)
  LK.Source()
  local s = SIZES[size] or SIZES.normal
  local fs = LK.Text(parent, s[1], s[2])
  fs:SetJustifyH(justify or "LEFT")
  fs:SetText(text or "")
  return fs
end
function U:Header(parent, text) return U:Text(parent, text, "large") end
local function clickSound() if PlaySound and SOUNDKIT and SOUNDKIT.U_CHAT_SCROLL_BUTTON then PlaySound(SOUNDKIT.U_CHAT_SCROLL_BUTTON) end end
local function button(parent, text, w, h, onClick, tip, kind)
  LK.Source()
  local b = LK.Button(parent, text, w or 100, h or 24, kind)
  b:RegisterForClicks("LeftButtonUp", "RightButtonUp")
  b:SetScript("OnClick", function(self, btn) clickSound(); GameTooltip:Hide(); if onClick then onClick(self, btn) end end)
  if tip then b.tipTitle, b.tip = text, tip end
  return b
end
function U:Button(parent, text, w, h, onClick, tip) return button(parent, text, w, h, onClick, tip) end
function U:PrimaryButton(parent, text, w, h, onClick, tip) return button(parent, text, w, h, onClick, tip, "sel") end
function U:Check(parent, label, checked, onChange, tip)
  LK.Source()
  local state = checked and true or false
  local b = LK.Check(parent, label, function() return state end, function(v) state = v; if onChange then onChange(v) end end, tip)
  if tip and label and label ~= "" then b.tipTitle = label end
  function b:SetChecked(v) state = v and true or false; self:Refresh() end
  function b:GetChecked() return state end
  return b
end
function U:Slider(parent, w, label, lo, hi, step, value, onChange, fmt)
  LK.Source()
  local f = CreateFrame("Frame", nil, parent)
  f:SetSize(w, 22)
  f.label = LK.Text(f, 12); f.label:SetPoint("LEFT", 0, 0); f.label:SetWidth(124); f.label:SetJustifyH("LEFT")
  if f.label.SetMaxLines then f.label:SetMaxLines(2) end
  f.label:SetText(label or "")
  local cur = value or lo
  f.quiet = false
  local sl = LK.Slider(f, lo, hi, step or 1, function() return cur end, function(v) cur = v; if not f.quiet and onChange then onChange(v) end end,
    function(v) return fmt and fmt(v) or tostring(floor(v + 0.5)) end, max(60, w - 130 - 52))
  sl:SetPoint("LEFT", 130, 0)
  f.slider, f.val, f.inner = sl.slider, sl.val, sl
  function f:SetValue(v) cur = v or lo; self.quiet = true; sl.Refresh(); self.quiet = false end
  function f:GetValue() return cur end
  return f
end
function U:Edit(parent, w, h, placeholder, onEnter, numeric)
  LK.Source()
  local e = LK.Input(parent, w, h, placeholder)
  if numeric and e.SetNumeric then e:SetNumeric(true) end
  e:SetScript("OnEscapePressed", function(self) self:ClearFocus() end)
  e:SetScript("OnEnterPressed", function(self) self:ClearFocus(); if onEnter then onEnter(self, self:GetText()) end end)
  return e
end
function U:Menu(anchor, items) return LK.Menu(anchor, items) end
function U:CloseMenu() LK.CloseMenu() end
-- a dropdown: Questicus' pick button (its words and a "v"), the menu under it
function U:Dropdown(parent, w, options, selected, onSelect)
  LK.Source()
  w = w or 140
  local d = button(parent, "", w, 24)
  d.label:ClearAllPoints(); d.label:SetPoint("LEFT", 8, 0); d.label:SetPoint("RIGHT", -18, 0); d.label:SetJustifyH("LEFT")
  d.chev = LK.Text(d, 11, "dim"); d.chev:SetPoint("RIGHT", -8, 0); d.chev:SetText("v")
  d.options = options
  function d:GetOptions() return type(self.options) == "function" and self.options() or self.options end
  function d:SetValue(v)
    self.value = v
    for _, o in ipairs(self:GetOptions() or {}) do
      local val, txt = o, o
      if type(o) == "table" then val, txt = o.value, o.text end
      if val == v then self.label:SetText(txt) return end
    end
    self.label:SetText(v ~= nil and tostring(v) or "")
  end
  d:SetScript("OnClick", function(self)
    GameTooltip:Hide()
    if not self:IsEnabled() then return end
    if menu and menu:IsShown() and menu.owner == self then LK.CloseMenu() return end
    clickSound()
    local items = {}
    for _, o in ipairs(self:GetOptions() or {}) do
      local val, txt = o, o
      if type(o) == "table" then val, txt = o.value, o.text end
      items[#items + 1] = { text = txt, checked = (val == self.value), func = function() self:SetValue(val); if onSelect then onSelect(val, txt) end end }
    end
    local m = LK.Menu(self, items, w - 12)
    m.owner = self
  end)
  d:SetValue(selected)
  return d
end
-- a scroll window with Questicus' thin bar: returns the scroll frame and what scrolls in it
function U:Scroll(parent, w, h)
  local sf = CreateFrame("ScrollFrame", nil, parent)
  sf:SetSize(w - 24, h)
  local child = CreateFrame("Frame", nil, sf)
  child:SetSize(w - 24, 10)
  sf:SetScrollChild(child)
  sf.child = child
  LK.Scrolls(sf, child, 40, 10)
  return sf, child
end
function U:Window(name, title, w, h) return LK.Window(name, w, h, title) end
function U:Panel(parent, w, h, kind)
  local f = CreateFrame("Frame", nil, parent)
  if w then f:SetSize(w, h) end
  return LK.Panel(f, kind or "card")
end

-- the small windows: are you sure, a name to type, a code to copy
local confirmWin
function U:Confirm(text, onYes, yesText)
  if not confirmWin then
    confirmWin = LK.Window("HealAssist_Confirm2", 380, 160, "HealAssist")
    confirmWin:SetFrameStrata("FULLSCREEN_DIALOG")
    confirmWin.msg = LK.Text(confirmWin, 12)
    confirmWin.msg:SetJustifyH("CENTER")
    confirmWin.msg:SetPoint("TOP", 0, -44); confirmWin.msg:SetWidth(340)
    confirmWin.yes = button(confirmWin, "Yes", 120, 24, nil, nil, "sel")
    confirmWin.no = button(confirmWin, "Cancel", 120, 24, function() confirmWin:Hide() end)
    confirmWin.no:SetPoint("BOTTOMLEFT", confirmWin, "BOTTOM", 6, 16)
    confirmWin:EnableKeyboard(true)
    confirmWin:SetScript("OnKeyDown", function(self, key)
      local mine = key == "ENTER" or key == "NUMPADENTER" or key == "ESCAPE"
      if not (InCombatLockdown and InCombatLockdown()) and self.SetPropagateKeyboardInput then self:SetPropagateKeyboardInput(not mine) end
      if key == "ENTER" or key == "NUMPADENTER" then self.yes:Click()
      elseif key == "ESCAPE" then self:Hide() end
    end)
  end
  local focus = GetCurrentKeyBoardFocus and GetCurrentKeyBoardFocus()
  if focus and focus.ClearFocus then focus:ClearFocus() end
  confirmWin.msg:SetText(text)
  confirmWin:SetHeight(max(150, (confirmWin.msg:GetStringHeight() or 30) + 110))
  confirmWin.yes:SetText(yesText or "Yes")
  confirmWin.yes:SetScript("OnClick", function() confirmWin:Hide(); if onYes then onYes() end end)
  confirmWin.no:Show()
  confirmWin.yes:ClearAllPoints(); confirmWin.yes:SetPoint("BOTTOMRIGHT", confirmWin, "BOTTOM", -6, 16)
  -- (in a fight the keys can't be passed on: no keyboard then, or it would eat movement)
  local fight = InCombatLockdown and InCombatLockdown()
  confirmWin:EnableKeyboard(not fight)
  if not fight and confirmWin.SetPropagateKeyboardInput then confirmWin:SetPropagateKeyboardInput(true) end   -- r66: (as the menu)
  -- open where the mouse is (Yes right under the cursor), kept on screen
  local scale = confirmWin:GetEffectiveScale() or 1
  local cx, cy = GetCursorPosition()
  cx, cy = (cx or 0) / scale, (cy or 0) / scale
  local w, h = confirmWin:GetWidth() or 380, confirmWin:GetHeight() or 160
  local sw = (UIParent:GetWidth() or 1920) * (UIParent:GetEffectiveScale() or 1) / scale
  local sh = (UIParent:GetHeight() or 1080) * (UIParent:GetEffectiveScale() or 1) / scale
  local left = max(4, min(sw - w - 4, cx - w / 2 + 64))
  local bottom = max(4, min(sh - h - 4, cy - 28))
  confirmWin:ClearAllPoints(); confirmWin:SetPoint("BOTTOMLEFT", UIParent, "BOTTOMLEFT", left, bottom)
  confirmWin:Show(); confirmWin:Raise()
end
function U:Alert(text)
  U:Confirm(text, nil, "OK")
  confirmWin.no:Hide()
  confirmWin.yes:ClearAllPoints(); confirmWin.yes:SetPoint("BOTTOM", confirmWin, "BOTTOM", 0, 16)
end
local promptWin
function U:Prompt(text, default, onOk)
  if not promptWin then
    promptWin = LK.Window("HealAssist_Prompt2", 400, 170, "HealAssist")
    promptWin:SetFrameStrata("FULLSCREEN_DIALOG")
    promptWin.msg = LK.Text(promptWin, 12)
    promptWin.msg:SetJustifyH("CENTER")
    promptWin.msg:SetPoint("TOP", 0, -42); promptWin.msg:SetWidth(360)
    promptWin.edit = U:Edit(promptWin, 340, 24)
    promptWin.ok = button(promptWin, "Okay", 120, 24, nil, nil, "sel")
    promptWin.ok:SetPoint("BOTTOMRIGHT", promptWin, "BOTTOM", -6, 16)
    promptWin.no = button(promptWin, "Cancel", 120, 24, function() promptWin:Hide() end)
    promptWin.no:SetPoint("BOTTOMLEFT", promptWin, "BOTTOM", 6, 16)
  end
  promptWin.msg:SetText(text)
  local mh = promptWin.msg:GetStringHeight() or 16
  promptWin:SetHeight(max(160, mh + 130))
  promptWin.edit:ClearAllPoints(); promptWin.edit:SetPoint("TOP", promptWin.msg, "BOTTOM", 0, -14)
  promptWin.edit:SetText(default or "")
  local function ok() promptWin:Hide(); onOk(S.Trim(promptWin.edit:GetText() or "")) end
  promptWin.ok:SetScript("OnClick", ok)
  promptWin.edit:SetScript("OnEnterPressed", ok)
  promptWin:Show(); promptWin:Raise()
  promptWin.edit:SetFocus(); promptWin.edit:HighlightText()
end
-- r66 (HealAssist, user-approved): a fight starting closes an open menu and the are-you-sure / name boxes
-- (they'd stay over the screen through the fight; a closed box does nothing, as Cancel)
do
  local ev = CreateFrame("Frame")
  if ev.RegisterEvent then
    pcall(ev.RegisterEvent, ev, "PLAYER_REGEN_DISABLED")
    ev:SetScript("OnEvent", function()
      LK.CloseMenu()
      if confirmWin and confirmWin:IsShown() then confirmWin:Hide() end
      if promptWin and promptWin:IsShown() then promptWin:Hide() end
    end)
  end
end
local copyWin
function U:CopyBox(title, text, onImport)
  if not copyWin then
    copyWin = LK.Window("HealAssist_Copy2", 640, 440, "HealAssist")
    copyWin:SetFrameStrata("FULLSCREEN_DIALOG")
    local inset = CreateFrame("Frame", nil, copyWin)
    inset:SetPoint("TOPLEFT", 16, -40); inset:SetPoint("BOTTOMRIGHT", -16, 52)
    LK.Panel(inset, "inset")
    local sf = CreateFrame("ScrollFrame", nil, inset)
    sf:SetPoint("TOPLEFT", 8, -8); sf:SetPoint("BOTTOMRIGHT", -18, 8)
    local eb = CreateFrame("EditBox", nil, sf)
    eb:SetMultiLine(true); LK.SetFont(eb, LK.Font(), 11, ""); eb:SetWidth(580); eb:SetAutoFocus(false)
    LK.OnLook(eb, function(s) local c = LK.c.text; s:SetTextColor(c[1], c[2], c[3]) end)
    eb:SetScript("OnEscapePressed", function() copyWin:Hide() end)
    sf:SetScrollChild(eb)
    LK.Scrolls(sf, eb, 40, 10)
    eb:SetScript("OnCursorChanged", function(_, _, y, _, h)
      local top, view = sf:GetVerticalScroll() or 0, sf:GetHeight() or 0
      y = -(y or 0)
      if y < top then sf:ScrollTo(y) elseif y + (h or 12) > top + view then sf:ScrollTo(y + (h or 12) - view) end
    end)
    copyWin.edit = eb
    copyWin.hint = LK.Text(copyWin, 11, "dim")
    copyWin.hint:SetPoint("BOTTOMLEFT", 20, 22)
    copyWin.import = button(copyWin, "Import", 120, 24, nil, nil, "sel")
    copyWin.import:SetPoint("BOTTOMRIGHT", -20, 16)
  end
  copyWin.title:SetText(title)
  copyWin.edit:SetText(text or "")
  copyWin.import:SetShown(onImport ~= nil)
  copyWin.import:SetScript("OnClick", function() if onImport then onImport(copyWin.edit:GetText()); copyWin:Hide() end end)
  copyWin.hint:SetText(onImport and "Paste the code above, then press Import." or "Ctrl+A then Ctrl+C to copy it.")
  copyWin:Show(); copyWin:Raise()
  copyWin.edit:SetFocus(); if not onImport then copyWin.edit:HighlightText() end
end

---------------------------------------------------------------------------
-- HealAssist's own pieces on top of the kit
---------------------------------------------------------------------------
-- the healing frames keep their colours (UI.lua's theme); the menus are drawn by the kit
function U:Theme() local b = base(); if b and b.Theme then return b:Theme() end return {} end
-- a window: Questicus' window, with HealAssist's small buttons in the title band (left of the cross)
function U:Window(name, title, w, h)
  local f = LK.Window(name, w, h, title)
  f.headBtns = { f.close }
  function f:HeaderButton(icon, tipTitle, tipText, onClick)
    local b = CreateFrame("Button", nil, self.bar)
    b:SetSize(20, 20)
    b.icon = b:CreateTexture(nil, "ARTWORK"); b.icon:SetSize(13, 13); b.icon:SetPoint("CENTER")
    local bu = base()
    b.icon:SetTexture((bu and bu.ICON and bu.ICON[icon]) or ("Interface\\AddOns\\HealAssist\\Media\\UI\\i_" .. tostring(icon)))
    b:SetPoint("RIGHT", self.headBtns[#self.headBtns], "LEFT", -2, 0)
    b.tipTitle, b.tipText = tipTitle, tipText
    LK.OnLook(b, function(s) local c = col(s.hot and "gold" or "dim"); s.icon:SetVertexColor(c[1], c[2], c[3], 1) end)
    b:SetScript("OnEnter", function(s)
      s.hot = true; local c = col("gold"); s.icon:SetVertexColor(c[1], c[2], c[3], 1)
      if s.tipTitle then LK.ShowTip(s, s.tipTitle, s.tipText and { s.tipText } or nil, "ANCHOR_BOTTOM") end
    end)
    b:SetScript("OnLeave", function(s) s.hot = false; local c = col("dim"); s.icon:SetVertexColor(c[1], c[2], c[3], 1); GameTooltip:Hide() end)
    b:SetScript("OnClick", function(s, btn) if onClick then onClick(s, btn) end end)
    self.headBtns[#self.headBtns + 1] = b
    return b
  end
  return f
end
-- the sections down the left of a window (Questicus' big-window nav rows: the picked one on a warmed bar with a 2 px
-- accent mark, its words bright; the others soft). Same calls as UI:SubTabs (Select, current, buttons).
function U:NavTabs(parent, names, onSelect, w, top)
  local nav = CreateFrame("Frame", nil, parent)
  nav:SetWidth(w)
  LK.Panel(nav, "panel")
  nav.buttons = {}
  for i, n in ipairs(names) do
    local b = CreateFrame("Button", nil, nav)
    b:SetSize(w - 8, 28)
    b:SetPoint("TOPLEFT", 4, -(top or 6) - (i - 1) * 31)
    b.sel = LK.RFill(b, function() return LK.SelFill(0.12) end, 4, "BACKGROUND", 0, 1)
    b.mark = b:CreateTexture(nil, "BORDER"); b.mark:SetTexture(WHITE)
    b.mark:SetPoint("TOPLEFT", 1, -6); b.mark:SetPoint("BOTTOMLEFT", 1, 6); b.mark:SetWidth(2)
    b.hl = LK.Glow(b, 0.06, 4, 1)
    b.label = LK.Text(b, 13); b.label:SetPoint("LEFT", 12, 0); b.label:SetText(n)
    function b:Sync(on)
      if on ~= nil then self.on = on end
      self.sel:SetShown(self.on and true or false)
      local a = LK.c.accent
      self.mark:SetVertexColor(a[1], a[2], a[3], self.on and 1 or 0)
      LK.Color(self.label, (self.on or self.hot) and "text" or "dim")
    end
    LK.OnLook(b, function(s) s:Sync() end)
    b:SetScript("OnEnter", function(s) s.hot = true; s:Sync() end)
    b:SetScript("OnLeave", function(s) s.hot = false; s:Sync() end)
    b:SetScript("OnClick", function()
      if PlaySound and SOUNDKIT and SOUNDKIT.IG_CHARACTER_INFO_TAB then PlaySound(SOUNDKIT.IG_CHARACTER_INFO_TAB) end
      nav:Select(i)
    end)
    nav.buttons[i] = b
  end
  function nav:Select(i)
    self.current = i
    for j, b in ipairs(self.buttons) do b:Sync(j == i) end
    onSelect(i)
  end
  return nav
end
-- a dark box behind a list or a picture (Questicus' inset), and a floating list (its menu look)
function U:Inset(f) return LK.Panel(f, "inset") end
function U:Popup(f) LK.RFill(f, "bg", 6, "BACKGROUND", 0, nil, 0.98); LK.Border(f, "line", 6); return f end
U.LK = LK
S.HALook = LK
-- everything else (icons, art, fonts, themes, tables...) from UI.lua
setmetatable(U, { __index = function(_, k) local b = base(); return b and b[k] end })
S.UIBase = T.UI
S.UI = U
