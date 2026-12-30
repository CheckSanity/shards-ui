local ns = Shards -- the core's namespace (this file is part of a load-on-demand pack)

-- Combat text: small floating numbers in the Shards font.
-- damage you take (clay) and healing you receive (green), left of your
-- character, in place of Blizzard's text over it. Your own damage stays
-- Blizzard's numbers over targets, which are yours only: addons get no combat
-- log on this engine, and hits on your target don't say whose they are.
-- Source: the player's own hit events (UNIT_COMBAT). Amounts may be secret:
-- they go straight to the text (SetFormattedText), never into maths.

local Theme = ns.Theme
local Plain = ns.Compat.Plain

--------------------------------------------------------------------------
-- Settings
--------------------------------------------------------------------------

-- the layout preset's value of a tuning key (false: the game's own value)
local function presetTuning(m, key)
  local preset = (m.presets or {})[ns.Input:Layout()] or {}
  local v = preset[key]
  if v == nil then v = m.defaults[key] end
  if v == nil then v = false end
  return v
end

-- steps of 0.1 don't add up exactly: numbers within a hair count as equal
local function isPresetTuning(m, key)
  local v, d = m.db[key], presetTuning(m, key)
  if type(v) == "number" and type(d) == "number" then return math.abs(v - d) < 0.001 end
  return v == d
end

-- a size / motion setting of Blizzard's numbers (shown only where the client has it)
local function tuningRow(key, label, desc, min, max, step, fmt)
  return { key = key, type = "range", label = label, desc = desc, min = min, max = max, step = step, fmt = fmt,
    show = function(m) return m:TuningAvailable(key) end,
    get = function(m) return m:TuningValue(key) end,
    set = function(m, v) m:SetTuning(key, v) end,
    isDefault = function(m) return isPresetTuning(m, key) end,
    reset = function(m) m:SetTuning(key, presetTuning(m, key)) end }
end

local DIRECTIONS = {
  { 0, "Straight up" }, { 1, "Slight arc" }, { 2, "Arc" }, { 3, "Wide arc" }, { 4, "Wider arc" }, { 5, "Burst" },
}

local function targetsShown(m) return not m.db.hideBlizzardTargets end

local settings = {
  { type = "button", label = "Examples", desc = "A few sample numbers.", button = "Show examples",
    func = function(m) m:Examples() end },

  { section = "Incoming", pad = "follow", layout = "combattext:in", toggle = "incoming",
    desc = "Damage and healing you take, left of your character. Move it in Edit Mode." },
  { key = "misses", type = "toggle", default = true, label = "Misses",
    desc = "Miss, dodge, parry, immune and the like." },
  { key = "size", pad = false, type = "range", default = 14, min = 10, max = 24, step = 1, unit = "px", label = "Text size",
    desc = "Crits are 15% larger." },
  { key = "minAmount", pad = false, type = "range", default = 0, min = 0, max = 2000, step = 10, unit = "", label = "Hide numbers below",
    desc = "Small hits and heals are left out. 0 shows every number. Amounts the game hides from addons always show." },

  { section = "Red messages" },
  { key = "quietErrors", pad = "shared", type = "toggle", default = true, label = "Hide \"can't use that yet\"",
    desc = "Out of range, not enough rage, mana or energy, not ready yet: no red text at the top and no voice. Others, like a full bag, stay." },

  { section = "Blizzard's numbers", pad = "follow",
    desc = "The game draws these itself: their colour can't be changed, their size and motion can." },
  { key = "hideBlizzard", type = "toggle", default = true, label = "Hide over your character",
    desc = "Blizzard's text over your character (damage and heals you take). The Incoming lane shows them instead." },
  { key = "hideBlizzardTargets", type = "toggle", default = false, label = "Hide over targets",
    desc = "Blizzard's numbers for your damage over your targets. You then see no numbers for your damage." },
  { key = "blizzPeriodic", type = "toggle", default = false, label = "Damage over time ticks",
    desc = "Most of the clutter over targets.", enable = targetsShown },
  { key = "blizzPet", type = "toggle", default = true, label = "Pet damage",
    desc = "Your pet's, guardians' and totems' numbers over targets.", enable = targetsShown },
  { key = "blizzHeal", type = "toggle", default = true, label = "Your heals on others", enable = targetsShown },
  tuningRow("blizzSize", "Size", "How large the numbers are, experience gains too.", 0.3, 2, 0.1, "%.1f"),
  tuningRow("blizzSpread", "Spread", "How far apart numbers start, times the game's own.", 0, 3, 0.25, "%.2fx"),
  tuningRow("blizzHeight", "Height", "How high over the target they start, times the game's own.", 0, 3, 0.25, "%.2fx"),
  tuningRow("blizzGravity", "Gravity", "How fast they fall back, times the game's own.", 0, 3, 0.25, "%.2fx"),
  tuningRow("blizzCrit", "Crit size", "How hard a crit pops up, times the game's own.", 0, 2, 0.25, "%.2fx"),
  { key = "blizzDirection", type = "select", label = "Direction", desc = "Which way the numbers fly.",
    options = DIRECTIONS,
    show = function(m) return m:TuningAvailable("blizzDirection") end,
    get = function(m) return m:TuningValue("blizzDirection") end,
    set = function(m, v) m:SetTuning("blizzDirection", v) end,
    isDefault = function(m) return isPresetTuning(m, "blizzDirection") end,
    reset = function(m) m:SetTuning("blizzDirection", presetTuning(m, "blizzDirection")) end },
  { key = "blizzFont", type = "toggle", default = true, label = "Shards font",
    desc = "The game reads this font once, at login: it changes after you log out and back in (a reload is not enough).",
    apply = function() end },
  { type = "button", label = "Shards look", desc = "Small numbers in one column, from your layout preset.",
    button = "Use", func = function(m) m:ShardsTuning() end },
  { type = "button", label = "Game's own look", desc = "Size and motion back to the game's defaults.",
    button = "Use", func = function(m) m:ResetTuning() end },
}

