local ns = Shards -- the core's namespace (this file is part of a load-on-demand pack)
if not ns.Input:IsPad() or not ns.LegacySkin then return end

-- The Legacy window with a gamepad (the base: Legacy.lua; docs/PAD_FLOW.md 13). Blizzard's
-- own bindings do the work: its code spends the points and opens the cards. Its keys stay: A,
-- X (share a challenge), Menu (filter), LB / RB, on the tree A / Y / X held. What they do is
-- read from fields and shown / enabled, its talent functions are never called: ours would
-- taint their caches. Ours: the focus marker, the hint bar, small LB / RB by the tabs, Y
-- tracks a challenge, B goes from the cards back to the category, A on the open category goes
-- to its cards, and no search.

local L = ns.LegacySkin
local Skin, Plain = ns.Skin, ns.Compat.Plain

L.tabX = 34 -- room for LB

function L:Away(f)
  if not f or f.skinAway then return end
  f.skinAway = true
  ns.TalentsSkin:Away(f)
end

-- no search: the filter takes the row, its key beside it
function L:SearchRow(list, filter)
  self:Away(list.SearchBox)
  if not filter then return end
  ns.Pad:Quiet(filter.GamepadFocusIcon)
  Skin:Pin(filter, { "TOPLEFT", list, "TOPLEFT", 8, -8 }, { "TOPRIGHT", list, "TOPRIGHT", -36, -8 })
  ns.Pad:Glyph(list, "PADFORWARD"):SetPoint("LEFT", filter, "RIGHT", 6, 0)
end

local CHALLENGES, TREE = 2, 3 -- LegacySystemFrame.currentPage
local CARD, TALENT = "ButtonContext_LegacyChallenge", "ButtonContext_LegacyTreeTalent"

