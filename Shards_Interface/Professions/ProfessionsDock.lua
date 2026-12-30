local ns = Shards -- the core's namespace (this file is part of a load-on-demand pack)

-- Where reagents are bought, the queue's shopping list comes along
-- (module "Professions", prototype canvas "Shards professions window"):
--
--   merchant strip   under the merchant window when it sells reagents your
--                    queue is missing: what and how many, Buy missing
--   Auction House    a 300 px panel docked to the Auction House's right edge:
--                    Shopping (still missing first, have / need, a search
--                    button per reagent; the queue below) and Recipes (any
--                    profession you saved: open one to see its reagents and
--                    search them, Add 1 to queue); Search next in the footer
--
-- Searching fills the Auction House's own search box and starts its own
-- search; buying stays in Blizzard's buy frame.

local Theme, Kit = ns.Theme, ns.Kit
local Plain = ns.Compat.Plain
local D = ns.ProfData

local Dock = { tab = "shop", query = "", open = nil }
ns.ProfDock = Dock

local PANEL_W, HEAD_H, TAB_H, FOOT_H, LINE = 300, 32, 38, 44, 34
local GLASS = [[Interface\Common\UI-Searchbox-Icon]]
local QUESTION = [[Interface\Icons\INV_Misc_QuestionMark]]

local function setting(key)
  local m = Dock.module
  if not (m and m.enabled ~= false and m.db) then return false end
  return m.db[key] ~= false
end

-- Gamepad / Handheld: these sit in Blizzard's own windows, so its navigation
-- drives them (docs/PAD_FLOW.md): rows are single buttons, long lists go by page

local function bg(parent, key)
  local t = parent:CreateTexture(nil, "BACKGROUND")
  t:SetAllPoints()
  Theme:Paint(t, function(x) x:SetColorTexture(Theme:Color(key)) end)
  return t
end

--------------------------------------------------------------------------
-- Merchant strip
--------------------------------------------------------------------------

function Dock:Strip()
  if self.strip or not MerchantFrame then return self.strip end
  local s = CreateFrame("Frame", nil, MerchantFrame, "BackdropTemplate")
  s:SetHeight(40)
  s:SetPoint("TOPLEFT", MerchantFrame, "BOTTOMLEFT", 0, -4)
  s:SetPoint("TOPRIGHT", MerchantFrame, "BOTTOMRIGHT", 0, -4)
  Kit:Panel(s, "panel")
  s.buy = Kit:Button(s, "Buy missing", "primary", function()
    ns:SafeCall("Professions:buy", D.BuyMissing, D)
    C_Timer.After(0.5, function() Dock:Refresh() end)
  end)
  s.buy:SetPoint("RIGHT", -8, 0)
  s.text = Theme:CreateFontString(s, 12, "OVERLAY", nil, "medium")
  s.text:SetPoint("LEFT", 12, 0)
  s.text:SetPoint("RIGHT", s.buy, "LEFT", -10, 0)
  s.text:SetJustifyH("LEFT")
  s.text:SetWordWrap(false)
  s.text:SetTextColor(Theme:Color("tooltipBody"))
  s:Hide()
  self.strip = s
  return s
end

function Dock:FillStrip()
  local open = MerchantFrame and MerchantFrame:IsShown()
  if not open then if self.strip then self.strip:Hide() end; return end
  if not setting("merchantStrip") then if self.strip then self.strip:Hide() end; return end
  local want, cost = D:MerchantOffers()
  local s = self:Strip()
  if not s then return end
  if not want or #want == 0 then s:Hide(); return end
  local parts = {}
  for _, w in ipairs(want) do table.insert(parts, (D:ItemName(w.itemID) or "?") .. " x" .. w.n) end
  s.text:SetText(Theme:Escape("warning") .. "For your queue:|r " .. table.concat(parts, ", "))
  s.buy:SetLabel("Buy · " .. Kit:Money(cost, 11))
  s:Show()
end

--------------------------------------------------------------------------
-- Auction House panel
--------------------------------------------------------------------------

