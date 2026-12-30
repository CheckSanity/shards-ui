local addonName, ns = ...

-- Item tiles for the bag and bank windows. Same look as action buttons
-- (DESIGN.md "Bags"): hairline frame, soft inner shadow; quality is the one
-- colour (1px inner line, uncommon and better); marks always in the same
-- corner: BoE / quest top left, count or item level bottom right, junk coin
-- bottom left; new items glow until hovered.
--
-- Live tiles are Blizzard's own container item buttons (using, equipping,
-- splitting, selling and dragging behave exactly like Blizzard's bags, in
-- combat too). Their parent frame carries the bag id (the template reads
-- GetParent():GetID()). Offline tiles (bank away from the banker, other
-- characters) are plain read-only buttons.

local Theme = ns.Theme
local Inventory = ns.Inventory
local Plain = ns.Compat.Plain
local IsSecret = ns.Compat.IsSecret

local ItemTile = {}
ns.ItemTile = ItemTile

local counter = 0

-- the marks on a tile, smaller on a handheld (asked with the first tile: this file loads
-- before ns.Input knows)
local MARKS
local function marks()
  MARKS = MARKS or ns.Input:Layout() == "handheld" and { chip = 7, chipH = 9, corner = 9, arrow = 9 }
    or { chip = 8, chipH = 10, corner = 10, arrow = 11 }
  return MARKS
end

local function setGradient(t, orientation, a1, a2, c)
  c = c or 0
  if CreateColor and pcall(t.SetGradient, t, orientation, CreateColor(c, c, c, a1), CreateColor(c, c, c, a2)) then return end
  if t.SetGradientAlpha then t:SetGradientAlpha(orientation, c, c, c, a1, c, c, c, a2) end
end

-- four strips along the inside of `anchor`: shadow (c = 0) or glow (c = 1)
local function edgeStrips(parent, anchor, layer, sub, depth, alpha, c)
  local list = {}
  local function strip(p1, p2, horizontal, orientation, aMin, aMax)
    local t = parent:CreateTexture(nil, layer, nil, sub)
    t:SetTexture(Theme.media.flat)
    t:SetPoint(p1, anchor, p1)
    t:SetPoint(p2, anchor, p2)
    if horizontal then t:SetHeight(depth) else t:SetWidth(depth) end
    setGradient(t, orientation, aMin, aMax, c)
    table.insert(list, t)
  end
  strip("TOPLEFT", "TOPRIGHT", true, "VERTICAL", 0, alpha)
  strip("BOTTOMLEFT", "BOTTOMRIGHT", true, "VERTICAL", alpha, 0)
  strip("TOPLEFT", "BOTTOMLEFT", false, "HORIZONTAL", alpha, 0)
  strip("TOPRIGHT", "BOTTOMRIGHT", false, "HORIZONTAL", 0, alpha)
  return list
end

local function setShown(list, shown)
  for _, t in ipairs(list) do t:SetShown(shown) end
end

-- Blizzard template extras we replace with our own marks
local EXTRAS = { "IconBorder", "IconOverlay", "IconOverlay2", "NewItemTexture", "BattlepayItemTexture",
  "flash", "JunkIcon", "UpgradeIcon", "searchOverlay", "ItemContextOverlay", "ExtendedSlot", "BagIndicator",
  -- the Gamepad UI's gold slot focus (ItemSlotState_Focused): Shards' pad marker shows focus (Shards_Gamepad/Core/Focus.lua)
  "Highlight" }

