local ns = Shards -- the core's namespace (this file is part of a load-on-demand pack)

-- Missing Buffs — reminds you of your own buffs, aspect / form / aura,
-- pet, weapon enchants, tracking and supplies.
--
-- Client limits shape this module:
--  * your buffs are readable out of combat but hidden from addons in combat
--    (Compat.GetAuraByIndex reports "blocked"): buff checks then keep their
--    last known state, so they never claim something is missing by mistake;
--  * forms, tracking, pet, weapon enchants and bag counts don't use the aura
--    API and are checked in combat too;
--  * the icons are secure buttons (click casts the buff), so they are laid
--    out and given their spells out of combat only. In combat an icon whose
--    check is fixed goes invisible, and something newly missing is named in
--    the text line above the strip.

local Theme = ns.Theme
local Compat = ns.Compat
local Plain = Compat.Plain
local Catalogue = ns.MissingBuffsCatalogue

-- Settings page: the look is per profile (rows below); the checks are per
-- character and drawn by MissingBuffsConfig.lua (the "Reminders" block).
local settings = {
  { section = "Setup", desc = "Checks are saved for this character. In game: click an icon to cast it, right-click to snooze." },
  { key = "role", type = "choice", label = "Role setup", pad = "shared", confirm = true,
    desc = "Which checks are in your list by default. Changing it puts the list below back to that setup.",
    options = function(m) return m:Roles() end,
    show = function(m) return #m:Roles() > 0 end,
    get = function(m) return m:Role() end,
    set = function(m, v) if v ~= m:Role() then m:ConfirmRole(v) end end,
    isDefault = function() return true end },
  { type = "button", label = "Preview", desc = "Sample icons on the strip.", button = "Show / hide",
    func = function() ns:SetPreview(not ns.previewActive) end },
  { type = "button", label = "Position", desc = "Move the strip on the Edit Mode grid.", button = "Edit layout",
    func = function() ns.EditMode:Enter() end },

  { section = "Reminders", desc = "What you are reminded of on this character. Remove what you don't use; add class checks or your own buffs below. When: always, only in combat (and before a pull) or only out of combat. The eye hides a reminder but keeps it in the list.",
    custom = function(m, parent, width) return m:BuildCheckTable(parent, width) end },

  { section = "Look", layout = "missingbuffs" },
  { key = "size", type = "range", min = 24, max = 56, step = 2, unit = "px", label = "Icon size" },
  { key = "maxIcons", type = "range", min = 1, max = 10, step = 1, label = "Icons at most",
    desc = "More missing things wait until one is fixed." },
  { key = "grow", type = "choice", default = "center", label = "Anchor",
    desc = "Where the icons line up in the strip.",
    options = { { "center", "Centre" }, { "right", "Left" }, { "left", "Right" } } },
  { key = "prepullText", type = "toggle", default = true, label = "Name what's off before a pull",
    desc = "A line over the strip, like \"Aspect of the Hawk is off\", when a fight is about to start." },

  { section = "Stay quiet", pad = "follow", desc = "Shown everywhere unless you pick a place here. Always quiet while dead, on a flight path or in a vehicle." },
  { key = "quiet", type = "chips", label = "Quiet in",
    desc = "In cities and inns, reagent and ammo checks still show.",
    items = { { "quietResting", "Cities and inns", false }, { "quietMounted", "Mounted", false },
      { "quietDungeon", "Dungeons and raids", false }, { "quietPvP", "Battlegrounds and arenas", false } } },

  { section = "Alerts", pad = "follow" },
  { key = "sound", pad = "own", type = "toggle", default = false, label = "Sound", desc = "A warning sound when something goes missing." },
  { key = "expireMinutes", type = "range", default = 2, min = 0, max = 10, step = 1, unit = "min", label = "Expiring under",
    desc = "A timed buff with less left counts as expiring. 0: only when it is gone." },
  { key = "snoozeMinutes", type = "range", default = 15, min = 5, max = 60, step = 5, unit = "min", label = "Snooze for",
    desc = "Right-click an icon to snooze it this long." },
  { type = "note", label = "Key binding",
    desc = "Key Bindings > AddOns > Shards UI > Cast next missing buff." },
}

local M = ns:NewModule("MissingBuffs", {
  settings = settings,
  presets = {
    desktop = { size = 34, maxIcons = 6 },
    handheld = { size = 28, maxIcons = 4 },
  },
})

M.Catalogue = Catalogue

-- default spot: top centre, just under the Strip's menu row (TOP -36, 26 tall,
-- backing 4 below), leaving room for the alert line drawn above the icons.
-- Handheld has no menu row: right under the XP bar (24 down), the alert line under the icons
local DEFAULT_TOP = { desktop = 100, handheld = 34 }
local ALERT_BELOW = { handheld = true }

local MAX_SLOTS = 10
local GAP = 4

--------------------------------------------------------------------------
-- Game helpers
--------------------------------------------------------------------------

local function spellName(id)
  if not id then return nil end
  return Plain(C_Spell.GetSpellName(id))
end

local function spellIcon(spell)
  if not spell then return nil end
  return C_Spell.GetSpellTexture(spell)
end

local function itemInstant(id)
  return C_Item.GetItemInfoInstant(id)
end

local function itemIcon(id)
  local _, _, _, _, icon = itemInstant(id)
  return icon
end

local function itemCount(id)
  return Plain(C_Item.GetItemCount(id)) or 0
end

local function itemName(id)
  return Plain(C_Item.GetItemNameByID(id))
end

