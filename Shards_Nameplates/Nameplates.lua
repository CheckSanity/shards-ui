local ns = Shards -- the core's namespace (this file is part of a load-on-demand pack)

-- Nameplates — design board "Nameplates · design &
-- prototype". Our plate (Plate.lua) sits on Blizzard's plate frame, whose own
-- drawing is hidden; Blizzard keeps clicking, tab and soft-targeting.
-- Enemies only. Over friendly players and NPCs everything is the game's own
-- (its friendly plates, or names over heads), set in the game's own options:
-- Shards never draws there and never changes those switches by itself. Rows for
-- them are in the gamepad's settings only (section "Names"), where the game's
-- options are a long way off; a row writes what the player picks. Nothing that reaches every plate at once may be
-- called either: C_NamePlate.SetNamePlateSize also resizes friendly plates
-- and cuts their names. The first run only turns enemy plates on; after that
-- the game's switches and the rows here are the same thing.

local Theme = ns.Theme
local Plate = ns.Plate
local Plain = ns.Compat.Plain

--------------------------------------------------------------------------
-- The game's own plate switches (console settings), shown in the "Game"
-- section. Every change goes through M:SetCVar (the CVar guard): what
-- Shards changed is put back when the module is turned off.
--------------------------------------------------------------------------

local CVars = ns.CVars

-- the game's floating names over heads (Blizzard's Names options; drawn by
-- the game: on or off only). Yours and enemies' only: friendly players and
-- NPCs (guild names and titles too) are left to the game's options.
-- Only the groups this client has are offered.
local NAME_GROUPS = {
  { "own", "Your name", { "UnitNameOwn" } },
  { "enemyPlayer", "Enemy players", { "UnitNameEnemyPlayerName" } },
  { "enemyPet", "Enemy pets", { "UnitNameEnemyPetName", "UnitNameEnemyMinionName" } },
  { "enemyGuardian", "Enemy guardians", { "UnitNameEnemyGuardianName" } },
  { "enemyTotem", "Enemy totems", { "UnitNameEnemyTotemName" } },
}
local NAME_KEYS = {} -- [chip key] = its game settings
for _, g in ipairs(NAME_GROUPS) do NAME_KEYS[g[1]] = g[3] end

local function hasGroup(keys)
  for _, key in ipairs(keys) do
    if CVars:Exists(key) then return true end
  end
  return false
end

-- a group is "on" if any of its settings is on; switching sets them all
local function groupOn(keys)
  for _, key in ipairs(keys) do
    if CVars:Get(key) == "1" then return true end
  end
  return false
end

-- unchanged: none of them differs from the value it had before Shards
local function groupIsDefault(keys)
  for _, key in ipairs(keys) do
    local orig = CVars:Original(key)
    if orig ~= nil and orig ~= CVars:Get(key) then return false end
  end
  return true
end

-- back to the values from before Shards (after combat: plate settings are protected)
local function groupReset(m, keys)
  if InCombatLockdown() then
    ns:RunAfterCombat(function() groupReset(m, keys) end)
    return
  end
  for _, key in ipairs(keys) do
    if CVars:Original(key) ~= nil then CVars:Restore(key) end
  end
  m:ApplySettings()
end

-- an on / off row for one or more game settings. default: Shards' own (what the first
-- run sets); without one, the default is the game's value from before Shards
local function cvarRow(key, keys, label, desc, default)
  local row = { key = key, type = "toggle", cvar = keys[1], label = label, desc = desc, default = default,
    show = function() return hasGroup(keys) end,
    get = function() return groupOn(keys) end,
    set = function(m, v) m:SetCVarGroup(keys, v) end }
  if default == nil then
    row.isDefault = function() return groupIsDefault(keys) end
    row.reset = function(m) groupReset(m, keys) end
  end
  return row
end

-- its maximum and description are set in OnEnable (UpdateDistanceRow): the
-- client's real limit is only known once a value has been tried
local DISTANCE_ROW = { key = "maxDistance", type = "range", cvar = "nameplateMaxDistance", label = "Distance",
  min = 10, max = 100, step = 1, unit = "yd",
  desc = "Plates show for units within this distance, up to what this client allows.",
  show = function() return CVars:Exists("nameplateMaxDistance") end,
  get = function() return tonumber(CVars:Get("nameplateMaxDistance")) or 20 end,
  set = function(m, v) m:SetDistance(v, true) end, -- quiet: no chat line per step
  isDefault = function() return groupIsDefault({ "nameplateMaxDistance" }) end,
  reset = function(m) groupReset(m, { "nameplateMaxDistance" }) end }

