local ns = Shards -- the core's namespace (this file is part of a load-on-demand pack)

-- Shards action button: a secure action button with our own look
-- (DESIGN.md "Action button"). One shared event frame keeps every button
-- up to date; buttons never touch protected state from Lua.
--
--   local b = ns.ActionButton:Create("ShardsMainButton1", bar, { slot = 1, action = 1 })
--   b.bindingCommand = "ACTIONBUTTON1"   -- for the keybind label
--
-- Kinds (b.kind): "action" (default), "spell" (class bar), "pet", "totem".
-- Values may be secret on this client: anything compared goes through Plain().

local Theme = ns.Theme
local Utils = ns.Utils
local Compat = ns.Compat
local Plain, IsSecret = Compat.Plain, Compat.IsSecret

local ActionButton = {}
ns.ActionButton = ActionButton

local buttons = {}        -- every button, any kind
ActionButton.buttons = buttons
ActionButton.showGrid = false -- true while dragging something that can be placed

-- Cooldown time left on buttons: 1.4 · 8 · 2m · 1h (unlike aura icons, an
-- action's remaining cooldown is always worth knowing)
local function formatCooldown(left)
  if left < 3 then return ("%.1f"):format(left) end
  if left < 60 then return tostring(math.ceil(left)) end
  if left < 3600 then return math.ceil(left / 60) .. "m" end
  return math.ceil(left / 3600) .. "h"
end
local GCD_MAX = 1.6       -- shorter cooldowns are the global cooldown: sweep, no number

--------------------------------------------------------------------------
-- Keybind text: 1 · Q · s1 · c2 · a3 · M4 · MW↑ · N5
--------------------------------------------------------------------------

local KEY_NAMES = {
  MOUSEWHEELUP = "WU", MOUSEWHEELDOWN = "WD", MIDDLEMOUSE = "M3", -- ASCII only: arrows are not in the font
  SPACE = "Sp", ESCAPE = "Esc", BACKSPACE = "Bs", DELETE = "Del", INSERT = "Ins",
  HOME = "Hm", END = "End", PAGEUP = "PU", PAGEDOWN = "PD", CAPSLOCK = "Cap",
  TAB = "Tab", ENTER = "Ent", UP = "Up", DOWN = "Dn", LEFT = "Lt", RIGHT = "Rt",
  NUMPADPLUS = "N+", NUMPADMINUS = "N-", NUMPADMULTIPLY = "N*", NUMPADDIVIDE = "N/",
  NUMPADDECIMAL = "N.",
}

function ActionButton.FormatKey(key)
  if not key or key == "" then return "" end
  if ("-" .. key):find("%-PAD") and ns.Gamepad then return ns.Gamepad:FormatBinding(key) end -- not NUMPAD
  local mods = ""
  if key:find("SHIFT%-") then mods = mods .. "s" end
  if key:find("CTRL%-") then mods = mods .. "c" end
  if key:find("ALT%-") then mods = mods .. "a" end
  key = key:gsub("SHIFT%-", ""):gsub("CTRL%-", ""):gsub("ALT%-", "")
  local mouse = key:match("^BUTTON(%d+)$")
  if mouse then return mods .. "M" .. mouse end
  local numpad = key:match("^NUMPAD(%d)$")
  if numpad then return mods .. "N" .. numpad end
  return mods .. (KEY_NAMES[key] or key)
end

--------------------------------------------------------------------------
-- Creation
--------------------------------------------------------------------------

--------------------------------------------------------------------------
-- Tooltip: the shared Shards panel (same as auras), built from the game's own
-- tooltip lines. Lines with a right column ("Mana 120 | 30 yd range") and
-- short lines before the text become stat rows; the rest is the description.
--------------------------------------------------------------------------

local MAX_TIP_LINES = 6
local META = { spell = "Spell", item = "Item", macro = "Macro", companion = "Mount", flyout = "Flyout" }

local function tooltipData(self)
  if not (C_TooltipInfo and ns.Tooltip) then return nil end
  local data, meta, spellId
  if self.kind == "action" and self.action then
    if not C_ActionBar.HasAction(self.action) then return nil end
    data = C_TooltipInfo.GetAction and C_TooltipInfo.GetAction(self.action)
    local t, id = GetActionInfo(self.action)
    meta = META[t] or "Action"
    if t == "spell" then spellId = id end
  elseif self.kind == "spell" and self.spellID then
    data = C_TooltipInfo.GetSpellByID and C_TooltipInfo.GetSpellByID(self.spellID)
    meta, spellId = "Stance · form", self.spellID
  elseif self.kind == "pet" and self.petIndex then
    data = C_TooltipInfo.GetPetAction and C_TooltipInfo.GetPetAction(self.petIndex)
    meta = "Pet ability"
  elseif self.kind == "totem" and self.totemSlot then
    data = C_TooltipInfo.GetTotem and C_TooltipInfo.GetTotem(self.totemSlot)
    meta = "Totem · right-click to destroy"
  end
  if type(data) ~= "table" or type(data.lines) ~= "table" or not data.lines[1] then return nil end

  local Tip = ns.Tooltip
  local first = data.lines[1]
  local d = { kind = "action", icon = self.icon:GetTexture(), name = first.leftText,
    stats = {}, lines = {}, spellId = spellId } -- description with the detail key (Shift), like auras
  local rank = Plain(first.rightText)
  d.meta = (rank and rank ~= "") and (meta .. " · " .. rank) or meta
  if meta == "Item" and first.leftColor and first.leftColor.GetRGB then
    local r, g, b = first.leftColor:GetRGB()
    if Plain(r) and Plain(g) and Plain(b) then d.nameColor = { r, g, b } end -- item quality
  end

  for i = 2, #data.lines do
    local line = data.lines[i]
    local left, right = line.leftText, line.rightText
    if type(left) ~= "nil" and type(left) ~= "boolean" and not Tip.SkipLine(left, Plain(spellId)) then
      local plain = Plain(left)
      local hasRight = type(right) == "string" and (not Plain(right) or Plain(right) ~= "")
      local short = plain and #plain <= 28 and not plain:find("%.%s*$")
      if #d.lines == 0 and (hasRight or short) then
        d.stats[#d.stats + 1] = { left, hasRight and right or nil }
      elseif #d.lines < MAX_TIP_LINES then
        d.lines[#d.lines + 1] = Tip.StripIdSuffix(left)
      end
    end
  end

  -- key binding as the chip, cooldown as the time bar
  local key = self.hotkey and Plain(self.hotkey:GetText())
  if key and key ~= "" then d.chip = { text = key } end
  if self.cdEnd and self.cdDur then d.duration, d.expirationTime = self.cdDur, self.cdEnd end
  return d
end

-- setting "combatTooltips" while you fight: "DELAY" (Tips waits
-- twice as long), "ALT" (only with Alt held), "OFF"
local function combatTooltips()
  if not InCombatLockdown() then return "DELAY" end
  return ns.Database:ModuleSetting("ActionBars", "combatTooltips", "DELAY")
end

local function showTooltip(self, opts)
  local d = tooltipData(self)
  if not d then return false end
  local _, y = self:GetCenter()
  local below = y and y > UIParent:GetHeight() * 0.6 -- buttons high on screen: tooltip under them
  ns:SafeCall("ActionButton:Tooltip", ns.Tooltip.Show, ns.Tooltip, self, d, below and "below" or "above", opts)
  return true
end

local function onEnter(self)
  local mode = combatTooltips()
  if mode == "OFF" then
    -- no tooltip in this fight
  elseif showTooltip(self, mode == "ALT" and { needAlt = true } or nil) then
    -- Shards panel (ns.Tips times it)
  elseif mode == "ALT" and not IsAltKeyDown() then
    -- Blizzard's tooltip: only with Alt already held
  elseif self.kind == "action" and self.action then
    GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
    if GameTooltip:SetAction(self.action) then GameTooltip:Show() else GameTooltip:Hide() end
  elseif self.kind == "spell" and self.spellID then
    GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
    pcall(GameTooltip.SetSpellByID, GameTooltip, self.spellID)
    GameTooltip:Show()
  elseif self.kind == "pet" and self.petIndex then
    GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
    pcall(GameTooltip.SetPetAction, GameTooltip, self.petIndex)
    GameTooltip:Show()
  end
  if self.bar and self.bar.OnButtonEnter then self.bar:OnButtonEnter() end
end

local function onLeave(self)
  GameTooltip:Hide()
  if ns.Tooltip then ns.Tooltip:Hide(self) end
  if self.bar and self.bar.OnButtonLeave then self.bar:OnButtonLeave() end
end

local function onDragStart(self)
  if InCombatLockdown() then return end -- PickupAction is protected in combat on this client
  if ActionButton.locked and not IsShiftKeyDown() then return end
  if self.kind == "action" and self.action then
    PickupAction(self.action)
    ActionButton.Update(self)
  elseif self.kind == "pet" and self.petIndex then
    PickupPetAction(self.petIndex)
  end
end

local function onReceiveDrag(self)
  if InCombatLockdown() then return end -- PlaceAction is protected in combat too
  if self.kind == "action" and self.action then
    PlaceAction(self.action)
    ActionButton.Update(self)
  elseif self.kind == "pet" and self.petIndex then
    PickupPetAction(self.petIndex)
  end
end

-- opts = { slot, action, size, kind }
-- opts.display: a plain (not secure) button that only shows an action slot:
-- no clicks, drags or tooltips, and b.action can change at any time, also in
-- combat (the gamepad bars point it at whatever Blizzard's pad bar holds).
function ActionButton:Create(name, parent, opts)
  opts = opts or {}
  local display = opts.display
  local b = CreateFrame("Button", name, parent, not display and "SecureActionButtonTemplate" or nil)
  b.kind = opts.kind or "action"
  b.bar = parent
  b.display = display
  b:SetSize(opts.size or 36, opts.size or 36)
  if display then
    b:EnableMouse(false)
    b.action = opts.action
  else
  ActionButton.ApplyClickMode(b)
  -- Shift + left mouse picks the button up (drag) and never fires it: with
  -- "cast on key down" the press would otherwise cast / use it before the drag.
  -- Key bindings click with the virtual "Keybind" button, which this rule
  -- doesn't touch, so Shift+1 and friends still cast.
  b:SetAttribute("shift-type1", "noop")
  b:RegisterForDrag("LeftButton")
  end

  if b.kind == "action" and not display then
    b:SetAttribute("type", "action")
    b:SetAttribute("checkselfcast", true)
    b:SetAttribute("checkfocuscast", true)
    b:SetAttribute("slot", opts.slot)
    b:SetAttribute("action", opts.action)
    b.action = opts.action
  end

  b.bg = b:CreateTexture(nil, "BACKGROUND")
  b.bg:SetAllPoints()
  local vr, vg, vb = Theme:Color("void")
  b.bg:SetColorTexture(vr, vg, vb, 0.78) -- hairline frame, slightly see-through so it isn't harsh
  Theme:CreateShadow(b, 1)

  b.icon = b:CreateTexture(nil, "ARTWORK")
  b.icon:SetPoint("TOPLEFT", 1, -1)
  b.icon:SetPoint("BOTTOMRIGHT", -1, 1)
  b.icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
  -- thin inner bevel: a light line on top, a dark one at the bottom
  b.bevelTop = b:CreateTexture(nil, "ARTWORK", nil, 1)
  b.bevelTop:SetPoint("TOPLEFT", b.icon, "TOPLEFT", 1, -1) -- 1px inside the inner edge line
  b.bevelTop:SetPoint("TOPRIGHT", b.icon, "TOPRIGHT", -1, -1)
  b.bevelTop:SetHeight(1)
  b.bevelTop:SetColorTexture(1, 1, 1, 0.14)
  b.bevelBottom = b:CreateTexture(nil, "ARTWORK", nil, 1)
  b.bevelBottom:SetPoint("BOTTOMLEFT", b.icon, "BOTTOMLEFT", 1, 1)
  b.bevelBottom:SetPoint("BOTTOMRIGHT", b.icon, "BOTTOMRIGHT", -1, 1)
  b.bevelBottom:SetHeight(1)
  b.bevelBottom:SetColorTexture(0, 0, 0, 0.45)

  b.cooldown = CreateFrame("Cooldown", nil, b, "CooldownFrameTemplate")
  b.cooldown:SetAllPoints(b.icon)
  b.cooldown:SetDrawEdge(false)
  if b.cooldown.SetHideCountdownNumbers then b.cooldown:SetHideCountdownNumbers(true) end

  -- states drawn above the cooldown swipe
  local over = CreateFrame("Frame", nil, b)
  over:SetAllPoints()
  over:SetFrameLevel(b.cooldown:GetFrameLevel() + 2)
  b.over = over

  b.rangeTint = over:CreateTexture(nil, "OVERLAY", nil, -1)
  b.rangeTint:SetAllPoints()
  -- out of range (DESIGN.md): dimmed icon, thin red line at the bottom and a red
  -- keybind; no red wash over the icon
  b.rangeTint:SetColorTexture(0, 0, 0, 0.45)
  b.rangeTint:Hide()
  b.rangeLine = over:CreateTexture(nil, "OVERLAY", nil, 1)
  b.rangeLine:SetPoint("BOTTOMLEFT", b.icon, "BOTTOMLEFT")
  b.rangeLine:SetPoint("BOTTOMRIGHT", b.icon, "BOTTOMRIGHT")
  b.rangeLine:SetHeight(2)
  b.rangeLine:SetColorTexture(Theme:Color("danger"))
  b.rangeLine:Hide()

  b.hotkey = Theme:CreateFontString(over, 10, "OVERLAY", "OUTLINE")
  b.hotkey:SetPoint("TOPRIGHT", -3, -3)
  b.hotkey:SetJustifyH("RIGHT")
  b.count = Theme:CreateFontString(over, 11, "OVERLAY", "OUTLINE")
  b.count:SetPoint("BOTTOMRIGHT", -3, 3)
  b.macro = Theme:CreateFontString(over, 9, "OVERLAY", "OUTLINE", "medium")
  b.macro:SetPoint("BOTTOMLEFT", 2, 3)
  b.macro:SetPoint("BOTTOMRIGHT", -2, 3)
  b.macro:SetWordWrap(false)
  b.cdText = Theme:CreateFontString(over, 15, "OVERLAY", "OUTLINE")
  b.cdText:SetPoint("CENTER", 0, 0)

  b.ring = Theme:CreateRing(b) -- reserved for procs

  -- active / autocast: a soft inner glow, see setLit()

  -- a hidden button is left alone: it is drawn whole when it shows
  b:HookScript("OnShow", function(self) ns:SafeCall("ActionButton:Update", ActionButton.Update, self) end)

  if display then
    table.insert(buttons, b) -- updated on the same events; nothing to click
    return b
  end

  local hl = b:CreateTexture(nil, "HIGHLIGHT")
  hl:SetAllPoints()
  hl:SetColorTexture(1, 1, 1, 0.09)
  b.hover = hl
  local pushed = b:CreateTexture(nil, "OVERLAY")
  pushed:SetAllPoints()
  pushed:SetColorTexture(1, 1, 1, 0.16)
  b:SetPushedTexture(pushed)

  b:SetScript("OnEnter", onEnter)
  b:SetScript("OnLeave", onLeave)
  b:HookScript("OnHide", function(s) if ns.Tooltip then ns.Tooltip:Hide(s) end end) -- e.g. a drawer closed
  b:SetScript("OnDragStart", onDragStart)
  b:SetScript("OnReceiveDrag", onReceiveDrag)
  b:HookScript("PostClick", function(self)
    ActionButton.Update(self)
    -- a faded bar shows itself for a moment when one of its buttons is used (keybind or click)
    if self.bar and self.bar.Reveal then self.bar:Reveal() end
  end)
  b:HookScript("OnAttributeChanged", function(self, attr, value)
    if attr == "action" and self.kind == "action" then
      self.action = value
      ActionButton.Update(self)
    end
  end)

  table.insert(buttons, b)
  return b
end

-- Size / text visibility (called by the bar on layout changes)
-- Border styles (per bar setting "border"):
--   thin   1px dark edge, no inner shadow
--   framed 2px dark frame + soft 4px inner shadow (default)
--   heavy  3px dark frame + soft 5px inner shadow
-- frame width per style; all are light now: a hairline, a hairline + soft
-- inner shadow (default), or 2px + a deeper shadow
local BORDERS = { thin = 1, framed = 1, heavy = 2 }
local SHADE = { framed = { 3, 0.34 }, heavy = { 4, 0.46 } } -- inner shadow: depth, darkness
ActionButton.BORDERS = BORDERS

-- Soft inner shadow: four gradient strips along the inside of the icon that
-- fade from a translucent black at the edge to nothing, so the frame blends
-- into the icon instead of a hard light line. Depth set per style.
local function setGradient(t, orientation, a1, a2, c)
  c = c or 0 -- 0 = black (shadow), 1 = white (glow)
  -- newer API (color objects) first, older SetGradientAlpha as fallback
  if CreateColor and pcall(t.SetGradient, t, orientation, CreateColor(c, c, c, a1), CreateColor(c, c, c, a2)) then return end
  if t.SetGradientAlpha then t:SetGradientAlpha(orientation, c, c, c, a1, c, c, c, a2) end
end

-- Lit state: the inner shadow's twin in white. Steady = active (stance,
-- form, aspect, auto-attack, current pet command); faint = pet autocast.
local GLOW_DEPTH, GLOW_ALPHA = 7, 0.55

local function makeGlow(b)
  local g = CreateFrame("Frame", nil, b.over)
  g:SetAllPoints(b.icon)
  local function strip(p1, p2, horizontal, orientation, aMin, aMax)
    local t = g:CreateTexture(nil, "OVERLAY", nil, 1)
    t:SetTexture(Theme.media.flat)
    t:SetPoint(p1, g, p1)
    t:SetPoint(p2, g, p2)
    if horizontal then t:SetHeight(GLOW_DEPTH) else t:SetWidth(GLOW_DEPTH) end
    setGradient(t, orientation, aMin, aMax, 1)
  end
  strip("TOPLEFT", "TOPRIGHT", true, "VERTICAL", 0, GLOW_ALPHA)
  strip("BOTTOMLEFT", "BOTTOMRIGHT", true, "VERTICAL", GLOW_ALPHA, 0)
  strip("TOPLEFT", "BOTTOMLEFT", false, "HORIZONTAL", GLOW_ALPHA, 0)
  strip("TOPRIGHT", "BOTTOMRIGHT", false, "HORIZONTAL", 0, GLOW_ALPHA)
  local pulse = g:CreateAnimationGroup()
  pulse:SetLooping("BOUNCE")
  local a = pulse:CreateAnimation("Alpha")
  a:SetFromAlpha(1)
  a:SetToAlpha(0.2)
  a:SetDuration(0.9)
  if a.SetSmoothing then a:SetSmoothing("IN_OUT") end
  g.pulse = pulse
  g:Hide()
  b.glow = g
end

local function setLit(b, active, auto)
  ns.Look:LitButton(b, active)
  if not (active or auto) then
    if b.glow then b.glow.pulse:Stop(); b.glow:Hide() end
    return
  end
  if not b.glow then makeGlow(b) end
  local g = b.glow
  g:Show()
  if active then
    g.pulse:Stop()
    g:SetAlpha(1)
  else
    g.pulse:Stop()
    g:SetAlpha(0.35) -- autocast: the same glow, faint and still
  end
end

local function makeEdge(b)
  b.edge = {}
  local function strip(p1, p2, horizontal, orientation, aMin, aMax)
    local t = b:CreateTexture(nil, "ARTWORK", nil, 2)
    t:SetTexture(Theme.media.flat)
    t:SetPoint(p1, b.icon, p1)
    t:SetPoint(p2, b.icon, p2)
    t.horizontal = horizontal
    t.orientation, t.darkAtMax = orientation, aMax > aMin
    setGradient(t, orientation, aMin, aMax)
    table.insert(b.edge, t)
  end
  -- "min" is the left / bottom end of the gradient, "max" the right / top end
  strip("TOPLEFT", "TOPRIGHT", true, "VERTICAL", 0, 0.5)         -- top: dark at the top
  strip("BOTTOMLEFT", "BOTTOMRIGHT", true, "VERTICAL", 0.5, 0)   -- bottom: dark at the bottom
  strip("TOPLEFT", "BOTTOMLEFT", false, "HORIZONTAL", 0.5, 0)    -- left: dark at the left
  strip("TOPRIGHT", "BOTTOMRIGHT", false, "HORIZONTAL", 0, 0.5)  -- right: dark at the right
end

function ActionButton.Style(b, size, opts)
  b:SetSize(size, size)
  local style = opts.border or "framed"
  local border = BORDERS[style] or 2
  b.icon:ClearAllPoints()
  b.icon:SetPoint("TOPLEFT", border, -border)
  b.icon:SetPoint("BOTTOMRIGHT", -border, border)
  if not b.edge then makeEdge(b) end
  local framed = style ~= "thin"
  local shade = SHADE[style]
  local depth = shade and shade[1] or 0
  for _, t in ipairs(b.edge) do
    if t.horizontal then t:SetHeight(depth) else t:SetWidth(depth) end
    t:SetShown(framed)
    if shade then
      if t.darkAtMax then setGradient(t, t.orientation, 0, shade[2]) else setGradient(t, t.orientation, shade[2], 0) end
    end
  end
  b.bevelTop:Hide() -- replaced by the soft inner shadow
  b.bevelBottom:Hide()
  local small = size < 34
  b.hotkey:SetFont(Theme.media.font, small and 9 or 10, "OUTLINE")
  b.count:SetFont(Theme.media.font, small and 10 or 11, "OUTLINE")
  b.cdText:SetFont(Theme.media.font, math.max(11, math.floor(size * 0.36)), "OUTLINE")
  b.showKeybind = opts.showKeybinds ~= false
  b.showMacro = opts.showMacroNames and true or false
  b.showCount = opts.showCounts ~= false
  b.showEmpty = opts.showEmpty ~= false -- empty slots shown by default
  -- on a glass plate the bar already has depth: no per-button shadow
  if b.shadow then b.shadow:SetShown(opts.backdrop == "none") end
  ns.Look:Button(b, size) -- the skin's rim, if it has one
  ActionButton.Update(b)
end

--------------------------------------------------------------------------
-- Updates
--------------------------------------------------------------------------

-- Buttons with a cooldown number to count down (b.cdEnd: when it is over; b.cdDur: for the
-- tooltip's bar). onUpdate runs only while there are any, or something to draw.
local counting = {}
local function countDown(b, finish, duration)
  b.cdEnd, b.cdDur = finish, duration
  if finish then
    counting[b] = true
    if ActionButton.eventFrame then ActionButton.eventFrame:Show() end
  else
    b.cdText:SetText("")
  end
end

-- b.cdStart, b.cdLength: what the sweep was given last (cdStart false: none), so the same
-- cooldown isn't set again on every event.
function ActionButton.ClearCooldown(b)
  if b.cdStart ~= false then
    b.cdStart = false
    b.cooldown:Clear()
  end
  countDown(b, nil)
end

-- the game's own countdown number, for times we can't read
local function showGameNumber(b, on)
  if b.gameNumber == on then return end
  b.gameNumber = on
  b.cooldown:SetHideCountdownNumbers(not on)
end

local function setCooldown(b, start, duration, enable)
  local s, d = Plain(start), Plain(duration)
  if not (s and d) then
    -- secret timing: let the widget draw it if it can, no number
    b.cdStart = nil
    countDown(b, nil)
    if not pcall(b.cooldown.SetCooldown, b.cooldown, start, duration) then b.cooldown:Clear() end
    return
  end
  local e = Plain(enable) -- 1/0 from the older calls, true/false from the newer ones
  if d <= 0 or not (e == nil or e == true or e == 1) then return ActionButton.ClearCooldown(b) end
  if b.cdStart == s and b.cdLength == d then return end
  b.cdStart, b.cdLength = s, d
  b.cooldown:SetCooldown(s, d)
  if d > GCD_MAX then countDown(b, s + d, d) else countDown(b, nil) end
end

-- Secret cooldown times: the game hands us a duration object that the swipe draws by
-- itself; the countdown number then comes from the game too (we can't read the time),
-- following "Show Numbers for Cooldowns".
local function setCooldownObject(b, durationObject)
  b.cdStart = nil
  countDown(b, nil)
  if not pcall(b.cooldown.SetCooldownFromDurationObject, b.cooldown, durationObject) then b.cooldown:Clear() end
  showGameNumber(b, ActionButton.ShowNumbers())
end

-- info: SpellCooldownInfo. Plain times when the game gives them (our numbers, the global
-- cooldown as a sweep only), else the duration object of getDuration(what).
local function setCooldownInfo(b, info, getDuration, what)
  if info and Plain(info.startTime) and Plain(info.duration) then
    showGameNumber(b, false)
    setCooldown(b, info.startTime, info.duration, info.isEnabled)
  elseif info and info.isActive then -- (never secret)
    setCooldownObject(b, getDuration(what))
  else
    ActionButton.ClearCooldown(b)
  end
end

local function setActionCooldown(b, action)
  setCooldownInfo(b, C_ActionBar.GetActionCooldown(action), C_ActionBar.GetActionCooldownDuration, action)
end

local function setUsable(b, usable, noMana)
  local ok = Plain(usable)
  local mana = Plain(noMana)
  if ok == false or mana then
    b.icon:SetDesaturated(true)          -- DESIGN.md "no resource": grey + dim
    b.icon:SetVertexColor(0.6, 0.6, 0.6)
  else
    local grey, light = ns.Look:Calm()
    b.icon:SetDesaturation(grey)
    b.icon:SetVertexColor(light, light, light)
  end
end

local function setHotkey(b)
  local key = b.bindingCommand and GetBindingKey(b.bindingCommand)
  b.hotkey:SetText(b.showKeybind ~= false and ActionButton.FormatKey(key) or "")
end

-- count / charges: the game's own display text (item counts, charges,
-- reagent counts) goes straight to the label, secret or not
local function setCount(b, action)
  local display = b.showCount ~= false and C_ActionBar.GetActionDisplayCount(action)
  if type(display) == "nil" or type(display) == "boolean" then display = "" end
  b.count:SetText(display)
end

local function setCurrent(b, action)
  local current = Plain(C_ActionBar.IsCurrentAction(action)) or Plain(C_ActionBar.IsAutoRepeatAction(action))
  setLit(b, current and true or false)
end

local function updateAction(b)
  local action = b.action
  if not action then return end
  local has = Plain(C_ActionBar.HasAction(action))
  b.hasAction = has and true or false
  if has then b.icon:SetTexture(C_ActionBar.GetActionTexture(action)) else b.icon:SetTexture(nil) end
  b:SetAlpha((has or ActionButton.showGrid or b.showEmpty) and 1 or 0) -- empty slots: per bar setting
  b.bg:SetAlpha(has and 1 or (b.emptyBgAlpha or 0.35)) -- empty slots are translucent: the glass plate shows through

  if not has then
    b.count:SetText(""); b.macro:SetText("")
    b.rangeTint:Hide(); b.rangeLine:Hide(); setLit(b, false)
    ActionButton.ClearCooldown(b)
    setHotkey(b)
    return
  end

  setCount(b, action)

  b.macro:SetText("")
  if b.showMacro and not Plain(C_ActionBar.IsConsumableAction(action)) then
    local name = C_ActionBar.GetActionText(action)
    if type(name) ~= "nil" then b.macro:SetText(name) end
  end

  setActionCooldown(b, action)
  setUsable(b, C_ActionBar.IsUsableAction(action))
  setCurrent(b, action)
  ActionButton.UpdateRange(b)
  setHotkey(b)
end

local function showRange(b, out)
  b.rangeTint:SetShown(out)
  b.rangeLine:SetShown(out)
  if out then
    b.hotkey:SetTextColor(0.9, 0.5, 0.45) -- soft red
  else
    b.hotkey:SetTextColor(Theme:Color("text"))
  end
end

-- Asked once, then the game tells when it changes (ACTION_RANGE_CHECK_UPDATE). Asked for
-- again each time: Blizzard's own buttons switch a slot off when they leave it. We never do,
-- they may still need it.
function ActionButton.UpdateRange(b)
  C_ActionBar.EnableActionRangeCheck(b.action, true)
  showRange(b, Plain(C_ActionBar.IsActionInRange(b.action)) == false)
end

-- Class bar: stances / forms / auras
-- Stance Bar button that holds a plain spell (hunter aspects): by name, so the
-- highest rank is used; "active" = its buff is on you.
local function updateClassSpell(b)
  local spell = b.spellName or b.spellID
  b.icon:SetTexture(C_Spell.GetSpellTexture(spell))
  setCooldownInfo(b, C_Spell.GetSpellCooldown(spell), C_Spell.GetSpellCooldownDuration, spell)
  setUsable(b, C_Spell.IsSpellUsable(spell))
  local active = ActionButton.PlayerHasAuraNamed(b.spellName)
  if not active and b.spellID and C_Spell and C_Spell.IsActiveSpell then -- forms, stances
    local ok, on = pcall(C_Spell.IsActiveSpell, b.spellID)
    active = ok and Plain(on) == true
  end
  setLit(b, active)
  setHotkey(b)
end

-- your buffs by name and by spell, read once for all buttons (each read of an
-- aura is a new table); read again after auraStale
local auraNames, auraSpells, auraStale = {}, {}, true
local function readAuras()
  if not auraStale then return end
  auraStale = false
  wipe(auraNames); wipe(auraSpells)
  for i = 1, 40 do
    local aura = Compat.GetAuraByIndex("player", i, "HELPFUL")
    if not aura then return end
    local name, spell = Plain(aura.name), Plain(aura.spellId)
    if name then auraNames[name] = true end
    if spell then auraSpells[spell] = true end
  end
end

-- buff on the player by name (any rank)
function ActionButton.PlayerHasAuraNamed(name)
  if not name then return false end
  readAuras()
  return auraNames[name] or false
end

local function updateSpell(b)
  if b.spellOnly then return updateClassSpell(b) end
  local i = b.formIndex
  if not i then return end
  local icon, active, castable, spellID = GetShapeshiftFormInfo(i)
  spellID = Plain(spellID)
  b.spellID = spellID
  -- some "forms" (hunter aspects, paladin auras on this client) come without
  -- an icon or report themselves inactive / not castable: fall back to the
  -- spell itself and to the buff on the player.
  if type(icon) == "nil" and spellID then icon = C_Spell.GetSpellTexture(spellID) end
  b.icon:SetTexture(icon)
  setCooldown(b, GetShapeshiftFormCooldown(i))

  local usable = Plain(castable)
  if usable ~= true and spellID and Plain((C_Spell.IsSpellUsable(spellID))) then usable = true end
  setUsable(b, usable ~= false, false)

  local isActive = Plain(active) and true or false
  if not isActive and spellID then isActive = ActionButton.PlayerHasAura(spellID) end
  setLit(b, isActive)
  setHotkey(b)
end

-- Is this spell's buff on the player? (aspects, auras, stances as buffs)
function ActionButton.PlayerHasAura(spellID)
  readAuras()
  return auraSpells[spellID] or false
end

-- Pet bar
local function updatePet(b)
  local i = b.petIndex
  local name, texture, isToken, isActive, autoCastAllowed, autoCastEnabled = GetPetActionInfo(i)
  if type(name) == "nil" and type(texture) == "nil" then
    b.icon:SetTexture(nil)
    b:SetAlpha((ActionButton.showGrid or b.showEmpty) and 1 or 0)
    setLit(b, false)
    return
  end
  b:SetAlpha(1)
  b.icon:SetTexture(Plain(isToken) and _G[texture] or texture)
  setCooldown(b, GetPetActionCooldown(i))
  local auto = Plain(autoCastEnabled) and true or false
  setLit(b, Plain(isActive) and true or false, auto) -- current command: steady glow; autocast: pulse
  local usable = true
  if GetPetActionSlotUsable then usable = GetPetActionSlotUsable(i) end
  setUsable(b, usable, false)
  setHotkey(b)
end

-- Totem bar (shaman)
local function updateTotem(b)
  local haveTotem, name, start, duration, icon = GetTotemInfo(b.totemSlot)
  if Plain(haveTotem) and type(icon) ~= "nil" then
    b.icon:SetTexture(icon)
    b:SetAlpha(1)
    setCooldown(b, start, duration)
    if Plain(start) and Plain(duration) then countDown(b, start + duration, duration) end
  else
    b.icon:SetTexture(nil)
    b:SetAlpha((ActionButton.showGrid or b.showEmpty) and 0.35 or 0) -- empty totem slot
    ActionButton.ClearCooldown(b)
  end
end

function ActionButton.Update(b)
  if b.kind == "action" then updateAction(b)
  elseif b.kind == "spell" then updateSpell(b)
  elseif b.kind == "pet" then updatePet(b)
  elseif b.kind == "totem" then updateTotem(b) end
end

function ActionButton.UpdateAll(kind)
  auraStale = true
  for _, b in ipairs(buttons) do
    if not kind or b.kind == kind then
      ns:SafeCall("ActionButton:Update", ActionButton.Update, b)
    end
  end
end

--------------------------------------------------------------------------
-- Shared events and tickers
--------------------------------------------------------------------------

-- Click on key down or up, following Blizzard's "ActionButtonUseKeyDown"
-- option (secure action buttons only act on the matching press).
function ActionButton.ApplyClickMode(b)
  if InCombatLockdown() then return end
  if GetCVarBool and GetCVarBool("ActionButtonUseKeyDown") then
    b:RegisterForClicks("AnyDown")
  else
    b:RegisterForClicks("AnyUp")
  end
end

-- empty slots show while something is being dragged or Edit Mode is open
ActionButton.dragging = false
function ActionButton.RefreshGrid()
  ActionButton.showGrid = ActionButton.dragging or (ns.Movers.unlocked and true)
    or ActionButton.previewSlots or false -- (ActionBars:ShowSlots)
  ActionButton.UpdateAll()
end

-- What each event changes. In a fight several come every frame: they only mark
-- the parts, and the parts are drawn once, on the next frame (flush), on the
-- buttons you can see.
--   all      everything on every button, hidden ones too
--   action   everything on the action buttons
--   state    icon and "in use" glow     count     charges, item counts
--   cooldown, usable, range, hotkey     spell, pet, totem   those buttons, whole
local EVENT_PARTS = {
  PLAYER_ENTERING_WORLD = { "all" },
  SPELLS_CHANGED = { "action" },
  UPDATE_BINDINGS = { "hotkey" },
  ACTIONBAR_UPDATE_STATE = { "state", "spell" },
  START_AUTOREPEAT_SPELL = { "state" }, STOP_AUTOREPEAT_SPELL = { "state" },
  TRADE_SKILL_SHOW = { "state" }, TRADE_SKILL_CLOSE = { "state" },
  SPELL_UPDATE_USABLE = { "spell" }, -- (action slots: ACTION_USABLE_CHANGED)
  PLAYER_MOUNT_DISPLAY_CHANGED = { "usable" },
  ACTIONBAR_UPDATE_COOLDOWN = { "cooldown", "spell" },
  SPELL_UPDATE_CHARGES = { "count", "cooldown" },
  BAG_UPDATE = { "count", "usable" },
  PLAYER_TARGET_CHANGED = { "state", "usable", "range" },
  ACTIONBAR_PAGE_CHANGED = { "range" }, UPDATE_BONUS_ACTIONBAR = { "range" }, -- (UpdateRange)
  -- a fight hides the times and your buffs; macros follow [combat]
  PLAYER_REGEN_ENABLED = { "state", "usable", "cooldown", "spell", "pet" },
  PLAYER_REGEN_DISABLED = { "state", "usable", "cooldown", "spell", "pet" },
  UPDATE_SHAPESHIFT_FORM = { "action", "spell" }, UPDATE_SHAPESHIFT_FORMS = { "action", "spell" },
  UPDATE_SHAPESHIFT_COOLDOWN = { "spell" }, UPDATE_SHAPESHIFT_USABLE = { "usable", "spell" },
  PET_BAR_UPDATE = { "pet" }, PET_BAR_UPDATE_COOLDOWN = { "pet" }, PET_UI_UPDATE = { "pet" },
  PLAYER_TOTEM_UPDATE = { "totem" },
}
-- the same, for you only
local PLAYER_PARTS = {
  UNIT_AURA = { "spell" }, -- aspects / auras as buffs
  UNIT_INVENTORY_CHANGED = { "count", "usable", "state" },
  UNIT_PET = { "pet" },
}
-- your buffs may read differently after these
local AURA_EVENTS = { UNIT_AURA = true, PLAYER_REGEN_ENABLED = true, PLAYER_REGEN_DISABLED = true }
local OTHER_EVENTS = { "ACTIONBAR_SLOT_CHANGED", "ACTION_RANGE_CHECK_UPDATE", "ACTION_USABLE_CHANGED",
  "ACTIONBAR_SHOWGRID", "ACTIONBAR_HIDEGRID", "CVAR_UPDATE" }

-- parts: see above; by slot: slots (what it holds changed), outOfRange (yes / no),
-- usable (the game's ActionUsableState). Two of them: a mark set while drawing waits
-- for the next frame.
local function newMarks() return { parts = {}, slots = {}, outOfRange = {}, usable = {} } end
local marks, spareMarks = newMarks(), newMarks()
local anyMarks = false

local function marked()
  anyMarks = true
  if ActionButton.eventFrame then ActionButton.eventFrame:Show() end
end

function ActionButton.Queue(...)
  for i = 1, select("#", ...) do marks.parts[select(i, ...)] = true end
  marked()
end

local function updateParts(b, m)
  local parts = m.parts
  if parts.hotkey and b.kind ~= "totem" then setHotkey(b) end
  if b.kind ~= "action" then
    if parts[b.kind] then ActionButton.Update(b) end
    return
  end
  local action = b.action
  if not action then return end
  if parts.action or m.slots[action] then return ActionButton.Update(b) end
  if not b.hasAction then return end -- filled: ACTIONBAR_SLOT_CHANGED
  if parts.state then
    b.icon:SetTexture(C_ActionBar.GetActionTexture(action)) -- a macro's icon follows its conditions
    setCurrent(b, action)
  end
  if parts.count then setCount(b, action) end
  if parts.cooldown then setActionCooldown(b, action) end
  local usable, out = m.usable[action], m.outOfRange[action]
  if parts.usable then setUsable(b, C_ActionBar.IsUsableAction(action))
  elseif usable then setUsable(b, usable.usable, usable.noMana) end
  if parts.range then ActionButton.UpdateRange(b)
  elseif out ~= nil then showRange(b, out) end
end

local function flush()
  local m = marks
  marks, spareMarks = spareMarks, m
  anyMarks = false
  if m.parts.all then
    ActionButton.UpdateAll()
  else
    for _, b in ipairs(buttons) do
      if b:IsVisible() then ns:SafeCall("ActionButton:Update", updateParts, b, m) end
    end
  end
  for _, t in pairs(m) do wipe(t) end
end

local onEvent, onUpdate

-- Cooldown numbers follow Blizzard's own "Show Numbers for Cooldowns" option
-- (CVar countdownForCooldowns), so our setting and Blizzard's are the same switch
-- (the settings page writes it as a game-setting row, through the CVar guard).
local showNumbers -- read once, again on CVAR_UPDATE
function ActionButton.ShowNumbers()
  if showNumbers == nil then showNumbers = GetCVarBool("countdownForCooldowns") and true or false end
  return showNumbers
end

-- Created on demand (no frames at file scope): only when the module enables.
function ActionButton:EnableEvents()
  if self.eventFrame then return end
  local events = CreateFrame("Frame")
  self.eventFrame = events
  for e in pairs(EVENT_PARTS) do pcall(events.RegisterEvent, events, e) end
  for e in pairs(PLAYER_PARTS) do pcall(events.RegisterUnitEvent, events, e, "player") end
  for _, e in ipairs(OTHER_EVENTS) do pcall(events.RegisterEvent, events, e) end
  events:SetScript("OnEvent", onEvent)
  events:SetScript("OnUpdate", onUpdate)
end

local function otherEvent(event, arg1, arg2, arg3)
  if event == "ACTION_RANGE_CHECK_UPDATE" then -- slot, in range, was it checked at all
    marks.outOfRange[arg1] = Plain(arg3) == true and Plain(arg2) == false
    marked()
  elseif event == "ACTION_USABLE_CHANGED" then
    for _, change in ipairs(arg1) do marks.usable[change.slot] = change end
    marked()
  elseif event == "ACTIONBAR_SLOT_CHANGED" then
    if arg1 == 0 then return ActionButton.Queue("action") end
    marks.slots[arg1] = true
    marked()
  elseif event == "CVAR_UPDATE" then
    if arg1 == "countdownForCooldowns" or arg1 == "COUNTDOWN_FOR_COOLDOWNS_TEXT" then
      showNumbers = nil
      ActionButton.UpdateAll() -- Blizzard's "Show Numbers for Cooldowns" changed
    end
    if arg1 == "ACTION_BUTTON_USE_KEY_DOWN" or arg1 == "ActionButtonUseKeyDown" then
      ns:RunAfterCombat(function() for _, b in ipairs(buttons) do ActionButton.ApplyClickMode(b) end end)
    end
  else -- the grid
    ActionButton.dragging = event == "ACTIONBAR_SHOWGRID"
    ActionButton.RefreshGrid()
  end
end

onEvent = function(_, event, ...)
  local parts = EVENT_PARTS[event] or PLAYER_PARTS[event]
  if not parts then return ns:SafeCall("ActionButton:event", otherEvent, event, ...) end
  if AURA_EVENTS[event] then auraStale = true end
  ActionButton.Queue(unpack(parts))
end

-- cooldown numbers, ten times a second while there are any
local elapsedCd = 0
onUpdate = function(self, elapsed)
  if anyMarks then flush() end
  if not next(counting) then
    if not anyMarks then self:Hide() end -- until the next event or cooldown
    return
  end
  elapsedCd = elapsedCd + elapsed
  if elapsedCd < 0.1 then return end
  elapsedCd = 0
  local now, numbers = GetTime(), ActionButton.ShowNumbers()
  for b in pairs(counting) do
    local left = b.cdEnd and b.cdEnd - now
    if not left or left <= 0 then
      counting[b] = nil
      countDown(b, nil)
    else
      b.cdText:SetText(numbers and formatCooldown(left) or "")
    end
  end
end
