local ns = Shards -- the core's namespace (this file is part of a load-on-demand pack)

-- Quest tracker (board "Quest tracker · design"): our own list, built from
-- the quest log, quiet on the world.
--   focus     one quest shows everything: objectives, a progress bar,
--             distance and an arrow when the game knows where it is
--   compact   every other quest is one line: level, title, progress, tag
--   ready     quests to turn in rise to the top, with who to talk to
--   hover     a dark panel (or always, setting "background"); row actions
--             (direction, map, pin); right-click menu
--   update    an objective that moves flashes sand for 3 s, "+1 ..." under it
--   combat    the focused quest only, faded; dungeon: its quests only
--   all       every quest in the log: tracked ones first and in full,
--             the rest compact
--   size      a fixed panel on the side; the list scrolls inside it (wheel,
--             thin bar); pinned quests stay at the top
--   click     opens the map on the quest's details; the direction button
--             makes it the game's focused quest (map and minimap point to it)
-- Blizzard's tracker (and Questie's, if you like) hides while this one is on.

local Theme, Kit = ns.Theme, ns.Kit
local Plain, IsSecret = ns.Compat.Plain, ns.Compat.IsSecret

-- text size: points added to every line of the list
local TEXT_SIZES = { small = 0, normal = 1, large = 2.5 }

local FADE_SOURCE, FADE_OPACITY = ns.Fade.Rows({ desc = "How faint the list gets when it fades.",
  enable = function(m) return m.db.fadeIdle ~= false end })

-- Handheld: a 16:9 screen has room for a wider list; on a 16:10 one (Steam Deck) the
-- target frame ends at 1020 of 1280
local HANDHELD_W = 220
do
  local pw, ph = GetPhysicalScreenSize()
  if pw and ph and ph > 0 and pw / ph > 1.7 then HANDHELD_W = 250 end
end

local M = ns:NewModule("QuestTracker", {
  settings = {
    { section = "List", pad = "follow" },
    { key = "display", pad = "own", type = "choice", default = "open", label = "How it shows",
      desc = "Open: the whole list, in a fight too. Focus in combat: in a fight only the quests you focused or pinned (with none, all of it). Folds in combat: only the title line in a fight. Folded: always only the title line.",
      options = { { "open", "Open" }, { "focus", "Focus in combat" }, { "combat", "Folds in combat" }, { "folded", "Folded" } } },
    { key = "shown", type = "choice", label = "Quests shown", default = 0,
      desc = "How many quests the list shows before a \"Show more\" line. All: the list scrolls.",
      options = { { 3, "3" }, { 5, "5" }, { 8, "8" }, { 0, "All" } } },
    { key = "allQuests", type = "toggle", label = "Every quest in the log", default = true,
      desc = "Untracked quests too, after the tracked ones. Off: tracked quests only." },
    { key = "sort", pad = "shared", type = "choice", label = "Sort", default = "zone",
      desc = "Order of the list after pinned, ready and focused quests. Zone: a title over each zone, this zone first.",
      options = { { "distance", "Distance" }, { "zone", "Zone" }, { "level", "Level" } } },
    { key = "compact", pad = "shared", type = "toggle", label = "Compact", default = true,
      desc = "One line for every quest but the focused and pinned ones. Off: tracked quests show their objectives too." },
    { key = "readyFirst", type = "toggle", label = "Ready first", default = true,
      desc = "Quests to turn in go to the top, with who to talk to." },
    { key = "dungeonOnly", type = "toggle", label = "Dungeon quests only", default = true,
      desc = "In a dungeon or raid only its quests show; a line under the list shows the others." },
    { key = "unpin", type = "button", label = "Pinned quests", button = "Unpin all", advanced = true,
      desc = "Quests you pinned stay at the top, in full. This unpins every one.",
      func = function(m) wipe(m.db.pinned); m:Refresh() end },

    { section = "Size", layout = "questtracker" },
    { key = "width", type = "range", label = "Width", unit = "px", min = 220, max = 420, step = 10, preset = true,
      desc = "The list's width; its right edge stays put." },
    { key = "height", type = "range", label = "Height", unit = "%", min = 0.2, max = 0.8, step = 0.05, scale = 100,
      fmt = "%.0f", preset = true,
      desc = "The panel's height, as a share of the screen. The list scrolls inside it, and ends above the meter under it.",
      set = function(m, v) m.db.height = math.floor(v * 100 + 0.5) / 100 end },
    { key = "background", type = "choice", label = "Background", default = "hover",
      desc = "The dark panel behind the list: only while you point at it, or always.",
      options = { { "hover", "On hover" }, { "always", "Always" } } },
    ns.Fade.IdleRow({ what = "The list", back = "when an objective moves or you point at it" }),
    FADE_SOURCE, FADE_OPACITY,
    { key = "textSize", type = "choice", label = "Text size", default = "normal",
      options = { { "small", "Small" }, { "normal", "Normal" }, { "large", "Large" } } },

    { section = "Blizzard", pad = "follow" },
    { key = "hideBlizzard", type = "toggle", label = "Hide Blizzard's tracker", default = true, reload = true,
      desc = "Blizzard's objective tracker stays hidden while this one is on." },
    { key = "hideQuestie", pad = "shared", type = "toggle", label = "Hide Questie's tracker", default = false, reload = true,
      desc = "Questie's own quest list stays hidden while this one is on. Its map icons and tooltips stay.",
      show = function() return ns.Compat.IsAddOnLoaded("Questie") end },
    { key = "autoQuestWatch", type = "toggle", label = "Watch new quests", cvar = "autoQuestWatch",
      desc = "Quests you accept are tracked straight away." },
  },
  defaults = {
    pinned = {},            -- [questID] = true: kept at the top, in full
  },
  presets = {
    desktop = { width = 270, height = 0.55 },
    handheld = { width = HANDHELD_W, height = 0.7, textSize = "small" },
  },
})

local POINTS = {
  desktop = { "TOPRIGHT", "TOPRIGHT", -16, -262 },
  handheld = { "TOPRIGHT", "TOPRIGHT", -10, -190 },
}
local UNDER_MAP = { desktop = 30, handheld = 10 } -- from the minimap down to the list

local ROW_PAD, LINE_H, TITLE_H = 6, 16, 18
local FLASH = 3

local L = {
  quests = QUESTS_LABEL or "Quests",
  turnIn = "Turn in: ",
  ready = "Ready to turn in",
  outside = "Show %d outside this dungeon",
  dungeon = "Only this dungeon's quests",
  more = "Show %d more",
  less = "Show less",
  failed = "Failed: abandon it and take it again",
  timed = "Timed",
}

--------------------------------------------------------------------------
-- Data
--------------------------------------------------------------------------

