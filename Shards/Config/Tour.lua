local addonName, ns = ...

-- "Where things are", a step of the onboarding (docs/ONBOARDING.md): the real places on the screen,
-- outlined and numbered while the step is up, with a card for each in the window (Config/Setup.lua).
-- What waits for the mouse, like the menu row, shows itself meanwhile.
--
-- A place: title, text (or a function), module (only while it is on), on() (a further condition),
-- frame() (nil: nothing to outline, only words), reveal(on) (show what hides).
-- SetupPad.lua has the gamepad's list.

local Theme = ns.Theme
local Tour = {}
ns.Tour = Tour

local function mod(id) return ns:GetModule(id) end
local function at(key) -- what Edit Mode moves under this key
  return function()
    local mover = ns.Movers:Get(key)
    return mover and mover.target
  end
end

local function keyFor(...)
  for i = 1, select("#", ...) do
    local key = GetBindingKey((select(i, ...)))
    if key then return GetBindingText and GetBindingText(key) or key end
  end
end

Tour.PLACES = {
  { key = "menu", title = "Game menu", module = "Strip", frame = at("menu"),
    on = function() return mod("Strip").db.menu ~= "off" end,
    reveal = function(on) mod("Strip").menuShown = on or nil end,
    text = function()
      local always = mod("Strip").db.menu == "always"
      return "Character, spellbook, talents, quests and the rest." .. (always and "" or " Hidden until you point at this spot.")
    end },
  { key = "strip", title = "Place, time, experience", module = "Strip", frame = at("strip"),
    text = "Point at the thin line for the numbers. Click it: experience or reputation." },
  { key = "minimap", title = "Minimap", module = "Minimap", frame = at("minimap"),
    text = "Calendar, mail and tracking in the corners. Other addons' buttons are behind the three dots." },
  { key = "quests", title = "Quest list", module = "QuestTracker", frame = at("questtracker"),
    text = "Click a quest: the map opens on it. Right-click: more." },
  { key = "chat", title = "Chat", module = "Chat", frame = at("chat"),
    text = "Enter to write. Point at it for the copy and eye buttons: with the eye open it never fades." },
  { key = "loot", title = "Loot feed", module = "Loot", frame = at("loot"),
    on = function() return mod("Loot").db.feed ~= false end,
    text = function()
      return mod("Loot").db.idle == "hidden" and "Empty until you loot something." or "Click the line to open the list."
    end },
  { key = "meter", title = "Damage meter", module = "Meter", frame = at("meter"),
    on = function() return mod("Meter"):IsOn() end,
    text = function()
      return mod("Meter").db.display == "combat" and "Appears when a fight starts."
        or "Click the line to open or fold it. Right-click: this fight or all of them."
    end },
  { key = "buffs", title = "Your buffs", module = "Auras", frame = at("auras:buffs"), text = "Right-click a buff to remove it." },
  { key = "emotes", title = "Emotes", module = "Emotes", frame = at("emotes"),
    on = function() return mod("Emotes").db.launcher ~= false end, text = "A small button with a list of emotes." },
  { key = "bags", title = "Bags",
    text = function()
      local key = keyFor("OPENALLBAGS", "TOGGLEBACKPACK")
      return key and ("Press %s."):format(key) or "In the game menu at the top."
    end },
  { key = "search", title = "Search in your bags", module = "Bags", text = "Type boe, epic+, ilvl>60 or type:herb." },
  { key = "move", title = "Move and resize", text = "Type /shards move, then drag any part. Click one for its size and look." },
  { key = "settings", title = "Shards settings",
    text = function()
      return ns:IsModuleActive("Skins") and "Type /shards, or press Escape and pick Shards UI." or "Type /shards."
    end },
}

-- what there is to show now: { place, title, text, number (nil: words only) }
function Tour:List()
  local out, n = {}, 0
  for _, p in ipairs(self.PLACES) do
    if (not p.module or ns:IsModuleActive(p.module)) and (not p.on or p.on()) then
      local target = p.frame and p.frame()
      if target or not p.frame then
        if target then n = n + 1 end
        out[#out + 1] = { place = p, title = p.title, text = type(p.text) == "function" and p.text() or p.text,
          target = target, number = target and n or nil }
      end
    end
  end
  return out
end

local marks = {}

local function paint(m, on)
  m.ring:SetColor("focus", on and 1 or 0.45)
  m.fill:SetAlpha(on and 0.14 or 0)
end

local function mark(i)
  local m = marks[i]
  if m then return m end
  m = CreateFrame("Frame", nil, UIParent)
  m:SetFrameStrata("MEDIUM") -- under the window
  m:SetFrameLevel(200)
  m:EnableMouse(false)
  m.fill = m:CreateTexture(nil, "BACKGROUND")
  m.fill:SetAllPoints()
  m.fill:SetColorTexture(Theme:Color("focus"))
  m.ring = Theme:CreateRing(m)
  m.badge = CreateFrame("Frame", nil, m)
  m.badge:SetSize(20, 20)
  m.badge:SetFrameLevel(210)
  m.badge:SetClampedToScreen(true)
  m.badge:SetPoint("CENTER", m, "TOPLEFT")
  m.badge.bg = m.badge:CreateTexture(nil, "BACKGROUND")
  m.badge.bg:SetAllPoints()
  m.badge.bg:SetColorTexture(Theme:Color("primary"))
  m.badge.text = Theme:CreateFontString(m.badge, 12, "OVERLAY", nil, "medium")
  m.badge.text:SetPoint("CENTER")
  m.badge.text:SetTextColor(Theme:Color("primaryText"))
  marks[i] = m
  return m
end

function Tour:Show(list)
  self:Hide()
  self.list = list
  for _, it in ipairs(list) do
    if it.place.reveal then ns:SafeCall("Tour:reveal", it.place.reveal, true) end
    if it.number then
      local m = mark(it.number)
      m:ClearAllPoints()
      m:SetPoint("TOPLEFT", it.target, "TOPLEFT", -4, 4)
      m:SetPoint("BOTTOMRIGHT", it.target, "BOTTOMRIGHT", 4, -4)
      m.badge.text:SetText(it.number)
      paint(m, false)
      m:Show()
    end
  end
end

-- the place of this entry stands out; nil: none
function Tour:Point(it)
  for i, m in ipairs(marks) do paint(m, it ~= nil and it.number == i) end
end

function Tour:Hide()
  for _, it in ipairs(self.list or {}) do
    if it.place.reveal then ns:SafeCall("Tour:reveal", it.place.reveal, false) end
  end
  self.list = nil
  for _, m in ipairs(marks) do m:Hide() end
end
