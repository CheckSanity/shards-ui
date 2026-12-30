local addonName, ns = ...

-- Inventory data for the bag and bank windows:
-- scanning containers, item details, categories, search, free space per bag
-- kind, "new" items, and every character's bags / bank / money saved in
-- ShardsDB.global.inventory[realm][name] for the offline views.
--
-- An item record:
--   { bag, slot, link, itemID, icon, count, locked, quality, name, ilvl,
--     classID, subclassID, typeName, subtypeName, equipLoc, bindType,
--     sellPrice, noValue, bound, quest, family, pending }
-- bag / slot are nil for saved (offline) items.

local Plain = ns.Compat.Plain

local Inventory = {}
ns.Inventory = Inventory

local C = C_Container or {}

--------------------------------------------------------------------------
-- Container ids
--------------------------------------------------------------------------

-- Ids come from the game's own table: bags 0-5, keyring, character bank tabs
-- and a shared account bank, both bought tab by tab.
local BI = Enum.BagIndex
local NUM_BAGS = NUM_TOTAL_EQUIPPED_BAG_SLOTS or NUM_BAG_SLOTS or 4
Inventory.KEYRING = BI.Keyring or KEYRING_CONTAINER or -2

Inventory.BAG_IDS = {}
for i = 0, NUM_BAGS do
  if i ~= Inventory.KEYRING then table.insert(Inventory.BAG_IDS, i) end
end

-- bankType: "character" (default) or "account"
function Inventory.BankType(kind)
  local BT = Enum and Enum.BankType or {}
  if kind == "account" then return BT.Account or 2 end
  return BT.Character or 0
end

function Inventory.BankIds(kind)
  local ids = {}
  local first = kind == "account" and BI.AccountBankTab_1 or BI.CharacterBankTab_1
  if not first then return ids end
  local ok, max = pcall(C_Bank.FetchMaxNumBankTabs, Inventory.BankType(kind))
  max = ok and Plain(max) or 0
  for i = 0, max - 1 do table.insert(ids, first + i) end
  return ids
end

Inventory.BANK_IDS = Inventory.BankIds("character")

-- true: a bank "tab" is a bought slot that a bag goes in, as in Classic; false: a tab of a fixed size
function Inventory.BankTakesBags()
  return C_Bank.ShouldUsePlayerBagsInBank() and true or false
end

-- can this client show the account (shared) bank right now?
function Inventory.CanViewAccountBank()
  local ok, can = pcall(C_Bank.CanViewBank, Inventory.BankType("account"))
  return ok and Plain(can) and true or false
end

--------------------------------------------------------------------------
-- API wrappers
--------------------------------------------------------------------------

function Inventory.NumSlots(bag)
  return Plain(C.GetContainerNumSlots(bag)) or 0
end

-- free slots and bag family (0 = normal bag; bits for quiver, soul bag...)
function Inventory.FreeSlots(bag)
  local free, family = C.GetContainerNumFreeSlots(bag)
  return Plain(free) or 0, Plain(family) or 0
end

local function slotInfo(bag, slot)
  local t = C.GetContainerItemInfo(bag, slot)
  if type(t) ~= "table" then return end
  return t.iconFileID, t.stackCount, t.isLocked, t.quality, t.hyperlink, t.itemID, t.isBound, t.hasNoValue
end

local function isBound(bag, slot)
  if not (C_Item and C_Item.IsBound and ItemLocation and ItemLocation.CreateFromBagAndSlot) then return nil end
  local ok, loc = pcall(ItemLocation.CreateFromBagAndSlot, ItemLocation, bag, slot)
  if not ok or not loc then return nil end
  local ok2, bound = pcall(C_Item.IsBound, loc)
  if ok2 then return Plain(bound) and true or false end
end

local function isQuest(bag, slot)
  if not C.GetContainerItemQuestInfo then return false end
  local ok, q = pcall(C.GetContainerItemQuestInfo, bag, slot)
  if not ok then return false end
  if type(q) == "table" then return (q.isQuestItem or q.questID) and true or false end
  return Plain(q) and true or false
end