-- its chips (only the groups this client has) are filled in OnEnable
local NAMES_ROW
NAMES_ROW = { key = "names", type = "chips", cvar = "UnitNameOwn", label = "Names over heads", items = {},
  desc = "The game's own floating names, drawn by the game (on or off only): yours and enemies'. Those over friendly players and NPCs are in the game's options.",
  show = function() return #NAMES_ROW.items > 0 end,
  get = function(m, key) return groupOn(NAME_KEYS[key] or {}) end,
  set = function(m, v, key) if NAME_KEYS[key] then m:SetCVarGroup(NAME_KEYS[key], v) end end,
  isDefault = function(m, key)
    for _, it in ipairs(NAMES_ROW.items) do
      if (not key or key == it[1]) and not groupIsDefault(NAME_KEYS[it[1]]) then return false end
    end
    return true
  end,
  reset = function(m, key)
    for _, it in ipairs(NAMES_ROW.items) do
      if not key or key == it[1] then groupReset(m, NAME_KEYS[it[1]]) end
    end
  end }

-- Names of NPCs and monsters: the same five answers as in the game's options, written the
-- way it writes them (Blizzard_SettingsDefinitions_Frame/Nameplates.lua, "NPC Names")
local NPC_KEYS = { "UnitNameFriendlySpecialNPCName", "UnitNameHostleNPC", "UnitNameInteractiveNPC", "UnitNameNPC",
  "ShowQuestUnitCircles" }
local NPC_NAMES = { -- the values of NPC_KEYS
  quest    = { "1", "0", "0", "0", "0" },
  hostile  = { "1", "1", "0", "0", "1" },
  interact = { "1", "1", "1", "0", "1" },
  all      = { "0", "0", "0", "1", "1" },
  none     = { "0", "0", "0", "0", "1" },
}

local function npcNames()
  if CVars:Get("UnitNameNPC") == "1" then return "all" end
  if CVars:Get("UnitNameFriendlySpecialNPCName") ~= "1" then return "none" end
  if CVars:Get("UnitNameHostleNPC") ~= "1" then return "quest" end
  return CVars:Get("UnitNameInteractiveNPC") == "1" and "interact" or "hostile"
end

local NPC_ROW = { key = "npcNames", type = "select", cvar = "UnitNameNPC", label = "NPCs and monsters", width = 260,
  options = { { "none", "No names" }, { "quest", "Quest NPCs" }, { "hostile", "Quest NPCs and hostile" },
    { "interact", "Quest, hostile and services" }, { "all", "Everyone" } },
  desc = "Whose name the game writes over the head, also where a nameplate no longer reaches.",
  show = function() return CVars:Exists("UnitNameNPC") end,
  get = npcNames,
  set = function(m, v)
    for i, key in ipairs(NPC_KEYS) do
      if NPC_NAMES[v] and CVars:Exists(key) then m:SetCVar(key, NPC_NAMES[v][i]) end
    end
  end,
  isDefault = function() return groupIsDefault(NPC_KEYS) end,
  reset = function(m) groupReset(m, NPC_KEYS) end }

local function onPad(row) row.pad = "shared"; return row end

