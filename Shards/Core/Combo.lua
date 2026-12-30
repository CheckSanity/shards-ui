local addonName, ns = ...

-- Combo points (rogues, druids in Cat Form): the count, which enemy it
-- belongs to, and a row of pips. Shared by the target frame (Shards_Frames)
-- and the target's nameplate (Shards_Nameplates). Data and widgets only:
-- nothing here changes Blizzard's UI.
--
-- Each pip is a status bar from i-1 to i fed the point count, so a secret
-- count still lights the right pips without any Lua comparison.

local Compat = ns.Compat
local IsSecret, Plain = Compat.IsSecret, Compat.Plain
local Theme = ns.Theme

local Combo = {}
ns.Combo = Combo

local CLASSES = { ROGUE = true, DRUID = true }
local POWER = Enum and Enum.PowerType and Enum.PowerType.ComboPoints

-- what can change the row: global events, and the player's power events
local EVENTS = { "PLAYER_TARGET_CHANGED", "UPDATE_SHAPESHIFT_FORM" }
local PLAYER_EVENTS = { "UNIT_POWER_UPDATE", "UNIT_POWER_FREQUENT", "UNIT_MAXPOWER", "UNIT_DISPLAYPOWER" }

function Combo.UsesPoints()
  local _, class = UnitClass("player")
  return CLASSES[class] or false
end

-- register everything that can change the points on `frame`
function Combo.Register(frame)
  for _, e in ipairs(EVENTS) do pcall(frame.RegisterEvent, frame, e) end
  for _, e in ipairs(PLAYER_EVENTS) do
    if frame.RegisterUnitEvent then pcall(frame.RegisterUnitEvent, frame, e, "player")
    else pcall(frame.RegisterEvent, frame, e) end
  end
end

function Combo.Max()
  local max = POWER and UnitPowerMax and Plain(UnitPowerMax("player", POWER))
  if type(max) ~= "number" or max < 1 or max > 10 then max = 5 end
  return max
end

-- The points on your target. Combo points are one set, on one enemy: build on
-- another and the old one loses them; switch away without building and they
-- stay on the old one. GetComboPoints("player", "target") is the game's own
-- answer to exactly that (0 on any enemy that doesn't hold them).
-- UnitPower(ComboPoints) is the count on you whatever you target, so it is
-- only the fallback for clients without GetComboPoints.
-- May be secret: pass it to Paint as it is.
function Combo.Points()
  if GetComboPoints then
    local g = GetComboPoints("player", "target")
    if IsSecret(g) or type(g) == "number" then return g end
  end
  local p = POWER and UnitPower and UnitPower("player", POWER)
  if IsSecret(p) or type(p) == "number" then return p end
  return 0
end

-- rogues always; druids only in Cat Form (energy), or while points remain
function Combo.Wanted(points)
  local _, class = UnitClass("player")
  if class ~= "DRUID" then return true end
  local _, token = UnitPowerType("player")
  token = Plain(token)
  if token == nil or token == "ENERGY" then return true end
  local p = Plain(points)
  return p ~= nil and p > 0
end

-- The points to show on your target now, or nil when there should be no row
-- at all. Returns points, max. (Callers may pass their state and the event:
-- not needed, the game's per-target count says it all.)
function Combo.ForTarget(state, event, ...)
  if not (UnitExists("target") and not Compat.Friendly("target")) then return nil end
  local points = Combo.Points()
  if not Combo.Wanted(points) then return nil end
  if not IsSecret(points) and type(points) ~= "number" then points = 0 end
  return points, Combo.Max()
end

-- The points on any enemy (a nameplate's unit), so the one holding them shows
-- them while you target something else. Only when it has some: nil for none,
-- and nil when the game keeps the count secret (a secret 0 can't be told from
-- a 3, and empty pips on every plate would be noise). Returns points, max.
function Combo.OnUnit(unit)
  if not (GetComboPoints and UnitExists(unit) and not Compat.Friendly(unit)) then return nil end
  local p = Plain(GetComboPoints("player", unit))
  if type(p) ~= "number" or p <= 0 then return nil end
  if not Combo.Wanted(p) then return nil end
  return p, Combo.Max()
end

--------------------------------------------------------------------------
-- The row of pips
--------------------------------------------------------------------------

-- look: drawn by the skin, if it has pips (Core/Look.lua)
function Combo.CreateRow(parent, look)
  local row = CreateFrame("Frame", nil, parent)
  row.pips = {}
  local frames = look and ns.Look:Current().frames
  row.look = frames and frames.pip
  row:Hide()
  return row
end

-- spread `count` pips over `width` (`gap` px apart), `height` tall
function Combo.Place(row, count, width, height, gap)
  gap = row.look and row.look.gap or gap or 2
  if row.count == count and row.width == width and row.pipHeight == height then return end
  row.count, row.width, row.pipHeight = count, width, height
  local w = (width - gap * (count - 1)) / count
  for i = 1, math.max(count, #row.pips) do
    local pip = row.pips[i]
    if i <= count then
      if not pip then
        pip = Theme:CreateStatusBar(row, true)
        pip.bg:SetColorTexture(Theme:Color("selected")) -- empty pips stay visible on a dark track
        if row.look then
          ns.Look:Bar(pip, true)
          pip.shadow:Hide() -- the rim has its own
          pip.art = ns.Look:Frame(pip, "pip", pip, pip, height)
        end
        row.pips[i] = pip
      end
      pip:SetMinMaxValues(i - 1, i)
      pip:ClearAllPoints()
      pip:SetPoint("TOPLEFT", row, "TOPLEFT", (i - 1) * (w + gap), 0)
      pip:SetSize(w, height)
      pip:Show()
    elseif pip then
      pip:Hide()
    end
  end
end

-- light the pips: coloured by count, green (1) to red (all), scaled when the
-- most isn't 5; a secret count keeps one colour
function Combo.Paint(row, points, max)
  local p, color = Plain(points), "comboPoint"
  if p and p > 0 then color = "combo" .. math.min(5, math.max(1, math.ceil(p / max * 5))) end
  for i = 1, max do
    local pip = row.pips[i]
    pip:SetValue(points) -- secret numbers go straight to the widget
    pip:SetStatusBarColor(Theme:Color(color))
  end
end
