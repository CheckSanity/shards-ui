local ns = Shards -- the core's namespace

-- Screenshot scenes for the store page (store/README.md). A developer's tool: .pkgmeta keeps it out of releases.
--   /shots go             all of it: the profile, every scene that needs no hand (`auto`), a picture of each
--   /shots tour           the windows only you can open: it says which one, waits for it, counts down, takes it;
--                         /shots skip: the next one, /shots stop: enough
--   /shots skins          a few scenes again in the other skin (reloads), to compare; once more: back to the default skin
--   /shots start [mine]   a profile of its own ("Screenshots") with the defaults, or a copy of yours; reloads
--   /shots <scene>        sets the scene; /shots next: the one after it
--   /shots take [seconds] the screenshot, noted under <input>-<scene> for `node scripts/store-art.js collect`
--                         (in another skin than the default: <input>-<scene>-<skin>)
--   /shots end            back to your own profile; reloads
-- Works the same on Desktop and with a pad: the input and screen size only change the name of the shot.

local PROFILE = "Screenshots"
local OWNER = "Shots" -- not a module: at the next login without us CVars:RestoreDisabled puts these back

local CVARS = {
  screenshotFormat = "png", screenshotQuality = "10",
  -- other people's names stay out of the pictures
  UnitNameFriendlyPlayerName = "0", UnitNameEnemyPlayerName = "0", UnitNamePlayerGuild = "0", UnitNameOwn = "0",
  UnitNameFriendlyPetName = "0", UnitNameFriendlyMinionName = "0", UnitNameFriendlyGuardianName = "0",
  chatBubbles = "0", chatBubblesParty = "0",
}

local FADES = { "Chat", "QuestTracker", "Loot", "Meter", "UnitFrames", "Auras" }
local LOOT = { -- item, count, who (nil: you)
  { 14047, 4 }, { 13446, 2, "Brannoc" }, { 12811, 1 }, { 11684, 1, "Sylvi" }, { 12590, 1 },
}

local function db()
  ShardsShotsDB = ShardsShotsDB or {}
  ShardsShotsDB.home = ShardsShotsDB.home or {}
  ShardsShotsDB.log = ShardsShotsDB.log or {}
  return ShardsShotsDB
end

local ROLLS = { -- item, the group's choices so far
  { 11815, { { "Thrall", "greed" } } },
  { 12940, { { "Rexxar", "need" }, { "Jaina", "pass" } } },
  { 14551, { { "Valeera", "need" }, { "Jaina", "greed" }, { "Medivh", "pass" } } },
}
-- a cast bar's example: a spell of the class, not "Preview" with a question mark
local CASTS = {
  WARRIOR = 1464, PALADIN = 635, HUNTER = 19434, ROGUE = 1804, PRIEST = 2061, SHAMAN = 331, MAGE = 133,
  WARLOCK = 686, DRUID = 5185,
}
local OTHER_CASTS = { target = 686, focus = 133 }
-- characters for the bags' list and gold: your own others stay out of the picture
local ALTS = {
  { "Brannoc", "WARRIOR", 60, 8421375 }, { "Sylvi", "HUNTER", 58, 3127040 }, { "Morwen", "WARLOCK", 41, 912300 },
}

-- known by name by the time their scene comes
for _, list in ipairs({ ROLLS, LOOT }) do
  for _, l in ipairs(list) do C_Item.RequestLoadItemDataByID(l[1]) end
end

local function active() return ns.Database:GetProfileName() == PROFILE end
local function module(id) return ns:IsModuleActive(id) and ns:GetModule(id) or nil end

local function call(id, method, ...)
  local m = module(id)
  if m and m[method] then ns:SafeCall("Shots:" .. id, m[method], m, ...) end
end

local function set(id, key, value)
  local m = module(id)
  if m then ns.Settings:Set(m, { key = key }, value) end
end

