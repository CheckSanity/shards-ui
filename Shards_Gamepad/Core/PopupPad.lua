local ns = Shards -- the core's namespace (this file is part of a load-on-demand pack)

-- The questions of Core/Popup.lua while Blizzard's gamepad UI is on. A popup is a window of
-- Blizzard's navigation, and shown from our code it is taken in from our call: that taints its
-- state and gamepad targeting is refused (docs/GAMEPAD.md "Taint"). So the same dialog is drawn
-- by us, as a window we walk ourselves (ns.Pad:Walk): its text, its buttons, its edit box;
-- OnShow / OnAccept / OnCancel get a stand-in for the popup (editBox, EditBox, GetEditBox, data,
-- data2), so the dialog definitions stay as they are. A picks, B cancels.
-- No guard: it also works for a UI built for Desktop when the option was only just turned on.

local Popup = ns.Popup

local W, PAD = 340, 16

local function build(reloads)
  local Theme, Kit = ns.Theme, ns.Kit
  local f = CreateFrame("Frame", nil, UIParent, "BackdropTemplate")
  f:SetFrameStrata("FULLSCREEN_DIALOG")
  f:SetPoint("TOP", UIParent, "TOP", 0, -160)
  f:SetWidth(W)
  f:EnableMouse(true)
  f:SetClampedToScreen(true)
  Kit:Panel(f)
  Theme:CreateShadow(f, 3)
  f.text = Theme:CreateFontString(f, 13, "OVERLAY", nil, "medium")
  f.text:SetPoint("TOPLEFT", PAD, -PAD)
  f.text:SetPoint("TOPRIGHT", -PAD, -PAD)
  f.text:SetJustifyH("LEFT")
  f.text:SetSpacing(3)
  f.text:SetTextColor(Theme:Color("text"))

  local ui = CreateFrame("Frame", nil, f) -- ours to walk: Blizzard's navigation passes it over
  ui:SetAllPoints()
  local eb = CreateFrame("EditBox", nil, ui)
  eb:SetHeight(28)
  eb:SetAutoFocus(false)
  eb:SetFont(Theme:Font("medium"), 12, "")
  eb:SetTextColor(Theme:Color("text"))
  eb:SetTextInsets(8, 8, 0, 0)
  eb.bg = eb:CreateTexture(nil, "BACKGROUND")
  eb.bg:SetAllPoints()
  eb.bg:SetColorTexture(Theme:Color("raised"))
  eb:SetScript("OnEnterPressed", function() Popup:Answer(true) end)
  eb:SetScript("OnEscapePressed", function(self) self:ClearFocus() end)
  eb.padActions = function() return { PAD1 = { "Type", function() eb:SetFocus() end } } end
  f.editBox = eb

  f.yes = Kit:Button(ui, "OK", "primary", not reloads and function() Popup:Answer(true) end or nil, 110,
    reloads and "SecureActionButtonTemplate" or nil)
  f.no = Kit:Button(ui, "Cancel", "secondary", function() Popup:Answer(false) end, 110)
  f.no:SetPoint("BOTTOMRIGHT", -PAD, PAD)
  f.yes:SetPoint("RIGHT", f.no, "LEFT", -8, 0)
  f:Hide()

  -- (Walk, not Attach: also when the gamepad UI was only just turned on)
  f.walk = ns.Pad:Walk(f, {
    ui = ui, own = true,
    items = function() return { eb, f.yes, f.no } end,
    first = function()
      local spec = Popup.spec
      return spec and (spec.input and eb or spec.careful and f.no) or f.yes
    end,
    close = function() Popup:Answer(false) end,
    secure = reloads and { PAD1 = { label = "Select", button = "LeftButton",
      match = function(cur) return cur == f.yes end, target = function() return f.padYes end } } or nil,
  })
  if not reloads then Popup.frame = f end
  return f
end

-- The question whose yes reloads the UI (spec.reload). The game refuses a reload from our code when the
-- pad presses the button, so its yes is a secure button that runs /reload; what goes before (saving the
-- choice) is done in PreClick. A window of its own: a secure button in it means it can't be shown or
-- hidden in a fight, which the others may be.
local function reloadFrame()
  local f = Popup.reloadFrame
  if f then return f end
  f = build(true)
  Popup.reloadFrame = f
  -- A presses a button of its own, by name and on the press: the release may still be the A that asked
  f.padYes = CreateFrame("Button", "ShardsReloadButton1", f, "SecureActionButtonTemplate")
  f.padYes:SetSize(1, 1)
  f.padYes:SetPoint("CENTER", f.yes)
  f.padYes:EnableMouse(false)
  ns.Pad:Ignore(f.padYes)
  f.padYes:RegisterForClicks("AnyDown")
  f.padYes:SetAttribute("useOnKeyDown", true)
  f.yes:RegisterForClicks("AnyUp")
  f.yes:SetAttribute("useOnKeyDown", false)
  local function before()
    local spec = Popup.spec
    if not spec then return end
    ns.Reload.coming = true -- Reload:Now in accept has nothing to do
    if spec.accept then ns:SafeCall("Popup:answer", spec.accept) end
    ns.Reload.coming = nil
    C_Timer.After(0.5, function() Popup:Close(true); ns.Reload:Say() end) -- still here: refused
  end
  for _, b in ipairs({ f.yes, f.padYes }) do
    b:SetAttribute("type", "macro")
    b:SetAttribute("macrotext", "/reload")
    b:SetScript("PreClick", before)
  end
  return f
