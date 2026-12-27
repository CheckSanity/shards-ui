local ns = Shards -- the core's namespace (this file is part of a load-on-demand pack)

-- Loot window: our own window for a corpse, chest or catch, in place of
-- Blizzard's LootFrame (board "Loot window").
--   fast loot   when the game would auto-loot (its setting, Shift reverses
--               it), take every slot at once; the window only appears for
--               what is left: bags full, bind on pickup, rolls, master loot
--   window      title = the source, rows = icon with quality line, name in
--               quality colour, type / item level / quest / junk value,
--               gear verdict; Take all in the footer
--   at          the cursor (first row under it) or a fixed spot (drag the title row)
--   bind        bind-on-pickup asks for a second click on the row instead of
--               Blizzard's popup (solo: confirmed by itself, a setting)
--   master loot click a row: our menu of candidates in class colours

local M = ns:GetModule("Loot")
local Theme, Kit = ns.Theme, ns.Kit
local Plain, IsSecret = ns.Compat.Plain, ns.Compat.IsSecret

local W = 200
local ROW_H = { desktop = 36, handheld = 38 }
local ICON = { desktop = 30, handheld = 24 }
local TEXT_H = { desktop = 28, handheld = 32 } -- name and details together, top to bottom
local POINTS = {
  desktop = { "LEFT", "LEFT", 360, 80 },
  handheld = { "LEFT", "LEFT", 300, 50 },
}
local SHOW_DELAY = 0.25  -- fast loot: what's still there after this shows the window
local SLOT_MONEY, SLOT_CURRENCY = 2, 3

local getInfo = C_Item.GetItemInfo

local function preset() return ns.Input:Layout() == "handheld" and "handheld" or "desktop" end

local qualityRGB = ns.Kit.QualityRGB

local function inGroup() return (IsInGroup and IsInGroup()) or (GetNumGroupMembers and GetNumGroupMembers() > 0) end

-- I am the master looter and this quality goes through the list
local function masterLoots(quality)
  local method, partyID = C_PartyInfo.GetLootMethod()
  if Plain(method) ~= Enum.LootMethod.Masterlooter or Plain(partyID) ~= 0 then return false end
  local threshold = GetLootThreshold and Plain(GetLootThreshold()) or 2
  return (quality or 0) >= threshold
end

--------------------------------------------------------------------------
-- Slots
--------------------------------------------------------------------------

-- what one loot slot holds now (nil when it has been taken)
local function readSlot(i)
  local texture, name, count, _, quality, locked, isQuest, _, isActive = GetLootSlotInfo(i)
  if not texture then return nil end
  local s = {
    slot = i, texture = texture, name = name,
    count = Plain(count) or 1, quality = Plain(quality), locked = Plain(locked),
    quest = Plain(isQuest), questActive = Plain(isActive),
    kind = GetLootSlotType and Plain(GetLootSlotType(i)) or 1,
  }
  local link = GetLootSlotLink(i)
  if link and not IsSecret(link) then
    s.link = link
    local _, _, q, ilvl, _, itemType, subType, _, equipLoc, _, price = getInfo(link)
    s.quality = s.quality or q
    s.ilvl = (equipLoc and equipLoc ~= "" and equipLoc ~= "INVTYPE_BAG") and ilvl or nil
    s.type = (subType and subType ~= "" and subType) or itemType
    s.price = price
  end
  return s
end

function M:ReadLoot()
  local list = {}
  for i = 1, (GetNumLootItems and GetNumLootItems()) or 0 do
    local s = readSlot(i)
    if s then
      local old = self.lootSlots and self.lootSlots[i]
      s.confirm = old and old.confirm  -- waiting for the second click
      table.insert(list, s)
    end
  end
  self.lootList = list
  self.lootSlots = {}
  for _, s in ipairs(list) do self.lootSlots[s.slot] = s end
  return list
end

