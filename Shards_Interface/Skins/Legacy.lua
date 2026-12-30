local ns = Shards -- the core's namespace (this file is part of a load-on-demand pack)

-- The Legacy window (LegacySystemFrame, Blizzard_LegacySystem: load on demand,
-- _forever_ only) in the Shards look. On this client it is also the
-- achievements window: the achievements key and achievement links open its
-- Challenges page. Three pages:
--   Rewards      the Legacy reward track (C_MajorFactions, faction 2802)
--   Challenges   achievement categories on the left, challenge cards on the right
--   Legacy Tree  three trait trees (C_Traits) bought with Legacy points
--
-- What changes: art off, our panel and title row; the side tabs become flat
-- tabs under the title row (the pages move down to make room, the window grows
-- by as much); page backgrounds, dividers, bars, cards, list rows, search,
-- filter and scroll bars in kit pieces. Blizzard re-applies its card art on
-- every refresh, so the cards are painted from hooks that run after it.
--
-- What stays Blizzard's: the talent tree itself (nodes, edges, glows) and the
-- buy / apply path, the reward track's scrolling and masks, the Legacy points
-- emblem (the currency's own icon).
-- The tree's search box is removed (three small trees don't need it). That
-- other windows close when it opens is the Top strip's "One window at a
-- time" (Strip/OneWindow.lua), as for every menu window.
--
-- With a gamepad: LegacyPad.lua.
-- hooksecurefunc / HookScript only, no Blizzard function replaced.

local Theme, Kit, Skin = ns.Theme, ns.Kit, ns.Skin
local Skins = ns:GetModule("Skins") -- Blizzard Windows (Skins.lua): registers these when enabled
local Plain = ns.Compat.Plain
local ICONS = Kit.ICONS
local hide = Skin.Hide

local TABS_H = 30
local TOP = Skin.TITLE_H + TABS_H -- our title row and tab row
local BLIZZ_TOP = 22 -- what Blizzard's pages leave for its own title
local SHIFT = TOP - BLIZZ_TOP -- the pages move down (and the window grows) by this
local HEIGHT = 575 -- LegacySystemFrame's own height

local L = { tabX = 10 } -- (LegacyPad.lua); tabX: the first tab's left
ns.LegacySkin = L

--------------------------------------------------------------------------
-- Helpers
--------------------------------------------------------------------------

-- a texture at alpha 0 whatever Blizzard sets later (SetAtlas / SetShown
-- leave alpha alone; this also holds against SetAlpha)
local function keepHidden(tex)
  if not tex or not tex.SetAlpha or tex.skinKeepHidden then return end
  tex.skinKeepHidden = true
  tex:SetAlpha(0)
  hooksecurefunc(tex, "SetAlpha", function(t, a)
    if t.skinHiding or a == 0 then return end
    t.skinHiding = true
    t:SetAlpha(0)
    t.skinHiding = nil
  end)
end

-- a frame out of the way, and kept out when Blizzard shows it again
function L:Away(f)
  if not f or f.skinAway then return end
  f.skinAway = true
  f:SetAlpha(0)
  if f.EnableMouse then f:EnableMouse(false) end
  if f.ClearFocus then f:ClearFocus() end
  f:Hide()
  f:HookScript("OnShow", function(x) x:Hide() end)
end

-- every texture of a frame (its own regions) hidden for good
local function stripKeep(frame, except)
  if not frame then return end
  for _, region in ipairs({ frame:GetRegions() }) do
    if region:IsObjectType("Texture") and region ~= except then keepHidden(region) end
  end
end

-- our font on a Blizzard text, kept when Blizzard sets a font object again;
-- colour stays Blizzard's (on these cards it is state: white done, grey not)
local function font(fs, weight, size)
  if not fs or not fs.SetFont then return end
  fs.skinWeight, fs.skinFontSize = weight, size
  local function apply(f)
    if f.skinFonting then return end
    local path = Theme:Font(f.skinWeight)
    if not path then return end
    local _, s = f:GetFont()
    f.skinFonting = true
    f:SetFont(path, f.skinFontSize or s or 12, "")
    f:SetShadowColor(0, 0, 0, 0.8)
    f:SetShadowOffset(1, -1)
    f.skinFonting = nil
  end
  apply(fs)
  if not fs.skinFontHooked then
    fs.skinFontHooked = true
    hooksecurefunc(fs, "SetFontObject", apply)
  end
