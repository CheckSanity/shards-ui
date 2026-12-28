local ns = Shards -- the core's namespace (this file is part of a load-on-demand pack)
if not ns.Input:IsPad() then return end

-- The profession window with a gamepad (the base: Professions.lua). Shards moves the
-- focus itself (ns.Pad:Attach, docs/PAD_FLOW.md 2a). No buttons on it: the keys do it all.
--
--   list     the recipes; the one in focus is previewed on the right (nothing to focus there)
--   recipe   A on a recipe: the whole window for it, its reagents and how many to make
--            (left / right); B back to the list
--   queue    the last chip: the queue and its shopping list; B back to the list
--
--   X creates (held: all you can), Y adds to the queue (in it: takes off, held: clears it);
--   LB / RB the professions. All page: a profession's spells go to the gamepad bar.
--
-- The merchant strip and the Auction House panel: ProfessionsDockPad.lua.

local M = ns:GetModule("Professions").View
local D = ns.ProfData
local Theme = ns.Theme
local Plain = ns.Compat.Plain

local TITLE_H, TOOL_H, LIST_W = 32, 44, 360 -- as in the base

M.railTop = 34 -- room for LB
M.words.spells = "Move to the icon to put it on your bar"
M.words.spell = nil -- the hint bar says it
M.words.queueEmpty = "Queue is empty. Y on a recipe adds it."

-- the item's own lines (armor, stats, what it does) in the preview, in place of its tooltip
M.descLines, M.descH = 4, 60

