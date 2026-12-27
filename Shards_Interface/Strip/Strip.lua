local ns = Shards -- the core's namespace (this file is part of a load-on-demand pack)

-- Top strip (board "A · Top strip & minimap · scenarios"): a quiet strip at
-- the top centre.
--   at rest   the place name and the clock (no box), the XP hairline under it
--   menu      an icon per entry (character, spellbook... game menu) in a row
--             under the hairline: on hover (default), always, or off
--   hover     dark glass behind the clock
--   status    durability under 30%, latency over 250 ms: only when they
--             matter; waiting mail too when the minimap doesn't show it
--   talents   "2 talent points" right of the strip while you have points to
--             spend (click: Talents); Blizzard's own reminder is hidden
--   always    the place, the time and the hairline stay shown (combat too)
--   hairline  XP (rested part lighter), or the watched reputation at max
--             level; hover for numbers, click to switch
-- Blizzard's micro menu and XP bars are hidden by Action Bars while this
-- module is on; this replaces them.

local Theme = ns.Theme
local Plain = ns.Compat.Plain
local IsSecret = ns.Compat.IsSecret

local M = ns:NewModule("Strip", {
  settings = {
    { section = "Clock and place", pad = "follow" },
    { key = "clock24", type = "choice", label = "Clock", default = true,
      desc = "24-hour time, or 12-hour time with AM / PM. The minimap clock follows it too.",
      options = { { true, "24 h" }, { false, "12 h" } } },
    { key = "showZone", type = "toggle", label = "Zone name", default = true,
      desc = "The place you're in before the clock, tinted by how safe it is. Off: the minimap shows it instead." },

    { section = "XP bar", pad = "follow", toggle = "xpBar",
      desc = "A thin line under the clock. Hover it for the numbers, click it to switch between experience and reputation." },
    { key = "track", type = "choice", label = "Line shows", default = "auto",
      desc = "Auto: experience while you level, the reputation you watch at max level.",
      options = { { "auto", "Auto" }, { "xp", "Experience" }, { "rep", "Reputation" } } },

    { section = "Menu" },
    { key = "menu", type = "choice", label = "Menu row", default = "hover",
      desc = "An icon for each entry of the game menu, under the XP bar. Move it in Edit Mode.",
      options = { { "hover", "On hover" }, { "always", "Always" }, { "off", "Off" } } },
    { key = "oneWindow", pad = "follow", type = "toggle", label = "One window at a time", default = true,
      desc = "Opening a menu window (character, spellbook, talents, professions, Legacy, quest log, friends, guild, group finder, collections, Shards settings) closes the others, whether you open it from the menu, a key or a link, and takes their place. A vendor, trainer or mailbox stays open beside it, and so do the bags. Not in combat: there the windows share the screen." },
    { key = "rowBlizzard", pad = "follow", type = "toggle", label = "Blizzard's windows in the row", default = true, reload = true,
      desc = "Friends, guild, group finder, PvP, collections, journal, achievements and talents open in the window row along the top, beside a vendor or trainer, like the windows Shards draws, instead of Blizzard's own spots. They can't be dragged there." },

    { section = "Performance window", only = "desktop",
      desc = "A small window with frame rate, latency, memory and the heaviest addons. The menu row has a button for it too." },
    { key = "performance", type = "toggle", label = "Show the window", default = false,
      desc = "It stays open while you play, also after a reload, until you turn it off here, in the menu row or with its cross." },
    ns.Settings.WindowRow("performance"),

    { section = "Warnings", pad = "follow", desc = "Shown beside the clock, in red, only while they matter." },
    { key = "durability", type = "range", label = "Durability below", default = 30,
      desc = "Shows your most worn item's durability once it drops below this.",
      min = 0, max = 90, step = 5, unit = "%" },
    { key = "latency", type = "range", label = "Latency above", default = 250,
      desc = "Shows your latency once it rises above this.",
      min = 100, max = 1000, step = 50, unit = "ms" },
    { key = "talents", type = "toggle", label = "Unspent talent points", default = true,
      desc = "A small note right of the clock while you have talent points to spend; click it to open Talents. It replaces the game's own reminder." },

    { section = "Size", layout = "strip" },
    { key = "width", type = "range", label = "Width", preset = true,
      desc = "Width of the strip and its XP bar. The default comes from the layout preset.",
      min = 200, max = 600, step = 10, unit = "px" },
  },
  presets = {
    desktop = { width = 320 },
    handheld = { width = 240 },
  },
})

local MEDIA = [[Interface\AddOns\Shards\Media\Textures\]]
local H = 20

--------------------------------------------------------------------------
-- Menu groups: each opens a short list. Rows whose function this client
-- lacks are left out.
--------------------------------------------------------------------------

local function call(name, ...)
  local f = _G[name]
  if type(f) == "function" then f(...) return true end
end

-- Bags: Shards bags when they are on (Blizzard's ToggleAllBags from our code
-- writes its bag state tainted, read by the gamepad window manager when a
-- vendor closes: docs/GAMEPAD.md "Taint"); Blizzard's otherwise
local function toggleBags()
  local bags = ns:IsModuleActive("Bags") and ns:GetModule("Bags")
  if bags and bags.ToggleBags then bags:ToggleBags() return end
  call("ToggleAllBags")
end

-- Spellbook and Talents each open their own window: the classic ones first
-- (SpellBookFrame, TalentFrame); the combined Spellbook & Talents window
-- (PlayerSpellsFrame) only when this client has nothing else. Pressing the
-- game's PlayerSpells button opened the combined window on its last tab.
-- Only for clients without a Spellbook / Talents button to press: from our
-- code the window opens and closes tainted, and in combat its OnHide then
-- gets blocked showing / hiding the action buttons. So not in combat.
local function outOfCombat()
  if not InCombatLockdown() then return true end
  ns:Print("Can't open this from the menu in combat: use its key binding.")