end

-- a colour fill behind a frame's content
local function fill(frame, layer, sub)
  local t = frame:CreateTexture(nil, layer or "BACKGROUND", nil, sub or -8)
  return t
end

-- a check mark (Blizzard's tracker tick) as ours, in the success colour
local function asCheck(tex, size)
  if not tex then return end
  tex:SetTexture(ICONS .. "check")
  tex:SetTexCoord(0, 1, 0, 1)
  if tex.SetScale then tex:SetScale(1) end
  tex:SetSize(size, size)
  Theme:Paint(tex, function(t) t:SetVertexColor(Theme:Color("success")) end)
end

-- a LegacyProgressBarTemplate bar: flat fill on the track colour, its frame off
local function flatBar(bar, colorKey)
  if not bar or bar.skinBar then return end
  bar.skinBar = true
  hide(bar.ProgressBarFrame)
  bar:SetStatusBarTexture(Theme.media.statusbar)
  Theme:Paint(bar, function(b) b:SetStatusBarColor(Theme:Color(colorKey)) end)
  local bg = fill(bar, "BACKGROUND", -1)
  bg:SetAllPoints()
  Theme:Paint(bg, function(t) t:SetColorTexture(Theme:Color("track")) end)
  if bar.Text then font(bar.Text, "semibold", 11) end
end

-- the four-line outline (Kit.Outline) laid on a texture rather than its frame
local function outlineOn(frame, target)
  local o = Kit.Outline(frame, 0, "ARTWORK")
  for i, t in ipairs(o.parts) do
    t:ClearAllPoints()
    if i == 1 then t:SetPoint("TOPLEFT", target); t:SetPoint("TOPRIGHT", target)
    elseif i == 2 then t:SetPoint("BOTTOMLEFT", target); t:SetPoint("BOTTOMRIGHT", target)
    elseif i == 3 then t:SetPoint("TOPLEFT", target); t:SetPoint("BOTTOMLEFT", target)
    else t:SetPoint("TOPRIGHT", target); t:SetPoint("BOTTOMRIGHT", target) end
  end
  Theme:Paint(o, function(x) for _, t in ipairs(x.parts) do t:SetColorTexture(Theme:Color("focus")) end end)
  o:Hide()
  return o
end

-- a list row's selection mark: a 2 px white bar on its left edge
local function leftBar(frame, target)
  local t = frame:CreateTexture(nil, "ARTWORK", nil, 7)
  t:SetWidth(2)
  t:SetPoint("TOPLEFT", target, "TOPLEFT")
  t:SetPoint("BOTTOMLEFT", target, "BOTTOMLEFT")
  Theme:Paint(t, function(x) x:SetColorTexture(Theme:Color("focus")) end)
  t:Hide()
  return t
end

-- every frame a ScrollBox shows, now and as it builds more
local OWNER = {}
local function eachListFrame(box, fn)
  if not box then return end
  if ScrollUtil and ScrollUtil.AddInitializedFrameCallback then
    ScrollUtil.AddInitializedFrameCallback(box, function(_, frame) ns:SafeCall("Skin:legacy", fn, frame) end, OWNER, true)
  elseif box.Update then
    hooksecurefunc(box, "Update", function(b)
      if b.ForEachFrame then b:ForEachFrame(function(frame) ns:SafeCall("Skin:legacy", fn, frame) end) end
    end)
  end
  if box.ForEachFrame then box:ForEachFrame(function(frame) ns:SafeCall("Skin:legacy", fn, frame) end) end
end

-- a gold ring (tree buttons, the big tree icon) toned to grey: the frame
-- stays, its colour isn't information
local function greyRing(b)
  if not b then return end
  local atlas = b.ringAtlas
  for _, region in ipairs({ b:GetRegions() }) do
    if region:IsObjectType("Texture") then
      local a = region.GetAtlas and region:GetAtlas()
      if atlas and a == atlas then
        region:SetDesaturated(true)
        region:SetVertexColor(Theme:Color("textSecondary"))
      end
    end
  end
end

--------------------------------------------------------------------------
-- The window: panel, title row, tabs under it
--------------------------------------------------------------------------

local function paintTab(t)
  local on = t.skinOn
  t.skinText:SetTextColor(Theme:Color((on or t.skinHover) and "text" or "textMuted"))
  t.skinLine:SetShown(on and true or false)
  t.skinLine:SetColorTexture(Theme:Color("primary"))
  t.skinHoverBg:SetShown(t.skinHover and not on or false)
end

local function dressTab(f, tab)
  if tab.skinTab then return end
  tab.skinTab = true
  stripKeep(tab)
  for _, child in ipairs({ tab:GetChildren() }) do stripKeep(child) end
  local label = tab.tooltipText
  if type(label) ~= "string" or label == "" then label = tostring(tab:GetID()) end
  local text = tab:CreateFontString(nil, "OVERLAY")
  text:SetFont(Theme:Font("semibold"), Theme:TextSize(12), "")
  text:SetShadowOffset(0, 0)
  text:SetPoint("CENTER", 0, 1)
  text:SetText(label)
  tab.skinText = text
  tab.skinHoverBg = tab:CreateTexture(nil, "BACKGROUND")
  tab.skinHoverBg:SetPoint("TOPLEFT", 2, -2)
  tab.skinHoverBg:SetPoint("BOTTOMRIGHT", -2, 2)
  tab.skinHoverBg:SetColorTexture(1, 1, 1, 0.04)
  tab.skinLine = tab:CreateTexture(nil, "OVERLAY")
  tab.skinLine:SetHeight(2)
  tab.skinLine:SetPoint("BOTTOMLEFT", 8, 0)
  tab.skinLine:SetPoint("BOTTOMRIGHT", -8, 0)
  local w = (Plain(text:GetStringWidth()) or 60) + 28
  tab:SetSize(w, TABS_H - 2)
  hooksecurefunc(tab, "SetSize", function(t)
    if t.skinSizing then return end
    t.skinSizing = true; t:SetSize(w, TABS_H - 2); t.skinSizing = nil
  end)
  tab.skinOn = f.currentPage == tab:GetID()
  hooksecurefunc(tab, "SetChecked", function(t, checked) t.skinOn = checked and true or false; paintTab(t) end)
  tab:HookScript("OnEnter", function(t) t.skinHover = true; paintTab(t) end)
  tab:HookScript("OnLeave", function(t) t.skinHover = false; paintTab(t) end)
  Theme:Paint(tab, paintTab)
end

local function dressWindow(f)
  Skin:Window(f)
  f:SetHeight(HEIGHT + SHIFT)

  -- the tab row: Blizzard's side tabs, in a row under the title
  local prev
  for _, tab in ipairs(f.Tabs or {}) do
    dressTab(f, tab)
    if prev then Skin:Pin(tab, { "LEFT", prev, "RIGHT", 2, 0 })
    else Skin:Pin(tab, { "TOPLEFT", f, "TOPLEFT", L.tabX, -(Skin.TITLE_H + 1) }) end
    prev = tab
  end
  local line = Kit:Divider(f.skinPanel or f)
  line:SetPoint("TOPLEFT", f, "TOPLEFT", 0, -TOP)
  line:SetPoint("TOPRIGHT", f, "TOPRIGHT", 0, -TOP)

  -- the pages, moved down under the tab row (same size as before)
  local inset = { [f.RewardTrackPage or 0] = { 5, -5, 6 } }
  for _, page in ipairs(f.Pages or {}) do
    local i = inset[page] or { 0, 0, 0 }
    Skin:Pin(page, { "TOPLEFT", f, "TOPLEFT", i[1], -SHIFT }, { "BOTTOMRIGHT", f, "BOTTOMRIGHT", i[2], i[3] })
  end

  Skin:InRow(f, "menu") -- docs/WINDOWS.md
end

--------------------------------------------------------------------------
-- Challenges: the category list
--------------------------------------------------------------------------

local function catTexts(b)
  local list = {}
  for _, region in ipairs({ b:GetRegions() }) do
    if region:IsObjectType("FontString") then table.insert(list, region) end
  end
  return list
end

local function paintCategory(b)
  if not b.skinBg then return end
  local sel = b.selected and true or false
  if sel then b.skinBg:SetColorTexture(Theme:Color("raised"))
  elseif b.skinHover then b.skinBg:SetColorTexture(Theme:Color("raisedHover"))
  else b.skinBg:SetColorTexture(0, 0, 0, 0) end
  b.skinMark:SetShown(sel)
  -- parents and the chosen one bright, the rest secondary
  local key = (sel or b.collapsable or b.skinHover) and "text" or "textSecondary"
  for _, fs in ipairs(b.skinTexts) do
    fs.skinColoring = true
    fs:SetTextColor(Theme:Color(key))
    fs.skinColoring = nil
  end
end

-- a parent row's +/- (Blizzard's big yellow signs): our chevron, pointing
-- down when open and right when collapsed
local function paintCollapse(cb, collapsed)
  if not cb.skinIcon then return end
  if collapsed == nil then collapsed = cb.skinCollapsed end
  cb.skinCollapsed = collapsed
  if cb.skinIcon.SetRotation then cb.skinIcon:SetRotation(collapsed and math.pi / 2 or 0) end
  cb.skinIcon:SetVertexColor(Theme:Color(cb.skinHover and "text" or "textSecondary"))
