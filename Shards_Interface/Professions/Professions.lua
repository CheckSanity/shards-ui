local ns = Shards -- the core's namespace (this file is part of a load-on-demand pack)

-- Professions: the profession window (Blizzard_Professions' ProfessionsFrame)
-- on the kit, after the prototype canvas "Shards professions window".
-- Blizzard's frame stays (it is the UI panel the game opens, closes and
-- Escape closes); its art and widgets are made invisible and ours sits on top:
--
--   title row   the profession, close
--   banner      at a merchant: what it sells that your queue is missing, Buy
--   rail        All, then each profession with a recipe window (a click opens
--               it: C_TradeSkillUI.OpenTradeSkill); a badge counts what you
--               can make now that still raises your skill
--   All         a card per profession (gathering and fishing too): rank, what
--               you can make, cooldowns, its spells to drag to your bars; other
--               characters' professions
--   list        recipes by category (fold a category with a click), names in
--               the skill-up colour, cooldown chip, how many you can make;
--               All / Can make / Skill-up chips, search by name or reagent
--   Recipe tab  what it makes, the skill-up colour (gray at N), reagents
--               have / need with where to get the rest (bank, merchant, other
--               character, Auction House); count, Queue, Create all, Create
--   Queue tab   the queue across professions and its shopping list; Create next
--   footer      skill bar, rank, the queue's state, Shopping list
--   theirs      with the addon ForeverRecipes on: Blizzard's own page, which that
--               addon builds on, in place of our list (M:ShowTheirs)
--
-- Crafting is the game's own call (C_TradeSkillUI.CraftRecipe) from our click.
-- Data and the saved recipes: ProfessionsData.lua. The merchant strip and the
-- Auction House panel: ProfessionsDock.lua.

local Theme, Kit, Skin = ns.Theme, ns.Kit, ns.Skin
local Plain = ns.Compat.Plain
local D = ns.ProfData

-- width, height; list: the list's width, the recipe pane has the rest (its buttons need ~385);
-- line: a row of the list with its 2 px gap; side: the pane's margins; gap: between reagents;
-- air: added between the pane's parts; card, fact: a profession's card, a line of text on it
local SIZE = {
  desktop = { 890, 680, list = 400, line = 36, side = 20, gap = 4, air = 2, card = 172, fact = 17 },
  handheld = { 860, 560, list = 360, line = 34, side = 18, gap = 2, air = 0, card = 156, fact = 15 },
}
local S = SIZE[ns.Input:Layout()] or SIZE.desktop

local TITLE_H, BANNER_H, TOOL_H, FOOT_H = 32, 44, 44, 44
local RAIL_W, LIST_W = 56, S.list
local LINE = S.line
local ICONS = [[Interface\AddOns\Shards\Media\Textures\Chat\]]
local QUESTION = [[Interface\Icons\INV_Misc_QuestionMark]]

local M = { view = "all", filter = "all", query = "", tab = "recipe", count = 1, closed = {} }
ns.ProfessionsView = M
M.size = S -- (ProfessionsPad.lua)
-- what the window says about using it (ProfessionsPad.lua has its own words)
M.words = {
  spells = "Drag the icon to your action bar",
  spell = "Drag it to your action bar",
  queueEmpty = "Queue is empty. Pick a recipe and press Queue.",
}

--------------------------------------------------------------------------
-- Small helpers
--------------------------------------------------------------------------

local function hexOf(r, g, b) return string.format("|cff%02x%02x%02x", r * 255, g * 255, b * 255) end

local function diffColor(diff)
  local d = D.DIFF[diff or 3] or D.DIFF[3]
  return d.rgb[1], d.rgb[2], d.rgb[3]
end

local function duration(sec)
  sec = math.max(0, math.floor(sec or 0))
  local d, h, m = math.floor(sec / 86400), math.floor(sec / 3600) % 24, math.floor(sec / 60) % 60
  if d > 0 then return d .. "d " .. h .. "h" end
  if h > 0 then return h .. "h " .. m .. "m" end
  return math.max(1, m) .. "m"
end
M.duration = duration

local function tierOf(max)
  return D.TIERS[max] or (max and max > 0 and ("Max " .. max)) or ""
end

local function bg(parent, key, layer)
  local t = parent:CreateTexture(nil, layer or "BACKGROUND")
  t:SetAllPoints()
  Theme:Paint(t, function(x) x:SetColorTexture(Theme:Color(key)) end)
  return t
end

-- a small dark tag
local function makeChip(parent)
  local c = CreateFrame("Frame", nil, parent)
  c:SetHeight(18)
  c.bg = bg(c, "raisedHover")
  c.text = Theme:CreateFontString(c, 10, "OVERLAY", nil, "semibold")
  c.text:SetPoint("CENTER")
  function c:Set(text, colorKey)
    if not text then self:SetWidth(1); self:Hide(); return end
    self.text:SetText(text)
    self.text:SetTextColor(Theme:Color(colorKey or "textSecondary"))
    self:SetWidth((Plain(self.text:GetStringWidth()) or 30) + 12)
    self:Show()
  end
  c:Hide()
  return c
end

local function sectionLabel(parent)
  local fs = Theme:CreateFontString(parent, 11, "OVERLAY", nil, "semibold")
  fs:SetTextColor(Theme:Color("textSecondary"))
  fs:SetJustifyH("LEFT")
  return fs
end

-- the item's tooltip (or a hint) on hover, Shift-click links it
local function hoverLink(f)
  f:HookScript("OnEnter", function(self)
    if self.link then self.tipHow = ns.Hint:ShowLink(self, self.link)
    elseif self.hintTitle then ns.Hint:Show(self, self.hintTitle, self.hintText) end
  end)
  f:HookScript("OnLeave", function(self)
    ns.Hint:HideLink(self, self.tipHow)
    self.tipHow = nil
    ns.Hint:Hide(self)
  end)
end

local function itemLink(itemID)
  return D:ItemLink(itemID) or ("item:" .. itemID)
end

-- a card: icon, name, a chip and a right-hand note
local function makeCard(parent, h, iconSize)
  local c = CreateFrame("Button", nil, parent)
  c:SetHeight(h)
  c.bg = c:CreateTexture(nil, "BACKGROUND")
  c.bg:SetAllPoints()
  local function paint(self) self.bg:SetColorTexture(Theme:Color(self.hover and "rowHover" or "row")) end
  Theme:Paint(c, paint)
  c:HookScript("OnEnter", function(self) self.hover = true; paint(self) end)
  c:HookScript("OnLeave", function(self) self.hover = false; paint(self) end)
  c.padInfo, c.padShape, c.padHome = true, "row", "detail" -- focus shows its tooltip
  c.slot = Kit:ItemSlot(c, iconSize)
  c.slot:SetPoint("LEFT", 4, 0)
  c.note = Theme:CreateFontString(c, 11, "OVERLAY", nil, "semibold")
  c.note:SetPoint("RIGHT", -10, 0)
  c.note:SetJustifyH("RIGHT")
  c.chip = makeChip(c)
  c.chip:SetPoint("RIGHT", c.note, "LEFT", -8, 0)
  c.name = Theme:CreateFontString(c, 12, "OVERLAY", nil, "semibold")
  c.name:SetPoint("LEFT", c.slot, "RIGHT", 8, 0)
  c.name:SetPoint("RIGHT", c.chip, "LEFT", -8, 0)
  c.name:SetJustifyH("LEFT")
  c.name:SetWordWrap(false)
  hoverLink(c)
  c:SetScript("OnClick", function(self)
    if self.link and HandleModifiedItemClick and IsModifiedClick() then HandleModifiedItemClick(self.link)
    elseif self.onClick then self:onClick() end
  end)
  return c
end

local function tabButton(parent, label, onClick)
  local c = CreateFrame("Button", nil, parent)
  c:SetHeight(30)
  c.label = label
  c.text = Theme:CreateFontString(c, 12, "OVERLAY", nil, "semibold")
  c.text:SetPoint("CENTER")
  c.line = c:CreateTexture(nil, "OVERLAY")
  c.line:SetHeight(2)
  c.line:SetPoint("BOTTOMLEFT", 8, 0)
  c.line:SetPoint("BOTTOMRIGHT", -8, 0)
  function c:Paint(on, text)
    self.text:SetText(text or self.label)
    self.text:SetTextColor(Theme:Color((on or self.hover) and "text" or "textSecondary"))
    self:SetWidth((Plain(self.text:GetStringWidth()) or 60) + 20)
    self.line:SetColorTexture(Theme:Color("primary"))
    self.line:SetShown(on and true or false)
    self.on = on
  end
  c:SetScript("OnEnter", function(self) self.hover = true; self:Paint(self.on, self.text:GetText()) end)
  c:SetScript("OnLeave", function(self) self.hover = false; self:Paint(self.on, self.text:GetText()) end)
  c:SetScript("OnClick", onClick)
  return c
end

M.TabButton = tabButton

local function statusBar(parent, h)
  local b = CreateFrame("StatusBar", nil, parent)
  b:SetHeight(h)
  b:SetStatusBarTexture(Theme.media.flat)
  b.bg = b:CreateTexture(nil, "BACKGROUND")
  b.bg:SetAllPoints()
  Theme:Paint(b, function(x)
    x.bg:SetColorTexture(Theme:Color("track"))
    x:SetStatusBarColor(Theme:Color("successFill"))
  end)
  b.value = Theme:CreateFontString(b, 10, "OVERLAY", nil, "semibold")
  b.value:SetPoint("CENTER")
  function b:Set(v, max)
    self:SetMinMaxValues(0, math.max(1, max or 1))
    self:SetValue(v or 0)
    self.value:SetText((v or 0) .. " / " .. (max or 0))
  end
  return b
end

--------------------------------------------------------------------------
-- The window
--------------------------------------------------------------------------

