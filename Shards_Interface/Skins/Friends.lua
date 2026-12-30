local ns = Shards -- the core's namespace (this file is part of a load-on-demand pack)

-- The friends window (SocialUIFrame, Blizzard_SocialUI) in the Shards look, with
-- all its tabs (friends, recent allies, quick join, friend requests, recruit a
-- friend, raid), the panels that open beside it (ignore list, broadcast, raid
-- info) and the dialogs that belong to it (add a friend, friends of friends).
--
-- Over it FriendsWindow.lua draws the title, the tabs and the pages for friends, recent allies and
-- requests; what is seen of this file are the other pages, the side panels and the dialogs.
--
-- Looks only: every list, button, menu and key stays Blizzard's, so the mouse
-- and the gamepad work as they do without the skin. What moves: the Battle.net
-- row starts at the left edge, into the room the portrait leaves; its fields,
-- the search and the filter have one height; a card's text is in its middle,
-- with the status dot before the name.
--
-- What leads the eye: who is online has a plate, who isn't is text on the
-- window; the main colour is only on what can be done or is open (invite, the
-- main button, the open side tab).
--
-- Most art is recoloured in place (flat): Blizzard shows and hides it for each
-- state (hover, pressed, selected, dragged), and so our look follows without
-- code of its own. Text sizes and colours are Blizzard's: the sizes follow the
-- game's text size, the colours say who plays what (only its dim greys are ours:
-- too dark to read). The typeface comes from Skins/Common.lua.
-- hooksecurefunc and callbacks only, no Blizzard function replaced.

local Theme, Kit, Skin = ns.Theme, ns.Kit, ns.Skin
local Skins = ns:GetModule("Skins") -- Blizzard Windows (Skins.lua): registers these when enabled
local ICONS = Kit.ICONS
local hide = Skin.Hide

local BAR_X, BAR_Y = 15, -4 -- the Battle.net row: its left, and its middle in Blizzard's bar
local BAR_RIGHT = -13.5 -- its right: level with the filter under it
local FIELD_H = 28 -- the fields of the two top rows
local FIELD_GAP = 8

--------------------------------------------------------------------------
-- Helpers
--------------------------------------------------------------------------

-- a texture of Blizzard's as a flat fill in a theme colour, where it is
local function flat(tex, key, alpha)
  if not tex then return end
  tex:SetBlendMode("BLEND")
  Theme:Paint(tex, function(t)
    local r, g, b, a = Theme:Color(key)
    t:SetColorTexture(r, g, b, alpha or a)
  end)
end

-- a button drawn by its state textures
local function states(b, normal, pushed)
  if not b then return end
  flat(b:GetNormalTexture(), normal or "raised")
  flat(b:GetPushedTexture(), pushed or "selected")
  flat(b:GetHighlightTexture(), "divider")
end

-- a text button as a kit button, its text still following the game's text size
local function button(b, variant)
  if not b then return end
  hide(b.Center) -- the middle of the three-part red art
  Skin:Button(b, variant)
  -- the highlight stays, as a light fill: the gamepad's focus is this highlight locked on
  local hl = b:GetHighlightTexture()
  if hl then hl:ClearAllPoints(); hl:SetAllPoints(b); hl:SetAlpha(1); flat(hl, "divider") end
  local fs, object = b:GetFontString(), b:GetNormalFontObject()
  if fs and object then
    fs:SetFontObject(object)
    Theme.painters[b](b) -- the font object brought its colour along
  end
end

-- our panel behind a frame. parent: where it hangs (a dialog that sizes itself
-- to its children must not count it: there it hangs from the border)
local function panel(frame, parent)
  local p = CreateFrame("Frame", nil, parent or frame, "BackdropTemplate")
  p:SetAllPoints(frame)
  p:SetFrameLevel(math.max(0, frame:GetFrameLevel() - 1))
  Kit:Panel(p)
end

-- a dialog: its metal border off
local function dialog(frame)
  Skin:Strip(frame.Border)
  panel(frame, frame.Border)
