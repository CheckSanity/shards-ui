local ns = Shards -- the core's namespace (this file is part of a load-on-demand pack)

-- Missing Buffs — the predefined checks, per class.
--
-- Spells are given by ID (any rank works: the ID is only used to get the
-- spell's name in the client's language, and names match every rank).
--
-- A check:
--   key     unique per class (saved settings use it)
--   label   short name under the icon
--   group   "buffs" | "stance" | "pet" | "weapon" | "tracking" | "items"
--   kind    "aura"     any of `spells` is a buff on you
--           "form"     any of `spells` is your stance / form (stance bar), or a buff
--           "tracking" any of `spells` is your minimap tracking
--           "weapon"   `slot` ("main" | "off") has a temporary enchant (poison, imbue)
--           "pet"      a live pet is out
--           "happy"    your pet is not unhappy
--           "item"     at least `min` of `items` (any of the IDs) in your bags
--           "ammo"     at least `min` ammo in the ammo slot
--   spells  buffs / forms that count (aura, form, tracking)
--   cast    spells to cast when you click the icon, first known wins (default: `spells`);
--           the player can pick another one of them on the settings page
--   use     items to use on the weapon (weapon kind): lists per type, the first type you carry wins
--   needs   only shown when you know one of these spells (default: `cast`, then `spells`);
--           false = everyone (no spell needed)
--   food    items a click eats (aura kind): the first you carry wins
--   when    "always" | "combat" (in combat + before a pull) | "ooc" (out of combat)
--   unmounted  true = not shown while mounted (the mount does the job, e.g. Aspect of the Cheetah)
--   on      on by default (else off); `roles` = role keys (Core/Role.lua) where it is on by default instead
--   note    one muted line on the settings page

local C = {}
ns.MissingBuffsCatalogue = C

C.groups = {
  { key = "buffs",    label = "Buffs" },
  { key = "stance",   label = "Aspect, form, aura, stance" },
  { key = "pet",      label = "Pet" },
  { key = "weapon",   label = "Weapon enchants" },
  { key = "tracking", label = "Tracking" },
  { key = "items",    label = "Reagents and supplies" },
  { key = "custom",   label = "Your own" },
}

