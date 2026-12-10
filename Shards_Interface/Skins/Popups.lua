local ns = Shards -- the core's namespace (this file is part of a load-on-demand pack)

-- Confirmation popups (StaticPopup1..n) in the Shards look: Blizzard's
-- dialog border and background off, our panel behind, text in our fonts,
-- buttons as kit buttons (the accept button primary, or danger when it
-- deletes / abandons / resets something), edit boxes flat, close button ours.
-- Covers every popup the game shows through StaticPopup ("the world around
-- you will refresh", delete item, release spirit, summons, our own reload
-- prompts...).
--
-- Looks only, like the game menu: the popups confirm protected actions, so
-- nothing of Blizzard's layout is touched (no anchors, no sizes, no fields
-- Blizzard reads); art goes to alpha 0, our panel sits one level below the
-- dialog, and per-show work runs in a HookScript after Blizzard's OnShow.

local Kit, Skin = ns.Kit, ns.Skin
local Skins = ns:GetModule("Skins") -- Blizzard Windows (Skins.lua): registers these when enabled
local IsSecret = ns.Compat.IsSecret
local hide = Skin.Hide

local MAX_BUTTONS = 4
local MAX_DIALOGS = 4 -- STATICPOPUP_NUMDIALOGS where the client has it

-- accept buttons that destroy something read as danger
local DANGER = { "DELETE", "ABANDON", "DESTROY", "UNLEARN", "RESET", "FORGET", "DISBAND", "REMOVE" }

local function isDanger(which)
  if type(which) ~= "string" or IsSecret(which) then return false end
  local w = which:upper()
  for _, word in ipairs(DANGER) do
    if w:find(word, 1, true) then return true end
  end
  return false
end

-- a child by parentKey (newer clients) or by global name (older ones)
local function part(dialog, key, suffix)
  local v = dialog[key]
  if v then return v end
  local name = dialog:GetName()
  return name and _G[name .. (suffix or key)]
end

local function button(dialog, i)
  local container = dialog.ButtonContainer
  local b = container and container["Button" .. i]
  if b then return b end
  b = dialog["button" .. i]
  if b then return b end
  local name = dialog:GetName()
  return name and _G[name .. "Button" .. i]
end

-- Blizzard's art: border / background frames and plain textures, kept: the
-- alert icon and anything we made ourselves
local function stripArt(dialog)
  for _, key in ipairs({ "Border", "BG", "Bg", "Background", "NineSlice", "Separator" }) do
    local v = dialog[key]
    if v then
      if v.IsObjectType and v:IsObjectType("Texture") then hide(v) else Skin:Strip(v); hide(v.NineSlice); hide(v) end
    end
  end
  local alert = part(dialog, "AlertIcon")
  for _, region in ipairs({ dialog:GetRegions() }) do
    if region:IsObjectType("Texture") and region ~= alert and not region.skinOwn then region:SetAlpha(0) end
  end
  -- an old backdrop dialog: its colours off (no SetBackdrop: that writes fields)
  if dialog.SetBackdropColor then
    pcall(dialog.SetBackdropColor, dialog, 0, 0, 0, 0)
    pcall(dialog.SetBackdropBorderColor, dialog, 0, 0, 0, 0)
  end
end

-- per show: buttons may change text / enable state, the accept variant
-- follows the dialog's kind
local function refresh(dialog)
  stripArt(dialog)
  local danger = isDanger(dialog.which)
  for i = 1, MAX_BUTTONS do
    local b = button(dialog, i)
    if b then
      local variant = i == 1 and (danger and "danger" or "primary") or "secondary"
      -- the kit adds the danger outline only on a button's first dressing
      if variant == "danger" and b.kitButton and not b.line then b.line = Kit.Outline(b) end
      Skin:Button(b, variant)
    end
  end
  local extra = part(dialog, "ExtraButton")
  if extra then Skin:Button(extra, "secondary") end
end

local function skinDialog(dialog)
  if not dialog or dialog.skinPopup then return end
  dialog.skinPopup = true

  -- our panel behind the dialog (its own level stays Blizzard's)
  local panel = CreateFrame("Frame", nil, dialog, "BackdropTemplate")
  panel:SetAllPoints()
  panel:SetFrameLevel(math.max(0, dialog:GetFrameLevel() - 1))
  Kit:Panel(panel)
  dialog.skinPanel = panel

  -- text: body for the message, muted for the line under it
  local text = part(dialog, "Text")
  if text then Skin:Text(text, "body") end
  local sub = part(dialog, "SubText") or part(dialog, "ExtraText")
  if sub then Skin:Text(sub, "muted", 12) end

  Skin:Close(part(dialog, "CloseButton"))
  Skin:EditBox(part(dialog, "EditBox"))
  Skin:EditBox(part(dialog, "WideEditBox"))

  refresh(dialog)
  dialog:HookScript("OnShow", function(d) ns:SafeCall("Skin:popups", refresh, d) end)
end

Skins:AddSkin("popups", "Confirmation popups", function()
  local count = STATICPOPUP_NUMDIALOGS or MAX_DIALOGS
  local found = false
  for i = 1, count do
    local dialog = _G["StaticPopup" .. i]
    if dialog then
      found = true
      skinDialog(dialog)
    end
  end
  if not found then return false end -- not built yet: retried on the next ADDON_LOADED
end)