-- Item details by link; nil until the client has them (GET_ITEM_INFO_RECEIVED).
local infoCache = {}
function Inventory.ClearCache() wipe(infoCache); if Inventory.ClearKinds then Inventory.ClearKinds() end end
function Inventory.ItemInfo(link)
  if type(link) ~= "string" then return nil end
  local cached = infoCache[link]
  if cached then return cached end
  local f = C_Item.GetItemInfo
  if not f then return nil end
  local name, _, quality, ilvl, _, typeName, subtypeName, maxStack, equipLoc, texture, sellPrice, classID, subclassID, bindType = f(link)
  if not name then return nil end
  local info = {
    name = name, quality = quality, ilvl = ilvl, typeName = typeName, subtypeName = subtypeName,
    equipLoc = equipLoc, texture = texture, sellPrice = sellPrice, classID = classID,
    subclassID = subclassID, bindType = bindType, maxStack = maxStack,
  }
  infoCache[link] = info
  return info
end

-- Fill the details of a record from its link.
local function fill(item)
  local info = Inventory.ItemInfo(item.link)
  if not info then
    item.pending = true
    return item
  end
  item.pending = nil
  item.name = info.name
  item.quality = item.quality or info.quality
  item.ilvl = info.ilvl
  item.typeName, item.subtypeName = info.typeName, info.subtypeName
  item.equipLoc = info.equipLoc
  item.classID, item.subclassID = info.classID, info.subclassID
  item.bindType = info.bindType
  item.maxStack = info.maxStack
  item.sellPrice = info.sellPrice
  item.icon = item.icon or info.texture
  return item
end
Inventory.Fill = fill

function Inventory.ReadSlot(bag, slot, family)
  local icon, count, locked, quality, link, itemID, bound, noValue = slotInfo(bag, slot)
  if not link and not icon then return nil end
  local item = {
    bag = bag, slot = slot, link = link, itemID = Plain(itemID), icon = icon,
    count = Plain(count) or 1, locked = Plain(locked) and true or false, quality = Plain(quality),
    noValue = Plain(noValue) and true or false, family = family or 0,
  }
  if bound == nil then item.bound = isBound(bag, slot) else item.bound = Plain(bound) and true or false end
  item.quest = isQuest(bag, slot)
  return fill(item)
end

--------------------------------------------------------------------------
-- Bag kinds (special bags only take certain items)
--------------------------------------------------------------------------

local FAMILY_NAMES = {
  [1] = "Quiver", [2] = "Ammo pouch", [4] = "Soul bag", [8] = "Leatherworking bag",
  [32] = "Herb bag", [64] = "Enchanting bag", [128] = "Engineering bag", [512] = "Gem bag",
  [1024] = "Mining bag",
}
local FAMILY_ORDER = { 1, 2, 4, 32, 64, 128, 8, 512, 1024 }

-- lowest set bit of a family mask, so "quiver + ammo" style masks still map
local function familyKey(family)
  if not family or family == 0 then return 0 end
  for _, bit in ipairs(FAMILY_ORDER) do
    if family % (bit * 2) >= bit then return bit end
  end
  return family
end
Inventory.FamilyKey = familyKey

function Inventory.FamilyName(family)
  local key = familyKey(family)
  if key == 0 then return "Bags" end
  return FAMILY_NAMES[key] or "Special bag"
end

--------------------------------------------------------------------------
-- Scanning
--------------------------------------------------------------------------

-- Scan a list of containers. Returns
--   items  = { record, ... }
--   space  = { [familyKey] = { free, total } }, familyKey 0 = normal bags
--   firstFree = { bag, slot } of the first free normal slot (drop target)
-- keyring: by id, or by its bag type (family bit 256), since container ids
-- differ between clients
function Inventory.IsKeyring(bag, family)
  return bag == Inventory.KEYRING or (family or 0) % 512 >= 256
end

-- opts.noKeyring: skip the keyring (the bank)
function Inventory.Scan(ids, opts)
  local items, space, firstFree = {}, {}, nil
  local skipKeyring = opts and opts.noKeyring
  for _, bag in ipairs(ids) do
    local total = Inventory.NumSlots(bag)
    local free, family = 0, 0
    if total > 0 then free, family = Inventory.FreeSlots(bag) end
    local keyring = total > 0 and Inventory.IsKeyring(bag, family)
    if total > 0 and not (keyring and skipKeyring) then
      local key = keyring and -2 or familyKey(family)
      local s = space[key] or { free = 0, total = 0 }
      s.free, s.total = s.free + free, s.total + total
      space[key] = s
      for slot = 1, total do
        local item = Inventory.ReadSlot(bag, slot, key)
        if item then
          table.insert(items, item)
        elseif key == 0 and not firstFree then
          firstFree = { bag = bag, slot = slot }
        end
      end
    end
  end
  return items, space, firstFree
