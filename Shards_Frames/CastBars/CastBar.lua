local ns = Shards -- the core's namespace (this file is part of a load-on-demand pack)

-- Reusable cast bar element. The CastBars module uses it for player/target/
-- focus; unit frames and nameplates will reuse it later.
--
--   local bar = ns.CastBar:Create(parent)
--   bar:ApplyLayout({ width, height, icon, showTime, latency })
--   bar:SetUnit("target")   -- starts listening
--   bar:Disable()           -- stops listening and hides
--   bar:SetPreview(true)    -- looping fake cast for positioning

local Theme = ns.Theme
local Utils = ns.Utils

local CastBar = {}
ns.CastBar = CastBar

-- state -> Theme token (docs/DESIGN.md, "Cast")
-- state -> { fill token, edge token } (DESIGN.md cast bar style 1: deep fill
-- so white text reads, bright leading edge shows progress)
CastBar.colors = {
  cast             = { "castFill", "castEdge" },
  channel          = { "channelFill", "channelEdge" },
  notInterruptible = { "lockedFill", "lockedEdge" },
  failed           = { "failedFill" },
  success          = { "successFill" },
}

local SPARK_ALPHA = 0.75 -- the leading edge
local GLOW_W, GLOW_ALPHA = 64, 0.5 -- the light behind it

-- locked: a cast that can't be interrupted, in its own colour (may be secret)
local function setBarColor(f, state, locked)
  local c, l = CastBar.colors[state], CastBar.colors.notInterruptible
  f.bar:SetStatusBarColor(Theme:ColorIf(locked, l[1], c[1]))
  if c[2] then
    f.spark:SetVertexColor(Theme:ColorIf(locked, l[2], c[2]))
    f.glow:SetVertexColor(Theme:ColorIf(locked, l[2], c[2]))
    f.spark:SetAlpha(SPARK_ALPHA) -- (a colour brings its own opacity)
    f.glow:SetAlpha(GLOW_ALPHA)
  end
end

-- The words after the spell's name. A secret yes / no can't pick a text, but it can become
-- a number, and the game joins a text around "1" and leaves "0" out: that 1 is here the
-- last digit of the colour (bdbdb1).
local function lockedWords(locked)
  if not ns.Compat.IsSecret(locked) then return locked and " |cffbdbdb1· can't interrupt|r" or "" end
  local one = C_StringUtil.TruncateWhenZero(C_CurveUtil.EvaluateColorValueFromBoolean(locked, 1, 0))
  return C_StringUtil.WrapString(one, " |cffbdbdb", "· can't interrupt|r")
end

local HOLD_TIME = 0.5   -- seconds a failed/interrupted bar stays visible
local FADE_TIME = 0.3
local FLASH_ALPHA = 0.4 -- a cast that went off lights the bar up once
local PREVIEW_ICON = [[Interface\Icons\INV_Misc_QuestionMark]]

local EVENTS = {
  "UNIT_SPELLCAST_START",
  "UNIT_SPELLCAST_STOP",
  "UNIT_SPELLCAST_FAILED",
  "UNIT_SPELLCAST_INTERRUPTED",
  "UNIT_SPELLCAST_DELAYED",
  "UNIT_SPELLCAST_CHANNEL_START",
  "UNIT_SPELLCAST_CHANNEL_UPDATE",
  "UNIT_SPELLCAST_CHANNEL_STOP",
  "UNIT_SPELLCAST_INTERRUPTIBLE",     -- may not exist on every client
  "UNIT_SPELLCAST_NOT_INTERRUPTIBLE",
}

local Plain = ns.Compat.Plain

-- Known lengths (seconds) for when the game hides cast times: a bandage is
-- an 8 s "First Aid" channel on every Classic-era rank.
local KNOWN_DURATION = { ["First Aid"] = 8 }

-- Eating and drinking: auras, not casts. Shown on the player bar while no
-- spell is being cast (setting player.regen).
local REGEN = { ["Food"] = true, ["Drink"] = true, ["Food & Drink"] = true, ["Refreshment"] = true }
local REGEN_GUESS = 30 -- most Classic food and drink lasts 30 s (low-level ones 18-27 s)

