local ns = Shards -- the core's namespace (this file is part of a load-on-demand pack)

-- Gamepad Bars: the small rings (docs/GAMEPAD.md "Rings"). Blizzard opens a wheel on
--   LB+LT / RB+RT   the class's own things (forms, auras, stances, pet commands and spells)
--   a flyout slot   a spell on the bar that holds several
-- and the right stick picks from it: aim, let the stick go back, it casts.
-- Blizzard's wheel keeps doing all of that, unseen (alpha 0: M:QuietBlizzard);
-- ours show what it holds and where the stick points, each thing in the very
-- direction Blizzard has it. Closed, a class ring is one icon (the form or stance
-- you are in, the pet); open, all eight places show, the empty ones as empty slots.
-- Read-only: only Blizzard's own code may cast from
-- a stick, so nothing here is clicked, bound or written to its frames.

local ActionButton = ns.ActionButton
local Theme = ns.Theme
local Plain = ns.Compat.Plain
local M = ns:GetModule("GamepadBars")
local Look = M.Look

local SIZE, RADIUS = 26, 44 -- at Size 1: a button, and its middle from the ring's middle
local ICON = 32             -- the icon a closed ring folds into (the middle of an open one)
local OPEN_SCALE = 1.2      -- the ring being picked from
local QUIET_ALPHA, ASIDE_ALPHA = 0.6, 0.35
local IDLE_POLL = 0.25      -- closed rings: what they hold changes rarely

-- Blizzard's wheels (globals); the slot one also serves the class spells
M.WHEELS = { "GamepadSpellFlyout", "GamepadPetActionFlyout", "GamepadPetSpellFlyout" }

local CLASS_RINGS = {
  { key = "LeftClassAction", side = -1, keys = { "PADLSHOULDER", "PADLTRIGGER" }, text = { "LB", "LT" } },
  { key = "RightClassAction", side = 1, keys = { "PADRSHOULDER", "PADRTRIGGER" }, text = { "RB", "RT" } },
}

-- where Blizzard's wheel has each pet command (PetClassFlyouts.xml): 1 up, then clockwise
local PET_PLACE = {
  PET_ACTION_ATTACK = 1, PET_ACTION_FOLLOW = 2, PET_ACTION_MOVE_TO = 3,
  PET_MODE_PASSIVE = 5, PET_MODE_DEFENSIVEASSIST = 6, PET_MODE_ASSIST = 7,
}
local BEAR, DIRE_BEAR = 5487, 9634 -- one place on the wheel, like two ranks

--------------------------------------------------------------------------
-- What a ring holds: a list of { place = 1-8, pet = index } or { place, spell = id }
--------------------------------------------------------------------------

