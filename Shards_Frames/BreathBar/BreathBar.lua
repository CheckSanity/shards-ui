local ns = Shards -- the core's namespace (this file is part of a load-on-demand pack)

-- Breath Bar: Blizzard's "mirror timers" (breath under water, fatigue in deep
-- water, feign death) as Shards bars. Up to three can run at once; they stack
-- downwards from one mover.
--
-- The game drives the timer: GetMirrorTimerProgress gives the value in ms each
-- frame. Values may be secret on this client, so they go straight to the bar
-- (no maths) and the seconds text only shows when they are plain.

local Theme = ns.Theme
local IsSecret, Plain = ns.Compat.IsSecret, ns.Compat.Plain

-- paused / flags arrive as 0/1 or booleans
local function isOn(v)
  v = Plain(v)
  return v == true or (type(v) == "number" and v ~= 0)
end

local M = ns:NewModule("BreathBar", {
  settings = {
    { section = "Bars", layout = "breathbar" },
    { key = "width", type = "range", label = "Width", min = 100, max = 500, step = 10, unit = "px",
      desc = "How wide each bar is." },
    { key = "height", type = "range", label = "Height", min = 8, max = 32, step = 1, unit = "px",
      desc = "How tall each bar is. Fatigue and breath stack when both run." },
    { key = "showTime", type = "toggle", label = "Seconds left", default = true,
      desc = "Seconds until you run out, on the right of the bar, while it drains." },
    { section = "Blizzard", pad = "follow" },
    { key = "hideBlizzard", type = "toggle", label = "Hide Blizzard's breath bar", default = true, reload = true,
      desc = "Hides Blizzard's breath, fatigue and feign death bars. Turning this off brings them back after a reload." },
  },
  presets = {
    desktop  = { width = 240, height = 16 },
    handheld = { width = 200, height = 14 },
  },
})

-- x from the screen centre, y from the top: under the top strip, like Blizzard's
-- (handheld: under the missing buffs and their line, which end at 82)
local POINTS = {
  desktop  = { "TOP", "TOP", 0, -120 },
  handheld = { "TOP", "TOP", 0, -90 },
}

local MAX_TIMERS = MIRRORTIMER_NUMTIMERS or 3
local GAP = 4

-- timer -> { fill token, edge token, fallback label }
local STYLE = {
  BREATH      = { "breathFill", "breathEdge", BREATH_LABEL or "Breath" },
  EXHAUSTION  = { "fatigueFill", "fatigueEdge", EXHAUSTION_LABEL or "Fatigue" },
  FEIGNDEATH  = { "lockedFill", "lockedEdge", "Feign Death" },
  DEATH       = { "lockedFill", "lockedEdge", "Death" },
}
local DEFAULT_STYLE = { "lockedFill", "lockedEdge" }

--------------------------------------------------------------------------
-- Blizzard's bars
--------------------------------------------------------------------------

