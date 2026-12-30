local ns = Shards -- the core's namespace (this file is part of a load-on-demand pack)

-- Loot: its own small window (board "Loot · its own window").
--   hidden     a toast per drop, gone in 5 s
--   collapsed  one line: the latest pickup, as it came (no totals)
--   open       money this session, filters, and one timeline, newest first,
--              one row per pickup (never merged): item,
--              money and roll rows (a roll is one row from its start that
--              changes state in place and opens to everyone's rolls; the
--              winner's drop is that row). The filters (All / Mine / Group /
--              Rolls) only filter it. "Rows" tall, the wheel scrolls the rest
-- Rest and fade follow the shared idle rules (Core/Fade.lua). Only you open
-- the feed (a roll never does), so it stays open until you fold it.
-- Moves with Edit Mode.
-- A roll waiting for you is a card in the middle of the screen; once chosen
-- it leaves the middle; a collapsed feed stays collapsed (LootRolls.lua).
-- Sources: the game's loot messages (patterns built from its own strings, so
-- every language works), your loot window (your drops still show when the
-- messages are secret in instances), money changes and the roll events.

local Theme = ns.Theme
local IsSecret = ns.Compat.IsSecret
local Plain = ns.Compat.Plain

local FADE_SOURCE, FADE_OPACITY = ns.Fade.Rows({ desc = "How faint the feed gets when it fades.",
  enable = function(m) return m.db.fadeIdle ~= false end })

local M = ns:NewModule("Loot", {
  settings = {
    { section = "Feed", pad = "follow", layout = "loot", toggle = "feed",
      desc = "A small window of your drops, the group's and money, above the chat. Off: it stays hidden (rolls and toasts still show)." },
    { key = "idle", pad = "own", padDefault = "drop", type = "choice", label = "How it shows", enable = function(m) return m.db.feed ~= false end,
      desc = "Hidden: a drop only pops up for a moment. One line: the latest drop. Opens on a drop: the line opens into the list when you loot something and folds back a while after. Open: always the list.",
      default = "collapsed", options = { { "hidden", "Hidden" }, { "collapsed", "One line" }, { "drop", "Opens on a drop" }, { "open", "Open" } } },
    { key = "show", type = "toggle", label = "Record group loot",
      desc = "What the rest of your group loots goes in the feed too. Off: only your own drops.", default = true,
      get = function(m) return m.db.show ~= "mine" end,
      set = function(m, v) m.db.show = v and "all" or "mine" end },
    { key = "minQuality", type = "choice", label = "Lowest quality", desc = "Items below this quality are left out.",
      default = 1, options = { { 0, "Poor" }, { 1, "Common" }, { 2, "Uncommon" }, { 3, "Rare" }, { 4, "Epic" } } },
    { key = "rows", pad = false, type = "range", label = "Rows",
      desc = "How tall the open feed is, in drops; the wheel scrolls the rest.", min = 3, max = 20, step = 1 },
    ns.Fade.OpacityRow({ desc = "The feed, its line, the roll cards and the toasts." }),
    ns.Fade.IdleRow({ what = "The feed", back = "with a new drop or when you point at it" }),
    FADE_SOURCE, FADE_OPACITY,
    { key = "attach", pad = false, type = "toggle", label = "Sit above the chat",
      desc = "Right on top of the chat, as wide as it, until you move it in Edit Mode.", default = true },

    { section = "Roll cards", pad = "follow", toggle = "rollCards",
      desc = "One card per group roll, with a gear verdict, in place of Blizzard's roll frames: in the middle of the screen until you choose, then in the loot window (which opens) until the result. Move the middle stack in Edit Mode (Loot rolls)." },
    { key = "needConfirm", type = "toggle", label = "Need asks twice",
      desc = "The Need button wants a second click within 3 s, so a slip doesn't take an item someone else needs.",
      default = true },

    { section = "Toasts", pad = "follow", toggle = "toasts",
      desc = "A short toast for each new drop while the feed is hidden or one line; gone after 5 s." },

    { section = "Loot window", pad = "follow", toggle = "lootWindow", toggleReload = true,
      desc = "Shards' window for a corpse, chest or catch, in place of Blizzard's." },
    { key = "fastLoot", pad = "shared", type = "toggle", label = "Fast loot",
      desc = "Takes everything at once when auto loot applies; the window shows only what is left. Turns on the game's auto loot (put back when Loot or this is off).",
      default = true },
    { key = "lootAt", pad = false, type = "choice", label = "Open at",
      desc = "At the cursor, or at a fixed spot: drag the window by its title row to set it.",
      default = "cursor", options = { { "cursor", "Cursor" }, { "fixed", "Fixed spot" } } },
    (function()
      local row = ns.Settings.WindowRow("LootWindow", "Fixed spot", "the loot window")
      row.show = function(m) return m.db.lootAt == "fixed" end
      return row
    end)(),
    { key = "autoBind", type = "toggle", label = "Confirm bind on pickup when solo",
      desc = "Alone, items that bind when picked up are taken without asking. In a group the row asks for a second click.",
      default = true },
    { key = "leaveJunk", type = "toggle", label = "Leave junk", desc = "Fast loot leaves grey items behind.",
      default = false },

    { section = "Chat", pad = "follow" },
    { key = "chatLoot", type = "toggle", label = "Loot lines in chat",
      desc = "Off: loot and money lines leave your chat windows (the feed has them). They come back when this or Loot is off.",
      default = true },
  },
  defaults = {
    show = "all",         -- "mine" or "all" (the "Record group loot" row)
    filter = "all",       -- the feed's filter buttons
  },
  presets = {
    desktop = { rows = 6 },
    handheld = { rows = 4 },
  },
})

local POINTS = {
  desktop = { "BOTTOMLEFT", "BOTTOMLEFT", 24, 312 },  -- above the chat
  handheld = { "BOTTOMLEFT", "BOTTOMLEFT", 8, 162 },
}

local WIDTH = { desktop = 330, handheld = 244 } -- window width; handheld: as wide as the space beside the bars
local LINE_H = 32      -- collapsed line
local ROW_H = 38
local HEAD_H, FOOT_PAD = 38, 8 -- the open window's header, padding under the list
local KEEP = 60        -- rows kept in memory (the open feed scrolls through them)
M.LINE_H = LINE_H

local MEDIA = [[Interface\AddOns\Shards\Media\Textures\]]

--------------------------------------------------------------------------
-- Small helpers
--------------------------------------------------------------------------

-- money as "1 ● 79 ●": a drawn coin after each amount, tinted gold,
-- silver or copper (Media/Textures/Chat/coin)
local COIN = { gold = "230:184:74", silver = "201:201:207", copper = "184:115:74" }
local function coinIcon(kind)
  local r, g, b = COIN[kind]:match("(%d+):(%d+):(%d+)")
  return "|TInterface\\AddOns\\Shards\\Media\\Textures\\Chat\\coin:10:10:1:0:64:64:0:64:0:64:"
    .. r .. ":" .. g .. ":" .. b .. "|t"
