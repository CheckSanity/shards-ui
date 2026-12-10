local ns = Shards -- the core's namespace (this file is part of a load-on-demand pack)

-- Hawk tracker (hunters): one tile per summoned hawk, right of the pet frame,
-- with the hawk's icon, a draining swipe and the time left: seconds on the
-- icon or a thin bar under it (setting), size set on the config page.
-- A hunter has at most two hawks out: a third summon replaces the oldest.
--
-- How a hawk is found: addons get no combat log and no guardian API, so it is
-- your successful cast of a "Hawk" spell (not Aspect of the Hawk). A hawk
-- killed early is not noticed: its tile runs its course.
-- Names are in the client's language: the word for "hawk" comes from
-- HAWK_WORD, Aspect of the Hawk is known by its spell IDs and its own name.
-- Duration: the setting when it isn't 0, else the spell's description
-- ("for 20 sec"), else 20 seconds.

local Theme = ns.Theme
local Plain = ns.Compat.Plain

-- "hawk" in the client's language (names are matched in lower case)
local HAWK_WORD = {
  ruRU = "ястреб", deDE = "falke", frFR = "faucon", esES = "halcón", esMX = "halcón",
  itIT = "falco", ptBR = "falcão",
}
local LOCAL_HAWK = (GetLocale and HAWK_WORD[GetLocale()]) or "hawk"

-- Aspect of the Hawk, every rank: never a summon, whatever the language
local ASPECT_IDS = { [13165] = true, [14318] = true, [14319] = true, [14320] = true,
  [14321] = true, [14322] = true, [25296] = true, [27044] = true }

-- string.lower only folds ASCII: Cyrillic capitals (UTF-8) by hand too,
-- so "Ястреб" matches "ястреб"
local function lower(s)
  s = s:lower()
  s = s:gsub("\208\129", "\209\145") -- Ё
  s = s:gsub("\208([\144-\175])", function(c)
    local b = c:byte()
    if b < 160 then return "\208" .. string.char(b + 32) end -- А..П -> а..п
    return "\209" .. string.char(b - 32)                     -- Р..Я -> р..я
  end)
  return s
end

local settings = {
  { section = "Tiles", layout = "hawks" },
  { key = "style", type = "choice", label = "Time left", default = "numbers",
    desc = "Seconds on the icon, or a thin bar under it.",
    options = { { "numbers", "Numbers" }, { "bar", "Bar" } } },
  { key = "size", type = "range", label = "Icon size", min = 16, max = 48, step = 2, unit = "px" },

  { section = "Finding hawks", pad = "follow" },
  { key = "match", type = "text", label = "Name to look for", default = LOCAL_HAWK,
    desc = "Part of the summoned creature's or its spell's name, as your game language spells it (the word for hawk in your language is always looked for too). Aspect of the Hawk never counts." },
  { key = "duration", type = "range", label = "Duration", default = 0, min = 0, max = 120, step = 1, unit = "s",
    desc = "How long a hawk lives. 0: read from the spell (20 seconds when it doesn't say)." },
}

local M = ns:NewModule("Hawks", {
  settings = settings,
  presets = {
    desktop = { size = 24 },
    handheld = { size = 20 },
  },
})

-- right of the pet frame, centred on it (name + bars), so any icon size stays level.
-- UnitFrames LAYOUTS: desktop pet x -370 w 140, bottom 232, 37 tall (name 22, health 10, power 3+2);
-- handheld pet x -325 w 110, bottom 358, 30 tall (name 22, health 8).
local POINTS = {
  desktop  = { "LEFT", "BOTTOM", -292, 314 },
  handheld = { "LEFT", "BOTTOM", -262, 373 },
}

local MAX_HAWKS = 2 -- the game keeps two out at once
local DEFAULT_DURATION = 20 -- seconds, when neither the setting nor the spell says
local GAP = 6
local BAR_H = 3
local WARN_AT, DANGER_AT = 5, 3
local FADE = 0.25
local BIRD = [[Interface\Icons\Spell_Nature_RavenForm]] -- when the spell has no icon

