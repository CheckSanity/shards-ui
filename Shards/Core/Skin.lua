local addonName, ns = ...

-- Skin: Blizzard's windows dressed with the kit (ns.Kit). Same rule as the
-- chat: hide textures and hook after the fact (hooksecurefunc / HookScript),
-- never replace Blizzard functions. Everything painted here registers with
-- Theme:Paint, so a theme switch repaints Blizzard windows too.
--
--   Skin:Register(key, label, fn)   a window skin; runs once when enabled
--                                    (settings: one switch per window)
--   Skin:Window(frame, opts)        art off, our panel, title, close
--   Skin:Button(btn, variant)       primary | secondary | ghost | danger
--   Skin:Close(btn)                 the kit close button
--   Skin:Text(fs, role)             our font and colour, kept
--   Skin:ItemButton(btn)            square icon, quality line, row behind
--   Skin:ItemQuality(btn, link)     its quality line and name colour
--   Skin:QuestRewards(rewardsFrame) a quest's rewards, items by rarity
--   Skin:ScrollBar(bar)             thin track, our thumb
--   Skin:Strip(frame)               a frame's own textures off
--   Skin:Tab(tab, owner)            a bottom tab, flat (owner.selectedTab)
--   Skin:EditBox(box)               a flat input
--   Skin:Check(cb)                  the kit check box
--   Skin:Dropdown(dd)               a Blizzard dropdown button as the kit field
--   Skin:Square(btn, icon)          a title-row icon button, close's style

local Theme, Kit = ns.Theme, ns.Kit
local Skin = { list = {}, done = {} }
ns.Skin = Skin

-- Skins belong to modules (Blizzard Windows, Merchant, Mailbox, Quest
-- Windows, ...), which register them in OnEnable with a function telling
-- whether the window's switch is on. Turning a skin off needs a reload: its
-- hooks can't be taken back.
function Skin:Enabled(key)
  for _, e in ipairs(self.list) do
    if e.key == key then return not e.enabled or e.enabled() ~= false end
  end
  return false
end

-- key: unique name; fn(): builds the skin (may run when Blizzard's addon loads)
-- addon: a load-on-demand Blizzard addon to wait for (e.g. "Blizzard_TrainerUI")
-- enabled(): optional, false skips the skin
function Skin:Register(key, label, fn, addon, enabled)
  local entry = { key = key, label = label, fn = fn, addon = addon, enabled = enabled }
  table.insert(self.list, entry)
  -- registered after login (a module enabling late): run it now
  if IsLoggedIn and IsLoggedIn() then self:Run(entry) end
end

local loaded = ns.Compat.IsAddOnLoaded

function Skin:Run(entry)
  if self.done[entry.key] or not self:Enabled(entry.key) then return end
  if entry.addon and not loaded(entry.addon) then return end
  self.done[entry.key] = true
  -- fn returns false when its frames don't exist yet (a Blizzard addon that
  -- loads later): try again on the next ADDON_LOADED
  local ok, result = ns:SafeCall("Skin:" .. entry.key, entry.fn)
  if ok and result == false then self.done[entry.key] = nil end
end

-- after login: run every enabled skin; later ones when their addon loads
ns:RegisterEvent("PLAYER_LOGIN", Skin, function()
  for _, e in ipairs(Skin.list) do Skin:Run(e) end
end)
ns:RegisterEvent("ADDON_LOADED", Skin, function(_, _, addon)
  if not (IsLoggedIn and IsLoggedIn()) then return end
  for _, e in ipairs(Skin.list) do
    if not Skin.done[e.key] and (not e.addon or e.addon == addon) then Skin:Run(e) end
  end
end)

--------------------------------------------------------------------------
-- Pieces
--------------------------------------------------------------------------

local function hide(region)
  if region and region.SetAlpha then region:SetAlpha(0) end
end
Skin.Hide = hide

function Skin:Strip(frame)
  if not frame then return end
  for _, region in ipairs({ frame:GetRegions() }) do
    if region:IsObjectType("Texture") then region:SetAlpha(0) end
  end
end

