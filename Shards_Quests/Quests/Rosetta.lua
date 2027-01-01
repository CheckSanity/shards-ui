local ns = Shards -- the core's namespace (this file is part of a load-on-demand pack)

-- ForeverRosettaStone (third-party addon): its translation beside the quest
-- window, the NPC dialogue and books, in our look.
--   why     it copies Blizzard's window: the parchment, the text's place and
--           width, the scroll bar, all measured from the frames ours hide
--   how     its frame, buttons and logic stay (what to show, when, pad focus);
--           after each of its refreshes (ten a second) the art is off and the
--           text is laid out again by us: the quest page's fonts and insets,
--           as wide as the window, as tall as the text needs
--   when    quests and NPCs with our quest window (questLook), books with the
--           "Books and letters" skin

local M = ns:GetModule("Quests")
local Theme, Kit, Skin = ns.Theme, ns.Kit, ns.Skin
local Plain = ns.Compat.Plain

local GAP = 8                       -- between the window and the translation
local PAD_X, BAR_W = 18, 10         -- text inset; the scroll bar's lane on the right
local TOP, BOTTOM = Skin.TITLE_H + 14, 14
local MAX_SCREEN = 0.85             -- the quest window's own limit
local ICON, ICON_GAP = 16, 6

-- weight, size, colour, line spacing, space above
local ROLES = {
  heading = { "semibold", 17, "text", 0, 0 },
  header = { "semibold", 12, "textSecondary", 0, 20 },
  body = { "reading", 13, "text", 3, 8 },
  book = { "reading", 14, "text", 3, 10 },
  row = { "medium", 12, "text", 0, 8 },
  count = { "semibold", 11, "text", 0, 0 },
}
local ITEM_ICON, ITEM_PAD, ITEM_GAP = 28, 4, 4 -- a required or reward item: its icon, the room around it, between two

-- its sections name the Blizzard text they stand for
local SOURCES = {
  QuestInfoTitleHeader = "heading", QuestProgressTitleText = "heading",
  QuestInfoObjectivesHeader = "header", QuestInfoDescriptionHeader = "header",
  CurrentQuestsText = "header", AvailableQuestsText = "header",
}

local function roleOf(section, book)
  if section.rowHeight then return "row" end
  for name, role in pairs(SOURCES) do
    if section.source ~= nil and section.source == _G[name] then return role end
  end
  return book and "book" or "body"
end

-- scripts Inter and Golos don't have: its own font stays
local OWN_FONT = { thTH = true, zhCN = true, zhTW = true, koKR = true }

local function dressText(fs, role, locale, text)
  local spec = ROLES[role]
  local path = locale == "ruRU" and Theme.media.fontGolos or Theme:Font(spec[1])
  if OWN_FONT[locale] or not path then path = fs:GetFont() end
  if path then fs:SetFont(path, Theme:TextSize(spec[2]), "") end
  fs:SetSpacing(spec[4])
  fs:SetTextColor(Theme:Color(spec[3]))
  fs:SetShadowColor(0, 0, 0, 0.8)
  fs:SetShadowOffset(1, -1)
  -- black is for parchment; and set again: a font swapped under a text can blank it
  fs:SetText((tostring(text or ""):gsub("|c[fF][fF]000000", "")))
end

-- as tall as the text needs, never shorter than the window beside it
local function fit(reader)
  local frame, body = reader.frame, reader.body
  local _, source = frame:GetPoint(1)
  local own = source and source ~= UIParent and Plain(source:GetHeight()) or 280
  local scale = Plain(frame:GetScale()) or 1
  local screen = (Plain(UIParent:GetHeight()) or 800) / (scale > 0 and scale or 1)
  local need = TOP + (body.textHeight or 0) + (body.spacerHeight or 0) + BOTTOM
  local h = math.floor(math.max(own, math.min(screen * MAX_SCREEN, need)) + 0.5)
  if math.abs((Plain(frame:GetHeight()) or 0) - h) > 0.5 then frame:SetHeight(h) end
  body.frame.ScrollBar:SetAlpha(need > h + 1 and 1 or 0)
end

