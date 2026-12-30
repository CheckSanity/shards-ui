local ns = Shards -- the core's namespace (this file is part of a load-on-demand pack)

-- One Shards nameplate (design board "Nameplates · design & prototype").
-- Drawn on top of Blizzard's plate frame (which keeps clicking, tab and
-- soft-targeting); Blizzard's own drawing is hidden by the module.
--
--   auras (your debuffs)   [▪][▪][▪]
--   name row               ◆ Bloodscalp Mystic 41      (raid mark left of the bar)
--   health                 [███████████░░░░░] 64%      (ring: target / threat / mouse)
--   combo points           [▬][▬][▬][ ][ ]           (your target only)
--   cast bar               [██████░░░░░░░░░░]
--   cast text              Healing Wave      » Bloodscalp Axe
--
-- Values may be secret on this client: they go straight to widgets
-- (StatusBar values, FontString text); logic only uses Plain().

local Theme = ns.Theme
local Plain = ns.Compat.Plain

local Plate = {}
ns.Plate = Plate

local PlateMixin = {}

local RAID_ICONS = [[Interface\TargetingFrame\UI-RaidTargetingIcons]]
local MAX_AURAS = 8
local SHORT_BUFF = 60 -- seconds: an enemy's buff up to this long is news (a shield, a cooldown), a longer one is not
-- yours, with those the game keeps for nameplates only (left out unless asked for)
local MY_DEBUFFS = "HARMFUL|PLAYER|INCLUDE_NAME_PLATE_ONLY"
local COMBO_HEIGHT, COMBO_GAP = 3, 2 -- combo pips under the health bar
local RIM_UNDER, RIM_SIDE = 3, 6 -- what a skin's frame round the target's bar takes below it and at its ends

local function formatLeft(left)
  if left < 10 then return ("%.0f"):format(math.max(left, 0)) end
  return tostring(math.floor(left + 0.5))
end

--------------------------------------------------------------------------
-- Creation
--------------------------------------------------------------------------

local function createAura(parent)
  local a = CreateFrame("Frame", nil, parent)
  a.tex = a:CreateTexture(nil, "ARTWORK")
  a.tex:SetAllPoints() -- no border: rounded look comes from the shadow
  a.tex:SetTexCoord(0.1, 0.9, 0.1, 0.9)
  a.bg = a:CreateTexture(nil, "BACKGROUND")
  a.bg:SetAllPoints()
  local vr, vg, vb = Theme:Color("void")
  a.bg:SetColorTexture(vr, vg, vb, 0.9)
  a.bg:Hide()
  Theme:CreateShadow(a, 1)
  a.cd = CreateFrame("Cooldown", nil, a, "CooldownFrameTemplate")
  a.cd:SetAllPoints(a.tex)
  a.cd:SetDrawEdge(false)
  if a.cd.SetHideCountdownNumbers then a.cd:SetHideCountdownNumbers(true) end
  a.cd:SetReverse(true)
  local over = CreateFrame("Frame", nil, a)
  over:SetAllPoints()
  over:SetFrameLevel(a.cd:GetFrameLevel() + 2)
  a.timer = Theme:CreateFontString(over, 9, "OVERLAY", "OUTLINE")
  a.timer:SetPoint("BOTTOM", 0, -1)
  a.stack = Theme:CreateFontString(over, 8, "OVERLAY", "OUTLINE")
  a.stack:SetPoint("TOPRIGHT", 1, 1)
  a:Hide()
  return a
end