-- every spell name in your spellbook
local function scanSpellbook(out)
  wipe(out)
  local function add(name) name = Plain(name); if name then out[name] = true end end
  if C_SpellBook and C_SpellBook.GetNumSpellBookSkillLines and C_SpellBook.GetSpellBookItemName then
    local bank = Enum and Enum.SpellBookSpellBank and Enum.SpellBookSpellBank.Player or 0
    for t = 1, C_SpellBook.GetNumSpellBookSkillLines() or 0 do
      local info = C_SpellBook.GetSpellBookSkillLineInfo(t)
      if info then
        for i = info.itemIndexOffset + 1, info.itemIndexOffset + info.numSpellBookItems do
          add(C_SpellBook.GetSpellBookItemName(i, bank))
        end
      end
    end
  end
  return out
end

-- your buffs by name -> expiration time (0 = no timer / unreadable).
-- Returns false when the game won't hand them out (combat).
local function scanAuras(out)
  wipe(out)
  for i = 1, 40 do
    local aura, blocked = Compat.GetAuraByIndex("player", i, "HELPFUL")
    if blocked then return false end
    if not aura then break end
    -- names handed out as secrets: as good as unreadable (never a false "missing")
    if aura.name ~= nil and Plain(aura.name) == nil then return false end
    local name = Plain(aura.name)
    if name then
      local exp = Plain(aura.expirationTime) or 0
      if not out[name] or (out[name] ~= 0 and (exp == 0 or exp > out[name])) then out[name] = exp end
    end
  end
  return true
end

-- the active stance / form names (stance bar)
local function scanForms(out)
  wipe(out)
  local n = (GetNumShapeshiftForms and Plain(GetNumShapeshiftForms())) or 0
  for i = 1, n do
    local _, active, _, spellID = GetShapeshiftFormInfo(i)
    if Plain(active) then
      local name = spellName(Plain(spellID))
      if name then out[name] = true end
    end
  end
  local current = GetShapeshiftForm and Plain(GetShapeshiftForm())
  if current and current > 0 then
    local _, _, _, spellID = GetShapeshiftFormInfo(current)
    local name = spellName(Plain(spellID))
    if name then out[name] = true end
  end
  return out
end

-- the active minimap tracking, by name
local function scanTracking(out)
  wipe(out)
  for i = 1, Plain(C_Minimap.GetNumTrackingTypes()) or 0 do
    local info = C_Minimap.GetTrackingInfo(i)
    local name = info and Plain(info.name)
    if name and Plain(info.active) then out[name] = true end
  end
  return out
end

local function isWeapon(slot)
  local id = GetInventoryItemID("player", slot)
  if not id then return false end
  local _, _, _, _, _, classID = itemInstant(id)
  return classID == 2
end

-- the main / off hand's temporary enchant: has, msLeft (nil has: can't be read)
local function weaponEnchant(slot)
  local info = C_PaperDollInfo.GetTemporaryEnchantmentInfo(slot == "off" and INVSLOT_OFFHAND or INVSLOT_MAINHAND)
  if Compat.IsSecret(info) then return nil end
  if not info then return false end
  return true, Plain(info.remainingTimeMs)
end

-- the item to use on a weapon: the first type (in priority order) you carry, its best rank.
-- groups = { { ids of one poison, rank 1 first }, ... }
local function bestItem(groups)
  for _, ids in ipairs(groups) do
    for i = #ids, 1, -1 do
      if itemCount(ids[i]) > 0 then return ids[i] end
    end
  end
end

-- the buff food to eat: the first you carry that is a consumable
local function bestFood(ids)
  if not ids then return nil end
  for _, id in ipairs(ids) do
    if itemCount(id) > 0 then
      local _, _, _, _, _, classID = itemInstant(id)
      if classID == nil or classID == 0 then return id end
    end
  end
end

local function ammoCount()
  local ok, slot = pcall(GetInventorySlotInfo or error, "AmmoSlot") -- unknown slot throws on some clients
  if not ok or not slot or not GetInventoryItemID("player", slot) then return 0 end
  return Plain(GetInventoryItemCount("player", slot)) or 0
end

local function enemyTargeted()
  if not UnitExists("target") then return false end
  if Plain(UnitIsDead("target")) then return false end
  return Compat.Attackable("target")
end

--------------------------------------------------------------------------
-- Per-character settings (class and professions are per character; the role: Core/Role.lua)
--   ShardsCharDB.missingBuffs = { rules = { [key] = { on, when, pick, hidden } },
--     custom = { { spell, when, on, hidden } } }
--------------------------------------------------------------------------

function M:CharDB()
  local c = ns.db.char
  c.missingBuffs = c.missingBuffs or {}
  local d = c.missingBuffs
  d.rules = d.rules or {}
  d.custom = d.custom or {}
  return d
end

-- the character's role is one for everything (Core/Role.lua)
function M:Roles() return ns.Role:List() end
function M:Role() return (ns.Role:Get()) end

-- pick a role setup here: its defaults apply again (your on / off choices reset). Picked
-- elsewhere (the character window), the choices stay and only the defaults follow.
function M:SetRole(role)
  if role ~= self:Role() then
    for _, o in pairs(self:CharDB().rules) do o.on = nil end
  end
  ns.Role:Set(role)
  self:Refresh()
end

function M:ResetChecks()
  local d = self:CharDB()
  wipe(d.rules)
  self:Refresh()
end

function M:RuleOverride(key, create)
  local rules = self:CharDB().rules
  if create and not rules[key] then rules[key] = {} end
  return rules[key]
end

function M:DefaultOn(def)
  if def.group == "custom" then return def.custom.on ~= false end
  if def.roles then return def.roles[self:Role()] and true or false end
  return def.on and true or false
end

function M:IsOn(def)
  local o = self:RuleOverride(def.key)
  if o and o.on ~= nil then return o.on end
  return self:DefaultOn(def)
end

function M:SetOn(def, on)
  if def.group == "custom" then
    def.custom.on = on
  else
    local o = self:RuleOverride(def.key, true)
    if on == self:DefaultOn(def) then o.on = nil else o.on = on end
  end
  self:Refresh()
