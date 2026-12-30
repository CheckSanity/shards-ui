local ns = Shards -- the core's namespace (this file is part of a load-on-demand pack)

-- World Map (board "Shards · World map & quest log · design", direction A):
-- Blizzard's map canvas with our window around it and our quest panel beside
-- it (QuestPanel.lua).
--   canvas    Blizzard's, untouched: pins, quest areas, flight paths, group,
--             and other addons' pins (Questie, HandyNotes) keep working.
--             Questie found that changing the map from addon code taints it
--             for the session and blocks pins in combat, so nothing here
--             calls the map: no SetMapID, no resizing, no data providers. We
--             dress Blizzard's own pieces and re-anchor them, that's all.
--   window    art off, our panel; a title row (title, full screen / window,
--             close); under it the zone path (Blizzard's nav bar as plain
--             text with › between, a chevron where a zone list opens)
--   overlays  pin filters and the map pin as square buttons on the map,
--             the floor picker as a kit dropdown, the side panel toggle as a
--             chevron, the game's own coordinates on a dark chip
--   settings  coordinates (yours, the cursor's) and the fade while moving
--             are the game's own (CVars); /way x y puts the game's map pin
--             there and points the arrow at it

local Theme, Kit, Skin = ns.Theme, ns.Kit, ns.Skin
local Plain = ns.Compat.Plain
local hide = Skin.Hide

local M = ns:NewModule("WorldMap", {
  settings = {
    { section = "Map", pad = "follow" },
    { cvar = "worldMapShowPlayerCoords", type = "toggle", label = "Your coordinates",
      desc = "Where you stand, on a small chip at the bottom of the map." },
    { cvar = "worldMapShowCursorCoords", type = "toggle", label = "Cursor coordinates",
      desc = "Where the mouse points, while it is over the map." },
    { cvar = "mapFade", type = "toggle", label = "Fade while moving",
      desc = "The map turns see-through while you run, and comes back when you point at it." },
    { key = "way", type = "toggle", label = "/way command", default = true, reload = true,
      desc = "Type /way 45 62 to put the game's map pin at those coordinates in your zone; the arrow points to it. Left to another addon (TomTom) when it has /way." },

    { section = "Quest panel", pad = "follow", desc = "The list beside the map." },
    { key = "sort", type = "choice", label = "Sort", default = "zone",
      desc = "Zone: a title over each zone, yours first. Level: one list, lowest level first.",
      options = { { "zone", "Zone" }, { "level", "Level" } } },
    { key = "readyFirst", type = "toggle", label = "Ready first", default = true,
      desc = "Quests to turn in sit in their own group at the top, with who to talk to." },
    { key = "levels", type = "toggle", label = "Quest levels", default = true,
      desc = "Each quest's level before its name, in the game's difficulty colour." },
  },
  defaults = {
    coordsOnce = false,  -- coordinates switched on the first time the module ran
    collapsed = {},      -- [zone header] = true
  },
})

local TITLE_H = Skin.TITLE_H
M.TITLE_H = TITLE_H

--------------------------------------------------------------------------
-- The window
--------------------------------------------------------------------------

local function dressWindow(wm)
  local border = wm.BorderFrame
  if border then
    Skin:Strip(border)
    for _, key in ipairs({ "NineSlice", "PortraitContainer", "portrait", "TopTileStreaks", "Bg" }) do hide(border[key]) end
    -- the help plate button ("?" on the portrait): no portrait, no button
    if border.Tutorial then
      border.Tutorial:SetAlpha(0)
      border.Tutorial:EnableMouse(false)
    end
    local title = border.TitleContainer and border.TitleContainer.TitleText
    if title then
      Skin:Text(title, "plain") -- addons write the cursor's place here
      title:SetJustifyH("LEFT")
      Skin:Pin(title, { "LEFT", wm, "TOPLEFT", 14, -TITLE_H / 2 })
    end
  end
  Skin:Strip(wm)
  hide(wm.NineSlice)
  if not wm.skinPanel then
    -- our panel behind everything (the canvas included)
    local panel = CreateFrame("Frame", nil, wm, "BackdropTemplate")
    panel:SetAllPoints()
    panel:SetFrameLevel(math.max(0, wm:GetFrameLevel() - 1))
    Kit:Panel(panel)
    wm.skinPanel = panel
    local line = Kit:Divider(panel)
    line:SetPoint("TOPLEFT", 0, -TITLE_H)
    line:SetPoint("TOPRIGHT", 0, -TITLE_H)
  end
  local close = (border and border.CloseButton) or _G.WorldMapFrameCloseButton
  if close then
    Skin:Close(close)
    local inset = (TITLE_H - 24) / 2
    Skin:Pin(close, { "TOPRIGHT", wm, "TOPRIGHT", -inset, -inset })
  end
  -- full screen / window: the close button's style, just left of it
  local mm = border and border.MaximizeMinimizeFrame
  if mm then
    Skin:Strip(mm)
    for key, icon in pairs({ MaximizeButton = "maximize", MinimizeButton = "minimize" }) do
      local b = mm[key]
      if b then
        Skin:Square(b, icon)
        Skin:Pin(b, { "CENTER", mm, "CENTER", 0, 0 })
      end
    end
    if close then Skin:Pin(mm, { "RIGHT", close, "LEFT", -2, 0 }) end
  end
end

--------------------------------------------------------------------------
-- The zone path (Blizzard's nav bar)
--------------------------------------------------------------------------

local function noArt(b)
  if not b then return end
  Skin:Strip(b)
  for _, getter in ipairs({ "GetNormalTexture", "GetPushedTexture", "GetHighlightTexture", "GetDisabledTexture" }) do
    local t = b[getter] and b[getter](b)
    if t then t:SetAlpha(0) end
  end
end

local NAV_GAP, NAV_PAD = 16, 6

local function dressNavButton(b)
  if b.shNav then return end
  b.shNav = true
  noArt(b)
  b.shBg = b:CreateTexture(nil, "BACKGROUND", nil, 1)
  b.shBg:SetPoint("TOPLEFT", 0, -3)
  b.shBg:SetPoint("BOTTOMRIGHT", 0, 3)
  Theme:Paint(b.shBg, function(t) t:SetColorTexture(Theme:Color("raised")) end)
  b.shBg:Hide()
  b:HookScript("OnEnter", function(s) if s:IsEnabled() then s.shBg:Show() end end)
  b:HookScript("OnLeave", function(s) s.shBg:Hide() end)
  local text = b.text
  if text then
    text:SetFont(Theme:Font("semibold"), Theme:TextSize(13), "")
    text:SetShadowOffset(0, 0)
  end
  -- before every zone but the first: a quiet ›, centred in the gap
  b.shSep = Theme:CreateFontString(b, 13, "OVERLAY", nil, "semibold")
  b.shSep:SetPoint("CENTER", b, "LEFT", -NAV_GAP / 2, 0)
  b.shSep:SetText("›")
  -- the zone list: Blizzard's dropdown, drawn as our chevron
  local arrow = b.MenuArrowButton
  if arrow then
    noArt(arrow)
    if arrow.Art then
      arrow.Art:SetTexture(Kit.ICONS .. "chevron")
      arrow.Art:SetTexCoord(0, 1, 0, 1)
      arrow.Art:SetSize(10, 10)
      Theme:Paint(arrow.Art, function(t) t:SetVertexColor(Theme:Color("textSecondary")) end)
    end
    -- Blizzard lights its square art on hover: kept off
    arrow:HookScript("OnEnter", function(s)
      if s.NormalTexture then s.NormalTexture:SetAlpha(0) end
      if s.PushedTexture then s.PushedTexture:SetAlpha(0) end
    end)
  end
end

-- Blizzard lays the path out for its art (buttons overlap, room for its
-- arrow tiles): ours is laid out here instead, each zone sized to its text
-- (and the chevron), a fixed gap with the › in it
local function paintNav(nav)
  local list = nav.navList or {}
  local prev
  for i, b in ipairs(list) do
    dressNavButton(b)
    local last = i == #list
    local text = b.text
    local w = 40
    if text then
      text:SetTextColor(Theme:Color(last and "text" or "textSecondary"))
      Skin:Pin(text, { "LEFT", b, "LEFT", NAV_PAD, 0 })
      w = (Plain(text:GetStringWidth()) or 40) + NAV_PAD * 2
    end
    local arrow = b.MenuArrowButton
    if arrow and arrow:IsShown() then
      arrow:SetSize(18, 22)
      if text then Skin:Pin(arrow, { "LEFT", text, "RIGHT", 2, 0 }) end
      w = w + 18
    end
    b:SetWidth(math.floor(w + 0.5))
    if prev then Skin:Pin(b, { "LEFT", prev, "RIGHT", NAV_GAP, 0 })
    else Skin:Pin(b, { "LEFT", nav, "LEFT", 0, 0 }) end
    b.shSep:SetTextColor(Theme:Color("textMuted"))
    b.shSep:SetShown(prev ~= nil)
    prev = b
  end
  if nav.overflowButton then noArt(nav.overflowButton) end
end

M.filterRoom = 44

local function dressNav(wm)
  local nav = wm.NavBar
  if not nav then return end
  noArt(nav)
  if nav.overlay then noArt(nav.overlay) end
  -- under the title row, across the map's width
  if wm.TitleCanvasSpacerFrame then
    -- room at its end for the pin filters (this client puts them in the path's row)
    local filters = wm.WorldMapTrackingOptionsButton
    local room = filters and M.filterRoom or 8
    Skin:Pin(nav, { "TOPLEFT", wm, "TOPLEFT", 8, -(TITLE_H + 2) },
      { "BOTTOMRIGHT", wm.TitleCanvasSpacerFrame, "BOTTOMRIGHT", -room, 3 })
    if filters then Skin:Pin(filters, { "LEFT", nav, "RIGHT", room - 36, 0 }) end
  end
  paintNav(nav)
  if NavBar_AddButton then
    hooksecurefunc("NavBar_AddButton", function(self)
      if self == nav then ns:SafeCall("WorldMap:nav", paintNav, nav) end
    end)
  end
  if nav.Refresh then
    hooksecurefunc(nav, "Refresh", function(self) ns:SafeCall("WorldMap:nav", paintNav, self) end)
  end
end

--------------------------------------------------------------------------
-- Overlays on the canvas
--------------------------------------------------------------------------

-- a square button on the map: raised at rest, so it reads on any map art
local function mapSquare(b, icon)
  if not b then return end
  b.kitRaised = true
  Kit:DressSquare(b, icon)
  b:SetSize(28, 28)
end

local function dressSidePanelToggle(f)
  -- open: the panel comes in from the right (chevron points left); close: it goes
  for key, angle in pairs({ OpenButton = -math.pi / 2, CloseButton = math.pi / 2 }) do
    local b = f[key]
    if b then
      mapSquare(b, "chevron")
      if b.icon then b.icon:SetRotation(angle) end
    end
  end
end

local function dressCoords(f)
  if f.shBg then return end
  f.shBg = f:CreateTexture(nil, "BACKGROUND", nil, -1)
  f.shBg:SetPoint("TOPLEFT", -8, 4)
  f.shBg:SetPoint("BOTTOMRIGHT", 8, -2)
  Theme:Paint(f.shBg, function(t)
    local r, g, b = Theme:Color("void")
    t:SetColorTexture(r, g, b, 0.82)
  end)
  for _, key in ipairs({ "PlayerCoords", "CursorCoords", "CrosshairCoords" }) do
    local c = f[key]
    if c and c.Label then Skin:Text(c.Label, "label", 11) end
  end
end

local function dressOverlays(wm)
  for _, f in ipairs(wm.overlayFrames or {}) do
    if f == wm.NavBar then
      -- dressNav
    elseif f == wm.WorldMapTrackingOptionsButton then
      mapSquare(f, "eye")
      if f.FilterCounter then f.FilterCounter:SetAlpha(0) end
      -- "back to default filters", shown while a filter is changed: it reads as
      -- a stray close button, and the list has every filter anyway
      ns:MutePart(f.ResetButton)
    elseif f == wm.WorldMapTrackingPinButton then
      mapSquare(f, "pin")
    elseif f == wm.SidePanelToggle then
      dressSidePanelToggle(f)
    elseif f.PlayerCoords then
      dressCoords(f)
    elseif f.Text or f.Arrow then
      Skin:Dropdown(f) -- the floor picker
    end
  end
end

--------------------------------------------------------------------------
-- /way x y
--------------------------------------------------------------------------

local function way(msg)
  local x, y = tostring(msg or ""):match("(%d+%.?%d*)[,%s]+(%d+%.?%d*)")
  x, y = tonumber(x), tonumber(y)
  local map = C_Map.GetBestMapForUnit and C_Map.GetBestMapForUnit("player")
  if not (x and y and map) or x > 100 or y > 100 then
    ns:Print("/way 45.2 62.8: the game's map pin at those coordinates in your zone.")
    return
  end
  if C_Map.CanSetUserWaypointOnMap and not C_Map.CanSetUserWaypointOnMap(map) then
    ns:Print("The game can't put a map pin here.")
    return
  end
  C_Map.SetUserWaypoint(UiMapPoint.CreateFromCoordinates(map, x / 100, y / 100))
  if C_SuperTrack and C_SuperTrack.SetSuperTrackedUserWaypoint then C_SuperTrack.SetSuperTrackedUserWaypoint(true) end
  local info = C_Map.GetMapInfo and C_Map.GetMapInfo(map)
  ns:Print(string.format("Map pin: %s %.1f, %.1f", info and info.name or "", x, y))
end

local function wayTaken()
  if SlashCmdList and (SlashCmdList.TOMTOM_WAY or SlashCmdList.TOMTOM_WAYBACK) then return true end
  for key, fn in pairs(SlashCmdList or {}) do
    for i = 1, 4 do
      local cmd = _G["SLASH_" .. key .. i]
      if cmd and cmd:lower() == "/way" and key ~= "SHARDSWAY" then return true end
    end
  end
  return false
end

--------------------------------------------------------------------------
-- Enable
--------------------------------------------------------------------------

function M:Dress()
  local wm = _G.WorldMapFrame
  if not wm then return false end -- not loaded yet: retried
  ns:SafeCall("WorldMap:window", dressWindow, wm)
  ns:SafeCall("WorldMap:nav", dressNav, wm)
  ns:SafeCall("WorldMap:overlays", dressOverlays, wm)
  ns:SafeCall("WorldMap:panel", self.BuildPanel, self, wm)
end

function M:OnSettingChanged(key)
  if key == "sort" or key == "readyFirst" or key == "levels" then self:QueueRefresh() end
end

function M:OnEnable()
  -- coordinates are the game's own, off by default: on the first time
  if not self.db.coordsOnce then
    self.db.coordsOnce = true
    self:SetCVar("worldMapShowPlayerCoords", "1")
    self:SetCVar("worldMapShowCursorCoords", "1")
  end
  -- Dress returns false until the map exists: tried again as addons load
  ns.Skin:Register("worldmap", "World map", function() return M:Dress() end)
  if self.db.way and not wayTaken() then
    SLASH_SHARDSWAY1 = "/way"
    SlashCmdList.SHARDSWAY = way
  end
end