--------------------------------------------------------------------------
-- Spell helpers
--------------------------------------------------------------------------

local function spellName(id)
  return C_Spell.GetSpellName(id)
end

local function spellIcon(id)
  return C_Spell.GetSpellTexture(id)
end

local function spellDescription(id)
  local get = C_Spell.GetSpellDescription
  if not get then return nil end
  local ok, text = pcall(get, id)
  return ok and Plain(text) or nil
end

-- "for 20 sec", "lasts 1 min", "15 seconds", "20 сек.", "1 мин.": the first time in the tooltip
local SECONDS = { "(%d+[%.,]?%d*) se?c", "(%d+[%.,]?%d*) sek", "(%d+[%.,]?%d*) сек", "(%d+[%.,]?%d*) s%." }
local MINUTES = { "(%d+[%.,]?%d*) min", "(%d+[%.,]?%d*) мин" }
local function number(n) return tonumber((n:gsub(",", "."))) end
local function durationFromText(text)
  if type(text) ~= "string" or text == "" then return nil end
  text = lower(text)
  for _, p in ipairs(SECONDS) do
    local n = text:match(p)
    if n then return number(n) end
  end
  for _, p in ipairs(MINUTES) do
    local n = text:match(p)
    if n then return number(n) and number(n) * 60 end
  end
end

-- Aspect of the Hawk as this client names it ("Дух ястреба" on Russian clients)
local aspectName
local function isAspect(name, spellId)
  if spellId and ASPECT_IDS[spellId] then return true end
  if aspectName == nil then
    local n = Plain(spellName(13165))
    aspectName = type(n) == "string" and lower(n) or false
  end
  if aspectName and name == aspectName then return true end
  return name:find("aspect", 1, true) ~= nil
end

function M:Matches(name, spellId)
  name = Plain(name)
  if type(name) ~= "string" then return false end
  name = lower(name)
  if isAspect(name, spellId) then return false end -- Aspect of the Hawk is not a summon
  local match = lower(self.db.match or "")
  if match ~= "" and name:find(match, 1, true) then return true end
  return name:find(LOCAL_HAWK, 1, true) ~= nil
end

function M:DurationFor(spellId)
  local fixed = tonumber(self.db.duration) or 0
  if fixed > 0 then return fixed end
  local d = durationFromText(spellDescription(spellId))
  return d and d > 0 and d or DEFAULT_DURATION
end

--------------------------------------------------------------------------
-- Tiles
--------------------------------------------------------------------------

local function timerText(left)
  if left >= 60 then return ("%dm"):format(math.ceil(left / 60)) end
  if left >= 10 then return tostring(math.ceil(left)) end
  return ("%.1f"):format(left)
end

local function tileOnUpdate(tile, elapsed)
  local h = tile.hawk
  if not h then return end
  if tile.fading then
    tile.fadeLeft = tile.fadeLeft - elapsed
    tile:SetAlpha(math.max(0, tile.fadeLeft / FADE))
    if tile.fadeLeft <= 0 then M:Remove(h.key) end
    return
  end
  tile.tick = (tile.tick or 0) + elapsed
  if tile.tick < 0.05 then return end
  tile.tick = 0

  local numbers = M.db.style ~= "bar"
  local left = h.expires - GetTime()
  if left <= 0 and M.preview then -- samples loop
    h.expires = GetTime() + h.duration
    tile.cd:SetCooldown(GetTime(), h.duration)
    return
  elseif left <= 0 then
    M:Expire(h.key) -- ran out: let it fade
    return
  end
  tile.timer:SetText(numbers and timerText(left) or "")
  tile.bar:SetValue(left / h.duration)
  local colour = (left <= DANGER_AT and "danger") or (left <= WARN_AT and "warning") or "text"
  if tile.colour ~= colour then
    tile.colour = colour
    tile.timer:SetTextColor(Theme:Color(colour))
    tile.bar:SetStatusBarColor(Theme:Color(colour == "text" and "primary" or colour))
  end
  -- last seconds: a soft pulse so it's seen from the corner of the eye
  if left <= DANGER_AT then
    tile.icon:SetAlpha(0.65 + 0.35 * math.abs(math.sin(GetTime() * 4)))
  else
    tile.icon:SetAlpha(1)
  end
