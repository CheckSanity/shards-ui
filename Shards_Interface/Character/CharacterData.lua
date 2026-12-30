local ns = Shards -- the core's namespace (this file is part of a load-on-demand pack)

-- Character window data (canvas "Shards character window", direction B):
-- slots and what's worn, upgrades waiting in the bags, stats ordered by
-- role, equipment sets and titles. Read-only helpers; the window
-- (Character.lua) draws them. Every number goes through Plain before any
-- maths; a secret one is handed to the widget as it is (raw).

local Plain = ns.Compat.Plain

local D = {}
ns.CharacterData = D

-- every return value passes through (GetSkillLineInfo gives 13, GetFactionInfo 14)
local function pass(ok, ...)
  if ok then return ... end
end
local function call(fn, ...)
  if type(fn) ~= "function" then return end
  return pass(pcall(fn, ...))
end
D.call = call

local getInfo = C_Item.GetItemInfo
local getInstant = C_Item.GetItemInfoInstant

local function classFile() return select(2, UnitClass("player")) end
local function level() return Plain(UnitLevel("player")) or 1 end

--------------------------------------------------------------------------
-- Slots
--------------------------------------------------------------------------

local AMMO_CLASSES = { HUNTER = true, ROGUE = true, WARRIOR = true }
local RELIC_CLASSES = { DRUID = true, PALADIN = true, SHAMAN = true }

-- left column, right column, the row under the model
D.LEFT = { "HeadSlot", "NeckSlot", "ShoulderSlot", "BackSlot", "ChestSlot", "ShirtSlot", "TabardSlot", "WristSlot" }
D.RIGHT = { "HandsSlot", "WaistSlot", "LegsSlot", "FeetSlot", "Finger0Slot", "Finger1Slot", "Trinket0Slot", "Trinket1Slot" }
function D:BottomSlots()
  local list = { "MainHandSlot", "SecondaryHandSlot", "RangedSlot" }
  if AMMO_CLASSES[classFile()] then table.insert(list, "AmmoSlot") end
  return list
end

local slotCache = {}
-- slot name -> id, empty-slot texture, label (class: whose, for the relic; yours when left out)
function D:Slot(name, class)
  class = class or classFile()
  local key = name == "RangedSlot" and RELIC_CLASSES[class] and "Relic" or name
  local s = slotCache[key]
  if s then return s end
  local id, empty = call(GetInventorySlotInfo, name)
  local label = _G[name:upper()]
  if key == "Relic" then label = _G.INVTYPE_RELIC or label end
  s = { name = name, id = id, empty = empty, label = (type(label) == "string" and label ~= "") and label or name:gsub("Slot$", "") }
  slotCache[key] = s
  return s
end

local function itemLevel(link)
  local f = C_Item.GetDetailedItemLevelInfo
  local lvl = f and Plain((call(f, link)))
  if not lvl then lvl = Plain(select(4, getInfo(link))) end
  return lvl
end

-- what's in a slot: { link, icon, quality, ilvl, kind, dur, durMax, count }
-- or nil when it's empty. unit: somebody inspected (no durability, no count)
function D:Worn(id, unit)
  if not id then return end
  local mine = not unit
  unit = unit or "player"
  local link = GetInventoryItemLink(unit, id)
  local icon = GetInventoryItemTexture(unit, id)
  if not link and not icon then return end
  local w = { id = id, link = Plain(link), icon = icon }
  w.quality = Plain(call(GetInventoryItemQuality, unit, id))
  if w.link then
    local name, _, q, _, _, kind, subKind, _, equipLoc = getInfo(w.link)
    w.name = name
    w.quality = w.quality or q
    w.ilvl = itemLevel(w.link)
    w.equipLoc = equipLoc
    w.kind = (subKind and subKind ~= "" and subKind) or (equipLoc and _G[equipLoc]) or kind
  end
  if not mine then return w end
  local cur, max = call(GetInventoryItemDurability, id)
  cur, max = Plain(cur), Plain(max)
  if cur and max and max > 0 then w.dur, w.durMax = cur, max end
  if id == 0 then w.count = Plain(call(GetInventoryItemCount, "player", id)) end
  return w
end

--------------------------------------------------------------------------
-- Bags: what could go in each slot, and the upgrades
--------------------------------------------------------------------------