function M:Build(tf)
  local ui = CreateFrame("Frame", nil, tf)
  ui:SetAllPoints()
  ui:SetFrameLevel(tf:GetFrameLevel() + 200) -- over Blizzard's pages and the rows its lists make later
  ui:EnableMouse(true)
  self.ui = ui
  ui.bg = ui:CreateTexture(nil, "BACKGROUND", nil, -8)
  ui.bg:SetAllPoints()
  Theme:Paint(ui.bg, function(t)
    local r, g, b = Theme:Color("surface")
    t:SetColorTexture(r, g, b, 1)
  end)
  ns.Look:Ground(ui)

  ui.title = Kit:Text(ui, "title")
  ui.title:SetPoint("LEFT", ui, "TOPLEFT", 14, -TITLE_H / 2)
  ui.sub = Kit:Text(ui, "muted")
  ui.sub:SetPoint("LEFT", ui.title, "RIGHT", 6, 0)
  ui.close = Skin:OwnClose(tf, ui, -4, -4)
  -- whose recipe page, while an addon that builds on Blizzard's is on
  ui.theirs = tabButton(ui, "ForeverRecipes", function() M:WantTheirs(true) end)
  ui.theirs:SetPoint("TOPRIGHT", -36, -1)
  ui.ours = tabButton(ui, "Shards", function() M:WantTheirs(false) end)
  ui.ours:SetPoint("RIGHT", ui.theirs, "LEFT")
  local tline = Kit:Divider(ui)
  tline:SetPoint("TOPLEFT", 0, -TITLE_H); tline:SetPoint("TOPRIGHT", 0, -TITLE_H)

  -- merchant banner
  local bn = CreateFrame("Frame", nil, ui)
  bn:SetHeight(BANNER_H)
  bn:SetPoint("TOPLEFT", 0, -TITLE_H); bn:SetPoint("TOPRIGHT", 0, -TITLE_H)
  bn.bg = bn:CreateTexture(nil, "BACKGROUND")
  bn.bg:SetAllPoints()
  Theme:Paint(bn.bg, function(t) local r, g, b = Theme:Color("warning"); t:SetColorTexture(r, g, b, 0.08) end)
  bn.buy = Kit:Button(ui, "Buy missing", "primary", function()
    ns:SafeCall("Professions:buy", D.BuyMissing, D)
    M.flash = "Bought from the merchant"
    C_Timer.After(0.5, function() M:Refresh() end)
  end)
  bn.buy:SetParent(bn)
  bn.buy:SetPoint("RIGHT", -12, 0)
  bn.text = Theme:CreateFontString(bn, 12, "OVERLAY", nil, "medium")
  bn.text:SetPoint("LEFT", 14, 0)
  bn.text:SetPoint("RIGHT", bn.buy, "LEFT", -12, 0)
  bn.text:SetJustifyH("LEFT")
  bn.text:SetWordWrap(false)
  local bline = Kit:Divider(bn)
  bline:SetPoint("BOTTOMLEFT"); bline:SetPoint("BOTTOMRIGHT")
  bn:Hide()
  ui.banner = bn

  -- body: everything between the title row (or banner) and the footer
  local body = CreateFrame("Frame", nil, ui)
  body:SetPoint("BOTTOMLEFT", 0, FOOT_H); body:SetPoint("BOTTOMRIGHT", 0, FOOT_H)
  ui.body = body

  -- rail
  local rail = CreateFrame("Frame", nil, body)
  rail:SetPoint("TOPLEFT"); rail:SetPoint("BOTTOMLEFT")
  rail:SetWidth(RAIL_W)
  local rline = rail:CreateTexture(nil, "ARTWORK")
  rline:SetWidth(1)
  rline:SetPoint("TOPRIGHT"); rline:SetPoint("BOTTOMRIGHT")
  Theme:Paint(rline, function(t) t:SetColorTexture(Theme:Color("divider")) end)
  rail.buttons = {}
  ui.rail = rail

  self:BuildOverview(body)
  self:BuildProfession(body)

  -- footer
  local ft = CreateFrame("Frame", nil, ui)
  ft:SetPoint("BOTTOMLEFT"); ft:SetPoint("BOTTOMRIGHT")
  ft:SetHeight(FOOT_H)
  local fline = Kit:Divider(ft)
  fline:SetPoint("TOPLEFT"); fline:SetPoint("TOPRIGHT")
  ft.name = Theme:CreateFontString(ft, 12, "OVERLAY", nil, "semibold")
  ft.name:SetPoint("LEFT", 14, 0)
  ft.bar = statusBar(ft, 14)
  ft.bar:SetWidth(160)
  ft.bar:SetPoint("LEFT", ft.name, "RIGHT", 12, 0)
  ft.tier = Kit:Text(ft, "muted")
  ft.tier:SetPoint("LEFT", ft.bar, "RIGHT", 12, 0)
  ft.list = Kit:Button(ft, "Shopping list", "secondary", function()
    M.tab = "queue"
    M.wantTheirs = false -- (the queue is on our page)
    if M.view == "all" then M.view = D:Current() and "prof" or "all" end
    M:Refresh()
  end)
  ft.list:SetPoint("RIGHT", -12, 0)
  ft.queue = Theme:CreateFontString(ft, 12, "OVERLAY", nil, "medium")
  ft.queue:SetPoint("RIGHT", ft.list, "LEFT", -12, 0)
  ft.queue:SetJustifyH("RIGHT")
  ui.footer = ft
end

-- the body's top: under the banner when it shows
function M:PlaceBody(withBanner)
  local body = self.ui.body
  local y = TITLE_H + 1 + (withBanner and BANNER_H or 0)
  if body.y == y then return end
  body.y = y
  body:SetPoint("TOPLEFT", self.ui, "TOPLEFT", 0, -y)
  body:SetPoint("TOPRIGHT", self.ui, "TOPRIGHT", 0, -y)
end

--------------------------------------------------------------------------
-- Rail
--------------------------------------------------------------------------

M.railTop = 10 -- over the first button

function M:RailButton(i)
  local rail = self.ui.rail
  local b = rail.buttons[i]
  if b then return b end
  b = CreateFrame("Button", nil, rail)
  b:SetSize(40, 40)
  b:SetPoint("TOP", 0, -self.railTop - (i - 1) * 46)
  b.bg = b:CreateTexture(nil, "BACKGROUND")
  b.bg:SetAllPoints()
  b.bar = b:CreateTexture(nil, "ARTWORK")
  b.bar:SetWidth(2)
  b.bar:SetPoint("TOPLEFT", -8, -8); b.bar:SetPoint("BOTTOMLEFT", -8, 8)
  b.icon = b:CreateTexture(nil, "ARTWORK")
  b.icon:SetSize(30, 30)
  b.icon:SetPoint("CENTER")
  b.icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
  b.badge = CreateFrame("Frame", nil, b)
  b.badge:SetSize(16, 14)
  b.badge:SetPoint("TOPRIGHT", 3, 3)
  b.badge.bg = b.badge:CreateTexture(nil, "BACKGROUND")
  b.badge.bg:SetAllPoints()
  b.badge.text = Theme:CreateFontString(b.badge, 9, "OVERLAY", nil, "semibold")
  b.badge.text:SetPoint("CENTER")
  local function paint(self)
    self.bg:SetColorTexture(Theme:Color((self.on or self.hover) and "raised" or "panel"))
    if not (self.on or self.hover) then self.bg:SetAlpha(0) else self.bg:SetAlpha(1) end
    self.bar:SetColorTexture(Theme:Color("focus"))
    self.bar:SetShown(self.on and true or false)
    self.badge.bg:SetColorTexture(Theme:Color("primary"))
  end
  b.Paint = paint
  b:SetScript("OnEnter", function(self) self.hover = true; paint(self); ns.Hint:Show(self, self.label, self.hint) end)
  b:SetScript("OnLeave", function(self) self.hover = false; paint(self); ns.Hint:Hide(self) end)
  b:SetScript("OnClick", function(self)
    if self.line == "all" then
      M.view = "all"
    else
      local cur = D:Current()
      if cur and cur.line == self.line then
        M.view = "prof"
      elseif not D:Open(self.line) then
        M.flash = "Open " .. (self.label or "it") .. " from your spellbook"
      else
        M.view = "prof"
        M.selected, M.count = nil, 1
      end
    end
    M:Refresh()
  end)
  rail.buttons[i] = b
  return b
end

function M:FillRail(cur)
  local entries = { { line = "all", label = "All professions", icon = ICONS .. "mi-professions" } }
  local me = D:Store()
  for _, p in ipairs(D:List()) do
    if p.window then
      local n = 0
      local saved = me and me.profs[p.line]
      for _, r in ipairs(saved and saved.recipes or {}) do
        if (r.diff or 3) <= 1 and D:Craftable(r, cur and cur.line == p.line) > 0 then n = n + 1 end
      end
      table.insert(entries, { line = p.line, label = p.name, icon = p.icon,
        hint = p.rank .. " / " .. p.max .. (n > 0 and (" · " .. n .. " to make that raise your skill") or ""), badge = n })
    end
  end
  local rail = self.ui.rail
  for i, e in ipairs(entries) do
    local b = self:RailButton(i)
    b.line, b.label, b.hint = e.line, e.label, e.hint
    b.icon:SetTexture(e.icon or QUESTION)
    if e.line == "all" then
      b.icon:SetTexCoord(0, 1, 0, 1); b.icon:SetSize(20, 20)
      b.icon:SetVertexColor(Theme:Color("textSecondary"))
    else
      b.icon:SetTexCoord(0.08, 0.92, 0.08, 0.92); b.icon:SetSize(30, 30)
      b.icon:SetVertexColor(1, 1, 1)
    end
    b.on = (self.view == "all" and e.line == "all") or (self.view == "prof" and cur and cur.line == e.line)
    b.badge:SetShown((e.badge or 0) > 0)
    b.badge.text:SetText(e.badge or "")
    b:Paint()
    b:Show()
  end
  for i = #entries + 1, #rail.buttons do rail.buttons[i]:Hide() end
end

--------------------------------------------------------------------------
-- All professions
--------------------------------------------------------------------------