end

function M:Size()
  return self.db.size or 24
end

-- size and place one tile (also after the size setting changes)
function M:LayoutTile(tile, i)
  local size = self:Size()
  tile:SetSize(size, size)
  tile:ClearAllPoints()
  tile:SetPoint("TOPLEFT", self.frame, "TOPLEFT", (i - 1) * (size + GAP), 0)
  tile.timer:SetFont(Theme:Font(), math.max(10, math.floor(size * 0.46)), "OUTLINE")
end

-- frame (and its Edit Mode mover) sized for two tiles and the style
function M:Layout()
  if not self.frame then return end
  local size, max = self:Size(), MAX_HAWKS
  local extra = self.db.style == "bar" and (2 + BAR_H) or 0
  self.frame:SetSize(max * size + (max - 1) * GAP, size + extra)
  ns.Movers:UpdateSize("hawks")
  for i, tile in ipairs(self.tiles) do self:LayoutTile(tile, i) end
  self:Render()
end

function M:CreateTile(i)
  local tile = CreateFrame("Frame", nil, self.frame)
  Theme:CreateShadow(tile, 1)

  local bg = tile:CreateTexture(nil, "BACKGROUND")
  bg:SetAllPoints()
  bg:SetColorTexture(Theme:Color("void"))

  tile.icon = tile:CreateTexture(nil, "ARTWORK")
  tile.icon:SetAllPoints()
  tile.icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)

  tile.cd = CreateFrame("Cooldown", nil, tile, "CooldownFrameTemplate")
  tile.cd:SetAllPoints()
  tile.cd:SetDrawEdge(false)
  tile.cd:SetReverse(true)
  if tile.cd.SetHideCountdownNumbers then tile.cd:SetHideCountdownNumbers(true) end
  if tile.cd.SetSwipeColor then tile.cd:SetSwipeColor(0, 0, 0, 0.55) end

  local text = CreateFrame("Frame", nil, tile)
  text:SetAllPoints()
  text:SetFrameLevel(tile.cd:GetFrameLevel() + 2)
  tile.timer = Theme:CreateFontString(text, 12, "OVERLAY", "OUTLINE")
  tile.timer:SetPoint("CENTER", tile, "CENTER", 0, 0)

  -- "bar" style: time left as a thin sand bar under the icon
  tile.bar = Theme:CreateStatusBar(tile)
  tile.bar:SetPoint("TOPLEFT", tile, "BOTTOMLEFT", 0, -2)
  tile.bar:SetPoint("TOPRIGHT", tile, "BOTTOMRIGHT", 0, -2)
  tile.bar:SetHeight(BAR_H)
  tile.bar:SetMinMaxValues(0, 1)
  tile.bar:SetStatusBarColor(Theme:Color("primary"))

  tile:SetScript("OnUpdate", tileOnUpdate)
  tile:Hide()
  self:LayoutTile(tile, i)
  self.tiles[i] = tile
  return tile
end