-- Seconds a spell takes, when the game will say: a known length, the
-- spellbook cast time, or "over N sec" in its description. nil if unknown.
local function guessDuration(name, spellID, isChannel)
  name, spellID = Plain(name), Plain(spellID)
  if name and KNOWN_DURATION[name] then return KNOWN_DURATION[name] end
  if not spellID then return nil end
  if not isChannel then
    local ok, info = pcall(C_Spell.GetSpellInfo, spellID)
    local castMS = ok and info and Plain(info.castTime)
    if type(castMS) == "number" and castMS > 0 then return castMS / 1000 end
  end
  local getDesc = C_Spell.GetSpellDescription
  if getDesc then
    local ok, desc = pcall(getDesc, spellID)
    desc = ok and Plain(desc)
    local secs = type(desc) == "string" and tonumber(desc:match("over (%d+%.?%d*) sec"))
    if secs and secs > 0 then return secs end
  end
  return nil
end

-- Returns a normalized cast table or nil.
-- notInterruptible is secret for other units: only for setBarColor / lockedWords.
-- Secret cast times (modern engine) can't be animated with Lua maths: the
-- table then has timing = "secret" and Start lets the game drive the bar, or
-- estimates it from the moment the cast was seen.
local function getCastInfo(unit, isChannel)
  local name, text, texture, startMS, endMS, _, castID, notInterruptible, spellID
  if isChannel then
    name, text, texture, startMS, endMS, _, notInterruptible, spellID = UnitChannelInfo(unit)
  else
    name, text, texture, startMS, endMS, _, castID, notInterruptible, spellID = UnitCastingInfo(unit)
  end
  if type(name) == "nil" then return nil end -- type() is safe on a secret name
  local secret = ns.Compat.IsSecret(startMS, endMS)
  if not secret and not (startMS and endMS) then return nil end
  return {
    name = name, text = text, texture = texture,
    startTime = not secret and startMS / 1000 or nil, endTime = not secret and endMS / 1000 or nil,
    timing = secret and "secret" or "plain",
    castID = Plain(castID), notInterruptible = notInterruptible,
    spellID = spellID, isChannel = isChannel,
  }
end

-- The game's own timer for a cast or aura whose times are secret (modern
-- engine: duration objects drive a StatusBar without Lua seeing the numbers).
local function timerDirection(drain)
  local E = Enum and Enum.StatusBarTimerDirection
  if not E then return nil end
  return drain and E.RemainingTime or E.ElapsedTime
end

local function castDurationObject(unit, isChannel)
  local fn = isChannel and UnitChannelDuration or UnitCastingDuration
  if not fn then return nil end
  local ok, d = pcall(fn, unit)
  return ok and d or nil
end

-- the player's eating / drinking aura, or nil
local function findRegen(unit)
  for i = 1, 40 do
    local a, blocked = ns.Compat.GetAuraByIndex(unit, i, "HELPFUL")
    if not a then return nil, blocked end
    local name = Plain(a.name)
    if name and REGEN[name] then return a end
  end
end

--------------------------------------------------------------------------
-- Bar mixin
--------------------------------------------------------------------------

local BarMixin = {}

function BarMixin:ApplyLayout(opts)
  self.opts = opts
  local w, h = opts.width or 220, opts.height or 18
  self:SetSize(w, h)

  local iconSize = h
  self.icon:SetSize(iconSize - 2, iconSize - 2)
  self.icon:SetShown(opts.icon ~= false)

  self.bar:ClearAllPoints()
  if opts.icon ~= false then
    self.bar:SetPoint("TOPLEFT", self, "TOPLEFT", iconSize + 1, -1)
    self.iconDivider:Show()
  else
    self.bar:SetPoint("TOPLEFT", self, "TOPLEFT", 1, -1)
    self.iconDivider:Hide()
  end
  self.bar:SetPoint("BOTTOMRIGHT", self, "BOTTOMRIGHT", -1, 1)

  local fontSize = math.max(9, math.min(13, h - 8))
  self.nameText:SetFont(Theme.media.font, fontSize, "")
  self.timeText:SetFont(Theme.media.font, fontSize, "")
  self.timeText:SetShown(opts.showTime ~= false)
  if self.art then self.art:Fit(self, self, h) end
end

