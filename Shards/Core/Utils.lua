local addonName, ns = ...

local Utils = {}
ns.Utils = Utils

--------------------------------------------------------------------------
-- Tables
--------------------------------------------------------------------------

function Utils.DeepCopy(src)
  if type(src) ~= "table" then return src end
  local copy = {}
  for k, v in pairs(src) do copy[k] = Utils.DeepCopy(v) end
  return copy
end

-- Fill missing keys in dst from defaults (recursively). Does not overwrite.
function Utils.MergeDefaults(dst, defaults)
  for k, v in pairs(defaults) do
    if type(v) == "table" then
      if type(dst[k]) ~= "table" then dst[k] = {} end
      Utils.MergeDefaults(dst[k], v)
    elseif dst[k] == nil then
      dst[k] = v
    end
  end
  return dst
end

-- Copy src into dst, overwriting (recursively for tables).
function Utils.MergeOver(dst, src)
  for k, v in pairs(src) do
    if type(v) == "table" then
      if type(dst[k]) ~= "table" then dst[k] = {} end
      Utils.MergeOver(dst[k], v)
    else
      dst[k] = v
    end
  end
  return dst
end

-- Remove from dst every leaf key that exists in template (recursively).
function Utils.ClearKeys(dst, template)
  for k, v in pairs(template) do
    if type(v) == "table" and type(dst[k]) == "table" then
      Utils.ClearKeys(dst[k], v)
    elseif type(v) ~= "table" then
      dst[k] = nil
    end
  end
end

-- Remove values equal to their default so SavedVariables only store changes.
function Utils.StripDefaults(dst, defaults)
  for k, v in pairs(defaults) do
    if type(v) == "table" and type(dst[k]) == "table" then
      Utils.StripDefaults(dst[k], v)
      if next(dst[k]) == nil then dst[k] = nil end
    elseif dst[k] == v then
      dst[k] = nil
    end
  end
end

--------------------------------------------------------------------------
-- Formatting
--------------------------------------------------------------------------

-- Short numbers look the same on every client language: 2.4k, 1.2m (never
-- the game's localized letters, e.g. "Т" on Russian clients).
function Utils.ShortValue(v)
  if not v then return "" end
  if v >= 1e6 then return ("%.1fm"):format(v / 1e6) end
  if v >= 1e3 then return ("%.1fk"):format(v / 1e3) end
  return tostring(math.floor(v + 0.5))
end

-- The same style for secret numbers, through the game's shortener (fine with
-- secrets) with our own suffixes. If this client's shortener ignores them,
-- English clients get the game's style and other languages the whole number,
-- so no localized letters show. Returns text (or the number) for a widget.
local ABBREVIATE_OPTIONS = { breakpointData = {
  { breakpoint = 1e6, abbreviation = "m", significandDivisor = 1e5, fractionDivisor = 10, abbreviationIsGlobal = false },
  { breakpoint = 1e3, abbreviation = "k", significandDivisor = 100, fractionDivisor = 10, abbreviationIsGlobal = false },
  { breakpoint = 0, abbreviation = "", significandDivisor = 1, fractionDivisor = 1, abbreviationIsGlobal = false },
} }

-- does this client's shortener follow our breakpoints? (tested once, on a plain number)
local optionsOK
local function abbreviateOptionsOK(f)
  if optionsOK == nil then
    local ok, s = pcall(f, 2534, ABBREVIATE_OPTIONS)
    optionsOK = ok and s == "2.5k" or false
  end
  return optionsOK
end

function Utils.AbbreviateSecret(v)
  local f = AbbreviateNumbers or AbbreviateLargeNumbers
  if f and abbreviateOptionsOK(f) then return f(v, ABBREVIATE_OPTIONS) end
  local english = GetLocale and GetLocale():sub(1, 2) == "en"
  if f and english then return f(v) end
  return v
end

