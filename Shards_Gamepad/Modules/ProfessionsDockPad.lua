local ns = Shards -- the core's namespace (this file is part of a load-on-demand pack)
if not ns.Input:IsPad() or not ns.ProfDock then return end

-- The Auction House panel with a gamepad (the base: ProfessionsDock.lua). Blizzard's
-- navigation drives that window, ours included: it can't scroll our list, so the last row
-- turns the page, and it is told when the rows change. The merchant strip's button belongs
-- to the merchant window's walk (Modules/MerchantPad.lua).

local Dock = ns.ProfDock

Dock.noSearch = true -- nothing to type with

local newRow = Dock.Row
function Dock:Row(parent)
  local b = newRow(self, parent)
  b.padShape = "row"
  ns.Pad:Ignore(b.find); ns.Pad:Ignore(b.add) -- A on the row does both
  return b
end

local click = Dock.RowClick
function Dock:RowClick(row)
  if row.turnsPage then
    local list = self.list
    list.offset = list.offset + list.perPage < #self.lines and list.offset + list.perPage or 0
    return self:FillList()
  end
  if row.add:IsShown() then return row.add:Click() end
  click(self, row)
end

local panel = Dock.Panel
function Dock:Panel()
  local had = self.panel
  local p = panel(self)
  if p and not had then
    ns.Pad:Ignore(p.search)
    self.list:EnableMouseWheel(false) -- pages, not lines
  end
  return p
end

local clamp = Dock.Clamp
function Dock:Clamp(list, visible)
  list.perPage = #self.lines > visible and visible > 2 and visible - 1 or nil
  if not list.perPage then return clamp(self, list, visible) end
  if (list.offset or 0) >= #self.lines then list.offset = 0 end
  list.offset = math.floor((list.offset or 0) / list.perPage) * list.perPage
  list.maxOffset = (math.ceil(#self.lines / list.perPage) - 1) * list.perPage
end

function Dock:PadIsPager(k, visible) return self.list.perPage ~= nil and k == visible end

local lineAt = Dock.LineAt
function Dock:LineAt(k, visible)
  if not self:PadIsPager(k, visible) then return lineAt(self, k, visible) end
  local list = self.list
  return { pager = true, header = ("MORE · PAGE %d OF %d"):format(list.offset / list.perPage + 1,
    math.ceil(#self.lines / list.perPage)) }
end

-- a heading is a row with nothing to press: Blizzard's navigation passes it over
local setRow = Dock.SetRow
function Dock:SetRow(row, line)
  setRow(self, row, line)
  row.turnsPage = line.pager
  local skip = line.header ~= nil and not line.pager
  if InCombatLockdown() or (row.padSkipped or false) == skip then return end
  row.padSkipped = skip
  if skip then ns.Pad:Ignore(row) else ns.Pad:Unignore(row) end
end

-- other rows than before: its navigation collects them again
local fill = Dock.FillList
function Dock:FillList()
  fill(self)
  local list = self.list
  if not list or not self.lines then return end
  local sig = #self.lines .. ":" .. list.offset .. ":" .. self.tab
  if sig ~= list.padSig then ns.Pad:Refresh(_G.AuctionHouseFrame) end
  list.padSig = sig
end
