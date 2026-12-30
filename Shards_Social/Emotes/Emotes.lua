local ns = Shards -- the core's namespace (this file is part of a load-on-demand pack)

-- Emotes: one small button (or a key binding) that opens a quiet picker of common emotes.
--   list  icon, name and slash command per row
--   grid  7 x 2 icons, the hovered emote's name in a footer line
-- Thin line icons (Media/Textures/Emotes, made by scripts/gen-emote-icons.js),
-- muted until hovered, then amber with one short motion. A click plays the
-- emote (on your target, if you have one) and closes the picker; Escape or a
-- click elsewhere closes it too.
-- Position: each action bar layout has its own spot, at the right end of a
-- bar whose width never changes (Action Bar 2 or 1, see DOCK), never beside
-- bars that grow with your class (stances, pet, totems). It follows that bar
-- and re-docks when the layout, a bar's size or position or the UI scale changes. Moving it
-- in Edit Mode pins it there instead (Reset docks it again).

local Theme = ns.Theme

local M = ns:NewModule("Emotes", {
  settings = {
    { section = "Picker", desc = "A click plays the emote, on your target if you have one." },
    { key = "layout", type = "choice", label = "Layout", default = "list",
      desc = "Grid: icons only, the name under them on hover. List: icon, name and slash command.",
      options = { { "grid", "Grid" }, { "list", "List" } } },
    { key = "closeOnPick", type = "toggle", label = "Close after picking", default = true,
      desc = "Off: the picker stays open for another emote." },
    { key = "launcher", type = "toggle", label = "Launcher button", default = true, reload = true,
      desc = "The small button beside your action bars. Off: open the picker with its key binding (Key Bindings > AddOns) or /shards emotes." },
    { key = "open", type = "button", label = "Picker", button = "Open the picker",
      func = function(m) m:Toggle() end },
  },
})
if not ns.Input:Fits("desktop") then return end -- with a pad only its settings are kept, so they are saved right

local MEDIA = [[Interface\AddOns\Shards\Media\Textures\Emotes\]]

-- name, slash command, emote token, icon, hover motion
local EMOTES = {
  { "Hi", "/hi", "HELLO", "hi", "pop" },
  { "Wave", "/wave", "WAVE", "wave", "wave" },
  { "Bye", "/bye", "BYE", "bye", "wave" },
  { "Laugh", "/lol", "LAUGH", "laugh", "lift" },
  { "Cheer", "/cheer", "CHEER", "cheer", "pop" },
  { "Thanks", "/thank", "THANK", "thanks", "pop" },
  { "Dance", "/dance", "DANCE", "dance", "jig" },
  { "Spit", "/spit", "SPIT", "spit", "lift" },
  { "Cry", "/cry", "CRY", "cry", "lift" },
  { "Angry", "/angry", "ANGRY", "angry", "jig" },
  { "Sleep", "/sleep", "SLEEP", "sleep", "tilt" },
  { "Shrug", "/shrug", "SHRUG", "shrug", "tilt" },
  { "Gasp", "/gasp", "GASP", "gasp", "pop" },
}

-- only when Action Bars are off: left of where Action Bar 1 would sit
local POINTS = {
  desktop = { "BOTTOMRIGHT", "BOTTOM", -300, 58 },
  handheld = { "BOTTOMRIGHT", "BOTTOM", -322, 62 },
}
local DOCK_GAP = 8

-- layout template -> { bar, side } that holds the button. Only bars of a
-- fixed width (12 buttons), so the spot never shifts with your class.
--   standard  right of Action Bar 2
--   triple    right of the top row (Action Bar 4): the pet bar sits right of 1 and 2
--   compact   left of Action Bar 2: Action Bar 3 sits close on its right
--   focused   right of Action Bar 1 (Action Bar 2 is hidden there)
--   split     right of Action Bar 1: the gap between the two halves
local DOCK = {
  standard = { "modifier", "right" }, triple = { "extra1", "right" }, compact = { "modifier", "left" },
  focused = { "main", "right" }, split = { "main", "right" },
}

local BUTTON = 30
local LIST_W, LIST_ROW = 196, 28
local CELL, GRID_COLS = 40, 7
local PAD = 6

