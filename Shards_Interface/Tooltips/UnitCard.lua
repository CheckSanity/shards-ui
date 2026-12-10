local ns = Shards -- the core's namespace (this file is part of a load-on-demand pack)

-- UnitCard: the Shards unit tooltip (DESIGN.md "Unit tooltip"), shown in
-- place of Blizzard's unit tooltip. Like ItemTip, Blizzard's GameTooltip
-- keeps doing the work (placement, lines from quests and other addons) and
-- is only made invisible while the card shows. Glass, compact:
--   Name (class / reaction colour, lifted)              AFK  [PvP swords]
--   <Guild> Rank   |   <NPC title>
--   [26] Gnome Warrior   |   [18] Humanoid · Elite
--   [1.2k / 1.6k ━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━ 72%]  health bar, text inside
--   Target                                             Gharrok  (or "Targeting you")
--   Location                                           Duskwood  (group members)
--   other lines of Blizzard's tooltip (quest progress, addons), colours kept
-- Compact in combat (Tooltips setting): name, level and a thin bar.
-- A Tips card (Core/TipsBlizzard.lua): it only reads and draws. When it
-- shows, lingers and goes is ns.Tips' call; it never hides anything itself.
-- Values may be secret: they go to widgets as-is, logic uses Plain().

local Theme, Utils = ns.Theme, ns.Utils
local Style = ns.TooltipStyle
local Plain, IsSecret = ns.Compat.Plain, ns.Compat.IsSecret

local C = {}
ns.UnitCard = C

local W, MAX_EXTRA = 210, 12
local PX, PY = Style.PAD_X, Style.PAD_Y
local BAR_H, BAR_THIN = 12, 4
local abbreviate = Utils.AbbreviateSecret

local function fs(parent, size, weight)
  local f = Theme:CreateFontString(parent, size, "OVERLAY", nil, weight or "medium")
  f:SetJustifyH("LEFT")
  f:SetWordWrap(false)
  return f
end

local function hex(r, g, b, text)
  return string.format("|cff%02x%02x%02x%s|r", r * 255, g * 255, b * 255, text)
end

--------------------------------------------------------------------------
-- Unit facts
--------------------------------------------------------------------------

local function reactionKey(unit)
  if UnitIsTapDenied and Plain(UnitIsTapDenied(unit)) then return "tapped" end
  local reaction = ns.Compat.Reaction(unit)
  if not reaction then return "neutral" end
  if reaction <= 3 then return "hostile" end
  if reaction == 4 then return "neutral" end
  return "friendly"
end

-- base colour: class for players, reaction for the rest
local function unitColor(unit)
  if Plain(UnitIsPlayer(unit)) then
    local class = Plain(select(2, UnitClass(unit)))
    if class then return Theme:ClassColor(class) end
  end
  return Theme:Color(reactionKey(unit))
end

-- where a group member is (not you): the raid roster's zone, else the zone
-- of the map the game places them on; "Offline" when they are. nil: not in
-- your group, or the game doesn't say.
local function groupZone(unit)
  if Plain(UnitIsUnit(unit, "player")) then return nil end
  local raidIndex = Plain(UnitInRaid(unit))
  if not raidIndex and not Plain(UnitInParty(unit)) then return nil end
  if UnitIsConnected and Plain(UnitIsConnected(unit)) == false then
    return PLAYER_OFFLINE or "Offline", true
  end
  if raidIndex and GetRaidRosterInfo then
    local zone = Plain(select(7, GetRaidRosterInfo(raidIndex)))
    if type(zone) == "string" and zone ~= "" then return zone end
  end
  local map = C_Map and C_Map.GetBestMapForUnit and Plain(C_Map.GetBestMapForUnit(unit))
  local info = map and C_Map.GetMapInfo(map)
  local name = info and Plain(info.name)
  if type(name) == "string" and name ~= "" then return name end
  return nil
end

