local ns = Shards -- the core's namespace (this file is part of a load-on-demand pack)
if not ns.Input:IsPad() or not ns:GetModule("Trainer") then return end

-- Trainer with a gamepad (the base: Trainer.lua). Shards moves the focus itself
-- (ns.Pad:Attach, docs/PAD_FLOW.md):
--
--   D-pad, left stick   the skills, two columns; the one in focus is shown in the
--                       detail pane; right of the list: what a recipe makes and needs
--   right stick         scrolls the list
--   A / X               train it / train all you can afford (asks first)
--   LB / RB             Available, Upcoming, Known
--
-- Teaching the pet, the list and the Train button are Blizzard's (M:ShowPetList):
-- there our side sleeps and Blizzard's own keys work.

local M = ns:GetModule("Trainer")
local keyOf, isPet = M.keyOf, M.isPet

--------------------------------------------------------------------------
-- The list
--------------------------------------------------------------------------

-- the detail pane says everything the tooltip would, and has room for it
function M:RowEnter(row)
  if not row.service then return end
  local key = keyOf(row.service)
  if self.selected == key then return end
  self.selected = key
  ns:SafeCall("Trainer:padSelect", self.Refresh, self)
end

-- Not with a pad: it would run on every focus move, and Blizzard's trainer answers
-- by taking the pad's focus to its own (hidden) list, from our call: the focus
-- leaves our rows and its navigation is tainted. The detail pane reads the
-- tooltip instead (FillDetail), buying needs no selection (BuyTrainerService(index)).
function M:SelectService() end

function M:PadTrain(s)
  if s.cost > self.money() then
    UIErrorsFrame:AddMessage(ERR_NOT_ENOUGH_MONEY or "Not enough money", 1, 0.3, 0.3)
  else
    ns:SafeCall("Trainer:train", self.Train, self, s)
  end
end

local function rowActions(row)
  local s = row.service
  if not s or s.status ~= "available" then return {} end
  return { PAD1 = { s.cost > M.money() and "Not enough money" or "Train", function() M:PadTrain(s) end } }
end

local function rowStep(row, step)
  return ns.Pad:ListStep(M.list, row, step, function() M:FillList() end)
end

local newRow = M.Row
function M:Row(parent)
  local row = newRow(self, parent)
  row.padShape, row.padClip, row.padHome = "row", parent, "list"
  row.padInfo = true -- A only as said above
  row.padActions, row.padStep = rowActions, rowStep
  return row
end

--------------------------------------------------------------------------
-- The window
--------------------------------------------------------------------------

function M:BuildSearch() end -- no typing on a pad

function M:PadTabs(step)
  -- round the ends, like the vendor's tabs
  local chips, at = self.ui.chips, 1
  for i, c in ipairs(chips) do if c.key == self.filter then at = i end end
  self.filter, self.selected = chips[(at - 1 + step) % #chips + 1].key, nil
  self.list.offset = 0
  PlaySound(SOUNDKIT and SOUNDKIT.IG_CHARACTER_INFO_TAB or 841)
  self:Refresh()
  self.walk:Reset()
end

function M:PadItems()
  local out = {}
  for _, row in ipairs(self.list.rows) do if row:IsShown() and row.service then out[#out + 1] = row end end
  local d = self.detail
  if d.makes:IsShown() then out[#out + 1] = d.makes end
  for _, c in ipairs(d.cards) do if c:IsShown() then out[#out + 1] = c end end
  return out
end

local build = M.Build
function M:Build(tf)
  build(self, tf)
  local ui, d = self.ui, self.detail
  for _, c in ipairs({ d.makes, unpack(d.cards) }) do
    c.padShape, c.padInfo, c.padHome = "row", true, "detail"
  end
  -- LB and RB on the ends of the chips
  local first, last = ui.chips[1], ui.chips[#ui.chips]
  first:ClearAllPoints()
  first:SetPoint("LEFT", 32, 0)
  ns.Pad:Glyph(ui.toolbar, "PADLSHOULDER"):SetPoint("RIGHT", first, "LEFT", -2, 0)
  ns.Pad:Glyph(ui.toolbar, "PADRSHOULDER"):SetPoint("LEFT", last, "RIGHT", 2, 0)

  self.walk = ns.Pad:Attach(tf, {
    drive = "ours",
    ui = ui,
    items = function() return self:PadItems() end,
    actions = function()
      if self.queue or self.noTrainAll or #(self:Affordable()) == 0 then return {} end
      return { PAD3 = { "Train all", function() ns:SafeCall("Trainer:all", self.AskTrainAll, self) end } }
    end,
    tabs = function(step) self:PadTabs(step) end,
    asleep = isPet,
    covers = function() return self.cover:Parts() end,
    hints = function(_, asleep) return asleep and { PAD1 = "Train" } or nil end, -- (Blizzard's own A)
    closeButton = function() return tf.CloseButton or _G.ClassTrainerFrameCloseButton end,
  })
  tf:HookScript("OnShow", function() self.walk:Reset() end)
end

-- A trains and X trains all (the hint bar says so): no buttons of ours
local showTrain = M.ShowTrain
function M:ShowTrain(...)
  showTrain(self, ...)
  self.ui.train:Hide()
  self.ui.trainAll:Hide()
  self:PadPet()
end

-- Blizzard drives its own list and Train button when teaching the pet: those two are back in
-- its navigation, what else it has under ours is not
function M:PadPet()
  if not self.petMode then self.padPet = nil return end
  if self.padPet or not self.cover then return end
  self.padPet = true
  self.walk:UncoverParts()
  for _, child in ipairs(self.cover:Parts()) do
    if not self.cover.keep(child) then ns.Pad:Ignore(child) end
  end
end

-- the rows Blizzard's list made since (it fills itself on an update): no touch for them
function M:PadLay()
  if self.padLaying or not self.cover then return end
  self.padLaying = true
  C_Timer.After(0, function()
    self.padLaying = nil
    self.cover:Lay()
  end)
end

-- after a purchase another skill stands in the row in focus: that one is shown
local refresh = M.Refresh
function M:Refresh()
  refresh(self)
  self:PadLay()
  local at = self.walk and self.walk.at
  local s = at and at:IsVisible() and at.service
  if s and not isPet() and keyOf(s) ~= self.selected then
    self.selected = keyOf(s)
    refresh(self)
  end
end