end

local function dressCollapse(b)
  local cb = b.GetCollapseButton and b:GetCollapseButton()
  if not cb or cb.skinCollapse then return end
  cb.skinCollapse = true
  for _, getter in ipairs({ "GetNormalTexture", "GetPushedTexture", "GetHighlightTexture", "GetDisabledTexture" }) do
    local t = cb[getter] and cb[getter](cb)
    if t then keepHidden(t) end
  end
  stripKeep(cb)
  local icon = cb:CreateTexture(nil, "OVERLAY", nil, 7)
  icon:SetTexture(ICONS .. "chevron")
  icon:SetSize(12, 12)
  icon:SetPoint("CENTER")
  cb.skinIcon = icon
  local ok, collapsed = pcall(function() return b.node and b.node:IsCollapsed() end)
  cb.skinCollapsed = ok and collapsed or false
  if cb.UpdateCollapsedState then hooksecurefunc(cb, "UpdateCollapsedState", paintCollapse) end
  cb:HookScript("OnEnter", function(x) x.skinHover = true; paintCollapse(x) end)
  cb:HookScript("OnLeave", function(x) x.skinHover = false; paintCollapse(x) end)
  -- the whole row lights the chevron too
  b:HookScript("OnEnter", function() cb.skinHover = true; paintCollapse(cb) end)
  b:HookScript("OnLeave", function() cb.skinHover = false; paintCollapse(cb) end)
  Theme:Paint(cb, function(x) paintCollapse(x) end)
