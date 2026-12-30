local ns = Shards -- the core's namespace (this file is part of a load-on-demand pack)

-- Item Tooltips: the Shards item card in place of Blizzard's item tooltip
-- (ItemTip.lua), the upgrade verdict (ns.Gear), "you have" counts across
-- characters, and the Shards look for Blizzard's tooltips (SkinTooltip.lua).
-- Hold Shift over an item for Blizzard's own tooltip and its compare.

local ItemTip, TipSkin = ns.ItemTip, ns.ItemTipSkin

local M = ns:NewModule("ItemTips", {
  settings = {
    { section = "Look", pad = "follow" },
    { key = "skin", type = "toggle", label = "Shards look for Blizzard tooltips", default = true, reload = true,
      desc = "Blizzard's tooltips (Shift view, compare, clicked links) on our dark panel, in Inter, with a quality line on items." },

    { section = "Item card", pad = "follow" },
    { key = "card", type = "toggle", label = "Shards item card", default = true,
      desc = "Item tooltips as a Shards card: icon, name, slot and item level, then the item's lines. Hold Shift for Blizzard's tooltip and its side-by-side compare." },
    { key = "owned", type = "toggle", label = "\"You have\" counts", default = true,
      desc = "How many you have in bags, bank, mail and on the auction house, on every character on this realm." },
    { key = "itemId", type = "toggle", label = "Item ID", default = false,
      desc = "The item's ID, small, at the bottom." },

    { section = "Comparison", pad = "follow", toggle = "verdict",
      desc = "Better, worse or about the same as what you wear, with the stats that change; for rings, trinkets and one-hand weapons, each slot on its own. On the item card and on clicked item links." },
    { key = "role", type = "select", label = "Score gear for", default = "auto",
      desc = "How you play this character: which stats count. The same choice as in the setup, the character window and Buff Reminders. From talents: the tree you put the most points in.",
      options = function() return ns.Role:Options() end,
      get = function() return ns.Role:Chosen() or "auto" end,
      set = function(_, v) ns.Role:Set(v) end },
  },
})

-- the card hides Blizzard's tooltip, so its side-by-side compare only with
-- Shift: the game's "always compare items" off while the card is on (put
-- back when it is turned off, here or with the module)
function M:ApplyCompare()
  if self.db.card then
    self:SetCVar("alwaysCompareItems", "0")
  else
    ns.CVars:Restore("alwaysCompareItems")
  end
end

function M:OnEnable()
  ns.Tips:Bridge(function() return M.enabled end) -- Blizzard's tooltip and the card: timed and shown by ns.Tips
  ItemTip:Enable(self)
  if self.db.skin then
    ns.Skin:Register("tooltips", "Tooltips (items, compare)", function() TipSkin:Look() end, nil,
      function() return self.db.skin ~= false end)
  end
  TipSkin:HookItems()
  self:RegisterCallback("ROLE_CHANGED", function() ItemTip:Invalidate() end)
  self:RegisterEvent("BAG_UPDATE_DELAYED", function() ItemTip:Invalidate() end) -- the counts on the card
  self:ApplyCompare()
end

function M:OnSettingChanged(key)
  if key == "card" then self:ApplyCompare() end
  -- card on / off, verdict, role, counts, id: decided and drawn again for what is up
  ItemTip:Invalidate()
  ns.Tips:Resync("settings")
end