-- take one slot; master loot and locked slots are left alone
function M:TakeSlot(s)
  if not s or s.locked then
    self:Debug("loot take: skipped", s and "locked" or "no slot")
    return
  end
  if s.kind ~= SLOT_MONEY and masterLoots(s.quality) then
    self:Debug("loot take: master loot, slot", s.slot)
    return
  end
  if s.confirm then
    self:Debug("loot take: confirm bind, slot", s.slot)
    if ConfirmLootSlot then ConfirmLootSlot(s.slot) end
    return
  end
  self:Debug("loot take: LootSlot", s.slot, "kind", s.kind, "quality", s.quality,
    "combat:", InCombatLockdown() and "yes" or "no", "open:", self.lootOpen and "yes" or "no")
  LootSlot(s.slot)
end

function M:TakeAll(fast)
  local list = self:ReadLoot()
  for n = #list, 1, -1 do
    local s = list[n]
    local skip = fast and self.db.leaveJunk and s.quality == 0 and s.kind ~= SLOT_MONEY
    if not skip and not s.confirm then self:TakeSlot(s) end
  end
end

--------------------------------------------------------------------------
-- The window
--------------------------------------------------------------------------

function M:CreateLootWindow()
  local key = preset()
  self.lootRowH, self.lootIcon = ROW_H[key], ICON[key]
  local f = Kit:Window("ShardsLootFrame", { width = W, height = 120, strata = "DIALOG",
    mover = { key = "LootWindow", label = "Loot window", point = POINTS[key], window = true, anchor = "TOP" } })
  self.lootMover = ns.Movers:Get("LootWindow")
  -- the saved spot is measured on a typical size; the window hangs from its top
  if self.lootMover then self.lootMover:SetSize(W, Kit.TITLE_H + 4 + 4 * self.lootRowH + 52) end
  f.titleBar.title:SetWordWrap(false)
  f.titleBar.title:SetPoint("RIGHT", f.close, "LEFT", -34, 0)
  f.titleBar.subtitle:ClearAllPoints()
  f.titleBar.subtitle:SetPoint("RIGHT", f.close, "LEFT", -8, 0)
  f.rows = {}
  f.close:SetScript("OnClick", function() f:Hide() end)
  f:SetScript("OnHide", function()
    Kit:CloseMenu()
    if self.lootOpen and CloseLoot then CloseLoot() end
  end)
  local ft = f:Footer()
  f.takeAll = ft:AddRight(Kit:Button(ft, TAKE_ALL or "Take all", "primary", function() self:TakeAll() end))
  f.status = Kit:Text(ft, "muted")
  f.status:SetPoint("LEFT", 12, 0)
  f.status:SetPoint("RIGHT", f.takeAll, "LEFT", -8, 0)
  f.status:SetWordWrap(false)
  -- rolling seconds tick while a locked row is shown
  f:SetScript("OnUpdate", function(win, elapsed)
    win.tick = (win.tick or 0) + elapsed
    if win.tick < 1 or not self.lootHasLocked then return end
    win.tick = 0
    self:RenderLoot()
  end)
  self.lootWin = f
  self:ApplyLootAt()
end

function M:ApplyLootAt()
  local cursor = self.db.lootAt ~= "fixed"
  ns.Movers:SetDisabled("LootWindow", cursor)
  local f = self.lootWin
  if f and not cursor and self.lootMover then
    f:ClearAllPoints()
    f:SetPoint("TOP", self.lootMover, "TOP")
  end
end

-- the first row's icon under the cursor, like Blizzard's "at mouse"
function M:PlaceLootWindow()
  local f = self.lootWin
  if self.db.lootAt == "fixed" then
    if self.lootMover then
      f:ClearAllPoints()
      f:SetPoint("TOP", self.lootMover, "TOP")
    end
    return
  end
  local x, y = GetCursorPosition()
  local scale = f:GetEffectiveScale()
  x, y = x / scale, y / scale
  f:ClearAllPoints()
  f:SetPoint("TOPLEFT", UIParent, "BOTTOMLEFT", x - 12 - self.lootIcon / 2, y + Kit.TITLE_H + 6 + self.lootRowH / 2)
end

