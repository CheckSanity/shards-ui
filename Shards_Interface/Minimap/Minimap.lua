local ns = Shards -- the core's namespace (this file is part of a load-on-demand pack)

-- Minimap, "M1 · on the edges" (board "A · Top strip & minimap · scenarios"):
-- square, borderless, a soft shadow; Blizzard's ring, buttons and labels off.
--   top       the zone (only when the top strip is off: it shows it there)
--   top-left  the calendar button, an amber envelope when mail waits (hover:
--             who wrote), zZ while resting
--   top-right the tracking icon (click it or right-click the map: the list);
--             a ⋯ button holding other addons' minimap buttons
--   bottom    coordinates (left), clock (right), instance size (centre)
--   zoom      mouse wheel; back to the widest view after 10 s
--   pings     "Thrall pinged" in amber for 3 s
-- Each edge piece can be turned off (settings). Moves with Edit Mode.

local Theme = ns.Theme
local Plain = ns.Compat.Plain
local IsSecret = ns.Compat.IsSecret

-- the game's own coordinate switches (world map): our two Coordinates rows
-- are those settings, so both places always agree. On by default in Shards.
local function cvarIfAny(name) return ns.CVars:Exists(name) and name or nil end
local COORDS_CVAR = cvarIfAny("worldMapShowPlayerCoords")
local CURSOR_CVAR = cvarIfAny("worldMapShowCursorCoords")

local M = ns:NewModule("Minimap", {
  settings = {
    { section = "Size", layout = "minimap" },
    { key = "size", type = "range", label = "Size", preset = true,
      desc = "Width and height of the map. The default comes from the layout preset. Changed in combat, it applies when combat ends.",
      min = 140, max = 300, step = 10, unit = "px" },

    { section = "On the edges", layout = "minimap" },
    { key = "edges", type = "chips", label = "Show",
      desc = "Zone: only while the top strip doesn't show it. Mail: off, the top strip shows waiting mail instead. Coordinates: see Coordinates below.",
      items = {
        { "showZone", "Zone", true }, { "showClock", "Clock", true },
        { "showCalendar", "Calendar", true }, { "showMail", "Mail", true }, { "showTracking", "Tracking", true },
        { "showInstance", "Instance size", true }, { "showPings", "Who pinged", true },
      } },
    { key = "clockNote", type = "note", label = "Clock format",
      desc = "The clock follows the 12 h / 24 h choice of the Top Strip." },

    { section = "Coordinates", pad = "follow" },
    { key = "showCoords", cvar = COORDS_CVAR, type = "toggle", label = "Player coordinates", default = true,
      desc = "Where you stand: on the minimap's bottom edge and on the world map. The same switch as the game's \"Show player coordinates\"." },
    { key = "showCursorCoords", cvar = CURSOR_CVAR, type = "toggle", label = "Cursor coordinates", default = true,
      desc = "Where the mouse points on the world map. The same switch as the game's \"Show cursor coordinates\".",
      show = function() return CURSOR_CVAR ~= nil end },
    { key = "coordDecimals", type = "choice", label = "Minimap decimals", default = 0,
      desc = "\"45, 62\", \"45.3, 62.1\" or \"45.27, 62.08\".",
      options = { { 0, "None" }, { 1, "One" }, { 2, "Two" } },
      enable = function(m) return m:ShowCoords() end },

    { section = "Zoom", pad = "follow" },
    { key = "zoomReset", type = "choice", label = "Zoom back out", default = 10,
      desc = "Wheel over the map to zoom; it goes back to the widest view this long after your last zoom.",
      options = { { 10, "After 10 s" }, { 30, "After 30 s" }, { 0, "Never" } } },

    { section = "Addon buttons" },
    { key = "tray", type = "toggle", label = "Gather in a tray", default = true, reload = true,
      desc = "Other addons' minimap buttons go into one button at the top right that opens a small grid of them. Off: they stay on the map." },
  },
  presets = {
    desktop = { size = 220 },
    handheld = { size = 170 },
  },
})

local POINTS = {
  desktop = { "TOPRIGHT", "TOPRIGHT", -16, -16 },
  handheld = { "TOPRIGHT", "TOPRIGHT", -10, -10 },
}

-- Blizzard's minimap pieces we replace (names differ between clients)
local BLIZZARD = {
  "MinimapBorder", "MinimapBorderTop", "MinimapCompassTexture", "MinimapNorthTag", "MinimapZoomIn",
  "MinimapZoomOut", "MiniMapWorldMapButton", "MinimapZoneTextButton", "GameTimeFrame", "TimeManagerClockButton",
  "MiniMapMailFrame", "MiniMapTracking", "MiniMapTrackingFrame", "MiniMapTrackingButton", "MinimapToggleButton",
  "MinimapBackdrop",
}

