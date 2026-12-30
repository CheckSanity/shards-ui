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
}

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
