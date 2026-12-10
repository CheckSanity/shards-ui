local ns = Shards -- the core's namespace (this file is part of a load-on-demand pack)

-- Auras
--
-- Player buffs, top right beside the minimap, in place of Blizzard's
-- BuffFrame. Two rows in the same place, one shown at a time:
--
--   out of combat  our own icons, drawn from your buff list. We know which
--                  buff each one is: the Shards tooltip (full description,
--                  no key), exact hover, right-click cancels (secure
--                  "cancelaura", weapon enchants included).
--   in combat      the game hides auras from addons, so the game's own
--                  AuraContainer takes over, dressed in the same look; its
--                  tooltip is Blizzard's (it won't tell us which aura).
--
-- The swap happens in PLAYER_REGEN_DISABLED / _ENABLED: the one moment the
-- game still lets protected frames be shown and hidden around combat.
--
-- Quiet by default: the row sits faded and comes up to full while hovered.

local Theme = ns.Theme
local Compat = ns.Compat
local Plain, IsSecret = Compat.Plain, Compat.IsSecret

local FADE_SOURCE, FADE_OPACITY = ns.Fade.Rows({ desc = "How visible the row is until you hover it.",
  enable = function(m) return m.db.fadeIdle ~= false end })

local IDLE = ns.Fade.IdleRow({ what = "The row", eye = false, padDefault = false, back = "when you point at it" })
IDLE.pad = false -- always shown with a pad

local settings = {
  { section = "Layout", layout = "auras:buffs" },
  { key = "size", type = "range", label = "Icon size", min = 20, max = 48, step = 2, unit = "px" },
  { key = "perRow", type = "range", label = "Icons per row", default = 12, min = 4, max = 20, step = 1 },
  { key = "rows", type = "range", label = "Rows", default = 3, min = 1, max = 5, step = 1,
    desc = "Buffs that don't fit aren't shown." },
  { key = "spacing", type = "range", label = "Spacing", default = 6, min = 0, max = 16, step = 1, unit = "px",
    desc = "Gap between icons and between rows." },
  { key = "growX", type = "choice", label = "Row fills", default = "left",
    desc = "From the row's corner towards the left or the right.",
    options = { { "left", "To the left" }, { "right", "To the right" } } },
  { key = "growY", type = "choice", label = "New rows go", default = "down",
    options = { { "down", "Down" }, { "up", "Up" } } },

  { section = "Look", layout = "auras:buffs" },
  -- (with a pad nothing but the mouse would bring it back)
  IDLE,
  FADE_SOURCE, FADE_OPACITY,
  { key = "showDuration", type = "toggle", label = "Time under icons", default = true,
    desc = "Time left under each buff (\"5m\", \"40s\")." },
  { type = "note", label = "In combat",
    desc = "The game hides your buffs from addons in combat: the row is then drawn by the game in the same look, and hovering shows Blizzard's tooltip. Right-click still cancels a buff." },

  { section = "Blizzard", pad = "follow" },
  { key = "hideBlizzard", type = "toggle", label = "Hide Blizzard's buffs", default = true, reload = true,
    desc = "Your debuffs stay visible: under the Shards player frame, or where Blizzard puts them when Unit Frames doesn't draw yours." },
}

local M = ns:NewModule("Auras", {
  settings = settings,
  defaults = {
    size = 30, -- per preset below
  },
  presets = {
    desktop = { size = 30 },
    handheld = { size = 24 },
  },
})

-- left of the minimap (Minimap.lua: desktop 16px from the edge, 220 wide; handheld 10, 170)
local POINTS = {
  desktop = { "TOPRIGHT", "TOPRIGHT", -256, -16 },
  handheld = { "TOPRIGHT", "TOPRIGHT", -194, -10 },
}

