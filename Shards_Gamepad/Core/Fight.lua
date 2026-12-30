local ns = Shards -- the core's namespace (this file is part of a load-on-demand pack)

-- A window of ours that is open in a fight. Combat.lua closes them all as it starts, but one
-- opened after that (the bags, a corpse's loot) can't get the pad from Blizzard: its window
-- manager refuses addons until the fight ends (Bridge.lua queues the call). It would stand there
-- with no focus and no way to close it. So until then the pad is given to it from here:
--
--   the focus button   to the window, and back to the game
--   D-pad, A, Y, B     as always; LT / RT the next such window. The sticks stay the game's:
--                      you can run while the bags are open
--
-- The keys come through a frame that takes every press while it is shown (bindings can't change
-- in combat; showing a plain frame can). The window is walked by the code of Walk.lua: its own
-- walk, or for one Blizzard's navigation drives (bags, menus) one made here over its buttons.
-- Nothing secure: an item can't be used or equipped this way, only moved or destroyed.
--
-- A window takes the pad by itself only when the player opened it (spec.fight.take) or when it
-- comes from one that has it (a menu, a question): never the buttons you are fighting with.
--
--   spec.fight = { take = fn() -> bool, first = fn() -> widget, actions = fn(cur) }   (Pad:Attach)
--
-- When the rules are lifted Blizzard takes the window in as usual and this lets go.

local Pad = ns.Pad
local Fight = { win = nil } -- win: the window that has the pad from here
Pad.Fight = Fight

local order = {}  -- our windows opened in this fight, the latest last
local walks = setmetatable({}, { __mode = "k" }) -- [window] = the walk made here
local catcher, listener, watch
local pressed     -- when the focus button was last used: one press reaches only one of the two frames

function Fight:Holds(frame) return self.win ~= nil and self.win == frame end

-- open, and unknown to Blizzard's window manager
local function waiting(frame) return frame:IsVisible() and not Pad:IsListed(frame) end

local function latest()
  for i = #order, 1, -1 do
    if waiting(order[i]) then return order[i] end
    table.remove(order, i)
  end
end

function Fight:Count()
  local n = 0
  for _, f in ipairs(order) do if waiting(f) then n = n + 1 end end
  return n
end

-- the buttons of a window, top to bottom. Protected ones can't be pressed from here
local function collect(frame, out)
  for _, c in ipairs({ frame:GetChildren() }) do
    if c:IsVisible() and not c:IsProtected() then
      if c:IsObjectType("Button") and c:IsEnabled() and c:IsMouseEnabled() and (ns.Compat.Plain(c:GetWidth()) or 0) > 1 then
        out[#out + 1] = c
      end
      collect(c, out)
    end
  end
  return out
end

local function buttons(frame)
  local list, top, left = collect(frame, {}), {}, {}
  for _, b in ipairs(list) do top[b], left[b] = b:GetTop() or 0, b:GetLeft() or 0 end
  table.sort(list, function(a, b)
    if top[a] ~= top[b] then return top[a] > top[b] end
    return left[a] < left[b]
  end)
  return list
end

function Fight:Walk(frame)
  local opts = Pad.Windows.Opts(frame)
  if opts.walk then return opts.walk end
  local walk = walks[frame]
  if not walk then
    local spec = opts.fight or {}
    walk = Mixin({ window = frame, home = {}, t = 0, opts = {
      ui = frame, own = true,
      items = function() return buttons(frame) end,
      first = spec.first, actions = spec.actions,
      close = opts.close or function(f) f:Hide() end,
    } }, Pad.WalkMixin)
    walks[frame] = walk
  end
  return walk
end

local function give(frame)
  if Fight.win == frame then return end
  Fight.win = frame
  Pad:Hold(nil)
  if frame then Fight:Walk(frame).held = nil end
  catcher:SetShown(frame ~= nil)
  Pad:Changed()
end

-- who has the pad now: after a press, and every frame while a window of ours is open in a fight
local function settle()
  if not (Pad:Live() and Pad:Locked()) then
    wipe(order)
    give(nil)
    listener:Hide()
    watch:Hide()
    return
  end
  -- one of Blizzard's took the pad (a summons, a window of its own): it is Blizzard's
  if Fight.win and (Pad:BlizzardFocused() or not waiting(Fight.win)) then
    give(not Pad:BlizzardFocused() and latest() or nil)
  end
  listener:SetShown(not Fight.win and not Pad:BlizzardFocused() and latest() ~= nil)
  if not Fight.win and #order == 0 then watch:Hide() end -- the next one opened shows it again
end

local function isFocusKey(key)
  for _, k in ipairs(Pad:FocusKeys()) do if k == key then return true end end
  return false
end

local function another(step)
  local list, at = {}, 1
  for _, f in ipairs(order) do if waiting(f) then list[#list + 1] = f end end
  for i, f in ipairs(list) do if f == Fight.win then at = i end end
  local to = list[(at - 1 + step) % math.max(1, #list) + 1]
  if to then give(to) end
end

local function onPress(key)
  if isFocusKey(key) then
    if pressed ~= GetTime() then
      pressed = GetTime()
      give(nil)
    end
  elseif key == "PADLTRIGGER" or key == "PADRTRIGGER" then
    another(key == "PADRTRIGGER" and 1 or -1)
  elseif Fight.win then
    Fight:Walk(Fight.win):Press(key)
  end
  Pad:Changed()
  settle()
end

-- true: not for us, it goes on
local function onListen(_, key)
  if pressed == GetTime() or not isFocusKey(key) then return true end
  local win = latest()
  if not win or Pad:BlizzardFocused() then return true end
  pressed = GetTime()
  give(win)
  settle()
  return false
end

-- one of our windows opened (Pad:Window). stayed: open since before the fight, it only waits
function Fight:Shown(frame, stayed)
  if not (watch and Pad:Live() and Pad:Locked()) then return end
  for i = #order, 1, -1 do if order[i] == frame then table.remove(order, i) end end
  order[#order + 1] = frame
  watch:Show()
  local spec = Pad.Windows.Opts(frame).fight
  local take = not stayed and (self.win ~= nil or (spec and spec.take and spec.take())) or false
  if ns.Gamepad.Trace then
    ns.Gamepad:Trace("fight", stayed and "still open" or "opened", frame:GetName() or "?", take and "takes the pad" or "waits for the focus button")
  end
  if take and not Pad:BlizzardFocused() then give(frame) end
  settle()
end

-- where the focus button goes from here (the hint bar)
function Fight.FocusHint() return Pad:FocusKeys()[1], "Game" end

-- a fight has started and Combat.lua is done: whatever of ours didn't close, unknown to Blizzard
local function leftOpen()
  for _, f in ipairs(Pad.Windows.own) do
    if waiting(f) then Fight:Shown(f, true) end
  end
end

-- Pad:Adapt, at load: a frame can be told to pass presses on (or not) only out of combat
function Fight:Start()
  local function frame()
    local f = CreateFrame("Frame", nil, UIParent)
    f:SetFrameStrata("TOOLTIP") -- asked before the windows themselves
    f:Hide()
    return f
  end
  catcher, listener, watch = frame(), frame(), frame()
  catcher:EnableGamePadButton(true)
  catcher:SetPropagateKeyboardInput(false)
  catcher:SetScript("OnGamePadButtonDown", function(_, key)
    ns:SafeCall("Pad:fight", onPress, key)
    return false
  end)
  listener:EnableGamePadButton(true)
  listener:SetPropagateKeyboardInput(true)
  listener:SetScript("OnGamePadButtonDown", onListen)
  local ev = CreateFrame("Frame")
  ev:RegisterEvent("PLAYER_REGEN_DISABLED")
  ev:SetScript("OnEvent", function()
    C_Timer.After(0.2, function() ns:SafeCall("Pad:fight", leftOpen) end)
  end)
  watch:SetScript("OnUpdate", function(_, elapsed)
    ns:SafeCall("Pad:fight", settle)
    -- (a window's own walk ticks by itself)
    local walk = Fight.win and walks[Fight.win]
    if walk then ns:SafeCall("Pad:fight", walk.Tick, walk, elapsed) end
  end)
end
