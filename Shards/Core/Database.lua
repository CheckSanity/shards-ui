local addonName, ns = ...

local Utils = ns.Utils
local Database = {}
ns.Database = Database

local DEFAULT_PROFILE = "Default"

-- A profile holds Desktop's settings, and beside them the gamepad's few own ones
-- (profile.pad, Shards_Gamepad/Core/Profile.lua). Sizes and positions come from the layout
-- (ns.Input:Layout(): "desktop" or "handheld"): a module gives its values with
-- ns:NewModule(..., { presets = { desktop = ..., handheld = ... } }), they act as
-- defaults, and what the user changes on top is stored.

-- Core (non-module) profile defaults. Module defaults are added under
-- profile.modules[ModuleName] by Database:Defaults.
Database.profileDefaults = {
  general = {
    uiScale = 0.71,     -- applied to UIParent when useCustomScale is true
    useCustomScale = false,
    tooltipDetail = "SHIFT", -- Shards tooltips: what shows the description (SHIFT/ALT/CTRL/ALWAYS/NEVER)
    -- tooltip wait on a cold hover, per kind (Core/Tips.lua): INSTANT/SHORT/NORMAL/LONG
    tooltipDelayWorld = "INSTANT", -- units and objects in the world
    tooltipDelayItem = "INSTANT",  -- items (bags, loot, links...)
    tooltipDelayUI = "SHORT",      -- buttons, auras, window rows
    tooltipDelayHint = "NORMAL",   -- Shards hints on controls
    fadedOpacity = 25,     -- percent: what idle frames fade to unless their module has its own (Core/Fade.lua)
    fadeDelay = 5,         -- seconds of nothing before an idle panel fades (chat, quest list, loot, meter)
    hoverShade = 45,       -- percent black over a hovered list row (Theme "rowShade")
    padMarker = "ring",    -- Gamepad / Handheld: what marks the focused element ("ring" ours, "arrow" Blizzard's)
  },
  theme = {
    preset = "shards",
    look = "bronze",       -- the HUD's skin (Core/Look.lua)
    fonts = "pair",        -- "pair", "inter" or "alegreya", in any skin (Core/Theme.lua)
  },
  -- (`pad`: the gamepad's own values, Shards_Gamepad/Core/Profile.lua)
  positions = {},       -- [moverKey] = { point, relPoint, x, y }
  modules = {},         -- filled from module defaults
}

Database.globalDefaults = {
  debug = false,
  errors = {},
  editMode = { grid = 32, snap = true, guides = true },
}

local function characterKey()
  return UnitName("player") .. " - " .. GetRealmName()
end

function Database:Init()
  ShardsDB = ShardsDB or {}
  ShardsCharDB = ShardsCharDB or {}

  local sv = ShardsDB
  sv.global = Utils.MergeDefaults(sv.global or {}, self.globalDefaults)
  sv.profileKeys = sv.profileKeys or {}
  sv.profiles = sv.profiles or {}
  -- everything was deleted while another character was on: this one's own file goes now
  if sv.global.wipedAt ~= ShardsCharDB.wipedAt then ShardsCharDB = { wipedAt = sv.global.wipedAt } end

  self.sv = sv
  self.charKey = characterKey()

  ns.db = { global = sv.global, char = ShardsCharDB }
  -- a character Shards hasn't seen plays on Default until the onboarding has asked (Config/Setup.lua)
  local name = sv.profileKeys[self.charKey] or DEFAULT_PROFILE
  self:SetProfile(name, true)
  self:KeepGameScale()
  -- errors from startup (pack loading) logged before the database existed
  for _, entry in ipairs(ns.pendingErrors or {}) do table.insert(sv.global.errors, entry) end
  ns.pendingErrors = nil
end

function Database:GetProfileName()
  return self.sv.profileKeys[self.charKey] or DEFAULT_PROFILE
end

function Database:GetProfiles()
  local list = {}
  for name in pairs(self.sv.profiles) do table.insert(list, name) end
  if not self.sv.profiles[DEFAULT_PROFILE] then table.insert(list, DEFAULT_PROFILE) end
  table.sort(list)
  return list
end

-- one module's defaults: its own, the layout's values over them, then the pad's
local function moduleDefaults(module, pad)
  local m = Utils.DeepCopy(module.defaults)
  local p = module.presets and module.presets[pad and ns.Input:Layout() or "desktop"]
  if p then Utils.MergeOver(m, p) end
  -- a gamepad screen size with values of its own over its layout's (laptop)
  local own = pad and module.presets and ns.Input:Size() ~= ns.Input:Layout() and module.presets[ns.Input:Size()]
  if own then Utils.MergeOver(m, own) end
  if pad then ns.PadProfile:LayDefaults(module, m) end
  return m
end

-- The defaults of a saved profile (Desktop's): the core's and every module's.
function Database:Defaults()
  local d = Utils.DeepCopy(self.profileDefaults)
  for name, module in pairs(ns.modules) do d.modules[name] = moduleDefaults(module, false) end
  return d
end

-- One module's defaults as it runs now (catalogue modules whose pack isn't
-- loaded have none).
function Database:ModuleDefaults(name)
  local module = ns.modules[name]
  return module and moduleDefaults(module, ns.Input:IsPad()) or nil
end

-- What is saved is always Desktop's. With a gamepad ns.db.profile is a working copy
-- laid over it (Shards_Gamepad/Core/Profile.lua).
local function activate(self, name, raw)
  self.sv.profiles[name] = raw
  if ns.Input:IsPad() then
    ns.db.profile = ns.PadProfile:Compose(raw)
  else
    Utils.MergeDefaults(raw, self:Defaults())
    ns.db.profile = raw
  end
end

-- The working copy back into what is saved (Desktop: they are the same table).
function Database:Save()
  local raw = self.sv.profiles[self:GetProfileName()]
  if raw and ns.db.profile and ns.db.profile ~= raw then ns.PadProfile:Save(raw, ns.db.profile) end
end

-- a module registered after the profile was made ready (its pack loaded late)
function Database:AdoptModule(name)
  local live, raw = ns.db.profile, self.sv.profiles[self:GetProfileName()]
  if raw and raw ~= live then
    live.modules[name] = ns.PadProfile:ComposeModule(raw, name)
  else
    Utils.MergeDefaults(live.modules, { [name] = self:ModuleDefaults(name) })
  end
end

function Database:SetProfile(name, silent)
  self:Save()
  local profile = self.sv.profiles[name] or {}
  self.sv.profileKeys[self.charKey] = name
  activate(self, name, profile)
  if not silent then
    ns:FireCallback("PROFILE_CHANGED", name)
  end
end

function Database:CopyProfile(fromName)
  self:Save()
  local src = self.sv.profiles[fromName]
  if not src then return false end
  local current = self:GetProfileName()
  activate(self, current, Utils.DeepCopy(src))
  ns:FireCallback("PROFILE_CHANGED", current)
  return true
end

-- Everything back to the defaults, with a gamepad and without.
function Database:ResetProfile()
  local current = self:GetProfileName()
  activate(self, current, {})
  ns:FireCallback("PROFILE_CHANGED", current)
end

-- This character's own lists (Buff Reminders, Click Casting). Needs a reload.
function Database:ResetCharacter()
  ShardsCharDB = { wipedAt = self.sv.global.wipedAt }
end

-- Everything saved, gone (Core/Reset.lua asks, puts the game's settings back and reloads).
-- Kept: the chat colours other characters had before Shards. The game saves those per
-- character, so they can only go back while that character is on.
function Database:Wipe()
  local id = time()
  local colors = self.sv.global.chatColorBackup
  if colors then colors[self.charKey] = nil end
  ShardsDB = { global = { wipedAt = id, chatColorBackup = colors and next(colors) and colors or nil } }
  ShardsCharDB = { wipedAt = id }
end

-- The game's UI scale CVars while Shards doesn't set a scale are kept, so that leaving
-- a layout with a scale of ours (Laptop, Handheld) puts them back (Scale:RestoreGame).
-- Once at login, before Scale:Sync. global.scaleIsOurs: the CVars hold our scale.
function Database:KeepGameScale()
  local general, global = ns.db.profile.general, ns.db.global
  if not global.scaleIsOurs then global.gameScale = { use = GetCVar("useUiScale"), value = GetCVar("uiScale") } end
  if general.useCustomScale then global.scaleIsOurs = true end
end

-- Every frame back to its default size and spot; other settings are kept. Needs a
-- reload: frames are built at login.
function Database:ResetLayout()
  local profile = ns.db.profile
  wipe(profile.positions)
  for name, module in pairs(ns.modules) do
    local settings = profile.modules[name]
    if settings and module.presets then Utils.ClearKeys(settings, module.presets.desktop or {}) end
  end
  -- refill the cleared keys now, in case the user postpones the reload
  Utils.MergeDefaults(profile, self:Defaults())
  -- let modules re-apply their own choices on top (e.g. the action bar layout)
  for name, module in pairs(ns.modules) do
    if module.OnLayoutReset then ns:SafeCall(name .. ":OnLayoutReset", module.OnLayoutReset, module) end
  end
  ns:RequestReload()
end

function Database:DeleteProfile(name)
  if name == self:GetProfileName() or name == DEFAULT_PROFILE then return false end
  self.sv.profiles[name] = nil
  for char, profile in pairs(self.sv.profileKeys) do
    if profile == name then self.sv.profileKeys[char] = DEFAULT_PROFILE end
  end
  return true
end

--------------------------------------------------------------------------
-- Profiles: who uses what, new / rename, sharing (Core/Profiles.lua)
--------------------------------------------------------------------------

Database.DEFAULT_PROFILE = DEFAULT_PROFILE

-- "Kira - Ravenwood" -> "Kira (Ravenwood)"; "Kira - " (no realm read) -> "Kira"
function Database:CharacterLabel(key)
  local name, realm = tostring(key):match("^(.-) %- (.*)$")
  if not name then return tostring(key) end
  if realm == "" or realm == "?" then return name end
  return name .. " (" .. realm .. ")"
end

-- characters using a profile (labels, sorted); this one first
function Database:ProfileUsers(name)
  local list = {}
  for char, profile in pairs(self.sv.profileKeys) do
    if profile == name and char ~= self.charKey then table.insert(list, self:CharacterLabel(char)) end
  end
  table.sort(list)
  if self:GetProfileName() == name then table.insert(list, 1, self:CharacterLabel(self.charKey)) end
  return list
end

function Database:UniqueProfileName(base)
  base = (base and base ~= "") and base or "Profile"
  if not self.sv.profiles[base] then return base end
  local i = 2
  while self.sv.profiles[base .. " " .. i] do i = i + 1 end
  return base .. " " .. i
end

-- a new profile: a copy of `from` (a profile name) or the defaults
function Database:NewProfile(name, from)
  name = strtrim(name or "")
  if name == "" then return nil, "Give the profile a name." end
  if self.sv.profiles[name] then return nil, "There is already a profile called " .. name .. "." end
  self:Save()
  local src = from and self.sv.profiles[from]
  self.sv.profiles[name] = Utils.MergeDefaults(src and Utils.DeepCopy(src) or {}, self:Defaults())
  ns:FireCallback("PROFILES_CHANGED")
  return name
end

function Database:RenameProfile(old, new)
  new = strtrim(new or "")
  if old == DEFAULT_PROFILE then return nil, "The Default profile keeps its name." end
  if new == "" then return nil, "Give the profile a name." end
  if new == old then return new end
  if self.sv.profiles[new] then return nil, "There is already a profile called " .. new .. "." end
  local profile = self.sv.profiles[old]
  if not profile then return nil, "No profile called " .. tostring(old) .. "." end
  self.sv.profiles[new], self.sv.profiles[old] = profile, nil
  for char, p in pairs(self.sv.profileKeys) do
    if p == old then self.sv.profileKeys[char] = new end
  end
  ns:FireCallback("PROFILES_CHANGED")
  return new
end

function Database:ExportProfile(name)
  return ns.ProfileIO:Export(name)
end

function Database:ImportProfile(text, name)
  return ns.ProfileIO:Import(text, name)
end

-- Keep SavedVariables lean: drop values that equal defaults.
function Database:Shutdown()
  self:Save()
  if ns.db.profile.general.useCustomScale then self.sv.global.scaleIsOurs = true end
  local defaults = self:Defaults()
  for _, profile in pairs(self.sv.profiles) do Utils.StripDefaults(profile, defaults) end
  local errors = self.sv.global.errors
  Utils.StripDefaults(self.sv.global, self.globalDefaults)
  self.sv.global.errors = errors -- always keep the error log
end

-- Read a module's setting from the profile whether or not its pack is loaded
-- (core code reading a choice made on a module's page).
function Database:ModuleSetting(name, path, default)
  local mods = ns.db and ns.db.profile.modules
  local v = mods and ns.Settings.GetPath(mods[name], path)
  if v == nil then return default end
  return v
end