-- a setting only for this scene: clear() puts it back
local borrowed = {}
local function borrow(id, key, value)
  local m = module(id)
  if not m then return end
  borrowed[#borrowed + 1] = { id, key, ns.Settings:Get(m, { key = key }) }
  set(id, key, value)
end

--------------------------------------------------------------------------
-- What a scene is made of
--------------------------------------------------------------------------

local function casts()
  local m = module("CastBars")
  for key, bar in pairs(m and m.bars or {}) do
    local info = C_Spell.GetSpellInfo(OTHER_CASTS[key] or CASTS[select(2, UnitClass("player"))] or 133)
    if info then
      function bar:StartPreview()
        local now = GetTime()
        self:Start({ name = info.name, texture = info.iconID, startTime = now, endTime = now + 2.5,
          notInterruptible = false, isChannel = false, isPreview = true })
      end
    end
  end
end

local function fade(on)
  for _, id in ipairs(FADES) do set(id, "fadeIdle", on) end
end

local function frames(kind) -- "solo", "party", "raid", "raid40"
  casts()
  set("GroupFrames", "previewKind", kind == "solo" and "party" or kind)
  ns:SetPreview(true)
  if kind == "solo" then call("GroupFrames", "OnPreviewChanged", nil, false) end
  call("BreathBar", "SetPreview", false)
end

local function plates(on)
  local m = module("Nameplates")
  if not m then return end
  local shown = m.testFrame and m.testFrame:IsShown() or false
  if shown ~= on then call("Nameplates", "ToggleTest") end
end

local function loot()
  for _, l in ipairs(LOOT) do
    local item = Item:CreateFromItemID(l[1])
    item:ContinueOnItemLoad(function()
      call("Loot", "AddItem", item:GetItemLink(), l[2], l[3] or ns.Compat.PlayerChatName(), not l[3])
    end)
  end
  call("Loot", "AddMoney", 48210)
  call("Loot", "SetState", "open", true)
end

local function rolls()
  if not module("Loot") then return end
  for i, r in ipairs(ROLLS) do
    local item = Item:CreateFromItemID(r[1])
    item:ContinueOnItemLoad(function()
      local roll = { id = -200 - i, test = true, link = item:GetItemLink(), texture = item:GetItemIcon(), name = item:GetItemName(),
        count = 1, quality = item:GetItemQuality(), bop = true, canNeed = true, canGreed = true,
        start = GetTime() - i * 6, duration = 60, choices = {}, list = {} }
      for _, c in ipairs(r[2]) do
        local entry = { who = c[1], choice = c[2] }
        roll.choices[c[1]] = entry
        table.insert(roll.list, entry)
      end
      call("Loot", "TrackRoll", roll)
      call("Loot", "Touch")
      call("Loot", "Render")
    end)
  end
end

-- the bags with the list of characters and everyone's gold
local charactersOf
local function alts()
  local m = module("Bags")
  if not m then return end
  charactersOf = charactersOf or ns.Inventory.Characters
  function ns.Inventory.Characters()
    local list, realm = {}, GetRealmName()
    for _, c in ipairs(charactersOf()) do if c.isMe then list[1] = c end end
    for i, a in ipairs(ALTS) do
      list[#list + 1] = { realm = realm, name = a[1], data = { class = a[2], level = a[3], money = a[4], seen = time() - i * 7200 } }
    end
    return list
  end
  call("Bags", "OpenBags")
  C_Timer.After(0.5, function()
    if not (charactersOf and m.bags:IsShown()) then return end
    call("Bags", "ShowGoldPanel", m.bags.money)
    call("Bags", "ToggleCharacterMenu", m.bags.charBtn)
  end)
end

local function bars(template) call("ActionBars", "ApplyTemplate", template) end

-- Last: the sample lines, in a chat emptied of real ones (and of what the scene printed)
local function chat()
  C_Timer.After(0.6, function()
    local m = module("Chat")
    if not m then return end
    for frame in pairs(m.frames) do frame:Clear() end
    call("Chat", "SimulateChat")
  end)
end

local function clear()
  call("Chat", "PadPose", nil) -- the chat scene's (with a pad only)
  for i = #borrowed, 1, -1 do set(borrowed[i][1], borrowed[i][2], borrowed[i][3]) end
  wipe(borrowed)
  call("ActionBars", "UndoTemplate") -- the bars scenes'; nothing to undo otherwise
  if charactersOf then ns.Inventory.Characters, charactersOf = charactersOf, nil end
  call("Bags", "HideGoldPanel")
  ns.Kit:CloseMenu()
  if ns.EmotePicker then ns.EmotePicker:Close() end
  if ns.EditMode.active then ns.EditMode:Exit(false) end
  if ns.Config.frame then ns.Config.frame:Hide() end
  ns:SetPreview(false)
  plates(false)
  local meter = module("Meter")
  if meter then
    meter:StopSim(true)
    if meter.sample then meter:Test() end
  end
  local feed = module("Loot")
  if feed then
    for i = #feed.rollOrder, 1, -1 do
      local roll = feed.rollOrder[i]
      if roll.test then roll.done, roll.removing = true, true; feed:ForgetRoll(roll) end
    end
    feed:SetState("collapsed", true)
  end
  local bags = module("Bags")
  if bags and bags.bags:IsShown() then bags:CloseBags() end
  if bags and bags.bank:IsShown() then bags:ToggleBank() end
end

local current

-- fade: idle parts fade as they do in play (off: everything at full strength)
-- auto: /shots go takes it, this many seconds after it is set
-- skin: /shots skins takes it again in the other skin
-- say: /shots tour says this and takes it; frame: the window it waits for (without one it counts down `wait` seconds)
local SCENES = {
  { key = "chat", only = "pad", auto = 4, note = "the chat open, with the on-screen keyboard",
    run = function()
      chat()
      C_Timer.After(1.2, function() if current == "chat" then call("Chat", "PadPose", "On my way") end end)
    end },
  { key = "quiet", auto = 10, fade = true, note = "nothing going on: the UI steps back. Wait 10 s, then take",
    run = chat },
  { key = "solo", note = "you against an elite; a fight in the meter",
    run = function() frames("solo"); call("Meter", "StartSim", "solo"); chat() end },
  { key = "party", skin = true, auto = 15, note = "five players, debuffs, heals, a rising meter. Take after 15 s",
    run = function() frames("party"); call("Meter", "StartSim", "party"); chat() end },
  { key = "raid", auto = 15, note = "20 players. Take after 15 s",
    run = function() frames("raid"); call("Meter", "StartSim", "raid"); chat() end },
  { key = "party-row", auto = 8, note = "the party in a row above your bars, as a healer has it",
    run = function() borrow("GroupFrames", "partyLayout", "row"); frames("party"); call("Meter", "StartSim", "party"); chat() end },
  { key = "raid-centre", only = "desktop", auto = 8, note = "20 players between your frame and the target's",
    run = function() borrow("GroupFrames", "raidLayout", "healer"); frames("raid"); call("Meter", "StartSim", "raid"); chat() end },
  { key = "raid40", note = "40 players. Take after 15 s",
    run = function() frames("raid40"); call("Meter", "StartSim", "raid"); chat() end },
  { key = "plates", skin = true, auto = 3, note = "the four kinds of nameplate",
    run = function() plates(true); chat() end },
  { key = "loot", auto = 6, note = "the loot feed and three rolls. Take after 5 s",
    run = function() loot(); rolls(); chat() end },
  { key = "bags", skin = true, auto = 3, note = "your bags (your own items: look before you publish)",
    run = function() call("Bags", "OpenBags"); chat() end },
  { key = "bank", auto = 3, note = "bags and bank, away from the bank (visit it once before)",
    run = function() call("Bags", "OpenBags"); call("Bags", "ToggleBank"); chat() end },
  { key = "alts", only = "desktop", auto = 3, note = "bags, the list of characters and their gold (sample characters)",
    run = function() alts(); chat() end },
  { key = "emotes", only = "desktop", auto = 3, note = "the emote picker",
    run = function() if ns.EmotePicker then ns.EmotePicker:Toggle() end; chat() end },
  { key = "bars-standard", only = "desktop", auto = 3, note = "action bars: Standard", run = function() bars("standard"); chat() end },
  { key = "bars-triple", only = "desktop", auto = 3, note = "action bars: Triple", run = function() bars("triple"); chat() end },
  { key = "bars-split", only = "desktop", auto = 3, note = "action bars: Split", run = function() bars("split"); chat() end },
  { key = "bars-compact", only = "desktop", auto = 3, note = "action bars: Compact", run = function() bars("compact"); chat() end },
  { key = "bars-focused", only = "desktop", auto = 3, note = "action bars: Focused", run = function() bars("focused"); chat() end },
  { key = "clickcast", only = "desktop", auto = 3, note = "the click casting page (your character's bindings)",
    run = function() ns.Config:ShowPage("ClickCasting"); chat() end },
  { key = "settings", auto = 3, note = "the settings window",
    run = function() ns.Config:Toggle(); chat() end },
  { key = "layout", only = "desktop", auto = 3, note = "Edit Mode: the grid, a frame picked and its settings",
    run = function() ns.EditMode:Enter(nil, "unit:player"); chat() end },
  -- Blizzard's windows are never opened from our code (taint): you press the key
  { key = "spellbook", note = "your spellbook", frame = "PlayerSpellsFrame",
    say = "Open your spellbook. Click a spell with several ranks", run = chat },
  { key = "character", note = "your character window", frame = "CharacterFrame",
    say = "Open your character window. Click a slot with an upgrade in your bags", run = chat },
  { key = "professions", note = "a profession", frame = "ProfessionsFrame",
    say = "Open a profession. Pick a recipe, with something in the queue", run = chat },
  { key = "map", note = "the world map", frame = "WorldMapFrame",
    say = "Open the world map. Click a quest", run = chat },
  { key = "itemtip", only = "desktop", note = "an item's card with the comparison", wait = 10,
    say = "Point at gear in your bags that is better than yours, and stay there", run = function() call("Bags", "OpenBags"); chat() end },
  { key = "clickhint", only = "desktop", note = "the panel of click bindings beside a party frame", wait = 10,
    say = "Point at your own party tile, and stay there",
    run = function()
      borrow("GroupFrames", "showPlayer", true)
      borrow("GroupFrames", "showSolo", true)
      borrow("ClickCasting", "hintMode", "always")
      chat()
    end },
  { key = "fishing", note = "fishing, with the weapons button", wait = 20,
    say = "At the water: cast Fishing. The first press puts the pole on, the second one casts", run = chat },
  { key = "setup", note = "the first setup", frame = "ShardsSetup",
    say = "Type /shards setup. Go to the page Look", run = chat },
  { key = "trainer", note = "a trainer", frame = "ClassTrainerFrame",
    say = "Talk to a trainer", run = chat },
  { key = "merchant", note = "a merchant with the shopping list", frame = "MerchantFrame",
    say = "Talk to a merchant who sells a reagent your crafting queue needs", run = chat },
  { key = "auction", note = "the shopping list beside the Auction House", frame = "AuctionHouseFrame",
    say = "Open the Auction House, with something in your crafting queue", run = chat },
  { key = "mail", note = "the mailbox (mind the senders' names)", frame = "MailFrame",
    say = "Open a mailbox with some letters in it", run = chat },
  { key = "quest", note = "a quest window", frame = "QuestFrame",
    say = "Open a quest that gives a choice of gear", run = chat },
  { key = "inspect", note = "another player's gear (ask them first)", frame = "InspectFrame",
    say = "Inspect a friend who agreed to be in the picture", run = chat },
  { key = "wheel", only = "pad", note = "the menu wheel", wait = 10, say = "Hold the wheel's button", run = chat },
  { key = "ring", only = "pad", note = "a class ring", wait = 10, say = "Hold LB + LT (forms, stances, pet)", run = chat },
  { key = "targeting", only = "pad", note = "the hints while LB is held", wait = 10, say = "Hold LB",
    run = function() frames("party"); chat() end },
}

local function find(key)
  for i, s in ipairs(SCENES) do if s.key == key then return s, i end end
end

-- With a pad the chat stays open after a command, and closing it from our code taints
-- Blizzard's navigation: the player presses B, then it goes on
local waiting
local function whenChatCloses(fn)
  waiting = fn -- the last command wins
  local chatModule = module("Chat")
  if not (chatModule and chatModule.PadBusy and chatModule:PadBusy()) then
    waiting = nil
    return fn()
  end
  ns:Print("Close the chat (B): it starts then.")
  local function look()
    if waiting ~= fn then return end
    if chatModule:PadBusy() then C_Timer.After(0.3, look) return end
    waiting = nil
    fn()
  end
  C_Timer.After(0.3, look)
end

local function play(scene)
  if InCombatLockdown() then ns:Print("Not in combat.") return end
  clear()
  fade(scene.fade or false)
  set("Chat", "foldRepeats", false) -- every scene says the same lines: no counts behind them
  set("UnitFrames", "healthStyle", "animated")
  set("UnitFrames", "powerStyle", "animated")
  current = scene.key
  ns:SafeCall("Shots:" .. scene.key, scene.run)
end

local function following()
  local _, at = find(current)
  for i = (at or 0) + 1, #SCENES do
    if ns.Input:Fits(SCENES[i].only) then return SCENES[i] end
  end
end

--------------------------------------------------------------------------
-- The profile, the picture
--------------------------------------------------------------------------

local function start(mine)
  local DB = ns.Database
  if active() then ns:Print("Already on the profile \"" .. PROFILE .. "\".") return end
  local home = DB:GetProfileName()
  DB:DeleteProfile(PROFILE)
  local name, err = DB:NewProfile(PROFILE, mine and home or nil)
  if not name then ns:Print(err) return end
  DB.sv.profiles[name].setup = { desktop = true, pad = true } -- no first-run questions
  db().home[DB.charKey] = home
  DB:SetProfile(name, true)
  ReloadUI()
end

local function finish()
  local DB = ns.Database
  if not active() then ns:Print("You are on your own profile.") return end
  clear()
  ns.CVars:RestoreOwner(OWNER)
  local home = db().home[DB.charKey]
  db().home[DB.charKey] = nil
  DB:SetProfile(home or DB.DEFAULT_PROFILE, true)
  DB:DeleteProfile(PROFILE)
  ReloadUI()
end

local function take(seconds)
  local size = ns.Input:Size() -- desktop, or with a pad: monitor, laptop, handheld
  local input = (size == "desktop" or size == "handheld") and size or "pad"
  local skin = ns.Look:Saved()
  local suffix = skin ~= ns.Look:Default() and "-" .. skin or ""
  C_Timer.After(math.max(0.3, tonumber(seconds) or 0), function()
    -- the game names the file by this second
    table.insert(db().log, { time = date("%m%d%y_%H%M%S"), name = input .. "-" .. (current or "free") .. suffix })
    Screenshot()
  end)
end

-- every auto scene in turn, or those of the comparison (what = "skins"); a fight stops it
local going
local function go(from, what)
  if from == 1 then going = what or "all" end
  if not going then return end
  if InCombatLockdown() then
    going = nil
    ns:Print("A fight: stopped. /shots go starts again.")
    return
  end
  for i = from, #SCENES do
    local scene = SCENES[i]
    if scene.auto and (going == "all" or scene.skin) and ns.Input:Fits(scene.only) then
      play(scene)
      C_Timer.After(scene.auto, function()
        if not going then return end
        if InCombatLockdown() then go(i) return end -- says so and stops
        take()
        C_Timer.After(1.5, function() go(i + 1) end)
      end)
      return
    end
  end
  local compared = going == "skins"
  going = nil
  clear()
  if compared then ns:Print("Done. /shots skins again goes back to the default skin.") return end
  ns:Print("Done. /shots tour: the windows you open. /shots skins: the other skin. /shots end goes back to your profile, then run: node scripts/store-art.js all")
end

-- the scenes that need you, one after the other. What to do is on the screen, not in the chat: it is gone before the picture
local banner
local function say(text)
  if not banner then
    if not text then return end
    banner = CreateFrame("Frame", nil, UIParent)
    banner:SetFrameStrata("TOOLTIP")
    banner:SetSize(700, 60)
    banner:SetPoint("TOP", 0, -90)
    banner.text = ns.Theme:CreateFontString(banner, 18)
    banner.text:SetPoint("CENTER")
    banner.text:SetWidth(700)
  end
  banner:SetShown(text ~= nil)
  if text then banner.text:SetText(text) end
end

local SETTLE = 8 -- seconds to arrange a window after it opens
local touring    -- a new table for each scene: an older countdown sees it is over
local function stopTour()
  touring = nil
  say(nil)
end

local function tour(from)
  local at
  for i = from, #SCENES do
    if SCENES[i].say and ns.Input:Fits(SCENES[i].only) then at = i break end
  end
  if not at then
    stopTour()
    clear()
    ns:Print("That was the last one. /shots end, then run: node scripts/store-art.js all")
    return
  end
  local scene, me = SCENES[at], { at = at }
  touring = me
  play(scene)
  local left = scene.wait or SETTLE
  local function tick()
    if touring ~= me then return end
    if InCombatLockdown() then
      stopTour()
      ns:Print("A fight: stopped. /shots tour starts again.")
      return
    end
    local window = scene.frame and _G[scene.frame]
    if scene.frame and not (window and window:IsShown()) then
      left = SETTLE -- closed again: from the start
      say(scene.say .. "\n/shots skip: the next one")
    elseif left > 0 then
      say(("%s\n%d"):format(scene.say, left))
      left = left - 1
    else
      say(nil)
      take(0.5)
      C_Timer.After(2, function() if touring == me then tour(at + 1) end end)
      return
    end
    C_Timer.After(1, tick)
  end
  tick()
end

-- a skin applies after a reload: then its scenes, or back on the default nothing more
local function skins()
  local default = ns.Look:Default()
  if ns.Look:Saved() == default then
    ns.Look:Save("simple")
    db().go = "skins"
  else
    ns.Look:Save(default)
  end
  ReloadUI()
end

local function list()
  ns:Print("Screenshots. /shots go: all that needs no hand, /shots tour: the rest, /shots skins: the other skin. By hand: /shots start, a scene, /shots take [seconds], /shots end:")
  for _, s in ipairs(SCENES) do
    if ns.Input:Fits(s.only) then print(("  |cffffd200%s|r  %s"):format(s.key, s.note)) end
  end
end

SLASH_SHARDSSHOTS1 = "/shots"
SlashCmdList.SHARDSSHOTS = function(msg)
  local cmd, arg = (msg or ""):lower():match("^%s*(%S*)%s*(.-)%s*$")
  if cmd == "go" then
    if going then ns:Print("Already going.") return end
    if active() then whenChatCloses(function() go(1) end) return end
    db().go = "all" -- goes on after the reload
    return start(false)
  end
  if cmd == "skip" and touring then return tour(touring.at + 1) end
  going, waiting = nil, nil -- anything else by hand stops it
  if cmd ~= "take" then stopTour() end
  if cmd == "stop" then return end
  if cmd == "tour" or cmd == "skins" then
    if not active() then ns:Print("First /shots start: scenes play on a profile of their own.") return end
    if InCombatLockdown() then ns:Print("Not in combat.") return end
    if cmd == "skins" then return skins() end
    return whenChatCloses(function() tour(1) end)
  end
  if cmd == "start" then return start(arg == "mine") end
  if cmd == "end" then return finish() end
  if cmd == "take" then return take(arg) end
  local scene = find(cmd)
  if cmd == "next" then
    scene = following()
    if not scene then ns:Print("That was the last scene.") return end
  end
  if not scene or not ns.Input:Fits(scene.only) then return list() end
  -- scenes change settings: never on your own profile
  if not active() then ns:Print("First /shots start: scenes play on a profile of their own.") return end
  whenChatCloses(function() play(scene) end)
end

local login = CreateFrame("Frame")
login:RegisterEvent("PLAYER_LOGIN")
login:SetScript("OnEvent", function()
  local goOn = db().go
  db().go = nil
  if not active() then return end
  for name, value in pairs(CVARS) do ns.CVars:Set(OWNER, name, value) end
  if goOn then
    ns:Print("Screenshots start in 8 seconds. Hands off until it says it is done.")
    C_Timer.After(8, function() whenChatCloses(function() go(1, goOn) end) end)
    return
  end
  ns:Print("Screenshot profile. /shots lists the scenes, /shots end goes back to yours.")
end)
