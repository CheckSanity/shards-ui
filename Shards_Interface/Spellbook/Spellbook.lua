local ns = Shards -- the core's namespace (this file is part of a load-on-demand pack)

-- Spellbook: our own view of your spells in place of Blizzard's paged book
-- (docs/SPELLBOOK.md). Blizzard's PlayerSpellsFrame stays the UI panel the
-- game opens and closes (key binding, micro button, Escape, combat): its
-- title row gets the kit, and our content covers the book below it.
--
--   toolbar   All · Not on bars · Old ranks · Upcoming (counts), Passives,
--             search
--   list      one row per spell (ranks folded), grouped by spellbook line;
--             the icon casts (secure), drags to your bars, Shift-click links;
--             the tooltip adds which bar slots hold it. Clicking a row opens
--             a line under it: every rank (each one draggable) and Update bars
--   footer    counts; Update all bars; "in combat" note
--
-- Secure icons can't change in combat: the list freezes during a fight (the
-- spells on screen still cast) and catches up when it ends.
--
-- With a gamepad: SpellbookPad.lua.

local Theme, Kit, Skin = ns.Theme, ns.Kit, ns.Skin
local Plain = ns.Compat.Plain

local TITLE_H = 24 -- Blizzard's title row (kept, dressed)
local TABS_H = 36  -- window tabs under the frame, where a client has them
local TOOL_H, FOOT_H = 44, 40
local LINE = 36    -- one list slot: a 34 px row + 2 px gap
local QUESTION = [[Interface\Icons\INV_Misc_QuestionMark]]
local MAX_ACTION = 180

local BANK = Enum and Enum.SpellBookSpellBank and Enum.SpellBookSpellBank.Player or 0
local PET_BANK = Enum and Enum.SpellBookSpellBank and Enum.SpellBookSpellBank.Pet
local PET_SLOTS = NUM_PET_ACTION_SLOTS or 10
local TYPES = Enum and Enum.SpellBookItemType or {}

local M = { filter = "all", query = "" }

local function call(fn, ...)
  if type(fn) ~= "function" then return end
  local ok, a, b, c, d = pcall(fn, ...)
  if ok then return a, b, c, d end
end

local function SB(name) return C_SpellBook and C_SpellBook[name] end
local function CS(name) return C_Spell and C_Spell[name] end

--------------------------------------------------------------------------
-- Data: the book, folded by name; which action slots hold each spell
--------------------------------------------------------------------------

-- lines = { { name, entries = { entry } } }
-- entry = { key, name, line, icon, passive, future, level, ranks = { { id, rank, slot } } (lowest first),
--           best = <highest rank>, barSlots = {}, oldSlots = {} }
-- one stretch of a bank (first..last) into a line; pet = the pet's book
local function scanItems(line, bank, first, last, all, pet)
  local byName = {}
  for i = first, last do
    local item = call(SB("GetSpellBookItemInfo"), i, bank)
    local name, sub = call(SB("GetSpellBookItemName"), i, bank)
    name = name or (item and item.name)
    local t = item and item.itemType
    local future = TYPES.FutureSpell ~= nil and t == TYPES.FutureSpell
    -- the pet's book also holds its commands (Attack, Follow, stances): those
    -- have no spell ID and stay on the pet bar
    local isSpell = not t or t == TYPES.Spell or future or (pet and t == TYPES.PetAction and item.spellID)
    local id = item and (item.spellID or (not pet and item.actionID))
    if name and id and isSpell then
      local key = line.name .. "|" .. name .. (future and "|future" or "")
      local e = byName[key]
      if not e then
        e = { key = key, name = name, line = line.name, ranks = {}, future = future, pet = pet,
          passive = item.isPassive and true or false,
          icon = item.iconID or call(CS("GetSpellTexture"), id) }
        byName[key] = e
        table.insert(line.entries, e)
        table.insert(all, e)
      end
      if future then
        local lvl = call(SB("GetSpellBookItemLevelLearned"), i, bank)
        if type(lvl) == "number" and lvl > 0 then e.level = math.min(e.level or lvl, lvl) end
      end
      table.insert(e.ranks, { id = id, rank = (sub and sub ~= "") and sub or nil, slot = i, bank = bank })
    end
  end
end

