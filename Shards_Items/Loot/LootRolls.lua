local ns = Shards -- the core's namespace (this file is part of a load-on-demand pack)

-- Loot rolls, in place of Blizzard's roll frames: waiting for your choice,
-- a stack of cards in the middle of the screen (item, binding and level, a
-- countdown line, Need / Greed / Pass). In the feed every roll is one row
-- from the moment it starts, at its place in time: it changes state in place
-- (waiting with its buttons, your choice, the numbers, who won), and its
-- chevron opens everyone's choice and number under it. The item the winner
-- loots is that same row, not a new one. The feed's tabs only filter it.

local M = ns:GetModule("Loot")
local Theme = ns.Theme
local Plain = ns.Compat.Plain

local MEDIA = [[Interface\AddOns\Shards\Media\Textures\]]
local KEEP_DONE = 6        -- seconds a finished roll stays "going" (late messages, the corpse window)
local LINK_WINDOW = 60     -- seconds after a result a drop of that item is the roll's own
local MAX_LINES = 10       -- lines of an opened roll row (the last says "+N more")

M.rollOrder = {}           -- rolls going now, in arrival order (the middle stack)

local CHOICE_LABEL = {
  need = NEED or "Need", greed = GREED or "Greed", pass = PASS or "Pass",
  disenchant = ROLL_DISENCHANT or "Disenchant",
}

--------------------------------------------------------------------------
-- State
--------------------------------------------------------------------------

function M:RollWaiting()
  for _, roll in ipairs(self.rollOrder) do
    if not roll.done and not roll.myChoice then return true end
  end
  return false
end

function M:OnRollStart(rollID, rollTime)
  rollID = Plain(rollID)
  if not rollID or self.rolls[rollID] then return end
  local texture, name, count, quality, bop, canNeed, canGreed, canDE = GetLootRollItemInfo(rollID)
  if not texture and not name then return end -- gone already
  local roll = {
    id = rollID, link = GetLootRollItemLink(rollID), texture = texture, name = name,
    count = count, quality = quality, bop = bop, canNeed = canNeed, canGreed = canGreed, canDE = canDE,
    start = GetTime(), duration = (Plain(rollTime) or 60000) / 1000, choices = {}, list = {},
  }
  self:TrackRoll(roll)
  self:Touch()
  self:Render()
end

-- a new roll: by id, in the middle stack (rollOrder) and one row in the feed
-- from its start (M:AddRollRow, Loot.lua)
function M:TrackRoll(roll)
  self.rolls[roll.id] = roll
  table.insert(self.rollOrder, roll)
  self:AddRollRow(roll)
end

-- drop a roll everywhere (a test roll that ends without a result)
function M:ForgetRoll(roll)
  for i, r in ipairs(self.rollOrder) do
    if r == roll then table.remove(self.rollOrder, i) break end
  end
  for i, d in ipairs(self.feed) do
    if d.roll == roll then table.remove(self.feed, i) break end
  end
  if self.rolls[roll.id] == roll then self.rolls[roll.id] = nil end
end

-- the feed's roll rows, oldest first: fn(roll, row) until it returns true
local function eachRollRow(self, fn)
  for i = #self.feed, 1, -1 do
    local d = self.feed[i]
    if d.roll and fn(d.roll, d) then return d end
  end
end

-- after /reload (or the pack loading mid-roll) no START_LOOT_ROLL comes for
-- rolls already open: ask the game for them, with the time they have left
function M:RestoreRolls()
  if not GetActiveLootRollIDs then return end
  local ok, ids = pcall(GetActiveLootRollIDs)
  if not ok or type(ids) ~= "table" then return end
  for _, id in ipairs(ids) do
    id = Plain(id)
    if id and not self.rolls[id] then
      local left = GetLootRollTimeLeft and Plain(GetLootRollTimeLeft(id))
      self:OnRollStart(id, left and left > 0 and left or nil)
    end
  end
end

-- a finished roll stops being "going" a moment later (its feed row stays)
local function archive(self, roll)
  for i, r in ipairs(self.rollOrder) do
    if r == roll then table.remove(self.rollOrder, i) break end
  end
  if self.rolls[roll.id] == roll then self.rolls[roll.id] = nil end
  self:Render()
end

-- the game ends a roll (CANCEL_LOOT_ROLL) before its "won" message often
-- arrives: a finished roll still takes the result and redraws
function M:FinishRoll(roll)
  if roll.removing then
    self:Touch()
    self:Render()
    return
  end
  roll.done = true
  roll.removing = true
  roll.finishedAt = GetTime()
  C_Timer.After(KEEP_DONE, function() archive(self, roll) end)
  self:Touch()
  self:Render()