--------------------------------------------------------------------------
-- Hover motion: one short animation on the icon
--------------------------------------------------------------------------

local function addMotion(tex, kind)
  local g = tex:CreateAnimationGroup()
  local function step(type, order, dur, setup)
    local a = g:CreateAnimation(type)
    a:SetOrder(order)
    a:SetDuration(dur)
    a:SetSmoothing("IN_OUT")
    setup(a)
  end
  if kind == "wave" then
    step("Rotation", 1, 0.14, function(a) a:SetDegrees(18); a:SetOrigin("BOTTOM", 0, 0) end)
    step("Rotation", 2, 0.2, function(a) a:SetDegrees(-32); a:SetOrigin("BOTTOM", 0, 0) end)
    step("Rotation", 3, 0.16, function(a) a:SetDegrees(14); a:SetOrigin("BOTTOM", 0, 0) end)
  elseif kind == "tilt" then
    step("Rotation", 1, 0.2, function(a) a:SetDegrees(12) end)
    step("Rotation", 2, 0.25, function(a) a:SetDegrees(-12) end)
  elseif kind == "pop" then
    step("Scale", 1, 0.15, function(a) a:SetScale(1.25, 1.25) end)
    step("Scale", 2, 0.2, function(a) a:SetScale(0.8, 0.8) end)
  elseif kind == "lift" then
    step("Translation", 1, 0.15, function(a) a:SetOffset(0, 3) end)
    step("Translation", 2, 0.2, function(a) a:SetOffset(0, -3) end)
  elseif kind == "jig" then
    step("Translation", 1, 0.08, function(a) a:SetOffset(-2, 0) end)
    step("Translation", 2, 0.14, function(a) a:SetOffset(4, 0) end)
    step("Translation", 3, 0.08, function(a) a:SetOffset(-2, 0) end)
  end
  return g
end

--------------------------------------------------------------------------
-- Picker
--------------------------------------------------------------------------

local function setHover(item, on)
  item.bg:SetShown(on)
  if on then
    item.icon:SetVertexColor(Theme:Color("ctCrit"))
    item.motion:Stop()
    item.motion:Play()
  else
    item.icon:SetVertexColor(Theme:Color("textSecondary"))
  end
end

function M:CreateItem(parent, data)
  local item = CreateFrame("Button", nil, parent)
  item.data = data
  item.bg = item:CreateTexture(nil, "BACKGROUND")
  item.bg:SetAllPoints()
  item.bg:SetColorTexture(Theme:Color("raisedHover"))
  item.bg:Hide()
  item.icon = item:CreateTexture(nil, "ARTWORK")
  item.icon:SetTexture(MEDIA .. data[4])
  item.motion = addMotion(item.icon, data[5])
  item.name = Theme:CreateFontString(item, 13)
  item.name:SetText(data[1])
  item.name:SetTextColor(Theme:Color("text"))
  item.cmd = Theme:CreateFontString(item, 11)
  item.cmd:SetText(data[2])
  item.cmd:SetTextColor(Theme:Color("textMuted"))
  item:RegisterForClicks("LeftButtonUp")
  item:SetScript("OnEnter", function()
    setHover(item, true)
    self:ShowFooter(data)
  end)
  item:SetScript("OnLeave", function()
    setHover(item, false)
    self:ShowFooter(nil)
  end)
  item:SetScript("OnClick", function() self:Play(data) end)
  setHover(item, false)
  return item
end

function M:ShowFooter(data)
  local p = self.panel
  if not p.footName then return end
  p.footName:SetText(data and data[1] or "Emotes")
  p.footCmd:SetText(data and data[2] or "on your target")
end

