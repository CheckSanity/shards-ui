local ns = Shards -- the core's namespace (this file is part of a load-on-demand pack)

-- Quests: the quest window and NPC dialogue, and quest automation.
--   windows   our own pages inside Blizzard's quest and gossip windows
--             (QuestWindow.lua): text read from the quest / gossip API in our
--             fonts, rewards with a quality line, a window that fits the page.
--             Each window's look has its own switch (questLook, gossipLook).
--   options   auto accept, auto turn in, skip gossip with one quest; hold the
--             pause key (Shift by default) to do it yourself
--   addons    MultiLanguage's translation panel beside the quest window, in
--             our look (with questLook); ForeverRosettaStone's: Rosetta.lua

local Theme = ns.Theme
local Plain = ns.Compat.Plain

local M = ns:NewModule("Quests", {
  settings = {
    { section = "Automation", pad = "follow", desc = "Hold the pause key while talking to an NPC to do it yourself." },
    { key = "autoAccept", pad = "shared", type = "toggle", label = "Accept new quests", default = false,
      desc = "Open an NPC's quest and it is accepted for you, without pressing Accept." },
    { key = "autoTurnIn", pad = "shared", type = "toggle", label = "Complete finished quests", default = false,
      desc = "Open a finished quest at its NPC and it is completed for you, reward taken. With several rewards to pick from, you pick." },
    { key = "skipGossip", type = "toggle", label = "Skip gossip", default = false,
      desc = "An NPC with just one quest for you (and nothing else to say) opens it straight away." },
    { key = "pauseKey", type = "choice", label = "Pause key", default = "shift",
      desc = "Held down, the automation leaves this NPC to you.",
      options = { { "shift", "Shift" }, { "ctrl", "Ctrl" }, { "alt", "Alt" } } },

    { section = "Look", pad = "follow", desc = "Turning a window's look off takes a reload." },
    { key = "questLook", type = "toggle", label = "Quest window", default = true, reload = true,
      desc = "Quests in the Shards window: the whole text at once in our fonts, rewards with a quality line and your gear verdict, a window that fits the quest. The game's \"Instant quest text\" is on while it is. The translation panels of the MultiLanguage and Forever Rosetta Stone addons follow it." },
    { key = "gossipLook", type = "toggle", label = "NPC dialogue", default = true, reload = true,
      desc = "What NPCs say, their quests and options in the Shards window." },
  },
})

--------------------------------------------------------------------------
-- MultiLanguage (third-party addon): its quest translation panel
--------------------------------------------------------------------------

-- MultiLanguage shows the quest's text in another language in a bordered
-- box (QuestTranslationFrame) to the right of the quest window, 80 px down
-- to clear Blizzard's art. Here: our panel and shadow, the quest window's
-- fonts and padding, top-aligned beside the window with a small gap. Its own
-- logic (what to show, when, measuring) is untouched; we follow its calls.
local ML_PAD, ML_GAP = 14, 8 -- inside the panel; between it and the window