end

-- a drop that came from a roll (the same item, its result under a minute
-- ago, not taken yet): that roll's feed row, which becomes the drop
function M:RollRowFor(link)
  local id = link and link:match("item:(%d+)")
  if not id then return nil end
  local now = GetTime()
  return eachRollRow(self, function(roll, d)
    return roll.done and not d.looted and roll.link and roll.link:match("item:(%d+)") == id
      and now - (roll.finishedAt or 0) < LINK_WINDOW
  end)
end

function M:OnRollCancel(rollID)
  local roll = self.rolls[Plain(rollID)]
  if roll then self:FinishRoll(roll) end
end

-- the roll this message is about: the same item, oldest still open first
-- (finished rolls in the feed too, for 30 s: a late result still lands on
-- its own roll, never on the next one)
local function findRoll(self, link)
  local id = link:match("item:(%d+)")
  local function open(roll)
    return roll.link and roll.link:match("item:(%d+)") == id and not roll.winner and not roll.allPassed
  end
  for _, roll in ipairs(self.rollOrder) do
    if open(roll) then return roll end
  end
  local d = eachRollRow(self, function(roll)
    return open(roll) and GetTime() - (roll.finishedAt or 0) < 30
  end)
  return d and d.roll
end

function M:RollMessage(e, link, who, mine)
  local roll = findRoll(self, link)
  if not roll then return end
  local key = mine and ns.Compat.PlayerChatName() or (who and Ambiguate and Ambiguate(who, "short")) or who
  if not key then
    if e.kind == "allpassed" then
      roll.allPassed = true
      self:FinishRoll(roll)
    end
    return
  end
  local entry = roll.choices[key]
  if not entry then
    entry = { who = key, mine = mine }
    roll.choices[key] = entry
    table.insert(roll.list, entry)
  end
  if e.kind == "chose" then
    entry.choice = e.choice
    if mine then roll.myChoice = e.choice end
  elseif e.kind == "rolled" then
    entry.choice = e.choice
    entry.roll = tonumber(e.roll)
  elseif e.kind == "won" then
    roll.winner = key
    entry.won = true
    self:FinishRoll(roll)
    return
  end
  self:Touch()
  self:Render()
end

--------------------------------------------------------------------------
-- Choosing: Need asks for a second click (3 s), Greed and Pass don't
--------------------------------------------------------------------------

local ROLL_TYPE = { need = 1, greed = 2, pass = 0 }
local ROLL_ICON = { need = "roll-need", greed = "roll-greed", pass = "roll-pass" }
local ROLL_TINT = { need = "warning", greed = "ctDamage", pass = "textSecondary" }

local function iconTag(choice, size)
  return "|T" .. MEDIA .. "Chat\\" .. ROLL_ICON[choice] .. ":" .. (size or 12) .. ":" .. (size or 12) .. "|t"
end

-- your choice, from anywhere: our buttons (the middle card or the feed row),
-- the BoP confirm, a macro, another addon. One roll object is both the middle
-- card and the feed row, so marking it here updates both: the card leaves the
-- middle and the row shows your choice (a collapsed feed stays collapsed)
local CHOICE_BY_TYPE = { [0] = "pass", [1] = "need", [2] = "greed", [3] = "disenchant" }

function M:MarkChoice(roll, choice)
  if not roll or roll.done or roll.myChoice or not choice then return end
  roll.myChoice = choice
  self:Touch()
  self:Render()
end

-- the game's RollOnLoot, whoever calls it (post-hook: the call is untouched)
function M:HookRollChoice()
  if self.rollHooked or not RollOnLoot then return end
  self.rollHooked = true
  local function mark(id, rollType)
    ns:SafeCall("Loot:choice", function()
      local roll = self.rolls[Plain(id)]
      if not roll or roll.confirming == Plain(id) then return end -- the BoP popup decides
      self:MarkChoice(roll, CHOICE_BY_TYPE[Plain(rollType)])
    end)
  end
  hooksecurefunc("RollOnLoot", mark)
  -- bind on pickup: RollOnLoot only asks (CONFIRM_LOOT_ROLL); the choice
  -- counts once you confirm in the game's popup. Cancelled, the roll still waits
  if ConfirmLootRoll then
    hooksecurefunc("ConfirmLootRoll", function(id, rollType)
      local roll = self.rolls[Plain(id)]
      if roll then roll.confirming = nil end
      mark(id, rollType)
    end)
  end
