local ns = Shards -- the core's namespace (this file is part of a load-on-demand pack)

-- Player names in chat: pointing at one shows a small card with what the
-- game already knows about that player, like shift-click (/who) but without
-- asking the server (the game only sends /who on a click or key press):
--   Thrall                       (class colour)
--   Level 42 Orc Shaman
--   <Horde Heroes>
--   Stranglethorn Vale · 3 min ago
-- Where it comes from, freshest first:
--   live    your group, guild roster, friends list (level and zone right now)
--   who     /who results, shift-click included (kept with their time)
--   seen    players you targeted, pointed at or saw a nameplate of
--   chat    every chat line carries the sender's GUID: class and race
-- Kept for the session only.

local M = ns:GetModule("Chat")
local Theme = ns.Theme
local Plain = ns.Compat.Plain
local IsSecret = ns.Compat.IsSecret

local players = {} -- by key (name, "-Realm" only for other realms)
local count = 0
local MAX = 800

local CHAT_EVENTS = {
  "CHAT_MSG_SAY", "CHAT_MSG_YELL", "CHAT_MSG_EMOTE", "CHAT_MSG_TEXT_EMOTE",
  "CHAT_MSG_GUILD", "CHAT_MSG_OFFICER",
  "CHAT_MSG_PARTY", "CHAT_MSG_PARTY_LEADER", "CHAT_MSG_RAID", "CHAT_MSG_RAID_LEADER",
  "CHAT_MSG_INSTANCE_CHAT", "CHAT_MSG_INSTANCE_CHAT_LEADER",
  "CHAT_MSG_WHISPER", "CHAT_MSG_CHANNEL",
}

-- one spelling per player: "Name" on your realm, "Name-Realm" elsewhere
local function key(name)
  name = Plain(name)
  if type(name) ~= "string" or name == "" then return nil end
  if Ambiguate then return Ambiguate(name, "none") end
  return name
end

