local addonName, ns = ...

-- Catalogue: every module Shards offers, whether or not its pack is loaded.
-- Packs are load-on-demand addons (Shards_<Pack>); the core loads a pack at
-- startup when one of its modules is on (and it suits the class). The
-- settings window lists modules from here, so a module whose pack is not
-- loaded still shows its card and switch.
--
--   pack      key into Catalogue.packs
--   category  sidebar group (Catalogue.categories)
--   replaces  what the game shows instead when the module is off
--   class     only offered to this class (and its pack only loaded for it)
--   default   on for new profiles (default true)
--   experimental  a badge in the settings; use it with default = false, and leave the
--             module out of the onboarding (Config/Setup.lua)
--   uses      another pack its code needs: loaded with it
--   only      only with this input ("desktop" | "pad", ns.Input:Fits; default both):
--             elsewhere the module is not loaded and not listed (docs/MODES.md)

local Catalogue = { byId = {} }
ns.Catalogue = Catalogue

Catalogue.packs = {
  Frames     = { addon = "Shards_Frames", label = "Frames" },
  ActionBars = { addon = "Shards_ActionBars", label = "Action Bars" },
  Nameplates = { addon = "Shards_Nameplates", label = "Nameplates" },
  Combat     = { addon = "Shards_Combat", label = "Combat" },
  Items      = { addon = "Shards_Items", label = "Items" },
  Interface  = { addon = "Shards_Interface", label = "Interface" },
  Social     = { addon = "Shards_Social", label = "Social" },
  Quests     = { addon = "Shards_Quests", label = "Quests" },
  Hunter     = { addon = "Shards_Hunter", label = "Hunter", class = "HUNTER" },
  Gamepad    = { addon = "Shards_Gamepad", label = "Gamepad", only = "pad" }, -- loaded by the input, not by a module (Input:LoadPad)
}

Catalogue.categories = {
  { key = "frames", label = "Frames" }, -- unit frames and their parts (raid / party frames next)
  { key = "combat", label = "Combat" },
  { key = "interface", label = "Interface" },
  { key = "items", label = "Items" },
  { key = "quests", label = "Quests" },
  { key = "class", label = "Class" },
}

