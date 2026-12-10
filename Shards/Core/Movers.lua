local addonName, ns = ...

-- Mover registry and saved positions. Each registered frame gets a mover
-- (a box shown only in Edit Mode, see Core/EditMode.lua); the real frame is
-- anchored to its mover, so moving the mover moves the frame.
--
-- Positions are stored per profile as { point, relPoint, x, y } relative to
-- UIParent. When saved from Edit Mode the anchor is picked from the screen
-- region the frame sits in (TOPLEFT, BOTTOM, CENTER, ...) so layouts survive
-- resolution and UI scale changes.

local Theme = ns.Theme

-- list: the HUD's movers, shown in Edit Mode. windows: windows you open and
-- close (bags, bank, merchant, mailbox, trainer, quest window...): they
-- keep a saved spot and a default one, are dragged by their own title row
-- any time, and their reset lives on the module's settings page. Edit
-- Mode never shows them.
local Movers = { list = {}, windows = {}, unlocked = false }
ns.Movers = Movers

local function round(v) return math.floor(v + 0.5) end

-- a mover by key, HUD or window
function Movers:Get(key)
  return self.list[key] or self.windows[key]
end

--- Make a frame movable through Edit Mode.
-- key: unique save key; label: shown on the mover;
-- defaultPoint: { point, relPoint, x, y } relative to UIParent.
-- opts.window: a window (see above), not in Edit Mode
function Movers:Register(frame, key, label, defaultPoint, opts)
  assert(not self:Get(key), "Mover already registered: " .. key)

  local mover = CreateFrame("Frame", nil, UIParent, "BackdropTemplate")
  mover:SetFrameStrata("FULLSCREEN_DIALOG")
  mover:SetFrameLevel(10)
  mover:SetSize(frame:GetWidth() > 0 and frame:GetWidth() or 100, frame:GetHeight() > 0 and frame:GetHeight() or 20)
  Theme:ApplyBackdrop(mover)
  mover:EnableMouse(true)
  mover:SetClampedToScreen(true)
  mover:Hide()

  local text = Theme:CreateFontString(mover, 11)
  text:SetPoint("CENTER")
  text:SetText(label or key)
  mover.text = text

  mover.key = key
  mover.label = label or key
  mover.target = frame
  mover.defaultPoint = defaultPoint or { "CENTER", "CENTER", 0, 0 }

  mover:SetScript("OnMouseDown", function(self, button) ns.EditMode:OnMoverMouseDown(self, button) end)
  mover:SetScript("OnMouseUp", function(self, button) ns.EditMode:OnMoverMouseUp(self, button) end)

  self:SetMoverState(mover, "normal")
  mover.window = opts and opts.window and true or nil
  if mover.window then frame.shWindow = true end -- Tips: tooltips in windows open sooner
  if mover.window then self.windows[key] = mover else self.list[key] = mover end
  frame:ClearAllPoints()
  frame:SetPoint("CENTER", mover, "CENTER")
  self:RestorePosition(mover)
  return mover
end

function Movers:SetMoverState(mover, state)
  -- neutral per DESIGN.md: white tint, white ring when selected
  mover.ring = mover.ring or Theme:CreateRing(mover)
  if state == "selected" then
    mover:SetBackdropColor(1, 1, 1, 0.28)
    mover.ring:SetColor("focus", 1)
  else
    mover:SetBackdropColor(1, 1, 1, 0.12)
    mover.ring:SetColor("focus", 0.45)
  end
end

-- Sorted array of movers (stable order for Tab cycling).
function Movers:GetSorted()
  local sorted = {}
  for _, mover in pairs(self.list) do table.insert(sorted, mover) end
  table.sort(sorted, function(a, b) return a.key < b.key end)
  return sorted
end

--------------------------------------------------------------------------
-- Positions
--------------------------------------------------------------------------

-- Saved position for key, or nil when the frame uses its default.
function Movers:GetSavedPosition(key)
  return ns.db.profile.positions[key]
end

-- pos = { point, relPoint, x, y } or nil for default.
function Movers:SetPosition(key, pos)
  local mover = self:Get(key)
  ns.db.profile.positions[key] = pos
  if mover then self:RestorePosition(mover) end
end

-- mover.place(mover, saved), when set, runs first: it sizes the mover and may
-- anchor it itself (return true), e.g. the loot feed riding on top of the
-- chat until it is moved somewhere of its own.
function Movers:RestorePosition(mover)
  local saved = ns.db.profile.positions[mover.key]
  mover:ClearAllPoints()
  if mover.place and mover.place(mover, saved) then return end
  local pos = saved or mover.defaultPoint
  mover:SetPoint(pos[1], UIParent, pos[2], pos[3], pos[4])
end

function Movers:ResetPosition(key)
  self:SetPosition(key, nil)
end

function Movers:RestoreAll()
  for _, mover in pairs(self.list) do self:RestorePosition(mover) end
  for _, mover in pairs(self.windows) do self:RestorePosition(mover) end
end

-- Pick an anchor from the screen region the rect is in (thirds of the screen).
function Movers:ComputeAnchor(left, bottom, w, h)
  local W, H = UIParent:GetWidth(), UIParent:GetHeight()
  local cx, cy = left + w / 2, bottom + h / 2

  -- Horizontally, only frames hugging a screen edge (minimap, chat) anchor
  -- to that edge; everything else is measured from the centre so the HUD
  -- stays together on wide screens.
  local EDGE = math.min(80, W * 0.06)
  local horiz, x
  if left <= EDGE and cx < W / 2 then
    horiz, x = "LEFT", left
  elseif left + w >= W - EDGE and cx > W / 2 then
    horiz, x = "RIGHT", left + w - W
  else
    horiz, x = "", cx - W / 2
  end

  local vert, y
  if cy < H / 3 then
    vert, y = "BOTTOM", bottom
  elseif cy > H * 2 / 3 then
    vert, y = "TOP", bottom + h - H
  else
    vert, y = "", cy - H / 2
  end

  local point = vert .. horiz
  if point == "" then point = "CENTER" end
  return { point, point, round(x), round(y) }
end

-- Anchor the mover where it currently is and store that position.
function Movers:SaveFromRect(mover)
  local w, h = mover:GetSize()
  local pos = self:ComputeAnchor(mover:GetLeft(), mover:GetBottom(), w, h)
  self:SetPosition(mover.key, pos)
  return pos
end

-- A disabled frame's mover is not shown in Edit Mode (e.g. an action bar
-- that is turned off). Safe to call before the mover is registered.
Movers.disabled = {}
function Movers:SetDisabled(key, disabled)
  self.disabled[key] = disabled and true or nil
  local mover = self.list[key]
  if mover and self.unlocked then mover:SetShown(not disabled) end
end

-- Call after the target frame changes size so the mover matches it.
function Movers:UpdateSize(key)
  local mover = self:Get(key)
  if mover then mover:SetSize(mover.target:GetSize()) end
end

ns:RegisterCallback("PROFILE_CHANGED", Movers, function() Movers:RestoreAll() end)