-- Our look on top of any button that has an icon texture.
local function decorate(b)
  local name = b:GetName()
  -- our own keys only: writing to the template's fields (icon, bagID...) would
  -- taint them and could block item use in combat
  local icon = b.shIcon or b.icon or b.Icon or (name and _G[name .. "IconTexture"])
  b.shIcon = icon
  b.shCount = b.Count or (name and _G[name .. "Count"])
  b.shCd = b.Cooldown or (name and _G[name .. "Cooldown"])
  for _, key in ipairs(EXTRAS) do
    local r = b[key]
    if r and r.SetAlpha then r:SetAlpha(0) end
  end
  -- the Gamepad UI's gold pressed frame (ItemSlotFrame_Pressed) too
  local pushed = b.GetPushedTexture and b:GetPushedTexture()
  if pushed then pushed:SetAlpha(0) end
  local normal = b.GetNormalTexture and b:GetNormalTexture()
  if normal then normal:SetAlpha(0) end

  b.bg = b:CreateTexture(nil, "BACKGROUND", nil, -7)
  b.bg:SetAllPoints()
  local r, g, bl = Theme:Color("void")
  b.bg:SetColorTexture(r, g, bl, 0.78)

  if icon then
    icon:ClearAllPoints()
    icon:SetPoint("TOPLEFT", 1, -1)
    icon:SetPoint("BOTTOMRIGHT", -1, 1)
    icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
  end
  local anchor = icon or b
  b.shade = edgeStrips(b, anchor, "ARTWORK", 2, 3, 0.34, 0)
  ns.Look:Frame(b, "icon", b, b) -- the skin's rim, if it has one

  -- marks live on an overlay above the cooldown swipe
  local over = CreateFrame("Frame", nil, b)
  over:SetAllPoints()
  over:SetFrameLevel(b:GetFrameLevel() + 3)
  b.over = over

  -- quality: 1px inner line
  b.qline = {}
  for i, spec in ipairs({ { "TOPLEFT", "TOPRIGHT", true }, { "BOTTOMLEFT", "BOTTOMRIGHT", true },
                          { "TOPLEFT", "BOTTOMLEFT", false }, { "TOPRIGHT", "BOTTOMRIGHT", false } }) do
    local t = over:CreateTexture(nil, "OVERLAY", nil, 1)
    t:SetPoint(spec[1], anchor, spec[1])
    t:SetPoint(spec[2], anchor, spec[2])
    if spec[3] then t:SetHeight(1) else t:SetWidth(1) end
    t:Hide()
    b.qline[i] = t
  end

  b.glow = edgeStrips(over, anchor, "OVERLAY", 2, 7, 0.55, 1)
  setShown(b.glow, false)

  b.tint = over:CreateTexture(nil, "OVERLAY", nil, 0)
  b.tint:SetPoint("TOPLEFT", anchor, "TOPLEFT")
  b.tint:SetPoint("BOTTOMRIGHT", anchor, "BOTTOMRIGHT")
  b.tint:Hide()

  b.chipBg = over:CreateTexture(nil, "OVERLAY", nil, 3)
  b.chipBg:SetPoint("TOPLEFT", anchor, "TOPLEFT", 1, -1)
  b.chip = Theme:CreateFontString(over, marks().chip, "OVERLAY")
  b.chip:SetPoint("TOPLEFT", b.chipBg, "TOPLEFT", 2, -1)
  b.chip:SetShadowOffset(0, 0)

  b.coin = over:CreateTexture(nil, "OVERLAY", nil, 3)
  b.coin:SetSize(6, 6)
  b.coin:SetPoint("BOTTOMLEFT", anchor, "BOTTOMLEFT", 2, 2)
  b.coin:SetColorTexture(Theme:Color("warning"))
  b.coin:Hide()

  -- one corner text for both count and item level (gear never stacks)
  b.corner = Theme:CreateFontString(over, marks().corner, "OVERLAY", "OUTLINE")
  b.corner:SetPoint("BOTTOMRIGHT", anchor, "BOTTOMRIGHT", -1, 1)
  -- gear verdict (board "Item comparison"): upgrade / sidegrade / not for you
  b.mark = over:CreateTexture(nil, "OVERLAY", nil, 4)
  b.mark:SetSize(marks().arrow, marks().arrow)
  b.mark:SetPoint("TOPRIGHT", anchor, "TOPRIGHT", -2, -2)
  b.mark:Hide()
  if b.shCount then b.shCount:SetAlpha(0) end

  local hl = b:CreateTexture(nil, "HIGHLIGHT")
  hl:SetAllPoints(anchor)
  hl:SetColorTexture(1, 1, 1, 0.09)
  if b.SetHighlightTexture then pcall(b.SetHighlightTexture, b, hl) end
end

