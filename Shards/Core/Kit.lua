local addonName, ns = ...

-- The skin kit: the pieces every Shards window is built from (board
-- "Skin kit & themes"). Nothing here holds a colour of its own: each piece
-- asks the theme by role and registers with Theme:Paint, so switching the
-- theme repaints it live.
--
--   Kit:Window(name, opts)            title bar, close, body, footer
--   Kit:Button(parent, text, variant, onClick, width)
--                                     variant: primary | secondary | ghost | danger
--   Kit:IconButton(parent, icon, title, text, onClick, size)
--   Kit:CloseButton(parent, onClick)  the one close button, everywhere
--   Kit:WindowClose(b, theirs)        b closes a whole window: no cross with a pad
--   Kit:ItemSlot(parent, size)        icon, quality line, count
--   Kit:Text(parent, role, size)      role: title | body | label | muted
--   Kit:Divider(parent)

local Theme = ns.Theme
local Kit = {}
ns.Kit = Kit

local ICONS = [[Interface\AddOns\Shards\Media\Textures\Chat\]]
Kit.ICONS = ICONS

Kit.BUTTON_H = 26

-- one of our line icons inside text (Inter lacks ✓ ▲ ▸): |T...|t in a theme colour
-- money as text with our coin icons: "4 (gold) 12 (silver)" (copper only
-- below a gold, or always with all = true); the game's coin-text helper
-- isn't there on every client
function Kit:Money(copper, size, all)
  copper = math.floor(ns.Compat.Plain(copper) or 0)
  size = size or 11
  local g, s, c = math.floor(copper / 10000), math.floor(copper / 100) % 100, copper % 100
  local parts = {}
  local function add(n, key)
    table.insert(parts, n .. " " .. self:InlineIcon("coin", size - 1, key))
  end
  if g > 0 then add(g, "coinGold") end
  if s > 0 then add(s, "coinSilver") end
  if c > 0 and (g == 0 or all) then add(c, "coinCopper") end
  if #parts == 0 then add(0, "coinCopper") end
  return table.concat(parts, "  ")
end

function Kit:InlineIcon(name, size, colorKey)
  local r, g, b = Theme:Color(colorKey or "text")
  size = size or 12
  return string.format("|T%s%s:%d:%d:0:0:64:64:0:64:0:64:%d:%d:%d|t", ICONS, name, size, size,
    math.floor(r * 255), math.floor(g * 255), math.floor(b * 255))
end
Kit.TITLE_H = 34

local function color(tex, key, alpha)
  local r, g, b, a = Theme:Color(key)
  tex:SetColorTexture(r, g, b, alpha or a or 1)
end

--------------------------------------------------------------------------
-- Text
--------------------------------------------------------------------------

local TEXT = {
  title = { size = 13, weight = "semibold", color = "text" },
  heading = { size = 17, weight = "semibold", color = "text" },
  body = { size = 13, weight = "reading", color = "text" },
  label = { size = 12, weight = "medium", color = "text" },
  muted = { size = 11, weight = "medium", color = "textMuted" },
}

function Kit:Text(parent, role, size, layer)
  local spec = TEXT[role or "label"] or TEXT.label
  local fs = Theme:CreateFontString(parent, size or spec.size, layer, nil,
    spec.weight == "reading" and "medium" or spec.weight)
  fs:SetJustifyH("LEFT")
  fs.kitRole = spec.color
  local px = size or spec.size
  Theme:Paint(fs, function(f)
    f:SetTextColor(Theme:Color(f.kitRole))
    if spec.weight == "reading" then
      f:SetFont(Theme:ReadingFont() or STANDARD_TEXT_FONT, px, "")
    end
  end)
  return fs
end

-- change a text's colour role later (e.g. done objectives → muted)
function Kit:SetTextRole(fs, colorKey)
  fs.kitRole = colorKey
  fs:SetTextColor(Theme:Color(colorKey))
end

function Kit:Divider(parent)
  local t = parent:CreateTexture(nil, "ARTWORK")
  t:SetHeight(1)
  Theme:Paint(t, function(x) color(x, "divider") end)
  return t
end

--------------------------------------------------------------------------
-- Buttons
--------------------------------------------------------------------------