end
local function openSpellbook()
  if not outOfCombat() then return end
  if call("ToggleSpellBook", BOOKTYPE_SPELL or "spell") then return end
  if PlayerSpellsUtil and PlayerSpellsUtil.ToggleSpellBookFrame then PlayerSpellsUtil.ToggleSpellBookFrame() end
end
-- the skills window: SkillFrame on classic-style clients, SkillsFrame where
-- the character window has side tabs
local function skillsFrameName()
  if _G.SkillFrame then return "SkillFrame" end
  if _G.SkillsFrame then return "SkillsFrame" end
end
local function openTalents()
  if not outOfCombat() then return end
  if call("ToggleTalentFrame") then return end
  if PlayerSpellsUtil and PlayerSpellsUtil.ToggleClassTalentFrame then PlayerSpellsUtil.ToggleClassTalentFrame() end
end

-- one icon per entry: label, key binding, action, the function it needs
-- (left out when this client lacks it), icon. A small gap between groups.
local GROUPS = {
  {
    { "Character", "TOGGLECHARACTER0", function() call("ToggleCharacter", "PaperDollFrame") end, "ToggleCharacter", "mi-character" },
    { "Spellbook", "TOGGLESPELLBOOK", function() openSpellbook() end, nil, "mi-spellbook" },
    { "Talents", "TOGGLETALENTS", function() openTalents() end, nil, "mi-talents" },
    { "Reputation", "TOGGLECHARACTER2", function() call("ToggleCharacter", "ReputationFrame") end, "ToggleCharacter", "mi-reputation" },
  },
  {
    { "Quest log", "TOGGLEQUESTLOG", function() call("ToggleQuestLog") end, "ToggleQuestLog", "mi-quest" },
    { "Bags", "OPENALLBAGS", function() toggleBags() end, "ToggleAllBags", "mi-bags" },
  },
  {
    { "Friends", "TOGGLESOCIAL", function() call("ToggleFriendsFrame", 1) end, "ToggleFriendsFrame", "mi-social" },
    { "Guild", "TOGGLEGUILDTAB", function() if not call("ToggleGuildFrame") then call("ToggleFriendsFrame", 3) end end, nil, "mi-guild" },
    { "Group finder", "TOGGLELFGPARENT", function()
      if not call("ToggleLFGParentFrame") then call("PVEFrame_ToggleFrame") end
    end, nil, "mi-lfg" },
  },
  {
    { "Performance", nil, function() M:TogglePerformance() end, nil, "mi-performance" },
    { "Shards settings", nil, function() ns.Config:Toggle() end, nil, "mi-settings" },
  },
}

local bindingText -- defined below; used by the menu entries

-- The game's own menu buttons, in its order, with our icon for each. The
-- strip mirrors whichever of them this client has (clicking ours presses
-- theirs, so it opens exactly what the original menu would). No world map:
-- the quest log entry opens the same window.
local MICRO = {
  { "CharacterMicroButton", "mi-character" },
  { "ProfessionMicroButton", "mi-professions" },
  { "SpellbookMicroButton", "mi-spellbook" },
  { "PlayerSpellsMicroButton", "mi-spellbook" },
  { "TalentMicroButton", "mi-talents" },
  { "AchievementMicroButton", "mi-achievement" },
  { "LegacyMicroButton", "mi-achievement" },
  { "QuestLogMicroButton", "mi-quest" },
  { "SocialsMicroButton", "mi-social" },
  { "GuildMicroButton", "mi-guild" },
  { "LFDMicroButton", "mi-lfg" },
  { "LFGMicroButton", "mi-lfg" },
  { "PVPMicroButton", "mi-pvp" },
  { "CollectionsMicroButton", "mi-collections" },
  { "StoreMicroButton", "mi-store" },
  { "HelpMicroButton", "mi-help" },
  { "MainMenuMicroButton", "mi-menu" },
}

-- the name in the game's tooltip, without its key binding
local function microLabel(btn, fallback)
  local text = btn.tooltipText or fallback or btn:GetName()
  return (text:gsub("%s*|c%x%x%x%x%x%x%x%x%(.-%)|r", ""):gsub("%s*%(.-%)$", ""))
end

