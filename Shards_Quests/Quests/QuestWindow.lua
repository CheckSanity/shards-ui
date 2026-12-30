local ns = Shards -- the core's namespace (this file is part of a load-on-demand pack)

-- Quest window and NPC dialogue: our own page drawn inside Blizzard's
-- QuestFrame / GossipFrame (board "Quest Windows").
--   why       Blizzard types the description in letter by letter, fades the
--             turn-in pages through one shared fade list and lays gossip out
--             in a ScrollBox measured in its own font. Restyled from the
--             outside, any of those could leave the text blank or half laid
--             out. Now Blizzard's frames only hold the conversation (events,
--             Escape, closing, popups, addons that look for QuestFrame) with
--             their content hidden, and every page is read from the quest /
--             gossip API into our own font strings, measured once the font
--             is in (a text that comes out blank is drawn again next frame).
--   pages     detail (an offer), progress (the turn-in check), reward (the
--             turn-in), greeting (an NPC with only quests), gossip
--   buttons   Accept and Complete are ours (no waiting for the typing; our
--             reward choice). Decline, Goodbye, Cancel, Continue and the
--             close button stay Blizzard's, so closing runs untainted.
--   rewards   one row per reward: icon with its quality line, name in its
--             quality colour, type · item level, gear verdict; choices are
--             picked on the reward page, the chosen one outlined
--   fit       the window grows with its page (up to 85% of the screen, then
--             it scrolls with the wheel)

local M = ns:GetModule("Quests")
local Theme, Kit, Skin = ns.Theme, ns.Kit, ns.Skin
local Plain, IsSecret = ns.Compat.Plain, ns.Compat.IsSecret

local WIDTH = { desktop = 440, handheld = 400 }
local PAD_X, THUMB_W = 18, 10            -- content inset; the scroll thumb's lane on the right
local TOP, BOTTOM = Skin.TITLE_H + 14, Skin.FOOTER_H + 10
local MIN_H, MAX_SCREEN = 280, 0.85
local TILE_H, SLOT = 42, 34
local ROW_MIN = 24
local RELAYOUT_TRIES = 10
local FADE_IN = 0.15

local getItemInfo = C_Item.GetItemInfo
local getItemCount = C_Item.GetItemCount

local function preset() return ns.Input:Layout() == "handheld" and "handheld" or "desktop" end

local function has(s)
  if s == nil then return false end
  if IsSecret(s) then return true end
  return s ~= ""
end

-- black colour codes are for parchment: on our dark panel they'd vanish
local function unblack(s)
  if type(s) ~= "string" or IsSecret(s) then return s end
  return (s:gsub("|c[fF][fF]000000", ""))
end

local function safeFormat(fmt, ...)
  if type(fmt) ~= "string" then return nil end
  local ok, s = pcall(string.format, fmt, ...)
  return ok and s or nil
end

local qualityRGB = ns.Kit.QualityRGB

local function sound(key)
  if PlaySound and SOUNDKIT and SOUNDKIT[key] then PlaySound(SOUNDKIT[key]) end
end

-- a Blizzard part we replace: hidden, and kept hidden when Blizzard shows it
local function keepHidden(f)
  if not f or f.shardsHidden then return end
  f.shardsHidden = true
  f:Hide()
  f:HookScript("OnShow", function(s) s:Hide() end)
end

-- the turn-in check's own page
function M:HideProgress() keepHidden(_G.QuestProgressScrollFrame) end

-- a Blizzard footer button (Goodbye, Decline, Cancel, Continue) dressed as
-- ours. The button and its click stay Blizzard's (closing runs untainted);
-- its label is ours: Blizzard's own text is put back in its gold font each
-- time the button is hovered, pressed or enabled, so it is hidden and ours
-- follows what Blizzard writes.
local function footerButton(b, variant)
  if not b then return end
  if not b.shardsLabel then
    local label = Theme:CreateFontString(b, 12, "OVERLAY", nil, "semibold")
    label:SetPoint("CENTER")
    label:SetShadowOffset(0, 0)
    label:SetText(b:GetText() or "")
    b.shardsLabel = label
    local function follow(self) self.shardsLabel:SetText(self:GetText() or "") end
    hooksecurefunc(b, "SetText", follow)
    if b.SetFormattedText then hooksecurefunc(b, "SetFormattedText", follow) end
    local blz = b:GetFontString()
    if blz then
      -- the font it changes to when enabled, disabled or hovered brings its opacity back
      local function unseen() blz:SetAlpha(0) end
      unseen()
      for _, call in ipairs({ "Enable", "Disable", "SetEnabled" }) do hooksecurefunc(b, call, unseen) end
      for _, script in ipairs({ "OnShow", "OnEnter", "OnLeave", "OnMouseDown", "OnMouseUp" }) do b:HookScript(script, unseen) end
    end
    b.text = label -- Kit paints this one
  end
  Skin:Button(b, variant)
end
M.FooterButton = footerButton -- (Rosetta.lua)

--------------------------------------------------------------------------
-- The view: a scrolling page of texts, rows and reward tiles
--------------------------------------------------------------------------

local View = {}
View.__index = View
M.View = View -- (QuestWindowPad.lua)

-- text roles: Kit roles, and the colour each starts in
local TEXT = {
  heading = { role = "heading", color = "heading" },
  body = { role = "body", color = "page" },
  header = { role = "title", size = 12, color = "caption" },
  label = { role = "label", color = "text" },
  muted = { role = "muted", color = "textMuted" },
}

