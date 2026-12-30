local addonName, ns = ...

-- Edit Mode: full-screen layout editor for every registered mover.
--   * grid overlay (centered on the screen, size Off/16/32/64)
--   * live snapping to screen center/edges, other frames and the grid
--   * alignment guides, position readout, selection info
--   * arrow-key nudge (Shift = one grid step), Tab cycles frames
--   * Save / Cancel (snapshot on enter) and Undo
-- Desktop only: with a gamepad there is no Edit Mode (docs/MODES.md).

local L = ns.L
local Theme = ns.Theme
local Utils = ns.Utils
local Movers = ns.Movers

local EditMode = { active = false, undo = {} }
ns.EditMode = EditMode

local SNAP_DISTANCE = 6
local GRID_SIZES = { 0, 16, 32, 64 } -- 0 = grid off
local GUIDE_COLOR = { 0.91, 0.69, 0.29, 0.95 } -- design "warning" amber
local MAX_UNDO = 50

-- Priorities: lower wins when several snap targets are in range.
local PRIO_SCREEN, PRIO_FRAME, PRIO_GRID = 1, 2, 3

local function settings()
  return ns.db.global.editMode
end

local function round(v) return math.floor(v + 0.5) end

local function clamp(v, lo, hi)
  if hi < lo then return lo end
  return math.max(lo, math.min(hi, v))
end

-- Size of one physical pixel in UIParent units.
local function pixelSize()
  if not GetPhysicalScreenSize then return 1 end
  local _, physH = GetPhysicalScreenSize()
  if not physH or physH == 0 then return 1 end
  return UIParent:GetHeight() / physH
end

local function cursorPosition()
  local x, y = GetCursorPosition()
  local scale = UIParent:GetEffectiveScale()
  return x / scale, y / scale
end

--------------------------------------------------------------------------
-- Overlay, grid, guides
--------------------------------------------------------------------------

function EditMode:CreateOverlay()
  local o = CreateFrame("Frame", nil, UIParent)
  o:SetAllPoints(UIParent)
  o:SetFrameStrata("FULLSCREEN")
  o:EnableMouse(true)
  o:EnableKeyboard(true)
  o:Hide()

  local dim = o:CreateTexture(nil, "BACKGROUND")
  dim:SetAllPoints()
  dim:SetColorTexture(0, 0, 0, 0.2)

  o.lines = {}

  local function guide()
    local t = o:CreateTexture(nil, "OVERLAY")
    t:SetColorTexture(unpack(GUIDE_COLOR))
    t:Hide()
    return t
  end
  o.guideX = guide() -- vertical line
  o.guideY = guide() -- horizontal line

  -- Readout sits above movers
  local readout = CreateFrame("Frame", nil, o, "BackdropTemplate")
  readout:SetFrameStrata("TOOLTIP")
  readout:SetSize(10, 18)
  Theme:ApplyBackdrop(readout)
  readout:Hide()
  local text = Theme:CreateFontString(readout, 11)
  text:SetPoint("CENTER")
  readout.text = text
  o.readout = readout

  o:SetScript("OnMouseDown", function() EditMode:Select(nil) end)
  o:SetScript("OnUpdate", function() if EditMode.dragging then EditMode:UpdateDrag() end end)
  o:SetScript("OnKeyDown", function(self, key) EditMode:OnKeyDown(self, key) end)
  o:SetScript("OnEvent", function() EditMode:DrawGrid() end)

  self.overlay = o
end