end

function M:When(def)
  local o = self:RuleOverride(def.key)
  return (o and o.when) or (def.custom and def.custom.when) or def.when or "always"
end

function M:SetWhen(def, when)
  if def.group == "custom" then
    def.custom.when = when
  else
    local o = self:RuleOverride(def.key, true)
    o.when = (when ~= (def.when or "always")) and when or nil
  end
  self:Refresh()
end

-- hidden: still in the list, never shown (the eye on its row)
function M:IsHidden(def)
  if def.group == "custom" then return def.custom.hidden == true end
  local o = self:RuleOverride(def.key)
  return (o and o.hidden) == true
end

function M:SetHidden(def, hidden)
  if def.group == "custom" then
    def.custom.hidden = hidden or nil
  else
    self:RuleOverride(def.key, true).hidden = hidden or nil
  end
  self:Refresh()
end

function M:AddCustom(text)
  text = text and strtrim(text) or ""
  if text == "" then return false end
  local d = self:CharDB()
  d.nextId = (d.nextId or 0) + 1
  table.insert(d.custom, { id = d.nextId, spell = text, when = "ooc", on = true })
  self:Refresh()
  return true
end

function M:RemoveCustom(custom)
  local list = self:CharDB().custom
  for i, c in ipairs(list) do
    if c == custom then table.remove(list, i) break end
  end
  self:Refresh()
end

--------------------------------------------------------------------------
-- Rules: catalogue entries resolved for this character
--------------------------------------------------------------------------

local function namesOf(ids, out)
  out = out or {}
  for _, id in ipairs(ids or {}) do
    local n = spellName(id)
    if n then out[n] = true end
  end
  return out
end

