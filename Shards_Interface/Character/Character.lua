local ns = Shards -- the core's namespace (this file is part of a load-on-demand pack)

-- Character: the Character tab of Blizzard's character window, on the kit
-- (canvas "Shards character window", direction B). Like the trainer,
-- Blizzard's CharacterFrame stays (the UI panel the game opens and closes,
-- Escape and the key binding included); while its Character tab shows, our
-- window covers it:
--
--   rail        Character · Reputation · Skills · Honor · Currency · Pet: the
--               other tabs are Blizzard's own for now (ToggleCharacter)
--   header      name (class colour), surname, title; level, race, class,
--               guild; XP bar with rested
--   slots       16 around the model + weapons: icon, name in its quality
--               colour, one status line (ilvl · type, low durability,
--               upgrade waiting in the bags); drag, drop and modified clicks
--               behave as on Blizzard's slots; click: what else fits
--   model       the player, drag to turn, wheel to zoom
--   side pane   Stats (ordered by role, what each stat does on hover) ·
--               Sets (equip, save, rename, delete) · Titles; a selected slot
--               shows its bag candidates with Item comparison's verdicts
--   footer      item level · durability · repair cost · upgrades in bags

local Theme, Kit, Skin = ns.Theme, ns.Kit, ns.Skin
local Plain = ns.Compat.Plain
local D = ns.CharacterData
local call = D.call
local ICONS = Kit.ICONS

local W, H = 1000, 600
local RAIL_W, TITLE_H, HEAD_H, FOOT_H = 52, 32, 56, 40
local DOLL_W = 628
local PANE_W = W - RAIL_W - DOLL_W
local SLOT_W, SLOT_H, SLOT_GAP = 200, 40, 6
local INNER = PANE_W - 28 -- pane content width
local QUESTION = [[Interface\Icons\INV_Misc_QuestionMark]]

local M = { pane = "stats", mode = "char", tabs = {} }
-- what the window says about using it (CharacterPad.lua has its own words)
M.words = {
  upgrade = "A better one is in your bags: click to compare",
  worn = "Click: what else fits · Drag: move it",
  empty = "Click: what fits from your bags",
  model = "Drag to turn · wheel to zoom",
  stats = "Hover a stat",
  setHint = "Right-click: save into it, rename, delete",
  sets = "Sets switch only out of combat. Right-click a set to save into it, rename or delete it.",
  coins = "Eye: shown under your bags",
}
ns.CharacterUI = M -- the other tabs (CharacterTabs.lua) add to it

--------------------------------------------------------------------------
-- Small pieces
--------------------------------------------------------------------------

local function paint(tex, key, alpha)
  local r, g, b, a = Theme:Color(key)
  tex:SetColorTexture(r, g, b, alpha or a or 1)
end

local function textColor(fs, key) fs:SetTextColor(Theme:Color(key or "text")) end

local function qualityColor(q)
  if not q then return Theme:Color("text") end
  return ns.Look:Readable(Kit.QualityRGB(q))
end

-- a number we could read as text; else the raw (maybe secret) value
local function setValue(fs, text, raw)
  if text then fs:SetText(text)
  elseif raw ~= nil then fs:SetText(raw)
  else fs:SetText("–") end
end

local function fs(parent, size, weight, justify)
  local f = Theme:CreateFontString(parent, size, "OVERLAY", nil, weight or "semibold")
  f:SetJustifyH(justify or "LEFT")
  f:SetWordWrap(false)
  return f
end

local function caps(parent)
  local f = fs(parent, 11, "heading")
  textColor(f, "caption")
  return f
end

local function short(n)
  n = Plain(n)
  if not n then return nil end
  if n >= 10000 then return string.format("%.1fk", n / 1000) end
  return tostring(math.floor(n + 0.5))
end

