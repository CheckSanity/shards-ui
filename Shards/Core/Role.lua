local addonName, ns = ...

-- Role: how this character is played. One answer, kept per character (ShardsCharDB.role), for everything
-- that asks: the onboarding, the character window's stats and gear verdicts, Buff Reminders, Item Tooltips.
--   Role:List()        this class's roles: { key, label, icon, gear }; gear: a set of stat weights (Gear.lua)
--   Role:Get()         the key in use, and true when it comes from the talents
--   Role:Chosen()      the key picked by hand, nil: from the talents
--   Role:Set(key)      pick one; nil or "auto": from the talents. Fires ROLE_CHANGED(key)
--   Role:Entry()       the list's entry in use
--   Role:Options()     the list as choices of a settings row, "From talents" first

local Plain = ns.Compat.Plain

local Role = {}
ns.Role = Role

-- (icon: its talent tree's)
local LIST = {
  PRIEST = {
    { "holy", "Holy / Discipline", "Spell_Holy_HolyBolt", "healer" },
    { "shadow", "Shadow", "Spell_Shadow_ShadowWordPain", "caster" },
  },
  DRUID = {
    { "bear", "Feral tank", "Ability_Racial_BearForm", "tank" },
    { "cat", "Feral cat", "Ability_Druid_CatForm", "melee" },
    { "balance", "Balance", "Spell_Nature_StarFall", "caster" },
    { "resto", "Restoration", "Spell_Nature_HealingTouch", "healer" },
  },
  HUNTER = {
    { "leveling", "Leveling", "Ability_Hunter_BeastTaming", "hunter" },
    { "group", "Dungeon / raid", "Ability_Marksmanship", "hunter" },
  },
  MAGE = {
    { "frost", "Frost", "Spell_Frost_FrostBolt02", "caster" },
    { "fire", "Fire", "Spell_Fire_FireBolt02", "caster" },
    { "arcane", "Arcane", "Spell_Holy_MagicalSentry", "caster" },
  },
  WARLOCK = {
    { "affliction", "Affliction", "Spell_Shadow_DeathCoil", "caster" },
    { "demonology", "Demonology", "Spell_Shadow_Metamorphosis", "caster" },
    { "destruction", "Destruction", "Spell_Shadow_RainOfFire", "caster" },
  },
  PALADIN = {
    { "holy", "Holy", "Spell_Holy_HolyBolt", "healer" },
    { "prot", "Protection", "Spell_Holy_DevotionAura", "tank" },
    { "ret", "Retribution", "Spell_Holy_AuraOfLight", "melee" },
  },
  SHAMAN = {
    { "elemental", "Elemental", "Spell_Nature_Lightning", "caster" },
    { "enhancement", "Enhancement", "Spell_Nature_LightningShield", "melee" },
    { "resto", "Restoration", "Spell_Nature_MagicImmunity", "healer" },
  },
  ROGUE = {
    { "combat", "Combat", "Ability_BackStab", "melee" },
    { "assassination", "Assassination", "Ability_Rogue_Eviscerate", "melee" },
    { "subtlety", "Subtlety", "Ability_Stealth", "melee" },
  },
  WARRIOR = {
    { "dps", "Arms / Fury", "Ability_Warrior_InnerRage", "melee" },
    { "prot", "Protection", "Ability_Warrior_DefensiveStance", "tank" },
  },
}

-- talent tab -> role (Classic tab order), and before the first point
local TABS = {
  WARRIOR = { "dps", "dps", "prot" }, PALADIN = { "holy", "prot", "ret", none = "ret" },
  HUNTER = { "leveling", "leveling", "leveling" }, ROGUE = { "assassination", "combat", "subtlety" },
  PRIEST = { "holy", "holy", "shadow" }, SHAMAN = { "elemental", "enhancement", "resto" },
  MAGE = { "arcane", "fire", "frost" }, WARLOCK = { "affliction", "demonology", "destruction" },
  DRUID = { "balance", "cat", "resto", none = "cat" },
}

local function classFile() return (select(2, UnitClass("player"))) end

function Role:List() return LIST[classFile()] or {} end

local function known(key)
  for _, r in ipairs(Role:List()) do if r[1] == key then return r end end
end

local fromTalents -- worked out once, until the talents change

local function talents()
  if fromTalents then return fromTalents end
  local map, first = TABS[classFile()] or {}, Role:List()[1]
  local best, most = nil, 0
  for tab = 1, 3 do
    local ok, a, _, c, _, e = pcall(GetTalentTabInfo, tab)
    if ok then
      -- Classic returns (name, icon, points, ...); newer (id, name, desc, icon, points, ...)
      a = Plain(a)
      local points = Plain(type(a) == "number" and e or c)
      if type(points) == "number" and points > most then best, most = tab, points end
    end
  end
  fromTalents = best and map[best] or map.none or first and first[1]
  return fromTalents
end

function Role:Chosen()
  local key = ns.db and ns.db.char and ns.db.char.role
  return key and known(key) and key or nil
end

function Role:Get()
  local chosen = self:Chosen()
  if chosen then return chosen, false end
  return talents(), true
end

function Role:Entry() return known((self:Get())) end

function Role:Set(key)
  if key == "auto" then key = nil end
  if key == self:Chosen() then return end
  ns.db.char.role = key
  ns:FireCallback("ROLE_CHANGED", (self:Get()))
  ns:FireCallback("SETTING_CHANGED", "Role", "role", key) -- settings pages that show it
end

function Role:Options()
  local out = { { "auto", "From talents" } }
  for _, r in ipairs(self:List()) do out[#out + 1] = { r[1], r[2] } end
  return out
end

local function changed()
  local was = fromTalents
  fromTalents = nil
  if ns.db and not Role:Chosen() and was ~= talents() then ns:FireCallback("ROLE_CHANGED", fromTalents) end
end
for _, event in ipairs({ "PLAYER_ENTERING_WORLD", "CHARACTER_POINTS_CHANGED", "PLAYER_TALENT_UPDATE" }) do
  pcall(ns.RegisterEvent, ns, event, Role, changed)
end
