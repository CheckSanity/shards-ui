local ns = Shards -- the core's namespace (this file is part of a load-on-demand pack)

-- Click Casting — docs/GROUP_FRAMES.md 2.3.
-- Clicking a unit frame or group tile casts on that unit. A binding is a
-- mouse button (left, right, middle, 4, 5, wheel up / down) with a modifier
-- (none, Shift, Ctrl, Alt); it does a spell or an action (target, menu,
-- focus, assist).
--
-- How it reaches the game (secure attributes on each frame, set out of combat):
--   buttons 1-5:  "<mod>type<n>" = "spell", "<mod>spell<n>" = name or spell ID
--   wheel / keys: "<mod>type-wheelup", "<mod>type-k_q" ...; the wheel and your
--                 keys are turned into a click by key bindings the frame sets
--                 on itself while the mouse is over it (secure OnEnter /
--                 OnLeave / OnHide). So a key does its usual job everywhere
--                 else and casts only while you point at a frame.
-- Highest rank: a spell stored by name casts the highest rank you know, so
-- a rank learned at the trainer needs nothing (C_Spell resolves a
-- name to the top rank). A fixed rank is stored as that rank's spell ID.
--
-- Bindings are per character (spells are per class):
--   ShardsCharDB.clickCasting = { bindings = { ["shift-1"] = { kind, spell, id } }, seeded = true,
--     keys = { "Q", "E", ... } }   (your hover keys, in the order you added them)

local M = ns:NewModule("ClickCasting", {
  settings = {
    { section = "Where", pad = "follow", desc = "Frames your bindings work on. Left click targets and right click opens the menu unless you bind something else there." },
    { key = "targets", type = "chips", label = "Frames", reload = true,
      items = { { "groupFrames", "Party frames", true }, { "unitFrames", "Player, target, focus, pet", false } },
      desc = "Turned off, those frames keep plain target / menu clicks (after a reload)." },
    { key = "hintMode", type = "choice", label = "Show bindings", default = "modifier",
      desc = "A panel by the party frames listing what each click and key does on the frame you point at. Holding a modifier: hold Shift, Ctrl or Alt over a frame to see just those. After a pause: when the mouse rests on a frame for a moment.",
      options = { { "modifier", "Holding a modifier" }, { "pause", "After a pause" }, { "always", "Always" }, { "never", "Never" } } },

    { section = "Bindings", desc = "Click a slot to pick a spell or an action, or drag a spell from your spellbook onto it. Spells cast your highest rank unless you pick one.",
      custom = function(m, parent, width) return m:BuildGrid(parent, width) end },
    { section = "Keys", desc = "Keys you press while pointing at a frame: they cast on that unit, and do their usual job everywhere else. Add a key, then bind it like a mouse button.",
      custom = function(m, parent, width) return m:BuildKeyGrid(parent, width) end },
    { section = "Sets" },
    { type = "button", label = "Suggested set", button = "Use suggested bindings",
      desc = "Replaces your bindings with a set for your class (healers get their heals, cures and shields).",
      func = function(m) m:ConfirmSuggested() end },
    { type = "button", label = "Start over", button = "Clear bindings",
      desc = "Back to left click = target, right click = menu.",
      func = function(m) m:ConfirmClear() end },
  },
})

ns.ClickCast = M

--------------------------------------------------------------------------
-- Buttons and modifiers
--------------------------------------------------------------------------

local function slotKey(mod, button) return (mod ~= "" and (mod .. "-") or "") .. button end

M.BUTTONS = {
  { key = "1", label = "Left" }, { key = "2", label = "Right" }, { key = "3", label = "Middle" },
  { key = "4", label = "Button 4" }, { key = "5", label = "Button 5" },
  { key = "wheelup", label = "Wheel up", bindKey = "MOUSEWHEELUP" },
  { key = "wheeldown", label = "Wheel down", bindKey = "MOUSEWHEELDOWN" },
}
M.MAX_KEYS = 8

-- a hover key's slot name ("Q" -> "k_q"; also its virtual click button)
local function keySlot(key) return "k_" .. key:lower():gsub("[^%w]", "_") end

