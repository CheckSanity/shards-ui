local ns = Shards -- the core's namespace (this file is part of a load-on-demand pack)

-- Mailbox on the kit. Tabs sit under the title ("Mailbox"), like the merchant.
--
-- Inbox: our own scrolling list of every letter in place of Blizzard's
-- 7 per page. Each row previews the letter without opening it (opening marks
-- it read): sender, subject, days left (amber under 3 days, red under 1),
-- money, cash on delivery and the attached items as small icons with counts.
-- Unread letters are bright with a white bar on the left; the open letter is
-- highlighted. Hover: every attachment by name. Click reads (Blizzard's own
-- letter window, beside ours); Shift-click takes everything from that letter.
-- Footer: how many letters and how much money waits, and Take all.
--
-- "Take all" is ours (Blizzard's Open All is hidden: it asks faster than the
-- server answers, "Internal mail database error"): money and items from each
-- letter, one request at a time, the next only once the letter has changed;
-- backs off on that error, stops when bags are full. Letters with cash on
-- delivery (COD) are never taken.
--
-- Send: fields on a left label column, the message in a recessed box with a
-- placeholder, attachment slots on a fixed grid, money with Send / COD, and
-- your money beside Send in the footer.

local Theme, Kit, Skin = ns.Theme, ns.Kit, ns.Skin
local Plain = ns.Compat.Plain

-- The module: on = this mailbox (off needs a reload: the skin's hooks can't
-- be taken back). The skin registers in OnEnable, at the end of this file.
local Mail = ns:NewModule("Mail", {
  settings = {
    { section = "Take all", pad = "follow" },
    { key = "takeItems", type = "toggle", label = "Take items too",
      desc = "Off: Take all collects only the money and leaves the items in their letters (Shift-click on a letter still takes everything). Letters with cash on delivery are never taken.",
      default = true },
  },
})

local SIZE = {
  desktop = { 400, 560 },
  handheld = { 400, 560 },
}

