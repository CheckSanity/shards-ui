local addonName, ns = ...

local L = ns.L
local commands = {}
local helpLines = {}

local function add(name, usage, fn)
  commands[name] = fn
  table.insert(helpLines, ("|cffffd200/shards %s|r %s"):format(name, usage))
end

add("config", "- open the configuration window", function() ns.Config:Toggle() end)
add("quick", "- with a gamepad: the settings (the same as config)", function() ns.Config:Toggle() end)

-- escape hatch: back to Blizzard's bags if ours ever fail
add("bags", "blizzard | shards | debug - Blizzard's or Shards bags (reloads); debug: bank report", function(arg)
  arg = (arg or ""):lower()
  if arg == "blizzard" then ns:SetModuleEnabled("Bags", false, true); ns.Reload:Now() return end
  if arg == "shards" then ns:SetModuleEnabled("Bags", true, true); ns.Reload:Now() return end
  local module = ns:GetModule("Bags")
  if not (module and module.enabled) then ns:Print("Shards bags are off. /shards bags shards turns them on.") return end
  if arg == "debug" then module:Diagnose()
  elseif module.OpenBags then module:OpenBags() end
end)

add("plates", "test - show or hide example nameplates", function()
  local module = ns:GetModule("Nameplates")
  if module and module.ToggleTest and module.enabled then module:ToggleTest() else ns:Print("Nameplates are off.") end
end)
add("chat", "test - one sample line of each kind of chat (say, party, raid, guild, whisper...) in the tabs that show it", function(arg)
  local module = ns:GetModule("Chat")
  if (arg or ""):lower() == "test" and module and module.enabled and module.SimulateChat then
    module:SimulateChat()
  else
    ns:Print("Usage: /shards chat test (needs the Shards chat on).")
  end
end)
add("loot", "[test | rolls N] - open the loot window; test: sample loot; rolls N: N simulated rolls", function(arg)
  local module = ns:GetModule("Loot")
  if not module or not module.db or not module.win then return end
  local cmd, n = (arg or ""):lower():match("^(%S*)%s*(%d*)")
  if cmd == "test" then module:Test()
  elseif cmd == "rolls" or cmd == "roll" then module:SimulateRolls(n)
  else module:SetState("open", true) end
end)
add("meter", "[test | probe | sim <name|stop>] - open or fold the meter; test: sample rows; probe: save what the game's meter gives; sim: play a scripted fight (no name: list)", function(arg)
  local module = ns:GetModule("Meter")
  if not module or not module.db or not module.win then return end
  local cmd, rest = (arg or ""):lower():match("^(%S*)%s*(%S*)")
  if cmd == "test" then module:Test()
  elseif cmd == "probe" then module:Probe()
  elseif cmd == "sim" then
    if rest == "stop" then module:StopSim() else module:StartSim(rest) end
  else module:Toggle() end
end)
add("merchant", "- report the merchant list's layout (open a merchant first)", function()
  if ns.MerchantSkin then ns.MerchantSkin:Report() else ns:Print("Merchant skin is off.") end
end)
add("trainer", "- report what the trainer window sees (open a trainer first)", function()
  if ns.TrainerSkin then ns.TrainerSkin:Report() else ns:Print("Trainer module is off.") end
end)
add("professions", "- report what the professions window and the game see (open a profession first)", function()
  if ns.ProfessionsSkin then ns.ProfessionsSkin:Report() else ns:Print("Professions module is off.") end
end)
add("windows", "[FrameName] - list the window row: which windows are in it, in what order, and each one's layers", function(arg)
  if arg and arg ~= "" then ns.Windows:ReportFrame(arg) else ns.Windows:Report() end
end)
add("mail", "- report the inbox list's layout (open a mailbox first)", function()
  if ns.MailSkin then ns.MailSkin:Report() else ns:Print("Mailbox skin is off.") end
end)

add("spellbook", "- report the spell APIs this client has and what the spellbook sees", function()
  if ns.SpellbookView then ns.SpellbookView:Report() else ns:Print("Spellbook module is off.") end
end)

