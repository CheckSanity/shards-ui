local ns = Shards -- the core's namespace (this file is part of a load-on-demand pack)

-- LinkWindow: a clicked link (item, quest, spell...) opens a small Shards
-- window by the cursor instead of Blizzard's ItemRefTooltip: icon, name in
-- its quality colour, type, stats and text, the sell price, and actions:
-- Link (into the chat input), Try on (gear), close. Drag it by its header;
-- Escape closes it. The content comes from the same data as the Shards
-- item tooltip (ns.ItemTile.TooltipData).
--
--   ns.LinkWindow:Open(link)   -- false if the game has no data for it

local Theme = ns.Theme
local IsSecret = ns.Compat.IsSecret

local LinkWindow = {}
ns.LinkWindow = LinkWindow

local W, PAD, ICON = 300, 12, 36

function LinkWindow:Create()
  local f = CreateFrame("Frame", "ShardsLinkFrame", UIParent, "BackdropTemplate")
  f:SetWidth(W)
  f:SetFrameStrata("DIALOG")
  f:SetClampedToScreen(true)
  f:EnableMouse(true)
  f:SetMovable(true)
  f:RegisterForDrag("LeftButton")
  f:SetScript("OnDragStart", f.StartMoving)
  f:SetScript("OnDragStop", f.StopMovingOrSizing)
  Theme:ApplyBackdrop(f, "panel")
  Theme:CreateShadow(f, 3)
  table.insert(UISpecialFrames, f:GetName()) -- Escape closes it
  f:Hide()

  f.icon = f:CreateTexture(nil, "ARTWORK")
  f.icon:SetSize(ICON, ICON)
  f.icon:SetPoint("TOPLEFT", PAD, -PAD)
  f.icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
  f.qline = f:CreateTexture(nil, "OVERLAY")
  f.qline:SetHeight(2)
  f.qline:SetPoint("BOTTOMLEFT", f.icon, "BOTTOMLEFT")
  f.qline:SetPoint("BOTTOMRIGHT", f.icon, "BOTTOMRIGHT")
  f.qline:SetColorTexture(1, 1, 1, 1)

  f.close = CreateFrame("Button", nil, f)
  f.close:SetSize(20, 20)
  f.close:SetPoint("TOPRIGHT", -6, -6)
  f.close.text = Theme:CreateFontString(f.close, 15)
  f.close.text:SetPoint("CENTER")
  f.close.text:SetText("×")
  f.close.text:SetTextColor(Theme:Color("textSecondary"))
  f.close:SetScript("OnEnter", function() f.close.text:SetTextColor(Theme:Color("text")) end)
  f.close:SetScript("OnLeave", function() f.close.text:SetTextColor(Theme:Color("textSecondary")) end)
  f.close:SetScript("OnClick", function() f:Hide() end)

  f.name = Theme:CreateFontString(f, 14)
  f.name:SetPoint("TOPLEFT", f.icon, "TOPRIGHT", 10, 0)
  f.name:SetPoint("RIGHT", f.close, "LEFT", -4, 0)
  f.name:SetJustifyH("LEFT")
  f.name:SetMaxLines(2)
  f.meta = Theme:CreateFontString(f, 11)
  f.meta:SetJustifyH("LEFT")
  f.meta:SetTextColor(Theme:Color("textSecondary"))
  f.chip = Theme:CreateFontString(f, 10)
  f.chip:SetTextColor(Theme:Color("textSecondary"))

  f.rule = f:CreateTexture(nil, "ARTWORK")
  f.rule:SetHeight(1)
  f.rule:SetColorTexture(1, 1, 1, 0.06)

  f.lefts, f.rights, f.texts = {}, {}, {}
  f.footer = Theme:CreateFontString(f, 11)
  f.footer:SetJustifyH("LEFT")
  f.footer:SetTextColor(Theme:Color("textSecondary"))

  -- actions
  f.actions = {}
  local function action(label, onClick)
    local b = CreateFrame("Button", nil, f)
    b:SetHeight(24)
    b.bg = b:CreateTexture(nil, "BACKGROUND")
    b.bg:SetAllPoints()
    b.bg:SetColorTexture(Theme:Color("raised"))
    b.text = Theme:CreateFontString(b, 11)
    b.text:SetPoint("CENTER")
    b.text:SetText(label)
    b:SetWidth(b.text:GetStringWidth() + 24)
    b:SetScript("OnEnter", function() b.bg:SetColorTexture(Theme:Color("raisedHover")) end)
    b:SetScript("OnLeave", function() b.bg:SetColorTexture(Theme:Color("raised")) end)
    b:SetScript("OnClick", onClick)
    table.insert(f.actions, b)
    return b
  end
  f.linkBtn = action("Link", function()
    local link = self.link
    if not link then return end
    if ChatFrameUtil.GetActiveWindow() then ChatFrameUtil.InsertLink(link) else ChatFrameUtil.OpenChat(link) end
  end)
  f.tryBtn = action("Try on", function()
    if self.link and DressUpItemLink then DressUpItemLink(self.link) end
  end)
  self.frame = f
end

local function pooled(f, list, i, size, justify)
  local fs = list[i]
  if not fs then
    fs = Theme:CreateFontString(f, size)
    fs:SetJustifyH(justify or "LEFT")
    list[i] = fs
  end
  fs:ClearAllPoints()
  fs:SetWidth(0)
  fs:Show()
  return fs
end

local function setColor(fs, c, fallback)
  if c then fs:SetTextColor(c[1], c[2], c[3]) else fs:SetTextColor(Theme:Color(fallback)) end
end

