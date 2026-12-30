local ns = Shards -- the core's namespace (this file is part of a load-on-demand pack)

-- The talents window in the Shards look, nothing more: art off, our panel and
-- title row, flat tabs, the tree's picture dimmed under our panel colour, kit
-- buttons, Inter on the texts. The talent buttons keep their icon and the
-- coloured slot Blizzard paints by state (green: can learn, gold: maxed),
-- since that colour is the information.
--
-- Two shapes, whichever this client has:
--   classic  PlayerTalentFrame / TalentFrame (Blizzard_TalentUI): one tab per tree
--   modern   PlayerSpellsFrame.TalentsFrame (Blizzard_PlayerSpells): the window
--            the Spellbook module also builds on; its window dressing matches
--            the Spellbook's (same title row), so either can run first
--
-- Looks only: textures, fonts and our own frames; no Blizzard functions
-- replaced, nothing opened or moved from our code.
--
-- With a gamepad: TalentsPad.lua.

local Theme, Kit, Skin = ns.Theme, ns.Kit, ns.Skin
local Skins = ns:GetModule("Skins") -- Blizzard Windows (Skins.lua): registers these when enabled
local Plain = ns.Compat.Plain
local hide = Skin.Hide

local TREE_ALPHA = 0.35 -- the spec's picture behind the tree, under our panel
local SPELLS_TITLE_H = 24 -- PlayerSpellsFrame's title row (as the Spellbook module dresses it)
local TABS_H = 36 -- tabs hanging under a classic window

local T = {} -- (TalentsPad.lua, /shards talents)
ns.TalentsSkin = T

local function text(fs, role, size)
  if fs and fs.IsObjectType and fs:IsObjectType("FontString") then Skin:Text(fs, role, size) end
end

-- keep a texture faint whatever alpha Blizzard sets on it
local function dim(tex)
  if not tex or not tex.SetAlpha or tex.skinDim then return end
  tex.skinDim = true
  tex:SetAlpha(TREE_ALPHA)
  hooksecurefunc(tex, "SetAlpha", function(t, a)
    if t.skinDimming or a == TREE_ALPHA then return end
    t.skinDimming = true
    t:SetAlpha(TREE_ALPHA)
    t.skinDimming = nil
  end)
end