local function petCommands()
  local list = {}
  for i = 1, NUM_PET_ACTION_SLOTS or 10 do
    local name, _, isToken = GetPetActionInfo(i)
    name = Plain(name)
    local place = Plain(isToken) and name and PET_PLACE[name]
    if place then list[#list + 1] = { place = place, pet = i } end
  end
  return list
end

local function petSpells()
  local list = {}
  for i = 1, NUM_PET_ACTION_SLOTS or 10 do
    local spellID = select(7, GetPetActionInfo(i))
    if type(spellID) ~= "nil" then list[#list + 1] = { place = #list + 1, pet = i } end
  end
  return list
end

-- a pet spell the pet can cast by itself: its name, and whether it does
local function autocast(i)
  local name, _, isToken, _, allowed, enabled = GetPetActionInfo(i)
  name = Plain(name)
  if Plain(allowed) ~= true or Plain(isToken) or type(name) ~= "string" then return nil end
  return name, Plain(enabled) == true
end

-- a flyout's known spells, highest rank each, placed as SpellFlyoutMixin:Toggle
-- does: an unknown spell leaves its place empty
local function flyoutSpells(flyoutID)
  local list, place = {}, 0
  local _, _, slots = GetFlyoutInfo(flyoutID)
  local prevID, prevName, last
  for i = 1, slots or 0 do
    local spellID, _, known, name = GetFlyoutSlotInfo(flyoutID, i)
    if prevName ~= name and not (prevID == BEAR and spellID == DIRE_BEAR) then place = place + 1 end
    if known then
      if last and last.place == place then
        last.spell, last.name = spellID, name -- ranks come in rising order
      else
        last = { place = place, spell = spellID, name = name }
        list[#list + 1] = last
      end
    end
    prevID, prevName = spellID, name
  end
  return list
end

-- an open wheel: exactly the buttons Blizzard put on it
local function wheelEntries(wheel)
  local list = {}
  for _, bb in ipairs(wheel.buttons or {}) do
    if bb:IsShown() and bb.layoutIndex then
      list[#list + 1] = { place = bb.layoutIndex, pet = bb.petActionID, source = bb,
        spell = not bb.petActionID and bb.spellID or nil, name = bb.spellName }
    end
  end
  return list
end

local function closedEntries(theirs, side)
  if theirs.flyoutID and theirs.flyoutID ~= 0 then return flyoutSpells(theirs.flyoutID) end
  if side < 0 then return petCommands() end
  return petSpells()
end

--------------------------------------------------------------------------
-- Frames
--------------------------------------------------------------------------

local function newButton(ring)
  local b = ActionButton:Create(nil, ring, { display = true, kind = "none", size = SIZE })
  b.showEmpty = false
  b.hotkey:Hide()
  b:Hide()
  return b
end

local function newRing(root, def)
  local ring = CreateFrame("Frame", nil, root)
  ring.def = def
  ring.buttons = {}
  for i = 1, 8 do ring.buttons[i] = newButton(ring) end
  ring.middle = newButton(ring) -- the folded ring's icon, or the slot the wheel came from
  ring.chips = {}
  for i, key in ipairs(def.keys or {}) do ring.chips[i] = Look.glyphChip(ring, def.text[i], key) end
  ring.stick = Look.glyphChip(ring, "RS", _G.GAMEPAD_STICK_RIGHT or "PADRSTICK")
  ring.hint = Theme:CreateFontString(ring, 12, "OVERLAY", "OUTLINE")
  ring.hint:SetPoint("BOTTOM", ring, "TOP", 0, 6)
  ring:Hide()
  return ring
end

function M:BuildRings()
  self.rings = {}
  for i, def in ipairs(CLASS_RINGS) do self.rings[i] = newRing(self.root, def) end
  self.slotRing = newRing(self.root, {})
  self.slotRing:SetFrameLevel(self.root:GetFrameLevel() + 40)
  -- owns the auto-cast key: let go before a fight, and when the bars go
  local owner = CreateFrame("Frame", nil, self.root)
  local function free()
    if not InCombatLockdown() then
      ClearOverrideBindings(owner)
      self.autoBound = nil
    end
  end
  owner:RegisterEvent("PLAYER_REGEN_DISABLED")
  owner:SetScript("OnEvent", free)
  owner:SetScript("OnHide", free)
  self.autoOwner = owner
end

-- Auto-cast from the pad (Blizzard has it on the right mouse button only): while
-- the stick is on a pet spell that can, LB turns it on or off. The press goes to
-- a secure button (the game's own /petautocasttoggle), bound only then and out
-- of combat; it closes the wheel like any press, so nothing is cast.
local AUTO_KEY = "PADLSHOULDER"
function M:UpdateAutocast(ring, wheel)
  local name, on, can
  if ring then
    local pick = wheel.selection and wheel.selection.petActionID
    if pick then name, on = autocast(pick) end
    for _, bb in ipairs(wheel.buttons or {}) do
      if bb:IsShown() and bb.petActionID and autocast(bb.petActionID) then can = true end
    end
  end
  local combat = InCombatLockdown()
  for _, r in ipairs(self.rings) do
    local text = ""
    if r == ring and can then
      local glyph = combat and "" or (ns.Gamepad:GlyphMarkup(AUTO_KEY, nil, 12) .. " ")
      if name and combat then text = on and "Auto-cast is on" or "Auto-cast is off"
      elseif name then text = glyph .. (on and "Turn auto-cast off" or "Turn auto-cast on")
      elseif not combat then text = "Aim, then " .. glyph .. "for auto-cast" end
    end
    if r.hintText ~= text then
      r.hintText = text
      r.hint:SetText(text)
    end
  end
  if combat or name == self.autoBound then return end
  ClearOverrideBindings(self.autoOwner)
  self.autoBound = name
  local button = name and ns.Pad:AutocastButton(name)
  if button then SetOverrideBindingClick(self.autoOwner, true, AUTO_KEY, button:GetName(), "LeftButton") end
end

function M:LayoutRing(ring)
  local s = self.db.scale * (ring.open and OPEN_SCALE or 1)
  local size, radius = math.floor(SIZE * s + 0.5), RADIUS * s
  ring:SetSize(2 * radius + size, 2 * radius + size)
  ring:ClearAllPoints()
  local g = self.geo
  if ring.def.side then
    ring:SetPoint("CENTER", self.root, "BOTTOM", ring.def.side * g.x, g.yRing)
  else
    ring:SetPoint("CENTER", self.root, "BOTTOM", 0, g.yAbove) -- in the LT+RT bar's place
  end
  for i, b in ipairs(ring.buttons) do
    Look.padLook(b, size, true)
    local angle = (i - 1) * math.pi / 4
    b:ClearAllPoints()
    b:SetPoint("CENTER", ring, "CENTER", radius * math.sin(angle), radius * math.cos(angle))
  end
  -- the icon keeps its size and place, open or closed
  local icon = math.floor(ICON * self.db.scale + 0.5)
  Look.padLook(ring.middle, icon, true)
  ring.middle.mirrorTex, ring.middle.mirrorAtlas = false, false -- its picture again after a restyle
  ring.middle:ClearAllPoints()
  ring.middle:SetPoint("CENTER")
  local chip = math.max(18, math.floor(SIZE * self.db.scale * 0.6 + 0.5))
  for i, c in ipairs(ring.chips) do -- side by side under the icon
    Look.sizeChip(c, chip)
    c:ClearAllPoints()
    c:SetPoint("CENTER", ring, "CENTER", (i - 1.5) * (chip + 2), -(icon + chip) / 2 - 4)
  end
  Look.sizeChip(ring.stick, chip)
  ring.stick:SetFrameLevel(ring.middle:GetFrameLevel() + 12)
  ring.stick:ClearAllPoints()
  ring.stick:SetPoint("CENTER", ring.middle, "TOPRIGHT", -1, -1)
end

-- how tall a ring stands (Geometry)
function M:RingHeight()
  return (2 * RADIUS + SIZE) * self.db.scale
end

--------------------------------------------------------------------------
-- Showing
--------------------------------------------------------------------------

-- a pet spell's auto-cast: Blizzard's gold corners, bright when on, faint when off
local function markAuto(b, petIndex)
  local name, on
  if petIndex then name, on = autocast(petIndex) end
  if name and not b.auto then
    b.auto = b.over:CreateTexture(nil, "OVERLAY", nil, 2)
    b.auto:SetAtlas("gamepad-actionbar-squareslot-petautocastcorners")
    b.auto:SetAllPoints(b)
  end
  if not b.auto then return end
  b.auto:SetShown(name ~= nil)
  b.auto:SetDesaturated(not on)
  b.auto:SetAlpha(on and 1 or 0.35)
end

local function fill(b, entry)
  local kind = entry.pet and "pet" or "spell"
  if b.kind ~= kind or b.petIndex ~= entry.pet or b.spellID ~= entry.spell then
    b.kind, b.petIndex, b.spellID = kind, entry.pet, entry.spell
    b.spellOnly = entry.spell and true or nil
    b.spellName = entry.name
    b.icon:SetTexCoord(0, 1, 0, 1)
    ActionButton.Update(b)
    b.bg:Hide()
  end
  b.mirrorHas = true
  Look.setFilled(b, true)
  markAuto(b, entry.pet)
  b:Show()
end

-- a place with nothing in it: the empty slot's art, as on the bars
local function empty(b)
  if b.kind ~= "none" then
    b.kind, b.petIndex, b.spellID = "none", nil, nil
    b.icon:SetTexture(nil)
    b.cdText:SetText("")
    b.cdEnd = nil
    b.cooldown:Clear()
    if b.glow then b.glow:Hide() end
    b.bg:Hide()
    b:SetAlpha(1)
  end
  b.mirrorHas = false
  Look.setFilled(b, false)
  markAuto(b, nil)
  b:Show()
end

-- the icon of a class ring: what Blizzard's own button shows (the active form
-- or stance, a pet spell); the pet's portrait is drawn anew, it can't be copied
local function classIcon(b, theirs)
  markAuto(b, nil)
  if b.glow then b.glow:Hide() end
  Look.mirror(b, theirs)
  local special = theirs.SpecialActionIcon
  if special and special:IsShown() and UnitExists("pet") then
    SetPortraitTexture(b.icon, "pet")
    b.mirrorTex, b.mirrorAtlas = false, false
    b.mirrorHas = true
    b.bg:Show()
    Look.setFilled(b, true)
  end
  b:Show()
end

local function select8(b, on)
  if on and not b.pickRing then
    b.pickRing = Theme:CreateRing(b)
    b.pickRing:SetColor("windowFocus", 0.9)
  end
  if b.pickRing then b.pickRing:SetShown(on) end
end

-- entries nil: nothing to show. wheel: Blizzard's, when it is open for this ring.
-- from: the button of Blizzard's the wheel belongs to (the icon in the middle)
function M:ShowRing(ring, entries, wheel, alpha, from)
  if not entries or #entries == 0 then
    ring.open = false
    ring:Hide()
    return
  end
  local open = wheel ~= nil
  if open ~= ring.open or not ring.laid or self.dirty then
    ring.open, ring.laid = open, true
    self:LayoutRing(ring)
  end
  local at = {}
  if open then
    for _, e in ipairs(entries) do at[e.place] = e end
  end
  local picked = wheel and wheel.selection
  for i, b in ipairs(ring.buttons) do
    local e = at[i]
    if not open then
      b:Hide()
    elseif e then
      fill(b, e)
    else
      empty(b)
    end
    select8(b, e ~= nil and picked ~= nil and picked == e.source)
  end
  if not ring.def.side then
    Look.mirror(ring.middle, from)
    ring.middle:Show()
  elseif not open and #entries == 1 then
    fill(ring.middle, entries[1]) -- no wheel for one spell: cast at once, so its cooldown shows here
  else
    classIcon(ring.middle, from)
  end
  for _, c in ipairs(ring.chips) do c:SetShown(self.db.glyphs and not open) end
  ring.stick:SetShown(self.db.glyphs and open)
  ring:SetAlpha(alpha)
  ring:Show()
end

-- mouse off on the wheel's buttons too (Blizzard makes them as it needs them):
-- unseen, they would still catch clicks
function M:QuietWheel(wheel)
  if InCombatLockdown() or not self.quiet then return end
  for _, bb in ipairs(wheel.buttons or {}) do
    if bb:IsMouseEnabled() then
      bb:EnableMouse(false)
      table.insert(self.mouseOff, bb)
    end
  end
end

-- every OnTick (after the bars): pu is Blizzard's page unit
function M:UpdateRings(pu)
  local now = GetTime()
  local left, right = pu.LeftClassAction, pu.RightClassAction
  local slotWheel = _G.GamepadSpellFlyout
  local from = slotWheel and slotWheel:IsShown() and slotWheel.flyoutButton
  if from == left or from == right then from = nil end
  local wheels, anyOpen = {}, from and true or false
  for i, ring in ipairs(self.rings) do
    local theirs = pu[ring.def.key]
    local wheel = theirs and theirs.popup
    if wheel and wheel:IsShown() and wheel.flyoutButton == theirs then
      wheels[i], anyOpen = wheel, true
    end
  end

  for i, ring in ipairs(self.rings) do
    local theirs = pu[ring.def.key]
    local wheel = wheels[i]
    if not (theirs and theirs:IsShown()) then
      self:ShowRing(ring, nil)
      ring.nextPoll = nil
    elseif wheel then
      self:QuietWheel(wheel)
      self:ShowRing(ring, wheelEntries(wheel), wheel, 1, theirs)
      ring.nextPoll = nil -- closed again: at once
    elseif self.dirty or anyOpen ~= self.ringOpen or not ring.nextPoll or now >= ring.nextPoll then
      ring.nextPoll = now + IDLE_POLL
      self:ShowRing(ring, closedEntries(theirs, ring.def.side), nil,
        (anyOpen or self.targeting) and ASIDE_ALPHA or QUIET_ALPHA, theirs)
    end
  end
  self.ringOpen = anyOpen
  local at = (wheels[1] and 1) or (wheels[2] and 2)
  self:UpdateAutocast(at and self.rings[at], at and wheels[at])

  -- a flyout slot: its ring stands where the LT+RT bar is, which steps aside
  local above = self.bars.bottom
  if from then
    self:QuietWheel(slotWheel)
    self:ShowRing(self.slotRing, wheelEntries(slotWheel), slotWheel, 1, from)
    above:SetAlpha(0)
    self.slotOpen = true
  elseif self.slotOpen then
    self.slotOpen = false
    self:ShowRing(self.slotRing, nil)
    self.relay = true -- the LT+RT bar back to its own strength (next tick)
  end
end
