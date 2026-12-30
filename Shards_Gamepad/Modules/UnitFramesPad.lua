local ns = Shards -- the core's namespace (this file is part of a load-on-demand pack)
if not ns.Input:IsPad() or not ns:GetModule("UnitFrames") then return end

-- Unit Frames with a gamepad: there is no Edit Mode, so the numbers on the two frames you read
-- in a fight are one row of the settings ("Health numbers").

local M = ns:GetModule("UnitFrames")

local UNITS = { player = true, target = true }

local layoutFor = M.LayoutFor
function M:LayoutFor(key, raw)
  local L = layoutFor(self, key, raw)
  if L and not raw and UNITS[key] and self.db.healthNumbers then L.value = self.db.healthNumbers end
  return L
end

local changed = M.OnSettingChanged
function M:OnSettingChanged(key, value)
  if key ~= "healthNumbers" then return changed(self, key, value) end
  for unit in pairs(UNITS) do self:ApplyUnit(unit) end
end
