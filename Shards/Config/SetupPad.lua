local addonName, ns = ...

-- The onboarding with a gamepad (docs/ONBOARDING.md): its own steps and keys over Setup.lua.
-- A picks or changes, Y goes on, X skips the rest, B goes back; no footer, the hint bar
-- shows the keys. Loaded before the input is known, so nothing here runs until
-- ns.Pad:Adapt() calls AdaptSetup (Core/Pad/Adapt.lua).

function ns.Pad:AdaptSetup()
  local Setup, Settings = ns.Setup, ns.Settings
  Setup.input = "pad"

  ------------------------------------------------------------------------
  -- Steps
  ------------------------------------------------------------------------

  -- only what the pad's settings window has too
  function Setup:Allows(row, section) return ns.PadProfile:Shown(row, section) end

  local steps = {}
  for _, step in ipairs(Setup.STEPS) do steps[step.key] = step end

  steps.screen.desc = "Another size reloads the UI and comes back here."
  steps.screen.build = function(f) return Setup.Rows(f, 0, { { "General", "padSize" }, { "General", "uiScale" } }) end
  steps.screen.summary = function()
    local info = ns.Input:SizeInfo(ns.Input:Size())
    return ("%s, %d%%"):format(info and info.label or "", math.floor(ns.Scale:Get() * 100 + 0.5))
  end

  -- no button on the panels with a pad: what they do by themselves is all there is
  steps.meter.desc = "Damage and healing, bottom right. A gamepad has no button to open it: pick what it does by itself."
  Setup.PanelNote.Loot = "You can't open the feed yourself while playing: a gamepad has no button for it. Pick what it does when you loot something."
  Setup.PanelNote.QuestTracker = "A gamepad has no button to fold the list while playing. Pick what it does by itself."

  steps.see.about = "A part that fades turns faint while nothing happens, and comes back at once when something does: a new "
    .. "message, a drop, a fight. Less on the screen, more of the world. We recommend it. Change it any time in the settings."
  -- your buffs come back only under the mouse: not offered here, always shown unless the settings say so
  for i = #Setup.SEE, 1, -1 do if Setup.SEE[i][1] == "Auras" then table.remove(Setup.SEE, i) end end
  steps.done.desc = "All of it is in the settings too: the game menu, Shards UI."

  local CHAT = { { "Chat", "size" }, { "Chat", "fontSize" }, { "Chat", "padKeyboard" }, { "General", "padMarker" } }
  table.insert(Setup.STEPS, #Setup.STEPS - 1, { key = "chat", title = function() return "Chat and focus" end,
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
  local function glyph(key) return ns.Gamepad:GlyphMarkup(key, 18, 12) end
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

  function Setup:CloseSettings()
    if ns.Quick.frame then ns.Quick.frame:Hide() end
  end

  local handheld = ns.Input:Layout() == "handheld"

  -- clear of the hint bar under it, at any UI scale
  function Setup:WindowSize()
    local w, h = UIParent:GetSize()
    return handheld and math.floor(math.min(960, w - 80)) or 660, math.floor(math.min(handheld and 620 or 590, h - 130))
  end

  -- A step taller than the window scrolls, with the focus or the right stick. EDGE: room for
  -- the glow of a card in focus, which the scroll frame would cut.
  local EDGE = 4
  local content = Setup.NewContent
  function Setup:NewContent()
    if not self.scroll then
      local sf = ns.Quick:ScrollArea(self.frame.body)
      sf:SetPoint("TOPLEFT", -EDGE, -(74 - EDGE))
      sf:SetPoint("BOTTOMRIGHT", EDGE, 0)
      self.scroll, self.page = sf, CreateFrame("Frame", nil, sf)
      sf:SetScrollChild(self.page)
    end
    local f = content(self)
    f:SetParent(self.page)
    f:ClearAllPoints()
    f:SetPoint("TOPLEFT", EDGE, -EDGE)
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
        return function() f:Hide() end, "Close"
      end,
      hints = function(cur) return cur and cur.padHints and cur:padHints() or nil end,
      -- B always steps back or closes above: this is a fight taking the window (Core/Pad/Combat.lua)
      -- or the chat, which doesn't bring it back
      close = function(win, why)
        self.paused = why ~= "chat" or nil
        win:Hide()
      end,
    })
  end

  local go = Setup.Go
  function Setup:Go(i)
    self:Resize()
    go(self, i)
    self.page:SetSize(self.content:GetWidth() + EDGE * 2, self.content:GetHeight() + EDGE * 2)
    self.scroll:SetVerticalScroll(0)
    self.scroll:UpdateThumb()
    local f = self.content
    C_Timer.After(0, function() -- once the step has its place on the screen
      if f == self.content then showTop(f, self.scroll:GetHeight()) end
    end)
    self.walk:Reset()
  end
end
