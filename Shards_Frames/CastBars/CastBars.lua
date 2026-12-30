local ns = Shards -- the core's namespace (this file is part of a load-on-demand pack)

-- Cast Bars

local function hasFocus() return ns.Compat.hasFocus and true or false end

-- one section per bar: on/off, icon, time text, size (from the layout preset)
local function barSection(key, title, desc, extra)
  local rows = {
    { section = title, desc = desc, toggle = key .. ".enabled", toggleDefault = true, layout = "castbar:" .. key,
      show = key == "focus" and hasFocus or nil },
    { key = key .. ".icon", type = "toggle", label = "Spell icon", default = true },
    { key = key .. ".showTime", type = "toggle", label = "Time text", default = true,
      desc = "Seconds left, on the right of the bar." },
    { key = key .. ".width", type = "range", label = "Width", min = 80, max = 600, step = 10, unit = "px",
      show = (key == "target" or key == "focus") and function(m) return not m:Attached(key) end or nil },
    { key = key .. ".height", type = "range", label = "Height", min = 8, max = 48, step = 1, unit = "px" },
  }
  for _, row in ipairs(extra or {}) do table.insert(rows, row) end
  return rows
end

local settings = {}
local function add(rows) for _, row in ipairs(rows) do table.insert(settings, row) end end
add(barSection("player", "Player cast bar", "Your casts and channels.", {
  { key = "player.latency", type = "toggle", label = "Latency", default = true,
    desc = "Shades the end of the cast eaten by your network delay: you can queue the next spell there." },
  { key = "player.regen", type = "toggle", label = "Eating and drinking", default = true,
    desc = "While you eat or drink, the bar counts down the food or drink so you can see how long is left. If the game hides the timer, it is estimated (~) from when you sat down." },
}))
-- target and focus: under their unit frame by default, following it
local function attachRow(key, frame)
  return { key = key .. ".attach", type = "toggle", label = "Under the " .. frame .. " frame", default = true,
    desc = "Sits under the " .. frame .. " frame and its buffs, as wide as the frame, and moves with it. Off: place and size it yourself." }
end
add(barSection("target", "Target cast bar", "What your target is casting.", { attachRow("target", "target") }))
add(barSection("focus", "Focus cast bar", "What your focus is casting.", { attachRow("focus", "focus") }))
add({
  { section = "Blizzard", pad = "follow" },
  { key = "hideBlizzard", type = "toggle", label = "Hide Blizzard's cast bars", default = true, reload = true,
    desc = "Hides Blizzard's bar for every bar above that is on." },
})

local M = ns:NewModule("CastBars", {
  settings = settings,
  -- sizes per layout preset (ns.Input:Layout()); users can still override them
  presets = {
    desktop = {
      player = { width = 260, height = 20 },
      target = { width = 250, height = 20 }, -- the target frame's width
      focus  = { width = 200, height = 16 },
    },
    handheld = {
      player = { width = 220, height = 16 },
      target = { width = 200, height = 16 }, -- the target frame's width
      focus  = { width = 160, height = 14 },
    },
  },
})

-- key = unit token and settings key
local BARS = {
  { key = "player", label = "Player" },
  { key = "target", label = "Target" },
  { key = "focus",  label = "Focus", requires = "hasFocus" },
}

-- default positions per preset (x from the screen centre, y from the bottom)
local POINTS = {
  desktop = {
    player = { "BOTTOM", "BOTTOM", 0, 254 },
    target = { "BOTTOM", "BOTTOM", 330, 314 },  -- under the target frame and its buff row
    focus  = { "BOTTOM", "BOTTOM", -330, 442 }, -- between player and focus frames
  },
  handheld = {
    player = { "BOTTOM", "BOTTOM", 0, 238 },   -- over the party row
    target = { "BOTTOM", "BOTTOM", 280, 256 },
    focus  = { "BOTTOM", "BOTTOM", -280, 406 },
  },
}

local function isSupported(info)
  return not info.requires or ns.Compat[info.requires]
end

--------------------------------------------------------------------------
-- Blizzard cast bars
--------------------------------------------------------------------------

local BLIZZARD = {
  player = { "CastingBarFrame", "PlayerCastingBarFrame" },
  target = { "TargetFrameSpellBar" },
  focus  = { "FocusFrameSpellBar" },
}

local function hideBlizzard(key)
  for _, name in ipairs(BLIZZARD[key]) do
    local frame = _G[name]
    if frame and key ~= "player" then
      ns:MutePart(frame) -- the target's and the focus frame's own part
    elseif frame and not ns:IsParked(frame) then
      frame:UnregisterAllEvents()
      ns:Park(frame)
    end
  end