-- opts (another host, such as the map's quest panel): width (the host keeps
-- its own width), fixed (the host keeps its height; the page scrolls in it),
-- padX, top, bottom (insets inside the host)
function M:NewView(host, opts)
  opts = opts or {}
  local v = setmetatable({ host = host, pools = {}, rows = {}, tiles = {}, blocks = {}, rowN = 0, tileN = 0 }, View)
  local width = opts.width or WIDTH[preset()]
  if not opts.width then host:SetWidth(width) end
  local padX = opts.padX or PAD_X
  v.top, v.bottom, v.fixed = opts.top or TOP, opts.bottom or BOTTOM, opts.fixed
  v.contentW = width - padX * 2

  local f = CreateFrame("Frame", nil, host)
  f:SetPoint("TOPLEFT", padX, -v.top)
  f:SetPoint("BOTTOMRIGHT", -(padX - THUMB_W), v.bottom)
  f:SetFrameLevel(host:GetFrameLevel() + 8)
  f:EnableMouse(true) -- nothing of Blizzard's hidden page under it answers the mouse
  v.frame = f
  ns:RegisterCallback("SCALE_CHANGED", v, function() if host:IsShown() then v:Finish() end end)
  ns.Look:Sheet(f, padX - 8, 10, padX - THUMB_W - 8, 6) -- the skin's parchment

  local sf = CreateFrame("ScrollFrame", nil, f)
  sf:SetPoint("TOPLEFT")
  sf:SetPoint("BOTTOMRIGHT", -THUMB_W, 0)
  sf:EnableMouseWheel(true)
  sf:SetScript("OnMouseWheel", function(_, delta) v:ScrollTo((v.scrollY or 0) - delta * 48) end)
  local content = CreateFrame("Frame", nil, sf)
  content:SetSize(v.contentW, 1)
  sf:SetScrollChild(content)
  sf.padScroll = function(y) v:ScrollTo(y) end -- a walked window (ns.Pad:Walk) scrolls through ours
  v.sf, v.content = sf, content

  v.thumb = f:CreateTexture(nil, "OVERLAY")
  v.thumb:SetWidth(3)
  Theme:Paint(v.thumb, function(t) t:SetColorTexture(Theme:Color("selected")) end)
  v.thumb:Hide()

  local ag = f:CreateAnimationGroup()
  local a = ag:CreateAnimation("Alpha")
  a:SetFromAlpha(0)
  a:SetToAlpha(1)
  a:SetDuration(FADE_IN)
  v.fade = ag -- borrows the alpha while it plays; the frame itself stays at 1

  -- addons that watch the window for the mouse (MultiLanguage's translation
  -- on hover) still hear it: our page covers the window, so its enter and
  -- leave are passed on to the window's own scripts
  f:SetScript("OnEnter", function() v:Hover() end)
  f:SetScript("OnUpdate", function()
    if v.hover and not f:IsMouseOver() then
      v.hover = nil
      local fn = host:GetScript("OnLeave")
      if fn then pcall(fn, host) end
    end
  end)

  -- the fonts loaded now, long before the first quest: a font file still
  -- loading when text is set draws nothing
  for kind in pairs(TEXT) do
    local fs = v:AcquireText(kind)
    fs:SetText("Shards")
  end
  v:Begin()
  return v
end

function View:Hover()
  if self.hover then return end
  self.hover = true
  local fn = self.host:GetScript("OnEnter")
  if fn then pcall(fn, self.host) end
end

function View:AcquireText(kind)
  local spec = TEXT[kind] or TEXT.body
  local pool = self.pools[kind]
  if not pool then
    pool = { n = 0 }
    self.pools[kind] = pool
  end
  pool.n = pool.n + 1
  local fs = pool[pool.n]
  if not fs then
    fs = Kit:Text(self.content, spec.role, spec.size)
    fs:SetJustifyV("TOP")
    fs:SetWordWrap(true)
    if fs.SetNonSpaceWrap then fs:SetNonSpaceWrap(true) end
    if kind == "body" and fs.SetSpacing then fs:SetSpacing(3) end
    pool[pool.n] = fs
  end
  Kit:SetTextRole(fs, spec.color)
  fs:SetWidth(self.contentW)
  fs:Show()
  return fs
end

-- a new page: everything handed out before goes back
function View:Begin()
  for _, pool in pairs(self.pools) do
    for i = 1, #pool do pool[i]:Hide() end
    pool.n = 0
  end
  for _, r in ipairs(self.rows) do r:Hide(); r.onClick, r.onEnter, r.data = nil, nil, nil end
  for _, t in ipairs(self.tiles) do t:Hide(); t.data = nil end
  self.rowN, self.tileN = 0, 0
  self.blocks = {}
  self.nav = {}
end

local function textHeight(fs)
  local s = fs:GetText()
  if not has(s) then return 0, false end
  local h = Plain(fs:GetStringHeight())
  if not h or h <= 0 then
    local _, size = fs:GetFont()
    return (Plain(size) or 13) + 4, true -- not drawn yet: a guess, and another try
  end
  return math.ceil(h), false
end

-- draw a text again (a font that came in late draws it now)
local function redraw(fs)
  local s = fs:GetText()
  if s == nil then return end
  fs:SetText("")
  fs:SetText(s)
end

function View:Add(region, gap, measure, reset)
  table.insert(self.blocks, { region = region, gap = gap or 0, measure = measure, reset = reset })
end

function View:Text(kind, text, gap, color)
  if not has(text) then return end
  local fs = self:AcquireText(kind)
  fs:SetText(unblack(text))
  if color then Kit:SetTextRole(fs, color) end
  self:Add(fs, gap, textHeight, redraw)
  return fs
end

--------------------------------------------------------------------------
-- Rows: a quest or a dialogue option (icon, text, a quiet note on the right)
--------------------------------------------------------------------------

local function focusParts(btn)
  btn.hl = btn:CreateTexture(nil, "BACKGROUND")
  btn.hl:SetAllPoints()
  Theme:Paint(btn.hl, function(t) t:SetColorTexture(Theme:Color("rowShade")) end)
  btn.hl:Hide()
end

-- under the mouse
function View:Shade(btn, on) btn.hl:SetShown(on) end

function View:NewRow()
  local v = self
  local r = CreateFrame("Button", nil, self.content)
  r:SetWidth(self.contentW)
  r:RegisterForClicks("LeftButtonUp")
  focusParts(r)
  r.icon = r:CreateTexture(nil, "ARTWORK")
  r.icon:SetSize(16, 16)
  r.icon:SetPoint("TOPLEFT", 4, -4)
  -- a quest's mark: a glyph on an optional soft disc, where the icon goes
  r.disc = r:CreateTexture(nil, "BACKGROUND", nil, 2)
  r.disc:SetTexture([[Interface\AddOns\Shards\Media\Textures\pill]])
  r.disc:SetSize(18, 18)
  r.disc:SetPoint("CENTER", r.icon, "CENTER")
  r.mark = Theme:CreateFontString(r, 14, "OVERLAY", nil, "semibold")
  r.mark:SetPoint("CENTER", r.icon, "CENTER", 0, 0)
  r.mark:SetJustifyH("CENTER")
  r.note = Kit:Text(r, "muted")
  r.note:SetPoint("TOPRIGHT", -8, -6)
  r.note:SetJustifyH("RIGHT")
  r.text = Kit:Text(r, "label", 13)
  -- the first line's letters sit on the mark's centre and the note's line
  r.text:SetPoint("TOPLEFT", 26, -6)
  r.text:SetJustifyV("TOP")
  r.text:SetWordWrap(true)
  r:SetScript("OnEnter", function()
    v:Hover()
    v:Shade(r, true)
    if r.onEnter then ns:SafeCall("Quests:rowEnter", r.onEnter, r) end
  end)
  r:SetScript("OnLeave", function()
    v:Shade(r, false)
    if r.tip then ns.Hint:HideLink(r, r.tip); r.tip = nil end
  end)
  r:SetScript("OnClick", function()
    if r.onClick then ns:SafeCall("Quests:rowClick", r.onClick, r) end
  end)
  return r
