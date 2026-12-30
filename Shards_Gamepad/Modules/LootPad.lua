local ns = Shards -- the core's namespace (this file is part of a load-on-demand pack)
if not ns.Input:IsPad() or not ns:GetModule("Loot") then return end

-- Loot with a gamepad (the base: Loot.lua, LootWindow.lua). Shards moves the focus in the
-- loot window itself: A takes the item (master loot: who gets it), X takes everything, B closes.

local M = ns:GetModule("Loot")

local function rowActions(row)
  local s = row.data
  if not s then return {} end
  return { PAD1 = { s.confirm and "Confirm" or "Take", function() row:Click("LeftButton") end } }
end

local newRow = M.LootRow
function M:LootRow(i)
  local new = not self.lootWin.rows[i]
  local row = newRow(self, i)
  if new then
    row.padShape, row.padActions = "row", rowActions
      ns.Pad:Ignore(row)
  end
  return row
end

local create = M.CreateLootWindow
function M:CreateLootWindow()
  create(self)
  local f = self.lootWin
  f.takeAll:Hide() -- X
  local ui = CreateFrame("Frame", nil, f) -- (the rows are the window's own children)
  ui:SetAllPoints()
  self.lootWalk = ns.Pad:Attach(f, {
    drive = "ours", own = true,
    ui = ui,
    items = function()
      local out = {}
      for _, r in ipairs(f.rows) do if r:IsShown() then out[#out + 1] = r end end
      return out
    end,
    actions = function() return { PAD3 = { TAKE_ALL or "Take all", function() self:TakeAll() end } } end,
    close = function(win) win:Hide() end,
  })
  ns.Pad:Ignore(f.takeAll)
  f:HookScript("OnShow", function() self.lootWalk:Reset() end)
end

-- The feed as a panel of the focus button (Core/Panels.lua): it unfolds, D-pad and right
-- stick go through it, the drop in focus shows its card (a roll: A opens everyone's rolls),
-- X the next filter. Left, it is as it was.
local FILTERS = { { "all", "All" }, { "mine", "Mine" }, { "group", "Group" }, { "rolls", "Rolls" } }

local function feedItems()
  local win, out = M.win, {}
  for _, r in ipairs(win.rows) do
    r.padInfo, r.padShape = true, "row"
    if r:IsShown() then out[#out + 1] = r end
  end
  for _, c in ipairs(win.cardFrames or {}) do
    c.hit.padShape = "row"
    c.hit.padActions = c.hit.padActions or function() return { PAD1 = { "Rolls", function() c.toggle:Click() end } } end
    if c:IsShown() then out[#out + 1] = c.hit end
  end
  return out
end

local function feedActions()
  local at = 1
  for i, f in ipairs(FILTERS) do if f[1] == (M.db.filter or "all") then at = i end end
  local to = FILTERS[at % #FILTERS + 1]
  return { PAD3 = { "Show: " .. to[2], function() M.win.filters[to[1]]:Click() end } }
end

local function addPanel(self)
  local win, before = self.win, nil
  win.scroll.padScroll = function(y)
    win.scroll:SetVerticalScroll(y)
    self:UpdateScrollThumb()
  end
  ns.Pad:AddPanel({
    order = 1, label = "Loot", over = win,
    ready = function() return self.db.feed ~= false end, -- empty too (after a reload): it says so
    open = function()
      before = self.state
      self:SetState("open", true)
      self.watch:Opened(true)
    end,
    close = function()
      if before == "open" or before == nil then self.watch:Opened(false) -- open before: it folds by itself as usual
      else self:SetState(before) end
    end,
    tick = function() self.watch:Wake() end,
    items = feedItems,
    first = function() return feedItems()[1] end,
    actions = feedActions,
  })
end

-- the feed: a finger opened it by its line, its title folds it again
local build = M.CreateWindow
function M:CreateWindow(...)
  build(self, ...)
  local win = self.win
  local title = CreateFrame("Button", nil, win)
  title:SetPoint("TOPLEFT")
  title:SetPoint("BOTTOMRIGHT", win.title, "BOTTOMRIGHT", 8, -10)
  title:SetScript("OnClick", win.fold)
  addPanel(self)
end