-- Live tile for one bag slot. holder: frame whose GetID() is the bag id.
function ItemTile.CreateLive(holder, slot)
  counter = counter + 1
  local name = "ShardsBagItem" .. counter -- Blizzard's template code looks children up by name
  local b
  for _, ftype in ipairs({ "ItemButton", "Button" }) do
    local ok, frame = pcall(CreateFrame, ftype, name, holder, "ContainerFrameItemButtonTemplate")
    if ok and frame then b = frame break end
  end
  if not b then return nil end
  b:SetID(slot)
  b:HookScript("OnLeave", ItemTile.HideTooltip)
  b:HookScript("OnHide", ItemTile.HideTooltip)
  b.live = true
  decorate(b)
  b:HookScript("OnEnter", function(self)
    if self.shItem then
      Inventory.MarkSeen(self.shItem)
      self.shItem.isNew = false
      -- our tooltip instead of Blizzard's (its OnEnter still handles the vendor cursor)
      if ItemTile.ShowTooltip(self, self.shItem) then
        -- drop Blizzard's tooltip and its owner, so its refresh can't bring it back
        GameTooltip:SetOwner(UIParent, "ANCHOR_NONE")
        GameTooltip:Hide()
      end
      setShown(self.glow, false)
    end
  end)
  -- bank tiles too: the hook above shows our tooltip (from the inventory slot),
  -- no script of Blizzard's template is replaced
  return b
end

-- Where Blizzard's tooltip goes for a tile (with a gamepad: Shards_Gamepad/Core/Adapt.lua)
function ItemTile.TipOwner(b, anchor) GameTooltip:SetOwner(b, anchor or "ANCHOR_RIGHT") end

-- Read-only tile (offline bank, other characters).
function ItemTile.CreateOffline(parent)
  local b = CreateFrame("Button", nil, parent)
  b.shIcon = b:CreateTexture(nil, "ARTWORK")
  decorate(b)
  b:SetScript("OnEnter", function(self)
    if not self.shItem or not self.shItem.link then return end
    if ItemTile.ShowTooltip(self, self.shItem) then return end
    ItemTile.TipOwner(self)
    pcall(GameTooltip.SetHyperlink, GameTooltip, self.shItem.link)
    GameTooltip:Show()
  end)
  b:SetScript("OnLeave", function(self) GameTooltip_Hide(); ItemTile.HideTooltip(self) end)
  b:SetScript("OnClick", function(self)
    if self.shItem and self.shItem.link and IsModifiedClick("CHATLINK") then
      ChatFrameUtil.InsertLink(self.shItem.link)
    end
  end)
  return b
end

local MARK_ICONS = { up = "arrow", side = "equal", no = "close" }
local QUALITY_FALLBACK = { [2] = { 0.12, 1, 0 }, [3] = { 0, 0.44, 0.87 }, [4] = { 0.64, 0.21, 0.93 }, [5] = { 1, 0.5, 0 } }

local function qualityColor(q)
  if not q or q < 2 then return nil end
  local c = ITEM_QUALITY_COLORS and ITEM_QUALITY_COLORS[q]
  if c then return c.r, c.g, c.b end
  local f = QUALITY_FALLBACK[q]
  if f then return f[1], f[2], f[3] end
end

-- does the tile look different from what it was given last? (remembers the new look)
local function changed(b, ...)
  local look = b.shLook
  if not look then
    look = {}
    b.shLook = look
  end
  local differs = false
  for i = 1, select("#", ...) do
    local v = select(i, ...)
    if look[i] ~= v then look[i], differs = v, true end
  end
  return differs
end

-- picked up or being moved: grey and dark
function ItemTile.SetLocked(b, locked)
  if b.shLocked == locked then return end
  b.shLocked = locked
  if b.live then SetItemButtonDesaturated(b, locked) end
  if locked then b.tint:SetColorTexture(0, 0, 0, 0.55) end
  b.tint:SetShown(locked)
end

