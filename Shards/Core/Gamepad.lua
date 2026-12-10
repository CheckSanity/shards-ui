local addonName, ns = ...

local Theme = ns.Theme
local Gamepad = {}
ns.Gamepad = Gamepad

--------------------------------------------------------------------------
-- State
--------------------------------------------------------------------------

function Gamepad:IsAvailable()
  return ns.Compat.hasGamePad
end

-- True when WoW's native gamepad mode is on and a pad is connected.
function Gamepad:IsEnabled()
  if not self:IsAvailable() then return false end
  local enabled = GetCVarBool and GetCVarBool("GamePadEnable")
  local active = C_GamePad.IsEnabled == nil or C_GamePad.IsEnabled()
  return enabled and active or false
end

local function onGamepadChanged()
  ns:FireCallback("GAMEPAD_CHANGED", Gamepad:IsEnabled())
end

for _, event in ipairs({ "GAME_PAD_CONNECTED", "GAME_PAD_DISCONNECTED", "GAME_PAD_ACTIVE_CHANGED" }) do
  pcall(ns.RegisterEvent, ns, event, Gamepad, onGamepadChanged) -- event may not exist on every client
end

--------------------------------------------------------------------------
-- Binding text: short labels for pad buttons on action buttons
--------------------------------------------------------------------------

local PAD_LABELS = {
  PAD1 = "A", PAD2 = "B", PAD3 = "X", PAD4 = "Y",
  PADLSHOULDER = "LB", PADRSHOULDER = "RB", PADLTRIGGER = "LT", PADRTRIGGER = "RT",
  PADDUP = "DU", PADDDOWN = "DD", PADDLEFT = "DL", PADDRIGHT = "DR",
  PADLSTICK = "LS", PADRSTICK = "RS", PADBACK = "Back", PADFORWARD = "Start",
  PADSOCIAL = "Share", PADSYSTEM = "Sys",
}

local MOD_LABELS = { SHIFT = "s", CTRL = "c", ALT = "a" }

function Gamepad:FormatBinding(binding)
  if not binding or binding == "" then return "" end
  local parts = { strsplit("-", binding) }
  local key = table.remove(parts)
  local out = ""
  for _, mod in ipairs(parts) do out = out .. (MOD_LABELS[mod] or PAD_LABELS[mod] or mod) end
  return out .. (PAD_LABELS[key] or key)
end

--------------------------------------------------------------------------
-- Probe (/shards pad): what this client offers, docs/GAMEPAD.md 1
--------------------------------------------------------------------------

-- Blizzard's console UI ("Gamepad UI" in Options > Gamepad): its own focus
-- navigation, prompts and bars; only in the camelot game type
function Gamepad:IsBlizzardPadUI()
  local style = C_InputInterfaceStyle and C_InputInterfaceStyle.GetCurrentStyle and C_InputInterfaceStyle.GetCurrentStyle()
  return style ~= nil and Enum.InputDeviceInterfaceType ~= nil and style == Enum.InputDeviceInterfaceType.Gamepad
end

-- Atlas of the pad button's glyph in the active controller's style
-- (Xbox / PlayStation / Generic), or nil when the client has none
function Gamepad:GlyphAtlas(key)
  local util = InputIconTextureSetUtility
  if not (util and util.GetNormalActiveInputIconButtonTexture) then return nil end
  local ok, atlas = pcall(util.GetNormalActiveInputIconButtonTexture, key)
  return ok and atlas or nil
end

-- A pad button's glyph inside a line of text (hints, prompts, cards): the
-- controller's own art, centred on the line rather than on its baseline (an
-- inline texture sits high: it is moved down by half the size difference).
-- One place for it, so every glyph and its words line up the same.
--   size      glyph size (default: 1.4 x the text)
--   fontSize  the text's size (default 12)
function Gamepad:GlyphMarkup(key, size, fontSize)
  fontSize = fontSize or 12
  size = size or math.floor(fontSize * 1.4 + 0.5)
  local atlas = self:GlyphAtlas(key)
  if not (atlas and CreateAtlasMarkup) then return key end
  local down = -math.floor((size - fontSize) / 2 + 0.5)
  return CreateAtlasMarkup(atlas, size, size, 0, down)