-- keep a font string in our font and a theme colour, whatever Blizzard sets
local ROLES = {
  title = { "heading", 13, "title" },
  heading = { "heading", 17, "heading" },
  plain = { "semibold", 13, "title" }, -- a title with numbers in it
  body = { "reading", 13, "text" },
  label = { "medium", 12, "text" },
  muted = { "medium", 11, "textMuted" },
}

function Skin:Text(fs, role, size)
  if not fs or not fs.IsObjectType then return end
  -- a letter / book body (SimpleHTML): font and colour per text type
  if fs:IsObjectType("SimpleHTML") then
    local spec = ROLES[role or "body"] or ROLES.body
    local path = Theme:Font(spec[1])
    if path then pcall(fs.SetFont, fs, "P", path, Theme:TextSize(size or spec[2]), "") end
    pcall(fs.SetTextColor, fs, "P", Theme:Color(spec[3]))
    return
  end
  -- only text lines (some Blizzard "texts" are buttons holding one)
  if not fs:IsObjectType("FontString") then
    local inner = fs.GetFontString and fs:GetFontString() or fs.Text
    if inner and inner ~= fs then return self:Text(inner, role, size) end
    return
  end
  if not fs then return end
  local spec = ROLES[role or "body"] or ROLES.body
  fs.skinRole = spec
  fs.skinSize = Theme:TextSize(size or spec[2])
  local function font(f)
    if f.skinFonting then return end
    local path = Theme:Font(f.skinRole[1])
    if not path then return end -- reading font "Blizzard": theirs stays
    f.skinFonting = true
    f:SetFont(path, f.skinSize, "")
    f:SetShadowColor(0, 0, 0, 0.8)
    f:SetShadowOffset(1, -1)
    f.skinFonting = nil
  end
  font(fs)
  if fs.SetSpacing then fs:SetSpacing(role == "body" and 3 or 0) end
  if not fs.skinHooked then
    fs.skinHooked = true
    hooksecurefunc(fs, "SetFontObject", font)
    hooksecurefunc(fs, "SetTextColor", function(f)
      if f.skinColoring then return end
      f.skinColoring = true
      f:SetTextColor(Theme:Color(f.skinRole[3]))
      f.skinColoring = nil
    end)
    -- some Blizzard texts are tinted (quest spell headers on parchment):
    -- the tint multiplies our colour, so it's taken back off
    hooksecurefunc(fs, "SetVertexColor", function(f)
      if f.skinColoring then return end
      f.skinColoring = true
      f:SetVertexColor(1, 1, 1)
      f.skinColoring = nil
    end)
  end
  if fs.SetVertexColor then
    fs.skinColoring = true
    fs:SetVertexColor(1, 1, 1)
    fs.skinColoring = nil
  end
  Theme:Paint(fs, function(f)
    font(f)
    f.skinColoring = true
    f:SetTextColor(Theme:Color(f.skinRole[3]))
    f.skinColoring = nil
  end)
end

-- a Blizzard UIPanelButton (three-part art) as a kit button
function Skin:Button(btn, variant)
  if not btn then return end
  for _, key in ipairs({ "Left", "Middle", "Right", "LeftSeparator", "RightSeparator" }) do hide(btn[key]) end
  local name = btn:GetName()
  if name then for _, part in ipairs({ "Left", "Middle", "Right" }) do hide(_G[name .. part]) end end
  for _, getter in ipairs({ "GetNormalTexture", "GetPushedTexture", "GetHighlightTexture", "GetDisabledTexture" }) do
    local t = btn[getter] and btn[getter](btn)
    if t then t:SetAlpha(0) end
  end
  Kit:DressButton(btn, variant)
end

function Skin:Close(btn)
  if not btn then return end
  Kit:DressClose(btn)
  Kit:WindowClose(btn, true) -- none to see with a pad: B closes
end