local hidden = nil
local function stash(frame)
  if not frame or frame.shardsStashed then return end
  frame.shardsStashed = true
  hidden = hidden or CreateFrame("Frame")
  hidden:Hide()
  pcall(frame.SetParent, frame, hidden)
end

--------------------------------------------------------------------------
-- Building
--------------------------------------------------------------------------

local function label(parent, size)
  local fs = Theme:CreateFontString(parent, size)
  fs:SetShadowOffset(1, -1)
  fs:SetShadowColor(0, 0, 0, 1)
  return fs
end

local function chip(parent)
  local c = CreateFrame("Button", nil, parent)
  c:SetHeight(18)
  c.bg = c:CreateTexture(nil, "BACKGROUND")
  c.bg:SetAllPoints()
  c.bg:SetColorTexture(0.067, 0.067, 0.071, 0.75)
  c.text = label(c, 10)
  c.text:SetPoint("CENTER")
  return c
end

-- coordinates on: the game's setting where the client has it (changed in
-- the game's options, it follows), else our own
function M:ShowCoords()
  if COORDS_CVAR then return ns.CVars:GetBool(COORDS_CVAR) end
  return self.db.showCoords ~= false
end

-- once: Shards' defaults (both on) go to the game's settings; a player
-- coordinates choice made before they were synced is kept. Through the
-- guard: the game's own values come back when this module is off.
function M:SyncCoordsSettings()
  local db = self.db
  if COORDS_CVAR and not db.coordsSynced then
    self:SetCVar(COORDS_CVAR, db.showCoords ~= false and "1" or "0")
    db.showCoords = nil
    db.coordsSynced = true
  end
  if CURSOR_CVAR and not db.cursorCoordsSynced then
    self:SetCVar(CURSOR_CVAR, "1")
    db.cursorCoordsSynced = true
  end
end

function M:Size()
  return (self.db and self.db.size) or 220
end