local function paintRow(b)
  b.bg:SetColorTexture(Theme:Color((b.on or b.hover) and "rowHover" or "row"))
end

function Dock:Row(parent)
  local b = CreateFrame("Button", nil, parent)
  b:SetHeight(LINE - 2)
  b.bg = b:CreateTexture(nil, "BACKGROUND")
  b.bg:SetAllPoints()
  b.slot = Kit:ItemSlot(b, 22)
  b.slot:SetPoint("LEFT", 5, 0)
  b.find = Kit:IconButton(b, GLASS, nil, nil, function(self)
    if self.itemID then Dock:Search(self.itemID) end
  end, 24)
  b.find:SetPoint("RIGHT", -4, 0)
  b.note = Theme:CreateFontString(b, 11, "OVERLAY", nil, "semibold")
  b.note:SetPoint("RIGHT", b.find, "LEFT", -6, 0)
  b.note:SetJustifyH("RIGHT")
  b.name = Theme:CreateFontString(b, 12, "OVERLAY", nil, "semibold")
  b.name:SetPoint("TOPLEFT", b.slot, "TOPRIGHT", 8, 1)
  b.name:SetPoint("RIGHT", b.note, "LEFT", -6, 0)
  b.name:SetJustifyH("LEFT")
  b.name:SetWordWrap(false)
  b.sub = Theme:CreateFontString(b, 10, "OVERLAY", nil, "medium")
  b.sub:SetPoint("TOPLEFT", b.name, "BOTTOMLEFT", 0, -1)
  b.sub:SetPoint("RIGHT", b.note, "LEFT", -6, 0)
  b.sub:SetJustifyH("LEFT")
  b.sub:SetWordWrap(false)
  b.header = Theme:CreateFontString(b, 11, "OVERLAY", nil, "semibold")
  b.header:SetPoint("BOTTOMLEFT", 4, 6)
  b.add = Kit:Button(b, "Add 1 to queue", "secondary", function(self)
    if self.recipe then
      D:QueueAdd(self.recipe.id, self.line, 1)
      Dock.flash = "Queued " .. self.recipe.name
      Dock:Refresh()
    end
  end)
  b.add:SetPoint("LEFT", 12, 0); b.add:SetPoint("RIGHT", -4, 0)
  Theme:Paint(b, paintRow)
  b:SetScript("OnEnter", function(self)
    if not self.hoverable then return end
    self.hover = true; paintRow(self)
    if self.link then self.tipHow = ns.Hint:ShowLink(self, self.link) end
  end)
  b:SetScript("OnLeave", function(self)
    self.hover = false; paintRow(self)
    ns.Hint:HideLink(self, self.tipHow)
    self.tipHow = nil
  end)
  b:SetScript("OnClick", function(self) Dock:RowClick(self) end)
  return b
end

function Dock:RowClick(row)
  if row.link and IsModifiedClick() and HandleModifiedItemClick then return HandleModifiedItemClick(row.link) end
  if row.toggle then
    self.open = self.open ~= row.toggle and row.toggle or nil
    self:Refresh()
  elseif row.itemID then
    self:Search(row.itemID)
  end
end

