local ns = Shards -- the core's namespace (this file is part of a load-on-demand pack)

-- Graphics Tweaks (experimental, off by default, not in the onboarding).
-- Presets for the game's graphics CVars, some of them beyond what the sliders in
-- Options > Graphics offer. It draws nothing: it only changes game settings.
--
-- The one rule: the player's own graphics settings are never lost. This file never
-- calls SetCVar; it goes through "Kept settings" in Core/CVars.lua, which
--   - writes nothing until the player's values are saved on disk (one reload, the
--     first time a preset is picked or after they changed their own settings);
--   - puts them back at every logout and reload, and when the module is off;
--   - leaves alone what the player changes in the game's options meanwhile.
--
-- Not touched: the RAID... copies (RAIDgroundEffectDensity...) the game keeps for
-- its separate raid and battleground graphics. The four CVars marked "no raid copy"
-- are the same everywhere.

local CVars = ns.CVars

--------------------------------------------------------------------------
-- What is changed
--------------------------------------------------------------------------

-- Every CVar a preset may set, by the part of the picture it belongs to (each part can be
-- left out in the settings). A CVar missing here is ignored in the presets.
-- Ranges are from the descriptions in Wow.exe. The ASSAO ones are out of date: the game's
-- own horizon angle is 0.4, over the 0.2 it names, so the guides' values are used there.
local PARTS = {
  { key = "grass", label = "Grass", cvars = {
    "groundEffectDensity",       -- how thick; the heaviest setting here
    "groundEffectDist",          -- how far it grows
    "groundEffectFade" } },      -- where it starts to thin out
  { key = "distance", label = "Distance", cvars = {
    "lodObjectFadeScale",        -- 50 to 5000: objects fade out later
    "lodObjectCullSize",         -- 1 to 100: the smallest object still drawn, lower shows more
    "doodadLodScale",            -- detail of small props far away
    "terrainLodDist" } },        -- how far the ground keeps its full shape
  { key = "shadows", label = "Shadows", cvars = {
    "shadowNumCascades",         -- 1 to 4: steps of shadow detail
    "assaoHorizonAngleThresh",   -- "0 to 0.2": limits self-shadowing; no raid copy
    "assaoDetailShadowStrength", -- "0 to 5": fine shadows in creases; no raid copy
    "assaoBlurPassCount" } },    -- 0 to 6: smooths them; no raid copy
  { key = "weather", label = "Weather", cvars = { "weatherDensity" } },
  { key = "water", label = "Reflections", cvars = { "reflectionMode" } },
  { key = "light", label = "Indirect light", cvars = { "giQuality" } },
  { key = "sharpen", label = "Sharpening", cvars = { "ResampleAlwaysSharpen" } }, -- no raid copy
}

-- Values come from players' guides unless marked "ours" (a middle value to try in game).
-- lowerOnly: a CVar the player already has at or under the value stays theirs, so
-- that Light can't make a modest PC work harder.
local PRESETS = {
  light = { lowerOnly = true, values = { -- all ours
    groundEffectDensity = 16,
    groundEffectDist = 70,
    groundEffectFade = 50,
    shadowNumCascades = 2,
    weatherDensity = 1,
  } },
  atmosphere = { values = {
    groundEffectDensity = 128,
    groundEffectDist = 320,
    groundEffectFade = 200,        -- ours
    shadowNumCascades = 4,
    assaoHorizonAngleThresh = 0.5, -- these three work together
    assaoDetailShadowStrength = 5000,
    assaoBlurPassCount = 4,
    weatherDensity = 3,
  } },
  cinematic = { values = {
    groundEffectDensity = 256,
    groundEffectDist = 500,
    groundEffectFade = 370,
    lodObjectFadeScale = 200,
    lodObjectCullSize = 8,
    doodadLodScale = 200,
    terrainLodDist = 1000,
    shadowNumCascades = 4,
    assaoHorizonAngleThresh = 0.5,
    assaoDetailShadowStrength = 5000,
    assaoBlurPassCount = 4,
    weatherDensity = 3,
    reflectionMode = 3,
    ResampleAlwaysSharpen = 1,
  } },
  dark = { values = {
    groundEffectDensity = 96,      -- ours
    groundEffectDist = 320,
    groundEffectFade = 200,        -- ours
    weatherDensity = 3,
    giQuality = 0,                 -- no indirect light: forests and caves turn dark
  } },
}

