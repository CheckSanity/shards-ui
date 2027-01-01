local ns = Shards -- the core's namespace (this file is part of a load-on-demand pack)

-- Trainer: the class and profession trainer (Blizzard_TrainerUI) on the kit,
-- with our own list in place of Blizzard's 11 rows (prototype canvas
-- "Shards trainer window"). Blizzard's frame stays (it is the UI panel the
-- game opens and closes, Escape included); its art and widgets are made
-- invisible and our content sits on top:
--
--   title row     the trainer's name, close
--   skill bar     profession trainers: your rank / max and tier
--   toolbar       Available · Upcoming · Known (with counts), search
--   list          two columns of rows (headers span both):
--                 icon, name + rank, a chip (why it's locked), cost
--                 (red when you can't afford it); Upcoming grouped by the
--                 level or skill rank that unlocks it, with each group's cost
--   detail pane   the selected service: cost, requirements (green / red),
--                 description; recipes: what it makes and its reagents as
--                 cards (have / need; they scroll), item tooltips on hover
--   footer        "N to learn · total · you have", Train all (what you can
--                 afford, lowest level first), Train
--
-- The hunter's pet training uses this window too (see isPet below): costs
-- are training points and Train goes through Blizzard's own button.
--
-- Training stays the game's own call (BuyTrainerService). Blizzard's type
-- filters are switched on while the window is open (we filter ourselves)
-- and put back when it closes. With a gamepad: TrainerPad.lua.

local Theme, Kit, Skin = ns.Theme, ns.Kit, ns.Skin
local Plain = ns.Compat.Plain

local SIZE = {
  desktop = { 850, 560 }, -- list 520 (two columns), detail the rest
  handheld = { 800, 520 },
}

local TITLE_H, SKILL_H, TOOL_H, FOOT_H = 32, 40, 44, 48
local LIST_W, COL_GAP = 520, 6 -- the list: two columns of rows
local LINE = 36 -- one list slot: a 34 px row + 2 px gap (headers use a slot too)
local QUESTION = [[Interface\Icons\INV_Misc_QuestionMark]]
local TIERS = { [75] = "Apprentice", [150] = "Journeyman", [225] = "Expert", [300] = "Artisan" }

-- The module: on = this trainer window (turning it off needs a reload:
-- the skin's hooks can't be taken back). Nothing to set.
local M = ns:NewModule("Trainer", {})
M.filter, M.query = "available", ""

--------------------------------------------------------------------------
-- Data
--------------------------------------------------------------------------

local function call(fn, ...)
  if type(fn) ~= "function" then return end
  local ok, a, b, c, d = pcall(fn, ...)
  if ok then return a, b, c, d end
end

-- Pet training: on this client the hunter's Beast Training opens this same
-- trainer window (C_Trainer.GetTrainerType() == Pet). First the hunter buys
-- an ability from a pet trainer NPC (gold, the player's level); then teaches
-- it to the pet here, where a service's cost is the pet's training points and
-- its level requirement is the pet's level. BuyTrainerService is protected in
-- this mode: only Blizzard's own Train button may call it (M:TrainButton).
local function isPet()
  local T = Enum and Enum.TrainerType
  if not (T and T.Pet and C_Trainer and C_Trainer.GetTrainerType) then return false end
  return call(C_Trainer.GetTrainerType) == T.Pet
end

-- what services are paid with: gold, or the pet's unspent training points.
-- These can be below zero: a freshly tamed pet hasn't earned any yet (they
-- grow with loyalty) while its abilities already cost some. The game then
-- teaches nothing, not even a 0 TP rank, so the balance stays as it is
-- (showing 0 made free abilities look trainable while Train stayed off).
local function petPoints()
  if not (C_PetInfo and C_PetInfo.GetPetTrainingPoints) then return 0 end
  local total, used = call(C_PetInfo.GetPetTrainingPoints)
  return (Plain(total) or 0) - (Plain(used) or 0)
end
local function money()
  if isPet() then return petPoints() end
  return Plain(GetMoney()) or 0
end
-- level requirements: the pet's level when teaching the pet
local function playerLevel() return Plain(UnitLevel(isPet() and "pet" or "player")) or 0 end
-- a cost as text: gold, or training points
local function price(cost, size)
  if isPet() then return (Plain(cost) or 0) .. " TP" end
  return Kit:Money(cost, size)
end

-- the player's rank in a skill line (professions): rank, max
local function skillRank(name)
  if not name then return end
  for i = 1, C_SkillInfo.GetNumSkillLines() do
    local s = C_SkillInfo.GetSkillLineInfo(i)
    if s and s.name == name and not s.isHeader then return Plain(s.rank), Plain(s.maxRank) end
  end
end

-- a service by name, rank and level (indexes shift when the list changes)
local function keyOf(s) return (s.name or "") .. "\001" .. (s.rank or "") .. "\001" .. (s.level or 0) end

-- a service's name, rank and kind (available / unavailable / used). The kind is
-- found by value, not position, and in any letter case: clients differ in what
-- GetTrainerServiceInfo returns around it
local KINDS = { available = true, unavailable = true, used = true }

local function pack(ok, ...) return ok, select("#", ...), { ... } end

local function serviceInfo(i)
  if type(GetTrainerServiceInfo) ~= "function" then return end
  local ok, n, r = pack(pcall(GetTrainerServiceInfo, i))
  if not ok then return end
  local name, rank = r[1], r[2]
  for j = 1, n do
    local v = r[j]
    if type(v) == "string" and KINDS[v:lower()] then
      if j <= 2 then rank = nil end
      if j == 1 then name = nil end
      return name, rank, v:lower()
    end
  end
  return name, rank, nil
end

M.serviceInfo, M.keyOf, M.isPet, M.money = serviceInfo, keyOf, isPet, money

local rankOf -- a service's rank from its tooltip (below)

-- every service: status available / upcoming / known,
-- and for upcoming ones the reason (chip) and its sort value
function M:Collect()
  local list, level = {}, playerLevel()
  local profSkill
  self.guessed = false
  for i = 1, (call(GetNumTrainerServices) or 0) do
    local name, rank, kind = serviceInfo(i)
    if type(rank) ~= "string" then rank = nil end
    -- no kind word at all: work it out (known spells can't be told apart)
    if name and not kind then
      self.guessed = true -- M:Refresh asks again shortly
      kind =(Plain(call(GetTrainerServiceLevelReq, i)) or 0) > playerLevel() and "unavailable" or "available"
    end
    if name and kind then
      local s = { index = i, name = name, rank = (rank and rank ~= "") and rank or nil, kind = kind }
      s.icon = call(GetTrainerServiceIcon, i)
      s.cost = Plain(call(GetTrainerServiceCost, i)) or 0
      s.level = Plain(call(GetTrainerServiceLevelReq, i)) or 0
      local skill, skillReq, hasSkill = call(GetTrainerServiceSkillReq, i)
      if skill and skill ~= "" then
        s.skill, s.skillReq, s.hasSkill = skill, Plain(skillReq) or 0, hasSkill and true or false
        profSkill = profSkill or skill
      end
      s.abilities = {}
      for j = 1, (call(GetTrainerServiceNumAbilityReq, i) or 0) do
        local ability, has = call(GetTrainerServiceAbilityReq, i, j)
        if ability then table.insert(s.abilities, { name = ability, has = has and true or false }) end
      end
      if kind == "used" then s.status = "known"
      elseif kind == "available" then s.status = "available"
      else
        s.status = "upcoming"
        local missing
        for _, a in ipairs(s.abilities) do if not a.has then missing = a.name break end end
        if s.level > level then s.chip, s.sort = (isPet() and "Pet level " or "Level ") .. s.level, s.level
        elseif s.skill and not s.hasSkill then s.chip, s.sort = s.skill .. " " .. s.skillReq, 1000 + s.skillReq
        elseif missing then s.chip, s.sort = "Needs " .. missing, 5000
        else s.chip, s.sort = "Locked", 9000 end
      end
      table.insert(list, s)
    end
  end
  -- ranks: this client leaves GetTrainerServiceInfo's rank empty; the
  -- tooltip has it ("Rank 3"), else count the same name's ranks by level
  local byName = {}
  for _, s in ipairs(list) do
    if not s.rank then s.rank = rankOf(s) end
    byName[s.name] = byName[s.name] or {}
    table.insert(byName[s.name], s)
  end
  for _, same in pairs(byName) do
    if #same > 1 then
      table.sort(same, function(a, b) if a.level ~= b.level then return a.level < b.level end return a.index < b.index end)
      for n, s in ipairs(same) do s.rank = s.rank or ("Rank " .. n) end
    end
  end
  self.services = list
  -- a profession trainer: the skill bar
  self.profession = nil
  local isTrade = call(IsTradeskillTrainer)
  if isTrade or (profSkill and skillRank(profSkill)) then
    local r, max = skillRank(profSkill)
    if r then self.profession = { name = profSkill, rank = r, max = max or r } end
  end
end

-- reagents from the service's tooltip ("Reagents: Bolt of Woolen Cloth (2),
-- Fine Thread"): { { name, need }, ... } or nil
local scanTip
local function tooltipLines(i)
  local lines = {}
  if C_TooltipInfo and C_TooltipInfo.GetTrainerService then
    local ok, data = pcall(C_TooltipInfo.GetTrainerService, i)
    if ok and type(data) == "table" and type(data.lines) == "table" then
      for _, line in ipairs(data.lines) do
        if type(line.leftText) == "string" and not ns.Compat.IsSecret(line.leftText) then table.insert(lines, line.leftText) end
      end
      return lines
    end
  end
  if not scanTip then scanTip = CreateFrame("GameTooltip", nil, UIParent, "GameTooltipTemplate") end
  scanTip:SetOwner(UIParent, "ANCHOR_NONE")
  scanTip:ClearLines()
  if not pcall(scanTip.SetTrainerService, scanTip, i) then return lines end
  for _, r in ipairs({ scanTip:GetRegions() }) do
    if r.GetObjectType and r:GetObjectType() == "FontString" then
      local t = r:GetText()
      if t and not ns.Compat.IsSecret(t) then table.insert(lines, t) end
    end
  end
  scanTip:Hide()
  return lines
end

-- the rank: the tooltip's top-right text ("Rank 3"), a short text ending in
-- a number. Cached by name, level and cost (the same for every index shift)
local rankCache = {}
rankOf = function(s)
  local key = s.name .. "\001" .. s.level .. "\001" .. s.cost
  local v = rankCache[key]
  if v == nil then
    v = false
    local function check(t)
      if type(t) == "string" and not ns.Compat.IsSecret(t) and t ~= s.name and #t <= 16 and t:match("^%D+%d+$") then
        return t
      end
    end
    if C_TooltipInfo and C_TooltipInfo.GetTrainerService then
      local ok, data = pcall(C_TooltipInfo.GetTrainerService, s.index)
      local first = ok and type(data) == "table" and type(data.lines) == "table" and data.lines[1]
      v = first and check(first.rightText) or false
    else
      if not scanTip then scanTip = CreateFrame("GameTooltip", nil, UIParent, "GameTooltipTemplate") end
      scanTip:SetOwner(UIParent, "ANCHOR_NONE")
      scanTip:ClearLines()
      if pcall(scanTip.SetTrainerService, scanTip, s.index) then
        for _, r in ipairs({ scanTip:GetRegions() }) do
          if r.GetObjectType and r:GetObjectType() == "FontString" and r:IsShown() then
            local t = check(r:GetText())
            if t then v = t break end
          end
        end
      end
      scanTip:Hide()
    end
    rankCache[key] = v
  end
  return v or nil
end

local REAGENTS = ((SPELL_REAGENTS or "Reagents: "):gsub("|n", ""):gsub("%%s", ""):match("^%s*(.-)%s*$"))

local function parseReagents(text)
  if not text then return end
  text = text:gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", ""):gsub("|n", " ")
  local at = text:find(REAGENTS, 1, true)
  if not at then return end
  local rest = text:sub(at + #REAGENTS)
  local out = {}
  for part in rest:gmatch("[^,\n]+") do
    part = part:match("^%s*(.-)%s*$")
    local name, n = part:match("^(.-)%s*%((%d+)%)$")
    if not name then name, n = part, 1 end
    if name ~= "" then table.insert(out, { name = name, need = tonumber(n) or 1 }) end
  end
  return #out > 0 and out or nil
end

function M:Reagents(s)
  if s.reagents ~= nil then return s.reagents or nil end
  local found = parseReagents(call(GetTrainerServiceDescription, s.index))
  if not found then
    for _, line in ipairs(tooltipLines(s.index)) do
      found = parseReagents(line)
      if found then break end
    end
  end
  s.reagents = found or false
  return found
end

local getInfo = C_Item.GetItemInfo

-- an item by name or link: link, icon, quality, kind (cached items only)
local function itemInfo(what)
  if not what then return end
  local name, link, quality, _, _, kind, subKind, _, equipLoc, icon = getInfo(what)
  if not name then return end
  local slot = equipLoc and equipLoc ~= "" and _G[equipLoc]
  return link, icon, quality, slot or subKind or kind, name
end

-- the recipe a service teaches: the tooltip's id when it is one, else by name
-- among the profession's recipes (there once the profession has been opened)
local function schematicOf(s)
  local function read(id)
    local r = type(id) == "number" and not ns.Compat.IsSecret(id) and call(C_TradeSkillUI.GetRecipeSchematic, id, false)
    return r and r.name == s.name and #(r.reagentSlotSchematics or {}) > 0 and r or nil
  end
  local data = call(C_TooltipInfo.GetTrainerService, s.index)
  local found = data and read(data.id)
  if found then return found end
  for _, id in ipairs(call(C_TradeSkillUI.GetAllRecipeIDs) or {}) do
    local info = call(C_TradeSkillUI.GetRecipeInfo, id)
    if info and info.name == s.name then
      found = read(id)
      if found then return found end
    end
  end
end

-- the trainer gives reagents by name only, and the game knows a name only once
-- the item is loaded: asking for it by id loads it, GET_ITEM_INFO_RECEIVED then
-- draws the pane again. Once per service and opening of the window
local asked = {}
local function loadReagents(s)
  local key = keyOf(s)
  if asked[key] then return end
  asked[key] = true
  local r = schematicOf(s)
  for _, slot in ipairs(r and r.reagentSlotSchematics or {}) do
    for _, item in ipairs(slot.reagents or {}) do
      if item.itemID then getInfo(item.itemID) end
    end
  end
end

local function itemCount(what)
  if not what then return 0 end
  local n = call(C_Item.GetItemCount, what, true)
  return Plain(n) or 0
end

--------------------------------------------------------------------------
-- Pieces
--------------------------------------------------------------------------

local function paintRowBg(b)
  local key = (b.selected or b.hover) and "rowHover" or "row"
  b.bg:SetColorTexture(Theme:Color(key))
  if b.bar then
    b.bar:SetColorTexture(Theme:Color("focus"))
    b.bar:SetShown(b.selected and true or false)
  end
end

-- a small dark tag (row chips)
local function makeChip(parent)
  local c = CreateFrame("Frame", nil, parent)
  c:SetHeight(18)
  c.bg = c:CreateTexture(nil, "BACKGROUND", nil, 2)
  c.bg:SetAllPoints()
  Theme:Paint(c.bg, function(t) t:SetColorTexture(Theme:Color("raisedHover")) end)
  c.text = Theme:CreateFontString(c, 10, "OVERLAY", nil, "semibold")
  c.text:SetPoint("CENTER")
  function c:Set(text, colorKey)
    if not text then self:SetWidth(1); self:Hide(); return end -- the name takes the room
    self.text:SetText(text)
    self.text:SetTextColor(Theme:Color(colorKey or "textSecondary"))
    self:SetWidth((Plain(self.text:GetStringWidth()) or 30) + 12)
    self:Show()
  end
  c:Hide()
  return c
end

function M:RowEnter(row)
  if not row.service then return end
  row.hover = true; paintRowBg(row)
  -- the game's tooltip beside the window, clear of the detail pane
  GameTooltip:SetOwner(row, "ANCHOR_NONE")
  GameTooltip:SetPoint("TOPLEFT", self.ui, "TOPRIGHT", 8, 0)
  if pcall(GameTooltip.SetTrainerService, GameTooltip, row.service.index) then GameTooltip:Show() else GameTooltip:Hide() end
end

function M:RowLeave(row)
  row.hover = false; paintRowBg(row)
  GameTooltip:Hide()
end

-- left: select; right: train it (like the merchant's right-click buy).
-- Teaching the pet, right-click only selects: that purchase must go
-- through Train (our own call is blocked there)
function M:RowClick(row, button)
  local s = row.service
  if not s then return end
  self.selected = keyOf(s)
  if button == "RightButton" and not isPet() then ns:SafeCall("Trainer:train", self.Train, self, s) end
  self:Refresh()
end

function M:Row(parent)
  local b = CreateFrame("Button", nil, parent)
  b:SetHeight(LINE - 2)
  b:RegisterForClicks("LeftButtonUp", "RightButtonUp")
  b.bg = b:CreateTexture(nil, "BACKGROUND")
  b.bg:SetAllPoints()
  b.bar = b:CreateTexture(nil, "ARTWORK")
  b.bar:SetWidth(2)
  b.bar:SetPoint("TOPLEFT")
  b.bar:SetPoint("BOTTOMLEFT")
  b.slot = Kit:ItemSlot(b, 26)
  b.slot:SetPoint("LEFT", 5, 0)
  b.cost = Theme:CreateFontString(b, 11, "OVERLAY", nil, "semibold")
  b.cost:SetPoint("RIGHT", -8, 0)
  b.cost:SetJustifyH("RIGHT")
  b.chip = makeChip(b)
  b.chip:SetPoint("RIGHT", b.cost, "LEFT", -8, 0)
  b.name = Theme:CreateFontString(b, 12, "OVERLAY", nil, "semibold")
  b.name:SetPoint("LEFT", b.slot, "RIGHT", 8, 0)
  b.name:SetPoint("RIGHT", b.chip, "LEFT", -6, 0)
  b.name:SetJustifyH("LEFT")
  b.name:SetWordWrap(false)
  -- a header uses the same slot, on a plain frame of its own (not a button:
  -- neither the mouse nor the pad stops on it): caps label bottom-left, meta
  -- bottom-right. The row button hides while it stands there.
  b.head = CreateFrame("Frame", nil, parent)
  b.head:SetAllPoints(b)
  b.head:Hide()
  b.header = Theme:CreateFontString(b.head, 11, "OVERLAY", nil, "semibold")
  b.header:SetPoint("BOTTOMLEFT", 4, 5)
  b.meta = Theme:CreateFontString(b.head, 11, "OVERLAY", nil, "medium")
  b.meta:SetPoint("BOTTOMRIGHT", -4, 5)
  b:HookScript("OnHide", function(self) if not self.isHeader then self.head:Hide() end end)
  Theme:Paint(b, paintRowBg)
  b:SetScript("OnEnter", function(self) M:RowEnter(self) end)
  b:SetScript("OnLeave", function(self) M:RowLeave(self) end)
  b:SetScript("OnClick", function(self, button) M:RowClick(self, button) end)
  return b
end

function M:SetRow(b, line)
  local s = line.service
  b.service = s
  if not s then
    -- a group header: its own plain frame in the slot; the row button hides
    -- (nothing to focus or click)
    b.isHeader = true
    b:Hide()
    b.header:SetText(line.label:upper())
    b.header:SetTextColor(Theme:Color("textSecondary"))
    b.meta:SetText(line.meta or "")
    b.meta:SetTextColor(Theme:Color("textMuted"))
    b.head:Show()
    return
  end
  b.isHeader = nil
  b.head:Hide()
  b:SetShown(true)
  b:EnableMouse(true)
  b.bg:Show(); b.slot:Show(); b.name:Show(); b.cost:Show()
  b.selected = keyOf(s) == self.selected
  paintRowBg(b)
  b.slot:SetItem(s.icon or QUESTION)
  local dim = s.status ~= "available"
  b.slot.icon:SetDesaturated(dim)
  local rank = s.rank and (" " .. Theme:Escape("textMuted") .. s.rank .. "|r") or ""
  b.name:SetText(s.name .. rank)
  b.name:SetTextColor(Theme:Color(s.status == "known" and "textSecondary" or "text"))
  if s.status == "known" then
    b.cost:SetText("Known")
    b.cost:SetTextColor(Theme:Color("textMuted"))
  else
    b.cost:SetText(s.cost > 0 and price(s.cost, 11) or "Free")
    b.cost:SetTextColor(Theme:Color((s.status == "available" and s.cost > money()) and "danger" or "text"))
  end
  -- grouped Upcoming: the group says why; otherwise the chip does
  b.chip:Set(line.chip, "warning")
  b:SetAlpha(s.status == "upcoming" and 0.62 or 1)
end

-- a card: icon, name, a right-hand note; the item's tooltip on hover
local function makeCard(parent, h, iconSize)
  local c = CreateFrame("Button", nil, parent)
  c:SetHeight(h)
  c.bg = c:CreateTexture(nil, "BACKGROUND")
  c.bg:SetAllPoints()
  local function paint(self) self.bg:SetColorTexture(Theme:Color(self.hover and "rowHover" or "row")) end
  Theme:Paint(c, paint)
  c.slot = Kit:ItemSlot(c, iconSize)
  c.slot:SetPoint("LEFT", 4, 0)
  c.note = Theme:CreateFontString(c, 11, "OVERLAY", nil, "semibold")
  c.note:SetPoint("RIGHT", -10, 0)
  c.name = Theme:CreateFontString(c, 12, "OVERLAY", nil, "semibold")
  c.name:SetPoint("LEFT", c.slot, "RIGHT", 8, 0)
  c.name:SetPoint("RIGHT", c.note, "LEFT", -8, 0)
  c.name:SetJustifyH("LEFT")
  c.name:SetWordWrap(false)
  c:SetScript("OnEnter", function(self)
    self.hover = true; paint(self)
    if self.link then
      self.tipHow = ns.Hint:ShowLink(self, self.link)
    elseif self.title then
      ns.Hint:Show(self, self.title, self.hint)
    end
  end)
  c:SetScript("OnLeave", function(self)
    self.hover = false; paint(self)
    ns.Hint:HideLink(self, self.tipHow)
    self.tipHow = nil
    ns.Hint:Hide(self)
  end)
  -- Shift-click: link it in chat (the game's modified click)
  c:SetScript("OnClick", function(self)
    if self.link and HandleModifiedItemClick then HandleModifiedItemClick(self.link) end
  end)
  return c
end

local function sectionLabel(parent)
  local fs = Theme:CreateFontString(parent, 11, "OVERLAY", nil, "semibold")
  fs:SetTextColor(Theme:Color("textSecondary"))
  fs:SetJustifyH("LEFT")
  return fs
end

--------------------------------------------------------------------------
-- The window
--------------------------------------------------------------------------

function M:BuildSearch(tb)
  local eb = CreateFrame("EditBox", nil, tb)
  eb:SetSize(200, 26)
  eb:SetPoint("RIGHT", -10, 0)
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
  eb.hint:SetText("Search")
  eb:SetScript("OnEscapePressed", function(self) self:SetText(""); self:ClearFocus() end)
  eb:SetScript("OnEnterPressed", eb.ClearFocus)
  eb:SetScript("OnTextChanged", function(self)
    local text = self:GetText() or ""
    self.hint:SetShown(text == "")
    M.query = text
    M.selected = nil
    if M.list then M.list.offset = 0 end
    M:Refresh()
  end)
  self.ui.search = eb
end

function M:Build(tf)
  local ui = CreateFrame("Frame", nil, tf)
  if self.ownSize then -- over a Blizzard window that keeps its own size (M:BuildOver)
    ui:SetPoint("TOPLEFT")
    ui:SetSize(self.ownSize[1], self.ownSize[2])
  else
    ui:SetAllPoints()
  end
  ui:SetFrameLevel(tf:GetFrameLevel() + 40) -- over everything of Blizzard's in the window
  ui:EnableMouse(true) -- Blizzard's invisible widgets below never get a click
  self.ui = ui
  -- solid: the skinned panel is 98% opaque, and chat or frames behind a
  -- window this big showed through as ghost text
  ui.bg = ui:CreateTexture(nil, "BACKGROUND", nil, -8)
  ui.bg:SetAllPoints()
  Theme:Paint(ui.bg, function(t)
    local r, g, b = Theme:Color("surface")
    t:SetColorTexture(r, g, b, 1)
  end)
  ns.Look:Ground(ui)

  -- title row
  ui.title = Kit:Text(ui, "title")
  ui.title:SetPoint("LEFT", ui, "TOPLEFT", 14, -TITLE_H / 2)
  ui.sub = Kit:Text(ui, "muted")
  ui.sub:SetPoint("LEFT", ui.title, "RIGHT", 6, 0)
  -- Blizzard's own close (Skin:OwnClose): closing in combat stays untainted
  if not self.ownSize then ui.close = Skin:OwnClose(tf, ui, -4, -4) end

  -- skill bar (profession trainers)
  local sk = CreateFrame("Frame", nil, ui)
  sk:SetPoint("TOPLEFT", 0, -TITLE_H)
  sk:SetPoint("TOPRIGHT", 0, -TITLE_H)
  sk:SetHeight(SKILL_H)
  sk.name = Kit:Text(sk, "label")
  sk.name:SetFont(Theme:Font("semibold"), Theme:TextSize(12), "")
  sk.name:SetPoint("LEFT", 14, 0)
  sk.name:SetWidth(90)
  sk.tier = Kit:Text(sk, "muted")
  sk.tier:SetPoint("RIGHT", -14, 0)
  sk.bar = CreateFrame("StatusBar", nil, sk)
  sk.bar:SetPoint("LEFT", 110, 0)
  sk.bar:SetPoint("RIGHT", sk.tier, "LEFT", -12, 0)
  sk.bar:SetHeight(14)
  sk.bar:SetStatusBarTexture(Theme.media.flat)
  sk.bar.bg = sk.bar:CreateTexture(nil, "BACKGROUND")
  sk.bar.bg:SetAllPoints()
  Theme:Paint(sk.bar, function(b)
    b.bg:SetColorTexture(Theme:Color("track"))
    b:SetStatusBarColor(Theme:Color("successFill"))
  end)
  sk.value = Theme:CreateFontString(sk.bar, 10, "OVERLAY", nil, "semibold")
  sk.value:SetPoint("CENTER")
  local skLine = Kit:Divider(sk)
  skLine:SetPoint("BOTTOMLEFT"); skLine:SetPoint("BOTTOMRIGHT")
  ui.skill = sk

  -- toolbar: chips and search
  local tb = CreateFrame("Frame", nil, ui)
  tb:SetHeight(TOOL_H)
  tb:SetPoint("TOPLEFT", 0, -TITLE_H)
  tb:SetPoint("TOPRIGHT", 0, -TITLE_H)
  local tbLine = Kit:Divider(tb)
  tbLine:SetPoint("BOTTOMLEFT"); tbLine:SetPoint("BOTTOMRIGHT")
  ui.toolbar = tb
  ui.chips = {}
  local prev
  for _, def in ipairs({ { "available", "Available" }, { "upcoming", "Upcoming" }, { "known", "Known" } }) do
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
      M.selected = nil
      if M.list then M.list.offset = 0 end
      M:Refresh()
    end)
    if prev then c:SetPoint("LEFT", prev, "RIGHT", 2, 0) else c:SetPoint("LEFT", 6, 0) end
    prev = c
    table.insert(ui.chips, c)
  end
  self:BuildSearch(tb)

  -- list (left)
  local list = CreateFrame("Frame", nil, ui)
  list:SetPoint("TOPLEFT", tb, "BOTTOMLEFT", 10, -8)
  list:SetPoint("BOTTOMLEFT", ui, "BOTTOMLEFT", 10, FOOT_H + 6)
  list:SetWidth(LIST_W - 16)
  list:EnableMouseWheel(true)
  list.rows, list.offset = {}, 0
  list:SetScript("OnMouseWheel", function(self, delta)
    self.offset = math.max(0, math.min(self.maxOffset or 0, self.offset - delta * 2))
    M:FillList()
  end)
  list:SetScript("OnSizeChanged", function() M:FillList() end)
  list.thumb = list:CreateTexture(nil, "OVERLAY")
  list.thumb:SetWidth(3)
  Theme:Paint(list.thumb, function(t) t:SetColorTexture(Theme:Color("selected")) end)
  list.empty = Kit:Text(list, "muted")
  list.empty:SetPoint("TOP", 0, -48)
  self.list = list

  -- detail pane (right)
  local d = CreateFrame("Frame", nil, ui)
  d:SetPoint("TOPLEFT", tb, "BOTTOMLEFT", LIST_W, 0)
  d:SetPoint("BOTTOMRIGHT", ui, "BOTTOMRIGHT", 0, FOOT_H)
  d.bg = d:CreateTexture(nil, "BACKGROUND")
  d.bg:SetAllPoints()
  d.bg:SetColorTexture(1, 1, 1, 0.02)
  local inner = CreateFrame("Frame", nil, d)
  inner:SetPoint("TOPLEFT", 18, -18)
  inner:SetPoint("BOTTOMRIGHT", -18, 18)
  d.inner = inner
  d.slot = Kit:ItemSlot(inner, 44)
  d.slot:SetPoint("TOPLEFT")
  d.name = Theme:CreateFontString(inner, 15, "OVERLAY", nil, "heading")
  d.name:SetPoint("TOPLEFT", d.slot, "TOPRIGHT", 12, -4)
  d.name:SetPoint("TOPRIGHT", inner, "TOPRIGHT", 0, -4)
  d.name:SetJustifyH("LEFT")
  d.name:SetWordWrap(false)
  d.sub = Kit:Text(inner, "muted")
  d.sub:SetPoint("TOPLEFT", d.name, "BOTTOMLEFT", 0, -3)
  d.facts = {}
  for i = 1, 5 do
    local f = CreateFrame("Frame", nil, inner)
    f:SetHeight(28)
    f.bg = f:CreateTexture(nil, "BACKGROUND")
    f.bg:SetAllPoints()
    Theme:Paint(f.bg, function(t) t:SetColorTexture(Theme:Color("row")) end)
    f.k = Theme:CreateFontString(f, 12, "OVERLAY", nil, "medium")
    f.k:SetPoint("LEFT", 10, 0)
    f.k:SetTextColor(Theme:Color("textSecondary"))
    f.v = Theme:CreateFontString(f, 12, "OVERLAY", nil, "semibold")
    f.v:SetPoint("RIGHT", -10, 0)
    f.v:SetPoint("LEFT", f.k, "RIGHT", 12, 0)
    f.v:SetJustifyH("RIGHT")
    f.v:SetWordWrap(false)
    d.facts[i] = f
  end
  d.desc = Kit:Text(inner, "body")
  d.desc:SetJustifyV("TOP")
  d.desc:SetSpacing(3)
  d.makesLabel = sectionLabel(inner)
  d.makesLabel:SetText("MAKES")
  d.canMake = Theme:CreateFontString(inner, 11, "OVERLAY", nil, "medium")
  d.canMake:SetJustifyH("RIGHT")
  d.makes = makeCard(inner, 40, 32)
  d.reagentsLabel = sectionLabel(inner)
  d.reagentsLabel:SetText("REAGENTS")
  d.cards = {}
  -- the cards scroll under their heading when they don't all fit (the wheel
  -- anywhere on the pane; with a pad Pad:Walk scrolls it)
  local sf = CreateFrame("ScrollFrame", nil, inner)
  sf.child = CreateFrame("Frame", nil, sf)
  sf.child:SetSize(10, 10)
  sf:SetScrollChild(sf.child)
  sf.thumb = inner:CreateTexture(nil, "OVERLAY")
  sf.thumb:SetWidth(3)
  Theme:Paint(sf.thumb, function(t) t:SetColorTexture(Theme:Color("selected")) end)
  -- to y (nil: where it is), as far as it goes
  function sf:ScrollTo(y)
    local h = Plain(self:GetHeight()) or 0
    local total = Plain(self.child:GetHeight()) or 0
    local max = math.max(0, total - h)
    y = math.max(0, math.min(max, y or self:GetVerticalScroll()))
    self:SetVerticalScroll(y)
    local more = self:IsShown() and h > 0 and max > 0.5
    self.thumb:SetShown(more)
    if not more then return end
    local size = math.min(h, math.max(16, h * h / total))
    self.thumb:SetHeight(size)
    self.thumb:ClearAllPoints()
    self.thumb:SetPoint("TOPLEFT", self, "TOPRIGHT", 7, -(h - size) * y / max)
  end
  sf.padScroll = function(y) sf:ScrollTo(y) end
  sf:SetScript("OnSizeChanged", function(self, w)
    self.child:SetWidth(w)
    self:ScrollTo()
  end)
  d:EnableMouseWheel(true)
  d:SetScript("OnMouseWheel", function(_, delta)
    if sf:IsShown() then sf:ScrollTo(sf:GetVerticalScroll() - delta * 36) end -- a card
  end)
  d.reagents = sf
  for i = 1, 8 do d.cards[i] = makeCard(sf.child, 34, 26) end
  self.detail = d

  -- footer
  local ft = CreateFrame("Frame", nil, ui)
  ft:SetPoint("BOTTOMLEFT"); ft:SetPoint("BOTTOMRIGHT")
  ft:SetHeight(FOOT_H)
  local ftLine = Kit:Divider(ft)
  ftLine:SetPoint("TOPLEFT"); ftLine:SetPoint("TOPRIGHT")
  ui.train = self:TrainButton(ui)
  ui.train:SetPoint("RIGHT", ft, "RIGHT", -12, 0)
  ui.trainAll = Kit:Button(ui, "Train all", "secondary", function() ns:SafeCall("Trainer:all", M.AskTrainAll, M) end)
  ui.trainAll:SetPoint("RIGHT", ui.train, "LEFT", -8, 0)
  ui.trainAll:HookScript("OnEnter", function(b)
    ns.Hint:Show(b, "Train all", "Learns everything you can afford, lowest level first.")
  end)
  ui.trainAll:HookScript("OnLeave", function(b) ns.Hint:Hide(b) end)
  ui.summary = Theme:CreateFontString(ft, 12, "OVERLAY", nil, "medium")
  ui.summary:SetPoint("LEFT", 14, 0)
  ui.summary:SetPoint("RIGHT", ui.trainAll, "LEFT", -12, 0)
  ui.summary:SetJustifyH("LEFT")
  ui.summary:SetWordWrap(false)
  ui.footer = ft
end

function M:PlaceToolbar(y)
  local tb = self.ui.toolbar
  if tb.y == y then return end
  tb.y = y
  tb:ClearAllPoints()
  tb:SetPoint("TOPLEFT", self.ui, "TOPLEFT", 0, -y)
  tb:SetPoint("TOPRIGHT", self.ui, "TOPRIGHT", 0, -y)
end

function M:PaintChips()
  for _, c in ipairs(self.ui.chips) do
    local on = c.key == self.filter
    local n = self.counts and self.counts[c.key] or 0
    c.text:SetText(c.label .. "  " .. Theme:Escape("textMuted") .. n .. "|r")
    c.text:SetTextColor(Theme:Color((on or c.hover) and "text" or "textSecondary"))
    c:SetWidth((Plain(c.text:GetStringWidth()) or 60) + 24)
    c.line:SetColorTexture(Theme:Color("primary"))
    c.line:SetShown(on)
  end
end

-- the flat list of lines for the current chip and search
function M:Lines()
  local q = (self.query or ""):lower()
  local shown = {}
  self.counts = { available = 0, upcoming = 0, known = 0 }
  for _, s in ipairs(self.services or {}) do
    self.counts[s.status] = self.counts[s.status] + 1
    if s.status == self.filter and (q == "" or s.name:lower():find(q, 1, true)) then table.insert(shown, s) end
  end
  local lines = {}
  if self.filter == "upcoming" then
    table.sort(shown, function(a, b)
      if a.sort ~= b.sort then return a.sort < b.sort end
      return a.index < b.index
    end)
    local group
    for _, s in ipairs(shown) do
      if not group or group.label ~= "At " .. s.chip then
        group = { label = "At " .. s.chip, n = 0, cost = 0 }
        table.insert(lines, group)
      end
      group.n = group.n + 1
      group.cost = group.cost + s.cost
      table.insert(lines, { service = s })
    end
    for _, l in ipairs(lines) do
      if not l.service then l.meta = l.n .. " to learn · " .. price(l.cost, 11) end
    end
  elseif #shown > 0 then
    local total = 0
    for _, s in ipairs(shown) do total = total + s.cost end
    local head = { label = self.filter == "known" and "Already known" or "Ready to learn" }
    if self.filter == "available" then head.meta = #shown .. " · " .. price(total, 11) end
    table.insert(lines, head)
    for _, s in ipairs(shown) do table.insert(lines, { service = s, chip = s.chip }) end
  end
  return lines, shown
end

function M:FillList()
  local list = self.list
  if not list or not self.lines then return end
  local h = Plain(list:GetHeight()) or 0
  local w = Plain(list:GetWidth()) or 0
  if h < LINE then return end
  -- two columns: a header takes a whole line, services go two to a line
  local grid, pair = {}, nil
  for _, line in ipairs(self.lines) do
    if line.service then
      if pair and #pair == 1 then
        pair[2] = line
      else
        pair = { line }
        table.insert(grid, pair)
      end
    else
      pair = nil
      table.insert(grid, { line, header = true })
    end
  end
  local visible = math.floor(h / LINE)
  list.cols, list.lines = 2, visible
  list.maxOffset = math.max(0, #grid - visible)
  list.offset = math.min(list.offset or 0, list.maxOffset)
  local cw = math.floor((w - 6 - COL_GAP) / 2)
  for k = 1, visible do
    local cells = grid[list.offset + k]
    for c = 1, 2 do
      local i = (k - 1) * 2 + c
      local row = list.rows[i]
      if not row then
        row = self:Row(list)
        list.rows[i] = row
      end
      row:ClearAllPoints()
      row:SetPoint("TOPLEFT", list, "TOPLEFT", (c - 1) * (cw + COL_GAP), -(k - 1) * LINE)
      row:SetWidth(cells and cells.header and (w - 6) or cw)
      local line = cells and cells[c]
      if line then self:SetRow(row, line) else row.service, row.isHeader = nil, nil; row.head:Hide(); row:Hide() end
    end
  end
  for i = visible * 2 + 1, #list.rows do local r = list.rows[i]; r.service, r.isHeader = nil, nil; r.head:Hide(); r:Hide() end
  if list.maxOffset > 0 then
    local size = math.max(16, h * visible / #grid)
    list.thumb:ClearAllPoints()
    list.thumb:SetPoint("TOPRIGHT", list, "TOPRIGHT", 0, -(h - size) * (list.offset / list.maxOffset))
    list.thumb:SetHeight(size)
    list.thumb:Show()
  else
    list.thumb:Hide()
  end
  local empty = ""
  if #self.lines == 0 then
    if self.query ~= "" then empty = "Nothing matches \"" .. self.query .. "\""
    elseif self.filter == "available" then empty = "Nothing to learn right now"
    else empty = "Nothing here" end
  end
  list.empty:SetText(empty)
end

local function setFact(f, k, v, colorKey)
  f.k:SetText(k)
  f.v:SetText(v)
  f.v:SetTextColor(Theme:Color(colorKey or "text"))
  f:Show()
end

function M:FillDetail(s)
  local d = self.detail
  local inner = d.inner
  for _, f in ipairs(d.facts) do f:Hide() end
  for _, c in ipairs(d.cards) do c:Hide() end
  d.desc:Hide(); d.makesLabel:Hide(); d.canMake:Hide(); d.makes:Hide(); d.reagentsLabel:Hide()
  d.reagents:Hide(); d.reagents.thumb:Hide()
  if not s then
    d.slot:Hide(); d.name:SetText(""); d.sub:SetText("")
    return
  end
  d.slot:Show()
  d.slot:SetItem(s.icon or QUESTION)
  d.name:SetText(s.name)
  local link = call(GetTrainerServiceItemLink, s.index)
  local reagents = self:Reagents(s)
  local recipe = link or reagents
  local kind = recipe and "Recipe" or (self.profession and "Skill" or "Ability")
  d.sub:SetText(s.rank and (s.rank .. " · " .. kind) or kind)

  -- top to bottom, full width: y is the next free line
  local y = 44
  local function place(region, height, gap)
    y = y + (gap or 0)
    region:ClearAllPoints()
    region:SetPoint("TOPLEFT", inner, "TOPLEFT", 0, -y)
    region:SetPoint("TOPRIGHT", inner, "TOPRIGHT", 0, -y)
    if height then region:SetHeight(height) end
    y = y + (height or 0)
    region:Show()
  end

  -- facts: cost and what it needs (green: you have it, red: you don't)
  local n = 0
  local function fact(k, v, c)
    n = n + 1
    local f = d.facts[n]
    if not f then return end
    setFact(f, k, v, c)
    place(f, 28, n == 1 and 14 or 2)
  end
  if s.status == "known" then fact("Cost", "Known", "textMuted")
  else fact("Cost", s.cost > 0 and price(s.cost, 12) or "Free", (s.status == "available" and s.cost > money()) and "danger" or "text") end
  if s.level and s.level > 1 then fact(isPet() and "Requires pet level" or "Requires level", tostring(s.level), s.level > playerLevel() and "danger" or "success") end
  if s.skill then fact("Requires", s.skill .. " " .. s.skillReq, s.hasSkill and "success" or "danger") end
  for _, a in ipairs(s.abilities) do fact("Requires", a.name, a.has and "success" or "danger") end

  if not recipe then
    local text = call(GetTrainerServiceDescription, s.index)
    if not text or text == "" then
      -- not loaded (nothing selected in the game, as with a pad): the
      -- service's tooltip, without its name line
      local lines = tooltipLines(s.index)
      table.remove(lines, 1)
      text = table.concat(lines, "\n")
    end
    if text and text ~= "" then
      d.desc:SetText(text)
      place(d.desc, nil, 14)
      d.desc:SetPoint("BOTTOM", inner, "BOTTOM") -- wraps inside the pane
    end
    return
  end

  -- what it makes
  if link then
    local itemLink, icon, quality, kindText, name = itemInfo(link)
    place(d.makesLabel, 14, 16)
    d.canMake:ClearAllPoints()
    d.canMake:SetPoint("BOTTOMRIGHT", inner, "TOPRIGHT", 0, -y)
    local c = d.makes
    place(c, 40, 6)
    c.link = itemLink or link
    c.title = nil
    c.slot:SetItem(icon or QUESTION, quality)
    c.name:SetText(name or link:match("%[(.-)%]") or s.name)
    if quality and quality >= 2 then
      c.name:SetTextColor(Kit.QualityRGB(quality))
    else
      c.name:SetTextColor(Theme:Color("text"))
    end
    c.note:SetText(kindText or "")
    c.note:SetTextColor(Theme:Color("textMuted"))
  end

  -- reagents: have / need, red when short
  if reagents then
    local can = math.huge
    place(d.reagentsLabel, 14, 16)
    local sf, cy = d.reagents, 0
    place(sf, nil, 6)
    sf:SetPoint("BOTTOM", inner, "BOTTOM", 0, -10) -- closer to the footer: more cards in view
    sf.child:SetWidth(Plain(inner:GetWidth()) or 10)
    for i, r in ipairs(reagents) do
      local c = d.cards[i]
      if not c then break end
      local itemLink, icon, quality = itemInfo(r.name)
      if not itemLink then loadReagents(s) end
      local have = itemCount(itemLink or r.name)
      can = math.min(can, math.floor(have / r.need))
      c:ClearAllPoints()
      c:SetPoint("TOPLEFT", sf.child, "TOPLEFT", 0, -cy)
      c:SetPoint("TOPRIGHT", sf.child, "TOPRIGHT", 0, -cy)
      c:Show()
      cy = cy + 36
      c.link = itemLink
      c.title = r.name
      c.hint = "Needed: " .. r.need .. " · You have " .. have
      c.slot:SetItem(icon or QUESTION, quality, r.need)
      c.name:SetText(r.name)
      c.name:SetTextColor(Theme:Color("text"))
      c.note:SetText(have .. " / " .. r.need)
      c.note:SetTextColor(Theme:Color(have >= r.need and "textSecondary" or "danger"))
    end
    sf.child:SetHeight(math.max(10, cy - 2))
    -- another recipe starts from the top; the same one drawn anew stays put
    local key = keyOf(s)
    sf:ScrollTo(sf.key ~= key and 0 or nil)
    sf.key = key
    if link then
      d.canMake:SetText(can > 0 and ("You can make " .. can) or "Missing reagents")
      d.canMake:SetTextColor(Theme:Color(can > 0 and "success" or "warning"))
      d.canMake:Show()
    end
  end
end

-- what Train all would learn now, in order: lowest level, then cheapest
function M:Affordable()
  local out, left = {}, money()
  local avail = {}
  for _, s in ipairs(self.services or {}) do if s.status == "available" then table.insert(avail, s) end end
  table.sort(avail, function(a, b)
    if a.level ~= b.level then return a.level < b.level end
    if a.cost ~= b.cost then return a.cost < b.cost end
    return a.index < b.index
  end)
  for _, s in ipairs(avail) do
    if s.cost <= left then left = left - s.cost; table.insert(out, s) end
  end
  return out, money() - left, avail
end

-- the game loads the description of the service shown
function M:SelectService(s)
  if s.index == self.lastSelectIndex then return end
  self.lastSelectIndex = s.index
  call(SelectTrainerService, s.index)
end

function M:Refresh()
  local ui = self.ui
  if not ui or not ui:GetParent():IsShown() or self:Stock() then return end
  self:Collect()

  -- title and skill bar
  local pet = isPet()
  local npc = UnitName(pet and "pet" or "npc")
  ui.title:SetText(npc or "Trainer")
  local p = not pet and self.profession
  if pet then
    ui.sub:SetText("· Pet training")
    ui.skill:Hide()
  elseif p then
    ui.sub:SetText("· " .. p.name .. " trainer")
    local sk = ui.skill
    sk.name:SetText(p.name)
    sk.value:SetText(p.rank .. " / " .. p.max)
    sk.tier:SetText(TIERS[p.max] or "")
    sk.bar:SetMinMaxValues(0, math.max(1, p.max))
    sk.bar:SetValue(p.rank)
    sk:Show()
  else
    ui.sub:SetText("· " .. (UnitClass("player") or "") .. " trainer")
    ui.skill:Hide()
  end
  self:PlaceToolbar(p and (TITLE_H + SKILL_H) or TITLE_H)

  -- list
  local lines, shown = self:Lines()
  self.lines = lines
  self:PaintChips()
  -- teaching the pet: Blizzard's own list picks (see M:ShowPetList), and
  -- the detail and Train follow its selection
  self:ShowPetList(pet)
  local sel
  if pet then
    local bi = M.blizzardSelection(ui:GetParent()) -- defined below
    for _, s in ipairs(self.services) do if s.index == bi then sel = s break end end
  else
    -- keep the selection when it's still in view; else the first shown
    for _, s in ipairs(shown) do if keyOf(s) == self.selected then sel = s break end end
    sel = sel or shown[1]
    self.selected = sel and keyOf(sel) or nil
    if sel then self:SelectService(sel) end
  end
  self.current = sel
  self:FillList()
  self:FillDetail(sel)

  -- footer
  local affordable, spend, avail = self:Affordable()
  local total = 0
  for _, s in ipairs(avail) do total = total + s.cost end
  local muted = Theme:Escape("textMuted")
  local have = muted .. " · you have|r " .. price(money(), 12)
  if pet and money() < 0 then
    ui.summary:SetText(Theme:Escape("danger") .. price(money(), 12) .. "|r" .. muted
      .. " · your pet can learn once loyalty brings it back to 0|r")
  elseif #avail > 0 then
    ui.summary:SetText(#avail .. " to learn · " .. price(total, 12) .. have)
  else
    ui.summary:SetText("All caught up" .. have)
  end
  ui.summary:SetTextColor(Theme:Color("textSecondary"))
  -- Train all buys with our own BuyTrainerService calls: not offered when
  -- teaching the pet (protected there), nor where the game refused it
  -- (noTrainAll); Train works one at a time
  ui.trainAll:SetShown(not pet)
  if #affordable > 0 and not self.queue and not self.noTrainAll then
    ui.trainAll:SetLabel("Train all (" .. #affordable .. ") · " .. price(spend, 12))
    ui.trainAll:Enable()
  else
    ui.trainAll:SetLabel(self.queue and "Training..." or "Train all")
    ui.trainAll:Disable()
  end
  local can = sel and sel.status == "available" and sel.cost <= money() and not self.queue
  self:ShowTrain(pet, can, sel)

  -- some states were guessed (the game hadn't sent them yet: known spells
  -- then looked learnable): ask again shortly, a few times, as the game
  -- may send no further update
  if self.guessed and (self.guessTries or 0) < 5 and not self.guessRetry then
    self.guessTries = (self.guessTries or 0) + 1
    self.guessRetry = true
    C_Timer.After(0.4, function() M.guessRetry = nil; ns:SafeCall("Trainer:refresh", M.Refresh, M) end)
  elseif not self.guessed then
    self.guessTries = 0
  end

  -- just opened: shown once this trainer's list is in (or after half a
  -- second, if it really has nothing), never with the last trainer's
  if self.blank then
    if #self.services > 0 or GetTime() - (self.shownAt or 0) > 0.5 then
      self.blank = nil
      ui:SetAlpha(1)
      if self.petTrain and self.petMode then self.petTrain:SetAlpha(1) end
      local tf = ui:GetParent()
      if self.petList then for _, w in ipairs({ tf.ScrollBox, tf.ScrollBar }) do w:SetAlpha(1) end end
    elseif not self.blankRetry then
      self.blankRetry = true
      C_Timer.After(0.1, function() M.blankRetry = nil; ns:SafeCall("Trainer:refresh", M.Refresh, M) end)
    end
  end
end

-- closed (or about to show another trainer): our content goes blank, so a
-- new trainer never flashes the last one's list
function M:Blank()
  self.blank = true
  self.shownAt = GetTime()
  self.services, self.lines, self.current = {}, {}, nil
  self.selected, self.lastSelectIndex = nil, nil
  self.guessTries = 0
  if self.list then self.list.offset = 0 end
  if self.ui then self.ui:SetAlpha(0) end
  if self.petTrain then self.petTrain:SetAlpha(0) end
  local tf = self.ui and self.ui:GetParent()
  if tf and not self:Stock() then for _, w in ipairs({ tf.ScrollBox, tf.ScrollBar }) do w:SetAlpha(0) end end
end

--------------------------------------------------------------------------
-- Training
--------------------------------------------------------------------------

function M:Train(s)
  s = s or self.current
  if not s or s.status ~= "available" or s.cost > money() then return end
  call(BuyTrainerService, s.index)
end

-- Train. At a trainer NPC: our own button and BuyTrainerService call
-- (M:Train). Teaching the pet that call is protected (ADDON_ACTION_FORBIDDEN),
-- and a click handed on from our code (an action button clicking Blizzard's)
-- doesn't get through either. So there Blizzard's own Train button takes our
-- button's place: dressed as ours, on our spot, clicked by the player
-- (M:PetTrainButton). Its handler buys the service Blizzard has selected
-- (ClassTrainerFrame.selectedService, a list position mapped back through
-- displayIndexToSkillIndex), the row picked in its own list (M:ShowPetList). Not in
-- the pad's elements (a gamepad Click() from our code would be blocked).
local function blizzardTrainButton(tf)
  return _G.ClassTrainerTrainButton or (tf and tf.TrainButton)
end

-- the service index Blizzard's Train button would buy
local function blizzardSelection(tf)
  local display = tf.selectedService
  local map = tf.displayIndexToSkillIndex
  return (display and map and map[display]) or display
end
M.blizzardSelection = blizzardSelection

-- Teaching the pet, the list you pick from is Blizzard's own. Its Train
-- button buys Blizzard's selection (ClassTrainerFrame.selectedService), and
-- only Blizzard's code may set that: a value our code writes is tainted and
-- the purchase is then blocked. Blizzard sets it on show (the first
-- learnable), on a click on its own row, and on TRAINER_DESCRIPTION_UPDATE,
-- which this client doesn't send for pet abilities, so our
-- SelectTrainerService never reached it and only the first ability could be
-- trained. So: Blizzard's list (ScrollBox, ScrollBar) stands where ours is,
-- the player clicks its rows, and our detail and Train follow its selection
-- (M:Refresh). Its place: M:PlacePetList.
local function hear(f)
  if f.EnableMouse then pcall(f.EnableMouse, f, true) end
  for _, c in ipairs({ f:GetChildren() }) do hear(c) end
end

-- Blizzard's rows dressed as ours (pet training). Run after Blizzard fills
-- a row (a hooksecurefunc on ClassTrainerFrame_InitServiceButton): only
-- looks change (fonts, colours, our own textures; its art faded), never the
-- fields its click reads, so the selection stays Blizzard's own.
local dressed = setmetatable({}, { __mode = "k" })

local function paintPetRow(b, st)
  local sel = b.selectedTex and b.selectedTex:IsShown()
  st.bg:SetColorTexture(Theme:Color((sel or st.hover) and "rowHover" or "row"))
  st.bar:SetColorTexture(Theme:Color("focus"))
  st.bar:SetShown(sel and true or false)
end

local function plainFont(fs, size, weight)
  if not fs then return end
  fs:SetFont(Theme:Font(weight), size, "")
  fs:SetShadowOffset(0, 0)
end

function M:DressPetRow(b)
  if not (self.petList and b and b.name and b.icon) then return end
  local st = dressed[b]
  if not st then
    st = {}
    dressed[b] = st
    -- edge to edge with the list (its view indents rows), as our rows are;
    -- the icon and so the texts start where ours do
    local box = M.ui:GetParent().ScrollBox
    st.bg = b:CreateTexture(nil, "BACKGROUND", nil, -7)
    st.bg:SetPoint("TOP", b, "TOP", 0, -1)
    st.bg:SetPoint("BOTTOM", b, "BOTTOM", 0, 1)
    st.bg:SetPoint("LEFT", box, "LEFT")
    st.bg:SetPoint("RIGHT", box, "RIGHT")
    st.bar = b:CreateTexture(nil, "ARTWORK")
    st.bar:SetWidth(2)
    st.bar:SetPoint("TOPLEFT", st.bg)
    st.bar:SetPoint("BOTTOMLEFT", st.bg)
    -- (one at a time: a missing one would end an ipairs list early)
    local function fade(t) if t then t:SetAlpha(0) end end
    fade(b:GetNormalTexture()); fade(b:GetHighlightTexture())
    fade(b.selectedTex); fade(b.disabledBG); fade(b.lock)
    b.icon:SetSize(32, 32)
    b.icon:ClearAllPoints()
    b.icon:SetPoint("LEFT", st.bg, "LEFT", 6, 0)
    b.icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
    plainFont(b.name, 12, "semibold")
    plainFont(b.nameSubText, 11, "medium")
    plainFont(b.subText, 11, "medium")
    plainFont(b.alternateCost, 11, "semibold")
    if b.alternateCost then
      b.alternateCost:ClearAllPoints()
      b.alternateCost:SetPoint("RIGHT", st.bg, "RIGHT", -10, 0)
    end
    -- known abilities: "Known" where Blizzard prints their cost again (in
    -- red when it's above the points left), as our list does
    st.known = Theme:CreateFontString(b, 11, "OVERLAY", nil, "semibold")
    st.known:SetPoint("RIGHT", st.bg, "RIGHT", -10, 0)
    st.known:SetText("Known")
    st.known:SetTextColor(Theme:Color("textMuted"))
    b:HookScript("OnEnter", function()
      st.hover = true
      paintPetRow(b, st)
      -- the game's tooltip beside the window, clear of the detail pane (as ours)
      if GameTooltip:IsOwned(b) then
        -- Blizzard owns it ANCHOR_RIGHT, which puts it back by the row
        if GameTooltip.SetAnchorType then GameTooltip:SetAnchorType("ANCHOR_NONE") end
        GameTooltip:ClearAllPoints()
        GameTooltip:SetPoint("TOPLEFT", M.ui, "TOPRIGHT", 8, 0)
      end
    end)
    b:HookScript("OnLeave", function() st.hover = false; paintPetRow(b, st) end)
  end
  local _, _, kind = serviceInfo(b:GetID())
  b.name:SetTextColor(Theme:Color(kind == "used" and "textSecondary" or "text"))
  if b.nameSubText then b.nameSubText:SetTextColor(Theme:Color("textMuted")) end
  if b.subText then b.subText:SetTextColor(Theme:Color("textMuted")) end
  b:SetAlpha(kind == "unavailable" and 0.62 or 1)
  st.known:SetShown(kind == "used")
  -- Blizzard shows it on every init and only sets its text later (points
  -- updates), so hidden here it stays hidden
  if kind == "used" and b.alternateCost then b.alternateCost:Hide() end
  paintPetRow(b, st)
end

-- Blizzard's list on our list's spot. Every ClassTrainerFrame_Update (each
-- purchase, each points change) puts it back on Blizzard's own anchors and
-- height (ClearAllPoints, SetPoint to its Inset, SetHeight 330), so this
-- runs again after each one (hooked in buildSkin) and on every refresh.
-- Both edges anchored: Blizzard's SetHeight doesn't count then. Its rows are
-- laid out again on the size change, in the game's OnSizeChanged, not in
-- our code.
function M:PlacePetList()
  if not (self.petList and self.ui) then return end
  local ui = self.ui
  local tf = ui:GetParent()
  local box, bar = tf.ScrollBox, tf.ScrollBar
  if not box then return end
  box:ClearAllPoints()
  box:SetPoint("TOPLEFT", ui.toolbar, "TOPLEFT", 10, -8)
  box:SetPoint("BOTTOMLEFT", ui, "BOTTOMLEFT", 10, FOOT_H + 6)
  box:SetWidth(LIST_W - 34)
  if bar then
    bar:ClearAllPoints()
    bar:SetPoint("TOPLEFT", box, "TOPRIGHT", 6, 0)
    bar:SetPoint("BOTTOMLEFT", box, "BOTTOMRIGHT", 6, 0)
  end
end

function M:ShowPetList(on)
  local ui = self.ui
  local tf = ui:GetParent()
  local box, bar = tf.ScrollBox, tf.ScrollBar
  if not box then return end
  on = on and true or false
  local was = self.petList
  self.petList = on
  self.list:SetShown(not on)
  ui.toolbar:SetShown(not on)
  if on then
    self:PlacePetList()
    -- the skin made them deaf and invisible: its rows take clicks again
    if box.EnableMouseWheel then box:EnableMouseWheel(true) end
    if box.ScrollTarget then
      for _, row in ipairs({ box.ScrollTarget:GetChildren() }) do
        row:EnableMouse(true)
        self:DressPetRow(row)
      end
    end
    box:SetAlpha(ui:GetAlpha()) -- with our window (blank while a new list loads)
    box:Show()
    if bar then hear(bar); bar:SetAlpha(ui:GetAlpha()); bar:Show() end
  elseif was then
    box:Hide()
    if bar then bar:Hide() end
  end
end

function M:TrainButton(ui)
  return Kit:Button(ui, "Train", "primary", function() ns:SafeCall("Trainer:train", M.Train, M) end, 84)
end

-- Blizzard's Train button, made to look like ours (once). Only its look and
-- place change: its click stays Blizzard's own.
function M:PetTrainButton(tf)
  if self.petTrain then return self.petTrain end
  local b = blizzardTrainButton(tf)
  if not b then return end
  for _, r in ipairs({ b:GetRegions() }) do
    if r:IsObjectType("Texture") then r:SetAlpha(0) end -- MagicButtonTemplate's art
  end
  local fs = b:GetFontString()
  Kit:DressButton(b, "primary", fs)
  if fs then fs:ClearAllPoints(); fs:SetPoint("CENTER") end
  b:ClearAllPoints()
  b:SetAllPoints(self.ui.train)
  b:SetFrameLevel(self.ui.train:GetFrameLevel() + 2)
  self.petTrain = b
  return b
end

-- which Train the footer shows: Blizzard's when teaching the pet, else ours
function M:ShowTrain(pet, can, sel)
  local ui, tf = self.ui, self.ui:GetParent()
  local pt = pet and self:PetTrainButton(tf)
  self.petMode = pt and true or false
  if pt then
    ui.train:Hide()
    pt:SetAlpha(ui:GetAlpha()) -- with our window (blank while a new list loads)
    pt:EnableMouse(true)
    pt:Show()
    -- enabled only once Blizzard's selection is our row (else it would
    -- train something else); Blizzard's own list, hidden under ours, would
    -- set it only for a row it draws
    pt:SetEnabled((can and sel and blizzardSelection(tf) == sel.index) and true or false)
  else
    if self.petTrain then self.petTrain:Hide() end
    ui.train:Show()
    ui.train:SetEnabled(can and true or false)
  end
  -- its Train button and rows are dressed as ours now: nothing of Blizzard's own to go back to
  if self.petTrain and self.cover then self.cover.toTheirs:Hide() end
end

-- Train all asks first: how many and what it costs
function M:AskTrainAll()
  local list, spend = self:Affordable()
  if #list == 0 then return end
  StaticPopupDialogs["SHARDS_TRAIN_ALL"] = StaticPopupDialogs["SHARDS_TRAIN_ALL"] or {
    text = "%s",
    button1 = OKAY or "OK",
    button2 = CANCEL or "Cancel",
    OnAccept = function() ns:SafeCall("Trainer:all", M.TrainAll, M) end,
    timeout = 0,
    whileDead = true,
    hideOnEscape = true,
  }
  local what = #list == 1 and (list[1].name .. (list[1].rank and (" (" .. list[1].rank .. ")") or ""))
    or (#list .. (self.profession and " recipes" or " spells"))
  ns.Popup:Show("SHARDS_TRAIN_ALL", "Learn " .. what .. " for " .. price(spend, 12) .. "?")
end

-- one at a time: buy, wait for the list to update, buy the next (indexes
-- shift as the list changes, so each is found again by name and rank)
function M:TrainAll()
  local list = self:Affordable()
  if #list == 0 then return end
  self.queue = {}
  for _, s in ipairs(list) do table.insert(self.queue, keyOf(s)) end
  self:TrainNext()
end

function M:TrainNext()
  local q = self.queue
  if not q then return end
  self:Collect()
  while #q > 0 do
    local key = table.remove(q, 1)
    for _, s in ipairs(self.services) do
      if keyOf(s) == key and s.status == "available" and s.cost <= money() then
        -- stamped before the call: the update may arrive inside it
        local stamp = GetTime()
        self.waiting = stamp
        call(BuyTrainerService, s.index)
        -- no update within 3 s: stop (the game refused it)
        C_Timer.After(3, function()
          if M.waiting == stamp then M.queue, M.waiting = nil, nil; M:Refresh() end
        end)
        self:Refresh()
        return
      end
    end
  end
  self.queue, self.waiting = nil, nil
  self:Refresh()
end

--------------------------------------------------------------------------
-- Blizzard's filters: all on while open (we filter), put back on close
--------------------------------------------------------------------------

local TYPES = { "available", "unavailable", "used" }

local function filterOn(t)
  local on = call(GetTrainerServiceTypeFilter, t)
  return on and on ~= 0 and true or false
end

-- clients differ: a boolean (Blizzard's own dropdown passes its checked
-- state) or 1 / 0; try the boolean, then the number if it didn't take
local function setFilter(t, on)
  pcall(SetTrainerServiceTypeFilter, t, on)
  if filterOn(t) ~= on then pcall(SetTrainerServiceTypeFilter, t, on and 1 or 0) end
end

function M:OpenFilters()
  if not (GetTrainerServiceTypeFilter and SetTrainerServiceTypeFilter) or self:Stock() then return end
  for _, t in ipairs(TYPES) do
    if not filterOn(t) then
      self.savedFilters = self.savedFilters or {}
      if self.savedFilters[t] == nil then self.savedFilters[t] = false end
      setFilter(t, true)
    end
  end
end

function M:RestoreFilters()
  if not self.savedFilters then return end
  for t, v in pairs(self.savedFilters) do
    if v == false then setFilter(t, false) end
  end
  self.savedFilters = nil
end

--------------------------------------------------------------------------
-- Skin
--------------------------------------------------------------------------

-- Blizzard's window is up in place of ours (Core/Cover.lua)
function M:Stock() return self.cover ~= nil and self.cover.stock == true end

function M:Switched(stock)
  if stock then
    self.queue, self.waiting = nil, nil
    self:RestoreFilters()
  end
  self.ui:SetShown(not stock)
  if stock then self.cover:Lift() return end
  self.cover:Lay()
  if _G.ClassTrainerFrame:IsShown() then
    self:OpenFilters()
    self:Blank()
    self:Refresh()
  end
end

-- over Blizzard's window, which stays as it is and can be switched to
function M:BuildOver(tf, w, h)
  self.ownSize = { w, h }
  self:Build(tf)
  local ui = self.ui
  tf.shardsRowView = ui -- the window row goes by what you see (Core/Windows.lua)
  local panel = CreateFrame("Frame", nil, ui, "BackdropTemplate")
  panel:SetAllPoints()
  panel:SetFrameLevel(ui:GetFrameLevel() - 1)
  Kit:Panel(panel)
  self.cover = ns.Cover:New({
    frame = tf, ui = ui, apply = function(stock) M:Switched(stock) end,
    hide = true, -- its list is in a higher strata and fills itself: unseen only, it took our clicks
    keep = function(f) -- pet training: its Train and its list stand in ours
      return (f == M.petTrain and M.petMode) or (M.petList and (f == tf.ScrollBox or f == tf.ScrollBar))
    end,
  })
  ui.close = self.cover:Close()
  self.cover:Icons()
  self.cover:Lay()
end

-- the window dressed, once; false: Blizzard's isn't there yet
function M:BuildSkin()
  local tf = _G.ClassTrainerFrame
  if not tf then return false end
  Skin:InRow(tf, "npc") -- docs/WINDOWS.md
  local size = SIZE[ns.Input:Layout()] or SIZE.desktop
  if ns.Cover:Enabled() then self:BuildOver(tf, size[1], size[2]) else self:BuildInPlace(tf, size) end
  self:Listen(tf)
end

-- Blizzard's window for good ours: its art off, its widgets away
function M:BuildInPlace(tf, size)
  -- Blizzard's widgets: invisible (our overlay takes the clicks); its
  -- texts too. Collected before Skin:Window adds our panel.
  local theirs = { tf:GetChildren() }
  Skin:Window(tf, { titleHeight = TITLE_H })
  -- no mouse for any of them, children included (their list buttons sat
  -- over our rows and took the clicks)
  local function deaf(f)
    if f.EnableMouse then pcall(f.EnableMouse, f, false) end
    if f.EnableMouseWheel then pcall(f.EnableMouseWheel, f, false) end
    for _, c in ipairs({ f:GetChildren() }) do deaf(c) end
  end
  -- hidden outright and kept hidden: the list's buttons are made later (a
  -- scroll box fills itself on update) and, merely invisible, they still
  -- took the clicks over our rows
  local function keepHidden(f)
    if f == M.petTrain and M.petMode then return end -- its Train stands in ours (pet training)
    if M.petList and (f == tf.ScrollBox or f == tf.ScrollBar) then return end -- and its list ours (M:ShowPetList)
    f:Hide()
  end
  -- its close button stays: it is ours too (Skin:OwnClose in M:Build)
  local close = tf.CloseButton or (tf:GetName() and _G[tf:GetName() .. "CloseButton"])
  for _, child in ipairs(theirs) do
    if child ~= tf.skinPanel and child ~= close then
      child:SetAlpha(0)
      deaf(child)
      if not child:IsProtected() then
        child:Hide()
        child:HookScript("OnShow", keepHidden)
      end
    end
  end
  for _, region in ipairs({ tf:GetRegions() }) do
    if region:IsObjectType("FontString") then region:SetAlpha(0) end
  end
  -- Skin:Window may have kept Blizzard's title text: ours replaces it
  local name = tf:GetName()
  for _, key in ipairs({ "NameText", "TitleText", "GreetingText" }) do
    local fs = name and _G[name .. key]
    if fs then fs:SetAlpha(0) end
  end
  if tf.TitleContainer then tf.TitleContainer:SetAlpha(0) end

  tf:SetSize(size[1], size[2])
  local function keep(self)
    if self.skinSizing then return end
    local w, h = self:GetSize()
    if w ~= size[1] or h ~= size[2] then
      self.skinSizing = true; self:SetSize(size[1], size[2]); self.skinSizing = nil
    end
  end
  hooksecurefunc(tf, "SetWidth", keep)
  hooksecurefunc(tf, "SetHeight", keep)
  hooksecurefunc(tf, "SetSize", keep)
  M:Build(tf)
end

function M:Listen(tf)
  local ev = CreateFrame("Frame")
  for _, e in ipairs({ "TRAINER_SHOW", "TRAINER_UPDATE", "TRAINER_DESCRIPTION_UPDATE", "TRAINER_CLOSED", "PLAYER_MONEY",
    "GET_ITEM_INFO_RECEIVED", "BAG_UPDATE_DELAYED", "SKILL_LINES_CHANGED", "ADDON_ACTION_FORBIDDEN",
    "UNIT_PET_TRAINING_POINTS" }) do
    pcall(ev.RegisterEvent, ev, e)
  end
  local pending
  local function soon()
    if pending then return end
    pending = true
    C_Timer.After(0, function() pending = nil; ns:SafeCall("Trainer:refresh", M.Refresh, M) end)
  end
  ev:SetScript("OnEvent", function(_, e, addon)
    -- Train all buys with our own BuyTrainerService calls; where the game
    -- protects it, stop and offer only Train (secure) for the session
    if e == "ADDON_ACTION_FORBIDDEN" then
      if addon == "Shards_Interface" and M.queue then
        M.queue, M.waiting, M.noTrainAll = nil, nil, true
        soon()
      end
      return
    end
    if e == "TRAINER_CLOSED" then
      M.queue, M.waiting = nil, nil
      M:Blank()
      ns:SafeCall("Trainer:filters", M.RestoreFilters, M)
      return
    end
    if not tf:IsShown() then return end
    -- another trainer while the window stayed open: start clean
    if e == "TRAINER_SHOW" then
      M:Blank()
      ns:SafeCall("Trainer:filters", M.OpenFilters, M)
      ns:SafeCall("Trainer:refresh", M.Refresh, M)
    end
    -- Train all: the purchase we wait for landed; the next one shortly
    -- (other updates while nothing is pending don't start another)
    if e == "TRAINER_UPDATE" and M.queue and M.waiting then
      M.waiting = nil
      C_Timer.After(0.2, function() ns:SafeCall("Trainer:all", M.TrainNext, M) end)
    end
    soon()
  end)
  -- a click on Blizzard's list (pet training): our detail and Train follow
  if type(_G.ClassTrainer_SetSelection) == "function" then
    hooksecurefunc("ClassTrainer_SetSelection", function() if tf:IsShown() then soon() end end)
  end
  -- its list back on our spot after each of its updates (M:PlacePetList)
  if type(_G.ClassTrainerFrame_Update) == "function" then
    hooksecurefunc("ClassTrainerFrame_Update", function() ns:SafeCall("Trainer:petPlace", M.PlacePetList, M) end)
  end
  -- each row Blizzard fills, dressed as ours (M:DressPetRow)
  if type(_G.ClassTrainerFrame_InitServiceButton) == "function" then
    hooksecurefunc("ClassTrainerFrame_InitServiceButton", function(b)
      ns:SafeCall("Trainer:petRow", M.DressPetRow, M, b)
    end)
  end
  tf:HookScript("OnHide", function() M:Blank() end)
  tf:HookScript("OnShow", function()
    if not M.blank then M:Blank() end
    M.shownAt = GetTime()
    wipe(asked)
    ns:SafeCall("Trainer:filters", M.OpenFilters, M)
    -- drawn now, in the frame it shows (not a frame later), and again when
    -- the game's update arrives
    ns:SafeCall("Trainer:refresh", M.Refresh, M)
    soon()
  end)
  if tf:IsShown() then
    ns:SafeCall("Trainer:filters", M.OpenFilters, M)
    soon()
  end
end

-- /shards trainer: what the window sees (to find trouble on a build)
function M:Report()
  local tf = _G.ClassTrainerFrame
  if not tf then return ns:Print("trainer: not loaded (visit a trainer first)") end
  local w, h = tf:GetSize()
  ns:Print(("trainer %.0fx%.0f shown=%s services=%d filter=%s"):format(Plain(w) or -1, Plain(h) or -1,
    tostring(tf:IsShown()), call(GetNumTrainerServices) or -1, tostring(self.filter)))
  local f = {}
  for _, t in ipairs(TYPES) do f[#f + 1] = t .. "=" .. tostring(call(GetTrainerServiceTypeFilter, t)) end
  ns:Print("filters " .. table.concat(f, " "))
  -- the Train button's view: trainer type, points, whose selection is whose
  local tb = blizzardTrainButton(tf)
  ns:Print(("type=%s pet=%s points=%s selection game=%s blizzard=%s ours=%s trainButton=%s enabled=%s"):format(
    tostring(C_Trainer and C_Trainer.GetTrainerType and call(C_Trainer.GetTrainerType)), tostring(isPet()),
    tostring(petPoints()), tostring(call(GetTrainerSelectionIndex)), tostring(blizzardSelection(tf)),
    tostring(self.current and self.current.index), tostring(tb ~= nil), tostring(tb and tb:IsEnabled())))
  -- the game's raw answers for the first services (what the list is built from)
  for i = 1, math.min(6, call(GetNumTrainerServices) or 0) do
    local ok, n, r = pack(pcall(GetTrainerServiceInfo, i))
    local parts = {}
    for j = 1, n do parts[j] = tostring(r[j]) end
    local _, _, kind = serviceInfo(i)
    ns:Print(("#%d ok=%s [%s] -> kind=%s level=%s"):format(i, tostring(ok), table.concat(parts, " | "),
      tostring(kind), tostring(call(GetTrainerServiceLevelReq, i))))
  end
  self:Collect()
  self:Lines()
  if self.counts then
    ns:Print(("available=%d upcoming=%d known=%d profession=%s"):format(self.counts.available, self.counts.upcoming,
      self.counts.known, self.profession and (self.profession.name .. " " .. self.profession.rank .. "/" .. self.profession.max) or "no"))
  end
  local s = self.current
  if s then
    local reagents = self:Reagents(s)
    ns:Print(("selected #%d %s %s itemLink=%s reagents=%d"):format(s.index, s.name, s.rank or "",
      tostring(call(GetTrainerServiceItemLink, s.index) ~= nil), reagents and #reagents or 0))
    -- a reagent without an icon: does the game tell us the recipe behind the service
    local data, r2 = call(C_TooltipInfo.GetTrainerService, s.index), schematicOf(s)
    ns:Print(("  tooltip type=%s id=%s recipe=%s"):format(tostring(data and data.type), tostring(data and data.id),
      tostring(r2 and r2.recipeID)))
    -- why Train is on or off for it: our check, then Blizzard's own view
    local ok, n, r = pack(pcall(GetTrainerServiceInfo, s.index))
    local parts = {}
    for j = 1, n do parts[j] = tostring(r[j]) end
    ns:Print(("  raw [%s] status=%s cost=%s have=%s queue=%s petList=%s"):format(table.concat(parts, " | "),
      tostring(s.status), tostring(s.cost), tostring(money()), tostring(self.queue ~= nil), tostring(self.petList)))
    ns:Print(("  blizzard selectedService=%s map=%s mapped=%s button shown=%s alpha=%s mouse=%s petMode=%s"):format(
      tostring(tf.selectedService), tostring(tf.displayIndexToSkillIndex ~= nil),
      tostring(tf.displayIndexToSkillIndex and tf.selectedService and tf.displayIndexToSkillIndex[tf.selectedService]),
      tostring(tb and tb:IsShown()), tostring(tb and tb:GetAlpha()), tostring(tb and tb:IsMouseEnabled()),
      tostring(self.petMode)))
  end
end

function M:OnEnable()
  ns.TrainerSkin = self -- /shards trainer
  Skin:Register("trainer", "Trainer (our list, Train all)", function() return M:BuildSkin() end, "Blizzard_TrainerUI")
end