function Plate.Create(parent)
  local f = CreateFrame("Frame", nil, parent)
  Mixin(f, PlateMixin)
  f:SetSize(120, 8)
  f:EnableMouse(false) -- clicks belong to Blizzard's plate

  f.health = Theme:CreateStatusBar(f, true)
  f.health:SetPoint("CENTER")
  f.health:SetSize(120, 8)
  if f.health.bg then f.health.bg:SetColorTexture(0, 0, 0, 0.4) end -- see-through track, no edge

  f.hpText = Theme:CreateFontString(f.health, 9, "OVERLAY", "OUTLINE")
  f.hpText:SetPoint("RIGHT", -3, 0)

  -- name row: [mark] name level
  f.nameRow = CreateFrame("Frame", nil, f)
  f.nameRow:SetSize(1, 14)
  f.nameRow:SetPoint("BOTTOM", f.health, "TOP", 0, 2)
  f.name = Theme:CreateFontString(f.nameRow, 11)
  f.name:SetWordWrap(false)
  f.level = Theme:CreateFontString(f.nameRow, 10, "OVERLAY", "")
  f.mark = f.nameRow:CreateTexture(nil, "OVERLAY")
  f.mark:SetSize(6, 6)
  f.mark:SetTexture(Theme.media.flat)
  if f.mark.SetRotation then f.mark:SetRotation(math.pi / 4) end
  f.mark:Hide()
  -- D · Quiet: small dots instead of rings (white = your target, amber = threat)
  local function dot(r, g, b)
    local t = f.nameRow:CreateTexture(nil, "OVERLAY")
    t:SetSize(6, 6)
    t:SetTexture([[Interface\CHARACTERFRAME\TempPortraitAlphaMask]])
    t:SetVertexColor(r, g, b)
    t:Hide()
    return t
  end
  f.targetDot = dot(Theme:Color("focus"))
  f.threatDot = dot(Theme:Color("warning"))

  f.raid = f:CreateTexture(nil, "OVERLAY")
  f.raid:SetSize(16, 16)
  f.raid:SetPoint("RIGHT", f.health, "LEFT", -4, 0)
  f.raid:SetTexture(RAID_ICONS)
  f.raid:Hide()

  -- your combo points (target plate only), right under the health bar
  f.combo = ns.Combo.CreateRow(f)
  f.combo:SetPoint("TOP", f.health, "BOTTOM", 0, -COMBO_GAP)

  -- cast bar + text (under the combo points when they show: AnchorCast)
  f.cast = Theme:CreateStatusBar(f, false)
  f.cast:SetPoint("TOP", f.health, "BOTTOM", 0, -2)
  f.cast:SetHeight(3)
  if f.cast.bg then f.cast.bg:SetColorTexture(0, 0, 0, 0.35) end
  f.cast:Hide()
  f.castName = Theme:CreateFontString(f, 9, "OVERLAY", "")
  f.castName:SetPoint("TOPLEFT", f.cast, "BOTTOMLEFT", 0, -1)
  f.castName:SetJustifyH("LEFT")
  f.castName:SetWordWrap(false)
  f.castTarget = Theme:CreateFontString(f, 9, "OVERLAY", "", "medium")
  f.castTarget:SetPoint("TOPRIGHT", f.cast, "BOTTOMRIGHT", 0, -1)
  f.castTarget:SetTextColor(Theme:Color("textSecondary"))
  f.castName:Hide()
  f.castTarget:Hide()
  -- spell icon left of the cast bar and its text (setting: castIcon)
  f.castIcon = f:CreateTexture(nil, "OVERLAY")
  f.castIcon:SetSize(14, 14)
  f.castIcon:SetPoint("TOPRIGHT", f.cast, "TOPLEFT", -3, 0)
  f.castIcon:SetTexCoord(0.1, 0.9, 0.1, 0.9)
  f.castIcon:Hide()
  f.cast:SetScript("OnUpdate", function(bar, elapsed) f:OnCastUpdate(elapsed) end)

  -- your debuffs, above the name
  f.auras = {} -- our own icons, made when one is needed (PlateMixin:Aura)
  f.auraRow = CreateFrame("Frame", nil, f)
  f.auraRow:SetSize(1, 18)
  f.auraRow:SetPoint("BOTTOM", f.nameRow, "TOP", 0, 2)

  return f
end

--------------------------------------------------------------------------
-- Layout: size by kind (normal, target, minor, name only)
--------------------------------------------------------------------------

-- opts: module settings; kind: "normal" | "minor" | "name"
function PlateMixin:Layout(opts, isTarget, kind)
  self.opts, self.isTarget, self.kind = opts, isTarget, kind
  local nameOnly = kind == "name"
  local w, h = opts.width, opts.height
  if kind == "minor" then
    w, h = math.floor(opts.width * (opts.minorWidth or 0.6) + 0.5), math.max(4, opts.height - 3)
  elseif isTarget then
    w, h = math.floor(opts.width * opts.targetScale + 0.5), math.floor(opts.height * opts.targetScale + 0.5)
  end
  self.w = w
  self:SetSize(w, nameOnly and 14 or h)
  self.health:SetSize(w, h)
  self.health:SetShown(not nameOnly)
  self:Dress(not nameOnly and h or nil, isTarget)
  self.cast:SetWidth(w)
  self.cast:SetHeight(isTarget and 4 or 3)
  self.castName:SetWidth(w * 0.62)

  local size = nameOnly and 12 or (isTarget and 14 or 12)
  local font = Theme:Font()
  if self.nameFont ~= font or self.nameSize ~= size then
    self.nameFont, self.nameSize = font, size
    self.name:SetFont(font, size, "") -- no outline: a soft shadow
    self.name:SetShadowOffset(0, -1)
    self.name:SetShadowColor(0, 0, 0, 0.9)
  end
  self.nameRow:ClearAllPoints()
  if nameOnly then
    self.nameRow:SetPoint("CENTER", self, "CENTER", 0, 0)
  else
    self.nameRow:SetPoint("BOTTOM", self.health, "TOP", 0, 2)
  end
  self.name:SetWidth(0)
  local maxName = w + 40
  if (Plain(self.name:GetStringWidth()) or 0) > maxName then self.name:SetWidth(maxName) end
  self:LayoutNameRow()
end

-- The skin's frame: one with ends for your target, a thin rim for the others, so that a crowd stays
-- readable. h: the bar's height; nil: no frame. Each is built on the first plate that needs it, then
-- shown and hidden.
function PlateMixin:Dress(h, isTarget)
  local kind = h and (isTarget and "small" or "plate")
  self.arts = self.arts or {}
  if kind and self.arts[kind] == nil then
    self.arts[kind] = ns.Look:Frame(self, kind, self.health, self.health, h) or false
  end
  local art = kind and self.arts[kind] or nil
  if art then art:Fit(self.health, self.health, h) end
  if self.art == art then return end
  if self.art then self.art:Hide() end
  if art then art:Show() end
  self.art = art
  local on = art ~= nil and isTarget or false -- the target's reaches further
  self.framed = on
  self.health.shadow:SetShown(not art) -- the frame has its own
  ns.Look:Fill(self.health, art ~= nil)
  self:ApplyFill()
  self.combo:ClearAllPoints()
  self.combo:SetPoint("TOP", self.health, "BOTTOM", 0, -COMBO_GAP - (on and RIM_UNDER or 0))
  self.castAbove = nil
  self:AnchorCast()
end

