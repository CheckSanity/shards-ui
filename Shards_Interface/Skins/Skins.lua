local ns = Shards -- the core's namespace (this file is part of a load-on-demand pack)

-- Blizzard Windows: the Shards look for Blizzard's own windows, one switch
-- each. The skins live in Common.lua (fonts, menus), Tracker.lua,
-- GameMenu.lua, Popups.lua, Alerts.lua, WorldRefresh.lua, ItemText.lua, Talents.lua, Legacy.lua and Friends.lua; each hands itself over with M:AddSkin at
-- load, and this module registers them with ns.Skin when it is enabled.
-- A skin can't be taken back (hooks stay), so its switch needs a reload.

local M = ns:NewModule("Skins", {
  settings = {
    { section = "Windows", pad = "follow" },
    { key = "windows", type = "chips", label = "Dress in the Shards look", reload = true,
      desc = "Fonts: Inter in every Blizzard window. Menus: dropdown lists. Confirmations: every Yes / No popup the game shows. Alerts: the toasts for a new recipe, skill, spell, mount or pet. World refresh: the \"World refresh in N minutes\" bar shown before the game moves you to another shard. Books and letters: books, letters, plaques and journals you read (the page in the reading font, page arrows in the title row). Talents: the talents window (the talent buttons keep their coloured state). Legacy: the Legacy window, its rewards, challenges and Legacy tree (the tree's talent buttons keep their look). Friends: a new friends window, with recent allies, requests, groups and raid, the ignore list and raid info beside it, and the window to add a friend. Tracker: Blizzard's objective tracker (skipped while the Quest Tracker module hides it).",
      items = {
        { "fonts", "Fonts", true }, { "menus", "Menus", true }, { "gameMenu", "Game menu", true }, { "popups", "Confirmations", true },
        { "alerts", "Alerts", true }, { "worldRefresh", "World refresh", true }, { "itemText", "Books and letters", true },
        { "talents", "Talents", true }, { "legacy", "Legacy", true }, { "friends", "Friends", true },
        { "tracker", "Tracker", true },
      } },
  },
})

M.skins = {}

-- key: a chip key above; fn: builds the skin (false: not loaded yet, retried);
-- addon: a load-on-demand Blizzard addon to wait for; chip: the chip key
-- when it isn't key (one switch for two versions of a window)
function M:AddSkin(key, label, fn, addon, chip)
  table.insert(self.skins, { key = key, label = label, fn = fn, addon = addon, chip = chip or key })
end

-- the Quest Tracker module hides Blizzard's tracker: nothing to dress
local function trackerHidden()
  return ns:IsModuleActive("QuestTracker") and ns.Database:ModuleSetting("QuestTracker", "hideBlizzard", true)
end

function M:OnEnable()
  for _, s in ipairs(self.skins) do
    local key, chip = s.key, s.chip
    if not (key == "tracker" and trackerHidden()) then
      ns.Skin:Register(key, s.label, s.fn, s.addon, function() return self.db[chip] ~= false end)
    end
  end
end
