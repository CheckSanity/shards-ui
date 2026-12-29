local ns = Shards -- the core's namespace (this file is part of a load-on-demand pack)

-- The character window's other tabs (canvas "Shards character window", row
-- "The other tabs, same window"): Reputation, Skills, Currency, Honor and
-- Statistics, drawn in our window under the same rail and header. Each tab
-- is { Build(M, ui) -> body, Fill(M), Supported() }; Character.lua shows the
-- body when Blizzard's matching tab frame shows. A tab this client can't
-- give us (no API) leaves Blizzard's page up instead.

local M = ns.CharacterUI
local Theme, Kit = ns.Theme, ns.Kit
local Plain = ns.Compat.Plain
local D = ns.CharacterData
local call = D.call
local U, C = M.util, M.C
local paint, textColor, fs = U.paint, U.textColor, U.fs
local ICONS = Kit.ICONS

local LIST_W = 588
local DETAIL_W = C.W - C.RAIL_W - LIST_W
local QUESTION = [[Interface\Icons\INV_Misc_QuestionMark]]

local function group(n)
  n = math.floor((Plain(n) or 0) + 0.5)
  local s = tostring(math.abs(n)):reverse():gsub("(%d%d%d)", "%1 "):reverse():gsub("^ ", "")
  return (n < 0 and "-" or "") .. s
end
U.group = group

local function ago(t)
  t = Plain(t)
  if not t then return "" end
  local d = time() - t
  if d < 3600 then return "just now" end
  if d < 86400 then return math.floor(d / 3600) .. " h ago" end
  local days = math.floor(d / 86400)
  if days == 1 then return "yesterday" end
  if days < 14 then return days .. " days ago" end
  return math.floor(days / 7) .. " weeks ago"
end

--------------------------------------------------------------------------
-- Shared pieces: body, toolbar, list, detail
--------------------------------------------------------------------------

local function newBody(ui)
  local body = CreateFrame("Frame", nil, ui)
  body:SetPoint("TOPLEFT", C.RAIL_W, -(C.TITLE_H + C.HEAD_H))
  body:SetPoint("BOTTOMRIGHT")
  -- footer: a line of text left and right
  local foot = CreateFrame("Frame", nil, body)
  foot:SetPoint("BOTTOMLEFT"); foot:SetPoint("BOTTOMRIGHT")
  foot:SetHeight(C.FOOT_H)
  local line = Kit:Divider(foot); line:SetPoint("TOPLEFT"); line:SetPoint("TOPRIGHT")
  foot.left = fs(foot, 12, "medium"); foot.left:SetPoint("LEFT", 16, 0); textColor(foot.left, "textSecondary")
  foot.right = fs(foot, 12, "medium", "RIGHT"); foot.right:SetPoint("RIGHT", -16, 0); textColor(foot.right, "textSecondary")
  body.foot = foot
  return body
end
U.newBody = newBody

-- the detail side: a column on the right, on the window's own background
local function sideFrame(body)
  local side = CreateFrame("Frame", nil, body)
  side:SetPoint("TOPLEFT", LIST_W, 0)
  side:SetPoint("BOTTOMRIGHT", 0, C.FOOT_H)
  local edge = Kit:Divider(side); edge:SetWidth(1); edge:ClearAllPoints(); edge:SetPoint("TOPLEFT"); edge:SetPoint("BOTTOMLEFT")
  return side
end

-- toolbar: chips (label + count) and a search box. chips = { { key, label } },
-- onPick(key), onSearch(text)
-- (for CharacterPad.lua)
function M:ToolbarBuilt() end

local function toolbar(parent, width, chips, onPick, onSearch, searchW)
  local tb = CreateFrame("Frame", nil, parent)
  tb:SetSize(width, 44)
  local line = Kit:Divider(tb); line:SetPoint("BOTTOMLEFT"); line:SetPoint("BOTTOMRIGHT")
  tb.chips = {}
  local prev
  for _, def in ipairs(chips or {}) do
    local c = CreateFrame("Button", nil, tb)
    c:SetHeight(30)
    c.key, c.label = def[1], def[2]
    c.text = fs(c, 12, "semibold", "CENTER"); c.text:SetPoint("CENTER")
    c.line = c:CreateTexture(nil, "OVERLAY"); c.line:SetHeight(2)
    c.line:SetPoint("BOTTOMLEFT", 8, 0); c.line:SetPoint("BOTTOMRIGHT", -8, 0)
    c:SetScript("OnEnter", function(self) self.hover = true; tb:Paint() end)
    c:SetScript("OnLeave", function(self) self.hover = false; tb:Paint() end)
    c:SetScript("OnClick", function(self) onPick(self.key) end)
    if prev then c:SetPoint("LEFT", prev, "RIGHT", 2, 0) else c:SetPoint("LEFT", 6, 0) end
    prev = c
    table.insert(tb.chips, c)
  end
  function tb:SetChips(active, counts)
    self.active = active
    for _, c in ipairs(self.chips) do
      local n = counts and counts[c.key]
      c.text:SetText(c.label .. (n and (" " .. Theme:Escape("textMuted") .. n .. "|r") or ""))
      c:SetWidth((Plain(c.text:GetStringWidth()) or 40) + 24)
    end
    self:Paint()
  end
  function tb:Paint()
    for _, c in ipairs(self.chips) do
      local on = c.key == self.active
      textColor(c.text, (on or c.hover) and "text" or "textSecondary")
      paint(c.line, "primary"); c.line:SetShown(on)
    end
  end
  if onSearch then
    local eb = CreateFrame("EditBox", nil, tb)
    eb:SetSize(searchW or 170, 26)
    eb:SetPoint("RIGHT", -12, 0)
    eb:SetAutoFocus(false)
    eb:SetFont(Theme:Font("medium"), 12, "")
    eb:SetTextColor(Theme:Color("text"))
    eb:SetTextInsets(26, 8, 0, 0)
    eb.bg = eb:CreateTexture(nil, "BACKGROUND"); eb.bg:SetAllPoints()
    Theme:Paint(eb.bg, function(t) paint(t, "raised") end)
    eb.icon = eb:CreateTexture(nil, "OVERLAY"); eb.icon:SetSize(12, 12); eb.icon:SetPoint("LEFT", 8, 0)
    eb.icon:SetTexture(ICONS .. "chevron"); eb.icon:SetVertexColor(Theme:Color("textMuted"))
    eb.ph = fs(eb, 12, "medium"); eb.ph:SetPoint("LEFT", 26, 0); eb.ph:SetText(SEARCH or "Search"); textColor(eb.ph, "textMuted")
    eb:SetScript("OnTextChanged", function(self)
      local t = self:GetText() or ""
      self.ph:SetShown(t == "")
      onSearch(t)
    end)
    eb:SetScript("OnEscapePressed", function(self) self:SetText(""); self:ClearFocus() end)
    eb:SetScript("OnEnterPressed", function(self) self:ClearFocus() end)
    tb.search = eb
  end
  M:ToolbarBuilt(tb)
  return tb
end

-- a list that scrolls: headers (collapsible) and rows
-- header item: { header = true, label, meta, collapsed, toggle = fn }
-- row item: { name, nameKey, icon, quality, chip, chipKey, bar = { value, max, r, g, b, text },
--   right, rightKey, rightRGB, selected, dim, onClick, onEnter, button = { icon, colorKey, tip, run } }
local ROW_GAP = 2

local function paintRow(r)
  paint(r.bg, (r.hover or r.selected) and "raised" or "row")
  paint(r.bar, "focus")
  r.bar:SetShown(r.selected and true or false)
end

local function makeRow(list)
  local r = CreateFrame("Button", nil, list.child)
  r:RegisterForClicks("LeftButtonUp", "RightButtonUp")
  r.padInfo, r.padShape, r.padClip, r.padHome = true, "row", true, list.padHome or "list"
  -- the row in focus is the selected one: its details follow the D-pad
  r.padFocus = function(self) if self.item and self.item.onClick and not self.item.selected then self.item.onClick() end end
  r.bg = r:CreateTexture(nil, "BACKGROUND"); r.bg:SetAllPoints()
  r.bar = r:CreateTexture(nil, "ARTWORK"); r.bar:SetWidth(2); r.bar:SetPoint("TOPLEFT"); r.bar:SetPoint("BOTTOMLEFT")
  r.slot = Kit:ItemSlot(r, 28); r.slot:SetPoint("LEFT", 6, 0)
  r.name = fs(r, 12, "semibold")
  r.right = fs(r, 11, "semibold", "RIGHT")
  r.status = CreateFrame("StatusBar", nil, r)
  r.status:SetSize(170, 12)
  r.status:SetStatusBarTexture(Theme.media.flat)
  r.status.bg = r.status:CreateTexture(nil, "BACKGROUND"); r.status.bg:SetAllPoints()
  Theme:Paint(r.status.bg, function(t) paint(t, "track") end)
  r.status.text = fs(r.status, 9, "semibold", "CENTER"); r.status.text:SetPoint("CENTER")
  r.chip = CreateFrame("Frame", nil, r); r.chip:SetHeight(18)
  r.chip.bg = r.chip:CreateTexture(nil, "BACKGROUND"); r.chip.bg:SetAllPoints()
  Theme:Paint(r.chip.bg, function(t) paint(t, "raisedHover") end)
  r.chip.text = fs(r.chip, 10, "semibold", "CENTER"); r.chip.text:SetPoint("CENTER")
  r.btn = CreateFrame("Button", nil, r); r.btn:SetSize(26, 26)
  r.btn.icon = r.btn:CreateTexture(nil, "OVERLAY"); r.btn.icon:SetSize(16, 16); r.btn.icon:SetPoint("CENTER")
  r.btn:SetScript("OnClick", function(b) if b.run then b.run() end end)
  r.btn:SetScript("OnEnter", function(b) if b.tip then ns.Hint:Show(b, b.tip) end end)
  r.btn:SetScript("OnLeave", function(b) ns.Hint:Hide(b) end)
  Theme:Paint(r, paintRow)
  r:SetScript("OnEnter", function(self) self.hover = true; paintRow(self); if self.item and self.item.onEnter then self.item.onEnter(self) end end)
  r:SetScript("OnLeave", function(self)
    self.hover = false; paintRow(self)
    GameTooltip:Hide(); ns.Hint:Hide(self)
  end)
  r:SetScript("OnClick", function(self, button) if self.item and self.item.onClick then self.item.onClick(button) end end)
  return r
