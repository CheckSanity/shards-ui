local ns = Shards -- the core's namespace (this file is part of a load-on-demand pack)

-- Alerts: the toasts Blizzard slides up from the bottom of the screen through
-- AlertFrame ("New recipe learned", new skill / spell, new mount, pet or toy,
-- and the rest of its alert systems) in the Shards look, like our loot
-- toasts: Blizzard's art off, our panel with a soft shadow hugging the icon
-- and text, a primary edge down the left, the icon squared, Inter text.
--
-- Every alert system hands its frame to AlertFrame:AddAlertFrame after its
-- setup function ran, so one hook sees every alert, pooled or not, and runs
-- again on each show (setup functions set atlases and fonts per alert).
-- Looks only: no anchors, sizes or fields Blizzard reads are touched.

local Theme, Kit, Skin = ns.Theme, ns.Kit, ns.Skin
local Skins = ns:GetModule("Skins") -- Blizzard Windows (Skins.lua): registers these when enabled

-- an icon's key: "Icon", "ItemIcon", "icon"... but not its border, ring or glow
local NOT_ICON = { "Border", "Ring", "Overlay", "Glow", "Frame", "Bg", "Background", "Mask", "Shine", "Highlight",
  "Spec", "Role", "Faction", "Medal", "Check", "Roll", "Type" }

-- the main icon's usual keys, tried first and in this order (the won-roll
-- alert also has RollTypeIcon, the dice, which must not win)
local ICON_KEYS = { "Icon", "icon", "ItemIcon", "itemIcon" }
local ICON_HOLDERS = { "lootItem", "Item", "item", "IconFrame" }

-- textures that carry meaning and stay visible (the dice of a won roll)
local function keepArt(key)
  return type(key) == "string" and key:find("Roll", 1, true) ~= nil
end

local function isIconKey(key)
  if type(key) ~= "string" or not key:lower():find("icon", 1, true) then return false end
  for _, word in ipairs(NOT_ICON) do
    if key:find(word, 1, true) then return false end
  end
  return true
end

-- an icon texture that is really in use: shown, sized and with a picture (a
-- pooled alert keeps keys for parts this kind of alert leaves hidden)
local function usable(tex)
  -- hidden by us on an earlier use of this pooled frame counts as shown
  if not (tex:IsShown() or tex.skinHidden) or (tex:GetWidth() or 0) <= 0 then return false end
  local file = tex.GetTextureFileID and tex:GetTextureFileID() or tex:GetTexture()
  local atlas = tex.GetAtlas and tex:GetAtlas()
  return file ~= nil or atlas ~= nil
end

-- the icon texture: a texture under an icon key, or the texture inside an
-- icon frame (Icon.Texture); one level of child frames is searched too.
-- The first one in use wins; a key-only match is the fallback.
local function findIcon(frame, depth, fallback)
  for key, v in pairs(frame) do
    if isIconKey(key) and type(v) == "table" and v.IsObjectType and not v.skinOwn then
      local tex
      if v:IsObjectType("Texture") then
        tex = v
      elseif v:IsObjectType("Frame") then
        local inner = v.Texture or v.texture or v.Icon or v.icon
        if inner and inner.IsObjectType and inner:IsObjectType("Texture") then tex = inner end
      end
      if tex then
        if usable(tex) then return tex end
        fallback = fallback or tex
      end
    end
  end
  if (depth or 0) < 1 then
    for _, child in ipairs({ frame:GetChildren() }) do
      if not child.skinOwn then
        local icon, fb = findIcon(child, 1, fallback)
        if icon then return icon end
        fallback = fb
      end
    end
  end
  return nil, fallback
end

local function asTexture(v)
  if type(v) ~= "table" or not v.IsObjectType then return nil end
  if v:IsObjectType("Texture") then return v end
  if v:IsObjectType("Frame") then
    local inner = v.Texture or v.texture or v.Icon or v.icon
    if inner and inner.IsObjectType and inner:IsObjectType("Texture") then return inner end
  end
end

local function knownIcon(frame)
  for _, key in ipairs(ICON_KEYS) do
    local tex = asTexture(frame[key])
    if tex and usable(tex) then return tex end
  end
  for _, holder in ipairs(ICON_HOLDERS) do
    local h = frame[holder]
    if type(h) == "table" and h.IsObjectType then
      for _, key in ipairs(ICON_KEYS) do
        local tex = asTexture(h[key])
        if tex and usable(tex) then return tex end
      end
    end
  end
end

local function pickIcon(frame)
  local known = knownIcon(frame)
  if known then return known end
  local icon, fallback = findIcon(frame)
  return icon or fallback
end

-- the name line ("Name", "ItemName", "name") reads as the title; every other
-- line (the "New Recipe Learned!" label, counts) as a muted caption
local function isNameKey(key)
  return type(key) == "string" and key:lower():find("name", 1, true) ~= nil
end

local function restyleText(frame, depth)
  local names = {}
  for key, v in pairs(frame) do
    if isNameKey(key) and type(v) == "table" and v.IsObjectType and v:IsObjectType("FontString") then
      names[v] = true
    end
  end
  for _, region in ipairs({ frame:GetRegions() }) do
    if region:IsObjectType("FontString") and not region.skinOwn then
      local _, _, flags = region:GetFont()
      local outline = flags and flags:find("OUTLINE") and "OUTLINE" or ""
      if names[region] then
        region:SetFont(Theme:Font(), 13, outline)
      else
        region:SetFont(Theme:Font("medium"), 11, outline)
        region:SetTextColor(Theme:Color("textMuted"))
      end
      region:SetShadowColor(0, 0, 0, 0.8)
      region:SetShadowOffset(1, -1)
    end
  end
  if (depth or 0) < 1 then
    for _, child in ipairs({ frame:GetChildren() }) do
      if not child.skinOwn then restyleText(child, 1) end
    end
  end