end

local function coins(copper)
  copper = Plain(copper) or 0
  local g, s, c = math.floor(copper / 10000), math.floor(copper / 100) % 100, copper % 100
  local parts = {}
  if g > 0 then table.insert(parts, g .. " " .. coinIcon("gold")) end
  if s > 0 then table.insert(parts, s .. " " .. coinIcon("silver")) end
  if c > 0 and g == 0 then table.insert(parts, c .. " " .. coinIcon("copper")) end
  if #parts == 0 then return "0 " .. coinIcon("copper") end
  return table.concat(parts, "  ")
end
M.Coins = coins

-- the drawn money icon, warm gold (rows, the collapsed line, toasts)
local MONEY_ICON = MEDIA .. [[Chat\loot-money]]
function M.SetMoneyIcon(tex)
  tex:SetTexture(MONEY_ICON)
  tex:SetTexCoord(0, 1, 0, 1)
  tex:SetVertexColor(0.9, 0.72, 0.29)
end
function M.SetItemIcon(tex, icon)
  tex:SetTexture(icon or 134400)
  tex:SetTexCoord(0.08, 0.92, 0.08, 0.92)
  tex:SetVertexColor(1, 1, 1)
end

local function ago(t)
  local d = GetTime() - t
  if d < 60 then return "now" end
  if d < 3600 then return math.floor(d / 60) .. " m" end
  return math.floor(d / 3600) .. " h"
end

-- "[Linen Cloth]" link text without brackets, keeping its colour
local function linkLabel(link)
  return (link:gsub("|h%[(.-)%]|h", "|h%1|h"))
end

local getInfo = function(link)
  local f = C_Item.GetItemInfo
  if not f then return end
  return f(link)
end

local function itemLevel(link)
  local instant = C_Item.GetItemInfoInstant
  local level = C_Item.GetDetailedItemLevelInfo
  if not instant or not level then return nil end
  local ok, _, _, _, equipLoc, _, classID = pcall(instant, link)
  if not ok or (classID ~= 2 and classID ~= 4) or not equipLoc or equipLoc == ""
    or equipLoc == "INVTYPE_BAG" or equipLoc == "INVTYPE_TABARD" or equipLoc == "INVTYPE_BODY" then
    return nil
  end
  local okL, ilvl = pcall(level, link)
  return okL and ilvl and ilvl > 1 and ilvl or nil
end

-- icons the loot window showed, by link: currencies (honor...) the item and
-- currency lookups don't know still get the slot's own icon
local slotIcons = {}

local function iconOf(link)
  if not link then return nil end
  local instant = C_Item.GetItemInfoInstant
  if instant and link:find("|Hitem:", 1, true) then
    local ok, _, _, _, _, icon = pcall(instant, link)
    if ok and icon then return icon end
  end
  if link:find("|Hcurrency:", 1, true) and C_CurrencyInfo then
    local icon
    if C_CurrencyInfo.GetCurrencyInfoFromLink then
      local ok, info = pcall(C_CurrencyInfo.GetCurrencyInfoFromLink, link)
      icon = ok and info and info.iconFileID
    end
    local id = tonumber(link:match("|Hcurrency:(%d+)"))
    if not icon and id and C_CurrencyInfo.GetCurrencyInfo then
      local ok, info = pcall(C_CurrencyInfo.GetCurrencyInfo, id)
      icon = ok and info and info.iconFileID
    end
    if icon and icon ~= 0 then return icon end
  end
  -- same link minus its colour, as the chat message may carry it
  return slotIcons[link] or slotIcons[link:match("|H.-|h.-|h")]
end
M.IconOf = iconOf

local function qualityColor(q)
  if q and C_Item and C_Item.GetItemQualityColor then
    local r, g, b = C_Item.GetItemQualityColor(q)
    if r then return r, g, b end
  end
  local c = q and ITEM_QUALITY_COLORS and ITEM_QUALITY_COLORS[q]
  if c then return c.r, c.g, c.b end
  return 0.6, 0.6, 0.6
end

local function classColorName(name)
  if not name then return "?" end
  local short = Ambiguate and Ambiguate(name, "short") or name
  local _, class = UnitClass(short) -- known for people in your group
  local c = class and RAID_CLASS_COLORS and RAID_CLASS_COLORS[class]
  if c then return string.format("|cff%02x%02x%02x%s|r", c.r * 255, c.g * 255, c.b * 255, short) end
  return short
end

--------------------------------------------------------------------------
-- The game's loot sentences -> patterns (works in every language)
--------------------------------------------------------------------------

-- Modern clients start the roll sentences with a loot history link:
-- "|HlootHistory:%d|h[Loot]|h: %s has selected Greed for: %s". Its number would
-- become a capture and shift every field (the name read as the item), so the
-- link is cut from the game's strings and from each message before matching.
local function stripHistoryLink(s)
  return (s:gsub("^|HlootHistory:[^|]*|h.-|h:?%s*", ""))
end
M.StripHistoryLink = stripHistoryLink

-- "%s receives loot: %sx%d." -> pattern + the argument order of its captures
local function toPattern(fmt)
  if type(fmt) ~= "string" or fmt == "" then return nil end
  fmt = stripHistoryLink(fmt)
  local order = {}
  local p = fmt:gsub("([%(%)%.%+%-%*%?%[%]%^%$])", "%%%1")
  p = p:gsub("%%(%d)%%%$([sd])", function(i, t)
    table.insert(order, tonumber(i))
    return t == "d" and "(%d+)" or "(.-)"
  end)
  local n = #order
  p = p:gsub("%%([sd])", function(t)
    n = n + 1
    table.insert(order, n)
    return t == "d" and "(%d+)" or "(.-)"
  end)
  -- numbered arguments after a cut history link start at 2: count from 1
  local lo
  for _, i in ipairs(order) do lo = math.min(lo or i, i) end
  if lo and lo > 1 then
    for k, i in ipairs(order) do order[k] = i - (lo - 1) end
  end
  return "^" .. p .. "$", order
end

local function match(msg, entry)
  if not entry.pattern then return nil end
  local caps = { msg:match(entry.pattern) }
  if #caps == 0 then return nil end
  local args = {}
  for i, v in ipairs(caps) do args[entry.order[i]] = v end
  return args
end

