local ns = Shards -- the core's namespace (this file is part of a load-on-demand pack)
if not ns.Input:IsPad() or not ns:GetModule("Mail") then return end

-- The mailbox with a gamepad (docs/PAD_FLOW.md 3, "Mail"): ns.Pad:Walk over our
-- own pages in Blizzard's window.
--   inbox    A opens a letter, X takes everything, Y takes this letter's things
--   letter   in the list's place, drawn by us. Blizzard's letter is a window of its
--            own: opening it from our code runs its focus code tainted ("action
--            blocked"). D-pad reads on, then the attachments, then Reply / Delete
--            (or Return). A takes one, X all, Y replies, B back to the list.
--   send     Blizzard's fields, under unseen frames of ours that take the focus
--            ("proxies": tooltip owners and marker shapes). A types, places, picks;
--            Y offers names or amounts, so a letter can be sent without a keyboard.
--            X presses Blizzard's own Send through a binding: money goes through its
--            secure transfer.
--   LB / RB  Blizzard's own tab keys (MailFrameTab_OnClick from our code would run its
--            focus code tainted). Reply needs the send page too: a secure button of
--            ours presses the tab, then we fill in name and subject.

local Mail = ns:GetModule("Mail")

local Theme, Kit, Skin = ns.Theme, ns.Kit, ns.Skin
local Plain = ns.Compat.Plain

local P = {}
Mail.Pad = P

local I, Take = Mail.Inbox, Mail.Take
local TILE, TILE_GAP, PER_ROW = 40, 8, 7
local READ_STEP = 48

local function num(v) return Plain(v) or 0 end
local function frameShown(name) return _G[name] ~= nil and _G[name]:IsShown() end

local function tipFor(owner)
  if not ns.Pad:AnchorTooltip(GameTooltip, owner) then GameTooltip:SetOwner(owner, "ANCHOR_RIGHT") end
end

--------------------------------------------------------------------------
-- Inbox
--------------------------------------------------------------------------

local function takeable(m) return m.cod == 0 and (m.money > 0 or m.items > 0) end

function P:DressRow(row)
  row.padShape = "row"
  row.padInfo = true -- A only as said below
  row.padActions = function(r)
    local m = r.index and Mail.Letter(r.index)
    if not m or Take.running then return {} end -- letters move while Take all runs
    local out = { PAD1 = { "Open", function() self:Open(r.index) end } }
    if takeable(m) then out.PAD4 = { "Take", function() Take:Start(r.index) end } end
    return out
  end
  -- the list draws only the letters that fit: it scrolls under the focus
  row.padStep = function(r, step)
    local list = I.list
    local to = (r.index or 0) + step
    if to < 1 or to > num(GetInboxNumItems()) then return nil end
    local k = to - list.offset
    if k >= 1 and k <= list.perPage then return list.rows[k] end
    list.offset = list.offset + step
    I:Fill()
    return r
  end
end

local newRow = I.Row
function I:Row(parent)
  local row = newRow(self, parent)
  P:DressRow(row)
  return row
end

function I:TipOwner(row) tipFor(row) end
function I:TipHint(row) return ns.Pad:PromptFor(row) end

-- never Blizzard's letter window
function I:Click(row)
  if row.index and Mail.Letter(row.index) then P:Open(row.index) end
end

local onEvent = I.OnEvent
function I:OnEvent(event)
  onEvent(self, event)
  ns:SafeCall("Mail:letter", P.Refresh, P)
end

local skin = Mail.BuildSkin
function Mail:BuildSkin()
  if skin(self) == false then return false end
  if I.list then ns:SafeCall("Mail:pad", P.Setup, P, _G.MailFrame) end
end

-- the row of the letter last open (or taken): the pad comes back to it
function P:FirstRow()
  local list, n = I.list, num(GetInboxNumItems())
  if not (list and list.perPage) or n == 0 then return nil end
  local want = math.max(1, math.min(self.last or 1, n))
  if want <= list.offset or want > list.offset + list.perPage then
    list.offset = math.max(0, want - math.ceil(list.perPage / 2))
    I:Fill()
  end
  local row = list.rows[want - list.offset]
  return row and row:IsShown() and row or nil
