local ns = Shards -- the core's namespace (this file is part of a load-on-demand pack)

-- The emote picker: what Blizzard's chat menu button held and our chat's channel menu doesn't.
--   Emotes   the common ones with an icon, then the rest of Blizzard's list as commands
--   Voice    the emotes your character says aloud
--   below    Macros, and the language you speak when you know more than one
-- One panel, opened by the button on the chat (ChatCopy.lua), by the one beside the action
-- bars (Emotes.lua), by its key binding and by /shards emotes. Its look (grid or list, close
-- after picking) is the Emotes module's. With a gamepad the same lists are a page of the
-- chat's keyboard (ChatPad.lua).
-- A click plays the emote (on your target, if you have one); Escape or a click elsewhere
-- closes the panel.

local Theme = ns.Theme
local Kit = ns.Kit

local Picker = {}
ns.EmotePicker = Picker

local MEDIA = [[Interface\AddOns\Shards\Media\Textures\Emotes\]]

-- name, slash command, emote token, icon, hover motion
Picker.COMMON = {
  { "Hi", "/hi", "HELLO", "hi", "pop" },
  { "Wave", "/wave", "WAVE", "wave", "wave" },
  { "Bye", "/bye", "BYE", "bye", "wave" },
  { "Thanks", "/thank", "THANK", "thanks", "pop" },
  { "Laugh", "/lol", "LAUGH", "laugh", "lift" },
  { "Cheer", "/cheer", "CHEER", "cheer", "pop" },
  { "Applaud", "/applaud", "APPLAUD", "applaud", "pop" },
  { "Dance", "/dance", "DANCE", "dance", "jig" },
  { "Chicken", "/chicken", "CHICKEN", "chicken", "jig" },
  { "Train", "/train", "TRAIN", "train", "jig" },
  { "Flex", "/flex", "FLEX", "flex", "tilt" },
  { "Roar", "/roar", "ROAR", "roar", "pop" },
  { "Bow", "/bow", "BOW", "bow", "tilt" },
  { "Salute", "/salute", "SALUTE", "salute", "tilt" },
  { "Kiss", "/kiss", "KISS", "kiss", "pop" },
  { "Cry", "/cry", "CRY", "cry", "lift" },
  { "Angry", "/angry", "ANGRY", "angry", "jig" },
  { "Gasp", "/gasp", "GASP", "gasp", "pop" },
  { "Shrug", "/shrug", "SHRUG", "shrug", "tilt" },
  { "Sleep", "/sleep", "SLEEP", "sleep", "tilt" },
  { "Spit", "/spit", "SPIT", "spit", "lift" },
}
for _, e in ipairs(Picker.COMMON) do e[4] = MEDIA .. e[4] end
Picker.ICON = MEDIA .. "launcher"

--------------------------------------------------------------------------
-- The lists: Blizzard's own, each { name, command, token }
--------------------------------------------------------------------------

local function commandOf(token)
  for i = 1, MAXEMOTEINDEX do
    if _G["EMOTE" .. i .. "_TOKEN"] == token then return _G["EMOTE" .. i .. "_CMD1"] end
  end
end

local WAR_CRY = { FORTHEALLIANCE = "Alliance", FORTHEHORDE = "Horde" }

local function listOf(tokens, skip)
  local out = {}
  local faction = UnitFactionGroup("player")
  for _, token in ipairs(tokens or {}) do
    if not skip[token] and (not WAR_CRY[token] or WAR_CRY[token] == faction) then
      local command = commandOf(token)
      if command then out[#out + 1] = { command, command, token } end
    end
  end
  return out
end

-- the rest of Blizzard's emotes with an animation
function Picker:More()
  if not self.more then
    local common = {}
    for _, e in ipairs(self.COMMON) do common[e[3]] = true end
    self.more = listOf(EmoteList, common)
  end
  return self.more
end

function Picker:Voice()
  self.voice = self.voice or listOf(TextEmoteSpeechList, {})
  return self.voice
end

function Picker:Play(emote)
  ns:SafeCall("Emotes:play", C_ChatInfo.PerformEmote, emote[3])
end

--------------------------------------------------------------------------
-- Macros: Blizzard's window, opened by its own /macro from a secure button (from our code
-- ShowUIPanel taints; CLAUDE.md "Taint"). The button is no part of the panel, or the panel
-- couldn't be shown or hidden in a fight: it lies over a widget, on the screen's coordinates,
-- and is gone before a fight starts.
--------------------------------------------------------------------------

