local ns = Shards -- the core's namespace (this file is part of a load-on-demand pack)
if not ns.Input:IsPad() or not ns:GetModule("Merchant") then return end

-- Merchant with a gamepad (the base: Merchant.lua). Shards moves the focus itself
-- (ns.Pad:Attach, docs/PAD_FLOW.md):
--
--   D-pad, left stick   the list, then Blizzard's repair and sell buttons
--   right stick         scrolls the list
--   A                   buys the item (buys it back on the Buyback tab)
--   X                   how many (Blizzard's window)
--   Y                   items for your class / all items (Blizzard's filter)
--   LB / RB             Buy and Buyback: Blizzard's own tab keys

local M = ns:GetModule("Merchant")
local Kit, Theme = ns.Kit, ns.Theme

--------------------------------------------------------------------------
-- The list
--------------------------------------------------------------------------

-- focus shows as the pad's marker (no hover colour) and there is no cursor to dress
function M:RowEnter(row)
  if not row.index then return end
  if not ns.Pad:AnchorTooltip(GameTooltip, row) then GameTooltip:SetOwner(row, "ANCHOR_RIGHT") end
  self:FillTooltip(row)
end

-- no cursor to carry an item to a bag either: every click buys
local click = M.Click
function M:Click(row) click(self, row, "RightButton") end

local function rowActions(row)
  if not row.index then return {} end
  local out = { PAD1 = { M.mode == "buyback" and "Buy back" or "Buy", function() row:Click("LeftButton") end } }
  if M:StackMax(row) > 1 then out.PAD3 = { "Buy more", function() M:BuyStack(row) end } end
  return out
end

local function rowStep(row, step)
  return ns.Pad:ListStep(M.list, row, step, function() M:Fill() end)
end

local newRow = M.Row
function M:Row(parent)
  local row = newRow(self, parent)
  row.padShape, row.padClip, row.padHome = "row", parent, "list"
  row.padActions, row.padStep = rowActions, rowStep
  return row
end

--------------------------------------------------------------------------
-- Blizzard's parts
--------------------------------------------------------------------------

-- Its navigation watches these buttons: a Hide() from our code makes it move its
-- focus inside our call, and its state is tainted (gamepad targeting refused).
-- They stay shown, unseen, the mouse off and out of its navigation.
function M:HideGrid() end
function M:HideParts(parts)
  for _, w in ipairs(parts) do
    ns.Pad:Quiet(w)
    if w.EnableMouse then w:EnableMouse(false) end
    local b = w.ItemButton
    if b and b.EnableMouse then b:EnableMouse(false) end
    if w.IsObjectType and w:IsObjectType("Frame") then ns.Pad:Ignore(w) end
  end
end

-- Its repair and sell buttons: an unseen frame of ours over each takes the focus,
-- and A is bound to Blizzard's button itself (`secure` below), so its code runs as its own.
local function repairCost()
  local cost = GetRepairAllCost and ns.Compat.Plain((GetRepairAllCost()))
  return cost and cost > 0 and Kit:Money(cost, 12) or nil
end
local BUTTONS = {
  { "MerchantSellAllJunkButton", "Sell junk", function() return SELL_ALL_JUNK_ITEMS or "Sell all junk" end },
  { "MerchantRepairItemButton", "Repair one", function() return REPAIR_AN_ITEM or "Repair an item" end },
  { "MerchantRepairAllButton", "Repair all", function() return REPAIR_ALL_ITEMS or "Repair all items" end, repairCost },
  { "MerchantGuildBankRepairButton", "Guild repair", function() return GUILDBANK_REPAIR or "Repair from the guild bank" end, repairCost },
}

local function cover(parent, def)
  local over = _G[def[1]]
  if not over then return end
  local x = CreateFrame("Frame", nil, parent)
  x:SetAllPoints(over)
  x.over, x.padInfo, x.padHome = over, true, "buttons"
  -- (the press itself is the secure binding's)
  x.padActions = function() return over:IsEnabled() and { PAD1 = { def[2] } } or {} end
  x:SetScript("OnEnter", function(self)
    if not ns.Pad:AnchorTooltip(GameTooltip, self) then GameTooltip:SetOwner(self, "ANCHOR_RIGHT") end
    GameTooltip:SetText(def[3](), Theme:Color("text"))
    local more = def[4] and def[4]()
    if more then GameTooltip:AddLine(more, 1, 1, 1) end
    GameTooltip:Show()
  end)
  x:SetScript("OnLeave", function() GameTooltip:Hide() end)
  return x
end

-- Blizzard's filter opens on "your class"; its menu is for a mouse, so Y switches
local function filterAction()
  if not (SetMerchantFilter and GetMerchantFilter and LE_LOOT_FILTER_ALL and LE_LOOT_FILTER_CLASS) then return end
  if M.mode == "buyback" or (C_GameRules and Enum.GameRule and Enum.GameRule.MerchantFilterDisabled
    and C_GameRules.IsGameRuleActive(Enum.GameRule.MerchantFilterDisabled)) then return end
  local all = GetMerchantFilter() == LE_LOOT_FILTER_ALL
  return { all and "My class only" or "Show all", function()
    SetMerchantFilter(all and LE_LOOT_FILTER_CLASS or LE_LOOT_FILTER_ALL)
    M.list.offset = 0
    M.walk:Reset()
    M:Update()
  end }
end

--------------------------------------------------------------------------
-- The window
--------------------------------------------------------------------------

-- buttons other modules put on this window: Professions' "Buy missing", Vendor's "Sell junk"
local function guests()
  local strip = ns.ProfDock and ns.ProfDock.strip
  local vendor = ns:GetModule("Vendor")
  return { strip and strip.buy or false, vendor and vendor.prompt or false }
end

function M:PadItems()
  local out = {}
  for _, row in ipairs(self.list.rows) do if row:IsShown() and row.index then out[#out + 1] = row end end
  for _, x in ipairs(self.padButtons) do if x.over:IsVisible() then out[#out + 1] = x end end
  for _, b in ipairs(guests()) do if b and b:IsVisible() then out[#out + 1] = b end end
  return out
end

function M:PadSetup(mf)
  local ui = CreateFrame("Frame", nil, mf)
  ui:SetAllPoints()
  ui:SetFrameLevel(mf:GetFrameLevel() + 5)
  local list = self.list
  list:SetParent(ui)
  list:SetFrameLevel(ui:GetFrameLevel() + 1)
  self.padButtons = {}
  for _, def in ipairs(BUTTONS) do self.padButtons[#self.padButtons + 1] = cover(ui, def) end
  ns.Pad:Quiet(mf.FilterDropdown) -- Y

  local function pressed(cur) return cur and cur.over and cur.over:IsEnabled() and cur.over or nil end
  self.walk = ns.Pad:Attach(mf, {
    drive = "ours",
    ui = ui,
    items = function() return self:PadItems() end,
    first = function() return list.rows[1] and list.rows[1]:IsShown() and list.rows[1] or nil end,
    actions = function() return { PAD4 = filterAction() } end,
    free = { "PADLSHOULDER", "PADRSHOULDER" }, -- Blizzard's own tab keys
    hints = function() return { PADLSHOULDER = "", PADRSHOULDER = "Tabs" } end,
    covers = function()
      local out = { mf.FilterDropdown }
      for _, x in ipairs(self.padButtons) do out[#out + 1] = x.over end
      return out
    end,
    secure = { PAD1 = { label = "Select", match = function(cur) return pressed(cur) ~= nil end, target = pressed } },
    closeButton = function() return mf.CloseButton or _G.MerchantFrameCloseButton end,
  })
  ns.Pad:Quiet(_G.MerchantPageTurnIndicatorLeft)
  ns.Pad:Quiet(_G.MerchantPageTurnIndicatorRight)
  mf:HookScript("OnShow", function() self.walk:Reset() end)
end

local skin = M.BuildSkin
function M:BuildSkin()
  if skin(self) == false then return false end
  if not self.list then self:Build() end
  self:PadSetup(_G.MerchantFrame)
end

local update = M.Update
function M:Update()
  local mode = self.mode
  update(self)
  if not self.walk then return end
  if mode ~= self.mode then return self.walk:Reset() end
  -- the row in focus may hold another item now (one bought out, one bought back): its card
  local at = self.walk.at
  if at and at.index and at:IsVisible() and ns.Pad:IsFocused(at) then self:RowEnter(at) end
end