local SETTINGS = {
  { section = "Preview", desc = "Example plates with your settings: a mob with threat on you, your target and a minor mob.",
    custom = function(m, parent, width) return m:BuildPreview(parent, width) end },

  { section = "Who gets what", pad = "shared", cvar = true,
    desc = "The game's own switches: changed in its options or with its keys, they change here too." },
  { key = "showEnemies", type = "toggle", cvar = "nameplateShowEnemies", default = true, label = "Enemy plates",
    desc = "Shards' plates over enemies (the game's V key).",
    set = function(m, v) m:SetCVarGroup({ "nameplateShowEnemies" }, v) end },

  { section = "Size" },
  { key = "width", type = "range", label = "Width", min = 80, max = 200, step = 2, unit = "px",
    desc = "Width of an enemy plate. The clickable area follows it." },
  { key = "height", type = "range", label = "Height", min = 4, max = 20, step = 1, unit = "px",
    desc = "Height of the health bar." },
  { key = "targetScale", type = "range", label = "Target size", default = 1.15, min = 1, max = 1.6, step = 0.05,
    scale = 100, unit = "%", desc = "Your target's plate is this much larger, and brighter." },
  { key = "otherAlpha", type = "range", label = "Others' opacity", default = 0.65, min = 0.3, max = 1, step = 0.05,
    scale = 100, unit = "%", desc = "Plates that aren't your target, while you have one." },
  { key = "minorWidth", type = "range", label = "Minor mob width", default = 0.6, min = 0.3, max = 1, step = 0.05,
    scale = 100, unit = "%", desc = "Critters and minor mobs get a smaller plate: this share of the normal width." },
  { key = "totemBars", type = "toggle", label = "Enemy totems as bars", default = true,
    desc = "Enemy totems get a small plate with a health bar, easy to spot and target (PvP). Off: only their name." },

  { section = "Text" },
  { key = "healthText", type = "choice", label = "Health %", default = "target",
    options = { { "none", "Never" }, { "target", "Target only" }, { "all", "All plates" } },
    desc = "Health percentage at the right end of the bar." },
  { key = "showLevel", type = "toggle", label = "Level", default = true,
    desc = "Coloured by difficulty; ?? for bosses and mobs far above you." },
  { key = "showMark", type = "toggle", label = "Elite, rare and boss mark", default = true,
    desc = "A small icon before the name." },
  { key = "classColors", type = "toggle", label = "Class colours", default = true,
    desc = "Enemy players' plates in their class colour, muted." },
  { key = "raidMarks", type = "toggle", label = "Raid marks", default = true,
    desc = "Skull, cross and the other marks, left of the bar." },

  { section = "Threat marker", pad = "follow", toggle = "threat",
    desc = "A dot after the name while a mob is on you (or, as a tank, while it is on someone else); half strength while that is about to change." },
  { key = "threatMode", type = "choice", label = "Your role", default = "auto",
    options = { { "auto", "Automatic" }, { "tank", "Tank" }, { "damage", "Damage or healing" } },
    desc = "Automatic: tank in Defensive Stance, Bear Form or with Righteous Fury." },

  { section = "Casts and auras" },
  { key = "castBar", type = "toggle", label = "Cast bars", default = true,
    desc = "Under the health bar, with the spell's name. Casts you can't interrupt have their own colour." },
  { key = "castTarget", type = "toggle", label = "Cast target", default = true,
    desc = "Who the spell is aimed at, after its name.",
    enable = function(m) return m.db.castBar ~= false end },
  { key = "castIcon", type = "toggle", label = "Spell icon", default = false,
    desc = "The spell's icon left of the cast bar.",
    enable = function(m) return m.db.castBar ~= false end },
  { key = "comboPoints", type = "toggle", label = "Combo points", default = true,
    desc = "Your combo points as a row of pips under the health bar of the enemy that holds them (and empty pips on your target when it holds none). Rogues, and druids in Cat Form.",
    show = function() return ns.Combo.UsesPoints() end },
  { key = "debuffs", type = "toggle", label = "Auras", default = true,
    desc = "Above the name: your debuffs, then the enemy's own buffs (see Enemy buffs)." },
  { key = "enemyBuffs", type = "choice", label = "Enemy buffs", default = "short",
    options = { { "none", "None" }, { "short", "Short" }, { "removable", "Removable" }, { "all", "All" } },
    desc = "Buffs on enemies after your debuffs. Short: those that last a minute or less, such as shields and cooldowns. Removable: magic and others you can dispel or steal.",
    enable = function(m) return m.db.debuffs ~= false end },
  { key = "maxDebuffs", type = "range", label = "Max auras", default = 5, min = 1, max = 8, step = 1,
    desc = "Per plate.", enable = function(m) return m.db.debuffs ~= false end },
  { key = "debuffSize", type = "range", label = "Aura size", default = 20, min = 12, max = 28, step = 1, unit = "px",
    enable = function(m) return m.db.debuffs ~= false end },

  { section = "Game", cvar = true,
    desc = "The game's own nameplate switches, the same as in its options and on V. Friendly players and NPCs are set in the game's options only. Turning Nameplates off puts back any that Shards changed." },
  onPad(cvarRow("showAll", { "nameplateShowAll" }, "Always show plates", "Off: plates only show in combat.", true)),
  onPad(cvarRow("showMinions", { "nameplateShowEnemyMinions" }, "Enemy pets and minions",
    "Plates for enemy pets, guardians and summoned minions.")),
  onPad(cvarRow("showMinus", { "nameplateShowEnemyMinus" }, "Enemy minor mobs", "Plates for critters and other minor mobs.")),
  cvarRow("showTotems", { "nameplateShowEnemyTotems" }, "Enemy totems", "Plates for enemy totems."),
  { key = "motion", type = "choice", cvar = "nameplateMotion", label = "Plate placement",
    options = { { "1", "Stacked" }, { "0", "Overlapping" } },
    desc = "Stacked: plates move apart so none hides another. Overlapping: each stays over its unit.",
    show = function() return CVars:Exists("nameplateMotion") end,
    get = function() return CVars:Get("nameplateMotion") end,
    set = function(m, v) m:SetCVar("nameplateMotion", v) end,
    isDefault = function() return groupIsDefault({ "nameplateMotion" }) end,
    reset = function(m) groupReset(m, { "nameplateMotion" }) end },
  onPad(DISTANCE_ROW),
  NAMES_ROW,

  { section = "Names", only = "pad", pad = "shared", cvar = true,
    desc = "The game's own names over heads and friendly plates, the same switches as in its options." },
  NPC_ROW,
  cvarRow("enemyNames", { "UnitNameEnemyPlayerName" }, "Enemy players' names",
    "The game's name over an enemy player's head, also where a nameplate no longer reaches."),
  cvarRow("friendNames", { "UnitNameFriendlyPlayerName" }, "Friendly players' names",
    "The game's name over a friendly player's head."),
  cvarRow("friendPlates", { "nameplateShowFriendlyPlayers" }, "Friendly nameplates",
    "The game's own plates over friendly players. Off: only their name, if it is on."),
}

