local ns = Shards -- the core's namespace (this file is part of a load-on-demand pack)
if not ns.Input:IsPad() or not ns:GetModule("Professions") then return end

-- The profession window with a gamepad (the base: Professions.lua). Shards moves the
-- focus itself (ns.Pad:Attach, docs/PAD_FLOW.md 2a). No buttons on it: the keys do it all.
--
--   rail     the professions, up / down; A or right goes into one, left from a list comes back
--   list     the recipes; the one in focus is previewed on the right (nothing to focus there)
--   recipe   A on a recipe: the whole window for it, its reagents and how many to make
--            (left / right); B back to the list
--   queue    the last chip: the queue and its shopping list
--
--   X creates (held: all you can) and, while something is being made, stops it; Y adds to the queue (in it: takes off, held: clears it);
--   LB / RB the chips (All, Can make, Skill-up, Queue). All page: a profession's spells go to the gamepad bar.
--
-- The merchant strip and the Auction House panel: ProfessionsDockPad.lua.

local M = ns:GetModule("Professions").View
local D = ns.ProfData
local Theme = ns.Theme
local Plain = ns.Compat.Plain

local TITLE_H, TOOL_H, LIST_W, SIDE = 32, 44, M.size.list, M.size.side -- as in the base

M.words.spells = "Move to the icon to put it on your bar"
M.words.spell = nil -- the hint bar says it
M.words.notOpened = "Press A to open %s"
M.words.queueEmpty = "Queue is empty. Y on a recipe adds it."

-- the item's own lines (armor, stats, what it does) in the preview, in place of its tooltip
M.descLines = 3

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

-- back to the list, or to the queue it was opened from
function M:PadClose()
  self.tab = self.padFrom or "recipe"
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
  self.list:SetShown(not (recipe or queue))
  p.line:SetShown(not (recipe or queue))
  d:SetPoint("TOPLEFT", (recipe or queue) and 0 or LIST_W + 1, recipe and 0 or -TOOL_H)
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
  if not self.padRecipe then
    for _, b in ipairs(ui.rail.buttons) do add(b) end
  end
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
  if self.tab == "queue" then
    local q = self.detail.queue
    for _, c in ipairs(q.rows) do add(c) end
    for _, c in ipairs(q.shop) do add(c) end
  else
    for _, r in ipairs(self.list.rows) do add(r) end
  end
  return out
end

-- the rail's button of the page that is up
function M:PadRail()
  for _, b in ipairs(self.ui.rail.buttons) do if b:IsShown() and b.on then return b end end
end

-- nothing in the page: the rail
function M:PadFirst() return self:PadInside() or self:PadRail() end

function M:PadInside()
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
  if self.tab == "queue" then
    local row = self.detail.queue.rows[1]
    return row:IsShown() and row or nil
  end
  local first
  for _, r in ipairs(self.list.rows) do
    if r:IsShown() and r.recipe then
      if r.recipe.id == self.selected then return r end
      first = first or r
    end
  end
  return first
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
  if self.run then return nil end
  local r = self:Selected()
  local n = r and not D:Cooldown(r, true) and D:Craftable(r, true) or 0
  if n < self.count then return nil end
  local a = { "Create " .. self.count, function() self:Create(self.count) end }
  -- (an enchant goes on one item at a time)
  if n > 1 and not r.enchant then a.hold = { "all " .. n, function() self:Create("all") end } end
  return a
end