function M:LootRow(i)
  local f = self.lootWin
  if f.rows[i] then return f.rows[i] end
  local r = CreateFrame("Button", nil, f)
  r:SetHeight(self.lootRowH)
  r:SetPoint("TOPLEFT", 0, -(Kit.TITLE_H + 4 + (i - 1) * self.lootRowH))
  r:SetPoint("RIGHT")
  r:RegisterForClicks("LeftButtonUp", "RightButtonUp")
  r.hl = r:CreateTexture(nil, "BACKGROUND")
  r.hl:SetAllPoints()
  -- hover darkens the row
  Theme:Paint(r.hl, function(t) t:SetColorTexture(Theme:Color("rowShade")) end)
  r.hl:Hide()
  r.slotFrame = Kit:ItemSlot(r, self.lootIcon)
  r.slotFrame:SetPoint("LEFT", 12, 0)
  r.badge = Theme:CreateFontString(r, 11, "OVERLAY", nil, "medium")
  r.badge:SetPoint("RIGHT", -12, 0)
  r.name = Theme:CreateFontString(r, 12, "OVERLAY", nil, "semibold")
  -- the two lines keep their distance whatever the icon's size
  local lines = CreateFrame("Frame", nil, r)
  lines:SetHeight(TEXT_H[preset()])
  lines:SetPoint("LEFT", r.slotFrame, "RIGHT", 9, 0)
  lines:SetPoint("RIGHT", r.badge, "LEFT", -6, 0)
  r.name:SetPoint("TOPLEFT", lines)
  r.name:SetPoint("TOPRIGHT", lines)
  r.name:SetJustifyH("LEFT")
  r.name:SetWordWrap(false)
  r.sub = Theme:CreateFontString(r, 11, "OVERLAY", nil, "medium")
  r.sub:SetPoint("BOTTOMLEFT", lines)
  r.sub:SetPoint("BOTTOMRIGHT", lines)
  r.sub:SetJustifyH("LEFT")
  r.sub:SetWordWrap(false)
  r:SetScript("OnEnter", function()
    r.hl:Show()
    local s = r.data
    if not s or s.kind == SLOT_MONEY then return end
    if s.link then
      r.tip = ns.Hint:ShowLink(r, s.link)
    else
      GameTooltip:SetOwner(r, "ANCHOR_RIGHT")
      if pcall(GameTooltip.SetLootItem, GameTooltip, s.slot) then GameTooltip:Show() end
      r.tip = "blizzard"
    end
  end)
  r:SetScript("OnLeave", function()
    r.hl:Hide()
    ns.Hint:HideLink(r, r.tip)
    r.tip = nil
  end)
  r:SetScript("OnClick", function(_, button)
    ns:SafeCall("Loot:click", self.OnLootRowClick, self, r, button)
  end)
  f.rows[i] = r
  return r
end

function M:OnLootRowClick(r, button)
  local s = r.data
  self:Debug("loot click:", button, "slot", s and s.slot, "combat:", InCombatLockdown() and "yes" or "no")
  if not s then return end
  if s.link and (IsShiftKeyDown() or IsControlKeyDown()) and HandleModifiedItemClick then
    HandleModifiedItemClick(s.link) -- Shift: link in chat, Ctrl: try on
    return
  end
  -- either button takes the slot, as in Blizzard's loot window
  if s.kind ~= SLOT_MONEY and masterLoots(s.quality) and not s.locked then
    return self:MasterLootMenu(r, s)
  end
  self:TakeSlot(s)
end

