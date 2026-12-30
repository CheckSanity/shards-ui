local ns = Shards -- the core's namespace (this file is part of a load-on-demand pack)

-- Group Mode — docs/GROUP_FRAMES.md 2.4.
-- When you join or leave a group, or enter or leave a dungeon / raid, other
-- parts of the screen adjust. It never rewrites their saved settings: each
-- change is a temporary override the other module reads (Chat:Pinned,
-- QuestTracker:Folded) or something put back when the situation ends (the
-- enemy-plates game setting). By default only the chat tab changes: how a panel
-- shows is its own setting, and nothing here goes against it unless you ask. A module that is off or
-- not loaded is simply skipped.
--
-- Driven by ns.Context (GROUP_CONTEXT_CHANGED): group = solo | party | raid,
-- instance = world | dungeon | raid | pvp.

local M = ns:NewModule("GroupMode", {
  settings = {
    { section = "Chat", pad = "follow", desc = "Needs the Shards chat (Social pack) for the fading; the tab switch works with any chat." },
    { key = "chatTab", type = "toggle", label = "Switch to the Group tab", default = true,
      desc = "Joining a party or raid brings the Group chat tab to the front; leaving goes back to the first tab." },
    { key = "chatShown", type = "choice", label = "Chat in a group", default = "asset",
      desc = "Always shown: the chat stays at full strength while you're grouped, even if it fades solo. Fades: it turns faint when you're not using it. As set: your own Always shown setting. Back to your setting when you leave.",
      options = { { "shown", "Always shown" }, { "fade", "Fades" }, { "asset", "As set" } } },

    { section = "Quest tracker", pad = "follow" },
    { key = "foldTracker", type = "toggle", label = "Fold in dungeons and raids", default = false,
      desc = "The quest tracker folds to its title inside a dungeon or raid and opens again when you leave (unless you opened it yourself meanwhile)." },

    { section = "Nameplates", pad = "follow" },
    { key = "enemyPlates", type = "toggle", label = "Enemy plates in dungeons and raids", default = false,
      desc = "Turns on the game's enemy nameplates inside a dungeon or raid and puts back what you had when you leave." },
  },
})

local function active(id)
  return ns:IsModuleActive(id) and ns:GetModule(id) or nil
end

--------------------------------------------------------------------------
-- Chat
--------------------------------------------------------------------------

-- the Group tab (made by the Shards chat; any chat window named like it works)
local function groupChatFrame()
  local want = { Group = true, [GROUP or "Group"] = true }
  for i = 1, NUM_CHAT_WINDOWS or 10 do
    local name = GetChatWindowInfo and GetChatWindowInfo(i)
    if name and want[name] then return _G["ChatFrame" .. i] end
  end
end

local function selectChat(frame)
  if frame and FCF_SelectDockFrame then pcall(FCF_SelectDockFrame, frame) end
end

function M:ApplyChat(group, oldGroup)
  local joined, left = oldGroup == "solo" and group ~= "solo", oldGroup ~= "solo" and group == "solo"
  if self.db.chatTab ~= false then
    if joined then selectChat(groupChatFrame()) end
    if left then selectChat(_G.ChatFrame1) end
  end
  local chat = active("Chat")
  if chat then
    local mode = self.db.chatShown or "asset"
    if group ~= "solo" and mode ~= "asset" then
      chat.pinOverride = mode == "shown"
    else
      chat.pinOverride = nil
    end
    ns.Fade:PaintEyes() -- the chat's eye shows what applies now
  end
end

--------------------------------------------------------------------------
-- Quest tracker
--------------------------------------------------------------------------

function M:ApplyTracker(instance)
  local tracker = active("QuestTracker")
  if not tracker or not tracker.db then return end
  local inside = instance == "dungeon" or instance == "raid"
  if self.db.foldTracker ~= true then inside = false end
  if (self.trackerInside or false) == inside then return end -- (opened by its arrow, it stays open)
  self.trackerInside, tracker.foldInside = inside, inside
  ns:SafeCall("GroupMode:tracker", tracker.Refresh, tracker)
end

--------------------------------------------------------------------------
-- Nameplates (a game setting: through SetCVar, so it is restored with the module)
--------------------------------------------------------------------------

function M:ApplyPlates(instance)
  local inside = self.db.enemyPlates and (instance == "dungeon" or instance == "raid")
  local ours = ns.CVars:Owner("nameplateShowEnemies") == self.name
  if inside then
    if self.platesOn then return end
    self.platesOn = true
    -- already ours: a /reload inside, the value now is not the one you had
    if not ours then self.platesBefore = ns.CVars:Get("nameplateShowEnemies") end
    self:SetCVar("nameplateShowEnemies", "1")
  else
    if self.platesBefore then
      self:SetCVar("nameplateShowEnemies", self.platesBefore)
    elseif ours then -- after a /reload inside: what you had is on disk
      ns.CVars:Restore("nameplateShowEnemies")
    end
    self.platesOn, self.platesBefore = nil, nil
  end
end

--------------------------------------------------------------------------
-- Lifecycle
--------------------------------------------------------------------------

function M:Apply(group, instance, oldGroup)
  ns:SafeCall("GroupMode:chat", self.ApplyChat, self, group, oldGroup or group)
  ns:SafeCall("GroupMode:tracker", self.ApplyTracker, self, instance)
  ns:RunAfterCombat(function() ns:SafeCall("GroupMode:plates", self.ApplyPlates, self, instance) end)
end

function M:OnEnable()
  self:RegisterCallback("GROUP_CONTEXT_CHANGED", function(_, _, group, instance, oldGroup)
    self:Apply(group, instance, oldGroup)
  end)
  -- the situation at login (no "joined" moment: the tab stays as it is)
  local group, instance = ns.Context:Read()
  self:Apply(group, instance, group)
end

function M:OnSettingChanged()
  local group, instance = ns.Context:Read()
  self:Apply(group, instance, group)
end
