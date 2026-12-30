local addonName, ns = ...

-- The settings window (prototype: "Shards settings prototype" canvas).
--   sidebar   Home, General, Profiles, modules by category, Advanced
--   Home      every module as a tile with its switch
--   module    header (switch, what it replaces) + its schema page; a module
--             that isn't running shows an overview card instead
--   banner    "N changes apply after a UI reload" while anything is pending
--   search    every setting of every loaded module, General and Advanced
--
-- Kept for modules: Config.frame, Config:Toggle(), Config:ShowPage(key),
-- Config:RebuildPage(key) ("module:<Name>" or a page key).

local L = ns.L
local Theme, Kit, Widgets, Settings, Catalogue = ns.Theme, ns.Kit, ns.Widgets, ns.Settings, ns.Catalogue

local Config = { pages = {} }
ns.Config = Config

local WIDTH, HEIGHT, SIDEBAR, TITLE_H = 1000, 680, 204, 48
local PAD = 24
local CONTENT_W = WIDTH - SIDEBAR - PAD * 2 - 10

local function plain(v) return ns.Compat.Plain(v) or 0 end
local tex, paint = Widgets.Tex, Widgets.Paint

-- icons for module tiles (game icons, present on every client)
local ICONS = {
  UnitFrames = "INV_Misc_Head_Human_01", CastBars = "Spell_Nature_Lightning", Auras = "Spell_Holy_WordFortitude",
  ActionBars = "Ability_Warrior_BattleShout", Nameplates = "Ability_Hunter_SniperShot", CombatText = "Ability_Rogue_Ambush",
  Meter = "INV_Sword_27", MissingBuffs = "Spell_Holy_GreaterBlessingofKings", Minimap = "INV_Misc_Map_01",
  Strip = "INV_Misc_PocketWatch_02", Tooltips = "INV_Misc_Note_03", Chat = "Spell_Holy_Silence",
  ChatBubbles = "Spell_Holy_PrayerOfHealing02", Emotes = "Spell_Shadow_Charm", Skins = "INV_Misc_Gear_01",
  Bags = "INV_Misc_Bag_08", Vendor = "INV_Misc_Coin_01", Loot = "INV_Box_01", Merchant = "INV_Misc_Coin_02", Trainer = "INV_Misc_Book_11",
  Mail = "INV_Letter_01", Fishing = "Trade_Fishing", ItemTips = "INV_Misc_Note_01", Quests = "INV_Misc_Book_07", QuestTracker = "INV_Misc_Note_06",
  Hawks = "Spell_Nature_RavenForm", Graphics = "INV_Misc_Spyglass_03",
}
local function iconOf(id) return "Interface\\Icons\\" .. (ICONS[id] or "INV_Misc_QuestionMark") end

local STATE_TEXT = {
  on = "On", off = "Off", starting = "On after reload", stopping = "Off after reload",
  disabled = "Turned off in the AddOns list", missing = "Not installed", failed = "Failed to load",
}

--------------------------------------------------------------------------
-- small builders
--------------------------------------------------------------------------

local function text(parent, size, weight, colorKey)
  local fs = Theme:CreateFontString(parent, size or 12, "OVERLAY", nil, weight or "medium")
  fs:SetJustifyH("LEFT")
  if colorKey then fs:SetTextColor(Theme:Color(colorKey)) end
  return fs
end

