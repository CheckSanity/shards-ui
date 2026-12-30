local ns = Shards -- the core's namespace (this file is part of a load-on-demand pack)

-- Tracked quests (Blizzard's objective tracker) in the Shards look:
--   at rest   no panel; Inter with a soft shadow, header art off
--   hover     a dark kit panel fades in behind it
--   bars      flat, in the primary colour
--   combat    fades to 40% unless you point at it
-- Looks only: Blizzard keeps its position (Edit Mode), layout and item
-- buttons (secure), so nothing is moved or resized here.

local Theme, Kit, Skin = ns.Theme, ns.Kit, ns.Skin
local Skins = ns:GetModule("Skins") -- Blizzard Windows (Skins.lua): registers these when enabled

local function fonts()
  local function set(obj, weight, size)
    if obj and obj.SetFont then
      obj:SetFont(Theme:Font(weight), size, "")
      if obj.SetShadowColor then obj:SetShadowColor(0, 0, 0, 0.9); obj:SetShadowOffset(1, -1) end
    end
  end
  set(_G.ObjectiveTrackerHeaderFont, "semibold", 12)
  set(_G.ObjectiveTrackerLineFont, "medium", 12)
  set(_G.ObjectiveTrackerFont12, "medium", 12)
  set(_G.ObjectiveTrackerFont13, "semibold", 13)
  set(_G.ObjectiveTrackerFont14, "semibold", 13)
  set(_G.ObjectiveFont, "medium", 12)
end

local function skinBar(bar)
  if not bar or bar.skinBar then return end
  bar.skinBar = true
  Skin:Strip(bar)
  for _, key in ipairs({ "BorderLeft", "BorderRight", "BorderMid", "Border", "BarBG", "BarFrame", "BarFrame2", "BarFrame3", "BarGlow", "Sheen", "Starburst" }) do
    Skin.Hide(bar[key])
  end
  if bar.SetStatusBarTexture then bar:SetStatusBarTexture(Theme.media.flat) end
  local bg = bar:CreateTexture(nil, "BACKGROUND", nil, -1)
  bg:SetAllPoints()
  Theme:Paint(bar, function(b)
    if b.SetStatusBarColor then b:SetStatusBarColor(Theme:Color("primary")) end
    bg:SetColorTexture(1, 1, 1, 0.08)
  end)
  if bar.Label then bar.Label:SetFont(Theme:Font("semibold"), 10, "OUTLINE") end
end

local function skinHeader(header)
  if not header or header.skinHeader then return end
  header.skinHeader = true
  Skin.Hide(header.Background)
  if header.Text then Skin:Text(header.Text, "muted", 11) end
end

local TRACKERS = { "QuestObjectiveTracker", "CampaignQuestObjectiveTracker", "AchievementObjectiveTracker",
  "BonusObjectiveTracker", "WorldQuestObjectiveTracker", "ProfessionsRecipeTracker", "ScenarioObjectiveTracker",
  "MonthlyActivitiesObjectiveTracker", "AdventureObjectiveTracker", "UIWidgetObjectiveTracker" }

Skins:AddSkin("tracker", "Tracked quests", function()
  local otf = _G.ObjectiveTrackerFrame
  if not otf then return false end -- not loaded yet: retried
  fonts()
  skinHeader(otf.Header)
  for _, name in ipairs(TRACKERS) do
    local t = _G[name]
    if t then
      skinHeader(t.Header)
      if t.GetProgressBar then
        hooksecurefunc(t, "GetProgressBar", function(self, key)
          local pb = self.usedProgressBars and self.usedProgressBars[key]
          if pb then ns:SafeCall("Tracker:bar", skinBar, pb.Bar) end
        end)
      end
      if t.GetTimerBar then
        hooksecurefunc(t, "GetTimerBar", function(self, key)
          local tb = self.usedTimerBars and self.usedTimerBars[key]
          if tb then ns:SafeCall("Tracker:bar", skinBar, tb.Bar) end
        end)
      end
    end
  end

  -- the hover panel: ours, beside Blizzard's frame (not inside it)
  local panel = CreateFrame("Frame", nil, UIParent, "BackdropTemplate")
  panel:SetPoint("TOPLEFT", otf, "TOPLEFT", -10, 6)
  panel:SetPoint("BOTTOMRIGHT", otf, "BOTTOMRIGHT", 8, -8)
  panel:SetFrameStrata(otf:GetFrameStrata())
  panel:SetFrameLevel(math.max(0, otf:GetFrameLevel() - 1))
  Kit:Panel(panel, "panel")
  panel:SetAlpha(0)
  panel:EnableMouse(false)

  local elapsedSum = 0
  panel:SetScript("OnUpdate", function(self, elapsed)
    elapsedSum = elapsedSum + elapsed
    if elapsedSum < 0.03 then return end
    local dt = elapsedSum
    elapsedSum = 0
    local shown = otf:IsVisible()
    local hover = shown and otf:IsMouseOver(6, -8, -10, 8)
    -- the panel only while pointing at it (and only when there's something in it)
    local want = (hover and (otf:GetHeight() or 0) > 30) and 1 or 0
    local a = self:GetAlpha()
    if a ~= want then
      self:SetAlpha(want > a and math.min(1, a + dt * 6) or math.max(0, a - dt * 4))
    end
    -- in combat: quieter, unless you point at it
    if shown and not otf.shardsHidden then -- parked by the Shards quest tracker: its alpha is that module's
      local target = (InCombatLockdown() and not hover) and 0.4 or 1
      local cur = otf:GetAlpha()
      if math.abs(cur - target) > 0.01 then
        otf:SetAlpha(target > cur and math.min(target, cur + dt * 4) or math.max(target, cur - dt * 2))
      end
    end
  end)
end)
