local ns = Shards -- the core's namespace (this file is part of a load-on-demand pack)

-- Tooltips — where GameTooltip shows when something asks for the "default"
-- spot (Blizzard: bottom-right corner). DESIGN.md "Tooltips":
--   world (units, objects, nameplates)  follow the cursor (default), or a
--                                       fixed spot set in Edit Mode
--   UI frames                           beside the frame, 8 px gap, towards
--                                       the screen centre; above it when the
--                                       frame sits low (action bars)
-- Near an edge the tooltip goes to the other side of the cursor; it never
-- covers the cursor or its owner. Callers that pick their own anchor
-- (GameTooltip:SetOwner(self, "ANCHOR_RIGHT")) are left alone.
-- Unit tooltips get the Shards unit card (UnitCard.lua), world objects the
-- object card (ObjectCard.lua). When any of them shows, and for how long, is
-- ns.Tips' call (Core/Tips.lua, Core/TipsBlizzard.lua): nothing here hides
-- or fades a tooltip; the settings that hide some are a Tips filter.

local M = ns:NewModule("Tooltips", {
  -- with a pad the pointer is the dot in the middle, best left clear: world tooltips at the fixed spot
  padDefaults = { position = "FIXED" },
  settings = {
    { section = "Placement", pad = "follow",
      desc = "For units and objects in the world. Tooltips of buttons and frames always open beside them." },
    { key = "position", pad = false, type = "choice", label = "World tooltips", default = "CURSOR",
      desc = "Cursor: follows the mouse (with a gamepad: beside the dot in the middle) and flips near screen edges. Fixed: one spot you move in Edit Mode. Blizzard: the game's corner.",
      options = { { "CURSOR", "Cursor" }, { "FIXED", "Fixed" }, { "BLIZZARD", "Blizzard" } } },
    { key = "combat", type = "choice", label = "In combat", default = "COMPACT",
      desc = "Compact: the unit card shows only the name and a thin health bar. Hide: no world tooltips at all. Hold Alt for the full one.",
      options = { { "COMPACT", "Compact" }, { "FULL", "Full" }, { "HIDE", "Hide" } } },
    { key = "combatFriendly", pad = "shared", type = "toggle", label = "Hide friendly units in combat", default = true,
      desc = "No tooltip for friendly players and NPCs in the world while you fight. Hold Alt to see it." },
    { key = "combatEnemy", pad = "shared", type = "toggle", label = "Hide enemies in combat", default = true,
      desc = "No tooltip for enemies you can attack while you fight: your target frame shows them. Hold Alt to see it." },

    { section = "Who", pad = "follow", desc = "Hold Alt to see any tooltip these hide." },
    { key = "players", pad = "shared", type = "choice", label = "Other players", default = "ALWAYS",
      desc = "Hide strangers' tooltips where crowds gather. Group members always show.",
      options = { { "ALWAYS", "Always" }, { "CITY", "Not in capitals" }, { "RESTING", "Not in capitals or inns" } } },
    { key = "playerPets", type = "toggle", label = "Other players' pets", default = false,
      desc = "Tooltips for other players' pets, guardians and totems. Your own pet always shows." },
    { key = "hideTarget", type = "toggle", label = "Hide for your target", default = false,
      desc = "No tooltip when you hover the unit you already target: the target frame shows it." },

    { section = "Unit card", pad = "follow", toggle = "unitCard",
      desc = "Name, level, health and target in the Shards style. Off: Blizzard's unit tooltip." },
    { key = "guild", type = "toggle", label = "Guild", default = true,
      desc = "The guild of other players, under their name." },
    { key = "target", type = "toggle", label = "Who they target", default = true,
      desc = "The unit's own target, at the bottom of the card." },
    { key = "healthText", type = "toggle", label = "Health numbers", default = true,
      desc = "Health as numbers inside the bar. Off: a thin bar." },

    { section = "Object card", pad = "follow", toggle = "objectCard",
      desc = "Herbs, ore, chests and signs: the name, the skill they need (your rank / required) and what to do. Mailboxes never get a tooltip: the cursor already says it." },
  },
})