-- every entry for the row: the game's buttons, then Shards' own extras
function M:MenuEntries()
  local list, seen = {}, {}
  -- this client keeps old buttons beside their replacements (Talents next to
  -- Spellbook & Talents): one entry per name, the one Blizzard shows first
  local byLabel = {}
  for _, m in ipairs(MICRO) do
    local btn = _G[m[1]]
    if btn and btn.Click then
      local label = microLabel(btn):lower()
      local had = byLabel[label]
      if not had or (not had:IsShown() and btn:IsShown()) then byLabel[label] = btn end
    end
  end
  local keep = {}
  for _, btn in pairs(byLabel) do keep[btn] = true end
  -- PlayerSpells covers talents, so the separate Talents button is a
  -- leftover. It covers the spellbook only where its name says so
  -- ("Spellbook & Talents"); on _forever_ it is "Talents" alone and the
  -- Spellbook button is the real one. An empty tooltip (too early) keeps it.
  local ps = _G.PlayerSpellsMicroButton
  local psText = ps and ps.tooltipText
  local psSpells = psText and not IsSecret(psText) and psText:lower():find("spell") and true or false
  if ps and keep[ps] then
    if _G.TalentMicroButton then keep[_G.TalentMicroButton] = nil end
    if psSpells and _G.SpellbookMicroButton then keep[_G.SpellbookMicroButton] = nil end
  end
  -- Legacy covers achievements on this client: keep Legacy only
  if _G.LegacyMicroButton and keep[_G.LegacyMicroButton] and _G.AchievementMicroButton then
    keep[_G.AchievementMicroButton] = nil
  end
  for _, m in ipairs(MICRO) do
    local btn = _G[m[1]]
    if btn and keep[btn] and not seen[btn] then
      seen[btn] = true
      -- PlayerSpells standing for Talents alone opens the combined window on
      -- its last tab: press the game's Talents button instead (talents tab
      -- only). Spellbook and Talents buttons open their own tab when pressed.
      local target = btn
      if btn == ps and not psSpells then target = _G.TalentMicroButton end
      table.insert(list, {
        -- pressed from a secure button: a click from our code would open
        -- the game menu (and other panels) tainted, and their buttons'
        -- protected actions (Log Out, Options...) would then be blocked.
        -- The spellbook too: closing it in combat from our code made its
        -- OnHide (MultiActionBar_HideAllGrids) show / hide action buttons
        -- tainted, blocked on every bar.
        click = target,
        icon = (btn == ps and not psSpells) and "mi-talents" or m[2], button = btn,
        label = function() return microLabel(btn) end,
        key = function()
          local t = btn.tooltipText
          return t and t:match("%((.-)%)") or nil
        end,
        -- only when there is no button to press (PlayerSpells as Talents
        -- on a client without a Talents button)
        run = function() openTalents() end,
        enabled = function() return not btn.IsEnabled or btn:IsEnabled() end,
      })
    end
  end
  -- no micro buttons at all (another addon took them): the fixed list
  if #list == 0 then
    for _, group in ipairs(GROUPS) do
      for _, item in ipairs(group) do
        if (not item[4] or type(_G[item[4]]) == "function") and (not item[6] or _G[item[6]]) then
          table.insert(list, { icon = item[5], label = function() return item[1] end,
            key = function() return item[2] and bindingText(item[2]) or nil end, run = item[3],
            active = item[5] == "mi-performance" and function() return self.db.performance end or nil })
        end
      end
    end
    return list
  end
  -- extras the original menu doesn't have
  -- Spellbook: always one entry (our own call when no button opens it),
  -- before Talents
  local hasBook = psSpells
  for _, e in ipairs(list) do if e.button == _G.SpellbookMicroButton then hasBook = true end end
  if not hasBook and (type(_G.ToggleSpellBook) == "function" or _G.PlayerSpellsUtil) then
    local at = #list + 1
    for i, e in ipairs(list) do
      if e.button == ps or e.button == _G.TalentMicroButton then at = i break end
    end
    table.insert(list, at, { icon = "mi-spellbook", label = function() return SPELLBOOK or "Spellbook" end,
      key = function() return bindingText("TOGGLESPELLBOOK") end,
      run = openSpellbook })
  end
  if not _G.SocialsMicroButton then
    table.insert(list, { icon = "mi-social", label = function() return "Friends" end,
      key = function() return bindingText("TOGGLESOCIAL") end, run = function() call("ToggleFriendsFrame", 1) end })
  end
  table.insert(list, { icon = "mi-bags", label = function() return "Bags" end,
    key = function() return bindingText("OPENALLBAGS") end, run = function() toggleBags() end })
  table.insert(list, { icon = "mi-performance", label = function() return "Performance" end,
    run = function() self:TogglePerformance() end, active = function() return self.db.performance end })
  table.insert(list, { icon = "mi-settings", label = function() return "Shards settings" end,
    run = function() ns.Config:Toggle() end })
  return list
end

-- /shards menu: what this client offers for the menu (to check the
-- Spellbook / Talents routing and the micro buttons)
function M:Report()
  local function has(name) return type(_G[name]) == "function" and "yes" or "no" end
  ns:Print(("ToggleSpellBook=%s ToggleTalentFrame=%s PlayerSpellsUtil=%s"):format(has("ToggleSpellBook"),
    has("ToggleTalentFrame"), PlayerSpellsUtil and "yes" or "no"))
  ns:Print(("SpellBookFrame=%s TalentFrame=%s PlayerSpellsFrame=%s skills=%s"):format(
    tostring(_G.SpellBookFrame ~= nil), tostring(_G.TalentFrame ~= nil), tostring(_G.PlayerSpellsFrame ~= nil),
    tostring(skillsFrameName())))
  for _, m in ipairs(MICRO) do
    local btn = _G[m[1]]
    if btn then
      local t = btn.tooltipText
      ns:Print(("%s shown=%s \"%s\""):format(m[1], tostring(btn:IsShown()), (t and not IsSecret(t)) and t or "?"))
    end
  end
  for i, e in ipairs(self:MenuEntries()) do ns:Print(i .. ". " .. e.label()) end
end

function bindingText(command)
  if not command or not GetBindingKey then return "" end
  local key = GetBindingKey(command)
  if not key then return "" end
  return GetBindingText and GetBindingText(key, "KEY_", true) or key
end

--------------------------------------------------------------------------
-- Building
--------------------------------------------------------------------------

-- The game menu's button does nothing unless the mouse is over it
-- (MainMenuMicroButtonMixin:OnClick), and it sits unseen elsewhere: it is laid
-- over ours for the length of the click, then goes back.
local function bringUnderMouse(b, target)
  local points
  b:SetScript("PreClick", function()
    if InCombatLockdown() and target:IsProtected() then return end
    points = {}
    for i = 1, target:GetNumPoints() do points[i] = { target:GetPoint(i) } end
    target:ClearAllPoints()
    target:SetAllPoints(b)
    target:GetRect() -- the new place counts at once
  end)
  b:SetScript("PostClick", function()
    if not points then return end
    target:ClearAllPoints()
    for _, p in ipairs(points) do target:SetPoint(unpack(p, 1, 5)) end
    points = nil
  end)
end

local function iconButton(parent, icon, template)
  local b = CreateFrame("Button", nil, parent, template)
  b:SetSize(20, 20)
  b.icon = b:CreateTexture(nil, "ARTWORK")
  b.icon:SetTexture(MEDIA .. "Chat\\" .. icon)
  b.icon:SetSize(13, 13)
  b.icon:SetPoint("CENTER")
  b.icon:SetVertexColor(Theme:Color("textSecondary"))
  return b
end

