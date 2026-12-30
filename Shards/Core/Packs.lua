local addonName, ns = ...

-- Packs: Shards features ship as load-on-demand addons (Shards_Frames,
-- Shards_Items, ...). At startup, before the database is built, the core
-- reads the saved profile and loads every pack that has a module switched on
-- (class packs only for their class). A pack nobody needs is never loaded:
-- its code doesn't run and the game's own frames stay as they are.
--
-- Shards_Gamepad is one too: all that Shards does with a gamepad, for every pack. It is
-- loaded last, when the game's Gamepad UI is on (Input:LoadPad), because it changes the modules
-- the others made.
--
-- Pack files use the core's namespace: `local ns = Shards`.

local Catalogue = ns.Catalogue
local Packs = { status = {} } -- [packKey] = "loaded" | "off" | "class" | "disabled" | "missing" | "failed"
ns.Packs = Packs

local function characterKey()
  return (UnitName("player") or "?") .. " - " .. (GetRealmName() or "?")
end

-- The active profile straight from SavedVariables (before Database:Init).
function Packs:RawProfile()
  local sv = ShardsDB
  if type(sv) ~= "table" or type(sv.profiles) ~= "table" then return nil end
  local name = (type(sv.profileKeys) == "table" and sv.profileKeys[characterKey()]) or "Default"
  return sv.profiles[name]
end

local function savedEnabled(profile, id)
  local saved = profile and type(profile.modules) == "table" and profile.modules[id]
  if type(saved) == "table" and saved.enabled ~= nil then return saved.enabled end
  return Catalogue:DefaultEnabled(id)
end

-- Load one pack; true: it is there (also when it was already). One try each.
function Packs:Load(key)
  local was = self:Status(key)
  if was ~= "off" then return was == "loaded" end
  local pack = Catalogue.packs[key]
  local ok, loaded, reason = pcall(ns.Compat.LoadAddOn, pack.addon)
  local status
  if ok and loaded then
    status = "loaded"
  elseif ok and reason == "DISABLED" then
    status = "disabled"
  elseif ok and reason == "MISSING" then
    status = "missing"
  else
    status = "failed"
    ns.packErrors = ns.packErrors or {}
    table.insert(ns.packErrors, pack.addon .. ": " .. tostring(ok and reason or loaded))
  end
  self.status[key] = status
  return status == "loaded"
end

-- Why this pack can't be loaded, asked before anything is: "missing", "disabled" or nil
function Packs:Obstacle(key)
  local addon = Catalogue.packs[key].addon
  if not C_AddOns.DoesAddOnExist(addon) then return "missing" end
  if C_AddOns.GetAddOnEnableState(addon, UnitName("player")) == Enum.AddOnEnableState.None then return "disabled" end
end

-- Load the packs this character needs. Called once, from Bootstrap.
function Packs:LoadEnabled()
  local profile = self:RawProfile()
  local class = Catalogue:PlayerClass()
  for key, pack in pairs(Catalogue.packs) do
    local wanted = false
    for _, m in ipairs(Catalogue.modules) do
      if (m.pack == key or m.uses == key) and Catalogue:IsOffered(m.id) and savedEnabled(profile, m.id) then
        wanted = true
        break
      end
    end
    if pack.class and class and pack.class ~= class then -- class unknown this early: load it, the module checks again
      self.status[key] = "class"
    elseif not wanted or pack.only then
      self.status[key] = "off"
    else
      self:Load(key)
    end
  end
end

function Packs:Status(key)
  return self.status[key] or "off"
end

function Packs:IsLoaded(key)
  return self.status[key] == "loaded"
end

-- What the settings window says about a module:
--   "on"        running
--   "off"       switched off
--   "starting"  switched on, runs after a reload
--   "stopping"  switched off, still running until a reload
--   "disabled"  its pack is turned off in the game's AddOns list
--   "missing"   its pack is not installed
--   "failed"    its pack failed to load
function Packs:ModuleState(id)
  local entry = Catalogue:Get(id)
  if not entry then return "off" end
  local on = ns:IsModuleEnabled(id)
  local module = ns:GetModule(id)
  local running = module and module.enabled or false
  if running then return on and "on" or "stopping" end
  if not on then return "off" end
  local st = self:Status(entry.pack)
  -- the pack loaded but its file errored before the module registered
  if st == "loaded" and not module then return "failed" end
  if st == "disabled" or st == "missing" or st == "failed" then return st end
  return "starting"
end