-- centre [mark] name level as one group
function PlateMixin:LayoutNameRow()
  local nw = Plain(self.name:GetStringWidth())
  self.mark:ClearAllPoints()
  self.name:ClearAllPoints()
  self.level:ClearAllPoints()
  self.targetDot:ClearAllPoints()
  self.threatDot:ClearAllPoints()
  if nw then
    -- centre [target dot][mark] name level [threat dot] as one group
    local tw = self.targetDot:IsShown() and 10 or 0
    local mw = self.mark:IsShown() and 15 or 0
    local lw = self.level:IsShown() and ((Plain(self.level:GetStringWidth()) or 0) + 4) or 0
    local hw = self.threatDot:IsShown() and 10 or 0
    self.nameRow:SetWidth(math.max(tw + mw + nw + lw + hw, 1))
    self.targetDot:SetPoint("LEFT", self.nameRow, "LEFT", 0, 0)
    self.mark:SetPoint("LEFT", self.nameRow, "LEFT", tw, 0)
    self.name:SetPoint("LEFT", self.nameRow, "LEFT", tw + mw, 0)
  else
    -- secret name (no width): centre the name, hang the rest off it
    self.nameRow:SetWidth(1)
    self.name:SetPoint("CENTER", self.nameRow, "CENTER")
    self.mark:SetPoint("RIGHT", self.name, "LEFT", -4, 0)
    self.targetDot:SetPoint("RIGHT", self.name, "LEFT", self.mark:IsShown() and -14 or -4, 0)
  end
  self.level:SetPoint("LEFT", self.name, "RIGHT", 4, 0)
  if self.level:IsShown() then
    self.threatDot:SetPoint("LEFT", self.level, "RIGHT", 4, 0)
  else
    self.threatDot:SetPoint("LEFT", self.name, "RIGHT", 4, 0)
  end
  -- raid mark: left of the bar, or of the name on name-only plates
  self.raid:ClearAllPoints()
  if self.kind == "name" then
    self.raid:SetPoint("RIGHT", self.name, "LEFT", -4, 0)
  else
    self.raid:SetPoint("RIGHT", self.health, "LEFT", -4 - (self.framed and RIM_SIDE or 0), 0)
  end
end

--------------------------------------------------------------------------
-- Content
--------------------------------------------------------------------------

-- colours for this unit: health fill (deep tint) and name (lifted)
function Plate.UnitColors(unit, opts)
  -- players: their class colour, softened (a little grey, then darkened;
  -- more grey than this and enemy players read as "tapped")
  if Plain(UnitIsPlayer(unit)) and opts.classColors ~= false then
    local _, classFile = UnitClass(unit)
    local r, g, b = Theme:ClassColor(Plain(classFile))
    local mr, mg, mb = r * 0.8 + 0.2 * 0.45, g * 0.8 + 0.2 * 0.45, b * 0.8 + 0.2 * 0.45
    local fr, fg, fb = mr * 0.7, mg * 0.7, mb * 0.7
    local nr, ng, nb = Theme:Lighten(0.35, mr, mg, mb)
    return fr, fg, fb, nr, ng, nb
  end
  local key
  if Plain(UnitIsTapDenied and UnitIsTapDenied(unit)) then
    key = "plateTapped"
  else
    local reaction = ns.Compat.Reaction(unit) -- attackable friends read as hostile
    if reaction and reaction >= 5 then key = "plateFriendly"
    elseif reaction == 4 then key = "plateNeutral"
    else key = "plateHostile" end
  end
  local fr, fg, fb = Theme:Color(key)
  local nr, ng, nb = Theme:Color(key .. "Name")
  return fr, fg, fb, nr, ng, nb
end

-- name, level, mark and colours; the caller lays the plate out afterwards (Layout)
function PlateMixin:UpdateName()
  local unit = self.unit
  self.name:SetText(UnitName(unit)) -- may be secret: straight to the widget
  local fr, fg, fb, nr, ng, nb = Plate.UnitColors(unit, self.opts)
  self.fill = { fr, fg, fb } -- health events only move the bar
  self:ApplyFill()
  self.name:SetTextColor(nr, ng, nb)

  -- level by difficulty; "??" for bosses and far higher mobs
  local level = Plain(UnitLevel(unit))
  if self.kind == "name" or self.opts.showLevel == false then
    self.level:Hide()
  elseif level and level < 0 then
    self.level:SetText("??")
    self.level:SetTextColor(Theme:Color("danger"))
    self.level:Show()
  elseif level then
    self.level:SetText(level)
    local c = GetCreatureDifficultyColor and GetCreatureDifficultyColor(level)
    if c then self.level:SetTextColor(c.r, c.g, c.b) else self.level:SetTextColor(Theme:Color("textSecondary")) end
    self.level:Show()
  else
    pcall(self.level.SetFormattedText, self.level, "%d", UnitLevel(unit)) -- secret level: shown as is
    self.level:SetTextColor(Theme:Color("textSecondary"))
    self.level:Show()
  end

  -- classification mark (elite / rare / boss)
  local class = Plain(UnitClassification(unit))
  -- classification icon (gold wing = elite, silver = rare, skull = boss)
  if self.kind ~= "name" and self.opts.showMark ~= false then
    Theme:SetClassificationIcon(self.mark, class, 12)
  else
    self.mark:Hide()
  end
end

function PlateMixin:UpdateHealth()
  if self.kind == "name" then return end
  self.health:SetValue(UnitHealth(self.unit))
  if self.showHp then
    self.hpText:SetFormattedText("%.0f%%", UnitHealthPercent(self.unit, true, CurveConstants.ScaleTo100))
  end
