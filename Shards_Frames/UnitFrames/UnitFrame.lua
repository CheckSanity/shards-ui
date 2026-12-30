local ns = Shards -- the core's namespace (this file is part of a load-on-demand pack)

-- One unit frame (DESIGN.md "Unit frames v2", direction A):
--   name row   [class icon] Name [level]  [combat|rested]   [elite icon]
--   health     value ........................................ 92%   (deep class/reaction tint)
--   power      ............................................ 64 / 100
--   auras      debuffs above (yours bright, others dimmed) / buffs or debuffs below
-- plus a ring for target / low health / dispellable debuff.
--
--   local f = ns.UnitFrame:Create("target", layout)
--   f:SetPreview(state)   -- show sample data (nil to go back to the live unit)
--
-- Rendering goes through f:Render(state), fed either by the live unit
-- (f:BuildState()) or by preview data, so both always look the same.
--
-- Secret values: on this client many unit values can't be compared or used
-- in maths (Compat.IsSecret). Numbers go straight to widgets; any logic uses
-- Plain() values and quietly skips what it can't know.

local Theme = ns.Theme
local Utils = ns.Utils
local Compat = ns.Compat
local IsSecret, Plain = Compat.IsSecret, Compat.Plain

local UnitFrame = {}
ns.UnitFrame = UnitFrame

local COMBAT_ICON = [[Interface\CharacterFrame\UI-StateIcon]]
local CLASS_ICONS = [[Interface\TargetingFrame\UI-Classes-Circles]]
-- Shards' own plain role icons (scripts/gen-role-icons.js), tinted like text.
-- Tanks and healers only: damage dealers get no icon.
local ROLE_ICONS = {
  TANK = [[Interface\AddOns\Shards\Media\Textures\Roles\tank]],
  HEALER = [[Interface\AddOns\Shards\Media\Textures\Roles\healer]],
}
local LEADER_ICON = [[Interface\AddOns\Shards\Media\Textures\Roles\leader]]
local READY_ICONS = { -- ready check, in the Shards line style (Media/Textures/Chat)
  ready = [[Interface\AddOns\Shards\Media\Textures\Chat\check]],
  notready = [[Interface\AddOns\Shards\Media\Textures\Chat\close]],
}
local READY_COLORS = { ready = "dispellable", notready = "danger", waiting = "warning" }
local READY_LINGER = 6 -- seconds the result stays after the check ends
-- the damage trail drains with the bar's own easing, when this client has it
local TRAIL_EASE = Enum and Enum.StatusBarInterpolation and Enum.StatusBarInterpolation.ExponentialEaseOut
local LOW_HEALTH = 0.30          -- defaults of the Warnings settings
local OUT_OF_RANGE_ALPHA = 0.6
local OTHERS_AURA_ALPHA = 0.55
-- Narrower frames (target of target, pet, row tiles) show the first name only:
-- "First Surname" would be cut off there.
local SURNAME_MIN_WIDTH = 160

-- Module settings shared by every frame (the Unit Frames module sets
-- UnitFrame.db in OnEnable): lowHealth, rangeAlpha, dimOthers, dispelRing.
local function opt(key, default)
  local db = UnitFrame.db
  local v = db and db[key]
  if v == nil then return default end
  return v
end

-- Debuff types each class can remove live in core (Compat.PlayerDispels):
-- the shared Shards tooltip needs them too.
local playerDispels -- resolved on first use (class info may not be ready at load)

local DISPEL_COLORS = {
  Magic = { 0.29, 0.50, 0.83 }, Curse = { 0.61, 0.44, 0.79 },
  Disease = { 0.66, 0.53, 0.30 }, Poison = { 0.44, 0.69, 0.31 },
}

local HEALTH_EVENTS = { "UNIT_HEALTH", "UNIT_MAXHEALTH", "UNIT_CONNECTION" }
-- the smooth one for the few single frames, the calmer one for a whole group's tiles
local POWER_EVENTS = { "UNIT_POWER_FREQUENT", "UNIT_MAXPOWER", "UNIT_DISPLAYPOWER" }
local TILE_POWER_EVENTS = { "UNIT_POWER_UPDATE", "UNIT_MAXPOWER", "UNIT_DISPLAYPOWER" }
local INFO_EVENTS = { "UNIT_NAME_UPDATE", "UNIT_LEVEL", "UNIT_FACTION", "UNIT_CLASSIFICATION_CHANGED",
  "UNIT_FLAGS" } -- UNIT_FLAGS: a duel starting / ending makes the unit attackable

local abbreviate = Utils.AbbreviateSecret

-- combo points (target frame): pip height and the gap above the row
local COMBO_HEIGHT, COMBO_GAP = 6, 3

--------------------------------------------------------------------------
-- State from the live unit
--------------------------------------------------------------------------

local function reactionKey(unit)
  if UnitIsTapDenied and Plain(UnitIsTapDenied(unit)) then return "tapped" end
  local reaction = ns.Compat.Reaction(unit) -- a duel opponent reads as hostile
  if not reaction then return "neutral" end
  if reaction <= 3 then return "hostile" end
  if reaction == 4 then return "neutral" end
  return "friendly"
end

-- Can the player remove this debuff type? (used by the aura tooltip too)
UnitFrame.CanDispel = Compat.CanDispel

local function hasDispellable(unit)
  if not playerDispels then
    playerDispels = Compat.PlayerDispels()
    if not playerDispels then return false end -- not ready yet; try again next time
  end
  if not next(playerDispels) then return false end
  for i = 1, 40 do
    local aura = Compat.GetAuraByIndex(unit, i, "HARMFUL")
    if not aura then return false end
    local dispelName = Plain(aura.dispelName)
    if dispelName and playerDispels[dispelName] then return true end
  end
  return false
end

local Mixin_ = {}

function Mixin_:ReadRange(s)
  local unit = self.unit
  s.outOfRange, s.inRangeSecret = nil, nil
  -- never your own tile: UnitInRange answers "not in range" for yourself
  if unit == "player" or Plain(UnitIsUnit(unit, "player")) then return end
  local inRange, checked = UnitInRange(unit)
  if not IsSecret(inRange, checked) then
    s.outOfRange = checked and not inRange
  elseif IsSecret(checked) or checked then
    -- _forever_ hides both answers: fade on inRange alone. A secret
    -- boolean: ApplyAlpha hands it to SetAlphaFromBoolean (no Lua test)
    s.inRangeSecret = inRange
  end
end

function Mixin_:ReadHealth(s)
  local unit = self.unit
  s.health, s.healthMax = UnitHealth(unit), UnitHealthMax(unit)
  s.secret = IsSecret(s.health, s.healthMax)
  s.dead = Plain(UnitIsDeadOrGhost(unit))
  s.ghost = Plain(UnitIsGhost(unit))
  s.offline = s.isPlayer and Plain(UnitIsConnected(unit)) == false
  -- Classic reports non-group enemies as 0-100; show those as percent only.
  s.percentOnly = not s.secret and not s.isPlayer and s.healthMax == 100
end

function Mixin_:ReadHeals(s)
  if not self.layout.heals or s.percentOnly then return end -- absolute heal amounts make no sense on 0-100 health
  -- totals may be secret; Render passes them to StatusBars untouched
  s.healTotal = UnitGetIncomingHeals(self.unit)
  s.healMine = UnitGetIncomingHeals(self.unit, "player")
  s.absorb = UnitGetTotalAbsorbs(self.unit)
end

function Mixin_:ReadPower(s)
  local _, powerToken = UnitPowerType(self.unit)
  s.powerToken = Plain(powerToken)
  s.power, s.powerMax = UnitPower(self.unit), UnitPowerMax(self.unit)
end

-- group tile indicators: only plain answers are used
function Mixin_:ReadIndicators(s)
  local unit, L = self.unit, self.layout
  if L.aggro then s.threat = Plain(UnitThreatSituation(unit)) end
  if L.status then
    s.afk = Plain(UnitIsAFK(unit)) or nil
    s.res = Plain(UnitHasIncomingResurrection(unit)) or nil
    local ready = Plain(GetReadyCheckStatus(unit))
    if not ready and self.readyFinal and GetTime() < (self.readyUntil or 0) then ready = self.readyFinal end
    s.ready = ready
  end
  if L.leader then
    s.leader = Plain(UnitIsGroupLeader(unit)) or nil
    s.assist = not s.leader and Plain(UnitIsGroupAssistant(unit)) or nil
  end
  if L.mark then s.mark = Plain(GetRaidTargetIndex(unit)) end
end