local CANCEL_BUTTONS = "RightButtonUp RightButtonDown"
local TIME_H = 14        -- room under each icon for its time
local FADE_SPEED = 6     -- alpha per second (≈ 0.15s in, a touch slower out)
local HOVER_MARGIN = 6   -- px around the row that still counts as hovering
local HOVER_HOLD = 0.25  -- s: moving between icons crosses small gaps
local ENCHANT_SLOTS = { INVSLOT_MAINHAND, INVSLOT_OFFHAND }

--------------------------------------------------------------------------
-- Trace: what happens with the row, kept in global.buffTipTrace (last 30)
-- while debug is on (/shards debug): read it from SavedVariables after a reload.
--------------------------------------------------------------------------

function M:Trace(...)
  if not ns:IsDebug() then return end
  local parts = {}
  for i = 1, select("#", ...) do parts[i] = tostring((select(i, ...))) end
  local line = table.concat(parts, " ")
  if line == self.lastTrace then return end
  self.lastTrace = line
  self:Debug(line)
  local g = ns.db and ns.db.global
  if not g then return end
  g.buffTipTrace = g.buffTipTrace or {}
  local t = g.buffTipTrace
  t[#t + 1] = date("%H:%M:%S ") .. line
  while #t > 30 do table.remove(t, 1) end
end

--------------------------------------------------------------------------
-- Blizzard's buff frame
--------------------------------------------------------------------------

local hiddenParent

-- On clients without a DebuffFrame your debuffs are buttons inside BuffFrame:
-- hiding BuffFrame hides them too. That is fine while the Shards player
-- frame shows them (Unit Frames on, player frame on, debuff row not 0).
local function debuffsElsewhere()
  if _G.DebuffFrame then return true end
  if not ns:IsModuleActive("UnitFrames") then return false end
  if ns.Database:ModuleSetting("UnitFrames", "units.player", true) == false then return false end
  return ns.Database:ModuleSetting("UnitFrames", "overrides.player.debuffs", nil) ~= 0
end

-- Otherwise BuffFrame stays up, still updating its debuffs, and only its buff
-- buttons are made invisible and click-through (the same way Unit Frames
-- hides the debuff buttons). Without that hook BuffFrame is left alone:
-- buffs shown twice beats debuffs shown nowhere.
local function hideBuffButtons()
  if not AuraButton_Update then return false end
  if not M.buffHook then
    M.buffHook = true
    hooksecurefunc("AuraButton_Update", function(buttonName, index, filter)
      if filter ~= "HELPFUL" then return end
      local b = _G[buttonName .. index]
      if b then b:SetAlpha(0); b:EnableMouse(false) end
    end)
    if BuffFrame_Update then pcall(BuffFrame_Update) end -- buttons made before the hook
  end
  return true
end

local function hideBlizzard()
  hiddenParent = hiddenParent or CreateFrame("Frame")
  hiddenParent:Hide()
  local names = { "TemporaryEnchantFrame" }
  if debuffsElsewhere() then
    table.insert(names, 1, "BuffFrame")
  else
    hideBuffButtons()
  end
  for _, name in ipairs(names) do
    local frame = _G[name]
    if frame and frame:GetParent() ~= hiddenParent then
      pcall(function()
        ns:SilenceAuraFrame(frame)
        frame:Hide()
        frame:SetParent(hiddenParent)
      end)
      if name == "BuffFrame" and not frame.HasActiveAura then frame.numHideableBuffs = 0 end
    end
  end
end

-- whole hours round down (1h 05m reads "1h", not "2h"), so the label never
-- runs ahead of the swipe
local function formatTime(s)
  if s >= 3600 then return math.floor(s / 3600) .. "h" end
  if s >= 60 then return math.ceil(s / 60) .. "m" end
  return math.max(0, math.floor(s)) .. "s"
end

--------------------------------------------------------------------------
-- Out of combat: our own icons
--------------------------------------------------------------------------

-- click registration for secure buttons follows the game's key-down setting
local function cancelClick()
  local down = GetCVarBool and GetCVarBool("ActionButtonUseKeyDown")
  return down and "RightButtonDown" or "RightButtonUp"
end

function M:CreateIcon(i)
  local size = self.db.size
  local b = CreateFrame("Button", nil, self.own, "SecureActionButtonTemplate")
  b:SetSize(size, size)
  b:RegisterForClicks(cancelClick())
  b:SetAttribute("unit", "player")
  b:SetAttribute("filter", "HELPFUL")
  b:SetAttribute("type2", "cancelaura")
  Theme:CreateShadow(b, 1)

  b.icon = b:CreateTexture(nil, "ARTWORK")
  b.icon:SetAllPoints()
  b.icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)

  b.cd = CreateFrame("Cooldown", nil, b, "CooldownFrameTemplate")
  b.cd:SetAllPoints()
  b.cd:SetDrawEdge(false)
  b.cd:SetReverse(true)
  if b.cd.SetDrawBling then b.cd:SetDrawBling(false) end
  if b.cd.SetHideCountdownNumbers then b.cd:SetHideCountdownNumbers(true) end

  local text = CreateFrame("Frame", nil, b)
  text:SetAllPoints()
  text:SetFrameLevel(b.cd:GetFrameLevel() + 2)
  b.count = Theme:CreateFontString(text, 10, "OVERLAY", "OUTLINE")
  b.count:SetPoint("TOPRIGHT", b, "TOPRIGHT", 3, 4)
  b.time = Theme:CreateFontString(text, 10, "OVERLAY", nil, "medium")
  b.time:SetPoint("TOP", b, "BOTTOM", 0, -3)
  b.time:SetTextColor(Theme:Color("textSecondary"))

  b.glow = text:CreateTexture(nil, "OVERLAY")
  b.glow:SetAllPoints(b)
  b.glow:SetColorTexture(1, 1, 1, 0.12)
  b.glow:Hide()

  b:SetScript("OnEnter", function(btn)
    btn.glow:Show()
    self.hoverIcon = btn
    ns:SafeCall("Auras:Tooltip", self.ShowTooltip, self, btn)
  end)
  b:SetScript("OnLeave", function(btn)
    btn.glow:Hide()
    if self.hoverIcon == btn then self.hoverIcon = nil end
    ns.AuraTooltip:Hide(btn)
    if GameTooltip:IsOwned(btn) then GameTooltip:Hide() end
  end)

  self:PlaceIcon(b, i)
  self.icons[i] = b
  return b