local M = ns:NewModule("CombatText", {
  settings = settings,
  defaults = {
    -- Blizzard's numbers over targets, tuned through CVars; false = the game's own value
    -- blizzSize (absolute scale), blizzSpread / blizzHeight / blizzGravity / blizzCrit
    -- (x the game's default), blizzDirection (0-5); defaults per preset, below
    blizzGravity = false,
  },
  -- calm by default: small, in one column, no burst across the screen
  presets = {
    desktop = { blizzSize = 0.4, blizzSpread = 0.5, blizzHeight = 0.75, blizzDirection = 0, blizzCrit = 0.5 },
    handheld = { blizzSize = 0.5, blizzSpread = 0.5, blizzHeight = 0.75, blizzDirection = 0, blizzCrit = 0.5 },
  },
})

local POINT = { "CENTER", "CENTER", -230, 40 } -- left of your character

local RISE, LIFE = 90, 1.4     -- pixels and seconds a number travels
local FADE_FROM = 0.55         -- fraction of its life when it starts fading

--------------------------------------------------------------------------
-- The lane and its floating numbers
--------------------------------------------------------------------------

local function newLane()
  local f = CreateFrame("Frame", nil, UIParent)
  f:SetSize(120, 160)
  f:SetFrameStrata("MEDIUM")
  f:EnableMouse(false)
  f.pool, f.active, f.slot = {}, {}, 0
  return f
end

local function onUpdate(lane, elapsed)
  local now = GetTime()
  for i = #lane.active, 1, -1 do
    local fs = lane.active[i]
    local t = (now - fs.born) / LIFE
    if t >= 1 then
      fs:Hide()
      table.remove(lane.active, i)
      table.insert(lane.pool, fs)
    else
      fs:SetPoint("BOTTOM", lane, "BOTTOM", fs.x, t * RISE)
      fs:SetAlpha(t < FADE_FROM and 1 or (1 - (t - FADE_FROM) / (1 - FADE_FROM)))
    end
  end
  if #lane.active == 0 then lane:SetScript("OnUpdate", nil) end
end

local STYLE = {
  heal = { "plateFriendlyName", 1 }, healcrit = { "plateFriendlyName", 1.15 },
  taken = { "plateHostileName", 1 }, takencrit = { "plateHostileName", 1.15 },
  miss = { "textMuted", 0.9 },
}

function M:Show(kind, fmt, ...)
  local lane = self.lane
  if not lane then return end
  local fs = table.remove(lane.pool)
  if not fs then fs = lane:CreateFontString(nil, "OVERLAY") end
  local style = STYLE[kind]
  fs:SetFont(Theme:Font(), math.floor(self.db.size * style[2] + 0.5), "")
  fs:SetShadowOffset(0, -1)
  fs:SetShadowColor(0, 0, 0, 0.95)
  fs:SetTextColor(Theme:Color(style[1]))
  fs:SetText("")
  if not pcall(fs.SetFormattedText, fs, fmt, ...) then fs:SetText("") end
  -- three columns, round robin, so quick hits don't sit on each other
  lane.slot = (lane.slot % 3) + 1
  fs.x = (lane.slot - 2) * 26
  fs.born = GetTime()
  fs:ClearAllPoints()
  fs:SetPoint("BOTTOM", lane, "BOTTOM", fs.x, 0)
  fs:SetAlpha(1)
  fs:Show()
  table.insert(lane.active, fs)
  lane:SetScript("OnUpdate", onUpdate)
end

-- 12345 -> "12.3k" for readable amounts; secret amounts are shown as they are
local function amountFormat(amount)
  local n = Plain(amount)
  if n and n >= 10000 then return "%.1fk", n / 1000 end
  if n then return "%d", n end
  return "%s", amount
end

function M:Number(kind, amount, prefix)
  -- small numbers left out (plain amounts only: secret ones can't be compared)
  local min = self.db.minAmount or 0
  local n = Plain(amount)
  if min > 0 and n and math.abs(n) < min then return end
  local fmt, value = amountFormat(amount)
  self:Show(kind, prefix .. fmt, value)
end

--------------------------------------------------------------------------
-- Hits on you
--------------------------------------------------------------------------

-- the game's own (localised) words where it has them
local MISS_TEXT = {
  MISS = MISS or "Miss", DODGE = DODGE or "Dodge", PARRY = PARRY or "Parry", BLOCK = BLOCK or "Block",
  RESIST = RESIST or "Resist", IMMUNE = IMMUNE or "Immune", EVADE = EVADE or "Evade",
  ABSORB = ABSORB or "Absorb", DEFLECT = DEFLECT or "Deflect", REFLECT = REFLECT or "Reflect",
}

function M:OnUnitCombat(_, unit, action, descriptor, amount)
  if unit ~= "player" or not self.db.incoming then return end
  local crit = Plain(descriptor) == "CRITICAL"
  action = Plain(action)
  if action == "WOUND" then
    self:Number(crit and "takencrit" or "taken", amount, "-")
  elseif action == "HEAL" then
    self:Number(crit and "healcrit" or "heal", amount, "+")
  elseif self.db.misses and MISS_TEXT[action or ""] then
    self:Show("miss", "%s", MISS_TEXT[action])
  end
end

--------------------------------------------------------------------------
-- Blizzard's combat text: off (and back on when this setting is turned off)
--------------------------------------------------------------------------

local BLIZZARD_CVARS = {
  "enableFloatingCombatText",                 -- text over you (incoming)
}
-- numbers over targets: the game shows only yours (pet, guardians, totems too).
-- Each name in every spelling a patch has used (_v2, _v21); missing ones are skipped.
local function spellings(...)
  local list = {}
  for _, base in ipairs({ ... }) do
    table.insert(list, base); table.insert(list, base .. "_v2"); table.insert(list, base .. "_v21")
  end
  return list
end
local BLIZZARD_TARGET_CVARS = spellings("floatingCombatTextCombatDamage")
local BLIZZARD_PERIODIC_CVARS = spellings("floatingCombatTextCombatLogPeriodicSpells")
local BLIZZARD_PET_CVARS = spellings("floatingCombatTextPetMeleeDamage", "floatingCombatTextPetSpellDamage")
local BLIZZARD_HEAL_CVARS = spellings("floatingCombatTextCombatHealing")

-- through the CVar guard: the game's values come back when the module is off
-- (names this client doesn't have are skipped by the guard)
-- value "0": switch them off; "1" (show): give back what you had before Shards
function M:SetCVars(list, value)
  if value == "1" then
    for _, key in ipairs(list) do ns.CVars:Restore(key) end
    return
  end
  for _, key in ipairs(list) do self:SetCVar(key, value) end
end

function M:ApplyBlizzard()
  if InCombatLockdown() then
    ns:RunAfterCombat(function() self:ApplyBlizzard() end)
    return
  end
  self:SetCVars(BLIZZARD_CVARS, self.db.hideBlizzard and "0" or "1")
  local off = self.db.hideBlizzardTargets
  local function flag(on) return (not off and on) and "1" or "0" end
  self:SetCVars(BLIZZARD_TARGET_CVARS, flag(true))
  self:SetCVars(BLIZZARD_PERIODIC_CVARS, flag(self.db.blizzPeriodic))
  self:SetCVars(BLIZZARD_PET_CVARS, flag(self.db.blizzPet))
  self:SetCVars(BLIZZARD_HEAL_CVARS, flag(self.db.blizzHeal))
  self:ApplyTuning()
end

--------------------------------------------------------------------------
-- Blizzard's numbers over targets: size, spread, height, direction.
-- The engine draws them, so colour can't be changed; these CVars can.
-- Names move between patches (_v2, _v20, _v21, none): every name the client
-- knows is set. "relative" values are a multiple of the game's default, since
-- their units aren't documented.
--------------------------------------------------------------------------

local TUNING = {
  { key = "blizzSize", names = { "WorldTextScale_v21", "WorldTextScale_v2", "WorldTextScale" } },
  { key = "blizzSpread", relative = true,
    names = { "WorldTextStartPosRandomness_v2", "WorldTextStartPosRandomness" } },
  { key = "blizzHeight", relative = true,
    names = { "WorldTextScreenY_v2", "WorldTextScreenY", "WorldTextCritScreenY_v2", "WorldTextCritScreenY" } },
  { key = "blizzGravity", relative = true, names = { "WorldTextGravity_v2", "WorldTextGravity" } },
  -- how hard a crit "pops" up in size (x the game's default)
  { key = "blizzCrit", relative = true,
    names = { "WorldTextRampPowCrit_v21", "WorldTextRampPowCrit_v2", "WorldTextRampPowCrit" } },
  { key = "blizzDirection", names = { "floatingCombatTextCombatDamageDirectionalScale_v21",
    "floatingCombatTextCombatDamageDirectionalScale_v20", "floatingCombatTextCombatDamageDirectionalScale_v2",
    "floatingCombatTextCombatDamageDirectionalScale" } },
}
local TUNING_BY_KEY = {}
for _, t in ipairs(TUNING) do TUNING_BY_KEY[t.key] = t end

local function cvarDefault(name)
  if not GetCVarDefault then return nil end
  local ok, v = pcall(GetCVarDefault, name)
  return ok and tonumber(v) or nil
end

-- names this client has, each with its default (relative settings need one)
local function present(t)
  local found = {}
  for _, name in ipairs(t.names) do
    if GetCVar(name) ~= nil then
      local default = cvarDefault(name)
      if not t.relative or (default and default ~= 0) then
        table.insert(found, { name = name, default = default })
      end
    end
  end
  return found
end

function M:TuningAvailable(key)
  return #present(TUNING_BY_KEY[key]) > 0
end

-- value shown in settings: ours, else what the game has now
function M:TuningValue(key)
  local v = self.db[key]
  if type(v) == "number" then return v end
  local t = TUNING_BY_KEY[key]
  local cv = present(t)[1]
  if not cv then return t.relative and 1 or 0 end
  local now = tonumber(GetCVar(cv.name)) or cv.default or 0
  return t.relative and now / cv.default or now
end

-- value: a number, or false for the game's own value
-- through the CVar guard (restored when the module is off)
function M:ApplyOne(t, value)
  for _, cv in ipairs(present(t)) do
    local v = cv.default
    if type(value) == "number" then v = t.relative and value * cv.default or value end
    if v ~= nil then self:SetCVar(cv.name, tostring(v)) end
  end
end

-- untouched (false) settings are left alone, unless resetting
function M:ApplyTuning(reset)
  for _, t in ipairs(TUNING) do
    if reset or type(self.db[t.key]) == "number" then self:ApplyOne(t, self.db[t.key]) end
  end
end

function M:SetTuning(key, value)
  self.db[key] = value
  if InCombatLockdown() then ns:RunAfterCombat(function() self:ApplyTuning() end) return end
  self:ApplyOne(TUNING_BY_KEY[key], value)
end

-- the game's own size and motion
function M:ResetTuning()
  for _, t in ipairs(TUNING) do self.db[t.key] = false end
  if InCombatLockdown() then ns:RunAfterCombat(function() self:ApplyTuning(true) end) return end
  self:ApplyTuning(true)
end

-- the layout preset's look
function M:ShardsTuning()
  local preset = (self.presets or {})[ns.Input:Layout()] or {}
  for _, t in ipairs(TUNING) do
    local v = preset[t.key]
    if v == nil then v = false end
    self.db[t.key] = v
  end
  if InCombatLockdown() then ns:RunAfterCombat(function() self:ApplyTuning(true) end) return end
  self:ApplyTuning(true)
end

-- The world text font is read once, as the game world loads: set it while
-- addons load (ADDON_LOADED); a change shows after a relog, not a /reload.
function M:OnInitialize()
  if self.db.enabled and self.db.blizzFont and Theme.fontLoaded ~= false then
    DAMAGE_TEXT_FONT = Theme:Font()
  end
end

--------------------------------------------------------------------------
-- Enable, settings
--------------------------------------------------------------------------

function M:OnEnable()
  self.lane = newLane()
  ns.Movers:Register(self.lane, "combattext:in", "Combat text · on you", POINT)

  local f = CreateFrame("Frame")
  self.eventFrame = f
  f:RegisterUnitEvent("UNIT_COMBAT", "player")
  f:SetScript("OnEvent", function(_, event, ...) ns:SafeCall("CombatText:unit", self.OnUnitCombat, self, event, ...) end)
  self:RegisterEvent("PLAYER_ENTERING_WORLD", "ApplyBlizzard")
  self:ApplyBlizzard()
  if self.db.quietErrors then self:ApplyErrors() end
end

-- Blizzard's own switch for each kind of message: no text, and so no voice or sound either
-- (UIErrorsMixin:TryDisplayMessage). The game's list is made anew at every reload.
local NOT_YET = { LE_GAME_ERR_SPELL_OUT_OF_RANGE, LE_GAME_ERR_OUT_OF_RANGE, LE_GAME_ERR_OUT_OF_RAGE, LE_GAME_ERR_OUT_OF_MANA,
  LE_GAME_ERR_OUT_OF_ENERGY, LE_GAME_ERR_OUT_OF_FOCUS, LE_GAME_ERR_OUT_OF_COMBO_POINTS, LE_GAME_ERR_OUT_OF_POWER_DISPLAY,
  LE_GAME_ERR_ABILITY_COOLDOWN, LE_GAME_ERR_SPELL_COOLDOWN, LE_GAME_ERR_ITEM_COOLDOWN,
  LE_GAME_ERR_SPELL_FAILED_ANOTHER_IN_PROGRESS }

function M:ApplyErrors()
  for _, kind in ipairs(NOT_YET) do UIErrorsFrame:SetMessageTypeEnabled(kind, not self.db.quietErrors) end
end

-- live apply from the settings page (the rest is read as numbers arrive)
local BLIZZARD_KEYS = { hideBlizzard = true, hideBlizzardTargets = true,
  blizzPeriodic = true, blizzPet = true, blizzHeal = true }

function M:OnSettingChanged(key)
  if BLIZZARD_KEYS[key] then self:ApplyBlizzard() end
  if key == "quietErrors" then self:ApplyErrors() end
end

-- sample numbers
function M:Examples()
  if self.lane and self.db.incoming then
    self:Number("taken", 412, "-"); self:Number("heal", 860, "+")
    if self.db.misses then self:Show("miss", "%s", MISS_TEXT.DODGE) end
  end
end