-- Show an item record on a tile. opts = { size, showItemLevel, markNew,
-- isNew, dim, noChip, noCoin }. Only what differs from before is drawn.
function ItemTile.Set(b, item, opts)
  b.shItem = item
  b:SetAlpha(opts.dim and 0.25 or 1)
  b:Show()
  ItemTile.SetLocked(b, item.locked == true)
  if b.live and b.shCd and item.bag then
    pcall(CooldownFrame_Set, b.shCd, C_Container.GetContainerItemCooldown(item.bag, item.slot))
  end

  -- corner: stack count, or item level on gear
  local corner = ""
  if (item.count or 1) > 1 then
    corner = tostring(item.count)
  elseif opts.showItemLevel and Inventory.IsGear(item) and (item.ilvl or 0) > 1 then
    corner = tostring(item.ilvl)
  end
  -- chip: BoE or quest
  local chip = not opts.noChip and ((item.quest or item.classID == 12) and "!" or Inventory.IsBoE(item) and "BoE") or nil
  -- junk: coin dot
  local junk = not opts.noCoin and Inventory.IsJunk(item) or false
  -- gear: a corner mark for upgrade / sidegrade / not for you (downgrades
  -- stay unmarked, so bags stay calm); your own bags only
  local verdict = b.live and item.link and Inventory.IsGear(item) and ns.Gear and ns.Gear:Evaluate(item.link)
  verdict = verdict and verdict.verdict ~= "down" and verdict.verdict or nil
  local new = opts.markNew and opts.isNew or false
  if not changed(b, opts.size, item.icon, item.quality, corner, chip, junk, verdict, new) then return end

  b:SetSize(opts.size, opts.size)
  if b.live then SetItemButtonTexture(b, item.icon) else b.shIcon:SetTexture(item.icon) end

  -- quality line
  local r, g, bl = qualityColor(item.quality)
  for _, t in ipairs(b.qline) do
    if r then t:SetColorTexture(r, g, bl, 0.85) end
    t:SetShown(r ~= nil)
  end

  b.corner:SetText(corner)

  if chip == "!" then
    b.chip:SetTextColor(0.09, 0.09, 0.1)
    b.chipBg:SetColorTexture(Theme:Color("warning"))
  elseif chip then
    b.chip:SetTextColor(Theme:Color("text"))
    b.chipBg:SetColorTexture(0.07, 0.07, 0.07, 0.85)
  end
  if chip then
    b.chip:SetText(chip)
    b.chipBg:SetSize((Plain(b.chip:GetStringWidth()) or 10) + 4, marks().chipH)
  end
  b.chip:SetShown(chip ~= nil)
  b.chipBg:SetShown(chip ~= nil)

  b.coin:SetShown(junk)

  if verdict then
    b.mark:SetTexture(ns.Kit.ICONS .. MARK_ICONS[verdict])
    b.mark:SetVertexColor(Theme:Color(ns.Gear.Color(verdict)))
  end
  b.mark:SetShown(verdict ~= nil)

  -- new: glow until hovered
  setShown(b.glow, new)
end

-- Empty slot / free-space tile look (no item).
function ItemTile.CreateFree(parent)
  local b = CreateFrame("Button", nil, parent)
  b.bg = b:CreateTexture(nil, "BACKGROUND")
  b.bg:SetAllPoints()
  local r, g, bl = Theme:Color("void")
  b.bg:SetColorTexture(r, g, bl, 0.45)
  b.edge = edgeStrips(b, b, "BORDER", 1, 1, 0.12, 1)
  b.text = Theme:CreateFontString(b, 12, "OVERLAY")
  b.text:SetPoint("CENTER")
  local hl = b:CreateTexture(nil, "HIGHLIGHT")
  hl:SetAllPoints()
  hl:SetColorTexture(1, 1, 1, 0.07)
  return b
end

--------------------------------------------------------------------------
-- Item tooltip in the Shards panel (same as auras and action buttons):
-- name in its quality colour, binding and type as the sub line, item level
-- as the chip, stat rows, the coloured text ("Equip:", "Use:"), sell price.
-- Hold Shift for Blizzard's tooltip with the gear comparison.
--------------------------------------------------------------------------

local BIND_LINES = {}
for _, key in ipairs({ "ITEM_SOULBOUND", "ITEM_BIND_ON_EQUIP", "ITEM_BIND_ON_PICKUP", "ITEM_BIND_ON_USE",
  "ITEM_BIND_QUEST", "ITEM_UNIQUE", "ITEM_ACCOUNTBOUND", "ITEM_BIND_TO_ACCOUNT" }) do
  if type(_G[key]) == "string" then BIND_LINES[_G[key]] = true end
end

local function isPlainWhite(r, g, b)
  return r > 0.95 and g > 0.95 and b > 0.95
end