local Plain = ns.Compat.Plain

local CURSOR_X, CURSOR_Y = 20, 20 -- right of / below the cursor (clears the arrow)
local CURSOR_BACK = 12            -- left of / above it, when flipped at an edge
local GAP = 8                     -- beside a UI frame
local EDGE = 8                    -- kept from the screen edges

-- default fixed spot (Edit Mode moves it). With a pad: over the target frame and
-- its debuff row, right edges aligned: beside the dot you look at, clear of it
local HOLDER_W, HOLDER_H = 240, 90
local FIXED_POINT = {
  desktop = { "BOTTOMRIGHT", "BOTTOMRIGHT", -24, 260 },
  pad = { "BOTTOM", "BOTTOM", 440 - HOLDER_W / 2, 458 },
  handheld = { "BOTTOM", "BOTTOM", 380 - HOLDER_W / 2, 384 },
}

--------------------------------------------------------------------------
-- Geometry helpers (in the tooltip's own scale)
--------------------------------------------------------------------------

-- the frame the player actually sees: our cards copy the tooltip's anchor,
-- so flip decisions use their size when one is up
local function shownSize(tip)
  local card = ns.Tips:CardFrame(tip)
  if card then return card:GetWidth(), card:GetHeight() end
  return tip:GetWidth(), tip:GetHeight()
end

local function screenSize(tip)
  local k = UIParent:GetEffectiveScale() / tip:GetEffectiveScale()
  return UIParent:GetWidth() * k, UIParent:GetHeight() * k
end

local function placeAtCursor(tip)
  local eff = tip:GetEffectiveScale()
  local cx, cy = GetCursorPosition()
  if GetCursorCenterPosition and ns.Tips:Aiming() then cx, cy = GetCursorCenterPosition() end -- the pad's dot
  cx, cy = cx / eff, cy / eff
  local w, h = shownSize(tip)
  w, h = Plain(w) or 200, Plain(h) or 80
  local sw = screenSize(tip)
  local x, hp = cx + CURSOR_X, "LEFT"
  if x + w > sw - EDGE then x, hp = cx - CURSOR_BACK, "RIGHT" end
  local y, vp = cy - CURSOR_Y, "TOP"
  if y - h < EDGE then y, vp = cy + CURSOR_BACK, "BOTTOM" end
  tip:ClearAllPoints()
  tip:SetPoint(vp .. hp, UIParent, "BOTTOMLEFT", x, y)
end

-- the group's loot rolls lie over the fixed spot: how far up clears them (0: they don't)
local function rollsLift(holder)
  local loot = ns:IsModuleActive("Loot") and ns:GetModule("Loot")
  local stack = loot and loot.rollStack
  if not (stack and stack:IsVisible()) then return 0 end
  local low, high
  for _, c in ipairs(stack.cardFrames or {}) do
    if c:IsShown() then
      local b, t = Plain(c:GetBottom()), Plain(c:GetTop())
      if b and t then low, high = math.min(low or b, b), math.max(high or t, t) end
    end
  end
  local l, r, b, t = holder:GetLeft(), holder:GetRight(), holder:GetBottom(), holder:GetTop()
  local sl, sr = stack:GetLeft(), stack:GetRight()
  if not (low and l and sl) or low >= t or high <= b or sl >= r or sr <= l then return 0 end
  return high + GAP - b
end

-- grow away from the screen edge the fixed spot is near; from the middle upwards
local function placeFixed(tip, holder)
  local x, y = holder:GetCenter()
  local sw, sh = UIParent:GetWidth(), UIParent:GetHeight()
  if not (Plain(x) and Plain(y)) then return placeAtCursor(tip) end
  local up = y < sh * 0.6
  local point = (up and "BOTTOM" or "TOP") .. (x > sw / 2 and "RIGHT" or "LEFT")
  tip:ClearAllPoints()
  tip:SetPoint(point, holder, point, 0, up and rollsLift(holder) or 0)
