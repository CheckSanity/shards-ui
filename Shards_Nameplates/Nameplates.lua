local ns = Shards -- the core's namespace (this file is part of a load-on-demand pack)

-- Nameplates — design board "Nameplates · design &
-- prototype". Our plate (Plate.lua) sits on Blizzard's plate frame, whose own
-- drawing is hidden; Blizzard keeps clicking, tab and soft-targeting.
-- Enemies only. Over friendly players and NPCs everything is the game's own
-- (its friendly plates, or names over heads), as its switches say: Shards
-- never draws there. It sets those switches once, at the first run (enemy
-- plates on, only names over friends); after that they and the rows here are
-- the same thing, whichever side changes them.

local Theme = ns.Theme
local Plate = ns.Plate
local Plain = ns.Compat.Plain

--------------------------------------------------------------------------
-- The game's own plate switches (console settings), shown in the "Game"
-- section. Every change goes through M:SetCVar (the CVar guard): what
-- Shards changed is put back when the module is turned off.
--------------------------------------------------------------------------

local CVars = ns.CVars

-- Friendly units belong to the game: Shards never draws on them. Its own
-- switches are mirrored in the "Friendly units" section (newer name first,
-- then older names of the same switch; only those this client has show).
local FRIENDLY = {
  players  = { "nameplateShowFriendlyPlayers", "nameplateShowFriends" },
  minions  = { "nameplateShowFriendlyPlayerMinions", "nameplateShowFriendlyMinions" },
  pets     = { "nameplateShowFriendlyPets" },
  guardians = { "nameplateShowFriendlyGuardians" },
  totems   = { "nameplateShowFriendlyTotems" },
  npcs     = { "nameplateShowFriendlyNpcs" },
  nameOnly = { "nameplateShowOnlyNameForFriendlyPlayerUnits" },
  nameClass = { "nameplateUseClassColorForFriendlyPlayerUnitNames" },
  barClass = { "nameplateShowFriendlyClassColor" },
  realm    = { "nameplateShowFriendlyRealmName" },
}

