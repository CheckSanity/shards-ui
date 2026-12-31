local ns = Shards -- the core's namespace (this file is part of a load-on-demand pack)

-- The friends window drawn anew, over Blizzard's (SocialUIFrame, Blizzard_SocialUI):
--
--   title       how many friends are online
--   tabs        Friends · Recent · Requests are pages of ours. The others (groups to join, raid,
--               recruit a friend) are Blizzard's own page under our title and tabs, in the look
--               Friends.lua gives it
--   tools       search and your own status
--   list        friends in the game as cards, the rest a line each, in groups that fold
--   footer      your BattleTag, the ignore list, Add friend
--
-- What only Blizzard's code may do cleanly (open a page, your status, the ignore list, the window to
-- add a friend) is still pressed by the player on Blizzard's own button: it lies unseen over ours
-- (over() below). So nothing of Blizzard's runs from our code, there is no secure frame of ours in the
-- window and it all works in a fight too. With a gamepad: Shards_Gamepad/Modules/FriendsPad.lua.
--
-- Real names come as protected strings: shown, never read. The search knows BattleTags, characters,
-- classes, places and notes.

local Theme, Kit, Skin = ns.Theme, ns.Kit, ns.Skin
local Plain = ns.Compat.Plain
local Skins = ns:GetModule("Skins") -- Blizzard Windows (Skins.lua): registers this when enabled

local V = { page = "friends", folded = {}, query = "" }
ns.FriendsWindow = V

local ART = [[Interface\AddOns\Shards\Media\Textures\]]
local HEAD_H = 67 -- title and tabs: down to where Blizzard's own page starts
local TITLE_H = 32
local PAD = 12
local TOOL_H = 28
local FOOT_H = 46
local CARD_H, ROW_H, GROUP_H = 50, 32, 34
local SQUARE = 34

local function safe(fn, ...) return ns:SafeCall("Friends", fn, ...) end
local function win() return _G.SocialUIFrame end

--------------------------------------------------------------------------
-- What there is to show: lists of lines for the page that is open
--   { kind = "group", key, text, count } · { kind = "card" | "row", ... }
--------------------------------------------------------------------------

-- some text the player can search by; a name of a real person is not (nil)
local function matches(query, ...)
  if query == "" then return true end
  for i = 1, select("#", ...) do
    local text = Plain((select(i, ...)))
    if type(text) == "string" and (text:lower():find(query, 1, true) or text:find(V.query, 1, true)) then return true end
  end
  return false
end

local function filled(text) return Plain(text) ~= nil and text ~= "" end

local function presence(online, away, busy)
  return not online and "off" or away and "away" or busy and "busy" or "on"
end

-- the place, or what the game says instead when they are somewhere else entirely
local function whereabouts(info)
  local g = info.gameAccountInfo
  if not FriendsListUtil.ShouldShowRichPresenceOnly(info) then return g.areaName end
  return g.richPresence
end

local function friend(index)
  local info = C_BattleNet.GetFriendAccountInfo(index)
  local g = info and info.gameAccountInfo
  if not g then return nil end
  local state = presence(g.isOnline, info.isAFK or g.isGameAFK, info.isDND or g.isGameBusy)
  local playing = g.isOnline and g.clientProgram == BNET_CLIENT_WOW and filled(g.characterName)
  local line = {
    what = "friend", kind = playing and "card" or "row", index = index, info = info, state = state,
    id = info.bnetAccountID, person = FriendsListUtil.GetFriendAccountNameText(info), favorite = info.isFavorite,
    when = Plain(info.lastOnlineTime) or 0,
  }
  if playing then
    -- (someone in another version of the game can come without a class)
    local class = g.classID and C_CreatureInfo.GetClassInfo(g.classID)
    line.name, line.level = g.characterName, g.characterLevel
    line.class = filled(g.classFilename) and g.classFilename or class and class.classFile
    line.className = filled(g.className) and g.className or class and class.className
    line.game, line.gameIcon = g.clientProgram, g.subIcon
    line.place = whereabouts(info)
  elseif g.isOnline then
    line.place = filled(g.richPresence) and g.richPresence or "Battle.net"
  else
    line.place = line.when > 0 and FriendsListUtil.GetRelativeTimeText(line.when) or ""
  end
  line.sort = Plain(line.name) or Plain(info.battleTag) or ""
  return line
end

local function byName(a, b)
  if a.favorite ~= b.favorite then return a.favorite and true or false end
  if a.sort ~= b.sort then return a.sort < b.sort end
  return a.id < b.id
end

local function byTime(a, b)
  if a.favorite ~= b.favorite then return a.favorite and true or false end
  if a.when ~= b.when then return a.when > b.when end
  return byName(a, b)
end