-- background / text roles per variant and state
local VARIANT = {
  primary = { bg = "primary", hover = "primaryHover", text = "primaryText" },
  secondary = { bg = "raised", hover = "raisedHover", text = "text" },
  ghost = { bg = nil, hover = "raised", text = "textSecondary", hoverText = "text" },
  danger = { bg = nil, hover = "danger", text = "danger", hoverText = "text", line = "danger" },
}

local function paintButton(b)
  local v = VARIANT[b.variant] or VARIANT.secondary
  local enabled = b:IsEnabled()
  local hover = enabled and (b.kitHover or b.kitFocus)
  local bgKey = hover and v.hover or v.bg
  if bgKey then color(b.bg, bgKey); b.bg:Show() else b.bg:Hide() end
  if b.kitDown and enabled then b.bg:SetVertexColor(0.85, 0.85, 0.85) else b.bg:SetVertexColor(1, 1, 1) end
  if b.kitLine then
    b.kitLine:SetShown(v.line ~= nil and not hover)
    if v.line then for _, t in ipairs(b.kitLine.parts) do color(t, v.line) end end
  end
  local tKey = (hover and v.hoverText) or v.text
  if not enabled then
    -- disabled: same shape, flat and quiet (never a faded colour)
    if v.bg or v.line then color(b.bg, "raised", 0.6); b.bg:Show() end
    if b.kitLine then b.kitLine:Hide() end
    tKey = "textMuted"
  end
  if b.text then b.text:SetTextColor(Theme:Color(tKey)) end
  if b.icon then
    local key = not enabled and "textMuted" or (b.kitActive and "primary") or (hover and "text" or "textSecondary")
    b.icon:SetVertexColor(Theme:Color(key))
  end
  b:SetAlpha(1)
  if b.focus then b.focus:SetShown(b.kitFocus and true or false) end
end

-- 1 px outline (danger) or focus ring, made of four lines; d: how far
-- outside the frame it sits
local function outline(b, d, layer)
  d = d or 0
  local o = { parts = {} }
  local function line(p1, x1, y1, p2, x2, y2, w, h)
    local t = b:CreateTexture(nil, layer or "BORDER")
    t:SetPoint(p1, b, p1, x1, y1)
    t:SetPoint(p2, b, p2, x2, y2)
    if w then t:SetWidth(w) else t:SetHeight(h) end
    table.insert(o.parts, t)
  end
  line("TOPLEFT", -d, d, "TOPRIGHT", d, d, nil, 1)
  line("BOTTOMLEFT", -d, -d, "BOTTOMRIGHT", d, -d, nil, 1)
  line("TOPLEFT", -d, d, "BOTTOMLEFT", -d, -d, 1, nil)
  line("TOPRIGHT", d, d, "BOTTOMRIGHT", d, -d, 1, nil)
  function o:SetShown(v) for _, t in ipairs(self.parts) do t:SetShown(v) end end
  function o:Show() self:SetShown(true) end
  function o:Hide() self:SetShown(false) end
  return o
end
Kit.Outline = outline

local function buttonScripts(b)
  b:HookScript("OnEnter", function(self) self.kitHover = true; paintButton(self) end)
  b:HookScript("OnLeave", function(self) self.kitHover = false; self.kitDown = false; paintButton(self) end)
  b:HookScript("OnMouseDown", function(self) self.kitDown = true; paintButton(self) end)
  b:HookScript("OnMouseUp", function(self) self.kitDown = false; paintButton(self) end)
  hooksecurefunc(b, "Enable", paintButton)
  hooksecurefunc(b, "Disable", paintButton)
  hooksecurefunc(b, "SetEnabled", paintButton)
end

-- gamepad / keyboard focus ring (ns.Gamepad calls SetKitFocus)
-- DESIGN.md "Focus": 1 px white ring + soft glow fading outward, on the
-- button's own edge (no gap, no hard double line)
local function addFocus(b)
  b.focus = Theme:CreateRing(b)
  b.focus:SetColor("focus", 0.9)
  b.focus:Hide()
  function b:SetKitFocus(on) self.kitFocus = on; paintButton(self) end
end

