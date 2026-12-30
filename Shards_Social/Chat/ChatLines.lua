local ns = Shards -- the core's namespace (this file is part of a load-on-demand pack)

-- Chat lines: for each readable message, Shards builds the line itself
--   [21:04] G Thrall: anyone up for Deadmines?
-- short coloured channel tag, class-coloured name, neutral text, clickable
-- web links, mentions in amber with a sound. Done as a message filter: when
-- the text or sender is secret (instances, PvP) the filter steps aside and
-- Blizzard shows the message as usual. Same approach as NDui on this client.

local M = ns:GetModule("Chat")
local Theme = ns.Theme
local IsSecret = ns.Compat.IsSecret

local EVENTS = {
  "CHAT_MSG_SAY", "CHAT_MSG_YELL",
  "CHAT_MSG_GUILD", "CHAT_MSG_OFFICER",
  "CHAT_MSG_PARTY", "CHAT_MSG_PARTY_LEADER",
  "CHAT_MSG_RAID", "CHAT_MSG_RAID_LEADER",
  "CHAT_MSG_INSTANCE_CHAT", "CHAT_MSG_INSTANCE_CHAT_LEADER",
  "CHAT_MSG_WHISPER", "CHAT_MSG_WHISPER_INFORM",
  "CHAT_MSG_BN_WHISPER", "CHAT_MSG_BN_WHISPER_INFORM",
  "CHAT_MSG_CHANNEL",
  "CHAT_MSG_EMOTE", "CHAT_MSG_TEXT_EMOTE",
}

-- emotes read as part of the scene: "Thrall bows before you." (no tag, no
-- "Name:"), the name in class colour, the rest warm (chatEmote)
local EMOTES = { EMOTE = true, TEXT_EMOTE = true }

-- chat type -> short tag, full tag, colour token
local TAGS = {
  SAY = { "", "Say", "textSecondary" },
  YELL = { "Yell", "Yell", "plateHostileName" },
  GUILD = { "G", "Guild", "plateFriendlyName" },
  OFFICER = { "O", "Officer", "plateFriendlyName" },
  PARTY = { "P", "Party", "plateNeutralName" },
  PARTY_LEADER = { "PL", "Party Leader", "plateNeutralName" },
  PARTY_GUIDE = { "PG", "Party Guide", "plateNeutralName" },
  RAID = { "R", "Raid", "warning" },
  RAID_LEADER = { "RL", "Raid Leader", "warning" },
  INSTANCE_CHAT = { "I", "Instance", "plateNeutralName" },
  INSTANCE_CHAT_LEADER = { "IL", "Instance Leader", "plateNeutralName" },
  WHISPER = { "From", "From", "plateHostileName" },
  WHISPER_INFORM = { "To", "To", "plateHostileName" },
  BN_WHISPER = { "From", "From", "plateHostileName" },
  BN_WHISPER_INFORM = { "To", "To", "plateHostileName" },
}

-- channel base name -> short name
local CHANNELS = {
  General = "Gen", Trade = "Trade", LocalDefense = "Def", WorldDefense = "WDef",
  LookingForGroup = "LFG", GuildRecruitment = "GRec", Services = "Svc", Newcomers = "New",
}


--------------------------------------------------------------------------
-- Pieces
--------------------------------------------------------------------------

-- The time is a link: clicking it copies the line (plain text into the
-- input box, selected). Lines are kept by number, the last 500.
M.copyLines, M.copyNext = {}, 0

local function timestamp(db, id)
  if db.timestamps == "off" then return "" end
  local fmt = db.timestamps == "long" and "%H:%M:%S" or "%H:%M"
  return "|Hshardscopy:" .. id .. "|h|cff" .. M.Hex("chatTime") .. date(fmt) .. "|r|h "
end

-- chat text without colours, links and icons
function M.PlainText(text)
  text = text:gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|cn[^:]*:", ""):gsub("|r", "")
  text = text:gsub("|H.-|h(.-)|h", "%1"):gsub("|T.-|t", ""):gsub("|A.-|a", ""):gsub("||", "|")
  return text
end