function Dock:Panel()
  local ah = _G.AuctionHouseFrame
  if self.panel or not ah then return self.panel end
  local p = CreateFrame("Frame", nil, ah, "BackdropTemplate")
  p:SetWidth(PANEL_W)
  p:SetPoint("TOPLEFT", ah, "TOPRIGHT", 2, 0)
  p:SetPoint("BOTTOMLEFT", ah, "BOTTOMRIGHT", 2, 0)
  p:EnableMouse(true)
  Kit:Panel(p, "panel")
  self.panel = p

  -- header: which profession
  p.prof = Kit:Dropdown(p, PANEL_W - 52, function() return Dock:ProfMenu() end, function() return Dock:ProfLabel() end)
  p.prof:SetPoint("TOPLEFT", 8, -4)
  p.hide = Kit:CloseButton(p, function() Dock.hidden = true; p:Hide(); Dock:ShowTab() end)
  p.hide:SetPoint("TOPRIGHT", -4, -4)
  p.hide:HookScript("OnEnter", function(b) ns.Hint:Show(b, "Hide the panel", "Shopping list brings it back.") end)
  p.hide:HookScript("OnLeave", function(b) ns.Hint:Hide(b) end)
  local l1 = Kit:Divider(p)
  l1:SetPoint("TOPLEFT", 0, -HEAD_H); l1:SetPoint("TOPRIGHT", 0, -HEAD_H)

  -- tabs
  p.tabs = {}
  local prev
  for _, def in ipairs({ { "shop", "Shopping" }, { "recipes", "Recipes" } }) do
    local t = CreateFrame("Button", nil, p)
    t:SetHeight(30)
    t.key, t.label = def[1], def[2]
    t.text = Theme:CreateFontString(t, 12, "OVERLAY", nil, "semibold")
    t.text:SetPoint("CENTER")
    t.line = t:CreateTexture(nil, "OVERLAY")
    t.line:SetHeight(2)
    t.line:SetPoint("BOTTOMLEFT", 8, 0); t.line:SetPoint("BOTTOMRIGHT", -8, 0)
    t:SetScript("OnClick", function(self) Dock.tab = self.key; Dock:Refresh() end)
    t:SetScript("OnEnter", function(self) self.hover = true; Dock:PaintTabs() end)
    t:SetScript("OnLeave", function(self) self.hover = false; Dock:PaintTabs() end)
    if prev then t:SetPoint("LEFT", prev, "RIGHT", 0, 0) else t:SetPoint("TOPLEFT", 4, -HEAD_H - 4) end
    prev = t
    table.insert(p.tabs, t)
  end
  p.flash = Theme:CreateFontString(p, 11, "OVERLAY", nil, "semibold")
  p.flash:SetPoint("TOPRIGHT", -10, -HEAD_H - 14)
  p.flash:SetTextColor(Theme:Color("success"))
  local l2 = Kit:Divider(p)
  l2:SetPoint("TOPLEFT", 0, -HEAD_H - TAB_H); l2:SetPoint("TOPRIGHT", 0, -HEAD_H - TAB_H)

  -- search (Recipes)
  local eb = CreateFrame("EditBox", nil, p)
  eb:SetHeight(26)
  eb:SetPoint("TOPLEFT", 8, -HEAD_H - TAB_H - 8)
  eb:SetPoint("TOPRIGHT", -8, -HEAD_H - TAB_H - 8)
  eb:SetAutoFocus(false)
  eb:SetFont(Theme:Font("medium"), Theme:TextSize(12), "")
  eb:SetTextColor(Theme:Color("text"))
  eb:SetTextInsets(24, 6, 0, 0)
  eb.bg = bg(eb, "raised")
  eb.glass = eb:CreateTexture(nil, "ARTWORK")
  eb.glass:SetSize(12, 12)
  eb.glass:SetPoint("LEFT", 7, 0)
  eb.glass:SetTexture(GLASS)
  eb.glass:SetVertexColor(0.6, 0.6, 0.6)
  eb.hint = Theme:CreateFontString(eb, 12, "OVERLAY", nil, "medium")
  eb.hint:SetPoint("LEFT", 24, 0)
  eb.hint:SetTextColor(Theme:Color("textMuted"))
  eb.hint:SetText("Search recipes or reagents")
  eb:SetScript("OnEscapePressed", function(self) self:SetText(""); self:ClearFocus() end)
  eb:SetScript("OnEnterPressed", eb.ClearFocus)
  eb:SetScript("OnTextChanged", function(self)
    local t = self:GetText() or ""
    self.hint:SetShown(t == "")
    if t == Dock.query then return end
    Dock.query = t
    Dock.list.offset = 0
    Dock:Soon()
  end)
  p.search = eb

  -- list
  local list = CreateFrame("Frame", nil, p)
  list:SetPoint("BOTTOMLEFT", 8, FOOT_H + 6)
  list:SetPoint("BOTTOMRIGHT", -6, FOOT_H + 6)
  list:EnableMouseWheel(true)
  list.rows, list.offset = {}, 0
  list:SetScript("OnMouseWheel", function(self, delta)
    self.offset = math.max(0, math.min(self.maxOffset or 0, self.offset - delta * 2))
    Dock:FillList()
  end)
  list:SetScript("OnSizeChanged", function() Dock:FillList() end)
  list.empty = Kit:Text(list, "muted")
  list.empty:SetPoint("TOPLEFT", 4, -12)
  list.empty:SetPoint("RIGHT", -4, 0)
  list.empty:SetJustifyH("LEFT")
  self.list = list

  -- footer
  local ft = CreateFrame("Frame", nil, p)
  ft:SetPoint("BOTTOMLEFT"); ft:SetPoint("BOTTOMRIGHT")
  ft:SetHeight(FOOT_H)
  local l3 = Kit:Divider(ft)
  l3:SetPoint("TOPLEFT"); l3:SetPoint("TOPRIGHT")
  ft.next = Kit:Button(ft, "Search next", "primary", function() Dock:SearchNext() end)
  ft.next:SetPoint("RIGHT", -8, 0)
  ft.text = Theme:CreateFontString(ft, 12, "OVERLAY", nil, "semibold")
  ft.text:SetPoint("LEFT", 12, 0)
  ft.text:SetPoint("RIGHT", ft.next, "LEFT", -8, 0)
  ft.text:SetJustifyH("LEFT")
  ft.text:SetWordWrap(false)
  p.footer = ft

  -- the small tab that brings a hidden panel back
  local tab = Kit:Button(ah, "Shopping list", "secondary", function()
    Dock.hidden = nil
    Dock:Refresh()
  end)
  tab:SetPoint("TOPLEFT", ah, "TOPRIGHT", 2, -40)
  tab:Hide()
  p.reopen = tab
  return p
