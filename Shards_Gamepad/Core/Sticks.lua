local ns = Shards -- the core's namespace (this file is part of a load-on-demand pack)

-- The sticks in our windows (docs/REFACTOR.md 4 "Sticks").
--
-- While a window of ours has the pad's focus the sticks are ours: the left one
-- moves the focus, the right one scrolls, and the game doesn't hear them, so the
-- character stands still and the camera doesn't turn.
--
--   ns.Pad:StickWalk(owner, window, {
--     step = fn(-1 / 1)        left stick up / down, repeating while held
--     side = fn(-1 / 1)        left / right (a grid, not a list)
--     scroll = fn(push, dt)    right stick, -1 (up) to 1 (down), every frame while
--                              pushed; "step": it steps like the left one;
--                              nil: the right stick is left alone
--     awake = fn() -> bool     rest while false (Blizzard drives this part)
--   })
--   Works while `owner` is visible and `window` has the pad's focus.
--
-- Taking a stick is what Blizzard's InputAxisBinding does: a frame with
-- EnableGamePadStick whose OnGamePadStick returns false ("handled"). It listens
-- while a window of ours has the focus, and the values come with the event. The
-- pad's state (C_GamePad.GetDeviceMappedState, a big table) is read as it starts
-- to listen, and now and then while a stick is pushed, should an event be lost.
--
-- Nothing of this runs while the pad plays the game: the frame is hidden.
--
-- A stick changes hands only in the middle. One already pushed when a window
-- opens stays the game's until it is let go: were the game to miss the "back in
-- the middle", the character would run on. One still pushed when a window closes
-- stays ours until then, so the character doesn't jump. Combat is the exception:
-- both go back at once.

local Plain = ns.Compat.Plain
local Pad = ns.Pad

local Sticks = { walks = {}, stats = { taken = 0, held = 0, moved = 0 } }
Pad.Sticks = Sticks

local DEAD, FIRST, REPEAT, FAST = 0.35, 0.32, 0.11, 0.05
local MIDDLE = 0.05      -- less than this is "let go"
local SETTLE = 0.05      -- seconds in the middle before a stick changes hands
local SCROLL_DEAD = 0.2
local CHECK = 0.25       -- a pushed stick is compared with the pad's state this often

-- the client's names for them (StickIndexToConfigName), and their usual places
local NAMES = { Movement = 1, Camera = 2 }
local sticks = {
  Movement = { x = 0, y = 0, still = 0, ours = false },
  Camera = { x = 0, y = 0, still = 0, ours = false },
}

local frame = CreateFrame("Frame")
frame:SetFrameStrata("TOOLTIP") -- asked before Blizzard's own listener
frame:Hide()

local function read()
  local pad = C_GamePad
  local id = pad and pad.GetActiveDeviceID and pad.GetActiveDeviceID()
  -- the active device, or the default one (the ID can be missing: then the call takes none)
  local state = pad and pad.GetDeviceMappedState and ((id and pad.GetDeviceMappedState(id)) or pad.GetDeviceMappedState())
  local list = state and state.sticks or {}
  for name, s in pairs(sticks) do
    local found
    for i = 1, #list do
      -- (0 based; the mapped state may list the same stick again further on)
      if pad.StickIndexToConfigName and pad.StickIndexToConfigName(i - 1) == name then found = list[i] break end
    end
    found = found or list[NAMES[name]]
    s.x = found and Plain(found.x) or 0
    s.y = found and Plain(found.y) or 0
  end
end

local function follow(elapsed)
  local pushed = false
  for _, s in pairs(sticks) do
    if math.max(math.abs(s.x), math.abs(s.y)) < MIDDLE then
      s.still = s.still + elapsed
    else
      s.still, pushed = 0, true
    end
  end
  Sticks.unchecked = pushed and (Sticks.unchecked or 0) + elapsed or 0
  if Sticks.unchecked >= CHECK then
    Sticks.unchecked = 0
    read()
  end
end

-- the bar editor is up over a window: the sticks do nothing, the character stands still
local function nothing() end
local mute = { step = nothing, side = nothing, scroll = nothing }

-- the walk that has the pad now
local function current()
  if InCombatLockdown() or Sticks.fighting or not Pad:Live() then return nil end
  if Pad:IsAside() then return mute end
  for _, w in ipairs(Sticks.walks) do
    if w.owner:IsVisible() and Pad:HasFocus(w.window) and (not w.awake or w.awake()) then return w end
  end
end

local function listen(on)
  if Sticks.listening == on or InCombatLockdown() or not frame.EnableGamePadStick then return end
  Sticks.listening = on
  frame:EnableGamePadStick(on)
  if on then read() end -- one may be pushed already
end

-- false: handled, the game doesn't get it
frame:SetScript("OnGamePadStick", function(_, name, x, y)
  local s = sticks[name]
  if not s then return true end
  s.x, s.y = Plain(x) or 0, Plain(y) or 0
  if not s.ours then return true end
  Sticks.stats.taken = Sticks.stats.taken + 1
  return false
end)