end

-- Blizzard's art: every texture but the icon, on the alert and one level of
-- its child frames (glows and shines too: their animations change alpha, so
-- they are hidden, not faded)
local function stripArt(frame, icon, depth)
  local kept = {}
  for key, v in pairs(frame) do
    if keepArt(key) and type(v) == "table" then kept[v] = true end
  end
  for _, region in ipairs({ frame:GetRegions() }) do
    if region:IsObjectType("Texture") and region ~= icon and not region.skinOwn and not kept[region] then
      if region:IsShown() then region.skinHidden = true end
      region:SetAlpha(0)
      region:Hide()
    end
  end
  if (depth or 0) < 1 then
    for _, child in ipairs({ frame:GetChildren() }) do
      if not child.skinOwn then stripArt(child, icon, 1) end
    end
  end
end

-- the recipe toast masks its icon to a circle (Icon:SetMask on every setup):
-- take the masks off so it is squared like the others
local function unmask(tex)
  if not (tex.GetNumMaskTextures and tex.GetMaskTexture and tex.RemoveMaskTexture) then return end
  for i = tex:GetNumMaskTextures(), 1, -1 do
    local mask = tex:GetMaskTexture(i)
    if mask and not mask.skinOwn then tex:RemoveMaskTexture(mask) end
  end
end

local function paintEdge(edge)
  edge:SetColorTexture(Theme:Color("primary"))
end

local function paintPanel(bg)
  local r, g, b, a = Theme:Color("surface")
  bg:SetColorTexture(r, g, b, a or 1)
end

-- the panel is drawn on the alert itself, at the bottom of its BACKGROUND
-- layer: a child frame below the alert can't go under level 0 and would then
-- cover the alert's text and icon. Only the shadow (drawn outside the panel's
-- rect) lives on a frame of its own.
local function build(frame)
  local panel = frame:CreateTexture(nil, "BACKGROUND", nil, -8)
  panel.skinOwn = true
  Theme:Paint(panel, paintPanel)
  local edge = frame:CreateTexture(nil, "BACKGROUND", nil, -7)
  edge.skinOwn = true
  edge:SetPoint("TOPLEFT", panel); edge:SetPoint("BOTTOMLEFT", panel)
  edge:SetWidth(2)
  Theme:Paint(edge, paintEdge)
  local shade = CreateFrame("Frame", nil, frame)
  shade.skinOwn = true
  shade:SetAllPoints(panel)
  Theme:CreateShadow(shade, 3, "panel")
  frame.skinAlertPanel = panel
end

-- where the icon sits inside the alert, in the alert's units: nil until both
-- are laid out
local function iconInsets(frame, icon)
  local fl, ft, fb = frame:GetLeft(), frame:GetTop(), frame:GetBottom()
  local il, it, ib = icon:GetLeft(), icon:GetTop(), icon:GetBottom()
  if not (fl and ft and fb and il and it and ib) then return nil end
  -- an icon on a child frame (lootItem) may be scaled apart from the alert
  local holder = icon:GetParent()
  local k = 1
  if holder and holder.GetEffectiveScale and holder ~= frame then
    k = holder:GetEffectiveScale() / frame:GetEffectiveScale()
  end
  return il * k - fl, it * k - ft, ib * k - fb
end

-- the panel hugs the icon row: Blizzard's frames carry wide art margins.
-- It is anchored to the alert by two corners, never to the icon: the
-- recipe toast's icon is masked, and a panel pinned to it by four edges
-- collapsed to 1x1 (alert probe, 13 Dec).
local function place(frame, icon)
  local panel = frame.skinAlertPanel
  panel:ClearAllPoints()
  local left, top, bottom
  if icon and icon:GetWidth() > 0 then left, top, bottom = iconInsets(frame, icon) end
  if left then
    panel:SetPoint("TOPLEFT", frame, "TOPLEFT", math.max(0, left - 12), math.min(0, top + 10))
    panel:SetPoint("BOTTOMRIGHT", frame, "BOTTOMRIGHT", -10, math.max(0, bottom - 10))
  else
    panel:SetPoint("TOPLEFT", 8, -8)
    panel:SetPoint("BOTTOMRIGHT", -8, 8)
  end
  return left ~= nil or not icon
end

local function skinAlert(frame)
  if not frame or not frame.GetRegions then return end
  local icon = pickIcon(frame)
  if not frame.skinAlertPanel then build(frame) end
  stripArt(frame, icon)
  if icon then
    icon.skinHidden = nil
    icon:SetAlpha(1)
    icon:Show()
    pcall(unmask, icon)
    -- a mask we could not take off: SetTexCoord errors on a masked texture.
    -- Not every mask is counted (one set with SetMask, as on the recipe
    -- toast), so the crop is only tried: a masked icon keeps its own.
    if not (icon.GetNumMaskTextures and icon:GetNumMaskTextures() > 0) then
      pcall(icon.SetTexCoord, icon, 0.08, 0.92, 0.08, 0.92)
    end
  end
  restyleText(frame)
  if not place(frame, icon) then
    -- just shown, not laid out yet: measure again on the next frame
    C_Timer.After(0, function() ns:SafeCall("Skin:alerts", place, frame, icon) end)
  end
end

Skins:AddSkin("alerts", "Alerts", function()
  if not (AlertFrame and AlertFrame.AddAlertFrame) then return false end
  hooksecurefunc(AlertFrame, "AddAlertFrame", function(_, frame)
    ns:SafeCall("Skin:alerts", skinAlert, frame)
  end)
end)
