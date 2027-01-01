local ns = Shards -- the core's namespace (this file is part of a load-on-demand pack)

-- The way a window gets its pad side: ns.Pad:Attach(frame, spec), at the end of this file.

local Pad = ns.Pad
local Windows = { own = {} } -- own: Shards' windows with a pad side (Combat.lua closes them)
Pad.Windows = Windows

-- a window's pad options: a Shards window's own (Pad:Window), or a Blizzard
-- window Shards dresses (Pad:Dress; kept here, not on Blizzard's frame)
local dressed = setmetatable({}, { __mode = "k" })
-- One Blizzard window with several pages dressed by different modules (spellbook
-- and talents share PlayerSpellsFrame): the page that is up answers (opts.when);
-- none up: the window is Blizzard's own at that moment.
local pages = setmetatable({}, { __mode = "k" })
local function padOpts(frame)
  if not frame then return nil end
  local theirs = Pad.Switch.Opts(frame) -- switched to Blizzard's own window
  if theirs then return theirs end
  local list = pages[frame]
  if list then
    for _, o in ipairs(list) do if o.when() then return o end end
    return nil
  end
  return frame.shardsPad or dressed[frame]
end

-- the window an element belongs to (nil: none of ours)
local function windowOf(widget)
  while widget do
    if padOpts(widget) then return widget end
    widget = widget:GetParent()
  end
end

Windows.Opts, Windows.Of = padOpts, windowOf

-- the window's own pad buttons: B puts back what the cursor holds, else closes
-- (opts.close or Hide); others from opts.actions
-- (A press this handles goes no further: Blizzard's B would close the window
-- the focus falls back to, e.g. the trainer under a question. Others go on.)
local function onButton(frame, button)
  if Pad.Fight:Holds(frame) then return true end -- its keys come from there
  local handled = false
  if Pad:Live() and Pad:HasFocus(frame) then
    local opts = frame.shardsPad
    if button == "PAD2" then
      if GetCursorInfo() then
        ClearCursor() -- an item picked up with A goes back to its slot
      elseif opts.close then
        opts.close(frame)
      else
        frame:Hide()
      end
      handled = true
    else
      local action = opts.actions and opts.actions[button]
      if action and action[2] then
        action[2](frame)
        handled = true
      end
    end
    if handled then Pad:Changed() end
  end
  if not InCombatLockdown() then frame:SetPropagateKeyboardInput(not handled) end
  return not handled -- passes the press on (this client reads the return value)
end

--------------------------------------------------------------------------
-- The driver: one frame, made with the first window, asleep while the pad plays the game.
-- With a window in focus: every frame the markers and glows. The keys and the hint bar
-- twenty times a second for a moment after a change (Pad:Changed, another element, the
-- cursor, a setting) and while a held key fills its bar; else four times a second, for
-- labels that change without a word.
--------------------------------------------------------------------------

--------------------------------------------------------------------------
-- Aside: the bar editor (Gamepad Bars) has every button for a while. The open windows stay,
-- so the cursor keeps what it holds (Blizzard's navigation clears it when the last window
-- closes) and nothing of Blizzard's is closed from our code; they go faint, without tooltip,
-- marker and hint bar, and come back as they were.
--------------------------------------------------------------------------

local ASIDE_ALPHA = 0.1
local aside -- [window] = the alpha it had
local asideFilter

function Pad:IsAside() return aside ~= nil end

function Pad:Aside(on)
  if on == (aside ~= nil) then return end
  if on then
    local open = self:ListedWindows()
    if #open == 0 then return end
    aside = {}
    for _, f in ipairs(open) do
      aside[f] = ns.Compat.Plain(f:GetAlpha()) or 1
      f:SetAlpha(ASIDE_ALPHA)
    end
    if not asideFilter then
      asideFilter = true
      ns.Tips:AddFilter(function() return aside ~= nil end)
    end
    self:Hold(nil)
    ns.Tips:Forget("aside")
    ns.Tips:Resync("aside")
  else
    local list = aside
    aside = nil
    for f, alpha in pairs(list) do f:SetAlpha(alpha) end
  end
  self:Changed()
end

--------------------------------------------------------------------------
-- The window with the focus is over the others, whichever was there first. Ours may be in a
-- higher strata than Blizzard's (the bags): while another window has the focus they come
-- down to its strata, and go back when it is theirs. Menus and questions are above all this.
--------------------------------------------------------------------------

local STRATA = { BACKGROUND = 1, LOW = 2, MEDIUM = 3, HIGH = 4 }
local homeStrata = setmetatable({}, { __mode = "k" }) -- [our window] = its own strata, while it is down
local onTop

local function raise(win)
  if win == onTop then return end
  if not win then onTop = nil return end
  if InCombatLockdown() or Pad:IsPopup(win) or Pad:IsChat(win) then return end
  onTop = win
  if homeStrata[win] then win:SetFrameStrata(homeStrata[win]); homeStrata[win] = nil end
  local level = STRATA[win:GetFrameStrata()]
  if not level then return end
  for _, f in ipairs(Windows.own) do
    if f ~= win and f:IsShown() then
      local own = homeStrata[f] or f:GetFrameStrata()
      if (STRATA[own] or 0) > level then
        homeStrata[f] = own
        f:SetFrameStrata(win:GetFrameStrata())
      end
    end
  end
  win:Raise()
end

local function tick()
  local live = Pad:Live() and Pad:UIFocused() and not aside
  local win = live and Pad:FocusedFrame() or nil -- the window that has the pad, ours or not
  raise(win and win:IsShown() and win or nil)
  local cur = live and Pad:Current() or nil
  if cur and not cur:IsVisible() then cur = nil end
  Pad.Focus:QuietArrow()
  Pad.Focus:Mark(cur)
  local frame = win and padOpts(win) and win:IsShown() and win or nil
  -- the glow goes to it (Blizzard's own is off on a page nobody dressed too)
  local opts = frame and padOpts(frame)
  Pad.Focus:SetWindow(opts and opts.glow and opts.glow() or frame or (win and pages[win] and win) or nil)
  Pad.Keys:Bind(frame, cur)
  Pad.Hints:Show(frame, cur)
end

local FAST, SLOW = 0.05, 0.25
local BRISK = 0.2 -- seconds at the fast pace after a change

local driver
local function ensureDriver()
  if driver then return end
  driver = CreateFrame("Frame", nil, UIParent)
  driver.elapsed, driver.brisk = 0, BRISK
  driver:SetScript("OnUpdate", function(self, elapsed)
    local focused = Pad:UIFocused()
    local cur = not aside and focused and Pad:Current() or nil
    if cur and not (cur:IsVisible() and Pad:Live()) then cur = nil end
    if cur ~= self.cur then self.cur, self.brisk = cur, BRISK end
    Pad.Focus:Update(cur, elapsed)
    self.elapsed = self.elapsed + elapsed
    self.brisk = math.max(0, self.brisk - elapsed)
    if self.elapsed < ((self.brisk > 0 or Pad.Hints.holding) and FAST or SLOW) then return end
    self.elapsed = 0
    ns:SafeCall("Pad:tick", tick)
    if not focused and self.brisk == 0 and not Pad.Focus:Busy() then self:Hide() end
  end)
  Pad:OnChange(function()
    driver.brisk = BRISK
    driver:Show()
  end)
  -- these matter only with a window in focus: they don't wake it
  local function brisk() driver.brisk = BRISK end
  ns:RegisterCallback("SETTING_CHANGED", driver, brisk)
  driver:RegisterEvent("CURSOR_CHANGED")
  driver:RegisterEvent("PLAYER_REGEN_ENABLED")
  driver:RegisterEvent("PLAYER_REGEN_DISABLED")
  driver:SetScript("OnEvent", function(_, event)
    if event == "PLAYER_REGEN_DISABLED" then Pad.Keys:Clear() else brisk() end
  end)
end

-- A window of ours that Blizzard's navigation drives. On show / hide: FCM's FrameShown /
-- FrameHidden (wrapped by Blizzard for addons: they run through its secure handler, so
-- its state stays untainted; refused in combat, so queued until combat ends). B (PAD2)
-- and opts.actions are read by the window itself (pad buttons reach a frame before any
-- binding) while it has Blizzard's focus. Not through frame.CloseButton /
-- SmartNavigationCloseHandler: Blizzard reads those fields directly, and a field our code
-- wrote taints what reads it.
function Pad:Window(frame, opts)
  if frame.shardsPad then return end
  ensureDriver()
  frame.shardsPad = opts or {}
  table.insert(Windows.own, frame)
  frame:HookScript("OnShow", function(f) if Pad:Live() then Pad:Call("FrameShown", f); Pad.Fight:Shown(f) end end)
  frame:HookScript("OnHide", function(f) if Pad:Live() then Pad:Call("FrameHidden", f) end end)
  if frame.EnableGamePadButton then
    frame:EnableGamePadButton(true)
    if not InCombatLockdown() then frame:SetPropagateKeyboardInput(true) end -- every press goes on to Blizzard
    -- our own script when the frame has none (its return value passes a press
    -- on in this client); a hook on one it already has
    if frame:GetScript("OnGamePadButtonDown") then
      frame:HookScript("OnGamePadButtonDown", onButton)
    else
      frame:SetScript("OnGamePadButtonDown", onButton)
    end
    if frame.shardsPad.combatOnly then
      -- (its keys are bindings; those are gone in combat, B must still close)
      frame:EnableGamePadButton(InCombatLockdown())
      local ev = CreateFrame("Frame")
      ev:RegisterEvent("PLAYER_REGEN_DISABLED")
      ev:RegisterEvent("PLAYER_REGEN_ENABLED")
      ev:SetScript("OnEvent", function(_, event)
        if event == "PLAYER_REGEN_ENABLED" then frame:SetPropagateKeyboardInput(true) end
        frame:EnableGamePadButton(event == "PLAYER_REGEN_DISABLED")
      end)
    end
  end
  if frame:IsShown() and self:Live() then self:Call("FrameShown", frame); self.Fight:Shown(frame) end
end

-- A Blizzard window that Blizzard's gamepad UI already drives (gossip, quest)
-- but that Shards draws: Blizzard's gold window glow, its LT / RT jump hints and
-- its prompt footer (drawn for Blizzard's bounds) are kept invisible (alpha 0,
-- never hidden: its bindings stay live); our marker and hint bar show instead.
-- Blizzard still owns focus, A / B and the window's actions. opts: hints(cur)
-- for the labels (close / actions / secure are Pad:Window's, not used here).
-- when() -> bool: these options are for one page of the window, up right now; other
-- modules may dress its other pages. footer = "field": that page's prompt footer
-- (without it, every footer of the window goes). noHintBar: the window draws its own
-- legend; glow() -> frame: what the window glow goes round (the chat's panel).
-- stays: not a window a fight closes (Combat.lua).
local tabGlyphs = setmetatable({}, { __mode = "k" }) -- our LB / RB beside a dressed window's tabs

local loud = setmetatable({}, { __mode = "k" }) -- [region] = true: seen for now (Windows.Legends)

local function quiet(region)
  if not region or region.shardsQuiet or not region.SetAlpha then return end
  region.shardsQuiet = true
  region:SetAlpha(0)
  hooksecurefunc(region, "SetAlpha", function(r, a) if a ~= 0 and not loud[r] then r:SetAlpha(0) end end)
end

-- the key legends of Blizzard's under a window we walk: seen while Blizzard's own is up (Switch.lua)
function Windows.Legends(frame, seen)
  for _, o in ipairs(pages[frame] or { dressed[frame] }) do
    for region in pairs(o.walk and o.legends or {}) do
      loud[region] = seen or nil
      region:SetAlpha(seen and 1 or 0)
    end
  end
end

-- public: a Blizzard part a dressed window doesn't show (alpha 0, kept)
function Pad:Quiet(region) quiet(region) end

function Pad:Dress(frame, opts)
  opts = opts or {}
  if not frame or (dressed[frame] and not opts.when) then return end
  ensureDriver()
  if opts.when then
    pages[frame] = pages[frame] or {}
    table.insert(pages[frame], opts)
  end
  dressed[frame] = dressed[frame] or opts
  -- opts.closeButton(): B presses that Blizzard close button (Keys.Closer)
  if opts.closeButton then
    local closer = Pad.Keys.Closer(opts.closeButton)
    if ns.Gamepad and ns.Gamepad.Trace then ns.Gamepad:Trace("dress", "closer", closer and closer:GetName() or "none: no close button") end
    if closer then
      opts.secure = opts.secure or {}
      opts.secure.PAD2 = { label = "Close", button = "LeftButton", always = true,
        target = function() return closer end,
        match = function() return not GetCursorInfo() and not (opts.closeWait and opts.closeWait()) end }
    end
  end
  local function apply()
    local root = frame.GetFocusFrameRoot and frame:GetFocusFrameRoot() or frame
    for _, r in ipairs({ root, frame }) do
      quiet(r.FrameGlow)
      quiet(r.LeftJumpHint)
      quiet(r.RightJumpHint)
      quiet(r.FocusJumpHint)
    end
    -- LB / RB over the tabs: Blizzard's big glyph plates (TabIndicators) sit
    -- by its own tab row; ours are small glyphs on the ends of our tab row
    local tabs = frame.Tabs
    if frame.TabIndicators and type(tabs) == "table" then
      quiet(frame.TabIndicators)
      local first, last
      for _, t in ipairs(tabs) do
        if t.IsShown and t:IsShown() then first = first or t; last = t end
      end
      local g = tabGlyphs[frame]
      if not g and first then
        g = { l = frame:CreateTexture(nil, "OVERLAY"), r = frame:CreateTexture(nil, "OVERLAY") }
        for key, tex in pairs({ l = "PADLSHOULDER", r = "PADRSHOULDER" }) do
          local atlas = ns.Gamepad and ns.Gamepad:GlyphAtlas(tex)
          if atlas then g[key]:SetAtlas(atlas) end
          g[key]:SetSize(24, 24)
          g[key]:SetAlpha(0.9)
        end
        tabGlyphs[frame] = g
      end
      if g then
        local two = first and last and first ~= last
        g.l:SetShown(two); g.r:SetShown(two)
        if two then
          -- level with the tab names (a tab's name sits 14px in from its edges)
          local lt, rt = first.skinText or first, last.skinText or last
          local lx = first.skinText and -28 or -16 -- 2-4px clear of the tab
          g.l:ClearAllPoints(); g.l:SetPoint("CENTER", lt, "LEFT", lx, 0)
          g.r:ClearAllPoints(); g.r:SetPoint("CENTER", rt, "RIGHT", -lx, 0)
        end
      end
    end
    -- the prompt footers (GamepadSharedUtility.CreatePromptedBindingFooter):
    -- whatever field the window keeps one in (gamepadFooter, footer,
    -- spellsFrameFooter...), its drawn part is its inputLegend. Read only.
    for key, v in pairs(frame) do
      if (not opts.footer or key == opts.footer) and type(v) == "table" and not v.GetObjectType and type(v.inputLegend) == "table" then
        quiet(v.inputLegend)
        opts.legends = opts.legends or {}
        opts.legends[v.inputLegend] = true
      end
    end
    -- one per page, in a list (the Legacy window)
    if not opts.footer and type(frame.footers) == "table" then
      for _, v in ipairs(frame.footers) do quiet(v.inputLegend) end
    end
  end
  apply()
  -- Blizzard builds its footer when its gamepad UI starts: look again on show
  frame:HookScript("OnShow", function() ns:SafeCall("Pad:dress", apply) end)
end

--------------------------------------------------------------------------
-- The one way in. spec.drive says who moves the focus:
--   "ours"      Shards does (Core/Walk.lua lists the options): anything Shards draws
--   "blizzard"  Blizzard's navigation does, where its own code has to do the work
--               (talents, Legacy, the bags' secure item buttons). Options: hints, actions,
--               keys, secure, close, when, footer, glow, noHintBar, closeButton,
--               fight (a window of ours opened in combat: Fight.lua)
-- own = true: a window of ours, not one of Blizzard's (B closes it with spec.close).
-- Nothing without a gamepad. Returns the walk with "ours".
--------------------------------------------------------------------------
function Pad:Attach(frame, spec)
  if not frame or not ns.Input:IsPad() then return nil end
  if spec.drive == "ours" then return self:Walk(frame, spec) end
  assert(spec.drive == "blizzard", 'Pad:Attach: drive is "ours" or "blizzard"')
  if spec.own then self:Window(frame, spec) else self:Dress(frame, spec) end
end