local ROW_H, GAP = 60, 4
local TOP = Skin.TITLE_H + 30 -- under the tab row
local LABEL_W = 60            -- the send page's label column
local ATTACH_ROW = 7          -- send slots per row (Blizzard's own count)

local function num(v) return Plain(v) or 0 end

local qualityRGB = ns.Kit.QualityRGB

-- a letter's header as a table (nil when the index is gone)
local function letter(i)
  local packageIcon, stationeryIcon, sender, subject, money, cod, daysLeft, itemCount, wasRead, wasReturned,
    _, canReply, isGM = GetInboxHeaderInfo(i)
  if not sender and not subject then return nil end
  return {
    icon = packageIcon or stationeryIcon,
    sender = sender or UNKNOWN or "Unknown",
    subject = subject or "",
    money = num(money),
    cod = num(cod),
    days = Plain(daysLeft),
    items = num(itemCount),
    read = wasRead and true or false,
    returned = wasReturned and true or false,
    canReply = canReply,
    gm = isGM,
  }
end

-- attachments: { {name, texture, count, quality}, ... }
local function attachments(i)
  local list = {}
  for j = 1, (ATTACHMENTS_MAX_RECEIVE or 16) do
    local name, _, texture, count, quality = GetInboxItem(i, j)
    if name or texture then
      table.insert(list, { j = j, name = name, texture = texture, count = num(count), quality = Plain(quality) })
    end
  end
  return list
end

-- "29 d" / "5 h", and the colour it wants
local function expiry(days)
  if not days then return "", "textMuted" end
  if days < 1 then return math.max(1, math.floor(days * 24)) .. " h", "danger" end
  return math.floor(days) .. " d", days < 3 and "warning" or "textMuted"
end

local function icon(tex, size)
  return "|T" .. tostring(tex) .. ":" .. size .. ":" .. size .. ":0:0:64:64:5:59:5:59|t"
end

-- for the gamepad's pages (MailPad.lua)
Mail.Letter, Mail.Attachments, Mail.Expiry, Mail.TOP = letter, attachments, expiry, TOP

--------------------------------------------------------------------------
-- Take all (the footer button), and the Shift-click take of one letter
--------------------------------------------------------------------------

local Take = { running = false }
Mail.Take = Take

-- The server handles one take at a time: a new one before it answered the
-- last gets "Internal mail database error". So: one request, then wait until
-- the letter actually changed (polled), a short gap, the next one. On that
-- error: back off and try the same again; give up on a letter after a few tries.
local TAKE_GAP, POLL, TIMEOUT, BACKOFF, TRIES = 0.35, 0.15, 3, 1.5, 4

-- the next thing to take: money first, then items, last letter first
function Take:Find()
  local n = num(GetInboxNumItems())
  local first, last = 1, n
  -- one letter, and the letters moved: it is gone, its place is another's now
  if self.only and n ~= self.count then return nil end
  if self.only then first, last = self.only, math.min(self.only, n) end
  for i = last, first, -1 do
    local _, _, _, _, money, cod, _, hasItem = GetInboxHeaderInfo(i)
    if num(cod) == 0 and not (self.skip and self.skip[i]) then
      if num(money) > 0 then return i, nil end
      -- items: always for one letter (Shift-click), for Take all by setting
      if hasItem and (self.only or Mail.db.takeItems ~= false) then
        for j = 1, (ATTACHMENTS_MAX_RECEIVE or 16) do
          if GetInboxItem(i, j) then return i, j end
        end
      end
    end
  end
end

-- what the target looks like now; it changes once the server has answered
local function state(i, j)
  local _, _, sender, subject, money, _, _, itemCount = GetInboxHeaderInfo(i)
  local item = j and GetInboxItem(i, j)
  return table.concat({ num(GetInboxNumItems()), tostring(sender), tostring(subject), num(money),
    num(itemCount), tostring(item) }, "|")
end

function Take:Schedule(delay)
  self.token = (self.token or 0) + 1
  local token = self.token
  C_Timer.After(delay, function() if Take.token == token then ns:SafeCall("Mail:take", Take.Step, Take) end end)
end

function Take:Step()
  if not self.running then return end
  if not (_G.InboxFrame and _G.InboxFrame:IsVisible()) then return self:Stop() end
  local p = self.pending
  if p then
    -- no answer yet: keep waiting (up to TIMEOUT, then try it again)
    if state(p.i, p.j) == p.state and GetTime() - p.t < TIMEOUT then return self:Schedule(POLL) end
    self.pending = nil
    if state(p.i, p.j) ~= p.state then self.tries = 0 end
    return self:Schedule(TAKE_GAP)
  end
  local i, j = self:Find()
  if not i then return self:Stop() end
  local key = i .. ":" .. tostring(j)
  if key == self.lastKey then self.tries = (self.tries or 0) + 1 else self.tries = 0 end
  self.lastKey = key
  if self.tries >= TRIES then
    -- this one won't come out: leave it and go on with the rest
    self.skip = self.skip or {}
    self.skip[i] = true
    self.tries = 0
    return self:Schedule(TAKE_GAP)
  end
  self.pending = { i = i, j = j, state = state(i, j), t = GetTime() }
  if j then TakeInboxItem(i, j) else TakeInboxMoney(i) end
  self:Schedule(POLL)
end

function Take:Stop()
  self.running = false
  self.pending = nil
  self.only = nil
  self.skip = nil
  self.lastKey = nil
  self.token = (self.token or 0) + 1
  if self.button then self.button:SetLabel("Take all", true) end
end

function Take:Start(only)
  if self.running then return self:Stop() end
  self.running = true
  self.only = only
  self.count = num(GetInboxNumItems())
  if self.button and not only then self.button:SetLabel("Stop", true) end
  self:Step()
end

function Take:Listen()
  if self.listening then return end
  self.listening = true
  local ev = CreateFrame("Frame")
  ev:RegisterEvent("MAIL_CLOSED")
  ev:RegisterEvent("UI_ERROR_MESSAGE")
  ev:SetScript("OnEvent", function(_, event, a, b)
    if event == "MAIL_CLOSED" then return Take:Stop() end
    if not Take.running then return end
    local message = type(b) == "string" and b or a
    if message == ERR_INV_FULL or message == ERR_ITEM_MAX_COUNT then
      -- bags full: stop rather than loop
      Take:Stop()
      ns:Print("Mail: bags are full.")
    elseif message == ERR_MAIL_DATABASE_ERROR then
      -- the server was busy: wait, then the same take again
      Take.pending = nil
      Take:Schedule(BACKOFF)
    end
  end)
end


--------------------------------------------------------------------------
-- Inbox list
--------------------------------------------------------------------------

local I = {}
Mail.Inbox = I

function I:Row(parent)
  local b = CreateFrame("Button", nil, parent)
  b:SetHeight(ROW_H)
  b:RegisterForClicks("LeftButtonUp", "RightButtonUp")
  b.bg = b:CreateTexture(nil, "BACKGROUND")
  b.bg:SetAllPoints()
  -- unread: a white bar on the left edge
  b.bar = b:CreateTexture(nil, "ARTWORK")
  b.bar:SetPoint("TOPLEFT")
  b.bar:SetPoint("BOTTOMLEFT")
  b.bar:SetWidth(2)
  b.slot = Kit:ItemSlot(b, 40)
  b.slot:SetPoint("LEFT", 10, 0)
  b.days = Theme:CreateFontString(b, 11, "OVERLAY", nil, "medium")
  b.days:SetPoint("TOPRIGHT", -10, -9)
  b.days:SetJustifyH("RIGHT")
  b.sender = Theme:CreateFontString(b, 12, "OVERLAY", nil, "semibold")
  b.sender:SetPoint("RIGHT", b.days, "LEFT", -8, 0)
  b.sender:SetJustifyH("LEFT")
  b.sender:SetWordWrap(false)
  b.subject = Theme:CreateFontString(b, 12, "OVERLAY", nil, "medium")
  b.subject:SetPoint("RIGHT", -10, 0)
  b.subject:SetJustifyH("LEFT")
  b.subject:SetWordWrap(false)
  b.meta = Theme:CreateFontString(b, 11, "OVERLAY", nil, "medium")
  b.meta:SetPoint("RIGHT", -10, 0)
  b.meta:SetJustifyH("LEFT")
  b.meta:SetWordWrap(false)
  local function paint(row)
    local key = row.open and "selected" or (row.hover and "raisedHover" or (row.unread and "raised" or "row"))
    row.bg:SetColorTexture(Theme:Color(key))
    row.bar:SetColorTexture(Theme:Color("focus"))
    row.bar:SetShown(row.unread and true or false)
  end
  b.paint = paint
  Theme:Paint(b, paint)
  b:SetScript("OnEnter", function(self)
    self.hover = true; paint(self)
    ns:SafeCall("Mail:tip", I.Tooltip, I, self)
  end)
  b:SetScript("OnLeave", function(self)
    self.hover = false; paint(self)
    GameTooltip:Hide()
  end)
  b:SetScript("OnClick", function(self, button) ns:SafeCall("Mail:click", I.Click, I, self, button) end)
  return b
end

function I:TipOwner(row) GameTooltip:SetOwner(row, "ANCHOR_RIGHT") end

-- the tooltip's last line
function I:TipHint(row, m)
  local hint = (row.open and "Click to close" or "Click to read")
  if m.cod == 0 and (m.money > 0 or m.items > 0) then hint = hint .. "  ·  Shift-click to take all" end
  return hint
end

-- the letter: sender, subject, money, COD, every attachment by name
function I:Tooltip(row)
  local i = row.index
  local m = i and letter(i)
  if not m then return end
  self:TipOwner(row)
  local days, key = expiry(m.days)
  local dr, dg, db = Theme:Color(key)
  local tr, tg, tb = Theme:Color("text")
  GameTooltip:AddDoubleLine(m.sender, days, tr, tg, tb, dr, dg, db)
  local sr, sg, sb = Theme:Color("textSecondary")
  if m.subject ~= "" then GameTooltip:AddLine(m.subject, sr, sg, sb, true) end
  if m.money > 0 then GameTooltip:AddLine(Kit:Money(m.money, 12, true), tr, tg, tb) end
  if m.cod > 0 then
    local wr, wg, wb = Theme:Color("warning")
    GameTooltip:AddLine("Cash on delivery: " .. Kit:Money(m.cod, 12, true), wr, wg, wb)
  end
  for _, a in ipairs(attachments(i)) do
    local r, g, b = qualityRGB(a.quality)
    local text = icon(a.texture, 16) .. " " .. (a.name or "...")
    if a.count > 1 then text = text .. Theme:Escape("textSecondary") .. "  x" .. a.count .. "|r" end
    GameTooltip:AddLine(text, r, g, b)
  end
  local mr, mg, mb = Theme:Color("textMuted")
  local hint = self:TipHint(row, m)
  if hint then GameTooltip:AddLine(hint, mr, mg, mb) end
  GameTooltip:Show()
end

function I:Click(row, button)
  local i = row.index
  if not i then return end
  local m = letter(i)
  if not m then return end
  if IsShiftKeyDown() and m.cod == 0 and (m.money > 0 or m.items > 0) then
    Take:Start(i)
    return
  end
  local om = _G.OpenMailFrame
  local open = not (row.open and om and om:IsShown())
  -- Blizzard's own click handler (it reads the row's checked state)
  local proxy = { GetChecked = function() return open end, SetChecked = function() end }
  _G.InboxFrame_OnClick(proxy, i)
  self:Fill()