function BarMixin:SetUnit(unit)
  self:UnregisterAllEvents()
  self.unit = unit
  self.active = true
  local events = EVENTS
  if self:ShowsRegen() then
    events = { unpack(EVENTS) }
    table.insert(events, "UNIT_AURA")
  end
  for _, event in ipairs(events) do
    if self.RegisterUnitEvent then
      pcall(self.RegisterUnitEvent, self, event, unit)
    else
      pcall(self.RegisterEvent, self, event) -- filtered by unit in OnEvent
    end
  end
  if unit == "target" then
    self:RegisterEvent("PLAYER_TARGET_CHANGED")
  elseif unit == "focus" then
    pcall(self.RegisterEvent, self, "PLAYER_FOCUS_CHANGED")
  end
  self:Refresh()
end

function BarMixin:Disable()
  self:UnregisterAllEvents()
  self.active = false
  self.preview = false
  self:Clear()
end

-- Re-read the unit's current cast (target swap, enable, etc.).
function BarMixin:Refresh()
  if not self.unit then return end
  local info = getCastInfo(self.unit, true) or getCastInfo(self.unit, false)
  if info then
    self:Start(info)
  elseif not self:CheckRegen() then
    self:Clear()
  end
end

--------------------------------------------------------------------------
-- Eating and drinking (player bar, setting "regen")
--------------------------------------------------------------------------

function BarMixin:ShowsRegen()
  return self.unit == "player" and self.opts and self.opts.regen ~= false
end

-- Show (or keep) the food / drink countdown; true while one is shown.
function BarMixin:CheckRegen()
  if not self:ShowsRegen() or self.isPreviewCast then return false end
  if (self.casting or self.channeling) and not self.regen then return false end -- a real cast wins
  local a = findRegen(self.unit)
  if not a then
    if self.regen and self.channeling then self:Finish("success") end -- stood up / full
    return false
  end
  local key = Plain(a.auraInstanceID) or Plain(a.name)
  local dur, exp = Plain(a.duration), Plain(a.expirationTime)
  if self.regen and self.channeling and key == self.regenKey and exp == self.regenExp then return true end

  local info = { name = a.name, texture = a.icon, regen = true, notInterruptible = false }
  if dur and exp and dur > 0 then
    if exp <= GetTime() then return false end -- ran out; the aura is about to go
    info.startTime, info.endTime, info.timing = exp - dur, exp, "plain"
  else
    info.timing = "secret"
    if type(a.auraInstanceID) ~= "nil" and C_UnitAuras and C_UnitAuras.GetAuraDuration then
      local ok, d = pcall(C_UnitAuras.GetAuraDuration, self.unit, a.auraInstanceID)
      info.durationObj = ok and d or nil
    end
    info.guess = guessDuration(nil, a.spellId, true) or REGEN_GUESS
    -- the same aura seen again (another UNIT_AURA): keep counting from when it began
    info.seenAt = (key == self.regenKey and self.regenSeen) or GetTime()
  end
  self.regenKey, self.regenExp, self.regenSeen = key, exp, info.seenAt
  self:Start(info)
  return true
end

-- Stop a game-driven timer before the bar is set by hand again.
function BarMixin:ClearTimer()
  if self.mode == "native" and self.bar.ClearTimerDuration then
    pcall(self.bar.ClearTimerDuration, self.bar)
  end
  self.durationObj = nil
end

-- info.timing: "plain" (start/end known), or "secret": the game's own timer
-- ("native"), else an estimate counted from now ("estimate"), else a full
-- bar until the cast ends ("open").
function BarMixin:Start(info)
  self:ClearTimer()
  self.regen = info.regen and true or false
  self.casting = not info.isChannel and not self.regen
  self.channeling = (info.isChannel or self.regen) and true or false -- eating drains like a channel
  self.isPreviewCast = info.isPreview
  self.castID = info.castID
  self.notInterruptible = info.notInterruptible
  self.fadeStart = nil
  self.mode = "plain"
  self.startTime, self.endTime = info.startTime, info.endTime

  if info.timing == "secret" then
    local d = info.durationObj or (not self.regen and castDurationObject(self.unit, info.isChannel))
    if d and self.bar.SetTimerDuration
      and pcall(self.bar.SetTimerDuration, self.bar, d, nil, timerDirection(self.channeling)) then
      self.mode, self.durationObj = "native", d
    else
      local guess = info.guess or guessDuration(info.name, info.spellID, info.isChannel)
      self.startTime = info.seenAt or GetTime()
      if guess then
        self.mode, self.endTime = "estimate", self.startTime + guess
      else
        self.mode, self.endTime = "open", nil
      end
    end
  end

  if self.mode == "plain" or self.mode == "estimate" then
    self.duration = math.max(0.001, self.endTime - self.startTime)
    self.bar:SetMinMaxValues(0, self.duration)
  elseif self.mode == "open" then
    self.duration = 1
    self.bar:SetMinMaxValues(0, 1)
    self.bar:SetValue(1)
  end
  self.flash.fade:Stop()
  self.flash:SetAlpha(0)
  self.timeText:SetText("")
  if type(info.texture) ~= "nil" then self.icon:SetTexture(info.texture) else self.icon:SetTexture(PREVIEW_ICON) end
  local text = ns.Compat.Plain(info.text) -- secret text can't be compared
  local spellName = (text and text ~= "") and text or info.name
  -- game data names some silent spells "Opening - No Text" (chests, lockboxes): a note to
  -- Blizzard's own UI, not meant for players. Show "Opening".
  if not ns.Compat.IsSecret(spellName) and type(spellName) == "string" then
    spellName = spellName:gsub("%s*%-%s*No Text$", "")
  end
  self.spellName = spellName
  self.nameText:SetText(self.spellName)
  self.edge:SetShown(self.mode ~= "open")
  self:UpdateColor()
  self:UpdateLatency()
  self:SetAlpha(1)
  self:Show()
  self:OnUpdate(0)
