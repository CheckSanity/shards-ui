local ns = Shards -- the core's namespace (this file is part of a load-on-demand pack)

-- Gamepad Hints (docs/GAMEPAD.md "Control hints"): Blizzard's input legend, the framed box
-- in the top left corner (GamepadPersistentInputLegend), in the Shards look and only when it helps.
--
--   held     LB, RB or LB+RB held (or its HUD mode): a small card of what the buttons do now
--   at rest  nothing, or with "Always" one line without a plate
--
-- Blizzard's legend keeps running unseen (alpha 0) and stays the judge of what applies: it shows
-- one group of entries at a time, moves their buttons when the player swaps them in the game's
-- options, dims what can't be used and shows nothing with its option off. We read that and
-- write nothing to it. So the option (a CVar) is the one switch for both, wherever it is changed.

local Theme = ns.Theme
local Plain = ns.Compat.Plain

local SWITCH = "GamepadShowPersistentInputLegend"
local function exists() return ns.CVars:Exists(SWITCH) end
local function isOn() return ns.CVars:GetBool(SWITCH) end

local M = ns:NewModule("GamepadHints", {
  settings = {
    { section = "Control hints", desc = "What the buttons do while you hold LB, RB or both. Top left corner." },
    { key = "legend", pad = "own", type = "toggle", cvar = SWITCH, show = exists, label = "Show control hints",
      desc = "The same switch as in the game's own options (Gamepad): changed there, it changes here." },
    { key = "when", pad = "own", type = "choice", default = "held", enable = isOn, label = "When control hints show",
      desc = "While held: only while you hold LB, RB or both. Always: also one quiet line the rest of the time.",
      options = { { "held", "While held" }, { "always", "Always" } } },
    { key = "delay", pad = "own", type = "choice", default = "short", enable = isOn, label = "Wait before control hints",
      desc = "How long you hold the button first. Short leaves out quick taps; Long shows them only when you hesitate.",
      options = { { "none", "None" }, { "short", "Short" }, { "long", "Long" } } },
  },
})

local DELAY = { none = 0, short = 0.3, long = 0.8 }
local POLL = 0.05
local ROW_ALPHA = 0.6 -- the line at rest
local FADE_IN, FADE_OUT = 8, 12 -- alpha per second

local SIZES = {
  desktop = { x = 16, y = -16, icon = 22, font = 11, title = 12, row = 25 },
  handheld = { x = 12, y = -12, icon = 22, font = 12, title = 12, row = 25 },
}
local PAD, COL_GAP, ICON_GAP = 10, 16, 6
local ONE_COLUMN = 4 -- up to so many entries stand in one column

--------------------------------------------------------------------------
-- What the buttons do: { title, titleKeys, { { padKey, words }, ... } }
--------------------------------------------------------------------------

-- Blizzard's entry: its button now, or nil while it is dimmed (it can't be used)
local function keyOf(entry)
  local text = entry and entry.ControlDescText
  if not text or (Plain(text:GetAlpha()) or 1) < 0.9 then return nil end
  return entry.InputIcon1 and entry.InputIcon1.mappedButtonKey
end