add("menu", "- report the top menu's entries and what opens Spellbook / Talents", function()
  local module = ns:GetModule("Strip")
  if module and module.Report and module.enabled then module:Report() else ns:Print("Top strip is off.") end
end)

add("minimap", "buttons - list the addon buttons in the minimap tray", function(arg)
  local module = ns:GetModule("Minimap")
  if module and module.ReportButtons and module.tray then module:ReportButtons() end
end)
add("pad", "[watch] - report the gamepad, its glyphs, Blizzard's gamepad UI and tainted gamepad state; watch: log pad buttons for 15 s", function(arg)
  if not ns.Packs:Load("Gamepad") then ns:Print("Shards_Gamepad is", ns.Packs:Status("Gamepad") .. ".") return end
  ns.Gamepad:Probe((arg or ""):lower() == "watch")
end)
-- the picker comes with the Social pack (also a key binding: Bindings.xml)
function ns:ToggleEmotes()
  local picker = self.EmotePicker
  if picker and picker:Available() then picker:Toggle() else self:Print("Emotes and Chat are off.") end
end
add("emotes", "- open the emote picker", function() ns:ToggleEmotes() end)
add("move", "- edit the layout (grid, snapping, save/cancel)", function() ns.EditMode:Enter() end)
add("lock", "- save the layout and leave edit mode", function() ns.EditMode:Exit(true) end)
add("preview", "- toggle sample data on unit frames and cast bars", function() ns:SetPreview(not ns.previewActive) end)
add("size", "[monitor|laptop|handheld] - with a gamepad: show or pick the screen size (reloads)", function(arg)
  local Input = ns.Input
  arg = strtrim(arg or ""):lower()
  if arg ~= "" and not Input:SizeInfo(arg) then
    ns:Printf("Unknown size: %s (monitor, laptop or handheld)", arg)
    return
  end
  if arg ~= "" then Input:SetSize(arg) end -- another one than now: reloads
  if Input:IsPad() then
    if arg == "" or arg == Input:Size() then ns:Print("Gamepad, screen size:", Input:SizeInfo().label) end
  elseif arg == "" then
    ns:Print("Mouse and keyboard. Screen sizes are for the gamepad: turn on Gamepad UI in the game's Options > Gamepad.")
  else
    ns:Printf("%s is saved, but shows only with a gamepad: turn on Gamepad UI in the game's Options > Gamepad.",
      Input:SizeInfo(arg).label)
  end
end)
add("screen", "[deck|ally|<width>x<height>|off] - play in a window the size of a handheld's screen", function(arg)
  if not arg or arg == "" then ns:Print("Screen:", ns.Screen:Current()) return end
  ns.Screen:Set(arg)
end)

add("reset", "<mover|all> - reset frame positions", function(arg)
  if ns.Input:IsPad() then
    ns:Print("With a gamepad the layout is fixed: nothing to reset.")
  elseif arg == "all" then
    wipe(ns.db.profile.positions)
    ns.Movers:RestoreAll()
  elseif arg and arg ~= "" then
    ns.Movers:ResetPosition(arg)
  end
end)

add("setup", "- the questions from the first start again", function() ns.Setup:Open(true) end)
add("wipe", "- delete everything Shards saved, on every character (asks first)", function() ns.Reset:Everything() end)

-- module ids are case-sensitive in code; accept any case here ("bags" = "Bags")
local function moduleId(arg)
  arg = strtrim(arg or ""):lower()
  for _, m in ipairs(ns.Catalogue.modules) do
    if m.id:lower() == arg or m.label:lower() == arg then return m.id end
  end
  return arg
end
add("enable", "<module> - enable a module", function(arg) ns:SetModuleEnabled(moduleId(arg), true) end)
add("disable", "<module> - disable a module", function(arg) ns:SetModuleEnabled(moduleId(arg), false) end)

