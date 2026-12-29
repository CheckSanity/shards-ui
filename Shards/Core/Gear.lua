local addonName, ns = ...

-- Gear: "should I take it?" for an item link (board "Item comparison").
--   Gear:Evaluate(link) -> {
--     verdict = "up" | "side" | "down" | "no",
--     pct     = score change in % (nil for a new slot / not for you),
--     newSlot = true when the slot is empty,
--     reason  = one plain sentence,
--     vs      = { link, name, quality, ilvl } the item it replaces,
--     slot    = the inventory slot it would go to,
--     worn    = { { name, quality }, ... } everything it replaces (both hands: two),
--     rows    = { { key, name, old, new }, ... } only stats that change,
--     note    = an extra line (unique, a two-hander it replaces...),
--     options = for rings, trinkets and dual-wield one-handers: one entry per
--               slot ({ slot, link, name, quality, ilvl, verdict, pct,
--               newSlot, best }), the best swap first,
--     bySlot  = [slot] -> the verdict against that slot alone (same shape),
--   } or nil when it isn't gear.
-- The score is the sum of stats x weights for your class and role; the role
-- is the character's one (Role.lua): picked, or from your talents. Weapon DPS is weighted
-- by the slot it sits in (a bow's DPS is a hunter's main stat and nothing to
-- a warrior; an off hand hits for half). "Use:" and "Chance on hit:" effects
-- can't be scored: when one is at stake the verdict says so instead of
-- guessing.

local Plain, IsSecret = ns.Compat.Plain, ns.Compat.IsSecret

local Gear = {}
ns.Gear = Gear

local SLOTS = {
  INVTYPE_HEAD = { 1 }, INVTYPE_NECK = { 2 }, INVTYPE_SHOULDER = { 3 }, INVTYPE_BODY = { 4 },
  INVTYPE_CHEST = { 5 }, INVTYPE_ROBE = { 5 }, INVTYPE_WAIST = { 6 }, INVTYPE_LEGS = { 7 },
  INVTYPE_FEET = { 8 }, INVTYPE_WRIST = { 9 }, INVTYPE_HAND = { 10 }, INVTYPE_FINGER = { 11, 12 },
  INVTYPE_TRINKET = { 13, 14 }, INVTYPE_CLOAK = { 15 }, INVTYPE_WEAPON = { 16, 17 },
  INVTYPE_SHIELD = { 17 }, INVTYPE_2HWEAPON = { 16 }, INVTYPE_WEAPONMAINHAND = { 16 },
  INVTYPE_WEAPONOFFHAND = { 17 }, INVTYPE_HOLDABLE = { 17 }, INVTYPE_RANGED = { 18 },
  INVTYPE_RANGEDRIGHT = { 18 }, INVTYPE_THROWN = { 18 }, INVTYPE_RELIC = { 18 },
}
Gear.SLOTS = SLOTS

--------------------------------------------------------------------------
-- Roles and weights
--------------------------------------------------------------------------

-- weights per role, in "one point of the main stat" units. Hit and crit
-- come from items as percent (+1% = 1), so they weigh ~10 points each. A
-- class can tweak (melee: rogues and hunters live on agility, warriors and
-- paladins on strength). Weapon DPS is per slot: see dpsWeight.
local W = {
  melee = { STRENGTH = 1.0, AGILITY = 0.9, STAMINA = 0.45, ATTACK_POWER = 0.45, CRIT = 9, HIT = 10,
    ARMOR = 0.02, INTELLECT = 0.05, SPIRIT = 0.05 },
  tank = { STAMINA = 1.0, STRENGTH = 0.55, AGILITY = 0.6, ARMOR = 0.09, DEFENSE = 1.2, DODGE = 12, PARRY = 11,
    BLOCK = 8, BLOCK_VALUE = 0.3, HIT = 6 },
  hunter = { AGILITY = 1.0, ATTACK_POWER = 0.45, RANGED_ATTACK_POWER = 0.45, STAMINA = 0.45, INTELLECT = 0.3,
    CRIT = 9, HIT = 10, ARMOR = 0.02, STRENGTH = 0.05, SPIRIT = 0.05 },
  caster = { INTELLECT = 1.0, SPELL_POWER = 0.9, STAMINA = 0.45, SPIRIT = 0.35, SPELL_CRIT = 10, SPELL_HIT = 11,
    MANA_REGEN = 1.4, ARMOR = 0.005 },
  healer = { INTELLECT = 0.9, SPIRIT = 0.85, HEALING = 0.7, SPELL_POWER = 0.6, MANA_REGEN = 2.2, STAMINA = 0.35,
    SPELL_CRIT = 8, ARMOR = 0.005 },
}
local CLASS_TWEAK = {
  ROGUE = { AGILITY = 1.0, STRENGTH = 0.55 },
  WARRIOR = { STRENGTH = 1.0, AGILITY = 0.65 },
  PALADIN = { STRENGTH = 1.0, AGILITY = 0.45, INTELLECT = 0.3 },
  SHAMAN = { STRENGTH = 0.9, AGILITY = 0.7, INTELLECT = 0.35 },
  DRUID = { STRENGTH = 0.9, AGILITY = 0.95 },
}

