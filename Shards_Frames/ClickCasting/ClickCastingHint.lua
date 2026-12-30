local ns = Shards -- the core's namespace (this file is part of a load-on-demand pack)

-- Click Casting — the bindings panel: pointing at a frame lists what each
-- click and key does there ("Shift + Left   [icon] Flash Heal").
--
-- When ("Show bindings"):
--   modifier  only while you hold Shift / Ctrl / Alt, and only that modifier's
--             lines: you hold Shift exactly when you wonder what Shift does
--   pause     after the mouse rests on a frame for a moment (quick hovers
--             while healing never trigger it); every line, held modifier lit
--   always    on every hover
--   never     off
-- Where: docked to the edge of the party block (right of the column, above
-- the row), so it stays put while you move between tiles and never covers
-- one; above the frame for player / target frames.
-- Plain hooks on the frames (no secure code), so it works in combat too.

local Theme, Kit = ns.Theme, ns.Kit
local M = ns:GetModule("ClickCasting")

local PAD, LINE_H, KEY_W, GAP = 10, 18, 108, 8
local PAUSE = 0.6

local hint

local function heldMod()
  if IsShiftKeyDown() then return "shift" end
  if IsControlKeyDown() then return "ctrl" end
  if IsAltKeyDown() then return "alt" end
  return ""
end

function M:HintMode()
  return self.db.hintMode or "modifier"
end

local function createHint()
  local f = CreateFrame("Frame", nil, UIParent, "BackdropTemplate")
  f:SetFrameStrata("TOOLTIP")
  f:SetClampedToScreen(true)
  Kit:Panel(f, "panel")
  f.lines = {}
  f:Hide()
  -- listens while a frame is hovered (it may be hidden then: modifier mode)
  f.watch = CreateFrame("Frame")
  f.watch:SetScript("OnEvent", function() M:UpdateHint() end)
  return f
end

local function line(i)
  local l = hint.lines[i]
  if l then return l end
  l = {}
  l.key = Theme:CreateFontString(hint, 11, "OVERLAY", nil, "semibold")
  l.key:SetJustifyH("LEFT")
  l.key:SetWidth(KEY_W)
  l.icon = hint:CreateTexture(nil, "ARTWORK")
  l.icon:SetSize(14, 14)
  l.icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
  l.what = Theme:CreateFontString(hint, 12, "OVERLAY", nil, "medium")
  l.what:SetJustifyH("LEFT")
  l.what:SetWordWrap(false)
  hint.lines[i] = l
  return l
end

-- fill the lines; onlyMod: show just that modifier's lines. Returns the count.
function M:FillHint(onlyMod)
  local held = heldMod()
  local n, widest = 0, 0
  for _, mod in ipairs(self.MODS) do
    if not onlyMod or mod.key == onlyMod then
      for _, b in ipairs(self:AllButtons()) do
        local bind = self:Binding(mod.key, b.key)
        if bind then
          n = n + 1
          local l = line(n)
          local y = PAD + (n - 1) * LINE_H
          l.key:ClearAllPoints()
          l.key:SetPoint("TOPLEFT", PAD, -y - 2)
          l.key:SetText((mod.key ~= "" and (mod.label .. " + ") or "") .. b.label)
          local isSpell = bind.kind == "spell"
          l.icon:ClearAllPoints()
          l.icon:SetPoint("TOPLEFT", PAD + KEY_W + GAP, -y - 1)
          l.icon:SetShown(isSpell)
          if isSpell then l.icon:SetTexture(self:SpellIcon(bind.spell)) end
          l.what:ClearAllPoints()
          l.what:SetPoint("TOPLEFT", PAD + KEY_W + GAP + (isSpell and 20 or 0), -y - 2)
          l.what:SetText(self:SlotText(bind))
          -- every line shown: the held modifier's lines bright, the rest dimmed
          local lit = onlyMod or held == "" or mod.key == held
          local unknown = isSpell and not self:Knows(bind.spell)
          l.key:SetTextColor(Theme:Color(lit and "textSecondary" or "textMuted"))
          l.what:SetTextColor(Theme:Color((lit and not unknown) and "text" or "textMuted"))
          local alpha = lit and 1 or 0.45
          l.key:SetAlpha(alpha); l.what:SetAlpha(alpha); l.icon:SetAlpha(alpha)
          l.key:Show(); l.what:Show()
          widest = math.max(widest, (ns.Compat.Plain(l.what:GetStringWidth()) or 0) + (isSpell and 20 or 0))
        end
      end
    end
  end
  for i = n + 1, #hint.lines do
    local l = hint.lines[i]
    l.key:Hide(); l.what:Hide(); l.icon:Hide()
  end
  if n > 0 then hint:SetSize(PAD * 2 + KEY_W + GAP + math.min(widest, 220), PAD * 2 + n * LINE_H) end
  return n
