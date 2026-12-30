local ns = Shards -- the core's namespace (this file is part of a load-on-demand pack)
if not ns.Input:IsPad() or not ns:GetModule("QuestTracker") then return end

-- The quest list with a gamepad (the base: QuestTracker.lua): the focus button brings the pad
-- here when no window is open (Core/Panels.lua).
--
--   A   the quest on the map     X   direction: the arrow points to it
--   Y   its menu: details, pin, track, share, abandon
--   B   back to the game

local M = ns:GetModule("QuestTracker")

-- while the pad is in it the list is as if pointed at: full strength, its panel behind it,
-- unfolded, and the rows don't change places
local pointed = M.Pointed
function M:Pointed() return self.padOpen or pointed(self) end

local folded = M.Folded
function M:Folded() return not self.padOpen and folded(self) end

local function rowActions(row)
  local q = row.quest
  if not q then return {} end
  return {
    PAD1 = { "Map", function() M:OpenDetails(q) end },
    PAD3 = { M.directionId == q.id and "No direction" or "Direction", function() M:ToggleDirection(q) end },
    PAD4 = { "More", function() M:Click(row, "RightButton") end },
  }
end

local newRow = M.Row
function M:Row(i)
  local r = newRow(self, i)
  if not r.padActions then r.padShape, r.padActions = "row", rowActions end
  return r
end

local function turn(on)
  M.padOpen = on or nil
  M.frame.sf:SetVerticalScroll(0)
  M:Refresh()
end

local build = M.Build
function M:Build()
  build(self)
  local f = self.frame
  f.sf.padScroll = function(y) self:ScrollBy(y - (f.sf:GetVerticalScroll() or 0)) end
  f.moreBtn.padShape = "row"
  f.moreBtn.padActions = function(b) return { PAD1 = { "Show", function() b:Click() end } } end
  ns.Pad:AddPanel({
    order = 2, label = "Quests", over = f,
    ready = function() return f:IsShown() and #(self.list or {}) > 0 end,
    open = function() turn(true) end,
    close = function() turn(false) end,
    items = function()
      local out = {}
      for _, r in ipairs(self.rows) do if r:IsShown() then out[#out + 1] = r end end
      if f.moreBtn:IsShown() then out[#out + 1] = f.moreBtn end
      return out
    end,
    first = function()
      for _, r in ipairs(self.rows) do
        if r:IsShown() and r.quest and r.quest.id == self.focusId then return r end
      end
      return self.rows[1]
    end,
  })
end