-- dress an existing Button (ours or Blizzard's) as a kit button
function Kit:DressButton(b, variant, text)
  if b.kitButton then b.variant = variant or b.variant; paintButton(b); return b end
  b.kitButton = true
  b.variant = variant or "secondary"
  b.bg = b:CreateTexture(nil, "BACKGROUND", nil, 1)
  b.bg:SetAllPoints()
  if b.variant == "danger" then b.kitLine = outline(b) end -- not "line": windows keep their own data there (Professions: the profession)
  addFocus(b)
  b.text = text or b.text or (b.GetFontString and b:GetFontString())
  if b.text then
    b.text:SetFont(Theme:Font("semibold"), 12, "")
    b.text:SetShadowOffset(0, 0)
  end
  buttonScripts(b)
  Theme:Paint(b, paintButton)
  return b
end

function Kit:Button(parent, text, variant, onClick, width, template)
  local b = CreateFrame("Button", nil, parent, template)
  b:SetHeight(self.BUTTON_H)
  local fs = Theme:CreateFontString(b, 12, "OVERLAY", nil, "semibold")
  fs:SetPoint("CENTER")
  fs:SetText(text or "")
  b:SetFontString(fs)
  b:SetWidth(width or math.max(64, (ns.Compat.Plain(fs:GetStringWidth()) or 40) + 28))
  self:DressButton(b, variant, fs)
  if onClick then b:SetScript("OnClick", onClick) end
  function b:SetLabel(t, keepWidth)
    fs:SetText(t)
    if not keepWidth then self:SetWidth(math.max(64, (ns.Compat.Plain(fs:GetStringWidth()) or 40) + 28)) end
  end
  return b
end

-- a line icon in a small square; hint on hover
function Kit:IconButton(parent, icon, title, text, onClick, size)
  local b = CreateFrame("Button", nil, parent)
  size = size or 24
  b:SetSize(size, size)
  b.icon = b:CreateTexture(nil, "ARTWORK")
  b.icon:SetSize(math.floor(size * 0.6 + 0.5), math.floor(size * 0.6 + 0.5))
  b.icon:SetPoint("CENTER")
  b.icon:SetTexture(icon and (icon:find("\\") and icon or ICONS .. icon) or nil)
  b.variant = "ghost"
  b.bg = b:CreateTexture(nil, "BACKGROUND", nil, 1)
  b.bg:SetAllPoints()
  addFocus(b)
  buttonScripts(b)
  b.hintTitle, b.hintText = title, text
  if title then
    b:HookScript("OnEnter", function(self) ns.Hint:Show(self, self.hintTitle, self.hintText) end)
    b:HookScript("OnLeave", function(self) ns.Hint:Hide(self) end)
  end
  if onClick then b:SetScript("OnClick", onClick) end
  Theme:Paint(b, paintButton)
  return b
end

-- the one close button: a line ✕; on hover the square turns danger red
local function paintClose(b)
  local hover = b.kitHover or b.kitFocus
  -- raised: sits in a row of raised icon buttons (bags), so it has a square at rest
  if hover then color(b.bg, b.kitDanger and "danger" or "raisedHover"); b.bg:Show()
  elseif b.kitRaised then color(b.bg, "raised"); b.bg:Show()
  else b.bg:Hide() end
  b.bg:SetVertexColor(b.kitDown and 0.85 or 1, b.kitDown and 0.85 or 1, b.kitDown and 0.85 or 1)
  b.icon:SetVertexColor(Theme:Color(hover and "text" or "textSecondary"))
  if b.focus then b.focus:SetShown(b.kitFocus and true or false) end
end

-- a square icon button in the close button's style (title-row actions:
-- full screen / window, filters). danger: red on hover (close only)
function Kit:DressSquare(b, icon, danger)
  if b.kitClose then
    if icon then b.icon:SetTexture(icon:find("\\") and icon or ICONS .. icon) end
    return b
  end
  b.kitClose = true
  b.kitDanger = danger
  for _, getter in ipairs({ "GetNormalTexture", "GetPushedTexture", "GetHighlightTexture", "GetDisabledTexture" }) do
    local t = b[getter] and b[getter](b)
    if t then t:SetAlpha(0) end
  end
  for _, region in ipairs({ b:GetRegions() }) do
    if region:IsObjectType("Texture") then region:SetAlpha(0) end
  end
  b:SetSize(24, 24)
  b.bg = b:CreateTexture(nil, "BACKGROUND", nil, 1)
  b.bg:SetAllPoints()
  b.icon = b:CreateTexture(nil, "OVERLAY", nil, 7)
  b.icon:SetSize(14, 14)
  b.icon:SetPoint("CENTER")
  b.icon:SetTexture(icon and (icon:find("\\") and icon or ICONS .. icon) or ICONS .. "close")
  b.icon:SetAlpha(1)
  b.bg:SetAlpha(1)
  addFocus(b)
  b:HookScript("OnEnter", function(self) self.kitHover = true; paintClose(self) end)
  b:HookScript("OnLeave", function(self) self.kitHover = false; self.kitDown = false; paintClose(self) end)
  b:HookScript("OnMouseDown", function(self) self.kitDown = true; paintClose(self) end)
  b:HookScript("OnMouseUp", function(self) self.kitDown = false; paintClose(self) end)
  function b:SetKitFocus(on) self.kitFocus = on; paintClose(self) end
  Theme:Paint(b, paintClose)
  return b
