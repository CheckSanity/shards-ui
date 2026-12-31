local ns = Shards -- the core's namespace (this file is part of a load-on-demand pack)

-- Chat input: a quiet box under the chat with the channel as a coloured pill
-- on the left (click it for a menu of channels; Tab / Shift+Tab step through
-- them) and a character count near the 255 limit on the right. Up / Down walk
-- your sent lines (without Alt unless the setting is off), kept across reloads.

local M = ns:GetModule("Chat")
local Theme = ns.Theme
local IsSecret = ns.Compat.IsSecret

local HEIGHT = 30 -- board: 30px, 8px under the text
local HISTORY_MAX = 50


local function editBoxOf(frame)
  return frame.editBox or _G[frame:GetName() .. "EditBox"]
end

function M:StyleEditBoxLook(frame)
  local eb = editBoxOf(frame)
  local s = eb and eb.shards
  if not s then return end
  s.card:SetBackdropColor(Theme:Color("chatInput"))
  s.shadow:Hide()
end

-- room on the right for the character count
local function fixInsets(eb)
  if not eb.GetTextInsets then return end
  local l, _, t, b = eb:GetTextInsets()
  eb:SetTextInsets(l or 8, 34, t or 0, b or 0)
end

function M:UpdatePill(eb)
  local s = eb.shards
  if not s then return end
  local chatType = eb:GetAttribute("chatType") or "SAY"
  local r, g, b = M.ChatColor(chatType, eb:GetAttribute("channelTarget"))
  s.pill:SetColor(r, g, b, 0.18) -- reads as the board's dark tint (#3a3426 for party)
  if s.header then s.header:SetTextColor(r, g, b) end
  fixInsets(eb)
end

function M:BoxBuilt() end -- (ChatPad.lua)

function M:StyleEditBox(frame)
  local eb = editBoxOf(frame)
  if not eb or eb.shards then return end
  local s = {}
  eb.shards = s
  M.HideTextures(eb)
  eb:SetAltArrowKeyMode(self.db.arrowHistory == false)
  eb:SetFont(Theme:Font("medium"), Theme:TextSize(13), "")
  eb:SetShadowOffset(0, 0)
  eb:ClearAllPoints()
  eb:SetPoint("TOPLEFT", frame, "BOTTOMLEFT", -8, -8)  -- 8 in from the panel, like the tabs
  eb:SetPoint("TOPRIGHT", frame, "BOTTOMRIGHT", 8, -8)
  eb:SetHeight(HEIGHT)

  -- the box itself
  local card = CreateFrame("Frame", nil, eb, "BackdropTemplate")
  card:SetAllPoints()
  card:SetFrameLevel(math.max(0, eb:GetFrameLevel() - 1))
  Theme:ApplyBackdrop(card, "panel")
  s.card = card
  s.shadow = CreateFrame("Frame", nil, card)
  s.shadow:SetAllPoints()
  Theme:CreateShadow(s.shadow, 2)

  -- channel pill behind Blizzard's header ("Party:")
  s.header = eb.header or _G[eb:GetName() .. "Header"]
  if s.header then
    s.header:SetFont(Theme.media.font, Theme:TextSize(11), "")
    s.header:SetShadowOffset(0, 0)
    local suffix = eb.headerSuffix or _G[eb:GetName() .. "HeaderSuffix"]
    if suffix then suffix:SetFont(Theme.media.font, Theme:TextSize(11), "") end
  end
  s.pill = M.CreatePill(eb, "BACKGROUND")
  if s.header then
    s.pill:Place({ s.header, "LEFT", -4 }, { s.header, "RIGHT", 3 }, nil, nil, 18)
  else
    s.pill:SetShown(false)
  end

  -- the pill is a button: a menu of channels
  local pick = CreateFrame("Button", nil, eb)
  pick:SetPoint("TOPLEFT", s.pill[1], "TOPLEFT")
  pick:SetPoint("BOTTOMRIGHT", s.pill[3], "BOTTOMRIGHT")
  pick:SetScript("OnClick", function() self:ToggleChannelMenu(eb, pick) end)
  pick:SetScript("OnEnter", function()
    ns.Hint:Show(pick, "Channel", "Click: choose · Tab / Shift+Tab: next / previous")
  end)
  pick:SetScript("OnLeave", function() ns.Hint:Hide(pick) end)
  s.pick = pick

  self:BoxBuilt(eb)
  -- suggestions: names after /w, commands after /
  eb:HookScript("OnTextChanged", function(box) self:UpdateSuggestions(box) end)
  eb:HookScript("OnHide", function() self:HideSuggestions() end)
  -- Up / Down move through the suggestions while they are open
  eb:HookScript("OnArrowPressed", function(box, key)
    if not (self.suggestions and self.suggestBox and self.suggestBox:IsShown()) then return end
    if key == "UP" then self:MoveSuggestion(-1) elseif key == "DOWN" then self:MoveSuggestion(1) end
  end)
  -- opening the box: the tab's channel. A frame later: a whisper opened on
  -- purpose (SetupInput) is marked only once Blizzard's call that opened the
  -- box has returned. Not on ChatFrameUtil.ActivateChat: it also runs on focus
  -- and would undo a channel picked from the menu
  eb:HookScript("OnShow", function(box)
    C_Timer.After(0, function() if box:IsShown() then self:OpenedBox(box) end end)
  end)
  -- Blizzard changed the channel (/g, a reply, its own reset): the pill follows
  hooksecurefunc(eb, "UpdateHeader", function(box) self:UpdatePill(box) end)

  -- count near the limit
  s.count = Theme:CreateFontString(eb, 10)
  s.count:SetPoint("RIGHT", eb, "RIGHT", -10, 0)
  s.count:Hide()
  eb:HookScript("OnTextChanged", function(box)
    local text = box:GetText()
    if IsSecret(text) or not text then s.count:Hide() return end
    local n = #text
    if n >= 200 then
      s.count:SetText(n)
      s.count:SetTextColor(Theme:Color(n >= 250 and "danger" or "warning"))
      s.count:Show()
    else
      s.count:Hide()
    end
  end)


  self:StyleEditBoxLook(frame)
  self:UpdatePill(eb)