local function add(list, entry, words)
  local key = keyOf(entry)
  if key and words then list[#list + 1] = { key, words } end
end

-- the mark the button puts on the target next, as Blizzard's own legend asks for it
local function markWords(entry, getter)
  local shown = entry and entry.MarkerDisplayTexture and entry.MarkerDisplayTexture:IsShown()
  if not shown then return "Clear mark" end
  local ok, index = pcall(_G[getter])
  index = ok and Plain(index)
  if not index then return "Mark" end
  return ("Mark |TInterface\\TargetingFrame\\UI-RaidTargetingIcon_%d:0|t"):format(index)
end

-- Blizzard's places for a party (FriendlyTargetingActionBar.lua): up, then clockwise
local PARTY = { { "top", "party1" }, { "right", "party2" }, { "bottom", "party3" }, { "left", "party4" } }

local function group(list, entries)
  if not (entries and keyOf(entries.top)) then return end -- alone
  if IsInRaid() or not ns.CVars:GetBool("GamepadUsePartyTargeting") then
    -- the whole diamond moves through the frames: one entry (swapped onto the face buttons: its top one)
    local key = keyOf(entries.top)
    list[#list + 1] = { key == "PADDUP" and "DIRPAD" or key, "Move through the group" }
    return
  end
  for i, p in ipairs(PARTY) do
    if Plain(UnitExists(p[2])) then add(list, entries[p[1]], Plain(UnitName(p[2])) or ("Party " .. i)) end
  end
end

-- LB and RB as Blizzard has them now
local function sides()
  if ns.CVars:GetBool("GamepadSwapTargetModifiers") then return "PADRSHOULDER", "PADLSHOULDER" end
  return "PADLSHOULDER", "PADRSHOULDER"
end

local CARDS = {}

function CARDS.FRIENDLY_TARGETING(legend)
  local list, face = {}, legend.friendlyFaceEntries or {}
  group(list, legend.friendlyDpadEntries)
  add(list, face.bottom, "Yourself")
  add(list, face.left, "Your pet")
  if Plain(UnitExists("targettarget")) then add(list, face.right, "Target's target") end
  add(list, face.top, markWords(face.top, "GetNextFriendlyRaidTargetMarkerIndex"))
  local mine, other = sides()
  list[#list + 1] = { other, "Shortcuts" }
  return "Friendly", { mine }, list
end

function CARDS.HOSTILE_TARGETING(legend)
  local list, face = {}, legend.hostileFaceEntries or {}
  add(list, face.bottom, "Last enemy")
  add(list, face.left, "Ranged attack")
  if Plain(UnitExists("targettarget")) then add(list, face.right, "Target's target") end
  add(list, face.top, markWords(face.top, "GetNextHostileRaidTargetMarkerIndex"))
  local other, mine = sides()
  list[#list + 1] = { other, "Shortcuts" }
  return "Enemy", { mine }, list
end

function CARDS.MODIFIER()
  local list = {
    { "DIRPADHORIZONTAL", "Bar page" }, { "PADDUP", "Quests" }, { "PADDDOWN", "Chat" },
    { "PAD4", "Buffs" }, { "PAD3", "Weapon" }, { "PAD2", "Bags" },
  }
  if Plain(UnitExists("focus")) then list[#list + 1] = { "PAD1", "Focus" } end
  list[#list + 1] = { "PADRSTICK", "Look back" }
  list[#list + 1] = { "PADLSTICK", "Centre camera" }
  list[#list + 1] = { "<right-stick-vertical>", "Zoom" }
  return "Shortcuts", { "PADLSHOULDER", "PADRSHOULDER" }, list
end

function CARDS.HUD()
  return "Inspect the screen", { "PADBACK" },
    { { "DIRPADHORIZONTAL", "Previous / next" }, { "PAD1", "Select" }, { "PAD2", "Exit" } }
end

local function restLine()
  local friendly, hostile = sides()
  local list = { { friendly, "Friendly" }, { hostile, "Enemy" }, { "PADRSTICK", "Ping" }, { "PADLSTICK", "Auto-run" } }
  if friendly == "PADRSHOULDER" then list[1], list[2] = list[2], list[1] end -- LB first
  return list
end

-- the group Blizzard's legend shows now (its first member is the group's plate)
local function shownGroup(legend)
  for name, frames in pairs(legend.groups or {}) do
    if frames[1] and frames[1]:IsShown() then return name end
  end
end

--------------------------------------------------------------------------
-- The card and the line
--------------------------------------------------------------------------

function M:Build()
  local size = SIZES[ns.Input:Layout()] or SIZES.desktop
  self.size = size
  local root = CreateFrame("Frame", nil, UIParent)
  root:SetFrameStrata("LOW") -- as Blizzard's: windows go over it
  root:SetSize(1, 1)
  root:SetPoint("TOPLEFT", size.x, size.y)
  self.root = root

  local card = CreateFrame("Frame", nil, root)
  card:SetPoint("TOPLEFT")
  ns.Kit:Panel(card, "panel")
  card.title = Theme:CreateFontString(card, size.title)
  card.titleIcons, card.items = {}, {}
  for i = 1, 2 do
    card.titleIcons[i] = card:CreateTexture(nil, "ARTWORK")
    card.titleIcons[i]:SetSize(size.icon, size.icon)
  end
  card:SetAlpha(0)
  card:Hide()
  self.card = card

  local line = ns.Pad:Legend(root, size.icon, size.font)
  line:SetPoint("TOPLEFT")
  line:SetAlpha(0)
  line:Hide()
  self.line = line
end

local function setGlyph(tex, key)
  local atlas = ns.Gamepad:GlyphAtlas(key)
  if atlas then tex:SetAtlas(atlas) else tex:SetTexture(nil) end
end

-- the content as one string; the pad's own art is part of it (another controller)
local function signature(title, list)
  local parts = { title, tostring(ns.Gamepad:GlyphAtlas("PAD1")) }
  for _, e in ipairs(list) do parts[#parts + 1] = e[1] .. "=" .. e[2] end
  return table.concat(parts, "|")
end

function M:FillCard(title, titleKeys, list)
  local card, size = self.card, self.size
  local sig = signature(title, list)
  if sig == card.sig then return end
  card.sig = sig

  local x = PAD
  for i, icon in ipairs(card.titleIcons) do
    icon:SetShown(titleKeys[i] ~= nil)
    if titleKeys[i] then
      setGlyph(icon, titleKeys[i])
      icon:ClearAllPoints()
      icon:SetPoint("LEFT", card, "TOPLEFT", x, -(PAD + size.row / 2 - 2))
      x = x + size.icon + (titleKeys[i + 1] and 2 or ICON_GAP)
    end
  end
  card.title:ClearAllPoints()
  card.title:SetPoint("LEFT", card, "TOPLEFT", x, -(PAD + size.row / 2 - 2))
  card.title:SetText(title)
  local width = x + (Plain(card.title:GetStringWidth()) or 60)

  local top = PAD + size.row + 2
  local rows = #list <= ONE_COLUMN and #list or math.ceil(#list / 2)
  local left, colW = PAD, 0
  for i, entry in ipairs(list) do
    local it = card.items[i]
    if not it then
      it = { icon = card:CreateTexture(nil, "ARTWORK"), text = Theme:CreateFontString(card, size.font, "OVERLAY", nil, "medium") }
      it.icon:SetSize(size.icon, size.icon)
      it.text:SetWordWrap(false)
      it.text:SetTextColor(Theme:Color("textSecondary"))
      it.text:SetPoint("LEFT", it.icon, "RIGHT", ICON_GAP, 0)
      card.items[i] = it
    end
    local row = (i - 1) % rows
    if i > 1 and row == 0 then left, colW = left + colW + COL_GAP, 0 end
    setGlyph(it.icon, entry[1])
    it.text:SetText(entry[2])
    it.icon:ClearAllPoints()
    it.icon:SetPoint("LEFT", card, "TOPLEFT", left, -(top + row * size.row + size.row / 2))
    it.icon:Show()
    it.text:Show()
    colW = math.max(colW, size.icon + ICON_GAP + (Plain(it.text:GetStringWidth()) or 60))
    width = math.max(width, left + colW)
  end
  for i = #list + 1, #card.items do card.items[i].icon:Hide(); card.items[i].text:Hide() end
  card:SetSize(math.ceil(width + PAD), top + rows * size.row + PAD - 2)
end

function M:FillLine()
  local list = restLine()
  local sig = signature("", list)
  if sig == self.line.sig then return end
  self.line.sig = sig
  self.line:Set(list)
end

--------------------------------------------------------------------------
-- Following Blizzard's legend
--------------------------------------------------------------------------

function M:Update()
  local legend = _G.GamepadPersistentInputLegend
  if not legend then return end
  ns.Pad:Quiet(legend) -- once: it stays at alpha 0
  local name = shownGroup(legend)
  local make = name and CARDS[name]
  local cardOn = false
  if make then
    self.since = self.since or GetTime()
    local wait = name == "HUD" and 0 or DELAY[self.db.delay] or DELAY.short
    cardOn = GetTime() - self.since >= wait
    if cardOn then self:FillCard(make(legend)) end
  else
    self.since = nil
  end
  -- at rest, and until the card is due (a quick tap doesn't blink the line)
  local lineOn = self.db.when == "always" and not cardOn and (make ~= nil or name == "GAMEPLAY")
  if lineOn then self:FillLine() end
  self.cardOn, self.lineOn = cardOn, lineOn
end

local function fade(frame, to, elapsed)
  local a = frame.at or 0
  if a == to then return end
  a = a < to and math.min(to, a + FADE_IN * elapsed) or math.max(to, a - FADE_OUT * elapsed)
  frame.at = a
  frame:SetAlpha(a)
  frame:SetShown(a > 0)
end

function M:OnTick(elapsed)
  self.elapsed = (self.elapsed or 0) + elapsed
  if self.elapsed >= POLL then
    self.elapsed = 0
    ns:SafeCall("GamepadHints:update", self.Update, self)
  end
  if self.cardOn and self.line.at ~= 0 then -- they share the corner: never one over the other
    self.line.at = 0
    self.line:SetAlpha(0)
    self.line:Hide()
  end
  fade(self.card, self.cardOn and 1 or 0, elapsed)
  fade(self.line, self.lineOn and (self.card.at or 0) == 0 and ROW_ALPHA or 0, elapsed)
end

function M:OnEnable()
  if not self.root then self:Build() end
  self.root:SetScript("OnUpdate", function(_, elapsed) self:OnTick(elapsed) end)
  self.root:Show()
end

function M:OnDisable()
  if self.root then self.root:Hide() end
end

-- the switch, the line and the wait are all read on the next tick
function M:OnSettingChanged() end
