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
  "Tooltip_Med", "Tooltip_Small", "MailFont_Large", "InvoiceTextFontNormal", "InvoiceTextFontSmall",
}

-- titles and big text SemiBold, the rest Medium
local function weightFor(name)
  if name:find("Large") or name:find("Huge") or name:find("Normal") or name:find("Zone") or name:find("Number")
    or name:find("Med3") or name:find("Font2[04]") then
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

-- a texture that was a Blizzard tick: our check mark in the primary colour
local function asCheck(tex)
  tex:SetTexture(ICONS .. "check")
  tex:SetTexCoord(0, 1, 0, 1)
  tex:SetVertexColor(Theme:Color("primary"))
  tex:SetDesaturated(false)
end

local function skinElement(el)
  if not el then return end
  for _, region in ipairs({ el:GetRegions() }) do
    if region:IsObjectType("Texture") then
      local atlas = region.GetAtlas and region:GetAtlas()
      if type(atlas) == "string" then
        local a = atlas:lower()
        if a:find("checkmark") then asCheck(region) end
      end
    end
  end
  for _, child in ipairs({ el:GetChildren() }) do
    if child.MinLevel then Skin:EditBox(child.MinLevel) end
    if child.MaxLevel then Skin:EditBox(child.MaxLevel) end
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

local function skinMenu(frame)
  if not frame then return end
  recolor(frame.NineSlice)
  if frame.ScrollBar then Skin:ScrollBar(frame.ScrollBar) end
  for _, child in ipairs({ frame:GetChildren() }) do skinElement(child) end
end

local function hookNewMenus()
  if not (Menu and Menu.GetManager) then return end
  local manager = Menu.GetManager()
  local function setup(m, _, description)
    local frame = m:GetOpenMenu()
    if frame then
      ns:SafeCall("Skin:menu", skinMenu, frame)
      if description and description.AddMenuAcquiredCallback then
        description:AddMenuAcquiredCallback(function(f) ns:SafeCall("Skin:menu", skinMenu, f) end)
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
