local ns = Shards -- the core's namespace (this file is part of a load-on-demand pack)

-- Unit Frames: sizes in docs/DESIGN.md.
-- Each frame starts from the layout preset below (LAYOUTS); the settings page
-- lays per-unit changes over it (db.overrides[unit][field], see LayoutFor).

local Utils = ns.Utils

--------------------------------------------------------------------------
-- Layout presets (DESIGN.md "Sizes")
--------------------------------------------------------------------------

local LAYOUTS = {
  -- Positions are relative to the screen centre (not the edges) so the HUD
  -- stays together on wide screens.
  -- x offsets are from the screen centre ("BOTTOM"/"CENTER" anchors), y from
  -- the bottom edge; Edit Mode clamps frames to the screen on narrow displays.
  -- Visual spec: DESIGN.md "Unit frames v2", direction A.
  desktop = {
    player = { width = 250, health = 24, power = 12, powerText = true, nameSize = 14, valueSize = 12, value = "both",
      classIcon = true, level = true, combat = true, heals = true, castCost = true, combo = true,
      debuffs = { max = 6, size = 22, filter = "HARMFUL", position = "below" },
      point = { "BOTTOM", "BOTTOM", -315, 364 } },
    target = { width = 250, health = 24, power = 12, powerText = true, nameSize = 14, valueSize = 12, value = "both",
      classIcon = true, level = true, tag = true, ring = "always", heals = true, combo = true,
      debuffs = { max = 8, size = 20, filter = "HARMFUL", position = "above", dimOthers = true },
      buffs = { max = 8, size = 18, filter = "HELPFUL", position = "below" },
      point = { "BOTTOM", "BOTTOM", 315, 364 } }, -- cast bar sits under the buff row
    targettarget = { width = 120, health = 8, power = 0, nameSize = 12, valueSize = 11, value = "none",
      point = { "BOTTOMLEFT", "BOTTOM", 190, 278 } }, -- under the target: below its buff row and cast bar
    focus = { width = 180, health = 16, power = 0, nameSize = 13, valueSize = 12, value = "percent",
      classIcon = true, level = true, heals = true,
      point = { "BOTTOM", "BOTTOM", -315, 464 } }, -- above the player frame
    pet = { width = 140, health = 10, power = 3, nameSize = 12, valueSize = 11, value = "none",
      point = { "BOTTOM", "BOTTOM", -370, 296 } }, -- under the player's debuff row, left edges aligned (player -440)
    -- party: Group Frames module (Shards_Frames/GroupFrames)
  },
  handheld = { -- the screen is 1280 x 800 units (DESIGN.md "Handheld")
    player = { width = 200, health = 20, power = 8, nameSize = 13, valueSize = 11, value = "percent",
      classIcon = true, level = true, combat = true, heals = true, castCost = true, combo = true,
      debuffs = { max = 5, size = 20, filter = "HARMFUL", position = "below" },
      point = { "BOTTOM", "BOTTOM", -280, 296 } },
    target = { width = 200, health = 20, power = 8, nameSize = 13, valueSize = 11, value = "percent",
      classIcon = true, level = true, tag = true, ring = "always", heals = true, combo = true,
      debuffs = { max = 6, size = 18, filter = "HARMFUL", position = "above", dimOthers = true },
      buffs = { max = 6, size = 16, filter = "HELPFUL", position = "below" },
      point = { "BOTTOM", "BOTTOM", 280, 296 } },
    pet = { width = 110, health = 8, power = 0, nameSize = 11, valueSize = 11, value = "none",
      point = { "BOTTOM", "BOTTOM", -325, 358 } }, -- above the player frame, left edges aligned (-380)
    targettarget = { width = 110, health = 8, power = 0, nameSize = 11, valueSize = 11, value = "none",
      point = { "BOTTOMLEFT", "BOTTOM", 180, 220 }, -- under the target's cast bar (252), left edges aligned
      rowPoint = { "BOTTOMRIGHT", "BOTTOM", 380, 220 } }, -- right edges: a party row reaches 258
    -- no focus frame on handheld (DESIGN.md "Layout")
  },
}

local UNITS = {
  { key = "player", label = "Player" },
  { key = "target", label = "Target" },
  { key = "targettarget", label = "Target of target" },
  { key = "focus", label = "Focus", requires = "hasFocus" },
  { key = "pet", label = "Pet" },
}