-- kind, global string, field names in argument order
local SENTENCES = {
  -- rolls first (they mention items too)
  { "rolled", "LOOT_ROLL_ROLLED_NEED", { "roll", "item", "who" }, choice = "need" },
  { "rolled", "LOOT_ROLL_ROLLED_GREED", { "roll", "item", "who" }, choice = "greed" },
  { "rolled", "LOOT_ROLL_ROLLED_DE", { "roll", "item", "who" }, choice = "disenchant" },
  { "won", "LOOT_ROLL_YOU_WON", { "item" }, self = true },
  { "won", "LOOT_ROLL_WON", { "who", "item" } },
  { "allpassed", "LOOT_ROLL_ALL_PASSED", { "item" } },
  { "chose", "LOOT_ROLL_NEED_SELF", { "item" }, choice = "need", self = true },
  { "chose", "LOOT_ROLL_GREED_SELF", { "item" }, choice = "greed", self = true },
  { "chose", "LOOT_ROLL_PASSED_SELF", { "item" }, choice = "pass", self = true },
  { "chose", "LOOT_ROLL_PASSED_SELF_AUTO", { "item" }, choice = "pass", self = true },
  { "chose", "LOOT_ROLL_DISENCHANT_SELF", { "item" }, choice = "disenchant", self = true },
  { "chose", "LOOT_ROLL_NEED", { "who", "item" }, choice = "need" },
  { "chose", "LOOT_ROLL_GREED", { "who", "item" }, choice = "greed" },
  { "chose", "LOOT_ROLL_PASSED", { "who", "item" }, choice = "pass" },
  { "chose", "LOOT_ROLL_PASSED_AUTO", { "who", "item" }, choice = "pass" },
  { "chose", "LOOT_ROLL_DISENCHANT", { "who", "item" }, choice = "disenchant" },
  -- loot (multiple before single: the single pattern would swallow "x3")
  { "loot", "LOOT_ITEM_SELF_MULTIPLE", { "item", "count" }, self = true },
  { "loot", "LOOT_ITEM_SELF", { "item" }, self = true },
  { "loot", "LOOT_ITEM_PUSHED_SELF_MULTIPLE", { "item", "count" }, self = true },
  { "loot", "LOOT_ITEM_PUSHED_SELF", { "item" }, self = true },
  { "loot", "LOOT_ITEM_CREATED_SELF_MULTIPLE", { "item", "count" }, self = true },
  { "loot", "LOOT_ITEM_CREATED_SELF", { "item" }, self = true },
  { "loot", "LOOT_ITEM_MULTIPLE", { "who", "item", "count" } },
  { "loot", "LOOT_ITEM", { "who", "item" } },
  { "loot", "LOOT_ITEM_PUSHED_MULTIPLE", { "who", "item", "count" } },
  { "loot", "LOOT_ITEM_PUSHED", { "who", "item" } },
  { "loot", "CURRENCY_GAINED_MULTIPLE", { "item", "count" }, self = true },
  { "loot", "CURRENCY_GAINED", { "item" }, self = true },
}

local function buildSentences()
  for _, e in ipairs(SENTENCES) do
    e.pattern, e.order = toPattern(_G[e[2]])
    if e.order then
      -- captures come back by argument index; name them
      local named = {}
      for i, field in ipairs(e[3]) do named[i] = field end
      e.fields = named
    end
  end
end

local function parse(msg)
  for _, e in ipairs(SENTENCES) do
    local args = match(msg, e)
    if args then
      local out = { kind = e[1], choice = e.choice, self = e.self }
      for i, field in ipairs(e.fields) do out[field] = args[i] end
      return out
    end
  end
end

--------------------------------------------------------------------------
-- Feed
--------------------------------------------------------------------------

M.feed = {}           -- rows, newest first: { link | money, count, who, mine, time, quality }
M.session = 0         -- copper looted this session
M.rolls = {}          -- active and recently finished rolls, by roll id
-- something happened: full strength, the fold timer restarts
function M:Touch()
  if self.watch then self.watch:Wake() end
end

-- several redraws asked for in one frame (item info arriving): one redraw
function M:RenderSoon()
  if self.renderQueued then return end
  self.renderQueued = true
  C_Timer.After(0, function()
    self.renderQueued = nil
    self:Render()
  end)
end

-- a group roll: one row from its start, at its place in time; it changes
-- state in place (LootRolls.lua) and later becomes the winner's drop
function M:AddRollRow(roll)
  table.insert(self.feed, 1, { roll = roll, time = GetTime() })
  while #self.feed > KEEP do table.remove(self.feed) end
  self:Touch()
  self:Render()
end

function M:AddItem(link, count, who, mine)
  count = tonumber(count) or 1
  local _, _, quality = getInfo(link)
  -- the drop of a roll that just ended: that roll's row, not a new one
  local rd = self.RollRowFor and self:RollRowFor(link)
  if rd then
    rd.looted, rd.link, rd.count, rd.who, rd.mine, rd.quality = true, link, count, who, mine, quality
    self:Changed(rd)
    return
  end
  if quality and quality < (self.db.minQuality or 0) then return end
  if not mine and self.db.show == "mine" then return end
  -- every pickup is its own row, as it happened (×N only for a stack picked up at once)
  local row = { link = link, count = count, who = who, mine = mine, time = GetTime(), quality = quality }
  table.insert(self.feed, 1, row)
  while #self.feed > KEEP do table.remove(self.feed) end
  self:Changed(row)
end

function M:AddMoney(copper)
  if not copper or copper <= 0 then return end
  self.session = self.session + copper
  local row = { money = copper, who = ns.Compat.PlayerChatName(), mine = true, time = GetTime() }
  table.insert(self.feed, 1, row)
  while #self.feed > KEEP do table.remove(self.feed) end
  self:Changed(row)
end

function M:Changed(row)
  self:Touch()
  self.latest = row
  -- "Opens on a drop": by itself, so it folds back (Tick)
  if self.db.idle == "drop" and self.db.feed ~= false and self.state ~= "open" then self:SetState("open") end
  -- toasts while hidden or collapsed (the open window lists the drop already);
  -- when collapsed they stack above the line
  if self.ShowToast and row and self.state ~= "open" and self.db.toasts then self:ShowToast(row) end
  self:Render()
end

--------------------------------------------------------------------------
-- Events
--------------------------------------------------------------------------

-- your own drops from the loot window, in case the message is secret: kept
-- a moment and dropped if the message about it arrives
M.pending = {}

function M:OnLootOpened()
  self.slots = {}
  for i = 1, GetNumLootItems and GetNumLootItems() or 0 do
    local link = GetLootSlotLink(i)
    local texture, _, count = GetLootSlotInfo(i)
    if link and not IsSecret(link) then
      self.slots[i] = { link = link, count = Plain(count) or 1 }
      if texture and not IsSecret(texture) then
        slotIcons[link] = texture
        local bare = link:match("|H.-|h.-|h")
        if bare then slotIcons[bare] = texture end
      end
    end
  end
end

function M:OnLootSlotCleared(slot)
  local s = self.slots and self.slots[slot]
  if not s then return end
  self.slots[slot] = nil
  local p = { link = s.link, count = s.count }
  table.insert(self.pending, p)
  C_Timer.After(1.5, function()
    for i, q in ipairs(self.pending) do
      if q == p then
        table.remove(self.pending, i)
        self:AddItem(p.link, p.count, ns.Compat.PlayerChatName(), true)
        return
      end
    end
  end)