-- item IDs, all ranks
local HEALTHSTONES = { 5512, 19004, 19005, 5511, 19006, 19007, 5509, 19008, 19009, 5510, 19010, 19011, 9421, 19012, 19013 }
local MANA_GEMS = { 5514, 5513, 8007, 8008 }
local POISONS = {
  instant  = { 6947, 6949, 6950, 8926, 8927, 8928 },
  deadly   = { 2892, 2893, 8984, 8985, 20844 },
  crippling = { 3775, 3776 },
  mind     = { 5237, 6951, 9186 },
  wound    = { 10918, 10920, 10921, 10922 },
}
local function poisons(...)
  local out = {}
  for _, kind in ipairs({ ... }) do
    for _, id in ipairs(POISONS[kind]) do out[#out + 1] = id end
  end
  return out
end

-- one list per poison type, in priority order (weapon checks apply the first you carry)
local function poisonTypes(...)
  local out = {}
  for _, kind in ipairs({ ... }) do out[#out + 1] = POISONS[kind] end
  return out
end

C.classes = {
  PRIEST = {
    { key = "fortitude", label = "Fortitude", group = "buffs", kind = "aura", spells = { 1243, 21562 }, cast = { 1243 }, on = true },
    { key = "innerfire", label = "Inner Fire", group = "buffs", kind = "aura", spells = { 588 }, on = true },
    { key = "spirit", label = "Spirit", group = "buffs", kind = "aura", spells = { 14752, 27681 }, cast = { 14752 }, note = "Talent" },
    { key = "shadowprot", label = "Shadow Prot", group = "buffs", kind = "aura", spells = { 976, 27683 }, cast = { 976 } },
    { key = "fearward", label = "Fear Ward", group = "buffs", kind = "aura", spells = { 6346 }, when = "combat" },
    { key = "racial", label = "Racial", group = "buffs", kind = "aura", spells = { 18137, 2651, 2652 },
      note = "Shadowguard, Elune's Grace or Touch of Weakness" },
    { key = "shadowform", label = "Shadowform", group = "stance", kind = "form", spells = { 15473 }, roles = { shadow = true } },
    { key = "candles", label = "Candles", group = "items", kind = "item", items = { 17028, 17029 }, min = 5,
      needs = { 21562 }, note = "Holy or Sacred Candle, for Prayer of Fortitude" },
  },

  DRUID = {
    { key = "motw", label = "Mark", group = "buffs", kind = "aura", spells = { 1126, 21849 }, cast = { 1126 }, on = true },
    { key = "thorns", label = "Thorns", group = "buffs", kind = "aura", spells = { 467 }, roles = { bear = true } },
    { key = "omen", label = "Clarity", group = "buffs", kind = "aura", spells = { 16864 }, on = true,
      note = "Talent. In Classic it is a 10-minute buff you cast, not a passive" },
    { key = "bear", label = "Bear", group = "stance", kind = "form", spells = { 5487, 9634 }, cast = { 9634, 5487 }, when = "combat",
      roles = { bear = true } },
    { key = "cat", label = "Cat", group = "stance", kind = "form", spells = { 768 }, when = "combat", roles = { cat = true } },
    { key = "moonkin", label = "Moonkin", group = "stance", kind = "form", spells = { 24858 }, when = "combat",
      roles = { balance = true } },
    { key = "berries", label = "Berries", group = "items", kind = "item", items = { 17021, 17026 }, min = 5,
      needs = { 21849 }, note = "Wild Berries or Thornroot, for Gift of the Wild" },
  },

  HUNTER = {
    { key = "hawk", label = "Hawk", group = "stance", kind = "aura", spells = { 13165 }, when = "combat", on = true,
      note = "In combat and before a pull" },
    { key = "aspect", label = "Aspect", group = "stance", kind = "aura",
      spells = { 13165, 13163, 5118, 13159, 20043, 13161 }, cast = { 5118, 13165, 13163 }, when = "ooc", on = true,
      exclusive = true, -- one aspect at a time: casting one in combat replaces the others
      unmounted = true, -- no nag to cast Cheetah while riding
      note = "Any aspect while out of combat and not mounted (Hawk, Monkey, Cheetah, Pack, Wild, Beast)" },
    { key = "trueshot", label = "Trueshot", group = "buffs", kind = "aura", spells = { 19506 }, on = true, note = "Talent" },
    { key = "pet", label = "Pet", group = "pet", kind = "pet", cast = { 883 }, revive = 982, on = true },
    { key = "happy", label = "Happy", group = "pet", kind = "happy", cast = { 6991 }, needs = { 883 }, on = true,
      note = "Warns when your pet is unhappy (click: Feed Pet)" },
    { key = "ammo", label = "Ammo", group = "items", kind = "ammo", min = 400, needs = { 75 }, on = true },
    { key = "track", label = "Track", group = "tracking", kind = "tracking",
      spells = { 1494, 19883, 19884, 19885, 19880, 19878, 19882, 19879 }, when = "ooc",
      note = "Any hunter tracking (Beasts, Humanoids, Undead...)" },
  },

  MAGE = {
    { key = "intellect", label = "Intellect", group = "buffs", kind = "aura", spells = { 1459, 23028 }, cast = { 1459 }, on = true },
    { key = "armor", label = "Armor", group = "stance", kind = "aura", spells = { 6117, 7302, 168 }, cast = { 7302, 168, 6117 },
      on = true, note = "Mage, Ice or Frost Armor" },
    { key = "amplify", label = "Amplify", group = "buffs", kind = "aura", spells = { 1008 } },
    { key = "dampen", label = "Dampen", group = "buffs", kind = "aura", spells = { 604 } },
    { key = "managem", label = "Mana Gem", group = "items", kind = "item", items = MANA_GEMS, min = 1,
      needs = { 759, 3552, 10053, 10054 }, cast = { 10054, 10053, 3552, 759 }, on = true },
    { key = "powder", label = "Powder", group = "items", kind = "item", items = { 17020 }, min = 5, needs = { 23028 },
      note = "Arcane Powder, for Arcane Brilliance" },
  },

  WARLOCK = {
    { key = "armor", label = "Armor", group = "stance", kind = "aura", spells = { 706, 687 }, cast = { 706, 687 }, on = true,
      note = "Demon Armor or Demon Skin" },
    { key = "pet", label = "Demon", group = "pet", kind = "pet", cast = { 688, 697, 712, 691 }, on = true,
      note = "Click summons the demon you pick here" },
    { key = "soullink", label = "Soul Link", group = "buffs", kind = "aura", spells = { 19028 }, on = true, note = "Talent" },
    { key = "breath", label = "Breath", group = "buffs", kind = "aura", spells = { 5697 } },
    { key = "detect", label = "Detect", group = "buffs", kind = "aura", spells = { 132, 2970, 11743 }, cast = { 11743, 2970, 132 } },
    { key = "shards", label = "Shards", group = "items", kind = "item", items = { 6265 }, min = 5, needs = { 697 }, on = true },
    { key = "healthstone", label = "Healthstone", group = "items", kind = "item", items = HEALTHSTONES, min = 1,
      needs = { 6201 }, cast = { 11730, 11729, 5699, 6202, 6201 }, on = true },
  },

  PALADIN = {
    { key = "aura", label = "Aura", group = "stance", kind = "form",
      spells = { 465, 7294, 19746, 19876, 19888, 19891, 20218 }, cast = { 465, 7294, 19746, 20218 }, on = true,
      note = "Any paladin aura (click casts the one you pick)" },
    { key = "blessing", label = "Blessing", group = "buffs", kind = "aura",
      spells = { 19740, 19742, 20217, 1038, 20911, 19977, 25782, 25894, 25898, 25895, 25899, 25890 },
      cast = { 19740, 19742, 20217, 1038, 20911, 19977 }, on = true, note = "Any blessing on you (greater ones count)" },
    { key = "fury", label = "Fury", group = "stance", kind = "aura", spells = { 25780 }, when = "combat", roles = { prot = true } },
    { key = "symbols", label = "Symbols", group = "items", kind = "item", items = { 21177 }, min = 10, needs = { 25898, 25782 },
      note = "Symbol of Kings, for greater blessings" },
  },

  SHAMAN = {
    { key = "shield", label = "Shield", group = "buffs", kind = "aura", spells = { 324 }, on = true },
    { key = "imbue", label = "Imbue", group = "weapon", kind = "weapon", slot = "main", cast = { 8232, 8024, 8017, 8033 },
      roles = { enhancement = true }, note = "Windfury, Flametongue, Rockbiter or Frostbrand on your main hand" },
    { key = "imbueoff", label = "Off imbue", group = "weapon", kind = "weapon", slot = "off", needs = { 8017 },
      note = "Off hand (apply it yourself: the click can only reach the main hand)" },
    { key = "ankh", label = "Ankh", group = "items", kind = "item", items = { 17030 }, min = 1, needs = { 20608 }, on = true },
  },

  ROGUE = {
    { key = "poisonmh", label = "Poison MH", group = "weapon", kind = "weapon", slot = "main",
      use = poisonTypes("instant", "deadly", "crippling", "mind", "wound"), needs = { 2842 }, on = true },
    { key = "poisonoh", label = "Poison OH", group = "weapon", kind = "weapon", slot = "off",
      use = poisonTypes("deadly", "instant", "crippling", "mind", "wound"), needs = { 2842 }, on = true },
    { key = "poisons", label = "Poisons", group = "items", kind = "item",
      items = poisons("instant", "deadly", "crippling", "mind", "wound"), min = 5, needs = { 2842 }, on = true, note = "Any poison left in your bags" },
    { key = "powder", label = "Powder", group = "items", kind = "item", items = { 5140 }, min = 5, needs = { 1856 },
      note = "Flash Powder, for Vanish" },
  },

  WARRIOR = {
    { key = "shout", label = "Shout", group = "buffs", kind = "aura", spells = { 6673 }, when = "combat", on = true,
      note = "In combat and before a pull" },
    { key = "battle", label = "Battle", group = "stance", kind = "form", spells = { 2457 }, when = "combat", roles = { dps = true } },
    { key = "defensive", label = "Defensive", group = "stance", kind = "form", spells = { 71 }, when = "combat", roles = { prot = true } },
    { key = "berserker", label = "Berserker", group = "stance", kind = "form", spells = { 2458 }, when = "combat" },
  },
}

-- food buffs: matched by name, so one "Well Fed" ID covers every food that gives it;
-- the others are foods whose buff has its own name
local FOOD_BUFFS = {
  19705, -- Well Fed
  25661, -- Increased Stamina (Dirge's Kickin' Chimaerok Chops)
  18192, -- Increased Agility (Grilled Squid)
  22730, -- Increased Intellect (Runn Tum Tuber Surprise)
  18194, -- Mana Regeneration (Nightfin Soup)
  18222, -- Health Regeneration (Poached Sunscale Salmon)
  18125, -- Blessed Sunfruit
  18141, -- Blessed Sunfruit Juice
}

-- buff foods a click eats: the first you carry, best first (only consumables are ever used)
local BUFF_FOOD = {
  21023, 20452, 13931, 13928, 18254, 13934, 13935, 12218, 12216, 18045, 12210, 12215, 13851,
  12209, 3728, 3729, 3727, 6038, 4457, 3726, 3664, 3663, 1017, 5527, 2684, 2687, 724, 2888,
  5474, 2680, 5472,
}

-- everyone: food buff, gathering professions (the Find spell is in your spellbook when you have it)
C.common = {
  { key = "food", label = "Food", group = "buffs", kind = "aura", spells = FOOD_BUFFS, needs = false, food = BUFF_FOOD,
    when = "ooc", note = "Any Well Fed buff (click eats buff food from your bags)" },
  { key = "minerals", label = "Minerals", group = "tracking", kind = "tracking", spells = { 2580 }, when = "ooc", on = true,
    note = "You know Mining", alt = "herbs" },
  { key = "herbs", label = "Herbs", group = "tracking", kind = "tracking", spells = { 2383 }, when = "ooc", on = true,
    note = "You know Herbalism", alt = "minerals" },
  { key = "treasure", label = "Treasure", group = "tracking", kind = "tracking", spells = { 2481 }, when = "ooc",
    note = "Dwarf racial" },
}

-- The checks for a class, common ones last. Same table every call.
local cache = {}
function C:ForClass(class)
  if cache[class] then return cache[class] end
  local out = {}
  for _, r in ipairs(self.classes[class] or {}) do out[#out + 1] = r end
  for _, r in ipairs(self.common) do out[#out + 1] = r end
  cache[class] = out
  return out
end