local function bagItems()
  local out = {}
  local last = NUM_BAG_SLOTS or 4
  for bag = 0, last do
    for slot = 1, (Plain(ns.Compat.GetContainerNumSlots(bag)) or 0) do
      local info = ns.Compat.GetContainerItemInfo(bag, slot)
      local link = info and Plain(info.hyperlink)
      if link then
        local _, _, _, equipLoc = getInstant(link)
        local ids = equipLoc and ns.Gear:SlotsFor(equipLoc)
        if ids then table.insert(out, { link = link, bag = bag, slot = slot, equipLoc = equipLoc, ids = ids, icon = info.iconFileID }) end
      end
    end
  end
  return out
end

local function fits(item, id)
  for _, s in ipairs(item.ids) do if s == id then return true end end
  return false
end

-- the slot an upgrade goes to: an empty one first, else the one holding the
-- item Gear compared it against (two-handers: the main hand)
local function targetSlot(item, r)
  if item.equipLoc == "INVTYPE_2HWEAPON" then return 16 end
  if r.slot then return r.slot end
  if r.newSlot then
    for _, id in ipairs(item.ids) do if not GetInventoryItemLink("player", id) then return id end end
  end
  local vs = r.vs and r.vs.link
  if vs then
    for _, id in ipairs(item.ids) do if GetInventoryItemLink("player", id) == vs then return id end end
  end
  return item.ids[1]
end

-- ups[slotId] = { pct = number|nil (nil: empty slot), link }; also the
-- candidates for every slot. Gear's verdicts come cached per item.
function D:ScanBags()
  local ups, byId = {}, {}
  for _, item in ipairs(bagItems()) do
    for _, id in ipairs(item.ids) do
      byId[id] = byId[id] or {}
      table.insert(byId[id], item)
    end
    local r = ns.Gear:Evaluate(item.link)
    item.eval = r
    if r and r.verdict == "up" then
      local id = targetSlot(item, r)
      local cur = ups[id]
      local pct = r.pct -- nil for an empty slot (Gear leaves it out)
      if r.newSlot then pct = nil end
      if not cur or (cur.pct and (pct == nil or pct > cur.pct)) then ups[id] = { pct = pct, link = item.link } end
    end
  end
  self.ups, self.candidates = ups, byId
  return ups
end

function D:Candidates(id)
  local list = {}
  for _, item in ipairs((self.candidates or {})[id] or {}) do
    -- rings, trinkets, one-handers: the verdict against this slot's item
    if fits(item, id) then
      local slotEval = item.eval and item.eval.bySlot and item.eval.bySlot[id]
      table.insert(list, slotEval and setmetatable({ eval = slotEval }, { __index = item }) or item)
    end
  end
  -- upgrades first, then by score change
  local order = { up = 1, side = 2, down = 3, no = 4 }
  table.sort(list, function(a, b)
    local va, vb = a.eval and a.eval.verdict or "no", b.eval and b.eval.verdict or "no"
    if va ~= vb then return (order[va] or 5) < (order[vb] or 5) end
    return ((a.eval and a.eval.pct) or 0) > ((b.eval and b.eval.pct) or 0)
  end)
  return list
end

function D:UpgradeCount()
  local n = 0
  for _ in pairs(self.ups or {}) do n = n + 1 end
  return n
end

--------------------------------------------------------------------------
-- Footer: item level, durability, repair
--------------------------------------------------------------------------

local AVG_SLOTS = { 1, 2, 3, 15, 5, 9, 10, 6, 7, 8, 11, 12, 13, 14, 16, 17, 18 }

function D:AverageItemLevel(unit)
  local equipped
  if unit then equipped = Plain((call(C_PaperDollInfo.GetInspectItemLevel, unit)))
  else equipped = Plain((select(2, call(GetAverageItemLevel)))) end
  if equipped and equipped > 0 then return equipped end
  unit = unit or "player"
  local sum = 0
  for _, id in ipairs(AVG_SLOTS) do
    local link = GetInventoryItemLink(unit, id)
    local lvl = link and itemLevel(Plain(link) or "") or 0
    -- a two-hander counts for the empty off hand too (as Blizzard does)
    if id == 17 and not link then
      local mh = Plain(GetInventoryItemLink(unit, 16))
      local loc = mh and select(4, getInstant(mh))
      if loc == "INVTYPE_2HWEAPON" then lvl = itemLevel(mh) or 0 end
    end
    sum = sum + (lvl or 0)
  end
  return sum / #AVG_SLOTS
end

function D:Durability()
  local cur, max = 0, 0
  for id = 1, 18 do
    local c, m = call(GetInventoryItemDurability, id)
    c, m = Plain(c), Plain(m)
    if c and m and m > 0 then cur, max = cur + c, max + m end
  end
  if max == 0 then return nil end
  return cur / max * 100