function M:Scan()
  local lines, all = {}, {}
  local n = call(SB("GetNumSpellBookSkillLines")) or 0
  for l = 1, n do
    local info = call(SB("GetSpellBookSkillLineInfo"), l)
    if info and not info.shouldHide and info.numSpellBookItems and info.numSpellBookItems > 0 then
      local line = { name = info.name or "?", entries = {} }
      scanItems(line, BANK, info.itemIndexOffset + 1, info.itemIndexOffset + info.numSpellBookItems, all)
      if #line.entries > 0 then table.insert(lines, line) end
    end
  end
  -- what your professions let you cast (Fishing, Basic Campfire...): the game keeps it
  -- outside the lines above
  local seen = {}
  for _, e in ipairs(all) do for _, r in ipairs(e.ranks) do seen[r.slot] = true end end
  local trade = { name = "Professions", entries = {} }
  for _, index in pairs({ GetProfessions() }) do
    local _, _, _, _, num, offset = GetProfessionInfo(index)
    for slot = (offset or 0) + 1, (offset or 0) + (num or 0) do
      if not seen[slot] then scanItems(trade, BANK, slot, slot, all) end
    end
  end
  for _, e in ipairs(trade.entries) do e.trade = true end
  if #trade.entries > 0 then table.insert(lines, trade) end
  -- the pet's book (hunter, warlock): its own line, last
  local numPet = PET_BANK and Plain(call(SB("HasPetSpells")))
  if type(numPet) == "number" and numPet > 0 then
    local petName = Plain(UnitName("pet"))
    local line = { name = petName and ("Pet: " .. petName) or "Pet", entries = {} }
    scanItems(line, PET_BANK, 1, numPet, all, true)
    if #line.entries > 0 then table.insert(lines, line) end
  end
  -- a spell you'll learn later that you already know a rank of: the known one stands for it
  local known = {}
  for _, e in ipairs(all) do if not e.future then known[e.name] = true end end
  for _, line in ipairs(lines) do
    for k = #line.entries, 1, -1 do
      local e = line.entries[k]
      if e.future and known[e.name] then table.remove(line.entries, k) end
    end
  end
  for _, e in ipairs(all) do e.best = e.ranks[#e.ranks] end
  self.lines = lines
  self:ScanBars()
end

-- the slots to look at, named; nil: the keyboard bars' slots 1-180, by number
function M:BarLabels() return nil end

-- every action slot's spell: rows learn where they sit and which hold an old rank
function M:ScanBars()
  local bySpell = {}
  local labels = self:BarLabels()
  self.slotLabels = labels
  local slots = {}
  if labels then
    for slot in pairs(labels) do slots[#slots + 1] = slot end
  else
    for slot = 1, MAX_ACTION do slots[slot] = slot end
  end
  for _, slot in ipairs(slots) do
    local kind, id = call(GetActionInfo, slot)
    if kind == "spell" and type(id) == "number" then
      bySpell[id] = bySpell[id] or {}
      table.insert(bySpell[id], slot)
    end
  end
  -- the pet bar, for the pet's spells: by spell ID, else by name
  local petByID, petByName = {}, {}
  for slot = 1, PET_SLOTS do
    local name, _, isToken, _, _, _, spellID = call(GetPetActionInfo, slot)
    if name and not isToken then
      spellID = Plain(spellID)
      if type(spellID) == "number" then petByID[spellID] = slot end
      petByName[name] = slot
    end
  end
  for _, line in ipairs(self.lines or {}) do
    for _, e in ipairs(line.entries) do
      e.barSlots, e.oldSlots = {}, {}
      if e.pet then
        -- the pet bar always holds the pet's highest rank: no old ranks here
        local slot = petByName[e.name]
        for _, r in ipairs(e.ranks) do slot = slot or petByID[r.id] end
        if slot then e.barSlots[1] = slot end
      elseif not e.future then
        for _, r in ipairs(e.ranks) do
          for _, slot in ipairs(bySpell[r.id] or {}) do
            table.insert(e.barSlots, slot)
            if r ~= e.best then table.insert(e.oldSlots, slot) end
          end
        end
        table.sort(e.barSlots)
        table.sort(e.oldSlots)
      end
    end
  end
end

local function showPassives() return not (M.mod and M.mod.db and M.mod.db.passives == false) end

local function inFilter(e, filter)
  -- the pet's spells live on their own tab, and only there
  if filter == "pet" then return e.pet and (e.passive == false or showPassives()) end
  if e.pet then return false end
  if filter == "upcoming" then return e.future end
  if e.future then return false end
  if filter == "unbound" then return not (e.passive or e.trade) and #e.barSlots == 0 end
  if filter == "old" then return #e.oldSlots > 0 end
  return e.passive == false or showPassives()
end

-- the flat list for the chip and search: headers and entries
function M:Lines()
  local q = (self.query or ""):lower()
  self.counts = { all = 0, unbound = 0, old = 0, upcoming = 0, pet = 0 }
  for _, line in ipairs(self.lines or {}) do
    for _, e in ipairs(line.entries) do
      for key in pairs(self.counts) do
        if inFilter(e, key) then self.counts[key] = self.counts[key] + 1 end
      end
    end
  end
  local function match(e) return q == "" or e.name:lower():find(q, 1, true) end
  local out = {}
  -- the open spell gets its ranks line right under it
  local insert = table.insert
  local function add(t, line)
    insert(t, line)
    local e = line.entry
    if e and e.key == self.selected and M.Expandable(e) then insert(t, { ranksOf = e }) end
  end
  if self.filter == "upcoming" then
    -- by the level that brings it
    local list = {}
    for _, line in ipairs(self.lines or {}) do
      for _, e in ipairs(line.entries) do
        if inFilter(e, "upcoming") and match(e) then table.insert(list, e) end
      end
    end
    table.sort(list, function(a, b)
      if (a.level or 999) ~= (b.level or 999) then return (a.level or 999) < (b.level or 999) end
      return a.name < b.name
    end)
    local at
    for _, e in ipairs(list) do
      if e.level ~= at then
        at = e.level
        table.insert(out, { header = at and ("Level " .. at) or "Later" })
      end
      add(out, { entry = e })
    end
    return out
  end
  for _, line in ipairs(self.lines or {}) do
    local actives, passives = {}, {}
    for _, e in ipairs(line.entries) do
      if inFilter(e, self.filter) and match(e) then
        table.insert(e.passive and passives or actives, e)
      end
    end
    local n = #actives + #passives
    if n > 0 then
      table.insert(out, { header = line.name, meta = tostring(n) })
      for _, e in ipairs(actives) do add(out, { entry = e }) end
      for _, e in ipairs(passives) do add(out, { entry = e }) end
    end
  end
  return out
end

-- a spell whose row opens: more than one rank, or an old one on your bars
function M.Expandable(e)
  return not e.future and (#e.ranks > 1 or #(e.oldSlots or {}) > 0)
end

function M:Find(key)
  for _, line in ipairs(self.lines or {}) do
    for _, e in ipairs(line.entries) do if e.key == key then return e end end
  end
end

--------------------------------------------------------------------------
-- Actions
--------------------------------------------------------------------------

local function link(id)
  local l = call(CS("GetSpellLink"), id)
  if l then ChatFrameUtil.InsertLink(l) end
end

-- onto the cursor, for your bars (out of combat: picking up is protected then)
local function pickup(rank)
  if not rank or InCombatLockdown() then return end
  -- each way in turn until the cursor holds it (a call can succeed and pick
  -- up nothing: a slot the client numbers differently)
  if rank.slot and SB("PickupSpellBookItem") then
    pcall(SB("PickupSpellBookItem"), rank.slot, rank.bank or BANK)
    if GetCursorInfo() then return end
  end
  if rank.slot and _G.PickupSpellBookItem then
    pcall(_G.PickupSpellBookItem, rank.slot, rank.bank == PET_BANK and "pet" or "spell")
    if GetCursorInfo() then return end
  end
  if CS("PickupSpell") then
    pcall(CS("PickupSpell"), rank.id)
    if GetCursorInfo() then return end
  end
  if _G.PickupSpell then pcall(_G.PickupSpell, rank.id) end
end

M.Pickup = pickup

-- the highest rank into every slot that holds an older one
function M:UpdateBars(entries)
  if InCombatLockdown() then ns:Print("Can't change your bars in combat.") return end
  if GetCursorInfo and GetCursorInfo() then ClearCursor() end
  local n = 0
  for _, e in ipairs(entries) do
    for _, slot in ipairs(e.oldSlots or {}) do
      pickup(e.best)
      if GetCursorInfo and GetCursorInfo() then
        PlaceAction(slot)
        ClearCursor() -- the old rank, now on the cursor
        n = n + 1
      end
    end
  end
  ns:Printf("Updated %d action %s to the highest rank.", n, n == 1 and "slot" or "slots")
  self:ScanBars()
  self:Refresh()
end

function M:AllOld()
  local list = {}
  for _, line in ipairs(self.lines or {}) do
    for _, e in ipairs(line.entries) do if #(e.oldSlots or {}) > 0 then table.insert(list, e) end end
  end
  return list
end

--------------------------------------------------------------------------
-- Widgets
--------------------------------------------------------------------------

local function slotsText(slots)
  local t = {}
  for i, s in ipairs(slots) do
    if i > 8 then t[#t + 1] = "…" break end
    t[#t + 1] = (M.slotLabels and M.slotLabels[s]) or tostring(s) -- "RT + Up" on the gamepad bar
  end
  if M.slotLabels then return table.concat(t, ", ") end
  return (#slots == 1 and "slot " or "slots ") .. table.concat(t, ", ")
end

-- the tooltip beside the window
function M:TipOwner(owner)
  GameTooltip:SetOwner(owner, "ANCHOR_NONE")
  GameTooltip:SetPoint("TOPLEFT", self.ui, "TOPRIGHT", 8, 0)
end

-- the spell's own tooltip; for a spell you know, where it sits on your bars
local function tooltip(owner, id, e)
  if not id then return end
  M:TipOwner(owner)
  if not pcall(GameTooltip.SetSpellByID, GameTooltip, id) then GameTooltip:Hide() return end
  if e and not (e.future or e.passive) then
    GameTooltip:AddLine(" ")
    local where = e.pet and "your pet bar" or "your bars"
    if #e.barSlots > 0 then
      GameTooltip:AddLine("On " .. where .. ": " .. slotsText(e.barSlots), Theme:Color("textSecondary"))
    else
      GameTooltip:AddLine("Not on " .. where, Theme:Color("textMuted"))
    end
    if #e.oldSlots > 0 then
      GameTooltip:AddLine("Older rank in " .. slotsText(e.oldSlots), Theme:Color("warning"))
    end
  end
  GameTooltip:Show()
end

-- a secure icon: click casts, drag picks it up, Shift-click links it.
-- getRank() is the rank it stands for; set its spell with SetSpell (out of combat)
local castN = 0
local function castButton(parent, size, getEntry, getRank)
  -- named: a key binding can click it (SpellbookPad.lua)
  castN = castN + 1
  local b = CreateFrame("Button", "ShardsSpellbookButton" .. castN, parent, "SecureActionButtonTemplate")
  b:SetSize(size, size)
  -- down and up: a key binding's press arrives as "down", and with the
  -- ActionButtonUseKeyDown CVar (on by default) the secure template acts on the
  -- down (SecureActionButton_OnClick); a mouse click still acts on the up only
  b:RegisterForClicks("AnyUp", "AnyDown")
  b:RegisterForDrag("LeftButton")
  b.icon = b:CreateTexture(nil, "ARTWORK")
  b.icon:SetAllPoints()
  b.icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
  Theme:CreateShadow(b, 1)
  ns.Look:Icon(b, size)
  b.hl = b:CreateTexture(nil, "HIGHLIGHT")
  b.hl:SetAllPoints()
  b.hl:SetColorTexture(1, 1, 1, 0.15)
  -- Shift-click: a type with no action, so it links instead of casting
  b:SetAttribute("shift-type1", "shardslink")
  -- byName: cast by name (the pet's spells: like /cast Growl, the pet casts it)
  function b:SetSpell(rank, castable, byName)
    self:SetAttribute("type", castable and "spell" or nil)
    self:SetAttribute("spell", castable and (byName or (rank and rank.id)) or nil)
  end
  b:HookScript("OnClick", function()
    local r = getRank()
    if IsShiftKeyDown() and r then link(r.id) end
  end)
  b:SetScript("OnDragStart", function() pickup(getRank()) end)
  b:SetScript("OnEnter", function(self) local r = getRank(); tooltip(self, r and r.id, getEntry()) end)
  b:SetScript("OnLeave", function() GameTooltip:Hide() end)
  return b
end

local function paintRowBg(b)
  local key = (b.selected or b.hover) and "rowHover" or "row"
  b.bg:SetColorTexture(Theme:Color(key))
  b.bar:SetColorTexture(Theme:Color("focus"))
  b.bar:SetShown(b.selected and true or false)
end

local function makeChip(parent)
  local c = CreateFrame("Frame", nil, parent)
  c:SetHeight(18)
  c.bg = c:CreateTexture(nil, "BACKGROUND", nil, 2)
  c.bg:SetAllPoints()
  Theme:Paint(c.bg, function(t) t:SetColorTexture(Theme:Color("raisedHover")) end)
  c.text = Theme:CreateFontString(c, 10, "OVERLAY", nil, "semibold")
  c.text:SetPoint("CENTER")
  function c:Set(text, colorKey)
    if not text then self:SetWidth(1); self:Hide(); return end
    self.text:SetText(text)
    self.text:SetTextColor(Theme:Color(colorKey or "textSecondary"))
    self:SetWidth((Plain(self.text:GetStringWidth()) or 30) + 12)
    self:Show()
  end
  c:Hide()
  return c
end

-- one rank in a ranks line: its tooltip; drag or click to pick it up
local RANK = 24
local function rankChip(parent)
  local c = CreateFrame("Button", nil, parent)
  c:SetSize(RANK, RANK)
  c:RegisterForDrag("LeftButton")
  c.icon = c:CreateTexture(nil, "ARTWORK")
  c.icon:SetAllPoints()
  c.icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
  Theme:CreateShadow(c, 1)
  ns.Look:Icon(c, RANK)
  c.num = Theme:CreateFontString(c, 10, "OVERLAY", "OUTLINE", "semibold")
  c.num:SetPoint("BOTTOMRIGHT", -1, 1)
  c.hl = c:CreateTexture(nil, "HIGHLIGHT")
  c.hl:SetAllPoints()
  c.hl:SetColorTexture(1, 1, 1, 0.15)
  c:SetScript("OnDragStart", function(self) pickup(self.rank) end)
  c:SetScript("OnClick", function(self)
    if IsShiftKeyDown() then link(self.rank.id) else pickup(self.rank) end
  end)
  c:SetScript("OnEnter", function(self) tooltip(self, self.rank and self.rank.id) end)
  c:SetScript("OnLeave", function() GameTooltip:Hide() end)
  return c
end

function M:RowEnter(row)
  if not row.entry then return end
  row.hover = true; paintRowBg(row)
  tooltip(row, row.entry.best and row.entry.best.id, row.entry)
end

function M:RowLeave(row) row.hover = false; paintRowBg(row); GameTooltip:Hide() end

-- opens the spell's ranks line; again closes it
function M:RowClick(row)
  local e = row.entry
  if e then self:Select(self.selected ~= e.key and e or nil) end
end

function M:Row(parent)
  local b = CreateFrame("Button", nil, parent)
  b:SetHeight(LINE - 2)
  b.bg = b:CreateTexture(nil, "BACKGROUND")
  b.bg:SetAllPoints()
  b.bar = b:CreateTexture(nil, "ARTWORK")
  b.bar:SetWidth(2)
  b.bar:SetPoint("TOPLEFT")
  b.bar:SetPoint("BOTTOMLEFT")
  b.cast = castButton(b, 26, function() return b.entry end, function() return b.entry and b.entry.best end)
  b.cast:SetPoint("LEFT", 5, 0)
  b.chip = makeChip(b)
  b.chip:SetPoint("RIGHT", -8, 0)
  b.name = Theme:CreateFontString(b, 12, "OVERLAY", nil, "semibold")
  b.name:SetPoint("LEFT", b.cast, "RIGHT", 8, 0)
  b.name:SetPoint("RIGHT", b.chip, "LEFT", -6, 0)
  b.name:SetJustifyH("LEFT")
  b.name:SetWordWrap(false)
  -- a header uses the same slot, on a plain frame of its own (not a button:
  -- neither the mouse nor the pad stops on it): caps label bottom-left, count
  -- bottom-right. The row button hides while it stands there.
  b.head = CreateFrame("Frame", nil, parent)
  b.head:SetAllPoints(b)
  b.head:Hide()
  b.header = Theme:CreateFontString(b.head, 11, "OVERLAY", nil, "semibold")
  b.header:SetPoint("BOTTOMLEFT", 4, 5)
  b.meta = Theme:CreateFontString(b.head, 11, "OVERLAY", nil, "medium")
  b.meta:SetPoint("BOTTOMRIGHT", -4, 5)
  b:HookScript("OnHide", function(self) if not self.isHeader then self.head:Hide() end end)
  -- a ranks line uses it too: every rank, then Update bars on the right
  b.ranks = CreateFrame("Frame", nil, b)
  b.ranks:SetPoint("TOPLEFT", 39, 0)
  b.ranks:SetPoint("BOTTOMRIGHT", -8, 0)
  b.ranks.chips = {}
  b.update = Kit:Button(b.ranks, "Update bars", "primary", function()
    local e = b.ranksOf
    if e then ns:SafeCall("Spellbook:update", M.UpdateBars, M, { e }) end
  end)
  b.update:SetPoint("RIGHT")
  b.update:HookScript("OnEnter", function(self)
    ns.Hint:Show(self, "Update bars", "Puts the highest rank in the action slots that hold an older one.")
  end)
  b.update:HookScript("OnLeave", function(self) ns.Hint:Hide(self) end)
  b.ranks:Hide()
  Theme:Paint(b, paintRowBg)
  b:SetScript("OnEnter", function(self) M:RowEnter(self) end)
  b:SetScript("OnLeave", function(self) M:RowLeave(self) end)
  b:SetScript("OnClick", function(self) M:RowClick(self) end)
  return b
end

-- a ranks line under the open spell
function M:SetRanks(b, e)
  b.entry, b.ranksOf = nil, e
  b.isHeader = nil
  b.head:Hide()
  b:Show()
  b:EnableMouse(false)
  b.cast:Hide(); b.name:Hide(); b.chip:Hide()
  b.bg:Show()
  b.selected = true
  paintRowBg(b)
  b.bar:Show()
  b:SetAlpha(1)
  local box = b.ranks
  box:Show()
  for _, c in ipairs(box.chips) do c:Hide() end
  if #e.ranks > 1 then
    for i, r in ipairs(e.ranks) do
      local c = box.chips[i]
      if not c then
        c = rankChip(box)
        box.chips[i] = c
      end
      c.rank = r
      c.icon:SetTexture(e.icon or QUESTION)
      c.icon:SetDesaturated(r ~= e.best)
      c.num:SetText(tostring(i))
      c:ClearAllPoints()
      c:SetPoint("LEFT", box, "LEFT", (i - 1) * (RANK + 4), 0)
      c:Show()
    end
  end
  b.update:SetShown(#e.oldSlots > 0)
end

local function rankText(e)
  local r = e.best and e.best.rank
  return r and (" " .. Theme:Escape("textMuted") .. r .. "|r") or ""
end

-- out of combat only (the icon's spell is a secure attribute)
function M:SetRow(b, line)
  if line.ranksOf then return self:SetRanks(b, line.ranksOf) end
  local e = line.entry
  b.entry, b.ranksOf = e, nil
  b.ranks:Hide()
  if not e then
    -- a group header: its own plain frame in the slot; the row button hides
    -- (nothing to focus or click; out of combat, as every list change)
    b.isHeader = true
    b:Hide()
    b.header:SetText(line.header:upper())
    b.header:SetTextColor(Theme:Color("textSecondary"))
    b.meta:SetText(line.meta or "")
    b.meta:SetTextColor(Theme:Color("textMuted"))
    b.head:Show()
    return
  end
  b.isHeader = nil
  b.head:Hide()
  b:Show()
  b:EnableMouse(true)
  b.bg:Show(); b.cast:Show(); b.name:Show()
  b.selected = e.key == self.selected
  paintRowBg(b)
  b.cast.icon:SetTexture(e.icon or QUESTION)
  b.cast.icon:SetDesaturated(e.future)
  b.cast:SetSpell(e.best, not (e.passive or e.future), e.pet and e.name or nil)
  b.name:SetText(e.name .. rankText(e))
  b.name:SetTextColor(Theme:Color(e.passive and "textSecondary" or "text"))
  if e.future then b.chip:Set(e.level and ("Level " .. e.level) or "Later", "warning")
  elseif #e.oldSlots > 0 then b.chip:Set("Old rank on bars", "warning")
  elseif e.passive then b.chip:Set("Passive", "textMuted")
  elseif #e.barSlots == 0 then b.chip:Set(e.pet and "Not on pet bar" or "Not on bars", "textMuted")
  else b.chip:Set(nil) end
  b:SetAlpha(e.future and 0.62 or 1)
end

--------------------------------------------------------------------------
-- The view
--------------------------------------------------------------------------

local CHIPS = { { "all", "All" }, { "unbound", "Not on bars" }, { "old", "Old ranks" }, { "upcoming", "Upcoming" },
  { "pet", "Pet" } }

-- the toolbar's right side: search and Passives
function M:BuildFilters(tb)
  local ui = self.ui
  local eb = CreateFrame("EditBox", nil, tb)
  eb:SetSize(180, 26)
  eb:SetPoint("RIGHT", -12, 0)
  eb:SetAutoFocus(false)
  eb:SetFont(Theme:Font("medium"), Theme:TextSize(12), "")
  eb:SetTextColor(Theme:Color("text"))
  eb:SetTextInsets(26, 8, 0, 0)
  eb.bg = eb:CreateTexture(nil, "BACKGROUND")
  eb.bg:SetAllPoints()
  Theme:Paint(eb.bg, function(t) t:SetColorTexture(Theme:Color("raised")) end)
  eb.glass = eb:CreateTexture(nil, "ARTWORK")
  eb.glass:SetSize(12, 12)
  eb.glass:SetPoint("LEFT", 8, 0)
  eb.glass:SetTexture([[Interface\Common\UI-Searchbox-Icon]])
  eb.glass:SetVertexColor(0.6, 0.6, 0.6)
  eb.hint = Theme:CreateFontString(eb, 12, "OVERLAY", nil, "medium")
  eb.hint:SetPoint("LEFT", 26, 0)
  eb.hint:SetTextColor(Theme:Color("textMuted"))
  eb.hint:SetText("Search spells")
  eb:SetScript("OnEscapePressed", function(self) self:SetText(""); self:ClearFocus() end)
  eb:SetScript("OnEnterPressed", eb.ClearFocus)
  eb:SetScript("OnTextChanged", function(self)
    local text = self:GetText() or ""
    self.hint:SetShown(text == "")
    M.query = text
    M.list.offset = 0
    M:Refresh()
  end)
  ui.search = eb

  local pas = CreateFrame("CheckButton", nil, tb)
  pas:SetSize(18, 18)
  pas:SetPoint("RIGHT", eb, "LEFT", -86, 0)
  Kit:DressCheck(pas, 14)
  pas.label = Theme:CreateFontString(tb, 12, "OVERLAY", nil, "medium")
  pas.label:SetPoint("LEFT", pas, "RIGHT", 6, 0)
  pas.label:SetTextColor(Theme:Color("textSecondary"))
  pas.label:SetText("Passives")
  pas:SetScript("OnClick", function(self)
    if M.mod then M.mod.db.passives = self:GetChecked() and true or false end
    M:Refresh()
  end)
  ui.passives = pas
end

function M:Build(frame, book)
  local ui = CreateFrame("Frame", nil, book)
  ui:SetPoint("TOPLEFT", frame, "TOPLEFT", 0, -TITLE_H)
  ui:SetPoint("BOTTOMRIGHT", frame, "BOTTOMRIGHT", 0, 0)
  ui:EnableMouse(true) -- Blizzard's widgets below never get a click
  ui.frame, ui.book = frame, book
  self:Raise()
  self.ui = ui
  ui.bg = ui:CreateTexture(nil, "BACKGROUND", nil, -8)
  ui.bg:SetAllPoints()
  Theme:Paint(ui.bg, function(t)
    local r, g, b = Theme:Color("surface")
    t:SetColorTexture(r, g, b, 1)
  end)
  ns.Look:Ground(ui)

  -- toolbar: chips, passives, search
  local tb = CreateFrame("Frame", nil, ui)
  tb:SetHeight(TOOL_H)
  tb:SetPoint("TOPLEFT"); tb:SetPoint("TOPRIGHT")
  local tbLine = Kit:Divider(tb)
  tbLine:SetPoint("BOTTOMLEFT"); tbLine:SetPoint("BOTTOMRIGHT")
  ui.chips = {}
  local prev
  for _, def in ipairs(CHIPS) do
    local c = CreateFrame("Button", nil, tb)
    c:SetHeight(30)
    c.key, c.label = def[1], def[2]
    c.text = Theme:CreateFontString(c, 12, "OVERLAY", nil, "semibold")
    c.text:SetPoint("CENTER")
    c.line = c:CreateTexture(nil, "OVERLAY")
    c.line:SetHeight(2)
    c.line:SetPoint("BOTTOMLEFT", 8, 0)
    c.line:SetPoint("BOTTOMRIGHT", -8, 0)
    c:SetScript("OnEnter", function(self) self.hover = true; M:PaintChips() end)
    c:SetScript("OnLeave", function(self) self.hover = false; M:PaintChips() end)
    c:SetScript("OnClick", function(self)
      M.filter = self.key
      M.list.offset = 0
      M:Refresh()
    end)
    if prev then c:SetPoint("LEFT", prev, "RIGHT", 2, 0) else c:SetPoint("LEFT", 6, 0) end
    prev = c
    table.insert(ui.chips, c)
  end

  self:BuildFilters(tb)

  -- footer
  local ft = CreateFrame("Frame", nil, ui)
  ft:SetPoint("BOTTOMLEFT"); ft:SetPoint("BOTTOMRIGHT")
  ft:SetHeight(FOOT_H)
  local ftLine = Kit:Divider(ft)
  ftLine:SetPoint("TOPLEFT"); ftLine:SetPoint("TOPRIGHT")
  ui.updateAll = Kit:Button(ft, "Update all bars", "secondary", function()
    ns:SafeCall("Spellbook:updateAll", M.UpdateBars, M, M:AllOld())
  end)
  ui.updateAll:SetPoint("RIGHT", -12, 0)
  ui.updateAll:HookScript("OnEnter", function(b)
    ns.Hint:Show(b, "Update all bars", "Puts the highest rank you know in every action slot that holds an older one.")
  end)
  ui.updateAll:HookScript("OnLeave", function(b) ns.Hint:Hide(b) end)
  ui.summary = Theme:CreateFontString(ft, 12, "OVERLAY", nil, "medium")
  ui.summary:SetPoint("LEFT", 14, 0)
  ui.summary:SetJustifyH("LEFT")
  ui.summary:SetWordWrap(false)
  ui.combat = Theme:CreateFontString(ft, 11, "OVERLAY", nil, "medium")
  ui.combat:SetPoint("RIGHT", ui.updateAll, "LEFT", -12, 0)
  ui.combat:SetTextColor(Theme:Color("warning"))
  ui.combat:SetText("In combat: the list updates after the fight")
  ui.combat:Hide()

  -- the list, full width
  local list = CreateFrame("Frame", nil, ui)
  list:SetPoint("TOPLEFT", tb, "BOTTOMLEFT", 10, -8)
  list:SetPoint("BOTTOMRIGHT", ui, "BOTTOMRIGHT", -10, FOOT_H + 6)
  list:EnableMouseWheel(true)
  list.rows, list.offset = {}, 0
  list:SetScript("OnMouseWheel", function(self, delta)
    self.offset = math.max(0, math.min(self.maxOffset or 0, self.offset - delta * 3))
    M:FillList()
  end)
  list:SetScript("OnSizeChanged", function() M:FillList() end)
  list.thumb = list:CreateTexture(nil, "OVERLAY")
  list.thumb:SetWidth(3)
  Theme:Paint(list.thumb, function(t) t:SetColorTexture(Theme:Color("selected")) end)
  list.empty = Kit:Text(list, "muted")
  list.empty:SetPoint("TOP", 0, -48)
  self.list = list

  ui:SetScript("OnShow", function() ns:SafeCall("Spellbook:show", M.Open, M) end)
  ui:SetScript("OnHide", function() GameTooltip:Hide(); ui.search:ClearFocus() end)
end

-- the highest frame level under a frame (ours left out)
local function topLevel(frame, skip, depth)
  local top = Plain(frame:GetFrameLevel()) or 0
  if depth > 8 then return top end
  for _, child in ipairs({ frame:GetChildren() }) do
    if child ~= skip then top = math.max(top, topLevel(child, skip, depth + 1)) end
  end
  return top
end

-- over everything in Blizzard's book: its spell frames sit far above the
-- window's own level, so a fixed offset left our view underneath. Not in
-- combat: our secure icons make the view's level protected then.
function M:Raise()
  local ui = self.ui
  if not ui or InCombatLockdown() then return end
  ui:SetFrameStrata(ui.frame:GetFrameStrata())
  local top = math.max(topLevel(ui.frame, ui, 0), topLevel(ui.book, ui, 0))
  ui:SetFrameLevel(math.min(top + 20, 9000))
end

function M:Select(e)
  if InCombatLockdown() then return end -- the rows' secure icons can't move now
  self.selected = e and e.key
  self.shown = self:Lines()
  -- the opened ranks line stays in view
  local list = self.list
  local visible = math.floor((Plain(list:GetHeight()) or 0) / LINE)
  for k, l in ipairs(self.shown) do
    if l.ranksOf and visible > 0 and k > list.offset + visible then
      list.offset = k - visible
    end
  end
  self:FillList()
end

function M:PaintChips()
  for _, c in ipairs(self.ui.chips) do
    local on = c.key == self.filter
    local n = self.counts and self.counts[c.key] or 0
    c.text:SetText(c.label .. "  " .. Theme:Escape(c.key == "old" and n > 0 and "warning" or "textMuted") .. n .. "|r")
    c.text:SetTextColor(Theme:Color((on or c.hover) and "text" or "textSecondary"))
    c:SetWidth((Plain(c.text:GetStringWidth()) or 60) + 24)
    c.line:SetColorTexture(Theme:Color("primary"))
    c.line:SetShown(on)
    -- Upcoming only where the client lists spells to come
    if c.key == "upcoming" then c:SetShown(n > 0 or on) end
    -- Pet only with a pet out that has spells
    if c.key == "pet" then c:SetShown(n > 0 or on) end
  end
end

function M:FillList()
  local list = self.list
  if not (list and self.shown) then return end
  if InCombatLockdown() then self.dirty = true; self:ShowCombat() return end
  local h = Plain(list:GetHeight()) or 0
  local w = Plain(list:GetWidth()) or 0
  if h < LINE then return end
  local visible = math.floor(h / LINE)
  list.lines = visible
  list.maxOffset = math.max(0, #self.shown - visible)
  list.offset = math.min(list.offset or 0, list.maxOffset)
  for k = 1, visible do
    local row = list.rows[k]
    if not row then
      row = self:Row(list)
      list.rows[k] = row
    end
    row:ClearAllPoints()
    row:SetPoint("TOPLEFT", list, "TOPLEFT", 0, -(k - 1) * LINE)
    row:SetWidth(w - 8)
    local line = self.shown[list.offset + k]
    if line then self:SetRow(row, line) else row.entry, row.isHeader = nil, nil; row.head:Hide(); row:Hide() end
  end
  for k = visible + 1, #list.rows do local r = list.rows[k]; r.entry, r.isHeader = nil, nil; r.head:Hide(); r:Hide() end
  if list.maxOffset > 0 then
    local size = math.max(16, h * visible / #self.shown)
    list.thumb:ClearAllPoints()
    list.thumb:SetPoint("TOPRIGHT", list, "TOPRIGHT", 0, -(h - size) * (list.offset / list.maxOffset))
    list.thumb:SetHeight(size)
    list.thumb:Show()
  else
    list.thumb:Hide()
  end
  local empty = ""
  if #self.shown == 0 then
    if self.query ~= "" then empty = "No spell matches \"" .. self.query .. "\""
    elseif self.filter == "unbound" then empty = "Every spell you can cast is on your bars"
    elseif self.filter == "old" then empty = "Your bars have the highest ranks"
    else empty = "Nothing here" end
  end
  list.empty:SetText(empty)
end

function M:ShowCombat()
  if self.ui then self.ui.combat:SetShown(InCombatLockdown() and self.dirty and true or false) end
end

-- the summary line and the footer button
function M:FillFooter()
  local ui = self.ui
  local c = self.counts or {}
  local parts = { (c.all or 0) .. " spells" }
  if (c.unbound or 0) > 0 then parts[#parts + 1] = c.unbound .. " not on your bars" end
  if (c.old or 0) > 0 then parts[#parts + 1] = Theme:Escape("warning") .. c.old .. " with an old rank on your bars|r" end
  ui.summary:SetText(table.concat(parts, " · "))
  ui.updateAll:SetShown((c.old or 0) > 0)
end

function M:Refresh()
  if not self.ui then return end
  if InCombatLockdown() then self.dirty = true; self:ShowCombat() return end
  self.dirty = nil
  self:ShowCombat()
  self.ui.passives:SetChecked(showPassives())
  self.shown = self:Lines()
  -- the pet went away while its tab was open: back to All
  if self.filter == "pet" and self.counts.pet == 0 then
    self.filter = "all"
    self.list.offset = 0
    self.shown = self:Lines()
  end
  -- the open spell stays open while it is still listed
  local still
  for _, l in ipairs(self.shown) do if l.entry and l.entry.key == self.selected then still = true end end
  if not still then self.selected = nil end
  self:PaintChips()
  self:FillFooter()
  self:FillList()
end

function M:Open()
  if self.cover and not self.cover.stock then self.cover:Lay() end -- what its pages made since
  self:Raise()
  if InCombatLockdown() then
    -- the rows already on screen still cast; the rest after the fight
    if not self.lines then self.dirty = true end
    self:ShowCombat()
    return
  end
  self:Scan()
  self:Refresh()
end

--------------------------------------------------------------------------
-- Building on Blizzard's window
--------------------------------------------------------------------------

local function dressWindow(f)
  Skin:Window(f, { titleHeight = TITLE_H })
  local panel = f.skinPanel
  if panel then
    -- window tabs (Talents / Spellbook) hang under the window on clients
    -- that have them: the panel reaches down to hold them
    local line = Kit:Divider(panel)
    line:SetPoint("TOPLEFT", f, "BOTTOMLEFT", 0, 0)
    line:SetPoint("TOPRIGHT", f, "BOTTOMRIGHT", 0, 0)
    local function fit()
      local shown = 0
      local system = f.TabSystem
      if system and system:IsShown() then
        for _, tab in ipairs(system.tabs or {}) do if tab:IsShown() then shown = shown + 1 end end
      end
      local tabs = shown > 1
      panel:SetPoint("BOTTOMRIGHT", f, "BOTTOMRIGHT", 0, tabs and -TABS_H or 0)
      line:SetShown(tabs)
    end
    f:HookScript("OnShow", function() ns:SafeCall("Spellbook:fit", fit) end)
    fit()
  end
  -- one size: Blizzard's maximize / minimize control goes (alpha, not Hide:
  -- Blizzard shows it again on every open)
  local mm = f.MaximizeMinimizeButton or f.MaximizeMinimizeFrame
  if mm then
    mm:SetAlpha(0)
    for _, key in ipairs({ "MaximizeButton", "MinimizeButton" }) do
      if mm[key] then mm[key]:EnableMouse(false) end
    end
    if mm.EnableMouse then mm:EnableMouse(false) end
  end
end

-- the book's own art (page backgrounds, header bar, bookmark) showed in the
-- title row above our view, and its pages reach past our narrower window
-- where they'd still catch the mouse: everything in it but our view is
-- hidden, and kept hidden when Blizzard shows it again
local function hideAway(child)
  if InCombatLockdown() and child:IsProtected() then return end
  child:Hide()
end

function M:HidePage(child)
  child:SetAlpha(0)
  hideAway(child)
  child:HookScript("OnShow", hideAway)
end

-- The switch in the title row (Core/Cover.lua). The title row stays ours either way: the
-- talents share the window. Blizzard's pages are never hidden then, only unseen and without
-- the mouse: shown by our code they would be tainted and their spells blocked.
function M:Switched(stock)
  local ui, c = self.ui, self.cover
  local f, mm = ui.frame, ui.frame.MaximizeMinimizeButton
  ui:SetShown(not stock)
  if stock then c:Lift() else c:Lay() end
  -- its maximize control is back beside the cross with its book
  mm:SetAlpha(stock and 1 or 0)
  mm.MaximizeButton:EnableMouse(stock)
  mm.MinimizeButton:EnableMouse(stock)
  c.swap:SetPoint("RIGHT", f.CloseButton, "LEFT", stock and -28 or -2, 0)
  c.swap.title = stock and "Shards spellbook" or "Blizzard's spellbook"
  if stock then
    self.fitting = true
    f:UpdateSize()
    self.fitting = nil
  else
    self.fitSince = nil
    self:Fit()
  end
end

function M:BuildSwitch(f, book)
  local c = ns.Cover:New({ frame = f, root = book, ui = self.ui, apply = function(stock) M:Switched(stock) end })
  self.cover = c
  c.swap = c:Icon(book, nil, function() c:SetStock(not c.stock) end)
  c.swap:SetFrameLevel(f.CloseButton:GetFrameLevel())
  c.own[c.swap] = true
  c:SetStock(false)
  book:HookScript("OnShow", function() C_Timer.After(0, function() c:Lay() end) end)
end

local function stripBook(book, ui)
  Skin:Strip(book)
  for _, child in ipairs({ book:GetChildren() }) do
    if child ~= ui then M:HidePage(child) end
  end
end

-- the width while the Spellbook tab shows; Blizzard sets its own on open,
-- on tab changes and on maximize: ours is put back after it
function M:Width()
  return (self.mod and self.mod.db and self.mod.db.width) or 640
end

function M:Fit()
  local ui = self.ui
  if not ui or self.fitting or (self.cover and self.cover.stock) then return end
  local f, book = ui.frame, ui.book
  if not (f:IsShown() and book:IsShown()) then return end
  local w = self:Width()
  if math.abs((Plain(f:GetWidth()) or w) - w) < 0.5 then return end
  if InCombatLockdown() then
    ns:RunAfterCombat(function() ns:SafeCall("Spellbook:fit", M.Fit, M) end)
    return
  end
  -- Blizzard may insist on its own width (it sizes the window to its tabs'
  -- text, longer in some languages): each of us undoing the other every frame
  -- makes the window flicker. A few tries per open, then its width stays.
  local now = GetTime()
  if not self.fitSince or now - self.fitSince > 1 then self.fitSince, self.fitTries = now, 0 end
  self.fitTries = self.fitTries + 1
  if self.fitTries > 3 then
    self.fitNote = ("gave up: Blizzard keeps the width at %d (ours %d)"):format(Plain(f:GetWidth()) or 0, w)
    return
  end
  self.fitting = true
  f:SetWidth(w)
  self.fitting = nil
end

-- put back at once, in the same frame Blizzard changed it (a frame later
-- showed its width for one frame: a flash on every open)
local function hookFit(f, book)
  local function now() if not M.fitting then ns:SafeCall("Spellbook:fit", M.Fit, M) end end
  local function later() C_Timer.After(0, function() ns:SafeCall("Spellbook:fit", M.Fit, M) end) end
  local function opened() M.fitSince = nil; now(); later() end -- a new open: tries again
  hooksecurefunc(f, "SetWidth", now)
  hooksecurefunc(f, "SetSize", now)
  f:HookScript("OnShow", opened)
  book:HookScript("OnShow", opened)
  -- the talents share this window, and Blizzard sizes it for a tab only when
  -- it is minimized or maximized: talents opened from a maximized spellbook
  -- kept our narrow width (the tree cut off). Its own size back for any
  -- other tab.
  local function restore()
    if book:IsShown() or not f.UpdateSize then return end
    if InCombatLockdown() and f:IsProtected() then
      ns:RunAfterCombat(function() ns:SafeCall("Spellbook:restore", restore) end)
      return
    end
    M.fitting = true
    f:UpdateSize()
    M.fitting = nil
  end
  if EventRegistry then
    EventRegistry:RegisterCallback("PlayerSpellsFrame.TabSet", function()
      ns:SafeCall("Spellbook:restore", restore)
    end, M)
  end
  f:HookScript("OnShow", function() ns:SafeCall("Spellbook:restore", restore) end)
end

function M:BuildSkin()
  local f = _G.PlayerSpellsFrame
  local book = f and f.SpellBookFrame
  if not book then -- not loaded yet: retried
    M.buildState = f and "window has no SpellBookFrame" or "no PlayerSpellsFrame"
    return false
  end
  if M.ui then return end
  -- secure icons can't be set up in combat: after the fight
  if InCombatLockdown() then
    M.buildState = "waiting for combat to end"
    ns:RunAfterCombat(function() ns:SafeCall("Spellbook:build", M.BuildSkin, M) end)
    return
  end
  M.buildState = "building"
  dressWindow(f)
  -- in the window row (docs/WINDOWS.md): one size, its place beside the
  -- NPC window, whatever slot Blizzard's panel manager gives it
  Skin:InRow(f, "menu")
  -- No SetUIPanelAttribute on this window (we used to make it "left,
  -- pushable" so it stayed beside a vendor). Blizzard's HideUIPanel reads the
  -- "area" attribute, so a value we wrote taints every close of the window:
  -- its OnHide (MultiActionBar_HideAllGrids) then shows / hides action
  -- buttons tainted, blocked on every bar in combat. Blizzard's own areas
  -- stay ("centerOrLeft", auto-minimized beside other panels).
  M:Build(f, book)
  if ns.Cover:Enabled() then M:BuildSwitch(f, book) else stripBook(book, M.ui) end
  hookFit(f, book)
  M:Fit()

  local ev = CreateFrame("Frame")
  -- page and stance changes too: the gamepad bar's layers (stance bar...) change what is "on the bar"
  for _, e in ipairs({ "SPELLS_CHANGED", "LEARNED_SPELL_IN_SKILL_LINE", "PLAYER_LEVEL_UP", "ACTIONBAR_SLOT_CHANGED",
    "ACTIONBAR_PAGE_CHANGED", "UPDATE_SHAPESHIFT_FORM", "UPDATE_BONUS_ACTIONBAR",
    "PET_BAR_UPDATE", "UNIT_PET", "PLAYER_REGEN_ENABLED", "PLAYER_REGEN_DISABLED" }) do
    pcall(ev.RegisterEvent, ev, e)
  end
  local pending
  ev:SetScript("OnEvent", function(_, e)
    if e == "PLAYER_REGEN_DISABLED" then return M:ShowCombat() end
    if not (M.ui and M.ui:IsVisible()) then return end
    if e == "PLAYER_REGEN_ENABLED" then
      if M.dirty then ns:SafeCall("Spellbook:open", M.Open, M) end
      return
    end
    -- one rescan for a burst (a bar swap fires one event per slot)
    if pending then return end
    pending = true
    C_Timer.After(0.2, function()
      pending = nil
      if M.ui:IsVisible() then ns:SafeCall("Spellbook:open", M.Open, M) end
    end)
  end)
  M.buildState = "built"
  if M.ui:IsVisible() then M:Open() end
end

-- /shards spellbook: what this client offers, and what the view sees
function M:Report()
  local function has(t, k) return (t and t[k]) and "yes" or "no" end
  -- printed, and kept in the saved variables (global.spellbookReport) to read after /reload
  local saved = {}
  if ns.db then ns.db.global.spellbookReport = saved end
  local function say(text) saved[#saved + 1] = text; ns:Print(text) end
  local loaded = C_AddOns and C_AddOns.IsAddOnLoaded and C_AddOns.IsAddOnLoaded("Blizzard_PlayerSpells")
  say(("locale %s · Blizzard_PlayerSpells loaded=%s · skin enabled=%s done=%s · build: %s")
    :format(tostring(GetLocale and GetLocale()), tostring(loaded), tostring(Skin:Enabled("spellbook")),
      tostring(Skin.done and Skin.done.spellbook), tostring(self.buildState or "never ran")))
  say(("width: window %d, ours %d · fit %s")
    :format(self.ui and Plain(self.ui.frame:GetWidth()) or 0, self:Width(), self.fitNote or "ok"))
  say(("C_SpellBook: PickupSpellBookItem=%s GetSpellBookItemLevelLearned=%s HasPetSpells=%s · FutureSpell type=%s")
    :format(has(C_SpellBook, "PickupSpellBookItem"), has(C_SpellBook, "GetSpellBookItemLevelLearned"),
      has(C_SpellBook, "HasPetSpells"), tostring(TYPES.FutureSpell ~= nil)))
  say(("pet book: bank=%s items=%s"):format(tostring(PET_BANK), tostring(call(SB("HasPetSpells")))))
  say(("C_Spell: PickupSpell=%s GetSpellDescription=%s GetSpellLink=%s · PlayerSpellsFrame=%s SpellBookFrame=%s")
    :format(has(C_Spell, "PickupSpell"), has(C_Spell, "GetSpellDescription"), has(C_Spell, "GetSpellLink"),
      tostring(_G.PlayerSpellsFrame ~= nil), tostring(_G.PlayerSpellsFrame and _G.PlayerSpellsFrame.SpellBookFrame ~= nil)))
  if not self.lines then self:Scan() end
  local n, future, passive, ranks = 0, 0, 0, 0
  for _, line in ipairs(self.lines or {}) do
    for _, e in ipairs(line.entries) do
      n = n + 1
      if e.future then future = future + 1 end
      if e.passive then passive = passive + 1 end
      ranks = ranks + #e.ranks
    end
  end
  self:Lines()
  local c = self.counts
  say(("%d lines · %d spells (%d ranks) · %d passive · %d upcoming · not on bars %d · old ranks %d · built=%s")
    :format(#(self.lines or {}), n, ranks, passive, future, c.unbound, c.old, tostring(self.ui ~= nil)))
  -- where the view sits against Blizzard's window (open the spellbook first)
  local ui = self.ui
  if ui then
    local f, book = ui.frame, ui.book
    local w, h = ui:GetSize()
    say(("view shown=%s visible=%s %s/%d %dx%d · window visible=%s %s/%d · book visible=%s %d · top in book %d")
      :format(tostring(ui:IsShown()), tostring(ui:IsVisible()), ui:GetFrameStrata(), ui:GetFrameLevel(),
        Plain(w) or 0, Plain(h) or 0, tostring(f:IsVisible()), f:GetFrameStrata(), f:GetFrameLevel(),
        tostring(book:IsVisible()), book:GetFrameLevel(), math.max(topLevel(f, ui, 0), topLevel(book, ui, 0))))
  end
end

--------------------------------------------------------------------------
-- The module
--------------------------------------------------------------------------

local Spellbook = ns:NewModule("Spellbook", {
  settings = {
    { section = "List", pad = "follow" },
    { key = "passives", type = "toggle", label = "Show passives", default = true,
      desc = "Passive spells (Dodge, racials, weapon skills) listed after the ones you cast, in a muted colour. Also the Passives box in the window." },

    { section = "Window" },
    { key = "width", type = "range", label = "Width", preset = true,
      desc = "Width of the spellbook window. The game's own maximize button is gone: the book always opens at this width. The default comes from the layout preset.",
      min = 560, max = 1000, step = 20, unit = "px" },
  },
  presets = {
    desktop = { width = 640 },
    handheld = { width = 600 },
  },
})

Spellbook.View = M -- (SpellbookPad.lua)

function Spellbook:OnEnable()
  M.mod = self
  ns.SpellbookView = M -- /shards spellbook
  Skin:Register("spellbook", "Spellbook (our list)", function() return M:BuildSkin() end, "Blizzard_PlayerSpells")
end

function Spellbook:OnSettingChanged(key)
  if key == "passives" and M.ui and M.ui:IsVisible() then M:Refresh() end
  if key == "width" then M:Fit() end
end
