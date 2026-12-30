local ns = Shards -- the core's namespace (this file is part of a load-on-demand pack)

-- The map's quest panel: our own list and quest page in the place of
-- Blizzard's quest log (QuestMapFrame), board artboards A-C.
--   where     inside QuestMapFrame, so Blizzard still decides when the panel
--             shows (L, the side panel toggle, full screen hides it) and how
--             wide the map is. Its own list and details stay alive underneath
--             (the map, its pins and the tracker call them) at alpha 0.
--   list      search, chips (All / Ready / Here / Group), groups: ready to
--             turn in, then each zone (yours first) with a count; a row is
--             level, title, tag, and progress or who to talk to on the right.
--             The quest the arrow points to is raised with a white edge and
--             shows its objectives. Hover lights the quest's area on the map.
--   page      the quest's page drawn by the quest window's view (QuestWindow
--             .lua): objectives, description, rewards with your gear verdict;
--             Abandon / Share / Direction / Track under it
--   clicks    click: the page (and the map moves to the quest's zone);
--             Shift-click: link in chat; right-click: a menu. A quest opened
--             by Blizzard (a pin on the map, the tracker) opens its page here.
-- Nothing here calls Blizzard's quest log functions: only C_QuestLog,
-- C_SuperTrack and C_Map.OpenWorldMap, so the map stays untainted.

local M = ns:GetModule("WorldMap")
local Theme, Kit, Skin = ns.Theme, ns.Kit, ns.Skin
local Plain, IsSecret = ns.Compat.Plain, ns.Compat.IsSecret
local QD = ns.QuestData

local PAD = 10                 -- the list's inset
local ROW_H, HEADER_H, OBJ_H = 26, 28, 18
local SEARCH_H, CHIP_H = 26, 24
local HEAD_H = 8 + SEARCH_H + 8 + CHIP_H + 8
local FOOT_H = 36
local PAGE_TOP, PAGE_FOOT = 46, 46

M.headH = HEAD_H -- the list's top: search and chips
M.C = { PAD = PAD, CHIP_H = CHIP_H, FOOT_H = FOOT_H } -- (WorldMapPad.lua)

local getItemInfo = C_Item.GetItemInfo

local L = {
  search = SEARCH or "Search",
  searchHint = "Search quests",
  all = ALL or "All",
  ready = "Ready",
  here = "Here",
  group = GROUP or "Group",
  readyGroup = "Ready to turn in",
  empty = "No quests",
  noMatch = "Nothing matches",
  back = QUEST_LOG or "Quests",
  failed = FAILED or "Failed",
  failedLong = "Failed: abandon it and take it again",
  turnIn = "Turn in to %s",
  readyLong = "Ready to turn in",
  timeLeft = "Time left: %s",
  objectives = QUEST_OBJECTIVES or "Objectives",
  description = QUEST_DESCRIPTION or "Description",
  rewards = QUEST_REWARDS or "Rewards",
  direction = "Direction",
  track = "Track",
  untrack = "Untrack",
  share = SHARE_QUEST_ABBREV or "Share",
  abandon = ABANDON_QUEST_ABBREV or "Abandon",
  sortBy = "Sort by",
  zone = ZONE or "Zone",
  level = LEVEL or "Level",
  showOnMap = "Show on map",
}

local function isTimeLeft(q) return q.deadline and (q.deadline - GetTime()) or nil end

local function fmtTime(s)
  s = math.max(0, math.floor(s))
  if s >= 3600 then return string.format("%d:%02d:%02d", s / 3600, (s % 3600) / 60, s % 60) end
  return string.format("%d:%02d", s / 60, s % 60)
end

local function fmtDist(d)
  if not d then return nil end
  if d >= 1000 then return string.format("%.1fk yd", d / 1000) end
  return string.format("%d yd", d)
end

local function superTracked()
  return C_SuperTrack and C_SuperTrack.GetSuperTrackedQuestID and Plain(C_SuperTrack.GetSuperTrackedQuestID()) or 0
end

local function here()
  return GetRealZoneText and GetRealZoneText() or nil
end

-- the right-hand note of a row: what's left, who to see, or the clock
local function rowNote(q)
  if q.failed then return L.failed, "danger" end
  local left = isTimeLeft(q)
  if left and left > 0 then return fmtTime(left), left < 60 and "danger" or "warning" end
  if q.complete then
    local who = QD.TurnInName(q.id)
    return Kit:InlineIcon("check", 11, "success") .. " " .. (who or L.ready), who and "warning" or "success"
  end
  for _, o in ipairs(q.objectives) do
    if not o.done and (o.need or 0) > 1 then return o.have .. "/" .. o.need, "textSecondary" end
  end
  local done, n = 0, #q.objectives
  for _, o in ipairs(q.objectives) do if o.done then done = done + 1 end end
  if n > 1 then return done .. "/" .. n, "textSecondary" end
  return nil
end

--------------------------------------------------------------------------
-- The panel
--------------------------------------------------------------------------

-- Blizzard's list and page stay (the map, its pins and the tracker call
-- them), out of sight: every part at alpha 0. Some of its parts ignore their
-- parent's alpha (the side tab beside the search showed through): those are
-- found at any depth and set to 0 themselves, kept there if Blizzard fades
-- them back in. Run again on each show, for parts Blizzard made since.
local function keepOut(f)
  if f.shOut then return end
  f.shOut = true
  f:SetAlpha(0)
  hooksecurefunc(f, "SetAlpha", function(self, a)
    if a ~= 0 and not self.shOutSetting then
      self.shOutSetting = true
      self:SetAlpha(0)
      self.shOutSetting = nil
    end
  end)
end