local M = ns:NewModule("Nameplates", {
  settings = SETTINGS,
  defaults = {
    width = 140,            -- (also set by the layout presets)
    height = 7,
    gameSet = false,        -- the game's switches set once, at the first run
  },
  presets = {
    desktop = { width = 140, height = 7 },
    handheld = { width = 115, height = 7 },
  },
})

local plates = {}  -- [unit] = our plate

--------------------------------------------------------------------------
-- Which kind of plate a unit gets
--------------------------------------------------------------------------

local TOTEM_TYPE = 11 -- creature type id (the name is localised)
local function isTotem(unit)
  local name, id = UnitCreatureType(unit)
  if Plain(id) then return Plain(id) == TOTEM_TYPE end
  local t = Plain(name)
  return t == "Totem"
end

function M:KindFor(unit)
  if isTotem(unit) then return self.db.totemBars ~= false and "minor" or "name" end -- enemy totems
  local class = Plain(UnitClassification(unit))
  if class == "minus" or class == "trivial" then return "minor" end
  return "normal"
end

--------------------------------------------------------------------------
-- Threat: "aggro" (orange), "warn" (amber) or nil
--------------------------------------------------------------------------

local RIGHTEOUS_FURY = 25780

function M:IsTank()
  local mode = self.db.threatMode
  if mode == "tank" then return true end
  if mode == "damage" then return false end
  if self.tankCache ~= nil then return self.tankCache end
  local _, class = UnitClass("player")
  local form = GetShapeshiftFormID and Plain(GetShapeshiftFormID())
  local tank = false
  if class == "WARRIOR" then
    tank = form == 18 -- Defensive Stance
  elseif class == "DRUID" then
    tank = form == 5 or form == 8 -- Bear / Dire Bear Form
  elseif class == "PALADIN" then
    -- your buffs are hidden in a fight: the last answer stands
    if C_Secrets.ShouldAurasBeSecret() then return self.furyOn or false end
    tank = C_UnitAuras.GetPlayerAuraBySpellID(RIGHTEOUS_FURY) ~= nil
    self.furyOn = tank
  end
  self.tankCache = tank
  return tank
end

function M:ThreatFor(unit)
  if not self.db.threat then return nil end
  local status = Plain(UnitThreatSituation("player", unit))
  if status == nil then return nil end
  if self:IsTank() then
    if status == 3 then return nil end
    if status == 2 then return "warn" end
    -- on the threat list but not on you: lost it (only while it fights)
    if Plain(UnitAffectingCombat(unit)) then return "aggro" end
    return nil
  end
  if status >= 2 then return "aggro" end
  if status == 1 then return "warn" end
  return nil
end

--------------------------------------------------------------------------
-- Plates
--------------------------------------------------------------------------

local function isTarget(unit)
  return Plain(UnitIsUnit(unit, "target")) and true or false
end

-- friendly units: Shards leaves them alone (Blizzard's plate as it is: name,
-- guild). Watched so a duel opponent gets our plate.
local friends = {}
local setBlizzardHidden, setHitArea -- below

-- a friend now: drop our plate, give Blizzard's back
local function hideFriend(unit)
  local p = plates[unit]
  if p then
    local plate = C_NamePlate.GetNamePlateForUnit(unit)
    setBlizzardHidden(p.blizzard, plate, false)
    setHitArea(plate, nil)
    p.blizzard = nil
    p:ClearUnit()
  end
  plates[unit] = nil
  friends[unit] = true
  if M.mouseUnit == unit then M.mouseUnit = nil end
end

-- what UNIT_FLAGS may change in a plate's look: can you attack it, did someone else tag it
local function flagsOf(unit)
  return ns.Compat.Attackable(unit), Plain(UnitIsTapDenied(unit)) and true or false
end

function M:Refresh(unit)
  local p = plates[unit]
  if not p then return end
  if ns.Compat.Friendly(unit) then hideFriend(unit) return end -- a duel opponent is an enemy
  p.attackable, p.tapped = flagsOf(unit)
  p:SetUnit(unit, self.db, isTarget(unit), self:KindFor(unit))
  self:UpdateState(unit)
  self:ComboFor(unit)
end

-- target size, ring and opacity
function M:UpdateState(unit)
  local p = plates[unit]
  if not p then return end
  local target = isTarget(unit)
  if target ~= p.isTarget then
    p:Layout(self.db, target, p.kind)
    p:ApplyFill()
    p:ResetHealth()
    p:UpdateCast()
    self:ComboFor(unit)
  end
  p:UpdateRing(self:ThreatFor(unit), self.mouseUnit == unit)
  local alpha = 1
  if UnitExists("target") and not target and p.kind ~= "name" then alpha = self.db.otherAlpha end
  p:SetAlpha(alpha)
end

-- its name or level changed (or the game only knows them now)
function M:UpdateName(unit)
  local p = plates[unit]
  if self:KindFor(unit) ~= p.kind then self:Refresh(unit) return end
  p:UpdateName()
  p:Layout(self.db, p.isTarget, p.kind)
end