end

-- the maximum too, and whether the number shows: a new unit, or it became your target
function PlateMixin:ResetHealth()
  if self.kind == "name" then return end
  local mode = self.opts.healthText
  self.showHp = mode == "all" or (mode == "target" and self.isTarget) or false
  self.hpText:SetShown(self.showHp)
  self.health:SetMinMaxValues(0, UnitHealthMax(self.unit))
  self:UpdateHealth()
end

function PlateMixin:UpdateRaidIcon()
  local index = self.opts.raidMarks ~= false and Plain(GetRaidTargetIndex(self.unit))
  if index and SetRaidTargetIconTexture then
    SetRaidTargetIconTexture(self.raid, index)
    self.raid:Show()
  else
    self.raid:Hide()
  end
end

-- D · Quiet: no rings. Your target: brighter, larger bar (no dot);
-- threat on you: amber dot after the name (half strength while it is
-- about to change); mouse over: a slightly brighter bar. Threat events come all the
-- time in a fight: only what changed is drawn.
function PlateMixin:UpdateRing(threat, mouseOver)
  local dot = self.kind ~= "name" and threat ~= nil
  if self.threatDot:IsShown() ~= dot then
    self.threatDot:SetShown(dot)
    self:LayoutNameRow()
  end
  if self.threat ~= threat then
    self.threat = threat
    self.threatDot:SetAlpha(threat == "warn" and 0.5 or 1)
  end
  if self.mouseOver ~= mouseOver then
    self.mouseOver = mouseOver
    self:ApplyFill()
  end
end

function PlateMixin:ApplyFill()
  local c = self.fill
  if not c then return end
  local lift = self.isTarget and 0.22 or (self.mouseOver and 0.1 or 0)
  self.health:SetStatusBarColor(Theme:Lighten(lift, c[1], c[2], c[3]))
end

--------------------------------------------------------------------------
-- Combo points: the module finds your target's plate and passes the count
-- (ns.Combo.ForTarget; may be secret). nil hides the row.
--------------------------------------------------------------------------

function PlateMixin:SetCombo(points, max)
  local row = self.combo
  if type(points) == "nil" or self.kind == "name" then -- type(): points may be secret
    row:Hide()
  else
    local w = self.w or 120
    row:SetSize(w, COMBO_HEIGHT)
    ns.Combo.Place(row, max, w, COMBO_HEIGHT, 2)
    ns.Combo.Paint(row, points, max)
    row:Show()
  end
  self:AnchorCast()
end

-- the cast bar sits under the combo points while they show
function PlateMixin:AnchorCast()
  local above = self.combo:IsShown() and self.combo or self.health
  if self.castAbove == above then return end
  self.castAbove = above
  self.cast:ClearAllPoints()
  self.cast:SetPoint("TOP", above, "BOTTOM", 0, -2 - (self.framed and above == self.health and RIM_UNDER or 0))
end

--------------------------------------------------------------------------
-- Cast bar
--------------------------------------------------------------------------

local function castInfo(unit)
  local channel = false
  local name, text, texture, startMS, endMS, _, castID, notInterruptible = UnitCastingInfo(unit)
  if type(name) == "nil" and UnitChannelInfo then
    name, text, texture, startMS, endMS, _, notInterruptible = UnitChannelInfo(unit)
    channel = true
  end
  if type(name) == "nil" then return nil end
  return {
    name = name, text = text, texture = texture, startMS = startMS, endMS = endMS,
    locked = notInterruptible, channel = channel, -- locked: may be secret
  }
end

-- an interrupted cast stays on the plate this long (full red bar, "Interrupted"),
-- then fades; a cast that finished just goes
local INTERRUPT_HOLD, INTERRUPT_FADE = 1.0, 0.3

function PlateMixin:UpdateCast(event)
  if self.kind == "name" or self.opts.castBar == false then self:StopCast() return end
  if event == "UNIT_SPELLCAST_INTERRUPTED" and self.cast:IsShown() and not self.castHeld then
    self:ShowInterrupted()
    return
  end
  local info = castInfo(self.unit)
  if not info then
    -- the STOP that follows an interrupt must not take the red bar away
    if not self.castHeld then self:StopCast() end
    return
  end
  self:EndHold() -- a new cast replaces the interrupted one
  local cast = self.cast
  cast:SetStatusBarColor(Theme:ColorIf(info.locked, "plateLocked", "plateCast"))
  local s, e = Plain(info.startMS), Plain(info.endMS)
  self.castChannel = info.channel
  if s and e and e > s then
    self.castStart, self.castEnd = s / 1000, e / 1000
    cast:SetMinMaxValues(0, self.castEnd - self.castStart)
  else
    -- secret timing: let the game drive the bar when it can, otherwise a full bar
    self.castStart, self.castEnd = nil, nil
    local ok = false
    if cast.SetTimerDuration and UnitCastingDuration then
      ok = pcall(function()
        local d = info.channel and UnitChannelDuration and UnitChannelDuration(self.unit) or UnitCastingDuration(self.unit)
        local dir = info.channel and Enum and Enum.StatusBarTimerDirection and Enum.StatusBarTimerDirection.RemainingTime
        cast:SetTimerDuration(d, nil, dir)
      end)
    end
    if not ok then cast:SetMinMaxValues(0, 1); cast:SetValue(1) end
  end
  self.castName:SetText(info.name)
  -- the icon may be secret: straight to the texture
  if self.opts.castIcon and type(info.texture) ~= "nil" and pcall(self.castIcon.SetTexture, self.castIcon, info.texture) then
    self.castIcon:Show()
  else
    self.castIcon:Hide()
  end
  cast:Show()
  self.castName:Show()
  self:UpdateCastTarget()