local function urlLink(url)
  return "|Hurl:" .. url .. "|h|cff" .. M.Hex("chatLink") .. url .. "|r|h"
end

-- web addresses -> clickable (copy box); skipped inside other links
local function linkURLs(msg)
  if msg:find("|H", 1, true) then return msg end
  msg = msg:gsub("(%a+://[%w_/%.%?%%=~&%-'#:+]+)", urlLink)
  msg = msg:gsub("(%f[%w]www%.[%w_/%.%?%%=~&%-'#:+]+)", urlLink)
  return msg
end

-- case-insensitive pattern for a word
local function wordPattern(word)
  return (word:gsub("%a", function(c) return "[" .. c:upper() .. c:lower() .. "]" end)
    :gsub("[%(%)%.%%%+%-%*%?%^%$]", "%%%0"))
end

-- your name and the keywords; none while mentions are off
function M:BuildMentions()
  local list = {}
  if self.db.mentions then
    local me = UnitName("player")
    if me then table.insert(list, me) end
    for word in (self.db.keywords or ""):gmatch("[^,]+") do
      word = word:match("^%s*(.-)%s*$")
      if word ~= "" then table.insert(list, word) end
    end
  end
  self.mentionWords = list
end

-- returns the message with mentions marked, and whether there were any
local function markMentions(msg, words)
  local found = false
  local plain = msg:lower()
  for _, word in ipairs(words) do
    if plain:find(word:lower(), 1, true) then
      found = true
      if not msg:find("|H", 1, true) then -- don't break links
        msg = msg:gsub(wordPattern(word), "|cff" .. M.Hex("warning") .. "%0|r")
      end
    end
  end
  return msg, found
end

local function channelTag(db, channelString, channelIndex, channelBaseName)
  local name = channelBaseName
  if (not name or name == "") and ChatFrameUtil and ChatFrameUtil.ResolvePrefixedChannelName then
    name = ChatFrameUtil.ResolvePrefixedChannelName(channelString)
  end
  name = name or channelString or "?"
  local label
  if db.shortChannels then
    local base = name:match("^(%a+)") or name
    label = CHANNELS[base] or base:sub(1, 6)
  else
    label = name
  end
  return "|Hchannel:channel:" .. (channelIndex or 0) .. "|h|cff" .. M.ChatHex("CHANNEL", channelIndex) .. "[" .. label .. "]|r|h "
end

--------------------------------------------------------------------------
-- The filter
--------------------------------------------------------------------------

-- gear links get their item level after them: [Ironforge Breastplate] 24
local function itemLevels(msg)
  if not msg:find("|Hitem:", 1, true) then return msg end
  local instant = C_Item.GetItemInfoInstant
  local level = C_Item.GetDetailedItemLevelInfo
  if not instant or not level then return msg end
  return (msg:gsub("(|Hitem:[^|]+|h[^|]*|h|r)", function(link)
    local ok, _, _, _, equipLoc, _, classID = pcall(instant, link)
    if not ok or (classID ~= 2 and classID ~= 4) or not equipLoc or equipLoc == ""
      or equipLoc == "INVTYPE_BAG" or equipLoc == "INVTYPE_TABARD" or equipLoc == "INVTYPE_BODY" then
      return link
    end
    local okL, ilvl = pcall(level, link)
    if not okL or not ilvl or ilvl <= 1 then return link end
    return link .. " |cff" .. M.Hex("textMuted") .. ilvl .. "|r"
  end))
end

-- the same message from the same person within a minute folds into one
-- line with a count: the earlier line goes, the new one says ×3
local FOLD_SECONDS = 60
local folds, foldCount = {}, 0

local function fold(frame, key, line)
  if not frame.RemoveMessagesByPredicate then return line end
  local now = GetTime()
  local f = folds[key]
  if f and now - f.time < FOLD_SECONDS then
    local old = f.line
    -- the predicate gets the line's text; lines Blizzard drew can be secret, those stay
    frame:RemoveMessagesByPredicate(function(text) return not IsSecret(text) and text == old end)
    f.count = f.count + 1
    line = line .. " |cff" .. M.Hex("textSecondary") .. "×" .. f.count .. "|r"
    f.time, f.line = now, line
    return line
  end
  foldCount = foldCount + 1
  if foldCount > 400 then folds, foldCount = {}, 0 end
  folds[key] = { time = now, count = 1, line = line }
  return line
