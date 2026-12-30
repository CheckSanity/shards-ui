local ns = Shards -- the core's namespace (this file is part of a load-on-demand pack)

-- Merchant: the window on the kit, and every item on one scrolling list
-- (two columns of rows) in place of Blizzard's 10 per page. Buying stays
-- the game's own calls: right-click buys a stack, Shift-click asks how many,
-- left-click picks the item up (drop it in a bag to buy), Ctrl-click tries
-- it on. Buyback uses the same list: a click buys the item back.
-- With a gamepad: MerchantPad.lua.

local Theme, Kit, Skin = ns.Theme, ns.Kit, ns.Skin
local Plain, IsSecret = ns.Compat.Plain, ns.Compat.IsSecret

local ROW_H, GAP = 36, 4
local COL_MIN = 240 -- a column per this many pixels of width (names fit: two columns)

-- a bigger window than Blizzard's (more columns and rows), by layout preset
local SIZE = {
  desktop = { 640, 560 },
  handheld = { 560, 520 },
}

local function info(i)
  local t = C_MerchantFrame.GetItemInfo(i)
  if t then
    return t.name, t.texture, t.price, t.stackCount, t.numAvailable, t.isPurchasable, t.isUsable, t.hasExtendedCost
  end
end

local function quality(link)
  if not link or IsSecret(link) then return nil end
  local _, _, q = C_Item.GetItemInfo(link)
  return q
end

local qualityRGB = ns.Kit.QualityRGB

-- the price: coins, or the other currencies / items it costs
local function priceText(i, price, extended)
  local parts = {}
  if price and price > 0 then
    table.insert(parts, Kit:Money(price, 11, true))
  end
  if extended and GetMerchantItemCostInfo then
    for j = 1, (GetMerchantItemCostInfo(i) or 0) do
      local tex, value = GetMerchantItemCostItem(i, j)
      if tex and value then table.insert(parts, value .. " |T" .. tex .. ":0|t") end
    end
  end
  return table.concat(parts, "  ")
end

-- "Already known" (recipes, patterns, plans, pets...): read from the item's
-- tooltip lines (C_TooltipInfo, else a hidden scan tooltip). Cached per
-- link; the cache is dropped on every merchant update (you may learn one)
local KNOWN = ITEM_SPELL_KNOWN or "Already known"
local knownCache = {}
local scanTip

local function tooltipHas(i, text)
  if C_TooltipInfo and C_TooltipInfo.GetMerchantItem then
    local ok, data = pcall(C_TooltipInfo.GetMerchantItem, i)
    if ok and type(data) == "table" and type(data.lines) == "table" then
      for _, line in ipairs(data.lines) do
        local t = line.leftText
        if t and not IsSecret(t) and t == text then return true end
      end
      return false
    end
  end
  if not scanTip then scanTip = CreateFrame("GameTooltip", nil, UIParent, "GameTooltipTemplate") end
  scanTip:SetOwner(UIParent, "ANCHOR_NONE")
  scanTip:ClearLines()
  if not pcall(scanTip.SetMerchantItem, scanTip, i) then return false end
  local found = false
  for _, r in ipairs({ scanTip:GetRegions() }) do
    if r.GetObjectType and r:GetObjectType() == "FontString" then
      local t = r:GetText()
      if t and not IsSecret(t) and t == text then found = true break end
    end
  end
  scanTip:Hide()
  return found
end

local function alreadyKnown(i, link)
  if not link or IsSecret(link) then return false end
  local v = knownCache[link]
  if v == nil then
    v = tooltipHas(i, KNOWN)
    knownCache[link] = v
  end
  return v
end

-- The module: on = this merchant window (turning it off needs a reload:
-- the skin's hooks can't be taken back). Nothing to set.
local M = ns:NewModule("Merchant", {})

local function paintRow(row)
  row.bg:SetColorTexture(Theme:Color(row.hover and "rowHover" or "row"))
end

-- the item's tooltip, its owner already set
function M:FillTooltip(row)
  if self.mode == "buyback" then GameTooltip:SetBuybackItem(row.index) else GameTooltip:SetMerchantItem(row.index) end
  GameTooltip:Show()
end