-- weapon DPS per role and slot. One DPS is ~14 attack power of damage, so
-- for the one who swings it it's worth ~6 main-stat points: it is the
-- weapon's main stat. The off hand hits for half. A bow is a hunter's main
-- weapon and only a pull tool for a warrior; a wand is a caster's filler.
local MELEE_DPS = { melee = 6, tank = 2.5, hunter = 0.4, caster = 0, healer = 0 }
local RANGED_DPS = { melee = 0.4, tank = 0.3, hunter = 6, caster = 0, healer = 0 }
local WAND_DPS = { caster = 1.5, healer = 1.0 }
local OFF_HAND = 0.5
local WAND = 19 -- weapon subclass

-- item stat keys (GetItemStats) -> our short names
local KEYS = {
  ITEM_MOD_STRENGTH_SHORT = "STRENGTH", ITEM_MOD_AGILITY_SHORT = "AGILITY", ITEM_MOD_STAMINA_SHORT = "STAMINA",
  ITEM_MOD_INTELLECT_SHORT = "INTELLECT", ITEM_MOD_SPIRIT_SHORT = "SPIRIT",
  RESISTANCE0_NAME = "ARMOR", ITEM_MOD_ARMOR_SHORT = "ARMOR",
  ITEM_MOD_DAMAGE_PER_SECOND_SHORT = "DPS", ITEM_MOD_ATTACK_POWER_SHORT = "ATTACK_POWER",
  ITEM_MOD_RANGED_ATTACK_POWER_SHORT = "RANGED_ATTACK_POWER",
  ITEM_MOD_CRIT_RATING_SHORT = "CRIT", ITEM_MOD_CRIT_MELEE_RATING_SHORT = "CRIT", ITEM_MOD_CRIT_RANGED_RATING_SHORT = "CRIT",
  ITEM_MOD_HIT_RATING_SHORT = "HIT", ITEM_MOD_HIT_MELEE_RATING_SHORT = "HIT", ITEM_MOD_HIT_RANGED_RATING_SHORT = "HIT",
  ITEM_MOD_CRIT_SPELL_RATING_SHORT = "SPELL_CRIT", ITEM_MOD_HIT_SPELL_RATING_SHORT = "SPELL_HIT",
  ITEM_MOD_SPELL_POWER_SHORT = "SPELL_POWER", ITEM_MOD_SPELL_DAMAGE_DONE_SHORT = "SPELL_POWER",
  ITEM_MOD_SPELL_HEALING_DONE_SHORT = "HEALING", ITEM_MOD_MANA_REGENERATION_SHORT = "MANA_REGEN",
  ITEM_MOD_POWER_REGEN0_SHORT = "MANA_REGEN",
  ITEM_MOD_DEFENSE_SKILL_RATING_SHORT = "DEFENSE", ITEM_MOD_DODGE_RATING_SHORT = "DODGE",
  ITEM_MOD_PARRY_RATING_SHORT = "PARRY", ITEM_MOD_BLOCK_RATING_SHORT = "BLOCK",
  ITEM_MOD_BLOCK_VALUE_SHORT = "BLOCK_VALUE",
}

