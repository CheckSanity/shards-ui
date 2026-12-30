local ns = Shards -- the core's namespace (this file is part of a load-on-demand pack)
if not ns.Input:IsPad() or not ns:GetModule("Spellbook") then return end

-- Spellbook with a gamepad (the base: Spellbook.lua). Shards moves the focus itself
-- (ns.Pad:Attach, docs/PAD_FLOW.md): the row in focus is the spell.
--
--   A         casts it: a secure click on its icon
--   X         puts it on the gamepad bar (Gamepad Bars' placing mode: press the button
--             that will cast it); a pet's spell: its auto-cast
--   Y         edits the gamepad bar
--   LB / RB   the chips

local M = ns:GetModule("Spellbook").View
local Plain = ns.Compat.Plain

local function castable(e) return e ~= nil and not (e.passive or e.future) end

-- a pet spell the pet can cast by itself: can it, does it
local function autocast(e)
  local r = e and e.pet and castable(e) and e.best
  if not (r and r.slot and C_SpellBook and C_SpellBook.GetSpellBookItemAutoCast) then return false end
  local ok, allowed, on = pcall(C_SpellBook.GetSpellBookItemAutoCast, r.slot, r.bank)
  return ok and Plain(allowed) == true, Plain(on) == true
end

local function placer()
  return ns:IsModuleActive("GamepadBars") and ns:GetModule("GamepadBars") or nil
end

--------------------------------------------------------------------------
-- The list
--------------------------------------------------------------------------

-- the slots the gamepad bar can cast right now, named "RT + Up" (GamepadBars:BarSlots,
-- layers as Blizzard resolves them)
function M:BarLabels()
  local bars = placer()
  return bars and bars.BarSlots and bars:BarSlots() or nil
end

local tipOwner = M.TipOwner
function M:TipOwner(owner)
  if not ns.Pad:AnchorTooltip(GameTooltip, owner) then tipOwner(self, owner) end
end

function M:RowClick() end -- no ranks line: A casts through the icon

local function rowActions(row)
  local e = row.entry
  if not castable(e) then return {} end
  -- (A, and X on a pet's spell, are the secure bindings' work)
  local out = { PAD1 = { "Cast" } }
  local can, on = autocast(e)
  if can then
    out.PAD3 = { on and "Turn auto-cast off" or "Turn auto-cast on" }
  elseif not e.pet and placer() then
    -- the book stays open (closing Blizzard's window from our code would taint it,
    -- CLAUDE.md "Taint"); the bar sits clear of it
    out.PAD3 = { "Put on bar", function() placer():StartBinding(function() M.Pickup(e.best) end, e.name) end }
  end
  return out
end

local function rowStep(row, step)
  return ns.Pad:ListStep(M.list, row, step, function() M:FillList() end)
end

local newRow = M.Row
function M:Row(parent)
  local row = newRow(self, parent)
  row.padShape, row.padClip, row.padInfo = "row", parent, true
  row.padActions, row.padStep = rowActions, rowStep
  return row
end

--------------------------------------------------------------------------
-- The window
--------------------------------------------------------------------------

-- no typing, ticking or footer button on a pad
local filters = M.BuildFilters
function M:BuildFilters(tb)
  filters(self, tb)
  local ui = self.ui
  ui.search:Hide()
  ui.passives:Hide()
  ui.passives.label:Hide()
end

local footer = M.FillFooter
function M:FillFooter()
  footer(self)
  self.ui.updateAll:Hide()
end

-- RB after the last chip shown (Upcoming and Pet come and go)
local chips = M.PaintChips
function M:PaintChips()
  chips(self)
  local g, last = self.ui.rbGlyph, nil
  if not g then return end
  for _, c in ipairs(self.ui.chips) do if c:IsShown() then last = c end end
  g:ClearAllPoints()
  if last then g:SetPoint("LEFT", last, "RIGHT", 2, 0) end
end

function M:PadTabs(step)
  local shown, at = {}, 1
  for _, c in ipairs(self.ui.chips) do if c:IsShown() then shown[#shown + 1] = c end end
  for i, c in ipairs(shown) do if c.key == self.filter then at = i end end
  local c = shown[(at - 1 + step) % math.max(1, #shown) + 1]
  if not c then return end
  self.filter = c.key
  self.list.offset = 0
  PlaySound(SOUNDKIT and SOUNDKIT.IG_CHARACTER_INFO_TAB or 841)
  self:Refresh()
  self.walk:Reset()
end

function M:PadItems()
  local out = {}
  for _, row in ipairs(self.list.rows) do if row:IsShown() and row.entry then out[#out + 1] = row end end
  return out
end

local build = M.Build
function M:Build(frame, book)
  build(self, frame, book)
  local ui = self.ui
  ui.chips[1]:ClearAllPoints()
  ui.chips[1]:SetPoint("LEFT", 32, 0)
  local tb = ui.chips[1]:GetParent()
  ns.Pad:Glyph(tb, "PADLSHOULDER"):SetPoint("RIGHT", ui.chips[1], "LEFT", -2, 0)
  ui.rbGlyph = ns.Pad:Glyph(tb, "PADRSHOULDER")

  self.walk = ns.Pad:Attach(frame, {
    drive = "ours",
    ui = ui,
    -- the talents are a page of the same window (Modules/TalentsPad.lua): our keys
    -- and hints only while the book is up. B is Blizzard's own Back.
    when = function() return ui:IsVisible() end,
    footer = "spellsFrameFooter",
    items = function() return self:PadItems() end,
    actions = function()
      return { PAD4 = placer() and { "Edit action bar", function() placer():StartEditing() end } or nil }
    end,
    tabs = function(step) self:PadTabs(step) end,
    secure = {
      PAD1 = { label = "Cast", target = function(cur) return cur.cast end,
        match = function(cur) return cur.cast ~= nil and castable(cur.entry) and not GetCursorInfo() end },
      PAD3 = { label = "Auto-cast", target = function(cur) return ns.Pad:AutocastButton(cur.entry.name) end,
        match = function(cur) return (autocast(cur.entry)) and not GetCursorInfo() end },
    },
  })
  ui:HookScript("OnShow", function() self.walk:Reset() end)
end

--------------------------------------------------------------------------
-- Blizzard's pages under ours
--------------------------------------------------------------------------

-- a Blizzard frame and everything under it no longer takes pad buttons: a page frame
-- left shown took B (and the rest) before Blizzard's own Back binding (trace
-- 2026-12-21). A widget switch, like EnableMouse: no Lua state of Blizzard's written.
local function deaf(frame, depth)
  if depth > 8 then return end
  if frame.EnableGamePadButton and frame.IsGamePadButtonEnabled and frame:IsGamePadButtonEnabled() then
    pcall(frame.EnableGamePadButton, frame, false)
  end
  for _, c in ipairs({ frame:GetChildren() }) do deaf(c, depth + 1) end
end

-- Its navigation watches its spell buttons: a Hide() from our code makes it move its
-- focus inside our call (tainted). The pages stay shown, unseen and out of it.
function M:HidePage(child)
  ns.Pad:Quiet(child)
  ns.Pad:Ignore(child)
  deaf(child, 0)
end

local open = M.Open
function M:Open()
  open(self)
  if InCombatLockdown() then return end
  for _, child in ipairs({ self.ui.book:GetChildren() }) do
    if child ~= self.ui then deaf(child, 0) end
  end
end