local DEFAULT_POWER = 4 -- power bar height for a unit whose preset has none

local function supported(info)
  return not info.requires or ns.Compat[info.requires]
end

--------------------------------------------------------------------------
-- Settings
--------------------------------------------------------------------------

local unitChips = {}
for _, info in ipairs(UNITS) do
  if supported(info) then table.insert(unitChips, { "units." .. info.key, info.label, true }) end
end

-- a row that edits one field of the unit picked in "editUnit"
local function unitRow(field, row)
  row.key = "unit." .. field
  row.get = function(m) return m:UnitValue(m:EditUnit(), field) end
  row.set = function(m, v) m:SetUnitValue(m:EditUnit(), field, v) end
  row.isDefault = function(m)
    local o = m.db.overrides and m.db.overrides[m:EditUnit()]
    return type(o) ~= "table" or o[field] == nil
  end
  row.reset = function(m) m:SetUnitValue(m:EditUnit(), field, nil) end
  return row
end

local function editPreset(m) return m:PresetLayout(m:EditUnit()) or {} end

local fadeSource, fadeOpacity = ns.Fade.Rows({
  desc = "What your frame fades to.", enable = function(m) return m.db.fadeIdle ~= false end })

local settings = {
  { section = "Frames", pad = "follow", desc = "Which frames Shards draws. The handheld layout has no focus frame; Blizzard's stays there." },
  { key = "units", type = "chips", label = "Frames", reload = true, items = unitChips,
    desc = "Turned off, Blizzard's frame for that unit is used." },

  { section = "Frame", layout = "unit:", desc = "This frame only. Values start from the layout preset (General page)." },
  unitRow("width", { type = "range", label = "Width", min = 80, max = 400, step = 5, unit = "px" }),
  unitRow("health", { type = "range", label = "Health bar height", min = 4, max = 48, step = 1, unit = "px" }),
  unitRow("showPower", { type = "toggle", label = "Power bar", desc = "Mana, rage, energy or focus under the health bar." }),
  unitRow("power", { type = "range", label = "Power bar height", min = 2, max = 20, step = 1, unit = "px",
    enable = function(m) return m:UnitValue(m:EditUnit(), "showPower") end }),
  unitRow("value", { type = "choice", label = "Health text", desc = "The numbers on the health bar.",
    options = { { "both", "Both" }, { "percent", "Percent" }, { "points", "Points" }, { "deficit", "Missing" }, { "none", "None" } } }),
  unitRow("classIcon", { type = "toggle", label = "Class icon", desc = "Before the name, for players.",
    show = function(m) return not editPreset(m).nameInside end }),
  unitRow("level", { type = "toggle", label = "Level", desc = "After the name; coloured by difficulty for enemies.",
    show = function(m) return not editPreset(m).nameInside end }),
  unitRow("debuffs", { type = "range", label = "Debuffs", reload = true,
    desc = "Most debuff icons shown. 0 hides the row (on the player frame Blizzard's debuffs come back after a reload).",
    min = 0, max = 16, step = 1, show = function(m) return editPreset(m).debuffs ~= nil end }),
  unitRow("buffs", { type = "range", label = "Buffs", desc = "Most buff icons shown. 0 hides the row.",
    min = 0, max = 16, step = 1, show = function(m) return editPreset(m).buffs ~= nil end }),

  { section = "Names", pad = "follow", show = function() return ns.Compat.hasSurnames end },
  { key = "surnames", type = "toggle", label = "Surnames", default = true,
    show = function() return ns.Compat.hasSurnames end,
    desc = "Players' surnames after their first name, here and on party and raid frames. Small frames (target of target, pet, raid rows) always show the first name only." },

  { section = "Numbers", only = "pad" },
  { key = "healthNumbers", pad = "own", type = "choice", label = "Health numbers", only = "pad",
    desc = "On your own frame and your target's.",
    options = { { "percent", "Percent" }, { "points", "Points" }, { "both", "Both" } } },

  { section = "Bars" },
  { key = "healthStyle", type = "choice", label = "Health bars", default = "plain",
    desc = "Animated: a soft light sweeps along the bar. Plain: flat colour.",
    options = { { "animated", "Animated" }, { "plain", "Plain" } } },
  { key = "powerStyle", type = "choice", label = "Power bars", default = "plain",
    desc = "Animated: mana flows like water, rage burns, energy blows like wind. Plain: flat colour.",
    options = { { "animated", "Animated" }, { "plain", "Plain" } } },
  { key = "heals", type = "toggle", label = "Incoming heals", default = true,
    desc = "Heals on their way and absorb shields, drawn on the health bar (yours in their own colour)." },
  { key = "castCost", type = "toggle", label = "Cost while casting", default = true,
    desc = "Marks on your power bar what the spell you are casting will spend, and warns when you lack it." },
  { key = "combo", type = "choice", label = "Combo points", default = "target",
    show = function() return ns.UnitFrame.UsesComboPoints() end,
    desc = "Rogues and druids in cat form: a row of pips under the power bar of the enemy you target, or of your own frame. They turn from green to red as points build up. Off: Blizzard's combo points are shown instead.",
    options = { { "target", "Target frame" }, { "player", "Your frame" }, { "off", "Off" } } },

  { section = "Warnings" },
  { key = "lowHealth", type = "range", label = "Low health", default = 0.30, min = 0, max = 0.6, step = 0.05,
    scale = 100, unit = "%", desc = "Below this the health bar and ring turn red. 0% turns it off." },
  { key = "dimOthers", type = "toggle", label = "Dim others' debuffs", default = true,
    desc = "On your target, your debuffs come first and stay bright; those cast by other players follow, grey and faded." },
  -- range fade and the dispel ring: Group Frames (party / raid indicators)

  { section = "Fade" },
  ns.Fade.IdleRow({ what = "Your own frame (and your pet's)", eye = false, back = "in combat, when you take damage, with a target or when you point at it" }),
  fadeSource, fadeOpacity,

  { section = "Blizzard", pad = "follow" },
  { key = "hideBlizzard", type = "toggle", label = "Hide Blizzard's frames", default = true, reload = true,
    desc = "Hides Blizzard's frame for every unit Shards draws." },
}

