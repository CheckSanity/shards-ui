local ns = Shards -- the core's namespace (this file is part of a load-on-demand pack)

-- Group Frames — docs/GROUP_FRAMES.md (Phase 1: party on a header; Phase 2:
-- party row above the action bars; Phase 4: raid, in Raid.lua).
-- The game's SecureGroupHeaderTemplate owns the tiles: it makes one per
-- member, gives each its unit and sorts them, in combat too. Each tile is a
-- secure unit button the header builds; Lua dresses it as an ns.UnitFrame
-- (UnitFrame:AttachToHeader), so tiles look like the other unit frames.
--
-- Two party layouts, each with its own Edit Mode spot:
--   column  left of the screen, tiles 250 wide, debuffs beside them
--   row     above the action bars (healers, dungeons): compact tiles, you
--           included. The player / target frames' default spots sit high
--           enough for it in every scenario, so nothing moves when a group forms.
--
-- Names: the header is "ShardsPartyHeader" and its tiles
-- "ShardsPartyHeaderUnitButton<n>" — the header names its children after
-- itself, and the secure init code can only hand Lua a tile by name.

local HEADER_NAME = "ShardsPartyHeader"
local MOVERS = { column = "group:party", row = "group:partyRow" }

local function isRow(m) return m.db.partyLayout == "row" end
local function isColumn(m) return m.db.partyLayout ~= "row" end

local raidGroupChips = {}
for g = 1, 8 do raidGroupChips[g] = { "raidGroups.g" .. g, tostring(g), true } end

local function raidByGroup(m) return (m.db.raidArrange or "group") == "group" end
local function raidTogether(m) return not raidByGroup(m) end
local function raidCentre(m) return m.db.raidLayout == "healer" end
local function raidSide(m) return m.db.raidGroupFlow == "side" end

-- Setups: a button sets a handful of options at once, after a confirmation
-- that lists them. Nothing stays linked: every option is yours afterwards.
local SETUPS = {
  healer = {
    label = "Healer", short = "Party in a row above your bars, raid in the centre, your HoTs and mana bars.",
    what = "party as a row above your action bars with you in it, mana bars, your HoTs and long buffs on; raid in the centre between your frames, healers' mana bars, your HoTs; nothing fades",
    values = { partyLayout = "row", rowShowPlayer = true, power = "mana", value = "deficit", oocAlpha = 1,
      raidLayout = "healer", raidArrange = "group", raidPower = "healers", raidOocAlpha = 1 },
    chips = { ind = { hots = true, long = true, aggro = true }, raidInd = { hots = true, aggro = true } },
  },
  tank = {
    label = "Tank", short = "Party in a column on the left, aggro marked, no mana bars.",
    what = "party as a column on the left without you, no power bars, aggro on, your HoTs and long buffs off, percent health; raid on the left middle in rows; fades to 70% out of combat",
    values = { partyLayout = "column", showPlayer = false, power = "none", value = "percent", oocAlpha = 0.7,
      raidLayout = "grid", raidArrange = "group", raidGroupFlow = "stacked", raidPower = "none", raidOocAlpha = 0.7 },
    chips = { ind = { hots = false, long = false, aggro = true }, raidInd = { hots = false, aggro = true } },
  },
  damage = {
    label = "Damage", short = "Party in a small quiet column on the left.",
    what = "party as a column on the left without you, no power bars, your HoTs and long buffs off, percent health; raid on the left middle in rows, no numbers; fades to 60% out of combat",
    values = { partyLayout = "column", showPlayer = false, power = "none", value = "percent", oocAlpha = 0.6,
      raidLayout = "grid", raidArrange = "group", raidGroupFlow = "stacked", raidPower = "none", raidValue = "none",
      raidOocAlpha = 0.6 },
    chips = { ind = { hots = false, long = false }, raidInd = { hots = false } },
  },
}
local SUGGESTED_SETUP = { PRIEST = "healer", DRUID = "healer", PALADIN = "healer", SHAMAN = "healer", WARRIOR = "tank" }
local function suggestedSetup()
  local _, class = UnitClass("player")
  return SUGGESTED_SETUP[class or ""] or "damage"
end

local function setupRow(key)
  local setup = SETUPS[key]
  return { type = "button", label = setup.label, button = "Use " .. setup.label:lower() .. " setup",
    desc = "Sets: " .. setup.what .. ".", func = function(m) m:ConfirmSetup(key) end }
end