end

function Kit:DressClose(b)
  return self:DressSquare(b, "close", true)
end

-- opts: size (24), raised (a square at rest, for rows of raised buttons)
-- an icon button's "on" state (e.g. this quest has the direction)
function Kit:SetActive(b, on)
  b.kitActive = on and true or nil
  paintButton(b)
end

function Kit:CloseButton(parent, onClick, opts)
  local b = CreateFrame("Button", nil, parent)
  b.kitRaised = opts and opts.raised
  self:DressClose(b)
  if opts and opts.size then b:SetSize(opts.size, opts.size) end
  b:SetScript("OnClick", onClick or function() parent:Hide() end)
  return b
end

-- b closes a whole window; theirs: it is Blizzard's own button. With a pad there is
-- none to see (Core/Pad/Adapt.lua).
function Kit:WindowClose(b) return b end

-- A small button on a panel of the HUD (eye, fold, sort): for a mouse. With a pad it
-- is gone (Core/Pad/Adapt.lua).
function Kit:MouseOnly(b) return b end

--------------------------------------------------------------------------
-- Item slot: square icon, 2 px quality line, count
--------------------------------------------------------------------------

function Kit:ItemSlot(parent, size)
  local s = CreateFrame("Frame", nil, parent)
  size = size or 34
  s:SetSize(size, size)
  s.icon = s:CreateTexture(nil, "ARTWORK")
  s.icon:SetAllPoints()
  s.icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
  Theme:CreateShadow(s, 1)
  s.quality = s:CreateTexture(nil, "OVERLAY")
  s.quality:SetHeight(2)
  s.quality:SetPoint("BOTTOMLEFT")
  s.quality:SetPoint("BOTTOMRIGHT")
  s.quality:Hide()
  s.count = Theme:CreateFontString(s, 10, "OVERLAY", "OUTLINE")
  s.count:SetPoint("BOTTOMRIGHT", -2, 3)
  function s:SetItem(texture, quality, count)
    self.icon:SetTexture(texture)
    Kit:SetQuality(self.quality, quality)
    self.count:SetText((count and count > 1) and count or "")
  end
  return s
end

-- an item quality's colour as r, g, b only: the game's call also returns a hex
-- string, which colour setters would take as alpha (and error). White if unknown.
function Kit.QualityRGB(quality)
  if not quality then return 1, 1, 1 end
  local r, g, b = C_Item.GetItemQualityColor(quality)
  return r or 1, g or 1, b or 1
end

-- a texture in an item quality colour (game data, not theme); hidden for poor
-- and common: a white bar under every plain item is only noise
function Kit:SetQuality(tex, quality)
  if not quality or quality < 2 then tex:Hide(); return end
  tex:SetColorTexture(Kit.QualityRGB(quality))
  tex:Show()
end

--------------------------------------------------------------------------
-- Window: panel + shadow, title bar (drag), close, body, footer
--   opts: title, subtitle, width, height, parent, strata, mover = {key, label, point}
--------------------------------------------------------------------------

local function paintPanel(f)
  f:SetBackdropColor(Theme:Color("surface"))
end

-- the dark panel with a shadow (also used behind Blizzard windows)
function Kit:Panel(frame)
  if not frame.SetBackdrop then Mixin(frame, BackdropTemplateMixin) end
  frame:SetBackdrop({ bgFile = Theme.media.flat })
  Theme:CreateShadow(frame, 3)
  Theme:Paint(frame, paintPanel)
  return frame
end