function M:PadActions(cur)
  local actions = self:PadPageActions(cur)
  if self.run then actions.PAD3 = self:PadStop() and { "Stop" } or nil end -- (the press is the secure button's)
  return actions
end

function M:PadPageActions(cur)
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

-- LB / RB: the next chip, round the ends
function M:PadTab(step)
  if self.view ~= "prof" or self.padRecipe then return end
  local chips, at = self.prof.chips, 1
  local key = self.tab == "queue" and "queue" or self.filter
  for i, c in ipairs(chips) do if c.key == key then at = i end end
  PlaySound(SOUNDKIT and SOUNDKIT.IG_CHARACTER_INFO_TAB or 841)
  chips[(at - 1 + step) % #chips + 1]:Click()
end

-- Another profession is opened by casting its spell from a secure button, as Blizzard's own tabs do.
-- C_TradeSkillUI.OpenTradeSkill from our code runs Blizzard's window inside our call, and that taints
-- the pad's key bindings: no NPC can be talked to after it (docs/GAMEPAD.md "Taint").
-- Here "open" only says whether it is open already.
function D:Open(line)
  local cur = self:Current()
  return cur ~= nil and cur.line == line
end

local openers, openerCount = {}, 0
-- enter: from the rail or a card, its list comes up; else (the queue) the page stays
local function opener(line, enter)
  local id = line .. (enter and "" or ":stay")
  if openers[id] or InCombatLockdown() then return openers[id] end
  local spell
  for _, p in ipairs(D:List()) do if p.line == line and p.window then spell = p.spellID end end
  if not spell then return nil end
  openerCount = openerCount + 1
  local b = CreateFrame("Button", "ShardsProfessionButton" .. openerCount, UIParent, "SecureActionButtonTemplate")
  b:SetSize(1, 1)
  b:EnableMouse(false)
  b:RegisterForClicks("AnyDown")
  b:SetAttribute("useOnKeyDown", true)
  b:SetAttribute("type", "spell")
  b:SetAttribute("spell", spell)
  if enter then
    b:HookScript("PostClick", function() M.tab, M.padRecipe, M.padInto = "recipe", nil, line end)
  end
  openers[id] = b
  return b
end

-- the profession a key would open: the one in focus on the rail or the cards, or the queue's next
local function toEnter(cur)
  return cur.line and cur.line ~= "all" and not D:Open(cur.line) and opener(cur.line, true) or nil
end
local function toEnterRight(cur) return cur.padHome == "rail" and toEnter(cur) or nil end
local function toContinue()
  if M.view ~= "prof" or M.tab ~= "queue" then return nil end
  local nxt = M:NextInQueue(D:Current())
  return nxt and nxt.open and opener(nxt.open) or nil
end

-- Stopping a cast is the game's to do: a secure button runs its own /stopcasting. Not in the first
-- moment of a series: a second press of X on Create would take it back.
local stopper
function M:PadStop()
  if not self.run or GetTime() - self.run.since < 0.5 then return nil end
  if stopper or InCombatLockdown() then return stopper end
  stopper = CreateFrame("Button", "ShardsCraftStopButton1", UIParent, "SecureActionButtonTemplate")
  stopper:SetSize(1, 1)
  stopper:EnableMouse(false)
  stopper:RegisterForClicks("AnyDown")
  stopper:SetAttribute("useOnKeyDown", true)
  stopper:SetAttribute("type", "macro")
  stopper:SetAttribute("macrotext", "/stopcasting")
  return stopper
end

-- X: stop what is being made (not over a spell's own X), else the queue's next profession
local function toStopOrContinue(cur)
  if M.run then return not (cur and cur.spell) and M:PadStop() or nil end
  return toContinue()
end

local function secureKey(label, find)
  return { label = label, target = find, match = function(cur) return not GetCursorInfo() and find(cur) ~= nil end }
end

-- A or right on the rail: into that page. Opening a profession takes the game a moment: the
-- focus goes in once it is there (Refresh), unless it has moved on by then.
-- padInto: the line waited for, "all", or true: whatever page comes up (the window opened).
M.padInto = true
function M:PadEnter(b)
  if b.line ~= "all" and not D:Open(b.line) then return end -- (the stick: it can't press a secure button)
  self.tab, self.padRecipe = "recipe", nil
  self.padInto = b.line
  b:Click()
end

local function railStep(b, step)
  M.padInto = nil
  local shown, at = {}, 1
  for _, x in ipairs(M.ui.rail.buttons) do if x:IsShown() then shown[#shown + 1] = x end end
  for i, x in ipairs(shown) do if x == b then at = i end end
  return shown[(at - 1 + step) % #shown + 1]
end

local function railSide(b, step)
  if step > 0 then M:PadEnter(b) end
  return true
end

-- left from the page: its profession on the rail
local function toRail(_, step) return step < 0 and M:PadRail() or nil end

function M:PadSetup(tf)
  self.walk = ns.Pad:Attach(tf, {
    drive = "ours",
    ui = self.ui,
    items = function() return self:PadItems() end,
    first = function() return self:PadFirst() end,
    actions = function(cur) return self:PadActions(cur) end,
    tabs = function(step) self:PadTab(step) end,
    tabsLabel = function() return self.view == "prof" and not self.padRecipe and "Tabs" end,
    back = function()
      if self.view ~= "prof" or not self.padRecipe then return nil end
      return function() self:PadClose() end, "Back"
    end,
    covers = function() return self.cover:Parts() end,
    secure = {
      PAD1 = secureKey("Open", toEnter),
      PADDRIGHT = secureKey(nil, toEnterRight),
      PAD3 = secureKey(nil, toStopOrContinue),
    },
    closeButton = function() return tf.CloseButton or (tf:GetName() and _G[tf:GetName() .. "CloseButton"]) end,
  })
  -- opens on the list
  self.ui:HookScript("OnHide", function() self.tab, self.padRecipe, self.padInto = "recipe", nil, true end)
end

--------------------------------------------------------------------------
-- The base, with a pad
--------------------------------------------------------------------------

local railButton = M.RailButton
function M:RailButton(i)
  local b = railButton(self, i)
  if b.padHome then return b end
  b.padHome, b.padStep, b.padSide = "rail", railStep, railSide
  b.padActions = function() return { PAD1 = { "Open", function() self:PadEnter(b) end } } end
  -- a tap on the screen: the focus, A opens it
  b:HookScript("OnClick", function() if b.line ~= "all" and not D:Open(b.line) then self.walk:Focus(b) end end)
  return b
end

local overviewCard = M.OverviewCard
function M:OverviewCard(i)
  local had = self.overview.cards[i]
  local c = overviewCard(self, i)
  if not had then c.open:HookScript("OnClick", function(b) if not D:Open(b.line) then self.walk:Focus(b) end end) end
  return c
end

-- the end of a list: stays there, never over to the rail; over the top the merchant's banner
local function listEnd(row, step)
  local buy = M.ui.banner.buy
  return step < 0 and buy:IsVisible() and buy or row
end

local craftChanged = M.CraftChanged
function M:CraftChanged()
  craftChanged(self)
  ns.Pad:Changed()
end

local newRow = M.Row
function M:Row(parent)
  local b = newRow(self, parent)
  b.padStep = function(row, step)
    return ns.Pad:ListStep(self.list, row, step, function() self:FillList() end) or listEnd(row, step)
  end
  b.padSide = toRail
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

-- the queue and the shopping list under it, as one list
local function queueStep(card, step)
  local shown, at = {}, 1
  local q = M.detail.queue
  for _, set in ipairs({ q.rows, q.shop }) do
    for _, c in ipairs(set) do if c:IsShown() then shown[#shown + 1] = c end end
  end
  for i, c in ipairs(shown) do if c == card then at = i end end
  return shown[at + step] or listEnd(card, step)
end

local profession = M.BuildProfession
function M:BuildProfession(body)
  profession(self, body)
  local p, d = self.prof, self.detail
  p.search:Hide() -- nothing to type with
  -- the chips over the whole page, LB and RB at their ends
  p.toolbar:SetPoint("TOPRIGHT")
  p.line:SetPoint("TOPLEFT", LIST_W, -TOOL_H)
  p.chips[1]:SetPoint("LEFT", 32, 0)
  ns.Pad:Glyph(p.toolbar, "PADLSHOULDER"):SetPoint("RIGHT", p.chips[1], "LEFT", -2, 0)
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
  ns.Pad:Glyph(p.toolbar, "PADRSHOULDER"):SetPoint("LEFT", c, "RIGHT", 2, 0)
  -- no tabs and no buttons: the pages start at the top
  d.tabs:Hide()
  d.recipe:SetPoint("TOPLEFT", SIDE, -10)
  d.recipe.none:SetPoint("TOP", d, "TOP", 0, -60)
  d.queue:SetPoint("TOPLEFT", SIDE, -14)
  d.recipe.actions:Hide()
  d.queue.actions:Hide()
  for _, row in ipairs(d.queue.rows) do
    row.remove:Hide()
    row.note:ClearAllPoints()
    row.note:SetPoint("RIGHT", -10, 0)
    row.padActions = queuedActions
  end
  for _, set in ipairs({ d.queue.rows, d.queue.shop }) do
    for _, row in ipairs(set) do row.padStep, row.padSide = queueStep, toRail end
  end
  self.padCount = buildCount(d.recipe)
  self.padCount:Hide()
  -- what was just made or queued: in the title row, on every page
  d.flash:SetParent(self.ui)
  d.flash:ClearAllPoints()
  d.flash:SetPoint("RIGHT", self.ui, "TOPRIGHT", -14, -TITLE_H / 2)
end

-- another page: from its beginning
local refresh = M.Refresh
function M:Refresh()
  refresh(self)
  if not (self.walk and self.ui:IsVisible()) then return end
  self.detail.flash:SetShown(self.view == "prof")
  if self.view == "prof" then self:PadLayout() end
  local page = self.view .. (self.view == "prof" and tostring(self.line) or "")
  if page ~= self.padPage then
    self.walk:Reset()
    self.padInto = self.padInto or true
  end
  self.padPage = page
  -- the page is there now: the focus goes in (its rows may come later than the page)
  local into = self.padInto
  if into and (into == true or into == "all" and self.view == "all" or self.view == "prof" and into == self.line) then
    local to = self:PadInside()
    if to then self.padInto = nil; self.walk:Focus(to) end
  end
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

local skin = M.BuildSkin
function M:BuildSkin()
  if skin(self) == false then return false end
  local pages = self.deafPages
  self.deafPages = function()
    pages()
    if self.walk then self.walk:Recover() end -- rows Blizzard's lists made since
  end
end
