local ns = Shards -- the core's namespace (this file is part of a load-on-demand pack)

-- ns.Pad — Shards windows in Blizzard's gamepad UI (docs/PAD_FLOW.md).
--
-- With a pad Blizzard's console UI drives every window: FrameControlsManager (FCM)
-- keeps the open windows and which one has focus (LT / RT move it), SmartNavigation
-- moves between a window's buttons (D-pad, A clicks, the right stick scrolls). Our
-- windows join it instead of running a navigator of their own.
--
-- The files of Shards_Gamepad/Core:
--   Bridge.lua   this one: the only place that touches FCM and SmartNavigation
--   Sticks.lua   takes the sticks while a window of ours has focus
--   Focus.lua    the element in focus: its marker, the window's glow, tooltip place
--   Hints.lua    glyphs, legends, the hint bar, prompt lines
--   Keys.lua     pad keys as bindings, secure clicks
--   Walk.lua     our own D-pad / stick / A / X / Y / LB / RB / B over our elements
--   Window.lua   the way in: ns.Pad:Attach(frame, spec)
--   Switch.lua   from a window of ours to Blizzard's under it and back
--   Combat.lua   a fight starts: every window closes
--   Fight.lua    one of ours opened during it: the pad without Blizzard's window manager
--   Panels.lua   the focus button with no window open: the HUD's lists (loot, quests)
--   Profile.lua  the pad's settings (ns.PadProfile)
--
-- Never: write fields Blizzard's navigation reads, activate its binding
-- groups, call its unwrapped methods (CLAUDE.md "Taint").

local Pad = {}
ns.Pad = Pad

-- Blizzard's gamepad UI is running (Gamepad / Handheld mode, its Gamepad UI on)
function Pad:Live()
  return ns.Gamepad:IsBlizzardPadUI() and _G.GamepadMode ~= nil and _G.GamepadMode.FrameControlsManager ~= nil
end

local function fcm()
  return _G.GamepadMode and _G.GamepadMode.FrameControlsManager
end

-- Blizzard's wrapped calls refuse addons now ("action blocked" on the screen). The check is the
-- one they make: the combat restriction, which needn't start and end with the lockdown.
function Pad:Locked()
  if InCombatLockdown() then return true end
  local api = _G.C_RestrictedActions
  return api and api.IsAddOnRestrictionActive and api.IsAddOnRestrictionActive(Enum.AddOnRestrictionType.Combat) or false
end

-- FCM calls refused in combat wait here (last call per frame wins)
local pending = {}

local function flush()
  for frame, method in pairs(pending) do
    pending[frame] = nil
    -- still true? (shown -> FrameShown, hidden -> FrameHidden)
    local want = frame:IsShown() and "FrameShown" or "FrameHidden"
    if method == want then Pad:Call(method, frame) end
  end
end

-- both ends of a fight's rules: whichever comes last lets them through
local after = CreateFrame("Frame")
after:RegisterEvent("PLAYER_REGEN_ENABLED")
pcall(after.RegisterEvent, after, "ADDON_RESTRICTION_STATE_CHANGED")
after:SetScript("OnEvent", function()
  if next(pending) and not Pad:Locked() then flush() end
end)

-- ...: FCM's own further arguments (FrameShown: isPopup, shouldFocus; never a nil in between)
function Pad:Call(method, frame, ...)
  local m = fcm()
  if not (m and m[method]) then return end
  if self:Locked() then
    pending[frame] = method
    return
  end
  local ok, err = pcall(m[method], m, frame, ...)
  if not ok then ns:LogError("Pad:" .. method, err) end
end