end

-- who the cast is aimed at (also when the caster turns to someone else meanwhile)
function PlateMixin:UpdateCastTarget()
  if not self.cast:IsShown() or self.castHeld then return end
  if self.opts.castTarget == false then self.castTarget:Hide() return end
  local target = UnitName(self.unit .. "target")
  if type(target) ~= "nil" then
    self.castTarget:SetFormattedText("» %s", target)
  else
    self.castTarget:SetText("")
  end
  self.castTarget:Show()
end

function PlateMixin:OnCastUpdate()
  local now = GetTime()
  if self.castHeld then
    local left = self.castHeld - now
    if left <= 0 then self:StopCast() return end
    local a = left < INTERRUPT_FADE and left / INTERRUPT_FADE or 1
    self.cast:SetAlpha(a)
    self.castName:SetAlpha(a)
    self.castIcon:SetAlpha(a)
    return
  end
  if not self.castStart then return end
  if now >= self.castEnd then self:StopCast() return end
  local done = now - self.castStart
  self.cast:SetValue(self.castChannel and (self.castEnd - now) or done)
end

-- the cast was interrupted: freeze the bar full and red, say so, hold it
function PlateMixin:ShowInterrupted()
  local cast = self.cast
  self.castStart, self.castEnd = nil, nil
  if cast.ClearTimerDuration then pcall(cast.ClearTimerDuration, cast) end
  cast:SetMinMaxValues(0, 1)
  cast:SetValue(1)
  cast:SetStatusBarColor(Theme:Color("failed"))
  self.castName:SetText(INTERRUPTED or "Interrupted")
  self.castName:SetTextColor(Theme:Color("failed"))
  self.castName:Show()
  self.castTarget:Hide()
  self.castHeld = GetTime() + INTERRUPT_HOLD + INTERRUPT_FADE
end

function PlateMixin:EndHold()
  if not self.castHeld then return end
  self.castHeld = nil
  self.cast:SetAlpha(1)
  self.castName:SetAlpha(1)
  self.castIcon:SetAlpha(1)
  self.castName:SetTextColor(Theme:Color("text"))
end

function PlateMixin:StopCast()
  self:EndHold()
  self.castStart, self.castEnd = nil, nil
  self.cast:Hide()
  self.castName:Hide()
  self.castTarget:Hide()
  self.castIcon:Hide()
end

--------------------------------------------------------------------------
-- Your debuffs
--------------------------------------------------------------------------

local function auraOnUpdate(a, elapsed)
  a.elapsed = (a.elapsed or 0) + elapsed
  if a.elapsed < 0.2 then return end
  a.elapsed = 0
  local left = a.expires - GetTime()
  a.timer:SetText((left > 0 and left < 60) and formatLeft(left) or "") -- time only in the last minute
end

--------------------------------------------------------------------------
-- The game's AuraContainer (newer engine): it fills itself from the unit's
-- auras, secret or not, so addon code never reads secret aura data; our look
-- on its buttons. A box makes 10 buttons per group at once and frames are never
-- freed: plates take one only while their unit may have auras, and give it back.
--------------------------------------------------------------------------

-- clicks and the camera belong to the world and Blizzard's plate: a frame of
-- ours on a plate never takes the mouse (an invisible strip that does blocks
-- camera drags and mouseover over every mob in a fight)
local function noMouse(frame)
  if not frame then return end
  if frame.SetMouseClickEnabled then pcall(frame.SetMouseClickEnabled, frame, false) end
  if frame.SetMouseMotionEnabled then pcall(frame.SetMouseMotionEnabled, frame, false) end
  if frame.EnableMouse then pcall(frame.EnableMouse, frame, false) end
end

local function initAuraButton(button, size, kind)
  ns:SafeCall("Plate:AuraButton", function()
    button:SetSize(size, size)
    noMouse(button)
    -- and whatever the game's template put inside it
    for _, child in ipairs({ button:GetChildren() }) do noMouse(child) end
    -- no border: a soft shadow only (debuffs on friends are not tinted red)
    Theme:CreateShadow(button, 1)
    local icon = button:CreateTexture(nil, "BORDER")
    icon:SetAllPoints()
    icon:SetTexCoord(0.1, 0.9, 0.1, 0.9)
    button:SetIcon(icon)
    local cd = CreateFrame("Cooldown", nil, button, "CooldownFrameTemplate")
    cd:SetAllPoints(icon)
    cd:SetDrawEdge(false)
    cd:SetReverse(true)
    if cd.SetHideCountdownNumbers then cd:SetHideCountdownNumbers(true) end
    button:SetDurationCooldown(cd)
    local over = CreateFrame("Frame", nil, button)
    over:SetAllPoints()
    over:SetFrameLevel(cd:GetFrameLevel() + 2)
    local count = Theme:CreateFontString(over, 8, "OVERLAY", "OUTLINE")
    count:SetPoint("TOPRIGHT", 1, 1)
    button:SetApplicationCount(count, {})
    local time = Theme:CreateFontString(over, 9, "OVERLAY", "OUTLINE")
    time:SetPoint("BOTTOM", 0, -1)
    button:SetDurationText(time, {})
    if kind == "buff" and Enum.CustomAuraButtonDispelTypeTextureStyle and Enum.CustomAuraButtonDispelTypeStealableFilter then
      -- buffs you can purge or steal: the dispel green edge
      local edge = button:CreateTexture(nil, "BACKGROUND", nil, 1)
      edge:SetAllPoints()
      edge:SetColorTexture(Theme:Color("dispel"))
      button:AddDispelTypeTexture(edge, {
        style = Enum.CustomAuraButtonDispelTypeTextureStyle.PreserveAsset,
        showWhenHelpful = true, showWithoutDispelType = true,
        stealableFilter = Enum.CustomAuraButtonDispelTypeStealableFilter.Stealable,
      })
    end
  end)
