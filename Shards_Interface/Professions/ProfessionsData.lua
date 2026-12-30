local ns = Shards -- the core's namespace (this file is part of a load-on-demand pack)

-- Professions data: what the profession window, the merchant strip and the
-- Auction House panel read. On this client professions use the modern
-- C_TradeSkillUI (Blizzard_Professions, ProfessionsFrame); there is no
-- TradeSkillFrame / CraftFrame.
--
-- The game tells us about one profession at a time (the one open), so each
-- time one opens its recipes are saved per character:
--   ShardsDB.global.professions[realm][name] = {
--     profs = { [skillLine] = { name, icon, rank, max, seen,
--       recipes = { { id, name, icon, cat, diff, trivial, ups, out, uses = { {itemID, n} } } },
--       cooldowns = { [recipeID] = readyAt (time()) } } },
--     queue = { { id = recipeID, line = skillLine, n = count } },
--   }
-- The overview, the queue's shopping list and the Auction House panel work
-- from that, with or without a profession open.

local Plain = ns.Compat.Plain

local D = {}
ns.ProfData = D

-- Enum.TradeskillRelativeDifficulty: Optimal 0, Medium 1, Easy 2, Trivial 3
D.DIFF = {
  [0] = { label = "Orange", tip = "every craft raises your skill", rgb = { 1, 0.5, 0.25 } },
  [1] = { label = "Yellow", tip = "usually raises your skill", rgb = { 0.95, 0.83, 0.23 } },
  [2] = { label = "Green", tip = "rarely raises your skill", rgb = { 0.25, 0.75, 0.25 } },
  [3] = { label = "Gray", tip = "no longer raises your skill", rgb = { 0.54, 0.54, 0.54 } },
}
D.TIERS = { [75] = "Apprentice", [150] = "Journeyman", [225] = "Expert", [300] = "Artisan" }

local function call(fn, ...)
  if type(fn) ~= "function" then return end
  local ok, a, b, c, d = pcall(fn, ...)
  if ok then return a, b, c, d end
end
D.call = call

local TS = function() return C_TradeSkillUI end

--------------------------------------------------------------------------
-- What was worked out already, kept until the game says it changed (D:Watch)
--------------------------------------------------------------------------

local counts = { [true] = {}, [false] = {} } -- [profession open][recipe] = how many you can make
local shopping  -- D:Shopping
local listed    -- D:List
local recipeIndex -- [recipe] = { recipe, line } of every saved profession
local fixed = {} -- [recipe] = its record: name, reagents and result never change
local waiting = {} -- [item] = true: its name was asked for and isn't here yet; false: it failed

local function bagsChanged()
  wipe(counts[true]); wipe(counts[false])
  shopping = nil
end

