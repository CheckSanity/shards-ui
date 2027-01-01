local ns = Shards -- the core's namespace (this file is part of a load-on-demand pack)

-- Books, letters, plaques and journals (ItemTextFrame, in Blizzard_UIPanels_Game)
-- in the Shards look: the parchment / stone / bronze material art off, our panel
-- and title row, the page in the reading font with headings in ours, page
-- arrows and the page number in the title row, a thin scroll bar.
--
-- Blizzard picks fonts and colours per material on ITEM_TEXT_BEGIN and
-- re-anchors the page per material on ITEM_TEXT_READY: our fonts go back on
-- after its OnEvent (HookScript runs after), anchors are pinned. Looks only:
-- no item-text calls, the page buttons keep Blizzard's own handlers.
-- With a gamepad: Shards_Gamepad/Modules/ItemTextPad.lua.

local Theme, Kit, Skin = ns.Theme, ns.Kit, ns.Skin
local Skins = ns:GetModule("Skins") -- Blizzard Windows (Skins.lua): registers these when enabled
local hide = Skin.Hide

local B = {} -- the steps the gamepad's side does differently
ns.ItemTextSkin = B

-- the page in the window: text level with the title, the full width up to the scroll bar
-- (Blizzard's widest page, 301, fits its 338 window)
local LEFT, RIGHT = Skin.PAD, 22

-- the page's text types: weight, size, colour token
local TAGS = {
  P = { "reading", 14, "text" },
  H1 = { "semibold", 18, "text" },
  H2 = { "semibold", 16, "text" },
  H3 = { "semibold", 14, "textSecondary" },
}

local function paintPage(page)
  for tag, spec in pairs(TAGS) do
    local path = Theme:Font(spec[1])
    -- reading font "Blizzard": theirs stays (only the colour changes)
    if path then pcall(page.SetFont, page, tag, path, Theme:TextSize(spec[2]), "") end
    pcall(page.SetTextColor, page, tag, Theme:Color(spec[3]))
    pcall(page.SetShadowColor, page, tag, 0, 0, 0, 0.6)
    pcall(page.SetShadowOffset, page, tag, 1, -1)
    if page.SetSpacing then pcall(page.SetSpacing, page, tag, tag == "P" and 3 or 2) end
  end
end

-- a page arrow: the kit's square button with a chevron (it points down;
-- turned to point left or right), Blizzard's art and "PREV"/"NEXT" label off
local function arrow(b, rotation)
  if not b or b.skinArrow then return end
  b.skinArrow = true
  for _, region in ipairs({ b:GetRegions() }) do
    if region:IsObjectType("FontString") then region:SetAlpha(0) end
  end
  Kit:DressSquare(b, "chevron")
  if b.icon and b.icon.SetRotation then b.icon:SetRotation(rotation) end
end

-- the page buttons, and where the right one goes
function B:Pager(_, close)
  return _G.ItemTextPrevPageButton, _G.ItemTextNextPageButton, close and { "RIGHT", close, "LEFT", -6, 0 }
end

function B:Dressed() end -- the window is dressed
function B:PageShown() end -- a new text or page is up

-- Blizzard insets the text and sets its width per material, before it measures the page
local function fitPage(f, page)
  Skin:Pin(page, { "TOPLEFT", page:GetParent(), "TOPLEFT", 0, 0 })
  local function fit(p)
    if p.skinFitting then return end
    p.skinFitting = true
    p:SetWidth(f:GetWidth() - LEFT - RIGHT)
    p.skinFitting = nil
  end
  fit(page)
  hooksecurefunc(page, "SetWidth", fit)
end

