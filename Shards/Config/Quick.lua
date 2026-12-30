local addonName, ns = ...

-- The settings with a gamepad: one short window (docs/REFACTOR.md 3 "Settings"). The game
-- menu's "Shards UI", /shards and Config:Toggle() open it; the big settings window
-- (Config.lua) is for a mouse. Panels have no buttons of their own with a pad (eye, fold
-- arrow, sort: nothing to point with), so what those did is here too.
--
-- The rows are the modules' own (their settings schema), so defaults and live updates are
-- the same as on the module's page. Which ones: those tagged pad = "own" or "shared"
-- (Core/Pad/Profile.lua). The sections are tabs on the left (LB / RB), one section's rows
-- on the right. On Handheld a row's control stands under its text (Page.lua "stacked").

local Kit = ns.Kit
local Quick = {}
ns.Quick = Quick

local SIDE, TAB_H, PAD, ROW_GAP = 180, 34, 16, 2 -- SIDE: the tabs' column

local PARTS = {
  { label = "Gamepad", "GamepadHints" },
  { label = "Chat", "Chat" },
  { label = "Quests", "QuestTracker", "Quests" },
  { label = "Items", "Loot", "Vendor" },
  { label = "Nameplates", "Nameplates" },
  { label = "Combat", "Tooltips", "Meter", "MissingBuffs" },
  { label = "Frames", "UnitFrames", "GroupFrames" },
  { label = "Graphics", "Graphics" },
}

-- words for rows that say less away from their own page, or speak of a mouse
local FADE = "Faint while nothing happens; back at once with news."
Quick.Words = {
  ["Chat.size"] = { "Chat window size", "How tall the chat is. It is never wider than the room beside the action bars." },
  ["Chat.fontSize"] = { "Chat text size", "Text size in every chat tab." },
  ["Chat.fadeIdle"] = { "Fade chat when idle", FADE },
  ["QuestTracker.fadeIdle"] = { "Fade quest list when idle", FADE },
  ["QuestTracker.sort"] = { "Sort quests" },
  ["QuestTracker.compact"] = { "Compact quest list" },
  ["Loot.fadeIdle"] = { "Fade loot feed when idle", FADE },
  ["Meter.fadeIdle"] = { "Fade damage meter when idle", "Faint out of a fight; back at once in one." },
  ["Meter.display"] = { "How the damage meter shows" },
  ["Loot.idle"] = { "How the loot feed shows", "One line has only the latest drop; Opens on a drop shows the list when you loot something and folds back. The focus button opens it too." },
  ["QuestTracker.display"] = { "How the quest list shows" },
  ["Meter.gameMeter"] = { "Damage meter", "The same switch as in the game's own options." },
  ["Meter.newInstance"] = { "Meter starts over in a new instance", "Cleared when you enter a new dungeon or raid." },
  ["Nameplates.showEnemies"] = { "Enemy nameplates", "Shards' plates over enemies. The same switch as in the game's own options." },
  ["Nameplates.maxDistance"] = { "Nameplate distance" },
  ["Nameplates.npcNames"] = { "Names of NPCs and monsters" },
  ["Tooltips.players"] = { "Tooltips of other players", "Strangers can go without one where crowds gather. Your group always has it." },
  ["Tooltips.combatFriendly"] = { "Hide friendly tooltips in combat", "None for friendly players and NPCs in the world while you fight." },
  ["Tooltips.combatEnemy"] = { "Hide enemy tooltips in combat", "None for enemies while you fight: your target frame shows them." },
  ["MissingBuffs.role"] = { "How you play", "This character's role: which buffs you are reminded of, which stats and gear count." },
  ["MissingBuffs.sound"] = { "Buff reminder sound" },
  ["UnitFrames.fadeIdle"] = { "Fade your frame when idle", "Faint until you fight, take damage or have a target." },
  ["UnitFrames.healthNumbers"] = { "Health numbers", "On your own frame and your target's: percent, points or both." },
  ["GroupFrames.partyLayout"] = { "Party layout" },
  ["GroupFrames.raidArrange"] = { "Raid order" },
}

