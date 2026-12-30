local ns = Shards -- the core's namespace (this file is part of a load-on-demand pack)

-- BarFX: light motion inside the filled part of a status bar, plus a soft
-- glow on its leading edge. Built from a handful of independent pieces that
-- re-roll their size, height and speed each time they pass, so nothing
-- visibly repeats. Pieces take a lighter shade of the bar's own colour (ADD
-- blend, low alpha), so the motion stays dim and in the bar's hue.
--   water  (mana)    soft pools of light drifting at two depths
--   fire   (rage)    heat breathing from below, embers rising
--   wind   (energy)  scattered gusts, each its own length and speed
--   sheen  (health)  a soft light sweeping across every few seconds
--   bubbles (breath) drifting pools with small bubbles rising through them
-- Pieces live in a frame clipped to the bar's fill texture, so it works with
-- secret values (no Lua maths on the bar's value).
--
--   ns.BarFX.SetKind(statusBar, "water")   -- or nil to turn it off
--   ns.BarFX.SetEnabled("health", false)   -- plain health bars (setting)
--   ns.BarFX.SetEnabled("power", false)    -- plain power bars (setting)

local BarFX = {}
ns.BarFX = BarFX

local MEDIA = [[Interface\AddOns\Shards\Media\Textures\]]
local random = math.random
local function R(a, b) return a + random() * (b - a) end

-- power type -> effect
BarFX.POWER = { MANA = "water", RAGE = "fire", ENERGY = "wind", FOCUS = "wind", RUNIC_POWER = "fire" }

-- "sheen" belongs to health bars, every other kind to power bars
BarFX.on = { health = true, power = true }
local function groupOf(kind) return kind == "sheen" and "health" or "power" end
local function isOn(kind) return BarFX.on[groupOf(kind)] end
local bars = {}  -- the ones with pieces built
local kinds = setmetatable({}, { __mode = "k" }) -- [bar] = its kind, also while that is switched off
local tints = setmetatable({}, { __mode = "k" }) -- [bar] = { r, g, b } told by SetTint
local ticker

-- the motion runs only while some bar has any
local function wake()
  if not ticker then return end
  for _, bar in ipairs(bars) do
    if bar.fx.live then ticker:Show() return end
  end
  ticker:Hide()
end

--------------------------------------------------------------------------
-- Kinds: how many pieces, how each is rolled and moved
--------------------------------------------------------------------------

local KINDS = {}

-- mana: soft pools, half slow and faint (deep), half quicker and brighter
KINDS.water = {
  count = 12, file = "bar-blob",
  roll = function(p, w, h, first)
    local deep = p.index % 2 == 0
    p.height = h * R(0.9, 1.9)
    p.width = p.height * R(2.2, 5)
    p.y = h * R(-0.35, 0.35)
    p.speed = w / (deep and R(18, 26) or R(10, 15))
    p.alpha = deep and R(0.05, 0.09) or R(0.09, 0.15)
    p.x = first and R(-p.width, w) or -p.width - R(0, w * 0.3)
  end,
  move = function(p, dt, w)
    p.x = p.x + p.speed * dt
    return p.x < w
  end,
}

-- energy: thin gusts with their own length, height and speed
KINDS.wind = {
  count = 7, file = "bar-streak",
  roll = function(p, w, h, first)
    p.width = R(14, 48)
    p.height = math.max(2, h * 0.22)
    p.y = h * R(-0.38, 0.38)
    p.speed = w / R(2.2, 3.6)
    p.alpha = R(0.16, 0.3)
    p.x = first and R(-p.width, w) or -p.width - R(0, w * 0.5)
  end,
  move = function(p, dt, w)
    p.x = p.x + p.speed * dt
    return p.x < w
  end,
}

-- rage: embers rising from the bottom (the heat glow is a separate layer)
KINDS.fire = {
  count = 9, file = "bar-spark", heat = true,
  roll = function(p, w, h, first)
    local s = math.max(2, h * 0.16)
    p.width, p.height = s, s
    p.x = R(0, w)
    p.life = R(0.9, 1.6)
    p.age = first and R(0, p.life) or 0
    p.rise = h * R(0.7, 1.1)
    p.drift = R(-4, 4)
    p.peak = R(0.3, 0.55)
    p.y, p.alpha = -h / 2, 0
  end,
  move = function(p, dt, w, h)
    p.age = p.age + dt
    local t = p.age / p.life
    p.y = -h / 2 + t * p.rise
    p.x = p.x + p.drift * dt
    p.alpha = p.peak * (t < 0.2 and t / 0.2 or 1 - (t - 0.2) / 0.8)
    return t < 1
  end,
}

-- breath: slow pools of light (odd pieces) with small bubbles rising and
-- wobbling through them (even pieces); a bubble pops at the top
KINDS.bubbles = {
  count = 12, file = "bar-blob",
  roll = function(p, w, h, first)
    p.bubble = p.index % 2 == 0
    if p.bubble then
      local s = math.max(2, h * R(0.18, 0.34))
      p.width, p.height = s, s
      p.baseX = R(0, w)
      p.x = p.baseX
      p.rise = R(5, 9) -- px per second
      p.wobble, p.freq, p.phase = R(1, 3), R(2, 4), R(0, 6)
      p.y = first and R(-h / 2, h / 2) or -h / 2 - s
      p.peak = R(0.22, 0.4)
      p.alpha = p.peak
    else
      p.height = h * R(1, 1.8)
      p.width = p.height * R(2.5, 5)
      p.y = h * R(-0.3, 0.3)
      p.speed = w / R(16, 24)
      p.alpha = R(0.06, 0.12)
      p.x = first and R(-p.width, w) or -p.width - R(0, w * 0.3)
    end
  end,
  move = function(p, dt, w, h)
    if not p.bubble then
      p.x = p.x + p.speed * dt
      return p.x < w
    end
    p.y = p.y + p.rise * dt
    p.phase = p.phase + p.freq * dt
    p.x = p.baseX + math.sin(p.phase) * p.wobble
    local top = h / 2 - p.height / 2
    p.alpha = p.y > top - 2 and p.peak * math.max(0, (top - p.y) / 2) or p.peak -- pop at the top
    return p.y < top
  end,
}

-- health: one soft sweep, then a pause of a few seconds
KINDS.sheen = {
  count = 1, file = "bar-sweep",
  roll = function(p, w, h, first)
    p.height = h
    p.width = h * 3.5
    p.y = 0
    p.speed = (w + p.width) / 3.2
    p.alpha = 0.12
    p.x = -p.width - (first and R(0, w) or p.speed * R(1.2, 3))
  end,
  move = function(p, dt, w)
    p.x = p.x + p.speed * dt
    return p.x < w
  end,
}

--------------------------------------------------------------------------
-- Pieces and the shared ticker
--------------------------------------------------------------------------

local function place(p, bar)
  local t = p.tex
  t:SetSize(p.width, p.height)
  t:SetPoint("CENTER", bar, "LEFT", p.x + p.width / 2, p.y)
  t:SetAlpha(math.max(0, p.alpha or 0))
end

local function tick(_, elapsed)
  if elapsed > 0.1 then elapsed = 0.1 end -- after a hitch, don't jump
  local now = GetTime()
  for _, bar in ipairs(bars) do
    local fx = bar.fx
    local k = fx.live and KINDS[fx.kind]
    if k and fx.clip:IsVisible() then
      local w, h = bar:GetWidth(), bar:GetHeight()
      if w and h and w > 0 and h > 0 then
        for i = 1, k.count do
          local p = fx.pieces[i]
          if not k.move(p, elapsed, w, h) then k.roll(p, w, h, false) end
          place(p, bar)
        end
        if k.heat then
          fx.heat:SetAlpha(0.2 + 0.07 * math.sin(now * 2.4 + fx.phase) + 0.03 * math.sin(now * 6.1))
        end
      end
    end
  end
end

function BarFX.Attach(bar)
  if bar.fx then return bar.fx end
  local fill = bar:GetStatusBarTexture()
  local clip = CreateFrame("Frame", nil, bar)
  clip:SetPoint("TOPLEFT", bar, "TOPLEFT")
  clip:SetPoint("BOTTOMRIGHT", fill, "BOTTOMRIGHT")
  if clip.SetClipsChildren then clip:SetClipsChildren(true) end
  clip:SetFrameLevel(bar:GetFrameLevel() + 1)
  clip:EnableMouse(false)

  local heat = clip:CreateTexture(nil, "ARTWORK", nil, 1)
  heat:SetTexture(MEDIA .. "bar-heat")
  heat:SetBlendMode("ADD")
    heat:SetPoint("TOPLEFT", bar, "TOPLEFT")
  heat:SetPoint("BOTTOMRIGHT", bar, "BOTTOMRIGHT")
  heat:Hide()

  -- leading edge: a soft glow spilling into the empty part of the bar. The
  -- frame spans the empty part only and clips, so a full bar shows nothing
  -- (works with secret values: the fill texture does the measuring).
  local edge = CreateFrame("Frame", nil, bar)
  edge:SetPoint("TOPLEFT", fill, "TOPRIGHT")
  edge:SetPoint("BOTTOMRIGHT", bar, "BOTTOMRIGHT")
  if edge.SetClipsChildren then edge:SetClipsChildren(true) end
  edge:SetFrameLevel(bar:GetFrameLevel() + 2)
  edge:EnableMouse(false)
  local glow = edge:CreateTexture(nil, "ARTWORK")
  glow:SetTexture(MEDIA .. "bar-edge")
  glow:SetBlendMode("ADD")
  glow:SetWidth(16)
  glow:SetPoint("TOP", edge, "TOPLEFT", 0, 0)
  glow:SetPoint("BOTTOM", edge, "BOTTOMLEFT", 0, 0)
  glow:SetAlpha(0.3)
  local line = edge:CreateTexture(nil, "OVERLAY")
  line:SetColorTexture(1, 1, 1, 1)
  line:SetAlpha(0.18)
  line:SetWidth(1)
  line:SetPoint("TOPLEFT", edge, "TOPLEFT")
  line:SetPoint("BOTTOMLEFT", edge, "BOTTOMLEFT")
  edge:Hide()

  clip:Hide()
  bar.fx = { clip = clip, heat = heat, edge = edge, glow = glow, pieces = {}, phase = R(0, 6), tint = { 1, 1, 1 } }

  -- pieces follow the bar colour: a lighter shade of it, never white
  local function retint(r, g, b)
    -- a bar that shows a secret value may hide its colour too: the last tint stays
    if ns.Compat.IsSecret(r, g, b) then return end
    local fx = bar.fx
    local t = fx.tint
    t[1], t[2], t[3] = r * 0.7 + 0.18, g * 0.7 + 0.18, b * 0.7 + 0.18
    for _, p in ipairs(fx.pieces) do p.tex:SetVertexColor(t[1], t[2], t[3]) end
    fx.glow:SetVertexColor(t[1], t[2], t[3])
    fx.heat:SetVertexColor(math.min(1, t[1] + 0.15), t[2], t[3] * 0.8)
  end
  hooksecurefunc(bar, "SetStatusBarColor", function(_, r, g, b) retint(r or 1, g or 1, b or 1) end)
  bar.fx.retint = retint
  if tints[bar] then retint(unpack(tints[bar])) else retint(bar:GetStatusBarColor()) end

  -- no edge glow on an empty bar (only when the value is readable)
  hooksecurefunc(bar, "SetValue", function(self, value)
    local fx = self.fx
    if not fx.live then return end
    local v = ns.Compat.Plain(value)
    fx.edge:SetShown(v == nil or v > 0)
  end)

  table.insert(bars, bar)
  if not ticker then
    ticker = CreateFrame("Frame")
    ticker:Hide()
    ticker:SetScript("OnUpdate", tick)
  end
  return bar.fx
end

-- the colour the effect goes by, for a bar whose own is secret (UnitFrame:HealthColor)
function BarFX.SetTint(bar, r, g, b)
  local t = tints[bar]
  if t and t[1] == r and t[2] == g and t[3] == b then return end
  tints[bar] = { r, g, b }
  if bar.fx then bar.fx.retint(r, g, b) end
end

-- called on every render of a bar: does nothing unless something changed, and
-- builds nothing for a bar that stays plain
function BarFX.SetKind(bar, kind)
  kinds[bar] = kind
  local k = kind and KINDS[kind]
  if not k or not isOn(kind) then
    local fx = bar.fx
    if not fx or not fx.live then return end
    fx.live = false
    fx.clip:Hide()
    fx.edge:Hide()
    return wake()
  end
  local fx = BarFX.Attach(bar)
  if fx.live and fx.kind == kind and fx.built then return end
  if fx.kind ~= kind or not fx.built then
    fx.kind, fx.built = kind, true
    for _, p in ipairs(fx.pieces) do p.tex:Hide() end
    local w, h = bar:GetWidth(), bar:GetHeight()
    if not w or w <= 0 then w = 100 end
    if not h or h <= 0 then h = 10 end
    for i = 1, k.count do
      local p = fx.pieces[i]
      if not p then
        p = { index = i, tex = fx.clip:CreateTexture(nil, "ARTWORK", nil, 2) }
        p.tex:SetBlendMode("ADD")
        p.tex:SetVertexColor(fx.tint[1], fx.tint[2], fx.tint[3])
        fx.pieces[i] = p
      end
      p.tex:SetTexture(MEDIA .. k.file)
      p.tex:ClearAllPoints()
      p.tex:Show()
      k.roll(p, w, h, true)
    end
    fx.heat:SetShown(k.heat and true or false)
  end
  fx.live = true
  fx.clip:Show()
  fx.edge:Show()
  wake()
end

function BarFX.SetEnabled(group, on)
  BarFX.on[group] = on and true or false
  for bar, kind in pairs(kinds) do
    if groupOf(kind) == group then
      if bar.fx then bar.fx.built = false end
      BarFX.SetKind(bar, kind)
    end
  end
end
