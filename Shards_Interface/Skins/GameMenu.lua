local ns = Shards -- the core's namespace (this file is part of a load-on-demand pack)

-- The game menu (Escape) in the Shards look: dialog border and header art
-- off, our panel behind with a title row, the buttons as soft rows that ease
-- into their hover colour, Return to Game in
-- primary, and a "Shards UI" row of our own at the top.
--
-- Looks only. The menu builds its buttons and their callbacks in OnShow
-- (InitButtons, from a pool); anything of ours running inside that, or a
-- field Blizzard reads written from our code, taints the callbacks and their
-- protected actions (Log Out, Options...) get blocked. So: HookScript after
-- the fact, our own textures and frames, no layout fields touched, nothing
-- added to Blizzard's pool (our row is our own frame on our panel). Opening
-- the menu from addon code taints it the same way: the strip presses the
-- game's menu button through a secure button (Strip.lua).

local Theme, Kit, Skin = ns.Theme, ns.Kit, ns.Skin
local Skins = ns:GetModule("Skins") -- Blizzard Windows (Skins.lua): registers these when enabled
local IsSecret, Plain = ns.Compat.IsSecret, ns.Compat.Plain
local hide = Skin.Hide

local G = {} -- (GameMenuPad.lua)
ns.GameMenuSkin = G

local GAP = 10      -- between the title row's divider and the first row
local SECTION = 10  -- between our row and Blizzard's first button
local ROW_H = 36    -- Blizzard's menu button (MainMenuFrameButtonTemplate)
local INSET = 3    -- our button inside it: Blizzard stacks its own without a gap
local FADE_IN, FADE_OUT = 0.15, 0.22

--------------------------------------------------------------------------
-- Rows
--------------------------------------------------------------------------

local function lerp(a, b, t) return a + (b - a) * t end
local function ease(t) return t * t * (3 - 2 * t) end

-- one row's look for its hover amount (0..1)
local function paint(b)
  local enabled = b:IsEnabled()
  local t = enabled and ease(b.skinT or 0) or 0
  local primary = b.skinPrimary
  local r1, g1, b1 = Theme:Color(primary and "primary" or "raised")
  local r2, g2, b2 = Theme:Color(primary and "primaryHover" or "raisedHover")
  local shade = (b.skinDown and enabled) and 0.85 or 1
  b.skinBg:SetColorTexture(lerp(r1, r2, t) * shade, lerp(g1, g2, t) * shade, lerp(b1, b2, t) * shade,
    enabled and 1 or 0.6)
  if not enabled and primary then b.skinBg:SetColorTexture(Theme:Color("raised")) end
  -- text: our font and colour every frame (the button's own font objects
  -- switch on hover / disable and would bring theirs back)
  local fs = b:GetFontString()
  if fs then
    local path = Theme:Font("semibold")
    local p, s = fs:GetFont()
    local size = Theme:TextSize(13)
    if path and (p ~= b.skinFontGot or math.abs(s - size) > 0.5) then
      fs:SetFont(path, size, "")
      fs:SetShadowOffset(0, 0)
      b.skinFontGot = fs:GetFont() -- as the game reports it back
    end
    local key = not enabled and "textMuted" or (primary and "primaryText") or nil
    if key then
      fs:SetTextColor(Theme:Color(key))
    else
      local a1, a2, a3 = Theme:Color("textSecondary")
      local c1, c2, c3 = Theme:Color("text")
      fs:SetTextColor(lerp(a1, c1, t), lerp(a2, c2, t), lerp(a3, c3, t))
    end
  end
end

-- Blizzard's three-part button art off (idempotent: pool buttons come back)
local function stripArt(b)
  for _, key in ipairs({ "Left", "Middle", "Right", "LeftSeparator", "RightSeparator" }) do hide(b[key]) end
  local name = b:GetName()
  if name then for _, part in ipairs({ "Left", "Middle", "Right" }) do hide(_G[name .. part]) end end
  for _, getter in ipairs({ "GetNormalTexture", "GetPushedTexture", "GetHighlightTexture", "GetDisabledTexture" }) do
    local tex = b[getter] and b[getter](b)
    if tex then tex:SetAlpha(0) end
  end
end