function Picker:MacrosAllowed()
  return not C_GameRules.IsGameRuleActive(Enum.GameRule.MacrosDisabled)
end

local function buildMacros()
  if Picker.macros or not Picker:MacrosAllowed() then return end
  local b = CreateFrame("Button", "ShardsMacrosButton1", UIParent, "SecureActionButtonTemplate")
  b:Hide()
  b:RegisterForClicks("AnyUp")
  b:SetAttribute("useOnKeyDown", false)
  b:SetAttribute("type", "macro")
  b:SetAttribute("macrotext", SLASH_MACRO1)
  -- the widget under it looks pointed at and pressed
  for _, script in ipairs({ "OnEnter", "OnLeave", "OnMouseDown", "OnMouseUp" }) do
    b:SetScript(script, function(self, ...)
      local fn = self.over and self.over:GetScript(script)
      if fn then fn(self.over, ...) end
    end)
  end
  b:HookScript("PostClick", function() Picker:Close() end)
  b:RegisterEvent("PLAYER_REGEN_DISABLED")
  b:RegisterEvent("PLAYER_REGEN_ENABLED")
  b:SetScript("OnEvent", function(self, event)
    if event == "PLAYER_REGEN_DISABLED" then self:Hide() end -- (still allowed: lockdown comes after)
    Picker:UpdateMacros(event == "PLAYER_REGEN_DISABLED")
  end)
  Picker.macros = b
end

-- called by the modules that open the picker, as they start
function Picker:Prepare()
  ns:RunAfterCombat(buildMacros)
end

-- lay the secure button over a widget (nil: put it away)
function Picker:CoverMacros(widget)
  local b = self.macros
  if not b or InCombatLockdown() then return end
  b.over = widget
  local left, bottom, width, height
  if widget and widget:IsVisible() then left, bottom, width, height = widget:GetScaledRect() end
  if not left then b:Hide() return end
  local scale = UIParent:GetEffectiveScale()
  b:ClearAllPoints()
  b:SetPoint("BOTTOMLEFT", UIParent, "BOTTOMLEFT", left / scale, bottom / scale)
  b:SetSize(width / scale, height / scale)
  b:SetFrameStrata(widget:GetFrameStrata())
  b:SetFrameLevel(widget:GetFrameLevel() + 10)
  b:Show()
end

--------------------------------------------------------------------------
-- Language. Desktop only: it is a field of the input box that Blizzard's gamepad UI reads as the
-- chat takes the pad (FocusGamepad), and one written by us would taint its key bindings.
--------------------------------------------------------------------------

function Picker:Language()
  local id = DEFAULT_CHAT_FRAME.editBox.languageID or select(2, GetDefaultLanguage())
  for i = 1, GetNumLanguages() do
    local name, languageID = GetLanguageByIndex(i)
    if languageID == id then return name, id end
  end
  return (GetDefaultLanguage()), id
end

local function speak(name, id)
  for i = 1, NUM_CHAT_WINDOWS or 10 do
    local frame = _G["ChatFrame" .. i]
    if frame and frame.editBox then frame.editBox:SetGameLanguage(name, id) end
  end
  Picker:UpdateFooter()
end

local function languageMenu(owner)
  local _, current = Picker:Language()
  local items = {}
  for i = 1, GetNumLanguages() do
    local name, id = GetLanguageByIndex(i)
    items[i] = { text = name, checked = id == current, func = function() speak(name, id) end }
  end
  Kit:Menu(owner, items, { anchor = "BOTTOMRIGHT", relPoint = "TOPRIGHT", y = 4, width = 140 })
end

--------------------------------------------------------------------------
-- Hover motion: one short animation on the icon
--------------------------------------------------------------------------