local M = ns:NewModule("UnitFrames", {
  settings = settings,
  defaults = {
    overrides = {}, -- [unit][field] = value laid over the preset layout (Frame section)
  },
  pad = { overrides = false }, -- sizes: the pad's come from the layout
  presets = { desktop = { healthNumbers = "both" }, handheld = { healthNumbers = "percent" } },
})

--------------------------------------------------------------------------
-- Blizzard frames
--------------------------------------------------------------------------

local BLIZZARD = {
  -- your debuffs show under the Shards player frame, not by the minimap
  player = { "PlayerFrame", "DebuffFrame" },
  target = { "TargetFrame" },
  targettarget = { "TargetFrameToT" },
  focus = { "FocusFrame" },
  pet = { "PetFrame" },
}

local comboParent -- hidden; made once Blizzard's frames are put away

local function hideBlizzard(key)
  -- player debuffs: keep Blizzard's when the Shards row is set to show none
  local keepDebuffs = key == "player" and M.LayoutFor and ((M:LayoutFor("player").debuffs or {}).max or 1) == 0
  if not comboParent then
    comboParent = CreateFrame("Frame")
    comboParent:Hide()
  end
  for _, name in ipairs(BLIZZARD[key] or {}) do
    local frame = _G[name]
    if name == "TargetFrameToT" then
      ns:MutePart(frame) -- the target frame's own part
    elseif frame and not ns:IsParked(frame) and not (keepDebuffs and name == "DebuffFrame") then
      ns:SilenceAuraFrame(frame) -- (any other frame: at once)
      ns:Park(frame)
    end
  end
  -- older clients draw debuffs as buttons inside the buff frame: keep those invisible
  if key == "player" and not keepDebuffs and not _G.DebuffFrame and AuraButton_Update and not M.debuffHook then
    M.debuffHook = true
    hooksecurefunc("AuraButton_Update", function(buttonName, index, filter)
      if filter ~= "HARMFUL" then return end
      local b = _G[buttonName .. index]
      if b then b:SetAlpha(0); b:EnableMouse(false) end
    end)
  end
  if key == "target" then M:PlaceBlizzardCombo() end
  -- Don't replace Blizzard's EditModeManagerFrame.AccountSettings.RefreshTargetAndFocus
  -- to silence its blocked TargetUnit: calling our function taints the rest of
  -- EditModeFrameSetup, and RefreshPartyFrames (next) then leaves the compact
  -- party frames tainted, blocked in combat.