end

-- how a box is built: whose plate, which buffs, how many, how big
local function boxKey(friendly, opts)
  return (friendly and "f" or "e") .. ":" .. (opts.enemyBuffs or "short") .. ":"
    .. math.min(opts.maxDebuffs or 5, MAX_AURAS) .. ":" .. (opts.debuffSize or 18)
end

local freeBoxes = {} -- [key] = boxes no plate uses now; false: this client has none, the old way
local boxParking     -- hidden: a box shows itself again on aura changes

local function createBox(key, friendly, opts)
  local size, max = opts.debuffSize or 18, math.min(opts.maxDebuffs or 5, MAX_AURAS)
  local buffs = opts.enemyBuffs or "short"
  boxParking = boxParking or CreateFrame("Frame")
  boxParking:Hide()
  local ok, box = pcall(CreateFrame, "AuraContainer", nil, boxParking, "CustomAuraContainerTemplate")
  if not ok or not box then
    freeBoxes[key] = false
    return nil
  end
  noMouse(box)
  pcall(function()
    box:SetFlowLayoutAnchorPoint("BOTTOMLEFT")
    box:SetFlowLayoutGrowthDirection(1, 1)
    box:SetFlowLayoutPadding(0, 0, 0, 0)
  end)
  local n, failed = 0, false
  local function group(filter, kind, only)
    n = n + 1
    local options = {
      maxFrameCount = max,
      candidateFilters = only, -- checked by the game, so it works on hidden auras too
      layout = { elementSpacing = 2, lineSpacing = 2, groupSpacing = 2 },
      sortMethod = AuraContainerSortMethod and AuraContainerSortMethod.ExpirationOnly,
      sortDirection = AuraContainerSortDirection and AuraContainerSortDirection.Normal,
      initializeFrame = function(button) initAuraButton(button, size, kind) end,
    }
    local ok = ns:SafeCall("Plate:AuraGroup", box.AddAuraGroup, box, "ShardsGroup" .. n, filter, options)
    if not ok then failed = true end
  end
  if friendly then
    group("HARMFUL", "debuffOnFriend")
    group("HELPFUL|PLAYER", "mine")
  else
    group(MY_DEBUFFS, "mine")
    if buffs == "short" then
      group("HELPFUL", "buff", { maxDuration = SHORT_BUFF }) -- endless ones are out too
    elseif buffs == "removable" then
      -- magic, then what else you can take off (an enrage): one group can't ask for either
      group("HELPFUL", "buff", { includeDispelTypes = { Magic = true } })
      group("HELPFUL", "buff", { isStealable = true, excludeDispelTypes = { Magic = true } })
    elseif buffs == "all" then
      group("HELPFUL", "buff")
    end
  end
  if failed then
    -- the game refused a group: log it (above) and use the old way
    box:Hide()
    freeBoxes[key] = false
    return nil
  end
  return box
end

-- this plate's box: the one it has, a free one, or a new one; nil: none here
function PlateMixin:AuraBox(friendly)
  local key = boxKey(friendly, self.opts)
  if self.auraBox and self.auraBoxKey == key then return self.auraBox end
  self:ReleaseAuraBox()
  local free = freeBoxes[key]
  if free == false then return nil end
  local box = free and table.remove(free) or createBox(key, friendly, self.opts)
  if not box then return nil end
  box:SetParent(self.auraRow)
  self.auraBox, self.auraBoxKey, self.auraBoxW = box, key, nil
  return box
end

function PlateMixin:ReleaseAuraBox()
  local box = self.auraBox
  if not box then return end
  box:Hide()
  if box.SetEnabled then pcall(box.SetEnabled, box, false) end
  box:SetParent(boxParking)
  local key = self.auraBoxKey
  if not freeBoxes[key] then freeBoxes[key] = {} end
  table.insert(freeBoxes[key], box)
  self.auraBox, self.auraBoxKey = nil, nil
end

-- could the unit have auras to show? Yes when the game won't say (a fight).
local function mayHaveAuras(unit)
  if InCombatLockdown() then return true end
  for _, filter in ipairs({ "HARMFUL|INCLUDE_NAME_PLATE_ONLY", "HELPFUL" }) do
    local data, blocked = ns.Compat.GetAuraByIndex(unit, 1, filter)
    if blocked or type(data) ~= "nil" then return true end
  end
  return false
end

-- one of our own icons
function PlateMixin:Aura(i)
  local a = self.auras[i]
  if not a then
    a = createAura(self.auraRow)
    self.auras[i] = a
  end
  return a
end