-- "Who has the pad" may have changed: Blizzard's window manager says so at the end of everything it
-- does with the focus; Pad:Changed() says it for what only we know (Pad:Hold, a key of ours, a fight).
-- fn runs inside Blizzard's call: it only marks things and wakes frames of ours.
local listeners = {}
function Pad:OnChange(fn)
  if #listeners == 0 then
    EventRegistry:RegisterCallback("Gamepad.RefreshFrameFocus", function() Pad:Changed() end, listeners)
  end
  listeners[#listeners + 1] = fn
end

function Pad:Changed()
  for _, fn in ipairs(listeners) do fn() end
end

-- Blizzard's own window manager has the pad in one of its windows
function Pad:BlizzardFocused()
  local m = fcm()
  return m ~= nil and m.isUIFocused and true or false
end

-- the window the pad is in right now: Blizzard's gamepad UI says, or in a fight Fight.lua
function Pad:HasFocus(frame)
  if self.Fight.win then return self.Fight.win == frame end
  local m = fcm()
  return m ~= nil and m.focusedFrame == frame and m.isUIFocused and true or false
end

-- this window has the focus now, if it is shown (out of combat). FCM gives the focus to a window
-- it takes in, and does nothing for one it already lists: so out and in again, by its wrapped calls
function Pad:TakeFocus(frame)
  if not (self:Live() and frame:IsShown()) or self:Locked() or self:HasFocus(frame) then return end
  self:Call("FrameHidden", frame)
  self:Call("FrameShown", frame)
end

-- the window that has it (nil: the pad plays the game)
function Pad:FocusedWindow()
  if self.Fight.win then return self.Fight.win end
  local m = fcm()
  return m and m.isUIFocused and m.focusedFrame or nil
end

-- the windows LT / RT go through: how many (count(frame) false: left out), and whether one is among them
function Pad:CountWindows(count)
  local m, n = fcm(), 0
  for _, f in ipairs(m and m.shownFrames or {}) do
    if not count or count(f) then n = n + 1 end
  end
  return n
end

function Pad:IsListed(frame)
  local m = fcm()
  for _, f in ipairs(m and m.shownFrames or {}) do
    if f == frame then return true end
  end
  return false
end

-- one of Blizzard's popups (a summons, "are you sure")
function Pad:IsPopup(frame)
  local m = fcm()
  return m ~= nil and m.isPopupFrame ~= nil and m.isPopupFrame[frame] and true or false
end

-- a chat frame: in the list while a line is written in it, but no window to hide
function Pad:IsChat(frame)
  return frame.SetGamepadFocus ~= nil and frame.editBox ~= nil
end

-- the windows open now, without popups and chat frames (a copy)
function Pad:ListedWindows()
  local m, list = fcm(), {}
  for _, f in ipairs(m and m.shownFrames or {}) do
    if not self:IsPopup(f) and not self:IsChat(f) then list[#list + 1] = f end
  end
  return list
end

-- the pad moves in Blizzard's UI rather than in the world
function Pad:UIFocused()
  return self.Fight.win ~= nil or self:BlizzardFocused()
end

-- the frame FCM would give the pad to, UI focus or not
function Pad:FocusedFrame()
  if self.Fight.win then return self.Fight.win end
  local m = fcm()
  return m and m.focusedFrame or nil
end

-- the button Blizzard's navigation is on (read only)
function Pad:NavButton()
  local nav = _G.SmartNavigation
  return nav and nav.currentButton or nil
end

-- the parts of Blizzard's arrow; nil: no navigation yet
local arrow
function Pad:NavArrow()
  local nav = _G.SmartNavigation
  if arrow or not nav then return arrow end
  local parts = {}
  for _, key in ipairs({ "Icon", "Pointer" }) do parts[#parts + 1] = nav[key] end
  if #parts == 2 then arrow = parts end -- they never change
  return parts
end

-- the window's buttons changed (rows added / removed): Blizzard's navigation
-- collects them again (wrapped for addons; out of combat)
function Pad:Refresh(frame)
  local nav = _G.SmartNavigation
  if not (nav and nav.RefreshButtonGroups and self:Live()) or InCombatLockdown() then return end
  if not (frame and frame:IsShown()) then return end
  pcall(nav.RefreshButtonGroups, nav, frame)
end

-- a page was drawn anew in a window with focus and nothing visible is focused
-- (Blizzard picked its own button, now hidden under ours, or none): collect
-- the buttons again and focus the first (wrapped calls; out of combat). `button`: that one
function Pad:FocusFirst(frame, button)
  local nav = _G.SmartNavigation
  if not (nav and nav.SelectFirstButton and self:Live()) or InCombatLockdown() then return end
  if not (frame and frame:IsVisible() and self:HasFocus(frame)) then return end
  if button then return self:FocusButton(frame, button) end
  local cur = nav.currentButton
  -- a focus you can see is kept; Blizzard's own button under ours (unseen:
  -- alpha 0, or marked ignored) counts as none
  local ignored = cur and _G.SmartNavigation_IsFrameIgnored and _G.SmartNavigation_IsFrameIgnored(cur)
  if cur and cur:IsVisible() and not ignored and (cur:GetEffectiveAlpha() or 1) > 0.05 then return end
  self:Refresh(frame)
  pcall(nav.SelectFirstButton, nav)
end

-- Blizzard's navigation goes to this button of the window (wrapped for addons; out of combat)
function Pad:FocusButton(frame, button)
  local nav = _G.SmartNavigation
  if not (button and nav and nav.SetTargetButtonForFrame) or InCombatLockdown() then return end
  pcall(nav.SetTargetButtonForFrame, nav, frame, button)
end

-- up from `below` goes to `above` and down from that comes back: Blizzard's own jump
-- overrides (a frame reference set through its secure setter: no taint; out of combat)
function Pad:LinkUp(below, above)
  if not (below and above) or InCombatLockdown() then return end
  if not (_G.SMART_NAV_INPUT_DIRECTION and _G.SmartNavigation_AddBidirectionalJumpNavigationOverride) then return end
  pcall(_G.SmartNavigation_AddBidirectionalJumpNavigationOverride, below, _G.SMART_NAV_INPUT_DIRECTION.UP, above)
end

-- leave a frame (and its children) out of the navigation
function Pad:Ignore(frame, onlyThis)
  if not frame or InCombatLockdown() or not _G.SmartNavigation_MarkFrameIgnored then return end
  pcall(_G.SmartNavigation_MarkFrameIgnored, frame, onlyThis and true or nil)
end

-- the frame is back in the navigation (a row reused for something to press)
function Pad:Unignore(frame)
  if not frame or InCombatLockdown() or not _G.SmartNavigation_ClearIgnoreStatus then return end
  pcall(_G.SmartNavigation_ClearIgnoreStatus, frame)
end

-- for the probe (/shards pad): what FCM holds
function Pad:Describe()
  local m = fcm()
  if not m then return "no FrameControlsManager" end
  local names = {}
  for _, f in ipairs(m.shownFrames or {}) do
    local ok, n = pcall(f.GetDebugName, f)
    names[#names + 1] = (ok and n or "?") .. (f == m.focusedFrame and "*" or "")
  end
  return ("FCM windows: %s | UI focused: %s"):format(#names > 0 and table.concat(names, ", ") or "none",
    tostring(m.isUIFocused))
end