function Picker.AddMotion(tex, kind)
  local g = tex:CreateAnimationGroup()
  local function step(type, order, dur, setup)
    local a = g:CreateAnimation(type)
    a:SetOrder(order)
    a:SetDuration(dur)
    a:SetSmoothing("IN_OUT")
    setup(a)
  end
  if kind == "wave" then
    step("Rotation", 1, 0.14, function(a) a:SetDegrees(18); a:SetOrigin("BOTTOM", 0, 0) end)
    step("Rotation", 2, 0.2, function(a) a:SetDegrees(-32); a:SetOrigin("BOTTOM", 0, 0) end)
    step("Rotation", 3, 0.16, function(a) a:SetDegrees(14); a:SetOrigin("BOTTOM", 0, 0) end)
  elseif kind == "tilt" then
    step("Rotation", 1, 0.2, function(a) a:SetDegrees(12) end)
    step("Rotation", 2, 0.25, function(a) a:SetDegrees(-12) end)
  elseif kind == "pop" then
    step("Scale", 1, 0.15, function(a) a:SetScale(1.25, 1.25) end)
    step("Scale", 2, 0.2, function(a) a:SetScale(0.8, 0.8) end)
  elseif kind == "lift" then
    step("Translation", 1, 0.15, function(a) a:SetOffset(0, 3) end)
    step("Translation", 2, 0.2, function(a) a:SetOffset(0, -3) end)
  elseif kind == "jig" then
    step("Translation", 1, 0.08, function(a) a:SetOffset(-2, 0) end)
    step("Translation", 2, 0.14, function(a) a:SetOffset(4, 0) end)
    step("Translation", 3, 0.08, function(a) a:SetOffset(-2, 0) end)
  end
  return g
end

--------------------------------------------------------------------------
-- The panel
--------------------------------------------------------------------------

local PAD, TABS_H, FOOT_H = 6, 32, 38
local CELL, CELL_GAP, GRID_COLS = 40, 4, 7
local GRID_W = GRID_COLS * (CELL + CELL_GAP) - CELL_GAP
local LIST_W, ROW_H = 348, 24

local function option(key, default) return ns.Database:ModuleSetting("Emotes", key, default) end

local function setHover(item, on)
  item.bg:SetShown(on)
  if item.emote[4] then
    item.icon:SetVertexColor(Theme:Color(on and "ctCrit" or "textSecondary"))
    if on then
      item.motion:Stop()
      item.motion:Play()
    end
  else
    item.name:SetTextColor(Theme:Color(on and "text" or "textSecondary"))
  end
end

local function newItem(p)
  local item = CreateFrame("Button", nil, p)
  item.bg = item:CreateTexture(nil, "BACKGROUND")
  item.bg:SetAllPoints()
  item.bg:SetColorTexture(Theme:Color("raisedHover"))
  item.icon = item:CreateTexture(nil, "ARTWORK")
  item.motions = {}
  item.name = Theme:CreateFontString(item, 12)
  item.name:SetJustifyH("LEFT")
  item.name:SetWordWrap(false)
  item.cmd = Theme:CreateFontString(item, 11)
  item.cmd:SetPoint("RIGHT", -8, 0)
  item.cmd:SetTextColor(Theme:Color("textMuted"))
  item:RegisterForClicks("LeftButtonUp")
  item:SetScript("OnEnter", function()
    setHover(item, true)
    Picker:ShowName(item.emote)
  end)
  item:SetScript("OnLeave", function()
    setHover(item, false)
    Picker:ShowName(nil)
  end)
  item:SetScript("OnClick", function()
    Picker:Play(item.emote)
    if option("closeOnPick", true) then Picker:Close() end
  end)
  return item
end

-- the emote under the cursor, on the tabs' row: a grid cell has no words
function Picker:ShowName(emote)
  local text = self.panel.hovered
  if emote and emote[1] ~= emote[2] then text:SetText(emote[1] .. "  " .. emote[2])
  else text:SetText(emote and emote[2] or "on your target") end
  text:SetTextColor(Theme:Color(emote and "text" or "textMuted"))
end

