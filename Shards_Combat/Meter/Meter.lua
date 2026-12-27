local ns = Shards -- the core's namespace (this file is part of a load-on-demand pack)

-- Meter: our own damage meter window on the game's C_DamageMeter data
-- (board "Damage meter · design · round 1").
--   line    one line: meter type, fight timer, your result
--   open    rows rise out of the line, one per player, the window growing
--           upward; the line stays put as its bottom edge
-- Opens by itself when a fight starts; after the fight it fades (eye off)
-- and later sinks back into the line, by the shared idle rules
-- (Core/Fade.lua); opened by hand it stays. Moves with Edit Mode.
--
-- Secret values: in combat the game returns the numbers as secrets. They go
-- straight into bars and text (StatusBar:SetValue, SetFormattedText); no Lua
-- maths or comparisons on them. We trust the game's order in combat and
-- only sort, take percentages or report once the numbers are plain again.

local Theme = ns.Theme
local Utils = ns.Utils
local IsSecret = ns.Compat.IsSecret
local Plain = ns.Compat.Plain

local POINTS = {
  -- the chat's padding from the screen, mirrored: its panel sits 8 from the
  -- side and 14 from the bottom (text area at 24 / 60, panel 16 / 46 around it)
  desktop = { "BOTTOMRIGHT", "BOTTOMRIGHT", -8, 14 },
  handheld = { "BOTTOMRIGHT", "BOTTOMRIGHT", -8, 8 },
}

local LINE_H = 32
local GAP = 2
local PAD = 8           -- above the top row and between the rows and the line
local INSET = 10        -- rows from the window's sides
local STAGGER = 0.03    -- between rows rising / sinking
local MEDIA = [[Interface\AddOns\Shards\Media\Textures\]]

local abbreviate = AbbreviateNumbers

-- meter types shown, in wheel order; the Enum numbers are the fallback
local function enum(name, fallback)
  return Enum and Enum.DamageMeterType and Enum.DamageMeterType[name] or fallback
end
local TYPES = {
  { key = "damage", label = "Damage", type = enum("DamageDone", 0), rate = true },
  { key = "healing", label = "Healing", type = enum("HealingDone", 2), rate = true },
  { key = "absorbs", label = "Absorbs", type = enum("Absorbs", 4), rate = true },
  { key = "taken", label = "Taken", type = enum("DamageTaken", 7), rate = true, harm = true },
  { key = "avoidable", label = "Avoidable", type = enum("AvoidableDamageTaken", 8), rate = true, harm = true },
  { key = "interrupts", label = "Interrupts", type = enum("Interrupts", 5) },
  { key = "dispels", label = "Dispels", type = enum("Dispels", 6) },
}
local TYPE_BY_KEY = {}
for i, t in ipairs(TYPES) do t.index = i; TYPE_BY_KEY[t.key] = t end

local function sessionType(key)
  local e = Enum and Enum.DamageMeterSessionType
  if key == "overall" then return e and e.Overall or 0 end
  return e and e.Current or 1
end

--------------------------------------------------------------------------
-- Settings
--------------------------------------------------------------------------

