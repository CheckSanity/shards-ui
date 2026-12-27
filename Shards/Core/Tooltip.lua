local addonName, ns = ...

-- Aura tooltip in the Shards panel style (DESIGN.md "Heals, mana cost &
-- tooltips"):
--   [icon] Name ×3                     [Magic]
--          Debuff · from you
--   Description from the game's tooltip text.
--   [Magic] You can dispel this          (dispellable debuffs only)
--   9s left                         of 15s
--   ━━━━━━━━━━━━━━━━━━──────────          (live time bar)
--
--   ns.AuraTooltip:Show(ownerIcon, aura, position)   position: "above"|"below"|"belowRight"
--   aura.detail = "always": description without the detail key (player buffs)
--   aura.anchor: frame to sit beside, when the owner is a whole row
--   ns.AuraTooltip:Hide()
--
-- aura = { icon, name, count, duration, expirationTime, dispelName, mine,
--          unit, index, filter, helpful, sourceUnit, desc (preview only) }
-- Values may be secret: they go to widgets as-is, logic only uses Plain().

local Theme = ns.Theme
local Utils = ns.Utils
local Compat = ns.Compat
local Plain, IsSecret = Compat.Plain, Compat.IsSecret

local AuraTooltip = { name = "shards" } -- a Tips surface (Core/Tips.lua)
ns.AuraTooltip = AuraTooltip
ns.Tooltip = AuraTooltip -- the one Shards tooltip panel: auras, action buttons, ...

local WIDTH, PAD_X, PAD_Y, ICON = 280, 14, 12, 32
local TEXT_W = WIDTH - PAD_X * 2 - ICON - 10 -- text column beside the icon

-- Description only while a key is held (General setting "tooltipDetail":
-- "SHIFT" default, like items and quests; "ALT", "CTRL", "ALWAYS", "NEVER").
local DETAIL_KEYS = {
  ALT = { label = "Alt", down = function() return IsAltKeyDown() end },
  SHIFT = { label = "Shift", down = function() return IsShiftKeyDown() end },
  CTRL = { label = "Ctrl", down = function() return IsControlKeyDown() end },
}

local function detailMode()
  local general = ns.db and ns.db.profile.general
  return general and general.tooltipDetail or "SHIFT"
end

-- debuff type -> { background token, text token }
local DISPEL_CHIP = {
  Magic = { "chipMagicBg", "chipMagicText" },
  Curse = { "chipCurseBg", "chipCurseText" },
  Disease = { "chipDiseaseBg", "chipDiseaseText" },
  Poison = { "chipPoisonBg", "chipPoisonText" },
}

-- hours with their minutes ("1h 5m"): rounding up to whole hours read
-- "2h left" on a bar that was barely past half of 2h
local function formatTime(seconds)
  if seconds >= 3600 then
    local m = math.ceil(seconds / 60)
    local h, rest = math.floor(m / 60), m % 60
    return rest > 0 and (h .. "h " .. rest .. "m") or (h .. "h")
  end
  if seconds >= 60 then return math.ceil(seconds / 60) .. "m" end
  return math.ceil(seconds) .. "s"
end

-- Description: every text line of the game's own aura tooltip after the
-- name (what the aura does), minus the "N min remaining" line our time bar
-- already shows. Falls back to the spell's description.
local MAX_DESC_LINES = 4

-- Patterns for the game's "remaining" lines, built from its own (localized)
-- strings, e.g. SPELL_TIME_REMAINING_MIN = "%d min remaining".
local remainingPatterns = {}
for _, key in ipairs({ "SPELL_TIME_REMAINING_SEC", "SPELL_TIME_REMAINING_MIN",
  "SPELL_TIME_REMAINING_HOURS", "SPELL_TIME_REMAINING_DAYS" }) do
  local s = _G[key]
  if type(s) == "string" then
    s = s:gsub("|4[^;]*;", "\1")                       -- plural forms -> placeholder
    s = s:gsub("%%d", "\2")                            -- number -> placeholder
    s = s:gsub("([%(%)%.%%%+%-%*%?%[%]%^%$])", "%%%1") -- escape magic characters
    s = s:gsub("\1", ".-"):gsub("\2", "%%d+")
    table.insert(remainingPatterns, "^" .. s .. "$")
  end
end

-- Lines that only carry an ID ("Spell ID: 11574", "ID 11574", "11574"):
-- we show our own small spell ID under the text instead.
local function isIdLine(t, spellId)
  local s = t:gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", "") -- drop colour codes
  s = s:match("^%s*(.-)%s*$")
  if s:find("^%d+$") then return true end
  if s:find("[Ii][Dd]%s*[:#]?%s*%d+$") and #s <= 40 then return true end
  if spellId and #s <= 40 and s:find(tostring(spellId), 1, true) then return true end
  return false
end

-- An ID can also be glued to the end of a description line after a line
-- break ("Heals 970 over 15 sec.\nSpell ID: 139"): cut that part off.
local function stripIdSuffix(text)
  local t = Plain(text)
  if not t then return text end
  local cut = t:gsub("[\r\n]+[^\r\n]-[Ii][Dd]%s*[:#]?%s*%d+%s*$", "")
  return cut
end

local function skipLine(text, spellId)
  local t = Plain(text)
  if not t then return false end -- secret text: keep it, we can't inspect it
  if t == "" then return true end
  for _, p in ipairs(remainingPatterns) do
    if t:find(p) then return true end
  end
  return isIdLine(t, spellId)
end

AuraTooltip.SkipLine, AuraTooltip.StripIdSuffix = skipLine, stripIdSuffix -- shared with other users of the panel

local function descriptionLines(a)
  if a.desc then return { a.desc } end -- preview data
  local lines = {}
  local id = a.auraInstanceIDRaw -- may be secret: no "or" on it
  if type(id) == "nil" then id = a.auraInstanceID end
  local byId = C_TooltipInfo and (a.helpful and C_TooltipInfo.GetUnitBuffByAuraInstanceID
    or not a.helpful and C_TooltipInfo.GetUnitDebuffByAuraInstanceID or C_TooltipInfo.GetUnitAuraByAuraInstanceID)
  if a.unit and (a.index or (type(id) ~= "nil" and byId)) and C_TooltipInfo and (C_TooltipInfo.GetUnitAura or byId) then
    local ok, data
    if a.index and C_TooltipInfo.GetUnitAura then
      ok, data = pcall(C_TooltipInfo.GetUnitAura, a.unit, a.index, a.filter)
    else
      ok, data = pcall(byId, a.unit, id) -- secret IDs may go straight into the API
    end
    if ok and type(data) == "table" and not IsSecret(data) and type(data.lines) == "table" then
      for i = 2, #data.lines do
        local line = data.lines[i]
        local text = type(line) == "table" and line.leftText
        -- type() is safe on secrets; leftText can be nil or a (possibly secret) string
        if type(text) ~= "nil" and type(text) ~= "boolean" and not skipLine(text, Plain(a.spellId)) then
          lines[#lines + 1] = stripIdSuffix(text)
          if #lines >= MAX_DESC_LINES then break end
        end
      end
    end
  end
  if #lines == 0 then
    local id = Plain(a.spellId)
    if id then
      local d = C_Spell.GetSpellDescription(id)
      if type(d) ~= "nil" and not skipLine(d, id) then lines[1] = stripIdSuffix(d) end
    end
  end
  return lines
end

-- height of a wrapped description line: the game's measure lags on a font
-- string that hasn't been drawn yet (first Shift press reads one line), so
-- never less than its natural width split over the column
local function wrappedHeight(fs, width, drawn)
  local _, size = fs:GetFont()
  local lineH = (Plain(size) or 12) + (Plain(fs:GetSpacing()) or 2) + 1
  local h = Plain(fs:GetStringHeight())
  if drawn and h and h > 0 then return h end -- drawn once: the game's measure is right
  h = h or lineH
  local natural = fs.GetUnboundedStringWidth and Plain(fs:GetUnboundedStringWidth())
  if natural and natural > 0 then
    -- word wrap leaves ragged ends: allow a little slack per line
    local lines = math.ceil(natural / math.max(1, width * 0.92))
    h = math.max(h, lines * lineH)
  end
  return h
end

local function chip(parent)
  local c = CreateFrame("Frame", nil, parent, "BackdropTemplate")
  Theme:ApplyBackdrop(c, "raised")
  c:SetHeight(17)
  c.text = Theme:CreateFontString(c, 11)
  c.text:SetPoint("CENTER")
  return c
end

function AuraTooltip:Create()
  local f = Theme:ApplyTooltip(CreateFrame("Frame", nil, ns.Tips:Layer(), "BackdropTemplate"))
  f:SetFrameStrata("TOOLTIP")
  f:SetWidth(WIDTH)
  f:SetClampedToScreen(true)
  f:EnableMouse(false) -- never catches clicks or drags meant for the buttons under it
  f:Hide()

  f.icon = f:CreateTexture(nil, "ARTWORK")
  f.icon:SetSize(ICON, ICON)
  f.icon:SetPoint("TOPLEFT", PAD_X, -PAD_Y)
  f.icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)

  -- title uses the full width beside the icon and wraps (2 lines max)
  -- instead of being cut off; the type chip lives on the meta line below it
  f.name = Theme:CreateFontString(f, 14)
  f.name:SetPoint("TOPLEFT", f.icon, "TOPRIGHT", 10, -1)
  f.name:SetWidth(TEXT_W)
  f.name:SetJustifyH("LEFT")
  f.name:SetWordWrap(true)
  if f.name.SetMaxLines then f.name:SetMaxLines(2) end

  f.meta = Theme:CreateFontString(f, 11, "OVERLAY", nil, "medium")
  f.meta:SetPoint("TOPLEFT", f.name, "BOTTOMLEFT", 0, -3)
  f.meta:SetJustifyH("LEFT")
  f.meta:SetWordWrap(false)
  f.meta:SetTextColor(Theme:Color("textSecondary"))

  f.typeChip = chip(f)
  f.stats = {} -- stat rows, created on demand

  -- shown instead of the description until the detail key is held
  f.hint = Theme:CreateFontString(f, 11, "OVERLAY", nil, "medium")
  f.hint:SetPoint("TOPLEFT", PAD_X, -(PAD_Y + ICON + 10))
  f.hint:SetJustifyH("LEFT")
  f.hint:SetTextColor(Theme:Color("textMuted"))

  -- re-render when the detail key is pressed or released while open
  f:SetScript("OnEvent", function()
    if AuraTooltip.owner and AuraTooltip.aura and f:IsShown() then
      AuraTooltip.drawn = nil -- lines appear or go: measure them afresh
      AuraTooltip:ShowNow()
    end
  end)

  -- description: one font string per game tooltip line (no string joins, so
  -- secret texts stay displayable)
  f.descLines = {}
  for i = 1, 12 do -- auras use up to MAX_DESC_LINES, items more
    local fs = Theme:CreateFontString(f, 12, "OVERLAY", nil, "medium")
    fs:SetWidth(WIDTH - PAD_X * 2)
    fs:SetJustifyH("LEFT")
    fs:SetSpacing(2)
    fs:SetTextColor(Theme:Color("tooltipBody"))
    fs:Hide()
    f.descLines[i] = fs
  end

  -- optional, small, under the description (details view only)
  f.spellId = Theme:CreateFontString(f, 9, "OVERLAY", nil, "medium")
  f.spellId:SetJustifyH("RIGHT")
  f.spellId:SetTextColor(Theme:Color("textMuted"))
  f.spellId:Hide()

  -- optional last line (items: "Sells for 1 g 20 s")
  f.foot = Theme:CreateFontString(f, 11, "OVERLAY", nil, "medium")
  f.foot:SetJustifyH("LEFT")
  f.foot:SetTextColor(Theme:Color("textSecondary"))
  f.foot:Hide()

  local row = CreateFrame("Frame", nil, f, "BackdropTemplate")
  Theme:ApplyBackdrop(row, "dispelRowBg")
  row:SetHeight(30)
  row:SetPoint("LEFT", PAD_X, 0)
  row:SetPoint("RIGHT", -PAD_X, 0)
  row.chip = chip(row)
  row.chip:SetPoint("LEFT", 9, 0)
  row.text = Theme:CreateFontString(row, 12)
  row.text:SetPoint("LEFT", row.chip, "RIGHT", 8, 0)
  row.text:SetTextColor(Theme:Color("healText"))
  row.text:SetText("You can dispel this")
  f.dispelRow = row

  f.timeLeft = Theme:CreateFontString(f, 11)
  f.timeLeft:SetJustifyH("LEFT")
  f.timeLeft:SetTextColor(Theme:Color("tooltipTime"))
  f.timeTotal = Theme:CreateFontString(f, 11)
  f.timeTotal:SetJustifyH("RIGHT")
  f.timeTotal:SetTextColor(Theme:Color("tooltipTime"))
  f.timeBar = Theme:CreateStatusBar(f)
  f.timeBar:SetHeight(3)
  f.timeBar:SetStatusBarColor(Theme:Color("text"))

  f:SetScript("OnUpdate", function(self, elapsed) AuraTooltip:OnUpdate(elapsed) end)
  self.frame = f
end

local function setChip(c, text, colors)
  c.text:SetText(text)
  c:SetWidth((Plain(c.text:GetStringWidth()) or 50) + 10)
  if colors then
    c:SetBackdropColor(Theme:Color(colors[1]))
    c.text:SetTextColor(Theme:Color(colors[2]))
  else
    c:SetBackdropColor(Theme:Color("raised"))
    c.text:SetTextColor(Theme:Color("textSecondary"))
  end
end

-- ns.Tips decides when it shows: a short wait on a cold hover, at once
-- (redrawn in place) while another tooltip is up. opts.needAlt: only while
-- Alt is held.
function AuraTooltip:Show(owner, a, position, opts)
  if not (owner and a) then return end
  self.owner, self.aura, self.position = owner, a, position -- up or about to be (others read owner)
  if a.kind == "item" and not (opts and opts.kind) then -- items have their own wait (General)
    local o = { kind = "item" }
    for k, v in pairs(opts or {}) do o[k] = v end
    opts = o
  end
  ns.Tips:Show(owner, self, opts)
end

-- beside the icon, never over the frame it belongs to (a.anchor: the icon,
-- when the owner is the whole row)
function AuraTooltip:Place(f, anchor, position)
  f:ClearAllPoints()
  if position == "below" then
    f:SetPoint("TOPLEFT", anchor, "BOTTOMLEFT", 0, -6)
  elseif position == "belowRight" then -- rows on the right edge (player buffs)
    f:SetPoint("TOPRIGHT", anchor, "BOTTOMRIGHT", 0, -6)
  else
    f:SetPoint("BOTTOMLEFT", anchor, "TOPLEFT", 0, 6)
  end
end

function AuraTooltip:ShowNow()
  local owner, a, position = self.owner, self.aura, self.position
  local isAura = not a or not a.kind -- generic data sets a.kind ("action", ...)
  if not (owner and a) then return end
  if not self.frame then self:Create() end
  local f = self.frame

  f.icon:SetTexture(a.icon)

  -- name (+ stacks)
  local count = Plain(a.count)
  if type(a.name) == "nil" then
    f.name:SetText("")
  elseif count and count > 1 and not IsSecret(a.name) then
    f.name:SetText(a.name .. "  " .. Theme:Escape("warning") .. "×" .. count .. "|r")
  else
    f.name:SetText(a.name)
  end

  -- "Buff · from you" / "Debuff · from <name>"
  local kind = a.helpful and "Buff" or "Debuff"
  if a.meta then
    f.meta:SetText(a.meta)
  else
  -- the caster, when the game names it plainly, wins over a.mine; with no
  -- sure source the line says only Buff / Debuff
  local source = Plain(a.sourceUnit)
  local sourceExists = source and Plain(UnitExists(source)) == true
  local youCast = source == "player" or source == "pet" or source == "vehicle"
    or (sourceExists and (Plain(UnitIsUnit(source, "player")) == true or Plain(UnitIsUnit(source, "pet")) == true))
  if youCast or (not sourceExists and a.mine == true) then
    f.meta:SetText(kind .. " · from you")
  elseif sourceExists then
    f.meta:SetText(kind)
    pcall(f.meta.SetFormattedText, f.meta, "%s · from %s", kind, UnitName(source))
  elseif a.sourceName then
    f.meta:SetText(kind .. " · from " .. a.sourceName)
  else
    f.meta:SetText(kind)
  end
  end

  -- name colour: item quality for items, plain white otherwise
  if a.nameColor then
    f.name:SetTextColor(a.nameColor[1], a.nameColor[2], a.nameColor[3])
  else
    f.name:SetTextColor(Theme:Color("text"))
  end

  -- header: title may wrap to two lines; the type chip sits at the right of
  -- the meta line (debuffs only). "Physical" only when the game says there is
  -- no type; a secret type stays unlabelled.
  local nameH = Plain(f.name:GetStringHeight()) or 17
  local dispelName = Plain(a.dispelName)
  f.meta:SetWidth(TEXT_W)
  if a.chip then -- generic chip (actions: the key binding)
    setChip(f.typeChip, a.chip.text, a.chip.colors)
    f.typeChip:ClearAllPoints()
    f.typeChip:SetPoint("TOPRIGHT", f, "TOPRIGHT", -PAD_X, -(PAD_Y + nameH + 2))
    f.typeChip:Show()
    f.meta:SetWidth(TEXT_W - f.typeChip:GetWidth() - 6)
  elseif isAura and not a.helpful and (dispelName or type(a.dispelName) == "nil") then
    setChip(f.typeChip, dispelName or "Physical", dispelName and DISPEL_CHIP[dispelName])
    f.typeChip:ClearAllPoints()
    f.typeChip:SetPoint("TOPRIGHT", f, "TOPRIGHT", -PAD_X, -(PAD_Y + nameH + 2))
    f.typeChip:Show()
    f.meta:SetWidth(TEXT_W - f.typeChip:GetWidth() - 6)
  else
    f.typeChip:Hide()
  end
  local y = PAD_Y + math.max(ICON, 1 + nameH + 3 + 14)

  -- stat rows (actions: "Mana 120  |  30 yd range", "1.5 sec cast  |  8 sec cooldown")
  for _, row in ipairs(f.stats) do row.l:Hide(); row.r:Hide() end
  local gap = 10
  for i, s in ipairs(a.stats or {}) do
    local row = f.stats[i]
    if not row then
      row = { l = Theme:CreateFontString(f, 11, "OVERLAY", nil, "medium"), r = Theme:CreateFontString(f, 11, "OVERLAY", nil, "medium") }
      row.l:SetJustifyH("LEFT"); row.r:SetJustifyH("RIGHT")
      row.l:SetTextColor(Theme:Color("textSecondary")); row.r:SetTextColor(Theme:Color("textSecondary"))
      f.stats[i] = row
    end
    row.l:ClearAllPoints(); row.l:SetPoint("TOPLEFT", PAD_X, -(y + gap))
    row.r:ClearAllPoints(); row.r:SetPoint("TOPRIGHT", -PAD_X, -(y + gap))
    -- optional colours (items: red requirements)
    if s[3] then row.l:SetTextColor(s[3][1], s[3][2], s[3][3]) else row.l:SetTextColor(Theme:Color("textSecondary")) end
    if s[4] then row.r:SetTextColor(s[4][1], s[4][2], s[4][3]) else row.r:SetTextColor(Theme:Color("textSecondary")) end
    if type(s[1]) ~= "nil" then row.l:SetText(s[1]); row.l:Show() end
    if type(s[2]) ~= "nil" then row.r:SetText(s[2]); row.r:Show() end
    y = y + gap + 14
    gap = 2
  end

  -- description: only while the detail key is held (or always / never)
  local mode = detailMode()
  local key = DETAIL_KEYS[mode]
  local keyDetails = mode == "ALWAYS" or (key and key.down()) or false
  local showDetails = keyDetails or a.detail == "always"
  local lines = a.lines or descriptionLines(a)
  for _, fs in ipairs(f.descLines) do fs:Hide() end
  f.hint:Hide()
  if #lines > 0 and showDetails then
    local gap = 10
    for i, text in ipairs(lines) do
      if i > #f.descLines then break end
      local fs = f.descLines[i]
      fs:SetText(text)
      local col = a.lineColors and a.lineColors[i] -- items: green "Equip:" lines and such
      if col then fs:SetTextColor(col[1], col[2], col[3]) else fs:SetTextColor(Theme:Color("tooltipBody")) end
      fs:ClearAllPoints()
      fs:SetPoint("TOPLEFT", PAD_X, -(y + gap))
      fs:Show()
      y = y + gap + wrappedHeight(fs, WIDTH - PAD_X * 2, self.drawn == a)
      gap = 4
    end
  end

  -- spell ID: right under the description, small and muted (details only)
  local spellId = Plain(a.spellId)
  if keyDetails and spellId then -- the ID only with the detail key, even when the text is always shown
    f.spellId:SetText("Spell ID " .. spellId)
    f.spellId:ClearAllPoints()
    f.spellId:SetPoint("TOPLEFT", PAD_X, -(y + 4))
    f.spellId:Show()
    y = y + 4 + 10
  else
    f.spellId:Hide()
  end

  -- without the key: just a hint that details exist
  if not showDetails and #lines > 0 and key then
    f.hint:SetText("Hold " .. key.label .. " for details")
    f.hint:ClearAllPoints()
    f.hint:SetPoint("TOPLEFT", PAD_X, -(y + 8))
    f.hint:Show()
    y = y + 8 + 14
  end

  -- footer line
  if a.footer then
    f.foot:SetText(a.footer)
    f.foot:ClearAllPoints()
    f.foot:SetPoint("TOPLEFT", PAD_X, -(y + 10))
    f.foot:Show()
    y = y + 10 + 14
  else
    f.foot:Hide()
  end

  -- "You can dispel this"
  local canDispel = isAura and not a.helpful and dispelName and ns.Compat.CanDispel(dispelName)
  if canDispel then
    setChip(f.dispelRow.chip, dispelName, DISPEL_CHIP[dispelName])
    f.dispelRow:ClearAllPoints()
    f.dispelRow:SetPoint("TOPLEFT", PAD_X, -(y + 10))
    f.dispelRow:SetPoint("TOPRIGHT", -PAD_X, -(y + 10))
    f.dispelRow:Show()
    y = y + 10 + 30
  else
    f.dispelRow:Hide()
  end

  -- time left (only when timing is readable)
  local duration, expires = Plain(a.duration), Plain(a.expirationTime)
  self.expires, self.duration = nil, nil
  if duration and expires and duration > 0 then
    -- a stack that added time can leave more than the base duration: the
    -- bar's total is then what is left now
    duration = math.max(duration, expires - GetTime())
    self.expires, self.duration = expires, duration
    f.timeLeft:ClearAllPoints()
    f.timeLeft:SetPoint("TOPLEFT", PAD_X, -(y + 12))
    f.timeTotal:ClearAllPoints()
    f.timeTotal:SetPoint("TOPRIGHT", -PAD_X, -(y + 12))
    f.timeTotal:SetText("of " .. formatTime(duration))
    f.timeBar:ClearAllPoints()
    f.timeBar:SetPoint("TOPLEFT", PAD_X, -(y + 12 + 15))
    f.timeBar:SetPoint("TOPRIGHT", -PAD_X, -(y + 12 + 15))
    f.timeBar:SetMinMaxValues(0, duration)
    f.timeLeft:Show(); f.timeTotal:Show(); f.timeBar:Show()
    y = y + 12 + 15 + 3
    self:OnUpdate(1)
  else
    f.timeLeft:Hide(); f.timeTotal:Hide(); f.timeBar:Hide()
  end

  f:SetHeight(y + PAD_Y)
  f:RegisterEvent("MODIFIER_STATE_CHANGED")

  self:Place(f, a.anchor or owner, position)
  f:Show()

  -- description lines just shown: lay out once more next frame, when they
  -- are drawn and measure true (keeps the panel from being cut short)
  if self.drawn ~= a and f.descLines[1]:IsShown() then
    C_Timer.After(0, function()
      if self.aura == a and f:IsShown() then
        self.drawn = a
        self:ShowNow()
      end
    end)
  end
end

function AuraTooltip:OnUpdate(elapsed)
  if not self.expires then return end
  self.elapsed = (self.elapsed or 0) + elapsed
  if self.elapsed < 0.1 then return end
  self.elapsed = 0
  local left = math.max(0, self.expires - GetTime())
  self.frame.timeLeft:SetText(formatTime(left) .. " left")
  self.frame.timeBar:SetValue(left)
end

-- owner: the cursor left this icon (Tips closes after a short hold, only if
-- the tooltip is this icon's); nil: closes now
function AuraTooltip:Hide(owner)
  if owner == nil then return ns.Tips:Drop(self) end
  -- Tips knows the owner even after a click closed the panel
  if ns.Tips.surface == self then ns.Tips:Leave(owner) end
end

function AuraTooltip:HideNow()
  if self.frame then
    self.frame:UnregisterEvent("MODIFIER_STATE_CHANGED")
    self.frame:Hide()
  end
  self.owner, self.aura, self.expires, self.drawn = nil, nil, nil, nil
end