-- fixed: without the one for its state (Home's tiles show that themselves)
local function badgesFor(parent, id, fixed)
  local entry = Catalogue:Get(id)
  local list = {}
  if entry.experimental then table.insert(list, Widgets:Badge(parent, "Experimental", "warning")) end
  if entry.replaces then table.insert(list, Widgets:Badge(parent, "Replaces Blizzard", "neutral")) end
  if entry.class then
    local name = (LOCALIZED_CLASS_NAMES_MALE and LOCALIZED_CLASS_NAMES_MALE[entry.class]) or entry.class
    table.insert(list, Widgets:Badge(parent, name, "class", entry.class))
  end
  local st = not fixed and ns.Packs:ModuleState(id) or "on"
  if st ~= "on" and st ~= "off" then table.insert(list, Widgets:Badge(parent, STATE_TEXT[st], "warning")) end
  return list
end

local function rowOf(frames, anchor, x, gap)
  local prev
  for _, f in ipairs(frames) do
    f:ClearAllPoints()
    if prev then f:SetPoint("LEFT", prev, "RIGHT", gap or 4, 0) else f:SetPoint("LEFT", anchor, "RIGHT", x or 8, 0) end
    prev = f
  end
end

-- a fresh page frame (scroll child) with its own gamepad list
local function newPage()
  local f = CreateFrame("Frame", nil, Config.frame.scroll)
  f:SetWidth(CONTENT_W)
  f:Hide()
  return f
end

local function setHeight(f, h)
  f:SetHeight(math.max(1, h + PAD))
end

--------------------------------------------------------------------------
-- Pages
--------------------------------------------------------------------------

-- builders[key](f) makes a page. f.Renew: the page is kept for good and filled again each time it is
-- shown or rebuilt (Home, search); the others are thrown away and made anew.
local builders = {}

-- Home: tiles ----------------------------------------------------------------

Config.filter = "all"

local TILE_COLS, TILE_GAP, TILE_H = 3, 8, 112
local TILE_W = math.floor((CONTENT_W - TILE_GAP * (TILE_COLS - 1)) / TILE_COLS)

local function moduleTile(f, m)
  local tile = CreateFrame("Button", nil, f)
  tile:SetSize(TILE_W, TILE_H)
  tile.bg = tex(tile, "BACKGROUND", "settingsRow")
  tile.bg:SetAllPoints()
  tile:SetScript("OnEnter", function(self) paint(self.bg, "settingsRowHover") end)
  tile:SetScript("OnLeave", function(self) paint(self.bg, "settingsRow") end)
  tile:SetScript("OnClick", function() Config:ShowPage(m.id) end)
  local icon = tile:CreateTexture(nil, "ARTWORK")
  icon:SetSize(28, 28)
  icon:SetPoint("TOPLEFT", 12, -12)
  icon:SetTexture(iconOf(m.id))
  icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
  local name = text(tile, 13, "semibold")
  name:SetPoint("LEFT", icon, "RIGHT", 10, 0)
  name:SetText(m.label)
  tile.switch = Widgets:Switch(tile, function() return ns:IsModuleEnabled(m.id) end,
    function(v) ns:SetModuleEnabled(m.id, v, true); Config:RebuildPage("home") end, true)
  tile.switch:SetPoint("TOPRIGHT", -12, -17)
  local sum = text(tile, 12, "medium", "textMuted")
  sum:SetPoint("TOPLEFT", 12, -48)
  sum:SetWidth(TILE_W - 24)
  sum:SetText(m.summary)
  if sum.SetMaxLines then sum:SetMaxLines(2) end
  local badges = badgesFor(tile, m.id, true)
  local state = Widgets:Badge(tile, "", "warning")
  table.insert(badges, state)
  local prev
  for _, b in ipairs(badges) do
    if prev then b:SetPoint("LEFT", prev, "RIGHT", 4, 0) else b:SetPoint("BOTTOMLEFT", 12, 10) end
    prev = b
  end
  function tile:Renew()
    local on = ns:IsModuleEnabled(m.id)
    icon:SetDesaturated(not on)
    icon:SetAlpha(on and 1 or 0.6)
    name:SetTextColor(Theme:Color(on and "text" or "textSecondary"))
    self.switch:Refresh()
    local st = ns.Packs:ModuleState(m.id)
    local word = st ~= "on" and st ~= "off" and STATE_TEXT[st] or nil
    state:SetShown(word ~= nil)
    if word then state:Set(word, "warning") end
  end
  return tile
end

builders.home = function(f)
  local title = text(f, 20, "semibold", "text")
  title:SetPoint("TOPLEFT", 0, 0)
  title:SetText("Modules")
  local desc = text(f, 12, "medium", "textMuted")
  desc:SetPoint("TOPLEFT", title, "BOTTOMLEFT", 0, -4)
  desc:SetWidth(CONTENT_W - 220)
  desc:SetText("Turn on what you want from Shards. A module that is off loads none of its code, and the game's own frames are used instead.")
  local filter = Widgets:Segments(f, { { "all", "All" }, { "on", "On" }, { "off", "Off" } },
    function() return Config.filter end, function(v) Config.filter = v; Config:RebuildPage("home") end)
  filter:SetPoint("TOPRIGHT", 0, -2)

  local top = 26 + plain(desc:GetStringHeight()) + 20
  local heads, tiles = {}, {}
  function f:Renew()
    filter:Refresh()
    local y = top
    for _, cat in ipairs(Catalogue.categories) do
      local n = 0
      for _, m in ipairs(Catalogue.modules) do
        if m.category == cat.key and Catalogue:IsOffered(m.id) then
          local tile = tiles[m.id]
          local show = Config.filter == "all" or (Config.filter == "on") == ns:IsModuleEnabled(m.id)
          if show then
            if not tile then
              tile = moduleTile(self, m)
              tiles[m.id] = tile
            end
            local col, row = n % TILE_COLS, math.floor(n / TILE_COLS)
            tile:SetPoint("TOPLEFT", col * (TILE_W + TILE_GAP), -(y + 22 + row * (TILE_H + TILE_GAP)))
            tile:Renew()
            n = n + 1
          end
          if tile then tile:SetShown(show) end
        end
      end
      local head = heads[cat.key]
      if n > 0 then
        if not head then
          head = text(self, 13, "semibold", "textSecondary")
          head:SetText(cat.key == "class" and (UnitClass("player")) or cat.label)
          heads[cat.key] = head
        end
        head:SetPoint("TOPLEFT", 0, -y)
        y = y + 22 + math.ceil(n / TILE_COLS) * (TILE_H + TILE_GAP) + 14
      end
      if head then head:SetShown(n > 0) end
    end
    setHeight(self, y)
  end
end

-- Module page ----------------------------------------------------------------

local function moduleHeader(f, id)
  local entry = Catalogue:Get(id)
  local icon = f:CreateTexture(nil, "ARTWORK")
  icon:SetSize(40, 40)
  icon:SetPoint("TOPLEFT", 0, 0)
  icon:SetTexture(iconOf(id))
  icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
  local title = text(f, 20, "semibold", "text")
  title:SetPoint("TOPLEFT", icon, "TOPRIGHT", 14, 0)
  title:SetText(entry.label)
  rowOf(badgesFor(f, id), title, 10, 4)
  local sum = text(f, 12, "medium", "textSecondary")
  sum:SetPoint("TOPLEFT", title, "BOTTOMLEFT", 0, -5)
  sum:SetWidth(CONTENT_W - 54 - 150)
  sum:SetText(entry.summary)
  local h = 5 + plain(title:GetStringHeight()) + plain(sum:GetStringHeight())
  if entry.replaces then
    local rep = text(f, 11, "medium", "textMuted")
    rep:SetPoint("TOPLEFT", sum, "BOTTOMLEFT", 0, -4)
    rep:SetWidth(CONTENT_W - 54 - 150)
    rep:SetText("Replaces Blizzard's " .. entry.replaces .. ". Off: the game uses its own.")
    h = h + 4 + plain(rep:GetStringHeight())
  end
  local sw = Widgets:Switch(f, function() return ns:IsModuleEnabled(id) end,
    function(v) ns:SetModuleEnabled(id, v, true); Config:RebuildPage(id); Config:RefreshSidebar() end)
  sw:SetPoint("TOPRIGHT", 0, -4)
  local state = text(f, 12, "semibold", "textSecondary")
  state:SetPoint("RIGHT", sw, "LEFT", -8, 0)
  state:SetText(STATE_TEXT[ns.Packs:ModuleState(id)] or "")
  return math.max(40, h) + 22
end

local function overviewCard(f, id, y)
  local entry = Catalogue:Get(id)
  local st = ns.Packs:ModuleState(id)
  local pack = Catalogue:PackOf(id)
  local card = CreateFrame("Frame", nil, f)
  card:SetPoint("TOPLEFT", 0, -y)
  card:SetWidth(CONTENT_W)
  card.bg = tex(card, "BACKGROUND", "settingsRow")
  card.bg:SetAllPoints()
  local head = text(card, 15, "semibold", "text")
  head:SetPoint("TOPLEFT", 22, -20)
  local body = text(card, 12, "medium", "textSecondary")
  body:SetPoint("TOPLEFT", head, "BOTTOMLEFT", 0, -8)
  body:SetWidth(CONTENT_W - 44)
  local replaces = entry.replaces and ("the game uses its own " .. entry.replaces .. ", and ") or ""
  if st == "off" then
    head:SetText(entry.label .. " is off")
    body:SetText("While it is off, " .. replaces .. "Shards loads none of this module's code.")
  elseif st == "starting" then
    head:SetText(entry.label .. " turns on after a reload")
    body:SetText("Its settings appear here once it runs.")
  elseif st == "stopping" then
    head:SetText(entry.label .. " turns off after a reload")
    body:SetText("Until then it keeps running. Turning it back on cancels this.")
  elseif st == "disabled" then
    head:SetText(entry.label .. " is turned off in the AddOns list")
    body:SetText("Tick \"" .. (pack and pack.addon or "?") .. "\" in the game's AddOns list (character screen), then log in again.")
  elseif st == "missing" then
    head:SetText(entry.label .. " isn't installed")
    body:SetText("The folder " .. (pack and pack.addon or "?") .. " is missing from Interface\\AddOns. Reinstall Shards UI.")
  else
    head:SetText(entry.label .. " failed to load")
    body:SetText("Type /shards errors for details.")
  end
  local yy = 20 + plain(head:GetStringHeight()) + 8 + plain(body:GetStringHeight()) + 16
  if st == "off" and entry.does then
    local when = text(card, 10, "semibold", "textMuted")
    when:SetPoint("TOPLEFT", 22, -yy)
    when:SetText("WHEN ON")
    yy = yy + 18
    for _, line in ipairs(entry.does) do
      local d = text(card, 12, "medium", "text")
      d:SetPoint("TOPLEFT", 22, -yy)
      d:SetWidth(CONTENT_W - 44)
      d:SetText("·  " .. line)
      yy = yy + plain(d:GetStringHeight()) + 5
    end
    yy = yy + 10
  end
  local button
  if st == "off" then
    button = Kit:Button(card, "Turn on", "primary", function()
      ns:SetModuleEnabled(id, true, true); Config:RebuildPage(id); Config:RefreshSidebar()
    end)
  elseif st == "starting" or st == "stopping" then
    button = Kit:Button(card, "Reload now", "primary", function() ns.Reload:Now() end)
  end
  if button then
    button:SetPoint("TOPLEFT", 22, -yy)
    local note = text(card, 11, "medium", "textMuted")
    note:SetPoint("LEFT", button, "RIGHT", 12, 0)
    note:SetText(pack and ("Part of " .. pack.addon .. ".") or "")
    yy = yy + 26 + 22
  end
  card:SetHeight(yy)
  return y + yy
end

local function modulePage(f, id)
  local y = moduleHeader(f, id)
  local module = ns:GetModule(id)
  local st = ns.Packs:ModuleState(id)
  if st ~= "on" or not module then
    y = overviewCard(f, id, y)
    setHeight(f, y)
    return
  end
  if module.settings then
    -- sizes and looks of its frames live in Edit Mode: say so, with a way there
    if Settings:HasLayout(module.settings) then
      local note = CreateFrame("Frame", nil, f)
      note:SetPoint("TOPLEFT", 0, -y)
      note:SetSize(CONTENT_W, 52)
      note.bg = tex(note, "BACKGROUND", "settingsRow")
      note.bg:SetAllPoints()
      local t = text(note, 13, "semibold", "text")
      t:SetPoint("TOPLEFT", 14, -10)
      t:SetText("Size and look")
      local d = text(note, 12, "medium", "textMuted")
      d:SetPoint("TOPLEFT", t, "BOTTOMLEFT", 0, -3)
      d:SetText("In Edit Mode: click a frame to change its size and look, and see it as you go.")
      local go = Kit:Button(note, "Edit layout", "primary", function() ns.EditMode:Enter(module) end)
      go:SetPoint("RIGHT", -10, 0)
      -- sample data on screen without entering Edit Mode
      local preview = Kit:Button(note, "Preview", "secondary", function() ns:SetPreview(not ns.previewActive) end)
      preview:SetPoint("RIGHT", go, "LEFT", -8, 0)
      y = y + 52 + 22
    end
    local page = ns.ConfigPage:Build(module, module.settings, f, CONTENT_W, function(row, section)
      if row then return not Settings.LayoutOf(row, section) end
      return not section.layout or section.toggle ~= nil -- a part's on/off switch stays here
    end)
    page.frame:SetPoint("TOPLEFT", 0, -y)
    page:Refresh()
    local top = y
    f.schemaPage = page
    y = y + page:Layout()
    local more
    -- the page grows or shrinks as rows appear (show()); "More settings" follows it
    page.onResize = function(h)
      if more then
        more:ClearAllPoints()
        more:SetPoint("TOPLEFT", 0, -(top + h + 10))
        setHeight(f, top + h + 40)
      else
        setHeight(f, top + h)
      end
      Config:UpdateScrollBar()
    end
    if page:HasAdvanced() then
      more = Kit:Button(f, "More settings", "ghost", function(b)
        page.advanced = not page.advanced
        b:SetLabel(page.advanced and "Fewer settings" or "More settings")
        page:Refresh()
        page.onResize(page.height)
      end)
      more:SetPoint("TOPLEFT", 0, -(y + 10))
      y = y + 40
    end
  elseif module.BuildConfig then
    -- not yet on the schema: the module draws its page itself
    local holder = CreateFrame("Frame", nil, f)
    holder:SetPoint("TOPLEFT", 0, -y)
    holder:SetSize(CONTENT_W, 560)
    ns:SafeCall("config:" .. id, module.BuildConfig, module, holder)
    y = y + 560
  else
    local none = text(f, 12, "medium", "textMuted")
    none:SetPoint("TOPLEFT", 0, -y)
    none:SetText("This module has no settings.")
    y = y + 20
  end
  setHeight(f, y)
end

-- General ------------------------------------------------------------------------

local General = { name = "General", enabled = true }
Config.General = General -- Quick.lua shows its pad rows
function General:defaultsFor() return ns.Database.profileDefaults.general end

-- tooltip waits (Core/Tips.lua turns them into seconds)
local DELAY_OPTIONS = { { "INSTANT", "Instant" }, { "SHORT", "Short" }, { "NORMAL", "Normal" }, { "LONG", "Long" } }

StaticPopupDialogs["SHARDS_SET_SIZE"] = {
  text = "Switch to the %s size?\n%s\nThe UI reloads now.",
  button1 = OKAY or "OK",
  button2 = CANCEL or "Cancel",
  reload = true,
  OnAccept = function(_, key) ns.Input:SetSize(key) end,
  timeout = 0,
  whileDead = true,
  hideOnEscape = true,
}

local function sizePopup(key)
  local info = ns.Input:SizeInfo(key)
  ns.Popup:Show("SHARDS_SET_SIZE", info.label, info.description, key)
end

StaticPopupDialogs["SHARDS_RESET_LAYOUT"] = {
  text = "Reset the layout?\nFrame sizes and positions go back to their defaults; other settings are kept. The UI will reload.",
  button1 = OKAY or "OK",
  button2 = CANCEL or "Cancel",
  OnAccept = function() ns.Database:ResetLayout() end,
  timeout = 0,
  whileDead = true,
  hideOnEscape = true,
}

-- hover darkness: every painted object again, when the slider has stood still for a moment
local shadeTimer
local function shadeSoon()
  if shadeTimer then shadeTimer:Cancel() end
  shadeTimer = C_Timer.NewTimer(0.3, function() Theme:Repaint() end)
end

General.settings = {
  { section = "Screen", desc = "Shards follows the game's Gamepad UI switch (Options > Gamepad). With a gamepad the layout is fixed and there are fewer settings." },
  { key = "padSize", pad = "own", type = "choice", label = "Screen size", only = "pad",
    desc = "Monitor: a desktop monitor or a TV. Laptop: the same layout, drawn larger. Handheld: a compact layout for Steam Deck-class screens. For this device, all profiles. The UI reloads.",
    options = function()
      local list = {}
      for _, s in ipairs(ns.Input.sizes) do table.insert(list, { s.key, s.label }) end
      return list
    end,
    confirm = true, -- asks first
    get = function() return ns.Input:Size() end,
    set = function(_, v) if v ~= ns.Input:Size() then sizePopup(v) end end,
    isDefault = function() return true end },
  { key = "screen", pad = "own", type = "choice", label = "Handheld screen", only = "handheld",
    desc = "On a PC: plays in a window with a handheld's resolution, to see this layout as the device shows it. Off goes back to your display mode.",
    options = function()
      local list = { { "off", "Off" } }
      for _, d in ipairs(ns.Screen.devices) do table.insert(list, { d.key, d.label }) end
      return list
    end,
    get = function() return ns.Screen:Current() end, set = function(_, v) ns.Screen:Set(v) end,
    isDefault = function() return true end },
  { type = "button", label = "Set up again", pad = "shared", desc = "The questions from the first start, with what you have picked.",
    button = "Set up", func = function() ns.Setup:Open(true) end },
  { type = "button", label = "Edit layout", desc = "Move frames on a grid with snapping. Esc cancels, Enter saves.",
    button = "Edit layout", func = function() ns.EditMode:Enter() end },
  { type = "button", label = "Reset layout", desc = "Every frame of this layout back to its default size and spot.",
    button = "Reset", func = function() ns.Popup:Show("SHARDS_RESET_LAYOUT") end },

  { section = "Gamepad", only = "pad" },
  { key = "padMarker", pad = "own", type = "choice", label = "Focus marker", only = "pad",
    desc = "What shows where the pad is in a window. Ring: a thin white outline on the button (Shards rows and buttons light up instead). Arrow: the game's large gold arrow.",
    options = { { "ring", "Ring" }, { "arrow", "Arrow" } } },

  { section = "Scale" },
  { key = "uiScale", pad = "own", type = "range", label = "UI scale", min = 40, max = 115, step = 1, unit = "%",
    desc = "Linked with the game's UI Scale (Options > Graphics). Below 64% Shards applies it itself. Desktop and each gamepad size keep their own.",
    get = function() return math.floor(ns.Scale:Get() * 100 + 0.5) end,
    set = function(_, v) ns.Scale:Set(v / 100, true) end,
    isDefault = function() return ns.Scale:IsDefault() end,
    reset = function() ns.Scale:Reset() end },

  { section = "Look" },
  { key = "theme", type = "select", label = "Theme", desc = "Switches at once.",
    options = function()
      local list = {}
      for _, t in ipairs(Theme.list) do table.insert(list, { t.key, t.label .. " · " .. (t.description or "") }) end
      return list
    end,
    get = function() return Theme:Current() end, set = function(_, v) Theme:Use(v) end,
    isDefault = function() return Theme:Current() == "shards" end, reset = function() Theme:Use("shards") end,
    show = function() return #Theme.list > 1 end },
  { key = "look", pad = "shared", type = "choice", label = "Skin", reload = true,
    desc = "How the HUD is drawn. Old bronze: dark iron with worn bronze around bars, buttons, icons, panels and windows, and enamel in the bars. Simple: flat bars and buttons.",
    options = function() return ns.Look:Options() end,
    get = function() return ns.Look:Saved() end, set = function(_, v) ns.Look:Save(v) end,
    isDefault = function() return ns.Look:Saved() == ns.Look:Default() end, reset = function() ns.Look:Save(ns.Look:Default()) end },
  { key = "fonts", pad = "shared", type = "choice", label = "Fonts", reload = true, options = Theme.fontSets,
    desc = "Alegreya Sans + Inter: titles and large text in Alegreya Sans, everything else in Inter. Or one of them for all text. Goes with any skin.",
    get = function() return Theme:FontSet() end, set = function(_, v) Theme:SaveFontSet(v) end,
    isDefault = function() return Theme:FontSet() == Theme:DefaultFontSet() end, reset = function() Theme:SaveFontSet(Theme:DefaultFontSet()) end },
  { key = "readingFont", type = "choice", label = "Reading font", options = Theme.readingFonts,
    desc = "Quest, gossip and book text. Golos is drawn for Russian.",
    get = function() return Theme:ReadingFontKey() end, set = function(_, v) Theme:SetReadingFont(v) end,
    isDefault = function() return Theme:ReadingFontKey() == "inter" end, reset = function() Theme:SetReadingFont("inter") end },

  { section = "Fade", desc = "Chat, the quest list, loot, the meter, your buffs, action bars and your unit frame can fade while you aren't using them. Each can keep its own value on its page." },
  { key = "fadedOpacity", type = "range", label = "Faded opacity", default = 25, min = 0, max = 80, step = 5, unit = "%",
    desc = "How visible a faded frame stays. 0% hides it until it comes back.",
    apply = function() ns:FireCallback("FADE_CHANGED") end },
  { key = "fadeDelay", type = "range", label = "Fade after", default = 5, min = 2, max = 60, step = 1, unit = "s",
    desc = "How long chat, the quest list, loot and the meter wait with nothing going on (no hover, typing or news) before they fade. Buffs, action bars and your unit frame fade as soon as you leave them." },
  { key = "hoverShade", type = "range", label = "Hover darkness", default = 45, min = 0, max = 80, step = 5, unit = "%",
    desc = "How much darker a list row gets under the mouse: the loot feed, the loot window and the quest list.",
    apply = function() shadeSoon() end },

  { section = "Tooltips", desc = "How long the cursor rests on something before its tooltip opens. Once one is open, the next opens at once; Alt skips any wait. \"What a spell does\" applies to the tooltip on auras, action buttons, bag items and buff reminders." },
  { key = "tooltipDelayWorld", type = "choice", label = "Units and objects", default = "INSTANT",
    desc = "Tooltips for players, NPCs, herbs and chests in the world. Instant is how the game does it. None while you turn the camera with the mouse.",
    options = DELAY_OPTIONS },
  { key = "tooltipDelayItem", type = "choice", label = "Items", default = "INSTANT",
    desc = "Items in bags, the bank, loot, mail, merchants and chat links.",
    options = DELAY_OPTIONS },
  { key = "tooltipDelayUI", type = "choice", label = "Buttons and auras", default = "SHORT",
    desc = "Action buttons, buffs, unit frames and the rows of Shards windows. A short wait keeps tooltips from popping up while the mouse only passes over your bars.",
    options = DELAY_OPTIONS },
  { key = "tooltipDelayHint", type = "choice", label = "Hints", default = "NORMAL",
    desc = "The small help text on Shards controls (\"Click to...\").",
    options = DELAY_OPTIONS },
  { key = "tooltipDetail", type = "choice", label = "What a spell does", default = "SHIFT",
    desc = "The description under the name of a spell, buff or debuff: while a key is held, always, or never. Shift matches items and quest rewards, where it shows Blizzard's full tooltip and comparison.",
    options = { { "SHIFT", "Hold Shift" }, { "ALT", "Hold Alt" }, { "CTRL", "Hold Ctrl" }, { "ALWAYS", "Always" }, { "NEVER", "Never" } } },

  { section = "Gamepad" },
  { type = "note", label = "Gamepad navigation",
    desc = "Turn on Gamepad UI in the game's Options > Gamepad. Then the D-pad moves through Shards windows, A selects and B goes back or closes. Its settings are a short window of their own: the game menu's Shards UI." },
}

builders.General = function(f)
  General.db = ns.db.profile.general
  local title = text(f, 20, "semibold", "text")
  title:SetPoint("TOPLEFT", 0, 0)
  title:SetText("General")
  local page = ns.ConfigPage:Build(General, General.settings, f, CONTENT_W)
  page.frame:SetPoint("TOPLEFT", 0, -46)
  page:Refresh()
  page.onResize = function(h) setHeight(f, 46 + h) end
  f.schemaPage = page
  setHeight(f, 46 + page:Layout())
end

-- Advanced --------------------------------------------------------------------------

local Advanced = { name = "Advanced", enabled = true }
function Advanced:defaultsFor() return ns.Database.globalDefaults end

local function cvarList(owner, parent, width)
  local f = CreateFrame("Frame", nil, parent)
  f:SetWidth(width)
  local list = ns.CVars:List()
  local y = 0
  if #list == 0 then
    local none = text(f, 12, "medium", "textMuted")
    none:SetPoint("TOPLEFT", 14, -12)
    none:SetText("None. Every game setting is as you left it.")
    f.bg = tex(f, "BACKGROUND", "settingsRow")
    f.bg:SetAllPoints()
    f:SetHeight(40)
    return f
  end
  for _, e in ipairs(list) do
    local row = CreateFrame("Frame", nil, f)
    row:SetPoint("TOPLEFT", 0, -y)
    row:SetSize(width, 46)
    row.bg = tex(row, "BACKGROUND", "settingsRow")
    row.bg:SetAllPoints()
    local name = text(row, 12, "semibold", "text")
    name:SetPoint("TOPLEFT", 14, -9)
    name:SetText(e.name)
    local who = Catalogue:Get(e.owner)
    local sub = text(row, 11, "medium", "textMuted")
    sub:SetPoint("TOPLEFT", name, "BOTTOMLEFT", 0, -3)
    sub:SetText((who and who.label or e.owner) .. " · now " .. tostring(e.value) .. ", was " .. tostring(e.original))
    local b = Kit:Button(row, "Restore", "secondary", function()
      ns.CVars:Restore(e.name)
      Config:RebuildPage("Advanced")
    end)
    b:SetPoint("RIGHT", -10, 0)
    y = y + 48
  end
  f:SetHeight(y)
  return f
end

local function moduleOn(id) local m = ns:GetModule(id); return m and m.enabled end
local function slash(cmd) return function() Config.frame:Hide(); SlashCmdList.SHARDS(cmd) end end

Advanced.settings = {
  { section = "Troubleshooting" },
  { key = "debug", type = "toggle", label = "Debug mode", default = false,
    desc = "Prints debug lines and errors to chat as they happen." },
  { type = "button", label = "Error log", button = "Print to chat",
    desc = "Errors Shards caught (also in WTF\\Account\\<account>\\SavedVariables\\Shards.lua).",
    func = function() SlashCmdList.SHARDS("errors") end },
  { type = "button", label = "Clear the error log", button = "Clear", func = function() SlashCmdList.SHARDS("errors clear") end },
  { type = "button", label = "Reset all positions", button = "Reset",
    desc = "Every frame back to its preset spot.",
    func = function() wipe(ns.db.profile.positions); ns.Movers:RestoreAll() end },

  { section = "Game settings changed by Shards",
    desc = "The value you had before is kept. Turning a module off puts its settings back at the next login.",
    custom = cvarList },

  { section = "Developer tools", desc = "Sample data and probes." },
  { type = "button", label = "Sample loot", button = "Show", func = slash("loot test"), show = function() return moduleOn("Loot") end },
  { type = "button", label = "Simulated rolls", button = "Three rolls", func = slash("loot rolls 3"), show = function() return moduleOn("Loot") end },
  { type = "button", label = "Meter simulator", desc = "Plays a scripted party fight.", button = "Play", func = slash("meter sim party"), show = function() return moduleOn("Meter") end },
  { type = "button", label = "Example nameplates", button = "Toggle", func = slash("plates test"), show = function() return moduleOn("Nameplates") end },
  { type = "button", label = "Preview mode", desc = "Sample data on unit frames, cast bars and reminders.", button = "Toggle",
    func = function() ns:SetPreview(not ns.previewActive) end },
  { type = "button", label = "Target's auras report", desc = "What the game lets addons read of your target's auras.", button = "Run",
    func = function() SlashCmdList.SHARDS("auras") end },
}

builders.Advanced = function(f)
  Advanced.db = ns.db.global
  local title = text(f, 20, "semibold", "text")
  title:SetPoint("TOPLEFT", 0, 0)
  title:SetText("Advanced")
  local page = ns.ConfigPage:Build(Advanced, Advanced.settings, f, CONTENT_W)
  page.frame:SetPoint("TOPLEFT", 0, -46)
  page:Refresh()
  page.onResize = function(h) setHeight(f, 46 + h) end
  f.schemaPage = page
  setHeight(f, 46 + page:Layout())
end

-- Profiles ------------------------------------------------------------------------

-- profile questions: a yes / no, or a name to type (data = { accept(name), name })
local function popupEditBox(self) return self.editBox or self.EditBox or (self.GetEditBox and self:GetEditBox()) end
StaticPopupDialogs["SHARDS_PROFILE_ASK"] = {
  text = "%s", button1 = OKAY or "OK", button2 = CANCEL or "Cancel",
  timeout = 0, whileDead = true, hideOnEscape = true,
  OnAccept = function(_, data) data.accept() end,
}
StaticPopupDialogs["SHARDS_PROFILE_NAME"] = {
  text = "%s", button1 = OKAY or "OK", button2 = CANCEL or "Cancel",
  hasEditBox = true, maxLetters = 48, timeout = 0, whileDead = true, hideOnEscape = true,
  OnShow = function(self, data)
    local eb = popupEditBox(self)
    if eb then eb:SetText(data.name or ""); eb:HighlightText() end
  end,
  OnAccept = function(self, data)
    local eb = popupEditBox(self)
    data.accept(eb and strtrim(eb:GetText() or "") or "")
  end,
  EditBoxOnEnterPressed = function(self)
    local parent = self:GetParent()
    parent.data.accept(strtrim(self:GetText() or ""))
    parent:Hide()
  end,
}
local function ask(text, accept, name)
  ns.Popup:Show(name and "SHARDS_PROFILE_NAME" or "SHARDS_PROFILE_ASK", text, nil, { accept = accept, name = name })
end

local function sayResult(ok, err)
  if not ok and err then ns:Print(err) end
  Config:RebuildPage("profiles")
end

local function sectionTitle(f, label, desc, y)
  local t = text(f, 13, "semibold", "text")
  t:SetPoint("TOPLEFT", 0, -y)
  t:SetText(label)
  y = y + plain(t:GetStringHeight())
  if desc then
    local d = text(f, 12, "medium", "textMuted")
    d:SetPoint("TOPLEFT", 0, -(y + 3))
    d:SetWidth(CONTENT_W)
    d:SetText(desc)
    y = y + 3 + plain(d:GetStringHeight())
  end
  return y + 8
end

local function cardRow(f, y, h)
  local row = CreateFrame("Frame", nil, f)
  row:SetPoint("TOPLEFT", 0, -y)
  row:SetSize(CONTENT_W, h)
  row.bg = tex(row, "BACKGROUND", "settingsRow")
  row.bg:SetAllPoints()
  return row
end

builders.profiles = function(f)
  local DB = ns.Database
  local current = DB:GetProfileName()
  local me = DB:CharacterLabel(DB.charKey)
  local title = text(f, 20, "semibold", "text")
  title:SetPoint("TOPLEFT", 0, 0)
  title:SetText("Profiles")
  local desc = text(f, 12, "medium", "textMuted")
  desc:SetPoint("TOPLEFT", title, "BOTTOMLEFT", 0, -4)
  desc:SetWidth(CONTENT_W)
  desc:SetText("A profile holds every setting and frame position. Each character uses one; characters on the same profile share every change made to it. Per-character lists (Buff Reminders checks) stay with the character.")
  local y = 30 + plain(desc:GetStringHeight()) + 18

  -- this character ------------------------------------------------------------
  y = sectionTitle(f, "This character", nil, y)
  local row = cardRow(f, y, 52)
  local who = text(row, 13, "semibold", "text")
  who:SetPoint("TOPLEFT", 14, -10)
  who:SetText(me .. " uses")
  local whoDesc = text(row, 12, "medium", "textMuted")
  whoDesc:SetPoint("TOPLEFT", who, "BOTTOMLEFT", 0, -3)
  whoDesc:SetText("Switching loads that profile's settings. The UI reloads.")
  local pick = Kit:Dropdown(row, 240, function()
    local items = {}
    for _, name in ipairs(DB:GetProfiles()) do
      table.insert(items, { text = name, checked = name == current, func = function()
        if name == current then return end
        ask(("Switch %s to the profile \"%s\"?\nThe UI reloads."):format(me, name), function()
          DB:SetProfile(name)
          ns.Reload:Now()
        end)
      end })
    end
    return items
  end, function() return current end)
  pick:SetPoint("RIGHT", -12, 0)
  y = y + 52 + 22

  -- the profiles ------------------------------------------------------------------
  y = sectionTitle(f, "Profiles", nil, y)
  for _, name in ipairs(DB:GetProfiles()) do
    local isCurrent = name == current
    row = cardRow(f, y, 56)
    local label = text(row, 13, "semibold", "text")
    label:SetPoint("TOPLEFT", 14, -11)
    label:SetText(name)
    local users = DB:ProfileUsers(name)
    local sub = text(row, 12, "medium", "textMuted")
    sub:SetPoint("TOPLEFT", label, "BOTTOMLEFT", 0, -4)
    sub:SetText((#users > 0 and ("Used by " .. table.concat(users, ", ")) or "Not used by any character"))
    if isCurrent then
      local b = Widgets:Badge(row, "In use", "warning")
      b:SetPoint("LEFT", label, "RIGHT", 8, 0)
    end
    local buttons = {}
    local function add(textLabel, variant, fn)
      local b = Kit:Button(row, textLabel, variant, fn)
      table.insert(buttons, b)
    end
    if not isCurrent then
      add("Use", "primary", function()
        ask(("Switch %s to the profile \"%s\"?\nThe UI reloads."):format(me, name), function()
          DB:SetProfile(name)
          ns.Reload:Now()
        end)
      end)
    end
    add("Export", "secondary", function()
      local s, err = ns.ProfileIO:Export(name)
      if not s then ns:Print(err) return end
      Config.shareText = s
      Config.shareNote = ("\"%s\" as a string (%d characters). Press Ctrl+C to copy it."):format(name, #s)
      Config.shareFocus = true
      Config:RebuildPage("profiles")
    end)
    add("Copy", "secondary", function()
      ask(("New profile, a copy of \"%s\". Its name:"):format(name), function(newName)
        sayResult(DB:NewProfile(newName, name))
      end, DB:UniqueProfileName(name .. " copy"))
    end)
    if name ~= DB.DEFAULT_PROFILE then
      add("Rename", "secondary", function()
        ask(("Rename \"%s\" to:"):format(name), function(newName)
          sayResult(DB:RenameProfile(name, newName))
        end, name)
      end)
    end
    if isCurrent then
      add("Reset", "danger", function()
        ns.Reset:Profile()
      end)
    elseif name ~= DB.DEFAULT_PROFILE then
      add("Delete", "danger", function()
        local n = #users
        ask(("Delete \"%s\"?%s It can't be undone."):format(name,
          n > 0 and ("\n" .. table.concat(users, ", ") .. " will use Default instead.") or ""), function()
          sayResult(DB:DeleteProfile(name))
        end)
      end)
    end
    local prev
    for i = #buttons, 1, -1 do
      local b = buttons[i]
      if prev then b:SetPoint("RIGHT", prev, "LEFT", -6, 0) else b:SetPoint("RIGHT", -12, 0) end
      prev = b
    end
    y = y + 58
  end
  -- a new one
  row = cardRow(f, y, 52)
  local newName = ""
  local input = Widgets:Input(row, 220, function() return newName end, function(v) newName = v end, "New profile name")
  input:SetPoint("LEFT", 14, 0)
  local blank = Kit:Button(row, "Create from defaults", "secondary", function()
    newName = strtrim(input:GetText() or "")
    sayResult(DB:NewProfile(newName ~= "" and newName or DB:UniqueProfileName("New profile")))
  end)
  blank:SetPoint("LEFT", input, "RIGHT", 8, 0)
  local copy = Kit:Button(row, "Create from \"" .. current .. "\"", "secondary", function()
    newName = strtrim(input:GetText() or "")
    sayResult(DB:NewProfile(newName ~= "" and newName or DB:UniqueProfileName(current .. " copy"), current))
  end)
  copy:SetPoint("LEFT", blank, "RIGHT", 6, 0)
  y = y + 52 + 22

  -- sharing ------------------------------------------------------------------------
  y = sectionTitle(f, "Share", "Export turns a profile into a string anyone can paste here. Frame positions come along.", y)
  local area = Widgets:TextArea(f, CONTENT_W, 92, "Paste a profile string here, or press Export on a profile above.")
  area:SetPoint("TOPLEFT", 0, -y)
  area:SetText(Config.shareText or "")
  y = y + 92 + 8
  local status = text(f, 12, "medium", "textSecondary")
  status:SetPoint("TOPLEFT", 0, -y)
  status:SetWidth(CONTENT_W)
  y = y + 20
  local importName = ""
  local nameBox = Widgets:Input(f, 220, function() return importName end, function(v) importName = v end, "Import as (name)")
  nameBox:SetPoint("TOPLEFT", 0, -y)
  local function doImport(useIt)
    local text_ = area:GetText()
    local name, err = ns.ProfileIO:Import(text_, nameBox:GetText())
    if not name then status:SetText(err); status:SetTextColor(Theme:Color("danger")) return end
    Config.shareText, Config.shareNote = nil, ("Imported as \"%s\"."):format(name)
    if useIt then
      DB:SetProfile(name)
      ns.Reload:Now()
    else
      Config:RebuildPage("profiles")
    end
  end
  local imp = Kit:Button(f, "Import", "secondary", function() doImport(false) end)
  imp:SetPoint("LEFT", nameBox, "RIGHT", 8, 0)
  local impUse = Kit:Button(f, "Import and use", "primary", function()
    ask(("Import this profile and switch %s to it?\nThe UI reloads."):format(me), function() doImport(true) end)
  end)
  impUse:SetPoint("LEFT", imp, "RIGHT", 6, 0)
  y = y + 30

  -- what the pasted string holds, as you paste it
  local function preview(s)
    s = strtrim(s or "")
    if s == "" then
      status:SetText(Config.shareNote or "")
      status:SetTextColor(Theme:Color("textSecondary"))
      return
    end
    if s == Config.shareText and Config.shareNote then
      status:SetText(Config.shareNote)
      status:SetTextColor(Theme:Color("textSecondary"))
      return
    end
    local data, err = ns.ProfileIO:Decode(s)
    if not data then
      status:SetText(err)
      status:SetTextColor(Theme:Color("danger"))
      return
    end
    status:SetText(("\"%s\"  ·  from Shards %s%s  ·  %d modules changed"):format(
      data.name, data.version, data.date and (", " .. data.date) or "", data.modules))
    status:SetTextColor(Theme:Color("text"))
    if (nameBox:GetText() or "") == "" then nameBox:SetText(DB:UniqueProfileName(data.name)) end
  end
  area.onChange = preview
  preview(area:GetText())
  if Config.shareFocus then
    Config.shareFocus = nil
    C_Timer.After(0, function() area:HighlightAll() end)
  end

  -- starting over (Core/Reset.lua)
  y = y + 22
  local page = ns.ConfigPage:Build(ns.Reset, ns.Reset.settings, f, CONTENT_W)
  page.frame:SetPoint("TOPLEFT", 0, -y)
  page:Refresh()
  f.schemaPage = page
  setHeight(f, y + page:Layout())
end

-- Search ------------------------------------------------------------------------------

local function matches(q, ...)
  for i = 1, select("#", ...) do
    local s = select(i, ...)
    if type(s) == "string" and s:lower():find(q, 1, true) then return true end
  end
end

function Config:SearchResults(q)
  q = q:lower()
  local results = {}
  local function scan(pageKey, label, schema, owner)
    local section
    for _, row in ipairs(schema or {}) do
      if row.section then
        section = row
      elseif matches(q, row.label, row.desc, section and section.section) then
        if not (row.show and owner and row.show(owner) == false) then
          local where = Settings.LayoutOf(row, section) and (label .. " › Edit Mode") or (label .. (section and (" › " .. section.section) or ""))
          table.insert(results, { page = pageKey, path = where,
            label = row.label or "", desc = row.desc or "", find = row.key or row.label,
            layout = Settings.LayoutOf(row, section), owner = owner })
        end
      end
    end
  end
  scan("General", "General", General.settings, General)
  for _, m in ipairs(Catalogue.modules) do
    if Catalogue:IsOffered(m.id) then
      if matches(q, m.label, m.summary) then
        table.insert(results, { page = m.id, path = "Module", label = m.label, desc = m.summary })
      end
      local module = ns:GetModule(m.id)
      if module and module.enabled and module.settings then scan(m.id, m.label, module.settings, module) end
    end
  end
  scan("profiles", "Profiles", ns.Reset.settings, ns.Reset)
  scan("Advanced", "Advanced", Advanced.settings, Advanced)
  return results
end

-- one result (reused from search to search)
local function resultRow(f)
  local b = CreateFrame("Button", nil, f)
  b:SetWidth(CONTENT_W)
  b.bg = tex(b, "BACKGROUND", "settingsRow")
  b.bg:SetAllPoints()
  local path = text(b, 11, "medium", "textMuted")
  path:SetPoint("TOPLEFT", 14, -9)
  local label = text(b, 13, "semibold", "text")
  label:SetPoint("TOPLEFT", path, "BOTTOMLEFT", 0, -3)
  local d = text(b, 12, "medium", "textMuted")
  d:SetPoint("TOPLEFT", label, "BOTTOMLEFT", 0, -3)
  d:SetWidth(CONTENT_W - 28)
  local r
  function b:Fill(result)
    r = result
    path:SetText(r.path)
    label:SetText(r.label)
    d:SetText(r.desc)
    paint(self.bg, self:IsMouseOver() and "settingsRowHover" or "settingsRow")
    local h = 9 + plain(path:GetStringHeight()) + 3 + plain(label:GetStringHeight()) + 12
    if r.desc ~= "" then h = h + 3 + plain(d:GetStringHeight()) end
    self:SetHeight(h)
  end
  b:SetScript("OnEnter", function(self) paint(self.bg, "settingsRowHover") end)
  b:SetScript("OnLeave", function(self) paint(self.bg, "settingsRow") end)
  b:SetScript("OnClick", function()
    Config.searchBox:SetText("")
    Config.searchBox:ClearFocus()
    if r.layout and r.owner then
      ns.EditMode:Enter(r.owner, r.layout) -- size and look: edited on the frame itself
    else
      Config:ShowPage(r.page, r.find)
    end
  end)
  return b
end

builders.search = function(f)
  local title = text(f, 20, "semibold", "text")
  title:SetPoint("TOPLEFT", 0, 0)
  title:SetText("Search")
  local count = text(f, 12, "medium", "textMuted")
  count:SetPoint("TOPLEFT", title, "BOTTOMLEFT", 0, -4)
  local rows = {}
  function f:Renew()
    local q = Config.query or ""
    local results = Config:SearchResults(q)
    count:SetText(#results > 0 and (#results .. " settings match \"" .. q .. "\"") or ("Nothing matches \"" .. q .. "\"."))
    local y, shown = 56, math.min(#results, 40)
    for i = 1, shown do
      local b = rows[i] or resultRow(self)
      rows[i] = b
      b:SetPoint("TOPLEFT", 0, -y)
      b:Fill(results[i])
      b:Show()
      y = y + b:GetHeight() + 2
    end
    for i = shown + 1, #rows do rows[i]:Hide() end
    setHeight(self, y)
  end
end

--------------------------------------------------------------------------
-- Page switching
--------------------------------------------------------------------------

local function pageKey(key)
  if type(key) == "string" then key = key:gsub("^module:", "") end
  if key == "general" then key = "General" end
  if key == "modules" then key = "home" end
  return key
end

function Config:BuildPage(key)
  local f = newPage()
  if builders[key] then
    ns:SafeCall("config:" .. key, builders[key], f)
  elseif Catalogue:Get(key) then
    ns:SafeCall("config:" .. key, modulePage, f, key)
  end
  self.pages[key] = f
  return f
end

function Config:ShowPage(key, find)
  if not self.frame then self:Create() end
  if self.stale then self:DropPages() end
  key = pageKey(key)
  if not (builders[key] or Catalogue:Get(key)) then key = "home" end
  if self.current and self.pages[self.current] then self.pages[self.current]:Hide() end
  local cached = self.pages[key]
  local f = cached or self:BuildPage(key)
  self.current = key
  if f.Renew then
    ns:SafeCall("config:" .. key, f.Renew, f)
  elseif cached and f.schemaPage then
    f.schemaPage:Refresh() -- a value may have changed elsewhere since
  end
  self.frame.scroll:SetScrollChild(f)
  f:Show()
  self.frame.scroll:SetVerticalScroll(0)
  if find and f.schemaPage then
    local y = f.schemaPage:Find(find)
    if y then
      local _, _, _, _, top = f.schemaPage.frame:GetPoint(1)
      self.frame.scroll:SetVerticalScroll(math.max(0, (-(top or 0)) + y - 20))
    end
  end
  if key ~= "search" then self.lastPage = key end
  self:RefreshSidebar()
  self:UpdateScrollBar()
  if not self.frame:IsShown() then self.frame:Show() end
end

function Config:RebuildPage(key)
  key = pageKey(key)
  local f = self.pages[key]
  if f and not f.Renew then
    f:Hide()
    f:SetParent(nil)
    self.pages[key] = nil
  end
  if self.frame and self.current == key then
    local scroll = self.frame.scroll:GetVerticalScroll()
    self.current = nil
    self:ShowPage(key)
    -- (the scroll range isn't known until the new page is drawn: from the heights)
    local range = plain(self.pages[key] and self.pages[key]:GetHeight()) - plain(self.frame.scroll:GetHeight())
    self.frame.scroll:SetVerticalScroll(math.max(0, math.min(scroll, range)))
    self:UpdateScrollBar()
  end
end

-- all of them, the open one too: made anew when next shown
function Config:DropPages()
  self.stale = nil
  for _, f in pairs(self.pages) do f:Hide(); f:SetParent(nil) end
  wipe(self.pages)
end

-- every cached page goes (another profile)
function Config:RebuildAll()
  for key, f in pairs(self.pages) do
    if key ~= self.current and not f.Renew then f:Hide(); f:SetParent(nil); self.pages[key] = nil end
  end
  if self.current then self:RebuildPage(self.current) end
end

--------------------------------------------------------------------------
-- Sidebar
--------------------------------------------------------------------------

local function sideButton(parent, label, key, withDot)
  local b = CreateFrame("Button", nil, parent)
  b:SetSize(SIDEBAR - 20, 30)
  b.key = key
  b.bg = tex(b, "BACKGROUND", "raised")
  b.bg:SetAllPoints()
  b.bar = tex(b, "ARTWORK", "focus")
  b.bar:SetPoint("TOPLEFT")
  b.bar:SetPoint("BOTTOMLEFT")
  b.bar:SetWidth(2)
  b.label = text(b, 13, "medium", "textSecondary")
  b.label:SetPoint("LEFT", withDot and 24 or 10, 0)
  b.label:SetText(label)
  if withDot then
    b.dot = tex(b, "ARTWORK", "primaryHover")
    b.dot:SetSize(6, 6)
    b.dot:SetPoint("LEFT", 10, 0)
  end
  b:SetScript("OnClick", function(self)
    if Config.searchBox then Config.searchBox:SetText(""); Config.searchBox:ClearFocus() end
    Config:ShowPage(self.key)
  end)
  b:SetScript("OnEnter", function(self) if Config.current ~= self.key then self.bg:Show(); paint(self.bg, "settingsRowHover") end end)
  b:SetScript("OnLeave", function() Config:RefreshSidebar() end)
  return b
end

function Config:BuildSidebar()
  local side = self.frame.sidebar
  local buttons = {}
  local y = 4
  local function add(b, gapBefore)
    y = y + (gapBefore or 0)
    b:SetPoint("TOPLEFT", 10, -y)
    y = y + 32
    table.insert(buttons, b)
  end
  add(sideButton(side, "Home", "home"))
  add(sideButton(side, "General", "General"))
  add(sideButton(side, "Profiles", "profiles"))
  for _, cat in ipairs(Catalogue.categories) do
    local any = false
    for _, m in ipairs(Catalogue.modules) do
      if m.category == cat.key and Catalogue:IsOffered(m.id) then any = true end
    end
    if any then
      local head = text(side, 10, "semibold", "textMuted")
      y = y + 10
      head:SetPoint("TOPLEFT", 20, -y)
      head:SetText((cat.key == "class" and (UnitClass("player")) or cat.label):upper())
      y = y + 18
      for _, m in ipairs(Catalogue.modules) do
        if m.category == cat.key and Catalogue:IsOffered(m.id) then
          add(sideButton(side, m.label, m.id, true))
        end
      end
    end
  end
  add(sideButton(side, "Advanced", "Advanced"), 14)
  side.child:SetHeight(y + 10)
  self.sideButtons = buttons
end

function Config:RefreshSidebar()
  if not self.sideButtons then return end
  for _, b in ipairs(self.sideButtons) do
    local sel = b.key == self.current
    b.bg:SetShown(sel)
    if sel then paint(b.bg, "raisedHover") end
    b.bar:SetShown(sel)
    b.label:SetTextColor(Theme:Color(sel and "text" or "textSecondary"))
    if b.dot then
      local on = ns:IsModuleEnabled(b.key)
      paint(b.dot, on and "primaryHover" or "textMuted", on and 1 or 0.35) -- on: green dot, off: faint
    end
  end
end

--------------------------------------------------------------------------
-- Window
--------------------------------------------------------------------------

local function scrollArea(parent)
  local sf = CreateFrame("ScrollFrame", nil, parent)
  sf:EnableMouseWheel(true)
  sf:SetScript("OnMouseWheel", function(self, delta)
    local max = self:GetVerticalScrollRange()
    self:SetVerticalScroll(math.max(0, math.min(max, self:GetVerticalScroll() - delta * 60)))
    Config:UpdateScrollBar()
  end)
  return sf
end

function Config:UpdateScrollBar()
  local f = self.frame
  if not f then return end
  local sf, thumb = f.scroll, f.thumb
  local range = plain(sf:GetVerticalScrollRange())
  if range <= 1 then thumb:Hide() return end
  local view = plain(sf:GetHeight())
  local h = math.max(30, view * view / (view + range))
  thumb:SetHeight(h)
  thumb:ClearAllPoints()
  thumb:SetPoint("TOPRIGHT", sf, "TOPRIGHT", 8, -((view - h) * (sf:GetVerticalScroll() / range)))
  thumb:Show()
end

function Config:UpdateBanner()
  local f = self.frame
  if not f then return end
  local n = ns.Reload:Count()
  local show = n > 0 and self.bannerDismissed ~= n
  f.banner:SetShown(show)
  Kit:DressButton(f.apply, n > 0 and "primary" or "secondary") -- highlighted while changes wait for a reload
  f.banner.text:SetText(("%s apply after a UI reload. Everything else is already live."):format(n == 1 and "1 change" or (n .. " changes")))
  f.scroll:ClearAllPoints()
  -- banner: 12 down, 44 tall, then a 16 px gap before the page
  f.scroll:SetPoint("TOPLEFT", f.content, "TOPLEFT", PAD, show and -(12 + 44 + 16) or -PAD)
  f.scroll:SetPoint("BOTTOMRIGHT", f.content, "BOTTOMRIGHT", -PAD, 6)
end

function Config:Create()
  local f = CreateFrame("Frame", "ShardsConfig", UIParent, "BackdropTemplate")
  f:SetSize(WIDTH, HEIGHT)
  f:SetPoint("CENTER")
  f:SetFrameStrata("HIGH")
  f:SetClampedToScreen(true)
  f:SetMovable(true)
  f:EnableMouse(true)
  f:SetToplevel(true)
  f.bg = tex(f, "BACKGROUND", "panel")
  f.bg:SetAllPoints()
  Theme:CreateShadow(f, 3)
  f:Hide()
  table.insert(UISpecialFrames, "ShardsConfig") -- Esc closes
  self.frame = f

  -- title bar: drag to move
  local bar = CreateFrame("Frame", nil, f)
  bar:SetPoint("TOPLEFT")
  bar:SetPoint("TOPRIGHT")
  bar:SetHeight(TITLE_H)
  bar:EnableMouse(true)
  bar:RegisterForDrag("LeftButton")
  bar:SetScript("OnDragStart", function() f:StartMoving() end)
  bar:SetScript("OnDragStop", function() f:StopMovingOrSizing() end)
  local title = text(bar, 15, "semibold", "text")
  title:SetPoint("LEFT", 18, 0)
  title:SetText(ns.title)
  local sub = text(bar, 11, "medium", "textMuted")
  sub:SetPoint("LEFT", title, "RIGHT", 10, 0)
  f.subtitle = sub
  local close = Kit:WindowClose(Kit:CloseButton(bar, function() f:Hide() end))
  close:SetPoint("RIGHT", -10, 0)
  local edit = Kit:Button(bar, "Edit layout", "secondary", function() ns.EditMode:Enter() end)
  edit:SetPoint("RIGHT", close, "LEFT", -10, 0)
  -- Apply: reload the UI so settings that need it take effect (green while any wait)
  local apply = Kit:Button(bar, "Apply", "secondary", function() ns.Reload:Now() end)
  apply:SetPoint("RIGHT", edit, "LEFT", -6, 0)
  apply:HookScript("OnEnter", function(b) ns.Hint:Show(b, "Apply", "Reloads the UI. Settings marked Reload take effect.") end)
  apply:HookScript("OnLeave", function(b) ns.Hint:Hide(b) end)
  f.apply = apply

  -- search
  local search = CreateFrame("EditBox", nil, bar)
  search:SetSize(240, 28)
  search:SetPoint("RIGHT", apply, "LEFT", -10, 0)
  search:SetAutoFocus(false)
  search:SetFont(Theme:Font("medium"), Theme:TextSize(12), "")
  search:SetTextColor(Theme:Color("text"))
  search:SetTextInsets(28, 8, 0, 0)
  search.bg = tex(search, "BACKGROUND", "settingsContent")
  search.bg:SetAllPoints()
  search.icon = search:CreateTexture(nil, "ARTWORK")
  search.icon:SetSize(12, 12)
  search.icon:SetPoint("LEFT", 9, 0)
  search.icon:SetTexture(Kit.ICONS .. "chevron")
  search.icon:SetVertexColor(Theme:Color("textMuted"))
  search.ph = text(search, 12, "medium", "textMuted")
  search.ph:SetPoint("LEFT", 28, 0)
  search.ph:SetText("Search settings")
  search:SetScript("OnEscapePressed", function(self) self:SetText(""); self:ClearFocus() end)
  search:SetScript("OnEnterPressed", function(self) self:ClearFocus() end)
  search:SetScript("OnEditFocusGained", function(self) self.ph:Hide() end)
  search:SetScript("OnEditFocusLost", function(self) self.ph:SetShown((self:GetText() or "") == "") end)
  search:SetScript("OnTextChanged", function(self, user)
    local q = strtrim(self:GetText() or "")
    self.ph:SetShown(q == "" and not self:HasFocus())
    if self.timer then self.timer:Cancel(); self.timer = nil end
    if not user then return end
    if #q >= 2 then
      -- when the typing pauses, not at every letter
      self.timer = C_Timer.NewTimer(0.15, function()
        self.timer = nil
        if not Config.frame:IsShown() then return end
        Config.query = q
        Config:ShowPage("search")
      end)
    elseif Config.current == "search" then
      Config:ShowPage(Config.lastPage or "home")
    end
  end)
  function search:Click() self:SetFocus() end
  self.searchBox = search

  -- sidebar
  local side = CreateFrame("ScrollFrame", nil, f)
  side:SetPoint("TOPLEFT", 0, -TITLE_H)
  side:SetPoint("BOTTOMLEFT", 0, 0)
  side:SetWidth(SIDEBAR)
  side:EnableMouseWheel(true)
  side:SetScript("OnMouseWheel", function(self, delta)
    local max = self:GetVerticalScrollRange()
    self:SetVerticalScroll(math.max(0, math.min(max, self:GetVerticalScroll() - delta * 40)))
  end)
  local sideChild = CreateFrame("Frame", nil, side)
  sideChild:SetWidth(SIDEBAR)
  side:SetScrollChild(sideChild)
  sideChild.child = sideChild
  f.sidebar = sideChild

  -- content area
  local content = CreateFrame("Frame", nil, f)
  content:SetPoint("TOPLEFT", SIDEBAR, -TITLE_H)
  content:SetPoint("BOTTOMRIGHT")
  content.bg = tex(content, "BACKGROUND", "settingsContent")
  content.bg:SetAllPoints()
  f.content = content
  f.scroll = scrollArea(content)
  f.thumb = tex(content, "OVERLAY", "raisedHover")
  f.thumb:SetWidth(4)
  f.thumb:Hide()

  -- reload banner
  local banner = CreateFrame("Frame", nil, content)
  banner:SetPoint("TOPLEFT", PAD, -12)
  banner:SetPoint("TOPRIGHT", -PAD, -12)
  banner:SetHeight(44)
  banner.bg = tex(banner, "BACKGROUND", "bannerBg")
  banner.bg:SetAllPoints()
  Theme:CreateShadow(banner, 2)
  banner.text = text(banner, 12, "medium", "text")
  banner.text:SetPoint("LEFT", 14, 0)
  local reload = Kit:Button(banner, "Reload now", "primary", function() ns.Reload:Now() end)
  reload:SetPoint("RIGHT", -8, 0)
  local later = Kit:Button(banner, "Later", "ghost", function()
    Config.bannerDismissed = ns.Reload:Count()
    Config:UpdateBanner()
  end)
  later:SetPoint("RIGHT", reload, "LEFT", -6, 0)
  banner:Hide()
  f.banner = banner

  self:BuildSidebar()
  self:UpdateBanner()

  f:HookScript("OnShow", function()
    local DB = ns.Database
    sub:SetText(("v%s  ·  %s  ·  Profile: %s"):format(ns.version, ns.Input:Label(), DB:GetProfileName()))
    Config:UpdateBanner()
  end)
end

function Config:Toggle()
  if not self.frame then
    self:Create()
    self:ShowPage("home")
    return
  end
  if self.frame:IsShown() then return self.frame:Hide() end
  if self.stale then return self:ShowPage(self.current or "home") end
  self.frame:Show()
end

function Config:Open()
  if not (self.frame and self.frame:IsShown()) then self:Toggle() end
end

-- headers and cards are placed by the height of their words
ns:RegisterCallback("SCALE_CHANGED", Config, function()
  if not Config.frame then return end
  Config.stale = true
  if not Config.frame:IsShown() then return end
  Config:DropPages()
  Config:RebuildPage(Config.current)
end)
ns:RegisterCallback("RELOAD_PENDING", Config, function()
  if Config.bannerDismissed and Config.bannerDismissed ~= ns.Reload:Count() then Config.bannerDismissed = nil end
  Config:UpdateBanner()
end)
ns:RegisterCallback("MODULE_TOGGLED", Config, function(_, _, id)
  if not Config.frame then return end
  Config:RefreshSidebar()
  -- its page shows its state: drop it (the visible one is rebuilt by its caller), and those that aren't a module's
  for key, f in pairs(Config.pages) do
    if key ~= Config.current and not f.Renew and (key == id or not Catalogue:Get(key)) then f:Hide(); f:SetParent(nil); Config.pages[key] = nil end
  end
end)
ns:RegisterCallback("PROFILES_CHANGED", Config, function()
  if Config.frame then Config:RebuildPage("profiles") end
end)
ns:RegisterCallback("PROFILE_CHANGED", Config, function()
  if Config.frame then Config:RebuildAll() end
end)

--------------------------------------------------------------------------
-- Entry in Blizzard's options panel that opens our window
--------------------------------------------------------------------------

local function registerBlizzardPanel()
  local panel = CreateFrame("Frame")
  panel.name = "Shards"
  local function openOurs()
    Config:Open()
  end
  -- Lua clicks (pad navigation): close the game's window from here
  local open = Widgets:Button(panel, "Open Shards settings", 200, function()
    if SettingsPanel and SettingsPanel:IsShown() then HideUIPanel(SettingsPanel) end
    openOurs()
  end)
  open:SetPoint("TOPLEFT", 16, -16)
  -- a mouse click presses the Settings window's own Close, so it closes untainted
  -- (Skin:SecureCloser; matters with the Gamepad UI on), then opens ours
  ns.Skin:SecureCloser(open, function()
    local sp = _G.SettingsPanel
    return sp and (sp.ClosePanelButton or sp.CloseButton) or nil
  end, openOurs)

  if ns.Compat.hasSettingsAPI then
    local category = _G.Settings.RegisterCanvasLayoutCategory(panel, "Shards") -- the game's Settings, not ns.Settings
    _G.Settings.RegisterAddOnCategory(category)
  end
end

ns:RegisterEvent("PLAYER_LOGIN", Config, function()
  ns:SafeCall("Config:registerBlizzardPanel", registerBlizzardPanel)
end)