-- the rows of a schema that belong here, "advanced" ones too
local function shownRows(owner, schema, out)
  for _, it in ipairs(ns.Settings:Rows(schema)) do
    if ns.PadProfile:Shown(it.row, it.section) then
      local words = Quick.Words[owner.name .. "." .. tostring(it.row.key)] or {}
      local desc = words[2] or it.row.desc
      if (it.row.pad or it.section and it.section.pad) == "shared" and type(desc) == "string" then
        desc = desc .. " Shared with Desktop." -- the rest are the gamepad's own
      end
      out[#out + 1] = setmetatable({ advanced = false, label = words[1], desc = desc }, { __index = it.row })
    end
  end
  return out
end

-- every module, on or off (the same switches as Desktop's)
local Modules = { name = "Modules", enabled = true, db = {} }

local function moduleRows()
  local out = {}
  for _, m in ipairs(ns.Catalogue.modules) do
    if ns.Catalogue:IsOffered(m.id) then
      out[#out + 1] = {
        key = "module:" .. m.id, type = "toggle", label = m.label,
        desc = (m.experimental and "Experimental. " or "") .. m.summary,
        get = function() return ns:IsModuleEnabled(m.id) and true or false end,
        set = function(_, v) ns:SetModuleEnabled(m.id, v, true) end,
        isDefault = function() return (ns:IsModuleEnabled(m.id) and true or false) == (ns.Catalogue:DefaultEnabled(m.id) and true or false) end,
        reset = function() ns:SetModuleEnabled(m.id, ns.Catalogue:DefaultEnabled(m.id), true) end,
      }
    end
  end
  return out
end

-- the window on this screen, at any UI scale; clear of the hint bar under it
local function windowSize()
  local w, h = UIParent:GetSize()
  local handheld = ns.Input:Layout() == "handheld"
  return math.floor(math.min(handheld and 960 or 860, w - 80)), math.floor(math.min(620, h - 130))
end

-- A scroll frame with a thin thumb on its right while there is more than fits
-- (SetupPad.lua too). UpdateThumb: after its content's height changed.
function Quick:ScrollArea(parent)
  local sf = CreateFrame("ScrollFrame", nil, parent)
  local thumb = ns.Widgets.Tex(parent, "OVERLAY", "raisedHover")
  thumb:SetWidth(4)
  thumb:Hide()
  local function range()
    local child = sf:GetScrollChild()
    return math.max(0, (child and child:GetHeight() or 0) - sf:GetHeight())
  end
  function sf:UpdateThumb()
    local view, more = self:GetHeight(), range()
    thumb:SetShown(more > 1)
    if more <= 1 then return end
    local h = math.max(24, view * view / (view + more))
    thumb:SetHeight(h)
    thumb:SetPoint("TOPLEFT", self, "TOPRIGHT", 4, -(view - h) * math.min(1, self:GetVerticalScroll() / more))
  end
  sf:EnableMouseWheel(true)
  sf:SetScript("OnMouseWheel", function(_, delta)
    sf:SetVerticalScroll(math.max(0, math.min(range(), sf:GetVerticalScroll() - delta * 60)))
  end)
  sf:HookScript("OnVerticalScroll", function() sf:UpdateThumb() end)
  sf:HookScript("OnSizeChanged", function() sf:UpdateThumb() end)
  return sf
end

-- the sections: a tab each, with one page per module (a page has one owner), one under the other
function Quick:Fill()
  self.stale = nil
  local f = self.frame
  for _, part in ipairs(self.parts or {}) do part.content:Hide() end
  self.parts = {}
  local width = self.width - SIDE - PAD * 2

  -- owners of one part: its title stands over the first that has rows
  local function add(label, desc, owners)
    local part
    for _, o in ipairs(owners) do
      if #o.rows > 0 then
        local schema = {}
        if not part then
          part = { label = label, specs = {}, width = width, content = CreateFrame("Frame", nil, f.scroll) }
          part.content:SetSize(width, 1)
          part.content:Hide()
          part.content.padWalk = true
          part.content.stacked = ns.Input:Layout() == "handheld"
          table.insert(self.parts, part)
          schema[1] = { section = label, desc = desc }
        end
        for _, row in ipairs(o.rows) do schema[#schema + 1] = row end
        table.insert(part.specs, { owner = o.owner, schema = schema })
      end
    end
  end

  local general = ns.Config.General
  general.db = ns.db.profile.general
  add("Screen", nil, { { owner = general, rows = shownRows(general, general.settings, {}) } })
  for _, p in ipairs(PARTS) do
    local owners = {}
    for _, id in ipairs(p) do
      local module = ns:IsModuleActive(id) and ns:GetModule(id)
      if module then owners[#owners + 1] = { owner = module, rows = shownRows(module, module.settings, {}) } end
    end
    add(p.label, nil, owners)
  end
  add("Modules", "The parts of Shards, on or off, with a gamepad and without. They change after a reload: Y.",
    { { owner = Modules, rows = moduleRows() } })
  add("Start over", "Each asks first.", { { owner = ns.Reset, rows = shownRows(ns.Reset, ns.Reset.settings, {}) } })
  self:FillTabs()
end

-- a section's pages, made the first time it is opened
function Quick:Build(part)
  if part.pages then return end
  part.pages = {}
  for _, spec in ipairs(part.specs) do
    local page = ns.ConfigPage:Build(spec.owner, spec.schema, part.content, part.width)
    page.onResize = function() self:Stack() end
    table.insert(part.pages, page)
  end
end

local function paintTab(b)
  local on = b.index == Quick.at
  b.bg:SetShown(on or b.over)
  ns.Widgets.Paint(b.bg, on and "raisedHover" or "settingsRowHover")
  b.bar:SetShown(on)
  b.label:SetTextColor(ns.Theme:Color(on and "text" or "textSecondary"))
end

-- the tabs on the left, between the LB and RB glyphs. LB / RB change them; the focus stays on the rows
function Quick:FillTabs()
  local side = self.frame.side
  for i = 1, math.max(#self.parts, #self.tabs) do
    local b = self.tabs[i]
    if not b then
      b = CreateFrame("Button", nil, side)
      b.index = i
      b:SetSize(SIDE - 20, TAB_H)
      b:SetPoint("TOPLEFT", 10, -(40 + (i - 1) * (TAB_H + 2)))
      b.bg = ns.Widgets.Tex(b, "BACKGROUND", "raisedHover")
      b.bg:SetAllPoints()
      b.bar = ns.Widgets.Tex(b, "ARTWORK", "focus")
      b.bar:SetPoint("TOPLEFT")
      b.bar:SetPoint("BOTTOMLEFT")
      b.bar:SetWidth(2)
      b.label = ns.Theme:CreateFontString(b, 13, "OVERLAY", nil, "medium")
      b.label:SetPoint("LEFT", 12, 0)
      b:SetScript("OnClick", function() self:Select(i) end)
      b:SetScript("OnEnter", function() b.over = true; paintTab(b) end)
      b:SetScript("OnLeave", function() b.over = nil; paintTab(b) end)
      self.tabs[i] = b
    end
    b:SetShown(i <= #self.parts)
    if i <= #self.parts then b.label:SetText(self.parts[i].label) end
  end
  side.rb:SetPoint("TOPLEFT", 12, -(40 + #self.parts * (TAB_H + 2) + 6))
end

function Quick:Select(i)
  self.at = i
  local part, scroll = self.parts[i], self.frame.scroll
  self:Build(part)
  for _, p in ipairs(self.parts) do p.content:SetShown(p == part) end
  for _, b in ipairs(self.tabs) do paintTab(b) end
  scroll:SetScrollChild(part.content)
  scroll:SetVerticalScroll(0)
  self.filling = true -- placed once, below
  for _, page in ipairs(part.pages) do page:Refresh() end
  self.filling = nil
  self:Stack()
  self.walk:Reset()
end

function Quick:Stack()
  if self.filling then return end
  local part = self.parts[self.at]
  local y = 0
  for _, page in ipairs(part.pages) do
    page.frame:ClearAllPoints()
    page.frame:SetPoint("TOPLEFT", part.content, "TOPLEFT", 0, -y)
    y = y + (page.height or 0) + ROW_GAP
  end
  part.content:SetHeight(math.max(1, y - ROW_GAP + 4))
  self.frame.scroll:UpdateThumb()
end

function Quick:Items()
  local out = {}
  local part = self.parts and self.parts[self.at]
  for _, page in ipairs(part and part.pages or {}) do
    for _, w in ipairs(page:PadRows()) do out[#out + 1] = w end
  end
  return out
end

function Quick:Create()
  local f = Kit:Window(nil, { title = "Shards settings", point = { "CENTER", 0, 18 } })
  self.frame, self.tabs = f, {}
  local root = CreateFrame("Frame", nil, f) -- ours to walk: Blizzard's navigation passes it over
  root:SetAllPoints()
  local side = CreateFrame("Frame", nil, root)
  side:SetPoint("TOPLEFT", 0, -Kit.TITLE_H)
  side:SetPoint("BOTTOMLEFT")
  side:SetWidth(SIDE)
  side.lb = ns.Pad:Glyph(side, "PADLSHOULDER")
  side.lb:SetPoint("TOPLEFT", 12, -12)
  side.rb = ns.Pad:Glyph(side, "PADRSHOULDER")
  f.side = side
  local pane = CreateFrame("Frame", nil, root)
  pane:SetPoint("TOPLEFT", SIDE, -Kit.TITLE_H)
  pane:SetPoint("BOTTOMRIGHT")
  pane.bg = ns.Widgets.Tex(pane, "BACKGROUND", "settingsContent")
  pane.bg:SetAllPoints()
  f.scroll = self:ScrollArea(pane)
  f.scroll:SetPoint("TOPLEFT", PAD, -14)
  f.scroll:SetPoint("BOTTOMRIGHT", -PAD, 12)
  self.walk = ns.Pad:Attach(f, {
    drive = "ours",
    ui = root,
    own = true,
    close = function(win) win:Hide() end,
    items = function() return self:Items() end,
    first = function()
      for _, w in ipairs(self:Items()) do if w:IsVisible() then return w end end
    end,
    tabs = function(step) self:Select((self.at - 1 + step) % #self.parts + 1) end,
    tabsLabel = "Section",
    actions = function()
      if ns.Reload:Count() > 0 then return { PAD4 = { "Reload UI", function() ns.Reload:Now() end } } end
    end,
    hints = function(cur) return cur and cur.padHints and cur:padHints() or nil end,
  })
end

function Quick:Open()
  if not ns.Input:IsPad() then return ns.Config:Open() end
  if not self.frame then self:Create() end
  local f = self.frame
  if f:IsShown() then return end
  local width, height = windowSize()
  if width ~= self.width then self.width, self.stale = width, true end -- the UI scale changed
  f:SetSize(width, height)
  if self.stale then self:Fill() end
  f:Show()
  self:Select(1)
end

function Quick:Toggle()
  if self.frame and self.frame:IsShown() then self.frame:Hide() else self:Open() end
end

-- (a module switched on or off changes no rows before the reload)
ns:RegisterCallback("PROFILE_CHANGED", Quick, function() Quick.stale = true end)
-- a value set after a question (the buff reminder setup)
ns:RegisterCallback("SETTING_CHANGED", Quick, function()
  if not (Quick.frame and Quick.frame:IsShown()) then return end
  for _, page in ipairs(Quick.parts[Quick.at].pages) do page:Soon() end
end)
