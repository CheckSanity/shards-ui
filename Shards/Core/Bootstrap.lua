local addonName, ns = ...

-- Startup wiring. Loaded last so every module has registered itself.

local Boot = {}

--------------------------------------------------------------------------
-- UI scale, linked with the game's own setting (Options > Graphics > UI Scale,
-- CVars "useUiScale" / "uiScale").
--   * Off by default: the game's setting rules and we change nothing.
--   * When the user sets a scale in Shards, we write it to the game's CVars
--     too, so both places show the same value.
--   * The game's slider stops at 0.64. Smaller values (handhelds) are applied
--     by Shards directly and re-applied whenever the game resets the scale.
--   * Moving the game's slider afterwards updates our value; unticking the
--     game's "Use UI Scale" hands control back to the game.
--   * Desktop and each gamepad size keep their own; Laptop starts at 0.8, Handheld at 0.96.
--------------------------------------------------------------------------

local Scale = { MIN = 0.4, MAX = 1.15, GAME_MIN = 0.64, GAME_MAX = 1.0 }
ns.Scale = Scale

local function general() return ns.db.profile.general end
local function near(a, b) return a and b and math.abs(a - b) < 0.005 end
local function gameCVar() return tonumber(GetCVar("uiScale")) end
local function gameEnabled() return GetCVarBool("useUiScale") end

function Scale:IsOverridden()
  return general().useCustomScale
end

-- Value to show in the config: ours when overriding, else the game's.
function Scale:Get()
  if self:IsOverridden() then return general().uiScale end
  if gameEnabled() then return gameCVar() or UIParent:GetScale() end
  return UIParent:GetScale()
end

function Scale:Apply()
  if not self:IsOverridden() then return end
  local value = general().uiScale
  ns:RunAfterCombat(function()
    if not near(UIParent:GetScale(), value) then UIParent:SetScale(value) end
    self:Announce()
  end)
end

-- Another scale breaks lines elsewhere, so a text can need one more than when it was measured. SCALE_CHANGED: whoever
-- lays out by GetStringHeight does it again. Once for a change, on the next frame.
function Scale:Announce()
  if self.telling then return end
  self.telling = true
  C_Timer.After(0, function()
    self.telling = nil
    local _, height = GetPhysicalScreenSize()
    local now = ("%.4f/%d"):format(UIParent:GetEffectiveScale(), height)
    if now == self.told then return end
    self.told = now
    ns:FireCallback("SCALE_CHANGED")
  end)
end

-- Set from Shards' config: store it, mirror it into the game's setting. later: a slider on its
-- way, applied when it has stood still for a moment (each time lays out the whole interface).
function Scale:Set(value, later)
  value = math.max(self.MIN, math.min(self.MAX, value))
  local g = general()
  g.useCustomScale = true
  g.uiScale = value
  if self.timer then self.timer:Cancel(); self.timer = nil end
  if not later then return self:Write() end
  self.timer = C_Timer.NewTimer(0.3, function()
    self.timer = nil
    self:Write()
  end)
end

function Scale:Write()
  ns:RunAfterCombat(function()
    if not self:IsOverridden() then return end -- given back to the game meanwhile
    local value = general().uiScale
    local cvarValue = math.max(self.GAME_MIN, math.min(self.GAME_MAX, value))
    self.lastCVar = cvarValue -- so our own write isn't mistaken for the user moving the game slider
    self.synced = true
    -- the game reports each of these at once: between them its switch may still be off,
    -- which is not the player turning it off
    self.writing = true
    SetCVar("uiScale", tostring(cvarValue)) -- the value first: the switch alone would bring the old one
    SetCVar("useUiScale", "1")
    self.writing = false
    self:Apply() -- covers values outside the game's range
  end)
end

-- Give control back to the game's setting.
function Scale:UseGameSetting()
  general().useCustomScale = false
  ns.db.global.scaleIsOurs = nil
  ns:RunAfterCombat(function()
    if gameEnabled() and gameCVar() then
      UIParent:SetScale(gameCVar())
    else
      ns:RequestReload() -- the game's automatic scale is only rebuilt on reload
    end
  end)
end

-- The game changed the scale (its slider, resolution, or our own SetCVar).
function Scale:OnGameScaleChanged()
  if not ns.db then return end -- before startup finished
  if self.writing then return end -- our own change, not finished
  if not self:IsOverridden() then return end
  -- the game reports its own old value while it starts: not the player's hand (it
  -- replaced Handheld's 96% with the desktop's 71%)
  if not self.synced then return end
  if not gameEnabled() then
    -- user unticked "Use UI Scale" in the game: stop fighting it
    general().useCustomScale = false
    ns.db.global.scaleIsOurs = nil
    return
  end
  local cvar = gameCVar()
  if cvar and not near(cvar, self.lastCVar) then
    -- user moved the game's slider: adopt it as our value
    general().uiScale = cvar
  end
  self.lastCVar = cvar
  self:Apply()