function Mixin_:BuildState()
  local unit, s = self.unit, self.state
  wipe(s)
  if not UnitExists(unit) then return nil end

  s.unit = unit
  s.name, s.surname = Compat.UnitNames(unit)
  s.level = UnitLevel(unit)
  s.isPlayer = Plain(UnitIsPlayer(unit))
  if not s.isPlayer then s.surname = nil end
  s.class = s.isPlayer and Plain(select(2, UnitClass(unit))) or nil
  s.reaction = (not s.isPlayer) and reactionKey(unit) or nil
  s.attackable = ns.Compat.Attackable(unit)
  s.classification = Plain(UnitClassification(unit))
  self:ReadHealth(s)
  self:ReadPower(s)

  local L = self.layout
  if L.combat and unit == "player" then
    -- the combat events set inCombatEvent (UnitAffectingCombat can be secret,
    -- and isn't always set yet when PLAYER_REGEN_DISABLED fires)
    local affecting = Plain(UnitAffectingCombat("player"))
    if self.inCombatEvent ~= nil then s.inCombat = self.inCombatEvent
    else s.inCombat = affecting or InCombatLockdown() end
    s.resting = Plain(IsResting()) and true or false
  end
  if L.range then self:ReadRange(s) end
  if L.roleIcon or L.powerRule == "healers" then
    local role = UnitGroupRolesAssigned and Plain(UnitGroupRolesAssigned(unit))
    if (not role or role == "NONE") and GetPartyAssignment and Plain(GetPartyAssignment("MAINTANK", unit)) then
      role = "TANK"
    end
    s.role = role
  end
  if L.dispel then
    if self.readAuras ~= false then self.dispelNow = hasDispellable(unit) end
    s.dispel = self.dispelNow
  end
  if L.highlightTarget then s.isTarget = Plain(UnitIsUnit(unit, "target")) end
  self:ReadIndicators(s)
  self:ReadHeals(s)
  return s
end

--------------------------------------------------------------------------
-- Value texts
--------------------------------------------------------------------------

local function pct(s)
  local max = s.healthMax > 0 and s.healthMax or 1
  return math.floor(s.health / max * 100 + 0.5)
end

-- Plain values: returns leftText, rightText.
local function plainValues(mode, s)
  if mode == "none" then return "", "" end
  if mode == "percent" or s.percentOnly then return "", pct(s) .. "%" end
  if mode == "deficit" then
    if s.health >= s.healthMax then return "", "" end
    return "", "-" .. Utils.ShortValue(s.healthMax - s.health)
  end
  if mode == "points" then return "", Utils.ShortValue(s.health) end
  return Utils.ShortValue(s.health), pct(s) .. "%" -- both
end

-- Secret values: let the game's secret-aware helpers format them.
local function secretValues(left, right, unit, mode)
  if mode == "both" then left:SetText(abbreviate(UnitHealth(unit))) else left:SetText("") end
  if mode == "none" then
    right:SetText("")
  elseif mode == "deficit" then -- at full health its colour hides it (RenderHealth)
    right:SetFormattedText("-%s", abbreviate(UnitHealthMissing(unit)))
  elseif mode == "points" then
    right:SetText(abbreviate(UnitHealth(unit)))
  else
    right:SetFormattedText("%.0f%%", UnitHealthPercent(unit, true, CurveConstants.ScaleTo100))
  end
end

local function setPowerText(fs, s)
  if IsSecret(s.power, s.powerMax) then
    fs:SetFormattedText("%s / %s", abbreviate(s.power), abbreviate(s.powerMax))
  elseif s.powerMax and s.powerMax > 0 then
    fs:SetText(Utils.ShortValue(s.power) .. " / " .. Utils.ShortValue(s.powerMax))
  else
    fs:SetText("")
  end
end

--------------------------------------------------------------------------
-- Rendering
--------------------------------------------------------------------------

local function identityColor(s)
  if s.isPlayer then return Theme:ClassColor(s.class) end
  return Theme:Color(s.reaction or "neutral")
end

-- The colour for the health the unit has now, when the game hides the number: it looks it up
-- itself, "danger" below the threshold, else r, g, b, a. gone: nothing at full health. What
-- comes back is secret: only for widgets. use: one curve each, built again when a colour changes.
function Mixin_:HealthColor(use, threshold, r, g, b, a, gone)
  self.healthCurves = self.healthCurves or {}
  local c = self.healthCurves[use]
  if not c then
    c = { curve = C_CurveUtil.CreateColorCurve() }
    c.curve:SetType(Enum.LuaCurveType.Step)
    self.healthCurves[use] = c
  end
  if c.r ~= r or c.g ~= g or c.b ~= b or c.a ~= a or c.threshold ~= threshold or c.gone ~= gone then
    c.r, c.g, c.b, c.a, c.threshold, c.gone = r, g, b, a, threshold, gone
    c.curve:ClearPoints()
    if threshold > 0 then c.curve:AddPoint(0, CreateColor(Theme:Color("danger"))) end
    c.curve:AddPoint(threshold, CreateColor(r, g, b, a))
    if gone then c.curve:AddPoint(1, CreateColor(r, g, b, 0)) end
  end
  return UnitHealthPercent(self.unit, true, c.curve):GetRGBA()
end

-- below the "Low health" limit? With a hidden number the second answer is true: the game
-- knows, we don't, and the colour has to come from HealthColor.
local function lowHealth(s, dead)
  local threshold = opt("lowHealth", LOW_HEALTH)
  if dead or threshold <= 0 then return false, false, threshold end
  if s.secret then return false, true, threshold end
  return s.health / (s.healthMax > 0 and s.healthMax or 1) < threshold, false, threshold
end

-- Drawn in parts, so that an event draws only its own (UpdateParts); Render draws them all.
-- full: a new unit, look or maximum, not only a new value.

-- health bar, its text, incoming heals and the damage trail
function Mixin_:RenderHealth(s, full)
  local L = self.layout
  local dead = s.dead or s.offline

  -- health bar (StatusBar accepts secret numbers directly)
  if full then
    self.health:SetMinMaxValues(0, (s.secret or s.healthMax > 0) and s.healthMax or 1)
    local cr, cg, cb = identityColor(s)
    if self.art then
      self.barR, self.barG, self.barB = ns.Look:HealthTint(cr, cg, cb)
    else
      self.barR, self.barG, self.barB = Theme:HealthTint(cr, cg, cb)
    end
  end
  if dead then self.health:SetValue(0) else self.health:SetValue(s.health) end

  local low, lowSecret, threshold = lowHealth(s, dead)
  local r, g, b = self.barR, self.barG, self.barB
  if low then
    self.health:SetStatusBarColor(Theme:Color("danger"))
  elseif lowSecret then
    ns.BarFX.SetTint(self.health, r, g, b) -- it can't read the bar's own colour then
    self.health:SetStatusBarColor(self:HealthColor("bar", threshold, r, g, b, 1))
  elseif full or not s.secret then
    self.health:SetStatusBarColor(r, g, b)
  end

  -- damage trail: eases down behind the fill
  if self.trail then
    local on = L.trail and TRAIL_EASE and not dead
    if full then
      self.trailClip:SetShown(on and true or false)
      self.trail:SetMinMaxValues(0, s.healthMax)
    end
    if on then self.trail:SetValue(s.health, TRAIL_EASE) end
  end

  -- value texts
  if dead then
    self.valueLeft:SetText("")
    self.valueRight:SetText(s.offline and "Offline" or (s.res and "Res" or (s.ghost and "Ghost" or "Dead")))
    self.valueRight:SetTextColor(Theme:Color("textMuted"))
  elseif s.secret then
    secretValues(self.valueLeft, self.valueRight, s.unit, L.value)
    local missing = L.value == "deficit"
    local tr, tg, tb = Theme:Color("text")
    if lowSecret or missing then
      self.valueRight:SetTextColor(self:HealthColor("text", threshold, tr, tg, tb, 1, missing))
    else
      self.valueRight:SetTextColor(tr, tg, tb, 1)
    end
  else
    local left, right = plainValues(L.value, s)
    -- incoming heal amount in green, after the value ("11.6k +4.4k")
    local heal = L.heals and Plain(s.healTotal)
    if heal and heal > 0 then
      local healText = Theme:Escape("healText") .. "+" .. Utils.ShortValue(heal) .. "|r"
      if L.value == "both" then
        left = left .. "  " .. healText
      else
        right = (right ~= "" and (right .. " ") or "") .. healText
      end
    end
    self.valueLeft:SetText(left)
    self.valueRight:SetText(right)
    self.valueRight:SetTextColor(Theme:Color(low and "danger" or "text"))
  end
  if L.status and s.afk and not dead and self.readyIcon then
    self.valueRight:SetText("AFK")
    self.valueRight:SetTextColor(Theme:Color("textMuted"))
  end

  -- the heal segments hang on the end of the fill: they follow it by themselves
  if self.healAll and (full or not s.secret) then self:RenderHeals(s) end
end

-- ring priority: low health > target > dispel
function Mixin_:RenderRing(s)
  local L = self.layout
  local low, lowSecret, threshold = lowHealth(s, s.dead or s.offline)
  local ring, ringAlpha
  if low then
    ring, ringAlpha = "danger", 1
  elseif (L.ring == "always" and not self.art) or s.isTarget then -- a skin's frame says "target" by itself
    ring, ringAlpha = "focus", 0.9
  elseif s.dispel and (L.dispelRing == nil and opt("dispelRing", true) or L.dispelRing) then
    ring, ringAlpha = "dispel", 1
  end
  if lowSecret then
    local rr, rg, rb = Theme:Color(ring or "danger")
    if ring then
      self.ring:SetSecretColor(self:HealthColor("ring", threshold, rr, rg, rb, ringAlpha))
    else
      self.ring:SetSecretAlpha("danger", (select(4, self:HealthColor("noRing", threshold, rr, rg, rb, 0))))
    end
  elseif ring then
    self.ring:SetColor(ring, ringAlpha)
  else
    self.ring:Hide()
  end
end

-- power (group tiles: only for some members, see powerRule)
function Mixin_:RenderPower(s, full)
  local L = self.layout
  if not self.power then return end
  if L.powerRule then
    local want = self:WantsPower(s)
    if want ~= self.tilePower then
      self:ShowTilePower(want)
      full = true
    end
    if not want then return end
  end
  if (L.power or 0) <= 0 then return end
  if not (s.dead or s.offline) and (IsSecret(s.power, s.powerMax) or (s.powerMax and s.powerMax > 0)) then
    if full then
      self.power:SetMinMaxValues(0, s.powerMax)
      self.power:SetStatusBarColor(Theme:PowerColor(s.powerToken))
      ns.BarFX.SetKind(self.power, ns.BarFX.POWER[s.powerToken or ""]) -- water, fire, wind
    end
    self.power:SetValue(s.power)
    if self.powerText then setPowerText(self.powerText, s) end
  else
    self.power:SetMinMaxValues(0, 1)
    self.power:SetValue(0)
    if self.powerText then self.powerText:SetText("") end
  end
end

function Mixin_:Render(s)
  local L = self.layout
  if not s then return end
  local dead = s.dead or s.offline
  self:RenderHealth(s, true)
  self:RenderRing(s)
  self:RenderPower(s, true)

  -- name: class / reaction colour lifted towards white. Inside the bar (party)
  -- it stays white: the bar itself already carries the colour.
  self:RenderName(s)
  if dead then
    self.nameText:SetTextColor(Theme:Color("textMuted"))
  elseif L.nameClass and s.isPlayer then -- group tiles: class colour lifted 25% (DESIGN.md "Class")
    self.nameText:SetTextColor(Theme:Lighten(0.25, Theme:ClassColor(s.class)))
  elseif L.nameInside then
    self.nameText:SetTextColor(Theme:Color("text"))
  else
    self.nameText:SetTextColor(Theme:Lighten(0.2, identityColor(s)))
  end

  -- class icon (players only)
  if self.classIcon and L.classIcon then
    local coords = s.class and CLASS_ICON_TCOORDS and CLASS_ICON_TCOORDS[s.class]
    if coords then
      self.classIcon:SetTexCoord(unpack(coords))
      self.classIcon:Show()
    else
      self.classIcon:Hide()
    end
    self:AnchorName(coords ~= nil)
  elseif self.classIcon then -- turned off on the settings page
    self.classIcon:Hide()
    self:AnchorName(false)
  end

  -- level chip, coloured by difficulty for enemies
  if self.levelChip and not L.level then
    self.levelChip:Hide()
  elseif self.levelChip then
    local lvl, text = s.level, nil
    if IsSecret(lvl) then
      pcall(self.levelChip.text.SetFormattedText, self.levelChip.text, "%d", lvl)
      self.levelChip.text:SetTextColor(Theme:Color("textSecondary"))
      self.levelChip:Show()
    elseif lvl and lvl ~= 0 then
      text = lvl < 0 and "??" or tostring(lvl)
      self.levelChip.text:SetText(text)
      if (s.reaction == "hostile" or (s.isPlayer and s.attackable)) and GetQuestDifficultyColor then
        local c = GetQuestDifficultyColor(lvl < 0 and 99 or lvl)
        self.levelChip.text:SetTextColor(c.r, c.g, c.b)
      else
        self.levelChip.text:SetTextColor(Theme:Color("textSecondary"))
      end
      self.levelChip:Show()
    else
      self.levelChip:Hide()
    end
  end

  if self.tagText then
    local c = s.classification
    self.tagText:SetText("") -- an icon now, not a word
    if self.tagIcon then Theme:SetClassificationIcon(self.tagIcon, c, self.tagIconSize or 14) end
  end
  if self.combatIcon then self.combatIcon:SetShown(s.inCombat and true or false) end
  -- rested shares the slot: combat wins
  if self.restIcon then self.restIcon:SetShown((s.resting and not s.inCombat) and true or false) end

  if self.classStrip then
    if L.classStrip and s.isPlayer and s.class then
      self.classStrip:SetColorTexture(Theme:ClassColor(s.class))
      self.classStrip:Show()
    else
      self.classStrip:Hide()
    end
  end
  if self.roleIcon then
    -- tanks and healers only: damage dealers get no icon (docs/GROUP_FRAMES.md)
    local tex = L.roleIcon and ROLE_ICONS[s.role or ""]
    if tex then self.roleIcon:SetTexture(tex) end
    self.roleIcon:SetShown(tex and true or false)
    self:AnchorTileName(tex and true or false)
  end

  self:RenderIndicators(s)
  -- range: plain answer -> alpha; secret answer -> the widget decides (no Lua test)
  self:ApplyAlpha(s)
end

-- Should this frame show "First Surname"? Off in the Unit Frames settings,
-- or the frame is too narrow (small frames and row tiles): first name only.
function Mixin_:WantsSurname()
  local L = self.layout
  if L.compact or (L.width or 0) < SURNAME_MIN_WIDTH then return false end
  return ns.Database:ModuleSetting("UnitFrames", "surnames", true) and true or false
end

-- Name, plus the surname when wanted, plus (group tiles, layout.nameLevel)
-- the level after it in a quieter colour. Name, surname and level may be
-- secret: no tests on them, they go straight to the font string.
function Mixin_:RenderName(s)
  local fs = self.nameText
  if type(s.name) == "nil" then fs:SetText("") return end
  local fmt, args = "%s", { s.name }
  if type(s.surname) ~= "nil" and self:WantsSurname() then
    fmt = fmt .. " %s"
    args[#args + 1] = s.surname
  end
  local lvl = s.level
  if self.layout.nameLevel and type(lvl) ~= "nil" then
    if IsSecret(lvl) then
      fmt = fmt .. "  " .. Theme:Escape("textSecondary") .. "%d|r"
      args[#args + 1] = lvl
    elseif lvl ~= 0 then
      fmt = fmt .. "  " .. Theme:Escape("textSecondary") .. "%s|r"
      args[#args + 1] = lvl < 0 and "??" or tostring(lvl)
    end
  end
  if #args == 1 then fs:SetText(s.name) return end
  if not (pcall(fs.SetFormattedText, fs, fmt, unpack(args))) then fs:SetText(s.name) end
end

-- Frame alpha: range fade times the idle fade (SetFade, Unit Frames "Fade").
function Mixin_:ApplyAlpha(s)
  s = s or self.alphaState
  if not s then return end
  self.alphaState = s
  local fade = self.fade or 1
  local rangeAlpha = self.layout.rangeAlpha or opt("rangeAlpha", OUT_OF_RANGE_ALPHA)
  if type(s.inRangeSecret) ~= "nil" and self.SetAlphaFromBoolean
    and pcall(self.SetAlphaFromBoolean, self, s.inRangeSecret, fade, rangeAlpha * fade) then
    return
  end
  self:SetAlpha((s.outOfRange and rangeAlpha or 1) * fade)
end

-- idle fade multiplier (1 = normal); alpha is not protected, safe in combat
function Mixin_:SetFade(fade)
  if self.fade == fade then return end
  self.fade = fade
  if self.alphaState then self:ApplyAlpha() else self:SetAlpha(fade) end
end

-- Group tile indicators: aggro ring, ready check, leader crown, raid mark (AFK is
-- a value text: RenderHealth). Each part exists only when its layout flag asked.
function Mixin_:RenderIndicators(s)
  local L = self.layout
  if self.threatRing then
    if L.aggro and type(s.threat) == "number" and s.threat >= 2 then
      self.threatRing:SetColor("threat", s.threat >= 3 and 1 or 0.6)
    else
      self.threatRing:Hide()
    end
  end
  if self.readyIcon then
    local r = L.status and s.ready
    self.readyIcon:SetShown(r == "ready" or r == "notready")
    self.readyText:SetShown(r == "waiting")
    if r == "ready" or r == "notready" then
      self.readyIcon:SetTexture(READY_ICONS[r])
      self.readyIcon:SetVertexColor(Theme:Color(READY_COLORS[r]))
    end
    if self.markIcon then self.markIcon:SetAlpha(r and 0 or 1) end -- the check wins the centre
  end
  if self.leaderIcon then
    local show = L.leader and (s.leader or s.assist)
    self.leaderIcon:SetShown(show and true or false)
    if show then self.leaderIcon:SetAlpha(s.leader and 1 or 0.5) end -- assistants: a faint crown
  end
  if self.markIcon then
    local m = L.mark and s.mark
    if m and SetRaidTargetIconTexture then
      SetRaidTargetIconTexture(self.markIcon, m) -- the game's marks: everyone knows these shapes
      self.markIcon:Show()
    else
      self.markIcon:Hide()
    end
  end
end

-- the ready check result lingers a moment after the check ends
function Mixin_:OnReadyCheck(event)
  if event == "READY_CHECK_FINISHED" then
    self.readyFinal = GetReadyCheckStatus and Plain(GetReadyCheckStatus(self.unit)) or self.readyFinal
    self.readyUntil = GetTime() + READY_LINGER
    C_Timer.After(READY_LINGER + 0.1, function() self:Queue("status") end)
  elseif event == "READY_CHECK" then
    self.readyFinal, self.readyUntil = nil, nil
  end
  self:Queue("status")
end

-- Group tiles: does this member get a power bar? (layout.powerRule)
function Mixin_:WantsPower(s)
  local rule = self.layout.powerRule
  if rule == "all" then return true end
  if rule == "mana" then return s.powerToken == "MANA" end
  if rule == "healers" then return s.role == "HEALER" end
  return false
end

-- Without a power bar the health bar takes its room, so every tile keeps the
-- same size (the tile itself is secure and can't be resized in combat; its
-- bars can).
function Mixin_:ShowTilePower(want)
  if not self.power or self.tilePower == want then return end
  self.tilePower = want
  local L = self.layout
  self.power:SetShown(want)
  if self.powerText then self.powerText:SetShown(want) end
  local h = want and L.health or (L.health + (L.power or 0) + 2)
  self.health:SetHeight(h)
  for _, bar in ipairs(self.healBars or {}) do bar:SetHeight(h) end -- heal segments match the bar
  if self.art then self.art:Fit(self.health, want and self.power or self.health, L.health + (L.power or 0) + 2) end
end

-- Your HoT row (layout.buffs, position "corner") never shares space with text:
--   compact tiles  top right; the name stops before it (HotRoom)
--   full tiles     bottom-right corner (long buffs sit outside, on the left);
--                  the text line moves up to clear them (TextLift)
function Mixin_:HotRoom()
  if not self.layout.compact then return 0 end -- full tiles: the icons sit below the text
  local b = self.layout.buffs
  if not (b and b.position == "corner" and (b.max or 0) > 0) then return 0 end
  return b.max * (b.size + 2) + 2
end

-- Full tiles with your HoTs along the bottom right: the name / health line
-- moves up just enough to clear them, never out of the bar.
function Mixin_:TextLift()
  local L = self.layout
  if L.compact then return 0 end
  local size = 0
  local cfg = L.buffs
  if cfg and (cfg.max or 0) > 0 and cfg.position == "corner" then size = cfg.size end
  if size == 0 then return 0 end
  local half = L.health / 2
  local want = (size + 2 + 1 + 6) - half -- text (~12 px) starts 1 px above the icons
  return math.max(0, math.min(math.ceil(want), math.floor(half - 7)))
end

-- Inside the bar the name starts after the role icon when there is one.
function Mixin_:AnchorTileName(withIcon)
  if self.nameAfterRole == withIcon then return end
  self.nameAfterRole = withIcon
  self.nameText:ClearAllPoints()
  local lift = self:TextLift()
  if withIcon then
    self.nameText:SetPoint("LEFT", self.roleIcon, "RIGHT", 4, 0)
  elseif self.layout.compact then
    self.nameText:SetPoint("TOPLEFT", self.health, "TOPLEFT", 7, -4)
  else
    self.nameText:SetPoint("LEFT", self.health, "LEFT", 7, lift)
  end
  if self.layout.compact then -- the top line for the name, up to the HoT row
    self.nameText:SetPoint("RIGHT", self.health, "RIGHT", -4 - self:HotRoom(), 0)
  else
    self.nameText:SetPoint("RIGHT", self.valueRight, "LEFT", -4, 0)
  end
end

--------------------------------------------------------------------------
-- Incoming heals and absorbs
-- Each segment is a StatusBar as wide as the health bar, anchored to the end
-- of the health fill (or of the previous segment) with the same min/max. A
-- StatusBar fills value/max of its width, so the segment is exactly the heal
-- amount long without any Lua maths, which keeps it working with secret
-- values. A clip frame cuts off whatever runs past full health.
--   healAll  (others' colour) = every incoming heal, mine included
--   healMine (your colour)    = drawn over the start of healAll
--   absorb                    = after healAll
--------------------------------------------------------------------------

local function nonNil(v)
  if type(v) == "nil" then return 0 end -- type() is safe on secrets
  return v
end

function Mixin_:RenderHeals(s)
  if s.dead or s.offline or not self.layout.heals then
    self.healClip:Hide()
    self.overhealCap:Hide()
    return
  end
  self.healClip:Show()
  local max = s.healthMax
  if not s.secret and max <= 0 then max = 1 end
  for _, bar in ipairs(self.healBars) do bar:SetMinMaxValues(0, max) end
  self.healAll:SetValue(nonNil(s.healTotal))
  self.healMine:SetValue(nonNil(s.healMine))
  self.absorbBar:SetValue(nonNil(s.absorb))

  -- overheal cap: only when the numbers can be compared
  local total = Plain(s.healTotal)
  local over = not s.secret and total and total > 0 and s.health + total > s.healthMax
  self.overhealCap:SetShown(over and true or false)
end

--------------------------------------------------------------------------
-- Mana cost while casting (player frame)
-- A reverse-filling StatusBar anchored to the END of the power fill: it fills
-- cost/max of the bar's width leftwards, i.e. exactly the part the cast will
-- spend, again without Lua maths on possibly secret power values.
--   info = { cost, max, name, powerName, notEnough } or nil to hide
--------------------------------------------------------------------------

local function spellCost(spellID, powerType)
  local costs = C_Spell.GetSpellPowerCost(spellID)
  if type(costs) ~= "table" then return nil end
  for _, c in ipairs(costs) do
    local kind, amount = Plain(c.type), Plain(c.cost)
    if kind == powerType and amount and amount > 0 then return amount end
  end
  return nil
end

local function spellName(spellID) return C_Spell.GetSpellName(spellID) end

function Mixin_:SetCastCost(info)
  if not self.costBar then return end
  if not info then
    self.costClip:Hide()
    self.costText:SetText("")
    return
  end
  self.costBar:SetMinMaxValues(0, info.max)
  self.costBar:SetValue(info.cost)
  self.costText:SetText("")
  if info.notEnough then
    self.costBar:SetStatusBarColor(Theme:Color("danger"))
    self.costBar:SetAlpha(0.8)
    self.costText:SetTextColor(Theme:Color("costWarnText"))
    pcall(self.costText.SetFormattedText, self.costText, "-%s · not enough %s", Utils.ShortValue(info.cost),
      info.powerName or "power")
  else
    self.costBar:SetStatusBarColor(Theme:Color("manaCost"))
    self.costBar:SetAlpha(1)
    self.costText:SetTextColor(Theme:Color("manaCostEdge"))
    if type(info.name) ~= "nil" then
      pcall(self.costText.SetFormattedText, self.costText, "-%s %s", Utils.ShortValue(info.cost), info.name)
    else
      self.costText:SetText("-" .. Utils.ShortValue(info.cost))
    end
  end
  self.costClip:Show()
end

-- Player cast events: show the cost on start, clear it when the cast ends.
function Mixin_:OnCastEvent(event, castGUID, spellID)
  castGUID = Plain(castGUID)
  if event ~= "UNIT_SPELLCAST_START" then
    -- pressing another spell mid-cast fires FAILED for *that* spell: only clear
    -- when the event is about our cast (or when we can't tell)
    if not castGUID or not self.costCastGUID or castGUID == self.costCastGUID then
      self.costCastGUID = nil
      self:SetCastCost(nil)
    end
    return
  end
  self.costCastGUID = castGUID
  spellID = Plain(spellID)
  local powerType, powerToken = UnitPowerType("player")
  powerType, powerToken = Plain(powerType), Plain(powerToken)
  local cost = spellID and powerType and spellCost(spellID, powerType)
  if not cost then self:SetCastCost(nil) return end
  local current = Plain(UnitPower("player"))
  -- the game's name for this power ("Mana", "Rage", "Energy"...), in lower case
  local powerName = powerToken and _G[powerToken]
  self:SetCastCost({
    cost = cost,
    max = UnitPowerMax("player"),
    name = spellName(spellID),
    powerName = type(powerName) == "string" and powerName:lower() or nil,
    notEnough = current and current < cost or false,
  })
end

-- Name sits after the class icon when there is one.
function Mixin_:AnchorName(withIcon)
  if self.nameAnchoredWithIcon == withIcon then return end
  self.nameAnchoredWithIcon = withIcon
  self.nameText:ClearAllPoints()
  if withIcon then
    self.nameText:SetPoint("LEFT", self.classIcon, "RIGHT", 5, 0)
  else
    self.nameText:SetPoint("BOTTOMLEFT", self.health, "TOPLEFT", 0, 5)
  end
end

--------------------------------------------------------------------------
-- Aura rows: layout.debuffs / layout.buffs = { max, size, filter, position
-- ("above"|"below"), dimOthers }
--------------------------------------------------------------------------

-- Numbers only for the last minute: "30m" or "2h" on a buff icon is noise.
-- The swipe still shows progress, and the tooltip gives the exact time.
local TIMER_SHOW_BELOW = 60

local function formatRemaining(seconds)
  if seconds >= TIMER_SHOW_BELOW then return "" end
  return tostring(math.ceil(seconds))
end

local function auraOnUpdate(icon, elapsed)
  icon.elapsed = (icon.elapsed or 0) + elapsed
  if icon.elapsed < 0.1 then return end
  icon.elapsed = 0
  local left = icon.expires - GetTime()
  icon.timer:SetText(left > 0 and formatRemaining(left) or "")
end

-- Size and place icon i of a row (again after a layout change).
function Mixin_:PlaceAuraIcon(row, i, icon)
  local cfg = row.cfg
  local size = cfg.size
  icon:SetSize(size, size)
  icon:ClearAllPoints()
  if cfg.position == "below" then
    icon:SetPoint("TOPLEFT", self, "BOTTOMLEFT", (i - 1) * (size + 4), -6)
  elseif cfg.position == "right" then -- group tiles: a row beside the tile
    icon:SetPoint("LEFT", self, "RIGHT", 6 + (i - 1) * (size + 4), 0)
  elseif cfg.position == "left" then -- long buffs: outside the tile on the left, two lines centred on its middle, growing left
    local lines = (cfg.max or 1) > 1 and 2 or 1
    local perLine = math.ceil((cfg.max or 1) / lines)
    local col, line = (i - 1) % perLine, math.floor((i - 1) / perLine)
    local x = -6 - col * (size + 2)
    if lines == 1 then
      icon:SetPoint("RIGHT", self, "LEFT", x, 0)
    elseif line == 0 then
      icon:SetPoint("BOTTOMRIGHT", self, "LEFT", x, 1)
    else
      icon:SetPoint("TOPRIGHT", self, "LEFT", x, -1)
    end
  elseif cfg.position == "inside" then -- compact group tiles: bottom-right corner, growing left
    icon:SetPoint("BOTTOMRIGHT", self.health, "BOTTOMRIGHT", -2 - (i - 1) * (size + 2), 2)
  elseif cfg.position == "corner" then -- your HoTs on group tiles, growing left (see HotRoom)
    if self.layout.compact then
      icon:SetPoint("TOPRIGHT", self.health, "TOPRIGHT", -2 - (i - 1) * (size + 2), -2)
    else -- full tiles: bottom-right corner (long buffs take the bottom left)
      icon:SetPoint("BOTTOMRIGHT", self.health, "BOTTOMRIGHT", -2 - (i - 1) * (size + 2), 2)
    end
  else
    icon:SetPoint("BOTTOMLEFT", self, "TOPLEFT", (i - 1) * (size + 4), 8)
  end
  -- no numbers on tiny icons, nor on debuffs (misleading: the swipe shows time left)
  if icon.timer then icon.timer:SetShown(size >= 18 and not (cfg.filter or ""):find("HARMFUL")) end
end

function Mixin_:CreateAuraIcon(row, i)
  local cfg = row.cfg
  local size = cfg.size
  local icon = CreateFrame("Frame", nil, self)
  if cfg.position == "inside" or cfg.position == "corner" then
    icon:SetFrameLevel(self.textLayer:GetFrameLevel() + 1)
  end
  Theme:CreateShadow(icon, 1)
  ns.Look:Icon(icon, size)
  -- hover (mouse or gamepad cursor) shows the Shards aura tooltip beside the icon
  icon:EnableMouse(true)
  icon:SetScript("OnEnter", function(self)
    ns:Debug("Shards aura icon hovered", self.aura and self.aura.unit, "combat:", InCombatLockdown() and "yes" or "no")
    ns:SafeCall("AuraTooltip:Show", ns.AuraTooltip.Show, ns.AuraTooltip, self, self.aura, cfg.position == "below" and "below" or "above")
  end)
  icon:SetScript("OnLeave", function(self) ns.AuraTooltip:Hide(self) end)
  icon:SetScript("OnHide", function(self) ns.AuraTooltip:Hide(self) end) -- e.g. target changed while hovering
  icon.tex = icon:CreateTexture(nil, "ARTWORK")
  icon.tex:SetAllPoints()
  icon.tex:SetTexCoord(0.08, 0.92, 0.08, 0.92)
  icon.cd = CreateFrame("Cooldown", nil, icon, "CooldownFrameTemplate")
  icon.cd:SetAllPoints()
  icon.cd:SetDrawEdge(false)
  icon.cd:SetReverse(true)
  if icon.cd.SetHideCountdownNumbers then icon.cd:SetHideCountdownNumbers(true) end
  local textLayer = CreateFrame("Frame", nil, icon)
  textLayer:SetAllPoints()
  textLayer:SetFrameLevel(icon.cd:GetFrameLevel() + 2)
  icon.timer = Theme:CreateFontString(textLayer, math.max(9, math.floor(size * 0.42)), "OVERLAY", "OUTLINE")
  icon.timer:SetPoint("BOTTOM", icon, "BOTTOM", 0, 1)
  icon.count = Theme:CreateFontString(textLayer, 10, "OVERLAY", "OUTLINE")
  icon.count:SetPoint("TOPRIGHT", icon, "TOPRIGHT", 3, 4)
  icon.dispelBar = textLayer:CreateTexture(nil, "OVERLAY")
  icon.dispelBar:SetPoint("BOTTOMLEFT")
  icon.dispelBar:SetPoint("BOTTOMRIGHT")
  icon.dispelBar:SetHeight(2)
  row.icons[i] = icon
  self:PlaceAuraIcon(row, i, icon)
  return icon
end

-- a = { icon, count, duration, expirationTime, dispelName, mine, unit, auraInstanceID }
local function renderAura(icon, a, dimOthers)
  icon.tex:SetTexture(a.icon)
  local count = Plain(a.count)
  icon.count:SetText((count and count > 1) and count or "")

  -- Auras re-render often (UNIT_AURA, party range polling). Never blank the
  -- timer or restart the swipe when nothing changed: that caused blinking.
  local duration, expires = Plain(a.duration), Plain(a.expirationTime)
  if duration and expires and duration > 0 then
    local start = expires - duration
    if icon.cdStart ~= start or icon.cdDuration ~= duration then
      icon.cd:SetCooldown(start, duration)
      icon.cdStart, icon.cdDuration = start, duration
    end
    icon.expires = expires
    local left = expires - GetTime()
    icon.timer:SetText(left > 0 and formatRemaining(left) or "") -- set now, no empty frame
    icon:SetScript("OnUpdate", icon.timer:IsShown() and auraOnUpdate or nil) -- small icons have no number to count
  elseif duration and expires then
    -- permanent aura
    icon:SetScript("OnUpdate", nil)
    icon.timer:SetText("")
    icon.cdStart, icon.cdDuration = nil, nil
    if icon.cd.Clear then icon.cd:Clear() end
  else
    icon:SetScript("OnUpdate", nil)
    icon.timer:SetText("")
    icon.cdStart, icon.cdDuration = nil, nil
    -- secret timing: let the game drive the swipe if it can
    local ok = false
    -- the raw ID may be secret: no "or" on it (that is a boolean test)
    local id = a.auraInstanceIDRaw
    if type(id) == "nil" then id = a.auraInstanceID end
    if a.unit and type(id) ~= "nil" and C_UnitAuras and C_UnitAuras.GetAuraDuration
      and icon.cd.SetCooldownFromDurationObject then
      ok = pcall(function()
        icon.cd:SetCooldownFromDurationObject(C_UnitAuras.GetAuraDuration(a.unit, id))
      end)
    end
    if not ok and icon.cd.Clear then icon.cd:Clear() end
  end

  local dispelName = Plain(a.dispelName)
  local c = dispelName and DISPEL_COLORS[dispelName]
  if c then icon.dispelBar:SetColorTexture(c[1], c[2], c[3]); icon.dispelBar:Show() else icon.dispelBar:Hide() end

  -- yours bright, other players' dimmed (unknown source counts as yours)
  local dim = dimOthers and opt("dimOthers", true) and a.mine == false
  icon.tex:SetDesaturated(dim and true or false)
  icon:SetAlpha(dim and OTHERS_AURA_ALPHA or 1)
  icon.aura = a -- for the tooltip
  icon:Show()
end

-- (long-buff rows: icon only, no numbers, no swipe)
function Mixin_:RenderAuraRow(row, auras)
  for i = 1, row.cfg.max do
    local a = auras and auras[i]
    local icon = row.icons[i] or (a and self:CreateAuraIcon(row, i))
    if icon then
      if a then
        renderAura(icon, a, row.cfg.dimOthers)
        if row.cfg.noTimer then
          icon:SetScript("OnUpdate", nil)
          icon.timer:SetText("")
          icon.cdStart, icon.cdDuration = nil, nil
          if icon.cd.Clear then icon.cd:Clear() end
        end
      else
        icon:Hide()
      end
    end
  end
end

-- When reading by index is refused (secret auras, e.g. an enemy in combat),
-- the game's other aura readers may still hand out the auras with secret
-- fields, which widgets can show. Returns a list of aura tables, or nil.
local function readable(t) return type(t) == "table" and not IsSecret(t) end

local function readAurasOtherWays(unit, filter, max)
  local U = C_UnitAuras
  if not U then return nil end
  if U.GetUnitAuras then
    local ok, arr = pcall(U.GetUnitAuras, unit, filter, max)
    if ok and readable(arr) then
      local out = {}
      for i = 1, math.min(#arr, max) do
        if readable(arr[i]) then out[#out + 1] = arr[i] end
      end
      if #out == #arr or #out > 0 then return out, "GetUnitAuras" end
    end
  end
  if U.GetAuraSlots and U.GetAuraDataBySlot then
    local ok, res = pcall(function() return { U.GetAuraSlots(unit, filter, max) } end)
    if ok then
      local out = {}
      for i = 2, #res do -- res[1] is the continuation token
        local ok2, data = pcall(U.GetAuraDataBySlot, unit, res[i])
        if ok2 and readable(data) then out[#out + 1] = data end
        if #out >= max then break end
      end
      if #out > 0 or #res <= 1 then return out, "GetAuraSlots" end
    end
  end
  return nil
end

-- Long buffs (cfg.minDuration): every helpful aura lasting at least that long.
-- Buffs with no end (forms, paladin auras, stances, Trueshot...) are left out:
-- only what can run out is worth watching. Needs plain durations: when the game
-- hides auras (combat) the row reports blocked and keeps what it showed.
-- Long buffs that time out but nobody needs to watch on a party tile: matched by
-- spell id, or by English name where the id isn't known.
local SKIP_LONG_IDS = {
  [25780] = true, -- Righteous Fury (the paladin's own tanking buff)
}
local SKIP_LONG_NAMES = {
  ["Righteous Fury"] = true,
  ["Might of Stormwind"] = true,
}

local function skipLong(aura)
  local id, name = Plain(aura.spellId), Plain(aura.name)
  return (id ~= nil and SKIP_LONG_IDS[id]) or (name ~= nil and SKIP_LONG_NAMES[name]) or false
end

local function collectLongAuras(unit, cfg, list)
  local found = {}
  for i = 1, 40 do
    local aura, blocked = Compat.GetAuraByIndex(unit, i, cfg.filter)
    if blocked then list.blocked = true return list end
    if not aura then break end
    local duration = Plain(aura.duration)
    if duration and duration >= cfg.minDuration and #found < cfg.max and not skipLong(aura) then
      found[#found + 1] = {
        icon = aura.icon, count = aura.applications, duration = 0, expirationTime = 0, -- no timer
        unit = unit, auraInstanceID = Plain(aura.auraInstanceID), name = aura.name, index = i,
        filter = cfg.filter, helpful = true, spellId = aura.spellId, sourceUnit = aura.sourceUnit,
      }
    end
  end
  wipe(list)
  for i, a in ipairs(found) do list[i] = a end
  return list
end

-- Keys for one aura, so a row never shows the same aura twice. Seen on an
-- enemy target: your own debuff listed twice, under two instance IDs and once
-- without its caster. So the same spell ending at the same moment is the same
-- aura whatever its ID or caster says. Secret fields give no key: kept as is.
local function auraKeys(aura)
  local keys = {}
  local id = Plain(aura.auraInstanceID)
  if id ~= nil then keys[#keys + 1] = "id:" .. tostring(id) end
  local spell, expires = Plain(aura.spellId), Plain(aura.expirationTime)
  if spell ~= nil and expires ~= nil and expires > 0 then
    keys[#keys + 1] = "s:" .. tostring(spell) .. ":" .. tostring(expires)
  end
  return keys
end

-- The entry already shown for this aura, or nil the first time it is met
-- (then its keys are remembered for `entry`, filled in by the caller).
local function seenBefore(seen, aura, entry)
  local keys = auraKeys(aura)
  for _, key in ipairs(keys) do
    if seen[key] then return seen[key] end
  end
  for _, key in ipairs(keys) do seen[key] = entry end
end

-- a repeat that knows it is yours makes the shown copy yours
local function mergeRepeat(shown, mine)
  if mine == true then shown.mine = true end
end

-- Whose aura: true = yours (or your pet's), false = someone else's, nil = the
-- game hides it (secret), shown as yours. isFromPlayerOrPlayerPet means "cast
-- by ANY player" (not an NPC), so only its false answers whose it is; true
-- still needs the caster. The game always names you on your own auras, so a
-- plain missing caster (other players outside your group) is someone else's.
local function auraIsMine(aura)
  local flag = aura.isFromPlayerOrPlayerPet
  if not IsSecret(flag) and flag == false then return false end
  local source = aura.sourceUnit
  if IsSecret(source) then return nil end
  if source == nil then return false end
  if source == "player" or source == "pet" or source == "vehicle" then return true end
  -- the caster may be named by another token (e.g. "target" when you target yourself)
  return Plain(UnitIsUnit(source, "player")) == true or Plain(UnitIsUnit(source, "pet")) == true
end

-- Rows that dim others' debuffs also sort them: yours (and unknown source)
-- first, other players' after, each group in the game's order. Applied after
-- collecting every aura, so others never push yours off a full row.
local function mineFirst(list, max)
  local mine, theirs = {}, {}
  for _, a in ipairs(list) do
    if a.mine == false then theirs[#theirs + 1] = a else mine[#mine + 1] = a end
  end
  local n = 0
  for _, group in ipairs({ mine, theirs }) do
    for _, a in ipairs(group) do
      if n >= max then break end
      n = n + 1
      list[n] = a
    end
  end
  for i = #list, n + 1, -1 do list[i] = nil end
end

local function collectAuras(unit, cfg, list)
  if cfg.minDuration then return collectLongAuras(unit, cfg, list) end
  wipe(list)
  local sortMine = cfg.dimOthers and opt("dimOthers", true)
  local limit = sortMine and 40 or cfg.max
  local others
  local seen = {}
  local n = 0
  for i = 1, 40 do -- not cfg.max: skipped repeats would leave the row short
    if n >= limit then break end
    local aura, blocked = Compat.GetAuraByIndex(unit, i, cfg.filter)
    if blocked then
      local how
      others, how = readAurasOtherWays(unit, cfg.filter, (cfg.maxDuration or sortMine) and 40 or cfg.max)
      list.how = how
      if not others then list.blocked = true break end -- nothing readable: the game's box draws them
      wipe(list)
      list.how = how
      break
    end
    if not aura then break end
    -- short-buff rows (cfg.maxDuration): long ones belong to the long row; endless ones
    -- (forms, auras, stances) are shown nowhere
    local duration = cfg.maxDuration and Plain(aura.duration)
    local skip = duration and (duration == 0 or duration >= cfg.maxDuration)
    if not skip then
      local mine = auraIsMine(aura)
      local entry = {
        icon = aura.icon, count = aura.applications, duration = aura.duration,
        expirationTime = aura.expirationTime, dispelName = aura.dispelName,
        unit = unit, auraInstanceID = Plain(aura.auraInstanceID),
        name = aura.name, index = i, filter = cfg.filter, helpful = cfg.filter == "HELPFUL",
        spellId = aura.spellId,
        sourceUnit = aura.sourceUnit,
        mine = mine,
      }
      local shown = seenBefore(seen, aura, entry)
      if shown then
        mergeRepeat(shown, mine)
      else
        n = n + 1
        list[n] = entry
      end
    end
  end
  local kept = 0
  if others then wipe(seen) end -- the list was wiped: count afresh
  -- Whose they are is often hidden here: ask again for yours alone (the
  -- PLAYER filter), then match by ID or spell + end time when those are plain.
  local mineKeys, mineUnkeyed
  if others and cfg.dimOthers then
    local mineList = readAurasOtherWays(unit, cfg.filter .. "|PLAYER", 40)
    if mineList then
      mineKeys, mineUnkeyed = {}, 0
      for _, aura in ipairs(mineList) do
        local keys = auraKeys(aura)
        if #keys == 0 then mineUnkeyed = mineUnkeyed + 1 end
        for _, key in ipairs(keys) do mineKeys[key] = true end
      end
    end
  end
  for _, aura in ipairs(others or {}) do
    -- the same short-buff rule as above: long ones belong to the long row
    local duration = cfg.maxDuration and Plain(aura.duration)
    local skip = duration and (duration == 0 or duration >= cfg.maxDuration)
    if not skip and kept < limit then
      local mine = auraIsMine(aura)
      if mine == nil and mineKeys then
        local keys = auraKeys(aura)
        if #keys > 0 then
          for _, key in ipairs(keys) do
            if mineKeys[key] then mine = true break end
          end
          -- not among yours: someone else's, if every one of yours had a key
          if mine == nil and mineUnkeyed == 0 then mine = false end
        end
      end
      local entry = {
        icon = aura.icon, count = aura.applications, duration = aura.duration,
        expirationTime = aura.expirationTime, dispelName = aura.dispelName,
        unit = unit, auraInstanceID = Plain(aura.auraInstanceID), auraInstanceIDRaw = aura.auraInstanceID,
        name = aura.name, filter = cfg.filter, helpful = cfg.filter == "HELPFUL", -- no index: tooltip by instance ID
        spellId = aura.spellId, sourceUnit = aura.sourceUnit, mine = mine,
      }
      local shown = seenBefore(seen, aura, entry)
      if shown then
        mergeRepeat(shown, mine)
      else
        kept = kept + 1
        list[kept] = entry
      end
    end
  end
  if sortMine and not list.blocked then mineFirst(list, cfg.max) end
  return list
end

-- Who the token points at changed (new target, focus, pet, roster, or a
-- polled unit like targettarget): what each row kept or the game's box drew
-- belongs to the old unit. The GUID catches changes no event reports; when it
-- is hidden (secret) the events still do.
function Mixin_:UnitChanged()
  self.unitGen = (self.unitGen or 0) + 1
end

function Mixin_:CheckUnitIdentity()
  local guid = Plain(UnitGUID(self.unit))
  if guid ~= self.auraGUID then
    self.auraGUID = guid
    self:UnitChanged()
  end
end

function Mixin_:UpdateAuraRow(row, gen)
  local fresh = row.listGen ~= gen -- first look at this unit
  -- in a fight there is nothing to read: the game's box follows the auras by itself, and
  -- the long buffs keep what they had (both below)
  if not fresh and (row.cfg.minDuration or (row.boxOn and row.boxGen == gen)) and C_Secrets.ShouldAurasBeSecret() then return end
  row.listGen = gen
  local list = collectAuras(self.unit, row.cfg, row.list)
  if ns:IsDebug() then
    local state = (list.blocked and "blocked" or (list.how and ("via " .. list.how) or "readable")) .. " n=" .. #list
      .. " box=" .. tostring(row.box == nil and "none" or (row.box == false and "unavailable" or "yes"))
    if row.debugState ~= state then
      row.debugState = state
      ns:Debug("auras", self.unit, row.cfg.filter, state, "combat:", InCombatLockdown() and "yes" or "no")
    end
  end
  if list.blocked and row.cfg.minDuration then
    -- long buffs in combat: the game won't say, and they rarely change: keep
    -- them, unless they were another unit's
    if fresh then
      wipe(list)
      self:RenderAuraRow(row, list)
    end
  elseif list.blocked and self:ShowAuraBox(row) then
    for _, icon in ipairs(row.icons) do icon:Hide() end
  else
    self:HideAuraBox(row)
    self:RenderAuraRow(row, list)
  end
end

function Mixin_:UpdateAuras()
  if self.previewState then return end
  self:CheckUnitIdentity()
  local gen = self.unitGen or 0
  self.aurasGen, self.aurasCombat = gen, InCombatLockdown()
  for _, row in pairs(self.auraRows) do
    if row.cfg.max > 0 then self:UpdateAuraRow(row, gen) end -- 0: the row is switched off (SetLayout hid its icons)
  end
end

--------------------------------------------------------------------------
-- When the game blocks reading a unit's auras (secret, e.g. an enemy in
-- combat), the row is drawn by the game's AuraContainer instead: same place,
-- same size, our look; icons, stacks, timers and swipe come from the game.
--------------------------------------------------------------------------

-- The game's button fills GameTooltip on hover (it can read the hidden aura);
-- we take its lines into the Shards tooltip, so these look like every other
-- aura: name, description behind the detail key. Timing and type stay unknown.
local function tooltipData(tip)
  local get = tip.GetPrimaryTooltipData or tip.GetTooltipData
  if not get then return nil end
  local ok, data = pcall(get, tip)
  if ok and type(data) == "table" and not IsSecret(data) and type(data.lines) == "table" then return data end
end

-- The game's aura buttons are locked to addons (no hooks, and in combat not
-- even IsMouseOver), so hover is found on our own container around them:
-- when a tooltip shows while the mouse is over it, it is one of its auras.
local boxButtons = {} -- [button] = row cfg (only for their icon, when readable)
local auraBoxes = {}  -- [box] = row cfg

local function hoveredBoxButton()
  for box, cfg in pairs(auraBoxes) do
    -- in combat the game answers with a secret boolean here: then unknown
    if Plain(box:IsVisible()) and Plain(box:IsMouseOver()) then return box, cfg end
  end
end

-- the hovered aura's icon, if the game lets us look at its button
local function hoveredIcon(cfg)
  for button, c in pairs(boxButtons) do
    if c == cfg then
      local ok, tex = pcall(function()
        if button:IsVisible() and button:IsMouseOver() and button.shIcon then return button.shIcon:GetTexture() end
      end)
      if ok and tex then return tex end
    end
  end
end

-- /shards debug: report what happens when one of these buttons is hovered
local debugWatch
local function startDebugWatch()
  if debugWatch then return end
  debugWatch = CreateFrame("Frame")
  local last, elapsed = nil, 0
  debugWatch:SetScript("OnUpdate", function(_, e)
    elapsed = elapsed + e
    if elapsed < 0.2 or not ns:IsDebug() then return end
    elapsed = 0
    local b = hoveredBoxButton()
    if b == last then return end
    last = b
    if not b then return end
    local tips = {}
    for _, name in ipairs({ "GameTooltip", "ShoppingTooltip1", "EmbeddedItemTooltip", "NamePlateTooltip" }) do
      local t = _G[name]
      if t and t:IsShown() then tips[#tips + 1] = name .. (t:GetOwner() == b and "(owner=button)" or "") end
    end
    ns:Debug("game aura row hovered, combat:", InCombatLockdown() and "yes" or "no",
      "tooltips shown:", #tips > 0 and table.concat(tips, ", ") or "none",
      "ours:", ns.AuraTooltip.owner == b and "yes" or "no")
  end)
end

-- our panel follows the mouse off the button (no OnLeave to hook)
local tipWatch

local function showFromTooltip(tip, data)
  local button, cfg = hoveredBoxButton()
  if not button then return end
  -- texts: from the tooltip data when readable; enemy auras give a secret
  -- data table, so then from the tooltip's own font strings (their texts may
  -- be secret too, but they go straight into ours, never into logic)
  data = data or tooltipData(tip)
  local texts, spellId = {}, nil
  if data and type(data.lines) == "table" then
    for i = 1, #data.lines do texts[i] = data.lines[i].leftText end
    spellId = Plain(data.id)
  else
    local name = tip:GetName()
    for i = 1, 12 do
      local fs = name and _G[name .. "TextLeft" .. i]
      if not fs or not fs:IsShown() then break end
      texts[i] = fs:GetText()
    end
  end
  if type(texts[1]) == "nil" then return end -- nothing to show: keep the game's tooltip
  local lines = {}
  for i = 2, #texts do
    local text = texts[i]
    if type(text) ~= "nil" and type(text) ~= "boolean" and not ns.AuraTooltip.SkipLine(text) then
      lines[#lines + 1] = ns.AuraTooltip.StripIdSuffix(text)
      if #lines >= 4 then break end
    end
  end
  local a = {
    icon = hoveredIcon(cfg), name = texts[1],
    helpful = cfg.filter == "HELPFUL", dispelName = false, -- type unknown: no chip
    lines = lines, spellId = spellId,
  }
  ns.AuraTooltip:Show(button, a, cfg.position == "below" and "below" or "above")
  tip:Hide()
  -- the game may show it right after this call (or refresh it): hide it again
  C_Timer.After(0, function() if Plain(button:IsVisible()) and Plain(button:IsMouseOver()) then tip:Hide() end end)
  if not tipWatch then
    tipWatch = CreateFrame("Frame")
    tipWatch:SetScript("OnUpdate", function(w)
      local owner = ns.AuraTooltip.owner
      if not owner or not auraBoxes[owner] then w:Hide() return end
      if not (Plain(owner:IsVisible()) and Plain(owner:IsMouseOver())) then ns.AuraTooltip:Hide(owner); w:Hide() end
    end)
  end
  tipWatch:Show()
end

-- the tooltip's owner is one of our aura boxes or a button inside one
local function ownedByBox(tip)
  local ok, found = pcall(function()
    local f = tip.GetOwner and tip:GetOwner()
    for _ = 1, 4 do
      if not f then return false end
      if auraBoxes[f] or boxButtons[f] then return true end
      f = f.GetParent and f:GetParent()
    end
    return false
  end)
  return ok and found or false
end

-- Whenever GameTooltip is filled while one of these buttons is hovered (the
-- game fills it on enter, sometimes a frame later, and refreshes it), swap in
-- the Shards panel. Registered once.
local tipHooked
local function hookTooltip()
  if tipHooked then return end
  tipHooked = true
  local function onData(tip, data)
    if not (tip and tip.Hide and tip.GetName) then return end
    -- only a tooltip one of the game's aura buttons opened: the cursor being
    -- over the row's strip is not enough (a unit or NPC under it in the world
    -- fills GameTooltip too, and taking that over broke mouseover there)
    if not ownedByBox(tip) then return end
    if ns:IsDebug() and hoveredBoxButton() then
      ns:Debug("tooltip filled over a game aura button:", tip:GetName() or "?", "data", data == nil and "none" or (IsSecret(data) and "secret" or "readable"))
    end
    if not hoveredBoxButton() then return end
    ns:SafeCall("UnitFrame:AuraButtonTip", showFromTooltip, tip, type(data) == "table" and not IsSecret(data) and data or nil)
  end
  if TooltipDataProcessor and TooltipDataProcessor.AddTooltipPostCall and Enum and Enum.TooltipDataType then
    TooltipDataProcessor.AddTooltipPostCall(TooltipDataProcessor.AllTypes or Enum.TooltipDataType.UnitAura, onData)
  end
  GameTooltip:HookScript("OnShow", function(tip) onData(tip, nil) end)
end

-- every texture and child frame of a frame, as a set
local function partsOf(frame)
  local set = {}
  local ok = pcall(function()
    for _, r in ipairs({ frame:GetRegions() }) do set[r] = true end
    for _, c in ipairs({ frame:GetChildren() }) do set[c] = true end
  end)
  return ok and set or nil
end

-- hide whatever the game's template draws (border, debuff-type frame,
-- highlight...): our icon, shadow, swipe and texts are the whole look
local hiddenParts = 0
local function hideTheirs(button, ours)
  local now = partsOf(button)
  if not now then return end
  for part in pairs(now) do
    if not ours[part] and part.SetAlpha then
      pcall(part.SetAlpha, part, 0)
      -- an invisible part must not catch the mouse either
      if part.EnableMouse then pcall(part.EnableMouse, part, false) end
      hiddenParts = hiddenParts + 1
    end
  end
end

local function styleBoxButton(button, cfg, dimmed)
  local size = cfg.size
  ns:SafeCall("UnitFrame:AuraButton", function()
    local theirs = partsOf(button) or {}
    button:SetSize(size, size)
    if button.SetHighlightTexture then pcall(button.SetHighlightTexture, button, "") end
    Theme:CreateShadow(button, 1)
    ns.Look:Icon(button, size)
    local icon = button:CreateTexture(nil, "ARTWORK")
    button.shIcon = icon
    icon:SetAllPoints()
    icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
    if dimmed then -- other players' auras: grey and faded, like our own icons
      icon:SetDesaturated(true)
      icon:SetAlpha(OTHERS_AURA_ALPHA)
    end
    button:SetIcon(icon)
    local cd = CreateFrame("Cooldown", nil, button, "CooldownFrameTemplate")
    cd:SetAllPoints()
    cd:SetDrawEdge(false)
    cd:SetReverse(true)
    if cd.SetHideCountdownNumbers then cd:SetHideCountdownNumbers(true) end
    button:SetDurationCooldown(cd)
    local text = CreateFrame("Frame", nil, button)
    text:SetAllPoints()
    text:SetFrameLevel(cd:GetFrameLevel() + 2)
    local count = Theme:CreateFontString(text, 10, "OVERLAY", "OUTLINE")
    count:SetPoint("TOPRIGHT", button, "TOPRIGHT", 3, 4)
    button:SetApplicationCount(count, {})
    if not (cfg.filter or ""):find("HARMFUL") then -- debuffs: no numbers, the swipe shows time left
      local time = Theme:CreateFontString(text, math.max(9, math.floor(size * 0.42)), "OVERLAY", "OUTLINE")
      time:SetPoint("BOTTOM", button, "BOTTOM", 0, 1)
      button:SetDurationText(time, {})
    end
    if button.SetTooltipAnchorPoint then button:SetTooltipAnchorPoint("ANCHOR_BOTTOMLEFT", 0, 0) end
    boxButtons[button] = cfg
    -- ours: everything added above; theirs: what was there before, plus what
    -- the game adds once the button is first filled (second pass)
    local ours = partsOf(button) or {}
    for part in pairs(theirs) do ours[part] = nil end
    hideTheirs(button, ours)
    C_Timer.After(0, function()
      hideTheirs(button, ours)
      ns:Debug("game aura button restyled; parts hidden so far:", hiddenParts)
    end)
  end)
end

-- a hidden box is parked here: the container shows itself again on aura
-- changes, which drew its row on top of ours (duplicates)
local boxParking

function Mixin_:ShowAuraBox(row)
  if row.box == false then return false end
  if not row.box then
    local ok, box = pcall(CreateFrame, "AuraContainer", nil, self, "CustomAuraContainerTemplate")
    if not ok or not box then row.box = false return false end
    -- only its buttons take the mouse (tooltips); the strip between and
    -- around them lets clicks and camera drags through to the world
    if box.SetMouseClickEnabled then pcall(box.SetMouseClickEnabled, box, false) end
    if box.SetMouseMotionEnabled then pcall(box.SetMouseMotionEnabled, box, false) end
    pcall(box.EnableMouse, box, false)
    local cfg = row.cfg
    local below = cfg.position == "below"
    local right = cfg.position == "right"
    local inside = cfg.position == "inside"
    local corner = cfg.position == "corner"
    local cornerTop = corner and self.layout.compact -- full tiles: bottom right instead
    -- beside or inside a tile the row is exactly as long as its icons
    local lineSize = (right or inside or corner) and (cfg.max * (cfg.size + 4)) or math.max(self:GetWidth(), cfg.size * 4)
    ns:SafeCall("UnitFrame:AuraBox", function()
      box:SetFlowLayoutAnchorPoint((inside or (corner and not cornerTop)) and "BOTTOMRIGHT" or (cornerTop and "TOPRIGHT")
        or ((below or right) and "TOPLEFT" or "BOTTOMLEFT"))
      box:SetFlowLayoutMaximumLineSize(lineSize)
      box:SetFlowLayoutGrowthDirection((inside or corner) and -1 or 1, (below or right or cornerTop) and -1 or 1)
      box:SetFlowLayoutPadding(0, 0, 0, 0)
    end)
    if below then
      box:SetPoint("TOPLEFT", self, "BOTTOMLEFT", 0, -6)
    elseif right then
      box:SetPoint("LEFT", self, "RIGHT", 6, 0)
    elseif inside then
      box:SetPoint("BOTTOMRIGHT", self.health, "BOTTOMRIGHT", -2, 2)
    elseif cornerTop then
      box:SetPoint("TOPRIGHT", self.health, "TOPRIGHT", -2, -2)
    elseif corner then -- full tiles: bottom-right corner
      box:SetPoint("BOTTOMRIGHT", self.health, "BOTTOMRIGHT", -2, 2)
    else
      box:SetPoint("BOTTOMLEFT", self, "TOPLEFT", 0, 8)
    end
    box:SetSize(lineSize, cfg.size)
    local function group(name, filter, dimmed)
      return ns:SafeCall("UnitFrame:AuraGroup", box.AddAuraGroup, box, name, filter, {
        maxFrameCount = cfg.max,
        layout = { elementSpacing = 4, lineSpacing = 4, groupSpacing = 4 },
        -- the game's default order puts your own auras first (ExpirationOnly
        -- mixed them in with everyone else's)
        sortMethod = AuraContainerSortMethod and (AuraContainerSortMethod.Default or AuraContainerSortMethod.ExpirationOnly),
        sortDirection = AuraContainerSortDirection and AuraContainerSortDirection.Normal,
        initializeFrame = function(button) styleBoxButton(button, cfg, dimmed) end,
      })
    end
    -- One group only. A "yours" group (filter|PLAYER) plus an "others" group
    -- (filter) showed yours twice: the plain filter includes them too, and
    -- there is no "not mine" filter. Whose an aura is stays unknown here, so
    -- nothing is dimmed.
    local added = group("ShardsRow", cfg.filter, false)
    if not added then box:Hide(); row.box = false return false end
    row.box = box
    auraBoxes[box] = cfg
    hookTooltip()
    startDebugWatch()
  end
  local box = row.box
  -- shown for this unit already: it follows the auras by itself
  if row.boxOn and row.boxGen == (self.unitGen or 0) and box.GetUnit and box:GetUnit() == self.unit then return true end
  row.boxOn = true
  if box:GetParent() ~= self then
    box:SetParent(self)
    box:SetFrameLevel(self:GetFrameLevel() + 5)
  end
  -- The token stays "target" when the target changes, so the box must be
  -- pointed at it again: else it kept the old unit's buttons and added the
  -- new unit's beside them. Also after being parked (its buttons are stale).
  local gen = self.unitGen or 0
  if row.boxGen ~= gen or not box.GetUnit or box:GetUnit() ~= self.unit then
    if box.SetEnabled then pcall(box.SetEnabled, box, false) end
    pcall(box.SetUnit, box, nil)
    ns:SafeCall("UnitFrame:AuraBox", box.SetUnit, box, self.unit)
    row.boxGen = gen
  end
  if box.SetEnabled then pcall(box.SetEnabled, box, true) end
  box:Show()
  return true
end

function Mixin_:HideAuraBox(row)
  local box = row.box
  if box and row.boxOn ~= false then
    row.boxOn = false
    if not boxParking then boxParking = CreateFrame("Frame"); boxParking:Hide() end
    if box:GetParent() ~= boxParking then box:SetParent(boxParking) end
    box:Hide()
    if box.SetEnabled then pcall(box.SetEnabled, box, false) end
    row.boxGen = nil -- point it at the unit afresh when shown again
  end
end

--------------------------------------------------------------------------
-- Updates & events
--------------------------------------------------------------------------

-- Make visibility match reality. RegisterUnitWatch alone is not enough after
-- preview: the watcher only acts when it sees the unit's state change, so a
-- frame shown by hand for preview would stay up with no unit behind it.
-- Show/Hide on a secure frame is blocked in combat; the unit watch covers that.
function Mixin_:SyncVisibility()
  if InCombatLockdown() or self.grouped then return end -- a group header shows its own tiles
  if self.previewOnly then
    self:SetShown(self.previewState and true or false)
  elseif self.previewState then
    self:Show()
  else
    self:SetShown(UnitExists(self.unit) and true or false)
  end
end

-- keepAuras: health, power and the like moved. The auras (a table for each,
-- several times a second in a fight) are read again only when they may differ:
-- another unit, or a fight began or ended (they become hidden or readable).
function Mixin_:UpdateAll(keepAuras)
  if self.previewState then
    self:Render(self.previewState)
    for key, row in pairs(self.auraRows) do
      self:RenderAuraRow(row, self.previewState[key])
    end
    if self.costBar then self:SetCastCost(self.layout.castCost and self.previewState.castCost or nil) end
    if self.comboRow then self:RenderCombo() end
    return
  end
  if self.comboRow then self:RenderCombo() end
  if keepAuras then
    self:CheckUnitIdentity()
    keepAuras = self.aurasGen == (self.unitGen or 0) and self.aurasCombat == InCombatLockdown()
  end
  self.readAuras = not keepAuras
  local s = self:BuildState()
  if s then
    if not self:IsShown() then self:SyncVisibility() end -- backup for the unit watch
    self:Render(s)
    if not keepAuras then self:UpdateAuras() end
  elseif self:IsShown() then
    self:SyncVisibility() -- unit is gone: don't leave stale data on screen
  end
end

-- What each event changes. In a fight several come every frame: they only mark the parts,
-- and the parts are drawn once, before the next frame shows (UpdateParts).
--   health, power    the values            healthMax, powerMax   their maximum, type and colour too
--   heals            incoming heals, absorbs
--   status           threat, ready check, AFK, resurrection, leader, raid mark
--   target           is it your target     auras                 aura rows, dispel ring
--   all              everything but the auras
local EVENT_PARTS = {
  UNIT_HEALTH = { "health" }, UNIT_MAXHEALTH = { "health", "healthMax" },
  UNIT_HEAL_PREDICTION = { "heals" }, UNIT_ABSORB_AMOUNT_CHANGED = { "heals" },
  UNIT_POWER_UPDATE = { "power" }, UNIT_POWER_FREQUENT = { "power" },
  UNIT_MAXPOWER = { "power", "powerMax" }, UNIT_DISPLAYPOWER = { "power", "powerMax" },
  UNIT_THREAT_SITUATION_UPDATE = { "status" }, PLAYER_FLAGS_CHANGED = { "status" },
  INCOMING_RESURRECT_CHANGED = { "status" }, PARTY_LEADER_CHANGED = { "status" }, RAID_TARGET_UPDATE = { "status" },
  UNIT_AURA = { "auras" },
  UNIT_CONNECTION = { "all" }, UNIT_NAME_UPDATE = { "all" }, UNIT_LEVEL = { "all" }, UNIT_FACTION = { "all" },
  UNIT_CLASSIFICATION_CHANGED = { "all" }, UNIT_FLAGS = { "all" }, PLAYER_ROLES_ASSIGNED = { "all" },
  PLAYER_UPDATE_RESTING = { "all" },
  PARTY_MEMBER_ENABLE = { "all", "auras" }, PARTY_MEMBER_DISABLE = { "all", "auras" },
}

-- frames with marked parts; the driver runs only while there are any
local waiting, spare = {}, {}
local driver

local function drawWaiting()
  local frames = waiting
  waiting, spare = spare, frames -- a mark set while drawing waits for the next frame
  for f in pairs(frames) do
    ns:SafeCall("UnitFrame:" .. f.unit, f.UpdateParts, f, f.parts)
    wipe(f.parts)
  end
  wipe(frames)
  if not next(waiting) then driver:Hide() end
end

function Mixin_:Queue(...)
  for i = 1, select("#", ...) do self.parts[select(i, ...)] = true end
  waiting[self] = true
  if not driver then
    driver = CreateFrame("Frame")
    driver:SetScript("OnUpdate", drawWaiting)
  end
  driver:Show()
end

function Mixin_:UpdateParts(parts)
  if self.previewState then return end
  -- not on screen: OnShow draws everything (a frame of ours that should be up: UpdateAll sees to it)
  if not self:IsVisible() and (self.grouped or not parts.all) then return end
  local s, L = self.state, self.layout
  if parts.all or not s.unit then return self:UpdateAll(not parts.auras) end

  if parts.health then
    local dead, ghost, offline = s.dead, s.ghost, s.offline
    self:ReadHealth(s)
    if s.dead ~= dead or s.ghost ~= ghost or s.offline ~= offline then return self:UpdateAll(not parts.auras) end
  end
  if parts.heals then self:ReadHeals(s) end
  if parts.status then self:ReadIndicators(s) end
  if parts.target then s.isTarget = Plain(UnitIsUnit(self.unit, "target")) end
  -- a fight began or ended: the auras became hidden or readable
  local auras = parts.auras or ((L.dispel or next(self.auraRows)) and self.aurasCombat ~= InCombatLockdown())
  if auras and L.dispel then
    self.dispelNow = hasDispellable(self.unit)
    s.dispel = self.dispelNow
  end

  if parts.health or parts.status or (parts.heals and not s.secret) then
    self:RenderHealth(s, parts.healthMax)
  end
  if parts.heals and s.secret and self.healAll then self:RenderHeals(s) end -- else RenderHealth did
  if parts.health or parts.target or (auras and L.dispel) then self:RenderRing(s) end
  if parts.power then
    local token = s.powerToken
    self:ReadPower(s)
    self:RenderPower(s, parts.powerMax or token ~= s.powerToken)
  end
  if parts.status then self:RenderIndicators(s) end
  if auras then self:UpdateAuras() end
end

function Mixin_:OnEvent(event, unit, arg2, arg3)
  if self.previewState then return end
  if event == "UNIT_IN_RANGE_UPDATE" then return self:UpdateRange() end
  local parts = EVENT_PARTS[event]
  if parts then return self:Queue(unpack(parts)) end
  if event:sub(1, 15) == "UNIT_SPELLCAST_" then
    if self.costBar and self.layout.castCost then self:OnCastEvent(event, arg2, arg3) end -- (castGUID, spellID)
  elseif event == "PLAYER_REGEN_DISABLED" or event == "PLAYER_REGEN_ENABLED" then
    if not self.layout.combat then return self:Queue("auras") end
    self.inCombatEvent = event == "PLAYER_REGEN_DISABLED"
    self:UpdateAll()
  elseif event == "READY_CHECK" or event == "READY_CHECK_CONFIRM" or event == "READY_CHECK_FINISHED" then
    self:OnReadyCheck(event)
  elseif event == "PLAYER_TARGET_CHANGED" and not self.unit:match("target$") then
    self:Queue("target")
  elseif event == "GROUP_ROSTER_UPDATE" and Plain(UnitGUID(self.unit)) then
    self:Queue("all") -- (the auras too when it is someone else now: CheckUnitIdentity)
  else -- another unit behind the same token
    self:UnitChanged()
    self:UpdateAll()
  end
end

-- targettarget has no events of its own: polled.
local POLL = 0.2
function Mixin_:OnUpdate(elapsed)
  self.elapsed = (self.elapsed or 0) + elapsed
  if self.elapsed < POLL then return end
  self.elapsed = 0
  if not self.previewState then self:UpdateAll() end
end

-- the unit walked in or out of range: only the opacity changes
function Mixin_:UpdateRange()
  local s = self.alphaState
  if not s then return end
  self:ReadRange(s)
  self:ApplyAlpha(s)
end

-- The game does extra work for this event while any frame listens, so only a
-- visible tile does (as Blizzard's own group frames).
function Mixin_:ListenRange()
  if self.previewOnly or not self.layout.range then return end
  if self:IsVisible() then
    self:RegisterUnitEvent("UNIT_IN_RANGE_UPDATE", self.unit)
  else
    self:UnregisterEvent("UNIT_IN_RANGE_UPDATE")
  end
end

local HEAL_EVENTS = { "UNIT_HEAL_PREDICTION", "UNIT_ABSORB_AMOUNT_CHANGED" }
local CAST_EVENTS = { "UNIT_SPELLCAST_START", "UNIT_SPELLCAST_STOP", "UNIT_SPELLCAST_FAILED",
  "UNIT_SPELLCAST_INTERRUPTED", "UNIT_SPELLCAST_SUCCEEDED" }

function Mixin_:UnitEvents(list)
  for _, e in ipairs(list) do
    if self.RegisterUnitEvent then pcall(self.RegisterUnitEvent, self, e, self.unit) else pcall(self.RegisterEvent, self, e) end
  end
end

function Mixin_:RegisterEvents()
  local unit = self.unit
  self.eventsOn = true -- parts built later (settings page) register their own events
  self:UnitEvents(HEALTH_EVENTS)
  self:UnitEvents(INFO_EVENTS)
  if self.power then self:UnitEvents(self.grouped and TILE_POWER_EVENTS or POWER_EVENTS) end
  if next(self.auraRows) or self.layout.dispel then
    self:UnitEvents({ "UNIT_AURA" })
    self:RegisterEvent("PLAYER_REGEN_ENABLED") -- auras hidden in the fight can be read again
  end
  if self.healAll then self:UnitEvents(HEAL_EVENTS) end
  if self.grouped then -- group tile indicators (cheap; parts render only when on)
    self:UnitEvents({ "UNIT_THREAT_SITUATION_UPDATE", "PLAYER_FLAGS_CHANGED", "INCOMING_RESURRECT_CHANGED" })
    -- PARTY_MEMBER_*: someone far away or offline has data again
    self:UnitEvents({ "PARTY_MEMBER_ENABLE", "PARTY_MEMBER_DISABLE" })
    for _, e in ipairs({ "READY_CHECK", "READY_CHECK_CONFIRM", "READY_CHECK_FINISHED", "PARTY_LEADER_CHANGED",
      "PLAYER_ROLES_ASSIGNED", "RAID_TARGET_UPDATE" }) do pcall(self.RegisterEvent, self, e) end
  end
  if self.costBar then self:UnitEvents(CAST_EVENTS) end

  if unit == "target" or unit == "targettarget" or self.layout.highlightTarget then
    self:RegisterEvent("PLAYER_TARGET_CHANGED")
  end
  if unit == "focus" then pcall(self.RegisterEvent, self, "PLAYER_FOCUS_CHANGED") end
  if unit == "pet" then self:RegisterUnitEvent("UNIT_PET", "player") end
  if self.grouped or unit:match("^party") then self:RegisterEvent("GROUP_ROSTER_UPDATE") end
  if self.layout.combat then
    self:RegisterEvent("PLAYER_REGEN_DISABLED")
    self:RegisterEvent("PLAYER_REGEN_ENABLED")
    pcall(self.RegisterEvent, self, "PLAYER_UPDATE_RESTING")
  end
  self:RegisterEvent("PLAYER_ENTERING_WORLD")

  if unit == "targettarget" then self:SetScript("OnUpdate", self.OnUpdate) end
  self:ListenRange()
end

--------------------------------------------------------------------------
-- Combo points (rogues, druids in cat form): a row of pips on the target
-- frame, or on yours (Combo points setting). Each pip is a status bar from i-1 to i fed the point count, so a
-- secret count still lights the right pips without any Lua comparison.
--------------------------------------------------------------------------

function UnitFrame.UsesComboPoints()
  return ns.Combo.UsesPoints()
end

function Mixin_:BuildComboRow()
  local row = ns.Combo.CreateRow(self, true)
  self.comboRow = row
  self.comboState = {} -- passed to ns.Combo.ForTarget (unused there today)
  if self.previewOnly or self.grouped then return end
  -- its own events: points live on the player, shown for the target
  row:SetScript("OnEvent", function(_, event, ...)
    ns:SafeCall("UnitFrame:combo", self.RenderCombo, self, event, ...)
  end)
  ns.Combo.Register(row)
end

-- spread `count` pips over the row's width (2 px apart)
function Mixin_:PlaceComboPips(count)
  local row = self.comboRow
  local width = (self.layout and self.layout.width) or row:GetWidth()
  ns.Combo.Place(row, count, width, COMBO_HEIGHT, 2)
end

function Mixin_:RenderCombo(event, ...)
  local row = self.comboRow
  if not row then return end
  if not self.layout.combo then row:Hide(); return end
  local points, max
  if self.previewState then
    points, max = self.previewState.comboPoints or 0, 5
  else
    -- the points are on your target: no target, or a friendly one (a duel
    -- opponent counts as an enemy), no row on either frame
    points, max = ns.Combo.ForTarget(self.comboState, event, ...)
    if type(points) == "nil" then row:Hide(); return end
  end
  self:PlaceComboPips(max)
  ns.Combo.Paint(row, points, max)
  row:Show()
end

--------------------------------------------------------------------------
-- Preview (sample data, ignores the live unit)
--------------------------------------------------------------------------

-- Blank every text and aura so nothing stale (e.g. sample data) can survive
-- if the next render fails.
function Mixin_:ClearDisplay()
  self.nameText:SetText("")
  self.valueLeft:SetText("")
  self.valueRight:SetText("")
  if self.powerText then self.powerText:SetText("") end
  if self.levelChip then self.levelChip:Hide() end
  if self.tagText then self.tagText:SetText("") end
  if self.tagIcon then self.tagIcon:Hide() end
  if self.combatIcon then self.combatIcon:Hide() end
  if self.restIcon then self.restIcon:Hide() end
  for _, row in pairs(self.auraRows) do
    for _, icon in ipairs(row.icons) do icon:Hide() end
  end
  self.ring:Hide()
  if self.healClip then self.healClip:Hide() end
  if self.overhealCap then self.overhealCap:Hide() end
  self:SetCastCost(nil)
end

-- Re-apply fonts and redraw: custom fonts can still be loading when frames
-- are first drawn at login, which leaves texts blank until they change.
function Mixin_:Refresh()
  if not InCombatLockdown() then self:ApplyLayout(self.layout) end
  self:UpdateAll()
end

function Mixin_:SetPreview(state)
  if not state and self.previewState then self:ClearDisplay() end
  self.previewState = state
  -- unit watch / Show are protected: defer them if combat has already locked us
  ns:RunAfterCombat(function()
    if self.previewState or self.previewOnly then
      UnregisterUnitWatch(self)
    elseif not self.grouped then
      RegisterUnitWatch(self)
    end
    self:SyncVisibility()
  end)
  self:UpdateAll()
end

--------------------------------------------------------------------------
-- Layout
-- layout = { width, health, power, powerText, nameSize, valueSize, nameInside,
--            classIcon, level, tag, value ("both"|"percent"|"points"|"deficit"|"none"),
--            ring, combat, range, dispel, highlightTarget, debuffs, buffs, combo }
--------------------------------------------------------------------------

function Mixin_:ApplyLayout(L)
  self.layout = L
  local nameH = L.nameInside and 0 or (math.max(L.nameSize, 17) + 5)
  local powerH = (L.power or 0) > 0 and (L.power + 2) or 0
  local comboGap = COMBO_GAP + (self.art and self.art:Outset() or 0)
  local comboH = (L.combo and self.comboRow) and (COMBO_HEIGHT + comboGap) or 0
  -- the frame is secure: its size waits for the end of combat (a group
  -- header can build a tile mid-fight; the header already sized it)
  if not InCombatLockdown() then self:SetSize(L.width, nameH + L.health + powerH + comboH) end
  self.tilePower, self.nameAfterRole = nil, nil -- Render re-applies the power rule and role icon

  self.health:ClearAllPoints()
  self.health:SetPoint("TOPLEFT", self, "TOPLEFT", 0, -nameH)
  self.health:SetPoint("TOPRIGHT", self, "TOPRIGHT", 0, -nameH)
  self.health:SetHeight(L.health)

  if self.power then
    self.power:ClearAllPoints()
    self.power:SetPoint("TOPLEFT", self.health, "BOTTOMLEFT", 0, -2)
    self.power:SetPoint("TOPRIGHT", self.health, "BOTTOMRIGHT", 0, -2)
    self.power:SetHeight(math.max(1, L.power or 0))
    self.power:SetShown((L.power or 0) > 0)
  end
  if self.art then
    local last = powerH > 0 and self.power or self.health
    self.art:Fit(self.health, last, L.health + powerH)
  end
  if self.powerText then
    self.powerText:SetFont(Theme.media.font, math.max(9, (L.power or 0) - 2), "")
    self.powerText:ClearAllPoints()
    self.powerText:SetPoint("RIGHT", self.power, "RIGHT", -6, 0)
    self.powerText:SetShown((L.power or 0) > 0)
  end

  -- heal segments start where the health fill ends (see RenderHeals)
  if self.healAll then
    local fill = self.health:GetStatusBarTexture()
    for _, bar in ipairs(self.healBars) do
      bar:SetSize(L.width, L.health)
      bar:ClearAllPoints()
    end
    self.healAll:SetPoint("LEFT", fill, "RIGHT")
    self.healMine:SetPoint("LEFT", fill, "RIGHT")
    self.absorbBar:SetPoint("LEFT", self.healAll:GetStatusBarTexture(), "RIGHT")
  end

  -- combo points: a row of pips under the power bar (or the health bar)
  if self.comboRow then
    local above = ((L.power or 0) > 0 and self.power) or self.health
    self.comboRow:ClearAllPoints()
    self.comboRow:SetPoint("TOPLEFT", above, "BOTTOMLEFT", 0, -comboGap)
    self.comboRow:SetPoint("TOPRIGHT", above, "BOTTOMRIGHT", 0, -comboGap)
    self.comboRow:SetHeight(COMBO_HEIGHT)
    self.comboRow.count = nil -- PlaceComboPips spreads the pips again
    if not L.combo then self.comboRow:Hide() end
  end

  -- mana cost ends where the power fill ends (see SetCastCost)
  if self.costBar then
    self.costBar:SetSize(L.width, math.max(1, L.power or 0))
    self.costBar:ClearAllPoints()
    self.costBar:SetPoint("RIGHT", self.power:GetStatusBarTexture(), "RIGHT")
    self.costText:SetFont(Theme.media.font, math.max(9, (L.power or 0) - 2), "")
    self.costText:ClearAllPoints()
    self.costText:SetPoint("LEFT", self.power, "LEFT", 6, 0)
  end

  local font, medium = Theme.media.font, Theme:Font("medium")
  local valueSize = L.valueSize or L.nameSize
  self.nameText:SetFont(font, L.nameSize, "")
  self.valueLeft:SetFont(font, valueSize, "")
  self.valueRight:SetFont(L.value == "both" and medium or font, valueSize, "")
  self.valueLeft:ClearAllPoints()
  self.valueRight:ClearAllPoints()
  if L.compact then -- compact group tiles: the name gets the whole top line, the number sits bottom-left, debuffs bottom-right
    self.valueRight:SetPoint("BOTTOMLEFT", self.health, "BOTTOMLEFT", 7, 4)
    self.valueRight:SetJustifyH("LEFT")
  else
    self.valueRight:SetPoint("RIGHT", self.health, "RIGHT", -7, self:TextLift())
    self.valueRight:SetJustifyH("RIGHT")
  end
  self.nameText:ClearAllPoints()
  self.nameAnchoredWithIcon = nil
  if L.nameInside then
    if L.compact then
      self.nameText:SetPoint("TOPLEFT", self.health, "TOPLEFT", 7, -4)
      self.nameText:SetPoint("RIGHT", self.health, "RIGHT", -4 - self:HotRoom(), 0)
    else
      self.nameText:SetPoint("LEFT", self.health, "LEFT", 7, self:TextLift())
      self.nameText:SetPoint("RIGHT", self.valueRight, "LEFT", -4, 0)
    end
    self.valueLeft:Hide()
  else
    self.valueLeft:SetPoint("LEFT", self.health, "LEFT", 7, 0)
    self.valueLeft:Show()
    if self.classIcon then
      self.classIcon:ClearAllPoints()
      self.classIcon:SetPoint("BOTTOMLEFT", self.health, "TOPLEFT", 0, 5)
    end
    self.nameText:SetPoint("BOTTOMLEFT", self.health, "TOPLEFT", 0, 5)
  end

  if self.roleIcon then
    local size = L.compact and 12 or math.max(10, math.min(16, L.health - 8))
    self.roleIcon:SetSize(size, size)
    self.roleIcon:ClearAllPoints()
    if L.compact then
      self.roleIcon:SetPoint("TOPLEFT", self.health, "TOPLEFT", 5, -3)
    else
      self.roleIcon:SetPoint("LEFT", self.health, "LEFT", 6, self:TextLift())
    end
  end
  if self.classStrip then
    self.classStrip:ClearAllPoints()
    self.classStrip:SetPoint("TOPLEFT", self.health, "TOPLEFT")
    self.classStrip:SetPoint("BOTTOMLEFT", self.health, "BOTTOMLEFT")
    self.classStrip:SetWidth(2)
  end

  if self.levelChip then
    self.levelChip.text:SetFont(font, math.max(9, L.nameSize - 3), "")
    self.levelChip:ClearAllPoints()
    self.levelChip:SetPoint("LEFT", self.nameText, "RIGHT", 6, 0)
  end
  local afterName = (L.level and self.levelChip) or self.nameText
  if self.combatIcon then
    self.combatIcon:SetSize(L.nameSize + 8, L.nameSize + 8) -- larger than the name: easy to spot
    self.combatIcon:ClearAllPoints()
    self.combatIcon:SetPoint("LEFT", afterName, "RIGHT", 4, 0)
  end
  if self.restIcon then
    self.restIcon:SetFont(font, math.max(9, L.nameSize - 2), "")
    self.restIcon:ClearAllPoints()
    self.restIcon:SetPoint("LEFT", afterName, "RIGHT", 4, 0)
  end
  if self.tagText then
    self.tagText:SetFont(font, math.max(9, L.nameSize - 4), "")
    self.tagText:ClearAllPoints()
    self.tagText:SetPoint("BOTTOMRIGHT", self.health, "TOPRIGHT", 0, 7)
    if self.tagIcon then
      self.tagIconSize = math.max(12, L.nameSize + 2)
      self.tagIcon:ClearAllPoints()
      self.tagIcon:SetPoint("BOTTOMRIGHT", self.health, "TOPRIGHT", 0, 4)
    end
  end
end

--------------------------------------------------------------------------
-- Parts the settings page can switch on (power bar, class icon, level chip,
-- incoming heals, cast cost): built when the layout first asks for them, at
-- creation or later from SetLayout. Switched off, they stay and are hidden.
--------------------------------------------------------------------------

function Mixin_:BuildParts(L)
  local textLayer = self.textLayer
  if (L.power or 0) > 0 and not self.power then
    self.power = Theme:CreateStatusBar(self, true)
    if self.art then
      ns.Look:Bar(self.power, self.grouped or self.previewOnly) -- a tile's is too thin for an edge
      self.power.shadow:Hide()
    end
    if self.eventsOn then self:UnitEvents(self.grouped and TILE_POWER_EVENTS or POWER_EVENTS) end
  end
  if self.power and L.powerText and not self.powerText then
    self.powerText = Theme:CreateFontString(textLayer, 10)
    self.powerText:SetJustifyH("RIGHT")
  end

  if L.classIcon and not L.nameInside and not self.classIcon then
    self.classIcon = textLayer:CreateTexture(nil, "OVERLAY")
    self.classIcon:SetTexture(CLASS_ICONS)
    self.classIcon:SetSize(18, 18)
    self.classIcon:Hide()
  end
  if L.roleIcon and not self.roleIcon then
    self.roleIcon = textLayer:CreateTexture(nil, "OVERLAY")
    self.roleIcon:SetVertexColor(Theme:Color("text"))
    self.roleIcon:Hide()
  end
  -- group tile indicators (built when first asked for; hidden when switched off)
  if L.trail and not self.trail then
    -- the lost chunk: a light bar clipped to the empty part right of the fill,
    -- easing down to the new value (so only the part just lost shows)
    local clip = CreateFrame("Frame", nil, self.health)
    clip:SetPoint("TOPLEFT", self.health:GetStatusBarTexture(), "TOPRIGHT")
    clip:SetPoint("BOTTOMRIGHT", self.health, "BOTTOMRIGHT")
    clip:SetClipsChildren(true)
    clip:SetFrameLevel(self.health:GetFrameLevel() + 1)
    local trail = CreateFrame("StatusBar", nil, clip)
    trail:SetAllPoints(self.health)
    trail:SetStatusBarTexture(Theme.media.statusbar)
    trail:SetStatusBarColor(Theme:Color("damageTrail"))
    trail:SetMinMaxValues(0, 1)
    trail:SetValue(0)
    self.trail, self.trailClip = trail, clip
  end
  if L.aggro and not self.threatRing then
    self.threatRing = self.art and self.art:Ring("inner") or Theme:CreateRing(self)
    self.threatRing:Hide()
  end
  if L.status and not self.readyIcon then
    self.readyIcon = textLayer:CreateTexture(nil, "OVERLAY")
    self.readyIcon:SetSize(16, 16)
    self.readyIcon:SetPoint("CENTER", self.health, "CENTER")
    self.readyIcon:Hide()
    self.readyText = Theme:CreateFontString(textLayer, 14, "OVERLAY", "OUTLINE")
    self.readyText:SetPoint("CENTER", self.health, "CENTER")
    self.readyText:SetText("?")
    self.readyText:SetTextColor(Theme:Color("warning"))
    self.readyText:Hide()
  end
  if L.leader and not self.leaderIcon then
    self.leaderIcon = textLayer:CreateTexture(nil, "OVERLAY")
    self.leaderIcon:SetTexture(LEADER_ICON)
    self.leaderIcon:SetVertexColor(Theme:Color("warning"))
    self.leaderIcon:SetSize(10, 10)
    self.leaderIcon:SetPoint("CENTER", self.health, "TOPLEFT", 2, 0) -- on the corner, out of the text's way
    self.leaderIcon:Hide()
  end
  if L.mark and not self.markIcon then
    self.markIcon = textLayer:CreateTexture(nil, "OVERLAY")
    self.markIcon:SetTexture([[Interface\TargetingFrame\UI-RaidTargetingIcons]])
    self.markIcon:SetSize(14, 14)
    self.markIcon:SetPoint("CENTER", self.health, "CENTER")
    self.markIcon:Hide()
  end
  if L.classStrip and not self.classStrip then
    self.classStrip = textLayer:CreateTexture(nil, "ARTWORK")
    self.classStrip:Hide()
  end
  if L.level and not self.levelChip then
    local chip = CreateFrame("Frame", nil, textLayer, "BackdropTemplate")
    Theme:ApplyBackdrop(chip, "raised")
    chip:SetSize(24, 17)
    chip.text = Theme:CreateFontString(chip, 11)
    chip.text:SetPoint("CENTER", 0, 0)
    chip:Hide()
    if self.art then -- a skin's frame reaches up to the name: a quiet number, no box
      chip:SetBackdropColor(0, 0, 0, 0)
      chip:SetWidth(16)
      chip.text:ClearAllPoints()
      chip.text:SetPoint("LEFT")
    end
    self.levelChip = chip
  end

  -- incoming heals + absorb shield, clipped to the health bar
  if L.heals and not self.healAll then
    local clip = CreateFrame("Frame", nil, self.health)
    clip:SetAllPoints(self.health)
    clip:SetClipsChildren(true)
    clip:SetFrameLevel(self.health:GetFrameLevel() + 1)
    self.healClip = clip
    local function segment(colorKey, levelOffset)
      local bar = CreateFrame("StatusBar", nil, clip)
      bar:SetStatusBarTexture(Theme.media.statusbar)
      bar:SetStatusBarColor(Theme:Color(colorKey))
      bar:SetFrameLevel(clip:GetFrameLevel() + levelOffset)
      bar:SetMinMaxValues(0, 1)
      bar:SetValue(0)
      return bar
    end
    self.healAll = segment("healOthers", 0)
    self.healMine = segment("healMine", 1)
    self.absorbBar = segment("absorb", 0)
    self.healBars = { self.healAll, self.healMine, self.absorbBar }
    local capLayer = CreateFrame("Frame", nil, clip)
    capLayer:SetAllPoints(clip)
    capLayer:SetFrameLevel(clip:GetFrameLevel() + 2)
    self.overhealCap = capLayer:CreateTexture(nil, "OVERLAY")
    self.overhealCap:SetColorTexture(Theme:Color("overheal"))
    self.overhealCap:SetPoint("TOPRIGHT")
    self.overhealCap:SetPoint("BOTTOMRIGHT")
    self.overhealCap:SetWidth(3)
    self.overhealCap:Hide()
    if self.eventsOn then self:UnitEvents(HEAL_EVENTS) end
  end

  -- mana cost while casting, clipped to the power bar
  if L.castCost and self.power and not self.costBar then
    local clip = CreateFrame("Frame", nil, self.power)
    clip:SetAllPoints(self.power)
    clip:SetClipsChildren(true)
    clip:SetFrameLevel(self.power:GetFrameLevel() + 1)
    clip:Hide()
    self.costClip = clip
    local bar = CreateFrame("StatusBar", nil, clip)
    bar:SetStatusBarTexture(Theme.media.statusbar)
    bar:SetStatusBarColor(Theme:Color("manaCost"))
    bar:SetReverseFill(true)
    self.costBar = bar
    local edge = bar:CreateTexture(nil, "OVERLAY")
    edge:SetColorTexture(Theme:Color("manaCostEdge"))
    edge:SetPoint("TOPLEFT", bar:GetStatusBarTexture(), "TOPLEFT")
    edge:SetPoint("BOTTOMLEFT", bar:GetStatusBarTexture(), "BOTTOMLEFT")
    edge:SetWidth(2)
    self.costText = Theme:CreateFontString(textLayer, 10)
    self.costText:SetJustifyH("LEFT")
    if self.eventsOn then self:UnitEvents(CAST_EVENTS) end
  end

  if L.combo and not self.comboRow then self:BuildComboRow() end
end

-- A new layout from the settings page (sizes, texts, parts, aura counts).
-- Resizes a secure frame: the caller runs it out of combat.
function Mixin_:SetLayout(L)
  self:BuildParts(L)
  for key, row in pairs(self.auraRows) do
    local cfg = L[key]
    if cfg then
      row.cfg = cfg
      -- the game-drawn row (auras hidden from addons) was built from the old
      -- cfg: drop it so it is rebuilt with the new count and width
      if type(row.box) == "table" then -- false = the game row isn't available here
        self:HideAuraBox(row)
        auraBoxes[row.box] = nil
        row.box = nil
      end
      for i = cfg.max + 1, #row.icons do row.icons[i]:Hide() end
      for i, icon in ipairs(row.icons) do self:PlaceAuraIcon(row, i, icon) end -- size / position may have changed
    end
  end
  self:ApplyLayout(L)
  if not L.castCost or (L.power or 0) <= 0 then self:SetCastCost(nil) end
  self:UpdateAll()
end

--------------------------------------------------------------------------
-- Factory
--------------------------------------------------------------------------

-- A group header hands its tiles a new unit when the roster changes.
function Mixin_:SetUnit(unit)
  if not unit or unit == self.unit then return end
  self.unit = unit
  self:UnitChanged()
  self:UnregisterAllEvents()
  self:RegisterEvents()
  self:UpdateAll()
end

function UnitFrame:Create(unit, layout, parent)
  local f = CreateFrame("Button", nil, parent or UIParent, "SecureUnitButtonTemplate")
  f:SetAttribute("unit", unit)
  f:SetAttribute("*type1", "target")
  f:SetAttribute("*type2", "togglemenu")
  f:RegisterForClicks("AnyUp")
  self:Attach(f, unit, layout)
  RegisterUnitWatch(f)
  f:SyncVisibility() -- frames start shown; hide target/party/etc. until they exist
  return f
end

-- A tile a SecureGroupHeader made (GroupFrames): same look, but the header
-- owns its unit, size and visibility. Safe in combat (only regions, scripts
-- and events; ApplyLayout skips the protected resize).
function UnitFrame:AttachToHeader(f, layout)
  f.grouped = true
  self:Attach(f, f:GetAttribute("unit") or "player", layout)
  f:HookScript("OnAttributeChanged", function(self, name, value)
    if name == "unit" and value then ns:SafeCall("UnitFrame:tile", self.SetUnit, self, value) end
  end)
  -- hover: the unit's tooltip, as for a player in the world (the Tooltips
  -- module draws it as the Shards unit card, with where they are); placed
  -- beside the tile by the default anchor, ended by Tips when the cursor leaves
  f:HookScript("OnEnter", function(self)
    local unit = self.unit
    if not unit or not ns.Compat.Plain(UnitExists(unit)) then return end
    GameTooltip_SetDefaultAnchor(GameTooltip, self)
    GameTooltip:SetUnit(unit)
  end)
  f:HookScript("OnLeave", function(self)
    if GameTooltip:IsOwned(self) then GameTooltip:Hide() end
  end)
  f:UpdateAll()
  return f
end

-- Sample tiles for preview mode: never follow a live unit.
function UnitFrame:CreatePreviewTile(unit, layout, parent)
  local f = CreateFrame("Button", nil, parent or UIParent, "SecureUnitButtonTemplate")
  f.previewOnly = true
  f:SetAttribute("unit", unit)
  self:Attach(f, unit, layout)
  f:UnregisterAllEvents() -- preview data only
  f:Hide()
  return f
end

-- Every live unit frame and group tile (not preview tiles): click casting
-- dresses them all. UNIT_FRAME_ADDED (frame) fires for each new one.
UnitFrame.all = {}

-- the frames a skin draws: unit -> the frame of the look (Core/Look.lua); party and raid: "tile"
local SKINNED = { player = "unit", target = "unit", targettarget = "small", focus = "small", pet = "small" }

function UnitFrame:Attach(f, unit, layout)
  Mixin(f, Mixin_)
  if not f.previewOnly then
    table.insert(self.all, f)
    ns:FireCallback("UNIT_FRAME_ADDED", f)
  end
  f.unit = unit
  f.state = {}
  f.parts = {} -- marked by events, drawn before the next frame (Queue)
  f.auraRows = {}
  if layout.debuffs then f.auraRows.debuffs = { cfg = layout.debuffs, icons = {}, list = {} } end
  if layout.buffs then f.auraRows.buffs = { cfg = layout.buffs, icons = {}, list = {} } end
  if layout.long then f.auraRows.long = { cfg = layout.long, icons = {}, list = {} } end
  if not InCombatLockdown() then f:SetFrameStrata("LOW") end -- a header tile can be born in combat

  f.health = Theme:CreateStatusBar(f, true)
  local kind = (f.grouped or f.previewOnly) and "tile" or SKINNED[unit]
  if kind then f.art = ns.Look:Frame(f, kind, f.health, f.health, layout.health, unit ~= "player") end
  if f.art then
    ns.Look:Bar(f.health)
    f.health.shadow:Hide() -- the frame has its own
  end
  f.health:SetStatusBarColor(Theme:Color("healthFill")) -- until the first render
  if ns.BarFX then ns.BarFX.SetKind(f.health, "sheen") end -- a calm shine drifting along
  f.ring = f.art and f.art:Ring() or Theme:CreateRing(f.health)

  local textLayer = CreateFrame("Frame", nil, f)
  textLayer:SetAllPoints()
  textLayer:SetFrameLevel(f.health:GetFrameLevel() + 3)
  f.textLayer = textLayer
  f.nameText = Theme:CreateFontString(textLayer, layout.nameSize)
  f.nameText:SetJustifyH("LEFT")
  f.nameText:SetWordWrap(false)
  f.valueLeft = Theme:CreateFontString(textLayer, layout.valueSize)
  f.valueLeft:SetJustifyH("LEFT")
  f.valueRight = Theme:CreateFontString(textLayer, layout.valueSize)
  f.valueRight:SetJustifyH("RIGHT")

  if layout.tag then
    f.tagText = Theme:CreateFontString(textLayer, 10)
    f.tagText:SetTextColor(Theme:Color("warning"))
    f.tagIcon = textLayer:CreateTexture(nil, "OVERLAY")
    f.tagIcon:Hide()
  end
  if layout.combat then
    f.combatIcon = textLayer:CreateTexture(nil, "OVERLAY")
    f.combatIcon:SetTexture(COMBAT_ICON)
    f.combatIcon:SetTexCoord(0.5, 1, 0, 0.49)
    f.combatIcon:Hide()
    -- rested: zZ, the same mark the minimap shows
    f.restIcon = Theme:CreateFontString(textLayer, 10)
    f.restIcon:SetShadowOffset(1, -1)
    f.restIcon:SetShadowColor(0, 0, 0, 1)
    f.restIcon:SetText("zZ")
    f.restIcon:SetTextColor(Theme:Color("plateCast"))
    f.restIcon:Hide()
  end

  f:BuildParts(layout)
  f:ApplyLayout(layout)
  f:SetScript("OnEvent", function(self, ...) ns:SafeCall("UnitFrame:" .. unit, self.OnEvent, self, ...) end)
  f:SetScript("OnShow", function(self)
    self:ListenRange()
    ns:SafeCall("UnitFrame:" .. unit .. ":OnShow", self.UpdateAll, self)
  end)
  f:HookScript("OnHide", f.ListenRange)
  f:RegisterEvents()
  return f
end