function M:Build()
  local size = self:Size()
  local holder = CreateFrame("Frame", nil, UIParent)
  holder:SetSize(size, size)
  holder:SetFrameStrata("LOW")
  Theme:CreateShadow(holder, 2)
  self.holder = holder
  local point = POINTS[ns.Input:Layout()] or POINTS.desktop
  ns.Movers:Register(holder, "minimap", "Minimap", point)

  -- the map itself: square, in our holder; Blizzard's cluster goes away
  local map = Minimap
  map:SetParent(holder)
  map:ClearAllPoints()
  map:SetAllPoints(holder)
  map:SetSize(size, size)
  if map.SetMaskTexture then map:SetMaskTexture("Interface\\Buttons\\WHITE8X8") end
  if map.SetArchBlobRingScalar then map:SetArchBlobRingScalar(0) end
  if map.SetQuestBlobRingScalar then map:SetQuestBlobRingScalar(0) end
  for _, name in ipairs(BLIZZARD) do stash(_G[name]) end
  stash(map.ZoomIn); stash(map.ZoomOut); stash(map.ZoomHitArea) -- newer clients' zoom buttons
  if MinimapCluster then
    stash(MinimapCluster)
  end
  -- the queue / battleground eye stays: inside the map, bottom-left
  for _, name in ipairs({ "QueueStatusButton", "MiniMapBattlefieldFrame", "MiniMapLFGFrame" }) do
    local b = _G[name]
    if b then
      pcall(function()
        b:SetParent(holder)
        b:ClearAllPoints()
        b:SetPoint("BOTTOMLEFT", holder, "BOTTOMLEFT", 2, 18)
        b:SetFrameLevel(map:GetFrameLevel() + 6)
      end)
    end
  end
  -- refresh the map's drawing after resizing
  local zoom = map:GetZoom()
  map:SetZoom(zoom > 0 and zoom - 1 or zoom + 1)
  map:SetZoom(zoom)

  -- everything on the edges sits on an overlay above the map
  local o = CreateFrame("Frame", nil, holder)
  o:SetAllPoints()
  o:SetFrameLevel(map:GetFrameLevel() + 5)
  self.overlay = o

  o.zone = label(o, 11)
  o.zone:SetPoint("TOP", 0, -6)
  o.zone:SetWidth(size - 60)
  o.zone:SetWordWrap(false)

  -- calendar: top-left corner (amber when invitations wait)
  o.calendar = CreateFrame("Button", nil, o)
  o.calendar:SetSize(24, 24)
  o.calendar:SetPoint("TOPLEFT", 6, -6)
  o.calendar.bg = o.calendar:CreateTexture(nil, "BACKGROUND")
  o.calendar.bg:SetAllPoints()
  o.calendar.bg:SetColorTexture(0.067, 0.067, 0.071, 0.6)
  o.calendar.icon = o.calendar:CreateTexture(nil, "ARTWORK")
  o.calendar.icon:SetTexture([[Interface\AddOns\Shards\Media\Textures\Chat\mm-calendar]])
  o.calendar.icon:SetSize(16, 16)
  o.calendar.icon:SetPoint("CENTER")
  o.calendar.icon:SetVertexColor(Theme:Color("textSecondary"))
  o.calendar:SetScript("OnClick", function()
    if ToggleCalendar then ToggleCalendar()
    elseif Calendar_Toggle then Calendar_Toggle()
    elseif GameTimeFrame and GameTimeFrame.Click then GameTimeFrame:Click() end
  end)
  o.calendar:SetScript("OnEnter", function()
    o.calendar.icon:SetVertexColor(Theme:Color("text"))
    local invites = C_Calendar and C_Calendar.GetNumPendingInvites and C_Calendar.GetNumPendingInvites() or 0
    ns.Hint:Show(o.calendar, "Calendar", (Plain(invites) or 0) > 0 and (invites .. " invitation(s) waiting") or nil)
  end)
  o.calendar:SetScript("OnLeave", function() self:UpdateCalendar(); ns.Hint:Hide(o.calendar) end)
  o.calendar.available = (ToggleCalendar or Calendar_Toggle or GameTimeFrame) and true or false

  -- mail: an envelope, amber, next to the calendar
  o.mail = CreateFrame("Frame", nil, o)
  o.mail:SetSize(24, 24) -- placed by ApplyEdges (beside the calendar, or in its corner)
  o.mail.bg = o.mail:CreateTexture(nil, "BACKGROUND")
  o.mail.bg:SetAllPoints()
  o.mail.bg:SetColorTexture(0.067, 0.067, 0.071, 0.6)
  o.mail.icon = o.mail:CreateTexture(nil, "ARTWORK")
  o.mail.icon:SetTexture([[Interface\AddOns\Shards\Media\Textures\Chat\mm-mail]])
  o.mail.icon:SetSize(16, 16)
  o.mail.icon:SetPoint("CENTER")
  o.mail.icon:SetVertexColor(Theme:Color("warning"))
  o.mail:EnableMouse(true)
  o.mail:SetScript("OnEnter", function()
    local senders = { GetLatestThreeSenders and GetLatestThreeSenders() }
    ns.Hint:Show(o.mail, "Mail waiting", #senders > 0 and table.concat(senders, ", ") or nil)
  end)
  o.mail:SetScript("OnLeave", function() ns.Hint:Hide(o.mail) end)

  o.rest = label(o, 9)
  o.rest:SetPoint("TOPLEFT", o.calendar, "BOTTOMLEFT", 2, -3)
  o.rest:SetText("zZ")
  o.rest:SetTextColor(Theme:Color("plateCast"))

  -- tracking: just its icon (a little larger); hover for its name
  o.track = CreateFrame("Button", nil, o)
  o.track:SetSize(26, 26)
  o.track:SetPoint("TOPRIGHT", -6, -6)
  o.track.bg = o.track:CreateTexture(nil, "BACKGROUND")
  o.track.bg:SetAllPoints()
  o.track.bg:SetColorTexture(0.067, 0.067, 0.071, 0.6)
  o.track.icon = o.track:CreateTexture(nil, "ARTWORK")
  o.track.icon:SetSize(22, 22)
  o.track.icon:SetPoint("CENTER")
  o.track.icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
  o.track:SetScript("OnClick", function() self:ToggleTracking(o.track) end)
  o.track:SetScript("OnEnter", function()
    ns.Hint:Show(o.track, self.trackingName or "Tracking", "Click to choose")
  end)
  o.track:SetScript("OnLeave", function() ns.Hint:Hide(o.track) end)

  o.coords = label(o, 10)
  o.coords:SetPoint("BOTTOMLEFT", 8, 6)
  o.clock = label(o, 10)
  o.clock:SetPoint("BOTTOMRIGHT", -8, 6)
  o.instance = chip(o)
  o.instance:SetPoint("BOTTOM", 0, 4)
  o.instance:EnableMouse(false)

  o.ping = label(o, 10)
  o.ping:SetPoint("BOTTOM", 0, 26)
  o.ping:SetTextColor(Theme:Color("warning"))
  o.ping:SetAlpha(0)

  -- zoom: the mouse wheel
  map:EnableMouseWheel(true)
  map:SetScript("OnMouseWheel", function(_, delta) self:Zoom(delta) end)

  -- right-click the map: tracking
  map:HookScript("OnMouseUp", function(_, button)
    if button == "RightButton" then self:ToggleTracking(o.track) end
  end)

  o:SetScript("OnUpdate", function(_, elapsed) self:Tick(elapsed) end)
end

--------------------------------------------------------------------------
-- Other addons' minimap buttons: gathered under one ⋯ button. Click it for
-- a small grid of them; they stay out of sight otherwise.
--------------------------------------------------------------------------

local OURS = {}

-- an addon's minimap button: a named button that isn't Blizzard's
local BLIZZARD_PREFIX = { "^Minimap", "^MiniMap", "^GameTime", "^TimeManager", "^QueueStatus", "^Calendar" }

function M:IsAddonButton(child)
  if not child or OURS[child] or child == self.overlay or child == self.holder or child.shardsStashed then return false end
  if not child.IsObjectType or not child:IsObjectType("Button") then return false end
  local name = child:GetName()
  if not name then return false end -- unnamed children are Blizzard's own pieces
  for _, p in ipairs(BLIZZARD_PREFIX) do if name:find(p) then return false end end
  -- only real minimap buttons: LibDBIcon's (most addons), or named as one.
  -- Map pins (quest markers, gathering nodes...) are named buttons too, so
  -- anything else stays on the map.
  if name:find("^LibDBIcon10_") then return true end
  local lower = name:lower()
  return (lower:find("minimapbutton") or lower:find("minimap_button") or lower:find("minimapicon")
    or lower:find("minimap_icon") or lower:find("%wminimap$")) and true or false -- "PickyMinimap"
end

-- round-minimap art off (the ring and the dark disc behind), the icon
-- centred: it then sits square in our cell
local ROUND_ART = { [136430] = true, [136467] = true }
local function squareUp(b)
  if b.shardsSquared then return end
  b.shardsSquared = true
  local icon = b.icon
  -- LibDBIcon names its round art: hide it directly
  if b.border then b.border:SetAlpha(0) end
  if b.background then b.background:SetAlpha(0) end
  for _, region in ipairs({ b:GetRegions() }) do
    if region:IsObjectType("Texture") then
      local tex = region:GetTexture()
      local path = type(tex) == "string" and tex:lower() or ""
      if ROUND_ART[tex] or path:find("trackingborder") or path:find("minimap%-background") or path:find("minimap\\ui%-minimap%-background") then
        region:SetAlpha(0)
      elseif not icon and region:GetDrawLayer() == "ARTWORK" then
        icon = region
      end
    end
  end
  b:SetSize(28, 28)
  if icon then
    icon:ClearAllPoints()
    icon:SetPoint("CENTER")
    icon:SetSize(20, 20)
  end
end

function M:CollectButtons()
  if not self.tray then return end -- the tray is off: buttons stay on the map
  self.trayButtons = self.trayButtons or {}
  local seen = {}
  for _, b in ipairs(self.trayButtons) do seen[b] = true end
  -- candidates: LibDBIcon's own list, then the map's children
  local candidates = {}
  local ldbi = LibStub and LibStub("LibDBIcon-1.0", true)
  if ldbi and ldbi.objects then
    for _, button in pairs(ldbi.objects) do table.insert(candidates, button) end
  end
  for _, parent in ipairs({ Minimap, MinimapCluster, MinimapBackdrop, self.holder }) do
    if parent and parent.GetChildren then
      for _, child in ipairs({ parent:GetChildren() }) do table.insert(candidates, child) end
    end
  end
  do
    do
      for _, child in ipairs(candidates) do
        -- hidden ones (an addon set to hide its button) stay out
        if not seen[child] and child:IsShown() and self:IsAddonButton(child) then
          seen[child] = true
          table.insert(self.trayButtons, child)
          child:SetParent(self.tray)
          pcall(squareUp, child)
          -- LibDBIcon fades its buttons out when the mouse leaves the map
          -- (on the way to this tray): in the tray they stay fully shown
          if child.fadeOut and child.fadeOut.HookScript then
            child.fadeOut:HookScript("OnPlay", function(anim) anim:Stop(); child:SetAlpha(1) end)
          end
          hooksecurefunc(child, "SetAlpha", function(btn, a)
            if a < 1 and not btn.shardsAlpha then
              btn.shardsAlpha = true
              btn:SetAlpha(1)
              btn.shardsAlpha = nil
            end
          end)
          child:SetAlpha(1)
          -- the addon may move it back onto the map: keep it in the grid
          hooksecurefunc(child, "SetPoint", function()
            if not self.placingTray then self:LayoutTray() end
          end)
        end
      end
    end
  end
  self.overlay.more:SetShown(#self.trayButtons > 0)
  self:LayoutTray()
end

-- /shards minimap buttons: what's in the tray, and the other named things
-- on the map that were left alone (to spot a button the rules miss)
function M:ReportButtons()
  if not self.tray then ns:Print("Minimap tray is off (Minimap settings).") return end
  self:CollectButtons()
  local inTray = {}
  for _, b in ipairs(self.trayButtons or {}) do table.insert(inTray, b:GetName() or "?") end
  ns:Printf("Minimap tray (%d): %s", #inTray, #inTray > 0 and table.concat(inTray, ", ") or "none")
  local left = {}
  for _, child in ipairs({ Minimap:GetChildren() }) do
    local name = child:GetName()
    if name and not OURS[child] and #left < 20 then table.insert(left, name) end
  end
  ns:Printf("Left on the map: %s", #left > 0 and table.concat(left, ", ") or "nothing named")
end

function M:LayoutTray()
  local tray, list = self.tray, self.trayButtons or {}
  if not tray then return end
  self.placingTray = true
  local COLS, CELL, GAP = 4, 32, 4
  tray.cells = tray.cells or {}
  for i, b in ipairs(list) do
    local col, row = (i - 1) % COLS, math.floor((i - 1) / COLS)
    local x, y = 6 + col * (CELL + GAP), -6 - row * (CELL + GAP)
    -- a square cell behind each, the button centred on it
    local cell = tray.cells[i]
    if not cell then
      cell = tray:CreateTexture(nil, "BACKGROUND", nil, 1)
      cell:SetColorTexture(Theme:Color("raised"))
      tray.cells[i] = cell
    end
    cell:ClearAllPoints()
    cell:SetPoint("TOPLEFT", tray, "TOPLEFT", x, y)
    cell:SetSize(CELL, CELL)
    cell:Show()
    b:ClearAllPoints()
    b:SetPoint("CENTER", cell, "CENTER")
    -- LibDBIcon locks its buttons' layer (below our tray's background):
    -- unlock it so they draw on top
    if b.SetFixedFrameStrata then b:SetFixedFrameStrata(false) end
    if b.SetFixedFrameLevel then b:SetFixedFrameLevel(false) end
    b:SetFrameStrata("DIALOG")
    b:SetFrameLevel(tray:GetFrameLevel() + 5)
    if b.SetFixedFrameStrata then b:SetFixedFrameStrata(true) end
    if b.SetFixedFrameLevel then b:SetFixedFrameLevel(true) end
  end
  for i = #list + 1, #tray.cells do tray.cells[i]:Hide() end
  self.placingTray = false
  local cols = math.min(math.max(#list, 1), COLS)
  local rows = math.max(1, math.ceil(#list / COLS))
  tray:SetSize(12 + cols * CELL + (cols - 1) * GAP, 12 + rows * CELL + (rows - 1) * GAP)
end

function M:BuildTray()
  local o = self.overlay
  local more = CreateFrame("Button", nil, o)
  more:SetSize(26, 26) -- placed by ApplyEdges (beside tracking, or in its corner)
  more.bg = more:CreateTexture(nil, "BACKGROUND")
  more.bg:SetAllPoints()
  more.bg:SetColorTexture(0.067, 0.067, 0.071, 0.6)
  more.icon = more:CreateTexture(nil, "ARTWORK")
  more.icon:SetTexture([[Interface\AddOns\Shards\Media\Textures\Chat\mm-more]])
  more.icon:SetSize(16, 16)
  more.icon:SetPoint("CENTER")
  more.icon:SetVertexColor(Theme:Color("textSecondary"))
  more:SetScript("OnEnter", function()
    more.icon:SetVertexColor(Theme:Color("text"))
    ns.Hint:Show(more, "Addon buttons")
  end)
  more:SetScript("OnLeave", function()
    more.icon:SetVertexColor(Theme:Color("textSecondary"))
    ns.Hint:Hide(more)
  end)
  more:Hide()
  o.more = more

  local tray = CreateFrame("Frame", nil, UIParent, "BackdropTemplate")
  tray:SetFrameStrata("DIALOG")
  tray:SetClampedToScreen(true)
  tray:EnableMouse(true)
  Theme:ApplyBackdrop(tray, "panel")
  Theme:CreateShadow(tray, 2)
  tray:SetPoint("TOPRIGHT", self.holder, "BOTTOMRIGHT", 0, -6)
  tray:Hide()
  tray:SetScript("OnShow", function() pcall(tray.RegisterEvent, tray, "GLOBAL_MOUSE_DOWN") end)
  tray:SetScript("OnHide", function() tray:UnregisterAllEvents() end)
  tray:SetScript("OnEvent", function()
    if not tray:IsMouseOver() and not more:IsMouseOver() then tray:Hide() end
  end)
  self.tray = tray
  OURS[more] = true
  OURS[o.track] = true
  OURS[o.mail] = true
  OURS[o.calendar] = true
  more:SetScript("OnClick", function()
    if tray:IsShown() then tray:Hide() return end
    self:CollectButtons()
    tray:Show()
    -- many addon buttons fade themselves out until the minimap is hovered:
    -- inside the tray they're always fully shown
    for _, b in ipairs(self.trayButtons or {}) do
      if b.fadeOut and b.fadeOut.Stop then b.fadeOut:Stop() end
      b:SetAlpha(1)
      b:Show()
    end
  end)
end

--------------------------------------------------------------------------
-- Zone, mail, rest, instance
--------------------------------------------------------------------------

local ZONE_COLOR = {
  sanctuary = "plateFriendlyName", friendly = "plateFriendlyName",
  contested = "plateHostileName", hostile = "danger", combat = "danger", arena = "danger",
}

function M:UpdateZone()
  local o = self.overlay
  local text = GetMinimapZoneText and GetMinimapZoneText() or GetZoneText()
  -- the top strip shows it, centre screen (unless its zone name is off)
  local stripShows = ns:IsModuleActive("Strip") and ns.Database:ModuleSetting("Strip", "showZone", true)
  o.zone:SetShown(self.db.showZone ~= false and not stripShows)
  o.zone:SetText(text or "")
  local pvp = Plain((C_PvP.GetZonePVPInfo()))
  o.zone:SetTextColor(Theme:Color(ZONE_COLOR[pvp or ""] or "text"))

  local inInstance, kind = IsInInstance()
  if self.db.showInstance ~= false and inInstance and kind ~= "none" and ns.Compat.hasDifficulties then
    local _, _, _, difficultyName, maxPlayers = GetInstanceInfo()
    local size = Plain(maxPlayers)
    o.instance.text:SetText((size and size > 0 and (size .. " · ") or "") .. (difficultyName ~= "" and difficultyName or kind))
    o.instance:SetWidth(o.instance.text:GetStringWidth() + 14)
    o.instance:Show()
  else
    o.instance:Hide()
  end
end

function M:UpdateCalendar()
  local c = self.overlay and self.overlay.calendar
  if not c then return end
  local invites = C_Calendar and C_Calendar.GetNumPendingInvites and Plain(C_Calendar.GetNumPendingInvites()) or 0
  c.icon:SetVertexColor(Theme:Color((invites or 0) > 0 and "warning" or "textSecondary"))
end

function M:UpdateMail()
  self.overlay.mail:SetShown(self.db.showMail ~= false and HasNewMail and HasNewMail() and true or false)
end

-- which edge pieces show, and where the corner buttons sit (a hidden
-- calendar / tracking leaves its corner to its neighbour)
function M:ApplyEdges()
  local o = self.overlay
  local db = self.db
  o.calendar:SetShown(o.calendar.available and db.showCalendar ~= false)
  o.mail:ClearAllPoints()
  if o.calendar:IsShown() then
    o.mail:SetPoint("LEFT", o.calendar, "RIGHT", 4, 0)
  else
    o.mail:SetPoint("TOPLEFT", 6, -6)
  end
  if o.more then
    o.more:ClearAllPoints()
    if db.showTracking ~= false then
      o.more:SetPoint("RIGHT", o.track, "LEFT", -4, 0)
    else
      o.more:SetPoint("TOPRIGHT", -6, -6)
    end
  end
  if not self:ShowCoords() then o.coords:SetText("") end
  if db.showClock == false then o.clock:SetText("") end
  if db.showPings == false then o.ping:SetAlpha(0); o.ping.born = nil end
  self:UpdateZone()
  self:UpdateMail()
  self:UpdateTracking()
end

function M:UpdateRest()
  self.overlay.rest:SetShown(Plain(IsResting()) and true or false)
end

--------------------------------------------------------------------------
-- Tracking
--------------------------------------------------------------------------

-- Tracking types the modern engine reports but Classic-era content doesn't have
-- (no warband bank, barbers, transmog, item upgrades, digsites, quest POIs...).
-- Names from Enum.MinimapTrackingFilter, matched on the entry's filterID, not its
-- (localised) name. Spell tracking (Find Minerals, Track Beasts) is always kept.
local RETAIL_ONLY_TRACKING = {
  "AccountBanker", "Barber", "ItemUpgrade", "Transmogrifier", "AccountCompletedQuests",
  "POI", "QuestPOIs", "Digsites",
}

local hiddenTracking -- filterID -> true, built once
local function trackingHidden(index)
  if ns.Compat.isRetail or not (C_Minimap and C_Minimap.GetTrackingFilter) then return false end
  if not hiddenTracking then
    hiddenTracking = {}
    local enum = Enum and Enum.MinimapTrackingFilter
    if enum then
      for _, key in ipairs(RETAIL_ONLY_TRACKING) do
        if enum[key] then hiddenTracking[enum[key]] = true end
      end
      if not ns.Compat.hasFocus and enum.Focus then hiddenTracking[enum.Focus] = true end
    end
  end
  local ok, filter = pcall(C_Minimap.GetTrackingFilter, index)
  local id = ok and type(filter) == "table" and Plain(filter.filterID)
  return id and hiddenTracking[id] or false
end

-- every tracking option this client supports: { index, name, texture, active }
function M:TrackingList()
  local list = {}
  for i = 1, C_Minimap.GetNumTrackingTypes() do
    local info = C_Minimap.GetTrackingInfo(i)
    if info and not IsSecret(info.name) and not trackingHidden(i) then
      table.insert(list, { index = i, name = info.name, texture = info.texture, active = info.active and true or false })
    end
  end
  return list
end

function M:UpdateTracking()
  local chipF = self.overlay.track
  if self.db.showTracking == false then chipF:Hide() return end
  local list = self:TrackingList()
  local current
  for _, t in ipairs(list) do if t.active then current = t break end end
  if #list == 0 then chipF:Hide() return end
  chipF.icon:SetTexture(current and current.texture or 136025)
  self.trackingName = current and current.name or "Tracking"
  chipF:SetAlpha(current and 1 or 0.6)
  chipF:Show()
end

function M:SetTracking(index, on)
  C_Minimap.SetTracking(index, on)
end

-- tracking choices in the shared menu (Kit:Menu)
function M:ToggleTracking(owner)
  local list = self:TrackingList()
  if #list == 0 then return end
  local items = { { text = TRACKING or "Tracking", isTitle = true } }
  for _, t in ipairs(list) do
    table.insert(items, {
      text = t.name, icon = t.texture, checked = t.active,
      func = function() self:SetTracking(t.index, not t.active) end,
    })
  end
  ns.Kit:Menu(owner, items, { anchor = "TOPRIGHT", relPoint = "BOTTOMRIGHT", y = -4, width = 200 })
end

--------------------------------------------------------------------------
-- Zoom, coordinates, clock, pings
--------------------------------------------------------------------------

function M:Zoom(delta)
  local map = Minimap
  local levels = map:GetZoomLevels()
  local z = math.max(0, math.min(levels - 1, map:GetZoom() + delta))
  map:SetZoom(z)
  self.zoomedAt = GetTime()
end

-- 12 / 24 h as chosen on the Top Strip's page (shared, whether or not the
-- strip is on): "14:05" or "2:05 PM"
local function clockText()
  if ns.Database:ModuleSetting("Strip", "clock24", true) ~= false then return date("%H:%M") end
  return (tonumber(date("%I")) or 12) .. date(":%M %p")
end

function M:Tick(elapsed)
  local o = self.overlay
  self.acc = (self.acc or 0) + elapsed
  -- ping label
  if o.ping.born then
    local age = GetTime() - o.ping.born
    if age > 3 then o.ping:SetAlpha(0); o.ping.born = nil elseif age > 2.4 then o.ping:SetAlpha((3 - age) / 0.6) end
  end
  if self.acc < 0.2 then return end
  self.acc = 0
  -- back to the widest view a while after zooming
  local back = self.db.zoomReset or 10 -- seconds; 0: never
  if back > 0 and self.zoomedAt and GetTime() - self.zoomedAt > back and Minimap:GetZoom() > 0 then
    Minimap:SetZoom(0)
    self.zoomedAt = nil
  end
  -- coordinates (read every tick: the game's options may switch them)
  if self:ShowCoords() then
    local mapID = C_Map and C_Map.GetBestMapForUnit and C_Map.GetBestMapForUnit("player")
    local pos = mapID and C_Map.GetPlayerMapPosition(mapID, "player")
    local x, y
    if pos then x, y = pos:GetXY() end
    x, y = Plain(x), Plain(y)
    if x and y and (x > 0 or y > 0) then
      local d = self.db.coordDecimals or 0
      local fmt = d > 0 and ("%." .. d .. "f, %." .. d .. "f") or "%d, %d"
      o.coords:SetText(fmt:format(x * 100, y * 100))
    else
      o.coords:SetText("")
    end
  else
    o.coords:SetText("")
  end
  o.clock:SetText(self.db.showClock ~= false and clockText() or "")
end

function M:OnPing(unit)
  if self.db.showPings == false then return end
  if not unit or IsSecret(unit) or Plain(UnitIsUnit(unit, "player")) then return end
  local name = UnitName(unit)
  if not name or IsSecret(name) then return end
  local o = self.overlay
  o.ping:SetText(name .. " pinged")
  o.ping.born = GetTime()
  o.ping:SetAlpha(1)
end

--------------------------------------------------------------------------
-- Enable, settings
--------------------------------------------------------------------------

function M:Setup()
  self:SyncCoordsSettings()
  self:Build()
  if self.db.tray ~= false then
    self:BuildTray()
    -- addons add their buttons as they load: gather now and again shortly after
    self:CollectButtons()
    C_Timer.After(3, function() ns:SafeCall("Minimap:tray", self.CollectButtons, self) end)
    C_Timer.After(10, function() ns:SafeCall("Minimap:tray", self.CollectButtons, self) end)
  end
  self:ApplyEdges() -- zone, mail, tracking too
  self:UpdateRest()
  self:UpdateCalendar()
  local ev = CreateFrame("Frame")
  for _, e in ipairs({ "ZONE_CHANGED", "ZONE_CHANGED_INDOORS", "ZONE_CHANGED_NEW_AREA", "PLAYER_ENTERING_WORLD",
    "UPDATE_PENDING_MAIL", "MAIL_CLOSED", "PLAYER_UPDATE_RESTING", "MINIMAP_UPDATE_TRACKING", "MINIMAP_PING",
    "PLAYER_DIFFICULTY_CHANGED", "CALENDAR_UPDATE_PENDING_INVITES" }) do
    pcall(ev.RegisterEvent, ev, e)
  end
  ev:SetScript("OnEvent", function(_, event, ...)
    if event == "UPDATE_PENDING_MAIL" or event == "MAIL_CLOSED" then ns:SafeCall("Minimap:mail", self.UpdateMail, self)
    elseif event == "PLAYER_UPDATE_RESTING" then ns:SafeCall("Minimap:rest", self.UpdateRest, self)
    elseif event == "MINIMAP_UPDATE_TRACKING" then ns:SafeCall("Minimap:track", self.UpdateTracking, self)
    elseif event == "MINIMAP_PING" then ns:SafeCall("Minimap:ping", self.OnPing, self, ...)
    elseif event == "CALENDAR_UPDATE_PENDING_INVITES" then ns:SafeCall("Minimap:calendar", self.UpdateCalendar, self)
    else
      ns:SafeCall("Minimap:zone", self.UpdateZone, self)
      if event == "PLAYER_ENTERING_WORLD" then
        ns:SafeCall("Minimap:mail", self.UpdateMail, self)
        ns:SafeCall("Minimap:track", self.UpdateTracking, self)
      end
    end
  end)
end

function M:OnEnable()
  -- the minimap is a protected area in combat on some clients: set up outside it
  if InCombatLockdown() then
    ns:RunAfterCombat(function() ns:SafeCall("Minimap:setup", self.Setup, self) end)
  else
    ns:SafeCall("Minimap:setup", self.Setup, self)
  end
end

-- a new size: now, or when combat ends (once, with the latest value)
function M:ApplySize()
  if self.sizeQueued then return end
  self.sizeQueued = true
  ns:RunAfterCombat(function()
    self.sizeQueued = nil
    if not self.holder then return end
    local v = self:Size()
    self.holder:SetSize(v, v)
    Minimap:SetSize(v, v)
    ns.Movers:UpdateSize("minimap")
    self.overlay.zone:SetWidth(v - 60)
    -- redraw the map at its new size
    local z = Minimap:GetZoom()
    Minimap:SetZoom(z > 0 and z - 1 or z + 1)
    Minimap:SetZoom(z)
  end)
end

function M:OnSettingChanged(key)
  if not self.overlay then return end -- set up after combat: it reads the settings then
  if key == "size" then
    self:ApplySize()
  elseif key ~= "zoomReset" and key ~= "coordDecimals" then -- those two are read every tick
    self:ApplyEdges()
    -- mail off here: the top strip shows it
    local strip = ns:GetModule("Strip")
    if key == "showMail" and strip and strip.enabled and strip.frame then strip:UpdateStatus() end
  end
end