add("modules", "- list modules and their packs", function()
  for _, m in ipairs(ns.Catalogue.modules) do
    if ns.Catalogue:IsOffered(m.id) then
      local st = ns.Packs:ModuleState(m.id)
      local color = (st == "on" and "55ff55") or (st == "off" and "ff5555") or "ffd200"
      ns:Printf("|cff%s%s|r %s  |cff888888(%s, %s)|r", color, st, m.id, m.label, ns.Catalogue:PackOf(m.id).addon)
    end
  end
end)

add("profile", "<name> - switch to (or create) a profile", function(arg)
  if not arg or arg == "" then
    ns:Print("Profile:", ns.Database:GetProfileName())
    return
  end
  ns.Database:SetProfile(arg)
  ns:RequestReload()
end)

add("debug", "- toggle debug mode", function()
  ns.db.global.debug = not ns.db.global.debug
  ns:Print(ns.db.global.debug and L["DEBUG_ON"] or L["DEBUG_OFF"])
end)

add("errors", "[clear] - show or clear the error log", function(arg)
  local errors = ns.db.global.errors
  if arg == "clear" then wipe(errors) return end
  if #errors == 0 then ns:Print(L["NO_ERRORS"]) return end
  for i, e in ipairs(errors) do
    ns:Printf("#%d %s |cffffd200%s|r: %s", i, e.time, e.context, (e.message:match("^[^\n]*")))
  end
end)
commands.error = commands.errors -- typo-tolerant, not listed in help

-- dev helper: what is under the cursor (the frames that take the mouse there),
-- printed and kept in global.mouseDump so it can be read after /reload
add("mouse", "- list the frames under the cursor (for clicks that go nowhere)", function()
  local foci = GetMouseFoci()
  local lines = { date("%Y-%m-%d %H:%M:%S") .. " combat: " .. (InCombatLockdown() and "yes" or "no")
    .. " cursor: " .. tostring(GetCursorInfo and GetCursorInfo() or "none") }
  local function describe(f)
    local ok, name = pcall(function() return f.GetDebugName and f:GetDebugName() or f:GetName() end)
    local w, h = f:GetSize()
    return ("%s  strata=%s level=%s alpha=%.2f shown=%s mouse=%s size=%dx%d protected=%s"):format(
      ok and tostring(name) or "?", tostring(f:GetFrameStrata()), tostring(f:GetFrameLevel()),
      ns.Compat.Plain(f:GetEffectiveAlpha()) or -1, tostring(f:IsVisible()),
      tostring(f.IsMouseEnabled and f:IsMouseEnabled()), ns.Compat.Plain(w) or -1, ns.Compat.Plain(h) or -1,
      tostring(f.IsProtected and f:IsProtected()))
  end
  for _, f in ipairs(foci) do
    if f and f.GetFrameStrata then table.insert(lines, describe(f)) end
  end
  if #lines == 1 then table.insert(lines, "nothing (the game world)") end
  for _, l in ipairs(lines) do print("  " .. l) end
  ns.db.global.mouseDump = ns.db.global.mouseDump or {}
  table.insert(ns.db.global.mouseDump, lines)
  while #ns.db.global.mouseDump > 10 do table.remove(ns.db.global.mouseDump, 1) end
end)