end

-- the row's starting corner, from the growth settings ("TOPRIGHT" by default)
function M:Corner()
  local up, right = self.db.growY == "up", self.db.growX == "right"
  return (up and "BOTTOM" or "TOP") .. (right and "LEFT" or "RIGHT"), up, right
end

-- grid from the corner: along the row, then to the next row
function M:PlaceIcon(b, i)
  local db = self.db
  local size = db.size
  local corner, up, right = self:Corner()
  local col = (i - 1) % db.perRow
  local row = math.floor((i - 1) / db.perRow)
  local x = col * (size + db.spacing) * (right and 1 or -1)
  local y = row * (size + TIME_H + db.spacing)
  y = up and (y + TIME_H) or -y -- growing up: room for the bottom row's time
  b:SetSize(size, size)
  b:ClearAllPoints()
  b:SetPoint(corner, self.own, corner, x, y)
  b.time:SetShown(db.showDuration and true or false)
end

-- the list to draw: weapon enchants first, then your buffs in the game's order
function M:Collect()
  local list = {}
  for _, slot in ipairs(ENCHANT_SLOTS) do
    local info = C_PaperDollInfo.GetTemporaryEnchantmentInfo(slot)
    local ms = info and not IsSecret(info) and Plain(info.remainingTimeMs)
    if ms then
      list[#list + 1] = {
        enchantSlot = slot, icon = GetInventoryItemTexture("player", slot),
        count = Plain(info.chargesRemaining), expires = GetTime() + ms / 1000,
      }
    end
  end
  local get = C_UnitAuras and C_UnitAuras.GetAuraDataByIndex
  local max = self.db.perRow * self.db.rows
  for i = 1, 40 do
    if #list >= max then break end
    local ok, a = false, nil
    if get then ok, a = pcall(get, "player", i, "HELPFUL") end
    if not ok or type(a) ~= "table" or IsSecret(a) then break end
    a.index = i
    list[#list + 1] = a
  end
  return list
end

-- out of combat only (secure attributes)
function M:Render()
  if InCombatLockdown() or not self.own then return end
  local list = self:Collect()
  local max = self.db.perRow * self.db.rows
  for i = 1, max do
    local a = list[i]
    local b = self.icons[i] or (a and self:CreateIcon(i))
    if b then
      if a then
        b.aura = a
        b.icon:SetTexture(a.icon)
        if a.enchantSlot then
          b:SetAttribute("index", nil)
          b:SetAttribute("target-slot", a.enchantSlot)
          b.count:SetText((a.count and a.count > 1) and a.count or "")
          b.expires, b.duration, b.cdStart = a.expires, nil, nil
          if b.cd.Clear then b.cd:Clear() end
        else
          b:SetAttribute("target-slot", nil)
          b:SetAttribute("index", a.index)
          local n = Plain(a.applications)
          b.count:SetText((n and n > 1) and n or "")
          local dur, exp = Plain(a.duration), Plain(a.expirationTime)
          if dur and exp and dur > 0 then
            -- a stack that added time can leave more than the base duration:
            -- the swipe then starts full from now (kept until the buff changes)
            if b.cdExpires == exp and b.cdStart then
              dur = exp - b.cdStart
            else
              dur = math.max(dur, exp - GetTime())
            end
            b.expires, b.duration, b.cdExpires = exp, dur, exp
            if b.cdStart ~= exp - dur then
              b.cd:SetCooldown(exp - dur, dur)
              b.cdStart = exp - dur
            end
          else
            b.expires, b.duration, b.cdStart = nil, nil, nil
            if b.cd.Clear then b.cd:Clear() end
          end
        end
        b:Show()
      else
        b.aura, b.expires = nil, nil
        b:Hide()
      end
    end
  end
  self:UpdateTimes()
  -- the hovered icon may now show another buff: refresh its tooltip
  if self.hoverIcon and self.hoverIcon:IsShown() then
    ns:SafeCall("Auras:Tooltip", self.ShowTooltip, self, self.hoverIcon)
  end
end

function M:UpdateTimes()
  local now = GetTime()
  for _, b in ipairs(self.icons) do
    if b:IsShown() then
      b.time:SetText(b.expires and formatTime(b.expires - now) or "")
    end
  end
end

function M:ShowTooltip(b)
  local a = b.aura
  if not a then return end
  if a.enchantSlot then -- the weapon: the Shards item tooltip takes it from here
    GameTooltip:SetOwner(b, "ANCHOR_BOTTOMLEFT")
    GameTooltip:SetInventoryItem("player", a.enchantSlot)
    GameTooltip:Show()
    return
  end
  ns.AuraTooltip:Show(b, {
    icon = a.icon, name = a.name, count = a.applications,
    duration = a.duration, expirationTime = a.expirationTime,
    spellId = a.spellId, sourceUnit = a.sourceUnit,
    auraInstanceID = a.auraInstanceID,
    unit = "player", index = a.index, filter = "HELPFUL", helpful = true,
    detail = "always", -- buffs: what it does, without holding a key
  }, "belowRight")
end

--------------------------------------------------------------------------
-- In combat: the game's AuraContainer, dressed like ours
--------------------------------------------------------------------------

-- every texture and child frame of a frame, as a set
local function partsOf(frame)
  local set = {}
  local ok = pcall(function()
    for _, r in ipairs({ frame:GetRegions() }) do set[r] = true end
    for _, c in ipairs({ frame:GetChildren() }) do set[c] = true end
  end)
  return ok and set or nil
end

-- hide whatever the game's template draws (border, highlight, ...)
local function hideTheirs(button, ours)
  for part in pairs(partsOf(button) or {}) do
    if not ours[part] and part.SetAlpha then pcall(part.SetAlpha, part, 0) end
  end
end

function M:StyleButton(button)
  local size = self.db.size
  ns:SafeCall("Auras:StyleButton", function()
    local theirs = partsOf(button) or {}
    button:SetSize(size, size)
    if button.SetHighlightTexture then pcall(button.SetHighlightTexture, button, "") end
    if button.SetHideTooltipInCombat then pcall(button.SetHideTooltipInCombat, button, false) end
    Theme:CreateShadow(button, 1)

    local icon = button:CreateTexture(nil, "ARTWORK")
    icon:SetAllPoints()
    icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
    button:SetIcon(icon)

    local text = CreateFrame("Frame", nil, button)
    text:SetAllPoints()
    if button.SetDurationCooldown then
      local cd = CreateFrame("Cooldown", nil, button, "CooldownFrameTemplate")
      cd:SetAllPoints()
      cd:SetDrawEdge(false)
      cd:SetReverse(true)
      if cd.SetDrawBling then cd:SetDrawBling(false) end
      if cd.SetHideCountdownNumbers then cd:SetHideCountdownNumbers(true) end
      button:SetDurationCooldown(cd)
      text:SetFrameLevel(cd:GetFrameLevel() + 2)
    end
    if button.SetApplicationCount then
      local count = Theme:CreateFontString(text, 10, "OVERLAY", "OUTLINE")
      count:SetPoint("TOPRIGHT", button, "TOPRIGHT", 3, 4)
      button:SetApplicationCount(count, {})
    end
    if self.db.showDuration and button.SetDurationText then
      local time = Theme:CreateFontString(text, 10, "OVERLAY", nil, "medium")
      time:SetPoint("TOP", button, "BOTTOM", 0, -3)
      time:SetTextColor(Theme:Color("textSecondary"))
      button:SetDurationText(time, {})
    end
    if button.SetCancelAuraButtons then pcall(button.SetCancelAuraButtons, button, CANCEL_BUTTONS) end
    if button.SetTooltipAnchorPoint then pcall(button.SetTooltipAnchorPoint, button, "ANCHOR_BOTTOMLEFT", 0, 0) end

    local ours = partsOf(button) or {}
    for part in pairs(theirs) do ours[part] = nil end
    hideTheirs(button, ours)
    C_Timer.After(0, function() hideTheirs(button, ours) end)
  end)
end

local function flow(name, fallback)
  return AnchorUtil and AnchorUtil.FlowDirection and AnchorUtil.FlowDirection[name] or fallback
end

function M:CreateContainer()
  local db = self.db
  local ok, box = pcall(CreateFrame, "AuraContainer", nil, self.holder, "CustomAuraContainerTemplate")
  if not ok or not box then
    self:Trace("no AuraContainer: in combat the row stays as it was when combat began")
    return
  end
  local w = self:RowSize()
  local corner, up, right = self:Corner()
  local layout = { elementSpacing = db.spacing, lineSpacing = db.spacing, groupSpacing = db.spacing,
    groupLineSpacing = db.spacing, elementWidth = db.size, elementHeight = db.size + TIME_H }
  local added = ns:SafeCall("Auras:Container", function()
    if box.SetEnabled then box:SetEnabled(false) end
    box:SetPoint(corner, self.holder, corner)
    if box.SetFlowLayoutAxis and AnchorUtil and AnchorUtil.FlowLayoutAxis then
      box:SetFlowLayoutAxis(AnchorUtil.FlowLayoutAxis.Horizontal)
    end
    box:SetFlowLayoutAnchorPoint(corner)
    box:SetFlowLayoutGrowthDirection(right and flow("Right", 1) or flow("Left", -1), up and flow("Up", 1) or flow("Down", -1))
    box:SetFlowLayoutPadding(0, 0, 0, 0)
    box:SetFlowLayoutMaximumLineSize(w)
    if box.AddItemEnchantment and AuraContainerItemEnchantmentSlot then
      pcall(function()
        for _, slot in ipairs({ "MainHand", "OffHand" }) do
          local key = AuraContainerItemEnchantmentSlot[slot]
          if key then
            box:AddItemEnchantment(key, { hidePermanent = true,
              initializeFrame = function(button) self:StyleButton(button) end })
          end
        end
        if box.SetItemEnchantmentLayout then
          local l = {}
          for k, v in pairs(layout) do l[k] = v end
          if CustomAuraContainerItemEnchantmentPlacement then
            l.placement = CustomAuraContainerItemEnchantmentPlacement.BeforeAuraGroups
          end
          box:SetItemEnchantmentLayout(l)
        end
      end)
    end
    box:AddAuraGroup("ShardsBuffs", "HELPFUL", {
      maxFrameCount = db.perRow * db.rows,
      layout = layout,
      sortMethod = AuraContainerSortMethod and AuraContainerSortMethod.Default,
      sortDirection = AuraContainerSortDirection and AuraContainerSortDirection.Normal,
      initializeFrame = function(button) self:StyleButton(button) end,
    })
    if box.SetUnit then box:SetUnit("player") end
  end)
  if not added then box:Hide() return end
  box:Hide()
  self.box = box
end

--------------------------------------------------------------------------
-- Swapping rows around combat
--------------------------------------------------------------------------

function M:UseOwnRow(own)
  self.ownActive = own
  if self.box then
    if own then
      if self.box.SetEnabled then pcall(self.box.SetEnabled, self.box, false) end
      self.box:Hide()
      self.box:SetAlpha(0) -- it may show itself again on aura changes: never seen under ours
    else
      self.box:SetAlpha(1)
      self.box:Show()
      if self.box.SetEnabled then pcall(self.box.SetEnabled, self.box, true) end
    end
  end
  if own then
    self.own:Show()
    self:Render()
  elseif self.box then -- without the game's row, ours stays (frozen) in combat
    self.own:Hide()
  end
end

--------------------------------------------------------------------------
-- Fade: faded until the mouse is over the row
--------------------------------------------------------------------------

function M:RowSize()
  local db = self.db
  local w = db.perRow * db.size + (db.perRow - 1) * db.spacing
  local h = db.rows * (db.size + TIME_H) + (db.rows - 1) * db.spacing
  return w, h
end

function M:RawHovered()
  if self.hoverIcon then return true end
  local h = self.holder
  local m = HOVER_MARGIN
  local ok, over = pcall(h.IsMouseOver, h, m, -m, -m, m)
  return ok and Plain(over) and true or false
end

function M:OnUpdate(elapsed)
  local now = GetTime()
  if self:RawHovered() then self.hoverUntil = now + HOVER_HOLD end
  local hovered = (self.hoverUntil or 0) > now
  local target = (hovered or self.db.fadeIdle == false) and 1 or ns.Fade:Alpha(self.db)
  local alpha = self.alpha or target
  if alpha ~= target then
    local step = FADE_SPEED * elapsed * (hovered and 1 or 0.6)
    alpha = alpha < target and math.min(target, alpha + step) or math.max(target, alpha - step)
  end
  if alpha ~= self.alpha then
    self.alpha = alpha
    self.holder:SetAlpha(alpha)
  end

  self.tick = (self.tick or 0) + elapsed
  if self.tick >= 0.5 and self.ownActive then
    self.tick = 0
    self:UpdateTimes()
  end
end

--------------------------------------------------------------------------
-- Lifecycle
--------------------------------------------------------------------------

function M:OnEnable()
  local holder = CreateFrame("Frame", nil, UIParent)
  holder:SetClampedToScreen(true)
  holder:SetSize(self:RowSize())
  self.holder = holder
  local point = POINTS[ns.Input:Layout()] or POINTS.desktop
  ns.Movers:Register(holder, "auras:buffs", "Buffs", point)

  self.own = CreateFrame("Frame", nil, holder)
  self.own:SetAllPoints()
  self.own:SetFrameLevel(holder:GetFrameLevel() + 20) -- above the game's row, always
  self.icons = {}

  self:CreateContainer()
  if self.db.hideBlizzard then hideBlizzard() end

  self.alpha = nil
  holder:SetScript("OnUpdate", function(_, elapsed) self:OnUpdate(elapsed) end)

  local events = CreateFrame("Frame")
  self.events = events
  events:RegisterEvent("PLAYER_ENTERING_WORLD")
  events:RegisterEvent("PLAYER_REGEN_DISABLED")
  events:RegisterEvent("PLAYER_REGEN_ENABLED")
  pcall(events.RegisterUnitEvent, events, "UNIT_AURA", "player")
  pcall(events.RegisterUnitEvent, events, "UNIT_INVENTORY_CHANGED", "player")
  pcall(events.RegisterEvent, events, "WEAPON_ENCHANT_CHANGED")
  events:SetScript("OnEvent", function(_, event)
    if event == "PLAYER_REGEN_DISABLED" then
      ns:SafeCall("Auras:combat", self.UseOwnRow, self, false)
    elseif event == "PLAYER_REGEN_ENABLED" then
      ns:SafeCall("Auras:combat", self.UseOwnRow, self, true)
    elseif event == "PLAYER_ENTERING_WORLD" then
      if self.db.hideBlizzard then hideBlizzard() end
      ns:SafeCall("Auras:render", self.Render, self)
    elseif self.ownActive then
      ns:SafeCall("Auras:render", self.Render, self)
    end
  end)

  if InCombatLockdown() then
    -- reloaded mid-fight: our secure icons can't be made now; the game's row
    -- serves until the fight ends
    self.own:Hide()
    if self.box then
      self.box:SetAlpha(1)
      self.box:Show()
      if self.box.SetEnabled then pcall(self.box.SetEnabled, self.box, true) end
    end
    self.ownActive = false
  else
    self:UseOwnRow(true)
  end

  C_Timer.After(3, function()
    self:Trace("row ready; own icons:", #self.icons, "game row:", self.box and "yes" or "no",
      "combat:", InCombatLockdown() and "yes" or "no")
  end)
end


--------------------------------------------------------------------------
-- Settings
--------------------------------------------------------------------------

-- Size, rows, spacing, growth or time text changed: re-place our icons and
-- make a new game row (it is laid out once, when made). Secure buttons:
-- waits for the end of combat.
function M:Relayout()
  if not self.holder then return end
  ns:RunAfterCombat(function()
    self.holder:SetSize(self:RowSize())
    ns.Movers:UpdateSize("auras:buffs")
    local max = self.db.perRow * self.db.rows
    for i, b in ipairs(self.icons) do
      self:PlaceIcon(b, i)
      if i > max then b.aura, b.expires = nil, nil; b:Hide() end
    end
    local old = self.box
    if old then
      self.box = nil
      if old.SetEnabled then pcall(old.SetEnabled, old, false) end
      self.parking = self.parking or CreateFrame("Frame")
      self.parking:Hide()
      old:SetParent(self.parking)
      old:Hide()
    end
    self:CreateContainer()
    self:UseOwnRow(true)
  end)
end

local LAYOUT_KEYS = { size = true, perRow = true, rows = true, spacing = true, growX = true, growY = true,
  showDuration = true }

function M:OnSettingChanged(key)
  if LAYOUT_KEYS[key] then self:Relayout() end
  -- fadeIdle, fadeSource, fadedOpacity: read every frame by OnUpdate
end