end

local scanTip
local function repairCost(id)
  if C_TooltipInfo and C_TooltipInfo.GetInventoryItem then
    local ok, data = pcall(C_TooltipInfo.GetInventoryItem, "player", id)
    local cost = ok and type(data) == "table" and Plain(data.repairCost)
    if cost then return cost end -- no field: ask the scan tooltip below
  end
  if not scanTip then scanTip = CreateFrame("GameTooltip", nil, UIParent, "GameTooltipTemplate") end
  scanTip:SetOwner(UIParent, "ANCHOR_NONE")
  local ok, _, _, cost = pcall(scanTip.SetInventoryItem, scanTip, "player", id)
  scanTip:Hide()
  return ok and Plain(cost) or 0
end

function D:RepairCost()
  local total = 0
  for id = 1, 18 do
    local c, m = call(GetInventoryItemDurability, id)
    c, m = Plain(c), Plain(m)
    if c and m and c < m then total = total + (repairCost(id) or 0) end
  end
  return total
end

--------------------------------------------------------------------------
-- Stats, ordered by role
--------------------------------------------------------------------------

local HELP = {
  heal = "Added to your healing spells; longer casts get more of it.",
  spell = "Added to your damage spells; longer casts get more of it. Your best school.",
  scrit = "Chance for a spell to land a critical effect: 150% healing or damage.",
  shit = "Spell hit from gear and talents: lowers the chance a hostile spell is resisted.",
  regen = "Mana regained every 5 seconds once you haven't cast for 5 seconds (mostly Spirit).",
  casting = "Mana you still regain every 5 seconds while casting (gear with mana per 5 sec).",
  mana = "Your maximum mana.",
  ap = "Attack power: every 14 adds 1 damage per second to your melee attacks.",
  rap = "Ranged attack power: every 14 adds 1 damage per second to your ranged attacks.",
  crit = "Chance for a melee hit to be a critical strike, for double damage.",
  rcrit = "Chance for a ranged hit to be a critical strike.",
  hit = "Hit from gear and talents: lowers your chance to miss.",
  damage = "Main-hand damage per hit, before the target's armor.",
  rdamage = "Ranged weapon damage per shot, before the target's armor.",
  speed = "Seconds between swings: main hand, then off hand.",
  rspeed = "Seconds between ranged shots.",
  armor = "Lowers physical damage you take; the % is against an enemy of your level.",
  defense = "Defense skill: lowers the chance to be hit and critically hit, and raises dodge, parry and block.",
  dodge = "Chance to dodge a melee attack.",
  parry = "Chance to parry a melee attack.",
  block = "Chance to block an attack with your shield.",
  health = "Your maximum health.",
}
D.HELP = HELP

local function pct(v) return v and string.format("%.2f%%", v) or nil end
local function signedPct(v)
  if not v then return nil end
  return string.format("%s%g%%", v >= 0 and "+" or "", math.floor(v * 100 + 0.5) / 100)
end
local function short(n)
  if not n then return nil end
  n = math.floor(n + 0.5)
  if n >= 10000 then return string.format("%.1fk", n / 1000) end
  return tostring(n)
end

-- a row: key, label, text (nil: show raw), raw (maybe secret), colour key
local function row(key, label, text, raw, color)
  return { key = key, k = label, v = text, raw = raw, color = color, help = HELP[key] }
end

local function attackPower(fn)
  local base, pos, neg = call(fn, "player")
  local b, p, n = Plain(base), Plain(pos) or 0, Plain(neg) or 0
  if not b then return nil, base end
  return b + p + n, nil, (p > 0 and "success") or (n < 0 and "danger") or nil
end

local function maxSchool(fn)
  local best
  for school = 2, 7 do
    local v = Plain(call(fn, school))
    if v and (not best or v > best) then best = v end
  end
  return best
end