-- the close button of a view that covers a Blizzard window: the window's own
-- close button, dressed and raised over the view at its top-right (x, y).
-- Blizzard's handler closes the window, so the panel manager runs untainted:
-- a close from our code re-placed the other open windows tainted, and in
-- combat the spellbook's OnHide was then blocked hiding the action bars' grids.
-- Callers keep it out of what they hide or make deaf.
function Skin:OwnClose(frame, over, x, y)
  local name = frame:GetName()
  local close = frame.CloseButton or (name and _G[name .. "CloseButton"])
  if not close then -- no button of Blizzard's: ours (closes tainted)
    close = Kit:CloseButton(over, function() if HideUIPanel then HideUIPanel(frame) else frame:Hide() end end)
    close:SetPoint("TOPRIGHT", over, "TOPRIGHT", x or 0, y or 0)
    return Kit:WindowClose(close)
  end
  self:Close(close)
  if close.kitNoCross then return close end
  close:SetAlpha(1)
  close:EnableMouse(true)
  close:SetFrameLevel(over:GetFrameLevel() + 25)
  self:Pin(close, { "TOPRIGHT", over, "TOPRIGHT", x or 0, y or 0 })
  if not close:IsShown() then close:Show() end
  return close
end

-- A button of ours that closes a Blizzard window the way Blizzard's own button
-- does, then runs after(). A secure overlay clicks Blizzard's button, so its
-- handler (HideUIPanel...) runs untainted: from our code, with the Gamepad UI
-- on, HideUIPanel taints the gamepad window manager and gamepad targeting gets
-- blocked (docs/GAMEPAD.md "Taint"). getTarget() returns Blizzard's button; it
-- is looked up each time the button shows (pooled buttons change). Mouse
-- clicks land on the overlay; btn's own OnClick stays for Lua clicks (pad
-- navigation) and when there is nothing to click.
function Skin:SecureCloser(btn, getTarget, after)
  if btn.secureCloser then return btn.secureCloser end
  local o = CreateFrame("Button", nil, btn, "SecureActionButtonTemplate")
  o:SetAllPoints(btn)
  o:SetFrameLevel(btn:GetFrameLevel() + 2)
  o:RegisterForClicks("AnyUp")
  -- act on the release whatever the game's "ActionButtonUseKeyDown" says: with it on, the
  -- template takes an addon's mouse click for a key press and does nothing on the "up"
  o:SetAttribute("useOnKeyDown", false)
  o:SetAttribute("type", "click")
  local function point()
    if InCombatLockdown() then return end
    local target = getTarget()
    o:SetAttribute("clickbutton", target)
    o:EnableMouse(target ~= nil) -- nothing to click: btn takes the click itself
  end
  o:SetScript("OnShow", point)
  o.Repoint = point -- for callers whose target appears later (pooled buttons)
  point()
  o:HookScript("PostClick", function() if after then after() end end)
  for _, script in ipairs({ "OnEnter", "OnLeave" }) do
    o:SetScript(script, function()
      local f = btn:GetScript(script)
      if f then f(btn) end
    end)
  end
  btn.secureCloser = o
  return o
end

-- the window: portrait, art, corners off; our panel, title, close
function Skin:Window(frame, opts)
  if not frame or frame.skinWindow then return end
  frame.skinWindow = true
  opts = opts or {}
  self:Strip(frame)
  for _, key in ipairs({ "NineSlice", "Bg", "Background", "Inset", "PortraitContainer", "TopTileStreaks",
    "portrait", "TitleBg", "TopLeftCorner", "TopRightCorner", "TopBorder" }) do
    hide(frame[key])
  end
  local name = frame:GetName()
  if name then
    for _, suffix in ipairs({ "Inset", "Portrait", "PortraitFrame", "Bg", "TitleBg", "TopTileStreaks" }) do
      hide(_G[name .. suffix])
    end
  end
  if frame.Inset then self:Strip(frame.Inset); hide(frame.Inset.NineSlice); hide(frame.Inset.Bg) end
  -- our panel sits behind, so Blizzard's own frame stays untouched
  local panel = CreateFrame("Frame", nil, frame, "BackdropTemplate")
  panel:SetPoint("TOPLEFT", opts.left or 0, opts.top or 0)
  panel:SetPoint("BOTTOMRIGHT", opts.right or 0, opts.bottom or 0)
  panel:SetFrameLevel(math.max(0, frame:GetFrameLevel() - 1))
  Kit:Panel(panel)
  frame.skinPanel = panel
  -- the title row: title on the left, close centred in the row on the right,
  -- a divider under it (titleHeight 0: no row, e.g. the NPC model)
  local th = opts.titleHeight or Skin.TITLE_H
  frame.skinTitleHeight = th
  if th > 0 then
    local line = Kit:Divider(panel)
    line:SetPoint("TOPLEFT", 0, -th)
    line:SetPoint("TOPRIGHT", 0, -th)
  end
  local title = frame.TitleContainer and frame.TitleContainer.TitleText or (name and _G[name .. "TitleText"])
  if title and th > 0 then
    self:Text(title, "title")
    title:SetJustifyH("LEFT")
    self:Pin(title, { "LEFT", frame, "TOPLEFT", 14, -th / 2 }, { "RIGHT", frame, "TOPRIGHT", -40, -th / 2 })
  end
  local close = frame.CloseButton or (name and _G[name .. "CloseButton"])
  if close then
    self:Close(close)
    local inset = (th - 24) / 2
    self:Pin(close, { "TOPRIGHT", frame, "TOPRIGHT", -inset, -inset })
  end
  return panel