-- a row: background (only our own fields, skin*)
local function dressRow(rows, b, primary)
  b.skinPrimary = primary
  if not b.skinRow then
    b.skinRow = true
    b.skinT = 0
    local plate = CreateFrame("Frame", nil, b)
    plate:SetPoint("TOPLEFT", 0, -INSET)
    plate:SetPoint("BOTTOMRIGHT", 0, INSET)
    plate:SetFrameLevel(b:GetFrameLevel()) -- under the button's own text
    b.skinBg = plate:CreateTexture(nil, "BACKGROUND", nil, 1)
    b.skinBg:SetAllPoints()
    ns.Look:Press(plate) -- the skin's rim, if it has one
    -- no script hooks: the menu sets its buttons' scripts again each time it
    -- builds them, which drops hooks; tick() reads hover / pressed instead
  end
  stripArt(b)
  rows[b] = true
  paint(b)
end

-- a row that looks hovered
function G.Lit(b) return b:IsMouseOver() end

-- eases every row toward its hover state; runs only while the menu shows
local function tick(rows, elapsed)
  for b in pairs(rows) do
    if b:IsShown() then
      local over = G.Lit(b) and b:IsEnabled()
      b.skinDown = over and b:GetButtonState() == "PUSHED"
      local want = over and 1 or 0
      local t = b.skinT or 0
      if t ~= want then
        t = want > t and math.min(1, t + elapsed / FADE_IN) or math.max(0, t - elapsed / FADE_OUT)
        b.skinT = t
      end
      paint(b)
    else
      b.skinT = 0 -- released / closed: start from rest next time
    end
  end
end

--------------------------------------------------------------------------
-- The menu
--------------------------------------------------------------------------

-- the buttons the menu shows now: from its pool (newer clients) or its
-- children (older ones, fixed GameMenuButton* frames)
local function buttons(frame)
  local list = {}
  if frame.buttonPool and frame.buttonPool.EnumerateActive then
    for b in frame.buttonPool:EnumerateActive() do table.insert(list, b) end
  else
    for _, child in ipairs({ frame:GetChildren() }) do
      if child:IsObjectType("Button") and child:IsShown() then table.insert(list, child) end
    end
  end
  return list
end

local function isReturn(b)
  local text = b.GetText and b:GetText()
  if not text or IsSecret(text) then return false end
  return text == RETURN_TO_GAME or b == _G.GameMenuButtonContinue
end

-- the topmost button: lowest layoutIndex where the menu lays them out,
-- else the highest on screen
local function firstButton(list)
  local best, bestKey
  for _, b in ipairs(list) do
    local key = b.layoutIndex
    if type(key) ~= "number" then key = -(Plain(b:GetTop()) or 0) end
    if not bestKey or key < bestKey then best, bestKey = b, key end
  end
  return best
end

-- our own row: Shards settings. A click presses the menu's own "Return to
-- Game" (Skin:SecureCloser: the menu closes untainted), then opens our window
function G.OpenConfig() ns.Config:Open() end

-- after the click: the menu is closed, or (in combat, or no "Return to Game" to
-- press) still up. Never open under it: the settings wait for it to close.
local function afterClick(frame)
  if not frame:IsShown() then return G.OpenConfig() end
  frame.skinShards.waiting = true
  UIErrorsFrame:AddMessage("Shards settings open when you close this menu", 1, 0.82, 0)
end

-- the row is built / the menu has its buttons, `first` on top
function G:RowBuilt() end
function G:Placed() end

local function shardsRow(frame, panel, rows)
  local b = CreateFrame("Button", nil, panel)
  b:SetFrameLevel(frame:GetFrameLevel() + 5) -- above the menu's own frame
  local fs = Theme:CreateFontString(b, 12, "OVERLAY", nil, "semibold")
  fs:SetPoint("CENTER")
  fs:SetText("Shards UI")
  b:SetFontString(fs)
  -- Lua clicks (pad navigation) and no "Return to Game" button found
  b:SetScript("OnClick", function()
    if PlaySound and SOUNDKIT and SOUNDKIT.IG_MAINMENU_OPTION then PlaySound(SOUNDKIT.IG_MAINMENU_OPTION) end
    if InCombatLockdown() then return afterClick(frame) end
    HideUIPanel(frame)
    G.OpenConfig()
  end)
  local closer = Skin:SecureCloser(b, function()
    for _, other in ipairs(buttons(frame)) do
      if isReturn(other) then return other end
    end
  end, function() afterClick(frame) end)
  -- The menu hands its pooled buttons out again at each opening, and in combat the closer
  -- can't be pointed at the new one: what was "Return to Game" may be "Log Out" by then. So
  -- it lets go as a fight starts (this event comes before the lockdown); the row takes the click.
  local fight = CreateFrame("Frame")
  fight:RegisterEvent("PLAYER_REGEN_DISABLED")
  fight:RegisterEvent("PLAYER_REGEN_ENABLED")
  fight:SetScript("OnEvent", function(_, event)
    if event == "PLAYER_REGEN_ENABLED" then return closer.Repoint() end
    closer:SetAttribute("clickbutton", nil)
    closer:EnableMouse(false)
  end)
  -- the menu was closed after all: what the click asked for. A frame later: Blizzard's
  -- close (and its window manager) runs to its end first.
  frame:HookScript("OnHide", function()
    if not b.waiting then return end
    b.waiting = nil
    C_Timer.After(0, function() ns:SafeCall("Skin:gameMenu open", G.OpenConfig) end)
  end)
  G:RowBuilt(frame, panel, b)
  dressRow(rows, b, false)
  return b