local function stat(key)
  if key == "ap" then local v, raw, c = attackPower(UnitAttackPower); return row(key, "Attack power", short(v), raw, c) end
  if key == "rap" then local v, raw, c = attackPower(UnitRangedAttackPower); return row(key, "Ranged attack power", short(v), raw, c) end
  if key == "crit" then return row(key, "Crit", pct(Plain(call(GetCritChance)))) end
  if key == "rcrit" then return row(key, "Ranged crit", pct(Plain(call(GetRangedCritChance)))) end
  if key == "hit" then return row(key, "Hit", signedPct(Plain(call(GetHitModifier)) or 0)) end
  if key == "damage" then
    local lo, hi = call(UnitDamage, "player")
    lo, hi = Plain(lo), Plain(hi)
    return row(key, "Damage", lo and hi and (math.max(1, math.floor(lo)) .. "–" .. math.ceil(hi)) or nil)
  end
  if key == "speed" then
    local mh, oh = call(UnitAttackSpeed, "player")
    mh, oh = Plain(mh), Plain(oh)
    local t = mh and string.format("%.2f s", mh) or nil
    if t and oh and oh > 0 then t = t .. string.format(" / %.2f", oh) end
    return row(key, "Speed", t)
  end
  if key == "rdamage" then
    local speed, lo, hi = call(UnitRangedDamage, "player")
    lo, hi = Plain(lo), Plain(hi)
    return row(key, "Ranged damage", lo and hi and hi > 0 and (math.max(1, math.floor(lo)) .. "–" .. math.ceil(hi)) or "–")
  end
  if key == "rspeed" then
    local speed = Plain(call(UnitRangedDamage, "player"))
    return row(key, "Ranged speed", speed and speed > 0 and string.format("%.2f s", speed) or "–")
  end
  if key == "heal" then return row(key, "Bonus healing", "+" .. (short(Plain(call(GetSpellBonusHealing))) or "0")) end
  if key == "spell" then return row(key, "Spell damage", "+" .. (short(maxSchool(GetSpellBonusDamage)) or "0")) end
  if key == "scrit" then return row(key, "Spell crit", pct(maxSchool(GetSpellCritChance))) end
  if key == "shit" then return row(key, "Spell hit", signedPct(Plain(call(GetSpellHitModifier)) or 0)) end
  if key == "regen" or key == "casting" then
    local base, casting = call(GetManaRegen)
    local v = Plain(key == "regen" and base or casting)
    return row(key, key == "regen" and "Mana regen" or "While casting", v and (math.floor(v * 5 + 0.5) .. " per 5 s") or nil)
  end
  if key == "mana" then local raw = UnitPowerMax("player", 0); return row(key, "Mana", short(Plain(raw)), raw) end
  if key == "health" then local raw = UnitHealthMax("player"); return row(key, "Health", short(Plain(raw)), raw) end
  if key == "armor" then
    local _, effective = call(UnitArmor, "player")
    local a = Plain(effective)
    if not a then return row(key, "Armor", nil, effective) end
    local lvl = level()
    local red
    if type(PaperDollFrame_GetArmorReduction) == "function" then red = Plain(call(PaperDollFrame_GetArmorReduction, a, lvl)) end
    if not red then red = a / (a + 400 + 85 * lvl) * 100 end
    return row(key, "Armor", short(a) .. string.format(" · %.1f%%", math.min(75, red)))
  end
  if key == "defense" then
    local base, mod = call(UnitDefenseSkill, "player")
    base, mod = Plain(base), Plain(mod) or 0
    return row(key, "Defense", base and tostring(base + mod) or nil, nil, mod > 0 and "success" or nil)
  end
  if key == "dodge" then return row(key, "Dodge", pct(Plain(call(GetDodgeChance)))) end
  if key == "parry" then return row(key, "Parry", pct(Plain(call(GetParryChance)))) end
  if key == "block" then return row(key, "Block", pct(Plain(call(GetBlockChance)))) end
end

-- parry and block only for those who have them
local function keep(r)
  if not r then return false end
  if (r.key == "parry" or r.key == "block") and (r.v == nil or r.v == "0.00%") then return false end
  return true
end

local GROUPS = {
  healer = { { "Healing", { "heal", "scrit", "regen", "casting", "mana" } }, { "Defense", { "armor", "dodge" } } },
  caster = { { "Spells", { "spell", "scrit", "shit", "regen", "mana" } }, { "Defense", { "armor", "dodge" } } },
  melee = { { "Melee", { "ap", "crit", "hit", "damage", "speed" } }, { "Defense", { "armor", "dodge", "parry", "block" } } },
  hunter = { { "Ranged", { "rap", "rcrit", "hit", "rdamage", "rspeed" } }, { "Defense", { "armor", "dodge" } } },
  tank = { { "Defense", { "armor", "defense", "dodge", "parry", "block", "health" } }, { "Threat", { "ap", "hit", "crit" } } },
}

local ATTRS = { { "STR", "STRENGTH" }, { "AGI", "AGILITY" }, { "STA", "STAMINA" }, { "INT", "INTELLECT" }, { "SPI", "SPIRIT" } }
local ATTR_NAMES = { "Strength", "Agility", "Stamina", "Intellect", "Spirit" }