-- the title bar on any frame (ours or a reskinned Blizzard one)
function Kit:TitleBar(f, title, subtitle)
  local bar = CreateFrame("Frame", nil, f)
  bar:SetPoint("TOPLEFT")
  bar:SetPoint("TOPRIGHT")
  bar:SetHeight(self.TITLE_H)
  bar.title = self:Text(bar, "title")
  bar.title:SetPoint("LEFT", 14, 0)
  bar.title:SetText(title or "")
  bar.subtitle = self:Text(bar, "muted")
  bar.subtitle:SetPoint("LEFT", bar.title, "RIGHT", 8, 0)
  bar.subtitle:SetText(subtitle or "")
  bar.line = self:Divider(bar)
  bar.line:SetPoint("BOTTOMLEFT")
  bar.line:SetPoint("BOTTOMRIGHT")
  bar.actions = {}
  -- add an icon action left of the close button (right to left)
  function bar:AddAction(button)
    local anchor = self.actions[#self.actions] or self.close
    button:SetPoint("RIGHT", anchor or self, anchor and "LEFT" or "RIGHT", anchor and -2 or -6, 0)
    button:SetFrameLevel(self:GetFrameLevel() + 5) -- (as the close button: Kit:Window)
    table.insert(self.actions, button)
    return button
  end
  return bar
end

function Kit:Window(name, opts)
  opts = opts or {}
  local f = CreateFrame("Frame", name, opts.parent or UIParent, "BackdropTemplate")
  f:SetSize(opts.width or 360, opts.height or 300)
  f:SetFrameStrata(opts.strata or "HIGH")
  f:SetClampedToScreen(true)
  f:EnableMouse(true)
  self:Panel(f)
  f.titleBar = self:TitleBar(f, opts.title, opts.subtitle)
  f.close = self:WindowClose(self:CloseButton(f))
  f.close:SetPoint("RIGHT", f.titleBar, "RIGHT", -6, 0)
  f.titleBar.close = f.close
  -- over the title bar: that takes the mouse too (drag), and at the same level it can take the click
  f.close:SetFrameLevel(f.titleBar:GetFrameLevel() + 5)
  f.body = CreateFrame("Frame", nil, f)
  f.body:SetPoint("TOPLEFT", 16, -(self.TITLE_H + 14))
  f.body:SetPoint("BOTTOMRIGHT", -16, 14)
  -- footer with buttons, right-aligned; created on first use
  function f:Footer()
    if self.footer then return self.footer end
    local ft = CreateFrame("Frame", nil, self)
    ft:SetPoint("BOTTOMLEFT")
    ft:SetPoint("BOTTOMRIGHT")
    ft:SetHeight(46)
    ft.line = Kit:Divider(ft)
    ft.line:SetPoint("TOPLEFT")
    ft.line:SetPoint("TOPRIGHT")
    ft.right, ft.left = {}, {}
    -- buttons added right to left (primary first)
    function ft:AddRight(b)
      local prev = self.right[#self.right]
      b:SetPoint("RIGHT", prev or self, prev and "LEFT" or "RIGHT", prev and -8 or -12, 0)
      table.insert(self.right, b)
      return b
    end
    function ft:AddLeft(b)
      local prev = self.left[#self.left]
      b:SetPoint("LEFT", prev or self, prev and "RIGHT" or "LEFT", prev and 8 or 12, 0)
      table.insert(self.left, b)
      return b
    end
    self.body:SetPoint("BOTTOMRIGHT", -16, 46 + 10)
    self.footer = ft
    return ft
  end
  if opts.mover and ns.Movers then
    local mv = opts.mover
    local mover = ns.Movers:Register(f, mv.key, mv.label, mv.point, { window = mv.window })
    if mv.window then
      -- a window (not in Edit Mode): drag the title bar any time, the spot
      -- is saved; right-click it: back to the default spot. mv.anchor: the
      -- point the window hangs from its mover by (CENTER; the loot window TOP)
      local p = mv.anchor or "CENTER"
      local function hang()
        f:ClearAllPoints()
        f:SetPoint(p, mover, p)
        if mv.onMoved then mv.onMoved(f, mover) end
      end
      f:SetMovable(true)
      f:SetClampedToScreen(true)
      f.titleBar:EnableMouse(true)
      f.titleBar:RegisterForDrag("LeftButton")
      f.titleBar:SetScript("OnDragStart", function() f:StartMoving() end)
      f.titleBar:SetScript("OnDragStop", function()
        f:StopMovingOrSizing()
        if f.SetUserPlaced then pcall(f.SetUserPlaced, f, false) end
        local x, y = f:GetCenter()
        if p == "TOP" then y = f:GetTop() end
        mover:ClearAllPoints()
        mover:SetPoint(p, UIParent, "BOTTOMLEFT", x, y)
        ns.Movers:SaveFromRect(mover)
        hang()
      end)
      f.titleBar:SetScript("OnMouseUp", function(_, button)
        if button == "RightButton" then ns.Movers:ResetPosition(mv.key); hang() end
      end)
    end
  else
    f:SetPoint(unpack(opts.point or { "CENTER" }))
    f:SetMovable(true)
    f.titleBar:EnableMouse(true)
    f.titleBar:RegisterForDrag("LeftButton")
    f.titleBar:SetScript("OnDragStart", function() f:StartMoving() end)
    f.titleBar:SetScript("OnDragStop", function() f:StopMovingOrSizing() end)
  end
  if name and opts.escape ~= false then table.insert(UISpecialFrames, name) end
  f:Hide()
  return f
end

--------------------------------------------------------------------------
-- Check box: a 14 px square; checked = primary with a dark check mark
--------------------------------------------------------------------------

local function paintCheck(cb)
  local on = cb:GetChecked()
  local enabled = cb:IsEnabled()
  local key = on and "primary" or ((cb.kitHover and enabled) and "raisedHover" or "selected")
  color(cb.kitBox, key)
  cb.kitBox:SetAlpha(enabled and 1 or 0.5)
  cb.kitMark:SetShown(on and true or false)
  cb.kitMark:SetVertexColor(Theme:Color("primaryText"))
end

function Kit:DressCheck(cb, size)
  if not cb or cb.kitCheck then return cb end
  -- only real check buttons: some clients' "Checkbox" children (quest log rows)
  -- are plain frames with no SetChecked / GetChecked
  if not (cb.SetChecked and cb.GetChecked) then return cb end
  cb.kitCheck = true
  size = size or 14
  for _, getter in ipairs({ "GetNormalTexture", "GetPushedTexture", "GetHighlightTexture", "GetDisabledTexture",
    "GetCheckedTexture", "GetDisabledCheckedTexture" }) do
    local t = cb[getter] and cb[getter](cb)
    if t then t:SetAlpha(0) end
  end
  cb.kitBox = cb:CreateTexture(nil, "BACKGROUND", nil, 2)
  cb.kitBox:SetSize(size, size)
  cb.kitBox:SetPoint("CENTER")
  cb.kitMark = cb:CreateTexture(nil, "OVERLAY", nil, 7)
  cb.kitMark:SetSize(size, size)
  cb.kitMark:SetPoint("CENTER", cb.kitBox)
  cb.kitMark:SetTexture(ICONS .. "check")
  hooksecurefunc(cb, "SetChecked", paintCheck)
  if cb.SetEnabled then hooksecurefunc(cb, "SetEnabled", paintCheck) end
  hooksecurefunc(cb, "Enable", paintCheck)
  hooksecurefunc(cb, "Disable", paintCheck)
  cb:HookScript("OnClick", paintCheck)
  cb:HookScript("OnShow", paintCheck)
  cb:HookScript("OnEnter", function(self) self.kitHover = true; paintCheck(self) end)
  cb:HookScript("OnLeave", function(self) self.kitHover = false; paintCheck(self) end)
  Theme:Paint(cb, paintCheck)
  return cb
end

--------------------------------------------------------------------------
-- Menu: the one popup list (ours; Blizzard's menus are skinned to match)
--   Kit:Menu(owner, items, opts)
--   items: { text, checked = bool|fn, radio = bool, disabled = bool,
--            isTitle = bool, divider = bool, color = {r,g,b}, icon = path,
--            func = fn(item), funcRight = fn(item) (right-click),
--            hint = "right-side note", keepOpen = bool }
--   opts: anchor ("BOTTOMLEFT"), relPoint ("TOPLEFT"), x, y, width
--------------------------------------------------------------------------

Kit.MENU_ROW = 22

local menu

local function menuRow(parent)
  local r = CreateFrame("Button", nil, parent)
  r:SetHeight(Kit.MENU_ROW)
  r.hl = r:CreateTexture(nil, "BACKGROUND")
  r.hl:SetPoint("TOPLEFT", 4, 0)
  r.hl:SetPoint("BOTTOMRIGHT", -4, 0)
  r.hl:Hide()
  r.mark = r:CreateTexture(nil, "OVERLAY")
  r.mark:SetSize(12, 12)
  r.mark:SetPoint("LEFT", 10, 0)
  r.mark:SetTexture(ICONS .. "check")
  r.icon = r:CreateTexture(nil, "ARTWORK")
  r.icon:SetSize(14, 14)
  r.icon:SetPoint("LEFT", 28, 0)
  r.text = Theme:CreateFontString(r, 12, "OVERLAY", nil, "medium")
  r.text:SetJustifyH("LEFT")
  r.text:SetWordWrap(false)
  r.hint = Theme:CreateFontString(r, 11, "OVERLAY", nil, "medium")
  r.hint:SetJustifyH("RIGHT")
  r.hint:SetPoint("RIGHT", -12, 0)
  r:RegisterForClicks("LeftButtonUp", "RightButtonUp")
  r.padShape = "row" -- with a pad: the gold row marker (Core/Pad/Focus.lua)
  r.line = r:CreateTexture(nil, "ARTWORK")
  r.line:SetHeight(1)
  r.line:SetPoint("LEFT", 10, 0)
  r.line:SetPoint("RIGHT", -10, 0)
  r:SetScript("OnEnter", function(self)
    if self.item and not self.item.disabled and not self.item.isTitle and not self.item.divider then
      color(self.hl, "raisedHover"); self.hl:Show()
    end
  end)
  r:SetScript("OnLeave", function(self) self.hl:Hide() end)
  r:SetScript("OnClick", function(self, button)
    local it = self.item
    if not it or it.disabled or it.isTitle or it.divider then return end
    if button == "RightButton" then
      if not it.funcRight then return end
      ns:SafeCall("Kit:menu", it.funcRight, it)
    elseif it.func then
      ns:SafeCall("Kit:menu", it.func, it)
    end
    if it.keepOpen then Kit:RefreshMenu() else Kit:CloseMenu() end
  end)
  return r
end

local function isChecked(it)
  if type(it.checked) == "function" then return it.checked(it) end
  return it.checked
end

function Kit:RefreshMenu()
  if not menu or not menu:IsShown() then return end
  local items = menu.items or {}
  local width = menu.minWidth or 160
  local anyMark, anyIcon = false, false
  for _, it in ipairs(items) do
    if it.checked ~= nil then anyMark = true end
    if it.icon then anyIcon = true end
  end
  local y = -6
  for i, it in ipairs(items) do
    local r = menu.rows[i] or menuRow(menu)
    menu.rows[i] = r
    r.item = it
    r:ClearAllPoints()
    r:SetPoint("TOPLEFT", 0, y)
    r:SetPoint("RIGHT", menu, "RIGHT", 0, 0)
    local left = 12 + (anyMark and 18 or 0) + (anyIcon and 20 or 0)
    r.text:ClearAllPoints()
    r.text:SetPoint("LEFT", left, 0)
    r.hint:SetText(it.hint or "")
    r.hint:SetTextColor(Theme:Color("textMuted"))
    local hintW = it.hint and ((ns.Compat.Plain(r.hint:GetStringWidth()) or 0) + 12) or 0
    r.text:SetPoint("RIGHT", -12 - hintW, 0)
    r.icon:ClearAllPoints()
    r.icon:SetPoint("LEFT", 12 + (anyMark and 18 or 0), 0)
    r.icon:SetShown(it.icon ~= nil)
    if it.icon then r.icon:SetTexture(it.icon) end
    if it.divider then
      r:SetHeight(9)
      r.line:Show(); color(r.line, "divider")
      r.text:SetText(""); r.mark:Hide(); r.hint:SetText("")
    else
      r:SetHeight(Kit.MENU_ROW)
      r.line:Hide()
      r.text:SetText(it.text or "")
      local tKey = it.isTitle and "textMuted" or (it.disabled and "textMuted" or "text")
      if it.color and not it.disabled then r.text:SetTextColor(it.color[1], it.color[2], it.color[3])
      else r.text:SetTextColor(Theme:Color(tKey)) end
      r.text:SetFont(Theme:Font(it.isTitle and "semibold" or "medium"), it.isTitle and 11 or 12, "")
      local on = isChecked(it)
      r.mark:SetShown(on and true or false)
      r.mark:SetVertexColor(Theme:Color("mark"))
      width = math.max(width, left + (ns.Compat.Plain(r.text:GetStringWidth()) or 0) + 24 + hintW)
    end
    r.hl:Hide()
    r:Show()
    y = y - r:GetHeight()
  end
  for i = #items + 1, #menu.rows do menu.rows[i]:Hide() end
  menu:SetSize(math.min(width, 360), -y + 6)
end

function Kit:Menu(owner, items, opts)
  opts = opts or {}
  if not menu then
    menu = CreateFrame("Frame", "ShardsMenuFrame", UIParent, "BackdropTemplate")
    menu:SetFrameStrata("FULLSCREEN_DIALOG")
    menu:SetClampedToScreen(true)
    menu:EnableMouse(true)
    self:Panel(menu)
    menu.rows = {}
    -- click anywhere else: close
    menu:SetScript("OnUpdate", function(m)
      if (IsMouseButtonDown("LeftButton") or IsMouseButtonDown("RightButton")) and not m:IsMouseOver()
        and not (m.owner and m.owner:IsMouseOver()) then
        Kit:CloseMenu()
      end
    end)
    table.insert(UISpecialFrames, "ShardsMenuFrame")
    -- Gamepad / Handheld: a pad window of its own (focus moves in, A picks, B closes)
    ns.Pad:Attach(menu, { drive = "blizzard", own = true, close = function() Kit:CloseMenu() end })
  end
  if menu:IsShown() and menu.owner == owner then return self:CloseMenu() end
  menu.owner = owner
  menu.items = items
  menu.minWidth = opts.width or (owner and ns.Compat.Plain(owner:GetWidth())) or 160
  menu:ClearAllPoints()
  menu:SetPoint(opts.anchor or "TOPLEFT", owner or UIParent, opts.relPoint or "BOTTOMLEFT", opts.x or 0, opts.y or -2)
  menu:Show()
  menu:Raise() -- above whatever opened it (the Edit Mode panel sits high in the same strata)
  self:RefreshMenu()
  if menu.shardsPad then
    -- the pad starts on the first row (after FCM has taken the menu in)
    C_Timer.After(0, function() ns.Pad:Refresh(menu); ns.Pad:FocusFirst(menu) end)
  end
  return menu
end

function Kit:CloseMenu()
  if menu then menu:Hide(); menu.owner = nil end
end

--------------------------------------------------------------------------
-- Dropdown: a field showing the current choice; click opens Kit:Menu
--   Kit:Dropdown(parent, width, getItems, getText)
--------------------------------------------------------------------------

function Kit:DressDropdown(b, text)
  if b.kitDrop then return b end
  b.kitDrop = true
  b.kitDropBg = b:CreateTexture(nil, "BACKGROUND", nil, 1)
  b.kitDropBg:SetAllPoints()
  b.kitArrow = b:CreateTexture(nil, "OVERLAY", nil, 7)
  b.kitArrow:SetSize(14, 14)
  b.kitArrow:SetPoint("RIGHT", -6, 0)
  b.kitArrow:SetTexture(ICONS .. "chevron")
  b.kitText = text
  if text then
    text:SetFont(Theme:Font("medium"), 12, "")
    text:SetJustifyH("LEFT")
  end
  local function paint(self)
    local hover = self.kitHover and (not self.IsEnabled or self:IsEnabled())
    color(self.kitDropBg, hover and "raisedHover" or "raised")
    self.kitArrow:SetVertexColor(Theme:Color(hover and "text" or "textSecondary"))
    if self.kitText then self.kitText:SetTextColor(Theme:Color("text")) end
  end
  b:HookScript("OnEnter", function(self) self.kitHover = true; paint(self) end)
  b:HookScript("OnLeave", function(self) self.kitHover = false; paint(self) end)
  Theme:Paint(b, paint)
  return b
end

function Kit:Dropdown(parent, width, getItems, getText)
  local b = CreateFrame("Button", nil, parent)
  b:SetSize(width or 160, self.BUTTON_H)
  local fs = Theme:CreateFontString(b, 12, "OVERLAY", nil, "medium")
  fs:SetPoint("LEFT", 9, 0)
  fs:SetPoint("RIGHT", -24, 0)
  fs:SetWordWrap(false)
  self:DressDropdown(b, fs)
  function b:Refresh() fs:SetText(getText and getText() or "") end
  b:SetScript("OnClick", function(self)
    Kit:Menu(self, getItems(), { width = self:GetWidth() })
  end)
  b:SetScript("OnShow", b.Refresh)
  b:Refresh()
  return b
end
