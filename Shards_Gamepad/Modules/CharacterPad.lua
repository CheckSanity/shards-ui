local ns = Shards -- the core's namespace (this file is part of a load-on-demand pack)
if not ns.Input:IsPad() or not ns:GetModule("Character") then return end

-- The character window with a gamepad (the base: Character.lua, CharacterTabs.lua).
-- Shards moves the focus itself (ns.Pad:Attach, docs/PAD_FLOW.md 2a): D-pad over the
-- slots and the side pane, or the list and the details of another tab; LB / RB the
-- window's tabs; X the side pane's own tabs, Y the next upgrade (elsewhere the next
-- chip); B a step back, then the window closes.

local M = ns:GetModule("Character").View
local D = ns.CharacterData
local Theme = ns.Theme

-- what A does is in the prompt line and the hint bar: the mouse's words go
local words = M.words
words.upgrade = "A better one is in your bags"
words.model, words.petModel = "", "D-pad: turn and zoom"
words.stats = "Move to a stat"
words.setHint = nil
words.sets = "Sets switch only out of combat."
words.coins = ""

--------------------------------------------------------------------------
-- On a handheld the Character tab is only the slots and the model. The side pane opens
-- beside them when asked for: X (stats, sets, titles), or a slot chosen with A. The other
-- tabs need the whole width.
--------------------------------------------------------------------------

local COMPACT = ns.Input:Layout() == "handheld"

function M:PadPaneOpen()
  return not COMPACT or self.padPane or self.selected ~= nil
end

local fullWidth = M.WindowWidth
function M:WindowWidth()
  if self.mode ~= "char" or self:PadPaneOpen() then return fullWidth(self) end
  return M.C.RAIL_W + M.C.DOLL_W
end

function M:PadPane(open)
  self.padPane = open or nil
  if open and self.pane ~= "stats" then
    self.ui.pane.tabs[1]:Click()
  end
  self:FitWidth()
  if open then self:FillPane() end
end

local deactivate = M.Deactivate
function M:Deactivate()
  self.padPane = nil -- closed again the next time
  deactivate(self)
end

--------------------------------------------------------------------------
-- The window's keys
--------------------------------------------------------------------------

