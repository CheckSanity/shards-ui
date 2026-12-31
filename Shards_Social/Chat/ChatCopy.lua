local ns = Shards -- the core's namespace (this file is part of a load-on-demand pack)

-- Chat copy and jump-to-latest.
--   copy button  top-right of the chat: the whole tab as plain, selected
--                text, opened right over the chat (right-click: Channels)
--   one line     click a line's time: that line goes into the input box,
--                selected, ready for Ctrl+C (ChatLines.lua)
--   jump pill    scrolled up? new messages don't move you; "3 new" brings
--                you back to the bottom.
-- Secret and protected lines are left out of the copy text (the game
-- doesn't allow reading them).

local M = ns:GetModule("Chat")
local Theme = ns.Theme
local IsSecret = ns.Compat.IsSecret

--------------------------------------------------------------------------
-- Copy window
--------------------------------------------------------------------------

local function plainLine(msg)
  return M.PlainText and M.PlainText(msg) or msg
end

local function isProtected(msg)
  return msg:find("|K", 1, true) ~= nil
end

function M:CopyText(frame)
  local lines = {}
  for i = 1, frame:GetNumMessages() do
    local msg = frame:GetMessageInfo(i)
    if msg and not IsSecret(msg) and not isProtected(msg) then
      table.insert(lines, plainLine(msg))
    end
  end
  return table.concat(lines, "\n")
end

function M:CreateCopyWindow()
  -- opens right over the chat panel, same size: the chat turns into its text
  local f = CreateFrame("Frame", "ShardsChatCopyFrame", UIParent, "BackdropTemplate")
  f:SetSize(480, 300)
  f:SetFrameStrata("DIALOG")
  f:EnableMouse(true)
  Theme:ApplyBackdrop(f, "panel")
  Theme:CreateShadow(f, 3)
  table.insert(UISpecialFrames, f:GetName()) -- Escape closes it
  f:Hide()

  local title = Theme:CreateFontString(f, 13, nil, nil, "heading")
  title:SetPoint("TOPLEFT", 14, -12)
  title:SetText("Copy chat")
  f.title = title
  local hint = Theme:CreateFontString(f, 11)
  hint:SetPoint("LEFT", title, "RIGHT", 10, 0)
  hint:SetTextColor(Theme:Color("textMuted"))
  hint:SetText("selected · Ctrl+C to copy · Esc closes")

  local close = CreateFrame("Button", nil, f)
  close:SetSize(20, 20)
  close:SetPoint("TOPRIGHT", -8, -8)
  close.text = Theme:CreateFontString(close, 14)
  close.text:SetPoint("CENTER")
  close.text:SetText("×")
  close.text:SetTextColor(Theme:Color("textSecondary"))
  close:SetScript("OnClick", function() f:Hide() end)

  local scroll = CreateFrame("ScrollFrame", nil, f)
  scroll:SetPoint("TOPLEFT", 14, -40)
  scroll:SetPoint("BOTTOMRIGHT", -14, 14)
  scroll:EnableMouseWheel(true)
  local box = CreateFrame("EditBox", nil, scroll)
  box:SetMultiLine(true)
  box:SetAutoFocus(false)
  box:SetFont(Theme.media.font, Theme:TextSize(12), "")
  box:SetWidth(590)
  box:SetScript("OnEscapePressed", function() f:Hide() end)
  scroll:SetScrollChild(box)
  scroll:SetScript("OnMouseWheel", function(sf, delta)
    local v = sf:GetVerticalScroll() - delta * 40
    sf:SetVerticalScroll(math.max(0, math.min(v, sf:GetVerticalScrollRange())))
  end)
  f.box, f.scroll = box, scroll
  self.copyFrame = f
end

function M:OpenCopy()
  local frame = M.FrontFrame() or _G.ChatFrame1
  local f = self.copyFrame
  if f:IsShown() then f:Hide() return end
  f:ClearAllPoints()
  if self.dockPanel then
    f:SetAllPoints(self.dockPanel)
  else
    f:SetPoint("BOTTOMLEFT", frame, "BOTTOMLEFT", -16, -46)
    f:SetSize(frame:GetWidth() + 32, frame:GetHeight() + 82)
  end
  f.box:SetWidth(math.max(200, f:GetWidth() - 28))
  local name = frame.GetID and GetChatWindowInfo and GetChatWindowInfo(frame:GetID())
  f.title:SetText("Copy · " .. (name or "Chat"))
  f.box:SetText(self:CopyText(frame))
  f:Show()
  f.box:SetFocus()
  f.box:HighlightText()
  C_Timer.After(0, function() f.scroll:SetVerticalScroll(f.scroll:GetVerticalScrollRange()) end)
end

--------------------------------------------------------------------------
-- Copy button (top-right of the chat; visible while hovering or typing)
--------------------------------------------------------------------------

function M:CreateCopyButton()
  local anchor = _G.ChatFrame1
  local b = CreateFrame("Button", nil, UIParent)
  b:SetSize(20, 20)
  b:SetPoint("BOTTOMRIGHT", anchor, "TOPRIGHT", 4, 4)
  b:SetFrameStrata("MEDIUM")
  b:RegisterForClicks("LeftButtonUp", "RightButtonUp")
  b.icon = b:CreateTexture(nil, "ARTWORK")
  b.icon:SetTexture(M.TEX .. [[Chat\copy]])
  b.icon:SetSize(15, 15)
  b.icon:SetPoint("CENTER")
  b.icon:SetVertexColor(Theme:Color("textSecondary"))
  b:SetScript("OnClick", function(_, button)
    if button == "RightButton" then
      if ToggleChannelFrame then ToggleChannelFrame() end
    else
      self:OpenCopy()
    end
  end)
  b:SetScript("OnEnter", function()
    b.icon:SetVertexColor(Theme:Color("text"))
    ns.Hint:Show(b, "Copy chat", "Right-click: channels")
  end)
  b:SetScript("OnLeave", function()
    b.icon:SetVertexColor(Theme:Color("textSecondary"))
    ns.Hint:Hide(b)
  end)
  b:SetAlpha(0)
  self.copyButton = b
end

-- from M:Tick: the copy button and the eye follow hover / typing. True while one moves.
local function follow(b, active, elapsed)
  if not b then return false end
  local want = (active or b:IsMouseOver()) and 1 or 0
  local a = b:GetAlpha()
  if a == want then return false end
  a = want > a and math.min(1, a + elapsed * 6) or math.max(0, a - elapsed * 1.5)
  b:SetAlpha(a)
  return a ~= want
end

function M:UpdateButtons(elapsed)
  local copy = follow(self.copyButton, self.dockActive, elapsed)
  local emotes = follow(self.emoteButton, self.dockActive or ns.EmotePicker:IsOpen(self.emoteButton), elapsed)
  return follow(self.pinButton, self.dockActive, elapsed) or copy or emotes
end

-- the smile: emotes, voice, macros and language (Emotes/Picker.lua)
function M:CreateEmoteButton()
  local b = CreateFrame("Button", nil, UIParent)
  b:SetSize(20, 20)
  b:SetPoint("RIGHT", self.pinButton, "LEFT", -2, 0)
  b:SetFrameStrata("MEDIUM")
  b.icon = b:CreateTexture(nil, "ARTWORK")
  b.icon:SetTexture(ns.EmotePicker.ICON)
  b.icon:SetSize(16, 16)
  b.icon:SetPoint("CENTER")
  b.icon:SetVertexColor(Theme:Color("textSecondary"))
  b:SetScript("OnClick", function()
    ns.Hint:Hide(b)
    ns.EmotePicker:Toggle(b)
  end)
  b:SetScript("OnEnter", function()
    b.icon:SetVertexColor(Theme:Color("text"))
    ns.Hint:Show(b, "Emotes", "Voice, macros and language too")
  end)
  b:SetScript("OnLeave", function()
    b.icon:SetVertexColor(Theme:Color("textSecondary"))
    ns.Hint:Hide(b)
  end)
  b:SetAlpha(0)
  self.emoteButton = b
  ns.EmotePicker:Prepare()
  self:ApplyEmoteButton()
end

function M:ApplyEmoteButton()
  local b = self.emoteButton
  if not b then return end
  local on = self.db.emoteButton ~= false
  b:SetShown(on)
  ns.EmotePicker.chatButton = on and b or nil
  self:Once("LayTabs") -- the tabs take its room, or give it
end

-- the eye: chat always shown, or fading when idle (shared, Core/Fade.lua);
-- your click wins over Group Mode until the group changes
function M:CreatePinButton()
  local b = ns.Fade:Eye(UIParent, {
    module = self,
    get = function() return self:Pinned() end,
    after = function() self.pinOverride = nil end,
  })
  b:SetPoint("RIGHT", self.copyButton, "LEFT", -2, 0)
  b:SetFrameStrata("MEDIUM")
  b:SetAlpha(0)
  self.pinButton = b
end

--------------------------------------------------------------------------
-- Jump to latest
--------------------------------------------------------------------------

function M:AddJumpPill(frame)
  if frame.shardsJump or not frame.AtBottom then return end
  local b = CreateFrame("Button", nil, frame)
  b:SetHeight(20)
  b:SetPoint("BOTTOM", frame, "BOTTOM", 0, 2)
  b:SetFrameLevel(frame:GetFrameLevel() + 5)
  local pill = M.CreatePill(b, "BACKGROUND")
  pill:Place({ b, "LEFT", 0 }, { b, "RIGHT", 0 }, nil, nil, 20)
  pill:SetColor(0.16, 0.16, 0.17, 0.95)
  b.text = Theme:CreateFontString(b, 11)
  b.text:SetPoint("CENTER", -6, 0)
  b.icon = b:CreateTexture(nil, "ARTWORK")
  b.icon:SetTexture(M.TEX .. [[Chat\down]])
  b.icon:SetSize(11, 11)
  b.icon:SetPoint("LEFT", b.text, "RIGHT", 4, 0)
  b.icon:SetVertexColor(Theme:Color("text"))
  b.count = 0
  b:Hide()
  b:SetScript("OnClick", function()
    frame:ScrollToBottom()
  end)
  frame.shardsJump = b

  local function refresh()
    if frame:AtBottom() then
      b.count = 0
      b:Hide()
    end
  end
  hooksecurefunc(frame, "AddMessage", function()
    if frame:AtBottom() then return end
    b.count = b.count + 1
    b.text:SetText(b.count .. " new")
    b:SetWidth(b.text:GetStringWidth() + 36)
    b:Show()
  end)
  hooksecurefunc(frame, "ScrollToBottom", refresh)
  frame:HookScript("OnMouseWheel", refresh)
end

function M:SetupCopy()
  self:CreateCopyWindow()
  self:CreateCopyButton()
  self:CreatePinButton()
  self:CreateEmoteButton()
end