end

--------------------------------------------------------------------------
-- "New" items: anything that arrived since login. They stay in their usual
-- section with a glow, until the mouse passes over them (then for good).
--------------------------------------------------------------------------

local seen, seeded = {}, false
local NewItems = C_NewItems and C_NewItems.IsNewItem and C_NewItems

-- by item, not slot: moving or splitting a stack is not "new"
local function newKey(item)
  return tostring(item.itemID or item.link)
end

function Inventory.IsSeeded() return seeded end

function Inventory.IsNew(item)
  if not (item.bag and seeded) or seen[newKey(item)] then return false end
  if NewItems then -- the game's own list, when this client has one
    local ok, isNew = pcall(NewItems.IsNewItem, item.bag, item.slot)
    return ok and Plain(isNew) and true or false
  end
  return true
end

-- hovered: no longer new
function Inventory.MarkSeen(item)
  if not (item and item.bag) then return end
  seen[newKey(item)] = true
  if NewItems and NewItems.RemoveNewItem then pcall(NewItems.RemoveNewItem, item.bag, item.slot) end
end

-- what the bags hold at login is not new. Container info can still be empty
-- then: the first scan that finds items seeds it; later calls do nothing.
function Inventory.SeedSeen(items)
  if seeded then return end
  for _, item in ipairs(items) do
    if item.bag then seen[newKey(item)] = true end
  end
  if #items > 0 then seeded = true end
  if NewItems and NewItems.ClearAll and seeded then pcall(NewItems.ClearAll) end
end

--------------------------------------------------------------------------
-- Categories, in display order. Each item lands in exactly one.
--------------------------------------------------------------------------

-- Detailed split (setting "split", on by default): consumables and trade
-- goods get their own sections; off folds them back into the parent.
Inventory.split = true

Inventory.CATEGORIES = {
  { key = "boe", label = "Gear · binds when equipped" },
  { key = "gear", label = "Your gear" },
  { key = "food", label = "Food & drink", parent = "consumable" },
  { key = "potion", label = "Potions & elixirs", parent = "consumable" },
  { key = "bandage", label = "Bandages", parent = "consumable" },
  { key = "enhance", label = "Stones & oils", parent = "consumable" },
  { key = "scroll", label = "Scrolls", parent = "consumable" },
  { key = "consumable", label = "Consumables" },
  { key = "rogue", label = "Poisons & rogue tools" }, -- only on a rogue, also with the split off
  { key = "herb", label = "Herbs", parent = "trade" },
  { key = "ore", label = "Ore, metal & stone", parent = "trade" },
  { key = "cloth", label = "Cloth", parent = "trade" },
  { key = "leather", label = "Leather", parent = "trade" },
  { key = "enchanting", label = "Enchanting", parent = "trade" },
  { key = "elemental", label = "Elemental", parent = "trade" },
  { key = "cooking", label = "Cooking", parent = "trade" },
  { key = "parts", label = "Engineering parts", parent = "trade" },
  { key = "reagent", label = "Reagents", parent = "trade" },
  { key = "trade", label = "Trade goods" },
  { key = "recipe", label = "Recipes" },
  { key = "quest", label = "Quest" },
  { key = "key", label = "Keys, tools & hearthstone" },
  { key = "container", label = "Spare bags" },
  { key = "ammo", label = "Ammo & shards" },
  { key = "other", label = "Other" },
  -- special bags (one section each, added at run time: "bag:<family>")
  { key = "junk", label = "Junk" },
}

local PARENT = {}
for _, c in ipairs(Inventory.CATEGORIES) do PARENT[c.key] = c.parent end

local SOUL_SHARD = 6265
-- profession tools and the hearthstone (by item id; same on every client)
local TOOLS = {
  [6948] = true, -- Hearthstone
  [2901] = true, [7005] = true, [5956] = true, [6219] = true, [10498] = true, -- pick, knife, hammer, spanner, micro-adjustor
  [6218] = true, [6339] = true, [11130] = true, [11145] = true, [16207] = true, -- enchanting rods
  [4471] = true, [4470] = true, -- Flint and Tinder, Simple Wood (campfire)
  [6256] = true, [6365] = true, [6366] = true, [6367] = true, [12225] = true, [19022] = true, [19970] = true, -- fishing poles
}