end

--------------------------------------------------------------------------
-- Letter
--------------------------------------------------------------------------

local function coins(v) return Kit:Money(num(v), 12, true) end

-- what an auction letter says (Blizzard keeps it out of the text)
local function invoice(i)
  local kind, item, who, bid, _, deposit, cut, _, hour, minute, count = GetInboxInvoiceInfo(i)
  if not kind then return nil end
  bid, deposit, cut, count = num(bid), num(deposit), num(cut), num(count)
  local name = tostring(item or "") .. (count > 1 and (" x" .. count) or "")
  local out = {}
  if kind == "buyer" then
    out[1] = "You bought: " .. name
    if who then out[#out + 1] = "Seller: " .. who end
    out[#out + 1] = "Paid: " .. coins(bid)
  else
    out[1] = "Sold: " .. name
    if who then out[#out + 1] = "Buyer: " .. who end
    out[#out + 1] = "Price: " .. coins(bid)
    out[#out + 1] = "Deposit back: " .. coins(deposit)
    out[#out + 1] = "Auction house cut: " .. coins(cut)
    out[#out + 1] = (kind == "seller_temp_invoice" and "To come: " or "You receive: ") .. coins(bid + deposit - cut)
    if kind == "seller_temp_invoice" and hour and minute then
      out[#out + 1] = ("The money arrives at %02d:%02d."):format(num(hour), num(minute))
    end
  end
  return table.concat(out, "\n")
end

local function bodyText(i)
  local text, _, _, copyable, isInvoice = GetInboxText(i) -- (marks it read, asks the server for the text)
  local s = Plain(text) or ""
  if s:find("<HTML>", 1, true) or s:find("<html>", 1, true) then
    s = s:gsub("<[Bb][Rr]%s*/?>", "\n"):gsub("</[Pp]>", "\n"):gsub("<[^>]+>", "")
  end
  if isInvoice then
    local more = invoice(i)
    if more then s = s ~= "" and (more .. "\n\n" .. s) or more end
  end
  return s, copyable
end

-- still the letter we opened? (letters move up when one is gone, down when
-- a new one comes in). False: gone, or not certain.
local function holds(o)
  local n = num(GetInboxNumItems())
  local function same(i)
    local m = i >= 1 and i <= n and Mail.Letter(i)
    return m and m.subject == o.subject and (m.sender == o.sender or o.sender == (UNKNOWN or "Unknown")) and m or nil
  end
  if n < o.n then return nil end
  local m = same(o.i)
  if n > o.n then
    local moved = same(o.i + n - o.n)
    if m and moved then return nil end -- two alike: don't guess
    if moved then o.i, m = o.i + n - o.n, moved end
  end
  if m then o.n, o.sender = n, m.sender end
  return m
end

-- run fn(index, letter) if the letter asked about is still the one open
function P:Do(fn)
  local o = self.open
  local m = o and holds(o)
  if m then fn(o.i, m) end
  self:Refresh()
end

function P:TakeTile(t)
  local o = self.open
  if not o or Take.running then return end
  local d = t.data
  self:Do(function(i, m)
    if d.kind == "money" then return TakeInboxMoney(i) end
    if d.kind == "text" then return TakeInboxTextItem(i) end
    if m.cod == 0 then return TakeInboxItem(i, d.j) end
    if m.cod > GetMoney() then
      return ns:Print("Mail: you don't have the money for this letter.")
    end
    ns.Popup:Ask({
      text = "Pay " .. coins(m.cod) .. " to " .. m.sender .. " and take the items?", acceptText = "Pay",
      accept = function()
        -- the price asked is the price paid
        if self.open ~= o then return end
        self:Do(function(at, now) if now.cod == m.cod then TakeInboxItem(at, d.j) end end)
      end,
    })
  end)
end

function P:Discard()
  local o = self.open
  if not o or Take.running then return end
  self:Do(function(i, m)
    local delete = InboxItemCanDelete(i)
    local function go()
      if self.open ~= o then return end
      self:Do(function(at)
        if delete then DeleteInboxItem(at) else ReturnInboxItem(at) end
        self:Close()
      end)
    end
    if delete and not (m.items > 0 or m.money > 0) then return go() end
    ns.Popup:Ask({
      text = delete and "Delete this letter with everything in it?" or ("Return this letter to " .. m.sender .. "?"),
      acceptText = delete and "Delete" or "Return", danger = delete, accept = go,
    })
  end)
end

function P:CanReply()
  local m = self.open and self.letterPage:IsVisible() and self.shown
  return m and m.canReply and m.sender ~= UnitName("player") and frameShown("MailFrameTab2") and self.replyKey ~= nil or false
end

local function tile(page)
  local t = Kit:ItemSlot(page, TILE)
  t.padHome = "tiles"
  t.padActions = function(s)
    if Take.running then return {} end
    local cod = P.shown and P.shown.cod > 0 and s.data.kind == "item"
    return { PAD1 = { cod and "Pay and take" or s.data.kind == "text" and "Take a copy" or "Take", function() P:TakeTile(s) end } }
  end
  t.padInfo = true
  t:SetScript("OnEnter", function(s)
    local d, o = s.data, P.open
    if not (d and o) then return end
    tipFor(s)
    if d.kind == "item" then GameTooltip:SetInboxItem(o.i, d.j)
    elseif d.kind == "money" then GameTooltip:SetText(coins(P.shown and P.shown.money), Theme:Color("text"))
    else GameTooltip:SetText("The letter's text, as an item to keep", Theme:Color("text")) end
    GameTooltip:Show()
  end)
  t:SetScript("OnLeave", function() GameTooltip:Hide() end)
  return t
end

function P:BuildLetter(mf)
  local p = CreateFrame("Frame", nil, self.ui)
  p:SetPoint("TOPLEFT", mf, "TOPLEFT", Skin.PAD, -(Mail.TOP + 14))
  p:SetPoint("BOTTOMRIGHT", mf, "BOTTOMRIGHT", -Skin.PAD, 0)
  self.letterPage = p
  p.days = Kit:Text(p, "muted", 11)
  p.days:SetPoint("TOPRIGHT", 0, -2)
  p.sender = Kit:Text(p, "title", 14)
  p.sender:SetPoint("TOPLEFT")
  p.sender:SetPoint("RIGHT", p.days, "LEFT", -10, 0)
  p.sender:SetJustifyH("LEFT")
  p.sender:SetWordWrap(false)
  p.subject = Kit:Text(p, "label", 12)
  p.subject:SetPoint("TOPLEFT", p.sender, "BOTTOMLEFT", 0, -5)
  p.subject:SetPoint("RIGHT")
  p.subject:SetJustifyH("LEFT")
  p.subject:SetWordWrap(false)
  p.box = p:CreateTexture(nil, "BACKGROUND")
  p.box:SetPoint("TOPLEFT", 0, -46)
  Theme:Paint(p.box, function(t) t:SetColorTexture(Theme:Color("track")) end)

  local sf = CreateFrame("ScrollFrame", nil, p)
  sf:SetPoint("TOPLEFT", p.box, "TOPLEFT", 12, -10)
  sf:SetPoint("BOTTOMRIGHT", p.box, "BOTTOMRIGHT", -14, 10)
  local child = CreateFrame("Frame", nil, sf)
  child:SetSize(10, 10)
  sf:SetScrollChild(child)
  p.body = Kit:Text(child, "body")
  p.body:SetPoint("TOPLEFT")
  p.body:SetJustifyH("LEFT")
  p.body:SetSpacing(3)
  p.thumb = p:CreateTexture(nil, "OVERLAY")
  p.thumb:SetWidth(3)
  Theme:Paint(p.thumb, function(t) t:SetColorTexture(Theme:Color("selected")) end)
  p.sf, p.child = sf, child

  -- the text takes the focus unmarked: up / down read on, then leave it
  local reader = CreateFrame("Frame", nil, p)
  reader:SetAllPoints(p.box)
  reader.padInfo = true
  function reader:SetKitFocus() end
  function reader:padStep(step)
    local range, y = P:Range(), sf:GetVerticalScroll()
    local to = math.max(0, math.min(range, y + step * READ_STEP))
    if math.abs(to - y) < 1 then return nil end
    sf:SetVerticalScroll(to)
    P:Thumb()
    return self
  end
  p.reader = reader
  sf:SetScript("OnSizeChanged", function() ns:SafeCall("Mail:text", P.Flow, P) end)

  p.label = Kit:Text(p, "muted", 12)
  p.label:SetJustifyH("LEFT")
  p.tiles = {}

  local y = (Skin.FOOTER_H - Kit.BUTTON_H) / 2
  p.reply = Kit:Button(p, "Reply", "primary", nil, 96)
  p.reply:SetPoint("BOTTOMRIGHT", 0, y)
  -- the press itself is secure (P.Secure); here its word for the hint bar
  p.reply.padActions = function() return P:CanReply() and { PAD1 = { "Reply", function() end } } or {} end
  p.reply.padInfo = true
  p.discard = Kit:Button(p, "Delete", "danger", function() P:Discard() end, 96)
  p:Hide()
end

function P:Range()
  local p = self.letterPage
  return math.max(0, num(p.child:GetHeight()) - num(p.sf:GetHeight()))
end

function P:Thumb()
  local p = self.letterPage
  local range, h = self:Range(), num(p.sf:GetHeight())
  p.thumb:SetShown(range > 0 and h > 0)
  if range <= 0 or h <= 0 then return end
  local size = math.max(16, h * h / (h + range))
  p.thumb:SetHeight(size)
  p.thumb:ClearAllPoints()
  p.thumb:SetPoint("TOPRIGHT", p.box, "TOPRIGHT", -4, -10 - (h - size) * math.min(1, p.sf:GetVerticalScroll() / range))
end

-- the text at the box's width
function P:Flow()
  local p = self.letterPage
  local w = num(p.sf:GetWidth())
  if w < 20 then return end
  p.body:SetWidth(w)
  p.child:SetSize(w, math.max(1, num(p.body:GetStringHeight()) + 4))
  p.sf:SetVerticalScroll(math.min(p.sf:GetVerticalScroll(), self:Range()))
  self:Thumb()
end

function P:FillLetter(m)
  local p, i = self.letterPage, self.open.i
  self.shown = m
  local days, key = Mail.Expiry(m.days)
  p.days:SetText(days)
  p.days:SetTextColor(Theme:Color(key))
  p.sender:SetText(m.sender)
  p.subject:SetText(m.subject)
  local text, copyable = bodyText(i)
  p.hasText = text ~= ""
  p.body:SetText(p.hasText and text or "No message")
  p.body:SetTextColor(Theme:Color(p.hasText and "text" or "textMuted"))

  -- attachments
  local list = {}
  if m.money > 0 then
    list[1] = { kind = "money", texture = C_CurrencyInfo and C_CurrencyInfo.GetCoinIcon and C_CurrencyInfo.GetCoinIcon(m.money)
      or [[Interface\Icons\INV_Misc_Coin_01]] }
  end
  for _, a in ipairs(Mail.Attachments(i)) do
    list[#list + 1] = { kind = "item", j = a.j, texture = a.texture, quality = a.quality, count = a.count }
  end
  if copyable and not select(11, GetInboxHeaderInfo(i)) then
    list[#list + 1] = { kind = "text", texture = [[Interface\Icons\INV_Letter_15]] }
  end
  local rows = math.ceil(#list / PER_ROW)
  local base = Skin.FOOTER_H + 14
  for k, d in ipairs(list) do
    local t = p.tiles[k] or tile(p)
    p.tiles[k] = t
    t.data = d
    t:SetItem(d.texture or [[Interface\Icons\INV_Misc_QuestionMark]], d.quality, d.count)
    local r, c = math.floor((k - 1) / PER_ROW), (k - 1) % PER_ROW
    t:ClearAllPoints()
    t:SetPoint("BOTTOMLEFT", c * (TILE + TILE_GAP), base + (rows - 1 - r) * (TILE + TILE_GAP))
    t:Show()
  end
  for k = #list + 1, #p.tiles do p.tiles[k]:Hide(); p.tiles[k].data = nil end
  local label = ""
  if m.cod > 0 then label = Theme:Escape("warning") .. "Cash on delivery|r  " .. coins(m.cod)
  elseif m.money > 0 then label = "Attached  " .. coins(m.money)
  elseif #list > 0 then label = "Attached" end
  p.label:SetText(label)
  p.label:ClearAllPoints()
  p.label:SetPoint("BOTTOMLEFT", 0, base + rows * (TILE + TILE_GAP))
  p.box:SetPoint("BOTTOMRIGHT", 0, base + (label ~= "" and rows * (TILE + TILE_GAP) + 24 or 0))

  -- footer
  local reply = self:CanReply()
  p.reply:SetShown(reply)
  p.discard:SetLabel(InboxItemCanDelete(i) and "Delete" or "Return", true)
  p.discard:ClearAllPoints()
  if reply then p.discard:SetPoint("RIGHT", p.reply, "LEFT", -8, 0)
  else p.discard:SetPoint("BOTTOMRIGHT", 0, (Skin.FOOTER_H - Kit.BUTTON_H) / 2) end
  self:Flow()
end

function P:Open(i)
  local m = Mail.Letter(i)
  if not m or Take.running then return end
  self.open = { i = i, n = num(GetInboxNumItems()), sender = m.sender, subject = m.subject }
  self.last = i
  self.letterPage.sf:SetVerticalScroll(0)
  PlaySound(SOUNDKIT and SOUNDKIT.IG_SPELLBOOK_OPEN or 829)
  self:Page()
end

function P:Close()
  if not self.open then return end
  self.last = self.open.i
  self.open, self.shown = nil, nil
  self:Page()
end

--------------------------------------------------------------------------
-- Send page
--------------------------------------------------------------------------

local function sending() return _G.SendMailFrame ~= nil and _G.SendMailFrame:IsVisible() end

function P:StopTyping(but)
  for _, x in ipairs(self.fields) do
    if x ~= but and x.box:HasFocus() then x.box:ClearFocus() end
  end
end

function P:Typing()
  for _, x in ipairs(self.fields) do if x.box:HasFocus() then return x end end
end

-- who to write to without a keyboard: your characters, friends and guild
-- members who are online
local function names()
  local items, seen = {}, { [UnitName("player") or ""] = true }
  local function group(title, list)
    local first = true
    for _, name in ipairs(list) do
      if not seen[name] then
        seen[name] = true
        if first then items[#items + 1] = { text = title, isTitle = true }; first = false end
        items[#items + 1] = { text = name, func = function()
          _G.SendMailNameEditBox:SetText(name)
          P:StopTyping()
        end }
      end
    end
  end
  local mine = {}
  for _, c in ipairs(ns.Inventory.Characters() or {}) do if c.name and #mine < 10 then mine[#mine + 1] = c.name end end
  group("Your characters", mine)
  local friends = {}
  local fl = C_FriendList
  for i = 1, fl and fl.GetNumFriends and num(fl.GetNumFriends()) or 0 do
    local f = fl.GetFriendInfoByIndex(i)
    if f and f.connected and f.name and #friends < 8 then friends[#friends + 1] = f.name end
  end
  group("Friends online", friends)
  local guild = {}
  if IsInGuild and IsInGuild() and GetNumGuildMembers then
    for i = 1, num(GetNumGuildMembers()) do
      local name, _, _, _, _, _, _, _, online = GetGuildRosterInfo(i)
      if name and online and #guild < 8 then guild[#guild + 1] = Ambiguate and Ambiguate(name, "none") or name end
    end
  end
  group("Guild online", guild)
  return items
end

local MONEY_STEPS = { 1, 5, 10, 50 }

local function amounts(box, unit, max)
  local items = {}
  for _, v in ipairs(MONEY_STEPS) do
    items[#items + 1] = { text = "+" .. v .. " " .. unit, keepOpen = true, func = function()
      local now = tonumber(Plain(box:GetText()) or "") or 0
      box:SetText(tostring(max and math.min(max, now + v) or now + v))
    end }
  end
  items[#items + 1] = { divider = true }
  items[#items + 1] = { text = "Clear", func = function() box:SetText("") end }
  return items
end

-- an unseen frame of ours over one of Blizzard's widgets
local function proxy(over, actions, usable)
  local x = CreateFrame("Frame", nil, P.sendPage)
  x:SetAllPoints(over)
  x.over, x.usable = over, usable
  x.padInfo = true
  x.padActions = actions
  x.padFocus = function(s) P:StopTyping(s) end
  P.proxies[#P.proxies + 1] = x
  return x
end

-- a field to type in; menu(): what Y offers
local function field(box, over, word, menu)
  if not box then return end
  local x
  x = proxy(over or box, function()
    if box:HasFocus() then return { PAD1 = { "Done", function() box:ClearFocus() end } } end
    local out = { PAD1 = { "Type", function() box:SetFocus() end } }
    if menu then
      out.PAD4 = { word, function()
        local items = menu()
        if #items == 0 then return ns:Print("Mail: nobody to suggest.") end
        Kit:Menu(x, items, { width = 180 })
      end }
    end
    return out
  end)
  x.box = box
  P.fields[#P.fields + 1] = x
  return x
end

local function slot(b)
  local id = b:GetID()
  local x = proxy(b, function()
    if GetCursorInfo() == "item" then return { PAD1 = { "Place", function() ClickSendMailItemButton(id) end } } end
    if HasSendMailItem(id) then return { PAD1 = { "Remove", function() ClickSendMailItemButton(id, true) end } } end
    return {}
  end)
  x:SetScript("OnEnter", function(s)
    tipFor(s)
    if HasSendMailItem(id) then
      GameTooltip:SetSendMailItem(id)
    else
      GameTooltip:SetText("Attach an item", Theme:Color("text"))
      local r, g, bl = Theme:Color("textSecondary")
      GameTooltip:AddLine("Go to your bags (" .. ns.Gamepad:GlyphMarkup("PADRTRIGGER", 20, 12) .. ") and press "
        .. ns.Gamepad:GlyphMarkup("PAD3", 20, 12) .. " on it.", r, g, bl, true)
    end
    GameTooltip:Show()
  end)
  x:SetScript("OnLeave", function() GameTooltip:Hide() end)
end

local function radio(cb)
  if not cb then return end
  proxy(cb, function()
    return cb:GetChecked() and {} or { PAD1 = { "Select", function() cb:Click() end } }
  end, function() return cb:IsEnabled() end)
end

function P:BuildSend()
  self.sendPage = CreateFrame("Frame", nil, self.ui)
  self.sendPage:SetAllPoints()
  self.sendPage:Hide()
  self.proxies, self.fields = {}, {}
  local send = _G.SendMailFrame
  self.to = field(_G.SendMailNameEditBox, nil, "Names", names)
  field(_G.SendMailSubjectEditBox)
  self.body = field(_G.SendMailBodyEditBox, send and send.skinBodyArea)
  for i = 1, (ATTACHMENTS_MAX_SEND or 12) do
    local b = _G["SendMailAttachment" .. i]
    if b then slot(b) end
  end
  radio(_G.SendMailSendMoneyButton)
  radio(_G.SendMailCODButton)
  local function money(name, unit, max)
    local box = _G[name]
    if box then field(box, nil, "Amount", function() return amounts(box, unit, max) end) end
  end
  money("SendMailMoneyGold", "gold")
  money("SendMailMoneySilver", "silver", 99)
  money("SendMailMoneyCopper", "copper", 99)
end

-- Blizzard shows the attachment rows it needs and turns COD on with an item
function P:SyncProxies()
  for _, x in ipairs(self.proxies) do
    x:SetShown(x.over:IsShown() and (not x.usable or x.usable()) and true or false)
  end
end

-- the send page came up through Reply: name and subject
function P:FillReply()
  local r = self.replying
  self.replying = nil
  if not (r and sending()) then return end
  _G.SendMailNameEditBox:SetText(r.sender)
  local prefix = (MAIL_REPLY_PREFIX or "RE:") .. " "
  local s = r.subject
  if s:sub(1, #prefix) ~= prefix then s = prefix .. s end
  _G.SendMailSubjectEditBox:SetText(s)
  self:StopTyping()
  if self.body then self.walk:Focus(self.body) end
end

-- the secure button behind Reply: it presses Blizzard's send tab
function P:BuildReplyKey()
  local tab = _G.MailFrameTab2
  if self.replyKey or not tab then return end
  local b = CreateFrame("Button", "ShardsMailReplyButton1", UIParent, "SecureActionButtonTemplate")
  b:SetSize(1, 1)
  b:EnableMouse(false)
  b:RegisterForClicks("AnyUp", "AnyDown")
  b:SetAttribute("type", "click")
  b:SetAttribute("clickbutton", tab)
  b:HookScript("PreClick", function()
    local m = P.open and P.shown
    if m then P.replying = { sender = m.sender, subject = m.subject } end
  end)
  b:HookScript("PostClick", function() ns:SafeCall("Mail:reply", P.FillReply, P) end)
  self.replyKey = b
end

--------------------------------------------------------------------------
-- Pages and keys
--------------------------------------------------------------------------

-- show the page that is up now; a new page starts at its first element
function P:Page()
  if not self.walk then return end
  local page = sending() and "send" or self.open and "letter" or "inbox"
  self.inboxPage:SetShown(page == "inbox")
  self.letterPage:SetShown(page == "letter")
  self.sendPage:SetShown(page == "send")
  if page == "send" then self:SyncProxies() else self:StopTyping() end
  if page ~= self.page then
    self.page = page
    self.walk:Reset()
  end
  if page == "letter" then self:Refresh() elseif page == "inbox" then I:Fill() end
end

-- the mailbox changed: the open letter anew, or back to the list when it is gone
function P:Refresh()
  if not (self.open and self.letterPage:IsVisible()) then return end
  local m = holds(self.open)
  if m then self:FillLetter(m) else self:Close() end
end

function P:Items()
  if self.page == "send" then return self.proxies end
  if self.page == "inbox" then return I.list and I.list.rows or {} end
  local p, out = self.letterPage, {}
  if p.hasText then out[1] = p.reader end
  for _, t in ipairs(p.tiles) do out[#out + 1] = t end
  out[#out + 1] = p.discard
  out[#out + 1] = p.reply
  return out
end

function P:First()
  if self.page == "send" then return self.to end
  if self.page == "inbox" then return self:FirstRow() end
  local p = self.letterPage
  if p.hasText then return p.reader end
  local t = p.tiles[1]
  return t and t:IsShown() and t or p.reply:IsShown() and p.reply or p.discard
end

function P:Actions()
  if self.page == "send" then return nil end -- X is Blizzard's Send (secure)
  if Take.running then return { PAD3 = { "Stop", function() Take:Stop() end } } end
  if self.page == "letter" then
    local m = self.shown
    if m and takeable(m) then return { PAD3 = { "Take all", function() self:Do(function(i) Take:Start(i) end) end } } end
  elseif I.canTake then
    return { PAD3 = { "Take all", function() Take:Start() end } }
  end
end

function P:Setup(mf)
  if self.walk then return end
  local blizzInbox, send = _G.InboxFrame, _G.SendMailFrame
  self.ui = CreateFrame("Frame", nil, mf)
  self.ui:SetAllPoints()
  self.ui:SetFrameLevel(mf:GetFrameLevel() + 12)

  -- the list moves to our page (its tooltips must belong to ours)
  self.inboxPage = CreateFrame("Frame", nil, self.ui)
  self.inboxPage:SetAllPoints()
  local list = I.list
  list:SetParent(self.inboxPage)
  list:SetFrameLevel(self.inboxPage:GetFrameLevel() + 1)
  list.summary:SetParent(self.inboxPage)
  list.summary:SetPoint("RIGHT", mf, "BOTTOMRIGHT", -Skin.PAD, Skin.FOOTER_H / 2)
  if Take.button then Take.button:Hide() end -- X, in the hint bar
  self:BuildLetter(mf)
  self:BuildSend()

  self.walk = ns.Pad:Attach(mf, {
    drive = "ours",
    ui = self.ui,
    items = function() return self:Items() end,
    first = function() return self:First() end,
    actions = function() return self:Actions() end,
    free = { "PADLSHOULDER", "PADRSHOULDER" }, -- Blizzard's own tab keys
    hints = function()
      return frameShown("MailFrameTab2") and { PADLSHOULDER = "", PADRSHOULDER = "Tabs" } or nil
    end,
    back = function()
      local x = self:Typing()
      if x then return function() x.box:ClearFocus() end, "Done" end
      if self.page == "letter" then return function() self:Close() end, "Inbox" end
    end,
    covers = function()
      local out = {}
      for _, f in ipairs({ blizzInbox, send }) do
        out[#out + 1] = f
        for _, c in ipairs({ f:GetChildren() }) do out[#out + 1] = c end
      end
      return out
    end,
    secure = {
      PAD1 = { label = "Reply", match = function(cur) return cur == self.letterPage.reply and self:CanReply() end,
        target = function() return self.replyKey end },
      PAD4 = { label = "Reply", match = function() return self.page == "letter" and self:CanReply() end,
        target = function() return self.replyKey end },
      PAD3 = { label = "Send",
        match = function() return self.page == "send" and sending() and _G.SendMailMailButton:IsEnabled() end,
        target = function() return _G.SendMailMailButton end },
    },
    closeButton = function() return mf.CloseButton or _G.MailFrameCloseButton end,
  })
  ns:RunAfterCombat(function() self:BuildReplyKey() end)

  for _, w in ipairs({ blizzInbox.PageTurnIndicatorLeft, blizzInbox.PageTurnIndicatorRight }) do ns.Pad:Quiet(w) end
  -- With B and X on the hint bar the send page needs no buttons (alpha only: X
  -- presses Blizzard's Send)
  ns.Pad:Quiet(_G.SendMailMailButton)
  ns.Pad:Quiet(_G.SendMailCancelButton)

  -- Blizzard's hint rows: one per page, on the page itself, not on the window
  local function quietHints()
    for _, w in ipairs({ blizzInbox, send, _G.OpenMailFrame }) do
      ns.Pad:Quiet(w.gamepadFooter and w.gamepadFooter.inputLegend)
    end
  end
  quietHints()
  mf:HookScript("OnShow", quietHints) -- (built when its gamepad UI starts)

  local function page() quietHints(); ns:SafeCall("Mail:page", P.Page, P) end
  blizzInbox:HookScript("OnShow", page)
  -- Blizzard starts typing the name at once; with a pad A does that
  send:HookScript("OnShow", function() page(); P:StopTyping() end)
  send:HookScript("OnHide", page)
  if _G.SendMailFrame_Reset then
    hooksecurefunc("SendMailFrame_Reset", function() P:StopTyping(); if P.page == "send" then P.walk:Reset() end end)
  end
  if _G.SendMailFrame_Update then
    hooksecurefunc("SendMailFrame_Update", function() ns:SafeCall("Mail:slots", P.SyncProxies, P) end)
  end
  mf:HookScript("OnHide", function()
    P.open, P.shown, P.replying, P.last, P.page = nil, nil, nil, nil, nil
    P.walk:Reset()
  end)
  self:Page()
end
