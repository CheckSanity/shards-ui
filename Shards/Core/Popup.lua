local addonName, ns = ...

-- ns.Popup — every question Shards asks (yes / no, or a name to type).
--
--   ns.Popup:Show(name, text1, text2, data)  -- as StaticPopup_Show, for a
--                                            -- dialog in StaticPopupDialogs
--   ns.Popup:Ask({ text, accept = fn, acceptText, cancelText, danger })
--
-- Desktop: Blizzard's StaticPopup. With Blizzard's gamepad UI on (also when it was only
-- just turned on, Core/Input.lua) a popup shown from our code taints its navigation, so
-- the same dialog is drawn by us (Shards_Gamepad/Core/PopupPad.lua: PadShow, PadAsk).

local Popup = {}
ns.Popup = Popup

-- true: questions are ours (Blizzard's gamepad UI is on)
function Popup:PadUI() return ns.Input:PadLive() end

-- A question of our own (no StaticPopupDialogs entry): Blizzard's popups
-- (ABANDON_QUEST...) run Blizzard's own code, so with a pad we ask in our
-- words and do the game call ourselves.
--   spec: text, accept(text), cancel(), acceptText, cancelText, danger,
--         careful = true (the pad starts on Cancel: one press too many loses nothing),
--         reload = true (yes always reloads the UI, by ns.Reload:Now in accept),
--         input = true (accept gets the typed text), maxLetters, value
function Popup:Ask(spec)
  if self:PadUI() then return self:PadAsk(spec) end
  -- desktop: Blizzard's popup, made for this question
  local key = "SHARDS_ASK"
  StaticPopupDialogs[key] = {
    text = "%s", button1 = spec.acceptText or OKAY or "OK", button2 = spec.cancelText or CANCEL or "Cancel",
    hasEditBox = spec.input, maxLetters = spec.maxLetters, showAlert = spec.danger,
    timeout = 0, whileDead = true, hideOnEscape = true,
    OnShow = function(self)
      local eb = self.editBox or self.EditBox or (self.GetEditBox and self:GetEditBox())
      if spec.input and eb then eb:SetText(spec.value or ""); eb:HighlightText() end
    end,
    OnAccept = function(self)
      local eb = self.editBox or self.EditBox or (self.GetEditBox and self:GetEditBox())
      if spec.accept then spec.accept(eb and eb:GetText() or "") end
    end,
    OnCancel = function() if spec.cancel then spec.cancel() end end,
    EditBoxOnEnterPressed = function(self)
      local parent = self:GetParent()
      if spec.accept then spec.accept(self:GetText() or "") end
      parent:Hide()
    end,
  }
  StaticPopup_Show(key, spec.text)
end

-- As StaticPopup_Show(name, text1, text2, data) for a dialog in
-- StaticPopupDialogs: Blizzard's on the desktop, ours with a pad.
function Popup:Show(name, text1, text2, data, data2)
  local d = StaticPopupDialogs and StaticPopupDialogs[name]
  if d and self:PadUI() then return self:PadShow(d, text1, text2, data, data2) end
  return StaticPopup_Show(name, text1, text2, data, data2)
end