end

--------------------------------------------------------------------------
-- Lifecycle
--------------------------------------------------------------------------


--------------------------------------------------------------------------
-- Target and focus bars ride under their unit frame (setting "attach"):
-- as wide as the frame, below its buff row, following it when it moves.
--------------------------------------------------------------------------

function M:Attached(key)
  if key ~= "target" and key ~= "focus" then return false end
  if self.db[key].attach == false then return false end
  return ns:IsModuleActive("UnitFrames") and ns.Movers.list["unit:" .. key] ~= nil
end

-- the unit frame's current layout (preset + its per-frame overrides)
function M:FrameLayout(key)
  local uf = ns:GetModule("UnitFrames")
  return uf and uf.LayoutFor and uf:LayoutFor(key) or nil
end

-- room under the frame: aura rows that hang below it
local function gapUnder(L)
  local h = 0
  for _, k in ipairs({ "buffs", "debuffs" }) do
    local r = L and L[k]
    if r and (r.max or 0) > 0 and r.position == "below" then h = math.max(h, r.size or 18) end
  end
  return (h > 0 and (6 + h + 6) or 6) + ns.Look:Spread()
end

-- mover.place hook: anchor under the frame's mover (true), else saved / default
function M:PlaceAttached(key, mover)
  if not self:Attached(key) then return false end
  local frameMover = ns.Movers.list["unit:" .. key]
  mover:SetPoint("TOP", frameMover, "BOTTOM", 0, -gapUnder(self:FrameLayout(key)))
  return true
end

-- the bar's layout: its own settings, width from the frame while attached
function M:BarLayout(key)
  local db = self.db[key]
  if self:Attached(key) then
    local L = self:FrameLayout(key)
    if L and L.width then return setmetatable({ width = L.width }, { __index = db }) end
  end
  return db
end
function M:OnEnable()
  self.bars = {}
  self.blizzardHidden = {} -- [bar] = true once Blizzard's bar was hidden (back after a reload)
  local points = POINTS[ns.Input:Layout()] or POINTS.desktop
  for _, info in ipairs(BARS) do
    if isSupported(info) then
      local bar = ns.CastBar:Create(UIParent, info.key == "focus" and "small" or "cast")
      bar:ApplyLayout(self.db[info.key])
      local mover = ns.Movers:Register(bar, "castbar:" .. info.key, info.label .. " Cast Bar", points[info.key])
      if info.key == "target" or info.key == "focus" then
        local key = info.key
        mover.place = function(m) return self:PlaceAttached(key, m) end
      end
      self.bars[info.key] = bar
      self:UpdateBar(info.key)
    end
  end
  self:RegisterCallback("PREVIEW_CHANGED", "OnPreviewChanged")
  -- the target / focus frame changed size or parts: attached bars follow
  self:RegisterCallback("SETTING_CHANGED", function(_, _, owner)
    if owner ~= "UnitFrames" then return end
    for _, key in ipairs({ "target", "focus" }) do
      if self.bars[key] then self:UpdateBar(key) end
    end
  end)
end

-- Apply settings for one bar (layout, enabled state, Blizzard bar).
function M:UpdateBar(key)
  local bar, db = self.bars[key], self.db[key]
  if not bar then return end
  bar:ApplyLayout(self:BarLayout(key))
  ns.Movers:UpdateSize("castbar:" .. key)
  local mover = ns.Movers.list["castbar:" .. key]
  if mover and mover.place then ns.Movers:RestorePosition(mover) end -- attached: under its frame
  if db.enabled then
    if self.db.hideBlizzard then
      hideBlizzard(key)
      self.blizzardHidden[key] = true
    end
    bar:SetUnit(key)
    bar:SetPreview(self.preview)
  else
    bar:Disable()
  end
end

function M:SetPreview(enabled)
  self.preview = enabled and true or false
  for key, bar in pairs(self.bars) do
    if self.db[key].enabled then bar:SetPreview(self.preview) end
  end
end

function M:OnPreviewChanged(_, enabled)
  self:SetPreview(enabled)
end

--------------------------------------------------------------------------
-- Settings
--------------------------------------------------------------------------

function M:OnSettingChanged(key, value)
  local bar = key:match("^(%a+)%.")
  if not (bar and self.bars and self.bars[bar]) then return end
  self:UpdateBar(bar)
  -- a bar turned off: Blizzard's comes back only after a reload
  if key == bar .. ".enabled" and self.blizzardHidden[bar] then
    ns.Reload:Track(self.name .. "." .. key, true, value and true or false)
  end
end
