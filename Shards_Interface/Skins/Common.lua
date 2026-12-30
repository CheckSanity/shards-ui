local ns = Shards -- the core's namespace (this file is part of a load-on-demand pack)

-- Skins every Blizzard window shares:
--   fonts   Blizzard's common font objects in Inter (same sizes), so
--           windows we haven't touched yet read like ours
--   menus   dropdown lists (the new Menu system and the old DropDownList)
--           in the look of Kit:Menu: panel, Inter, our check mark

local Theme, Kit, Skin = ns.Theme, ns.Kit, ns.Skin
local Skins = ns:GetModule("Skins") -- Blizzard Windows (Skins.lua): registers these when enabled
local ICONS = Kit.ICONS

--------------------------------------------------------------------------
-- Fonts
--------------------------------------------------------------------------

local FONTS = {
  "GameFontNormal", "GameFontHighlight", "GameFontDisable", "GameFontNormalSmall", "GameFontHighlightSmall",
  "GameFontDisableSmall", "GameFontNormalMed1", "GameFontNormalMed2", "GameFontNormalMed3", "GameFontHighlightMedium",
  "GameFontNormalLarge", "GameFontHighlightLarge", "GameFontDisableLarge", "GameFontNormalHuge", "GameFontHighlightHuge",
  "GameFontNormalLeft", "GameFontHighlightLeft", "GameFontHighlightSmallLeft", "GameFontNormalSmallLeft",
  "GameFontWhite", "GameFontWhiteSmall", "GameFontBlack", "GameFontBlackSmall", "GameFontRed", "GameFontGreen",
  "GameFontNormalOutline", "GameFontHighlightOutline", "GameFontNormalLargeOutline",
  "SystemFont_Tiny", "SystemFont_Small", "SystemFont_Med1", "SystemFont_Med2", "SystemFont_Med3", "SystemFont_Large",
  "SystemFont_Huge1", "SystemFont_Shadow_Small", "SystemFont_Shadow_Med1", "SystemFont_Shadow_Med2",
  "SystemFont_Shadow_Med3", "SystemFont_Shadow_Large", "SystemFont_Shadow_Huge1", "SystemFont_Outline_Small",
  "SystemFont_Outline", "SystemFont_InverseShadow_Small",
  "Game10Font_o1", "Game11Font", "Game12Font", "Game13Font", "Game13FontShadow", "Game15Font", "Game16Font",
  "Game18Font", "Game20Font", "Game24Font", "Game11Font_o1", "Game12Font_o1", "Game13Font_o1", "Game15Font_o1",
  "Number12Font", "Number13Font", "Number14FontWhite", "Number15Font", "Number18Font",
  "WorldMapTextFont", "SubZoneTextFont", "ZoneTextFont", "PVPInfoTextFont",
  "FriendsFont_Normal", "FriendsFont_Small", "FriendsFont_Large", "FriendsFont_UserText",
  -- the friends window: each has a size of its own (the game's text size), and with it its own typeface
  "UserScaledFontHeader", "UserScaledFontBody", "UserScaledFontSystem15Shadow", "UserScaledFontGameNormal",
  "UserScaledFontGameHighlight", "UserScaledFontGameDisable", "UserScaledFontGameNormalSmall",
  "UserScaledFontGameHighlightSmall", "UserScaledFontGameDisableSmall",
  "Tooltip_Med", "Tooltip_Small", "MailFont_Large", "InvoiceTextFontNormal", "InvoiceTextFontSmall",
}

-- titles and big text SemiBold, the rest Medium
local function weightFor(name)
  if name:find("Large") or name:find("Huge") or name:find("Normal") or name:find("Zone") or name:find("Number")
    or name:find("Med3") or name:find("Header") or name:find("15Shadow") or name:find("Font2[04]") then
    return "semibold"
  end
  return "medium"
end

Skins:AddSkin("fonts", "Inter in Blizzard windows", function()
  for _, name in ipairs(FONTS) do
    local obj = _G[name]
    if obj and obj.GetFont and obj.SetFont then
      local _, size, flags = obj:GetFont()
      if size and size > 0 then
        obj:SetFont(Theme:Font(weightFor(name)), size, flags or "")
      end
    end
  end
end)

--------------------------------------------------------------------------
-- Menus
--------------------------------------------------------------------------

-- a texture that was a Blizzard tick: our check mark, bright
local function asCheck(tex)
  tex:SetTexture(ICONS .. "check")
  tex:SetTexCoord(0, 1, 0, 1)
  tex:SetVertexColor(Theme:Color("mark"))
  tex:SetDesaturated(false)
end

-- Blizzard's menu frames and their rows are pooled, and while a menu is open
-- their keys go to a table of Blizzard's (Compositor.lua). So nothing is
-- created on them and nothing written to them: we only restyle the regions they
-- have, through the widget functions (the pool resets those by itself).
-- Creating a font string gives us the plain functions: on a menu's own text
-- SetFont is refused and SetTextColor is a Lua function of Blizzard's.
local plainText

-- a key of a menu frame, read without Blizzard's __index copying it for us
local function peek(frame, key)
  local v = rawget(frame, key)
  if v == nil then v = frame[key] end
  return v
end

local EDGE = 4 -- the hovered row reaches this close to the panel's edge, like Kit:Menu

local function skinRowTexture(region, el, isButton, hasText)
  local atlas = region:GetAtlas()
  local a = type(atlas) == "string" and atlas:lower() or ""
  if a:find("icon%-checkmark") or a:find("icon%-radialtick") then
    asCheck(region)
    region:SetSize(12, 12)
  elseif a:find("ticksquare") or a:find("tickradial") then
    region:SetAlpha(0) -- no box: a mark on what is on, nothing on the rest
  elseif isButton and region == peek(el, "highlight") then
    if region:GetBlendMode() == "ADD" then
      region:SetBlendMode("BLEND")
      region:SetColorTexture(Theme:Color("raisedHover"))
      region:SetVertexColor(1, 1, 1)
      region:ClearAllPoints()
      region:SetPoint("TOPLEFT", -EDGE, 0)
      region:SetPoint("BOTTOMRIGHT", EDGE, 0)
    end
  elseif isButton and region == peek(el, "arrow") then
    region:SetTexture(ICONS .. "chevron")
    region:SetSize(10, 10)
    region:SetRotation(math.pi / 2) -- points right
    region:SetVertexColor(Theme:Color("textSecondary"))
  elseif not isButton and not hasText and a == "" and math.abs(region:GetHeight() - 13) < 0.5 then
    region:SetColorTexture(Theme:Color("divider"))
    region:SetHeight(1)
  end
end

-- a title in Blizzard's gold: ours, small and quiet. Other colours mean something
local function skinTitle(text)
  local r, g, b = text:GetTextColor()
  local gold = NORMAL_FONT_COLOR
  if math.abs(r - gold.r) + math.abs(g - gold.g) + math.abs(b - gold.b) > 0.03 then return end
  plainText = plainText or Theme:CreateFontString(UIParent, 11)
  plainText.SetFont(text, Theme:Font("semibold"), 11, "")
  plainText.SetTextColor(text, Theme:Color("textMuted"))
end

local function skinElement(el)
  local isButton = el:IsObjectType("Button")
  local regions, hasText = { el:GetRegions() }, false
  for _, region in ipairs(regions) do
    if region:IsObjectType("FontString") then
      hasText = true
      if not isButton then skinTitle(region) end
    end
  end
  for _, region in ipairs(regions) do
    if region:IsObjectType("Texture") then skinRowTexture(region, el, isButton, hasText) end
  end
  for _, child in ipairs({ el:GetChildren() }) do
    if child.MinLevel then Skin:EditBox(child.MinLevel) end
    if child.MaxLevel then Skin:EditBox(child.MaxLevel) end
  end
end

-- the rows: children of the menu, or deeper, in its scroll box
local function skinRows(frame, depth)
  for _, child in ipairs({ frame:GetChildren() }) do
    if peek(child, "GetElementDescription") then
      skinElement(child)
    elseif depth > 0 then
      skinRows(child, depth - 1)
    end
  end
end

-- Blizzard's menu background kept (anything we put behind a menu can end up
-- over its rows), recoloured to our surface where it's a nine-slice
local function recolor(nine)
  if nine and nine.SetCenterColor then
    nine:SetAlpha(1)
    local r, g, b = Theme:Color("surface")
    pcall(nine.SetCenterColor, nine, r, g, b, 0.97)
    if nine.SetBorderColor then pcall(nine.SetBorderColor, nine, 0, 0, 0, 0.6) end
  end