local function divider(p)
  local line = p:CreateTexture(nil, "ARTWORK")
  line:SetHeight(1)
  line:SetColorTexture(Theme:Color("divider"))
  return line
end

local function newTab(p, id, label)
  local tab = CreateFrame("Button", nil, p)
  tab:SetID(id)
  tab.Text = Theme:CreateFontString(tab, 12, "OVERLAY", nil, "semibold")
  tab.Text:SetText(label)
  tab:SetScript("OnClick", function()
    p.selectedTab = id
    Picker:Refresh()
  end)
  ns.Skin:Tab(tab, p)
  tab:SetSize((ns.Compat.Plain(tab.Text:GetStringWidth()) or 40) + 24, 28)
  return tab
end

local function build()
  local p = CreateFrame("Frame", "ShardsEmotesFrame", UIParent, "BackdropTemplate")
  p:SetFrameStrata("DIALOG")
  p:SetClampedToScreen(true)
  p:EnableMouse(true)
  Theme:ApplyBackdrop(p, "panel")
  Theme:CreateShadow(p, 2)
  p:Hide()
  table.insert(UISpecialFrames, p:GetName()) -- Escape closes it
  p.items = {}
  p.selectedTab = 1
  p.tabs = { newTab(p, 1, "Emotes"), newTab(p, 2, "Voice") }
  p.tabs[1]:SetPoint("TOPLEFT", PAD, -2)
  p.tabs[2]:SetPoint("LEFT", p.tabs[1], "RIGHT", 2, 0)
  p.hovered = Theme:CreateFontString(p, 11)
  p.hovered:SetPoint("RIGHT", p, "TOPRIGHT", -PAD - 8, -16)
  p.tabLine, p.moreLine, p.footLine = divider(p), divider(p), divider(p)

  p.macros = Kit:Button(p, "Macros", "secondary")
  p.macros:SetPoint("BOTTOMLEFT", PAD, PAD)
  p.language = Kit:Button(p, "", "ghost", function(b) languageMenu(b) end)
  p.language:SetPoint("BOTTOMRIGHT", -PAD, PAD)

  -- a click anywhere else closes it
  p:SetScript("OnShow", function() p:RegisterEvent("GLOBAL_MOUSE_DOWN") end)
  p:SetScript("OnHide", function()
    p:UnregisterEvent("GLOBAL_MOUSE_DOWN")
    Picker:CoverMacros(nil)
  end)
  p:SetScript("OnEvent", function()
    local menu = _G.ShardsMenuFrame -- the languages
    if p:IsMouseOver() or (p.owner and p.owner:IsMouseOver()) or (menu and menu:IsShown() and menu:IsMouseOver()) then return end
    p:Hide()
  end)
  Picker.panel = p
  return p
end