-- "ilvl 62 · Plate", of what D:Worn gives
local function itemLine(w)
  local parts = {}
  if w.ilvl and w.ilvl > 1 then parts[#parts + 1] = "ilvl " .. w.ilvl end
  if w.kind then parts[#parts + 1] = w.kind end
  return table.concat(parts, " · ")
end

-- shared with the other tabs and the inspect window
M.util = { itemLine = itemLine, paint = paint, textColor = textColor, qualityColor = qualityColor, setValue = setValue, fs = fs, caps = caps, short = short }
M.C = { W = W, H = H, DOLL_W = DOLL_W, RAIL_W = RAIL_W, TITLE_H = TITLE_H, HEAD_H = HEAD_H, FOOT_H = FOOT_H }

--------------------------------------------------------------------------
-- Slots
--------------------------------------------------------------------------

-- on: chosen, or lit for a targeting cursor
local function paintSlotAs(b, on)
  paint(b.bg, (on or b.hover) and "rowHover" or "slot")
  b.bg:SetAlpha(b.worn and 1 or 0.6)
  ns.Look:Fade(b.bg, b.side == "r")
  if on then paint(b.bar, "focus") end
  b.bar:SetShown(on and true or false)
end
M.util.paintSlot = paintSlotAs

local function paintSlot(b)
  -- while a targeting cursor is up: true = it can go here, false = not, nil = we can't tell
  local fit = M.fits and b.slot and M.fits[b.slot.id]
  paintSlotAs(b, fit == true or (fit == nil and M.selected and b.slot and M.selected == b.slot.id))
  b:SetAlpha(fit == false and 0.3 or 1)
end

-- how a slot looks: icon, name, one line under it (the inspect window's too)
function M:SlotFrame(parent, side, width)
  local b = CreateFrame("Button", nil, parent)
  b:SetSize(width or SLOT_W, SLOT_H)
  b.side = side
  b:RegisterForClicks("LeftButtonUp", "RightButtonUp")
  b.bg = b:CreateTexture(nil, "BACKGROUND")
  b.bg:SetAllPoints()
  b.bar = b:CreateTexture(nil, "ARTWORK")
  b.bar:SetWidth(2)
  local edge = side == "r" and "RIGHT" or "LEFT"
  b.bar:SetPoint("TOP" .. edge); b.bar:SetPoint("BOTTOM" .. edge)
  b.icon = Kit:ItemSlot(b, 36)
  b.icon:SetPoint(edge, side == "r" and -2 or 2, 0)
  local tw = (width or SLOT_W) - 54
  local j = side == "r" and "RIGHT" or "LEFT"
  local x = side == "r" and -46 or 46
  b.name = fs(b, 12, "semibold", j)
  b.name:SetWidth(tw)
  b.name:SetPoint("BOTTOM" .. edge, b, edge, x, 1)
  b.sub = fs(b, 11, "medium", j)
  b.sub:SetWidth(tw)
  b.sub:SetPoint("TOP" .. edge, b, edge, x, -2)
  b.padHome = "doll"
  return b
end

function M:SlotButton(parent, side, width)
  local b = self:SlotFrame(parent, side, width)
  b:RegisterForDrag("LeftButton")
  -- upgrade mark: a small arrow on the icon's top outer corner
  local up = CreateFrame("Frame", nil, b.icon)
  up:SetSize(14, 14)
  up:SetFrameLevel(b.icon:GetFrameLevel() + 3)
  up:SetPoint(side == "r" and "TOPLEFT" or "TOPRIGHT", side == "r" and -4 or 4, 4)
  up.bg = up:CreateTexture(nil, "BACKGROUND")
  up.bg:SetAllPoints()
  up.arrow = up:CreateTexture(nil, "OVERLAY")
  up.arrow:SetSize(10, 10)
  up.arrow:SetPoint("CENTER")
  up.arrow:SetTexture(ICONS .. "arrow")
  Theme:Paint(up, function(u) paint(u.bg, "void"); u.arrow:SetVertexColor(Theme:Color("success")) end)
  up:Hide()
  b.up = up
  Theme:Paint(b, paintSlot)
  b.padActions = function(self)
    if CursorHasItem and CursorHasItem() then return { PAD1 = { "Put here", function() self:Click("LeftButton") end } } end
    if M:Targeting() then return { PAD1 = { "Apply" } } end -- Blizzard's own slot takes it (secure, CharacterPad.lua)
    return { PAD1 = { "Choose item", function() M:PadChoose(self.slot.id) end } }
  end

  b:SetScript("OnEnter", function(self)
    self.hover = true; paintSlot(self)
    M:SlotTooltip(self)
  end)
  b:SetScript("OnLeave", function(self)
    self.hover = false; paintSlot(self)
    GameTooltip:Hide()
  end)
  b:SetScript("OnClick", function(self, button)
    local id = self.slot and self.slot.id
    if not id then return end
    local link = GetInventoryItemLink("player", id)
    if button == "LeftButton" and link and (IsShiftKeyDown() or IsControlKeyDown()) and HandleModifiedItemClick then
      HandleModifiedItemClick(link)
      return
    end
    -- a targeting cursor is Blizzard's slot's to take (M:LendSlots); from
    -- here applying it would be forbidden, so a click that lands here does nothing
    if SpellIsTargeting and SpellIsTargeting() then return end
    -- an item on the cursor: put it here (as on Blizzard's slots)
    if button == "LeftButton" and CursorHasItem and CursorHasItem() then
      call(PickupInventoryItem, id)
      return
    end
    M:Select(M.selected ~= id and id or nil)
  end)
  b:SetScript("OnDragStart", function(self)
    if self.slot and self.slot.id and self.worn then call(PickupInventoryItem, self.slot.id) end
  end)
  b:SetScript("OnReceiveDrag", function(self)
    if self.slot and self.slot.id then call(PickupInventoryItem, self.slot.id) end
  end)
  return b
end

-- A targeting cursor (poison, sharpening stone, oil, armor kit) on a slot.
-- Applying a pending spell to an equipped item is protected: from our
-- button's click the game forbids it. So while the cursor targets, each of
-- our slots lends Blizzard's own slot button (CharacterMainHandSlot...): laid
-- over ours, invisible, taking the mouse; its own untainted OnClick applies
-- it, as in Blizzard's window. Given back when targeting ends or our window
-- goes. Those buttons aren't protected, so this works in combat too.
local lent -- [Blizzard's slot button] = how it was

function M:LendSlots()
  if lent or not self.ui then return end
  lent = {}
  for _, b in ipairs(self.ui.slots) do
    local bz = b.slot and b.slot.id and _G["Character" .. b.slot.name]
    if bz and bz.GetID and bz:GetID() == b.slot.id and bz.GetNumPoints then
      local s = { points = {}, level = bz:GetFrameLevel(), alpha = Plain(bz:GetAlpha()) or 1 }
      s.w, s.h = bz:GetSize()
      for i = 1, bz:GetNumPoints() do s.points[i] = { bz:GetPoint(i) } end
      if bz.IsMouseClickEnabled then s.click = bz:IsMouseClickEnabled() end
      if bz.IsMouseMotionEnabled then s.motion = bz:IsMouseMotionEnabled() end
      lent[bz] = s
      bz:ClearAllPoints()
      bz:SetAllPoints(b)
      bz:SetFrameLevel(b:GetFrameLevel() + 10)
      bz:SetAlpha(0)
      if bz.SetMouseClickEnabled then pcall(bz.SetMouseClickEnabled, bz, true) end
      if bz.SetMouseMotionEnabled then pcall(bz.SetMouseMotionEnabled, bz, true) end
    end
  end
end

function M:ReturnSlots()
  if not lent then return end
  local list = lent
  lent = nil
  for bz, s in pairs(list) do
    bz:ClearAllPoints()
    for _, p in ipairs(s.points) do pcall(bz.SetPoint, bz, unpack(p)) end
    if s.w and s.h then pcall(bz.SetSize, bz, s.w, s.h) end
    bz:SetFrameLevel(s.level)
    bz:SetAlpha(s.alpha)
    if s.click ~= nil then pcall(bz.SetMouseClickEnabled, bz, s.click) end
    if s.motion ~= nil then pcall(bz.SetMouseMotionEnabled, bz, s.motion) end
  end
end

-- runs while our window shows: lend as targeting starts, give back as it ends
function M:WatchTargeting(ui)
  local w = CreateFrame("Frame", nil, ui)
  w:SetScript("OnUpdate", function()
    local on = M:Targeting()
    if M.mode == "char" and on then M:LendSlots() else M:ReturnSlots() end
    if on ~= (M.targetOn or false) then M:TargetingChanged() end
  end)
  ui:HookScript("OnHide", function() M:ReturnSlots() end)
end

--------------------------------------------------------------------------
-- What a targeting cursor can go on
--------------------------------------------------------------------------

-- No API says which equipped item a pending spell may target, so it's read
-- from the words of what started it: the item being used (IsCurrentItem,
-- whether from the bags, an action button or a macro) or the recipe just
-- made (Enchanting). "an item worn on the chest, legs, hands or feet", "a
-- sharp weapon", "your shield", "a bow or gun", "Enchant Bracer"... While it
-- targets, the slots it fits are lit and the rest dimmed; with nothing to
-- read, every slot stays as it is.
local ARMOR_WORDS = {
  { "head", { 1 } }, { "helm", { 1 } }, { "shoulders?", { 3 } }, { "chest", { 5 } }, { "legs?", { 7 } },
  { "boots?", { 8 } }, { "feet", { 8 } }, { "bracers?", { 9 } }, { "wrists?", { 9 } }, { "gloves?", { 10 } },
  { "hands", { 10 } }, { "rings?", { 11, 12 } }, { "cloak", { 15 } },
}
local SHARP = { [0] = true, [1] = true, [6] = true, [7] = true, [8] = true, [15] = true } -- axes, polearms, swords, daggers
local BLUNT = { [4] = true, [5] = true, [10] = true, [13] = true } -- maces, staves, fist weapons
local RANGED = { [2] = true, [3] = true, [18] = true } -- bows, guns, crossbows
local NOT_MELEE = { [2] = true, [3] = true, [16] = true, [18] = true, [19] = true } -- ranged, thrown, wands
local FISHING_POLE = 20

local function word(text, w) return text:find("%f[%a]" .. w .. "%f[%A]") ~= nil end

-- the rule in a piece of text (name and description); nil when it names no slot
local function ruleOf(text)
  if type(text) ~= "string" or text == "" then return nil end
  text = text:lower()
  local rule, any = { slots = {} }, false
  for _, w in ipairs(ARMOR_WORDS) do
    if word(text, w[1]) then
      for _, id in ipairs(w[2]) do rule.slots[id] = true end
      any = true
    end
  end
  if word(text, "shields?") then rule.shield = true; any = true end
  if word(text, "bows?") or word(text, "guns?") or word(text, "crossbows?") or word(text, "scope") then
    rule.ranged = true; any = true
  end
  -- the weapon, most precise word first ("sharp weapon damage" is sharp only)
  if word(text, "fishing pole") then rule.weapon = "fishing"
  elseif text:find("two%-hand") or text:find("%f[%w]2h%f[%W]") then rule.weapon = "twohand"
  elseif word(text, "sharp") or word(text, "sharpened") then rule.weapon = "sharp"
  elseif word(text, "blunt") then rule.weapon = "blunt"
  elseif text:find("%f[%a]weapon") then rule.weapon = "any" end
  if rule.weapon then any = true end
  return any and rule or nil
end

local getInstant = C_Item.GetItemInfoInstant

-- does the rule take what's worn in slot id?
local function fits(rule, id)
  local link = GetInventoryItemLink("player", id)
  if not link then return false end
  if rule.slots[id] then return true end
  local _, _, _, equipLoc, _, classID, subID = getInstant(link)
  if rule.shield and id == 17 and equipLoc == "INVTYPE_SHIELD" then return true end
  if classID ~= 2 then return false end -- the rest are weapons
  if rule.ranged and id == 18 and RANGED[subID] then return true end
  local w = rule.weapon
  if not w or (id ~= 16 and id ~= 17) then return false end
  if w == "fishing" then return subID == FISHING_POLE end
  if NOT_MELEE[subID] or subID == FISHING_POLE then return false end
  if w == "twohand" then return equipLoc == "INVTYPE_2HWEAPON" end
  if w == "sharp" then return SHARP[subID] == true end
  if w == "blunt" then return BLUNT[subID] == true end
  return true
end

local function spellText(spellID)
  local ok, d = pcall(C_Spell.GetSpellDescription, spellID)
  d = ok and Plain(d)
  return type(d) == "string" and d or ""
end

-- the bag item being used right now, as text
local function currentItemText()
  for bag = 0, NUM_BAG_SLOTS or 4 do
    local n = ns.Inventory and ns.Inventory.NumSlots(bag) or 0
    for slot = 1, n do
      local id = C_Container.GetContainerItemID(bag, slot)
      if id then
        local ok, cur = pcall(C_Item.IsCurrentItem, id)
        if ok and Plain(cur) then
          local okSpell, _, sid = pcall(C_Item.GetItemSpell, id)
          local spellID = okSpell and Plain(sid)
          return (Plain(C_Item.GetItemNameByID(id)) or "") .. "\n" .. (spellID and spellText(spellID) or "")
        end
      end
    end
  end
end

-- the recipe just made (an enchant), as text: noted by the craft hooks
local crafted -- { text, time }

function M:HookCrafts()
  if self.craftHooks then return end
  self.craftHooks = true
  hooksecurefunc(C_TradeSkillUI, "CraftRecipe", function(recipeID)
    local info = C_TradeSkillUI.GetRecipeInfo(recipeID)
    crafted = { text = ((info and info.name) or "") .. "\n" .. spellText(recipeID), time = GetTime() }
  end)
end

function M:Targeting()
  return SpellIsTargeting and SpellIsTargeting() and true or false
end

-- what the cursor targets now: the rule, or nil
function M:TargetRule()
  local rule = ruleOf(currentItemText())
  if not rule and crafted and GetTime() - crafted.time < 2 then rule = ruleOf(crafted.text) end
  return rule
end

-- targeting started, changed or ended: light the slots it fits, and turn an
-- open window to its Character tab when it can go on something worn
function M:TargetingChanged()
  local on = self:Targeting()
  self.targetOn = on
  local rule = on and self:TargetRule() or nil
  local fitsAny = false
  if rule then
    self.fits = {}
    for _, b in ipairs(self.ui and self.ui.slots or {}) do
      local id = b.slot and b.slot.id
      if id then
        self.fits[id] = fits(rule, id)
        fitsAny = fitsAny or self.fits[id]
      end
    end
  else
    self.fits = nil
  end
  for _, b in ipairs(self.ui and self.ui.slots or {}) do paintSlot(b) end
  if fitsAny then
    self:OpenForTarget()
  end
end

function M:ToCharacterTab() self.switchTo("PaperDollFrame") end

local function openOnTarget()
  local db = M.module and M.module.db
  return not (db and db.openOnTarget == false)
end

-- The closed window is opened by the game, never by us: ToggleCharacter from our
-- code runs its OnShow tainted, which compares the player's secret health
-- (TextStatusBar). The game opens it itself on ENCHANT_SPELL_SELECTED, but on
-- this client only for an item used from the bags. The event comes while the
-- item is being used, too late to say so then: so the source is kept at "bags"
-- (a secure delegate of Blizzard's), except while trading (the trade slot).
local trading
function M:MarkSource()
  if openOnTarget() and not trading then ItemButtonUtil.MarkItemSelectionFromBag() end
end

function M:HookTargetSource()
  local function mark() M:MarkSource() end
  for _, name in ipairs({ "ClearPendingItemSelectionSource", "ConsumePendingItemSelectionSource", "MarkItemSelectionFromActionBarItem" }) do
    hooksecurefunc(ItemButtonUtil, name, mark)
  end
  local trade = CreateFrame("Frame")
  trade:RegisterEvent("TRADE_SHOW")
  trade:RegisterEvent("TRADE_CLOSED")
  trade:SetScript("OnEvent", function(_, event)
    trading = event == "TRADE_SHOW"
    ItemButtonUtil.ClearPendingItemSelectionSource() -- marked again by the hook, unless trading
  end)
  mark()
end

-- the window is open on another tab: to the Character tab, to take the cursor
function M:OpenForTarget()
  if not openOnTarget() or trading then return end
  C_Timer.After(0, function()
    local cf = _G.CharacterFrame
    if not (cf and cf:IsShown() and self:Targeting()) then return end
    if self.mode ~= "char" then ns:SafeCall("Character:target", M.ToCharacterTab, self) end
  end)
end

function M:TipOwner(b) GameTooltip:SetOwner(b, b.side == "r" and "ANCHOR_LEFT" or "ANCHOR_RIGHT") end

-- the tooltip's last line
function M:TipHint(b, upgrade)
  if upgrade then return end
  local r, g, bl = Theme:Color("textMuted")
  GameTooltip:AddLine(b.worn and self.words.worn or self.words.empty, r, g, bl, true)
end

function M:SlotTooltip(b)
  local id = b.slot and b.slot.id
  if not id then return end
  self:TipOwner(b)
  if not (b.worn and pcall(GameTooltip.SetInventoryItem, GameTooltip, "player", id)) then
    GameTooltip:SetText(b.slot.label, Theme:Color("text"))
  end
  if D.ups and D.ups[id] then
    local r, g, bl = Theme:Color("success")
    GameTooltip:AddLine(self.words.upgrade, r, g, bl, true)
  end
  self:TipHint(b, D.ups and D.ups[id])
  GameTooltip:Show()
end

local function twoHanderWorn(unit)
  local mh = Plain(GetInventoryItemLink(unit or "player", 16))
  if not mh then return false end
  local getInstant = C_Item.GetItemInfoInstant
  return select(4, getInstant(mh)) == "INVTYPE_2HWEAPON"
end
M.util.twoHanderWorn = twoHanderWorn

function M:FillSlot(b)
  local s = b.slot
  local w = D:Worn(s.id)
  b.worn = w
  local up = D.ups and D.ups[s.id]
  b.icon:SetItem((w and w.icon) or s.empty or QUESTION, w and w.quality, w and w.count)
  b.icon.icon:SetDesaturated(not w)
  b.icon.icon:SetAlpha(w and 1 or 0.45)
  b.up:SetShown(up ~= nil)
  local sub, subKey
  if w then
    b.name:SetText(w.name or (w.link and w.link:match("%[(.-)%]")) or s.label)
    b.name:SetTextColor(qualityColor(w.quality))
    local pct = w.dur and w.durMax and (w.dur / w.durMax * 100)
    if w.dur == 0 then sub, subKey = "Broken · repair it", "danger"
    elseif pct and pct < 25 then sub, subKey = string.format("Durability %d%% · repair soon", pct), "danger"
    elseif up then sub, subKey = "Better one in your bags", "success"
    elseif w.count then sub, subKey = w.count .. " left", (w.count < 200 and "warning" or "textMuted")
    else
      sub, subKey = itemLine(w), "textMuted"
    end
  else
    b.name:SetText(s.label)
    textColor(b.name, "textMuted")
    if s.id == 17 and twoHanderWorn() then sub, subKey = "Two-hander equipped", "textMuted"
    elseif up then sub, subKey = "Empty · a fit in your bags", "success"
    else sub, subKey = "Empty", "textMuted" end
  end
  b.sub:SetText(sub or "")
  textColor(b.sub, subKey)
  paintSlot(b)
end

--------------------------------------------------------------------------
-- The model: drag to turn, wheel to zoom
--------------------------------------------------------------------------

-- a model box for a unit ("player", "pet"): drag to turn, wheel to zoom.
-- Zoom moves the model towards the camera and down a little, so the chest
-- and face come to the middle (0 = the whole body). Portrait zoom does
-- nothing on this client's PlayerModel. Zoom and facing are put back after
-- the model reloads, which resets them.
local ZOOM_MAX, ZOOM_STEP = 1, 0.1
local ZOOM_NEAR, ZOOM_DROP = 2.2, 0.6 -- yards forward and down at full zoom

local function applyView(m)
  pcall(m.SetFacing, m, m.facing or 0)
  local z = m.zoom or 0
  pcall(m.SetPosition, m, z * ZOOM_NEAR, 0, -z * ZOOM_DROP)
end

function M:BuildModel(parent, unit)
  local box = CreateFrame("Frame", nil, parent)
  box.unit = unit or "player"
  -- a soft dark spot behind them and a shadow under their feet: no box, no edge
  local function spot(alpha)
    local t = box:CreateTexture(nil, "BACKGROUND")
    t:SetTexture(Theme.media.path .. "spot")
    t:SetVertexColor(0, 0, 0, alpha)
    return t
  end
  spot(0.8):SetAllPoints()
  local floor = spot(0.85)
  floor:SetPoint("BOTTOM", 0, 16)
  floor:SetSize(150, 34)
  local ok, m = pcall(CreateFrame, "PlayerModel", nil, box)
  if ok and m then
    m:SetPoint("TOPLEFT", 4, -4)
    m:SetPoint("BOTTOMRIGHT", -4, 18)
    m:EnableMouse(true)
    m:EnableMouseWheel(true)
    m.facing, m.zoom = 0, 0
    m:SetScript("OnMouseDown", function(self) self.turnFrom = GetCursorPosition() end)
    m:SetScript("OnMouseUp", function(self) self.turnFrom = nil end)
    m:SetScript("OnHide", function(self) self.turnFrom = nil end)
    m:SetScript("OnUpdate", function(self)
      if not self.turnFrom then return end
      local x = GetCursorPosition()
      self.facing = self.facing + (x - self.turnFrom) * 0.012
      self.turnFrom = x
      pcall(self.SetFacing, self, self.facing)
    end)
    m:SetScript("OnMouseWheel", function(self, delta)
      self.zoom = math.max(0, math.min(ZOOM_MAX, (self.zoom or 0) + delta * ZOOM_STEP))
      applyView(self)
    end)
    -- the model reports when it has loaded: the view goes back on then
    pcall(m.SetScript, m, "OnModelLoaded", applyView)
    box.model = m
  end
  box.hint = fs(box, 10, "medium", "CENTER")
  box.hint:SetPoint("BOTTOM", 0, 6)
  box.hint:SetText(box.unit == "pet" and self.words.petModel or self.words.model)
  textColor(box.hint, "textMuted")
  return box
end

-- a step of turning (dx) or zooming (dy)
function M:NudgeModel(box, dx, dy)
  local m = box and box.model
  if not m then return end
  m.facing = (m.facing or 0) + dx * 0.25
  m.zoom = math.max(0, math.min(ZOOM_MAX, (m.zoom or 0) + dy * ZOOM_STEP))
  applyView(m)
end

-- (re)load a model box's unit; false when there's no such unit
function M:SetModelUnit(box)
  local m = box and box.model
  if not m then return false end
  if not UnitExists(box.unit) then pcall(m.ClearModel, m); return false end
  pcall(m.SetUnit, m, box.unit)
  applyView(m)
  return true
end

function M:RefreshModel()
  self:SetModelUnit(self.ui and self.ui.model)
end

--------------------------------------------------------------------------
-- The side pane
--------------------------------------------------------------------------

local function pool(list, make)
  return function(i)
    local x = list[i]
    if not x then x = make(); list[i] = x end
    return x
  end
end

function M:BuildPane(pane)
  self:BuildPaneTabs(pane, { { "stats", "Stats" }, { "sets", "Sets" }, { "titles", "Titles" } })
  self:BuildPaneBody(pane)
end

-- The pane's parts below serve the inspect window too (Inspect/Inspect.lua): `view` is the
-- window they are for, with its own ui, pane, selected, Refresh and Help.
-- a tab is as wide as its word. Measured each time they are painted: a font's first text has no width yet.
function M.FitTabs(pane)
  for _, c in ipairs(pane.tabs) do
    local w = Plain(c.text:GetStringWidth()) or 0
    c:SetWidth(w > 0 and w + 24 or 64)
  end
end

function M:BuildPaneTabs(pane, defs)
  local view = self
  pane.tabs = {}
  local prev
  for _, def in ipairs(defs) do
    local c = CreateFrame("Button", nil, pane)
    c:SetHeight(30)
    c.key = def[1]
    c.text = fs(c, 12, "heading", "CENTER")
    c.text:SetPoint("CENTER")
    c.text:SetText(def[2])
    c.line = c:CreateTexture(nil, "OVERLAY")
    c.line:SetHeight(2)
    c.line:SetPoint("BOTTOMLEFT", 8, 0)
    c.line:SetPoint("BOTTOMRIGHT", -8, 0)
    c:SetScript("OnEnter", function(self) self.hover = true; view:PaintTabs() end)
    c:SetScript("OnLeave", function(self) self.hover = false; view:PaintTabs() end)
    c:SetScript("OnClick", function(self) view.pane = self.key; view.selected = nil; view:Refresh() end)
    if prev then c:SetPoint("LEFT", prev, "RIGHT", 2, 0) else c:SetPoint("TOPLEFT", 8, -5) end
    prev = c
    table.insert(pane.tabs, c)
  end
  M.FitTabs(pane)
  C_Timer.After(0, function() M.FitTabs(pane) end)
  pane.tabLine = Kit:Divider(pane)
  pane.tabLine:SetPoint("TOPLEFT", 0, -40)
  pane.tabLine:SetPoint("TOPRIGHT", 0, -40)
end

function M:BuildPaneBody(pane)
  local view = self
  local sheet = ns.Look:Sheet(pane, -4, -6, -8, -4) -- the skin's parchment: no plates on it, dots to the numbers
  -- help line (stats): what the hovered stat does
  pane.help = Theme:CreateFontString(pane, 11, "OVERLAY", nil, "medium")
  pane.help:SetJustifyH("LEFT")
  pane.help:SetJustifyV("TOP")
  pane.help:SetPoint("BOTTOMLEFT", 14, 8)
  pane.help:SetPoint("BOTTOMRIGHT", -14, 8)
  pane.help:SetHeight(62) -- up to four lines (what a stat does can run long)
  pane.help:SetSpacing(2)
  textColor(pane.help, "textSecondary")
  pane.helpLine = Kit:Divider(pane)
  pane.helpLine:SetPoint("BOTTOMLEFT", 0, 78)
  pane.helpLine:SetPoint("BOTTOMRIGHT", 0, 78)

  -- scrolling content
  local sf = CreateFrame("ScrollFrame", nil, pane)
  sf:EnableMouseWheel(true)
  local child = CreateFrame("Frame", nil, sf)
  child:SetSize(INNER, 10)
  sf:SetScrollChild(child)
  sf:SetScript("OnMouseWheel", function(self, delta)
    local max = math.max(0, (Plain(child:GetHeight()) or 0) - (Plain(self:GetHeight()) or 0))
    self:SetVerticalScroll(math.max(0, math.min(max, self:GetVerticalScroll() - delta * 40)))
  end)
  pane.scroll, pane.child = sf, child

  -- pools
  local P = {}
  pane.P = P
  P.labels = {}
  P.label = pool(P.labels, function() return caps(child) end)
  P.texts = {}
  P.text = pool(P.texts, function()
    local f = Theme:CreateFontString(child, 11, "OVERLAY", nil, "medium")
    f:SetJustifyH("LEFT")
    f:SetWordWrap(true)
    return f
  end)
  P.attrs = {}
  P.attr = pool(P.attrs, function()
    local c = CreateFrame("Frame", nil, child)
    c:SetSize(math.floor((INNER - 8) / 5), 40)
    c.bg = c:CreateTexture(nil, "BACKGROUND"); c.bg:SetAllPoints()
    Theme:Paint(c.bg, function(t) paint(t, "row") end)
    c.bg:SetShown(not sheet)
    c.k = fs(c, 10, "semibold", "CENTER"); c.k:SetPoint("TOP", 0, -6)
    textColor(c.k, "textSecondary")
    c.v = fs(c, 15, "semibold", "CENTER"); c.v:SetPoint("BOTTOM", 0, 5)
    c:EnableMouse(true)
    c.padInfo, c.padClip, c.padHome = true, true, "pane"
    c:SetScript("OnEnter", function(self) if self.name then ns.Hint:Show(self, self.name, self.hint) end end)
    c:SetScript("OnLeave", function(self) ns.Hint:Hide(self) end)
    return c
  end)
  P.rows = {}
  P.row = pool(P.rows, function()
    local r = CreateFrame("Button", nil, child)
    r:SetHeight(22)
    r.padInfo, r.padShape, r.padClip, r.padHome = true, "row", true, "pane"
    r.bg = r:CreateTexture(nil, "BACKGROUND"); r.bg:SetAllPoints()
    local function p(self)
      paint(self.bg, self.hover and "rowHover" or "row")
      self.bg:SetShown(self.hover or not sheet)
      textColor(self.k, self.hover and sheet and "text" or "textSecondary")
    end
    r.k = fs(r, 12, "medium"); r.k:SetPoint("LEFT", 10, 0)
    Theme:Paint(r, p)
    r.v = fs(r, 12, "semibold", "RIGHT"); r.v:SetPoint("RIGHT", -10, 0)
    ns.Look:Leader(r, r.k, r.v)
    r:SetScript("OnEnter", function(self) self.hover = true; p(self); view:Help(self.help) end)
    r:SetScript("OnLeave", function(self) self.hover = false; p(self); view:Help(nil) end)
    return r
  end)
  P.chips = {}
  P.chip = pool(P.chips, function()
    local c = CreateFrame("Frame", nil, child)
    c:SetSize(math.floor((INNER - 8) / 5), 22)
    c.bg = c:CreateTexture(nil, "BACKGROUND"); c.bg:SetAllPoints()
    Theme:Paint(c.bg, function(t) paint(t, "row") end)
    c.bg:SetShown(not sheet)
    c.t = fs(c, 10, "semibold", "CENTER"); c.t:SetPoint("CENTER")
    c:EnableMouse(true)
    c.padInfo, c.padClip, c.padHome = true, true, "pane"
    c:SetScript("OnEnter", function(self) if self.name then ns.Hint:Show(self, self.name) end end)
    c:SetScript("OnLeave", function(self) ns.Hint:Hide(self) end)
    return c
  end)
  -- cards: icon, name, a second line, a button (sets, candidates, worn)
  P.cards = {}
  P.card = pool(P.cards, function()
    local c = CreateFrame("Button", nil, child)
    c:RegisterForClicks("LeftButtonUp", "RightButtonUp")
    c.padInfo, c.padShape, c.padClip, c.padHome = true, "row", true, "pane"
    c.padActions = function(self) -- A: its button; Y: its right-click menu
      local a = {}
      if self.btn:IsShown() and self.btn.run then a.PAD1 = { self.padVerb or "Equip", self.btn.run } end
      if self.menu then a.PAD4 = { "More", function() self.menu(self) end } end
      return a
    end
    c.bg = c:CreateTexture(nil, "BACKGROUND"); c.bg:SetAllPoints()
    c.bar = c:CreateTexture(nil, "ARTWORK"); c.bar:SetWidth(2)
    c.bar:SetPoint("TOPLEFT"); c.bar:SetPoint("BOTTOMLEFT")
    local function p(self)
      paint(self.bg, (self.hover or self.on) and "rowHover" or "row")
      paint(self.bar, "focus")
      self.bar:SetShown(self.on and true or false)
    end
    c.Paint = p
    Theme:Paint(c, p)
    c.slot = Kit:ItemSlot(c, 36)
    c.slot:SetPoint("TOPLEFT", 4, -4)
    c.btn = Kit:Button(c, "Equip", "primary", function(b) if b.run then b.run() end end, 64)
    c.btn:SetHeight(24)
    c.btn:SetPoint("TOPRIGHT", -8, -10)
    c.name = fs(c, 12, "semibold")
    -- fixed widths: between the icon and the button
    c.name:SetPoint("TOPLEFT", c.slot, "TOPRIGHT", 10, -3)
    c.name:SetWidth(INNER - 4 - 36 - 10 - 80)
    c.sub = fs(c, 11, "semibold")
    c.sub:SetPoint("TOPLEFT", c.name, "BOTTOMLEFT", 0, -3)
    c.sub:SetWidth(INNER - 4 - 36 - 10 - 80)
    c.note = Theme:CreateFontString(c, 11, "OVERLAY", nil, "medium")
    c.note:SetJustifyH("LEFT")
    c.note:SetWordWrap(true)
    c.note:SetPoint("TOPLEFT", 50, -44)
    c.note:SetWidth(INNER - 60) -- fixed, so its height can be measured before it's placed
    textColor(c.note, "textSecondary")
    c:SetScript("OnEnter", function(self)
      self.hover = true; p(self)
      if self.link then self.tipHow = ns.Hint:ShowLink(self, self.link)
      elseif self.title then ns.Hint:Show(self, self.title, self.hint) end
    end)
    c:SetScript("OnLeave", function(self)
      self.hover = false; p(self)
      ns.Hint:HideLink(self, self.tipHow); self.tipHow = nil
      ns.Hint:Hide(self)
    end)
    c:SetScript("OnClick", function(self, button)
      if button == "RightButton" and self.menu then return self.menu(self) end
      if self.link and (IsShiftKeyDown() or IsControlKeyDown()) and HandleModifiedItemClick then HandleModifiedItemClick(self.link) end
    end)
    return c
  end)
  P.buttons = {}
  P.button = pool(P.buttons, function()
    local b = Kit:Button(child, "", "secondary", function(self) if self.run then self.run() end end)
    b.padHome = "pane"
    return b
  end)
  P.checks = {}
  P.check = pool(P.checks, function()
    local r = CreateFrame("Button", nil, child)
    r:SetHeight(30)
    r.padShape, r.padClip, r.padHome = "row", true, "pane"
    r.padActions = function(self) return { PAD1 = { "Use this title", function() self.run() end } } end
    r.bg = r:CreateTexture(nil, "BACKGROUND"); r.bg:SetAllPoints()
    r.bar = r:CreateTexture(nil, "ARTWORK"); r.bar:SetWidth(2)
    r.bar:SetPoint("TOPLEFT"); r.bar:SetPoint("BOTTOMLEFT")
    local function p(self)
      paint(self.bg, (self.hover or self.on) and "rowHover" or "row")
      paint(self.bar, "focus"); self.bar:SetShown(self.on and true or false)
      self.mark:SetShown(self.on and true or false)
    end
    r.mark = r:CreateTexture(nil, "OVERLAY")
    r.mark:SetSize(12, 12)
    r.mark:SetPoint("LEFT", 10, 0)
    r.mark:SetTexture(ICONS .. "check")
    r.t = fs(r, 12, "semibold"); r.t:SetPoint("LEFT", 30, 0); r.t:SetPoint("RIGHT", -10, 0)
    Theme:Paint(r, p)
    r.Paint = p
    r:SetScript("OnEnter", function(self) self.hover = true; p(self) end)
    r:SetScript("OnLeave", function(self) self.hover = false; p(self) end)
    r:SetScript("OnClick", function(self) if self.run then self.run() end end)
    return r
  end)
  -- kind (the list's name) -> its maker
  P.get = { labels = P.label, texts = P.text, attrs = P.attr, rows = P.row, chips = P.chip,
    cards = P.card, buttons = P.button, checks = P.check }
end

function M:PaintTabs()
  M.FitTabs(self.ui.pane)
  for _, c in ipairs(self.ui.pane.tabs) do
    local on = c.key == self.pane
    textColor(c.text, (on or c.hover) and "text" or "textSecondary")
    paint(c.line, "tabLine")
    c.line:SetShown(on)
  end
end

local function defaultHelp()
  return M.words.stats
    .. " to see what it does. What matters for your role comes first; the other attributes are dimmed."
end

function M:Help(text)
  local pane = self.ui.pane
  pane.help:SetText(text or defaultHelp())
end

-- Fill the pane: hide every pooled piece, then fill(take, place, label, note) lays out
-- from the top. swap: a slot is chosen (no tabs); help: the line at the bottom shows.
function M:LayPane(swap, help, fill)
  local pane = self.ui.pane
  local P, child = pane.P, pane.child
  for _, key in ipairs({ "labels", "texts", "attrs", "rows", "chips", "cards", "buttons", "checks" }) do
    for _, x in ipairs(P[key]) do x:Hide() end
  end
  for _, key in ipairs({ "roleBtn", "roleText", "swapTitle", "swapCount" }) do
    if pane[key] then pane[key]:Hide() end
  end
  for _, c in ipairs(pane.tabs) do c:SetShown(not swap) end
  -- the same page drawn again (a stat or a bag changed) stays where it was scrolled
  local page = tostring(self.selected or self.pane)
  local scroll = page == pane.page and pane.scroll:GetVerticalScroll() or 0
  pane.page = page
  pane.tabLine:SetShown(not swap)
  pane.help:SetShown(help)
  pane.helpLine:SetShown(help)
  pane.scroll:ClearAllPoints()
  pane.scroll:SetPoint("TOPLEFT", 14, swap and -12 or -50)
  pane.scroll:SetPoint("BOTTOMRIGHT", -14, help and 84 or 8)
  if help then self:Help(nil) end
  self:PaintTabs()

  local y = 0
  local n = {}
  local function take(kind) n[kind] = (n[kind] or 0) + 1; return P.get[kind](n[kind]) end
  local function place(region, height, gap, x, width)
    y = y + (gap or 0)
    region:ClearAllPoints()
    region:SetPoint("TOPLEFT", child, "TOPLEFT", x or 0, -y)
    if width then region:SetWidth(width) else region:SetPoint("TOPRIGHT", child, "TOPRIGHT", 0, -y) end
    if height then region:SetHeight(height) end
    region:Show()
    y = y + (height or 0)
  end
  local function label(text, gap)
    local l = take("labels")
    l:SetText(text:upper())
    place(l, 14, gap)
  end
  local function note(text, gap)
    local t = take("texts")
    t:SetText(text)
    textColor(t, "textMuted")
    t:ClearAllPoints()
    t:SetWidth(INNER)
    t:SetPoint("TOPLEFT", child, "TOPLEFT", 0, -(y + (gap or 0)))
    t:Show()
    y = y + (gap or 0) + (Plain(t:GetStringHeight()) or 14)
  end

  fill(take, place, label, note)

  -- y as the fills left it: they call place, which moves it
  child:SetHeight(math.max(10, y))
  pane.scroll:SetVerticalScroll(math.max(0, math.min(scroll, y - (Plain(pane.scroll:GetHeight()) or 0))))
  self.paneY = y
end

function M:FillPane()
  local swap = self.selected ~= nil
  self:LayPane(swap, not swap and self.pane == "stats", function(take, place, label, note)
    if swap then self:FillSwap(take, place, label, note)
    elseif self.pane == "stats" then self:FillStats(take, place, label)
    elseif self.pane == "sets" then self:FillSets(take, place, note)
    else self:FillTitles(take, place) end
  end)
end

-- stats ordered by role: the role row, attributes, groups, resistances
function M:FillStats(take, place, label)
  local pane = self.ui.pane
  local S = D:Stats()
  self.stats = S
  -- role row
  if not pane.roleBtn then
    pane.roleText = fs(pane.child, 11, "medium")
    pane.roleBtn = Kit:Button(pane.child, "Change role", "secondary", function(b)
      local items = {}
      for _, r in ipairs(ns.Role:Options()) do
        local key = r[1]
        table.insert(items, { text = r[2], radio = true,
          checked = function() return (ns.Role:Chosen() or "auto") == key end,
          func = function() ns.Role:Set(key); M:Refresh() end })
      end
      Kit:Menu(b, items, { width = 160 })
    end)
    pane.roleBtn:SetHeight(22)
    pane.roleBtn.padHome = "pane"
  end
  pane.roleText:SetText(ns.Gear:RoleLabel())
  textColor(pane.roleText, "textSecondary")
  pane.roleBtn:ClearAllPoints()
  pane.roleBtn:SetPoint("TOPRIGHT", pane.child, "TOPRIGHT", 0, 0)
  pane.roleBtn:Show()
  pane.roleText:ClearAllPoints()
  pane.roleText:SetPoint("LEFT", pane.child, "TOPLEFT", 0, -11)
  pane.roleText:SetPoint("RIGHT", pane.roleBtn, "LEFT", -8, 0)
  pane.roleText:Show()
  local y0 = 22
  -- attributes: five cells; the ones your role leans on bright
  local cellW = math.floor((INNER - 8) / 5)
  for i, a in ipairs(S.attrs) do
    local c = take("attrs")
    c.k:SetText(a.short)
    setValue(c.v, a.v, a.raw)
    textColor(c.v, a.color or "text")
    c:SetAlpha(a.key and 1 or 0.55)
    c.name, c.hint = a.name, a.key and "Counts for your role" or "Counts little for your role"
    c:ClearAllPoints()
    c:SetPoint("TOPLEFT", pane.child, "TOPLEFT", (i - 1) * (cellW + 2), -(y0 + 8))
    c:Show()
  end
  place(self:Spacer(), y0 + 8 + 40, 0, 0, 1) -- step over the role row and the cells
  for _, g in ipairs(S.groups) do
    label(g.label, 10)
    for i, r in ipairs(g.rows) do
      local row = take("rows")
      row.k:SetText(r.k)
      setValue(row.v, r.v, r.raw)
      textColor(row.v, r.color or "text")
      row.help = r.help
      place(row, 22, i == 1 and 4 or 2)
    end
  end
  label("Resistances", 10)
  local cellY
  for i, rz in ipairs(S.resists) do
    local c = take("chips")
    c.t:SetText(Theme:Escape("textMuted") .. rz.short .. "|r " .. rz.v)
    c.name = rz.name .. ": " .. rz.v
    c:ClearAllPoints()
    if i == 1 then place(c, 22, 4, 0, cellW); cellY = c
    else c:SetPoint("TOPLEFT", cellY, "TOPLEFT", (i - 1) * (cellW + 2), 0); c:Show() end
  end
end

-- an invisible region place() can step over (the attribute cells are
-- anchored by hand beside each other)
function M:Spacer()
  local child = self.ui.pane.child
  if not child.spacer then child.spacer = CreateFrame("Frame", nil, child) end
  return child.spacer
end

local function popup(key, spec)
  StaticPopupDialogs[key] = StaticPopupDialogs[key] or spec
end

local function editText(dialog)
  local eb = dialog.editBox or dialog.EditBox
  return eb and eb:GetText() or ""
end

function M:SetMenu(card, set)
  Kit:Menu(card, {
    { text = set.name, isTitle = true },
    { text = "Save what you wear into it", func = function()
      if InCombatLockdown() then return ns:Print("Sets change after combat.") end
      call(C_EquipmentSet.SaveEquipmentSet, set.id)
    end },
    { text = "Rename", func = function()
      popup("SHARDS_RENAME_SET", {
        text = "New name for %s", button1 = OKAY or "OK", button2 = CANCEL or "Cancel",
        hasEditBox = true, maxLetters = 16, timeout = 0, whileDead = true, hideOnEscape = true,
        OnAccept = function(self, data)
          local name = editText(self):match("^%s*(.-)%s*$")
          if name ~= "" then call(C_EquipmentSet.ModifyEquipmentSet, data.id, name, data.icon) end
        end,
      })
      ns.Popup:Show("SHARDS_RENAME_SET", set.name, nil, set)
    end },
    { text = "Delete", color = { Theme:Color("danger") }, func = function()
      popup("SHARDS_DELETE_SET", {
        text = "Delete the set %s?", button1 = DELETE or "Delete", button2 = CANCEL or "Cancel",
        timeout = 0, whileDead = true, hideOnEscape = true,
        OnAccept = function(_, data) call(C_EquipmentSet.DeleteEquipmentSet, data.id) end,
      })
      ns.Popup:Show("SHARDS_DELETE_SET", set.name, nil, set)
    end },
  }, { width = 200 })
end

function M:NewSet()
  if InCombatLockdown() then return ns:Print("Sets change after combat.") end
  popup("SHARDS_NEW_SET", {
    text = "Name the new set (what you wear now)", button1 = SAVE or "Save", button2 = CANCEL or "Cancel",
    hasEditBox = true, maxLetters = 16, timeout = 0, whileDead = true, hideOnEscape = true,
    OnAccept = function(self)
      local name = editText(self):match("^%s*(.-)%s*$")
      if name == "" then return end
      local icon = GetInventoryItemTexture("player", 5) or GetInventoryItemTexture("player", 16) or 134400
      local id = call(C_EquipmentSet.CreateEquipmentSet, name, icon)
      if id then call(C_EquipmentSet.SaveEquipmentSet, id) end
    end,
  })
  ns.Popup:Show("SHARDS_NEW_SET")
end

function M:FillSets(take, place, note)
  if not D:HasSets() then
    note("Equipment sets aren't available on this client.", 4)
    return
  end
  local sets = D:Sets()
  for i, set in ipairs(sets) do
    local c = take("cards")
    c.on = set.worn
    c.link, c.title, c.hint = nil, set.name, self.words.setHint
    c.slot:SetItem(set.icon or QUESTION)
    c.name:SetText(set.name)
    textColor(c.name, "text")
    local sub, key
    if set.worn then sub, key = "Worn now", "success"
    elseif set.lost > 0 then sub, key = set.lost .. (set.lost == 1 and " item missing (bank?)" or " items missing (bank?)"), "warning"
    else
      local swaps = math.max(0, set.items - set.equipped)
      sub, key = "Ready · " .. swaps .. (swaps == 1 and " swap" or " swaps"), "textSecondary"
    end
    c.sub:SetText(sub)
    textColor(c.sub, key)
    c.note:Hide()
    c.btn:SetLabel(set.worn and "Save" or "Equip", true)
    c.padVerb = set.worn and "Save what you wear" or "Equip set"
    Kit:DressButton(c.btn, set.worn and "secondary" or "primary")
    c.btn.run = function()
      if InCombatLockdown() then return ns:Print("Sets change after combat.") end
      if set.worn then call(C_EquipmentSet.SaveEquipmentSet, set.id)
      else call(C_EquipmentSet.UseEquipmentSet, set.id) end
    end
    c.btn:Show()
    c.menu = function(card) M:SetMenu(card, set) end
    c:Paint()
    place(c, 44, i == 1 and 0 or 2)
  end
  if #sets == 0 then note("No sets yet. Wear what you want in a set, then save it here.", 0) end
  local b = take("buttons")
  b:SetLabel("Save what you wear as a new set", true)
  b.run = function() M:NewSet() end
  place(b, 30, 10)
  note(self.words.sets, 10)
end

function M:FillTitles(take, place)
  for i, t in ipairs(D:Titles()) do
    local r = take("checks")
    r.on = t.current
    r.t:SetText(t.name)
    textColor(r.t, t.id == -1 and "textSecondary" or "text")
    r.run = function() call(SetCurrentTitle, t.id) ; C_Timer.After(0.2, function() M:Refresh() end) end
    r:Paint()
    place(r, 30, i == 1 and 0 or 2)
  end
end

-- the chosen slot's page: Back, the slot, a word on the right
function M:SwapHead(take, place, slot, count)
  local pane = self.ui.pane
  local back = take("buttons")
  back:SetLabel("Back", false)
  back:SetHeight(24)
  back.run = function() self:Select(nil) end
  place(back, 24, 0, 0, Plain(back:GetWidth()) or 64)
  if not pane.swapTitle then
    pane.swapTitle = fs(pane.child, 13, "semibold")
    pane.swapCount = fs(pane.child, 11, "medium", "RIGHT")
  end
  pane.swapTitle:ClearAllPoints()
  pane.swapTitle:SetPoint("LEFT", back, "RIGHT", 10, 0)
  pane.swapTitle:SetText(slot and slot.label or "")
  textColor(pane.swapTitle, "text")
  pane.swapTitle:Show()
  pane.swapCount:ClearAllPoints()
  pane.swapCount:SetPoint("RIGHT", pane.child, "TOPRIGHT", 0, -12)
  pane.swapCount:SetText(count)
  textColor(pane.swapCount, "textMuted")
  pane.swapCount:Show()
end

-- a card for what is worn in a slot (w: D:Worn), without a button; note: a text under it
function M:WornCard(c, place, slot, w, note)
  c.on = false
  c.link, c.title, c.hint, c.menu = w and w.link, nil, nil, nil
  c.slot:SetItem((w and w.icon) or (slot and slot.empty) or QUESTION, w and w.quality)
  c.name:SetText(w and (w.name or (w.link and w.link:match("%[(.-)%]"))) or "Nothing worn")
  if w then c.name:SetTextColor(qualityColor(w.quality)) else textColor(c.name, "textMuted") end
  c.sub:SetText(w and itemLine(w) or "Empty slot")
  textColor(c.sub, "textMuted")
  local h = 44
  c.note:SetShown(note ~= nil)
  if note then
    c.note:SetText(note)
    h = 44 + (Plain(c.note:GetStringHeight()) or 14) + 8
  end
  c.btn:Hide()
  c:Paint()
  place(c, h, 4)
end

function M:FillSwap(take, place, label, note)
  local id = self.selected
  local slot
  for _, b in ipairs(self.ui.slots) do if b.slot.id == id then slot = b.slot end end
  local list = D:Candidates(id)
  self:SwapHead(take, place, slot, #list .. " in your bags")

  label("Worn", 14)
  self:WornCard(take("cards"), place, slot, D:Worn(id))

  label("In your bags", 14)
  if #list == 0 then note("Nothing in your bags fits this slot.", 6) end
  for i, item in ipairs(list) do
    local k = take("cards")
    local r = item.eval
    local name, _, quality, _, _, _, _, _, _, icon = C_Item.GetItemInfo(item.link)
    k.on = false
    k.link, k.title, k.hint, k.menu = item.link, nil, nil, nil
    k.slot:SetItem(icon or item.icon or QUESTION, quality)
    k.name:SetText(name or item.link:match("%[(.-)%]") or "")
    k.name:SetTextColor(qualityColor(quality))
    if r then
      local word, key = ns.Gear:Word(r)
      k.sub:SetText(word)
      textColor(k.sub, key)
    else
      k.sub:SetText("Comparing…"); textColor(k.sub, "textMuted")
    end
    -- the stats that change; a sentence where they don't say it
    local reason = r and (r.newSlot or r.verdict == "no" or r.forced) and r.reason or r and ns.Gear:DiffText(r)
    if reason and reason ~= "" then
      k.note:SetText(reason)
      k.note:Show()
    else
      k.note:Hide()
    end
    local good = r and (r.verdict == "up")
    Kit:DressButton(k.btn, good and "primary" or "secondary")
    k.btn:SetLabel("Equip", true)
    k.padVerb = "Equip"
    k.btn.run = function() call(C_Item.EquipItemByName, item.link, id) end
    k.btn:Show()
    k:Paint()
    local h = 44
    if reason and reason ~= "" then h = 44 + (Plain(k.note:GetStringHeight()) or 14) + 8 end
    place(k, h, i == 1 and 4 or 2)
  end
  note("Verdicts use Item comparison's weights for your role (Change role on the Stats tab). Armor changes only out of combat.", 12)
end

--------------------------------------------------------------------------
-- The window
--------------------------------------------------------------------------

function M:Select(id)
  self.selected = id
  self:FitWidth()
  self:FillPane()
  for _, b in ipairs(self.ui.slots) do paintSlot(b) end
end

-- the other tabs of Blizzard's window, in the rail: Blizzard's tab frame and
-- our mode for each. `host` is the frame to show under a tab of ours that has
-- no Blizzard frame of its own (on the 1.60 layout the pet lives inside the
-- paper doll's side pane, not in a PetPaperDollFrame tab)
local MODES = {
  { "char", "PaperDollFrame", "mi-character", function() return CHARACTER or "Character" end },
  { "pet", function()
      -- the 1.60 layout (mode tabs) keeps a PetPaperDollFrame inside the side pane: not a tab
      local cf = _G.CharacterFrame
      if cf and cf.ModeTabs then return nil end
      return _G.PetPaperDollFrame and "PetPaperDollFrame" or nil
    end,
    "mi-pet", function() return PET or "Pet" end, function()
      -- pet classes always (the tab says when none is out), anyone else with a pet
      local _, class = UnitClass("player")
      return class == "HUNTER" or class == "WARLOCK" or (call(HasPetUI) and true or false)
    end,
    host = "PaperDollFrame" },
  { "rep", "ReputationFrame", "mi-reputation", function() return REPUTATION or "Reputation" end },
  { "skills", function() return (_G.SkillFrame and "SkillFrame") or (_G.SkillsFrame and "SkillsFrame") end, "mi-skills", function() return SKILLS or "Skills" end },
  -- the 1.60 layout's page is PVPRankFrame; with neither, ours stands on the paper doll
  { "honor", function() return (_G.HonorFrame and "HonorFrame") or (_G.PVPRankFrame and "PVPRankFrame") end, "mi-pvp", function() return HONOR or "Honor" end,
    function() return M:Supports("honor") end, host = "PaperDollFrame" },
  { "coin", "TokenFrame", "mi-currency", function() return CURRENCY or "Currency" end },
  { "stats", "StatisticsFrame", "mi-achievement", function() return STATISTICS or "Statistics" end },
}
M.MODES = MODES

local function frameNameOf(m)
  if type(m[2]) == "function" then return m[2]() end
  return m[2]
end

function M:ModeTitle(mode)
  for _, m in ipairs(MODES) do if m[1] == mode then return m[4]() end end
  return CHARACTER or "Character"
end

-- show one of Blizzard's tabs: ToggleCharacter first; if that didn't show
-- it (a 1.60 tab it doesn't know), the mode tab that points at the frame
local function switchTo(frameName)
  local target = _G[frameName]
  if target and target:IsShown() then return end
  call(ToggleCharacter, frameName)
  if not target or target:IsShown() then return end
  local tabs = _G.CharacterFrame.ModeTabs and _G.CharacterFrame.ModeTabs.Tabs
  for _, tab in ipairs(type(tabs) == "table" and tabs or {}) do
    for _, v in pairs(tab) do
      if v == target or v == frameName then
        if tab.Click then tab:Click() end
        return
      end
    end
  end
end
M.switchTo = switchTo -- targeting (above) opens the Character tab with it

function M:BuildRail(ui)
  local rail = CreateFrame("Frame", nil, ui)
  rail:SetPoint("TOPLEFT")
  rail:SetPoint("BOTTOMLEFT")
  rail:SetWidth(RAIL_W)
  rail.bg = rail:CreateTexture(nil, "BACKGROUND")
  rail.bg:SetAllPoints()
  Theme:Paint(rail.bg, function(t) paint(t, "rail") end)
  -- a line between the tabs and the content
  local edge = Kit:Divider(rail)
  edge:SetWidth(1)
  edge:ClearAllPoints()
  edge:SetPoint("TOPRIGHT"); edge:SetPoint("BOTTOMRIGHT")
  rail.buttons = {}
  for _, m in ipairs(MODES) do
    local frameName = frameNameOf(m)
    if not (frameName and _G[frameName]) then frameName = m.host end
    if frameName and _G[frameName] then
      local mode = m[1]
      local b = Kit:IconButton(rail, m[3], m[4](), nil, function()
        -- Blizzard's tab follows (key bindings toggle it), then ours
        switchTo(frameName)
        M:SetMode(mode)
      end, 36)
      b.frameName, b.mode, b.visible = frameName, mode, m[5]
      table.insert(rail.buttons, b)
    end
  end
  ui.rail = rail
end

function M:LayoutRail()
  local y = -40
  for _, b in ipairs(self.ui.rail.buttons) do
    local show = not b.visible or b.visible()
    b:SetShown(show and true or false)
    Kit:SetActive(b, b.mode == self.mode)
    if show then
      b:ClearAllPoints()
      b:SetPoint("TOP", self.ui.rail, "TOP", 0, y)
      y = y - 40
    end
  end
  return y -- (under the last tab)
end

function M:BuildHeader(ui)
  local h = CreateFrame("Frame", nil, ui)
  h:SetPoint("TOPLEFT", RAIL_W, -TITLE_H)
  h:SetPoint("TOPRIGHT", 0, -TITLE_H)
  h:SetHeight(HEAD_H)
  local top = Kit:Divider(h); top:SetPoint("TOPLEFT"); top:SetPoint("TOPRIGHT")
  local bottom = Kit:Divider(h); bottom:SetPoint("BOTTOMLEFT"); bottom:SetPoint("BOTTOMRIGHT")
  h.name = fs(h, 15, "heading")
  h.name:SetPoint("BOTTOMLEFT", h, "LEFT", 16, 2)
  h.name:SetPoint("BOTTOMRIGHT", h, "RIGHT", -340, 2)
  h.sub = fs(h, 11, "medium")
  h.sub:SetPoint("TOPLEFT", h, "LEFT", 16, -4)
  h.sub:SetPoint("TOPRIGHT", h, "RIGHT", -340, -4)
  textColor(h.sub, "textSecondary")
  -- XP
  local xp = CreateFrame("StatusBar", nil, h)
  xp:SetSize(300, 8)
  xp:SetPoint("BOTTOMRIGHT", h, "RIGHT", -16, -8)
  xp:SetStatusBarTexture(Theme.media.flat)
  xp.bg = xp:CreateTexture(nil, "BACKGROUND"); xp.bg:SetAllPoints()
  xp.rested = xp:CreateTexture(nil, "ARTWORK", nil, -1)
  xp.rested:Hide() -- placed in FillHeader
  Theme:Paint(xp, function(b)
    paint(b.bg, "track")
    b:SetStatusBarColor(Theme:Color("successFill"))
    b.rested:SetColorTexture(1, 1, 1, 0.14)
  end)
  xp.text = fs(h, 11, "semibold")
  xp.text:SetPoint("BOTTOMLEFT", xp, "TOPLEFT", 0, 4)
  xp.restedText = fs(h, 11, "medium", "RIGHT")
  xp.restedText:SetPoint("BOTTOMRIGHT", xp, "TOPRIGHT", 0, 4)
  textColor(xp.restedText, "textSecondary")
  h.xp = xp
  ui.header = h
end

-- name, level, race, class and guild (info: D:Header)
function M:FillNames(h, info)
  local r, g, b = Theme:Lighten(0.25, Theme:ClassColor(info.class))
  local cls = ("|cff%02x%02x%02x"):format(r * 255, g * 255, b * 255)
  local plainName = Plain(info.name)
  if plainName then
    local text = cls .. plainName .. "|r"
    local sur = Plain(info.surname)
    if sur then text = text .. " " .. Theme:Escape("textSecondary") .. sur .. "|r" end
    if info.title then text = text .. Theme:Escape("textMuted") .. "  ·  " .. info.title .. "|r" end
    h.name:SetText(text)
  else
    h.name:SetText(info.name) -- secret: as it is
    h.name:SetTextColor(r, g, b)
  end
  local parts = {}
  parts[#parts + 1] = (LEVEL or "Level") .. " " .. (info.level or "?") .. " " .. (info.race or "") .. " " .. cls .. (info.className or "") .. "|r"
  if info.guild then
    local gr, gg, gb = Theme:Color("friendly")
    parts[#parts + 1] = ("|cff%02x%02x%02x<%s>|r %s"):format(gr * 255, gg * 255, gb * 255, info.guild, info.rank or "")
  end
  h.sub:SetText(table.concat(parts, "  ·  "))
end

function M:FillHeader()
  local h = self.ui.header
  local info = D:Header()
  self:FillNames(h, info)

  local xp = h.xp
  if info.xp then
    xp:Show(); xp.text:Show(); xp.restedText:Show()
    xp:SetMinMaxValues(0, info.xpMax) -- raw: the bar takes a secret max as well
    xp:SetValue(info.xp)
    local cur, max = Plain(info.xp), Plain(info.xpMax)
    if cur and max and max > 0 then
      xp.text:SetText(short(cur) .. " / " .. short(max) .. " XP" .. Theme:Escape("textMuted") .. string.format("  ·  %d%%", cur / max * 100) .. "|r")
      local rested = info.rested or 0
      local w = Plain(xp:GetWidth()) or 300
      if rested > 0 and cur < max then
        xp.rested:ClearAllPoints()
        xp.rested:SetPoint("TOPLEFT", xp, "TOPLEFT", w * cur / max, 0)
        xp.rested:SetPoint("BOTTOMLEFT", xp, "BOTTOMLEFT", w * cur / max, 0)
        xp.rested:SetWidth(math.max(1, w * math.min(rested, max - cur) / max))
        xp.rested:Show()
        xp.restedText:SetText("Rested " .. short(rested))
      else
        xp.rested:Hide()
        xp.restedText:SetText("")
      end
    else
      xp.text:SetText(info.xp)
      xp.rested:Hide()
      xp.restedText:SetText("")
    end
  else
    xp:Hide(); xp.text:Hide(); xp.restedText:Hide()
  end
end

function M:BuildFooter(ui)
  local f = CreateFrame("Frame", nil, ui)
  f:SetPoint("BOTTOMLEFT", RAIL_W, 0)
  f:SetPoint("BOTTOMRIGHT")
  f:SetHeight(FOOT_H)
  local line = Kit:Divider(f); line:SetPoint("TOPLEFT"); line:SetPoint("TOPRIGHT")
  f.text = fs(f, 12, "medium")
  f.text:SetPoint("LEFT", 16, 0)
  textColor(f.text, "textSecondary")
  local up = CreateFrame("Button", nil, f)
  up:SetHeight(26)
  up:SetPoint("RIGHT", -12, 0)
  up.bg = up:CreateTexture(nil, "BACKGROUND"); up.bg:SetAllPoints()
  up.text = fs(up, 11, "semibold", "CENTER"); up.text:SetPoint("CENTER")
  local function p(self) paint(self.bg, self.hover and "raisedHover" or "raised"); textColor(self.text, "success") end
  Theme:Paint(up, p)
  up:SetScript("OnEnter", function(self) self.hover = true; p(self) end)
  up:SetScript("OnLeave", function(self) self.hover = false; p(self) end)
  up:SetScript("OnClick", function() M:NextUpgrade() end)
  f.up = up
  M.ui.footer = f -- FillFooter reads it from the window
end

function M:FillFooter()
  local f = self.ui.footer
  local white = Theme:Escape("text")
  local parts = {}
  local ilvl = D:AverageItemLevel()
  if ilvl and ilvl > 0 then parts[#parts + 1] = "Item level " .. white .. string.format("%.1f", ilvl) .. "|r" end
  local dur = D:Durability()
  if dur then
    local key = (dur < 50 and "danger") or (dur < 75 and "warning") or "text"
    parts[#parts + 1] = "Durability " .. Theme:Escape(key) .. string.format("%d%%", dur) .. "|r"
  end
  local cost = D:RepairCost()
  if cost > 0 then parts[#parts + 1] = "Repair about " .. Kit:Money(cost, 12) end
  f.text:SetText(table.concat(parts, "      "))
  local n = D:UpgradeCount()
  if n > 0 then
    f.up.text:SetText(n .. (n == 1 and " upgrade" or " upgrades") .. " in your bags")
    f.up:SetWidth((Plain(f.up.text:GetStringWidth()) or 140) + 20)
    f.up:Show()
  else
    f.up:Hide()
  end
end

-- the footer chip: the next slot with an upgrade, in window order
function M:NextUpgrade()
  local ids = {}
  for _, b in ipairs(self.ui.slots) do
    if D.ups and D.ups[b.slot.id] then table.insert(ids, b.slot.id) end
  end
  if #ids == 0 then return end
  local at = 0
  for i, id in ipairs(ids) do if id == self.selected then at = i end end
  self:Select(ids[at % #ids + 1])
end

-- two slot columns around the model, weapons below
function M:BuildDoll(ui, doll, bottomNames)
  local colH = 8 * SLOT_H + 7 * SLOT_GAP
  local top = 14
  local function column(names, side, x)
    for i, name in ipairs(names) do
      local b = self:SlotButton(doll, side)
      b.slot = D:Slot(name)
      b:SetPoint("TOPLEFT", doll, "TOPLEFT", x, -(top + (i - 1) * (SLOT_H + SLOT_GAP)))
      table.insert(ui.slots, b)
    end
  end
  column(D.LEFT, "l", 12)
  column(D.RIGHT, "r", DOLL_W - 12 - SLOT_W)
  ui.model = self:BuildModel(doll)
  ui.model:SetPoint("TOPLEFT", doll, "TOPLEFT", 12 + SLOT_W + 10, -top)
  ui.model:SetPoint("BOTTOMRIGHT", doll, "TOPRIGHT", -(12 + SLOT_W + 10), -(top + colH))
  local bw = #bottomNames > 3 and 146 or 194
  local rowW = #bottomNames * bw + (#bottomNames - 1) * 8
  for i, name in ipairs(bottomNames) do
    local b = self:SlotButton(doll, "l", bw)
    b.slot = D:Slot(name)
    b:SetPoint("TOPLEFT", doll, "TOPLEFT", (DOLL_W - rowW) / 2 + (i - 1) * (bw + 8), -(top + colH + 12))
    table.insert(ui.slots, b)
  end
end

function M:Build(cf)
  local ui = CreateFrame("Frame", nil, cf)
  ui:SetPoint("TOPLEFT")
  ui:SetSize(W, H)
  ui:SetFrameLevel(cf:GetFrameLevel() + 40) -- over everything of Blizzard's in the window
  ui:EnableMouse(true) -- Blizzard's widgets below never get a click
  ui:Hide()
  self.ui = ui
  ui.bg = ui:CreateTexture(nil, "BACKGROUND", nil, -8)
  ui.bg:SetAllPoints()
  Theme:Paint(ui.bg, function(t)
    local r, g, b = Theme:Color("surface") -- the same as every other window
    t:SetColorTexture(r, g, b, 1)
  end)
  Theme:CreateShadow(ui, 3)

  self:BuildRail(ui)
  ui.title = Kit:Text(ui, "title")
  ui.title:SetPoint("LEFT", ui, "TOPLEFT", RAIL_W + 14, -TITLE_H / 2)
  ui.title:SetText(CHARACTER or "Character")
  -- Blizzard's own close (Skin:OwnClose): closing in combat stays untainted
  if ns.Cover:Enabled() then -- with a switch to Blizzard's (Core/Cover.lua)
    self.cover = ns.Cover:New({ frame = cf, ui = ui, apply = function(stock) M:Switched(stock) end })
    ui.close = self.cover:Close()
    self.cover:Icons()
  else
    ui.close = Skin:OwnClose(cf, ui, -4, -4)
  end
  self:BuildHeader(ui)
  -- the Character tab's content; the other tabs get bodies of their own
  local body = CreateFrame("Frame", nil, ui)
  body:SetAllPoints()
  ui.bodies = { char = body }
  self:BuildFooter(body)

  -- paper doll: two slot columns around the model, weapons below
  local doll = CreateFrame("Frame", nil, body)
  doll:SetPoint("TOPLEFT", RAIL_W, -(TITLE_H + HEAD_H))
  doll:SetPoint("BOTTOMLEFT", RAIL_W, FOOT_H)
  doll:SetWidth(DOLL_W)
  ui.doll = doll
  ui.slots = {}
  self:BuildDoll(ui, doll, D:BottomSlots())

  -- side pane
  local pane = CreateFrame("Frame", nil, body)
  pane:SetPoint("TOPLEFT", doll, "TOPRIGHT")
  pane:SetPoint("BOTTOMRIGHT", ui, "BOTTOMRIGHT", 0, FOOT_H)
  local edge = Kit:Divider(pane)
  edge:SetWidth(1)
  edge:ClearAllPoints()
  edge:SetPoint("TOPLEFT"); edge:SetPoint("BOTTOMLEFT")
  ui.pane = pane
  self:BuildPane(pane)
  self:WatchTargeting(ui)

  -- the other tabs (CharacterTabs.lua): each builds its body, hidden
  for mode, tab in pairs(self.tabs) do
    ui.bodies[mode] = tab.Build(self, ui)
    ui.bodies[mode]:Hide()
  end
end

-- a tab we draw ourselves on this client (else Blizzard's page shows)
function M:Supports(mode)
  if mode == "char" then return true end
  local tab = self.tabs[mode]
  return tab ~= nil and (not tab.Supported or tab.Supported()) and true or false
end

-- how wide the window is now (CharacterPad.lua: narrower while the side pane is closed)
function M:WindowWidth() return W end

-- the window in our size; the side pane goes with the room for it
function M:FitWidth()
  local ui = self.ui
  if not (ui and self.active) then return end
  local w = self:WindowWidth()
  ui.pane:SetShown(w >= W)
  if self.width == w then return end
  self.width = w
  ui:SetWidth(w)
  self.sizing = true
  _G.CharacterFrame:SetSize(w, H)
  self.sizing = nil
end

ns:RegisterCallback("SCALE_CHANGED", M, function() M:Refresh() end) -- its texts are measured

function M:Refresh()
  local ui = self.ui
  if not (ui and ui:IsShown()) then return end
  self:FitWidth()
  self:LayoutRail()
  self:FillHeader()
  ui.title:SetText(self:ModeTitle(self.mode))
  if self.mode == "char" then
    D:ScanBags()
    for _, b in ipairs(ui.slots) do self:FillSlot(b) end
    self:FillPane()
    self:FillFooter()
  elseif self.tabs[self.mode] then
    ns:SafeCall("Character:" .. self.mode, self.tabs[self.mode].Fill, self)
  end
end

-- the switch in the title row: Blizzard's window, or ours on the tab Blizzard's is on
function M:Switched(stock)
  if stock then
    self:ReturnSlots()
    self:Deactivate()
  else
    self:SetMode(self.mode or "char")
  end
end

-- switch our window to a tab (Blizzard's tab frames call this as they show)
function M:SetMode(mode)
  if not mode then return end
  self:ReturnSlots() -- before Cover / Uncover read their mouse; lent again next frame if still targeting
  local cf = _G.CharacterFrame
  if not (cf and cf:IsShown()) or (self.cover and self.cover.stock) then self.mode = mode; return end
  if not self:Supports(mode) then
    -- Blizzard's own page (pet, or statistics without the API): step aside
    self.mode = mode
    self:Deactivate()
    if self.cover then self.cover:PlaceClose(true) end
    return
  end
  if self.cover then self.cover:PlaceClose(false) end
  local changed = self.mode ~= mode
  self.mode = mode
  for key, body in pairs(self.ui.bodies) do body:SetShown(key == mode) end
  if changed then self.selected = nil; GameTooltip:Hide() end
  if not self.active then self:Activate() return end
  -- a tab frame Blizzard made since: covered too
  self:Uncover(); self:Cover()
  self:Refresh()
end

--------------------------------------------------------------------------
-- Showing over the Character tab only; Blizzard's size for the others
--------------------------------------------------------------------------

-- Everything of Blizzard's that can show around or through our window: the
-- frame's own children and art, and on this client (1.60 layout) the pane
-- hosts, side panes, mode tabs and stats pane, some of which sit outside the
-- frame's rect or are parented elsewhere. While our window shows they are
-- invisible and take no mouse; their alpha and mouse come back as they were.
local COVER_NAMES = { "CharacterFrameLeftPaneHost", "CharacterFrameRightPaneHost", "PaperDollFrame",
  "CharacterModelScene", "CharacterStatsPaneScrollBox", "PaperDollItemsFrame", "CharacterFrameInset",
  "CharacterFrameInsetRight", "PaperDollSidebarTabs", "PaperDollLevelInfo",
  -- the pet's side pane: its happiness icon sits above our window and would take the mouse
  "PetPaperDollFrame", "PetPaperDollPetHappinessInfo", "PetPaperDollFrameExpBar", "CharacterStatsPanePetScrollBox",
  "PetModelFrame", "PetPaperDollPetInfo", "PetPaperDollFrameTitleText" }

local function coverTargets()
  local cf = _G.CharacterFrame
  local list, seen = {}, {}
  local function add(f)
    if f and not seen[f] and f ~= M.ui and f ~= cf.skinHandle and f ~= (M.ui and M.ui.close) and not (M.cover and M.cover.own[f]) and f.SetAlpha then
      seen[f] = true
      table.insert(list, f)
    end
  end
  for _, c in ipairs({ cf:GetChildren() }) do add(c) end
  for _, r in ipairs({ cf:GetRegions() }) do add(r) end
  for _, name in ipairs(COVER_NAMES) do add(_G[name]) end
  add(cf.ModeTabs); add(cf.RightPaneToggleButton); add(cf.TitleContainer); add(cf.NineSlice)
  if type(cf.SidePanes) == "table" then for _, p in ipairs(cf.SidePanes) do add(p) end end
  for i = 1, 8 do add(_G["CharacterFrameTab" .. i]); add(_G["PaperDollSidebarTab" .. i]) end
  return list
end

function M:CoverTargets() return coverTargets() end

-- no mouse for a frame and its children (remembered, to give it back):
-- clicks, hover and the wheel each on their own, since a frame can take
-- hover only (the pet's happiness icon) or the wheel only (Blizzard's
-- model) and would still catch it through our window. Protected ones are
-- left alone in combat (the game would block it)
local MOUSE = {
  { "IsMouseClickEnabled", "SetMouseClickEnabled" },
  { "IsMouseMotionEnabled", "SetMouseMotionEnabled" },
  { "IsMouseWheelEnabled", "EnableMouseWheel" },
}

local function deafen(f, saved)
  if not f.GetObjectType then return end
  if not (InCombatLockdown() and f.IsProtected and f:IsProtected()) then
    local off
    for i, m in ipairs(MOUSE) do
      local is, set = f[m[1]], f[m[2]]
      if is and set then
        local ok, on = pcall(is, f)
        if ok and on and pcall(set, f, false) then off = off or {}; off[i] = true end
      end
    end
    -- an older client without the split calls
    if not off and not f.IsMouseClickEnabled and f.IsMouseEnabled and f.EnableMouse then
      local ok, on = pcall(f.IsMouseEnabled, f)
      if ok and on and pcall(f.EnableMouse, f, false) then off = { all = true } end
    end
    if off then table.insert(saved, { f, off }) end
  end
  if f.GetChildren then
    for _, c in ipairs({ f:GetChildren() }) do deafen(c, saved) end
  end
end

local function undeafen(entry)
  local f, off = entry[1], entry[2]
  if InCombatLockdown() and f.IsProtected and f:IsProtected() then return end
  if off.all then pcall(f.EnableMouse, f, true) return end
  for i, m in ipairs(MOUSE) do
    if off[i] then pcall(f[m[2]], f, true) end
  end
end

function M:Cover()
  if self.covered then return end
  local alphas, deaf = {}, {}
  for _, f in ipairs(self:CoverTargets()) do
    alphas[f] = Plain(f:GetAlpha()) or 1
    f:SetAlpha(0)
    if f.GetChildren then deafen(f, deaf) end
  end
  self.covered = { alphas = alphas, deaf = deaf }
end

function M:Uncover()
  local c = self.covered
  if not c then return end
  self.covered = nil
  for f, a in pairs(c.alphas) do f:SetAlpha(a) end
  for _, entry in ipairs(c.deaf) do undeafen(entry) end
end

function M:Activate()
  local cf = _G.CharacterFrame
  if self.active then return end
  self.active = true
  -- Blizzard's own size, unless it is still ours (then the last one we kept)
  local w, h = cf:GetSize()
  w, h = Plain(w), Plain(h)
  if w and h and not ((w == W or w == self.width) and h == H) then self.theirs = { w, h } end
  self.width = nil -- it has Blizzard's size now
  self:FitWidth()
  self:Cover()
  self.ui:Show()
  self:RefreshModel()
  self:Refresh()
end

function M:Deactivate()
  if not self.active then return end
  self.active = nil
  self.ui:Hide()
  GameTooltip:Hide()
  -- the pet's model loads again next time (as Blizzard's does on every show)
  if self.ui.bodies and self.ui.bodies.pet then self.ui.bodies.pet.modelLoaded = nil end
  local cf = _G.CharacterFrame
  self:Uncover()
  local w, h = self.theirs and self.theirs[1], self.theirs and self.theirs[2]
  -- also when the whole window just closed (the tab hides after it): resizing
  -- a hidden frame is harmless, and Reputation opened next comes up right
  if w and h then
    self.sizing = true
    cf:SetSize(w, h)
    self.sizing = nil
  end
end

local function buildSkin()
  local cf, pd = _G.CharacterFrame, _G.PaperDollFrame
  if not (cf and pd) then return false end
  -- our size while the Character tab shows; Blizzard's asks are kept for
  -- when another tab shows
  local function keep(self)
    if M.sizing or not M.active then return end
    local w, h = self:GetSize()
    w, h = Plain(w), Plain(h)
    local ours = M.width or W
    if w and h and (w ~= ours or h ~= H) then
      M.theirs = { w ~= ours and w or (M.theirs and M.theirs[1]), h ~= H and h or (M.theirs and M.theirs[2]) }
      M.sizing = true; self:SetSize(ours, H); M.sizing = nil
    end
  end
  hooksecurefunc(cf, "SetWidth", keep)
  hooksecurefunc(cf, "SetHeight", keep)
  hooksecurefunc(cf, "SetSize", keep)
  Skin:InRow(cf, "menu") -- docs/WINDOWS.md

  M:Build(cf)

  -- a targeting cursor starts, changes or ends: wherever it came from (bags,
  -- action bar, macro, recipe), and whether our window shows or not. A frame
  -- later: the craft hooks note the recipe after the game starts targeting.
  M:HookCrafts()
  M:HookTargetSource()
  local aim = CreateFrame("Frame")
  aim:RegisterEvent("CURRENT_SPELL_CAST_CHANGED")
  aim:SetScript("OnEvent", function()
    C_Timer.After(0, function() ns:SafeCall("Character:targeting", M.TargetingChanged, M) end)
  end)

  local ev = CreateFrame("Frame")
  local events = { "PLAYER_EQUIPMENT_CHANGED", "BAG_UPDATE_DELAYED", "PLAYER_LEVEL_UP", "PLAYER_XP_UPDATE",
    "UPDATE_EXHAUSTION", "UPDATE_INVENTORY_DURABILITY", "EQUIPMENT_SETS_CHANGED", "EQUIPMENT_SWAP_FINISHED",
    "KNOWN_TITLES_UPDATE", "PLAYER_GUILD_UPDATE", "GET_ITEM_INFO_RECEIVED", "CHARACTER_POINTS_CHANGED",
    "PLAYER_TALENT_UPDATE", "SKILL_LINES_CHANGED", "COMBAT_RATING_UPDATE", "PLAYER_DAMAGE_DONE_MODS",
    "UNIT_PET", "PET_UI_UPDATE", "UPDATE_FACTION", "CURRENCY_DISPLAY_UPDATE", "PLAYER_MONEY",
    "PLAYER_PVP_KILLS_CHANGED", "PLAYER_PVP_RANK_CHANGED" }
  for _, e in ipairs(events) do pcall(ev.RegisterEvent, ev, e) end
  local unitEvents = { "UNIT_STATS", "UNIT_AURA", "UNIT_ATTACK_POWER", "UNIT_RANGED_ATTACK_POWER", "UNIT_RESISTANCES",
    "UNIT_DAMAGE", "UNIT_ATTACK_SPEED", "UNIT_RANGEDDAMAGE", "UNIT_MAXHEALTH", "UNIT_MAXPOWER", "UNIT_INVENTORY_CHANGED",
    "UNIT_NAME_UPDATE", "UNIT_MODEL_CHANGED", "UNIT_LEVEL", "UNIT_HAPPINESS", "UNIT_PET_EXPERIENCE",
    "UNIT_PET_TRAINING_POINTS" }
  -- the player's, and the pet's for the Pet tab
  for _, e in ipairs(unitEvents) do
    if not (ev.RegisterUnitEvent and pcall(ev.RegisterUnitEvent, ev, e, "player", "pet")) then pcall(ev.RegisterEvent, ev, e) end
  end
  -- stats and auras only change the numbers: redraw the pane, not the bags,
  -- slots and repair cost (these come in bursts, often in combat)
  local LIGHT = { UNIT_STATS = true, UNIT_AURA = true, UNIT_ATTACK_POWER = true, UNIT_RANGED_ATTACK_POWER = true,
    UNIT_RESISTANCES = true, UNIT_DAMAGE = true, UNIT_ATTACK_SPEED = true, UNIT_RANGEDDAMAGE = true,
    UNIT_MAXHEALTH = true, UNIT_MAXPOWER = true, COMBAT_RATING_UPDATE = true, PLAYER_DAMAGE_DONE_MODS = true }
  local pending, full
  local function soon(light)
    if not light then full = true end
    if pending then return end
    pending = true
    -- one redraw for a burst
    C_Timer.After(0.15, function()
      pending = nil
      local all = full
      full = nil
      if all then ns:SafeCall("Character:refresh", M.Refresh, M)
      elseif M.active and M.mode == "char" and M.pane == "stats" and not M.selected then ns:SafeCall("Character:stats", M.FillPane, M) end
    end)
  end
  ev:SetScript("OnEvent", function(_, e, unit)
    if not M.active then return end
    local petUnit = false
    if unit and type(unit) == "string" and e:find("^UNIT_") then
      if unit == "pet" then
        if M.mode ~= "pet" then return end -- pet changes matter on the Pet tab only
        petUnit = true
      elseif unit ~= "player" then
        return
      end
    end
    -- the player's stats show on the Character tab only; the Pet tab redraws whole
    if LIGHT[e] and not petUnit and M.mode ~= "char" then return end
    if e == "UNIT_MODEL_CHANGED" then
      if petUnit and M.ui.bodies.pet then M.ui.bodies.pet.reloadModel = true else M:RefreshModel() end
    elseif e == "PLAYER_EQUIPMENT_CHANGED" then
      M:RefreshModel()
    end
    soon(LIGHT[e] and M.mode == "char")
  end)

  -- each of Blizzard's tab frames tells us which tab is up as it shows (its
  -- own tabs, the key bindings and our rail all end up here)
  local current
  for _, m in ipairs(MODES) do
    local name = frameNameOf(m)
    local frame = name and _G[name]
    if frame then
      frame:HookScript("OnShow", function() ns:SafeCall("Character:mode", M.SetMode, M, m[1]) end)
      if frame:IsVisible() then current = m[1] end
    end
  end
  cf:HookScript("OnShow", function()
    -- the tab frame's OnShow may come first or not at all (it stayed shown);
    -- the other tabs before Character, in case the paper doll stays shown
    -- under them on this layout
    for pass = 1, 2 do
      for _, m in ipairs(MODES) do
        local name = frameNameOf(m)
        local frame = name and _G[name]
        if (m[1] == "char") == (pass == 2) and frame and frame:IsVisible() then
          ns:SafeCall("Character:mode", M.SetMode, M, m[1])
          return
        end
      end
    end
  end)
  cf:HookScript("OnHide", function()
    M.selected = nil
    ns:SafeCall("Character:hide", M.Deactivate, M)
  end)
  if cf:IsShown() and current then M:SetMode(current) end
end

-- /shards character: what the window sees
function M:Report()
  local cf = _G.CharacterFrame
  if not cf then return ns:Print("character: no CharacterFrame") end
  local w, h = cf:GetSize()
  ns:Print(("character %sx%s shown=%s active=%s theirs=%s pane=%s selected=%s"):format(tostring(Plain(w)), tostring(Plain(h)),
    tostring(cf:IsShown()), tostring(self.active), self.theirs and (tostring(self.theirs[1]) .. "x" .. tostring(self.theirs[2])) or "-",
    tostring(self.pane), tostring(self.selected)))
  -- what a targeting cursor sees: the text read, the rule, the slots it fits
  local fit = {}
  for id, yes in pairs(self.fits or {}) do if yes then fit[#fit + 1] = id end end
  table.sort(fit)
  local itemText = currentItemText()
  ns:Print(("targeting=%s item=%q crafted=%q rule=%s fits=%s"):format(tostring(self:Targeting()),
    (itemText or "-"):gsub("\n", " | "):sub(1, 120), crafted and crafted.text:gsub("\n", " | "):sub(1, 80) or "-",
    tostring(self:TargetRule() ~= nil), #fit > 0 and table.concat(fit, ",") or "none"))
  local ui = self.ui
  ns:Print(("ui shown=%s visible=%s alpha=%s %dx%d · covered=%s lent=%s · body=%s"):format(tostring(ui and ui:IsShown()),
    tostring(ui and ui:IsVisible()), tostring(ui and Plain(ui:GetEffectiveAlpha())), ui and Plain(ui:GetWidth()) or 0,
    ui and Plain(ui:GetHeight()) or 0, tostring(self.covered ~= nil), tostring(lent ~= nil),
    tostring(ui and ui.bodies and ui.bodies[self.mode or ""] and ui.bodies[self.mode]:IsShown())))
  local pd = _G.PaperDollFrame
  ns:Print(("paperdoll shown=%s visible=%s · strata %s level %s"):format(tostring(pd and pd:IsShown()),
    tostring(pd and pd:IsVisible()), tostring(cf:GetFrameStrata()), tostring(cf:GetFrameLevel())))
  D:ScanBags()
  local ups = {}
  for id, u in pairs(D.ups or {}) do ups[#ups + 1] = id .. (u.pct and string.format("(+%d%%)", u.pct) or "(new)") end
  ns:Print("upgrades: " .. (#ups > 0 and table.concat(ups, " ") or "none") .. " · role " .. tostring((ns.Gear:Role())))
  ns:Print("sets api: " .. tostring(D:HasSets()) .. " · titles " .. #D:Titles() .. " · ilvl " .. string.format("%.1f", D:AverageItemLevel() or 0))
  -- the rail: each tab, the frame it follows, and whether it shows
  local rail = {}
  for _, m in ipairs(MODES) do
    local name = frameNameOf(m)
    local b
    for _, x in ipairs(self.ui and self.ui.rail and self.ui.rail.buttons or {}) do if x.mode == m[1] then b = x end end
    rail[#rail + 1] = ("%s=%s%s"):format(m[1], tostring(name or m.host), b and (b:IsShown() and "" or "(hidden)") or "(no button)")
  end
  ns:Print("rail: " .. table.concat(rail, " ") .. " · mode " .. tostring(self.mode) .. " · pet ui " .. tostring((call(HasPetUI))))
end

--------------------------------------------------------------------------
-- The module: on = our Character tab (turning it off needs a reload: the
-- hooks can't be taken back)
--------------------------------------------------------------------------

local Character = ns:NewModule("Character", {
  settings = {
    { key = "openOnTarget", pad = "follow", type = "toggle", label = "Open for armor kits and enchants",
      desc = "Using an armor kit, poison, sharpening stone, oil or enchant opens the window on its Character tab, from the action bar too, not only from the bags. The slots it can go on are lit; the rest are dimmed.",
      default = true },
  },
})

Character.View = M -- (CharacterPad.lua)

function Character:OnEnable()
  M.module = self
  ns.CharacterSkin = M -- /shards character
  Skin:Register("character", "Character (our paper doll)", buildSkin)
end

function Character:OnSettingChanged(key)
  if key == "openOnTarget" then ItemButtonUtil.ClearPendingItemSelectionSource() end -- the hook marks it again when on
end
