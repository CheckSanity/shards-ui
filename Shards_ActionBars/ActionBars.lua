local ns = Shards -- the core's namespace (this file is part of a load-on-demand pack)

-- Action Bars — design board "Action bars".
-- Bars are defined by ROLE. Each role uses one of Blizzard's action pages, so
-- spells already placed and keybinds already set carry over:
--   Main      page 1 (+ stance / form / stealth pages)  ACTIONBUTTON1-12
--   Modifier  page 6  (Blizzard "Bottom Left")           MULTIACTIONBAR1BUTTON1-12
--   Utility   page 5  (Blizzard "Bottom Right")          MULTIACTIONBAR2BUTTON1-12
--   Extra 1   page 3  (Blizzard "Right")                 MULTIACTIONBAR3BUTTON1-12
--   Extra 2   page 4  (Blizzard "Right 2")               MULTIACTIONBAR4BUTTON1-12
--   Extra 3   page 2  (click only)
-- plus the Class bar (stances, forms, auras), Pet bar and Totem bar.

local L = ns.L
local ActionButton = ns.ActionButton
local function plain(v) return ns.Compat.Plain(v) end

local function barDefaults(extra)
  local d = { enabled = true, buttons = 12, spacing = 4, showKeybinds = true, showMacroNames = false,
    border = "framed", grow = "right", growV = "down", visibility = "always", visibilityCustom = "",
    showEmpty = true,              -- empty slots shown by default (can be hidden per bar)
    backdrop = "glass",            -- "glass": soft translucent plate behind the bar; "none"
    drawer = false, drawerDirection = "up", -- drawer: one launcher button opens the bar
    showCounts = true, fade = "never" } -- faded opacity: Core/Fade.lua (General, or the bar's own)
  for k, v in pairs(extra or {}) do d[k] = v end
  return d
end

--------------------------------------------------------------------------
-- Settings schema. Per-bar rows read and write db.bars[<bar picked in
-- "Bar">]; their "changed" test compares with the active template's value
-- (else the module default). The page re-reads every row after a change.
--------------------------------------------------------------------------

-- a row for one field of the bar being edited (M:BarValue / M:SetBarValue)
local function barRow(field, row)
  row.key = "bar." .. field
  row.get = function(m) return m:BarValue(field) end
  row.set = function(m, v) m:SetBarValue(field, v) end
  row.isDefault = function(m) return m:BarValue(field) == m:BarDefault(field) end
  row.reset = function(m) m:SetBarValue(field, m:BarDefault(field)) end
  return row
end

local function editedBar(m) return m.bars and m.bars[m:EditKey()] end
local function canBeDrawer(m) local bar = editedBar(m); return bar and bar.launcher ~= nil or false end
local TEXT_CHIPS = { { "showKeybinds", "Key binding" }, { "showMacroNames", "Macro name" }, { "showCounts", "Count" } }

-- per bar: "General" or the bar's own faded opacity
local FADE_SOURCE, FADE_OPACITY = ns.Fade.Rows({
  prefix = "bar.", desc = "How visible the bar stays while faded.",
  get = function(m, field) return m:BarValue(field) end,
  set = function(m, field, v) m:SetBarValue(field, v) end,
  show = function(m) return not m:BarValue("drawer") end,
  enable = function(m) return m:BarValue("fade") ~= "never" end })

local SETTINGS = {
  { section = "Layout", desc = "A template arranges every bar at once and applies right away. Undo brings your previous layout back.",
    custom = function(m, parent, width) return m:BuildTemplatePicker(parent, width) end },
  { key = "locked", type = "toggle", default = true, label = "Lock buttons",
    desc = "Spells can't be dragged off a button by accident. Hold Shift to drag one anyway." },

  { section = "Bars", desc = "Turn bars on or off. Size and look of a bar: in Edit Mode, click the bar." },
  { key = "editBar", type = "select", default = "main", label = "Bar", width = 220,
    desc = "The bar the switch below turns on or off. Names and numbers follow the game's key bindings.",
    options = function(m) return m:BarOptions() end,
    isDefault = function() return true end },
  barRow("enabled", { type = "toggle", label = "Show this bar",
    desc = "Off: the bar is hidden and its key bindings go back to the game." }),
  { section = "Bar", layout = "actionbar:", desc = "Changes show on screen right away." },
  barRow("buttons", { type = "range", label = "Buttons", min = 1, max = 12, step = 1,
    desc = "How many buttons the bar shows. The stance and pet bars hold up to 10, the totem bar 4." }),
  barRow("rows", { type = "range", label = "Rows", min = 1, max = 12, step = 1,
    desc = "The buttons are split over this many rows." }),
  barRow("size", { type = "range", label = "Button size", min = 20, max = 64, step = 1, unit = "px" }),
  { key = "bar.grow", type = "choice", label = "Fill direction",
    desc = "Where the first button sits and which way the rest follow.",
    options = { { "rd", "Right, down" }, { "ld", "Left, down" }, { "ru", "Right, up" }, { "lu", "Left, up" } },
    get = function(m) return m:GrowValue() end,
    set = function(m, v) m:SetGrowValue(v) end,
    isDefault = function(m)
      return m:BarValue("grow") == m:BarDefault("grow") and m:BarValue("growV") == m:BarDefault("growV")
    end,
    reset = function(m) m:SetBarValues({ grow = m:BarDefault("grow"), growV = m:BarDefault("growV") }) end },
  barRow("visibility", { type = "choice", label = "Visible",
    desc = "When the bar shows. Hidden bars keep working through their key bindings.",
    options = { { "always", "Always" }, { "combat", "In combat" }, { "target", "With a target" }, { "custom", "Custom" } },
    -- the pet bar follows "has a pet"; a drawer shows when opened
    show = function(m) return m:EditKey() ~= "pet" and not m:BarValue("drawer") end }),
  barRow("visibilityCustom", { type = "text", label = "Custom condition", width = 240, placeholder = "[mod:alt] show; hide",
    desc = "A macro condition that shows or hides the bar, such as [mod:alt] show; hide or [combat] show; hide. \"hide\" alone hides it for good.",
    show = function(m) return m:EditKey() ~= "pet" and not m:BarValue("drawer") and m:BarValue("visibility") == "custom" end }),
  barRow("drawer", { type = "toggle", label = "Drawer",
    desc = "The bar hides behind one launcher button and opens when you click it, also in combat.",
    show = canBeDrawer }),
  barRow("drawerDirection", { type = "choice", label = "Drawer opens",
    options = { { "up", "Up" }, { "down", "Down" }, { "left", "Left" }, { "right", "Right" } },
    show = function(m) return canBeDrawer(m) and m:BarValue("drawer") and true or false end }),
  barRow("fade", { type = "choice", label = "Fade",
    desc = "A faded bar comes back while the mouse is over it and for a moment after you use one of its buttons.",
    options = { { "never", "Never" }, { "hover", "Until hovered" }, { "combat", "Out of combat" } },
    show = function(m) return not m:BarValue("drawer") end }), -- an open drawer is never faded
  FADE_SOURCE, FADE_OPACITY,

  { section = "Look", layout = "actionbar:", desc = "Button frames, backdrop and labels of this bar." },
  barRow("border", { type = "choice", label = "Button frame",
    desc = "Thin: a hairline. Framed: a hairline with a soft inner shadow. Heavy: a deeper frame and shadow.",
    options = { { "thin", "Thin" }, { "framed", "Framed" }, { "heavy", "Heavy" } } }),
  { key = "bar.backdrop", type = "toggle", label = "Glass backdrop",
    desc = "A soft translucent plate behind the buttons, so the bar reads as one object.",
    get = function(m) return m:BarValue("backdrop") ~= "none" end,
    set = function(m, v) m:SetBarValue("backdrop", v and "glass" or "none") end,
    isDefault = function(m) return m:BarValue("backdrop") == m:BarDefault("backdrop") end,
    reset = function(m) m:SetBarValue("backdrop", m:BarDefault("backdrop")) end },
  barRow("spacing", { type = "range", label = "Spacing", min = 0, max = 16, step = 1, unit = "px",
    desc = "Gap between buttons." }),
  barRow("showEmpty", { type = "toggle", label = "Empty slots",
    desc = "Show buttons with nothing on them. Hidden, they still appear while you drag a spell or edit the layout." }),
  { key = "bar.text", type = "chips", label = "Button text", items = TEXT_CHIPS,
    desc = "Text drawn on the buttons: the key binding, a macro's name and item counts or charges.",
    get = function(m, key) return m:BarValue(key) end,
    set = function(m, v, key) m:SetBarValue(key, v) end,
    isDefault = function(m, key)
      for _, it in ipairs(TEXT_CHIPS) do
        if (not key or key == it[1]) and m:BarValue(it[1]) ~= m:BarDefault(it[1]) then return false end
      end
      return true
    end,
    reset = function(m, key)
      local values = {}
      for _, it in ipairs(TEXT_CHIPS) do
        if not key or key == it[1] then values[it[1]] = m:BarDefault(it[1]) end
      end
      m:SetBarValues(values)
    end },
  { type = "button", label = "Same look everywhere", button = "Apply look to all bars",
    desc = "Copies this bar's frame, backdrop, spacing, empty slots and text to every other bar.",
    func = function(m) m:ApplyLookToAll() end },

  { section = "Behaviour" },
  { key = "pageFlash", type = "toggle", default = true, label = "Page change flash",
    desc = "A short flash and the page name over Action Bar 1 when it changes page (stance, form, stealth, Shift + wheel)." },
  { key = "drawerCloseOnUse", type = "toggle", default = true, label = "Drawers close after use",
    desc = "A drawer closes once you click one of its buttons. Off: it stays open until you click elsewhere, move away for 3 seconds or a fight starts." },
  { key = "combatTooltips", type = "choice", default = "DELAY", label = "Tooltips in combat",
    desc = "Delayed: a button's tooltip waits twice as long while you fight, so moving over the bars shows nothing. Hold Alt: only while Alt is held. Off: none until the fight ends.",
    options = { { "DELAY", "Delayed" }, { "ALT", "Hold Alt" }, { "OFF", "Off" } } },

  { section = "Blizzard" },
  { key = "hideBlizzard", type = "toggle", default = true, reload = true, label = "Hide Blizzard's bars",
    desc = "Hides the game's action, stance and pet bars and their art. The menu buttons and XP bar go with them while Top Strip is on, the bag buttons while Bags is on." },
  { key = "countdownForCooldowns", cvar = "countdownForCooldowns", type = "toggle", label = "Cooldown numbers",
    desc = "Seconds left on buttons that are cooling down. The same switch as the game's \"Show Numbers for Cooldowns\".",
    show = function() return ns.CVars:Exists("countdownForCooldowns") end,
    apply = function() ActionButton.UpdateAll() end },
}

local M = ns:NewModule("ActionBars", {
  settings = SETTINGS,
  defaults = {
    template = "standard", -- last applied layout template (see TEMPLATES)
    bars = {
      main = barDefaults(),
      modifier = barDefaults(),
      utility = barDefaults({ fade = "hover" }),
      extra1 = barDefaults({ drawer = true, drawerDirection = "up" }),
      extra2 = barDefaults({ drawer = true, drawerDirection = "up" }),
      extra3 = barDefaults({ enabled = false, fade = "hover" }),
      class = barDefaults({ buttons = 10, fade = "hover" }), -- faded until hover
      pet = barDefaults({ buttons = 10, fade = "hover" }), -- faded until hover
      totems = barDefaults({ buttons = 4 }),
    },
  },
  -- sizes per layout preset (DESIGN.md / board "Action bars": Main 44, Modifier 40, Utility 30…)
  presets = {
    desktop = { bars = {
      main = { size = 44, rows = 1 }, modifier = { size = 40, rows = 1 }, utility = { size = 30, rows = 1 },
      extra1 = { size = 30, rows = 3 }, extra2 = { size = 30, rows = 3 }, extra3 = { size = 30, rows = 1 },
      class = { size = 28, rows = 1 }, pet = { size = 26, rows = 1 }, totems = { size = 28, rows = 1 },
    } },
    handheld = { bars = {
      main = { size = 48, rows = 1 }, modifier = { size = 44, rows = 1 }, utility = { size = 34, rows = 1 },
      extra1 = { size = 32, rows = 3 }, extra2 = { size = 32, rows = 3 }, extra3 = { size = 32, rows = 1 },
      class = { size = 30, rows = 1 }, pet = { size = 28, rows = 1 }, totems = { size = 30, rows = 1 },
    } },
  },
})

-- Standard template positions (x from the screen centre, y from the bottom)
local POINTS = {
  desktop = {
    utility  = { "BOTTOM", "BOTTOM", 0, 14 },
    main     = { "BOTTOM", "BOTTOM", 0, 50 },
    modifier = { "BOTTOM", "BOTTOM", 0, 100 },
    class    = { "BOTTOMLEFT", "BOTTOM", -262, 146 },
    pet      = { "BOTTOMRIGHT", "BOTTOM", 262, 146 },
    totems   = { "BOTTOMRIGHT", "BOTTOM", 262, 146 },
    extra1   = { "BOTTOMRIGHT", "BOTTOM", -300, 50 }, -- drawer launchers just left of the Main row: drawers open into free space
    extra2   = { "BOTTOMRIGHT", "BOTTOM", -344, 50 },
    extra3   = { "BOTTOMLEFT", "BOTTOM", 214, 14 },
  },
  handheld = {
    utility  = { "BOTTOM", "BOTTOM", 0, 14 },
    main     = { "BOTTOM", "BOTTOM", 0, 54 },
    modifier = { "BOTTOM", "BOTTOM", 0, 108 },
    class    = { "BOTTOMLEFT", "BOTTOM", -288, 158 },
    pet      = { "BOTTOMRIGHT", "BOTTOM", 288, 158 },
    totems   = { "BOTTOMRIGHT", "BOTTOM", 288, 158 },
    extra1   = { "BOTTOMRIGHT", "BOTTOM", -322, 54 }, -- drawer launchers just left of the Main row: drawers open into free space
    extra2   = { "BOTTOMRIGHT", "BOTTOM", -366, 54 },
    extra3   = { "BOTTOMLEFT", "BOTTOM", 236, 14 },
  },
}

-- Names follow Blizzard's Edit Mode: Action Bar 1 (main) to Action Bar 8, the
-- same numbers its key bindings use, so you always know which bar you edit.

-- Newer clients have three more bars (Blizzard's bars 6-8: pages 13-15).
local HAS_BARS_6_8 = _G.MultiBar5 ~= nil

local ACTION_BARS = {
  { key = "main", label = "Action Bar 1", page = 1, binding = "ACTIONBUTTON", paging = true },
  { key = "modifier", label = "Action Bar 2", page = 6, binding = "MULTIACTIONBAR1BUTTON", toggle = 1 },
  { key = "utility", label = "Action Bar 3", page = 5, binding = "MULTIACTIONBAR2BUTTON", toggle = 2 },
  { key = "extra1", label = "Action Bar 4", page = 3, binding = "MULTIACTIONBAR3BUTTON", toggle = 3 },
  { key = "extra2", label = "Action Bar 5", page = 4, binding = "MULTIACTIONBAR4BUTTON", toggle = 4 },
}
if HAS_BARS_6_8 then
  for n = 5, 7 do
    table.insert(ACTION_BARS, { key = "bar" .. (n + 1), label = "Action Bar " .. (n + 1),
      page = n + 8, binding = "MULTIACTIONBAR" .. n .. "BUTTON", toggle = n })
  end
end
table.insert(ACTION_BARS, { key = "extra3", label = "Action Bar 1 · page 2", page = 2 }) -- no keys of its own

-- labels by key, for the settings list
local BAR_LABEL = { class = "Stance Bar", pet = "Pet Bar", totems = "Totem Bar" }
for _, info in ipairs(ACTION_BARS) do BAR_LABEL[info.key] = info.label end

if HAS_BARS_6_8 then -- off by default; vertical columns at the right edge when turned on
  for n = 6, 8 do
    local key = "bar" .. n
    M.defaults.bars[key] = barDefaults({ enabled = false })
    for preset, p in pairs(M.presets or {}) do
      if p.bars then p.bars[key] = { size = preset == "handheld" and 32 or 30, rows = 12 } end -- columns
    end
    -- Blizzard's classic spot: columns at the right edge (6 outermost), free in every layout
    for preset, pts in pairs(POINTS) do
      local step = preset == "handheld" and 40 or 38
      pts[key] = { "RIGHT", "RIGHT", -8 - (n - 6) * step, 0 }
    end
  end
end

-- Main bar paging, same pages as Blizzard: stances / forms / stealth use
-- bonus bars 1-4 (pages 7-10), possess uses bonus bar 5 (page 11); Shift +
-- mouse wheel / Shift + number paging ([bar:n]) still works.
local PAGE_DRIVER = "[bonusbar:5] 11; [bar:2] 2; [bar:3] 3; [bar:4] 4; [bar:5] 5; [bar:6] 6; "
  .. "[bonusbar:1] 7; [bonusbar:2] 8; [bonusbar:3] 9; [bonusbar:4] 10; 1" -- Blizzard order: manual paging wins

-- Run fn after combat, at most once per key: some events fire many times
-- during a fight and would otherwise pile up in the queue.
function M:Defer(key, fn)
  self.pending = self.pending or {}
  if self.pending[key] then return end
  self.pending[key] = true
  ns:RunAfterCombat(function()
    self.pending[key] = nil
    fn()
  end)
end

--------------------------------------------------------------------------
-- Bar object (insecure helpers on a secure header)
--------------------------------------------------------------------------

local Bar = {}

-- Grid layout from settings. Protected (Show/Hide/size of secure frames):
-- only out of combat.
function Bar:Layout()
  if InCombatLockdown() then
    M:Defer("layout:" .. self.key, function() self:Layout() end)
    return
  end
  local db = self.db
  local size, spacing = db.size or 36, db.spacing or 4
  local count = math.min(self.visibleCount or db.buttons or 12, #self.buttons)
  local rows = math.max(1, math.min(db.rows or 1, count))
  local cols = math.max(1, math.ceil(count / rows))
  for i, b in ipairs(self.buttons) do
    if i <= count then
      local col, row = (i - 1) % cols, math.floor((i - 1) / cols)
      if db.grow == "left" then col = cols - 1 - col end
      if db.growV == "up" then row = rows - 1 - row end
      b:ClearAllPoints()
      b:SetPoint("TOPLEFT", self, "TOPLEFT", col * (size + spacing), -row * (size + spacing))
      ActionButton.Style(b, size, db)
      b:Show()
    else
      b:Hide()
    end
  end
  local w = cols * size + (cols - 1) * spacing
  local h = rows * size + (rows - 1) * spacing
  self:SetSize(math.max(w, 1), math.max(h, 1))
  if self.plate then
    local drawer = self.launcher and db.drawer and true or false
    self.plate:SetShown((drawer or db.backdrop ~= "none") and count > 0)
    self.plate.solid:SetShown(drawer)
    self.plate.shadow:SetShown(drawer)
  end
  ns.Movers:UpdateSize("actionbar:" .. self.key)
  self:ApplyVisibility()
  self:ApplyFade()
end

-- Fade: "never", "hover" (faded until the mouse is over it), "combat"
-- (faded out of combat unless hovered). Alpha is not protected: safe in combat.
-- Visibility: always, in combat, with a target, or a custom macro condition
-- such as "[mod:alt] show; hide". Secure state driver, so it works in combat.
local VISIBILITY = { combat = "[combat] show; hide", target = "[@target,exists] show; hide" }

--------------------------------------------------------------------------
-- Drawer mode: the bar hides behind one launcher button. Clicking the
-- launcher opens / closes it through a secure snippet (works in combat);
-- using any button closes it again. The mover then moves the launcher and
-- the bar opens next to it (up / down / left / right).
--------------------------------------------------------------------------

local DRAWER_ICON = [[Interface\Icons\INV_Misc_Bag_08]]
-- drawer arrow: Blizzard's right-pointing chat arrow, rotated (no glyphs: not in the font)
local DRAWER_ARROW_TEX = [[Interface\ChatFrame\ChatFrameExpandArrow]]
local DRAWER_ARROW_ROT = { right = 0, up = math.pi / 2, left = math.pi, down = -math.pi / 2 }

function Bar:CreateLauncher()
  local l = CreateFrame("Button", self:GetName() .. "Launcher", UIParent, "SecureHandlerClickTemplate")
  l:SetSize(36, 36)
  l:SetFrameStrata("LOW")
  l:RegisterForClicks("AnyUp")
  l:SetFrameRef("bar", self)
  l:SetAttribute("_onclick", [[
    local bar = self:GetFrameRef("bar")
    if bar:IsShown() then bar:Hide() else bar:Show() end
  ]])
  for _, b in ipairs(self.buttons) do
    -- close after use, on mouse RELEASE: with "cast on key down" the press
    -- already fires the button, and closing then would make dragging off a
    -- drawer impossible. Not while dragging / placing (cursor busy), not with
    -- a modifier held (Shift-drag), not in combat (the launcher closes it).
    b:HookScript("OnMouseDown", function(btn) btn.pressBusy = GetCursorInfo() ~= nil end) -- a drop by click
    b:HookScript("OnMouseUp", function(btn, mouse)
      if M.db.drawerCloseOnUse == false then return end -- setting: drawers stay open after use
      if mouse ~= "LeftButton" and mouse ~= "RightButton" then return end
      if btn.pressBusy or GetCursorInfo() or IsModifierKeyDown() or not btn:IsMouseOver() then return end
      C_Timer.After(0.05, function()
        if l:GetAttribute("isdrawer") and not InCombatLockdown() and not GetCursorInfo() then self:Hide() end
      end)
    end)
  end

  local bg = l:CreateTexture(nil, "BACKGROUND")
  bg:SetAllPoints()
  local vr, vg, vb = ns.Theme:Color("void")
  bg:SetColorTexture(vr, vg, vb, 0.78)
  ns.Theme:CreateShadow(l, 1)
  l.icon = l:CreateTexture(nil, "ARTWORK")
  l.icon:SetPoint("TOPLEFT", 1, -1)
  l.icon:SetPoint("BOTTOMRIGHT", -1, 1)
  l.icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
  l.arrowBg = l:CreateTexture(nil, "OVERLAY", nil, 1)
  l.arrowBg:SetSize(14, 14)
  l.arrowBg:SetPoint("BOTTOMRIGHT", -1, 1)
  l.arrowBg:SetColorTexture(0, 0, 0, 0.7)
  l.arrow = l:CreateTexture(nil, "OVERLAY", nil, 2)
  l.arrow:SetTexture(DRAWER_ARROW_TEX)
  l.arrow:SetSize(12, 12)
  l.arrow:SetPoint("CENTER", l.arrowBg, "CENTER")
  local hl = l:CreateTexture(nil, "HIGHLIGHT")
  hl:SetAllPoints()
  hl:SetColorTexture(1, 1, 1, 0.09)
  l:SetScript("OnEnter", function(btn)
    GameTooltip:SetOwner(btn, "ANCHOR_LEFT")
    GameTooltip:SetText(self.label)
    GameTooltip:AddLine("Click to open", 0.7, 0.7, 0.7)
    GameTooltip:Show()
  end)
  l:SetScript("OnLeave", function() GameTooltip:Hide() end)
  l:Hide()
  self.launcher = l
  -- open / closed (also from the secure click, in combat): turn the arrow
  self:HookScript("OnShow", function() self:UpdateLauncherIcon() end)
  self:HookScript("OnHide", function() self:UpdateLauncherIcon() end)
end

-- Launcher icon: the first spell on the bar, else a bag.
function Bar:UpdateLauncherIcon()
  local l = self.launcher
  if not l then return end
  local icon
  for _, b in ipairs(self.buttons) do
    icon = b.kind == "action" and b.action and C_ActionBar.GetActionTexture(b.action) -- (a hidden button isn't drawn)
    if icon then break end
  end
  l.icon:SetTexture(icon or DRAWER_ICON)
  -- the arrow points where the drawer opens; while open it turns round (points back: "close")
  local rot = DRAWER_ARROW_ROT[self.db.drawerDirection or "up"] or 0
  if self:IsShown() then rot = rot + math.pi end
  if l.arrow.SetRotation then l.arrow:SetRotation(rot) end
end

-- Anchor bar / launcher for the current mode (out of combat).
function Bar:ApplyDrawer()
  local l = self.launcher
  local mover = ns.Movers.list["actionbar:" .. self.key]
  local drawer = l and self.db.drawer and self.db.enabled
  -- tells the secure close-after-use hook whether this bar is a drawer right now
  -- (not while editing: then the drawer stays open so it can be filled)
  if l then l:SetAttribute("isdrawer", (drawer and not ns.Movers.unlocked) and true or false) end
  self:ClearAllPoints()
  if drawer then
    l:ClearAllPoints()
    if mover then
      l:SetPoint("CENTER", mover, "CENTER")
      mover.target = l
    end
    l:Show()
    self:SetFrameStrata("MEDIUM") -- an open drawer sits above the other bars
    local dir = self.db.drawerDirection or "up"
    if dir == "left" then self:SetPoint("RIGHT", l, "LEFT", -6, 0)
    elseif dir == "right" then self:SetPoint("LEFT", l, "RIGHT", 6, 0)
    else
      -- up / down: grow away from the screen centre so the drawer never covers the bars
      local cx = mover and mover:GetCenter()
      local leftSide = cx and cx < UIParent:GetWidth() / 2
      local edge = leftSide and "RIGHT" or "LEFT"
      if dir == "down" then self:SetPoint("TOP" .. edge, l, "BOTTOM" .. edge, 0, -6)
      else self:SetPoint("BOTTOM" .. edge, l, "TOP" .. edge, 0, 6) end
    end
    self:UpdateLauncherIcon()
  else
    if l then l:Hide() end
    self:SetFrameStrata("LOW")
    if mover then
      self:SetPoint("CENTER", mover, "CENTER")
      mover.target = self
    end
  end
  if mover then ns.Movers:UpdateSize("actionbar:" .. self.key) end
  return drawer
end

function Bar:ApplyVisibility()
  if InCombatLockdown() then
    -- e.g. Edit Mode closed by combat: re-apply once combat ends
    M:Defer("vis:" .. self.key, function() self:ApplyVisibility() end)
    return
  end
  -- turned off: hidden, keys unbound (see M:UpdateBindings), mover hidden
  if not self.db.enabled then
    RegisterStateDriver(self, "visibility", "hide")
    if self.launcher then self.launcher:Hide() end
    ns.Movers:SetDisabled("actionbar:" .. self.key, true)
    return
  end
  -- Blizzard's gamepad UI with our Gamepad Bars: Action Bar 1-8 step aside (they
  -- keep their key bindings), and so do the class and pet bars - stances and the
  -- pet live on the gamepad bars and their class-action buttons. Totems stay.
  local pad = ns:IsModuleActive("GamepadBars") and ns:GetModule("GamepadBars")
  if (self.isActionBar or self.key == "class" or self.key == "pet") and pad and pad:ReplacesDesktopBars() then
    RegisterStateDriver(self, "visibility", "hide")
    if self.launcher then self.launcher:Hide() end
    ns.Movers:SetDisabled("actionbar:" .. self.key, true)
    return
  end
  ns.Movers:SetDisabled("actionbar:" .. self.key, false)
  if self:ApplyDrawer() then
    -- drawer: closed by default, open while editing so it can be filled
    UnregisterStateDriver(self, "visibility")
    if ns.Movers.unlocked then self:Show() else self:Hide() end
    return
  end
  if self.key == "pet" then
    -- the pet bar follows "has a pet"; shown while editing so it can be placed
    RegisterStateDriver(self, "visibility", ns.Movers.unlocked and "show" or "[@pet,exists] show; hide")
    return
  end
  if self.key == "class" and (self.visibleCount or 0) == 0 then
    UnregisterStateDriver(self, "visibility")
    self:Hide()
    return
  end
  local mode = self.db.visibility or "always"
  local cond = VISIBILITY[mode]
  if mode == "custom" and (self.db.visibilityCustom or "") ~= "" then cond = self.db.visibilityCustom end
  if cond and not ns.Movers.unlocked then
    if not pcall(RegisterStateDriver, self, "visibility", cond) then
      UnregisterStateDriver(self, "visibility")
      self:Show()
    end
  else
    UnregisterStateDriver(self, "visibility")
    self:Show()
  end
end

-- Fade, smoothly: an insecure helper frame eases the bar's alpha towards a
-- target (0.15 s in, 0.35 s out). Hover is read from the mouse position every
-- frame instead of button enter/leave events, so moving between buttons or
-- over the gaps never flickers. Alpha is not protected: works in combat.
local FADE_IN, FADE_OUT = 0.15, 0.35
local LEAVE_DELAY = 0.4  -- stay visible a moment after the mouse leaves
local REVEAL_TIME = 1.5  -- shown this long after one of the bar's buttons is used

function Bar:TargetAlpha()
  local mode = self.db.fade or "never"
  local now = GetTime()
  local full = mode == "never" or ns.Movers.unlocked or self.db.drawer -- an opened drawer is never faded
    or (self.hoverUntil and now < self.hoverUntil)
    or (self.revealUntil and now < self.revealUntil)
    or (mode == "combat" and (M.inCombat or InCombatLockdown()))
  return full and 1 or ns.Fade:Alpha(self.db)
end

local function faderOnUpdate(fader, elapsed)
  local bar = fader.bar
  if bar:IsMouseOver(4, -4, -4, 4) then bar.hoverUntil = GetTime() + LEAVE_DELAY end
  local target = bar:TargetAlpha()
  local current = bar:GetAlpha()
  if math.abs(current - target) < 0.01 then
    if current ~= target then bar:SetAlpha(target) end
    return
  end
  local step = elapsed / (target > current and FADE_IN or FADE_OUT)
  if target > current then
    bar:SetAlpha(math.min(target, current + step))
  else
    bar:SetAlpha(math.max(target, current - step))
  end
end

function Bar:ApplyFade()
  if not self.fader then
    self.fader = CreateFrame("Frame", nil, UIParent) -- insecure: scripts allowed in combat
    self.fader.bar = self
  end
  if (self.db.fade or "never") == "never" then
    self.fader:SetScript("OnUpdate", nil)
    self:SetAlpha(1)
  else
    self.fader:SetScript("OnUpdate", faderOnUpdate)
  end
end

function Bar:Reveal()
  self.revealUntil = GetTime() + REVEAL_TIME
end

-- kept for ActionButton's enter/leave hooks; hover itself is polled above
function Bar:OnButtonEnter() self.hoverUntil = GetTime() + LEAVE_DELAY end
function Bar:OnButtonLeave() end

-- "Cat · page 7": short white flash + label when the Main page changes
function Bar:ShowPageChange(page)
  page = tonumber(page)
  if not page or page == 1 or page == self.lastPage then
    self.lastPage = page
    return
  end
  self.lastPage = page
  if M.db.pageFlash == false then return end
  local label = "Page " .. page
  local form = GetShapeshiftForm and plain(GetShapeshiftForm())
  if form and form > 0 then
    local _, _, _, spellID = GetShapeshiftFormInfo(form)
    local name
    if plain(spellID) then name = plain(C_Spell.GetSpellName(spellID)) end
    if name then label = name .. " · page " .. page end
  end
  self.pageLabel:SetText(label)
  self.pageLabel:SetAlpha(1)
  self.flash:SetColor("focus", 0.9)
  self.flashStart = GetTime()
  -- runs on the (insecure) flash frame: script changes on the secure header could be blocked in combat
  local bar = self
  self.flash:SetScript("OnUpdate", function()
    local t = GetTime() - bar.flashStart
    bar.flash:SetAlpha(math.max(0, 1 - t / 0.6))
    if t > 1.5 then bar.pageLabel:SetAlpha(math.max(0, 1 - (t - 1.5) / 0.5)) end
    if t > 2 then
      bar.flash:Hide()
      bar.pageLabel:SetText("")
      bar.flash:SetScript("OnUpdate", nil)
    end
  end)
end



local function createBar(key, label, template)
  local bar = CreateFrame("Frame", "Shards" .. key:gsub("^%l", string.upper) .. "Bar", UIParent, template or "SecureHandlerStateTemplate")
  Mixin(bar, Bar)
  bar.key = key
  bar.label = label
  bar.buttons = {}
  bar:SetFrameStrata("LOW")
  bar:SetSize(1, 1)
  bar:CreatePlate()
  return bar
end

-- "Glass" backdrop: a soft translucent plate behind the buttons, slightly
-- lighter at the top, with a faint top highlight and a shadow, so a bar reads
-- as one modern object. Insecure child frame below the buttons.
local PLATE_PAD = 3

function Bar:CreatePlate()
  local p = CreateFrame("Frame", nil, self)
  p:SetFrameLevel(math.max(0, self:GetFrameLevel()))
  p:SetPoint("TOPLEFT", -PLATE_PAD, PLATE_PAD)
  p:SetPoint("BOTTOMRIGHT", PLATE_PAD, -PLATE_PAD)
  local bg = p:CreateTexture(nil, "BACKGROUND")
  bg:SetAllPoints()
  bg:SetTexture(ns.Theme.media.flat)
  local r, g, b = ns.Theme:Color("raised") -- a lifted charcoal, not black
  if CreateColor and bg.SetGradient and pcall(bg.SetGradient, bg, "VERTICAL",
      CreateColor(r, g, b, 0.34), CreateColor(r + 0.04, g + 0.04, b + 0.04, 0.44)) then
    -- gradient: darker at the bottom, a touch lighter at the top
  else
    bg:SetColorTexture(r, g, b, 0.4)
  end
  local top = p:CreateTexture(nil, "BORDER")
  top:SetPoint("TOPLEFT")
  top:SetPoint("TOPRIGHT")
  top:SetHeight(1)
  top:SetColorTexture(1, 1, 1, 0.06)
  -- drawers: always a darker, solid panel with a shadow, like a dropdown (not a setting)
  p.solid = p:CreateTexture(nil, "BACKGROUND", nil, 1)
  p.solid:SetAllPoints()
  local sr, sg, sb = ns.Theme:Color("panel")
  p.solid:SetColorTexture(sr, sg, sb, 0.96)
  p.solid:Hide()
  ns.Theme:CreateShadow(p, 3)
  p.shadow:Hide()
  p:Hide()
  self.plate = p
end

--------------------------------------------------------------------------
-- Bars
--------------------------------------------------------------------------

function M:CreateActionBar(info)
  local bar = createBar(info.key, info.label)
  bar.db = self.db.bars[info.key]
  bar.binding = info.binding
  bar.isActionBar = true -- Action Bar 1-8 (not the class, pet or totem bar)
  local base = (info.page - 1) * 12
  local prefix = "Shards" .. info.key:gsub("^%l", string.upper) .. "Button"
  for i = 1, 12 do
    local b = ActionButton:Create(prefix .. i, bar, { slot = i, action = base + i, size = bar.db.size })
    if info.binding then b.bindingCommand = info.binding .. i end
    if info.paging then
      -- secure: recompute the action when the page changes (works in combat)
      b:SetAttribute("_childupdate-page", [[
        local slot = self:GetAttribute("slot")
        self:SetAttribute("action", (tonumber(message) - 1) * 12 + slot)
      ]])
    end
    bar.buttons[i] = b
  end
  if info.paging then
    bar:SetAttribute("_onstate-page", [[
      self:SetAttribute("page", newstate)
      control:ChildUpdate("page", newstate)
    ]])
    RegisterStateDriver(bar, "page", PAGE_DRIVER)
    bar.flash = ns.Theme:CreateRing(bar)
    bar.pageLabel = ns.Theme:CreateFontString(bar, 12, "OVERLAY", "OUTLINE")
    bar.pageLabel:SetPoint("BOTTOMLEFT", bar, "TOPLEFT", 0, 4)
    bar:HookScript("OnAttributeChanged", function(self, attr, value)
      if attr == "page" then ns:SafeCall("ActionBars:page", self.ShowPageChange, self, value) end
    end)
  end
  if info.key ~= "main" then bar:CreateLauncher() end -- any bar but Main can be a drawer
  return bar
end

-- Class bar: stances, forms, paladin auras, shadowform, ghost wolf.
function M:CreateClassBar()
  local bar = createBar("class", "Stance Bar")
  bar.db = self.db.bars.class
  bar.binding = "SHAPESHIFTBUTTON"
  for i = 1, 10 do
    local b = ActionButton:Create("ShardsClassButton" .. i, bar, { kind = "spell", size = bar.db.size })
    b.formIndex = i
    b.bindingCommand = "SHAPESHIFTBUTTON" .. i
    bar.buttons[i] = b
  end
  bar.visibleCount = 0
  return bar
end

-- Point each class button at its form's spell (out of combat only).
-- Stance Bar fallback for classes whose "stances" are buffs (rank 1 IDs; the
-- name finds every rank). Only spells you know are shown.
local CLASS_SPELLS = {
  HUNTER = { 13163, 13165, 5118, 13159, 13161, 20043, 34074 }, -- Monkey, Hawk, Cheetah, Pack, Beast, Wild, Viper
  PALADIN = { 465, 7294, 19746, 19876, 19888, 19891, 20218 },  -- auras, if the client has no paladin forms
}

local function spellName(id)
  return plain(C_Spell.GetSpellName(id))
end

local function knownSpellNames()
  local known = {}
  for i = 1, 1000 do
    local name = plain((C_SpellBook.GetSpellBookItemName(i, Enum.SpellBookSpellBank.Player)))
    if not name then break end
    known[name] = true
  end
  return known
end

function M:ClassSpells()
  local _, class = UnitClass("player")
  local ids = CLASS_SPELLS[class]
  if not ids then return {} end
  local known, list = knownSpellNames(), {}
  for _, id in ipairs(ids) do
    local name = spellName(id)
    if name and known[name] then list[#list + 1] = { id = id, name = name } end
  end
  return list
end

function M:UpdateForms()
  local bar = self.bars.class
  if not bar then self:UpdateBindings() return end
  if InCombatLockdown() then
    self:Defer("forms", function() self:UpdateForms() end)
    return
  end
  local n = plain(GetNumShapeshiftForms()) or 0
  for i = 1, n do
    local _, _, _, spellID = GetShapeshiftFormInfo(i)
    local b = bar.buttons[i]
    b.spellOnly = false
    b:SetAttribute("type", "spell")
    b:SetAttribute("spell", plain(spellID))
  end
  -- no stances / forms (hunters; paladins on some clients): their aspects or
  -- auras are plain buffs to the game, so take the known ones from the spellbook
  local list = n == 0 and self:ClassSpells() or {}
  for i, s in ipairs(list) do
    local b = bar.buttons[i]
    if b then
      b.spellOnly, b.spellID, b.spellName = true, s.id, s.name
      b:SetAttribute("type", "spell")
      b:SetAttribute("spell", s.name) -- by name: casts the highest rank you know
    end
  end
  bar.visibleCount = math.min(n > 0 and n or #list, bar.db.buttons or 10)
  bar:SetShown(bar.visibleCount > 0)
  bar:Layout()
  ActionButton.UpdateAll("spell")
  self:UpdateBindings() -- class bar keys follow the number of forms
end

function M:CreatePetBar()
  local bar = createBar("pet", "Pet Bar")
  bar.db = self.db.bars.pet
  bar.binding = "BONUSACTIONBUTTON"
  for i = 1, 10 do
    local b = ActionButton:Create("ShardsPetButton" .. i, bar, { kind = "pet", size = bar.db.size })
    b:SetAttribute("type", "pet")
    b:SetAttribute("action", i)
    b.petIndex = i
    b.bindingCommand = "BONUSACTIONBUTTON" .. i
    bar.buttons[i] = b
  end
  -- visibility driver set in Bar:ApplyVisibility ([@pet,exists], or hide when off)
  return bar
end

-- Right-click toggles autocast (like Blizzard's pet bar): a secure macro per
-- button, set out of combat whenever the pet's abilities change.
function M:UpdatePetAutocast()
  local bar = self.bars and self.bars.pet
  if not bar then return end
  if InCombatLockdown() then
    self:Defer("petAutocast", function() self:UpdatePetAutocast() end)
    return
  end
  for i, b in ipairs(bar.buttons) do
    local name, _, isToken, _, autoCastAllowed = GetPetActionInfo(i)
    name = plain(name)
    if plain(autoCastAllowed) and not plain(isToken) and type(name) == "string" then
      b:SetAttribute("type2", "macro")
      b:SetAttribute("macrotext2", "/petautocasttoggle " .. name)
    else
      b:SetAttribute("type2", nil)
      b:SetAttribute("macrotext2", nil)
    end
  end
end

-- Totems (shaman): earth, fire, water, air; right-click destroys.
local TOTEM_ORDER = { 2, 1, 3, 4 } -- Blizzard slots: 1 fire, 2 earth, 3 water, 4 air
function M:CreateTotemBar()
  local bar = createBar("totems", "Totem Bar")
  bar.db = self.db.bars.totems
  for i, slot in ipairs(TOTEM_ORDER) do
    local b = ActionButton:Create("ShardsTotemButton" .. i, bar, { kind = "totem", size = bar.db.size })
    b.totemSlot = slot
    b:SetAttribute("type2", "destroytotem")
    b:SetAttribute("totem-slot", slot)
    bar.buttons[i] = b
  end
  return bar
end

--------------------------------------------------------------------------
-- Keybinds: Blizzard's binding commands click our buttons
--------------------------------------------------------------------------

local bindOwner -- created on first use (no frames at file scope)

function M:UpdateBindings()
  if InCombatLockdown() then
    self:Defer("bindings", function() self:UpdateBindings() end)
    return
  end
  bindOwner = bindOwner or CreateFrame("Frame")
  ClearOverrideBindings(bindOwner)
  for _, bar in pairs(self.bars) do
    if bar.binding and bar.db.enabled then
      local shown = bar.visibleCount or bar.db.buttons or #bar.buttons -- no keys for hidden buttons
      for i, b in ipairs(bar.buttons) do
        if i > shown then break end
        local keys = { GetBindingKey(bar.binding .. i) }
        for _, key in ipairs(keys) do
          SetOverrideBindingClick(bindOwner, false, key, b:GetName(), "Keybind") -- see ActionButton: Shift + mouse = pick up only
        end
      end
    end
  end
  ActionButton.Queue("hotkey")
end

--------------------------------------------------------------------------
-- Blizzard's bottom bar: the action bars and their art are hidden. The micro
-- menu and the XP / reputation bars are hidden only while Top Strip (which
-- replaces them) is on, the bag buttons only while Bags is on.
-- On clients where those live inside MainMenuBar (Classic: micro buttons,
-- bag slots and the XP bar are its children) they go with it whatever the
-- other modules do.
--------------------------------------------------------------------------

local hidden -- parent for Blizzard frames we hide; created on first use

local BLIZZARD_CONTAINERS = {
  "MainMenuBar", "MainMenuBarArtFrame", "MainMenuBarArtFrameBackground", "MultiBarBottomLeft",
  "MultiBarBottomRight", "MultiBarLeft", "MultiBarRight", "StanceBarFrame", "ShapeshiftBarFrame",
  "PetActionBarFrame", "PossessBarFrame", "MultiCastActionBarFrame", "MultiBar5", "MultiBar6", "MultiBar7",
  -- Edit Mode clients name these differently; their empty frames sit low on the
  -- screen and could catch the mouse over our bars
  "StanceBar", "PetActionBar", "PossessActionBar", "MainActionBar", "MainMenuBarManager",
}
-- replaced by Top Strip
local MICRO_CONTAINERS = { "MicroButtonAndBagsBar", "MicroMenuContainer" }
-- Not the Main / Secondary StatusTrackingBarContainer: they are children of
-- StatusTrackingBarManager and go with it. Reparented, their UpdateShownState
-- calls GetParent():CheckForLayoutChange() on our frame and errors, which
-- aborts Blizzard's Edit Mode setup (RefreshStatusTrackingBar2), so nothing
-- after it runs: the cooldown viewers never become movable.
local STATUS_BARS = {
  "MainMenuExpBar", "ReputationWatchBar", "MainMenuBarMaxLevelBar", "StatusTrackingBarManager",
}
-- replaced by Bags
local BAG_CONTAINERS = { "BagsBar" }
local BLIZZARD_BUTTONS = {
  { "ActionButton", 12 }, { "MultiBarBottomLeftButton", 12 }, { "MultiBarBottomRightButton", 12 },
  { "MultiBarRightButton", 12 }, { "MultiBarLeftButton", 12 }, { "StanceButton", 10 },
  { "ShapeshiftButton", 10 }, { "PetActionButton", 10 }, { "PossessButton", 2 },
  { "MultiBar5Button", 12 }, { "MultiBar6Button", 12 }, { "MultiBar7Button", 12 },
}

local function hideFrame(frame)
  if not frame then return end
  if not hidden then
    hidden = CreateFrame("Frame")
    hidden:Hide()
  end
  frame:SetParent(hidden)
  frame:Hide()
end

-- Edit Mode bars (MainActionBar, MultiBar*, StanceBar, PetActionBar...) are never
-- hidden or reparented: their Hide override, OnHide and the managed-frame layout
-- run Blizzard code inside our call, and what it writes taints the chat's start
-- (SETTINGS_LOADED) and, through it, the gamepad UI's binding stack (gamepad
-- targeting blocked; found by bisecting HideBlizzard, docs/GAMEPAD.md "Taint").
-- They stay where they are, invisible and deaf to the mouse; no Lua of
-- Blizzard's runs for that.
local ghosted = {}
local function ghostFrame(frame)
  if not frame or ghosted[frame] then return end
  ghosted[frame] = true
  frame:SetAlpha(0)
  if frame.EnableMouse then frame:EnableMouse(false) end
  hooksecurefunc(frame, "SetAlpha", function(f, a) if a ~= 0 then f:SetAlpha(0) end end)
end

local function isEditModeSystem(frame)
  return type(frame) == "table" and (frame.system ~= nil or frame.HideBase ~= nil)
end

local function insideGhost(frame)
  local p = frame and frame:GetParent()
  for _ = 1, 4 do
    if not p then return false end
    if ghosted[p] then return true end
    p = p:GetParent()
  end
  return false
end

local function quietHide(frame)
  if not frame then return end
  if isEditModeSystem(frame) then
    ghostFrame(frame)
  elseif insideGhost(frame) then
    if frame.EnableMouse then frame:EnableMouse(false) end -- invisible with its bar
  else
    hideFrame(frame)
  end
end

-- Events dropped one by one: what Blizzard keeps must stay registered by
-- Blizzard. An event we register again ourselves (UnregisterAllEvents, then
-- RegisterEvent) carries our taint: when the game sends SETTINGS_LOADED the
-- handlers after ours run tainted too - the chat frame then hands gamepad focus
-- to its edit box, Blizzard's gamepad frame manager writes its binding stack
-- tainted, and from then on gamepad targeting (TargetNearestEnemy) and the
-- interact target (SetPreferredGamepadInteractTarget) are blocked.
-- Lists from wow-ui-source (forever): Blizzard_ActionBar/Shared/ActionButton.lua,
-- Blizzard_ActionBarController/ActionBarController.lua.
local BUTTON_EVENTS_DROP = { -- ActionBarButtonEventsFrame (keeps PLAYER_ENTERING_WORLD)
  "ACTIONBAR_SLOT_CHANGED", "UPDATE_BINDINGS", "GAME_PAD_ACTIVE_CHANGED", "UPDATE_SHAPESHIFT_FORM",
  "ACTIONBAR_UPDATE_COOLDOWN", "PET_BAR_UPDATE", "UNIT_FLAGS", "UNIT_AURA", "PLAYER_MOUNT_DISPLAY_CHANGED",
}
-- SETTINGS_LOADED goes too: its handler runs MultiActionBar_Update and
-- StatusTrackingBarManager:UpdateBarTicks on the bars we hid (state our hiding
-- wrote), and the chat frame's SETTINGS_LOADED handler runs right after it in
-- the same dispatch - tainted the same way as above. Blizzard's "show bar"
-- settings still reach us through the SetActionBarToggles hook (PullToggles).
local CONTROLLER_EVENTS_DROP = { -- ActionBarController (keeps UPDATE_EXTRA_ACTIONBAR)
  "PLAYER_ENTERING_WORLD", "ACTIONBAR_PAGE_CHANGED", "UPDATE_BONUS_ACTIONBAR", "UNIT_DISPLAYPOWER",
  "UPDATE_VEHICLE_ACTIONBAR", "UPDATE_OVERRIDE_ACTIONBAR", "UPDATE_SHAPESHIFT_FORM", "UPDATE_SHAPESHIFT_FORMS",
  "UPDATE_SHAPESHIFT_USABLE", "UPDATE_INVENTORY_ALERTS", "UPDATE_POSSESS_BAR", "ACTIONBAR_SHOW_BOTTOMLEFT",
  "PET_BATTLE_CLOSE", "PET_BATTLE_OPENING_START", "SETTINGS_LOADED",
}

-- Everything inside an invisible bar stops taking the mouse. By walking it, not by
-- the buttons' names: a button missing from a list shows its tooltip and opens its
-- window through our action bars.
local function deafen(frame)
  for _, child in ipairs({ frame:GetChildren() }) do
    child:EnableMouse(false)
    deafen(child)
  end
end

local function hideContainers(names)
  for _, name in ipairs(names) do
    local frame = _G[name]
    quietHide(frame)
    if frame and ghosted[frame] then deafen(frame) end
  end
end

local function dropEvents(frame, events)
  if not (frame and frame.UnregisterEvent) then return end
  for _, e in ipairs(events) do pcall(frame.UnregisterEvent, frame, e) end
end

function M:HideBlizzard()
  -- newer engines feed every Blizzard action button from these shared frames,
  -- not from the buttons' own events: left on, the hidden (now tainted) buttons
  -- keep updating and SetShown/SetAttribute on them gets blocked in combat
  -- (e.g. a looted item changing an action slot). Our bars don't use them.
  local actionEvents = _G.ActionBarActionEventsFrame
  if actionEvents and actionEvents.UnregisterAllEvents then actionEvents:UnregisterAllEvents() end
  -- all but the loading-screen refresh: Blizzard's gamepad bar buttons (also fed
  -- from here) set themselves up on it. Without it the gamepad pet button never
  -- gets its flyout, and once the pet attacks its flash timer errors every tick
  -- (PetActionFlyout.lua: self.popup is nil).
  dropEvents(_G.ActionBarButtonEventsFrame, BUTTON_EVENTS_DROP)
  -- the controller refreshes every Blizzard bar on stance/form/bonus bar changes
  -- (StanceBar:Update -> Edit Mode re-lays out all bottom bars, blocked in
  -- combat); keep only what the game needs from it: UPDATE_EXTRA_ACTIONBAR
  -- (extra action button)
  dropEvents(_G.ActionBarController, CONTROLLER_EVENTS_DROP)
  -- the bars themselves also update their buttons from their own events
  -- (pet bar: PET_BAR_UPDATE -> SetShown on each button, blocked in combat;
  -- main bar: ACTIONBAR_SHOWGRID from using a bag item in combat -> SetShowGrid
  -- -> Edit Mode re-lays out the bottom bars, MainActionBar:SetPoint blocked)
  for _, name in ipairs({ "MainActionBar", "PetActionBar", "PetActionBarFrame", "StanceBar", "StanceBarFrame",
    "ShapeshiftBarFrame", "PossessActionBar", "PossessBarFrame", "MultiCastActionBarFrame",
    "MultiBarBottomLeft", "MultiBarBottomRight", "MultiBarLeft", "MultiBarRight",
    "MultiBar5", "MultiBar6", "MultiBar7" }) do
    local f = _G[name]
    if f and f.UnregisterAllEvents then
      f:UnregisterAllEvents()
      -- they register again on their own (e.g. the pet bar on /petattack, which
      -- then re-lays out every bottom bar in combat): drop the handler itself
      if f.GetScript and f:GetScript("OnEvent") then f:SetScript("OnEvent", nil) end
    end
  end
  for _, name in ipairs(BLIZZARD_CONTAINERS) do quietHide(_G[name]) end

  for _, spec in ipairs(BLIZZARD_BUTTONS) do
    for i = 1, spec[2] do
      local b = _G[spec[1] .. i]
      if b then
        b:UnregisterAllEvents()
        -- no SetAttribute("statehidden") here: Blizzard's UpdateShownButtons reads
        -- it when Edit Mode shows the stance / pet / possess bars, and a value we
        -- set taints the rest of Edit Mode's setup (TargetUnit / FocusUnit get
        -- blocked, party frames error on secret values). The hidden parent is enough;
        -- on an invisible Edit Mode bar the button only stops taking the mouse.
        if insideGhost(b) then
          b:EnableMouse(false)
        else
          hideFrame(b)
        end
      end
    end
  end
  if ns:IsModuleActive("Strip") then -- Top Strip has the menu and the XP / reputation bar
    hideContainers(MICRO_CONTAINERS)
    for _, name in ipairs(STATUS_BARS) do quietHide(_G[name]) end
  end
  if ns:IsModuleActive("Bags") then -- Bags has its own bag buttons
    hideContainers(BAG_CONTAINERS)
  end
  -- the gryphons (end caps) and the bar art: their names differ per client,
  -- and some are re-shown by the game, so hide each and keep it hidden
  local art = {}
  local function add(obj)
    if type(obj) == "table" and obj.Hide then art[#art + 1] = obj end
  end
  for _, name in ipairs({ "MainMenuBarLeftEndCap", "MainMenuBarRightEndCap", "MainMenuBarPageNumber",
    "ActionBarUpButton", "ActionBarDownButton", "MainMenuBarTexture0", "MainMenuBarTexture1",
    "MainMenuBarTexture2", "MainMenuBarTexture3" }) do
    add(_G[name])
  end
  for _, parentName in ipairs({ "MainMenuBar", "MainActionBar", "MainMenuBarArtFrame" }) do
    local p = _G[parentName]
    if type(p) == "table" then
      add(p.EndCaps); add(p.LeftEndCap); add(p.RightEndCap); add(p.BorderArt)
      add(p.ActionBarPageNumber); add(p.PageNumber)
      if p.EndCaps then add(p.EndCaps.LeftEndCap); add(p.EndCaps.RightEndCap) end
    end
  end
  for _, obj in ipairs(art) do
    obj:SetAlpha(0)
    obj:Hide()
    if not obj.shardsHidden then
      obj.shardsHidden = true
      hooksecurefunc(obj, "Show", function(o) o:Hide() end)
    end
  end
  quietHide(_G.MainActionBar) -- newer clients' name for the main bar
end

--------------------------------------------------------------------------
-- Lifecycle
--------------------------------------------------------------------------

function M:OnEnable()
  ActionButton.locked = self.db.locked
  self.bars = {}
  -- first, and on its own: a problem building a bar must never leave Blizzard's bar on screen
  if self.db.hideBlizzard then ns:SafeCall("ActionBars:HideBlizzard", self.HideBlizzard, self) end
  local preset = ns.Input:Layout()
  local points = POINTS[preset] or POINTS.desktop

  -- Every bar is created, enabled or not, so turning one on or off later is
  -- instant (no reload). Default positions come from the active layout
  -- template, so "Reset" returns a bar to where the template puts it.
  local templatePoints = self:TemplatePoints()
  local function register(bar)
    self.bars[bar.key] = bar
    bar:Layout() -- also applies visibility (hidden when disabled)
    ns.Movers:Register(bar, "actionbar:" .. bar.key, bar.label, templatePoints[bar.key] or points[bar.key])
    bar:ApplyVisibility()
  end

  for _, info in ipairs(ACTION_BARS) do register(self:CreateActionBar(info)) end
  register(self:CreateClassBar())
  local _, class = UnitClass("player")
  if class == "SHAMAN" and GetTotemInfo then
    register(self:CreateTotemBar())
  else
    register(self:CreatePetBar())
  end


  ActionButton:EnableEvents()
  self:RegisterEvent("UPDATE_BINDINGS", "UpdateBindings")
  self:RegisterEvent("UPDATE_SHAPESHIFT_FORMS", "UpdateForms")
  self:RegisterEvent("SPELLS_CHANGED", "UpdateForms")
  self:RegisterEvent("PLAYER_ENTERING_WORLD", "OnEnteringWorld")
  self:RegisterEvent("ACTIONBAR_SLOT_CHANGED", "UpdateLaunchers")
  self:WatchDrawers()
  self:RegisterEvent("ACTIONBAR_SHOWGRID", "OnDragGrid")
  self:RegisterEvent("ACTIONBAR_HIDEGRID", "OnDragGrid")
  if self.bars.pet then
    self:RegisterEvent("PET_BAR_UPDATE", "UpdatePetAutocast")
    self:RegisterUnitEvent("UNIT_PET", "player", "UpdatePetAutocast")
  end
  self:RegisterEvent("PLAYER_REGEN_DISABLED", "UpdateFades")
  self:RegisterEvent("PLAYER_REGEN_ENABLED", "UpdateFades")
  self:RegisterCallback("MOVERS_TOGGLED", "OnMoversToggled")

  self:UpdateForms()
end

-- Dragging a spell or item: closed drawers open so it can be dropped in, and
-- close again when the drag ends (only the ones we opened).
function M:OnDragGrid(event)
  if InCombatLockdown() then return end
  if event == "ACTIONBAR_SHOWGRID" then
    for _, bar in pairs(self.bars) do
      if bar.launcher and bar.launcher:IsShown() and not bar:IsShown() then
        bar.openedForDrag = true
        bar:Show()
      end
    end
  else
    C_Timer.After(0.2, function() -- let the drop land first
      if InCombatLockdown() then return end
      for _, bar in pairs(self.bars) do
        if bar.openedForDrag then
          bar.openedForDrag = nil
          if not GetCursorInfo() then bar:Hide() end
        end
      end
    end)
  end
end

-- drawer launchers show the first spell on their bar
function M:UpdateLaunchers()
  if self.launchersWaiting then return end -- a page change reports every slot
  self.launchersWaiting = true
  C_Timer.After(0, function()
    self.launchersWaiting = false
    for _, bar in pairs(self.bars) do bar:UpdateLauncherIcon() end
  end)
end

function M:OnEnteringWorld()
  self:UpdateLaunchers()
  self:UpdateForms()
  if not self.syncReady then
    -- from now on our on / off and Blizzard's "show bar" settings stay in step:
    -- first Blizzard's switches take ours, then changes go both ways
    self.syncReady = true
    self:PushToggles()
    if hooksecurefunc and SetActionBarToggles then
      hooksecurefunc("SetActionBarToggles", function(...) self:PullToggles(...) end)
    end
  end
end

--------------------------------------------------------------------------
-- Sync with Blizzard's Settings > Action Bars ("Bottom Left ActionBar" /
-- "Action Bar 2" ... check boxes). Bars 2-5 (and 6-8 on newer clients).
--------------------------------------------------------------------------

local TOGGLE_KEYS = {} -- [Blizzard toggle index] = our bar key
for _, info in ipairs(ACTION_BARS) do
  if info.toggle then TOGGLE_KEYS[info.toggle] = info.key end
end

-- ours -> Blizzard
function M:PushToggles()
  if not (self.syncReady and GetActionBarToggles and SetActionBarToggles) or InCombatLockdown() then return end
  -- With Blizzard's bars hidden, skip it: SetActionBarToggles makes Blizzard set up
  -- the newly shown bar (e.g. MultiBar6) inside our call. That leaves the bar's
  -- button state tainted, and closing the spellbook in combat
  -- (MultiActionBar_HideAllGrids) then has its SetShown calls blocked. Pulling
  -- (Blizzard's Settings -> ours) still works.
  if self.db.hideBlizzard then return end
  local current = { GetActionBarToggles() }
  local n = select("#", GetActionBarToggles())
  for i, key in pairs(TOGGLE_KEYS) do
    if i <= n then current[i] = self.db.bars[key].enabled and true or false end
  end
  -- the last argument is "always show action bars": keep the player's choice
  current[n + 1] = GetCVarBool and GetCVarBool("alwaysShowActionBars") or false
  self.syncing = true
  pcall(SetActionBarToggles, unpack(current, 1, n + 1))
  self.syncing = false
end

-- Blizzard -> ours (someone ticked a bar in Blizzard's Settings)
function M:PullToggles(...)
  if self.syncing or not self.syncReady then return end
  local n = select("#", ...)
  local changed = false
  for i, key in pairs(TOGGLE_KEYS) do
    if i <= n then
      local v = select(i, ...)
      local on = (v and v ~= 0 and v ~= "0") and true or false
      if self.db.bars[key].enabled ~= on then
        self.db.bars[key].enabled = on
        changed = true
      end
    end
  end
  if changed then
    self:Defer("pullToggles", function()
      self:ApplyAll()
      self:RefreshPage() -- "Show this bar" on our settings page follows
    end)
  end
end

--------------------------------------------------------------------------
-- Drawer auto-close: a click anywhere outside the drawer and its launcher
-- (another launcher too, so one drawer at a time), entering combat, or the
-- mouse staying away for DRAWER_AWAY seconds. Never in Edit Mode or while
-- something is on the cursor (drag / drop).
--------------------------------------------------------------------------

local DRAWER_AWAY = 3

local function isOpenDrawer(bar)
  return bar.launcher and bar.launcher:GetAttribute("isdrawer") and bar:IsShown()
end

local function overDrawer(bar)
  return bar:IsMouseOver(4, -4, -4, 4) or bar.launcher:IsMouseOver()
end

-- force: close even with something on the cursor (entering combat)
function M:CloseDrawers(force)
  if InCombatLockdown() or (not force and GetCursorInfo()) then return end
  for _, bar in pairs(self.bars) do
    if isOpenDrawer(bar) then bar.openedForDrag = nil; bar:Hide() end
  end
end

function M:WatchDrawers()
  if self.drawerWatch then return end
  local w = CreateFrame("Frame")
  self.drawerWatch = w
  pcall(w.RegisterEvent, w, "GLOBAL_MOUSE_DOWN") -- any click, anywhere
  w:SetScript("OnEvent", function()
    if InCombatLockdown() or GetCursorInfo() then return end
    for _, bar in pairs(self.bars) do
      if isOpenDrawer(bar) and not overDrawer(bar) then bar:Hide() end
    end
  end)
  local elapsed = 0
  w:SetScript("OnUpdate", function(_, dt)
    elapsed = elapsed + dt
    if elapsed < 0.25 then return end
    local step = elapsed
    elapsed = 0
    if InCombatLockdown() or GetCursorInfo() then return end
    for _, bar in pairs(self.bars) do
      if isOpenDrawer(bar) then
        if overDrawer(bar) then
          bar.awayFor = 0
        else
          bar.awayFor = (bar.awayFor or 0) + step
          if bar.awayFor >= DRAWER_AWAY then bar.awayFor = 0; bar:Hide() end
        end
      else
        bar.awayFor = 0
      end
    end
  end)
end

function M:UpdateFades(event)
  -- REGEN_DISABLED fires just before lockdown starts, so track combat ourselves
  if event == "PLAYER_REGEN_DISABLED" then
    self.inCombat = true
    self:CloseDrawers(true) -- last moment before lockdown: drawers close for the fight
  elseif event == "PLAYER_REGEN_ENABLED" then self.inCombat = false end
  for _, bar in pairs(self.bars) do bar:ApplyFade() end
end

-- Edit Mode: show every bar at full alpha, empty slots visible, so they can be
-- placed and filled.
function M:OnMoversToggled(_, unlocked)
  -- Edit Mode: empty slots visible (even while dragging) and full alpha
  ActionButton.RefreshGrid()
  self:UpdateFades()
  -- bars that only show in combat / with a target are shown while editing
  for _, bar in pairs(self.bars) do bar:ApplyVisibility() end
end

function M:RelayoutAll()
  for _, bar in pairs(self.bars) do bar:Layout() end
  ActionButton.UpdateAll()
end

--------------------------------------------------------------------------
-- Layout templates (board "Action bars", section 3). Applying one sets
-- every bar's shape / size / fade / visibility and its position, then
-- reloads. Hidden bars (visibility "hide") keep working through their keys.
--------------------------------------------------------------------------

local function bars(t)
  local out = {}
  for key, v in pairs(t) do
    out[key] = {
      enabled = v.enabled ~= false, size = v.size, rows = v.rows or 1, buttons = v.buttons or 12,
      fade = v.fade or "never", visibility = v.visibility or "always", visibilityCustom = v.custom or "",
      drawer = v.drawer or false, drawerDirection = v.dir or "up",
    }
  end
  return out
end

local TEMPLATES = {
  { key = "standard", label = "Standard",
    bars = bars({
      main = { size = 44 }, modifier = { size = 40 }, utility = { size = 30, fade = "hover" },
      extra1 = { size = 30, rows = 3, drawer = true, dir = "up" }, extra2 = { size = 30, rows = 3, drawer = true, dir = "up" },
      extra3 = { size = 30, enabled = false }, class = { size = 28, buttons = 10, fade = "hover" }, pet = { size = 26, buttons = 10, fade = "hover" },
    }),
    points = POINTS.desktop },
  { key = "triple", label = "Triple",
    bars = bars({
      main = { size = 44 }, modifier = { size = 40 }, utility = { size = 30, fade = "hover" },
      extra1 = { size = 36, rows = 1, drawer = false }, -- top row: one line, a step smaller, always shown
      extra2 = { size = 30, rows = 3, drawer = true, dir = "up" }, extra3 = { size = 30, enabled = false, fade = "never" },
      class = { size = 28, buttons = 10, fade = "hover" }, pet = { size = 26, buttons = 10, rows = 2, fade = "hover" },
    }),
    points = {
      utility = { "BOTTOM", "BOTTOM", 0, 14 }, main = { "BOTTOM", "BOTTOM", 0, 50 },
      modifier = { "BOTTOM", "BOTTOM", 0, 100 }, extra1 = { "BOTTOM", "BOTTOM", 0, 146 },
      class = { "BOTTOMRIGHT", "BOTTOM", -292, 50 }, pet = { "BOTTOMLEFT", "BOTTOM", 292, 50 },
      totems = { "BOTTOMLEFT", "BOTTOM", 292, 50 }, extra2 = { "BOTTOMRIGHT", "BOTTOM", -300, 100 }, -- beside the Bottom Left Bar
    } },
  { key = "split", label = "Split",
    bars = bars({
      main = { size = 44, rows = 2 }, modifier = { size = 44, rows = 2 }, utility = { size = 30, fade = "hover" },
      extra1 = { size = 30, rows = 3, drawer = true, dir = "up" }, extra2 = { size = 30, rows = 3, drawer = true, dir = "up" },
      extra3 = { size = 30, enabled = false }, class = { size = 28, buttons = 10, fade = "hover" }, pet = { size = 26, buttons = 10, fade = "hover" },
    }),
    points = {
      main = { "BOTTOM", "BOTTOM", -330, 120 }, modifier = { "BOTTOM", "BOTTOM", 330, 120 },
      utility = { "BOTTOM", "BOTTOM", 0, 14 }, class = { "BOTTOMLEFT", "BOTTOM", -472, 86 },
      pet = { "BOTTOM", "BOTTOM", 0, 50 }, totems = { "BOTTOM", "BOTTOM", 0, 50 }, -- centred, on top of the Bottom Right Bar
      extra1 = { "BOTTOMRIGHT", "BOTTOM", -300, 50 }, extra2 = { "BOTTOMRIGHT", "BOTTOM", -344, 50 },
    } },
  { key = "compact", label = "Compact",
    bars = bars({
      main = { size = 44 }, modifier = { size = 40 }, utility = { size = 30, rows = 2, fade = "hover" },
      extra1 = { size = 30, rows = 3, drawer = true, dir = "up" }, extra2 = { size = 30, rows = 3, drawer = true, dir = "up" },
      extra3 = { size = 30, enabled = false }, class = { size = 28, buttons = 10, fade = "hover" }, pet = { size = 26, buttons = 10, fade = "hover" },
    }),
    points = {
      main = { "BOTTOM", "BOTTOM", 0, 14 }, modifier = { "BOTTOM", "BOTTOM", 0, 64 },
      utility = { "BOTTOMLEFT", "BOTTOM", 298, 14 },
      class = { "BOTTOMLEFT", "BOTTOM", 298, 86 }, -- on top of Action Bar 3: room to grow right
      pet = { "BOTTOM", "BOTTOM", 0, 112 }, totems = { "BOTTOMRIGHT", "BOTTOM", 262, 110 },
      extra1 = { "BOTTOMRIGHT", "BOTTOM", -308, 18 }, extra2 = { "BOTTOMRIGHT", "BOTTOM", -352, 18 }, -- left of Main
    } },
  { key = "focused", label = "Focused",
    bars = bars({
      main = { size = 48 }, utility = { size = 30, fade = "hover" },
      modifier = { size = 40, visibility = "custom", custom = "hide" },  -- hidden, keys still work
      extra1 = { size = 30, rows = 3, drawer = true, dir = "up" },
      extra2 = { size = 30, rows = 3, drawer = true, dir = "up" },
      extra3 = { size = 30, enabled = false }, class = { size = 28, buttons = 10, fade = "hover" }, pet = { size = 26, buttons = 10, fade = "hover" },
    }),
    points = {
      utility = { "BOTTOM", "BOTTOM", 0, 6 }, main = { "BOTTOM", "BOTTOM", 0, 42 },
      class = { "BOTTOMLEFT", "BOTTOM", 214, 6 }, -- right of Action Bar 3: room to grow right
      pet = { "BOTTOM", "BOTTOM", 0, 98 },
      totems = { "BOTTOMRIGHT", "BOTTOM", 310, 96 }, modifier = { "BOTTOM", "BOTTOM", 0, 100 },
      extra1 = { "BOTTOMRIGHT", "BOTTOM", -324, 42 }, extra2 = { "BOTTOMRIGHT", "BOTTOM", -368, 42 },
    } },
}
M.TEMPLATES = TEMPLATES

-- Templates are desktop layouts: on other layout presets keep the preset's own
-- button sizes (handheld buttons are bigger) and take only the arrangement.
local function copyTemplateBar(db, values)
  local desktop = ns.Input:Layout() == "desktop"
  for k, v in pairs(values) do
    if k ~= "size" or desktop then db[k] = v end
  end
end

local function findTemplate(key)
  for _, t in ipairs(TEMPLATES) do if t.key == key then return t end end
end

-- Positions of the active (or given) template. Standard follows the layout
-- preset; the other templates are desktop layouts for now.
function M:TemplatePoints(key)
  local template = findTemplate(key or self.db.template) or TEMPLATES[1]
  local points = template.points
  if template.key == "standard" then points = POINTS[ns.Input:Layout()] or points end
  local out = {}
  for barKey, p in pairs(POINTS.desktop) do out[barKey] = p end -- bars the template doesn't place
  for barKey, p in pairs(points) do out[barKey] = p end
  return out
end

-- Re-apply every bar's shape, visibility and position from the db (live).
function M:ApplyAll()
  for _, bar in pairs(self.bars) do bar:Layout() end
  self:UpdateForms() -- recounts the class bar and re-binds keys
  self:Defer("pushToggles", function() self:PushToggles() end) -- Blizzard's Settings show the same bars as on (after combat)
end

-- Apply a template immediately (no reload). Positions are set as each mover's
-- default (saved overrides cleared), so Edit Mode "Reset" returns a bar to
-- where this template puts it. The previous layout is kept for Undo.
-- Fresh defaults for one bar, for the active layout preset (module defaults
-- with the preset's sizes laid over them).
-- (cached: the preset only changes with a reload; callers copy before writing)
function M:BarDefaults(barKey)
  if not self.defaultsCache then self.defaultsCache = ns.Database:ModuleDefaults(self.name) or {} end
  local bars = self.defaultsCache.bars
  return bars and bars[barKey]
end

-- full = true (the Reset button): every bar setting goes back to its default
-- first, then the layout is applied. Otherwise only the layout's own fields change
-- and your look (border, spacing, backdrop...) is kept.
function M:ApplyTemplate(key, isUndo, full)
  local template = findTemplate(key)
  if not template then return false end
  if InCombatLockdown() then
    ns:Print(L["IN_COMBAT"])
    return false
  end
  local positions = ns.db.profile.positions
  if not isUndo then
    local snapshot = { template = self.db.template, bars = ns.Utils.DeepCopy(self.db.bars), positions = {} }
    for barKey in pairs(self.db.bars) do
      snapshot.positions[barKey] = ns.Utils.DeepCopy(positions["actionbar:" .. barKey])
    end
    self.undo = snapshot
  end

  self.db.template = key
  if full then
    for barKey, db in pairs(self.db.bars) do
      local defaults = self:BarDefaults(barKey)
      if defaults then
        wipe(db) -- keep the table: bars hold a reference to it
        for k, v in pairs(ns.Utils.DeepCopy(defaults)) do db[k] = v end
      end
    end
  end
  for barKey, values in pairs(template.bars) do
    local db = self.db.bars[barKey]
    if db then copyTemplateBar(db, values) end
  end
  local points = self:TemplatePoints(key)
  for barKey in pairs(self.db.bars) do
    positions["actionbar:" .. barKey] = nil
    local mover = ns.Movers.list["actionbar:" .. barKey]
    if mover and points[barKey] then
      mover.defaultPoint = points[barKey]
      ns.Movers:RestorePosition(mover)
    end
  end
  self:ApplyAll()
  return true
end

-- Put back the layout from before the last template was applied.
function M:UndoTemplate()
  local snapshot = self.undo
  if not snapshot or InCombatLockdown() then return false end
  self.undo = nil
  for barKey, values in pairs(snapshot.bars) do
    local db = self.db.bars[barKey]
    if db then
      wipe(db) -- keep the table: bars hold a reference to it
      for k, v in pairs(values) do db[k] = v end
    end
  end
  self.db.template = snapshot.template
  local positions = ns.db.profile.positions
  local points = self:TemplatePoints()
  for barKey in pairs(self.db.bars) do
    positions["actionbar:" .. barKey] = snapshot.positions[barKey]
    local mover = ns.Movers.list["actionbar:" .. barKey]
    if mover then
      mover.defaultPoint = points[barKey] or mover.defaultPoint
      ns.Movers:RestorePosition(mover)
    end
  end
  self:ApplyAll()
  return true
end

-- "Reset layout" clears sizes; re-apply the template's values on top so the
-- bars come back looking like the chosen layout, not a mix.
function M:OnLayoutReset()
  local template = findTemplate(self.db.template)
  if not template then return end
  for barKey, values in pairs(template.bars) do
    local db = self.db.bars[barKey]
    if db then copyTemplateBar(db, values) end
  end
end

--------------------------------------------------------------------------
-- Settings page (schema at the top of this file): the bar being edited,
-- per-bar values applied live, and the template picker block
--------------------------------------------------------------------------

local BAR_ORDER = {} -- the bar picker, in screen order, with the game's names
for _, key in ipairs({ "main", "modifier", "utility", "extra1", "extra2", "bar6", "bar7", "bar8", "extra3", "class", "pet", "totems" }) do
  if BAR_LABEL[key] and (key:sub(1, 3) ~= "bar" or HAS_BARS_6_8) then table.insert(BAR_ORDER, { key, BAR_LABEL[key] }) end
end

local MAX_BUTTONS = { class = 10, pet = 10, totems = 4 }
local LOOK_FIELDS = { "border", "backdrop", "spacing", "showEmpty", "showKeybinds", "showMacroNames", "showCounts" }

-- the bar being edited: one this character has (Pet bar or Totem bar by
-- class), else Action Bar 1
function M:EditKey()
  local key = self.db.editBar
  if key and self.bars and self.bars[key] and self.db.bars[key] then return key end
  return "main"
end

function M:BarOptions()
  local list = {}
  for _, e in ipairs(BAR_ORDER) do
    local key = e[1]
    if self.bars and self.bars[key] then
      local db = self.db.bars[key]
      table.insert(list, { key, (db and db.enabled == false) and (e[2] .. " (off)") or e[2] })
    end
  end
  return list
end

function M:BarValue(field)
  local db = self.db.bars[self:EditKey()]
  return db and db[field]
end

-- "unchanged" = what the active template sets, else the module default
function M:BarDefault(field, barKey)
  barKey = barKey or self:EditKey()
  local template = findTemplate(self.db.template)
  local t = template and template.bars[barKey]
  if t and t[field] ~= nil and (field ~= "size" or ns.Input:Layout() == "desktop") then return t[field] end
  local d = self:BarDefaults(barKey)
  return d and d[field]
end

function M:SetBarValue(field, value)
  self:SetBarValues({ [field] = value })
end

-- write fields of the edited bar, then apply them right away
function M:SetBarValues(values)
  local key = self:EditKey()
  local db = self.db.bars[key]
  if not db then return end
  for field, v in pairs(values) do
    if field == "buttons" then v = math.min(v, MAX_BUTTONS[key] or 12) end
    db[field] = v
  end
  if values.enabled ~= nil then
    self:ApplyAll() -- shows / hides the bar and its keys, Blizzard's toggles follow
    return
  end
  local bar = self.bars and self.bars[key]
  if not bar then return end
  bar:Layout() -- size, look, drawer, visibility and fade
  if values.buttons ~= nil then
    -- the class bar's count comes from the number of forms: recount it
    if key == "class" then self:UpdateForms() else self:UpdateBindings() end
  end
end

function M:GrowValue()
  return (self:BarValue("grow") == "left" and "l" or "r") .. (self:BarValue("growV") == "up" and "u" or "d")
end

function M:SetGrowValue(v)
  self:SetBarValues({ grow = v:sub(1, 1) == "l" and "left" or "right", growV = v:sub(2, 2) == "u" and "up" or "down" })
end

function M:ApplyLookToAll()
  local from = self.db.bars[self:EditKey()]
  for _, db in pairs(self.db.bars) do
    if db ~= from then
      for _, field in ipairs(LOOK_FIELDS) do db[field] = from[field] end
    end
  end
  self:RelayoutAll()
end

-- rows without their own setter (bar rows apply in SetBarValues; the page
-- flash and drawer switches are read when used)
function M:OnSettingChanged(key, value)
  if key == "locked" then ActionButton.locked = value and true or false end
end

-- re-read the settings page after a change made outside it (templates,
-- Blizzard's bar toggles)
function M:RefreshPage()
  local cfg = ns.Config
  local f = cfg and cfg.pages and cfg.pages[self.name]
  if f and f.schemaPage then f.schemaPage:Refresh() end
end

M.TEMPLATE_DESC = {
  standard = "Action Bars 1 to 3 centred at the bottom, two drawers left of Action Bar 1.",
  triple = "Four centred rows, the top one a step smaller, and one drawer.",
  split = "Action Bars 1 and 2 as two blocks either side of the screen centre.",
  compact = "Low and flat: two centred rows with Action Bar 3 beside them.",
  focused = "A large Action Bar 1. Action Bar 2 is hidden; its keys still work.",
}

-- the Layout section's block: template thumbnails, Undo, Reset to defaults
function M:BuildTemplatePicker(parent, width)
  local Kit = ns.Kit
  local TILE_W, TILE_H, GAP = 100, 80, 8
  local block = CreateFrame("Frame", nil, parent)
  block:SetWidth(width)
  block.tiles = {}
  for i, t in ipairs(TEMPLATES) do
    local b = Kit:Button(block, t.label, "secondary", function()
      if self:ApplyTemplate(t.key) then self:RefreshPage() end
    end, TILE_W)
    b:SetHeight(TILE_H)
    b:SetPoint("TOPLEFT", (i - 1) * (TILE_W + GAP), 0)
    local fs = b:GetFontString()
    fs:ClearAllPoints()
    fs:SetPoint("BOTTOM", 0, 6)
    local thumb = self:DrawThumb(b, t)
    thumb:SetPoint("TOP", 0, -5)
    b:HookScript("OnEnter", function(btn) ns.Hint:Show(btn, t.label, M.TEMPLATE_DESC[t.key]) end)
    b:HookScript("OnLeave", function(btn) ns.Hint:Hide(btn) end)
    b.templateKey = t.key
    block.tiles[i] = b
  end
  local y = TILE_H + 10
  block.undo = Kit:Button(block, "Undo layout", "secondary", function()
    if self:UndoTemplate() then self:RefreshPage() end
  end)
  block.undo:SetPoint("TOPLEFT", 0, -y)
  block.reset = Kit:Button(block, "Reset to defaults", "ghost", function()
    -- Standard layout, every bar setting and position; Undo brings yours back
    if self:ApplyTemplate("standard", false, true) then self:RefreshPage() end
  end)
  block.reset:SetPoint("LEFT", block.undo, "RIGHT", 8, 0)
  block:SetHeight(y + Kit.BUTTON_H + 4)
  function block:Refresh()
    for _, b in ipairs(self.tiles) do
      Kit:DressButton(b, b.templateKey == M.db.template and "primary" or "secondary")
    end
    self.undo:SetEnabled(M.undo ~= nil)
  end
  block:Refresh()
  return block
end

-- Edit Mode: a bar was clicked; its panel edits that bar
function M:OnLayoutSelect(moverKey)
  local key = moverKey and moverKey:match("^actionbar:(.+)$")
  if key and self.db.bars[key] then self.db.editBar = key end
end