-- your hover keys as buttons: { key = "k_q", label = "Q", bindKey = "Q" }
function M:KeyButtons()
  local list = {}
  for _, k in ipairs(self:CharDB().keys) do
    list[#list + 1] = { key = keySlot(k), label = GetBindingText and GetBindingText(k) or k, bindKey = k, isKey = true }
  end
  return list
end

-- mouse buttons, wheel and your keys
function M:AllButtons()
  local all = {}
  for _, b in ipairs(self.BUTTONS) do all[#all + 1] = b end
  for _, b in ipairs(self:KeyButtons()) do all[#all + 1] = b end
  return all
end

-- keys a hover key can't be (they are modifiers, or close things)
local NOT_A_KEY = { LSHIFT = true, RSHIFT = true, LCTRL = true, RCTRL = true, LALT = true, RALT = true,
  ESCAPE = true, LeftButton = true, RightButton = true, UNKNOWN = true }

function M:AddKey(key)
  if not key or NOT_A_KEY[key] then return false end
  local keys = self:CharDB().keys
  if #keys >= self.MAX_KEYS then return false end
  for _, k in ipairs(keys) do if k == key then return false end end
  keys[#keys + 1] = key
  self:ApplyAll()
  return true
end

function M:RemoveKey(key)
  local d = self:CharDB()
  for i, k in ipairs(d.keys) do
    if k == key then table.remove(d.keys, i) break end
  end
  local slot = keySlot(key)
  for _, mod in ipairs(self.MODS) do d.bindings[slotKey(mod.key, slot)] = nil end
  self:ApplyAll()
end
M.MODS = {
  { key = "", label = "Click" }, { key = "shift", label = "Shift" },
  { key = "ctrl", label = "Ctrl" }, { key = "alt", label = "Alt" },
}

M.ACTIONS = {
  { kind = "target", label = "Target" }, { kind = "menu", label = "Menu" },
  { kind = "focus", label = "Focus" }, { kind = "assist", label = "Assist" },
}
local ACTION_LABEL = { target = "Target", menu = "Menu", focus = "Focus", assist = "Assist" }
local ACTION_TYPE = { target = "target", menu = "togglemenu", focus = "focus", assist = "assist" }


--------------------------------------------------------------------------
-- Per-character data
--------------------------------------------------------------------------

local BASIC = { ["1"] = { kind = "target" }, ["2"] = { kind = "menu" } }

function M:CharDB()
  local c = ns.db.char
  c.clickCasting = c.clickCasting or {}
  local d = c.clickCasting
  d.bindings = d.bindings or {}
  d.keys = d.keys or {}
  return d
end

function M:Binding(mod, button)
  local d = self:CharDB()
  if not d.seeded and next(d.bindings) == nil then return BASIC[slotKey(mod, button)] end -- until Seed runs
  return d.bindings[slotKey(mod, button)]
end

-- b = { kind = "spell", spell = name, id = fixed rank's spell ID or nil } | { kind = action } | nil
function M:SetBinding(mod, button, b)
  local d = self:CharDB()
  if not d.seeded and next(d.bindings) == nil then -- edited before Seed ran: start from target / menu
    for k, v in pairs(BASIC) do d.bindings[k] = v end
    d.seeded = true
  end
  d.bindings[slotKey(mod, button)] = b
  self:ApplyAll()
end

--------------------------------------------------------------------------
-- Spells (this client: C_Spell / C_SpellBook only)
--------------------------------------------------------------------------

local BANK = Enum and Enum.SpellBookSpellBank and Enum.SpellBookSpellBank.Player or 0

-- Your spellbook as lines of spells: { { name = "Holy", spells = { { name, ranks = { { id, rank } } } } } }.
-- Passive spells are left out; ranks are in book order (lowest first).
-- Kept until the spellbook changes (SPELLS_CHANGED).
function M:Spellbook()
  if self.book then return self.book end
  local lines = {}
  local SB = C_SpellBook
  if not (SB and SB.GetNumSpellBookSkillLines and SB.GetSpellBookSkillLineInfo) then return lines end
  for l = 1, SB.GetNumSpellBookSkillLines() do
    local info = SB.GetSpellBookSkillLineInfo(l)
    if info then
      local line = { name = info.name, spells = {} }
      local byName = {}
      for i = info.itemIndexOffset + 1, info.itemIndexOffset + info.numSpellBookItems do
        local item = SB.GetSpellBookItemInfo and SB.GetSpellBookItemInfo(i, BANK)
        local name, sub = SB.GetSpellBookItemName(i, BANK)
        local id = item and (item.spellID or item.actionID)
        local passive = item and item.isPassive
        local isSpell = not item or not Enum.SpellBookItemType or item.itemType == Enum.SpellBookItemType.Spell
        if name and id and isSpell and not passive then
          local s = byName[name]
          if not s then
            s = { name = name, ranks = {} }
            byName[name] = s
            table.insert(line.spells, s)
          end
          table.insert(s.ranks, { id = id, rank = sub ~= "" and sub or nil })
        end
      end
      if #line.spells > 0 then table.insert(lines, line) end
    end
  end
  self.book = lines
  return lines
end

-- the ranks of one spell you know (nil if you don't know it)
function M:Ranks(name)
  for _, line in ipairs(self:Spellbook()) do
    for _, s in ipairs(line.spells) do
      if s.name == name then return s.ranks end
    end
  end
end

function M:Knows(name) return self:Ranks(name) ~= nil end

function M:SpellIcon(spell)
  if C_Spell and C_Spell.GetSpellTexture then return C_Spell.GetSpellTexture(spell) end
end

-- "Rank 2" for a fixed rank's spell ID
function M:RankText(id)
  if C_Spell and C_Spell.GetSpellSubtext then
    local ok, sub = pcall(C_Spell.GetSpellSubtext, id)
    if ok and type(sub) == "string" and sub ~= "" then return sub end
  end
end

-- a fixed rank lower than the highest you know
function M:HasNewerRank(b)
  if not (b and b.kind == "spell" and b.id) then return false end
  local ranks = self:Ranks(b.spell)
  return ranks ~= nil and ranks[#ranks].id ~= b.id
end

--------------------------------------------------------------------------
-- Suggested sets: each slot lists spells in order of preference; the first
-- one you know is used. Left / right keep target / menu.
--------------------------------------------------------------------------

local SUGGESTED = {
  PRIEST = {
    ["shift-1"] = { "Flash Heal", "Lesser Heal" }, ["ctrl-1"] = { "Greater Heal", "Heal", "Lesser Heal" },
    ["alt-1"] = { "Resurrection" }, ["3"] = { "Dispel Magic" }, ["shift-3"] = { "Abolish Disease", "Cure Disease" },
    ["wheelup"] = { "Renew" }, ["wheeldown"] = { "Power Word: Shield" },
  },
  DRUID = {
    ["shift-1"] = { "Regrowth", "Healing Touch" }, ["ctrl-1"] = { "Healing Touch" },
    ["alt-1"] = { "Rebirth" }, ["3"] = { "Remove Curse" }, ["shift-3"] = { "Abolish Poison", "Cure Poison" },
    ["wheelup"] = { "Rejuvenation" }, ["wheeldown"] = { "Swiftmend" },
  },
  PALADIN = {
    ["shift-1"] = { "Flash of Light", "Holy Light" }, ["ctrl-1"] = { "Holy Light" },
    ["alt-1"] = { "Redemption" }, ["3"] = { "Cleanse", "Purify" },
    ["wheelup"] = { "Holy Shock" }, ["wheeldown"] = { "Blessing of Protection" },
  },
  SHAMAN = {
    ["shift-1"] = { "Lesser Healing Wave", "Healing Wave" }, ["ctrl-1"] = { "Healing Wave" },
    ["alt-1"] = { "Ancestral Spirit" }, ["3"] = { "Cure Poison" }, ["shift-3"] = { "Cure Disease" },
    ["wheelup"] = { "Chain Heal" },
  },
}

function M:SuggestedSet()
  local set = { ["1"] = { kind = "target" }, ["2"] = { kind = "menu" } }
  local _, class = UnitClass("player")
  for slot, names in pairs(SUGGESTED[class] or {}) do
    for _, name in ipairs(names) do
      if self:Knows(name) then set[slot] = { kind = "spell", spell = name } break end
    end
  end
  return set
end

function M:HasSuggestedSet()
  local _, class = UnitClass("player")
  return SUGGESTED[class] ~= nil
end

function M:BasicSet() return BASIC end

-- for a class that doesn't heal: what helps anyone in a group, and the few spells it has for others
local HANDY = {
  MAGE = { ["3"] = { "Remove Curse", "Remove Lesser Curse" }, ["alt-1"] = { "Arcane Intellect" } },
  WARLOCK = { ["alt-1"] = { "Unending Breath" } },
}

function M:HandySet()
  local set = { ["shift-1"] = { kind = "assist" }, ["ctrl-1"] = { kind = "focus" } }
  for slot, b in pairs(BASIC) do set[slot] = b end
  local _, class = UnitClass("player")
  for slot, names in pairs(HANDY[class] or {}) do
    for _, name in ipairs(names) do
      if self:Knows(name) then set[slot] = { kind = "spell", spell = name } break end
    end
  end
  return set
end

local function same(a, b)
  for k, v in pairs(a) do
    local o = b[k]
    if not o or o.kind ~= v.kind or o.spell ~= v.spell or o.id ~= v.id then return false end
  end
  for k in pairs(b) do if not a[k] then return false end end
  return true
end

-- which set the bindings are now: "suggested", "handy", "basic" (target and menu) or "own"
function M:SetInUse()
  local now = self:CharDB().bindings
  if self:HasSuggestedSet() and same(now, self:SuggestedSet()) then return "suggested" end
  if not self:HasSuggestedSet() and same(now, self:HandySet()) then return "handy" end
  return (next(now) == nil and not self:CharDB().seeded or same(now, BASIC)) and "basic" or "own"
end

function M:UseSet(set)
  local d = self:CharDB()
  wipe(d.bindings)
  for k, v in pairs(set) do d.bindings[k] = v end
  self:ApplyAll()
end

local function confirm(message, onAccept)
  StaticPopupDialogs["SHARDS_CLICKCAST_CONFIRM"] = StaticPopupDialogs["SHARDS_CLICKCAST_CONFIRM"] or {
    text = "%s", button1 = OKAY or "OK", button2 = CANCEL or "Cancel",
    OnAccept = function(_, data) if data then data() end end,
    timeout = 0, whileDead = true, hideOnEscape = true,
  }
  ns.Popup:Show("SHARDS_CLICKCAST_CONFIRM", message, nil, onAccept)
end

function M:ConfirmSuggested()
  local msg = self:HasSuggestedSet() and "Replace your click bindings with the suggested set for your class?"
    or "Your class has no healing set; this puts back left click = target, right click = menu. Go ahead?"
  confirm(msg, function() self:UseSet(self:SuggestedSet()); ns.Config:RebuildPage("ClickCasting") end)
end

function M:ConfirmClear()
  confirm("Clear every click binding on this character?",
    function() self:UseSet(BASIC); ns.Config:RebuildPage("ClickCasting") end)
end

--------------------------------------------------------------------------
-- Engine: attributes on the frames
--------------------------------------------------------------------------

local function attrPrefix(mod) return mod ~= "" and (mod .. "-") or "" end
local function attrSuffix(button) return #button == 1 and button or ("-" .. button) end

-- which frames get bindings (Frames chips)
function M:Wants(f)
  if f.previewOnly then return false end
  -- the Frames chips: one boolean key each
  if f.grouped then return self.db.groupFrames ~= false end
  return self.db.unitFrames == true -- off unless you turn it on
end

-- secure snippets: while the mouse is over the frame, the wheel (with the
-- modifiers that have a binding) clicks it with a virtual button
function M:WheelSnippet()
  local lines = { "self:ClearBindings()" }
  for _, mod in ipairs(self.MODS) do
    for _, b in ipairs(self:AllButtons()) do
      if b.bindKey and self:Binding(mod.key, b.key) then
        local key = (mod.key ~= "" and (mod.key:upper() .. "-") or "") .. b.bindKey
        lines[#lines + 1] = ("self:SetBindingClick(true, %q, self, %q)"):format(key, b.key)
      end
    end
  end
  return table.concat(lines, "\n")
end

local CLEAR = "self:ClearBindings()"

function M:Apply(f)
  if not self:Wants(f) then return end
  if self.HookHint then self:HookHint(f) end -- hover panel (ClickCastingHint.lua)
  -- plain defaults from the frame factory: our explicit slots replace them
  f:SetAttribute("*type1", nil)
  f:SetAttribute("*type2", nil)
  for _, mod in ipairs(self.MODS) do
    for _, button in ipairs(self:AllButtons()) do
      local b = self:Binding(mod.key, button.key)
      local pre, suf = attrPrefix(mod.key), attrSuffix(button.key)
      local kind = b and b.kind
      if kind == "spell" then
        f:SetAttribute(pre .. "type" .. suf, "spell")
        f:SetAttribute(pre .. "spell" .. suf, b.id or b.spell)
      else
        f:SetAttribute(pre .. "type" .. suf, kind and ACTION_TYPE[kind] or nil)
        f:SetAttribute(pre .. "spell" .. suf, nil)
      end
    end
  end
  -- the wheel: re-wrap with the current snippet
  local enter = self:WheelSnippet()
  if f.ccWrapped then
    self.handler:UnwrapScript(f, "OnEnter")
    self.handler:UnwrapScript(f, "OnLeave")
    self.handler:UnwrapScript(f, "OnHide")
  end
  self.handler:WrapScript(f, "OnEnter", enter)
  self.handler:WrapScript(f, "OnLeave", CLEAR)
  self.handler:WrapScript(f, "OnHide", CLEAR)
  f.ccWrapped = true
end

-- Secure frames: attributes and wraps change only out of combat. A tile the
-- party header makes mid-fight gets its bindings when combat ends.
function M:ApplyAll()
  if not self.handler then return end
  self.pendingInCombat = InCombatLockdown()
  ns:RunAfterCombat(function()
    self.pendingInCombat = nil
    for _, f in ipairs(ns.UnitFrame.all) do
      ns:SafeCall("ClickCasting:apply", self.Apply, self, f)
    end
  end)
end

function M:OnFrameAdded(_, f)
  ns:RunAfterCombat(function() ns:SafeCall("ClickCasting:apply", self.Apply, self, f) end)
end

--------------------------------------------------------------------------
-- Lifecycle
--------------------------------------------------------------------------

-- First time on this character: healers start with their suggested set,
-- everyone else with target / menu. The spellbook can still be empty right
-- at login: then wait for SPELLS_CHANGED. Returns true when it filled.
function M:Seed()
  local d = self:CharDB()
  if d.seeded then return false end
  if next(d.bindings) ~= nil then d.seeded = true return false end -- set up already
  local set = BASIC
  if self:HasSuggestedSet() then
    if #self:Spellbook() == 0 then return false end -- not loaded yet
    set = self:SuggestedSet()
  end
  for k, v in pairs(set) do d.bindings[k] = v end
  d.seeded = true
  return true
end

function M:OnEnable()
  if not ns.UnitFrame then return end
  self.handler = CreateFrame("Frame", nil, UIParent, "SecureHandlerBaseTemplate")
  self:Seed()
  self:RegisterCallback("UNIT_FRAME_ADDED", "OnFrameAdded")
  -- spells learned or changed: fixed ranks may now have a newer one (page hint)
  self:RegisterEvent("SPELLS_CHANGED", function()
    self.book = nil
    if self:Seed() then self:ApplyAll() end
    if ns.Config and ns.Config.RebuildPage then ns.Config:RebuildPage("ClickCasting") end
  end)
  self:ApplyAll()
end

function M:OnSettingChanged(key)
  if key == "groupFrames" or key == "unitFrames" or key == "targets" then self:ApplyAll() end -- newly included frames now; dropped ones after a reload
end

--------------------------------------------------------------------------
-- Text for a slot
--------------------------------------------------------------------------

function M:SlotText(b)
  if not b then return "" end
  if b.kind == "spell" then
    local rank = b.id and self:RankText(b.id)
    return b.spell .. (rank and (" · " .. rank:gsub("Rank ", "R")) or "")
  end
  return ACTION_LABEL[b.kind] or ""
end