end

local function setRow(r, it, width, h)
  r.item = it
  r:SetSize(width, h)
  r.selected = it.selected
  paintRow(r)
  r:SetAlpha(it.dim and 0.6 or 1)
  -- right side, from the edge inwards: button, right text, bar, chip
  local anchor, ax = r, -10
  local anchorPoint = "RIGHT"
  if it.button then
    r.btn:ClearAllPoints(); r.btn:SetPoint("RIGHT", -6, 0)
    r.btn.icon:SetTexture(ICONS .. it.button.icon)
    r.btn.icon:SetVertexColor(Theme:Color(it.button.colorKey or "textSecondary"))
    r.btn.run, r.btn.tip = it.button.run, it.button.tip
    r.btn:Show()
    anchor, anchorPoint, ax = r.btn, "LEFT", -6
  else
    r.btn:Hide()
  end
  if it.right then
    r.right:ClearAllPoints(); r.right:SetPoint("RIGHT", anchor, anchorPoint, ax, 0)
    r.right:SetWidth(it.rightW or 74)
    r.right:SetText(it.right)
    if it.rightRGB then r.right:SetTextColor(unpack(it.rightRGB)) else textColor(r.right, it.rightKey or "text") end
    r.right:Show()
    anchor, anchorPoint, ax = r.right, "LEFT", -12
  else
    r.right:Hide()
  end
  if it.bar then
    local b = it.bar
    r.status:ClearAllPoints(); r.status:SetPoint("RIGHT", anchor, anchorPoint, ax, 0)
    r.status:SetMinMaxValues(0, math.max(1, b.max or 1))
    r.status:SetValue(math.min(b.value or 0, b.max or 1))
    r.status:SetStatusBarColor(b.r or 0.3, b.g or 0.3, b.b or 0.3)
    r.status.text:SetText(b.text or "")
    r.status:Show()
    anchor, anchorPoint, ax = r.status, "LEFT", -10
  else
    r.status:Hide()
  end
  if it.chip then
    r.chip.text:SetText(it.chip)
    textColor(r.chip.text, it.chipKey or "textSecondary")
    r.chip:SetWidth((Plain(r.chip.text:GetStringWidth()) or 40) + 12)
    r.chip:ClearAllPoints(); r.chip:SetPoint("RIGHT", anchor, anchorPoint, ax, 0)
    r.chip:Show()
    anchor, anchorPoint, ax = r.chip, "LEFT", -8
  else
    r.chip:Hide()
  end
  local left = 12
  if it.icon then
    r.slot:SetItem(it.icon, it.quality)
    r.slot:Show()
    left = 44
  else
    r.slot:Hide()
  end
  r.name:ClearAllPoints()
  r.name:SetPoint("LEFT", r, "LEFT", left, 0)
  r.name:SetPoint("RIGHT", anchor, anchorPoint, ax, 0)
  r.name:SetText(it.name or "")
  if it.nameRGB then r.name:SetTextColor(unpack(it.nameRGB)) else textColor(r.name, it.nameKey or "text") end
end

local function makeHeader(list)
  local h = CreateFrame("Button", nil, list.child)
  h.padShape, h.padClip, h.padHome = "row", true, list.padHome or "list"
  h.padActions = function(self)
    if not (self.item and self.item.toggle) then return {} end
    return { PAD1 = { self.item.collapsed and "Open" or "Fold", self.item.toggle } }
  end
  h.chev = h:CreateTexture(nil, "OVERLAY"); h.chev:SetSize(10, 10); h.chev:SetPoint("LEFT", 4, -3)
  h.chev:SetTexture(ICONS .. "chevron"); h.chev:SetVertexColor(Theme:Color("textMuted"))
  h.label = fs(h, 11, "semibold"); h.label:SetPoint("LEFT", 20, -3); textColor(h.label, "textSecondary")
  h.meta = fs(h, 11, "medium", "RIGHT"); h.meta:SetPoint("RIGHT", -4, -3); textColor(h.meta, "textMuted")
  h:SetScript("OnClick", function(self) if self.item and self.item.toggle then self.item.toggle() end end)
  return h
end

