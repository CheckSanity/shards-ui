local ns = Shards -- the core's namespace (this file is part of a load-on-demand pack)
if not ns.Input:IsPad() or not ns.GameMenuSkin then return end

-- The game menu with a gamepad (the base: GameMenu.lua): Blizzard's navigation drives it.

local G = ns.GameMenuSkin

-- the button the pad is on looks hovered, so the row itself shows the focus (the game's
-- gold outline is off in Gamepad mode, Skins.lua ApplyPadFocus)
local lit = G.Lit
function G.Lit(b)
  local cur = ns.Pad:NavButton()
  return lit(b) or cur ~= nil and (cur == b or cur == b.secureCloser)
end

-- With Blizzard's Gamepad UI on the menu has no "Return to Game" (its
-- AddCloseButton makes none), so the secure closer has nothing to press. The
-- game's own TOGGLEGAMEMENU binding closes it instead, untainted: A is bound to
-- it while the pad is on our row, and the settings open as the menu hides (only
-- when A did it: Start or B just close the menu). docs/GAMEPAD.md "Taint".
local function closer(frame, panel, b)
  local w = CreateFrame("Frame", nil, panel)
  local function disarm()
    if not w.armed or InCombatLockdown() then return end
    ClearOverrideBindings(w)
    w.armed = nil
  end
  w:SetScript("OnUpdate", function()
    if InCombatLockdown() then return end
    local cur, secure = ns.Pad:NavButton(), b.secureCloser
    local on = ns.Pad:Live() and cur ~= nil and (cur == secure or cur == b)
      and secure:GetAttribute("clickbutton") == nil
    if not on then return disarm() end
    -- Blizzard sets its bindings again on focus changes, and the latest wins
    if w.armed and GetBindingAction("PAD1", true) == "TOGGLEGAMEMENU" then return end
    if w.claimed and GetTime() - w.claimed < 0.1 then return end
    w.claimed = GetTime()
    SetOverrideBinding(w, true, "PAD1", "TOGGLEGAMEMENU")
    w.armed = true
  end)
  w:RegisterEvent("PLAYER_REGEN_DISABLED") -- last chance before lockdown
  w:SetScript("OnEvent", disarm)
  frame:HookScript("OnHide", function()
    local open = w.armed and IsKeyDown("PAD1")
    disarm()
    -- a frame later: Blizzard's close (and its window manager) runs to its end first
    if open then C_Timer.After(0, function() ns:SafeCall("Skin:gameMenu open", G.OpenConfig) end) end
  end)
end

function G:RowBuilt(frame, panel, b)
  closer(frame, panel, b)
  -- one target here, the secure overlay (A presses it like a click). The row under it is
  -- skipped (not its children), else the pad may land on it and A runs the tainted Lua click.
  ns.Pad:Ignore(b, true)
end

-- up from the first button reaches our row, down from it comes back
function G:Placed(first, secure) ns.Pad:LinkUp(first, secure) end
