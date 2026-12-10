local ns = Shards -- the core's namespace (this file is part of a load-on-demand pack)

-- ObjectCard: the Shards tooltip for things in the world that are not units
-- or items: herbs, ore, chests, signs, doors (DESIGN.md "Object tooltip").
-- Mailboxes get no tooltip: the mail cursor says it already. Like UnitCard, Blizzard's GameTooltip keeps the work
-- and goes invisible while the card shows:
--   Silverleaf                                   (14/600, the line's colour)
--   Herbalism                          1 / 45    (skill needed: your rank /
--                                                 required, coloured by skill-up
--                                                 chance: red / orange / yellow /
--                                                 green / grey)
--   other lines, colours kept
--   Right-click to gather                         (gathering nodes, muted)
-- Only for world tooltips (the Tooltips module's default-anchor hook says
-- which); anything we can't read (secret text) stays Blizzard's.

local Theme = ns.Theme
local Style = ns.TooltipStyle
local Plain, IsSecret = ns.Compat.Plain, ns.Compat.IsSecret

local C = {}
ns.ObjectCard = C

-- the card hugs its text (a short name like "Fishing Bobber" gets a short
-- card); MIN_W only keeps a one-word name from looking like a chip
local PAD, PY, MIN_W, MAX_W, MAX_LINES = Style.PAD_X, Style.PAD_Y, 60, 280, 10

local function fs(parent, size, weight)
  local f = Theme:CreateFontString(parent, size, "OVERLAY", nil, weight or "medium")
  f:SetJustifyH("LEFT")
  f:SetJustifyV("TOP")
  f:SetWordWrap(true)
  return f
end

-- height of a wrapped font string: the game's measure, but never less than
-- its one-line width split over the column (the measure can lag a SetWidth
-- on a frame that isn't drawn yet)
local function wrappedHeight(s, natural, width, lineH)
  local h = Plain(s:GetStringHeight()) or lineH
  local lines = math.max(1, math.ceil((natural or 0) / math.max(1, width)))
  return math.max(h, lines * lineH)
end

local function plainText(text)
  return (text:gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", ""))
end

-- a Blizzard format string ("Requires %s") as a match pattern with captures
local function pattern(fmt)
  if type(fmt) ~= "string" then return nil end
  local p = fmt:gsub("([%(%)%.%%%+%-%*%?%[%]%^%$])", "%%%1")
  p = p:gsub("%%%%d", "(%%d+)"):gsub("%%%%s", "(.+)")
  return "^" .. p .. "$"
end
local REQUIRES_P = pattern(ITEM_REQ_SKILL or "Requires %s")

local function spellName(id)
  return Plain(C_Spell.GetSpellName(id))
end

-- gathering professions (Herbalism, Mining, Skinning), names from the game
local gathering
local function isGathering(skill)
  if not gathering then
    gathering = {}
    for _, id in ipairs({ 2366, 2575, 8613 }) do
      local n = spellName(id)
      if n then gathering[n] = true end
    end
    if type(PROFESSIONS_HERBALISM) == "string" then gathering[PROFESSIONS_HERBALISM] = true end
    if type(PROFESSIONS_MINING) == "string" then gathering[PROFESSIONS_MINING] = true end
  end
  return gathering[skill]
end

-- the player's rank in a skill, or nil
local function skillRank(skill)
  for i = 1, C_SkillInfo.GetNumSkillLines() do
    local s = C_SkillInfo.GetSkillLineInfo(i)
    if s and not Plain(s.isHeader) and Plain(s.name) == skill then return Plain(s.rank) end
  end
end

-- skill needed per gathering node (Classic values), for tooltips that only
-- say "Mining" / "Herbalism" without the number; English names, other
-- locales fall back to the number in the tooltip line when there is one
local NODE_SKILL = {
  ["Copper Vein"] = 1, ["Tin Vein"] = 65, ["Incendicite Mineral Vein"] = 65, ["Silver Vein"] = 75,
  ["Ooze Covered Silver Vein"] = 75, ["Lesser Bloodstone Deposit"] = 75, ["Iron Deposit"] = 125,
  ["Indurium Mineral Vein"] = 150, ["Gold Vein"] = 155, ["Ooze Covered Gold Vein"] = 155,
  ["Mithril Deposit"] = 175, ["Ooze Covered Mithril Deposit"] = 175, ["Truesilver Deposit"] = 230,
  ["Ooze Covered Truesilver Deposit"] = 230, ["Dark Iron Deposit"] = 230, ["Small Thorium Vein"] = 245,
  ["Ooze Covered Thorium Vein"] = 245, ["Rich Thorium Vein"] = 275, ["Ooze Covered Rich Thorium Vein"] = 275,
  ["Hakkari Thorium Vein"] = 275, ["Small Obsidian Chunk"] = 305, ["Large Obsidian Chunk"] = 305,
  ["Peacebloom"] = 1, ["Silverleaf"] = 1, ["Earthroot"] = 15, ["Mageroyal"] = 50, ["Briarthorn"] = 70,
  ["Stranglekelp"] = 85, ["Bruiseweed"] = 100, ["Wild Steelbloom"] = 115, ["Grave Moss"] = 120,
  ["Kingsblood"] = 125, ["Liferoot"] = 150, ["Fadeleaf"] = 160, ["Goldthorn"] = 170,
  ["Khadgar's Whisker"] = 185, ["Wintersbite"] = 195, ["Firebloom"] = 205, ["Purple Lotus"] = 210,
  ["Arthas' Tears"] = 220, ["Sungrass"] = 230, ["Blindweed"] = 235, ["Ghost Mushroom"] = 245,
  ["Gromsblood"] = 250, ["Golden Sansam"] = 260, ["Dreamfoil"] = 270, ["Mountain Silversage"] = 280,
  ["Plaguebloom"] = 285, ["Icecap"] = 290, ["Black Lotus"] = 300,
}

-- skill-up chance as the game's difficulty colours: red can't gather,
-- orange always skills up, yellow usually (from +25), green rarely (from
-- +50), grey never (from +100)
local FALLBACK = {
  impossible = { 1, 0.1, 0.1 }, verydifficult = { 1, 0.5, 0.25 }, difficult = { 1, 1, 0 },
  standard = { 0.25, 0.75, 0.25 }, trivial = { 0.5, 0.5, 0.5 },
}
local function skillColor(have, need)
  local key
  if have < need then key = "impossible"
  elseif have < need + 25 then key = "verydifficult"
  elseif have < need + 50 then key = "difficult"
  elseif have < need + 100 then key = "standard"
  else key = "trivial" end
  local c = QuestDifficultyColors and QuestDifficultyColors[key]
  if c and c.r then return { c.r, c.g, c.b } end
  return FALLBACK[key]
end

--------------------------------------------------------------------------
-- Frame
--------------------------------------------------------------------------

function C:Build()
  local f = CreateFrame("Frame", nil, ns.Tips:Layer(), "BackdropTemplate") -- the Tips layer: its alpha is Tips'
  f:SetFrameStrata("TOOLTIP")
  f:SetFrameLevel(50)
  f:SetClampedToScreen(true)
  Style:Glass(f)
  f.name = fs(f, 13, "semibold")
  f.name:SetWordWrap(true)
  f.rows = {}
  f.hint = fs(f, 10)
  f:Hide()

  -- follows Blizzard's tooltip while it is up (Tips fades it out after)
  f:SetScript("OnUpdate", function(frame)
    local tip = C.tip
    if tip and tip:IsShown() then Style:Follow(frame, tip) end
  end)
  self.frame = f
  return f
end

local function row(f, i)
  local r = f.rows[i]
  if r then return r end
  r = { left = fs(f, 11), right = fs(f, 11, "semibold") }
  r.right:SetJustifyH("RIGHT")
  r.right:SetWordWrap(false) -- "12 / 45": short, stays on one line
  f.rows[i] = r
  return r
end

--------------------------------------------------------------------------
-- Read + render
--------------------------------------------------------------------------

-- { name, nameColor, rows = { { left, lc, right, rc } }, hint } or nil
function C:Read(tip)
  local tipName = tip:GetName()
  local first = tipName and _G[tipName .. "TextLeft1"]
  local name = first and first:GetText()
  if not name or IsSecret(name) or name == "" then return nil end
  local data = { name = name, nameColor = { first:GetTextColor() }, rows = {} }
  for i = 2, math.min(tip:NumLines(), MAX_LINES + 1) do
    local L = _G[tipName .. "TextLeft" .. i]
    local R = _G[tipName .. "TextRight" .. i]
    local text = L and L:IsShown() and L:GetText()
    if text and IsSecret(text) then return nil end
    if text and text ~= "" then
      local lc = { L:GetTextColor() }
      local rtext = R and R:IsShown() and R:GetText()
      if IsSecret(rtext) or rtext == "" then rtext = nil end
      local entry = { left = text, lc = lc, right = rtext, rc = rtext and { R:GetTextColor() } }
      -- "Requires Herbalism (45)" / "Herbalism (45)": skill left, your rank
      -- / required right, in Blizzard's colour (it says if you can)
      local plain = plainText(text)
      local skill = REQUIRES_P and plain:match(REQUIRES_P) or plain
      local sname, need = skill:match("^(.-)%s*%((%d+)%)$")
      if not sname and isGathering(skill) then sname = skill end
      if sname and not rtext and (need or isGathering(sname)) then
        local have = tonumber(skillRank(sname))
        need = tonumber(need) or (isGathering(sname) and NODE_SKILL[plainText(name)]) or nil
        entry.left = sname
        entry.lc = { Theme:Color("textSecondary") }
        entry.right = need and ((have and (have .. " / ") or "") .. need) or (have and tostring(have)) or nil
        -- your rank against the node: orange / yellow / green / grey
        -- (Blizzard's line is only red or white)
        entry.rc = (have and need) and skillColor(have, need) or lc
        if isGathering(sname) then data.hint = "Right-click to gather" end
      end
      data.rows[#data.rows + 1] = entry
    end
  end
  return data
end

function C:Render()
  local data = self.data
  if not data then return end
  local f = self.frame or self:Build()

  -- width from the content, within MIN_W..MAX_W
  -- one-line widths first (width 0 = unwrapped), kept for the height maths
  f.name:SetWidth(0)
  f.name:SetText(data.name)
  local nameW = Plain(f.name:GetStringWidth()) or 120
  local w = nameW
  for i, d in ipairs(data.rows) do
    local r = row(f, i)
    r.left:SetWidth(0)
    r.left:SetText(d.left)
    r.right:SetText(d.right or "")
    d.leftW = Plain(r.left:GetStringWidth()) or 100
    d.rightW = d.right and (Plain(r.right:GetStringWidth()) or 30) or 0
    w = math.max(w, d.leftW + (d.right and (d.rightW + 16) or 0))
  end
  local hintW = 0
  if data.hint then
    f.hint:SetWidth(0)
    f.hint:SetText(data.hint)
    hintW = Plain(f.hint:GetStringWidth()) or 100
    w = math.max(w, hintW)
  end
  -- longer lines wrap at MAX_W; the card grows down to hold them
  local width = math.min(MAX_W, math.max(MIN_W, math.ceil(w) + PAD * 2))
  f:SetWidth(width)
  local inner = width - PAD * 2

  local y = PY
  f.name:SetWidth(inner)
  f.name:SetTextColor(unpack(data.nameColor))
  f.name:ClearAllPoints()
  f.name:SetPoint("TOPLEFT", PAD, -y)
  y = y + wrappedHeight(f.name, nameW, inner, 15)

  for i, d in ipairs(data.rows) do
    local r = f.rows[i]
    r.left:ClearAllPoints()
    r.left:SetPoint("TOPLEFT", PAD, -(y + 3))
    r.left:SetTextColor(unpack(d.lc))
    local col = inner
    if d.right then
      r.right:ClearAllPoints()
      r.right:SetPoint("TOPRIGHT", -PAD, -(y + 3))
      r.right:SetTextColor(unpack(d.rc))
      r.right:Show()
      col = inner - d.rightW - 12
    else
      r.right:Hide()
    end
    r.left:SetWidth(col)
    r.left:Show()
    y = y + 3 + wrappedHeight(r.left, d.leftW, col, 13)
  end
  for i = #data.rows + 1, #f.rows do f.rows[i].left:Hide(); f.rows[i].right:Hide() end

  if data.hint then
    f.hint:SetWidth(inner)
    f.hint:ClearAllPoints()
    f.hint:SetPoint("TOPLEFT", PAD, -(y + 4))
    f.hint:SetTextColor(Theme:Color("textMuted"))
    f.hint:Show()
    y = y + 4 + wrappedHeight(f.hint, hintW, inner, 12)
  else
    f.hint:Hide()
  end
  f:SetHeight(y + PY)
  f:Show()
end

--------------------------------------------------------------------------
-- As a Tips card (Core/TipsBlizzard.lua): Tips decides when it shows
--------------------------------------------------------------------------

-- objects whose tooltip says nothing the cursor doesn't (the mail cursor
-- already says "mailbox"): no tooltip at all, Blizzard's or ours
local QUIET = {}
for _, s in ipairs({ MINIMAP_TRACKING_MAILBOX, MAILBOX, "Mailbox" }) do
  if type(s) == "string" then QUIET[s] = true end
end

-- a world tooltip about a thing: not a unit (even one gone since), not an item
local function isObject(tip, info)
  if not (C.module and C.module:IsWorldTooltip(tip)) then return false end
  if info and info.dataType == "unit" then return false end
  if Plain(select(2, tip:GetUnit())) or Plain(UnitExists("mouseover")) then return false end
  if tip.GetItem and select(2, tip:GetItem()) then return false end
  return true
end

-- a Tips filter: a mailbox never gets a tooltip
local function quiet(tip)
  local m = C.module
  if not (m and m.enabled) or tip ~= GameTooltip or not isObject(tip) then return false end
  local tipName = tip:GetName()
  local first = tipName and _G[tipName .. "TextLeft1"]
  local name = first and first:GetText()
  if not name or IsSecret(name) then return false end
  return QUIET[plainText(name)] or false
end

C.name, C.priority = "object card", 30

function C:Enabled()
  local m = self.module
  return m and m.enabled and m.db.objectCard and true or false
end

function C:Match(tip, info)
  if tip ~= GameTooltip or not isObject(tip, info) then return nil end
  return self:Read(tip)
end

function C:Draw(data, tip)
  self.tip, self.data = tip, data
  -- where Blizzard's is, before it shows: never a frame at the last spot
  local f = self.frame or self:Build()
  local p, rel, rp, x, y = tip:GetPoint(1)
  if p then f:ClearAllPoints(); f:SetPoint(p, rel, rp, x, y) end
  self:Render()
end

function C:Enable(module)
  self.module = module
  ns.Tips:AddCard(self)
  if not self.filtered then
    self.filtered = true
    ns.Tips:AddFilter(quiet)
  end
end
