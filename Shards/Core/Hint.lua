local addonName, ns = ...

-- Hint: Shards' small tooltip for buttons ("Clear", "Copy chat", "Drag to
-- resize"...): a dark panel with a soft shadow, a title and an optional
-- grey second line. Items and auras use the bigger Shards tooltip.
--
--   ns.Hint:Show(owner, "Copy chat", "Right-click: channels")
--   ns.Hint:Hide(owner)

local Theme = ns.Theme

local Hint = { name = "hint" } -- a Tips surface (Core/Tips.lua)
ns.Hint = Hint

local PAD_X, PAD_Y, MAX_W = 10, 7, 260

function Hint:Create()
  local f = CreateFrame("Frame", nil, ns.Tips:Layer(), "BackdropTemplate")
  f:SetFrameStrata("TOOLTIP")
  f:SetClampedToScreen(true) -- never past the screen edge
  f:EnableMouse(false)
  Theme:ApplyTooltip(f)
  f.title = Theme:CreateFontString(f, 12)
  f.title:SetPoint("TOPLEFT", PAD_X, -PAD_Y)
  f.title:SetJustifyH("LEFT")
  f.text = Theme:CreateFontString(f, 11)
  f.text:SetPoint("TOPLEFT", f.title, "BOTTOMLEFT", 0, -3)
  f.text:SetJustifyH("LEFT")
  f.text:SetTextColor(Theme:Color("textSecondary"))
  f:Hide()
  self.frame = f
end

-- above the owner, or below when the owner is in the top part of the screen.
-- ns.Tips decides when it shows: a short wait on a cold hover, at once while
-- another tooltip is up. A hint shown again for the owner it is on is
-- redrawn at once (click feedback: "Click again to roll Need").
function Hint:Show(owner, title, text)
  if not owner then return end
  self.pending = { owner = owner, title = title, text = text }
  self.owner = owner -- up or about to be (others read it)
  local kind = ns.Tips:KindOf(owner) == "window" and "window" or "hint"
  ns.Tips:Show(owner, self, { kind = kind, afterClick = true })
end

function Hint:ShowNow()
  local p = self.pending
  if not p then return end
  local owner, title, text = p.owner, p.title, p.text
  if not self.frame then self:Create() end
  local f = self.frame
  f.title:SetWidth(0)
  f.text:SetWidth(0)
  f.title:SetText(title or "")
  f.text:SetText(text or "")
  f.text:SetShown(text ~= nil and text ~= "")
  local w = math.min(MAX_W, math.max(f.title:GetStringWidth(), text and f.text:GetStringWidth() or 0))
  f.title:SetWidth(w)
  f.text:SetWidth(w)
  local h = f.title:GetStringHeight() + (f.text:IsShown() and (3 + f.text:GetStringHeight()) or 0)
  f:SetSize(w + PAD_X * 2, h + PAD_Y * 2)
  -- above the owner (below it near the top of the screen); centred on it,
  -- or lined up with its right / left edge near a side of the screen
  f:ClearAllPoints()
  local x, y = owner:GetCenter()
  local below = y and y > UIParent:GetHeight() * 0.7
  local side = ""
  if x and x > UIParent:GetWidth() * 0.8 then side = "RIGHT"
  elseif x and x < UIParent:GetWidth() * 0.2 then side = "LEFT" end
  if below then
    f:SetPoint("TOP" .. side, owner, "BOTTOM" .. side, 0, -6)
  else
    f:SetPoint("BOTTOM" .. side, owner, "TOP" .. side, 0, 6)
  end
  self.owner = owner
  f:Show()
end

-- owner: the cursor left it (Tips closes after a short hold, only if the
-- hint is this owner's); nil: closes now
function Hint:Hide(owner)
  if owner == nil then return ns.Tips:Drop(self) end
  if ns.Tips.surface == self then ns.Tips:Leave(owner) end
end

function Hint:HideNow()
  if self.frame then self.frame:Hide() end
  self.owner, self.pending = nil, nil
end

-- Any game link (item, spell, currency, quest...) in the Shards tooltip,
-- with its icon. Blizzard's only when the game gives no tooltip data, or
-- with Shift held (comparison). Returns "shards" or "blizzard" for HideLink.
-- link kinds that have a tooltip (asking for others can open windows:
-- trade: opens the profession)
Hint.TIP_KINDS = { item = true, spell = true, enchant = true, currency = true, achievement = true,
  talent = true, quest = true, unit = true, keystone = true, battlepet = true, mount = true, outfit = true }

function Hint:ShowLink(owner, link)
  if type(link) ~= "string" or ns.Compat.IsSecret(link) then return end
  local kind = link:match("|H(%a+):") or link:match("^(%a+):")
  if not Hint.TIP_KINDS[kind or ""] then return end
  local data = { link = link }
  if kind == "item" then
    local _, _, quality, _, _, _, _, _, _, icon = C_Item.GetItemInfo(link)
    data.icon, data.quality = icon, quality
  elseif kind == "spell" or kind == "enchant" or kind == "talent" then
    local id = tonumber(link:match(kind .. ":(%d+)"))
    if id then
      data.icon = C_Spell.GetSpellTexture(id)
    end
  elseif kind == "currency" and C_CurrencyInfo then
    local id = tonumber(link:match("currency:(%d+)"))
    local info = id and C_CurrencyInfo.GetCurrencyInfo and C_CurrencyInfo.GetCurrencyInfo(id)
    data.icon = info and info.iconFileID
  end
  if ns.ItemTile and ns.ItemTile.ShowTooltip and ns.ItemTile.ShowTooltip(owner, data) then
    return "shards"
  end
  self:TipOwner(owner)
  if pcall(GameTooltip.SetHyperlink, GameTooltip, link) then GameTooltip:Show() else GameTooltip:Hide() end
  return "blizzard"
end

function Hint:TipOwner(owner) GameTooltip:SetOwner(owner, "ANCHOR_CURSOR_RIGHT", 12, 4) end

function Hint:HideLink(owner, how)
  if how == "shards" and ns.ItemTile then ns.ItemTile.HideTooltip(owner) end
  if how == "blizzard" and GameTooltip:IsOwned(owner) then GameTooltip:Hide() end
end