end

local function dressCategory(b)
  if not b or b.skinCat then
    if b and b.skinCat then paintCategory(b) end
    return
  end
  b.skinCat = true
  for _, getter in ipairs({ "GetNormalTexture", "GetHighlightTexture", "GetPushedTexture" }) do
    local t = b[getter] and b[getter](b)
    if t then keepHidden(t) end
  end
  stripKeep(b, b.NotificationIcon)
  local bg = fill(b, "BACKGROUND", -8)
  bg:SetPoint("TOPLEFT", 0, -1)
  bg:SetPoint("BOTTOMRIGHT", 0, 1)
  b.skinBg = bg
  b.padShape, b.padClip = "row", true -- the pad's marker (ns.Pad)
  b.skinMark = leftBar(b, bg)
  b.skinTexts = catTexts(b)
  for _, fs in ipairs(b.skinTexts) do
    font(fs, b.collapsable and "semibold" or "medium", 12)
    fs:SetShadowOffset(0, 0)
  end
  b:HookScript("OnEnter", function(x) x.skinHover = true; paintCategory(x) end)
  b:HookScript("OnLeave", function(x) x.skinHover = false; paintCategory(x) end)
  dressCollapse(b)
  for _, method in ipairs({ "SetSelected", "RefreshCardArt", "RefreshTitleColorState", "CheckHighlightTitle" }) do
    if b[method] then hooksecurefunc(b, method, paintCategory) end
  end
  if b.Init then
    -- a recycled row can switch between parent and child
    hooksecurefunc(b, "Init", function(x)
      for _, fs in ipairs(x.skinTexts) do
        fs.skinWeight = x.collapsable and "semibold" or "medium"
        local path = Theme:Font(fs.skinWeight)
        if path then fs:SetFont(path, 12, "") end
      end
      paintCategory(x)
    end)
  end
  paintCategory(b)