function M:BuildOverview(body)
  local o = CreateFrame("Frame", nil, body)
  o:SetPoint("TOPLEFT", RAIL_W, 0); o:SetPoint("BOTTOMRIGHT")
  o.head = sectionLabel(o)
  o.head:SetPoint("TOPLEFT", S.side, -16)
  o.head:SetText("YOUR PROFESSIONS")
  o.headMeta = Kit:Text(o, "muted")
  o.headMeta:SetPoint("TOPRIGHT", -S.side, -16)
  o.cards = {}
  o.altHead = sectionLabel(o)
  o.altHead:SetText("OTHER CHARACTERS")
  o.altMeta = Kit:Text(o, "muted")
  o.altMeta:SetText("saved when they open a profession")
  o.alts = {}
  o.empty = Kit:Text(o, "muted")
  o.empty:SetPoint("TOP", 0, -80)
  self.overview = o
end

function M:OverviewCard(i)
  local o = self.overview
  local c = o.cards[i]
  if c then return c end
  c = CreateFrame("Frame", nil, o)
  c:SetHeight(S.card)
  c.bg = bg(c, "row")
  c.slot = Kit:ItemSlot(c, 32)
  c.slot:SetPoint("TOPLEFT", 12, -12)
  c.kind = makeChip(c)
  c.kind:SetPoint("TOPRIGHT", -12, -18)
  c.name = Theme:CreateFontString(c, 13, "OVERLAY", nil, "semibold")
  c.name:SetPoint("TOPLEFT", c.slot, "TOPRIGHT", 10, -1)
  c.name:SetPoint("RIGHT", c.kind, "LEFT", -6, 0)
  c.name:SetJustifyH("LEFT"); c.name:SetWordWrap(false)
  c.tier = Kit:Text(c, "muted")
  c.tier:SetPoint("TOPLEFT", c.name, "BOTTOMLEFT", 0, -2)
  c.bar = statusBar(c, 12)
  c.bar:SetPoint("TOPLEFT", 12, -54); c.bar:SetPoint("TOPRIGHT", -12, -54)
  c.facts = {}
  for k = 1, 3 do
    local f = Theme:CreateFontString(c, 11, "OVERLAY", nil, "medium")
    f:SetPoint("TOPLEFT", 12, -74 - S.air * 2 - (k - 1) * S.fact)
    f:SetPoint("RIGHT", -12, 0)
    f:SetJustifyH("LEFT"); f:SetWordWrap(false)
    c.facts[k] = f
  end
  c.open = Kit:Button(c, "Open", "primary", function(b)
    if b.line and D:Open(b.line) then M.view = "prof"; M.selected = nil end
    M:Refresh()
  end)
  c.open:SetPoint("BOTTOMLEFT", 12, 12); c.open:SetPoint("BOTTOMRIGHT", -12, 12)
  c.spells = {}
  o.cards[i] = c
  return c
end

-- a spell of the profession on its card: drag it to a bar
function M:CardSpell(c, k)
  local b = c.spells[k]
  if b then return b end
  b = CreateFrame("Button", nil, c)
  b:SetSize(26, 26)
  b:SetPoint("BOTTOMRIGHT", -12 - (k - 1) * 30, 12)
  b.icon = b:CreateTexture(nil, "ARTWORK")
  b.icon:SetAllPoints()
  b.icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
  b:RegisterForDrag("LeftButton")
  b:SetScript("OnDragStart", function(self) D:PickupSpell(self.spell) end)
  b:SetScript("OnEnter", function(self) ns.Hint:Show(self, self.spell.name, M.words.spell) end)
  b:SetScript("OnLeave", function(self) ns.Hint:Hide(self) end)
  c.spells[k] = b
  return b
end

