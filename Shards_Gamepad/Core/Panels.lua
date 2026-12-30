local ns = Shards -- the core's namespace (this file is part of a load-on-demand pack)

-- The focus button with no window open: it goes round the HUD panels that have something to
-- read, then back to the game. Blizzard's button (the TOGGLEUIFOCUS binding) moves the pad
-- between the windows and the world; with no windows it only says there is nothing to focus.
--
--   ns.Pad:AddPanel({
--     order = 1, label = "Loot",      its turn; its name in the hint bar of the one before
--     over = frame                    the panel on the screen
--     ready = fn() -> bool            something in it (else it is skipped)
--     open = fn(), close = fn()       unfold it and keep it at full strength; as it was
--     tick = fn()                     optional: five times a second while it has the pad
--                                     (with none open it looks once a second and when the focus changes)
--     items, first, actions, scroll   as in Pad:Walk
--   })
--
-- While a panel has the pad an empty window of ours lies over it: to Blizzard's window
-- manager that is a window like any other, so focus, keys, sticks and the hint bar are the
-- usual ones and a fight closes it. A real window opening ends it too. Out of combat only:
-- before lockdown the button is Blizzard's again.

local Pad = ns.Pad
local Panels = { list = {} }
Pad.Panels = Panels

local COMMAND = "TOGGLEUIFOCUS"
local BUTTON = "ShardsPadFocusButton1"

local current          -- the panel that has the pad
local quick            -- the ticker while one has
local check
local owner, bound     -- the override bindings' frame; the keys on it now

-- the keys of Blizzard's focus button
function Pad:FocusKeys()
  local keys = { GetBindingKey(COMMAND, 1) } -- (1: the gamepad's set)
  if #keys == 0 then keys = { GetBindingKey(COMMAND) } end
  return keys
end

local function isOurs(frame)
  if frame == _G.ShardsMenuFrame then return true end -- a row's menu
  for _, p in ipairs(Panels.list) do if p.win == frame then return true end end
  return false
end

local function anythingElse(frame) return not isOurs(frame) end
local function realWindow(frame) return not isOurs(frame) and not Pad:IsPopup(frame) end

local function ready(p)
  local ok, yes = ns:SafeCall("Pad:panel ready", p.ready)
  return ok and yes and true or false
end

-- the panel after p (nil: the first one); nil: the game's turn
local function after(p)
  local passed = p == nil
  for _, q in ipairs(Panels.list) do
    if passed and ready(q) then return q end
    if q == p then passed = true end
  end
end

local function leave(p)
  if p.win:IsShown() then p.win:Hide() end
  ns:SafeCall("Pad:panel close", p.close)
end

function Panels:Close()
  local p = current
  if not p then return end
  current = nil
  if quick then quick:Cancel(); quick = nil end
  ns.Kit:CloseMenu()
  leave(p)
end

function Panels:Next()
  if Pad:Locked() or not Pad:Live() then return end
  ns.Kit:CloseMenu()
  local was, to = current, after(current)
  if not to then return self:Close() end
  current = to
  quick = quick or C_Timer.NewTicker(0.2, function() ns:SafeCall("Pad:panels", check) end)
  ns:SafeCall("Pad:panel open", to.open)
  to.walk:Reset()
  to.win:Show()
  if was then leave(was) end -- after the new one has the focus: it never falls to the game between
end

function Panels:Current() return current end

local function bind(keys)
  owner = owner or CreateFrame("Frame")
  local sig = keys and table.concat(keys, " ") or nil
  if sig == bound then
    -- Blizzard applied its own bindings over ours since
    if not sig or GetBindingAction(keys[1], true) == "CLICK " .. BUTTON .. ":LeftButton" then return end
  end
  ClearOverrideBindings(owner)
  bound = sig
  for _, key in ipairs(keys or {}) do SetOverrideBindingClick(owner, true, key, BUTTON, "LeftButton") end
end

function check()
  if Pad:Locked() or not Pad:Live() then return end
  -- a window opened, the panel ran empty, or a touch gave the pad back to the game
  if current and (Pad:CountWindows(realWindow) > 0 or not ready(current) or not Pad:UIFocused()) then
    Panels:Close()
  end
  if current and current.tick then current.tick() end
  local ours = current ~= nil or (Pad:CountWindows(anythingElse) == 0 and after(nil) ~= nil)
  local keys = ours and not Pad:IsAside() and Pad:FocusKeys() or nil
  bind(keys and #keys > 0 and keys or nil)
end

local function start()
  local b = CreateFrame("Button", BUTTON, UIParent)
  b:SetSize(1, 1)
  b:EnableMouse(false)
  b:RegisterForClicks("AnyDown")
  b:SetScript("OnClick", function() ns:SafeCall("Pad:panel next", Panels.Next, Panels) end)
  C_Timer.NewTicker(1, function() ns:SafeCall("Pad:panels", check) end)
  local due
  Pad:OnChange(function()
    if due then return end
    due = true
    C_Timer.After(0, function()
      due = false
      ns:SafeCall("Pad:panels", check)
    end)
  end)
  -- the last moment before lockdown, and right after the fight
  local ev = CreateFrame("Frame")
  ev:RegisterEvent("PLAYER_REGEN_DISABLED")
  ev:RegisterEvent("PLAYER_REGEN_ENABLED")
  ev:SetScript("OnEvent", function(_, event)
    if event == "PLAYER_REGEN_DISABLED" then return bind(nil) end
    C_Timer.After(0.1, function() ns:SafeCall("Pad:panels", check) end)
  end)
end

function Pad:AddPanel(p)
  if not ns.Input:IsPad() then return end
  if #Panels.list == 0 then start() end
  table.insert(Panels.list, p)
  table.sort(Panels.list, function(a, b) return a.order < b.order end)

  local win = CreateFrame("Frame", nil, UIParent)
  win:SetAllPoints(p.over)
  win:Hide()
  local ui = CreateFrame("Frame", nil, win)
  ui:SetAllPoints()
  p.win = win
  p.walk = self:Attach(win, {
    drive = "ours", own = true,
    ui = ui,
    items = p.items, first = p.first, actions = p.actions, scroll = p.scroll,
    free = { "PADRSTICK", "PADFORWARD", "PADBACK" }, -- the focus button is one of them
    -- (B; a fight; the chat)
    close = function() Panels:Close() end,
    focusHint = function()
      local key = Pad:FocusKeys()[1]
      local to = after(p)
      return key, to and to.label or "Game"
    end,
  })
  return p
end