function M:CreateStrip()
  local f = CreateFrame("Frame", nil, UIParent)
  f:SetSize(self:Width(), H)
  f:SetFrameStrata("MEDIUM")
  self.frame = f
  ns.Movers:Register(f, "strip", "Top strip", { "TOP", "TOP", 0, 0 })

  -- glass: only while you point at it
  f.glass = f:CreateTexture(nil, "BACKGROUND")
  f.glass:SetAllPoints()
  f.glass:SetColorTexture(Theme:Color("chatPanel"))
  f.glass:SetAlpha(0)

  f.clock = Theme:CreateFontString(f, 11)
  f.clock:SetPoint("CENTER")
  f.status = Theme:CreateFontString(f, 10)
  f.status:SetPoint("LEFT", f.clock, "RIGHT", 8, 0)

  self:CreateMenu()

  -- a hit area a bit wider and taller than the strip, for hovering
  f.hit = CreateFrame("Frame", nil, f)
  f.hit:SetPoint("TOPLEFT", -40, 0)
  f.hit:SetPoint("BOTTOMRIGHT", 40, -8)
  f.hit:SetFrameLevel(f:GetFrameLevel())

  self:CreateBar()
  f:SetScript("OnUpdate", function(_, elapsed) self:Tick(elapsed) end)
end

-- the menu: its own piece (Edit Mode "Menu"), under the hairline by default.
-- Every entry of the game's menu as an icon; it shows while you point at
-- the menu itself. Hover an icon: the name and key binding.
function M:CreateMenu()
  local f = self.frame
  f.row = CreateFrame("Frame", nil, UIParent)
  f.row:SetFrameStrata("MEDIUM")
  -- a soft, see-through backing so the icons read over any scenery
  f.row.bg = f.row:CreateTexture(nil, "BACKGROUND")
  f.row.bg:SetPoint("TOPLEFT", -6, 4)
  f.row.bg:SetPoint("BOTTOMRIGHT", 6, -4)
  local pr, pg, pb = Theme:Color("chatPanel")
  f.row.bg:SetColorTexture(pr, pg, pb, 0.55)
  f.groups = {}
  local x = 0
  for _, e in ipairs(self:MenuEntries()) do
    local b = iconButton(f.row, e.icon, e.click and "SecureActionButtonTemplate" or nil)
    b:SetSize(26, 26)
    b.icon:SetSize(17, 17)
    b:SetPoint("LEFT", f.row, "LEFT", x, 0)
    x = x + 28
    b.entry = e
    if e.click then
      -- the template's own OnClick presses the game's button (secure, so
      -- what it opens stays untainted); it acts on the press matching
      -- "ActionButtonUseKeyDown", so both are registered
      local target = e.click
      if target == _G.MainMenuMicroButton then bringUnderMouse(b, target) end
      ns:RunAfterCombat(function()
        b:RegisterForClicks("LeftButtonUp", "LeftButtonDown")
        b:SetAttribute("type", "click")
        b:SetAttribute("clickbutton", target)
      end)
    else
      b:SetScript("OnClick", function()
        if e.enabled and not e.enabled() then return end
        ns:SafeCall("Strip:menu", e.run)
      end)
    end
    b:SetScript("OnEnter", function()
      b.icon:SetVertexColor(Theme:Color("text"))
      local key = e.key and e.key()
      ns.Hint:Show(b, e.label(), (key and key ~= "") and key or (e.enabled and not e.enabled() and "Not available yet") or nil)
    end)
    b:SetScript("OnLeave", function()
      self:PaintEntry(b)
      ns.Hint:Hide(b)
    end)
    self:PaintEntry(b)
    table.insert(f.groups, b)
  end
  f.row:SetSize(math.max(1, x - 2), 26)
  f.row:SetAlpha(0)
  -- own Edit Mode handle; default: just under the strip's hairline
  ns.Movers:Register(f.row, "menu", "Menu", { "TOP", "TOP", 0, -36 })
  f.row:SetScript("OnUpdate", function(_, elapsed) self:MenuTick(elapsed) end)
end

-- an icon at rest: grey, white while what it switches is on (the performance window)
function M:PaintEntry(b)
  local e = b.entry
  b.icon:SetVertexColor(Theme:Color((e.active and e.active()) and "text" or "textSecondary"))
end

-- the menu shows while the mouse is on it (a little margin around), or all
-- the time ("always", or while the onboarding points at it: menuShown); when it fades out, a tooltip of one of its icons goes
-- too. "off": the row is hidden (ApplyMenu), so this doesn't run.
function M:MenuTick(elapsed)
  local row = self.frame.row
  local hover = row:IsMouseOver(6, -6, -8, 8)
  local a = row:GetAlpha()
  local want = (hover or self.menuShown or self.db.menu == "always") and 1 or 0
  if a ~= want then
    a = want > a and math.min(1, a + elapsed * 8) or math.max(0, a - elapsed * 4)
    row:SetAlpha(a)
  end
  if want == 1 then
    for _, b in ipairs(self.frame.groups) do
      local e = b.entry
      b:SetAlpha((e and e.enabled and not e.enabled()) and 0.35 or 1)
    end
  elseif ns.Hint.owner and ns.Hint.owner:GetParent() == row then
    ns.Hint:Hide()
  end
end

function M:Width()
  return (self.db and self.db.width) or 320
end

--------------------------------------------------------------------------
-- The hairline: XP, or reputation
--------------------------------------------------------------------------