-- what a rogue's poisons and abilities need (by item id). The herbs behind them
-- (Fadeleaf, Swiftthistle) stay with the herbs.
local ROGUE = {
  [5140] = true, [5530] = true, [5060] = true, [7676] = true, -- Flash Powder, Blinding Powder, Thieves' Tools, Thistle Tea
  [2928] = true, [8924] = true, [2930] = true, [8923] = true, -- Dust of Decay / Deterioration, Essence of Pain / Agony
  [5173] = true, [3777] = true, -- Deathweed, Lethargy Root
  [3371] = true, [3372] = true, [8925] = true, -- Empty, Leaded, Crystal Vial
  [6947] = true, [6949] = true, [6950] = true, [8926] = true, [8927] = true, [8928] = true, -- Instant Poison
  [2892] = true, [2893] = true, [8984] = true, [8985] = true, [20844] = true, -- Deadly Poison
  [3775] = true, [3776] = true, -- Crippling Poison
  [5237] = true, [6951] = true, [9186] = true, -- Mind-numbing Poison
  [10918] = true, [10920] = true, [10921] = true, [10922] = true, -- Wound Poison
}
local isRogue = select(2, UnitClass("player")) == "ROGUE"

-- trade goods subclass -> section (Classic data uses the modern subclasses)
local TRADE = { [1] = "parts", [2] = "parts", [3] = "parts", [5] = "cloth", [6] = "leather", [7] = "ore",
  [8] = "cooking", [9] = "herb", [10] = "elemental", [12] = "enchanting" }