function M:RowEnter(row)
  row.hover = true; paintRow(row)
  if not row.index then return end
  GameTooltip:SetOwner(row, "ANCHOR_RIGHT")
  self:FillTooltip(row)
  -- the game's buy cursor (try-on cursor with the dress-up key)
  if IsModifiedClick("DRESSUP") then ShowInspectCursor()
  elseif not pcall(SetCursor, "BUY_CURSOR") then ResetCursor() end
  row.buyCursor = true
end

function M:RowLeave(row)
  row.hover = false; paintRow(row)
  GameTooltip:Hide()
  row.buyCursor = nil
  ResetCursor()
end

function M:Row(parent)
  local b = CreateFrame("Button", nil, parent)
  b:SetHeight(ROW_H)
  b:RegisterForClicks("LeftButtonUp", "RightButtonUp")
  b:RegisterForDrag("LeftButton")
  b.bg = b:CreateTexture(nil, "BACKGROUND")
  b.bg:SetAllPoints()
  b.slot = Kit:ItemSlot(b, ROW_H - 6)
  b.slot:SetPoint("LEFT", 3, 0)
  b.name = Theme:CreateFontString(b, 12, "OVERLAY", nil, "semibold")
  b.name:SetPoint("TOPLEFT", b.slot, "TOPRIGHT", 8, -2)
  b.name:SetPoint("RIGHT", -4, 0)
  b.name:SetJustifyH("LEFT")
  b.name:SetWordWrap(false)
  b.price = Theme:CreateFontString(b, 11, "OVERLAY", nil, "medium")
  b.price:SetPoint("BOTTOMLEFT", b.slot, "BOTTOMRIGHT", 8, 2)
  b.price:SetPoint("RIGHT", -4, 0)
  b.price:SetJustifyH("LEFT")
  b.price:SetWordWrap(false)
  Theme:Paint(b, paintRow)
  b:SetScript("OnEnter", function(self) M:RowEnter(self) end)
  b:SetScript("OnLeave", function(self) M:RowLeave(self) end)
  -- the cursor follows the dress-up key while you point
  b:SetScript("OnUpdate", function(self)
    if not self.buyCursor then return end
    if IsModifiedClick("DRESSUP") then ShowInspectCursor() else pcall(SetCursor, "BUY_CURSOR") end
  end)
  b:SetScript("OnDragStart", function(self) if self.index and M.mode ~= "buyback" then PickupMerchantItem(self.index) end end)
  b:SetScript("OnClick", function(self, button) ns:SafeCall("Merchant:click", M.Click, M, self, button) end)
  return b
end

function M:Click(row, button)
  local i = row.index
  if not i then return end
  -- buyback: any click buys it back (a chat link with Shift while typing)
  if self.mode == "buyback" then
    local link = GetBuybackItemLink and GetBuybackItemLink(i)
    if link and HandleModifiedItemClick and HandleModifiedItemClick(link) then return end
    if BuybackItem then BuybackItem(i) end
    return
  end
  local link = GetMerchantItemLink(i)
  if link and HandleModifiedItemClick and HandleModifiedItemClick(link) then return end
  if IsModifiedClick("SPLITSTACK") and self:BuyStack(row) then return end
  if button == "RightButton" then
    BuyMerchantItem(i)
  else
    PickupMerchantItem(i)
  end
end

-- "how many?": Blizzard's stack split window, buying the amount chosen.
-- False when the item doesn't come in stacks.
function M:StackMax(row)
  local i = row and row.index
  if not i or self.mode == "buyback" then return 1 end
  return GetMerchantItemMaxStack and GetMerchantItemMaxStack(i) or 1
end

function M:BuyStack(row)
  local max = self:StackMax(row)
  if max <= 1 or not (StackSplitFrame and StackSplitFrame.OpenStackSplitFrame) then return false end
  local i = row.index
  local _, _, _, stack = info(i)
  row.SplitStack = function(_, amount) BuyMerchantItem(i, amount) end
  StackSplitFrame:OpenStackSplitFrame(max, row, "BOTTOMLEFT", "TOPLEFT", stack)
  return true
end

