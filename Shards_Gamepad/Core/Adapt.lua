local ns = Shards -- the core's namespace (this file is part of a load-on-demand pack)

--------------------------------------------------------------------------
-- What the core does differently with a gamepad. No guard at the top as in a <Module>Pad.lua:
-- Input:LoadPad calls ns.Pad:Adapt(), only when Shards is built for a pad, after the packs have
-- loaded and before anything is built. (The pack can also be loaded without it: Input:PadLive.)
-- Each part replaces a step of the core's file it names.
--------------------------------------------------------------------------

local function kit(Kit)
  -- No cross on a window: B closes it. What sits beside the cross moves into its place.
  -- b: the window's close button; theirs: Blizzard's own, which stays there unseen,
  -- because B presses it (Window.lua, Blizzard's Back).
  function Kit:WindowClose(b, theirs)
    if not b or b.kitNoCross then return b end
    b.kitNoCross = true
    if not theirs then
      b:SetWidth(1)
      b:Hide()
      return b
    end
    b:SetAlpha(0)
    hooksecurefunc(b, "SetAlpha", function(r, a) if a ~= 0 then r:SetAlpha(0) end end)
    ns:RunAfterCombat(function()
      b:SetWidth(1)
      b:EnableMouse(false)
      ns.Pad:Ignore(b)
    end)
    return b
  end

  -- Nothing can point at a small HUD button: gone, one pixel wide, so what is anchored
  -- to it takes its place. What it does is in the pad's settings (Config/Quick.lua).
  function Kit:MouseOnly(b)
    if b then
      b:SetWidth(1)
      b:Hide()
    end
    return b
  end

  -- a menu is a pad window of its own (focus moves in, A picks, B closes)
  function Kit:MenuBuilt(menu)
    ns.Pad:Attach(menu, { drive = "blizzard", own = true, close = function() Kit:CloseMenu() end })
  end

  -- the pad starts on the first row (after FCM has taken the menu in)
  function Kit:MenuOpened(menu)
    C_Timer.After(0, function() ns.Pad:Refresh(menu); ns.Pad:FocusFirst(menu) end)
  end
end

local function tips(Tips, Hint, ItemTile, Tooltip)
  -- the pad's dot points, not a cursor (Blizzard shows the dot while the cursor is hidden)
  function Tips:Aiming()
    return ns.Gamepad:IsBlizzardPadUI() and not IsCursorVisible()
  end
  -- a window has the pad: what the dot is on lies behind it
  function Tips:AimBlocked()
    return self:Aiming() and ns.Pad:FocusedWindow() ~= nil
  end
  -- beside the window: no cursor to follow
  local owner = Hint.TipOwner
  function Hint:TipOwner(frame)
    if not ns.Pad:AnchorTooltip(GameTooltip, frame) then owner(self, frame) end
  end
  local tile = ItemTile.TipOwner
  function ItemTile.TipOwner(b, anchor)
    if not ns.Pad:AnchorTooltip(GameTooltip, b) then tile(b, anchor) end
  end
  -- the Shards tooltip of an item or a bag slot in the bags (Item Tooltips off)
  local place = Tooltip.Place
  function Tooltip:Place(f, anchor, position)
    if (anchor.shItem or anchor.inv) and ns.Pad:AnchorTooltip(f, anchor) then return end
    place(self, f, anchor, position)
  end
  -- what A / X do here
  function ItemTile.Prompt(frame) return ns.Pad:PromptFor(frame) end
end

-- the settings are one short window of their own, and the layout is fixed
local function settings(Config, EditMode)
  function Config:ShowPage() return ns.Quick:Open() end
  function Config:Toggle() return ns.Quick:Toggle() end
  function Config:Open() return ns.Quick:Open() end
  function EditMode:Enter()
    if self.active then return end
    ns:Print("Frames can be moved without the gamepad UI only: with a gamepad the layout is fixed.")
  end
end

-- The room on each side of the action bars, whatever the screen's shape, the UI scale and the
-- bars' size: the chat (left) and the damage meter (right) stand in it.
local BLOCK = { desktop = 937, handheld = 741 } -- the bars' width when Shards' own are off
function ns.Pad:BesideBars()
  local bars = ns:IsModuleActive("GamepadBars") and ns:GetModule("GamepadBars")
  local block = bars and bars.root and ns.Compat.Plain(bars.root:GetWidth())
  if not block or block < 1 then block = BLOCK[ns.Input:Layout()] or BLOCK.desktop end
  return (UIParent:GetWidth() - block) / 2
end

function ns.Pad:Adapt()
  kit(ns.Kit)
  tips(ns.Tips, ns.Hint, ns.ItemTile, ns.Tooltip)
  function ns.Cover:Enabled() return false end -- no switch to Blizzard's window: its keys are its own
  ns.Skin.TAB_X = 34 -- room for the LB glyph before the first tab
  settings(ns.Config, ns.EditMode)
  self.Fight:Start() -- Fight.lua
  self:AdaptSetup() -- Config/SetupPad.lua
  self:WatchBlizzardEdit() -- BlizzardEdit.lua
end
