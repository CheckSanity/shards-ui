local ns = Shards -- the core's namespace (this file is part of a load-on-demand pack)

--------------------------------------------------------------------------
-- The switch between a window of ours and Blizzard's under it (Shards/Core/Cover.lua), with a
-- gamepad: a click of the left stick, which no window of Blizzard's uses, and the hint bar says
-- it. There are no icons and no cross.
--
-- On Blizzard's window Blizzard's gamepad UI does everything: none of our keys but this one,
-- its key legend is seen again under the window and our bar (the switch only) stands over it.
--------------------------------------------------------------------------

local Pad = ns.Pad
local KEY = "PADLSTICK"
local Switch = { KEY = KEY }
Pad.Switch = Switch

local covers = setmetatable({}, { __mode = "k" }) -- [window] = its Cover

local theirs = { -- a window's pad options while Blizzard's is up (Window.lua)
  above = true, -- the hint bar goes over the window
  hints = function() return { PAD1 = false, PAD2 = false } end, -- its own legend says those
}

-- (one page of the window: the spellbook's, not the talents beside it)
function Switch.Opts(frame)
  local c = covers[frame]
  return c and c.stock and c.root:IsVisible() and theirs or nil
end

local function press(frame)
  local c = covers[frame]
  PlaySound(SOUNDKIT.IG_CHARACTER_INFO_TAB)
  c:SetStock(not c.stock)
end

-- what the key does in this window now: a function and its word; nil: nothing
function Switch.Action(frame)
  local c = covers[frame]
  if not c or c.barred or InCombatLockdown() or not c.root:IsVisible() then return nil end
  if not c.stock and not c.ui:IsVisible() then return nil end -- a page only Blizzard has
  if tContains(Pad:FocusKeys(), KEY) then return nil end -- the player's focus button
  return function() press(frame) end, c.stock and "Shards window" or "Blizzard's window"
end

-- one took the other's place
local function switched(c)
  local frame = c.frame
  Pad.Windows.Legends(frame, c.stock)
  Pad.Focus:Replace(frame)
  if c.stock then
    C_Timer.After(0, function() -- its buttons are back in the navigation: on one you can see
      if c.stock and frame:IsVisible() then
        Pad:FocusFirst(frame)
        Pad:Changed()
      end
    end)
  end
  Pad:Changed()
end

function Switch:Adapt(Cover)
  local new = Cover.New
  function Cover:New(o)
    -- never hidden or shown from our code: Blizzard's navigation would move its focus inside
    -- our call (docs/GAMEPAD.md "Taint")
    o.hide = nil
    local c
    local apply = o.apply
    o.apply = function(stock) apply(stock); switched(c) end
    c = new(self, o)
    covers[o.frame] = c
    return c
  end
  -- B presses Blizzard's close button, unseen in either window
  function Cover:Close(x, y)
    local b = self.frame.CloseButton or _G[self.frame:GetName() .. "CloseButton"]
    self.own[b] = true
    ns.Kit:WindowClose(b, true)
    local cross = ns.Kit:CloseButton(self.ui)
    cross:SetPoint("TOPRIGHT", x or -4, y or -4)
    return ns.Kit:WindowClose(cross)
  end
  function Cover:Icons() end
end