function M:Build()
  local mf = _G.MerchantFrame
  local list = CreateFrame("Frame", nil, mf)
  -- a fixed box inside the window: under the title row and filter, above
  -- the repair / money area (Blizzard's page buttons move between builds)
  list:SetPoint("TOPLEFT", mf, "TOPLEFT", Skin.PAD, -(Skin.TITLE_H + 36))
  list:SetPoint("BOTTOMRIGHT", mf, "BOTTOMRIGHT", -(Skin.PAD + 6), 92)
  list:SetFrameLevel(mf:GetFrameLevel() + 5)
  list:EnableMouseWheel(true)
  list.rows = {}
  list.offset = 0
  list:SetScript("OnMouseWheel", function(self, delta)
    self.offset = math.max(0, math.min(self.maxOffset or 0, self.offset - delta))
    M:Fill()
  end)
  list:SetScript("OnSizeChanged", function() M:Layout(); M:Fill() end)
  -- a thin thumb on the right edge
  list.thumb = list:CreateTexture(nil, "OVERLAY")
  list.thumb:SetWidth(3)
  Theme:Paint(list.thumb, function(t) t:SetColorTexture(Theme:Color("selected")) end)
  list.empty = Kit:Text(list, "muted")
  list.empty:SetPoint("CENTER")
  self.list = list
  self:Layout()
end

-- as many rows as fit: two columns
function M:Layout()
  local list = self.list
  local h = Plain(list:GetHeight()) or 0
  local w = Plain(list:GetWidth()) or 0
  if h < ROW_H or w < 100 then
    -- not laid out yet: try again next frame
    if not self.retry then
      self.retry = true
      C_Timer.After(0, function()
        M.retry = nil
        if list:IsVisible() then M:Layout(); M:Fill() end
      end)
    end
    return
  end
  local perCol = math.max(1, math.floor((h + GAP) / (ROW_H + GAP)))
  local COLS = math.max(1, math.floor((w - 8 + GAP) / (COL_MIN + GAP)))
  list.cols = COLS
  list.lines = perCol
  list.perPage = perCol * COLS
  local colW = (w - 8 - GAP * (COLS - 1)) / COLS
  for i = 1, list.perPage do
    local row = list.rows[i] or self:Row(list)
    list.rows[i] = row
    local col = (i - 1) % COLS
    local line = math.floor((i - 1) / COLS)
    row:ClearAllPoints()
    row:SetPoint("TOPLEFT", list, "TOPLEFT", col * (colW + GAP), -line * (ROW_H + GAP))
    row:SetSize(colW, ROW_H)
  end
  for i = list.perPage + 1, #list.rows do list.rows[i]:Hide() end
end

function M:Fill()
  local list = self.list
  if not list or not list:IsShown() or not list.perPage then return end
  local buyback = self.mode == "buyback"
  local n = (buyback and GetNumBuybackItems and GetNumBuybackItems()) or (not buyback and GetMerchantNumItems()) or 0
  local COLS = list.cols or 2
  local lines = math.ceil(n / COLS)
  local visibleLines = list.perPage / COLS
  list.maxOffset = math.max(0, lines - visibleLines)
  list.offset = math.min(list.offset, list.maxOffset)
  for k = 1, list.perPage do
    local row = list.rows[k]
    local i = list.offset * COLS + k
    if i <= n then
      local name, texture, price, stack, numAvailable, _, isUsable, extended
      local link
      if buyback then
        local usable
        name, texture, price, stack, numAvailable, usable = GetBuybackItemInfo(i)
        isUsable = usable
        link = GetBuybackItemLink and GetBuybackItemLink(i)
      else
        name, texture, price, stack, numAvailable, _, isUsable, extended = info(i)
        link = GetMerchantItemLink(i)
      end
      local q = quality(link)
      local known = not buyback and alreadyKnown(i, link)
      row.index = i
      row.slot:SetItem(texture, q, (stack or 1) > 1 and stack or nil)
      -- known: grey icon and name, "Known" after the price; can't use: red tint
      row.slot.icon:SetDesaturated(known and true or false)
      local tint = (isUsable == false and not known) and 0.35 or 1
      row.slot.icon:SetVertexColor(1, tint, tint)
      row.name:SetText(name or "")
      if known then row.name:SetTextColor(Theme:Color("textMuted"))
      elseif q and q >= 1 then row.name:SetTextColor(qualityRGB(q)) else row.name:SetTextColor(Theme:Color("text")) end
      local p = priceText(i, price, extended)
      if numAvailable and numAvailable > 0 then p = p .. "  |cff8a8a8a(" .. numAvailable .. ")|r" end
      if known then p = p .. "  " .. Theme:Escape("textMuted") .. "Known|r" end
      row.price:SetText(p)
      row:SetAlpha((known or isUsable == false) and 0.6 or 1)
      row:Show()
    else
      row.index = nil
      row:Hide()
    end
  end
  -- the thumb shows where you are when there's more than fits
  local th = Plain(list:GetHeight()) or 0
  if list.maxOffset > 0 and th > 0 then
    local size = math.max(16, th * visibleLines / lines)
    local y = (th - size) * (list.offset / list.maxOffset)
    list.thumb:ClearAllPoints()
    list.thumb:SetPoint("TOPRIGHT", list, "TOPRIGHT", 6, -y)
    list.thumb:SetHeight(size)
    list.thumb:Show()
  else
    list.thumb:Hide()
  end
  list.empty:SetText(n == 0 and (buyback and "Nothing to buy back" or "Nothing for sale") or "")
end

-- Blizzard's slots and paging, shown again by each of its updates
function M:HideGrid()
  for i = 1, (BUYBACK_ITEMS_PER_PAGE or 12) do
    local item = _G["MerchantItem" .. i]
    if item then item:Hide() end
  end
  for _, name in ipairs({ "MerchantPrevPageButton", "MerchantNextPageButton", "MerchantPageText" }) do
    if _G[name] then _G[name]:Hide() end
  end
end

function M:Update()
  local mf = _G.MerchantFrame
  -- Blizzard updates its window on every bag change, closed or not; opening it brings us here again
  if not mf:IsVisible() then return end
  self.updates = (self.updates or 0) + 1
  wipe(knownCache)
  -- both tabs use our list: Buy (the merchant's items) and Buyback
  local mode = (mf.selectedTab or 1) == 2 and "buyback" or "buy"
  if mode ~= self.mode and self.list then self.list.offset = 0 end
  self.mode = mode
  if not self.list then self:Build() end
  self.list:Show()
  self:HideGrid()
  self:Layout()
  self:Fill()
end

-- the buyback tab: Blizzard's slots, our rows
local function skinItems()
  for i = 1, (BUYBACK_ITEMS_PER_PAGE or 12) do
    local item = _G["MerchantItem" .. i]
    if item then
      Skin:Strip(item)
      Skin:ItemButton(item.ItemButton)
      if item.Name then Skin:Text(item.Name, "label") end
    end
  end
  if _G.MerchantBuyBackItem then
    Skin:Strip(_G.MerchantBuyBackItem)
    Skin:ItemButton(_G.MerchantBuyBackItem.ItemButton)
  end
end

-- the same parts for good, once (the mouse: hidden at once, no one-frame
-- flash of its grid when switching)
function M:HideParts(parts)
  for _, w in ipairs(parts) do
    w:HookScript("OnShow", function(self) self:Hide() end)
    if not w:GetName():match("^MerchantItem%d") then w:Hide() end
  end
end

-- the window dressed, once; false: Blizzard's isn't there yet
function M:BuildSkin()
  local mf = _G.MerchantFrame
  if not mf then return false end
  Skin:Window(mf)
  -- bigger, and where you want it: Blizzard places panels at the screen
  -- edge each time they open, so our spot is pinned (looks and layout only;
  -- the merchant window isn't a protected frame)
  local preset = ns.Input:Layout()
  local size = SIZE[preset] or SIZE.desktop
  mf:SetSize(size[1], size[2])
  hooksecurefunc(mf, "SetWidth", function(self) if not self.skinSizing and self:GetWidth() ~= size[1] then self.skinSizing = true; self:SetWidth(size[1]); self.skinSizing = nil end end)
  Skin:InRow(mf, "npc") -- docs/WINDOWS.md
  for _, name in ipairs({ "MerchantMoneyInset", "MerchantMoneyBg", "MerchantExtraCurrencyBg", "MerchantExtraCurrencyInset", "BuybackBG" }) do
    Skin.Hide(_G[name])
  end
  if _G.MerchantMoneyInset then Skin:Strip(_G.MerchantMoneyInset) end
  skinItems()
  for i = 1, 2 do Skin:Tab(_G["MerchantFrameTab" .. i], mf) end
  Skin:TabsTop(mf, { _G.MerchantFrameTab1, _G.MerchantFrameTab2 })
  -- Blizzard's slots, its paging and its "last sold item" slot on the Buy
  -- tab (our list shows both tabs, the Buyback tab lists everything sold).
  local parts = {}
  for i = 1, (BUYBACK_ITEMS_PER_PAGE or 12) do parts[#parts + 1] = _G["MerchantItem" .. i] end
  for _, name in ipairs({ "MerchantPrevPageButton", "MerchantNextPageButton", "MerchantPageText", "MerchantBuyBackItem" }) do
    parts[#parts + 1] = _G[name]
  end
  self:HideParts(parts)
  for _, name in ipairs({ "MerchantRepairAllButton", "MerchantRepairItemButton", "MerchantGuildBankRepairButton", "MerchantSellAllJunkButton" }) do
    local b = _G[name]
    if b then
      local r = b.GetRegions and b:GetRegions()
      if r and r.SetAlpha then r:SetAlpha(0) end
      if b.Icon then b.Icon:SetTexCoord(0.08, 0.92, 0.08, 0.92) end
    end
  end
  if StackSplitFrame then
    Skin:Strip(StackSplitFrame)
    if not StackSplitFrame.skinPanel then
      local p = CreateFrame("Frame", nil, StackSplitFrame, "BackdropTemplate")
      p:SetAllPoints()
      p:SetFrameLevel(math.max(0, StackSplitFrame:GetFrameLevel() - 1))
      Kit:Panel(p)
      StackSplitFrame.skinPanel = p
    end
    Skin:Button(StackSplitFrame.OkayButton, "primary")
    Skin:Button(StackSplitFrame.CancelButton, "secondary")
  end
  if MerchantFrame_UpdateMerchantInfo then
    hooksecurefunc("MerchantFrame_UpdateMerchantInfo", function() ns:SafeCall("Merchant:update", M.Update, M) end)
  end
  if MerchantFrame_UpdateBuybackInfo then
    hooksecurefunc("MerchantFrame_UpdateBuybackInfo", function() ns:SafeCall("Merchant:update", M.Update, M) end)
  end
  -- our own triggers too (the Blizzard function names differ between
  -- builds): run just after Blizzard's own handlers, so its grid is hidden
  -- whatever path it took to show it
  local function soon() C_Timer.After(0, function() ns:SafeCall("Merchant:update", M.Update, M) end) end
  local ev = CreateFrame("Frame")
  for _, e in ipairs({ "MERCHANT_SHOW", "MERCHANT_UPDATE", "MERCHANT_FILTER_ITEM_UPDATE", "GET_ITEM_INFO_RECEIVED" }) do
    pcall(ev.RegisterEvent, ev, e)
  end
  ev:SetScript("OnEvent", function() if mf:IsShown() then soon() end end)
  mf:HookScript("OnShow", function() if M.list then M.list.offset = 0 end; soon() end)
  for i = 1, 2 do
    local tab = _G["MerchantFrameTab" .. i]
    if tab then tab:HookScript("OnClick", function() ns:SafeCall("Merchant:update", M.Update, M); soon() end) end
  end
  M.updates = 0
end

-- /shards merchant: what the list sees (to find layout trouble on a build)
function M:Report()
  local mf = _G.MerchantFrame
  local list = self.list
  local function size(f) if not f then return "nil" end local w, h = f:GetSize(); return string.format("%.0fx%.0f", Plain(w) or -1, Plain(h) or -1) end
  ns:Print(("merchant %s shown=%s tab=%s updates=%d items=%d"):format(size(mf), tostring(mf and mf:IsShown()),
    tostring(mf and mf.selectedTab), self.updates or 0, GetMerchantNumItems and GetMerchantNumItems() or -1))
  if not list then return ns:Print("list: not built (no update ran)") end
  ns:Print(("list %s shown=%s perPage=%s offset=%s rows=%d"):format(size(list), tostring(list:IsShown()),
    tostring(list.perPage), tostring(list.offset), #list.rows))
  for i = 1, math.min(4, #list.rows) do
    local r = list.rows[i]
    local p, rel, rp, x, y = r:GetPoint(1)
    ns:Print(("row%d %s %s %s %.0f,%.0f shown=%s idx=%s"):format(i, size(r), tostring(p), tostring(rp), x or 0, y or 0,
      tostring(r:IsShown()), tostring(r.index)))
  end
  local b1 = _G.MerchantItem1
  ns:Print("MerchantItem1 shown=" .. tostring(b1 and b1:IsShown()))
end

function M:OnEnable()
  ns.MerchantSkin = self -- /shards merchant
  Skin:Register("merchant", "Merchant (all items on one list)", function() return M:BuildSkin() end)
end