end

local function measureRow(r)
  local h, late = textHeight(r.text)
  h = math.max(ROW_MIN, h + 10) -- 6 above the text, 4 below
  r:SetHeight(h)
  return h, late
end

local function redrawRow(r) redraw(r.text) end

-- opts: icon (file / atlas via setIcon) or mark (questMark), text, color, note,
-- noteColor, onClick, onEnter, dim
function View:Row(opts, gap)
  self.rowN = self.rowN + 1
  local r = self.rows[self.rowN]
  if not r then
    r = self:NewRow()
    self.rows[self.rowN] = r
  end
  r.icon:SetTexCoord(0, 1, 0, 1)
  r.icon:SetVertexColor(1, 1, 1)
  r.icon:SetDesaturated(false)
  if opts.setIcon then opts.setIcon(r.icon)
  else r.icon:SetTexture(opts.icon) end
  local m = opts.mark
  r.icon:SetShown(not m and (opts.icon ~= nil or opts.setIcon ~= nil))
  if opts.dim then r.icon:SetDesaturated(true); r.icon:SetVertexColor(0.7, 0.7, 0.7) end
  r.mark:SetShown(m ~= nil)
  r.disc:SetShown(m ~= nil and m.disc == true)
  if m then
    r.mark:SetText(m.glyph)
    r.mark:SetTextColor(Theme:Color(m.color))
    local cr, cg, cb = Theme:Color(m.color)
    r.disc:SetVertexColor(cr, cg, cb, 0.2)
  end
  r.note:SetText(opts.note or "")
  Kit:SetTextRole(r.note, opts.noteColor or "textMuted")
  local noteW = opts.note and ((Plain(r.note:GetStringWidth()) or 0) + 14) or 8
  -- a set width (not a second anchor), so the wrap is measured right away
  r.text:SetWidth(self.contentW - 26 - noteW)
  r.text:SetText(unblack(opts.text or ""))
  Kit:SetTextRole(r.text, opts.color or "text")
  r.onClick, r.onEnter, r.data = opts.onClick, opts.onEnter, opts.data
  r:SetEnabled(opts.onClick ~= nil)
  r.hl:Hide()
  r:Show()
  self:Add(r, gap, measureRow, redrawRow)
  if opts.onClick then table.insert(self.nav, r) end
  return r
end

--------------------------------------------------------------------------
-- Tiles: a reward, a required item or a spell
--------------------------------------------------------------------------

function View:NewTile()
  local v = self
  local t = CreateFrame("Button", nil, self.content)
  t:SetSize(self.contentW, TILE_H)
  t:RegisterForClicks("LeftButtonUp", "RightButtonUp")
  focusParts(t)
  t.slot = Kit:ItemSlot(t, SLOT)
  t.slot:SetPoint("LEFT", 4, 0)
  t.badge = Theme:CreateFontString(t, 11, "OVERLAY", nil, "medium")
  t.badge:SetPoint("RIGHT", -8, 0)
  t.name = Theme:CreateFontString(t, 12, "OVERLAY", nil, "semibold")
  t.name:SetPoint("TOPLEFT", t.slot, "TOPRIGHT", 10, -2)
  t.name:SetPoint("RIGHT", t.badge, "LEFT", -6, 0)
  t.name:SetJustifyH("LEFT")
  t.name:SetWordWrap(false)
  t.sub = Theme:CreateFontString(t, 11, "OVERLAY", nil, "medium")
  t.sub:SetPoint("BOTTOMLEFT", t.slot, "BOTTOMRIGHT", 10, 2)
  t.sub:SetPoint("RIGHT", t.badge, "LEFT", -6, 0)
  t.sub:SetJustifyH("LEFT")
  t.sub:SetWordWrap(false)
  -- the chosen reward: a 1 px outline in the primary colour
  t.outline = Kit.Outline(t, 0, "OVERLAY")
  for _, p in ipairs(t.outline.parts) do
    Theme:Paint(p, function(x) x:SetColorTexture(Theme:Color("primary")) end)
  end
  t.outline:Hide()
  t:SetScript("OnEnter", function()
    v:Hover()
    v:Shade(t, true)
    ns:SafeCall("Quests:tileTip", M.ShowTileTip, M, t)
  end)
  t:SetScript("OnLeave", function()
    v:Shade(t, false)
    if t.tip then ns.Hint:HideLink(t, t.tip); t.tip = nil end
  end)
  t:SetScript("OnClick", function(_, button)
    local d = t.data
    if not d then return end
    if d.link and IsModifiedClick and IsModifiedClick() and HandleModifiedItemClick then
      HandleModifiedItemClick(d.link) -- chat link, try on
      return
    end
    if d.onClick and button == "LeftButton" then ns:SafeCall("Quests:tileClick", d.onClick, t) end
  end)
  return t
end

local function measureTile() return TILE_H, false end
local function redrawTile(t) redraw(t.name); redraw(t.sub) end

-- d: texture, quality, count, name, sub, badge, usable, link, selected, onClick
function View:Tile(d, gap)
  self.tileN = self.tileN + 1
  local t = self.tiles[self.tileN]
  if not t then
    t = self:NewTile()
    self.tiles[self.tileN] = t
  end
  t.data = d
  t.slot:SetItem(d.texture, d.quality, d.count)
  if d.usable == false then
    t.slot.icon:SetVertexColor(Theme:Color("danger"))
  else
    t.slot.icon:SetVertexColor(1, 1, 1)
  end
  t.name:SetText(has(d.name) and d.name or (RETRIEVING_ITEM_INFO or "…"))
  if d.quality and d.quality >= 1 then
    t.name:SetTextColor(ns.Look:Readable(qualityRGB(d.quality)))
  else
    t.name:SetTextColor(Theme:Color("text"))
  end
  t.sub:SetText(d.sub or "")
  t.sub:SetTextColor(Theme:Color("textMuted"))
  t.badge:SetText(d.badge or "")
  t.outline:SetShown(d.selected and true or false)
  t.hl:Hide()
  t:Show()
  self:Add(t, gap, measureTile, redrawTile)
  if d.onClick then table.insert(self.nav, t) end
  return t
