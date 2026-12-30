local addonName, ns = ...

-- Minimal widget kit for Shards windows.

local Theme = ns.Theme
local Widgets = {}
ns.Widgets = Widgets

function Widgets:Label(parent, text, size, color)
  local fs = Theme:CreateFontString(parent, size)
  fs:SetJustifyH("LEFT")
  fs:SetText(text or "")
  if color then fs:SetTextColor(Theme:Color(color)) end
  return fs
end

function Widgets:Header(parent, text)
  local fs = self:Label(parent, text, 15, "accent")
  return fs
end

function Widgets:Button(parent, text, width, onClick)
  local b = CreateFrame("Button", nil, parent, "BackdropTemplate")
  b:SetSize(width or 120, 24)
  Theme:ApplyBackdrop(b)
  b:SetBackdropColor(Theme:Color("raised"))
  Theme:CreateShadow(b, 1)
  local label = Theme:CreateFontString(b)
  label:SetPoint("CENTER")
  label:SetText(text or "")
  b.label = label
  -- hover: brighten the label (backdrop colour is owned by callers for selected states)
  b:SetScript("OnEnter", function(self) self.label:SetTextColor(Theme:Color("focus")) end)
  b:SetScript("OnLeave", function(self) self.label:SetTextColor(Theme:Color(self.restColor or "text")) end)
  b:SetScript("OnClick", function(self, ...) if onClick then onClick(self, ...) end end)
  function b:SetText(t) self.label:SetText(t) end
  return b
end

-- Checkbox: get() returns current value, set(value) stores it.
function Widgets:Checkbox(parent, text, get, set, tooltip)
  local cb = CreateFrame("CheckButton", nil, parent, "UICheckButtonTemplate")
  cb:SetSize(24, 24)
  local label = Theme:CreateFontString(cb)
  label:SetPoint("LEFT", cb, "RIGHT", 4, 0)
  label:SetText(text)
  cb.label = label
  cb:SetHitRectInsets(0, -label:GetStringWidth() - 8, 0, 0)
  cb:SetScript("OnShow", function(self) self:SetChecked(get() and true or false) end)
  cb:SetScript("OnClick", function(self) set(self:GetChecked() and true or false) end)
  if tooltip then
    cb:SetScript("OnEnter", function(self)
      GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
      GameTooltip:SetText(tooltip, nil, nil, nil, nil, true)
      GameTooltip:Show()
    end)
    cb:SetScript("OnLeave", GameTooltip_Hide)
  end
  cb:SetChecked(get() and true or false)
  ns.Kit:DressCheck(cb) -- after SetScript: hooks survive
  return cb
end

-- Stepper: [-] value [+]. Gamepad friendly alternative to a slider.
function Widgets:Stepper(parent, text, opts)
  -- opts = { get, set, min, max, step, format, labelWidth, valueWidth }
  local labelWidth = opts.labelWidth or 150
  local valueWidth = opts.valueWidth or 50
  local holder = CreateFrame("Frame", nil, parent)
  holder:SetSize(labelWidth + valueWidth + 56, 24)

  local label = Theme:CreateFontString(holder)
  label:SetPoint("LEFT")
  label:SetWidth(labelWidth - 4)
  label:SetJustifyH("LEFT")
  label:SetText(text)

  local value = Theme:CreateFontString(holder)
  value:SetWidth(valueWidth)

  local function refresh()
    value:SetText((opts.format or "%.2f"):format(opts.get()))
  end

  local function change(delta)
    local v = opts.get() + delta
    v = math.max(opts.min, math.min(opts.max, v))
    v = math.floor(v / opts.step + 0.5) * opts.step
    opts.set(v)
    refresh()
  end

  local minus = self:Button(parent, "-", 24, function() change(-opts.step) end)
  minus:SetParent(holder)
  minus:SetPoint("LEFT", holder, "LEFT", labelWidth, 0)
  value:SetPoint("LEFT", minus, "RIGHT", 4, 0)
  local plus = self:Button(parent, "+", 24, function() change(opts.step) end)
  plus:SetParent(holder)
  plus:SetPoint("LEFT", value, "RIGHT", 4, 0)

  holder:SetScript("OnShow", refresh)
  refresh()
  holder.Refresh = refresh
  return holder