local function layout(reader)
  local body = reader.body
  if not body.lastSections then return end
  local width = (Plain(reader.frame:GetWidth()) or 0) - PAD_X * 2
  if width < 100 then return end
  body.child:SetWidth(width)
  local y = 0
  local function place(fs, role, first)
    if not first then y = y + ROLES[role][5] end
    fs:ClearAllPoints()
  end

  -- a book's name: its own line sat on the header, ours opens the page
  local name = reader.title and reader.title:IsShown() and reader.title:GetText()
  local heading = reader.shardsHeading
  if name and name ~= "" then
    if not heading then
      heading = body.child:CreateFontString(nil, "ARTWORK")
      heading:SetJustifyH("LEFT")
      reader.shardsHeading = heading
    end
    place(heading, "heading", true)
    heading:SetWidth(width)
    dressText(heading, "heading", body.locale, name)
    heading:SetPoint("TOPLEFT", 0, 0)
    heading:Show()
    y = heading:GetStringHeight()
  elseif heading then
    heading:Hide()
  end

  for i, section in ipairs(body.lastSections) do
    local fs, icon = body.sections[i], body.rowIcons[i]
    if fs then
      local role = roleOf(section, reader.title ~= nil)
      local indent = section.icon and icon and ICON + ICON_GAP or 0
      place(fs, role, y == 0)
      fs:SetWidth(width - indent)
      dressText(fs, role, body.locale, section.text)
      fs:SetPoint("TOPLEFT", body.child, "TOPLEFT", indent, -y)
      local h = fs:GetStringHeight()
      if indent > 0 then
        icon:SetSize(ICON, ICON)
        icon:ClearAllPoints()
        icon:SetPoint("TOPLEFT", body.child, "TOPLEFT", 0, -y + 1)
        h = math.max(h, ICON)
      end
      y = y + h
    end
  end
  body.textHeight = y
  body:UpdateScrollRange()
  fit(reader)
end

--------------------------------------------------------------------------
-- Required items and rewards. The addon copies Blizzard's own (texts, icons, card art) under the
-- text at every refresh, sized for Blizzard's two narrow columns and its font. After it, each item
-- is a row of ours, as wide as the page; labels, money and experience keep their order.
--------------------------------------------------------------------------

local function offset(region)
  local _, _, _, x, y = region:GetPoint(1)
  return Plain(x) or 0, Plain(y) or 0
end