end

-- beside a UI frame, towards the screen centre; above it when it sits in the
-- bottom quarter (action bars), below when in the top tenth
local function placeBeside(tip, owner)
  local l, b, w, h = owner:GetRect()
  l, b, w, h = Plain(l), Plain(b), Plain(w), Plain(h)
  if not (l and b and w and h) then return false end
  local s = owner:GetEffectiveScale() / UIParent:GetEffectiveScale()
  local cx, cy = (l + w / 2) * s, (b + h / 2) * s
  local sw, sh = UIParent:GetWidth(), UIParent:GetHeight()
  local right = cx > sw / 2
  tip:ClearAllPoints()
  if cy < sh * 0.25 then
    local hp = right and "RIGHT" or "LEFT"
    tip:SetPoint("BOTTOM" .. hp, owner, "TOP" .. hp, 0, GAP)
  elseif cy > sh * 0.9 then
    local hp = right and "RIGHT" or "LEFT"
    tip:SetPoint("TOP" .. hp, owner, "BOTTOM" .. hp, 0, -GAP)
  elseif right then
    tip:SetPoint("TOPRIGHT", owner, "TOPLEFT", -GAP, 0)
  else
    tip:SetPoint("TOPLEFT", owner, "TOPRIGHT", GAP, 0)
  end
  return true
end

-- the world, or a frame so big it might as well be (full-screen canvases)
local function isWorldOwner(owner) return ns.Tips:IsWorldOwner(owner) end

--------------------------------------------------------------------------
-- The default-anchor hook
--------------------------------------------------------------------------

-- the tooltip GameTooltip_SetDefaultAnchor last placed for the world
M.follow = nil -- GameTooltip while it follows the cursor
M.world = nil  -- GameTooltip while it shows a world tooltip (any mode)

function M:IsWorldTooltip(tip)
  return self.world == tip
end

local function onDefaultAnchor(tip, owner)
  if tip ~= GameTooltip or tip:IsForbidden() then return end
  local mode = M.db.position
  M.follow, M.world = nil, nil
  if mode == "BLIZZARD" then return end
  if isWorldOwner(owner) then
    M.world = tip
    if mode == "FIXED" and M.holder then
      placeFixed(tip, M.holder)
    else
      M.follow = tip
      placeAtCursor(tip)
    end
  elseif not placeBeside(tip, owner) then
    M.follow = tip
    placeAtCursor(tip)
  end
end

-- In combat: compact (the unit card shows less), full, or hidden unless Alt
-- a world tooltip about the unit you already target (setting "hideTarget")
function M:IsOwnTarget(tip)
  if not self.db.hideTarget or not ns.TooltipStyle:IsWorld(self, tip) then return false end
  if not Plain(UnitExists("target")) then return false end
  local _, unit = tip:GetUnit()
  unit = Plain(unit)
  if not unit and Plain(UnitExists("mouseover")) then unit = "mouseover" end
  return unit and Plain(UnitIsUnit(unit, "target")) and true or false
end

-- Capital cities (uiMapIDs): Classic-era / TBC / Wrath first, retail after.
-- Sanctuaries (Shattrath, Dalaran) also count, whatever their map ID.
local CITY_MAPS = {
  [1453] = true, [1454] = true, [1455] = true, [1456] = true, [1457] = true, [1458] = true, -- classic capitals
  [1947] = true, [1954] = true, [1955] = true, -- Exodar, Silvermoon, Shattrath
  [84] = true, [85] = true, [87] = true, [88] = true, [89] = true, [90] = true, -- retail capitals
  [103] = true, [110] = true, [111] = true, [125] = true, [126] = true, [627] = true, [2112] = true, [2339] = true,
}