function M:Render()
  if not self.frame then return end
  local list = {}
  for _, h in pairs(self.hawks) do list[#list + 1] = h end
  if self.preview then list = self.sample end
  -- the one running out first on the left
  table.sort(list, function(a, b) return a.expires < b.expires end)

  local shown = math.min(#list, MAX_HAWKS)
  for i = 1, shown do
    local h = list[i]
    local tile = self.tiles[i] or self:CreateTile(i)
    if tile.hawk ~= h then
      tile.hawk, tile.colour, tile.fading = h, nil, false
      tile:SetAlpha(1)
      tile.timer:SetTextColor(Theme:Color("text"))
      tile.bar:SetStatusBarColor(Theme:Color("primary"))
    end
    tile.icon:SetTexture(h.icon or BIRD)
    tile.cd:SetCooldown(h.expires - h.duration, h.duration)
    tile.bar:SetShown(self.db.style == "bar")
    if self.db.style == "bar" then tile.timer:SetText("") end
    tile:Show()
  end
  for i = shown + 1, #self.tiles do
    self.tiles[i].hawk = nil
    self.tiles[i]:Hide()
  end
end

--------------------------------------------------------------------------
-- Tracking
--------------------------------------------------------------------------

function M:Add(key, spellId, name)
  local now = GetTime()
  -- a third summon replaces the oldest hawk: drop it now, in case its death
  -- never shows up in the log
  if not self.hawks[key] then
    local count, oldest = 0, nil
    for _, h in pairs(self.hawks) do
      count = count + 1
      if not oldest or h.born < oldest.born then oldest = h end
    end
    if count >= MAX_HAWKS and oldest then self.hawks[oldest.key] = nil end
  end
  local duration = self:DurationFor(spellId)
  self.hawks[key] = {
    key = key, spellId = spellId, name = name, born = now,
    icon = spellIcon(spellId), duration = duration, expires = now + duration,
  }
  self:Render()
end

function M:Remove(key)
  if not self.hawks[key] then return end
  self.hawks[key] = nil
  self:Render()
end

-- its time ran out: fade it
function M:Expire(key)
  local h = self.hawks[key]
  if not h then return end
  for _, tile in ipairs(self.tiles) do
    if tile.hawk == h and tile:IsShown() then
      if not tile.fading then tile.fading, tile.fadeLeft = true, FADE end
      tile.timer:SetText("")
      return
    end
  end
  self:Remove(key)
end

function M:OnCast(unit, castGUID, spellId)
  if unit ~= "player" then return end
  spellId = Plain(spellId)
  if not spellId or not self:Matches(spellName(spellId), spellId) then return end
  self:Add(Plain(castGUID) or ("cast" .. GetTime()), spellId, spellName(spellId))
end

function M:Clear()
  wipe(self.hawks)
  self:Render()
end

--------------------------------------------------------------------------
-- Preview (Edit Mode, /shards preview)
--------------------------------------------------------------------------

function M:SetPreview(enabled)
  self.preview = enabled and true or false
  if self.preview then
    local now = GetTime()
    self.sample = {
      { key = "s1", icon = BIRD, duration = 20, expires = now + 4 },
      { key = "s2", icon = BIRD, duration = 20, expires = now + 14 },
    }
  end
  self:Render()
end

--------------------------------------------------------------------------
-- Enable, settings
--------------------------------------------------------------------------

function M:OnEnable()
  if select(2, UnitClass("player")) ~= "HUNTER" then return end
  self.hawks, self.tiles = {}, {}

  local f = CreateFrame("Frame", nil, UIParent)
  f:SetSize(1, 1)
  f:SetFrameStrata("MEDIUM")
  self.frame = f
  local point = POINTS[ns.Input:Layout()] or POINTS.desktop
  ns.Movers:Register(f, "hawks", "Hawks", point)
  self:Layout()

  local events = CreateFrame("Frame")
  self.eventFrame = events
  events:RegisterUnitEvent("UNIT_SPELLCAST_SUCCEEDED", "player")
  events:SetScript("OnEvent", function(_, _, ...) ns:SafeCall("Hawks:cast", self.OnCast, self, ...) end)
  self:RegisterEvent("PLAYER_DEAD", "Clear")
  self:RegisterEvent("PLAYER_ENTERING_WORLD", "Clear")
  self:RegisterCallback("PREVIEW_CHANGED", "OnPreviewChanged")
end

function M:OnPreviewChanged(_, enabled)
  self:SetPreview(enabled)
end

-- style, size: re-lay the tiles; match and duration are read when a
-- hawk appears
function M:OnSettingChanged(key)
  if key == "style" or key == "size" then self:Layout() end
end
