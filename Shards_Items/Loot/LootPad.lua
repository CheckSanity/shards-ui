local ns = Shards -- the core's namespace (this file is part of a load-on-demand pack)
if not ns.Input:IsPad() then return end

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

-- the feed: a finger opened it by its line, its title folds it again
local build = M.CreateWindow
function M:CreateWindow(...)
  build(self, ...)
  local win = self.win
  local title = CreateFrame("Button", nil, win)
  title:SetPoint("TOPLEFT")
  title:SetPoint("BOTTOMRIGHT", win.title, "BOTTOMRIGHT", 8, -10)
  title:SetScript("OnClick", win.fold)
end
