local ns = Shards -- the core's namespace (this file is part of a load-on-demand pack)
if not ns.Input:IsPad() or not ns:GetModule("Character") then return end

-- The character window with a gamepad (the base: Character.lua, CharacterTabs.lua).
-- Shards moves the focus itself (ns.Pad:Attach, docs/PAD_FLOW.md 2a), with the keys of the
-- profession window:
--
--   rail     the window's tabs, up / down; A or right goes into one, left from a page comes back
--   page     D-pad over the slots and the side pane, or the list and the details of another tab
--   LB / RB  the tabs inside a page: the side pane's (Stats, Sets, Titles), a list's chips
--
-- Y the next upgrade; B a step back, then the window closes.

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
-- beside them when asked for: LB / RB (stats, sets, titles), or a slot chosen with A. The other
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
  if self.walk and self.walk.at and self.walk.at.padHome == "rail" then self.walk:Reset() end -- opens in the page, not on the rail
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

-- The rail, for the inspect window too (view: whose it is, with its ui, mode, walk and PadEnter)
local Rail = {}
M.util.PadRail = Rail

-- the tabs that show
function Rail.Tabs(view)
  local out = {}
  shownOf(out, view.ui.rail.buttons)
  return out
end

-- the one whose page is up
function Rail.Current(view)
  for _, b in ipairs(Rail.Tabs(view)) do if b.mode == view.mode then return b end end
end

-- what the window has to focus starts with these. Left from the page goes to its own tab,
-- whichever is nearest
function Rail.Items(view)
  local walk = view.walk
  if not (walk.at and walk.at.padHome == "rail") then walk.home.rail = Rail.Current(view) end
  return Rail.Tabs(view)
end

