local ns = Shards -- the core's namespace (this file is part of a load-on-demand pack)

-- Tooltips in the Shards look: Blizzard's own GameTooltip and the compare
-- tooltips (Shift) keep all their logic; their border art goes, our panel
-- and shadow go behind, Inter for the text, a quality line on top for items.
-- Item tooltips also get one line: item level and, when it's better than
-- what you wear in that slot, a green arrow +N; and, for gear, a "Compared
-- to <what you wear>" section: each stat that changes, gains in green and
-- losses in red, biggest first. Blizzard's side-by-side compare shows only
-- with Shift while the Shards card is on.
-- Hide / hook only (SetAlpha on art, post-calls), nothing replaced.
--
-- Two parts, both started by the Item Tooltips module (ItemTips.lua):
--   S:Look()       the Shards look for Blizzard's tooltips ("skin" setting;
--                  registered with ns.Skin, needs a reload to undo)
--   S:HookItems()  the item post-call: the Shards item card, the verdict
--                  card on clicked links, item level / owned / id lines.
--                  Installed whether or not the look is on.

local Theme, Kit, Skin = ns.Theme, ns.Kit, ns.Skin
local Plain, IsSecret = ns.Compat.Plain, ns.Compat.IsSecret

local S = {}
ns.ItemTipSkin = S

local TIPS = { "GameTooltip", "ShoppingTooltip1", "ShoppingTooltip2", "ItemRefTooltip",
  "ItemRefShoppingTooltip1", "ItemRefShoppingTooltip2", "EmbeddedItemTooltip" }

-- inventory slots for an equip location (rings / trinkets: the weaker one)
local SLOTS = {
  INVTYPE_HEAD = { 1 }, INVTYPE_NECK = { 2 }, INVTYPE_SHOULDER = { 3 }, INVTYPE_BODY = { 4 },
  INVTYPE_CHEST = { 5 }, INVTYPE_ROBE = { 5 }, INVTYPE_WAIST = { 6 }, INVTYPE_LEGS = { 7 },
  INVTYPE_FEET = { 8 }, INVTYPE_WRIST = { 9 }, INVTYPE_HAND = { 10 }, INVTYPE_FINGER = { 11, 12 },
  INVTYPE_TRINKET = { 13, 14 }, INVTYPE_CLOAK = { 15 }, INVTYPE_WEAPON = { 16, 17 },
  INVTYPE_SHIELD = { 17 }, INVTYPE_2HWEAPON = { 16 }, INVTYPE_WEAPONMAINHAND = { 16 },
  INVTYPE_WEAPONOFFHAND = { 17 }, INVTYPE_HOLDABLE = { 17 }, INVTYPE_RANGED = { 18 },
  INVTYPE_RANGEDRIGHT = { 18 }, INVTYPE_THROWN = { 18 }, INVTYPE_RELIC = { 18 },
}

local function itemInfo(link)
  return C_Item.GetItemInfo(link)
end

local function itemLevel(link)
  local f = C_Item.GetDetailedItemLevelInfo
  if not f then return nil end
  local ok, lvl = pcall(f, link)
  return ok and Plain(lvl) or nil
end

local qualityRGB = ns.Kit.QualityRGB

-- extra inner padding (right, bottom, left, top) on top of Blizzard's own
local PAD_X, PAD_Y = 2, 1

local function pad(tip)
  if tip.SetPadding and not tip:IsForbidden() and not tip.skinPadding then
    tip.skinPadding = true
    tip:SetPadding(PAD_X, PAD_Y + 1, PAD_X, PAD_Y)
    tip.skinPadding = nil
  end
end

local function skinTip(tip)
  if not tip or tip.skinTip then return end
  tip.skinTip = true
  if tip.NineSlice then tip.NineSlice:SetAlpha(0) end
  if tip.SetBackdrop then
    -- older tooltips draw a backdrop of their own: make it see-through
    hooksecurefunc(tip, "SetBackdropColor", function(t) if not t.skinBd then t.skinBd = true; t:SetBackdropColor(0, 0, 0, 0); t:SetBackdropBorderColor(0, 0, 0, 0); t.skinBd = nil end end)
    pcall(tip.SetBackdropColor, tip, 0, 0, 0, 0)
  end
  local panel = CreateFrame("Frame", nil, tip, "BackdropTemplate")
  panel:SetAllPoints()
  panel:SetFrameLevel(math.max(0, tip:GetFrameLevel() - 1))
  Theme:ApplyTooltip(panel)
  tip.skinPanel = panel
  -- item quality: a 2 px line along the top
  local q = panel:CreateTexture(nil, "OVERLAY")
  q:SetHeight(2)
  q:SetPoint("TOPLEFT")
  q:SetPoint("TOPRIGHT")
  q:Hide()
  tip.skinQuality = q
  tip:HookScript("OnHide", function() q:Hide() end)
  -- more room inside: Blizzard's inset is tight for Inter
  tip:HookScript("OnShow", pad)
  if tip.HookScript then
    pcall(tip.HookScript, tip, "OnTooltipCleared", function() q:Hide() end)
  end
