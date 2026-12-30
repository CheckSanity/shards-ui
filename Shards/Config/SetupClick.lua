local addonName, ns = ...

-- The onboarding's page about click casting (docs/ONBOARDING.md): how it works in three steps, a lesson with two
-- tasks, and the sets to pick from. Nothing is cast there. With your own clicks when there is a spell among them, else
-- with a priest's: a warrior learns it too. The gamepad has no such page.

local Theme, Kit, Widgets = ns.Theme, ns.Kit, ns.Widgets
local Setup = ns.Setup

local plain = ns.Compat.Plain
local TRY_W, LINE, GAP = 316, 22, 8
local MOUSE = { LeftButton = "1", RightButton = "2", MiddleButton = "3", Button4 = "4", Button5 = "5" }
local VERB = { ["1"] = "left-click", ["2"] = "right-click", ["3"] = "middle-click", wheelup = "turn the wheel up over",
  wheeldown = "turn the wheel down over", ["4"] = "click button 4 on", ["5"] = "click button 5 on" }

local function spell(name, icon) return { kind = "spell", spell = name, icon = "Interface\\Icons\\" .. icon } end
local EXAMPLE = {
  ["1"] = { kind = "target" }, ["2"] = { kind = "menu" },
  ["shift-1"] = spell("Flash Heal", "Spell_Holy_FlashHeal"), ["ctrl-1"] = spell("Greater Heal", "Spell_Holy_GreaterHeal"),
  ["3"] = spell("Dispel Magic", "Spell_Holy_DispelMagic"), ["wheelup"] = spell("Renew", "Spell_Holy_Renew"),
  ["wheeldown"] = spell("Power Word: Shield", "Spell_Holy_PowerWordShield"),
}

local STEPS = {
  { "Point at a friend", "At their frame in your party or raid. No need to target them first." },
  { "Hold a key, or none", "Shift, Ctrl and Alt each give the same mouse button another spell." },
  { "Click", "The spell goes to them at once. Your target stays your target." },
}

local function held()
  if IsShiftKeyDown() then return "shift" end
  if IsControlKeyDown() then return "ctrl" end
  if IsAltKeyDown() then return "alt" end
  return ""
end

local function slotOf(mod, button) return mod ~= "" and mod .. "-" .. button or button end

local function module() return ns:IsModuleActive("ClickCasting") and ns:GetModule("ClickCasting") or nil end

function Setup:HasClicks() return module() ~= nil and ns:IsModuleEnabled("ClickCasting") end

local NAMES = { suggested = "The set for your class", handy = "Handy clicks", basic = "Target and menu", own = "Your own" }

function Setup:ClickSummary()
  local m = module()
  return m and NAMES[m:SetInUse()]
end

-- the clicks of a set in the order they are shown: { slot, mod, button, label, bind }
local function clicksOf(m, get)
  local list, spells = {}, 0
  for _, mod in ipairs(m.MODS) do
    for _, b in ipairs(m:AllButtons()) do
      local bind = get(mod.key, b.key)
      if bind then
        list[#list + 1] = { slot = slotOf(mod.key, b.key), mod = mod.key, button = b.key, bind = bind,
          label = (mod.key ~= "" and mod.label .. " + " or "") .. b.label }
        if bind.kind == "spell" and VERB[b.key] then spells = spells + 1 end
      end
    end
  end
  return list, spells
end