end

-- Everything the probe says is also kept in SavedVariables (global.padProbe,
-- the last 300 lines), so it survives /reload and can be read from the file.
local function probeLogger(quiet)
  local store = ns.db and ns.db.global
  if store then
    store.padProbe = store.padProbe or {}
    if #store.padProbe > 300 then
      local keep = {}
      for i = #store.padProbe - 199, #store.padProbe do keep[#keep + 1] = store.padProbe[i] end
      store.padProbe = keep
    end
  end
  return function(...)
    if not quiet then ns:Print("|cffffd200pad|r", ...) end
    if store then
      local parts = {}
      for i = 1, select("#", ...) do parts[i] = tostring((select(i, ...))) end
      table.insert(store.padProbe, date("%H:%M:%S ") .. table.concat(parts, " "))
    end
  end
end

-- a quiet line in the probe log (global.padProbe), for tracing a flow in game
-- and reading it from SavedVariables after /reload
function Gamepad:Trace(...)
  probeLogger(true)(...)
end

-- Who tainted the state Blizzard's gamepad targeting reads (docs/GAMEPAD.md
-- "Taint"). Returns how many entries are tainted. coreOnly: just the binding
-- stack, gamepad focus and chat globals, no field scan (our chat marks its own
-- fields on the chat frames, which is expected).
function Gamepad:TaintCheck(say, coreOnly)
  if not issecurevariable then return 0 end
  local tainted = 0
  local function check(label, tbl, key)
    local ok, secure, by
    if tbl then ok, secure, by = pcall(issecurevariable, tbl, key) else ok, secure, by = pcall(issecurevariable, key) end
    if ok and not secure then
      tainted = tainted + 1
      say("TAINTED", label, "by", tostring(by))
    end
  end
  local util = GamepadSharedUtility
  local ibm = util and util.InputBindingManager
  if ibm then
    check("InputBindingManager.bindingSetStack", ibm, "bindingSetStack")
    check("InputBindingManager.currentCoreBindingActive", ibm, "currentCoreBindingActive")
    say("binding sets on the stack:", ibm.bindingSetStack and #ibm.bindingSetStack or "?",
      "| only core:", tostring(ibm:IsOnlyCoreBindingSetActive()))
  end
  local fcm = GamepadMode and GamepadMode.FrameControlsManager
  if fcm then
    check("FrameControlsManager.focusedFrame", fcm, "focusedFrame")
    local focused = fcm.focusedFrame
    say("Blizzard gamepad focus:", focused and focused:GetDebugName() or "none",
      focused and ("shown " .. tostring(focused:IsShown()) .. ", which " .. tostring(focused.which)) or "")
  end
  for _, g in ipairs({ "ACTIVE_CHAT_EDIT_BOX", "LAST_ACTIVE_CHAT_EDIT_BOX", "SELECTED_CHAT_FRAME" }) do check(g, nil, g) end
  -- the chat reads these when it starts up (SETTINGS_LOADED); a field written by
  -- tainted code is invisible to taint.log, so list every tainted key here
  local scans = {
    { "GENERAL_CHAT_DOCK", _G.GENERAL_CHAT_DOCK }, { "ChatFrame1", _G.ChatFrame1 },
    { "ChatFrame1EditBox", _G.ChatFrame1EditBox }, { "CHAT_FRAMES", _G.CHAT_FRAMES },
    { "EditModeManagerFrame", _G.EditModeManagerFrame },
    { "EditModeManagerFrame.registeredSystemFrames", _G.EditModeManagerFrame and _G.EditModeManagerFrame.registeredSystemFrames },
    { "MainActionBar", _G.MainActionBar }, { "GamepadMainActionBarFrame", _G.GamepadMainActionBarFrame },
  }
  for _, s in ipairs(coreOnly and {} or scans) do
    local name, tbl = s[1], s[2]
    if type(tbl) == "table" then
      local found = 0
      for key in pairs(tbl) do
        local ok, secure, by = pcall(issecurevariable, tbl, key)
        if ok and not secure then
          found = found + 1
          if found <= 15 then say("TAINTED field", name .. "." .. tostring(key), "by", tostring(by)) end
        end
      end
      if found > 15 then say("  ...", found, "tainted fields in", name) end
      tainted = tainted + found
    end
  end
  say("taint check:", tainted, "tainted")
  return tainted
