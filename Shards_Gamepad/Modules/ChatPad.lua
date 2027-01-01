local ns = Shards -- the core's namespace (this file is part of a load-on-demand pack)
if not ns.Input:IsPad() or not ns:GetModule("Chat") then return end

-- Chat with a controller (Gamepad and Handheld modes; docs/PAD_FLOW.md "Chat").
--   at rest    the input box is not drawn until you write, so no room is kept
--              for it, and it is no wider than the room beside the bars; on Handheld,
--              or where that is narrow, the tabs go too: a few lines at the bottom
--              left, and a count of unread whispers in the corner
--   writing    the whole chat moves to the top centre of the screen, solid, with
--              its tabs and input, and an on-screen keyboard right under it, with pages
--              for the channels and the emotes (the lists of Emotes/Picker.lua)
--   reading    a click of the left stick puts the keyboard away and gives its room to the lines:
--              the D-pad turns the pages (the game's own commands), the right stick scrolls
-- Blizzard opens and closes the chat, moves between tabs (LB / RB) and sends:
-- our keys are bindings (ns.Pad:Attach) that exist only while the keyboard is
-- up. RT (and A on Send) press Blizzard's own A button, so no code of ours is
-- in the sending. In combat bindings can't be set: the keyboard steps aside and
-- Blizzard's keys are back; a real keyboard's first letter does the same.
-- A window like the others: Blizzard keeps the chat among its windows only while the
-- input box has the cursor, so any loss of focus (a tap, LT / RT, the world) took it away
-- for good. Ours stays open until B or another window (one or the other is on the screen, never both), with a stand-in for it in Blizzard's list: LT / RT
-- (or the toggle of the pad's focus) land on the stand-in and we hand the focus to the chat.
-- A finger works too: a key types, and a tap on the keyboard gives the chat its focus back.
-- In combat the focus can't be given: there a tap keeps the chat up without it (touchHold).

local M = ns:GetModule("Chat")
local Theme = ns.Theme
local Picker = ns.EmotePicker
local IsSecret = ns.Compat.IsSecret

-- text: the text area while writing; top: panel to the screen's top edge; key: key
-- height (a fingertip: 52 is 5-6 mm on a Deck); lines / input: text sizes while writing
local OPEN = {
  desktop = { text = { 868, 212 }, top = 50, width = 900, key = 56, font = 20, lines = 16, input = 17 },
  handheld = { text = { 768, 150 }, top = 20, width = 800, key = 52, font = 18, lines = 14, input = 15 },
}
local GAP, PAD, LEGEND = 4, 8, 32
local STRIP, QUICK = 44, 6 -- the channels over the letters: the keys' height, how many
local EMOTE_COLS, VOICE_COLS = 7, 5 -- the page of emotes: five rows, as many as the letters have
local HOME = 3 -- the row the focus starts on: the channels, the digits, then the letters
local FIRST, REPEAT = 0.35, 0.07 -- a held key: the first repeat, the next ones

local function openSizes() return OPEN[ns.Input:Layout()] or OPEN.desktop end

local function handheld() return ns.Input:Layout() == "handheld" end

-- The chat stands beside the gamepad bars: never wider than the room there, whatever the
-- screen's shape, the UI scale and the bars' size.
local EDGE, BESIDE = 8, 6 -- to the screen's edge, to the bars
local SIDE = handheld() and 10 or 16 -- panel left and right of the text (the shade behind it takes 10)
local MIN_W, TABS_W = 160, 300      -- the narrowest text; under TABS_W the tabs have no room

local function room() return ns.Pad:BesideBars() - EDGE - BESIDE - SIDE * 2 end

function M:Room() return nil end -- the base's, beside the player frame

local size = M.Size
function M:Size()
  local w, h = size(self)
  return math.max(MIN_W, math.min(w, math.floor(room()))), h
end

function M:FromBlizzard() end -- the layout is fixed: opening Blizzard's Edit Mode must not resize the chat

-- lines only at rest: on Handheld, and where the tabs have no room
function M:PadLines() return handheld() or (self:Size()) < TABS_W end
function M:PadBare() return not self.padOpen and self:PadLines() end

-- the panel around the text at rest: left / right, above, below
function M:PadInsets()
  if handheld() then return SIDE, 8, 8 end
  return SIDE, self:PadLines() and 8 or 36, 46
end

--------------------------------------------------------------------------
-- Layouts: rows of single letters, plain and with LT
--------------------------------------------------------------------------

local LAYOUTS = {
  en = { label = "EN",
    { "1234567890", "1234567890" },
    { "qwertyuiop", "QWERTYUIOP" },
    { "asdfghjkl'", "ASDFGHJKL-" },
    { "zxcvbnm,.?", "ZXCVBNM:/!" } },
  ru = { label = "RU",
    { "1234567890-,", "1234567890:;" },
    { "йцукенгшщзхъ", "ЙЦУКЕНГШЩЗХЪ" },
    { "фывапролджэ!", "ФЫВАПРОЛДЖЭ/" },
    { "ячсмитьбюё.?", "ЯЧСМИТЬБЮЁ()" } },
  symbols = { label = "123",
    { "1234567890", "1234567890" },
    { "!?.,:;'\"()", "!?.,:;'\"()" },
    { "-+=/\\@#%&*", "-+=/\\@#%&*" },
    { "<>[]{}_~^$", "<>[]{}_~^$" } },
}

-- the letters of a string (UTF-8: a letter is a first byte and its followers)
local function letters(s)
  local out = {}
  for c in s:gmatch("[%z\1-\127\194-\244][\128-\191]*") do out[#out + 1] = c end
  return out
end

--------------------------------------------------------------------------
-- The input box
--------------------------------------------------------------------------

local function insert(eb, text)
  M.padTyping = true -- not a real keyboard (OnChar below)
  eb:Insert(text)
  M.padTyping = false
end

local function backspace(eb)
  local text = eb:GetText()
  if not text or IsSecret(text) or text == "" then return end
  local at = eb:GetCursorPosition() or #text
  local before, after = text:sub(1, at), text:sub(at + 1)
  local cut = before:gsub("|c[^|]*|H[^|]*|h[^|]*|h|r$", "") -- a link goes whole
  if cut == before then cut = before:gsub("[%z\1-\127\194-\244][\128-\191]*$", "") end
  if cut == before then return end
  M.padTyping = true
  eb:SetText(cut .. after)
  eb:SetCursorPosition(#cut)
  M.padTyping = false
end

--------------------------------------------------------------------------
-- The keyboard
--------------------------------------------------------------------------

local kb -- built the first time the chat opens

local function eb() return M.padOpen and M.padOpen.editBox end

-- the keyboard has the pad: its keys are bound (ns.Pad asks every tick)
local function live() return kb and kb.on and M.padOpen and true or false end

local function paintKey(k)
  local on = k.focused
  if on then
    local r, g, b = Theme:Color("windowFocus")
    k.bg:SetColorTexture(r, g, b, 0.9)
    k.text:SetTextColor(Theme:Color("panel"))
  else
    k.bg:SetColorTexture(Theme:Color(k.lit and "raisedHover" or "raised"))
    if k.color then k.text:SetTextColor(k.color[1], k.color[2], k.color[3])
    else k.text:SetTextColor(Theme:Color(k.quiet and "textSecondary" or "text")) end
  end
  k.icon:SetVertexColor(k.text:GetTextColor())
end

local function makeKey(row, col)
  local k = CreateFrame("Button", nil, kb)
  k.row, k.col = row, col
  k.bg = k:CreateTexture(nil, "BACKGROUND")
  k.bg:SetAllPoints()
  k.text = Theme:CreateFontString(k, 14, "OVERLAY", nil, "medium")
  k.text:SetWordWrap(false)
  k.icon = k:CreateTexture(nil, "ARTWORK")
  k:SetScript("OnMouseDown", function(self, button) if button == "LeftButton" then M:PadTouchKey(self) end end)
  -- ns.Pad: it draws its own focus
  function k:SetKitFocus(on) self.focused = on; paintKey(self) end
  return k
end

-- a key's picture: alone in the middle, or before its word
local function layKey(k, icon, text)
  k.icon:SetShown(icon ~= nil)
  k.text:ClearAllPoints()
  k.text:SetPoint("RIGHT", -4, 0)
  k.text:SetPoint("LEFT", icon and 36 or 4, 0)
  k.text:SetJustifyH(icon and "LEFT" or "CENTER")
  if not icon then return end
  k.icon:SetTexture(icon)
  k.icon:SetSize(22, 22)
  k.icon:ClearAllPoints()
  if text == "" then k.icon:SetPoint("CENTER") else k.icon:SetPoint("LEFT", 9, 0) end
end

-- a row of keys: { { text, press, w = weight, lit, quiet, color, icon, send, macros }, ... }; slots: as
-- wide as with that many keys
local function fillRow(r, y, height, list)
  local sizes = openSizes()
  local total = 0
  for _, def in ipairs(list) do total = total + (def.w or 1) end
  local slots = math.max(#list, list.slots or 0)
  total = total + slots - #list
  local room = sizes.width - PAD * 2 - GAP * (slots - 1)
  local x = PAD
  kb.rows[r] = kb.rows[r] or {}
  local row = kb.rows[r]
  for i, def in ipairs(list) do
    local k = row[i]
    if not k then k = makeKey(r, i); row[i] = k end
    local w = room * (def.w or 1) / total
    k:ClearAllPoints()
    k:SetPoint("TOPLEFT", kb, "TOPLEFT", x, -y)
    k:SetSize(w, height)
    k.mid = x + w / 2
    k.press, k.lit, k.quiet, k.color, k.send = def[2], def.lit, def.quiet, def.color, def.send
    k.again, k.macros = def.again, def.macros
    k.text:SetFont(Theme:Font("medium"), def.small and sizes.font - 4 or sizes.font, "")
    k.text:SetText(def[1])
    layKey(k, def.icon, def[1])
    k:Show()
    paintKey(k)
    x = x + w + GAP
  end
  row.count = #list
  for i = #list + 1, #row do row[i]:Hide() end
end

local function currentKey()
  local row = kb.rows[kb.row]
  return row and row[kb.col]
end

local function focusKey(r, c)
  r = math.max(1, math.min(r, kb.count))
  c = math.max(1, math.min(c, kb.rows[r].count))
  kb.row, kb.col = r, c
  kb.mid = kb.rows[r][c].mid
  if kb.on then ns.Pad:Hold(currentKey()) end
end

local function move(dx, dy)
  if not live() or kb.view == "read" then return end
  if dx ~= 0 then
    local n = kb.rows[kb.row].count
    focusKey(kb.row, (kb.col - 1 + dx) % n + 1)
    return
  end
  local r = (kb.row - 1 + dy) % kb.count + 1
  local mid, best, bestD = kb.mid, 1, nil -- rows have different numbers of keys: the nearest one
  for i = 1, kb.rows[r].count do
    local d = math.abs(kb.rows[r][i].mid - mid)
    if not bestD or d < bestD then best, bestD = i, d end
  end
  focusKey(r, best)
  kb.mid = mid -- up and down keep the column you came from
end

local fill

local function setView(view)
  kb.view = view
  fill()
  -- (under the emotes' own row: the emotes)
  if view == "channels" then focusKey(1, 1) elseif view == "emotes" then focusKey(2, 1) else focusKey(kb.row, kb.col) end
end

local function type_(letter)
  local box = eb()
  if not box then return end
  insert(box, letter)
  if kb.shift == 1 then kb.shift = 0; fill() end -- one capital; LT twice keeps them
end

-- the last one who whispered, as a choice
local function replyChoice()
  local last = M.lastWhisper
  if last and not IsSecret(last[1]) then
    return { type = last[2], tell = last[1], label = "Reply: " .. last[1] }
  end
end

-- a key that talks there from now on; the focus goes to the letters
local function channelKey(c)
  local box = eb()
  local r, g, b = M.ChatColor(c.type, c.target)
  local lit = box ~= nil and c.type == box:GetAttribute("chatType")
  if lit and c.type == "CHANNEL" then lit = c.target == box:GetAttribute("channelTarget") end
  if lit and c.tell then
    local tell = box:GetAttribute("tellTarget")
    lit = not IsSecret(tell) and tell == c.tell
  end
  return { c.label, function()
    local input = eb()
    if input then M:SetChannel(input, c.type, c.target, c.tell) end
    setView("keys")
    focusKey(HOME, 1)
  end, small = true, quiet = true, color = { r, g, b }, lit = lit }
end

-- the row over the letters: where you talk most, one press away; More has the rest
local RARE = { OFFICER = true, YELL = true, WHISPER = true }
local function quickRow()
  local row, channels = {}, {}
  for _, c in ipairs(M:ChannelChoices()) do
    if c.type == "CHANNEL" then channels[#channels + 1] = c
    elseif not RARE[c.type] then row[#row + 1] = channelKey(c) end
  end
  local reply = replyChoice()
  if reply then row[#row + 1] = channelKey(reply) end
  for _, c in ipairs(channels) do
    if #row >= QUICK then break end
    row[#row + 1] = channelKey(c)
  end
  row[#row + 1] = { "More", function() setView("channels") end, small = true, quiet = true, w = 0.7 }
  return row
end

-- is one of these another than last time? (kept in store)
local function differs(store, ...)
  local other = false
  for i = 1, select("#", ...) do
    local v = select(i, ...)
    if IsSecret(v) then v = "?" elseif v == nil then v = false end
    if store[i] ~= v then store[i], other = v, true end
  end
  return other
end

-- what the row shows: drawn again when it changes ("/g " typed, another tab, a group joined)
local quickShown = {}
local function quickChanged()
  local box = eb()
  if not box then return false end
  return differs(quickShown, box:GetAttribute("chatType"), box:GetAttribute("channelTarget"),
    box:GetAttribute("tellTarget"), M.lastWhisper and M.lastWhisper[1], IsInGroup(), IsInRaid(), IsInGuild())
end

-- where to talk: the menu's choices as keys, three in a row
local function channelRows()
  local list = { replyChoice() }
  for _, c in ipairs(M:ChannelChoices()) do list[#list + 1] = c end
  local rows = {}
  for i = 1, math.min(#list, 15) do
    if (i - 1) % 3 == 0 then rows[#rows + 1] = {} end
    table.insert(rows[#rows], channelKey(list[i]))
  end
  -- the last row keeps the others' width
  local tail = rows[#rows]
  while #tail < 3 do tail[#tail + 1] = { "", function() end, quiet = true } end
  return rows
end

-- The page of emotes: its own row (Emotes, Voice, Macros), then the lists of the picker. It stays
-- open after one, so you see what you did in the chat and can go on. No language here: writing it
-- to the input box from our code would taint the pad's bindings (Picker.lua "Language").
local function emoteRows()
  local list, cols = {}, EMOTE_COLS
  if kb.voice then
    list, cols = Picker:Voice(), VOICE_COLS
  else
    for _, from in ipairs({ Picker.COMMON, Picker:More() }) do
      for _, e in ipairs(from) do list[#list + 1] = e end
    end
  end
  local rows = {}
  for i = 1, math.min(#list, cols * 5) do
    local e = list[i]
    if (i - 1) % cols == 0 then rows[#rows + 1] = { slots = cols } end
    table.insert(rows[#rows], { e[1], function() Picker:Play(e) end, small = true, icon = e[4], quiet = e[4] == nil })
  end
  return rows
end

local function showEmotes(voice)
  kb.voice = voice
  setView("emotes")
end

local function emoteTabs()
  local row = {
    { "Emotes", function() showEmotes(false) end, small = true, quiet = true, lit = not kb.voice },
    { "Voice", function() showEmotes(true) end, small = true, quiet = true, lit = kb.voice },
  }
  -- pressed by a secure button (PAD_OPTS), with a finger by the one laid over it (coverMacros)
  if Picker:MacrosAllowed() then row[3] = { "Macros", nil, small = true, quiet = true, macros = true } end
  return row
end

-- the secure button for a finger, over the Macros key while it shows
local function coverMacros()
  local over
  if kb.on and kb.view == "emotes" and kb:IsVisible() then
    for i = 1, kb.rows[1].count do if kb.rows[1][i].macros then over = kb.rows[1][i] end end
  end
  Picker:CoverMacros(over)
end

function fill()
  local sizes = openSizes()
  local y = PAD
  local r = 0
  if kb.view == "read" then -- no keys; what was marked stays so for the way back
    for _, row in ipairs(kb.rows) do for _, k in ipairs(row) do k:Hide() end end
    coverMacros()
    return
  end
  if kb.view == "channels" then
    for _, list in ipairs(channelRows()) do
      r = r + 1
      fillRow(r, y, sizes.key, list)
      y = y + sizes.key + GAP
    end
  elseif kb.view == "emotes" then
    r = r + 1
    fillRow(r, y, STRIP, emoteTabs())
    y = y + STRIP + GAP
    for _, list in ipairs(emoteRows()) do
      r = r + 1
      fillRow(r, y, sizes.key, list)
      y = y + sizes.key + GAP
    end
  else
    local lang = LAYOUTS[M.db.padLang] and M.db.padLang or "en"
    local layout = kb.symbols and LAYOUTS.symbols or LAYOUTS[lang]
    quickChanged() -- (it is drawn as of now)
    r = r + 1
    fillRow(r, y, STRIP, quickRow())
    y = y + STRIP + GAP
    for _, pair in ipairs(layout) do
      local list = {}
      for _, c in ipairs(letters(pair[kb.shift > 0 and 2 or 1])) do
        list[#list + 1] = { c, function() type_(c) end }
      end
      r = r + 1
      fillRow(r, y, sizes.key, list)
      y = y + sizes.key + GAP
    end
    r = r + 1
    fillRow(r, y, sizes.key, {
      { kb.shift == 2 and "CAPS" or "Shift", function() M.PadShift() end, w = 1.4, small = true, quiet = true, lit = kb.shift > 0 },
      { kb.symbols and "ABC" or "123", function() kb.symbols = not kb.symbols; setView("keys") end, w = 1.2, small = true, quiet = true },
      { LAYOUTS[lang].label, function()
        M.db.padLang = lang == "ru" and "en" or "ru"
        kb.symbols = false
        setView("keys")
      end, w = 1.2, small = true, quiet = true },
      { "/", function() type_("/") end }, -- commands, in every layout
      { "", function() showEmotes(false) end, quiet = true, icon = Picker.ICON },
      { "Space", function() type_(" ") end, w = 2.9, small = true, quiet = true },
      { "Delete", function() backspace(eb()) end, w = 1.5, small = true, quiet = true, again = true },
      { "Send", nil, w = 1.7, small = true, lit = true, send = true },
    })
  end
  kb.count = r
  for i = r + 1, #kb.rows do
    for _, k in ipairs(kb.rows[i]) do k:Hide() end
  end
  kb.row = math.min(kb.row, r)
  kb.col = math.min(kb.col, kb.rows[kb.row].count)
  coverMacros()
end

--------------------------------------------------------------------------
-- Pad keys (bindings of ns.Pad while the chat has the pad)
--------------------------------------------------------------------------

local function suggesting()
  return M.suggestions and M.suggestBox and M.suggestBox:IsShown()
end

function M.PadShift()
  if not live() or kb.view ~= "keys" then return end
  kb.shift = (kb.shift + 1) % 3 -- off, one capital, capitals
  fill()
end

-- Reading: the keyboard makes room for the lines, and comes back where it was
local placeOpen -- (below: sizes of the chat and the keyboard)
local function setReading(on)
  kb.held = nil
  if on then
    setView("read")
    ns.Pad:Hold(nil)
  else
    setView("keys")
  end
  placeOpen()
end

local ACTIONS = {
  PADDUP = function() move(0, -1) end,
  PADDDOWN = function() move(0, 1) end,
  PADDLEFT = function() move(-1, 0) end,
  PADDRIGHT = function() move(1, 0) end,
  PAD1 = function()
    local k = live() and currentKey()
    if k and k.press then k.press() end
  end,
  PAD3 = function()
    if not live() then return end
    if kb.view == "emotes" then showEmotes(not kb.voice) else backspace(eb()) end
  end,
  PAD4 = function() if live() and kb.view ~= "emotes" then type_(" ") end end,
  PADLTRIGGER = M.PadShift,
  PADLSTICK = function()
    if live() and suggesting() then
      M:AcceptSuggestion(eb(), M.suggestions[M.suggestIndex or 1] or M.suggestions[1])
    elseif live() then
      setReading(true)
    end
  end,
}
local REPEATS = { PADDUP = true, PADDDOWN = true, PADDLEFT = true, PADDRIGHT = true, PAD3 = true, PAD1 = true }

-- a press, and the same again while the key is held (the ticker in kb)
local keys = {}
for key, fn in pairs(ACTIONS) do
  keys[key] = function()
    if not live() then return end
    -- A held repeats letters, not a channel, 123 or the language
    local again = REPEATS[key] and kb.view == "keys" and not (key == "PAD1" and currentKey().quiet)
    fn()
    if again then kb.held, kb.wait = key, FIRST end
  end
end
-- B in the list of channels or emotes: back to the letters. Bound until it is let go, or
-- Blizzard's Back would take the rest of the press and close the chat
local keysBack = {}
for key, fn in pairs(keys) do keysBack[key] = fn end
keysBack.PAD2 = function()
  if kb.view ~= "keys" then kb.backHeld = true; setView("keys") end
end

-- other windows are open: LT / RT go to them, as everywhere (Shift and Send are keys too)
local function withoutPaging(list)
  local out = {}
  for key, fn in pairs(list) do if key ~= "PADLTRIGGER" then out[key] = fn end end
  return out
end
local keysPaged, keysBackPaged = withoutPaging(keys), withoutPaging(keysBack)

-- Reading: the lines turn by the game's own commands. Scrolled from our code, the place they are at
-- would be ours, and Blizzard's stick and every new message read it. The rest does nothing:
-- Blizzard's own A would send the line.
local function nothing() end
local function toKeyboard() setReading(false) end
local keysRead = {
  PADDUP = "CHATPAGEUP", PADDDOWN = "CHATPAGEDOWN",
  PADLSTICK = toKeyboard, PAD2 = function() kb.backHeld = true; toKeyboard() end,
  PAD1 = nothing, PAD3 = nothing, PAD4 = nothing, PADDLEFT = nothing, PADDRIGHT = nothing,
  PADLTRIGGER = nothing, PADRTRIGGER = nothing,
}
local keysReadPaged = withoutPaging(keysRead)
keysReadPaged.PADRTRIGGER = nil

-- Blizzard's own button behind A: while the chat has the pad it sends
local function sendButton() return _G.InputFunctionBindingButton_PAD1 end

local PAD_OPTS = {
  noHintBar = true, -- the legend is the keyboard's last line
  glow = function() return M.dockPanel end,
  keys = function()
    if not live() then return nil end
    if kb.backHeld and not IsKeyDown("PAD2") then kb.backHeld = nil end
    if kb.view == "read" then return kb.paged and keysReadPaged or keysRead end
    local back = kb.view ~= "keys" or kb.backHeld
    if kb.paged then return back and keysBackPaged or keysPaged end
    return back and keysBack or keys
  end,
  secure = {
    PADRTRIGGER = { label = "Send", always = true, match = function() return live() and not kb.paged and kb.view ~= "read" end, target = sendButton },
    PAD1 = { label = "Send", match = function(cur) return live() and kb.view ~= "read" and (cur.send or cur.macros) end,
      target = function(cur) if cur.macros then return Picker.macros end return sendButton() end },
  },
}

--------------------------------------------------------------------------
-- Showing it
--------------------------------------------------------------------------

local function legend()
  if not M.posed and not ns.Pad:HasFocus(M.padOpen) then return {} end -- a finger: nothing of the pad's works
  if not kb.on then
    -- Blizzard's own keys
    return { { "PAD1", "Send" }, { "PAD3", "Channels" }, { "PAD4", "Tab menu" }, { "PAD2", "Close" } }
  end
  if kb.view == "read" then
    return { { "PADDUP", "" }, { "PADDDOWN", "Page" }, { "<right-stick-vertical>", "Scroll" },
      { "PADLSTICK", "" }, { "PAD2", "Keyboard" } }
  end
  if kb.view == "channels" then return { { "PAD1", "Choose" }, { "PAD2", "Back" } } end
  if kb.view == "emotes" then return { { "PAD1", "Choose" }, { "PAD3", kb.voice and "Emotes" or "Voice" }, { "PAD2", "Back" } } end
  local list = { { "PAD1", "Type" }, { "PAD3", "Delete" }, { "PAD4", "Space" },
    { "PADLTRIGGER", kb.shift == 2 and "CAPS" or "Shift" }, { "PADRTRIGGER", "Send" }, { "PAD2", "Close" } }
  if kb.paged then list[4] = { "PADLTRIGGER", "" }; list[5] = { "PADRTRIGGER", "Windows" } end
  -- the same key; Accept in Close's place: one row
  if suggesting() then list[#list] = { "PADLSTICK", "Accept" } else table.insert(list, #list, { "PADLSTICK", "Read" }) end
  return list
end

-- always as tall as the letters: the list of channels doesn't move the edge
local function keysHeight() return PAD + STRIP + GAP + 5 * (openSizes().key + GAP) end

local function layoutKeyboard()
  kb:SetSize(openSizes().width, (kb.on and kb.view ~= "read" and keysHeight() or 0) + LEGEND)
end

-- the lines and the keyboard under them: while reading the lines have the room of both
function placeOpen()
  local w, h = unpack(openSizes().text)
  M.padHolder:SetSize(w, h + (kb.on and kb.view == "read" and keysHeight() or 0))
  layoutKeyboard()
end

local function build()
  kb = CreateFrame("Frame", nil, UIParent, "BackdropTemplate")
  kb:SetFrameStrata("DIALOG")
  kb:EnableMouse(true)
  Theme:ApplyBackdrop(kb, "panel")
  Theme:CreateShadow(kb, 3)
  kb.rows, kb.view, kb.shift, kb.row, kb.col, kb.count = {}, "keys", 0, HOME, 1, 0
  kb.legend = ns.Pad:Legend(kb, 24, 13)
  kb.legend:SetPoint("BOTTOM", 0, 4)
  kb:Hide()
  kb:SetScript("OnUpdate", function(self, elapsed)
    local key = self.held
    if not key then return end
    local down
    if key == "TOUCH" then down = IsMouseButtonDown("LeftButton") else down = IsKeyDown(key) end
    if not live() or not down or self.view ~= "keys" then self.held = nil return end
    self.wait = self.wait - elapsed
    if self.wait > 0 then return end
    self.wait = REPEAT
    if key == "TOUCH" then backspace(eb()) else ACTIONS[key]() end
  end)
  kb.sticks = {}
end

local function setKeyboard(on)
  if kb.on == on then return end
  kb.on = on
  kb.held, kb.backHeld = nil, nil
  if on then
    kb.view, kb.symbols = "keys", false
    fill()
    placeOpen()
    focusKey(kb.row, kb.col)
  else
    for _, row in ipairs(kb.rows) do for _, k in ipairs(row) do k:Hide() end end
    placeOpen()
    coverMacros()
    local held = ns.Pad.held -- another window may hold its own by now
    if held and held:GetParent() == kb then ns.Pad:Hold(nil) end
  end
end

-- Opening the chat from the pad (radial menu, LB + RB and D-pad down), Blizzard puts the
-- focus in the input box but shows the box only in the "im" chat style; in "classic" it
-- stays hidden and nothing happens. So "im" with a controller, your own style on Desktop (Chat.lua puts it back).
local function applyStyle()
  M:SetCVar("chatStyle", "im")
end

-- the window you write in: one of the dock's, its input box in focus or the pad's focus
-- on it, or its tab menu open (the box loses the focus to the menu)
local function writingIn()
  for frame, state in pairs(M.frames) do
    if state.docked and frame:IsVisible() then
      local box = frame.editBox
      if box and box:IsShown() and box:HasFocus() then return frame end
      if ns.Pad:Live() and ns.Pad:HasFocus(frame) then return frame end
      if frame == M.padOpen and frame.isGamepadMenuOpen then return frame end
    end
  end
end

-- the tab in front
local function frontWindow()
  local front = GeneralDockManager and FCFDock_GetSelectedWindow and FCFDock_GetSelectedWindow(GeneralDockManager)
  return front and M.frames[front] and front:IsVisible() and front or nil
end

--------------------------------------------------------------------------
-- A window among the others
--------------------------------------------------------------------------

local standIn -- in Blizzard's list of windows for the chat (made in PadSetup)

local function notOurs(frame) return frame ~= standIn and M.frames[frame] == nil end

-- open without the focus: until B, or until nothing could bring the focus back
local function staysOpen()
  if not M.padOpen or M.closeAsked or not ns.Pad:Live() then return nil end
  if M.touchHold or (M.touchAt and GetTime() - M.touchAt < 0.15) then return frontWindow() end
  if InCombatLockdown() or ns.Pad:CountWindows() == 0 then return nil end
  return frontWindow()
end

-- The stand-in is listed while the chat isn't focused, and beside a focused chat only
-- when it is alone: with other windows LT / RT would stop on it on the way to them.
-- Listing it turns the pad to the windows, so never while the pad plays the game.
local function listStandIn(frame, focused)
  if InCombatLockdown() or not ns.Pad:Live() then return end
  local listed = ns.Pad:IsListed(standIn)
  local want = frame ~= nil and (not focused or ns.Pad:CountWindows(notOurs) == 0)
  if want == listed or (want and not ns.Pad:FocusedWindow()) then return end
  if want then ns.Pad:Call("FrameShown", standIn, false, false) else ns.Pad:Call("FrameHidden", standIn) end
end

--------------------------------------------------------------------------
-- A finger (or the mouse) on the keyboard
--------------------------------------------------------------------------

-- Sending with a finger: there is no pad press to give to Blizzard's button. In the "im"
-- style its SendMessage only empties the box: the pad's focus isn't touched.
local function sendByHand()
  local box = eb()
  if box and box.SendMessage then box:SendMessage() end
end

-- Losing the pad's focus, Blizzard's box empties itself (Deactivate): what was written
-- is kept as of the last frame or tap, and put back
local function keepDraft()
  local box = eb()
  local text = box and box:GetText()
  if not text or IsSecret(text) then return end
  local d = M.draft or {}
  M.draft = d
  d.text = text
  d.type, d.channel, d.tell = box:GetAttribute("chatType"), box:GetAttribute("channelTarget"), box:GetAttribute("tellTarget")
end

local function restoreDraft()
  local box = eb()
  local text = box and box:GetText()
  local d = M.draft
  if not d or not text or IsSecret(text) then return end
  -- the channel goes back to the box's usual one as well (no focus from our code here)
  if d.type and box:GetAttribute("chatType") ~= d.type then
    box:SetAttribute("chatType", d.type)
    box:SetAttribute("channelTarget", d.channel)
    box:SetAttribute("tellTarget", d.tell)
    box:UpdateHeader()
  end
  if text == "" and d.text ~= "" then insert(box, d.text) end
end

-- the pad's focus back on the chat, by Blizzard's own (wrapped) call
local function takePad()
  if InCombatLockdown() or not ns.Pad:Live() then return end
  local front = frontWindow()
  if not front or ns.Pad:HasFocus(front) then return end
  if ns.Pad:IsListed(front) then ns.Pad:Call("FrameHidden", front) end
  ns.Pad:Call("FrameShown", front)
  M.closeAsked = nil
  restoreDraft()
end

-- The open chat as a picture (Shards_Shots): drawn as while writing, with `text` in the line, but
-- Blizzard's navigation is never told. Opened and closed from our code it was refused, and
-- every window after it too (2026-12-24; docs/GAMEPAD.md "Taint"). nil: put away.
function M:PadPose(text)
  if not text and self.posed and self.padOpen then
    self.closeAsked = true
    if kb and currentKey() then currentKey():SetKitFocus(false) end
  end
  self.posed = text
  self:Wake()
end

-- really open: only the player can close it (B)
function M:PadBusy() return self.padOpen ~= nil and not self.posed end

-- Blizzard's keys of the chat (LB / RB tabs, Send) work only while its navigation stands on
-- the input box. A tab just brought to the front isn't laid out yet when it gets the focus:
-- the box is passed over and LB / RB go dead. Put on the box once it is there.
local function standOnBox(frame)
  local box, before = frame.editBox, ns.Pad:NavButton()
  if not box or InCombatLockdown() then return end
  if before == box or not box:IsVisible() or frame.isGamepadMenuOpen then return end
  if M.boxAsked and GetTime() - M.boxAsked < 0.1 then return end
  M.boxAsked = GetTime()
  ns.Pad:FocusButton(frame, box)
  if ns.Gamepad.Trace then
    ns.Gamepad:Trace("chat box", frame:GetName(), "was", before and "other" or "none", "now", tostring(ns.Pad:NavButton() == box),
      "LB", tostring(GetBindingAction and GetBindingAction("PADLSHOULDER", true)),
      "RB", tostring(GetBindingAction and GetBindingAction("PADRSHOULDER", true)))
  end
end

-- once per press: the key's own OnMouseDown and the watcher below both see it
function M:PadTouchKey(k)
  if not live() or self.posed or kb.touchedAt == GetTime() then return end
  kb.touchedAt = GetTime()
  self.touched = true
  restoreDraft()
  if k.press or k.send then focusKey(k.row, k.col) end
  if k.send then sendByHand() elseif k.press then k.press() end
  keepDraft()
  if k.again then kb.held, kb.wait = "TOUCH", FIRST end
end

local function keyUnder()
  if kb.view == "read" then return nil end
  for r = 1, kb.count do
    for i = 1, kb.rows[r].count do
      if kb.rows[r][i]:IsMouseOver() then return kb.rows[r][i] end
    end
  end
end

-- a press anywhere while the chat is open. With a finger the cursor may only get there
-- a frame later: looked at again then
local function onPress()
  if not M.padOpen or M.posed or not kb then return end
  local at = GetTime()
  M.touchAt = at -- the chat waits for the verdict
  local function look(last)
    if not M.padOpen then return end
    local inside = kb:IsMouseOver() or M.dockPanel:IsMouseOver()
    -- under another window: the press is that window's, unless a key really got it
    if M.padBehind and (kb.touchedAt or 0) < at then return end
    if inside then
      M.touchHold = true
      if last and live() and kb.view == "read" and kb:IsMouseOver() then setReading(false) end
      -- the first look leaves it to the key's own OnMouseDown
      local k = last and live() and (kb.touchedAt or 0) < at and keyUnder()
      if k then M:PadTouchKey(k) elseif last then restoreDraft() end
      -- the press may have cost the focus: back at once (not from a menu or window over the chat)
      if last and (kb:IsMouseOver() or not ns.Pad:FocusedWindow()) then takePad() end
    elseif last then
      M.touchHold = nil
    end
    if last and ns.Gamepad.Trace then
      ns.Gamepad:Trace("chat touch", inside and "inside" or "outside", "key", tostring((kb.touchedAt or 0) >= at),
        "pad focus", tostring(ns.Pad:HasFocus(M.padOpen)))
    end
  end
  look(false)
  C_Timer.After(0, function() look(true) end)
end

-- the strata the chat's parts go to while writing, and back to at rest
local restStrata = {}
local function lift(frame, up, strata)
  if not frame then return end
  if up then
    restStrata[frame] = restStrata[frame] or frame:GetFrameStrata()
    frame:SetFrameStrata(strata)
  elseif restStrata[frame] then
    frame:SetFrameStrata(restStrata[frame])
    restStrata[frame] = nil
  end
end

-- behind: another window has the pad, the chat goes under it
local function raise(up, behind)
  local strata = behind and "LOW" or "DIALOG"
  M.padBehind = behind
  lift(M.dockPanel, up, behind and "BACKGROUND" or "HIGH")
  -- parents first: a frame passes its strata on to its children
  lift(GeneralDockManager, up, strata)
  for frame, state in pairs(M.frames) do
    if state.docked then
      lift(frame, up, strata)
      lift(_G[frame:GetName() .. "Tab"], up, strata)
    end
  end
  if kb then
    kb:SetFrameStrata(strata)
    coverMacros() -- (it goes under with the keyboard)
  end
end

-- the panel and the tabs for the state the chat is in (also on load)
function M:ApplyPadLayout()
  if not self.holder or not self.dockPanel then return end
  local f, panel = _G.ChatFrame1, self.dockPanel
  panel:ClearAllPoints()
  if self.padOpen then
    panel:SetPoint("TOPLEFT", f, "TOPLEFT", -16, 36)
    panel:SetPoint("BOTTOMRIGHT", f, "BOTTOMRIGHT", 16, -46)
    local r, g, b = Theme:Color("chatPanel")
    panel:SetBackdropColor(r, g, b, 0.96) -- over the HUD: solid
  else
    panel:SetAllPoints(self.restPanel)
    self:ApplyOpacity()
  end
  local bare = self:PadBare()
  if GeneralDockManager then GeneralDockManager:SetAlpha(bare and 0 or 1) end
  for frame, state in pairs(self.frames) do
    local tab = _G[frame:GetName() .. "Tab"]
    if state.docked and tab then tab:EnableMouse(not bare) end
  end
  self:PlaceMain()
end

-- where the text area goes
local placeText = M.PlaceText
function M:PlaceText(f)
  if self.padOpen then
    f:SetPoint("TOPLEFT", self.padHolder, "TOPLEFT")
    f:SetPoint("BOTTOMRIGHT", self.padHolder, "BOTTOMRIGHT")
  elseif self.padHolder and not handheld() then
    -- Monitor, Laptop: the lines take the room of the unseen input box
    f:SetPoint("TOPLEFT", self.holder, "TOPLEFT")
    f:SetPoint("BOTTOMRIGHT", self.holder, "BOTTOMRIGHT", 0, -38)
  else
    placeText(self, f)
  end
end

-- bigger text while writing, the settings' size at rest
function M:PadTextSizes()
  local sizes = self.padOpen and openSizes()
  for frame, state in pairs(self.frames) do
    if state.docked then
      self:ApplyFont(frame, sizes and sizes.lines or self.db.fontSize)
      if frame.editBox then frame.editBox:SetFont(Theme:Font("medium"), sizes and sizes.input or 13, "") end
    end
  end
end

local legendShown = {} -- what the legend was drawn for (drawLegend)

local function setOpen(frame)
  local was = M.padOpen
  -- the chat or another window, never both
  if frame and not was and not M.posed then ns.Pad:CloseAll("chat") end
  M.padOpen = frame
  if frame then
    if not kb then build() end
    local sizes = openSizes()
    placeOpen()
    M.padHolder:ClearAllPoints()
    M.padHolder:SetPoint("TOP", UIParent, "TOP", 0, -(sizes.top + 36))
    ns.Pad:Dress(frame, PAD_OPTS)
    if was ~= frame then M.draft = nil end -- another tab: its own line
    if frame.editBox then M:OpenedBox(frame.editBox) end -- the tab's channel (the box may have been shown all along)
    if not kb.sticks[frame] then
      kb.sticks[frame] = ns.Pad:StickWalk(kb, frame, { -- (the right stick is Blizzard's: it scrolls the lines)
        step = function(step) move(0, step) end, side = function(step) move(step, 0) end })
    end
  end
  if (was ~= nil) ~= (frame ~= nil) then
    raise(frame ~= nil)
    M:ApplyPadLayout()
    M:PadTextSizes()
    if frame then
      kb:ClearAllPoints()
      kb:SetPoint("TOP", M.dockPanel, "BOTTOM", 0, -6)
      layoutKeyboard()
      kb:Show()
    else
      setKeyboard(false)
      kb.shift, kb.row, kb.col = 0, HOME, 1
      kb:Hide()
      coverMacros()
      M.typedByHand, M.touchHold, M.touchAt, M.draft, M.closeAsked = nil, nil, nil, nil, nil
      -- closed without the focus: empty, as when Blizzard closes it
      local box = was.editBox
      if box and not box:HasFocus() then box:SetText("") end
      -- the scroll glyph is shared by every window: given back
      if M.padHintHidden and _G.GamepadScrollBarHint then _G.GamepadScrollBarHint:SetAlpha(1) end
      M.padHintHidden = nil
      wipe(legendShown)
    end
  end
end

-- unread whispers in the corner of the bare chat (its tabs are not there to say so)
local function badge()
  local count = 0
  if M:PadBare() then
    for frame, state in pairs(M.frames) do
      if (state.unread or 0) > 0 and state.docked and frame ~= _G.ChatFrame2 and not M.Shows(frame, "SAY")
          and (M.Shows(frame, "WHISPER") or M.Shows(frame, "BN_WHISPER")) then count = count + state.unread end
    end
  end
  local b = M.padBadge
  if b.count == count then return end
  b.count = count
  b:SetShown(count > 0)
  if count > 0 then
    b.text:SetText(count > 99 and "99+" or count)
    b:SetWidth(math.max(16, (ns.Compat.Plain(b.text:GetStringWidth()) or 8) + 10))
  end
end

-- Another window has the pad: the chat closes, as if by B. Not for one of the game's questions
-- (a summons) or a menu, which go over it; nor for a focus that only passes by.
local LEAVE = 0.1
local function givesWay(holder)
  if not holder or ns.Pad:IsPopup(holder) or holder == _G.ShardsMenuFrame then
    M.padOther = nil
    return false
  end
  if M.padOther ~= holder then M.padOther, M.padOtherAt = holder, GetTime() end
  return GetTime() - M.padOtherAt >= LEAVE
end

-- Blizzard has put the box to rest: as it looks while writing
local function dressBox(box, strata)
  if not box then return end
  if box:GetFrameStrata() ~= strata then box:SetFrameStrata(strata) end
  if box.header and not box.header:IsShown() then box.header:Show() end
end

local function drawLegend()
  local mine = M.posed ~= nil or ns.Pad:HasFocus(M.padOpen) and true or false
  if differs(legendShown, mine, kb.on, kb.view, kb.voice, kb.shift == 2, kb.paged, suggesting() and true or false) then
    kb.legend:Set(legend())
  end
end

-- M:PadPose, every frame
local function drawPose()
  local frame = frontWindow()
  if frame ~= M.padOpen then setOpen(frame) end
  if not frame then return end
  local box = frame.editBox
  local text = box and box:GetText()
  if text and not IsSecret(text) and text == "" and M.posed ~= "" then insert(box, M.posed) end
  setKeyboard(true)
  if not currentKey().focused then currentKey():SetKitFocus(true) end -- (ns.Pad marks it only with the pad's focus)
  badge()
  dressBox(box, "DIALOG")
  drawLegend()
end

-- from M:Tick: every frame while the chat is open
function M:PadTick()
  if not self.padHolder then return end
  -- the bars were built or resized, or the UI scale or the screen changed
  if GetTime() >= (self.fitAt or 0) then
    self.fitAt = GetTime() + 0.5
    if math.abs((self:Size()) - (ns.Compat.Plain(self.holder:GetWidth()) or 0)) > 1 then self:ApplySize() end
  end
  local writing = writingIn() or nil
  if writing then self.posed = nil end -- the player opened it
  if self.posed then drawPose() return end
  if writing then self.closeAsked = nil end
  local frame = writing or staysOpen() or nil
  if frame ~= self.padOpen then setOpen(frame) end
  badge()
  listStandIn(frame, writing ~= nil)
  if not frame then return end

  local focused = ns.Pad:Live() and ns.Pad:HasFocus(frame)
  local holder = ns.Pad:FocusedWindow()
  if holder == standIn and not writing then takePad() end -- LT / RT, or the window over it closed
  -- the line as written; without the focus Blizzard empties the box
  if not focused then
    restoreDraft()
  elseif not self.touchAt or GetTime() - self.touchAt > 0.15 then
    keepDraft()
  end
  if focused then standOnBox(frame) end
  local behind = not writing and holder ~= nil and holder ~= standIn and holder ~= frame
  if givesWay(behind and holder) then
    self.padOther = nil
    self.closeAsked = true
    setOpen(nil)
    listStandIn(nil, false)
    return
  end
  if behind ~= (self.padBehind or false) then raise(true, behind) end
  kb.paged = ns.Pad:CountWindows(notOurs) > 0
  if focused and self.touchAt and GetTime() - self.touchAt > 0.15 then self.touchHold = nil end -- the pad keeps it up
  -- in combat only for a finger: the pad's keys can't be bound then
  local on = self.db.padKeyboard ~= false and not self.typedByHand and not frame.isGamepadMenuOpen
    and (not InCombatLockdown() or self.touched)
  setKeyboard(on and true or false)
  if kb.on and kb.view == "keys" and quickChanged() then fill() end
  -- the marked key: only while the chat has the pad
  local held = ns.Pad.held
  if focused and kb.on and kb.view ~= "read" then
    if held ~= currentKey() then ns.Pad:Hold(currentKey()) end
  elseif held and held:GetParent() == kb then
    ns.Pad:Hold(nil)
  end
  if not focused then dressBox(frame.editBox, behind and "LOW" or "DIALOG") end
  -- Blizzard's scroll glyph sits on the scroll bar, which the chat doesn't draw
  if _G.GamepadScrollBarHint then _G.GamepadScrollBarHint:SetAlpha(0) end
  self.padHintHidden = true
  drawLegend()
end

-- the panel's outline at rest: what the loot feed sits on, open or not
function M:PadPlaceRest()
  local x, top, bottom = self:PadInsets()
  self.restPanel:ClearAllPoints()
  self.restPanel:SetPoint("TOPLEFT", self.holder, "TOPLEFT", -x, top)
  self.restPanel:SetPoint("BOTTOMRIGHT", self.holder, "BOTTOMRIGHT", x, -bottom)
end

function M:PadSetup()
  if self.db.padLang == nil then
    self.db.padLang = GetLocale and GetLocale() == "ruRU" and "ru" or "en"
  end
  self.restPanel = CreateFrame("Frame", nil, UIParent)
  self:PadPlaceRest()
  self.padHolder = CreateFrame("Frame", nil, UIParent)
  self.padHolder:SetSize(1, 1)
  self.padHolder:SetPoint("TOP")
  standIn = CreateFrame("Frame", nil, UIParent) -- unseen; its middle gives the chat's place among the windows
  standIn:SetAllPoints(self.dockPanel)
  ns.Pad:Attach(standIn, { drive = "blizzard", noHintBar = true, stays = true, glow = function() return self.dockPanel end })

  local b = CreateFrame("Frame", nil, self.dockPanel)
  b:SetSize(16, 16)
  b:SetFrameStrata("MEDIUM")
  b:SetPoint("TOPRIGHT", self.dockPanel, "TOPRIGHT", -5, -5)
  local pill = M.CreatePill(b, "BACKGROUND")
  pill:Place({ b, "LEFT", 0 }, { b, "RIGHT", 0 }, nil, nil, 16)
  pill:SetColor(Theme:Color("raisedHover"))
  b.text = Theme:CreateFontString(b, 11)
  b.text:SetPoint("CENTER")
  b.text:SetTextColor(Theme:Color("warning"))
  b:Hide()
  b.count = 0
  self.padBadge = b

  applyStyle()
  self:ApplyPadLayout()
  local press = CreateFrame("Frame")
  press:RegisterEvent("GLOBAL_MOUSE_DOWN")
  press:RegisterEvent("PLAYER_REGEN_DISABLED")
  pcall(press.RegisterEvent, press, "ADDON_RESTRICTION_STATE_CHANGED")
  press:SetScript("OnEvent", function(_, event, button, state)
    if event == "PLAYER_REGEN_DISABLED" or (event == "ADDON_RESTRICTION_STATE_CHANGED"
        and button == Enum.AddOnRestrictionType.Combat and state == Enum.AddOnRestrictionState.Activating) then
      -- a fight starts: the pad goes back to the player, as with every window
      -- (Core/Combat.lua), before nothing can take the chat off the list any more.
      -- A line typed on a real keyboard is left alone.
      self.posed = nil
      if not ns.Pad:Live() or ns.Pad:Locked() then return end
      if ns.Pad:IsListed(standIn) then ns.Pad:Call("FrameHidden", standIn) end
      local chat = self.padOpen
      if chat and not self.typedByHand then
        self.closeAsked = true
        if ns.Pad:IsListed(chat) then ns.Pad:Call("FrameHidden", chat) end -- what B does
      end
      return
    end
    if button == "LeftButton" then ns:SafeCall("Chat:touch", onPress) end
  end)
end

-- a letter from a real keyboard (or Steam's): ours makes room until the next time
-- (and Escape in an empty line: closed, as B does)
function M:BoxBuilt(box)
  box:HookScript("OnEscapePressed", function(b)
    if self.padOpen and not b:HasFocus() then self.closeAsked = true end
  end)
  -- B: Blizzard calls it on the window the pad is on
  local chat = box.chatFrame
  if chat and chat.SmartNavigationCloseHandler then
    hooksecurefunc(chat, "SmartNavigationCloseHandler", function() if self.padOpen then self.closeAsked = true end end)
  end
  box:HookScript("OnChar", function()
    if self.padOpen and not self.padTyping then self.typedByHand = true end
  end)
end

--------------------------------------------------------------------------
-- The base, with a pad
--------------------------------------------------------------------------

M.boxAlpha = 0 -- a box you're not writing in has no room of its own

local setupPosition = M.SetupPosition
function M:SetupPosition()
  setupPosition(self)
  ns:SafeCall("Chat:pad", self.PadSetup, self)
end

local tick = M.Tick
function M:Tick(elapsed)
  self:PadTick()
  return tick(self, elapsed) or self.padOpen ~= nil or self.posed ~= nil
end

-- the emotes are a page of the keyboard (the key binding and /shards emotes have no panel here)
function M:CreateEmoteButton() Picker:Prepare() end
function Picker:Toggle()
  ns:Print("Emotes: open the chat and pick the smile beside Space.")
end

-- copy and the eye are for the mouse: they'd sit on the tabs' row for nothing
function M:UpdateButtons()
  for _, b in ipairs({ self.copyButton, self.pinButton }) do b:SetAlpha(0) end
end

-- the tabs' row: LB's sign before the first tab, RB's after the last, none of the mouse's buttons
function M:TabEnds() return 20, 22 end
local layTabs = M.LayTabs
function M:LayTabs()
  if not layTabs(self) then return end
  local dock = GeneralDockManager
  dock.RightTabHint:ClearAllPoints()
  if self.moreTabs:IsShown() then dock.RightTabHint:SetPoint("LEFT", self.moreTabs, "RIGHT", 1, 0)
  else dock.RightTabHint:SetPoint("BOTTOMLEFT", dock.scrollFrame, "BOTTOMRIGHT", 1, 1) end
  return true
end

-- the bigger text while writing
local applyFonts = M.ApplyFonts
function M:ApplyFonts()
  applyFonts(self)
  if self.padOpen then self:PadTextSizes() end
end

local keepFonts = M.KeepFonts
function M:KeepFonts()
  if not self.padOpen then return keepFonts(self) end
  -- the size at rest isn't what shows now
  local want = openSizes().lines
  for frame, state in pairs(self.frames) do
    local _, size = frame:GetFont()
    if state.docked and size and math.abs(size - want) > 0.5 then return self:PadTextSizes() end
  end
end

-- another width: the tabs may come or go with it
local applySize = M.ApplySize
function M:ApplySize()
  applySize(self)
  if not self.restPanel then return end
  self:PadPlaceRest()
  self:ApplyPadLayout()
end