end

local function itemOnly(text)
  return text and text:match("(|c.-|H%a+:.-|h.-|h|r)") or text and text:match("(|H%a+:.-|h.-|h)")
end

function M:OnLootMessage(msg, _, _, _, _, _, _, _, _, _, _, guid)
  if IsSecret(msg) or type(msg) ~= "string" then return end
  local e = parse(stripHistoryLink(msg))
  if not e then
    if self.debug then ns:Printf("Loot: no pattern matched: %s", msg:gsub("|", "||")) end
    return
  end
  local link = itemOnly(e.item)
  local who = e.who
  local mine = e.self or (guid and not IsSecret(guid) and guid == UnitGUID("player"))
    or ns.Compat.IsPlayerName(who) -- "First Surname" on _forever_
  if mine then who = ns.Compat.PlayerChatName() end

  if e.kind == "loot" and link then
    -- a drop the loot window already announced: use the message instead
    for i, q in ipairs(self.pending) do
      if mine and q.link == link then table.remove(self.pending, i) break end
    end
    self:AddItem(link, e.count, who, mine)
  elseif link and self.RollMessage then
    self:RollMessage(e, link, who, mine)
  end
end

function M:OnMoney()
  local now = Plain(GetMoney())
  if not now then return end
  local before = self.money
  self.money = now
  -- money from looting: a rise next to a loot money message (either order)
  if before and now > before then
    if self.moneyMessageAt and GetTime() - self.moneyMessageAt < 2 then
      self.moneyMessageAt = nil
      self:AddMoney(now - before)
    else
      self.rise = { amount = now - before, time = GetTime() }
    end
  end
end

function M:OnMoneyMessage()
  local rise = self.rise
  if rise and GetTime() - rise.time < 2 then
    self.rise = nil
    self:AddMoney(rise.amount)
  else
    self.moneyMessageAt = GetTime()
  end
end

--------------------------------------------------------------------------
-- Window
--------------------------------------------------------------------------

local function pill(parent, layer)
  local p = {}
  for i, c in ipairs({ { 0, 0.25 }, { 0.25, 0.75 }, { 0.75, 1 } }) do
    local t = parent:CreateTexture(nil, layer or "BACKGROUND")
    t:SetTexture(MEDIA .. "pill")
    t:SetTexCoord(c[1], c[2], 0, 1)
    p[i] = t
  end
  function p:Fill(frame, height)
    local w = height / 2
    self[1]:SetSize(w, height); self[3]:SetSize(w, height)
    self[1]:SetPoint("LEFT", frame, "LEFT")
    self[3]:SetPoint("RIGHT", frame, "RIGHT")
    self[2]:SetPoint("TOPLEFT", self[1], "TOPRIGHT")
    self[2]:SetPoint("BOTTOMRIGHT", self[3], "BOTTOMLEFT")
  end
  function p:SetColor(r, g, b, a) for i = 1, 3 do self[i]:SetVertexColor(r, g, b, a or 1) end end
  function p:SetShown(on) for i = 1, 3 do self[i]:SetShown(on) end end
  return p
end

local function chevron(parent, up)
  local b = CreateFrame("Button", nil, parent)
  b:SetSize(20, 20)
  b.icon = b:CreateTexture(nil, "ARTWORK")
  b.icon:SetTexture(MEDIA .. [[Chat\down]])
  b.icon:SetSize(12, 12)
  b.icon:SetPoint("CENTER")
  if up then b.icon:SetRotation(math.pi) end
  b.icon:SetVertexColor(Theme:Color("textSecondary"))
  b:SetScript("OnEnter", function() b.icon:SetVertexColor(Theme:Color("text")) end)
  b:SetScript("OnLeave", function() b.icon:SetVertexColor(Theme:Color("textSecondary")) end)
  return b
end

-- the eye: always shown, or fading when idle (shared, Core/Fade.lua)
function M:MakePin(parent)
  return ns.Fade:Eye(parent, { module = self })
end

