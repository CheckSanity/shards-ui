local ns = Shards -- the core's namespace (this file is part of a load-on-demand pack)

-- Loot toasts: while the loot window is hidden or collapsed, each new drop
-- shows as a small toast above it (up to three, newest at the bottom), gone
-- after 5 s. A panel with a soft shadow, the item's quality as an edge down
-- the left, the item on top and who got it under it; it slides in and
-- fades out.

local M = ns:GetModule("Loot")
local Theme = ns.Theme

local MAX, LIFE, FADE = 3, 5, 0.6
local SLIDE, SLIDE_X = 0.18, 14   -- seconds and pixels it slides in from the left
local H, GAP = 42, 6
local MIN_W, MAX_W = 200, { desktop = 320, handheld = 244 } -- handheld: ends before the player frame

local function quality(row)
  local q = row.quality
  if not q and row.link then
    local getInfo = C_Item.GetItemInfo
    local ok, _, _, iq = pcall(getInfo, row.link)
    if ok then q = iq end
  end
  -- GetItemQualityColor also returns the hex string 4th, which SetColorTexture
  -- would read as alpha: keep r, g, b only
  if q and C_Item and C_Item.GetItemQualityColor then
    local r, g, b = C_Item.GetItemQualityColor(q)
    if r then return r, g, b end
  end
  return 0.6, 0.6, 0.6
end

function M:CreateToasts()
  self.toasts = {}
  for i = 1, MAX do
    local t = CreateFrame("Frame", nil, UIParent)
    t:SetHeight(H)
    t:SetFrameStrata("MEDIUM")
    -- the body slides; the frame itself stays where it is stacked
    local b = CreateFrame("Frame", nil, t)
    b:SetSize(MIN_W, H)
    b:SetPoint("LEFT")
    t.body = b
    t.bg = b:CreateTexture(nil, "BACKGROUND")
    t.bg:SetAllPoints()
    t.bg:SetColorTexture(M.Background(M))
    Theme:CreateShadow(b, 2)
    t.edge = b:CreateTexture(nil, "BORDER")
    t.edge:SetPoint("TOPLEFT"); t.edge:SetPoint("BOTTOMLEFT")
    t.edge:SetWidth(2)
    t.icon = b:CreateTexture(nil, "ARTWORK")
    t.icon:SetSize(28, 28)
    t.icon:SetPoint("LEFT", 10, 0)
    t.icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
    t.text = Theme:CreateFontString(b, 12)
    t.text:SetPoint("TOPLEFT", t.icon, "TOPRIGHT", 9, 0)
    t.text:SetJustifyH("LEFT")
    t.text:SetWordWrap(false)
    t.sub = Theme:CreateFontString(b, 10)
    t.sub:SetPoint("BOTTOMLEFT", t.icon, "BOTTOMRIGHT", 9, 0)
    t.sub:SetJustifyH("LEFT")
    t.sub:SetWordWrap(false)
    t.sub:SetTextColor(Theme:Color("textMuted"))
    t:Hide()
    t:SetScript("OnUpdate", function(frame)
      local age = GetTime() - (frame.born or 0)
      if age > LIFE then
        frame:Hide()
        return
      end
      local x, a = 0, 1
      if age < SLIDE then
        local p = age / SLIDE
        p = 1 - (1 - p) * (1 - p) -- ease out
        x, a = -SLIDE_X * (1 - p), p
      elseif age > LIFE - FADE then
        a = (LIFE - age) / FADE
      end
      frame.body:SetPoint("LEFT", x, 0)
      frame:SetAlpha(a)
    end)
    self.toasts[i] = t
  end
end

function M:PlaceToasts()
  -- newest at the bottom, right above the collapsed line (or where it would be)
  local list = {}
  for _, t in ipairs(self.toasts) do if t:IsShown() then table.insert(list, t) end end
  table.sort(list, function(a, b) return a.born > b.born end)
  local y = self.state == "collapsed" and M.LINE_H + GAP or 0
  for _, t in ipairs(list) do
    t:ClearAllPoints()
    t:SetPoint("BOTTOMLEFT", self.holder, "BOTTOMLEFT", 0, y)
    y = y + H + GAP
  end
end

function M:ShowToast(row)
  if not self.toasts then return end
  -- reuse the oldest
  local pick
  for _, t in ipairs(self.toasts) do
    if not t:IsShown() then pick = t break end
    if not pick or t.born < pick.born then pick = t end
  end
  pick.text:SetWidth(0); pick.sub:SetWidth(0) -- measure unconstrained
  local who = row.who and (Ambiguate and Ambiguate(row.who, "short") or row.who) or ""
  if row.money then
    M.SetMoneyIcon(pick.icon)
    pick.text:SetText(M.Coins(row.money))
    pick.sub:SetText(MONEY or "Money")
    pick.edge:SetColorTexture(0.9, 0.72, 0.29, 1)
  else
    M.SetItemIcon(pick.icon, M.IconOf(row.link))
    pick.text:SetText(row.link:gsub("|h%[(.-)%]|h", "|h%1|h")
      .. (row.count and row.count > 1 and ("  |cff8a8a8a×" .. row.count .. "|r") or ""))
    pick.sub:SetText(row.mine and "You received" or who)
    pick.edge:SetColorTexture(quality(row))
  end
  local textW = math.max(pick.text:GetStringWidth(), pick.sub:GetStringWidth())
  local w = math.max(MIN_W, math.min(MAX_W[ns.Input:Layout()] or MAX_W.desktop, textW + 10 + 28 + 9 + 14))
  pick:SetWidth(w)
  pick.body:SetWidth(w)
  pick.text:SetWidth(w - 61)
  pick.sub:SetWidth(w - 61)
  pick.born = GetTime()
  pick:SetAlpha(0)
  pick:Show()
  self:PlaceToasts()
end