Catalogue.modules = {
  -- Frames ----------------------------------------------------------------
  { id = "UnitFrames", label = "Unit Frames", category = "frames", pack = "Frames", icon = "unitframes",
    summary = "Player, target, target of target, focus and pet frames with heal prediction and aura rows.",
    replaces = "player, target, focus and pet frames",
    does = { "Tinted health bars by class or reaction, animated or plain",
      "Incoming heals, mana cost while casting, low-health warning",
      "Target debuffs above, buffs below, with the Shards tooltip" } },
  { id = "GroupFrames", label = "Group Frames", category = "frames", pack = "Frames", icon = "unitframes",
    summary = "Party and raid frames sorted by role, with class colour, role icons, incoming heals and debuffs.",
    replaces = "party and raid frames",
    does = { "Tanks and healers marked, damage dealers left plain", "Mana bars only where they matter",
      "Debuffs you can remove, incoming heals, range fading" } },
  { id = "ClickCasting", label = "Click Casting", category = "frames", pack = "Frames", icon = "unitframes",
    summary = "Cast on a party member by clicking their frame: mouse buttons, wheel and Shift, Ctrl, Alt.",
    does = { "Always your highest rank, or a rank you pick", "Drag a spell from your spellbook onto a slot",
      "Suggested sets for priests, druids, paladins and shamans" } },
  { id = "CastBars", label = "Cast Bars", category = "frames", pack = "Frames", icon = "castbars",
    summary = "Player, target and focus cast bars with latency and interrupt state.",
    replaces = "casting bars",
    does = { "Spell icon, name and time left", "Grey bar and \"can't interrupt\" for locked casts",
      "Latency zone on your own casts", "Bandages, eating and drinking count down, estimated when the game hides the time" } },
  { id = "BreathBar", label = "Breath Bar", category = "frames", pack = "Frames", icon = "castbars",
    summary = "Breath, fatigue and feign death as slim Shards bars you can move.",
    replaces = "breath and fatigue bars",
    does = { "Seconds left while you run out", "Breath and fatigue stack when both run", "Move it in Edit Mode" } },
  { id = "Auras", label = "Auras", category = "frames", pack = "Frames", icon = "auras",
    summary = "Your buffs in a quiet grid by the minimap, faded until you hover.",
    replaces = "buff frame",
    does = { "Weapon enchants first, then buffs", "Right-click cancels a buff", "Fades until hovered" } },
  -- Combat ----------------------------------------------------------------
  { id = "ActionBars", label = "Action Bars", category = "combat", pack = "ActionBars", icon = "actionbars",
    only = "desktop",
    summary = "Bars by role, drawers, stance, pet and totem bars. Your spells and key bindings carry over.",
    replaces = "action, stance and pet bars",
    does = { "Five layout templates", "Drawers that open on click", "Fade on hover or out of combat" } },
  { id = "GamepadBars", label = "Gamepad Bars", category = "combat", pack = "Gamepad", icon = "actionbars",
    only = "pad", uses = "ActionBars", -- its buttons (ActionButton.lua)
    summary = "With the game's Gamepad UI on: the game's gamepad bars in Shards style, laid out as the game lays them out.",
    replaces = "the look of the gamepad action bars",
    does = { "Same spells and layers as the game's gamepad bars", "LB / RB targeting stays the game's",
      "Forms, stances, pet commands and spell flyouts as small rings for the right stick",
      "Keyboard bars step aside while it is on" } },
  { id = "GamepadHints", label = "Gamepad Hints", category = "combat", pack = "Gamepad", icon = "actionbars",
    only = "pad",
    summary = "What the buttons do while you hold LB, RB or both: a small card in place of the game's input legend.",
    replaces = "the input legend in the top left corner",
    does = { "Nothing on screen until you hold a shoulder button, or one quiet line if you like",
      "Only what you can use now, with your party members by name",
      "One switch with the game's own option" } },
  { id = "Nameplates", label = "Nameplates", category = "frames", pack = "Nameplates", icon = "nameplates",
    summary = "Enemy plates where your target stands out, with threat, casts and your debuffs.",
    replaces = "nameplate look",
    does = { "Bigger, brighter target plate; others fade", "Cast bar with the spell's target",
      "Your debuffs and removable enemy buffs" } },
  { id = "CombatText", label = "Combat Text", category = "combat", pack = "Combat", icon = "combattext",
    summary = "Small floating numbers beside your character in place of Blizzard's.",
    replaces = "combat text",
    does = { "Damage and healing you take, left of you", "Your damage to the right (needs the combat log)",
      "Tunes Blizzard's numbers over targets" } },
  { id = "Meter", label = "Damage Meter", category = "combat", pack = "Combat", icon = "meter",
    summary = "A damage meter on the game's own numbers: one line, rising into a window in combat.",
    replaces = "damage meter window",
    does = { "Damage, healing, absorbs, taken, avoidable, interrupts, dispels",
      "Opens itself when combat starts", "Your row pinned under the list when out of view" } },
  { id = "MissingBuffs", label = "Buff Reminders", category = "combat", pack = "Combat", icon = "buffs",
    summary = "Icons for missing buffs, forms, pet, poisons, tracking and reagents. Click one to cast it.",
    does = { "Knows your class's checks", "Click an icon to cast it", "Quiet while resting or mounted, if you like" } },

  -- Interface ---------------------------------------------------------------
  { id = "Minimap", label = "Minimap", category = "interface", pack = "Interface", icon = "minimap",
    summary = "A square minimap with zone, tracking, mail, coordinates and clock on its edges.",
    replaces = "minimap",
    does = { "Addon buttons gathered in one tray", "Wheel zoom that resets itself",
      "Calendar, mail and tracking at the corners" } },
  { id = "Strip", label = "Top Strip", category = "interface", pack = "Interface", icon = "strip",
    summary = "Zone, clock, status and the XP bar in one quiet strip at the top, with the game menu on hover.",
    replaces = "micro menu and XP / reputation bars",
    does = { "XP or reputation line with details on hover", "Durability and latency warnings",
      "Unspent talent points note", "Game menu row on hover", "One menu window open at a time",
      "Blizzard's menu windows in the window row" } },
  { id = "GroupMode", label = "Group Mode", category = "interface", pack = "Interface", icon = "strip",
    summary = "What the rest of the screen does when you join a group or enter a dungeon.",
    does = { "Chat switches to the Group tab", "If you like: chat always shown in a group",
      "If you like: quest list folded in dungeons and raids" } },
  { id = "Tooltips", label = "Tooltips", category = "interface", pack = "Interface", icon = "tooltips",
    summary = "Where tooltips go, and the Shards cards for units and objects.",
    replaces = "tooltip placement and unit tooltip",
    does = { "Follow the cursor or sit at a fixed spot", "Compact card in combat", "Unit and object cards" } },
  { id = "Chat", label = "Chat", category = "interface", pack = "Social", icon = "chat",
    summary = "Quiet chat: short channel tags, mentions, links, copy and a modern input box.",
    replaces = "chat window look",
    does = { "Short tags, class-coloured names, clickable links", "Mentions highlighted, with a sound",
      "An input box that talks in the tab's channel" } },
  { id = "ChatBubbles", label = "Chat Bubbles", category = "interface", pack = "Social", icon = "bubbles",
    summary = "Dark bubbles that stay a moment over the speaker after the game drops them.",
    replaces = "chat bubbles",
    does = { "Fade and grow in", "Linger over the speaker's nameplate" } },
  { id = "Emotes", label = "Emotes", category = "interface", pack = "Social", icon = "emotes",
    only = "desktop",
    summary = "A small button that opens the emote picker, and how the picker looks.",
    does = { "21 common emotes with small animations, the rest as commands", "Voice emotes, macros and your language", "Docks beside your action bars" } },
  { id = "Skins", label = "Blizzard Windows", category = "interface", pack = "Interface", icon = "windows",
    summary = "The Shards look for Blizzard's fonts, menus, game menu, confirmation popups, books and letters, talents, the Legacy window and objective tracker, and a new friends window.",
    replaces = "window look",
    does = { "Inter in Blizzard windows", "Dropdowns, popups and the game menu in the Shards look" } },
  { id = "Spellbook", label = "Spellbook", category = "interface", pack = "Interface", icon = "spellbook",
    summary = "Every spell on one list, ranks folded, with what's missing from your bars or still on an old rank.",
    replaces = "spellbook window",
    does = { "One searchable list, grouped by school; click the icon to cast, drag it to your bars",
      "Not on bars and Old ranks chips; Update bars puts your highest rank in place",
      "Each spell's ranks, bar slots and description beside the list" } },
  { id = "Trainer", label = "Trainer", category = "interface", pack = "Interface", icon = "trainer",
    summary = "Class and profession trainers on one list, with what it all costs and Train all.",
    replaces = "trainer window",
    does = { "Available, Upcoming by level and Known, with search", "Train all you can afford, lowest level first",
      "Recipes show what they make and your reagents" } },
  { id = "Professions", label = "Professions", category = "interface", pack = "Interface", icon = "professions",
    summary = "Every profession in one window: recipes in their skill-up colours, a crafting queue and its shopping list.",
    replaces = "professions window",
    does = { "All your professions on one page, with what you can make and what still raises your skill",
      "Reagents have / need, with where to get the rest; a queue across professions",
      "Shopping list at merchants (Buy missing) and beside the Auction House (one-click searches)" } },
  { id = "Character", label = "Character", category = "interface", pack = "Interface", icon = "character",
    summary = "Your gear by name with what needs repair or has an upgrade waiting, and the stats that matter for your role.",
    replaces = "character window (Character tab)",
    does = { "Each slot: item name, item level, low durability, upgrade in your bags",
      "Click a slot: what fits from your bags, with verdicts and Equip",
      "Stats ordered by role, what each does; sets and titles beside them" } },
  { id = "Inspect", label = "Inspect", category = "interface", pack = "Interface", icon = "character",
    summary = "Another player's gear and talents, in the same window as your own character.",
    replaces = "inspect window",
    does = { "Each slot: item name and item level; click it to see their item against yours",
      "What their gear adds up to, beside yours", "Their talent trees side by side, honor and guild" } },
  { id = "Graphics", label = "Graphics Tweaks", category = "interface", pack = "Interface", icon = "graphics",
    default = false, experimental = true,
    summary = "Presets for grass, shadows, weather and view distance beyond the game's own sliders.",
    does = { "Light, Atmosphere, Cinematic and Dark, off until you pick one",
      "Your own graphics settings are saved first and come back when it is off",
      "Heavier presets cost frame rate" } },

  -- Items -------------------------------------------------------------------
  { id = "Bags", label = "Bags", category = "items", pack = "Items", icon = "bags",
    summary = "One bag window sorted by category, the bank anywhere, every character's gold.",
    replaces = "bag windows and bank",
    does = { "Sections by category: gear, food, potions, herbs and more",
      "Bank and other characters, read-only from anywhere", "Search: boe, epic+, ilvl>60, type:herb" } },
  { id = "Vendor", label = "Vendor", category = "items", pack = "Items", icon = "vendor",
    summary = "Sells junk and repairs at merchants. Works with Blizzard's bags too.",
    does = { "Junk sold in small batches, with a total", "Repair from your gold or the guild bank" } },
  { id = "Loot", label = "Loot", category = "items", pack = "Items", icon = "loot",
    summary = "A small loot feed with your drops and the group's, roll cards and fast looting.",
    replaces = "loot window and roll frames",
    does = { "A feed of what you and the group got", "One compact card per roll, with a gear verdict",
      "Fast loot when auto loot applies" } },
  { id = "Merchant", label = "Merchant", category = "items", pack = "Items", icon = "merchant",
    summary = "Every item a merchant sells on one scrolling list, buyback on the same list.",
    replaces = "merchant pages",
    does = { "Right-click buys, Shift asks for a quantity", "Ctrl-click tries it on" } },
  { id = "Mail", label = "Mailbox", category = "items", pack = "Items", icon = "mail",
    summary = "A readable inbox with previews and a careful Take all.",
    replaces = "mailbox",
    does = { "Sender, subject, money and items at a glance", "Shift-click takes one letter" } },
  { id = "Fishing", label = "Fishing", category = "items", pack = "Items", icon = "fishing",
    summary = "Cast Fishing and your pole goes on; stop, and your weapons return to the hands they were in.",
    does = { "The best pole from your bags, on the first press", "Weapons back after a pause, on a mount or for a fight",
      "One button or key for it when you are attacked with the bobber out" } },
  { id = "ItemTips", label = "Item Tooltips", category = "items", pack = "Interface", icon = "itemtips",
    summary = "A clean item card with a comparison to what you wear and counts across your characters, and the Shards look for tooltips.",
    replaces = "item tooltip (hold Shift to see it anyway)",
    does = { "Better or worse than what you wear, slot by slot", "\"You have\" across bags, bank and characters",
      "Shards look for every Blizzard tooltip" } },

  -- Quests ------------------------------------------------------------------
  { id = "Quests", label = "Quest Windows", category = "quests", pack = "Quests", icon = "quests",
    summary = "Quest and NPC dialogue pages drawn by Shards, and quest automation.",
    replaces = "quest and gossip window pages",
    does = { "Readable quest text and rewards", "Auto accept and turn in, if you like" } },
  { id = "QuestTracker", label = "Quest Tracker", category = "quests", pack = "Quests", icon = "tracker",
    summary = "Tracked quests: one in focus, the rest compact, ready ones first.",
    replaces = "objective tracker",
    does = { "The nearest quest in full, with its direction", "Only dungeon quests in a dungeon",
      "A button for the quest's item" } },
  { id = "WorldMap", label = "World Map", category = "quests", pack = "Quests", icon = "map",
    summary = "The world map in the Shards look, with our quest list and quest page beside it.",
    replaces = "world map look and its quest log panel",
    does = { "Quests grouped by zone, ready ones first, with search and filters",
      "The quest page with objectives, description and rewards", "Coordinates and /way" } },

  -- Class -------------------------------------------------------------------
  { id = "Hawks", label = "Hawk Tracker", category = "class", pack = "Hunter", class = "HUNTER", icon = "hawks",
    summary = "Your summoned hawks and the time they have left, beside the pet frame.",
    does = { "One icon per hawk (two at most), soonest first", "Amber at 5 s, red and pulsing at 3 s" } },
}

for i, m in ipairs(Catalogue.modules) do
  m.order = i
  if m.default == nil then m.default = true end
  Catalogue.byId[m.id] = m
end

function Catalogue:Get(id)
  return self.byId[id]
end

function Catalogue:PlayerClass()
  local class = select(2, UnitClass("player"))
  if not class and UnitClassBase then class = select(2, UnitClassBase("player")) end
  if class then return class end
  return select(2, UnitClass("player"))
end

-- offered to this character? (class modules only for their class)
-- for the current input (Desktop / gamepad)?
function Catalogue:FitsInput(id)
  local m = self.byId[id]
  return m ~= nil and ns.Input:Fits(m.only)
end

function Catalogue:IsOffered(id)
  local m = self.byId[id]
  if not m then return false end
  if not self:FitsInput(id) then return false end
  return not m.class or m.class == self:PlayerClass()
end

function Catalogue:PackOf(id)
  local m = self.byId[id]
  return m and self.packs[m.pack]
end

-- the module's default "enabled" for this character
function Catalogue:DefaultEnabled(id)
  local m = self.byId[id]
  if not m then return true end
  return m.default and self:IsOffered(id)
end