-- master loot: who can get it, in class colours, then Me and Random
function M:MasterLootMenu(r, s)
  local items, all = {}, {}
  for i = 1, MAX_RAID_MEMBERS or 40 do
    local name = GetMasterLootCandidate(s.slot, i)
    if name then
      table.insert(all, i)
      local _, class = UnitClass(name)
      local c = class and RAID_CLASS_COLORS and RAID_CLASS_COLORS[class]
      local label = c and string.format("|cff%02x%02x%02x%s|r", c.r * 255, c.g * 255, c.b * 255, name) or name
      table.insert(items, { text = label, hint = ns.Compat.IsPlayerName(name) and (YOU or "You") or nil,
        func = function() GiveMasterLoot(s.slot, i) end })
    end
  end
  if #all == 0 then return end
  table.insert(items, { divider = true })
  table.insert(items, { text = "Random", func = function() GiveMasterLoot(s.slot, all[math.random(#all)]) end })
  Kit:Menu(r, items, { anchor = "TOPLEFT", relPoint = "BOTTOMLEFT", x = 50, y = 2, width = 160 })
end

-- the seconds left on a group roll for this item (from the roll cards)
function M:RollSecondsFor(s)
  for _, roll in ipairs(self.rollOrder or {}) do
    if not roll.done and roll.link and roll.link == s.link and roll.start and roll.duration then
      return math.max(0, math.floor(roll.duration - (GetTime() - roll.start)))
    end
  end
end

function M:FillLootRow(r, s)
  r.data = s
  local muted = Theme:Escape("textMuted")
  r.slotFrame:SetItem(s.texture, s.kind ~= SLOT_MONEY and s.quality or nil,
    s.kind ~= SLOT_MONEY and s.count or nil)
  r.badge:SetText("")
  r:SetAlpha(1)
  if s.kind == SLOT_MONEY then
    local text = s.name or ""
    if not IsSecret(text) then text = (text:gsub("\n", "  ")) end
    r.name:SetText(text)
    r.name:SetTextColor(Theme:Color("text"))
    r.sub:SetText(muted .. (MONEY or "Money") .. "|r")
    return
  end
  r.name:SetText(s.name or "")
  r.name:SetTextColor(qualityRGB(s.quality))
  local sub
  if s.locked then
    local left = self:RollSecondsFor(s)
    sub = Theme:Escape("warning") .. "Rolling|r"
    r.badge:SetText(left and (Theme:Escape("warning") .. left .. " s|r") or "")
    r:SetAlpha(0.55)
  elseif s.confirm then
    sub = Theme:Escape("warning") .. "Binds when picked up · click again|r"
  elseif s.kind ~= SLOT_CURRENCY and masterLoots(s.quality) then
    sub = muted .. "Give to…|r"
    r.badge:SetText(Kit:InlineIcon("chevron", 12, "textSecondary"))
  elseif s.quest then
    sub = muted .. (ITEM_BIND_QUEST or "Quest item") .. "|r"
    r.badge:SetText(Theme:Escape("warning") .. "Quest|r")
  elseif s.quality == 0 then
    sub = muted .. (s.price and s.price > 0 and Kit:Money(s.price * s.count, 11) or (ITEM_QUALITY0_DESC or "Junk")) .. "|r"
    r:SetAlpha(0.6)
  else
    sub = muted .. (s.type or "") .. (s.ilvl and ((s.type and " · " or "") .. "ilvl " .. s.ilvl) or "") .. "|r"
  end
  -- gear verdict (Better, Worse...) unless something more urgent sits there
  if r.badge:GetText() == "" and s.link and ns.Gear then
    local v = ns.Gear:Evaluate(s.link)
    if v then r.badge:SetText(ns.Gear:Badge(v)) end
  end
  r.sub:SetText(sub)
end

function M:LootTitle()
  if IsFishingLoot and IsFishingLoot() then return PROFESSIONS_FISHING or "Fishing" end
  if UnitExists("target") and Plain(UnitIsDead("target")) then return UnitName("target") end
  return LOOT or "Loot"
end

function M:RenderLoot()
  local f = self.lootWin
  if not f then return end
  local list = self:ReadLoot()
  if #list == 0 then f:Hide(); return end
  self.lootHasLocked = false
  for i, s in ipairs(list) do
    self:FillLootRow(self:LootRow(i), s)
    self:LootRow(i):Show()
    if s.locked then self.lootHasLocked = true end
  end
  for i = #list + 1, #f.rows do f.rows[i]:Hide() end
  f.titleBar.subtitle:SetText(#list)
  if self.bagsFull then
    f.status:SetText(Theme:Escape("danger") .. (ERR_INV_FULL or "Bags full") .. "|r")
  else
    f.status:SetText("")
  end
  f:SetHeight(Kit.TITLE_H + 4 + #list * self.lootRowH + 6 + 46)
end

function M:ShowLoot()
  local f = self.lootWin
  if not f or not self.lootOpen then return end
  f.titleBar.title:SetText(self:LootTitle())
  self:RenderLoot()
  if not f:IsShown() and #(self.lootList or {}) > 0 then
    self:PlaceLootWindow()
    f:Show()
  end
end

--------------------------------------------------------------------------
-- Events
--------------------------------------------------------------------------

function M:OnLootReady(autoLoot)
  if self.fastDone then return end
  self.fastDone = true
  self.fastRunning = self.db.fastLoot and Plain(autoLoot) and true or false
  if self.fastRunning then self:TakeAll(true) end
end

function M:OnLootWindowOpened(autoLoot)
  self.lootOpen = true
  self.bagsFull = nil
  self.lootSlots = nil
  self:OnLootReady(autoLoot) -- clients without LOOT_READY
  if not self.fastRunning and not Plain(autoLoot) then return self:ShowLoot() end
  -- auto loot (fast or the game's own): only what is still there a moment later
  C_Timer.After(SHOW_DELAY, function()
    if self.lootOpen then ns:SafeCall("Loot:show", self.ShowLoot, self) end
  end)
end

function M:OnLootWindowClosed()
  self.lootOpen, self.fastDone, self.fastRunning, self.bagsFull = nil, nil, nil, nil
  self.lootSlots, self.lootList = nil, nil
  if self.lootWin then self.lootWin:Hide() end
end

-- bind on pickup: the row asks for a second click (solo: taken by itself)
function M:OnLootBindConfirm(slot)
  slot = Plain(slot)
  if StaticPopup_Hide then
    StaticPopup_Hide("LOOT_BIND")
    C_Timer.After(0, function() StaticPopup_Hide("LOOT_BIND") end)
  end
  if not slot then return end
  if self.db.autoBind and not inGroup() then
    if ConfirmLootSlot then ConfirmLootSlot(slot) end
    return
  end
  self:ReadLoot()
  local s = self.lootSlots[slot]
  if s then s.confirm = true end
  self:ShowLoot()
end

function M:OnLootError(_, message)
  if not self.lootOpen then return end
  message = Plain(message)
  if message and message == ERR_INV_FULL then
    self.bagsFull = true
    self:ShowLoot()
  end
end

function M:HideBlizzardLoot()
  local lf = _G.LootFrame
  if not lf then return end
  lf:UnregisterAllEvents()
  lf:Hide()
end

-- Fast loot needs the game's auto loot. Set through the guard (ns.CVars), so
-- your own value comes back when fast loot, the loot window or Loot is off.
local function ownsAutoLoot()
  for _, e in ipairs(ns.CVars:List()) do
    if e.name == "autoLootDefault" then return e.owner == M.name end
  end
  return false
end

function M:ApplyFastLoot()
  if self.lootWindowOn and self.db.fastLoot then
    self:SetCVar("autoLootDefault", "1")
  elseif ownsAutoLoot() then
    ns.CVars:Restore("autoLootDefault")
  end
end

function M:EnableLootWindow()
  self.lootWindowOn = self.db.lootWindow and true or false
  self:ApplyFastLoot()
  if not self.lootWindowOn then return end
  self:CreateLootWindow()
  self:HideBlizzardLoot()
  local f = CreateFrame("Frame")
  for _, e in ipairs({ "LOOT_READY", "LOOT_OPENED", "LOOT_SLOT_CLEARED", "LOOT_SLOT_CHANGED",
    "LOOT_CLOSED", "LOOT_BIND_CONFIRM", "UI_ERROR_MESSAGE" }) do
    pcall(f.RegisterEvent, f, e)
  end
  f:SetScript("OnEvent", function(_, event, ...)
    if event == "LOOT_READY" then
      ns:SafeCall("Loot:ready", self.OnLootReady, self, ...)
    elseif event == "LOOT_OPENED" then
      ns:SafeCall("Loot:window", self.OnLootWindowOpened, self, ...)
    elseif event == "LOOT_SLOT_CLEARED" or event == "LOOT_SLOT_CHANGED" then
      if self.lootWin:IsShown() then ns:SafeCall("Loot:window", self.RenderLoot, self) end
    elseif event == "LOOT_CLOSED" then
      ns:SafeCall("Loot:window", self.OnLootWindowClosed, self)
    elseif event == "LOOT_BIND_CONFIRM" then
      ns:SafeCall("Loot:bind", self.OnLootBindConfirm, self, ...)
    elseif event == "UI_ERROR_MESSAGE" then
      ns:SafeCall("Loot:error", self.OnLootError, self, ...)
    end
  end)
end