-- the icon for links the item data doesn't cover
local function iconFor(link)
  local kind = link:match("|H(%a+):") or link:match("^(%a+):")
  local id = tonumber(link:match((kind or "") .. ":(%d+)") or "")
  if kind == "item" then
    local instant = C_Item.GetItemInfoInstant
    if instant then local ok, _, _, _, _, icon = pcall(instant, link); if ok then return icon end end
  elseif (kind == "spell" or kind == "enchant" or kind == "talent") and id then
    return C_Spell.GetSpellTexture(id)
  elseif kind == "currency" and id and C_CurrencyInfo and C_CurrencyInfo.GetCurrencyInfo then
    local info = C_CurrencyInfo.GetCurrencyInfo(id)
    return info and info.iconFileID
  elseif kind == "quest" then
    return 132049 -- a quest scroll
  end
end

function LinkWindow:Open(link)
  if type(link) ~= "string" or IsSecret(link) or not (ns.ItemTile and ns.ItemTile.TooltipData) then return false end
  local item = { link = link }
  local kind = link:match("|H(%a+):") or link:match("^(%a+):")
  if kind == "item" then
    local getInfo = C_Item.GetItemInfo
    local _, _, quality, ilvl, _, typeName, subtypeName, _, equipLoc, icon, sellPrice, classID = getInfo(link)
    item.quality, item.ilvl, item.typeName, item.subtypeName = quality, ilvl, typeName, subtypeName
    item.equipLoc, item.icon, item.sellPrice, item.classID = equipLoc, icon, sellPrice, classID
  end
  local ok, d = pcall(ns.ItemTile.TooltipData, item)
  if not ok or not d then return false end
  if not self.frame then self:Create() end
  local f = self.frame
  self.link = link

  f.icon:SetTexture(d.icon or item.icon or iconFor(link) or 134400)
  if d.nameColor then
    f.qline:SetVertexColor(d.nameColor[1], d.nameColor[2], d.nameColor[3])
    f.qline:Show()
  else
    f.qline:Hide()
  end
  f.name:SetText(d.name or "")
  setColor(f.name, d.nameColor, "text")

  f.meta:ClearAllPoints()
  f.meta:SetPoint("TOPLEFT", f.name, "BOTTOMLEFT", 0, -3)
  f.meta:SetPoint("RIGHT", f, "RIGHT", -PAD - 50, 0)
  f.meta:SetText(d.meta or "")
  f.chip:ClearAllPoints()
  f.chip:SetPoint("TOPRIGHT", f, "TOPRIGHT", -PAD, -(PAD + ICON - 12))
  f.chip:SetText(d.chip and d.chip.text or "")

  local nameH = (f.name:GetStringHeight() or 16) + 3 + (f.meta:GetStringHeight() or 12)
  local y = PAD + math.max(ICON, nameH) + 10
  f.rule:ClearAllPoints()
  f.rule:SetPoint("TOPLEFT", PAD, -y)
  f.rule:SetPoint("TOPRIGHT", -PAD, -y)
  y = y + 9

  -- stats: left and right columns
  local n = 0
  for i, s in ipairs(d.stats or {}) do
    n = i
    local l = pooled(f, f.lefts, i, 12)
    l:SetPoint("TOPLEFT", PAD, -y)
    l:SetText(s[1])
    setColor(l, s[3], "text")
    local r = pooled(f, f.rights, i, 12, "RIGHT")
    r:SetPoint("TOPRIGHT", -PAD, -y)
    r:SetText(s[2] or "")
    setColor(r, s[4], "textSecondary")
    y = y + 17
  end
  for i = n + 1, #f.lefts do f.lefts[i]:Hide(); f.rights[i]:Hide() end

  -- text lines (descriptions, set bonuses, "Use: ..."), wrapped
  n = 0
  for i, text in ipairs(d.lines or {}) do
    n = i
    local t = pooled(f, f.texts, i, 11)
    t:SetPoint("TOPLEFT", PAD, -(y + 3))
    t:SetWidth(W - PAD * 2)
    t:SetText(text)
    setColor(t, d.lineColors and d.lineColors[i], "textSecondary")
    y = y + 3 + (t:GetStringHeight() or 13)
  end
  for i = n + 1, #f.texts do f.texts[i]:Hide() end

  if d.footer then
    f.footer:ClearAllPoints()
    f.footer:SetPoint("TOPLEFT", PAD, -(y + 8))
    f.footer:SetText(d.footer)
    f.footer:Show()
    y = y + 8 + (f.footer:GetStringHeight() or 13)
  else
    f.footer:Hide()
  end

  -- actions: Link always, Try on for gear
  y = y + 12
  local canTry = kind == "item" and item.equipLoc and item.equipLoc ~= "" and DressUpItemLink ~= nil
  f.tryBtn:SetShown(canTry and true or false)
  local x = PAD
  for _, b in ipairs(f.actions) do
    if b:IsShown() then
      b:ClearAllPoints()
      b:SetPoint("TOPLEFT", x, -y)
      x = x + b:GetWidth() + 6
    end
  end
  y = y + 24 + PAD
  f:SetHeight(y)

  -- by the cursor, kept on screen
  local scale = UIParent:GetEffectiveScale()
  local cx, cy = GetCursorPosition()
  f:ClearAllPoints()
  f:SetPoint("BOTTOMLEFT", UIParent, "BOTTOMLEFT", cx / scale + 16, cy / scale + 8)
  f:Show()
  return true
end

function LinkWindow:Close()
  if self.frame then self.frame:Hide() end
end

ns:RegisterCallback("SCALE_CHANGED", LinkWindow, "Close") -- placed by the cursor, sized by its words