end

-- what the dialog's own functions get as "the popup"
local function standIn(f, data, data2)
  local eb = f.editBox
  return {
    data = data, data2 = data2, editBox = eb, EditBox = eb,
    GetEditBox = function() return eb end,
    Hide = function() Popup:Close() end,
    text = f.text,
  }
end

local function open(spec)
  Popup:Close(true)
  local f = spec.reload and not InCombatLockdown() and reloadFrame() or Popup.frame or build()
  Popup.shown = f
  Popup.spec = spec
  f.text:SetText(spec.text or "")
  f.yes:SetLabel(spec.acceptText or OKAY or "OK", true)
  f.no:SetLabel(spec.cancelText or CANCEL or "Cancel", true)
  ns.Kit:DressButton(f.yes, spec.danger and "danger" or "primary")
  f.no:SetShown(spec.cancelText ~= false)
  local eb = f.editBox
  eb:SetText("")
  eb:SetMaxLetters(spec.maxLetters or 0)
  eb:SetShown(spec.input and true or false)
  eb:ClearAllPoints()
  eb:SetPoint("TOPLEFT", f.text, "BOTTOMLEFT", 0, -12)
  eb:SetPoint("TOPRIGHT", f.text, "BOTTOMRIGHT", 0, -12)
  local th = ns.Compat.Plain(f.text:GetStringHeight()) or 16
  f:SetHeight(PAD + th + (spec.input and (12 + 28) or 0) + 16 + 30 + PAD)
  f.walk:Reset()
  f:Show()
  f:Raise()
  if spec.onShow then pcall(spec.onShow) end
  PlaySound(SOUNDKIT and SOUNDKIT.IG_MAINMENU_OPEN or 850)
  -- a question has the pad, whatever had it: the menu or window that asked may be closing now
  for _, wait in ipairs({ 0, 0.15 }) do
    C_Timer.After(wait, function() if Popup.spec == spec then ns.Pad:TakeFocus(f) end end)
  end
end

-- yes: accept; no: cancel. Either way the dialog closes first (its accept
-- may open another).
function Popup:Answer(yes)
  local spec = self.spec
  if not spec then return end
  self:Close(true)
  local fn = yes and spec.accept or spec.cancel
  if fn then ns:SafeCall("Popup:answer", fn) end
end

function Popup:Close(quiet)
  local f = self.shown
  self.spec = nil
  if f and f:IsShown() then
    if f == self.reloadFrame and InCombatLockdown() then return ns:RunAfterCombat(function() f:Hide() end) end
    if f.editBox:HasFocus() then f.editBox:ClearFocus() end
    f:Hide()
    if not quiet then PlaySound(SOUNDKIT and SOUNDKIT.IG_MAINMENU_CLOSE or 851) end
  end
end

-- Popup:Ask's spec, as it is
function Popup:PadAsk(spec)
  local f = self.frame or build()
  local own = {
    text = spec.text, acceptText = spec.acceptText, cancelText = spec.cancelText, danger = spec.danger, careful = spec.careful,
    reload = spec.reload,
    input = spec.input, maxLetters = spec.maxLetters,
    onShow = spec.input and function()
      f.editBox:SetText(spec.value or "")
      f.editBox:HighlightText()
    end or nil,
    accept = spec.accept and function() spec.accept(f.editBox:GetText() or "") end,
    cancel = spec.cancel,
  }
  open(own)
end

-- d: a dialog of StaticPopupDialogs
function Popup:PadShow(d, text1, text2, data, data2)
  local f = self.frame or build()
  local ok, text = pcall(string.format, d.text or "", text1 or "", text2 or "")
  local me = standIn(f, data, data2)
  open({
    text = ok and text or d.text,
    acceptText = d.button1, cancelText = d.button2 or false,
    danger = d.showAlert, reload = d.reload,
    input = d.hasEditBox, maxLetters = d.maxLetters,
    onShow = d.OnShow and function() d.OnShow(me, data) end,
    accept = d.OnAccept and function() d.OnAccept(me, data, data2) end,
    cancel = d.OnCancel and function() d.OnCancel(me, data, "clicked") end,
  })
end