end

-- docked to the party block's edge, or above a single frame
local function place(f)
  hint:ClearAllPoints()
  local L = f.layout
  local header = f.grouped and f:GetParent()
  local block = header and header:GetParent()
  -- a compact block near a side of the screen (raid): beside it, towards the middle
  local cx = block and (ns.Compat.Plain(block:GetCenter()) or 0) or 0
  local W = UIParent:GetWidth()
  if block and L and L.compact and cx > W * 0.65 then
    hint:SetPoint("TOPRIGHT", block, "TOPLEFT", -10, 0)
  elseif block and L and L.compact and cx < W * 0.35 then
    hint:SetPoint("TOPLEFT", block, "TOPRIGHT", 10, 0)
  elseif block and L and L.compact then -- the party row in the middle: centred above it
    hint:SetPoint("BOTTOM", block, "TOP", 0, 10)
  elseif block and L then -- the column: along its right side, past the debuffs
    local debuffs = L.debuffs and L.debuffs.max or 0
    local beside = debuffs > 0 and (6 + debuffs * (L.debuffs.size + 4)) or 0
    hint:SetPoint("TOPLEFT", block, "TOPRIGHT", beside + 10, 0)
  else
    hint:SetPoint("BOTTOMLEFT", f, "TOPLEFT", 0, 8)
  end
end

-- show, hide or refill for the hovered frame and the held modifier
function M:UpdateHint()
  if not hint or not hint.hovered then return end
  local mode = self:HintMode()
  local show, onlyMod = false, nil
  if mode == "always" then
    show = true
  elseif mode == "pause" then
    show = hint.rested
  elseif mode == "modifier" then
    local held = heldMod()
    show, onlyMod = held ~= "", held
  end
  if show and self:FillHint(onlyMod) > 0 then
    place(hint.hovered)
    hint:Show()
  else
    hint:Hide()
  end
end

function M:ShowHint(f)
  local mode = self:HintMode()
  if mode == "never" or not self:Wants(f) then return end
  hint = hint or createHint()
  hint.hovered, hint.rested = f, false
  hint.watch:RegisterEvent("MODIFIER_STATE_CHANGED")
  if mode == "pause" then
    local token = {}
    hint.pauseToken = token
    C_Timer.After(PAUSE, function()
      if hint.pauseToken == token and hint.hovered == f then
        hint.rested = true
        M:UpdateHint()
      end
    end)
  end
  self:UpdateHint()
end

function M:HideHint(f)
  if hint and hint.hovered == f then
    hint.hovered, hint.pauseToken = nil, nil
    hint.watch:UnregisterEvent("MODIFIER_STATE_CHANGED")
    hint:Hide()
  end
end

-- hook each frame once (hooks stay; the setting is read on every hover)
function M:HookHint(f)
  if f.ccHint or f.previewOnly then return end
  f.ccHint = true
  f:HookScript("OnEnter", function(self) ns:SafeCall("ClickCasting:hint", M.ShowHint, M, self) end)
  f:HookScript("OnLeave", function(self) M:HideHint(self) end)
  f:HookScript("OnHide", function(self) M:HideHint(self) end)
end