end

function I:Build()
  local mf, inbox = _G.MailFrame, _G.InboxFrame
  local list = CreateFrame("Frame", nil, inbox)
  list:SetPoint("TOPLEFT", mf, "TOPLEFT", Skin.PAD, -(TOP + 12))
  list:SetPoint("BOTTOMRIGHT", mf, "BOTTOMRIGHT", -(Skin.PAD + 6), Skin.FOOTER_H + 10)
  list:SetFrameLevel(inbox:GetFrameLevel() + 5)
  list:EnableMouseWheel(true)
  list.rows = {}
  list.offset = 0
  list:SetScript("OnMouseWheel", function(self, delta)
    self.offset = math.max(0, math.min(self.maxOffset or 0, self.offset - delta))
    I:Fill()
  end)
  list:SetScript("OnSizeChanged", function() I:Layout(); I:Fill() end)
  list:SetScript("OnShow", function() I:Layout(); I:Fill() end)
  list.thumb = list:CreateTexture(nil, "OVERLAY")
  list.thumb:SetWidth(3)
  Theme:Paint(list.thumb, function(t) t:SetColorTexture(Theme:Color("selected")) end)
  -- empty inbox
  list.empty = Kit:Text(list, "muted", 12)
  list.empty:SetPoint("CENTER", 0, 20)
  list.empty:SetJustifyH("CENTER")
  -- footer: letters and money waiting
  list.summary = Kit:Text(inbox, "muted", 11)
  list.summary:SetPoint("LEFT", mf, "BOTTOMLEFT", Skin.PAD, Skin.FOOTER_H / 2)
  list.summary:SetPoint("RIGHT", mf, "BOTTOMRIGHT", -140, Skin.FOOTER_H / 2)
  list.summary:SetWordWrap(false)
  self.list = list
  self:Layout()
end