end

-- the same, where it's a picture: our flat surface on that texture, cut to the
-- rows (cut: what Blizzard leaves empty under the last one)
local function skinBackground(frame)
  for _, region in ipairs({ frame:GetRegions() }) do
    local atlas = region:IsObjectType("Texture") and region:GetAtlas()
    if atlas == "common-dropdown-bg" or atlas == "common-dropdown-c-bg" then
      local cut = atlas == "common-dropdown-bg" and 7 or 0
      region:SetColorTexture(Theme:Color("surface"))
      region:SetAlpha(1)
      region:ClearAllPoints()
      region:SetPoint("TOPLEFT", -EDGE, 0)
      region:SetPoint("BOTTOMRIGHT", EDGE, cut)
      return region
    end
  end
end

local function skinMenu(frame)
  recolor(peek(frame, "NineSlice"))
  local bar = rawget(frame, "ScrollBar")
  if bar then Skin:ScrollBar(bar) end
  skinRows(frame, 3)
  return skinBackground(frame)
end

-- Picking a check row makes Blizzard build every row again, so the open menus
-- are gone over each frame (cheap: only while one is open, a few dozen rows).
-- The shadow is a frame of ours around the menu, never a child of it.
local open = {}    -- [menu frame] = its shadow, or false
local shadows = {} -- free ones
local watcher

