local ns = Shards -- the core's namespace (this file is part of a load-on-demand pack)

-- Bags — design board "Bags · unified · prototype".
-- One window for all bags, grouped by category; a bank window that is live at
-- a banker and read only anywhere else; other characters' bags and bank (read
-- only) and everyone's gold. Data: Inventory.lua; tiles: ItemTile.lua.

local Theme = ns.Theme
local Inventory = ns.Inventory
local ItemTile = ns.ItemTile
local Plain = ns.Compat.Plain

-- Selling junk and repairing live in the Vendor module (they work with
-- Blizzard's bags too); with it on, the Junk section shows "Sell all".

local M = ns:NewModule("Bags", {
  settings = {
    { section = "Layout" },
    { key = "columns", type = "range", label = "Columns", desc = "Items per row in each section.",
      min = 6, max = 20, step = 1 },
    { key = "slotSize", type = "range", label = "Item size", desc = "The size of each item square.",
      min = 28, max = 48, step = 1, unit = "px" },
    { key = "sectionColumns", type = "choice", label = "Sections side by side",
      desc = "Auto: a second column of sections when one would be taller than about 60% of the screen. One column: it scrolls when it is taller than about three quarters of it.",
      default = "auto", options = { { "auto", "Auto" }, { "one", "One column" }, { "two", "Two columns" } } },
    { key = "shareRows", type = "toggle", label = "Small sections share a row",
      desc = "Sections with only a few items sit side by side instead of each taking a row.", default = false },
    { key = "freeSpace", pad = "follow", type = "choice", label = "Free space",
      desc = "One tile with the number of free slots, the empty slots themselves (up to two rows), or only the count at the bottom.",
      default = "tile", options = { { "tile", "One tile" }, { "slots", "Slots" }, { "footer", "Footer only" } } },

    { section = "Items", pad = "follow" },
    { key = "showItemLevel", type = "toggle", label = "Item level", desc = "The item level in the corner of gear.",
      default = true },
    { key = "markNew", type = "toggle", label = "New-item glow",
      desc = "Items you pick up glow in their usual section until you point at them.", default = true },
    { key = "splitCategories", pad = false, type = "toggle", label = "Split categories",
      desc = "Food, potions, herbs, ore and other trade goods each get a section of their own.", default = true },
    { key = "showMarks", type = "toggle", label = "BoE and quest marks",
      desc = "A small \"BoE\" tag on gear that binds when equipped, and \"!\" on quest items.", default = true },
    { key = "junkCoin", type = "toggle", label = "Junk coin", desc = "A small gold dot on grey items you can sell.",
      default = true },
    { key = "sortBy", type = "choice", label = "Sort by", desc = "The order of items inside each section.",
      default = "quality", options = { { "quality", "Quality" }, { "ilvl", "Item level" }, { "name", "Name" } } },
    { type = "button", label = "Folded sections", button = "Expand all sections",
      desc = "Opens every section you folded by clicking its title.",
      func = function(m) m.db.collapsed = {}; if m.bags then m:QueueRefresh(0) end end },

    { type = "note", label = "Item menu",
      desc = "Alt + right-click an item (Y with a gamepad): split the stack or destroy it. Destroy asks first; rare and better items need DELETE typed." },

    { section = "Windows" },
    ns.Settings.WindowRow("bags", "Bags", "the bags"),

    { section = "Search" },
    { type = "note", label = "Search words",
      desc = "Every word must match. Item names, and: boe, bound, quest, junk, gear; a quality (rare, epic+ for epic or better); ilvl>40, ilvl<20, ilvl=33; type:herb (item type or subtype)." },
  },
  defaults = {
    collapsed = {},         -- [category] = true (click a section title)
  },
  presets = {
    desktop = { columns = 10, slotSize = 36 },
    -- one column that still fits beside the character window without its side pane
    handheld = { columns = 10, slotSize = 42, sectionColumns = "one", shareRows = true, splitCategories = false },
  },
})

local PAD, GAP, EDGE = 12, 3, 6
local HEADER_H = 72 -- title row + search row
local SECTION_H = 20
local FOOTER_H = 26

local POINTS = {
  bags = { "BOTTOMRIGHT", "BOTTOMRIGHT", -60, 140 },
}

--------------------------------------------------------------------------
-- Small widgets: icon buttons with a Shards hint, text buttons
--------------------------------------------------------------------------

local ICONS = {
  slots = [[Interface\Icons\INV_Misc_Bag_08]],
  bank = [[Interface\Icons\INV_Box_02]],
  close = [[Interface\Buttons\UI-StopButton]],
}
local CLASS_ICONS = [[Interface\GLUES\CHARACTERCREATE\UI-CHARACTERCREATE-CLASSES]]

-- small hints (title + text) for header buttons, bag slots, tabs and the
-- currency strip: the shared ns.Hint, so ns.Tips closes it when the window
-- closes under the cursor
local function showHint(owner, title, text) ns.Hint:Show(owner, title, text) end
local function hideHint(owner) ns.Hint:Hide(owner) end

local function iconButton(parent, texture, title, text, onClick)
  local b = CreateFrame("Button", nil, parent, "BackdropTemplate")
  b:SetSize(26, 26)
  Theme:ApplyBackdrop(b, "raised")
  b.icon = b:CreateTexture(nil, "ARTWORK")
  b.icon:SetPoint("TOPLEFT", 5, -5)
  b.icon:SetPoint("BOTTOMRIGHT", -5, 5)
  b.icon:SetTexture(texture)
  b.icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
  b.icon:SetDesaturated(true)
  b.icon:SetVertexColor(0.85, 0.85, 0.85)
  b.hintTitle, b.hintText = title, text
  b:SetScript("OnEnter", function(self)
    self:SetBackdropColor(Theme:Color("raisedHover"))
    if not self.keepColor then self.icon:SetDesaturated(false); self.icon:SetVertexColor(1, 1, 1) end
    showHint(self, self.hintTitle, self.hintText)
  end)
  b:SetScript("OnLeave", function(self)
    self:SetBackdropColor(Theme:Color(self.active and "selected" or "raised"))
    if not self.keepColor then self.icon:SetDesaturated(true); self.icon:SetVertexColor(0.85, 0.85, 0.85) end
    hideHint(self)
  end)
  b:SetScript("OnClick", onClick)
  return b
end

local function setActive(b, active)
  b.active = active
  b:SetBackdropColor(Theme:Color(active and "selected" or "raised"))
end

local function textButton(parent, text, onClick, width)
  local b = CreateFrame("Button", nil, parent, "BackdropTemplate")
  Theme:ApplyBackdrop(b, "raised")
  b:SetHeight(20)
  b.text = Theme:CreateFontString(b, 11)
  b.text:SetPoint("CENTER")
  b.text:SetText(text)
  b:SetWidth(width or ((Plain(b.text:GetStringWidth()) or 40) + 16))
  b:SetScript("OnEnter", function(self) self:SetBackdropColor(Theme:Color("raisedHover")) end)
  b:SetScript("OnLeave", function(self) self:SetBackdropColor(Theme:Color("raised")) end)
  b:SetScript("OnClick", onClick)
  return b
end

local function setButtonText(b, text)
  b.text:SetText(text)
  b:SetWidth((Plain(b.text:GetStringWidth()) or 40) + 16)
end

local function classColor(classFile)
  local c = classFile and RAID_CLASS_COLORS and RAID_CLASS_COLORS[classFile]
  if c then return c.r, c.g, c.b end
  return Theme:Color("text")
end

local function setClassIcon(tex, classFile)
  local coords = classFile and CLASS_ICON_TCOORDS and CLASS_ICON_TCOORDS[classFile]
  if coords then
    tex:SetTexture(CLASS_ICONS)
    tex:SetTexCoord(coords[1] + 0.02, coords[2] - 0.02, coords[3] + 0.02, coords[4] - 0.02)
  else
    tex:SetTexture([[Interface\Icons\INV_Misc_QuestionMark]])
    tex:SetTexCoord(0.08, 0.92, 0.08, 0.92)
  end
end

--------------------------------------------------------------------------
-- Window (bags or bank)
--------------------------------------------------------------------------

local Window = {}
M.Window = Window
local SLOTBAR_H = 40 -- bag slots strip under the search box, when open

function M:CreateWindow(kind)
  local f = CreateFrame("Frame", kind == "bags" and "ShardsBagsFrame" or "ShardsBankFrame", UIParent, "BackdropTemplate")
  Mixin(f, Window)
  f.kind, f.module = kind, self
  Theme:ApplyBackdrop(f, "void")
  local vr, vg, vb = Theme:Color("void")
  f:SetBackdropColor(vr, vg, vb, 0.97) -- darker than other panels: the items carry the colour
  Theme:CreateShadow(f, 3)
  f:SetFrameStrata("HIGH")
  f:SetToplevel(true)
  f:EnableMouse(true)
  -- never against the screen edge: 24 px kept on every side
  f:SetClampedToScreen(true)
  f:SetClampRectInsets(-24, 24, 24, -24)
  f:SetSize(400, 200)
  f:Hide()
  table.insert(UISpecialFrames, f:GetName()) -- Escape closes it
  f.headerH = HEADER_H

  -- drag anywhere that is not an item or a button; the spot is saved (a window: not in Edit Mode).
  -- The bank sits in the window row instead (docs/WINDOWS.md): not dragged
  f:SetMovable(true)
  f:RegisterForDrag("LeftButton")
  f:SetScript("OnDragStart", function(self)
    if self.kind == "bank" then return end
    if InCombatLockdown() and M.tilesProtected ~= false then return end -- protected in combat
    self:StartMoving()
  end)
  f:SetScript("OnDragStop", function(self)
    self:StopMovingOrSizing()
    if self.SetUserPlaced then pcall(self.SetUserPlaced, self, false) end
    local mover = ns.Movers:Get(self.kind)
    if mover then
      mover:ClearAllPoints()
      mover:SetPoint("BOTTOMLEFT", UIParent, "BOTTOMLEFT", self:GetLeft(), self:GetBottom())
      ns.Movers:SaveFromRect(mover)
      self:ClearAllPoints()
      self:SetPoint("CENTER", mover, "CENTER")
    end
  end)

  -- header: title + sub line on the left; money and icon buttons on the right
  f.title = Theme:CreateFontString(f, 14, nil, nil, "heading")
  f.title:SetPoint("TOPLEFT", PAD, -PAD - 4)
  f.sub = Theme:CreateFontString(f, 11, "OVERLAY", nil, "medium")
  f.sub:SetPoint("LEFT", f.title, "RIGHT", 8, 0)
  f.sub:SetTextColor(Theme:Color("textMuted"))

  -- the kit's close button (same everywhere), raised to sit with the icon row
  f.close = ns.Kit:WindowClose(ns.Kit:CloseButton(f, function() f:Hide() end, { size = 26, raised = true }))
  f.close:SetPoint("TOPRIGHT", -PAD + 2, -PAD + 3)

  f.charBtn = iconButton(f, CLASS_ICONS, "Characters", "Show another character's bags and bank (read only).",
    function(btn) M:ToggleCharacterMenu(btn) end)
  f.charBtn.keepColor = true
  f.charBtn.icon:SetDesaturated(false)
  f.charBtn.icon:SetVertexColor(1, 1, 1)
  f.charBtn:SetPoint("RIGHT", f.close, "LEFT", -4, 0)

  f.slotsBtn = iconButton(f, ICONS.slots, "Bag slots", "See and swap bags. Hover a bag to light up its items.",
    function() f:ToggleSlots() end)
  if kind == "bank" and Inventory.BankTakesBags() then
    f.slotsBtn.hintTitle = "Bank bag slots"
    f.slotsBtn.hintText = "See, swap and take out the bags in your bank. Hover a bag to light up its items, click it to show only them."
  elseif kind == "bank" then
    f.slotsBtn.hintTitle = "Bank tabs"
    f.slotsBtn.hintText = "Your bank tabs: hover to light up a tab, click to show only it, right-click for its settings."
  end
  f.slotsBtn:SetPoint("RIGHT", f.charBtn, "LEFT", -4, 0)

  local leftOf = f.slotsBtn
  if kind == "bags" then
    f.bankBtn = iconButton(f, ICONS.bank, "Bank", "Live at a banker; anywhere else as it was on your last visit (read only).",
      function() M:ToggleBank() end)
    f.bankBtn:SetPoint("RIGHT", f.slotsBtn, "LEFT", -4, 0)
    leftOf = f.bankBtn

    -- money with coin icons; hover for every character's gold
    f.money = CreateFrame("Button", nil, f)
    f.money:SetHeight(26)
    f.money.text = Theme:CreateFontString(f.money, 12)
    f.money.text:SetPoint("RIGHT")
    f.money:SetPoint("RIGHT", leftOf, "LEFT", -10, 0)
    f.money:SetScript("OnEnter", function(btn) M:ShowGoldPanel(btn) end)
    f.money:SetScript("OnLeave", function() M:HideGoldPanel() end)
  end

  -- search
  local eb = CreateFrame("EditBox", nil, f, "BackdropTemplate")
  eb:SetHeight(24)
  eb:SetPoint("TOPLEFT", PAD, -PAD - 32)
  eb:SetPoint("TOPRIGHT", -PAD, -PAD - 32)
  eb:SetAutoFocus(false)
  eb:SetFont(Theme.media.font, Theme:TextSize(12), "")
  eb:SetTextInsets(26, 8, 0, 0)
  Theme:ApplyBackdrop(eb, "raised")
  local pr, pg, pb = Theme:Color("raised")
  eb:SetBackdropColor(pr, pg, pb, 0.6)
  eb.glass = eb:CreateTexture(nil, "ARTWORK")
  eb.glass:SetSize(12, 12)
  eb.glass:SetPoint("LEFT", 8, 0)
  eb.glass:SetTexture([[Interface\Common\UI-Searchbox-Icon]])
  eb.glass:SetVertexColor(0.6, 0.6, 0.6)
  eb.hint = Theme:CreateFontString(eb, 11, "OVERLAY", nil, "medium")
  eb.hint:SetPoint("LEFT", 26, 0)
  eb.hint:SetPoint("RIGHT", -8, 0) -- never past the field
  eb.hint:SetJustifyH("LEFT")
  eb.hint:SetWordWrap(false)
  eb.hint:SetTextColor(Theme:Color("textMuted"))
  eb.hint:SetText(kind == "bags" and "Search · boe, rare+, ilvl>40, type:herb, quest, junk" or "Search the bank")
  eb:SetScript("OnEscapePressed", function(self) self:SetText(""); self:ClearFocus() end)
  eb:SetScript("OnEnterPressed", eb.ClearFocus)
  eb:SetScript("OnTextChanged", function(self)
    local text = self:GetText() or ""
    self.hint:SetShown(text == "")
    f.query = text
    f:ApplySearch()
  end)
  f.search = eb

  -- bag slots strip (hidden until the bag button is pressed)
  f.slotBar = CreateFrame("Frame", nil, f)
  f.slotBar:SetPoint("TOPLEFT", PAD, -PAD - 62)
  f.slotBar:SetPoint("TOPRIGHT", -PAD, -PAD - 62)
  f.slotBar:SetHeight(SLOTBAR_H - 6)
  f.slotBar:Hide()
  f.slotButtons = {}

  -- the items scroll in one column (Refresh). EDGE: room round them, or the scroll
  -- frame cuts the glow of a new item
  f.scroll = CreateFrame("ScrollFrame", nil, f)
  f.sheet = CreateFrame("Frame", nil, f.scroll)
  f.sheet:SetSize(1, 1)
  f.scroll:SetScrollChild(f.sheet)
  f.scroll:SetScript("OnMouseWheel", function(_, delta) f:ScrollTo(f.scroll:GetVerticalScroll() - delta * 60) end)
  f.scroll:SetScript("OnVerticalScroll", function() f:UpdateThumb() end)
  f.scroll:EnableMouseWheel(false)
  f.content = CreateFrame("Frame", nil, f.sheet)
  f.content:SetPoint("TOPLEFT", EDGE, -EDGE)
  f.content:SetSize(1, 1)
  f.thumb = f:CreateTexture(nil, "OVERLAY")
  f.thumb:SetWidth(3)
  Theme:Paint(f.thumb, function(t) t:SetColorTexture(Theme:Color("selected")) end)
  f.thumb:Hide()
  f.scrollRange = 0

  f.footer = Theme:CreateFontString(f, 11, "OVERLAY", nil, "medium")
  f.footer:SetPoint("BOTTOMLEFT", PAD, PAD - 2)
  f.footer:SetJustifyH("LEFT")
  f.footer:SetTextColor(Theme:Color("textSecondary"))
  if kind == "bags" then
    -- currencies tracked "under your bags" (character window, Currency tab):
    -- Blizzard's backpack row is gone with its bags, so they show here
    f.tokens = CreateFrame("Frame", nil, f)
    f.tokens:SetHeight(16)
    f.tokens:SetPoint("BOTTOMRIGHT", -PAD, PAD - 4)
    f.tokens.text = Theme:CreateFontString(f.tokens, 11, "OVERLAY", nil, "semibold")
    f.tokens.text:SetPoint("RIGHT")
    f.tokens:EnableMouse(true)
    f.tokens:SetScript("OnEnter", function(t) if t.names then showHint(t, "Tracked currencies", t.names) end end)
    f.tokens:SetScript("OnLeave", function(t) hideHint(t) end)
  end
  if kind == "bank" then
    -- buying a tab is protected, so this button clicks Blizzard's own purchase
    -- button (which asks first, with the price)
    f.buyBtn = M:CreateTabPurchaseButton(f)
    -- character bank / account bank
    f.accountBtn = textButton(f, "Account bank", function()
      f.bankType = (f.bankType ~= "account") and "account" or nil
      f.onlyBag = nil
      M:QueueRefresh(0)
    end)
    f.accountBtn:SetPoint("LEFT", f.sub, "RIGHT", 10, 0)
    f.accountBtn:Hide()
    f.buyBtn:SetPoint("BOTTOMRIGHT", -PAD, PAD - 6)
    f.buyBtn:Hide()
  end

  f.holders, f.offline, f.headers, f.empties = {}, {}, {}, {}
  f.shown = {} -- tiles in use this layout

  -- guarded: an error here must never leave you without bags
  f:SetScript("OnShow", function(self)
    self:ScrollTo(0)
    ns:SafeCall("Bags:Refresh", self.Refresh, self)
  end)
  f:SetScript("OnHide", function(self) self.module:OnWindowHidden(self) end)
  return f
end

--------------------------------------------------------------------------
-- Bag slots strip: equipped bags (swap by dragging a bag onto a slot, or
-- pick one up). The bank's are the same, bought one by one (LayoutBankBags);
-- where the game's bank has tabs without bags: LayoutTabs.
--------------------------------------------------------------------------

local function invSlotFor(bag)
  if bag == 0 then return nil end
  local ok, inv = pcall(C_Container.ContainerIDToInventoryID, bag)
  return ok and inv or nil
end

-- the hints of a slot (BagsPad.lua has its own words)
M.SlotText = {
  equip = "Drag a bag here to equip it.",
  bankOwn = "Comes with the bank. Click: show only these slots.",
}

-- A bag slot's own click: what the cursor holds goes in, else its bag comes out.
-- A bank bag slot is a slot of a container of its own (Blizzard's BankFrame.lua).
local function bagSlotClick(b, put)
  local inv, container, index = b.inv, b.container, b.index
  return function()
    if container then C_Container.PickupContainerItem(container, index)
    elseif put then PutItemInBag(inv)
    else PickupBagFromSlot(inv) end
  end
end

-- Swapping a bag that still holds items: the game refuses, and the window
-- lists items by kind, not by bag, so they can't be moved out by hand. So the
-- new bag goes back where it came from, the old bag's items move to free
-- slots in the other bags (special bags first, for what they take), and once
-- the moves land the new bag is equipped in its place.
local pickupItem = C_Container.PickupContainerItem
local itemFamily = C_Item.GetItemFamily
local itemInstant = C_Item.GetItemInfoInstant
local band = bit and bit.band

-- itemID and locked of a slot; nil when empty
local function slotState(bag, slot)
  local t = ns.Compat.GetContainerItemInfo(bag, slot)
  if not t then return nil end
  return Plain(t.itemID) or 0, Plain(t.isLocked) and true or false
end

local function fitsFamily(itemID, bagFamily)
  if bagFamily == 0 then return true end
  if not (band and itemFamily and itemID) then return false end
  local ok, fam = pcall(itemFamily, itemID)
  return ok and band(Plain(fam) or 0, bagFamily) ~= 0 or false
end

local function isBagItem(itemID)
  if not (itemInstant and itemID) then return false end
  local equipLoc = select(4, itemInstant(itemID))
  return equipLoc == "INVTYPE_BAG" or equipLoc == "INVTYPE_QUIVER"
end

function M:PutBag(win, b)
  local kind, newID = GetCursorInfo()
  if kind ~= "item" then return end
  newID = Plain(newID)
  local bag, put, inBank = b.bag, bagSlotClick(b, true), win.kind == "bank"
  local ids = inBank and Inventory.BankIds(win.bankType) or Inventory.BAG_IDS
  local held = {}
  for slot = 1, Inventory.NumSlots(bag) do
    if slotState(bag, slot) then table.insert(held, slot) end
  end
  if #held == 0 or not isBagItem(newID) or not pickupItem or self.swap
    or (inBank and not self.bankLive) then
    put() -- empty slot, empty bag or not a bag: the game handles it
    return
  end

  -- where the new bag came from: the slot it left stays locked while held
  local fromBag, fromSlot
  for _, list in ipairs({ Inventory.BAG_IDS, Inventory.BankIds("character"), Inventory.BankIds("account") }) do
    for _, b in ipairs(list) do
      for s = 1, Inventory.NumSlots(b) do
        local id, locked = slotState(b, s)
        if locked and id == newID then fromBag, fromSlot = b, s end
      end
    end
  end
  if not fromBag then put() return end -- not from a bag: let the game answer

  -- free slots in the other bags, special bags first
  local free = {}
  for _, b in ipairs(ids) do
    local n = b ~= bag and Inventory.NumSlots(b) or 0
    if n > 0 then
      local _, fam = Inventory.FreeSlots(b)
      if not Inventory.IsKeyring(b, fam) then
        for s = 1, n do
          if not slotState(b, s) then table.insert(free, { bag = b, slot = s, family = fam }) end
        end
      end
    end
  end
  table.sort(free, function(a, b)
    if (a.family ~= 0) ~= (b.family ~= 0) then return a.family ~= 0 end
    if a.bag ~= b.bag then return a.bag < b.bag end
    return a.slot < b.slot
  end)
  local moves, used = {}, {}
  for _, slot in ipairs(held) do
    local id = slotState(bag, slot)
    for i, f in ipairs(free) do
      if not used[i] and fitsFamily(id, f.family) then
        used[i] = true
        table.insert(moves, { slot = slot, to = f })
        break
      end
    end
  end
  if #moves < #held then
    ns:Print(string.format("To swap this bag, its %d item%s need room in %s: %d free.",
      #held, #held == 1 and "" or "s", inBank and "the rest of the bank" or "your other bags", #moves))
    return -- the new bag stays on the cursor
  end

  ClearCursor() -- the new bag goes back to its slot
  local newAt = { bag = fromBag, slot = fromSlot }
  for _, mv in ipairs(moves) do
    pickupItem(bag, mv.slot)
    pickupItem(mv.to.bag, mv.to.slot)
    if bag == fromBag and mv.slot == fromSlot then newAt = mv.to end
  end
  ClearCursor()

  -- equip the new bag once the old one is empty and nothing is locked
  local deadline = GetTime() + 3
  self.swap = C_Timer.NewTicker(0.1, function(t)
    if inBank and not self.bankLive then t:Cancel(); self.swap = nil return end -- walked away
    local busy = false
    for slot = 1, Inventory.NumSlots(bag) do
      if slotState(bag, slot) then busy = true break end
    end
    local id, locked = slotState(newAt.bag, newAt.slot)
    if not busy and id == newID and not locked and not GetCursorInfo() then
      t:Cancel(); self.swap = nil
      pickupItem(newAt.bag, newAt.slot)
      put()
    elseif GetTime() > deadline then
      t:Cancel(); self.swap = nil
      ns:Print("The bag swap did not finish: the old bag's items moved, drag the new bag onto the slot again.")
    end
  end)
end

function Window:ToggleSlots()
  self.onlyBag = nil
  self.slotsOpen = not self.slotsOpen
  setActive(self.slotsBtn, self.slotsOpen)
  self.highlightBag = nil
  M:QueueRefresh(0)
end

-- a light edge round the slot whose items are the only ones shown
local function selectionEdge(b)
  local sel = b:CreateTexture(nil, "BACKGROUND", nil, -1)
  sel:SetPoint("TOPLEFT", -1, 1)
  sel:SetPoint("BOTTOMRIGHT", 1, -1)
  sel:SetColorTexture(1, 1, 1, 0.9)
  sel:Hide()
  return sel
end

function Window:ShowOnlyBag(bag)
  self.onlyBag = (self.onlyBag ~= bag) and bag or nil
  M:QueueRefresh(0)
end

function Window:SlotButton(i)
  local b = self.slotButtons[i]
  if b then return b end
  b = CreateFrame("Button", nil, self.slotBar)
  b:SetSize(30, 30)
  b.bg = b:CreateTexture(nil, "BACKGROUND")
  b.bg:SetAllPoints()
  local r, g, bl = Theme:Color("raised")
  b.bg:SetColorTexture(r, g, bl, 0.9)
  b.icon = b:CreateTexture(nil, "ARTWORK")
  b.icon:SetPoint("TOPLEFT", 1, -1)
  b.icon:SetPoint("BOTTOMRIGHT", -1, 1)
  b.icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
  b.sel = selectionEdge(b)
  b.lock = b:CreateTexture(nil, "OVERLAY") -- a bank slot not bought yet
  b.lock:SetSize(16, 16)
  b.lock:SetPoint("CENTER")
  b.lock:SetAtlas("bankslot-icon-lock")
  b.lock:Hide()
  b.size = Theme:CreateFontString(b, 10, "OVERLAY", "OUTLINE")
  b.size:SetPoint("BOTTOMRIGHT", -1, 1)
  local hl = b:CreateTexture(nil, "HIGHLIGHT")
  hl:SetAllPoints()
  hl:SetColorTexture(1, 1, 1, 0.1)
  b:RegisterForClicks("LeftButtonUp", "RightButtonUp")
  b:RegisterForDrag("LeftButton")
  local function put(btn)
    if not btn.locked and GetCursorInfo() == "item" then M:PutBag(self, btn) end
  end
  b:SetScript("OnReceiveDrag", put)
  b:SetScript("OnDragStart", function(btn) self:TakeBag(btn) end)
  b:SetScript("OnClick", function(btn)
    if GetCursorInfo() == "item" then
      put(btn)
    elseif btn.container then
      if Inventory.NumSlots(btn.bag) > 0 then self:ShowOnlyBag(btn.bag) end
    else
      self:TakeBag(btn)
    end
  end)
  b:SetScript("OnEnter", function(btn)
    self.highlightBag = Inventory.NumSlots(btn.bag) > 0 and btn.bag or nil
    self:ApplySearch()
    if btn.link then
      local item = { link = btn.link, icon = btn.icon:GetTexture(), invSlot = btn.inv, bag = btn.container, slot = btn.index, count = 1 }
      if not ItemTile.ShowTooltip(btn, Inventory.Fill(item)) then
        ItemTile.TipOwner(btn, "ANCHOR_TOP")
        if btn.container then GameTooltip:SetBagItem(btn.container, btn.index)
        else GameTooltip:SetInventoryItem("player", btn.inv) end
        GameTooltip:Show()
      end
    elseif btn.title then
      showHint(btn, btn.title, btn.text)
    else
      showHint(btn, btn.bag == 0 and "Backpack" or "Empty bag slot", btn.bag ~= 0 and M.SlotText.equip or nil)
    end
  end)
  b:SetScript("OnLeave", function(self)
    local win = self:GetParent():GetParent()
    win.highlightBag = nil
    win:ApplySearch()
    hideHint(self)
    ItemTile.HideTooltip(self)
    GameTooltip_Hide()
  end)
  self.slotButtons[i] = b
  return b
end

-- the bag of a slot onto the cursor
function Window:TakeBag(b)
  if b.locked or not b.link or GetCursorInfo() then return end
  bagSlotClick(b)()
end

function Window:LayoutSlots()
  if self.kind == "bank" then
    if Inventory.BankTakesBags() then return self:LayoutBankBags() end
    return self:LayoutTabs()
  end
  local bags = Inventory.BAG_IDS
  local x = 0
  for i, bag in ipairs(bags) do
    local b = self:SlotButton(i)
    b.bag, b.inv, b.locked, b.link = bag, invSlotFor(bag), nil, nil
    local texture
    if bag == 0 then
      texture = [[Interface\Buttons\Button-Backpack-Up]]
      b.locked = true
    elseif b.inv then
      texture = GetInventoryItemTexture("player", b.inv)
      b.link = GetInventoryItemLink("player", b.inv)
    end
    b.icon:SetTexture(texture or [[Interface\PaperDoll\UI-PaperDoll-Slot-Bag]])
    local n = Inventory.NumSlots(bag)
    b.size:SetText(n > 0 and n or "")
    b:ClearAllPoints()
    b:SetPoint("LEFT", x, 0)
    b:Show()
    x = x + 34
  end
  for i = #bags + 1, #self.slotButtons do self.slotButtons[i]:Hide() end
end

-- The bank's slots: the first is the bank itself, the others take a bag each once
-- they are bought.
function Window:LayoutBankBags()
  local account = self.bankType == "account"
  local container = account and Enum.BagIndex.Accountbanktab or Enum.BagIndex.Characterbanktab
  local bought = M:BoughtBankSlots(self.bankType)
  local ids = Inventory.BankIds(self.bankType)
  if self.onlyBag and Inventory.NumSlots(self.onlyBag) == 0 then self.onlyBag = nil end -- taken out
  for i, bag in ipairs(ids) do
    local b = self:SlotButton(i)
    local own, open = i == 1, i <= bought
    b.bag, b.container, b.index = bag, container, i
    b.locked = own or not open -- no bag goes in or out
    b.link, b.title, b.text = nil, nil, nil
    local texture = [[Interface\PaperDoll\UI-PaperDoll-Slot-Bag]]
    if own then
      texture = ICONS.bank
      b.title, b.text = account and "Account bank" or "Bank", open and M.SlotText.bankOwn or "Not bought yet."
    elseif open then
      local info = ns.Compat.GetContainerItemInfo(container, i)
      if info then
        b.link, texture = info.hyperlink, info.iconFileID or texture
      end
      b.title, b.text = "Empty bag slot", M.SlotText.equip
    else
      b.title, b.text = "Bag slot not bought yet", M:BankSlotPrice(self.bankType, i == bought + 1)
    end
    b.icon:SetTexture(texture)
    b.icon:SetAlpha(open and 1 or 0.35)
    b.lock:SetShown(not open)
    b.sel:SetShown(self.onlyBag == bag)
    local n = open and Inventory.NumSlots(bag) or 0
    b.size:SetText(n > 0 and n or "")
    b:ClearAllPoints()
    b:SetPoint("LEFT", (i - 1) * 34, 0)
    b:Show()
  end
  for i = #ids + 1, #self.slotButtons do self.slotButtons[i]:Hide() end
end

-- holder for a bag: Blizzard's item button reads its bag id from the parent
function Window:Holder(bag)
  local h = self.holders[bag]
  if not h then
    h = CreateFrame("Frame", nil, self.content)
    h:SetID(bag)
    h:SetAllPoints(self.content)
    h.tiles = {}
    self.holders[bag] = h
  end
  return h
end

function Window:LiveTile(bag, slot)
  local h = self:Holder(bag)
  local b = h.tiles[slot]
  if not b then
    -- built at login; in combat only if Blizzard's button turned out unprotected
    if InCombatLockdown() and M.tilesProtected ~= false then return nil end
    b = ItemTile.CreateLive(h, slot)
    if not b then return nil end
    -- Alt + right-click: the item's menu (destroy...). Blizzard's click runs
    -- first and does nothing for Alt + right (a modified click, no action).
    b:HookScript("OnClick", function(self, button)
      if button == "RightButton" and IsAltKeyDown() and not IsShiftKeyDown() and not IsControlKeyDown() then
        M:ItemMenu(self)
      end
    end)
    if M.tilesProtected == nil then M.tilesProtected = b:IsProtected() and true or false end
    b:Hide()
    h.tiles[slot] = b
  end
  return b
end

function Window:OfflineTile(i)
  local b = self.offline[i]
  if not b then
    b = ItemTile.CreateOffline(self.content)
    self.offline[i] = b
  end
  return b
end

function Window:SectionHeader(i)
  local h = self.headers[i]
  if not h then
    h = CreateFrame("Button", nil, self.content)
    h:SetHeight(SECTION_H - 4)
    h.label = Theme:CreateFontString(h, 11)
    h.label:SetPoint("LEFT", 0, 0)
    h.meta = Theme:CreateFontString(h, 11, "OVERLAY", nil, "medium")
    h.meta:SetPoint("LEFT", h.label, "RIGHT", 6, 0)
    h.meta:SetTextColor(Theme:Color("textMuted"))
    -- a faint line after the title: sections read as groups, not a wall of icons
    h.line = h:CreateTexture(nil, "BACKGROUND")
    h.line:SetHeight(1)
    h.line:SetPoint("LEFT", h.meta, "RIGHT", 8, 0)
    h.line:SetPoint("RIGHT", h, "RIGHT", 0, 0)
    h.line:SetColorTexture(1, 1, 1, 0.06)
    h.action = textButton(h, "", function(btn) if btn.onClick then btn.onClick() end end)
    h.action:SetHeight(16)
    h.action:SetPoint("RIGHT", 0, 0)
    h:SetScript("OnClick", function(self)
      local db = M.db
      db.collapsed[self.category] = not db.collapsed[self.category] or nil
      M:QueueRefresh()
    end)
    self.headers[i] = h
  end
  return h
end

function Window:Empty(i)
  local b = self.empties[i]
  if not b then
    b = ItemTile.CreateFree(self.content)
    b:RegisterForClicks("AnyUp")
    local drop = function() M:DropOnFree(self) end
    b:SetScript("OnReceiveDrag", drop)
    b:SetScript("OnClick", drop)
    self.empties[i] = b
  end
  return b
end

-- which character this window shows (nil = you)
function Window:IsOffline()
  if self.viewChar then return true end
  return self.kind == "bank" and not M.bankLive
end

function Window:Data()
  if self:IsOffline() then
    local realm, me = Inventory.PlayerKey()
    local c = Inventory.Character(realm, self.viewChar or me) or {}
    if self.kind == "bags" then
      return Inventory.Unpack(c.bags), c.bagSpace or {}, nil, c
    end
    return Inventory.Unpack(c.bank), c.bankSpace or {}, nil, c
  end
  local ids = self.kind == "bags" and M:BagIds() or Inventory.BankIds(self.bankType)
  local items, space, firstFree = Inventory.Scan(ids, { noKeyring = self.kind == "bank" })
  if self.kind == "bags" then Inventory.SaveBags(items, space)
  elseif self.bankType ~= "account" then
    -- tab data can arrive a moment late: never overwrite the saved bank with nothing
    local total = 0
    for _, s in pairs(space) do total = total + s.total end
    if total > 0 then Inventory.SaveBank(items, space) end
  end
  return items, space, firstFree, nil
end

local function orderedCategories(groups)
  local order = {}
  for _, c in ipairs(Inventory.CATEGORIES) do
    if c.key ~= "junk" and groups[c.key] then table.insert(order, c.key) end
  end
  local special = {}
  for key in pairs(groups) do
    if key:find("^bag:") then table.insert(special, key) end
  end
  table.sort(special)
  for _, key in ipairs(special) do table.insert(order, key) end
  if groups.junk then table.insert(order, "junk") end
  return order
end

-- order inside a section (setting "Sort by"); quality is Inventory's own
local function byName(a, b)
  local na, nb = a.name or "~", b.name or "~"
  if na ~= nb then return na < nb end
  return (a.count or 1) > (b.count or 1)
end
local SORTS = {
  name = byName,
  ilvl = function(a, b)
    local ia, ib = a.ilvl or 0, b.ilvl or 0
    if ia ~= ib then return ia > ib end
    local qa, qb = a.quality or -1, b.quality or -1
    if qa ~= qb then return qa > qb end
    return byName(a, b)
  end,
}
local function sortItems(list, by)
  local f = SORTS[by]
  if f then table.sort(list, f) else Inventory.SortItems(list) end
end

-- the Vendor module, when it sells junk (it may be off: nil)
function M:Vendor()
  local v = ns:GetModule("Vendor")
  if v and v.enabled and v.db.sellJunk ~= "off" and v.SellJunk then return v end
end

-- the item list, scrolled: Blizzard's item buttons in it can't move in combat
function Window:ScrollTo(y)
  if InCombatLockdown() and M.tilesProtected ~= false then return end
  self.scroll:SetVerticalScroll(math.max(0, math.min(self.scrollRange, y)))
end

function Window:UpdateThumb()
  local view = Plain(self.scroll:GetHeight()) or 0
  self.thumb:SetShown(self.scrollRange > 0)
  if self.scrollRange <= 0 or view <= 0 then return end
  local size = math.max(18, view * view / (view + self.scrollRange))
  self.thumb:SetHeight(size)
  self.thumb:ClearAllPoints()
  self.thumb:SetPoint("TOPRIGHT", self.scroll, "TOPRIGHT", 2,
    -(view - size) * (Plain(self.scroll:GetVerticalScroll()) or 0) / self.scrollRange)
end

-- the sections as lines, top to bottom. With "Small sections share a row" those that fit
-- in one row of items stand side by side, an empty square between them; else one a line.
-- Each block gets at (its first column), cols and width.
function Window:Lines(blocks, cols, step, share)
  local lines, line, used = {}, nil, 0
  for _, b in ipairs(blocks) do
    local n = b.free and b.count or (b.collapsed and 0 or #b.list)
    local need = cols
    if share and n <= cols then
      need = math.max(n, 1)
      if not b.free then
        self.measure = self.measure or Theme:CreateFontString(self, 11)
        self.measure:SetText((b.collapsed and "+ " or "") .. Inventory.CategoryLabel(b.cat) .. "  " .. #b.list)
        need = math.max(need, math.ceil(((Plain(self.measure:GetStringWidth()) or 120) + 12) / step))
        self.measure:SetText("")
      end
      need = math.min(cols, need)
    end
    local at = line and used + 1 or 0
    if not line or at + need > cols then
      line, at = { height = 0 }, 0
      lines[#lines + 1] = line
    end
    b.at, b.cols = at, need
    used = at + need
    line[#line + 1] = b
  end
  for _, l in ipairs(lines) do
    l[#l].cols = cols - l[#l].at -- the last one: to the end of the line
    for _, b in ipairs(l) do
      b.width = b.cols * step - GAP
      -- (free space has no title: level with the items beside it)
      b.drop = b.free and #l > 1 and SECTION_H or 0
      l.height = math.max(l.height, b.height + b.drop)
    end
  end
  return lines
end

function Window:Refresh()
  if not self:IsShown() then return end
  local db = M.db
  -- Blizzard's item buttons can't be created or moved in combat: lay out after
  if InCombatLockdown() and not self:IsOffline() and M.tilesProtected ~= false then
    if not self.combatQueued then
      self.combatQueued = true
      ns:RunAfterCombat(function() self.combatQueued = false; self:Refresh() end)
    end
    self:UpdateHeader()
    return
  end

  -- bag slots strip pushes the items down while open (your own bags only, the bank's at the banker)
  local noSlots = self:IsOffline()
  if noSlots and self.slotsOpen then self.slotsOpen, self.onlyBag = false, nil; setActive(self.slotsBtn, false) end
  self.slotsBtn:SetShown(not noSlots)
  self.headerH = HEADER_H + (self.slotsOpen and SLOTBAR_H or 0)
  self.scroll:ClearAllPoints()
  self.scroll:SetPoint("TOPLEFT", PAD - EDGE, -self.headerH + EDGE)
  self.slotBar:SetShown(self.slotsOpen == true)
  if self.slotsOpen then self:LayoutSlots() end
  Inventory.split = db.splitCategories ~= false

  local items, space, firstFree, saved = self:Data()
  local offline = self:IsOffline()
  self.firstFree = firstFree
  self.items = items

  -- group
  local groups = {}
  for _, item in ipairs(items) do
    item.isNew = (not offline) and self.kind == "bags" and db.markNew and Inventory.IsNew(item) or false
    -- a bank bag (or tab) picked in the strip: only its items
    if not (self.onlyBag and item.bag ~= self.onlyBag) then
      local cat = Inventory.Category(item)
      groups[cat] = groups[cat] or {}
      table.insert(groups[cat], item)
    end
  end

  -- the tiles of the last layout: those still in use stay up, the rest go at the end
  local before = self.shown
  self.shown = {}
  self.layoutGen = (self.layoutGen or 0) + 1
  local gen = self.layoutGen
  for _, h in ipairs(self.headers) do h:Hide() end

  local size, cols = db.slotSize, db.columns
  local step = size + GAP
  local width = cols * step - GAP
  local COL_GAP = 18
  local offlineIndex, headerIndex = 0, 0
  local tileOpts = { size = size, showItemLevel = db.showItemLevel, markNew = db.markNew,
    noChip = db.showMarks == false, noCoin = db.junkCoin == false }

  -- pass 1: measure every section (and the free-space block)
  local normal = space[0] or { free = 0, total = 0 }
  self.normalSpace = normal -- for the header
  local blocks = {}
  for _, cat in ipairs(orderedCategories(groups)) do
    local list = groups[cat]
    sortItems(list, db.sortBy)
    local collapsed = db.collapsed[cat]
    table.insert(blocks, { cat = cat, list = list, collapsed = collapsed,
      height = SECTION_H + (collapsed and 0 or (math.ceil(#list / cols) * step + 6)) })
  end
  local freeCount = 0
  if db.freeSpace == "tile" then
    freeCount = 1
  elseif db.freeSpace == "slots" and normal.free > 0 then
    freeCount = math.min(normal.free, cols * 2)
  end
  if freeCount > 0 then
    table.insert(blocks, { free = true, count = freeCount, height = math.ceil(freeCount / cols) * step + 2 })
  end

  -- Two columns when one would be taller than about 60% of the screen (or
  -- by setting). Sections keep their order; the split point is the one that
  -- makes both columns as even as possible, never cutting a section.
  local mode = db.sectionColumns or "auto"
  local lines = self:Lines(blocks, cols, step, db.shareRows)
  local total = 0
  for _, l in ipairs(lines) do total = total + l.height end
  -- bags: about 60% of the screen; the bank may use the whole height below
  -- its top, down to 48 px above the screen edge
  local limit = UIParent:GetHeight() * 0.6 - self.headerH - FOOTER_H
  local k = (self:GetEffectiveScale() or 1) / (UIParent:GetEffectiveScale() or 1)
  -- one column: taller than this it scrolls
  local view = mode == "one" and UIParent:GetHeight() * 0.75 / k - self.headerH - FOOTER_H or nil
  if self.kind == "bank" then
    local top = self:GetTop()
    local room = top and (top - 48 / k) or (UIParent:GetHeight() * 0.85 / k)
    limit = math.max(limit, room - self.headerH - FOOTER_H)
    view = view and limit
  end
  local two = #lines > 1 and (mode == "two" or (mode == "auto" and total > limit))
  local split = #lines + 1 -- first line of the second column
  if two then
    local best, acc = math.huge, 0
    for i = 1, #lines - 1 do
      acc = acc + lines[i].height
      local worst = math.max(acc, total - acc)
      if worst < best then best, split = worst, i + 1 end
    end
  end

  -- pass 2: lay out
  local x, y, wrap = 0, 0, cols
  local function place(b, i)
    local col, row = (i - 1) % wrap, math.floor((i - 1) / wrap)
    local px, py = x + col * step, -(y + row * step)
    if b.placedX ~= px or b.placedY ~= py then
      b.placedX, b.placedY = px, py
      b:ClearAllPoints()
      b:SetPoint("TOPLEFT", self.content, "TOPLEFT", px, py)
    end
    b.layoutGen = gen
    table.insert(self.shown, b)
  end

  local colX, lineY, colHeight = 0, 0, 0
  for index, line in ipairs(lines) do
    if index == split then colX, lineY = width + COL_GAP, 0 end
    for _, block in ipairs(line) do
      block.x, block.y = colX + block.at * step, lineY + block.drop
    end
    lineY = lineY + line.height
    colHeight = math.max(colHeight, lineY)
  end

  for _, block in ipairs(blocks) do
    x, y, wrap = block.x, block.y, block.cols
    if block.free then
      if db.freeSpace == "tile" then
        local b = self:Empty(1)
        b:SetSize(size, size)
        b.text:SetText(normal.free)
        self:ColorFree(b.text, normal.free)
        place(b, 1)
        b:Show()
      else
        for i = 1, block.count do
          local b = self:Empty(i)
          b:SetSize(size, size)
          b.text:SetText((i == block.count and normal.free > block.count) and ("+" .. (normal.free - block.count + 1)) or "")
          b.text:SetTextColor(Theme:Color("textMuted"))
          place(b, i)
          b:Show()
        end
      end
    else
      local cat, list, collapsed = block.cat, block.list, block.collapsed
      headerIndex = headerIndex + 1
      local h = self:SectionHeader(headerIndex)
      h.category = cat
      h:ClearAllPoints()
      h:SetPoint("TOPLEFT", self.content, "TOPLEFT", x, -y)
      h:SetWidth(block.width)
      h.label:SetText((collapsed and "+ " or "") .. Inventory.CategoryLabel(cat))
      h.meta:SetText(#list)
      h.action:Hide()
      local vendor = cat == "junk" and not offline and self.kind == "bags" and M.merchantOpen and M:Vendor()
      if vendor then
        -- what Vendor would sell (its "never sell" list left out)
        local sum = 0
        for _, it in ipairs(list) do
          if not vendor:IsKept(it) then sum = sum + (it.sellPrice or 0) * (it.count or 1) end
        end
        if sum > 0 then
          setButtonText(h.action, "Sell all · " .. Inventory.FormatMoney(sum, true))
          h.action.onClick = function() vendor:SellJunk() end
          h.action:Show()
        end
      end
      h:Show()
      y = y + SECTION_H
      if not collapsed then
        for i, item in ipairs(list) do
          local b
          if offline then
            offlineIndex = offlineIndex + 1
            b = self:OfflineTile(offlineIndex)
          else
            b = self:LiveTile(item.bag, item.slot)
          end
          if b then
            tileOpts.isNew = item.isNew
            tileOpts.dim = not Inventory.Matches(item, self.query)
            ItemTile.Set(b, item, tileOpts)
            place(b, i)
          end
        end
      end
    end
  end
  for _, b in ipairs(before) do if b.layoutGen ~= gen then b:Hide() end end
  local contentWidth = two and (width * 2 + COL_GAP) or width

  -- footer: free space per bag kind
  local parts = {}
  local function add(label, s)
    if s and s.total > 0 then
      local color = s.free == 0 and "|cffe0533d" or (s.free < 5 and "|cffe8b04a" or "|cffa3a3a3")
      table.insert(parts, label .. " " .. color .. s.free .. " free|r")
    end
  end
  add(self.kind == "bags" and "Bags" or "Bank", normal)
  local keys = {}
  for key in pairs(space) do if key ~= 0 then table.insert(keys, key) end end
  table.sort(keys)
  for _, key in ipairs(keys) do
    add(key == -2 and "Keyring" or Inventory.FamilyName(key), space[key])
  end
  if self.buyBtn and not (InCombatLockdown() and self.buyBtn:IsProtected()) then
    -- buy through Blizzard's button; account bank toggle
    local atBank = not offline and M.bankLive
    if atBank then
      local canBuy = M:CanPurchaseTab(self.bankType)
      local ready = canBuy and M:PrepareTabPurchase(self)
      if not InCombatLockdown() and not ready then self.buyBtn:SetAttribute("clickbutton", nil) end
      local what = Inventory.BankTakesBags() and "bag slot" or "bank tab"
      setButtonText(self.buyBtn, canBuy and ("Buy " .. what) or ("All " .. what .. "s bought"))
    end
    self.buyBtn:SetShown(atBank and true or false)
    local account = atBank and Inventory.CanViewAccountBank()
    if self.accountBtn then
      setButtonText(self.accountBtn, self.bankType == "account" and "Character bank" or "Account bank")
      self.accountBtn:SetShown(account and true or false)
    end
  end
  self.footer:SetText(table.concat(parts, "  ·  "))

  self.content:SetSize(contentWidth, math.max(colHeight, 1))
  self.sheet:SetSize(contentWidth + EDGE * 2, colHeight + EDGE * 2)
  local shown = view and math.min(colHeight, math.floor(view)) or colHeight
  self.scroll:SetSize(contentWidth + EDGE * 2, shown + EDGE * 2)
  self.scrollRange = math.max(0, colHeight - shown)
  self.scroll:EnableMouseWheel(self.scrollRange > 0)
  self:SetSize(contentWidth + PAD * 2, self.headerH + shown + FOOTER_H)
  self:ScrollTo(self.scroll:GetVerticalScroll()) -- where it was, as far as it goes
  self:UpdateThumb()
  self:UpdateHeader(saved)
  ns.Movers:UpdateSize(self.kind)
  -- keep search / bag highlight and the tooltip of the hovered item through updates
  self:ApplySearch()
  for _, b in ipairs(self.shown) do
    if b.shItem and b:IsMouseOver() and self.scroll:IsMouseOver() then
      if ns.ItemTip and ns.ItemTip:Enabled() then
        -- fill Blizzard's tooltip again in the same frame (ours reads it), so
        -- the Shards tooltip stays up through the redraw
        local enter = b:GetScript("OnEnter")
        if enter then enter(b) end
      else
        ItemTile.ShowTooltip(b, b.shItem)
      end
      break
    end
  end
end

function Window:ColorFree(fs, free)
  if free == 0 then fs:SetTextColor(Theme:Color("danger"))
  elseif free < 5 then fs:SetTextColor(Theme:Color("warning"))
  else fs:SetTextColor(Theme:Color("text")) end
end

-- the tracked currencies, icon and count each (live bags only)
function Window:UpdateTokens(offline)
  local t = self.tokens
  if not t then return end
  local CC = C_CurrencyInfo
  local parts, names = {}, {}
  if not offline and CC and CC.GetBackpackCurrencyInfo then
    for i = 1, (MAX_WATCHED_TOKENS or 3) do
      local ok, info = pcall(CC.GetBackpackCurrencyInfo, i)
      if not (ok and type(info) == "table" and info.name) then break end
      local count = Plain(info.quantity) or 0
      table.insert(parts, ("|T%s:12:12:0:0:64:64:5:59:5:59|t %d"):format(tostring(info.iconFileID or 134400), count))
      table.insert(names, info.name .. ": " .. count)
    end
  end
  t.text:SetText(table.concat(parts, "   "))
  t.text:SetTextColor(Theme:Color("text"))
  t.names = #names > 0 and table.concat(names, "\n") or nil
  t:SetWidth((Plain(t.text:GetStringWidth()) or 0) + 2)
  t:SetShown(#parts > 0)
end

function Window:UpdateHeader(saved)
  local realm, me = Inventory.PlayerKey()
  local who = self.viewChar or me
  local data = saved or Inventory.Character(realm, who) or {}
  local offline = self:IsOffline()

  if self.kind == "bags" then
    self.title:SetText(self.viewChar and (self.viewChar .. " · Bags") or "Bags")
    self.money.text:SetText(Inventory.FormatMoney(offline and (data.money or 0) or GetMoney(), true))
    self.money:SetWidth((Plain(self.money.text:GetStringWidth()) or 60) + 2)
    self:UpdateTokens(offline)
  else
    local name = self.bankType == "account" and "Account bank" or "Bank"
    self.title:SetText(self.viewChar and (self.viewChar .. " · " .. name) or name)
  end

  -- free slots next to the title (normal bags; special bags are in the footer)
  local s = self.normalSpace or { free = 0, total = 0 }
  local color = s.free == 0 and "|cffe0533d" or (s.free < 5 and "|cffe8b04a" or "|cffa3a3a3")
  local freeText = color .. s.free .. "|r |cff6e6e6e/ " .. s.total .. " free|r"
  if offline then
    local when = self.kind == "bags" and data.seen or data.bankSaved
    self.sub:SetText(freeText .. "  ·  read only, saved " .. Inventory.Ago(when))
  elseif self.kind == "bank" then
    self.sub:SetText(freeText .. "  ·  at the banker")
  else
    self.sub:SetText(freeText)
  end

  -- the characters button shows whose bags these are
  setClassIcon(self.charBtn.icon, data.class)
  self.charBtn.hintTitle = who
  self.charBtn.hintText = "Show another character's bags and bank (read only)."
end

function Window:ApplySearch()
  for _, b in ipairs(self.shown) do
    if b.shItem then
      local match = Inventory.Matches(b.shItem, self.query)
      if self.highlightBag and b.shItem.bag ~= self.highlightBag then match = false end -- hovering a bag slot
      b:SetAlpha(match and 1 or 0.25)
    end
  end
end

--------------------------------------------------------------------------
-- Opening and closing
--------------------------------------------------------------------------

function M:BagIds()
  local ids = {}
  for _, id in ipairs(Inventory.BAG_IDS) do table.insert(ids, id) end
  if Inventory.NumSlots(Inventory.KEYRING) > 0 then table.insert(ids, Inventory.KEYRING) end
  return ids
end

-- Our window follows Blizzard's bag calls (hooked, below) but never calls them:
-- OpenAllBags / CloseAllBags run from our code write Blizzard's bag state
-- tainted, and with the gamepad UI on the window manager reads it when the
-- merchant closes (CloseAllBags(MerchantFrame)): gamepad targeting blocked
-- (SetPreferredGamepadInteractTarget forbidden, 2026-12-21). Instead we keep
-- who opened ours: "user" (your key, a button) or "auto" (a vendor, the
-- mailbox...: Blizzard's OpenAllBags(frame)), and an automatic close only
-- closes bags opened automatically.
function M:OpenBags()
  self.openedBy = "user"
  self.bags:Show()
end

local pickupItem = C_Container.PickupContainerItem
local itemLink = C_Container.GetContainerItemLink

-- An item's menu (Alt + right-click with the mouse; BagsPad.lua adds rows and
-- its key). "Destroy" asks first.
function M:ItemMenu(tile)
  local item = tile and tile.live and tile.shItem
  if not item or not item.bag or GetCursorInfo() then return end
  local getInfo = C_Item.GetItemInfo
  local name = item.link and getInfo(item.link) or ""
  local items = { { text = name, isTitle = true } }
  self:ItemMenuRows(items, tile, item, name)
  table.insert(items, { text = CANCEL or "Cancel", func = function() end })
  ns.Kit:Menu(tile, items, { anchor = "TOPLEFT", relPoint = "TOPRIGHT", x = 10, y = 0, width = 180 })
end

function M:ItemMenuRows(items, tile, item)
  if (item.count or 1) > 1 and StackSplitFrame and StackSplitFrame.OpenStackSplitFrame and tile.SplitStack then
    table.insert(items, { text = "Split stack", func = function()
      StackSplitFrame:OpenStackSplitFrame(item.count, tile, "BOTTOMLEFT", "TOPLEFT")
    end })
  end
  table.insert(items, { text = "Destroy", color = { Theme:Color("danger") }, disabled = item.locked,
    func = function() ns.Kit:CloseMenu(); self:AskDestroy(item) end })
end

-- Destroy asks like Blizzard's: rare and better need the word typed.
function M:AskDestroy(item)
  local link, bag, slot = item.link, item.bag, item.slot
  if not link then return end
  local label = link .. (((item.count or 1) > 1) and (" x" .. item.count) or "")
  local word = DELETE_ITEM_CONFIRM_STRING or "DELETE"
  local typed = (item.quality or 0) >= 3
  ns.Popup:Ask({
    text = typed and ("Destroy " .. label .. "?\n\nType \"" .. word .. "\" to confirm.")
      or ("Destroy " .. label .. "?"),
    acceptText = "Destroy", danger = true,
    input = typed, maxLetters = typed and 32 or nil,
    accept = function(text)
      if typed and strupper(strtrim(text or "")) ~= strupper(word) then
        ns:Print("Not destroyed: type " .. word .. " to confirm.")
        return
      end
      self:DestroyItem(bag, slot, link)
    end,
  })
end

-- Picks the item up and deletes it, only if the slot still holds it (it may
-- have moved or been sold while the question was open).
function M:DestroyItem(bag, slot, link)
  if itemLink(bag, slot) ~= link then
    ns:Print("The item moved: nothing was destroyed.")
    return
  end
  if GetCursorInfo() then ClearCursor() end
  pickupItem(bag, slot)
  if GetCursorInfo() == "item" then DeleteCursorItem() end
end

function M:CloseBags()
  self.bags:Hide() -- OnWindowHidden closes Blizzard's side too
end

function M:ToggleBags()
  if self.bags:IsShown() then self:CloseBags() else self:OpenBags() end
end

function M:ToggleBank()
  self.bank:SetShown(not self.bank:IsShown())
end

function M:OnWindowHidden(f)
  if f.kind == "bags" then
    ns.Kit:CloseMenu()
    self.openedBy = nil -- never CloseAllBags from here (see OpenBags)
  elseif f.kind == "bank" and self.bankLive then
    C_Bank.CloseBankFrame()
  end
end

-- Blizzard's bag functions fire in bursts (ToggleAllBags calls OpenBag for
-- every bag...): collect one frame's worth and act once. toggle > open > close.
function M:QueueBagAction(action)
  local p = self.pendingAction
  if action == "toggle" or p == nil or (action == "open" and p == "close") then
    self.pendingAction = action
  end
  if self.actionQueued then return end
  self.actionQueued = true
  C_Timer.After(0, function()
    self.actionQueued = false
    local a = self.pendingAction
    self.pendingAction = nil
    local shown = self.bags:IsShown()
    if a == "toggle" then
      self:ToggleBags() -- your key: ours, whatever Blizzard's hidden bags think
    elseif a == "open" and not shown then
      self.bags:Show()
      self.openedBy = "auto"
    elseif a == "close" and shown and self.openedBy == "auto" then
      -- leaving a vendor closes the bags it opened, not the ones you opened
      self:CloseBags()
    end
  end)
end

function M:ReplaceBlizzard()
  local hidden = CreateFrame("Frame")
  hidden:Hide()
  for i = 1, (NUM_CONTAINER_FRAMES or 13) do
    local f = _G["ContainerFrame" .. i]
    if f then f:SetParent(hidden) end
  end
  if ContainerFrameCombinedBags then ContainerFrameCombinedBags:SetParent(hidden) end
  for _, fn in ipairs({ "OpenAllBags", "OpenBackpack", "OpenBag" }) do
    if _G[fn] then hooksecurefunc(fn, function() self:QueueBagAction("open") end) end
  end
  for _, fn in ipairs({ "CloseAllBags", "CloseBackpack", "CloseBag" }) do
    if _G[fn] then hooksecurefunc(fn, function() self:QueueBagAction("close") end) end
  end
  -- (ToggleBackpack_Combined: the gamepad radial's Bags calls it directly, and
  -- when Blizzard's unseen bags count as open it only hides them, no other call)
  for _, fn in ipairs({ "ToggleAllBags", "ToggleBackpack", "ToggleBag", "ToggleBackpack_Combined" }) do
    if _G[fn] then hooksecurefunc(fn, function() self:QueueBagAction("toggle") end) end
  end
  -- the bank: Blizzard's bank frame stays out of sight; ours opens instead.
  -- It still opens and closes itself (its own events, secure code),
  -- unseen in the hidden parent: the game's item click reads its bank type
  -- for right-click deposits, and a value written by addon code there blocks
  -- every bag item click (UseContainerItem) until /reload.
  if BankFrame then
    BankFrame:SetParent(hidden)
  end
end

--------------------------------------------------------------------------
-- Refresh scheduling
--------------------------------------------------------------------------

-- just the cooldown spirals of the shown slots
function Window:UpdateCooldowns()
  for _, b in ipairs(self.shown or {}) do
    local item = b.shItem
    if b.live and b.shCd and item and item.bag and item.slot then
      local start, duration, enable = C_Container.GetContainerItemCooldown(item.bag, item.slot)
      pcall(CooldownFrame_Set, b.shCd, start, duration, enable)
    end
  end
end

-- an item was picked up or put down: only its tile changes. A swap or a sale brings
-- BAG_UPDATE_DELAYED too.
function M:UpdateLock(bag, slot)
  if not slot then return end -- one you wear
  for _, w in ipairs({ self.bags, self.bank }) do
    local holder = w:IsShown() and not w:IsOffline() and w.holders[bag]
    local b = holder and holder.tiles[slot]
    local item = b and b:IsShown() and b.shItem
    if item and item.bag == bag and item.slot == slot then
      local info = C_Container.GetContainerItemInfo(bag, slot)
      item.locked = info and Plain(info.isLocked) and true or false
      ItemTile.SetLocked(b, item.locked)
    end
  end
end

-- is an item on screen still waiting for its name?
function M:Awaits(itemID)
  for _, w in ipairs({ self.bags, self.bank }) do
    if w:IsShown() then
      for _, item in ipairs(w.items or {}) do
        if item.pending and item.itemID == itemID then return true end
      end
    end
  end
  return false
end

function M:QueueRefresh(delay)
  if self.refreshQueued then return end
  self.refreshQueued = true
  C_Timer.After(delay or 0.05, function()
    self.refreshQueued = false
    if self.bags:IsShown() then ns:SafeCall("Bags:Refresh", self.bags.Refresh, self.bags) end
    if self.bank:IsShown() then ns:SafeCall("Bags:Refresh", self.bank.Refresh, self.bank) end
  end)
end

--------------------------------------------------------------------------
-- Free space drop target
--------------------------------------------------------------------------

-- Blizzard's item buttons for every bag slot, made out of combat at login so
-- the bags work in a fight even if they were never opened before
function M:PrebuildTiles()
  if InCombatLockdown() then return end
  for _, bag in ipairs(self:BagIds()) do
    for slot = 1, Inventory.NumSlots(bag) do self.bags:LiveTile(bag, slot) end
  end
end

function M:DropOnFree(win)
  if GetCursorInfo() ~= "item" or not win.firstFree then return end
  local pickup = C_Container.PickupContainerItem
  if pickup then pickup(win.firstFree.bag, win.firstFree.slot) end
end

--------------------------------------------------------------------------
-- Gold of every character, characters menu
--------------------------------------------------------------------------

-- every character's gold, in a Shards panel under the money
function M:ShowGoldPanel(owner)
  local p = self.goldPanel
  if not p then
    p = Theme:CreatePanel(nil, UIParent)
    p:SetFrameStrata("TOOLTIP")
    p:EnableMouse(false)
    p.title = Theme:CreateFontString(p, 12)
    p.title:SetPoint("TOPLEFT", 12, -10)
    p.title:SetText("Gold · all characters")
    p.realm = Theme:CreateFontString(p, 10, "OVERLAY", nil, "medium")
    p.realm:SetPoint("TOPRIGHT", -12, -12)
    p.realm:SetTextColor(Theme:Color("textMuted"))
    p.rows = {}
    p.line = p:CreateTexture(nil, "ARTWORK")
    p.line:SetHeight(1)
    p.line:SetColorTexture(1, 1, 1, 0.08)
    p.totalL = Theme:CreateFontString(p, 12)
    p.totalL:SetText("Total")
    p.totalR = Theme:CreateFontString(p, 12)
    self.goldPanel = p
  end
  p.realm:SetText(GetRealmName())
  local y, total = -32, 0
  local list = Inventory.Characters()
  for i, ch in ipairs(list) do
    local row = p.rows[i]
    if not row then
      row = {
        name = Theme:CreateFontString(p, 12),
        level = Theme:CreateFontString(p, 10, "OVERLAY", nil, "medium"),
        money = Theme:CreateFontString(p, 12),
      }
      row.level:SetTextColor(Theme:Color("textMuted"))
      p.rows[i] = row
    end
    local c = ch.data
    total = total + (c.money or 0)
    row.name:SetText(ch.name)
    row.name:SetTextColor(classColor(c.class))
    row.name:ClearAllPoints()
    row.name:SetPoint("TOPLEFT", 12, y)
    row.level:SetText(c.level or "")
    row.level:ClearAllPoints()
    row.level:SetPoint("LEFT", row.name, "RIGHT", 6, 0)
    row.money:SetText(Inventory.FormatMoney(c.money or 0, true))
    row.money:ClearAllPoints()
    row.money:SetPoint("TOPRIGHT", -12, y)
    for _, fs in pairs(row) do fs:Show() end
    y = y - 20
  end
  for i = #list + 1, #p.rows do
    for _, fs in pairs(p.rows[i]) do fs:Hide() end
  end
  p.line:ClearAllPoints()
  p.line:SetPoint("TOPLEFT", 12, y - 4)
  p.line:SetPoint("TOPRIGHT", -12, y - 4)
  p.totalL:ClearAllPoints()
  p.totalL:SetPoint("TOPLEFT", 12, y - 12)
  p.totalR:ClearAllPoints()
  p.totalR:SetPoint("TOPRIGHT", -12, y - 12)
  p.totalR:SetText(Inventory.FormatMoney(total, true))
  p:SetSize(260, -y + 34)
  p:ClearAllPoints()
  p:SetPoint("BOTTOMRIGHT", owner, "TOPRIGHT", 0, 8)
  p:Show()
end

function M:HideGoldPanel()
  if self.goldPanel then self.goldPanel:Hide() end
end

function M:ShowCharacter(name)
  local _, me = Inventory.PlayerKey()
  local view = (name ~= me) and name or nil
  self.bags.viewChar, self.bank.viewChar = view, view
  ns.Kit:CloseMenu()
  self:QueueRefresh(0)
end

-- the question before forgetting a character; OnEnable
local function registerPopups()
  StaticPopupDialogs["SHARDS_FORGET_CHARACTER"] = {
    text = "Forget %s? Their saved bags, bank and gold are removed from Shards UI.",
    button1 = YES, button2 = NO,
    OnAccept = function(_, data)
      Inventory.RemoveCharacter(data.realm, data.name)
      M:ShowCharacter(nil)
    end,
    timeout = 0, whileDead = true, hideOnEscape = true,
  }
end

-- characters in the shared menu (Kit:Menu); right-click forgets one
function M:ToggleCharacterMenu(anchor)
  local items = { { text = "Show bags of", isTitle = true } }
  for _, ch in ipairs(Inventory.Characters()) do
    local r, g, b = classColor(ch.data.class)
    table.insert(items, {
      text = ch.name .. "  |cff8a8a8a" .. (ch.data.level or "?") .. "|r",
      color = { r, g, b },
      hint = ch.isMe and "you" or Inventory.Ago(ch.data.seen),
      func = function() self:ShowCharacter(ch.name) end,
      funcRight = not ch.isMe and function()
        ns.Kit:CloseMenu()
        ns.Popup:Show("SHARDS_FORGET_CHARACTER", ch.name, nil, { realm = ch.realm, name = ch.name })
      end or nil,
    })
  end
  table.insert(items, { divider = true })
  table.insert(items, { text = "Right-click a character to forget it", isTitle = true })
  ns.Kit:Menu(anchor, items, { anchor = "TOPRIGHT", relPoint = "BOTTOMRIGHT", y = -4, width = 230 })
end

--------------------------------------------------------------------------
-- Events
--------------------------------------------------------------------------

function M:OnEvent(event, arg1, arg2)
  if event == "BAG_UPDATE_DELAYED" and not Inventory.IsSeeded() then
    -- container info can be empty at login: the first full update seeds "New"
    self:PrebuildTiles()
    local items, space = Inventory.Scan(self:BagIds())
    Inventory.SeedSeen(items)
    Inventory.SaveBags(items, space)
  end
  -- cooldowns tick often (usable quest items): only the spirals, no redraw
  if event == "BAG_UPDATE_COOLDOWN" then
    for _, w in ipairs({ self.bags, self.bank }) do
      if w and w:IsShown() then w:UpdateCooldowns() end
    end
    return
  end
  if event == "ITEM_LOCK_CHANGED" then return self:UpdateLock(arg1, arg2) end
  if event == "BAG_UPDATE_DELAYED" or event == "BAG_CONTAINER_UPDATE"
      or event == "PLAYERBANKSLOTS_CHANGED"
      or event == "BANK_TABS_CHANGED" or event == "BANK_TAB_SETTINGS_UPDATED"
      or event == "PLAYER_ACCOUNT_BANK_TAB_SLOTS_CHANGED" then
    self:QueueRefresh()
  elseif event == "GET_ITEM_INFO_RECEIVED" then
    if arg2 and self:Awaits(arg1) then self:QueueRefresh(0.3) end
  elseif event == "PLAYER_MONEY" then
    Inventory.SaveMoney()
    if self.bags:IsShown() then self.bags:UpdateHeader() end
  elseif event == "CURRENCY_DISPLAY_UPDATE" then
    if self.bags:IsShown() then self.bags:UpdateTokens(self.bags:IsOffline()) end
  elseif event == "MERCHANT_SHOW" then
    self.merchantOpen = true -- the Junk section offers "Sell all" (Vendor)
    self:QueueRefresh()
  elseif event == "MERCHANT_CLOSED" then
    self.merchantOpen = false
    self:QueueRefresh()
  elseif event == "BANKFRAME_OPENED" then
    self.bankLive = true
    self.bank.viewChar, self.bags.viewChar = nil, nil
    self:ShowBlizzardBank(true)
    self.bank:Show()
    self:OpenBags()
  elseif event == "BANKFRAME_CLOSED" then
    self.bankLive = false
    self.bank.bankType, self.bank.onlyBag = nil, nil
    self:ShowBlizzardBank(false)
    if self.bank:IsShown() then self.bank:Hide() end
  elseif event == "PLAYER_ENTERING_WORLD" then
    Inventory.ClearCache()
    self:PrebuildTiles()
    local items, space = Inventory.Scan(self:BagIds())
    Inventory.SeedSeen(items) -- only the first time: zoning keeps unhovered items new
    Inventory.SaveBags(items, space)
  elseif event == "PLAYER_LEAVING_WORLD" or event == "PLAYER_LOGOUT" then
    -- leaving world fires while containers still read; by logout they may be
    -- empty, and SaveBags then keeps what was stored
    local items, space = Inventory.Scan(self:BagIds())
    Inventory.SaveBags(items, space) -- also refreshes money unless it reads 0
  end
end

local EVENTS = { "BAG_UPDATE_DELAYED", "ITEM_LOCK_CHANGED", "BAG_UPDATE_COOLDOWN", "PLAYERBANKSLOTS_CHANGED",
  "GET_ITEM_INFO_RECEIVED", "PLAYER_MONEY", "MERCHANT_SHOW", "MERCHANT_CLOSED",
  "BANKFRAME_OPENED", "BANKFRAME_CLOSED", "PLAYER_ENTERING_WORLD", "PLAYER_LEAVING_WORLD", "PLAYER_LOGOUT",
  "CURRENCY_DISPLAY_UPDATE",
  "BANK_TABS_CHANGED", "BANK_TAB_SETTINGS_UPDATED", "PLAYER_ACCOUNT_BANK_TAB_SLOTS_CHANGED",
  "BAG_CONTAINER_UPDATE" }

function M:OnEnable()
  self.db.collapsed = self.db.collapsed or {}
  registerPopups()
  self.bags = self:CreateWindow("bags")
  self.bank = self:CreateWindow("bank")
  ns.Movers:Register(self.bags, "bags", "Bags", POINTS.bags, { window = true })
  -- the bank: an NPC window in the window row, beside a menu window
  self.bank:ClearAllPoints()
  self.bank:SetPoint("TOPLEFT", ns.Windows:Add(self.bank, "npc"), "TOPLEFT")
  -- take over the bags first: nothing below may stop B from opening ours
  ns:SafeCall("Bags:ReplaceBlizzard", self.ReplaceBlizzard, self)
  for _, e in ipairs(EVENTS) do self:RegisterEvent(e, "OnEvent") end
end

--------------------------------------------------------------------------
-- Settings: every row applies live (a redraw)
--------------------------------------------------------------------------

function M:OnSettingChanged()
  if self.bags then self:QueueRefresh(0) end
end

--------------------------------------------------------------------------
-- /shards bags debug: what this client reports for containers and the bank.
-- Printed, and saved in ShardsDB.global.bagDebug (readable after /reload).
--------------------------------------------------------------------------

function M:Diagnose()
  local lines = {}
  local function add(...) local t = {} for i = 1, select("#", ...) do t[i] = tostring((select(i, ...))) end table.insert(lines, table.concat(t, " ")) end
  add("time", date("%Y-%m-%d %H:%M:%S"), "bankLive", self.bankLive)
  add("BANK_CONTAINER", BANK_CONTAINER, "KEYRING_CONTAINER", KEYRING_CONTAINER, "NUM_BAG_SLOTS", NUM_BAG_SLOTS,
    "NUM_BANKBAGSLOTS", NUM_BANKBAGSLOTS, "NUM_TOTAL_EQUIPPED_BAG_SLOTS", NUM_TOTAL_EQUIPPED_BAG_SLOTS)
  if Enum and Enum.BagIndex then
    local keys = {}
    for k, v in pairs(Enum.BagIndex) do table.insert(keys, k .. "=" .. tostring(v)) end
    table.sort(keys)
    add("Enum.BagIndex", table.concat(keys, " "))
  end
  add("ours: KEYRING", Inventory.KEYRING, "BANK_IDS", table.concat(Inventory.BANK_IDS, ","))
  local toInv = C_Container.ContainerIDToInventoryID
  for id = -6, 16 do
    local n = Inventory.NumSlots(id)
    local free, family = 0, 0
    if n > 0 then free, family = Inventory.FreeSlots(id) end
    local inv
    if toInv then local ok, v = pcall(toInv, id); inv = ok and v or "err" end
    if n > 0 or (inv and inv ~= "err") then
      add("container", id, "slots", n, "free", free, "family", family, "inv", inv)
    end
  end
  if type(C_Bank) == "table" then
    local keys = {}
    for k in pairs(C_Bank) do table.insert(keys, k) end
    table.sort(keys)
    add("C_Bank:", table.concat(keys, " "))
  end
  -- bank tabs as the game sends them (name bytes show odd characters)
  if C_Bank and C_Bank.FetchPurchasedBankTabData then
    for _, kind in ipairs({ "character", "account" }) do
      local ok, tabs = pcall(C_Bank.FetchPurchasedBankTabData, Inventory.BankType(kind))
      if ok and type(tabs) == "table" then
        for i, t in ipairs(tabs) do
          local name = t.name
          local bytes = type(name) == "string" and table.concat({ name:byte(1, -1) }, ",") or "-"
          add("tab", kind, i, "ID", t.ID, "name", tostring(name), "bytes", bytes, "icon", type(t.icon), tostring(t.icon))
        end
      else
        add("tabs", kind, "none or error", tostring(tabs))
      end
    end
  end
  add("Theme font", ns.Theme.media.font)
  ns.db.global.bagDebug = lines
  for _, l in ipairs(lines) do ns:Print(l) end
  ns:Print("Saved. /reload so the file is written.")
end

--------------------------------------------------------------------------
-- Buying a bank slot (a "tab" in the game's code): Blizzard's purchase button does the
-- protected buy and shows its own confirmation with the price. Our button
-- is a click-through to it (an action button of type "click").
--------------------------------------------------------------------------

local function blizzardTabPurchaseButton()
  local panel = _G.BankPanel or (BankFrame and BankFrame.BankPanel)
  local prompt = panel and panel.PurchasePrompt
  local cost = prompt and prompt.TabCostFrame
  return cost and cost.PurchaseButton
end

function M:CreateTabPurchaseButton(parent)
  local ok, b = pcall(CreateFrame, "Button", nil, parent, "InsecureActionButtonTemplate, BackdropTemplate")
  if not ok or not b then b = CreateFrame("Button", nil, parent, "SecureActionButtonTemplate, BackdropTemplate") end
  Theme:ApplyBackdrop(b, "raised")
  b:SetHeight(20)
  b.text = Theme:CreateFontString(b, 11)
  b.text:SetPoint("CENTER")
  b:RegisterForClicks("AnyUp", "AnyDown")
  b:SetAttribute("type", "click")
  b:HookScript("OnEnter", function(self) self:SetBackdropColor(Theme:Color("raisedHover")) end)
  b:HookScript("OnLeave", function(self) self:SetBackdropColor(Theme:Color("raised")) end)
  return b
end

-- Point our button at Blizzard's and tell it which bank; out of combat only.
function M:PrepareTabPurchase(win)
  if InCombatLockdown() then return false end
  local target = blizzardTabPurchaseButton()
  if not target then return false end
  win.buyBtn:SetAttribute("clickbutton", target)
  pcall(target.SetAttribute, target, "overrideBankType", Inventory.BankType(win.bankType))
  return true
end

function M:CanPurchaseTab(kind)
  if not (C_Bank and C_Bank.CanPurchaseBankTab) then return false end
  local ok, can = pcall(C_Bank.CanPurchaseBankTab, Inventory.BankType(kind))
  return ok and Plain(can) and true or false
end

-- how many bank slots are bought, the bank's own included
function M:BoughtBankSlots(kind)
  local ok, n = pcall(C_Bank.FetchNumPurchasedBankTabs, Inventory.BankType(kind))
  return ok and Plain(n) or 0
end

-- the hint of a slot not bought yet; only the next one has a price
function M:BankSlotPrice(kind, isNext)
  local ok, data = pcall(C_Bank.FetchNextPurchasableBankTabData, Inventory.BankType(kind))
  local cost = isNext and ok and data and Plain(data.tabCost)
  if not cost then return "Slots are bought in order." end
  return "Price: " .. Inventory.FormatMoney(cost, true) .. ". \"Buy bag slot\" is at the bottom of the window."
end

--------------------------------------------------------------------------
-- Bank tabs strip, where the bank takes no bags: one button per bought tab.
--   hover: light up that tab's items, name and deposit settings
--   left-click: show only that tab (again: all)
--   right-click: Blizzard's tab settings (name, icon, deposit rules)
--------------------------------------------------------------------------

local function bankPanel()
  return _G.BankPanel or (BankFrame and BankFrame.BankPanel)
end

local function purchasedTabs(kind)
  if not (C_Bank and C_Bank.FetchPurchasedBankTabData) then return {} end
  local ok, data = pcall(C_Bank.FetchPurchasedBankTabData, Inventory.BankType(kind))
  return (ok and type(data) == "table") and data or {}
end

function M:OpenTabSettings(win, bagID)
  if InCombatLockdown() then ns:Print("Bank tab settings can't be opened in combat.") return end
  local panel = bankPanel()
  local menu = panel and panel.TabSettingsMenu
  local event = BankPanelTabSettingsMenuMixin and BankPanelTabSettingsMenuMixin.Event
    and BankPanelTabSettingsMenuMixin.Event.OpenTabSettingsRequested
  if not (menu and event and menu.TriggerEvent) then
    ns:Print("Tab settings are not available on this client.")
    return
  end
  -- the menu lives inside Blizzard's (hidden) bank frame: show it on its own
  -- the menu follows Blizzard's bank type, which addon code must not set
  -- (see ShowBlizzardBank): only the bank it already shows
  local want = Inventory.BankType(win.bankType)
  if panel.GetActiveBankType then
    local ok, cur = pcall(panel.GetActiveBankType, panel)
    if ok and cur ~= nil and cur ~= want then
      ns:Print("Settings for these tabs can't be opened from here.")
      return
    end
  end
  if menu:IsShown() then menu:Hide() end
  menu:SetParent(UIParent)
  menu:ClearAllPoints()
  menu:SetPoint("TOPLEFT", win, "TOPRIGHT", 8, 0)
  menu:SetFrameStrata("DIALOG")
  menu:EnableMouse(true)
  menu:TriggerEvent(event, bagID)
end

function Window:TabButton(i)
  self.tabButtons = self.tabButtons or {}
  local b = self.tabButtons[i]
  if b then return b end
  b = CreateFrame("Button", nil, self.slotBar)
  b:SetSize(30, 30)
  b.bg = b:CreateTexture(nil, "BACKGROUND")
  b.bg:SetAllPoints()
  local r, g, bl = Theme:Color("raised")
  b.bg:SetColorTexture(r, g, bl, 0.9)
  b.icon = b:CreateTexture(nil, "ARTWORK")
  b.icon:SetPoint("TOPLEFT", 1, -1)
  b.icon:SetPoint("BOTTOMRIGHT", -1, 1)
  b.icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
  b.sel = selectionEdge(b)
  local hl = b:CreateTexture(nil, "HIGHLIGHT")
  hl:SetAllPoints()
  hl:SetColorTexture(1, 1, 1, 0.1)
  b:RegisterForClicks("LeftButtonUp", "RightButtonUp")
  b:SetScript("OnClick", function(btn, mouse)
    if mouse == "RightButton" then
      M:OpenTabSettings(self, btn.bagID)
    else
      self:ShowOnlyBag(btn.bagID)
    end
  end)
  b:SetScript("OnEnter", function(btn)
    self.highlightBag = btn.bagID
    self:ApplySearch()
    local n = Inventory.NumSlots(btn.bagID)
    local free = n > 0 and (Inventory.FreeSlots(btn.bagID)) or 0
    showHint(btn, btn.tabName or "Bank tab",
      (n - free) .. " of " .. n .. " slots used.\nLeft-click: show only this tab. Right-click: name, icon and deposit rules.")
  end)
  b:SetScript("OnLeave", function(btn)
    self.highlightBag = nil
    self:ApplySearch()
    hideHint(btn)
  end)
  self.tabButtons[i] = b
  return b
end

function Window:LayoutTabs()
  for _, b in ipairs(self.slotButtons) do b:Hide() end
  local tabs = purchasedTabs(self.bankType)
  local x = 0
  for i, tab in ipairs(tabs) do
    local b = self:TabButton(i)
    b.bagID = Plain(tab.ID) or tab.ID
    -- name: what the game calls it, or "Tab N" when empty or not text
    local name = type(tab.name) == "string" and Plain(tab.name) or nil
    b.tabName = (name and name:find("%S")) and name or ("Tab " .. i)
    -- icon: a file id or path; anything else (0, empty) gets a bag icon
    local icon = tab.icon
    -- 134400 is the game's question mark (a tab with no icon chosen)
    if not ((type(icon) == "number" and icon > 0 and icon ~= 134400) or (type(icon) == "string" and icon ~= "")) then
      icon = [[Interface\Icons\INV_Misc_Bag_08]]
    end
    b.icon:SetTexture(icon)
    b.sel:SetShown(self.onlyBag ~= nil and self.onlyBag == b.bagID)
    b:ClearAllPoints()
    b:SetPoint("LEFT", x, 0)
    b:Show()
    x = x + 34
  end
  for i = #tabs + 1, #(self.tabButtons or {}) do self.tabButtons[i]:Hide() end
end

--------------------------------------------------------------------------
-- Blizzard's bank frame opens and closes itself, invisible (ReplaceBlizzard).
-- Never Show it, set its bank type or replace its methods from here: the
-- game's bag item click reads that state, and once addon code has touched it
-- every item click is blocked until /reload. Right-click deposits therefore
-- go where Blizzard's frame points (the character bank); drag items to the
-- account bank.
--------------------------------------------------------------------------

function M:ShowBlizzardBank(open)
  if open or not BankFrame or InCombatLockdown() then return end
  local panel = BankFrame.BankPanel or _G.BankPanel
  local target = panel and panel.PurchasePrompt and panel.PurchasePrompt.TabCostFrame
    and panel.PurchasePrompt.TabCostFrame.PurchaseButton
  if target then pcall(target.SetAttribute, target, "overrideBankType", nil) end
end