function M:UpdateThreat()
  for unit, p in pairs(plates) do p:UpdateRing(self:ThreatFor(unit), self.mouseUnit == unit) end
end

function M:UpdateAllStates()
  for unit in pairs(plates) do self:UpdateState(unit) end
end

--------------------------------------------------------------------------
-- Combo points (rogues, druids in Cat Form): pips on your target's plate
-- (empty when it holds none), and on whichever other enemy holds them, so
-- you always see where your points are. The counts are the game's per-unit
-- ones (ns.Combo.Points, ns.Combo.OnUnit).
--------------------------------------------------------------------------

local comboState = {}

local function comboOn()
  return M.db.comboPoints ~= false and ns.Combo.UsesPoints()
end

local function comboOf(unit)
  if isTarget(unit) then return ns.Combo.ForTarget(comboState) end
  return ns.Combo.OnUnit(unit)
end

-- one plate (it became the target, or was redrawn)
function M:ComboFor(unit)
  local p = plates[unit]
  if not p then return end
  if comboOn() then p:SetCombo(comboOf(unit)) else p:SetCombo(nil) end
end

-- the points changed (or the target): redraw every plate
function M:UpdateCombo()
  local on = comboOn()
  for unit, p in pairs(plates) do
    if on then p:SetCombo(comboOf(unit)) else p:SetCombo(nil) end
  end
end

-- Blizzard's drawing on a plate: invisible on enemies (its frame keeps
-- working), untouched on friends. Blizzard pools these frames apart from the
-- plates, so ours is put back as soon as its enemy is gone (OnPlateRemoved):
-- a friend never gets one we changed.
local BLIZZARD_WIDGETS = { "WidgetContainer", "SoftTargetFrame" }

function setBlizzardHidden(uf, plate, hide)
  if not uf then return end
  if not uf.shardsHooked then
    uf.shardsHooked = true
    hooksecurefunc(uf, "SetAlpha", function(self, a)
      if not self.shardsHide or self.shardsSetting or a == 0 then return end
      self.shardsSetting = true
      self:SetAlpha(0)
      self.shardsSetting = false
    end)
  end
  if (uf.shardsHide and true or false) == hide then return end
  uf.shardsHide = hide
  -- keep Blizzard's soft-target / interact icon and quest or escort widgets
  -- visible: on the plate itself while the frame is invisible
  for _, key in ipairs(BLIZZARD_WIDGETS) do
    local w = uf[key]
    if w and w.SetParent then pcall(w.SetParent, w, hide and plate or uf) end
  end
  uf.shardsSetting = true
  uf:SetAlpha(hide and 0 or 1)
  uf.shardsSetting = false
end

-- the clickable area of one enemy plate: our plate p (the name above it
-- included); nil: Blizzard's own again. Per plate, so friendly ones keep the
-- game's. In combat the game allows it only on the tick a unit gets its plate.
-- (Blizzard sets its own each time a plate gets a unit, so a reused plate is clean)
function setHitArea(plate, p)
  if not (plate and plate:CanChangeHitTestPoints()) then return end
  if p then
    plate:SetHitTestPoints({
      { point = "TOPLEFT", relativeTo = p, relativePoint = "TOPLEFT", offsetX = -10, offsetY = 16 },
      { point = "BOTTOMRIGHT", relativeTo = p, relativePoint = "BOTTOMRIGHT", offsetX = 10, offsetY = -8 },
    })
  elseif plate.UnitFrame then
    plate.UnitFrame:UpdateHitTestArea(NamePlateSetupOptions)
  end
end

function M:OnPlateAdded(unit)
  local plate = C_NamePlate.GetNamePlateForUnit(unit)
  if not plate then return end -- friendly plates in instances: Blizzard's
  self:Listen(unit)
  -- widget-only plates and game objects (nodes, chests): nothing of ours to draw
  if (UnitNameplateShowsWidgetsOnly and Plain(UnitNameplateShowsWidgetsOnly(unit)))
    or (UnitIsGameObject and Plain(UnitIsGameObject(unit))) then return end
  friends[unit] = nil
  if ns.Compat.Friendly(unit) then hideFriend(unit) return end -- Blizzard's plate as it is
  setBlizzardHidden(plate.UnitFrame, plate, true)
  local p = plate.shardsPlate
  if not p then
    p = Plate.Create(plate)
    -- from the bottom, where Blizzard's bar sits: the plate's height is the game's
    p:SetPoint("CENTER", plate, "BOTTOM", 0, 15)
    plate.shardsPlate = p
  end
  p.blizzard = plate.UnitFrame
  plates[unit] = p
  self:Refresh(unit)
  if plates[unit] then setHitArea(plate, p) end
end

function M:OnPlateRemoved(unit)
  local p = plates[unit]
  if p then
    setBlizzardHidden(p.blizzard, p:GetParent(), false)
    p.blizzard = nil
    p:ClearUnit()
  end
  plates[unit] = nil
  friends[unit] = nil
  if self.mouseUnit == unit then self.mouseUnit = nil end
