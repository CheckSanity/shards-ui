local ns = Shards -- the core's namespace (this file is part of a load-on-demand pack)

-- Gamepad Bars — docs/GAMEPAD.md "Gamepad Bars", prototype board
-- "Shards · Gamepad action bars · prototype".
--
-- With Blizzard's gamepad UI on, Blizzard's own gamepad bar
-- (GamepadMainActionBarFrame) keeps doing the work: the pad presses its
-- buttons, LT / RT / LT+RT swap its layers, LB / RB bring its targeting bars,
-- LB+RB its shortcuts, and spells sit in its gamepad slots. It is made
-- invisible (never hidden: it is an Edit Mode frame, CLAUDE.md "Taint") and
-- these bars show what it holds, where the keyboard bars sit on the desktop
-- layout (bottom centre, under the cast bar and the group row):
--
--      ( LB+LT ring )     [ LT + RT ]     ( RB+RT ring )     GamepadRings.lua
--      [ LT layer ]       [ base layer ]       [ RT layer ]
--
-- Each bar holds a D-pad diamond and a face-button diamond, like Blizzard's.
-- The bar the triggers bring is the larger one, with button glyphs; the others
-- are a size smaller and quieter. While LB or RB targets, every bar keeps its
-- buttons and only dims: none of them can be used then. LB+RB (shortcuts) takes
-- the base layer's place, as it does in Blizzard's bar.
--
-- Read-only towards Blizzard: we read its active bar, page and buttons, and
-- never write a field or call a method that changes them. (Placing something
-- on a slot is the game's PlaceAction on that slot, below.)

local Theme = ns.Theme
local ActionButton = ns.ActionButton
local Plain = ns.Compat.Plain

local SETTINGS = {
  { section = "Bars", layout = "gamepadbars", desc = "Changes show on screen right away." },
  { key = "scale", type = "range", label = "Size", min = 0.7, max = 1.5, step = 0.05,
    desc = "Size of the whole block. 1 fits where the keyboard bars sit." },
  { key = "glyphs", pad = "follow", type = "toggle", default = true, label = "Show button hints",
    desc = "The pad button (A, B, X, Y, the D-pad arrows) beside each button of the bar in use." },
}

local M = ns:NewModule("GamepadBars", {
  settings = SETTINGS,
  defaults = { scale = 1, glyphs = true },
  presets = {
    desktop = { scale = 1 },
    handheld = { scale = 0.8 }, -- 741 x 183: leaves 269 each side
  },
})

-- bottom centre, a little above the screen edge (no XP bar under it in Gamepad mode)
local POINTS = {
  desktop = { "BOTTOM", "BOTTOM", 0, 46 },
  handheld = { "BOTTOM", "BOTTOM", 0, 12 },
}

-- Button sizes at Size 1: the bar in use, the others; the space between bars.
local BIG, SMALL = 43, 34 -- 20% up from 36 / 28: the bar read too small
local COL_GAP, ROW_GAP = 26, 12
local QUIET_ALPHA = 0.6       -- the bars not in use: a light fade
local TARGETING_ALPHA = 0.35  -- the trigger layers while LB / RB targets (as Blizzard's)

-- Button order on every bar (GAMEPADACTIONBUTTON1-8): D-pad left, up, right,
-- down, then face left, top, right, bottom.
local GLYPHS = { "←", "↑", "→", "↓", "X", "Y", "B", "A" }
local DIAMOND = { { -1, 0 }, { 0, 1 }, { 1, 0 }, { 0, -1 } }

-- One bar of buttons of size b: two flattened diamonds side by side, as in
-- Blizzard's bar. Returns the bar's size and each button's offset from its middle.
local function geometry(b)
  local h = math.floor(b * 1.24 + 0.5) -- left / right neighbours from a diamond's middle: room for the hints
  local v = math.floor(b * 0.72 + 0.5) -- up / down neighbours (flattened, like Blizzard's)
  local gap = math.floor(b * 0.45 + 0.5) -- between the two diamonds
  local c = h + b / 2 + gap / 2        -- each diamond's middle from the bar's middle
  local pos = {}
  for i = 1, 8 do
    local d = DIAMOND[(i - 1) % 4 + 1]
    pos[i] = { (i <= 4 and -c or c) + d[1] * h, d[2] * v }
  end
  return { size = b, w = 2 * (2 * h + b) + gap, h = 2 * v + b, pos = pos }
end

-- Blizzard's four places (page unit anchors) and where each goes on our row.
local SLOTS = {
  { key = "top", anchor = "TopCenteredAnchor", std = "topBar", place = "center" },
  { key = "left", anchor = "LeftCenteredAnchor", std = "leftBar", place = "left", tag = "LT" },
  { key = "right", anchor = "RightCenteredAnchor", std = "rightBar", place = "right", tag = "RT" },
  { key = "bottom", anchor = "BottomCenteredAnchor", std = "bottomBar", place = "above", tag = "LT+RT" },
}

-- what the base layer's place shows while LB / RB / LB+RB is held
local OVERRIDE_TAGS = {
  friendlyTargetingBar = "LB · Friendly", hostileTargetingBar = "RB · Hostile",
  shortcutsBar = "LB+RB · Shortcuts", possessBar = "Possess", stanceBar = "Stance",
}
local TARGETING = { friendlyTargetingBar = true, hostileTargetingBar = true, shortcutsBar = true }

local POLL = 0.05

--------------------------------------------------------------------------
-- State
--------------------------------------------------------------------------

-- On while Blizzard's gamepad UI runs its gamepad bar.
function M:IsLive()
  return ns.Gamepad:IsBlizzardPadUI() and _G.GamepadMainActionBarFrame ~= nil
end

local function pageUnit()
  local f = _G.GamepadMainActionBarFrame
  return f and f.PageUnit
end

local function keyOf(bars, bar)
  if not (bars and bar) then return nil end
  for key, b in pairs(bars) do
    if b == bar then return key end
  end
end

-- the bar Blizzard shows in one place: the active one if it sits there, else
-- the standard bar, else an override (possess, stance, targeting) parked there
local function barAt(pu, bars, slot, active)
  local anchor = pu[slot.anchor]
  if not anchor then return nil end
  if active and active:GetParent() == anchor and active:IsShown() then return active end
  local std = bars[slot.std]
  if std and std:IsShown() then return std end
  for _, bar in pairs(bars) do
    if bar ~= std and bar:GetParent() == anchor and bar:IsShown() then return bar end
  end
end

--------------------------------------------------------------------------
-- Frames
--------------------------------------------------------------------------

-- The pad-button hint: the controller's own glyph (Blizzard's atlas for the
-- pad in use: Xbox, PlayStation or generic - ns.Gamepad:GlyphAtlas), the same
-- art the game's menus show. Without one (older client, no pad) a small
-- neutral disc with the letter or arrow.
local DISC = "Interface\\CHARACTERFRAME\\TempPortraitAlphaMask" -- a white disc we tint
-- the pad key behind each button (GAMEPADACTIONBUTTON1-8)
local PAD_KEYS = { "PADDLEFT", "PADDUP", "PADDRIGHT", "PADDDOWN", "PAD3", "PAD4", "PAD2", "PAD1" }

local function glyphChip(parent, text, key)
  local chip = CreateFrame("Frame", nil, parent)
  chip:SetSize(16, 16)
  chip.key = key
  -- a soft dark disc just under the glyph (a touch smaller than it): it stands out on any
  -- icon and on the slot frame, as Blizzard's own bar draws it
  chip.shadow = chip:CreateTexture(nil, "BACKGROUND")
  chip.shadow:SetPoint("CENTER")
  chip.shadow:SetTexture(DISC)
  chip.shadow:SetVertexColor(0, 0, 0, 0.7)
  chip.art = chip:CreateTexture(nil, "ARTWORK")
  chip.art:SetAllPoints()
  if chip.art.SetSnapToPixelGrid then chip.art:SetSnapToPixelGrid(true) end
  if chip.art.SetTexelSnappingBias then chip.art:SetTexelSnappingBias(0) end
  chip.bg = chip:CreateTexture(nil, "ARTWORK")
  chip.bg:SetAllPoints()
  chip.bg:SetTexture(DISC)
  chip.bg:SetVertexColor(0.05, 0.05, 0.06, 0.95)
  chip.text = Theme:CreateFontString(chip, 9, "OVERLAY")
  chip.text:SetPoint("CENTER", 0, 0)
  chip.text:SetText(text)
  return chip
end

-- size the hint for a chip of `size` px, and pick the controller's art
local function sizeChip(chip, size)
  chip:SetSize(size, size)
  chip.shadow:SetSize(size - 2, size - 2) -- just under the glyph's own ring: contrast, no extra room
  local atlas = ns.Gamepad and ns.Gamepad:GlyphAtlas(chip.key)
  if atlas and atlas ~= chip.atlas then
    local ok = pcall(chip.art.SetAtlas, chip.art, atlas)
    if not ok then atlas = nil end
  end
  chip.atlas = atlas
  chip.art:SetShown(atlas ~= nil)
  chip.bg:SetShown(atlas == nil)
  chip.text:SetShown(atlas == nil)
  chip.text:SetFont(Theme:Font(), math.max(8, math.floor(size * 0.55 + 0.5)), "")
end

-- The gamepad buttons' look: Blizzard's classic action button (the user's
-- call: "classic Blizzard style, Blizzard icons, keep our shape") - the icon
-- filling the button, the Quickslot frame around it (the empty-slot art when
-- nothing is there), Blizzard's number font. Our layout, Blizzard's buttons.
local QUICKSLOT = [[Interface\Buttons\UI-Quickslot2]]   -- the frame around a filled button
local EMPTY_SLOT = [[Interface\Buttons\UI-Quickslot]]   -- an empty slot
local FRAME_RATIO = 64 / 36                             -- Blizzard's 64 px art around a 36 px button

local function setFilled(b, has)
  if b.blizzFilled == has then return end
  b.blizzFilled = has
  b.blizzFrame:SetTexture(has and QUICKSLOT or EMPTY_SLOT)
  b.blizzFrame:SetAlpha(has and 1 or 0.5)
end

local function padLook(b, size, big)
  ActionButton.Style(b, size, { border = "thin", backdrop = "glass", showKeybinds = false, showCounts = big })
  b.hotkey:Hide()
  -- our own dressing off: dark cell, edge, shadow
  b.bg:Hide() -- shown again only behind Blizzard's see-through pictures (mirror)
  b.bg:ClearAllPoints()
  b.bg:SetAllPoints(b)
  if b.shadow then b.shadow:Hide() end
  for _, t in ipairs(b.edge or {}) do t:Hide() end
  b.icon:ClearAllPoints()
  b.icon:SetAllPoints(b)
  b.icon:SetTexCoord(0, 1, 0, 1)
  if not b.blizzFrame then
    b.blizzFrame = b.over:CreateTexture(nil, "ARTWORK", nil, -1)
    b.blizzFrame:SetPoint("CENTER", b, "CENTER", 0, -1)
    local hl = b:CreateTexture(nil, "HIGHLIGHT")
    hl:SetTexture([[Interface\Buttons\ButtonHilight-Square]])
    hl:SetBlendMode("ADD")
    hl:SetAllPoints(b)
  end
  local frame = math.floor(size * FRAME_RATIO + 0.5)
  b.blizzFrame:SetSize(frame, frame)
  b.blizzFilled = nil
  setFilled(b, b.hasAction or b.mirrorHas or false)
  if _G.NumberFontNormal then
    local font, _, flags = _G.NumberFontNormal:GetFont()
    if font then b.count:SetFont(font, math.max(10, math.floor(size * 0.33 + 0.5)), flags) end
  end
end

local function newButton(parent, i)
  local b = ActionButton:Create(nil, parent, { display = true, size = SMALL })
  b.showEmpty = true
  b.glyph = glyphChip(b.over, GLYPHS[i], PAD_KEYS[i])
  b.hotkey:Hide()
  return b
end

local function newBar(root, slot)
  local bar = CreateFrame("Frame", nil, root)
  bar.slot = slot
  bar.buttons = {}
  for i = 1, 8 do bar.buttons[i] = newButton(bar, i) end
  bar.tag = Theme:CreateFontString(bar, 10, "OVERLAY")
  bar.tag:SetTextColor(Theme:Color("textMuted"))
  return bar
end

function M:Build()
  local root = CreateFrame("Frame", nil, UIParent)
  root:SetFrameStrata("MEDIUM")
  self.root = root
  self.bars = {}
  for _, slot in ipairs(SLOTS) do self.bars[slot.key] = newBar(root, slot) end
  self:BuildRings() -- LB+LT / RB+RT and flyout slots (GamepadRings.lua)
  self.note = Theme:CreateFontString(root, 10, "OVERLAY") -- page / LB · RB layer, right of the top bar
  self.note:SetTextColor(Theme:Color("textMuted"))

  root:SetScript("OnUpdate", function(_, elapsed) self:OnTick(elapsed) end)
  self:Layout()
  local preset = ns.Input:Layout()
  ns.Movers:Register(root, "gamepadbars", "Gamepad bars", POINTS[preset] or POINTS.desktop)
end

-- where each place's middle sits in the block, for the current Size
function M:Geometry()
  local s = self.db.scale
  local big, small = geometry(math.floor(BIG * s + 0.5)), geometry(math.floor(SMALL * s + 0.5))
  local colGap, rowGap = COL_GAP * s, ROW_GAP * s
  local x = big.w / 2 + small.w / 2 + colGap         -- side bars: room for either to be the big one
  local yRow = big.h / 2                             -- the row's middle above the block's bottom
  local yAbove = yRow + (big.h + small.h) / 2 + rowGap -- the bar above: clear of the row either way
  local ring = self:RingHeight() -- above the side bars, whichever of them is the big one
  local yRing = big.h + rowGap + ring / 2
  return {
    big = big, small = small, yRing = yRing,
    places = { center = { 0, yRow }, left = { -x, yRow }, right = { x, yRow }, above = { 0, yAbove } },
    w = 2 * (x + big.w / 2), h = math.max(yAbove + big.h / 2, yRing + ring / 2), x = x, yAbove = yAbove,
  }
end

-- one bar, big (the one in use) or small
function M:LayoutBar(bar, big)
  local g = self.geo
  local geo = big and g.big or g.small
  bar.big = big
  local p = g.places[bar.slot.place]
  bar:SetSize(geo.w, geo.h)
  bar:ClearAllPoints()
  bar:SetPoint("CENTER", self.root, "BOTTOM", p[1], p[2])
  for i, b in ipairs(bar.buttons) do
    padLook(b, geo.size, big)
    b.hotkey:Hide()
    b:ClearAllPoints()
    b:SetPoint("CENTER", bar, "CENTER", geo.pos[i][1], geo.pos[i][2])
    local chip = math.max(18, math.floor(geo.size * 0.55 + 0.5))
    sizeChip(b.glyph, chip)
    -- top-right corner, a little over the edge: the bottom-right is the count's (charges, items)
    b.glyph:ClearAllPoints()
    b.glyph:SetPoint("CENTER", b, "TOPRIGHT", -math.floor(chip * 0.1), -math.floor(chip * 0.1))
    -- above the slot frame and the editor's gold edge (CreateRing: button level + 5)
    b.glyph:SetFrameLevel(b:GetFrameLevel() + 12)
    b.glyph:SetShown(big and self.db.glyphs)
    b.mirrorTex = false -- re-apply pictures after a restyle
  end
  bar.tag:ClearAllPoints()
  local place = bar.slot.place
  if place == "left" then
    bar.tag:SetPoint("RIGHT", bar, "LEFT", -6, 0)
  elseif place == "right" then
    bar.tag:SetPoint("LEFT", bar, "RIGHT", 6, 0)
  else
    bar.tag:SetPoint("RIGHT", bar, "LEFT", -8, 0)
  end
end

function M:Layout()
  local root = self.root
  if not root then return end
  self.geo = self:Geometry()
  local g = self.geo
  root:SetSize(g.w, g.h)
  for _, bar in pairs(self.bars) do self:LayoutBar(bar, bar.big or false) end
  self.note:ClearAllPoints()
  self.note:SetPoint("LEFT", self.bars.bottom, "RIGHT", 8, 0)
  self.dirty = true
  if ns.Movers:Get("gamepadbars") then ns.Movers:UpdateSize("gamepadbars") end
end

--------------------------------------------------------------------------
-- Mirroring Blizzard's bar
--------------------------------------------------------------------------

-- One of our buttons shows one of Blizzard's: an action slot like any other,
-- or (Interact, Inspect, Back, Jump, targeting...) the picture Blizzard's
-- button shows, as Blizzard shows it.
local function mirror(b, bb)
  local a = bb and Plain(bb.action)
  if type(a) == "number" and a > 0 then
    -- what the slot holds, not only which slot: a spell bound into the same
    -- slot keeps the number (docs/GAMEPAD_BINDING.md "Bar refresh")
    local tex = C_ActionBar.GetActionTexture(a) or false
    if b.kind ~= "action" or b.action ~= a or b.slotTex ~= tex then
      b.slotTex = tex
      b.kind, b.action = "action", a
      b.icon:SetTexCoord(0, 1, 0, 1)
      ActionButton.Update(b)
      b.bg:Hide() -- a spell icon is opaque: no backing
    end
    setFilled(b, b.hasAction and true or false) -- a slot emptied or filled under us
    return
  end
  if b.kind ~= "mirror" then
    b.kind, b.action, b.hasAction = "mirror", nil, false
    b.mirrorTex, b.mirrorAtlas = false, false -- force the picture below
    b.count:SetText(""); b.macro:SetText(""); b.cdText:SetText(""); b.cdEnd = nil
    b.rangeTint:Hide(); b.rangeLine:Hide()
    if b.cooldown.Clear then b.cooldown:Clear() end
    b.icon:SetDesaturated(false)
    b.icon:SetVertexColor(1, 1, 1)
  end
  local special = bb and bb.SpecialActionIcon
  local src = (special and special:IsShown()) and special or (bb and bb.icon)
  local shown = src and src:IsShown()
  local atlas = shown and src.GetAtlas and src:GetAtlas() or nil
  local tex = shown and not atlas and src:GetTexture() or nil
  if atlas ~= b.mirrorAtlas or tex ~= b.mirrorTex then
    if atlas then
      b.icon:SetAtlas(atlas)
    else
      b.icon:SetTexture(tex)
      b.icon:SetTexCoord(0, 1, 0, 1)
    end
  end
  b.mirrorAtlas, b.mirrorTex = atlas or false, tex
  local has = (atlas or tex) and true or false
  b.mirrorHas = has
  -- Blizzard's own pictures (the spyglass, Jump...) are see-through: a dark backing, like its slots
  local r, g, bl = Theme:Color("void")
  b.bg:SetColorTexture(r * 0.6, g * 0.6, bl * 0.6, 1)
  b.bg:SetAlpha(1)
  b.bg:SetShown(has)
  setFilled(b, has)
  b:SetAlpha(1)
end

M.Look = { padLook = padLook, glyphChip = glyphChip, sizeChip = sizeChip, mirror = mirror, setFilled = setFilled } -- GamepadRings.lua

function M:OnTick(elapsed)
  self.elapsed = (self.elapsed or 0) + elapsed
  if self.elapsed < POLL then return end
  self.elapsed = 0
  local pu = pageUnit()
  local bars = pu and pu.actionBars
  if not bars then return end
  local active = pu.GetActiveBar and pu:GetActiveBar()
  local activeKey = keyOf(bars, active)
  local targeting = TARGETING[activeKey] or false
  -- LB or RB alone: nothing on the bars changes, all of them dim
  local aiming = targeting and activeKey ~= "shortcutsBar" and not self.placing
  for _, slot in ipairs(SLOTS) do
    local ours = self.bars[slot.key]
    -- while the bar editor is open each layer shows the bar it binds to,
    -- resolved as Blizzard does (M:LayerBar: the stance bar on a warrior's RT
    -- layer...), so what was just bound shows at once
    local theirs = self.placing and self:LayerBar(slot.key) or barAt(pu, bars, slot, active)
    local big = theirs ~= nil and theirs == active
    local frozen = false
    if aiming and slot.key == "top" then
      local before = ours.source
      if before and TARGETING[keyOf(bars, before)] then before = nil end
      theirs, big, frozen = before or bars.topBar, true, before ~= nil
    end
    if theirs ~= ours.source or big ~= ours.big or targeting ~= self.targeting or self.dirty then
      ours.source = theirs
      if big ~= ours.big or self.dirty then self:LayoutBar(ours, big) end
      ours.tag:SetText(slot.tag or "")
      ours:SetShown(theirs ~= nil)
      ours:SetAlpha((big and not aiming) and 1 or (targeting and TARGETING_ALPHA or QUIET_ALPHA))
    end
    if theirs and not frozen then
      for i, b in ipairs(ours.buttons) do
        mirror(b, theirs.GetActionButtonByIndex and theirs:GetActionButtonByIndex(i))
      end
    end
  end
  if self.placing then self:PaintPlacing() end -- placing: every set lit, the held one brightest
  self.targeting = targeting
  self:UpdateRings(pu)
  self.dirty, self.relay = self.relay or false, nil
  -- beside the bar above the row: the page, or what LB / RB brought
  local page = pu.GetCurrentPage and Plain(pu:GetCurrentPage())
  local note = OVERRIDE_TAGS[activeKey] or (page and ("Page " .. page)) or ""
  if note ~= self.lastNote then
    self.lastNote = note
    self.note:SetText(note)
  end
end

--------------------------------------------------------------------------
-- Blizzard's gamepad bar: invisible, alive
--------------------------------------------------------------------------

-- Blizzard's mouse-and-keyboard bars and its XP bar: in Gamepad mode the Action Bars module
-- (which hides them on the desktop) isn't loaded, so they go quiet here too.
local MKB_BARS = {
  "MainActionBar", "MultiBarBottomLeft", "MultiBarBottomRight", "MultiBarLeft", "MultiBarRight",
  "MultiBar5", "MultiBar6", "MultiBar7", "StanceBar", "PetActionBar", "PossessActionBar",
  -- the experience / reputation bars along the bottom edge: gone in Gamepad mode
  "StatusTrackingBarManager", "MainStatusTrackingBarContainer", "SecondaryStatusTrackingBarContainer",
  "MainMenuExpBar", "ReputationWatchBar",
}

-- Alpha 0 and the mouse off, never Hide()/SetParent (Edit Mode frames: their
-- hide code would run tainted inside our call, CLAUDE.md "Taint").
function M:QuietBlizzard()
  local f = _G.GamepadMainActionBarFrame
  if not f or self.quiet then return end
  if InCombatLockdown() then
    ns:RunAfterCombat(function() self:QuietBlizzard() end)
    return
  end
  self.quiet = true
  self.quieted = { f }
  -- its wheels (GamepadRings.lua shows what they hold)
  for _, name in ipairs(self.WHEELS) do
    if _G[name] then table.insert(self.quieted, _G[name]) end
  end
  if not ns:IsModuleActive("ActionBars") then
    for _, name in ipairs(MKB_BARS) do
      if _G[name] then table.insert(self.quieted, _G[name]) end
    end
  end
  self.alphaHooked = self.alphaHooked or {}
  self.mouseOff = {}
  local function walk(frame, depth)
    if depth > 6 then return end
    if frame.IsMouseEnabled and frame:IsMouseEnabled() then
      frame:EnableMouse(false)
      table.insert(self.mouseOff, frame)
    end
    for _, child in ipairs({ frame:GetChildren() }) do walk(child, depth + 1) end
  end
  for _, frame in ipairs(self.quieted) do
    frame:SetAlpha(0)
    if not self.alphaHooked[frame] then
      self.alphaHooked[frame] = true
      hooksecurefunc(frame, "SetAlpha", function(fr, a)
        if M.quiet and a ~= 0 then fr:SetAlpha(0) end
      end)
    end
    walk(frame, 0)
  end
end

function M:RestoreBlizzard()
  if not self.quiet then return end
  ns:RunAfterCombat(function()
    self.quiet = false
    for _, frame in ipairs(self.quieted or {}) do frame:SetAlpha(1) end
    for _, frame in ipairs(self.mouseOff or {}) do frame:EnableMouse(true) end
    self.mouseOff, self.quieted = {}, {}
  end)
end

--------------------------------------------------------------------------
-- Lifecycle
--------------------------------------------------------------------------

-- Blizzard turns its gamepad UI on some time after login (at once after a
-- /reload), and the player can switch it in Options: follow it, don't decide once.
function M:Refresh()
  local live = self.enabled and self:IsLive() or false
  if live == self.live then return end
  self.live = live
  if live then
    if not self.root then self:Build() end
    self.root:Show()
    ActionButton:EnableEvents()
    self:QuietBlizzard()
    self.dirty = true
  else
    if self.root then self.root:Hide() end
    self:RestoreBlizzard()
  end
  -- the keyboard bars step aside or come back (ActionBars asks ReplacesDesktopBars)
  local bars = ns:GetModule("ActionBars")
  if bars and bars.enabled and bars.ApplyAll then ns:RunAfterCombat(function() bars:ApplyAll() end) end
end

function M:OnEnable()
  if not self.watch then
    self.watch = CreateFrame("Frame")
    self.watch.elapsed = 0
    self.watch:SetScript("OnUpdate", function(w, elapsed)
      w.elapsed = w.elapsed + elapsed
      if w.elapsed >= 1 then
        w.elapsed = 0
        self:Refresh()
      end
    end)
  end
  self.watch:Show()
  self:Refresh()
end

function M:OnDisable()
  if self.watch then self.watch:Hide() end
  if self.root then self.root:Hide() end
  self:RestoreBlizzard()
  self.live = false
end

-- Used by ActionBars: with these bars up, its keyboard bars (Action Bar 1-8)
-- hide; the class and pet bars stay.
function M:ReplacesDesktopBars()
  return self.live and true or false
end

function M:OnSettingChanged()
  self:Layout()
end

--------------------------------------------------------------------------
-- The bar editor (docs/GAMEPAD_BINDING.md): Blizzard's own flow, built from
-- the calls an addon may make. Its edit frame (GamepadActionBarEditFrame)
-- can't be driven from our code (ShowUIPanel, binding groups: taint), so:
--   layers   read like Blizzard's PageUnit: the keys bound to GAMEPADLEFTMOD
--            / GAMEPADRIGHTMOD held (IsKeyDown); LT left, RT right, both
--            bottom, none top. While a window is open Blizzard reads the
--            triggers as Previous / Next Frame, so every press is ours here.
--   slot     that layer's standard bar on the current page, button 1-8
--            (D-pad left up right down, X Y B A): its storage slot, GetID()
--   write    the game's cursor calls only, out of combat: PlaceAction /
--            PickupAction / ClearCursor; the outcome read from the cursor,
--            as Blizzard does (unchanged: refused; empty: placed; else the
--            slot's old action came off and is in hand)
-- Every face button and D-pad direction is a slot on every layer, so the
-- editor's own controls sit on the pad's other buttons:
--   Menu (Start)  done: what's in hand goes back where it came from
--   View (Back)   clear: what's in hand comes off the bar
-- M:StartBinding(pickup, name)  put this on the bar (spellbook X, bags)
-- M:StartEditing()              move / swap / clear what's on the bar
--------------------------------------------------------------------------

local LAYER = { [""] = "top", LT = "left", RT = "right", LTRT = "bottom" }
local DONE_KEYS = { PADFORWARD = true }   -- Menu (GAMEPAD_MENU_RIGHT)
local CLEAR_KEYS = { PADBACK = true }     -- View (GAMEPAD_MENU_LEFT)

-- what the cursor holds, as one string (to see whether a press took)
local function cursorSig()
  local n = select("#", GetCursorInfo())
  local parts = { GetCursorInfo() }
  for i = 1, n do parts[i] = tostring(parts[i]) end
  return table.concat(parts, ",")
end

-- the name of what the cursor holds
local function cursorName()
  local kind, id, _, spellID = GetCursorInfo()
  if kind == "spell" then
    local sid = spellID or id
    return C_Spell and C_Spell.GetSpellName and sid and C_Spell.GetSpellName(sid) or nil
  elseif kind == "item" and id then
    return C_Item and C_Item.GetItemNameByID and C_Item.GetItemNameByID(id) or nil
  elseif kind == "macro" and id and GetMacroInfo then
    return (GetMacroInfo(id))
  end
end


local function gold(s) return "|cffe6b84a" .. s .. "|r" end

-- a binding held right now: any of its keys down (GamepadMode.IsBindingDown,
-- read only). Fallback: the trigger keys themselves.
local function bindingDown(binding, fallback)
  local keys = { GetBindingKey and GetBindingKey(binding, 1) }
  if #keys == 0 then keys = { fallback } end
  for _, key in ipairs(keys) do
    local ok, down = pcall(IsKeyDown, key)
    if ok and down then return true end
  end
  return false
end

-- the layer the held triggers pick (Blizzard's ActionBarModKeyDownStateCheck)
function M:HeldLayer()
  local lt = bindingDown("GAMEPADLEFTMOD", "PADLTRIGGER")
  local rt = bindingDown("GAMEPADRIGHTMOD", "PADRTRIGGER")
  return LAYER[(lt and "LT" or "") .. (rt and "RT" or "")]
end
M.PlacingSet = function(self) return self.placing and self:HeldLayer() or nil end

-- the storage slot of button `index` on `layer` (current page); nil + why
-- The bar a layer really is, as Blizzard decides it
-- (PageUnit:ActionBarModKeyDownStateCheck → AttemptSetActionBarToActivate):
-- an override bar actively overriding that layer's standard bar (the stance
-- bar on a warrior's RT layer, the possess bar...), else the standard bar.
-- Read only (IsBarActivelyOverridingActionBar reads its own state).
function M:LayerBar(layer)
  local pu = pageUnit()
  local bars = pu and pu.actionBars
  local std
  for _, s in ipairs(SLOTS) do if s.key == layer then std = s.std end end
  local bar = bars and std and bars[std]
  if not bar then return nil end
  for _, ob in ipairs(pu.overrideBars or {}) do
    if ob ~= bar and ob.IsBarActivelyOverridingActionBar then
      local ok, on = pcall(ob.IsBarActivelyOverridingActionBar, ob, bar)
      if ok and on then return ob, bars end
    end
  end
  return bar, bars
end

-- the storage slot of button `index` on `layer` (current page, overrides as
-- Blizzard has them); nil + why
function M:SlotFor(layer, index)
  local bar, bars = self:LayerBar(layer)
  local bb = bar and bar.GetActionButtonByIndex and bar:GetActionButtonByIndex(index)
  if not bb then return nil, "No bar there" end
  if bars and bar == bars.possessBar then return nil, "The pet bar can't be edited here yet" end
  local id = Plain(bb:GetID())
  if not id or id == 0 then return nil, "That button can't hold an action" end
  local valid = C_GamepadUI and C_GamepadUI.IsValidGamepadActionStorageSlotIndex
  if valid and not valid(id) then return nil, "That button can't hold an action" end
  return id, bb
end

local PRESS_INDEX = {}
for i, key in ipairs(PAD_KEYS) do PRESS_INDEX[key] = i end

-- The base layer's face buttons that hold no action on this bar (Blizzard
-- keeps some for itself: GetID 0) are the editor's own controls: B done /
-- put back, Y clear from the bar; A and X do nothing. Asked per button, so
-- one that is a slot on this bar stays a slot.
local FACE_CONTROL = { PAD2 = "done", PAD4 = "clear", PAD1 = "none", PAD3 = "none" }
function M:FreeFace(key)
  local role = FACE_CONTROL[key]
  if not role then return nil end
  if self:SlotFor("top", PRESS_INDEX[key]) then return nil end
  return role
end

-- the glyph that does `role` ("done" / "clear") right now
function M:ControlKey(role)
  local face = role == "done" and "PAD2" or "PAD4"
  if self:FreeFace(face) == role then return face end
  return role == "done" and "PADFORWARD" or "PADBACK"
end
local LABEL = { top = "", left = "LT + ", right = "RT + ", bottom = "LT + RT + " }
local BUTTON = { "Left", "Up", "Right", "Down", "X", "Y", "B", "A" }

-- What the gamepad bar can cast right now: every storage slot on the current
-- page, each layer as Blizzard resolves it (M:LayerBar: the stance bar on a
-- warrior's RT...), slot → "RT + Up". For the spellbook's "on your bars"
-- (a slot hidden behind an override isn't on the bar).
function M:BarSlots()
  local out = {}
  for _, s in ipairs(SLOTS) do
    local bar = self:LayerBar(s.key)
    for i = 1, 8 do
      local bb = bar and bar.GetActionButtonByIndex and bar:GetActionButtonByIndex(i)
      local id = bb and Plain(bb:GetID())
      if id and id > 0 then out[id] = LABEL[s.key] .. BUTTON[i] end
    end
  end
  return out
end

-- the panel's words (what to do, and the last press's result)
function M:EditorText()
  local p = self.placing
  local first
  if p.holding then
    first = (p.mode == "bind" and "Put " or "Moving ") .. gold(p.holding)
      .. ": hold the triggers for a layer, press the button for it."
  else
    first = "Edit the bar: hold the triggers for a layer, press a button to pick up what it casts."
  end
  return first .. (p.result and ("\n" .. p.result) or "")
end

-- the panel's controls: a legend row (ns.Pad:Legend lines glyphs and words up)
function M:EditorKeys()
  local p = self.placing
  local list = { { self:ControlKey("done"), p.holding and (p.from and "Put back" or "Cancel") or "Done" } }
  if p.holding then list[2] = { self:ControlKey("clear"), "Clear from bar" } end
  return list
end

function M:ShowEditorText()
  local hint = self.placeHint
  hint.text:SetText(self:EditorText())
  local keysW = hint.legend:Set(self:EditorKeys())
  local textW = Plain(hint.text:GetStringWidth()) or 440
  local textH = Plain(hint.text:GetStringHeight()) or 20
  hint.legend:ClearAllPoints()
  hint.legend:SetPoint("TOP", hint.text, "BOTTOM", 0, -12)
  hint:SetSize(math.max(480, textW + 48, keysW + 48), 16 + textH + 12 + 26 + 16)
end

function M:BuildPlacing()
  if self.catcher then return end
  -- every pad press while editing is ours (none go on: an X must not also
  -- cast, a trigger must not switch windows); an error ends the editor
  local c = CreateFrame("Frame", nil, UIParent)
  c:SetAllPoints(UIParent)
  c:SetFrameStrata("FULLSCREEN")
  c:EnableMouse(false)
  c:Hide()
  c:SetScript("OnGamePadButtonDown", function(_, key)
    local ok, err = pcall(self.EditorPress, self, key)
    if not ok then
      self:StopPlacing(true)
      ns:SafeCall("GamepadBars:editor", error, err, 0) -- logged (/shards errors)
    end
  end)
  c:RegisterEvent("PLAYER_REGEN_DISABLED")
  c:SetScript("OnEvent", function() self:StopPlacing(true) end)
  self.catcher = c

  local hint = CreateFrame("Frame", nil, UIParent)
  -- above tooltips: the spellbook's skill tooltip must not cover it
  hint:SetFrameStrata("TOOLTIP")
  hint:SetFrameLevel(100)
  ns.Kit:Panel(hint)
  hint.text = Theme:CreateFontString(hint, 15, "OVERLAY", nil, "medium")
  hint.text:SetPoint("TOP", 0, -16)
  hint.text:SetJustifyH("CENTER")
  hint.text:SetSpacing(6)
  hint.legend = ns.Pad:Legend(hint, 26, 15) -- the controls, glyph and words lined up
  hint:Hide()
  self.placeHint = hint
end

-- mode "bind": pickup() puts `name` on the cursor; "edit": empty hands
function M:OpenEditor(mode, pickup, name)
  local function why(text)
    UIErrorsFrame:AddMessage(text, 1, 0.3, 0.3)
    return false
  end
  if InCombatLockdown() then return why("Not in combat") end
  if not (self.live and self.root and self.root:IsShown()) then
    return why("The gamepad bar isn't on screen (Blizzard's Gamepad UI and Gamepad Bars)")
  end
  if self.placing then self:StopPlacing(true) end
  self:BuildPlacing()
  ClearCursor()
  if mode == "bind" then
    pickup()
    if not GetCursorInfo() then return why("Couldn't pick up " .. (name or "it")) end
  end
  local p = { mode = mode, holding = mode == "bind" and (name or cursorName() or "it") or nil, last = GetTime(), pickup = pickup }
  self.placing = p
  ns.Pad:Aside(true) -- the window it was asked from goes faint: only the bar counts now
  self.dirty = true -- each layer on the bar it binds to (OnTick)
  -- never left hanging: half a minute without a press closes it
  local function check()
    if self.placing ~= p then return end
    if GetTime() - p.last < 30 then return C_Timer.After(5, check) end
    UIErrorsFrame:AddMessage("Bar editor closed", 1, 0.82, 0.3)
    self:StopPlacing(true)
  end
  C_Timer.After(5, check)
  self.catcher:EnableGamePadButton(true)
  self.catcher:SetPropagateKeyboardInput(false)
  self.catcher:Show()
  self:ShowEditorText()
  self.placeHint:ClearAllPoints()
  self.placeHint:SetPoint("BOTTOM", self.root, "TOP", 0, 18)
  self.placeHint:Show()
  PlaySound(SOUNDKIT and SOUNDKIT.IG_ABILITY_ICON_DROP or 838)
  self:PaintPlacing()
  self:Trace("open", mode, tostring(p.holding), "LEFTMOD", tostring(GetBindingKey and GetBindingKey("GAMEPADLEFTMOD", 1)),
    "RIGHTMOD", tostring(GetBindingKey and GetBindingKey("GAMEPADRIGHTMOD", 1)))
  return true
end

function M:StartBinding(pickup, name) return self:OpenEditor("bind", pickup, name) end
function M:StartEditing() return self:OpenEditor("edit") end
-- close: what's in hand goes back where it came from (or, for a thing
-- being bound, simply off the cursor)
function M:StopPlacing(putBack)
  local p = self.placing
  if not p then return end
  self.placing = nil
  ns.Pad:Aside(false)
  if GetCursorInfo() then
    if putBack and p.from and not InCombatLockdown() then PlaceAction(p.from) end
    if GetCursorInfo() then ClearCursor() end
  end
  if self.catcher then
    self.catcher:Hide()
    if not InCombatLockdown() then self.catcher:EnableGamePadButton(false) end
  end
  if self.placeHint then self.placeHint:Hide() end
  self.dirty = true -- the bars back to their own look
  self:PaintPlacing()
end

function M:Trace(...)
  if ns.Gamepad and ns.Gamepad.Trace then ns.Gamepad:Trace("editor", ...) end
end

local function sound(ok)
  local kit = SOUNDKIT or {}
  local id = ok and (kit.IG_ABILITY_ICON_DROP or 838) or (kit.IG_PLAYER_INVITE_DECLINE or 882)
  pcall(PlaySound, id)
end

function M:Result(text, ok)
  local p = self.placing
  if not p then return end
  p.result = ok and text or ("|cffff6060" .. text .. "|r")
  sound(ok)
  self:ShowEditorText()
end

function M:EditorPress(key)
  local p = self.placing
  if not p then return end
  p.last = GetTime()
  local layer = self:HeldLayer()
  self:Trace("press", key, "layer", layer, "hand", cursorSig())
  -- a base-layer face button that holds no action (GetID 0, like X on
  -- Blizzard's bar) is free: B done / put back, Y clear (M:FreeFace)
  local free = layer == "top" and self:FreeFace(key)
  if DONE_KEYS[key] or free == "done" then
    -- done: in hand goes back (edit) or off the cursor (bind)
    return self:StopPlacing(true)
  end
  if p.mode == "bind" and not GetCursorInfo() then
    -- a window that closed meanwhile (walked away from a vendor) emptied the cursor: once more
    if not InCombatLockdown() then p.pickup() end
    if not GetCursorInfo() then
      UIErrorsFrame:AddMessage("Couldn't pick up " .. (p.holding or "it"), 1, 0.3, 0.3)
      return self:StopPlacing(false)
    end
  end
  if free == "clear" then key = "PADBACK" end
  if free == "none" then return end
  if CLEAR_KEYS[key] then
    if GetCursorInfo() then
      local what = p.holding or cursorName() or "it"
      ClearCursor()
      p.holding, p.from = nil, nil
      if p.mode == "bind" then return self:StopPlacing(false) end
      return self:Result(gold(what) .. " cleared from the bar", true)
    end
    return
  end
  local index = PRESS_INDEX[key]
  if not index then return end -- triggers, shoulders, sticks: nothing (they only pick the layer)
  if InCombatLockdown() then return self:StopPlacing(true) end
  local slot, whyNot = self:SlotFor(layer, index)
  local where = LABEL[layer] .. BUTTON[index]
  self:Trace("slot", where, tostring(slot), whyNot or "")
  if not slot then return self:Result(whyNot, false) end

  if not GetCursorInfo() then
    -- empty hands (edit): pick up what that button casts
    if not GetActionInfo(slot) then return self:Result("Nothing on " .. where .. " to move", false) end
    PickupAction(slot)
    if not GetCursorInfo() then return self:Result("Couldn't pick up " .. where, false) end
    p.holding, p.from = cursorName() or "an action", slot
    self:Flash(layer, index)
    return self:Result("Picked up from " .. where, true)
  end

  -- something in hand: put it on that button (Blizzard's three outcomes)
  local what = p.holding or cursorName() or "it"
  local before = cursorSig()
  PlaceAction(slot)
  local after = cursorSig()
  do
    -- what the game says the slot holds now, and what our bar shows on that button
    local kind, id = GetActionInfo(slot)
    local pu = pageUnit()
    local blizz = self:LayerBar(layer)
    local bb = blizz and blizz:GetActionButtonByIndex(index)
    local ours = self.bars and self.bars[layer] and self.bars[layer].buttons[index]
    self:Trace("placed", where, "slot", tostring(slot), before, "->", after,
      "/ game:", tostring(kind), tostring(id), tostring(C_ActionBar.GetActionTexture(slot)),
      "/ blizz .action", tostring(bb and bb.action), "id", tostring(bb and bb:GetID()),
      "page", tostring(pu and pu.GetCurrentPage and pu:GetCurrentPage()),
      "/ ours .action", tostring(ours and ours.action), "shown", tostring(ours and ours:IsShown()),
      "bar shown", tostring(self.bars and self.bars[layer] and self.bars[layer]:IsShown()))
  end
  if after == before then return self:Result(where .. " won't take " .. gold(what), false) end
  self:Flash(layer, index)
  if GetCursorInfo() and p.mode == "bind" then
    -- binding replaces what was there, as Blizzard's BIND_ACTION mode does
    -- (only editing moves the old one into hand): no swapping back and forth
    local old = cursorName() or "the old action"
    ClearCursor()
    p.holding, p.from = nil, nil
    UIErrorsFrame:AddMessage(what .. " → " .. where .. " (replaced " .. old .. ")", 0.4, 1, 0.4)
    sound(true)
    return self:StopPlacing(false)
  end
  if GetCursorInfo() then
    -- the button held something: now in hand, one more press for it
    local old = cursorName() or "the old action"
    p.holding, p.from = old, nil
    return self:Result(gold(what) .. " → " .. where .. ". " .. gold(old) .. " is in hand now", true)
  end
  p.holding, p.from = nil, nil
  if p.mode == "bind" then
    UIErrorsFrame:AddMessage(what .. " → " .. where, 0.4, 1, 0.4)
    sound(true)
    return self:StopPlacing(false)
  end
  return self:Result(gold(what) .. " → " .. where, true)
end

-- while placing: every bar at full strength with its glyphs, a gold edge
-- round each button, the set the held triggers pick brightest
function M:PaintPlacing()
  if not self.bars then return end
  local set = self:PlacingSet()
  for key, bar in pairs(self.bars) do
    for i, b in ipairs(bar.buttons) do
      if set and not b.placeRing then
        b.placeRing = Theme:CreateRing(b)
        b.placeRing:SetColor("windowFocus", 0.8)
      end
      -- only the buttons that can take an action (Blizzard keeps some base-layer
      -- face buttons for itself: no edge, no glyph there)
      local bindable = set == key and self:SlotFor(key, i) ~= nil
      if b.placeRing then b.placeRing:SetShown(bindable) end
      if set then b.glyph:SetShown(bindable and self.db.glyphs) end
    end
    if set then bar:SetAlpha(set == key and 1 or 0.45) end
  end
end

-- the button that just took it: a short gold flash
function M:Flash(set, index)
  local bar = self.bars and self.bars[set]
  local b = bar and bar.buttons[index]
  if not b then return end
  if not b.flash then
    b.flash = b.over:CreateTexture(nil, "OVERLAY", nil, 7)
    b.flash:SetAllPoints(b)
    b.flash:SetColorTexture(Theme:Color("windowFocus"))
    local ag = b.flash:CreateAnimationGroup()
    local a = ag:CreateAnimation("Alpha")
    a:SetFromAlpha(0.6)
    a:SetToAlpha(0)
    a:SetDuration(0.5)
    ag:SetScript("OnFinished", function() b.flash:Hide() end)
    b.flashAnim = ag
  end
  b.flash:Show()
  b.flashAnim:Stop()
  b.flashAnim:Play()
end