local function shadowFor(background)
  local s = table.remove(shadows)
  if not s then
    s = CreateFrame("Frame", nil, UIParent)
    Theme:CreateShadow(s, 3)
  end
  s:SetAllPoints(background)
  return s
end

local function dropShadow(s)
  if not s then return end
  s:Hide()
  s:ClearAllPoints()
  shadows[#shadows + 1] = s
end

local function goOver()
  for frame, shadow in pairs(open) do
    if frame:IsShown() then
      local ok, background = ns:SafeCall("Skin:menu", skinMenu, frame)
      if not ok then -- logged once, not every frame
        dropShadow(shadow)
        open[frame] = nil
      elseif background and not shadow then
        shadow = shadowFor(background)
        shadow:SetFrameStrata(frame:GetFrameStrata())
        shadow:SetFrameLevel(math.max(1, frame:GetFrameLevel() - 1))
        shadow:Show()
        open[frame] = shadow
      end
    else
      dropShadow(shadow)
      open[frame] = nil
    end
  end
  if not next(open) then watcher:Hide() end
end

local function watchMenu(frame)
  if not watcher then
    watcher = CreateFrame("Frame")
    watcher:SetScript("OnUpdate", goOver)
  end
  -- a pooled frame opened again: its background is a new texture
  dropShadow(open[frame])
  open[frame] = false
  watcher:Show()
end

local function hookNewMenus()
  if not (Menu and Menu.GetManager) then return end
  local manager = Menu.GetManager()
  local function setup(m, _, description)
    local frame = m:GetOpenMenu()
    if frame then
      watchMenu(frame)
      goOver() -- at once: the menu never shows in Blizzard's look
      -- its submenus, as they open
      if description and description.AddMenuAcquiredCallback then
        description:AddMenuAcquiredCallback(function(f) watchMenu(f) end)
      end
    end
  end
  hooksecurefunc(manager, "OpenMenu", setup)
  hooksecurefunc(manager, "OpenContextMenu", setup)
end

-- the old dropdown lists (DropDownList1..n)
local function hookOldMenus()
  local levels = UIDROPDOWNMENU_MAXLEVELS or 3
  for i = 1, levels do
    local list = _G["DropDownList" .. i]
    if list then
      -- the same rule: Blizzard's backdrop kept, recoloured (nothing behind it)
      for _, suffix in ipairs({ "Backdrop", "MenuBackdrop" }) do
        local bd = _G["DropDownList" .. i .. suffix]
        if bd then recolor(bd.NineSlice or bd) end
      end
    end
  end
  if UIDropDownMenu_AddButton then
    hooksecurefunc("UIDropDownMenu_AddButton", function(info, level)
      level = level or 1
      local list = _G["DropDownList" .. level]
      if not list then return end
      local b = _G["DropDownList" .. level .. "Button" .. (list.numButtons or 0)]
      if not b then return end
      local check = _G[b:GetName() .. "Check"]
      local uncheck = _G[b:GetName() .. "UnCheck"]
      if uncheck then uncheck:SetAlpha(0) end
      if check then asCheck(check); check:SetSize(12, 12) end
      local text = b.NormalText or _G[b:GetName() .. "NormalText"]
      if text then
        local _, size = text:GetFont()
        text:SetFont(Theme:Font(info and info.isTitle and "semibold" or "medium"), size or 12, "")
      end
      local hl = _G[b:GetName() .. "Highlight"]
      if hl then hl:SetColorTexture(1, 1, 1, 0.08) end
    end)
  end
end

Skins:AddSkin("menus", "Dropdown lists", function()
  hookNewMenus()
  hookOldMenus()
end)