-- count entries from the first one, in columns of rows or as grid cells; returns the height used
local function place(p, used, list, top, width, grid)
  local cols = grid and GRID_COLS or 2
  local w = grid and CELL or width / 2
  local h = grid and CELL or ROW_H
  local gap = grid and CELL_GAP or 0
  for i, emote in ipairs(list) do
    local item = p.items[used + i]
    if not item then item = newItem(p); p.items[used + i] = item end
    item.emote = emote
    local col, row = (i - 1) % cols, math.floor((i - 1) / cols)
    item:SetSize(w, h)
    item:ClearAllPoints()
    item:SetPoint("TOPLEFT", p, "TOPLEFT", PAD + col * (w + gap), -top - row * (h + gap))
    local icon = emote[4]
    item.icon:SetShown(icon ~= nil)
    item.icon:ClearAllPoints()
    if icon then
      item.icon:SetTexture(icon)
      local kind = emote[5]
      item.motions[kind] = item.motions[kind] or Picker.AddMotion(item.icon, kind)
      item.motion = item.motions[kind]
      item.icon:SetSize(grid and 22 or 16, grid and 22 or 16)
      item.icon:SetPoint(grid and "CENTER" or "LEFT", grid and 0 or 8, 0)
    end
    item.name:SetShown(not grid)
    item.name:SetText(emote[1])
    item.name:SetTextColor(Theme:Color("text"))
    item.name:ClearAllPoints()
    item.name:SetPoint("LEFT", icon and 32 or 8, 0)
    item.cmd:SetShown(not grid and emote[1] ~= emote[2])
    item.cmd:SetText(emote[2])
    setHover(item, false)
    item:Show()
  end
  return math.ceil(#list / cols) * (h + gap) - gap
end

local function lineAt(p, line, y, width)
  line:ClearAllPoints()
  line:SetPoint("TOPLEFT", PAD, -y)
  line:SetWidth(width)
  line:Show()
end

function Picker:UpdateMacros(fight)
  local p = self.panel
  if not p or not p:IsShown() then return end
  p.macros:SetEnabled(self.macros ~= nil and not fight and not InCombatLockdown())
  if not fight then self:CoverMacros(p.macros:IsShown() and p.macros or nil) end
end

function Picker:UpdateFooter()
  local p = self.panel
  if not p then return end
  p.language:SetLabel(self:Language() or "")
end

-- everything for the tab in front and the module's look
function Picker:Refresh()
  local p = self.panel
  local grid = option("layout", "list") ~= "list"
  local width = grid and GRID_W or LIST_W
  p:SetWidth(width + PAD * 2)
  ns.Skin:PaintTabs(p)
  self:ShowName(nil)
  lineAt(p, p.tabLine, TABS_H - 1, width)
  p.moreLine:Hide()

  local y, used = TABS_H + PAD, 0
  if p.selectedTab == 2 then
    local list = self:Voice()
    y = y + place(p, 0, list, y, width, false)
    used = #list
  else
    y = y + place(p, 0, self.COMMON, y, width, grid)
    used = #self.COMMON
    local more = self:More()
    if #more > 0 then
      lineAt(p, p.moreLine, y + 5, width)
      y = y + 11
      y = y + place(p, used, more, y, width, false)
      used = used + #more
    end
  end
  for i = used + 1, #p.items do p.items[i]:Hide() end
  y = y + PAD

  local macros, languages = self:MacrosAllowed(), GetNumLanguages() > 1
  p.macros:SetShown(macros)
  p.language:SetShown(languages)
  p.footLine:SetShown(macros or languages)
  if macros or languages then
    lineAt(p, p.footLine, y, width)
    y = y + FOOT_H
  end
  p:SetHeight(y)
  self:UpdateFooter()
  self:UpdateMacros()
  C_Timer.After(0, function() self:UpdateMacros() end) -- pushed back onto the screen by now
end

-- above the button that opened it, or below when that is in the top half of the screen;
-- without one: above the middle of the action bars
function Picker:Anchor()
  local p = self.panel
  if not p then return end
  local owner = p.owner
  p:ClearAllPoints()
  local _, y
  if owner then _, y = owner:GetCenter() end
  if not y then
    p:SetPoint("BOTTOM", UIParent, "BOTTOM", 0, 220)
  elseif y * owner:GetEffectiveScale() > UIParent:GetHeight() * UIParent:GetEffectiveScale() / 2 then
    p:SetPoint("TOPLEFT", owner, "BOTTOMLEFT", 0, -6)
  else
    p:SetPoint("BOTTOMLEFT", owner, "TOPLEFT", 0, 6)
  end
  self:UpdateMacros()
end

function Picker:IsOpen(owner)
  local p = self.panel
  return p ~= nil and p:IsShown() and (owner == nil or p.owner == owner)
end

function Picker:Close()
  if self.panel then self.panel:Hide() end
end

-- owner: the button pressed (nil: a key binding or /shards emotes: at the button beside the
-- action bars if there is one, else at the chat's)
function Picker:Toggle(owner)
  if self:IsOpen() and (owner == nil or self.panel.owner == owner) then return self:Close() end
  local p = self.panel or build()
  p.owner = owner or self.home or self.chatButton
  self:Anchor()
  p:Show()
  self:Refresh()
end

-- a setting of the Emotes module changed
function Picker:Changed()
  if self:IsOpen() then self:Refresh() end
end

-- the key binding and /shards emotes; false: nothing here is on
function Picker:Available()
  return ns:IsModuleActive("Emotes") or ns:IsModuleActive("Chat")
end