-- Party and raid settings never share a key: changing the raid look leaves
-- party tiles alone and the other way round.
local settings = {
  { section = "Setup", desc = "A starting point for how you play: one click sets the options it lists, then everything below is yours to change. Suggested for your class: "
    .. SETUPS[suggestedSetup()].label .. "." },
  setupRow("healer"), setupRow("tank"), setupRow("damage"),

  -- Preview (first: right under the page's Size and look card and its Preview button)
  { section = "Preview" },
  { key = "previewKind", type = "choice", label = "Preview shows", default = "party",
    desc = "What the Preview button above, /shards preview and Edit Mode show here: a party, or a sample raid of 20 or 40.",
    options = { { "party", "Party" }, { "raid", "Raid 20" }, { "raid40", "Raid 40" } } },

  -- Party ------------------------------------------------------------------
  { section = "Party", desc = "Tiles shown in a party (and alone, with Show when solo)." },
  { key = "partyLayout", pad = "own", type = "choice", label = "Layout", default = "column",
    desc = "Column: the classic spot on the left. Row: above your action bars, under your own frames, where a healer's eyes already are.",
    options = { { "column", "Column" }, { "row", "Row above bars" } } },
  { key = "showPlayer", pad = "follow", type = "toggle", label = "Show yourself in the column", default = false, enable = isColumn,
    desc = "Adds your own tile to the party column. Off: you have your own player frame. Only with Layout: Column." },
  { key = "rowShowPlayer", pad = "follow", type = "toggle", label = "Show yourself in the row", default = true, enable = isRow,
    desc = "Adds your own tile to the row, so the whole party is in one line. Only with Layout: Row above bars." },
  { key = "showSolo", pad = "follow", type = "toggle", label = "Show when solo", default = false,
    desc = "Your own tile shows even outside a party: handy for trying click casting and the look." },
  { key = "sortBy", pad = "follow", type = "choice", label = "Order", default = "role",
    desc = "Role: tanks, then healers, then damage dealers. Group: party order. Name: A to Z.",
    options = { { "role", "Role" }, { "group", "Group" }, { "name", "Name" } } },

  { section = "Party tile", layout = "group:party", desc = "Size and look of party tiles. Sizes start from the layout preset." },
  { key = "width", type = "range", label = "Column: width", preset = true, min = 120, max = 300, step = 5, unit = "px",
    enable = isColumn, desc = "Width of each tile in the column. Only with Layout: Column." },
  { key = "health", type = "range", label = "Column: health bar height", preset = true, min = 16, max = 48, step = 1, unit = "px",
    enable = isColumn, desc = "Height of the health bar in the column. Only with Layout: Column." },
  { key = "rowWidth", type = "range", label = "Row: width", preset = true, min = 90, max = 200, step = 2, unit = "px",
    enable = isRow, desc = "Width of each tile in the row. Only with Layout: Row above bars." },
  { key = "rowHealth", type = "range", label = "Row: health bar height", preset = true, min = 24, max = 48, step = 1, unit = "px",
    enable = isRow, desc = "Height of the health bar in the row. Only with Layout: Row above bars." },
  { key = "power", type = "choice", label = "Power bar", default = "mana",
    desc = "Who gets a thin power bar under the health bar. Without one the health bar takes its room.",
    options = { { "mana", "Mana users" }, { "healers", "Healers" }, { "all", "Everyone" }, { "none", "Nobody" } } },
  { key = "value", type = "choice", label = "Health text", default = "deficit",
    desc = "Missing: how much a heal would fill. Where the game hides exact health it shows percent instead.",
    options = { { "deficit", "Missing" }, { "percent", "Percent" }, { "none", "None" } } },
  { key = "highlight", type = "choice", label = "Class colour", default = "strip",
    desc = "Strip: a thin class-coloured edge and the name in class colour. Name: only the name. None: white names.",
    options = { { "strip", "Strip" }, { "name", "Name" }, { "none", "None" } } },
  { key = "roleIcons", type = "toggle", label = "Role icons", default = true,
    desc = "A shield for tanks and a plus for healers. Damage dealers get none." },
  { key = "level", type = "toggle", label = "Level", default = true,
    desc = "Each member's level after their name, in a quieter colour. On narrow tiles a long name can push it out of sight." },
  { key = "debuffs", type = "range", label = "Debuffs", default = 3, min = 0, max = 5, step = 1,
    desc = "Most debuff icons per tile: beside it in the column, small inside it in the row (the row fits 3). 0 hides them." },
  { key = "heals", type = "toggle", label = "Incoming heals", default = true,
    desc = "Heals on their way and absorb shields, drawn on the health bar (yours in their own colour)." },

  { section = "Party indicators", desc = "Extra signs on each party tile, and how the party fades." },
  { key = "ind", type = "chips", label = "Show", items = { { "ind.trail", "Damage trail", true }, { "ind.aggro", "Aggro", true },
      { "ind.status", "Ready check, res, AFK", true }, { "ind.leader", "Leader", true },
      { "ind.mark", "Raid mark", true }, { "ind.hots", "Your HoTs", true }, { "ind.long", "Long buffs", true } },
    desc = "Damage trail: the health just lost lingers as a light strip, then drains. Aggro: an amber ring while the enemy targets them. Ready check, res, AFK: a tick, a cross or ? during a ready check; Res on the dead; AFK. Leader: a small crown (faint for assistants). Raid mark: the game's star, circle and so on. Your HoTs: your own short buffs (heals over time, shields), small in the bottom right (top right in the row). Long buffs: anyone's buffs of 10 minutes or more that can run out (Fortitude, Inner Fire, Mark of the Wild...; not forms, paladin auras, stances, Righteous Fury or Might of Stormwind), in two lines left of the tile, so you see who is missing one; column layout only, kept as they were during combat. No numbers on either." },
  { key = "hotCount", type = "range", label = "Short buffs", default = 4, min = 1, max = 6, step = 1,
    desc = "Most of your short buffs (heals over time, shields) shown per tile. In the row, only as many as leave room for the name." },
  { key = "longCount", type = "range", label = "Long buffs", default = 6, min = 1, max = 8, step = 1,
    enable = function(m) return m.db.partyLayout ~= "row" end,
    desc = "Most long buffs shown per tile, in two lines on its left. Only with Layout: Column (the row has no room for them)." },
  { key = "debuffFilter", type = "choice", label = "Debuffs shown", default = "all",
    desc = "All: any debuff. Removable: only the ones your class can dispel, so they stand out.",
    options = { { "all", "All" }, { "dispel", "Removable" } } },
  { key = "dispelRing", type = "toggle", label = "Ring for debuffs you can remove", default = true,
    desc = "A coloured ring around the tile while it has a debuff you can dispel. Out of combat only: in combat the game hides auras from addons." },
  { key = "oocAlpha", type = "range", label = "Opacity out of combat", default = 1, min = 0.2, max = 1, step = 0.05,
    scale = 100, unit = "%", desc = "Out of combat the tiles fade to this; in combat or under the mouse they are fully visible. 100% keeps them as they are." },
  { key = "rangeAlpha", type = "range", label = "Out of range opacity", default = 0.6, min = 0.1, max = 1, step = 0.05,
    scale = 100, unit = "%", desc = "Members too far for your spells fade to this." },

  -- Raid -------------------------------------------------------------------
  { section = "Raid", desc = "Tiles shown in a raid: where they sit, in what order, and how they are laid out." },
  { key = "raidLayout", type = "choice", label = "Spot", default = "grid",
    desc = "Left middle and Top left grow down and to the right: every layout below works there. Centre sits between your player and target frames above your cast bar and grows up: groups go side by side, and only as many fit across as the gap allows.",
    options = { { "grid", "Left middle" }, { "side", "Top left" }, { "healer", "Centre" } } },
  { key = "raidArrange", pad = "own", type = "choice", label = "Order", default = "group",
    desc = "By group: each raid group kept together. By role: everyone in one block, tanks first, then healers. By class: everyone in one block, class by class.",
    options = { { "group", "By group" }, { "role", "By role" }, { "class", "By class" } } },
  { key = "raidGroupFlow", type = "choice", label = "Groups", default = "stacked",
    enable = function(m) return raidByGroup(m) and not raidCentre(m) end,
    desc = "Stacked: each group a row of five, groups one under another. Side by side: each group a column of five, groups next to each other. Only with Order: By group. At Centre groups are always side by side (only that fits between your frames).",
    options = { { "stacked", "Stacked" }, { "side", "Side by side" } } },
  { key = "raidStackWrap", type = "range", label = "Groups per column", default = 8, min = 1, max = 8, step = 1,
    enable = function(m) return raidByGroup(m) and not raidCentre(m) and not raidSide(m) end,
    desc = "How many stacked groups go under each other before a second stack starts to the right. 8 keeps one stack. Only with Groups: Stacked (not at Centre)." },
  { key = "raidSideWrap", type = "range", label = "Groups per row", default = 4, min = 1, max = 8, step = 1,
    enable = function(m) return raidByGroup(m) and (raidSide(m) or raidCentre(m)) end,
    desc = "How many side-by-side groups sit next to each other before a second row starts below. Only with Groups: Side by side, or at Centre, where no more than fit between your frames are used (4 at the default width)." },
  { key = "raidFill", type = "choice", label = "Fill", default = "rows",
    enable = function(m) return raidTogether(m) and not raidCentre(m) end,
    desc = "Rows: tiles left to right, then the next row below. Columns: tiles top to bottom, then the next column to the right. Only with Order: By role or By class. At Centre always rows (columns would grow past your frames).",
    options = { { "rows", "Rows" }, { "columns", "Columns" } } },
  { key = "raidTilesPerLine", type = "range", label = "Tiles per row or column", default = 5, min = 2, max = 20, step = 1,
    enable = raidTogether,
    desc = "How many tiles before the next row (Fill: Rows) or column (Fill: Columns) starts. Only with Order: By role or By class. At Centre no more than fit between your frames are used." },
  { key = "raidGroups", type = "chips", label = "Groups", items = raidGroupChips,
    desc = "Groups to show. Leave out the bench, or groups 5 to 8 in a 20-player raid." },
  { key = "raidHideEmpty", type = "toggle", label = "Close up empty groups", default = true, enable = raidByGroup,
    desc = "A group with nobody in it leaves no gap (the lines move up between fights). Only with Order: By group; the other orders have no gaps." },

  { section = "Raid tile", layout = "group:raid", desc = "Size and look of raid tiles. Sizes start from the layout preset; tiles are bigger up to 20 players." },
  { key = "raid20Width", type = "range", label = "Width up to 20", preset = true, min = 60, max = 160, step = 2, unit = "px",
    desc = "Tile width in a raid of up to 20 players." },
  { key = "raid20Health", type = "range", label = "Height up to 20", preset = true, min = 18, max = 48, step = 1, unit = "px",
    desc = "Health bar height in a raid of up to 20 players." },
  { key = "raid40Width", type = "range", label = "Width above 20", preset = true, min = 50, max = 140, step = 2, unit = "px",
    desc = "Tile width in a raid of more than 20 players." },
  { key = "raid40Health", type = "range", label = "Height above 20", preset = true, min = 14, max = 40, step = 1, unit = "px",
    desc = "Health bar height in a raid of more than 20 players." },
  { key = "raidPower", type = "choice", label = "Power bar", default = "healers",
    desc = "Who gets a thin power bar in a raid.",
    options = { { "healers", "Healers" }, { "mana", "Mana users" }, { "none", "Nobody" } } },
  { key = "raidValue", type = "choice", label = "Health text", default = "none",
    desc = "Numbers on raid tiles. None keeps them calm; the bar says enough.",
    options = { { "none", "None" }, { "deficit", "Missing" }, { "percent", "Percent" } } },
  { key = "raidHighlight", type = "choice", label = "Class colour", default = "strip",
    desc = "Strip: a thin class-coloured edge and the name in class colour. Name: only the name. None: white names.",
    options = { { "strip", "Strip" }, { "name", "Name" }, { "none", "None" } } },
  { key = "raidRoleIcons", type = "toggle", label = "Role icons", default = true,
    desc = "A shield for tanks and a plus for healers. Damage dealers get none." },
  { key = "raidDebuffs", type = "range", label = "Debuffs", default = 2, min = 0, max = 3, step = 1,
    desc = "Small debuff icons inside each raid tile. 0 hides them." },
  { key = "raidHeals", type = "toggle", label = "Incoming heals", default = true,
    desc = "Heals on their way and absorb shields, drawn on the health bar." },

  { section = "Raid indicators", desc = "Extra signs on each raid tile, and how the raid fades." },
  { key = "raidInd", type = "chips", label = "Show", items = { { "raidInd.trail", "Damage trail", true }, { "raidInd.aggro", "Aggro", true },
      { "raidInd.status", "Ready check, res, AFK", true }, { "raidInd.leader", "Leader", true },
      { "raidInd.mark", "Raid mark", true }, { "raidInd.hots", "Your HoTs", true } },
    desc = "Damage trail: the health just lost lingers as a light strip, then drains. Aggro: an amber ring while the enemy targets them. Ready check, res, AFK: a tick, a cross or ? during a ready check; Res on the dead; AFK. Leader: a small crown (faint for assistants). Raid mark: the game's star, circle and so on. Your HoTs: small icons of your own heals over time and shields, top right." },
  { key = "raidHotCount", type = "range", label = "Short buffs", default = 3, min = 1, max = 4, step = 1,
    desc = "Most of your short buffs shown per raid tile, top right; only as many as leave room for the name." },
  { key = "raidDebuffFilter", type = "choice", label = "Debuffs shown", default = "all",
    desc = "All: any debuff. Removable: only the ones your class can dispel, so they stand out.",
    options = { { "all", "All" }, { "dispel", "Removable" } } },
  { key = "raidDispelRing", type = "toggle", label = "Ring for debuffs you can remove", default = true,
    desc = "A coloured ring around the tile while it has a debuff you can dispel. Out of combat only: in combat the game hides auras from addons." },
  { key = "raidOocAlpha", type = "range", label = "Opacity out of combat", default = 1, min = 0.2, max = 1, step = 0.05,
    scale = 100, unit = "%", desc = "Out of combat the tiles fade to this; in combat or under the mouse they are fully visible. 100% keeps them as they are." },
  { key = "raidRangeAlpha", type = "range", label = "Out of range opacity", default = 0.6, min = 0.1, max = 1, step = 0.05,
    scale = 100, unit = "%", desc = "Members too far for your spells fade to this." },

  { section = "Blizzard", pad = "follow" },
  { key = "hideBlizzard", type = "toggle", label = "Hide Blizzard's party frames", default = true, reload = true,
    desc = "Turned off, Blizzard's party frames show as well." },
  { key = "hideBlizzardRaid", type = "toggle", label = "Hide Blizzard's raid frames", default = true, reload = true,
    desc = "Turned off, Blizzard's raid frames show as well." },
  { key = "hideRaidTools", type = "toggle", label = "Hide Blizzard's raid tools", default = false, reload = true,
    desc = "The tab on the left edge with ready check, marks and raid options. Raid leaders may want it." },
}

local M = ns:NewModule("GroupFrames", {
  settings = settings,
  presets = {
    -- row: 5 × 124 + 4 × 6 = 644 wide, centred just over the class / pet bars
    -- (they top out near 180), under the player cast bar (254) and the
    -- player / target frames (Unit Frames and Cast Bars defaults leave the room)
    desktop = { width = 220, health = 34, rowWidth = 124, rowHealth = 34, powerHeight = 4, nameSize = 12,
      rowNameSize = 11, spacing = 6,
      point = { "LEFT", "CENTER", -660, 120 }, rowPoint = { "BOTTOM", "BOTTOM", 0, 192 },
      -- raid: 5 × 96 + 4 × 3 = 492 wide (40: 5 × 80 → 412); grid where the party column sits,
      -- healer block left of the player frame (its left edge is at -440), over the bars
      -- healer block: 4 groups across in the gap between the player and target frames (their inner
      -- edges are at ±190), standing on the player cast bar (254-272): 4 × 88 + 3 × 6 = 370 wide
      raid20Width = 88, raid20Health = 32, raid40Width = 80, raid40Health = 24, raidGap = 3, raidGroupGap = 6,
      raidPoint = { "LEFT", "CENTER", -760, 120 }, raidHealerPoint = { "BOTTOM", "BOTTOM", 0, 280 },
      -- side: top left, 60 px in, where the mail and quest windows open
      raidSidePoint = { "TOPLEFT", "TOPLEFT", 60, -130 } },
    -- row: 5 × 100 + 4 × 4 = 516 wide, between the gamepad bars (top 195) and the cast bar (238);
    -- healer block: 4 × 70 + 3 × 5 = 295 wide in the 360 between the player and target frames
    handheld = { width = 170, health = 26, rowWidth = 100, rowHealth = 26, powerHeight = 3, nameSize = 12,
      rowNameSize = 11, spacing = 4,
      point = { "LEFT", "CENTER", -628, 160 }, rowPoint = { "BOTTOM", "BOTTOM", 0, 200 },
      raid20Width = 70, raid20Health = 26, raid40Width = 62, raid40Health = 22, raidGap = 2, raidGroupGap = 5,
      raidPoint = { "LEFT", "CENTER", -628, 160 }, raidHealerPoint = { "BOTTOM", "BOTTOM", 0, 262 },
      raidSidePoint = { "TOPLEFT", "TOPLEFT", 12, -60 } },
  },
})

--------------------------------------------------------------------------
-- Setups
--------------------------------------------------------------------------

-- one line for the onboarding (Config/Setup.lua)
function M:SetupShort(key) return SETUPS[key] and SETUPS[key].short end
function M:SetupValue(key, name) return SETUPS[key] and SETUPS[key].values[name] end

function M:ApplySetup(key)
  local setup = SETUPS[key]
  if not setup then return end
  for k, v in pairs(setup.values) do self.db[k] = v end
  for group, list in pairs(setup.chips) do
    if type(self.db[group]) ~= "table" then self.db[group] = {} end
    for k, v in pairs(list) do self.db[group][k] = v end
  end
  self:ApplyLayout()
  self:WatchFade()
  if ns.previewActive then self:OnPreviewChanged(nil, true) end
  if ns.Config and ns.Config.RebuildPage then ns.Config:RebuildPage("GroupFrames") end
end

function M:ConfirmSetup(key)
  local setup = SETUPS[key]
  StaticPopupDialogs["SHARDS_GROUP_SETUP"] = StaticPopupDialogs["SHARDS_GROUP_SETUP"] or {
    text = "%s", button1 = OKAY or "OK", button2 = CANCEL or "Cancel",
    OnAccept = function(_, data) if data then data() end end,
    timeout = 0, whileDead = true, hideOnEscape = true,
  }
  ns.Popup:Show("SHARDS_GROUP_SETUP", ("Use the %s setup?\n\nIt sets: %s.\n\nYour other Group Frames options stay as they are.")
    :format(setup.label:lower(), setup.what), nil, function() self:ApplySetup(key) end)
end

--------------------------------------------------------------------------
-- Layout
--------------------------------------------------------------------------

function M:Layout() return self.db.partyLayout == "row" and "row" or "column" end

-- an indicator switch ("ind" for party, "raidInd" for raid chips)
function M:Indicator(group, key)
  local chips = self.db[group]
  return type(chips) ~= "table" or chips[key] ~= false
end

-- the indicator part of a tile layout (shared by party and raid tiles)
function M:IndicatorLayout(group, prefixed, L, hotSize)
  local db = self.db
  local function key(k) return prefixed and ("raid" .. k:sub(1, 1):upper() .. k:sub(2)) or k end
  L.trail = self:Indicator(group, "trail")
  L.aggro = self:Indicator(group, "aggro")
  L.status = self:Indicator(group, "status")
  L.leader = self:Indicator(group, "leader")
  L.mark = self:Indicator(group, "mark")
  -- short buffs: yours, under 10 min (HoTs, shields); the long ones go to the long row.
  -- Full tiles: bottom right; compact tiles: top right. Icons only, no numbers.
  local hots = self:Indicator(group, "hots") and (db[key("hotCount")] or (prefixed and 3 or 4)) or 0
  if L.compact then -- top right of a narrow tile: leave the name about 50 px
    hots = math.min(hots, math.max(1, math.floor((L.width - 50) / (hotSize + 2))))
  end
  L.buffs = { max = hots, size = hotSize, filter = "HELPFUL|PLAYER", position = "corner", maxDuration = 600 }
  -- long buffs (10 min or more, anyone's; never endless ones like forms or paladin auras): outside full tiles on the left, two lines
  -- centred on the tile's middle, icon only. Compact tiles (party row, raid) don't show them.
  local long = not L.compact and self:Indicator(group, "long")
  L.long = { max = long and (db.longCount or 6) or 0, size = 16, filter = "HELPFUL", position = "left",
    minDuration = 600, noTimer = true }
  L.dispelRing = db[key("dispelRing")] ~= false
  L.rangeAlpha = db[key("rangeAlpha")] or 0.6
  if L.debuffs and db[key("debuffFilter")] == "dispel" then L.debuffs.filter = "HARMFUL|RAID" end
  return L
end

function M:ShowsPlayer()
  if self:Layout() == "row" then return self.db.rowShowPlayer ~= false end
  return self.db.showPlayer and true or false
end

-- the layout every tile is built with (ns.UnitFrame layout fields)
function M:TileLayout()
  local db, row = self.db, self:Layout() == "row"
  local health = row and db.rowHealth or db.health
  local withPower = db.power ~= "none"
  local tileH = health + (withPower and (db.powerHeight + 2) or 0)
  local nameSize = row and (db.rowNameSize or 11) or db.nameSize
  local debuffs = db.debuffs or 0
  local L = {
    width = row and db.rowWidth or db.width, health = health,
    power = withPower and db.powerHeight or 0, powerRule = withPower and db.power or nil,
    nameSize = nameSize, valueSize = math.max(9, nameSize - 1), nameInside = true, compact = row,
    nameClass = db.highlight ~= "none", classStrip = db.highlight == "strip",
    roleIcon = db.roleIcons and true or false, level = false, value = db.value,
    nameLevel = db.level ~= false, -- inside the bar, after the name (no chip)
    range = true, dispel = true, highlightTarget = true, heals = db.heals ~= false,
    debuffs = row and { max = math.min(3, debuffs), size = 14, filter = "HARMFUL", position = "inside" }
      or { max = debuffs, size = math.min(22, tileH), filter = "HARMFUL", position = "right" },
    tileHeight = tileH,
  }
  return self:IndicatorLayout("ind", false, L, 12)
end

function M:TileCount()
  return self:ShowsPlayer() and 5 or 4
end

-- the active holder (and its Edit Mode mover) is as big as a full party
function M:SizeHolder(L)
  local n, gap = self:TileCount(), self.db.spacing
  local holder = self.holders[self:Layout()]
  if self:Layout() == "row" then
    holder:SetSize(L.width * n + gap * (n - 1), L.tileHeight)
  else
    holder:SetSize(L.width, L.tileHeight * n + gap * (n - 1))
  end
  ns.Movers:UpdateSize(MOVERS[self:Layout()])
end

--------------------------------------------------------------------------
-- The secure header
--------------------------------------------------------------------------

-- Runs in the game's secure code for every new tile, in combat too: size and
-- clicks come from the header's attributes, then Lua dresses the tile.
local TILE_INIT = [[
  local header = self:GetParent()
  self:SetWidth(header:GetAttribute("tileWidth"))
  self:SetHeight(header:GetAttribute("tileHeight"))
  self:SetAttribute("*type1", "target")
  self:SetAttribute("*type2", "togglemenu")
  header:CallMethod("InitTile", self:GetName())
]]

M.TILE_INIT = TILE_INIT

-- A header skips roster events while hidden; its visibility driver then shows
-- it without asking for an update, so someone who joins mid-fight would only
-- appear after combat. On show, a secure snippet touches an attribute, which
-- makes the header re-read the roster (allowed in combat: secure code).
M.HEADER_TEMPLATE = "SecureGroupHeaderTemplate, SecureHandlerShowHideTemplate"
M.HEADER_ONSHOW = [[
  self:SetAttribute("shardsRefresh", (self:GetAttribute("shardsRefresh") or 0) + 1)
]]

local SORT = {
  role = { groupBy = "ASSIGNEDROLE", groupingOrder = "TANK,HEALER,DAMAGER,NONE", sortMethod = "INDEX" },
  group = { sortMethod = "INDEX" },
  name = { sortMethod = "NAME" },
}
M.SORT = SORT

function M:SetHeaderAttributes(L)
  local header, db = self.header, self.db
  header:SetAttribute("tileWidth", L.width)
  header:SetAttribute("tileHeight", L.tileHeight)
  header:SetAttribute("showPlayer", self:ShowsPlayer())
  header:SetAttribute("showSolo", db.showSolo and true or false) -- solo: just your tile
  local sort = SORT[db.sortBy] or SORT.role
  header:SetAttribute("groupBy", sort.groupBy)
  header:SetAttribute("groupingOrder", sort.groupingOrder)
  header:SetAttribute("sortMethod", sort.sortMethod)
  -- point / offsets last: changing them makes the header lay its tiles out again
  if self:Layout() == "row" then
    header:SetAttribute("point", "LEFT")
    header:SetAttribute("yOffset", 0)
    header:SetAttribute("xOffset", db.spacing)
  else
    header:SetAttribute("point", "TOP")
    header:SetAttribute("xOffset", 0)
    header:SetAttribute("yOffset", -db.spacing)
  end
end

-- the header hangs from the active layout's holder
function M:PlaceHeader()
  local holder = self.holders[self:Layout()]
  self.header:SetParent(holder)
  self.header:ClearAllPoints()
  self.header:SetPoint("TOPLEFT", holder, "TOPLEFT")
end

function M:CreateHeader(L)
  local header = CreateFrame("Frame", HEADER_NAME, UIParent, M.HEADER_TEMPLATE)
  header:SetAttribute("_onshow", M.HEADER_ONSHOW)
  header:SetAttribute("template", "SecureUnitButtonTemplate")
  header:SetAttribute("templateType", "Button")
  header:SetAttribute("showParty", true)
  header:SetAttribute("showRaid", false)
  header:SetAttribute("initialConfigFunction", TILE_INIT)
  self.header = header
  self:SetHeaderAttributes(L)
  self:PlaceHeader()

  header.InitTile = function(_, name)
    local tile = name and _G[name]
    if not tile or tile.grouped then return end
    ns:SafeCall("GroupFrames:InitTile", function()
      ns.UnitFrame:AttachToHeader(tile, self:TileLayout())
      ns:RunAfterCombat(function() tile:RegisterForClicks("AnyUp") end)
      table.insert(self.tiles, tile)
    end)
  end

  self:WatchVisibility(true)
end

-- in a party (not a raid: Blizzard's raid frames stay until Phase 4); solo
-- only with "Show when solo"
function M:Visibility()
  return "[group:raid] hide; [group:party] show; " .. (self.db.showSolo and "show" or "hide")
end

function M:WatchVisibility(on)
  if on then
    RegisterAttributeDriver(self.header, "state-visibility", self:Visibility())
  else
    UnregisterAttributeDriver(self.header, "state-visibility")
    self.header:Hide()
  end
end

-- Re-lay every tile after a settings change (secure: out of combat only).
function M:ApplyLayout()
  ns:RunAfterCombat(function()
    local L = self:TileLayout()
    for _, tile in ipairs(self.tiles) do
      tile:SetSize(L.width, L.tileHeight)
      ns:SafeCall("GroupFrames:tile", tile.SetLayout, tile, self:TileLayout())
    end
    for _, tile in ipairs(self.previewTiles or {}) do
      tile:SetSize(L.width, L.tileHeight)
      ns:SafeCall("GroupFrames:preview", tile.SetLayout, tile, self:TileLayout())
    end
    for layout, key in pairs(MOVERS) do ns.Movers:SetDisabled(key, layout ~= self:Layout()) end
    self:PlaceHeader()
    self:SetHeaderAttributes(L)
    if not ns.previewActive then self:WatchVisibility(true) end -- "Show when solo" may have changed
    self:SizeHolder(L)
    self:LayPreviewTiles(L)
  end)
  if self.ApplyRaid then self:ApplyRaid() end
end

--------------------------------------------------------------------------
-- Fading: out of combat the party / raid block fades to its "Opacity out
-- of combat"; in combat, under the mouse or in preview it is fully shown.
-- Alpha on the plain holder frames (not the secure tiles): fine in combat.
--------------------------------------------------------------------------

function M:UpdateFade()
  local busy = InCombatLockdown() or ns.previewActive
  local function fade(holder, alpha)
    if not holder then return end
    local over = holder:IsVisible() and ns.Compat.Plain(holder:IsMouseOver())
    holder:SetAlpha((busy or over) and 1 or alpha)
  end
  local party, raid = self.db.oocAlpha or 1, self.db.raidOocAlpha or 1
  for _, h in pairs(self.holders or {}) do fade(h, party) end
  for _, h in pairs(self.raidHolders or {}) do fade(h, raid) end
end

-- a light poll only while something can fade (hover has no event)
function M:WatchFade()
  self.fader = self.fader or CreateFrame("Frame")
  local f = self.fader
  local needed = (self.db.oocAlpha or 1) < 1 or (self.db.raidOocAlpha or 1) < 1
  f:UnregisterAllEvents()
  f:SetScript("OnUpdate", nil)
  if needed then
    f:RegisterEvent("PLAYER_REGEN_DISABLED")
    f:RegisterEvent("PLAYER_REGEN_ENABLED")
    f:SetScript("OnEvent", function() M:UpdateFade() end)
    local t = 0
    f:SetScript("OnUpdate", function(_, elapsed)
      t = t + elapsed
      if t < 0.15 then return end
      t = 0
      M:UpdateFade()
    end)
  end
  self:UpdateFade()
end

--------------------------------------------------------------------------
-- Blizzard's party frames
--------------------------------------------------------------------------

local BLIZZARD = { "PartyFrame", "PartyMemberFrame1", "PartyMemberFrame2", "PartyMemberFrame3",
  "PartyMemberFrame4", "PartyMemberBackground", "CompactPartyFrame" }

function M:HideBlizzard()
  local parking = CreateFrame("Frame")
  parking:Hide()
  for _, name in ipairs(BLIZZARD) do
    local frame = _G[name]
    if frame then
      frame:UnregisterAllEvents()
      frame:Hide()
      frame:SetParent(parking)
    end
  end
end

--------------------------------------------------------------------------
-- Preview: sample tiles in place of the header (/shards preview, Edit Mode)
--------------------------------------------------------------------------

local function sampleParty()
  local now = GetTime()
  local function debuff(tex, name, duration, left, dispelName)
    return { icon = "Interface\\Icons\\" .. tex, name = name, duration = duration,
      expirationTime = now + left, dispelName = dispelName, mine = false }
  end
  local function longBuff(tex, name)
    return { icon = "Interface\\Icons\\" .. tex, name = name, duration = 0, expirationTime = 0 }
  end
  local _, myClass = UnitClass("player")
  local _, myPower = UnitPowerType("player")
  local myName, mySurname = ns.Compat.UnitNames("player") -- surname: _forever_ only
  local list = {
    { name = myName or "Thalren", surname = mySurname, isPlayer = true, class = myClass or "PRIEST", role = "HEALER",
      health = 3900, healthMax = 4200, powerToken = myPower or "MANA", power = 2800, powerMax = 4000, leader = true },
    { name = "Brannoc", isPlayer = true, class = "WARRIOR", role = "TANK", health = 5200, healthMax = 8800,
      powerToken = "RAGE", power = 40, powerMax = 100, healTotal = 2100, healMine = 1400, isTarget = true,
      threat = 3, mark = 8,
      long = { longBuff("Spell_Holy_WordFortitude", "Power Word: Fortitude"), longBuff("Spell_Nature_Regeneration", "Mark of the Wild") },
      debuffs = { debuff("Ability_Warrior_Sunder", "Sunder Armor", 30, 22) },
      buffs = { debuff("Spell_Holy_Renew", "Renew", 15, 9), debuff("Spell_Holy_PowerWordShield", "Power Word: Shield", 30, 21) } },
    { name = "Sylvi", isPlayer = true, class = "HUNTER", health = 2900, healthMax = 5100,
      powerToken = "MANA", power = 2400, powerMax = 3900, dispel = true,
      long = { longBuff("Spell_Nature_Regeneration", "Mark of the Wild") }, -- no Fortitude: easy to spot
      debuffs = { debuff("Spell_Frost_FrostNova", "Frost Nova", 8, 5, "Magic"),
        debuff("Spell_Nature_CorrosiveBreath", "Corrosive Poison", 12, 9, "Poison") } },
    { name = "Morwen", isPlayer = true, class = "WARLOCK", health = 3600, healthMax = 4400,
      powerToken = "MANA", power = 3100, powerMax = 4400, outOfRange = true, absorb = 600,
      long = { longBuff("Spell_Holy_WordFortitude", "Power Word: Fortitude"), longBuff("Spell_Nature_Regeneration", "Mark of the Wild"),
        longBuff("Spell_Holy_MagicalSentry", "Arcane Intellect") } },
    { name = "Kael", isPlayer = true, class = "MAGE", health = 0, healthMax = 4100,
      powerToken = "MANA", power = 0, powerMax = 4800, dead = true, res = true },
  }
  local levels = { 60, 60, 58, 59, 60 } -- the Level setting shows these after the names
  for i, p in ipairs(list) do p.level = levels[i] end
  return list
end

function M:LayPreviewTiles(L)
  local holder, gap = self.holders[self:Layout()], self.db.spacing
  for i, tile in ipairs(self.previewTiles or {}) do
    tile:SetParent(holder)
    tile:ClearAllPoints()
    if self:Layout() == "row" then
      tile:SetPoint("TOPLEFT", holder, "TOPLEFT", (i - 1) * (L.width + gap), 0)
    else
      tile:SetPoint("TOPLEFT", holder, "TOPLEFT", 0, -(i - 1) * (L.tileHeight + gap))
    end
  end
end

function M:OnPreviewChanged(_, enabled)
  if not self.header then return end
  local kind = self.db.previewKind
  local raid = kind == "raid" or kind == "raid40"
  if self.PreviewRaid then self:PreviewRaid((enabled and raid) and (kind == "raid40" and "40" or "20") or nil) end
  if raid then enabled = false end -- the raid sample takes the screen
  ns:RunAfterCombat(function()
    if enabled then
      local L = self:TileLayout()
      if not self.previewTiles then
        self.previewTiles = {}
        for i = 1, 5 do
          local tile = ns.UnitFrame:CreatePreviewTile(i == 1 and "player" or ("party" .. (i - 1)), L, self.holders.column)
          tile:SetSize(L.width, L.tileHeight)
          self.previewTiles[i] = tile
        end
      end
      self:LayPreviewTiles(L)
      self:WatchVisibility(false)
      local samples = sampleParty()
      local first = self:ShowsPlayer() and 1 or 2
      for i, tile in ipairs(self.previewTiles) do
        local s = samples[first + i - 1]
        if s then s.unit = tile.unit end
        ns:SafeCall("GroupFrames:preview", tile.SetPreview, tile, s)
      end
    else
      for _, tile in ipairs(self.previewTiles or {}) do
        ns:SafeCall("GroupFrames:preview", tile.SetPreview, tile, nil)
      end
      self:WatchVisibility(true)
    end
    self:UpdateFade() -- preview shows the tiles at full strength
  end)
end

--------------------------------------------------------------------------
-- Lifecycle
--------------------------------------------------------------------------

function M:CreateHolder(layout, label, point)
  local holder = CreateFrame("Frame", nil, UIParent)
  holder:SetFrameStrata("LOW")
  holder:SetSize(100, 40)
  ns.Movers:Register(holder, MOVERS[layout], label, point)
  ns.Movers:SetDisabled(MOVERS[layout], layout ~= self:Layout())
  return holder
end

function M:OnEnable()
  -- the header and its visibility driver are secure: build them out of combat
  if InCombatLockdown() then ns:RunAfterCombat(function() self:OnEnable() end) return end
  self.tiles = {}
  local L = self:TileLayout()
  self.holders = {
    column = self:CreateHolder("column", "Party", self.db.point),
    row = self:CreateHolder("row", "Party row", self.db.rowPoint),
  }
  self:SizeHolder(L)
  self:CreateHeader(L)
  if self.db.hideBlizzard then self:HideBlizzard() end
  if self.CreateRaid then self:CreateRaid() end
  self:WatchFade()
  self:RegisterCallback("PREVIEW_CHANGED", "OnPreviewChanged")
  if ns.previewActive then self:OnPreviewChanged(nil, true) end
end

function M:OnSettingChanged(key)
  if key == "hideBlizzard" or key == "hideBlizzardRaid" or key == "hideRaidTools" then return end -- after /reload
  if key == "oocAlpha" or key == "raidOocAlpha" then self:WatchFade() return end
  self:ApplyLayout()
  if (key == "partyLayout" or key == "showPlayer" or key == "rowShowPlayer" or key == "previewKind"
    or key:sub(1, 4) == "raid") and ns.previewActive then
    self:OnPreviewChanged(nil, true)
  end
end
