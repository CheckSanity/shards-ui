local ns = Shards -- the core's namespace (this file is part of a load-on-demand pack)
if not ns.Input:IsPad() or not ns:GetModule("Inspect") then return end

-- The inspect window with a gamepad (the base: Inspect.lua), on the character window's keys:
-- D-pad over the slots, the side pane and the talents; A on a slot: their item against yours;
-- X opens the side pane on a handheld; LB / RB the window's tabs; B a step back, then the
-- window closes.

local V = ns:GetModule("Inspect").View
local Theme = ns.Theme
local besideSlot = ns.CharacterUI.util.besideSlot

--------------------------------------------------------------------------
-- On a handheld the side pane opens when asked for, as in the character window
--------------------------------------------------------------------------

local COMPACT = ns.Input:Layout() == "handheld"

function V:PadPaneOpen() return not COMPACT or self.padPane or self.selected ~= nil end

local fullWidth = V.WindowWidth
function V:WindowWidth()
  if self.mode ~= "char" or self:PadPaneOpen() then return fullWidth(self) end
  local size = ns.CharacterUI.C
  return size.RAIL_W + size.DOLL_W
end

function V:PadPane(open)
  self.padPane = open or nil
  self:FitWidth()
  if open then self:FillPane() end
end

--------------------------------------------------------------------------
-- The window's keys
--------------------------------------------------------------------------

local function paneItems()
  local pane, out = V.ui.pane, {}
  if not pane:IsShown() then return out end
  for _, key in ipairs({ "attrs", "rows", "cards" }) do
    for _, w in ipairs(pane.P[key]) do if w:IsShown() then out[#out + 1] = w end end
  end
  return out
end

local function slotOf(id)
  for _, b in ipairs(V.ui.slots) do if b.slot.id == id then return b end end
end

local function inPane() return V.walk.at ~= nil and V.walk.at.padHome == "pane" end

-- the talents that show; taken: only the ones they took
local function talents(taken)
  local out = {}
  for _, col in ipairs(V.ui.bodies.talents.cols) do
    for _, b in ipairs(col.buttons) do
      if b:IsVisible() and (b.talent.rank > 0 or not taken) then out[#out + 1] = b end
    end
  end
  return out
end

function V:PadItems()
  if self.mode == "talents" then return talents() end
  if self.mode ~= "char" then return {} end
  local out = paneItems()
  for _, b in ipairs(self.ui.slots) do out[#out + 1] = b end
  return out
end

function V:PadFirst()
  if self.mode == "talents" then return talents(true)[1] or talents()[1] end
  if self.mode ~= "char" then return nil end
  return self.selected and slotOf(self.selected) or self.ui.slots[1]
end

function V:PadCompare(id)
  self:Select(id)
  self.walk:Focus(paneItems()[1])
end

function V:PadActions()
  if self.mode ~= "char" or self:PadPaneOpen() then return {} end
  return { PAD3 = { self.ui.pane.tabs[1].text:GetText(), function() self:PadPane(true) end } }
end

function V:PadBack()
  if self.mode ~= "char" then return nil end
  if self.selected then
    return function()
      local b = slotOf(self.selected)
      self:Select(nil)
      self.walk:Focus(b)
    end, "Back"
  end
  if COMPACT and self.padPane then
    return function()
      local was = inPane()
      self:PadPane(false)
      if was then self.walk:Focus(self.walk.home.doll or self.ui.slots[1]) end
    end, "Back"
  end
end

-- the rail's tabs that show, and the one a step away
function V:PadRailStep(step)
  local shown, at = {}, nil
  for _, b in ipairs(self.ui.rail.buttons) do
    if b:IsShown() then
      shown[#shown + 1] = b
      if b.mode == self.mode then at = #shown end
    end
  end
  return at and shown[at + step] or nil
end

local build = V.Build
function V:Build(frame)
  build(self, frame)
  for _, b in ipairs(self.ui.slots) do
    b.padActions = function(slot) return { PAD1 = { "Compare", function() self:PadCompare(slot.slot.id) end } } end
  end
  self.walk = ns.Pad:Attach(frame, {
    drive = "ours",
    ui = self.ui,
    items = function() return self:PadItems() end,
    first = function() return self:PadFirst() end,
    actions = function() return self:PadActions() end,
    back = function() return self:PadBack() end,
    tabs = function(step)
      local b = self:PadRailStep(step)
      if b then self:SetMode(b.mode) end
    end,
    covers = function() return self:CoverTargets() end,
    closeButton = function() return frame.CloseButton end,
  })
  -- LB over the rail's tabs, RB under them (LayoutRail)
  local rail = self.ui.rail
  rail.lb, rail.rb = ns.Pad:Glyph(rail, "PADLSHOULDER"), ns.Pad:Glyph(rail, "PADRSHOULDER")
  rail.lb:SetPoint("CENTER", rail, "TOP", 0, -24)
end

-- B presses Blizzard's close button through a secure one, which can't be made in a fight:
-- a window first opened in one is Blizzard's own until it ends
local start = V.Start
function V:Start() ns:RunAfterCombat(function() start(self) end) end

local layout = V.LayoutRail
function V:LayoutRail(unit)
  local y = layout(self, unit)
  local rb = self.ui.rail.rb
  rb:ClearAllPoints()
  rb:SetPoint("CENTER", self.ui.rail, "TOP", 0, y - 8)
  return y
end

local setMode = V.SetMode
function V:SetMode(mode)
  local was = self.mode
  setMode(self, mode)
  if mode ~= was then self.walk:Reset() end
end

local shown = V.Shown
function V:Shown()
  self.padPane = nil -- closed again the next time
  shown(self)
  self.walk:Reset()
end

--------------------------------------------------------------------------
-- Tooltips
--------------------------------------------------------------------------

-- the window got wider or narrower: the slot's tooltip goes to its new place
local fitWidth = V.FitWidth
function V:FitWidth()
  local was = self.width
  fitWidth(self)
  if self.width == was or not GameTooltip:IsShown() then return end
  local owner = GameTooltip:GetOwner()
  for _, b in ipairs(self.ui.slots) do
    if b == owner then return self:SlotTooltip(b) end
  end
end

local tipOwner = V.TipOwner
function V:TipOwner(b)
  if COMPACT and ns.Pad:Live() and besideSlot(b, _G.InspectFrame, self.ui.pane) then return end
  if not ns.Pad:AnchorTooltip(GameTooltip, b) then tipOwner(self, b) end
end

function V:TipHint(b)
  local prompt = ns.Pad:PromptFor(b)
  if prompt then GameTooltip:AddLine(prompt, Theme:Color("text")) end
end