local recipeText = M.RecipeText
function M:RecipeText(r)
  local data = r.out and ns.ItemTile.TooltipData({ link = "item:" .. r.out })
  if not data then return recipeText(self, r) end
  local parts = {}
  local function add(text)
    text = Plain(text)
    if type(text) == "string" and text ~= "" then parts[#parts + 1] = (text:gsub("|n", " "):gsub("\n", " ")) end
  end
  add(data.meta)
  for _, l in ipairs(data.stats) do
    local left, right = Plain(l[1]), Plain(l[2])
    add(left and right and (left .. " " .. right) or left)
  end
  for _, l in ipairs(data.lines) do add(l) end
  return #parts > 0 and table.concat(parts, " · ") or recipeText(self, r)
end

--------------------------------------------------------------------------
-- Which page
--------------------------------------------------------------------------

-- like a click on the recipe, without reading every recipe again
function M:PadSelect(r)
  self.selected, self.count = r.id, 1
  self:FillList()
  if self.tab == "recipe" then self:FillRecipe(r, D:Current()) end
end

function M:PadOpen(id)
  self.padFrom = self.tab
  self.selected, self.count = id, 1
  self.tab, self.padRecipe = "recipe", true
  self:Refresh()
  if self.padRecipe then self.walk:Focus(self.padCount) end
end

-- back to the list, or to the queue it was opened from; the queue: back to the list
function M:PadClose()
  self.tab = self.padRecipe and self.padFrom or "recipe"
  self.padRecipe, self.padFrom, self.count = nil, nil, 1
  self:Refresh()
  self.walk:Focus(self:PadFirst())
end

-- the page's parts and their places, over what the base has filled in
function M:PadLayout()
  local p, d = self.prof, self.detail
  if self.padRecipe and not (self.tab == "recipe" and self:Selected()) then self.padRecipe = nil end
  local recipe, queue = self.padRecipe, self.tab == "queue"
  p.toolbar:SetShown(not recipe)
  p.toolbar:SetWidth(queue and Plain(p:GetWidth()) or LIST_W)
  self.list:SetShown(not (recipe or queue))
  p.line:SetShown(not (recipe or queue))
  d:SetPoint("TOPLEFT", (recipe or queue) and 0 or LIST_W + 1, queue and -TOOL_H or 0)
  self.padCount:SetShown(recipe or false)
  self.padCount.n:SetText(self.count)
  for _, c in ipairs(p.chips) do
    if c.key == "queue" then c:Paint(queue, c.label .. "  " .. Theme:Escape("textMuted") .. #D:Queue() .. "|r")
    elseif queue then c:Paint(false, c.text:GetText()) end
  end
end

function M:PadItems()
  local ui, out = self.ui, {}
  local function add(w) if w and w:IsShown() then out[#out + 1] = w end end
  add(ui.banner.buy)
  if self.view == "all" then
    for _, c in ipairs(self.overview.cards) do
      if c:IsShown() then
        add(c.open)
        for _, b in ipairs(c.spells) do add(b) end
      end
    end
    return out
  end
  if self.padRecipe then
    local r = self.detail.recipe
    add(r.makes)
    for _, c in ipairs(r.cards) do add(c) end
    add(self.padCount)
    return out
  end
  for _, c in ipairs(self.prof.chips) do add(c) end
  if self.tab == "queue" then
    local q = self.detail.queue
    for _, c in ipairs(q.rows) do add(c) end
    for _, c in ipairs(q.shop) do add(c) end
  else
    for _, r in ipairs(self.list.rows) do add(r) end
  end
  return out
end

function M:PadFirst()
  if self.view == "all" then
    for _, c in ipairs(self.overview.cards) do
      if c:IsShown() then
        if c.open:IsShown() then return c.open end
        if c.spells[1] and c.spells[1]:IsShown() then return c.spells[1] end
      end
    end
    return nil
  end
  if self.padRecipe then return self.padCount end
  local chips = self.prof.chips
  if self.tab == "queue" then
    local row = self.detail.queue.rows[1]
    return row:IsShown() and row or chips[#chips]
  end
  local first
  for _, r in ipairs(self.list.rows) do
    if r:IsShown() and r.recipe then
      if r.recipe.id == self.selected then return r end
      first = first or r
    end
  end
  return first or chips[1]
end

--------------------------------------------------------------------------
-- What the keys do
--------------------------------------------------------------------------

-- the game's bar editor, with the spell on the cursor
local function bars()
  return ns:IsModuleActive("GamepadBars") and ns:GetModule("GamepadBars") or nil
end

local function spellActions(b)
  local gb, s = bars(), b.spell
  if not gb then return {} end
  local function put() gb:StartBinding(function() D:PickupSpell(s) end, s.name) end
  return { PAD1 = { "", put }, PAD3 = { "Put on bar", put } } -- (A and X, one word for both)
end

function M:PadCreateAction()
  local r = self:Selected()
  local n = r and not D:Cooldown(r, true) and D:Craftable(r, true) or 0
  if n < self.count then return nil end
  local a = { "Create " .. self.count, function() self:Create(self.count) end }
  -- (an enchant goes on one item at a time)
  if n > 1 and not r.enchant then a.hold = { "all " .. n, function() self:Create("all") end } end
  return a
end

function M:PadActions(cur)
  if self.view == "all" then return {} end
  if self.tab == "queue" then
    local nxt, label = self:NextInQueue(D:Current())
    return { PAD3 = nxt and { label, function() self:CreateNext() end } or nil }
  end
  if not self:Selected() or not self.padRecipe and not (cur and cur.recipe) then return {} end
  return { PAD3 = self:PadCreateAction(), PAD4 = { "Add to queue", function() self:Enqueue() end } }
end

-- a queued recipe: A opens it (its own profession's only), Y takes it off
local function queuedActions(c)
  local id = c.remove.id
  local a = { PAD4 = { "Remove", function() D:QueueRemove(id); M:Refresh() end,
    hold = { "clear the queue", function() D:QueueClear(); M:Refresh() end } } }
  for _, r in ipairs(M.recipes or {}) do
    if r.id == id then a.PAD1 = { "Open", function() M:PadOpen(id) end } end
  end
  return a
end

-- LB / RB: the rail's next profession. Opening one takes the game a moment:
-- until it has, the next press counts from the one asked for.
function M:PadTab(step)
  local shown, at = {}, 1
  local asked = self.padLine and GetTime() - self.padLineAt < 1 and self.padLine or nil
  for _, b in ipairs(self.ui.rail.buttons) do
    if b:IsShown() then
      shown[#shown + 1] = b
      if asked and b.line == asked or not asked and b.on then at = #shown end
    end
  end
  local to = shown[at + step]
  if not to then return end
  self.padLine, self.padLineAt = to.line, GetTime()
  self.tab, self.padRecipe = "recipe", nil
  to:Click()
end

function M:PadSetup(tf)
  self.walk = ns.Pad:Attach(tf, {
    drive = "ours",
    ui = self.ui,
    items = function() return self:PadItems() end,
    first = function() return self:PadFirst() end,
    actions = function(cur) return self:PadActions(cur) end,
    tabs = function(step) self:PadTab(step) end,
    back = function()
      if self.view ~= "prof" or not (self.padRecipe or self.tab == "queue") then return nil end
      return function() self:PadClose() end, "Back"
    end,
    covers = function() return self.covers end,
    closeButton = function() return tf.CloseButton or (tf:GetName() and _G[tf:GetName() .. "CloseButton"]) end,
  })
  self.ui:HookScript("OnHide", function() self.tab, self.padRecipe = "recipe", nil end) -- opens on the list
  local rail = self.ui.rail
  rail.lb, rail.rb = ns.Pad:Glyph(rail, "PADLSHOULDER"), ns.Pad:Glyph(rail, "PADRSHOULDER")
  rail.lb:SetPoint("CENTER", rail, "TOP", 0, -18)
end

--------------------------------------------------------------------------
-- The base, with a pad
--------------------------------------------------------------------------

local newRow = M.Row
function M:Row(parent)
  local b = newRow(self, parent)
  b.padStep = function(row, step)
    return ns.Pad:ListStep(self.list, row, step, function() self:FillList() end)
  end
  -- the recipe in focus is the one previewed: no tooltip over it
  b.padFocus = function(row) if row.recipe and row.recipe.id ~= self.selected then self:PadSelect(row.recipe) end end
  b.padEnter = function(row) row.hover = true; row:Paint() end
  b.padLeave = function(row) row.hover = false; row:Paint() end
  b.padActions = function(row)
    if row.cat then return { PAD1 = { self.closed[row.cat] and "Open" or "Fold", function() row:Click() end } } end
    return { PAD1 = { "Open", function() self:PadOpen(row.recipe.id) end } }
  end
  -- a tap on the screen
  b:HookScript("OnClick", function(row, button)
    if row.recipe and button == "LeftButton" then self:PadOpen(row.recipe.id) end
  end)
  return b
end

local cardSpell = M.CardSpell
function M:CardSpell(c, k)
  local b = cardSpell(self, c, k)
  b.padActions = spellActions
  return b
end

-- how many to make: left / right
local function buildCount(pane)
  local b = CreateFrame("Button", nil, pane)
  b:SetHeight(34)
  b:SetPoint("BOTTOMLEFT"); b:SetPoint("BOTTOMRIGHT")
  b.padShape, b.padHome, b.padInfo = "row", "detail", true
  b.bg = b:CreateTexture(nil, "BACKGROUND")
  b.bg:SetAllPoints()
  Theme:Paint(b.bg, function(t) t:SetColorTexture(Theme:Color("row")) end)
  b.label = Theme:CreateFontString(b, 12, "OVERLAY", nil, "semibold")
  b.label:SetPoint("LEFT", 12, 0)
  b.label:SetText("How many")
  b.more = ns.Pad:Glyph(b, "PADDRIGHT", 22)
  b.more:SetPoint("RIGHT", -10, 0)
  b.n = Theme:CreateFontString(b, 14, "OVERLAY", nil, "semibold")
  b.n:SetPoint("RIGHT", b.more, "LEFT", -4, 0)
  b.n:SetWidth(40)
  b.n:SetJustifyH("CENTER")
  b.less = ns.Pad:Glyph(b, "PADDLEFT", 22)
  b.less:SetPoint("RIGHT", b.n, "LEFT", -4, 0)
  b.padSide = function(self, step)
    M.count = math.max(1, math.min(999, M.count + step))
    self.n:SetText(M.count)
    return true
  end
  b.padActions = function()
    local a = M:PadCreateAction()
    return { PAD1 = a and { "", a[2] } or nil } -- (A creates too: X has the words)
  end
  b:SetScript("OnClick", function() M:Create(M.count) end)
  return b
end

local profession = M.BuildProfession
function M:BuildProfession(body)
  profession(self, body)
  local p, d = self.prof, self.detail
  p.search:Hide() -- nothing to type with
  local last = p.chips[#p.chips]
  local c = self.TabButton(last:GetParent(), "Queue", function()
    self.tab = "queue"
    self:Refresh()
    self.walk:Focus(self:PadFirst())
  end)
  c.key = "queue"
  c:SetPoint("LEFT", last, "RIGHT", 0, 0)
  for _, other in ipairs(p.chips) do
    other:HookScript("OnClick", function() -- (the base has drawn the list by now)
      if self.tab == "queue" then self.tab = "recipe"; self:Refresh() end
      self.walk:Focus(self:PadFirst())
    end)
  end
  p.chips[#p.chips + 1] = c
  -- no tabs and no buttons: the pages start at the top
  d.tabs:Hide()
  d.recipe:SetPoint("TOPLEFT", 18, -16)
  d.recipe.none:SetPoint("TOP", d, "TOP", 0, -60)
  d.queue:SetPoint("TOPLEFT", 18, -14)
  d.recipe.actions:Hide()
  d.queue.actions:Hide()
  for _, row in ipairs(d.queue.rows) do
    row.remove:Hide()
    row.note:ClearAllPoints()
    row.note:SetPoint("RIGHT", -10, 0)
    row.padActions = queuedActions
  end
  self.padCount = buildCount(d.recipe)
  self.padCount:Hide()
  -- what was just made or queued: in the title row, on every page
  d.flash:SetParent(self.ui)
  d.flash:ClearAllPoints()
  d.flash:SetPoint("RIGHT", self.ui, "TOPRIGHT", -14, -TITLE_H / 2)
end

-- RB under the last profession
local fillRail = M.FillRail
function M:FillRail(cur)
  fillRail(self, cur)
  local rail, n = self.ui.rail, 0
  if not rail.rb then return end
  for _, b in ipairs(rail.buttons) do if b:IsShown() then n = n + 1 end end
  rail.lb:SetShown(n > 1); rail.rb:SetShown(n > 1)
  rail.rb:ClearAllPoints()
  rail.rb:SetPoint("CENTER", rail, "TOP", 0, -self.railTop - n * 46 - 8)
end

-- another page: from its beginning
local refresh = M.Refresh
function M:Refresh()
  refresh(self)
  if not (self.walk and self.ui:IsVisible()) then return end
  self.detail.flash:SetShown(self.view == "prof")
  if self.view == "prof" then self:PadLayout() end
  local page = self.view .. (self.view == "prof" and tostring(self.line) or "")
  if page ~= self.padPage then self.walk:Reset() end
  self.padPage = page
  -- the rows moved (a craft changed what can be made): the focus stays on its recipe
  local at = self.walk.at
  if at and at.recipe and at:IsVisible() and at.recipe.id ~= self.selected then self.walk:Focus(self:PadFirst()) end
end

local build = M.Build
function M:Build(tf)
  build(self, tf)
  local ft = self.ui.footer
  ft.list:Hide() -- the queue is a chip
  ft.queue:ClearAllPoints()
  ft.queue:SetPoint("RIGHT", -14, 0)
  self:PadSetup(tf)
end

-- never Hide() here: its tab indicators and footers switch pad bindings as they hide,
-- and that would run tainted (docs/GAMEPAD.md "Taint")
function M:HidePart(child, _, deaf)
  ns.Pad:Quiet(child)
  child:HookScript("OnShow", function(self) deaf(self) end)
end

local skin = M.BuildSkin
function M:BuildSkin()
  if skin(self) == false then return false end
  local pages = self.deafPages
  self.deafPages = function()
    pages()
    if self.walk then self.walk:Recover() end -- rows Blizzard's lists made since
  end
end