end

function BarMixin:UpdateColor()
  local locked = false
  if self.unit ~= "player" then locked = self.notInterruptible end
  setBarColor(self, self.channeling and "channel" or "cast", locked)
  -- say it in words too, not only with colour
  if (self.casting or self.channeling) and type(self.spellName) ~= "nil" then -- type() is safe on secrets
    self.nameText:SetFormattedText("%s%s", self.spellName, lockedWords(locked))
  end
end

-- Player-only "safe zone": how much of the end of the cast is eaten by latency.
function BarMixin:UpdateLatency()
  local zone = self.safeZone
  if self.unit ~= "player" or not (self.opts and self.opts.latency) or self.isPreviewCast
    or self.regen or self.mode ~= "plain" then -- needs the real cast length
    zone:Hide()
    return
  end
  local _, _, _, latencyWorld = GetNetStats()
  local ratio = math.min(1, ((latencyWorld or 0) / 1000) / self.duration)
  if ratio <= 0 then zone:Hide() return end
  zone:ClearAllPoints()
  if self.channeling then
    zone:SetPoint("TOPLEFT", self.bar, "TOPLEFT")
    zone:SetPoint("BOTTOMLEFT", self.bar, "BOTTOMLEFT")
  else
    zone:SetPoint("TOPRIGHT", self.bar, "TOPRIGHT")
    zone:SetPoint("BOTTOMRIGHT", self.bar, "BOTTOMRIGHT")
  end
  zone:SetWidth(math.max(1, self.bar:GetWidth() * ratio))
  zone:Show()
end

-- state: "success" or "failed"; label replaces the spell name (e.g. "Interrupted").
function BarMixin:Finish(state, label)
  if not (self.casting or self.channeling) then return end
  local flash = self.casting and state == "success"
  self.casting, self.channeling = false, false
  self:ClearTimer()
  setBarColor(self, state)
  if state == "success" then
    self.bar:SetMinMaxValues(0, 1)
    self.bar:SetValue(self.regen and 0 or 1) -- a channel or meal ends empty, a cast full
  end
  if label then self.nameText:SetText(label) end
  self.timeText:SetText("")
  self.edge:Hide()
  self.safeZone:Hide()
  if flash then self.flash.fade:Restart() end
  self.fadeStart = GetTime() + (state == "failed" and HOLD_TIME or 0)
end

function BarMixin:Clear()
  self:ClearTimer()
  self.casting, self.channeling, self.fadeStart, self.isPreviewCast = false, false, nil, false
  self.regen, self.mode = false, nil
  if self.preview then
    self:StartPreview()
  else
    self:Hide()
  end
end

function BarMixin:StartPreview()
  local now = GetTime()
  self:Start({
    name = "Preview", texture = PREVIEW_ICON,
    startTime = now, endTime = now + 2.5,
    notInterruptible = false, isChannel = false, isPreview = true,
  })
end

function BarMixin:SetPreview(enabled)
  self.preview = enabled and true or false
  if self.preview then
    if not (self.casting or self.channeling) then self:StartPreview() end
  elseif self.isPreviewCast then
    self:Clear()
  end
