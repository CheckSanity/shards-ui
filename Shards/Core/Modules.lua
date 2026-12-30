local addonName, ns = ...

-- Module registry. Modules live in load-on-demand packs (see Core/Packs.lua)
-- and register with ns:NewModule when their pack loads. Their label, summary
-- and order come from the catalogue (Core/Catalogue.lua); their settings
-- schema (Core/Settings.lua) gives defaults and the settings page.

local L = ns.L
local modules = {}   -- [name] = module
local ordered = {}   -- modules sorted by .order
ns.modules = modules

local ModuleMixin = {}

function ModuleMixin:RegisterEvent(event, handler)
  ns:RegisterEvent(event, self, handler or event)
end

-- a UNIT_* event of one unit
function ModuleMixin:RegisterUnitEvent(event, unit, handler)
  ns:RegisterUnitEvent(event, unit, self, handler or event)
end

function ModuleMixin:UnregisterEvent(event)
  ns:UnregisterEvent(event, self)
end

function ModuleMixin:RegisterCallback(name, handler)
  ns:RegisterCallback(name, self, handler or name)
end

function ModuleMixin:IsEnabled()
  return self.enabled == true
end

function ModuleMixin:Debug(...)
  ns:Debug("[" .. self.name .. "]", ...)
end

-- Set a CVar through the guard: the old value is kept and put back when this
-- module is turned off (Core/CVars.lua).
function ModuleMixin:SetCVar(name, value)
  return ns.CVars:Set(self.name, name, value)
end

local function bindDB(module)
  local profile = ns.db.profile
  profile.modules[module.name] = profile.modules[module.name] or {}
  module.db = profile.modules[module.name]
end

--- Create and register a module.
-- info = { defaults, presets, settings, label?, description?, order? }
-- label / description / order default to the catalogue entry.
function ns:NewModule(name, info)
  assert(not modules[name], "Module already exists: " .. name)
  info = info or {}
  local entry = ns.Catalogue:Get(name)
  local module = Mixin({}, ModuleMixin)
  module.name = name
  module.catalogue = entry
  module.label = info.label or (entry and entry.label) or name
  module.description = info.description or (entry and entry.summary) or ""
  module.order = (entry and entry.order) or info.order or 100
  module.defaults = info.defaults or {}
  module.settings = info.settings
  if module.settings then ns.Settings:CollectDefaults(module.settings, module.defaults) end
  if module.defaults.enabled == nil then module.defaults.enabled = ns.Catalogue:DefaultEnabled(name) end

  -- defaults per layout (ns.Input:Layout()), e.g. { desktop = {...}, handheld = {...} }
  module.presets = info.presets
  -- defaults that differ with a gamepad, e.g. { fadeIdle = false } (a row can say padDefault itself)
  module.padDefaults = info.padDefaults
  -- keys without a settings row that the gamepad keeps apart (Shards_Gamepad/Core/Profile.lua)
  module.padKeys = info.pad

  modules[name] = module
  table.insert(ordered, module)
  table.sort(ordered, function(a, b) return a.order < b.order end)

  -- registered after the database is ready (a pack loaded late): catch up
  if ns.db and ns.db.profile then
    ns.Database:AdoptModule(name)
    bindDB(module)
  end
  return module
end

function ns:GetModule(name)
  return modules[name]
end

function ns:IterateModules()
  return ipairs(ordered)
end

-- Is a module on in the current profile? Works for modules whose pack is not
-- loaded (reads the saved value, else the catalogue default).
function ns:IsModuleEnabled(name)
  local profile = ns.db and ns.db.profile or ns.Packs:RawProfile()
  local saved = profile and profile.modules and profile.modules[name]
  if saved and saved.enabled ~= nil then return saved.enabled end
  return ns.Catalogue:DefaultEnabled(name)
end

-- Lifecycle (called from Bootstrap) ---------------------------------------

function ns:InitializeModules()
  for _, module in ipairs(ordered) do
    bindDB(module)
    if module.OnInitialize then
      self:SafeCall(module.name .. ":OnInitialize", module.OnInitialize, module)
    end
  end
end

function ns:EnableModules()
  for _, module in ipairs(ordered) do
    -- a module for the other input stays off (its pack may be loaded for a sibling:
    -- Action Bars and Gamepad Bars share one)
    local fits = not ns.Catalogue:Get(module.name) or ns.Catalogue:FitsInput(module.name)
    if module.db.enabled and fits and not module.enabled then
      module.enabled = true
      if module.OnEnable then
        self:SafeCall(module.name .. ":OnEnable", module.OnEnable, module)
      end
    end
  end
  ns.modulesStarted = true