end

--------------------------------------------------------------------------
-- Challenges: the cards and their criteria
--------------------------------------------------------------------------

local function paintCard(c)
  if not c.skinBg then return end
  -- a card being built has no challenge yet (Blizzard skips it too)
  local sel = false
  if c.id and c.IsSelected then
    local ok, s = pcall(c.IsSelected, c)
    sel = ok and s and true or false
  end
  local key = sel and "raised" or (c.skinHover and "raisedHover" or "panel")
  c.skinBg:SetColorTexture(Theme:Color(key))
  c.skinRing:SetShown(sel and true or false)
end

local function plusMinus(c)
  local pm = c.PlusMinus
  if not pm then return end
  pm:SetTexture(ICONS .. "chevron")
  pm:SetTexCoord(0, 1, 0, 1)
  pm:SetSize(14, 14)
  -- the chevron points down (open); turned to point right when collapsed
  if pm.SetRotation then pm:SetRotation(c.collapsed and math.pi / 2 or 0) end
  pm:SetVertexColor(Theme:Color("textSecondary"))
end

local function dressCard(c)
  if not c or c.skinCard then
    if c and c.skinCard then paintCard(c) end
    return
  end
  c.skinCard = true
  for _, key in ipairs({ "Background", "BackgroundTop", "BackgroundMiddle", "BackgroundBottom", "SelectedOverlay", "TitleBar" }) do
    keepHidden(c[key])
  end
  local bg = fill(c, "BACKGROUND", -8)
  bg:SetPoint("TOPLEFT", 4, -1)
  bg:SetPoint("BOTTOMRIGHT", -4, 1)
  c.skinBg = bg
  c.padClip, c.padMark = true, bg
  c.skinRing = outlineOn(c, bg)

  -- texts: our faces, Blizzard's sizes (the card heights are measured with them)
  font(c.Label, "semibold")
  font(c.Description, "medium")
  font(c.HiddenDescription, "medium")

  -- the icon: square, its gold frame off
  local icon = c.Icon
  if icon then
    keepHidden(icon.frame)
    if icon.texture then
      if icon.TextureMask and icon.texture.RemoveMaskTexture then icon.texture:RemoveMaskTexture(icon.TextureMask) end
      icon.texture:SetTexCoord(0.08, 0.92, 0.08, 0.92)
      icon.texture:SetSize(44, 44)
    end
  end

  -- points (the Legacy emblem stays: it is the currency), done date, tick
  local shield = c.Shield
  if shield then
    font(shield.Points, "semibold")
    keepHidden(shield.CheckBackground)
    asCheck(shield.Check, 14)
    if shield.DateCompleted then Skin:Text(shield.DateCompleted, "muted", 11) end
  end
  if c.Tracked then
    Skin:Check(c.Tracked)
    if c.Tracked.Text then Skin:Text(c.Tracked.Text, "muted", 11) end
  end

  plusMinus(c)
  if c.UpdatePlusMinusArt then hooksecurefunc(c, "UpdatePlusMinusArt", plusMinus) end
  for _, method in ipairs({ "RefreshStateArt", "UpdateBackgroundForHeight", "Saturate", "Desaturate", "Init" }) do
    if c[method] then hooksecurefunc(c, method, paintCard) end
  end
  c:HookScript("OnEnter", function(x) x.skinHover = true; paintCard(x) end)
  c:HookScript("OnLeave", function(x) x.skinHover = false; paintCard(x) end)
  paintCard(c)