local function setup(f)
  local list = f.ChallengesPage and f.ChallengesPage.CategoryList
  local pane = f.ChallengesPage and f.ChallengesPage.DetailPane
  local page = f.TreePage
  local panel = page and page.LegacyTreeTraitPanel
  local STATES = _G.TalentButtonUtil and _G.TalentButtonUtil.BaseVisualState or {}

  local function usable(b) return b ~= nil and b:IsVisible() and b:IsEnabled() and true or false end
  local function within(w)
    while w do
      if w == f then return true end
      w = w:GetParent()
    end
    return false
  end

  ---- challenges
  local function focus(b) ns.Pad:FocusButton(f, b) end

  -- the highest row of a list that passes (nil test: any)
  local function topRow(box, test)
    local best, top
    if not (box and box.ForEachFrame) then return nil end
    box:ForEachFrame(function(b)
      local y = b:IsVisible() and Plain(b:GetTop())
      if y and (not test or test(b)) and (not top or y > top) then best, top = b, y end
    end)
    return best
  end

  local function toCards() focus(topRow(pane and pane.ScrollBox)) end
  local function toList()
    local box = list and list.ScrollBox
    -- the category itself, not the parent that is lit with it; scrolled out of sight: the first row
    focus(topRow(box, function(b) return b.selected and not b.collapsable end)
      or topRow(box, function(b) return b.selected end) or topRow(box))
  end

  -- the open category (no parent row): A goes on to its cards
  local function openLeaf(cur) return cur.skinCat and cur.selected and not cur.collapsable or false end

  local TRACK = Enum.ContentTrackingType and Enum.ContentTrackingType.Achievement
  local function trackable(c)
    if not (C_ContentTracking and TRACK and c.id) then return false end
    local off = Enum.GameRule and Enum.GameRule.TrackAchievementsDisabled
    if off and C_GameRules and C_GameRules.IsGameRuleActive(off) then return false end
    if C_ContentTracking.IsTracking(TRACK, c.id) then return true end
    return not select(13, GetAchievementInfo(c.id)) -- earned by this character: nothing to track
  end
  -- the game's call, not the card's ToggleTracking (it keeps a list of its own)
  local function track()
    local c = ns.Pad:Current()
    if not (c and c.buttonContext == CARD and trackable(c)) then return end
    if C_ContentTracking.IsTracking(TRACK, c.id) then
      C_ContentTracking.StopTracking(TRACK, c.id, Enum.ContentTrackingStopType.Manual)
    else
      local err = C_ContentTracking.StartTracking(TRACK, c.id)
      if err and ContentTrackingUtil and ContentTrackingUtil.DisplayTrackingError then
        ContentTrackingUtil.DisplayTrackingError(err)
      end
    end
    if c.Tracked then
      local on = C_ContentTracking.IsTracking(TRACK, c.id) and true or false
      c.Tracked:SetChecked(on)
      c.Tracked:SetShown(on or not c.collapsed)
    end
  end

  ---- the tree
  local function canAdd(b) return STATES.Selectable ~= nil and b.visualState == STATES.Selectable end
  local function canRemove(b)
    local info = b.nodeInfo
    return info ~= nil and Plain(info.canRefundRank) and (Plain(info.ranksPurchased) or 0) > 0 or false
  end

  local function treeHints(h, cur)
    if usable(panel.ApplyButton) then h.PAD3 = "Apply (hold)" end
    local all = panel.UndoButton and panel.UndoButton:IsVisible() and "undo all" or usable(panel.ResetButton) and "reset tree"
    if cur and cur.buttonContext == TALENT then
      h.PAD1 = canAdd(cur) and "Add point" or false
      if canRemove(cur) then h.PAD4 = all and ("Remove point (hold: %s)"):format(all) or "Remove point" end
    elseif cur then
      h.PAD1 = not (cur.GetChecked and cur:GetChecked()) and "Show tree" or false
    end
    if all and not h.PAD4 then h.PAD4 = all == "undo all" and "Undo all (hold)" or "Reset tree (hold)" end
  end

  local function hints(cur)
    local h = { PAD1 = false, PADLSHOULDER = "", PADRSHOULDER = "Tabs" }
    if cur and not within(cur) then -- the filter's menu
      return { PAD1 = "Select", PAD2 = "Back" }
    end
    if f.currentPage == TREE and panel then
      treeHints(h, cur)
    elseif f.currentPage == CHALLENGES and cur then
      h["<right-stick-vertical>"] = "Scroll"
      if cur.buttonContext == CARD then
        h.PAD1 = cur.collapsed and "Expand" or "Collapse"
        h.PAD3 = "Share in chat"
        if not InCombatLockdown() then -- ours: no bindings in combat
          h.PAD2 = "Back"
          if trackable(cur) then h.PAD4 = C_ContentTracking.IsTracking(TRACK, cur.id) and "Untrack" or "Track" end
        end
      elseif cur.collapsable then
        local cb = cur.GetCollapseButton and cur:GetCollapseButton()
        h.PAD1 = cb and cb.skinCollapsed and "Open" or "Collapse"
      else
        h.PAD1 = openLeaf(cur) and not InCombatLockdown() and "To the challenges" or "Show"
      end
    end
    return h
  end

  -- A and B of ours stay ours until let go: the focus has moved on by then, and
  -- Blizzard's key would take the release (B: the window closed)
  local held = {}
  local function step(key, fn)
    return function() held[key] = true; fn() end
  end
  local goCards, goList = step("PAD1", toCards), step("PAD2", toList)
  local function nothing() end
  local function keys(cur)
    local k = { PADBACK = nothing } -- Blizzard's: type in the search
    for key in pairs(held) do
      if IsKeyDown(key) then k[key] = nothing else held[key] = nil end
    end
    if f.currentPage ~= CHALLENGES or not cur or GetCursorInfo() or not within(cur) then return k end
    if cur.buttonContext == CARD then
      k.PAD2 = k.PAD2 or goList
      if trackable(cur) then k.PAD4 = track end
    elseif openLeaf(cur) and pane and topRow(pane.ScrollBox) then
      k.PAD1 = k.PAD1 or goCards
    end
    return k
  end

  ns.Pad:Attach(f, { drive = "blizzard", hints = hints, keys = keys })

  -- the right stick's big glyph on the scroll thumb: the hint bar says it
  local mine = {}
  for _, box in ipairs({ list or false, pane or false }) do
    local track2 = box and box.ScrollBar and box.ScrollBar.Track
    if track2 and track2.Thumb then mine[track2.Thumb] = true end
  end
  local stick = _G.GamepadScrollBarHint
  if stick and stick.SetOwner and stick.Texture then
    hooksecurefunc(stick, "SetOwner", function(s, owner) s.Texture:SetAlpha(mine[owner] and 0 or 1) end)
  end

  if panel then ns.TalentsSkin:PadWords(panel, canAdd, canRemove) end
end

function L:Dressed(f) ns:SafeCall("Legacy:pad", setup, f) end