-- fn(what): "bags" (what you can make changed), "item" (an item someone waited for is here)
local watchers
function D:Watch(fn)
  if watchers then table.insert(watchers, fn) return end
  watchers = { fn }
  local ev = CreateFrame("Frame")
  for _, e in ipairs({ "BAG_UPDATE_DELAYED", "GET_ITEM_INFO_RECEIVED", "SKILL_LINES_CHANGED", "SPELLS_CHANGED" }) do
    ev:RegisterEvent(e)
  end
  ev:SetScript("OnEvent", function(_, e, itemID, success)
    if e == "SKILL_LINES_CHANGED" or e == "SPELLS_CHANGED" then listed = nil return end
    if e == "BAG_UPDATE_DELAYED" then
      bagsChanged()
    else
      if not waiting[itemID] then return end
      waiting[itemID] = not success and false or nil -- (one that fails isn't asked for again)
      if not success then return end
    end
    for _, w in ipairs(watchers) do ns:SafeCall("Professions:watch", w, e == "BAG_UPDATE_DELAYED" and "bags" or "item") end
  end)
end

--------------------------------------------------------------------------
-- Saved data
--------------------------------------------------------------------------

function D:Store(realm, name)
  local g = ns.db and ns.db.global
  if not g then return nil end
  g.professions = g.professions or {}
  if not realm then realm, name = GetRealmName(), UnitName("player") end
  g.professions[realm] = g.professions[realm] or {}
  local c = g.professions[realm][name]
  if not c then
    c = { profs = {}, queue = {} }
    g.professions[realm][name] = c
  end
  c.profs = c.profs or {}
  c.queue = c.queue or {}
  return c
end

-- other characters on this realm that saved a profession
function D:Alts()
  local g = ns.db and ns.db.global
  local realm, me = GetRealmName(), UnitName("player")
  local out = {}
  for name, c in pairs(g and g.professions and g.professions[realm] or {}) do
    if name ~= me and c.profs and next(c.profs) then
      local list = {}
      for _, p in pairs(c.profs) do table.insert(list, p) end
      table.sort(list, function(a, b) return (a.rank or 0) > (b.rank or 0) end)
      table.insert(out, { name = name, profs = list })
    end
  end
  table.sort(out, function(a, b) return a.name < b.name end)
  return out
end

--------------------------------------------------------------------------
-- Items
--------------------------------------------------------------------------

function D:ItemName(itemID)
  local name = call(C_Item.GetItemNameByID, itemID)
  if not name and waiting[itemID] == nil then
    waiting[itemID] = true
    C_Item.GetItemInfo(itemID) -- asks the game for it: GET_ITEM_INFO_RECEIVED
  end
  return name
end

function D:ItemIcon(itemID)
  return (call(C_Item.GetItemIconByID, itemID))
end

function D:ItemQuality(itemID)
  return (call(C_Item.GetItemQualityByID, itemID))
end

-- nil until the game has loaded the item
function D:ItemLink(itemID)
  local _, link = call(C_Item.GetItemInfo, itemID)
  if not link and waiting[itemID] == nil then waiting[itemID] = true end
  return link
end

local getCount = C_Item.GetItemCount
-- in your bags (what crafting uses)
function D:Bags(itemID)
  return Plain(call(getCount, itemID, false)) or 0
end
-- bags + bank
function D:Owned(itemID)
  return Plain(call(getCount, itemID, true)) or 0
end
-- on other characters (Bags module's saved inventory), as "Name 12"
function D:OnAlts(itemID)
  local Inventory = ns.Inventory
  if not (Inventory and Inventory.Owned) then return nil end
  local list = call(Inventory.Owned, itemID)
  for _, e in ipairs(list or {}) do
    if not e.isMe and (e.total or 0) > 0 then return e.name .. " " .. e.total end
  end
end

--------------------------------------------------------------------------
-- Professions you have (GetProfessions: primaries, then secondaries)
--------------------------------------------------------------------------

-- what a profession lets you cast (Fishing, Basic Campfire, Find Minerals...): its
-- stretch of the spellbook, passives left out
function D:Spells(offset, n)
  local out = {}
  local bank = Enum.SpellBookSpellBank.Player
  for slot = offset + 1, offset + n do
    local info = call(C_SpellBook.GetSpellBookItemInfo, slot, bank)
    if info and info.spellID and not info.isPassive then
      out[#out + 1] = { slot = slot, bank = bank, spellID = info.spellID, name = info.name, icon = info.iconID }
    end
  end
  return out
end

-- onto the cursor, for your bars
function D:PickupSpell(s)
  if InCombatLockdown() then return end
  call(C_SpellBook.PickupSpellBookItem, s.slot, s.bank)
  if not GetCursorInfo() then call(C_Spell.PickupSpell, s.spellID) end
end

function D:List()
  if listed then return listed end
  local out = {}
  if type(GetProfessions) ~= "function" then return out end
  -- every return (call() keeps only four): prim1, prim2, then secondaries
  local idx = { pcall(GetProfessions) }
  local okList = table.remove(idx, 1)
  for slot = 1, 7 do
    local i = okList and idx[slot]
    if i then
      local ok, name, icon, rank, max, numSpells, offset, skillLine = pcall(GetProfessionInfo, i)
      if ok and name and skillLine then
        local window = false
        local info = C_SpellBook and C_SpellBook.GetSpellBookItemInfo and Enum and Enum.SpellBookSpellBank
          and call(C_SpellBook.GetSpellBookItemInfo, (offset or 0) + 1, Enum.SpellBookSpellBank.Player)
        if info and info.spellID and TS() then
          window = call(TS().CanTradeSkillShowCraftingUI, info.spellID) and true or false
        end
        table.insert(out, { line = skillLine, name = name, icon = icon, rank = Plain(rank) or 0, max = Plain(max) or 0,
          primary = slot <= 2, window = window, spellID = info and info.spellID,
          spells = self:Spells(offset or 0, numSpells or 0) })
      end
    end
  end
  if watchers then listed = out end
  return out
end

-- the profession open right now: { line, name, rank, max } or nil
function D:Current()
  local ts = TS()
  if not ts or not call(ts.IsTradeSkillReady) then return nil end
  if call(ts.IsTradeSkillLinked) or call(ts.IsNPCCrafting) or call(ts.IsTradeSkillGuild) then return nil end
  local info = call(ts.GetChildProfessionInfo)
  if not info or (info.professionID or 0) == 0 then info = call(ts.GetBaseProfessionInfo) end
  if not info or (info.professionID or 0) == 0 then return nil end
  local line = info.parentProfessionID or info.professionID
  return { line = line, name = info.parentProfessionName or info.professionName,
    rank = Plain(info.skillLevel) or 0, max = Plain(info.maxSkillLevel) or 0, mod = Plain(info.skillModifier) or 0 }
end

function D:Open(line)
  local ts = TS()
  if not ts then return false end
  return call(ts.OpenTradeSkill, line) and true or false
end

--------------------------------------------------------------------------
-- Recipes of the open profession (read live, saved for later)
--------------------------------------------------------------------------

local catNames = {}
local function categoryName(id)
  if not id then return "Other" end
  if catNames[id] then return catNames[id] end
  local info = call(TS().GetCategoryInfo, id)
  local name = info and info.name
  -- a sub-category reads better under its parent's name on a flat list
  if info and info.parentCategoryID and (not name or name == "") then
    local parent = call(TS().GetCategoryInfo, info.parentCategoryID)
    name = parent and parent.name
  end
  catNames[id] = (name and name ~= "") and name or "Other"
  return catNames[id]
end

local function reagentsOf(recipeID)
  local uses = {}
  local s = call(TS().GetRecipeSchematic, recipeID, false)
  for _, slot in ipairs(s and s.reagentSlotSchematics or {}) do
    -- the basic, required reagents (optional / finishing slots aside)
    local basic = slot.reagentType == nil or (Enum.CraftingReagentType and slot.reagentType == Enum.CraftingReagentType.Basic)
    local r = slot.reagents and slot.reagents[1]
    if basic and r and r.itemID and (slot.quantityRequired or 0) > 0 then
      table.insert(uses, { r.itemID, slot.quantityRequired })
    end
  end
  return uses, s
end

-- a recipe's record; made once, its changing parts are filled in by ReadOpen
local function recordOf(id, info)
  local r = fixed[id]
  if r then return r end
  local uses, s = reagentsOf(id)
  local out = s and s.outputItemID
  if not out then
    local o = call(TS().GetRecipeOutputItemData, id)
    out = o and o.itemID
  end
  r = { id = id, name = info.name, icon = info.icon, cat = categoryName(info.categoryID),
    trivial = Plain(info.maxTrivialLevel), out = out, qmin = s and s.quantityMin, uses = uses,
    enchant = info.isEnchantingRecipe or nil }
  if s and #uses > 0 and (info.name or "") ~= "" then fixed[id] = r end -- (else not loaded yet)
  return r
end

function D:ReadOpen()
  local cur = self:Current()
  if not cur then return nil end
  local ts = TS()
  local ids = call(ts.GetAllRecipeIDs) or call(ts.GetFilteredRecipeIDs) or {}
  local recipes = {}
  local now = time()
  local cooldowns = {}
  for _, id in ipairs(ids) do
    local info = call(ts.GetRecipeInfo, id)
    if info and info.learned and not info.isDummyRecipe and not info.isSalvageRecipe and not info.isGatheringRecipe then
      local r = recordOf(id, info)
      r.diff, r.ups = info.relativeDifficulty, Plain(info.numSkillUps)
      table.insert(recipes, r)
      local cd = Plain(call(ts.GetRecipeCooldown, id))
      if cd and cd > 0 then cooldowns[id] = now + cd end
    end
  end
  local me = self:Store()
  if me then
    local p = me.profs[cur.line] or {}
    me.profs[cur.line] = p
    p.name, p.rank, p.max, p.seen = cur.name, cur.rank, cur.max, now
    for _, entry in ipairs(self:List()) do
      if entry.line == cur.line then p.icon = entry.icon end
    end
    p.recipes, p.cooldowns = recipes, cooldowns
  end
  recipeIndex = nil
  bagsChanged()
  return cur, recipes
end

-- a saved recipe by id (any profession of yours)
function D:Recipe(id)
  if not recipeIndex then
    recipeIndex = {}
    local me = self:Store()
    for line, p in pairs(me and me.profs or {}) do
      for _, r in ipairs(p.recipes or {}) do recipeIndex[r.id] = { r, line } end
    end
  end
  local e = recipeIndex[id]
  if e then return e[1], e[2] end
end

-- how many you can make now: the game's count for the open profession,
-- else worked out from your bags
local function craftable(r, isOpen)
  if isOpen then
    local n = Plain(call(TS().GetCraftableCount, r.id))
    if n then return n end
  end
  if not r.uses or #r.uses == 0 then return 0 end
  local n = math.huge
  for _, u in ipairs(r.uses) do n = math.min(n, math.floor(D:Bags(u[1]) / u[2])) end
  return n == math.huge and 0 or n
end

function D:Craftable(r, isOpen)
  local known = counts[isOpen and true or false]
  local n = known[r.id]
  if not n then
    n = craftable(r, isOpen)
    if watchers then known[r.id] = n end
  end
  return n
end

-- seconds left on a recipe's cooldown (live when open, else saved)
function D:Cooldown(r, isOpen)
  if isOpen then
    local cd = Plain(call(TS().GetRecipeCooldown, r.id))
    if cd then return cd > 0 and cd or nil end
  end
  local me = self:Store()
  for _, p in pairs(me and me.profs or {}) do
    local at = p.cooldowns and p.cooldowns[r.id]
    if at and at > time() then return at - time() end
  end
end

function D:Description(id)
  return call(TS().GetRecipeDescription, id, {})
end

function D:Craft(id, n)
  return pcall(TS().CraftRecipe, id, n or 1)
end

--------------------------------------------------------------------------
-- Queue and shopping list
--------------------------------------------------------------------------

function D:Queue()
  local me = self:Store()
  return me and me.queue or {}
end

function D:QueueAdd(id, line, n)
  shopping = nil
  local q = self:Queue()
  for _, e in ipairs(q) do
    if e.id == id then e.n = e.n + (n or 1); return end
  end
  table.insert(q, { id = id, line = line, n = n or 1 })
end

function D:QueueRemove(id)
  shopping = nil
  local q = self:Queue()
  for i = #q, 1, -1 do if q[i].id == id then table.remove(q, i) end end
end

-- one cast of a queued recipe landed
function D:QueueDone(id, n)
  shopping = nil
  local q = self:Queue()
  for i = #q, 1, -1 do
    if q[i].id == id then
      q[i].n = q[i].n - (n or 1)
      if q[i].n <= 0 then table.remove(q, i) end
      return true
    end
  end
end

function D:QueueClear()
  shopping = nil
  wipe(self:Queue())
end

-- every reagent the queue needs: { itemID, need, have, missing, bank, alt }
-- (still missing first)
function D:Shopping()
  if shopping then return shopping end
  local need, order = {}, {}
  for _, e in ipairs(self:Queue()) do
    local r = self:Recipe(e.id)
    for _, u in ipairs(r and r.uses or {}) do
      if not need[u[1]] then table.insert(order, u[1]) end
      need[u[1]] = (need[u[1]] or 0) + u[2] * e.n
    end
  end
  local list = {}
  for _, id in ipairs(order) do
    local have = self:Bags(id)
    local owned = self:Owned(id)
    table.insert(list, { itemID = id, need = need[id], have = have, missing = math.max(0, need[id] - have),
      bank = owned - have, alt = self:OnAlts(id) })
  end
  table.sort(list, function(a, b)
    if (a.missing > 0) ~= (b.missing > 0) then return a.missing > 0 end
    return false
  end)
  if watchers then shopping = list end
  return list
end

function D:Missing()
  local n = 0
  for _, s in ipairs(self:Shopping()) do if s.missing > 0 then n = n + 1 end end
  return n
end

--------------------------------------------------------------------------
-- The merchant open now: which of the queue's reagents it sells
--------------------------------------------------------------------------

function D:MerchantOffers()
  if not (MerchantFrame and MerchantFrame:IsShown()) then return nil end
  local sells = {}
  local n = call(GetMerchantNumItems) or 0
  for i = 1, n do
    local id = call(GetMerchantItemID, i)
    if id then
      local info = call(C_MerchantFrame.GetItemInfo, i) or {}
      sells[id] = { index = i, price = Plain(info.price) or 0, stack = Plain(info.stackCount) or 1,
        avail = Plain(info.numAvailable) or -1 }
    end
  end
  local want, cost = {}, 0
  for _, s in ipairs(self:Shopping()) do
    local o = sells[s.itemID]
    if o and s.missing > 0 then
      local each = o.price / math.max(1, o.stack)
      table.insert(want, { itemID = s.itemID, n = s.missing, offer = o, cost = math.ceil(each * s.missing) })
      cost = cost + math.ceil(each * s.missing)
    end
  end
  return want, cost, sells
end

-- buy what the queue is missing from this merchant (a click: allowed)
function D:BuyMissing()
  local want = self:MerchantOffers()
  for _, w in ipairs(want or {}) do
    local o = w.offer
    -- the merchant sells in lots of o.stack: whole lots, in purchases as
    -- big as the game allows (GetMerchantItemMaxStack items each)
    local lot = math.max(1, o.stack)
    local total = math.ceil(w.n / lot) * lot
    local maxStack = Plain(call(GetMerchantItemMaxStack, o.index)) or lot
    local per = math.max(lot, maxStack - maxStack % lot)
    while total > 0 do
      local now = math.min(total, per)
      call(BuyMerchantItem, o.index, now)
      total = total - now
    end
  end
end

--------------------------------------------------------------------------
-- Money
--------------------------------------------------------------------------

function D:Money(copper) return ns.Kit:Money(copper, 11) end