-- the log is read by QuestData.lua (shared with the map's quest panel)
local QD = ns.QuestData
local difficulty, turnInName = QD.Difficulty, QD.TurnInName

function M:Collect()
  local db = self.db
  return QD:Collect(function(id, timers)
    return db.allQuests or QD.IsWatched(id) or timers[id] ~= nil
  end)
end

-- order: ready, focused, then by the chosen sort
function M:Order(list)
  local db = self.db
  local here = GetRealZoneText and GetRealZoneText()
  local focus = db.focus
  -- no focus yet (or it left the list): the nearest unfinished one
  local valid
  for _, q in ipairs(list) do if q.id == focus and not q.complete then valid = true end end
  if not valid then
    focus = nil
    local best
    for _, q in ipairs(list) do
      if not q.complete and not q.failed then
        local d = q.dist or (q.zone == here and 1e6 or 1e9)
        if not best or d < best then best, focus = d, q.id end
      end
    end
  end
  self.focusId = focus
  self.focusChosen = valid and true or false -- you picked it (not the nearest-quest guess)
  local function rank(q)
    if db.pinned[q.id] then return -1 end
    if db.readyFirst and q.complete then return 0 end
    if q.id == focus then return 1 end
    return q.tracked and 2 or 3
  end
  local function zoneKey(q)
    if q.zone == here then return "" end -- this zone first
    return q.zone or "~"
  end
  table.sort(list, function(a, b)
    -- timed quests above everything, the soonest to run out first
    if a.deadline or b.deadline then
      if not b.deadline then return true elseif not a.deadline then return false end
      if a.deadline ~= b.deadline then return a.deadline < b.deadline end
    end
    -- by zone: pinned on top, then zone groups (this zone first), each
    -- ordered as usual inside
    if db.sort == "zone" then
      local pa, pb = db.pinned[a.id] and 0 or 1, db.pinned[b.id] and 0 or 1
      if pa ~= pb then return pa < pb end
      if pa == 1 and a.zone ~= b.zone then return zoneKey(a) < zoneKey(b) end
    end
    local ra, rb = rank(a), rank(b)
    if ra ~= rb then return ra < rb end
    if db.sort == "level" then
      if (a.level or 0) ~= (b.level or 0) then return (a.level or 0) < (b.level or 0) end
    elseif db.sort == "zone" then
      if a.zone ~= b.zone then
        if a.zone == here then return true elseif b.zone == here then return false end
        return (a.zone or "") < (b.zone or "")
      end
    else
      local da = a.dist or (a.zone == here and 1e6 or 1e9)
      local dbb = b.dist or (b.zone == here and 1e6 or 1e9)
      if da ~= dbb then return da < dbb end
    end
    return (a.title or "") < (b.title or "")
  end)
  return list
end

--------------------------------------------------------------------------
-- Rows
--------------------------------------------------------------------------

-- a font only when it is another one: setting it lays the text out again
local function setFont(fs, weight, size)
  local file = Theme:Font(weight)
  if fs.fontFile == file and fs.fontSize == size then return end
  fs.fontFile, fs.fontSize = file, size
  fs:SetFont(file, size, "")
end

-- a row's note line, at x, y
local function placeNote(r, x, y)
  local note = r.note
  if note.atX ~= x or note.atY ~= y then
    note.atX, note.atY = x, y
    note:ClearAllPoints()
    note:SetPoint("TOPLEFT", x, -y)
    note:SetPoint("RIGHT", -8, 0)
  end
  note:Show()
end

local function line(row, i)
  local l = row.lines[i]
  if l then return l end
  l = {}
  l.dot = row:CreateTexture(nil, "ARTWORK")
  l.dot:SetSize(5, 5)
  l.text = Theme:CreateFontString(row, 11.5, "OVERLAY", nil, "medium")
  l.text:SetJustifyH("LEFT")
  l.text:SetWordWrap(false)
  l.count = Theme:CreateFontString(row, 11.5, "OVERLAY", nil, "medium")
  l.count:SetJustifyH("RIGHT")
  row.lines[i] = l
  return l
end

function M:Row(i)
  local rows = self.rows
  if rows[i] then return rows[i] end
  local f = self.frame
  local r = CreateFrame("Button", nil, f.content)
  r:RegisterForClicks("LeftButtonUp", "RightButtonUp")
  r.lines = {}
  r.hl = r:CreateTexture(nil, "BACKGROUND")
  r.hl:SetPoint("TOPLEFT", -2, 0)
  r.hl:SetPoint("BOTTOMRIGHT", 2, 0)
  -- hover darkens the row (General "Hover darkness"), like the loot lists
  Theme:Paint(r.hl, function(t) t:SetColorTexture(Theme:Color("rowShade")) end)
  r.hl:Hide()
  r.level = Theme:CreateFontString(r, 11, "OVERLAY", nil, "semibold")
  r.level:SetWidth(20)
  r.level:SetJustifyH("RIGHT")
  r.level:SetPoint("TOPLEFT", 4, -ROW_PAD + 1)
  r.title = Theme:CreateFontString(r, 12.5, "OVERLAY", nil, "semibold")
  r.title:SetJustifyH("LEFT")
  r.title:SetWordWrap(false)
  r.title:SetPoint("LEFT", r.level, "RIGHT", 7, 0)
  r.right = Theme:CreateFontString(r, 11, "OVERLAY", nil, "medium")
  r.right:SetJustifyH("RIGHT")
  r.right:SetPoint("TOPRIGHT", -8, -ROW_PAD + 1)
  r.title:SetPoint("RIGHT", r.right, "LEFT", -6, 0)
  r.arrow = r:CreateTexture(nil, "OVERLAY")
  r.arrow:SetSize(11, 11)
  r.arrow:SetTexture(Kit.ICONS .. "arrow")
  r.arrow:SetPoint("RIGHT", r.right, "LEFT", -3, 0)
  r.arrow:Hide()
  r.bar = r:CreateTexture(nil, "ARTWORK")
  r.bar:SetHeight(3)
  r.barFill = r:CreateTexture(nil, "OVERLAY")
  r.barFill:SetHeight(3)
  r.note = Theme:CreateFontString(r, 11.5, "OVERLAY", nil, "semibold")
  r.note:SetJustifyH("LEFT")
  r.note:SetWordWrap(false)
  -- row actions, shown while pointing at the row
  r.actions = CreateFrame("Frame", nil, r)
  r.actions:SetSize(60, 18)
  r.actions:SetPoint("TOPRIGHT", -4, -ROW_PAD + 3)
  r.actions:Hide()
  local function act(icon, title, fn)
    local b = Kit:IconButton(r.actions, icon, title, nil, function() ns:SafeCall("QuestTracker:act", fn, M, r.quest) end, 18)
    return b
  end
  r.pin = act("pin", "Pin to the top", M.TogglePin)
  r.pin:SetPoint("RIGHT")
  r.map = act("mi-map", "Show on map", M.ShowOnMap)
  r.map:SetPoint("RIGHT", r.pin, "LEFT", -2, 0)
  r.dir = act("arrow", "Direction", M.ToggleDirection)
  r.dir:SetPoint("RIGHT", r.map, "LEFT", -2, 0)
  -- (what the pointer is on: M:Look)
  local function look() M.lookIn = 0 end
  r:SetScript("OnEnter", look)
  r:SetScript("OnLeave", look)
  r:SetScript("OnClick", function(self, button) ns:SafeCall("QuestTracker:click", M.Click, M, self, button) end)
  rows[i] = r
  return r
end

-- the gold elite icon inline (the nameplates' own artwork)
local ELITE_ICON
local function eliteIcon()
  if ELITE_ICON == nil then
    local atlas = "nameplates-icon-elite-gold"
    local ok = C_Texture and C_Texture.GetAtlasInfo and C_Texture.GetAtlasInfo(atlas)
    ELITE_ICON = ok and ("|A:" .. atlas .. ":13:13|a") or ""
  end
  return ELITE_ICON
end

-- a zone title over its quests (sorted by zone)
function M:ZoneHeader(i)
  self.headers = self.headers or {}
  local h = self.headers[i]
  if h then return h end
  h = CreateFrame("Frame", nil, self.frame.content)
  h:SetSize(10, 22)
  h:SetPoint("RIGHT", self.frame.content, "RIGHT")
  h.text = Theme:CreateFontString(h, 11, "OVERLAY", nil, "semibold")
  h.text:SetPoint("BOTTOMLEFT", 12, 4)
  h.text:SetTextColor(Theme:Color("textSecondary"))
  h.count = Theme:CreateFontString(h, 10, "OVERLAY", nil, "medium")
  h.count:SetPoint("LEFT", h.text, "RIGHT", 6, 0)
  h.count:SetTextColor(Theme:Color("textMuted"))
  h.line = h:CreateTexture(nil, "ARTWORK")
  h.line:SetHeight(1)
  h.line:SetPoint("LEFT", h.count, "RIGHT", 8, 0)
  h.line:SetPoint("RIGHT", -8, 0)
  h.line:SetColorTexture(1, 1, 1, 0.08)
  self.headers[i] = h
  return h
end

local function fmtTime(s)
  s = math.max(0, math.floor(s))
  return string.format("%d:%02d", math.floor(s / 60), s % 60)
end

local function fmtDist(d)
  if not d then return nil end
  if d >= 1000 then return string.format("%.1fk", d / 1000) end
  return tostring(math.floor(d / 5 + 0.5) * 5)
end

-- seconds left on a timed quest, or nil
local function timeLeft(q)
  return q.deadline and math.max(0, q.deadline - GetTime()) or nil
end

-- the countdown: sand, red in the last minute
local function timerText(q)
  local left = timeLeft(q)
  if not left then return nil end
  return Theme:Escape(left < 60 and "danger" or "warning") .. fmtTime(left) .. "|r"
end

-- the right side of a row: done, failed, timer, progress, distance
function M:SetRight(r, q, mode)
  r.arrowOn = false
  if q.complete then
    local t = timerText(q)
    r.right:SetText((t and (t .. "  ") or "") .. Kit:InlineIcon("check", 13, "success"))
  elseif q.failed then
    r.right:SetText(Theme:Escape("danger") .. (FAILED or "Failed") .. "|r")
  elseif mode == "compact" then
    local first
    for _, ob in ipairs(q.objectives) do if not ob.done then first = ob break end end
    local prog = first and first.need > 1 and (first.have .. "/" .. first.need) or ""
    if q.tag then prog = prog .. (prog ~= "" and "  " or "") .. "|cff9a9a9a" .. q.tag .. "|r" end
    local t = timerText(q)
    if t then prog = t .. (prog ~= "" and "  " or "") .. prog end
    r.right:SetText(prog)
  elseif q.deadline then
    r.right:SetText(timerText(q))
  else
    local d = fmtDist(q.dist)
    r.right:SetText(d and ("|cffa3a3a3" .. d .. "|r") or ("|cff8a8a8a" .. (q.zone or "") .. "|r"))
    if d and q.bearing then
      r.arrowOn = true
      r.arrow:SetVertexColor(Theme:Color("primary"))
    end
  end
end

-- lay out one quest; returns its height
function M:FillRow(r, q, mode)
  r.quest = q
  local dirOn = self.directionId == q.id
  Kit:SetActive(r.dir, dirOn)
  r.dir.hintTitle = dirOn and "Clear direction" or "Direction"
  r.dir.hintText = dirOn and nil or "Point to this quest here, on the map and the minimap"
  local pinned = self.db.pinned[q.id]
  r.pin.icon:SetTexture(Kit.ICONS .. (pinned and "pin" or "pin-off"))
  r.pin.hintTitle = pinned and "Unpin" or "Pin to the top"
  local width = self.frame.content:GetWidth()
  r:SetWidth(width)
  -- text size (setting): fonts and line heights grow together
  local d = TEXT_SIZES[self.db.textSize or "normal"] or 0
  local lineH, titleH = LINE_H + d, TITLE_H + d
  setFont(r.level, "semibold", 11 + d)
  setFont(r.right, "medium", 11 + d)
  setFont(r.note, "semibold", 11.5 + d)
  local lr, lg, lb = difficulty(q.level)
  if q.complete then lr, lg, lb = Theme:Color("success")
  elseif q.failed then lr, lg, lb = Theme:Color("danger") end
  r.level:SetText(q.level or "")
  r.level:SetTextColor(lr, lg, lb)
  r.title:SetText(q.elite and (q.title .. " " .. eliteIcon()) or q.title)
  if q.complete then
    r.title:SetTextColor(0.81, 0.92, 0.83)
  elseif q.failed then
    r.title:SetTextColor(Theme:Color("textMuted"))
  elseif mode == "compact" then
    if q.tracked then r.title:SetTextColor(0.85, 0.85, 0.85) else r.title:SetTextColor(Theme:Color("textSecondary")) end
  else
    r.title:SetTextColor(Theme:Color("text"))
  end
  setFont(r.title, mode == "compact" and not q.complete and "medium" or "semibold", 12.5 + d)
  r.mode = mode
  local flashing = self.flash[q.id] and self.flash[q.id].untill > GetTime()

  -- right side
  self:SetRight(r, q, mode)

  local y = ROW_PAD + titleH
  local n = 0
  local function hideFrom(k) for i = k, #r.lines do local l = r.lines[i]; l.dot:Hide(); l.text:Hide(); l.count:Hide() end end
  r.bar:Hide(); r.barFill:Hide(); r.note:Hide()

  if q.complete then
    local who = turnInName(q.id)
    r.note:SetText(Theme:Escape("success") .. (who and (L.turnIn .. who) or L.ready) .. "|r")
    placeNote(r, 31, y)
    y = y + lineH
  elseif q.failed then
    r.note:SetText(Theme:Escape("danger") .. L.failed .. "|r")
    placeNote(r, 31, y)
    y = y + lineH
  elseif mode ~= "compact" then
    -- the bar is the whole quest: every objective's count added up (a done one counts in full)
    local barFor, barHave, barNeed = false, 0, 0
    for _, ob in ipairs(q.objectives) do
      local need = math.max(1, ob.need)
      barNeed = barNeed + need
      barHave = barHave + (ob.done and need or math.min(need, ob.have))
    end
    for _, ob in ipairs(q.objectives) do
      n = n + 1
      local l = line(r, n)
      setFont(l.text, "medium", 11.5 + d)
      setFont(l.count, "medium", 11.5 + d)
      if l.y ~= y or l.d ~= d then
        l.y, l.d = y, d
        l.dot:ClearAllPoints()
        l.dot:SetPoint("TOPLEFT", 33, -(y + 6 + d / 2))
        l.text:ClearAllPoints()
        l.text:SetPoint("TOPLEFT", 44, -y)
        l.text:SetPoint("RIGHT", l.count, "LEFT", -6, 0)
        l.count:ClearAllPoints()
        l.count:SetPoint("TOPRIGHT", -8, -y)
      end
      l.dot:SetColorTexture(Theme:Color(ob.done and "success" or "textMuted"))
      local name = ob.need > 1 and ob.name or (ob.text or ob.name)
      l.text:SetText(name)
      l.count:SetText(ob.need > 1 and (ob.have .. "/" .. ob.need) or "")
      local flashThis = flashing and self.flash[q.id].obj == n
      if ob.done then
        l.text:SetTextColor(Theme:Color("textMuted")); l.count:SetTextColor(Theme:Color("textMuted"))
      elseif flashThis then
        l.text:SetTextColor(1, 1, 1); l.count:SetTextColor(Theme:Color("primary"))
      else
        l.text:SetTextColor(0.9, 0.9, 0.9); l.count:SetTextColor(Theme:Color("textSecondary"))
      end
      l.dot:Show(); l.text:Show(); l.count:Show()
      y = y + lineH
      if not ob.done and ob.need > 1 then barFor = true end
    end
    hideFrom(n + 1)
    if barFor then
      local w = width - 44 - 8
      r.bar:ClearAllPoints(); r.bar:SetPoint("TOPLEFT", 44, -(y + 2)); r.bar:SetWidth(w)
      r.bar:SetColorTexture(1, 1, 1, 0.12)
      r.barFill:ClearAllPoints(); r.barFill:SetPoint("TOPLEFT", r.bar, "TOPLEFT")
      r.barFill:SetWidth(math.max(0.01, w * math.min(1, barHave / barNeed)))
      r.barFill:SetColorTexture(Theme:Color("primary"))
      r.bar:Show(); r.barFill:Show()
      y = y + 8
    end
    if flashing then
      r.note:SetText(Theme:Escape("primary") .. self.flash[q.id].text .. "|r")
      placeNote(r, 44, y)
      y = y + lineH
    end
  end
  if mode == "compact" or q.complete or q.failed then hideFrom(1) end
  -- compact rows: just the title line, tight; full rows: room under the last line
  local h = (mode == "compact" and not q.complete) and (titleH + 4) or (y + ROW_PAD - 2)
  r:SetHeight(h)
  return h
end

--------------------------------------------------------------------------
-- Frame
--------------------------------------------------------------------------

function M:Build()
  local preset = ns.Input:Layout()
  local f = CreateFrame("Frame", nil, UIParent)
  f:SetSize(self.db.width or 270, 60)
  f:SetFrameStrata("LOW")
  f:SetClampedToScreen(true)
  self.frame = f
  local point = POINTS[preset] or POINTS.desktop
  local mover = ns.Movers:Register(f, "questtracker", "Quest tracker", point)
  -- Edit Mode holds frames by their centre; the list grows downward, so it
  -- hangs from the top of its box instead (else it grows up into the minimap)
  f:ClearAllPoints()
  f:SetPoint("TOPRIGHT", mover, "TOPRIGHT")
  self.mover = mover
  self:PlaceUnderMinimap()

  -- the panel: only while pointing at it
  f.panel = CreateFrame("Frame", nil, f, "BackdropTemplate")
  f.panel:SetPoint("TOPLEFT", -6, 2)
  f.panel:SetPoint("BOTTOMRIGHT", 6, -2)
  f.panel:SetFrameLevel(math.max(0, f:GetFrameLevel() - 1))
  Kit:Panel(f.panel, "panel")
  f.panel:SetAlpha(0)

  -- header: Quests  4 / 20 ........ [sort] [collapse]
  local h = CreateFrame("Button", nil, f)
  h:SetPoint("TOPLEFT")
  h:SetPoint("TOPRIGHT")
  h:SetHeight(22)
  h.label = Theme:CreateFontString(h, 11, "OVERLAY", nil, "semibold")
  h.label:SetPoint("LEFT", 10, 0)
  h.label:SetTextColor(Theme:Color("textSecondary"))
  h.count = Theme:CreateFontString(h, 11, "OVERLAY", nil, "medium")
  h.count:SetPoint("LEFT", h.label, "RIGHT", 6, 0)
  h.count:SetTextColor(Theme:Color("textMuted"))
  h.summary = Theme:CreateFontString(h, 11, "OVERLAY", nil, "medium")
  h.summary:SetPoint("LEFT", h.count, "RIGHT", 10, 0)
  h.summary:SetPoint("RIGHT", -72, 0) -- room for pin, sort, collapse
  h.summary:SetJustifyH("LEFT")
  h.summary:SetWordWrap(false)
  h.summary:SetTextColor(Theme:Color("textSecondary"))
  h.collapse = Kit:IconButton(h, "chevron", nil, nil, function() M:ToggleCollapsed() end, 20)
  h.collapse:SetPoint("RIGHT", -2, 0)
  h.sort = Kit:IconButton(h, "menu-system", "Sort", nil, function(b) M:SortMenu(b) end, 20)
  h.sort:SetPoint("RIGHT", h.collapse, "LEFT", -2, 0)
  -- the eye: always shown, or fading when idle (shared, Core/Fade.lua)
  h.pin = ns.Fade:Eye(h, { module = M })
  h.pin:SetPoint("RIGHT", h.sort, "LEFT", -2, 0)
  Kit:MouseOnly(h.collapse); Kit:MouseOnly(h.sort) -- (the title still folds the list)
  h:SetScript("OnClick", function() M:ToggleCollapsed() end)
  f.header = h

  -- the list scrolls inside a fixed box (clipped), smooth by pixels
  f.sf = CreateFrame("ScrollFrame", nil, f)
  f.sf:SetPoint("TOPLEFT", 0, -24)
  f.sf:SetPoint("BOTTOMRIGHT", -6, 2)
  f.content = CreateFrame("Frame", nil, f.sf)
  f.content:SetSize(self.db.width or 270, 1)
  f.sf:SetScrollChild(f.content)
  f.sf:SetScript("OnSizeChanged", function(sf, w) f.content:SetWidth(w) end)
  f.more = Theme:CreateFontString(f.content, 11, "OVERLAY", nil, "medium")
  f.more:SetJustifyH("LEFT")
  f.more:SetTextColor(Theme:Color("textSecondary"))
  f.moreBtn = CreateFrame("Button", nil, f.content)
  f.moreBtn:SetAllPoints(f.more)
  f.moreBtn:SetScript("OnClick", function()
    local action = f.moreAction
    if action == "outside" then M.showOutside = true
    elseif action == "dungeon" then M.showOutside = nil
    elseif action == "more" then M.showAll = true
    elseif action == "less" then M.showAll = nil end
    M:Refresh()
  end)
  f.thumb = f:CreateTexture(nil, "OVERLAY")
  f.thumb:SetWidth(3)
  Theme:Paint(f.thumb, function(t) t:SetColorTexture(Theme:Color("selected")) end)
  f.thumb:Hide()
  f:EnableMouseWheel(true)
  f:SetScript("OnMouseWheel", function(_, delta) M:ScrollBy(-delta * 40) end)

  -- quest item of the focused quest: a secure button left of the header
  do
    -- placed on screen coordinates (not anchored to the tracker), so the
    -- tracker can resize in combat without touching a protected frame
    local ok, b = pcall(CreateFrame, "Button", "ShardsQuestItemButton1", UIParent, "SecureActionButtonTemplate")
    if ok and b then
      b:SetSize(26, 26)
      b:RegisterForClicks("AnyUp", "AnyDown")
      b:SetAttribute("type", "item")
      b.icon = b:CreateTexture(nil, "ARTWORK")
      b.icon:SetAllPoints()
      b.icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
      Theme:CreateShadow(b, 1)
      ns.Look:Icon(b, 26)
      b:SetScript("OnEnter", function(self)
        if self.link then GameTooltip:SetOwner(self, "ANCHOR_LEFT"); GameTooltip:SetHyperlink(self.link); GameTooltip:Show() end
      end)
      b:SetScript("OnLeave", GameTooltip_Hide)
      b:Hide()
      f.item = b
    end
  end

  self.rows = {}
  self.flash = {}
  self.prev = {}
  f:SetScript("OnUpdate", function(_, elapsed) M:Tick(elapsed) end)
  self:UpdatePin()
end

-- the pin's icon follows the setting
function M:UpdatePin()
  ns.Fade:PaintEyes()
end

-- an objective moved in the last few seconds (the list shows itself then)
function M:Flashing()
  local now = GetTime()
  for _, fl in pairs(self.flash or {}) do
    if fl.untill and fl.untill > now then return true end
  end
  return false
end

-- not moved yet: right under the minimap, whatever its size and scale
function M:PlaceUnderMinimap()
  local mover = self.mover
  if not mover or ns.Movers:GetSavedPosition("questtracker") then return end
  local mm = ns:GetModule("Minimap")
  local holder = mm and mm.holder
  if not holder or not holder:IsShown() then return end
  mover:ClearAllPoints()
  mover:SetPoint("TOPRIGHT", holder, "BOTTOMRIGHT", 0, -(UNDER_MAP[ns.Input:Layout()] or UNDER_MAP.desktop))
end

-- the panel's height: the setting's share of the screen, but never off its bottom or over
-- the meter when that is right under it (it opens in a fight, folds away after)
function M:PanelHeight()
  local f = self.frame
  local want = math.floor((UIParent:GetHeight() or 800) * (self.db.height or 0.55))
  local top, left, right = f:GetTop(), f:GetLeft(), f:GetRight()
  if not top then return want end
  local floor = 8
  local meter = ns:IsModuleActive("Meter") and ns:GetModule("Meter")
  local holder = meter and meter.holder
  if holder and holder:IsShown() then
    local part = meter.state == "open" and meter.win or holder
    local pt, pl, pr = part:GetTop(), part:GetLeft(), part:GetRight()
    if pt and pl < right and pr > left and pt < top - 120 then floor = pt + 8 end
  end
  return math.max(120, math.min(want, math.floor(top - floor)))
end

function M:ScrollBy(dy)
  local f = self.frame
  local max = math.max(0, (f.content:GetHeight() or 0) - (f.sf:GetHeight() or 0))
  local v = math.max(0, math.min(max, (f.sf:GetVerticalScroll() or 0) + dy))
  f.sf:SetVerticalScroll(v)
  self:UpdateThumb()
end

-- folded now? combatOpen: opened by hand during this fight; foldInside: Group Mode, in a dungeon
function M:Folded()
  local how = self.db.display
  return how == "folded" or self.foldInside or (how == "combat" and InCombatLockdown() and not self.combatOpen) or false
end

function M:UpdateThumb()
  local f = self.frame
  if self:Folded() then f.thumb.want = false; f.thumb:Hide(); return end
  local view, total = f.sf:GetHeight() or 0, f.content:GetHeight() or 0
  if total <= view + 1 or view <= 0 then f.thumb.want = false; f.thumb:Hide(); return end
  local size = math.max(18, view * view / total)
  local pos = (view - size) * ((f.sf:GetVerticalScroll() or 0) / (total - view))
  f.thumb:ClearAllPoints()
  f.thumb:SetPoint("TOPRIGHT", f.sf, "TOPRIGHT", 5, -pos)
  f.thumb:SetHeight(size)
  f.thumb.want = true
end

function M:TogglePin(q)
  if not q then return end
  local p = self.db.pinned
  p[q.id] = (not p[q.id]) or nil
  self:Refresh()
end

function M:SortMenu(owner)
  local db = self.db
  local function opt(key, text)
    return { text = text, checked = function() return db.sort == key end, func = function() db.sort = key; M:Refresh() end }
  end
  Kit:Menu(owner, {
    { text = "Sort by", isTitle = true },
    opt("distance", "Distance"), opt("zone", "Zone"), opt("level", "Level"),
    { divider = true },
    { text = "Ready to turn in first", checked = function() return db.readyFirst end,
      func = function() db.readyFirst = not db.readyFirst; M:Refresh() end, keepOpen = true },
    { text = "Every quest in the log", checked = function() return db.allQuests end,
      func = function() db.allQuests = not db.allQuests; M:Refresh() end, keepOpen = true },
    { text = "Compact all but the focused quest", checked = function() return db.compact end,
      func = function() db.compact = not db.compact; M:Refresh() end, keepOpen = true },
  }, { anchor = "TOPRIGHT", relPoint = "BOTTOMRIGHT", width = 200 })
end

function M:ToggleCollapsed()
  local db = self.db
  if self.foldInside then
    self.foldInside = nil -- until the next dungeon
  elseif db.display == "combat" and InCombatLockdown() then
    self.combatOpen = not self.combatOpen -- for this fight only
  elseif db.display == "folded" then
    db.display = self.unfolded or "open"
  else
    self.unfolded, db.display = db.display, "folded"
  end
  self:Refresh()
end

--------------------------------------------------------------------------
-- Actions
--------------------------------------------------------------------------

function M:Click(r, button)
  local q = r.quest
  if not q then return end
  if button == "RightButton" then
    return Kit:Menu(r, {
      { text = q.title, isTitle = true },
      { text = "Quest details", func = function() M:OpenDetails(q) end },
      { text = "Direction", checked = M.directionId == q.id, func = function() M:ToggleDirection(q) end },
      { text = "Show on map", func = function() M:ShowOnMap(q) end },
      { text = "Pin to the top", checked = M.db.pinned[q.id] and true or false, func = function() M:TogglePin(q) end },
      { text = "Track", checked = q.tracked, func = function() M:ToggleTrack(q) end },
      { text = "Share with party", func = function() M:Share(q) end, disabled = not IsInGroup() },
      { divider = true },
      { text = ABANDON_QUEST or "Abandon", color = { Theme:Color("danger") }, func = function() M:Abandon(q) end },
    }, { width = 180 })
  end
  if IsModifiedClick("CHATLINK") and ChatFrameUtil.GetActiveWindow() then
    local link = GetQuestLink and GetQuestLink(q.id)
    if link then ChatFrameUtil.InsertLink(link) end
    return
  end
  self:OpenDetails(q)
end

-- direction: the quest the arrow, the map and the minimap point to (the
-- game's focused quest). Again on the same quest: cleared.
function M:ToggleDirection(q)
  if not q then return end
  if self.directionId == q.id then
    self.directionId = nil
    self.db.focus = nil
    if C_SuperTrack and C_SuperTrack.SetSuperTrackedQuestID then pcall(C_SuperTrack.SetSuperTrackedQuestID, 0) end
    self:Refresh()
  else
    self.directionId = q.id
    self:Focus(q, false)
  end
end

-- click: the map opens on the quest's zone with the quest selected.
-- Never QuestMapFrame_ShowQuestDetails / _OpenToQuestDetails from here:
-- they are Blizzard Lua that writes WorldMapFrame's own state (focused
-- quest, display state, map id) from addon code. That state stays tainted
-- until /reload, and the next time the game opens the map in combat (M) its
-- pins fail SetPassThroughButtons / SetPropagateMouseClicks, blamed on us.
function M:OpenDetails(q)
  self:ShowOnMap(q)
end

-- the focused quest: here, and the game's own focus (map and minimap show
-- it, the minimap points to it); open: also open the map on it
function M:Focus(q, open)
  if not q then return end
  self.db.focus = q.id
  if not q.tracked and C_QuestLog.AddQuestWatch then C_QuestLog.AddQuestWatch(q.id) end
  pcall(C_SuperTrack.SetSuperTrackedQuestID, q.id)
  self:Refresh()
  if open then self:ShowOnMap(q) end
end

function M:ToggleTrack(q)
  if not q then return end
  if q.tracked then
    C_QuestLog.RemoveQuestWatch(q.id)
    if self.db.focus == q.id then self.db.focus = nil end
  elseif C_QuestLog.AddQuestWatch then
    C_QuestLog.AddQuestWatch(q.id)
  end
  self:Refresh()
end

-- the map through C API only: C_Map.OpenWorldMap hands the open to the
-- game, which runs Blizzard's map code untainted. No ToggleWorldMap /
-- OpenWorldMap / ShowUIPanel / WorldMapFrame:SetMapID fallback: called from
-- addon code they taint the map's state (see OpenDetails). Without the C
-- call the quest is still selected and the map opens on it with M.
function M:ShowOnMap(q)
  if not q or InCombatLockdown() then return end
  C_QuestLog.SetSelectedQuest(q.id)
  local map = (GetQuestUiMapID and GetQuestUiMapID(q.id)) or (C_Map.GetBestMapForUnit and C_Map.GetBestMapForUnit("player"))
  if C_Map.OpenWorldMap and map and map ~= 0 then
    C_Map.OpenWorldMap(map)
  end
  -- the map's quest panel (World Map module) opens the quest's page
  local wm = ns:IsModuleActive("WorldMap") and ns:GetModule("WorldMap")
  if wm and wm.ShowPage then wm:ShowPage(q.id, true) end
end

function M:Share(q)
  if not q then return end
  C_QuestLog.SetSelectedQuest(q.id)
  if QuestLogPushQuest then QuestLogPushQuest() end
end

function M:Abandon(q)
  if not q then return end
  C_QuestLog.SetSelectedQuest(q.id)
  if C_QuestLog.SetAbandonQuest then C_QuestLog.SetAbandonQuest() end
  local title = q.title
  if ns.Popup:PadUI() then
    -- with a pad, Blizzard's popup from our code taints its navigation: our question
    return ns.Popup:Ask({ text = ("Abandon %s?"):format(title or "this quest"), acceptText = ABANDON_QUEST_ABBREV or "Abandon",
      danger = true, accept = function() C_QuestLog.AbandonQuest() end })
  end
  StaticPopup_Show("ABANDON_QUEST", title)
end

--------------------------------------------------------------------------
-- Refresh
--------------------------------------------------------------------------

-- objective counts that went up since last time: flash them
function M:Diff(list)
  for _, q in ipairs(list) do
    local old = self.prev[q.id]
    if old then
      for i, ob in ipairs(q.objectives) do
        local was = old[i]
        if was and ob.have > was then
          self.flash[q.id] = { untill = GetTime() + FLASH, obj = i,
            text = "+" .. (ob.have - was) .. " " .. (ob.name ~= "" and ob.name or "") }
          C_Timer.After(FLASH + 0.05, function() M:Refresh(true) end)
        end
      end
    end
    local now = {}
    for i, ob in ipairs(q.objectives) do now[i] = ob.have end
    self.prev[q.id] = now
  end
end

-- a dungeon's quest-log header and its instance name can differ ("The
-- Stockade" / "Stormwind Stockade"): compare lower case without a leading
-- "The", and let one name end in the other as whole words
local function placeName(s)
  if type(s) ~= "string" or s == "" then return nil end
  return (s:lower():gsub("^the ", ""))
end

local function samePlace(a, b)
  if a == b then return true end
  local la, lb = #a, #b
  if la > lb then a, b, la, lb = b, a, lb, la end
  return b:sub(lb - la) == " " .. a
end

-- every name the game gives for where you are, inside an instance
local function dungeonNames()
  local names = {}
  for _, s in ipairs({ (GetInstanceInfo()), GetRealZoneText and GetRealZoneText(), GetZoneText and GetZoneText() }) do
    local n = placeName(s)
    if n then table.insert(names, n) end
  end
  return names
end

local function inThisDungeon(zone, names)
  local z = placeName(zone)
  if not z then return false end
  for _, n in ipairs(names) do
    if samePlace(z, n) then return true end
  end
  return false
end

-- keep: lay out the quests read last time (only their order or a timer changed)
function M:Refresh(keep)
  local f = self.frame
  if not f then return end
  local db = self.db
  local all = keep and self.list
  if not all then
    all = self:Order(self:Collect())
    self:Diff(all)
    self.list = all
    self.readAt, self.moved = GetTime(), nil
  end

  -- which quests show
  local inCombat = InCombatLockdown()
  local inDungeon, dungeon = false, nil
  if db.dungeonOnly and IsInInstance then
    local inside, kind = IsInInstance()
    if inside and (kind == "party" or kind == "raid") then inDungeon, dungeon = true, dungeonNames() end
  end
  -- "Show N outside this dungeon" lifts the dungeon filter until you leave
  -- combat focus: only the quests you chose (the one you focused, pinned
  -- ones). A focus the tracker guessed (nearest quest) doesn't count: with
  -- nothing chosen, the usual list stays
  local chosenFocus = self.focusChosen and self.focusId or nil
  local focusOnly = false
  if inCombat and db.display == "focus" then
    for _, q in ipairs(all) do
      if q.id == chosenFocus or db.pinned[q.id] then focusOnly = true break end
    end
  end
  local show, outside = {}, 0
  for _, q in ipairs(all) do
    local ok = true
    -- timed quests always show: in a dungeon and in combat too
    if inDungeon and not inThisDungeon(q.zone, dungeon) and not q.deadline then
      outside = outside + 1
      if not self.showOutside then ok = false end
    end
    if focusOnly and q.id ~= chosenFocus and not db.pinned[q.id] and not q.deadline then ok = false end
    if ok then table.insert(show, q) end
  end
  -- quests left out by the dungeon filter (none while only the focus shows)
  local hidden = (inDungeon and not self.showOutside and not focusOnly) and outside or 0
  local limit = (db.shown or 5)
  local extra = 0
  if limit > 0 and not self.showAll and #show > limit and not inCombat then
    extra = #show - limit
    for i = #show, limit + 1, -1 do table.remove(show, i) end
  end

  -- header
  local h, folded = f.header, self:Folded()
  local total = (C_QuestLog.GetNumQuestLogEntries and select(2, C_QuestLog.GetNumQuestLogEntries())) or 0
  local max = (C_QuestLog.GetMaxNumQuestsCanAccept and C_QuestLog.GetMaxNumQuestsCanAccept()) or MAX_QUESTLOG_QUESTS or 20
  h.label:SetText(L.quests)
  h.count:SetText(total > 0 and (total .. " / " .. max) or #all)
  h.collapse.icon:SetRotation(folded and (math.pi / 2) or 0)
  h:Show() -- the title row stays in combat too: the list keeps its shape

  -- minimised: one line with what matters
  if folded then
    local ready, focusText, soonest = 0, nil, nil
    for _, q in ipairs(all) do
      if q.complete then ready = ready + 1 end
      if q.deadline and (not soonest or q.deadline < soonest.deadline) then soonest = q end
      if q.id == self.focusId then
        for _, ob in ipairs(q.objectives) do
          if not ob.done and ob.need > 1 then focusText = ob.have .. "/" .. ob.need .. " " .. ob.name break end
        end
      end
    end
    local bits = {}
    if soonest then table.insert(bits, timerText(soonest)) end
    if ready > 0 then table.insert(bits, Theme:Escape("success") .. ready .. " ready|r") end
    if focusText then table.insert(bits, focusText) end
    h.summary:SetText(table.concat(bits, "  ·  "))
    h.summary:Show()
    for _, r in ipairs(self.rows) do r:Hide() end
    for _, hd in ipairs(self.headers or {}) do hd:Hide() end
    -- collapsed: nothing to scroll
    f.thumb.want = false
    f.thumb:Hide()
    f.more:Hide(); f.moreBtn:Hide()
    f:SetHeight(24)
    self:UpdateItem(nil)
    return
  end
  h.summary:Hide()

  -- every row into the scroll box
  local y = 0
  local used = 0
  local group, headers = nil, 0
  local grouping = db.sort == "zone" -- zone titles in combat too, so a row never sits without its heading
  local function groupOf(q)
    if q.deadline then return L.timed end
    return db.pinned[q.id] and "Pinned" or (q.zone or "")
  end
  for i, q in ipairs(show) do
    -- by zone: a zone title before each group (timed ones under "Timed",
    -- pinned ones under "Pinned")
    if grouping then
      local label = groupOf(q)
      if label ~= group then
        group = label
        headers = headers + 1
        local hd = self:ZoneHeader(headers)
        hd:ClearAllPoints()
        hd:SetPoint("TOPLEFT", f.content, "TOPLEFT", 0, -y)
        hd:SetPoint("RIGHT", f.content, "RIGHT")
        local count = 0
        for _, o in ipairs(show) do
          if groupOf(o) == label then count = count + 1 end
        end
        hd.text:SetText(label)
        hd.count:SetText(count)
        hd:Show()
        y = y + hd:GetHeight()
      end
    end
    -- full: timed, pinned and focused quests, and tracked ones when
    -- "compact" is off; untracked quests are one line
    local full = q.deadline or db.pinned[q.id] or q.id == self.focusId or (q.tracked and not db.compact)
    local mode = (full or q.complete or q.failed) and "full" or "compact"
    local r = self:Row(i)
    r:ClearAllPoints()
    r:SetPoint("TOPLEFT", f.content, "TOPLEFT", 0, -y)
    local rh = self:FillRow(r, q, mode)
    r:Show()
    y = y + rh
    used = i
  end
  for i = used + 1, #self.rows do self.rows[i]:Hide() end
  for i = headers + 1, #(self.headers or {}) do self.headers[i]:Hide() end

  -- one line under the list; a click does what it says (f.moreBtn)
  local moreText, moreAction
  if hidden > 0 then moreText, moreAction = string.format(L.outside, hidden), "outside"
  elseif extra > 0 then moreText, moreAction = string.format(L.more, extra), "more"
  elseif self.showAll and limit > 0 and #show > limit then moreText, moreAction = L.less, "less"
  elseif inDungeon and self.showOutside and outside > 0 and not focusOnly then moreText, moreAction = L.dungeon, "dungeon" end
  f.moreAction = moreAction
  if moreText then
    f.more:ClearAllPoints()
    f.more:SetPoint("TOPLEFT", f.content, "TOPLEFT", 31, -(y + 2))
    f.more:SetText(moreText)
    f.more:Show(); f.moreBtn:Show()
    y = y + 18
  else
    f.more:Hide(); f.moreBtn:Hide()
  end
  f.content:SetHeight(math.max(1, y))
  -- a fixed panel: the same height whatever is in it (the list scrolls)
  f:SetHeight(self:PanelHeight())
  self:ScrollBy(0)
  f:SetShown(#all > 0)
  self:PaintArrows() -- (the rows may show other quests now)
  self.lookIn = 0

  local focus
  for _, q in ipairs(all) do if q.id == self.focusId then focus = q end end
  self:UpdateItem(focus)
end

-- the secure use button: out of combat only
function M:UpdateItem(q)
  local b = self.frame.item
  if not b or InCombatLockdown() then self.itemPending = q; return end
  self.itemPending = nil
  local left, top = self.frame:GetLeft(), self.frame:GetTop()
  if left and top then
    local s = self.frame:GetEffectiveScale() / UIParent:GetEffectiveScale()
    b:ClearAllPoints()
    b:SetPoint("TOPRIGHT", UIParent, "BOTTOMLEFT", left * s - 6, top * s - 1)
  end
  if q and q.item then
    b:SetAttribute("item", q.item)
    b.link = q.item
    b.icon:SetTexture(q.itemIcon)
    b:Show()
  else
    b:SetAttribute("item", nil)
    b.link = nil
    b:Hide()
  end
end

--------------------------------------------------------------------------
-- Pointing at it, fading, timers, arrows. Every frame only what moves.
--------------------------------------------------------------------------

-- under the mouse (QuestTrackerPad.lua: or the pad is in it)
function M:Pointed()
  local f = self.frame
  return f:IsMouseOver(8, -8, -8, 8) or (f.item and f.item:IsShown() and f.item:IsMouseOver()) or false
end

-- distances changed: sort again; true when the order or the focus is another
local before = {}
function M:Reorder()
  local list, focus = self.list, self.focusId
  wipe(before)
  for i, q in ipairs(list) do before[i] = q.id end
  self:Order(list)
  if self.focusId ~= focus then return true end
  for i, q in ipairs(list) do if before[i] ~= q.id then return true end end
  return false
end

-- once a second: you moved, timers ran. The log itself is read again when a
-- quest event says so, and now and then on the move, for marks the game moved
local READ_AGAIN = 10
function M:TickList(hover)
  local list, now = self.list, GetTime()
  if not list then return end
  local need, timed, late
  for _, q in ipairs(list) do
    if q.deadline then
      timed = true
      if q.deadline <= now then late = true end -- failed? the log knows
    end
    if q.deadline or q.dist then need = true end
  end
  if not need then return end
  local folded, moved = self:Folded(), false
  if not hover then
    local same
    same, moved = QD:Locate(list)
    self.moved = self.moved or moved
    if late or not same or (self.moved and now - (self.readAt or 0) >= READ_AGAIN) then return self:Refresh() end
    if moved and self:Reorder() then return self:Refresh(true) end
  end
  if folded then
    if timed then self:Refresh(true) end
    return
  end
  -- pointed at: only the countdowns move, so rows don't jump
  for _, r in ipairs(self.rows) do
    if r:IsShown() and r.quest and (r.quest.deadline or moved) then self:SetRight(r, r.quest, r.mode) end
  end
  self:PaintArrows()
end

-- the arrows turn with you
function M:PaintArrows()
  local facing = Plain(GetPlayerFacing())
  self.facing = facing
  for _, r in ipairs(self.rows) do
    if r:IsShown() then
      local on = facing and r.arrowOn and r ~= self.overRow
      if on then r.arrow:SetRotation(r.quest.bearing - facing) end
      r.arrow:SetShown(on and true or false)
    end
  end
end

-- a row's buttons, in place of its right side while the pointer is on it
local function paintOver(r)
  local over = r == M.overRow
  r.actions:SetShown(over)
  r.right:SetShown(not over)
  if not over then r.hl:Hide() end
end

-- ten times a second: where the pointer is, and what should show because of it
local LOOK = 0.1
function M:Look()
  local f = self.frame
  -- the meter under it opened or folded
  if not self:Folded() and math.abs(f:GetHeight() - self:PanelHeight()) > 1 then
    f:SetHeight(self:PanelHeight())
    self:ScrollBy(0)
  end
  local hover = self:Pointed()
  self.hover = hover
  self.panelWant = (hover or self.db.background == "always") and 1 or 0
  local panel = f.panel:GetAlpha() > 0.2
  f.thumb:SetShown(f.thumb.want and panel or false)
  -- the shared idle rules (Core/Fade.lua): unpinned, faint "Fade after" s after you
  -- last pointed at it or an objective moved
  if hover or self:Flashing() then self.lastAwake = GetTime() end
  local idle = self.db.fadeIdle ~= false and GetTime() - (self.lastAwake or 0) >= ns.Fade:Delay()
  self.alphaWant = idle and math.min(1, ns.Fade:Alpha(self.db)) or 1
  local over
  if hover and f.sf:IsMouseOver() then
    for _, r in ipairs(self.rows) do
      if r:IsShown() and r:IsMouseOver() then over = r break end
    end
  end
  local was = self.overRow
  if over ~= was then
    self.overRow = over
    if was then paintOver(was) end
    if over then paintOver(over) end
    self:PaintArrows()
  end
  if over then over.hl:SetShown(panel) end
end

function M:Tick(elapsed)
  local f = self.frame
  self.lookIn = (self.lookIn or 0) - elapsed
  if self.lookIn <= 0 then
    self.lookIn = LOOK
    self:Look()
  end
  local a, want = f.panel:GetAlpha(), self.panelWant
  if a ~= want then f.panel:SetAlpha(want > a and math.min(1, a + elapsed * 6) or math.max(0, a - elapsed * 4)) end
  a, want = f:GetAlpha(), self.alphaWant
  if math.abs(a - want) > 0.01 then f:SetAlpha(ns.Fade:Toward(a, want, elapsed)) end
  if Plain(GetPlayerFacing()) ~= self.facing then self:PaintArrows() end
  self.acc = (self.acc or 0) + elapsed
  if self.acc > 1 then
    self.acc = 0
    self:TickList(self.hover)
  end
end

--------------------------------------------------------------------------
-- Blizzard's / Questie's trackers
--------------------------------------------------------------------------

-- A tracker goes onto a hidden parent: its own Show() calls (quest updates in
-- combat) then change nothing on screen. Hiding it instead had to wait for
-- combat to end, so it popped up mid-fight beside ours.
local function parkTracker(tracker)
  if not tracker or tracker.shardsHidden then return end
  tracker.shardsHidden = true
  local function park()
    if ns:IsParked(tracker) then return end
    if InCombatLockdown() and tracker:IsProtected() then
      tracker:SetAlpha(0) -- can't be moved now: invisible until combat ends
      ns:RunAfterCombat(park)
      return
    end
    ns:Park(tracker)
    tracker:SetAlpha(1)
  end
  hooksecurefunc(tracker, "Show", park)
  hooksecurefunc(tracker, "SetParent", park)
  park()
end

-- Parked, Blizzard's tracker would still lay itself out for every quest event: its modules
-- hear no more. Not the frame's own events: they put new quests on the list (auto-watch).
local function silence(tracker)
  if not tracker or not tracker.modules or tracker.shardsSilent then return end
  tracker.shardsSilent = true
  for _, module in ipairs(tracker.modules) do module:UnregisterAllEvents() end
  hooksecurefunc(tracker, "AddModule", function(_, module) module:UnregisterAllEvents() end)
end

-- Questie builds its tracker in steps, some time after login: when it isn't
-- there yet, wait for the function that makes it.
local questieHooked
local function parkQuestie()
  if _G.Questie_BaseFrame then return parkTracker(_G.Questie_BaseFrame) end
  if questieHooked or not QuestieLoader then return end
  local base = QuestieLoader:ImportModule("TrackerBaseFrame")
  if type(base.Initialize) ~= "function" then return end
  questieHooked = true
  hooksecurefunc(base, "Initialize", function()
    ns:SafeCall("QuestTracker:questie", parkTracker, _G.Questie_BaseFrame)
  end)
end

function M:HideOthers()
  if self.db.hideBlizzard then
    parkTracker(_G.ObjectiveTrackerFrame or _G.QuestWatchFrame or _G.WatchFrame)
    silence(_G.ObjectiveTrackerFrame)
  end
  if self.db.hideQuestie then parkQuestie() end
end

--------------------------------------------------------------------------
-- Enable, settings
--------------------------------------------------------------------------

-- width from settings (the list re-wraps; the right edge stays put)
function M:ApplyWidth()
  local f = self.frame
  if not f then return end
  f:SetWidth(self.db.width or 270)
  -- the Edit Mode box: same width (its height stays, so its anchor doesn't shift)
  if self.mover then self.mover:SetWidth(self.db.width or 270) end
  self:Refresh()
end

function M:OnSettingChanged(key)
  if key == "width" then
    self:ApplyWidth()
  elseif key == "fadeIdle" or key == "fadeSource" or key == "fadedOpacity" then
    self:UpdatePin()
    self.lastAwake = 0 -- seen at once, without the wait: the fade follows on the next frame
  elseif key ~= "background" then -- the background follows on the next frame
    self:Refresh()
  end
end

function M:OnEnable()
  self:Build()
  local ev = CreateFrame("Frame")
  for _, e in ipairs({ "QUEST_LOG_UPDATE", "QUEST_WATCH_LIST_CHANGED", "QUEST_ACCEPTED", "QUEST_REMOVED",
    "ZONE_CHANGED_NEW_AREA", "ZONE_CHANGED", "PLAYER_ENTERING_WORLD",
    "PLAYER_REGEN_DISABLED", "PLAYER_REGEN_ENABLED", "QUEST_TURNED_IN", "ADDON_LOADED" }) do
    pcall(ev.RegisterEvent, ev, e)
  end
  ev:RegisterUnitEvent("UNIT_QUEST_LOG_CHANGED", "player")
  -- these change what shows, not the quests: laid out from the last read
  local KEEP = { PLAYER_REGEN_DISABLED = true, PLAYER_REGEN_ENABLED = true, ZONE_CHANGED = true }
  local queued, read = false, false
  ev:SetScript("OnEvent", function(_, event)
    if event == "ADDON_LOADED" then ns:SafeCall("QuestTracker:hide", self.HideOthers, self) return end
    if event == "PLAYER_REGEN_ENABLED" and self.itemPending ~= nil then self:UpdateItem(self.itemPending) end
    if event == "PLAYER_REGEN_ENABLED" then self.combatOpen = nil end
    -- the list changes shape in and out of combat: start at the top, not mid-scroll
    if (event == "PLAYER_REGEN_DISABLED" or event == "PLAYER_REGEN_ENABLED") and self.frame then
      self.frame.sf:SetVerticalScroll(0)
    end
    if event == "PLAYER_ENTERING_WORLD" then
      ns:SafeCall("QuestTracker:hide", self.HideOthers, self)
      self.showOutside = nil -- a new place: dungeon quests only again
      ns:SafeCall("QuestTracker:place", self.PlaceUnderMinimap, self)
    end
    read = read or not KEEP[event]
    if queued then return end
    queued = true
    C_Timer.After(0.1, function()
      local keep = not read
      queued, read = false, false
      ns:SafeCall("QuestTracker:refresh", M.Refresh, M, keep)
    end)
  end)
end