local function hideBlizzard()
  local frames = { _G.MirrorTimerContainer }
  for i = 1, MAX_TIMERS do frames[#frames + 1] = _G["MirrorTimer" .. i] end
  for _, frame in pairs(frames) do
    if frame and not ns:IsParked(frame) then
      frame:UnregisterAllEvents()
      ns:Park(frame)
    end
  end
end

--------------------------------------------------------------------------
-- One bar
--------------------------------------------------------------------------

local FADE_IN, FADE_OUT = 0.2, 0.35
local LOW = 10000 -- ms: below this, a draining bar warns (red, pulsing ring)

-- timer -> BarFX kind
local FX = { BREATH = "bubbles", EXHAUSTION = "sheen", FEIGNDEATH = "sheen" }

local function lerp(a, b, t) return a + (b - a) * t end

-- fill colour: the timer's own, blended towards danger as it runs out
local function paint(f, t)
  if not f.fillKey then return end
  local r1, g1, b1 = Theme:Color(f.fillKey)
  if t <= 0 then
    f.bar:SetStatusBarColor(r1, g1, b1)
    return
  end
  local r2, g2, b2 = Theme:Color("failedFill")
  f.bar:SetStatusBarColor(lerp(r1, r2, t), lerp(g1, g2, t), lerp(b1, b2, t))
end

local function setLow(f, low)
  if f.low == low then return end
  f.low = low
  if low then
    f.timeText:SetTextColor(Theme:Color("danger"))
  else
    f.timeText:SetTextColor(Theme:Color("text"))
    f.ring:Hide()
    paint(f, 0)
  end
end

local function onUpdate(f, elapsed)
  -- fade in / out
  if f.fadeOut then
    f.fadeOut = f.fadeOut + elapsed
    local a = 1 - f.fadeOut / FADE_OUT
    if a <= 0 then
      f.fadeOut = nil
      f:Hide()
      if f.onFaded then f.onFaded(f) end
      return
    end
    f:SetAlpha(a)
  elseif f:GetAlpha() < 1 then
    f:SetAlpha(math.min(1, f:GetAlpha() + elapsed / FADE_IN))
  end

  -- low warning: the ring breathes, the fill leans red
  if f.low then
    f.pulse = (f.pulse or 0) + elapsed * 4
    local s = 0.5 + 0.5 * math.sin(f.pulse)
    f.ring:SetColor("danger", 0.25 + 0.5 * s)
    paint(f, 0.55 + 0.45 * s)
  end

  if f.paused or f.preview or f.fadeOut or not f.timer then return end
  local value = GetMirrorTimerProgress and GetMirrorTimerProgress(f.timer)
  if type(value) == "nil" then return end
  f.bar:SetValue(value) -- ms; secret-safe
  local plain = not IsSecret(value) and f.draining
  setLow(f, plain and value < LOW or false)
  if f.timeText:IsShown() then
    if plain then
      f.timeText:SetFormattedText("%d", math.max(0, math.ceil(value / 1000)))
    else
      f.timeText:SetText("")
    end
  end
end

local function createBar(parent)
  local f = CreateFrame("Frame", nil, parent, "BackdropTemplate")
  Theme:ApplyBackdrop(f, "track")
  Theme:CreateShadow(f, 1)
  f:Hide()

  f.art = ns.Look:Frame(f, "small", f, f, 16)
  if f.art then f.shadow:Hide() end -- the frame has its own

  local bar = Theme:CreateStatusBar(f)
  ns.Look:Bar(bar, true)
  bar:SetPoint("TOPLEFT", 1, -1)
  bar:SetPoint("BOTTOMRIGHT", -1, 1)
  f.bar = bar

  f.ring = f.art and f.art:Ring() or Theme:CreateRing(f)
  f.ring:Hide()

  -- bright leading edge, pinned to the fill's end (no maths on the value)
  local spark = bar:CreateTexture(nil, "OVERLAY", nil, 2)
  spark:SetWidth(2)
  spark:SetPoint("TOP", bar:GetStatusBarTexture(), "TOPRIGHT")
  spark:SetPoint("BOTTOM", bar:GetStatusBarTexture(), "BOTTOMRIGHT")
  f.spark = spark

  local label = Theme:CreateFontString(bar)
  label:SetPoint("LEFT", bar, "LEFT", 4, 0)
  label:SetPoint("RIGHT", bar, "RIGHT", -32, 0)
  label:SetJustifyH("LEFT")
  label:SetWordWrap(false)
  f.label = label

  local timeText = Theme:CreateFontString(bar)
  timeText:SetPoint("RIGHT", bar, "RIGHT", -4, 0)
  timeText:SetJustifyH("RIGHT")
  f.timeText = timeText

  f:SetScript("OnUpdate", onUpdate)
  return f
end

local function styleBar(f, timer)
  local s = STYLE[timer] or DEFAULT_STYLE
  f.fillKey = s[1]
  f.low = nil
  setLow(f, false)
  f.spark:SetColorTexture(Theme:Color(s[2]))
  if ns.BarFX then ns.BarFX.SetKind(f.bar, FX[timer]) end
end

-- show (fading in unless already up)
local function reveal(f)
  if not f:IsShown() then f:SetAlpha(0) end -- mid fade-out: rises back from where it is
  f.fadeOut = nil
  f:Show()
end

--------------------------------------------------------------------------
-- Lifecycle
--------------------------------------------------------------------------

function M:OnEnable()
  if self.db.hideBlizzard then hideBlizzard() end

  local holder = CreateFrame("Frame", nil, UIParent)
  holder:SetFrameStrata("MEDIUM")
  self.holder = holder
  self.bars = {}
  for i = 1, MAX_TIMERS do self.bars[i] = createBar(holder) end
  self:ApplyLayout()
  local preset = ns.Input:Layout()
  ns.Movers:Register(holder, "breathbar", "Breath Bar", POINTS[preset] or POINTS.desktop)

  local events = CreateFrame("Frame")
  events:SetScript("OnEvent", function(_, event, ...)
    ns:SafeCall("BreathBar:" .. event, self.OnEvent, self, event, ...)
  end)
  for _, e in ipairs({ "MIRROR_TIMER_START", "MIRROR_TIMER_PAUSE", "MIRROR_TIMER_STOP", "PLAYER_ENTERING_WORLD" }) do
    pcall(events.RegisterEvent, events, e)
  end
  self.events = events

  self:RegisterCallback("PREVIEW_CHANGED", "OnPreviewChanged")
  self:Scan()
end

-- the holder is sized for one bar (the mover's box); others hang below it
function M:ApplyLayout()
  local db = self.db
  local w, h = db.width or 240, db.height or 16
  self.holder:SetSize(w, h)
  local fontSize = math.max(9, math.min(12, h - 5))
  for i, f in ipairs(self.bars) do
    f:SetSize(w, h)
    if f.art then f.art:Fit(f, f, h) end
    f:ClearAllPoints()
    f:SetPoint("TOP", self.holder, "TOP", 0, -(i - 1) * (h + GAP + ns.Look:Spread()))
    f.label:SetFont(Theme.media.font, fontSize, "")
    f.timeText:SetFont(Theme.media.font, fontSize, "")
    f.timeText:SetShown(db.showTime ~= false)
  end
  if ns.Movers.list.breathbar then ns.Movers:UpdateSize("breathbar") end
end

-- the bar showing `timer`, or a free one
function M:BarFor(timer, claim)
  for _, f in ipairs(self.bars) do
    if f.timer == timer then return f end
  end
  if not claim then return nil end
  for _, f in ipairs(self.bars) do
    if not f.timer then return f end
  end
end

function M:Start(timer, value, maxValue, scale, paused, label)
  timer = Plain(timer)
  if not timer then return end
  local f = self:BarFor(timer, true)
  if not f then return end
  f.preview = nil
  f.timer = timer
  f.bar:SetMinMaxValues(0, maxValue)
  f.bar:SetValue(value)
  f.paused = isOn(paused)
  scale = Plain(scale)
  f.draining = type(scale) == "number" and scale < 0
  local s = STYLE[timer]
  if type(label) == "nil" or (not IsSecret(label) and label == "") then label = s and s[3] or timer end
  f.label:SetText(label)
  f.timeText:SetText("")
  styleBar(f, timer)
  reveal(f)
end

-- fade out; the bar keeps its slot (and timer, so a restart picks it back up)
-- until it has faded, then the others close up
function M:Stop(timer)
  local f = self:BarFor(Plain(timer))
  if not f then return end
  f.paused, f.draining = nil, nil
  if not f:IsShown() then
    f.timer = nil
    self:Restack()
    return
  end
  f.fadeOut = 0
  f.onFaded = function(bar)
    bar.timer = nil
    setLow(bar, false)
    self:Restack()
  end
end

-- running bars close up to the top
function M:Restack()
  local running = {}
  for _, f in ipairs(self.bars) do
    if f.timer then running[#running + 1] = f end
  end
  local h = self.db.height or 16
  local slot = 0
  for _, f in ipairs(running) do
    f:ClearAllPoints()
    f:SetPoint("TOP", self.holder, "TOP", 0, -slot * (h + GAP + ns.Look:Spread()))
    slot = slot + 1
  end
end

-- timers already running (after a /reload, or when the zone loads)
function M:Scan()
  if not GetMirrorTimerInfo then return end
  for i = 1, MAX_TIMERS do
    local timer, value, maxValue, scale, paused, label = GetMirrorTimerInfo(i)
    timer = Plain(timer)
    if timer and timer ~= "UNKNOWN" then
      local progress = GetMirrorTimerProgress and GetMirrorTimerProgress(timer)
      self:Start(timer, progress or value, maxValue, scale, paused, label)
    end
  end
  self:Restack()
end

function M:OnEvent(event, ...)
  if self.preview then return end
  if event == "MIRROR_TIMER_START" then
    self:Start(...)
    self:Restack()
  elseif event == "MIRROR_TIMER_STOP" then
    self:Stop(...)
  elseif event == "MIRROR_TIMER_PAUSE" then
    local timer, paused = ...
    local f = self:BarFor(Plain(timer))
    if f then f.paused = isOn(paused) end
  elseif event == "PLAYER_ENTERING_WORLD" then
    self:Scan()
  end
end

--------------------------------------------------------------------------
-- Preview (Edit Mode / /shards preview): breath draining, fatigue below
--------------------------------------------------------------------------

function M:SetPreview(enabled)
  self.preview = enabled and true or false
  for _, f in ipairs(self.bars) do
    f.timer, f.paused, f.draining, f.preview, f.fadeOut = nil, nil, nil, nil, nil
    setLow(f, false)
    f:Hide()
  end
  if self.preview then
    -- breath with time to spare; fatigue running out, to show the warning
    local samples = {
      { "BREATH", 38000, 60000 },
      { "EXHAUSTION", 7000, 60000, true },
    }
    for i, s in ipairs(samples) do
      local f = self.bars[i]
      f.timer, f.preview = s[1], true
      f.bar:SetMinMaxValues(0, s[3])
      f.bar:SetValue(s[2])
      f.label:SetText(STYLE[s[1]][3])
      f.timeText:SetText(tostring(math.floor(s[2] / 1000)))
      styleBar(f, s[1])
      if s[4] then setLow(f, true) end
      reveal(f)
    end
    self:Restack()
  else
    self:Scan()
  end
end

function M:OnPreviewChanged(_, enabled)
  self:SetPreview(enabled)
end

--------------------------------------------------------------------------
-- Settings
--------------------------------------------------------------------------

function M:OnSettingChanged(key)
  if not self.holder then return end
  if key == "width" or key == "height" or key == "showTime" then
    self:ApplyLayout()
    self:Restack()
  end
end