local function typeOptions()
  local list = {}
  for _, t in ipairs(TYPES) do list[#list + 1] = { t.key, t.label } end
  return list
end

local FADE_SOURCE, FADE_OPACITY = ns.Fade.Rows({
  desc = "How faint the meter gets a while after a fight.",
  enable = function(m) return m.db.fadeIdle ~= false end })

-- The game's own switch for its meter (Options > Advanced). It is one switch for both: off
-- there, ours is off too, and the other way round.
local SWITCH = "damageMeterEnabled"
local function isOn() return not ns.CVars:Exists(SWITCH) or ns.CVars:GetBool(SWITCH) end
local function hasCVar(name) return function() return ns.CVars:Exists(name) end end

local IDLE = ns.Fade.IdleRow({ what = "The meter", back = "in a fight or when you point at it" })
IDLE.enable = isOn

local settings = {
  { section = "Behaviour", desc = "The meter is one line that rises into a window. Move it in Edit Mode." },
  { key = "gameMeter", pad = "shared", type = "toggle", cvar = SWITCH, show = hasCVar(SWITCH), label = "Show the damage meter",
    desc = "The same switch as in the game's own options: changed there, it changes here." },
  { key = "display", pad = "own", type = "choice", default = "expand", enable = isOn, label = "How it shows",
    desc = "Only in combat: hidden until a fight. Opens in combat: one line that rises for a fight and folds back a while after. One line, or Open: always so.",
    options = { { "combat", "Only in combat" }, { "expand", "Opens in combat" }, { "line", "One line" }, { "open", "Open" } } },
  IDLE,
  { key = "newInstance", pad = "shared", type = "toggle", cvar = "damageMeterResetOnNewInstance", enable = isOn,
    show = hasCVar("damageMeterResetOnNewInstance"), label = "Start over in a new instance",
    desc = "The game clears the meter when you enter a new dungeon or raid. Its own option too." },

  { section = "Numbers", pad = "follow" },
  { key = "meterType", type = "select", default = "damage", label = "Meter type",
    desc = "What the rows count. Click the chip on the line or scroll over it to switch.", options = typeOptions },
  { key = "session", type = "choice", default = "current", label = "Fight",
    desc = "The last fight, or every fight since the last reset. Right-click the line to switch.",
    options = { { "current", "This fight" }, { "overall", "Overall" } } },
  { key = "second", type = "choice", default = "rate", label = "Second number",
    desc = "Next to each total: per second, the share of the group, or nothing.",
    options = { { "rate", "Per second" }, { "percent", "Percent" }, { "none", "None" } } },
  { key = "showMe", type = "toggle", default = true, label = "Always show me",
    desc = "Your row stays in view, under a line, when you are below the visible rows." },

  { section = "Size and look", layout = "meter" },
  { key = "rows", type = "range", min = 3, max = 20, step = 1, label = "Rows", desc = "Players shown at once; the wheel scrolls the rest." },
  { key = "width", type = "range", min = 240, max = 520, step = 10, unit = "px", label = "Width" },
  { key = "rowHeight", type = "range", min = 18, max = 40, step = 1, unit = "px", label = "Row height" },
  ns.Fade.OpacityRow({ desc = "The panel behind the line and the rows." }),
  FADE_SOURCE, FADE_OPACITY,

  { section = "Blizzard's meter", pad = "follow" },
  { key = "hideBlizzard", type = "toggle", default = true, reload = true, label = "Hide the game's meter",
    desc = "The game's own damage meter windows stay hidden while this one is on." },
}

local M = ns:NewModule("Meter", {
  settings = settings,
  presets = {
    -- the loot window's proportions: 330 wide, 32 px line
    desktop = { width = 330, rowHeight = 26, rows = 8 },
    handheld = { width = 252, rowHeight = 22, rows = 5 },
  },
})

--------------------------------------------------------------------------
-- Small helpers
--------------------------------------------------------------------------

-- M.fakeSecret (the simulator's "secret" scenario): plain numbers are handled
-- as if the game had made them secret, to exercise the in-combat code path
local function secret(v) return M.fakeSecret or IsSecret(v) end
local function num(v) if secret(v) then return nil end return v end

-- One number style, in and out of combat: whole numbers below 1000 (73, not
-- 73.91234), then 2.5K, 25.3K, 253K, 2.5M, 2.5B. The game's AbbreviateNumbers
-- (a C function since 12.0, fine with secret values) takes these breakpoints,
-- largest first: shown = floor(value / significandDivisor) / fractionDivisor.
-- The 0 breakpoint is what rounds small values down to whole numbers.
local BREAKPOINTS = {
  { breakpoint = 1e9, abbreviation = "B", significandDivisor = 1e8, fractionDivisor = 10, abbreviationIsGlobal = false },
  { breakpoint = 1e6, abbreviation = "M", significandDivisor = 1e5, fractionDivisor = 10, abbreviationIsGlobal = false },
  { breakpoint = 1e5, abbreviation = "K", significandDivisor = 1e3, fractionDivisor = 1, abbreviationIsGlobal = false },
  { breakpoint = 1e3, abbreviation = "K", significandDivisor = 100, fractionDivisor = 10, abbreviationIsGlobal = false },
  { breakpoint = 0, abbreviation = "", significandDivisor = 1, fractionDivisor = 1, abbreviationIsGlobal = false },
}
local ABBREV_OPTIONS = { breakpointData = BREAKPOINTS }

-- the same rules in Lua, for plain numbers
local function short(v)
  for _, b in ipairs(BREAKPOINTS) do
    if v >= b.breakpoint then
      local shown = math.floor(v / b.significandDivisor) / b.fractionDivisor
      if shown == math.floor(shown) then return ("%d%s"):format(shown, b.abbreviation) end
      return ("%.1f%s"):format(shown, b.abbreviation)
    end
  end
  return tostring(math.floor(v))
end

-- a number into a font string: plain numbers through short(), secret ones
-- through the game's shortener with our breakpoints; if this client's
-- shortener takes no options, a whole number ("%.0f") at least never runs long
-- does this client's shortener follow our breakpoints? (tested once, on plain numbers)
local abbreviateOK
local function canAbbreviate()
  if abbreviateOK == nil then
    local ok, a, b = pcall(function()
      return abbreviate(73.91, ABBREV_OPTIONS), abbreviate(2534, ABBREV_OPTIONS)
    end)
    abbreviateOK = ok and a == "73" and b == "2.5K" or false
  end
  return abbreviateOK
end
M.CanAbbreviate = canAbbreviate

local function setNumber(fs, v, fmt, ...)
  fmt = fmt or "%s"
  if secret(v) then
    local ok = abbreviate and canAbbreviate() and pcall(function(...) fs:SetFormattedText(fmt, abbreviate(v, ABBREV_OPTIONS), ...) end, ...)
    if not ok then ok = pcall(fs.SetFormattedText, fs, (fmt:gsub("%%s", "%%.0f", 1)), v, ...) end
    if not ok then fs:SetText("") end
    return
  end
  if type(v) ~= "number" then fs:SetText("") return end
  fs:SetFormattedText(fmt, short(v), ...)
end

local function clock(seconds)
  seconds = math.max(0, math.floor(seconds or 0))
  return ("%d:%02d"):format(math.floor(seconds / 60), seconds % 60)
end

local function pill(parent, layer)
  local p = {}
  for i, c in ipairs({ { 0, 0.25 }, { 0.25, 0.75 }, { 0.75, 1 } }) do
    local t = parent:CreateTexture(nil, layer or "BACKGROUND")
    t:SetTexture(MEDIA .. "pill")
    t:SetTexCoord(c[1], c[2], 0, 1)
    p[i] = t
  end
  function p:Fill(frame, height)
    local w = height / 2
    self[1]:SetSize(w, height); self[3]:SetSize(w, height)
    self[1]:SetPoint("LEFT", frame, "LEFT")
    self[3]:SetPoint("RIGHT", frame, "RIGHT")
    self[2]:SetPoint("TOPLEFT", self[1], "TOPRIGHT")
    self[2]:SetPoint("BOTTOMRIGHT", self[3], "BOTTOMLEFT")
  end
  function p:SetColor(r, g, b, a) for i = 1, 3 do self[i]:SetVertexColor(r, g, b, a or 1) end end
  return p
end

local function iconButton(parent, texture, rotate)
  local b = CreateFrame("Button", nil, parent)
  b:SetSize(22, 22)
  b.icon = b:CreateTexture(nil, "ARTWORK")
  b.icon:SetTexture(MEDIA .. texture)
  b.icon:SetSize(14, 14)
  b.icon:SetPoint("CENTER")
  if rotate then b.icon:SetRotation(rotate) end
  b.icon:SetVertexColor(Theme:Color("textSecondary"))
  b:HookScript("OnEnter", function() b.icon:SetVertexColor(Theme:Color("text")) end)
  b:HookScript("OnLeave", function() b.icon:SetVertexColor(Theme:Color("textSecondary")) end)
  return b
end

function M:Size() return self.db.width or 300, self.db.rowHeight or 20 end

function M.Background(self)
  local r, g, b = Theme:Color("chatPanel")
  return r, g, b, ((self.db and self.db.opacity) or 75) / 100
end

--------------------------------------------------------------------------
-- Data
--------------------------------------------------------------------------

function M:Available()
  if self.sim then return not self.sim.unavailable end
  return C_DamageMeter and C_DamageMeter.GetCombatSessionFromType ~= nil
end

function M:CurrentType() return TYPE_BY_KEY[self.db.meterType] or TYPES[1] end

-- { sources = { {...}, ... }, total, duration, plain } or nil
function M:Read()
  if self.sample then return self.sample end
  if self.sim then return self:SimRead(self:CurrentType().key) end
  if not self:Available() then return nil end
  local ok, session = pcall(C_DamageMeter.GetCombatSessionFromType,
    sessionType(self.db.session), self:CurrentType().type)
  if not ok then
    if not self.readError then self.readError = true; ns:LogError("Meter:read", session) end
    return nil
  end
  if type(session) ~= "table" then return nil end
  local list = {}
  local plain = true
  for i, s in ipairs(session.combatSources or {}) do
    list[i] = s
    if IsSecret(s.totalAmount) then plain = false end
  end
  -- out of combat the numbers are plain: make sure the order is right
  if plain then
    table.sort(list, function(a, b) return (a.totalAmount or 0) > (b.totalAmount or 0) end)
  end
  return {
    sources = list,
    max = session.maxAmount,
    total = session.totalAmount,
    duration = session.durationSeconds,
    plain = plain and not IsSecret(session.totalAmount),
  }
end

--------------------------------------------------------------------------
-- Window
--------------------------------------------------------------------------

-- the eye: always shown, or fading after a fight (shared, Core/Fade.lua)
function M:MakePin(parent)
  return ns.Fade:Eye(parent, { module = self })
end

function M:CreateWindow()
  local width = self:Size()
  local holder = CreateFrame("Frame", nil, UIParent)
  holder:SetSize(width, LINE_H)
  holder:SetFrameStrata("MEDIUM")
  self.holder = holder
  local point = POINTS[ns.Input:Layout()] or POINTS.desktop
  ns.Movers:Register(holder, "meter", "Meter", point)

  -- the window: grows up from the holder's bottom, the line is its bottom edge
  local win = CreateFrame("Frame", nil, holder, "BackdropTemplate")
  win:SetPoint("BOTTOMLEFT", holder, "BOTTOMLEFT")
  win:SetPoint("BOTTOMRIGHT", holder, "BOTTOMRIGHT")
  win:SetHeight(LINE_H)
  Theme:ApplyBackdrop(win, "panel")
  win:SetBackdropColor(M.Background(self))
  Theme:CreateShadow(win, 2)
  win:EnableMouse(true)
  win.h, win.th = LINE_H, LINE_H
  self.win = win
  win.empty = Theme:CreateFontString(win, 11)
  win.empty:SetPoint("BOTTOM", holder, "TOP", 0, 10)
  win.empty:SetTextColor(Theme:Color("textMuted"))
  win.empty:Hide()
  win.rows = {}
  win.sep = win:CreateTexture(nil, "ARTWORK")
  win.sep:SetHeight(1)
  win.sep:SetColorTexture(1, 1, 1, 0.08)
  win.sep:Hide()
  -- the wheel over the rows scrolls them (2 rows a notch), like the loot window
  win:EnableMouseWheel(true)
  win:SetScript("OnMouseWheel", function(_, delta) self:Scroll(-delta * 2) end)
  win.thumb = win:CreateTexture(nil, "OVERLAY")
  win.thumb:SetWidth(2)
  win.thumb:SetColorTexture(1, 1, 1, 0.25)
  win.thumb:Hide()

  -- the line
  local line = CreateFrame("Button", nil, holder)
  line:SetAllPoints()
  line:SetFrameLevel(win:GetFrameLevel() + 3)
  line:RegisterForClicks("LeftButtonUp", "RightButtonUp")
  line:EnableMouseWheel(true)
  self.line = line

  local chip = CreateFrame("Button", nil, line)
  chip:SetHeight(22)
  chip:SetPoint("LEFT", 6, 0)
  chip.bg = pill(chip, "BACKGROUND")
  chip.bg:Fill(chip, 22)
  chip.bg:SetColor(Theme:Color("raised"))
  chip.text = Theme:CreateFontString(chip, 12, nil, nil, "semibold")
  chip.text:SetPoint("LEFT", 10, 0)
  chip.arrow = chip:CreateTexture(nil, "ARTWORK")
  chip.arrow:SetTexture(MEDIA .. [[Chat\down]])
  chip.arrow:SetSize(10, 10)
  chip.arrow:SetPoint("LEFT", chip.text, "RIGHT", 5, 0)
  chip.arrow:SetVertexColor(Theme:Color("textSecondary"))
  chip:EnableMouseWheel(true)
  -- click: the meter type dropdown (opens upward, the meter sits low)
  chip:SetScript("OnClick", function() ns.Hint:Hide(chip); self:OpenTypeMenu(chip) end)
  chip:SetScript("OnMouseWheel", function(_, delta) self:CycleType(-delta) end)
  chip:SetScript("OnEnter", function()
    chip.bg:SetColor(Theme:Color("raisedHover"))
    ns.Hint:Show(chip, "Meter type", "Click: choose · scroll: next type")
  end)
  chip:SetScript("OnLeave", function() chip.bg:SetColor(Theme:Color("raised")); ns.Hint:Hide(chip) end)
  line.chip = chip

  line.toggle = iconButton(line, [[Chat\down]], math.pi)
  line.toggle:SetPoint("RIGHT", -6, 0)
  line.toggle:SetScript("OnClick", function() self:Toggle() end)
  ns.Kit:MouseOnly(line.toggle) -- (the line itself opens and folds it)
  line.pin = self:MakePin(line)
  line.pin:SetPoint("RIGHT", line.toggle, "LEFT", -2, 0)

  line.dot = line:CreateTexture(nil, "ARTWORK")
  line.dot:SetTexture(MEDIA .. "pill")
  line.dot:SetSize(7, 7)
  line.dot:SetVertexColor(Theme:Color("danger"))
  line.dot:SetPoint("LEFT", chip, "RIGHT", 8, 0)
  line.timer = Theme:CreateFontString(line, 12, nil, nil, "medium")
  line.timer:SetTextColor(Theme:Color("textMuted"))
  line.result = Theme:CreateFontString(line, 12, nil, nil, "semibold")
  line.result:SetTextColor(Theme:Color("textSecondary"))
  line.result:SetPoint("RIGHT", line.pin, "LEFT", -4, 0)
  line.result:SetJustifyH("RIGHT")

  line:SetScript("OnClick", function(_, button)
    if button == "RightButton" then
      self.db.session = self.db.session == "overall" and "current" or "overall"
      self:Refresh()
    else
      self:Toggle()
    end
  end)
  -- the wheel on the line scrolls the rows too (the chip's wheel steps the type)
  line:SetScript("OnMouseWheel", function(_, delta) self:Scroll(-delta * 2) end)
  line:SetScript("OnEnter", function()
    ns.Hint:Show(line, "Meter", "Click: open or fold · scroll: more rows · right-click: this fight / overall")
  end)
  line:SetScript("OnLeave", function() ns.Hint:Hide(line) end)

  holder:SetScript("OnUpdate", function(_, elapsed) self:OnUpdate(elapsed) end)
  -- the shared eye, quiet timer and fold: a fight and the mouse keep it awake
  self.watch = ns.Fade:Watch({
    frame = holder, module = self,
    hovered = function() return holder:IsMouseOver() or win:IsMouseOver() end,
    busy = function() return self.inCombat or false end,
  })
end

function M:Row(i)
  local rows = self.win.rows
  if rows[i] then return rows[i] end
  local _, rowH = self:Size()
  local r = Theme:CreateStatusBar(self.win, true)
  r:SetHeight(rowH)
  r:SetMinMaxValues(0, 1)
  r:SetValue(0)
  r.rank = Theme:CreateFontString(r, 11)
  r.rank:SetPoint("LEFT", 4, 0)
  r.rank:SetWidth(16)
  r.rank:SetJustifyH("RIGHT")
  r.rank:SetTextColor(Theme:Color("textSecondary"))
  r.icon = r:CreateTexture(nil, "ARTWORK")
  r.icon:SetSize(rowH - 8, rowH - 8)
  r.icon:SetPoint("LEFT", r.rank, "RIGHT", 5, 0)
  r.second = Theme:CreateFontString(r, 12, nil, nil, "medium")
  r.second:SetPoint("RIGHT", -8, 0)
  r.second:SetWidth(44)
  r.second:SetJustifyH("RIGHT")
  r.second:SetTextColor(Theme:Color("textSecondary"))
  r.value = Theme:CreateFontString(r, 13, nil, nil, "semibold")
  r.value:SetPoint("RIGHT", r.second, "LEFT", -4, 0)
  r.value:SetJustifyH("RIGHT")
  r.name = Theme:CreateFontString(r, 13, nil, nil, "semibold")
  r.name:SetPoint("LEFT", r.icon, "RIGHT", 6, 0)
  r.name:SetPoint("RIGHT", r.value, "LEFT", -6, 0)
  r.name:SetJustifyH("LEFT")
  r.name:SetWordWrap(false)
  r.ring = Theme:CreateRing(r)
  r.y, r.ty, r.a, r.ta, r.delay = 0, 0, 0, 0, 0
  r:SetAlpha(0)
  r:Hide()
  rows[i] = r
  return r
end

local CLASS_ICONS = [[Interface\GLUES\CHARACTERCREATE\UI-CHARACTERCREATE-CLASSES]]

function M:FillRow(r, s, rank, data)
  local t = self:CurrentType()
  local class = s.classFilename
  local cr, cg, cb = Theme:ClassColor(class)
  if t.harm then
    r:SetStatusBarColor(Theme:Darken(0.48, Theme:Color("danger")))
  else
    r:SetStatusBarColor(Theme:HealthTint(cr, cg, cb))
  end
  r.name:SetTextColor(Theme:Lighten(0.25, cr, cg, cb))
  r.rank:SetText(rank)
  -- spec icon, else the class icon
  local spec = Plain(s.specIconID)
  if spec and spec ~= 0 then
    r.icon:SetTexture(spec)
    r.icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
  elseif class and CLASS_ICON_TCOORDS and CLASS_ICON_TCOORDS[class] then
    local c = CLASS_ICON_TCOORDS[class]
    r.icon:SetTexture(CLASS_ICONS)
    r.icon:SetTexCoord(c[1] + 0.02, c[2] - 0.02, c[3] + 0.02, c[4] - 0.02)
  else
    r.icon:SetColorTexture(cr, cg, cb)
  end
  -- name: may be secret in combat, then as it comes
  local name = s.name
  if IsSecret(name) then
    pcall(r.name.SetText, r.name, name)
  else
    r.name:SetText(name and Ambiguate and Ambiguate(name, "short") or name or "")
  end
  -- bar: the game's max and this source's total (secret or not)
  local max = data.max
  if not secret(max) and (type(max) ~= "number" or max <= 0) then max = 1 end
  pcall(r.SetMinMaxValues, r, 0, max)
  local interp = Enum and Enum.StatusBarInterpolation and Enum.StatusBarInterpolation.ExponentialEaseOut
  if not (interp and pcall(r.SetValue, r, s.totalAmount, interp)) then
    pcall(r.SetValue, r, s.totalAmount)
  end
  setNumber(r.value, s.totalAmount)
  -- second number: per second, or % once the numbers are plain
  local second = self.db.second
  local hasSecond = true
  if second == "percent" and data.plain then
    local total = Plain(data.total) or 0
    local v = Plain(s.totalAmount) or 0
    r.second:SetText(total > 0 and ("%d%%"):format(math.floor(v / total * 100 + 0.5)) or "")
  elseif second ~= "none" and t.rate then
    setNumber(r.second, s.amountPerSecond)
  else
    r.second:SetText("")
    hasSecond = false
  end
  r.second:SetWidth(hasSecond and 44 or 1)
  if Plain(s.isLocalPlayer) then r.ring:SetColor("focus", 1) else r.ring:Hide() end
end

--------------------------------------------------------------------------
-- Layout and motion
--------------------------------------------------------------------------

-- rows to show: { {source, rank}, ... } top to bottom
function M:Layout(data)
  local out = {}
  local max = self.db.rows or 8
  local sources = data and data.sources or {}
  local me
  for i, s in ipairs(sources) do
    if Plain(s.isLocalPlayer) then me = i end
  end
  -- the wheel scrolls: show `max` rows from the offset on
  local count = #sources
  self.offset = math.min(math.max(0, self.offset or 0), math.max(0, count - max))
  local first, last = self.offset + 1, math.min(count, self.offset + max)
  -- you, out of view (above or below): pinned under a line instead of the last row
  local pinMe = self.db.showMe and me and (me < first or me > last)
  if pinMe then last = last - 1 end
  for i = first, last do out[#out + 1] = { s = sources[i], rank = i } end
  if pinMe then out[#out + 1] = { s = sources[me], rank = me, pinned = true } end
  self.count, self.maxRows = count, max
  return out, me
end

function M:Scroll(step)
  self.offset = (self.offset or 0) + step
  self:Wake()
  self:Refresh()
end

function M:Refresh()
  if not self.win then return end
  self.dirty = false
  local data = self:Read()
  self.data = data
  local t = self:CurrentType()
  local line, win = self.line, self.win

  -- line: type chip, timer, your result
  -- (this fight / overall is chosen in the chip's dropdown, not shown here)
  line.chip.text:SetText(t.label)
  line.chip:SetWidth(line.chip.text:GetStringWidth() + 34)
  local fighting = self.inCombat and self.db.session ~= "overall"
  line.dot:SetShown(fighting)
  line.timer:ClearAllPoints()
  line.timer:SetPoint("LEFT", fighting and line.dot or line.chip, "RIGHT", fighting and 5 or 8, 0)
  if fighting then
    line.timer:SetText(clock(GetTime() - (self.combatStart or GetTime())))
    line.timer:SetTextColor(Theme:Color("text"))
  else
    local d = data and num(data.duration)
    line.timer:SetText(d and d > 0 and clock(d) or "")
    line.timer:SetTextColor(Theme:Color("textMuted"))
  end

  local rows, me = self:Layout(data)
  local open = self.state == "open" and not self.sinking
  line.toggle.icon:SetRotation(open and 0 or math.pi) -- down folds, up opens
  if open and #rows > 0 then
    -- open: the group's total
    setNumber(line.result, data.total, "Group %s")
  elseif me then
    local s = data.sources[me]
    if t.rate then setNumber(line.result, s.amountPerSecond, "You %s · #%d", me)
    else setNumber(line.result, s.totalAmount, "You %s · #%d", me) end
  else
    line.result:SetText(self:Available() and "" or "|cff8a8a8aNo meter on this client|r")
  end
  line.timer:SetPoint("RIGHT", line.result, "LEFT", -6, 0)
  line.timer:SetWordWrap(false)

  if not open then
    -- folded or folding: no scroll thumb or "you" line over the bare line
    win.thumb:Hide()
    win.sep:Hide()
    return
  end
  self:PlaceRows(rows, data)
end

-- give each row its target spot; motion happens in OnUpdate
function M:PlaceRows(list, data)
  local win = self.win
  local _, rowH = self:Size()
  local slot = rowH + GAP
  local n = #list
  local sepH = (n > 0 and list[n].pinned) and 5 or 0
  for i, item in ipairs(list) do
    local r = self:Row(i)
    self:FillRow(r, item.s, item.rank, data)
    -- bottom offset above the line: the last row sits right on it
    local ty = (n - i) * slot + (item.pinned and 0 or sepH)
    if not r.active then
      -- new row: rises 8 px out of the line, after the row below it
      r.active = true
      r.y = ty - 8
      r.a = 0
      r.delay = self.rising and (n - i) * STAGGER or 0
      self:PlaceRow(r)
      r:Show()
    end
    r.ty, r.ta = ty, 1
  end
  for i = n + 1, #win.rows do
    local r = win.rows[i]
    if r.active then r.active = false; r.ta = 0; r.ty = r.y - 8; r.delay = 0 end
  end
  self.rising = false
  win.sep:SetShown(sepH > 0)
  if sepH > 0 then
    win.sep:ClearAllPoints()
    win.sep:SetPoint("BOTTOMLEFT", win, "BOTTOMLEFT", 12, LINE_H + PAD + slot + 1)
    win.sep:SetPoint("BOTTOMRIGHT", win, "BOTTOMRIGHT", -12, LINE_H + PAD + slot + 1)
  end
  -- scroll indicator: a thin thumb on the right while there are more rows
  local more = (self.count or 0) > (self.maxRows or 8)
  win.thumb:SetShown(more and n > 0)
  if more and n > 0 then
    local viewH = n * slot - GAP + sepH
    local h = math.max(12, viewH * self.maxRows / self.count)
    local range = self.count - self.maxRows
    win.thumb:ClearAllPoints()
    win.thumb:SetPoint("TOPRIGHT", win, "TOPRIGHT", -3, -(PAD + (viewH - h) * (self.offset or 0) / range))
    win.thumb:SetHeight(h)
  end
  win.empty:SetShown(n == 0)
  win.empty:SetText(self:Available() and "No fight yet" or "The game's meter is not available")
  win.th = n > 0 and (LINE_H + PAD + n * slot - GAP + sepH + PAD) or (LINE_H + 34)
end

-- rows sit r.y above the line, INSET px from each side
function M:PlaceRow(r)
  local win = self.win
  r:ClearAllPoints()
  r:SetPoint("BOTTOMLEFT", win, "BOTTOMLEFT", INSET, LINE_H + PAD + r.y)
  r:SetPoint("BOTTOMRIGHT", win, "BOTTOMRIGHT", -INSET, LINE_H + PAD + r.y)
end

local function approach(v, target, rate, elapsed)
  local d = target - v
  if math.abs(d) < 0.5 then return target end
  return v + d * math.min(1, elapsed * rate)
end

function M:OnUpdate(elapsed)
  local win = self.win
  -- height: ease-out towards the target
  if win.h ~= win.th then
    win.h = approach(win.h, win.th, 14, elapsed)
    win:SetHeight(win.h)
  end
  -- rows: glide to their spot, fade in or out after their delay
  local moving = false
  for _, r in ipairs(win.rows) do
    if r:IsShown() then
      if r.delay > 0 then
        r.delay = r.delay - elapsed
        moving = true
      elseif r.y ~= r.ty or r.a ~= r.ta then -- (a row at rest costs nothing)
        if r.y ~= r.ty then r.y = approach(r.y, r.ty, 16, elapsed) end
        if r.a ~= r.ta then
          local step = elapsed / 0.15
          r.a = r.ta > r.a and math.min(r.ta, r.a + step) or math.max(r.ta, r.a - step)
        end
        self:PlaceRow(r)
        r:SetAlpha(r.a)
        if r.a == 0 and r.ta == 0 then r:Hide() end
        if r.y ~= r.ty or r.a ~= r.ta then moving = true end
      end
    end
  end
  -- sinking: once every row is gone, fold into the line
  if self.sinking and not moving then
    self.sinking = false
    win.th = LINE_H
    win.empty:Hide()
    win.sep:Hide()
    self.state = self.sinkTo or "line"
    self.sample = nil -- a sample ends when it folds, like a finished fight
    self:ApplyShown()
    self:Refresh()
  end
end

-- something happened: full strength, the fade and fold timers restart
-- (the shared idle rules, Core/Fade.lua: a fight and the mouse keep it awake)
function M:Wake()
  if self.watch then self.watch:Wake() end
end

--------------------------------------------------------------------------
-- States: hidden, line, open
--------------------------------------------------------------------------

-- when no fight is on
local REST = { combat = "hidden", expand = "line", line = "line", open = "open" }
function M:IdleState() return REST[self.db.display] or "line" end

-- the simulator and the sample rows show with the switch off too
function M:IsOn() return self.sim ~= nil or self.sample ~= nil or isOn() end

function M:ApplyShown()
  self.holder:SetShown(self.state ~= "hidden" and self:IsOn())
end

-- the game's switch was changed, here or in the game's options
function M:SwitchChanged()
  self:ApplyShown()
  self:Wake()
  self:Refresh()
  self:RefreshPage()
end

-- our settings page, when it is open
function M:RefreshPage()
  local cfg = ns.Config
  local f = cfg and cfg.pages and cfg.pages[self.name]
  if f and f.schemaPage then f.schemaPage:Refresh() end
end

-- byHand: you opened it (it stays until you fold it); otherwise it opened by
-- itself (a fight) and folds back a while after
function M:SetState(state, byHand)
  self:ApplyShown() -- (a sample or a simulated fight may have begun or ended)
  if state == self.state and not self.sinking then return end
  self:Wake()
  if state == "open" then
    if self.watch then self.watch:Opened(byHand) end
    self.sinking = false
    self.state = "open"
    self.rising = true
    self:ApplyShown()
    self:Refresh()
    return
  end
  if self.state == "open" then
    -- sink: rows drop away top first, then the window folds (OnUpdate)
    self.sinking = true
    self.sinkTo = state
    for i, r in ipairs(self.win.rows) do
      if r.active then
        r.active = false
        r.ta, r.ty, r.delay = 0, r.y - 8, (i - 1) * STAGGER
      end
    end
    self.win.empty:Hide()
    self.win.thumb:Hide()
    self.win.sep:Hide()
    return
  end
  self.state = state
  self:ApplyShown()
  self:Refresh()
end

function M:Toggle()
  if not self:IsOn() then
    ns:Print("The damage meter is off: Settings > Damage Meter, or the game's own options.")
    return
  end
  if self.state == "open" and not self.sinking then
    -- folded by hand: always into the line, never straight out of sight (a
    -- hidden rest state takes it later, once quiet: Tick). It stays folded:
    -- a fight shows the line, not the window, until you open it again.
    self.db.collapsed = true
    self:SetState("line")
  else
    self.db.collapsed = nil
    self:SetState("open", true)
  end
end

-- clear every fight (this fight and overall); the game's data, or the simulator's
function M:ResetData()
  if self.sim then
    if self.SimReset then self:SimReset() end
  elseif InCombatLockdown() then
    ns:Print("The meter can't be reset during a fight.")
    return
  elseif C_DamageMeter and C_DamageMeter.ResetAllCombatSessions then
    local ok, err = pcall(C_DamageMeter.ResetAllCombatSessions)
    if not ok then ns:LogError("Meter:reset", err) end
  end
  self.offset = 0
  self:Wake()
  self:Refresh()
end

-- the shared Shards menu: meter types, then this fight / overall, then reset
function M:OpenTypeMenu(owner)
  local items = { { text = "Meter type", isTitle = true } }
  for _, t in ipairs(TYPES) do
    items[#items + 1] = {
      text = t.label,
      checked = function() return self.db.meterType == t.key end,
      func = function() self.db.meterType = t.key; self.offset = 0; self:Wake(); self:Refresh() end,
    }
  end
  items[#items + 1] = { divider = true }
  for _, s in ipairs({ { "current", "This fight" }, { "overall", "Overall" } }) do
    items[#items + 1] = {
      text = s[2],
      checked = function() return self.db.session == s[1] end,
      func = function() self.db.session = s[1]; self.offset = 0; self:Wake(); self:Refresh() end,
    }
  end
  -- reset: two clicks, like Clear in the loot window (the first asks, in amber)
  items[#items + 1] = { divider = true }
  local reset = { text = "Reset all fights", keepOpen = true }
  reset.disabled = InCombatLockdown() or not self:Available()
  reset.func = function(it)
    if not it.armed then
      it.armed, it.keepOpen = true, true
      it.text = "Click again to reset"
      it.color = { Theme:Color("warning") }
      C_Timer.After(3, function()
        if it.armed then it.armed = nil; it.text = "Reset all fights"; it.color = nil; ns.Kit:RefreshMenu() end
      end)
      return
    end
    it.armed, it.keepOpen = nil, false
    self:ResetData()
  end
  items[#items + 1] = reset
  ns.Kit:Menu(owner, items, { anchor = "BOTTOMLEFT", relPoint = "TOPLEFT", y = 6, width = 170 })
end

function M:CycleType(step)
  local i = self:CurrentType().index + (step or 1)
  if i > #TYPES then i = 1 elseif i < 1 then i = #TYPES end
  self.db.meterType = TYPES[i].key
  self.offset = 0
  self:Wake()
  self:Refresh()
end

function M:Tick()
  -- after a fight: an open window that opened by itself sinks back to the
  -- rest state (not while hovered; one you opened stays)
  if self.state == "open" and not self.sinking and self:IdleState() ~= "open"
    and self.watch:ShouldFold() then
    self:SetState(self:IdleState())
  end
  -- the line left by a hand fold, when the rest state is hidden: it goes
  -- once quiet, like a window folding after a fight
  local w = self.watch
  if self.state == "line" and not self.sinking and self:IdleState() == "hidden" and not self.inCombat
    and w and not w:Awake() and GetTime() - w.last >= ns.Fade:Delay() + ns.Fade.FOLD then
    self:SetState("hidden")
  end
  if (self.dirty or self.inCombat) and self:IsOn() then self:Refresh() end
end

--------------------------------------------------------------------------
-- The game's own meter: hidden while ours is on
--------------------------------------------------------------------------

function M:HideBlizzard()
  if not self.db.hideBlizzard then return end
  local function hide(f)
    if not f or f.shardsHidden then return end
    f.shardsHidden = true
    f:HookScript("OnShow", function(frame) frame:Hide() end)
    f:Hide()
  end
  for i = 1, 3 do hide(_G["DamageMeterSessionWindow" .. i]) end
  local dm = _G.DamageMeter
  if dm and dm.SetupSessionWindow and not self.hookedSetup then
    self.hookedSetup = true
    hooksecurefunc(dm, "SetupSessionWindow", function()
      C_Timer.After(0, function() ns:SafeCall("Meter:blizzard", self.HideBlizzard, self) end)
    end)
  end
end

--------------------------------------------------------------------------
-- Enable
--------------------------------------------------------------------------

function M:OnEnable()
  self.state = nil
  self:CreateWindow()
  local f = CreateFrame("Frame")
  for _, e in ipairs({ "DAMAGE_METER_COMBAT_SESSION_UPDATED", "DAMAGE_METER_CURRENT_SESSION_UPDATED",
    "DAMAGE_METER_RESET", "PLAYER_REGEN_DISABLED", "PLAYER_REGEN_ENABLED", "ADDON_LOADED",
    "PLAYER_ENTERING_WORLD", "GROUP_ROSTER_UPDATE", "CVAR_UPDATE" }) do
    pcall(f.RegisterEvent, f, e)
  end
  f:SetScript("OnEvent", function(_, event, arg)
    if event == "PLAYER_REGEN_DISABLED" then
      if self.sim and self.StopSim then self:StopSim(true) end -- a real fight wins
      ns:SafeCall("Meter:combat", self.CombatStart, self)
    elseif event == "PLAYER_REGEN_ENABLED" then
      ns:SafeCall("Meter:combat", self.CombatEnd, self)
    elseif event == "ADDON_LOADED" then
      if arg == "Blizzard_DamageMeter" then
        C_Timer.After(1, function() ns:SafeCall("Meter:blizzard", self.HideBlizzard, self) end)
      end
    elseif event == "CVAR_UPDATE" then
      if type(arg) == "string" and arg:lower() == SWITCH:lower() then
        C_Timer.After(0, function() ns:SafeCall("Meter:switch", self.SwitchChanged, self) end)
      end
    elseif event == "PLAYER_ENTERING_WORLD" then
      C_Timer.After(1, function() ns:SafeCall("Meter:blizzard", self.HideBlizzard, self) end)
      self.dirty = true
    else
      self.dirty = true
    end
  end)
  C_Timer.NewTicker(0.5, function() ns:SafeCall("Meter:tick", self.Tick, self) end)
  self:SetState(self:IdleState())
end

-- a fight starts or ends (the game's combat events, or the simulator)
function M:CombatStart()
  self.inCombat = true
  self.offset = 0
  self.combatStart = GetTime()
  self:Wake()
  if self.db.collapsed or self.db.display == "line" then
    -- folded by hand, or always one line: the fight shows the line (timer, your result), no window
    if self.state == "hidden" then self:SetState("line") end
  else
    self:SetState("open")
  end
  self:Refresh()
end

function M:CombatEnd()
  self.inCombat = false
  self:Wake()
  self.dirty = true
end

function M:ApplyOpacity()
  if self.win then self.win:SetBackdropColor(M.Background(self)) end
end

--------------------------------------------------------------------------
-- /shards meter test: sample rows (no fight needed). Acts like a finished
-- fight: fades and folds by the shared idle rules and is gone once folded.
--------------------------------------------------------------------------

function M:Test()
  if self.sample then
    self.sample = nil
    self:SetState(self:IdleState())
    self:Refresh()
    return
  end
  local me = ns.Compat.PlayerChatName() -- "First Surname" on _forever_
  local _, myClass = UnitClass("player")
  local list = {
    { name = "Valeera", classFilename = "ROGUE", totalAmount = 48200, amountPerSecond = 468 },
    { name = me, classFilename = myClass, totalAmount = 42400, amountPerSecond = 412, isLocalPlayer = true },
    { name = "Rexxar", classFilename = "HUNTER", totalAmount = 34100, amountPerSecond = 331 },
    { name = "Gul'dan", classFilename = "WARLOCK", totalAmount = 26000, amountPerSecond = 252 },
    { name = "Varian", classFilename = "WARRIOR", totalAmount = 14600, amountPerSecond = 142 },
    { name = "Uther", classFilename = "PALADIN", totalAmount = 11500, amountPerSecond = 112 },
    { name = "Malfurion", classFilename = "DRUID", totalAmount = 9800, amountPerSecond = 95 },
    { name = "Thrall", classFilename = "SHAMAN", totalAmount = 7200, amountPerSecond = 70 },
    { name = "Jaina", classFilename = "MAGE", totalAmount = 5100, amountPerSecond = 49 },
    { name = "Anduin", classFilename = "PRIEST", totalAmount = 2100, amountPerSecond = 20 },
  }
  if self.db.showMe then
    -- move "you" down so the pinned row shows
    local mine = table.remove(list, 2)
    mine.totalAmount, mine.amountPerSecond = 3000, 29
    table.insert(list, mine)
  end
  local total = 0
  for _, s in ipairs(list) do total = total + s.totalAmount end
  table.sort(list, function(a, b) return a.totalAmount > b.totalAmount end)
  self.sample = { sources = list, max = list[1].totalAmount, total = total, duration = 102, plain = true }
  self:SetState("line")
  C_Timer.After(0.3, function() self:SetState("open") end)
end

--------------------------------------------------------------------------
-- /shards meter probe: what this client's meter gives, saved for review
-- (ShardsDB.global.meterProbe.inCombat / .outOfCombat). Run it once out of
-- combat and once in a fight (a macro) to see which values are secret.
--------------------------------------------------------------------------

local function describe(v)
  if IsSecret(v) then return "<secret " .. type(v) .. ">" end
  if type(v) == "table" then return "<table>" end
  return tostring(v)
end

local function fields(t)
  local out = {}
  if type(t) ~= "table" then return describe(t) end
  for k, v in pairs(t) do
    if type(v) ~= "table" then out[tostring(k)] = describe(v) end
  end
  return out
end

function M:Probe()
  local p = { time = date("%Y-%m-%d %H:%M:%S"), inCombat = InCombatLockdown() and true or false }
  p.hasAPI = C_DamageMeter ~= nil
  p.hasSecrets = issecretvalue ~= nil
  p.cvar = GetCVar and tostring(GetCVar("damageMeterEnabled")) or "?"
  p.blizzardLoaded = C_AddOns and C_AddOns.IsAddOnLoaded and C_AddOns.IsAddOnLoaded("Blizzard_DamageMeter") or false
  p.blizzardWindow = _G.DamageMeterSessionWindow1 and (_G.DamageMeterSessionWindow1:IsShown() and "shown" or "hidden") or "none"
  if C_DamageMeter then
    p.functions = {}
    for k in pairs(C_DamageMeter) do table.insert(p.functions, k) end
    table.sort(p.functions)
    if C_DamageMeter.IsDamageMeterAvailable then
      local ok, a, why = pcall(C_DamageMeter.IsDamageMeterAvailable)
      p.available = ok and (describe(a) .. (why and (" " .. describe(why)) or "")) or ("error: " .. tostring(a))
    end
    if C_DamageMeter.GetAvailableCombatSessions then
      local ok, list = pcall(C_DamageMeter.GetAvailableCombatSessions)
      p.sessions = ok and type(list) == "table" and #list or ("error: " .. tostring(list))
      if ok and type(list) == "table" and list[1] then p.sessionFields = fields(list[1]) end
    end
    local ok, s = pcall(C_DamageMeter.GetCombatSessionFromType, sessionType("current"), TYPES[1].type)
    if ok and type(s) == "table" then
      p.session = fields(s)
      local src = s.combatSources and s.combatSources[1]
      p.sources = s.combatSources and #s.combatSources or 0
      if src then
        p.source = fields(src)
        -- what the widgets accept
        local fs = self.line and self.line.result
        local bar = self.win and self:Row(1)
        if fs then
          p.abbreviate = tostring(abbreviate and pcall(function() fs:SetText(abbreviate(src.totalAmount)) end))
          p.abbreviateOptions = tostring(canAbbreviate())
          p.abbreviateSecretRate = tostring(abbreviate and pcall(function()
            fs:SetText(abbreviate(src.amountPerSecond, ABBREV_OPTIONS))
          end))
          p.formatted = tostring(pcall(fs.SetFormattedText, fs, "%s", src.totalAmount))
        end
        if bar then
          p.barMax = tostring(pcall(bar.SetMinMaxValues, bar, 0, s.maxAmount))
          p.barValue = tostring(pcall(bar.SetValue, bar, src.totalAmount))
        end
        if C_DamageMeter.GetCombatSessionSourceFromType then
          local ok2, d = pcall(C_DamageMeter.GetCombatSessionSourceFromType, sessionType("current"), TYPES[1].type,
            src.sourceGUID)
          if ok2 and type(d) == "table" then
            p.breakdown = fields(d)
            p.spells = d.combatSpells and #d.combatSpells or 0
            if d.combatSpells and d.combatSpells[1] then p.spell = fields(d.combatSpells[1]) end
          else
            p.breakdown = "error: " .. tostring(d)
          end
        end
      end
    else
      p.session = "error: " .. tostring(s)
    end
  end
  local store = ns.db.global
  store.meterProbe = store.meterProbe or {}
  store.meterProbe[p.inCombat and "inCombat" or "outOfCombat"] = p
  ns:Printf("Meter probe (%s): API %s, available %s, CVar damageMeterEnabled %s, %s sources, Blizzard window %s.",
    p.inCombat and "in combat" or "out of combat", p.hasAPI and "yes" or "no", tostring(p.available),
    p.cvar, tostring(p.sources or 0), p.blizzardWindow)
  ns:Print("Saved to ShardsDB.global.meterProbe; /reload to write it to disk.")
  -- what keeps the meter from fading (any "yes" holds it at full strength)
  ns:Printf("Fade: when idle %s, in combat %s, hovered %s, %d s since last activity (fades after %d), alpha %.2f, sample %s, sim %s.",
    self.db.fadeIdle ~= false and "yes" or "no", self.inCombat and "yes" or "no",
    (self.holder:IsMouseOver() or self.win:IsMouseOver()) and "yes" or "no",
    math.floor(GetTime() - (self.watch and self.watch.last or 0)), ns.Fade:Delay(), self.holder:GetAlpha(),
    self.sample and "on" or "off", self.sim and self.sim.def.key or "off")
  self:Refresh()
end

--------------------------------------------------------------------------
-- Settings
--------------------------------------------------------------------------

-- width and row height: the holder, every row built so far, then the rows' spots
function M:ApplySize()
  if not self.holder then return end
  local width, rowH = self:Size()
  self.holder:SetWidth(width)
  ns.Movers:UpdateSize("meter")
  for _, r in ipairs(self.win.rows) do
    r:SetHeight(rowH)
    r.icon:SetSize(rowH - 8, rowH - 8)
  end
  self:Refresh()
end

-- live apply from the settings page
function M:OnSettingChanged(key)
  if not self.win then return end
  if key == "gameMeter" then
    self:SwitchChanged()
  elseif key == "display" then
    self.db.collapsed = nil -- a fold by hand gives way to what you pick
    self:SetState(self.inCombat and (self.db.display == "line" and "line" or "open") or self:IdleState())
  elseif key == "fadeIdle" or key == "fadeSource" or key == "fadedOpacity" then
    self.watch:Changed()
  elseif key == "meterType" or key == "session" then
    self.offset = 0
    self:Wake()
    self:Refresh()
  elseif key == "width" or key == "rowHeight" then
    self:ApplySize()
  elseif key == "opacity" then
    self:ApplyOpacity()
  else
    self:Refresh()
  end
end