end

function BarMixin:OnUpdate(elapsed)
  local now = GetTime()
  if self.casting or self.channeling then
    local mode = self.mode
    if mode == "native" then
      -- the game moves the bar; show seconds left only if it hands them over plainly
      if self.timeText:IsShown() and self.durationObj and self.durationObj.GetRemainingDuration then
        local ok, left = pcall(self.durationObj.GetRemainingDuration, self.durationObj)
        left = ok and Plain(left)
        self.timeText:SetText(type(left) == "number" and string.format("%.1f", math.max(0, left)) or "")
      end
      return
    elseif mode == "open" then
      return -- length unknown: a full bar until the stop event
    end
    if now >= self.endTime then
      if self.isPreviewCast then
        self:StartPreview()
        return
      elseif mode == "plain" then
        -- no stop event arrived (unit went out of range, etc.)
        self:Finish("success")
        return
      elseif now >= self.endTime + 5 then
        self:Finish("success") -- an estimate that ran long with no stop event: give up
        return
      end
      now = self.endTime -- estimate ran out early: hold at the end until the cast stops
    end
    local value = self.casting and (now - self.startTime) or (self.endTime - now)
    self.bar:SetValue(value)
    if self.timeText:IsShown() then
      -- "~": the game hid the real times; this is counted from when the cast was seen
      self.timeText:SetFormattedText(mode == "estimate" and "~%.0f" or "%.1f", math.max(0, self.endTime - now))
    end
  elseif self.fadeStart then
    local t = now - self.fadeStart
    if t < 0 then return end
    local alpha = 1 - t / FADE_TIME
    if alpha <= 0 then
      self:Clear()
    else
      self:SetAlpha(alpha)
    end
  end
end

function BarMixin:OnEvent(event, unit, castGUID)
  castGUID = ns.Compat.Plain(castGUID) -- compare cast IDs only when both are plain
  if unit ~= self.unit and (event:sub(1, 15) == "UNIT_SPELLCAST_" or event == "UNIT_AURA") then return end
  if event == "PLAYER_TARGET_CHANGED" or event == "PLAYER_FOCUS_CHANGED" then
    self:Refresh()
  elseif event == "UNIT_AURA" then
    self:CheckRegen()
  elseif event == "UNIT_SPELLCAST_START" or event == "UNIT_SPELLCAST_DELAYED"
    or event == "UNIT_SPELLCAST_CHANNEL_START" or event == "UNIT_SPELLCAST_CHANNEL_UPDATE" then
    local isChannel = event:find("CHANNEL") ~= nil
    local info = getCastInfo(self.unit, isChannel)
    if not info then return end
    -- pushback on an estimated cast: keep counting from when it began
    local update = event == "UNIT_SPELLCAST_DELAYED" or event == "UNIT_SPELLCAST_CHANNEL_UPDATE"
    if update and info.timing == "secret" and self.mode == "estimate" and not self.regen
      and (self.casting or self.channeling) then
      info.seenAt = self.startTime
    end
    self:Start(info)
  elseif event == "UNIT_SPELLCAST_STOP" then
    if self.casting and (not self.castID or not castGUID or castGUID == self.castID) then
      self:Finish("success")
    end
  elseif event == "UNIT_SPELLCAST_CHANNEL_STOP" then
    if self.channeling and not self.regen then self:Finish("success") end
  elseif event == "UNIT_SPELLCAST_FAILED" then
    if self.casting and (not self.castID or not castGUID or castGUID == self.castID) then
      self:Finish("failed", FAILED or "Failed")
    end
  elseif event == "UNIT_SPELLCAST_INTERRUPTED" then
    if (self.channeling and not self.regen)
      or (self.casting and (not self.castID or not castGUID or castGUID == self.castID)) then
      self:Finish("failed", INTERRUPTED or "Interrupted")
    end
  elseif event == "UNIT_SPELLCAST_INTERRUPTIBLE" then
    self.notInterruptible = false
    self:UpdateColor()
  elseif event == "UNIT_SPELLCAST_NOT_INTERRUPTIBLE" then
    self.notInterruptible = true
    self:UpdateColor()
  end
end

--------------------------------------------------------------------------
-- Factory
--------------------------------------------------------------------------

