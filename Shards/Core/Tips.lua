local addonName, ns = ...

-- Tips — the one place that decides when a tooltip is on screen (DESIGN.md
-- "Tooltip timing"). Every tooltip in the UI is a *surface*: Shards' own
-- panels (Hint, ns.Tooltip) and, through Core/TipsBlizzard.lua, Blizzard's
-- GameTooltip and the cards drawn in its place. Surfaces only draw; nothing
-- but Tips shows, hides or fades them, so two pieces of code can never undo
-- each other in the middle of a hover (the cause of blinking).
--
--   ns.Tips:Show(owner, surface, opts)   the cursor is on owner; surface has its content
--   ns.Tips:Leave(owner)                 the cursor left owner (or its content went)
--   ns.Tips:Close(why)                   gone now (suppressed, Escape...)
--   ns.Tips:Drop(surface)                gone now, if surface is the one up
--
-- surface: { name, frame, ShowNow = fn(surface) (draws and shows its frame),
--            HideNow = fn(surface, nextSurface) (optional: default frame:Hide()),
--            tip = <Blizzard tooltip it stands for> (optional),
--            Hovered = fn(surface) (optional: false once the cursor is off,
--            true when it is back during the fade) }
-- opts: kind ("world" | "item" | "hud" | "window" | "hint"; default KindOf(owner)),
--       needAlt (opens only while Alt is held), afterClick (may open right
--       after a click: hints that answer one).
--
-- Kept close to the game's own feel: tooltips appear and go at once.
--   idle   nothing up
--   wait   the cursor rests on a new owner: nothing shows until its kind's
--          delay (General settings: world, items, buttons, hints; the world
--          and items are instant by default, like Blizzard's). Alt skips it.
--   up     shown. Another owner or new content while up: redrawn in place.
--   leave  the cursor left: UI tooltips close on the next frame (moving
--          straight onto another owner redraws in place, no blink); world
--          tooltips fade over FADE_WORLD, like Blizzard's own.
--   (warm) for WARM s after a close the next one skips the wait.
-- A click closes it until the owner is left (not world tooltips). While the
-- mouse turns the camera (mouselook) there are no world tooltips: the cursor
-- is hidden and points at nothing, and units sweep past under it. With a pad the
-- white dot in the middle of the screen is the pointer (the game's mouseover is what
-- it is on), camera turning or not: world tooltips as with a mouse, after AIM_DELAY.

local Plain = ns.Compat.Plain

local Tips = {}
ns.Tips = Tips

-- seconds per General "Tooltip delay" choice; kind -> its setting
local STEPS = { INSTANT = 0, SHORT = 0.15, NORMAL = 0.35, LONG = 0.7 }
local DELAY_KEY = { world = "tooltipDelayWorld", item = "tooltipDelayItem", hud = "tooltipDelayUI",
  window = "tooltipDelayUI", hint = "tooltipDelayHint" }
local DELAY_DEFAULT = { tooltipDelayWorld = "INSTANT", tooltipDelayItem = "INSTANT",
  tooltipDelayUI = "SHORT", tooltipDelayHint = "NORMAL" }
local FADE_WORLD = 0.15 -- s
local AIM_DELAY = 0.15  -- s the pad's dot rests on something first (it sweeps with the camera)
local WARM = 0.30       -- s after a close the next one skips the wait

-- state
Tips.phase = "idle"
Tips.owner, Tips.surface, Tips.opts = nil, nil, nil
Tips.alpha = 1
Tips.lastClosed = -10
local due, leftAt, pressed
local driver, layer
local alphaHooks = {}

-- every decision, always, in its own short saved log (ShardsDB.global.tipsLog,
-- last 80 lines; read it after /reload); with /shards debug also in chat
local LOG_MAX = 80
local function trace(...)
  local g = ns.db and ns.db.global
  if not g then return end
  local parts = { ("%.3f"):format(GetTime()) }
  for i = 1, select("#", ...) do
    local v = select(i, ...)
    parts[#parts + 1] = ns.Compat.IsSecret(v) and "<secret>" or tostring(v)
  end
  local log = g.tipsLog or {}
  g.tipsLog = log
  log[#log + 1] = table.concat(parts, " ")
  if #log > LOG_MAX * 2 then -- trimmed in batches, not one table.remove per line
    local keep = {}
    for i = #log - LOG_MAX + 1, #log do keep[#keep + 1] = log[i] end
    g.tipsLog = keep
  end
  if ns:IsDebug() then print("|cff888888[Tips]|r", ...) end
end
Tips.Trace = trace

local function name(s) return s and s.name or "-" end

--------------------------------------------------------------------------
-- Kinds and delays
--------------------------------------------------------------------------

local function windowNamed(n)
  if not n then return false end
  if UIPanelWindows and UIPanelWindows[n] then return true end
  for _, w in ipairs(UISpecialFrames or {}) do if w == n then return true end end
  return false
end

-- the world, or a frame so big it might as well be (map canvases)
function Tips:IsWorldOwner(owner)
  if not owner or owner == UIParent or owner == WorldFrame then return true end
  local w, h = Plain(owner:GetWidth()), Plain(owner:GetHeight())
  if not (w and h) then return true end
  local s = owner:GetEffectiveScale() / UIParent:GetEffectiveScale()
  return w * s > UIParent:GetWidth() * 0.4 or h * s > UIParent:GetHeight() * 0.4
end

-- "world", "window" (inside a window you open and close) or "hud";
-- owner.tipKind overrides
function Tips:KindOf(owner)
  if type(owner) ~= "table" then return "world" end
  if owner.tipKind then return owner.tipKind end
  if self:IsWorldOwner(owner) then return "world" end
  local f, depth = owner, 0
  while f and f ~= UIParent and depth < 20 do
    if f.shWindow or f.skinMover then return "window" end
    local ok, n = pcall(f.GetName, f)
    if ok and type(n) == "string" and windowNamed(n) then return "window" end
    f = f.GetParent and f:GetParent()
    depth = depth + 1
  end
  return "hud"
end

function Tips:DelayFor(kind)
  if IsAltKeyDown() then return 0 end
  local key = DELAY_KEY[kind] or DELAY_KEY.hud
  local general = ns.db and ns.db.profile.general
  local delay = STEPS[general and general[key] or DELAY_DEFAULT[key]] or 0
  if kind == "world" and self:Aiming() then delay = math.max(delay, AIM_DELAY) end
  return delay
end

-- the pad's dot points, not a cursor (Blizzard shows the dot while the cursor is hidden)
function Tips:Aiming()
  return ns.Gamepad:IsBlizzardPadUI() and not (IsCursorVisible and IsCursorVisible()) and true or false
end

-- a window has the pad: what the dot is on lies behind it
function Tips:AimBlocked()
  return self:Aiming() and ns.Pad:FocusedWindow() ~= nil
end

-- the mouse turns the camera (the cursor is hidden and points at nothing)
function Tips:Mouselook()
  return IsMouselooking and IsMouselooking() and not self:Aiming() and true or false
end

--------------------------------------------------------------------------
-- The layer: every Shards tooltip frame sits in it, its alpha is ours
--------------------------------------------------------------------------

function Tips:Layer()
  if not layer then
    layer = CreateFrame("Frame", nil, UIParent)
    layer:SetAllPoints()
    layer:SetFrameStrata("TOOLTIP")
    layer:EnableMouse(false)
  end
  return layer
end

-- fn(alpha, surface): someone else's frame (Blizzard's tooltip) follows our alpha
function Tips:OnAlpha(fn) alphaHooks[#alphaHooks + 1] = fn end

-- hooks run even when the value stays: what they show depends on the phase too
local function setAlpha(a)
  if a ~= Tips.alpha or not layer then
    Tips.alpha = a
    Tips:Layer():SetAlpha(a)
  end
  for _, fn in ipairs(alphaHooks) do fn(a, Tips.surface) end
end

--------------------------------------------------------------------------
-- Surfaces
--------------------------------------------------------------------------

local function hideSurface(s, nextSurface)
  if not s then return end
  if s.HideNow then ns:SafeCall("Tips:hide", s.HideNow, s, nextSurface)
  elseif s.frame then s.frame:Hide() end
end

local function draw(s)
  if s and s.ShowNow then ns:SafeCall("Tips:draw", s.ShowNow, s) end
end

local function ensureDriver()
  if driver then driver:Show(); return end
  driver = CreateFrame("Frame")
  driver:SetScript("OnUpdate", function(f) Tips:Tick(f) end)
  Tips:Init()
end

-- shown now
local function open()
  Tips.phase, due, leftAt = "up", nil, nil
  draw(Tips.surface)
  setAlpha(1)
  ensureDriver()
end

function Tips:Show(owner, surface, opts)
  if not (owner and surface) then return end
  opts = opts or {}
  local kind = opts.kind or self:KindOf(owner)
  local same = owner == self.owner
  local was, old = self.phase, self.surface

  if same and pressed and not opts.afterClick then
    self.surface, self.opts = surface, opts -- closed by a click: stays closed
    return
  end
  if not same then pressed = false end
  self.owner, self.opts, self.kind = owner, opts, kind
  if old and old ~= surface then hideSurface(old, surface) end
  self.surface = surface

  if opts.needAlt and not IsAltKeyDown() then
    if was == "up" or was == "leave" then hideSurface(surface); self.lastClosed = GetTime() end
    self.phase, due, leftAt = "wait", math.huge, nil
    trace("wait for Alt", name(surface))
    ensureDriver()
    return
  end

  if was == "up" or was == "leave" then
    -- something is on screen: this one takes its place at once
    self.phase, leftAt = "up", nil
    draw(surface)
    setAlpha(1)
    if not same or old ~= surface or was == "leave" then
      trace(was == "leave" and "back" or "switch", name(surface), kind)
    end
    ensureDriver()
  elseif was == "wait" then
    leftAt = nil
    if not same then
      due = GetTime() + self:DelayFor(kind)
      trace("wait (new owner)", name(surface), kind)
    end
  elseif GetTime() - self.lastClosed < WARM or self:DelayFor(kind) <= 0 then
    trace("open", name(surface), kind)
    open()
  else
    self.phase, due, leftAt = "wait", GetTime() + self:DelayFor(kind), nil
    trace("wait", name(surface), kind)
    ensureDriver()
  end
end

-- the cursor left owner (or what it showed went away)
function Tips:Leave(owner, why)
  if owner ~= self.owner or self.phase == "idle" then return end
  if pressed then return self:Forget() end
  if self.phase == "leave" then return end
  leftAt = GetTime()
  if self.phase == "up" then
    self.phase = "leave"
    trace("leave", name(self.surface), why or "")
  end
  ensureDriver()
end

function Tips:Close(why)
  local s, was = self.surface, self.phase
  self.phase, due, leftAt = "idle", nil, nil
  hideSurface(s)
  setAlpha(1)
  if was == "up" or was == "leave" then
    self.lastClosed = GetTime()
    trace("close", name(s), why or "")
  end
end

function Tips:Forget(why)
  self:Close(why)
  self.owner, self.surface, self.opts = nil, nil, nil
  pressed = false
end

function Tips:Drop(surface)
  if surface and self.surface == surface then return self:Forget("dropped") end
  hideSurface(surface)
end

-- the surface up now redraws (setting changed, modifier key...)
function Tips:Redraw(surface)
  if surface == self.surface and (self.phase == "up" or self.phase == "leave") then draw(surface) end
end

function Tips:IsUp(surface)
  return self.surface == surface and (self.phase == "up" or self.phase == "leave")
end

--------------------------------------------------------------------------
-- Driver: runs only while something is waiting, up or leaving
--------------------------------------------------------------------------

function Tips:Tick(f)
  local now = GetTime()
  local s, owner, phase = self.surface, self.owner, self.phase

  -- the owner went away (its window closed)
  if type(owner) == "table" and owner.IsVisible and Plain(owner:IsVisible()) == false then
    self:Forget("owner hidden")
    phase = "idle"
  end

  -- a click closes it until the owner is left (not the world: clicking a unit targets it)
  if (phase == "up" or phase == "wait") and self.kind ~= "world" and IsMouseButtonDown() then
    self:Close("click")
    pressed, phase = true, "idle"
  end
  if pressed and type(owner) == "table" and owner.IsMouseOver and Plain(owner:IsMouseOver()) == false then
    self:Forget("left after click")
    phase = "idle"
  end

  -- turning the camera: no world tooltip (TipsBlizzard keeps new ones away)
  if phase ~= "idle" and self.kind == "world" and self:Mouselook() then
    self:Forget("mouselook")
    phase = "idle"
  end

  if phase == "wait" then
    if leftAt then
      self.phase, due, leftAt = "idle", nil, nil
      trace("wait dropped", name(s))
    elseif IsAltKeyDown() then
      open(); trace("open (Alt)", name(s))
    elseif now >= due then
      open(); trace("open", name(s), self.kind)
    end
  end

  -- the surface says the cursor is off (a unit that slipped away) / back on
  if s and s.Hovered and (self.phase == "up" or self.phase == "leave") then
    local on = s:Hovered()
    if self.phase == "up" and on == false then self:Leave(owner, "not hovered")
    elseif self.phase == "leave" and on == true then self:Show(owner, s, self.opts) end
  end

  if self.phase == "leave" then
    local k = self.kind == "world" and (now - leftAt) / FADE_WORLD or 1
    if k >= 1 then self:Close("left") else setAlpha(1 - k) end
  end

  if self.phase == "idle" and not pressed then f:Hide() end
end

--------------------------------------------------------------------------
-- Without the Blizzard bridge (its modules off): Blizzard's tooltip going
-- up for another owner still closes ours, so two never show at once
--------------------------------------------------------------------------

local function onGameTooltipShow(tip)
  if Tips.bridged or Tips.phase == "idle" then return end
  local owner = tip:GetOwner()
  if owner ~= Tips.owner and owner ~= UIParent then Tips:Close("Blizzard's tooltip") end
end

function Tips:Init()
  if self.inited or not GameTooltip then return end
  self.inited = true
  GameTooltip:HookScript("OnShow", onGameTooltipShow)
end
