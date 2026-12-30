local addonName, ns = ...

-- Onboarding: the few questions that matter, asked once (docs/ONBOARDING.md). A step names
-- rows of the modules' own schemas, the switches of modules (SetupFeatures.lua), or shows cards for
-- what isn't one row (a profile, a role, a bar layout, click casting: SetupClick.lua). Everything is applied as it is picked; a step with nothing to ask
-- here (a module is off, not for this input) is left out.
--
-- Done is kept per profile and input (profile.setup.desktop) and per character
-- (ShardsCharDB.setup = { picked, done, step }): a new character is asked only what is its
-- own, a profile only what it hasn't answered.

local Theme, Kit, Widgets, Settings = ns.Theme, ns.Kit, ns.Widgets, ns.Settings
-- RAIL: the chapters down the left side; 0: a row of dashes over the page
local Setup = { input = "desktop", RAIL = 168 }
ns.Setup = Setup

local PAD = 16
local INNER -- the width inside the window (Setup:Resize)

local function active(id) return ns:IsModuleActive(id) and ns:GetModule(id) or nil end

--------------------------------------------------------------------------
-- What has been answered
--------------------------------------------------------------------------

local function char()
  local c = ns.db.char
  c.setup = type(c.setup) == "table" and c.setup or {}
  return c.setup
end