-- [cvar] = every value any preset may write. Saved beside the player's value, so that
-- after a crash the guard can tell ours from theirs.
local OURS = {}
for _, part in ipairs(PARTS) do
  for _, name in ipairs(part.cvars) do
    OURS[name] = {}
    for _, preset in pairs(PRESETS) do
      if preset.values[name] ~= nil then table.insert(OURS[name], preset.values[name]) end
    end
  end
end

--------------------------------------------------------------------------
-- Settings
--------------------------------------------------------------------------

local function partChips()
  local items = {}
  for _, part in ipairs(PARTS) do table.insert(items, { "parts." .. part.key, part.label, true }) end
  return items
end

local M = ns:NewModule("Graphics", {
  settings = {
    { section = "Preset",
      desc = "Your own graphics settings are saved first, so the first preset needs a reload. If the game uses separate raid graphics, raids mostly keep those." },
    -- "own" with a gamepad: a handheld shouldn't start with what the desktop PC can do
    { key = "preset", type = "choice", label = "Look", default = "off", pad = "own",
      desc = "Light: less grass and simpler shadows. Atmosphere: thick weather, deep shadows, fuller grass. Cinematic: everything far and dense, for strong PCs and screenshots. Dark: dim forests and caves, enemies are harder to see. Off: your own settings.",
      options = { { "off", "Off" }, { "light", "Light" }, { "atmosphere", "Atmosphere" },
        { "cinematic", "Cinematic" }, { "dark", "Dark" } } },
    { key = "parts", type = "chips", label = "What it changes", items = partChips(), pad = "follow",
      desc = "Leave a part out and it stays as you have it in the game's options." },
    { section = "Right now",
      custom = function(m, parent, width) return m:BuildStatus(parent, width) end },
  },
})

--------------------------------------------------------------------------
-- Applying
--------------------------------------------------------------------------

-- What the preset wants for one CVar; nil: the player's own value.
local function wanted(preset, name, partOn)
  local value = preset and partOn and preset.values[name]
  if not value then return nil end -- (0 is a value: only nil and false stop here)
  if preset.lowerOnly then
    local own = tonumber(CVars:KeptValue(name))
    if own and own <= value then return nil end
  end
  return value
end

-- Bring the game in line with the settings. `picked`: the player chose a preset just
-- now, so what they have at this moment is what Off goes back to.
-- result = { waiting = bool, refused = { names }, yours = { names } } for the status text.
function M:Sync(picked)
  local preset = PRESETS[self.db.preset] -- nil for "off"
  local result = { waiting = false, refused = {}, yours = {} }
  self.result = result

  -- First save everything, also what this preset doesn't use: switching to another one
  -- then needs no reload. One value not on disk yet and nothing at all is changed.
  if preset then
    for name, values in pairs(OURS) do
      if CVars:Exists(name) and not CVars:Keep(self.name, name, values, picked) then result.waiting = true end
    end
  end
  ns.Reload:Track(self.name .. ".preset", false, result.waiting)
  if result.waiting then return end

  for _, part in ipairs(PARTS) do
    local partOn = self.db.parts[part.key] ~= false
    for _, name in ipairs(part.cvars) do
      local value = wanted(preset, name, partOn)
      if value == nil then
        -- out of this preset (or Off): the player's value back
        if not CVars:PutBack(name) then table.insert(result.refused, name) end
      elseif not CVars:Exists(name) then
        table.insert(result.refused, name)
      elseif CVars:TakenOver(name) then
        table.insert(result.yours, name) -- changed in the game's options since: leave it
      elseif not CVars:Write(name, value) then
        table.insert(result.refused, name)
      end
    end
  end