end

-- ComboFrame is a child of TargetFrame on Classic: hidden while the Shards
-- target frame draws its own pips, else kept visible (still anchored where
-- Blizzard put it) once Blizzard's target frame is hidden.
-- which frame draws the pips: "target", "player" or "off"
function M:ComboUnit()
  local v = self.db.combo
  if v == "off" then return "off" end
  if v == "player" then return "player" end
  return "target"
end

function M:PlaceBlizzardCombo()
  local combo = _G.ComboFrame
  if not combo or not comboParent or not self.db.hideBlizzard then return end
  local f = self.frames and self.frames[self:ComboUnit()]
  if f and f.layout and f.layout.combo then
    combo:SetParent(comboParent) -- (no Edit Mode frame; it shows and hides itself)
  elseif combo:GetParent() ~= UIParent then
    combo:SetParent(UIParent)
  end
end

--------------------------------------------------------------------------
-- Layouts: preset + the user's changes
--------------------------------------------------------------------------

-- the preset's layout for a unit (nil when the preset doesn't build it)
function M:PresetLayout(key)
  local layouts = LAYOUTS[ns.Input:Layout()] or LAYOUTS.desktop -- layout preset, General page
  return layouts[key]
end

-- The layout a frame is built with: a copy of the preset's, with the user's
-- changes and the Bars switches laid over it. raw: preset values only.
function M:LayoutFor(key, raw)
  local base = self:PresetLayout(key)
  if not base then return nil end
  local L = Utils.DeepCopy(base)
  local o = not raw and type(self.db.overrides) == "table" and self.db.overrides[key] or nil
  if type(o) ~= "table" then o = {} end
  if o.width then L.width = o.width end
  if o.health then L.health = o.health end
  L.powerHeight = o.power or ((base.power or 0) > 0 and base.power) or DEFAULT_POWER
  local showPower = (base.power or 0) > 0
  if o.showPower ~= nil then showPower = o.showPower end
  L.power = showPower and L.powerHeight or 0
  if o.value then L.value = o.value end
  if o.classIcon ~= nil then L.classIcon = o.classIcon end
  if o.level ~= nil then L.level = o.level end
  if o.debuffs and L.debuffs then L.debuffs.max = o.debuffs end
  if o.buffs and L.buffs then L.buffs.max = o.buffs end
  if not raw then
    L.heals = L.heals and self.db.heals ~= false
    L.castCost = L.castCost and self.db.castCost ~= false and L.power > 0 -- drawn on the power bar
    L.combo = (L.combo and self:ComboUnit() == key and ns.UnitFrame.UsesComboPoints()) or nil
  end
  return L
end

local function fieldOf(L, field)
  if field == "showPower" then return (L.power or 0) > 0 end
  if field == "power" then return L.powerHeight end
  if field == "value" then return L.value or "none" end
  if field == "classIcon" or field == "level" then return L[field] and true or false end
  if field == "debuffs" or field == "buffs" then return L[field] and L[field].max or 0 end
  return L[field]
end

-- the unit picked on the settings page (one the preset builds)
function M:EditUnit()
  local key = self.db.editUnit
  if key and self:PresetLayout(key) then return key end
  return "player"
end

function M:UnitValue(key, field)
  local L = self:LayoutFor(key)
  return L and fieldOf(L, field)
end

