local addonName, ns = ...

-- With a gamepad every window closes when a fight starts: always, no setting (a window
-- holds the pad, and the player needs it). A window opened during the fight stays.
--
-- It happens in the last moment before the game's combat rules hold. After it Blizzard's
-- navigation refuses calls from addons, and hiding a window it once held prints "action
-- blocked". Two events may be that moment, whichever comes first closes them all:
-- ADDON_RESTRICTION_STATE_CHANGED (Combat, "activating") and PLAYER_REGEN_DISABLED.
--
-- Ours close as B closes them. Blizzard's are hidden by a secure snippet, so their own
-- closing code runs as Blizzard's (never HideUIPanel from here: docs/GAMEPAD.md "Taint"),
-- then its window manager is told through its wrapped call. Its panel manager finds the
-- empty place by itself when the next panel opens (RepairUIPanelState).
--
-- Not closed: Blizzard's popups (a summons, a resurrection: closing one answers "no"), the
-- chat's own frames (ChatPad.lua gives the pad back itself), a window that says stays = true.

local Pad = ns.Pad

local SLOTS = { "left", "center", "right", "doublewide", "fullscreen" }

local header
local function secureHide(frame)
  header = header or CreateFrame("Frame", nil, UIParent, "SecureHandlerBaseTemplate")
  SecureHandlerSetFrameRef(header, "window", frame)
  SecureHandlerExecute(header, [[ self:GetFrameRef("window"):Hide(true) ]])
end

local function nameOf(frame)
  local ok, name = pcall(frame.GetDebugName, frame)
  return ok and name or "?"
end

local function closeOne(frame, why)
  if not frame:IsShown() then return end -- went with another one (a menu, a question)
  local opts = frame.shardsPad
  if opts then
    if opts.close then opts.close(frame, why) else frame:Hide() end
  else
    secureHide(frame)
    if Pad:IsListed(frame) then Pad:Call("FrameHidden", frame) end
  end
  if frame:IsShown() then ns:LogError("Pad:combat", "still open: " .. nameOf(frame)) end
end

-- one window, now (an enchant is being put on: the cast bar must be seen). Out of combat only
function Pad:Close(frame)
  if not (frame and self:Live()) or self:Locked() then return end
  ns:SafeCall("Pad:close", closeOne, frame)
end

-- a panel that keeps every other one shut would do so hidden too, until Blizzard closes it
local function neverShares(frame)
  local panel = _G.UIPanelWindows and _G.UIPanelWindows[frame:GetName() or ""]
  return panel and panel.neverAllowOtherPanels
end

-- every open window, the one with the focus last (so the focus doesn't wander)
local function openWindows()
  local list, seen = {}, {}
  local focused = Pad:FocusedWindow()
  local function add(frame)
    if type(frame) ~= "table" or not frame.IsShown or seen[frame] then return end
    seen[frame] = true
    if frame.IsForbidden and frame:IsForbidden() or not frame:IsShown() then return end
    local opts = Pad.Windows.Opts(frame)
    if opts and opts.stays or neverShares(frame) then return end
    if frame == focused then table.insert(list, frame) else table.insert(list, 1, frame) end
  end
  if focused and not Pad:IsPopup(focused) and not Pad:IsChat(focused) then add(focused) end
  for _, frame in ipairs(Pad.Windows.own) do add(frame) end
  for _, frame in ipairs(Pad:ListedWindows()) do add(frame) end
  for _, slot in ipairs(SLOTS) do add(_G.GetUIPanel and _G.GetUIPanel(slot)) end
  for _, name in ipairs(_G.UISpecialFrames or {}) do add(_G[name]) end -- what Escape closes
  return list
end

-- why: nil, a fight; "chat": the chat opens, which is a window like them (ChatPad.lua)
function Pad:CloseAll(why)
  if not ns.Input:IsPad() or not self:Live() or self:Locked() then return end
  if not UIParent:IsShown() then return end -- a full screen scene, or the interface hidden by the player
  for _, frame in ipairs(openWindows()) do ns:SafeCall("Pad:combat", closeOne, frame, why) end
end

local ev = CreateFrame("Frame")
ev:RegisterEvent("PLAYER_REGEN_DISABLED")
pcall(ev.RegisterEvent, ev, "ADDON_RESTRICTION_STATE_CHANGED")
ev:SetScript("OnEvent", function(_, event, kind, state)
  if event == "ADDON_RESTRICTION_STATE_CHANGED"
    and not (kind == Enum.AddOnRestrictionType.Combat and state == Enum.AddOnRestrictionState.Activating) then return end
  ns:SafeCall("Pad:combat", Pad.CloseAll, Pad)
end)