end

-- Guard, once per session on entering the world while Blizzard's gamepad UI is
-- on: if the state gamepad targeting reads is tainted again, say so once and
-- keep the details in global.padProbe (/shards pad shows them too).
local function autoTaintCheck()
  if Gamepad.autoChecked or not Gamepad:IsBlizzardPadUI() then return end
  Gamepad.autoChecked = true
  local found = {}
  local n = Gamepad:TaintCheck(function(...) found[#found + 1] = { ... } end, true)
  if n == 0 then return end
  local say = probeLogger(true)
  say("---- gamepad taint at login")
  for _, args in ipairs(found) do say(unpack(args)) end
  ns:Print("Gamepad targeting state is tainted (Blizzard's gamepad UI may block actions). Details: /shards pad")
end
pcall(ns.RegisterEvent, ns, "PLAYER_ENTERING_WORLD", Gamepad, autoTaintCheck)

function Gamepad:Probe(watch)
  local say = probeLogger(false)
  say("---- probe", watch and "watch" or "", "| combat:", tostring(InCombatLockdown()))
  local function yes(v) return v and "yes" or "no" end
  say("C_GamePad:", yes(C_GamePad), "| GamePadEnable:", tostring(GetCVar and GetCVar("GamePadEnable")),
    "| C_GamePad.IsEnabled:", tostring(C_GamePad and C_GamePad.IsEnabled and C_GamePad.IsEnabled()))
  say("InputDeviceInterfaceStyle:", tostring(GetCVar and GetCVar("InputDeviceInterfaceStyle")),
    "| Blizzard gamepad UI on:", yes(self:IsBlizzardPadUI()))
  if C_GamePad and C_GamePad.GetAllDeviceIDs then
    local active = C_GamePad.GetActiveDeviceID and C_GamePad.GetActiveDeviceID()
    for _, id in ipairs(C_GamePad.GetAllDeviceIDs() or {}) do
      local st = C_GamePad.GetDeviceMappedState(id)
      say(("device %s%s: %s, labels %s, %d buttons"):format(tostring(id), id == active and " (active)" or "",
        st and st.name or "?", st and st.labelStyle or "?", st and st.buttonCount or 0))
    end
  end
  local gb = ns:GetModule("GamepadBars")
  local style = C_InputInterfaceStyle and C_InputInterfaceStyle.GetCurrentStyle and C_InputInterfaceStyle.GetCurrentStyle()
  say("Shards input:", ns.Input:IsPad() and "gamepad" or "desktop", "| size:", ns.Input:Size(), "| handheld device:",
    tostring(PlatformIsHandheld and PlatformIsHandheld()), "| live style:", tostring(style),
    "| GamepadBars loaded:", yes(gb), "enabled:", yes(gb and gb.enabled), "live:", yes(gb and gb.live),
    "| ActionBars active:", yes(ns:IsModuleActive("ActionBars")),
    "| Blizzard pad bar shown:", yes(_G.GamepadMainActionBarFrame and _G.GamepadMainActionBarFrame:IsShown()),
    "| MainActionBar shown:", yes(_G.MainActionBar and _G.MainActionBar:IsShown()))
  -- why a pack's module is missing: the pack's load status (off: nothing in it
  -- wanted; disabled: off in the game's AddOns list; failed: its error)
  local C = ns.Catalogue
  say("ActionBars pack:", ns.Packs and ns.Packs:Status("ActionBars") or "?",
    "| GamepadBars offered:", yes(C and C:IsOffered("GamepadBars")),
    "default on:", yes(C and C:DefaultEnabled("GamepadBars")),
    "| saved enabled:", tostring(ns.db and ns.db.profile and ns.db.profile.modules.GamepadBars
      and ns.db.profile.modules.GamepadBars.enabled))
  for _, e in ipairs(ns.packErrors or {}) do say("pack error:", e) end
  say("Blizzard pieces: SmartNavigation", yes(SmartNavigation), "| GamepadMode", yes(GamepadMode),
    "| FrameControlsManager", yes(GamepadMode and GamepadMode.FrameControlsManager),
    "| glyph utility", yes(InputIconTextureSetUtility))
  if ns.Pad and ns.Pad.Sticks then say(ns.Pad.Sticks:Describe()) end
  self:TaintCheck(say)
  local glyphs = {}
  for _, key in ipairs({ "PAD1", "PAD2", "PAD3", "PAD4", "PADLSHOULDER", "PADDUP" }) do
    glyphs[#glyphs + 1] = key .. "=" .. tostring(self:GlyphAtlas(key))
  end
  say("glyphs:", table.concat(glyphs, " "))

  if not watch then
    say("/shards pad watch: for 15 s, logs which pad buttons reach a Shards frame (open a window and try it with Blizzard's gamepad UI on and off)")
    return
  end
  local f = self.probeFrame
  if not f then
    f = CreateFrame("Frame", nil, UIParent)
    f:SetAllPoints()
    f:SetFrameStrata("TOOLTIP")
    f:EnableGamePadButton(true)
    f:SetScript("OnGamePadButtonDown", function(_, button)
      Gamepad.probePresses = (Gamepad.probePresses or 0) + 1
      local fcm = GamepadMode and GamepadMode.FrameControlsManager
      local focused = fcm and fcm.focusedFrame
      Gamepad.probeSay("down", button, "| Blizzard focus:", focused and focused:GetDebugName() or "none",
        "| only core bindings:", tostring(GamepadSharedUtility and GamepadSharedUtility.InputBindingManager
          and GamepadSharedUtility.InputBindingManager:IsOnlyCoreBindingSetActive()))
      -- the button Blizzard's pad navigation is on, and what it is
      local nav = _G.SmartNavigation
      local cur = nav and nav.currentButton
      if cur then
        local ok, name = pcall(cur.GetDebugName, cur)
        local click = cur.GetAttribute and cur:GetAttribute("clickbutton")
        Gamepad.probeSay("   nav on:", ok and name or "?", "| type:", tostring(cur.GetAttribute and cur:GetAttribute("type")),
          "| clickbutton:", click and (click.GetDebugName and click:GetDebugName() or "?") or "none",
          "| mouse:", tostring(cur.IsMouseEnabled and cur:IsMouseEnabled()), "| enabled:", tostring(cur.IsEnabled and cur:IsEnabled()),
          "| nav active:", tostring(nav.activeInfo ~= nil),
          "| panel:", tostring(nav.activeInfo and nav.activeInfo.frame and nav.activeInfo.frame:GetDebugName()))
      else
        Gamepad.probeSay("   nav on: nothing", "| nav active:", tostring(nav and nav.activeInfo ~= nil))
      end
      if ns.Pad then Gamepad.probeSay("   ", ns.Pad:Describe()) end
      -- once per panel: every button Blizzard's navigation collected there
      local info = nav and nav.activeInfo
      if info and info.frame and Gamepad.probeDumped ~= info.frame then
        Gamepad.probeDumped = info.frame
        local groups = info.buttonGroups
        local main = groups and groups.mainGroup and groups.mainGroup.buttons or {}
        Gamepad.probeSay("   panel", info.frame:GetDebugName(), "buttons:", #main)
        for i, btn in ipairs(main) do
          local okN, n = pcall(btn.GetDebugName, btn)
          local l, b, w, h = btn:GetScaledRect()
          Gamepad.probeSay(("     %d %s  vis=%s  at %s,%s  %sx%s"):format(i, okN and n or "?", tostring(btn:IsVisible()),
            tostring(l and math.floor(l)), tostring(b and math.floor(b)), tostring(w and math.floor(w)), tostring(h and math.floor(h))))
        end
      end
      if not InCombatLockdown() then f:SetPropagateKeyboardInput(true) end -- watch only, never eat input
    end)
    self.probeFrame = f
  end
  self.probeSay = say
  self.probePresses = 0
  f:Show()
  if not InCombatLockdown() then f:SetPropagateKeyboardInput(true) end
  say("watching pad buttons for 15 s")
  C_Timer.After(15, function()
    f:Hide()
    say("watch over:", self.probePresses, "presses reached the Shards frame")
  end)
end