function I:Layout()
  local list = self.list
  local h = Plain(list:GetHeight()) or 0
  local w = Plain(list:GetWidth()) or 0
  if h < ROW_H or w < 100 then
    if not self.retry then
      self.retry = true
      C_Timer.After(0, function() I.retry = nil; I:Layout(); I:Fill() end)
    end
    return
  end
  list.perPage = math.max(1, math.floor((h + GAP) / (ROW_H + GAP)))
  for i = 1, list.perPage do
    local row = list.rows[i] or self:Row(list)
    list.rows[i] = row
    row:ClearAllPoints()
    row:SetPoint("TOPLEFT", list, "TOPLEFT", 0, -(i - 1) * (ROW_H + GAP))
    row:SetPoint("RIGHT", list, "RIGHT", -6, 0)
  end
  for i = list.perPage + 1, #list.rows do list.rows[i]:Hide() end
end

-- sender / subject / meta lines: three when there is something to preview,
-- else two, centred on the icon
local function placeLines(row, hasMeta)
  local top = hasMeta and -9 or -15
  row.sender:ClearAllPoints()
  row.sender:SetPoint("TOPLEFT", row.slot, "TOPRIGHT", 10, 0)
  row.sender:SetPoint("TOP", row, "TOP", 0, top)
  row.sender:SetPoint("RIGHT", row.days, "LEFT", -8, 0)
  row.subject:ClearAllPoints()
  row.subject:SetPoint("TOPLEFT", row.sender, "BOTTOMLEFT", 0, -4)
  row.subject:SetPoint("RIGHT", row, "RIGHT", -10, 0)
  row.meta:ClearAllPoints()
  row.meta:SetPoint("TOPLEFT", row.subject, "BOTTOMLEFT", 0, -4)
  row.meta:SetPoint("RIGHT", row, "RIGHT", -10, 0)
  row.meta:SetShown(hasMeta)
end