end

Skin.TITLE_H = 32
Skin.TAB_X = 10 -- the first window tab's left
Skin.FOOTER_H = 44
Skin.PAD = 14

-- place a region and keep it there when Blizzard re-anchors it later
-- points: { point, relativeTo, relativePoint, x, y }, ...
function Skin:Pin(region, ...)
  if not region then return end
  region.skinPins = { ... }
  local function apply(r)
    if r.skinPinning then return end
    -- a window holding secure buttons can't be re-anchored in combat
    if InCombatLockdown() and r.IsProtected and r:IsProtected() then return end
    r.skinPinning = true
    r:ClearAllPoints()
    for _, p in ipairs(r.skinPins) do r:SetPoint(unpack(p)) end
    r.skinPinning = nil
  end
  apply(region)
  if not region.skinPinHooked then
    region.skinPinHooked = true
    hooksecurefunc(region, "SetPoint", apply)
  end
end

-- a footer row: divider on top, buttons right-aligned (primary rightmost)
-- right: buttons from the right edge inward; left: from the left edge
function Skin:Footer(frame, right, left)
  if not frame then return end
  local panel = frame.skinPanel or frame
  if not frame.skinFooterLine then
    local line = Kit:Divider(panel)
    line:SetPoint("BOTTOMLEFT", 0, self.FOOTER_H)
    line:SetPoint("BOTTOMRIGHT", 0, self.FOOTER_H)
    frame.skinFooterLine = line
  end
  local y = (self.FOOTER_H - Kit.BUTTON_H) / 2
  local function size(b)
    local fs = b.GetFontString and b:GetFontString()
    local w = fs and ns.Compat.Plain(fs:GetStringWidth()) or 60
    b:SetSize(math.max(84, w + 32), Kit.BUTTON_H)
  end
  local prev
  for _, b in ipairs(right or {}) do
    if b then
      size(b)
      if prev then self:Pin(b, { "RIGHT", prev, "LEFT", -8, 0 })
      else self:Pin(b, { "BOTTOMRIGHT", frame, "BOTTOMRIGHT", -12, y }) end
      prev = b
    end
  end
  prev = nil
  for _, b in ipairs(left or {}) do
    if b then
      size(b)
      if prev then self:Pin(b, { "LEFT", prev, "RIGHT", 8, 0 })
      else self:Pin(b, { "BOTTOMLEFT", frame, "BOTTOMLEFT", 12, y }) end
      prev = b
    end
  end
end