local function hideBlizzard(qm, panel)
  Skin:Strip(qm)
  local function walk(f, top)
    for _, child in ipairs({ f:GetChildren() }) do
      if child ~= panel then
        if top or (child.IsIgnoringParentAlpha and child:IsIgnoringParentAlpha()) then keepOut(child) end
        walk(child, false)
      end
    end
  end
  walk(qm, true)
end

function M:BuildPanel(wm)
  local qm = _G.QuestMapFrame
  if not qm or self.panel then return end
  self.wm = wm

  local p = CreateFrame("Frame", nil, qm)
  -- from under our title row to the bottom, Blizzard's panel width
  p:SetPoint("TOPRIGHT", wm, "TOPRIGHT", 0, -M.TITLE_H)
  p:SetPoint("BOTTOMLEFT", qm, "BOTTOMLEFT", 0, 0)
  p:SetFrameLevel(qm:GetFrameLevel() + 500)
  p:EnableMouse(true)
  self.panel = p
  -- dark (the page colour, a step under the window) and opaque: nothing of
  -- Blizzard's under it shows through
  local bg = p:CreateTexture(nil, "BACKGROUND", nil, -8)
  bg:SetAllPoints()
  Theme:Paint(bg, function(t) t:SetColorTexture(Theme:Color("void")) end)
  ns.Look:Ground(p)
  hideBlizzard(qm, p)
  local width = (Plain(qm:GetWidth()) or 330) + 3
  if width < 200 then width = 333 end
  self.panelW = width

  -- a line between the map and the panel
  local edge = Kit:Divider(p)
  edge:SetWidth(1)
  edge:ClearAllPoints()
  edge:SetPoint("TOPLEFT", 0, 0)
  edge:SetPoint("BOTTOMLEFT", 0, 0)

  self:BuildList(p)
  self:BuildPage(p)

  p:SetScript("OnShow", function()
    ns:SafeCall("WorldMap:hide", hideBlizzard, qm, p)
    ns:SafeCall("WorldMap:show", M.ShowCurrent, M)
  end)
  p:SetScript("OnHide", function()
    M.pageId = nil
    M:ClearHighlight()
    M:UpdateTicker()
  end)

  for _, e in ipairs({ "QUEST_LOG_UPDATE", "QUEST_WATCH_LIST_CHANGED", "SUPER_TRACKING_CHANGED",
    "ZONE_CHANGED_NEW_AREA", "QUEST_REMOVED", "QUEST_ACCEPTED" }) do
    self:RegisterEvent(e, "QueueRefresh")
  end
  self:RegisterEvent("GET_ITEM_INFO_RECEIVED", function() if M.pageId then M:QueueRefresh() end end)

  -- a quest Blizzard opens (a pin on the map, its tracker): its page here
  if QuestMapFrame_ShowQuestDetails then
    hooksecurefunc("QuestMapFrame_ShowQuestDetails", function(questID)
      M.blizzPage = questID
      ns:SafeCall("WorldMap:open", M.ShowPage, M, questID, true)
    end)
  end
  if QuestMapFrame_CloseQuestDetails then
    hooksecurefunc("QuestMapFrame_CloseQuestDetails", function()
      -- only a page Blizzard opened goes back with Blizzard's
      -- (with a pad LB / RB may have moved ours on to another quest)
      if M.pageId and M.blizzPage and (M.pageId == M.blizzPage or M.walk) then
        M.blizzPage = nil
        ns:SafeCall("WorldMap:close", M.ShowList, M)
      end
    end)
  end
  if p:IsVisible() then self:ShowCurrent() end
end

function M:QueueRefresh()
  if self.refreshQueued or not (self.panel and self.panel:IsVisible()) then return end -- (shown, it reads the log)
  self.refreshQueued = true
  C_Timer.After(0.05, function()
    M.refreshQueued = nil
    if M.panel and M.panel:IsVisible() then ns:SafeCall("WorldMap:refresh", M.ShowCurrent, M) end
  end)
end

function M:ShowCurrent()
  if self.pageId then self:RenderPage() else self:RenderList() end
end

--------------------------------------------------------------------------
-- List: search, chips, rows
--------------------------------------------------------------------------