function M:CreatePanel()
  local p = CreateFrame("Frame", "ShardsEmotesFrame", UIParent, "BackdropTemplate")
  p:SetFrameStrata("DIALOG")
  p:SetClampedToScreen(true)
  p:EnableMouse(true)
  Theme:ApplyBackdrop(p, "panel")
  Theme:CreateShadow(p, 2)
  p:Hide()
  table.insert(UISpecialFrames, p:GetName()) -- Escape closes it
  p.items = {}
  for i, data in ipairs(EMOTES) do p.items[i] = self:CreateItem(p, data) end

  p.footLine = p:CreateTexture(nil, "ARTWORK")
  p.footLine:SetHeight(1)
  p.footLine:SetColorTexture(Theme:Color("raised"))
  p.footName = Theme:CreateFontString(p, 12)
  p.footName:SetTextColor(Theme:Color("text"))
  p.footCmd = Theme:CreateFontString(p, 11)
  p.footCmd:SetTextColor(Theme:Color("textMuted"))

  -- a click anywhere else closes it
  p:SetScript("OnShow", function() pcall(p.RegisterEvent, p, "GLOBAL_MOUSE_DOWN") end)
  p:SetScript("OnHide", function() p:UnregisterAllEvents() end)
  p:SetScript("OnEvent", function()
    if not p:IsMouseOver() and not (self.button and self.button:IsMouseOver()) then p:Hide() end
  end)
  self.panel = p
end

