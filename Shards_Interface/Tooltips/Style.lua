local ns = Shards -- the core's namespace (this file is part of a load-on-demand pack)

-- Shared look for the Shards tooltip cards (unit, object): the same plate as
-- every other tooltip (Theme:ApplyTooltip), so world, button and item
-- tooltips all read as one.

local Theme = ns.Theme

local S = {}
ns.TooltipStyle = S

S.PAD_X, S.PAD_Y = 8, 6 -- inside the card

function S:Glass(f)
  return Theme:ApplyTooltip(f)
end

-- a world tooltip: the Tooltips module placed it for the world, or it is
-- owned by the world in Blizzard's placement
function S:IsWorld(module, tip)
  if module and module:IsWorldTooltip(tip) then return true end
  local owner = tip.GetOwner and tip:GetOwner()
  return owner == UIParent or owner == WorldFrame
end

-- a card sits exactly where Blizzard's tooltip is (it may follow the
-- cursor). Called every frame: re-anchors only when the spot or scale moved,
-- so a still tooltip costs no layout work.
function S:Follow(frame, tip)
  local p, rel, rp, x, y = tip:GetPoint(1)
  local scale = tip:GetScale()
  local last = frame.shFollow
  if not last then last = {}; frame.shFollow = last end
  if p and (p ~= last[1] or rel ~= last[2] or rp ~= last[3] or x ~= last[4] or y ~= last[5]) then
    last[1], last[2], last[3], last[4], last[5] = p, rel, rp, x, y
    frame:ClearAllPoints()
    frame:SetPoint(p, rel, rp, x, y)
  end
  if scale ~= last.scale then
    last.scale = scale
    frame:SetScale(scale)
  end
end