end

local function dressCriteria(row)
  if row.skinCrit then return end
  row.skinCrit = true
  keepHidden(row.Background)
  keepHidden(row.ProgressBarBackground)
  local bg = fill(row, "BACKGROUND", -8)
  bg:SetAllPoints()
  Theme:Paint(bg, function(t) t:SetColorTexture(Theme:Color("row")) end)
  row.skinBg = bg
  font(row.Name, "medium")
  asCheck(row.Check, 12)
  if row.ProgressBar then
    flatBar(row.ProgressBar, "warning")
    -- a counted row is just its bar: no plate behind it
    hooksecurefunc(row.ProgressBar, "SetShown", function(_, shown) row.skinBg:SetShown(not shown) end)
    bg:SetShown(not row.ProgressBar:IsShown())
  end
end

local function dressObjectives()
  local obj = _G.LegacyChallengeObjectives
  if not obj or obj.skinObjectives then return end
  obj.skinObjectives = true
  local function each(o)
    if not (o.criteriaPool and o.criteriaPool.EnumerateActive) then return end
    for row in o.criteriaPool:EnumerateActive() do dressCriteria(row) end
  end
  if obj.Display then hooksecurefunc(obj, "Display", function(o) ns:SafeCall("Skin:legacy", each, o) end) end
end

local function dressChallenges(page)
  if not page then return end
  hide(page.Background)
  if page.VerticalDivider then stripKeep(page.VerticalDivider) end

  -- the left column: a step darker, the list taking its full height
  local col = fill(page, "BACKGROUND", -8)
  col:SetPoint("TOPLEFT", page, "TOPLEFT", 0, -BLIZZ_TOP)
  col:SetPoint("BOTTOMLEFT", page, "BOTTOMLEFT", 0, 0)
  col:SetWidth(338)
  Theme:Paint(col, function(t) t:SetColorTexture(Theme:Color("settingsContent")) end)

  local list = page.CategoryList
  if list then
    Skin:Pin(list, { "TOPLEFT", page, "TOPLEFT", 6, -(BLIZZ_TOP + 4) }, { "BOTTOMLEFT", page, "BOTTOMLEFT", 6, 8 })
    local filter = list.FilterDropdown
    if filter then Skin:Dropdown(filter) end
    L:SearchRow(list, filter)
    Skin:ScrollBar(list.ScrollBar)
    if list.NoResultsText then Skin:Text(list.NoResultsText, "muted", 12) end
    eachListFrame(list.ScrollBox, dressCategory)
  end

  local pane = page.DetailPane
  if pane then
    Skin:ScrollBar(pane.ScrollBar)
    eachListFrame(pane.ScrollBox, dressCard)
  end

  -- the points bar over the cards only: Blizzard's starts left of the column
  -- divider, so its shield sat on the filter once the list moved up
  local sum = page.LegacyChallengePointSummary
  if sum then
    Skin:Pin(sum, { "TOPLEFT", page, "TOPLEFT", 338 + 66, -(BLIZZ_TOP + 6) },
      { "TOPRIGHT", page, "TOPRIGHT", -30, -(BLIZZ_TOP + 6) })
    hide(sum.ProgressBarBackground)
    flatBar(sum.PointsBar, "warning")
    if sum.Shield then font(sum.Shield.Points, "semibold") end
  end
  dressObjectives()
end

--------------------------------------------------------------------------
-- Rewards: the track
--------------------------------------------------------------------------

local function paintReward(e)
  if not e.skinBg then return end
  local s = e.skinState or {}
  local key = e.skinHover and "raisedHover" or "panel"
  e.skinBg:SetColorTexture(Theme:Color(key))
  -- the level you are on (or the one centred on a scrolling track): white ring
  e.skinRing:SetShown((s.last or s.selected) and true or false)
  e.skinChip:SetColorTexture(Theme:Color(s.earned and "selected" or "raised"))