-- look: the skin's frame for it, "cast" or "small" (Core/Look.lua)
function CastBar:Create(parent, look)
  local f = CreateFrame("Frame", nil, parent or UIParent, "BackdropTemplate")
  Mixin(f, BarMixin)
  Theme:ApplyBackdrop(f, "track")
  f:SetFrameStrata("MEDIUM")
  Theme:CreateShadow(f, 1)
  f.art = look and ns.Look:Frame(f, look, f, f, 18)
  if f.art then f.shadow:Hide() end -- the frame has its own
  f:Hide()

  local icon = f:CreateTexture(nil, "ARTWORK")
  icon:SetPoint("TOPLEFT", 1, -1)
  icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
  f.icon = icon

  local divider = f:CreateTexture(nil, "BORDER")
  divider:SetTexture(Theme.media.flat)
  divider:SetVertexColor(Theme:Color("border"))
  divider:SetPoint("TOPLEFT", icon, "TOPRIGHT")
  divider:SetPoint("BOTTOMLEFT", icon, "BOTTOMRIGHT")
  divider:SetWidth(1)
  f.iconDivider = divider

  local bar = Theme:CreateStatusBar(f)
  if look then ns.Look:Bar(bar, true) end
  f.bar = bar

  local safeZone = bar:CreateTexture(nil, "OVERLAY")
  safeZone:SetTexture(Theme.media.flat)
  safeZone:SetVertexColor(1, 0.2, 0.2, 0.45)
  safeZone:Hide()
  f.safeZone = safeZone

  -- The leading edge: a thin line with light trailing off behind it, slowly breathing. It hangs
  -- on the fill and is clipped to it: the fill does the measuring, so secret times work too.
  local fill = bar:GetStatusBarTexture()
  local edge = CreateFrame("Frame", nil, bar)
  edge:SetPoint("TOPLEFT", bar)
  edge:SetPoint("BOTTOMRIGHT", fill, "BOTTOMRIGHT")
  edge:SetClipsChildren(true)
  edge:SetFrameLevel(bar:GetFrameLevel()) -- under the texts
  f.edge = edge
  local function light(file, width)
    local t = edge:CreateTexture(nil, "ARTWORK", nil, 2)
    t:SetTexture(file)
    t:SetPoint("TOPRIGHT")
    t:SetPoint("BOTTOMRIGHT")
    t:SetWidth(width)
    return t
  end
  f.glow = light(Theme.media.path .. "bar-glow", GLOW_W)
  f.glow:SetBlendMode("ADD")
  f.spark = light(Theme.media.flat, 1)
  local breath = f.glow:CreateAnimationGroup()
  breath:SetLooping("BOUNCE")
  local dim = breath:CreateAnimation("Alpha")
  dim:SetFromAlpha(GLOW_ALPHA)
  dim:SetToAlpha(GLOW_ALPHA * 0.6)
  dim:SetDuration(1.1)
  dim:SetSmoothing("IN_OUT")
  edge:SetScript("OnShow", function() breath:Play() end)
  edge:SetScript("OnHide", function() breath:Stop() end)

  local flash = bar:CreateTexture(nil, "ARTWORK", nil, 3)
  flash:SetTexture(Theme.media.flat)
  flash:SetVertexColor(Theme:Color("castEdge"))
  flash:SetBlendMode("ADD")
  flash:SetAllPoints()
  flash:SetAlpha(0)
  flash.fade = flash:CreateAnimationGroup()
  local out = flash.fade:CreateAnimation("Alpha")
  out:SetFromAlpha(FLASH_ALPHA)
  out:SetToAlpha(0)
  out:SetDuration(FADE_TIME)
  out:SetSmoothing("OUT")
  f.flash = flash

  local nameText = Theme:CreateFontString(bar)
  nameText:SetPoint("LEFT", bar, "LEFT", 4, 0)
  nameText:SetPoint("RIGHT", bar, "RIGHT", -40, 0)
  nameText:SetJustifyH("LEFT")
  nameText:SetWordWrap(false)
  f.nameText = nameText

  local timeText = Theme:CreateFontString(bar)
  timeText:SetPoint("RIGHT", bar, "RIGHT", -4, 0)
  timeText:SetJustifyH("RIGHT")
  f.timeText = timeText

  f:SetScript("OnEvent", function(self, ...)
    ns:SafeCall("CastBar:OnEvent", self.OnEvent, self, ...)
  end)
  f:SetScript("OnUpdate", f.OnUpdate)

  f:ApplyLayout({})
  return f
end