function ItemTile.TooltipData(item)
  if not (C_TooltipInfo and ns.Tooltip and item) then return nil end
  local ok, data = pcall(function()
    if item.bag and item.slot and C_TooltipInfo.GetBagItem then
      return C_TooltipInfo.GetBagItem(item.bag, item.slot)
    elseif item.invSlot and C_TooltipInfo.GetInventoryItem then
      return C_TooltipInfo.GetInventoryItem("player", item.invSlot)
    elseif item.link and C_TooltipInfo.GetHyperlink then
      return C_TooltipInfo.GetHyperlink(item.link)
    end
  end)
  if not ok or type(data) ~= "table" or type(data.lines) ~= "table" or not data.lines[1] then return nil end

  local d = { kind = "item", icon = item.icon, name = data.lines[1].leftText, stats = {}, lines = {},
    lineColors = {}, detail = "always" }
  local qr, qg, qb = qualityColor(item.quality)
  if qr then d.nameColor = { qr, qg, qb } end

  local meta = {}
  for i = 2, #data.lines do
    local line = data.lines[i]
    local left, right = line.leftText, line.rightText
    local plain = Plain(left)
    local sellLine = line.price ~= nil or (Enum and Enum.TooltipDataLineType and line.type == Enum.TooltipDataLineType.SellPrice)
    if not sellLine and type(left) == "string" and (not plain or not plain:find("^%s*$")) then
      local hasRight = type(right) == "string" and (not Plain(right) or Plain(right) ~= "")
      if plain and BIND_LINES[plain] then
        table.insert(meta, plain)
      elseif hasRight or (plain and #plain <= 32 and not plain:find("%.%s*$") and #d.lines == 0) then
        local lc, rc = line.leftColor, line.rightColor
        local function rgb(c)
          if not c or IsSecret(c) or not c.GetRGB then return nil end
          local r, g, b = c:GetRGB()
          r, g, b = Plain(r), Plain(g), Plain(b)
          if r and not isPlainWhite(r, g, b) then return { r, g, b } end
        end
        table.insert(d.stats, { left, hasRight and right or nil, rgb(lc), hasRight and rgb(rc) or nil })
      elseif #d.lines < 12 then
        table.insert(d.lines, left)
        local c = line.leftColor
        if c and not IsSecret(c) and c.GetRGB then
          local r, g, b = c:GetRGB()
          r, g, b = Plain(r), Plain(g), Plain(b)
          if r and not isPlainWhite(r, g, b) then d.lineColors[#d.lines] = { r, g, b } end
        end
      end
    end
  end
  if #meta == 0 and item.typeName then
    table.insert(meta, item.subtypeName and item.subtypeName ~= item.typeName and (item.typeName .. " · " .. item.subtypeName) or item.typeName)
  end
  d.meta = table.concat(meta, " · ")
  if Inventory.IsGear(item) and (item.ilvl or 0) > 1 then
    d.chip = { text = "ilvl " .. item.ilvl }
  elseif (item.count or 1) > 1 then
    d.chip = { text = "x" .. item.count }
  end
  if (item.sellPrice or 0) > 0 and not item.noValue then
    local count = item.count or 1
    d.footer = "Sells for " .. Inventory.FormatMoney(item.sellPrice * count, true)
      .. (count > 1 and ("  (" .. Inventory.FormatMoney(item.sellPrice, true) .. " each)") or "")
  end
  -- the item id, small, at the end
  local id = item.link and type(item.link) == "string" and item.link:match("item:(%d+)")
  if id then
    d.footer = (d.footer and (d.footer .. "    ") or "") .. ns.Theme:Escape("textMuted") .. "ID " .. id .. "|r"
  end
  return d
end

-- a line of its own at the bottom of an item's card
function ItemTile.Prompt() end

function ItemTile.ShowTooltip(owner, item)
  if IsShiftKeyDown() then return false end -- Blizzard's, with comparison
  -- gear: Blizzard's tooltip (in the Shards look), so it compares with what
  -- you wear without Shift
  if ns.ItemTip and ns.ItemTip:Enabled() then return false end -- the Shards item card (Item Tooltips module)
  local verdict = ns:IsModuleActive("ItemTips") and ns.Database:ModuleSetting("ItemTips", "verdict", true)
  if Inventory.IsGear(item) and verdict then return false end
  local d = ItemTile.TooltipData(item)
  if not d then return false end
  local _, y = owner:GetCenter()
  local below = y and y > UIParent:GetHeight() * 0.6
  local prompt = ItemTile.Prompt(owner)
  if prompt then d.footer = prompt end
  ns:SafeCall("ItemTile:Tooltip", ns.Tooltip.Show, ns.Tooltip, owner, d, below and "below" or "above")
  return true
end

function ItemTile.HideTooltip(owner)
  if ns.Tooltip then ns.Tooltip:Hide(owner) end
end