function PlateMixin:UpdateAuras()
  -- the game's container where the client has one
  if self.unit and self.kind ~= "name" and self.opts.debuffs ~= false then
    local w, size = self.w or self.opts.width or 120, self.opts.debuffSize or 18
    -- it follows the unit's auras by itself: nothing to do until the plate changes
    if self.auraBox and not self.auraForce and self.auraBoxW == w then return end
    local friendly = ns.Compat.Friendly(self.unit)
    if not self.auraBox and freeBoxes[boxKey(friendly, self.opts)] ~= false and not mayHaveAuras(self.unit) then
      for _, a in ipairs(self.auras) do a:Hide() end
      self.auraRow:SetSize(1, size)
      return
    end
    local box = self:AuraBox(friendly)
    if box then
      for _, a in ipairs(self.auras) do a:Hide() end
      if self.auraBoxW ~= w then
        self.auraBoxW = w
        pcall(box.SetFlowLayoutMaximumLineSize, box, w)
      end
      box:ClearAllPoints()
      box:SetPoint("BOTTOMLEFT", self.auraRow, "BOTTOMLEFT", -w / 2, 0)
      box:SetSize(w, size)
      self.auraRow:SetSize(1, size)
      if box.SetEnabled then pcall(box.SetEnabled, box, true) end
      -- plate tokens are reused for new mobs: a new unit (or the same token on a
      -- new mob) gets a full update; aura events need nothing, the box follows
      if not box.GetUnit or box:GetUnit() ~= self.unit then
        ns:SafeCall("Plate:AuraBox", box.SetUnit, box, self.unit)
      elseif self.auraForce and box.UpdateAllAuras then
        ns:SafeCall("Plate:AuraBox", box.UpdateAllAuras, box)
      end
      self.auraForce = nil
      box:Show()
      return
    end
  end
  self:ReleaseAuraBox()
  local opts = self.opts
  local row = self.auraRow
  if self.kind == "name" or opts.debuffs == false then
    for _, a in ipairs(self.auras) do a:Hide() end
    return
  end
  local max, size = math.min(opts.maxDebuffs or 5, MAX_AURAS), opts.debuffSize or 18
  -- enemies: your debuffs. Friendly plates with bars: every debuff on them
  -- (red edge: something to dispel or heal through), then your buffs on them.
  local friendly = ns.Compat.Friendly(self.unit)
  local filters
  if friendly then
    filters = { "HARMFUL", "HELPFUL|PLAYER" }
  else
    -- enemies: your debuffs, then their buffs (setting: none / short / removable / all)
    filters = { MY_DEBUFFS }
    if (opts.enemyBuffs or "short") ~= "none" then table.insert(filters, "HELPFUL") end
  end
  local list = {}
  for _, filter in ipairs(filters) do
    for i = 1, 40 do
      if #list >= max then break end
      local data = ns.Compat.GetAuraByIndex(self.unit, i, filter)
      if not data then break end
      data.shardsDebuffOnFriend = friendly and filter == "HARMFUL"
      local enemyBuff = not friendly and filter == "HELPFUL"
      local removable = enemyBuff and (Plain(data.isStealable) or Plain(data.dispelName) == "Magic") and true or false
      data.shardsRemovable = removable
      local skip = enemyBuff and opts.enemyBuffs == "removable" and not removable
      if enemyBuff and (opts.enemyBuffs or "short") == "short" then
        local duration = Plain(data.duration)
        skip = duration ~= nil and (duration == 0 or duration > SHORT_BUFF)
      end
      if not skip then table.insert(list, data) end
    end
  end
  local shown = 0
  for _, data in ipairs(list) do
    shown = shown + 1
    local a = self:Aura(shown)
    a:SetSize(size, size)
    if data.shardsRemovable then
      a.bg:SetColorTexture(Theme:Color("dispel")) -- a buff you can purge or steal
    elseif data.shardsDebuffOnFriend then
      a.bg:SetColorTexture(Theme:Color("danger"))
    else
      local vr, vg, vb = Theme:Color("void")
      a.bg:SetColorTexture(vr, vg, vb, 0.9)
    end
    a.tex:SetTexture(data.icon)
    local count = Plain(data.applications)
    a.stack:SetText((count and count > 1) and count or "")
    local dur, exp = Plain(data.duration), Plain(data.expirationTime)
    if dur and exp and dur > 0 then
      a.cd:SetCooldown(exp - dur, dur)
      a.expires = exp
      a:SetScript("OnUpdate", auraOnUpdate)
      auraOnUpdate(a, 1)
    else
      a:SetScript("OnUpdate", nil)
      a.timer:SetText("")
      local ok = false
      if data.auraInstanceID and C_UnitAuras and C_UnitAuras.GetAuraDuration and a.cd.SetCooldownFromDurationObject then
        ok = pcall(function() a.cd:SetCooldownFromDurationObject(C_UnitAuras.GetAuraDuration(self.unit, data.auraInstanceID)) end)
      end
      if not ok and a.cd.Clear then a.cd:Clear() end
    end
    a:Show()
  end
  for i = shown + 1, #self.auras do self.auras[i]:Hide() end
  -- centre the row
  local width = shown * size + math.max(shown - 1, 0) * 2
  row:SetSize(math.max(width, 1), size)
  for i = 1, shown do
    local a = self.auras[i]
    a:ClearAllPoints()
    a:SetPoint("LEFT", row, "LEFT", (i - 1) * (size + 2), 0)
  end
end

--------------------------------------------------------------------------
-- Whole plate
--------------------------------------------------------------------------

function PlateMixin:SetUnit(unit, opts, isTarget, kind)
  self.unit = unit
  self.opts = opts
  self.isTarget, self.kind = isTarget, kind
  self:Show() -- first: a failing part must never leave the unit without a plate
  self.auraForce = true
  ns:SafeCall("Plate:UpdateName", self.UpdateName, self)
  self:Layout(opts, isTarget, kind) -- once, with the name and level in place
  ns:SafeCall("Plate:ResetHealth", self.ResetHealth, self)
  ns:SafeCall("Plate:UpdateRaidIcon", self.UpdateRaidIcon, self)
  ns:SafeCall("Plate:UpdateCast", self.UpdateCast, self)
  ns:SafeCall("Plate:UpdateAuras", self.UpdateAuras, self)
