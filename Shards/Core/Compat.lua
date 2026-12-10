local addonName, ns = ...

-- Client flavor detection and small API shims. Modules should check
-- ns.Compat flags instead of comparing interface numbers themselves.

local Compat = {}
ns.Compat = Compat

local _, _, _, interface = GetBuildInfo()
Compat.interface = interface or 0

Compat.isRetail = WOW_PROJECT_ID == WOW_PROJECT_MAINLINE
Compat.isClassicEra = WOW_PROJECT_ID == WOW_PROJECT_CLASSIC
-- The "_forever_" client reports a classic-era style project with a 1.6x interface.
Compat.isForever = Compat.interface >= 16000 and Compat.interface < 20000
Compat.isClassicLike = not Compat.isRetail

-- Feature flags (verify in game; adjust as we learn the 16001 client)
Compat.hasFocus = FocusFrame ~= nil
Compat.hasGamePad = C_GamePad ~= nil
Compat.hasSettingsAPI = Settings ~= nil and Settings.RegisterCanvasLayoutCategory ~= nil
Compat.hasContainerAPI = C_Container ~= nil
-- Instance difficulties (normal/heroic...): Classic-era content has one per instance
Compat.hasDifficulties = not (Compat.isForever or Compat.isClassicEra)

-- Secret values (modern engine, also on the _forever_ client): many unit
-- APIs return values addons may display but not compare or do maths on.
-- Pass them straight to widgets (StatusBar:SetValue, FontString:SetText);
-- check with Compat.IsSecret before any arithmetic or comparison.
Compat.hasSecretValues = issecretvalue ~= nil
local issecret = issecretvalue or function() return false end

function Compat.IsSecret(...)
  for i = 1, select("#", ...) do
    if issecret((select(i, ...))) then return true end
  end
  return false
end

-- The value if it can be used in Lua logic, otherwise nil.
function Compat.Plain(v)
  if issecret(v) then return nil end
  return v
end

-- Friend or enemy, the way the game means it for fighting: a friendly unit
-- you can attack (a duel opponent, a mind-controlled player) counts as an
-- enemy. Neutral (yellow) units stay neutral.
function Compat.Attackable(unit)
  return Compat.Plain(UnitCanAttack("player", unit)) and true or false
end

function Compat.Friendly(unit)
  if not Compat.Plain(UnitIsFriend("player", unit)) then return false end
  return not Compat.Attackable(unit)
end

-- UnitReaction, with attackable friends as hostile (2); nil if secret
function Compat.Reaction(unit)
  local reaction = Compat.Plain(UnitReaction(unit, "player"))
  if reaction and reaction >= 5 and Compat.Attackable(unit) then return 2 end
  return reaction
end

-- API shims -------------------------------------------------------------

Compat.GetAddOnMetadata = C_AddOns.GetAddOnMetadata

-- Characters on the _forever_ client have a first name and a surname:
-- UnitName(unit) returns firstName, surname there (elsewhere the second
-- value is the realm). Returns name, surname; the surname is nil when there
-- is none or this client has none, and either may be secret (widgets only).
Compat.hasSurnames = Compat.isForever
function Compat.UnitNames(unit)
  local name, second = UnitName(unit)
  if not Compat.hasSurnames or type(second) == "nil" then return name, nil end
  if not Compat.IsSecret(second) and (second == "" or type(second) ~= "string") then return name, nil end
  return name, second
end

-- A player's name spelled the way chat senders and whispers spell it:
-- "First Surname" on _forever_, "Name" / "Name-Realm" elsewhere. GetUnitName
-- already knows each client's spelling. May be secret.
function Compat.UnitChatName(unit)
  if GetUnitName then return GetUnitName(unit, true) end
  local name, realm = UnitName(unit)
  if Compat.hasSurnames or type(realm) == "nil" or Compat.IsSecret(realm) or realm == "" then return name end
  return name .. "-" .. realm
end

-- Your own name as chat and loot messages spell it ("First Surname" on _forever_).
function Compat.PlayerChatName()
  return Compat.Plain(Compat.UnitChatName("player")) or Compat.Plain(UnitName("player"))
end

-- Is this name (from a chat, loot or roll message) you? Takes "First",
-- "First Surname" and "Name-YourRealm" alike.
function Compat.IsPlayerName(name)
  name = Compat.Plain(name)
  if type(name) ~= "string" or name == "" then return false end
  if Ambiguate then name = Ambiguate(name, "none") end -- drops only your own realm
  return name == Compat.PlayerChatName() or name == Compat.Plain(UnitName("player"))
end

function Compat.GetContainerNumSlots(bag)
  return C_Container.GetContainerNumSlots(bag)
end

function Compat.GetContainerItemInfo(bag, slot)
  return C_Container.GetContainerItemInfo(bag, slot)
end

-- Returns an AuraData-like table or nil.
function Compat.GetAuraByIndex(unit, index, filter)
  -- secret auras: reading one by index can throw ("cannot be accessed when
  -- secret"): treat that as "no more auras"
  local ok, data = pcall(C_UnitAuras.GetAuraDataByIndex, unit, index, filter)
  if ok then return data end
  return nil, true -- blocked: callers can switch to the game's aura box
end

--------------------------------------------------------------------------
-- Dispels: debuff types the player's class can remove (Classic-era rules).
-- Used by unit frames (dispel ring) and the Shards tooltip.
--------------------------------------------------------------------------

local DISPELS = {
  PRIEST  = { Magic = true, Disease = true },
  PALADIN = { Magic = true, Poison = true, Disease = true },
  MAGE    = { Curse = true },
  DRUID   = { Curse = true, Poison = true },
  SHAMAN  = { Poison = true, Disease = true },
  WARLOCK = { Magic = true }, -- Felhunter's Devour Magic
}
local playerDispels

-- the table of removable types, or nil while class info isn't ready
function Compat.PlayerDispels()
  if not playerDispels then
    local class = select(2, UnitClass("player"))
    if not class then return nil end
    playerDispels = DISPELS[class] or {}
  end
  return playerDispels
end

function Compat.CanDispel(dispelName)
  local d = Compat.PlayerDispels()
  return (d and dispelName and d[dispelName]) and true or false
end

-- AddOn loading (C_AddOns on newer engines)
Compat.LoadAddOn = C_AddOns.LoadAddOn
Compat.GetAddOnInfo = C_AddOns.GetAddOnInfo
Compat.IsAddOnLoaded = C_AddOns.IsAddOnLoaded