--------------------------------------------------------------------------
-- Inside the window, found by what things are rather than by name (this
-- client's talents view has its own pieces): the search box and its filter
-- dropdown go (hide passives, show ranks), the spec tabs become our flat
-- tabs, the unspent count loses its gold banner
--------------------------------------------------------------------------

local IsSecret = ns.Compat.IsSecret

function T.PlainText(fs)
  local t = fs.GetText and fs:GetText()
  if type(t) ~= "string" or IsSecret(t) then return nil end
  return t
end

-- child -> the field its parent keeps it in ("SearchBox", "Tab1"...)
local function keyOf(child)
  local parent = child.GetParent and child:GetParent()
  if not parent then return "" end
  for k, v in pairs(parent) do
    if v == child and type(k) == "string" then return k end
  end
  return child.GetName and child:GetName() or ""
end

-- every frame under root (root itself left out), depth first
local function each(root, fn, depth)
  depth = depth or 0
  if depth > 8 then return end
  for _, child in ipairs({ root:GetChildren() }) do
    fn(child)
    each(child, fn, depth + 1)
  end
end

-- out of the way, and kept out when Blizzard shows it again
function T:Away(f)
  if f.skinAway then return end
  f.skinAway = true
  f:SetAlpha(0)
  if f.EnableMouse then f:EnableMouse(false) end
  local function off(x)
    if InCombatLockdown() and x:IsProtected() then return end
    x:Hide()
  end
  off(f)
  f:HookScript("OnShow", off)
end

-- a texture at alpha 0 whatever Blizzard sets later
local function keepHidden(tex)
  if tex.skinKeepHidden then return end
  tex.skinKeepHidden = true
  tex:SetAlpha(0)
  hooksecurefunc(tex, "SetAlpha", function(x, a)
    if x.skinHiding or a == 0 then return end
    x.skinHiding = true
    x:SetAlpha(0)
    x.skinHiding = nil
  end)
end

local function isDropdown(f)
  local key = keyOf(f):lower()
  if key == "resetbutton" then return false end -- reset talents: a menu, but not the search's
  if f:IsObjectType("DropdownButton") then return true end
  return key:find("dropdown") or key:find("filter") or key:find("settings")
end

-- spec tabs: a button with a tab's three-part art, or kept as Tab / tabs
local function isTab(f, key)
  if not f:IsObjectType("Button") then return false end
  key = key:lower()
  if key:find("tab") then return true end
  if key:find("button") then return false end -- Apply, Close: kit buttons already
  return (f.Left and f.Middle and f.Right) and true or false
end

-- selected: whatever this tab's template keeps
local function tabSelected(t)
  if t.skinSelected ~= nil then return t.skinSelected end
  if t.isSelected ~= nil then return t.isSelected and true or false end
  if t.IsSelected then local ok, s = pcall(t.IsSelected, t); if ok then return s and true or false end end
  if t.GetChecked then return t:GetChecked() and true or false end
  local p = t:GetParent()
  if p and p.selectedTab and t:GetID() ~= 0 then return p.selectedTab == t:GetID() end
  return false
end

local function paintSpecTab(t)
  local on = tabSelected(t)
  local fs = t.skinText
  if fs then fs:SetTextColor(Theme:Color((on or t.skinHover) and "text" or "textSecondary")) end
  t.skinLine:SetShown(on)
  t.skinLine:SetColorTexture(Theme:Color("primary"))
  t.skinHoverBg:SetShown(t.skinHover and not on or false)
end

local function dressSpecTab(t)
  if t.skinTab then return end
  t.skinTab = true
  -- the tab's art off, and kept off: the tab template sets its pieces'
  -- alpha again whenever it repaints (selected, hover). The spec's check
  -- and the lock are drawn inside the label text, so every texture goes.
  for _, region in ipairs({ t:GetRegions() }) do
    if region:IsObjectType("Texture") then keepHidden(region) end
  end
  for _, getter in ipairs({ "GetNormalTexture", "GetPushedTexture", "GetHighlightTexture", "GetDisabledTexture" }) do
    local tex = t[getter] and t[getter](t)
    if tex then keepHidden(tex) end
  end
  t.skinHoverBg = t:CreateTexture(nil, "BACKGROUND")
  t.skinHoverBg:SetPoint("TOPLEFT", 2, -2)
  t.skinHoverBg:SetPoint("BOTTOMRIGHT", -2, 2)
  t.skinHoverBg:SetColorTexture(1, 1, 1, 0.04)
  t.skinLine = t:CreateTexture(nil, "OVERLAY")
  t.skinLine:SetHeight(2)
  t.skinLine:SetPoint("BOTTOMLEFT", 8, 0)
  t.skinLine:SetPoint("BOTTOMRIGHT", -8, 0)
  local fs = t.Text or (t.GetFontString and t:GetFontString())
  if not fs then
    for _, region in ipairs({ t:GetRegions() }) do
      if region:IsObjectType("FontString") then fs = region; break end
    end
  end
  t.skinText = fs
  if fs then
    fs:SetFont(Theme:Font("semibold"), Theme:TextSize(12), "")
    fs:SetShadowOffset(0, 0)
  end
  for _, method in ipairs({ "SetTabSelected", "SetSelected", "SetSelectedState" }) do
    if type(t[method]) == "function" then
      hooksecurefunc(t, method, function(x, s) x.skinSelected = s and true or false; paintSpecTab(x) end)
    end
  end
  t:HookScript("OnEnter", function(x) x.skinHover = true; paintSpecTab(x) end)
  t:HookScript("OnLeave", function(x) x.skinHover = false; paintSpecTab(x) end)
  Theme:Paint(t, paintSpecTab)
  return true
end

-- "Unspent Talents" and its number: the banner and the number's box off,
-- our text roles
local function dressUnspent(label, root)
  if label.skinUnspent then return end
  label.skinUnspent = true
  Skin:Text(label, "muted", 12)
  local holder = label:GetParent()
  if holder and holder ~= root then
    Skin:Strip(holder)
    local up = holder:GetParent()
    if up and up ~= root then Skin:Strip(up) end
  end
  -- the number: a numeric text in the holder or just under it
  local function number(frame)
    for _, region in ipairs({ frame:GetRegions() }) do
      if region ~= label and region:IsObjectType("FontString") then
        local t = T.PlainText(region)
        if t and t:match("^%s*%d+%s*$") then
          Skin:Text(region, "heading")
          if frame ~= holder and frame ~= root then Skin:Strip(frame) end
          return true
        end
      end
    end
  end
  if holder and not number(holder) then
    for _, child in ipairs({ holder:GetChildren() }) do
      if number(child) then break end
    end
  end
end

local function repaintTabs(tabs)
  for _, x in ipairs(tabs) do paintSpecTab(x) end
end

local function scan(root)
  local tabs = root.skinSpecTabs
  each(root, function(f)
    local key = keyOf(f)
    if f:IsObjectType("EditBox") then
      T:Away(f)        -- search
      local p = f:GetParent()
      if p and p ~= root and keyOf(p):lower():find("search") then T:Away(p) end
    elseif isDropdown(f) then
      T:Away(f)        -- its filter menu: hide passives, show ranks
    elseif isTab(f, key) and dressSpecTab(f) then
      tabs[#tabs + 1] = f
      -- the selected tab can change without a hook we know of: read again
      -- after a click
      f:HookScript("OnClick", function()
        for _, x in ipairs(tabs) do x.skinSelected = nil end
        C_Timer.After(0, function() repaintTabs(tabs) end)
      end)
    elseif key:lower():find("searchpreview") or key:lower():find("searchresult") then
      T:Away(f)
    end
    for _, region in ipairs({ f:GetRegions() }) do
      if region:IsObjectType("FontString") then
        local t = T.PlainText(region)
        if t and t:lower():find("unspent") then dressUnspent(region, root) end
      end
    end
  end)
  repaintTabs(tabs)
end

-- now, and on every open a frame later (pieces built on first show)
local function tidy(root)
  if root.skinSpecTabs then return end
  root.skinSpecTabs = {}
  ns:SafeCall("Talents:tidy", scan, root)
  root:HookScript("OnShow", function()
    C_Timer.After(0, function() ns:SafeCall("Talents:tidy", scan, root) end)
  end)
end

--------------------------------------------------------------------------
-- Classic: PlayerTalentFrame / TalentFrame
--------------------------------------------------------------------------

-- a talent button: rank in Inter, its little backing art off
local function dressTalent(b)
  if not b or b.skinTalent then return end
  b.skinTalent = true
  local name = b:GetName()
  hide(b.RankBorder or (name and _G[name .. "RankBorder"]))
  local rank = b.Rank or (name and _G[name .. "Rank"])
  if rank and rank.SetFont then
    rank:SetFont(Theme:Font("semibold"), 11, "OUTLINE")
    rank:SetShadowOffset(0, 0)
  end
end

-- old portrait frames are drawn inside a larger box; their hit rect says
-- where the art really is (0 on frames built on the modern template)
local function artInsets(frame)
  if frame.NineSlice or not frame.GetHitRectInsets then return 0, 0, 0, 0 end
  local l, r, t, b = frame:GetHitRectInsets()
  return Plain(l) or 0, Plain(r) or 0, Plain(t) or 0, Plain(b) or 0
end

local function classic(frame)
  local name = frame:GetName() or ""
  local l, r, t, b = artInsets(frame)
  local tabs = {}
  for i = 1, 8 do
    local tab = _G[name .. "Tab" .. i]
    if not tab then break end
    tabs[#tabs + 1] = tab
  end
  -- the tabs hang under the window: our panel reaches down to hold them
  local hang = (#tabs > 0 and b > 0) and TABS_H or 0
  Skin:Window(frame, { left = l, top = -t, right = -r, bottom = b - hang })
  local panel = frame.skinPanel
  if not panel then return end
  local th = frame.skinTitleHeight or Skin.TITLE_H
  -- title and close against our panel (the frame's own box is wider)
  local title = (frame.TitleContainer and frame.TitleContainer.TitleText) or _G[name .. "TitleText"]
  if title then
    Skin:Pin(title, { "LEFT", panel, "TOPLEFT", 14, -th / 2 }, { "RIGHT", panel, "TOPRIGHT", -40, -th / 2 })
  end
  local close = frame.CloseButton or _G[name .. "CloseButton"]
  if close then
    local inset = (th - 24) / 2
    Skin:Pin(close, { "TOPRIGHT", panel, "TOPRIGHT", -inset, -inset })
  end
  if hang > 0 then
    local line = Kit:Divider(panel)
    line:SetPoint("BOTTOMLEFT", 0, hang)
    line:SetPoint("BOTTOMRIGHT", 0, hang)
  end

  -- the tree's picture: Strip took it off with the rest of the window art
  for _, part in ipairs({ "TopLeft", "TopRight", "BottomLeft", "BottomRight" }) do
    dim(_G[name .. "Background" .. part])
  end
  local scroll = _G[name .. "ScrollFrame"]
  if scroll then
    Skin:Strip(scroll)
    Skin:ScrollBar(scroll.ScrollBar or _G[name .. "ScrollFrameScrollBar"])
  end
  Skin:Strip(_G[name .. "PointsBar"])
  Skin:Strip(_G[name .. "Talents"])
  hide(_G[name .. "TalentsBg"])

  for _, tab in ipairs(tabs) do Skin:Tab(tab, frame) end
  Skin:PaintTabs(frame)

  -- points left / spent, the tree's name
  for _, key in ipairs({ "SpentPoints", "TalentPointsText", "TalentPoints", "PointsLeft", "SpentPointsText" }) do
    text(_G[name .. key], "label")
  end
  if _G[name .. "PointsBar"] then
    for _, region in ipairs({ _G[name .. "PointsBar"]:GetRegions() }) do text(region, "label") end
  end

  -- buttons where the client has them (preview talents, dual spec)
  Skin:Button(_G[name .. "LearnButton"], "primary")
  Skin:Button(_G[name .. "ActivateButton"], "primary")
  Skin:Button(_G[name .. "ResetButton"], "secondary")
  Skin:Button(_G[name .. "CancelButton"], "secondary")

  -- talent buttons: numbered (classic) or rows of three (later trees)
  for i = 1, (MAX_NUM_TALENTS or 40) + 10 do dressTalent(_G[name .. "Talent" .. i]) end
  for row = 1, 8 do
    for col = 1, 3 do dressTalent(_G[name .. "TalentsTalentRow" .. row .. "Talent" .. col]) end
  end
  tidy(frame)
end

Skins:AddSkin("talents", "Talents", function()
  local frame = _G.PlayerTalentFrame or _G.TalentFrame
  if not frame then return false end -- not loaded yet: retried
  classic(frame)
end, "Blizzard_TalentUI")

--------------------------------------------------------------------------
-- Modern: PlayerSpellsFrame.TalentsFrame
--------------------------------------------------------------------------

-- the window's top tabs (TabSystem): flat text, the primary underline on the
-- selected one, like Skin:Tab
local function paintSystemTab(tab)
  local on = tab.skinSelected
  if tab.skinText then
    tab.skinText:SetTextColor(Theme:Color((on or tab.skinHover) and "text" or "textSecondary"))
  end
  tab.skinLine:SetShown(on and true or false)
  tab.skinLine:SetColorTexture(Theme:Color("primary"))
  tab.skinHoverBg:SetShown(tab.skinHover and not on or false)
end

local function dressSystemTab(tab)
  if not tab or tab.skinTab then return end
  tab.skinTab = true
  Skin:Strip(tab)
  for _, key in ipairs({ "Left", "Middle", "Right", "LeftActive", "MiddleActive", "RightActive",
    "LeftHighlight", "MiddleHighlight", "RightHighlight" }) do
    hide(tab[key])
  end
  local hl = tab.GetHighlightTexture and tab:GetHighlightTexture()
  if hl then hl:SetAlpha(0) end
  tab.skinHoverBg = tab:CreateTexture(nil, "BACKGROUND")
  tab.skinHoverBg:SetPoint("TOPLEFT", 2, -2)
  tab.skinHoverBg:SetPoint("BOTTOMRIGHT", -2, 2)
  tab.skinHoverBg:SetColorTexture(1, 1, 1, 0.04)
  tab.skinLine = tab:CreateTexture(nil, "OVERLAY")
  tab.skinLine:SetHeight(2)
  tab.skinLine:SetPoint("BOTTOMLEFT", 8, 0)
  tab.skinLine:SetPoint("BOTTOMRIGHT", -8, 0)
  local fs = tab.Text or (tab.GetFontString and tab:GetFontString())
  tab.skinText = fs
  if fs then
    fs:SetFont(Theme:Font("semibold"), Theme:TextSize(12), "")
    fs:SetShadowOffset(0, 0)
  end
  tab.skinSelected = tab.IsSelected and tab:IsSelected() or false
  if tab.SetTabSelected then
    hooksecurefunc(tab, "SetTabSelected", function(t, selected)
      t.skinSelected = selected and true or false
      paintSystemTab(t)
    end)
  end
  tab:HookScript("OnEnter", function(t) t.skinHover = true; paintSystemTab(t) end)
  tab:HookScript("OnLeave", function(t) t.skinHover = false; paintSystemTab(t) end)
  Theme:Paint(tab, paintSystemTab)
end

-- the window is dressed (f: the window, tf: its talents page)
function T:Dressed() end

local function modern(f, tf)
  -- the window: the same dressing the Spellbook module gives it
  Skin:Window(f, { titleHeight = SPELLS_TITLE_H })
  local system = f.TabSystem
  if system then
    for _, tab in ipairs(system.tabs or { system:GetChildren() }) do dressSystemTab(tab) end
  end

  dim(tf.Background)
  hide(tf.BottomBar)
  hide(tf.BlackBG)
  Skin:Button(tf.ApplyButton, "primary")
  Skin:Button(tf.InspectCopyButton, "secondary")
  if tf.ActiveSpec then Skin:Button(tf.ActiveSpec.ActivateButton, "primary") end
  if tf.LoadSystem and tf.LoadSystem.Dropdown then Skin:Dropdown(tf.LoadSystem.Dropdown) end
  -- points left (class / spec currency), the reset text button
  for _, key in ipairs({ "ClassCurrencyDisplay", "SpecCurrencyDisplay" }) do
    local d = tf[key]
    if d then
      text(d.CurrencyLabel, "muted")
      text(d.CurrencyAmount, "label")
    end
  end
  if tf.ResetButton then text(tf.ResetButton.Text or tf.ResetButton, "muted") end
  tidy(tf)
  T:Dressed(f, tf)
end

Skins:AddSkin("talentsModern", "Talents", function()
  local f = _G.PlayerSpellsFrame
  local tf = f and f.TalentsFrame
  if not tf then return false end -- not loaded, or no talents in this window
  modern(f, tf)
end, "Blizzard_PlayerSpells", "talents")