local function shownOf(out, list)
  for _, w in ipairs(list) do if w:IsShown() then out[#out + 1] = w end end
end

local function paneItems()
  local pane = M.ui.pane
  local P, out = pane.P, {}
  if not pane:IsShown() then return out end
  if pane.roleBtn and pane.roleBtn:IsShown() then out[1] = pane.roleBtn end
  for _, key in ipairs({ "attrs", "rows", "chips", "cards", "checks" }) do shownOf(out, P[key]) end
  if not M.selected then shownOf(out, P.buttons) end -- comparing, the only one is Back: B
  return out
end

function M:PadItems()
  if self.mode ~= "char" then
    local tab = self.tabs[self.mode]
    return tab and tab.PadItems and tab.PadItems(self) or {}
  end
  local out = paneItems()
  for _, b in ipairs(self.ui.slots) do out[#out + 1] = b end
  return out
end

local function slotOf(id)
  for _, b in ipairs(M.ui.slots) do if b.slot.id == id then return b end end
end

-- where the pad starts: what a targeting cursor fits, the slot being
-- compared, the first slot; the selected row on the other tabs
function M:PadFirst()
  if self.mode ~= "char" then
    local tab = self.tabs[self.mode]
    return tab and tab.PadFirst and tab.PadFirst(self) or nil
  end
  for _, b in ipairs(self.ui.slots) do if self.fits and self.fits[b.slot.id] then return b end end
  return self.selected and slotOf(self.selected) or self.ui.slots[1]
end

-- A on a slot: what fits it, on the first one that can be worn
function M:PadChoose(id)
  self:Select(id)
  local list = paneItems()
  for _, w in ipairs(list) do if w.btn and w.btn:IsShown() then return self.walk:Focus(w) end end
  if list[1] then self.walk:Focus(list[1]) end
end

function M:PadActions(cur)
  local tab = self.tabs[self.mode]
  if self.mode ~= "char" then return tab and tab.PadActions and tab.PadActions(self, cur) or {} end
  local a = {}
  if not self:PadPaneOpen() then
    a.PAD3 = { self.ui.pane.tabs[1].text:GetText(), function() self:PadPane(true) end }
  elseif not self.selected then
    local tabs = self.ui.pane.tabs
    local at = 1
    for i, c in ipairs(tabs) do if c.key == self.pane then at = i end end
    local to = tabs[at % #tabs + 1]
    a.PAD3 = { to.text:GetText(), function()
      local inPane = self.walk.at and self.walk.at.padHome == "pane"
      to:Click()
      if inPane then self.walk:Focus(paneItems()[1] or slotOf(self.selected) or self.ui.slots[1]) end
    end }
  end
  if D:UpgradeCount() > 0 then
    a.PAD4 = { "Next upgrade", function() self:NextUpgrade(); if self.selected then self:PadChoose(self.selected) end end }
  end
  return a
end

function M:PadBack()
  if self.mode == "char" then
    if self.selected then
      return function()
        local b = slotOf(self.selected)
        self:Select(nil)
        self.walk:Focus(b)
      end, "Back"
    end
    if not (COMPACT and self.padPane) then return nil end
    return function()
      local inPane = self.walk.at and self.walk.at.padHome == "pane"
      self:PadPane(false)
      if inPane then self.walk:Focus(self.walk.home.doll or self.ui.slots[1]) end
    end, "Back"
  end
  -- from a row's details back to the list
  local at, list = self.walk.at, self.walk.home.list
  if at and at.padHome == "detail" and at:IsVisible() and list and list:IsVisible() then
    return function() self.walk:Focus(list) end, "Back"
  end
end

-- the rail's next tab that shows
function M:PadRailStep(step)
  local shown, at = {}, nil
  for _, b in ipairs(self.ui.rail.buttons) do
    if not b.visible or b.visible() then
      shown[#shown + 1] = b
      if b.mode == self.mode then at = #shown end
    end
  end
  return at and shown[at + step] or nil
end

-- LB / RB. Switching Blizzard's page from our code is tainted, and with the
-- Gamepad UI its navigation refuses it with a "blocked" message. A tab we draw
-- needs no page of Blizzard's under it: only ours changes (M:SetMode). One we
-- don't draw (M:Supports) does: there the key presses Blizzard's own tab
-- indicator (a secure binding, Pad:Dress secure).
local function indicatorFor(step)
  if InCombatLockdown() or not M.ui then return nil end
  local to = M:PadRailStep(step)
  if not to or M:Supports(to.mode) then return nil end
  local ind = _G.CharacterFrame.TabIndicators
  if not (ind and ind.visibleTabs and ind.currentIndex) or ind.isLocked then return nil end
  local tab = ind.visibleTabs[ind.currentIndex + step]
  if not (tab and tab.frameName == to.frameName) then return nil end
  local b = step > 0 and ind.RightTabButton or ind.LeftTabButton
  return b and b:GetName() and b or nil
end

function M:PadSetup(cf)
  local function tabKey(step)
    return { label = "Tabs", always = true, match = function() return indicatorFor(step) ~= nil end,
      target = function() return indicatorFor(step) end }
  end
  local function lentSlot(cur) return cur and cur.slot and _G["Character" .. cur.slot.name] or nil end
  self.walk = ns.Pad:Attach(cf, {
    drive = "ours",
    ui = self.ui,
    items = function() return self:PadItems() end,
    first = function() return self:PadFirst() end,
    actions = function(cur) return self:PadActions(cur) end,
    back = function() return self:PadBack() end,
    tabs = function(step)
      local b = self:PadRailStep(step)
      if not b then return end
      if self:Supports(b.mode) then self:SetMode(b.mode) else b:Click() end
    end,
    empty = function(dx, dy)
      local pet = self.mode == "pet" and self.ui.bodies.pet
      if pet then self:NudgeModel(pet.left.model, dx, dy) end
    end,
    covers = function() return self:CoverTargets() end,
    closeButton = function() return cf.CloseButton or _G.CharacterFrameCloseButton end,
    secure = {
      PADLSHOULDER = tabKey(-1), PADRSHOULDER = tabKey(1),
      -- a poison, oil or armor kit on the cursor: Blizzard's own slot applies it
      PAD1 = { label = "Apply", match = function(cur) return M:Targeting() and lentSlot(cur) ~= nil end, target = lentSlot },
    },
  })
  -- LB over the rail's tabs, RB under them (LayoutRail below)
  local rail = self.ui.rail
  rail.lb, rail.rb = ns.Pad:Glyph(rail, "PADLSHOULDER"), ns.Pad:Glyph(rail, "PADRSHOULDER")
  self:LayoutRail()
end

local build = M.Build
function M:Build(cf)
  build(self, cf)
  self:PadSetup(cf)
end

local layout = M.LayoutRail
function M:LayoutRail()
  local y = layout(self)
  local rail = self.ui.rail
  if not rail.lb then return y end
  rail.lb:ClearAllPoints(); rail.lb:SetPoint("CENTER", rail, "TOP", 0, -24)
  rail.rb:ClearAllPoints(); rail.rb:SetPoint("CENTER", rail, "TOP", 0, y - 8)
  return y
end

local setMode = M.SetMode
function M:SetMode(mode)
  local was = self.mode
  setMode(self, mode)
  local cf = _G.CharacterFrame
  if self.walk and mode ~= was and cf and cf:IsShown() and self:Supports(mode) then self.walk:Reset() end
end

local cover = M.Cover
function M:Cover()
  if self.covered then return end
  cover(self)
  if self.walk then self.walk:Recover() end
end

--------------------------------------------------------------------------
-- The Character tab
--------------------------------------------------------------------------

-- With the side pane open there may be no room left beside the window: over the model then,
-- next to the slot, never on the pane.
local TIP_ROOM = 320

-- (the inspect window's too: cf and pane are the window and its side pane)
local function besideSlot(b, cf, pane)
  local right = cf:GetRight()
  if not right or not pane:IsShown() then return false end
  local scale = cf:GetEffectiveScale() / UIParent:GetEffectiveScale()
  if right * scale + TIP_ROOM <= UIParent:GetRight() then return false end
  GameTooltip:SetOwner(b, "ANCHOR_NONE")
  GameTooltip:ClearAllPoints()
  if b.side == "r" then GameTooltip:SetPoint("TOPRIGHT", b, "TOPLEFT", -10, 0)
  else GameTooltip:SetPoint("TOPLEFT", b, "TOPRIGHT", 10, 0) end
  return true
end
M.util.besideSlot = besideSlot

-- the window got wider or narrower: the slot's tooltip goes to its new place
local fitWidth = M.FitWidth
function M:FitWidth()
  local was = self.width
  fitWidth(self)
  if self.width == was or not GameTooltip:IsShown() then return end
  local owner = GameTooltip:GetOwner()
  for _, b in ipairs(self.ui.slots) do
    if b == owner then return self:SlotTooltip(b) end
  end
end

local tipOwner = M.TipOwner
function M:TipOwner(b)
  if COMPACT and ns.Pad:Live() and besideSlot(b, _G.CharacterFrame, self.ui.pane) then return end
  if not ns.Pad:AnchorTooltip(GameTooltip, b) then tipOwner(self, b) end
end

function M:TipHint(b)
  local prompt = ns.Pad:PromptFor(b)
  if prompt then GameTooltip:AddLine(prompt, Theme:Color("text")) end
end

-- something to put on: the focus goes to the first slot it fits
local openForTarget = M.OpenForTarget
function M:OpenForTarget()
  if self.walk and self.mode == "char" then self.walk:Focus(self:PadFirst()) end
  openForTarget(self)
end

-- A poison, oil, armor kit or enchant is being put on: the cast starts, and the bags and
-- this window close, so its bar and the character are seen (Professions stays, for the
-- next one). Not for just any cast: only while the cursor waits for an item, right after,
-- or after "replace the enchant?" was answered.
local AFTER = 1.5 -- seconds from the choice to the cast's start
local aimUntil

local targetingChanged = M.TargetingChanged
function M:TargetingChanged()
  targetingChanged(self)
  if self.targetOn then
    aimUntil = SpellCanTargetItem() and math.huge or nil
  elseif aimUntil == math.huge then
    aimUntil = GetTime() + AFTER
  end
end

hooksecurefunc(C_Item, "ReplaceEnchant", function() aimUntil = GetTime() + AFTER end)

local cast = CreateFrame("Frame")
cast:RegisterUnitEvent("UNIT_SPELLCAST_START", "player")
cast:SetScript("OnEvent", function()
  if not aimUntil or GetTime() > aimUntil then return end
  aimUntil = nil
  local cf = _G.CharacterFrame
  if cf and cf:IsShown() then ns.Pad:Close(cf) end
  local bags = ns:IsModuleActive("Bags") and ns:GetModule("Bags").bags
  if bags and bags:IsShown() then ns.Pad:Close(bags) end
end)

-- only our page changes: Blizzard's from our code would taint its navigation
function M:ToCharacterTab() self:SetMode("char") end

local buildPane = M.BuildPane
function M:BuildPane(pane)
  buildPane(self, pane)
  pane.padGlyph = ns.Pad:Glyph(pane, "PAD3", 22) -- X goes round the pane's tabs
  pane.padGlyph:SetPoint("LEFT", pane.tabs[#pane.tabs], "RIGHT", 8, 0)
end

local fillPane = M.FillPane
function M:FillPane()
  fillPane(self)
  self.ui.pane.padGlyph:SetShown(self.selected == nil)
end

--------------------------------------------------------------------------
-- The other tabs: what a list and its details have to focus, where it starts, and
-- Y: the next chip
--------------------------------------------------------------------------

function M:ToolbarBuilt(tb)
  if tb.search then tb.search:Hide() end -- nothing to type with
  local last = tb.chips[#tb.chips]
  if not last then return end
  tb.padGlyph = ns.Pad:Glyph(tb, "PAD4", 22)
  tb.padGlyph:SetPoint("LEFT", last, "RIGHT", 8, 0)
end

local function listItems(body)
  local out = {}
  for _, l in ipairs({ body.cats or false, body.list }) do
    if l then
      for _, set in ipairs({ l.headers, l.rows }) do
        for _, w in ipairs(set) do if w:IsShown() then out[#out + 1] = w end end
      end
    end
  end
  if body.detail then
    for _, t in ipairs(body.detail.toggles) do if t:IsShown() then out[#out + 1] = t end end
    for _, b in pairs(body.detail.buttons) do if b:IsShown() then out[#out + 1] = b end end
  end
  return out
end

local function selectedRow(list)
  for _, r in ipairs(list.rows) do if r:IsShown() and r.selected then return r end end
  return list.rows[1] and list.rows[1]:IsShown() and list.rows[1] or nil
end

local function chipAction(tb)
  local at = 1
  for i, c in ipairs(tb.chips) do if c.key == tb.active then at = i end end
  local to = tb.chips[at % #tb.chips + 1]
  return { to.label, function() to:Click(); M.walk:Reset() end }
end

function M.tabs.rep.PadItems(self) return listItems(self.ui.bodies.rep) end
function M.tabs.rep.PadFirst(self) return selectedRow(self.ui.bodies.rep.list) end
function M.tabs.rep.PadActions(self, cur)
  local body = self.ui.bodies.rep
  local a = { PAD4 = chipAction(body.tb) }
  local t = body.detail.toggles[1]
  if cur and cur.item and not cur.item.header and t and t:IsShown() then
    a.PAD1 = { "Options", function() self.walk:Focus(t) end }
    a.PAD3 = { t.on and "Off the XP bar" or "On the XP bar", function() t.run() end }
  end
  return a
end

function M.tabs.skills.PadItems(self) return listItems(self.ui.bodies.skills) end
function M.tabs.skills.PadFirst(self) return selectedRow(self.ui.bodies.skills.list) end
function M.tabs.skills.PadActions(self) return { PAD4 = chipAction(self.ui.bodies.skills.tb) } end

function M.tabs.coin.PadItems(self) return listItems(self.ui.bodies.coin) end
function M.tabs.coin.PadFirst(self) return selectedRow(self.ui.bodies.coin.list) end
function M.tabs.coin.PadActions(_, cur)
  local b = cur and cur.item and cur.item.button
  if not b then return {} end
  return { PAD1 = { b.icon == "eye" and "Hide from the bags" or "Show under the bags", b.run } }
end

function M.tabs.stats.PadItems(self) return listItems(self.ui.bodies.stats) end
function M.tabs.stats.PadFirst(self) return selectedRow(self.ui.bodies.stats.cats) end