end

--------------------------------------------------------------------------
-- Events (own frame: unit events fire often)
--------------------------------------------------------------------------

local UNIT_EVENTS = {
  UNIT_HEALTH = "Health", UNIT_MAXHEALTH = "MaxHealth",
  UNIT_FLAGS = "Flags", -- leaving combat (threat clears); a duel starting / ending; tagged by someone else / freed
  UNIT_NAME_UPDATE = "Name", UNIT_LEVEL = "Name", UNIT_FACTION = "Refresh",
  UNIT_CLASSIFICATION_CHANGED = "Refresh",
  UNIT_THREAT_LIST_UPDATE = "Threat", UNIT_THREAT_SITUATION_UPDATE = "Threat",
  UNIT_AURA = "Auras",
  UNIT_SPELLCAST_START = "Cast", UNIT_SPELLCAST_STOP = "Cast", UNIT_SPELLCAST_FAILED = "Cast",
  UNIT_SPELLCAST_INTERRUPTED = "Cast", UNIT_SPELLCAST_DELAYED = "Cast",
  UNIT_SPELLCAST_CHANNEL_START = "Cast", UNIT_SPELLCAST_CHANNEL_STOP = "Cast", UNIT_SPELLCAST_CHANNEL_UPDATE = "Cast",
  UNIT_SPELLCAST_INTERRUPTIBLE = "Cast", UNIT_SPELLCAST_NOT_INTERRUPTIBLE = "Cast",
  UNIT_TARGET = "CastTarget",
}

local GLOBAL_EVENTS = {
  "NAME_PLATE_UNIT_ADDED", "NAME_PLATE_UNIT_REMOVED", "PLAYER_TARGET_CHANGED", "UPDATE_MOUSEOVER_UNIT",
  "RAID_TARGET_UPDATE", "UPDATE_SHAPESHIFT_FORM", "PLAYER_REGEN_ENABLED", "PLAYER_ENTERING_WORLD",
  "CVAR_UPDATE", -- Blizzard's plate switches changed (V, Shift+V, Interface options)
}

local function onEvent(_, event, unit)
  local handler = UNIT_EVENTS[event]
  if handler then
    if unit == "player" then
      if event == "UNIT_AURA" then
        -- (registered for paladins only) update only on a change
        if M.db.threatMode == "auto" then
          local before = M.furyOn or false
          M.tankCache = nil
          if M:IsTank() ~= before then M:UpdateThreat() end
        end
      elseif handler == "Threat" then
        M:UpdateThreat() -- your own threat changed
      end
      return
    end
    -- a friend (no plate of ours) that became attackable: a duel starting
    if unit and friends[unit] then
      if (handler == "Flags" or handler == "Refresh" or handler == "Name") and not ns.Compat.Friendly(unit) then
        M:OnPlateAdded(unit)
      end
      return
    end
    local p = unit and plates[unit]
    if not p then return end
    if handler == "Health" then p:UpdateHealth()
    elseif handler == "MaxHealth" then p:ResetHealth()
    elseif handler == "Threat" then p:UpdateRing(M:ThreatFor(unit), M.mouseUnit == unit)
    elseif handler == "Name" then M:UpdateName(unit)
    elseif handler == "Refresh" then M:Refresh(unit)
    elseif handler == "Flags" then
      -- became attackable or friendly again (duel), or tagged / freed by
      -- someone else: a whole new plate look (the colour is cached)
      local attackable, tapped = flagsOf(unit)
      if p.attackable ~= attackable or p.tapped ~= tapped then
        M:Refresh(unit)
      else
        p:UpdateRing(M:ThreatFor(unit), M.mouseUnit == unit)
      end
    elseif handler == "Auras" then p:UpdateAuras()
    elseif handler == "CastTarget" then p:UpdateCastTarget()
    elseif handler == "Cast" then p:UpdateCast(event) end
    return
  end
  if event == "NAME_PLATE_UNIT_ADDED" then M:OnPlateAdded(unit)
  elseif event == "NAME_PLATE_UNIT_REMOVED" then M:OnPlateRemoved(unit)
  elseif event == "PLAYER_TARGET_CHANGED" then M:UpdateAllStates()
  elseif event == "UPDATE_MOUSEOVER_UNIT" then
    -- only the plate the mouse left and the one it is on change (sweeping the
    -- camera over many units fires this every frame)
    local before = M.mouseUnit
    M.mouseUnit = nil
    if Plain(UnitExists("mouseover")) then
      for u in pairs(plates) do
        if Plain(UnitIsUnit(u, "mouseover")) then M.mouseUnit = u break end
      end
    end
    if before ~= M.mouseUnit then
      if before then M:UpdateState(before) end
      if M.mouseUnit then M:UpdateState(M.mouseUnit) end
    end
    if M.mouseUnit then M.mousePoll:Show() end
  elseif event == "CVAR_UPDATE" then
    -- same switches as Blizzard's (V, Shift+V, its options): our Game rows re-read them
    local name = type(unit) == "string" and unit:lower() or ""
    if (name:find("nameplate") or name:find("unitname")) and not M.cvarRedraw then
      M.cvarRedraw = true
      C_Timer.After(0.1, function()
        M.cvarRedraw = false
        M:RefreshPage()
      end)
    end
  elseif event == "RAID_TARGET_UPDATE" then
    for _, p in pairs(plates) do p:UpdateRaidIcon() end
  elseif event == "UPDATE_SHAPESHIFT_FORM" then
    M.tankCache = nil
    M:UpdateThreat()
  elseif event == "PLAYER_REGEN_ENABLED" or event == "PLAYER_ENTERING_WORLD" then
    if M.wantFarthest and not InCombatLockdown() then M.wantFarthest = false; M:SetDistance(100, true) end
    M:UpdateAllStates()
  end