end

function Widgets:EditBox(parent, width)
  local eb = CreateFrame("EditBox", nil, parent, "BackdropTemplate")
  eb:SetSize(width or 160, 24)
  eb:SetAutoFocus(false)
  eb:SetFont(Theme.media.font, Theme:TextSize(12), "")
  eb:SetTextInsets(6, 6, 0, 0)
  Theme:ApplyBackdrop(eb)
  eb:SetScript("OnEscapePressed", eb.ClearFocus)
  eb:SetScript("OnEnterPressed", eb.ClearFocus)
  return eb
end

-- Segmented choice: a label and one button per option; the selected option
-- is highlighted. options = { { value, "Label" }, ... }
function Widgets:Segment(parent, text, options, get, set, labelWidth, buttonWidth)
  labelWidth, buttonWidth = labelWidth or 110, buttonWidth or 64
  local holder = CreateFrame("Frame", nil, parent)
  local label = Theme:CreateFontString(holder)
  label:SetPoint("LEFT")
  label:SetWidth(labelWidth - 4)
  label:SetJustifyH("LEFT")
  label:SetText(text)

  local buttons = {}
  local function refresh()
    for _, b in ipairs(buttons) do
      b:SetBackdropColor(Theme:Color(get() == b.value and "selected" or "raised"))
    end
  end
  local prev
  for _, opt in ipairs(options) do
    local b = self:Button(parent, opt[2], buttonWidth, function() set(opt[1]); refresh() end)
    b:SetParent(holder)
    b:SetHeight(22)
    b.value = opt[1]
    if prev then b:SetPoint("LEFT", prev, "RIGHT", 4, 0) else b:SetPoint("LEFT", holder, "LEFT", labelWidth, 0) end
    table.insert(buttons, b)
    prev = b
  end
  holder:SetSize(labelWidth + #options * (buttonWidth + 4), 24)
  holder:SetScript("OnShow", refresh)
  holder.Refresh = refresh
  refresh()
  return holder
end

--------------------------------------------------------------------------
-- Settings window controls (v2). Each returns a frame with :Refresh() and
-- :SetActive(bool) (greyed out and not clickable when false).
--------------------------------------------------------------------------

local function tex(frame, layer, key, alpha)
  local t = frame:CreateTexture(nil, layer or "BACKGROUND")
  t:SetTexture(Theme.media.flat)
  if key then
    local r, g, b, a = Theme:Color(key)
    t:SetVertexColor(r, g, b, alpha or a or 1)
  end
  return t
end
Widgets.Tex = tex

local function paint(t, key, alpha)
  local r, g, b, a = Theme:Color(key)
  t:SetVertexColor(r, g, b, alpha or a or 1)
end
Widgets.Paint = paint

local function focusRing(b)
  b.ring = Theme:CreateRing(b)
  b.ring:SetColor("focus", 0.9)
  b.ring:Hide()
  function b:SetKitFocus(on) self.ring:SetShown(on and true or false) end
end

-- On / off switch (36 x 20): primary track with a light knob when on.
function Widgets:Switch(parent, get, set, small)
  local w, h = small and 32 or 36, small and 18 or 20
  local k = h - 6
  local b = CreateFrame("Button", nil, parent)
  b:SetSize(w, h)
  b.track = tex(b, "BACKGROUND")
  b.track:SetAllPoints()
  b.knob = tex(b, "ARTWORK")
  b.knob:SetSize(k, k)
  focusRing(b)
  function b:Refresh()
    local on = get() and true or false
    paint(self.track, on and "primary" or "raisedHover")
    paint(self.knob, on and "text" or "textMuted")
    self.knob:ClearAllPoints()
    self.knob:SetPoint("LEFT", on and (w - k - 3) or 3, 0)
  end
  function b:SetActive(v) self:SetEnabled(v); self:SetAlpha(v and 1 or 0.4) end
  b:SetScript("OnClick", function(self) set(not get()); self:Refresh() end)
  b.padActions = function(self) -- with a pad: what A does
    return self:IsEnabled() and { PAD1 = { get() and "Turn off" or "Turn on", function() self:Click() end } } or {}
  end
  b:SetScript("OnShow", b.Refresh)
  b:Refresh()
  return b
end

-- Segmented choice: options { { value, "Label" }, ... }; the chosen one is
-- primary. Each segment sizes to its label.
function Widgets:Segments(parent, options, get, set)
  local holder = CreateFrame("Frame", nil, parent)
  holder.bg = tex(holder, "BACKGROUND", "track")
  holder.bg:SetAllPoints()
  holder.buttons = {}
  local x = 2
  for _, opt in ipairs(options) do
    local b = CreateFrame("Button", nil, holder)
    b.value = opt[1]
    b.bg = tex(b, "BACKGROUND")
    b.bg:SetAllPoints()
    b.label = Theme:CreateFontString(b, 12, "OVERLAY", nil, "semibold")
    b.label:SetPoint("CENTER")
    b.label:SetText(opt[2])
    b:SetSize(math.max(36, (ns.Compat.Plain(b.label:GetStringWidth()) or 30) + 20), 24)
    b:SetPoint("LEFT", x, 0)
    x = x + b:GetWidth() + 2
    focusRing(b)
    b:SetScript("OnClick", function() set(opt[1]); holder:Refresh() end)
    b:SetScript("OnEnter", function(self) if not self.on then self.label:SetTextColor(Theme:Color("text")) end end)
    b:SetScript("OnLeave", function() holder:Refresh() end)
    table.insert(holder.buttons, b)
  end
  holder:SetSize(x, 28)
  function holder:Refresh()
    local v = get()
    for _, b in ipairs(self.buttons) do
      b.on = b.value == v
      b.bg:SetShown(b.on)
      if b.on then paint(b.bg, "primary") end
      b.label:SetTextColor(Theme:Color(b.on and "primaryText" or "textSecondary"))
    end
  end
  -- with a pad: the option before / after; wrap: from the last to the first
  function holder:Step(step, wrap)
    local v, n = get(), #options
    local at = 0
    for i, opt in ipairs(options) do if opt[1] == v then at = i end end
    local to = at == 0 and 1 or at + step
    if wrap then to = (to - 1) % n + 1 end
    if to >= 1 and to <= n and to ~= at then set(options[to][1]); self:Refresh() end
  end
  function holder:SetActive(v)
    for _, b in ipairs(self.buttons) do b:SetEnabled(v) end
    self:SetAlpha(v and 1 or 0.4)
  end
  holder:SetScript("OnShow", holder.Refresh)
  holder:Refresh()
  return holder
end

-- Range: [-] track value [+]. Buttons step (Shift: x5), the wheel steps,
-- clicking the track jumps. opts = { get, set, min, max, step, unit, fmt, scale }
function Widgets:Range(parent, opts)
  local holder = CreateFrame("Frame", nil, parent)
  holder:SetSize(26 + 6 + 110 + 6 + 58 + 6 + 26, 26)
  local scale = opts.scale or 1
  local function fmt(v)
    local shown = v * scale
    local s = opts.fmt and opts.fmt:format(shown) or (math.floor(shown) == shown and tostring(shown) or ("%.2f"):format(shown))
    local unit = opts.unit
    if unit and unit ~= "" then s = s .. (unit == "%" and "%" or (" " .. unit)) end
    return s
  end
  local function clamp(v)
    v = math.max(opts.min, math.min(opts.max, v))
    return math.floor(v / opts.step + 0.5) * opts.step
  end
  local function change(delta)
    if IsShiftKeyDown() then delta = delta * 5 end
    opts.set(clamp(opts.get() + delta))
    holder:Refresh()
  end
  -- with a pad: one step; held down on a long range it speeds up
  local run, last = 0, 0
  function holder:Step(step)
    local now = GetTime()
    run = now - last < 0.25 and run + 1 or 0
    last = now
    local fast = run > 8 and (opts.max - opts.min) / opts.step > 30 and 5 or 1
    local from = opts.get() or opts.min
    local to = clamp(from + step * fast * opts.step)
    if to ~= from then opts.set(to); holder:Refresh() end
  end
  local function stepButton(text, delta)
    local b = CreateFrame("Button", nil, holder)
    b:SetSize(26, 26)
    b.bg = tex(b, "BACKGROUND", "raised")
    b.bg:SetAllPoints()
    local fs = Theme:CreateFontString(b, 14, "OVERLAY", nil, "semibold")
    fs:SetPoint("CENTER", 0, 1)
    fs:SetText(text)
    focusRing(b)
    b:SetScript("OnClick", function() change(delta) end)
    b:SetScript("OnEnter", function(self) paint(self.bg, "raisedHover") end)
    b:SetScript("OnLeave", function(self) paint(self.bg, "raised") end)
    return b
  end
  local minus = stepButton("-", -opts.step)
  minus:SetPoint("LEFT")
  local bar = CreateFrame("Button", nil, holder)
  bar:SetSize(110, 14)
  bar:SetPoint("LEFT", minus, "RIGHT", 6, 0)
  bar.track = tex(bar, "BACKGROUND", "raisedHover")
  bar.track:SetHeight(4)
  bar.track:SetPoint("LEFT")
  bar.track:SetPoint("RIGHT")
  bar.fill = tex(bar, "ARTWORK", "primaryHover")
  bar.fill:SetHeight(4)
  bar.fill:SetPoint("LEFT")
  bar:SetScript("OnClick", function(self)
    local x = GetCursorPosition() / self:GetEffectiveScale()
    local left = self:GetLeft()
    if not left then return end
    local f = math.max(0, math.min(1, (x - left) / self:GetWidth()))
    opts.set(clamp(opts.min + f * (opts.max - opts.min)))
    holder:Refresh()
  end)
  holder.value = Theme:CreateFontString(holder, 12, "OVERLAY", nil, "semibold")
  holder.value:SetWidth(58)
  holder.value:SetJustifyH("RIGHT")
  holder.value:SetPoint("LEFT", bar, "RIGHT", 6, 0)
  local plus = stepButton("+", opts.step)
  plus:SetPoint("LEFT", holder.value, "RIGHT", 6, 0)
  holder:EnableMouseWheel(true)
  holder:SetScript("OnMouseWheel", function(_, delta) change(delta * opts.step) end)
  function holder:Refresh()
    local v = opts.get() or opts.min
    local f = (opts.max > opts.min) and (v - opts.min) / (opts.max - opts.min) or 0
    bar.fill:SetWidth(math.max(1, 110 * math.max(0, math.min(1, f))))
    self.value:SetText(fmt(v))
  end
  function holder:SetActive(v)
    minus:SetEnabled(v); plus:SetEnabled(v); bar:SetEnabled(v)
    self:EnableMouseWheel(v)
    self:SetAlpha(v and 1 or 0.4)
  end
  holder:SetScript("OnShow", holder.Refresh)
  holder:Refresh()
  return holder
end

-- Chips: several on / off switches as pills. items { { key, "Label" }, ... };
-- get(key) / set(key, value). Wraps onto more lines within maxWidth.
function Widgets:Chips(parent, items, get, set, maxWidth)
  local holder = CreateFrame("Frame", nil, parent)
  holder.chips = {}
  maxWidth = maxWidth or 420
  local x, y, lineH = 0, 0, 26
  for _, it in ipairs(items) do
    local b = CreateFrame("Button", nil, holder)
    b.key = it[1]
    b.bg = tex(b, "BACKGROUND")
    b.bg:SetAllPoints()
    b.label = Theme:CreateFontString(b, 12, "OVERLAY", nil, "semibold")
    b.label:SetPoint("CENTER")
    b.label:SetText(it[2])
    b:SetSize((ns.Compat.Plain(b.label:GetStringWidth()) or 40) + 22, 24)
    if x > 0 and x + b:GetWidth() > maxWidth then x, y = 0, y + lineH + 4 end
    b:SetPoint("TOPLEFT", x, -y)
    x = x + b:GetWidth() + 4
    focusRing(b)
    b:SetScript("OnClick", function(self) set(self.key, not get(self.key)); holder:Refresh() end)
    table.insert(holder.chips, b)
  end
  local width = 0
  for _, b in ipairs(holder.chips) do
    local _, _, _, bx = b:GetPoint(1)
    width = math.max(width, (bx or 0) + b:GetWidth())
  end
  holder:SetSize(math.max(1, width), y + lineH)
  function holder:Refresh()
    for _, b in ipairs(self.chips) do
      local on = get(b.key) and true or false
      paint(b.bg, on and "primary" or "raised")
      b.label:SetTextColor(Theme:Color(on and "primaryText" or "textMuted"))
    end
  end
  function holder:SetActive(v)
    for _, b in ipairs(self.chips) do b:SetEnabled(v) end
    self:SetAlpha(v and 1 or 0.4)
  end
  holder:SetScript("OnShow", holder.Refresh)
  holder:Refresh()
  return holder
end

-- One-line text field; saves on Enter or when focus leaves.
function Widgets:Input(parent, width, get, set, placeholder)
  local eb = CreateFrame("EditBox", nil, parent)
  eb:SetSize(width or 220, 26)
  eb:SetAutoFocus(false)
  eb:SetFont(Theme:Font("medium"), Theme:TextSize(12), "")
  eb:SetTextColor(Theme:Color("text"))
  eb:SetTextInsets(10, 10, 0, 0)
  eb.bg = tex(eb, "BACKGROUND", "raised")
  eb.bg:SetAllPoints()
  eb.ph = Theme:CreateFontString(eb, 12, "ARTWORK", nil, "medium")
  eb.ph:SetPoint("LEFT", 10, 0)
  eb.ph:SetTextColor(Theme:Color("textMuted"))
  eb.ph:SetText(placeholder or "")
  local function commit(self)
    set(self:GetText() or "")
    self:ClearFocus()
  end
  eb:SetScript("OnEnterPressed", commit)
  eb:SetScript("OnEscapePressed", function(self) self:SetText(get() or ""); self:ClearFocus() end)
  eb:SetScript("OnEditFocusLost", function(self) if (self:GetText() or "") ~= (get() or "") then set(self:GetText() or "") end end)
  eb:SetScript("OnTextChanged", function(self) self.ph:SetShown((self:GetText() or "") == "" and not self:HasFocus()) end)
  eb:SetScript("OnEditFocusGained", function(self) self.ph:Hide() end)
  function eb:Refresh()
    if not self:HasFocus() then self:SetText(get() or "") end
    self.ph:SetShown((self:GetText() or "") == "" and not self:HasFocus())
  end
  function eb:SetActive(v) self:EnableMouse(v); self:SetAlpha(v and 1 or 0.4); if not v then self:ClearFocus() end end
  -- gamepad: "clicking" the field focuses it
  function eb:Click() self:SetFocus() end
  eb:SetScript("OnShow", eb.Refresh)
  eb:Refresh()
  return eb
end

-- Small badge: kind = "neutral" | "warning" | "class" (a class colour)
function Widgets:Badge(parent, text, kind, classFile)
  local f = CreateFrame("Frame", nil, parent)
  f.bg = tex(f, "BACKGROUND")
  f.bg:SetAllPoints()
  f.text = Theme:CreateFontString(f, 10, "OVERLAY", nil, "semibold")
  f.text:SetPoint("CENTER")
  function f:Set(t, k, cls)
    self.text:SetText(t)
    if k == "warning" then
      paint(self.bg, "warning", 0.14)
      self.text:SetTextColor(Theme:Color("warning"))
    elseif k == "class" and cls then
      local r, g, b = Theme:ClassColor(cls)
      self.bg:SetVertexColor(r, g, b, 0.14)
      self.text:SetTextColor(r, g, b)
    else
      paint(self.bg, "raised")
      self.text:SetTextColor(Theme:Color("textSecondary"))
    end
    self:SetSize((ns.Compat.Plain(self.text:GetStringWidth()) or 30) + 12, 16)
  end
  f:Set(text, kind, classFile)
  return f
end

-- Multi-line text box that scrolls (profile strings). get() / set(text) are
-- optional; :GetText(), :SetText(t), :HighlightAll() for copy.
function Widgets:TextArea(parent, width, height, placeholder)
  local holder = CreateFrame("Frame", nil, parent)
  holder:SetSize(width, height)
  holder.bg = tex(holder, "BACKGROUND", "raised")
  holder.bg:SetAllPoints()
  local sf = CreateFrame("ScrollFrame", nil, holder)
  sf:SetPoint("TOPLEFT", 10, -8)
  sf:SetPoint("BOTTOMRIGHT", -10, 8)
  local eb = CreateFrame("EditBox", nil, sf)
  eb:SetMultiLine(true)
  eb:SetAutoFocus(false)
  eb:SetWidth(width - 20)
  eb:SetFont(Theme:Font("medium"), Theme:TextSize(11), "")
  eb:SetTextColor(Theme:Color("text"))
  eb:SetScript("OnEscapePressed", eb.ClearFocus)
  eb:SetScript("OnCursorChanged", function(self, _, y, _, h)
    -- keep the caret in view
    local top, view = sf:GetVerticalScroll(), sf:GetHeight()
    y = -y
    if y < top then sf:SetVerticalScroll(y) elseif y + h > top + view then sf:SetVerticalScroll(y + h - view) end
  end)
  sf:SetScrollChild(eb)
  sf:EnableMouseWheel(true)
  sf:SetScript("OnMouseWheel", function(self, delta)
    local max = self:GetVerticalScrollRange()
    self:SetVerticalScroll(math.max(0, math.min(max, self:GetVerticalScroll() - delta * 30)))
  end)
  holder:EnableMouse(true)
  holder:SetScript("OnMouseDown", function() eb:SetFocus() end)
  holder.ph = Theme:CreateFontString(holder, 11, "ARTWORK", nil, "medium")
  holder.ph:SetPoint("TOPLEFT", 10, -8)
  holder.ph:SetTextColor(Theme:Color("textMuted"))
  holder.ph:SetText(placeholder or "")
  eb:SetScript("OnTextChanged", function(self)
    holder.ph:SetShown((self:GetText() or "") == "" and not self:HasFocus())
    if holder.onChange then holder.onChange(self:GetText() or "") end
  end)
  eb:SetScript("OnEditFocusGained", function() holder.ph:Hide() end)
  eb:SetScript("OnEditFocusLost", function(self) holder.ph:SetShown((self:GetText() or "") == "") end)
  holder.edit = eb
  function holder:GetText() return eb:GetText() or "" end
  function holder:SetText(t) eb:SetText(t or ""); holder.ph:SetShown((t or "") == "" and not eb:HasFocus()) end
  function holder:HighlightAll() eb:SetFocus(); eb:HighlightText() end
  function holder:Click() eb:SetFocus() end
  return holder
end

-- A scroll frame with a thin thumb on its right while there is more than fits
-- (the onboarding, the gamepad's settings). UpdateThumb: after its content's height changed.
function Widgets:ScrollArea(parent)
  local sf = CreateFrame("ScrollFrame", nil, parent)
  local thumb = Widgets.Tex(parent, "OVERLAY", "raisedHover")
  thumb:SetWidth(4)
  thumb:Hide()
  local function range()
    local child = sf:GetScrollChild()
    return math.max(0, (child and child:GetHeight() or 0) - sf:GetHeight())
  end
  function sf:UpdateThumb()
    local view, more = self:GetHeight(), range()
    thumb:SetShown(more > 1)
    if more <= 1 then return end
    local h = math.max(24, view * view / (view + more))
    thumb:SetHeight(h)
    thumb:SetPoint("TOPLEFT", self, "TOPRIGHT", 4, -(view - h) * math.min(1, self:GetVerticalScroll() / more))
  end
  sf:EnableMouseWheel(true)
  sf:SetScript("OnMouseWheel", function(_, delta)
    sf:SetVerticalScroll(math.max(0, math.min(range(), sf:GetVerticalScroll() - delta * 60)))
  end)
  sf:HookScript("OnVerticalScroll", function() sf:UpdateThumb() end)
  sf:HookScript("OnSizeChanged", function() sf:UpdateThumb() end)
  return sf
end
