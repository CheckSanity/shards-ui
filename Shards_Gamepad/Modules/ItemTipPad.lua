local ns = Shards -- the core's namespace (this file is part of a load-on-demand pack)
if not ns.Input:IsPad() or not ns.ItemTip then return end

-- The item card with a gamepad (the base: ItemTip.lua): its bottom row says what the pad's
-- buttons do here (no Shift on a pad).

function ns.ItemTip:HintText()
  local prompt = ns.Pad:PromptFor(GameTooltip:GetOwner())
  return prompt, prompt ~= nil
end
