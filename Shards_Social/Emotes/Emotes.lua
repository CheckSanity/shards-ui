local ns = Shards -- the core's namespace (this file is part of a load-on-demand pack)

-- Emotes: one small button beside the action bars that opens the emote picker (Picker.lua), and
-- how the picker looks, wherever it is opened from.
--   list  icon, name and slash command per row
--   grid  7 x 3 icons, the hovered emote's name over them
-- Thin line icons (Media/Textures/Emotes, made by scripts/gen-emote-icons.js),
-- muted until hovered, then amber with one short motion.
-- Position: each action bar layout has its own spot, at the right end of a
-- bar whose width never changes (Action Bar 2 or 1, see DOCK), never beside
-- bars that grow with your class (stances, pet, totems). It follows that bar
-- and re-docks when the layout, a bar's size or position or the UI scale changes. Moving it
-- in Edit Mode pins it there instead (Reset docks it again).

local Theme = ns.Theme
local Picker = ns.EmotePicker

local M = ns:NewModule("Emotes", {
  settings = {
    { section = "Picker", desc = "A click plays the emote, on your target if you have one. The button on the chat opens the same picker." },
    { key = "layout", type = "choice", label = "Layout", default = "list",
      desc = "Grid: icons only, the name over them as you point. List: icon, name and slash command.",
      options = { { "grid", "Grid" }, { "list", "List" } } },
    { key = "closeOnPick", type = "toggle", label = "Close after picking", default = true,
      desc = "Off: the picker stays open for another emote." },
    { key = "launcher", type = "toggle", label = "Launcher button", default = true, reload = true,
      desc = "The small button beside your action bars. Off: open the picker from the chat, with its key binding (Key Bindings > AddOns) or /shards emotes." },
    { key = "open", type = "button", label = "Picker", button = "Open the picker",
      func = function(m) m:Toggle() end },
  },
})
if not ns.Input:Fits("desktop") then return end -- with a pad only its settings are kept, so they are saved right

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
  b.icon:SetTexture(Picker.ICON)
  b.icon:SetSize(20, 20)
  b.icon:SetPoint("CENTER")
  b.icon:SetVertexColor(Theme:Color("textSecondary"))
  b.slot = b:CreateTexture(nil, "BACKGROUND")
  if ns.Look:Button(b, BUTTON) then b:SetBackdropColor(0, 0, 0, 0) end -- the skin's rim, as the bars beside it
  b.motion = Picker.AddMotion(b.icon, "tilt")
  b:RegisterForClicks("LeftButtonUp")
  b:SetScript("OnClick", function() Picker:Toggle(b) end)
  b:SetScript("OnEnter", function()
    b.icon:SetVertexColor(Theme:Color("text"))
    b.motion:Stop()
    b.motion:Play()
  end)
  b:SetScript("OnLeave", function() b.icon:SetVertexColor(Theme:Color("textSecondary")) end)
  self.button = b
  Picker.home = b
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
  if Picker:IsOpen(self.button) then Picker:Anchor() end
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

function M:Toggle() Picker:Toggle() end

function M:OnEnable()
  Picker:Prepare()
  if self.db.launcher == false then return end -- key binding / command only
  self:CreateButton()
  self:WatchActionBars()
  self:QueueDock()
end

function M:OnSettingChanged(key)
  if key == "layout" then Picker:Changed() end
end