end

function Dock:ShowTab()
  if self.panel then self.panel.reopen:SetShown(self.hidden and setting("auctionDock") and true or false) end
end

function Dock:PaintTabs()
  local p = self.panel
  for _, t in ipairs(p.tabs) do
    local on = t.key == self.tab
    local label = t.label
    if t.key == "shop" then label = label .. "  " .. Theme:Escape("textMuted") .. D:Missing() .. "|r" end
    t.text:SetText(label)
    t.text:SetTextColor(Theme:Color((on or t.hover) and "text" or "textSecondary"))
    t:SetWidth((Plain(t.text:GetStringWidth()) or 60) + 20)
    t.line:SetColorTexture(Theme:Color("primary"))
    t.line:SetShown(on)
  end
end

-- the profession the Recipes tab shows (any you saved)
function Dock:Profs()
  local me = D:Store()
  local list = {}
  for line, p in pairs(me and me.profs or {}) do
    if p.recipes and #p.recipes > 0 then table.insert(list, { line = line, p = p }) end
  end
  table.sort(list, function(a, b) return (a.p.name or "") < (b.p.name or "") end)
  return list
end

function Dock:CurrentProf()
  local list = self:Profs()
  for _, e in ipairs(list) do if e.line == self.line then return e end end
  self.line = list[1] and list[1].line
  return list[1]
end

function Dock:ProfLabel()
  local e = self:CurrentProf()
  if not e then return "Open a profession once" end
  return (e.p.name or "?") .. " · " .. (e.p.rank or 0)
end

function Dock:ProfMenu()
  local items = {}
  for _, e in ipairs(self:Profs()) do
    table.insert(items, { text = (e.p.name or "?") .. " · " .. (e.p.rank or 0), icon = e.p.icon,
      checked = function() return Dock.line == e.line end,
      func = function() Dock.line, Dock.open = e.line, nil; Dock.list.offset = 0; Dock:Refresh() end })
  end
  if #items == 0 then table.insert(items, { text = "Open a profession once to see it here", disabled = true }) end
  return items