end

-- Persist the switch; it applies after /reload (packs load at startup and
-- replacing Blizzard frames can't be undone live). The settings window shows
-- a reload banner; `quiet` skips the popup.
function ns:SetModuleEnabled(name, enabled, quiet)
  if not ns.Catalogue:Get(name) and not modules[name] then
    self:Printf(L["UNKNOWN_MODULE"], tostring(name))
    return false
  end
  enabled = enabled and true or false
  local profile = ns.db.profile
  profile.modules[name] = profile.modules[name] or {}
  profile.modules[name].enabled = enabled
  local module = modules[name]
  ns.Reload:Track("module:" .. name, module and module.enabled or false, enabled)
  self:FireCallback("MODULE_TOGGLED", name, enabled)
  if not quiet then self:RequestReload() end
  return true
end

-- Rebind module.db after a profile switch (values only take effect after reload).
ns:RegisterCallback("PROFILE_CHANGED", modules, function()
  for _, module in ipairs(ordered) do bindDB(module) end
end)

function ns:RequestReload()
  StaticPopupDialogs["SHARDS_RELOAD"] = StaticPopupDialogs["SHARDS_RELOAD"] or {
    text = ns.title .. "\n" .. L["RELOAD_REQUIRED"],
    button1 = RELOADUI or "Reload UI",
    button2 = LATER or "Later",
    reload = true,
    OnAccept = function() ns.Reload:Now() end,
    timeout = 0,
    whileDead = true,
    hideOnEscape = true,
  }
  ns.Popup:Show("SHARDS_RELOAD")
end

--------------------------------------------------------------------------
-- Reload tracking: settings that only apply after /reload. The settings
-- window shows a banner while anything is pending.
--   Reload:Track(key, valueAtLogin, valueNow)
--------------------------------------------------------------------------

local Reload = { pending = {}, count = 0 }
ns.Reload = Reload

function Reload:Track(key, atLogin, now)
  local was = self.pending[key] ~= nil
  local differs = atLogin ~= now
  if differs then self.pending[key] = true else self.pending[key] = nil end
  if was ~= differs then
    self.count = self.count + (differs and 1 or -1)
  end
  ns:FireCallback("RELOAD_PENDING", self.count)
end

-- Every reload of ours. The game may refuse it from our code (a button pressed with the pad): then
-- a question whose yes is a secure button (Popup.lua), or with a mouse a line that says what to do.
function Reload:Now()
  if self.coming then return end -- that button is doing it
  ReloadUI()
  C_Timer.After(0.5, function()
    if not ns.Popup:PadUI() or InCombatLockdown() then return self:Say() end
    ns.Popup:Ask({ text = "The UI has to reload to finish the change.", acceptText = "Reload UI", cancelText = "Later", reload = true })
  end)
end

function Reload:Say()
  ns:Print("The game didn't let Shards reload the UI. Type /reload to finish the change.")
end

function Reload:Count()
  return self.count
end

function Reload:IsPending(key)
  return self.pending[key] ~= nil
end

--------------------------------------------------------------------------
-- Preview mode: modules show sample data (unit frames, cast bars, ...).
-- Toggled by /shards preview, module settings pages and Edit Mode.
-- Modules listen to the PREVIEW_CHANGED callback.
--------------------------------------------------------------------------

ns.previewActive = false

function ns:SetPreview(enabled)
  enabled = enabled and true or false
  if enabled and InCombatLockdown() then
    self:Print(L["IN_COMBAT"])
    return
  end
  if self.previewActive == enabled then return end
  self.previewActive = enabled
  self:FireCallback("PREVIEW_CHANGED", enabled)
end

-- Secure frames can't be changed in combat: leave preview as combat starts.
ns:RegisterEvent("PLAYER_REGEN_DISABLED", ns.modules, function()
  if ns.previewActive then ns:SetPreview(false) end
end)

-- Is a module actually running? During login (OnEnable of others) that is
-- its saved switch with its pack loaded; afterwards whether it really runs,
-- so a switch waiting for a reload doesn't count. False when its pack is
-- disabled, missing or failed. Use it before hiding a Blizzard frame that
-- "the other module" replaces.
function ns:IsModuleActive(name)
  local module = modules[name]
  if not module then return false end
  if ns.modulesStarted then return module.enabled == true end
  if ns.Catalogue:Get(name) and not ns.Catalogue:FitsInput(name) then return false end
  return (module.db and module.db.enabled) and true or false
end
