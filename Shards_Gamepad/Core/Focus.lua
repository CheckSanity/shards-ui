local ns = Shards -- the core's namespace (this file is part of a load-on-demand pack)

-- The element the pad is on, and how it shows: a window's own focus beside Blizzard's
-- (Pad:Hold), the marker, the glow of the window in focus, the tooltip's place.

local Pad = ns.Pad
local Focus = {}
Pad.Focus = Focus

-- focused, ringTarget, ringBusy, winTarget, winBusy, arrowHooked, arrowState
local state = {}

-- A window's own focus, beside Blizzard's: where Blizzard holds its cursor
-- still (the quest text page: A accepts at once) a window can still walk
-- its own elements with the D-pad. The marker, the hints and the tooltip
-- (OnEnter / OnLeave) follow it; it wins over SmartNavigation while shown.
-- (padEnter / padLeave on the element: instead of those, where they are Blizzard's code).
-- Pad:Hold(widget) / Pad:Hold(nil). It counts only while its own window has
-- the pad's focus: with LT / RT on another window that one's element leads.
function Pad:Hold(widget)
  local prev = self.held
  if prev == widget then return end
  self.held = widget
  self.heldWindow = widget and Pad.Windows.Of(widget) or nil
  if prev then
    if prev.SetKitFocus then pcall(prev.SetKitFocus, prev, false) end
    local leave = prev.padLeave or prev:GetScript("OnLeave")
    if leave then pcall(leave, prev) end
  end
  if widget then
    local enter = widget.padEnter or widget:GetScript("OnEnter")
    if enter then pcall(enter, widget) end
  end
  self:Changed()
end

-- the element the pad is on: a window's held one, else SmartNavigation's
-- current button (read only)
function Pad:Current()
  local held = self.held
  local focused = self:FocusedFrame()
  if held and held:IsVisible() and (not self.heldWindow or not focused or self.heldWindow == focused) then return held end
  -- a window we walk ourselves (Pad:Walk): Blizzard's current button there is
  -- one of its own, unseen under ours. Never an answer.
  if self:Walked(focused) or self.Fight.win then return nil end
  return self:NavButton()
end

-- the walk of a window we walk ourselves (Pad:Walk), while ours is up in it
function Pad:Walked(frame)
  local opts = Pad.Windows.Opts(frame)
  local walk = opts and opts.walk
  return walk and walk.opts.ui:IsVisible() and walk or nil
end

function Pad:IsFocused(widget)
  local current = self:Current()
  return current ~= nil and current == widget
end

-- what you see of a window: itself, or our view over one that keeps its own size
function Pad:View(window)
  local view = window.shardsRowView
  return view and view:IsShown() and view or window
end

-- With a pad there is no cursor to follow (it is hidden somewhere): a tooltip
-- for an element sits beside its window, its top level with the element, on
-- the side with room (DESIGN.md "Tooltips"). True when placed.
local TIP_W = 320 -- room a tooltip needs beside the window
function Pad:AnchorTooltip(tip, owner)
  if not (tip and owner and owner.GetRight and self:Live()) then return false end
  local window = owner
  while window:GetParent() and window:GetParent() ~= UIParent do window = window:GetParent() end
  window = self:View(window)
  local wl, wr, ol, or_ = window:GetLeft(), window:GetRight(), owner:GetLeft(), owner:GetRight()
  if not (wl and wr and ol and or_) then return false end
  if tip == GameTooltip or tip.SetOwner then tip:SetOwner(owner, "ANCHOR_NONE") end
  tip:ClearAllPoints()
  local right = UIParent:GetRight()
  if wr + TIP_W > right + 60 and wl < TIP_W and ol > TIP_W then
    -- a window nearly as wide as the screen (the map): beside the element
    -- itself, never on top of it
    tip:SetPoint("TOPRIGHT", owner, "TOPLEFT", -10, 0)
  elseif wr + TIP_W < right or wl - TIP_W < 0 then
    tip:SetPoint("TOPLEFT", owner, "TOPRIGHT", wr - or_ + 10, 0)
  else
    tip:SetPoint("TOPRIGHT", owner, "TOPLEFT", -(ol - wl) - 10, 0)
  end
  if tip.SetClampedToScreen then tip:SetClampedToScreen(true) end
  return true
end

-- Blizzard's arrow (SmartNavigation's Icon and Pointer) stays invisible while
-- our marker is on; General > "Focus marker" brings it back
-- (never in a window we walk: Blizzard's arrow would point at its own, unseen)
local function arrowHidden()
  if Pad:Walked(Pad:FocusedFrame()) then return true end
  return (ns.db and ns.db.profile.general.padMarker or "ring") ~= "arrow"
end

function Focus:QuietArrow()
  local arrow = Pad:NavArrow()
  if not arrow then return end
  local hidden = arrowHidden()
  if state.arrowHooked and state.arrowState == hidden then return end
  state.arrowState = hidden
  for _, part in ipairs(arrow) do
    if part.SetAlpha then
      part:SetAlpha(hidden and 0 or 1) -- the setting changed: now, not at Blizzard's next SetAlpha
      if not state.arrowHooked then
        hooksecurefunc(part, "SetAlpha", function(p, a)
          if a ~= 0 and arrowHidden() then p:SetAlpha(0) end
        end)
      end
    end
  end
  state.arrowHooked = true
end

-- The element in focus (DESIGN.md "Focus"): a widget that draws its own
-- focus (SetKitFocus) does; anything else, and rows that keep their own look
-- for the mouse (padShape), get a marker of their own. It fades in on the
-- element taking the focus and out on the one losing it: nothing moves
-- across the screen. Gold like the window in focus.
local FADE_IN, FADE_OUT = 0.15, 0.2

local LIFT = 0.07     -- wash over the element
local HALO = 0.20     -- halo strength (soft: on a small slot it must not bloom)
local ROW_FILL = 0.07 -- a focused row's fill

-- one marker: halo, wash and edge round an element, or for a list row
-- (padShape "row") DESIGN.md's row focus, a fill and a 2px bar on the left.
-- Gold (`windowFocus`); white while the cursor holds an item ("put it here");
-- `textMuted` on a button that can't be used.
local function buildMarker(host, row)
  local mk = { host = host, row = row }
  if row then
    mk.rowFill = host:CreateTexture(nil, "BACKGROUND")
    mk.rowFill:SetAllPoints()
    mk.rowBar = host:CreateTexture(nil, "ARTWORK")
    mk.rowBar:SetPoint("TOPLEFT")
    mk.rowBar:SetPoint("BOTTOMLEFT")
    mk.rowBar:SetWidth(2)
  else
    mk.halo = ns.Theme:CreateShadow(host, 3, false)
    mk.haloParts = { mk.halo:GetRegions() }
    mk.lift = host:CreateTexture(nil, "ARTWORK")
    mk.lift:SetAllPoints()
    mk.ring = ns.Theme:CreateRing(host)
  end

  function mk:SetState(state)
    if state == self.state then return end
    self.state = state
    local key = state == "holding" and "focus" or state == "disabled" and "textMuted" or "windowFocus"
    local r, g, b = ns.Theme:Color(key)
    if self.row then
      self.rowFill:SetColorTexture(r, g, b, state == "disabled" and 0.03 or ROW_FILL)
      self.rowBar:SetColorTexture(r, g, b, 1)
      return
    end
    for _, t in ipairs(self.haloParts) do t:SetVertexColor(r, g, b, HALO) end
    self.lift:SetColorTexture(r, g, b, state == "disabled" and 0 or LIFT)
    self.ring:SetColor(key, 0.9)
  end

  mk:SetState("focus")
  return mk
end

-- markers by element (made the first time it takes the focus). Our own rows
-- in a scrolled list carry theirs (padClip: the list clips it); anything
-- else, Blizzard's buttons included, gets one of ours laid over it.
local markers = setmetatable({}, { __mode = "k" })
local lit = {} -- those on the screen now: one in, one or two fading out

local function markerFor(w)
  local mk = markers[w]
  if mk then return mk end
  local host
  if w.padClip then
    host = CreateFrame("Frame", nil, w)
    host:SetFrameLevel(w:GetFrameLevel() + 3)
  else
    host = CreateFrame("Frame", nil, UIParent)
    -- above the element: its strata if that is higher (a menu), just over it
    local strata = w:GetFrameStrata()
    local high = strata == "FULLSCREEN_DIALOG" or strata == "TOOLTIP"
    host:SetFrameStrata(high and strata or "FULLSCREEN_DIALOG")
    if high then host:SetFrameLevel(w:GetFrameLevel() + 3) end
  end
  host:SetAllPoints(w.padMark or w) -- padMark: the part of it that is drawn, when that is smaller
  host:SetAlpha(0)
  host:Hide()
  mk = buildMarker(host, w.padShape == "row")
  markers[w] = mk
  return mk
end

function Focus:Mark(cur)
  local prev = state.focused
  if prev == cur then return end
  if prev and prev.SetKitFocus then pcall(prev.SetKitFocus, prev, false) end
  state.focused = cur
  local ringFor = cur and arrowHidden() and (cur.padShape or not cur.SetKitFocus) and cur or nil
  if cur and arrowHidden() and cur.SetKitFocus then pcall(cur.SetKitFocus, cur, true) end
  state.ringTarget = ringFor
  if ringFor then
    local mk = markerFor(ringFor)
    mk.host:Show()
    lit[ringFor] = mk
  end
end

-- the element's rect in UIParent's coordinates
function Focus.Rect(frame)
  local l, b, w, h = frame:GetScaledRect()
  if not (l and w) then return nil end
  local s = UIParent:GetEffectiveScale()
  return l / s, b / s, w / s, h / s
end

-- every frame: each marker towards 1 (its element has the focus) or 0
local function glide(elapsed)
  local target = state.ringTarget
  local busy = false
  for w, mk in pairs(lit) do
    local host = mk.host
    local on = w == target and w:IsVisible()
    if on then
      local disabled = w.IsEnabled and not w:IsEnabled()
      mk:SetState(GetCursorInfo() and "holding" or disabled and "disabled" or "focus")
    end
    local was = host:GetAlpha()
    local a = was
    -- the element itself gone (its window closed, a list scrolled it away):
    -- its marker goes at once, no fade left hanging in the air
    if not w:IsVisible() then a = 0 end
    if on then a = math.min(1, a + elapsed / FADE_IN) else a = math.max(0, a - elapsed / FADE_OUT) end
    if a ~= was then host:SetAlpha(a) end
    if a == 0 and w ~= target then
      host:Hide()
      lit[w] = nil
    else
      busy = true
    end
  end
  state.ringBusy = busy
end

--------------------------------------------------------------------------
-- The window in focus (DESIGN.md "Focus"): a soft gold glow round it (our
-- shadow in gold) and a faint gold edge, outside its bounds and just under
-- it. Each window has its own: it fades in on the window that takes the
-- focus and out on the one that loses it, nothing moves across the screen.
-- In place of Blizzard's gold FrameGlow on the windows Shards draws.
--------------------------------------------------------------------------

local WIN_FADE_IN, WIN_FADE_OUT = 0.25, 0.3
-- halo strength, edge strength, how many times the e3 shadow's reach
local WIN_PLAIN = { 0.22, 0.45, 1 }
local WIN_SKIN = { 0.65, 0.95, 2 } -- beside a skin's metal rim, over its dark painted shadow
local glows = setmetatable({}, { __mode = "k" })

local function glowFor(win)
  local g = glows[win]
  if g then return g end
  g = CreateFrame("Frame", nil, UIParent)
  g.halo = ns.Theme:CreateShadow(g, 3, false)
  g.ring = ns.Theme:CreateRing(g)
  g:SetAlpha(0)
  g:Hide()
  glows[win] = g
  return g
end

-- The edge the skin draws round a window (Theme:CreateShadow): on the window itself, on the panel
-- behind a Blizzard window (Skin:Window), or on our page over one (Pad:Walk). nil: a plain shadow
local function edgeOf(win)
  local opts = Pad.Windows.Opts(win)
  local ui = opts and opts.walk and opts.walk.opts.ui
  for _, host in ipairs({ win, win.skinPanel or false, ui or false, ui and ui.skinPanel or false }) do
    local art = host and host.shadow
    if art and art.Outset and art:IsVisible() then return art end
  end
end

-- Just under the window, in its strata. A skin's edge covers that place with its rim and the shadow
-- painted round it: there the glow starts outside the rim and lies over that shadow.
local function placeGlow(g, win)
  local art = edgeOf(win)
  local around = art or Pad:View(win)
  local out = art and art:Outset() * art:GetEffectiveScale() / g:GetEffectiveScale() or 0
  g:ClearAllPoints()
  g:SetPoint("TOPLEFT", around, "TOPLEFT", -out, out)
  g:SetPoint("BOTTOMRIGHT", around, "BOTTOMRIGHT", out, -out)
  g:SetFrameStrata(around:GetFrameStrata())
  -- (the halo is one level below g)
  g:SetFrameLevel(art and art:GetFrameLevel() + 2 or math.max(0, win:GetFrameLevel() - 1))
  local look = art and WIN_SKIN or WIN_PLAIN
  local r, gr, b = ns.Theme:Color("windowFocus")
  for _, t in ipairs({ g.halo:GetRegions() }) do t:SetVertexColor(r, gr, b, look[1]) end
  g.halo:SetScale(look[3]) -- (its pieces hang on g: only their reach grows)
  g.ring:SetColor("windowFocus", look[2])
end

-- every frame: each glow towards 1 (its window has the focus) or 0
local function winGlide(elapsed)
  local target = state.winTarget
  if target and target:IsVisible() then
    local g = glowFor(target)
    if not g:IsShown() then
      placeGlow(g, target)
      g:Show()
    end
  end
  local busy = false
  for win, g in pairs(glows) do
    if g:IsShown() then
      local want = (win == target and win:IsVisible()) and 1 or 0
      local was = g:GetAlpha()
      local a = was
      -- the window closed: its glow goes with it, at once
      if not win:IsVisible() then a = 0 end
      if want > a then a = math.min(1, a + elapsed / WIN_FADE_IN)
      elseif want < a then a = math.max(0, a - elapsed / WIN_FADE_OUT) end
      if a ~= was then g:SetAlpha(a) end
      if a == 0 and want == 0 then g:Hide() else busy = true end
    end
  end
  state.winBusy = busy
end

-- the window the glow goes to (nil: none)
function Focus:SetWindow(win) state.winTarget = win end

-- the window looks different now (Switch.lua): its glow is placed anew
function Focus:Replace(win)
  local g = glows[win]
  if g then g:SetAlpha(0); g:Hide() end
end

-- something is lit or still fading
function Focus:Busy()
  return (state.ringTarget or state.winTarget or state.ringBusy or state.winBusy) and true or false
end

-- every frame: a new focus is seen at once and the markers fade smoothly
function Focus:Update(cur, elapsed)
  if cur ~= state.focused then self:Mark(cur) end
  if state.ringTarget or state.ringBusy then glide(elapsed) end -- the elements' gold markers
  if state.winTarget or state.winBusy then winGlide(elapsed) end -- the windows' gold glow
end