end

--------------------------------------------------------------------------
-- Layout, fit and scroll
--------------------------------------------------------------------------

-- every part under the one before; the window fits the page. Returns true
-- when a text had no height yet (its font still loading).
function View:Layout()
  local y, late = 0, false
  for i, b in ipairs(self.blocks) do
    local h, wait = b.measure(b.region)
    if wait then late = true end
    if i > 1 then y = y + b.gap end
    b.region:ClearAllPoints()
    b.region:SetPoint("TOPLEFT", self.content, "TOPLEFT", 0, -y)
    b.region.layoutY, b.region.layoutH = y, h
    y = y + h
  end
  self.contentH = y
  self.content:SetHeight(math.max(1, y))
  self:Fit()
  return late
end

function View:Fit()
  if self.fixed then
    -- a host that keeps its size: the page scrolls inside it
    self.viewH = math.max(0, Plain(self.frame:GetHeight()) or 0)
  else
    local screen = Plain(UIParent:GetHeight()) or 800
    local want = self.top + (self.contentH or 0) + 8 + self.bottom
    local h = math.floor(math.max(MIN_H, math.min(screen * MAX_SCREEN, want)) + 0.5)
    self.host:SetHeight(h)
    self.viewH = h - self.top - self.bottom
  end
  self:ScrollTo(self.scrollY or 0)
end

function View:ScrollTo(y)
  local range = math.max(0, (self.contentH or 0) - (self.viewH or 0))
  y = math.max(0, math.min(range, y or 0))
  self.scrollY = y
  self.sf:SetVerticalScroll(y)
  local thumb = self.thumb
  if range <= 0 then thumb:Hide(); return end
  local track = self.viewH
  local th = math.max(24, track * track / (self.contentH or 1))
  thumb:SetHeight(th)
  thumb:ClearAllPoints()
  thumb:SetPoint("TOPRIGHT", self.frame, "TOPRIGHT", -3, -((track - th) * y / range))
  thumb:Show()
end

-- a row or tile focused by the gamepad comes into view
function View:ScrollToRegion(r)
  local top, h = r.layoutY, r.layoutH
  if not top or not self.viewH then return end
  local y = self.scrollY or 0
  if top < y then self:ScrollTo(top - 6)
  elseif top + h > y + self.viewH then self:ScrollTo(top + h - self.viewH + 6) end
end

-- the page is drawn: laid out now, and once more next frame (more while a
-- text still has no height), so a font that came in late is measured right
function View:Finish(newPage)
  if newPage then self.scrollY = 0 end
  local late = self:Layout()
  if newPage and self.host:IsVisible() then
    self.fade:Stop()
    self.fade:Play()
  end
  self:QueueRelayout(late and 1 or 0)
end

function View:QueueRelayout(tries)
  if self.relayoutQueued then return end
  self.relayoutQueued = true
  C_Timer.After(0, function()
    self.relayoutQueued = nil
    if not self.host:IsShown() then return end
    for _, b in ipairs(self.blocks) do
      if b.reset then b.reset(b.region) end
    end
    local ok, late = ns:SafeCall("Quests:layout", self.Layout, self)
    tries = (tries or 0) + 1
    if ok and late and tries < RELAYOUT_TRIES then self:QueueRelayout(tries) end
  end)
end

--------------------------------------------------------------------------
-- Quest icons (the ! and ? beside a quest)
--------------------------------------------------------------------------

-- Our own marks, drawn as text: a gold "!" for a quest on offer, a gold "?"
-- on a soft disc for one ready to hand in, a grey "?" for one still open.
-- The row's note says it in words too.
local READY_NOTE, OPEN_NOTE = "Ready", "Not done"

-- active: a quest you have; complete: ready to hand in; trivial: grey level
local function questMark(active, complete, trivial)
  if not active then
    return { glyph = "!", color = trivial and "textMuted" or "warning" }
  elseif complete then
    return { glyph = "?", color = "warning", disc = true }
  end
  return { glyph = "?", color = "textMuted" }
end

-- ready to hand in: what the NPC says, or the quest log when it says nothing
local function questDone(questID, flag)
  if flag ~= nil then return flag and true or false end
  if questID and C_QuestLog and C_QuestLog.IsComplete then
    local ok, done = pcall(C_QuestLog.IsComplete, questID)
    if ok then return done and true or false end
  end
  return false
end

local function questNote(active, complete)
  if not active then return nil end
  if complete then return READY_NOTE, "success" end
  return OPEN_NOTE, "textMuted"
end

--------------------------------------------------------------------------
-- Rewards
--------------------------------------------------------------------------