end

-- the lines of the tab shown
function Dock:Lines()
  local lines = {}
  if self.tab == "shop" then
    for _, s in ipairs(D:Shopping()) do table.insert(lines, { shop = s }) end
    local q = D:Queue()
    if #q > 0 then
      table.insert(lines, { header = "FOR THE QUEUE" })
      for _, e in ipairs(q) do table.insert(lines, { queue = e }) end
    end
    return lines
  end
  local e = self:CurrentProf()
  local q = (self.query or ""):lower()
  local DIFF = D.DIFF
  local recipes = {}
  for _, r in ipairs(e and e.p.recipes or {}) do
    local match = q == "" or r.name:lower():find(q, 1, true)
    if not match then
      for _, u in ipairs(r.uses or {}) do
        local n = D:ItemName(u[1])
        if n and n:lower():find(q, 1, true) then match = true; break end
      end
    end
    if match then table.insert(recipes, r) end
  end
  table.sort(recipes, function(a, b)
    if (a.diff or 3) ~= (b.diff or 3) then return (a.diff or 3) < (b.diff or 3) end
    return a.name < b.name
  end)
  for _, r in ipairs(recipes) do
    table.insert(lines, { recipe = r, line = e.line, diff = DIFF[r.diff or 3] })
    if self.open == r.id then
      for _, u in ipairs(r.uses or {}) do table.insert(lines, { use = u }) end
      table.insert(lines, { add = r, line = e.line })
    end
  end
  return lines
end