local function classFile()
  local _, c = UnitClass("player")
  return c
end

-- the character's role (Role.lua) as a set of weights, and true when it comes from the talents
function Gear:Role()
  local _, auto = ns.Role:Get()
  local entry = ns.Role:Entry()
  return entry and entry[4] or "melee", auto
end

function Gear:RoleLabel()
  local _, auto = ns.Role:Get()
  local entry = ns.Role:Entry()
  local className = UnitClass("player")
  return className .. " · " .. (entry and entry[2] or "") .. (auto and " (from talents)" or "")
end

-- the stat weights for your role (no weapon DPS: that depends on the slot)
function Gear:Weights()
  local role = self:Role()
  local w = {}
  for k, v in pairs(W[role] or W.melee) do w[k] = v end
  if role == "melee" or role == "hunter" then
    for k, v in pairs(CLASS_TWEAK[classFile()] or {}) do w[k] = v end
  end
  return w
end

local getInstant = C_Item.GetItemInfoInstant

-- what one point of weapon DPS is worth in this slot, for this item
local function dpsWeight(role, slot, link)
  if slot == 18 then
    local subclass = link and getInstant and select(7, getInstant(link))
    if subclass == WAND then return WAND_DPS[role] or 0 end
    return RANGED_DPS[role] or 0
  end
  if slot == 16 or slot == 17 then
    -- druids fight in forms: the weapon's damage doesn't count
    if classFile() == "DRUID" then return 0 end
    local v = MELEE_DPS[role] or 0
    if slot == 17 then v = v * OFF_HAND end
    return v
  end
  return 0
end

-- the weights for an item in a slot: the role's, plus its weapon DPS
function Gear:SlotWeights(w, slot, link)
  local out = {}
  for k, v in pairs(w) do out[k] = v end
  out.DPS = dpsWeight(self:Role(), slot, link)
  return out
end

--------------------------------------------------------------------------
-- Who can wear what, and where
--------------------------------------------------------------------------

-- armour subclass (Classic): 1 cloth, 2 leather, 3 mail, 4 plate, 6 shield
local ARMOR_OK = {
  [2] = { WARRIOR = 1, PALADIN = 1, HUNTER = 1, ROGUE = 1, SHAMAN = 1, DRUID = 1 },
  [3] = { WARRIOR = 1, PALADIN = 1, HUNTER = 40, SHAMAN = 40 },
  [4] = { WARRIOR = 40, PALADIN = 40 },
  [6] = { WARRIOR = 1, PALADIN = 1, SHAMAN = 1 },
}

local function itemInfo(link)
  return C_Item.GetItemInfo(link)
end

local function itemLevel(link)
  local f = C_Item.GetDetailedItemLevelInfo
  if not f then return nil end
  local ok, lvl = pcall(f, link)
  return ok and Plain(lvl) or nil
end

local function itemID(link)
  return type(link) == "string" and tonumber(link:match("item:(%d+)")) or nil
end

-- nil when you can wear it, else the reason
local function cannotWear(link)
  local name, _, _, _, minLevel, _, subType, _, _, _, _, classID, subclassID = itemInfo(link)
  if not name then return nil end
  local level = Plain(UnitLevel("player")) or 1
  if classID == 4 and ARMOR_OK[subclassID] then
    local need = ARMOR_OK[subclassID][classFile()]
    local className = UnitClass("player")
    if not need then return (subType or "This armour") .. ": not for a " .. className end
    if level < need then return (subType or "This armour") .. ": from level " .. need .. " for a " .. className end
  end
  if minLevel and minLevel > level then return "Needs level " .. minLevel end
  return nil
end

local function canDualWield()
  if CanDualWield then
    local ok, v = pcall(CanDualWield)
    if ok and Plain(v) ~= nil then return Plain(v) and true or false end
  end
  local c = classFile()
  return c == "WARRIOR" or c == "ROGUE" or c == "HUNTER"
end