-- what was copied this time: the items (by the addon's unseen button over each) and the rest
local function copied(reader)
  local body = reader.body
  local own = reader.shardsOwn or {}
  reader.shardsOwn = own -- our rows' art
  local skip = {}
  for _, set in ipairs({ body.sections, body.rowIcons, own }) do for _, r in pairs(set) do skip[r] = true end end
  if reader.shardsHeading then skip[reader.shardsHeading] = true end
  local items, loose = {}, {}
  for _, b in ipairs({ body.child:GetChildren() }) do
    if b.rewardSource and b:IsShown() then
      local x, y = offset(b)
      items[#items + 1] = { button = b, x = x, y = y, w = b:GetWidth(), h = b:GetHeight(), parts = {} }
    end
  end
  for _, r in ipairs({ body.child:GetRegions() }) do
    if not skip[r] and r:IsShown() then
      local x, y = offset(r)
      local home
      for _, it in ipairs(items) do
        if x >= it.x - 4 and x < it.x + it.w and y <= it.y + 4 and y > it.y - it.h then home = it break end
      end
      if home then home.parts[#home.parts + 1] = r
      else loose[#loose + 1] = { region = r, x = x, y = y, w = r:GetWidth(), h = r:GetHeight() } end
    end
  end
  return items, loose
end

local function isCount(text) return text ~= nil and tostring(text):find("^[%d%s.,/]+$") ~= nil end

-- an item's row; returns its height
local function layItem(reader, it, n, y, width)
  local body, own = reader.body, reader.shardsOwn
  local left = ITEM_PAD * 2 + ITEM_ICON + 4
  local name
  for _, r in ipairs(it.parts) do
    if r:IsObjectType("FontString") and not isCount(r:GetText()) then
      if name then r:SetAlpha(0) else name = r end
    end
  end
  local h = ITEM_ICON + ITEM_PAD * 2
  if name then
    dressText(name, "row", body.locale, name:GetText())
    name:SetWordWrap(true)
    name:SetJustifyH("LEFT")
    name:SetJustifyV("MIDDLE")
    name:SetSize(width - left - ITEM_PAD * 2, 0)
    h = math.max(h, math.ceil(name:GetStringHeight()) + ITEM_PAD * 2)
    name:ClearAllPoints()
    name:SetPoint("LEFT", body.child, "TOPLEFT", left, -y - h / 2)
  end
  local iconY = -y - (h - ITEM_ICON) / 2
  for _, r in ipairs(it.parts) do
    if r:IsObjectType("Texture") then
      local w, tall = r:GetWidth(), r:GetHeight()
      r:ClearAllPoints()
      if w >= 20 and math.abs(w - tall) < 4 then -- the icon, and its rim
        r:SetSize(ITEM_ICON, ITEM_ICON)
        r:SetPoint("TOPLEFT", body.child, "TOPLEFT", ITEM_PAD, iconY)
      else
        r:SetAlpha(0) -- the card's parchment art
      end
    elseif r ~= name and isCount(r:GetText()) then
      dressText(r, "count", nil, r:GetText())
      r:SetSize(0, 0)
      r:ClearAllPoints()
      r:SetPoint("BOTTOMRIGHT", body.child, "TOPLEFT", ITEM_PAD + ITEM_ICON - 1, iconY - ITEM_ICON + 1)
    end
  end
  local bg = own[n]
  if not bg then
    bg = body.child:CreateTexture(nil, "BACKGROUND", nil, -1)
    own[n] = bg
  end
  bg:SetColorTexture(Theme:Color("row"))
  bg:ClearAllPoints()
  bg:SetPoint("TOPLEFT", body.child, "TOPLEFT", 0, -y)
  bg:SetSize(width, h)
  bg:Show()
  it.button:ClearAllPoints()
  it.button:SetPoint("TOPLEFT", body.child, "TOPLEFT", 0, -y)
  it.button:SetSize(width, h)
  return h
end

-- labels, money, experience: what stood on one line stays on one; returns its height
local function layLine(reader, line, y, width)
  local body = reader.body
  local left = line[1].x
  for _, e in ipairs(line) do left = math.min(left, e.x) end
  local h = 0
  for _, e in ipairs(line) do
    local r = e.region
    local x = e.x - left
    if r:IsObjectType("FontString") then
      local text = r:GetText()
      dressText(r, isCount(text) and "count" or "header", body.locale, text)
      if not isCount(text) then
        r:SetWordWrap(true)
        r:SetSize(#line == 1 and width or 0, 0)
      end
      e.h = math.ceil(r:GetStringHeight())
    end
    e.to = x
    h = math.max(h, e.h)
  end
  for _, e in ipairs(line) do
    e.region:ClearAllPoints()
    e.region:SetPoint("TOPLEFT", body.child, "TOPLEFT", e.to, -y - (h - e.h) / 2)
  end
  return h
end

-- Its refresh measures the page with its own, lower copy and pulls a page scrolled to the end back
-- up: where the page stood before that.
local function pulledFrom(reader)
  local body, key = reader.body, reader.contentKey
  local scroll = body.frame
  local at = reader.shardsScroll
  if not at then
    at = { now = scroll:GetVerticalScroll() }
    reader.shardsScroll = at
    scroll:HookScript("OnVerticalScroll", function(_, offset) at.before, at.now, at.when = at.now, offset, GetTime() end)
  end
  local same = at.key == key
  at.key = key
  if not same or at.when ~= GetTime() or not at.before or at.before <= at.now then return nil end
  local theirs = body.textHeight + body.spacerHeight - scroll:GetHeight()
  return math.abs(at.now - math.max(0, theirs)) < 1 and at.before or nil
end

local function layRewards(reader)
  local body = reader.body
  local back = pulledFrom(reader)
  for _, bg in ipairs(reader.shardsOwn or {}) do bg:Hide() end
  if (body.spacerHeight or 0) <= 0 or not body.lastSections then return end
  local width = (Plain(reader.frame:GetWidth()) or 0) - PAD_X * 2
  if width < 100 then return end
  local items, loose = copied(reader)
  -- the lines, from the top; big art between them (seals, dividers) isn't ours to show
  local rows = {}
  for _, it in ipairs(items) do rows[#rows + 1] = it end
  table.sort(loose, function(a, b) if a.y ~= b.y then return a.y > b.y end return a.x < b.x end)
  local line
  for _, e in ipairs(loose) do
    if e.region:IsObjectType("Texture") and (e.w > 40 or e.h > 40) then
      e.region:SetAlpha(0)
    elseif line and line.y - e.y < 8 then
      line[#line + 1] = e
    else
      line = { e, x = e.x, y = e.y }
      rows[#rows + 1] = line
    end
  end
  if #rows == 0 then return end
  table.sort(rows, function(a, b) if math.abs(a.y - b.y) > 2 then return a.y > b.y end return a.x < b.x end)
  local y = body.textHeight or 0
  local n, before = 0, nil
  for _, row in ipairs(rows) do
    local kind = row.button and "item" or "line"
    if kind == "line" then y = y + (before == nil and ROLES.header[5] or 12)
    else y = y + (before == "item" and ITEM_GAP or 8) end
    if kind == "item" then
      n = n + 1
      y = y + layItem(reader, row, n, y, width)
    else
      y = y + layLine(reader, row, y, width)
    end
    before = kind
  end
  body.spacerHeight = y - (body.textHeight or 0) + 4
  body:UpdateScrollRange()
  if back then body:ScrollTo(back) end
end

-- a new text: laid out now, and once more next frame (a font still loading
-- measures wrong)
local function relayout(reader)
  ns:SafeCall("Quests:rosettaLayout", layout, reader)
  if reader.shardsQueued then return end
  reader.shardsQueued = true
  C_Timer.After(0, function()
    reader.shardsQueued = nil
    if reader.frame:IsShown() then ns:SafeCall("Quests:rosettaLayout", layout, reader) end
  end)
end

-- it hangs edge to edge on the window, left or right: a gap between them
local function keepGap(frame)
  if frame.shardsPlacing then return end
  local point, source, relPoint = frame:GetPoint(1)
  if not source or (point ~= "TOPLEFT" and point ~= "TOPRIGHT") then return end
  frame.shardsPlacing = true
  frame:ClearAllPoints()
  frame:SetPoint(point, source, relPoint, point == "TOPRIGHT" and -GAP or GAP, 0)
  frame.shardsPlacing = nil
end

local function dress(reader)
  reader.shardsDressed = true
  local frame, body = reader.frame, reader.body
  Skin:Window(frame)
  Skin.Hide(frame.TitleContainer and frame.TitleContainer.TitleIcon)
  Skin.Hide(frame.TitleIcon)

  -- its Options menu: in the title row, left of the close button
  local options = reader.options
  if options then
    M.FooterButton(options, "ghost")
    options:SetSize(72, 24)
    Skin:Pin(options, { "RIGHT", frame, "TOPRIGHT", -36, -Skin.TITLE_H / 2 })
    Skin:Pin(frame.TitleContainer.TitleText, { "LEFT", frame, "TOPLEFT", 14, -Skin.TITLE_H / 2 },
      { "RIGHT", frame, "TOPRIGHT", -114, -Skin.TITLE_H / 2 })
  end

  Skin:Pin(body.frame, { "TOPLEFT", frame, "TOPLEFT", PAD_X, -TOP },
    { "BOTTOMRIGHT", frame, "BOTTOMRIGHT", -PAD_X, BOTTOM })
  local bar = body.frame.ScrollBar
  Skin:ScrollBar(bar)
  Skin:Pin(bar, { "TOPLEFT", body.frame, "TOPRIGHT", PAD_X - BAR_W - 4, 0 },
    { "BOTTOMLEFT", body.frame, "BOTTOMRIGHT", PAD_X - BAR_W - 4, 0 })

  hooksecurefunc(frame, "SetPoint", keepGap)
  keepGap(frame)
  hooksecurefunc(body, "SetSections", function() relayout(reader) end)
  Theme:Paint(body.child, function() relayout(reader) end) -- lays it out now, and on a theme switch
end

-- the tab that opens a closed translation again: its icon on our panel
local function dressBookmark(b)
  b.shardsDressed = true
  for _, region in ipairs({ b:GetRegions() }) do
    if region ~= b.Icon and region:IsObjectType("Texture") then region:SetAlpha(0) end
  end
  local bg = b:CreateTexture(nil, "BACKGROUND", nil, -8)
  bg:SetPoint("TOPLEFT", b.Icon, "TOPLEFT", -6, 6)
  bg:SetPoint("BOTTOMRIGHT", b.Icon, "BOTTOMRIGHT", 6, -6)
  Theme:Paint(bg, function(t) t:SetColorTexture(Theme:Color("surface")) end)
end

-- after each of its refreshes
local function follow(reader, bookmark)
  if bookmark and not bookmark.shardsDressed then dressBookmark(bookmark) end
  if not reader or not reader.frame:IsShown() then return end
  if not reader.shardsDressed then dress(reader) end
  -- the art it makes as it goes: a book's material, an inset
  local n = reader.content:GetNumRegions()
  if reader.shardsArt ~= n then
    reader.shardsArt = n
    Skin:Strip(reader.content)
  end
  local inset = reader.frame.questInset
  if inset then inset:SetAlpha(0) end
  if reader.title then reader.title:SetAlpha(0) end
  if reader.SyncRewards then ns:SafeCall("Quests:rosettaRewards", layRewards, reader) end
  fit(reader) -- it takes the window's height again when that changes
end

function M:SkinRosetta()
  local frs = _G.ForeverRosettaStone
  if not frs or not frs.UpdateQuestInteraction then return false end
  hooksecurefunc(frs, "UpdateQuestInteraction", function(a)
    ns:SafeCall("Quests:rosetta", follow, a.questInteractionReader, a.questInteractionBookmark)
  end)
  if frs.UpdateBookReader then
    hooksecurefunc(frs, "UpdateBookReader", function(a)
      if not Skin:Enabled("itemText") then return end -- the book itself is Blizzard's: so is this
      ns:SafeCall("Quests:rosettaBook", follow, a.bookReader, a.bookBookmark)
    end)
  end
end