end

local seen, seenCount = {}, 0
local soundAt = 0

local function playSound(db)
  if not db.sound then return end
  local now = GetTime()
  if now < soundAt then return end
  soundAt = now + 4
  PlaySound(SOUNDKIT.TELL_MESSAGE)
end

-- is this message meant for this window? (Blizzard's own rules)
local function wanted(frame, chatType, chatGroup, sender, channelString, zoneChannelID, channelIndex, channelBaseName)
  -- the Group tab shows Say, Yell and emotes from your group only
  if (chatType == "SAY" or chatType == "YELL" or EMOTES[chatType]) and M.IsGroupTab(frame)
      and not M.InGroup(sender) then
    return false
  end
  if chatType == "CHANNEL" then
    if #channelString == 0 then return true end
    for index, value in pairs(frame.channelList or {}) do
      if #channelString > #value then
        if ((zoneChannelID or 0) > 0 and frame.zoneChannelList and frame.zoneChannelList[index] == zoneChannelID)
          or (value:upper() == (channelBaseName or ""):upper()) then
          return true
        end
      end
    end
    return false
  end
  local target
  if chatGroup == "WHISPER" or chatGroup == "BN_WHISPER" then
    target = (sender and sender:sub(1, 2) ~= "|K") and sender:upper() or sender
  end
  if FCFManager_ShouldSuppressMessage and FCFManager_ShouldSuppressMessage(frame, chatGroup, target) then
    return false
  end
  return true
end

-- recent allies (people you grouped with lately): a small two-figure mark
-- before the name, sized to the line and sat on its baseline
local function isRecentAlly(guid)
  local api = C_RecentAllies and C_RecentAllies.IsRecentAllyByGUID
  if not api or not guid or guid == UnitGUID("player") then return false end
  local ok, yes = pcall(api, guid)
  return ok and ns.Compat.Plain(yes) == true
end

local function allyIcon()
  local r, g, b = Theme:Color("textSecondary")
  return ("|T%sChat\\ally:0:0:0:-1:64:64:0:64:0:64:%d:%d:%d|t "):format(M.TEX,
    math.floor(r * 255 + 0.5), math.floor(g * 255 + 0.5), math.floor(b * 255 + 0.5))
end

local function filter(frame, event, msg, sender, language, channelString, target, flags, zoneChannelID,
                      channelIndex, channelBaseName, languageID, lineID, senderGUID, bnSenderID, isMobile,
                      isSubtitle, hideSenderInLetterbox, suppressRaidIcons)
  -- secret text or sender: leave it to Blizzard, untouched
  if IsSecret(msg, sender, channelString, flags, senderGUID) then return end
  local db = M.db
  -- no sender (vehicle / scripted emotes like "The robot handled that bump poorly"): nobody to
  -- link, and an empty name makes a broken |Hplayer::...| link: let Blizzard draw it
  if not db or not msg or not sender or sender == "" then return end

  -- each line once per window (other addons may re-run filters)
  if lineID and lineID > 0 then
    local key = frame:GetName() .. lineID
    if seen[key] then return true end
    seen[key] = true
    seenCount = seenCount + 1
    if seenCount > 300 then seen, seenCount = {}, 0 end
  end

  local chatType = event:sub(10)
  local chatGroup = ChatFrameUtil.GetChatCategory(chatType)
  if not wanted(frame, chatType, chatGroup, sender, channelString or "", zoneChannelID, channelIndex, channelBaseName) then
    return true
  end

  -- name: class colour (Blizzard's own decoration), as a clickable player link
  local coloredName = ChatFrameUtil.GetDecoratedSenderName(event, msg, sender, language, channelString, target, flags,
    zoneChannelID, channelIndex, channelBaseName, languageID, lineID, senderGUID, bnSenderID, isMobile)
  if IsSecret(coloredName) or not coloredName then return end -- class colour secret: Blizzard draws it
  -- Blizzard's recent-ally atlas sits off the baseline: drop it, ours goes before the name
  coloredName = coloredName:gsub("|A:[^|]*[Aa]ll[iy][^|]*|a%s*", "")
  local pflag = ChatFrameUtil.GetPFlag and ChatFrameUtil.GetPFlag(flags, zoneChannelID, channelIndex) or ""
  if IsSecret(pflag) then pflag = "" end
  if isRecentAlly(senderGUID) then pflag = pflag .. allyIcon() end
  local nameLink
  if chatType == "BN_WHISPER" or chatType == "BN_WHISPER_INFORM" then
    nameLink = GetBNPlayerLink(sender, coloredName, bnSenderID, lineID, chatGroup, 0)
  else
    nameLink = GetPlayerLink(sender, coloredName, lineID, chatGroup, 0)
  end

  -- body
  local body = msg
  if C_ChatInfo and C_ChatInfo.ReplaceIconAndGroupExpressions then
    body = C_ChatInfo.ReplaceIconAndGroupExpressions(body, suppressRaidIcons)
  end
  if RemoveExtraSpaces then body = RemoveExtraSpaces(body) end
  if db.webLinks ~= false then body = linkURLs(body) end
  if db.itemLevels ~= false then body = itemLevels(body) end

  local own = senderGUID and senderGUID == UnitGUID("player")
  local mentioned = false
  if not own and M.mentionWords and #M.mentionWords > 0 and chatGroup ~= "WHISPER" and chatGroup ~= "BN_WHISPER" then
    body, mentioned = markMentions(body, M.mentionWords)
  end

  -- tag
  local tag = ""
  if chatType == "CHANNEL" then
    tag = channelTag(db, channelString, channelIndex, channelBaseName)
  else
    local t = TAGS[chatType]
    local label = t and (db.shortChannels and t[1] or t[2]) or ""
    if label ~= "" then tag = "|cff" .. M.ChatHex(chatType) .. "[" .. label .. "]|r " end
  end

  M.copyNext = M.copyNext + 1
  local copyId = M.copyNext
  local content
  local r, g, b
  if EMOTES[chatType] then
    if chatType == "TEXT_EMOTE" then
      -- the game's sentence already holds the name ("Thrall waves at you."): link it in place
      local short = sender:match("^[^%-]+") or sender
      local s, e = body:find(short, 1, true)
      content = s and (body:sub(1, s - 1) .. pflag .. nameLink .. body:sub(e + 1)) or body
    else
      content = pflag .. nameLink .. " " .. body
    end
    r, g, b = Theme:Color("chatEmote")
    if own then r, g, b = r * 0.8, g * 0.8, b * 0.8 end -- yours a little quieter
  else
    content = tag .. pflag .. nameLink .. ": " .. body
    r, g, b = M.ChatColor(chatType, channelIndex) -- the channel's classic colour, softened
  end
  M.copyLines[copyId] = content
  M.copyLines[copyId - 500] = nil
  local line = timestamp(db, copyId) .. (mentioned and ("|cff" .. M.Hex("warning") .. "•|r ") or "") .. content
  local info = (chatType == "CHANNEL" and channelIndex and ChatTypeInfo["CHANNEL" .. channelIndex])
    or ChatTypeInfo[chatType] or ChatTypeInfo.SYSTEM
  if db.foldRepeats ~= false and chatGroup ~= "WHISPER" and chatGroup ~= "BN_WHISPER" and not own then
    line = fold(frame, frame:GetName() .. "\0" .. sender .. "\0" .. msg, line)
  end
  frame:AddMessage(line, r, g, b, info and info.id)

  -- people you whisper with come first in name suggestions
  if (chatType == "WHISPER" or chatType == "WHISPER_INFORM") and M.NoteName then M:NoteName(sender) end
  -- the whisper tab's input goes to whoever you last talked with, either way
  if (chatGroup == "WHISPER" or chatGroup == "BN_WHISPER") and not (lineID and lineID >= 900000000) then -- not /shards chat test
    M.lastWhisper = { sender, chatGroup }
  end

  -- what Blizzard would have done besides drawing the line
  if chatType == "WHISPER" or chatType == "BN_WHISPER" then
    if ChatFrameUtil.SetLastTellTarget then pcall(ChatFrameUtil.SetLastTellTarget, sender, chatType) end
    -- the sound comes from SetupWhisperSound (also for lines Blizzard draws)
  elseif mentioned then
    playSound(db)
    if not frame:IsVisible() then M:SetTabAlert(frame, true) end
  end
  if ChatFrameUtil.FlashTabIfNotShown then
    pcall(ChatFrameUtil.FlashTabIfNotShown, frame, info, chatType, chatGroup, target)
  end
  return true
end

--------------------------------------------------------------------------
-- Links: web addresses open a copy box
--------------------------------------------------------------------------

local function onItemRef(link)
  if IsSecret(link) or type(link) ~= "string" then return end
  local copyId = tonumber(link:match("^shardscopy:(%d+)$") or "")
  local url = link:match("^url:(.+)$")
  if copyId then
    url = M.copyLines[copyId] and M.PlainText(M.copyLines[copyId])
  end
  if not url then return end
  local eb = ChatFrameUtil.ChooseBoxForSend()
  if eb then
    eb:Show()
    eb:SetText(url)
    eb:SetFocus()
    eb:HighlightText()
  end
end

--------------------------------------------------------------------------
-- Group news on the Group tab: joins and leaves, quest sharing, leader,
-- loot rules, invites. The game says these as system lines ("Thrall joins
-- the party.", "Thrall has accepted your quest.") or as the text at the top
-- of the screen; the Group tab shows neither. They are added there with a
-- mark: green + joined, grey - left, amber ! quest, grey * other. Joins and
-- leaves play a soft sound. A Group tab that already shows system lines
-- doesn't get those twice.
--------------------------------------------------------------------------

-- the game's sentences (client language) -> patterns, by kind. A name this
-- client lacks is skipped.
local NEWS_STRINGS = {
  joined = { "ERR_JOINED_GROUP_S", "ERR_RAID_MEMBER_ADDED_S", "ERR_INSTANCE_GROUP_ADDED_S", "ERR_RAID_YOU_JOINED" },
  left = { "ERR_LEFT_GROUP_S", "ERR_RAID_MEMBER_REMOVED_S", "ERR_INSTANCE_GROUP_REMOVED_S", "ERR_LEFT_GROUP_YOU",
    "ERR_RAID_YOU_LEFT", "ERR_GROUP_DISBANDED", "ERR_UNINVITE_YOU" },
  quest = { "ERR_QUEST_PUSH_SUCCESS_S", "ERR_QUEST_PUSH_ACCEPTED_S", "ERR_QUEST_PUSH_DECLINED_S",
    "ERR_QUEST_PUSH_BUSY_S", "ERR_QUEST_PUSH_ALREADY_DONE_S", "ERR_QUEST_PUSH_ALREADY_DONE_TODAY_S",
    "ERR_QUEST_PUSH_ONQUEST_S", "ERR_QUEST_PUSH_INVALID_S", "ERR_QUEST_PUSH_INVALID_TO_RECIPIENT_S",
    "ERR_QUEST_PUSH_LOG_FULL_S", "ERR_QUEST_PUSH_DEAD_S", "ERR_QUEST_PUSH_TOO_FAR_S",
    "ERR_QUEST_PUSH_NOT_IN_PARTY_S", "ERR_QUEST_PUSH_NOT_ALLOWED_S", "ERR_QUEST_PUSH_TIMER_EXPIRED_S",
    "ERR_QUEST_PUSH_CLASS_S", "ERR_QUEST_PUSH_RACE_S", "ERR_QUEST_PUSH_LOW_LEVEL_S", "ERR_QUEST_PUSH_HIGH_LEVEL_S",
    "ERR_QUEST_PUSH_EXPANSION_S", "ERR_QUEST_PUSH_NOT_DAILY_S", "ERR_QUEST_PUSH_DIFFERENT_SERVER_DAILY_S",
    "ERR_QUEST_PUSH_NEW_PLAYER_EXPERIENCE_S" },
  info = { "ERR_NEW_LEADER_S", "ERR_NEW_LEADER_YOU", "ERR_SET_LOOT_FREEFORALL", "ERR_SET_LOOT_ROUNDROBIN",
    "ERR_SET_LOOT_MASTER", "ERR_SET_LOOT_GROUP", "ERR_SET_LOOT_NBG", "ERR_SET_LOOT_PERSONAL",
    "ERR_SET_LOOT_THRESHOLD_S", "ERR_PARTY_CONVERTED_TO_RAID", "ERR_RAID_CONVERTED_TO_PARTY",
    "ERR_INVITE_PLAYER_S", "ERR_DECLINE_GROUP_S", "ERR_ALREADY_IN_GROUP_S",
    "ERR_DUNGEON_DIFFICULTY_CHANGED_S", "ERR_RAID_DIFFICULTY_CHANGED_S" },
}
local newsPatterns
local newsByName = {} -- [string's name] = kind: screen texts come with it
for kind, names in pairs(NEWS_STRINGS) do
  for _, name in ipairs(names) do newsByName[name] = kind end
end

local function buildNewsPatterns()
  newsPatterns = {}
  for kind, names in pairs(NEWS_STRINGS) do
    for _, name in ipairs(names) do
      local s = _G[name]
      if type(s) == "string" and s ~= "" and not IsSecret(s) then
        local p = s:gsub("([%(%)%.%%%+%-%*%?%[%]%^%$])", "%%%1"):gsub("%%%%s", ".+"):gsub("%%%%%d%%%$s", ".+")
        p = p:gsub("%%%%d", "%%d+")
        table.insert(newsPatterns, { "^" .. p .. "$", kind })
      end
    end
  end
end

local function newsKind(msg)
  if not newsPatterns then buildNewsPatterns() end
  for _, p in ipairs(newsPatterns) do
    if msg:match(p[1]) then return p[2] end
  end
end

local MARKS = { joined = { "+", "success" }, left = { "-", "textSecondary" }, quest = { "!", "warning" },
  info = { "*", "textSecondary" } }

-- first sound of the list this client has (joins and leaves only)
local NEWS_SOUNDS = {
  joined = { "IG_PLAYER_INVITE", "TELL_MESSAGE" },
  left = { "IG_PLAYER_INVITE_DECLINE", "IG_MAINMENU_CLOSE" },
}
local newsSoundAt = 0

local function newsSound(kind)
  local list = NEWS_SOUNDS[kind]
  if not list or not SOUNDKIT then return end
  local now = GetTime()
  if now < newsSoundAt then return end -- a raid filling up: one sound, not ten
  newsSoundAt = now + 1
  for _, name in ipairs(list) do
    if SOUNDKIT[name] then PlaySound(SOUNDKIT[name]) return end
  end
end

-- the same sentence can come as a system line and as screen text: once
local lastNews, lastNewsAt = nil, 0

-- system: the game already put this line in tabs that show system lines
function M:GroupNewsLine(msg, kind, system)
  local now = GetTime()
  if msg == lastNews and now - lastNewsAt < 2 then return end
  lastNews, lastNewsAt = msg, now
  local db = self.db
  if db.groupRoster ~= false then
    local info = ChatTypeInfo.SYSTEM
    local m = MARKS[kind] or MARKS.info
    local mark = "|cff" .. M.Hex(m[2]) .. m[1] .. "|r "
    for frame in pairs(self.frames) do
      if M.IsGroupTab(frame) and not (system and M.Shows(frame, "SYSTEM")) then
        M.copyNext = M.copyNext + 1
        local copyId = M.copyNext
        M.copyLines[copyId] = msg
        M.copyLines[copyId - 500] = nil
        local r, g, b = Theme:Color("textSecondary")
        frame:AddMessage(timestamp(db, copyId) .. mark .. msg, r, g, b, info and info.id)
      end
    end
  end
  if db.groupRosterSound ~= false then newsSound(kind) end
end

-- someone in your group shared a quest with you (the quest window opens):
-- the game has no sentence for it, so one of ours
local function sharedQuest(self)
  if not IsInGroup() or not UnitExists("questnpc") or not UnitIsPlayer("questnpc") then return end
  local who, title = UnitName("questnpc"), GetTitleText and GetTitleText()
  if IsSecret(who, title) or not who or not title or title == "" then return end
  self:GroupNewsLine(who .. " shares a quest: " .. title, "quest")
end

function M:SetupGroupNews()
  local f = CreateFrame("Frame")
  for _, e in ipairs({ "CHAT_MSG_SYSTEM", "UI_INFO_MESSAGE", "UI_ERROR_MESSAGE", "QUEST_DETAIL",
      "QUEST_ACCEPT_CONFIRM" }) do
    pcall(f.RegisterEvent, f, e)
  end
  f:SetScript("OnEvent", function(_, event, a1, a2)
    if IsSecret(a1, a2) then return end
    if event == "QUEST_DETAIL" then
      ns:SafeCall("Chat:news", sharedQuest, self)
      return
    elseif event == "QUEST_ACCEPT_CONFIRM" then -- an escort quest started by a group member
      if type(a1) == "string" and type(a2) == "string" then
        ns:SafeCall("Chat:news", self.GroupNewsLine, self, a1 .. " is starting a quest: " .. a2, "quest")
      end
      return
    end
    local msg, kind
    if event == "CHAT_MSG_SYSTEM" then
      msg = a1
      kind = type(msg) == "string" and newsKind(msg)
    else -- UI_*_MESSAGE: its number, the text
      msg, kind = a2, newsByName[(GetGameMessageInfo(a1)) or ""]
    end
    if kind then
      ns:SafeCall("Chat:news", self.GroupNewsLine, self, msg, kind, event == "CHAT_MSG_SYSTEM")
    end
  end)
end

--------------------------------------------------------------------------
-- Setup
--------------------------------------------------------------------------

function M:ApplyLines()
  self:BuildMentions()
  -- Blizzard's own lines (the secret ones) get the same time format
  local fmt = self.db.timestamps == "long" and "%H:%M:%S " or (self.db.timestamps == "short" and "%H:%M " or "none")
  self:SetCVar("showTimestamps", fmt)
  self:SetCVar("colorChatNamesByClass", self.db.classColors and "1" or "0")
end

-- Whispers: a sound and the taskbar flash for every whisper you receive,
-- whatever tab is in front, secret or not (the event's text isn't read)
local whisperSoundAt = 0

function M:SetupWhisperSound()
  local f = CreateFrame("Frame")
  pcall(f.RegisterEvent, f, "CHAT_MSG_WHISPER")
  pcall(f.RegisterEvent, f, "CHAT_MSG_BN_WHISPER")
  f:SetScript("OnEvent", function()
    if self.db.whisperSound == false then return end
    local now = GetTime()
    if now < whisperSoundAt then return end
    whisperSoundAt = now + 2
    if SOUNDKIT and SOUNDKIT.TELL_MESSAGE then PlaySound(SOUNDKIT.TELL_MESSAGE) end
    if FlashClientIcon then FlashClientIcon() end
  end)
end

function M:SetupLines()
  self:ApplyLines()
  self:SetupGroupNews()
  self:SetupWhisperSound()
  -- needs this client's chat helpers; without them Blizzard draws every line
  if not (ChatFrameUtil and ChatFrameUtil.GetChatCategory and ChatFrameUtil.GetDecoratedSenderName
      and GetPlayerLink) then
    return
  end
  for _, event in ipairs(EVENTS) do ChatFrameUtil.AddMessageEventFilter(event, filter) end
  hooksecurefunc("SetItemRef", onItemRef)
  -- NPCs talking on the Group tab: only inside a dungeon or raid (bosses'
  -- emotes and whispers always show). Blizzard draws these lines.
  local function npcFilter(frame)
    if M.IsGroupTab(frame) and not IsInInstance() then return true end
  end
  for _, event in ipairs({ "CHAT_MSG_MONSTER_SAY", "CHAT_MSG_MONSTER_YELL", "CHAT_MSG_MONSTER_EMOTE",
      "CHAT_MSG_MONSTER_WHISPER" }) do
    ChatFrameUtil.AddMessageEventFilter(event, npcFilter)
  end
end
--------------------------------------------------------------------------
-- Test (/shards chat test): one made-up line of each kind of chat in each
-- window that shows that kind (Group: party, raid, instance...). Shards
-- lines go through the same filter as real chat; the kinds Blizzard draws
-- itself (raid warnings, system lines) are added in the game's colour.
-- Blizzard's own event handler is not called: its arguments change between
-- clients and made-up ones break it.
--------------------------------------------------------------------------

local testLine = 0

function M:SimulateChat()
  local me = UnitName("player")
  local _, general = GetChannelName and GetChannelName(1)
  local samples = {
    { "SAY", "Anyone going to Deadmines?", "Thrall" },
    { "YELL", "Defias in the farm!", "Garrosh" },
    { "PARTY", "Pull after drink please", "Jaina" },
    { "PARTY_LEADER", "Ready check", "Anduin" },
    { "PARTY", "On my way", me, own = true },
    { "RAID", "Stack on the tank for this one", "Varian" },
    { "RAID_LEADER", "Pulling in 5", "Tyrande" },
    { "RAID_WARNING", "Tyrande: Move out of the fire!", blizzard = true },
    { "INSTANCE_CHAT", "gg, nice run", "Malfurion" },
    { "INSTANCE_CHAT_LEADER", "Next boss left side", "Sylvanas" },
    { "GUILD", "Guild bank has the herbs you asked for", "Bolvar" },
    { "OFFICER", "Invite night is Friday", "Uther" },
    { "WHISPER", "Hey, still need a healer?", "Velen" },
    { "WHISPER_INFORM", "Yes, inviting you now", "Velen" },
    { "EMOTE", "dances with joy.", "Thrall" },
    { "SYSTEM", "Jaina has come online.", blizzard = true },
  }
  if general then
    table.insert(samples, 3, { "CHANNEL", "WTS Linen Cloth, cheap", "Rexxar",
      channel = "1. " .. general, index = 1, base = general:match("^(%S+)") or general })
  end
  local category = ChatFrameUtil and ChatFrameUtil.GetChatCategory
  for _, s in ipairs(samples) do
    testLine = testLine + 1
    local chatType, event = s[1], "CHAT_MSG_" .. s[1]
    local group = category and category(chatType) or chatType
    for frame in pairs(self.frames) do
      if chatType == "CHANNEL" or M.Shows(frame, group) then
        if s.blizzard then
          local info = ChatTypeInfo[chatType] or ChatTypeInfo.SYSTEM
          frame:AddMessage(s[2], info.r, info.g, info.b, info.id)
        else
          local ok, err = pcall(filter, frame, event, s[2], s[3], "", s.channel or "", "", "", 0,
            s.index or 0, s.base or "", 0, 900000000 + testLine, s.own and UnitGUID("player") or nil, 0)
          if not ok then ns:LogError("Chat:test", err) end
        end
      end
    end
  end
  -- group news on the Group tab: a join, quest sharing, a new leader, a leave
  local join, leave = _G.ERR_JOINED_GROUP_S, _G.ERR_LEFT_GROUP_S
  local accepted, leader = _G.ERR_QUEST_PUSH_ACCEPTED_S, _G.ERR_NEW_LEADER_S
  if type(join) == "string" then self:GroupNewsLine(join:format("Jaina"), "joined") end
  self:GroupNewsLine("Thrall shares a quest: The Defias Brotherhood", "quest")
  if type(accepted) == "string" then self:GroupNewsLine(accepted:format("Jaina"), "quest") end
  if type(leader) == "string" then self:GroupNewsLine(leader:format("Jaina"), "info") end
  if type(leave) == "string" then
    C_Timer.After(1.2, function() self:GroupNewsLine(leave:format("Anduin"), "left") end)
  end
end
