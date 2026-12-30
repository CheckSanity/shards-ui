local addonName, ns = ...

-- What the player plays with, and on what screen (docs/MODES.md).
--
--   ns.Input:IsPad()   Blizzard's "Gamepad UI" (Options > Gamepad), as it was at load
--   ns.Input:Size()    "desktop", or with a pad "monitor" | "laptop" | "handheld"
--   ns.Input:Layout()  whose sizes and positions: "desktop" (Monitor and Laptop too) | "handheld"
--   ns.Input:Fits(x)   `only = x` of a module (Catalogue) or a settings row: "desktop", "pad" or a size
--
-- The input is not a setting of ours. Frames and packs are chosen at login, so when
-- the option changes in play the answer stays, and we ask to reload.
-- The size belongs to this device: ShardsDB.global.padSize, one for all profiles. The
-- game can tell a handheld (PlatformIsHandheld), but not a laptop from a monitor.
--
-- Known from ADDON_LOADED on, before the packs load (Input:Resolve, Bootstrap). The gamepad's
-- code is a pack of its own, Shards_Gamepad: without the option it isn't loaded.

local Input = { pad = false, size = "desktop" }
ns.Input = Input

-- scale: the UI scale the size starts with (none: Desktop's). The screen is 768 / scale
-- units tall whatever its resolution; at 0.96 a unit on a Steam Deck (1280x800) is exactly a pixel.
Input.sizes = {
  { key = "monitor", label = "Monitor", layout = "desktop", description = "A desktop monitor or a TV." },
  { key = "laptop", label = "Laptop", layout = "desktop", scale = 0.8, description = "The Monitor layout, drawn larger." },
  { key = "handheld", label = "Handheld", layout = "handheld", scale = 0.96,
    description = "Steam Deck-class screens: a compact layout." },
}

local function sizeInfo(key)
  for _, s in ipairs(Input.sizes) do
    if s.key == key then return s end
  end
end

function Input:SizeInfo(key) return sizeInfo(key or self.size) end

function Input:IsPad() return self.pad end
function Input:Size() return self.size end

function Input:Layout() return self.pad and sizeInfo(self.size).layout or "desktop" end

-- the UI scale this size starts with (nil: the game's setting)
function Input:DefaultScale() return self.pad and sizeInfo(self.size).scale or nil end

function Input:Label() return self.pad and "Gamepad · " .. sizeInfo(self.size).label or "Desktop" end

function Input:Fits(only)
  if not only then return true end
  if only == "pad" then return self.pad end
  return only == self.size
end

-- The option as saved. The live style (C_InputInterfaceStyle) switches over a
-- while after login; the saved value is there from the start.
local function optionOn()
  local v = GetCVar and tonumber(GetCVar("InputDeviceInterfaceStyle"))
  local pad = Enum and Enum.InputDeviceInterfaceType and Enum.InputDeviceInterfaceType.Gamepad or 1
  return v ~= nil and v == pad
end

function Input:Guess()
  return PlatformIsHandheld and PlatformIsHandheld() and "handheld" or "monitor"
end

-- Before the packs load. With Shards_Gamepad off in the AddOns list, or not there yet (the game
-- finds a new folder only when it starts), Shards is built for Desktop: Input.missing says why.
function Input:Resolve()
  local global = type(ShardsDB) == "table" and type(ShardsDB.global) == "table" and ShardsDB.global or {}
  local size = sizeInfo(global.padSize) and global.padSize
  self.pad = optionOn()
  self.size = self.pad and (size or self:Guess()) or "desktop"
  local obstacle = self.pad and ns.Packs:Obstacle("Gamepad")
  if obstacle then self:WithoutPad(obstacle) end
end

-- why: "disabled", "missing" or "failed" (Packs:Status)
function Input:WithoutPad(why)
  self.pad, self.size, self.missing = false, "desktop", why
end

-- After the packs, before anything is built: the pad's pack, and the core's steps with a gamepad
function Input:LoadPad()
  if not self.pad then return end
  if not ns.Packs:Load("Gamepad") then return self:WithoutPad(ns.Packs:Status("Gamepad")) end
  if not (ns.Pad and ns.Pad.Adapt) then return self:WithoutPad("failed") end -- an error while it loaded
  ns:SafeCall("Pad:Adapt", ns.Pad.Adapt, ns.Pad)
end

-- Blizzard's gamepad UI has the screen right now, and our side of it is there. Also true for a UI
-- built for Desktop when the option was only just turned on: the pack is loaded then, for the questions.
function Input:PadLive()
  if self.missing or not ns.Gamepad:IsBlizzardPadUI() then return false end
  return ns.Packs:Load("Gamepad") and ns.Pad ~= nil and ns.Pad:Live()
end

function Input:SayMissing()
  if not self.missing then return end
  ns:Print(self.missing == "disabled"
    and "The game's Gamepad UI is on, but \"Shards UI · Gamepad\" is off in the game's AddOns list. Until you turn it on, Shards looks as it does without a gamepad."
    or self.missing == "failed" and "The game's Gamepad UI is on, but Shards_Gamepad could not be loaded: /shards errors. Shards looks as it does without a gamepad."
    or "The game's Gamepad UI is on, but the folder Shards_Gamepad wasn't found. After an update, close the game and start it again. Until then Shards looks as it does without a gamepad.")
end

-- Another screen size. Reloads at once: frames are built at login.
function Input:SetSize(key)
  if not sizeInfo(key) then return false end
  ns.db.global.padSize = key
  if not self.pad or key == self.size then return true end -- (kept for when Gamepad UI is on)
  if key ~= "handheld" then ns.Screen:Stop() end -- the handheld window on a PC goes with it
  ns.Reload:Now()
  return true
end

-- The option changed in play: we were built for the other input.
local function check()
  if Input.asked or Input.missing then return end -- (missing: a reload changes nothing)
  Input.asked = true
  -- after Blizzard's own switch-over is through
  C_Timer.After(0.5, function()
    ns:RunAfterCombat(function()
      Input.asked = nil
      local on = optionOn()
      ns.Reload:Track("input", Input.pad, on)
      if on == Input.pad then return end -- the style settling after login, or back again
      ns.Popup:Ask({
        text = ("The game's Gamepad UI is now %s. Shards UI follows after a reload."):format(on and "on" or "off"),
        acceptText = "Reload UI",
        cancelText = "Later",
        reload = true,
        accept = function() ns.Reload:Now() end,
      })
    end)
  end)
end

function Input:Watch()
  pcall(ns.RegisterEvent, ns, "INPUT_DEVICE_INTERFACE_TRANSITION", Input, check) -- not on every client
end