end

-- a corner cross of a side panel or a dialog, still there for whoever used it
-- (Skin:Close would take it away from a gamepad)
local function cross(frame, inset)
  local b = frame.CloseButton
  if not b then return end
  Kit:DressClose(b)
  Skin:Pin(b, { "TOPRIGHT", frame, "TOPRIGHT", -inset, -inset })
end

--------------------------------------------------------------------------
-- Lists: headers, cards, plain rows
--------------------------------------------------------------------------

local function hex(key)
  local r, g, b = Theme:Color(key)
  return ("|cff%02x%02x%02x"):format(r * 255 + 0.5, g * 255 + 0.5, b * 255 + 0.5)
end

-- "Friends List 2/33": how many are online in green, the total quiet
local function headerText(h, text)
  if type(text) ~= "string" or ns.Compat.IsSecret(text) then return end
  local name, online, total = text:match("^(.-)%s*(%d+)%s*/%s*(%d+)%s*$")
  if not name then return end
  h.ButtonText:SetText(("%s  %s%s|r%s/%s|r"):format(name, hex(online == "0" and "textMuted" or "success"), online,
    hex("textMuted"), total))
end

-- a section's title, not another card: bright text on the window and a thin line
local function dressHeader(h)
  h:GetNormalTexture():SetAlpha(0)
  flat(h:GetHighlightTexture(), "divider")
  h:GetHighlightTexture():SetAlpha(1)
  local line = h:CreateTexture(nil, "ARTWORK")
  line:SetPoint("BOTTOMLEFT")
  line:SetPoint("BOTTOMRIGHT")
  line:SetHeight(1)
  flat(line, "divider")
  if h.ButtonText and h.CheckHighlightTitle then
    local function bright() h.ButtonText:SetTextColor(Theme:Color("text")) end
    hooksecurefunc(h, "CheckHighlightTitle", bright)
    hooksecurefunc(h, "SetText", headerText)
    bright()
  end
  -- Blizzard's + / -: our chevron, down when open, right when collapsed
  local cb = h.CollapseButton
  hide(cb.Icon)
  hide(cb:GetHighlightTexture())
  local icon = cb:CreateTexture(nil, "OVERLAY")
  icon:SetTexture(ICONS .. "chevron")
  icon:SetSize(12, 12)
  icon:SetPoint("CENTER")
  Theme:Paint(icon, function(t) t:SetVertexColor(Theme:Color("textSecondary")) end)
  hooksecurefunc(cb, "UpdateCollapsedState", function(b, collapsed)
    icon:SetRotation(collapsed and math.pi / 2 or 0)
    hide(b:GetHighlightTexture())
  end)
end

-- Blizzard's two dim greys, readable on our dark. Not the friend's name: a real
-- name is a protected string, left alone.
local TONED = { "Name", "Level", "Class", "MostRecentInteraction", "Location", "FriendType" }
local function toneText(c)
  for _, key in ipairs(TONED) do
    local fs = c[key]
    local text = fs and fs:GetText()
    if text and not ns.Compat.IsSecret(text) then
      local code = text:sub(1, 10):lower()
      local tone = code == "|c" .. DARKGRAY_COLOR:GenerateHexColor():lower() and "textMuted"
        or code == "|c" .. FRIENDS_GRAY_COLOR:GenerateHexColor():lower() and "textSecondary"
      if tone then fs:SetText(hex(tone) .. text:sub(11)) end
    end
  end
end