function M:CreateBar()
  local bar = CreateFrame("Button", nil, UIParent)
  bar:SetSize(self:Width(), 4)
  bar:SetFrameStrata("MEDIUM")
  bar.bg = bar:CreateTexture(nil, "BACKGROUND")
  bar.bg:SetAllPoints()
  bar.bg:SetColorTexture(1, 1, 1, 0.12)
  bar.fill = bar:CreateTexture(nil, "ARTWORK")
  bar.fill:SetPoint("TOPLEFT")
  bar.fill:SetPoint("BOTTOMLEFT")
  bar.rest = bar:CreateTexture(nil, "ARTWORK")
  bar.rest:SetPoint("TOPLEFT", bar.fill, "TOPRIGHT")
  bar.rest:SetPoint("BOTTOMLEFT", bar.fill, "BOTTOMRIGHT")
  -- an easier target to hover than 2 px
  bar.hit = CreateFrame("Button", nil, bar)
  bar.hit:SetPoint("TOPLEFT", 0, 4)
  bar.hit:SetPoint("BOTTOMRIGHT", 0, -6)
  bar.hit:SetScript("OnEnter", function() self:ShowBarHint() end)
  bar.hit:SetScript("OnLeave", function() if self.xpTip then self.xpTip:Hide() end end)
  bar.hit:SetScript("OnClick", function()
    local showing = self:Showing()
    self.db.track = showing == "xp" and "rep" or "xp"
    self:UpdateBar()
    self:ShowBarHint()
  end)
  -- "+1,240" under the line for a moment
  bar.float = Theme:CreateFontString(bar, 11)
  bar.float:SetPoint("LEFT", bar, "RIGHT", 8, 0) -- beside the line (the menu row is under it)
  bar.float:SetTextColor(Theme:Color("ctDamage"))
  bar.float:SetAlpha(0)
  -- under the strip
  bar:SetPoint("TOP", self.frame, "BOTTOM", 0, 0)
  self.bar = bar
end

local function maxLevel()
  local max = (GetMaxLevelForPlayerExpansion and GetMaxLevelForPlayerExpansion())
    or (GetMaxPlayerLevel and GetMaxPlayerLevel()) or MAX_PLAYER_LEVEL or 60
  return (Plain(UnitLevel("player")) or 0) >= max or (IsXPUserDisabled and IsXPUserDisabled())
end

local function watchedFaction()
  local d = C_Reputation.GetWatchedFactionData()
  if d and d.name then
    return d.name, d.reaction, d.currentReactionThreshold, d.nextReactionThreshold, d.currentStanding
  end
end

function M:Showing()
  local t = self.db.track
  if t == "xp" and not maxLevel() then return "xp" end
  if t == "rep" and watchedFaction() then return "rep" end
  if maxLevel() then return watchedFaction() and "rep" or nil end
  return "xp"
end

function M:UpdateBar()
  local bar = self.bar
  if not bar then return end
  local w = bar:GetWidth()
  local showing = self.db.xpBar ~= false and self:Showing()
  if not showing then
    bar:Hide()
    if self.xpTip then self.xpTip:Hide() end
    return
  end
  bar:Show()
  if showing == "xp" then
    local cur, max = Plain(UnitXP("player")) or 0, Plain(UnitXPMax("player")) or 1
    local rested = Plain(GetXPExhaustion and GetXPExhaustion()) or 0
    local frac = max > 0 and cur / max or 0
    bar.fill:SetWidth(math.max(0.01, w * frac))
    bar.fill:SetColorTexture(Theme:Color("plateCast"))
    local r, g, b = Theme:Color("plateCast")
    bar.rest:SetColorTexture(r, g, b, 0.4)
    bar.rest:SetWidth(math.max(0.01, math.min(w * (1 - frac), w * rested / math.max(1, max))))
    bar.rest:SetShown(rested > 0)
  else
    local _, standing, min, max, value = watchedFaction()
    local span = (max or 1) - (min or 0)
    local frac = span > 0 and ((value or 0) - (min or 0)) / span or 1
    bar.fill:SetWidth(math.max(0.01, w * math.max(0, math.min(1, frac))))
    local c = FACTION_BAR_COLORS and FACTION_BAR_COLORS[standing or 4]
    if c then bar.fill:SetColorTexture(c.r, c.g, c.b) else bar.fill:SetColorTexture(Theme:Color("friendly")) end
    bar.rest:Hide()
  end
end

local function commas(n)
  local s = tostring(math.floor(n + 0.5))
  return (s:reverse():gsub("(%d%d%d)", "%1,"):reverse():gsub("^,", ""))
end

-- the details panel under the line: a title, a small progress bar, then
-- label / value rows with room between them
local TIP_W, TIP_PAD, TIP_ROW = 270, 14, 20

function M:CreateXPTip()
  local t = CreateFrame("Frame", nil, UIParent, "BackdropTemplate")
  t:SetFrameStrata("TOOLTIP")
  t:SetClampedToScreen(true)
  t:EnableMouse(false)
  Theme:ApplyBackdrop(t, "panel")
  Theme:CreateShadow(t, 2)
  t.title = Theme:CreateFontString(t, 14)
  t.title:SetPoint("TOPLEFT", TIP_PAD, -TIP_PAD)
  t.sub = Theme:CreateFontString(t, 12)
  t.sub:SetPoint("TOPRIGHT", -TIP_PAD, -TIP_PAD - 1)
  t.sub:SetTextColor(Theme:Color("textSecondary"))
  -- progress: filled part, rested part
  t.track = t:CreateTexture(nil, "ARTWORK")
  t.track:SetPoint("TOPLEFT", TIP_PAD, -TIP_PAD - 24)
  t.track:SetPoint("TOPRIGHT", -TIP_PAD, -TIP_PAD - 24)
  t.track:SetHeight(4)
  t.track:SetColorTexture(1, 1, 1, 0.1)
  t.fill = t:CreateTexture(nil, "OVERLAY")
  t.fill:SetPoint("TOPLEFT", t.track, "TOPLEFT")
  t.fill:SetHeight(4)
  t.rest = t:CreateTexture(nil, "OVERLAY")
  t.rest:SetPoint("TOPLEFT", t.fill, "TOPRIGHT")
  t.rest:SetHeight(4)
  t.rows = {}
  t.foot = Theme:CreateFontString(t, 11)
  t.foot:SetTextColor(Theme:Color("textMuted"))
  t:Hide()
  self.xpTip = t
  return t
end