-- the saved profile (with a gamepad ns.db.profile is a copy that doesn't carry this)
local function saved(name) return ns.Database.sv.profiles[name or ns.Database:GetProfileName()] or {} end

local function answered(name, input)
  local s = saved(name).setup
  return type(s) == "table" and (input and s[input] or not input and (s.desktop or s.pad)) and true or false
end

local function finished()
  local list = {}
  for _, name in ipairs(ns.Database:GetProfiles()) do if answered(name) then list[#list + 1] = name end end
  return list
end

-- this character is the only one on its profile: what is asked for it may change the profile
local function profileIsOurs()
  return not answered(nil, Setup.input) or #ns.Database:ProfileUsers(ns.Database:GetProfileName()) <= 1
end

--------------------------------------------------------------------------
-- Parts
--------------------------------------------------------------------------

local function paintCard(c, on)
  c.on = on
  Kit:DressButton(c, on and "primary" or "secondary")
  c.desc:SetTextColor(Theme:Color(on and "text" or "textMuted"))
end

-- icon: a game icon before the words. b.need: the height its words take
local function card(parent, w, title, desc, onClick, icon)
  local b = Kit:Button(parent, title, "secondary", onClick, w)
  local x = icon and 56 or 12
  local fs = b:GetFontString()
  fs:ClearAllPoints()
  fs:SetPoint("TOPLEFT", x, -10)
  fs:SetJustifyH("LEFT")
  b.desc = Kit:Text(b, "muted")
  b.desc:SetPoint("TOPLEFT", fs, "BOTTOMLEFT", 0, -4)
  b.desc:SetWidth(w - x - 12)
  b.desc:SetWordWrap(true)
  b.desc:SetText(desc or "")
  if icon then
    local t = b:CreateTexture(nil, "ARTWORK")
    t:SetSize(34, 34)
    t:SetPoint("LEFT", 10, 0)
    t:SetTexture("Interface\\Icons\\" .. icon)
    t:SetTexCoord(0.08, 0.92, 0.08, 0.92)
  end
  local plain = ns.Compat.Plain
  b.need = 10 + (plain(fs:GetStringHeight()) or 12) + 4 + (plain(b.desc:GetStringHeight()) or 12) + 8
  return b
end

-- cards in columns; items = { { value, title, desc, icon } }, get() -> value, pick(value). h: their least
-- height; all are as tall as the longest text needs. Returns the height of the whole; the cards too: a
-- step may add to them (a sample)
local function cards(parent, y, items, cols, h, get, pick)
  local w = (INNER - (cols - 1) * 4) / cols
  local all = {}
  local function refresh() for _, c in ipairs(all) do paintCard(c, c.value == get()) end end
  for i, it in ipairs(items) do
    local c = card(parent, w, it[2], it[3], function() pick(it[1]); refresh() end, it[4])
    c.value = it[1]
    h = math.max(h, math.ceil(c.need))
    all[i] = c
    parent.stops[#parent.stops + 1] = c
  end
  for i, c in ipairs(all) do
    c:SetHeight(h)
    c:SetPoint("TOPLEFT", ((i - 1) % cols) * (w + 4), -(y + math.floor((i - 1) / cols) * (h + 4)))
  end
  refresh()
  parent.refreshers[#parent.refreshers + 1] = refresh
  return math.ceil(#items / cols) * (h + 4) - 4, all
end

-- may this row be asked? (SetupPad.lua: only what the pad's settings show)
function Setup:Allows() return true end

-- the schema's own rows; spec = { module id or "General", key, a short label instead of label and description }
local function rowsOf(list)
  local owners = {}
  for _, spec in ipairs(list) do
    local owner = spec[1] == "General" and ns.Config.General or active(spec[1])
    if owner then
      if owner == ns.Config.General then owner.db = ns.db.profile.general end
      for _, it in ipairs(Settings:Rows(owner.settings)) do
        local row = it.row
        if row.key == spec[2] and Setup:Allows(row, it.section) and ns.Input:Fits(row.only) and not (it.section and not ns.Input:Fits(it.section.only))
          and not (row.show and row.show(owner) == false) and not (list.live and row.enable and row.enable(owner) == false) then
          local words = ns.Words[spec[1] .. "." .. spec[2]] or {}
          owners[#owners + 1] = { owner = owner, row = setmetatable({ advanced = false, label = spec[3] or words[1],
            desc = spec[3] and "" or words[2] }, { __index = row }) }
        end
      end
    end
  end
  return owners
end

local function rows(parent, y, list)
  local start = y
  for _, o in ipairs(rowsOf(list)) do
    local page = ns.ConfigPage:Build(o.owner, { o.row }, parent, INNER)
    page.frame:SetPoint("TOPLEFT", 0, -y)
    for _, it in ipairs(page.items) do -- no Reset here: Back and another pick do it
      if it.frame.reset then it.frame.reset:Hide(); it.frame.reset = nil end
    end
    page:Refresh()
    for _, w in ipairs(page:PadRows()) do parent.stops[#parent.stops + 1] = w end
    parent.refreshers[#parent.refreshers + 1] = function() page:Refresh() end
    y = y + page:Layout() + 2
  end
  return y - start
end

local function valueOf(id, key)
  local r = rowsOf({ { id, key } })[1]
  if not r then return nil end
  return Settings:Get(r.owner, r.row), r
end

local function optionLabel(id, key)
  local v, r = valueOf(id, key)
  for _, o in ipairs(r and Settings:Options(r.owner, r.row) or {}) do if o[1] == v then return o[2] end end
end

--------------------------------------------------------------------------
-- Steps: key, title(), desc, on() is it asked, build(parent), next() leaving it forward
-- (false: stay), summary()
--------------------------------------------------------------------------

-- one key and one meaning everywhere (Core/Fade.lua): on, it fades
local SEE = {
  { "Chat", "fadeIdle", "Chat" }, { "QuestTracker", "fadeIdle", "Quest list" }, { "Loot", "fadeIdle", "Loot feed" },
  { "Meter", "fadeIdle", "Damage meter" }, { "UnitFrames", "fadeIdle", "Your frame" }, { "Auras", "fadeIdle", "Your buffs" },
}

SEE.live = true -- only the parts that are on (the damage meter has a switch)

local AUTO = {
  { "Vendor", "sellJunk" }, { "Vendor", "repair" }, { "Loot", "fastLoot" },
  { "Quests", "autoAccept" }, { "Quests", "autoTurnIn" },
}

local TIPS = { { "Tooltips", "players" }, { "Tooltips", "combatFriendly" }, { "Tooltips", "combatEnemy" } }

-- "fade", "shown", or nil for a mix
local function seeing()
  local fade, shown = true, true
  for _, r in ipairs(rowsOf(SEE)) do
    if Settings:Get(r.owner, r.row) then shown = false else fade = false end
  end
  return fade and "fade" or shown and "shown" or nil
end

local function see(which)
  local on = which == "fade"
  for _, r in ipairs(rowsOf(SEE)) do
    if on ~= (Settings:Get(r.owner, r.row) and true or false) then Settings:Set(r.owner, r.row, on) end
  end
end

-- a small title over a block
local function caption(parent, y, text)
  local t = Kit:Text(parent, "heading", 14)
  t:SetPoint("TOPLEFT", 2, -y)
  t:SetText(text)
  return 24
end

-- the skin and the fonts, picked apart: any skin with any fonts. One picture of both together
-- (LookPreview.lua); it shows what is pointed at before it is picked.
local STYLE = { { "General", "look" }, { "General", "fonts" } }

local function styleStep(parent)
  local preview = ns.LookPreview:Create(parent, INNER)
  preview:SetPoint("TOPLEFT")
  local y = preview.tall + 12
  local owners = rowsOf(STYLE)
  local over = {} -- by key: the one pointed at
  local function draw()
    local v = {}
    for _, r in ipairs(owners) do v[r.row.key] = over[r.row.key] or Settings:Get(r.owner, r.row) end
    preview:Draw(v.look or ns.Look:Saved(), v.fonts or Theme:FontSet())
  end
  for _, r in ipairs(owners) do
    y = y + caption(parent, y, r.row.label)
    local items, key = {}, r.row.key
    for _, o in ipairs(Settings:Options(r.owner, r.row)) do items[#items + 1] = { o[1], o[2] } end
    local h, all = cards(parent, y, items, #items, 34, function() return Settings:Get(r.owner, r.row) end,
      function(v) Settings:Set(r.owner, r.row, v) end)
    for _, c in ipairs(all) do
      if key == "fonts" then c:GetFontString():SetFont(Theme:FontSetFiles(c.value), 14, "") end
      local function point() over = { [key] = c.value }; draw() end
      c:HookScript("OnEnter", point)
      c:HookScript("OnLeave", function() over = {}; draw() end)
      c.padFocus = point
    end
    y = y + h + 12
  end
  draw()
  parent.refreshers[#parent.refreshers + 1] = draw
  return y
end

-- under the skin and the fonts (SetupPad.lua has more)
Setup.SIZE = { { "General", "uiScale" } }

-- a role (Core/Role.lua) -> a setup of Group Frames
local GROUP = { holy = "healer", resto = "healer", prot = "tank", bear = "tank" }

-- (SetupPad.lua changes some and adds its own)
local steps = {} -- by key
local STEPS = {
  { key = "who", name = "Profile", title = function() return "Settings for " .. (UnitName("player") or "this character") end,
    desc = "A character Shards hasn't seen yet. Next reloads the UI if the profile changes.",
    on = function() return not char().picked and #finished() > 0 end,
    build = function(f) return Setup:BuildWho(f) end,
    next = function() return Setup:ApplyWho() end },

  { key = "welcome", name = "Welcome", title = function() return "Welcome to Shards UI" end,
    on = function() return not answered(nil, Setup.input) end,
    build = function(f) return Setup:BuildWelcome(f) end },

  { key = "look", name = "Look", title = function() return "Look" end,
    desc = "Any skin goes with any fonts. The picture shows how it will be after the reload at the end; the size changes at once.",
    on = function() return not answered(nil, Setup.input) end,
    build = function(f)
      -- the skin and the fonts are the same with a gamepad: asked once
      local y = (Setup.manual or not answered()) and styleStep(f) or 0
      return y + rows(f, y, Setup.SIZE)
    end,
    summary = function()
      local skin, set = optionLabel("General", "look"), optionLabel("General", "fonts")
      return skin and set and skin .. ", " .. set or skin or set
    end },

  { key = "role", name = "Your role", title = function() return ("How do you play your %s?"):format((UnitClass("player") or "character"):lower()) end,
    desc = "Which stats and gear count, which buffs you are reminded of, and how your party and raid are laid out.",
    on = function() return not char().done and #ns.Role:List() > 0 end,
    build = function(f)
      local g = active("GroupFrames")
      Setup.role = Setup.role or ns.Role:Get()
      local items = {}
      for _, r in ipairs(ns.Role:List()) do
        local setup = g and profileIsOurs() and Setup:GroupText(g, GROUP[r[1]] or "damage")
        items[#items + 1] = { r[1], r[2], setup or "The stats and buffs that matter for it.", r[3] }
      end
      return (cards(f, 0, items, 1, 54, function() return Setup.role end, function(v) Setup.role, Setup.rolePicked = v, true end))
    end,
    next = function()
      local m, g = active("MissingBuffs"), active("GroupFrames")
      if not Setup.role then return end
      -- run again and not touched: "from talents" stays
      if Setup.rolePicked or not Setup.manual then
        if m then m:SetRole(Setup.role) else ns.Role:Set(Setup.role) end
      end
      if Setup.roleApplied == Setup.role then return end
      if g and profileIsOurs() then Setup:ApplyGroup(g, GROUP[Setup.role] or "damage") end
      Setup.roleApplied = Setup.role
    end,
    summary = function()
      local r = ns.Role:Entry()
      return r and r[2]
    end },

  { key = "bars", name = "Action bars", deep = true, title = function() return "Action bars" end,
    desc = "Your real bars change behind this window as you pick. Move single bars later in Edit Mode.",
    on = function() return active("ActionBars") ~= nil and not answered(nil, Setup.input) end,
    build = function(f) return Setup:BuildBars(f) end,
    enter = function() active("ActionBars"):ShowSlots(true) end,
    leave = function()
      local m = active("ActionBars")
      if m then m:ShowSlots(false) end
    end,
    summary = function()
      local m = active("ActionBars")
      for _, t in ipairs(m and m.TEMPLATES or {}) do if t.key == m.db.template then return t.label end end
    end },

  { key = "clicks", name = "Click casting", deep = true, title = function() return "Click casting" end,
    desc = "Help someone in your group with one click on their frame, whatever you play.",
    on = function() return not char().done and Setup:HasClicks() end,
    build = function(f) return Setup:BuildClicks(f) end,
    summary = function() return Setup:ClickSummary() end },

  { key = "fight", name = "In a fight", deep = true, title = function() return "In a fight" end,
    desc = "All of this is part of Shards, and we recommend to leave it on. Point at a line to see more.",
    on = function() return not answered() and Setup:HasFeatures("fight") end,
    build = function(f) return Setup:BuildFeatures(f, "fight") end,
    summary = function() return Setup:FeatureSummary("fight") end },

  { key = "screen", name = "On the screen", deep = true, title = function() return "On the screen" end,
    desc = "What is there all the time. We recommend to leave it on. Point at a line to see more.",
    on = function() return not answered() and Setup:HasFeatures("screen") end,
    build = function(f) return Setup:BuildFeatures(f, "screen") end,
    summary = function() return Setup:FeatureSummary("screen") end },

  { key = "panels", name = "Lists and meter", deep = true, title = function() return "Lists and meter" end,
    desc = "What each does by itself. The pictures show it before, during and after.",
    on = function() return not answered(nil, Setup.input) and Setup:HasPanels() end,
    build = function(f) return Setup:BuildPanels(f) end,
    summary = function() return Setup:PanelSummary() end },

  { key = "quiet", name = "Quiet moments", deep = true, title = function() return "Quiet moments" end,
    desc = "What Shards does while nothing happens, and which tooltips you want to see.",
    on = function() return not answered(nil, Setup.input) and #rowsOf(SEE) > 0 end,
    build = function(f)
      local y, all = cards(f, 0, {
        { "fade", "Fade away (recommended)", steps.quiet.about },
        { "shown", "Always there", "Everything stays bright, whatever happens." },
      }, 2, 50, seeing, function(v) see(v); Setup:RefreshSoon() end)
      local w = all[1]:GetWidth() - 24
      for _, c in ipairs(all) do
        c:SetHeight(y + w / 2 + 8)
        Setup:Picture(c, c.value == "fade" and 24 or 23, w):SetPoint("BOTTOM", 0, 12)
      end
      y = y + w / 2 + 8
      if (Setup.manual or not answered()) and #rowsOf(TIPS) > 0 then -- the same with a gamepad: asked once
        y = y + 14
        y = y + caption(f, y, "Tooltips in the world")
        y = y + rows(f, y, TIPS)
      end
      return y
    end,
    about = "Chat, lists, meter and your frame turn faint. They come back at once with news, in a fight or under your cursor.",
    summary = function()
      local v = seeing()
      return v == "shown" and "Always there" or v == "fade" and "Fades away" or "Your own mix"
    end },

  { key = "windows", name = "Bags and windows", deep = true, title = function() return "Bags and windows" end,
    desc = "What opens when you need it. We recommend to leave it on. Point at a line to see more.",
    on = function() return not answered() and Setup:HasFeatures("windows") end,
    build = function(f) return Setup:BuildFeatures(f, "windows") end,
    summary = function() return Setup:FeatureSummary("windows") end },

  { key = "auto", name = "Less clicking", deep = true, title = function() return "Less clicking" end,
    desc = "Chores Shards can do for you. The same with a gamepad and without.",
    on = function() return not answered() and #rowsOf(AUTO) > 0 end,
    build = function(f)
      local y = rows(f, 0, AUTO)
      return Setup:HasFeatures("auto") and y + Setup:FeatureList(f, y, "auto") or y
    end,
    summary = function()
      local junk = optionLabel("Vendor", "sellJunk")
      return junk and ("Sell junk: %s"):format(junk:lower()) or nil
    end },

  { key = "tour", name = "Where things are", title = function() return "Where things are" end,
    desc = "The numbers are on your screen now. Point at a card and its place lights up.",
    on = function() return not answered(nil, Setup.input) end,
    build = function(f) return Setup:BuildTour(f) end,
    enter = function() ns.Tour:Show(Setup.places) end,
    leave = function() ns.Tour:Hide() end,
    again = "Show" },

  { key = "done", name = "All set", title = function() return "All set" end,
    desc = "All of it is in the settings too: /shards. This can be run again from General.",
    on = function() return true end,
    build = function(f) return Setup:BuildDone(f) end },
}

for _, step in ipairs(STEPS) do steps[step.key] = step end

Setup.STEPS, Setup.SEE, Setup.Rows, Setup.RowsOf, Setup.Cards = STEPS, SEE, rows, rowsOf, cards
Setup.OptionLabel, Setup.Answered = optionLabel, answered
function Setup.Inner() return INNER end

-- the role's setup of the group frames: what it says, and picking it
function Setup:GroupText(g, key) return g:SetupShort(key) end
function Setup:ApplyGroup(g, key) g:ApplySetup(key) end

--------------------------------------------------------------------------
-- The larger steps
--------------------------------------------------------------------------

-- the first page: what this is, and the short way or the whole
function Setup:BuildWelcome(f)
  local logo = f:CreateTexture(nil, "ARTWORK")
  logo:SetSize(72, 72)
  logo:SetPoint("TOPLEFT", 4, -4)
  logo:SetTexture([[Interface\AddOns\Shards\Media\Textures\logo.tga]])
  local about = Kit:Text(f, "label", 13)
  about:SetPoint("TOPLEFT", 94, -4)
  about:SetWidth(INNER - 98)
  about:SetWordWrap(true)
  about:SetSpacing(4)
  about:SetText("One addon for the whole interface: frames, bars, bags, chat, quests and windows, with click casting, gear comparison, "
    .. "fishing and more built in.\nEverything is on and ready to play. The next pages show what there is, and let you make it yours.")
  local y = math.max(84, (ns.Compat.Plain(about:GetStringHeight()) or 0) + 8) + 16
  return y + cards(f, y, {
    { false, "Show me around (recommended)", "Every part of Shards with a picture and a switch, then where to find it." },
    { true, "Quick start", "The look, your role and where things are. All the rest as we set it up." },
  }, 1, 60, function() return char().short and true or false end, function(v)
    char().short = v or nil
    self.list = self:Steps(self.manual)
    self:DrawProgress()
  end)
end

function Setup:WhoModes()
  return {
    { "same", "Use the same profile", "One set of settings for both. A change on one shows on the other." },
    { "copy", "Copy it", "A profile of its own that starts as a copy." },
    { "fresh", "Start fresh", "A profile of its own from the defaults, then every question." },
    { "paste", "Paste a profile string", "From Export on the Profiles page, yours or someone else's." },
  }
end

function Setup:BuildWho(f)
  local DB = ns.Database
  local current = DB:GetProfileName()
  local w = self.who or { mode = "same", profile = answered(current) and current or finished()[1] }
  self.who = w
  local function sub()
    local users = {}
    for _, u in ipairs(DB:ProfileUsers(w.profile)) do
      if u ~= DB:CharacterLabel(DB.charKey) then users[#users + 1] = u end
    end
    local inputs = {}
    if answered(w.profile, "desktop") then inputs[#inputs + 1] = "Desktop" end
    if answered(w.profile, "pad") then inputs[#inputs + 1] = "Gamepad" end
    return (#users > 0 and "Used by " .. table.concat(users, ", ") .. ". " or "") .. "Set up for " .. table.concat(inputs, " and ") .. "."
  end
  local label = Kit:Text(f, "label")
  label:SetPoint("TOPLEFT", 2, -7)
  label:SetText("Profile")
  local info = Kit:Text(f, "muted")
  local pick = Kit:Dropdown(f, 220, function()
    local items = {}
    for _, name in ipairs(finished()) do
      items[#items + 1] = { text = name, checked = name == w.profile, func = function()
        w.profile = name
        info:SetText(sub())
        f.pick:Refresh()
      end }
    end
    return items
  end, function() return w.profile end)
  f.pick = pick
  pick:SetPoint("LEFT", label, "RIGHT", 12, 0)
  pick:Refresh()
  f.stops[#f.stops + 1] = pick
  info:SetPoint("LEFT", pick, "RIGHT", 12, 0)
  info:SetWidth(INNER - 300)
  info:SetText(sub())
  local area
  local h = 40 + cards(f, 40, self:WhoModes(), 1, 54, function() return w.mode end, function(v)
    w.mode = v
    area:SetShown(v == "paste")
  end)
  area = Widgets:TextArea(f, INNER, 70, "Paste the string here.")
  area:SetPoint("TOPLEFT", 0, -(h + 8))
  area:SetShown(w.mode == "paste")
  w.area = area
  self.problem = Kit:Text(f, "muted")
  self.problem:SetPoint("TOPLEFT", 2, -(h + 84))
  self.problem:SetWidth(INNER)
  self.problem:SetTextColor(Theme:Color("danger"))
  return h + 104
end

-- false: stay on the step (a bad string, or the UI is about to reload)
function Setup:ApplyWho()
  local DB, w = ns.Database, self.who
  if not w then return end
  local current, name, err = DB:GetProfileName(), nil, nil
  local own = DB:UniqueProfileName(DB:CharacterLabel(DB.charKey))
  if w.mode == "same" then name = w.profile
  elseif w.mode == "copy" then name, err = DB:NewProfile(own, w.profile)
  elseif w.mode == "fresh" then name, err = DB:NewProfile(own)
  else name, err = ns.ProfileIO:Import(w.area:GetText(), own) end
  if not name then
    self.problem:SetText(err or "")
    return false
  end
  char().picked, char().step = true, nil
  self.who = nil
  if name == current then return end
  DB:SetProfile(name)
  ns.Reload:Now()
  return false
end

function Setup:BuildBars(f)
  local m = active("ActionBars")
  local hovered, over = false, nil
  local preview = m:CreateLayoutPreview(f, INNER)
  preview:SetPoint("TOPLEFT")
  local y = preview:GetHeight() + 8
  local text = Kit:Text(f, "muted")
  local function draw()
    local key = over or m.db.template
    preview:Draw(key, hovered)
    text:SetText(m.TEMPLATE_DESC[key] or "")
  end
  local x = 2
  for _, it in ipairs({ { "textSecondary", "Always there" }, { "selected", "Under the cursor" }, { "warning", "Drawer" } }) do
    local t = f:CreateTexture(nil, "ARTWORK")
    t:SetColorTexture(Theme:Color(it[1]))
    t:SetSize(12, 12)
    t:SetPoint("TOPLEFT", x, -(y + 8))
    local l = Kit:Text(f, "muted")
    l:SetPoint("LEFT", t, "RIGHT", 6, 0)
    l:SetText(it[2])
    x = x + 34 + (ns.Compat.Plain(l:GetStringWidth()) or 80)
  end
  local show
  show = Kit:Button(f, "Show under the cursor", "secondary", function()
    hovered = not hovered
    Kit:DressButton(show, hovered and "primary" or "secondary")
    draw()
  end)
  show:SetPoint("TOPRIGHT", 0, -y)
  y = y + 38
  local n = #m.TEMPLATES
  local w = (INNER - (n - 1) * 4) / n
  local all = {}
  local function refresh()
    for _, b in ipairs(all) do Kit:DressButton(b, b.key == m.db.template and "primary" or "secondary") end
    draw()
  end
  for i, t in ipairs(m.TEMPLATES) do
    local b = Kit:Button(f, t.label, "secondary", function()
      if m.db.template ~= t.key then m:ApplyTemplate(t.key) end
      refresh()
    end, w)
    b.key = t.key
    b:SetPoint("TOPLEFT", (i - 1) * (w + 4), -y)
    b:HookScript("OnEnter", function() over = t.key; draw() end)
    b:HookScript("OnLeave", function() over = nil; draw() end)
    all[i] = b
  end
  y = y + Kit.BUTTON_H + 10
  text:SetPoint("TOPLEFT", 2, -y)
  text:SetWidth(INNER)
  refresh()
  f.refreshers[#f.refreshers + 1] = refresh
  return y + 18
end

-- a card for each place on the screen (Config/Tour.lua); a click keeps its place lit
function Setup:BuildTour(f)
  local Tour, items, kept = ns.Tour, {}, nil
  self.places = Tour:List()
  for i, it in ipairs(self.places) do
    items[i] = { it, it.number and ("%d · %s"):format(it.number, it.title) or it.title, it.text }
  end
  local h, all = cards(f, 0, items, 2, 46, function() return kept end, function(it)
    kept = kept ~= it and it or nil
    Tour:Point(kept)
  end)
  for _, c in ipairs(all) do
    c:HookScript("OnEnter", function() Tour:Point(c.value) end)
    c:HookScript("OnLeave", function() Tour:Point(kept) end)
    c.padFocus = function() Tour:Point(c.value) end
    c.padInfo = true -- the focus lights it: nothing for A
  end
  return h
end

function Setup:BuildDone(f)
  local y = 0
  for i, step in ipairs(self.list) do
    if step.key ~= "done" and step.key ~= "who" and step.key ~= "welcome" then
      local row = CreateFrame("Frame", nil, f)
      row:SetSize(INNER, 44)
      row:SetPoint("TOPLEFT", 0, -y)
      row.bg = Widgets.Tex(row, "BACKGROUND", "settingsRow")
      row.bg:SetAllPoints()
      local t = Kit:Text(row, "label")
      t:SetPoint("LEFT", 14, 0)
      t:SetText(step.title())
      local b = Kit:Button(row, step.again or "Change", "secondary", function() self:Go(i) end)
      b:SetPoint("RIGHT", -8, 0)
      f.stops[#f.stops + 1] = b
      local s = Kit:Text(row, "muted")
      s:SetPoint("RIGHT", b, "LEFT", -12, 0)
      s:SetText(step.summary and step.summary() or "")
      y = y + 46
    end
  end
  return y
end

--------------------------------------------------------------------------
-- The window
--------------------------------------------------------------------------

function Setup:WindowSize() return 840, 660 end

-- before a step is built: its parts are as wide as the window
function Setup:Resize()
  local width, height = self:WindowSize()
  INNER = width - PAD * 2 - self.RAIL
  self.frame:SetSize(width, height)
  self.desc:SetWidth(INNER)
end

-- The last step's buttons. The game refused ReloadUI() from our click here (2026-12-30, mouse, out of
-- combat), so they are secure buttons that run /reload, as in Core/Popup.lua; the answers are saved
-- in PreClick. They make the window protected: it is only shown and hidden out of combat.
function Setup:ReloadButton(text, variant, arrange)
  local b = Kit:Button(self.frame.footer, text, variant, nil, nil, "SecureActionButtonTemplate")
  b:RegisterForClicks("AnyUp")
  b:SetAttribute("useOnKeyDown", false)
  b:SetAttribute("type", "macro")
  b:SetAttribute("macrotext", "/reload")
  b:SetScript("PreClick", function()
    self:Save(arrange)
    C_Timer.After(0.5, function() -- still here: refused
      ns:RunAfterCombat(function() self:Dismiss() end)
      ns.Reload:Say()
    end)
  end)
  return b
end

function Setup:Create()
  local f = Kit:Window("ShardsSetup", { title = "Shards UI setup", point = { "CENTER", 0, 0 } })
  self.frame = f
  f:Footer()
  self.back = f.footer:AddLeft(Kit:Button(f.footer, "Back", "secondary", function() self:Go(self.at - 1) end))
  self.nextButton = f.footer:AddRight(Kit:Button(f.footer, "Next", "primary", function() self:Next() end, 120))
  self.skip = f.footer:AddRight(Kit:Button(f.footer, "Skip the rest", "ghost", function() self:Skip() end))
  -- on the last step, where Skip was
  self.arrange = self:ReloadButton("Arrange frames", "secondary", true)
  self.arrange:SetPoint("RIGHT", self.nextButton, "LEFT", -8, 0)
  self.play = self:ReloadButton("Reload and play", "primary")
  self.play:SetAllPoints(self.nextButton) -- in place of Next on the last step
  self.title = Kit:Text(f.body, "title", 18)
  self.title:SetPoint("TOPLEFT", 0, -14)
  self.desc = Kit:Text(f.body, "muted")
  self.desc:SetPoint("TOPLEFT", self.title, "BOTTOMLEFT", 0, -4)
  self.dots, self.chapters = {}, {}
  if self.RAIL > 0 then
    f.body:SetPoint("TOPLEFT", self.RAIL + PAD, -(Kit.TITLE_H + 14))
    self.rail = CreateFrame("Frame", nil, f)
    self.rail:SetPoint("TOPLEFT", 0, -Kit.TITLE_H)
    self.rail:SetPoint("BOTTOMLEFT", f.footer, "TOPLEFT")
    self.rail:SetWidth(self.RAIL)
    self.rail.bg = Widgets.Tex(self.rail, "BACKGROUND", "rail")
    self.rail.bg:SetAllPoints()
  end
  self:Resize()
  f:SetScript("OnHide", function() self:Hidden() end)
  f.close:SetScript("OnClick", function() self:AskClose() end)
end

local function drawDots(self)
  local n = #self.list
  local w = (INNER - (n - 1) * 4) / n
  for i = 1, math.max(n, #self.dots) do
    local d = self.dots[i]
    if not d then
      d = self.frame.body:CreateTexture(nil, "ARTWORK")
      d:SetHeight(3)
      self.dots[i] = d
    end
    d:SetShown(i <= n)
    if i <= n then
      d:ClearAllPoints()
      d:SetPoint("TOPLEFT", (i - 1) * (w + 4), 0)
      d:SetWidth(w)
      d:SetColorTexture(Theme:Color(i <= self.at and "text" or "selected"))
    end
  end
end

-- the chapters: done, here, to come. A click goes to one you have seen
local function chapter(self, i)
  local b = CreateFrame("Button", nil, self.rail)
  b:SetSize(self.RAIL - 12, 28)
  b:SetPoint("TOPLEFT", 6, -(10 + (i - 1) * 30))
  b.bg = Widgets.Tex(b, "BACKGROUND", "rowHover")
  b.bg:SetAllPoints()
  b.mark = Widgets.Tex(b, "BORDER", "raised")
  b.mark:SetSize(18, 18)
  b.mark:SetPoint("LEFT", 6, 0)
  b.number = Kit:Text(b, "muted", 10)
  b.number:SetPoint("CENTER", b.mark)
  b.tick = b:CreateTexture(nil, "ARTWORK")
  b.tick:SetSize(12, 12)
  b.tick:SetPoint("CENTER", b.mark)
  b.tick:SetTexture(Kit.ICONS .. "check")
  b.tick:SetVertexColor(Theme:Color("textSecondary"))
  b.name = Kit:Text(b, "label")
  b.name:SetPoint("LEFT", b.mark, "RIGHT", 8, 0)
  b.name:SetPoint("RIGHT", -4, 0)
  b.name:SetWordWrap(false)
  b:SetScript("OnClick", function() self:Jump(i) end)
  b:SetScript("OnEnter", function() if b:IsEnabled() then b.name:SetTextColor(Theme:Color("text")) end end)
  b:SetScript("OnLeave", function() b:Ink() end)
  function b:Ink()
    self.name:SetTextColor(Theme:Color(self.at == i and "text" or i <= (Setup.seen or 1) and "textSecondary" or "textMuted"))
  end
  function b:Draw()
    local at, seen = self.at == i, i <= (Setup.seen or 1)
    local before = i < self.at
    self.bg:SetShown(at)
    Widgets.Paint(self.mark, at and "primary" or "raised")
    self.number:SetShown(not before)
    self.number:SetText(i)
    self.number:SetTextColor(Theme:Color(at and "primaryText" or "textMuted"))
    self.tick:SetShown(before)
    self:Ink()
    self:SetEnabled(seen and not at) -- (under the mouse this runs OnLeave)
  end
  return b
end

function Setup:DrawProgress()
  if self.RAIL == 0 then return drawDots(self) end
  for i = 1, math.max(#self.list, #self.chapters) do
    local b, step = self.chapters[i], self.list[i]
    if not b then
      b = chapter(self, i)
      self.chapters[i] = b
    end
    b:SetShown(step ~= nil)
    if step then
      b.at = self.at
      b.name:SetText(step.name)
      b:Draw()
    end
  end
end

-- to a chapter seen before; forward, what is picked here counts first
function Setup:Jump(i)
  local step = self.list[self.at]
  if step.key == "who" then return end
  if i > self.at and step.next and step.next() == false then return end
  self:Go(i)
end

local function leave(self)
  local step = self.list and self.list[self.at]
  if step and step.leave and self.entered then step.leave() end
  self.entered = nil
end

local function enter(self)
  local step = self.list[self.at]
  if step.enter and not self.entered then step.enter() end
  self.entered = true
end

-- a step's own frame. refreshers: read the values again; stops: what a gamepad can go to.
-- A step taller than the window scrolls. EDGE: room for the glow of a card, which the scroll
-- frame would cut.
local EDGE = 4
Setup.EDGE = EDGE
function Setup:NewContent()
  if not self.scroll then
    local sf = ns.Widgets:ScrollArea(self.frame.body)
    sf:SetPoint("TOPLEFT", -EDGE, -(74 - EDGE))
    sf:SetPoint("BOTTOMRIGHT", EDGE, 0)
    self.scroll, self.page = sf, CreateFrame("Frame", nil, sf)
    sf:SetScrollChild(self.page)
  end
  local content = CreateFrame("Frame", nil, self.page)
  content.refreshers, content.stops = {}, {}
  content:SetPoint("TOPLEFT", EDGE, -EDGE)
  content:SetSize(INNER, 1)
  return content
end

function Setup:NextLabel()
  if self.at < #self.list then return "Next" end
  return "Reload and play"
end

function Setup:CanSkip()
  return self.at < #self.list and self.list[self.at].key ~= "who"
end

function Setup:Skip() self:Go(#self.list) end

-- the step's parts, made anew
function Setup:Build()
  if self.content then self.content:Hide() end
  local content = self:NewContent()
  self.content = content
  content:SetHeight(math.max(1, self.list[self.at].build(content) or 1))
  self.page:SetSize(content:GetWidth() + EDGE * 2, content:GetHeight() + EDGE * 2)
end

-- the same step again, where it stood: another scale, or a pick that changes the page
function Setup:Relayout()
  local y = self.scroll:GetVerticalScroll()
  self:Resize()
  self:Build()
  self.scroll:SetVerticalScroll(math.max(0, math.min(y, self.page:GetHeight() - self.scroll:GetHeight())))
  self.scroll:UpdateThumb()
end

function Setup:Go(i)
  leave(self)
  i = math.max(1, math.min(#self.list, i))
  self.at = i
  local step, f = self.list[i], self.frame
  char().step, char().again = step.key, self.manual or nil -- where to go on after a reload
  self.title:SetText(step.title())
  self.desc:SetText(step.desc or "")
  self:Build()
  self.scroll:SetVerticalScroll(0)
  self.scroll:UpdateThumb()
  self.seen = math.max(self.seen or 1, i)
  self:DrawProgress()
  local last = i == #self.list
  self.back:SetShown(i > 1)
  self.skip:SetShown(self:CanSkip())
  self.arrange:SetShown(last)
  self.play:SetShown(last)
  self.nextButton:SetShown(not last)
  self.nextButton:SetLabel(self:NextLabel(), true)
  enter(self)
end

function Setup:RefreshStep()
  for _, fn in ipairs(self.content and self.content.refreshers or {}) do fn() end
end

-- the same once, on the next frame: a card may set several rows
function Setup:RefreshSoon()
  if self.due then return end
  self.due = true
  C_Timer.After(0, function()
    self.due = nil
    if self.frame and self.frame:IsShown() then ns:SafeCall("Setup:refresh", self.RefreshStep, self) end
  end)
end

function Setup:Next()
  local step = self.list[self.at]
  if step.key == "done" then return self:Finish() end
  if step.next and step.next() == false then return end
  if step.key == "who" then -- answered: the questions that are left
    self.list = self:Steps()
    return self:Go(1)
  end
  self:Go(self.at + 1)
end

-- the role was picked before, with the other input: this one's group frames follow it
function Setup:CarryRole()
  local g = active("GroupFrames")
  if self.manual or answered(nil, self.input) or not (g and char().done and profileIsOurs()) then return end
  if #ns.Role:List() > 0 then self:ApplyGroup(g, GROUP[ns.Role:Get()] or "damage") end
end

-- every question answered. arrange: Edit Mode after the reload
function Setup:Save(arrange)
  self:CarryRole()
  local raw = saved()
  raw.setup = type(raw.setup) == "table" and raw.setup or {}
  raw.setup[self.input] = true
  local c = char()
  c.picked, c.done, c.step, c.again, c.short, c.arrange = true, true, nil, nil, nil, arrange
end

function Setup:Dismiss()
  self.finishing = true
  self.frame:Hide()
  self.finishing, self.paused = nil, nil
end

-- Always ends with a reload: every module starts on what was picked. (The gamepad's Y; the mouse
-- has the ReloadButtons.)
function Setup:Finish()
  self:Save()
  self:Dismiss()
  ns.Reload:Now()
end

-- the player closes it (the cross, Escape, B on the first step): asked first
function Setup:AskClose()
  ns.Popup:Ask({
    text = "Close the setup?\nWhat you have picked so far stays. "
      .. (self.manual and "You can open it again in the settings." or "It asks again at your next login, or type /shards setup."),
    acceptText = "Close", cancelText = "Keep going", careful = true,
    accept = function() self:Close() end,
  })
end

function Setup:Close()
  self.closing = true
  if self.frame:IsShown() then
    self.frame:Hide()
  elseif self.paused then -- a fight took it while the question was up
    self.paused = nil
    self:Hidden()
  end
  self.closing = nil
end

-- closed: by a fight it comes back, by hand it is asked again at the next login
function Setup:Hidden()
  if self.frame:IsShown() then return end -- the whole UI was hidden (Alt+Z), not us
  if not (self.finishing or self.paused or self.closing) then
    -- Escape hides it without asking: back, with the question
    return C_Timer.After(0, function()
      if InCombatLockdown() then self.paused = true return end
      self.frame:Show()
      self:AskClose()
    end)
  end
  leave(self)
  if self.finishing or self.paused then return end
  if self.manual then
    char().step, char().again, char().short = nil, nil, nil
    return
  end
  ns:Print("The setup goes on at your next login, or now: /shards setup")
end

--------------------------------------------------------------------------
-- When it opens
--------------------------------------------------------------------------

-- the steps to ask; all: everything but the profile, answered or not
function Setup:Steps(all)
  local list, marks, own = {}, saved().setup, char()
  local was = { picked = own.picked, done = own.done }
  if all then saved().setup, own.picked, own.done = nil, true, nil end
  for _, step in ipairs(STEPS) do
    if step.on() and not (own.short and step.deep) then list[#list + 1] = step end
  end
  if all then saved().setup, own.picked, own.done = marks, was.picked, was.done end
  return list
end

function Setup:Wanted()
  return not (char().done and answered(nil, self.input))
end

function Setup:CloseOthers() ns.Windows:CloseAll() end

-- manual: "Set up again"
function Setup:Open(manual)
  if InCombatLockdown() then ns:Print("Not in combat.") return end
  if not self.frame then self:Create() end
  if self.frame:IsShown() then return end
  self.manual = manual and not self:Wanted() or false
  self.list = self:Steps(self.manual)
  self.role, self.rolePicked, self.roleApplied, self.who = nil, nil, nil, nil
  if self.manual then self.roleApplied = ns.Role:Get() end
  local at = 1
  for i, step in ipairs(self.list) do if step.key == char().step then at = i end end
  self.seen = self.manual and #self.list or at
  self:CloseOthers()
  self.frame:Show()
  self:Go(at)
end

-- a while after login, when nothing else is going on
function Setup:Start()
  local again = char().again -- a reload in the middle of "Set up again"
  local arrange = char().arrange -- "Arrange frames" on the last step
  char().arrange = nil
  if not (arrange or again or self:Wanted()) then return end
  local function try()
    local busy = InCombatLockdown() or (InCinematic and InCinematic()) or (IsInCinematicScene and IsInCinematicScene())
      or (_G.MovieFrame and _G.MovieFrame:IsShown())
    if busy then return C_Timer.After(2, try) end
    if arrange then return ns.EditMode:Enter() end
    self:Open(again)
  end
  C_Timer.After(2, try)
end

-- a switch flipped: the cards above it follow
ns:RegisterCallback("SETTING_CHANGED", Setup, function()
  if Setup.frame and Setup.frame:IsShown() then Setup:RefreshSoon() end
end)

ns:RegisterCallback("SCALE_CHANGED", Setup, function()
  if Setup.frame and Setup.frame:IsShown() then Setup:Relayout() end
end)

ns:RegisterEvent("PLAYER_REGEN_DISABLED", Setup, function()
  local f = Setup.frame
  if not (f and f:IsShown()) then return end
  Setup.paused = true
  f:Hide()
end)
ns:RegisterEvent("PLAYER_REGEN_ENABLED", Setup, function()
  if not Setup.paused then return end
  Setup.paused = nil
  Setup.frame:Show()
  Setup:Go(Setup.at)
end)
