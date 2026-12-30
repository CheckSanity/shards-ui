local addonName, ns = ...

-- The onboarding's pages about what Shards has (docs/ONBOARDING.md): "In a fight", "Bags and windows" and
-- "On the screen"; and "Lists and meter". One line and a switch for each part; pointing at one shows its picture, what it does and
-- what there is without it, all from the catalogue. The switches are the modules' own.

local Theme, Kit, Widgets, Settings = ns.Theme, ns.Kit, ns.Widgets, ns.Settings
local Setup = ns.Setup

local plain = ns.Compat.Plain
local SHEET = [[Interface\AddOns\Shards\Media\Textures\setup.tga]] -- scripts/setup-art.js, in the order of `art`
local DETAIL_W, GAP = 236, 8

-- id: a module; text: what it is, in one line; art: its picture; row: a switch of its own in place of the
-- module's; off: what there is without it, where "Blizzard's ..." (the catalogue's `replaces`) isn't it
Setup.FEATURES = {
  fight = {
    { id = "UnitFrames", art = 1, text = "You, your target, focus and pet" },
    { id = "GroupFrames", art = 2, text = "Party and raid, sorted by role" },
    { id = "Nameplates", art = 3, text = "Your target stands out, others step back" },
    { id = "CastBars", art = 4, text = "Time left, and what can't be interrupted" },
    { id = "MissingBuffs", art = 5, text = "An icon for each buff you forgot", off = "Without it: nothing reminds you." },
    { id = "Meter", art = 6, text = "Who does how much, opens for a fight", row = "gameMeter", off = "Without it: no damage meter at all." },
    { id = "CombatText", art = 7, text = "Small numbers beside your character" },
  },
  windows = {
    { id = "Bags", art = 8, text = "One bag by category, with search" },
    { id = "ItemTips", art = 9, text = "Better or worse than what you wear" },
    { id = "Spellbook", art = 10, text = "Every spell on one list" },
    { id = "Professions", art = 11, text = "All in one window, with a crafting queue" },
    { id = "Character", art = 12, text = "Gear by name, and the stats that matter" },
    { id = "Quests", art = 13, text = "Quest and dialogue pages, easy to read" },
    { id = "WorldMap", art = 14, text = "The map with your quests beside it" },
  },
  screen = {
    { id = "QuestTracker", art = 16, text = "Your quests, the nearest first" },
    { id = "Loot", art = 17, text = "Your drops, and small cards for rolls" },
    { id = "Chat", art = 18, text = "Short tags, links, copy" },
    { id = "Minimap", art = 19, text = "Square, with the time and mail" },
    { id = "Strip", art = 20, text = "Place, time, experience, game menu" },
    { id = "Auras", art = 21, text = "Your buffs, by the minimap" },
    { id = "Tooltips", art = 22, text = "Cards for players and creatures" },
  },
  auto = {
    { id = "Fishing", art = 15, text = "Cast, and your pole goes on; stop, and your weapons return" },
  },
}