function M:FillXPTip(title, sub, frac, restFrac, color, rows, foot)
  local t = self.xpTip or self:CreateXPTip()
  t:SetWidth(TIP_W)
  t.title:SetText(title)
  t.sub:SetText(sub or "")
  local w = TIP_W - TIP_PAD * 2
  t.fill:SetWidth(math.max(0.01, w * math.max(0, math.min(1, frac or 0))))
  t.fill:SetColorTexture(color[1], color[2], color[3])
  t.rest:SetWidth(math.max(0.01, math.min(w * (1 - (frac or 0)), w * (restFrac or 0))))
  t.rest:SetColorTexture(color[1], color[2], color[3], 0.4)
  t.rest:SetShown((restFrac or 0) > 0)
  local y = TIP_PAD + 24 + 4 + 12
  for i, r in ipairs(rows) do
    local row = t.rows[i]
    if not row then
      row = { left = Theme:CreateFontString(t, 12), right = Theme:CreateFontString(t, 12) }
      row.left:SetTextColor(Theme:Color("textSecondary"))
      t.rows[i] = row
    end
    row.left:ClearAllPoints()
    row.left:SetPoint("TOPLEFT", TIP_PAD, -y)
    row.right:ClearAllPoints()
    row.right:SetPoint("TOPRIGHT", -TIP_PAD, -y)
    row.left:SetText(r[1])
    row.right:SetText(r[2])
    if r[3] then row.right:SetTextColor(r[3][1], r[3][2], r[3][3]) else row.right:SetTextColor(Theme:Color("text")) end
    row.left:Show(); row.right:Show()
    y = y + TIP_ROW
  end
  for i = #rows + 1, #t.rows do t.rows[i].left:Hide(); t.rows[i].right:Hide() end
  if foot then
    t.foot:ClearAllPoints()
    t.foot:SetPoint("TOPLEFT", TIP_PAD, -(y + 6))
    t.foot:SetText(foot)
    t.foot:Show()
    y = y + 6 + 14
  else
    t.foot:Hide()
  end
  t:SetHeight(y + TIP_PAD - 4)
  t:ClearAllPoints()
  t:SetPoint("TOP", self.bar, "BOTTOM", 0, -10)
  t:Show()
end

function M:ShowBarHint()
  local showing = self:Showing()
  if showing == "xp" then
    local cur, max = Plain(UnitXP("player")) or 0, Plain(UnitXPMax("player")) or 1
    local rested = Plain(GetXPExhaustion and GetXPExhaustion()) or 0
    local level = Plain(UnitLevel("player")) or "?"
    local rows = {
      { "Experience", commas(cur) .. " / " .. commas(max) },
      { "To level " .. (type(level) == "number" and (level + 1) or ""), commas(max - cur) },
    }
    if rested > 0 then
      local r, g, b = Theme:Color("plateCast")
      table.insert(rows, { "Rested", commas(rested) .. "  (+" .. math.floor(rested / max * 100 + 0.5) .. "%)", { r, g, b } })
    end
    local gained = self.sessionXP or 0
    if gained > 0 then
      local hours = math.max(1 / 60, (GetTime() - (self.sessionStart or GetTime())) / 3600)
      table.insert(rows, { "This session", "+" .. commas(gained) })
      table.insert(rows, { "Per hour", commas(gained / hours) })
    end
    local r, g, b = Theme:Color("plateCast")
    self:FillXPTip("Level " .. level, math.floor(cur / max * 100) .. "%", cur / max, rested / max,
      { r, g, b }, rows, "Click: show reputation")
  elseif showing == "rep" then
    local name, standing, min, max, value = watchedFaction()
    local label = _G["FACTION_STANDING_LABEL" .. (standing or 4)] or ""
    local span = (max or 0) - (min or 0)
    local into = (value or 0) - (min or 0)
    local c = FACTION_BAR_COLORS and FACTION_BAR_COLORS[standing or 4]
    local color = c and { c.r, c.g, c.b } or { Theme:Color("friendly") }
    self:FillXPTip(name or "Reputation", label, span > 0 and into / span or 1, 0, color, {
      { "Standing", label, color },
      { "Progress", commas(into) .. " / " .. commas(span) },
      { "To next", commas(math.max(0, span - into)) },
    }, not maxLevel() and "Click: show experience" or nil)
  end
end

function M:OnXP()
  local cur = Plain(UnitXP("player"))
  if not cur then return end
  local before = self.lastXP
  self.lastXP = cur
  if before and cur > before then
    local gain = cur - before
    self.sessionXP = (self.sessionXP or 0) + gain
    local fl = self.bar.float
    fl:SetText("+" .. commas(gain))
    fl.born = GetTime()
    fl:SetAlpha(1)
  end
  self:UpdateBar()
end

--------------------------------------------------------------------------
-- Status: mail, durability, latency (only when they matter)
--------------------------------------------------------------------------

-- mail waiting, here only when the minimap doesn't show it (Minimap module
-- off, or its mail icon turned off)
function M:ShowsMail()
  return not ns:IsModuleActive("Minimap") or not ns.Database:ModuleSetting("Minimap", "showMail", true)
end

function M:Durability()
  local low
  for slot = 1, 18 do
    local cur, max = GetInventoryItemDurability(slot)
    cur, max = Plain(cur), Plain(max)
    if cur and max and max > 0 then
      local p = cur / max * 100
      if not low or p < low then low = p end
    end
  end
  return low
end

function M:UpdateStatus()
  local f = self.frame
  local bits = {}
  if self:ShowsMail() and HasNewMail and HasNewMail() then
    table.insert(bits, Theme:Escape("warning") .. "Mail|r")
  end
  local dur = self:Durability()
  if dur and dur < (self.db.durability or 30) then
    table.insert(bits, Theme:Escape("danger") .. math.floor(dur) .. "%|r")
  end
  local _, _, home, world = GetNetStats()
  local ms = math.max(Plain(home) or 0, Plain(world) or 0)
  if ms > (self.db.latency or 250) then
    table.insert(bits, Theme:Escape("danger") .. ms .. " ms|r")
  end
  f.status:SetText(table.concat(bits, "  "))