local function inCity()
  local pvp = Plain((C_PvP.GetZonePVPInfo()))
  if pvp == "sanctuary" then return true end
  local map = C_Map and C_Map.GetBestMapForUnit and Plain(C_Map.GetBestMapForUnit("player"))
  return map and CITY_MAPS[map] or false
end

-- recomputed on zone / resting changes, not per tooltip
function M:UpdatePlace()
  self.city = inCity() and true or false
  self.resting = Plain(IsResting()) and true or false
end

-- another player's pet, guardian or totem (player-controlled, not a player);
-- your own pet is not one of these
local function isOtherPet(unit)
  if Plain(UnitIsPlayer(unit)) or not Plain(UnitPlayerControlled(unit)) then return false end
  return not Plain(UnitIsUnit(unit, "pet"))
end

-- a world tooltip the settings hide: another player where "players" hides
-- them (group members always show), or another player's pet ("playerPets"
-- off). Alt shows everything.
function M:IsHiddenPlayer(tip)
  if IsAltKeyDown() or not ns.TooltipStyle:IsWorld(self, tip) then return false end
  local mode = self.db.players
  local hidePlayers = (mode == "CITY" and self.city) or (mode == "RESTING" and (self.city or self.resting))
  local hidePets = not self.db.playerPets
  if not (hidePlayers or hidePets) then return false end
  local _, unit = tip:GetUnit()
  unit = Plain(unit)
  if not unit and Plain(UnitExists("mouseover")) then unit = "mouseover" end
  if not unit then return false end
  if hidePets and isOtherPet(unit) then return true end
  if not hidePlayers or not Plain(UnitIsPlayer(unit)) or Plain(UnitIsUnit(unit, "player")) then return false end
  if Plain(UnitInParty(unit)) or Plain(UnitInRaid(unit)) then return false end
  return true
end

-- a unit whose tooltip goes while you fight: friendly ("combatFriendly")
-- or one you can attack ("combatEnemy")
local function combatHidesUnit(unit)
  if M.db.combatFriendly and ns.Compat.Friendly(unit) then return true end
  if M.db.combatEnemy and ns.Compat.Attackable(unit) then return true end
  return false
end

-- a world tooltip about a unit the combat toggles hide; Alt shows it
function M:IsHiddenFriendly(tip)
  if not (self.db.combatFriendly or self.db.combatEnemy) or not InCombatLockdown() or IsAltKeyDown() then return false end
  if not ns.TooltipStyle:IsWorld(self, tip) then return false end
  local _, unit = tip:GetUnit()
  unit = Plain(unit)
  if not unit and Plain(UnitExists("mouseover")) then unit = "mouseover" end
  return unit and combatHidesUnit(unit) or false
end

-- a world tooltip the settings hide: your target, strangers in town, others'
-- pets, units in combat, every world tooltip in combat ("combat" = hide).
-- A Tips filter (Core/TipsBlizzard.lua): such a tooltip is never seen.
local function hidden(tip)
  if not M.enabled then return false end
  if M:IsOwnTarget(tip) or M:IsHiddenPlayer(tip) or M:IsHiddenFriendly(tip) then return true end
  return M.world == tip and M.db.combat == "HIDE" and InCombatLockdown() and not IsAltKeyDown()
end

function M:Compact()
  return self.db.combat == "COMPACT" and InCombatLockdown() and not IsAltKeyDown()
end

-- The MultiLanguage addon puts a box with the creature's name in its language by the unit
-- tooltip. In the game's own language that is the name the tooltip already shows: no box then.
local function dropRepeatedName()
  local box, header = _G.TranslationTooltipFrame, _G.TranslationTooltipFrameHeader
  if M.boxHooked or not (box and header) then return end
  M.boxHooked = true
  hooksecurefunc(box, "Show", function() -- each frame of the hover, its text already set
    if not M.enabled then return end
    local name, text = Plain((UnitName("mouseover"))), Plain(header:GetText())
    if name and text and name:lower() == text:lower() then box:Hide() end
  end)
end

