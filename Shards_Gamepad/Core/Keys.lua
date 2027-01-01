local ns = Shards -- the core's namespace (this file is part of a load-on-demand pack)

-- The pad's keys as override bindings while a window has focus, and the secure buttons
-- they press. All of it out of combat: before lockdown the bindings go.

local Pad = ns.Pad
local Keys = {}
Pad.Keys = Keys

local owner, lastClaim -- the frame the bindings are on, when a lost key was taken back
local bound = {}       -- [key] = the action it is bound to
local function bindOwner()
  owner = owner or CreateFrame("Frame")
  return owner
end

-- X / Y as secure clicks on the focused element (e.g. a bag item's right click
-- = use / equip): an override binding on the window itself, set out of combat
-- while it has focus, cleared before combat (PLAYER_REGEN_DISABLED runs first)
-- A window's own pad keys as bindings (opts.keys = { PADDUP = fn, ... }), the
-- way Blizzard's gamepad UI does it: while the window has focus each key is
-- bound to a named button of ours whose click runs fn. Nothing of ours takes
-- the pad's presses, so every other key (B: Blizzard's Back) reaches
-- Blizzard untouched. (A frame of ours taking presses swallowed B: its
-- pass-through is read before its handler runs, trace 2026-12-21.)
local keyButtons, keyHandlers, keyReleases = {}, {}, {} -- (released: opts.released(key), Walk.lua's hold)
local function keyButton(key)
  local b = keyButtons[key]
  if b then return b end
  local n = 0
  for _ in pairs(keyButtons) do n = n + 1 end
  b = CreateFrame("Button", "ShardsPadKeyButton" .. (n + 1), UIParent)
  b:SetSize(1, 1)
  b:EnableMouse(false)
  b:RegisterForClicks("AnyDown", "AnyUp")
  b:SetScript("OnClick", function(_, _, down)
    local fn
    if down == false then fn = keyReleases[key] else fn = keyHandlers[key] end
    if fn then
      ns:SafeCall("Pad:key " .. key, fn, key)
      Pad:Changed() -- the hints may say something else now
    end
  end)
  keyButtons[key] = b
  return b
end

function Keys:Bind(frame, cur)
  if InCombatLockdown() then return end
  local want
  if frame then
    local opts = Pad.Windows.Opts(frame)
    for key, s in pairs(opts.secure or {}) do
      -- target(cur): the secure button to click, when it isn't the element itself
      -- (a spellbook row's icon)
      -- always: bound with or without an element in focus (a window's close)
      local t = (cur or s.always) and s.match(cur) and (s.target and s.target(cur) or cur) or nil
      if t and t:GetName() then
        want = want or {}
        want[key] = { t:GetName(), s.button or "LeftButton" }
      end
    end
    -- keys: a table, or a function of the element in focus (a window whose
    -- keys depend on its page)
    local keys = opts.keys
    if type(keys) == "function" then keys = keys(cur) end
    for key, fn in pairs(keys or {}) do
      if not (want and want[key]) then
        want = want or {}
        if type(fn) == "string" then
          want[key] = fn -- one of the game's own commands (CHATPAGEUP): its code runs as its own
        else
          keyHandlers[key], keyReleases[key] = fn, opts.released
          want[key] = { keyButton(key):GetName(), "LeftButton" }
        end
      end
    end
    local switch = Pad.Switch.Action(frame)
    if switch then
      local key = Pad.Switch.KEY
      want = want or {}
      keyHandlers[key], keyReleases[key] = switch, nil
      want[key] = { keyButton(key):GetName(), "LeftButton" }
    end
  end
  local owner = bindOwner()
  -- only the keys that differ: a frame of our own, nothing else of ours is on it
  for key in pairs(bound) do
    if not (want and want[key]) then
      SetOverrideBinding(owner, true, key, nil)
      bound[key] = nil
    end
  end
  -- Blizzard re-applies its binding stack on focus changes and wins a key
  -- both bind (the latest binding wins): a key of ours it took is set again,
  -- at most four times a second. Only the keys we want: B and the rest stay
  -- Blizzard's own.
  local claim = not lastClaim or GetTime() - lastClaim >= 0.25
  for key, v in pairs(want or {}) do
    local command = type(v) == "string"
    local action = command and v or "CLICK " .. v[1] .. ":" .. v[2]
    local lost = bound[key] == action and GetBindingAction(key, true) ~= action
    if bound[key] ~= action or (lost and claim) then
      if lost then lastClaim = GetTime() end
      SetOverrideBinding(owner, true, key, nil)
      if command then SetOverrideBinding(owner, true, key, v) else SetOverrideBindingClick(owner, true, key, v[1], v[2]) end
      bound[key] = action
    end
  end
end

-- combat starts: last chance before lockdown
function Keys:Clear()
  if owner then ClearOverrideBindings(owner) end
  wipe(bound)
end

-- A pet spell's auto-cast from a pad key: turning it is the game's to do, so a
-- named secure button runs its own /petautocasttoggle. One button, set to
-- `name` (the pet spell) before it is bound; nil in combat.
local autocaster
function Pad:AutocastButton(name)
  if InCombatLockdown() then return nil end
  if not autocaster then
    autocaster = CreateFrame("Button", "ShardsAutocastButton1", UIParent, "SecureActionButtonTemplate")
    autocaster:SetSize(1, 1)
    autocaster:EnableMouse(false)
    autocaster:RegisterForClicks("AnyDown")
    autocaster:SetAttribute("useOnKeyDown", true)
    autocaster:SetAttribute("type", "macro")
  end
  if autocaster.spell ~= name then
    autocaster.spell = name
    autocaster:SetAttribute("macrotext", "/petautocasttoggle " .. name)
  end
  return autocaster
end

-- B on a dressed window whose Blizzard "Back" doesn't reach it (the
-- spellbook under our view): a named secure button of ours presses the
-- window's own close button (type "click", as Skin:SecureCloser), bound to B
-- while the window has focus (ns.Pad secure). Blizzard's code closes it, not
-- ours: no taint. Built out of combat.
local closers = 0
function Keys.Closer(getTarget)
  if InCombatLockdown() then return nil end
  local target = getTarget()
  if not target then return nil end
  closers = closers + 1
  local b = CreateFrame("Button", "ShardsPadCloseButton" .. closers, UIParent, "SecureActionButtonTemplate")
  b:SetSize(1, 1)
  b:EnableMouse(false)
  b:RegisterForClicks("AnyUp", "AnyDown")
  b:SetAttribute("type", "click")
  b:SetAttribute("clickbutton", target)
  -- traced while B is being sorted out: did our button fire, did theirs get pressed
  b:HookScript("PostClick", function(_, button, down)
    if ns.Gamepad and ns.Gamepad.Trace then ns.Gamepad:Trace("closer", "clicked", tostring(button), tostring(down)) end
  end)
  target:HookScript("OnClick", function()
    if ns.Gamepad and ns.Gamepad.Trace then ns.Gamepad:Trace("closer", "close button pressed") end
  end)
  return b
end