end

-- item level and upgrade; only on the main tooltips (compare ones show what
-- you wear, so they get the level alone)

local showCard -- the verdict card (below)

-- only the game's own tooltips: other addons' hidden scanning tooltips get
-- item post-calls too, and must not get our lines
local OURS
local function isOurs(tip)
  if not OURS then
    OURS = {}
    for _, name in ipairs(TIPS) do if _G[name] then OURS[_G[name]] = true end end
  end
  return OURS[tip]
end

local function onItem(tip, data)
  if not tip or not tip.GetItem or (tip.IsForbidden and tip:IsForbidden()) or not isOurs(tip) then return end
  local T = ns.ItemTip
  if not (T and T.module and T.module.enabled) then return end
  local _, link = tip:GetItem()
  if not link and type(data) == "table" then link = data.hyperlink end
  if not link or IsSecret(link) then return end
  -- GameTooltip: the Shards item card shows instead (a Tips card: ns.Tips
  -- picks it; gear gets its verdict inside it, the item id at its bottom)
  if tip == GameTooltip and T:Enabled() and not IsShiftKeyDown() then return end
  -- Blizzard's own (card off, Shift view, compare, clicked links): the
  -- quality line when skinned, plus the item level, owned counts and id
  local _, _, quality, _, _, _, _, _, equipLoc = itemInfo(link)
  if quality and tip.skinQuality then
    tip.skinQuality:SetColorTexture(qualityRGB(quality))
    tip.skinQuality:Show()
  end
  local slots = equipLoc and SLOTS[equipLoc]
  local name = tip:GetName() or ""
  local main = not name:find("Shopping") and not name:find("Embedded")
  local lvl = slots and itemLevel(link)
  if lvl and lvl > 1 then
    tip:AddLine(Theme:Escape("textSecondary") .. "Item level " .. lvl .. "|r")
  end
  if main and T:Setting("owned") then
    local owned, total = T.OwnedLines(link)
    if owned then
      tip:AddLine(" ")
      local mr, mg, mb = Theme:Color("textMuted")
      tip:AddDoubleLine(#owned > 1 and "You have (all characters)" or "You have", #owned > 1 and tostring(total) or "", mr, mg, mb, mr, mg, mb)
      for _, o in ipairs(owned) do tip:AddDoubleLine(o[1], o[2], 1, 1, 1, 1, 1, 1) end
    end
  end
  local id = T:Setting("itemId") and link:match("item:(%d+)")
  if id then tip:AddLine(Theme:Escape("textMuted") .. "ID " .. id .. "|r") end
  if slots and main and tip == _G.ItemRefTooltip and T:VerdictOn() then
    ns:SafeCall("Tooltip:card", showCard, tip, link)
  elseif tip.skinCard then
    tip.skinCard:Hide()
  end
  if tip.skinTip then pad(tip) end
  tip:Show() -- re-measure with the new lines
end

--------------------------------------------------------------------------
-- The comparison (Compare.lua) on a panel of our own at the tooltip's edge. Blizzard's
-- tooltip can't take lines at its top, so the card sits above it (below
-- when there's no room). Scores come from ns.Gear.
--------------------------------------------------------------------------

local CARD_W, CARD_PAD = 280, 10

local function buildCard(tip)
  local c = CreateFrame("Frame", nil, tip, "BackdropTemplate")
  c:SetFrameStrata(tip:GetFrameStrata())
  c:SetFrameLevel(tip:GetFrameLevel() + 2)
  Theme:ApplyTooltip(c)
  c.blocks = ns.GearBlocks(c)
  c.foot =Theme:CreateFontString(c, 10, "OVERLAY", nil, "medium")
  c.foot:SetJustifyH("LEFT")
  c:Hide()
  tip:HookScript("OnHide", function() c:Hide() end)
  pcall(tip.HookScript, tip, "OnTooltipCleared", function() c:Hide() end)
  -- above the tooltip, or below it when the screen top is close
  c:SetScript("OnUpdate", function(card)
    local top = tip:GetTop()
    local want = (top and (top + card:GetHeight() + 8) * tip:GetEffectiveScale() / UIParent:GetEffectiveScale()
      > UIParent:GetHeight()) and "below" or "above"
    if want ~= card.side then
      card.side = want
      card:ClearAllPoints()
      if want == "above" then card:SetPoint("BOTTOMLEFT", tip, "TOPLEFT", 0, 4)
      else card:SetPoint("TOPLEFT", tip, "BOTTOMLEFT", 0, -4) end
    end
  end)
  return c
end

function showCard(tip, link)
  local r = ns.Gear and ns.Gear:Evaluate(link)
  local c = tip.skinCard
  if not r then if c then c:Hide() end return end
  c = c or buildCard(tip)
  tip.skinCard = c
  local width = math.max(CARD_W, (tip:GetWidth() or 0))
  c:SetWidth(width)

  local y = c.blocks:Layout(r, 0, CARD_PAD)
  c.foot:ClearAllPoints()
  c.foot:SetPoint("TOPLEFT", CARD_PAD, -(y + 8))
  c.foot:SetText(r.verdict == "no" and "" or "Shift: Blizzard's side-by-side compare")
  c.foot:SetTextColor(Theme:Color("textMuted"))
  y = y + (r.verdict == "no" and 0 or 8 + 12)
  c:SetHeight(y + CARD_PAD)
  c.side = nil
  c:Show()
  if tip == GameTooltip and not IsShiftKeyDown() then
    for _, name in ipairs({ "ShoppingTooltip1", "ShoppingTooltip2" }) do
      if _G[name] and _G[name]:IsShown() then _G[name]:Hide() end
    end
  end
end

-- sizes and line spacing: a clear name, readable stats, and air inside
-- wrapped lines ("Use: ...", set bonuses, flavour text)
local function fonts()
  local function set(obj, weight, size, spacing)
    if not obj or not obj.SetFont then return end
    obj:SetFont(Theme:Font(weight), Theme:TextSize(size), "")
    if obj.SetSpacing then obj:SetSpacing(spacing or 0) end
  end
  set(_G.GameTooltipHeaderText, "semibold", 15, 2)
  set(_G.GameTooltipText, "medium", 12, 3)
  set(_G.GameTooltipTextSmall, "medium", 11, 2)
end

-- the look: Blizzard's tooltips in our panel and fonts (a skin: runs once)
function S:Look()
  for _, name in ipairs(TIPS) do skinTip(_G[name]) end
  fonts()
  -- the MultiLanguage addon's translation box beside the tooltip: our plate
  -- (its text already uses the tooltip fonts set above)
  local ml = _G.TranslationTooltipFrame
  if ml and ml.SetBackdrop then Theme:ApplyTooltip(ml) end
  -- health bar under unit tooltips: flat, in our track colour
  local bar = _G.GameTooltipStatusBar
  if bar then
    bar:SetStatusBarTexture(Theme.media.flat)
    bar:SetHeight(3)
    if bar.bg then bar.bg:SetAlpha(0) end
    Skin:Strip(bar)
  end
end

-- the item hook: once per session, whatever the look
function S:HookItems()
  if self.hooked then return end
  self.hooked = true
  -- our cards do the comparing: Blizzard's compare tooltips hide while the
  -- verdict card is up, unless Shift is held
  for _, name in ipairs({ "ShoppingTooltip1", "ShoppingTooltip2" }) do
    local st = _G[name]
    if st then
      st:HookScript("OnShow", function(t)
        local card = GameTooltip.skinCard
        if card and card:IsShown() and not IsShiftKeyDown() then t:Hide() end
      end)
    end
  end
  if TooltipDataProcessor and Enum and Enum.TooltipDataType then
    TooltipDataProcessor.AddTooltipPostCall(Enum.TooltipDataType.Item, function(tip, data)
      ns:SafeCall("Tooltip:item", onItem, tip, data)
    end)
  else
    for _, name in ipairs(TIPS) do
      local tip = _G[name]
      if tip then pcall(tip.HookScript, tip, "OnTooltipSetItem", function(t) ns:SafeCall("Tooltip:item", onItem, t) end) end
    end
  end
end