end

--------------------------------------------------------------------------
-- Unspent talent points: our note instead of Blizzard's reminder
--------------------------------------------------------------------------

-- are there talent points to spend? (the client doesn't say how many)
local function unspentTalents()
  local ok, has = pcall(C_ClassTalents.HasUnspentTalentPoints)
  return ok and Plain(has) and true or false
end

-- the game's reminder texts (strings this client has)
local TALENT_ALERTS = { "TALENT_MICRO_BUTTON_UNSPENT_TALENTS", "TALENT_MICRO_BUTTON_UNSPENT_PVP_TALENT_SLOT",
  "TALENT_MICRO_BUTTON_NO_SPEC" }
local function isTalentAlert(text)
  if type(text) ~= "string" or IsSecret(text) then return false end
  for _, name in ipairs(TALENT_ALERTS) do
    if _G[name] and text == _G[name] then return true end
  end
  return text:lower():find("unspent talent") ~= nil
end

-- Blizzard's "You have unspent talent points" bubble: its own frame on
-- classic-style clients (parented to UIParent, so hiding the micro menu
-- leaves it up), a HelpTip on newer ones. Hidden whenever it shows while the
-- note is on; Strip off (needs /reload) leaves it alone.
function M:HideTalentAlerts()
  local function on() return self.enabled and self.db.talents ~= false end
  for _, name in ipairs({ "TalentMicroButtonAlert", "PlayerSpellsMicroButtonAlert" }) do
    local alert = _G[name]
    if alert and alert.HookScript then
      alert:HookScript("OnShow", function(a) if on() then a:Hide() end end)
      if on() then alert:Hide() end
    end
  end
  if HelpTip and HelpTip.Show and HelpTip.Hide then
    hooksecurefunc(HelpTip, "Show", function(_, parent, info)
      if on() and info and isTalentAlert(info.text) then
        ns:SafeCall("Strip:talentTip", HelpTip.Hide, HelpTip, parent, info.text)
      end
    end)
  end
end

function M:CreateTalentNote()
  local f = self.frame
  -- the Talents entry of the menu: pressed from a secure button like the
  -- menu's own icon (opening it from our code taints the window)
  local entry
  for _, e in ipairs(self:MenuEntries()) do
    if e.icon == "mi-talents" then entry = e break end
  end
  local n = CreateFrame("Button", nil, f, (entry and entry.click) and "SecureActionButtonTemplate" or nil)
  n:SetHeight(H)
  n:SetPoint("LEFT", f, "RIGHT", 6, 0)
  n.bg = n:CreateTexture(nil, "BACKGROUND")
  n.bg:SetAllPoints()
  n.bg:SetColorTexture(Theme:Color("chatPanel"))
  n.bg:SetAlpha(0)
  n.icon = n:CreateTexture(nil, "ARTWORK")
  n.icon:SetTexture(MEDIA .. "Chat\\mi-talents")
  n.icon:SetSize(12, 12)
  n.icon:SetPoint("LEFT", 6, 0)
  n.icon:SetVertexColor(Theme:Color("warning"))
  n.text = Theme:CreateFontString(n, 10)
  n.text:SetPoint("LEFT", n.icon, "RIGHT", 4, 0)
  n.text:SetTextColor(Theme:Color("warning"))
  if entry and entry.click then
    ns:RunAfterCombat(function()
      n:RegisterForClicks("LeftButtonUp", "LeftButtonDown")
      n:SetAttribute("type", "click")
      n:SetAttribute("clickbutton", entry.click)
    end)
  else
    n:SetScript("OnClick", function() ns:SafeCall("Strip:talents", openTalents) end)
  end
  n:SetScript("OnEnter", function()
    n.bg:SetAlpha(0.75)
    ns.Hint:Show(n, "Talents", "Click to spend your points")
  end)
  n:SetScript("OnLeave", function()
    n.bg:SetAlpha(0)
    ns.Hint:Hide(n)
  end)
  n:Hide()
  f.talents = n
end

function M:UpdateTalents()
  local n = self.frame and self.frame.talents
  if not n then return end
  local show = self.db.talents ~= false and unspentTalents()
  if show then n.text:SetText("Talent points") end
  -- a secure button: sized, shown or hidden out of combat only (points can't
  -- be spent in combat anyway)
  ns:RunAfterCombat(function()
    if show then n:SetWidth(6 + 12 + 4 + n.text:GetStringWidth() + 8) end
    n:SetShown(show)
  end)
end

--------------------------------------------------------------------------
-- States: rest, hover, combat, boss, level up
--------------------------------------------------------------------------

-- "14:05", or "2:05 PM"
function M.ClockText(h24)
  if h24 then return date("%H:%M") end
  return (tonumber(date("%I")) or 12) .. date(":%M %p")
end

local function toward(a, want, rate)
  if a == want then return a end
  return want > a and math.min(want, a + rate) or math.max(want, a - rate)
end

function M:Tick(elapsed)
  local f = self.frame
  -- the clock once a second
  self.clockAt = (self.clockAt or 0) - elapsed
  if self.clockAt <= 0 then
    self.clockAt = 1
    local time = M.ClockText(self.db.clock24 ~= false)
    local zone = self.db.showZone ~= false and self.zoneText
    f.clock:SetText(zone and (zone .. "  " .. Theme:Escape("textMuted") .. "·|r  " .. time) or time)
  end
  if self.levelText and GetTime() < self.levelUntil then
    f.clock:SetText(self.levelText)
  elseif self.levelText then
    self.levelText = nil
    f.clock:SetTextColor(Theme:Color("text"))
  end

  local hover = f.hit:IsMouseOver()
  -- the place and the time are always shown; only the menu waits for hover
  if f:GetAlpha() < 1 then f:SetAlpha(1) end
  f.glass:SetAlpha(toward(f.glass:GetAlpha(), hover and 0.75 or 0, elapsed * 6))
  -- hairline: always under the place and time
  local bar = self.bar
  if bar then
    if bar:GetAlpha() < 1 then bar:SetAlpha(1) end
    local fl = bar.float
    if fl.born then
      local age = GetTime() - fl.born
      if age > 1.6 then fl:SetAlpha(0); fl.born = nil elseif age > 1 then fl:SetAlpha(1 - (age - 1) / 0.6) end
    end
  end
end

-- the place you're in, tinted by how safe it is (green safe, clay
-- contested, red hostile); shown before the clock
local ZONE_COLOR = {
  sanctuary = "plateFriendlyName", friendly = "plateFriendlyName",
  contested = "plateHostileName", hostile = "danger", combat = "danger", arena = "danger",
}