-- one reward or required item from the quest being offered / handed in
local function readEntry(kind, i)
  local lootType = GetQuestItemInfoLootType and Plain(GetQuestItemInfoLootType(kind, i)) or 0
  if lootType == 1 and C_QuestOffer and C_QuestOffer.GetQuestRewardCurrencyInfo then
    local c = C_QuestOffer.GetQuestRewardCurrencyInfo(kind, i)
    if c then
      return { kind = "currency", texture = c.texture, name = c.name, count = Plain(c.totalRewardAmount),
        quality = Plain(c.quality), tipType = kind, index = i, sub = CURRENCY or "Currency" }
    end
  end
  local name, texture, count, quality, usable, itemID = GetQuestItemInfo(kind, i)
  local e = { kind = "item", name = name, texture = texture, count = Plain(count), quality = Plain(quality),
    usable = usable, itemID = itemID, tipType = kind, index = i }
  if e.quality and e.quality < 0 then e.quality = nil end
  local link = GetQuestItemLink and GetQuestItemLink(kind, i)
  if link and not IsSecret(link) then
    e.link = link
    local _, _, q, ilvl, _, itemType, subType, _, equipLoc, _, price = getItemInfo(link)
    e.quality = e.quality or q
    e.price = price
    local parts = {}
    local t = (subType and subType ~= "" and subType) or itemType
    if t then parts[#parts + 1] = t end
    if equipLoc and equipLoc ~= "" and equipLoc ~= "INVTYPE_BAG" and ilvl then parts[#parts + 1] = "ilvl " .. ilvl end
    e.sub = table.concat(parts, " · ")
  end
  return e
end

local function knownSpell(id)
  local ok, known = pcall(C_SpellBook.IsSpellInSpellBook, id)
  return ok and known
end

function M:ReadRewards(page)
  local questID = GetQuestID and Plain(GetQuestID())
  if page == "detail" and questID and C_QuestLog and C_QuestLog.ShouldShowQuestRewards
    and not C_QuestLog.ShouldShowQuestRewards(questID) then
    return nil
  end
  local r = { choices = {}, items = {}, spells = {} }
  for i = 1, Plain(GetNumQuestChoices()) or 0 do r.choices[#r.choices + 1] = readEntry("choice", i) end
  for i = 1, Plain(GetNumQuestRewards()) or 0 do r.items[#r.items + 1] = readEntry("reward", i) end

  -- currencies
  local list = questID and C_QuestInfoSystem and C_QuestInfoSystem.GetQuestRewardCurrencies
    and C_QuestInfoSystem.GetQuestRewardCurrencies(questID)
  if type(list) == "table" then
    for i, c in ipairs(list) do
      r.items[#r.items + 1] = { kind = "currency", texture = c.texture, name = c.name, quality = Plain(c.quality),
        count = Plain(c.totalRewardAmount), tipType = "reward", index = i, sub = CURRENCY or "Currency" }
    end
  end

  -- spells you learn (not the ones you know)
  local ids = questID and C_QuestInfoSystem and C_QuestInfoSystem.GetQuestRewardSpells
    and C_QuestInfoSystem.GetQuestRewardSpells(questID)
  if type(ids) == "table" then
    for _, id in ipairs(ids) do
      local info = id and id > 0 and C_QuestInfoSystem.GetQuestRewardSpellInfo
        and C_QuestInfoSystem.GetQuestRewardSpellInfo(questID, id)
      if info and info.texture and not info.isBoostSpell and not info.garrFollowerID and not knownSpell(id) then
        r.spells[#r.spells + 1] = { kind = "spell", texture = info.texture, name = info.name, spellID = id,
          sub = info.isTradeskill and (TRADE_SKILLS or "Profession") or (SPELLS or "Spell") }
      end
    end
  end

  r.money = Plain(GetRewardMoney and GetRewardMoney()) or 0
  r.xp = Plain(GetRewardXP and GetRewardXP()) or 0
  r.honor = Plain(GetRewardHonor and GetRewardHonor()) or 0
  r.title = GetRewardTitle and GetRewardTitle() or nil
  if GetRewardSkillPoints then
    local skillName, _, points = GetRewardSkillPoints()
    if Plain(points) and Plain(points) > 0 then r.skill = { name = skillName, points = Plain(points) } end
  end
  if #r.choices + #r.items + #r.spells == 0 and r.money <= 0 and r.xp <= 0 and r.honor <= 0
    and not has(r.title) and not r.skill then
    return nil
  end
  return r
end

-- gear verdict (Better, Worse...) for an item reward
local function gearBadge(e)
  if not e.link or not ns.Gear then return nil end
  local v = ns.Gear:Evaluate(e.link)
  return v and ns.Gear:Badge(v) or nil
end

local function bigNumber(n)
  return BreakUpLargeNumbers and BreakUpLargeNumbers(n) or tostring(n)
end

function M:BuildRewards(v, page)
  local r = self:ReadRewards(page)
  if not r then return end
  v:Text("header", QUEST_REWARDS or "Rewards", 20)

  if #r.choices > 0 then
    local label
    if #r.choices == 1 then label = REWARD_ITEMS_ONLY or "You will receive:"
    elseif page == "reward" then label = REWARD_CHOOSE or "Choose your reward:"
    else label = REWARD_CHOICES or "You will be able to choose one of these rewards:" end
    v:Text("label", label, 6, "textSecondary")
    -- the choice that sells for most
    local best, bestPrice = nil, 0
    for _, e in ipairs(r.choices) do
      local price = (e.price or 0) * (e.count or 1)
      if price > bestPrice then best, bestPrice = e, price end
    end
    if #r.choices < 2 then best = nil end
    for i, e in ipairs(r.choices) do
      e.badge = gearBadge(e)
      if not e.badge and e == best then e.badge = Kit:InlineIcon("coin", 12, "coinGold") end
      if e.usable == false then
        e.sub = Theme:Escape("danger") .. (ITEM_UNUSABLE or "Can't use") .. "|r"
          .. (has(e.sub) and (" · " .. e.sub) or "")
      end
      if page == "reward" and #r.choices > 1 then
        e.selected = self.choice == e.index
        e.onClick = function()
          self.choice = e.index
          sound("IG_QUEST_LIST_SELECT")
          self:RenderQuest()
        end
      end
      v:Tile(e, i == 1 and 6 or 2)
    end
  end

  if #r.spells > 0 then
    v:Text("label", REWARD_SPELL or "You will learn:", 12, "textSecondary")
    for i, e in ipairs(r.spells) do v:Tile(e, i == 1 and 6 or 2) end
  end

  if has(r.title) then
    v:Text("label", REWARD_TITLE or "You will receive the title:", 12, "textSecondary")
    v:Text("label", r.title, 4)
  end

  local also = #r.items > 0 or r.money > 0 or r.xp > 0 or r.honor > 0 or r.skill
  if also then
    local label = (#r.choices > 0 or #r.spells > 0 or has(r.title)) and (REWARD_ITEMS or "You will also receive:")
      or (REWARD_ITEMS_ONLY or "You will receive:")
    v:Text("label", label, 12, "textSecondary")
    local parts = {}
    if r.money > 0 then parts[#parts + 1] = Kit:Money(r.money, 12, true) end
    if r.xp > 0 then parts[#parts + 1] = bigNumber(r.xp) .. " " .. (XP or "XP") end
    if r.honor > 0 then parts[#parts + 1] = bigNumber(r.honor) .. " " .. (HONOR or "Honor") end
    if r.skill then parts[#parts + 1] = r.skill.points .. " " .. (r.skill.name or (SKILL or "Skill")) end
    local line = #parts > 0 and v:Text("label", table.concat(parts, "     "), 6) or nil
    for i, e in ipairs(r.items) do
      e.badge = gearBadge(e)
      v:Tile(e, (i == 1 and not line) and 6 or (i == 1 and 8 or 2))
    end
  end
end

-- a tile's tooltip: the Shards item tooltip for a link, Blizzard's for the rest
M.GearBadge = function(e) return gearBadge(e) end
M.BigNumber = function(n) return bigNumber(n) end

function M:TipOwner(t) GameTooltip:SetOwner(t, "ANCHOR_RIGHT") end

function M:ShowTileTip(t)
  local d = t.data
  if not d then return end
  if d.link then
    t.tip = ns.Hint:ShowLink(t, d.link)
    if t.tip then return end
  end
  self:TipOwner(t)
  local ok
  if d.tip then
    -- the host's own (a quest log reward: SetQuestLogItem...)
    ok = pcall(d.tip, GameTooltip)
  elseif d.kind == "spell" and d.spellID then
    ok = pcall(GameTooltip.SetSpellByID, GameTooltip, d.spellID)
  elseif d.kind == "currency" and d.tipType and GameTooltip.SetQuestCurrency then
    ok = pcall(GameTooltip.SetQuestCurrency, GameTooltip, d.tipType, d.index)
  elseif d.tipType and GameTooltip.SetQuestItem then
    ok = pcall(GameTooltip.SetQuestItem, GameTooltip, d.tipType, d.index)
  end
  if ok then
    GameTooltip:Show()
    t.tip = "blizzard"
  else
    GameTooltip:Hide()
  end
end

--------------------------------------------------------------------------
-- Quest pages
--------------------------------------------------------------------------

local PANELS = {
  { panel = "QuestFrameDetailPanel", page = "detail" },
  { panel = "QuestFrameProgressPanel", page = "progress" },
  { panel = "QuestFrameRewardPanel", page = "reward" },
  { panel = "QuestFrameGreetingPanel", page = "greeting" },
}

-- the page Blizzard is on (it decides: offers it closes at once, such as a
-- quest started from an item it sends to the tracker, never show one)
function M:QuestPage()
  for _, p in ipairs(PANELS) do
    local f = _G[p.panel]
    if f and f:IsShown() then return p.page end
  end
end

function M:BuildDetail(v)
  v:Text("heading", GetTitleText())
  local tags = {}
  local group = GetSuggestedGroupSize and Plain(GetSuggestedGroupSize())
  if group and group > 1 then
    tags[#tags + 1] = safeFormat(QUEST_SUGGESTED_GROUP_NUM, group) or ("Group of " .. group)
  end
  if QuestFlagsPVP and QuestFlagsPVP() then tags[#tags + 1] = PVP or "PvP" end
  if #tags > 0 then v:Text("muted", table.concat(tags, " · "), 4, "warning") end
  v:Text("body", GetQuestText(), 10)
  local objectives = GetObjectiveText and GetObjectiveText()
  if has(objectives) then
    v:Text("header", QUEST_OBJECTIVES or "Objectives", 18)
    v:Text("body", objectives, 6)
  end
  -- a spell to learn as the objective
  if GetCriteriaSpell then
    local spellID, name, texture = GetCriteriaSpell()
    if spellID then
      v:Text("label", LEARN_SPELL_OBJECTIVE or "Learn:", 10, "textSecondary")
      v:Tile({ kind = "spell", spellID = spellID, name = name, texture = texture, sub = SPELLS or "Spell" }, 6)
    end
  end
  self:BuildRewards(v, "detail")
end

function M:BuildProgress(v)
  v:Text("heading", GetTitleText())
  v:Text("body", GetProgressText(), 10)
  local money = Plain(GetQuestMoneyToGet and GetQuestMoneyToGet()) or 0
  local items = {}
  local hideItems = C_QuestOffer and C_QuestOffer.GetHideRequiredItems and C_QuestOffer.GetHideRequiredItems()
  if not hideItems then
    for i = 1, Plain(GetNumQuestItems()) or 0 do
      if not IsQuestItemHidden or Plain(IsQuestItemHidden(i)) == 0 or IsQuestItemHidden(i) == false then
        local name, texture, need, _, _, itemID = GetQuestItemInfo("required", i)
        need = Plain(need) or 1
        local e = { kind = "item", name = name, texture = texture, count = need, tipType = "required", index = i }
        local link = GetQuestItemLink and GetQuestItemLink("required", i)
        if link and not IsSecret(link) then
          e.link = link
          e.quality = select(3, getItemInfo(link))
        end
        local have = itemID and getItemCount and Plain(getItemCount(itemID))
        if have then
          local key = have >= need and "textMuted" or "danger"
          e.sub = Theme:Escape(key) .. math.min(have, need) .. " / " .. need .. "|r"
        end
        items[#items + 1] = e
      end
    end
  end
  for i = 1, Plain(GetNumQuestCurrencies and GetNumQuestCurrencies()) or 0 do
    local c = C_QuestOffer and C_QuestOffer.GetQuestRequiredCurrencyInfo and C_QuestOffer.GetQuestRequiredCurrencyInfo(i)
    if c then
      items[#items + 1] = { kind = "currency", name = c.name, texture = c.texture, quality = Plain(c.quality),
        count = Plain(c.requiredAmount), tipType = "required", index = i, sub = CURRENCY or "Currency" }
    end
  end
  if #items == 0 and money <= 0 then return end
  v:Text("header", TURN_IN_ITEMS or "Required items", 20)
  if money > 0 then
    local short = money > (Plain(GetMoney()) or 0)
    v:Text("label", (REQUIRED_MONEY or "Required money:") .. "  " .. Kit:Money(money, 12, true), 6,
      short and "danger" or nil)
  end
  for i, e in ipairs(items) do v:Tile(e, i == 1 and 6 or 2) end
end

function M:BuildReward(v)
  v:Text("heading", GetTitleText())
  v:Text("body", GetRewardText(), 10)
  self:BuildRewards(v, "reward")
end

-- an NPC with quests and nothing else to say (the quest "greeting")
function M:BuildGreeting(v)
  v:Text("body", GetGreetingText())
  local active = Plain(GetNumActiveQuests()) or 0
  if active > 0 then
    v:Text("header", CURRENT_QUESTS or "Current quests", 18)
    for i = 1, active do
      local title, isComplete = GetActiveTitle(i)
      local done = questDone(GetActiveQuestID and GetActiveQuestID(i), isComplete)
      local trivial = IsActiveQuestTrivial and IsActiveQuestTrivial(i)
      local note, noteColor = questNote(true, done)
      v:Row({ text = title, mark = questMark(true, done, trivial), note = note, noteColor = noteColor,
        color = trivial and "textMuted" or (done and "text" or "textSecondary"),
        onClick = function() sound("IG_QUEST_LIST_SELECT"); SelectActiveQuest(i) end }, i == 1 and 6 or 2)
    end
  end
  local available = Plain(GetNumAvailableQuests()) or 0
  if available > 0 then
    v:Text("header", AVAILABLE_QUESTS or "Available quests", 18)
    for i = 1, available do
      local isTrivial = GetAvailableQuestInfo and GetAvailableQuestInfo(i)
      v:Row({ text = GetAvailableTitle(i), mark = questMark(false, false, isTrivial),
        color = isTrivial and "textMuted" or "text",
        onClick = function() sound("IG_QUEST_LIST_SELECT"); SelectAvailableQuest(i) end }, i == 1 and 6 or 2)
    end
  end
end

function M:ShowFooter(page)
  self.acceptBtn:SetShown(page == "detail")
  self.completeBtn:SetShown(page == "reward")
end

function M:RenderQuest(newPage)
  local v = self.questView
  if not v then return end
  local page = self:QuestPage()
  self:ShowFooter(page)
  if not page then return end
  if page ~= self.questPage then newPage = true end
  self.questPage = page
  v:Begin()
  if page == "detail" then self:BuildDetail(v)
  elseif page == "progress" then self:BuildProgress(v)
  elseif page == "reward" then self:BuildReward(v)
  else self:BuildGreeting(v) end
  self:UpdateCompleteButton()
  v:Finish(newPage)
end

-- item data arrives, the quest log changes...: the page again, same scroll
function M:QueueQuestRender()
  if self.questRenderQueued then return end
  self.questRenderQueued = true
  C_Timer.After(0, function()
    M.questRenderQueued = nil
    local q = _G.QuestFrame
    if q and q:IsShown() then ns:SafeCall("Quests:render", M.RenderQuest, M) end
  end)
end

--------------------------------------------------------------------------
-- Accept and Complete
--------------------------------------------------------------------------

-- our buttons run Blizzard's own button code: PvP question, auto-accepted
-- quests, the "costs money" popup and the reward choice all stay its own
function M:Accept()
  if QuestDetailAcceptButton_OnClick then
    QuestDetailAcceptButton_OnClick()
  elseif QuestFlagsPVP and QuestFlagsPVP() and StaticPopup_Show then
    if ns.Popup:PadUI() then
      -- with a pad: our question (Blizzard's popup from our code taints its navigation)
      ns.Popup:Ask({ text = CONFIRM_ACCEPT_PVP_QUEST or "Accepting this quest flags you for PvP. Accept?",
        acceptText = ACCEPT or "Accept", accept = function() AcceptQuest() end })
    else
      StaticPopup_Show("CONFIRM_ACCEPT_PVP_QUEST")
    end
  else
    AcceptQuest()
  end
end

function M:UpdateCompleteButton()
  local b = self.completeBtn
  if not b then return end
  local n = Plain(GetNumQuestChoices()) or 0
  b:SetEnabled(n <= 1 or (self.choice or 0) > 0)
end

-- the chosen reward goes where Blizzard's own Complete button reads it; a
-- quest that costs money gets Blizzard's popup
function M:Complete()
  local n = Plain(GetNumQuestChoices()) or 0
  local choice = n == 1 and 1 or (self.choice or 0)
  if n > 1 and choice == 0 then return end
  self:HandIn(choice)
end

function M:HandIn(choice)
  if QuestRewardCompleteButton_OnClick and QuestInfoFrame then
    QuestInfoFrame.itemChoice = choice
    QuestRewardCompleteButton_OnClick()
  else
    GetQuestReward(choice)
  end
end

-- a reward ready to hand in: chosen, or nothing to choose
function M:RewardReady()
  local n = Plain(GetNumQuestChoices()) or 0
  return n <= 1 or (self.choice or 0) > 0
end

--------------------------------------------------------------------------
-- The quest window
--------------------------------------------------------------------------

function M:BuildQuestWindow()
  local q = _G.QuestFrame
  if not q then return end
  Skin:Window(q)
  Skin:InRow(q, "npc") -- docs/WINDOWS.md
  -- Blizzard's pages stay (they hold the buttons and run its logic); what
  -- they show is ours
  for _, p in ipairs(PANELS) do Skin:Strip(_G[p.panel]) end
  for _, name in ipairs({ "QuestDetailScrollFrame", "QuestRewardScrollFrame", "QuestGreetingScrollFrame" }) do
    keepHidden(_G[name])
  end
  self:HideProgress()
  keepHidden(_G.QuestFrameAcceptButton)
  keepHidden(_G.QuestFrameCompleteQuestButton)
  keepHidden(q.FriendshipStatusBar)
  keepHidden(q.AccountCompletedNotice)
  -- the greeting's quest buttons hang off the panel itself, not its scroll
  -- frame: Blizzard makes them as it lists the quests, so each is caught then
  local greeting = _G.QuestFrameGreetingPanel
  if greeting then
    local function hideTitleButtons()
      local pool = greeting.titleButtonPool
      if pool and pool.EnumerateActive then
        for b in pool:EnumerateActive() do keepHidden(b); b:Hide() end
      end
      for _, name in ipairs({ "GreetingText", "CurrentQuestsText", "AvailableQuestsText",
        "QuestGreetingFrameHorizontalBreak" }) do
        if _G[name] then _G[name]:Hide() end
      end
    end
    greeting:HookScript("OnShow", function() ns:SafeCall("Quests:greetingHide", hideTitleButtons) end)
    if _G.QuestFrameGreetingPanel_OnShow then
      hooksecurefunc("QuestFrameGreetingPanel_OnShow", function() ns:SafeCall("Quests:greetingHide", hideTitleButtons) end)
    end
  end
  -- the NPC's model beside the window (a few quests)
  if _G.QuestModelScene then
    Skin:Window(_G.QuestModelScene, { titleHeight = 0 })
    if _G.QuestModelScene.ModelTextFrame then Skin:Strip(_G.QuestModelScene.ModelTextFrame) end
  end

  -- footer: the main action rightmost, the way out left of it; each page
  -- shows only its own pair, so they share the same spots
  self.acceptBtn = Kit:Button(q, ACCEPT or "Accept", "primary", function()
    ns:SafeCall("Quests:accept", self.Accept, self)
  end)
  self.completeBtn = Kit:Button(q, COMPLETE_QUEST or "Complete quest", "primary", function()
    ns:SafeCall("Quests:complete", self.Complete, self)
  end)
  for _, b in ipairs({ self.acceptBtn, self.completeBtn }) do
    b:SetFrameLevel(q:GetFrameLevel() + 12)
    b:Hide()
  end
  footerButton(_G.QuestFrameCompleteButton, "primary")
  -- by name: a list of globals stops at the first one missing (ipairs)
  for _, name in ipairs({ "QuestFrameDeclineButton", "QuestFrameGoodbyeButton", "QuestFrameGreetingGoodbyeButton" }) do
    footerButton(_G[name], "secondary")
  end
  Skin:Footer(q, { self.acceptBtn, _G.QuestFrameDeclineButton })
  Skin:Footer(q, { _G.QuestFrameCompleteButton, _G.QuestFrameGoodbyeButton })
  Skin:Footer(q, { self.completeBtn }) -- the turn-in page's way out is the close button
  Skin:Footer(q, { _G.QuestFrameGreetingGoodbyeButton })

  self.questView = self:NewView(q, { bottom = self.bottom })
  local v = self.questView

  -- each page as Blizzard opens it (after its own OnShow: the API is ready)
  for _, p in ipairs(PANELS) do
    local f = _G[p.panel]
    if f then
      f:HookScript("OnShow", function()
        if p.page == "reward" then
          -- a new turn-in: one choice is chosen already, several wait for you
          self.choice = (Plain(GetNumQuestChoices()) or 0) == 1 and 1 or 0
        end
        self.questPage = nil -- a new page, even the same kind again
        ns:SafeCall("Quests:render", self.RenderQuest, self, true)
      end)
    end
  end
  q:HookScript("OnShow", function()
    ns:SafeCall("Quests:render", self.RenderQuest, self)
    v.fade:Stop()
    v.fade:Play()
  end)
  q:HookScript("OnHide", function()
    self.questPage = nil
    self.acceptBtn:Hide()
    self.completeBtn:Hide()
  end)
  return true
end

--------------------------------------------------------------------------
-- NPC dialogue (gossip)
--------------------------------------------------------------------------

local function optionText(o)
  local name = o.name or ""
  local flags = Enum and Enum.GossipOptionRecFlags
  if flags and type(o.flags) == "number" and bit and bit.band and GOSSIP_OPTION_PREPEND then
    local pre = {}
    if flags.QuestLabelPrepend and bit.band(o.flags, flags.QuestLabelPrepend) ~= 0 and QUEST_PREPEND then
      pre[#pre + 1] = QUEST_PREPEND
    end
    if flags.PlayMovieLabelPrepend and bit.band(o.flags, flags.PlayMovieLabelPrepend) ~= 0 and PLAY_MOVIE_PREPEND then
      pre[#pre + 1] = PLAY_MOVIE_PREPEND
    end
    if #pre > 0 then name = safeFormat(GOSSIP_OPTION_PREPEND, table.concat(pre, " "), name) or name end
  end
  return name
end

local function optionUnavailable(o)
  local st = Enum and Enum.GossipOptionStatus
  return st and o.status ~= nil and o.status ~= st.Available
end

function M:BuildGossip(v)
  local G = C_GossipInfo
  v:Text("body", G.GetText and G.GetText())
  local first = true
  local function gap()
    local g = first and 14 or 2
    first = false
    return g
  end
  local function groupBreak() if not first then first = true end end

  for _, q in ipairs(G.GetAvailableQuests and G.GetAvailableQuests() or {}) do
    local trivial = q.isTrivial or q.isIgnored
    v:Row({ text = q.title, mark = questMark(false, false, trivial),
      color = trivial and "textMuted" or "text",
      note = (Plain(q.questLevel) or 0) > 0 and tostring(q.questLevel) or nil,
      onClick = function() sound("IG_QUEST_LIST_SELECT"); G.SelectAvailableQuest(q.questID) end }, gap())
  end
  groupBreak()
  for _, q in ipairs(G.GetActiveQuests and G.GetActiveQuests() or {}) do
    local done = questDone(q.questID, q.isComplete)
    local note, noteColor = questNote(true, done)
    v:Row({ text = q.title, mark = questMark(true, done, q.isTrivial), note = note, noteColor = noteColor,
      color = q.isTrivial and "textMuted" or (done and "text" or "textSecondary"),
      onClick = function() sound("IG_QUEST_LIST_SELECT"); G.SelectActiveQuest(q.questID) end }, gap())
  end
  groupBreak()
  local options = G.GetOptions and G.GetOptions() or {}
  table.sort(options, function(a, b) return (a.orderIndex or 0) < (b.orderIndex or 0) end)
  for _, o in ipairs(options) do
    local text = optionText(o)
    local off = optionUnavailable(o)
    if off and has(o.failureDescription) then
      text = text .. "\n" .. Theme:Escape("textMuted") .. o.failureDescription .. "|r"
    end
    v:Row({ icon = o.overrideIconID or o.icon, text = text, color = off and "textMuted" or "text",
      onEnter = o.spellID and function(r)
        GameTooltip:SetOwner(r, "ANCHOR_RIGHT")
        if pcall(GameTooltip.SetSpellByID, GameTooltip, o.spellID) then GameTooltip:Show(); r.tip = "blizzard" end
      end or nil,
      onClick = function()
        if G.SelectOptionByIndex and o.orderIndex then G.SelectOptionByIndex(o.orderIndex)
        elseif o.gossipOptionID then G.SelectOption(o.gossipOptionID) end
      end }, gap())
  end
end

-- newPage (top, fade in) for a new NPC or new words; the same dialogue
-- redrawn (quest log changed) keeps its place
function M:RenderGossip(newPage)
  local v = self.gossipView
  local g = _G.GossipFrame
  if not v or not g or not g:IsShown() or not C_GossipInfo then return end
  local text = C_GossipInfo.GetText and C_GossipInfo.GetText()
  if type(text) == "string" and not IsSecret(text) then
    if text ~= self.gossipText then newPage = true end
    self.gossipText = text
  end
  v:Begin()
  self:BuildGossip(v)
  v:Finish(newPage)
end

function M:BuildGossipWindow()
  local g = _G.GossipFrame
  if not g or not g.GreetingPanel then return end
  Skin:Window(g)
  Skin:InRow(g, "npc")
  local gp = g.GreetingPanel
  Skin:Strip(gp)
  keepHidden(gp.ScrollBox)
  keepHidden(gp.ScrollBar)
  keepHidden(g.FriendshipStatusBar)
  footerButton(gp.GoodbyeButton, "secondary")
  Skin:Footer(g, { gp.GoodbyeButton })

  self.gossipView = self:NewView(g, { bottom = self.bottom })
  -- Blizzard updates the dialogue on open, on new options and when the
  -- quest log changes: ours follows each
  if g.Update then
    hooksecurefunc(g, "Update", function() ns:SafeCall("Quests:gossip", M.RenderGossip, M) end)
  end
  g:HookScript("OnShow", function() ns:SafeCall("Quests:gossip", M.RenderGossip, M, true) end)
  g:HookScript("OnHide", function() self.gossipText = nil end)
  return true
end

-- the theme changed: both pages again in its colours and fonts
function M:RenderAll()
  local q = _G.QuestFrame
  if self.questView and q and q:IsShown() then self:RenderQuest() end
  if self.gossipView then self:RenderGossip() end
end