local function record(name)
  local k = key(name)
  if not k then return nil end
  local p = players[k]
  if not p then
    if count >= MAX then -- drop the oldest half
      local list = {}
      for n, q in pairs(players) do list[#list + 1] = { n, q.touched or 0 } end
      table.sort(list, function(a, b) return a[2] < b[2] end)
      for i = 1, math.floor(#list / 2) do players[list[i][1]] = nil end
      count = #list - math.floor(#list / 2)
    end
    p = {}
    players[k] = p
    count = count + 1
  end
  p.touched = GetTime()
  return p
end

local function str(v)
  v = Plain(v)
  if type(v) == "string" and v ~= "" then return v end
end

local function num(v)
  v = Plain(v)
  if type(v) == "number" and v > 0 then return v end
end

--------------------------------------------------------------------------
-- Collecting
--------------------------------------------------------------------------

local function fromGUID(p, guid)
  guid = str(guid)
  if not guid or not GetPlayerInfoByGUID or not guid:find("^Player%-") then return end
  p.guid = guid
  local ok, className, classFile, race = pcall(GetPlayerInfoByGUID, guid)
  if not ok then return end
  p.class = str(className) or p.class
  p.classFile = str(classFile) or p.classFile
  p.race = str(race) or p.race
end

local function fromChat(sender, guid)
  if IsSecret(sender, guid) then return end
  local p = record(sender)
  if p and not p.classFile then fromGUID(p, guid) end
end

local function fromUnit(unit)
  if not Plain(UnitIsPlayer(unit)) then return end
  local name = str(ns.Compat.UnitChatName(unit)) -- "First Surname" on _forever_, like chat senders
  if not name then return end
  local p = record(name)
  if not p then return end
  local className, classFile = UnitClass(unit)
  p.class = str(className) or p.class
  p.classFile = str(classFile) or p.classFile
  p.race = str((UnitRace(unit))) or p.race
  p.seenLevel = num(UnitLevel(unit)) or p.seenLevel
  local guild = GetGuildInfo(unit)
  if str(guild) then p.guild = str(guild) end
  p.seenZone = str(GetRealZoneText and GetRealZoneText()) or p.seenZone
  p.seenAt = GetTime()
end

-- /who results (also what a shift-click on a name asks for)
local function whoCount() return C_FriendList.GetNumWhoResults() or 0 end

local function whoInfo(i)
  local w = C_FriendList.GetWhoInfo(i)
  if w then return w.fullName, w.fullGuildName, w.level, w.raceStr, w.classStr, w.area, w.filename end
end

local function fromWho()
  local now = GetTime()
  local changed
  for i = 1, whoCount() do
    local name, guild, level, race, className, zone, classFile = whoInfo(i)
    local p = record(name)
    if p then
      p.whoLevel = num(level)
      p.whoZone = str(zone)
      p.guild = str(guild) -- nil: /who says no guild
      p.race = str(race) or p.race
      p.class = str(className) or p.class
      p.classFile = str(classFile) or p.classFile
      p.whoAt = now
      changed = true
    end
  end
  if changed then M:RefreshPlayerTip() end
end

--------------------------------------------------------------------------
-- Live sources, read on hover: group, guild, friends
--------------------------------------------------------------------------

local function fromGroup(k)
  if not IsInGroup or not IsInGroup() then return end
  local raid = IsInRaid and IsInRaid()
  local n = GetNumGroupMembers and GetNumGroupMembers() or 0
  for i = 1, raid and n or (n - 1) do
    local unit = (raid and "raid" or "party") .. i
    local name = str(ns.Compat.UnitChatName(unit))
    if name and key(name) == k then
      local zone
      if raid and GetRaidRosterInfo then zone = str((select(7, GetRaidRosterInfo(i)))) end
      local className, classFile = UnitClass(unit)
      return { level = num(UnitLevel(unit)), zone = zone, class = str(className), classFile = str(classFile),
        race = str((UnitRace(unit))), online = Plain(UnitIsConnected(unit)) ~= false }
    end
  end
end

local function fromGuild(k)
  if not IsInGuild or not IsInGuild() or not GetGuildRosterInfo then return end
  for i = 1, (GetNumGuildMembers and GetNumGuildMembers() or 0) do
    local name, _, _, level, className, zone, _, _, online, _, classFile = GetGuildRosterInfo(i)
    if key(name) == k then
      return { level = num(level), zone = str(zone), class = str(className), classFile = str(classFile),
        online = Plain(online) and true or false, guild = str((GetGuildInfo("player"))) }
    end
  end
end

local function fromFriends(k)
  if not C_FriendList or not C_FriendList.GetNumFriends then return end
  for i = 1, C_FriendList.GetNumFriends() or 0 do
    local f = C_FriendList.GetFriendInfoByIndex(i)
    if f and key(f.name) == k then
      return { level = num(f.level), zone = str(f.area), class = str(f.className),
        online = Plain(f.connected) and true or false, guid = str(f.guid) }
    end
  end
end

--------------------------------------------------------------------------
-- The card
--------------------------------------------------------------------------

local function ago(t)
  local s = GetTime() - (t or 0)
  if s < 60 then return "just now" end
  if s < 3600 then return math.floor(s / 60) .. " min ago" end
  return math.floor(s / 3600) .. " h ago"
end

local function colorize(text, key)
  local r, g, b = Theme:Color(key)
  return string.format("|cff%02x%02x%02x%s|r", r * 255, g * 255, b * 255, text)
end

-- title and lines for a player, or nil when nothing is known
function M:PlayerCard(name)
  local k = key(name)
  if not k then return end
  local p = players[k] or {}
  local live = fromGroup(k) or fromGuild(k) or fromFriends(k)
  if live and live.guid and not p.classFile then
    local rec = record(k)
    if rec then fromGUID(rec, live.guid); p = rec end
  end

  local classFile = (live and live.classFile) or p.classFile
  local class = (live and live.class) or p.class
  local race = (live and live.race) or p.race
  local level, zone, when
  if live then
    level = live.level
    if live.online then zone = live.zone and ("Online · " .. live.zone) or "Online"
    else zone = "Offline" end
  end
  -- the fresher of /who and seen
  local whoAt, seenAt = p.whoAt or -1, p.seenAt or -1
  if not level then
    if whoAt >= seenAt and p.whoLevel then level, when = p.whoLevel, whoAt
    elseif p.seenLevel then level, when = p.seenLevel, seenAt end
  end
  if not zone then
    if whoAt >= seenAt and p.whoZone then zone = p.whoZone .. " · " .. ago(whoAt)
    elseif p.seenZone then zone = "Seen in " .. p.seenZone .. " · " .. ago(seenAt) end
  end
  local guild = (live and live.guild) or p.guild

  local lines = {}
  local who = {}
  if level then who[#who + 1] = "Level " .. level end
  if race then who[#who + 1] = race end
  if class then who[#who + 1] = class end
  if #who > 0 then lines[#lines + 1] = table.concat(who, " ") end
  if guild then lines[#lines + 1] = "<" .. guild .. ">" end
  if zone then lines[#lines + 1] = zone end
  if not level then lines[#lines + 1] = colorize("Shift-click for level and zone", "textMuted") end

  local short = Ambiguate and Ambiguate(k, "short") or k
  local r, g, b = Theme:ClassColor(classFile)
  local title = string.format("|cff%02x%02x%02x%s|r", r * 255, g * 255, b * 255, short)
  if short ~= k then title = title .. colorize(" (" .. k:match("%-(.+)$") .. ")", "textSecondary") end
  return title, table.concat(lines, "\n")
end

-- link: "player:Name-Realm:lineID:CHANNEL..."; owner: where the card sits
function M:ShowPlayerTip(owner, link)
  local name = link:match("^player:([^:]+)")
  if not name or name == "" then return end
  local title, text = self:PlayerCard(name)
  if not title then return end
  ns.Hint:Show(owner, title, text)
  self.playerTip = { owner = owner, name = name }
  return "player"
end

function M:HidePlayerTip(owner)
  ns.Hint:Hide(owner)
  self.playerTip = nil
end

-- new data arrived (a /who answer) while a card is up: show it
function M:RefreshPlayerTip()
  local t = self.playerTip
  if not t or ns.Hint.owner ~= t.owner then return end
  local title, text = self:PlayerCard(t.name)
  if title then ns.Hint:Show(t.owner, title, text) end
end

--------------------------------------------------------------------------
-- Setup
--------------------------------------------------------------------------

-- it listens only while player cards are on
function M:ApplyPlayers()
  local f = self.playersFrame
  if not f then return end
  f:UnregisterAllEvents()
  if self.db.playerTips == false then return end
  for _, e in ipairs(CHAT_EVENTS) do pcall(f.RegisterEvent, f, e) end
  for _, e in ipairs({ "WHO_LIST_UPDATE", "CHAT_MSG_SYSTEM", "UPDATE_MOUSEOVER_UNIT", "PLAYER_TARGET_CHANGED",
    "NAME_PLATE_UNIT_ADDED" }) do f:RegisterEvent(e) end
end

function M:SetupPlayers()
  local f = CreateFrame("Frame")
  -- the who list is read only after a /who went out (shift-click, /who,
  -- the Who window), so older results never look fresh
  local sentAt -- when the last /who went out; answers count for 5 s
  local function sent() sentAt = GetTime() end
  if C_FriendList and C_FriendList.SendWho then hooksecurefunc(C_FriendList, "SendWho", sent)
  elseif SendWho then hooksecurefunc("SendWho", sent) end
  local function waiting() return sentAt and GetTime() - sentAt < 5 end
  f:SetScript("OnEvent", function(_, event, a1, a2, ...)
    if event == "WHO_LIST_UPDATE" then
      if waiting() then sentAt = nil; fromWho() end
    elseif event == "CHAT_MSG_SYSTEM" then
      -- a short /who answer is printed here (the who list is filled too)
      if waiting() and type(a1) == "string" and not IsSecret(a1) and a1:find("|Hplayer:") then
        C_Timer.After(0, fromWho)
      end
    elseif event == "UPDATE_MOUSEOVER_UNIT" then
      fromUnit("mouseover")
    elseif event == "PLAYER_TARGET_CHANGED" then
      fromUnit("target")
    elseif event == "NAME_PLATE_UNIT_ADDED" then
      if type(a1) == "string" and not IsSecret(a1) then fromUnit(a1) end
    else -- chat: arg2 sender, arg12 GUID
      fromChat(a2, (select(10, ...)))
    end
  end)
  self.playersFrame = f
  self:ApplyPlayers()
  self:SetupWhoEcho()
end

--------------------------------------------------------------------------
-- /who answers where you asked: the game prints them as system lines, which
-- the Whisp / Guild / Group tabs don't show. A shift-click on a name (or a
-- /who typed) on such a tab gets the answer there too.
--------------------------------------------------------------------------

function M:SetupWhoEcho()
  local clickedFrame, clickedAt -- the window a name was shift-clicked in
  hooksecurefunc("SetItemRef", function(link, _, _, chatFrame)
    if IsSecret(link) or type(link) ~= "string" or not IsShiftKeyDown() then return end
    if link:find("^player:") and chatFrame and chatFrame.AddMessage then
      clickedFrame, clickedAt = chatFrame, GetTime()
    end
  end)

  local target, until_ -- the tab that gets the answer, and for how long
  local function sent()
    local frame = (clickedAt and GetTime() - clickedAt < 1) and clickedFrame or SELECTED_CHAT_FRAME
    clickedFrame, clickedAt = nil, nil
    if frame and frame.AddMessage and not M.Shows(frame, "SYSTEM") then
      target, until_ = frame, GetTime() + 5
    else
      target = nil
    end
  end
  if C_FriendList and C_FriendList.SendWho then hooksecurefunc(C_FriendList, "SendWho", sent)
  elseif SendWho then hooksecurefunc("SendWho", sent) end

  local f = CreateFrame("Frame")
  pcall(f.RegisterEvent, f, "CHAT_MSG_SYSTEM")
  f:SetScript("OnEvent", function(_, _, msg)
    if not target then return end
    if GetTime() > until_ then target = nil; return end
    if IsSecret(msg) or type(msg) ~= "string" then return end
    -- the answer: "[Thrall]: Level 42 Orc Shaman <Guild> - Zone", then the
    -- count ("1 player total", "0 players total": starts with the number)
    local player, total = msg:find("|Hplayer:") ~= nil, msg:match("^%d+ ") ~= nil
    if not (player or total) then return end
    local r, g, b = M.ChatColor("SYSTEM")
    pcall(target.AddMessage, target, msg, r, g, b)
    if total then target = nil end
  end)
end