-- consumable subclass -> section (many Classic consumables are subclass 0:
-- then the item's spell and name decide, see consumableKind)
local CONSUMABLE = { [1] = "potion", [2] = "potion", [3] = "potion", [4] = "scroll", [5] = "food",
  [6] = "enhance", [7] = "bandage" }

local kindCache = {}
function Inventory.ClearKinds() wipe(kindCache) end
local function consumableKind(item)
  local cached = item.link and kindCache[item.link]
  if cached then return cached end
  local kind = Inventory.ConsumableKind(item)
  if item.link then kindCache[item.link] = kind end
  return kind
end

function Inventory.ConsumableKind(item)
  local kind = CONSUMABLE[item.subclassID or -1]
  if kind then return kind end
  local spell = Plain((C_Item.GetItemSpell(item.link)))
  if spell == "Food" or spell == "Drink" or spell == "Refreshment" then return "food" end
  local name = item.name or ""
  if name:find("Bandage") then return "bandage" end
  if name:find("Potion") or name:find("Elixir") or name:find("Flask") then return "potion" end
  if name:find("^Scroll of") then return "scroll" end
  if name:find("Sharpening Stone") or name:find("Weightstone") or name:find("Oil$") or name:find("Poison") then
    return "enhance"
  end
  return "consumable"
end

function Inventory.IsJunk(item)
  return item.quality == 0 and not item.noValue and (item.sellPrice or 1) > 0
end

function Inventory.IsGear(item)
  return (item.classID == 2 or item.classID == 4) and item.equipLoc and item.equipLoc ~= ""
    and item.equipLoc ~= "INVTYPE_NON_EQUIP" and item.equipLoc ~= "INVTYPE_NON_EQUIP_IGNORE"
end

function Inventory.IsBoE(item)
  return Inventory.IsGear(item) and item.bindType == 2 and item.bound == false
end

-- a reusable gadget: doesn't stack and has a Use effect (Cozy Sleeping Bag,
-- Night Watchman's Torch...): Miscellaneous, or a generic Consumable
local function isGadget(item)
  if item.maxStack ~= 1 then return false end
  local c, sc = item.classID, item.subclassID
  if not (c == 15 or (c == 0 and (sc == 0 or sc == 8))) then return false end
  return Plain((C_Item.GetItemSpell(item.link))) ~= nil
end

local function detailed(item)
  if isRogue and ROGUE[item.itemID] then return "rogue" end
  if item.itemID and TOOLS[item.itemID] then return "key" end
  if not Inventory.IsGear(item) and isGadget(item) then return "key" end
  if Inventory.IsGear(item) then
    return Inventory.IsBoE(item) and "boe" or "gear"
  end
  local c = item.classID
  if c == 0 then return consumableKind(item) end
  if c == 7 then return TRADE[item.subclassID or -1] or "trade" end
  if c == 5 then return "reagent" end
  if c == 9 then return "recipe" end
  if c == 13 then return "key" end
  if c == 1 or c == 11 then return "container" end
  if c == 6 or item.itemID == SOUL_SHARD then return "ammo" end
  return "other"
end

function Inventory.Category(item)
  if item.family and item.family ~= 0 then return "bag:" .. item.family end
  if item.pending then return "other" end
  if Inventory.IsJunk(item) then return "junk" end
  if item.quest or item.classID == 12 then return "quest" end
  local key = detailed(item)
  if not Inventory.split and PARENT[key] then key = PARENT[key] end
  return key
end

function Inventory.CategoryLabel(key)
  for _, c in ipairs(Inventory.CATEGORIES) do
    if c.key == key then return c.label end
  end
  local family = key:match("^bag:(%-?%d+)$")
  if family then
    if tonumber(family) == -2 then return "Keyring" end
    return Inventory.FamilyName(tonumber(family))
  end
  return key
end

-- best first: quality, item level, name, bigger stacks first
function Inventory.SortItems(list)
  table.sort(list, function(a, b)
    local qa, qb = a.quality or -1, b.quality or -1
    if qa ~= qb then return qa > qb end
    local ia, ib = a.ilvl or 0, b.ilvl or 0
    if ia ~= ib then return ia > ib end
    local na, nb = a.name or "~", b.name or "~"
    if na ~= nb then return na < nb end
    return (a.count or 1) > (b.count or 1)
  end)
end

--------------------------------------------------------------------------
-- Search: every word must match. Names, plus short words:
--   boe, soulbound / bound, quest, junk, gear,
--   poor / common / uncommon / rare / epic / legendary (+ for "or better"),
--   ilvl>40, ilvl<20, ilvl=33, type:herb (item type or subtype)
--------------------------------------------------------------------------

local QUALITY_WORDS = { poor = 0, junk = 0, common = 1, uncommon = 2, rare = 3, epic = 4, legendary = 5 }

local function matchWord(item, word)
  if word == "boe" then return Inventory.IsBoE(item) end
  if word == "soulbound" or word == "bound" then return item.bound == true end
  if word == "quest" then return item.quest or item.classID == 12 end
  if word == "junk" then return Inventory.IsJunk(item) end
  if word == "gear" then return Inventory.IsGear(item) end
  local q, plus = word:match("^(%a+)(%+?)$")
  if q and QUALITY_WORDS[q] and word ~= "junk" then
    local wanted = QUALITY_WORDS[q]
    if plus == "+" then return (item.quality or -1) >= wanted end
    return item.quality == wanted
  end
  local op, num = word:match("^ilvl([<>=])(%d+)$")
  if op then
    local ilvl, n = item.ilvl or 0, tonumber(num)
    if op == ">" then return ilvl > n elseif op == "<" then return ilvl < n end
    return ilvl == n
  end
  local t = word:match("^type:(.+)$")
  if t then
    return ((item.typeName or ""):lower():find(t, 1, true) or (item.subtypeName or ""):lower():find(t, 1, true)) and true or false
  end
  return item.name and item.name:lower():find(word, 1, true) and true or false
end

function Inventory.Matches(item, query)
  if not query or query == "" then return true end
  for word in query:lower():gmatch("%S+") do
    if not matchWord(item, word) then return false end
  end
  return true
end

--------------------------------------------------------------------------
-- Money
--------------------------------------------------------------------------

-- Blizzard's coin icons, inline
local GOLD = "|TInterface\\MoneyFrame\\UI-GoldIcon:12:12:1:0|t"
local SILVER = "|TInterface\\MoneyFrame\\UI-SilverIcon:12:12:1:0|t"
local COPPER = "|TInterface\\MoneyFrame\\UI-CopperIcon:12:12:1:0|t"

-- 1234567 -> "123 g 45 s 67 c"; short drops copper above 1 gold
function Inventory.FormatMoney(copper, short)
  copper = Plain(copper) or 0
  local g = math.floor(copper / 10000)
  local s = math.floor(copper / 100) % 100
  local c = copper % 100
  local parts = {}
  if g > 0 then
    local gs = tostring(g):reverse():gsub("(%d%d%d)", "%1,"):reverse():gsub("^,", "")
    table.insert(parts, gs .. GOLD)
  end
  if s > 0 or g > 0 then table.insert(parts, s .. SILVER) end
  if not short or g == 0 then table.insert(parts, c .. COPPER) end
  return table.concat(parts, " ")
end

--------------------------------------------------------------------------
-- Saved characters: ShardsDB.global.inventory[realm][name] =
--   { class, level, money, seen, bags = { {l, c, f, b}... }, bagSpace,
--     bank = {...}, bankSpace, bankSaved,
--     worn = { [itemID] = count }, mail = { [itemID] = count }, mailSaved,
--     auction = { [itemID] = count }, auctionSaved }
--------------------------------------------------------------------------

local function store()
  local g = ns.db and ns.db.global
  if not g then return nil end
  g.inventory = g.inventory or {}
  return g.inventory
end

function Inventory.PlayerKey()
  return GetRealmName(), UnitName("player")
end

function Inventory.Character(realm, name)
  local s = store()
  if not s then return nil end
  if not realm then realm, name = Inventory.PlayerKey() end
  s[realm] = s[realm] or {}
  return s[realm][name], s[realm]
end

local function pack(items)
  local out = {}
  for _, item in ipairs(items) do
    if item.link then
      table.insert(out, { l = item.link, c = item.count, f = item.family ~= 0 and item.family or nil, b = item.bound and 1 or nil })
    end
  end
  return out
end

-- money reads 0 while logging in and out: only PLAYER_MONEY (force) may store
-- a 0, so a real balance is never overwritten by that blank read
local function ensurePlayer(forceMoney)
  local s = store()
  if not s then return nil end
  local realm, name = Inventory.PlayerKey()
  s[realm] = s[realm] or {}
  local c = s[realm][name] or {}
  s[realm][name] = c
  local _, classFile = UnitClass("player")
  c.class, c.level, c.seen = classFile, Plain(UnitLevel("player")) or c.level, time()
  local money = Plain(GetMoney())
  if money and (forceMoney or money > 0 or not c.money) then c.money = money end
  return c
end

local function totalSlots(space)
  local total = 0
  for _, s in pairs(space or {}) do total = total + (s.total or 0) end
  return total
end

local function samePack(a, b)
  if not a or #a ~= #b then return false end
  for i, x in ipairs(a) do
    local y = b[i]
    if x.l ~= y.l or x.c ~= y.c or x.f ~= y.f or x.b ~= y.b then return false end
  end
  return true
end

-- your own part of the index (Inventory.Owned) is out of date; the other characters' stays
local function forgetMine()
  if Inventory.ownedIndex then Inventory.ownedIndex[UnitName("player")] = nil end
end

-- containers report no slots during logout (and early login): a character
-- always has a backpack, so an empty scan is never saved over real bags
function Inventory.SaveBags(items, space)
  if totalSlots(space) == 0 then return end
  local c = ensurePlayer()
  if not c then return end
  c.bagSpace = space
  local bags = pack(items)
  if samePack(c.bags, bags) then return end
  c.bags = bags
  forgetMine()
end

function Inventory.SaveBank(items, space)
  local c = ensurePlayer()
  if not c then return end
  c.bankSpace, c.bankSaved = space, time()
  local bank = pack(items)
  if samePack(c.bank, bank) then return end
  c.bank = bank
  forgetMine()
end

function Inventory.SaveMoney()
  ensurePlayer(true)
end

--------------------------------------------------------------------------
-- Worn, mail, auctions: item id -> count, saved when the game shows them
--------------------------------------------------------------------------

local function idOf(link)
  return type(link) == "string" and tonumber(link:match("item:(%d+)")) or nil
end

function Inventory.SaveWorn()
  local c = ensurePlayer()
  if not c then return end
  local worn = {}
  for slot = 1, 19 do
    local id = Plain(GetInventoryItemID("player", slot))
    if id then worn[id] = (worn[id] or 0) + 1 end
  end
  c.worn = worn
  forgetMine()
end

function Inventory.SaveMail()
  if not GetInboxNumItems then return end
  local c = ensurePlayer()
  if not c then return end
  local mail = {}
  for i = 1, (GetInboxNumItems() or 0) do
    for j = 1, (ATTACHMENTS_MAX_RECEIVE or 16) do
      local name, id, _, count = GetInboxItem(i, j)
      if name then
        if type(id) ~= "number" then id = idOf(GetInboxItemLink and GetInboxItemLink(i, j)) end
        if id then mail[id] = (mail[id] or 0) + (Plain(count) or 1) end
      end
    end
  end
  c.mail, c.mailSaved = mail, time()
  forgetMine()
end

function Inventory.SaveAuctions()
  local c = ensurePlayer()
  if not c then return end
  local auction = {}
  for i = 1, (C_AuctionHouse.GetNumOwnedAuctions() or 0) do
    local a = C_AuctionHouse.GetOwnedAuctionInfo(i)
    local id = a and a.itemKey and a.itemKey.itemID
    if id and a.status ~= 1 then auction[id] = (auction[id] or 0) + (a.quantity or 1) end -- 1: sold
  end
  c.auction, c.auctionSaved = auction, time()
  forgetMine()
end

ns:RegisterEvent("PLAYER_EQUIPMENT_CHANGED", Inventory, function() Inventory.SaveWorn() end)
ns:RegisterEvent("PLAYER_ENTERING_WORLD", Inventory, function() Inventory.SaveWorn() end)
ns:RegisterEvent("MAIL_INBOX_UPDATE", Inventory, function() Inventory.SaveMail() end)
ns:RegisterEvent("OWNED_AUCTIONS_UPDATED", Inventory, function() Inventory.SaveAuctions() end)

--------------------------------------------------------------------------
-- Who has an item, and where: Inventory.Owned(itemID) ->
--   { { name, class, isMe, total, bags, bank, worn, mail, auction }, ... }
-- From an index of each saved character on this realm; a save drops only yours
--------------------------------------------------------------------------

local function indexOf(name, c, isMe)
  local idx = {}
  local function add(id, where, n)
    if not id then return end
    local e = idx[id]
    if not e then
      e = { name = name, class = c.class, isMe = isMe, total = 0 }
      idx[id] = e
    end
    e[where] = (e[where] or 0) + n
    e.total = e.total + n
  end
  for _, it in ipairs(c.bags or {}) do add(idOf(it.l), "bags", it.c or 1) end
  for _, it in ipairs(c.bank or {}) do add(idOf(it.l), "bank", it.c or 1) end
  for id, n in pairs(c.worn or {}) do add(id, "worn", n) end
  for id, n in pairs(c.mail or {}) do add(id, "mail", n) end
  for id, n in pairs(c.auction or {}) do add(id, "auction", n) end
  return idx
end

function Inventory.Owned(itemID)
  if not itemID then return nil end
  local index = Inventory.ownedIndex or {}
  Inventory.ownedIndex = index
  local s = store()
  local realm, me = Inventory.PlayerKey()
  local list = {}
  for name, c in pairs(s and s[realm] or {}) do
    index[name] = index[name] or indexOf(name, c, name == me)
    local e = index[name][itemID]
    if e then table.insert(list, e) end
  end
  if #list == 0 then return nil end
  table.sort(list, function(a, b)
    if a.isMe ~= b.isMe then return a.isMe end
    return a.total > b.total
  end)
  return list
end

-- saved items back as records (read only)
function Inventory.Unpack(list)
  local items = {}
  for _, s in ipairs(list or {}) do
    local id = type(s.l) == "string" and tonumber(s.l:match("item:(%d+)")) or nil
    table.insert(items, fill({ link = s.l, itemID = id, count = s.c or 1, family = s.f or 0, bound = s.b == 1 }))
  end
  return items
end

-- every saved character on this realm, current one first, then by money
function Inventory.Characters()
  local s = store()
  local realm, me = Inventory.PlayerKey()
  local list = {}
  for name, c in pairs(s and s[realm] or {}) do
    table.insert(list, { realm = realm, name = name, data = c, isMe = name == me })
  end
  table.sort(list, function(a, b)
    if a.isMe ~= b.isMe then return a.isMe end
    return (a.data.money or 0) > (b.data.money or 0)
  end)
  return list
end

function Inventory.RemoveCharacter(realm, name)
  local s = store()
  if s and s[realm] then s[realm][name] = nil end
  Inventory.ownedIndex = nil
end

-- "2 h ago", "3 days ago"
function Inventory.Ago(t)
  if not t then return "never" end
  local d = time() - t
  if d < 90 then return "just now" end
  if d < 3600 then return math.floor(d / 60) .. " min ago" end
  if d < 86400 then return math.floor(d / 3600) .. " h ago" end
  local days = math.floor(d / 86400)
  return days == 1 and "1 day ago" or (days .. " days ago")
end