-- buttons side by side over the panel's width, all as wide
local function share(self, list, gap)
  local w = math.floor((self.panelW - 2 * PAD - gap * (#list - 1)) / #list)
  for _, b in ipairs(list) do b:SetWidth(w) end
end

local function chipPaint(b, on)
  Kit:DressButton(b, on and "primary" or "secondary")
end

function M:SetChip(b, label, n) b:SetLabel(label .. " " .. n, true) end

function M:RowEnter(row)
  row.hl:Show()
  if row.q then self:Highlight(row.q.id) end
end

function M:BuildList(p)
  local headH = self.headH
  local list = CreateFrame("Frame", nil, p)
  list:SetAllPoints()
  self.list = list

  -- search
  local box = CreateFrame("EditBox", nil, list)
  box:SetHeight(SEARCH_H)
  box:SetPoint("TOPLEFT", PAD, -8)
  box:SetPoint("TOPRIGHT", -(PAD + 56), -8)
  box:SetAutoFocus(false)
  box:SetFont(Theme:Font("medium"), Theme:TextSize(12), "")
  box:SetTextInsets(8, 8, 0, 0)
  box:SetMaxLetters(60)
  local bg = box:CreateTexture(nil, "BACKGROUND")
  bg:SetAllPoints()
  Theme:Paint(bg, function(t) t:SetColorTexture(Theme:Color("raised")) end)
  Theme:Paint(box, function(b) b:SetTextColor(Theme:Color("text")) end)
  local hint = Kit:Text(box, "muted", 12)
  hint:SetPoint("LEFT", 8, 0)
  hint:SetText(L.searchHint)
  box:SetScript("OnTextChanged", function(b)
    local t = b:GetText() or ""
    hint:SetShown(t == "")
    M.search = t ~= "" and t:lower() or nil
    M:RenderList(true)
  end)
  box:SetScript("OnEscapePressed", function(b) b:SetText(""); b:ClearFocus() end)
  box:SetScript("OnEnterPressed", function(b) b:ClearFocus() end)
  self.searchBox = box

  local count = Kit:Text(list, "label", 12)
  count:SetPoint("RIGHT", list, "TOPRIGHT", -PAD, -8 - SEARCH_H / 2)
  count:SetJustifyH("RIGHT")
  self.countText = count

  -- chips
  self.filter = self.filter or "all"
  self.chips = {}
  local prev
  for _, key in ipairs({ "all", "ready", "here", "group" }) do
    local b = Kit:Button(list, L[key], "secondary", function()
      M.filter = key
      M:RenderList(true)
    end)
    b:SetHeight(CHIP_H)
    if prev then b:SetPoint("LEFT", prev, "RIGHT", 4, 0)
    else b:SetPoint("TOPLEFT", PAD, -(8 + SEARCH_H + 8)) end
    b.key = key
    self.chips[key] = b
    prev = b
  end

  share(self, { self.chips.all, self.chips.ready, self.chips.here, self.chips.group }, 4)

  local headLine = Kit:Divider(list)
  headLine:SetPoint("TOPLEFT", 0, -headH)
  headLine:SetPoint("TOPRIGHT", 0, -headH)

  -- the scrolling list
  local sf = CreateFrame("ScrollFrame", nil, list)
  sf:SetPoint("TOPLEFT", 0, -headH)
  sf:SetPoint("BOTTOMRIGHT", 0, FOOT_H)
  sf:EnableMouseWheel(true)
  sf:SetScript("OnMouseWheel", function(_, delta) M:ScrollList((M.scrollY or 0) - delta * 48) end)
  local content = CreateFrame("Frame", nil, sf)
  content:SetSize(self.panelW, 1)
  sf:SetScrollChild(content)
  sf.padScroll = function(y) M:ScrollList(y) end
  self.sf, self.content = sf, content
  self.thumb = list:CreateTexture(nil, "OVERLAY")
  self.thumb:SetWidth(3)
  Theme:Paint(self.thumb, function(t) t:SetColorTexture(Theme:Color("selected")) end)
  self.thumb:Hide()

  self.emptyText = Kit:Text(content, "muted", 12)
  self.emptyText:SetPoint("TOP", content, "TOP", 0, -20)

  -- footer: the sort menu
  local line = Kit:Divider(list)
  line:SetPoint("BOTTOMLEFT", 0, FOOT_H)
  line:SetPoint("BOTTOMRIGHT", 0, FOOT_H)
  local sort = Kit:Button(list, "", "ghost", function(b) M:SortMenu(b) end)
  sort:SetHeight(24)
  sort:SetPoint("BOTTOMLEFT", PAD - 4, (FOOT_H - 24) / 2)
  self.sortButton = sort

  self.rows, self.headers = {}, {}
end

function M:ScrollList(y)
  local range = math.max(0, (self.contentH or 0) - (Plain(self.sf:GetHeight()) or 0))
  y = math.max(0, math.min(range, y or 0))
  self.scrollY = y
  self.sf:SetVerticalScroll(y)
  local thumb = self.thumb
  if range <= 0 then thumb:Hide(); return end
  local track = Plain(self.sf:GetHeight()) or 1
  local th = math.max(24, track * track / (self.contentH or 1))
  thumb:SetHeight(th)
  thumb:ClearAllPoints()
  thumb:SetPoint("TOPRIGHT", self.sf, "TOPRIGHT", -2, -((track - th) * y / range))
  thumb:Show()
end

function M:SortMenu(owner)
  local db = self.db
  local function opt(key, text)
    return { text = text, checked = function() return db.sort == key end,
      func = function() db.sort = key; M:RenderList(true) end }
  end
  Kit:Menu(owner, {
    { text = L.sortBy, isTitle = true },
    opt("zone", L.zone), opt("level", L.level),
    { divider = true },
    { text = "Ready to turn in first", checked = function() return db.readyFirst end,
      func = function() db.readyFirst = not db.readyFirst; M:RenderList(true) end, keepOpen = true },
    { text = "Quest levels", checked = function() return db.levels end,
      func = function() db.levels = not db.levels; M:RenderList(true) end, keepOpen = true },
  }, { anchor = "BOTTOMLEFT", relPoint = "TOPLEFT", y = 2, width = 190 })
end

-- a zone title (click folds it)
function M:Header(i)
  local h = self.headers[i]
  if h then return h end
  h = CreateFrame("Button", nil, self.content)
  h:SetHeight(HEADER_H)
  h:RegisterForClicks("LeftButtonUp")
  h.text = Kit:Text(h, "title", 12)
  h.text:SetPoint("LEFT", PAD + 4, -2)
  h.text:SetPoint("RIGHT", -(PAD + 40), -2)
  h.text:SetWordWrap(false)
  Kit:SetTextRole(h.text, "caption")
  h.count = Kit:Text(h, "muted", 11)
  h.count:SetPoint("RIGHT", -(PAD + 6), -2)
  h.fold = h:CreateTexture(nil, "OVERLAY")
  h.fold:SetSize(9, 9)
  h.fold:SetPoint("RIGHT", h.count, "LEFT", -6, 0)
  h.fold:SetTexture(Kit.ICONS .. "chevron")
  -- groups are split by a line over each title but the first
  h.line = Kit:Divider(h)
  h.line:SetPoint("TOPLEFT", PAD - 4, 0)
  h.line:SetPoint("TOPRIGHT", -(PAD - 4), 0)
  Theme:Paint(h.fold, function(t) t:SetVertexColor(Theme:Color("textMuted")) end)
  h:SetScript("OnEnter", function(s) Kit:SetTextRole(s.text, "text") end)
  h:SetScript("OnLeave", function(s) Kit:SetTextRole(s.text, "caption") end)
  h:SetScript("OnClick", function(s)
    if not s.zone then return end
    M.db.collapsed[s.zone] = not M.db.collapsed[s.zone] or nil
    M:RenderList(true)
  end)
  h.padShape, h.padClip = "row", true
  h.padActions = function(s)
    return { PAD1 = { M.db.collapsed[s.zone] and "Unfold" or "Fold", function() s:Click("LeftButton") end },
      PAD4 = { "Sort", function() M:SortMenu(s) end } }
  end
  self.headers[i] = h
  return h
end

-- a quest row
function M:Row(i)
  local r = self.rows[i]
  if r then return r end
  r = CreateFrame("Button", nil, self.content)
  r:SetHeight(ROW_H)
  r:RegisterForClicks("LeftButtonUp", "RightButtonUp")
  r.sel = r:CreateTexture(nil, "BACKGROUND", nil, 1)
  r.sel:SetPoint("TOPLEFT", PAD - 4, 0)
  r.sel:SetPoint("BOTTOMRIGHT", -(PAD - 4), 0)
  Theme:Paint(r.sel, function(t) t:SetColorTexture(Theme:Color("raised")) end)
  r.edge = r:CreateTexture(nil, "ARTWORK")
  r.edge:SetWidth(2)
  r.edge:SetPoint("TOPLEFT", r.sel, "TOPLEFT")
  r.edge:SetPoint("BOTTOMLEFT", r.sel, "BOTTOMLEFT")
  Theme:Paint(r.edge, function(t) t:SetColorTexture(Theme:Color("focus")) end)
  r.hl = r:CreateTexture(nil, "BACKGROUND", nil, 2)
  r.hl:SetAllPoints(r.sel)
  Theme:Paint(r.hl, function(t) t:SetColorTexture(Theme:Color("rowShade")) end)
  r.hl:Hide()
  -- tracked: a small dot at the left
  r.dot = r:CreateTexture(nil, "OVERLAY")
  r.dot:SetTexture([[Interface\AddOns\Shards\Media\Textures\pill]])
  r.dot:SetSize(6, 6)
  r.dot:SetPoint("TOPLEFT", PAD + 1, -(ROW_H - 6) / 2)
  Theme:Paint(r.dot, function(t) t:SetVertexColor(Theme:Color("warning")) end)
  r.level = Theme:CreateFontString(r, 11, "OVERLAY", nil, "semibold")
  r.level:SetJustifyH("RIGHT")
  r.level:SetWidth(20)
  r.level:SetPoint("TOPLEFT", PAD + 8, -6)
  r.title = Kit:Text(r, "label", 12)
  r.title:SetWordWrap(false)
  r.tag = Theme:CreateFontString(r, 10, "OVERLAY", nil, "semibold")
  r.note = Kit:Text(r, "muted", 11)
  r.note:SetJustifyH("RIGHT")
  r.note:SetPoint("TOPRIGHT", -(PAD + 6), -6)
  r.objs = {}
  r:SetScript("OnEnter", function(s)
    M:RowEnter(s)
  end)
  r:SetScript("OnLeave", function(s)
    s.hl:Hide()
    M:ClearHighlight()
  end)
  r:SetScript("OnClick", function(s, button)
    if s.q then ns:SafeCall("WorldMap:click", M.ClickRow, M, s.q, button, s) end
  end)
  r.padShape, r.padClip = "row", true
  self.rows[i] = r
  return r
end

local function objLine(r, i)
  local fs = r.objs[i]
  if fs then return fs end
  fs = Kit:Text(r, "muted", 11)
  fs:SetWordWrap(false)
  r.objs[i] = fs
  return fs
end

-- focused: the quest the arrow points to; open: its objectives show (the
-- focused one, and the one the pad is on)
function M:FillRow(r, q, focused, open)
  r.q = q
  local db = self.db
  r.sel:SetShown(focused)
  r.edge:SetShown(focused)
  r.dot:SetShown(q.tracked and not focused)
  -- level
  local x = PAD + 8
  if db.levels and q.level and q.level > 0 then
    r.level:SetText(q.level)
    r.level:SetTextColor(QD.Difficulty(q.level))
    r.level:Show()
    x = x + 26
  else
    r.level:Hide()
  end
  -- note on the right, then the tag, then the title gets what is left
  local note, noteColor = rowNote(q)
  if open and not q.complete and not q.failed and q.dist then
    note, noteColor = fmtDist(q.dist), "textSecondary"
  end
  r.note:SetText(note or "")
  Kit:SetTextRole(r.note, noteColor or "textMuted")
  local noteW = note and ((Plain(r.note:GetStringWidth()) or 0) + 10) or 0
  local tag = q.tag
  if q.elite and not tag then tag = ELITE or "Elite" end
  r.tag:SetShown(tag ~= nil)
  local tagW = 0
  if tag then
    r.tag:SetText(tag)
    r.tag:SetTextColor(Theme:Color("warning"))
    tagW = (Plain(r.tag:GetStringWidth()) or 0) + 8
  end
  local w = self.panelW - x - PAD - 6 - noteW - tagW
  r.title:ClearAllPoints()
  r.title:SetPoint("TOPLEFT", x, -6)
  r.title:SetWidth(math.max(40, w))
  r.title:SetText(q.title)
  Kit:SetTextRole(r.title, (q.failed and "textSecondary") or (focused and "text") or "text")
  if focused then r.title:SetFont(Theme:Font("semibold"), Theme:TextSize(12), "") else r.title:SetFont(Theme:Font("medium"), Theme:TextSize(12), "") end
  if tag then
    r.tag:ClearAllPoints()
    r.tag:SetPoint("LEFT", r.title, "LEFT", math.min(Plain(r.title:GetStringWidth()) or 0, w) + 6, 0)
  end
  -- an open quest shows its objectives
  local h = ROW_H
  local n = 0
  if open then
    for _, o in ipairs(q.objectives) do
      n = n + 1
      local fs = objLine(r, n)
      fs:ClearAllPoints()
      fs:SetPoint("TOPLEFT", x, -(ROW_H - 2 + (n - 1) * OBJ_H))
      fs:SetWidth(self.panelW - x - PAD - 8)
      fs:SetText(o.text or o.name or "")
      Kit:SetTextRole(fs, o.done and "textMuted" or "textSecondary")
      fs:Show()
    end
    if n > 0 then h = ROW_H + n * OBJ_H + 4 end
  end
  for i = n + 1, #r.objs do r.objs[i]:Hide() end
  r:SetHeight(h)
  r:SetWidth(self.panelW)
  r:Show()
  return h
end

-- what the chips and the search let through
function M:Passes(q, zone)
  local f = self.filter
  if f == "ready" and not q.complete then return false end
  if f == "here" and q.zone ~= zone then return false end
  if f == "group" and not ((q.group or 0) > 1 or q.tag or q.elite) then return false end
  local s = self.search
  if s then
    local hay = { q.title, q.zone }
    for _, o in ipairs(q.objectives) do hay[#hay + 1] = o.text end
    local found = false
    for _, t in ipairs(hay) do
      if type(t) == "string" and not IsSecret(t) and t:lower():find(s, 1, true) then found = true break end
    end
    if not found then return false end
  end
  return true
end

-- keep: the quests read last time, laid out again (another filter or order, the pad moved to a row)
function M:RenderList(keep)
  if not self.list then return end
  self.list:Show()
  self.page:Hide()
  local db = self.db
  local all = keep and self.data or QD:Collect()
  self.data = all
  local zone = here()
  local focus = superTracked()

  -- counts for the chips
  local counts = { all = #all, ready = 0, here = 0, group = 0 }
  for _, q in ipairs(all) do
    if q.complete then counts.ready = counts.ready + 1 end
    if q.zone == zone then counts.here = counts.here + 1 end
    if (q.group or 0) > 1 or q.tag or q.elite then counts.group = counts.group + 1 end
  end
  for key, b in pairs(self.chips) do
    self:SetChip(b, L[key], counts[key])
    b:SetHeight(CHIP_H)
    chipPaint(b, self.filter == key)
  end
  local total = (C_QuestLog.GetNumQuestLogEntries and select(2, C_QuestLog.GetNumQuestLogEntries())) or #all
  local max = (C_QuestLog.GetMaxNumQuestsCanAccept and C_QuestLog.GetMaxNumQuestsCanAccept()) or MAX_QUESTLOG_QUESTS or 25
  self.countText:SetText((Plain(total) or #all) .. Theme:Escape("textMuted") .. " / " .. (Plain(max) or 25) .. "|r")
  self.sortButton:SetLabel(L.sortBy .. ": " .. (db.sort == "level" and L.level or L.zone))

  -- groups: ready, then zones (yours first) or one list by level
  local shown = {}
  for _, q in ipairs(all) do if self:Passes(q, zone) then shown[#shown + 1] = q end end
  local byLevel = function(a, b)
    if (a.level or 0) ~= (b.level or 0) then return (a.level or 0) < (b.level or 0) end
    return (a.title or "") < (b.title or "")
  end
  local groups = {}
  local ready = { title = L.readyGroup, key = "~ready", quests = {} }
  local zones, order = {}, {}
  local flat = { key = "~all", quests = {} }
  for _, q in ipairs(shown) do
    if db.readyFirst and q.complete and self.filter ~= "ready" then
      table.insert(ready.quests, q)
    elseif db.sort == "level" then
      table.insert(flat.quests, q)
    else
      local key = q.zone or "?"
      if not zones[key] then
        zones[key] = { title = (key == zone) and (key .. "  ·  " .. L.here) or key, key = key, quests = {} }
        table.insert(order, key)
      end
      table.insert(zones[key].quests, q)
    end
  end
  table.sort(order, function(a, b)
    if a == zone then return true elseif b == zone then return false end
    return a < b
  end)
  if #ready.quests > 0 then table.insert(groups, ready) end
  if #flat.quests > 0 then table.insert(groups, flat) end
  for _, key in ipairs(order) do table.insert(groups, zones[key]) end

  -- lay it out
  local y, ri, hi = 4, 0, 0
  for gi, g in ipairs(groups) do
    table.sort(g.quests, byLevel)
    if g.title then
      hi = hi + 1
      local h = self:Header(hi)
      h.zone = g.key
      h.text:SetText(g.title)
      h.count:SetText(#g.quests)
      local folded = db.collapsed[g.key] and true or false
      h.fold:SetRotation(folded and math.pi / 2 or 0)
      h:ClearAllPoints()
      h:SetPoint("TOPLEFT", self.content, "TOPLEFT", 0, -(y + (gi > 1 and 6 or 0)))
      h:SetWidth(self.panelW)
      h.line:SetShown(gi > 1)
      h:Show()
      y = y + HEADER_H + (gi > 1 and 6 or 0)
      if folded then g.quests = {} end
    end
    for _, q in ipairs(g.quests) do
      ri = ri + 1
      local r = self:Row(ri)
      r:ClearAllPoints()
      r:SetPoint("TOPLEFT", self.content, "TOPLEFT", 0, -y)
      y = y + self:FillRow(r, q, q.id == focus, q.id == focus or q.id == self.padQuest) + 2
    end
  end
  for i = ri + 1, #self.rows do self.rows[i]:Hide(); self.rows[i].q = nil end
  for i = hi + 1, #self.headers do self.headers[i]:Hide() end
  self.emptyText:SetShown(ri == 0 and hi == 0)
  self.emptyText:SetText((#all == 0) and L.empty or L.noMatch)

  self.contentH = y + 8
  self.content:SetHeight(math.max(1, self.contentH))
  self:ScrollList(self.scrollY or 0)
  self:UpdateTicker(all)
end

-- a timed quest: the list counts down once a second while it's open
function M:UpdateTicker(all)
  local timed = false
  for _, q in ipairs(all or {}) do if q.deadline and not q.failed then timed = true break end end
  if timed and not self.ticker then
    self.ticker = C_Timer.NewTicker(1, function()
      if M.panel and M.panel:IsVisible() and not M.pageId then
        for _, r in ipairs(M.rows) do
          if r:IsShown() and r.q and r.q.deadline then
            local note, color = rowNote(r.q)
            r.note:SetText(note or "")
            Kit:SetTextRole(r.note, color or "textMuted")
          end
        end
      end
    end)
  elseif not timed and self.ticker then
    self.ticker:Cancel()
    self.ticker = nil
  end
end

--------------------------------------------------------------------------
-- Actions
--------------------------------------------------------------------------

-- hover: the quest's area lights up on the map (Blizzard's own highlight;
-- out of combat only, so the map's pins are never touched in combat from here)
function M:Highlight(id)
  local wm = self.wm
  if not wm or InCombatLockdown() or not wm.SetHighlightedQuestID then return end
  self.highlighted = id
  pcall(wm.SetHighlightedQuestID, wm, id)
end

function M:ClearHighlight()
  local wm = self.wm
  if not self.highlighted or not wm or not wm.ClearHighlightedQuestID then return end
  self.highlighted = nil
  if InCombatLockdown() then return end
  pcall(wm.ClearHighlightedQuestID, wm)
end

function M:ClickRow(q, button, owner)
  if button == "RightButton" then return self:QuestMenu(q, owner) end
  if IsModifiedClick and IsModifiedClick("CHATLINK") then
    local link = GetQuestLink and GetQuestLink(q.id)
    if link then ChatFrameUtil.InsertLink(link) end
    return
  end
  self:ShowPage(q.id)
end

function M:QuestMenu(q, owner, opts)
  local focused = superTracked() == q.id
  Kit:Menu(owner, {
    { text = q.title, isTitle = true },
    { text = L.direction, checked = focused, func = function() M:ToggleDirection(q.id) end },
    { text = L.showOnMap, func = function() M:MoveMap(q.id) end },
    { text = L.track, checked = q.tracked, func = function() M:ToggleTrack(q.id) end },
    { text = L.share, func = function() M:Share(q.id) end, disabled = not IsInGroup() },
    { divider = true },
    { text = ABANDON_QUEST or "Abandon", color = { Theme:Color("danger") }, func = function() M:Abandon(q.id, q.title) end },
  }, opts or { width = 190 })
end

-- the map to the quest's zone: through the C API only (the game opens it
-- untainted); never in combat
function M:MoveMap(id)
  if InCombatLockdown() then return end
  local map = QD.MapFor(id)
  local wm = self.wm
  if not map or (wm and wm.GetMapID and wm:GetMapID() == map) then return end
  if C_Map.OpenWorldMap then pcall(C_Map.OpenWorldMap, map) end
end

function M:ToggleDirection(id)
  if not (C_SuperTrack and C_SuperTrack.SetSuperTrackedQuestID) then return end
  pcall(C_SuperTrack.SetSuperTrackedQuestID, superTracked() == id and 0 or id)
  self:QueueRefresh()
end

function M:ToggleTrack(id)
  if QD.IsWatched(id) then
    C_QuestLog.RemoveQuestWatch(id)
  elseif C_QuestLog.AddQuestWatch then
    C_QuestLog.AddQuestWatch(id)
  end
  self:QueueRefresh()
end

function M:Share(id)
  C_QuestLog.SetSelectedQuest(id)
  if QuestLogPushQuest then QuestLogPushQuest() end
end

function M:Abandon(id, title)
  C_QuestLog.SetSelectedQuest(id)
  if C_QuestLog.SetAbandonQuest then C_QuestLog.SetAbandonQuest() end
  local title = title or C_QuestLog.GetTitleForQuestID(id)
  if ns.Popup:PadUI() then
    -- with a pad, Blizzard's popup from our code taints its navigation: our question
    return ns.Popup:Ask({ text = ("Abandon %s?"):format(title or "this quest"), acceptText = ABANDON_QUEST_ABBREV or "Abandon",
      danger = true, accept = function() C_QuestLog.AbandonQuest() end })
  end
  StaticPopup_Show("ABANDON_QUEST", title)
end

--------------------------------------------------------------------------
-- The quest page
--------------------------------------------------------------------------

-- what else the line under the title says (the buttons say the rest)
function M:PageTags() end

M.pageBottom = PAGE_FOOT + 6

function M:BuildPage(p)
  local page = CreateFrame("Frame", nil, p)
  page:SetAllPoints()
  page:Hide()
  self.page = page

  local back = Kit:Button(page, "‹  " .. L.back, "ghost", function() M:ShowList() end)
  self.pageBack = back
  back:SetHeight(24)
  back:SetPoint("TOPLEFT", PAD - 4, -8)
  self.pageZone = Kit:Text(page, "muted", 11)
  self.pageZone:SetPoint("RIGHT", page, "TOPRIGHT", -(PAD + 4), -20)
  self.pageZone:SetJustifyH("RIGHT")
  self.pageZone:SetWidth(self.panelW - 140)
  self.pageZone:SetWordWrap(false)

  local topLine = Kit:Divider(page)
  topLine:SetPoint("TOPLEFT", 0, -(PAGE_TOP - 6))
  topLine:SetPoint("TOPRIGHT", 0, -(PAGE_TOP - 6))
  local line = Kit:Divider(page)
  line:SetPoint("BOTTOMLEFT", 0, PAGE_FOOT)
  line:SetPoint("BOTTOMRIGHT", 0, PAGE_FOOT)
  local y = (PAGE_FOOT - Kit.BUTTON_H) / 2
  self.trackBtn = Kit:Button(page, L.untrack, "primary", function() if M.pageId then M:ToggleTrack(M.pageId) end end)
  self.trackBtn:SetPoint("BOTTOMRIGHT", -PAD, y)
  self.dirBtn = Kit:Button(page, L.direction, "secondary", function() if M.pageId then M:ToggleDirection(M.pageId) end end)
  self.dirBtn:SetPoint("RIGHT", self.trackBtn, "LEFT", -4, 0)
  self.shareBtn = Kit:Button(page, L.share, "secondary", function() if M.pageId then M:Share(M.pageId) end end)
  self.shareBtn:SetPoint("RIGHT", self.dirBtn, "LEFT", -4, 0)
  self.abandonBtn = Kit:Button(page, L.abandon, "danger", function()
    if M.pageId then M:Abandon(M.pageId) end
  end)
  self.abandonBtn:SetPoint("BOTTOMLEFT", PAD, y)
  share(self, { self.abandonBtn, self.shareBtn, self.dirBtn, self.trackBtn }, 4)
  self.pageLine = line

  -- the quest window's view, in a host that keeps its size
  local Q = ns:GetModule("Quests")
  if Q and Q.NewView then
    self.view = Q:NewView(page, { width = self.panelW, fixed = true, padX = 16, top = PAGE_TOP,
      bottom = self.pageBottom })
  end
end

-- noMap: Blizzard opened it (it moves the map itself)
function M:ShowPage(id, noMap)
  if not id or id == 0 then return end
  if not C_QuestLog.GetLogIndexForQuestID or not C_QuestLog.GetLogIndexForQuestID(id) then return end
  local newPage = self.pageId ~= id
  self.pageId = id
  if newPage then self.pageNew = true end
  if not noMap then self:MoveMap(id) end
  if self.panel and self.panel:IsVisible() then self:RenderPage() end
end

function M:ShowList()
  self.pageId = nil
  self.blizzPage = nil
  if self.panel and self.panel:IsVisible() then self:RenderList() end
end

local function rewardSub(link)
  local _, _, q, ilvl, _, itemType, subType, _, equipLoc = getItemInfo(link)
  local parts = {}
  local t = (subType and subType ~= "" and subType) or itemType
  if t then parts[#parts + 1] = t end
  if equipLoc and equipLoc ~= "" and equipLoc ~= "INVTYPE_BAG" and ilvl then parts[#parts + 1] = "ilvl " .. ilvl end
  return table.concat(parts, " · "), q
end

-- one item from the quest log's rewards (kind: "choice" or "reward")
local function logItem(kind, i, id)
  local name, texture, count, quality, usable
  if kind == "choice" then
    name, texture, count, quality, usable = GetQuestLogChoiceInfo(i)
  else
    name, texture, count, quality, usable = GetQuestLogRewardInfo(i, id)
  end
  local e = { kind = "item", name = name, texture = texture, count = Plain(count), quality = Plain(quality), usable = usable }
  if e.quality and e.quality < 0 then e.quality = nil end
  local link = GetQuestLogItemLink and GetQuestLogItemLink(kind, i, id)
  if link and not IsSecret(link) then
    e.link = link
    local sub, q = rewardSub(link)
    e.sub, e.quality = sub, e.quality or q
  end
  e.tip = function(tt) return tt:SetQuestLogItem(kind, i, id) end
  return e
end

function M:BuildLogRewards(v, id)
  if C_QuestLog.ShouldShowQuestRewards and not C_QuestLog.ShouldShowQuestRewards(id) then return end
  local Q = ns:GetModule("Quests")
  local badge = Q and Q.GearBadge
  local choices, items = {}, {}
  local nChoices = GetNumQuestLogChoices and (Plain(GetNumQuestLogChoices(id, true)) or 0) or 0
  for i = 1, nChoices do
    local lootType = GetQuestLogChoiceInfoLootType and Plain(GetQuestLogChoiceInfoLootType(i)) or 0
    if lootType == 0 then choices[#choices + 1] = logItem("choice", i, id) end
  end
  local nRewards = GetNumQuestLogRewards and (Plain(GetNumQuestLogRewards(id)) or 0) or 0
  for i = 1, nRewards do items[#items + 1] = logItem("reward", i, id) end
  local list = C_QuestInfoSystem and C_QuestInfoSystem.GetQuestRewardCurrencies and C_QuestInfoSystem.GetQuestRewardCurrencies(id)
  if type(list) == "table" then
    for _, c in ipairs(list) do
      items[#items + 1] = { kind = "currency", texture = c.texture, name = c.name, quality = Plain(c.quality),
        count = Plain(c.totalRewardAmount), sub = CURRENCY or "Currency" }
    end
  end
  local spells = {}
  local ids = C_QuestInfoSystem and C_QuestInfoSystem.GetQuestRewardSpells and C_QuestInfoSystem.GetQuestRewardSpells(id)
  if type(ids) == "table" then
    for _, sid in ipairs(ids) do
      local info = sid and sid > 0 and C_QuestInfoSystem.GetQuestRewardSpellInfo
        and C_QuestInfoSystem.GetQuestRewardSpellInfo(id, sid)
      if info and info.texture and not info.isBoostSpell and not info.garrFollowerID then
        spells[#spells + 1] = { kind = "spell", texture = info.texture, name = info.name, spellID = sid,
          sub = info.isTradeskill and (TRADE_SKILLS or "Profession") or (SPELLS or "Spell") }
      end
    end
  end
  local money = GetQuestLogRewardMoney and (Plain(GetQuestLogRewardMoney(id)) or 0) or 0
  local xp = GetQuestLogRewardXP and (Plain(GetQuestLogRewardXP(id)) or 0) or 0
  if #choices + #items + #spells == 0 and money <= 0 and xp <= 0 then return end

  v:Text("header", L.rewards, 18)
  if #choices > 0 then
    v:Text("label", #choices == 1 and (REWARD_ITEMS_ONLY or "You will receive:")
      or (REWARD_CHOICES or "You will be able to choose one of these rewards:"), 6, "textSecondary")
    for i, e in ipairs(choices) do
      e.badge = badge and badge(e) or nil
      v:Tile(e, i == 1 and 6 or 2)
    end
  end
  if #spells > 0 then
    v:Text("label", REWARD_SPELL or "You will learn:", 10, "textSecondary")
    for i, e in ipairs(spells) do v:Tile(e, i == 1 and 6 or 2) end
  end
  if #items > 0 or money > 0 or xp > 0 then
    if #choices > 0 or #spells > 0 then v:Text("label", REWARD_ITEMS or "You will also receive:", 10, "textSecondary") end
    local parts = {}
    if money > 0 then parts[#parts + 1] = Kit:Money(money, 12, true) end
    if xp > 0 then parts[#parts + 1] = ((Q and Q.BigNumber) and Q.BigNumber(xp) or tostring(xp)) .. " " .. (XP or "XP") end
    if #parts > 0 then v:Text("label", table.concat(parts, "     "), 6) end
    for i, e in ipairs(items) do
      e.badge = badge and badge(e) or nil
      v:Tile(e, i == 1 and 6 or 2)
    end
  end
end

function M:RenderPage()
  local id, v = self.pageId, self.view
  if not v then return self:ShowList() end
  local index = C_QuestLog.GetLogIndexForQuestID and C_QuestLog.GetLogIndexForQuestID(id)
  if not index then return self:ShowList() end -- turned in or abandoned meanwhile
  self.list:Hide()
  self.page:Show()
  self:ClearHighlight()
  C_QuestLog.SetSelectedQuest(id)

  local q
  for _, x in ipairs(QD:Collect(function(qid) return qid == id end)) do q = x end
  q = q or { id = id, title = C_QuestLog.GetTitleForQuestID(id) or "", objectives = {} }

  self.pageQuest = q
  self.pageZone:SetText(q.zone or "")
  local tracked = QD.IsWatched(id)
  self.trackBtn:SetLabel(tracked and L.untrack or L.track, true)
  Kit:DressButton(self.trackBtn, tracked and "secondary" or "primary")
  local focused = superTracked() == id
  Kit:DressButton(self.dirBtn, focused and "primary" or "secondary")
  self.shareBtn:SetEnabled(IsInGroup() and C_QuestLog.IsPushableQuest and C_QuestLog.IsPushableQuest(id) or false)
  self.abandonBtn:SetEnabled(not C_QuestLog.CanAbandonQuest or C_QuestLog.CanAbandonQuest(id))

  local newPage = self.pageNew
  self.pageNew = nil
  v:Begin()
  v:Text("heading", q.title)
  -- level · group · elite · distance
  local tags = {}
  if q.level and q.level > 0 then
    local r, g, b = QD.Difficulty(q.level)
    tags[#tags + 1] = string.format("|cff%02x%02x%02x%s %d|r", math.floor(r * 255), math.floor(g * 255),
      math.floor(b * 255), L.level, q.level)
  end
  if q.tag then tags[#tags + 1] = q.tag end
  if q.elite and not q.tag then tags[#tags + 1] = ELITE or "Elite" end
  if q.dist then tags[#tags + 1] = fmtDist(q.dist) end
  self:PageTags(tags, focused, tracked)
  if #tags > 0 then v:Text("muted", table.concat(tags, "   ·   "), 4) end

  -- objectives
  local desc, objText = GetQuestLogQuestText()
  v:Text("header", L.objectives, 16)
  if q.failed then
    v:Text("label", L.failedLong, 6, "danger")
  elseif q.complete then
    local who = QD.TurnInName(id)
    v:Text("label", who and string.format(L.turnIn, who) or L.readyLong, 6, "success")
  end
  local left = isTimeLeft(q)
  if left and left > 0 and not q.failed then v:Text("label", string.format(L.timeLeft, fmtTime(left)), 6, "warning") end
  if #q.objectives > 0 then
    for i, o in ipairs(q.objectives) do
      v:Text("label", o.text or o.name, i == 1 and 6 or 4, o.done and "textMuted" or "text")
    end
  elseif objText and objText ~= "" then
    v:Text("body", objText, 6)
  end
  if desc and desc ~= "" then
    v:Text("header", L.description, 18)
    v:Text("body", desc, 6)
  end
  self:BuildLogRewards(v, id)
  v:Finish(newPage)
  -- a reward here is only to look at
  for i = 1, v.tileN do v.tiles[i].padInfo = true end
end
