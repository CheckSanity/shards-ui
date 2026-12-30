local ns = Shards -- the core's namespace (this file is part of a load-on-demand pack)

--------------------------------------------------------------------------
-- Walking a window ourselves (docs/PAD_FLOW.md 2a)
--
-- A Blizzard window whose content Shards draws (character, professions) can't
-- be left to SmartNavigation: it takes any Button of Blizzard's for a target,
-- unseen (alpha 0) and deaf to the mouse or not, and the window's own gamepad
-- code selects its hidden rows and clicks its hidden tabs. So there every key is
-- ours while the window has the pad's focus, over our elements only:
--
--   local walk = ns.Pad:Walk(frame, {
--     ui = our frame over Blizzard's,
--     items = fn() -> { widget, ... }     what can take the focus now
--     actions = fn(cur) -> { PAD3 = { "Label", fn }, ... }   the window's own
--     tabs = fn(step)                     LB / RB
--     back = fn() -> fn or nil, label     B: a step back first; nil: B closes
--     first = fn() -> widget              the focus on open and after Reset
--     covers = fn() -> { frame, ... }     Blizzard's parts under ours: out of its
--                                         navigation and deaf to the pad while ui shows
--     closeButton, closeWait, secure      as in Pad:Dress; so are when, footer (one page of a window)
--     asleep = fn() -> bool               Blizzard drives a part of the window itself
--                                         (the map): no key of ours, its own work
--     free = { "PADDLEFT" }               keys never taken (Blizzard's do the job)
--     scroll = fn() -> ScrollFrame        what the right stick scrolls (nil: the list in focus)
--     hints = fn(cur, asleep)             more labels for the hint bar
--     own = true, close = fn(window)      a window of ours, not one of Blizzard's: B
--                                         closes it with close (ui: a frame filling it)
--     tabsLabel, hintsInside              LB / RB's word (a function may say false: none now); hints inside a window
--                                         that reaches the bottom of the screen
--   })
--   walk:Focus(widget) · walk:Reset() (a new page: from its first element) ·
--   walk:Recover() (Blizzard made new parts: covers read again)
--
-- A widget may carry:
--   padActions(self) -> { PAD1 = { "Equip", fn }, PAD3 = ... }; without PAD1, A clicks it
--                           an action with hold = { "all 12", fn }: what holding the key does.
--                           Both run as the key is let go (the game takes it for a press)
--   padInfo = true          nothing for A to do (a stat: focus shows its help)
--   padFocus(self)          the focus landed on it (a list that shows its row's details)
--   padStep(self, step)     a row of a list that draws only what fits: the next
--                           row up / down (it scrolls); nil: leave the list.
--                           Pad:ListStep does it for a list or grid of ours
--   padSide(self, step)     left / right on it: true (done: a value changed), a widget
--                           to go to, nil: the nearest one there
--   padMargin = px          how much of what is above it shows with it (26)
--   padHome = key           coming back from the side returns to the last one
--                           focused among those with this key
--   padBeside = true        a column beside the page (its tabs): reached left / right only, never
--                           by up / down past the page's end
-- Rows in a ScrollFrame are scrolled into view (sf.padScroll(y): by the list's own
-- function, so its scroll thumb follows). Combat takes all pad bindings
-- of ours away (they can't be set there): the walk rests until it ends, but for a window
-- of ours opened during it (Fight.lua hands it the keys).
--------------------------------------------------------------------------

local Pad = ns.Pad

local DIRS = { PADDUP = { 0, 1 }, PADDDOWN = { 0, -1 }, PADDLEFT = { -1, 0 }, PADDRIGHT = { 1, 0 } }
local HOLD_FIRST, HOLD_REPEAT = 0.35, 0.11
local HOLD_ACTION = 0.6 -- a key held this long does its action's "hold"
-- Blizzard binds these to its hidden page in such a window: kept quiet
local MUTED = { "PADRSTICK", "PADFORWARD", "PADBACK" }

local WalkMixin = {}
Pad.WalkMixin = WalkMixin -- (Fight.lua)

-- left, right, bottom, top on the screen
local function edges(w)
  local l, b, width, h = w:GetScaledRect()
  if not (l and b and width and h) then return nil end
  return l, l + width, b, b + h
end

local function scrollerOf(w, ui)
  local p = w:GetParent()
  while p and p ~= ui do
    if p:IsObjectType("ScrollFrame") then return p end
    p = p:GetParent()
  end
end

local function inView(w, sf)
  if not sf then return true end
  local _, _, b, t = edges(w)
  local _, _, sb, st = edges(sf)
  if not (b and sb) then return false end
  local y = (b + t) / 2
  return y > sb and y < st
end

function WalkMixin:Items()
  local out = {}
  for _, w in ipairs(self.opts.items() or {}) do
    if w:IsVisible() and edges(w) then out[#out + 1] = w end
  end
  return out
end

-- the nearest element from a rect in a direction; keep(w): which ones count
local function nearest(list, cur, l, r, b, t, dx, dy, keep)
  local best, score
  for _, w in ipairs(list) do
    if w ~= cur and keep(w) then
      local wl, wr, wb, wt = edges(w)
      local gap, off
      if dx ~= 0 then
        gap = dx > 0 and wl - r or l - wr
        off = math.max(0, wb - t, b - wt)
      else
        gap = dy > 0 and wb - t or b - wt
        off = math.max(0, wl - r, l - wr)
      end
      if gap > -2 then
        -- straight on first; ties (cells under a wide row) by their middles
        local mid = dx ~= 0 and math.abs((wb + wt) - (b + t)) or math.abs((wl + wr) - (l + r))
        local s = math.max(0, gap) + off * 2 + mid * 0.02
        if not score or s < score then best, score = w, s end
      end
    end
  end
  return best
end

function WalkMixin:Reveal(w)
  local sf = scrollerOf(w, self.opts.ui)
  if not sf then return end
  local _, _, b, t = edges(w)
  local _, _, sb, st = edges(sf)
  if not (b and sb) then return end
  local scale = sf:GetEffectiveScale()
  local margin = (w.padMargin or 26) * scale -- a heading over the row shows too
  local move = 0
  if t + margin > st then move = -(t + margin - st)
  elseif b - 26 * scale < sb then move = sb - (b - 26 * scale) end
  if move == 0 then return end
  local child = sf:GetScrollChild()
  local range = math.max(0, (ns.Compat.Plain(child and child:GetHeight()) or 0) - (ns.Compat.Plain(sf:GetHeight()) or 0))
  local y = math.max(0, math.min(range, sf:GetVerticalScroll() + move / scale))
  if sf.padScroll then sf.padScroll(y) else sf:SetVerticalScroll(y) end
end

-- still: where the list stands is right (the right stick is scrolling it)
function WalkMixin:Focus(w, still)
  if not w then return end
  if w ~= self.at then self.pressing = nil end
  self.at = w
  if w.padHome then self.home[w.padHome] = w end
  if not still then self:Reveal(w) end
  self.spot = { edges(w) }
  if not self:Awake() then return end
  if not w.padPrompt then w.padPrompt = function(x) return self:Prompt(x) end end
  local new = Pad.held ~= w
  Pad:Hold(w)
  if new and w.padFocus then w:padFocus() end
end

-- Blizzard's parts under ours: SmartNavigation passes them over and they take no
-- pad buttons; given back when its own page shows instead of ours
local function deaf(frame, saved, depth)
  if depth > 8 then return end
  if frame.EnableGamePadButton and frame.IsGamePadButtonEnabled and frame:IsGamePadButtonEnabled() then
    if pcall(frame.EnableGamePadButton, frame, false) then saved[#saved + 1] = frame end
  end
  for _, c in ipairs({ frame:GetChildren() }) do deaf(c, saved, depth + 1) end
end

function WalkMixin:CoverParts()
  if self.hidden or not self.opts.covers then return end
  self.hidden = self.kept or { marked = {}, deaf = {} }
  self.kept = nil
  for _, f in ipairs(self.opts.covers()) do
    if f.GetChildren and f ~= self.opts.ui then
      if not (f.smartNavigationIgnored or f.smartNavigationIgnoredDontPropagate) then
        Pad:Ignore(f)
        self.hidden.marked[#self.hidden.marked + 1] = f
      end
      deaf(f, self.hidden.deaf, 0)
    end
  end
end

function WalkMixin:Recover()
  self.kept, self.hidden = self.hidden or self.kept, nil
end

function WalkMixin:UncoverParts()
  local h = self.hidden or self.kept
  if not h or InCombatLockdown() then return end
  self.hidden, self.kept = nil, nil
  for _, f in ipairs(h.marked) do Pad:Unignore(f) end
  for _, f in ipairs(h.deaf) do pcall(f.EnableGamePadButton, f, true) end
end

-- a new page: the focus starts from its first element
function WalkMixin:Reset()
  if self.at and Pad.held == self.at then Pad:Hold(nil) end
  self.at, self.spot = nil, nil
  wipe(self.home)
end

function WalkMixin:Asleep()
  return self.opts.asleep ~= nil and self.opts.asleep() and true or false
end

function WalkMixin:Awake()
  return Pad:Live() and not Pad:IsAside() and (not InCombatLockdown() or Pad.Fight:Holds(self.window))
    and self.opts.ui:IsVisible() and Pad:HasFocus(self.window) and not self:Asleep()
end

-- the element in focus is gone (a page drawn anew): the nearest to where it
-- was, else the page's first
function WalkMixin:Restore()
  local list = self:Items()
  if #list == 0 then self.at = nil return end
  local spot, best, score = self.spot, nil, nil
  if spot and spot[1] then
    for _, w in ipairs(list) do
      if not w.padBeside and inView(w, scrollerOf(w, self.opts.ui)) then
        local l, r, b, t = edges(w)
        local d = math.abs((l + r) - (spot[1] + spot[2])) + math.abs((b + t) - (spot[3] + spot[4]))
        if not score or d < score then best, score = w, d end
      end
    end
  end
  self:Focus(best or (self.opts.first and self.opts.first()) or list[1])
end

-- The right stick: scrolls the list or text the focus is in (opts.scroll() ->
-- ScrollFrame: that one instead). The focus stays where it is until it is
-- scrolled out of sight, then goes to the nearest row still in view.
local SCROLL_SPEED = 900 -- units a second, stick pushed all the way
function WalkMixin:Scroll(push, elapsed)
  if not self:Awake() then return end
  local ui, cur = self.opts.ui, self.at
  if not (cur and cur:IsVisible()) then return end
  local sf = self.opts.scroll and self.opts.scroll()
  if not sf and cur.padStep then
    -- a list that draws only the rows that fit: line by line
    local step = Pad.Sticks:Every(push, elapsed)
    if step then self:Move(0, -step) end
    return
  end
  local mine = scrollerOf(cur, ui)
  sf = sf or mine
  if not (sf and sf:IsVisible()) then return end
  local child = sf:GetScrollChild()
  local range = math.max(0, (ns.Compat.Plain(child and child:GetHeight()) or 0) - (ns.Compat.Plain(sf:GetHeight()) or 0))
  local was = sf:GetVerticalScroll()
  local y = math.max(0, math.min(range, was + push * SCROLL_SPEED * elapsed))
  if y == was then return end
  if sf.padScroll then sf.padScroll(y) else sf:SetVerticalScroll(y) end
  if sf ~= mine or inView(cur, sf) then return end
  local _, _, b, t = edges(cur)
  local best, score
  for _, w in ipairs(self:Items()) do
    if w ~= cur and scrollerOf(w, ui) == sf and inView(w, sf) then
      local _, _, wb, wt = edges(w)
      local d = math.abs((wb + wt) - (b + t))
      if not score or d < score then best, score = w, d end
    end
  end
  if best then self:Focus(best, true) end
end

function WalkMixin:Move(dx, dy)
  if not self:Awake() then return end
  local ui = self.opts.ui
  local cur = self.at
  local list = self:Items()
  if #list == 0 then return end
  if not (cur and cur:IsVisible()) then return self:Restore() end
  if dy ~= 0 and cur.padStep then
    local to = cur:padStep(-dy)
    if to then
      if to == cur then Pad:Hold(nil) end -- the same row with another line in it: shown again
      return self:Focus(to)
    end
  end
  if dx ~= 0 and cur.padSide then
    local to = cur:padSide(dx)
    if to == true then return end
    if to then return self:Focus(to) end
  end
  local l, r, b, t = edges(cur)
  if not l then return self:Restore() end
  local mine = scrollerOf(cur, ui)
  local to
  -- within its own scrolled list first, what is scrolled away included
  if mine then
    to = nearest(list, cur, l, r, b, t, dx, dy, function(w)
      if scrollerOf(w, ui) ~= mine then return false end
      if dx == 0 then return true end
      local _, _, wb, wt = edges(w)
      return wb < t and wt > b -- sideways: only on the same line
    end)
  end
  -- then the rest of the window, as far as it can be seen
  if not to then
    to = nearest(list, cur, l, r, b, t, dx, dy, function(w)
      if dy ~= 0 and w.padBeside then return false end
      local sf = scrollerOf(w, ui)
      return not (sf and sf == mine) and inView(w, sf)
    end)
    local home = to and dx ~= 0 and to.padHome and to.padHome ~= cur.padHome and self.home[to.padHome]
    if home and home:IsVisible() and inView(home, scrollerOf(home, ui)) then to = home end
  end
  if to then self:Focus(to) end
end

-- what the pad's buttons do on an element: its own actions over the window's
function WalkMixin:Actions(cur)
  local out = {}
  for key, a in pairs(self.opts.actions and self.opts.actions(cur) or {}) do out[key] = a end
  if cur then
    for key, a in pairs(cur.padActions and cur:padActions() or {}) do out[key] = a end
    if not out.PAD1 and not cur.padInfo and cur.Click and not (cur.IsEnabled and not cur:IsEnabled()) then
      out.PAD1 = { "Select", function() cur:Click("LeftButton") end }
    end
  end
  return out
end

function WalkMixin:Prompt(w)
  local list = {}
  local actions = w.padActions and w:padActions() or {}
  for _, key in ipairs({ "PAD1", "PAD3", "PAD4" }) do
    if actions[key] then list[#list + 1] = { key, actions[key][1] } end
  end
  return list
end

function WalkMixin:Press(key)
  self.pressing = nil -- another key: the one held does nothing
  local dir = DIRS[key]
  if dir then
    self.held, self.wait = key, HOLD_FIRST
    return self:Move(dir[1], dir[2])
  end
  if key == "PADLSHOULDER" or key == "PADRSHOULDER" then
    if self.opts.tabs then self.opts.tabs(key == "PADRSHOULDER" and 1 or -1) end
    return
  end
  if key == "PAD2" then
    local back = self.opts.back and self.opts.back()
    if GetCursorInfo() then ClearCursor() elseif back then back()
    elseif self.opts.own then self.opts.close(self.window) end
    return
  end
  local cur = self.at
  local a = self:Actions(cur and cur:IsVisible() and cur or nil)[key]
  if not (a and a[2]) then return end
  if a.hold then self.pressing = { key = key, action = a, since = GetTime(), up = 0 }
  else a[2]() end
end

-- how far the key held is (0 to 1); nil: none is
function WalkMixin:Progress()
  local p = self.pressing
  return p and math.min(1, (GetTime() - p.since) / HOLD_ACTION) or nil
end

-- a key let go: what it does on a press, or held long enough
function WalkMixin:Release(key)
  local p = self.pressing
  if not (p and p.key == key) then return end
  self.pressing = nil
  local held = GetTime() - p.since - p.up >= HOLD_ACTION
  local fn = held and p.action.hold[2] or p.action[2]
  fn()
end

function WalkMixin:Hints(cur)
  local h = {}
  local asleep = self:Asleep()
  for key, label in pairs(self.opts.hints and self.opts.hints(cur, asleep) or {}) do h[key] = label end
  if asleep then return h end
  local tabs = self.opts.tabsLabel or "Tabs"
  if type(tabs) == "function" then tabs = tabs() end -- (false: none on this page)
  if not self.opts.ui:IsVisible() then
    if self.opts.tabs then h.PADLSHOULDER, h.PADRSHOULDER = "", tabs end
    return h
  end
  if InCombatLockdown() and not Pad.Fight:Holds(self.window) then return h end -- our keys rest: only B (Blizzard's) is left
  for key, a in pairs(self:Actions(cur)) do
    h[key] = a[1]
    if a.hold then
      local full = self.pressing and self.pressing.key == key and self:Progress() == 1
      h[key] = full and "Release: " .. a.hold[1] or a[1] .. " · hold: " .. a.hold[1]
    end
  end
  if self.opts.tabs and tabs then h.PADLSHOULDER, h.PADRSHOULDER = "", tabs end
  local back, label = nil, nil
  if self.opts.back then back, label = self.opts.back() end
  -- (a label without a function: that step back is Blizzard's own B)
  if (back or label) and not GetCursorInfo() then h.PAD2 = label or "Back" end
  return h
end

function WalkMixin:Tick(elapsed)
  if not self:Awake() then
    self.held, self.pressing = nil, nil
    if self.at and Pad.held == self.at then Pad:Hold(nil) end -- back on it when the window has focus again
    return
  end
  self:CoverParts()
  -- a direction held down goes on, like a key
  if self.held then
    if IsKeyDown(self.held) then
      self.wait = self.wait - elapsed
      if self.wait <= 0 then
        self.wait = HOLD_REPEAT
        local dir = DIRS[self.held]
        self:Move(dir[1], dir[2])
      end
    else
      self.held = nil
    end
  end
  -- let go without a word (in a fight there is no binding to tell)
  local p = self.pressing
  if p and not IsKeyDown(p.key) then
    p.up = p.up + elapsed
    if p.up > 0.15 then self:Release(p.key) end
  end
  self.t = self.t + elapsed
  if self.t < 0.05 then return end
  self.t = 0
  local at = self.at
  if not (at and at:IsVisible()) then
    if at and Pad.held == at then Pad:Hold(nil) end
    return self:Restore()
  end
  if Pad.held ~= at then return self:Focus(at) end
  -- Blizzard's code selected one of its hidden buttons and shows its tooltip:
  -- ours again (the same OnEnter)
  local owner = GameTooltip:IsShown() and GameTooltip:GetOwner()
  if owner and owner ~= at then
    local p = owner
    while p and p ~= self.opts.ui and p ~= self.window do p = p:GetParent() end
    if p == self.window then
      local enter = at:GetScript("OnEnter")
      if enter then pcall(enter, at) end
    end
  end
end

-- padStep for a list of ours that draws only what fits, one or more columns wide:
-- list = { rows (left to right, line by line), cols, lines (that fit), offset, maxOffset (in lines) },
-- fill() draws it anew. The row a line up / down in the same column (or the nearest to its left);
-- lines with nothing to focus (headings) are stepped over; at the edge it scrolls. nil: the list ends here.
function Pad:ListStep(list, row, step, fill)
  local cols, lines = list.cols or 1, list.lines or 0
  local at
  for i, r in ipairs(list.rows) do if r == row then at = i break end end
  if not at or lines < 1 then return nil end
  local line, col = math.floor((at - 1) / cols), (at - 1) % cols
  local function on(n)
    for c = col, 0, -1 do
      local r = list.rows[n * cols + c + 1]
      if r and r:IsShown() then return r end
    end
    for c = col + 1, cols - 1 do
      local r = list.rows[n * cols + c + 1]
      if r and r:IsShown() then return r end
    end
  end
  local to, scrolled = line + step, false
  while true do
    if to < 0 or to >= lines then
      local offset = math.max(0, math.min(list.maxOffset or 0, list.offset + step))
      if offset == list.offset then break end
      list.offset, scrolled = offset, true
      fill()
      line, to = line - step, to - step
    end
    local r = on(to)
    if r then return r end
    to = to + step
  end
  -- (only headings came into view: the same line, where it is now)
  return scrolled and on(line) or nil
end

function Pad:Walk(window, opts)
  local walk = CreateFrame("Frame", nil, opts.ui)
  Mixin(walk, WalkMixin)
  walk.window, walk.opts, walk.home, walk.t = window, opts, {}, 0
  -- none of ours for Blizzard's navigation (it would hover them beside our own
  -- focus); its hidden parts are the caller's to Ignore
  self:Ignore(opts.ui)
  local keys = {}
  local function press(key) walk:Press(key) end
  local function released(key) walk:Release(key) end
  local function progress() return walk:Progress() end
  for key in pairs(DIRS) do keys[key] = press end
  for _, key in ipairs({ "PAD1", "PAD3", "PAD4", "PADLSHOULDER", "PADRSHOULDER" }) do keys[key] = press end
  for _, key in ipairs(MUTED) do keys[key] = function() end end
  for _, key in ipairs(opts.free or {}) do keys[key] = nil end
  local none = {}
  local withBack = { PAD2 = press }
  for key, fn in pairs(keys) do withBack[key] = fn end
  -- a page of Blizzard's own is up instead of ours: only the tabs are ours
  local tabsOnly = { PADLSHOULDER = press, PADRSHOULDER = press }
  local function stepsBack() return (opts.back and opts.back()) ~= nil end
  if opts.own then
    -- ours: every key a binding, B too. A frame taking pad presses itself swallows
    -- the press after one it handled; only in combat, without bindings, it does.
    self:Window(window, {
      walk = walk,
      released = released,
      progress = progress,
      hints = function(cur) return walk:Hints(cur) end,
      hintsInside = opts.hintsInside,
      keys = function() return withBack end,
      secure = opts.secure,
      close = opts.close,
      combatOnly = true,
    })
  else
  self:Dress(window, {
    walk = walk,
    released = released,
    progress = progress,
    when = opts.when,
    footer = opts.footer,
    hints = function(cur) return walk:Hints(cur) end,
    hintsInside = opts.hintsInside,
    keys = function()
      if walk:Asleep() then return none end
      if not opts.ui:IsVisible() then return tabsOnly end
      return (GetCursorInfo() or stepsBack()) and withBack or keys
    end,
    secure = opts.secure,
    closeButton = opts.closeButton,
    closeWait = function()
      if not opts.ui:IsVisible() or walk:Asleep() then return true end -- Blizzard's own B
      return stepsBack() or (opts.closeWait and opts.closeWait()) or false
    end,
  })
  end
  -- Blizzard's code selects its unseen buttons and shows their tooltips: never
  if ns.Tips and ns.Tips.AddFilter then
    ns.Tips:AddFilter(function(tip)
      if tip ~= GameTooltip or not (Pad:Live() and opts.ui:IsVisible()) or walk:Asleep() then return false end
      local p = tip:GetOwner()
      while p and p ~= opts.ui and p ~= window do p = p.GetParent and p:GetParent() end
      return p == window
    end)
  end
  self:StickWalk(opts.ui, window, {
    step = function(step) walk:Move(0, -step) end,
    side = function(step) walk:Move(step, 0) end,
    scroll = function(push, elapsed) walk:Scroll(push, elapsed) end,
    awake = function() return walk:Awake() end,
  })
  walk:SetScript("OnUpdate", function(w, elapsed) ns:SafeCall("Pad:walk", w.Tick, w, elapsed) end)
  opts.ui:HookScript("OnHide", function()
    walk.held = nil
    if walk.at and Pad.held == walk.at then Pad:Hold(nil) end
    if window:IsVisible() then walk:UncoverParts() end
  end)
  return walk
end