function M:Layout()
  local p, grid = self.panel, self.db.layout ~= "list"
  for i, item in ipairs(p.items) do
    item:ClearAllPoints()
    item.icon:ClearAllPoints()
    if grid then
      local col, row = (i - 1) % GRID_COLS, math.floor((i - 1) / GRID_COLS)
      item:SetSize(CELL, CELL)
      item:SetPoint("TOPLEFT", p, "TOPLEFT", PAD + col * (CELL + 4), -PAD - row * (CELL + 4))
      item.icon:SetSize(22, 22)
      item.icon:SetPoint("CENTER")
      item.name:Hide()
      item.cmd:Hide()
    else
      item:SetSize(LIST_W, LIST_ROW)
      item:SetPoint("TOPLEFT", p, "TOPLEFT", PAD, -PAD - (i - 1) * LIST_ROW)
      item.icon:SetSize(18, 18)
      item.icon:SetPoint("LEFT", 10, 0)
      item.name:ClearAllPoints()
      item.name:SetPoint("LEFT", item.icon, "RIGHT", 10, 0)
      item.cmd:ClearAllPoints()
      item.cmd:SetPoint("RIGHT", -10, 0)
      item.name:Show()
      item.cmd:Show()
    end
  end

  if grid then
    local rows = math.ceil(#p.items / GRID_COLS)
    local w = GRID_COLS * (CELL + 4) - 4
    local gridH = rows * (CELL + 4) - 4
    p.footLine:ClearAllPoints()
    p.footLine:SetPoint("TOPLEFT", PAD, -PAD - gridH - 6)
    p.footLine:SetWidth(w)
    p.footName:ClearAllPoints()
    p.footName:SetPoint("TOPLEFT", p.footLine, "BOTTOMLEFT", 4, -7)
    p.footCmd:ClearAllPoints()
    p.footCmd:SetPoint("TOPRIGHT", p.footLine, "BOTTOMRIGHT", -4, -8)
    p.footLine:Show(); p.footName:Show(); p.footCmd:Show()
    p:SetSize(w + PAD * 2, PAD * 2 + gridH + 6 + 26)
    self:ShowFooter(nil)
  else
    p.footLine:Hide(); p.footName:Hide(); p.footCmd:Hide()
    p:SetSize(LIST_W + PAD * 2, PAD * 2 + #p.items * LIST_ROW)
  end
end

-- open above the button, or below it when the button is in the top half;
-- no launcher button: above the middle of the action bars
function M:Anchor()
  local p, b = self.panel, self.button
  p:ClearAllPoints()
  if not b then
    p:SetPoint("BOTTOM", UIParent, "BOTTOM", 0, 220)
    return
  end
  local _, y = b:GetCenter()
  if y and y > UIParent:GetHeight() / 2 then
    p:SetPoint("TOPLEFT", b, "BOTTOMLEFT", 0, -6)
  else
    p:SetPoint("BOTTOMLEFT", b, "TOPLEFT", 0, 6)
  end
end

-- open or close the picker (launcher button, key binding, /shards emotes)
function M:Toggle()
  local p = self.panel
  if not p then return end
  if p:IsShown() then p:Hide() return end
  self:Layout()
  self:Anchor()
  p:Show()
end

function M:Play(data)
  ns:SafeCall("Emotes:play", C_ChatInfo.PerformEmote, data[3])
  if self.db.closeOnPick then self.panel:Hide() end
end

--------------------------------------------------------------------------
-- Launcher button
--------------------------------------------------------------------------

function M:CreateButton()
  local b = CreateFrame("Button", nil, UIParent, "BackdropTemplate")
  b:SetSize(BUTTON, BUTTON)
  b:SetFrameStrata("MEDIUM")
  Theme:ApplyBackdrop(b, "panel")
  Theme:CreateShadow(b, 1)
  b.icon = b:CreateTexture(nil, "ARTWORK")
  b.icon:SetTexture(MEDIA .. "launcher")
  b.icon:SetSize(20, 20)
  b.icon:SetPoint("CENTER")
  b.icon:SetVertexColor(Theme:Color("textSecondary"))
  b.motion = addMotion(b.icon, "tilt")
  b:RegisterForClicks("LeftButtonUp")
  b:SetScript("OnClick", function() self:Toggle() end)
  b:SetScript("OnEnter", function()
    b.icon:SetVertexColor(Theme:Color("text"))
    b.motion:Stop()
    b.motion:Play()
  end)
  b:SetScript("OnLeave", function() b.icon:SetVertexColor(Theme:Color("textSecondary")) end)
  self.button = b
  local point = POINTS[ns.Input:Layout()] or POINTS.desktop
  self.mover = ns.Movers:Register(b, "emotes", "Emotes", point)
end

--------------------------------------------------------------------------
-- Docking beside Action Bar 1
--------------------------------------------------------------------------

-- a frame's rect in UIParent units (bars may have their own scale)
local function rect(f)
  local l, b, w, h = f:GetRect()
  if not l then return end
  local k = f:GetEffectiveScale() / UIParent:GetEffectiveScale()
  return l * k, b * k, (l + w) * k, (b + h) * k
end

-- Everything the button must not cover: every enabled bar (shown or not:
-- the pet bar comes and goes), drawer launchers in place of their bars, chat.
function M:Obstacles(ab)
  local list = {}
  for key, bar in pairs(ab.bars) do
    local conf = ab.db.bars and ab.db.bars[key]
    if not conf or conf.enabled ~= false then
      local drawer = bar.launcher and conf and conf.drawer -- the setting, not the live state (Edit Mode opens drawers)
      local f = drawer and bar.launcher or bar
      local l, b, r, t = rect(f)
      if l and r - l > 1 then table.insert(list, { l, b, r, t, key = key, frame = f }) end
    end
  end
  for _, f in ipairs({ _G.ChatFrame1, _G.GeneralDockManager }) do
    if f and f:IsShown() then
      local l, b, r, t = rect(f)
      if l then table.insert(list, { l, b, r, t }) end
    end
  end
  return list
end

local function clear(list, l, b, r, t)
  if l < 2 or b < 2 or r > UIParent:GetWidth() - 2 or t > UIParent:GetHeight() - 2 then return false end
  for _, o in ipairs(list) do
    if l < o[3] + 3 and r > o[1] - 3 and b < o[4] + 3 and t > o[2] - 3 then return false end
  end
  return true
end

-- Spots, first clear one wins:
--   1. left of Action Bar 1's row (past drawer launchers / side bars touching it)
--   2. right of that row
--   3. above Action Bar 1, just outside its left end, as far up as it takes
function M:DockPoint()
  local ab = ns:GetModule("ActionBars")
  local main = ab and ab.bars and ab.bars.main
  if not main or not main:IsShown() then return nil end
  local mainL, bottom, mainR, top = rect(main)
  if not mainL then return nil end
  local list = self:Obstacles(ab)
  local midY = (bottom + top) / 2
  local half = BUTTON / 2

  -- 0. the layout's own spot: beside its dock bar, vertically centred
  local spot = DOCK[ab.db.template or "standard"] or DOCK.standard
  local dockKey, side = spot[1], spot[2]
  local dockBar = ab.bars[dockKey]
  local conf = ab.db.bars and ab.db.bars[dockKey]
  if dockBar and (not conf or conf.enabled ~= false) and not (conf and conf.drawer) then
    local dl, db, dr, dt = rect(dockBar)
    if dl then
      local y = (db + dt) / 2
      if side == "left" then
        local x = dl - DOCK_GAP
        if clear(list, x - BUTTON, y - half, x, y + half) then return { "RIGHT", "BOTTOMLEFT", x, y } end
      else
        local x = dr + DOCK_GAP
        if clear(list, x, y - half, x + BUTTON, y + half) then return { "LEFT", "BOTTOMLEFT", x, y } end
      end
    end
  end

  -- walk along the row past anything that touches it
  local function walk(edge, dir)
    for _ = 1, 12 do
      local moved = false
      for _, o in ipairs(list) do
        if o.key and o.key ~= "main" and o[2] < top - 2 and o[4] > bottom + 2 then -- touching the row
          if dir < 0 and o[3] <= edge + 2 and o[3] >= edge - 26 and o[1] < edge then edge, moved = o[1], true end
          if dir > 0 and o[1] >= edge - 2 and o[1] <= edge + 26 and o[3] > edge then edge, moved = o[3], true end
        end
      end
      if not moved then break end
    end
    return edge
  end

  local x = walk(mainL, -1) - DOCK_GAP
  if clear(list, x - BUTTON, midY - half, x, midY + half) then
    return { "RIGHT", "BOTTOMLEFT", x, midY }
  end
  x = walk(mainR, 1) + DOCK_GAP
  if clear(list, x, midY - half, x + BUTTON, midY + half) then
    return { "LEFT", "BOTTOMLEFT", x, midY }
  end
  x = mainL - DOCK_GAP
  for y = top + 6, UIParent:GetHeight() / 2, 6 do
    if clear(list, x - BUTTON, y, x, y + BUTTON) then return { "BOTTOMRIGHT", "BOTTOMLEFT", x, y } end
  end
  return { "RIGHT", "BOTTOMLEFT", walk(mainL, -1) - DOCK_GAP, midY } -- crowded: left of the row anyway
end

function M:Dock()
  self.dockQueued = false
  if not self.mover then return end
  local point = self:DockPoint()
  if not point then return end
  -- from the screen's middle, as the bars are: a new UI scale moves both alike
  point[2], point[3] = "BOTTOM", point[3] - UIParent:GetWidth() / 2
  self.mover.defaultPoint = point
  if not ns.Movers:GetSavedPosition("emotes") then ns.Movers:RestorePosition(self.mover) end
  if self.panel and self.panel:IsShown() then self:Anchor() end
end

-- several changes often come at once (a template moves every bar): dock once
function M:QueueDock()
  if self.dockQueued then return end
  self.dockQueued = true
  C_Timer.After(0, function() self:Dock() end)
end

function M:WatchActionBars()
  local queue = function() self:QueueDock() end
  hooksecurefunc(ns.Movers, "SaveFromRect", queue)
  hooksecurefunc(ns.Movers, "SetPosition", queue)
  hooksecurefunc(ns.Movers, "RestoreAll", queue)
  -- a frame later: packs load in no fixed order, the bars may not be built yet
  C_Timer.After(0, function()
    local ab = ns:GetModule("ActionBars")
    if not (ab and ab.bars) then return end
    if ab.ApplyAll then hooksecurefunc(ab, "ApplyAll", queue) end
    for _, bar in pairs(ab.bars) do
      if bar.Layout then hooksecurefunc(bar, "Layout", queue) end
    end
    queue()
  end)
  for _, event in ipairs({ "PLAYER_ENTERING_WORLD", "UI_SCALE_CHANGED", "DISPLAY_SIZE_CHANGED" }) do
    self:RegisterEvent(event, "QueueDock")
  end
  ns:RegisterCallback("SETTING_CHANGED", self, function(_, _, owner, key)
    if owner == "General" and key == "uiScale" then queue() end
  end)
end

function M:OnEnable()
  self:CreatePanel()
  if self.db.launcher == false then return end -- key binding / command only
  self:CreateButton()
  self:WatchActionBars()
  self:QueueDock()
end

function M:OnSettingChanged(key)
  if key == "layout" and self.panel and self.panel:IsShown() then
    self:Layout()
    self:Anchor()
  end
end
