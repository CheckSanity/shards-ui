local ns = Shards -- the core's namespace (this file is part of a load-on-demand pack)
if not ns.Input:IsPad() or not ns:GetModule("WorldMap") then return end

-- The world map with a gamepad (docs/PAD_FLOW.md 3, "World map").
--   two halves  Blizzard's gamepad code keeps one of them in focus
--               (WorldMapFrame.currentFocus: "Map", "Quest" or "Details").
--     the map   all Blizzard's: cursor, zoom, pins, zone list, full screen, map
--               pin. Its keys run its own secure code, so nothing of ours is
--               bound there; we draw the hint bar and calm its look.
--     quests    ours (ns.Pad:Attach): Blizzard would drive its own list, unseen
--               under our panel.
--   D-pad left / right goes between them: Blizzard's own bindings (its focus can't
--   be changed from our code: "action blocked"), so left is never ours here.
--   list        the quest in focus unfolds its objectives. A its page, X direction,
--               Y more; LB / RB the filter; A folds a zone, Y on it sorts
--   page        D-pad up / down reads on and walks the rewards; X direction, Y more,
--               LB / RB the quest before / after, B the list. A page Blizzard opened
--               (X on a quest's pin) is closed by Blizzard's own B.

local M = ns:GetModule("WorldMap")
local Theme, Kit = ns.Theme, ns.Kit

local INSET, CHIP_H, FOOT_H = M.C.PAD, M.C.CHIP_H, M.C.FOOT_H
M.headH = 8 + CHIP_H + 8 -- no search: the chips alone, between LB and RB
M.pageBottom = 12 -- no buttons under the page
M.filterRoom = 64 -- the pin filters' button has its glyph before it

local FILTERS = { "all", "ready", "here", "group" }
local READ_STEP = 60 -- a press of the D-pad on the quest page

local function tracked()
  return C_SuperTrack and C_SuperTrack.GetSuperTrackedQuestID and ns.Compat.Plain(C_SuperTrack.GetSuperTrackedQuestID()) or 0
end

-- Blizzard's own quest page is open under ours
local function blizzardPage()
  local d = _G.QuestMapFrame and _G.QuestMapFrame.DetailsFrame
  return d ~= nil and d:IsShown()
end

--------------------------------------------------------------------------
-- List
--------------------------------------------------------------------------

function M:PadRowActions(r)
  local q = r.q
  if not q then return {} end
  return {
    PAD1 = { "Details", function() self:ShowPage(q.id) end },
    PAD3 = { tracked() == q.id and "Direction off" or "Direction", function() self:ToggleDirection(q.id) end },
    PAD4 = { "More", function() self:QuestMenu(q, r) end },
  }
end

-- the row in focus unfolds its objectives (a zone title: the last one folds)
function M:PadRowFocus(r)
  local id = r.q and r.q.id or nil
  if self.padQuest == id then return end
  self.padQuest = id
  self:RenderList(true)
  if self.walk then self.walk:Reveal(r) end -- its lines too
end

local newRow = M.Row
function M:Row(i)
  local new = not self.rows[i]
  local r = newRow(self, i)
  if new then
    r.padActions = function(s) return self:PadRowActions(s) end
    r.padFocus = function(s) self:PadRowFocus(s) end
  end
  return r
end

local newHeader = M.Header
function M:Header(i)
  local new = not self.headers[i]
  local h = newHeader(self, i)
  if new then h.padFocus = function(s) self:PadRowFocus(s) end end
  return h
end

function M:RowEnter() end -- the pad marker instead, and the row unfolds

local function rowOf(id)
  for _, r in ipairs(M.rows) do
    if r:IsShown() and r.q and r.q.id == id then return r end
  end
end

-- the list was laid out again: rows are reused, the pad stays on its quest
function M:PadFollow(at, id, zone)
  local to
  if id then
    to = rowOf(id)
  else
    for _, h in ipairs(self.headers) do if h:IsShown() and h.zone == zone then to = h end end
  end
  if to and to ~= at and self.walk.at == at then self.walk:Focus(to) end
end

local renderList = M.RenderList
function M:RenderList(keep)
  local at = self.walk and self.walk.at
  local quest, zone = at and at.q and at.q.id, at and at.zone
  renderList(self, keep)
  if quest or zone then self:PadFollow(at, quest, zone) end
end

-- LB and RB at the ends: the four chips share what is left between them
function M:SetChip(b, label, n)
  b:SetLabel(label .. " " .. n, true)
  b:SetWidth(math.floor((self.panelW - 2 * (INSET + 24) - 3 * 4) / 4))
end

local buildList = M.BuildList
function M:BuildList(p)
  buildList(self, p)
  local list, chips = self.list, self.chips
  self.searchBox:Hide()
  self.countText:ClearAllPoints()
  self.countText:SetPoint("RIGHT", list, "BOTTOMRIGHT", -(INSET + 4), FOOT_H / 2)
  chips.all:ClearAllPoints()
  chips.all:SetPoint("TOPLEFT", INSET + 28, -8)
  ns.Pad:Glyph(list, "PADLSHOULDER"):SetPoint("RIGHT", chips.all, "LEFT", -4, 0)
  ns.Pad:Glyph(list, "PADRSHOULDER"):SetPoint("LEFT", chips.group, "RIGHT", 4, 0)
end

function M:PadItems()
  local out = {}
  if self.pageId then
    out[1] = self.reader
    for i = 1, self.view and self.view.tileN or 0 do out[#out + 1] = self.view.tiles[i] end
    return out
  end
  for _, h in ipairs(self.headers) do out[#out + 1] = h end
  for _, r in ipairs(self.rows) do if r.q then out[#out + 1] = r end end
  out[#out + 1] = self.sortButton
  return out
end

function M:PadFirst()
  if self.pageId then return self.reader end
  local r = self.padQuest and rowOf(self.padQuest) or rowOf(tracked())
  if r then return r end
  r = self.rows[1]
  if r and r:IsShown() and r.q then return r end
  r = self.headers[1]
  return r and r:IsShown() and r or nil
end

-- LB / RB: the filter; on a page, the quest before / after in the list
function M:PadTab(step)
  if self.pageId then
    local id = self.pageId
    self:RenderList() -- the order now
    local ids, at = {}, nil
    for _, r in ipairs(self.rows) do
      if r:IsShown() and r.q then
        ids[#ids + 1] = r.q.id
        if r.q.id == id then at = #ids end
      end
    end
    local to = at and ids[at + step] or (not at and ids[1]) or id
    if to ~= id then self:ShowPage(to) else self:RenderPage() end
    return
  end
  local at = 1
  for i, key in ipairs(FILTERS) do if key == self.filter then at = i end end
  self.filter = FILTERS[(at - 1 + step) % #FILTERS + 1]
  self.padQuest, self.scrollY = nil, 0
  self.walk:Reset()
  self:RenderList(true)
end

--------------------------------------------------------------------------
-- Page
--------------------------------------------------------------------------

-- B goes back, X and Y act (the hint bar says so): the zone takes the title's place and
-- the text runs to the bottom
local buildPage = M.BuildPage
function M:BuildPage(p)
  buildPage(self, p)
  self.pageBack:Hide()
  self.pageZone:ClearAllPoints()
  self.pageZone:SetPoint("LEFT", self.page, "TOPLEFT", 16, -20)
  self.pageZone:SetJustifyH("LEFT")
  for _, part in ipairs({ self.pageLine, self.trackBtn, self.dirBtn, self.shareBtn, self.abandonBtn }) do part:Hide() end
end

-- what the buttons said
function M:PageTags(tags, focused, isTracked)
  if focused then tags[#tags + 1] = Theme:Escape("warning") .. "Direction|r" end
  if isTracked then tags[#tags + 1] = "Tracked" end
end

local showPage = M.ShowPage
function M:ShowPage(id, noMap)
  local was = self.pageId
  showPage(self, id, noMap)
  if self.walk and self.pageId ~= was then
    self.padQuest = id -- back in the list, the pad is on this quest
    self.walk:Reset()
  end
end

local showList = M.ShowList
function M:ShowList()
  if self.walk and self.pageId then self.walk:Reset() end
  showList(self)
end

-- a page Blizzard still has open (its own B closes it): ours shows it too
local showCurrent = M.ShowCurrent
function M:ShowCurrent()
  local d = not self.pageId and _G.QuestMapFrame and _G.QuestMapFrame.DetailsFrame
  if d and d:IsShown() and d.questID then self.pageId, self.blizzPage, self.pageNew = d.questID, d.questID, true end
  showCurrent(self)
end

-- The page is text with a few rewards at its end: a "reader" over it holds the
-- focus (unmarked) while the D-pad scrolls; a reward in view takes the focus.
local function buildReader(v)
  local reader = CreateFrame("Frame", nil, v.frame)
  reader:SetAllPoints(v.sf)
  reader.padInfo = true
  function reader:SetKitFocus() end -- no marker round a page
  function reader:padStep(step)
    local y = v.scrollY or 0
    if step > 0 then
      for i = 1, v.tileN do
        local t = v.tiles[i]
        if t.layoutY and t.layoutY >= y and t.layoutY + t.layoutH <= y + (v.viewH or 0) then return t end
      end
    end
    v:ScrollTo(y + step * READ_STEP)
    return self
  end
  local function tileStep(t, step)
    for i = 1, v.tileN do
      if v.tiles[i] == t then
        local to = v.tiles[i + step]
        if to and i + step <= v.tileN then return to end
        if step < 0 then return reader end
      end
    end
    v:ScrollTo((v.scrollY or 0) + READ_STEP)
    return t
  end
  local tile = v.Tile
  function v:Tile(...)
    local t = tile(self, ...)
    t.padStep = tileStep
    return t
  end
  return reader
end

function M:PadPageActions()
  local id = self.pageId
  if not id then return nil end
  return {
    PAD3 = { tracked() == id and "Direction off" or "Direction", function() self:ToggleDirection(id) end },
    PAD4 = { "More", function()
      if self.pageQuest and self.pageQuest.id == id then
        self:QuestMenu(self.pageQuest, self.page, { width = 190, anchor = "BOTTOMRIGHT", relPoint = "BOTTOMRIGHT", x = -10, y = 10 })
      end
    end },
  }
end

--------------------------------------------------------------------------
-- The map's half: what Blizzard's keys do right now
--------------------------------------------------------------------------

function M:PadMapHints()
  local wm = self.wm
  local h = {}
  local full = wm:IsMaximized()
  local pin = wm.GetHoveredPin and wm:GetHoveredPin()
  local kind = pin and pin.pinTemplate
  local page = blizzardPage()
  h.PAD1, h.PAD3 = pin and "Select" or "Open zone", "Zone up"
  if kind == "QuestPinTemplate" then
    h.PAD1, h.PAD3 = "Direction", page and "Close quest" or "Quest"
  elseif kind == "WaypointLocationPinTemplate" then
    h.PAD1, h.PAD3 = "Direction", "Link in chat"
  end
  local path = wm.NavBar and wm.NavBar.navList
  local last = path and path[#path]
  if last and last.MenuArrowButton and last.MenuArrowButton:IsShown() then h.PAD4 = "Zones" end
  if full then
    h.PADDUP = "Window"
  else
    if not wm:IsQuestLogEmpty() then h.PADDRIGHT = "Quests" end
    h.PADDDOWN = "Full map"
  end
  h.PADLSTICK = "Map pin"
  h["<right-stick-vertical>"] = "Zoom"
  h.PAD2 = full and "Window" or page and "Back" or "Close"
  return h
end

-- Blizzard's gamepad look on the map (its paper, trim and hard gold cross),
-- calmed to ours. Regions only: alpha and colour.
local function dressMap(wm)
  ns.Pad:Quiet(wm.GamepadMapDropShadow)
  ns.Pad:Quiet(wm.GamepadMapTrimTexture)
  local over = wm.OverscrollBG
  if over and not over.shBg then
    for _, key in ipairs({ "Texture", "TopLeftVignette", "TopRightVignette", "BottomLeftVignette", "BottomRightVignette" }) do
      ns.Pad:Quiet(over[key])
    end
    over.shBg = over:CreateTexture(nil, "BACKGROUND", nil, -8)
    over.shBg:SetAllPoints()
    Theme:Paint(over.shBg, function(t) t:SetColorTexture(Theme:Color("void")) end)
  end
end

local function dressCross(sc)
  if sc.shLines or not sc.gamepadCursorLines then return end
  sc.shLines = true
  local r, g, b = Theme:Color("windowFocus")
  for _, line in pairs(sc.gamepadCursorLines) do line:SetColorTexture(r, g, b, 0.35) end
end

--------------------------------------------------------------------------
-- Setup
--------------------------------------------------------------------------

function M:PadSetup(wm)
  local qm = _G.QuestMapFrame
  if self.walk or not (self.panel and self.view and qm) then return end
  self.reader = buildReader(self.view)

  self.walk = ns.Pad:Attach(wm, {
    drive = "ours",
    ui = self.panel,
    items = function() return self:PadItems() end,
    first = function() return self:PadFirst() end,
    actions = function() return self:PadPageActions() end,
    tabs = function(step) self:PadTab(step) end,
    tabsLabel = function() return self.pageId and "Quests" or "Filter" end,
    back = function()
      if not self.pageId then return nil end
      if blizzardPage() then return nil, "Back" end
      return function() self:ShowList() end, "Back"
    end,
    closeWait = function() return self.pageId ~= nil and blizzardPage() end,
    -- the map's half (or neither yet): Blizzard's
    asleep = function() return wm.currentFocus ~= "Quest" and wm.currentFocus ~= "Details" end,
    free = { "PADDLEFT" },
    hints = function(_, asleep)
      if not asleep then return { PADDLEFT = "Map" } end
      return wm.currentFocus == "Map" and self:PadMapHints() or nil
    end,
    hintsInside = true,
    covers = function()
      local out = {}
      for _, c in ipairs({ qm:GetChildren() }) do if c ~= self.panel then out[#out + 1] = c end end
      for _, f in ipairs(wm.overlayFrames or {}) do out[#out + 1] = f end
      return out
    end,
    closeButton = function() return (wm.BorderFrame and wm.BorderFrame.CloseButton) or _G.WorldMapFrameCloseButton end,
  })

  dressMap(wm)
  wm:HookScript("OnShow", function() ns:SafeCall("WorldMap:padLook", dressMap, wm) end)
  local sc = wm.ScrollContainer
  if sc and sc.SetGamepadFocus then
    hooksecurefunc(sc, "SetGamepadFocus", function(s) ns:SafeCall("WorldMap:cross", dressCross, s) end)
  end
  -- LB / RB while the zone list is open: together after the path (Blizzard puts
  -- one before it, off our window's edge)
  local nav = wm.NavBar
  if nav and nav.GamepadPreviousAreaIcon and wm.UpdateNavBarGamepadIconAnchors then
    hooksecurefunc(wm, "UpdateNavBarGamepadIconAnchors", function()
      local list = nav.navList
      local last = list and list[#list]
      if not last then return end
      local prev, next_ = nav.GamepadPreviousAreaIcon, nav.GamepadNextAreaIcon
      prev:ClearAllPoints()
      prev:SetPoint("LEFT", last, "RIGHT", 10, 0)
      next_:ClearAllPoints()
      next_:SetPoint("LEFT", prev, "RIGHT", 4, 0)
    end)
  end
end

local dress = M.Dress
function M:Dress()
  if dress(self) == false then return false end
  ns:SafeCall("WorldMap:pad", self.PadSetup, self, _G.WorldMapFrame)
end