-- the slots an item can go to for you: a one-hander only goes to the off
-- hand if you can dual wield
function Gear:SlotsFor(equipLoc)
  local slots = equipLoc and SLOTS[equipLoc]
  if equipLoc == "INVTYPE_WEAPON" and slots and not canDualWield() then return { 16 } end
  return slots
end

-- what the tooltip says that stats don't: an effect we can't score ("Use:",
-- "Chance on hit:") and unique-equipped. Static per link: cached.
local traitCache = {}
local USE = ITEM_SPELL_TRIGGER_ONUSE or "Use:"
local PROC = ITEM_SPELL_TRIGGER_ONPROC or "Chance on hit:"
local UNIQUE = ITEM_UNIQUE or "Unique"
local UNIQUE_EQ = ITEM_UNIQUE_EQUIPPABLE or "Unique-Equipped"

local function starts(s, prefix)
  return type(prefix) == "string" and prefix ~= "" and s:sub(1, #prefix) == prefix
end

local function traits(link)
  local hit = traitCache[link]
  if hit then return hit end
  local t, lines = {}, nil
  local api = C_TooltipInfo and C_TooltipInfo.GetHyperlink
  if api then
    local ok, data = pcall(api, link)
    if ok and type(data) == "table" and type(data.lines) == "table" then lines = data.lines end
  end
  if lines and #lines > 0 then
    for _, ln in ipairs(lines) do
      local s = ln.leftText
      if type(s) == "string" and not IsSecret(s) then
        s = s:gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", "")
        if starts(s, USE) then t.effect = t.effect or "use"
        elseif starts(s, PROC) then t.effect = t.effect or "proc" end
        if s == UNIQUE or starts(s, UNIQUE_EQ) then t.unique = true end
      end
    end
    traitCache[link] = t
  else
    -- no tooltip data: the item's "Use:" spell, if the game gives it
    local f = C_Item.GetItemSpell
    if f then
      local ok, spell = pcall(f, link)
      if ok and Plain(spell) then t.effect = "use" end
    end
  end
  return t
end

--------------------------------------------------------------------------
-- Stats and score
--------------------------------------------------------------------------

local function stats(link)
  local f = C_Item.GetItemStats
  local out = {}
  if not f or not link then return out end
  local ok, t = pcall(f, link)
  if not ok or type(t) ~= "table" then return out end
  for k, v in pairs(t) do
    v = Plain(v)
    if type(v) == "number" and v ~= 0 then out[k] = v end
  end
  return out
end

local function sum(a, b)
  local out = {}
  for k, v in pairs(a or {}) do out[k] = v end
  for k, v in pairs(b or {}) do out[k] = (out[k] or 0) + v end
  return out
end

local function score(st, w)
  local s = 0
  for k, v in pairs(st) do
    local short = KEYS[k]
    s = s + v * ((short and w[short]) or 0)
  end
  return s
end

-- the stats of several items added up, by our short names (KEYS' right side)
function Gear:Totals(links)
  local out = {}
  for _, link in ipairs(links) do
    for k, v in pairs(stats(link)) do
      local short = KEYS[k]
      if short then out[short] = (out[short] or 0) + v end
    end
  end
  return out
end

-- the stat's name as the game writes it ("Stamina", "Armor"...)
function Gear.StatName(key)
  if key == "ITEM_MOD_DAMAGE_PER_SECOND_SHORT" then return "DPS" end -- short, every language
  local name = _G[key]
  if type(name) ~= "string" or name == "" then
    name = key:gsub("^ITEM_MOD_", ""):gsub("_SHORT$", ""):gsub("_", " "):lower()
  end
  return (name:gsub("%%s", ""):gsub("^%s+", ""):gsub("%s+$", ""))
end

--------------------------------------------------------------------------
-- Evaluate
--------------------------------------------------------------------------

local cache, floorCache = {}, nil

local function invalidate() cache = {}; floorCache = nil end
ns:RegisterEvent("PLAYER_EQUIPMENT_CHANGED", Gear, invalidate)
ns:RegisterEvent("PLAYER_LEVEL_UP", Gear, invalidate)
pcall(ns.RegisterEvent, ns, "CHARACTER_POINTS_CHANGED", Gear, invalidate)
pcall(ns.RegisterEvent, ns, "PLAYER_TALENT_UPDATE", Gear, invalidate)
ns:RegisterCallback("ROLE_CHANGED", Gear, invalidate)
function Gear:Invalidate() invalidate() end

-- the yardstick for percentages: half your average armour slot. Against a
-- near-empty item (a 2 Stamina ring) a plain percentage runs to +400%; with
-- the floor, +30% means a third of a typical slot, wherever it lands.
local ARMOR_SLOTS = { 1, 2, 3, 5, 6, 7, 8, 9, 10, 11, 12, 13, 14, 15 }
local function scoreFloor(w)
  if floorCache then return floorCache end
  local total, n = 0, 0
  for _, s in ipairs(ARMOR_SLOTS) do
    local l = GetInventoryItemLink("player", s)
    if l then
      local sc = score(stats(l), w)
      if sc > 0 then total, n = total + sc, n + 1 end
    end
  end
  floorCache = n > 0 and (total / n * 0.5) or 0
  return floorCache
end

local function pct(new, old, floor)
  local base = math.max(old, floor or 0)
  if base <= 0.01 then return new > 0 and 100 or 0 end
  return (new - old) / base * 100
end

-- the stat rows: only stats that change, weighted ones first
local function statRows(old, new, w)
  local rows = {}
  local keys = {}
  for k in pairs(new) do keys[k] = true end
  for k in pairs(old) do keys[k] = true end
  for k in pairs(keys) do
    local a, b = old[k] or 0, new[k] or 0
    if math.abs(b - a) > 0.001 then
      local short = KEYS[k]
      local weight = (short and w[short]) or 0
      table.insert(rows, { key = k, name = Gear.StatName(k), old = a, new = b, weight = weight, impact = (b - a) * weight })
    end
  end
  table.sort(rows, function(x, y)
    if (x.weight > 0) ~= (y.weight > 0) then return x.weight > 0 end
    return math.abs(x.impact) > math.abs(y.impact) or
      (math.abs(x.impact) == math.abs(y.impact) and math.abs(x.new - x.old) > math.abs(y.new - y.old))
  end)
  return rows
end

local function describeWorn(o, worn)
  local first = worn[1] and worn[1].link
  if not first then return end
  local vname, _, vq = itemInfo(first)
  o.vs = { link = first, name = vname, quality = vq, ilvl = itemLevel(first) }
  o.worn = {}
  for i, p in ipairs(worn) do
    local n, _, q, _, _, _, _, _, loc = itemInfo(p.link)
    o.worn[i] = { name = n, quality = q }
    o.twoHander = o.twoHander or loc == "INVTYPE_2HWEAPON"
  end
  if worn[2] then
    local n2 = itemInfo(worn[2].link)
    o.vs.name = (vname or "?") .. " + " .. (n2 or "?")
  end
  o.link, o.name, o.quality, o.ilvl = first, o.vs.name, vq, o.vs.ilvl
end

-- one way to wear it in `slot`: against `worn` ({ { slot, link }, ... },
-- what leaves; empty for an empty slot), each weighed in its own slot
function Gear:Compare(link, new, slot, worn, w, floor)
  local o = { slot = slot, rows = {} }
  local ws = self:SlotWeights(w, slot, link)
  o.newScore = score(new, ws)
  if #worn == 0 then
    o.verdict, o.newSlot, o.delta = "up", true, o.newScore
    o.reason = self:Reason(o)
    return o
  end
  local old, oldScore = {}, 0
  for _, p in ipairs(worn) do
    local st = stats(p.link)
    old = sum(old, st)
    oldScore = oldScore + score(st, self:SlotWeights(w, p.slot, p.link))
  end
  o.oldScore, o.delta = oldScore, o.newScore - oldScore
  o.pct = pct(o.newScore, oldScore, floor)
  o.verdict = (o.pct >= 3 and "up") or (o.pct <= -3 and "down") or "side"
  o.rows = statRows(old, new, ws)

  -- effects we can't score: never call it a clear win or loss on stats alone
  local fxNew = traits(link).effect
  local fxOld
  for _, p in ipairs(worn) do fxOld = fxOld or traits(p.link).effect end
  o.fxNew, o.fxOld = fxNew, fxOld
  if fxNew and not fxOld and o.verdict == "down" then o.verdict, o.forced = "side", "new"
  elseif fxOld and not fxNew and o.verdict == "up" then o.verdict, o.forced = "side", "old"
  elseif fxNew and fxOld and o.verdict ~= "side" then o.verdict, o.forced = "side", "both" end

  describeWorn(o, worn)
  o.reason = self:Reason(o)
  return o
end

function Gear:Evaluate(link)
  if not link or IsSecret(link) then return nil end
  if cache[link] ~= nil then return cache[link] or nil end
  local name, _, quality, _, _, _, _, _, equipLoc, _, sellPrice = itemInfo(link)
  if not name then return nil end -- not loaded yet: ask again later (not cached)
  local slots = self:SlotsFor(equipLoc)
  if not slots then cache[link] = false; return nil end

  local why = cannotWear(link)
  if why then
    local r = { rows = {}, verdict = "no" }
    r.reason = why .. ((sellPrice or 0) > 0 and (" · sells for " .. ns.Kit:Money(sellPrice, 11)) or "")
    cache[link] = r
    return r
  end

  local w = self:Weights()
  local floor = scoreFloor(w)
  local new = stats(link)
  local mh = GetInventoryItemLink("player", 16)
  local oh = GetInventoryItemLink("player", 17)
  local mhLoc = mh and select(9, itemInfo(mh))
  local note

  -- the ways to wear it: one per slot (a two-hander replaces both hands)
  local opts = {}
  if equipLoc == "INVTYPE_2HWEAPON" then
    if mh == link then cache[link] = false; return nil end -- you wear it
    local worn = {}
    if mh then table.insert(worn, { slot = 16, link = mh }) end
    if oh then table.insert(worn, { slot = 17, link = oh }) end
    table.insert(opts, self:Compare(link, new, 16, worn, w, floor))
  else
    local unique = traits(link).unique
    local id = itemID(link)
    local seen = {}
    for _, slot in ipairs(slots) do
      local l = GetInventoryItemLink("player", slot)
      if l == link then cache[link] = false; return nil end -- you wear it
      -- a one-hander or off hand while holding a two-hander: against the
      -- two-hander (one comparison, not two)
      local ws = slot
      if (slot == 16 or slot == 17) and mhLoc == "INVTYPE_2HWEAPON" then
        l, ws = mh, 16
      end
      if not (l and seen[l]) then
        if l then seen[l] = true end
        table.insert(opts, self:Compare(link, new, slot, l and { { slot = ws, link = l } } or {}, w, floor))
      end
    end
    -- unique-equipped: if you wear another copy, it can only replace that one
    if unique and id and #opts > 1 then
      for _, o in ipairs(opts) do
        if o.link and itemID(o.link) == id then
          opts = { o }
          note = "Unique: replaces the one you wear"
          break
        end
      end
    end
  end

  -- the best way: an empty slot, else the biggest gain
  table.sort(opts, function(a, b)
    if (a.newSlot or false) ~= (b.newSlot or false) then return a.newSlot or false end
    return (a.delta or 0) > (b.delta or 0)
  end)
  local best = opts[1]
  local r = {}
  for k, v in pairs(best) do r[k] = v end
  r.note = note
  r.bySlot = {}
  for i, o in ipairs(opts) do
    o.best = (i == 1)
    r.bySlot[o.slot] = o
  end
  if #opts > 1 then r.options = opts end
  cache[link] = r
  return r
end

-- the verdict for one slot (rings, trinkets, one-handers have two)
function Gear:EvaluateSlot(link, slot)
  local r = self:Evaluate(link)
  return r and r.bySlot and r.bySlot[slot] or r
end

-- one sentence from the stats that move the score most
function Gear:Reason(r)
  if r.newSlot then return "Your slot is empty" end
  local gains, losses = {}, {}
  for _, row in ipairs(r.rows) do
    if row.impact > 0.01 then table.insert(gains, row) elseif row.impact < -0.01 then table.insert(losses, row) end
  end
  table.sort(gains, function(a, b) return a.impact > b.impact end)
  table.sort(losses, function(a, b) return a.impact < b.impact end)
  local className = UnitClass("player")
  local function names(list, n)
    local out = {}
    for i = 1, math.min(n, #list) do out[i] = list[i].name end
    return table.concat(out, " and ")
  end
  -- an effect decides it, not the stats
  local fxWord = { use = "a Use effect", proc = "a chance-on-hit effect" }
  if r.forced == "new" then return "Fewer stats, but it has " .. fxWord[r.fxNew] .. ": judge it yourself" end
  if r.forced == "old" then
    return (#gains > 0 and ("More " .. names(gains, 1)) or "Better stats") .. ", but you'd lose " .. fxWord[r.fxOld]
  end
  if r.forced == "both" then return "Both have effects Shards can't score: judge them yourself" end
  if #gains == 0 and #losses == 0 then
    if r.fxNew or r.fxOld then return "Same stats: it comes down to the effects" end
    return "Nothing that matters to a " .. className .. " changes"
  end
  if #gains > 0 and #losses == 0 then return "More " .. names(gains, 2) .. " for a " .. className end
  if #gains == 0 and #losses > 0 then return "Less " .. names(losses, 2) end
  if r.verdict == "side" then return "Trades " .. names(losses, 1) .. " for " .. names(gains, 1) .. ": about even" end
  if r.verdict == "up" then return "More " .. names(gains, 2) .. ", a little less " .. names(losses, 1) end
  return "Loses " .. names(losses, 2) .. " for " .. names(gains, 1)
end

-- the result in a word, and its colour. In a list that is all there is room for (Badge)
local WORD = { up = { "Better", "success" }, side = { "About the same", "textSecondary" }, down = { "Worse", "danger" },
  no = { "Not for you", "textMuted" } }
function Gear:Word(o)
  local w = WORD[o.verdict] or WORD.side
  return w[1], w[2]
end

-- where the item would go: "Instead of ring 1", "In your off hand", "Instead of both hands"
local PLACE = { [11] = "ring 1", [12] = "ring 2", [13] = "trinket 1", [14] = "trinket 2" }
local EMPTY = { [11] = "ring slot", [12] = "ring slot", [13] = "trinket slot", [14] = "trinket slot",
  [16] = "main hand", [17] = "off hand" }
function Gear:PlaceText(o)
  if o.newSlot then return "In your empty " .. (EMPTY[o.slot] or "slot") end
  if o.worn and #o.worn > 1 then return "Instead of both hands" end
  if o.twoHander then return "Instead of your two-hander" end
  if o.slot == 16 then return "In your main hand, instead of" end
  if o.slot == 17 then return "In your off hand, instead of" end
  return "Instead of" .. (PLACE[o.slot] and " " .. PLACE[o.slot] or "")
end

-- only what changes: "+6 Stamina   –4 Agility", gains green, losses red, the stats that
-- count for your role first. A stat never breaks over two lines (no-break spaces).
local NBSP = "\194\160"
local function change(row)
  local d = row.new - row.old
  local n = math.abs(d)
  n = n % 1 > 0.001 and string.format("%.1f", n) or tostring(math.floor(n + 0.5))
  return (d > 0 and "+" or "–") .. n .. NBSP .. row.name, d > 0
end

function Gear:DiffText(o)
  local out = {}
  for _, row in ipairs(o.rows or {}) do
    local s, gain = change(row)
    out[#out + 1] = ns.Theme:Escape(gain and "success" or "danger") .. s:gsub(" ", NBSP) .. "|r"
  end
  return table.concat(out, "   ")
end

-- the same as two lists, one stat per line and no colours: what you gain, what you lose
function Gear:DiffLists(o)
  local gains, losses = {}, {}
  for _, row in ipairs(o.rows or {}) do
    local s, gain = change(row)
    table.insert(gain and gains or losses, s)
  end
  return table.concat(gains, "\n"), table.concat(losses, "\n")
end

-- Debug (/shards gear <item>): what the game gives for the item and for what
-- you wear in its slot(s), and the scores. Printed and saved to
-- ShardsDB.global.gearProbe (WTF/.../SavedVariables/Shards.lua).
function Gear:Explain(link)
  local out = {}
  local function line(s) table.insert(out, s); ns:Print(s) end
  if not link then line("Gear: no item"); return end
  invalidate()
  traitCache = {}
  local base = self:Weights()
  local function describe(tag, l, slot)
    local w = self:SlotWeights(base, slot, l)
    local name, _, quality, ilvl, minLevel, itemType, subType, _, equipLoc, _, _, classID, subclassID = itemInfo(l)
    line(("%s: %s | q%s ilvl %s (detailed %s) req %s | %s/%s class %s.%s | %s"):format(tag, tostring(name),
      tostring(quality), tostring(ilvl), tostring(itemLevel(l)), tostring(minLevel), tostring(itemType),
      tostring(subType), tostring(classID), tostring(subclassID), tostring(equipLoc)))
    line("  link: " .. tostring(l):gsub("|", "||"))
    local f = C_Item.GetItemStats
    local ok, raw = pcall(f, l)
    if not ok then line("  GetItemStats error: " .. tostring(raw))
    elseif type(raw) ~= "table" then line("  GetItemStats: " .. tostring(raw))
    else
      local n = 0
      for k, v in pairs(raw) do
        n = n + 1
        local short = KEYS[k]
        line(("  %s = %s%s"):format(k, IsSecret(v) and "<secret>" or tostring(v),
          short and (" -> " .. short .. " x" .. tostring(w[short] or 0)) or " (not scored)"))
      end
      if n == 0 then line("  GetItemStats: empty") end
    end
    local t = traits(l)
    line(("  score %.2f in slot %s%s%s"):format(score(stats(l), w), tostring(slot),
      t.effect and (" | effect " .. t.effect) or "", t.unique and " | unique" or ""))
  end
  line("Gear: role " .. self:RoleLabel() .. (canDualWield() and " · dual wield" or ""))
  line(("Gear: %% floor %.2f (half your average armour slot)"):format(scoreFloor(base)))
  local equipLoc = select(9, itemInfo(link))
  local slots = self:SlotsFor(equipLoc) or {}
  describe("Item", link, slots[1] or 0)
  for _, slot in ipairs(slots) do
    local worn = GetInventoryItemLink("player", slot)
    if worn then describe("Worn " .. slot, worn, slot) else line("Worn " .. slot .. ": empty") end
  end
  local r = self:Evaluate(link)
  if r then
    for _, o in ipairs(r.options or { r }) do
      line(("Slot %s: %s %s | %s"):format(tostring(o.slot), tostring(o.verdict),
        o.pct and ("%.1f%%"):format(o.pct) or (o.newSlot and "new slot" or ""), tostring(o.reason)))
    end
    line(("Verdict: %s %s | %s"):format(tostring(r.verdict), r.pct and ("%.1f%%"):format(r.pct) or "",
      tostring(r.reason)))
  else
    line("Verdict: none (not gear, not loaded, or you wear it)")
  end
  ns.db.global.gearProbe = out
end

-- the roll it suggests: Need for an upgrade, Greed otherwise
function Gear:SuggestRoll(link)
  local r = self:Evaluate(link)
  if not r then return nil end
  if r.verdict == "up" then return "need" end
  return "greed"
end

-- the word for lists (loot feed, roll cards, quest rewards), with its icon
local ICON = { up = "arrow", side = "equal", no = "close" }
local COLOR = { up = "success", side = "warning", down = "danger", no = "textMuted" }
function Gear:Badge(r)
  if not r then return "" end
  local word, key = self:Word(r)
  if r.verdict == "side" then word = "Same" end
  local icon = ICON[r.verdict]
  return (icon and ns.Kit:InlineIcon(icon, 10, key) .. " " or "") .. ns.Theme:Escape(key) .. word .. "|r"
end

-- the verdict's colour key (for marks and outlines)
function Gear.Color(verdict)
  return COLOR[verdict] or COLOR.side
end