end

local function run(...) ns:SafeCall("Nameplates:event", onEvent, ...) end

-- Each plate unit has its own listener, made the first time that unit shows and kept
-- (the game reuses nameplate1, 2...): the game sends only the units that have a plate.
local listeners = {}
function M:Listen(unit)
  if listeners[unit] then return end
  local f = CreateFrame("Frame")
  listeners[unit] = f
  f:SetScript("OnEvent", run)
  for event in pairs(UNIT_EVENTS) do f:RegisterUnitEvent(event, unit) end
end

--------------------------------------------------------------------------
-- Game settings: through the CVar guard (the module's SetCVar), out of
-- combat only (plate settings are protected in combat)
--------------------------------------------------------------------------

function M:SetCVar(key, value)
  if InCombatLockdown() then
    ns:RunAfterCombat(function() self:SetCVar(key, value) end)
    return
  end
  return CVars:Set(self.name, key, value)
end

function M:SetCVarGroup(keys, on)
  for _, key in ipairs(keys) do
    if CVars:Exists(key) then self:SetCVar(key, on and "1" or "0") end
  end
end

-- re-read the settings page (and the gamepad's window, the onboarding) after a
-- change made outside it (V, Shift+V, Blizzard's options)
function M:RefreshPage()
  local cfg = ns.Config
  local f = cfg and cfg.pages and cfg.pages[self.name]
  if f and f.schemaPage then f.schemaPage:Refresh() end
  ns:FireCallback("SETTING_CHANGED", self.name, "game")
end

--------------------------------------------------------------------------
-- Enable
--------------------------------------------------------------------------

function M:OnEnable()
  -- once: plates as far as this client allows (applied when in the world)
  if not self.db.distanceSet then self.db.distanceSet = true; self.wantFarthest = true end
  -- settings page: the names this client has, the distance it allows
  wipe(NAMES_ROW.items)
  for _, g in ipairs(NAME_GROUPS) do
    if hasGroup(g[3]) then table.insert(NAMES_ROW.items, { g[1], g[2] }) end
  end
  self:UpdateDistanceRow()
  -- first run only: plates over enemies, always shown. Friendly units stay as the game has them.
  -- After that Blizzard's controls (V, Shift+V, its options) and ours are the same switches.
  if not self.db.gameSet then
    self.db.gameSet = true
    self:SetCVar("nameplateShowEnemies", "1")
    self:SetCVar("nameplateShowAll", "1")
  end
  local f = CreateFrame("Frame")
  self.eventFrame = f
  -- yours: your threat colours every plate, a paladin's Righteous Fury makes a tank
  f:RegisterUnitEvent("UNIT_THREAT_LIST_UPDATE", "player")
  f:RegisterUnitEvent("UNIT_THREAT_SITUATION_UPDATE", "player")
  if select(2, UnitClass("player")) == "PALADIN" then f:RegisterUnitEvent("UNIT_AURA", "player") end
  for _, event in ipairs(GLOBAL_EVENTS) do pcall(f.RegisterEvent, f, event) end
  f:SetScript("OnEvent", run)

  -- mouse over has no "left" event: poll while one is set
  local poll = CreateFrame("Frame")
  poll:Hide()
  local elapsed = 0
  poll:SetScript("OnUpdate", function(self, dt)
    elapsed = elapsed + dt
    if elapsed < 0.1 then return end
    elapsed = 0
    if not UnitExists("mouseover") or not (M.mouseUnit and Plain(UnitIsUnit(M.mouseUnit, "mouseover"))) then
      local before = M.mouseUnit
      M.mouseUnit = nil
      if before then M:UpdateState(before) end
      self:Hide()
    end
  end)
  self.mousePoll = poll

  -- combo points: their own frame (power events fire often; player only)
  if ns.Combo.UsesPoints() then
    local combo = CreateFrame("Frame")
    ns.Combo.Register(combo)
    combo:SetScript("OnEvent", function(_, event, ...)
      ns:SafeCall("Nameplates:combo", M.UpdateCombo, M, event, ...)
    end)
    self.comboFrame = combo
  end

  -- plates already on screen (reload)
  if C_NamePlate and C_NamePlate.GetNamePlates then
    for _, plate in ipairs(C_NamePlate.GetNamePlates() or {}) do
      local unit = plate.namePlateUnitToken or (plate.UnitFrame and plate.UnitFrame.unit)
      if unit then self:OnPlateAdded(unit) end
    end
  end
end

-- settings changed: redraw every plate and the preview
function M:ApplySettings()
  for unit in pairs(plates) do self:Refresh(unit) end
  if self.previewBlock and self.previewBlock:IsVisible() then self.previewBlock:Refresh() end
  self:UpdateTest()
end

-- a row changed on the settings page (game-setting rows included)
function M:OnSettingChanged(key)
  if key == "threatMode" then self.tankCache = nil end
  self:ApplySettings()
end

--------------------------------------------------------------------------
-- Settings page: live preview plates at the top (the "Preview" section)
--------------------------------------------------------------------------

local PREVIEW_VARIANTS = { "threat", "target", "minor" }

function M:BuildPreview(parent, width)
  local box = CreateFrame("Frame", nil, parent, "BackdropTemplate")
  Theme:ApplyBackdrop(box, "void")
  box:SetSize(width, 120)
  box.plates = {}
  for i, variant in ipairs(PREVIEW_VARIANTS) do
    local p = Plate.Create(box)
    p:SetPoint("CENTER", box, "CENTER", (i - 2) * math.floor(width / 3), variant == "target" and 0 or -8)
    p.variant = variant
    box.plates[i] = p
  end
  function box:Refresh()
    for _, p in ipairs(self.plates) do p:ShowPreview(M.db, p.variant) end
  end
  box:SetScript("OnShow", function(b) b:Refresh() end)
  box:Refresh()
  self.previewBlock = box
  return box
end

-- the distance row: its maximum is the client's real limit once known
function M:UpdateDistanceRow()
  local max = tonumber(self.db.distanceLimit)
  DISTANCE_ROW.max = max and math.max(max, DISTANCE_ROW.min) or 100
  if max then
    DISTANCE_ROW.desc = ("Plates show for units within this distance. This client allows up to %d yards."):format(max)
  else
    DISTANCE_ROW.desc = "Plates show for units within this distance, up to what this client allows."
  end
end

--------------------------------------------------------------------------
-- /shards plates test: example plates in the middle of the screen, so the
-- look can be tuned without finding mobs. Again to hide them.
--------------------------------------------------------------------------

local TEST_VARIANTS = { "threat", "target", "locked", "minor" }
local function testX(i, width) return (i - (#TEST_VARIANTS + 1) / 2) * (width + 70) end

function M:ToggleTest()
  if not self.testFrame then
    local f = CreateFrame("Frame", nil, UIParent)
    f:SetSize(1, 1)
    f:SetPoint("CENTER", 0, 120)
    f.plates = {}
    for i, variant in ipairs(TEST_VARIANTS) do
      local p = Plate.Create(f)
      p:SetPoint("CENTER", f, "CENTER", testX(i, self.db.width), (variant == "target") and 20 or 0)
      p.variant = variant
      f.plates[i] = p
    end
    f:Hide()
    self.testFrame = f
  end
  local f = self.testFrame
  if f:IsShown() then f:Hide() return end
  self:UpdateTest(true)
  f:Show()
  ns:Print("Example nameplates shown; /shards plates test again to hide them.")
end

function M:UpdateTest(force)
  local f = self.testFrame
  if not f or not (force or f:IsShown()) then return end
  for i, p in ipairs(f.plates) do
    p:ClearAllPoints()
    p:SetPoint("CENTER", f, "CENTER", testX(i, self.db.width), (p.variant == "target") and 20 or 0)
    p:ShowPreview(self.db, p.variant)
  end
end

-- Plates only exist within this distance (Blizzard's nameplateMaxDistance);
-- the client clamps it to what it allows (Classic: 41 yards). Read back what
-- it took and say so when it took less than asked.
function M:SetDistance(yards, quiet)
  if InCombatLockdown() then
    ns:RunAfterCombat(function() self:SetDistance(yards, quiet) end)
    return
  end
  if not CVars:Exists("nameplateMaxDistance") then return end
  self:SetCVar("nameplateMaxDistance", tostring(yards))
  local got = tonumber(CVars:Get("nameplateMaxDistance")) or yards
  if got < yards then
    -- some clients refuse a value above their limit instead of clamping
    for _, try in ipairs({ 60, 41, 40, 35, 30 }) do
      if try < yards and try > got then
        self:SetCVar("nameplateMaxDistance", tostring(try))
        got = tonumber(CVars:Get("nameplateMaxDistance")) or got
        if got >= try then break end
      end
    end
  end
  -- the client's limit, for the settings page's distance row
  if got < yards or yards >= 100 then
    self.db.distanceLimit = got
    self:UpdateDistanceRow()
  end
  if not quiet and got < yards then
    ns:Print(("Nameplates reach %d yards: the most this client allows."):format(got))
  end
end