-- reward / required item buttons: square icon, quality line, a row behind
function Skin:ItemButton(b)
  if not b or b.skinItem then return end
  b.skinItem = true
  hide(b.NameFrame)
  hide(b.IconBorder)
  local name = b:GetName()
  if name then hide(_G[name .. "NameFrame"]) end
  local icon = b.Icon or b.icon or (name and _G[name .. "IconTexture"])
  if icon then icon:SetTexCoord(0.08, 0.92, 0.08, 0.92) end
  local bg = b:CreateTexture(nil, "BACKGROUND", nil, -1)
  if icon then
    bg:SetPoint("TOPLEFT", icon, "TOPLEFT", -4, 4)
    bg:SetPoint("BOTTOM", icon, "BOTTOM", 0, -4)
  else
    bg:SetPoint("TOPLEFT"); bg:SetPoint("BOTTOM")
  end
  bg:SetPoint("RIGHT", b, "RIGHT", 0, 0)
  Theme:Paint(bg, function(t) t:SetColorTexture(Theme:Color("row")) end)
  b.skinBg = bg
  if icon then
    local q = b:CreateTexture(nil, "OVERLAY")
    q:SetHeight(2)
    q:SetPoint("BOTTOMLEFT", icon, "BOTTOMLEFT")
    q:SetPoint("BOTTOMRIGHT", icon, "BOTTOMRIGHT")
    q:Hide()
    b.skinQuality = q
  end
  -- chosen: an outline in the primary colour
  local sel = Kit.Outline(b)
  for i, t in ipairs(sel.parts) do
    t:ClearAllPoints()
    if i == 1 then t:SetPoint("TOPLEFT", bg); t:SetPoint("TOPRIGHT", bg)
    elseif i == 2 then t:SetPoint("BOTTOMLEFT", bg); t:SetPoint("BOTTOMRIGHT", bg)
    elseif i == 3 then t:SetPoint("TOPLEFT", bg); t:SetPoint("BOTTOMLEFT", bg)
    else t:SetPoint("TOPRIGHT", bg); t:SetPoint("BOTTOMRIGHT", bg) end
  end
  Theme:Paint(sel, function(o) for _, t in ipairs(o.parts) do t:SetColorTexture(Theme:Color("primary")) end end)
  sel:Hide()
  b.skinSelected = sel
  if b.Name then self:Text(b.Name, "label") end
  if b.Count then b.Count:SetFont(Theme:Font("semibold"), 10, "OUTLINE") end
end

local function itemName(b)
  local name = b:GetName()
  return b.Name or (name and _G[name .. "Name"])
end

-- an item button's rarity: the quality line under the icon and the name in
-- its quality colour (common and below keep the label colour). Call after
-- Blizzard fills the button; no link (or a secret one) clears it.
function Skin:ItemQuality(b, link)
  if not b then return end
  self:ItemButton(b)
  local quality
  if link and not ns.Compat.IsSecret(link) then
    quality = select(3, C_Item.GetItemInfo(link))
  end
  if b.skinQuality then Kit:SetQuality(b.skinQuality, quality) end
  local fs = itemName(b)
  if not fs then return end
  local r, g, bl
  if quality and quality >= 1 then r, g, bl = Kit.QualityRGB(quality) end
  if not r and fs.skinRole then r, g, bl = Theme:Color(fs.skinRole[3]) end
  if r then
    fs.skinColoring = true
    fs:SetTextColor(r, g, bl)
    fs.skinColoring = nil
  end
end

-- a quest's reward buttons (the quest window, the quest log, the map's quest
-- details): every shown one skinned, items with their rarity
function Skin:QuestRewards(rf)
  if not rf or not rf.RewardButtons then return end
  local fromLog = QuestInfoFrame and QuestInfoFrame.questLog
  for _, b in ipairs(rf.RewardButtons) do
    if b:IsShown() then
      local link
      if b.objectType == "item" then
        local getLink = fromLog and GetQuestLogItemLink or GetQuestItemLink
        link = getLink and getLink(b.type, b:GetID())
      end
      self:ItemQuality(b, link)
    end
  end
end