-- store a change (nil or the preset's value clears it) and apply it
function M:SetUnitValue(key, field, value)
  local raw = self:LayoutFor(key, true)
  if not raw then return end
  if value == fieldOf(raw, field) then value = nil end
  if type(self.db.overrides) ~= "table" then self.db.overrides = {} end
  local o = self.db.overrides[key]
  if value ~= nil and type(o) ~= "table" then
    o = {}
    self.db.overrides[key] = o
  end
  if type(o) == "table" then
    o[field] = value
    if next(o) == nil then self.db.overrides[key] = nil end
  end
  self:ApplyUnit(key)
end

function M:IsUnitEnabled(info)
  if not supported(info) then return false end
  return self.db.units[info.key] and self:PresetLayout(info.key) ~= nil
end

--------------------------------------------------------------------------
-- Lifecycle
--------------------------------------------------------------------------

function M:OnEnable()
  ns.UnitFrame.db = self.db -- warnings (low health, range, dimming, dispel ring)
  if ns.BarFX then
    ns.BarFX.SetEnabled("health", self.db.healthStyle ~= "plain")
    ns.BarFX.SetEnabled("power", self.db.powerStyle ~= "plain")
  end
  self.frames = {}
  for _, info in ipairs(UNITS) do
    if self:IsUnitEnabled(info) then
      local layout = self:LayoutFor(info.key)
      local f = ns.UnitFrame:Create(info.key, layout)
      local mover = ns.Movers:Register(f, "unit:" .. info.key, info.label, layout.point)
      if layout.rowPoint then self:MindPartyRow(mover, layout.rowPoint) end
      self.frames[info.key] = f
      -- only units Shards draws: a unit the preset leaves out (handheld
      -- focus) keeps Blizzard's frame
      if self.db.hideBlizzard then hideBlizzard(info.key) end
    end
  end
  self:RegisterCallback("PREVIEW_CHANGED", "OnPreviewChanged")
  self:RegisterEvent("PLAYER_ENTERING_WORLD", "OnEnteringWorld")
  self:OnEnteringWorld() -- enabled during login: PLAYER_ENTERING_WORLD may already be queued, refresh anyway
  self:SetupFade()
end

-- a frame that would stand in the party's row steps aside while that layout is picked
function M:MindPartyRow(mover, point)
  mover.place = function(m, saved)
    local row = ns:IsModuleActive("GroupFrames")
      and ns.Database:ModuleSetting("GroupFrames", "partyLayout", "column") == "row"
    if saved or not row then return false end
    m:SetPoint(point[1], UIParent, point[2], point[3], point[4])
    return true
  end
  local function restore() ns:RunAfterCombat(function() ns.Movers:RestorePosition(mover) end) end
  self:RegisterCallback("SETTING_CHANGED", function(_, _, owner)
    if owner == "GroupFrames" then restore() end
  end)
  restore()
end

--------------------------------------------------------------------------
-- Fade when idle: the player (and pet) frame fades out of combat unless
-- you have a target, just took damage (a fall), point at it, or Edit Mode / preview is on.
--------------------------------------------------------------------------

local FADED = { player = true, pet = true }
local FADE_TIME = 0.3 -- seconds for a full fade

function M:SetupFade()
  self.inCombat = InCombatLockdown() or (ns.Compat.Plain(UnitAffectingCombat("player")) and true or false)
  for key in pairs(FADED) do
    local f = self.frames[key]
    if f then
      f:HookScript("OnEnter", function() self:UpdateFade() end)
      f:HookScript("OnLeave", function() self:UpdateFade() end)
    end
  end
  -- PLAYER_REGEN_DISABLED fires before lockdown starts: track combat ourselves
  self:RegisterEvent("PLAYER_REGEN_DISABLED", "OnCombatStart")
  self:RegisterEvent("PLAYER_REGEN_ENABLED", "OnCombatEnd")
  self:RegisterEvent("PLAYER_TARGET_CHANGED", "UpdateFade")
  self:RegisterEvent("UNIT_COMBAT", "OnUnitCombat")
  self:RegisterCallback("MOVERS_TOGGLED", "UpdateFade")
  self:RegisterCallback("FADE_CHANGED", "UpdateFade") -- General page
  self:UpdateFade(true)
end

function M:OnCombatStart() self.inCombat = true; self:UpdateFade() end
function M:OnCombatEnd() self.inCombat = false; self:UpdateFade() end

-- hurt out of a fight (a fall, fire, drowning): shown for the general "Fade after"
function M:OnUnitCombat(_, unit, action)
  if self.inCombat or ns.Compat.Plain(unit) ~= "player" then return end
  action = ns.Compat.Plain(action)
  if action and action ~= "WOUND" then return end -- (secret: can't tell, shown)
  local stay = ns.Fade:Delay()
  self.hurtUntil = GetTime() + stay
  self:UpdateFade()
  C_Timer.After(stay + 0.05, function() self:UpdateFade() end)
end

-- 1 = fully shown
function M:FadeTarget()
  local db = self.db
  if db.fadeIdle == false or self.inCombat or ns.previewActive or (ns.EditMode and ns.EditMode.active) then return 1 end
  if ns.Compat.Plain(UnitExists("target")) then return 1 end
  if self.hurtUntil and GetTime() < self.hurtUntil then return 1 end
  for key in pairs(FADED) do
    local f = self.frames[key]
    if f and f:IsVisible() and f:IsMouseOver() then return 1 end
  end
  return ns.Fade:Alpha(db)
end

-- instant == true: jump straight there (login). Events pass their name, so
-- only a literal true counts.
function M:UpdateFade(instant)
  if not self.frames then return end
  self.fadeGoal = self:FadeTarget()
  if instant == true or not self.fadeNow then self.fadeNow = self.fadeGoal end
  if self.fadeNow == self.fadeGoal then
    self:ApplyFade()
    return
  end
  if not self.fadeDriver then
    self.fadeDriver = CreateFrame("Frame")
    self.fadeDriver:SetScript("OnUpdate", function(driver, elapsed)
      local now, goal = self.fadeNow, self.fadeGoal
      local step = elapsed / FADE_TIME
      if now < goal then now = math.min(goal, now + step) else now = math.max(goal, now - step) end
      self.fadeNow = now
      self:ApplyFade()
      if now == goal then driver:Hide() end
    end)
  end
  self.fadeDriver:Show()
end

function M:ApplyFade()
  for key in pairs(FADED) do
    local f = self.frames[key]
    if f then f:SetFade(self.fadeNow or 1) end
  end
end

-- Re-lay a unit's frame(s) after a settings change. Frames are secure:
-- resizing waits for the end of combat.
function M:ApplyUnit(key)
  if not self.frames then return end
  ns:RunAfterCombat(function()
    local L = self:LayoutFor(key)
    if not L then return end
    if self.frames[key] then
      self.frames[key]:SetLayout(L)
      ns.Movers:UpdateSize("unit:" .. key)
    end
  end)
end

function M:OnSettingChanged(key, value)
  if key == "editUnit" or key:sub(1, 5) == "unit." then return end -- unit rows apply themselves
  if key == "fadeIdle" or key == "fadeSource" or key == "fadedOpacity" then self:UpdateFade(); return end
  if key == "healthStyle" or key == "powerStyle" then
    if ns.BarFX then ns.BarFX.SetEnabled(key == "healthStyle" and "health" or "power", value ~= "plain") end
  elseif key == "heals" or key == "castCost" then
    for _, info in ipairs(UNITS) do self:ApplyUnit(info.key) end
  elseif key == "combo" then
    self:ApplyUnit("target")
    self:ApplyUnit("player")
    ns:RunAfterCombat(function() self:PlaceBlizzardCombo() end) -- runs after ApplyUnit's new layout
  elseif key == "surnames" then -- every unit frame and group tile shows names
    for _, f in ipairs(ns.UnitFrame.all) do ns:SafeCall("UnitFrames:names", f.UpdateAll, f) end
  else -- warnings: read on every render
    for k, f in pairs(self.frames or {}) do
      ns:SafeCall("UnitFrames:refresh:" .. k, f.UpdateAll, f)
    end
  end
end

--------------------------------------------------------------------------
-- Preview
--------------------------------------------------------------------------

-- "Reset layout": the per-frame overrides go too (Database:ResetLayout clears only
-- keys listed in module presets).
function M:OnLayoutReset()
  if self.db then wipe(self.db.overrides or {}) end
end

function M:OnPreviewChanged(_, enabled)
  if not self.frames then return end
  local data = enabled and ns.BuildUnitFramePreview() or nil
  for key, f in pairs(self.frames) do
    ns:SafeCall("UnitFrames:preview:" .. key, f.SetPreview, f, data and data[key] or nil)
  end
  self:UpdateFade()
end

-- Redraw everything a moment after loading screens, once fonts are ready.
function M:OnEnteringWorld()
  C_Timer.After(1, function()
    for key, f in pairs(self.frames or {}) do
      ns:SafeCall("UnitFrames:refresh:" .. key, f.Refresh, f)
    end
  end)
end

-- Edit Mode: a unit frame was clicked; its panel edits that frame
function M:OnLayoutSelect(moverKey)
  local key = moverKey and moverKey:match("^unit:(.+)$")
  if key and self:PresetLayout(key) then self.db.editUnit = key end
end
