local ns = Shards -- the core's namespace (this file is part of a load-on-demand pack)

-- Menu windows (docs/WINDOWS.md), two Top strip settings:
--
-- "One window at a time": the windows the top menu opens (character,
-- spellbook, talents, professions, Legacy, quest log, friends, guild, group
-- finder, collections, Shards settings...) take turns. When one shows, the
-- others close, however it was opened (the menu, a key, a link). NPC windows
-- (vendor, trainer, mailbox...) and the bags stay: they sit beside them.
-- Closed on the next frame, once the panel manager is done showing the new
-- one, and never in combat: closing a panel from addon code there can block
-- the spellbook's protected hide. In combat the windows share the row.
-- The row (ns.Windows) asks M:Closes to put the new window in the old one's
-- place at once, so nothing slides across when the old one goes.
--
-- "Blizzard's windows in the row": the menu windows Shards doesn't redraw
-- (friends, guild, group finder, PvP, collections, journal, achievements,
-- talents) also hang from the window row, beside the NPC window, instead of
-- Blizzard's own left / centre spots. Protected ones are left where they are.
--
-- Windows of load-on-demand addons are picked up when they load.

local M = ns:GetModule("Strip")

-- window name -> its group (windows in one group are one menu entry and never
-- close each other: the quest log lives inside the world map on some clients)
local WINDOWS = {
  CharacterFrame = "character",
  SpellBookFrame = "spells", PlayerSpellsFrame = "spells", TalentFrame = "talents", PlayerTalentFrame = "talents",
  ProfessionsBookFrame = "professions", ProfessionsFrame = "professions",
  LegacySystemFrame = "legacy", AchievementFrame = "legacy",
  QuestLogFrame = "map", WorldMapFrame = "map",
  FriendsFrame = "social", SocialUIFrame = "social", CommunitiesFrame = "guild", GuildFrame = "guild",
  LFGParentFrame = "lfg", PVEFrame = "lfg", PVPFrame = "pvp", PVPParentFrame = "pvp", PVPUIFrame = "pvp",
  CollectionsJournal = "collections", EncounterJournal = "journal",
  HelpFrame = "help",
  ShardsConfig = "shards",
}
-- left out on purpose: the game menu and Blizzard's settings (hidden from
-- addon code their protected buttons, Log Out and the like, get blocked; the
-- game menu closes the other windows itself), the shop, and the bags

-- Blizzard's menu windows that join the window row (the ones Shards redraws
-- join it in their own module). Not the map (its own place), Help (centred)
-- or the Shards settings (a centred dialog)
local ROW = {
  "FriendsFrame", "SocialUIFrame", "CommunitiesFrame", "GuildFrame", "LFGParentFrame", "PVEFrame", "PVPFrame", "PVPParentFrame",
  "PVPUIFrame", "CollectionsJournal", "EncounterJournal", "AchievementFrame", "TalentFrame", "PlayerTalentFrame",
}

-- a window the panel manager owns closes through it (the others shift back);
-- the rest just hide
local function close(w)
  if UIPanelWindows and UIPanelWindows[w:GetName() or ""] and HideUIPanel then
    HideUIPanel(w)
  else
    w:Hide()
  end
end

-- does showing `shown` close `w`? Both menu windows of different groups, w
-- top-level (on some clients one of these names is a page inside another
-- window: the quest log in the map, honour in PvP), out of combat, setting on.
-- Never while a spell waits for its target: an enchant made in Professions
-- opens the Character window to be put on an item, and closing Professions
-- then would cancel it (the two share the row instead)
function M:Closes(shown, w)
  if self.db.oneWindow == false or InCombatLockdown() then return false end
  if SpellIsTargeting and SpellIsTargeting() then return false end
  local group, g = WINDOWS[shown:GetName() or ""], WINDOWS[w:GetName() or ""]
  return (group and g and w ~= shown and g ~= group and w:IsShown() and w:GetParent() == UIParent) and true or false
end

function M:CloseOtherWindows(shown)
  if InCombatLockdown() or not shown:IsShown() then return end
  for name in pairs(WINDOWS) do
    local w = _G[name]
    if type(w) == "table" and w.IsShown and self:Closes(shown, w) then ns:SafeCall("Strip:oneWindow", close, w) end
  end
end

local function watch(self, name)
  local w = _G[name]
  if type(w) ~= "table" or w.shardsOneWindow or not w.HookScript then return end
  w.shardsOneWindow = true
  -- hidden and shown again within one frame: Blizzard changing its area, not
  -- the player opening it. The spellbook does so when another panel opens
  -- beside it (PlayerSpellsFrameMixin:SetMinimized), before that panel shows:
  -- taken for an opening, it closed the window the player had just opened.
  -- (GetTime stays the same for the whole frame)
  local hidAt
  w:HookScript("OnHide", function() hidAt = GetTime() end)
  w:HookScript("OnShow", function(frame)
    if self.db.oneWindow == false or hidAt == GetTime() then return end
    C_Timer.After(0, function() ns:SafeCall("Strip:oneWindow", self.CloseOtherWindows, self, frame) end)
  end)
end

-- a Blizzard menu window into the row: top-level, not protected, not
-- already there (a Shards module's own)
local function joinRow(name)
  local w = _G[name]
  if type(w) ~= "table" or w.shardsRowSlot or not w.GetParent or w:GetParent() ~= UIParent then return end
  if w.IsProtected and w:IsProtected() then return end
  ns.Skin:InRow(w, "menu")
end

function M:WatchWindows()
  ns.Windows.closes.menu = function(new, old)
    local ok, yes = pcall(self.Closes, self, new, old)
    return ok and yes
  end
  local function scan()
    for name in pairs(WINDOWS) do watch(self, name) end
    if self.db.rowBlizzard ~= false and not InCombatLockdown() then
      for _, name in ipairs(ROW) do ns:SafeCall("Strip:row", joinRow, name) end
    end
  end
  scan()
  if self.windowWatcher then return end
  -- windows of load-on-demand addons (professions, Legacy, collections...)
  local ev = CreateFrame("Frame")
  ev:RegisterEvent("ADDON_LOADED")
  ev:RegisterEvent("PLAYER_REGEN_ENABLED") -- one that loaded in combat
  ev:SetScript("OnEvent", scan)
  self.windowWatcher = ev
end