-- modern scroll bars (ScrollBar / MinimalScrollBar / WowTrimScrollBar):
-- arrows and track art off, a thin thumb in our colours
function Skin:ScrollBar(bar)
  if not bar or bar.skinScroll then return end
  bar.skinScroll = true
  for _, key in ipairs({ "Back", "Forward", "ScrollUpButton", "ScrollDownButton" }) do
    local b = bar[key]
    if b then b:SetAlpha(0); if b.EnableMouse then b:EnableMouse(false) end end
  end
  local track = bar.Track
  if track then
    self:Strip(track)
    for _, key in ipairs({ "Begin", "End", "Middle" }) do hide(track[key]) end
    local thumb = track.Thumb
    if thumb then
      self:Strip(thumb)
      for _, key in ipairs({ "Begin", "End", "Middle", "upBegin", "upEnd", "upMiddle", "overBegin", "overEnd", "overMiddle" }) do hide(thumb[key]) end
      local t = thumb:CreateTexture(nil, "OVERLAY")
      t:SetPoint("TOP", 0, -2)
      t:SetPoint("BOTTOM", 0, 2)
      t:SetWidth(4)
      Theme:Paint(t, function(x) x:SetColorTexture(Theme:Color("selected")) end)
      thumb:HookScript("OnEnter", function() t:SetWidth(6); t:SetColorTexture(Theme:Color("textSecondary")) end)
      thumb:HookScript("OnLeave", function() t:SetWidth(4); t:SetColorTexture(Theme:Color("selected")) end)
    end
  end
  -- old UIPanelScrollFrame bars
  local name = bar:GetName()
  if name then
    for _, suffix in ipairs({ "ScrollUpButton", "ScrollDownButton", "Top", "Bottom", "Middle", "Track" }) do
      hide(_G[name .. suffix])
    end
    local thumb = bar.ThumbTexture or _G[name .. "ThumbTexture"]
    if thumb then
      thumb:SetTexture(Theme.media.flat)
      thumb:SetWidth(4)
      Theme:Paint(thumb, function(x) x:SetVertexColor(Theme:Color("selected")) end)
    end
  end
end

-- Blizzard's tabs (PanelTabButtonTemplate) as kit tabs: plain text, a 2 px
-- underline in the primary colour on the selected one, brighter on hover.
-- selected = owner.selectedTab. Painted on every way the selection can
-- change (click, PanelTemplates_*), in the same frame, so no flicker.
local function paintTab(t)
  local on = t.skinOwner and t.skinOwner.selectedTab == t:GetID()
  local text = t.skinText
  if text then
    text:SetTextColor(Theme:Color(on and "text" or (t.skinHover and "text" or "textSecondary")))
  end
  t.skinLine:SetShown(on and true or false)
  t.skinLine:SetColorTexture(Theme:Color("tabLine"))
  t.skinHoverBg:SetShown(t.skinHover and not on or false)
end

function Skin:Tab(tab, owner)
  if not tab or tab.skinTab then return end
  tab.skinTab = true
  tab.skinOwner = owner
  self:Strip(tab)
  for _, key in ipairs({ "Left", "Middle", "Right", "LeftActive", "MiddleActive", "RightActive",
    "LeftHighlight", "MiddleHighlight", "RightHighlight", "LeftDisabled", "MiddleDisabled", "RightDisabled" }) do
    hide(tab[key])
  end
  local name = tab:GetName()
  if name then
    for _, part in ipairs({ "Left", "Middle", "Right", "LeftDisabled", "MiddleDisabled", "RightDisabled" }) do hide(_G[name .. part]) end
  end
  local hl = tab.GetHighlightTexture and tab:GetHighlightTexture()
  if hl then hl:SetAlpha(0) end
  tab.skinHoverBg = tab:CreateTexture(nil, "BACKGROUND")
  tab.skinHoverBg:SetPoint("TOPLEFT", 2, -2)
  tab.skinHoverBg:SetPoint("BOTTOMRIGHT", -2, 2)
  tab.skinHoverBg:SetColorTexture(1, 1, 1, 0.04)
  tab.skinHoverBg:Hide()
  tab.skinLine = tab:CreateTexture(nil, "OVERLAY")
  tab.skinLine:SetHeight(2)
  tab.skinLine:SetPoint("BOTTOMLEFT", 8, 0)
  tab.skinLine:SetPoint("BOTTOMRIGHT", -8, 0)
  local text = tab.Text or (tab.GetFontString and tab:GetFontString())
  tab.skinText = text
  if text then
    text:SetFont(Theme:Font("semibold"), Theme:TextSize(12), "")
    text:SetShadowOffset(0, 0)
    -- Blizzard nudges the text down on the selected tab: keep it still
    hooksecurefunc(text, "SetPoint", function(fs)
      if fs.skinPinning then return end
      fs.skinPinning = true
      fs:ClearAllPoints()
      fs:SetPoint("CENTER", tab, "CENTER", 0, 1)
      fs.skinPinning = nil
    end)
    text:SetPoint("CENTER")
  end
  Theme:Paint(tab, paintTab)
  tab:HookScript("OnEnter", function(t) t.skinHover = true; paintTab(t) end)
  tab:HookScript("OnLeave", function(t) t.skinHover = false; paintTab(t) end)
  tab:HookScript("OnClick", function() Skin:PaintTabs(owner) end)
  tab:HookScript("OnShow", paintTab)
  owner.skinTabs = owner.skinTabs or {}
  table.insert(owner.skinTabs, tab)
  if not Skin.tabsHooked then
    Skin.tabsHooked = true
    for _, fn in ipairs({ "PanelTemplates_UpdateTabs", "PanelTemplates_SetTab", "PanelTemplates_SelectTab", "PanelTemplates_DeselectTab" }) do
      if _G[fn] then
        hooksecurefunc(fn, function(frame)
          local o = frame and (frame.skinTabs and frame or (frame.skinOwner))
          if o then Skin:PaintTabs(o) end
        end)
      end
    end
  end
