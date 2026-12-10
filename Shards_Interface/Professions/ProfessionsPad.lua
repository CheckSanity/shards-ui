local ns = Shards -- the core's namespace (this file is part of a load-on-demand pack)
if not ns.Input:IsPad() then return end

-- The profession window with a gamepad (the base: Professions.lua). Shards moves the
-- focus itself (ns.Pad:Attach, docs/PAD_FLOW.md 2a): D-pad over the recipes (the list
-- scrolls under it), the filters, the recipe's details and the queue; LB / RB the
-- professions; X creates, Y queues; B from the details back to the list, then closes.
-- The merchant strip and the Auction House panel: ProfessionsDockPad.lua.

local M = ns:GetModule("Professions").View
local D = ns.ProfData

M.railTop = 34 -- room for LB

-- like a click on the recipe, without reading every recipe again
function M:PadSelect(r)
  self.selected, self.count = r.id, 1
  self:FillList()
  if self.tab == "recipe" then self:FillRecipe(r, D:Current()) end
end

function M:PadDetails()
  self.tab = "recipe"
  self:Refresh()
  local a = self.detail.recipe.actions
  if self:Selected() then self.walk:Focus(a.create:IsEnabled() and a.create or a.queue) end
end

function M:PadItems()
  local ui, out = self.ui, {}
  local function add(w) if w and w:IsShown() then out[#out + 1] = w end end
  add(ui.banner.buy)
  if D:Current() then add(ui.footer.list) end
  if self.view == "all" then
    for _, c in ipairs(self.overview.cards) do if c:IsShown() then add(c.open) end end
    return out
  end
  for _, c in ipairs(self.prof.chips) do add(c) end
  for _, r in ipairs(self.list.rows) do add(r) end
  local d = self.detail
  add(d.tabRecipe); add(d.tabQueue)
  if self.tab == "recipe" then
    local r = d.recipe
    if r:IsShown() then
      add(r.makes)
      for _, c in ipairs(r.cards) do add(c) end
      local a = r.actions
      for _, b in ipairs({ a.minus, a.plus, a.queue, a.all, a.create }) do add(b) end
    end
  else
    local q = d.queue
    for _, c in ipairs(q.rows) do add(c) end
    for _, c in ipairs(q.shop) do add(c) end
    add(q.actions.clear); add(q.actions.next)
  end
  return out
end

function M:PadFirst()
  if self.view == "all" then
    for _, c in ipairs(self.overview.cards) do if c:IsShown() and c.open:IsShown() then return c.open end end
    return nil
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

function M:PadActions(cur)
  if self.view == "all" then return {} end
  local a = {}
  if self.tab == "queue" and not (cur and cur.recipe) then
    local nxt, label = self:NextInQueue(D:Current())
    if nxt then a.PAD3 = { label, function() self:CreateNext() end } end
    return a
  end
  if cur and cur.cat then return a end
  local r = self:Selected()
  if r then
    if D:Craftable(r, true) >= self.count and not D:Cooldown(r, true) then
      a.PAD3 = { "Create " .. self.count, function() self:Create(self.count) end }
    end
    a.PAD4 = { "Add to queue", function() self:Enqueue() end }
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
      local at = self.walk.at
      if self.view ~= "prof" or not (at and at:IsVisible() and at.padHome == "detail") then return nil end
      local row = self:PadFirst()
      if row then return function() self.walk:Focus(row) end, "Back" end
    end,
    covers = function() return self.covers end,
    closeButton = function() return tf.CloseButton or (tf:GetName() and _G[tf:GetName() .. "CloseButton"]) end,
  })
  local d = self.detail
  local a, q = d.recipe.actions, d.queue
  for _, b in ipairs({ d.tabRecipe, d.tabQueue, a.minus, a.plus, a.queue, a.all, a.create, q.actions.clear, q.actions.next }) do
    b.padHome = "detail"
  end
  -- a queued recipe: Y takes it off
  for _, c in ipairs(q.rows) do
    c.padActions = function(self) return { PAD4 = { "Remove", function() self.remove:Click() end } } end
  end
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
  -- the recipe in focus is the one shown
  b.padFocus = function(row) if row.recipe and row.recipe.id ~= self.selected then self:PadSelect(row.recipe) end end
  b.padActions = function(row)
    if row.cat then return { PAD1 = { self.closed[row.cat] and "Open" or "Fold", function() row:Click() end } } end
    return { PAD1 = { "Details", function() self:PadDetails() end } }
  end
  return b
end

local profession = M.BuildProfession
function M:BuildProfession(body)
  profession(self, body)
  self.prof.search:Hide() -- nothing to type with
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
  local page = self.view .. (self.view == "prof" and tostring(self.line) or "")
  if page ~= self.padPage then self.walk:Reset() end
  self.padPage = page
end

local build = M.Build
function M:Build(tf)
  build(self, tf)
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
