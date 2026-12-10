local ns = Shards -- the core's namespace (this file is part of a load-on-demand pack)

-- Group Frames, raid part — docs/GROUP_FRAMES.md (Phase 4).
-- Raid tiles are compact unit frames made by the game's secure group headers.
--
-- Order ("raidArrange"):
--   group   one header per raid group ("ShardsRaid<g>Header", tiles
--           "ShardsRaid<g>HeaderUnitButton<n>"), each group kept together
--   role    one header for everyone ("ShardsRaidAllHeader"): tanks, healers,
--   class   damage dealers / class by class, filled into lines
-- Direction: across (tiles left to right, lines stack down) or down (tiles top
-- to bottom, lines side by side). Line length: groups per line (by group) or
-- tiles per line (role / class).
-- Spot (each its own Edit Mode mover): side = top left, where the mail and
-- quest windows open; grid = left middle; healer = centre, above the cast bar.
-- Tiles are bigger up to 20 players and smaller above (raid20 / raid40 sizes).
-- Secure frames: re-stacking and resizing wait for the end of combat.

local M = ns:GetModule("GroupFrames")

local MOVERS = { side = "group:raidSide", grid = "group:raid", healer = "group:raidHealer" }
local LABELS = { side = "Raid", grid = "Raid (left middle)", healer = "Raid (centre)" }
local POINT_KEYS = { side = "raidSidePoint", grid = "raidPoint", healer = "raidHealerPoint" }
local GROUPS = 8
local MAX_RAID = 40
local CLASS_ORDER = "WARRIOR,PALADIN,DRUID,PRIEST,SHAMAN,ROGUE,HUNTER,MAGE,WARLOCK"

-- defaults for keys read before the settings fill them in
local DEFAULTS = { raidLayout = "grid", raidArrange = "group", raidGroupFlow = "stacked", raidStackWrap = 8,
  raidSideWrap = 4, raidFill = "rows", raidTilesPerLine = 5 }
local function value(db, key) local v = db[key]; if v == nil then return DEFAULTS[key] end return v end

--------------------------------------------------------------------------
-- Layout
--------------------------------------------------------------------------

function M:RaidLayout()
  local l = self.db.raidLayout
  return (l == "side" or l == "healer") and l or "grid"
end

--------------------------------------------------------------------------
-- Rules: the spot decides the room. Left middle and Top left grow down and
-- right, so every arrangement works there. Centre sits in the gap between
-- the player and target frames and grows up: groups are always side by side,
-- role / class order always fills rows, and both are capped at what fits
-- across the gap. The settings page greys out what these rules override.
--------------------------------------------------------------------------

local CENTRE_WIDTH = 370 -- the gap between the player and target frames (inner edges at ±190, 5 px air)

function M:RaidAtCentre() return self:RaidLayout() == "healer" end
function M:RaidByGroup() return value(self.db, "raidArrange") == "group" end

-- by group: Stacked = each group a row, groups one under another;
-- Side by side = each group a column, groups next to each other (always at Centre)
function M:RaidSideBySide()
  return self:RaidAtCentre() or value(self.db, "raidGroupFlow") == "side"
end

-- role / class: tiles fill rows (always at Centre) or columns
function M:RaidFillColumns()
  return not self:RaidAtCentre() and value(self.db, "raidFill") == "columns"
end

-- tiles run down: groups side by side, or Fill: Columns
function M:RaidDown()
  if self:RaidByGroup() then return self:RaidSideBySide() end
  return self:RaidFillColumns()
end

-- how many tiles fit across the centre gap at this width
function M:CentreFit(L)
  L = L or self:RaidTileLayout()
  local gap = self.db.raidGap or 3
  return math.max(1, math.floor((CENTRE_WIDTH + gap) / (L.width + gap)))
end

-- groups before wrapping: per column when stacked, per row side by side
-- (side by side at Centre: no more than fit across the gap; groups are a
-- tile wide there, the group gap a little wider than the tile gap)
function M:GroupWrap(L)
  if not self:RaidSideBySide() then return math.max(1, value(self.db, "raidStackWrap")) end
  local per = math.max(1, value(self.db, "raidSideWrap"))
  if self:RaidAtCentre() then
    L = L or self:RaidTileLayout()
    local ggap = self.db.raidGroupGap or 6
    per = math.min(per, math.max(1, math.floor((CENTRE_WIDTH + ggap) / (L.width + ggap))))
  end
  return per