end

function Skin:PaintTabs(owner)
  for _, t in ipairs(owner and owner.skinTabs or {}) do ns:SafeCall("Skin:tab", paintTab, t) end
end

-- tabs moved under the title row, left to right, sized to their text
function Skin:TabsTop(owner, tabs)
  local prev
  for _, tab in ipairs(tabs) do
    if tab then
      local text = tab.skinText
      local w = text and (ns.Compat.Plain(text:GetStringWidth()) or 60) + 28 or 90
      tab:SetSize(w, 28)
      hooksecurefunc(tab, "SetWidth", function(t) if not t.skinSizing then t.skinSizing = true; t:SetSize(w, 28); t.skinSizing = nil end end)
      if prev then self:Pin(tab, { "LEFT", prev, "RIGHT", 2, 0 })
      else
        self:Pin(tab, { "TOPLEFT", owner, "TOPLEFT", self.TAB_X, -(self.TITLE_H + 2) })
      end
      prev = tab
    end
  end
  -- a divider under the tab row
  local panel = owner.skinPanel or owner
  if not owner.skinTabLine then
    local line = Kit:Divider(panel)
    line:SetPoint("TOPLEFT", owner, "TOPLEFT", 0, -(self.TITLE_H + 30))
    line:SetPoint("TOPRIGHT", owner, "TOPRIGHT", 0, -(self.TITLE_H + 30))
    owner.skinTabLine = line
  end
end

-- an input box: Blizzard's three-part art off, a flat raised square
function Skin:EditBox(box)
  if not box or box.skinBox then return end
  box.skinBox = true
  for _, key in ipairs({ "Left", "Middle", "Right", "Mid" }) do hide(box[key]) end
  local name = box:GetName()
  if name then for _, part in ipairs({ "Left", "Middle", "Right", "Mid" }) do hide(_G[name .. part]) end end
  local bg = box:CreateTexture(nil, "BACKGROUND")
  bg:SetPoint("TOPLEFT", -4, 0)
  bg:SetPoint("BOTTOMRIGHT", 0, 0)
  Theme:Paint(bg, function(t) t:SetColorTexture(Theme:Color("raised")) end)
  if box.SetFont then box:SetFont(Theme:Font("medium"), Theme:TextSize(12), "") end
  if box.SetTextColor then box:SetTextColor(Theme:Color("text")) end
end

function Skin:Check(cb, size)
  if cb then Kit:DressCheck(cb, size) end
end

function Skin:Square(btn, icon)
  if btn then Kit:DressSquare(btn, icon) end
end