-- money, COD and the attached items (icon + count), on one line
local function metaText(i, m)
  local parts = {}
  if m.cod > 0 then
    table.insert(parts, Theme:Escape("warning") .. "COD|r " .. Kit:Money(m.cod, 11, true))
  elseif m.money > 0 then
    table.insert(parts, Kit:Money(m.money, 11, true))
  end
  if m.items > 0 then
    local items, shown = attachments(i), {}
    for k, a in ipairs(items) do
      if k > 6 then table.insert(shown, Theme:Escape("textMuted") .. "+" .. (#items - 6) .. "|r"); break end
      local s = icon(a.texture, 14)
      if a.count > 1 then s = s .. Theme:Escape("textSecondary") .. a.count .. "|r" end
      table.insert(shown, s)
    end
    if #shown > 0 then table.insert(parts, table.concat(shown, "  ")) end
  end
  if m.returned then table.insert(parts, Theme:Escape("textMuted") .. "Returned|r") end
  return table.concat(parts, "    ")
end

function I:Fill()
  local list = self.list
  if not list or not list:IsVisible() or not list.perPage then return end
  local n, total = GetInboxNumItems()
  n, total = num(n), num(total)
  list.maxOffset = math.max(0, n - list.perPage)
  list.offset = math.min(list.offset, list.maxOffset)
  local om = _G.OpenMailFrame
  local openID = om and om:IsShown() and _G.InboxFrame.openMailID or 0
  local unread, money = 0, 0
  self.canTake = false -- something for Take all
  for i = 1, n do
    local m = letter(i)
    if m then
      if not m.read then unread = unread + 1 end
      if m.cod == 0 then
        money = money + m.money
        if m.money > 0 or (m.items > 0 and Mail.db.takeItems ~= false) then self.canTake = true end
      end
    end
  end
  for k = 1, list.perPage do
    local row = list.rows[k]
    local i = list.offset + k
    local m = i <= n and letter(i)
    if m then
      row.index = i
      row.unread = not m.read
      row.open = (openID == i)
      local tex = m.icon
      if m.items > 0 then
        local first = attachments(i)[1]
        if first and first.texture then tex = first.texture end
      end
      row.slot:SetItem(tex or [[Interface\Icons\INV_Letter_15]], nil, nil)
      row.slot.icon:SetDesaturated(false)
      row.sender:SetText(m.sender)
      row.sender:SetTextColor(Theme:Color(m.read and "textSecondary" or "text"))
      row.subject:SetText(m.subject)
      row.subject:SetTextColor(Theme:Color(m.read and "textMuted" or "textSecondary"))
      local days, key = expiry(m.days)
      row.days:SetText(days)
      row.days:SetTextColor(Theme:Color(key))
      local meta = metaText(i, m)
      row.meta:SetText(meta)
      placeLines(row, meta ~= "")
      row.paint(row)
      row:Show()
    else
      row.index = nil
      row:Hide()
    end
  end
  -- the thumb when there's more than fits
  local th = Plain(list:GetHeight()) or 0
  if list.maxOffset > 0 and th > 0 then
    local size = math.max(16, th * list.perPage / n)
    local y = (th - size) * (list.offset / list.maxOffset)
    list.thumb:ClearAllPoints()
    list.thumb:SetPoint("TOPRIGHT", list, "TOPRIGHT", 0, -y)
    list.thumb:SetHeight(size)
    list.thumb:Show()
  else
    list.thumb:Hide()
  end
  list.empty:SetText(n == 0 and "Your mailbox is empty" or "")
  -- footer summary
  local s = ""
  if n > 0 then
    s = n .. (n == 1 and " letter" or " letters")
    if unread > 0 then s = s .. Theme:Escape("text") .. "  ·  " .. unread .. " new|r" end
    if money > 0 then s = s .. "  ·  " .. Kit:Money(money, 11) end
    if total > n then s = s .. "  ·  " .. (total - n) .. " more after these" end
  end
  list.summary:SetText(s)
end

--------------------------------------------------------------------------
-- Skin
--------------------------------------------------------------------------

-- a money frame (SmallMoneyFrameTemplate): our font on its coin texts
local function skinMoney(f)
  if not f or f.skinMoney then return end
  f.skinMoney = true
  local name = f:GetName()
  for _, k in ipairs({ "Gold", "Silver", "Copper" }) do
    local b = f[k .. "Button"] or (name and _G[name .. k .. "Button"])
    if b then Skin:Text(b, "label", 12) end
  end
end

-- Blizzard's yellow labels ("To:", "Postage:", "From:"...) muted; money
-- frames get our font. Runs after the specific styling (skinRole set).
local function quietLabels(frame, depth)
  depth = depth or 0
  if not frame or depth > 5 then return end
  for _, r in ipairs({ frame:GetRegions() }) do
    if r.IsObjectType and r:IsObjectType("FontString") and not r.skinRole then
      local cr, cg, cb = r:GetTextColor()
      cr, cg, cb = Plain(cr), Plain(cg), Plain(cb)
      if cr and cg and cb and cr > 0.9 and cg > 0.65 and cg < 0.92 and cb < 0.3 then
        Skin:Text(r, "muted", 12)
      end
    end
  end
  for _, c in ipairs({ frame:GetChildren() }) do
    local name = c:GetName()
    if c.GoldButton or (name and _G[name .. "GoldButton"]) then skinMoney(c) end
    quietLabels(c, depth + 1)
  end
end

-- a label region inside an edit box ("To:" / "Subject:"), if it has one
local function boxLabel(box)
  if not box then return end
  local name = box:GetName()
  local fs = name and _G[name .. "Text"]
  if fs and fs.IsObjectType and fs:IsObjectType("FontString") then return fs end
  for _, r in ipairs({ box:GetRegions() }) do
    if r:IsObjectType("FontString") then
      local t = r:GetText()
      if t and not ns.Compat.IsSecret(t) and t ~= "" then return r end
    end
  end
end

local function keepHidden(w)
  if not w then return end
  -- text lines can't take scripts: just invisible
  if not w.HookScript then return Skin.Hide(w) end
  w:Hide()
  if not w.skinKeepHidden then
    w.skinKeepHidden = true
    w:HookScript("OnShow", function(self) self:Hide() end)
  end
end

function I:OnEvent(event)
  if event == "MAIL_SHOW" and self.list then self.list.offset = 0 end
  if _G.InboxFrame:IsVisible() then self:Fill() end
end

local function skinInbox()
  local mf, inbox = _G.MailFrame, _G.InboxFrame
  if not inbox then return end
  Skin:Pin(inbox, { "TOPLEFT", mf, "TOPLEFT", 0, 0 }, { "BOTTOMRIGHT", mf, "BOTTOMRIGHT", 0, 0 })
  Skin:Strip(inbox)
  -- Blizzard's rows, paging and titles: our list replaces them
  for i = 1, (INBOXITEMS_TO_DISPLAY or 7) do keepHidden(_G["MailItem" .. i]) end
  for _, w in ipairs({ inbox.PrevPageButton, inbox.NextPageButton, _G.InboxPrevPageButton, _G.InboxNextPageButton,
    _G.InboxCurrentPage, _G.InboxTooMuchMail }) do
    keepHidden(w)
  end
  Skin.Hide(_G.InboxTitleText)
  I:Build()
  if _G.InboxFrame_Update then
    hooksecurefunc("InboxFrame_Update", function() ns:SafeCall("Mail:fill", I.Fill, I) end)
  end
  local ev = CreateFrame("Frame")
  for _, e in ipairs({ "MAIL_INBOX_UPDATE", "MAIL_SHOW", "GET_ITEM_INFO_RECEIVED" }) do pcall(ev.RegisterEvent, ev, e) end
  ev:SetScript("OnEvent", function(_, event) ns:SafeCall("Mail:event", I.OnEvent, I, event) end)
  -- Take all in the footer
  -- always ours: Blizzard's Open All asks faster than the server answers
  -- here ("Internal mail database error")
  keepHidden(_G.OpenAllMail)
  local take = Kit:Button(inbox, "Take all", "primary", function() Take:Start() end, 96)
  Take.button = take
  take:SetFrameLevel(inbox:GetFrameLevel() + 10)
  Skin:Footer(mf, { take })
end

local function skinOpenMail()
  local om = _G.OpenMailFrame
  if not om then return end
  Skin:Window(om)
  local mf = _G.MailFrame
  -- beside the mailbox, top edges level
  Skin:Pin(om, { "TOPLEFT", mf, "TOPRIGHT", 8, 0 })
  for _, name in ipairs({ "OpenMailHorizontalBarLeft", "OpenMailHorizontalBarRight", "OpenStationeryBackgroundLeft",
    "OpenStationeryBackgroundRight", "OpenMailFrameIcon", "OpenMailArithmeticLine" }) do
    Skin.Hide(_G[name])
  end
  if _G.OpenMailScrollFrame then
    Skin:Strip(_G.OpenMailScrollFrame)
    Skin:ScrollBar(_G.OpenMailScrollFrame.ScrollBar or _G.OpenMailScrollFrameScrollBar)
  end
  Skin:Button(_G.OpenMailReplyButton, "primary")
  Skin:Button(_G.OpenMailDeleteButton, "danger")
  Skin:Button(_G.OpenMailCancelButton, "secondary")
  Skin:Button(_G.OpenMailReportSpamButton, "ghost")
  -- Close is the title row's X; Reply rightmost, Delete / Return beside it
  keepHidden(_G.OpenMailCancelButton)
  Skin:Footer(om, { _G.OpenMailReplyButton, _G.OpenMailDeleteButton }, { _G.OpenMailReportSpamButton })
  for _, b in ipairs({ _G.OpenMailLetterButton, _G.OpenMailMoneyButton }) do Skin:ItemButton(b) end
  for i = 1, (ATTACHMENTS_MAX_RECEIVE or 16) do Skin:ItemButton(_G["OpenMailAttachmentButton" .. i]) end
  -- attachments with their rarity, refilled each time the letter changes
  if OpenMail_Update then
    hooksecurefunc("OpenMail_Update", function()
      ns:SafeCall("Mail:attachments", function()
        local id = _G.InboxFrame and _G.InboxFrame.openMailID or 0
        for i = 1, (ATTACHMENTS_MAX_RECEIVE or 16) do
          local b = _G["OpenMailAttachmentButton" .. i]
          if b and b:IsShown() then
            Skin:ItemQuality(b, id > 0 and GetInboxItemLink and GetInboxItemLink(id, i) or nil)
          end
        end
      end)
    end)
  end
  Skin:Text(_G.OpenMailSender and _G.OpenMailSender.Name or _G.OpenMailSenderName, "title", 14)
  Skin:Text(_G.OpenMailSubject, "label", 13)
  Skin:Text(_G.OpenMailBodyText, "body")
  Skin:Text(_G.OpenMailAttachmentText, "muted", 12)
  quietLabels(om)
end

local function skinSend()
  local mf, send = _G.MailFrame, _G.SendMailFrame
  if not send then return end
  local L = Skin.PAD
  local W = SIZE[ns.Input:Layout()] or SIZE.desktop
  W = W[1]
  Skin:Pin(send, { "TOPLEFT", mf, "TOPLEFT", 0, 0 }, { "BOTTOMRIGHT", mf, "BOTTOMRIGHT", 0, 0 })
  Skin:Strip(send)
  for _, name in ipairs({ "SendStationeryBackgroundLeft", "SendStationeryBackgroundRight", "SendMailMoneyBg",
    "SendMailMoneyInset", "SendMailHorizontalBarLeft", "SendMailHorizontalBarRight", "SendMailHorizontalBarLeft2",
    "SendMailHorizontalBarRight2" }) do
    Skin.Hide(_G[name])
  end
  if _G.SendMailMoneyInset then Skin:Strip(_G.SendMailMoneyInset); if _G.SendMailMoneyInset.NineSlice then Skin.Hide(_G.SendMailMoneyInset.NineSlice) end end
  Skin.Hide(_G.SendMailTitleText)

  -- To / Subject on a label column (the labels lose their colons)
  local function field(box, y, right)
    if not box then return end
    Skin:EditBox(box)
    if box.SetTextInsets then box:SetTextInsets(6, 6, 0, 0) end
    box:SetHeight(26)
    local pins = { { "TOPLEFT", send, "TOPLEFT", L + LABEL_W + 4, y } }
    if right then table.insert(pins, { "RIGHT", send, "RIGHT", right, 0 }) end
    Skin:Pin(box, unpack(pins))
    local label = boxLabel(box)
    if label then
      Skin:Text(label, "muted", 12)
      local t = label:GetText()
      if t and not ns.Compat.IsSecret(t) then label:SetText((t:gsub(":%s*$", ""))) end
      label:SetJustifyH("LEFT")
      Skin:Pin(label, { "LEFT", send, "TOPLEFT", L, y - 13 })
    end
  end
  local toY, subjY = -(TOP + 14), -(TOP + 14 + 34)
  field(_G.SendMailNameEditBox, toY)
  if _G.SendMailNameEditBox then _G.SendMailNameEditBox:SetWidth(170) end
  field(_G.SendMailSubjectEditBox, subjY, -L)
  -- postage, right of To
  if _G.SendMailCostMoneyFrame then
    skinMoney(_G.SendMailCostMoneyFrame)
    Skin:Pin(_G.SendMailCostMoneyFrame, { "RIGHT", send, "TOPRIGHT", -L, toY - 13 })
  end

  -- the grid from the bottom up: footer, money row, two rows of slots
  local S = math.floor((W - 2 * L - (ATTACH_ROW - 1) * 6) / ATTACH_ROW)
  local moneyY = Skin.FOOTER_H + 14             -- bottom of the amount row
  local radioY = moneyY + 48                    -- centre of the Send money / COD row
  local slotsY = radioY + 20                    -- bottom of the lower slot row
  local bodyBottom = slotsY + 2 * S + 6 + 12    -- above the upper row
  local bodyTop = subjY - 26 - 12

  -- message: a recessed box, the whole box clicks into the text
  local area = send.skinBodyArea or CreateFrame("Button", nil, send)
  send.skinBodyArea = area
  area:SetPoint("TOPLEFT", send, "TOPLEFT", L, bodyTop)
  area:SetPoint("BOTTOMRIGHT", send, "BOTTOMRIGHT", -L, bodyBottom)
  area:SetFrameLevel(send:GetFrameLevel() + 1)
  local bg = area:CreateTexture(nil, "BACKGROUND")
  bg:SetAllPoints()
  Theme:Paint(bg, function(t) t:SetColorTexture(Theme:Color("track")) end)
  local scroll, body = _G.SendMailScrollFrame, _G.SendMailBodyEditBox
  if scroll then
    Skin:Strip(scroll)
    Skin:ScrollBar(scroll.ScrollBar or _G.SendMailScrollFrameScrollBar)
    scroll:SetFrameLevel(area:GetFrameLevel() + 2)
    Skin:Pin(scroll, { "TOPLEFT", area, "TOPLEFT", 10, -8 }, { "BOTTOMRIGHT", area, "BOTTOMRIGHT", -26, 8 })
    if body then
      scroll:HookScript("OnSizeChanged", function(_, w) w = Plain(w); if w and w > 0 then body:SetWidth(w) end end)
    end
  end
  if body then
    Skin:Text(body, "body")
    area:SetScript("OnClick", function() body:SetFocus() end)
    local hint = Kit:Text(area, "muted", 12)
    hint:SetPoint("TOPLEFT", 10, -8)
    hint:SetText("Write a message...")
    local function update()
      local t = body:GetText()
      hint:SetShown((not t or t == "") and not body:HasFocus())
    end
    body:HookScript("OnTextChanged", update)
    body:HookScript("OnEditFocusGained", update)
    body:HookScript("OnEditFocusLost", update)
    send:HookScript("OnShow", update)
    update()
  end

  -- attachment slots: a fixed grid (Blizzard shows a row at a time)
  for i = 1, (ATTACHMENTS_MAX_SEND or 12) do
    local b = _G["SendMailAttachment" .. i]
    if b and not b.skinBg then
      Skin:Strip(b)
      Skin.Hide(b.IconBorder)
      local slotBg = b:CreateTexture(nil, "BACKGROUND", nil, -8)
      slotBg:SetAllPoints()
      Theme:Paint(slotBg, function(t) t:SetColorTexture(Theme:Color("raised")) end)
      b.skinBg = slotBg
      -- Strip took the icon's alpha too: give it back whenever it changes
      local function icon(btn)
        local t = btn.GetNormalTexture and btn:GetNormalTexture()
        if t then t:SetAlpha(1); t:SetTexCoord(0.08, 0.92, 0.08, 0.92); t:SetDrawLayer("ARTWORK") end
        local ic = btn.Icon or btn.icon
        if ic then ic:SetAlpha(1); ic:SetTexCoord(0.08, 0.92, 0.08, 0.92) end
      end
      hooksecurefunc(b, "SetNormalTexture", icon)
      icon(b)
      local hl = b.GetHighlightTexture and b:GetHighlightTexture()
      if hl then hl:SetColorTexture(1, 1, 1, 0.08); hl:SetAlpha(1) end
      if b.Count then b.Count:SetFont(Theme:Font("semibold"), 10, "OUTLINE") end
      b:SetSize(S, S)
      local row, col = math.floor((i - 1) / ATTACH_ROW), (i - 1) % ATTACH_ROW
      Skin:Pin(b, { "BOTTOMLEFT", send, "BOTTOMLEFT", L + col * (S + 6), slotsY + (1 - row) * (S + 6) })
    end
  end

  -- money: Send money / COD on one line, then the label and gold / silver / copper
  -- the amount row: label first, then the inputs (placed below)
  local label, gold = _G.SendMailMoneyText, _G.SendMailMoneyGold
  local labelW = 0
  if label then
    -- Blizzard's label isn't on the send page itself: it showed over the
    -- inbox. Ours lives on the send page and hides with it
    if label:GetParent() ~= send then label:SetParent(send) end
    label:SetDrawLayer("OVERLAY")
    Skin:Text(label, "muted", 12)
    label:SetText("Amount")
    label:SetJustifyH("LEFT")
    labelW = Plain(label:GetStringWidth()) or 0
    if labelW <= 0 then labelW = 48 end
  end
  local money = _G.SendMailMoney
  if money then
    Skin:Pin(money, { "BOTTOMLEFT", send, "BOTTOMLEFT", L + math.ceil(labelW) + 20, moneyY + 6 })
  end
  for _, name in ipairs({ "SendMailMoneyGold", "SendMailMoneySilver", "SendMailMoneyCopper" }) do
    local box = _G[name]
    if box then Skin:EditBox(box); box:SetHeight(24) end
  end
  -- the label at the left edge; the gold input hangs off its right side (centred,
  -- 16 px clear of the box's background), silver and copper follow gold
  if label then
    Skin:Pin(label, { "LEFT", send, "BOTTOMLEFT", L, moneyY + 18 })
    if gold then Skin:Pin(gold, { "LEFT", label, "RIGHT", 20, 0 }) end
  end
  -- Send money / COD on their own line above, side by side from the left
  local radios = { _G.SendMailSendMoneyButton, _G.SendMailCODButton }
  local x = L - 4
  for _, cb in ipairs(radios) do
    if cb then
      Skin:Check(cb)
      local name = cb:GetName()
      local text = cb.Text or (name and _G[name .. "Text"])
      if text then Skin:Text(text, "label", 12) end
      Skin:Pin(cb, { "LEFT", send, "BOTTOMLEFT", x, radioY })
      local tw = text and Plain(text:GetStringWidth()) or 80
      x = x + (Plain(cb:GetWidth()) or 20) + math.max(tw, 60) + 24
    end
  end

  -- footer: your money on the left, Cancel and Send on the right
  Skin:Button(_G.SendMailMailButton, "primary")
  Skin:Button(_G.SendMailCancelButton, "secondary")
  Skin:Footer(mf, { _G.SendMailMailButton, _G.SendMailCancelButton })
  if _G.SendMailMoneyFrame then
    skinMoney(_G.SendMailMoneyFrame)
    Skin:Pin(_G.SendMailMoneyFrame, { "LEFT", mf, "BOTTOMLEFT", L, Skin.FOOTER_H / 2 })
  end
  quietLabels(send)
end

-- the window title stays "Mailbox" (the tabs say which page)
local function title(mf)
  local fs = (mf.TitleContainer and mf.TitleContainer.TitleText) or _G.MailFrameTitleText
  if not fs then
    fs = Kit:Text(mf.skinPanel or mf, "title")
    fs:SetPoint("LEFT", mf, "TOPLEFT", 14, -Skin.TITLE_H / 2)
  end
  local text = "Mailbox"
  hooksecurefunc(fs, "SetText", function(f, t)
    if t ~= text and not f.skinTitling then f.skinTitling = true; f:SetText(text); f.skinTitling = nil end
  end)
  fs:SetText(text)
end

function Mail:BuildSkin()
  local mf = _G.MailFrame
  if not mf then return false end
  Skin:Window(mf)
  local preset = ns.Input:Layout()
  local size = SIZE[preset] or SIZE.desktop
  mf:SetSize(size[1], size[2])
  hooksecurefunc(mf, "SetWidth", function(self) if not self.skinSizing and self:GetWidth() ~= size[1] then self.skinSizing = true; self:SetWidth(size[1]); self.skinSizing = nil end end)
  hooksecurefunc(mf, "SetHeight", function(self) if not self.skinSizing and self:GetHeight() ~= size[2] then self.skinSizing = true; self:SetHeight(size[2]); self.skinSizing = nil end end)
  Skin:InRow(mf, "npc") -- docs/WINDOWS.md
  ns:SafeCall("Mail:title", title, mf)
  local tabs = { _G.MailFrameTab1, _G.MailFrameTab2 }
  for _, tab in ipairs(tabs) do Skin:Tab(tab, mf) end
  Skin:TabsTop(mf, tabs)
  ns:SafeCall("Mail:inbox", skinInbox)
  ns:SafeCall("Mail:open", skinOpenMail)
  ns:SafeCall("Mail:send", skinSend)
  Take:Listen()
  for _, fo in ipairs({ _G.MailTextFontNormal, _G.InvoiceTextFontNormal, _G.InvoiceTextFontSmall, _G.MailFont_Large }) do
    if fo and fo.SetTextColor then fo:SetTextColor(Theme:Color("text")); fo:SetShadowColor(0, 0, 0, 0.8) end
  end
end

-- /shards mail: what the inbox list sees (layout trouble on a build)
function I:Report()
  local mf, list = _G.MailFrame, self.list
  local function size(f) if not f then return "nil" end local w, h = f:GetSize(); return string.format("%.0fx%.0f", Plain(w) or -1, Plain(h) or -1) end
  local n, total = GetInboxNumItems()
  ns:Print(("mail %s shown=%s tab=%s letters=%s/%s"):format(size(mf), tostring(mf and mf:IsShown()),
    tostring(mf and mf.selectedTab), tostring(n), tostring(total)))
  if not list then return ns:Print("list: not built") end
  ns:Print(("list %s visible=%s perPage=%s offset=%s rows=%d"):format(size(list), tostring(list:IsVisible()),
    tostring(list.perPage), tostring(list.offset), #list.rows))
  ns:Print("MailItem1 shown=" .. tostring(_G.MailItem1 and _G.MailItem1:IsShown())
    .. " SendMailFrame=" .. size(_G.SendMailFrame) .. " OpenAllMail=" .. tostring(_G.OpenAllMail ~= nil))
end

function Mail:OnEnable()
  ns.MailSkin = I -- /shards mail
  Skin:Register("mail", "Mailbox", function() return Mail:BuildSkin() end)
end