-- up / down go round the tabs, A or right goes into one
function Rail.Dress(view)
  local function step(b, by)
    local shown, at = Rail.Tabs(view), 1
    for i, x in ipairs(shown) do if x == b then at = i end end
    return shown[(at - 1 + by) % #shown + 1]
  end
  local function side(b, by)
    if by > 0 then view:PadEnter(b) end
    return true
  end
  for _, b in ipairs(view.ui.rail.buttons) do
    b.padHome, b.padBeside, b.padStep, b.padSide = "rail", true, step, side
    b.padActions = function() return { PAD1 = { "Open", function() view:PadEnter(b) end } } end
  end
end

local function petModel()
  local pet = M.ui.bodies.pet
  local model = pet and pet.left.model
  return M.mode == "pet" and model and model:IsVisible() and model or nil
end

function M:PadItems()
  local out = Rail.Items(self)
  if self.mode ~= "char" then
    local tab = self.tabs[self.mode]
    for _, w in ipairs(tab and tab.PadItems and tab.PadItems(self) or {}) do out[#out + 1] = w end
    out[#out + 1] = petModel()
    return out
  end
  for _, w in ipairs(paneItems()) do out[#out + 1] = w end
  for _, b in ipairs(self.ui.slots) do out[#out + 1] = b end
  return out
end

local function slotOf(id)
  for _, b in ipairs(M.ui.slots) do if b.slot.id == id then return b end end
end

-- where a page starts: what a targeting cursor fits, the slot being compared, the first
-- slot; the selected row on the other tabs; nil: nothing in it to focus (Honor)
function M:PadInside()
  if self.mode ~= "char" then
    local tab = self.tabs[self.mode]
    return tab and tab.PadFirst and tab.PadFirst(self) or petModel()
  end
  for _, b in ipairs(self.ui.slots) do if self.fits and self.fits[b.slot.id] then return b end end
  return self.selected and slotOf(self.selected) or self.ui.slots[1]
end

function M:PadFirst() return self:PadInside() or Rail.Current(self) end

-- A or right on the rail: into that tab. Only our page changes: Blizzard's, switched from our
-- code, would taint its navigation ("action blocked").
function M:PadEnter(b)
  if b.mode ~= self.mode then self:SetMode(b.mode) end
  local slot = self.mode == "char" and not self.selected and not self.fits and self.walk.home.doll
  self.walk:Focus(slot or self:PadFirst())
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
  -- from the pet's model (the D-pad turns it) back to the tabs
  if self.walk.at and self.walk.at == petModel() then
    return function() self.walk:Focus(Rail.Current(self)) end, "Back"
  end
  -- from a row's details back to the list
  local at, list = self.walk.at, self.walk.home.list
  if at and at.padHome == "detail" and at:IsVisible() and list and list:IsVisible() then
    return function() self.walk:Focus(list) end, "Back"
  end
end

-- LB / RB: the tabs inside the page, round the ends. None: no key, no word for it
function M:PadTabs()
  if self.mode == "char" then
    if not self.selected then return self.ui.pane.tabs, self.pane end
    return nil
  end
  local body = self.ui.bodies[self.mode]
  local tb = body and body.tb
  if tb and #tb.chips > 1 then return tb.chips, tb.active end
end

function M:PadTab(step)
  if not self.ui:IsVisible() then -- a page of Blizzard's own is up: back to ours
    return self:SetMode("char")
  end
  local tabs, key = self:PadTabs()
  if not tabs then return end
  PlaySound(SOUNDKIT.IG_CHARACTER_INFO_TAB)
  if not self:PadPaneOpen() then return self:PadPane(true) end
  local at = 1
  for i, c in ipairs(tabs) do if c.key == key then at = i end end
  local inPane = self.walk.at and self.walk.at.padHome == "pane"
  tabs[(at - 1 + step) % #tabs + 1]:Click()
  if self.mode ~= "char" then
    self.walk:Reset()
    self.walk:Focus(self:PadFirst())
  elseif inPane then
    self.walk:Focus(paneItems()[1] or self.ui.slots[1])
  end
end

function M:PadTabsLabel()
  if not self.ui:IsVisible() then return CHARACTER end
  local tabs = self:PadTabs()
  if not tabs then return false end
  return self:PadPaneOpen() and "Tabs" or tabs[1].text:GetText() -- (closed: what they open)
end

function M:PadSetup(cf)
  local function lentSlot(cur) return cur and cur.slot and _G["Character" .. cur.slot.name] or nil end
  Rail.Dress(self)
  for _, b in ipairs(self.ui.rail.buttons) do
    -- a tab only Blizzard draws can't be opened from here
    local visible = b.visible
    b.visible = function() return self:Supports(b.mode) and (not visible or visible()) end
  end
  -- the pet's model: the D-pad turns and zooms it, B goes back
  local pet = self.ui.bodies.pet
  if pet then
    local model = pet.left.model
    model.padHome = "model"
    model.padSide = function(m, step) self:NudgeModel(m, step, 0); return true end
    model.padStep = function(m, step) self:NudgeModel(m, 0, -step) end
  end
  self.walk = ns.Pad:Attach(cf, {
    drive = "ours",
    ui = self.ui,
    items = function() return self:PadItems() end,
    first = function() return self:PadFirst() end,
    actions = function(cur) return self:PadActions(cur) end,
    back = function() return self:PadBack() end,
    tabs = function(step) self:PadTab(step) end,
    tabsLabel = function() return self:PadTabsLabel() end,
    covers = function() return self:CoverTargets() end,
    closeButton = function() return cf.CloseButton or _G.CharacterFrameCloseButton end,
    secure = {
      -- a poison, oil or armor kit on the cursor: Blizzard's own slot applies it
      PAD1 = { label = "Apply", match = function(cur) return M:Targeting() and lentSlot(cur) ~= nil end, target = lentSlot },
    },
  })
end

local build = M.Build
function M:Build(cf)
  build(self, cf)
  self:PadSetup(cf)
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
  -- LB and RB at the ends of the pane's tabs
  pane.tabs[1]:SetPoint("TOPLEFT", 30, -5)
  pane.lb, pane.rb = ns.Pad:Glyph(pane, "PADLSHOULDER"), ns.Pad:Glyph(pane, "PADRSHOULDER")
  pane.lb:SetPoint("RIGHT", pane.tabs[1], "LEFT", 0, 0)
  pane.rb:SetPoint("LEFT", pane.tabs[#pane.tabs], "RIGHT", 0, 0)
end

local fillPane = M.FillPane
function M:FillPane()
  fillPane(self)
  local pane = self.ui.pane
  pane.lb:SetShown(self.selected == nil)
  pane.rb:SetShown(self.selected == nil)
end

--------------------------------------------------------------------------
-- The other tabs: what a list and its details have to focus, where it starts, and
-- LB / RB at the ends of its chips
--------------------------------------------------------------------------

function M:ToolbarBuilt(tb)
  if tb.search then tb.search:Hide() end -- nothing to type with
  local last = tb.chips[#tb.chips]
  if not last then return end
  tb.chips[1]:SetPoint("LEFT", 30, 0)
  ns.Pad:Glyph(tb, "PADLSHOULDER"):SetPoint("RIGHT", tb.chips[1], "LEFT", 0, 0)
  ns.Pad:Glyph(tb, "PADRSHOULDER"):SetPoint("LEFT", last, "RIGHT", 0, 0)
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

function M.tabs.rep.PadItems(self) return listItems(self.ui.bodies.rep) end
function M.tabs.rep.PadFirst(self) return selectedRow(self.ui.bodies.rep.list) end
function M.tabs.rep.PadActions(self, cur)
  local body = self.ui.bodies.rep
  local a = {}
  local t = body.detail.toggles[1]
  if cur and cur.item and not cur.item.header and t and t:IsShown() then
    a.PAD1 = { "Options", function() self.walk:Focus(t) end }
    a.PAD3 = { t.on and "Off the XP bar" or "On the XP bar", function() t.run() end }
  end
  return a
end

function M.tabs.skills.PadItems(self) return listItems(self.ui.bodies.skills) end
function M.tabs.skills.PadFirst(self) return selectedRow(self.ui.bodies.skills.list) end

function M.tabs.coin.PadItems(self) return listItems(self.ui.bodies.coin) end
function M.tabs.coin.PadFirst(self) return selectedRow(self.ui.bodies.coin.list) end
function M.tabs.coin.PadActions(_, cur)
  local b = cur and cur.item and cur.item.button
  if not b then return {} end
  return { PAD1 = { b.icon == "eye" and "Hide from the bags" or "Show under the bags", b.run } }
end

function M.tabs.stats.PadItems(self) return listItems(self.ui.bodies.stats) end
function M.tabs.stats.PadFirst(self) return selectedRow(self.ui.bodies.stats.cats) end