end

local function dressReward(e)
  if e.skinReward then return end
  e.skinReward = true
  for _, key in ipairs({ "RewardCardBG", "Highlight", "LevelSquare", "IconBorder" }) do keepHidden(e[key]) end
  local bg = fill(e, "BACKGROUND", -8)
  bg:SetPoint("TOPLEFT", 10, -6)
  bg:SetPoint("BOTTOMRIGHT", -10, 6)
  e.skinBg = bg
  e.padClip, e.padMark = true, bg
  e.skinRing = outlineOn(e, bg)
  -- the level: a chip where Blizzard's diamond was
  local chip = e:CreateTexture(nil, "ARTWORK", nil, 7)
  chip:SetSize(64, 22)
  if e.Level then chip:SetPoint("CENTER", e.Level, "CENTER", 0, 0) end
  e.skinChip = chip
  font(e.Level, "semibold", 12)
  if e.Level then Skin:Pin(e.Level, { "TOP", e, "TOP", 0, -16 }) end
  font(e.RewardName, "semibold", 13)
  if e.Icon then e.Icon:SetTexCoord(0.08, 0.92, 0.08, 0.92) end
  asCheck(e.EarnedCheckmark, 16)
  if e.EarnedCheckmark then Skin:Pin(e.EarnedCheckmark, { "TOPRIGHT", bg, "TOPRIGHT", -10, -10 }) end
  if e.Refresh then
    hooksecurefunc(e, "Refresh", function(x, actualLevel, displayLevel, selected)
      local level = x.GetLevel and x:GetLevel()
      local plainLevel, plainDisplay = Plain(level), Plain(displayLevel)
      local earned = plainLevel and plainDisplay and plainLevel <= plainDisplay or false
      x.skinState = { earned = earned, last = earned and plainLevel == plainDisplay, selected = selected }
      paintReward(x)
    end)
  end
  e:HookScript("OnEnter", function(x) x.skinHover = true; paintReward(x) end)
  e:HookScript("OnLeave", function(x) x.skinHover = false; paintReward(x) end)
  Theme:Paint(e, paintReward)
end

local function trackButton(b, rotation)
  if not b or b.skinArrow then return end
  b.skinArrow = true
  Kit:DressSquare(b, "chevron")
  if b.icon and b.icon.SetRotation then b.icon:SetRotation(rotation) end
end

local function dressRewards(page)
  if not page then return end
  hide(page.Background)
  keepHidden(page.Icon) -- the emblem behind the number: the number stays, larger
  hide(page.ProgressBarBackground)
  if page.Points then font(page.Points, "semibold", 40) end
  if page.PointsLabel then Skin:Text(page.PointsLabel, "muted", 13) end
  flatBar(page.LegacyRewardProgressBar, "warning")

  local track = page.LegacyRewardProgressFrame
  if track then
    trackButton(track.LeftButton, -math.pi / 2)
    trackButton(track.RightButton, math.pi / 2)
    trackButton(track.JumpLeftButton, -math.pi / 2)
    trackButton(track.JumpRightButton, math.pi / 2)
  end

  local function cards(p)
    local t = p.LegacyRewardProgressFrame
    local elements = t and t.GetElements and t:GetElements()
    for _, e in ipairs(elements or {}) do
      dressReward(e)
      paintReward(e)
    end
  end
  -- the cards are built when the track is set up (each time the page shows)
  for _, method in ipairs({ "SetupRewardTrack", "OnTrackUpdate" }) do
    if page[method] then hooksecurefunc(page, method, function(p) ns:SafeCall("Skin:legacy", cards, p) end) end
  end
  cards(page)
end

