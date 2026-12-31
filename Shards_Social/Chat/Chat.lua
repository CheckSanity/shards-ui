local ns = Shards -- the core's namespace (this file is part of a load-on-demand pack)

-- Chat: restyles Blizzard's chat windows (never replaces them), so every
-- message, channel and keybind keeps working. DESIGN.md "Chat", board
-- "Chat · design & features".
--   look      one look: a translucent panel with a soft shadow, always there,
--             and a light dark layer behind the text (darker on hover)
--   tabs      pills, the selected one lit, an amber dot when a hidden tab has news
-- The row when there are many tabs (ChatTabs.lua), lines (ChatLines.lua), the input box (ChatInput.lua), copy and the
-- jump-to-latest pill (ChatCopy.lua) add to this module.
-- Taint: only textures are hidden and our own frames added; Blizzard's chat
-- functions are hooked after the fact (hooksecurefunc), never replaced, so
-- secret messages in instances keep flowing through Blizzard's own code.

local Theme = ns.Theme
local IsSecret = ns.Compat.IsSecret

-- Settings page (Core/Settings.lua); changes apply live (M:OnSettingChanged).
local FADE_SOURCE, FADE_OPACITY = ns.Fade.Rows({ desc = "How faint the chat gets while you're not using it.",
  enable = function(m) return m.db.fadeIdle ~= false end })
local SETTINGS = {
  { section = "Window", layout = "chat", desc = "Resizing the chat in Blizzard's Edit Mode sets an exact size." },
  { key = "size", pad = "own", type = "choice", label = "Window size", default = "standard",
    desc = "The size of the text area, narrower where it would reach your own frame. An exact width and height (More settings) take its place.",
    options = { { "compact", "Compact" }, { "standard", "Standard" }, { "large", "Large" } },
    set = function(m, v) m.db.size, m.db.width, m.db.height = v, 0, 0 end },
  { key = "width", type = "range", label = "Exact width", unit = "px", min = 200, max = 900, step = 10, advanced = true,
    desc = "Width of the text area, in place of the window size.",
    get = function(m) return (m:Size()) end,
    set = function(m, v) local _, h = m:Size(); m.db.width, m.db.height = v, h end,
    isDefault = function(m) return (m.db.width or 0) == 0 end,
    reset = function(m) m.db.width, m.db.height = 0, 0; m:ApplySize() end },
  { key = "height", type = "range", label = "Exact height", unit = "px", min = 50, max = 600, step = 10, advanced = true,
    desc = "Height of the text area, in place of the window size.",
    get = function(m) return select(2, m:Size()) end,
    set = function(m, v) local w = m:Size(); m.db.width, m.db.height = w, v end,
    isDefault = function(m) return (m.db.height or 0) == 0 end,
    reset = function(m) m.db.width, m.db.height = 0, 0; m:ApplySize() end },
  ns.Fade.OpacityRow({ default = 60, desc = "How solid the panel behind the chat is." }),
  ns.Fade.IdleRow({ what = "The whole chat", back = "with a new line, when you type or point at it" }),
  FADE_SOURCE, FADE_OPACITY,

  { section = "Lines", pad = "follow" },
  { key = "fontSize", pad = "own", type = "choice", label = "Text size", preset = true,
    desc = "Text size in every chat tab. Blizzard's font size menu changes it too.",
    options = { { 10, "10" }, { 11, "11" }, { 12, "12" }, { 13, "13" }, { 14, "14" }, { 15, "15" }, { 16, "16" } } },
  { key = "timestamps", type = "choice", label = "Timestamps", default = "short",
    desc = "The time before each line; click it to copy the line. Sets the game's own timestamps to match.",
    options = { { "off", "Off" }, { "short", "21:04" }, { "long", "21:04:12" } } },
  { key = "shortChannels", type = "toggle", label = "Short channel tags", default = true,
    desc = "G, P, R, Trade... instead of [Guild], [Party], [2. Trade - City]." },
  { key = "groupBlue", type = "toggle", label = "Blue group chat", default = true,
    desc = "Party, raid and instance chat in one clear blue. Off: the game's party colour (a pale lavender), which raid and instance follow too." },
  { key = "groupRoster", type = "toggle", label = "Group news on the Group tab", default = true,
    desc = "The Group tab also shows who joins and leaves (+ / -), quests shared with or by you (!), and a new leader, loot rules or invites (*)." },
  { key = "groupRosterSound", type = "toggle", label = "Sound on joins and leaves", default = true,
    desc = "A soft sound when someone joins or leaves your party or raid (once for many at a time)." },
  { key = "whisperSound", type = "toggle", label = "Sound on whispers", default = true,
    desc = "A sound for every whisper you receive, whichever tab is in front (at most every 2 seconds)." },
  { key = "classColors", type = "toggle", label = "Class-coloured names", default = true,
    desc = "Names in their class colour. Sets the game's own setting too, for the lines Blizzard draws." },
  { key = "playerTips", type = "toggle", label = "Player card on names", default = true,
    desc = "Pointing at a name shows class and race, and level, guild and zone when known: your group, guild and friends, anyone you shift-clicked (/who) or saw nearby." },
  { key = "itemLevels", type = "toggle", label = "Item level on gear links", default = true,
    desc = "A gear link is followed by its item level: [Ironforge Breastplate] 24." },
  { key = "webLinks", type = "toggle", label = "Clickable web links", default = true,
    desc = "Web addresses become links; a click puts the address in the input box, ready to copy." },
  { key = "foldRepeats", type = "toggle", label = "Fold repeats", default = true,
    desc = "The same message from the same person within a minute replaces the earlier line, with a count (×3)." },

  { section = "Mentions", pad = "follow", toggle = "mentions",
    desc = "Lines that say your name or a keyword get an amber dot, the word in amber." },
  { key = "keywords", type = "text", label = "Keywords", default = "", placeholder = "heals, Deadmines",
    desc = "More words to highlight, separated by commas." },
  { key = "sound", type = "toggle", label = "Sound", default = true,
    desc = "A soft sound when you're mentioned (at most every 4 seconds). Whispers have their own sound, under Lines." },

  { section = "Input", pad = "follow" },
  { key = "tabChannel", type = "toggle", label = "Talk in the tab's channel", default = true,
    desc = "On the Guild tab Enter opens Guild, on Group your group, on Whisp a reply. Other tabs keep what you used last." },
  { key = "arrowHistory", type = "toggle", label = "Up / Down without Alt", default = true,
    desc = "Up and Down in the input box step through the lines you sent (kept across reloads). Off: Alt+Up / Alt+Down." },
  { key = "emoteButton", type = "toggle", label = "Emotes button", default = true, only = "desktop",
    desc = "The smile at the chat's top right, seen while you point at the chat or type: emotes, voice emotes, macros and the language you speak." },

  { section = "Gamepad", only = "pad" },
  { key = "padKeyboard", pad = "own", type = "toggle", label = "On-screen keyboard", default = true,
    desc = "Letters to pick with the controller, under the chat while you write. It steps aside in combat and when you type on a real keyboard." },

  { section = "Tabs", pad = "follow" },
  { key = "addTabs", type = "button", label = "Default tabs", button = "Add tabs",
    desc = "Adds the Whisp, Guild and Group tabs that are missing. A tab you renamed or closed is left alone.",
    func = function(m)
      local n = m:AddDefaultTabs()
      ns:Print(n > 0 and (n .. " chat tab(s) added.") or "Those tabs are already there.")
    end },
  { key = "keepHistory", type = "toggle", label = "Keep chat across reloads", default = true,
    desc = "The last 40 lines of each tab come back, a little dimmer, after a reload." },
}