end

--------------------------------------------------------------------------
-- Choosing the channel
--------------------------------------------------------------------------

local function isOfficer()
  return C_GuildInfo.IsGuildOfficer()
end
local function inInstanceGroup()
  return LE_PARTY_CATEGORY_INSTANCE and IsInGroup(LE_PARTY_CATEGORY_INSTANCE)
end

-- the ones Tab steps through, in order (only those you can use now)
local CYCLE = {
  { "SAY", "Say", "/s", function() return true end },
  { "PARTY", "Party", "/p", function() return IsInGroup() end },
  { "RAID", "Raid", "/ra", function() return IsInRaid() end },
  { "INSTANCE_CHAT", "Instance", "/i", inInstanceGroup },
  { "GUILD", "Guild", "/g", function() return IsInGuild() end },
  { "OFFICER", "Officer", "/o", isOfficer },
}

function M:SetChannel(eb, chatType, channelTarget, tellTarget)
  eb:SetAttribute("chatType", chatType)
  if channelTarget then eb:SetAttribute("channelTarget", channelTarget) end
  if tellTarget then eb:SetAttribute("tellTarget", tellTarget) end
  eb:UpdateHeader()
  if not eb:IsShown() then eb:Show() end
  eb:SetFocus()
end

function M:CycleChannel(eb, step)
  local text = eb:GetText()
  if IsSecret(text) or (text and text:sub(1, 1) == "/") then return end -- typing a command
  local current = eb:GetAttribute("chatType")
  local index = 1
  for i, c in ipairs(CYCLE) do if c[1] == current then index = i end end
  for n = 1, #CYCLE do
    local c = CYCLE[(index - 1 + n * step) % #CYCLE + 1]
    if c[4]() then
      if c[1] ~= current then self:SetChannel(eb, c[1]) end
      return
    end
  end
end

-- every choice for the menu: the cycle, Yell, your channels, your target
function M:ChannelChoices()
  local list = {}
  for _, c in ipairs(CYCLE) do
    if c[4]() then table.insert(list, { type = c[1], label = c[2], hint = c[3] }) end
  end
  table.insert(list, { type = "YELL", label = "Yell", hint = "/y" })
  if GetChannelList then
    local ok, channels = pcall(function() return { GetChannelList() } end)
    if ok then
      for i = 1, #channels, 3 do
        local id, name, disabled = channels[i], channels[i + 1], channels[i + 2]
        if id and name and not IsSecret(id, name) and not disabled then
          table.insert(list, { type = "CHANNEL", target = id, label = name, hint = "/" .. id })
        end
      end
    end
  end
  local Plain = ns.Compat.Plain
  local target = Plain(UnitIsPlayer("target")) and not Plain(UnitIsUnit("target", "player")) and GetUnitName("target", true)
  if target and not IsSecret(target) then
    table.insert(list, { type = "WHISPER", tell = target, label = "Whisper " .. target, hint = "/w" })
  end
  return list
end


-- where to talk, in the shared menu (Kit:Menu): opens above the input
function M:ToggleChannelMenu(eb, owner)
  local current = eb:GetAttribute("chatType")
  local items = {}
  for _, choice in ipairs(self:ChannelChoices()) do
    local r, g, b = M.ChatColor(choice.type, choice.target)
    table.insert(items, {
      text = choice.label, hint = choice.hint, color = { r, g, b },
      checked = choice.type == current and (choice.type ~= "CHANNEL" or eb:GetAttribute("channelTarget") == choice.target),
      func = function() self:SetChannel(eb, choice.type, choice.target, choice.tell) end,
    })
  end
  ns.Kit:Menu(owner, items, { anchor = "BOTTOMLEFT", relPoint = "TOPLEFT", x = -4, y = 8, width = 200 })
end

--------------------------------------------------------------------------
-- Each tab talks in its own channel: on a tab that shows guild chat (and
-- not Say) Enter opens Guild; group chat -> Raid / Instance / Party (the one
-- you are in, else Say); whispers only -> reply to the last whisper.
-- General and other tabs keep whatever you used there. Decided by what the
-- tab shows, so your own tabs work too.
--------------------------------------------------------------------------

local function shows(frame, group)
  local list = frame.messageTypeList
  if (not list or #list == 0) and GetChatWindowMessages and frame.GetID then
    list = { GetChatWindowMessages(frame:GetID()) } -- the game's saved list for the window
  end
  for _, t in ipairs(list or {}) do
    if t == group then return true end
  end
  return false
end

function M:TabChannel(frame)
  if not frame or M.IsGeneralTab(frame) then return nil end -- a general tab
  if shows(frame, "GUILD") then return "GUILD" end
  if shows(frame, "PARTY") or shows(frame, "RAID") or shows(frame, "INSTANCE_CHAT") then
    if IsInRaid() then return "RAID" end
    if inInstanceGroup() then return "INSTANCE_CHAT" end
    if IsInGroup() then return "PARTY" end
    return "SAY"
  end
  if shows(frame, "WHISPER") or shows(frame, "BN_WHISPER") then
    -- the last one you talked with, either way (a whisper you sent counts)
    local last = self.lastWhisper
    if last then return last[2], last[1] end
    local target, kind = ChatFrameUtil.GetLastTellTarget()
    if target and target ~= "" and not IsSecret(target) then return kind or "WHISPER", target end
  end
  return nil
end

local function selectedFrame()
  if GeneralDockManager and FCFDock_GetSelectedWindow then
    local f = FCFDock_GetSelectedWindow(GeneralDockManager)
    if f then return f end
  end
  return SELECTED_CHAT_FRAME
end
M.FrontFrame = selectedFrame

-- a group channel you can't talk in any more (not in a raid / group)
local function groupUsable(chatType)
  if chatType == "RAID" or chatType == "RAID_WARNING" then return IsInRaid() end
  if chatType == "INSTANCE_CHAT" then return inInstanceGroup() and true or false end
  if chatType == "PARTY" then return IsInGroup() end
  return true
end

function M:ApplyTabChannel(eb)
  local frame = selectedFrame()
  local current = eb:GetAttribute("chatType")
  local chatType, tell
  if self.db.tabChannel ~= false then chatType, tell = self:TabChannel(frame) end -- off: back to what you used
  if chatType then
    if not self.generalType and not eb.shardsOnTab then
      self.generalType = eb:GetAttribute("stickyType") or current -- to go back to on General
    end
    eb.shardsOnTab = true
    if tell then eb:SetAttribute("tellTarget", tell) end
    eb:SetAttribute("chatType", chatType)
    eb:SetAttribute("stickyType", chatType) -- so Blizzard's reset keeps it
    eb:UpdateHeader()
  elseif eb.shardsOnTab then
    eb.shardsOnTab = nil
    local back = self.generalType or "SAY"
    self.generalType = nil
    if not groupUsable(back) then back = "SAY" end
    eb:SetAttribute("chatType", back)
    eb:SetAttribute("stickyType", back)
    eb:UpdateHeader()
  elseif not groupUsable(current) then
    -- left the group while talking to it: back to Say
    eb:SetAttribute("chatType", "SAY")
    eb:SetAttribute("stickyType", "SAY")
    eb:UpdateHeader()
  end
end

-- the box just opened: the tab's channel, unless it opened for a whisper
-- (R to reply, a name link) on a tab that isn't the whisper tab
function M:OpenedBox(eb)
  local t = eb:GetAttribute("chatType")
  -- a name was just clicked: Blizzard set that person as the target. On the
  -- whisper tab the tab's channel would put back the last whisperer instead.
  if self.tellClickAt and GetTime() - self.tellClickAt < 0.5 then return end
  if t == "WHISPER" or t == "BN_WHISPER" then
    local frame = selectedFrame()
    if not (frame and (shows(frame, "WHISPER") or shows(frame, "BN_WHISPER")) and not shows(frame, "SAY")) then
      return
    end
  end
  self:ApplyTabChannel(eb)
end

-- a tab was clicked: every input box takes its channel now
function M:ApplyTabChannelAll()
  for frame in pairs(self.frames) do
    local eb = editBoxOf(frame)
    if eb and eb.shards then self:ApplyTabChannel(eb) end
  end
end

-- Up / Down for sent lines with or without Alt (setting "arrowHistory")
function M:ApplyArrowKeys()
  for frame in pairs(self.frames) do
    local eb = editBoxOf(frame)
    if eb and eb.shards then eb:SetAltArrowKeyMode(self.db.arrowHistory == false) end
  end
end

--------------------------------------------------------------------------
-- Suggestions while typing: "/w Th" lists people (your recent whispers,
-- group, friends and guild online); "/in" lists commands. Click one, or
-- press Tab for the first.
--------------------------------------------------------------------------

local COMMANDS = {
  { "/s", "say" }, { "/p", "party" }, { "/g", "guild" }, { "/o", "officer" }, { "/ra", "raid" },
  { "/rw", "raid warning" }, { "/i", "instance" }, { "/y", "yell" }, { "/e", "emote" },
  { "/w", "whisper" }, { "/r", "reply" }, { "/inv", "invite to group" }, { "/kick", "remove from group" },
  { "/leave", "leave group" }, { "/roll", "roll 1–100" }, { "/who", "search players" },
  { "/afk", "away" }, { "/dnd", "do not disturb" }, { "/join", "join a channel" },
  { "/follow", "follow target" }, { "/trade", "trade with target" }, { "/played", "time played" },
  { "/reload", "reload the interface" }, { "/shards", "Shards settings" }, { "/logout", "log out" },
}
local MAX_SUGGEST = 6

-- the picker's emotes, after the commands: "/da" offers /dance
local emotes
local function emoteCommands()
  if emotes then return emotes end
  emotes = {}
  local seen = {}
  for _, c in ipairs(COMMANDS) do seen[c[1]] = true end
  local picker = ns.EmotePicker
  for _, list in ipairs({ picker.COMMON, picker:More(), picker:Voice() }) do
    for _, e in ipairs(list) do
      if not seen[e[2]] then
        seen[e[2]] = true
        table.insert(emotes, { e[2], "emote" })
      end
    end
  end
  return emotes
end

function M:NoteName(name)
  if IsSecret(name) or type(name) ~= "string" or name == "" then return end
  local recent = self.db.recentNames
  if not recent then recent = {}; self.db.recentNames = recent end
  for i = #recent, 1, -1 do if recent[i] == name then table.remove(recent, i) end end
  table.insert(recent, 1, name)
  while #recent > 20 do table.remove(recent) end
end

local function shortName(name) return Ambiguate and Ambiguate(name, "none") or name end

-- friends and guild members online: { name, where from }. Kept a few seconds: a guild
-- has hundreds, and every letter asks.
local online, onlineAt = {}, 0
local function peopleOnline()
  if GetTime() - onlineAt < 5 then return online end
  online, onlineAt = {}, GetTime()
  for i = 1, C_FriendList.GetNumFriends() or 0 do
    local info = C_FriendList.GetFriendInfoByIndex(i)
    if info and info.connected then table.insert(online, { info.name, "friend" }) end
  end
  if IsInGuild() then
    for i = 1, GetNumGuildMembers() or 0 do
      local name, _, _, _, _, _, _, _, on = GetGuildRosterInfo(i)
      if on then table.insert(online, { name, "guild" }) end
    end
  end
  return online
end

-- people matching a prefix: { name to send, label, where from }
function M:NameMatches(prefix)
  prefix = prefix:lower()
  local out, seen = {}, {}
  local me = ns.Compat.Plain(ns.Compat.UnitChatName("player")) -- "First Surname" on _forever_
  local function add(name, from)
    if not name or IsSecret(name) or #out >= MAX_SUGGEST then return end
    local short = shortName(name)
    if seen[short] or short == me or short == UnitName("player") then return end
    if prefix == "" or short:lower():sub(1, #prefix) == prefix then
      seen[short] = true
      table.insert(out, { value = short, label = short, hint = from })
    end
  end
  for _, name in ipairs(self.db.recentNames or {}) do add(name, "recent") end
  local group = IsInRaid() and "raid" or "party"
  for i = 1, (IsInRaid() and 40 or 4) do
    local unit = group .. i
    if UnitExists(unit) then add(GetUnitName(unit, true), "group") end
  end
  for _, p in ipairs(peopleOnline()) do
    if #out >= MAX_SUGGEST then break end
    add(p[1], p[2])
  end
  return out
end

function M:CommandMatches(prefix)
  local out = {}
  prefix = prefix:lower()
  for _, list in ipairs({ COMMANDS, #prefix > 1 and emoteCommands() or nil }) do
    for _, c in ipairs(list) do
      if #out >= MAX_SUGGEST then return out end
      if c[1]:sub(1, #prefix) == prefix and c[1] ~= prefix then
        table.insert(out, { value = c[1], label = c[1], hint = c[2], command = true })
      end
    end
  end
  return out
end

function M:CreateSuggestBox()
  local box = CreateFrame("Frame", nil, UIParent, "BackdropTemplate")
  box:SetFrameStrata("FULLSCREEN") -- over the chat, which a controller raises to DIALOG
  Theme:ApplyBackdrop(box, "panel")
  Theme:CreateShadow(box, 2)
  box:Hide()
  box.rows = {}
  self.suggestBox = box
  return box
end

function M:HideSuggestions()
  local open = self.suggestions ~= nil
  if self.suggestBox then self.suggestBox:Hide() end
  self.suggestions = nil
  if open then self:ApplyArrowKeys() end -- arrows walk the sent lines again
end

function M:HighlightSuggestion()
  local box = self.suggestBox
  if not (box and self.suggestions) then return end
  for i, row in ipairs(box.rows) do
    row.selected = i == self.suggestIndex
    row.bg:SetShown(row.selected)
  end
end

function M:MoveSuggestion(delta)
  local n = self.suggestions and #self.suggestions or 0
  if n == 0 then return end
  self.suggestIndex = ((self.suggestIndex or 1) - 1 + delta) % n + 1
  self:HighlightSuggestion()
end

function M:AcceptSuggestion(eb, item)
  if not item then return end
  local text
  if item.command then
    text = item.value .. " "
  else
    local cmd = (eb:GetText() or ""):match("^(/%S+)%s") or "/w"
    text = cmd .. " " .. item.value .. " "
  end
  self:HideSuggestions()
  eb:SetText(text)
  eb:SetCursorPosition(#text)
end

function M:UpdateSuggestions(eb)
  local text = eb:GetText()
  if IsSecret(text) or not text or not eb:HasFocus() then self:HideSuggestions() return end
  local list
  local cmd, partial = text:match("^(/%a+)%s+(%S*)$")
  if cmd then
    cmd = cmd:lower()
    if cmd == "/w" or cmd == "/whisper" or cmd == "/t" or cmd == "/tell" or cmd == "/inv" or cmd == "/invite" then
      list = self:NameMatches(partial)
    end
  elseif text:match("^/%S*$") then -- (any letters: a Russian client's commands)
    list = self:CommandMatches(text)
  end
  if not list or #list == 0 then self:HideSuggestions() return end

  local box = self.suggestBox or self:CreateSuggestBox()
  local ROW, W = 24, 220
  for i, item in ipairs(list) do
    local row = box.rows[i]
    if not row then
      row = CreateFrame("Button", nil, box)
      row:SetSize(W, ROW)
      row.bg = row:CreateTexture(nil, "BACKGROUND")
      row.bg:SetAllPoints()
      row.bg:SetColorTexture(Theme:Color("raisedHover"))
      row.label = Theme:CreateFontString(row, 12)
      row.label:SetPoint("LEFT", 10, 0)
      row.hint = Theme:CreateFontString(row, 11)
      row.hint:SetPoint("RIGHT", -10, 0)
      row.hint:SetTextColor(Theme:Color("textMuted"))
      row:SetScript("OnEnter", function() row.bg:Show() end)
      row:SetScript("OnLeave", function() row.bg:SetShown(row.selected) end)
      box.rows[i] = row
    end
    row:SetPoint("TOPLEFT", box, "TOPLEFT", 4, -4 - (i - 1) * ROW)
    row.label:SetText(item.label)
    row.label:SetTextColor(Theme:Color(item.command and "text" or "plateHostileName"))
    row.hint:SetText(item.hint)
    row:SetScript("OnClick", function() self:AcceptSuggestion(eb, item) end)
    row:Show()
  end
  for i = #list + 1, #box.rows do box.rows[i]:Hide() end
  box:SetSize(W + 8, #list * ROW + 8)
  box:ClearAllPoints()
  box:SetPoint("BOTTOMLEFT", eb, "TOPLEFT", 0, 6)
  box:Show()
  self.suggestions = list
  self.suggestIndex = 1 -- new text, new list: back to the first
  self:HighlightSuggestion()
  -- plain Up / Down now move through the list (sent lines still with Alt)
  if eb.SetAltArrowKeyMode then eb:SetAltArrowKeyMode(true) end
end

--------------------------------------------------------------------------
-- History across reloads
--------------------------------------------------------------------------

function M:SetupHistory()
  local eb = _G.ChatFrame1EditBox
  if not eb or not eb.AddHistoryLine then return end
  local history = self.db.history
  local replaying = true
  for _, line in ipairs(history) do eb:AddHistoryLine(line) end
  replaying = false
  hooksecurefunc(eb, "AddHistoryLine", function(_, line)
    if replaying or IsSecret(line) or type(line) ~= "string" or line == "" then return end
    table.insert(history, line)
    while #history > HISTORY_MAX do table.remove(history, 1) end
  end)
end

function M:SetupInput()
  -- whispers started on purpose keep their person: a name clicked in chat,
  -- Whisper in a player menu or the friends list, R to reply
  local function told() self.tellClickAt = GetTime() end
  if SetItemRef then
    hooksecurefunc("SetItemRef", function(link, _, button)
      if IsSecret(link) or type(link) ~= "string" or IsModifierKeyDown() then return end
      if button == "RightButton" then return end
      if link:find("^player:") or link:find("^BNplayer:") then told() end
    end)
  end
  for _, name in ipairs({ "SendTell", "SendBNetTell", "ReplyTell", "ReplyTell2" }) do
    if type(ChatFrameUtil[name]) == "function" then hooksecurefunc(ChatFrameUtil, name, told) end
  end
  -- Tab / Shift+Tab: next / previous channel (Blizzard's own Tab completion
  -- of names in /w still works: commands are left alone)
  if ChatEdit_CustomTabPressed then
    hooksecurefunc("ChatEdit_CustomTabPressed", function(eb)
      if not (eb and eb.shards) then return end
      if self.suggestions and self.suggestBox and self.suggestBox:IsShown() then
        local first = self.suggestions[self.suggestIndex or 1] or self.suggestions[1] -- the highlighted one
        C_Timer.After(0, function() self:AcceptSuggestion(eb, first) end) -- after Blizzard's own completion
        return
      end
      self:CycleChannel(eb, IsShiftKeyDown() and -1 or 1)
    end)
  end
  self:SetupHistory()
end