function EditMode:DrawGrid()
  local o = self.overlay
  for _, t in ipairs(o.lines) do t:Hide() end
  local size = settings().grid
  if size == 0 then return end

  local W, H = UIParent:GetWidth(), UIParent:GetHeight()
  local px = pixelSize()
  local n = 0

  local function line(vertical, pos, kind)
    n = n + 1
    local t = o.lines[n]
    if not t then
      t = o:CreateTexture(nil, "BORDER")
      o.lines[n] = t
    end
    t:ClearAllPoints()
    local thickness = kind == "center" and px * 2 or px
    if vertical then
      t:SetPoint("TOP", o, "TOPLEFT", pos, 0)
      t:SetPoint("BOTTOM", o, "BOTTOMLEFT", pos, 0)
      t:SetWidth(thickness)
    else
      t:SetPoint("LEFT", o, "BOTTOMLEFT", 0, pos)
      t:SetPoint("RIGHT", o, "BOTTOMRIGHT", 0, pos)
      t:SetHeight(thickness)
    end
    if kind == "center" then
      local r, g, b = Theme:Color("accent")
      t:SetColorTexture(r, g, b, 0.8)
    elseif kind == "major" then
      t:SetColorTexture(1, 1, 1, 0.22)
    else
      t:SetColorTexture(1, 1, 1, 0.09)
    end
    t:Show()
  end

  -- Lines radiate from the screen center so the center lines are always on the grid.
  local function axis(vertical, total)
    local mid = total / 2
    local steps = math.ceil(mid / size)
    for k = -steps, steps do
      local pos = mid + k * size
      if pos >= 0 and pos <= total and k ~= 0 then
        line(vertical, pos, (k % 4 == 0) and "major" or "minor")
      end
    end
    line(vertical, mid, "center") -- drawn last so it sits on top
  end
  axis(true, W)
  axis(false, H)
end

function EditMode:UpdateGuides(gx, gy)
  local o = self.overlay
  local show = settings().guides
  local px = pixelSize()
  if show and gx then
    o.guideX:ClearAllPoints()
    o.guideX:SetPoint("TOP", o, "TOPLEFT", gx, 0)
    o.guideX:SetPoint("BOTTOM", o, "BOTTOMLEFT", gx, 0)
    o.guideX:SetWidth(px)
    o.guideX:Show()
  else
    o.guideX:Hide()
  end
  if show and gy then
    o.guideY:ClearAllPoints()
    o.guideY:SetPoint("LEFT", o, "BOTTOMLEFT", 0, gy)
    o.guideY:SetPoint("RIGHT", o, "BOTTOMRIGHT", 0, gy)
    o.guideY:SetHeight(px)
    o.guideY:Show()
  else
    o.guideY:Hide()
  end
end

--------------------------------------------------------------------------
-- Snapping
--------------------------------------------------------------------------

-- Snap one axis. start/size describe the moving frame on this axis;
-- targets = { { value, priority }, ... }. Returns new start and the guide
-- position (nil when it snapped to the grid or nothing).
local function snapAxis(start, size, targets, grid, total)
  local bestDelta, bestPrio, bestGuide
  local function consider(delta, prio, guide)
    if math.abs(delta) > SNAP_DISTANCE then return end
    if not bestPrio or prio < bestPrio or (prio == bestPrio and math.abs(delta) < math.abs(bestDelta)) then
      bestDelta, bestPrio, bestGuide = delta, prio, guide
    end
  end

  for _, offset in ipairs({ 0, size / 2, size }) do -- start edge, center, end edge
    local a = start + offset
    for _, t in ipairs(targets) do
      consider(t[1] - a, t[2], t[1])
    end
    if grid > 0 then
      local mid = total / 2
      local g = mid + round((a - mid) / grid) * grid
      consider(g - a, PRIO_GRID, nil)
    end
  end

  if bestDelta then return start + bestDelta, bestGuide end
  return start, nil
end

function EditMode:Snap(mover, left, bottom)
  local s = settings()
  if not s.snap or IsShiftKeyDown() then return left, bottom end

  local w, h = mover:GetSize()
  local W, H = UIParent:GetWidth(), UIParent:GetHeight()
  local xTargets = { { W / 2, PRIO_SCREEN }, { 0, PRIO_SCREEN }, { W, PRIO_SCREEN } }
  local yTargets = { { H / 2, PRIO_SCREEN }, { 0, PRIO_SCREEN }, { H, PRIO_SCREEN } }

  for _, other in pairs(Movers.list) do
    if other ~= mover and other:IsShown() and other:GetLeft() then
      local l, b = other:GetLeft(), other:GetBottom()
      local ow, oh = other:GetSize()
      table.insert(xTargets, { l, PRIO_FRAME })
      table.insert(xTargets, { l + ow / 2, PRIO_FRAME })
      table.insert(xTargets, { l + ow, PRIO_FRAME })
      table.insert(yTargets, { b, PRIO_FRAME })
      table.insert(yTargets, { b + oh / 2, PRIO_FRAME })
      table.insert(yTargets, { b + oh, PRIO_FRAME })
    end
  end

  local gx, gy
  left, gx = snapAxis(left, w, xTargets, s.grid, W)
  bottom, gy = snapAxis(bottom, h, yTargets, s.grid, H)
  return left, bottom, gx, gy