end

-- the game asks to confirm a BoP roll: the card goes back to waiting (our
-- hook may have marked it a moment before)
function M:OnRollConfirm(id)
  local roll = self.rolls[Plain(id)]
  if not roll or roll.done then return end
  roll.confirming = Plain(id)
  roll.myChoice = nil
  self:Render()
end

function M:Choose(roll, choice)
  if not roll or roll.done or roll.myChoice then return end
  if roll.test then
    self:MarkChoice(roll, choice) -- a sample roll: nothing goes to the game
  else
    RollOnLoot(roll.id, ROLL_TYPE[choice]) -- the hook marks it (or the BoP popup waits)
  end
end

-- three icon buttons, right to left: Pass, Greed, Need. Returns them by
-- choice and the leftmost one (for anchoring text before them).
local function rollButtons(self, parent, getRoll)
  local set, prev = {}, nil
  for _, choice in ipairs({ "pass", "greed", "need" }) do
    local b = CreateFrame("Button", nil, parent)
    b:SetSize(26, 24)
    b.bg = b:CreateTexture(nil, "BACKGROUND")
    b.bg:SetAllPoints()
    b.icon = b:CreateTexture(nil, "ARTWORK")
    b.icon:SetTexture(MEDIA .. "Chat\\" .. ROLL_ICON[choice])
    b.icon:SetSize(16, 16)
    b.icon:SetPoint("CENTER")
    b.icon:SetVertexColor(Theme:Color(ROLL_TINT[choice]))
    -- "suggested": a 2 px sand line along the bottom
    b.suggest = b:CreateTexture(nil, "OVERLAY")
    b.suggest:SetHeight(2)
    b.suggest:SetPoint("BOTTOMLEFT", 3, 0)
    b.suggest:SetPoint("BOTTOMRIGHT", -3, 0)
    b.suggest:SetColorTexture(Theme:Color("primary"))
    b.suggest:Hide()
    if prev then b:SetPoint("RIGHT", prev, "LEFT", -4, 0) else b:SetPoint("RIGHT", parent, "RIGHT", -8, 0) end
    local function paint(hover)
      if b.armed then
        local r, g, bl = Theme:Color("warning")
        b.bg:SetColorTexture(r, g, bl, 0.35)
      else
        b.bg:SetColorTexture(Theme:Color(hover and "raisedHover" or "raised"))
      end
    end
    local function disarm()
      b.armed = nil
      paint(b:IsMouseOver())
    end
    b:SetScript("OnClick", function()
      local roll = getRoll()
      if not roll or roll.done or roll.myChoice then return end
      if choice == "need" and not b.armed and self.db.needConfirm ~= false then
        b.armed = true
        paint(true)
        ns.Hint:Show(b, "Click again to roll Need", "Need is for gear you will use")
        C_Timer.After(3, function() if b.armed then disarm() end end)
        return
      end
      disarm()
      ns.Hint:Hide(b)
      self:Choose(roll, choice)
    end)
    b:SetScript("OnEnter", function()
      paint(true)
      ns.Hint:Show(b, b.armed and "Click again to roll Need" or CHOICE_LABEL[choice],
        choice == "need" and not b.armed and self.db.needConfirm ~= false and "Asks once more before rolling" or nil)
    end)
    b:SetScript("OnLeave", function() paint(false); ns.Hint:Hide(b) end)
    paint(false)
    b.choice = choice
    set[choice] = b
    prev = b
  end
  return set, prev
end

local function allow(buttons, roll)
  local ok = { pass = true, need = roll.canNeed, greed = roll.canGreed }
  for choice, b in pairs(buttons) do
    b:SetEnabled(ok[choice] and true or false)
    b:SetAlpha(ok[choice] and 1 or 0.3)
  end
end

--------------------------------------------------------------------------
-- Cards: rolls waiting for you are a stack in the middle of the screen,
-- like the game's roll frames, one panel each, in arrival order; once you
-- choose it leaves the middle. The same card, flat, is the roll's row in the
-- feed from its start: your choice and the best roll so far, a chevron for
-- everyone's rolls, then the result. The stack moves with Edit Mode ("Loot rolls").
--------------------------------------------------------------------------

local W = 360          -- card width
local ROW = 50         -- a card's main row
local GAP = 6
local MAX_SHOWN = 5    -- more than this: "+N more rolls" under the stack
local WIN_ROW = 38     -- a roll row in the feed: as tall as an item row

local POINTS = {
  desktop = { "TOP", "CENTER", 0, -40 },   -- just under the middle
  handheld = { "TOP", "CENTER", 200, 170 }, -- right of your character, over the target frame
}

