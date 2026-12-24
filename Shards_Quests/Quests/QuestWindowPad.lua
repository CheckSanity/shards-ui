local ns = Shards -- the core's namespace (this file is part of a load-on-demand pack)
if not ns.Input:IsPad() then return end

-- The quest window and NPC dialogue with a gamepad (the base: QuestWindow.lua).
-- Blizzard's gamepad UI drives both (A accepts / continues / talks); ours is the look, the
-- hint bar, and the reward page: A only chooses a reward; X, and nothing else, completes, once
-- one is chosen or when there is nothing to choose. The reward card says which button does what.
-- Our keys are bindings (ns.Pad:Attach keys), per page: Blizzard's own A would complete
-- without a choice. Nothing of ours takes presses.

local M = ns:GetModule("Quests")
local View = M.View
local Plain = ns.Compat.Plain

-- the footer's buttons are the hint bar's prompts: no footer row, the page runs to the bottom
M.bottom = 14

--------------------------------------------------------------------------
-- Keys
--------------------------------------------------------------------------

local function isChoice(cur) return cur and cur.padShape and cur.data and cur.data.onClick ~= nil end

local function nudge(text)
  if UIErrorsFrame then UIErrorsFrame:AddMessage(text, 1, 0.82, 0.3) end
  PlaySound(SOUNDKIT and SOUNDKIT.IG_QUEST_LOG_ABANDON_QUEST or 846)
end