function M:SkinMultiLanguage()
  local f = _G.QuestTranslationFrame
  if not f then return false end -- not built yet: try again on the next ADDON_LOADED
  local heads = { _G.QuestTranslationFramePrimaryHeader, _G.QuestTranslationFrameSecondaryHeader }
  local texts = { _G.QuestTranslationFramePrimaryText, _G.QuestTranslationFrameSecondaryText }

  ns.Kit:Panel(f, "panel") -- replaces its tooltip border with our flat panel and shadow
  -- fonts: Golos (made for Russian) when MultiLanguage translates to
  -- Russian, else the quest window's own (headings / reading font). Set
  -- after each SetText, then the text is set again: a font swapped under
  -- text can leave it blank. It measures the lines after SetText, so it
  -- sees our sizes.
  local function apply(fs, force)
    local ru = _G.MultiLanguageOptions and _G.MultiLanguageOptions.SELECTED_LANGUAGE == "ru"
    local path = ru and Theme.media.fontGolos or Theme:Font(fs.skinMLWeight)
    if not path or (path == fs.skinMLPath and not force) then return false end
    if fs:SetFont(path, fs.skinMLSize, "") == false then return false end
    fs.skinMLPath = path
    fs:SetShadowColor(0, 0, 0, 0.8)
    fs:SetShadowOffset(1, -1)
    return true
  end
  -- it writes the quest title and the section header in capitals; the quest
  -- window doesn't. Its current quest sits in a global (questData) and its
  -- labels in MultiLanguageTranslations: the same words in their own case.
  local function unshout(text)
    if type(text) ~= "string" or text == "" then return text end
    local q = rawget(_G, "questData")
    if type(q) == "table" and type(q.title) == "string" and q.title:upper() == text then return q.title end
    local all = rawget(_G, "MultiLanguageTranslations")
    local lang = _G.MultiLanguageOptions and _G.MultiLanguageOptions.SELECTED_LANGUAGE
    local words = type(all) == "table" and (all[lang] or all.en)
    if type(words) == "table" then
      for _, key in ipairs({ "objectives", "description" }) do
        local w = words[key]
        if type(w) == "string" and w:upper() == text then return w end
      end
    end
    return text
  end

  local function prepare(fs, weight, size, spacing)
    if not fs then return end
    fs.skinMLWeight, fs.skinMLSize = weight, size
    if fs.SetSpacing then fs:SetSpacing(spacing) end
    Theme:Paint(fs, function(s)
      apply(s, true)
      s:SetTextColor(Theme:Color("text"))
    end)
    hooksecurefunc(fs, "SetText", function(s, text)
      if s.skinMLText then return end
      local want = text
      if s.skinMLHeader then want = unshout(text) end
      if (apply(s) or want ~= text) and want then
        s.skinMLText = true
        s:SetText(want)
        s.skinMLText = nil
      end
    end)
  end
  -- the quest window's roles: title as its heading, the section header as
  -- its "Quest Objectives" / "Description", body text for reading
  for _, fs in ipairs(heads) do fs.skinMLHeader = true end
  prepare(heads[1], "semibold", 17, 0)
  prepare(heads[2], "semibold", 12, 0)
  for _, fs in ipairs(texts) do prepare(fs, "reading", 13, 3) end

  -- text: our inset instead of its 10 px (it places each line from the top
  -- left, measured as it goes, so only the offsets move). Its width comes
  -- from the quest text's at load, which can still be 0 then: a sane one.
  local fw = Plain(f:GetWidth())
  if not fw or fw < 200 then
    fw = 340
    f:SetWidth(fw)
  end
  local width = fw - ML_PAD * 2
  local extra = ML_PAD - 10
  for _, fs in ipairs({ heads[1], texts[1], heads[2], texts[2] }) do
    if fs then
      fs:SetWidth(width)
      hooksecurefunc(fs, "SetPoint", function(s, point, a, b, c, d)
        if s.skinPlacing or point ~= "TOPLEFT" then return end
        -- MultiLanguage calls SetPoint("TOPLEFT", x, y)
        local x, y = a, b
        if type(a) ~= "number" then x, y = c, d end
        if type(x) ~= "number" or type(y) ~= "number" then return end
        s.skinPlacing = true
        s:ClearAllPoints()
        s:SetPoint("TOPLEFT", f, "TOPLEFT", x + extra, y - extra)
        s.skinPlacing = nil
      end)
    end
  end
  -- text set while the game is still loading its font comes out blank and
  -- measures wrong (the first hover of a session). A frame later: the same
  -- texts again and its layout redone the way it does it (heights stacked
  -- from the top, its gaps, its padding), through the hooks above.
  local order = { heads[1], texts[1], heads[2], texts[2] }
  local function relayout()
    f.skinRelayQueued = nil
    if not f:IsShown() then return end
    for _, fs in ipairs(order) do
      if not fs then return end
      local s = fs:GetText()
      if type(s) == "string" and s ~= "" then fs:SetText(s) end
    end
    local function h(fs) return Plain(fs:GetHeight()) or 0 end
    local function filled(fs) local s = fs:GetText(); return type(s) == "string" and s ~= "" end
    local textTop = -h(heads[1]) - 15
    local descHeadTop = textTop - h(texts[1]) - 10
    local descTextTop = descHeadTop - h(heads[2]) - 5
    local pad = 10
    if filled(heads[1]) then pad = pad + 10 end
    if filled(texts[1]) then pad = pad + 5 end
    if filled(heads[2]) then pad = pad + 10 end
    if filled(texts[2]) then pad = pad + 5 end
    f.skinRelaying = true
    heads[1]:SetPoint("TOPLEFT", 10, -10)
    texts[1]:SetPoint("TOPLEFT", 10, textTop)
    heads[2]:SetPoint("TOPLEFT", 10, descHeadTop)
    texts[2]:SetPoint("TOPLEFT", 10, descTextTop)
    f:SetHeight(h(heads[1]) + h(texts[1]) + h(heads[2]) + h(texts[2]) + pad)
    f.skinRelaying = nil
  end

  -- it sizes the box to the text plus its own 10 px: add ours on both ends
  -- (its last step, so the redraw above is queued from here)
  hooksecurefunc(f, "SetHeight", function(s, h)
    if s.skinSizing or type(h) ~= "number" then return end
    s.skinSizing = true
    s:SetHeight(h + extra * 2)
    s.skinSizing = nil
    if not s.skinRelaying and not s.skinRelayQueued then
      s.skinRelayQueued = true
      C_Timer.After(0, function() ns:SafeCall("Quests:mlRelayout", relayout) end)
    end
  end)

  -- beside the quest window (or the NPC model, when it shows), top-aligned;
  -- elsewhere (the map's quest details) its own spot stays
  -- (it anchors to the window before parenting to it: check the anchor)
  hooksecurefunc(f, "SetPoint", function(s, _, anchor)
    if s.skinPlacing then return end
    local q = _G.QuestFrame
    if not q or anchor ~= q then return end
    local model = _G.QuestModelScene
    local rel = (model and model:IsShown()) and model or q
    s.skinPlacing = true
    s:ClearAllPoints()
    s:SetPoint("TOPLEFT", rel, "TOPRIGHT", ML_GAP, 0)
    s.skinPlacing = nil
  end)
end

--------------------------------------------------------------------------
-- Automation (hold the pause key to do it yourself)
--------------------------------------------------------------------------

local PAUSE = { shift = IsShiftKeyDown, ctrl = IsControlKeyDown, alt = IsAltKeyDown }
local function paused()
  local held = PAUSE[M.db.pauseKey or "shift"] or IsShiftKeyDown
  return held() and true or false
end

function M:OnQuestDetail()
  if not self.db.autoAccept or paused() then return end
  if QuestGetAutoAccept and QuestGetAutoAccept() then
    if AcknowledgeAutoAcceptQuest then AcknowledgeAutoAcceptQuest() end
  else
    AcceptQuest()
  end
end

function M:OnQuestProgress()
  if not self.db.autoTurnIn or paused() then return end
  if IsQuestCompletable() then CompleteQuest() end
end

function M:OnQuestComplete()
  if not self.db.autoTurnIn or paused() then return end
  local choices = GetNumQuestChoices() or 0
  if choices <= 1 then GetQuestReward(choices) end -- a choice to make: you make it
end

function M:OnGossip()
  if not self.db.skipGossip or paused() or not C_GossipInfo then return end
  local options = C_GossipInfo.GetOptions and C_GossipInfo.GetOptions() or {}
  local available = C_GossipInfo.GetAvailableQuests and C_GossipInfo.GetAvailableQuests() or {}
  local active = C_GossipInfo.GetActiveQuests and C_GossipInfo.GetActiveQuests() or {}
  if #options > 0 then return end
  if #available == 1 and #active == 0 then
    C_GossipInfo.SelectAvailableQuest(available[1].questID)
  elseif #active == 1 and #available == 0 and active[1].isComplete then
    C_GossipInfo.SelectActiveQuest(active[1].questID)
  end
end

function M:OnGreeting()
  if not self.db.skipGossip or paused() then return end
  local available = GetNumAvailableQuests and GetNumAvailableQuests() or 0
  local active = GetNumActiveQuests and GetNumActiveQuests() or 0
  if available == 1 and active == 0 then
    SelectAvailableQuest(1)
  elseif active == 1 and available == 0 then
    local _, complete = GetActiveTitle(1)
    if complete then SelectActiveQuest(1) end
  end
end

--------------------------------------------------------------------------
-- Enable
--------------------------------------------------------------------------

function M:OnEnable()
  local questLook = self.db.questLook ~= false
  ns.Skin:Register("quest", "Quest window", function() return self:BuildQuestWindow() end, nil,
    function() return self.db.questLook ~= false end)
  ns.Skin:Register("gossip", "NPC dialogue (gossip)", function() return self:BuildGossipWindow() end, nil,
    function() return self.db.gossipLook ~= false end)
  -- only when the MultiLanguage addon is installed and loaded
  ns.Skin:Register("multilanguage", "MultiLanguage quest translations", function() return self:SkinMultiLanguage() end,
    "MultiLanguage", function() return self.db.questLook ~= false end)
  -- the same for ForeverRosettaStone (Rosetta.lua)
  ns.Skin:Register("rosetta", "Forever Rosetta Stone translations", function() return self:SkinRosetta() end,
    "ForeverRosettaStone", function() return self.db.questLook ~= false end)
  -- our page shows the whole text at once: Blizzard's hidden page doesn't
  -- type it in (and scratch the quill sound) for seconds behind it
  if questLook then self:SetCVar("instantQuestText", "1") end
  if not self.themeHooked then
    self.themeHooked = true -- once a session: it checks the module is on
    Theme:OnChange(function() if M:IsEnabled() then ns:SafeCall("Quests:theme", M.RenderAll, M) end end)
  end

  local ev = CreateFrame("Frame")
  for _, e in ipairs({ "QUEST_DETAIL", "QUEST_PROGRESS", "QUEST_COMPLETE", "GOSSIP_SHOW", "QUEST_GREETING",
    "QUEST_ACCEPT_CONFIRM", "QUEST_ITEM_UPDATE", "GET_ITEM_INFO_RECEIVED", "QUEST_LOG_UPDATE",
    "LEARNED_SPELL_IN_SKILL_LINE", "BAG_UPDATE_DELAYED" }) do
    pcall(ev.RegisterEvent, ev, e)
  end
  ev:SetScript("OnEvent", function(_, event)
    if event == "QUEST_DETAIL" then ns:SafeCall("Quests:accept", self.OnQuestDetail, self)
    elseif event == "QUEST_PROGRESS" then ns:SafeCall("Quests:progress", self.OnQuestProgress, self)
    elseif event == "QUEST_COMPLETE" then ns:SafeCall("Quests:complete", self.OnQuestComplete, self)
    elseif event == "GOSSIP_SHOW" then ns:SafeCall("Quests:gossip", self.OnGossip, self)
    elseif event == "QUEST_GREETING" then ns:SafeCall("Quests:greeting", self.OnGreeting, self)
    elseif event == "QUEST_ACCEPT_CONFIRM" then
      if self.db.autoAccept and not paused() and ConfirmAcceptQuest then ConfirmAcceptQuest() end
    elseif self.questView then
      -- item names and icons arriving, bags or the quest log changing: the
      -- open quest page again (next frame, once)
      self:QueueQuestRender()
    end
  end)
end
