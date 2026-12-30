local ns = Shards -- the core's namespace (this file is part of a load-on-demand pack)

-- The onboarding with a gamepad (docs/ONBOARDING.md): its own steps and keys over Setup.lua.
-- A picks or changes, Y goes on, X skips the rest, B goes back; no footer, the hint bar
-- shows the keys. Nothing here runs until ns.Pad:Adapt() calls AdaptSetup (Core/Adapt.lua).

function ns.Pad:AdaptSetup()
  local Setup, Settings = ns.Setup, ns.Settings
  Setup.input = "pad"
  Setup.RAIL = 0 -- no chapters to click: the width is the page's

  ------------------------------------------------------------------------
  -- Steps
  ------------------------------------------------------------------------

  -- only what the pad's settings window has too
  function Setup:Allows(row, section) return ns.PadProfile:Shown(row, section) end

  local steps = {}
  for _, step in ipairs(Setup.STEPS) do steps[step.key] = step end

  steps.look.desc = "Any skin goes with any fonts, after the reload at the end. Another screen size reloads the UI and comes back here."
  Setup.SIZE = { { "General", "padSize" }, { "General", "uiScale" }, { "UnitFrames", "healthNumbers" } }
  -- a gamepad has nothing to click with
  for i = #Setup.STEPS, 1, -1 do if Setup.STEPS[i].key == "clicks" then table.remove(Setup.STEPS, i) end end
  -- what is said of a mouse is left out
  local MOUSE = { "click", "drag", "hover", "shift", "cursor", "wheel" }
  function Setup:FeatureLines(m)
    local out = {}
    for _, text in ipairs(m.does) do
      local low, mouse = text:lower(), false
      for _, word in ipairs(MOUSE) do if low:find(word, 1, true) then mouse = true end end
      if not mouse then out[#out + 1] = text end
    end
    return #out > 0 and out or { m.label }
  end
  for _, key in ipairs({ "fight", "screen", "windows" }) do steps[key].desc = steps[key].desc:gsub("Point at a line", "Go to a line") end

  -- what the panels do by themselves; the focus button reaches the feed and the quest list (Core/Panels.lua)
  Setup.PanelNote.Meter = "A gamepad has no button to open it."
  Setup.PanelNote.Loot = "With no window open, the focus button opens it."
  Setup.PanelNote.QuestTracker = "With no window open, the focus button goes to it, after the loot feed."

  steps.quiet.about = "Chat, lists, meter and your frame turn faint. They come back at once with news or in a fight."
  -- your buffs come back only under the mouse: not offered here, always shown unless the settings say so
  for i = #Setup.SEE, 1, -1 do if Setup.SEE[i][1] == "Auras" then table.remove(Setup.SEE, i) end end
  steps.done.desc = "All of it is in the settings too: the game menu, Shards UI."

  local CHAT = { { "Chat", "size" }, { "Chat", "fontSize" }, { "Chat", "padKeyboard" }, { "General", "padMarker" } }
  table.insert(Setup.STEPS, #Setup.STEPS - 1, { key = "chat", name = "Chat and focus", deep = true, title = function() return "Chat and focus" end,
    desc = "The chat's size, kept for each screen size, and what marks your place in a window.",
    on = function() return not Setup.Answered(nil, "pad") end,
    build = function(f) return Setup.Rows(f, 0, CHAT) end,
    summary = function()
      local size = Setup.OptionLabel("Chat", "fontSize")
      return size and ("Text size %s"):format(size) or nil
    end })

  -- where things are: the buttons first, then the same places without words about a mouse.
  -- The buttons are Blizzard's (its input legend and its wheel of windows)
  steps.tour.desc = "The numbers are on your screen now. Go to a card and its place lights up."
  local function glyph(key) return ns.Gamepad:GlyphMarkup(key, 22, 12) end
  local function wheel() return glyph(GetBindingKey("OPENRADIAL") or "PADFORWARD") end
  local LB_RB = function() return glyph("PADLSHOULDER") .. " + " .. glyph("PADRSHOULDER") end
  local places = {
    { key = "wheel", title = "Every window", text = function()
      return wheel() .. " opens the wheel: character, bags, spellbook, talents, quests, chat and the game menu."
    end },
    { key = "shortcuts", title = "Shortcuts", text = function()
      return ("Hold %s, then %s bags, %s chat, %s quests, %s buffs."):format(LB_RB(), glyph("PAD2"), glyph("PADDDOWN"),
        glyph("PADDUP"), glyph("PAD4"))
    end },
    { key = "targets", title = "Targets", text = function()
      local friend, enemy = "PADLSHOULDER", "PADRSHOULDER"
      if ns.CVars:GetBool("GamepadSwapTargetModifiers") then friend, enemy = enemy, friend end
      return ("Hold %s for your group, %s for enemies."):format(glyph(friend), glyph(enemy))
    end },
    { key = "windows", title = "In a window", text = function()
      return ("%s closes it. With several open, %s and %s go from one to the next."):format(glyph("PAD2"),
        glyph("PADLTRIGGER"), glyph("PADRTRIGGER"))
    end },
    { key = "settings", title = "Shards settings", text = function()
      return wheel() .. (ns:IsModuleActive("Skins") and " then the game menu, Shards UI. Or type /shards." or " opens the chat too: type /shards.")
    end },
  }
  local PAD_TEXT = {
    strip = "Where you are, the time and your experience.",
    minimap = "With your tracking, mail and the time on its edges.",
    quests = "Your quests and what is left to do.",
    chat = function() return ("%s and %s to write."):format(LB_RB(), glyph("PADDDOWN")) end,
    loot = "What you and your group picked up.",
    meter = "Damage and healing in a fight.",
    buffs = function() return ("%s and %s to go through them."):format(LB_RB(), glyph("PAD4")) end,
  }
  for _, p in ipairs(ns.Tour.PLACES) do
    if PAD_TEXT[p.key] then places[#places + 1] = setmetatable({ text = PAD_TEXT[p.key] }, { __index = p }) end
  end
  ns.Tour.PLACES = places

  -- nothing to paste with
  local modes = Setup.WhoModes
  function Setup:WhoModes()
    local out = {}
    for _, m in ipairs(modes(self)) do if m[1] ~= "paste" then out[#out + 1] = m end end
    return out
  end

  -- of a group frames setup the pad has one row: where the party stands. The rest are
  -- Desktop's values.
  function Setup:GroupText(g, key)
    return g:SetupValue(key, "partyLayout") == "row" and "Party in a row above your bars." or "Party in a column on the left."
  end
  function Setup:ApplyGroup(g, key)
    local layout = g:SetupValue(key, "partyLayout")
    for _, it in ipairs(Settings:Rows(g.settings)) do
      if it.row.key == "partyLayout" and Settings:Get(g, it.row) ~= layout then Settings:Set(g, it.row, layout) end
    end
  end

  ------------------------------------------------------------------------
  -- The window
  ------------------------------------------------------------------------

  function Setup:CloseOthers() ns.Pad:CloseAll() end

  local handheld = ns.Input:Layout() == "handheld"

  -- clear of the hint bar under it, at any UI scale
  function Setup:WindowSize()
    local w, h = UIParent:GetSize()
    return handheld and math.floor(math.min(960, w - 80)) or 660, math.floor(math.min(handheld and 620 or 590, h - 130))
  end

  -- (a step taller than the window scrolls with the focus or the right stick)
  local EDGE = Setup.EDGE
  local content = Setup.NewContent
  function Setup:NewContent()
    local f = content(self)
    f.padWalk = true -- the rows of its pages are stops for the pad (Config/Page.lua)
    f.stacked = handheld
    return f
  end

  -- what stands over a step's first stops (a text, a picture) scrolls into view with them
  local function showTop(f, view)
    local top = f:GetTop()
    local highest
    for _, w in ipairs(f.stops) do
      local t = w:GetTop()
      if t and (not highest or t > highest) then highest = t end
    end
    if not (top and highest) then return end
    for _, w in ipairs(f.stops) do
      if (w:GetTop() or 0) > highest - 4 then
        w.padMargin = math.max(26, math.min(top - highest + EDGE, view - w:GetHeight() - 26))
      end
    end
  end

  local create = Setup.Create
  function Setup:Create()
    create(self)
    local f = self.frame
    f.footer:Hide()
    f:ClearAllPoints()
    f:SetPoint("CENTER", 0, 18)
    f.body:SetPoint("BOTTOMRIGHT", -16, 14)
    local function stops() return self.content and self.content.stops or {} end
    self.walk = ns.Pad:Attach(f, {
      drive = "ours",
      ui = f.body,
      own = true,
      items = stops,
      first = function()
        for _, w in ipairs(stops()) do if w.on then return w end end -- the card that is picked
        return stops()[1]
      end,
      actions = function()
        local out = { PAD4 = { self:NextLabel(), function() self:Next() end } }
        if self:CanSkip() then out.PAD3 = { "Skip the rest", function() self:Skip() end } end
        return out
      end,
      back = function()
        if self.at > 1 then return function() self:Go(self.at - 1) end, "Back" end
        return function() self:AskClose() end, "Close"
      end,
      hints = function(cur) return cur and cur.padHints and cur:padHints() or nil end,
      -- B always steps back or closes above: this is a fight taking the window (Core/Combat.lua)
      -- or the chat, which doesn't bring it back
      close = function(win, why)
        if why == "chat" then return self:Close() end
        self.paused = true
        win:Hide()
      end,
    })
  end

  -- the focus stays on its place in the step
  local relayout = Setup.Relayout
  function Setup:Relayout()
    local at
    for i, w in ipairs(self.content.stops) do if w == self.walk.at then at = i end end
    relayout(self)
    self.walk:Reset()
    local f = self.content
    C_Timer.After(0, function()
      if f ~= self.content then return end
      showTop(f, self.scroll:GetHeight())
      self.walk:Focus(f.stops[at or 1])
    end)
  end

  local go = Setup.Go
  function Setup:Go(i)
    self:Resize()
    go(self, i)
    local f = self.content
    C_Timer.After(0, function() -- once the step has its place on the screen
      if f == self.content then showTop(f, self.scroll:GetHeight()) end
    end)
    self.walk:Reset()
  end
end
