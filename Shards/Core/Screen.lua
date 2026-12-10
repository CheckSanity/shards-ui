local addonName, ns = ...

-- Handheld screen on a PC: the game goes to a window with a handheld's
-- resolution, one game pixel per monitor pixel, so the UI is laid out and drawn
-- as it is on the device (docs/MODES.md "Trying Handheld on a PC").
-- /shards screen deck|ally|<width>x<height>|off, or Settings > General.
-- The display mode it found is kept in global.screen and comes back with "off".

local Screen = {}
ns.Screen = Screen

-- Ally: its shape (16:9) at about its real size on a ~200 ppi laptop. The UI
-- depends on the shape only: the Handheld canvas is always 800 units tall.
Screen.devices = {
  { key = "deck", label = "Steam Deck", w = 1280, h = 800 },
  { key = "ally", label = "ROG Ally", w = 1280, h = 720 },
}

local MIN_W, MIN_H = 800, 500

local function saved() return ns.db.global.screen end

-- "off", a device's key, or "1520x950"
function Screen:Current()
  local s = saved()
  return s and s.key or "off"
end

local function parse(arg)
  for _, d in ipairs(Screen.devices) do
    if d.key == arg then return d.w, d.h end
  end
  local w, h = tostring(arg):match("^(%d+)x(%d+)$")
  w, h = tonumber(w), tonumber(h)
  if w and w >= MIN_W and h >= MIN_H then return w, h end
end

local function supported()
  return C_VideoOptions and C_VideoOptions.SetGameWindowSize and C_VideoOptions.GetCurrentGameWindowSize
    and UpdateWindow and true or false
end

-- maximize: "1" windowed fullscreen, "0" window. The size goes after the mode:
-- each mode keeps its own.
local function apply(maximize, w, h)
  SetCVar("gxMaximize", maximize)
  if w then C_VideoOptions.SetGameWindowSize(w, h) end
  UpdateWindow()
end

-- the size the window really got (the client may refuse or clamp it)
local function verify(w, h)
  C_Timer.After(1, function()
    local pw, ph = GetPhysicalScreenSize()
    if math.abs(pw - w) <= 2 and math.abs(ph - h) <= 2 then
      ns:Printf("Screen: %dx%d. \"/shards screen off\" goes back.", pw, ph)
    else
      ns:Printf("Screen: asked for %dx%d, the game is at %dx%d. Set it by hand: Options > Graphics > Display Mode: Windowed, Window Size.",
        w, h, pw, ph)
    end
    if ns.Input:Layout() ~= "handheld" then
      ns:Print("The layout is still this screen size's: \"/shards size handheld\" (Gamepad UI on) for the handheld one.")
    end
  end)
end

function Screen:Set(arg)
  arg = tostring(arg or ""):lower()
  if arg == "off" then return self:Stop() end
  local w, h = parse(arg)
  if not w then
    ns:Printf("Unknown screen: %s (deck, ally, off, or a size like 1280x800)", arg)
    return false
  end
  if not supported() then ns:Print("This client can't resize its window from an addon.") return false end
  if InCombatLockdown() then ns:Print("Not in combat.") return false end
  if not saved() then
    local size = C_VideoOptions.GetCurrentGameWindowSize()
    ns.db.global.screen = { maximize = GetCVar("gxMaximize"), w = size and size.x, h = size and size.y }
  end
  saved().key = arg
  apply("0", w, h)
  verify(w, h)
  return true
end

function Screen:Stop()
  local s = saved()
  if not s then return false end
  if InCombatLockdown() then ns:Print("Not in combat.") return false end
  ns.db.global.screen = nil
  if s.maximize == "0" then
    apply("0", s.w, s.h)
  else
    apply("1") -- fullscreen keeps its own size: untouched
  end
  return true
end