function Utils.FormatTime(seconds)
  if seconds >= 3600 then return ("%dh"):format(math.ceil(seconds / 3600)) end
  if seconds >= 60 then return ("%dm"):format(math.ceil(seconds / 60)) end
  if seconds >= 10 then return ("%d"):format(math.floor(seconds + 0.5)) end
  return ("%.1f"):format(seconds)
end

function Utils.ClassColor(classFile)
  local c = (CUSTOM_CLASS_COLORS or RAID_CLASS_COLORS)[classFile]
  if c then return c.r, c.g, c.b end
  return 1, 1, 1
end

-- Blizzard's buff / debuff frame stops listening. Not before it has made its first
-- list (auraInfo, at PLAYER_ENTERING_WORLD): the gamepad's radial menu asks it
-- "any auras?" and fails on a missing list. Never fill that field ourselves: our
-- taint would go through everything the radial opens.
function ns:SilenceAuraFrame(frame)
  if not frame.HasActiveAura or frame.auraInfo then return frame:UnregisterAllEvents() end
  if frame.shardsSilencing then return end
  frame.shardsSilencing = true
  C_Timer.NewTicker(0.5, function(ticker)
    if not frame.auraInfo then return end
    ticker:Cancel()
    frame:UnregisterAllEvents()
  end)
end

--------------------------------------------------------------------------
-- Combat queue: run protected-frame changes once combat ends
--------------------------------------------------------------------------

local combatQueue = {}

function ns:RunAfterCombat(fn, ...)
  if not InCombatLockdown() then
    return fn(...)
  end
  table.insert(combatQueue, { fn = fn, args = { ... } })
end

ns:RegisterEvent("PLAYER_REGEN_ENABLED", Utils, function()
  local queue = combatQueue
  combatQueue = {}
  for _, job in ipairs(queue) do
    ns:SafeCall("RunAfterCombat", job.fn, unpack(job.args))
  end
end)

--------------------------------------------------------------------------
-- Blizzard's frame out of the way for good: hidden, in a parent that never shows.
-- Hidden and moved by a secure snippet, not by our call. Hide() / SetParent() on an
-- Edit Mode frame (frame.system) from our code run Blizzard's OnHide and its layout of
-- managed frames as ours; the lists they write stay tainted, and Edit Mode, which reads
-- them when it opens, is then refused TargetUnit() (docs/GAMEPAD.md "Taint").
--------------------------------------------------------------------------

local parking

function ns:IsParked(frame)
  return parking ~= nil and frame ~= nil and frame:GetParent() == parking
end

-- A part of a Blizzard frame that may stay on the screen (its cast bar, its target of target):
-- its code asks the parent for methods, so it keeps its place there, unseen and without events.
-- Parked, it broke Edit Mode with a gamepad: Blizzard's focus frame laid out its buffs and its
-- cast bar's parent was ours.
local muted = {}
function ns:MutePart(frame)
  if not frame or muted[frame] then return end
  if InCombatLockdown() then return self:RunAfterCombat(function() ns:MutePart(frame) end) end
  muted[frame] = true
  frame:UnregisterAllEvents()
  frame:EnableMouse(false)
  frame:SetAlpha(0)
  hooksecurefunc(frame, "SetAlpha", function(f, a)
    if ns.Compat.IsSecret(a) or a ~= 0 then f:SetAlpha(0) end
  end)
end

function ns:Park(frame)
  if not frame or self:IsParked(frame) then return end
  if InCombatLockdown() then return self:RunAfterCombat(function() ns:Park(frame) end) end
  if not parking then
    parking = CreateFrame("Frame", nil, nil, "SecureHandlerBaseTemplate")
    parking:Hide()
  end
  pcall(function()
    SecureHandlerSetFrameRef(parking, "frame", frame)
    SecureHandlerExecute(parking, [[
      local frame = self:GetFrameRef("frame")
      frame:Hide(true)
      frame:SetParent(self)
    ]])
  end)
  if not self:IsParked(frame) then -- a frame the snippet may not touch
    frame:Hide()
    frame:SetParent(parking)
  end
end