-- Build the runtime list: catalogue + custom checks, with localized names,
-- what you know and what a click casts. Re-run when the spellbook changes.
function M:BuildRules()
  local known = scanSpellbook(self.known or {})
  self.known = known
  local rules = {}
  -- known by ID first (the game's own answer), by spellbook name as a fallback:
  -- names can differ from the spellbook's (Call Pet wasn't found by name on 16001)
  local function knows(id)
    if Plain(C_SpellBook.IsSpellKnown(id)) or Plain(C_SpellBook.IsSpellInSpellBook(id)) then return true end
    local n = spellName(id)
    return n and known[n] and true or false
  end
  local function knowsAny(ids)
    for _, id in ipairs(ids) do
      if knows(id) then return true end
    end
    return false
  end

  for _, def in ipairs(Catalogue:ForClass(self.class)) do
    local r = { def = def, key = def.key, names = namesOf(def.spells), castList = {} }
    local seen = {}
    for _, id in ipairs(def.cast or def.spells or {}) do
      local n = spellName(id)
      if n and not seen[n] and knows(id) then
        seen[n] = true
        r.castList[#r.castList + 1] = n
      end
    end
    local needs = def.needs
    if needs == nil then needs = def.cast or def.spells end
    r.known = (not needs) or knowsAny(needs) -- needs = false: everyone
    rules[#rules + 1] = r
  end

  for i, c in ipairs(self:CharDB().custom) do
    local id = tonumber(c.spell)
    local name = id and spellName(id) or c.spell
    local def = { key = "custom:" .. (c.id or ("#" .. i)), label = name and name:sub(1, 12) or "?", group = "custom", kind = "aura",
      custom = c, fullName = name }
    local r = { def = def, key = def.key, names = {}, castList = {}, known = true }
    if name then
      r.names[name] = true
      if known[name] then r.castList[1] = name end
    end
    rules[#rules + 1] = r
  end

  -- both gathering professions: one icon, either tracking counts
  local byKey = {}
  for _, r in ipairs(rules) do byKey[r.key] = r end
  for _, r in ipairs(rules) do
    local alt = r.def.alt and byKey[r.def.alt]
    if alt and r.known and alt.known and not r.merged then
      alt.merged = true
      r.mergedWith = alt
      for n in pairs(alt.names) do r.names[n] = true end
      for _, n in ipairs(alt.castList) do r.castList[#r.castList + 1] = n end
    end
  end

  self.rules = rules
  self.rulesByKey = byKey
  return rules
end

-- spell a click casts: your pick, else the first one you know
function M:CastName(r)
  local o = self:RuleOverride(r.key)
  local pick = o and o.pick
  if pick then
    for _, n in ipairs(r.castList) do if n == pick then return n end end
  end
  return r.castList[1]
end

function M:SetPick(r, name)
  local o = self:RuleOverride(r.key, true)
  o.pick = name
  self:Refresh()
end

function M:RuleIcon(r)
  local def = r.def
  if def.kind == "item" and def.items then
    for _, id in ipairs(def.items) do
      if itemCount(id) > 0 then return itemIcon(id) end
    end
    return itemIcon(def.items[#def.items])
  end
  if def.kind == "weapon" and def.use then return itemIcon(bestItem(def.use) or def.use[1][1]) end
  if def.kind == "ammo" then return 132382 end -- ammo pouch
  local food = bestFood(def.food)
  if food then return itemIcon(food) end
  local cast = self:CastName(r)
  if cast then return spellIcon(cast) end
  -- by ID: a lookup by name only finds spells in your spellbook (not buffs like Well Fed)
  for _, id in ipairs(def.spells or {}) do
    local icon = spellIcon(id)
    if icon then return icon end
  end
  for n in pairs(r.names) do
    local icon = spellIcon(n)
    if icon then return icon end
  end
  if def.food then return itemIcon(def.food[1]) or 134400 end
  return 134400 -- question mark
end

function M:RuleTitle(r)
  local def = r.def
  if def.fullName then return def.fullName end
  local cast = self:CastName(r)
  if def.kind == "aura" or def.kind == "form" or def.kind == "tracking" then
    if def.spells and #def.spells == 1 then return spellName(def.spells[1]) or def.label end
    return cast or def.label
  end
  if def.kind == "item" and def.items then return itemName(def.items[1]) or def.label end
  return def.label
end

--------------------------------------------------------------------------
-- Checking
--------------------------------------------------------------------------

-- druid forms and warrior stances always show on the stance bar; paladin
-- auras on this client may not, so those also go by the buff
local TRUE_STANCES = { DRUID = true, WARRIOR = true }

-- state of one rule: "ok" | "missing" | "expiring" | "unknown" | "na", plus a short text
function M:Check(r, now)
  local def = r.def
  local kind = def.kind

  if kind == "aura" then
    if not self.aurasReadable then return "unknown" end
    local best
    for n in pairs(r.names) do
      local exp = self.auras[n]
      if exp then
        if exp == 0 then return "ok" end
        if not best or exp > best then best = exp end
      end
    end
    if not best then return "missing" end
    return self:Expiry(best - now)

  elseif kind == "form" then
    for n in pairs(r.names) do if self.forms[n] then return "ok" end end
    if TRUE_STANCES[self.class] then
      -- the stance bar is the truth, in combat too; a buff only counts when read live
      if self.aurasLive then
        for n in pairs(r.names) do if self.auras[n] then return "ok" end end
      end
      return "missing"
    end
    if not self.aurasReadable then return "unknown" end
    for n in pairs(r.names) do if self.auras[n] then return "ok" end end
    return "missing"

  elseif kind == "tracking" then
    for n in pairs(r.names) do if self.tracking[n] then return "ok" end end
    if self.aurasReadable then
      for n in pairs(r.names) do if self.auras[n] then return "ok" end end
    end
    return "missing"

  elseif kind == "weapon" then
    local slotID = def.slot == "off" and 17 or 16
    if not isWeapon(slotID) then return "na" end
    local has, ms = weaponEnchant(def.slot)
    if has == nil then return "unknown" end
    if not has then return "missing" end
    if ms then return self:Expiry(ms / 1000) end
    return "ok"

  elseif kind == "pet" then
    if UnitExists("pet") and not Plain(UnitIsDead("pet")) then return "ok" end
    return "missing"

  elseif kind == "happy" then
    if not UnitExists("pet") then return "na" end
    local h = Plain((C_PetInfo.GetPetHappiness()))
    if not h then return "unknown" end
    return h <= 1 and "missing" or "ok"

  elseif kind == "item" then
    local n = 0
    for _, id in ipairs(def.items) do n = n + itemCount(id) end
    if n >= (def.min or 1) then return "ok" end
    return "missing", tostring(n)

  elseif kind == "ammo" then
    local n = ammoCount()
    if n >= (def.min or 1) then return "ok" end
    return "missing", tostring(n)
  end
  return "na"
end

function M:Expiry(left)
  local warn = (self.db.expireMinutes or 0) * 60
  if warn > 0 and left and left > 0 and left < warn then
    return "expiring", left >= 60 and (math.floor(left / 60 + 0.5) .. "m") or (math.floor(left) .. "s")
  end
  return "ok"
end

local SUPPLY = { item = true, ammo = true }

-- Why nothing should show right now (dead, taxi, or a place you chose to keep quiet), or nil.
function M:QuietReason()
  if Plain(UnitIsDeadOrGhost("player")) then return "dead" end
  if UnitOnTaxi and Plain(UnitOnTaxi("player")) then return "taxi" end
  if UnitInVehicle and Plain(UnitInVehicle("player")) then return "vehicle" end
  if self.db.quietMounted and IsMounted and Plain(IsMounted()) then return "mounted" end
  if (self.db.quietDungeon or self.db.quietPvP) and IsInInstance then
    local inside, kind = IsInInstance()
    if Plain(inside) then
      kind = Plain(kind)
      if self.db.quietDungeon and (kind == "party" or kind == "raid") then return "dungeon" end
      if self.db.quietPvP and (kind == "pvp" or kind == "arena") then return "pvp" end
    end
  end
end

-- Why a check isn't shown right now (before looking at its state), or nil.
function M:HideReason(r, now, resting)
  local def = r.def
  local when = self:When(def)
  if not r.known then return "spell not known" end
  if r.merged then return "shown with " .. (r.def.alt or "?") end
  if not self:IsOn(def) then return "switched off" end
  if self:IsHidden(def) then return "hidden (eye off)" end
  if resting and not SUPPLY[def.kind] then return "resting (Quiet while resting)" end
  if when == "ooc" and self.inCombat then return "out-of-combat check" end
  if def.unmounted and IsMounted and Plain(IsMounted()) then return "mounted" end
  if when == "combat" and not (self.inCombat or self.prepull) then return "combat check, no enemy targeted" end
  local snooze = self.snoozed[r.key]
  if snooze and (snooze == true or snooze > now) then return "snoozed" end
end

-- Evaluate every rule; fills self.results (ordered, urgent first).
function M:Evaluate()
  local now = GetTime()
  self.inCombat = InCombatLockdown() or Plain(UnitAffectingCombat("player")) and true or false
  self.prepull = (not self.inCombat) and enemyTargeted()

  local readable = scanAuras(self.scratchAuras)
  if readable then
    self.auras, self.scratchAuras = self.scratchAuras, self.auras
    self.aurasReadable = true
  else
    -- in combat: keep the last known buffs (never a false "missing")
    self.aurasReadable = self.aurasKnown
  end
  self.aurasKnown = self.aurasKnown or readable
  self.aurasLive = readable
  scanForms(self.forms)
  scanTracking(self.tracking)

  local results = wipe(self.results)
  local quiet = self:QuietReason()
  if quiet or not self.rules then return results end
  local resting = self.db.quietResting and Plain(IsResting())

  for _, r in ipairs(self.rules) do
    local when = self:When(r.def)
    if not self:HideReason(r, now, resting) then
      local state, text = self:Check(r, now)
      if state == "missing" or state == "expiring" then
        results[#results + 1] = { rule = r, state = state, text = text,
          urgent = (when == "combat") and state == "missing" }
      end
    end
  end
  -- urgent first, then catalogue order (stable)
  for i, e in ipairs(results) do e.order = i end
  table.sort(results, function(a, b)
    if a.urgent ~= b.urgent then return a.urgent end
    return a.order < b.order
  end)
  return results
end

--------------------------------------------------------------------------
-- Strip
--------------------------------------------------------------------------

local function spellIdOf(name)
  if not name then return nil end
  local info = C_Spell.GetSpellInfo(name)
  return info and Plain(info.spellID) or nil
end

-- what the tooltip describes: "spell", id | "item", id
function M:TipTarget(r)
  local def = r.def
  if def.kind == "weapon" and def.use then return "item", bestItem(def.use) or def.use[1][#def.use[1]] end
  if def.kind == "item" and def.items and not self:CastName(r) then
    for _, id in ipairs(def.items) do if itemCount(id) > 0 then return "item", id end end
    return "item", def.items[1]
  end
  local food = bestFood(def.food)
  if food then return "item", food end
  local id = spellIdOf(self:CastName(r))
  if not id then for n in pairs(r.names) do id = spellIdOf(n); if id then break end end end
  if not id and def.spells then id = def.spells[1] end -- by name only finds spellbook spells
  if id then return "spell", id end
end

local function stateText(e)
  if e.sample then return "Preview" end
  local kind = e.rule.def.kind
  if e.state == "expiring" then return "Running out" .. (e.text and (" · " .. e.text .. " left") or "") end
  if kind == "item" or kind == "ammo" then return "Running low" .. (e.text and (" · " .. e.text .. " left") or "") end
  return e.urgent and "Missing · needed in combat" or "Missing"
end

-- the action bars' tooltip: same panel, name, spell text; our state as the meta line
local MAX_TIP_LINES = 6
local function tooltipData(b)
  local e = b.entry
  local Tip = ns.Tooltip
  if not (e and Tip and C_TooltipInfo) or e.sample then return nil end
  local kind, id = M:TipTarget(e.rule)
  local data
  if kind == "spell" and C_TooltipInfo.GetSpellByID then data = C_TooltipInfo.GetSpellByID(id)
  elseif kind == "item" and C_TooltipInfo.GetItemByID then data = C_TooltipInfo.GetItemByID(id) end
  if type(data) ~= "table" or Compat.IsSecret(data) or type(data.lines) ~= "table" or not data.lines[1] then return nil end

  local first = data.lines[1]
  local d = { kind = "action", icon = b.icon:GetTexture(), name = first.leftText, stats = {}, lines = {},
    spellId = kind == "spell" and id or nil }
  local action = b.actionText and ("click to " .. b.actionText) or nil
  d.meta = stateText(e) .. (action and (" · " .. action) or "")
  for i = 2, #data.lines do
    local line = data.lines[i]
    local left, right = line.leftText, line.rightText
    if type(left) ~= "nil" and type(left) ~= "boolean" and not Tip.SkipLine(left, Plain(d.spellId)) then
      local plain = Plain(left)
      local hasRight = type(right) == "string" and (not Plain(right) or Plain(right) ~= "")
      local short = plain and #plain <= 28 and not plain:find("%.%s*$")
      if #d.lines == 0 and (hasRight or short) then
        d.stats[#d.stats + 1] = { left, hasRight and right or nil }
      elseif #d.lines < MAX_TIP_LINES then
        d.lines[#d.lines + 1] = Tip.StripIdSuffix(left)
      end
    end
  end
  -- the key binding (first icon) as the chip, like an action button's hotkey
  if b:GetID() == 1 and GetBindingKey then
    local key = GetBindingKey("CLICK ShardsMissingBuffsButton1:LeftButton")
    if key then d.chip = { text = ns.Gamepad:FormatBinding(key) } end
  end
  return d
end

local function slotOnEnter(self)
  local e = self.entry
  if not e or self.faded then return end
  local d = tooltipData(self)
  if d then
    local _, y = self:GetCenter()
    local below = y and y > UIParent:GetHeight() * 0.6
    ns:SafeCall("MissingBuffs:Tooltip", ns.Tooltip.Show, ns.Tooltip, self, d, below and "below" or "above")
    self.bigTip = true
    return
  end
  -- no game tooltip for it (ammo, samples...): the small hint
  local title = e.sample and e.title or M:RuleTitle(e.rule)
  local line = stateText(e) .. (self.actionText and ("\nClick to " .. self.actionText) or "")
  ns.Hint:Show(self, title, line)
end

local function slotOnLeave(self)
  if self.bigTip and ns.Tooltip then ns.Tooltip:Hide(self) end
  self.bigTip = nil
  ns.Hint:Hide(self)
end

local function slotPostClick(self, button, down)
  if down or button ~= "RightButton" or not self.entry or self.entry.sample then return end
  M:OpenSlotMenu(self, self.entry.rule)
end

-- Glow: a soft gradient along the inside of the icon, fading to nothing
-- (the action buttons' lit state, in the state colour). No outline.
local function setGradient(t, orientation, r, g, b, a1, a2)
  if CreateColor and pcall(t.SetGradient, t, orientation, CreateColor(r, g, b, a1), CreateColor(r, g, b, a2)) then return end
  if t.SetGradientAlpha then t:SetGradientAlpha(orientation, r, g, b, a1, r, g, b, a2) end
end

local GLOW_ALPHA = 0.85
local function makeGlow(b)
  local g = CreateFrame("Frame", nil, b)
  g:SetAllPoints(b.icon)
  g:SetFrameLevel(b:GetFrameLevel() + 2)
  g.strips = {}
  local function strip(p1, p2, horizontal, orientation, edgeFirst)
    local t = g:CreateTexture(nil, "OVERLAY", nil, 1)
    t:SetTexture(Theme.media.flat)
    t:SetBlendMode("ADD")
    t:SetPoint(p1, g, p1)
    t:SetPoint(p2, g, p2)
    t.horizontal, t.orientation, t.edgeFirst = horizontal, orientation, edgeFirst
    g.strips[#g.strips + 1] = t
  end
  -- gradients run bottom->top (VERTICAL) and left->right (HORIZONTAL)
  strip("TOPLEFT", "TOPRIGHT", true, "VERTICAL", false)
  strip("BOTTOMLEFT", "BOTTOMRIGHT", true, "VERTICAL", true)
  strip("TOPLEFT", "BOTTOMLEFT", false, "HORIZONTAL", true)
  strip("TOPRIGHT", "BOTTOMRIGHT", false, "HORIZONTAL", false)
  function g:SetDepth(depth)
    for _, t in ipairs(self.strips) do
      if t.horizontal then t:SetHeight(depth) else t:SetWidth(depth) end
    end
  end
  function g:SetColor(key)
    if self.colorKey == key then return end
    self.colorKey = key
    local r, gg, bb = Theme:Color(key)
    for _, t in ipairs(self.strips) do
      if t.edgeFirst then setGradient(t, t.orientation, r, gg, bb, GLOW_ALPHA, 0)
      else setGradient(t, t.orientation, r, gg, bb, 0, GLOW_ALPHA) end
    end
  end
  -- one soft swell when an urgent icon appears
  local ag = g:CreateAnimationGroup()
  local up = ag:CreateAnimation("Alpha")
  up:SetFromAlpha(0.3); up:SetToAlpha(1); up:SetDuration(0.45); up:SetOrder(1)
  if up.SetSmoothing then up:SetSmoothing("OUT") end
  local down = ag:CreateAnimation("Alpha")
  down:SetFromAlpha(1); down:SetToAlpha(0.55); down:SetDuration(0.6); down:SetOrder(2)
  local back = ag:CreateAnimation("Alpha")
  back:SetFromAlpha(0.55); back:SetToAlpha(1); back:SetDuration(0.6); back:SetOrder(3)
  g.pulse = ag
  return g
end

function M:CreateSlot(i)
  local parent = self.strip
  local ok, b = pcall(CreateFrame, "Button", "ShardsMissingBuffsButton" .. i, parent, "SecureActionButtonTemplate")
  if not ok or not b then b = CreateFrame("Button", nil, parent) end
  b:SetID(i)
  b:RegisterForClicks("AnyUp", "AnyDown") -- like the quest item button: key bindings press on key down
  b:SetAttribute("type2", "macro") -- right-click casts nothing: it opens the menu (PostClick)
  b:SetAttribute("macrotext2", "")
  b.icon = b:CreateTexture(nil, "ARTWORK")
  b.icon:SetAllPoints()
  b.icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
  Theme:CreateShadow(b, 2)
  b.glow = makeGlow(b)
  b.timer = Theme:CreateFontString(b.glow, 11, "OVERLAY", "OUTLINE")
  b.timer:SetPoint("BOTTOMRIGHT", b, "BOTTOMRIGHT", -1, 1)

  b:SetScript("OnEnter", slotOnEnter)
  b:SetScript("OnLeave", slotOnLeave)
  b:SetScript("PostClick", slotPostClick)
  b:HookScript("OnHide", slotOnLeave) -- icon gone: its tooltip too
  b:Hide()
  return b
end

function M:BuildStrip()
  local strip = CreateFrame("Frame", nil, UIParent)
  strip:SetFrameStrata("MEDIUM")
  self.strip = strip

  strip.alert = Theme:CreateFontString(strip, 13)
  strip.alert:SetTextColor(Theme:Color("danger"))

  self.slots = {}
  for i = 1, MAX_SLOTS do self.slots[i] = self:CreateSlot(i) end

  self:LayoutStrip()
  local preset = ns.Input:Layout()
  local y = -(DEFAULT_TOP[preset] or DEFAULT_TOP.desktop)
  self.mover = ns.Movers:Register(strip, "missingbuffs", "Missing buffs", { "TOP", "TOP", 0, y })
end

-- strip size from the settings; slot positions are set in Render
function M:LayoutStrip()
  local strip, db = self.strip, self.db
  local size = db.size
  local count = math.min(db.maxIcons, MAX_SLOTS)
  strip:SetSize(count * (size + GAP) - GAP, size)
  for _, b in ipairs(self.slots) do
    b:SetSize(size, size)
    b.glow:SetDepth(math.max(5, math.floor(size * 0.28)))
  end
  strip.alert:ClearAllPoints()
  if ALERT_BELOW[ns.Input:Layout()] then strip.alert:SetPoint("TOP", strip, "BOTTOM", 0, -6)
  else strip.alert:SetPoint("BOTTOM", strip, "TOP", 0, 8) end
  if self.mover then ns.Movers:UpdateSize("missingbuffs") end
end

-- what a click does for a rule: sets the secure attributes; returns a short text
function M:SetAction(b, r)
  local def = r.def
  local cast = self:CastName(r)
  b:SetAttribute("type", nil)
  b:SetAttribute("spell", nil)
  b:SetAttribute("macrotext", nil)
  b:SetAttribute("unit", nil)

  if def.kind == "weapon" and def.use then
    local id = bestItem(def.use)
    if not id then return nil end
    b:SetAttribute("type", "macro")
    b:SetAttribute("macrotext", "/use item:" .. id .. "\n/use " .. (def.slot == "off" and 17 or 16))
    return "apply " .. (itemName(id) or "poison")
  end
  if def.kind == "weapon" and def.slot == "off" then return nil end
  if def.food then
    local id = bestFood(def.food)
    if not id then return nil end
    b:SetAttribute("type", "macro")
    b:SetAttribute("macrotext", "/use item:" .. id)
    return "eat " .. (itemName(id) or "food")
  end
  if def.kind == "pet" and def.revive and UnitExists("pet") and Plain(UnitIsDead("pet")) then
    cast = spellName(def.revive)
  end
  if not cast then return nil end
  if def.kind == "form" then
    -- casting the form you're in leaves it (druids): only cast when not in it.
    -- In combat a fixed icon stays clickable (secure), so this matters there.
    local n = (GetNumShapeshiftForms and Plain(GetNumShapeshiftForms())) or 0
    for i = 1, n do
      local _, _, _, id = GetShapeshiftFormInfo(i)
      if spellName(Plain(id)) == cast then
        b:SetAttribute("type", "macro")
        b:SetAttribute("macrotext", "/cast [nostance:" .. i .. "] " .. cast)
        return "cast " .. cast
      end
    end
  end
  b:SetAttribute("type", "spell")
  b:SetAttribute("spell", cast)
  if def.kind == "aura" then b:SetAttribute("unit", "player") end
  return "cast " .. cast
end

-- Full render: layout, icons, actions. Out of combat only (secure buttons).
function M:Render()
  if not self.strip then return end
  if InCombatLockdown() then return self:RenderCombat() end
  local db = self.db
  local list = self.results
  if self.sampleMode then list = self:Samples() end

  local count = math.min(#list, db.maxIcons, MAX_SLOTS)
  local size = db.size
  local step = size + GAP
  local width = count * step - GAP
  local stripW = self.strip:GetWidth()
  local x0
  if db.grow == "right" then x0 = 0
  elseif db.grow == "left" then x0 = stripW - width
  else x0 = (stripW - width) / 2 end

  for i, b in ipairs(self.slots) do
    local e = list[i]
    if i <= count and e then
      b.entry = e
      b:ClearAllPoints()
      b:SetPoint("TOPLEFT", self.strip, "TOPLEFT", x0 + (i - 1) * step, 0)
      if e.sample then
        b.icon:SetTexture(e.icon)
        b.actionText = nil
        b:SetAttribute("type", nil)
      else
        b.icon:SetTexture(self:RuleIcon(e.rule))
        b.actionText = self:SetAction(b, e.rule)
      end
      b.timer:SetText(e.text or "")
      b.timer:SetTextColor(Theme:Color(e.state == "expiring" and "warning" or "text"))
      b.glow:SetColor(e.urgent and "danger" or "warning")
      b:SetAlpha(1)
      b.faded = nil
      local wasShown = b:IsShown() and b.lastKey == (e.rule and e.rule.key)
      b:Show()
      if e.urgent and not wasShown then b.glow.pulse:Play() end
      b.lastKey = e.rule and e.rule.key
    else
      b.entry, b.lastKey = nil, nil
      b:SetAttribute("type", nil)
      b:Hide()
    end
  end

  self:RenderAlert(list)
  self.shownKeys = {}
  for i = 1, count do
    local e = list[i]
    if e.rule then self.shownKeys[e.rule.key] = true end
  end
end

-- In combat: no layout changes. Fixed icons fade out; anything newly missing
-- goes into the alert line.
function M:RenderCombat()
  local byKey = {}
  for _, e in ipairs(self.results) do if e.rule then byKey[e.rule.key] = e end end
  for _, b in ipairs(self.slots) do
    local e = b.entry
    if e and not e.sample and b:IsShown() then
      local now = byKey[e.rule.key]
      b:SetAlpha(now and 1 or 0)
      -- a secure button can't hide in combat: faded out, it shows no tooltip either
      local wasFaded = b.faded
      b.faded = not now or nil
      if b.faded and not wasFaded then slotOnLeave(b)
      elseif wasFaded and not b.faded and b:IsMouseOver() then slotOnEnter(b) end
      if now then
        b.entry = now
        b.timer:SetText(now.text or "")
        b.glow:SetColor(now.urgent and "danger" or "warning")
      end
    end
  end
  local extra = {}
  for _, e in ipairs(self.results) do
    if not (self.shownKeys and self.shownKeys[e.rule.key]) then extra[#extra + 1] = e end
  end
  self:RenderAlert(extra, true)
end

-- the text line: urgent checks by name ("Aspect of the Hawk is off")
function M:RenderAlert(list, inCombat)
  local names = {}
  if self.db.prepullText then
    for _, e in ipairs(list) do
      if e.urgent or (inCombat and e.state == "missing") then
        names[#names + 1] = e.sample and e.title or self:RuleTitle(e.rule)
        if #names >= 2 then break end
      end
    end
  end
  self.strip.alert:SetText(#names > 0 and (table.concat(names, ", ") .. (#names > 1 and " are off" or " is off")) or "")
end

function M:Samples()
  local out = {}
  local rules = self.rules or {}
  for _, r in ipairs(rules) do
    if r.def.group ~= "custom" then
      local icon = self:RuleIcon(r)
      out[#out + 1] = { sample = true, label = r.def.label, title = self:RuleTitle(r), icon = icon,
        state = #out == 2 and "expiring" or "missing", text = #out == 2 and "4m" or nil, urgent = #out == 0 }
      if #out >= 3 then break end
    end
  end
  if #out == 0 then
    out[1] = { sample = true, label = "Buff", title = "Missing buff", icon = 136243, state = "missing" }
  end
  return out
end

--------------------------------------------------------------------------
-- Right-click menu
--------------------------------------------------------------------------

function M:Snooze(r, minutes)
  self.snoozed[r.key] = minutes and (GetTime() + minutes * 60) or true
  self:Update()
end

function M:OpenSlotMenu(owner, r)
  local items = {
    { text = self:RuleTitle(r), isTitle = true },
    { text = "Snooze for " .. self.db.snoozeMinutes .. " min", func = function() self:Snooze(r, self.db.snoozeMinutes) end },
    { text = "Snooze until reload", func = function() self:Snooze(r) end },
    { text = "Stop checking this", func = function() self:SetOn(r.def, false) end },
    { divider = true },
    { text = "Buff Reminders settings", func = function() self:OpenSettings() end },
  }
  ns.Kit:Menu(owner, items, { anchor = "TOP", relPoint = "BOTTOM", y = -20, width = 190 })
end

function M:OpenSettings()
  if not ns.Config.frame or not ns.Config.frame:IsShown() then ns.Config:Toggle() end
  ns.Config:ShowPage("MissingBuffs")
end

--------------------------------------------------------------------------
-- Updates
--------------------------------------------------------------------------

function M:Update()
  self.dirty = true
end

-- rules changed (settings, spellbook): rebuild and redraw
function M:Refresh()
  if not self.enabled then return end
  self:BuildRules()
  self:Update()
end

function M:Run()
  self.dirty = false
  self.sampleMode = ns.previewActive or self.editing
  self:Evaluate()
  self:Render()
  if self.db.sound and not self.sampleMode then
    local now = GetTime()
    for _, e in ipairs(self.results) do
      local k = e.rule.key
      if not self.alerted[k] and e.state == "missing" then
        self.alerted[k] = true
        if now - (self.lastSound or 0) > 5 then
          self.lastSound = now
          PlaySound(SOUNDKIT and SOUNDKIT.RAID_WARNING or 8959, "Master")
        end
      end
    end
    for k in pairs(self.alerted) do
      local still
      for _, e in ipairs(self.results) do if e.rule.key == k then still = true break end end
      if not still then self.alerted[k] = nil end
    end
  end
end

-- In combat the buff list is the one read before the pull. Your own casts
-- still arrive: casting one of an exclusive set (aspects: one at a time)
-- updates that list, so switching aspect mid-fight is seen straight away.
function M:OnOwnCast(spellID)
  if self.aurasLive or not self.rules then return end -- buffs readable: UNIT_AURA covers it
  local name = spellName(Plain(spellID))
  if not name then return end
  for _, r in ipairs(self.rules) do
    if r.def.exclusive and r.names[name] then
      for n in pairs(r.names) do self.auras[n] = nil end
      self.auras[name] = 0 -- on, no timer
      self:Update()
      return
    end
  end
end

function M:OnEnable()
  self.class = select(2, UnitClass("player"))
  self.auras, self.scratchAuras = {}, {}
  self.forms, self.tracking = {}, {}
  self.results = {}
  self.snoozed = {}
  self.alerted = {}

  self:BuildRules()
  self:BuildStrip()

  local driver = CreateFrame("Frame", nil, UIParent)
  local since, tick = 0, 0
  driver:SetScript("OnUpdate", function(_, elapsed)
    since, tick = since + elapsed, tick + elapsed
    if (self.dirty and since > 0.15) or tick > 1 then
      since, tick = 0, 0
      ns:SafeCall("MissingBuffs:Run", self.Run, self)
    end
  end)
  self.driver = driver

  local function update() self:Update() end
  local function rebuild() self:Refresh() end
  for _, e in ipairs({ "PLAYER_ENTERING_WORLD", "PLAYER_REGEN_DISABLED", "PLAYER_REGEN_ENABLED",
    "UPDATE_SHAPESHIFT_FORM", "UPDATE_SHAPESHIFT_FORMS", "PLAYER_TARGET_CHANGED", "BAG_UPDATE_DELAYED",
    "PLAYER_UPDATE_RESTING", "PLAYER_DEAD", "PLAYER_ALIVE", "PLAYER_UNGHOST", "PLAYER_CONTROL_LOST",
    "PLAYER_CONTROL_GAINED", "MINIMAP_UPDATE_TRACKING", "PLAYER_MOUNT_DISPLAY_CHANGED", "UNIT_HAPPINESS",
    "PET_UI_UPDATE" }) do
    self:RegisterEvent(e, update)
  end
  for _, e in ipairs({ "SPELLS_CHANGED", "LEARNED_SPELL_IN_SKILL_LINE", "SKILL_LINES_CHANGED", "PLAYER_LEVEL_UP",
    "CHARACTER_POINTS_CHANGED" }) do
    self:RegisterEvent(e, rebuild)
  end
  self:RegisterEvent("UNIT_AURA", function(_, _, unit) if unit == "player" then update() end end)
  self:RegisterEvent("UNIT_SPELLCAST_SUCCEEDED", function(_, _, unit, _, spellID)
    if unit == "player" then self:OnOwnCast(spellID) end
  end)
  self:RegisterEvent("UNIT_INVENTORY_CHANGED", function(_, _, unit) if unit == "player" then update() end end)
  self:RegisterEvent("UNIT_PET", function(_, _, unit) if unit == "player" then update() end end)

  self:RegisterCallback("ROLE_CHANGED", rebuild)
  self:RegisterCallback("PREVIEW_CHANGED", update)
  self:RegisterCallback("MOVERS_TOGGLED", function(_, _, on)
    if on == nil then on = ns.EditMode and ns.EditMode.active end
    self.editing = on and true or false
    self:Update()
  end)
  self:Update()
end

-- settings that change the strip's size
function M:ApplyLayout()
  if not self.strip then return end
  ns:RunAfterCombat(function()
    self:LayoutStrip()
    self:Update()
  end)
end