local function listView(parent, fallbackW)
  local sf = CreateFrame("ScrollFrame", nil, parent)
  sf.fallbackW = fallbackW
  sf:EnableMouseWheel(true)
  local child = CreateFrame("Frame", nil, sf)
  child:SetSize(10, 10)
  sf:SetScrollChild(child)
  sf.child, sf.rows, sf.headers = child, {}, {}
  sf.empty = fs(parent, 12, "medium", "CENTER"); textColor(sf.empty, "textMuted")
  sf.empty:SetPoint("TOP", sf, "TOP", 0, -48)
  sf:SetScript("OnMouseWheel", function(self, delta)
    local max = math.max(0, (Plain(child:GetHeight()) or 0) - (Plain(self:GetHeight()) or 0))
    self:SetVerticalScroll(math.max(0, math.min(max, self:GetVerticalScroll() - delta * 40)))
  end)
  function sf:Fill(items, rowH, emptyText)
    -- not laid out yet (just shown): the width its anchors will give
    local width = Plain(self:GetWidth())
    if not width or width < 50 then width = self.fallbackW or 400 end
    child:SetWidth(width)
    local y, nr, nh = 0, 0, 0
    for _, it in ipairs(items) do
      if it.header then
        nh = nh + 1
        local h = self.headers[nh] or makeHeader(self)
        self.headers[nh] = h
        h.item = it
        h:SetSize(width, 30)
        h.label:SetText((it.label or ""):upper())
        h.meta:SetText(it.meta or "")
        h.chev:SetRotation(it.collapsed and 0 or -math.pi / 2)
        h.chev:SetShown(it.toggle ~= nil)
        h:ClearAllPoints(); h:SetPoint("TOPLEFT", child, "TOPLEFT", 0, -y)
        h:Show()
        y = y + 30 + ROW_GAP
      else
        nr = nr + 1
        local r = self.rows[nr] or makeRow(self)
        self.rows[nr] = r
        setRow(r, it, width, rowH)
        r:ClearAllPoints(); r:SetPoint("TOPLEFT", child, "TOPLEFT", 0, -y)
        r:Show()
        y = y + rowH + ROW_GAP
      end
    end
    for i = nr + 1, #self.rows do self.rows[i]:Hide() end
    for i = nh + 1, #self.headers do self.headers[i]:Hide() end
    child:SetHeight(math.max(10, y))
    local max = math.max(0, y - (Plain(self:GetHeight()) or 0))
    if self:GetVerticalScroll() > max then self:SetVerticalScroll(max) end
    self.empty:SetText(#items == 0 and (emptyText or "Nothing here") or "")
  end
  return sf
end

-- the detail column: title, sub, bar, facts, text, switches, a button.
-- spec = { title, sub, icon, bar = { value, max, r, g, b, text, left, right }, facts = { { k, v, key | rgb } },
--   desc, toggles = { { label, hint, on, locked, run } }, button = { label, variant, run } }
local function detail(side)
  local d = CreateFrame("Frame", nil, side)
  d:SetPoint("TOPLEFT", 18, -18)
  d:SetPoint("BOTTOMRIGHT", -18, 14)
  local inner = DETAIL_W - 36
  d.icon = Kit:ItemSlot(d, 44)
  d.title = fs(d, 15, "semibold"); d.title:SetWidth(inner)
  d.sub = fs(d, 11, "medium"); d.sub:SetWidth(inner); textColor(d.sub, "textSecondary")
  d.bar = CreateFrame("StatusBar", nil, d); d.bar:SetHeight(16); d.bar:SetStatusBarTexture(Theme.media.flat)
  d.bar.bg = d.bar:CreateTexture(nil, "BACKGROUND"); d.bar.bg:SetAllPoints()
  Theme:Paint(d.bar.bg, function(t) paint(t, "track") end)
  d.bar.text = fs(d.bar, 10, "semibold", "CENTER"); d.bar.text:SetPoint("CENTER")
  d.barLeft = fs(d, 11, "medium"); textColor(d.barLeft, "textSecondary")
  d.barRight = fs(d, 11, "medium", "RIGHT"); textColor(d.barRight, "textMuted")
  d.desc = Theme:CreateFontString(d, 13, "OVERLAY", nil, "medium")
  d.desc:SetJustifyH("LEFT"); d.desc:SetWordWrap(true); d.desc:SetWidth(inner)
  d.desc:SetSpacing(3)
  d.desc:SetTextColor(Theme:Color("tooltipBody"))
  d.facts, d.toggles = {}, {}
  -- one button per look: the kit draws the danger outline only when a button is first dressed
  d.buttons = {}
  local function actionButton(variant)
    local b = d.buttons[variant]
    if not b then
      b = Kit:Button(d, "", variant, function(self) if self.run then self.run() end end)
      b.padHome = "detail"
      d.buttons[variant] = b
    end
    return b
  end

  local function fact(i)
    local f = d.facts[i]
    if f then return f end
    f = CreateFrame("Frame", nil, d); f:SetSize(inner, 28)
    f.bg = f:CreateTexture(nil, "BACKGROUND"); f.bg:SetAllPoints()
    Theme:Paint(f.bg, function(t) paint(t, "row") end)
    f.k = fs(f, 12, "medium"); f.k:SetPoint("LEFT", 10, 0); textColor(f.k, "textSecondary")
    f.v = fs(f, 12, "semibold", "RIGHT"); f.v:SetPoint("RIGHT", -10, 0)
    d.facts[i] = f
    return f
  end
  local function toggle(i)
    local t = d.toggles[i]
    if t then return t end
    t = CreateFrame("Button", nil, d); t:SetSize(inner, 38)
    t.padShape, t.padHome = "row", "detail"
    t.padActions = function(self)
      return not self.locked and { PAD1 = { self.on and "Turn off" or "Turn on", function() self.run() end } } or {}
    end
    t.bg = t:CreateTexture(nil, "BACKGROUND"); t.bg:SetAllPoints()
    t.box = t:CreateTexture(nil, "ARTWORK"); t.box:SetSize(14, 14); t.box:SetPoint("LEFT", 10, 0)
    t.check = t:CreateTexture(nil, "OVERLAY"); t.check:SetSize(10, 10); t.check:SetPoint("CENTER", t.box)
    t.check:SetTexture(ICONS .. "check")
    t.label = fs(t, 12, "semibold"); t.label:SetPoint("TOPLEFT", 34, -5); t.label:SetWidth(inner - 44)
    t.hint = fs(t, 11, "medium"); t.hint:SetPoint("TOPLEFT", t.label, "BOTTOMLEFT", 0, -2); t.hint:SetWidth(inner - 44)
    textColor(t.hint, "textMuted")
    local function p(self)
      paint(self.bg, self.hover and "raised" or "row")
      paint(self.box, self.on and "primary" or "raisedHover")
      self.check:SetShown(self.on and true or false)
      self.check:SetVertexColor(Theme:Color("primaryText"))
    end
    t.Paint = p
    Theme:Paint(t, p)
    t:SetScript("OnEnter", function(self) self.hover = true; p(self) end)
    t:SetScript("OnLeave", function(self) self.hover = false; p(self) end)
    t:SetScript("OnClick", function(self) if not self.locked and self.run then self.run() end end)
    d.toggles[i] = t
    return t
  end

  function d:Fill(spec)
    for _, f in ipairs(self.facts) do f:Hide() end
    for _, t in ipairs(self.toggles) do t:Hide() end
    self.icon:Hide(); self.bar:Hide(); self.barLeft:Hide(); self.barRight:Hide()
    for _, b in pairs(self.buttons) do b:Hide() end
    if not spec then self.title:SetText(""); self.sub:SetText(""); self.desc:SetText(""); return end
    local y = 0
    local x = 0
    if spec.icon then
      self.icon:SetItem(spec.icon, spec.quality)
      self.icon:ClearAllPoints(); self.icon:SetPoint("TOPLEFT", 0, 0); self.icon:Show()
      x = 56
    end
    self.title:ClearAllPoints(); self.title:SetPoint("TOPLEFT", x, spec.icon and -5 or 0); self.title:SetWidth(inner - x)
    self.title:SetText(spec.title or "")
    if spec.titleRGB then self.title:SetTextColor(unpack(spec.titleRGB)) else textColor(self.title, "text") end
    self.sub:ClearAllPoints(); self.sub:SetPoint("TOPLEFT", self.title, "BOTTOMLEFT", 0, -4); self.sub:SetWidth(inner - x)
    self.sub:SetText(spec.sub or "")
    y = spec.icon and 44 or 36
    if spec.bar then
      local b = spec.bar
      y = y + 12
      self.bar:ClearAllPoints(); self.bar:SetPoint("TOPLEFT", 0, -y); self.bar:SetWidth(inner)
      self.bar:SetMinMaxValues(0, math.max(1, b.max or 1))
      self.bar:SetValue(math.min(b.value or 0, b.max or 1))
      self.bar:SetStatusBarColor(b.r or 0.3, b.g or 0.3, b.b or 0.3)
      self.bar.text:SetText(b.text or "")
      self.bar:Show()
      y = y + 16 + 6
      self.barLeft:ClearAllPoints(); self.barLeft:SetPoint("TOPLEFT", 0, -y); self.barLeft:SetText(b.left or ""); self.barLeft:Show()
      self.barRight:ClearAllPoints(); self.barRight:SetPoint("TOPRIGHT", 0, -y); self.barRight:SetText(b.right or ""); self.barRight:Show()
      y = y + 14
    end
    for i, f in ipairs(spec.facts or {}) do
      local row = fact(i)
      y = y + (i == 1 and 14 or 2)
      row:ClearAllPoints(); row:SetPoint("TOPLEFT", 0, -y)
      row.k:SetText(f[1]); row.v:SetText(f[2])
      if type(f[3]) == "table" then row.v:SetTextColor(unpack(f[3])) else textColor(row.v, f[3] or "text") end
      row:Show()
      y = y + 28
    end
    self.desc:ClearAllPoints()
    if spec.desc and spec.desc ~= "" then
      y = y + 14
      self.desc:SetPoint("TOPLEFT", 0, -y)
      self.desc:SetText(spec.desc)
      y = y + (Plain(self.desc:GetStringHeight()) or 16)
    else
      self.desc:SetText("")
    end
    -- switches and the button sit at the bottom
    local by = 0
    if spec.button then
      local b = actionButton(spec.button.variant or "secondary")
      b:SetLabel(spec.button.label)
      b.run = spec.button.run
      b:ClearAllPoints(); b:SetPoint("BOTTOMRIGHT", 0, 0)
      b:Show()
      by = by + 26 + 10
    end
    local toggles = spec.toggles or {}
    for i = #toggles, 1, -1 do
      local o, t = toggles[i], toggle(i)
      t.on, t.locked, t.run = o.on, o.locked, o.run
      t.padInfo = o.locked and true or nil
      t.label:SetText(o.label); t.hint:SetText(o.hint or "")
      t:SetAlpha(o.locked and 0.5 or 1)
      t:Paint()
      t:ClearAllPoints(); t:SetPoint("BOTTOMLEFT", 0, by)
      t:Show()
      by = by + 38 + 2
    end
  end
  return d
end

--------------------------------------------------------------------------
-- Reputation (C_Reputation, else the classic calls)
--------------------------------------------------------------------------

local R = { chip = "all", query = "" }
local CR = C_Reputation

local function numFactions() return Plain(call(CR.GetNumFactions)) or 0 end

local function faction(i)
  local d = call(CR.GetFactionDataByIndex, i)
  if type(d) ~= "table" then return end
  return { index = i, name = d.name, desc = d.description, standing = Plain(d.reaction) or 4,
    min = Plain(d.currentReactionThreshold) or 0, max = Plain(d.nextReactionThreshold) or 0, value = Plain(d.currentStanding) or 0,
    atWar = d.atWarWith, canWar = d.canToggleAtWar, header = d.isHeader, hasRep = d.isHeaderWithRep,
    collapsed = d.isCollapsed, watched = d.isWatched, child = d.isChild, id = d.factionID,
    canInactive = d.canSetInactive ~= false, inactive = call(CR.IsFactionActive, i) == false }
end

local function standingLabel(s)
  local key = "FACTION_STANDING_LABEL" .. s
  local sex = Plain(UnitSex("player"))
  if GetText then
    local ok, t = pcall(GetText, key, sex)
    if ok and t then return t end
  end
  return _G[key] or tostring(s)
end

local function standingColors(s)
  local c = FACTION_BAR_COLORS and FACTION_BAR_COLORS[s]
  local r, g, b = 0.6, 0.6, 0.6
  if c then r, g, b = c.r, c.g, c.b end
  local tr, tg, tb = Theme:Lighten(0.25, r, g, b)
  local fr, fg, fb = Theme:HealthTint(r, g, b)
  return { tr, tg, tb }, fr, fg, fb
end

local function repBar(f)
  local span = math.max(0, f.max - f.min)
  local cur = math.max(0, f.value - f.min)
  local text = span > 0 and (group(cur) .. " / " .. group(span)) or standingLabel(f.standing)
  local trgb, r, g, b = standingColors(f.standing)
  return { value = span > 0 and cur or 1, max = span > 0 and span or 1, r = r, g = g, b = b, text = text }, trgb
end

M.tabs.rep = {
  Build = function(_, ui)
    local body = newBody(ui)
    local tb = toolbar(body, LIST_W, { { "all", "All" }, { "war", "At war" } },
      function(k) R.chip = k; M:Refresh() end, function(t) R.query = t:lower(); M:Refresh() end)
    tb:SetPoint("TOPLEFT")
    local list = listView(body, LIST_W - 20)
    list:SetPoint("TOPLEFT", 12, -50)
    list:SetPoint("BOTTOMRIGHT", body, "BOTTOMLEFT", LIST_W - 8, C.FOOT_H + 8)
    local side = sideFrame(body)
    body.tb, body.list, body.detail = tb, list, detail(side)
    return body
  end,
  Fill = function(self)
    local body = self.ui.bodies.rep
    local all, counts = {}, { all = 0, war = 0 }
    for i = 1, numFactions() do
      local f = faction(i)
      if f then
        table.insert(all, f)
        if not f.header or f.hasRep then
          counts.all = counts.all + 1
          if f.atWar then counts.war = counts.war + 1 end
        end
      end
    end
    body.tb:SetChips(R.chip, counts)
    local filtering = R.chip ~= "all" or R.query ~= ""
    local function keep(f)
      if R.chip == "war" and not f.atWar then return false end
      if R.query ~= "" and not (f.name or ""):lower():find(R.query, 1, true) then return false end
      return true
    end
    -- selection: by id (else name); the first faction when none
    local sel
    for _, f in ipairs(all) do
      if (not f.header or f.hasRep) and ((R.sel and (f.id == R.sel or f.name == R.sel))) then sel = f end
    end
    local items, pendingHeader = {}, nil
    local exalted, revered, honored, closest = 0, 0, 0, nil
    for _, f in ipairs(all) do
      if not f.header or f.hasRep then
        if f.standing == 8 then exalted = exalted + 1 elseif f.standing == 7 then revered = revered + 1 elseif f.standing == 6 then honored = honored + 1 end
        local left = f.max - f.value
        if f.standing < 8 and f.standing >= 4 and left > 0 and (not closest or left < closest.left) then closest = { f = f, left = left } end
      end
      if f.header then
        local h = { header = true, label = f.name, collapsed = f.collapsed, meta = "",
          toggle = function()
            if f.collapsed then call(CR.ExpandFactionHeader, f.index)
            else call(CR.CollapseFactionHeader, f.index) end
            M:Refresh()
          end }
        if filtering then pendingHeader = h else table.insert(items, h) end
      end
      if (not f.header or f.hasRep) and keep(f) then
        if pendingHeader then table.insert(items, pendingHeader); pendingHeader = nil end
        sel = sel or (not filtering and f) or sel
        local bar, trgb = repBar(f)
        local tags = ""
        if f.watched then tags = tags .. Theme:Escape("textMuted") .. "  · on XP bar|r" end
        if f.atWar then tags = tags .. Theme:Escape("danger") .. "  · at war|r" end
        table.insert(items, { name = (f.name or "") .. tags, bar = bar, right = standingLabel(f.standing), rightRGB = trgb,
          selected = false, f = f, dim = f.inactive,
          onClick = function() R.sel = f.id or f.name; M:Refresh() end })
      end
    end
    if not sel then for _, it in ipairs(items) do if it.f then sel = it.f; break end end end
    for _, it in ipairs(items) do if it.f then it.selected = (it.f == sel) end end
    body.list:Fill(items, 36, R.query ~= "" and "Nothing matches" or "No factions here")

    if sel then
      local bar, trgb = repBar(sel)
      local nextName = sel.standing < 8 and standingLabel(sel.standing + 1) or nil
      bar.left = nextName and (group(sel.max - sel.value) .. " to " .. nextName) or "Highest standing"
      bar.right = sel.max > sel.min and string.format("%d%% of %s", (sel.value - sel.min) / (sel.max - sel.min) * 100, standingLabel(sel.standing)) or ""
      local spec = { title = sel.name, sub = standingLabel(sel.standing), bar = bar, desc = sel.desc, toggles = {
        { label = "Show on the XP bar", hint = "Track this faction under the action bars", on = sel.watched,
          run = function()
            if sel.watched then call(CR.SetWatchedFactionByID, 0) -- 0 clears it
            else call(CR.SetWatchedFactionByIndex, sel.index) end
            C_Timer.After(0.1, function() M:Refresh() end)
          end },
        { label = "At war", hint = sel.canWar and "Lets you attack its members" or "You can't go to war with this faction",
          on = sel.atWar, locked = not sel.canWar,
          run = function() call(CR.ToggleFactionAtWar, sel.index); C_Timer.After(0.1, function() M:Refresh() end) end },
        { label = "Move to inactive", hint = "Out of the list, kept under Inactive", on = sel.inactive, locked = not sel.canInactive,
          run = function()
            call(CR.SetFactionActive, sel.index, sel.inactive)
            C_Timer.After(0.1, function() M:Refresh() end)
          end },
      } }
      spec.sub = Theme:Escape("textSecondary") .. "|r" .. ("|cff%02x%02x%02x"):format(trgb[1] * 255, trgb[2] * 255, trgb[3] * 255) .. standingLabel(sel.standing) .. "|r"
      body.detail:Fill(spec)
    else
      body.detail:Fill(nil)
    end
    local white = Theme:Escape("text")
    body.foot.left:SetText(("%s %s%d|r      %s %s%d|r      %s %s%d|r"):format(standingLabel(8), white, exalted, standingLabel(7), white, revered,
      standingLabel(6), white, honored))
    body.foot.right:SetText(closest and ("Closest: " .. white .. closest.f.name .. "|r, " .. group(closest.left) .. " to " .. standingLabel(closest.f.standing + 1)) or "")
  end,
}

--------------------------------------------------------------------------
-- Skills
--------------------------------------------------------------------------

local S = { chip = "all", query = "" }
local CS = C_SkillInfo

local function numSkills() return Plain(call(CS.GetNumSkillLines)) or 0 end

local function skillLine(i)
  local d = call(CS.GetSkillLineInfo, i)
  if type(d) ~= "table" then return end
  return { index = i, name = d.name, header = d.isHeader, collapsed = d.isCollapsed,
    rank = Plain(d.rank) or 0, mod = Plain(d.modifier) or 0, max = Plain(d.maxRank) or 0,
    abandon = d.isAbandonable, desc = d.description }
end

-- profession ranks: the next one, the skill and level it needs (Classic)
local NEXT = { [75] = { "Journeyman", 50, 10 }, [150] = { "Expert", 125, 20 }, [225] = { "Artisan", 200, 35 } }
local TIER = { [75] = "Apprentice", [150] = "Journeyman", [225] = "Expert", [300] = "Artisan" }

-- by the header a line sits under (the game's own names, English as a
-- fallback); primary professions can also be told by "can unlearn"
local PRIMARY = { ["Professions"] = true, ["Trade Skills"] = true }
local SECONDARY = { ["Secondary Skills"] = true }
if type(TRADE_SKILLS) == "string" then PRIMARY[(TRADE_SKILLS:gsub(":%s*$", ""))] = true end
if type(SECONDARY_SKILLS) == "string" then SECONDARY[(SECONDARY_SKILLS:gsub(":%s*$", ""))] = true end
local RIDING_NAME = type(RIDING) == "string" and RIDING or "Riding"

-- "prof" (+ "primary" / "secondary"), "weapon" or "other"
local function kindOf(s)
  local lvl = Plain(UnitLevel("player")) or 1
  if s.name == RIDING_NAME then return "other" end -- ranks come from riding trainers, not skill
  if s.group and SECONDARY[s.group] then return "prof", "secondary" end
  if (s.group and PRIMARY[s.group]) or s.abandon then return "prof", "primary" end
  if s.max > 1 and s.max == lvl * 5 then return "weapon" end
  return "other"
end

local function trainable(s)
  local n = kindOf(s) == "prof" and NEXT[s.max]
  local lvl = Plain(UnitLevel("player")) or 1
  return n and s.rank >= n[2] and lvl >= n[3] and n or nil
end

local function canImprove(s)
  return (s.max > 1 and s.rank < s.max) or trainable(s) ~= nil
end

M.tabs.skills = {
  Build = function(_, ui)
    local body = newBody(ui)
    local tb = toolbar(body, LIST_W, { { "all", "All" }, { "raise", "Can improve" } },
      function(k) S.chip = k; M:Refresh() end, function(t) S.query = t:lower(); M:Refresh() end)
    tb:SetPoint("TOPLEFT")
    local list = listView(body, LIST_W - 20)
    list:SetPoint("TOPLEFT", 12, -50)
    list:SetPoint("BOTTOMRIGHT", body, "BOTTOMLEFT", LIST_W - 8, C.FOOT_H + 8)
    local side = sideFrame(body)
    body.tb, body.list, body.detail = tb, list, detail(side)
    return body
  end,
  Fill = function(self)
    local body = self.ui.bodies.skills
    -- this client can list a profession twice (under more than one
    -- heading): each skill once, where it first appears
    local lines, groupName, seen = {}, nil, {}
    for i = 1, numSkills() do
      local s = skillLine(i)
      if s and s.header then
        groupName = s.name
        table.insert(lines, s)
      elseif s and s.name and not seen[s.name] then
        seen[s.name] = true
        s.group = groupName
        table.insert(lines, s)
      end
    end
    -- a heading left with nothing under it goes too
    for i = #lines, 1, -1 do
      if lines[i].header and (not lines[i + 1] or lines[i + 1].header) and not lines[i].collapsed then table.remove(lines, i) end
    end
    local counts = { all = 0, raise = 0 }
    for _, s in ipairs(lines) do
      if not s.header then
        counts.all = counts.all + 1
        if canImprove(s) then counts.raise = counts.raise + 1 end
      end
    end
    body.tb:SetChips(S.chip, counts)
    local filtering = S.chip ~= "all" or S.query ~= ""
    local function keep(s)
      if S.chip == "raise" and not canImprove(s) then return false end
      if S.query ~= "" and not (s.name or ""):lower():find(S.query, 1, true) then return false end
      return true
    end
    local items, pendingHeader, sel = {}, nil, nil
    local profs, ready = 0, 0
    for _, s in ipairs(lines) do
      if s.header then
        local h = { header = true, label = s.name, collapsed = s.collapsed,
          toggle = function()
            if s.collapsed then call(CS.ExpandSkillHeader, s.index)
            else call(CS.CollapseSkillHeader, s.index) end
            M:Refresh()
          end }
        if filtering then pendingHeader = h else table.insert(items, h) end
      else
        local kind = kindOf(s)
        if select(2, kindOf(s)) == "primary" then profs = profs + 1 end
        local t = trainable(s)
        if t then ready = ready + 1 end
        if keep(s) then
          if pendingHeader then table.insert(items, pendingHeader); pendingHeader = nil end
          if S.sel == s.name then sel = s end
          local chip, chipKey
          if t then chip, chipKey = "Train " .. t[1] .. " now", "warning"
          elseif kind == "prof" and NEXT[s.max] and s.rank < NEXT[s.max][2] then chip = NEXT[s.max][1] .. " at " .. NEXT[s.max][2]
          elseif kind == "weapon" and s.rank < s.max then chip = (s.max - s.rank) .. " below max" end
          local bar, right
          if s.max > 1 then
            local fr, fg, fb = Theme:Color(s.rank >= s.max and "successFill" or "healthFill")
            local text = s.rank .. " / " .. s.max
            if s.mod ~= 0 then text = text .. (s.mod > 0 and " +" or " ") .. s.mod end
            bar = { value = s.rank, max = s.max, r = fr, g = fg, b = fb, text = text }
          else
            right = s.rank > 0 and "Known" or ""
          end
          table.insert(items, { name = s.name, chip = chip, chipKey = chipKey, bar = bar, right = right, rightKey = "textMuted",
            s = s, onClick = function() S.sel = s.name; M:Refresh() end })
        end
      end
    end
    if not sel then for _, it in ipairs(items) do if it.s then sel = it.s; break end end end
    for _, it in ipairs(items) do if it.s then it.selected = (it.s == sel) end end
    body.list:Fill(items, 34, S.query ~= "" and "Nothing matches" or "No skills here")

    if sel then
      local kind, t = kindOf(sel), trainable(sel)
      local spec = { title = sel.name, facts = {} }
      local lvl = Plain(UnitLevel("player")) or 1
      if sel.max > 1 then
        local fr, fg, fb = Theme:Color(sel.rank >= sel.max and "successFill" or "healthFill")
        spec.bar = { value = sel.rank, max = sel.max, r = fr, g = fg, b = fb, text = sel.rank .. " / " .. sel.max }
      end
      if kind == "prof" then
        spec.sub = TIER[sel.max] or ""
        table.insert(spec.facts, { "Max now", tostring(sel.max) })
        local n = NEXT[sel.max]
        if n then
          table.insert(spec.facts, { "Next rank", n[1] .. " (" .. (sel.max + 75) .. ")" })
          table.insert(spec.facts, { "Needs", "Skill " .. n[2] .. " · level " .. n[3], (sel.rank >= n[2] and lvl >= n[3]) and "success" or "danger" })
          if t then table.insert(spec.facts, { "Where", "Any " .. sel.name .. " trainer", "warning" }) end
        end
      elseif kind == "weapon" then
        spec.sub = "Weapon skill"
        table.insert(spec.facts, { "Max for level " .. lvl, tostring(sel.max) })
        table.insert(spec.facts, { "To raise", sel.rank < sel.max and "Fight with it" or "At the max", sel.rank < sel.max and "warning" or "success" })
      else
        spec.sub = ""
      end
      local desc = sel.desc or ""
      if kind == "weapon" and sel.rank < sel.max then
        desc = (desc ~= "" and (desc .. " ") or "") .. "Below the max you miss more and land more glancing blows: raise it on enemies of your level."
      end
      spec.desc = desc
      if sel.abandon then
        spec.button = { label = "Unlearn " .. sel.name, variant = "danger", run = function()
          StaticPopupDialogs.SHARDS_UNLEARN_SKILL = StaticPopupDialogs.SHARDS_UNLEARN_SKILL or {
            text = "Unlearn %s? Your skill and every recipe in it are lost.", button1 = YES or "Yes", button2 = NO or "No",
            timeout = 0, whileDead = true, hideOnEscape = true, showAlert = true,
            OnAccept = function(_, data) call(CS.AbandonSkill, data.index); C_Timer.After(0.2, function() M:Refresh() end) end,
          }
          ns.Popup:Show("SHARDS_UNLEARN_SKILL", sel.name, nil, { index = sel.index })
        end }
      end
      body.detail:Fill(spec)
    else
      body.detail:Fill(nil)
    end
    local white = Theme:Escape("text")
    body.foot.left:SetText(("Professions %s%d / 2|r      Can be raised %s%d|r"):format(white, profs, white, counts.raise))
    body.foot.right:SetText(ready > 0 and (Theme:Escape("warning") .. ready .. (ready == 1 and " rank ready to train" or " ranks ready to train") .. "|r") or "")
  end,
}

--------------------------------------------------------------------------
-- Currency: gold here and on your other characters, and C_CurrencyInfo
--------------------------------------------------------------------------

local CC = C_CurrencyInfo
local Y = {}

local function currencyList()
  local out = {}
  if not (CC and CC.GetCurrencyListSize and CC.GetCurrencyListInfo) then return out end
  for i = 1, (Plain(call(CC.GetCurrencyListSize)) or 0) do
    local d = call(CC.GetCurrencyListInfo, i)
    if type(d) == "table" and d.name then
      d.index = i
      table.insert(out, d)
    end
  end
  return out
end

local function currencyID(i)
  local link = CC.GetCurrencyListLink and call(CC.GetCurrencyListLink, i)
  return link and tonumber(link:match("currency:(%d+)"))
end

-- every character on this realm the bags module has seen, with money
local function realmGold()
  local Inv = ns.Inventory
  local realm
  if Inv and Inv.Character then realm = select(2, Inv.Character()) end -- (a and f() keeps only f's first value)
  local alts, total = {}, Plain(GetMoney()) or 0
  if type(realm) == "table" then
    local myName = select(2, Inv.PlayerKey())
    for name, c in pairs(realm) do
      if name ~= myName and type(c) == "table" and (c.money or 0) > 0 then
        table.insert(alts, { name = name, class = c.class, money = c.money, seen = c.seen })
        total = total + c.money
      end
    end
  end
  table.sort(alts, function(a, b) return a.money > b.money end)
  return alts, total
end

M.tabs.coin = {
  Build = function(_, ui)
    local body = newBody(ui)
    local top = CreateFrame("Frame", nil, body)
    top:SetPoint("TOPLEFT", 12, -14)
    top:SetSize(LIST_W - 24, 200)
    top.label = U.caps(top); top.label:SetPoint("TOPLEFT"); top.label:SetText("GOLD")
    top.cards = {}
    for i = 1, 2 do
      local c = CreateFrame("Frame", nil, top)
      c:SetSize((LIST_W - 24 - 2) / 2, 56)
      c:SetPoint("TOPLEFT", (i - 1) * ((LIST_W - 24 - 2) / 2 + 2), -24)
      c.bg = c:CreateTexture(nil, "BACKGROUND"); c.bg:SetAllPoints()
      Theme:Paint(c.bg, function(t) paint(t, "row") end)
      c.k = fs(c, 11, "medium"); c.k:SetPoint("TOPLEFT", 14, -12); textColor(c.k, "textSecondary")
      c.v = fs(c, 15, "semibold"); c.v:SetPoint("BOTTOMLEFT", 14, 10)
      top.cards[i] = c
    end
    top.alts = {}
    for i = 1, 4 do
      local a = CreateFrame("Frame", nil, top)
      a:SetSize(LIST_W - 24, 26)
      a:SetPoint("TOPLEFT", 0, -(24 + 56 + 4 + (i - 1) * 28))
      a.bg = a:CreateTexture(nil, "BACKGROUND"); a.bg:SetAllPoints(); a.bg:SetColorTexture(1, 1, 1, 0.02)
      a.name = fs(a, 12, "semibold"); a.name:SetPoint("LEFT", 14, 0)
      a.seen = fs(a, 11, "medium"); a.seen:SetPoint("LEFT", a.name, "RIGHT", 10, 0); textColor(a.seen, "textMuted")
      a.money = fs(a, 12, "semibold", "RIGHT"); a.money:SetPoint("RIGHT", -14, 0)
      top.alts[i] = a
    end
    top.curLabel = U.caps(top)
    top.curHint = fs(top, 11, "medium", "RIGHT"); textColor(top.curHint, "textMuted")
    local list = listView(body, LIST_W - 20)
    list:SetPoint("BOTTOMRIGHT", body, "BOTTOMLEFT", LIST_W - 8, C.FOOT_H + 8)
    local side = sideFrame(body)
    body.top, body.list, body.detail = top, list, detail(side)
    return body
  end,
  Fill = function(self)
    local body = self.ui.bodies.coin
    local top = body.top
    local alts, total = realmGold()
    top.cards[1].k:SetText("On " .. (Plain(UnitName("player")) or "you"))
    top.cards[1].v:SetText(Kit:Money(GetMoney(), 14, true))
    top.cards[2].k:SetText("All characters on this realm")
    top.cards[2].v:SetText(Kit:Money(total, 14))
    local shown = math.min(4, #alts)
    for i, a in ipairs(top.alts) do
      local alt = alts[i]
      if alt and i <= shown then
        a.name:SetText(alt.name)
        a.name:SetTextColor(Theme:Lighten(0.25, Theme:ClassColor(alt.class)))
        a.seen:SetText(ago(alt.seen))
        a.money:SetText(Kit:Money(alt.money, 12))
        a:Show()
      else
        a:Hide()
      end
    end
    local y = 24 + 56 + 4 + shown * 28 + 14
    top.curLabel:ClearAllPoints(); top.curLabel:SetPoint("TOPLEFT", 0, -y); top.curLabel:SetText((CURRENCY or "Currency"):upper())
    top.curHint:ClearAllPoints(); top.curHint:SetPoint("TOPRIGHT", 0, -y); top.curHint:SetText(M.words.coins)
    body.list:ClearAllPoints()
    body.list:SetPoint("TOPLEFT", 12, -(14 + y + 20))
    body.list:SetPoint("BOTTOMRIGHT", body, "BOTTOMLEFT", LIST_W - 8, C.FOOT_H + 8)

    local items, sel, n = {}, nil, 0
    for _, d in ipairs(currencyList()) do
      if d.isHeader then
        table.insert(items, { header = true, label = d.name, collapsed = not d.isHeaderExpanded,
          toggle = function() call(CC.ExpandCurrencyList, d.index, not d.isHeaderExpanded); M:Refresh() end })
      else
        if Y.sel == d.name then sel = d end
        if d.isShowInBackpack then n = n + 1 end
        local max = Plain(d.maxQuantity) or 0
        table.insert(items, { name = d.name, icon = d.iconFileID or QUESTION, quality = d.quality,
          right = group(d.quantity) .. (max > 0 and (Theme:Escape("textMuted") .. " / " .. group(max) .. "|r") or ""), rightW = 110,
          d = d, onClick = function() Y.sel = d.name; M:Refresh() end,
          button = { icon = d.isShowInBackpack and "eye" or "eye-off", colorKey = d.isShowInBackpack and "text" or "textMuted",
            tip = d.isShowInBackpack and "Shown under your bags: click to hide" or "Show under your bags",
            run = function()
              -- the game keeps at most three and ignores a fourth without a word
              local cap = MAX_WATCHED_TOKENS or 3
              if not d.isShowInBackpack and n >= cap then
                return ns:Print(("Up to %d currencies show under your bags: hide one first."):format(cap))
              end
              call(CC.SetCurrencyBackpack, d.index, not d.isShowInBackpack)
              C_Timer.After(0.1, function() M:Refresh() end)
            end } })
      end
    end
    if not sel then for _, it in ipairs(items) do if it.d then sel = it.d; break end end end
    for _, it in ipairs(items) do if it.d then it.selected = (it.d == sel) end end
    body.list:Fill(items, 40, "No currencies yet")

    if sel then
      local id = currencyID(sel.index)
      local info = id and CC.GetCurrencyInfo and call(CC.GetCurrencyInfo, id)
      local facts = { { "You have", group(sel.quantity) } }
      local max = Plain(sel.maxQuantity) or 0
      if max > 0 then table.insert(facts, { "Most you can hold", group(max) }) end
      local week = Plain(sel.maxWeeklyQuantity) or 0
      if week > 0 then table.insert(facts, { "This week", group(sel.quantityEarnedThisWeek) .. " / " .. group(week) }) end
      table.insert(facts, { "Under your bags", sel.isShowInBackpack and "Shown" or "Hidden", sel.isShowInBackpack and "success" or "textMuted" })
      body.detail:Fill({ title = sel.name, icon = sel.iconFileID or QUESTION, quality = sel.quality, facts = facts,
        desc = info and info.description or "" })
    else
      body.detail:Fill({ title = "No currencies", desc = "Currencies you earn (tokens, marks, prize tickets) show here." })
    end
    body.foot.left:SetText(n .. (n == 1 and " currency shown under your bags" or " currencies shown under your bags"))
    body.foot.right:SetText("Other characters: as the bags last saw them")
  end,
}

--------------------------------------------------------------------------
-- Honor: this realm keeps no PvP ranks, so the tab is just your kills: the
-- lifetime count big in the middle, today and yesterday under it
--------------------------------------------------------------------------

-- kills and honor for a day: (kills, honor) on this client, (kills,
-- dishonorable, honor) on older ones
local function dayStats(fn)
  if select("#", call(fn)) >= 3 then
    local hk, _, honor = call(fn)
    return hk, honor
  end
  return call(fn)
end

-- A page with one big line in the middle and two cards under it (the inspect window's honor
-- and guild pages too). labels: the cards'; body.col has the pieces.
function M:BuildBigPage(ui, icon, caption, labels)
  local body = newBody(ui)
  local col = CreateFrame("Frame", nil, body)
  col:SetSize(520, 330)
  col:SetPoint("CENTER", body, "CENTER", 0, C.FOOT_H / 2)
  col.icon = col:CreateTexture(nil, "ARTWORK")
  col.icon:SetSize(36, 36); col.icon:SetPoint("TOP", 0, 0)
  col.icon:SetTexture(ICONS .. icon)
  Theme:Paint(col.icon, function(t) t:SetVertexColor(Theme:Color("textMuted")) end)
  col.total = fs(col, 48, "semibold", "CENTER"); col.total:SetPoint("TOP", col.icon, "BOTTOM", 0, -14)
  col.caption = U.caps(col); col.caption:SetPoint("TOP", col.total, "BOTTOM", 0, -8)
  col.caption:SetText(caption)
  col.dishonor = fs(col, 11, "medium", "CENTER"); col.dishonor:SetPoint("TOP", col.caption, "BOTTOM", 0, -6)
  textColor(col.dishonor, "textMuted")
  col.days = {}
  local w = (520 - 12) / 2
  for i, label in ipairs(labels) do
    local d = CreateFrame("Frame", nil, col)
    d:SetSize(w, 96)
    d:SetPoint("BOTTOMLEFT", (i - 1) * (w + 12), 0)
    d.bg = d:CreateTexture(nil, "BACKGROUND"); d.bg:SetAllPoints()
    Theme:Paint(d.bg, function(t) paint(t, "row") end)
    d.label = U.caps(d); d.label:SetPoint("TOPLEFT", 18, -16); d.label:SetText(label)
    d.kills = fs(d, 26, "semibold"); d.kills:SetPoint("BOTTOMLEFT", 18, 16)
    d.unit = fs(d, 12, "medium"); d.unit:SetPoint("BOTTOMLEFT", d.kills, "BOTTOMRIGHT", 6, 3)
    textColor(d.unit, "textSecondary")
    d.honor = fs(d, 13, "semibold", "RIGHT"); d.honor:SetPoint("BOTTOMRIGHT", -18, 19)
    textColor(d.honor, "coinGold")
    col.days[i] = d
  end
  body.col = col
  return body
end

M.tabs.honor = {
  Supported = function() return type(GetPVPLifetimeStats) == "function" end,
  Build = function(self, ui)
    local body = self:BuildBigPage(ui, "mi-pvp", "HONORABLE KILLS", { "TODAY", "YESTERDAY" })
    for _, d in ipairs(body.col.days) do d.unit:SetText("kills") end
    return body
  end,
  Fill = function(self)
    local body = self.ui.bodies.honor
    local col = body.col
    local hk, dk = call(GetPVPLifetimeStats)
    col.total:SetText(group(hk))
    local dkn = Plain(dk) or 0
    col.dishonor:SetText(dkn > 0 and (group(dk) .. " dishonorable") or "Lifetime")
    for i, fn in ipairs({ GetPVPSessionStats, GetPVPYesterdayStats }) do
      local d = col.days[i]
      local kills, honor = dayStats(fn)
      d.kills:SetText(group(kills))
      local h = Plain(honor) or 0
      d.honor:SetText(h > 0 and (group(honor) .. " honor") or "")
    end
    body.foot.left:SetText("Kills of the same player count less each time that day")
    body.foot.right:SetText("")
  end,
}

--------------------------------------------------------------------------
-- Statistics (the achievement statistics API, when this client has it)
--------------------------------------------------------------------------

local T = { query = "" }

local function statsAPI()
  return type(GetStatisticsCategoryList) == "function" and type(GetCategoryInfo) == "function"
    and type(GetCategoryNumAchievements) == "function" and type(GetAchievementInfo) == "function"
    and type(GetStatistic) == "function"
end

local function categories()
  local list = {}
  local ids = call(GetStatisticsCategoryList)
  for _, id in ipairs(type(ids) == "table" and ids or {}) do
    local name, parent = call(GetCategoryInfo, id)
    if name then table.insert(list, { id = id, name = name, parent = Plain(parent) or -1 }) end
  end
  -- children right after their parent
  local out, byParent = {}, {}
  for _, c in ipairs(list) do
    byParent[c.parent] = byParent[c.parent] or {}
    table.insert(byParent[c.parent], c)
  end
  local known = {}
  for _, c in ipairs(list) do known[c.id] = true end
  for _, c in ipairs(list) do
    if not known[c.parent] then -- top level: its parent isn't a statistics category
      table.insert(out, c)
      for _, ch in ipairs(byParent[c.id] or {}) do ch.child = true; table.insert(out, ch) end
    end
  end
  return #out > 0 and out or list
end

local function statRows(cat)
  local rows = {}
  for i = 1, (Plain(call(GetCategoryNumAchievements, cat.id)) or 0) do
    local id, name = call(GetAchievementInfo, cat.id, i)
    if id and name then
      local v = call(GetStatistic, id)
      table.insert(rows, { name = name, value = (v and v ~= "") and v or "–", cat = cat.name })
    end
  end
  return rows
end

M.tabs.stats = {
  Supported = statsAPI,
  Build = function(_, ui)
    local body = newBody(ui)
    -- categories on the left (220), the list on the right
    local cats = listView(body, 208)
    cats.padHome = "cats"
    cats:SetPoint("TOPLEFT", 12, -12)
    cats:SetPoint("BOTTOMRIGHT", body, "BOTTOMLEFT", 220, C.FOOT_H + 8)
    local edge = Kit:Divider(body); edge:SetWidth(1); edge:ClearAllPoints()
    edge:SetPoint("TOPLEFT", 228, 0); edge:SetPoint("BOTTOMLEFT", 228, C.FOOT_H)
    -- searching reads every statistic: wait for a pause in typing
    local stamp = 0
    local tb = toolbar(body, C.W - C.RAIL_W - 229, nil, nil, function(t)
      stamp = stamp + 1
      local mine = stamp
      C_Timer.After(0.3, function()
        if mine ~= stamp then return end
        T.query = t:lower(); M:Refresh()
      end)
    end, 220)
    tb:SetPoint("TOPLEFT", 229, 0)
    tb.title = fs(tb, 13, "semibold"); tb.title:SetPoint("LEFT", 16, 0)
    local list = listView(body, C.W - C.RAIL_W - 261)
    list:SetPoint("TOPLEFT", 245, -54)
    list:SetPoint("BOTTOMRIGHT", -16, C.FOOT_H + 8)
    body.cats, body.tb, body.list = cats, tb, list
    return body
  end,
  Fill = function(self)
    local body = self.ui.bodies.stats
    local cs = categories()
    local current
    for _, c in ipairs(cs) do if c.id == T.cat then current = c end end
    current = current or cs[1]
    local catItems = {}
    for _, c in ipairs(cs) do
      table.insert(catItems, { name = (c.child and "   " or "") .. c.name, nameKey = (T.query == "" and c == current) and "text" or "textSecondary",
        selected = T.query == "" and c == current, onClick = function() T.cat = c.id; T.query = ""; body.tb.search:SetText(""); M:Refresh() end })
    end
    body.cats:Fill(catItems, 32, "No statistics")
    local rows = {}
    if T.query ~= "" then
      for _, c in ipairs(cs) do
        for _, r in ipairs(statRows(c)) do
          if r.name:lower():find(T.query, 1, true) then table.insert(rows, r) end
        end
      end
      body.tb.title:SetText("Search: " .. #rows .. " found")
    elseif current then
      rows = statRows(current)
      body.tb.title:SetText(current.name)
    end
    local items = {}
    for _, r in ipairs(rows) do
      table.insert(items, { name = r.name, nameKey = "tooltipBody", right = r.value, rightW = 120,
        chip = T.query ~= "" and r.cat or nil, chipKey = "textMuted" })
    end
    body.list:Fill(items, 30, T.query ~= "" and "Nothing matches" or "Nothing here yet")
    body.foot.left:SetText("")
    body.foot.right:SetText("")
  end,
}

--------------------------------------------------------------------------
-- Pet: the hunter's or warlock's pet. Who it is, how it feels (hunter
-- pets: happiness, loyalty, XP, training points, diet), its model, and
-- its stats. Pet numbers can be secret like the player's: they go to the
-- widgets as they are, and only plain ones are used for colours.
--------------------------------------------------------------------------

local HAPPY = {
  [1] = { "Unhappy", "danger", "Deals 75% damage and loses loyalty. Feed it.", "pet-unhappy" },
  [2] = { "Content", "warning", "Deals full damage. Feed it to make it happy.", "pet-content" },
  [3] = { "Happy", "success", "Deals 125% damage and gains loyalty.", "pet-happy" },
}
local MOOD_ICONS = [[Interface\AddOns\Shards\Media\Textures\Chat\]]
local PET_ATTRS = { "STR", "AGI", "STA", "INT", "SPI" }

-- "(Loyalty Level 6) Best Friend" -> "6 · Best Friend"
local function loyaltyText(loyalty)
  if type(loyalty) == "number" and not ns.Compat.IsSecret(loyalty) then return tostring(loyalty) end
  if type(loyalty) ~= "string" or ns.Compat.IsSecret(loyalty) or loyalty == "" then return "–" end
  local lvl = loyalty:match("(%d+)")
  local name = loyalty:match("%)%s*(.+)$")
  if lvl and name then return lvl .. " · " .. name end
  return loyalty
end

-- the first foods, and how many more (the tile is narrow)
local function foodText(foods)
  if #foods == 0 then return "–" end
  if #foods <= 2 then return table.concat(foods, ", ") end
  return foods[1] .. ", " .. foods[2] .. Theme:Escape("textMuted") .. " +" .. (#foods - 2) .. "|r"
end

local function petFoods()
  local t = call(C_PetInfo.GetPetFoodTypes)
  return type(t) == "table" and t or {}
end

local function petStat(i)
  local _, value, pos, neg = call(UnitStat, "pet", i)
  local p, n = Plain(pos) or 0, Plain(neg) or 0
  return Plain(value), value, (p > 0 and "success") or (n < 0 and "danger") or "text"
end

M.tabs.pet = {
  Build = function(_, ui)
    local body = newBody(ui)
    -- left: the card, three tiles, XP, the model
    local left = CreateFrame("Frame", nil, body)
    left:SetPoint("TOPLEFT", 12, -14)
    left:SetPoint("BOTTOMRIGHT", body, "BOTTOMLEFT", LIST_W - 12, C.FOOT_H + 12)
    local card = CreateFrame("Frame", nil, left)
    card:SetPoint("TOPLEFT"); card:SetPoint("TOPRIGHT"); card:SetHeight(64)
    card.bg = card:CreateTexture(nil, "BACKGROUND"); card.bg:SetAllPoints()
    Theme:Paint(card.bg, function(t) paint(t, "row") end)
    card.name = fs(card, 17, "semibold"); card.name:SetPoint("TOPLEFT", 16, -14)
    card.sub = fs(card, 11, "medium"); card.sub:SetPoint("TOPLEFT", card.name, "BOTTOMLEFT", 0, -4); textColor(card.sub, "textSecondary")
    card.mood = CreateFrame("Frame", nil, card); card.mood:SetHeight(26); card.mood:SetPoint("RIGHT", -16, 0)
    card.mood.bg = card.mood:CreateTexture(nil, "BACKGROUND"); card.mood.bg:SetAllPoints()
    Theme:Paint(card.mood.bg, function(t) paint(t, "raisedHover") end)
    -- a face for the mood (smiling, flat, frowning) in its colour, then the words
    card.mood.icon = card.mood:CreateTexture(nil, "ARTWORK")
    card.mood.icon:SetSize(16, 16); card.mood.icon:SetPoint("LEFT", 6, 0)
    Theme:Paint(card.mood.icon, function(t) if t.colorKey then t:SetVertexColor(Theme:Color(t.colorKey)) end end)
    card.mood.text = fs(card.mood, 11, "semibold"); card.mood.text:SetPoint("LEFT", card.mood.icon, "RIGHT", 6, 0)
    left.card = card
    left.tiles = {}
    local tw = (LIST_W - 24 - 4) / 3
    for i = 1, 3 do
      local t = CreateFrame("Frame", nil, left)
      t:SetSize(tw, 52)
      t:SetPoint("TOPLEFT", (i - 1) * (tw + 2), -(64 + 2))
      t.bg = t:CreateTexture(nil, "BACKGROUND"); t.bg:SetAllPoints()
      Theme:Paint(t.bg, function(x) paint(x, "row") end)
      t.k = fs(t, 11, "medium"); t.k:SetPoint("TOPLEFT", 12, -10); textColor(t.k, "textSecondary")
      t.v = fs(t, 13, "semibold"); t.v:SetPoint("BOTTOMLEFT", 12, 10); t.v:SetWidth(tw - 24)
      left.tiles[i] = t
    end
    local xp = CreateFrame("StatusBar", nil, left)
    xp:SetPoint("TOPLEFT", 0, -(64 + 2 + 52 + 26)); xp:SetPoint("TOPRIGHT", 0, -(64 + 2 + 52 + 26)); xp:SetHeight(10)
    xp:SetStatusBarTexture(Theme.media.flat)
    xp.bg = xp:CreateTexture(nil, "BACKGROUND"); xp.bg:SetAllPoints()
    Theme:Paint(xp, function(b) paint(b.bg, "track"); b:SetStatusBarColor(Theme:Color("successFill")) end)
    xp.text = fs(left, 11, "semibold"); xp.text:SetPoint("BOTTOMLEFT", xp, "TOPLEFT", 0, 4)
    xp.note = fs(left, 11, "medium", "RIGHT"); xp.note:SetPoint("BOTTOMRIGHT", xp, "TOPRIGHT", 0, 4); textColor(xp.note, "textMuted")
    left.xp = xp
    local model = M:BuildModel(left, "pet")
    model:SetPoint("TOPLEFT", xp, "BOTTOMLEFT", 0, -12)
    model:SetPoint("BOTTOMRIGHT")
    left.model = model
    left.empty = fs(body, 13, "medium", "CENTER"); left.empty:SetPoint("CENTER", body, "CENTER", 0, 20); textColor(left.empty, "textMuted")

    -- right: attributes, then melee, defense and resistances as rows
    local side = sideFrame(body)
    side.attrs = {}
    local inner = DETAIL_W - 36
    local cw = math.floor((inner - 8) / 5)
    side.title = U.caps(side); side.title:SetPoint("TOPLEFT", 18, -18); side.title:SetText("ATTRIBUTES")
    for i = 1, 5 do
      local c = CreateFrame("Frame", nil, side)
      c:SetSize(cw, 40)
      c:SetPoint("TOPLEFT", 18 + (i - 1) * (cw + 2), -38)
      c.bg = c:CreateTexture(nil, "BACKGROUND"); c.bg:SetAllPoints()
      Theme:Paint(c.bg, function(t) paint(t, "row") end)
      c.k = fs(c, 10, "semibold", "CENTER"); c.k:SetPoint("TOP", 0, -6); textColor(c.k, "textSecondary"); c.k:SetText(PET_ATTRS[i])
      c.v = fs(c, 15, "semibold", "CENTER"); c.v:SetPoint("BOTTOM", 0, 5)
      side.attrs[i] = c
    end
    side.rows = {}
    local function row(i)
      local r = side.rows[i]
      if r then return r end
      r = CreateFrame("Frame", nil, side); r:SetSize(inner, 22)
      r.bg = r:CreateTexture(nil, "BACKGROUND"); r.bg:SetAllPoints()
      Theme:Paint(r.bg, function(t) paint(t, "row") end)
      r.k = fs(r, 12, "medium"); r.k:SetPoint("LEFT", 10, 0); textColor(r.k, "textSecondary")
      r.v = fs(r, 12, "semibold", "RIGHT"); r.v:SetPoint("RIGHT", -10, 0)
      side.rows[i] = r
      return r
    end
    side.row = row
    side.labels = {}
    for i = 1, 5 do side.labels[i] = U.caps(side) end
    -- resistances: five small cells
    side.resists = {}
    for i = 1, 5 do
      local c = CreateFrame("Frame", nil, side)
      c:SetSize(cw, 22)
      c.bg = c:CreateTexture(nil, "BACKGROUND"); c.bg:SetAllPoints()
      Theme:Paint(c.bg, function(t) paint(t, "row") end)
      c.t = fs(c, 10, "semibold", "CENTER"); c.t:SetPoint("CENTER")
      side.resists[i] = c
    end
    side.note = Theme:CreateFontString(side, 11, "OVERLAY", nil, "medium")
    side.note:SetJustifyH("LEFT"); side.note:SetWordWrap(true); side.note:SetWidth(inner); side.note:SetSpacing(2)
    side.note:SetPoint("BOTTOMLEFT", 18, 14)
    textColor(side.note, "textSecondary")
    body.left, body.side = left, side
    return body
  end,
  Fill = function(self)
    local body = self.ui.bodies.pet
    local L, S = body.left, body.side
    local hasUI, isHunter = call(HasPetUI)
    local present = UnitExists("pet") and hasUI
    for _, region in ipairs({ L.card, L.xp, L.xp.text, L.xp.note, L.model, S }) do region:SetShown(present and true or false) end
    for _, t in ipairs(L.tiles) do t:SetShown(present and true or false) end
    L.empty:SetShown(not present)
    if not present then
      L.empty:SetText("No pet out. Call or summon one to see it here.")
      body.foot.left:SetText(""); body.foot.right:SetText("")
      body.petGUID, body.modelLoaded = nil, nil
      return
    end

    -- who it is
    local name = UnitName("pet")
    U.setValue(L.card.name, Plain(name), name)
    local level = Plain(UnitLevel("pet"))
    local family = call(UnitCreatureFamily, "pet") or call(UnitCreatureType, "pet") or ""
    local owner = isHunter and "hunter pet" or "minion"
    local who = (LEVEL or "Level") .. " " .. (level or "?")
    if family ~= "" then who = who .. " " .. family end
    L.card.sub:SetText(who .. "  ·  " .. owner)

    -- how it feels (hunter pets)
    local happiness, damagePct, loyaltyRate = call(C_PetInfo.GetPetHappiness)
    happiness, damagePct, loyaltyRate = Plain(happiness), Plain(damagePct), Plain(loyaltyRate)
    local mood = isHunter and happiness and HAPPY[happiness]
    if mood then
      L.card.mood.text:SetText(mood[1] .. (damagePct and ("  ·  " .. damagePct .. "% damage") or ""))
      textColor(L.card.mood.text, mood[2])
      local icon = L.card.mood.icon
      icon:SetTexture(MOOD_ICONS .. mood[4])
      icon.colorKey = mood[2]
      icon:SetVertexColor(Theme:Color(mood[2]))
      L.card.mood:SetWidth((Plain(L.card.mood.text:GetStringWidth()) or 60) + 6 + 16 + 6 + 10)
      L.card.mood:Show()
    else
      L.card.mood:Hide()
    end
    local loyalty = isHunter and call(C_PetInfo.GetPetLoyalty) or nil
    local tpTotal, tpSpent = call(C_PetInfo.GetPetTrainingPoints)
    tpTotal, tpSpent = Plain(tpTotal), Plain(tpSpent)
    local foods = isHunter and petFoods() or {}
    -- Points earned grow with loyalty (level x (loyalty - 1)), so a freshly
    -- tamed pet earns none yet while its abilities already cost some: the
    -- free count goes below zero (Blizzard shows it in red too). Say so
    -- instead of "-20 of 0"; the pet can't learn until it's back above zero.
    local tpText = "–"
    if tpTotal and tpSpent then
      local free = tpTotal - tpSpent
      if free < 0 then
        tpText = Theme:Escape("danger") .. free .. "|r" .. Theme:Escape("textMuted") .. " until loyalty rises|r"
      else
        tpText = free .. Theme:Escape("textMuted") .. " of " .. tpTotal .. "|r"
      end
    end
    local tiles = {
      { "Loyalty", loyaltyText(loyalty) },
      { "Training points", tpText },
      { "Eats", foodText(foods) },
    }
    for i, t in ipairs(L.tiles) do
      t.k:SetText(tiles[i][1]); t.v:SetText(tiles[i][2])
      t:SetShown(isHunter and true or false)
    end

    -- XP (hunter pets level up on their own)
    local cur, max = call(GetPetExperience)
    local pc, pm = Plain(cur), Plain(max)
    if isHunter and cur ~= nil and max ~= nil then -- (no truth test on a maybe-secret value)
      L.xp:SetMinMaxValues(0, max); L.xp:SetValue(cur)
      if pc and pm and pm > 0 then
        L.xp.text:SetText(group(pc) .. " / " .. group(pm) .. " XP" .. Theme:Escape("textMuted") .. string.format("  ·  %d%%", pc / pm * 100) .. "|r")
        -- a hunter pet can't outlevel the hunter: there its XP waits
        local mine = Plain(UnitLevel("player"))
        if level and mine and level >= mine then L.xp.note:SetText("At your level: it grows with you")
        else L.xp.note:SetText(group(pm - pc) .. " to level " .. ((level or 0) + 1)) end
      else
        L.xp.text:SetText(cur); L.xp.note:SetText("")
      end
      L.xp:Show(); L.xp.text:Show(); L.xp.note:Show()
    else
      L.xp:Hide(); L.xp.text:Hide(); L.xp.note:Hide()
    end
    -- the model sits right under the card when there are no tiles or XP
    L.model:ClearAllPoints()
    if isHunter then L.model:SetPoint("TOPLEFT", L.xp, "BOTTOMLEFT", 0, -12)
    else L.model:SetPoint("TOPLEFT", L.card, "BOTTOMLEFT", 0, -10) end
    L.model:SetPoint("BOTTOMRIGHT")
    -- a new pet: load its model (not on every redraw, which restarts it)
    -- (the GUID may be secret, so "not loaded yet" is its own flag)
    local guid = Plain(UnitGUID("pet"))
    if not body.modelLoaded or body.reloadModel or guid ~= body.petGUID then
      body.petGUID, body.reloadModel, body.modelLoaded = guid, nil, true
      M:SetModelUnit(L.model)
    end

    -- stats
    -- all plain zeros = the client gives no pet stats: a dash, not a false 0
    local vals, any = {}, false
    for i = 1, #S.attrs do
      vals[i] = { petStat(i) }
      if vals[i][1] == nil or vals[i][1] ~= 0 then any = true end
    end
    -- (this client gives pets no attributes, as Blizzard's own pet pane shows none:
    -- then the cells go and the stats start at the top)
    for i, c in ipairs(S.attrs) do
      local v, raw, key = vals[i][1], vals[i][2], vals[i][3]
      U.setValue(c.v, v and tostring(v), raw); textColor(c.v, key)
      c:SetShown(any)
    end
    S.title:SetShown(any)
    for _, r in ipairs(S.rows) do r:Hide() end
    for _, l in ipairs(S.labels) do l:Hide() end
    local y, n, nl = any and (38 + 40) or 6, 0, 0
    local function label(text)
      nl = nl + 1
      local l = S.labels[nl]
      y = y + 12
      l:ClearAllPoints(); l:SetPoint("TOPLEFT", 18, -y); l:SetText(text); l:Show()
      y = y + 18
    end
    local function line(k, v, raw, key)
      n = n + 1
      local r = S.row(n)
      r:ClearAllPoints(); r:SetPoint("TOPLEFT", 18, -y)
      r.k:SetText(k); U.setValue(r.v, v, raw); textColor(r.v, key or "text")
      r:Show()
      y = y + 24
    end
    label("GENERAL")
    local hp = call(UnitHealthMax, "pet")
    line("Health", Plain(hp) and group(hp) or nil, hp)
    local function pct(v) v = Plain(v); return v and string.format("%.1f%%", v) or nil end
    label("MELEE")
    local base, pos, neg = call(UnitAttackPower, "pet")
    local b, p, ng = Plain(base), Plain(pos) or 0, Plain(neg) or 0
    line("Attack power", b and tostring(b + p + ng) or nil, base, (p > 0 and "success") or (ng < 0 and "danger") or nil)
    local lo, hi = call(UnitDamage, "pet")
    lo, hi = Plain(lo), Plain(hi)
    line("Damage", lo and hi and (math.max(1, math.floor(lo)) .. "–" .. math.ceil(hi)) or nil)
    local speed = Plain(call(UnitAttackSpeed, "pet"))
    line("Speed", speed and string.format("%.2f s", speed) or nil)
    if type(GetPetCritChance) == "function" then line("Critical strike", pct(call(GetPetCritChance))) end
    if type(GetPetHitChanceModifier) == "function" then
      local hit = Plain(call(GetPetHitChanceModifier))
      if hit and hit ~= 0 then line("Hit bonus", pct(hit)) end
    end
    label("DEFENSE")
    local _, armor = call(UnitArmor, "pet")
    line("Armor", Plain(armor) and group(armor) or nil, armor)
    if type(GetPetDodgeChance) == "function" then line("Dodge", pct(call(GetPetDodgeChance))) end
    label("RESISTANCES")
    local cw = Plain(S.resists[1]:GetWidth()) or 63
    for i, s in ipairs({ { 6, "Arcane" }, { 2, "Fire" }, { 3, "Nature" }, { 4, "Frost" }, { 5, "Shadow" } }) do
      local _, total = call(UnitResistance, "pet", s[1])
      local v = Plain(total)
      local c = S.resists[i]
      c.t:SetText(Theme:Escape("textMuted") .. s[2] .. "|r " .. (v and tostring(v) or "–"))
      c:ClearAllPoints(); c:SetPoint("TOPLEFT", 18 + (i - 1) * (cw + 2), -y)
      c:Show()
    end
    y = y + 24
    S.note:SetText(mood and mood[3] or (isHunter and "" or "Your minion's strength follows yours."))

    -- footer: loyalty rate and how to keep it happy
    if isHunter and loyaltyRate then
      body.foot.left:SetText(loyaltyRate >= 0 and "Gaining loyalty" or (Theme:Escape("danger") .. "Losing loyalty|r: feed your pet"))
    else
      body.foot.left:SetText("")
    end
    body.foot.right:SetText(isHunter and "Feed Pet keeps it happy; a happy pet levels its loyalty" or "")
  end,
}