-- a group and what is in it (nothing: no group either)
local function group(out, key, text, lines)
  if #lines == 0 then return end
  out[#out + 1] = { kind = "group", key = key, text = text, count = #lines }
  -- a search shows what it found, folded or not
  if V.folded[key] and V.query == "" then return end
  for _, line in ipairs(lines) do out[#out + 1] = line end
end

local function friendLines()
  local total, online = BNGetNumFriends()
  V.sub = (total or 0) > 0 and ("%d of %d online"):format(online or 0, total) or nil
  local query, game, app, off = V.query:lower(), {}, {}, {}
  for i = 1, total or 0 do
    local f = friend(i)
    if f and matches(query, f.info.battleTag, f.name, f.className, f.place, f.info.note) then
      local to = f.kind == "card" and game or f.state ~= "off" and app or off
      to[#to + 1] = f
    end
  end
  table.sort(game, byName); table.sort(app, byName); table.sort(off, byTime)
  local out = {}
  group(out, "game", "In game", game)
  group(out, "app", "In the app", app)
  group(out, "off", "Offline", off)
  return out, V.query ~= "" and "Nobody found" or "No friends here yet"
end

local function recentLines()
  if not C_RecentAllies.IsRecentAllyDataReady() then return {}, "Loading..." end
  local query, pinned, others = V.query:lower(), {}, {}
  for i, ally in ipairs(C_RecentAllies.GetRecentAllies() or {}) do
    local who, state, met = ally.characterData, ally.stateData, ally.interactionData
    local class = C_CreatureInfo.GetClassInfo(who.classID)
    local last = met.interactions[1]
    if matches(query, who.fullName, class and class.className, state.currentLocation, met.note) then
      local to = state.pinExpirationDate and pinned or others
      to[#to + 1] = {
        what = "ally", kind = "card", ally = ally, id = i, state = presence(state.isOnline, state.isAFK, state.isDND),
        name = who.name, full = who.fullName, level = who.level, class = class and class.classFile,
        className = class and class.className,
        -- what you did together; the place is in the tooltip
        place = last and filled(last.description) and last.description or state.currentLocation,
        time = last and last.timestamp,
      }
    end
  end
  local out = {}
  group(out, "pinned", "Pinned", pinned)
  group(out, "recent", "Recent allies", others)
  return out, V.query ~= "" and "Nobody found" or "People you group and trade with show up here"
end

local function requestLines()
  local lines = {}
  for i = 1, BNGetNumFriendInvites() or 0 do
    local r = C_BattleNet.GetFriendInviteInfo(i)
    if r then
      lines[#lines + 1] = {
        what = "request", kind = "card", id = r.inviteID, index = i, person = r.accountName,
        place = r.friendLevel == Enum.BattleNetFriendLevel.RealID and "Real ID: you will see each other's real name"
          or FriendsListUtil.GetRelativeTimeText(r.creationTimestamp),
      }
    end
  end
  local out = {}
  group(out, "requests", "Friend requests", lines)
  return out, "No friend requests"
end

local PAGES = { friends = friendLines, recent = recentLines, requests = requestLines }

--------------------------------------------------------------------------
-- What can be done with someone
--------------------------------------------------------------------------

function V:Whisper(line)
  if line.what == "friend" then ChatFrameUtil.SendBNetTell(line.info.accountName)
  elseif line.what == "ally" then ChatFrameUtil.SendTell(line.full) end
end

-- nil: they can be invited; else why not
function V:NoInvite(line)
  if line.state == "off" then return "Offline" end
  if line.what ~= "friend" then return nil end
  local why = FriendsListUtil.GetBattleNetFriendPartyInviteRestriction(line.index)
  if why == BattleNetFriendPartyInviteRestrictionType.None then return nil end
  return FriendsListUtil.GetBattleNetFriendPartyInviteRestrictionText(why)
end

function V:Invite(line, owner)
  if self:NoInvite(line) then return end
  PlaySound(SOUNDKIT.IG_MAINMENU_OPTION_CHECKBOX_ON)
  if line.what == "ally" then return C_PartyInfo.InviteUnit(line.full) end
  local one = FriendsListUtil.GetBattleNetFriendGameAccountInfoIfExactlyOneDirectInviteTargetExists(line.index)
  if one then return FriendsListUtil.InviteOrRequestToJoin(one.playerGuid, one.gameAccountID) end
  -- playing on several accounts: which one
  local items = { { text = "Invite", isTitle = true } }
  for i = 1, C_BattleNet.GetFriendNumGameAccounts(line.index) or 0 do
    local g = C_BattleNet.GetFriendGameAccountInfo(line.index, i)
    if g and g.playerGuid then
      items[#items + 1] = {
        text = g.characterName, hint = g.characterLevel and tostring(g.characterLevel),
        disabled = FriendsListUtil.GetGameAccountPartyInviteRestriction(g) ~= BattleNetFriendPartyInviteRestrictionType.None,
        func = function() FriendsListUtil.InviteOrRequestToJoin(g.playerGuid, g.gameAccountID) end,
      }
    end
  end
  if #items > 1 then Kit:Menu(owner, items, { anchor = "TOPRIGHT", relPoint = "BOTTOMRIGHT", width = 190 }) end
end

function V:Answer(line, yes)
  if yes then BNAcceptFriendInvite(line.id) else BNDeclineFriendInvite(line.id) end
end

-- everything else is the game's own menu (note, tags, remove, report...)
function V:More(line, owner)
  if line.what == "friend" then
    UnitPopup_OpenMenu(line.state == "off" and "BN_FRIEND_OFFLINE" or "BN_FRIEND", {
      battleTag = line.info.battleTag, bnetIDAccount = line.id, friendsList = true, name = line.info.accountName,
      hasMainTitleDivider = true, ownerFrame = owner,
    })
  elseif line.what == "ally" then
    UnitPopup_OpenMenu(line.state == "off" and "RECENT_ALLY_OFFLINE" or "RECENT_ALLY", {
      recentAllyData = line.ally, name = line.full, guid = line.ally.characterData.guid, isOffline = line.state == "off",
      ownerFrame = owner,
    })
  elseif FriendsListUtil.CanAddFriendRequestSenderToBattleNetBlockList(line.index) then
    Kit:Menu(owner, { { text = "Block requests from them", func = function()
      ns.Popup:Show("CONFIRM_BLOCK_INVITES", line.person, nil, line.id)
    end } }, { width = 200, x = PAD })
  end
end

--------------------------------------------------------------------------
-- Lines
--------------------------------------------------------------------------

local STATE = { on = "success", away = "warning", busy = "danger", off = "textMuted" }

local function newDot(parent)
  local t = parent:CreateTexture(nil, "ARTWORK")
  t:SetTexture(ART .. "pill")
  t:SetSize(8, 8)
  return t
end

local function oneLine(fs)
  fs:SetWordWrap(false)
  return fs
end

-- a small square button with an icon
local function square(parent, icon, variant, title, onClick)
  local b = Kit:Button(parent, "", variant, onClick, TOOL_H)
  b:SetHeight(TOOL_H)
  b.sign = b:CreateTexture(nil, "OVERLAY")
  b.sign:SetSize(16, 16)
  b.sign:SetPoint("CENTER")
  b.sign:SetTexture(Kit.ICONS .. icon)
  local function paint() b.sign:SetVertexColor(Theme:Color(b:IsEnabled() and (variant == "primary" and "primaryText" or "text") or "textMuted")) end
  hooksecurefunc(b, "SetEnabled", paint)
  Theme:Paint(b.sign, paint)
  b:SetMotionScriptsWhileDisabled(true) -- (why it can't be pressed)
  b:HookScript("OnEnter", function(self) ns.Hint:Show(self, title, self.why) end)
  b:HookScript("OnLeave", function(self) ns.Hint:Hide(self) end)
  return b
end

local function paintLine(r)
  r.bg:SetColorTexture(Theme:Color(r.hover and "rowHover" or "row"))
  r.bg:SetShown(r.hover or r.kind == "card")
end

-- what a line has no room for
local function tipText(line)
  local out = {}
  local function add(text) if filled(text) then out[#out + 1] = text end end
  if line.what == "friend" then
    add(line.info.battleTag)
    add(line.info.customMessage)
    if filled(line.info.note) then add("Note: " .. line.info.note) end
    add(line.info.gameAccountInfo.realmDisplayName)
  elseif line.what == "ally" then
    add(line.full ~= line.name and line.full or nil)
    add(line.ally.stateData.currentLocation)
    if line.time then add(FriendsListUtil.GetRelativeTimeText(line.time)) end
    if filled(line.ally.interactionData.note) then add("Note: " .. line.ally.interactionData.note) end
  else
    return nil
  end
  local how = V:HowTo(line)
  if how then add(Theme:Escape("textMuted") .. how .. "|r") end
  return table.concat(out, "\n")
end

-- (another word for it with a gamepad)
function V:HowTo(line)
  return line.state == "off" and "Right-click: more" or "Click: whisper · Right-click: more"
end

local function enter(r)
  r.hover = true
  paintLine(r)
  if r.line.what ~= "request" then ns.Hint:Show(r, r.line.name or r.line.person, tipText(r.line)) end
end

local function leave(r)
  r.hover = false
  paintLine(r)
  ns.Hint:Hide(r)
end

local function click(r, button)
  local line = r.line
  if button == "RightButton" then return safe(V.More, V, line, r) end
  if line.what ~= "request" and line.state ~= "off" then safe(V.Whisper, V, line) end
end

function V:NewLine(kind, parent)
  local r = CreateFrame("Button", nil, parent)
  r.kind = kind
  r:SetHeight(kind == "card" and CARD_H - 2 or ROW_H)
  r:RegisterForClicks("LeftButtonUp", "RightButtonUp")
  r.bg = r:CreateTexture(nil, "BACKGROUND")
  r.bg:SetAllPoints()
  Theme:Paint(r, paintLine)
  r.dot = newDot(r)
  r:SetScript("OnEnter", enter)
  r:SetScript("OnLeave", leave)
  r:SetScript("OnClick", click)
  if kind == "row" then
    r.dot:SetPoint("LEFT", 12, 0)
    r.place = oneLine(Kit:Text(r, "muted", 12))
    r.place:SetPoint("RIGHT", -10, 0)
    r.place:SetJustifyH("RIGHT")
    r.name = oneLine(Kit:Text(r, "label", 13))
    r.name:SetPoint("LEFT", r.dot, "RIGHT", 10, 0)
    r.name:SetPoint("RIGHT", r.place, "LEFT", -10, 0)
    return r
  end
  -- the class's icon, or the game's when there is no class to show
  r.badge = CreateFrame("Frame", nil, r)
  r.badge:SetSize(SQUARE, SQUARE)
  r.badge:SetPoint("LEFT", 8, 0)
  r.badge.bg = r.badge:CreateTexture(nil, "ARTWORK")
  r.badge.bg:SetAllPoints()
  Theme:Paint(r.badge.bg, function(t) t:SetColorTexture(Theme:Color("raised")) end)
  r.badge.class = r.badge:CreateTexture(nil, "ARTWORK", nil, 1)
  r.badge.class:SetAllPoints()
  r.badge.game = r.badge:CreateTexture(nil, "ARTWORK", nil, 1) -- (its own: the picture can come later)
  r.badge.game:SetPoint("TOPLEFT", 3, -3)
  r.badge.game:SetPoint("BOTTOMRIGHT", -3, 3)
  Theme:CreateShadow(r.badge, 1)
  ns.Look:Icon(r.badge, SQUARE)

  r.invite = square(r, "plus", "primary", "Invite to group", function(b) safe(V.Invite, V, r.line, b) end)
  r.invite:SetPoint("RIGHT", -10, 0)
  r.whisper = square(r, "whisper", "secondary", "Whisper", function() safe(V.Whisper, V, r.line) end)
  r.whisper:SetPoint("RIGHT", r.invite, "LEFT", -8, 0)
  r.accept = Kit:Button(r, "Accept", "primary", function() safe(V.Answer, V, r.line, true) end)
  r.accept:SetPoint("RIGHT", -10, 0)
  r.decline = Kit:Button(r, "Decline", "secondary", function() safe(V.Answer, V, r.line, false) end)
  r.decline:SetPoint("RIGHT", r.accept, "LEFT", -8, 0)

  r.name = oneLine(Kit:Text(r, "label", 14))
  r.person = oneLine(Kit:Text(r, "muted", 12))
  r.person:SetPoint("LEFT", r.name, "RIGHT", 6, 0)
  r.place = oneLine(Kit:Text(r, "muted", 12))
  Kit:SetTextRole(r.place, "textSecondary")
  return r
end

local function setBadge(badge, line)
  local class = Plain(line.class)
  local atlas = type(class) == "string" and GetClassAtlas(class:lower())
  if atlas and not C_Texture.GetAtlasInfo(atlas) then atlas = nil end -- (a class this version doesn't have)
  badge.class:SetShown(atlas and true or false)
  badge.game:SetShown(not atlas)
  if atlas then badge.class:SetAtlas(atlas)
  else C_Texture.SetTitleIconTexture(badge.game, line.game or BNET_CLIENT_WOW, Enum.TitleIconVersion.Medium, line.gameIcon) end
end

local function setDot(r, state)
  r.dot:SetShown(state ~= nil)
  if state then r.dot:SetVertexColor(Theme:Color(STATE[state])) end
end

function V:FillRow(r, line)
  local off = line.state == "off"
  setDot(r, line.state)
  Kit:SetTextRole(r.name, off and "textSecondary" or "text")
  r.name:SetText(line.person)
  r.place:SetText(line.place or "")
end

function V:FillCard(r, line)
  local request, off = line.what == "request", line.state == "off"
  local left = PAD
  r.badge:SetShown(not request)
  if not request then
    left = 8 + SQUARE + 11
    setBadge(r.badge, line)
    r.badge:SetAlpha(off and 0.5 or 1)
  end
  r.accept:SetShown(request); r.decline:SetShown(request)
  r.whisper:SetShown(not request and not off); r.invite:SetShown(not request and not off)
  if r.invite:IsShown() then
    r.invite.why = self:NoInvite(line)
    r.invite:SetEnabled(r.invite.why == nil)
  end

  -- the room the buttons leave
  local room = (Plain(self.list:GetWidth()) or 386) - left - 10
  if request then room = room - Plain(r.accept:GetWidth()) - Plain(r.decline:GetWidth()) - 18
  elseif not off then room = room - 2 * TOOL_H - 18 end
  room = math.max(60, room)
  r.name:ClearAllPoints()
  r.name:SetPoint("TOPLEFT", left, -8)
  r.dot:ClearAllPoints()
  r.dot:SetPoint("BOTTOMLEFT", left, 11)
  r.place:ClearAllPoints()
  if request then r.place:SetPoint("BOTTOMLEFT", left, 8) else r.place:SetPoint("LEFT", r.dot, "RIGHT", 6, 0) end
  r.place:SetWidth(request and room or room - 14)
  setDot(r, line.state)
  r.place:SetText(line.place or "")
  if request then
    Kit:SetTextRole(r.name, "text")
    r.name:SetWidth(room)
    r.name:SetText(line.person)
    r.person:SetText("")
    return
  end
  if off then Kit:SetTextRole(r.name, "textSecondary") else r.name:SetTextColor(Theme:ClassColor(line.class)) end
  r.name:SetWidth(0)
  r.name:SetText(line.name)
  -- the character's name whole, the person's gets the rest of the line
  local own = Plain(r.name:GetStringWidth()) or 0
  if own > room then r.name:SetWidth(room) end
  r.person:SetWidth(math.max(1, room - own - 6))
  local level = Plain(line.level)
  local lead = level and level > 0 and (Theme:Escape("textSecondary") .. level .. "|r") or nil
  -- (the person's name is a protected string: put together by the game, not by us)
  if lead and line.person then r.person:SetFormattedText("%s · %s", lead, line.person)
  else r.person:SetText(line.person or lead or "") end
end

function V:NewGroup(parent)
  local g = CreateFrame("Button", nil, parent)
  g:SetHeight(GROUP_H)
  g.text = Kit:Text(g, "heading", 14)
  g.text:SetPoint("BOTTOMLEFT", 2, 7)
  g.count = Kit:Text(g, "muted", 12)
  g.count:SetPoint("LEFT", g.text, "RIGHT", 7, 0)
  g.arrow = g:CreateTexture(nil, "OVERLAY")
  g.arrow:SetSize(12, 12)
  g.arrow:SetPoint("RIGHT", -8, -4)
  g.arrow:SetTexture(Kit.ICONS .. "chevron")
  local function paint(self) self.arrow:SetVertexColor(Theme:Color(self.hover and "text" or "textMuted")) end
  Theme:Paint(g, paint)
  g:SetScript("OnEnter", function(self) self.hover = true; paint(self) end)
  g:SetScript("OnLeave", function(self) self.hover = false; paint(self) end)
  g:SetScript("OnClick", function(self)
    V.folded[self.line.key] = not V.folded[self.line.key] or nil
    PlaySound(SOUNDKIT.IG_MAINMENU_OPTION_CHECKBOX_ON)
    V:Refresh()
  end)
  return g
end

--------------------------------------------------------------------------
-- The list: as many lines as there are people, in a scroll frame
--------------------------------------------------------------------------

function V:BuildList(body)
  local sf = CreateFrame("ScrollFrame", nil, body)
  sf:SetPoint("TOPLEFT", PAD, -(TOOL_H + 14))
  sf:SetPoint("BOTTOMRIGHT", -PAD, FOOT_H + 1)
  sf.child = CreateFrame("Frame", nil, sf)
  sf.child:SetSize(10, 10)
  sf:SetScrollChild(sf.child)
  sf.pools, sf.shown = { group = {}, card = {}, row = {} }, {}
  sf.thumb = body:CreateTexture(nil, "OVERLAY")
  sf.thumb:SetWidth(3)
  Theme:Paint(sf.thumb, function(t) t:SetColorTexture(Theme:Color("selected")) end)
  -- to y (nil: where it is), as far as it goes
  function sf:ScrollTo(y)
    local h, total = Plain(self:GetHeight()) or 0, Plain(self.child:GetHeight()) or 0
    local max = math.max(0, total - h)
    y = math.max(0, math.min(max, y or self:GetVerticalScroll()))
    self:SetVerticalScroll(y)
    local more = h > 0 and max > 0.5
    self.thumb:SetShown(more)
    if not more then return end
    local size = math.min(h, math.max(24, h * h / total))
    self.thumb:SetHeight(size)
    self.thumb:ClearAllPoints()
    self.thumb:SetPoint("TOPLEFT", self, "TOPRIGHT", 5, -(h - size) * y / max)
  end
  sf.padScroll = function(y) sf:ScrollTo(y) end
  sf:SetScript("OnSizeChanged", function(self, w)
    self.child:SetWidth(w)
    self:ScrollTo()
  end)
  body:EnableMouseWheel(true)
  body:SetScript("OnMouseWheel", function(_, delta) sf:ScrollTo(sf:GetVerticalScroll() - delta * CARD_H * 1.5) end)
  sf.empty = Kit:Text(body, "muted", 13)
  sf.empty:SetPoint("TOP", sf, "TOP", 0, -60)
  return sf
end

function V:FillList(lines, nothing)
  local sf, used, y = self.list, { group = 0, card = 0, row = 0 }, 0
  wipe(sf.shown)
  for i, line in ipairs(lines) do
    local n = used[line.kind] + 1
    used[line.kind] = n
    local pool = sf.pools[line.kind]
    local r = pool[n]
    if not r then
      if line.kind == "group" then r = self:NewGroup(sf.child) else r = self:NewLine(line.kind, sf.child) end
      pool[n] = r
    end
    r.line = line
    r:ClearAllPoints()
    r:SetPoint("TOPLEFT", 0, -y)
    r:SetPoint("TOPRIGHT", 0, -y)
    if line.kind == "group" then
      r.text:SetText(line.text)
      r.count:SetText(line.count)
      r.arrow:SetRotation(self.folded[line.key] and self.query == "" and math.pi / 2 or 0)
      y = y + GROUP_H
    elseif line.kind == "card" then
      self:FillCard(r, line)
      y = y + CARD_H
    else
      self:FillRow(r, line)
      y = y + ROW_H
    end
    r:Show()
    sf.shown[i] = r
  end
  for kind, pool in pairs(sf.pools) do
    for i = used[kind] + 1, #pool do pool[i]:Hide() end
  end
  sf.child:SetHeight(math.max(1, y))
  sf:ScrollTo()
  sf.empty:SetShown(#lines == 0)
  sf.empty:SetText(#lines == 0 and nothing or "")
end

--------------------------------------------------------------------------
-- Blizzard's buttons over ours
--------------------------------------------------------------------------

-- `theirs` takes the mouse where `ours` is drawn, unseen; ours shows the hover and the press
local FORWARD = { "OnEnter", "OnLeave", "OnMouseDown", "OnMouseUp" }
local function over(theirs, ours)
  theirs.shardsOver = ours
  theirs:ClearAllPoints()
  theirs:SetAllPoints(ours)
  theirs:SetFrameLevel(V.ui:GetFrameLevel() + 60)
  if theirs.shardsForward then return end
  theirs.shardsForward = true
  for _, script in ipairs(FORWARD) do
    theirs:HookScript(script, function(self, ...)
      local to = self.shardsOver
      local fn = to and to:GetScript(script)
      if fn then fn(to, ...) end
    end)
  end
end

--------------------------------------------------------------------------
-- The window
--------------------------------------------------------------------------

-- Blizzard's tab type -> our page and its word; the rest of the tabs are Blizzard's pages
local function tabWords()
  local T = SocialUITabType
  return {
    [T.Friends] = { "friends", "Friends", "FriendsList" },
    [T.RecentAllies] = { "recent", "Recent", "RecentAlliesList" },
    [T.FriendRequests] = { "requests", "Requests", "FriendRequestsList" },
    [T.QuickJoin] = { nil, "Groups" },
    [T.RaidList] = { nil, "Raid" },
    [T.RecruitAFriend] = { nil, "Recruit" },
  }
end

local function paintTab(c)
  local open = c.open
  c.text:SetTextColor(Theme:Color(not c.enabled and "textMuted" or (open or c.hover) and "text" or "textSecondary"))
  c.line:SetColorTexture(Theme:Color("tabLine"))
  c.line:SetShown(open and true or false)
  c.badge:SetColorTexture(Theme:Color("primary"))
end

function V:NewTab()
  local c = CreateFrame("Button", nil, self.ui)
  c:SetHeight(HEAD_H - TITLE_H)
  c.text = Kit:Text(c, "label", 13)
  c.text:SetPoint("LEFT", 9, 0)
  c.count = Kit:Text(c, "label", 11, "OVERLAY")
  Kit:SetTextRole(c.count, "primaryText")
  c.badge = c:CreateTexture(nil, "ARTWORK")
  c.badge:SetPoint("TOPLEFT", c.count, "TOPLEFT", -5, 3)
  c.badge:SetPoint("BOTTOMRIGHT", c.count, "BOTTOMRIGHT", 5, -3)
  c.count:SetPoint("LEFT", c.text, "RIGHT", 10, 0)
  c.line = c:CreateTexture(nil, "OVERLAY")
  c.line:SetHeight(2)
  c.line:SetPoint("BOTTOMLEFT", 9, 0)
  c.line:SetPoint("BOTTOMRIGHT", -9, 0)
  c:SetScript("OnEnter", function(x) x.hover = true; paintTab(x) end)
  c:SetScript("OnLeave", function(x) x.hover = false; paintTab(x) end)
  Theme:Paint(c, paintTab)
  return c
end

-- the tabs Blizzard has now, in its order; its own lie over ours
function V:LayTabs()
  local f, ui = win(), self.ui
  local list = {}
  for tab in f:EnumerateTabs() do if tab.tabData then list[#list + 1] = tab end end
  table.sort(list, function(a, b) return a.tabData.tabOrder < b.tabData.tabOrder end)
  local x = PAD - 9
  for i, tab in ipairs(list) do
    local c = ui.tabs[i] or self:NewTab()
    ui.tabs[i] = c
    local type_ = tab.tabData.tabType
    local word = self.words[type_]
    c.tabType, c.theirs = type_, tab
    c.enabled = tab:IsEnabled()
    c.open = f:GetSelectedTab() == type_
    c.text:SetText(word and word[2] or tab.tabData.tabName)
    local n = 0
    if type_ == SocialUITabType.FriendRequests then n = BNGetNumFriendInvites() or 0
    elseif tab.tabData.countGenerator then n = tab.tabData.countGenerator() or 0 end
    c.count:SetText(n > 0 and n or "")
    c.count:SetShown(n > 0); c.badge:SetShown(n > 0)
    local w = Plain(c.text:GetStringWidth()) or 0
    c:SetWidth((w > 0 and w or 50) + 18 + (n > 0 and 14 + (Plain(c.count:GetStringWidth()) or 8) or 0))
    c:ClearAllPoints()
    c:SetPoint("TOPLEFT", x, -TITLE_H)
    x = x + Plain(c:GetWidth())
    c:Show()
    paintTab(c)
    tab:SetAlpha(0)
    over(tab, c)
  end
  for i = #list + 1, #ui.tabs do ui.tabs[i]:Hide() end
end

local STATUS = {
  { "Online", "on" }, { "Away", "away" }, { "Busy", "busy" }, { "Appear offline", "off" },
}

function V:MyStatus()
  local P = Enum.SocialUIPresenceType
  local now = SocialUIUtil.GetPresenceTypeSelf()
  return STATUS[now == P.Away and 2 or now == P.Busy and 3 or now == P.AppearOffline and 4 or 1]
end

function V:BuildSearch(body)
  local eb = CreateFrame("EditBox", nil, body)
  eb:SetHeight(TOOL_H)
  eb:SetPoint("TOPLEFT", PAD, -8)
  eb:SetPoint("RIGHT", self.ui.status, "LEFT", -8, 0)
  eb:SetAutoFocus(false)
  eb:SetFont(Theme:Font("medium"), Theme:TextSize(12), "")
  eb:SetTextInsets(28, 8, 0, 0)
  Theme:Paint(eb, function(b) b:SetTextColor(Theme:Color("text")) end)
  eb.bg = eb:CreateTexture(nil, "BACKGROUND")
  eb.bg:SetAllPoints()
  Theme:Paint(eb.bg, function(t) t:SetColorTexture(Theme:Color("raised")) end)
  eb.glass = eb:CreateTexture(nil, "ARTWORK")
  eb.glass:SetSize(12, 12)
  eb.glass:SetPoint("LEFT", 9, 0)
  eb.glass:SetAtlas("common-search-magnifyingglass")
  Theme:Paint(eb.glass, function(t) t:SetVertexColor(Theme:Color("textSecondary")) end)
  eb.hint = Kit:Text(eb, "muted", 12)
  eb.hint:SetPoint("LEFT", 28, 0)
  eb.hint:SetText("Search")
  eb:SetScript("OnEscapePressed", function(b) b:SetText(""); b:ClearFocus() end)
  eb:SetScript("OnEnterPressed", eb.ClearFocus)
  eb:SetScript("OnTextChanged", function(b)
    V.query = b:GetText() or ""
    b.hint:SetShown(V.query == "")
    V.list:ScrollTo(0)
    V:Refresh()
  end)
  self.ui.search = eb
end

function V:BuildFooter(body)
  local ui = self.ui
  local ft = CreateFrame("Frame", nil, body)
  ft:SetPoint("BOTTOMLEFT"); ft:SetPoint("BOTTOMRIGHT")
  ft:SetHeight(FOOT_H)
  local line = Kit:Divider(ft)
  line:SetPoint("TOPLEFT"); line:SetPoint("TOPRIGHT")
  ui.me = Kit:Text(ft, "label", 12)
  Kit:SetTextRole(ui.me, "textSecondary")
  ui.me:SetPoint("LEFT", PAD, 0)
  -- (both are pressed through Blizzard's own, laid over them in Dress)
  ui.add = Kit:Button(ft, "Add friend", "primary")
  ui.add:SetPoint("RIGHT", -PAD, 0)
  ui.more = Kit:MouseOnly(square(ft, "mm-more", "secondary", "Ignore list"))
  ui.more:SetPoint("RIGHT", ui.add, "LEFT", -8, 0)
end

function V:Build(f)
  local ui = CreateFrame("Frame", nil, f)
  self.ui, self.words = ui, tabWords()
  ui:SetAllPoints()
  ui:SetFrameLevel(f:GetFrameLevel() + 40) -- over everything of Blizzard's in the window
  ui.tabs = {}

  -- the ground is the window's own panel, so Blizzard's pages stand on it as well. Solid: the panel is
  -- 98% opaque, and the chat behind a window this big showed through
  local panel = f.skinPanel
  local solid = panel:CreateTexture(nil, "BACKGROUND", nil, -8)
  solid:SetAllPoints()
  Theme:Paint(solid, function(t)
    local r, g, b = Theme:Color("surface")
    t:SetColorTexture(r, g, b, 1)
  end)
  ns.Look:Ground(panel)

  ui.title = Kit:Text(ui, "title")
  ui.title:SetPoint("LEFT", ui, "TOPLEFT", 14, -TITLE_H / 2)
  ui.title:SetText("Friends")
  ui.sub = Kit:Text(ui, "muted")
  ui.sub:SetPoint("LEFT", ui.title, "RIGHT", 8, 0)
  local line = Kit:Divider(ui)
  line:SetPoint("TOPLEFT", 0, -HEAD_H)
  line:SetPoint("TOPRIGHT", 0, -HEAD_H)
  ui.close = Skin:OwnClose(f, ui, -4, -4)

  local body = CreateFrame("Frame", nil, ui)
  body:SetPoint("TOPLEFT", 0, -HEAD_H - 1)
  body:SetPoint("BOTTOMRIGHT")
  body:EnableMouse(true) -- Blizzard's unseen page below never gets a click
  ui.body = body
  ui.status = Kit:Dropdown(body, 132, function() return V:StatusItems() end, function() return V:MyStatus()[1] end)
  ui.status:SetHeight(TOOL_H)
  ui.status:SetPoint("TOPRIGHT", -PAD, -8)
  ui.status.kitText:SetPoint("LEFT", 26, 0)
  ui.status.dot = newDot(ui.status)
  ui.status.dot:SetPoint("LEFT", 11, 0)
  self:BuildSearch(body)
  self.list = self:BuildList(body)
  self:BuildFooter(body)
end

-- only without Blizzard's dropdown over ours (a gamepad)
function V:StatusItems()
  local P, items = Enum.SocialUIPresenceType, {}
  for i, key in ipairs({ P.Online, P.Away, P.Busy, P.AppearOffline }) do
    items[i] = {
      text = STATUS[i][1], radio = true, checked = V:MyStatus() == STATUS[i],
      func = function() SocialUIUtil.SetBattleNetPresenceFromSocialUIPresence(key) end,
    }
  end
  return items
end

-- Blizzard's own title, bar and the three pages we draw: there, working, unseen
function V:Dress(f)
  local controls = f.BattleNetBar.ControlsContainer
  for _, part in ipairs({ f.TitleContainer, f.BattleNetBar, f.FriendsList, f.RecentAlliesList, f.FriendRequestsList }) do
    part:SetAlpha(0)
  end
  over(controls.OnlineStatusDropdown, self.ui.status)
  over(controls.BattleNetMenuButton, self.ui.more)
  for _, word in pairs(self.words) do
    local page = word[3] and f[word[3]]
    if page then over(page.ActionButton, self.ui.add) end
  end
  -- the ignore list and raid info: beside the window, no longer past a column of tabs
  for _, side in pairs(f.sideWindowFrames) do
    side:ClearAllPoints()
    side:SetPoint("TOPLEFT", f, "TOPRIGHT", 8, 0)
  end
  -- ours say what they are; Blizzard's tooltip only to tell why a tab is closed
  ns.Tips:AddFilter(function(tip)
    local owner = tip:GetOwner()
    return owner ~= nil and owner.shardsOver ~= nil and not owner.disabledReason
  end)
end

function V:Refresh()
  if not (self.ui and self.ui:IsVisible()) then return end
  local ui = self.ui
  self:LayTabs()
  if not ui.body:IsShown() then return end
  self.sub = nil
  local lines, nothing
  if C_SocialRestrictions.IsFriendsDisabled() then lines, nothing = {}, "Friends are turned off for this account"
  elseif not BNConnected() and self.page ~= "recent" then lines, nothing = {}, "Battle.net is not available now"
  else lines, nothing = PAGES[self.page]() end
  self:FillList(lines, nothing)
  ui.sub:SetText(self.sub or "")
  ui.status:Refresh()
  ui.status.dot:SetVertexColor(Theme:Color(STATE[self:MyStatus()[2]]))
  ui.me:SetText(BNet_GetBattleTagSelf() or "")
  ui.add:SetEnabled(not C_SocialRestrictions.IsFriendsDisabled())
end

-- many at once (a friend logs in: three events): one refresh for them all
function V:Queue()
  if self.queued then return end
  self.queued = true
  C_Timer.After(0.1, function()
    self.queued = nil
    safe(self.Refresh, self)
  end)
end

-- Blizzard changed its page: ours for it, or its own under our tabs
function V:Sync()
  local type_ = win():GetSelectedTab()
  if not type_ then return end -- (closing)
  local word = self.words[type_]
  local page = word and word[1]
  self.ui.body:SetShown(page ~= nil)
  self.ui.sub:SetText("")
  if page and page ~= self.page then
    self.page = page
    if self.ui.search then -- (none with a gamepad)
      self.ui.search:ClearFocus()
      self.ui.search:SetText("")
    end
    self.list:ScrollTo(0)
  end
  self:Refresh()
  self:PageChanged()
end

function V:PageChanged() end -- (the gamepad's part)

local EVENTS = { "BN_FRIEND_LIST_SIZE_CHANGED", "BN_FRIEND_INFO_CHANGED", "BN_FRIEND_INVITE_ADDED", "BN_FRIEND_INVITE_REMOVED",
  "BN_FRIEND_INVITE_LIST_INITIALIZED", "BN_CONNECTED", "BN_DISCONNECTED", "BN_INFO_CHANGED", "RECENT_ALLIES_CACHE_UPDATE",
  "RECENT_ALLIES_DATA_READY", "RECENT_ALLY_DATA_UPDATED", "SOCIAL_QUEUE_UPDATE", "GROUP_ROSTER_UPDATE" }

function V:Start(f)
  self:Build(f)
  self:Dress(f)
  Skin:InRow(f, "menu")
  hooksecurefunc(f, "RefreshTabs", function() safe(self.LayTabs, self) end)
  hooksecurefunc(f, "OnNewTabSelected", function() safe(self.Sync, self) end)
  local ev = CreateFrame("Frame", nil, self.ui)
  ev:SetScript("OnEvent", function() self:Queue() end)
  ev:SetScript("OnShow", function(e)
    for _, name in ipairs(EVENTS) do e:RegisterEvent(name) end
    self:Queue() -- (a font's first text has no width yet)
  end)
  ev:SetScript("OnHide", ev.UnregisterAllEvents)
  if f:IsShown() then
    ev:GetScript("OnShow")(ev)
    self:Sync()
  end
end

Skins:AddSkin("friendsWindow", "Friends", function()
  local f = _G.SocialUIFrame
  -- without Blizzard's frame dressed (Friends.lua) there is nothing to stand on
  if not (f and f.skinPanel) then return false end
  V:Start(f)
end, "Blizzard_SocialUI", "friends")
