local ns = Shards -- the core's namespace (this file is part of a load-on-demand pack)

-- Inspect: another player's character, in the look of our own character window
-- (Character/Character.lua draws the slots, the model and the side pane for both).
-- Blizzard's InspectFrame stays: the game asks for the player's data, opens the window
-- when it is there and closes it when the target changes. Our window covers it whole:
--
--   rail        Character · Talents · Honor · Guild (when they have one). Only our page
--               changes: Blizzard's stays on its Character page, unseen
--   header      name, level, race, class, guild; their talent trees with the points in each
--   slots       as in the character window; click: their item against yours
--   side pane   Gear: what their items add up to, beside yours
--   talents     the trees side by side, what isn't taken dimmed
--   footer      item level, theirs and yours
--
-- What the game gives of an inspected player: items, talents, honor, guild. No stats
-- (UnitStat and the like answer for you and your pet only).

local Theme, Kit, Skin = ns.Theme, ns.Kit, ns.Skin
local Plain = ns.Compat.Plain
local D, C = ns.CharacterData, ns.CharacterUI
local call = D.call
local U, SIZE = C.util, C.C
local paint, textColor, fs = U.paint, U.textColor, U.fs

local V = { pane = "gear", mode = "char" }
V.words = {
  model = C.words.model,
  slot = "Click: against yours",
}

-- drawn by the character window's code
for _, name in ipairs({ "SlotFrame", "BuildDoll", "BuildModel", "SetModelUnit", "NudgeModel", "BuildPaneTabs",
  "BuildPaneBody", "PaintTabs", "LayPane", "Spacer", "SwapHead", "WornCard", "FillNames", "BuildBigPage", "Cover", "Uncover" }) do
  V[name] = C[name]
end

local function win() return _G.InspectFrame end

function V:Unit()
  local unit = win() and win().unit
  return unit and UnitExists(unit) and unit or nil
end

--------------------------------------------------------------------------
-- What they have
--------------------------------------------------------------------------

local GEAR_SLOTS = { 1, 2, 3, 5, 6, 7, 8, 9, 10, 11, 12, 13, 14, 15, 16, 17, 18 }