end

-- A layout without a scale of ours came back (from Laptop or Handheld): the game's own
-- setting as it was then.
function Scale:RestoreGame()
  local global = ns.db.global
  if global.gameScale and global.scaleIsOurs and not self:IsOverridden() then self:PutBack(global.gameScale) end
end

-- Shards' data is about to go (Core/Reset.lua): the game's own scale, if ours is on.
function Scale:GiveBack()
  local global, ours = ns.db.global, self:IsOverridden()
  general().useCustomScale = false
  if global.gameScale and (ours or global.scaleIsOurs) then self:PutBack(global.gameScale) end
end

function Scale:PutBack(game)
  local global = ns.db.global
  ns:RunAfterCombat(function()
    global.scaleIsOurs = nil
    self.synced = true
    if game.value then SetCVar("uiScale", game.value) end
    if game.use then SetCVar("useUiScale", game.use) end
    local scale = gameEnabled() and gameCVar() or (GetDefaultScale and GetDefaultScale())
    if scale and scale > 0 then UIParent:SetScale(scale) end
  end)
end

-- the scale this screen size starts with (nil: the game's setting)
function Scale:Default() return ns.Input:DefaultScale() end

function Scale:IsDefault()
  local default = self:Default()
  if default then return self:IsOverridden() and near(general().uiScale, default) end
  return not self:IsOverridden()
end

function Scale:Reset()
  if self:Default() then self:Set(self:Default()) else self:UseGameSetting() end
end

-- At login make the game's CVars agree with our stored value.
function Scale:Sync()
  self:RestoreGame()
  if not self:IsOverridden() then return end
  self:Set(general().uiScale)
end

ns:RegisterEvent("UI_SCALE_CHANGED", Scale, function()
  Scale:OnGameScaleChanged()
  Scale:Announce()
end)
ns:RegisterEvent("DISPLAY_SIZE_CHANGED", Scale, function() Scale:Announce() end)
ns:RegisterEvent("CVAR_UPDATE", Scale, function(_, _, name)
  if name == "uiScale" or name == "useUiScale" or name == "USE_UISCALE" then
    Scale:OnGameScaleChanged()
  end
end)

-- Startup. Our own ADDON_LOADED runs on a frame of its own (not the shared
-- event dispatcher): loading packs fires ADDON_LOADED again from inside it.
--   1. the input and screen size   2. load the packs this character needs, the pad's last
--   3. build the database (every loaded module's defaults)   4. OnInitialize
local loader = CreateFrame("Frame")
loader:RegisterEvent("ADDON_LOADED")
loader:SetScript("OnEvent", function(self, _, loaded)
  if loaded ~= addonName then return end
  self:UnregisterEvent("ADDON_LOADED")
  -- before the packs: the input and the screen size pick modules
  ns:SafeCall("Input:Resolve", ns.Input.Resolve, ns.Input)
  ns:SafeCall("Packs:LoadEnabled", ns.Packs.LoadEnabled, ns.Packs)
  ns.Input:LoadPad()
  ns.Database:Init()
  ns.Theme:UseFontSet()
  ns.CVars:RememberDisk() -- what is safely saved, before anything adds to it (CVars.lua "Kept settings")
  ns:InitializeModules()
end)

ns:RegisterEvent("PLAYER_LOGIN", Boot, function()
  Scale:Sync()
  ns.Input:Watch()
  -- game settings changed by modules that are now off go back first
  ns:SafeCall("CVars:RestoreDisabled", ns.CVars.RestoreDisabled, ns.CVars)
  ns:EnableModules()
  ns.Movers:RestoreAll()
  ns:Print("v" .. ns.version, ns.L["ADDON_LOADED_MSG"])
  ns.Input:SayMissing()
  for _, e in ipairs(ns.packErrors or {}) do ns:LogError("pack", e) end
  ns:SafeCall("Setup:Start", ns.Setup.Start, ns.Setup)
end)

ns:RegisterEvent("PLAYER_LOGOUT", Boot, function()
  -- logout and /reload: the game's config gets the player's own graphics back (CVars.lua "Kept settings")
  ns:SafeCall("CVars:PutBackAllKept", ns.CVars.PutBackAllKept, ns.CVars)
  ns.Database:Shutdown()
end)