Skins:AddSkin("itemText", "Books and letters", function()
  local f = _G.ItemTextFrame
  if not f then return false end -- not built yet: retried
  local th = Skin.TITLE_H

  Skin:Window(f)
  -- the material art: parchment page, the four corner pieces (stone, bronze,
  -- marble...), the book icon in the corner: Skin:Window strips the frame's
  -- own textures; named ones again in case they sit elsewhere
  for _, name in ipairs({ "ItemTextFramePageBg", "ItemTextMaterialTopLeft", "ItemTextMaterialTopRight",
    "ItemTextMaterialBotLeft", "ItemTextMaterialBotRight" }) do
    hide(_G[name])
  end

  -- the page: under the title row, a thin scroll bar on the right
  local scroll = _G.ItemTextScrollFrame
  if scroll then
    Skin:Strip(scroll)
    Skin:Pin(scroll, { "TOPLEFT", f, "TOPLEFT", LEFT, -(th + 12) },
      { "BOTTOMRIGHT", f, "BOTTOMRIGHT", -RIGHT, 12 })
    Skin:ScrollBar(scroll.ScrollBar or _G.ItemTextScrollFrameScrollBar)
  end
  local page = _G.ItemTextPageText
  if page then
    fitPage(f, page)
    Theme:Paint(page, function(p) ns:SafeCall("Skin:itemText", paintPage, p) end)
  end

  -- paging in the title row, left of the close button: < page 2 >
  local title = f.TitleContainer and f.TitleContainer.TitleText or _G.ItemTextFrameTitleText
  local close = f.CloseButton or _G.ItemTextFrameCloseButton
  local count = _G.ItemTextCurrentPage
  local prev, nxt, right = B:Pager(f, close)
  arrow(prev, -math.pi / 2)
  arrow(nxt, math.pi / 2)
  if count then
    Skin:Text(count, "muted", 12)
    count:SetWidth(0) -- Blizzard's is 192 wide: sized to its text instead
    count:SetJustifyH("CENTER")
  end
  if right and nxt then Skin:Pin(nxt, right) end
  if nxt and count then Skin:Pin(count, { "RIGHT", nxt, "LEFT", -6, 0 }) end
  if count and prev then Skin:Pin(prev, { "RIGHT", count, "LEFT", -6, 0 }) end
  if title then
    Skin:Pin(title, { "LEFT", f, "TOPLEFT", 14, -th / 2 }, { "RIGHT", f, "TOPRIGHT", -140, -th / 2 })
  end
  -- the page arrows above the title row
  for _, b in ipairs({ prev, nxt }) do
    if b then b:SetFrameLevel(f:GetFrameLevel() + 25) end
  end

  -- in the window row (docs/WINDOWS.md), whatever the panel manager does
  Skin:InRow(f, "npc")

  -- translating a book (the bar Blizzard fills before the text appears): flat
  local bar = _G.ItemTextStatusBar
  if bar then
    for _, region in ipairs({ bar:GetRegions() }) do
      if region:IsObjectType("Texture") and region ~= bar:GetStatusBarTexture() then region:SetAlpha(0) end
    end
    bar:SetStatusBarTexture(Theme.media.statusbar)
    bar:SetHeight(6)
    Theme:Paint(bar, function(b) b:SetStatusBarColor(Theme:Color("primary")) end)
    if not bar.skinBg then
      local bg = bar:CreateTexture(nil, "BACKGROUND")
      bg:SetAllPoints()
      Theme:Paint(bg, function(t) t:SetColorTexture(Theme:Color("raised")) end)
      bar.skinBg = bg
    end
  end

  -- every new text: Blizzard has just set its fonts and colours per material
  f:HookScript("OnEvent", function(_, event)
    if event == "ITEM_TEXT_BEGIN" or event == "ITEM_TEXT_READY" then
      if page then ns:SafeCall("Skin:itemText", paintPage, page) end
      for _, name in ipairs({ "ItemTextFramePageBg", "ItemTextMaterialTopLeft", "ItemTextMaterialTopRight",
        "ItemTextMaterialBotLeft", "ItemTextMaterialBotRight" }) do
        hide(_G[name])
      end
      B:PageShown()
    end
  end)
  B:Dressed(f)
end)