end

-- Our panel and row hold a secure button, so in combat they can't be moved: placed once,
-- on the menu itself. (Not on its first button: that would lock Blizzard's button too.) The
-- menu starts its buttons at its own padding, so that is where our row ends.
local function place(frame, panel, own)
  local left, right, top = frame.leftPadding, frame.rightPadding, frame.topPadding
  own:SetHeight(ROW_H)
  own:SetPoint("BOTTOMLEFT", frame, "TOPLEFT", left, SECTION - top)
  own:SetPoint("BOTTOMRIGHT", frame, "TOPRIGHT", -right, SECTION - top)
  panel:SetPoint("LEFT", frame, "LEFT", 0, 0)
  panel:SetPoint("RIGHT", frame, "RIGHT", 0, 0)
  panel:SetPoint("BOTTOM", frame, "BOTTOM", 0, 0)
  panel:SetPoint("TOP", own, "TOP", 0, Skin.TITLE_H + GAP)
end

-- each opening, in combat too: looks only
local function refresh(frame)
  local rows = frame.skinRows
  for b in pairs(rows) do b.skinT = 0 end -- every open starts at rest
  local list = buttons(frame)
  for _, b in ipairs(list) do dressRow(rows, b, isReturn(b)) end
  -- the menu has just built its buttons: point our row at this "Return to Game"
  local closer = frame.skinShards.secureCloser
  closer.Repoint()
  G:Placed(firstButton(list), closer)
end

Skins:AddSkin("gameMenu", "Game menu", function()
  local frame = _G.GameMenuFrame
  if not frame then return false end

  Skin:Strip(frame)
  hide(frame.Border)
  hide(frame.NineSlice)
  local header = frame.Header or _G.GameMenuFrameHeader
  if header and header.IsObjectType and header:IsObjectType("Texture") then
    hide(header)
  elseif header then
    Skin:Strip(header)
  end

  -- our panel behind the menu's own frame (its level stays Blizzard's)
  local panel = CreateFrame("Frame", nil, frame, "BackdropTemplate")
  panel:SetFrameLevel(math.max(0, frame:GetFrameLevel() - 1))
  Kit:Panel(panel)
  frame.skinPanel = panel
  local line = Kit:Divider(panel)
  line:SetPoint("TOPLEFT", 0, -Skin.TITLE_H)
  line:SetPoint("TOPRIGHT", 0, -Skin.TITLE_H)

  -- the title, centred in our title row
  local title = (header and header.Text) or _G.GameMenuFrameHeaderText
  if title and title.IsObjectType and title:IsObjectType("FontString") then
    Skin:Text(title, "title")
    title:SetJustifyH("CENTER")
    Skin:Pin(title, { "CENTER", panel, "TOP", 0, -Skin.TITLE_H / 2 })
  else
    title = Kit:Text(panel, "title")
    title:SetPoint("CENTER", panel, "TOP", 0, -Skin.TITLE_H / 2)
    title:SetText(MAINMENU_BUTTON or "Game Menu")
  end

  -- Blizzard's gamepad focus glow (FocusEffects.lua FrameGlow: a gold frame on
  -- the dialog's bounds and its header's) misses our panel and title row: kept
  -- invisible. The pad's arrow and our rows' hover state show the focus.
  local glow = frame.FrameGlow
  if glow then
    glow:SetAlpha(0)
    hooksecurefunc(glow, "SetAlpha", function(g, a) if a ~= 0 then g:SetAlpha(0) end end)
  end

  frame.skinRows = {}
  frame.skinShards = shardsRow(frame, panel, frame.skinRows)
  panel:SetScript("OnUpdate", function(_, elapsed) tick(frame.skinRows, elapsed) end)

  ns:RunAfterCombat(function() place(frame, panel, frame.skinShards) end)
  refresh(frame)
  -- after Blizzard's OnShow (which builds the buttons): dress new ones
  frame:HookScript("OnShow", function(f) ns:SafeCall("Skin:gameMenu", refresh, f) end)
end)