local M = ns:NewModule("Chat", {
  settings = SETTINGS,
  defaults = {
    defaultTabs = false,     -- Whisp / Guild / Group made once
    history = {},            -- sent lines, kept across reloads
    log = {},                -- the last lines of each tab, by window number
    width = 0, height = 0,   -- an exact size instead of the window size (0 = none)
  },
  presets = {
    -- (size here too: kept for each gamepad screen size)
    desktop = { fontSize = 13, size = "standard" },
    laptop = { fontSize = 12 },
    handheld = { fontSize = 10, size = "standard" },
  },
})

-- the text area's size: three fixed choices per layout preset (no dragging)
local SIZES = {
  desktop = { compact = { 340, 150 }, standard = { 400, 190 }, large = { 480, 250 } },
  -- at rest, beside the gamepad bars, 6, 10 or 14 lines of 13; on 16:10 ChatPad.lua narrows it to
  -- the room there (235). Writing: ChatPad.lua
  handheld = { compact = { 264, 78 }, standard = { 264, 130 }, large = { 264, 182 } },
}

-- where the main window sits (Edit Mode moves it): text area's bottom-left
local POINTS = {
  desktop = { "BOTTOMLEFT", "BOTTOMLEFT", 24, 60 },
  handheld = { "BOTTOMLEFT", "BOTTOMLEFT", 18, 16 }, -- its panel is 8 from the corner
}

local NEIGHBOURS = { "unit:player", "unit:pet" } -- the frames right of it
local SIDE, GAP, MIN_W = 16, 8, 200 -- panel around the text, panel to those frames, the narrowest text

-- Always shown? Your setting, unless Group Mode overrides it while you're in
-- a group (pinOverride; cleared when you leave the group or use the pin button).
function M:Pinned()
  if self.pinOverride ~= nil then return self.pinOverride end
  return self.db.fadeIdle == false
end

function M:Size()
  if (self.db.width or 0) > 0 and (self.db.height or 0) > 0 then return self.db.width, self.db.height end
  local set = SIZES[ns.Input:Layout()] or SIZES.desktop
  local s = set[self.db.size or "standard"] or set.standard
  local room = self:Room()
  return room and math.max(MIN_W, math.min(s[1], room)) or s[1], s[2]
end

-- The widest text area that leaves the player and pet frames free (nil: nothing to mind). The
-- HUD hangs on the screen's centre and the chat on its corner: on a 16:10 laptop or at a larger
-- UI scale they meet. A chat moved in Edit Mode, or given an exact size, is left as it is.
function M:Room()
  if ns.Movers:GetSavedPosition("chat") then return nil end
  local middle, left = UIParent:GetWidth() / 2, nil
  for _, key in ipairs(NEIGHBOURS) do
    local mover = not ns.Movers.disabled[key] and ns.Movers:Get(key)
    local x = mover and ns.Compat.Plain(mover:GetLeft())
    if x and x < middle and (not left or x < left) then left = x end
  end
  if not left then return nil end
  local room = math.floor(left - GAP - SIDE - POINTS.desktop[3])
  return room >= MIN_W and room or nil -- (moved over the chat by hand: theirs to sort out)
end

-- the screen, the UI scale or the frames beside it changed
function M:Refit()
  if not self.holder then return end
  if math.abs((self:Size()) - (ns.Compat.Plain(self.holder:GetWidth()) or 0)) > 1 then self:ApplySize() end
end

-- Blizzard's own Edit Mode changed the chat's size: take it
function M:FromBlizzard(w, h)
  if self.placing or self.applyingSize then return end
  local editing = EditModeManagerFrame and EditModeManagerFrame:IsShown()
  if not editing then return end
  local cw, ch = self:Size()
  w, h = math.floor((w or cw) + 0.5), math.floor((h or ch) + 0.5)
  if w == cw and h == ch then return end
  self.db.width, self.db.height = w, h
  C_Timer.After(0, function() self:ApplySize() end)
end

M.TEX = [[Interface\AddOns\Shards\Media\Textures\]]

-- every chat frame we styled, by frame
M.frames = {}

--------------------------------------------------------------------------
-- Small helpers shared by the chat files
--------------------------------------------------------------------------

-- group chat reads as one: raid and instance lines take party blue too
-- (raid warnings keep their own colour: they are alerts)
local GROUP_COLOR = {
  PARTY_LEADER = "PARTY", PARTY_GUIDE = "PARTY", RAID = "PARTY", RAID_LEADER = "PARTY",
  INSTANCE_CHAT = "PARTY", INSTANCE_CHAT_LEADER = "PARTY",
}

-- WoW's classic colour for a chat type (guild green, party blue, whisper
-- pink...), a touch softer: 88% the colour, 12% a light grey
function M.ChatColor(chatType, channelIndex)
  chatType = GROUP_COLOR[chatType] or chatType
  local info = (chatType == "CHANNEL" and channelIndex and ChatTypeInfo["CHANNEL" .. channelIndex])
    or ChatTypeInfo[chatType] or ChatTypeInfo.SAY
  local r, g, b = info and info.r or 1, info and info.g or 1, info and info.b or 1
  return r * 0.88 + 0.1, g * 0.88 + 0.1, b * 0.88 + 0.1
end

function M.ChatHex(chatType, channelIndex)
  local r, g, b = M.ChatColor(chatType, channelIndex)
  return string.format("%02x%02x%02x", r * 255, g * 255, b * 255)
end

function M.Hex(key)
  local r, g, b = Theme:Color(key)
  return string.format("%02x%02x%02x", r * 255, g * 255, b * 255)
end