-- The quest text page: Blizzard holds its cursor still there (A accepts at
-- once), so the D-pad walks the rewards with our own focus (ns.Pad:Hold):
-- down / up from reward to reward, up from the first back to the text. Each
-- shows its card beside the window. A still accepts.
local WALK = { PADDDOWN = 1, PADLSTICKDOWN = 1, PADDUP = -1, PADLSTICKUP = -1 }
function M:PadWalk(button)
  local step = WALK[button]
  if not step then return false end
  local v = self.questView
  local list = {}
  for i = 1, v and v.tileN or 0 do
    local t = v.tiles[i]
    if t and t:IsShown() and t.data then list[#list + 1] = t end
  end
  if #list == 0 then return false end
  local at = 0
  for i, t in ipairs(list) do if t == ns.Pad.held then at = i end end
  local to = at + step
  if to < 1 then
    ns.Pad:Hold(nil)
    if v.ScrollTo then v:ScrollTo(0) end -- back to the text
  else
    ns.Pad:Hold(list[math.min(to, #list)])
  end
  return true
end

-- a pad button on the quest window; true: done here (Blizzard's doesn't run)
function M:PadButton(button)
  local page = self:QuestPage()
  if page == "detail" then return self:PadWalk(button) end
  if page ~= "reward" then return false end
  local cur = ns.Pad:Current()
  if button == "PAD1" and isChoice(cur) then
    ns:SafeCall("Quests:padChoose", cur.data.onClick, cur)
    -- the card says what's next now
    C_Timer.After(0, function() if cur:IsVisible() then ns:SafeCall("Quests:tileTip", M.ShowTileTip, M, cur) end end)
    return true
  end
  if button ~= "PAD1" and button ~= "PAD3" then return false end
  if not self:RewardReady() then
    nudge("Choose a reward first: A on a reward")
  elseif button == "PAD3" then
    ns:SafeCall("Quests:complete", self.Complete, self)
  end
  return true -- A too: Blizzard's own would complete
end

-- the hint bar's labels (ns.Pad:Dress)
function M:PadHints(cur)
  local page = self:QuestPage()
  if page == "detail" then
    local v = self.questView
    return { PAD1 = ACCEPT or "Accept", PADDDOWN = v and v.tileN > 0 and "Rewards" or nil }
  end
  if page == "progress" then return { PAD1 = CONTINUE or "Continue" } end
  if page ~= "reward" then return { PAD1 = "Select" } end
  local ready = self:RewardReady()
  local h = {}
  if isChoice(cur) then
    h.PAD1 = cur.data.selected and "Chosen" or "Choose reward"
  else
    h.PAD1 = not ready and "Choose a reward" -- false: no A in the bar, X completes
  end
  if ready then h.PAD3 = "Complete quest" end
  return h
end

-- the line at the bottom of a reward's card (ns.Pad:PromptFor)
function M:PadPrompt(t)
  local page = self:QuestPage()
  if page == "detail" then return { { "PAD1", ACCEPT or "Accept" } } end -- A accepts from anywhere on it
  if page ~= "reward" then return nil end
  local list = {}
  if isChoice(t) then list[#list + 1] = { "PAD1", t.data.selected and "Chosen" or "Choose this reward" } end
  if self:RewardReady() then list[#list + 1] = { "PAD3", "Complete quest" } end
  return #list > 0 and list or nil
end

--------------------------------------------------------------------------
-- The page
--------------------------------------------------------------------------

-- the pad marker shows the focus: no shade under it
function View:Shade(btn) btn.hl:Hide() end

local function focusable(v, btn)
  btn.padShape, btn.padClip = "row", v.sf -- the pad marker (Core/Pad/Focus.lua) glides over the list
  function btn:SetKitFocus(on) if on then v:ScrollToRegion(self) end end
  return btn
end

local newRow = View.NewRow
function View:NewRow() return focusable(self, newRow(self)) end

local newTile = View.NewTile
function View:NewTile()
  local t = focusable(self, newTile(self))
  t.padPrompt = function(tile) return M:PadPrompt(tile) end -- the card's pad line (ns.Pad:PromptFor)
  return t
end

-- our new rows join Blizzard's navigation, the first one focused (after this frame:
-- Blizzard focuses the window on its own show)
local finish = View.Finish
function View:Finish(newPage)
  finish(self, newPage)
  if self.fixed then return end -- the map's quest page is walked by its own module
  local host = self.host
  C_Timer.After(0, function()
    ns.Pad:Refresh(host)
    ns.Pad:FocusFirst(host)
  end)
  C_Timer.After(0.15, function() ns.Pad:FocusFirst(host) end)
end

local tipOwner = M.TipOwner
function M:TipOwner(t)
  if not ns.Pad:AnchorTooltip(GameTooltip, t) then tipOwner(self, t) end
end

--------------------------------------------------------------------------
-- The windows
--------------------------------------------------------------------------

function M:ShowFooter()
  self.acceptBtn:Hide()
  self.completeBtn:Hide()
end

-- A Blizzard frame its gamepad code checks with IsVisible() stays shown, unseen (alpha 0,
-- mouse off, out of its navigation). Blizzard's A on the turn-in check presses Continue
-- only while QuestProgressScrollFrame is visible; hidden, A clicked our focused row.
function M:HideProgress()
  local f = _G.QuestProgressScrollFrame
  if not f then return end
  ns.Pad:Quiet(f)
  f:EnableMouse(false)
  if f.ScrollBar and f.ScrollBar.EnableMouse then f.ScrollBar:EnableMouse(false) end
  for i = 1, (MAX_REQUIRED_ITEMS or 6) do
    local b = _G["QuestProgressItem" .. i]
    if b and b.EnableMouse then b:EnableMouse(false) end
  end
  ns.Pad:Ignore(f)
end

-- Blizzard's gamepad UI reads QuestInfoFrame.itemChoice in its footer's conditions (secure,
-- inside its binding stack): written from here it taints that stack and gamepad targeting
-- is refused. Straight in.
function M:HandIn(choice) GetQuestReward(choice) end

local questWindow = M.BuildQuestWindow
function M:BuildQuestWindow()
  local done = questWindow(self)
  local q = _G.QuestFrame
  if not done then return done end
  if q.skinFooterLine then q.skinFooterLine:Hide() end
  local function key(k) return function() self:PadButton(k) end end
  ns.Pad:Attach(q, {
    drive = "blizzard",
    footerName = "QuestFrameFooter",
    hints = function(cur) return self:PadHints(cur) end,
    keys = function()
      local page = self:QuestPage()
      if page == "detail" then return { PADDDOWN = key("PADDDOWN"), PADDUP = key("PADDUP") } end
      if page == "reward" then return { PAD1 = key("PAD1"), PAD3 = key("PAD3") } end
      return {}
    end,
  })
  q:HookScript("OnHide", function() ns.Pad:Hold(nil) end)
  return done
end

-- another page: the D-pad's own focus (the quest text's rewards) starts again
local renderQuest = M.RenderQuest
function M:RenderQuest(newPage)
  if newPage then ns.Pad:Hold(nil) end
  renderQuest(self, newPage)
end

local gossipWindow = M.BuildGossipWindow
function M:BuildGossipWindow()
  local done = gossipWindow(self)
  local g = _G.GossipFrame
  if not done then return done end
  if g.skinFooterLine then g.skinFooterLine:Hide() end
  ns.Pad:Attach(g, { drive = "blizzard", footerName = "GossipFrameFooter" })
  return done
end