function M:CreateWindow()
  -- holder: what Edit Mode moves; the line and the window grow up from it
  local holder = CreateFrame("Frame", nil, UIParent)
  local W = WIDTH[ns.Input:Layout()] or WIDTH.desktop
  holder:SetSize(W, LINE_H)
  self.holder = holder
  -- by default right on top of the chat panel, same width, growing upward,
  -- moving with the chat; dragged in Edit Mode it keeps a spot of its own
  -- (Reset puts it back on the chat). Handheld: narrower than the chat, whose
  -- width would run into the player frame
  local narrow = ns.Input:Layout() == "handheld"
  local chat = ns:GetModule("Chat")
  local function chatPanel() return self.db.attach and chat and (chat.restPanel or chat.dockPanel) end
  local point = POINTS[ns.Input:Layout()] or POINTS.desktop
  local mover = ns.Movers:Register(holder, "loot", "Loot", point)
  mover.place = function(m, saved)
    local panel = chatPanel()
    local pw = panel and panel:GetWidth() or 0
    if narrow then pw = math.min(pw, W) end
    m:SetSize(pw > 0 and pw or W, LINE_H) -- keeps the chat's width when moved away
    if saved or not panel then return false end
    m:SetPoint("BOTTOMLEFT", panel, "TOPLEFT", 0, 8)
    if not narrow then m:SetPoint("BOTTOMRIGHT", panel, "TOPRIGHT", 0, 8) end
    return true
  end
  ns.Movers:RestorePosition(mover)
  holder:ClearAllPoints()
  holder:SetAllPoints(mover)

  -- collapsed line
  local line = CreateFrame("Button", nil, holder)
  line:SetAllPoints()
  -- square, like the windows around it
  local lineTex = line:CreateTexture(nil, "BACKGROUND")
  lineTex:SetAllPoints()
  line.bg = { SetColor = function(_, r, g, b, a) lineTex:SetColorTexture(r, g, b, a or 1) end }
  line.bg:SetColor(M.Background(self))
  Theme:CreateShadow(line, 1, "panel")
  -- the last three drops as small overlapping icons, newest in front
  line.icons = {}
  for i = 1, 3 do
    local t = line:CreateTexture(nil, "ARTWORK", nil, 4 - i)
    t:SetSize(22, 22)
    t:SetPoint("LEFT", 6 + (i - 1) * 14, 0)
    t:SetTexCoord(0.08, 0.92, 0.08, 0.92)
    line.icons[i] = t
  end
  line.icon = line.icons[1]
  line.name = Theme:CreateFontString(line, 12)
  line.name:SetPoint("LEFT", line.icons[1], "RIGHT", 8, 0)
  line.name:SetJustifyH("LEFT")
  line.toggle = chevron(line, true)
  line.toggle:SetPoint("RIGHT", -6, 0)
  line.pin = self:MakePin(line)
  line.pin:SetPoint("RIGHT", line.toggle, "LEFT", -2, 0)
  line.money = Theme:CreateFontString(line, 11)
  line.money:SetPoint("RIGHT", line.pin, "LEFT", -4, 0)
  line.name:SetPoint("RIGHT", line.money, "LEFT", -8, 0)
  line.name:SetWordWrap(false)
  local open = function() self:SetState("open", true) end
  line:SetScript("OnClick", open)
  line.toggle:SetScript("OnClick", open)
  ns.Kit:MouseOnly(line.toggle)
  -- the wheel up over the line opens it too (down does nothing: it is folded)
  line:EnableMouseWheel(true)
  line:SetScript("OnMouseWheel", function(_, delta) if delta > 0 then open() end end)
  line:SetScript("OnEnter", function()
    if self.latest and self.latest.link then self:ShowItemTip(line, self.latest.link) end
  end)
  line:SetScript("OnLeave", function() self:HideItemTip(line) end)
  self.line = line

  -- open window (grows up from the holder's bottom)
  local win = CreateFrame("Frame", nil, holder, "BackdropTemplate")
  win:SetPoint("BOTTOMLEFT", holder, "BOTTOMLEFT")
  win:SetPoint("BOTTOMRIGHT", holder, "BOTTOMRIGHT")
  win:SetFrameStrata("MEDIUM")
  win:EnableMouse(true)
  Theme:ApplyBackdrop(win, "panel")
  win:SetBackdropColor(M.Background(self))
  Theme:CreateShadow(win, 2)
  win:Hide()
  self.win = win

  win.title = Theme:CreateFontString(win, 13)
  win.title:SetPoint("TOPLEFT", 12, -12)
  win.title:SetText(LOOT or "Loot")
  win.sub = Theme:CreateFontString(win, 11)
  win.sub:SetPoint("LEFT", win.title, "RIGHT", 8, 0)
  win.sub:SetTextColor(Theme:Color("textMuted"))
  win.sub:SetText("")
  win.money = Theme:CreateFontString(win, 12)
  win.money:SetPoint("LEFT", win.sub, "RIGHT", 8, 0)
  win.collapse = chevron(win, false)
  win.collapse:SetPoint("TOPRIGHT", -8, -8)
  -- fold: to the rest state (the line when the rest state is open)
  local function fold()
    local idle = self:IdleState()
    self:SetState(idle == "open" and "collapsed" or idle, true)
  end
  win.collapse:SetScript("OnClick", fold)
  ns.Kit:MouseOnly(win.collapse)
  win.fold = fold
  win.clear = CreateFrame("Button", nil, win)
  win.clear:SetSize(40, 20)
  win.pin = self:MakePin(win)
  win.pin:SetPoint("RIGHT", win.collapse, "LEFT", -2, 0)
  win.clear:SetPoint("RIGHT", win.pin, "LEFT", -2, 0)
  win.clear.text = Theme:CreateFontString(win.clear, 11)
  win.clear.text:SetPoint("CENTER")
  win.clear.text:SetText("Clear")
  win.clear.text:SetTextColor(Theme:Color("textSecondary"))
  -- two steps: the first click asks ("Clear?" in amber for 3 s), the second clears
  local function resetClear()
    win.clear.armed = nil
    win.clear.text:SetText("Clear")
    win.clear.text:SetTextColor(Theme:Color("textSecondary"))
  end
  win.clear:SetScript("OnClick", function()
    if not win.clear.armed then
      win.clear.armed = true
      win.clear.text:SetText("Clear?")
      win.clear.text:SetTextColor(Theme:Color("warning"))
      C_Timer.After(3, function() if win.clear.armed then resetClear() end end)
      return
    end
    resetClear()
    -- everything goes but the rows of rolls still going
    for i = #self.feed, 1, -1 do
      local d = self.feed[i]
      if not (d.roll and not d.roll.done) then table.remove(self.feed, i) end
    end
    self.session = 0
    self.latest = nil
    self:Render()
  end)
  win.clear:SetScript("OnEnter", function()
    ns.Hint:Show(win.clear, win.clear.armed and "Click again to clear" or "Clear",
      not win.clear.armed and "The list and this session's money (rolls still going stay)" or nil)
  end)
  win.clear:SetScript("OnLeave", function() ns.Hint:Hide(win.clear) end)

  -- filters: icon buttons in the header (all, mine, group, rolls)
  win.filters = {}
  local prev = win.clear
  local defs = { { "rolls", "Rolls" }, { "group", "Group" }, { "mine", "Mine" }, { "all", "All" } }
  for _, f in ipairs(defs) do
    local b = CreateFrame("Button", nil, win)
    b:SetSize(22, 22)
    b.bg = pill(b, "BACKGROUND")
    b.bg:Fill(b, 22)
    b.bg:SetColor(1, 1, 1, 0.1)
    b.icon = b:CreateTexture(nil, "ARTWORK")
    b.icon:SetTexture(MEDIA .. [[Chat\loot-]] .. f[1])
    b.icon:SetSize(14, 14)
    b.icon:SetPoint("CENTER")
    -- Rolls: an amber dot while a roll you answered is still going
    b.dot = b:CreateTexture(nil, "OVERLAY")
    b.dot:SetTexture(MEDIA .. "pill")
    b.dot:SetSize(5, 5)
    b.dot:SetPoint("TOPRIGHT", -1, -1)
    b.dot:SetVertexColor(Theme:Color("warning"))
    b.dot:Hide()
    b:SetPoint("RIGHT", prev, "LEFT", -2, 0)
    b:SetScript("OnClick", function()
      self.db.filter = f[1]
      self:Render()
    end)
    b:SetScript("OnEnter", function()
      ns.Hint:Show(b, f[2])
    end)
    b:SetScript("OnLeave", function() ns.Hint:Hide(b) end)
    b.key = f[1]
    win.filters[f[1]] = b
    prev = b
  end
  -- a narrow feed (handheld): the money gives way to the buttons
  win.money:SetPoint("RIGHT", prev, "LEFT", -6, 0)
  win.money:SetJustifyH("LEFT")
  win.money:SetWordWrap(false)

  -- the body scrolls (many rolls in a raid): the rolls you answered, then the feed
  local scroll = CreateFrame("ScrollFrame", nil, win)
  scroll:SetPoint("TOPLEFT", 0, -38)
  scroll:SetPoint("BOTTOMRIGHT", 0, 8)
  scroll:EnableMouseWheel(true)
  local content = CreateFrame("Frame", nil, scroll)
  content:SetSize(W, 1)
  scroll:SetScrollChild(content)
  scroll:SetScript("OnSizeChanged", function(_, w) content:SetWidth(w) end)
  scroll:SetScript("OnMouseWheel", function(sf, delta)
    local v = sf:GetVerticalScroll() - delta * ROW_H * 2
    sf:SetVerticalScroll(math.max(0, math.min(v, sf:GetVerticalScrollRange())))
    self:UpdateScrollThumb()
  end)
  win.scroll, win.content = scroll, content
  -- a thin indicator on the right while there is more to see
  win.thumb = win:CreateTexture(nil, "OVERLAY")
  win.thumb:SetWidth(2)
  win.thumb:SetColorTexture(1, 1, 1, 0.25)
  win.thumb:Hide()

  -- the timeline: item, money and roll rows, newest first
  win.list = CreateFrame("Frame", nil, content)
  win.list:SetPoint("TOPLEFT")
  win.list:SetPoint("TOPRIGHT")
  win.list:SetHeight(1)
  win.rows = {}
  win.empty = Theme:CreateFontString(win.list, 11)
  win.empty:SetPoint("TOP", 0, -10)
  win.empty:SetTextColor(Theme:Color("textMuted"))
  win.empty:SetText("Nothing looted yet")

  -- the shared eye, quiet timer and fold (hovering the line or the window
  -- keeps it awake; so does a roll you answered that is still going)
  self.watch = ns.Fade:Watch({
    frame = holder, module = self,
    hovered = function() return holder:IsMouseOver() or (win:IsShown() and win:IsMouseOver()) end,
    busy = function() return self.RollPending and self:RollPending() or false end,
  })
end

function M:ShowItemTip(owner, link)
  if not link then return end
  owner.lootTip = ns.Hint:ShowLink(owner, link)
end

function M:HideItemTip(owner)
  ns.Hint:HideLink(owner, owner.lootTip)
  owner.lootTip = nil
end

function M:Row(i)
  local rows = self.win.rows
  if rows[i] then return rows[i] end
  local r = CreateFrame("Button", nil, self.win.list)
  r:SetHeight(ROW_H)
  r.icon = r:CreateTexture(nil, "ARTWORK")
  r.icon:SetSize(28, 28)
  r.icon:SetPoint("LEFT", 12, 0)
  r.icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
  r.qline = r:CreateTexture(nil, "OVERLAY")
  r.qline:SetHeight(2)
  r.qline:SetPoint("BOTTOMLEFT", r.icon, "BOTTOMLEFT")
  r.qline:SetPoint("BOTTOMRIGHT", r.icon, "BOTTOMRIGHT")
  r.qline:SetColorTexture(1, 1, 1, 1)
  r.name = Theme:CreateFontString(r, 12)
  r.name:SetPoint("TOPLEFT", r.icon, "TOPRIGHT", 9, -1)
  r.name:SetJustifyH("LEFT")
  r.name:SetWordWrap(false)
  r.sub = Theme:CreateFontString(r, 11)
  r.sub:SetPoint("BOTTOMLEFT", r.icon, "BOTTOMRIGHT", 9, 1)
  r.sub:SetTextColor(Theme:Color("textMuted"))
  r.count = Theme:CreateFontString(r, 11)
  r.count:SetPoint("RIGHT", -12, 0)
  r.name:SetPoint("RIGHT", r.count, "LEFT", -6, 0)
  -- hover darkens the row, like the loot window's
  r.hl = r:CreateTexture(nil, "BACKGROUND")
  r.hl:SetAllPoints()
  Theme:Paint(r.hl, function(t) t:SetColorTexture(Theme:Color("rowShade")) end)
  r.hl:Hide()
  r:SetScript("OnEnter", function()
    r.hl:Show()
    if r.data and r.data.link then self:ShowItemTip(r, r.data.link) end
  end)
  r:SetScript("OnLeave", function() r.hl:Hide(); self:HideItemTip(r) end)
  r:SetScript("OnClick", function()
    local link = r.data and r.data.link
    if link and (IsShiftKeyDown() or IsControlKeyDown()) and HandleModifiedItemClick then
      HandleModifiedItemClick(link) -- Shift: link in chat, Ctrl: try on
    end
  end)
  rows[i] = r
  return r
end

-- the second line: who, then how long ago; only touched when it changes
function M:FillAge(r)
  local text = r.whoText .. " · " .. ago(r.data.time)
  if text ~= r.subText then
    r.subText = text
    r.sub:SetText(text)
  end
end

function M:FillRow(r, d)
  r.data = d
  if d.money then
    M.SetMoneyIcon(r.icon)
    r.qline:Hide()
    r.name:SetText(coins(d.money))
    r.name:SetTextColor(Theme:Color("text"))
    r.whoText = MONEY or "Money"
    self:FillAge(r)
    r.count:SetText("")
    r:SetAlpha(1)
    return
  end
  local _, _, quality = getInfo(d.link)
  d.quality = d.quality or quality
  M.SetItemIcon(r.icon, iconOf(d.link))
  local qr, qg, qb = qualityColor(d.quality)
  r.qline:SetVertexColor(qr, qg, qb)
  r.qline:Show()
  local ilvl = itemLevel(d.link)
  r.name:SetText(linkLabel(d.link) .. (ilvl and ("  |cff8a8a8a" .. ilvl .. "|r") or ""))
  r.whoText = d.mine and (YOU or "You") or classColorName(d.who)
  self:FillAge(r)
  -- gear: the verdict (board "Item comparison"), else the stack count
  local verdict = ns.Gear and d.link and ns.Gear:Evaluate(d.link)
  if verdict then
    r.count:SetText(ns.Gear:Badge(verdict))
  else
    r.count:SetText(d.count and d.count > 1 and ("×" .. d.count) or "")
  end
  r:SetAlpha(d.quality == 0 and 0.6 or 1) -- junk, dimmed
end

--------------------------------------------------------------------------
-- States: hidden, collapsed, open
--------------------------------------------------------------------------

-- feed off: hidden at rest (toasts still show)
function M:IdleState()
  if self.db.feed == false then return "hidden" end
  return self.db.idle == "drop" and "collapsed" or self.db.idle or "collapsed"
end

-- byHand: you clicked it open (it stays until you fold it); otherwise it
-- opened by itself and folds back a while after the last change
function M:SetState(state, byHand)
  local opening = state == "open" and self.state ~= "open"
  self.state = state
  if opening then
    self.watch:Opened(byHand)
    self.win.scroll:SetVerticalScroll(0) -- newest first: open at the top
  elseif byHand then
    self:Touch()
  end
  self.holder:SetShown(state ~= "hidden")
  self.line:SetShown(state == "collapsed")
  self.win:SetShown(state == "open")
  if self.toasts then
    if state == "open" then
      for _, t in ipairs(self.toasts) do t:Hide() end
    elseif self.PlaceToasts then
      self:PlaceToasts() -- the line comes or goes: restack
    end
  end
  self:Render()
end

function M:Render()
  if not self.win then return end
  if self.LayoutCards then self:LayoutCards() end -- the roll stack in the middle
  -- collapsed line
  local line, latest = self.line, self.latest
  -- icons: the last three item drops
  local recent = {}
  for _, d in ipairs(self.feed) do
    if d.link then table.insert(recent, d) end
    if #recent == 3 then break end
  end
  local shownIcons = math.max(1, #recent)
  for i, t in ipairs(line.icons) do
    local d = recent[i]
    if d then M.SetItemIcon(t, iconOf(d.link)) end
    t:SetShown(d ~= nil or i == 1)
  end
  if #recent == 0 then M.SetMoneyIcon(line.icons[1]) end
  line.name:ClearAllPoints()
  line.name:SetPoint("LEFT", line.icons[shownIcons], "RIGHT", 8, 0)
  line.name:SetPoint("RIGHT", line.money, "LEFT", -8, 0)

  -- the line is the latest pickup only, as it came: no running totals
  if latest and latest.link then
    line.name:SetText(linkLabel(latest.link) .. (latest.count and latest.count > 1 and (" ×" .. latest.count) or ""))
  elseif latest and latest.money then
    line.name:SetText(coins(latest.money))
  else
    line.name:SetText("|cff8a8a8a" .. (LOOT or "Loot") .. "|r")
  end
  line.money:SetText("")
  line.bg:SetColor(M.Background(self))

  if not self.win:IsShown() then return end
  local win = self.win
  -- the one total: money looted since the last Clear, said as such
  win.sub:SetText("money this session")
  win.money:SetText(coins(self.session))
  -- a narrow feed: the words go first, then the money, never over the buttons
  local from, to = Plain(win.title:GetRight()), Plain(win.filters.all:GetLeft())
  local free = self.session > 0 and from and to and to - from - 14 or 0
  local sum = Plain(win.money:GetUnboundedStringWidth()) or 0
  if free < sum + 8 + (Plain(win.sub:GetUnboundedStringWidth()) or 0) then win.sub:SetText("") end
  if self.session <= 0 or free < sum + 8 then win.money:SetText("") end
  local filter = self.db.filter or "all"
  if not win.filters[filter] then filter = "all"; self.db.filter = "all" end
  for key, b in pairs(win.filters) do
    local on = filter == key
    b.bg:SetShown(on)
    b.icon:SetVertexColor(Theme:Color(on and "text" or "textSecondary"))
  end

  win.filters.rolls.dot:SetShown(self.RollPending and self:RollPending() or false)

  -- one timeline, newest first; the tabs only filter it. A roll is one row
  -- from its start (a roll card, LootRolls.lua: its state, and everyone's
  -- rolls under it when opened); everything else is an item / money row
  local me = ns.Compat.PlayerChatName()
  local function mine(d)
    if d.mine then return true end
    local w = d.roll and d.roll.winner
    return w and (w == me or ns.Compat.IsPlayerName(w)) or false
  end
  local function keep(d)
    if filter == "rolls" then return d.roll ~= nil end
    if filter == "mine" then return mine(d) end
    if filter == "group" then return not mine(d) end
    return true
  end
  win.cardFrames = win.cardFrames or {}
  local y, items, rolls = 0, 0, 0
  for _, d in ipairs(self.feed) do
    if keep(d) then
      local f, h
      if d.roll and self.Card then
        rolls = rolls + 1
        f = self:Card(win.cardFrames, win.list, rolls, false)
        f:ClearAllPoints()
        f:SetPoint("TOPLEFT", win.list, "TOPLEFT", 0, -y)
        f:SetPoint("TOPRIGHT", win.list, "TOPRIGHT", 0, -y)
        h = self:FillCard(f, d.roll)
      elseif not d.roll then
        items = items + 1
        f = self:Row(items)
        f:ClearAllPoints()
        f:SetPoint("TOPLEFT", win.list, "TOPLEFT", 0, -y)
        f:SetPoint("TOPRIGHT", win.list, "TOPRIGHT", 0, -y)
        self:FillRow(f, d)
        f:Show()
        h = ROW_H
      end
      y = y + (h or 0)
    end
  end
  for i = items + 1, #win.rows do win.rows[i]:Hide() end
  for i = rolls + 1, #win.cardFrames do win.cardFrames[i]:Hide() end
  local empty = items + rolls == 0
  win.empty:SetShown(empty)
  win.empty:SetText(filter == "rolls" and "No rolls yet" or "Nothing looted yet")
  local contentH = empty and 34 or y
  win.list:SetHeight(math.max(1, contentH))
  -- "Rows" drops tall at most (an opened roll counts its lines); past that
  -- the body scrolls
  win.content:SetHeight(math.max(1, contentH))
  local maxH = (self.db.rows or 6) * ROW_H
  win:SetHeight(HEAD_H + math.min(maxH, contentH) + FOOT_PAD)
  C_Timer.After(0, function() self:UpdateScrollThumb() end)
end

function M:UpdateScrollThumb()
  local win = self.win
  if not win or not win.scroll then return end
  local range = win.scroll:GetVerticalScrollRange()
  if range <= 1 then
    win.thumb:Hide()
    win.scroll:SetVerticalScroll(0)
    return
  end
  local viewH = win.scroll:GetHeight()
  local total = viewH + range
  local h = math.max(16, viewH * viewH / total)
  local y = (viewH - h) * (win.scroll:GetVerticalScroll() / range)
  win.thumb:ClearAllPoints()
  win.thumb:SetPoint("TOPRIGHT", win.scroll, "TOPRIGHT", -3, -y)
  win.thumb:SetHeight(h)
  win.thumb:Show()
end

-- an open window that opened by itself folds back to the rest state a while
-- after the last change (never while hovered or while a roll you answered is
-- still going: its result comes in the window). Ages ("2 m") stay current.
function M:Tick()
  if self.state == "open" and self:IdleState() ~= "open" and self.watch:ShouldFold() then
    self:SetState(self:IdleState())
  end
  if self.state == "open" then
    for _, r in ipairs(self.win.rows) do
      if r:IsShown() and r.data then self:FillAge(r) end
    end
  end
end

--------------------------------------------------------------------------
-- Chat: loot lines can leave the chat
--------------------------------------------------------------------------

-- Through the core's guard (ns.CVars): what Loot removed comes back when this
-- is turned on again, or at login once Loot is off.
function M:ApplyChat()
  if self.db.chatLoot ~= false then
    ns.CVars:RestoreChatGroups(self.name)
    return
  end
  for i = 1, NUM_CHAT_WINDOWS or 10 do
    local frame = _G["ChatFrame" .. i]
    if frame then
      for _, group in ipairs({ "LOOT", "MONEY" }) do
        -- only groups the window shows: never add one you took out yourself
        local has = false
        for _, t in ipairs(frame.messageTypeList or {}) do if t == group then has = true end end
        if has then ns.CVars:RemoveChatGroup(self.name, i, group) end
      end
    end
  end
end

--------------------------------------------------------------------------
-- Enable, settings
--------------------------------------------------------------------------

function M:OnEnable()
  buildSentences()
  self:CreateWindow()
  if self.CreateToasts then self:CreateToasts() end
  if self.CreateRollStack then self:CreateRollStack() end
  self.money = Plain(GetMoney())

  local f = CreateFrame("Frame")
  for _, e in ipairs({ "CHAT_MSG_LOOT", "CHAT_MSG_CURRENCY", "CHAT_MSG_MONEY", "PLAYER_MONEY",
    "LOOT_OPENED", "LOOT_SLOT_CLEARED", "LOOT_CLOSED", "GET_ITEM_INFO_RECEIVED",
    "START_LOOT_ROLL", "CANCEL_LOOT_ROLL", "CONFIRM_LOOT_ROLL" }) do
    pcall(f.RegisterEvent, f, e)
  end
  f:SetScript("OnEvent", function(_, event, ...)
    if event == "CHAT_MSG_LOOT" or event == "CHAT_MSG_CURRENCY" then
      ns:SafeCall("Loot:message", self.OnLootMessage, self, ...)
    elseif event == "CHAT_MSG_MONEY" then
      ns:SafeCall("Loot:money", self.OnMoneyMessage, self)
    elseif event == "PLAYER_MONEY" then
      ns:SafeCall("Loot:money", self.OnMoney, self)
    elseif event == "LOOT_OPENED" then
      ns:SafeCall("Loot:opened", self.OnLootOpened, self)
    elseif event == "LOOT_SLOT_CLEARED" then
      ns:SafeCall("Loot:slot", self.OnLootSlotCleared, self, ...)
    elseif event == "LOOT_CLOSED" then
      self.slots = nil
    elseif event == "GET_ITEM_INFO_RECEIVED" then
      if self.state == "open" then self:RenderSoon() end
    elseif event == "START_LOOT_ROLL" and self.OnRollStart then
      ns:SafeCall("Loot:roll", self.OnRollStart, self, ...)
    elseif event == "CANCEL_LOOT_ROLL" and self.OnRollCancel then
      ns:SafeCall("Loot:roll", self.OnRollCancel, self, ...)
    elseif event == "CONFIRM_LOOT_ROLL" and self.OnRollConfirm then
      ns:SafeCall("Loot:roll", self.OnRollConfirm, self, ...)
    end
  end)
  C_Timer.NewTicker(1, function() ns:SafeCall("Loot:tick", self.Tick, self) end)
  if self.HideBlizzardRolls then ns:SafeCall("Loot:blizzard", self.HideBlizzardRolls, self) end
  if self.HookRollChoice then ns:SafeCall("Loot:choice", self.HookRollChoice, self) end
  if self.RestoreRolls then
    ns:SafeCall("Loot:restore", self.RestoreRolls, self)
    -- roll info can lag a moment after login
    C_Timer.After(2, function() ns:SafeCall("Loot:restore", self.RestoreRolls, self) end)
  end
  if self.EnableLootWindow then ns:SafeCall("Loot:window", self.EnableLootWindow, self) end
  self:ApplyChat()
  -- chat windows fill their message lists a moment after login: apply again then
  self:RegisterEvent("UPDATE_CHAT_WINDOWS", function() ns:SafeCall("Loot:chat", self.ApplyChat, self) end)
  self:SetState(self:IdleState())
end

--------------------------------------------------------------------------
-- /shards loot test: sample rows and a sample roll, plus what this client
-- gives the window (so a problem can be found)
--------------------------------------------------------------------------

function M:Test()
  local samples = { 2770, 2589, 3576, 6125, 4306 } -- ore, cloth, bar, a shirt, silk
  for i, id in ipairs(samples) do
    local _, link = getInfo("item:" .. id)
    link = link or ("|cffffffff|Hitem:" .. id .. "::::::::1:::::::::|h[item " .. id .. "]|h|r")
    self:AddItem(link, i, i % 2 == 0 and ns.Compat.PlayerChatName() or "Someone", i % 2 == 0)
  end
  self:AddMoney(12345)
  if self.rollOrder then
    local _, link = getInfo("item:2589")
    local roll = { id = -1, link = link, texture = 132889, name = "Test", count = 1, quality = 2, bop = true,
      canNeed = true, canGreed = true, start = GetTime(), duration = 30, choices = {}, list = {},
      test = true }
    roll.list[1] = { who = "Someone", choice = "need", roll = 87 }
    roll.list[2] = { who = ns.Compat.PlayerChatName(), choice = "greed", roll = 45, mine = true }
    self:TrackRoll(roll)
    C_Timer.After(20, function()
      self:ForgetRoll(roll) -- a sample: gone from the history too
      self:Render()
    end)
  end
  self:SetState("open", true)
  -- what the client offers
  local ok = {}
  for _, e in ipairs(SENTENCES) do if e.pattern then ok[#ok + 1] = e[2] end end
  ns:Printf("Loot test: %d of %d loot sentences found; GetLootRollItemInfo %s; GroupLootFrame1 %s.",
    #ok, #SENTENCES, GetLootRollItemInfo and "yes" or "no", _G.GroupLootFrame1 and "yes" or "no")
  self.debug = true
end

-- the panel colour at the chosen opacity (window, line, strip, toasts)
function M.Background(self)
  local r, g, b = Theme:Color("chatPanel")
  return r, g, b, ((self.db and self.db.opacity) or 75) / 100
end

function M:ApplyOpacity()
  if self.win then self.win:SetBackdropColor(M.Background(self)) end
  if self.ApplyRollOpacity then self:ApplyRollOpacity() end
  for _, t in ipairs(self.toasts or {}) do if t.bg then t.bg:SetColorTexture(M.Background(self)) end end
  self:Render()
end

-- settings page: everything applies live except the loot window switch
function M:OnSettingChanged(key)
  if not self.win then return end
  if key == "idle" or key == "feed" then
    self:SetState(self:IdleState())
  elseif key == "opacity" then
    self:ApplyOpacity()
  elseif key == "fadeIdle" or key == "fadeSource" or key == "fadedOpacity" then
    self.watch:Changed()
  elseif key == "attach" then
    local m = ns.Movers.list.loot
    if m then ns.Movers:RestorePosition(m) end
  elseif key == "rollCards" then
    ns.Movers:SetDisabled("lootRolls", not self.db.rollCards)
    if self.HideBlizzardRolls then ns:SafeCall("Loot:blizzard", self.HideBlizzardRolls, self) end
  elseif key == "toasts" then
    if not self.db.toasts then for _, t in ipairs(self.toasts or {}) do t:Hide() end end
  elseif key == "chatLoot" then
    self:ApplyChat()
  elseif key == "fastLoot" then
    if self.ApplyFastLoot then self:ApplyFastLoot() end
  elseif key == "lootAt" then
    if self.ApplyLootAt and self.lootWin then self:ApplyLootAt() end
  end
  self:Render()
end