-- the game's floating names over heads (Blizzard's Names options; drawn by
-- the game: on or off only). Only the groups this client has are offered.
local NAME_GROUPS = {
  { "own", "Your name", { "UnitNameOwn" } },
  { "npc", "NPCs", { "UnitNameNPC", "UnitNameHostleNPC", "UnitNameInteractiveNPC", "UnitNameFriendlySpecialNPCName",
    "UnitNameNonCombatCreatureName" } },
  { "friendPlayer", "Friendly players", { "UnitNameFriendlyPlayerName" } },
  { "friendPet", "Friendly pets", { "UnitNameFriendlyPetName", "UnitNameFriendlyMinionName" } },
  { "friendGuardian", "Friendly guardians", { "UnitNameFriendlyGuardianName" } },
  { "friendTotem", "Friendly totems", { "UnitNameFriendlyTotemName" } },
  { "enemyPlayer", "Enemy players", { "UnitNameEnemyPlayerName" } },
  { "enemyPet", "Enemy pets", { "UnitNameEnemyPetName", "UnitNameEnemyMinionName" } },
  { "enemyGuardian", "Enemy guardians", { "UnitNameEnemyGuardianName" } },
  { "enemyTotem", "Enemy totems", { "UnitNameEnemyTotemName" } },
  { "guild", "Guild names", { "UnitNamePlayerGuild" } },
  { "titles", "Titles", { "UnitNameGuildTitle", "UnitNamePlayerPVPTitle" } },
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

-- What shows over friendly players, as one choice. Nothing of its own is saved: it is read
-- from the game's switches and writes them, so it always says what the game does.
local FRIEND_NAMES = NAME_KEYS.friendPlayer

local function friendsShown()
  if groupOn(FRIENDLY.players) then
    -- (plates cut down to the name look the same as names over heads)
    return groupOn(FRIENDLY.nameOnly) and "names" or "plates"
  end
  return groupOn(FRIEND_NAMES) and "names" or "none"
end

local function showFriends(m, what)
  local plates = what == "plates"
  m:SetCVarGroup(FRIENDLY.players, plates)
  -- names: also if the game's key (Shift+V) turns the plates on, they are names without a bar
  m:SetCVarGroup(FRIENDLY.nameOnly, not plates)
  if not plates then
    m:SetCVarGroup(FRIENDLY.minions, false)
    m:SetCVarGroup(FRIENDLY.npcs, false)
    m:SetCVarGroup(FRIEND_NAMES, what == "names")
  end
end

-- a friendly-unit switch; sub = only matters while friendly player plates are on
local function friendRow(key, keys, label, desc, sub, default)
  local row = cvarRow(key, keys, label, desc, default)
  if sub then row.enable = function() return groupOn(FRIENDLY.players) end end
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
  desc = "The game's own floating names, drawn by the game (on or off only). Over friendly units they are all there is unless the game's friendly plates are on.",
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

local SETTINGS = {
  { section = "Preview", desc = "Example plates with your settings: a mob with threat on you, your target and a minor mob.",
    custom = function(m, parent, width) return m:BuildPreview(parent, width) end },

  { section = "Who gets what", pad = "shared", cvar = true,
    desc = "The game's own switches: changed in its options or with its keys, they change here too." },
  { key = "showEnemies", type = "toggle", cvar = "nameplateShowEnemies", default = true, label = "Enemy plates",
    desc = "Shards' plates over enemies (the game's V key).",
    set = function(m, v) m:SetCVarGroup({ "nameplateShowEnemies" }, v) end },
  { key = "friends", type = "choice", cvar = "UnitNameFriendlyPlayerName", default = "names", label = "Friendly players",
    options = { { "names", "Only names" }, { "plates", "Game's plates" }, { "none", "Nothing" } },
    desc = "Only names: no plates over friendly players and NPCs. Game's plates: Blizzard's own, with a health bar. Names of NPCs are under Friendly units.",
    get = friendsShown, set = showFriends },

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
  { key = "enemyBuffs", type = "choice", label = "Enemy buffs", default = "all",
    options = { { "none", "None" }, { "removable", "Removable" }, { "all", "All" } },
    desc = "Buffs on enemies after your debuffs. Removable: those you can dispel or steal (where the game draws the auras, all show and those are marked).",
    enable = function(m) return m.db.debuffs ~= false end },
  { key = "maxDebuffs", type = "range", label = "Max auras", default = 5, min = 1, max = 8, step = 1,
    desc = "Per plate.", enable = function(m) return m.db.debuffs ~= false end },
  { key = "debuffSize", type = "range", label = "Aura size", default = 20, min = 12, max = 28, step = 1, unit = "px",
    enable = function(m) return m.db.debuffs ~= false end },

  { section = "Game", cvar = true,
    desc = "The game's own nameplate switches, the same as in its options and on V / Shift+V. Turning Nameplates off puts back any that Shards changed." },
  cvarRow("showAll", { "nameplateShowAll" }, "Always show plates", "Off: plates only show in combat.", true),
  cvarRow("showMinions", { "nameplateShowEnemyMinions" }, "Enemy pets and minions",
    "Plates for enemy pets, guardians and summoned minions."),
  cvarRow("showMinus", { "nameplateShowEnemyMinus" }, "Enemy minor mobs", "Plates for critters and other minor mobs."),
  cvarRow("showTotems", { "nameplateShowEnemyTotems" }, "Enemy totems", "Plates for enemy totems."),
  { key = "motion", type = "choice", cvar = "nameplateMotion", label = "Plate placement",
    options = { { "1", "Stacked" }, { "0", "Overlapping" } },
    desc = "Stacked: plates move apart so none hides another. Overlapping: each stays over its unit.",
    show = function() return CVars:Exists("nameplateMotion") end,
    get = function() return CVars:Get("nameplateMotion") end,
    set = function(m, v) m:SetCVar("nameplateMotion", v) end,
    isDefault = function() return groupIsDefault({ "nameplateMotion" }) end,
    reset = function(m) groupReset(m, { "nameplateMotion" }) end },
  DISTANCE_ROW,

  { section = "Friendly units", cvar = true,
    desc = "Shards never draws over friendly players and NPCs: what shows there is the game's own (its friendly plates, or names over heads). These are the game's switches, the same as in its options, here so everything is set in one place." },
  friendRow("showFriends", FRIENDLY.players, "Friendly player plates",
    "The game's plates over friendly players (Shift+V). Off: only their name over the head, if Names over heads shows it.", nil, false),
  friendRow("friendNameOnly", FRIENDLY.nameOnly, "Names only", "Friendly player plates show just the name, no health bar.", true, true),
  friendRow("friendNameClass", FRIENDLY.nameClass, "Class-coloured names", "Names on friendly player plates in their class colour.", true),
  friendRow("friendBarClass", FRIENDLY.barClass, "Class-coloured health bars", "Health bars on friendly player plates in their class colour.", true),
  friendRow("friendRealm", FRIENDLY.realm, "Realm names", "Players from other realms show their realm after the name.", true),
  friendRow("friendMinions", FRIENDLY.minions, "Friendly pets and minions", "Plates for friendly players' pets, guardians and minions.", true, false),
  friendRow("friendPets", FRIENDLY.pets, "Friendly pets", "Plates for friendly players' pets."),
  friendRow("friendGuardians", FRIENDLY.guardians, "Friendly guardians", "Plates for friendly guardians."),
  friendRow("friendTotems", FRIENDLY.totems, "Friendly totems", "Plates for friendly totems."),
  friendRow("friendNpcs", FRIENDLY.npcs, "Friendly NPC plates", "The game's plates over friendly NPCs.", nil, false),
  NAMES_ROW,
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
    for i = 1, 40 do
      local a = ns.Compat.GetAuraByIndex("player", i, "HELPFUL")
      if not a then break end
      if Plain(a.spellId) == RIGHTEOUS_FURY or Plain(a.name) == "Righteous Fury" then tank = true break end
    end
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
local setBlizzardHidden -- below

-- a friend now: drop our plate, give Blizzard's back
local function hideFriend(unit)
  setBlizzardHidden(C_NamePlate.GetNamePlateForUnit(unit), false)
  local p = plates[unit]
  if p then p:ClearUnit() end
  plates[unit] = nil
  friends[unit] = true
  if M.mouseUnit == unit then M.mouseUnit = nil end
end

function M:Refresh(unit)
  local p = plates[unit]
  if not p then return end
  if ns.Compat.Friendly(unit) then hideFriend(unit) return end -- a duel opponent is an enemy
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
    p:UpdateHealth()
    p:UpdateCast()
    self:ComboFor(unit)
  end
  local mouse = self.mouseUnit == unit
  p:UpdateRing(self:ThreatFor(unit), mouse)
  local alpha = 1
  if UnitExists("target") and not target and p.kind ~= "name" then alpha = self.db.otherAlpha end
  p:SetAlpha(alpha)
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
-- working), untouched on friends. Plate frames are reused between units, so
-- this switches both ways.
local BLIZZARD_WIDGETS = { "WidgetContainer", "SoftTargetFrame" }

function setBlizzardHidden(plate, hide)
  local uf = plate and plate.UnitFrame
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

function M:OnPlateAdded(unit)
  local plate = C_NamePlate.GetNamePlateForUnit(unit)
  if not plate then return end -- friendly plates in instances: Blizzard's
  -- widget-only plates and game objects (nodes, chests): nothing of ours to draw
  if (UnitNameplateShowsWidgetsOnly and Plain(UnitNameplateShowsWidgetsOnly(unit)))
    or (UnitIsGameObject and Plain(UnitIsGameObject(unit))) then return end
  friends[unit] = nil
  if ns.Compat.Friendly(unit) then hideFriend(unit) return end -- Blizzard's plate as it is
  setBlizzardHidden(plate, true)
  local p = plate.shardsPlate
  if not p then
    p = Plate.Create(plate)
    p:SetPoint("CENTER", plate, "CENTER", 0, 0)
    plate.shardsPlate = p
  end
  plates[unit] = p
  self:Refresh(unit)
end

function M:OnPlateRemoved(unit)
  local p = plates[unit]
  if p then p:ClearUnit() end
  plates[unit] = nil
  friends[unit] = nil
  if self.mouseUnit == unit then self.mouseUnit = nil end
end

--------------------------------------------------------------------------
-- Events (own frame: unit events fire often)
--------------------------------------------------------------------------

local UNIT_EVENTS = {
  UNIT_HEALTH = "UpdateHealth", UNIT_MAXHEALTH = "UpdateHealth",
  UNIT_FLAGS = "Flags", -- leaving combat (threat clears); a duel starting / ending
  UNIT_DYNAMIC_FLAGS = "Flags", -- tagged by someone else / freed (older clients; registered if it exists)
  UNIT_NAME_UPDATE = "Refresh", UNIT_LEVEL = "Refresh", UNIT_FACTION = "Refresh",
  UNIT_CLASSIFICATION_CHANGED = "Refresh",
  UNIT_THREAT_LIST_UPDATE = "State", UNIT_THREAT_SITUATION_UPDATE = "State",
  UNIT_AURA = "Auras",
  UNIT_SPELLCAST_START = "Cast", UNIT_SPELLCAST_STOP = "Cast", UNIT_SPELLCAST_FAILED = "Cast",
  UNIT_SPELLCAST_INTERRUPTED = "Cast", UNIT_SPELLCAST_DELAYED = "Cast",
  UNIT_SPELLCAST_CHANNEL_START = "Cast", UNIT_SPELLCAST_CHANNEL_STOP = "Cast", UNIT_SPELLCAST_CHANNEL_UPDATE = "Cast",
  UNIT_SPELLCAST_INTERRUPTIBLE = "Cast", UNIT_SPELLCAST_NOT_INTERRUPTIBLE = "Cast",
  UNIT_TARGET = "Cast", -- the cast's target name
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
        -- only paladins read their buffs (Righteous Fury); update only on a change
        local _, class = UnitClass("player")
        if class == "PALADIN" and M.db.threatMode == "auto" then
          local before = M.tankCache
          M.tankCache = nil
          if M:IsTank() ~= before then M:UpdateAllStates() end
        end
      elseif handler == "State" then
        M:UpdateAllStates() -- your own threat changed
      end
      return
    end
    -- a friend (no plate of ours) that became attackable: a duel starting
    if unit and friends[unit] then
      if (handler == "Flags" or handler == "Refresh") and not ns.Compat.Friendly(unit) then
        M:OnPlateAdded(unit)
      end
      return
    end
    local p = unit and plates[unit]
    if not p then return end
    if handler == "UpdateHealth" then p:UpdateHealth()
    elseif handler == "Refresh" then M:Refresh(unit)
    elseif handler == "State" then M:UpdateState(unit)
    elseif handler == "Flags" then
      -- became attackable or friendly again (duel), or tagged / freed by
      -- someone else: a whole new plate look (the colour is cached)
      local attackable = ns.Compat.Attackable(unit)
      local tapped = ns.Compat.Plain(UnitIsTapDenied and UnitIsTapDenied(unit)) and true or false
      if p.attackable ~= attackable or p.tapped ~= tapped then
        p.attackable, p.tapped = attackable, tapped
        M:Refresh(unit)
      else
        M:UpdateState(unit)
      end
    elseif handler == "Auras" then p:UpdateAuras()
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
    M:UpdateAllStates()
  elseif event == "PLAYER_REGEN_ENABLED" or event == "PLAYER_ENTERING_WORLD" then
    if M.wantFarthest and not InCombatLockdown() then M.wantFarthest = false; M:SetDistance(100, true) end
    M:UpdateAllStates()
    M:ApplyCVars()
  end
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

function M:ApplyCVars()
  -- the hit box follows our size (Blizzard's plates are wider by default)
  if InCombatLockdown() then return end
  pcall(C_NamePlate.SetNamePlateSize, self.db.width + 20, 30)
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
  -- first run only: plates over enemies, always shown, and only names over friends.
  -- After that Blizzard's controls (V, Shift+V, its options) and ours are the same switches.
  if not self.db.gameSet then
    self.db.gameSet = true
    self:SetCVar("nameplateShowEnemies", "1")
    self:SetCVar("nameplateShowAll", "1")
    showFriends(self, "names")
  end
  local f = CreateFrame("Frame")
  self.eventFrame = f
  for event in pairs(UNIT_EVENTS) do pcall(f.RegisterEvent, f, event) end
  for _, event in ipairs(GLOBAL_EVENTS) do pcall(f.RegisterEvent, f, event) end
  f:SetScript("OnEvent", function(...) ns:SafeCall("Nameplates:event", onEvent, ...) end)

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
  self:ApplyCVars()
end

-- settings changed: redraw every plate and the preview
function M:ApplySettings()
  for unit in pairs(plates) do self:Refresh(unit) end
  if self.previewBlock and self.previewBlock:IsVisible() then self.previewBlock:Refresh() end
  self:UpdateTest()
  self:ApplyCVars()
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