function M:UpdateZone()
  local text = (GetMinimapZoneText and GetMinimapZoneText()) or (GetZoneText and GetZoneText())
  if not text or text == "" or IsSecret(text) then self.zoneText = nil return end
  local pvp = Plain((C_PvP.GetZonePVPInfo()))
  self.zoneText = Theme:Escape(ZONE_COLOR[pvp or ""] or "textSecondary") .. text .. "|r"
  self.clockAt = 0 -- redraw now
end

function M:OnLevelUp(level)
  self.levelText = "Level " .. (Plain(level) or Plain(UnitLevel("player")) or "")
  self.levelUntil = GetTime() + 3
  self.frame.clock:SetText(self.levelText)
  self.frame.clock:SetTextColor(Theme:Color("ctCrit"))
  self.lastXP = 0
  self:UpdateBar()
end

--------------------------------------------------------------------------
-- Enable, settings
--------------------------------------------------------------------------

function M:OnEnable()
  self:CreateStrip()
  self.sessionStart = GetTime()
  self.lastXP = Plain(UnitXP("player"))
  self:UpdateBar()
  self:UpdateStatus()
  self:UpdateZone()
  self:CreateTalentNote()
  self:UpdateTalents()
  ns:SafeCall("Strip:talentAlerts", self.HideTalentAlerts, self)

  local ev = CreateFrame("Frame")
  for _, e in ipairs({ "PLAYER_XP_UPDATE", "UPDATE_EXHAUSTION", "PLAYER_LEVEL_UP", "UPDATE_FACTION",
    "PLAYER_UPDATE_RESTING", "UPDATE_PENDING_MAIL", "UPDATE_INVENTORY_DURABILITY", "PLAYER_ENTERING_WORLD",
    "MAIL_CLOSED", "ZONE_CHANGED", "ZONE_CHANGED_INDOORS", "ZONE_CHANGED_NEW_AREA",
    "CHARACTER_POINTS_CHANGED", "PLAYER_TALENT_UPDATE", "TRAIT_CONFIG_UPDATED" }) do
    pcall(ev.RegisterEvent, ev, e)
  end
  ev:SetScript("OnEvent", function(_, event, ...)
    if event == "CHARACTER_POINTS_CHANGED" or event == "PLAYER_TALENT_UPDATE" or event == "TRAIT_CONFIG_UPDATED" then
      ns:SafeCall("Strip:talents", self.UpdateTalents, self)
      return
    end
    if event == "PLAYER_LEVEL_UP" or event == "PLAYER_ENTERING_WORLD" then
      -- the new level's point arrives a moment later on some clients
      C_Timer.After(1, function() ns:SafeCall("Strip:talents", self.UpdateTalents, self) end)
    end
    if event == "PLAYER_XP_UPDATE" then ns:SafeCall("Strip:xp", self.OnXP, self)
    elseif event == "PLAYER_LEVEL_UP" then ns:SafeCall("Strip:level", self.OnLevelUp, self, ...)
    elseif event:find("^ZONE_CHANGED") then ns:SafeCall("Strip:zone", self.UpdateZone, self)
    elseif event == "UPDATE_EXHAUSTION" or event == "UPDATE_FACTION" or event == "PLAYER_UPDATE_RESTING" then
      ns:SafeCall("Strip:bar", self.UpdateBar, self)
    else
      ns:SafeCall("Strip:status", self.UpdateStatus, self)
      ns:SafeCall("Strip:bar", self.UpdateBar, self)
      if event == "PLAYER_ENTERING_WORLD" then ns:SafeCall("Strip:zone", self.UpdateZone, self) end
    end
  end)
  -- latency changes without events
  C_Timer.NewTicker(5, function() ns:SafeCall("Strip:status", self.UpdateStatus, self) end)
  self:ApplyMenu()
  ns:SafeCall("Strip:performance", self.ApplyPerformance, self) -- Performance.lua
  -- one menu window at a time (OneWindow.lua); the setting is read on each open
  ns:SafeCall("Strip:oneWindow", self.WatchWindows, self)
end

-- the menu row: hidden when "off". It holds secure buttons, so shown or
-- hidden out of combat only.
function M:ApplyMenu()
  local row = self.frame and self.frame.row
  if not row then return end
  ns:RunAfterCombat(function() row:SetShown(self.db.menu ~= "off") end)
end

function M:ApplyWidth()
  local w = self:Width()
  self.frame:SetSize(w, H)
  self.bar:SetSize(w, 4)
  ns.Movers:UpdateSize("strip")
  self:UpdateBar()
end

function M:OnSettingChanged(key)
  if not self.frame then return end
  if key == "clock24" or key == "showZone" then
    self.clockAt = 0 -- redraw now
    -- the minimap shows the zone when the strip doesn't
    local mm = ns:GetModule("Minimap")
    if key == "showZone" and mm and mm.enabled and mm.overlay then mm:UpdateZone() end
  elseif key == "xpBar" or key == "track" then
    self:UpdateBar()
  elseif key == "menu" then
    self:ApplyMenu()
  elseif key == "performance" then
    self:ApplyPerformance()
  elseif key == "width" then
    self:ApplyWidth()
  elseif key == "talents" then
    self:UpdateTalents()
  else
    self:UpdateStatus()
  end
end