--------------------------------------------------------------------------
-- Legacy Tree: the panel around the tree (the tree's own art stays)
--------------------------------------------------------------------------

local function paintTreeButton(b)
  if not b.skinBg then return end
  local on = b.GetChecked and b:GetChecked() or false
  if on then b.skinBg:SetColorTexture(Theme:Color("raised"))
  elseif b.skinHover then b.skinBg:SetColorTexture(Theme:Color("raisedHover"))
  else b.skinBg:SetColorTexture(0, 0, 0, 0) end
  b.skinMark:SetShown(on and true or false)
end

local function dressTreeButton(b)
  if b.skinTree then paintTreeButton(b); return end
  b.skinTree = true
  keepHidden(b.Background)
  keepHidden(b.SelectedGlow)
  local bg = fill(b, "BACKGROUND", -8)
  bg:SetSize(118, 82)
  bg:SetPoint("CENTER")
  b.skinBg = bg
  b.padMark = bg
  b.skinMark = leftBar(b, bg)
  greyRing(b)
  if b.RefreshSelectionVisuals then hooksecurefunc(b, "RefreshSelectionVisuals", paintTreeButton) end
  hooksecurefunc(b, "SetChecked", paintTreeButton)
  b:HookScript("OnEnter", function(x) x.skinHover = true; paintTreeButton(x) end)
  b:HookScript("OnLeave", function(x) x.skinHover = false; paintTreeButton(x) end)
  paintTreeButton(b)
end

local function dressTree(page)
  if not page then return end
  hide(page.Background)
  if page.VerticalDivider then
    stripKeep(page.VerticalDivider)
    keepHidden(page.VerticalDivider.VerticalDivider)
  end

  local col = fill(page, "BACKGROUND", -8)
  col:SetPoint("TOPLEFT", page, "TOPLEFT", 0, -BLIZZ_TOP)
  col:SetPoint("BOTTOMLEFT", page, "BOTTOMLEFT", 0, 0)
  col:SetWidth(134)
  Theme:Paint(col, function(t) t:SetColorTexture(Theme:Color("settingsContent")) end)

  local sel = page.LegacyTreeSelectionPanel
  if sel then
    local function each(p) for _, b in ipairs(p.treeButtons or {}) do dressTreeButton(b) end end
    for _, method in ipairs({ "RefreshTreeButtons", "UpdateSelection" }) do
      if sel[method] then hooksecurefunc(sel, method, function(p) ns:SafeCall("Skin:legacy", each, p) end) end
    end
    each(sel)
  end

  local sum = page.LegacyTreePointSummary
  if sum then
    keepHidden(sum.Border)
    if sum.AvailablePointsLabel then Skin:Text(sum.AvailablePointsLabel, "label", 13) end
    if sum.Shield then font(sum.Shield.Points, "semibold") end
  end

  local panel = page.LegacyTreeTraitPanel
  if panel then
    local icon = panel.SelectedTreeIcon
    if icon then
      greyRing(icon)
      if icon.SelectedTreeLabel then Skin:Text(icon.SelectedTreeLabel, "heading", 20) end
    end
    local spent = panel.SpentPointsFrame
    if spent then
      keepHidden(spent.Background)
      local chip = fill(spent, "BACKGROUND", 0)
      chip:SetPoint("CENTER")
      chip:SetSize(30, 22)
      Theme:Paint(chip, function(t) t:SetColorTexture(Theme:Color("raised")) end)
      font(spent.Text, "semibold", 14)
    end
    if panel.ApplyButton then Skin:Button(panel.ApplyButton, "primary") end
    -- no search on a tree this small: the box and its results list go
    L:Away(panel.SearchBox)
    L:Away(panel.SearchPreviewContainer)
  end
end

function L:SearchRow(list) Skin:EditBox(list.SearchBox) end

-- the window is dressed
function L:Dressed() end

--------------------------------------------------------------------------

Skins:AddSkin("legacy", "Legacy", function()
  local f = _G.LegacySystemFrame
  if not f then return false end -- not built yet: retried
  dressWindow(f)
  ns:SafeCall("Skin:legacy", dressRewards, f.RewardTrackPage)
  ns:SafeCall("Skin:legacy", dressChallenges, f.ChallengesPage)
  ns:SafeCall("Skin:legacy", dressTree, f.TreePage)
  L:Dressed(f)
end, "Blizzard_LegacySystem")