local function release()
  for _, s in pairs(sticks) do s.ours, s.dir, s.still = false, nil, 0 end
end

local function handOver(s, want)
  if s.ours ~= want and s.still >= SETTLE then s.ours, s.dir = want, nil end
end

-- one step at the push, then repeating while held, faster the further it is pushed
local function steps(s, onStep, onSide, elapsed)
  local side = onSide ~= nil and math.abs(s.x) > math.abs(s.y)
  local push = side and s.x or -s.y -- stick up = list up
  if math.abs(push) <= DEAD then s.dir = nil return end
  local step = push > 0 and 1 or -1
  local dir = side and step * 2 or step
  if dir ~= s.dir then
    s.dir, s.wait = dir, FIRST
  else
    s.wait = s.wait - elapsed
    if s.wait > 0 then return end
    s.wait = math.abs(push) > 0.85 and FAST or REPEAT
  end
  ns:SafeCall("Pad:stick", side and onSide or onStep, step)
end

-- Does the character really stand still? Counted for /shards pad: the left stick
-- held in a list for half a second, and whether the player was moving then.
local function watch(elapsed)
  local s = sticks.Movement
  if not s.ours or math.max(math.abs(s.x), math.abs(s.y)) < 0.5 then s.held = 0 return end
  local before = s.held or 0
  s.held = before + elapsed
  if before < 0.5 and s.held >= 0.5 and not (UnitOnTaxi and UnitOnTaxi("player")) then
    local stats = Sticks.stats
    local speed = GetUnitSpeed and Plain((GetUnitSpeed("player")))
    stats.held = stats.held + 1
    if speed and speed > 0 then stats.moved = stats.moved + 1 end
    ns.Gamepad:Trace("stick held in a window: x", ("%.2f y %.2f"):format(s.x, s.y),
      "| player speed", tostring(speed), "| events taken", stats.taken)
  end
end

-- the pad is in a window (or the bar editor is up over one): a walk may want the sticks any moment
local function needed()
  return not InCombatLockdown() and not Sticks.fighting and Pad:Live() and (Pad:UIFocused() or Pad:IsAside())
end

local function wake()
  if needed() then frame:Show() end
end

frame:SetScript("OnUpdate", function(_, elapsed)
  local w = current()
  local left, right = sticks.Movement, sticks.Camera
  if not (w or left.ours or right.ours) then
    left.still, right.still = 0, 0
    listen(false)
    if not needed() then frame:Hide() end
    return
  end
  listen(true)
  follow(elapsed)
  if w ~= Sticks.at then
    -- another window: a held stick doesn't go on in it
    Sticks.at = w
    left.dir, right.dir = nil, nil
  end
  handOver(left, w ~= nil)
  handOver(right, w ~= nil and w.scroll ~= nil)
  if not w then return end
  if left.ours then steps(left, w.step, w.side, elapsed) end
  if right.ours and w.scroll then
    if w.scroll == "step" then
      steps(right, w.step, nil, elapsed)
    elseif math.abs(right.y) > SCROLL_DEAD then
      ns:SafeCall("Pad:scroll", w.scroll, -right.y, elapsed)
    else
      right.dir = nil -- let go: the next push starts at once (Sticks:Every)
    end
  end
  watch(elapsed)
end)

-- the last moment before lockdown: the player has to be able to move
frame:RegisterEvent("PLAYER_REGEN_DISABLED")
frame:RegisterEvent("PLAYER_REGEN_ENABLED")
frame:SetScript("OnEvent", function(_, event)
  Sticks.fighting = event == "PLAYER_REGEN_DISABLED"
  if Sticks.fighting then
    release()
    listen(false)
  else
    wake()
  end
end)

function Pad:StickWalk(owner, window, opts)
  local w = { owner = owner, window = window, step = opts.step, side = opts.side, scroll = opts.scroll, awake = opts.awake }
  if #Sticks.walks == 0 then Pad:OnChange(wake) end
  table.insert(Sticks.walks, w)
  wake()
  return w
end

-- the repeat of a stick held on "scroll by steps" (Pad:Walk, a list that draws
-- only the rows that fit): push and elapsed as `scroll` gets them
function Sticks:Every(push, elapsed)
  local s = sticks.Camera
  local dir = push > 0 and 1 or -1
  if s.dir == dir then
    s.wait = s.wait - elapsed
    if s.wait > 0 then return nil end
    s.wait = math.abs(push) > 0.85 and FAST or REPEAT
  else
    s.dir, s.wait = dir, FIRST
  end
  return dir
end

-- for the probe (/shards pad)
function Sticks:Describe()
  local st = self.stats
  return ("sticks: can take %s | left %s, right %s | events taken %d | held in a list %d, player moving in %d of them"):format(
    frame.EnableGamePadStick and "yes" or "no", sticks.Movement.ours and "ours" or "game",
    sticks.Camera.ours and "ours" or "game", st.taken, st.held, st.moved)
end