local TAGS = {
  elite = { "Elite", "warning" },
  rareelite = { "Rare elite", "textSecondary" },
  rare = { "Rare", "textSecondary" },
  worldboss = { "Boss", "danger" },
}

-- "Level", Blizzard's word, to recognise the level line
local LEVEL_WORD = type(LEVEL) == "string" and LEVEL or "Level"

local function plainText(text)
  return (text:gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", ""))
end

--------------------------------------------------------------------------
-- Frame
--------------------------------------------------------------------------

function C:Build()
  local f = CreateFrame("Frame", nil, ns.Tips:Layer(), "BackdropTemplate") -- the Tips layer: its alpha is Tips'
  f:SetFrameStrata("TOOLTIP")
  f:SetFrameLevel(50)
  f:SetClampedToScreen(true)
  f:SetWidth(W)
  Style:Glass(f)

  f.name = fs(f, 13, "semibold")
  f.tag = fs(f, 10, "semibold")
  f.tag:SetJustifyH("RIGHT")
  -- PvP flag: the micro menu's crossed swords, top right
  f.pvp = f:CreateTexture(nil, "OVERLAY")
  f.pvp:SetSize(12, 12)
  f.pvp:SetTexture(ns.Kit.ICONS .. "mi-pvp")
  f.sub = fs(f, 11)

  f.chip = CreateFrame("Frame", nil, f)
  f.chip:SetHeight(14)
  f.chip.bg = f.chip:CreateTexture(nil, "ARTWORK")
  f.chip.bg:SetAllPoints()
  f.chip.text = fs(f.chip, 10, "semibold")
  f.chip.text:SetPoint("CENTER", 0, 0)
  f.kind = fs(f, 11)

  f.bar = Theme:CreateStatusBar(f)
  f.bar:SetStatusBarTexture(Theme.media.flat)
  f.hpLeft = fs(f.bar, 10, "semibold")
  f.hpLeft:SetPoint("LEFT", 4, 0)
  f.hpRight = fs(f.bar, 10, "semibold")
  f.hpRight:SetJustifyH("RIGHT")
  f.hpRight:SetPoint("RIGHT", -4, 0)

  f.targetLabel = fs(f, 11)
  f.targetName = fs(f, 11, "semibold")
  f.targetName:SetJustifyH("RIGHT")

  f.locLabel = fs(f, 11)
  f.locLabel:SetText("Location")
  f.locLabel:SetTextColor(Theme:Color("textMuted"))
  f.locName = fs(f, 11, "semibold")
  f.locName:SetJustifyH("RIGHT")

  f.extra = {}
  f:Hide()

  f:SetScript("OnUpdate", function(frame, elapsed) C:OnUpdate(frame, elapsed) end)
  self.frame = f
  return f
end

-- still hovering the unit this card is about? Asked by Tips each frame:
-- false starts the leave (hold, fade), true during it brings it back. World
-- tooltips only (nil: no opinion; frames' tooltips end on their OnLeave).
function C:Hovered(tip)
  local unit = self.unit
  if not (unit and tip and Style:IsWorld(self.module, tip)) then return nil end
  if not Plain(UnitExists("mouseover")) or ns.Tips:AimBlocked() then return false end
  if unit == "mouseover" then return true end
  return Plain(UnitIsUnit(unit, "mouseover")) ~= false
end

-- sit where Blizzard's tooltip is (the Tooltips module may move it each frame)
local function place(frame, tip) Style:Follow(frame, tip) end

-- follows Blizzard's tooltip while it is up; once the game hid it (Tips is
-- fading the card out) it stays where and as it is
function C:OnUpdate(frame, elapsed)
  local tip = self.tip
  if not tip or not tip:IsShown() then return end
  place(frame, tip)
  -- live health / target, a few times a second
  self.elapsed = (self.elapsed or 0) + elapsed
  if self.elapsed > 0.2 then
    self.elapsed = 0
    if self.unit and Plain(UnitExists(self.unit)) then ns:SafeCall("UnitCard:render", self.Render, self) end
  end
end

local function extraLine(f, i)
  local l = f.extra[i]
  if l then return l end
  l = { left = fs(f, 11), right = fs(f, 11) }
  l.left:SetWordWrap(true)
  l.right:SetJustifyH("RIGHT")
  f.extra[i] = l
  return l
end

--------------------------------------------------------------------------
-- Render
--------------------------------------------------------------------------

function C:SetHealthText(f, unit)
  f.hpLeft:SetText("")
  f.hpRight:SetText("")
  local hp, max = UnitHealth(unit), UnitHealthMax(unit)
  if IsSecret(hp, max) then
    -- secret: the game's own helpers format them (one may be missing)
    pcall(function() f.hpLeft:SetText(abbreviate(hp)) end)
    pcall(function()
      if UnitHealthPercent and CurveConstants and CurveConstants.ScaleTo100 then
        local p = UnitHealthPercent(unit, true, CurveConstants.ScaleTo100)
        if type(p) ~= "nil" then f.hpRight:SetFormattedText("%.0f%%", p) end
      end
    end)
    return
  end
  if not hp or not max or max <= 0 then return end
  f.hpLeft:SetText(Utils.ShortValue(hp) .. " / " .. Utils.ShortValue(max))
  f.hpRight:SetText(math.floor(hp / max * 100 + 0.5) .. "%")
end

function C:Render()
  local tip, unit = self.tip, self.unit
  if not tip or not unit then return end
  if not Plain(UnitExists(unit)) then return end -- gone: the card keeps what it showed (Tips ends it)
  local f = self.frame or self:Build()
  local db = self.module.db
  local compact = self.module:Compact() and self.module:IsWorldTooltip(tip)
  local isPlayer = Plain(UnitIsPlayer(unit))
  local dead = Plain(UnitIsDeadOrGhost(unit))
  local r, g, b = unitColor(unit)
  if reactionKey(unit) == "tapped" and not isPlayer then r, g, b = Theme:Color("tapped") end
  local y = PY

  -- level and its colour (difficulty, for enemies)
  local lvl = UnitLevel(unit)
  local plainLvl = Plain(lvl)
  local lr, lg, lb = Theme:Color("textSecondary")
  if plainLvl and plainLvl ~= 0 and ns.Compat.Attackable(unit) and GetQuestDifficultyColor then
    local c = GetQuestDifficultyColor(plainLvl < 0 and 99 or plainLvl)
    lr, lg, lb = c.r, c.g, c.b
  end
  local lvlText = plainLvl and (plainLvl < 0 and "??" or tostring(plainLvl)) or nil

  -- name row: the PvP symbol in the top right corner, AFK / DND (compact:
  -- the level) left of it
  f.name:SetText(UnitName(unit))
  f.name:SetTextColor(Theme:Lighten(0.2, r, g, b))
  local pvp = isPlayer and Plain(UnitIsPVP(unit))
  f.pvp:ClearAllPoints()
  f.pvp:SetPoint("TOPRIGHT", -PX, -(y + 1))
  f.pvp:SetVertexColor(Theme:Color("warning"))
  f.pvp:SetShown(pvp and true or false)
  local tag = ""
  if compact then
    tag = lvlText and hex(lr, lg, lb, lvlText) or ""
  elseif isPlayer then
    if Plain(UnitIsAFK(unit)) then tag = Theme:Escape("textSecondary") .. "AFK|r"
    elseif Plain(UnitIsDND(unit)) then tag = Theme:Escape("textSecondary") .. "DND|r" end
  end
  f.tag:SetText(tag)
  f.tag:ClearAllPoints()
  if pvp then f.tag:SetPoint("RIGHT", f.pvp, "LEFT", -4, 0)
  else f.tag:SetPoint("TOPRIGHT", -PX, -(y + 1)) end
  f.name:ClearAllPoints()
  f.name:SetPoint("TOPLEFT", PX, -y)
  f.name:SetPoint("RIGHT", f.tag, "LEFT", -6, 0)
  y = y + 15

  -- guild / NPC title
  local subtitle
  local guild, rank = GetGuildInfo(unit)
  guild, rank = Plain(guild), Plain(rank)
  if not compact and isPlayer and guild and db.guild then
    local gr, gg, gb = Theme:Lighten(0.35, Theme:Color("success"))
    subtitle = hex(gr, gg, gb, "<" .. guild .. ">")
      .. (rank and rank ~= "" and (" " .. Theme:Escape("textMuted") .. rank .. "|r") or "")
  elseif not compact and not isPlayer and self.title then
    subtitle = Theme:Escape("textSecondary") .. self.title .. "|r"
  end
  if subtitle then
    f.sub:SetText(subtitle)
    f.sub:ClearAllPoints()
    f.sub:SetPoint("TOPLEFT", PX, -y)
    f.sub:SetPoint("RIGHT", -PX, 0)
    f.sub:Show()
    y = y + 13
  else
    f.sub:Hide()
  end

  -- level chip + race / class or creature type, then Elite / Rare / Boss
  if not compact then
    f.chip.bg:SetColorTexture(1, 1, 1, 0.08)
    if lvlText then f.chip.text:SetText(lvlText)
    else pcall(f.chip.text.SetFormattedText, f.chip.text, "%d", lvl) end
    f.chip.text:SetTextColor(lr, lg, lb)
    f.chip:SetWidth(math.max(16, (Plain(f.chip.text:GetStringWidth()) or 12) + 8))
    f.chip:ClearAllPoints()
    f.chip:SetPoint("TOPLEFT", PX, -(y + 1))
    f.chip:Show()
    local parts = {}
    if isPlayer then
      local race = Plain(UnitRace(unit))
      local className, class = UnitClass(unit)
      className, class = Plain(className), Plain(class)
      local cr, cg, cb = Theme:ClassColor(class)
      local who = (race and (Theme:Escape("textSecondary") .. race .. "|r ") or "")
        .. (className and hex(cr, cg, cb, className) or "")
      if who ~= "" then parts[#parts + 1] = who end
    else
      local family = Plain(UnitCreatureFamily and UnitCreatureFamily(unit))
      local ctype = Plain(UnitCreatureType(unit))
      if family or ctype then parts[#parts + 1] = Theme:Escape("textSecondary") .. (family or ctype) .. "|r" end
      local t = TAGS[Plain(UnitClassification(unit)) or ""]
      if t then parts[#parts + 1] = Theme:Escape(t[2]) .. t[1] .. "|r" end
    end
    f.kind:SetText(table.concat(parts, Theme:Escape("textMuted") .. " · |r"))
    f.kind:ClearAllPoints()
    f.kind:SetPoint("LEFT", f.chip, "RIGHT", 6, 0)
    f.kind:SetPoint("RIGHT", f, "RIGHT", -PX, 0)
    f.kind:Show()
    y = y + 16
  else
    f.chip:Hide()
    f.kind:Hide()
  end

  -- health: numbers inside the bar; a thin bar when there are none
  local text = not compact and (db.healthText or dead)
  local barH = text and BAR_H or BAR_THIN
  f.bar:SetHeight(barH)
  f.bar:ClearAllPoints()
  f.bar:SetPoint("TOPLEFT", PX, -(y + 2))
  f.bar:SetPoint("RIGHT", -PX, 0)
  f.bar:SetStatusBarColor(Theme:HealthTint(r, g, b))
  f.bar:SetMinMaxValues(0, UnitHealthMax(unit))
  f.bar:SetValue(dead and 0 or UnitHealth(unit))
  if text then
    if dead then
      f.hpLeft:SetText(DEAD or "Dead")
      f.hpRight:SetText("")
      f.hpLeft:SetTextColor(Theme:Color("textMuted"))
    else
      self:SetHealthText(f, unit)
      f.hpLeft:SetTextColor(Theme:Color("text"))
    end
    f.hpRight:SetTextColor(Theme:Color("textSecondary"))
    f.hpLeft:Show(); f.hpRight:Show()
  else
    f.hpLeft:Hide(); f.hpRight:Hide()
  end
  y = y + 2 + barH

  -- target
  local tgt = unit .. "target"
  if not compact and db.target and not dead and Plain(UnitExists(tgt)) then
    local onYou = Plain(UnitIsUnit(tgt, "player"))
    f.targetLabel:ClearAllPoints()
    f.targetLabel:SetPoint("TOPLEFT", PX, -(y + 3))
    f.targetName:ClearAllPoints()
    f.targetName:SetPoint("TOPRIGHT", -PX, -(y + 3))
    f.targetName:SetPoint("LEFT", f.targetLabel, "RIGHT", 8, 0)
    if onYou and ns.Compat.Attackable(unit) then
      f.targetLabel:SetText("Targeting you")
      f.targetLabel:SetTextColor(Theme:Color("danger"))
      f.targetName:SetText("")
    else
      f.targetLabel:SetText(TARGET or "Target")
      f.targetLabel:SetTextColor(Theme:Color("textMuted"))
      if onYou then
        f.targetName:SetText(YOU or "You")
        f.targetName:SetTextColor(Theme:Color("text"))
      else
        f.targetName:SetText(UnitName(tgt))
        f.targetName:SetTextColor(Theme:Lighten(0.2, unitColor(tgt)))
      end
    end
    f.targetLabel:Show(); f.targetName:Show()
    y = y + 3 + 13
  else
    f.targetLabel:Hide(); f.targetName:Hide()
  end

  -- location: where a group member is (party / raid frames, or in the world)
  local zone, offline
  if not compact then zone, offline = groupZone(unit) end
  if zone then
    f.locLabel:ClearAllPoints()
    f.locLabel:SetPoint("TOPLEFT", PX, -(y + 3))
    f.locName:ClearAllPoints()
    f.locName:SetPoint("TOPRIGHT", -PX, -(y + 3))
    f.locName:SetPoint("LEFT", f.locLabel, "RIGHT", 8, 0)
    f.locName:SetText(zone)
    -- your own zone reads quieter than somewhere else
    local here = not offline and zone == Plain(GetRealZoneText())
    f.locName:SetTextColor(Theme:Color((offline or here) and "textSecondary" or "text"))
    f.locLabel:Show(); f.locName:Show()
    y = y + 3 + 13
  else
    f.locLabel:Hide(); f.locName:Hide()
  end

  -- Blizzard's other lines: quest progress, other addons
  local n = 0
  if not compact then
    for i, line in ipairs(self.extraLines or {}) do
      if i > MAX_EXTRA then break end
      n = i
      local l = extraLine(f, i)
      l.left:ClearAllPoints()
      l.left:SetPoint("TOPLEFT", PX, -(y + 2))
      if line.right then
        l.right:ClearAllPoints()
        l.right:SetPoint("TOPRIGHT", -PX, -(y + 2))
        l.right:SetText(line.right)
        l.right:SetTextColor(unpack(line.rc))
        l.right:Show()
        l.left:SetPoint("RIGHT", l.right, "LEFT", -8, 0)
      else
        l.right:Hide()
        l.left:SetPoint("RIGHT", -PX, 0)
      end
      l.left:SetText(line.left)
      l.left:SetTextColor(unpack(line.lc))
      l.left:Show()
      y = y + 2 + math.max(13, Plain(l.left:GetStringHeight()) or 13)
    end
  end
  for i = n + 1, #f.extra do f.extra[i].left:Hide(); f.extra[i].right:Hide() end

  f:SetHeight(y + PY)
  f:SetAlpha(1)
  -- placed before it appears: never a frame at the last hover's spot
  if not f:IsShown() then place(f, tip) end
  f:Show()
end

-- Blizzard's lines we don't draw ourselves; nil if we can't read them.
-- Dropped: name, guild, the level / race / class / type line in any wording
-- ("Level 26 Gnome Warrior (Player)", "26 Gnome Warrior", "Warrior"), faction,
-- PvP, corpse.
function C:ReadLines(tip, unit)
  local tipName = tip:GetName()
  local first = tipName and _G[tipName .. "TextLeft1"]
  local firstText = first and first:GetText()
  if not firstText or IsSecret(firstText) then return nil end
  local name = Plain(UnitName(unit)) or ""
  local guild = Plain(GetGuildInfo(unit))
  local isPlayer = Plain(UnitIsPlayer(unit))
  local race = isPlayer and Plain(UnitRace(unit))
  local className = isPlayer and Plain(UnitClass(unit))
  local ctype = not isPlayer and Plain(UnitCreatureType(unit))
  local family = not isPlayer and Plain(UnitCreatureFamily and UnitCreatureFamily(unit))
  local skip = {
    [FACTION_ALLIANCE or "Alliance"] = true, [FACTION_HORDE or "Horde"] = true,
    [PVP or "PvP"] = true, [CORPSE or "Corpse"] = true, [DEAD or "Dead"] = true,
  }
  local function has(plain, word) return word and word ~= "" and plain:find(word, 1, true) end
  local lines, title = {}, nil
  for i = 2, tip:NumLines() do
    local L = _G[tipName .. "TextLeft" .. i]
    local R = _G[tipName .. "TextRight" .. i]
    local text = L and L:IsShown() and L:GetText()
    if text and text ~= "" and not IsSecret(text) then
      local plain = plainText(text):gsub("^%s+", ""):gsub("%s+$", "")
      local drop = skip[plain]
        or plain:find(LEVEL_WORD, 1, true) == 1
        or plain:find("^%d+%s") or plain:find("^%?%?%s")
        or has(plain, race) or has(plain, className)
        or plain == ctype or plain == family
        -- the name again (players: "Name-Realm", titles); not quest lines
        -- that mention it ("Defias Pillager slain: 3/10")
        or (name ~= "" and (plain == name or (isPlayer and plain:find(name, 1, true))))
        or (guild and (plain == guild or plain:find("<" .. guild, 1, true) == 1 or plain:find(guild, 1, true) == 1))
      if not drop and i == 2 and not isPlayer and plain:find("^<.*>$") then
        title, drop = plain, true
      end
      if not drop then
        local rtext = R and R:IsShown() and R:GetText()
        if IsSecret(rtext) or rtext == "" then rtext = nil end
        lines[#lines + 1] = {
          left = text, lc = { L:GetTextColor() },
          right = rtext, rc = rtext and { R:GetTextColor() } or nil,
        }
      end
    end
  end
  return lines, title
end

--------------------------------------------------------------------------
-- As a Tips card (Core/TipsBlizzard.lua): Tips decides when it shows
--------------------------------------------------------------------------

C.name, C.priority = "unit card", 20

function C:Enabled()
  local m = self.module
  return m and m.enabled and m.db.unitCard and true or false
end

-- the unit Blizzard's tooltip is about, and its lines; nil: not a unit, or
-- lines we can't read (then Blizzard's own shows)
function C:Match(tip, info)
  if tip ~= GameTooltip then return nil end
  local _, unit = tip:GetUnit()
  unit = Plain(unit)
  if not unit and (info.dataType == "unit" or (info.dataType == nil and info.world))
    and Plain(UnitExists("mouseover")) then
    unit = "mouseover"
  end
  if not unit then return nil end
  local lines, title = self:ReadLines(tip, unit)
  if not lines then return nil end
  return { unit = unit, lines = lines, title = title }
end

function C:Draw(data, tip)
  self.tip, self.unit, self.extraLines, self.title = tip, data.unit, data.lines, data.title
  self:Render()
end

function C:Enable(module)
  self.module = module
  ns.Tips:AddCard(self)
end