function M:OnEnable()
  dropRepeatedName()
  -- fixed spot: an empty frame Edit Mode moves
  local holder = CreateFrame("Frame", nil, UIParent)
  holder:SetSize(HOLDER_W, HOLDER_H)
  self.holder = holder
  local size = ns.Input:Size()
  local point = FIXED_POINT[size] or FIXED_POINT.pad -- (Monitor and Laptop share one)
  ns.Movers:Register(holder, "tooltip", "Tooltip", point)
  ns.Movers:SetDisabled("tooltip", self.db.position ~= "FIXED")

  hooksecurefunc("GameTooltip_SetDefaultAnchor", function(tip, owner)
    ns:SafeCall("Tooltips:anchor", onDefaultAnchor, tip, owner)
  end)
  -- any other placement (SetOwner with its own anchor) ends following; the
  -- default-anchor hook runs after its own SetOwner, so it sets it again
  hooksecurefunc(GameTooltip, "SetOwner", function(tip)
    if M.follow == tip then M.follow = nil end
    if M.world == tip then M.world = nil end
  end)
  GameTooltip:HookScript("OnHide", function(tip)
    if M.follow == tip then M.follow = nil end
    if M.world == tip then M.world = nil end
  end)
  -- where you are, for "players" (capital city, rest area)
  self:UpdatePlace()
  local function place() ns:SafeCall("Tooltips:place", M.UpdatePlace, M) end
  self:RegisterEvent("PLAYER_ENTERING_WORLD", place)
  self:RegisterEvent("ZONE_CHANGED_NEW_AREA", place)
  self:RegisterEvent("ZONE_CHANGED", place)
  self:RegisterEvent("ZONE_CHANGED_INDOORS", place)
  self:RegisterEvent("PLAYER_UPDATE_RESTING", place)
  -- you target the unit you are hovering: the filter decides again
  self:RegisterEvent("PLAYER_TARGET_CHANGED", function() ns.Tips:Resync("target") end)

  local driver = CreateFrame("Frame")
  driver:SetScript("OnUpdate", function()
    local tip = M.follow
    if tip and tip:IsShown() and not ns.Tips:Mouselook() then placeAtCursor(tip) end
  end)

  -- Alt in combat: bring a hidden world tooltip back (Blizzard re-shows it
  -- on the next mouseover update; Tips redraws a compact card in full)
  self:RegisterEvent("MODIFIER_STATE_CHANGED", function(_, _, key)
    if key ~= "LALT" and key ~= "RALT" then return end
    if not IsAltKeyDown() or not Plain(UnitExists("mouseover")) or GameTooltip:IsShown() then return end
    local hiddenInCombat = M.db.combat == "HIDE" and InCombatLockdown()
    local hiddenPlayer = ((M.db.players == "CITY" or M.db.players == "RESTING") and Plain(UnitIsPlayer("mouseover")))
      or (not M.db.playerPets and isOtherPet("mouseover"))
    local hiddenFriendly = InCombatLockdown() and combatHidesUnit("mouseover")
    if hiddenInCombat or hiddenPlayer or hiddenFriendly then
      GameTooltip_SetDefaultAnchor(GameTooltip, UIParent)
      GameTooltip:SetUnit("mouseover")
    end
  end)

  -- Blizzard's tooltip and the cards: timed and shown by ns.Tips
  ns.Tips:Bridge(function() return M.enabled end)
  if not self.filtered then
    self.filtered = true
    ns.Tips:AddFilter(hidden)
  end
  if ns.UnitCard then ns.UnitCard:Enable(self) end
  if ns.ObjectCard then ns.ObjectCard:Enable(self) end
end

--------------------------------------------------------------------------
-- Settings
--------------------------------------------------------------------------

function M:OnSettingChanged(key, value)
  if key == "position" then
    ns.Movers:SetDisabled("tooltip", value ~= "FIXED")
  else
    ns.Tips:Resync("settings") -- cards on / off, who is hidden: decided again for what is up
  end
end