-- a Blizzard dropdown button: new style (WowStyle1DropdownTemplate: .Text,
-- .Arrow, .Background) or old (UIDropDownMenuTemplate: Left / Middle /
-- Right, .Button, .Text); its list is Blizzard's, skinned in Skins/Common
function Skin:Dropdown(dd)
  if not dd or dd.skinDrop then return end
  dd.skinDrop = true
  self:Strip(dd)
  for _, key in ipairs({ "Left", "Middle", "Right", "Background", "Arrow", "TabHighlight" }) do hide(dd[key]) end
  local name = dd:GetName()
  if name then for _, part in ipairs({ "Left", "Middle", "Right" }) do hide(_G[name .. part]) end end
  local text = dd.Text or (name and _G[name .. "Text"])
  local target = dd
  -- old style: the clickable part is a child button; paint the whole field
  if dd.Button and not dd.Text then target = dd end
  if dd.Button then
    for _, getter in ipairs({ "GetNormalTexture", "GetPushedTexture", "GetHighlightTexture", "GetDisabledTexture" }) do
      local t = dd.Button[getter] and dd.Button[getter](dd.Button)
      if t then t:SetAlpha(0) end
    end
  end
  Kit:DressDropdown(target, text)
  if dd.Button then
    dd.Button:HookScript("OnEnter", function() target.kitHover = true; Theme.painters[target](target) end)
    dd.Button:HookScript("OnLeave", function() target.kitHover = false; Theme.painters[target](target) end)
  end
end

--------------------------------------------------------------------------
-- Movable Blizzard windows: a window mover (saved spot, default point; not
-- in Edit Mode, see Movers) and dragging by the title row; the module's
-- settings page has the reset too. The window hangs from the box's top-left
-- (so a window that grows, like the quest window, grows downward) and stays
-- there when Blizzard re-places its panels. Right-click the title row: back
-- to the default spot. Looks and layout only: these windows aren't
-- protected frames.
--------------------------------------------------------------------------

-- A window in the window row instead (ns.Windows, docs/WINDOWS.md): fixed,
-- beside the others, never dragged. kind: "menu" or "npc".
function Skin:InRow(frame, kind)
  if not frame then return end
  local slot = ns.Windows:Add(frame, kind)
  self:Pin(frame, { "TOPLEFT", slot, "TOPLEFT", 0, 0 })
  return slot
end

function Skin:Movable(frame, key, label, point)
  if not frame or frame.skinMover then return frame and frame.skinMover end
  local mover = ns.Movers:Register(frame, key, label, point, { window = true })
  frame.skinMover = mover
  self:Pin(frame, { "TOPLEFT", mover, "TOPLEFT", 0, 0 })

  local handle = CreateFrame("Button", nil, frame)
  handle:SetPoint("TOPLEFT", 0, 0)
  handle:SetPoint("TOPRIGHT", -64, 0) -- leave the close / title-row buttons
  handle:SetHeight(self.TITLE_H)
  handle:SetFrameLevel(frame:GetFrameLevel() + 20)
  handle:RegisterForClicks("RightButtonUp")
  handle:RegisterForDrag("LeftButton")
  -- follow the cursor ourselves (the box is hidden outside Edit Mode)
  handle:SetScript("OnDragStart", function()
    local scale = mover:GetEffectiveScale()
    local cx, cy = GetCursorPosition()
    -- the window's own corner (the box may be hidden, with no rect)
    local k = frame:GetEffectiveScale() / scale
    local l, t = frame:GetLeft(), frame:GetTop()
    handle.drag = { x = cx / scale, y = cy / scale, left = l and l * k, top = t and t * k }
  end)
  handle:SetScript("OnUpdate", function()
    local d = handle.drag
    if not d or not d.left then return end
    local scale = mover:GetEffectiveScale()
    local cx, cy = GetCursorPosition()
    mover:ClearAllPoints()
    mover:SetPoint("TOPLEFT", UIParent, "BOTTOMLEFT", d.left + cx / scale - d.x, d.top + cy / scale - d.y)
  end)
  handle:SetScript("OnDragStop", function()
    local d = handle.drag
    handle.drag = nil
    if not d or not d.left then return end
    local scale = mover:GetEffectiveScale()
    local cx, cy = GetCursorPosition()
    ns.Movers:SetPosition(key, { "TOPLEFT", "BOTTOMLEFT",
      math.floor(d.left + cx / scale - d.x + 0.5), math.floor(d.top + cy / scale - d.y + 0.5) })
  end)
  handle:SetScript("OnClick", function() ns.Movers:ResetPosition(key) end)
  handle:SetScript("OnEnter", function(h)
    ns.Hint:Show(h, label, "Drag to move · Right-click: back to the default spot")
  end)
  handle:SetScript("OnLeave", function(h) ns.Hint:Hide(h) end)
  frame.skinHandle = handle
  return mover
end