-- Blizzard has measured the text for a wider place (its dot hangs on the
-- corner): what no longer fits comes off the class first, then off the name
local function narrow(c, width, expanded)
  local state = c.StateDisplay
  local stateW = state and state:GetWidth() or 0
  if stateW > 0 then stateW = stateW + 3 end
  local first = c.FriendName or (expanded and c.Name)
  if first then first:SetWidth(math.min(first:GetWidth(), math.max(width - stateW, 1))) end
  if expanded or not c.Class or not c.Name:IsShown() then return end

  local own = not c.FriendName -- recent allies: the class has a width, and the icons follow it
  local classW = own and c.Class:GetWidth() or math.min(c.Class:GetUnboundedStringWidth(), 30)
  local over = c.Name:GetWidth() + c.Level:GetWidth() + classW + 2 * (c.interStringTextSpacing or 6)
    + (own and stateW or 0) - width
  if over <= 0 then return end
  if own then
    local cut = math.min(over, math.max(classW - 30, 0))
    c.Class:SetWidth(math.max(classW - cut, 1))
    over = over - cut
  end
  c.Name:SetWidth(math.max(c.Name:GetWidth() - over, 1))
end

-- After each of Blizzard's layouts: the lines there are, in the middle of the
-- card; the status dot in a column of its own, level with the name
local LINES = { "RequestTimestamp", "FriendName", "Name", "Level", "MostRecentInteraction", "FriendType", "Location" }
local function layCard(c)
  local holder, dot = c.TextHolder, c.PresenceHolder
  if not holder then return end
  local expanded = c.ShouldUseExpandedLayout and c:ShouldUseExpandedLayout() or false
  local gap = TextSizeManager:GetScaledValue(c.lineSpacing or 4)
  local y, block = 0, 0
  for _, key in ipairs(LINES) do
    local fs = c[key]
    if fs and fs:IsShown() and (key ~= "Level" or expanded) then -- (else on the name's line)
      local text = fs:GetText()
      if ns.Compat.IsSecret(text) then return end
      y = y + fs:GetHeight()
      if text and text ~= "" then block = y end
      y = y + gap
    end
  end

  local k = dot and dot:GetWidth() / 19 or 1 -- the dot grows with the text
  local before = holder:GetWidth()
  -- (only this one of its points: right and bottom stay where Blizzard has them)
  holder:SetPoint("TOPLEFT", c, "LEFT", dot and 26 * k or 12, math.floor(block / 2 + 0.5))
  if not dot then return end
  local width = holder:GetWidth()
  if width < before then narrow(c, width, expanded) end
  dot:ClearAllPoints()
  dot:SetPoint("CENTER", c.FriendName or c.Name, "LEFT", -12 * k, 0)
end

-- the invite button: in the main colour when it works, only a dim icon when not
local function dressInvite(b)
  if not b then return end
  states(b, "primary", "primaryHover")
  local function show()
    local on = b:IsEnabled()
    b:GetNormalTexture():SetAlpha(on and 1 or 0)
    b.ActionIcon:SetAlpha(on and 1 or 0.45)
  end
  b:HookScript("OnEnable", show)
  b:HookScript("OnDisable", show)
  show()
end

-- Blizzard picks the card's art each time it fills one; offline has no plate,
-- a thin line under it instead
local function dressCard(c)
  local bg = c.Background
  local line = c:CreateTexture(nil, "BORDER")
  line:SetPoint("BOTTOMLEFT", c.PresenceHolder and 26 or 12, 0)
  line:SetPoint("BOTTOMRIGHT")
  line:SetHeight(1)
  flat(line, "row")
  local function paint(t, atlas)
    if atlas then t.skinOffline = atlas == "friends-card-disabled" end
    local r, g, b = Theme:Color("raised")
    t:SetColorTexture(r, g, b, t.skinOffline and 0 or 1)
    line:SetShown(t.skinOffline)
  end
  bg.skinOffline = bg:GetAtlas() == "friends-card-disabled"
  hooksecurefunc(bg, "SetAtlas", paint)
  Theme:Paint(bg, function(t) paint(t) end)

  flat(c:GetHighlightTexture(), "divider")
  flat(c.Highlight, "divider") -- a quick join group has its own two
  flat(c.Selected, "divider")

  -- the chosen card (its highlight stays on): a white line on its left edge
  local mark = c:CreateTexture(nil, "ARTWORK", nil, 7)
  mark:SetWidth(2)
  mark:SetPoint("TOPLEFT")
  mark:SetPoint("BOTTOMLEFT")
  mark:Hide()
  flat(mark, "focus")
  hooksecurefunc(c, "SetHighlightLocked", function(_, locked) mark:SetShown(locked and true or false) end)

  if c.InitializeCardDisplayText then
    hooksecurefunc(c, "InitializeCardDisplayText", function(x) ns:SafeCall("Skin:friends", toneText, x) end)
  end
  if c.LayoutScaledContent then
    hooksecurefunc(c, "LayoutScaledContent", function(x) ns:SafeCall("Skin:friends", layCard, x) end)
  end

  dressInvite(c.PartyButton)
  states(c.RAFSummonButton, "selected", "raisedHover")
  states(c.AcceptButton, "primary", "primaryHover")
  local decline = c.DeclineButton
  if decline then
    for _, t in ipairs({ decline:GetNormalTexture(), decline:GetHighlightTexture() }) do
      t:SetTexture(ICONS .. "close")
      t:SetTexCoord(0, 1, 0, 1)
      Theme:Paint(t, function(x) x:SetVertexColor(Theme:Color("danger")) end)
    end
  end
end

local function dressRow(f)
  if f.skinRow then return end
  f.skinRow = true
  f.padClip = true -- the gamepad's focus marker stays inside the list
  for _, key in ipairs({ "PartyButton", "RAFSummonButton", "AcceptButton", "DeclineButton" }) do
    if f[key] then f[key].padClip = true end
  end
  if f.CollapseButton then dressHeader(f)
  elseif f.Background then dressCard(f)
  elseif f.GetHighlightTexture then flat(f:GetHighlightTexture(), "divider") end
end

-- every row a list makes: before Blizzard fills it, so the hooks above see it
local OWNER = {}
local function list(box, bar)
  Skin:ScrollBar(bar)
  local function dress(frame) ns:SafeCall("Skin:friends", dressRow, frame) end
  box:ForEachFrame(dress)
  ScrollUtil.AddAcquiredFrameCallback(box, function(_, frame) dress(frame) end, OWNER)
end

--------------------------------------------------------------------------
-- The window
--------------------------------------------------------------------------

local function dressBar(bar)
  hide(bar.Background)
  local row = bar.ControlsContainer
  row:ClearAllPoints()
  row:SetPoint("LEFT", 0, BAR_Y)
  row:SetPoint("RIGHT", 0, BAR_Y)
  local status = row.OnlineStatusDropdown
  status:ClearAllPoints()
  status:SetPoint("LEFT", BAR_X, 0)
  status:SetHeight(FIELD_H)
  Skin:Dropdown(status)
  -- its icon in the middle of the new height; past the right edge as Blizzard
  -- has it: a cut text would show the icon's code instead
  status.Text:ClearAllPoints()
  status.Text:SetPoint("LEFT", 8, 0)
  status.Text:SetPoint("RIGHT", 40, 0)
  row.BattleNetBackground:SetHeight(FIELD_H)
  flat(row.BattleNetBackground, "panel")
  local menu = row.BattleNetMenuButton
  menu:SetSize(FIELD_H, FIELD_H)
  menu:ClearAllPoints()
  menu:SetPoint("RIGHT", BAR_RIGHT, 0)
  states(menu)
  menu.Icon:SetDesaturated(true)
  Theme:Paint(menu.Icon, function(t) t:SetVertexColor(Theme:Color("text")) end)
end

local function paintTab(tab)
  local open = tab.SelectedTexture:IsShown()
  tab.Background:SetColorTexture(Theme:Color(open and "primary" or "surface"))
  tab.Icon:SetAlpha(open and 1 or 0.75)
end

-- a side tab: a flat square with Blizzard's icon, the open one in the main colour
local function dressTab(tab)
  if tab.skinTab then return end
  tab.skinTab = true
  local bg = tab.Background
  -- the art is empty on its right, by twice what the icon sits off centre
  local x = tab:GetIconAnchorOffsetsForTabArt()
  bg:ClearAllPoints()
  bg:SetPoint("TOPLEFT")
  bg:SetPoint("BOTTOMRIGHT", 2 * x, 0)
  for _, t in ipairs({ tab.TabGlow, tab.HighlightTexture }) do
    t:ClearAllPoints()
    t:SetAllPoints(bg)
  end
  flat(tab.TabGlow, "warning", 0.35) -- its pulse is Blizzard's
  flat(tab.HighlightTexture, "divider")
  hide(tab.SelectedTexture)
  hooksecurefunc(tab, "SetChecked", paintTab)
  Theme:Paint(tab, paintTab)
end

local function dressTabs(f)
  for tab in f:EnumerateTabs() do dressTab(tab) end
end

-- Search and filter at one height. Blizzard gives each its own again when the
-- game's text size changes.
local function dressFields(search, filter)
  local function fit()
    local h = TextSizeManager:GetScaledValueWeighted(FIELD_H, filter)
    search:SetHeight(h)
    filter:SetHeight(h)
  end
  hooksecurefunc(search, "OnTextScaleUpdated", fit)
  hooksecurefunc(filter, "OnTextScaleUpdated", fit)
  fit()
  search:SetPoint("RIGHT", filter, "LEFT", -FIELD_GAP, 0)

  flat(search.Background, "raised")
  search.searchIcon:SetAtlas("common-search-magnifyingglass")
  search.searchIcon:SetSize(12, 12)
  search.searchIcon:SetPoint("LEFT", 7, 0)
  Theme:Paint(search.searchIcon, function(t) t:SetVertexColor(Theme:Color("textSecondary")) end)
  Theme:Paint(search.Instructions, function(fs) fs:SetTextColor(Theme:Color("textMuted")) end)
  Skin:Dropdown(filter)
  filter.Text:SetFontObject(filter.baseFontObject) -- (as button)
  Theme.painters[filter](filter)
end

-- a tab's page: search and filter on top, the list, the button under it
local function dressPage(page)
  if not page then return end
  for _, line in ipairs({ page.TopDivider, page.BottomDivider }) do
    line:SetHeight(1)
    flat(line, "divider")
  end
  dressFields(page.FilterBar.SearchBar, page.FilterBar.SearchFilterDropdown)
  button(page.ActionButton, "primary")
  list(page.ScrollBox, page.ScrollBar)
end

local function dressRequests(page)
  local warning = page and page.RealIDWarning
  if not warning then return end
  button(warning.ContinueButton, "primary")
  Skin:ScrollBar(warning.ScrollBar)
end

local function dressRecruit(page)
  if not page then return end
  Skin:ScrollBar(page.NoRecruitsScrollBar) -- (its box holds a text, no rows)
  local reward = page.RewardClaiming
  if reward then
    flat(reward.Background, "panel")
    hide(reward.Watermark)
    button(reward.ClaimOrViewRewardButton, "secondary")
  end
end

-- the raid's groups are built again with every change; their players are
-- secure buttons: only their two backgrounds get a colour
local function dressGroups(raid)
  for _, group in ipairs(raid.groups) do
    if not group.skinGroup then
      group.skinGroup = true
      for _, region in ipairs({ group:GetRegions() }) do
        if region:IsObjectType("Texture") then
          region:SetAllPoints(group)
          flat(region, "panel")
        end
      end
    end
  end
  for _, player in ipairs(raid.players or {}) do
    if not player.Background.skinFlat then
      player.Background.skinFlat = true
      flat(player.Background, "raised")
      flat(player.DragBackground, "selected")
    end
  end
end

local function dressRaid(raid)
  if not raid then return end
  button(raid.RaidInfoButton, "secondary")
  button(raid.ConvertToRaidButton, "primary")
  Skin:Check(raid.AllAssistCheckButton)
  hooksecurefunc(raid, "UpdateContents", function(r) ns:SafeCall("Skin:friends", dressGroups, r) end)
  dressGroups(raid)
end

--------------------------------------------------------------------------
-- The panels beside it
--------------------------------------------------------------------------

local function dressIgnoreList(f)
  if not f then return end
  Skin:Strip(f)
  for _, key in ipairs({ "NineSlice", "Bg", "Inset", "PortraitContainer", "TopTileStreaks" }) do hide(f[key]) end
  panel(f)
  Skin:Text(f.TitleContainer.TitleText, "title")
  cross(f, 2)
  button(f.BlockButton, "secondary")
  button(f.UnblockButton, "secondary")
  list(f.ScrollBox, f.ScrollBar)
end

local function dressBroadcast(f)
  if not f then return end
  dialog(f)
  local box = f.EditBox
  for _, key in ipairs({ "TopLeft", "Top", "TopRight", "Left", "Right", "BottomLeft", "Bottom", "BottomRight" }) do
    hide(box[key .. "Border"])
  end
  local bg = box.MiddleBorder
  bg:ClearAllPoints()
  bg:SetPoint("TOPLEFT", -4, 4)
  bg:SetPoint("BOTTOMRIGHT", 4, -3)
  flat(bg, "raised")
  button(f.UpdateButton, "primary")
  button(f.CancelButton, "secondary")
end

local function dressRaidInfo(f)
  if not f then return end
  Skin:Strip(f)
  Skin:Strip(f.Border)
  panel(f)
  cross(f, 4)
  button(f.ExtendButton, "secondary")
  list(f.ScrollBox, f.ScrollBar)
end

--------------------------------------------------------------------------

Skins:AddSkin("friends", "Friends", function()
  local f = _G.SocialUIFrame
  if not f then return false end
  local function part(fn, ...) ns:SafeCall("Skin:friends", fn, ...) end

  Skin:Window(f)
  part(dressBar, f.BattleNetBar)
  -- the tabs are made anew each time the window opens
  hooksecurefunc(f, "RefreshTabs", function(w) part(dressTabs, w) end)
  part(dressTabs, f)

  -- a page is missing when the client doesn't have its feature
  for _, key in ipairs({ "FriendsList", "RecentAlliesList", "QuickJoinFrame", "FriendRequestsList", "RecruitAFriendFrame" }) do
    part(dressPage, f[key])
  end
  part(dressRequests, f.FriendRequestsList)
  part(dressRecruit, f.RecruitAFriendFrame)
  part(dressRaid, f.RaidFrame)

  part(dressIgnoreList, f.IgnoreListFrame)
  part(dressBroadcast, f.BattleNetBroadcastFrame)
  if f.BattleNetUnavailableNoticeFrame then part(dialog, f.BattleNetUnavailableNoticeFrame) end
  part(dressRaidInfo, f.RaidInfoFrame)
end, "Blizzard_SocialUI")

-- "Add New Friend", and the request sent to someone from their menu
Skins:AddSkin("addFriend", "Add a friend", function()
  local f = _G.AddFriendFrame
  if not f then return false end
  dialog(f)
  cross(f, 4)
  button(f.InfoFrame.OkayButton, "primary")
  local entry = f.EntryFrame.EditBoxContainer
  button(entry.AcceptButton, "primary")
  button(entry.CancelButton, "secondary")
  local box = entry.NameEditBox
  Skin:EditBox(box)
  -- (as button) By name: an edit box's GetFontObject is its own font, and given back
  -- to it that font inherits from itself, which crashes the client (stack overflow)
  box:SetFontObject("UserScaledFontGameHighlightSmall")

  local invite = _G.BattleNetInviteFrame
  if invite then
    dialog(invite)
    button(invite.SendButton, "primary")
    button(invite.CancelButton, "secondary")
  end
end, "Blizzard_AddFriend", "friends")

Skins:AddSkin("friendsFriends", "Friends of friends", function()
  local f = _G.FriendsFriendsFrame
  if not f then return false end
  dialog(f)
  hide(f.ScrollFrameBorder)
  Skin:Dropdown(f.FriendsDropdown)
  button(f.SendRequestButton, "primary")
  button(f.CloseButton, "secondary")
  list(f.ScrollBox, f.ScrollBar)
end, "Blizzard_FriendsFrame", "friends")
