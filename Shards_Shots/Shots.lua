local ns = Shards -- the core's namespace

-- Screenshot scenes for the store page (store/README.md). A developer's tool: .pkgmeta keeps it out of releases.
--   /shots go             all of it: the profile, every scene that needs no hand (`auto`), a picture of each
--   /shots start [mine]   a profile of its own ("Screenshots") with the defaults, or a copy of yours; reloads
--   /shots <scene>        sets the scene; /shots next: the one after it
--   /shots take [seconds] the screenshot, noted under <input>-<scene> for `node scripts/store-art.js collect`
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

-- the simulated rolls' items: known by name by the time their scene comes
for _, id in ipairs({ 2589, 6125, 4306 }) do C_Item.RequestLoadItemDataByID(id) end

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

--------------------------------------------------------------------------
-- What a scene is made of
--------------------------------------------------------------------------

local function fade(on)
  for _, id in ipairs(FADES) do set(id, "fadeIdle", on) end
end

local function frames(kind) -- "solo", "party", "raid", "raid40"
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
end

local current

-- fade: idle parts fade as they do in play (off: everything at full strength)
-- auto: /shots go takes it, this many seconds after it is set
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
  { key = "party", auto = 15, note = "five players, debuffs, heals, a rising meter. Take after 15 s",
    run = function() frames("party"); call("Meter", "StartSim", "party"); chat() end },
  { key = "raid", auto = 15, note = "20 players. Take after 15 s",
    run = function() frames("raid"); call("Meter", "StartSim", "raid"); chat() end },
  { key = "raid40", note = "40 players. Take after 15 s",
    run = function() frames("raid40"); call("Meter", "StartSim", "raid"); chat() end },
  { key = "plates", auto = 3, note = "the four kinds of nameplate",
    run = function() plates(true); chat() end },
  { key = "loot", auto = 6, note = "the loot feed and three rolls. Take after 5 s",
    run = function() loot(); call("Loot", "SimulateRolls", 3); chat() end },
  { key = "bags", auto = 3, note = "your bags (your own items: look before you publish)",
    run = function() call("Bags", "OpenBags"); chat() end },
  { key = "settings", auto = 3, note = "the settings window",
    run = function() ns.Config:Toggle(); chat() end },
  { key = "layout", only = "desktop", note = "Edit Mode: grid and outlines",
    run = function() ns.EditMode:Enter(); chat() end },
  -- Blizzard's windows are never opened from our code (taint): you press the key
  { key = "spellbook", note = "open your spellbook yourself", run = chat },
  { key = "character", note = "open your character window yourself", run = chat },
  { key = "professions", note = "open a profession yourself", run = chat },
  { key = "map", note = "open the world map yourself", run = chat },
  { key = "wheel", only = "pad", note = "hold the wheel's button while the countdown runs: /shots take 5", run = chat },
  { key = "targeting", only = "pad", note = "hold LB while the countdown runs: /shots take 5",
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
  C_Timer.After(math.max(0.3, tonumber(seconds) or 0), function()
    -- the game names the file by this second
    table.insert(db().log, { time = date("%m%d%y_%H%M%S"), name = input .. "-" .. (current or "free") })
    Screenshot()
  end)
end

-- every auto scene in turn; a fight stops it
local going
local function go(from)
  if from == 1 then going = true end
  if not going then return end
  if InCombatLockdown() then
    going = nil
    ns:Print("A fight: stopped. /shots go starts again.")
    return
  end
  for i = from, #SCENES do
    local scene = SCENES[i]
    if scene.auto and ns.Input:Fits(scene.only) then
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
  going = nil
  clear()
  ns:Print("Done. /shots end goes back to your profile, then run: node scripts/store-art.js all")
end

local function list()
  ns:Print("Screenshots. /shots go does it all; by hand: /shots start, a scene, /shots take [seconds], /shots end:")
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
    db().go = true -- goes on after the reload
    return start(false)
  end
  going, waiting = nil, nil -- anything else by hand stops it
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
    C_Timer.After(8, function() whenChatCloses(function() go(1) end) end)
    return
  end
  ns:Print("Screenshot profile. /shots lists the scenes, /shots end goes back to yours.")
end)