local function gearTotals(unit)
  local links = {}
  for _, id in ipairs(GEAR_SLOTS) do links[#links + 1] = Plain(GetInventoryItemLink(unit, id)) end
  return ns.Gear:Totals(links)
end

-- Their talent trees: { name, icon, points, talents = { { node, x, y, rank, max, entry, spell,
-- icon, name, edges } } }, nil while the game has none. Kept until the game sends this player's
-- data again: another request (Inspect Talents on somebody else) replaces what C_Traits answers.
local INSPECT_CONFIG = Constants.TraitConsts.INSPECT_TRAIT_CONFIG_ID

local function readTalents()
  if not C_Traits.HasValidInspectData() then return nil end
  local config = call(C_Traits.GetConfigInfo, INSPECT_CONFIG)
  local treeID = config and config.treeIDs and config.treeIDs[1]
  if not treeID then return nil end
  local trees, byGroup = {}, {}
  for _, g in ipairs(call(C_Traits.GetGroupDisplayInfoByTreeID, treeID) or {}) do
    local tree = { name = g.displayName, icon = g.icon, points = 0, talents = {} }
    trees[#trees + 1], byGroup[g.groupID] = tree, tree
  end
  for _, nodeID in ipairs(call(C_Traits.GetTreeNodes, treeID) or {}) do
    local node = call(C_Traits.GetNodeInfo, INSPECT_CONFIG, nodeID)
    if node and (node.isVisible or node.ranksPurchased > 0) then
      local tree
      for _, id in ipairs(node.groupIDs) do tree = tree or byGroup[id] end
      local entryID = node.activeEntry and node.activeEntry.entryID or node.entryIDs[1]
      local entry = tree and entryID and call(C_Traits.GetEntryInfo, INSPECT_CONFIG, entryID)
      local def = entry and entry.definitionID and call(C_Traits.GetDefinitionInfo, entry.definitionID)
      if def then
        tree.points = tree.points + node.ranksPurchased
        table.insert(tree.talents, { node = nodeID, x = node.posX, y = node.posY, rank = node.ranksPurchased, max = node.maxRanks,
          entry = entryID, spell = def.spellID, icon = def.overrideIcon, name = def.overrideName, edges = node.visibleEdges })
      end
    end
  end
  -- as in the tree: row by row
  for _, tree in ipairs(trees) do
    table.sort(tree.talents, function(a, b)
      if a.y ~= b.y then return a.y < b.y end
      return a.x < b.x
    end)
  end
  return #trees > 0 and trees or nil
end

function V:Talents()
  if not self.talents then self.talents = readTalents() end
  return self.talents
end

--------------------------------------------------------------------------
-- Slots
--------------------------------------------------------------------------

local function paintSlot(b) U.paintSlot(b, b.slot ~= nil and V.selected == b.slot.id) end

function V:SlotButton(parent, side, width)
  local b = self:SlotFrame(parent, side, width)
  Theme:Paint(b, paintSlot)
  b:SetScript("OnEnter", function(self) self.hover = true; paintSlot(self); V:SlotTooltip(self) end)
  b:SetScript("OnLeave", function(self) self.hover = false; paintSlot(self); GameTooltip:Hide() end)
  b:SetScript("OnClick", function(self, button)
    local link = self.worn and self.worn.link
    if button == "LeftButton" and link and (IsShiftKeyDown() or IsControlKeyDown()) then
      HandleModifiedItemClick(link)
      return
    end
    V:Select(V.selected ~= self.slot.id and self.slot.id or nil)
  end)
  return b
end

function V:TipOwner(b) GameTooltip:SetOwner(b, b.side == "r" and "ANCHOR_LEFT" or "ANCHOR_RIGHT") end

-- the tooltip's last line
function V:TipHint()
  local r, g, b = Theme:Color("textMuted")
  GameTooltip:AddLine(self.words.slot, r, g, b, true)
end

function V:SlotTooltip(b)
  local unit = self:Unit()
  if not unit then return end
  self:TipOwner(b)
  if not (b.worn and call(GameTooltip.SetInventoryItem, GameTooltip, unit, b.slot.id)) then
    GameTooltip:SetText(b.slot.label, Theme:Color("text"))
  end
  self:TipHint(b)
  GameTooltip:Show()
end

function V:FillSlot(b, unit, class)
  b.slot = D:Slot(b.slot.name, class)
  local s = b.slot
  local w = D:Worn(s.id, unit)
  b.worn = w
  b.icon:SetItem((w and w.icon) or s.empty, w and w.quality)
  b.icon.icon:SetDesaturated(not w)
  b.icon.icon:SetAlpha(w and 1 or 0.45)
  if w then
    b.name:SetText(w.name or (w.link and w.link:match("%[(.-)%]")) or s.label)
    b.name:SetTextColor(U.qualityColor(w.quality))
    b.sub:SetText(U.itemLine(w))
  else
    b.name:SetText(s.label)
    textColor(b.name, "textMuted")
    b.sub:SetText(s.id == 17 and U.twoHanderWorn(unit) and "Two-hander equipped" or "Empty")
  end
  textColor(b.sub, "textMuted")
  paintSlot(b)
end

function V:Select(id)
  self.selected = id
  self:FitWidth()
  self:FillPane()
  for _, b in ipairs(self.ui.slots) do paintSlot(b) end
end

--------------------------------------------------------------------------
-- The side pane
--------------------------------------------------------------------------

function V:BuildPane(pane)
  self:BuildPaneTabs(pane, { { "gear", "Gear" } })
  self:BuildPaneBody(pane)
end

function V:Help(text)
  self.ui.pane.help:SetText(text or "What the items add up to, theirs and yours. Base stats, talents and buffs aren't in it: "
    .. "the game doesn't tell them of other players.")
end

function V:FillPane()
  local unit = self:Unit()
  if not unit then return end
  local swap = self.selected ~= nil
  self:LayPane(swap, not swap, function(take, place, label)
    if swap then self:FillCompare(take, place, label, unit)
    else self:FillGear(take, place, label, unit) end
  end)
end

local ATTRS = { { "STR", "STRENGTH" }, { "AGI", "AGILITY" }, { "STA", "STAMINA" }, { "INT", "INTELLECT" }, { "SPI", "SPIRIT" } }
local GROUPS = {
  { "Attack", { { "ATTACK_POWER", "Attack power" }, { "RANGED_ATTACK_POWER", "Ranged attack power" }, { "CRIT", "Crit" }, { "HIT", "Hit" } } },
  { "Spells", { { "SPELL_POWER", "Spell damage" }, { "HEALING", "Healing" }, { "SPELL_CRIT", "Spell crit" }, { "SPELL_HIT", "Spell hit" },
    { "MANA_REGEN", "Mana regen" } } },
  { "Defense", { { "ARMOR", "Armor" }, { "DEFENSE", "Defense" }, { "DODGE", "Dodge" }, { "PARRY", "Parry" }, { "BLOCK", "Block" },
    { "BLOCK_VALUE", "Block value" } } },
}

local function number(n)
  n = n or 0
  return n % 1 > 0.001 and string.format("%.1f", n) or U.group(n)
end

local function versus(theirs, yours)
  return number(theirs) .. Theme:Escape("textMuted") .. "   yours " .. number(yours) .. "|r"
end

function V:FillGear(take, place, label, unit)
  local child = self.ui.pane.child
  local theirs, yours = gearTotals(unit), gearTotals("player")
  label("Attributes from gear", 0)
  local cells = {}
  for i, a in ipairs(ATTRS) do
    local c = take("attrs")
    c.k:SetText(a[1])
    c.v:SetText(number(theirs[a[2]]))
    textColor(c.v, "text")
    c:SetAlpha(theirs[a[2]] and 1 or 0.55)
    c.name = _G["SPELL_STAT" .. i .. "_NAME"] or a[1]
    c.hint = "Yours: " .. number(yours[a[2]])
    c:ClearAllPoints()
    c:SetPoint("TOPLEFT", child, "TOPLEFT", (i - 1) * (c:GetWidth() + 2), -18)
    c:Show()
    cells[i] = c
  end
  place(self:Spacer(), 40, 4, 0, 1) -- step over the cells
  for _, g in ipairs(GROUPS) do
    local first = true
    for _, s in ipairs(g[2]) do
      local a, b = theirs[s[1]], yours[s[1]]
      if a or b then
        if first then label(g[1], 10) end
        local row = take("rows")
        row.k:SetText(s[2])
        row.v:SetText(versus(a, b))
        textColor(row.v, "text")
        row.help = nil
        place(row, 22, first and 4 or 2)
        first = false
      end
    end
  end
end

local NO_STATS = { [4] = true, [19] = true } -- shirt, tabard

-- their item for you: Item comparison's verdict in a word, and what changes
local function forYou(theirs, mine, id)
  if not (theirs and theirs.link) or NO_STATS[id] then return nil end
  if mine and mine.link == theirs.link then return "You wear the same one" end
  local r = ns.Gear:EvaluateSlot(theirs.link, id)
  if not r then return nil end
  local word, key = ns.Gear:Word(r)
  local why = (r.newSlot or r.verdict == "no" or r.forced) and r.reason or ns.Gear:DiffText(r)
  return Theme:Escape(key) .. "For you: " .. word:lower() .. "|r" .. (why and why ~= "" and "\n" .. why or "")
end

function V:FillCompare(take, place, label, unit)
  local id = self.selected
  local slot
  for _, b in ipairs(self.ui.slots) do if b.slot.id == id then slot = b.slot end end
  local theirs, mine = D:Worn(id, unit), D:Worn(id)
  self:SwapHead(take, place, slot, "")
  label("Theirs", 14)
  self:WornCard(take("cards"), place, slot, theirs, forYou(theirs, mine, id))
  label("Yours", 14)
  self:WornCard(take("cards"), place, slot, mine)
end

--------------------------------------------------------------------------
-- Talents: the trees side by side, as in the game's own window
--------------------------------------------------------------------------

local TREE_HEAD, TREE_PAD, STEP_MAX, TALENT = 48, 12, 66, 38

-- "3 / 5" and what it does: the ranks they have, or the first one
function V:TalentTooltip(b)
  local t = b.talent
  if not t then return end
  self:TipOwner(b)
  local name = t.name or (t.spell and C_Spell.GetSpellName(t.spell)) or "?"
  GameTooltip:SetText(name, Theme:Color("text"))
  local r, g, bl = Theme:Color("textMuted")
  GameTooltip:AddLine(t.rank > 0 and ("Rank " .. t.rank .. " / " .. t.max) or ("Not taken · " .. t.max .. (t.max > 1 and " ranks" or " rank")), r, g, bl)
  local data = call(C_TooltipInfo.GetTraitEntry, t.entry, math.max(1, t.rank))
  for _, line in ipairs(data and data.lines or {}) do
    if Plain(line.leftText) ~= name then
      local c = line.leftColor
      GameTooltip:AddLine(line.leftText, c and c.r, c and c.g, c and c.b, true)
    end
  end
  GameTooltip:Show()
end

local function paintTalent(b)
  local t = b.talent
  if not t then return end
  local taken = t.rank > 0
  b.slot.icon:SetDesaturated(not taken)
  b.slot.icon:SetAlpha(taken and 1 or b.hover and 0.6 or 0.3)
  paint(b.badge, "void")
  textColor(b.rank, t.rank >= t.max and "success" or "text")
end

function V:TalentButton(col)
  local b = CreateFrame("Button", nil, col)
  b:SetSize(TALENT, TALENT)
  b.padInfo = true
  b.slot = Kit:ItemSlot(b, TALENT)
  b.slot:SetPoint("CENTER")
  local over = CreateFrame("Frame", nil, b.slot)
  over:SetAllPoints()
  b.rank = fs(over, 11, "semibold", "CENTER")
  b.rank:SetPoint("BOTTOMRIGHT", 3, -3)
  b.badge = over:CreateTexture(nil, "BACKGROUND")
  b.badge:SetPoint("TOPLEFT", b.rank, "TOPLEFT", -3, 2)
  b.badge:SetPoint("BOTTOMRIGHT", b.rank, "BOTTOMRIGHT", 3, -2)
  Theme:Paint(b, paintTalent)
  b:SetScript("OnEnter", function(self) self.hover = true; paintTalent(self); V:TalentTooltip(self) end)
  b:SetScript("OnLeave", function(self) self.hover = false; paintTalent(self); GameTooltip:Hide() end)
  b:SetScript("OnClick", function(self)
    local link = IsShiftKeyDown() and self.talent.spell and C_Spell.GetSpellLink(self.talent.spell)
    if link then HandleModifiedItemClick(link) end
  end)
  return b
end

function V:BuildTalents(ui)
  local body = U.newBody(ui)
  body.cols = {}
  body.none = fs(body, 12, "medium", "CENTER")
  body.none:SetPoint("CENTER")
  body.none:SetText("The game sent no talents for this player.")
  textColor(body.none, "textMuted")
  return body
end

function V:TalentColumn(i, count)
  local body = self.ui.bodies.talents
  local col = body.cols[i]
  if not col then
    col = CreateFrame("Frame", nil, body)
    col.icon = Kit:ItemSlot(col, 24)
    col.icon:SetPoint("TOPLEFT", 16, -12)
    col.points = fs(col, 17, "heading", "RIGHT")
    col.points:SetPoint("RIGHT", col, "TOPRIGHT", -16, -24)
    col.name = fs(col, 13, "semibold")
    col.name:SetPoint("LEFT", col.icon, "RIGHT", 10, 0)
    col.name:SetPoint("RIGHT", col.points, "LEFT", -8, 0)
    if i > 1 then
      local edge = Kit:Divider(col)
      edge:SetWidth(1)
      edge:ClearAllPoints()
      edge:SetPoint("TOPLEFT"); edge:SetPoint("BOTTOMLEFT")
    end
    col.buttons, col.lines = {}, {}
    body.cols[i] = col
  end
  local w = (SIZE.W - SIZE.RAIL_W) / count
  col:SetSize(w, SIZE.H - SIZE.TITLE_H - SIZE.HEAD_H - SIZE.FOOT_H)
  col:ClearAllPoints()
  col:SetPoint("TOPLEFT", (i - 1) * w, 0)
  col:Show()
  return col
end

-- lit when the talent it leads to is taken
local function paintLink(t) paint(t, t.on and "textSecondary" or "textMuted", t.on and 1 or 0.3) end

-- a talent another one needs: along its row, then down to that one (under the icons)
local function drawLink(col, n, x1, y1, x2, y2, on)
  local function line()
    n = n + 1
    local t = col.lines[n]
    if not t then t = Theme:Paint(col:CreateTexture(nil, "ARTWORK"), paintLink); col.lines[n] = t end
    t.on = on
    paintLink(t)
    t:ClearAllPoints()
    t:Show()
    return t
  end
  if x1 ~= x2 then
    local t = line()
    t:SetSize(math.abs(x2 - x1) + 2, 2)
    t:SetPoint("CENTER", col, "TOPLEFT", (x1 + x2) / 2, -y1)
  end
  if y1 ~= y2 then
    local t = line()
    t:SetSize(2, math.abs(y2 - y1))
    t:SetPoint("CENTER", col, "TOPLEFT", x2, -(y1 + y2) / 2)
  end
  return n
end

-- the game's coordinates as columns and rows: the smallest distance between two is one step
local function gridStep(trees, key)
  local step
  for _, tree in ipairs(trees) do
    local at = {}
    for _, t in ipairs(tree.talents) do at[#at + 1] = t[key] end
    table.sort(at)
    for i = 2, #at do
      local d = at[i] - at[i - 1]
      if d > 100 and (not step or d < step) then step = d end
    end
  end
  return step or 1
end

function V:FillTalents()
  local body = self.ui.bodies.talents
  local trees = self:Talents() or {}
  body.none:SetShown(#trees == 0)
  for i = #trees + 1, #body.cols do body.cols[i]:Hide() end
  local stepX, stepY = gridStep(trees, "x"), gridStep(trees, "y")
  -- one top and one row height for all of them, so that the tiers line up
  local top, rows, cols = nil, 0, 0
  for _, tree in ipairs(trees) do
    tree.left = nil
    for _, t in ipairs(tree.talents) do
      top = math.min(top or t.y, t.y)
      tree.left = math.min(tree.left or t.x, t.x)
    end
  end
  for _, tree in ipairs(trees) do
    tree.last = 0
    for _, t in ipairs(tree.talents) do
      t.col, t.row = math.floor((t.x - tree.left) / stepX + 0.5), math.floor((t.y - top) / stepY + 0.5)
      tree.last = math.max(tree.last, t.col)
      rows, cols = math.max(rows, t.row + 1), math.max(cols, t.col + 1)
    end
  end
  local total = 0
  for i, tree in ipairs(trees) do
    total = total + tree.points
    local col = self:TalentColumn(i, #trees)
    col.icon:SetItem(tree.icon)
    col.name:SetText(tree.name)
    col.points:SetText(tree.points)
    textColor(col.points, tree.points > 0 and "text" or "textMuted")
    local w, h = col:GetSize()
    local dx = math.min(STEP_MAX, (w - 2 * TREE_PAD) / math.max(1, cols))
    local dy = math.min(STEP_MAX, (h - TREE_HEAD - TREE_PAD) / math.max(1, rows))
    local scale = math.min(1, (math.min(dx, dy) - 8) / TALENT)
    local x0 = w / 2 - tree.last * dx / 2
    local at = {}
    for n, t in ipairs(tree.talents) do
      local b = col.buttons[n]
      if not b then b = self:TalentButton(col); col.buttons[n] = b end
      t.px, t.py = x0 + t.col * dx, TREE_HEAD + (t.row + 0.5) * dy
      at[t.node] = t
      b.talent, b.side = t, i == #trees and "r" or "l"
      b:SetScale(scale)
      b:ClearAllPoints()
      b:SetPoint("CENTER", col, "TOPLEFT", t.px / scale, -t.py / scale)
      b.slot:SetItem(t.icon or (t.spell and C_Spell.GetSpellTexture(t.spell)))
      b.rank:SetText(t.rank .. "/" .. t.max)
      b.rank:SetShown(t.rank > 0)
      b.badge:SetShown(t.rank > 0)
      paintTalent(b)
      b:Show()
    end
    for n = #tree.talents + 1, #col.buttons do col.buttons[n]:Hide() end
    local lines = 0
    for _, t in ipairs(tree.talents) do
      for _, edge in ipairs(t.edges) do
        local to = at[edge.targetNode]
        if to then lines = drawLink(col, lines, t.px, t.py, to.px, to.py, to.rank > 0) end
      end
    end
    for n = lines + 1, #col.lines do col.lines[n]:Hide() end
  end
  body.foot.left:SetText(#trees > 0 and ("Points spent " .. Theme:Escape("text") .. total .. "|r") or "")
end

--------------------------------------------------------------------------
-- Honor and guild
--------------------------------------------------------------------------

-- (as Blizzard's page names it: PVP_RANK_5_1 is the Alliance's first rank)
local function rankName(unit, rank)
  if rank <= 0 then return PVP_RANK_0_NAME end
  local side = UnitFactionGroup(unit) == "Alliance" and "_1" or "_0"
  return GetText("PVP_RANK_" .. (Enum.PvPRanks.Rank_1 + rank - 1) .. side, Plain(UnitSex(unit)))
end

function V:FillHonor(unit)
  local col = self.ui.bodies.honor.col
  local today, _, _, _, lifetime, _, rank, points, nextAt = GetInspectHonorData()
  rank, points, nextAt = Plain(rank) or 0, Plain(points) or 0, Plain(nextAt) or 0
  col.total:SetText(U.group(lifetime))
  col.dishonor:SetText("Lifetime")
  col.days[1].kills:SetText(U.group(today))
  col.days[1].unit:SetText("kills")
  local d = col.days[2]
  d.kills:SetText(rank > 0 and rank or "–")
  d.unit:SetText(rankName(unit, rank) or "")
  d.honor:SetText(nextAt > 0 and (U.group(points) .. " / " .. U.group(nextAt)) or "")
end

function V:FillGuild(unit)
  local body = self.ui.bodies.guild
  local col = body.col
  local _, members, name = call(C_PaperDollInfo.GetInspectGuildInfo, unit)
  local _, faction = UnitFactionGroup(unit)
  local _, rank = GetGuildInfo(unit)
  col.total:SetText(name or "")
  col.dishonor:SetText(Plain(faction) or "")
  col.days[1].kills:SetText(U.group(members))
  col.days[2].kills:SetText(Plain(rank) or "–")
end

local function guildOf(unit)
  local _, _, name = call(C_PaperDollInfo.GetInspectGuildInfo, unit)
  name = Plain(name)
  return name ~= nil and name ~= ""
end

--------------------------------------------------------------------------
-- The window
--------------------------------------------------------------------------

local MODES = {
  { "char", "mi-character", CHARACTER or "Character" },
  { "talents", "mi-talents", TALENTS or "Talents" },
  { "honor", "mi-pvp", HONOR or "Honor" },
  { "guild", "mi-guild", GUILD or "Guild", guildOf },
}

function V:BuildRail(ui)
  local rail = CreateFrame("Frame", nil, ui)
  rail:SetPoint("TOPLEFT")
  rail:SetPoint("BOTTOMLEFT")
  rail:SetWidth(SIZE.RAIL_W)
  rail.bg = rail:CreateTexture(nil, "BACKGROUND")
  rail.bg:SetAllPoints()
  Theme:Paint(rail.bg, function(t) paint(t, "rail") end)
  local edge = Kit:Divider(rail)
  edge:SetWidth(1)
  edge:ClearAllPoints()
  edge:SetPoint("TOPRIGHT"); edge:SetPoint("BOTTOMRIGHT")
  rail.buttons = {}
  for _, m in ipairs(MODES) do
    local b = Kit:IconButton(rail, m[2], m[3], nil, function() V:SetMode(m[1]) end, 36)
    b.mode, b.label, b.visible = m[1], m[3], m[4]
    table.insert(rail.buttons, b)
  end
  ui.rail = rail
end

function V:LayoutRail(unit)
  local y = -40
  for _, b in ipairs(self.ui.rail.buttons) do
    local show = not b.visible or b.visible(unit)
    b:SetShown(show)
    Kit:SetActive(b, b.mode == self.mode)
    if b.mode == self.mode then self.ui.title:SetText(b.label) end
    if show then
      b:ClearAllPoints()
      b:SetPoint("TOP", self.ui.rail, "TOP", 0, y)
      y = y - 40
    end
  end
  return y -- (under the last tab)
end

function V:BuildHeader(ui)
  local h = CreateFrame("Frame", nil, ui)
  h:SetPoint("TOPLEFT", SIZE.RAIL_W, -SIZE.TITLE_H)
  h:SetPoint("TOPRIGHT", 0, -SIZE.TITLE_H)
  h:SetHeight(SIZE.HEAD_H)
  local top = Kit:Divider(h); top:SetPoint("TOPLEFT"); top:SetPoint("TOPRIGHT")
  local bottom = Kit:Divider(h); bottom:SetPoint("BOTTOMLEFT"); bottom:SetPoint("BOTTOMRIGHT")
  h.name = fs(h, 15, "heading")
  h.name:SetPoint("BOTTOMLEFT", h, "LEFT", 16, 2)
  h.name:SetPoint("BOTTOMRIGHT", h, "RIGHT", -280, 2)
  h.sub = fs(h, 11, "medium")
  h.sub:SetPoint("TOPLEFT", h, "LEFT", 16, -4)
  h.sub:SetPoint("TOPRIGHT", h, "RIGHT", -280, -4)
  textColor(h.sub, "textSecondary")
  -- talents: the tree with most points, and the points in each
  h.spec = fs(h, 13, "semibold", "RIGHT")
  h.spec:SetPoint("BOTTOMRIGHT", h, "RIGHT", -16, 2)
  h.points = fs(h, 11, "medium", "RIGHT")
  h.points:SetPoint("TOPRIGHT", h, "RIGHT", -16, -4)
  textColor(h.points, "textSecondary")
  ui.header = h
end

function V:FillHeader(unit)
  local h = self.ui.header
  local info = D:Header(unit)
  if info.level and info.level < 1 then info.level = "??" end
  self:FillNames(h, info)
  local best, points = nil, {}
  for i, tree in ipairs(self:Talents() or {}) do
    points[i] = tree.points
    if tree.points > 0 and (not best or tree.points > best.points) then best = tree end
  end
  h.spec:SetText(best and best.name or "")
  h.points:SetText(best and table.concat(points, " / ") or "")
end

function V:FillFooter(unit)
  local white = Theme:Escape("text")
  local text = ("Item level %s%.1f|r      Yours %s%.1f|r"):format(white, D:AverageItemLevel(unit), white, D:AverageItemLevel())
  self.ui.footer.text:SetText(text)
end

function V:Build(frame)
  local ui = CreateFrame("Frame", nil, frame)
  self.ui = ui
  ui:SetPoint("TOPLEFT")
  ui:SetSize(SIZE.W, SIZE.H)
  -- over everything of Blizzard's: its slots have a high level of their own
  local level = frame:GetFrameLevel() + 40
  if _G.InspectHeadSlot then level = math.max(level, InspectHeadSlot:GetFrameLevel() + 10) end
  ui:SetFrameLevel(level)
  ui:EnableMouse(true) -- Blizzard's widgets below never get a click
  ui.bg = ui:CreateTexture(nil, "BACKGROUND", nil, -8)
  ui.bg:SetAllPoints()
  Theme:Paint(ui.bg, function(t)
    local r, g, b = Theme:Color("surface")
    t:SetColorTexture(r, g, b, 1)
  end)
  Theme:CreateShadow(ui, 3)

  self:BuildRail(ui)
  ui.title = Kit:Text(ui, "title")
  ui.title:SetPoint("LEFT", ui, "TOPLEFT", SIZE.RAIL_W + 14, -SIZE.TITLE_H / 2)
  if ns.Cover:Enabled() then -- with a switch to Blizzard's (Core/Cover.lua)
    self.cover = ns.Cover:New({ frame = frame, ui = ui, apply = function(stock) V:Switched(stock) end })
    ui.close = self.cover:Close()
    self.cover:Icons()
  else
    ui.close = Skin:OwnClose(frame, ui, -4, -4) -- Blizzard's own: closes untainted
  end
  self:BuildHeader(ui)

  local body = CreateFrame("Frame", nil, ui)
  body:SetAllPoints()
  local foot = CreateFrame("Frame", nil, body)
  foot:SetPoint("BOTTOMLEFT", SIZE.RAIL_W, 0)
  foot:SetPoint("BOTTOMRIGHT")
  foot:SetHeight(SIZE.FOOT_H)
  local line = Kit:Divider(foot); line:SetPoint("TOPLEFT"); line:SetPoint("TOPRIGHT")
  foot.text = fs(foot, 12, "medium")
  foot.text:SetPoint("LEFT", 16, 0)
  textColor(foot.text, "textSecondary")
  ui.footer = foot

  local doll = CreateFrame("Frame", nil, body)
  doll:SetPoint("TOPLEFT", SIZE.RAIL_W, -(SIZE.TITLE_H + SIZE.HEAD_H))
  doll:SetPoint("BOTTOMLEFT", SIZE.RAIL_W, SIZE.FOOT_H)
  doll:SetWidth(SIZE.DOLL_W)
  ui.doll, ui.slots = doll, {}
  self:BuildDoll(ui, doll, { "MainHandSlot", "SecondaryHandSlot", "RangedSlot" })
  ui.model.far = fs(ui.model, 12, "medium", "CENTER")
  ui.model.far:SetPoint("CENTER")
  ui.model.far:SetText("Too far away to see")
  textColor(ui.model.far, "textMuted")

  local pane = CreateFrame("Frame", nil, body)
  pane:SetPoint("TOPLEFT", doll, "TOPRIGHT")
  pane:SetPoint("BOTTOMRIGHT", ui, "BOTTOMRIGHT", 0, SIZE.FOOT_H)
  local edge = Kit:Divider(pane)
  edge:SetWidth(1)
  edge:ClearAllPoints()
  edge:SetPoint("TOPLEFT"); edge:SetPoint("BOTTOMLEFT")
  ui.pane = pane
  self:BuildPane(pane)

  local honor = self:BuildBigPage(ui, "mi-pvp", "HONORABLE KILLS", { "TODAY", "RANK" })
  local guild = self:BuildBigPage(ui, "mi-guild", "GUILD", { "MEMBERS", "THEIR RANK" })
  guild.col.total:SetFont(Theme:Font("heading"), 30, "") -- a name, not a number
  guild.col.days[2].kills:SetFont(Theme:Font("heading"), 18, "")
  ui.bodies = { char = body, talents = self:BuildTalents(ui), honor = honor, guild = guild }
end

-- Blizzard's parts under ours (C.Cover hides them, C.Uncover gives them back)
function V:CoverTargets()
  local frame, ui = win(), self.ui
  local list = {}
  for _, c in ipairs({ frame:GetChildren() }) do
    if c ~= ui and c ~= ui.close and not (self.cover and self.cover.own[c]) then list[#list + 1] = c end
  end
  for _, r in ipairs({ frame:GetRegions() }) do list[#list + 1] = r end
  list[#list + 1] = _G.InspectModelFrame
  return list
end

-- (InspectPad.lua: narrower on a handheld while the side pane is closed)
function V:WindowWidth() return SIZE.W end

function V:FitWidth()
  local w = self:WindowWidth()
  self.ui.pane:SetShown(w >= SIZE.W)
  if self.width == w then return end
  self.width = w
  self.ui:SetWidth(w)
  win():SetSize(w, SIZE.H)
end

function V:RefreshModel(unit)
  local box = self.ui.model
  local seen = Plain(UnitIsVisible(unit)) ~= false
  if box.model then box.model:SetShown(seen) end
  box.unit = unit
  self:SetModelUnit(box)
  box.hint:SetShown(seen)
  box.far:SetShown(not seen)
end

function V:Refresh()
  local unit = self:Unit()
  if not (unit and self.ui:IsVisible()) then return end
  if self.mode == "guild" and not guildOf(unit) then return self:SetMode("char") end
  self:FitWidth()
  self:LayoutRail(unit)
  self:FillHeader(unit)
  if self.mode == "talents" then return self:FillTalents() end
  if self.mode == "honor" then return self:FillHonor(unit) end
  if self.mode == "guild" then return self:FillGuild(unit) end
  local _, class = UnitClass(unit)
  for _, b in ipairs(self.ui.slots) do self:FillSlot(b, unit, Plain(class)) end
  self:FillPane()
  self:FillFooter(unit)
end

function V:SetMode(mode)
  if mode ~= self.mode then self.selected = nil; GameTooltip:Hide() end
  self.mode = mode
  for key, body in pairs(self.ui.bodies) do body:SetShown(key == mode) end
  self:Refresh()
end

-- the switch in the title row
function V:Switched(stock)
  self.ui:SetShown(not stock)
  if stock then
    GameTooltip:Hide()
    self:Uncover()
    win():SetSize(self.theirs[1], self.theirs[2])
  else
    self.width = nil -- ours again at the next FitWidth
    if win():IsShown() then self:Shown() end
  end
end

-- the window opened, or another player came into it
function V:Shown()
  if self.cover and self.cover.stock then return end
  local unit = self:Unit()
  if not unit then return end
  self.selected, self.talents = nil, nil
  self:Uncover(); self:Cover() -- what Blizzard made or showed since
  self:SetMode("char")
  self:RefreshModel(unit)
end

-- the player whose data came (a GUID) is the one in the window
local function isTheirs(guid)
  local unit = V:Unit()
  local theirs = unit and Plain(UnitGUID(unit))
  return theirs ~= nil and theirs == Plain(guid)
end

function V:Watch()
  local ev = CreateFrame("Frame")
  for _, e in ipairs({ "INSPECT_READY", "INSPECT_HONOR_UPDATE", "GET_ITEM_INFO_RECEIVED", "PLAYER_EQUIPMENT_CHANGED",
    "UNIT_INVENTORY_CHANGED", "UNIT_LEVEL", "UNIT_NAME_UPDATE", "UNIT_MODEL_CHANGED" }) do ev:RegisterEvent(e) end
  local pending
  local function soon()
    if pending then return end
    pending = true
    C_Timer.After(0.15, function() -- one redraw for a burst
      pending = nil
      ns:SafeCall("Inspect:refresh", V.Refresh, V)
    end)
  end
  ev:SetScript("OnEvent", function(_, event, arg)
    if not V.ui:IsVisible() then return end
    if event == "INSPECT_READY" then
      if not isTheirs(arg) then return end
      V.talents = nil
    elseif event:find("^UNIT_") then
      if arg ~= win().unit then return end
      if event == "UNIT_MODEL_CHANGED" and V:Unit() then return V:RefreshModel(arg) end
    end
    soon()
  end)
  ns:RegisterCallback("ROLE_CHANGED", V, soon)
end

function V:Start()
  local frame = win()
  self.theirs = { frame:GetSize() }
  self:Build(frame)
  self:FitWidth()
  self:Watch()
  Skin:InRow(frame, "npc") -- docs/WINDOWS.md
  frame:HookScript("OnShow", function() ns:SafeCall("Inspect:show", V.Shown, V) end)
  frame:HookScript("OnHide", function() V.selected = nil; GameTooltip:Hide() end)
  if frame:IsShown() then self:Shown() end
end

--------------------------------------------------------------------------
-- The module
--------------------------------------------------------------------------

local Inspect = ns:NewModule("Inspect", { settings = {} })

Inspect.View = V -- (InspectPad.lua)

function Inspect:OnEnable()
  Skin:Register("inspect", "Inspect", function()
    if not win() then return false end
    V:Start()
  end, "Blizzard_InspectUI")
end
