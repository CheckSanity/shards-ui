local addonName, ns = ...

-- Shared faded opacity. Everything that fades when idle (chat, quest list,
-- loot, meter, auras, action bars, your unit frame) fades to the General
-- page's "Faded opacity" unless its own page is set to "Own".
--
-- A module stores, next to its other settings:
--   fadeSource    "general" (or nil) | "custom"
--   fadedOpacity  0-100, used when fadeSource is "custom"
-- Fade.Rows() gives the two settings rows; Fade:Alpha(db) the 0-1 alpha.
-- A change on the General page fires the FADE_CHANGED callback (modules that
-- read the alpha every frame don't need it).

local Fade = {}
ns.Fade = Fade

Fade.DEFAULT = 25 -- percent

-- General's faded opacity, in percent
function Fade:GeneralPercent()
  local g = ns.db and ns.db.profile and ns.db.profile.general
  return (g and tonumber(g.fadedOpacity)) or Fade.DEFAULT
end

-- the faded alpha (0-1) for a settings table holding fadeSource / fadedOpacity
function Fade:Alpha(db)
  if type(db) == "table" and db.fadeSource == "custom" then
    local own = tonumber(db.fadedOpacity)
    if own then return own / 100 end
  end
  return self:GeneralPercent() / 100
end

-- The two settings rows: "Faded opacity: General / Own" and, for Own, the
-- slider. Options (all optional):
--   prefix        key prefix ("bar." for per-bar rows)
--   get(m, field) / set(m, field, value)   storage (default: m.db[field])
--   show(m), enable(m), layout, advanced    as on any row
--   desc          what fades, for the first row's description
function Fade.Rows(o)
  o = o or {}
  local prefix = o.prefix or ""
  local get = o.get or function(m, field) return m.db[field] end
  local set = o.set or function(m, field, value) m.db[field] = value end
  local function own(m) return get(m, "fadeSource") == "custom" end
  local function percent(m) return tonumber(get(m, "fadedOpacity")) or Fade:GeneralPercent() end

  local source, slider
  source = {
    key = prefix .. "fadeSource", type = "choice", label = "Faded opacity",
    desc = (o.desc and (o.desc .. " ") or "") .. "General: the opacity set on the General page. Own: a value just for this.",
    options = function()
      return { { "general", ("General · %d%%"):format(Fade:GeneralPercent()) }, { "custom", "Own" } }
    end,
    get = function(m) return own(m) and "custom" or "general" end,
    set = function(m, v)
      if v == "custom" and get(m, "fadedOpacity") == nil then set(m, "fadedOpacity", Fade:GeneralPercent()) end
      set(m, "fadeSource", v)
    end,
    isDefault = function(m) return not own(m) end,
    reset = function(m) ns.Settings:Set(m, source, "general") end,
    show = o.show, enable = o.enable, layout = o.layout, advanced = o.advanced,
  }
  slider = {
    key = prefix .. "fadedOpacity", type = "range", label = "Own faded opacity",
    min = 0, max = 80, step = 5, unit = "%",
    desc = "How visible it stays while faded. 0% hides it until it comes back.",
    get = percent,
    set = function(m, v) set(m, "fadedOpacity", v) end,
    isDefault = function(m) return percent(m) == Fade:GeneralPercent() end,
    reset = function(m) ns.Settings:Set(m, slider, Fade:GeneralPercent()) end,
    show = function(m) return own(m) and (not o.show or o.show(m)) end,
    enable = o.enable, layout = o.layout, advanced = o.advanced,
  }
  return source, slider -- two values: take them into locals before building the schema
end

--------------------------------------------------------------------------
-- Idle behaviour shared by the panels that rest and fade (chat, quest list,
-- loot feed, meter), so they all act alike:
--   fadeIdle   the one key and row for it (Fade.IdleRow), on by default: the panel
--              fades to the faded opacity after General "Fade after" (5 s)
--              of nothing, and comes back at once on hover or news. Off: always at
--              full strength.
--   eye        the same switch on the panel. It never opens or folds.
--   fold       a window that opened by itself (the meter in a fight) folds
--              back to its rest state FOLD s after it fades; one you opened
--              yourself stays until you fold it.
--   speed      back fast (IN), away slowly (OUT), alpha per second.
--------------------------------------------------------------------------

Fade.IN, Fade.OUT = 6, 1.2
Fade.DELAY = 5 -- seconds, when General has no "Fade after" yet
Fade.FOLD = 10  -- seconds after it fades, a window that opened by itself folds

-- General "Fade after": seconds of nothing before an idle panel fades
function Fade:Delay()
  local g = ns.db and ns.db.profile and ns.db.profile.general
  return (g and tonumber(g.fadeDelay)) or Fade.DELAY
end

-- one step of the shared fade, from current towards want
function Fade:Toward(current, want, elapsed)
  if current == want then return want end
  if want > current then return math.min(want, current + elapsed * Fade.IN) end
  return math.max(want, current - elapsed * Fade.OUT)
end

-- The "Fade when idle" row, the same for everything that fades. o: what (what fades,
-- "The chat"), back (what brings it back), eye = false (it has no eye button), padDefault.
function Fade.IdleRow(o)
  return {
    key = "fadeIdle", type = "toggle", label = "Fade when idle", default = true, padDefault = o.padDefault,
    desc = ("%s turns faint while nothing happens, and comes back at once %s. Off: always shown.%s")
      :format(o.what, o.back, o.eye == false and "" or " Same as its eye button."),
    pad = "own", -- no eye button with a pad: its settings have it
  }
end

-- The "Background opacity" row: the panel behind the text. o: default, desc.
function Fade.OpacityRow(o)
  o = o or {}
  return {
    key = "opacity", type = "range", label = "Background opacity", unit = "%",
    min = 0, max = 100, step = 5, default = o.default or 75,
    desc = o.desc or "The dark panel behind it.",
  }
end

-- The eye button: open, always shown; closed, fades when idle (module.db.fadeIdle). o:
--   module        whose setting it switches (through ns.Settings, so the page
--                 and OnSettingChanged follow)
--   get()         optional: is it always shown now?
--   after(on)     optional: called after a click
--   size          button size (default 20)
local eyes = {}
function Fade:Eye(parent, o)
  local get = o.get or function() return o.module.db.fadeIdle == false end
  local b = ns.Kit:IconButton(parent, "eye", nil, nil, nil, o.size or 20)
  function b.Paint() b.icon:SetTexture(ns.Kit.ICONS .. (get() and "eye" or "eye-off")) end
  local function hint()
    local on = get()
    ns.Hint:Show(b, on and "Always shown" or "Fades when idle",
      on and "Click: fade it when nothing happens" or "Click: always show it")
  end
  b:SetScript("OnClick", function()
    local on = not get()
    ns.Settings:Set(o.module, { key = "fadeIdle" }, not on)
    if o.after then o.after(on) end
    Fade:PaintEyes()
    hint()
  end)
  b:HookScript("OnEnter", hint)
  b:HookScript("OnLeave", function() ns.Hint:Hide(b) end)
  table.insert(eyes, b)
  b.Paint()
  return ns.Kit:MouseOnly(b)
end

function Fade:PaintEyes()
  for _, b in ipairs(eyes) do b.Paint() end
end

-- Fade:Watch(o): the eye, the quiet timer and the fold for one panel.
--   o.frame       what fades (its alpha)
--   o.module      the module (its settings hold fadeIdle and the faded opacity)
--   o.hovered()   under the mouse (default: o.frame:IsMouseOver())
--   o.busy()      optional: something is going on (a fight, a roll): awake
-- w:Wake()            something happened: full strength, timers restart
-- w:Changed()         a fade setting changed: seen at once, without the wait
-- w:Opened(byHand)    the window opened (by hand: it stays until folded by hand)
-- w:ShouldFold()      opened by itself, and quiet for the delay + FOLD s
-- Hover and timers are checked ten times a second; the alpha only animates
-- while it has somewhere to go.
function Fade:Watch(o)
  local w = { last = GetTime() }
  local frame = o.frame
  local hovered = o.hovered or function() return frame:IsMouseOver() end
  local target = 1
  local driver = CreateFrame("Frame")
  driver:Hide()
  driver:SetScript("OnUpdate", function(self, elapsed)
    local a = frame:GetAlpha()
    if a == target then self:Hide() return end
    frame:SetAlpha(Fade:Toward(a, target, elapsed))
  end)
  function w:Awake()
    return hovered() or (o.busy and o.busy()) or false
  end
  function w:Check()
    if not frame:IsVisible() then return end
    if self:Awake() then self.last = GetTime() end
    local quiet = GetTime() - self.last >= Fade:Delay()
    target = (o.module.db.fadeIdle == false or not quiet) and 1 or Fade:Alpha(o.module.db)
    if frame:GetAlpha() ~= target then driver:Show() end
  end
  function w:Wake()
    self.last = GetTime()
    self:Check()
  end
  function w:Changed()
    Fade:PaintEyes()
    self.last = math.min(self.last, GetTime() - Fade:Delay())
    self:Check()
  end
  function w:Opened(byHand)
    self.byHand = byHand and true or false
    self:Wake()
  end
  function w:ShouldFold()
    return not self.byHand and not self:Awake() and GetTime() - self.last >= Fade:Delay() + Fade.FOLD
  end
  C_Timer.NewTicker(0.1, function() w:Check() end)
  return w
end