-- offered here, with its switch: { spec, module, get, set }
local function parts(key)
  local out = {}
  for _, spec in ipairs(Setup.FEATURES[key]) do
    local m = ns.Catalogue:IsOffered(spec.id) and ns.Catalogue:Get(spec.id)
    if m then
      local it = { spec = spec, module = m }
      local r = spec.row and ns:IsModuleEnabled(spec.id) and Setup.RowsOf({ { spec.id, spec.row } })[1]
      if r then
        it.get = function() return Settings:Get(r.owner, r.row) and true or false end
        it.set = function(v) Settings:Set(r.owner, r.row, v) end
      else
        it.get = function() return ns:IsModuleEnabled(spec.id) end
        it.set = function(v) ns:SetModuleEnabled(spec.id, v, true) end
      end
      out[#out + 1] = it
    end
  end
  return out
end

function Setup:HasFeatures(key) return #parts(key) > 0 end

function Setup:FeatureSummary(key)
  local off = {}
  for _, it in ipairs(parts(key)) do if not it.get() then off[#off + 1] = it.module.label end end
  if #off == 0 then return "Everything on" end
  return #off <= 2 and "Off: " .. table.concat(off, ", ") or ("%d off"):format(#off)
end

-- a line: name, what it is, switch. The whole line is the button. point(it): it is pointed at
local function line(parent, it, width, point)
  local b = CreateFrame("Button", nil, parent)
  b:SetSize(width, 46)
  b.bg = Widgets.Tex(b, "BACKGROUND", "settingsRow")
  b.bg:SetAllPoints()
  b.name = Kit:Text(b, "label", 13)
  b.name:SetPoint("TOPLEFT", 12, -7)
  b.name:SetText(it.module.label)
  b.tag = Kit:Text(b, "muted")
  b.tag:SetPoint("LEFT", b.name, "RIGHT", 8, 0)
  b.tag:SetText("better left on")
  b.tag:SetTextColor(Theme:Color("caption"))
  b.text = Kit:Text(b, "muted")
  b.text:SetPoint("TOPLEFT", b.name, "BOTTOMLEFT", 0, -3)
  b.text:SetPoint("RIGHT", -52, 0)
  b.text:SetWordWrap(false)
  b.text:SetText(it.spec.text)
  local function flip()
    it.set(not it.get())
    Setup:RefreshSoon()
  end
  b.switch = Widgets:Switch(b, it.get, flip, true)
  b.switch:SetPoint("RIGHT", -12, 0)
  b.switch:EnableMouse(false) -- the line takes the click
  b.ring = Theme:CreateRing(b)
  b.ring:SetColor("focus", 0.9)
  b.ring:Hide()
  function b:SetKitFocus(on) self.ring:SetShown(on and true or false) end
  function b:Lit(on) Widgets.Paint(self.bg, on and "settingsRowHover" or "settingsRow") end
  function b:Refresh()
    local on = it.get()
    self.switch:Refresh()
    self.tag:SetShown(not on)
    self.name:SetTextColor(Theme:Color(on and "text" or "textSecondary"))
  end
  b.padActions = function() return { PAD1 = { it.get() and "Turn off" or "Turn on", flip } } end
  b.padFocus = function() point(it, b) end
  b:SetScript("OnClick", flip)
  b:SetScript("OnEnter", function() point(it, b) end)
  b:Refresh()
  parent.stops[#parent.stops + 1] = b
  parent.refreshers[#parent.refreshers + 1] = function() b:Refresh() end
  return b
end

-- what a part does, for the detail (SetupPad.lua leaves out what is said of a mouse)
function Setup:FeatureLines(m) return m.does end

-- a picture of the sheet, twice as wide as high
function Setup:Picture(parent, i, width)
  local t = parent:CreateTexture(nil, "ARTWORK")
  t:SetSize(width, width / 2)
  t:SetTexture(SHEET)
  function t:Set(n)
    local col, row = (n - 1) % 4, math.floor((n - 1) / 4)
    self:SetTexCoord(col / 4, (col + 1) / 4, row / 8, (row + 1) / 8)
  end
  t:Set(i)
  return t
end

local function detail(parent, height)
  local d = CreateFrame("Frame", nil, parent)
  d:SetSize(DETAIL_W, height)
  d.bg = Widgets.Tex(d, "BACKGROUND", "track")
  d.bg:SetAllPoints()
  d.art = Setup:Picture(d, 1, DETAIL_W - 20)
  d.art:SetPoint("TOP", 0, -10)
  d.title = Kit:Text(d, "heading", 14)
  d.title:SetPoint("TOPLEFT", d.art, "BOTTOMLEFT", 0, -10)
  d.text = Kit:Text(d, "label")
  d.text:SetPoint("TOPLEFT", d.title, "BOTTOMLEFT", 0, -6)
  d.off = Kit:Text(d, "muted")
  d.off:SetPoint("TOPLEFT", d.text, "BOTTOMLEFT", 0, -8)
  for _, fs in ipairs({ d.text, d.off }) do
    fs:SetWidth(DETAIL_W - 20)
    fs:SetWordWrap(true)
    fs:SetSpacing(2)
  end
  function d:Draw(it)
    self.art:Set(it.spec.art)
    self.title:SetText(it.module.label)
    self.text:SetText("· " .. table.concat(Setup:FeatureLines(it.module), "\n· "))
    local replaces = it.module.replaces and it.module.replaces:gsub("%s*%b()", "")
    self.off:SetText(it.spec.off or replaces and ("Without it: Blizzard's %s."):format(replaces) or "")
    return 10 + self.art:GetHeight() + 10 + (plain(self.title:GetStringHeight()) or 16) + 6
      + (plain(self.text:GetStringHeight()) or 0) + 8 + (plain(self.off:GetStringHeight()) or 0) + 12
  end
  return d
end

-- the lines with the detail beside them; returns the height
function Setup:BuildFeatures(f, key)
  local list, width = parts(key), self.Inner()
  local d = detail(f, 100)
  d:SetPoint("TOPLEFT", width - DETAIL_W, 0)
  local lines, tall = {}, #list * 49 - 3
  for _, it in ipairs(list) do tall = math.max(tall, math.ceil(d:Draw(it))) end
  d:SetHeight(tall)
  local function point(it, b)
    for _, l in ipairs(lines) do l:Lit(l == b) end
    d:Draw(it)
  end
  for i, it in ipairs(list) do
    lines[i] = line(f, it, width - DETAIL_W - GAP, point)
    lines[i]:SetPoint("TOPLEFT", 0, -(i - 1) * 49)
  end
  if list[1] then point(list[1], lines[1]) end
  return tall
end

-- only the lines, from y on; returns their height
function Setup:FeatureList(f, y, key)
  local list = parts(key)
  for i, it in ipairs(list) do
    local b = line(f, it, self.Inner(), function(_, b) b:Lit(true) end)
    b:SetPoint("TOPLEFT", 0, -(y + (i - 1) * 49))
    b:SetScript("OnLeave", function() b:Lit(false) end)
  end
  return #list * 49 - 3
end

--------------------------------------------------------------------------
-- Lists and meter: what the quest list, the loot feed and the meter do by themselves. All three on the page, each with
-- its choice, its pictures and what they mean.
--------------------------------------------------------------------------

local PANELS = { { "QuestTracker", "Quest list" }, { "Loot", "Loot feed" }, { "Meter", "Damage meter" } }
Setup.PanelNote = {} -- by module: a word more (SetupPad.lua)

-- those that are on
local function panels()
  local out = {}
  for _, p in ipairs(PANELS) do
    local o = ns:IsModuleEnabled(p[1]) and Setup.RowsOf({ { p[1], ns.PanelPreview.panels[p[1]].key } })[1]
    if o and not (o.row.enable and o.row.enable(o.owner) == false) then
      out[#out + 1] = { id = p[1], owner = o.owner, row = o.row, label = p[2] }
    end
  end
  return out
end

function Setup:HasPanels() return #panels() > 0 end

function Setup:PanelSummary()
  local out = {}
  for _, p in ipairs(panels()) do
    local v = Settings:Get(p.owner, p.row)
    for _, o in ipairs(Settings:Options(p.owner, p.row)) do if o[1] == v then out[#out + 1] = o[2] end end
  end
  return table.concat(out, " · ")
end

function Setup:BuildPanels(f)
  local list, width = panels(), self.Inner()
  if #list == 0 then -- turned off a page ago
    local none = Kit:Text(f, "label")
    none:SetPoint("TOPLEFT", 2, -4)
    none:SetText("The quest list, the loot feed and the meter are off. Nothing to choose here.")
    return 24
  end
  local y = 0
  for i, p in ipairs(list) do
    if i > 1 then y = y + 14 end
    y = y + self.Rows(f, y, { { p.id, p.row.key, p.label } })
    local preview = ns.PanelPreview:Create(f, width, p.id)
    preview:SetPoint("TOPLEFT", 0, -y)
    local say = Kit:Text(f, "muted")
    say:SetPoint("TOPLEFT", preview, "BOTTOMLEFT", 2, -5)
    say:SetWidth(width - 4)
    say:SetWordWrap(true)
    local note, looks, tall = self.PanelNote[p.id], ns.PanelPreview.panels[p.id].choices, 12
    local function draw(v)
      preview:Draw(v)
      say:SetText((looks[v] and looks[v].text or "") .. (note and " " .. note or ""))
    end
    -- as tall as the longest of its sentences: a pick moves nothing
    for v in pairs(looks) do
      draw(v)
      tall = math.max(tall, math.ceil(plain(say:GetStringHeight()) or 0))
    end
    local function now() draw(Settings:Get(p.owner, p.row)) end
    now()
    f.refreshers[#f.refreshers + 1] = now
    y = y + preview:GetHeight() + 5 + tall
  end
  return y
end

ns:RegisterCallback("MODULE_TOGGLED", Setup.FEATURES, function()
  if Setup.frame and Setup.frame:IsShown() then Setup:RefreshSoon() end
end)