end

--------------------------------------------------------------------------
-- Selection, readout, info
--------------------------------------------------------------------------

function EditMode:Select(mover)
  if self.selected then Movers:SetMoverState(self.selected, "normal") end
  self.selected = mover
  if mover then Movers:SetMoverState(mover, "selected") end
  self:UpdateReadout()
  self:UpdateInfo()
  if self.panel and self.active and self.panelFor ~= mover then self:ShowPanel(mover) end
end

function EditMode:SelectNext()
  local sorted = Movers:GetSorted()
  if #sorted == 0 then return end
  local index = 0
  for i, m in ipairs(sorted) do
    if m == self.selected then index = i end
  end
  self:Select(sorted[index % #sorted + 1])
end

local function describe(mover)
  local w, h = mover:GetSize()
  local pos = Movers:ComputeAnchor(mover:GetLeft(), mover:GetBottom(), w, h)
  return ("%s  %d, %d   %dx%d"):format(pos[1], pos[3], pos[4], round(w), round(h))
end

function EditMode:UpdateReadout()
  local readout = self.overlay.readout
  local mover = self.dragging or self.selected
  if not mover or not mover:GetLeft() then readout:Hide() return end
  readout.text:SetText(describe(mover))
  readout:SetWidth(readout.text:GetStringWidth() + 12)
  readout:ClearAllPoints()
  if mover:GetTop() + 24 < UIParent:GetHeight() then
    readout:SetPoint("BOTTOM", mover, "TOP", 0, 4)
  else
    readout:SetPoint("TOP", mover, "BOTTOM", 0, -4)
  end
  readout:Show()
end

function EditMode:UpdateInfo()
  local bar = self.toolbar
  if not bar then return end
  local m = self.selected
  if m then
    bar.info:SetText("|cffffd200" .. m.label .. "|r  " .. describe(m))
  else
    bar.info:SetText("|cff888888Click a frame to move it and change its settings|r")
  end
  bar.resetOne:SetShown(m ~= nil)
  bar.undoButton:SetAlpha(#self.undo > 0 and 1 or 0.4)
end

--------------------------------------------------------------------------
-- Dragging and nudging
--------------------------------------------------------------------------

function EditMode:OnMoverMouseDown(mover, button)
  if not self.active or button ~= "LeftButton" then return end
  self:Select(mover)
  local cx, cy = cursorPosition()
  self.dragging = mover
  self.dragOffsetX = cx - mover:GetLeft()
  self.dragOffsetY = cy - mover:GetBottom()
  self.dragStartPos = Utils.DeepCopy(Movers:GetSavedPosition(mover.key))
  self.dragStartX, self.dragStartY = cx, cy
  self.dragMoved = false
end

function EditMode:UpdateDrag()
  local mover = self.dragging
  local cx, cy = cursorPosition()
  -- ignore plain clicks: start moving only after the cursor travels a little
  if not self.dragMoved and math.abs(cx - self.dragStartX) < 2 and math.abs(cy - self.dragStartY) < 2 then
    return
  end
  local left, bottom = cx - self.dragOffsetX, cy - self.dragOffsetY
  local w, h = mover:GetSize()
  left = clamp(left, 0, UIParent:GetWidth() - w)
  bottom = clamp(bottom, 0, UIParent:GetHeight() - h)

  local gx, gy
  left, bottom, gx, gy = self:Snap(mover, left, bottom)

  mover:ClearAllPoints()
  mover:SetPoint("BOTTOMLEFT", UIParent, "BOTTOMLEFT", round(left), round(bottom))
  self.dragMoved = true
  self:UpdateGuides(gx, gy)
  self:UpdateReadout()
end

function EditMode:OnMoverMouseUp(mover, button)
  if not self.active then return end
  if button == "RightButton" then
    self:Select(mover)
    self:ResetSelected()
    return
  end
  if self.dragging ~= mover then return end
  self.dragging = nil
  if self.dragMoved then
    self:PushUndo({ { mover.key, self.dragStartPos } })
    Movers:SaveFromRect(mover)
  end
  self:UpdateGuides(nil, nil)
  self:UpdateReadout()
  self:UpdateInfo()
end

function EditMode:Nudge(dx, dy)
  local m = self.selected
  if not m or not m:GetLeft() then return end
  self:PushUndo({ { m.key, Utils.DeepCopy(Movers:GetSavedPosition(m.key)) } })
  local w, h = m:GetSize()
  local left = clamp(m:GetLeft() + dx, 0, UIParent:GetWidth() - w)
  local bottom = clamp(m:GetBottom() + dy, 0, UIParent:GetHeight() - h)
  m:ClearAllPoints()
  m:SetPoint("BOTTOMLEFT", UIParent, "BOTTOMLEFT", round(left), round(bottom))
  Movers:SaveFromRect(m)
  self:UpdateReadout()
  self:UpdateInfo()
end

function EditMode:OnKeyDown(frame, key)
  local handled = true
  local grid = settings().grid
  local step = IsShiftKeyDown() and (grid > 0 and grid or 10) or 1

  if key == "ESCAPE" then
    self:Exit(false)
  elseif key == "ENTER" then
    self:Exit(true)
  elseif key == "UP" then
    self:Nudge(0, step)
  elseif key == "DOWN" then
    self:Nudge(0, -step)
  elseif key == "LEFT" then
    self:Nudge(-step, 0)
  elseif key == "RIGHT" then
    self:Nudge(step, 0)
  elseif key == "TAB" then
    self:SelectNext()
  elseif key == "Z" and IsControlKeyDown() then
    self:Undo()
  else
    handled = false
  end

  if not InCombatLockdown() then
    frame:SetPropagateKeyboardInput(not handled)
  end
end

--------------------------------------------------------------------------
-- Undo / reset
-- An undo entry is a list of { key, previousPosition } pairs.
--------------------------------------------------------------------------

function EditMode:PushUndo(entry)
  table.insert(self.undo, entry)
  if #self.undo > MAX_UNDO then table.remove(self.undo, 1) end
end

function EditMode:Undo()
  local entry = table.remove(self.undo)
  if not entry then return end
  for _, change in ipairs(entry) do
    Movers:SetPosition(change[1], Utils.DeepCopy(change[2]))
  end
  self:UpdateReadout()
  self:UpdateInfo()
end

function EditMode:ResetSelected()
  local m = self.selected
  if not m then return end
  self:PushUndo({ { m.key, Utils.DeepCopy(Movers:GetSavedPosition(m.key)) } })
  Movers:ResetPosition(m.key)
  self:UpdateReadout()
  self:UpdateInfo()
end

function EditMode:ResetAll()
  local entry = {}
  for key in pairs(Movers.list) do
    table.insert(entry, { key, Utils.DeepCopy(Movers:GetSavedPosition(key)) })
    Movers:ResetPosition(key)
  end
  self:PushUndo(entry)
  self:UpdateReadout()
  self:UpdateInfo()
end

--------------------------------------------------------------------------
-- Toolbar
--------------------------------------------------------------------------

function EditMode:CreateToolbar()
  local W = ns.Widgets
  local bar = Theme:CreatePanel(nil, UIParent)
  bar:SetFrameStrata("FULLSCREEN_DIALOG")
  bar:SetFrameLevel(100)
  bar:SetSize(760, 66)
  bar:SetPoint("TOP", UIParent, "TOP", 0, -12)
  bar:EnableMouse(true)
  bar:SetMovable(true)
  bar:SetClampedToScreen(true)
  bar:RegisterForDrag("LeftButton")
  bar:SetScript("OnDragStart", bar.StartMoving)
  bar:SetScript("OnDragStop", function(self)
    self:StopMovingOrSizing()
    EditMode:SaveToolbar() -- stays where you put it
  end)
  bar:Hide()

  local title = W:Label(bar, ns.title .. "  |cffffffffEdit layout|r", 13)
  title:SetPoint("TOPLEFT", 10, -10)

  -- Row 1: grid size, snap, guides, hint
  local gridLabel = W:Label(bar, "Grid", 12, "muted")
  gridLabel:SetPoint("TOPLEFT", 180, -12)
  bar.gridButtons = {}
  local prev
  for _, size in ipairs(GRID_SIZES) do
    local b = W:Button(bar, size == 0 and "Off" or tostring(size), 38, function()
      settings().grid = size
      EditMode:DrawGrid()
      EditMode:UpdateGridButtons()
    end)
    b:SetHeight(20)
    if prev then b:SetPoint("LEFT", prev, "RIGHT", 3, 0) else b:SetPoint("LEFT", gridLabel, "RIGHT", 6, 0) end
    b.size = size
    table.insert(bar.gridButtons, b)
    prev = b
  end

  local snap = W:Checkbox(bar, "Snap",
    function() return settings().snap end,
    function(v) settings().snap = v end,
    "Snap to screen center, other frames and the grid. Hold Shift while dragging to place freely.")
  snap:SetPoint("LEFT", prev, "RIGHT", 10, 0)

  local guides = W:Checkbox(bar, "Guides",
    function() return settings().guides end,
    function(v) settings().guides = v; EditMode:UpdateGuides(nil, nil) end,
    "Show alignment lines when a frame snaps.")
  guides:SetPoint("LEFT", snap, "RIGHT", 52, 0)

  local hint = W:Label(bar, "Shift: free / big step   Arrows: nudge   Tab: next   Ctrl+Z: undo", 10, "muted")
  hint:SetPoint("TOPRIGHT", -10, -14)
  hint:SetJustifyH("RIGHT")
  hint:SetWidth(190)

  -- Row 2: selection info + actions
  local info = W:Label(bar, "", 12)
  info:SetPoint("BOTTOMLEFT", 10, 12)
  info:SetWidth(300)
  bar.info = info

  local save = W:Button(bar, "Save", 70, function() EditMode:Exit(true) end)
  save:SetPoint("BOTTOMRIGHT", -8, 8)
  save:SetBackdropColor(Theme:Color("selected"))
  local cancel = W:Button(bar, "Cancel", 70, function() EditMode:Exit(false) end)
  cancel:SetPoint("RIGHT", save, "LEFT", -6, 0)
  local resetAll = W:Button(bar, "Reset all", 80, function() EditMode:ResetAll() end)
  resetAll:SetPoint("RIGHT", cancel, "LEFT", -14, 0)
  local undo = W:Button(bar, "Undo", 60, function() EditMode:Undo() end)
  undo:SetPoint("RIGHT", resetAll, "LEFT", -6, 0)
  bar.undoButton = undo
  local resetOne = W:Button(bar, "Reset", 60, function() EditMode:ResetSelected() end)
  resetOne:SetPoint("RIGHT", undo, "LEFT", -6, 0)
  bar.resetOne = resetOne

  self.toolbar = bar
  self:CreatePanel()
end

function EditMode:UpdateGridButtons()
  local current = settings().grid
  for _, b in ipairs(self.toolbar.gridButtons) do
    if b.size == current then
      b:SetBackdropColor(Theme:Color("selected"))
    else
      b:SetBackdropColor(Theme:Color("raised"))
    end
  end
end

--------------------------------------------------------------------------
-- Enter / exit
--------------------------------------------------------------------------

-- focus: a module (open its first frame) and / or tag: a layout tag ("unit:")
function EditMode:Enter(focus, tag)
  if self.active then return end
  if InCombatLockdown() then
    ns:Print(L["IN_COMBAT_EDIT"])
    return
  end
  if not self.overlay then
    self:CreateOverlay()
    self:CreateToolbar()
  end

  self.active = true
  Movers.unlocked = true
  self.snapshot = Utils.DeepCopy(ns.db.profile.positions)
  self.undo = {}
  self.dragging = nil

  -- Hide our own config while editing; bring it back afterwards.
  local config = ns.Config.frame
  self.reopenConfig = config and config:IsShown()
  if self.reopenConfig then config:Hide() end

  for _, mover in pairs(Movers.list) do
    Movers:UpdateSize(mover.key)
    mover:SetShown(not Movers.disabled[mover.key]) -- turned-off frames have no mover
  end
  self:Select(nil)

  self.overlay:RegisterEvent("UI_SCALE_CHANGED")
  self.overlay:RegisterEvent("DISPLAY_SIZE_CHANGED")
  self:DrawGrid()
  self:UpdateGridButtons()
  self:UpdateGuides(nil, nil)
  self.overlay:Show()
  self:PlaceToolbar()
  self.toolbar:Show()

  ns:Print(L["EDIT_MODE_ON"])
  ns:FireCallback("MOVERS_TOGGLED", true)
  ns:SetPreview(true)
  -- opened from a settings page or search: that frame, with its settings
  if focus or tag then
    local mover = self:MoverFor(focus, tag)
    if mover then self:Select(mover) end
  end
end

-- save = true keeps changes, false restores the snapshot taken on Enter.
function EditMode:Exit(save)
  if not self.active then return end

  if not save then
    local positions = ns.db.profile.positions
    wipe(positions)
    for key, pos in pairs(self.snapshot) do positions[key] = pos end
    Movers:RestoreAll()
  end

  self.active = false
  Movers.unlocked = false
  self.dragging = nil
  self:Select(nil)
  for _, mover in pairs(Movers.list) do mover:Hide() end
  self.overlay:UnregisterAllEvents()
  self.overlay:Hide()
  self.toolbar:Hide()
  if self.panel then self:ShowPanel(nil) end

  ns:Print(save and L["LAYOUT_SAVED"] or L["LAYOUT_CANCELLED"])
  ns:FireCallback("MOVERS_TOGGLED", false)
  ns:SetPreview(false)

  if self.reopenConfig and ns.Config.frame then
    ns.Config.frame:Show()
  end
  self.reopenConfig = nil
end

-- Combat starts: keep what was moved and leave edit mode.
ns:RegisterEvent("PLAYER_REGEN_DISABLED", EditMode, function()
  if EditMode.active then EditMode:Exit(true) end
end)

--------------------------------------------------------------------------
-- Frame settings panel: click a frame, its size and look settings open
-- under the toolbar (schema rows tagged `layout`, Core/Settings.lua). The
-- frames show sample data meanwhile (preview), so changes are seen at once.
-- Changes save as they are made; Cancel only puts positions back.
--------------------------------------------------------------------------

local PANEL_W = 760

-- modules with rows for this mover
local function ownersFor(key)
  local list = {}
  for _, module in ns:IterateModules() do
    if module.enabled and module.settings and ns.Settings:HasLayout(module.settings, key) then
      table.insert(list, module)
    end
  end
  return list
end

function EditMode:CreatePanel()
  local bar = self.toolbar
  local p = CreateFrame("Frame", nil, bar)
  p:SetPoint("TOPLEFT", bar, "BOTTOMLEFT", 0, -4)
  p:SetWidth(PANEL_W)
  p:EnableMouse(true)
  local under = ns.Widgets.Tex(p, "BACKGROUND", "panel") -- a skin's page colour may be see-through
  under:SetDrawLayer("BACKGROUND", -1)
  under:SetAllPoints()
  p.bg = ns.Widgets.Tex(p, "BACKGROUND", "settingsContent")
  p.bg:SetAllPoints()
  Theme:CreateShadow(p, 3)
  p.title = Theme:CreateFontString(p, 13, "OVERLAY", nil, "semibold")
  p.title:SetPoint("TOPLEFT", 14, -12)
  p.sub = Theme:CreateFontString(p, 11, "OVERLAY", nil, "medium")
  p.sub:SetTextColor(Theme:Color("textMuted"))
  p.sub:SetPoint("LEFT", p.title, "RIGHT", 10, 0)
  p.scroll = CreateFrame("ScrollFrame", nil, p)
  p.scroll:SetPoint("TOPLEFT", 14, -38)
  p.scroll:SetPoint("BOTTOMRIGHT", -14, 10)
  p.scroll:EnableMouseWheel(true)
  p.scroll:SetScript("OnMouseWheel", function(sf, delta)
    local max = sf:GetVerticalScrollRange()
    sf:SetVerticalScroll(math.max(0, math.min(max, sf:GetVerticalScroll() - delta * 50)))
  end)
  p:Hide()
  self.panel = p
end

function EditMode:ShowPanel(mover)
  self.panelFor = mover
  local p = self.panel
  if p.page then p.page.frame:Hide(); p.page.frame:SetParent(nil); p.page = nil end
  if p.content then p.content:Hide(); p.content:SetParent(nil); p.content = nil end
  local owners = mover and ownersFor(mover.key) or {}
  if #owners == 0 then p:Hide() return end
  local key = mover.key
  local width = PANEL_W - 28
  local content = CreateFrame("Frame", nil, p.scroll)
  content:SetWidth(width)
  local y, labels = 0, {}
  local pages = {}
  for _, module in ipairs(owners) do
    if module.OnLayoutSelect then ns:SafeCall(module.name .. ":OnLayoutSelect", module.OnLayoutSelect, module, key) end
    local page = ns.ConfigPage:Build(module, module.settings, content, width, function(row, section)
      if row then return ns.Settings.LayoutMatches(ns.Settings.LayoutOf(row, section), key) end
      return ns.Settings.LayoutMatches(section.layout, key) and (section.custom or section.toggle) and true or false
    end)
    page.frame:SetPoint("TOPLEFT", 0, -y)
    page:Refresh()
    local top = y
    y = y + page:Layout() + 16
    page.onResize = function()
      -- rows appearing / going (show()) move the pages below: lay them all out again
      local yy = 0
      for _, pg in ipairs(pages) do
        pg.frame:ClearAllPoints()
        pg.frame:SetPoint("TOPLEFT", 0, -yy)
        yy = yy + pg.height + 16
      end
      content:SetHeight(math.max(1, yy))
      EditMode:FitPanel(yy)
    end
    table.insert(pages, page)
    table.insert(labels, module.label)
  end
  content:SetHeight(math.max(1, y))
  p.scroll:SetScrollChild(content)
  p.scroll:SetVerticalScroll(0)
  p.content = content
  p.title:SetText(mover.label)
  p.sub:SetText(table.concat(labels, ", ") .. "  ·  saved as you change it")
  self:FitPanel(y)
  p:Show()
end

function EditMode:FitPanel(contentHeight)
  local p = self.panel
  local bar = self.toolbar
  local room = (bar:GetBottom() or 400) - 20 -- down to the screen's bottom edge
  p:SetHeight(math.max(80, math.min(contentHeight + 48, room, UIParent:GetHeight() * 0.6)))
end

-- a setting changed (panel or elsewhere): frames may have new sizes
ns:RegisterCallback("SETTING_CHANGED", EditMode, function()
  if not EditMode.active then return end
  for key in pairs(Movers.list) do Movers:UpdateSize(key) end
  EditMode:UpdateReadout()
  EditMode:UpdateInfo()
end)

--------------------------------------------------------------------------
-- Toolbar position: by default between the top menu row and the buff
-- reminders; dragged elsewhere it stays there (global, all profiles).
--------------------------------------------------------------------------

function EditMode:PlaceToolbar()
  local bar = self.toolbar
  bar:ClearAllPoints()
  local saved = settings().toolbarPos
  if saved then
    bar:SetPoint(saved[1], UIParent, saved[2], saved[3], saved[4])
    return
  end
  local menuBottom = 36 + 28 + 6                         -- Top Strip's menu row (TOP 0, -36)
  local buffsTop = math.floor(UIParent:GetHeight() * 0.13) -- Buff Reminders strip (13% down)
  local h = bar:GetHeight()
  local top = math.max(menuBottom, math.floor((menuBottom + buffsTop - h) / 2))
  bar:SetPoint("TOP", UIParent, "TOP", 0, -top)
end

function EditMode:SaveToolbar()
  local bar = self.toolbar
  local point, _, relPoint, x, y = bar:GetPoint(1)
  if point then settings().toolbarPos = { point, relPoint, math.floor(x + 0.5), math.floor(y + 0.5) } end
end

-- the first mover of a module (or matching a layout tag), to open on Enter
function EditMode:MoverFor(focus, tag)
  local best
  for key, mover in pairs(Movers.list) do
    if not Movers.disabled[key] and mover:IsShown() then
      local ok
      if tag then ok = ns.Settings.LayoutMatches(tag, key)
      elseif type(focus) == "table" and focus.settings then ok = ns.Settings:HasLayout(focus.settings, key) end
      if ok and (not best or key < best.key) then best = mover end
    end
  end
  return best
end