end

function PlateMixin:ClearUnit()
  self:ReleaseAuraBox()
  self.unit = nil
  self:StopCast()
  self:SetCombo(nil)
  self:Hide()
end

--------------------------------------------------------------------------
-- Preview (settings page): fixed example data, no unit
--------------------------------------------------------------------------

-- variant: "target" (default), "threat", "locked", "minor"
local PREVIEW = {
  target = { name = "Bloodscalp Mystic", level = "41", elite = true, target = true, hp = 64, ring = "focus",
    cast = "Healing Wave", castTarget = "» Bloodscalp Axe", castPct = 0.45, auras = 3, combo = 3,
    castIcon = [[Interface\Icons\Spell_Nature_MagicImmunity]] },
  threat = { name = "Bloodscalp Axe Thrower", level = "40", hp = 88, ring = "threat", auras = 2 },
  locked = { name = "Bloodscalp Berserker", level = "42", hp = 70, cast = "Shadow Bolt", castTarget = "» you",
    castPct = 0.3, locked = true, castIcon = [[Interface\Icons\Spell_Shadow_ShadowBolt]] },
  minor = { name = "Snapjaw", level = "38", hp = 100, kind = "minor" },
}

function PlateMixin:ShowPreview(opts, variant)
  local v = PREVIEW[variant or "target"] or PREVIEW.target
  self.unit = nil
  self.opts = opts
  self.kind, self.isTarget = v.kind or "normal", v.target and true or false
  self.name:SetText(v.name)
  local r, g, b
  local nr, ng, nb
  if v.class then
    r, g, b = Theme:ClassColor(v.class)
    nr, ng, nb = Theme:Lighten(0.35, r, g, b)
  else
    r, g, b = Theme:Color("plateHostile")
    nr, ng, nb = Theme:Color("plateHostileName")
  end
  self.name:SetTextColor(nr, ng, nb)
  self.level:SetText(v.level or "")
  self.level:SetTextColor(Theme:Color("warning"))
  self.level:SetShown(v.level ~= nil and self.kind ~= "name" and opts.showLevel ~= false)
  if v.elite and opts.showMark ~= false then Theme:SetClassificationIcon(self.mark, "elite", 12) else self.mark:Hide() end
  self:Layout(opts, self.isTarget, self.kind)

  self.health:SetMinMaxValues(0, 100)
  self.health:SetValue(v.hp or 100)
  self.health:SetStatusBarColor(r, g, b)
  local showHp = opts.healthText == "all" or (opts.healthText == "target" and self.isTarget)
  self.hpText:SetText((v.hp or 100) .. "%")
  self.hpText:SetShown(showHp and self.kind ~= "name")
  self.fill = { self.health:GetStatusBarColor() }
  self.isTarget = v.target and true or false
  self:UpdateRing((v.ring == "threat" and opts.threat ~= false) and "aggro" or nil, false)
  self:ApplyFill()
  self.raid:Hide()
  -- combo points on the example target, for rogues and druids
  local combo = v.combo and opts.comboPoints ~= false and ns.Combo.UsesPoints() and v.combo or nil
  self:SetCombo(combo, 5)

  self.castStart, self.castEnd = nil, nil
  if v.cast and opts.castBar ~= false then
    if v.locked then self.cast:SetStatusBarColor(Theme:Color("plateLocked"))
    else self.cast:SetStatusBarColor(Theme:Color("plateCast")) end
    self.cast:SetMinMaxValues(0, 1)
    self.cast:SetValue(v.castPct or 0.5)
    self.cast:Show()
    self.castName:SetText(v.cast)
    self.castName:Show()
    self.castTarget:SetText(v.castTarget or "")
    self.castTarget:SetShown(opts.castTarget ~= false)
    self.castIcon:SetTexture(v.castIcon)
    self.castIcon:SetShown(opts.castIcon and v.castIcon ~= nil or false)
  else
    self:StopCast()
  end

  local size = opts.debuffSize or 18
  local n = (opts.debuffs == false or self.kind == "name") and 0 or math.min(v.auras or 0, opts.maxDebuffs or 5)
  local icons = { 136207, 136188, 135975 }
  for i = 1, math.max(n, #self.auras) do
    local a = self:Aura(i)
    if i <= n then
      a:SetSize(size, size)
      a.tex:SetTexture(icons[i])
      local vr, vg, vb = Theme:Color("void")
      a.bg:SetColorTexture(vr, vg, vb, 0.9)
      a.timer:SetText(i == 1 and "12" or (i == 2 and "8" or ""))
      a.stack:SetText(i == 2 and "3" or "")
      a:SetScript("OnUpdate", nil)
      if a.cd.Clear then a.cd:Clear() end
      a:ClearAllPoints()
      a:SetPoint("LEFT", self.auraRow, "LEFT", (i - 1) * (size + 2), 0)
      a:Show()
    else
      a:Hide()
    end
  end
  self.auraRow:SetSize(math.max(n * size + math.max(n - 1, 0) * 2, 1), size)
  self:SetAlpha(self.isTarget and 1 or (self.kind == "name" and 1 or opts.otherAlpha))
  self:Show()
end