-- two things to do: a spell with a held key first, then one on another button
local function tasksOf(list)
  local first, second
  for _, c in ipairs(list) do
    if c.bind.kind == "spell" and VERB[c.button] and c.mod ~= "" and not first then first = c end
  end
  for _, c in ipairs(list) do
    if c.bind.kind == "spell" and VERB[c.button] and c ~= first and (not second or c.button:find("wheel") and not second.button:find("wheel")) then
      second = c
    end
  end
  local out = {}
  if first then out[1] = { click = first, name = "Liora" } end
  if second then out[#out + 1] = { click = second, name = first and "Kael" or "Liora" } end
  return out
end

local function taskText(task)
  local mod = task.click.mod
  local verb = ("%s %s"):format(VERB[task.click.button], task.name)
  return mod ~= "" and ("hold %s and %s"):format(mod:gsub("^%l", string.upper), verb) or verb
end

-- 1 2 3 across the page
local function howItWorks(f, width)
  local w, tall, boxes = (width - 2 * GAP) / 3, 0, {}
  for i, s in ipairs(STEPS) do
    local b = CreateFrame("Frame", nil, f)
    b:SetPoint("TOPLEFT", (i - 1) * (w + GAP), 0)
    b.bg = Widgets.Tex(b, "BACKGROUND", "settingsRow")
    b.bg:SetAllPoints()
    local n = Kit:Text(b, "heading", 20)
    n:SetPoint("TOPLEFT", 12, -9)
    n:SetText(i)
    local title = Kit:Text(b, "label", 13)
    title:SetPoint("TOPLEFT", 34, -9)
    title:SetText(s[1])
    local text = Kit:Text(b, "muted")
    text:SetPoint("TOPLEFT", title, "BOTTOMLEFT", 0, -3)
    text:SetWidth(w - 44)
    text:SetWordWrap(true)
    text:SetText(s[2])
    tall = math.max(tall, 9 + (plain(title:GetStringHeight()) or 13) + 3 + (plain(text:GetStringHeight()) or 26) + 9)
    boxes[i] = b
  end
  for _, b in ipairs(boxes) do b:SetSize(w, math.ceil(tall)) end
  return math.ceil(tall)
end

-- a unit frame drawn for the lesson
local function frame(parent, kind, name, share, color, height)
  local b = CreateFrame(kind, nil, parent)
  b:SetSize(TRY_W - 24, height)
  b.bg = Widgets.Tex(b, "BACKGROUND", "raised")
  b.bg:SetAllPoints()
  b.fill = b:CreateTexture(nil, "BORDER")
  b.fill:SetPoint("TOPLEFT")
  b.fill:SetPoint("BOTTOMLEFT")
  b.fill:SetColorTexture(Theme:Color(color))
  function b:Health(v) self.fill:SetWidth(math.max(1, self:GetWidth() * v)) end
  b:Health(share)
  b.name = Kit:Text(b, "label")
  b.name:SetPoint("LEFT", 8, 0)
  b.name:SetText(name)
  b.got = Kit:Text(b, "label")
  b.got:SetPoint("RIGHT", -8, 0)
  return b
end

-- what each click does; f:Light(mod, slot): those of a held key, and the one just used
local function clickList(f, list, textOf, iconOf, width)
  local l = CreateFrame("Frame", nil, f)
  l:SetSize(width, #list * LINE - 2)
  local lines = {}
  for i, c in ipairs(list) do
    local r = CreateFrame("Frame", nil, l)
    r:SetSize(width, LINE - 2)
    r:SetPoint("TOPLEFT", 0, -(i - 1) * LINE)
    r.bg = Widgets.Tex(r, "BACKGROUND", "settingsRow")
    r.bg:SetAllPoints()
    local key = Kit:Text(r, "label")
    key:SetPoint("LEFT", 10, 0)
    key:SetText(c.label)
    key:SetTextColor(Theme:Color("textSecondary"))
    local what = Kit:Text(r, "label")
    local icon = iconOf(c.bind)
    if icon then
      local t = r:CreateTexture(nil, "ARTWORK")
      t:SetSize(16, 16)
      t:SetPoint("LEFT", 124, 0)
      t:SetTexture(icon)
      t:SetTexCoord(0.08, 0.92, 0.08, 0.92)
    end
    what:SetPoint("LEFT", 148, 0)
    what:SetPoint("RIGHT", -8, 0)
    what:SetWordWrap(false)
    what:SetText(textOf(c.bind))
    lines[i] = r
  end
  function l:Light(mod, slot)
    for i, c in ipairs(list) do
      lines[i]:SetAlpha((not mod or c.mod == mod) and 1 or 0.4)
      Widgets.Paint(lines[i].bg, c.slot == slot and "primary" or "settingsRow")
    end
  end
  return l
end

local function lesson(m, f, y, width)
  local function mine(mod, button) return m:Binding(mod, button) end
  local list, spells = clicksOf(m, mine)
  local get, own = mine, spells > 0
  if not own then
    get = function(mod, button) return EXAMPLE[slotOf(mod, button)] end
    list = clicksOf(m, get)
  end
  local function textOf(bind) return bind.icon and bind.spell or m:SlotText(bind) end
  local function iconOf(bind) return bind.icon or bind.kind == "spell" and m:SpellIcon(bind.id or bind.spell) or nil end

  local head = Kit:Text(f, "heading", 14)
  head:SetPoint("TOPLEFT", TRY_W + GAP + 2, -(y + 8))
  head:SetText(own and "What your clicks do" or "Example: a priest's clicks")
  local clicks = clickList(f, list, textOf, iconOf, width - TRY_W - GAP)
  clicks:SetPoint("TOPLEFT", TRY_W + GAP, -(y + 30))

  local try = CreateFrame("Frame", nil, f)
  try:SetPoint("TOPLEFT", 0, -y)
  try.bg = Widgets.Tex(try, "BACKGROUND", "track")
  try.bg:SetAllPoints()
  local title = Kit:Text(try, "heading", 14)
  title:SetPoint("TOPLEFT", 12, -8)
  local task = Kit:Text(try, "label", 13)
  task:SetPoint("TOPLEFT", 12, -28)
  task:SetWidth(TRY_W - 24)
  task:SetWordWrap(true)

  local tasks, at = tasksOf(list), 1
  local people = {}
  local function show()
    local t = tasks[at]
    title:SetText(t and ("Try it: %d of %d"):format(at, #tasks) or "That's all there is to it")
    local text = t and taskText(t) or "In a group you do the same on the real frames. Go on trying here if you like."
    task:SetText(text:gsub("^%l", string.upper) .. (t and "." or ""))
    for name, b in pairs(people) do b.ring:SetShown(t ~= nil and t.name == name) end
  end

  local say
  local function use(b, name, share, button)
    if not button then return end
    local mod = held()
    local slot, bind = slotOf(mod, button), get(mod, button)
    for _, p in pairs(people) do p.got:SetText("") end
    local t = tasks[at]
    local right = t and t.click.slot == slot and t.name == name
    b.got:SetText(bind and textOf(bind) or "")
    if bind and bind.kind == "spell" then b:Health(math.min(1, share + 0.35)) end
    clicks:Light(mod, slot)
    if right then
      at = at + 1
      say:SetText(("%s went to %s. The bandit is still your target."):format(textOf(bind), name))
      show()
    elseif not bind then
      say:SetText("Nothing is set for this click yet.")
    elseif t then
      say:SetText(("That click is %s. Now %s."):format(textOf(bind), taskText(t)))
    else
      say:SetText(bind.kind == "spell" and ("%s went to %s."):format(textOf(bind), name) or ("%s: %s."):format(textOf(bind), name))
    end
  end
  for i, p in ipairs({ { "Liora", 0.42 }, { "Kael", 0.58 } }) do
    local name, share = p[1], p[2]
    local b = frame(try, "Button", name, share, "healthFill", 30)
    b:SetPoint("TOPLEFT", 12, -(66 + (i - 1) * 36))
    b.ring = Theme:CreateRing(b)
    b.ring:SetColor("focus", 0.7)
    b:RegisterForClicks("AnyUp")
    b:SetScript("OnClick", function(_, button) use(b, name, share, MOUSE[button]) end)
    b:EnableMouseWheel(true)
    b:SetScript("OnMouseWheel", function(_, delta) use(b, name, share, delta > 0 and "wheelup" or "wheeldown") end)
    local function look() clicks:Light(held()) end
    b:SetScript("OnEnter", function()
      Widgets.Paint(b.bg, "raisedHover")
      b:RegisterEvent("MODIFIER_STATE_CHANGED")
      look()
    end)
    b:SetScript("OnLeave", function()
      Widgets.Paint(b.bg, "raised")
      b:UnregisterEvent("MODIFIER_STATE_CHANGED")
      b:Health(share)
      b.got:SetText("")
      clicks:Light()
    end)
    b:SetScript("OnEvent", look)
    people[name] = b
  end
  local enemy = frame(try, "Frame", "Bandit", 0.7, "plateHostile", 20)
  enemy:SetPoint("TOPLEFT", 12, -142)
  enemy.got:SetText("your target")
  enemy.got:SetTextColor(Theme:Color("textSecondary"))
  say = Kit:Text(try, "muted")
  say:SetPoint("TOPLEFT", 12, -170)
  say:SetWidth(TRY_W - 24)
  say:SetWordWrap(true)
  say:SetText("Only practice: nothing is cast here.")
  show()
  local tall = math.max(206, 30 + #list * LINE)
  try:SetSize(TRY_W, tall)
  return tall
end

function Setup:BuildClicks(f)
  local m = module()
  if not m then return 1 end
  local width = self.Inner()
  -- what you had, if it is none of the sets: a card of its own
  if m:SetInUse() == "own" then self.ownClicks = CopyTable(m:CharDB().bindings) end

  local y = howItWorks(f, width) + 10
  y = y + lesson(m, f, y, width) + 12

  local head = Kit:Text(f, "heading", 14)
  head:SetPoint("TOPLEFT", 2, -y)
  head:SetText(("For your %s"):format((UnitClass("player") or "character"):lower()))
  y = y + 22
  local items = {}
  if m:HasSuggestedSet() then
    items[1] = { "suggested", "The set for your class (recommended)", "The heals and cures you know now, always the highest rank." }
  else
    local spells = {}
    for _, bind in pairs(m:HandySet()) do if bind.kind == "spell" then spells[#spells + 1] = bind.spell end end
    items[1] = { "handy", "Handy clicks", "Shift + Left: attack what they attack. Ctrl + Left: keep them as your focus."
      .. (#spells > 0 and " Also " .. table.concat(spells, ", ") .. "." or "") }
  end
  items[2] = { "basic", "Only target and menu", "Plain clicks, like the game's own frames." }
  if self.ownClicks then items[3] = { "own", "Your own", "What you have set up yourself." } end
  y = y + self.Cards(f, y, items, #items, 50, function() return m:SetInUse() end, function(v)
    if v == m:SetInUse() then return end
    m:UseSet(v == "suggested" and m:SuggestedSet() or v == "handy" and m:HandySet() or v == "own" and self.ownClicks or m:BasicSet())
    self:Relayout() -- the lesson uses the new clicks
  end) + 8

  local more = Kit:Text(f, "muted")
  more:SetPoint("TOPLEFT", 2, -y)
  more:SetWidth(width - 4)
  more:SetWordWrap(true)
  more:SetSpacing(2)
  more:SetText("Any spell can go on any click: /shards, Click Casting, then drag it there from your spellbook.")
  return y + math.ceil(plain(more:GetStringHeight()) or 14)
end