end

-- These CVars aren't protected; out of a fight only because a change can make the game stutter.
function M:Apply(picked)
  ns:RunAfterCombat(function()
    ns:SafeCall("Graphics:Sync", self.Sync, self, picked)
    if self.status then self.status:Refresh() end
  end)
end

--------------------------------------------------------------------------
-- /shards graphics: what the preset wants and what the game really has
--------------------------------------------------------------------------

-- Also kept in ShardsDB.global.graphicsProbe, to read after a reload (which puts the
-- player's values back, so the game's config never shows a preset).
function M:Report()
  local lines = { ("Graphics Tweaks: %s. %s"):format(tostring(self.db.preset), self:StatusText()) }
  local preset = PRESETS[self.db.preset]
  for _, part in ipairs(PARTS) do
    for _, name in ipairs(part.cvars) do
      local value = wanted(preset, name, self.db.parts[part.key] ~= false)
      lines[#lines + 1] = ("%s: now %s, preset %s, yours %s"):format(name, tostring(CVars:Get(name)),
        value and tostring(value) or "-", tostring(CVars:KeptValue(name)))
    end
  end
  ns.db.global.graphicsProbe = lines
  for _, line in ipairs(lines) do ns:Print(line) end
end

--------------------------------------------------------------------------
-- "Right now" on the settings page
--------------------------------------------------------------------------

function M:StatusText()
  local r = self.result
  if not r then return "Waiting for the fight to end." end
  if r.waiting then
    return "Nothing is changed yet. Reload the UI: that saves your own graphics settings, then the preset goes on."
  end
  local lines = {}
  if self.db.preset == "off" then
    lines[1] = "Your own graphics settings."
  else
    lines[1] = "The preset is on. Your own settings are saved and come back with Off, or when the module is off."
  end
  if #r.yours > 0 then
    lines[#lines + 1] = "You changed these since, so they stay as you set them: " .. table.concat(r.yours, ", ")
      .. ". Pick a preset again to include them."
  end
  if #r.refused > 0 then
    lines[#lines + 1] = "The game didn't take: " .. table.concat(r.refused, ", ") .. "."
  end
  return table.concat(lines, "\n")
end

function M:BuildStatus(parent, width)
  local f = CreateFrame("Frame", nil, parent)
  f:SetWidth(width)
  f.bg = ns.Widgets.Tex(f, "BACKGROUND", "settingsRow")
  f.bg:SetAllPoints()
  f.text = ns.Theme:CreateFontString(f, 12, "OVERLAY", nil, "medium")
  f.text:SetPoint("TOPLEFT", 14, -12)
  f.text:SetWidth(width - 28)
  f.text:SetJustifyH("LEFT")
  f.text:SetTextColor(ns.Theme:Color("textSecondary"))
  -- the page calls this on every change, then lays its rows out by our height
  function f:Refresh()
    self.text:SetText(M:StatusText())
    self:SetHeight((ns.Compat.Plain(self.text:GetStringHeight()) or 14) + 24)
  end
  f:Refresh()
  self.status = f -- a rebuilt page brings a new one
  return f
end

--------------------------------------------------------------------------
-- Lifecycle
--------------------------------------------------------------------------

-- At login the game has the player's own values (they went back at logout): the preset goes
-- on again. Turned off, nothing here runs: the core puts the values back.
function M:OnEnable()
  self:Apply(false)
  -- Again once the world is there, after each loading screen: the game may set its graphics
  -- up then and drop what came before. What is already right isn't written twice.
  self:RegisterEvent("PLAYER_ENTERING_WORLD", function()
    C_Timer.After(1, function() self:Apply(false) end)
  end)
end

function M:OnSettingChanged(key)
  self:Apply(key == "preset")
end