function D:Stats()
  local role = ns.Gear:Role()
  local w = ns.Gear:Weights()
  local out = { role = role, attrs = {}, groups = {}, resists = {} }
  for i, a in ipairs(ATTRS) do
    local _, value, pos, neg = call(UnitStat, "player", i)
    local p, n = Plain(pos) or 0, Plain(neg) or 0
    table.insert(out.attrs, { short = a[1], name = _G["SPELL_STAT" .. i .. "_NAME"] or ATTR_NAMES[i],
      v = Plain(value) and tostring(Plain(value)) or nil, raw = value,
      color = (p > 0 and "success") or (n < 0 and "danger") or nil,
      key = (w[a[2]] or 0) >= 0.5 })
  end
  for _, g in ipairs(GROUPS[role] or GROUPS.melee) do
    local rows = {}
    for _, key in ipairs(g[2]) do
      local r = stat(key)
      if keep(r) then table.insert(rows, r) end
    end
    table.insert(out.groups, { label = g[1], rows = rows })
  end
  -- resistances: arcane, fire, nature, frost, shadow
  for _, s in ipairs({ { 6, "Arcane" }, { 2, "Fire" }, { 3, "Nature" }, { 4, "Frost" }, { 5, "Shadow" } }) do
    local _, total = call(UnitResistance, "player", s[1])
    local name = _G["RESISTANCE" .. s[1] .. "_NAME"] or (s[2] .. " Resistance")
    table.insert(out.resists, { short = s[2], name = name, v = tostring(Plain(total) or 0) })
  end
  return out
end

--------------------------------------------------------------------------
-- Header
--------------------------------------------------------------------------

function D:Header(unit)
  local h = {}
  local mine = not unit
  unit = unit or "player"
  h.name, h.surname = ns.Compat.UnitNames(unit)
  h.level = Plain(UnitLevel(unit))
  h.race = Plain((UnitRace(unit)))
  h.className, h.class = UnitClass(unit)
  h.className, h.class = Plain(h.className), Plain(h.class)
  local guild, rank = GetGuildInfo(unit)
  h.guild, h.rank = Plain(guild), Plain(rank)
  if not mine then return h end
  local id = Plain(call(GetCurrentTitle))
  if id and id > 0 then h.title = self:TitleName(id) end
  local maxLevel = Plain(call(GetMaxPlayerLevel)) or 60
  if h.level and h.level < maxLevel and not call(IsXPUserDisabled) then
    h.xp, h.xpMax = UnitXP("player"), UnitXPMax("player")
    h.rested = Plain(call(GetXPExhaustion))
  end
  return h
end

--------------------------------------------------------------------------
-- Equipment sets
--------------------------------------------------------------------------

function D:HasSets()
  return C_EquipmentSet ~= nil and type(C_EquipmentSet.GetEquipmentSetIDs) == "function"
    and call(C_EquipmentSet.CanUseEquipmentSets) ~= false
end

function D:Sets()
  local list = {}
  if not self:HasSets() then return list end
  for _, id in ipairs(call(C_EquipmentSet.GetEquipmentSetIDs) or {}) do
    local name, icon, setID, isEquipped, numItems, numEquipped, numInInventory, numLost = call(C_EquipmentSet.GetEquipmentSetInfo, id)
    if name then
      table.insert(list, { id = setID or id, name = name, icon = icon, worn = isEquipped and true or false,
        items = Plain(numItems) or 0, equipped = Plain(numEquipped) or 0, bags = Plain(numInInventory) or 0, lost = Plain(numLost) or 0 })
    end
  end
  table.sort(list, function(a, b) return a.name:lower() < b.name:lower() end)
  return list
end

--------------------------------------------------------------------------
-- Titles
--------------------------------------------------------------------------

function D:TitleName(id)
  local name = call(GetTitleName, id)
  if type(name) ~= "string" then return nil end
  name = name:gsub("%%s", ""):gsub(",", ""):match("^%s*(.-)%s*$")
  return name ~= "" and name or nil
end

function D:Titles()
  local list = { { id = -1, name = "No title" } }
  local current = Plain(call(GetCurrentTitle)) or -1
  for i = 1, (Plain(call(GetNumTitles)) or 0) do
    if call(IsTitleKnown, i) then
      local name = self:TitleName(i)
      if name then table.insert(list, { id = i, name = name }) end
    end
  end
  for _, t in ipairs(list) do t.current = (t.id == current) or (t.id == -1 and current <= 0) end
  return list
end