-- dev helper: find a game setting by name; the list is also kept in the saved
-- variables (global.cvarDump) so it can be read outside the game after /reload
add("cvars", "<text...> - list game settings whose name contains any of the words", function(arg)
  local words = {}
  for w in (arg or ""):lower():gmatch("%S+") do table.insert(words, w) end
  if #words == 0 then ns:Print("Usage: /shards cvars xp worldtext") return end
  local all = ConsoleGetAllCommands()
  local found = {}
  for _, c in ipairs(all) do
    local name = c.command
    local lower = type(name) == "string" and name:lower() or ""
    for _, w in ipairs(words) do
      if lower:find(w, 1, true) then
        local ok, value = pcall(GetCVar, name)
        local line = ("%s = %s"):format(name, ok and tostring(value) or "?")
        table.insert(found, line)
        print("  " .. line)
        break
      end
    end
  end
  ns:Printf("%d of %d settings match.", #found, #all)
  ns.db.global.cvarDump = found
end)

-- dev helper: which frame shows a piece of text (every frame, parented or not,
-- forbidden ones skipped); kept in global.findDump for reading after /reload
add("find", "<text> - name the frames whose text contains it (e.g. /shards find refresh)", function(arg)
  local needle = (arg or ""):lower():match("^%s*(.-)%s*$")
  if needle == "" then ns:Print("Usage: /shards find refresh") return end
  local IsSecret = ns.Compat.IsSecret
  local function name(f)
    local ok, n = pcall(function() return f:GetDebugName() end)
    if ok and n and n ~= "" then return n end
    return f.GetName and f:GetName() or tostring(f)
  end
  local function describe(f)
    local chain, p = {}, f
    for _ = 1, 6 do
      if not p then break end
      local ok, t = pcall(p.GetObjectType, p)
      table.insert(chain, name(p) .. " (" .. (ok and t or "?") .. ")")
      local okp, parent = pcall(p.GetParent, p)
      p = okp and parent or nil
    end
    return table.concat(chain, " < ")
  end
  local function matches(t)
    return type(t) == "string" and not IsSecret(t) and t:lower():find(needle, 1, true)
  end
  local found = {}
  local function check(f)
    if f.IsForbidden and f:IsForbidden() then return end
    local ok, regions = pcall(function() return { f:GetRegions() } end)
    if ok then
      for _, r in ipairs(regions) do
        local okt, t = pcall(function() return r.GetText and r:GetText() end)
        if okt and matches(t) then
          table.insert(found, describe(r) .. "  text: " .. t)
        end
      end
    end
    local okt, t = pcall(function() return f.GetText and f:GetText() end)
    if okt and matches(t) then table.insert(found, describe(f) .. "  text: " .. t) end
  end
  local f = EnumerateFrames()
  while f do
    pcall(check, f)
    f = EnumerateFrames(f)
  end
  for _, line in ipairs(found) do ns:Print(line) end
  ns:Printf("%d match(es) for \"%s\" (saved; /reload to write them out).", #found, needle)
  ns.db.global.findDump = { needle = needle, found = found }
end)

-- dev helper: what the aura APIs give for your target (kept in global.auraDump)
add("auras", "- report what the game lets us read of your target's auras", function()
  local out = {}
  local function say(...)
    local parts = {}
    for i = 1, select("#", ...) do parts[i] = tostring((select(i, ...))) end
    local line = table.concat(parts, " ")
    table.insert(out, line)
    print("  " .. line)
  end
  local IsSecret = ns.Compat.IsSecret
  local unit = "target"
  say("exists", UnitExists(unit), "attackable", ns.Compat.Attackable(unit), "combat", InCombatLockdown())
  for _, filter in ipairs({ "HARMFUL", "HELPFUL" }) do
    if C_UnitAuras and C_UnitAuras.GetAuraDataByIndex then
      local ok, data = pcall(C_UnitAuras.GetAuraDataByIndex, unit, 1, filter)
      local secret = ok and data ~= nil and IsSecret(data)
      local icon = ok and data and not secret and data.icon
      say(filter, "ByIndex(1): ok", ok, "nil", data == nil, "secretTable", secret, "iconSecret", icon ~= nil and IsSecret(icon),
        ok and "" or ("err " .. tostring(data):sub(1, 90)))
    end
    if C_UnitAuras and C_UnitAuras.GetAuraSlots then
      local ok, a, b, c = pcall(C_UnitAuras.GetAuraSlots, unit, filter)
      say(filter, "GetAuraSlots: ok", ok, "first", ok and a, ok and b, ok and c, ok and "" or tostring(a):sub(1, 90))
      if ok and b and C_UnitAuras.GetAuraDataBySlot then
        local ok2, d = pcall(C_UnitAuras.GetAuraDataBySlot, unit, b)
        say(filter, "  BySlot: ok", ok2, "nil", d == nil, "secretTable", ok2 and d ~= nil and IsSecret(d), ok2 and "" or tostring(d):sub(1, 90))
      end
    end
    if C_UnitAuras and C_UnitAuras.GetUnitAuras then
      local ok, list = pcall(C_UnitAuras.GetUnitAuras, unit, filter, 5)
      say(filter, "GetUnitAuras: ok", ok, "type", type(list), "secret", ok and IsSecret(list),
        "count", ok and type(list) == "table" and not IsSecret(list) and #list or "-", ok and "" or tostring(list):sub(1, 90))
    end
  end
  local ok, box = pcall(CreateFrame, "AuraContainer", nil, UIParent, "CustomAuraContainerTemplate")
  say("AuraContainer frame:", ok and box ~= nil, ok and "" or tostring(box):sub(1, 90))
  -- what the container offers (sorting, per-button hooks): for telling yours
  -- from others' when the game draws the row
  local function keysOf(t)
    local names = {}
    if type(t) == "table" then for k, v in pairs(t) do names[#names + 1] = tostring(k) .. (type(v) ~= "function" and ("=" .. tostring(v)) or "") end end
    table.sort(names)
    return table.concat(names, ", ")
  end
  if ok and box then
    local mt = getmetatable(box)
    say("AuraContainer methods:", keysOf(mt and mt.__index))
    box:Hide()
  end
  say("C_AuraContainerUtil:", C_AuraContainerUtil ~= nil, keysOf(C_AuraContainerUtil))
  -- the container's own (template) methods, and what one of its aura buttons
  -- offers: anything that could tell yours from others' per button
  local function funcsOf(t)
    local names = {}
    if type(t) == "table" then for k, v in pairs(t) do if type(v) == "function" then names[#names + 1] = tostring(k) end end end
    table.sort(names)
    return table.concat(names, ", ")
  end
  local ok2, test = pcall(CreateFrame, "AuraContainer", nil, UIParent, "CustomAuraContainerTemplate")
  if ok2 and test then
    say("AuraContainer own:", funcsOf(test))
    local button
    pcall(test.AddAuraGroup, test, "ShardsProbe", "HELPFUL", {
      maxFrameCount = 1,
      initializeFrame = function(b) button = button or b end,
    })
    pcall(test.SetUnit, test, "player")
    test:SetAlpha(0)
    test:Show()
    C_Timer.After(0.5, function()
      if button then
        local mt = getmetatable(button)
        say("AuraButton type:", button.GetObjectType and button:GetObjectType())
        say("AuraButton own:", funcsOf(button))
        local generic = {}
        local frameMt = getmetatable(CreateFrame("Frame"))
        if frameMt and type(frameMt.__index) == "table" then for k in pairs(frameMt.__index) do generic[k] = true end end
        local extra = {}
        if mt and type(mt.__index) == "table" then
          for k in pairs(mt.__index) do if not generic[k] then extra[#extra + 1] = tostring(k) end end
        end
        table.sort(extra)
        say("AuraButton methods (beyond a plain frame):", table.concat(extra, ", "))
      else
        say("AuraButton: none made (no buffs on you?)")
      end
      test:Hide()
      ns.db.global.auraDump = out
      ns:Print("Aura button probe done: /reload to save it.")
    end)
  end
  say("AuraContainerSortMethod:", keysOf(AuraContainerSortMethod))
  for k, v in pairs(Enum or {}) do
    if tostring(k):find("Aura") then say("Enum." .. tostring(k) .. ":", keysOf(v)) end
  end
  -- filters that might mean "not yours"
  if C_UnitAuras and C_UnitAuras.GetUnitAuras then
    for _, filter in ipairs({ "HARMFUL", "HARMFUL|PLAYER", "HARMFUL|NOT_PLAYER", "HARMFUL|!PLAYER" }) do
      local okF, list = pcall(C_UnitAuras.GetUnitAuras, unit, filter, 40)
      local n = okF and type(list) == "table" and not IsSecret(list) and #list or "-"
      local first = okF and type(list) == "table" and not IsSecret(list) and list[1]
      if first and (type(first) ~= "table" or IsSecret(first)) then first = nil end
      say(filter, "ok", okF, "count", n,
        first and ("id secret " .. tostring(IsSecret(first.auraInstanceID)) .. " fromPlayer secret " .. tostring(IsSecret(first.isFromPlayerOrPlayerPet))) or "",
        okF and "" or tostring(list):sub(1, 90))
    end
  end
  ns.db.global.auraDump = out
end)

add("character", "- report what the character window sees", function()
  if ns.CharacterSkin then ns.CharacterSkin:Report() else ns:Print("Character module is off.") end
end)

add("gear", "<item link or id> - why an item is (or isn't) an upgrade: its stats, what you wear, the scores", function(arg)
  arg = arg or ""
  local link = arg:match("|H(item:[^|]+)|h") or arg:match("item:[%d:%-]+")
  local id = not link and tonumber(arg:match("%d+"))
  if id then link = "item:" .. id end
  if not link then
    ns:Print("Usage: /shards gear <item link or id> (shift-click an item into the chat box)")
    return
  end
  -- an item the client hasn't seen yet: ask the server, then try again
  local getInfo = C_Item.GetItemInfo
  local tries = 0
  local function run()
    if getInfo(link) or tries >= 20 then
      if tries >= 20 then ns:Print("Gear: the item didn't load; explaining with what there is.") end
      ns.Gear:Explain(link)
      return
    end
    tries = tries + 1
    if tries == 1 then ns:Print("Gear: loading the item...") end
    C_Timer.After(0.25, run)
  end
  run()
end)

add("buffs", "- Missing Buffs settings", function()
  local m = ns:GetModule("MissingBuffs")
  if not (m and m.enabled) then ns:Print("Buff Reminders are off (Home page of the settings).") return end
  m:OpenSettings()
end)

add("graphics", "- Graphics Tweaks: each setting now, in the preset and your own", function()
  local m = ns:GetModule("Graphics")
  if not (m and m.enabled) then ns:Print("Graphics Tweaks is off (Home page of the settings).") return end
  m:Report()
end)

add("export", "- export the current profile as a string (Profiles page)", function()
  local s = ns.ProfileIO:Export()
  if ns.Input:IsPad() then ns:Print("Profiles are shared from the settings without the gamepad UI.") return end
  ns.Config.shareText, ns.Config.shareFocus = s, true
  ns.Config.shareNote = s and ("This character's profile as a string (%d characters). Press Ctrl+C to copy it."):format(#s) or nil
  ns.Config:ShowPage("profiles")
  ns.Config:RebuildPage("profiles")
end)
add("import", "- import a profile string (Profiles page)", function()
  if ns.Input:IsPad() then ns:Print("Profiles are shared from the settings without the gamepad UI.") return end
  ns.Config:ShowPage("profiles")
end)

add("reload", "- reload the UI (or bind a key in Key Bindings > AddOns)", function() ns.Reload:Now() end)

add("help", "- show this list", function()
  ns:Print("v" .. ns.version)
  for _, line in ipairs(helpLines) do print("  " .. line) end
end)

SLASH_SHARDS1 = "/shards"
SlashCmdList.SHARDS = function(msg)
  local cmd, arg = (msg or ""):match("^%s*(%S*)%s*(.-)%s*$")
  cmd = cmd:lower()
  if cmd == "" then cmd = "config" end
  local fn = commands[cmd]
  if fn then
    ns:SafeCall("/shards " .. cmd, fn, arg)
  else
    ns:Printf(L["UNKNOWN_COMMAND"], cmd)
  end
end

--------------------------------------------------------------------------
-- Key bindings (Bindings.xml)
--------------------------------------------------------------------------

-- Shown in Key Bindings > AddOns.
BINDING_HEADER_SHARDS = "Shards UI"
BINDING_NAME_SHARDS_RELOADUI = "Reload UI"
BINDING_NAME_SHARDS_EMOTES = "Open emote picker"
BINDING_NAME_SHARDS_QUICK = "Settings"
-- Missing Buffs: clicks the first icon of the strip (urgent ones come first)
_G["BINDING_NAME_CLICK ShardsMissingBuffsButton1:LeftButton"] = "Cast next missing buff"
_G["BINDING_NAME_CLICK ShardsFishingButton1:LeftButton"] = "Weapons back after fishing"