function M:FillSpells(c, spells)
  for k, s in ipairs(spells) do
    local b = self:CardSpell(c, k)
    b.spell = s
    b.icon:SetTexture(s.icon or QUESTION)
    b:Show()
  end
  for k = #spells + 1, #c.spells do c.spells[k]:Hide() end
  c.open:SetPoint("BOTTOMRIGHT", -12 - #spells * 30, 12)
end

function M:FillOverview(cur)
  local o = self.overview
  local list = D:List()
  local me = D:Store()
  local primaries, secondaries = 0, 0
  for _, p in ipairs(list) do if p.primary then primaries = primaries + 1 else secondaries = secondaries + 1 end end
  o.headMeta:SetText(primaries .. " of 2 primary · " .. secondaries .. " secondary")
  local w = (Plain(o:GetWidth()) or 900) - S.side * 2
  local cw = math.floor((w - 20) / 3)
  for i, p in ipairs(list) do
    local c = self:OverviewCard(i)
    c:ClearAllPoints()
    c:SetPoint("TOPLEFT", o, "TOPLEFT", S.side + ((i - 1) % 3) * (cw + 10), -40 - math.floor((i - 1) / 3) * (S.card + 10))
    c:SetWidth(cw)
    c.slot:SetItem(p.icon or QUESTION)
    c.name:SetText(p.name)
    c.tier:SetText(tierOf(p.max))
    c.kind:Set(p.window and (p.primary and "Primary" or "Secondary") or "Gathering")
    c.bar:Set(p.rank, p.max)
    local facts = {}
    local saved = me and me.profs[p.line]
    if not p.window then
      table.insert(facts, { "No recipe window", "textSecondary" })
      if #p.spells > 0 then table.insert(facts, { self.words.spells, "textSecondary" }) end
    elseif not saved then
      table.insert(facts, { "Open it once to see what you can make", "textSecondary" })
    else
      local can, up, cd = 0, 0, nil
      for _, r in ipairs(saved.recipes or {}) do
        local isOpen = cur and cur.line == p.line
        if D:Craftable(r, isOpen) > 0 then
          can = can + 1
          if (r.diff or 3) <= 1 then up = up + 1 end
        end
        local left = D:Cooldown(r, isOpen)
        if left and (not cd or left < cd.left) then cd = { name = r.name, left = left } end
      end
      table.insert(facts, { can .. " recipes you can make now", can > 0 and "success" or "textSecondary" })
      table.insert(facts, { up .. " of them raise your skill", up > 0 and "text" or "textMuted" })
      if cd then table.insert(facts, { cd.name .. " ready in " .. duration(cd.left), "warning" }) end
    end
    if p.max > 0 and p.rank >= p.max and p.max < 300 then
      table.insert(facts, { "At your cap: visit a trainer", "warning" })
    end
    for k = 1, 3 do
      local f = facts[k]
      c.facts[k]:SetText(f and f[1] or "")
      if f then c.facts[k]:SetTextColor(Theme:Color(f[2])) end
    end
    self:FillSpells(c, p.spells)
    c.open.line = p.line
    c.open:SetShown(p.window)
    c:Show()
  end
  for i = #list + 1, #o.cards do o.cards[i]:Hide() end
  o.empty:SetText(#list == 0 and "You have no professions yet. A trainer in any city teaches them." or "")

  local rows = math.ceil(#list / 3)
  local y = -40 - rows * (S.card + 10) - 8
  local alts = D:Alts()
  o.altHead:ClearAllPoints(); o.altHead:SetPoint("TOPLEFT", o, "TOPLEFT", S.side, y)
  o.altMeta:ClearAllPoints(); o.altMeta:SetPoint("TOPRIGHT", o, "TOPRIGHT", -S.side, y)
  o.altHead:SetShown(#alts > 0); o.altMeta:SetShown(#alts > 0)
  local room = math.max(0, math.floor(((Plain(o:GetHeight()) or 500) + y - 24) / 38))
  for i = 1, math.min(#alts, room) do
    local row = o.alts[i]
    if not row then
      row = CreateFrame("Frame", nil, o)
      row:SetHeight(36)
      row.bg = bg(row, "row")
      row.name = Theme:CreateFontString(row, 12, "OVERLAY", nil, "semibold")
      row.name:SetPoint("LEFT", 10, 0)
      row.name:SetWidth(120); row.name:SetJustifyH("LEFT")
      row.profs = Theme:CreateFontString(row, 12, "OVERLAY", nil, "medium")
      row.profs:SetPoint("LEFT", 140, 0); row.profs:SetPoint("RIGHT", -10, 0)
      row.profs:SetJustifyH("LEFT"); row.profs:SetWordWrap(false)
      o.alts[i] = row
    end
    row:ClearAllPoints()
    row:SetPoint("TOPLEFT", o, "TOPLEFT", S.side, y - 20 - (i - 1) * 38)
    row:SetPoint("RIGHT", o, "RIGHT", -S.side, 0)
    local a = alts[i]
    row.name:SetText(a.name)
    local parts = {}
    for _, p in ipairs(a.profs) do table.insert(parts, (p.name or "?") .. " " .. (p.rank or 0)) end
    row.profs:SetText(table.concat(parts, " · "))
    row.profs:SetTextColor(Theme:Color("tooltipBody"))
    row:Show()
  end
  for i = math.min(#alts, room) + 1, #o.alts do o.alts[i]:Hide() end
end

--------------------------------------------------------------------------
-- One profession: toolbar, list, detail
--------------------------------------------------------------------------

function M:BuildProfession(body)
  local p = CreateFrame("Frame", nil, body)
  p:SetPoint("TOPLEFT", RAIL_W, 0); p:SetPoint("BOTTOMRIGHT")
  self.prof = p

  -- toolbar over the list
  local tb = CreateFrame("Frame", nil, p)
  tb:SetPoint("TOPLEFT"); tb:SetSize(LIST_W, TOOL_H)
  p.toolbar = tb
  local tbl = Kit:Divider(tb)
  tbl:SetPoint("BOTTOMLEFT"); tbl:SetPoint("BOTTOMRIGHT")
  p.chips = {}
  local prev
  for _, def in ipairs({ { "all", "All" }, { "make", "Can make" }, { "up", "Skill-up" } }) do
    local c = tabButton(tb, def[2], function(self)
      M.filter = self.key
      M.selected = nil
      M.list.offset = 0
      M:Refresh()
    end)
    c.key = def[1]
    if prev then c:SetPoint("LEFT", prev, "RIGHT", 0, 0) else c:SetPoint("LEFT", 4, 0) end
    prev = c
    table.insert(p.chips, c)
  end
  local eb = CreateFrame("EditBox", nil, tb)
  eb:SetSize(LIST_W - 264, 26) -- the chips have the rest
  eb:SetPoint("RIGHT", -8, 0)
  eb:SetAutoFocus(false)
  eb:SetFont(Theme:Font("medium"), Theme:TextSize(12), "")
  eb:SetTextColor(Theme:Color("text"))
  eb:SetTextInsets(24, 6, 0, 0)
  eb.bg = bg(eb, "raised")
  eb.glass = eb:CreateTexture(nil, "ARTWORK")
  eb.glass:SetSize(12, 12)
  eb.glass:SetPoint("LEFT", 7, 0)
  eb.glass:SetTexture([[Interface\Common\UI-Searchbox-Icon]])
  eb.glass:SetVertexColor(0.6, 0.6, 0.6)
  eb.hint = Theme:CreateFontString(eb, 12, "OVERLAY", nil, "medium")
  eb.hint:SetPoint("LEFT", 24, 0)
  eb.hint:SetTextColor(Theme:Color("textMuted"))
  eb.hint:SetText("Search")
  eb:SetScript("OnEscapePressed", function(self) self:SetText(""); self:ClearFocus() end)
  eb:SetScript("OnEnterPressed", eb.ClearFocus)
  eb:SetScript("OnTextChanged", function(self)
    local text = self:GetText() or ""
    self.hint:SetShown(text == "")
    if text == M.query then return end
    M.query = text
    M.selected = nil
    M.list.offset = 0
    M:Soon()
  end)
  eb:HookScript("OnEnter", function(self) ns.Hint:Show(self, "Search", "Recipe names and reagents.") end)
  eb:HookScript("OnLeave", function(self) ns.Hint:Hide(self) end)
  p.search = eb

  -- list
  local list = CreateFrame("Frame", nil, p)
  list:SetPoint("TOPLEFT", tb, "BOTTOMLEFT", 10, -6)
  list:SetPoint("BOTTOMLEFT", p, "BOTTOMLEFT", 10, 6)
  list:SetWidth(LIST_W - 16)
  list:EnableMouseWheel(true)
  list.rows, list.offset = {}, 0
  list:SetScript("OnMouseWheel", function(self, delta)
    self.offset = math.max(0, math.min(self.maxOffset or 0, self.offset - delta * 2))
    M:FillList()
  end)
  list:SetScript("OnSizeChanged", function() M:FillList() end)
  list.thumb = list:CreateTexture(nil, "OVERLAY")
  list.thumb:SetWidth(3)
  Theme:Paint(list.thumb, function(t) t:SetColorTexture(Theme:Color("selected")) end)
  list.empty = Kit:Text(list, "muted")
  list.empty:SetPoint("TOP", 0, -48)
  self.list = list
  local lline = p:CreateTexture(nil, "ARTWORK")
  lline:SetWidth(1)
  lline:SetPoint("TOPLEFT", LIST_W, 0); lline:SetPoint("BOTTOMLEFT", LIST_W, 0)
  Theme:Paint(lline, function(t) t:SetColorTexture(Theme:Color("divider")) end)
  p.line = lline

  -- detail
  local d = CreateFrame("Frame", nil, p)
  d:SetPoint("TOPLEFT", LIST_W + 1, 0); d:SetPoint("BOTTOMRIGHT")
  d.bg = d:CreateTexture(nil, "BACKGROUND")
  d.bg:SetAllPoints()
  d.bg:SetColorTexture(1, 1, 1, 0.02)
  local tabs = CreateFrame("Frame", nil, d)
  d.tabs = tabs
  tabs:SetPoint("TOPLEFT"); tabs:SetPoint("TOPRIGHT"); tabs:SetHeight(TOOL_H)
  local tabl = Kit:Divider(tabs)
  tabl:SetPoint("BOTTOMLEFT"); tabl:SetPoint("BOTTOMRIGHT")
  d.tabRecipe = tabButton(tabs, "Recipe", function() M.tab = "recipe"; M:Refresh() end)
  d.tabRecipe:SetPoint("LEFT", 8, 0)
  d.tabQueue = tabButton(tabs, "Queue", function() M.tab = "queue"; M:Refresh() end)
  d.tabQueue:SetPoint("LEFT", d.tabRecipe, "RIGHT", 0, 0)
  d.flash = Theme:CreateFontString(tabs, 11, "OVERLAY", nil, "semibold")
  d.flash:SetPoint("RIGHT", -14, 0)
  d.flash:SetPoint("LEFT", d.tabQueue, "RIGHT", 8, 0)
  d.flash:SetJustifyH("RIGHT")
  d.flash:SetWordWrap(false)
  d.flash:SetTextColor(Theme:Color("success"))
  self.detail = d
  self:BuildRecipePane(d)
  self:BuildQueuePane(d)
end

function M:BuildRecipePane(d)
  local r = CreateFrame("Frame", nil, d)
  r:SetPoint("TOPLEFT", S.side, -TOOL_H - 16 - S.air)
  r:SetPoint("BOTTOMRIGHT", -S.side, 14 + S.air)
  d.recipe = r
  r.slot = Kit:ItemSlot(r, 44)
  r.slot:SetPoint("TOPLEFT")
  r.name = Theme:CreateFontString(r, 15, "OVERLAY", nil, "heading")
  r.name:SetPoint("TOPLEFT", r.slot, "TOPRIGHT", 12, -4)
  r.name:SetPoint("RIGHT")
  r.name:SetJustifyH("LEFT"); r.name:SetWordWrap(false)
  r.sub = Kit:Text(r, "muted")
  r.sub:SetPoint("TOPLEFT", r.name, "BOTTOMLEFT", 0, -3)
  r.sub:SetPoint("RIGHT")
  r.sub:SetWordWrap(false)
  local slotHover = CreateFrame("Frame", nil, r)
  slotHover:SetAllPoints(r.slot)
  slotHover:EnableMouse(true)
  hoverLink(slotHover)
  r.slotHover = slotHover

  r.upLabel = sectionLabel(r)
  r.upLabel:SetText("SKILL-UP")
  r.upLabel:SetPoint("TOPLEFT", r.slot, "BOTTOMLEFT", 0, -16 - S.air)
  r.up = Theme:CreateFontString(r, 12, "OVERLAY", nil, "semibold")
  r.up:SetPoint("TOPLEFT", r.upLabel, "BOTTOMLEFT", 0, -6)
  r.up:SetPoint("RIGHT")
  r.up:SetJustifyH("LEFT"); r.up:SetWordWrap(false)

  r.makesLabel = sectionLabel(r)
  r.makesLabel:SetText("MAKES")
  r.makesLabel:SetPoint("TOPLEFT", r.up, "BOTTOMLEFT", 0, -14 - S.air)
  r.makes = makeCard(r, 40, 32)
  r.makes:SetPoint("TOPLEFT", r.makesLabel, "BOTTOMLEFT", 0, -6)
  r.makes:SetPoint("RIGHT")
  r.desc = Kit:Text(r, "muted", 11)
  r.desc:SetPoint("TOPLEFT", r.makes, "BOTTOMLEFT", 0, -6)
  r.desc:SetPoint("RIGHT")
  r.desc:SetJustifyV("TOP")
  r.desc:SetMaxLines(self.descLines)

  r.reagentsLabel = sectionLabel(r)
  r.reagentsLabel:SetText("REAGENTS")
  r.canMake = Theme:CreateFontString(r, 11, "OVERLAY", nil, "semibold")
  r.canMake:SetJustifyH("RIGHT")
  r.cards = {}
  for i = 1, 8 do
    local c = makeCard(r, 32, 24)
    r.cards[i] = c
  end

  -- actions
  local a = CreateFrame("Frame", nil, r)
  a:SetPoint("BOTTOMLEFT"); a:SetPoint("BOTTOMRIGHT")
  a:SetHeight(Kit.BUTTON_H)
  a.minus = Kit:Button(a, "-", "secondary", function() M.count = math.max(1, M.count - 1); M:Refresh() end, 28)
  a.minus:SetPoint("LEFT")
  a.count = Theme:CreateFontString(a, 12, "OVERLAY", nil, "semibold")
  a.count:SetPoint("LEFT", a.minus, "RIGHT", 0, 0)
  a.count:SetWidth(30)
  a.plus = Kit:Button(a, "+", "secondary", function() M.count = math.min(999, M.count + 1); M:Refresh() end, 28)
  a.plus:SetPoint("LEFT", a.count, "RIGHT", 0, 0)
  a.queue = Kit:Button(a, "Queue", "secondary", function() M:Enqueue() end)
  a.queue:HookScript("OnEnter", function(self) ns.Hint:Show(self, "Add to queue", "Its missing reagents go on the shopping list.") end)
  a.queue:HookScript("OnLeave", function(self) ns.Hint:Hide(self) end)
  a.queue:SetPoint("LEFT", a.plus, "RIGHT", 8, 0)
  a.create = Kit:Button(a, "Create", "primary", function() M:Create(M.count) end, 88)
  a.create:SetPoint("RIGHT")
  a.all = Kit:Button(a, "Create all", "secondary", function() M:Create("all") end, 118)
  a.all:SetPoint("RIGHT", a.create, "LEFT", -8, 0)
  r.actions = a

  r.none = Kit:Text(d, "muted")
  r.none:SetPoint("TOP", d, "TOP", 0, -TOOL_H - 60)
end

function M:BuildQueuePane(d)
  local q = CreateFrame("Frame", nil, d)
  q:SetPoint("TOPLEFT", S.side, -TOOL_H - 14 - S.air)
  q:SetPoint("BOTTOMRIGHT", -S.side, 14 + S.air)
  d.queue = q
  q.head = sectionLabel(q)
  q.head:SetText("QUEUE")
  q.head:SetPoint("TOPLEFT")
  q.meta = Kit:Text(q, "muted")
  q.meta:SetPoint("TOPRIGHT")
  q.rows = {}
  for i = 1, 5 do
    local c = makeCard(q, 30, 22)
    c.remove = Kit:CloseButton(c, function(b) D:QueueRemove(b.id); M:Refresh() end)
    c.remove:SetSize(20, 20)
    c.remove:SetPoint("RIGHT", -4, 0)
    c.note:ClearAllPoints()
    c.note:SetPoint("RIGHT", c.remove, "LEFT", -8, 0)
    q.rows[i] = c
  end
  q.empty = Kit:Text(q, "muted")
  q.empty:SetText(self.words.queueEmpty)
  q.shopHead = sectionLabel(q)
  q.shopHead:SetText("SHOPPING LIST")
  q.shopMeta = Kit:Text(q, "muted")
  q.shopMeta:SetText("have / need · where to get the rest")
  q.shop = {}
  for i = 1, 6 do q.shop[i] = makeCard(q, 30, 22) end
  q.more = Kit:Text(q, "muted")
  local a = CreateFrame("Frame", nil, q)
  a:SetPoint("BOTTOMLEFT"); a:SetPoint("BOTTOMRIGHT")
  a:SetHeight(Kit.BUTTON_H)
  a.clear = Kit:Button(a, "Clear", "secondary", function() D:QueueClear(); M:Refresh() end)
  a.clear:SetPoint("LEFT")
  a.next = Kit:Button(a, "Create next", "primary", function() M:CreateNext() end, 220)
  a.next:SetPoint("RIGHT")
  q.actions = a
end

--------------------------------------------------------------------------
-- List
--------------------------------------------------------------------------

local function paintRow(b)
  b.bg:SetColorTexture(Theme:Color((b.selected or b.hover) and "rowHover" or "row"))
  b.bar:SetColorTexture(Theme:Color("focus"))
  b.bar:SetShown(b.selected and true or false)
end

function M:Row(parent)
  local b = CreateFrame("Button", nil, parent)
  b:SetHeight(LINE - 2)
  b:RegisterForClicks("LeftButtonUp", "RightButtonUp")
  b.padShape, b.padClip, b.padHome = "row", true, "list"
  b.bg = b:CreateTexture(nil, "BACKGROUND")
  b.bg:SetAllPoints()
  b.bar = b:CreateTexture(nil, "ARTWORK")
  b.bar:SetWidth(2)
  b.bar:SetPoint("TOPLEFT"); b.bar:SetPoint("BOTTOMLEFT")
  b.slot = Kit:ItemSlot(b, 24)
  b.slot:SetPoint("LEFT", 5, 0)
  b.count = Theme:CreateFontString(b, 11, "OVERLAY", nil, "semibold")
  b.count:SetPoint("RIGHT", -8, 0)
  b.count:SetWidth(34)
  b.count:SetJustifyH("RIGHT")
  b.chip = makeChip(b)
  b.chip:SetPoint("RIGHT", b.count, "LEFT", -4, 0)
  b.name = Theme:CreateFontString(b, 12, "OVERLAY", nil, "semibold")
  b.name:SetPoint("LEFT", b.slot, "RIGHT", 8, 0)
  b.name:SetPoint("RIGHT", b.chip, "LEFT", -6, 0)
  b.name:SetJustifyH("LEFT")
  b.name:SetWordWrap(false)
  b.arrow = b:CreateTexture(nil, "OVERLAY")
  b.arrow:SetSize(10, 10)
  b.arrow:SetPoint("BOTTOMLEFT", 4, 8)
  b.arrow:SetTexture(ICONS .. "chevron")
  b.header = Theme:CreateFontString(b, 11, "OVERLAY", nil, "semibold")
  b.header:SetPoint("LEFT", b.arrow, "RIGHT", 4, 0)
  b.meta = Theme:CreateFontString(b, 11, "OVERLAY", nil, "medium")
  b.meta:SetPoint("BOTTOMRIGHT", -4, 7)
  b.Paint = paintRow
  Theme:Paint(b, paintRow)
  b:SetScript("OnEnter", function(self)
    if not self.recipe then return end
    self.hover = true; paintRow(self)
    local link = self.recipe.out and itemLink(self.recipe.out)
    if link then self.tipHow = ns.Hint:ShowLink(self, link) end
  end)
  b:SetScript("OnLeave", function(self)
    self.hover = false; paintRow(self)
    ns.Hint:HideLink(self, self.tipHow)
    self.tipHow = nil
  end)
  b:SetScript("OnClick", function(self, button)
    if self.cat then
      M.closed[self.cat] = not M.closed[self.cat]
      M:Refresh()
      return
    end
    local r = self.recipe
    if not r then return end
    if IsModifiedClick() and HandleModifiedItemClick then
      local link = D.call(C_TradeSkillUI.GetRecipeLink, r.id)
      if link then HandleModifiedItemClick(link) end
      return
    end
    M.selected, M.count, M.tab = r.id, 1, "recipe"
    -- right-click: make one (like the merchant's right-click buy)
    if button == "RightButton" then M:Create(1) end
    M:Refresh()
  end)
  return b
end

function M:SetRow(b, line)
  b:Show()
  if line.cat then
    b.recipe, b.cat = nil, line.cat
    b:EnableMouse(true)
    b.bg:Hide(); b.bar:Hide(); b.slot:Hide(); b.name:Hide(); b.count:Hide(); b.chip:Hide()
    b.header:SetText(line.cat:upper())
    b.header:SetTextColor(Theme:Color("textSecondary"))
    b.meta:SetText(line.n)
    b.meta:SetTextColor(Theme:Color("textMuted"))
    b.arrow:SetVertexColor(Theme:Color("textSecondary"))
    b.arrow:SetRotation(self.closed[line.cat] and math.pi / 2 or 0)
    b.header:Show(); b.meta:Show(); b.arrow:Show()
    return
  end
  local r = line.recipe
  b.recipe, b.cat = r, nil
  b.header:Hide(); b.meta:Hide(); b.arrow:Hide()
  b.bg:Show(); b.slot:Show(); b.name:Show(); b.count:Show()
  b.selected = r.id == self.selected
  paintRow(b)
  b.slot:SetItem(r.icon or QUESTION)
  b.name:SetText(r.name)
  b.name:SetTextColor(diffColor(r.diff))
  local cd = D:Cooldown(r, true)
  b.chip:Set(cd and duration(cd) or nil, "warning")
  local n = D:Craftable(r, true)
  b.count:SetText(n > 0 and ("x" .. n) or "-")
  b.count:SetTextColor(Theme:Color(n > 0 and "tooltipBody" or "textMuted"))
end

function M:Lines()
  local q = (self.query or ""):lower()
  local counts = { all = 0, make = 0, up = 0 }
  local shown = {}
  for _, r in ipairs(self.recipes or {}) do
    local can = D:Craftable(r, true) > 0
    local up = (r.diff or 3) <= 1
    counts.all = counts.all + 1
    if can then counts.make = counts.make + 1 end
    if up then counts.up = counts.up + 1 end
    local pass = self.filter == "all" or (self.filter == "make" and can) or (self.filter == "up" and up)
    local match = q == "" or r.name:lower():find(q, 1, true)
    if not match then
      for _, u in ipairs(r.uses or {}) do
        local n = D:ItemName(u[1])
        if n and n:lower():find(q, 1, true) then match = true; break end
      end
    end
    if pass and match then table.insert(shown, r) end
  end
  self.counts = counts
  -- categories in the game's order, recipes by difficulty then name
  local cats, byCat = {}, {}
  for _, r in ipairs(shown) do
    if not byCat[r.cat] then byCat[r.cat] = {}; table.insert(cats, r.cat) end
    table.insert(byCat[r.cat], r)
  end
  local lines = {}
  for _, c in ipairs(cats) do
    local rs = byCat[c]
    table.sort(rs, function(a, b)
      if (a.diff or 3) ~= (b.diff or 3) then return (a.diff or 3) < (b.diff or 3) end
      return a.name < b.name
    end)
    table.insert(lines, { cat = c, n = #rs })
    if not self.closed[c] then
      for _, r in ipairs(rs) do table.insert(lines, { recipe = r }) end
    end
  end
  return lines, shown
end

function M:FillList()
  local list = self.list
  if not list or not self.lines then return end
  local h = Plain(list:GetHeight()) or 0
  local w = Plain(list:GetWidth()) or 0
  if h < LINE then return end
  local visible = math.floor(h / LINE)
  list.lines = visible
  list.maxOffset = math.max(0, #self.lines - visible)
  list.offset = math.min(list.offset or 0, list.maxOffset)
  for k = 1, visible do
    local row = list.rows[k]
    if not row then
      row = self:Row(list)
      list.rows[k] = row
    end
    row:ClearAllPoints()
    row:SetPoint("TOPLEFT", list, "TOPLEFT", 0, -(k - 1) * LINE)
    row:SetWidth(w - 6)
    local line = self.lines[list.offset + k]
    if line then self:SetRow(row, line) else row.recipe, row.cat = nil, nil; row:Hide() end
  end
  for k = visible + 1, #list.rows do list.rows[k].recipe, list.rows[k].cat = nil, nil; list.rows[k]:Hide() end
  if list.maxOffset > 0 then
    local size = math.max(16, h * visible / #self.lines)
    list.thumb:ClearAllPoints()
    list.thumb:SetPoint("TOPRIGHT", list, "TOPRIGHT", 0, -(h - size) * (list.offset / list.maxOffset))
    list.thumb:SetHeight(size)
    list.thumb:Show()
  else
    list.thumb:Hide()
  end
  local empty = ""
  if #self.lines == 0 then
    empty = self.query ~= "" and ('Nothing matches "' .. self.query .. '"') or "Nothing here"
  end
  list.empty:SetText(empty)
end

--------------------------------------------------------------------------
-- Detail: one recipe
--------------------------------------------------------------------------

local qualityRGB = ns.Kit.QualityRGB

local function sourceOf(itemID, have, need)
  if have >= need then return nil end
  local owned = D:Owned(itemID)
  if owned > have then return "Bank " .. (owned - have), "tooltipBody" end
  -- the merchant open now, or one seen this session (ProfessionsDock)
  local seen = ns.ProfDock and ns.ProfDock.sells
  if (M.offers and M.offers[itemID]) or (seen and seen[itemID]) then return "Merchant", "warning" end
  local alt = D:OnAlts(itemID)
  if alt then return alt, "tooltipBody" end
  return "Auction", "textSecondary"
end

-- the lines under what a recipe makes: how many at most, and their height
M.descLines, M.descH = 2, 30

function M:RecipeText(r)
  local desc = D:Description(r.id)
  return type(desc) == "string" and desc:gsub("|n", " ") or ""
end

function M:FillRecipe(r, cur)
  local pane = self.detail.recipe
  pane.none:SetShown(not r)
  pane:SetShown(r ~= nil)
  if not r then
    pane.none:SetText(#(self.recipes or {}) == 0 and "Loading recipes..." or "Pick a recipe")
    return
  end
  pane.slot:SetItem(r.icon or QUESTION)
  local outQ = r.out and D:ItemQuality(r.out)
  pane.name:SetText(r.name)
  if outQ and outQ >= 2 then
    pane.name:SetTextColor(qualityRGB(outQ))
  else
    pane.name:SetTextColor(Theme:Color("text"))
  end
  local cd = D:Cooldown(r, true)
  pane.sub:SetText(r.cat .. (cd and (" · Cooldown " .. duration(cd)) or ""))
  pane.slotHover.link = r.out and itemLink(r.out)

  local diff = D.DIFF[r.diff or 3] or D.DIFF[3]
  local up = hexOf(diff.rgb[1], diff.rgb[2], diff.rgb[3]) .. diff.label .. "|r" .. Theme:Escape("tooltipBody") .. ": " .. diff.tip
  if r.trivial and r.trivial > 0 then up = up .. Theme:Escape("textMuted") .. " · gray at " .. r.trivial end
  if (r.ups or 0) > 1 and (r.diff or 3) == 0 then up = up .. Theme:Escape("textMuted") .. " · +" .. r.ups .. " a craft" end
  pane.up:SetText(up)

  if r.out then
    local link = itemLink(r.out)
    pane.makes.link = link
    pane.makes.slot:SetItem(D:ItemIcon(r.out) or r.icon, outQ, (r.qmin or 1) > 1 and r.qmin or nil)
    pane.makes.name:SetText(D:ItemName(r.out) or r.name)
    if outQ and outQ >= 2 then
      pane.makes.name:SetTextColor(qualityRGB(outQ))
    else
      pane.makes.name:SetTextColor(Theme:Color("text"))
    end
    pane.makes.chip:Set(nil)
    pane.makes.note:SetText("")
  else
    pane.makes.link = nil
    pane.makes.slot:SetItem(r.icon or QUESTION)
    pane.makes.name:SetText(r.enchant and "An enchant: pick the item after Create" or r.name)
    pane.makes.name:SetTextColor(Theme:Color("text"))
    pane.makes.chip:Set(nil)
    pane.makes.note:SetText("")
  end
  local desc = self:RecipeText(r)
  pane.desc:SetText(desc)
  local descH = desc ~= "" and math.min(self.descH, (Plain(pane.desc:GetStringHeight()) or 14)) + 6 or 0

  pane.reagentsLabel:ClearAllPoints()
  pane.reagentsLabel:SetPoint("TOPLEFT", pane.makes, "BOTTOMLEFT", 0, -10 - S.air - descH)
  pane.canMake:ClearAllPoints()
  pane.canMake:SetPoint("TOPRIGHT", pane.makes, "BOTTOMRIGHT", 0, -10 - S.air - descH)
  local n = D:Craftable(r, true)
  if cd then
    pane.canMake:SetText("On cooldown · " .. duration(cd)); pane.canMake:SetTextColor(Theme:Color("warning"))
  elseif n > 0 then
    pane.canMake:SetText("You can make " .. n); pane.canMake:SetTextColor(Theme:Color("success"))
  else
    pane.canMake:SetText("Missing reagents"); pane.canMake:SetTextColor(Theme:Color("warning"))
  end
  local prev = pane.reagentsLabel
  local gap = #(r.uses or {}) > 6 and 2 or S.gap -- a long list has to end above the buttons
  for i, c in ipairs(pane.cards) do
    local u = r.uses and r.uses[i]
    if u then
      local have, need = D:Bags(u[1]), u[2]
      c:ClearAllPoints()
      c:SetPoint("TOPLEFT", prev, "BOTTOMLEFT", 0, prev == pane.reagentsLabel and -6 or -gap)
      c:SetPoint("RIGHT", pane, "RIGHT")
      c.link = itemLink(u[1])
      c.slot:SetItem(D:ItemIcon(u[1]) or QUESTION, nil, need > 1 and need or nil)
      c.name:SetText(D:ItemName(u[1]) or "...")
      c.name:SetTextColor(Theme:Color("text"))
      c.note:SetText(have .. " / " .. need)
      c.note:SetTextColor(Theme:Color(have >= need and "textSecondary" or "danger"))
      c.chip:Set(sourceOf(u[1], have, need))
      c:Show()
      prev = c
    else
      c:Hide()
    end
  end

  local a = pane.actions
  a.count:SetText(self.count)
  local canN = not cd and n >= self.count
  a.create:SetLabel("Create " .. self.count, true)
  a.create:SetEnabled(canN)
  a.all:SetLabel(n > 0 and ("Create all · " .. n) or "Create all", true)
  a.all:SetEnabled(n > 0 and not cd)
end

--------------------------------------------------------------------------
-- Detail: queue and shopping list
--------------------------------------------------------------------------

function M:FillQueue(cur)
  local q = self.detail.queue
  local queue = D:Queue()
  local total = 0
  for _, e in ipairs(queue) do total = total + e.n end
  q.meta:SetText(total .. " crafts")
  local prev = q.head
  for i, c in ipairs(q.rows) do
    local e = queue[i]
    if e then
      local r = D:Recipe(e.id)
      c:ClearAllPoints()
      c:SetPoint("TOPLEFT", prev, "BOTTOMLEFT", 0, prev == q.head and -6 or -S.gap)
      c:SetPoint("RIGHT", q, "RIGHT")
      c.slot:SetItem(r and r.icon or QUESTION)
      c.name:SetText((r and r.name or ("Recipe " .. e.id)) .. Theme:Escape("textMuted") .. "  x" .. e.n)
      c.name:SetTextColor(Theme:Color("text"))
      local isOpen = cur and cur.line == e.line
      local can = r and D:Craftable(r, isOpen) or 0
      if can >= e.n then c.note:SetText("Ready"); c.note:SetTextColor(Theme:Color("success"))
      elseif can > 0 then c.note:SetText(can .. " of " .. e.n .. " ready"); c.note:SetTextColor(Theme:Color("warning"))
      else c.note:SetText("Needs reagents"); c.note:SetTextColor(Theme:Color("warning")) end
      c.chip:Set(nil)
      c.link = r and r.out and itemLink(r.out)
      c.remove.id = e.id
      c:Show()
      prev = c
    else
      c:Hide()
    end
  end
  q.empty:ClearAllPoints()
  q.empty:SetPoint("TOPLEFT", q.head, "BOTTOMLEFT", 0, -12)
  q.empty:SetShown(#queue == 0)
  if #queue == 0 then prev = q.empty end

  local shop = D:Shopping()
  q.shopHead:ClearAllPoints()
  q.shopHead:SetPoint("TOPLEFT", prev, "BOTTOMLEFT", 0, -16)
  q.shopMeta:ClearAllPoints()
  q.shopMeta:SetPoint("RIGHT", q, "RIGHT", 0, 0)
  q.shopMeta:SetPoint("TOP", q.shopHead, "TOP", 0, 0)
  q.shopHead:SetShown(#shop > 0); q.shopMeta:SetShown(#shop > 0)
  prev = q.shopHead
  for i, c in ipairs(q.shop) do
    local s = shop[i]
    if s then
      c:ClearAllPoints()
      c:SetPoint("TOPLEFT", prev, "BOTTOMLEFT", 0, prev == q.shopHead and -6 or -S.gap)
      c:SetPoint("RIGHT", q, "RIGHT")
      c.link = itemLink(s.itemID)
      c.slot:SetItem(D:ItemIcon(s.itemID) or QUESTION)
      c.name:SetText(D:ItemName(s.itemID) or "...")
      c.name:SetTextColor(Theme:Color("text"))
      c.note:SetText(s.have .. " / " .. s.need)
      c.note:SetTextColor(Theme:Color(s.missing > 0 and "danger" or "success"))
      if s.missing > 0 then c.chip:Set(sourceOf(s.itemID, s.have, s.need)) else c.chip:Set("In bags", "textMuted") end
      c:SetAlpha(s.missing > 0 and 1 or 0.6)
      c:Show()
      prev = c
    else
      c:Hide()
    end
  end
  q.more:ClearAllPoints()
  q.more:SetPoint("TOPLEFT", prev, "BOTTOMLEFT", 0, -6)
  q.more:SetText(#shop > #q.shop and ("and " .. (#shop - #q.shop) .. " more") or "")

  local nxt, label = self:NextInQueue(cur)
  q.actions.next:SetLabel(label, true)
  q.actions.next:SetEnabled(nxt ~= nil)
  q.actions.clear:SetEnabled(#queue > 0)
end

-- what Create next would do: the first queued recipe of the open profession
-- you can make; else open the profession of the first one you can
function M:NextInQueue(cur)
  local firstOther
  for _, e in ipairs(D:Queue()) do
    local r = D:Recipe(e.id)
    if r then
      if cur and cur.line == e.line then
        if D:Craftable(r, true) > 0 and not D:Cooldown(r, true) then
          return { recipe = r, n = math.min(e.n, D:Craftable(r, true)) }, "Create next · " .. r.name
        end
      elseif not firstOther and D:Craftable(r, false) > 0 then
        firstOther = e
      end
    end
  end
  if firstOther then
    local me = D:Store()
    local p = me and me.profs[firstOther.line]
    return { open = firstOther.line }, "Open " .. (p and p.name or "profession")
  end
  return nil, "Nothing ready"
end

--------------------------------------------------------------------------
-- Actions
--------------------------------------------------------------------------

function M:Selected()
  for _, r in ipairs(self.recipes or {}) do if r.id == self.selected then return r end end
end

function M:Create(n)
  local r = self:Selected()
  if not r then return end
  if n == "all" then n = D:Craftable(r, true) end
  if not n or n < 1 then return end
  local ok = D:Craft(r.id, n)
  if ok then self.flash = "Making " .. n .. " x " .. r.name end
  self:Refresh()
end

function M:CreateNext()
  local nxt = self:NextInQueue(D:Current())
  if not nxt then return end
  if nxt.open then
    if D:Open(nxt.open) then self.view = "prof" end
    self:Refresh()
    return
  end
  self.selected = nxt.recipe.id
  if D:Craft(nxt.recipe.id, nxt.n) then self.flash = "Making " .. nxt.n .. " x " .. nxt.recipe.name end
  self:Refresh()
end

function M:Enqueue()
  local r = self:Selected()
  local cur = D:Current()
  if not (r and cur) then return end
  D:QueueAdd(r.id, cur.line, self.count)
  self.flash = "Queued " .. self.count .. " x " .. r.name
  self:Refresh()
end

-- a cast landed: count it off the queue
function M:OnCast(spellID)
  if spellID and D:QueueDone(spellID, 1) then self:Soon() end
end

--------------------------------------------------------------------------
-- Refresh
--------------------------------------------------------------------------

ns:RegisterCallback("SCALE_CHANGED", M, function() M:Refresh() end) -- its texts are measured

function M:Refresh()
  local ui = self.ui
  if not ui or not ui:IsVisible() then return end
  local cur = D:Current()
  if not cur then self.view = "all" end
  if self.view == "prof" and cur and self.line ~= cur.line then
    self.line, self.selected, self.count = cur.line, nil, 1
    self.closed = {}
    self.list.offset = 0
  end
  -- the merchant open now: its offers for the queue
  local want, cost, sells = D:MerchantOffers()
  self.offers = sells
  local bn = ui.banner
  if want and #want > 0 then
    local parts = {}
    for _, w in ipairs(want) do table.insert(parts, (D:ItemName(w.itemID) or "?") .. " x" .. w.n) end
    bn.text:SetText("This merchant sells " .. table.concat(parts, ", ") .. " that your queue is missing.")
    bn.buy:SetLabel("Buy missing · " .. Kit:Money(cost, 11))
    bn:Show()
  else
    bn:Hide()
  end
  self:PlaceBody(bn:IsShown())

  local hasTheirs = self.view == "prof" and self:HasTheirs()
  local theirs = self:ShowTheirs(hasTheirs and self.wantTheirs and self.blizzPage:IsShown())
  if theirs then self.view = "prof" end -- (a fight can keep it up)
  self:FillRail(cur)
  local all = self.view == "all"
  self.overview:SetShown(all)
  self.prof:SetShown(not all and not theirs)
  ui.theirs:SetShown(hasTheirs); ui.ours:SetShown(hasTheirs)
  ui.theirs:Paint(theirs); ui.ours:Paint(not theirs)

  local ft = ui.footer
  local missing, total = D:Missing(), 0
  for _, e in ipairs(D:Queue()) do total = total + e.n end
  if total > 0 then
    ft.queue:SetText("Queue: " .. total .. " crafts · " .. (missing > 0
      and (Theme:Escape("warning") .. missing .. " reagents missing|r") or (Theme:Escape("success") .. "all reagents in bags|r")))
  else
    ft.queue:SetText(Theme:Escape("textMuted") .. "Queue empty|r")
  end
  ft.queue:SetTextColor(Theme:Color("textSecondary"))

  if all then
    ui.title:SetText("Professions")
    ui.sub:SetText("")
    ft.name:Hide(); ft.bar:Hide(); ft.tier:Hide()
    self:FillOverview(cur)
    return
  end

  ui.title:SetText(cur and cur.name or "")
  ui.sub:SetText(cur and ("· " .. tierOf(cur.max)) or "")
  if theirs then ft.name:Hide(); ft.bar:Hide(); ft.tier:Hide() return end -- their page has the skill bar
  ft.name:SetText(cur.name or ""); ft.name:Show()
  ft.bar:Set(cur.rank, cur.max); ft.bar:Show()
  local note = tierOf(cur.max)
  if cur.max > 0 and cur.rank >= cur.max and cur.max < 300 then note = note .. Theme:Escape("warning") .. " · at your cap: visit a trainer|r" end
  ft.tier:SetText(note); ft.tier:Show()

  self.lines = self:Lines()
  for _, c in ipairs(self.prof.chips) do c:Paint(c.key == self.filter, c.label .. "  " .. Theme:Escape("textMuted") .. (self.counts[c.key] or 0) .. "|r") end
  if not self:Selected() then
    for _, l in ipairs(self.lines) do if l.recipe then self.selected = l.recipe.id; break end end
  end
  self:FillList()

  local d = self.detail
  d.tabRecipe:Paint(self.tab == "recipe")
  d.tabQueue:Paint(self.tab == "queue", "Queue · " .. #D:Queue())
  d.flash:SetText(self.flash or "")
  d.recipe:SetShown(self.tab == "recipe")
  d.recipe.none:Hide()
  d.queue:SetShown(self.tab == "queue")
  if self.tab == "recipe" then self:FillRecipe(self:Selected(), cur) else self:FillQueue(cur) end
end

-- a cooldown started or ended: the rows you see and the recipe beside them
function M:RefreshCooldowns()
  if not (self.ui and self.ui:IsVisible()) or self.view ~= "prof" or self.theirs then return end
  self:FillList()
  if self.tab == "recipe" then self:FillRecipe(self:Selected(), D:Current()) else self:FillQueue(D:Current()) end
end

-- once, on the next frame. cooldowns: only those changed.
function M:Soon(cooldowns)
  self.pendingAll = self.pendingAll or not cooldowns
  if self.pending then return end
  self.pending = true
  C_Timer.After(0, function()
    local all = M.pendingAll
    M.pending, M.pendingAll = nil, nil
    ns:SafeCall("Professions:refresh", all and M.Refresh or M.RefreshCooldowns, M)
  end)
end

-- read the open profession's recipes again (list updates, crafts, learning)
function M:Read()
  if C_TradeSkillUI.IsDataSourceChanging() then return self:Soon() end -- half a list: an update follows
  local cur, recipes = D:ReadOpen()
  if cur then
    self.recipes = recipes
    if self.wantProf then self.view, self.wantProf = "prof", nil end
  end
  self:Soon()
end

-- the game sends several updates at once (opening, a craft, a skill-up): one read
function M:ReadSoon()
  if self.pendingRead then return end
  self.pendingRead = true
  C_Timer.After(0, function()
    M.pendingRead = nil
    if not _G.ProfessionsFrame:IsShown() then return end -- OnShow reads
    M.deafPages() -- rows Blizzard's lists made since
    ns:SafeCall("Professions:read", M.Read, M)
  end)
end

--------------------------------------------------------------------------
-- Blizzard's frame under ours
--------------------------------------------------------------------------

-- a part of Blizzard's window under ours. keep: its shown state is read by Blizzard's
-- own code, so it stays. deaf(frame): no mouse for it and all in it.
function M:HidePart(child, keep, deaf)
  if keep then
    child:HookScript("OnShow", function(self)
      if M.theirs and self == M.blizzPage then return end
      self:SetAlpha(0); deaf(self)
    end)
  elseif not child:IsProtected() then
    child:Hide()
    child:HookScript("OnShow", function(self) self:Hide() end)
  end
end

--------------------------------------------------------------------------
-- Blizzard's recipe page in our window, for an addon that builds on it
--------------------------------------------------------------------------

-- ForeverRecipes (missing recipes, where they come from, cost and profit) hangs its
-- parts on Blizzard's page and keeps its data to itself, so its page is shown as it
-- is: lifted over our body, its mouse back. Nothing of that addon is called or copied.
local PAGE_W, PAGE_H = 673, 594 -- Blizzard's window
local PAGE_WIDER = 210          -- that addon's own "expanded window"
local PAGE_TOP = 21             -- the page's empty stretch for Blizzard's title row

local heard = setmetatable({}, { __mode = "k" }) -- [frame] = the mouse it had before deaf()

local function remember(f)
  local click, motion, wheel = f:IsMouseClickEnabled(), f:IsMouseMotionEnabled(), f:IsMouseWheelEnabled()
  if click or motion or wheel then heard[f] = { click = click, motion = motion, wheel = wheel } end
end

local function hearAgain(f)
  local was = heard[f]
  if was then
    heard[f] = nil
    f:SetMouseClickEnabled(was.click)
    f:SetMouseMotionEnabled(was.motion)
    f:EnableMouseWheel(was.wheel)
  end
  for _, c in ipairs({ f:GetChildren() }) do hearAgain(c) end
end

function M:HasTheirs()
  return self.blizzPage ~= nil and ns.Compat.IsAddOnLoaded("ForeverRecipes")
end

-- a click on "Shards" / "ForeverRecipes": kept for the next time
function M:WantTheirs(on)
  self.wantTheirs = on
  ns:GetModule("Professions").db.foreverRecipes = on
  local cur = D:Current()
  if on and cur and not self.blizzPage:IsShown() then D:Open(cur.line) end -- Blizzard is on its overview
  self:Refresh()
end

-- returns whether it is up (in a fight a protected page stays as it is)
function M:ShowTheirs(on)
  on = on and true or false
  local page, tf = self.blizzPage, _G.ProfessionsFrame
  if not page or (not on and not self.theirs) then return false end
  if InCombatLockdown() and (page:IsProtected() or tf:IsProtected()) then
    if on ~= (self.theirs or false) and not self.theirsLater then
      self.theirsLater = true
      ns:RunAfterCombat(function() M.theirsLater = nil; M:Refresh() end)
    end
    return self.theirs or false
  end
  local switched = on ~= (self.theirs or false)
  self.theirs = on
  if not on then
    page:SetScale(1)
    page:ClearAllPoints()
    page:SetAllPoints(tf)
    page:SetFrameLevel(self.pageLevel)
    page:SetAlpha(0)
    self.deafPages()
    self.setWidth(S[1])
    return false
  end
  if switched then
    self.pageLevel = page:GetFrameLevel()
    page:SetFrameLevel(self.ui:GetFrameLevel() + 40)
    page:SetAlpha(1)
    hearAgain(page)
    if page.TutorialButton then -- it stands over our title row
      page.TutorialButton:SetAlpha(0)
      page.TutorialButton:EnableMouse(false)
    end
    self.setWidth(RAIL_W + PAGE_W)
  end
  -- the room between the title row (or the merchant banner) and the footer
  local db = _G.ForeverRecipesDB
  local w = PAGE_W + (type(db) == "table" and db.expandedWindow == true and PAGE_WIDER or 0)
  local h = self.windowH - self.ui.body.y - FOOT_H + PAGE_TOP
  local scale = math.min(1, h / PAGE_H)
  page:SetScale(scale)
  page:ClearAllPoints()
  page:SetPoint("TOP", self.ui.body, "TOP", RAIL_W / 2 / scale, PAGE_TOP / scale)
  page:SetSize(w, h / scale)
  return true
end

function M:BuildSkin()
  local tf = _G.ProfessionsFrame
  if not tf then return false end
  local theirs = { tf:GetChildren() }
  Skin:Window(tf, { titleHeight = TITLE_H })
  M.blizzPage = tf.CraftingPage
  -- protected frames can't be touched in combat (skill-ups fire SKILL_LINES_CHANGED
  -- mid-fight): skip them and go over the pages again once combat ends
  local deafLater
  local function deaf(f)
    if InCombatLockdown() and f.IsProtected and f:IsProtected() then
      if not deafLater then
        deafLater = true
        ns:RunAfterCombat(function() deafLater = nil; if M.deafPages then M.deafPages() end end)
      end
      return
    end
    remember(f)
    if f.EnableMouse then pcall(f.EnableMouse, f, false) end
    if f.EnableMouseWheel then pcall(f.EnableMouseWheel, f, false) end
    for _, c in ipairs({ f:GetChildren() }) do deaf(c) end
  end
  -- the pages keep their shown state (Blizzard's own logic reads it, e.g.
  -- whether closing a trade skill closes the window): invisible and deaf only
  local keepState = { [tf.BookPage or 0] = true, [tf.CraftingPage or 0] = true, [tf.SpecPage or 0] = true, [tf.OrdersPage or 0] = true }
  local close = tf.CloseButton or (tf:GetName() and _G[tf:GetName() .. "CloseButton"])
  M.covers = {}
  for _, child in ipairs(theirs) do
    if child ~= tf.skinPanel and child ~= close then
      child:SetAlpha(0)
      deaf(child)
      table.insert(M.covers, child)
      M:HidePart(child, keepState[child], deaf)
    end
  end
  M.deafPages = function()
    for f in pairs(keepState) do
      if type(f) == "table" and f.GetChildren and not (M.theirs and f == M.blizzPage) then deaf(f) end
    end
  end
  for _, region in ipairs({ tf:GetRegions() }) do
    if region:IsObjectType("FontString") then region:SetAlpha(0) end
  end
  if tf.TitleContainer then tf.TitleContainer:SetAlpha(0) end

  -- a large UI scale leaves a low screen: the window row starts 100 px down (Core/Windows.lua)
  local size = { S[1], math.min(S[2], math.max(560, math.floor(UIParent:GetHeight() - 110))) }
  tf:SetSize(size[1], size[2])
  M.windowH = size[2]
  M.setWidth = function(w) size[1] = w; tf:SetSize(w, size[2]) end
  local function keep(self)
    if self.skinSizing then return end
    local w, h = self:GetSize()
    if w ~= size[1] or h ~= size[2] then
      self.skinSizing = true; self:SetSize(size[1], size[2]); self.skinSizing = nil
    end
  end
  hooksecurefunc(tf, "SetWidth", keep)
  hooksecurefunc(tf, "SetHeight", keep)
  hooksecurefunc(tf, "SetSize", keep)
  Skin:InRow(tf, "menu") -- docs/WINDOWS.md

  M:Build(tf)
  M.wantTheirs = ns:GetModule("Professions").db.foreverRecipes
  -- that addon widens the window itself: its page follows
  M.ui:HookScript("OnSizeChanged", function() if M.theirs then M:Soon() end end)

  local ev = CreateFrame("Frame")
  for _, e in ipairs({ "TRADE_SKILL_SHOW", "TRADE_SKILL_CLOSE", "TRADE_SKILL_LIST_UPDATE", "TRADE_SKILL_DATA_SOURCE_CHANGED",
    "SKILL_LINES_CHANGED", "NEW_RECIPE_LEARNED", "MERCHANT_SHOW",
    "MERCHANT_CLOSED", "ADDON_ACTION_FORBIDDEN", "SPELL_UPDATE_COOLDOWN" }) do
    pcall(ev.RegisterEvent, ev, e)
  end
  pcall(ev.RegisterUnitEvent, ev, "UNIT_SPELLCAST_SUCCEEDED", "player")
  ev:SetScript("OnEvent", function(_, e, a1, _, a3)
    if e == "ADDON_ACTION_FORBIDDEN" then
      if a1 == "Shards_Interface" then M.flash = "The game blocked that from Shards" ; M:Soon() end
      return
    end
    if e == "UNIT_SPELLCAST_SUCCEEDED" then return M:OnCast(a3) end
    if e == "TRADE_SKILL_SHOW" then M.view = "prof"; M.wantProf = true end
    if e == "TRADE_SKILL_SHOW" or e == "TRADE_SKILL_LIST_UPDATE" or e == "TRADE_SKILL_DATA_SOURCE_CHANGED"
      or e == "NEW_RECIPE_LEARNED" or e == "SKILL_LINES_CHANGED" then
      if tf:IsShown() then M:ReadSoon() end
      return
    end
    if tf:IsShown() then M:Soon(e == "SPELL_UPDATE_COOLDOWN") end
  end)
  D:Watch(function() if tf:IsShown() then M:Soon() end end)
  tf:HookScript("OnShow", function()
    M.flash = nil
    M.wantTheirs = ns:GetModule("Professions").db.foreverRecipes
    M.view = D:Current() and "prof" or "all"
    ns:SafeCall("Professions:read", M.Read, M)
    ns:SafeCall("Professions:refresh", M.Refresh, M)
  end)
  tf:HookScript("OnHide", function() M.flash = nil end)
  if tf:IsShown() then ns:SafeCall("Professions:read", M.Read, M) end
end

-- /shards professions: what the window and the game see
function M:Report()
  local ts = C_TradeSkillUI
  ns:Print(("professions: C_TradeSkillUI=%s frame=%s shown=%s view=%s"):format(tostring(ts ~= nil),
    tostring(_G.ProfessionsFrame ~= nil), tostring(_G.ProfessionsFrame and _G.ProfessionsFrame:IsShown()), tostring(self.view)))
  for _, p in ipairs(D:List()) do
    ns:Print(("  %s line=%s %d/%d primary=%s window=%s spell=%s"):format(p.name, tostring(p.line), p.rank, p.max,
      tostring(p.primary), tostring(p.window), tostring(p.spellID)))
  end
  local cur = D:Current()
  if cur then
    ns:Print(("open: %s line=%s %d/%d recipes=%d ready=%s allIDs=%s"):format(cur.name, tostring(cur.line), cur.rank, cur.max,
      #(self.recipes or {}), tostring(D.call(ts.IsTradeSkillReady)), tostring(ts.GetAllRecipeIDs ~= nil)))
    local r = self:Selected()
    if r then
      ns:Print(("  selected %s id=%d diff=%s trivial=%s ups=%s out=%s reagents=%d craftable=%d cd=%s"):format(r.name, r.id,
        tostring(r.diff), tostring(r.trivial), tostring(r.ups), tostring(r.out), #(r.uses or {}), D:Craftable(r, true),
        tostring(D:Cooldown(r, true))))
    end
  else
    ns:Print("no profession open")
  end
  ns:Print(("queue: %d recipes, %d reagents missing"):format(#D:Queue(), D:Missing()))
end

--------------------------------------------------------------------------
-- The module
--------------------------------------------------------------------------

local Professions = ns:NewModule("Professions", {
  defaults = { foreverRecipes = false }, -- which recipe page was up last (M:WantTheirs)
  settings = {
    { section = "Shopping", pad = "follow", desc = "The queue's shopping list, where you buy reagents." },
    { key = "merchantStrip", type = "toggle", default = true, label = "At merchants",
      desc = "A strip on the merchant window when it sells reagents your queue is missing, with Buy missing." },
    { key = "auctionDock", type = "toggle", default = true, label = "At the Auction House",
      desc = "A narrow panel beside the Auction House: your queue's shopping list and recipes, each reagent one click from a search." },
  },
})

Professions.View = M -- (ProfessionsPad.lua)

function Professions:OnEnable()
  ns.ProfessionsSkin = M -- /shards professions
  Skin:Register("professions", "Professions (our recipe list, queue)", function() return M:BuildSkin() end, "Blizzard_Professions")
  if ns.ProfDock then ns.ProfDock:Enable(self) end
end

function Professions:OnSettingChanged()
  if ns.ProfDock then ns.ProfDock:Refresh() end
end
