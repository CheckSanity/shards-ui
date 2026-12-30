local ns = Shards -- the core's namespace (this file is part of a load-on-demand pack)

-- Blizzard's Edit Mode with a gamepad. Our layout is fixed there (docs/MODES.md), yet Blizzard's
-- still drew its blue boxes over frames Shards has replaced (they ignore their frame's alpha) and
-- brought up frames of its own to arrange: the focus frame with you in it, bosses, the loot window.
-- What a running module replaces has no box, and those frames aren't drawn while it is open.
-- What Shards doesn't draw stays editable.
--
-- Only alpha and the mouse of the boxes, after Blizzard is done: no field written, no method
-- replaced, nothing hidden (docs/GAMEPAD.md "Taint").

local Pad = ns.Pad

-- Enum.EditModeSystem name -> the module that has its place, and its switch where it has one
local SYSTEMS = {
  ActionBar = { "GamepadBars" },
  GamepadMainActionBar = { "GamepadBars" },
  MainActionBarEndCap = { "GamepadBars" },
  StatusTrackingBar = { "GamepadBars" },
  ChatFrame = { "Chat" },
  DamageMeter = { "Meter", "hideBlizzard" },
  LootFrame = { "Loot", "lootWindow", unseen = true },
}
-- Enum.EditModeUnitFrameSystemIndices name -> the same
local UNITS = {
  Player = { "UnitFrames", "hideBlizzard" },
  Target = { "UnitFrames", "hideBlizzard" },
  Pet = { "UnitFrames", "hideBlizzard" },
  Focus = { "UnitFrames", "hideBlizzard", unseen = true }, -- Handheld: Blizzard's own, seen in play
  Boss = { "UnitFrames", "hideBlizzard", unseen = true },
  Party = { "GroupFrames", "hideBlizzard" },
  Raid = { "GroupFrames", "hideBlizzard" },
}

local function byValue(names, enum)
  local out = {}
  for name, info in pairs(names) do
    if enum and enum[name] then out[enum[name]] = info end
  end
  return out
end

local systems, units

local function infoOf(frame)
  if frame.system == Enum.EditModeSystem.UnitFrame then return units[frame.systemIndex] end
  return systems[frame.system]
end

local function replaced(info)
  if not ns:IsModuleActive(info[1]) then return false end
  return not info[2] or ns.Database:ModuleSetting(info[1], info[2], true) ~= false
end

local function quiet(part, on)
  if not part then return end
  part:SetAlpha(on and 0 or 1)
  part:EnableMouse(not on)
end

local unseen = {} -- frames not drawn while Edit Mode is open

local function enter()
  systems = systems or byValue(SYSTEMS, Enum.EditModeSystem)
  units = units or byValue(UNITS, Enum.EditModeUnitFrameSystemIndices)
  for _, frame in ipairs(EditModeManagerFrame.registeredSystemFrames or {}) do
    local info = infoOf(frame)
    if info then
      local on = replaced(info)
      quiet(frame.Selection, on)
      quiet(frame.EditModeResizeButton, on) -- the chat's
      if on and info.unseen then
        unseen[frame] = true
        frame:SetAlpha(0)
      end
    end
  end
end

local function exit()
  for frame in pairs(unseen) do frame:SetAlpha(1) end
  wipe(unseen)
end

function Pad:WatchBlizzardEdit()
  EventRegistry:RegisterCallback("EditMode.Enter", function() ns:SafeCall("Pad:edit mode", enter) end, self)
  EventRegistry:RegisterCallback("EditMode.Exit", function() ns:SafeCall("Pad:edit mode", exit) end, self)
end