local function classColored(name)
  local _, class = UnitClass(name)
  local col = class and RAID_CLASS_COLORS and RAID_CLASS_COLORS[class]
  if col then return string.format("|cff%02x%02x%02x%s|r", col.r * 255, col.g * 255, col.b * 255, name) end
  return name
end

-- the line under the item's name
local function summary(roll)
  if roll.done then
    if roll.winner then
      return ns.Compat.IsPlayerName(roll.winner) and "|cffe8b04aYou won|r"
        or (classColored(roll.winner) .. " |cffe8b04awon|r")
    end
    -- no winner yet: everyone passed only when the game says so or nobody
    -- chose Need / Greed; otherwise its "won" message is still on the way
    local wanted = false
    for _, e in ipairs(roll.list) do
      if e.choice and e.choice ~= "pass" then wanted = true break end
    end
    if roll.allPassed or not wanted then return "|cff8a8a8aEveryone passed|r" end
    return "|cff8a8a8aWaiting for the result|r"
  end
  local bits = {}
  if roll.myChoice then
    table.insert(bits, iconTag(roll.myChoice, 11) .. " You: " .. (CHOICE_LABEL[roll.myChoice] or roll.myChoice))
  elseif roll.bop then
    table.insert(bits, "BoP")
  end
  local best
  for _, e in ipairs(roll.list) do
    if e.roll and (not best or e.roll > best.roll) then best = e end
  end
  if best then
    table.insert(bits, "|cff8a8a8abest " .. best.roll .. "|r " .. classColored(best.who))
  elseif #roll.list > 0 then
    table.insert(bits, "|cff8a8a8a" .. #roll.list .. " chose|r")
  end
  return table.concat(bits, "  |cff8a8a8a·|r  ")
end

-- what the group chose so far, as icons with counts ("[die]1 [coin]2 [x]1 ");
-- shown on a card still waiting for you, next to the countdown
local function tally(roll)
  local n = {}
  for _, e in ipairs(roll.list) do
    if e.choice then n[e.choice] = (n[e.choice] or 0) + 1 end
  end
  local out = ""
  for _, choice in ipairs({ "need", "greed", "pass" }) do
    if n[choice] then out = out .. iconTag(choice, 11) .. n[choice] .. "  " end
  end
  return out
end

local function secondsLeft(roll)
  local left = not roll.test and GetLootRollTimeLeft and Plain(GetLootRollTimeLeft(roll.id))
  if left then return left / 1000 end
  return roll.duration - (GetTime() - roll.start)
end

-- the holder Edit Mode moves; cards hang from its top
function M:CreateRollStack()
  local stack = CreateFrame("Frame", nil, UIParent)
  stack:SetSize(W, ROW)
  stack:SetFrameStrata("HIGH")
  self.rollStack = stack
  local point = POINTS[ns.Input:Layout()] or POINTS.desktop
  ns.Movers:Register(stack, "lootRolls", "Loot rolls", point)
  ns.Movers:SetDisabled("lootRolls", not self.db.rollCards)
  stack.more = Theme:CreateFontString(stack, 11)
  stack.more:SetTextColor(Theme:Color("textMuted"))
  stack.cardFrames = {}
end

-- a card from a pool: floating (the stack in the middle: a panel with a
-- shadow) or in the loot window (a light row on the window's own panel)
function M:Card(pool, parent, i, floating)
  if pool[i] then return pool[i] end
  local c = CreateFrame("Frame", nil, parent)
  c:EnableMouse(true)
  c.bg = c:CreateTexture(nil, "BACKGROUND")
  c.bg:SetAllPoints()
  if floating then
    c:SetWidth(W)
    c.bg:SetColorTexture(M.Background(self))
    Theme:CreateShadow(c, 2)
  else
    -- in the feed: a row like the item rows around it (no panel of its own)
    c.bg:SetColorTexture(0, 0, 0, 0)
  end
  c.floating = floating
  -- the item's quality: a 2 px edge down the left
  c.edge = c:CreateTexture(nil, "BORDER")
  c.edge:SetPoint("TOPLEFT"); c.edge:SetPoint("BOTTOMLEFT")
  c.edge:SetWidth(2)
  c.row = CreateFrame("Frame", nil, c)
  c.row:SetPoint("TOPLEFT")
  c.row:SetPoint("TOPRIGHT")
  c.row:SetHeight(floating and ROW or WIN_ROW)

  local iconSize = floating and 34 or 28
  c.icon = c.row:CreateTexture(nil, "ARTWORK")
  c.icon:SetSize(iconSize, iconSize)
  c.icon:SetPoint("LEFT", 12, 0)
  c.icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
  -- text after the icon: 10 px on a card, 9 in the feed (like the item rows)
  local gap = floating and 10 or 9
  c.indent = 12 + iconSize + gap
  -- in the feed the quality is a line under the icon, like the item rows
  c.qline = c.row:CreateTexture(nil, "OVERLAY")
  c.qline:SetHeight(2)
  c.qline:SetPoint("BOTTOMLEFT", c.icon, "BOTTOMLEFT")
  c.qline:SetPoint("BOTTOMRIGHT", c.icon, "BOTTOMRIGHT")
  c.qline:SetShown(not floating)
  c.edge:SetShown(floating)

  c.buttons, c.leftmost = rollButtons(self, c.row, function() return c.roll end)

  c.toggle = CreateFrame("Button", nil, c.row)
  c.toggle:SetSize(26, 26)
  c.toggle:SetPoint("RIGHT", c.row, "RIGHT", -6, 0)
  c.toggle.icon = c.toggle:CreateTexture(nil, "ARTWORK")
  c.toggle.icon:SetTexture(MEDIA .. "Chat\\chevron")
  c.toggle.icon:SetSize(14, 14)
  c.toggle.icon:SetPoint("CENTER")
  c.toggle.icon:SetVertexColor(Theme:Color("textSecondary"))
  c.toggle:SetScript("OnEnter", function()
    c.toggle.icon:SetVertexColor(Theme:Color("text"))
    ns.Hint:Show(c.toggle, c.roll and c.roll.expanded and "Hide the rolls" or "Show everyone's rolls")
  end)
  c.toggle:SetScript("OnLeave", function()
    c.toggle.icon:SetVertexColor(Theme:Color("textSecondary"))
    ns.Hint:Hide(c.toggle)
  end)
  c.toggle:SetScript("OnClick", function()
    if c.roll then c.roll.expanded = not c.roll.expanded end
    self:Touch()
    self:Render()
  end)

  c.time = Theme:CreateFontString(c.row, 11)
  c.time:SetTextColor(Theme:Color("textMuted"))
  c.time:SetPoint("RIGHT", c.leftmost, "LEFT", -8, 0)
  -- waiting: the group's choices so far and the countdown; click to list
  -- everyone's choice before you make yours
  c.timeHit = CreateFrame("Button", nil, c.row)
  c.timeHit:SetPoint("TOPLEFT", c.time, "TOPLEFT", -4, 4)
  c.timeHit:SetPoint("BOTTOMRIGHT", c.time, "BOTTOMRIGHT", 4, -4)
  c.timeHit:SetScript("OnEnter", function()
    c.time:SetTextColor(Theme:Color("text"))
    ns.Hint:Show(c.timeHit, c.roll and c.roll.expanded and "Hide the choices" or "Show everyone's choices",
      "Need, Greed and Pass so far; the numbers come when the time is up")
  end)
  c.timeHit:SetScript("OnLeave", function()
    c.time:SetTextColor(Theme:Color("textMuted"))
    ns.Hint:Hide(c.timeHit)
  end)
  c.timeHit:SetScript("OnClick", function()
    if c.roll then c.roll.expanded = not c.roll.expanded end
    self:Touch()
    self:Render()
  end)

  c.name = Theme:CreateFontString(c.row, floating and 13 or 12)
  c.name:SetPoint("TOPLEFT", c.icon, "TOPRIGHT", gap, 0)
  c.name:SetJustifyH("LEFT")
  c.name:SetWordWrap(false)
  c.sub = Theme:CreateFontString(c.row, 11)
  c.sub:SetPoint("BOTTOMLEFT", c.icon, "BOTTOMRIGHT", gap, 0)
  c.sub:SetJustifyH("LEFT")
  c.sub:SetWordWrap(false)
  c.sub:SetTextColor(Theme:Color("textSecondary"))

  -- hover the item for its tooltip
  c.hit = CreateFrame("Button", nil, c.row)
  c.hit:SetPoint("TOPLEFT", c.icon, "TOPLEFT")
  c.hit:SetPoint("BOTTOMRIGHT", c.icon, "BOTTOMRIGHT")
  c.hit:SetScript("OnEnter", function() if c.roll and c.roll.link then self:ShowItemTip(c.hit, c.roll.link) end end)
  c.hit:SetScript("OnLeave", function() self:HideItemTip(c.hit) end)

  -- countdown: a thin amber line along the bottom of the main row
  c.bar = CreateFrame("StatusBar", nil, c)
  c.bar:SetStatusBarTexture(Theme.media.statusbar)
  c.bar:SetStatusBarColor(Theme:Color("warning"))
  c.bar:SetMinMaxValues(0, 1)
  c.bar:SetHeight(2)
  c.bar:SetPoint("BOTTOMLEFT", c.row, "BOTTOMLEFT", 2, 0)
  c.bar:SetPoint("BOTTOMRIGHT", c.row, "BOTTOMRIGHT")
  c.bar:SetScript("OnUpdate", function(bar)
    local roll = c.roll
    if not roll or roll.done then return end
    local left = math.max(0, secondsLeft(roll))
    bar:SetValue(math.min(1, left / roll.duration))
    if not roll.myChoice then c.time:SetText((c.tally or "") .. math.ceil(left) .. " s") end
  end)

  c.lines = {}
  for n = 1, MAX_LINES do
    local l = Theme:CreateFontString(c, 11)
    l:SetJustifyH("LEFT")
    local v = Theme:CreateFontString(c, 11)
    v:SetJustifyH("RIGHT")
    c.lines[n] = { left = l, right = v }
  end
  pool[i] = c
  return c
end

-- fills a card for a roll; returns its height
function M:FillCard(c, roll)
  c.roll = roll
  local answered = roll.done or roll.myChoice
  c.icon:SetTexture(roll.texture or 134400)
  local qr, qg, qb = 0.6, 0.6, 0.6
  if roll.quality and C_Item and C_Item.GetItemQualityColor then qr, qg, qb = C_Item.GetItemQualityColor(roll.quality) end
  c.edge:SetColorTexture(qr, qg, qb, 1)
  c.qline:SetColorTexture(qr, qg, qb, 1)
  c.name:SetText(roll.link and roll.link:gsub("|h%[(.-)%]|h", "|h%1|h") or roll.name or "?")
  -- waiting: the verdict first (board "Item comparison"), then the summary
  local verdict = ns.Gear and roll.link and ns.Gear:Evaluate(roll.link)
  local sub = summary(roll)
  if verdict and not answered then sub = ns.Gear:Badge(verdict) .. "  |cff8a8a8a" .. (verdict.reason or "") .. "|r" end
  c.sub:SetText(sub)
  -- the roll it suggests: a sand line under that button (never automatic)
  local suggest = verdict and not answered and ns.Gear:SuggestRoll(roll.link)
  for choice, b in pairs(c.buttons) do
    if b.suggest then b.suggest:SetShown(choice == suggest and b:IsEnabled()) end
  end

  -- right side: the three buttons while waiting, the chevron after
  for _, b in pairs(c.buttons) do b:SetShown(not answered) end
  if not answered then allow(c.buttons, roll) end
  c.time:SetShown(not answered)
  c.timeHit:SetShown(not answered)
  c.tally = not answered and tally(roll) or nil
  if not answered then c.time:SetText((c.tally or "") .. math.max(0, math.ceil(secondsLeft(roll))) .. " s") end
  c.toggle:SetShown(answered and true or false)
  c.toggle.icon:SetRotation(roll.expanded and math.pi or 0)
  local right = answered and c.toggle or c.time
  c.name:SetPoint("RIGHT", right, "LEFT", -6, 0)
  c.sub:SetPoint("RIGHT", right, "LEFT", -6, 0)
  c.bar:SetShown(not roll.done)

  -- opened (before or after you choose): everyone's choice (with its icon)
  -- and number once rolled; the winner lit. More than fit: the last line
  -- says how many more
  local h, n = c.row:GetHeight(), 0
  if roll.expanded then
    h = h + 4
    local total = #roll.list
    local room = total > MAX_LINES and MAX_LINES - 1 or MAX_LINES
    for _, entry in ipairs(roll.list) do
      if n >= room then break end
      n = n + 1
      local l = c.lines[n]
      l.left:ClearAllPoints()
      l.left:SetPoint("TOPLEFT", c, "TOPLEFT", c.indent, -h)
      l.right:ClearAllPoints()
      l.right:SetPoint("TOPRIGHT", c, "TOPRIGHT", -14, -h)
      local text = (entry.choice and (iconTag(entry.choice, 11) .. " ") or "") .. classColored(entry.who)
      if entry.won then text = text .. "  |cffe8b04a" .. (WON or "won") .. "|r" end
      l.left:SetText(text)
      l.right:SetText(entry.roll and tostring(entry.roll) or (entry.choice == "pass" and "—" or ""))
      l.right:SetTextColor(Theme:Color(entry.won and "warning" or "text"))
      l.left:Show(); l.right:Show()
      h = h + 16
    end
    if total > room and n > 0 then
      n = n + 1
      local l = c.lines[n]
      l.left:ClearAllPoints()
      l.left:SetPoint("TOPLEFT", c, "TOPLEFT", c.indent, -h)
      l.left:SetText("|cff8a8a8a+" .. (total - room) .. " more|r")
      l.right:SetText("")
      l.left:Show(); l.right:Show()
      h = h + 16
    end
    if n == 0 then
      n = 1
      local l = c.lines[1]
      l.left:ClearAllPoints()
      l.left:SetPoint("TOPLEFT", c, "TOPLEFT", c.indent, -h)
      l.left:SetText("|cff8a8a8aNo choices yet|r")
      l.right:SetText("")
      l.left:Show(); l.right:Show()
      h = h + 16
    end
    h = h + 6
  end
  for k = n + 1, MAX_LINES do c.lines[k].left:Hide(); c.lines[k].right:Hide() end
  c:SetHeight(h)
  c:SetAlpha((roll.done and c.floating) and 0.7 or 1) -- in the feed a finished roll is plain history
  c:Show()
  return h
end

-- the middle: only the rolls waiting for your choice, in arrival order
function M:LayoutCards()
  local stack = self.rollStack
  if not stack then return end
  local y, shown, total = 0, 0, 0
  if self.db.rollCards then
    for _, roll in ipairs(self.rollOrder) do
      if not roll.done and not roll.myChoice then
        total = total + 1
        if shown < MAX_SHOWN then
          shown = shown + 1
          local c = self:Card(stack.cardFrames, stack, shown, true)
          c:ClearAllPoints()
          c:SetPoint("TOP", stack, "TOP", 0, -y)
          y = y + self:FillCard(c, roll) + GAP
        end
      end
    end
  end
  for i = shown + 1, #stack.cardFrames do stack.cardFrames[i]:Hide() end
  local more = total - shown
  stack.more:ClearAllPoints()
  stack.more:SetPoint("TOP", stack, "TOP", 0, -y - 2)
  stack.more:SetText(more > 0 and ("+" .. more .. " more " .. (more == 1 and "roll" or "rolls")) or "")
  stack.more:SetShown(more > 0)
end

-- rolls you answered that are still going (the Rolls filter's dot)
function M:RollPending()
  for _, roll in ipairs(self.rollOrder) do
    if roll.myChoice and not roll.done then return true end
  end
  return false
end

function M:ApplyRollOpacity()
  for _, c in ipairs(self.rollStack and self.rollStack.cardFrames or {}) do c.bg:SetColorTexture(M.Background(self)) end
end

--------------------------------------------------------------------------
-- Blizzard's roll frames: out of sight and out of the mouse's way while the
-- cards are on. Never Hide() them: a hidden roll frame stops listening for
-- CANCEL_LOOT_ROLL, so Blizzard never frees its slot in GroupLootContainer.
-- The container then grows 100 px a roll and stays shown, empty and taking
-- the mouse, eating clicks and camera drags in the middle of the screen.
-- Instead they stay shown inside a shown holder at alpha 0 (their own alpha
-- is animated by Blizzard, the holder's is not), with the mouse off on every
-- part, and Blizzard's own bookkeeping frees each slot when its roll ends.
--------------------------------------------------------------------------

local ghost        -- the invisible holder the roll frames sit in
local ghostMouse = {} -- [frame or child] = { click, motion } as Blizzard had it

local function eachPart(f, fn)
  fn(f)
  for _, c in ipairs({ f:GetChildren() }) do eachPart(c, fn) end
end

local function mouseOff(x)
  if not ghostMouse[x] then -- remember Blizzard's state once
    local click = x.IsMouseClickEnabled and x:IsMouseClickEnabled()
    local motion = x.IsMouseMotionEnabled and x:IsMouseMotionEnabled()
    ghostMouse[x] = { click = click, motion = motion }
  end
  if x.SetMouseClickEnabled then pcall(x.SetMouseClickEnabled, x, false) end
  if x.SetMouseMotionEnabled then pcall(x.SetMouseMotionEnabled, x, false) end
end

local function mouseBack(x)
  local s = ghostMouse[x]
  if not s then return end
  ghostMouse[x] = nil
  if s.click ~= nil and x.SetMouseClickEnabled then pcall(x.SetMouseClickEnabled, x, s.click) end
  if s.motion ~= nil and x.SetMouseMotionEnabled then pcall(x.SetMouseMotionEnabled, x, s.motion) end
end

local function cardsOn() return M.enabled and M.db.rollCards and true or false end

-- on: into the holder, no mouse; off: back to UIParent as Blizzard had it
local function setGhost(frame, on)
  if on then
    if frame:GetParent() ~= ghost then frame:SetParent(ghost) end
    eachPart(frame, mouseOff) -- every time: Blizzard may add parts as it shows
  elseif frame:GetParent() == ghost then
    frame:SetParent(UIParent)
    eachPart(frame, mouseBack)
  end
end

function M:HideBlizzardRolls()
  if not ghost then
    ghost = CreateFrame("Frame", nil, UIParent)
    ghost:SetAllPoints(UIParent)
    ghost:SetAlpha(0)
    ghost:EnableMouse(false)
  end
  local on = cardsOn()
  for i = 1, NUM_GROUP_LOOT_FRAMES or 4 do
    local f = _G["GroupLootFrame" .. i]
    if f then
      if not f.shardsHooked then
        f.shardsHooked = true
        f:HookScript("OnShow", function(frame) setGhost(frame, cardsOn()) end)
      end
      setGhost(f, on)
    end
  end
  -- the container holds only those frames' slots: shown while a roll runs,
  -- it must not take the mouse over the empty space either
  local c = _G.GroupLootContainer
  if c then
    if on then mouseOff(c) else mouseBack(c) end
  end
end

--------------------------------------------------------------------------
-- /shards loot rolls [n]: simulated group rolls, several at once. Fake
-- group members choose and roll over a few seconds; a winner when the
-- countdown ends. Your buttons count for the simulation (nothing is sent).
--------------------------------------------------------------------------

local TEST_ITEMS = { 2589, 6125, 4306, 2840, 1205, 4239, 2770, 6948 }
local TEST_NAMES = { "Thrall", "Jaina", "Rexxar", "Valeera", "Medivh" }

function M:SimulateRolls(n)
  n = math.max(1, math.min(5, tonumber(n) or 3))
  local getInfo = C_Item.GetItemInfo
  local instant = C_Item.GetItemInfoInstant
  for i = 1, n do
    local id = TEST_ITEMS[(i - 1) % #TEST_ITEMS + 1]
    local name, link, quality = getInfo(id)
    local icon = instant and select(5, instant(id))
    link = link or ("|cff1eff00|Hitem:" .. id .. "::::::::1:::::::::|h[Test item " .. i .. "]|h|r")
    local roll = {
      id = -100 - i, test = true, link = link, texture = icon or 134400, name = name or ("Test item " .. i),
      count = 1, quality = quality or 2, bop = i % 2 == 1, canNeed = i ~= 2, canGreed = true,
      start = GetTime(), duration = 15 + i * 5, choices = {}, list = {},
    }
    self:TrackRoll(roll)

    -- the group decides over the first seconds, then rolls
    local players = math.random(2, #TEST_NAMES)
    for p = 1, players do
      local who = TEST_NAMES[p]
      local choice = ({ "need", "greed", "greed", "pass" })[math.random(1, roll.canNeed and 4 or 3) + (roll.canNeed and 0 or 1)] or "greed"
      C_Timer.After(1 + math.random() * 6, function()
        if roll.done then return end
        local entry = { who = who, choice = choice }
        roll.choices[who] = entry
        table.insert(roll.list, entry)
        self:Touch(); self:Render()
      end)
    end
    -- countdown over: numbers for need / greed, the best need wins, else greed
    C_Timer.After(roll.duration, function()
      if roll.done then return end
      if roll.myChoice then
        local me = ns.Compat.PlayerChatName()
        local entry = { who = me, choice = roll.myChoice, mine = true }
        roll.choices[me] = entry
        table.insert(roll.list, entry)
      end
      local best
      for _, tier in ipairs({ "need", "greed" }) do
        for _, entry in ipairs(roll.list) do
          if entry.choice == tier then
            entry.roll = math.random(1, 100)
            if not best or (best.choice == tier and entry.roll > best.roll) then best = entry end
          end
        end
        if best then break end
      end
      for _, entry in ipairs(roll.list) do
        if entry.choice == "greed" and not entry.roll then entry.roll = math.random(1, 100) end
      end
      if best then best.won = true; roll.winner = best.who end
      self:FinishRoll(roll)
    end)
  end
  self:Touch()
  self:Render()
  ns:Printf("Loot: %d simulated roll(s), in the middle of the screen.", n)
end
