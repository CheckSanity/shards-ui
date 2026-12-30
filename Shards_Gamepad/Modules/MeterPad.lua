local ns = Shards -- the core's namespace (this file is part of a load-on-demand pack)
if not ns.Input:IsPad() or not ns:GetModule("Meter") then return end

-- The damage meter with a gamepad: it stands right of the action bars, as the chat does left
-- of them, and is never wider than the room there.

local M = ns:GetModule("Meter")

local EDGE, BESIDE = 8, 6 -- to the screen's edge, to the bars
local MIN_W = 180

local size = M.Size
function M:Size()
  local w, rowH = size(self)
  return math.max(MIN_W, math.min(w, math.floor(ns.Pad:BesideBars() - EDGE - BESIDE))), rowH
end

-- the bars were built or resized, or the UI scale or the screen changed
local tick = M.Tick
function M:Tick()
  if math.abs((self:Size()) - (ns.Compat.Plain(self.holder:GetWidth()) or 0)) > 1 then self:ApplySize() end
  tick(self)
end