-- hide every texture of a frame (Blizzard's art); ours are made afterwards
function M.HideTextures(frame)
  if not frame then return end
  for _, region in ipairs({ frame:GetRegions() }) do
    if region:IsObjectType("Texture") then region:SetAlpha(0) end
  end
end

-- a pill made of three textures (caps + stretched middle), behind `owner`
local PILL_H = 18 -- tab pill height (its round ends are half of it)

function M.CreatePill(parent, layer)
  local pill = {}
  for i, coords in ipairs({ { 0, 0.25 }, { 0.25, 0.75 }, { 0.75, 1 } }) do
    local t = parent:CreateTexture(nil, layer or "BACKGROUND")
    t:SetTexture(M.TEX .. "pill")
    t:SetTexCoord(coords[1], coords[2], 0, 1)
    pill[i] = t
  end
  function pill:Place(left, right, top, bottom, height)
    local w = height / 2
    self[1]:ClearAllPoints(); self[2]:ClearAllPoints(); self[3]:ClearAllPoints()
    self[1]:SetSize(w, height); self[3]:SetSize(w, height)
    self[1]:SetPoint("LEFT", left[1], left[2], left[3], left[4] or 0)
    self[3]:SetPoint("RIGHT", right[1], right[2], right[3], right[4] or 0)
    self[2]:SetPoint("TOPLEFT", self[1], "TOPRIGHT")
    self[2]:SetPoint("BOTTOMRIGHT", self[3], "BOTTOMLEFT")
  end
  function pill:SetColor(r, g, b, a)
    for i = 1, 3 do self[i]:SetVertexColor(r, g, b, a or 1) end
  end
  function pill:SetShown(on)
    for i = 1, 3 do self[i]:SetShown(on) end
  end
  return pill
end

local function hideForever(frame)
  if not frame or frame.shardsHidden then return end
  frame.shardsHidden = true
  frame:SetAlpha(0)
  if frame.EnableMouse then frame:EnableMouse(false) end
  hooksecurefunc(frame, "SetAlpha", function(self, a) if a ~= 0 then self:SetAlpha(0) end end)
end

--------------------------------------------------------------------------
-- Windows
--------------------------------------------------------------------------

function M:ApplyFont(frame, want)
  local _, size = frame:GetFont()
  size = want or self.db.fontSize or size
  frame:SetFont(Theme:Font("medium"), size, "") -- board: text in Inter Medium
  if frame.SetIndentedWordWrap then frame:SetIndentedWordWrap(false) end -- no hanging indent
  frame:SetShadowColor(0, 0, 0, 0.8)
  frame:SetShadowOffset(1, -1)
  frame:SetSpacing(size <= 11 and 3 or 5) -- 13px text on 19px lines (board); small text closer
end

-- panel (glass, always there) + shade (dark layer behind the messages only,
-- light always, darker while you hover or type). The lowest layer: tabs,
-- text and input are drawn on top.
function M:PanelFor(frame)
  local docked = frame == _G.ChatFrame1 or frame.isDocked
  if docked and self.dockPanel then return self.dockPanel, self.dockShade end
  local ref = docked and _G.ChatFrame1 or frame
  local parent = docked and UIParent or frame -- the dock's stays while tabs switch

  local panel = CreateFrame("Frame", nil, parent, "BackdropTemplate")
  panel:SetPoint("TOPLEFT", ref, "TOPLEFT", -16, 36)  -- board: 8 panel + 8 line padding; 10 + tab row
  panel:SetPoint("BOTTOMRIGHT", ref, "BOTTOMRIGHT", 16, -46) -- input row + 8
  panel:SetFrameStrata("BACKGROUND")
  panel:SetFrameLevel(1)
  panel:EnableMouse(false)
  Theme:ApplyBackdrop(panel, "panel")
  local pr, pg, pb = Theme:Color("chatPanel")
  panel:SetBackdropColor(pr, pg, pb, (self.db.opacity or 60) / 100)
  self.panels = self.panels or {}
  table.insert(self.panels, panel)
  Theme:CreateShadow(panel, 2)

  local shade = CreateFrame("Frame", nil, panel)
  shade:SetFrameLevel(2)
  shade:SetPoint("TOPLEFT", ref, "TOPLEFT", -10, 2)   -- starts under the tab row
  shade:SetPoint("BOTTOMRIGHT", ref, "BOTTOMRIGHT", 10, -4)
  shade:EnableMouse(false)
  local tex = shade:CreateTexture(nil, "BACKGROUND")
  tex:SetAllPoints()
  tex:SetColorTexture(0, 0, 0, 1)
  shade:SetAlpha(0.25)
  shade.dark = 0

  if docked then self.dockPanel, self.dockShade = panel, shade end
  return panel, shade
end

function M:StyleFrame(frame)
  if not frame or self.frames[frame] then return end
  local name = frame:GetName()
  local state = { frame = frame, last = 0 }
  self.frames[frame] = state

  -- Blizzard's art off: background, border, side buttons
  frame:DisableDrawLayer("BACKGROUND")
  frame:DisableDrawLayer("BORDER")
  if frame.buttonFrame then hideForever(frame.buttonFrame) end
  if frame.ScrollBar then hideForever(frame.ScrollBar) end
  if frame.ScrollToBottomButton then hideForever(frame.ScrollToBottomButton) end
  -- Blizzard's Edit Mode keeps room for its tabs, buttons and input box (32 px left and below) between
  -- the main window and the screen's edge, each time it applies a layout: near a corner the text was
  -- pushed out of our panel. The panel is ours, so the text needs no such room.
  local clamping
  local function noRoom()
    if clamping then return end
    clamping = true
    frame:SetClampRectInsets(0, 0, 0, 0)
    clamping = false
  end
  hooksecurefunc(frame, "SetClampRectInsets", noRoom)
  noRoom()
  -- this client draws the text in an inner container with its own inset:
  -- make it fill the window so the text starts where the design says
  if frame.FontStringContainer then
    frame.FontStringContainer:ClearAllPoints()
    frame.FontStringContainer:SetAllPoints(frame)
  end
  hideForever(_G[name .. "ResizeButton"])

  self:ApplyFont(frame)
  if self.db.fontSize and FCF_SetChatWindowFontSize then
    self.applyingFont = true
    pcall(FCF_SetChatWindowFontSize, nil, frame, self.db.fontSize)
    self.applyingFont = false
  end

  -- glass panel and reading shade: one shared by every docked tab (switching
  -- tabs changes only the text, nothing blinks); a window of its own has its own
  state.panel, state.shade = self:PanelFor(frame)
  state.docked = frame == _G.ChatFrame1 or frame.isDocked

  -- remember when news arrived (post-hook: Blizzard's call stays untouched)
  hooksecurefunc(frame, "AddMessage", function()
    state.last = GetTime()
    if not M.restoring then
      M:MarkUnread(frame)
      if frame:IsVisible() then M.lastNews = GetTime() end -- unpinned: new lines show for a while
    end
  end)
  self:HookLinks(frame)
  -- lines never vanish one by one: the whole chat turns faint (M:Tick). Blizzard turns its
  -- fading back on when a controller leaves the chat
  frame:SetFading(false)
  hooksecurefunc(frame, "UnfocusGamepad", function(f) f:SetFading(false) end)

  self:StyleTab(frame)
  if self.StyleEditBox then self:StyleEditBox(frame) end
  if frame.editBox then
    local function wake() M:Wake() end
    frame.editBox:HookScript("OnEditFocusGained", wake)
    frame.editBox:HookScript("OnEditFocusLost", wake)
  end
  if self.AddJumpPill then self:AddJumpPill(frame) end
end

--------------------------------------------------------------------------
-- Tabs: pills, an amber dot for news
--------------------------------------------------------------------------

function M:StyleTab(frame)
  local tab = _G[frame:GetName() .. "Tab"]
  if not tab or tab.shards then return end
  M.HideTextures(tab)
  tab:SetFrameStrata("LOW") -- above the panel and shade (BACKGROUND)
  -- the tab's own channel for the input as soon as it's picked
  tab:HookScript("OnClick", function()
    C_Timer.After(0, function() if M.ApplyTabChannelAll then M:ApplyTabChannelAll() end end)
  end)
  local text = tab.Text or _G[tab:GetName() .. "Text"]
  if text then
    text:SetFont(Theme.media.font, Theme:TextSize(11), "")
    text:SetShadowOffset(0, 0)
    text:SetWordWrap(false)
  end
  local pill = M.CreatePill(tab, "BACKGROUND")
  -- around the text itself (Blizzard draws it off-centre in the tab), so the
  -- label always sits in the middle of its pill; compact: 3px each side
  if text then
    pill:Place({ text, "LEFT", -3 }, { text, "RIGHT", 3 }, nil, nil, PILL_H)
  else
    pill:Place({ tab, "LEFT", 2 }, { tab, "RIGHT", -2 }, nil, nil, 19)
  end
  pill:SetColor(Theme:Color("chatTabOn"))
  -- news in a tab you're not looking at, inside its pill on the right: an
  -- amber dot, or the count on whisper tabs; the pill turns faint amber
  local dot = M.CreatePill(tab, "OVERLAY") -- two round ends: a circle
  dot:SetColor(Theme:Color("warning"))
  dot:SetShown(false)
  local count = tab:CreateFontString(nil, "OVERLAY")
  count:SetFont(Theme.media.font, 10, "")
  count:SetShadowOffset(0, 0)
  count:SetJustifyH("LEFT")
  count:SetTextColor(Theme:Color("warning"))
  count:Hide()
  tab.shards = { pill = pill, dot = dot, count = count, text = text, frame = frame }
  -- Blizzard's resizes (new / renamed windows) end at our compact size
  hooksecurefunc(tab, "SetWidth", function(t) M:SizeTab(t) end)
  tab:HookScript("OnShow", function(t) M:SizeTab(t) end)
  self:HoldAlpha(tab)
  self:UpdateTab(tab)
end

-- Blizzard fades tabs on its own timer; here they follow the panel
function M:HoldAlpha(tab)
  hooksecurefunc(tab, "SetAlpha", function(t, a)
    local want = M.tabAlpha or 1
    if not M.settingTabs and math.abs((a or 0) - want) > 0.01 then
      M.settingTabs = true
      t:SetAlpha(want)
      M.settingTabs = false
    end
  end)
end

-- which chat type colours a tab's label: tabs that show one kind of chat
-- (and not Say) take that colour
function M:TabColorType(frame)
  if not frame or frame == _G.ChatFrame2 or M.IsGeneralTab(frame) then return nil end
  if M.Shows(frame, "GUILD") then return "GUILD" end
  if M.Shows(frame, "PARTY") or M.Shows(frame, "RAID") or M.Shows(frame, "INSTANCE_CHAT") then return "PARTY" end
  if M.Shows(frame, "WHISPER") or M.Shows(frame, "BN_WHISPER") then return "WHISPER" end
  return nil
end

function M:UpdateTab(tab)
  local s = tab and tab.shards
  if not s then return end
  -- (a tab picked from Blizzard's list of tabs leaves SELECTED_CHAT_FRAME as it was)
  local front = s.frame.isDocked and GeneralDockManager and FCFDock_GetSelectedWindow(GeneralDockManager) or SELECTED_CHAT_FRAME
  local selected = front == s.frame
  s.pill.selected = selected and true or false -- SizeTab draws it (selected, or news)
  if s.text then
    -- the colour of the tab's messages (guild green, group blue, whisper pink),
    -- shaded when not selected; general tabs white / grey
    local chatType = self:TabColorType(s.frame)
    if chatType then
      -- the full colour (not softened like lines), a little see-through
      -- when not selected so the hue stays clear
      local info = ChatTypeInfo[chatType]
      local r, g, b = info and info.r or 1, info and info.g or 1, info and info.b or 1
      s.text:SetTextColor(r, g, b, selected and 1 or 0.7)
    else
      s.text:SetTextColor(Theme:Color(selected and "text" or "textSecondary"))
    end
  end
  if selected then
    s.news = nil
    local state = self.frames[s.frame]
    if state then state.unread = 0 end
  end
  self:SizeTab(tab) -- Blizzard moves the label when a tab is picked: back in place
end

local PAD = 8       -- label to the pill's ends, each side
local DOT = 5       -- the news dot
local GAP = 3       -- label letters to the dot / count
local END_PAD = 5   -- dot / count to the pill's round end
local LABEL_MAX = 120 -- a longer name ends in dots
local LABEL_SECRET = 70 -- a name the game keeps to itself (a friend's whisper tab): it can't be measured
local COUNT_W = 6   -- room kept for a one-digit count (more digits widen the tab)

local function isWhisperTab(frame)
  return (M.Shows(frame, "WHISPER") or M.Shows(frame, "BN_WHISPER")) and not M.Shows(frame, "SAY")
end

-- tabs as wide as their label (Blizzard's are wide and fixed), so the
-- pills sit close together, with room on the right for the news dot or
-- count, kept even when there is none so nothing shifts. Blizzard resizes
-- tabs when a window is made or renamed: the size is kept then too.
function M:SizeTab(tab)
  local s = tab and tab.shards
  if not (s and s.text and tab:IsShown()) or tab.shardsSizing then return end
  local whisper = isWhisperTab(s.frame)
  -- the label: PAD from the pill's ends, but the pill never narrower
  -- than its height (its two round ends would overlap and draw wrong)
  local natural = ns.Compat.Plain(s.text:GetUnboundedStringWidth())
  local tw = math.min(natural or LABEL_SECRET, LABEL_MAX)
  s.text:SetWidth(tw == natural and 0 or tw) -- 0: as wide as its letters (Blizzard cuts them to its own size)
  local pad = math.max(PAD, (PILL_H - tw) / 2)
  local half = tw / 2 -- from the label's centre: Blizzard's box is wider than its letters

  -- what's showing on the right: nothing, the dot or the count
  local news = s.news
  local newsW = 0
  s.dot:SetShown(false)
  s.count:Hide()
  if news == "dot" then
    newsW = DOT
    local x = half + GAP + DOT / 2
    s.dot:Place({ s.text, "CENTER", x - DOT / 2 }, { s.text, "CENTER", x + DOT / 2 }, nil, nil, DOT)
    s.dot:SetShown(true)
  elseif news then
    s.count:SetText(news)
    newsW = ns.Compat.Plain(s.count:GetStringWidth()) or 6
    s.count:ClearAllPoints()
    s.count:SetPoint("LEFT", s.text, "CENTER", half + GAP, 0)
    s.count:Show()
  end

  -- the pill: around the label, and around the news too when there is some
  local right = news and (half + GAP + newsW + END_PAD) or (half + pad)
  s.pill:Place({ s.text, "CENTER", -(half + pad) }, { s.text, "CENTER", right }, nil, nil, PILL_H)
  local selected = s.pill.selected
  if selected then
    s.pill:SetColor(Theme:Color("chatTabOn"))
  elseif news then
    local r, g, b = Theme:Color("warning")
    s.pill:SetColor(r, g, b, 0.16)
  end
  s.pill:SetShown((selected or news) and true or false)

  -- the label at the tab's left, all the room for news on its right
  if not s.textY then
    local _, _, _, _, y = s.text:GetPoint(1)
    s.textY = ns.Compat.Plain(y) or 0
  end
  s.text:ClearAllPoints()
  s.text:SetPoint("CENTER", tab, "LEFT", 1 + pad + half, s.textY)
  -- room on the right: the pad, or what news needs (the dot or count fits
  -- mostly in the pad, so tabs stay close together)
  local room = GAP + math.max(whisper and COUNT_W or DOT, newsW) + END_PAD
  tab.shardsSizing = true
  local width = math.max(22, 2 + pad + tw + math.max(pad, room))
  tab:SetWidth(width)
  tab.shardsSizing = nil
  if s.width ~= width or s.laidNews ~= news then
    s.width, s.laidNews = width, news
    self:Once("LayTabs")
  end
end

-- M[method], once on the next frame, however often it is asked for
local queued = {}
function M:Once(method)
  if queued[method] then return end
  queued[method] = true
  C_Timer.After(0, function()
    queued[method] = nil
    ns:SafeCall("Chat:" .. method, self[method], self)
  end)
end

function M:CompactTabs()
  for frame in pairs(self.frames) do
    self:SizeTab(_G[frame:GetName() .. "Tab"])
  end
  self:LayTabs()
end

function M:UpdateTabs()
  for frame in pairs(self.frames) do
    local tab = _G[frame:GetName() .. "Tab"]
    if tab then self:UpdateTab(tab) end
  end
end

-- another tab in front: the pill and the input's channel follow
function M:TabPicked()
  self:UpdateTabs()
  if self.ApplyTabChannelAll then self:ApplyTabChannelAll() end
end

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
M.Shows = shows

-- a general tab: everything, Say and Guild among it (the Group tab shows
-- Say too, from your group only, so Say alone doesn't make a tab general)
function M.IsGeneralTab(frame)
  return shows(frame, "SAY") and shows(frame, "GUILD")
end

-- a group tab: party chat, not guild (the default Group tab, or your own)
function M.IsGroupTab(frame)
  return frame ~= _G.ChatFrame2 and shows(frame, "PARTY") and not shows(frame, "GUILD")
end

-- is this sender in your group (or you)? Names may carry "-Realm".
function M.InGroup(sender)
  if type(sender) ~= "string" or ns.Compat.IsSecret(sender) or sender == "" then return false end
  local name = Ambiguate and Ambiguate(sender, "none") or sender:match("^[^%-]+")
  if name == UnitName("player") then return true end
  return (UnitInRaid(name) or UnitInParty(name)) and true or false
end

-- news in a tab you're not looking at: a dot, or a count on whisper tabs.
-- The Combat Log and windows of their own (not docked) don't count.
function M:MarkUnread(frame)
  if frame:IsVisible() or frame == _G.ChatFrame2 or not frame.isDocked then return end
  local state = self.frames[frame]
  local tab = _G[frame:GetName() .. "Tab"]
  local s = tab and tab.shards
  if not state or not s then return end
  state.unread = (state.unread or 0) + 1
  if isWhisperTab(frame) then
    s.news = state.unread > 99 and "99+" or tostring(state.unread)
  else
    s.news = "dot"
  end
  self:SizeTab(tab)
end

function M:SetTabAlert(frame, on)
  local tab = frame and _G[frame:GetName() .. "Tab"]
  local s = tab and tab.shards
  if not s then return end
  if on and not s.news then s.news = "dot" elseif not on and s.news == "dot" then s.news = nil end
  self:SizeTab(tab)
end

--------------------------------------------------------------------------
-- Fading: the panel and our buttons follow hover, typing and news
--------------------------------------------------------------------------

local function overChat(state)
  local f = state.frame
  if f:IsMouseOver(30, -44, -8, 8) then return true end
  local eb = f.editBox
  return eb and eb:IsShown() and eb:HasFocus()
end

function M:Typing()
  local eb = ChatFrameUtil.GetActiveWindow()
  return eb ~= nil
end

-- Ten times a second: is there anything to move? Then every frame until it is there.
function M:StartTick()
  local driver = CreateFrame("Frame")
  driver:Hide()
  driver:SetScript("OnUpdate", function(d, elapsed)
    if not self:Tick(elapsed) then d:Hide() end
  end)
  self.driver = driver
  C_Timer.NewTicker(0.1, function()
    if not driver:IsShown() and self:Tick(0) then driver:Show() end
  end)
end

-- on the next frame, not up to 0.1 s later
function M:Wake()
  if self.driver then self.driver:Show() end
end

-- one step; true while something still moves
function M:Tick(elapsed)
  local typing = self:Typing() or self:TabListOpen()
  local dockActive, moving = false, false
  for _, state in pairs(self.frames) do
    if state.frame:IsVisible() then
      local active = typing or overChat(state) or state.frame == self.padOpen
      state.active = active
      if state.docked and active then dockActive = true end
      -- the shared shade: light always, darker while you hover or type
      local shade = state.shade
      local want = active and 1 or 0
      local dark = shade.dark or 0
      if dark ~= want then
        dark = want > dark and math.min(1, dark + elapsed * 5) or math.max(0, dark - elapsed * 2)
        shade.dark = dark
        shade:SetAlpha(0.25 + 0.25 * dark)
        moving = moving or dark ~= want
      end
    end
  end
  self.dockActive = dockActive

  -- the shared idle rules (Core/Fade.lua). Pinned: always shown. Unpinned:
  -- General "Fade after" s after you last hovered or typed, or the last new line, the
  -- whole chat (panel, tabs, input, messages) turns faint, never invisible
  local pinned = self:Pinned()
  local faint = ns.Fade:Alpha(self.db) -- General page, or the module's own
  if dockActive then self.lastAwake = GetTime() end
  local quiet = GetTime() - math.max(self.lastAwake or 0, self.lastNews or 0) >= ns.Fade:Delay()
  local current, target = self.uiAlpha, (pinned or not quiet) and 1 or faint
  self.uiAlpha = ns.Fade:Toward(current or 1, target, elapsed)
  if self.uiAlpha ~= target then moving = true end
  if self.dockPanel and self.uiAlpha ~= current then self.dockPanel:SetAlpha(self.uiAlpha) end
  -- the input box too, unless you're typing in it
  for frame in pairs(self.frames) do
    local eb = frame.editBox or _G[frame:GetName() .. "EditBox"]
    if eb and eb.shards then
      local want = (eb:HasFocus() or frame == self.padOpen) and 1 or self.boxAlpha or self.uiAlpha
      if math.abs(eb:GetAlpha() - want) > 0.01 then eb:SetAlpha(want) end
    end
  end
  for frame, state in pairs(self.frames) do
    if state.docked and math.abs(frame:GetAlpha() - self.uiAlpha) > 0.01 then frame:SetAlpha(self.uiAlpha) end
  end
  -- tabs follow (Blizzard's own fading is held off)
  if math.abs((self.tabAlpha or -1) - self.uiAlpha) > 0.01 then
    self.tabAlpha = self.uiAlpha
    self.settingTabs = true
    for frame in pairs(self.frames) do
      local tab = _G[frame:GetName() .. "Tab"]
      if tab and tab.shards then tab:SetAlpha(self.uiAlpha) end
    end
    if self.moreTabs then self.moreTabs:SetAlpha(self.uiAlpha) end
    self.settingTabs = false
  end
  return self:UpdateButtons(elapsed) or moving
end

--------------------------------------------------------------------------
-- Default tabs (board): Whispers, Guild, Group next to General, each
-- with only its own messages. Made once; the settings button adds any that
-- are missing (a tab you renamed or closed is not touched).
--------------------------------------------------------------------------

-- names: the game's own words in the client's language (WHISPER = "Шепот"
-- on a Russian client), English if a client lacks one
local DEFAULT_TABS = {
  { "Whisp", "WHISPER", { "WHISPER", "BN_WHISPER" } },
  { "Guild", "GUILD", { "GUILD", "OFFICER", "GUILD_ACHIEVEMENT" } },
  { "Group", "GROUP", { "PARTY", "PARTY_LEADER", "RAID", "RAID_LEADER", "RAID_WARNING",
    "INSTANCE_CHAT", "INSTANCE_CHAT_LEADER" } },
}
-- also on the Group tab: Say, Yell and emotes (only from your group: ChatLines),
-- bosses (always) and other NPCs (only inside a dungeon or raid).
local GROUP_EXTRAS = { "SAY", "YELL", "EMOTE", "MONSTER_SAY", "MONSTER_YELL", "MONSTER_EMOTE",
  "MONSTER_WHISPER", "MONSTER_BOSS_EMOTE", "MONSTER_BOSS_WHISPER" }
for _, g in ipairs(GROUP_EXTRAS) do table.insert(DEFAULT_TABS[3][3], g) end

local function tabName(def)
  if GetLocale and GetLocale():sub(1, 2) == "en" then return def[1] end
  local word = _G[def[2]]
  return type(word) == "string" and word ~= "" and word or def[1]
end

local function findTab(name)
  for i = 1, NUM_CHAT_WINDOWS or 10 do
    local frame = _G["ChatFrame" .. i]
    local tab = _G["ChatFrame" .. i .. "Tab"]
    if frame and tab and (frame:IsShown() or tab:IsShown() or frame.isDocked) then
      local label = GetChatWindowInfo and GetChatWindowInfo(i)
      if label == name then return frame end
    end
  end
end

function M:AddDefaultTabs()
  if InCombatLockdown() then ns:RunAfterCombat(function() self:AddDefaultTabs() end) return 0 end
  local added = 0
  for _, def in ipairs(DEFAULT_TABS) do
    local name = tabName(def)
    if not findTab(name) then
      local frame = FCF_OpenNewWindow(name)
      if frame then
        frame:RemoveAllMessageGroups()
        frame:RemoveAllChannels()
        for _, group in ipairs(def[3]) do frame:AddMessageGroup(group) end
        ns:SafeCall("Chat:style", self.StyleFrame, self, frame)
        self:ApplyFont(frame)
        if FCF_SetChatWindowFontSize then
      self.applyingFont = true
      pcall(FCF_SetChatWindowFontSize, nil, frame, self.db.fontSize)
      self.applyingFont = false
    end
        added = added + 1
      end
    end
  end
  self:CombatLogLast()
  -- back to General
  if FCF_SelectDockFrame and GeneralDockManager then pcall(FCF_SelectDockFrame, _G.ChatFrame1) end
  self:UpdateTabs()
  return added
end

-- the Combat Log tab goes to the end of the row
function M:CombatLogLast()
  local log, dock = _G.ChatFrame2, GeneralDockManager
  if not log or not log.isDocked or not dock or not FCF_DockFrame then return end
  local docked = dock.DOCKED_CHAT_FRAMES or (FCFDock_GetChatFrames and FCFDock_GetChatFrames(dock))
  if not docked or docked[#docked] == log then return end
  local count = #docked
  if FCFDock_RemoveChatFrame then pcall(FCFDock_RemoveChatFrame, dock, log) end
  pcall(FCF_DockFrame, log, count, false) -- back in, as the last tab (saved by the game)
  if FCF_SelectDockFrame then pcall(FCF_SelectDockFrame, _G.ChatFrame1) end
end

--------------------------------------------------------------------------
-- Combat Log filter bar ("My actions / What happened to me?"): transparent,
-- Shards font, grey labels like the tabs
--------------------------------------------------------------------------

function M:StyleCombatLogBar()
  local bar = _G.CombatLogQuickButtonFrame_Custom
  if not bar or bar.shards then return end
  bar.shards = true
  M.HideTextures(bar)
  if _G.CombatLogQuickButtonFrame_CustomTexture then _G.CombatLogQuickButtonFrame_CustomTexture:SetAlpha(0) end
  hideForever(_G.CombatLogQuickButtonFrame_CustomProgressBar)
  local function styleButtons()
    for i = 1, 20 do
      local b = _G["CombatLogQuickButtonFrameButton" .. i]
      if not b then break end
      local text = b:GetFontString()
      if text then
        text:SetFont(Theme.media.font, Theme:TextSize(11), "")
        text:SetShadowOffset(0, 0)
        text:SetTextColor(Theme:Color("textSecondary"))
      end
    end
  end
  styleButtons()
  if FCF_SetCombatLogButtonText then hooksecurefunc("FCF_SetCombatLogButtonText", styleButtons) end
  if Blizzard_CombatLog_Update_QuickButtons then hooksecurefunc("Blizzard_CombatLog_Update_QuickButtons", styleButtons) end
end

--------------------------------------------------------------------------
-- Links: hovering an item shows the Shards item tooltip (as in the bags),
-- other links Blizzard's. Shift: Blizzard's, with comparison.
--------------------------------------------------------------------------

function M:HookLinks(frame)
  frame:HookScript("OnHyperlinkEnter", function(f, link)
    if IsSecret(link) or type(link) ~= "string" then return end
    -- only links that have a tooltip: asking for one of a profession link
    -- (trade:) opens that profession's window; those open on click instead.
    -- Player names: a card of what's known about them (ChatPlayers.lua).
    local kind = link:match("^(%a+):")
    local player = kind == "player" and M.db.playerTips ~= false and M.ShowPlayerTip
    if not player and not ns.Hint.TIP_KINDS[kind or ""] then return end
    -- right by the link: a tiny anchor at the cursor owns the tooltip
    local hover = M.hoverAnchor
    if not hover then
      hover = CreateFrame("Frame", nil, UIParent)
      hover:SetSize(1, 1)
      M.hoverAnchor = hover
    end
    local scale = UIParent:GetEffectiveScale()
    local x, y = GetCursorPosition()
    hover:ClearAllPoints()
    hover:SetPoint("BOTTOMLEFT", UIParent, "BOTTOMLEFT", x / scale, y / scale + 6)
    if player then
      f.shardsTip = M:ShowPlayerTip(hover, link)
    else
      f.shardsTip = ns.Hint:ShowLink(hover, link) -- items, spells, currencies... in the Shards tooltip
    end
    f.shardsTipOwner = hover
  end)
  frame:HookScript("OnHyperlinkLeave", function(f)
    if f.shardsTip == "player" then M:HidePlayerTip(f.shardsTipOwner or f) end
    ns.Hint:HideLink(f.shardsTipOwner or f, f.shardsTip)
    f.shardsTip = nil
  end)
end

--------------------------------------------------------------------------
-- Clicked links (item, quest, spell...): the Shards tooltip pinned by the
-- cursor in place of Blizzard's ItemRefTooltip; a click elsewhere closes it.
-- Shift / Ctrl clicks keep doing what they do (link in chat, try on).
--------------------------------------------------------------------------

local PINNED = { item = true, quest = true, spell = true, enchant = true, currency = true, achievement = true, talent = true }

function M:SetupPinnedLinks()
  local tip = _G.ItemRefTooltip
  if not tip or not SetItemRef then return end
  local anchor = CreateFrame("Frame", nil, UIParent)
  anchor:SetSize(1, 1)
  self.pinAnchor = anchor
  -- Decided right here, in the same frame as Blizzard's SetItemRef: its
  -- window is shown but not drawn yet, so hiding it now means it never
  -- flashes on screen (waiting a frame showed it for one).
  hooksecurefunc("SetItemRef", function(link)
    if IsSecret(link) or type(link) ~= "string" or IsModifierKeyDown() then return end
    if not PINNED[link:match("^(%a+):") or ""] then return end
    local LW = ns.LinkWindow
    if not LW then return end
    -- the same link clicked again: closes our window (Blizzard's toggle never
    -- sees its own window open, since we hide it)
    if LW.frame and LW.frame:IsShown() and LW.link == link then
      LW:Close()
      if tip:IsShown() then tip:Hide() end
      return
    end
    if not tip:IsShown() then return end
    -- a Shards window for the link (Blizzard's stays only if the game has no data)
    if LW:Open(link) then
      tip:Hide()
      if self.hoverAnchor then ns.Hint:HideLink(self.hoverAnchor, "shards") end
    end
  end)
  local closer = CreateFrame("Frame")
  pcall(closer.RegisterEvent, closer, "GLOBAL_MOUSE_DOWN")
  closer:SetScript("OnEvent", function()
    if self.pinned then
      ns.Hint:HideLink(anchor, self.pinned)
      self.pinned = nil
    end
  end)
end

--------------------------------------------------------------------------
-- History across reloads: the last 40 readable lines of each tab are saved
-- at logout / reload and put back (dimmed) when you come back.
--------------------------------------------------------------------------

local KEEP = 40

function M:SaveHistory()
  if not self.db.keepHistory then self.db.log = {} return end
  local log = {}
  for frame in pairs(self.frames) do
    local id = frame:GetID()
    if frame ~= _G.ChatFrame2 and id and frame.GetNumMessages and not frame.isTemporary then
      local lines = {}
      local n = frame:GetNumMessages()
      for i = math.max(1, n - KEEP + 1), n do
        local text, r, g, b = frame:GetMessageInfo(i)
        if text and not IsSecret(text, r, g, b) and not text:find("|K", 1, true) then
          table.insert(lines, { text, r or 1, g or 1, b or 1 })
        end
      end
      if #lines > 0 then log[id] = lines end
    end
  end
  self.db.log = log
end

function M:RestoreHistory()
  if not self.db.keepHistory then return end
  self.restoring = true
  for id, lines in pairs(self.db.log or {}) do
    local frame = _G["ChatFrame" .. id]
    if frame and self.frames[frame] then
      for _, l in ipairs(lines) do
        frame:AddMessage(l[1], l[2] * 0.75, l[3] * 0.75, l[4] * 0.75) -- earlier: a little dimmer
      end
    end
  end
  self.restoring = false
end

--------------------------------------------------------------------------
-- Colours
--------------------------------------------------------------------------

-- Group chat in one colour for the lines Blizzard draws too: raid and
-- instance take the party colour, and "Blue group chat" makes that a clear
-- blue (the game's party colour is a pale lavender). Through ns.CVars, so
-- your own colours come back when the chat module is off.
local GROUP_BLUE = { 0.4, 0.65, 1 } -- #66A6FF

function M:ApplyGroupColors()
  if not ChatTypeInfo or not ChatTypeInfo.PARTY then return end
  self.applyingColors = true -- each change fires UPDATE_CHAT_COLOR at once
  if self.db.groupBlue ~= false then
    ns.CVars:SetChatColor(self.name, "PARTY", GROUP_BLUE[1], GROUP_BLUE[2], GROUP_BLUE[3])
  else
    ns.CVars:RestoreChatColor("PARTY")
  end
  local party = ChatTypeInfo.PARTY
  for chatType in pairs(GROUP_COLOR) do
    ns.CVars:SetChatColor(self.name, chatType, party.r, party.g, party.b)
  end
  self.applyingColors = false
  self:UpdateTabs() -- the Group tab's label takes the colour too
end

--------------------------------------------------------------------------
-- Position and size: the main window follows a Shards Edit Mode mover; if
-- Blizzard (its own Edit Mode, docking) moves it, it goes straight back.
--------------------------------------------------------------------------

function M:PlaceText(f)
  f:SetPoint("TOPLEFT", self.holder, "TOPLEFT")
  f:SetPoint("BOTTOMRIGHT", self.holder, "BOTTOMRIGHT")
end

function M:PlaceMain()
  local f, holder = _G.ChatFrame1, self.holder
  if not f or not holder or self.placing then return end
  self.placing = true
  f:ClearAllPoints()
  self:PlaceText(f)
  self.placing = false
end

function M:SetupPosition()
  local f = _G.ChatFrame1
  if not f then return end
  local holder = CreateFrame("Frame", nil, UIParent)
  holder:SetSize(self:Size())
  self.holder = holder
  local point = POINTS[ns.Input:Layout()] or POINTS.desktop
  ns.Movers:Register(holder, "chat", "Chat", point)
  if FCF_SetLocked then pcall(FCF_SetLocked, f, true) end
  hooksecurefunc(f, "SetPoint", function() if not self.placing then self:PlaceMain() end end)
  -- size: Blizzard's Edit Mode can change it too; Shards takes it over
  hooksecurefunc(f, "SetSize", function(_, w, h) self:FromBlizzard(w, h) end)
  hooksecurefunc(f, "SetWidth", function(_, w) self:FromBlizzard(w, nil) end)
  hooksecurefunc(f, "SetHeight", function(_, h) self:FromBlizzard(nil, h) end)
  -- font size picked in Blizzard's tab menu: kept for every window
  if FCF_SetChatWindowFontSize then
    hooksecurefunc("FCF_SetChatWindowFontSize", function(_, frame, size)
      if self.applyingFont or not size or size < 6 then return end
      if math.floor(size + 0.5) ~= self.db.fontSize then
        self.db.fontSize = math.floor(size + 0.5)
        C_Timer.After(0, function() self:ApplyAll() end)
      end
    end)
  end
  self:PlaceMain()
  -- once every module has its frames, then with the screen
  local function refit() C_Timer.After(0, function() ns:SafeCall("Chat:refit", self.Refit, self) end) end
  local screen = CreateFrame("Frame")
  for _, e in ipairs({ "PLAYER_ENTERING_WORLD", "UI_SCALE_CHANGED", "DISPLAY_SIZE_CHANGED" }) do screen:RegisterEvent(e) end
  screen:SetScript("OnEvent", refit)
  ns:RegisterCallback("MOVERS_TOGGLED", self, refit)
  ns:RegisterCallback("SETTING_CHANGED", self, function(_, _, owner, key)
    if owner == "General" and key == "uiScale" then refit() end
  end)
end

function M:ApplySize()
  if not self.holder then return end
  local w, h = self:Size()
  self.applyingSize = true
  self.holder:SetSize(w, h)
  ns.Movers:UpdateSize("chat")
  -- Blizzard keeps the same size in its own saved chat settings
  if SetChatWindowSavedDimensions then pcall(SetChatWindowSavedDimensions, 1, w, h) end
  self.applyingSize = false
  if self.OnResized then self:OnResized() end
  self:PlaceMain()
end

--------------------------------------------------------------------------
-- Enable
--------------------------------------------------------------------------

function M:ApplyOpacity()
  local r, g, b = Theme:Color("chatPanel")
  for _, panel in ipairs(self.panels or {}) do
    local solid = self.padOpen and panel == self.dockPanel -- writing with a controller: over the HUD
    panel:SetBackdropColor(r, g, b, solid and 0.96 or (self.db.opacity or 60) / 100)
  end
end

-- the text size, told to the game too (it saves one per window)
function M:ApplyFonts()
  for frame in pairs(self.frames) do
    self:ApplyFont(frame)
    if FCF_SetChatWindowFontSize then
      self.applyingFont = true
      pcall(FCF_SetChatWindowFontSize, nil, frame, self.db.fontSize)
      self.applyingFont = false
    end
  end
end

-- UPDATE_CHAT_WINDOWS: the game puts its own saved text size back, a while after login too
-- (another screen size's, then). Only when it differs: ours is saved with it.
function M:KeepFonts()
  for frame in pairs(self.frames) do
    local _, size = frame:GetFont()
    if size and self.db.fontSize and math.abs(size - self.db.fontSize) > 0.5 then return self:ApplyFonts() end
  end
end

-- the text size of the lines and of the input boxes
function M:ApplyText()
  self:ApplyFonts()
  for frame in pairs(self.frames) do
    if self.StyleEditBoxLook then self:StyleEditBoxLook(frame) end
  end
end

function M:ApplyAll()
  self:ApplyOpacity()
  self:ApplyText()
  if self.ApplyLines then self:ApplyLines() end
  self:ApplyGroupColors()
  self:ApplySize()
end

function M:OnEnable()
  -- every window, plus whisper windows opened later
  for i = 1, NUM_CHAT_WINDOWS or 10 do
    local frame = _G["ChatFrame" .. i]
    if frame then ns:SafeCall("Chat:style", self.StyleFrame, self, frame) end
  end
  if FCF_OpenTemporaryWindow then
    hooksecurefunc("FCF_OpenTemporaryWindow", function()
      for _, name in ipairs(CHAT_FRAMES or {}) do
        local frame = _G[name]
        if frame and frame.isTemporary then ns:SafeCall("Chat:style", self.StyleFrame, self, frame) end
      end
    end)
  end

  local windows = CreateFrame("Frame")
  windows:RegisterEvent("UPDATE_CHAT_WINDOWS")
  windows:SetScript("OnEvent", function()
    self:Once("KeepFonts")
  end)

  -- tabs: selection and alerts
  if FCFTab_UpdateColors then hooksecurefunc("FCFTab_UpdateColors", function(tab) self:UpdateTab(tab) end) end
  ns:SafeCall("Chat:tabRow", self.SetupTabs, self)
  if FCF_ResetTabWidths then hooksecurefunc("FCF_ResetTabWidths", function() self:Once("CompactTabs") end) end
  C_Timer.After(1, function() self:CompactTabs() end)
  if FCF_Tab_OnClick then hooksecurefunc("FCF_Tab_OnClick", function() self:Once("UpdateTabs") end) end
  if FCF_StartAlertFlash then hooksecurefunc("FCF_StartAlertFlash", function(f) self:SetTabAlert(f, true) end) end
  if FCF_StopAlertFlash then hooksecurefunc("FCF_StopAlertFlash", function(f) self:SetTabAlert(f, false) end) end

  -- Blizzard's extra chat buttons: the copy button (right-click: channels), the input's channel
  -- menu and the emote picker (emotes, voice, macros, language) replace them
  hideForever(_G.ChatFrameMenuButton)
  hideForever(_G.QuickJoinToastButton)
  hideForever(_G.ChatFrameToggleVoiceDeafenButton)
  hideForever(_G.ChatFrameToggleVoiceMuteButton)
  hideForever(_G.ChatFrameChannelButton) -- right-click the copy button for channels

  ns.CVars:Restore("chatStyle") -- as you had it; ChatPad.lua sets its own
  ns:SafeCall("Chat:position", self.SetupPosition, self)
  -- the board's tabs, once (after login, when Blizzard has its windows ready)
  C_Timer.After(2, function()
    if not self.db.defaultTabs and ns:SafeCall("Chat:tabs", self.AddDefaultTabs, self) then
      self.db.defaultTabs = true
    end
    ns:SafeCall("Chat:tabs", self.CombatLogLast, self)
  end)
  ns:SafeCall("Chat:colors", self.ApplyGroupColors, self)
  -- the party colour changed (or the game loaded saved colours after us):
  -- group chat follows party again
  local colors = CreateFrame("Frame")
  pcall(colors.RegisterEvent, colors, "UPDATE_CHAT_COLOR")
  colors:SetScript("OnEvent", function(_, _, chatType)
    if self.applyingColors then return end
    if chatType == "PARTY" or GROUP_COLOR[chatType] then self:Once("ApplyGroupColors") end
  end)
  if self.SetupLines then ns:SafeCall("Chat:lines", self.SetupLines, self) end
  if self.SetupInput then ns:SafeCall("Chat:input", self.SetupInput, self) end
  if self.SetupCopy then ns:SafeCall("Chat:copy", self.SetupCopy, self) end
  if self.SetupPlayers then ns:SafeCall("Chat:players", self.SetupPlayers, self) end

  -- the Combat Log is its own Blizzard addon: style its bar when it's there
  ns:SafeCall("Chat:combatlog", self.StyleCombatLogBar, self)
  local loader = CreateFrame("Frame")
  loader:RegisterEvent("ADDON_LOADED")
  loader:SetScript("OnEvent", function(_, _, name)
    if name == "Blizzard_CombatLog" then ns:SafeCall("Chat:combatlog", self.StyleCombatLogBar, self) end
  end)

  ns:SafeCall("Chat:pinned", self.SetupPinnedLinks, self)
  -- chat from before the reload
  ns:SafeCall("Chat:history", self.RestoreHistory, self)
  local saver = CreateFrame("Frame")
  saver:RegisterEvent("PLAYER_LOGOUT")
  saver:SetScript("OnEvent", function() pcall(self.SaveHistory, self) end)

  self:StartTick()
  self:UpdateTabs()
end

--------------------------------------------------------------------------
-- Settings: applied live
--------------------------------------------------------------------------

-- what a setting changes; false: read when it's needed
local APPLY = {
  size = "ApplySize", width = "ApplySize", height = "ApplySize", opacity = "ApplyOpacity", fontSize = "ApplyText",
  groupBlue = "ApplyGroupColors", timestamps = "ApplyLines", classColors = "ApplyLines",
  mentions = "ApplyLines", keywords = "ApplyLines", playerTips = "ApplyPlayers",
  arrowHistory = "ApplyArrowKeys", emoteButton = "ApplyEmoteButton", tabChannel = "ApplyTabChannelAll",
  shortChannels = false, itemLevels = false, webLinks = false, foldRepeats = false,
  sound = false, keepHistory = false, groupRoster = false, groupRosterSound = false,
  whisperSound = false, padKeyboard = false,
}

function M:OnSettingChanged(key)
  if key == "fadeIdle" or key == "fadeSource" or key == "fadedOpacity" then
    ns.Fade:PaintEyes()
    self.lastAwake, self.lastNews = 0, 0 -- seen at once, without the wait
    return
  end
  local apply = APPLY[key]
  if apply == false then return end
  self.lastAwake = GetTime() -- the change is seen, not faded
  self[apply or "ApplyAll"](self)
end