end

-- tiles before wrapping in the role / class block (rows at Centre: capped)
function M:TilesPerLine(L)
  local per = math.max(1, value(self.db, "raidTilesPerLine"))
  if self:RaidAtCentre() then per = math.min(per, self:CentreFit(L)) end
  return per
end

-- "20" or "40": which tile size the raid uses now (preview: the sample's size)
function M:RaidSize()
  if self.raidPreview then return self.raidPreview end
  return GetNumGroupMembers() > 20 and "40" or "20"
end

function M:GroupShown(g)
  local chips = self.db.raidGroups
  return type(chips) ~= "table" or chips["g" .. g] ~= false
end

function M:RaidTileLayout(size)
  local db = self.db
  size = size or self:RaidSize()
  local width, health = db["raid" .. size .. "Width"], db["raid" .. size .. "Health"]
  local withPower = db.raidPower ~= "none"
  local powerH = 3
  local tileH = health + (withPower and (powerH + 2) or 0)
  local nameSize = size == "40" and 10 or 11
  local highlight = db.raidHighlight or "strip"
  local L = {
    width = width, health = health,
    power = withPower and powerH or 0, powerRule = withPower and db.raidPower or nil,
    nameSize = nameSize, valueSize = math.max(9, nameSize - 1), nameInside = true, compact = true,
    nameClass = highlight ~= "none", classStrip = highlight == "strip",
    roleIcon = db.raidRoleIcons ~= false, level = false, value = db.raidValue or "none",
    range = true, dispel = true, highlightTarget = true, heals = db.raidHeals ~= false,
    debuffs = { max = db.raidDebuffs or 0, size = size == "40" and 11 or 13, filter = "HARMFUL", position = "inside" },
    tileHeight = tileH,
  }
  return self:IndicatorLayout("raidInd", true, L, size == "40" and 10 or 11)
end

-- a line of n tiles: its size along and across the line
local function lineSize(L, n, gap, down)
  if down then return L.width, L.tileHeight * n + gap * (n - 1) end
  return L.width * n + gap * (n - 1), L.tileHeight
end

-- one group (a line of five)
function M:GroupSize(L)
  return lineSize(L, 5, self.db.raidGap, self:RaidDown())
end

-- where the n-th shown group goes (0-based) inside the holder
function M:GroupOffset(slot, L)
  local gw, gh = self:GroupSize(L)
  local ggap = self.db.raidGroupGap
  local per = self:GroupWrap(L)
  if self:RaidSideBySide() then -- columns left to right, then a new row of them below
    return (slot % per) * (gw + ggap), -math.floor(slot / per) * (gh + ggap)
  end
  -- rows one under another, then a new stack to the right
  return math.floor(slot / per) * (gw + ggap), -(slot % per) * (gh + ggap)
end

-- where tile i (0-based) of the "together" block goes
function M:TileOffset(i, L)
  local gap = self.db.raidGap
  local per = self:TilesPerLine(L)
  local pos, line = i % per, math.floor(i / per)
  if self:RaidDown() then
    return line * (L.width + gap), -pos * (L.tileHeight + gap)
  end
  return pos * (L.width + gap), -line * (L.tileHeight + gap)
end

-- The holder (and its mover) fits what is shown: n groups (by group) or n
-- tiles (together). A block anchored at its bottom (centre) then sits right
-- on the cast bar with no empty space.
function M:SizeRaidHolder(L, n)
  local db = self.db
  local w, h
  if self:RaidByGroup() then
    if not n then
      n = 0
      for g = 1, GROUPS do if self:GroupShown(g) then n = n + 1 end end
    end
    n = math.max(1, n)
    local gw, gh = self:GroupSize(L)
    local per = math.min(n, self:GroupWrap(L))
    local lines = math.ceil(n / per)
    local cols, rows = lines, per -- stacked: per groups down, lines of them across
    if self:RaidSideBySide() then cols, rows = per, lines end
    w, h = gw * cols + db.raidGroupGap * (cols - 1), gh * rows + db.raidGroupGap * (rows - 1)
  else
    n = math.max(1, n or MAX_RAID)
    local per = math.min(n, self:TilesPerLine(L))
    local lines = math.ceil(n / per)
    local gap = db.raidGap
    if self:RaidDown() then
      w, h = L.width * lines + gap * (lines - 1), L.tileHeight * per + gap * (per - 1)
    else
      w, h = L.width * per + gap * (per - 1), L.tileHeight * lines + gap * (lines - 1)
    end
  end
  local holder = self.raidHolders[self:RaidLayout()]
  holder:SetSize(w, h)
  ns.Movers:UpdateSize(MOVERS[self:RaidLayout()])
end

--------------------------------------------------------------------------
-- Headers
--------------------------------------------------------------------------

local function memberCounts()
  local counts, total = {}, 0
  for i = 1, GetNumGroupMembers() do
    local _, _, subgroup = GetRaidRosterInfo(i)
    if subgroup then
      counts[subgroup] = (counts[subgroup] or 0) + 1
      total = total + 1
    end
  end
  return counts, total
end

local function shownFilter(m)
  local list = {}
  for g = 1, GROUPS do if m:GroupShown(g) then list[#list + 1] = tostring(g) end end
  return table.concat(list, ",")
end

-- one line per header (by group): within the group, tanks then healers
function M:SetGroupHeaderAttributes(header, L)
  local gap = self.db.raidGap
  header:SetAttribute("tileWidth", L.width)
  header:SetAttribute("tileHeight", L.tileHeight)
  header:SetAttribute("groupBy", "ASSIGNEDROLE")
  header:SetAttribute("groupingOrder", "TANK,HEALER,DAMAGER,NONE")
  header:SetAttribute("sortMethod", "INDEX")
  header:SetAttribute("unitsPerColumn", nil)
  header:SetAttribute("maxColumns", 1)
  -- point / offsets last: they lay the group out again
  if self:RaidDown() then
    header:SetAttribute("point", "TOP")
    header:SetAttribute("xOffset", 0)
    header:SetAttribute("yOffset", -gap)
  else
    header:SetAttribute("point", "LEFT")
    header:SetAttribute("yOffset", 0)
    header:SetAttribute("xOffset", gap)
  end
end

-- everyone in one block, sorted by role or class, filled into lines
function M:SetAllHeaderAttributes(header, L)
  local db, gap = self.db, self.db.raidGap
  local per = self:TilesPerLine(L)
  header:SetAttribute("tileWidth", L.width)
  header:SetAttribute("tileHeight", L.tileHeight)
  header:SetAttribute("groupFilter", shownFilter(self))
  if value(db, "raidArrange") == "class" then
    header:SetAttribute("groupBy", "CLASS")
    header:SetAttribute("groupingOrder", CLASS_ORDER)
  else
    header:SetAttribute("groupBy", "ASSIGNEDROLE")
    header:SetAttribute("groupingOrder", "TANK,HEALER,DAMAGER,NONE")
  end
  header:SetAttribute("sortMethod", "NAME")
  header:SetAttribute("unitsPerColumn", per)
  header:SetAttribute("maxColumns", math.ceil(MAX_RAID / per))
  header:SetAttribute("columnSpacing", gap)
  if self:RaidDown() then -- tiles down, new lines to the right
    header:SetAttribute("columnAnchorPoint", "LEFT")
    header:SetAttribute("point", "TOP")
    header:SetAttribute("xOffset", 0)
    header:SetAttribute("yOffset", -gap)
  else -- tiles across, new lines below
    header:SetAttribute("columnAnchorPoint", "TOP")
    header:SetAttribute("point", "LEFT")
    header:SetAttribute("yOffset", 0)
    header:SetAttribute("xOffset", gap)
  end
end

-- Place the headers in the active holder and fit it (out of combat).
function M:StackRaid()
  local L = self:RaidTileLayout()
  local holder = self.raidHolders[self:RaidLayout()]
  local counts, total = memberCounts()
  local slot = 0
  for g = 1, GROUPS do
    local header = self.raidHeaders[g]
    header:SetParent(holder)
    header:ClearAllPoints()
    local keep = self:GroupShown(g) and (not self.db.raidHideEmpty or (counts[g] or 0) > 0)
    if keep then
      header:SetPoint("TOPLEFT", holder, "TOPLEFT", self:GroupOffset(slot, L))
      slot = slot + 1
    else
      header:SetPoint("TOPLEFT", holder, "TOPLEFT") -- out of the way; hidden or empty
    end
  end
  self.raidAll:SetParent(holder)
  self.raidAll:ClearAllPoints()
  self.raidAll:SetPoint("TOPLEFT", holder, "TOPLEFT")
  -- fit the block to what is there (preview: the sample)
  if self.raidPreview then
    local n = tonumber(self.raidPreview)
    self:SizeRaidHolder(L, self:RaidByGroup() and n / 5 or n)
  elseif IsInRaid() then
    self:SizeRaidHolder(L, self:RaidByGroup() and slot or total)
  else
    self:SizeRaidHolder(L)
  end
end

-- Only the headers of the chosen order show, each by itself in a raid.
function M:WatchRaidVisibility(on)
  local byGroup = self:RaidByGroup()
  for g = 1, GROUPS do
    local header = self.raidHeaders[g]
    if on and byGroup and self:GroupShown(g) then
      RegisterAttributeDriver(header, "state-visibility", "[group:raid] show; hide")
    else
      UnregisterAttributeDriver(header, "state-visibility")
      header:Hide()
    end
  end
  if on and not byGroup then
    RegisterAttributeDriver(self.raidAll, "state-visibility", "[group:raid] show; hide")
  else
    UnregisterAttributeDriver(self.raidAll, "state-visibility")
    self.raidAll:Hide()
  end
end

function M:NewRaidHeader(name, parent, L)
  local header = CreateFrame("Frame", name, parent, self.HEADER_TEMPLATE)
  header:SetAttribute("_onshow", self.HEADER_ONSHOW)
  header:SetAttribute("template", "SecureUnitButtonTemplate")
  header:SetAttribute("templateType", "Button")
  header:SetAttribute("showRaid", true)
  header:SetAttribute("showParty", false)
  header:SetAttribute("showPlayer", true)
  header:SetAttribute("initialConfigFunction", self.TILE_INIT)
  header.InitTile = function(_, tileName)
    local tile = tileName and _G[tileName]
    if not tile or tile.grouped then return end
    ns:SafeCall("GroupFrames:InitRaidTile", function()
      ns.UnitFrame:AttachToHeader(tile, self:RaidTileLayout())
      ns:RunAfterCombat(function() tile:RegisterForClicks("AnyUp") end)
      table.insert(self.raidTiles, tile)
    end)
  end
  return header
end

function M:CreateRaid()
  self.raidTiles = {}
  self.raidHeaders = {}
  self.raidHolders = {}
  for layout, key in pairs(MOVERS) do
    local holder = CreateFrame("Frame", nil, UIParent)
    holder:SetFrameStrata("LOW")
    holder:SetSize(100, 40)
    ns.Movers:Register(holder, key, LABELS[layout], self.db[POINT_KEYS[layout]])
    ns.Movers:SetDisabled(key, layout ~= self:RaidLayout())
    self.raidHolders[layout] = holder
  end

  self.raidSize = self:RaidSize()
  local L = self:RaidTileLayout()
  local parent = self.raidHolders[self:RaidLayout()]
  for g = 1, GROUPS do
    local header = self:NewRaidHeader("ShardsRaid" .. g .. "Header", parent, L)
    header:SetAttribute("groupFilter", tostring(g))
    self:SetGroupHeaderAttributes(header, L)
    self.raidHeaders[g] = header
  end
  self.raidAll = self:NewRaidHeader("ShardsRaidAllHeader", parent, L)
  self:SetAllHeaderAttributes(self.raidAll, L)

  self:StackRaid()
  self:WatchRaidVisibility(true)

  if self.db.hideBlizzardRaid then self:HideBlizzardRaid() end
  if self.db.hideRaidTools then self:HideRaidTools() end

  -- roster changes: re-stack and switch between 20 / 40 sizes, after combat
  self:RegisterEvent("GROUP_ROSTER_UPDATE", function()
    if self.rosterQueued then return end
    self.rosterQueued = true
    C_Timer.After(0.3, function()
      self.rosterQueued = nil
      ns:RunAfterCombat(function()
        if self:RaidSize() ~= self.raidSize then self:ApplyRaid() else self:StackRaid() end
      end)
    end)
  end)
end

-- Re-lay raid tiles and headers after a settings change or a 20 / 40 switch.
function M:ApplyRaid()
  if not self.raidHeaders then return end
  ns:RunAfterCombat(function()
    self.raidSize = self:RaidSize()
    local L = self:RaidTileLayout()
    for _, tile in ipairs(self.raidTiles) do
      tile:SetSize(L.width, L.tileHeight)
      ns:SafeCall("GroupFrames:raidTile", tile.SetLayout, tile, self:RaidTileLayout())
    end
    for _, header in ipairs(self.raidHeaders) do self:SetGroupHeaderAttributes(header, L) end
    self:SetAllHeaderAttributes(self.raidAll, L)
    for layout, key in pairs(MOVERS) do ns.Movers:SetDisabled(key, layout ~= self:RaidLayout()) end
    self:StackRaid()
    if self.raidPreview then
      self:LayRaidPreview(L)
    else
      self:WatchRaidVisibility(true) -- order or groups shown may have changed
    end
  end)
end

--------------------------------------------------------------------------
-- Blizzard's raid frames and raid tools
--------------------------------------------------------------------------

local function park(names)
  local parking = CreateFrame("Frame")
  parking:Hide()
  for _, name in ipairs(names) do
    local frame = _G[name]
    if frame then
      frame:UnregisterAllEvents()
      frame:Hide()
      frame:SetParent(parking)
    end
  end
end

function M:HideBlizzardRaid() park({ "CompactRaidFrameContainer" }) end
function M:HideRaidTools() park({ "CompactRaidFrameManager" }) end

--------------------------------------------------------------------------
-- Preview: a sample raid of 20 or 40 ("Preview shows: Raid 20 / Raid 40"),
-- laid out like the real thing (by group, or sorted by role / class)
--------------------------------------------------------------------------

local SAMPLE = {
  { "Brannoc", "WARRIOR", "TANK" }, { "Elaria", "PRIEST", "HEALER" }, { "Sylvi", "HUNTER" }, { "Morwen", "WARLOCK" },
  { "Kael", "MAGE" }, { "Thorne", "WARRIOR", "TANK" }, { "Liora", "DRUID", "HEALER" }, { "Vex", "ROGUE" },
  { "Arden", "PALADIN", "HEALER" }, { "Nyra", "MAGE" }, { "Gorm", "WARRIOR" }, { "Isolde", "PRIEST", "HEALER" },
  { "Fenn", "HUNTER" }, { "Rusk", "ROGUE" }, { "Calla", "WARLOCK" }, { "Dain", "SHAMAN", "HEALER" },
  { "Ember", "MAGE" }, { "Hollis", "DRUID" }, { "Juno", "ROGUE" }, { "Pell", "WARRIOR" },
  { "Orrin", "WARRIOR", "TANK" }, { "Saela", "PRIEST", "HEALER" }, { "Bram", "HUNTER" }, { "Tess", "MAGE" },
  { "Wynn", "WARLOCK" }, { "Corin", "PALADIN", "HEALER" }, { "Ilsa", "ROGUE" }, { "Marek", "WARRIOR" },
  { "Neve", "DRUID", "HEALER" }, { "Quill", "MAGE" }, { "Rhea", "PRIEST", "HEALER" }, { "Soren", "HUNTER" },
  { "Talia", "WARLOCK" }, { "Ulric", "WARRIOR" }, { "Vela", "ROGUE" }, { "Yorick", "SHAMAN", "HEALER" },
  { "Zara", "MAGE" }, { "Aldo", "ROGUE" }, { "Brisa", "HUNTER" }, { "Cade", "WARRIOR" },
}

local ROLE_RANK = { TANK = 1, HEALER = 2 }
local CLASS_RANK = {}
do local i = 0; for c in CLASS_ORDER:gmatch("[^,]+") do i = i + 1; CLASS_RANK[c] = i end end

local function sampleRaid(n, arrange)
  local list = {}
  for i = 1, n do
    local s = SAMPLE[i]
    local max = s[3] == "TANK" and 8800 or 4400
    local mana = s[2] ~= "WARRIOR" and s[2] ~= "ROGUE"
    list[i] = {
      name = s[1], isPlayer = true, class = s[2], role = s[3],
      health = math.floor(max * (0.35 + ((i * 37) % 65) / 100)), healthMax = max,
      powerToken = mana and "MANA" or (s[2] == "ROGUE" and "ENERGY" or "RAGE"),
      power = mana and 3000 or 60, powerMax = mana and 4000 or 100,
      outOfRange = i == 13 or i == 31, dead = i == 19, dispel = i == 5 or i == 27,
      healTotal = i == 1 and 2400 or nil, healMine = i == 1 and 1600 or nil,
      threat = i == 1 and 3 or nil, mark = i == 1 and 8 or (i == 6 and 1 or nil),
      leader = i == 2 or nil, assist = i == 9 or nil, afk = i == 24 or nil, res = i == 19 or nil,
    }
    if i == 1 or i == 6 then
      list[i].buffs = { { icon = "Interface\\Icons\\Spell_Holy_Renew", name = "Renew", duration = 15,
        expirationTime = GetTime() + 9, mine = true } }
    end
    if i == 19 then list[i].health = 0 end
  end
  -- the "together" orders sort like the header does (then by name)
  if arrange == "role" then
    table.sort(list, function(a, b)
      local ra, rb = ROLE_RANK[a.role or ""] or 3, ROLE_RANK[b.role or ""] or 3
      if ra ~= rb then return ra < rb end
      return a.name < b.name
    end)
  elseif arrange == "class" then
    table.sort(list, function(a, b)
      local ca, cb = CLASS_RANK[a.class] or 99, CLASS_RANK[b.class] or 99
      if ca ~= cb then return ca < cb end
      return a.name < b.name
    end)
  end
  return list
end

function M:LayRaidPreview(L)
  local holder = self.raidHolders[self:RaidLayout()]
  local gap = self.db.raidGap
  local byGroup = self:RaidByGroup()
  for i, tile in ipairs(self.raidPreviewTiles or {}) do
    local x, y
    if byGroup then -- tile i: member (i-1) % 5 of group (i-1) / 5
      local group, member = math.floor((i - 1) / 5), (i - 1) % 5
      x, y = self:GroupOffset(group, L)
      if self:RaidDown() then y = y - member * (L.tileHeight + gap) else x = x + member * (L.width + gap) end
    else
      x, y = self:TileOffset(i - 1, L)
    end
    tile:SetParent(holder)
    tile:SetSize(L.width, L.tileHeight)
    tile:ClearAllPoints()
    tile:SetPoint("TOPLEFT", holder, "TOPLEFT", x, y)
  end
end

-- size: "20", "40" or nil (off)
function M:PreviewRaid(size)
  if not self.raidHeaders then return end
  ns:RunAfterCombat(function()
    self.raidPreview = size
    local L = self:RaidTileLayout()
    if size then
      local n = tonumber(size)
      self.raidPreviewTiles = self.raidPreviewTiles or {}
      for i = #self.raidPreviewTiles + 1, n do
        self.raidPreviewTiles[i] = ns.UnitFrame:CreatePreviewTile("raid" .. i, L, self.raidHolders[self:RaidLayout()])
      end
      self:WatchRaidVisibility(false)
      self:SizeRaidHolder(L, self:RaidByGroup() and n / 5 or n)
      self:LayRaidPreview(L)
      local samples = sampleRaid(n, value(self.db, "raidArrange"))
      for i, tile in ipairs(self.raidPreviewTiles) do
        ns:SafeCall("GroupFrames:raidPreview", tile.SetLayout, tile, self:RaidTileLayout())
        local s = samples[i] -- nil past the sample's size: that tile hides
        if s then s.unit = tile.unit end
        ns:SafeCall("GroupFrames:raidPreview", tile.SetPreview, tile, s)
      end
    else
      for _, tile in ipairs(self.raidPreviewTiles or {}) do
        ns:SafeCall("GroupFrames:raidPreview", tile.SetPreview, tile, nil)
      end
      self:ApplyRaid() -- back to the live raid's size and order
    end
  end)
end