function Dock:SetRow(b, l)
  b:Show()
  b.on, b.link, b.itemID, b.toggle, b.hoverable = nil, nil, nil, nil, true
  b.find.itemID = nil
  b.slot:Show(); b.name:Show(); b.sub:Show(); b.note:Show(); b.find:Show(); b.bg:Show()
  b.header:Hide(); b.add:Hide()
  b.slot:ClearAllPoints(); b.slot:SetPoint("LEFT", 5, 0)
  b:SetAlpha(1)
  if l.header then
    b.hoverable = false
    b.slot:Hide(); b.name:Hide(); b.sub:Hide(); b.note:Hide(); b.find:Hide(); b.bg:Hide()
    b.header:SetText(l.header); b.header:SetTextColor(Theme:Color("textSecondary")); b.header:Show()
    return
  end
  if l.add then
    b.hoverable = false
    b.slot:Hide(); b.name:Hide(); b.sub:Hide(); b.note:Hide(); b.find:Hide(); b.bg:Hide()
    b.add.recipe, b.add.line = l.add, l.line
    b.add:Show()
    return
  end
  if l.shop then
    local s = l.shop
    b.itemID, b.find.itemID = s.itemID, s.itemID
    b.link = D:ItemLink(s.itemID)
    b.slot:SetItem(D:ItemIcon(s.itemID) or QUESTION)
    b.name:SetText(D:ItemName(s.itemID) or "...")
    b.name:SetTextColor(Theme:Color("text"))
    local sub, key
    if s.missing == 0 then sub, key = "Covered", "success"
    elseif self.sells and self.sells[s.itemID] then sub, key = "A merchant sells it", "warning"
    elseif s.bank > 0 then sub, key = s.missing .. " to buy · " .. s.bank .. " in bank", "textSecondary"
    else sub, key = s.missing .. " to buy" .. (s.alt and (" · " .. s.alt) or ""), "textSecondary" end
    b.sub:SetText(sub); b.sub:SetTextColor(Theme:Color(key))
    b.note:SetText(s.have .. " / " .. s.need)
    b.note:SetTextColor(Theme:Color(s.missing > 0 and "danger" or "success"))
    b.on = self.searched == s.itemID
    b:SetAlpha(s.missing > 0 and 1 or 0.55)
  elseif l.queue then
    local e = l.queue
    local r = D:Recipe(e.id)
    b.hoverable = false
    b.slot:SetItem(r and r.icon or QUESTION)
    b.name:SetText((r and r.name or "?") .. Theme:Escape("textMuted") .. "  x" .. e.n)
    b.name:SetTextColor(Theme:Color("text"))
    local can = r and D:Craftable(r, false) or 0
    b.sub:SetText(can >= e.n and "Ready" or (can .. " of " .. e.n .. " ready"))
    b.sub:SetTextColor(Theme:Color(can >= e.n and "success" or "warning"))
    b.note:SetText("")
    b.find:Hide()
  elseif l.recipe then
    local r = l.recipe
    b.toggle = r.id
    b.link = r.out and D:ItemLink(r.out)
    b.slot:SetItem(r.icon or QUESTION)
    b.name:SetText(r.name)
    b.name:SetTextColor(l.diff.rgb[1], l.diff.rgb[2], l.diff.rgb[3])
    local n = D:Craftable(r, false)
    b.sub:SetText(#(r.uses or {}) .. " reagents" .. (n > 0 and (" · you can make " .. n) or ""))
    b.sub:SetTextColor(Theme:Color("textMuted"))
    b.note:SetText("")
    b.find:Hide()
    b.on = self.open == r.id
  elseif l.use then
    local id, need = l.use[1], l.use[2]
    local have = D:Bags(id)
    b.itemID, b.find.itemID = id, id
    b.link = D:ItemLink(id)
    b.slot:ClearAllPoints(); b.slot:SetPoint("LEFT", 17, 0)
    b.slot:SetItem(D:ItemIcon(id) or QUESTION)
    b.name:SetText(D:ItemName(id) or "...")
    b.name:SetTextColor(Theme:Color("text"))
    b.sub:SetText(need > 1 and ("x" .. need .. " a craft") or "")
    b.sub:SetTextColor(Theme:Color("textMuted"))
    b.note:SetText(have .. " / " .. need)
    b.note:SetTextColor(Theme:Color(have >= need and "textSecondary" or "danger"))
    b.on = self.searched == id
  end
  paintRow(b)
end

-- the line row k shows (ProfessionsDockPad.lua turns whole pages)
function Dock:LineAt(k) return self.lines[self.list.offset + k] end

function Dock:Clamp(list, visible)
  list.maxOffset = math.max(0, #self.lines - visible)
  list.offset = math.min(list.offset or 0, list.maxOffset)
end

function Dock:FillList()
  local list = self.list
  if not list or not self.lines then return end
  local h = Plain(list:GetHeight()) or 0
  local w = Plain(list:GetWidth()) or 0
  if h < LINE then return end
  local visible = math.floor(h / LINE)
  self:Clamp(list, visible)
  for k = 1, visible do
    local row = list.rows[k]
    if not row then
      row = self:Row(list)
      list.rows[k] = row
    end
    row:ClearAllPoints()
    row:SetPoint("TOPLEFT", list, "TOPLEFT", 0, -(k - 1) * LINE)
    row:SetWidth(w)
    local l = self:LineAt(k, visible)
    if l then self:SetRow(row, l) else row:Hide() end
  end
  for k = visible + 1, #list.rows do list.rows[k]:Hide() end
  local empty = ""
  if #self.lines == 0 then
    if self.tab == "shop" then empty = "Nothing to buy. Queue recipes in the profession window or on the Recipes tab."
    elseif not self:CurrentProf() then empty = "Open each profession once: its recipes show here."
    else empty = 'Nothing matches "' .. self.query .. '"' end
  end
  list.empty:SetText(empty)
  list.empty:SetWordWrap(true)
end

function Dock:Search(itemID)
  local ah = _G.AuctionHouseFrame
  local name = D:ItemName(itemID)
  if not (ah and ah.SearchBar and name) then return end
  self.searched = itemID
  if ah.SetDisplayMode and _G.AuctionHouseFrameDisplayMode and AuctionHouseFrameDisplayMode.Buy then
    pcall(ah.SetDisplayMode, ah, AuctionHouseFrameDisplayMode.Buy)
  end
  -- quotes: the exact name, not every item that contains it
  pcall(ah.SearchBar.SetSearchText, ah.SearchBar, '"' .. name .. '"')
  pcall(ah.SearchBar.StartSearch, ah.SearchBar)
  self:Refresh()
end

-- the next reagent still missing (merchant ones last: cheaper there)
function Dock:SearchNext()
  local ids, at = {}, 0
  for _, s in ipairs(D:Shopping()) do
    if s.missing > 0 and not (self.sells and self.sells[s.itemID]) then
      table.insert(ids, s.itemID)
      if s.itemID == self.searched then at = #ids end
    end
  end
  if #ids == 0 then return end
  self.tab = "shop"
  self:Search(ids[at % #ids + 1])
end

function Dock:FillPanel()
  local ah = _G.AuctionHouseFrame
  local on = ah and ah:IsShown() and setting("auctionDock")
  if not on then
    if self.panel then self.panel:Hide(); self.panel.reopen:Hide() end
    return
  end
  local p = self:Panel()
  if not p then return end
  if self.hidden then p:Hide(); self:ShowTab(); return end
  p.reopen:Hide()
  p:Show()
  -- what merchants sell (seen at merchants this session): the cheaper place
  self.sells = self.sells or {}
  p.prof:Refresh()
  self:PaintTabs()
  p.flash:SetText(self.flash or "")
  local recipes = self.tab == "recipes"
  p.search:SetShown(recipes and not self.noSearch)
  self.list:ClearAllPoints()
  self.list:SetPoint("TOPLEFT", p, "TOPLEFT", 8, -HEAD_H - TAB_H - (recipes and not self.noSearch and 42 or 8))
  self.list:SetPoint("BOTTOMRIGHT", p, "BOTTOMRIGHT", -6, FOOT_H + 6)
  self.lines = self:Lines()
  self:FillList()
  local missing = D:Missing()
  local ft = p.footer
  ft.text:SetText(missing > 0 and (missing .. " reagents still missing") or (#D:Queue() > 0 and "Everything for the queue is in your bags" or "Queue empty"))
  ft.text:SetTextColor(Theme:Color(missing > 0 and "warning" or (#D:Queue() > 0 and "success" or "textMuted")))
  ft.next:SetEnabled(missing > 0)
end

--------------------------------------------------------------------------
-- Wiring
--------------------------------------------------------------------------

function Dock:Refresh()
  ns:SafeCall("Professions:strip", self.FillStrip, self)
  ns:SafeCall("Professions:dock", self.FillPanel, self)
end

function Dock:Soon()
  if self.pending then return end
  self.pending = true
  C_Timer.After(0.1, function() Dock.pending = nil; Dock:Refresh() end)
end

function Dock:Enable(module)
  self.module = module
  if self.events then return end
  local ev = CreateFrame("Frame")
  for _, e in ipairs({ "MERCHANT_SHOW", "MERCHANT_UPDATE", "MERCHANT_CLOSED",
    "AUCTION_HOUSE_SHOW", "AUCTION_HOUSE_CLOSED" }) do
    pcall(ev.RegisterEvent, ev, e)
  end
  ev:SetScript("OnEvent", function(_, e)
    if e == "MERCHANT_SHOW" or e == "MERCHANT_UPDATE" then
      -- remember what this merchant sells (the AH panel points there)
      local _, _, sells = D:MerchantOffers()
      Dock.sells = Dock.sells or {}
      for id in pairs(sells or {}) do Dock.sells[id] = true end
    end
    if e == "AUCTION_HOUSE_SHOW" then Dock.flash = nil end
    if e == "AUCTION_HOUSE_CLOSED" then Dock.searched = nil end
    Dock:Soon()
  end)
  D:Watch(function()
    local ah = _G.AuctionHouseFrame
    if MerchantFrame:IsShown() or (ah and ah:IsShown()) then Dock:Soon() end
  end)
  self.events = ev
end
