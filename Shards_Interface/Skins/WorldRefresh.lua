local ns = Shards -- the core's namespace (this file is part of a load-on-demand pack)

-- World refresh notice: ShardTransferImminentFrame, the bar "World refresh in
-- N Minutes" the game shows before it moves you to another shard (clicking it
-- refreshes now). Dressed like our alerts: Blizzard's tooltip-style art off,
-- our panel with a shadow and a primary edge down the left, the icon squared,
-- Inter text instead of the blue.
--
-- Looks only: it is a button that triggers the transfer, so its scripts,
-- anchors and size stay Blizzard's. Art goes to alpha 0; our panel is a
-- texture at the bottom of the bar's own BACKGROUND layer (a child frame
-- could not go below it).

local Theme, Skin = ns.Theme, ns.Skin
local Skins = ns:GetModule("Skins") -- Blizzard Windows (Skins.lua): registers these when enabled

local FRAME = "ShardTransferImminentFrame"

local function isIcon(key)
  return type(key) == "string" and key:lower():find("icon", 1, true) ~= nil
    and not key:find("Border", 1, true) and not key:find("Glow", 1, true)
end

-- the icon: a texture under an "Icon" key on the bar or one of its children
local function findIcon(frame)
  for key, v in pairs(frame) do
    if isIcon(key) and type(v) == "table" and v.IsObjectType then
      if v:IsObjectType("Texture") then return v end
      local inner = v.Icon or v.icon or v.Texture
      if inner and inner.IsObjectType and inner:IsObjectType("Texture") then return inner end
    end
  end
  for _, child in ipairs({ frame:GetChildren() }) do
    if not child.skinOwn then
      local icon = findIcon(child)
      if icon then return icon end
    end
  end
end

-- every texture but the icon, on the bar and its children; an old backdrop's
-- colours off (no SetBackdrop: that writes fields Blizzard may read)
local function stripArt(frame, icon, depth)
  for _, region in ipairs({ frame:GetRegions() }) do
    if region:IsObjectType("Texture") and region ~= icon and not region.skinOwn then region:SetAlpha(0) end
  end
  if frame.NineSlice then frame.NineSlice:SetAlpha(0) end
  if frame.SetBackdropColor then
    pcall(frame.SetBackdropColor, frame, 0, 0, 0, 0)
    pcall(frame.SetBackdropBorderColor, frame, 0, 0, 0, 0)
  end
  if (depth or 0) < 1 then
    for _, child in ipairs({ frame:GetChildren() }) do
      if not child.skinOwn and child ~= frame.NineSlice then stripArt(child, icon, 1) end
    end
  end
end

local function restyleText(frame, depth)
  for _, region in ipairs({ frame:GetRegions() }) do
    if region:IsObjectType("FontString") and not region.skinOwn then Skin:Text(region, "label", 13) end
  end
  if (depth or 0) < 1 then
    for _, child in ipairs({ frame:GetChildren() }) do
      if not child.skinOwn then restyleText(child, 1) end
    end
  end
end

local function paintPanel(bg)
  local r, g, b, a = Theme:Color("surface")
  bg:SetColorTexture(r, g, b, a or 1)
end

local function paintEdge(edge)
  edge:SetColorTexture(Theme:Color("primary"))
end

local function paintHover(tex)
  local r, g, b = Theme:Color("text")
  tex:SetColorTexture(r, g, b, 0.06)
end

-- the panel spans the bar and, when the icon sits outside it (it does on this
-- client: left of the box), the icon too
local function place(frame, icon)
  local panel = frame.skinRefreshPanel
  panel:ClearAllPoints()
  panel:SetPoint("TOPRIGHT", frame, "TOPRIGHT", 0, 0)
  panel:SetPoint("BOTTOM", frame, "BOTTOM", 0, 0)
  local iconLeft = icon and icon:IsShown() and icon:GetLeft()
  local frameLeft = frame:GetLeft()
  if iconLeft and frameLeft and iconLeft < frameLeft then
    panel:SetPoint("LEFT", icon, "LEFT", -4, 0)
  else
    panel:SetPoint("LEFT", frame, "LEFT", 0, 0)
  end
end

local function refresh(frame)
  local icon = findIcon(frame)
  stripArt(frame, icon)
  if icon then
    icon:SetAlpha(1)
    icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
  end
  restyleText(frame)
  place(frame, icon)
end

local function build(frame)
  local panel = frame:CreateTexture(nil, "BACKGROUND", nil, -8)
  panel.skinOwn = true
  Theme:Paint(panel, paintPanel)
  frame.skinRefreshPanel = panel

  local edge = frame:CreateTexture(nil, "BACKGROUND", nil, -7)
  edge.skinOwn = true
  edge:SetPoint("TOPLEFT", panel); edge:SetPoint("BOTTOMLEFT", panel)
  edge:SetWidth(2)
  Theme:Paint(edge, paintEdge)

  local shade = CreateFrame("Frame", nil, frame)
  shade.skinOwn = true
  shade:SetAllPoints(panel)
  shade:SetFrameLevel(math.max(0, frame:GetFrameLevel() - 1))
  Theme:CreateShadow(shade, 3, "panel")

  -- hover: a faint lift over our panel instead of Blizzard's glow (it can be clicked)
  local hover = frame:CreateTexture(nil, "HIGHLIGHT")
  hover.skinOwn = true
  hover:SetAllPoints(panel)
  Theme:Paint(hover, paintHover)
end

Skins:AddSkin("worldRefresh", "World refresh notice", function()
  local frame = _G[FRAME]
  if not frame then return false end -- not built yet: retried on the next ADDON_LOADED
  build(frame)
  refresh(frame)
  frame:HookScript("OnShow", function(f) ns:SafeCall("Skin:worldRefresh", refresh, f) end)
end)
