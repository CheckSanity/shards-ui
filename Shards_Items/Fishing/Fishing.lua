local ns = Shards -- the core's namespace (this file is part of a load-on-demand pack)

-- Fishing: the pole goes on when you fish, your weapons come back after.
--   pole on       the Fishing spell, pressed anywhere (bar, spellbook, pad, macro) without a
--                 pole, fails; that failure is the signal: remember both hands, put the best
--                 pole on. The next press casts (the game swaps items on the server, about
--                 0.2 s, so one press can't do both).
--   weapons back  by themselves: after a pause, on a mount, when an enemy is targeted, as a
--                 fight starts. Not while the bobber is out: the game silently refuses a
--                 swap during a cast. Then, and in a fight, only a click may do it: the
--                 weapons button (ShardsFishingButton1, also a key binding) stops the cast
--                 and puts them on with a secure macro.
-- What is owed is kept per character, ShardsCharDB.fishing = { main = link, off = link },
-- so a /reload or a logout with the pole on loses nothing. A weapon you change by hand is
-- yours: the record is dropped.

local Inventory, Theme = ns.Inventory, ns.Theme
local Plain = ns.Compat.Plain

local MAIN, OFF = INVSLOT_MAINHAND, INVSLOT_OFFHAND
local FISHING = 7620 -- any rank: they share the name
local SETTLE = 0.6   -- the server's answer to a swap takes 0.15 to 0.25 s
local MAX_TRIES = 5
local DEFAULT_TOP = { desktop = 160, handheld = 84 } -- under the buff reminders

local M = ns:NewModule("Fishing", {
  settings = {
    { section = "Weapons", desc = "Cast Fishing as you always do. Without a pole on, the first press puts on the best one from your bags, the next one casts." },
    { key = "idle", pad = "shared", type = "choice", label = "Weapons back after",
      desc = "How long after your last cast your weapons return to the hands they were in. They also return when you mount.",
      default = 30, options = { { 15, "15 s" }, { 30, "30 s" }, { 60, "1 min" }, { 120, "2 min" }, { 0, "Never" } } },
    { key = "danger", pad = "shared", type = "toggle", label = "Weapons back for a fight",
      desc = "When you target an enemy or are attacked. If you are attacked with the bobber in the water, the game needs a click from you: press the weapons button, or the key you gave it in the game's key bindings.",
      default = true },
    { key = "size", type = "range", label = "Weapons button size", desc = "Shown while your weapons are in your bags.",
      default = 36, min = 24, max = 60, step = 2, unit = "px", layout = "fishing" },
  },
})

--------------------------------------------------------------------------
-- Items
--------------------------------------------------------------------------

local function isPole(item)
  if not item then return false end
  local _, _, _, _, _, classID, subclassID = C_Item.GetItemInfoInstant(item)
  return classID == Enum.ItemClass.Weapon and subclassID == Enum.ItemWeaponSubclass.Fishingpole
end

local function worn(slot) return Plain(GetInventoryItemLink("player", slot)) end

local function poleOn() return isPole(worn(MAIN)) end

local function itemString(link) return link:match("(item:[^|]+)") end

-- the same item: id, enchant, gems, suffix, unique id. What follows in a link (your level...) changes.
local function key(link)
  local parts = { strsplit(":", itemString(link), 10) }
  return table.concat(parts, ":", 1, math.min(#parts, 9))
end

local function same(a, b)
  return a ~= nil and b ~= nil and key(a) == key(b)
end

local function inBags(link)
  for _, bag in ipairs(Inventory.BAG_IDS) do
    for slot = 1, Inventory.NumSlots(bag) do
      if same(Plain(C_Container.GetContainerItemLink(bag, slot)), link) then return true end
    end
  end
  return false
end

-- one you can use, then the most fishing skill, then the item level
local function better(a, b)
  if a.usable ~= b.usable then return a.usable end
  if a.bonus ~= b.bonus then return a.bonus > b.bonus end
  return a.ilvl > b.ilvl
end

local function bestPole()
  local best
  for _, bag in ipairs(Inventory.BAG_IDS) do
    for slot = 1, Inventory.NumSlots(bag) do
      local link = Plain(C_Container.GetContainerItemLink(bag, slot))
      if isPole(link) then
        local stats = C_Item.GetItemStats(link)
        local info = Inventory.ItemInfo(link)
        local p = { link = link, bonus = stats and Plain(stats.ITEM_MOD_FISHING_SHORT) or 0, ilvl = info and info.ilvl or 0,
          usable = Plain(C_PlayerInfo.CanUseItem(C_Item.GetItemInfoInstant(link))) and true or false }
        if not best or better(p, best) then best = p end
      end
    end
  end
  return best and best.link
end

-- a two-handed pole pushes the off hand into an ordinary bag slot
local function hasRoom()
  for _, bag in ipairs(Inventory.BAG_IDS) do
    local free, family = Inventory.FreeSlots(bag)
    if free > 0 and family == 0 then return true end
  end
  return false
end

--------------------------------------------------------------------------
-- State
--------------------------------------------------------------------------

local function owed() return ns.db.char.fishing end

local function isFishing(spellID)
  spellID = Plain(spellID)
  return spellID ~= nil and C_Spell.GetSpellName(spellID) == C_Spell.GetSpellName(FISHING)
end

-- (names may be secret: only whether there is one)
local function casting()
  return type((UnitCastingInfo("player"))) ~= "nil" or type((UnitChannelInfo("player"))) ~= "nil"
end

local function dead() return Plain(UnitIsDeadOrGhost("player")) and true or false end

-- one timer for the way back: a new one replaces the old, a cast stops it
function M:Later(seconds)
  local id = (self.timer or 0) + 1
  self.timer = id
  if not seconds then return end
  C_Timer.After(seconds, function()
    if self.timer == id then self:Restore() end
  end)
end

function M:StartIdle()
  local idle = self.db.idle
  self:Later(owed() and idle > 0 and idle or nil)
end

function M:Forget()
  ns.db.char.fishing = nil
  self.wanted, self.tries = nil, 0
  self:Later(nil)
  self:Refresh()
end

-- the main hand is as it was (a pole over an empty hand isn't)
local function mainBack(rec)
  local main = worn(MAIN)
  return same(main, rec.main) or (not main and not rec.main)
end

-- Look at the hands once a swap has settled: is anything still owed?
function M:Judge()
  local rec = owed()
  if not rec or poleOn() then return end
  local offWaits = rec.off and not worn(OFF) and self.tries > 0
  if not (mainBack(rec) and offWaits) then self:Forget() end
end

function M:QueueJudge()
  if self.judging then return end
  self.judging = true
  C_Timer.After(SETTLE, function()
    self.judging = nil
    self:Judge()
  end)
end

--------------------------------------------------------------------------
-- Pole on, weapons back
--------------------------------------------------------------------------

function M:Say(text)
  local now = GetTime()
  if self.said == text and now - (self.saidAt or 0) < 10 then return end
  self.said, self.saidAt = text, now
  ns:Print(text)
end

function M:PutOn()
  if InCombatLockdown() or dead() or casting() or poleOn() then return end
  local now = GetTime()
  if now < (self.busy or 0) then return end -- asked already, the answer is on its way
  local pole = bestPole()
  if not pole then return self:Say("No fishing pole in your bags.") end
  local main, off = worn(MAIN), worn(OFF)
  if off and not hasRoom() then return self:Say("Free a bag slot first: the fishing pole takes both hands.") end
  self.busy = now + SETTLE
  self.wanted, self.tries = nil, 0
  ns.db.char.fishing = (main or off) and { main = main, off = off } or nil
  C_Item.EquipItemByName(pole, MAIN)
  self:Refresh()
  self:StartIdle()
  self:QueueJudge() -- refused by the game (your level...): nothing is owed
end

-- `last`: the moment a fight starts, before the lockdown. There is no second try.
function M:Restore(last)
  local rec = owed()
  if not rec then return end
  if InCombatLockdown() then return end -- PLAYER_REGEN_ENABLED comes back here
  if dead() then return self:Later(5) end
  if casting() then
    self.wanted = true
    return self:Later(1)
  end
  local back = mainBack(rec)
  if not back and not poleOn() then return self:Judge() end -- something of yours is there

  for _, link in pairs({ main = not back and rec.main or nil, off = rec.off }) do
    if not inBags(link) then
      self:Say(link .. " is not in your bags any more: your weapons stay as they are.")
      return self:Forget()
    end
  end

  self.tries = self.tries + 1
  if self.tries > MAX_TRIES then
    self.tries = 0
    self:Later(nil)
    return self:Say("Your weapons could not be put back. Is there a free bag slot?")
  end
  if rec.main and not back then C_Item.EquipItemByName(rec.main, MAIN) end
  -- two copies of one weapon: the second is asked for when the first is on
  if rec.off and (last or back or not same(rec.main, rec.off)) then C_Item.EquipItemByName(rec.off, OFF) end
  self:Later(SETTLE + 0.1) -- a last look; Judge has dropped the record by then if all is well
  self:QueueJudge()
end

--------------------------------------------------------------------------
-- The weapons button: a click works in a fight and with the bobber out
--------------------------------------------------------------------------

local function onEnter(self)
  local binding = GetBindingKey("CLICK ShardsFishingButton1:LeftButton")
  ns.Hint:Show(self, "Weapons back", "Stops fishing and puts your weapons on, in a fight too"
    .. (binding and ("\nKey: " .. GetBindingText(binding)) or "\nGive it a key in the game's key bindings"))
end

function M:BuildButton()
  local holder = CreateFrame("Frame", nil, UIParent)
  holder:SetFrameStrata("MEDIUM")
  holder:SetSize(self.db.size, self.db.size)
  self.holder = holder

  local b = CreateFrame("Button", "ShardsFishingButton1", holder, "SecureActionButtonTemplate")
  b:SetAllPoints()
  b:RegisterForClicks("AnyUp", "AnyDown") -- key bindings press on key down
  b.icon = b:CreateTexture(nil, "ARTWORK")
  b.icon:SetAllPoints()
  b.icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
  Theme:CreateShadow(b, 2, false)
  ns.Look:Icon(b, self.db.size)
  b:SetScript("OnEnter", onEnter)
  b:SetScript("OnLeave", function(f) ns.Hint:Hide(f) end)
  b:HookScript("OnHide", function(f) ns.Hint:Hide(f) end)
  b:SetScript("PostClick", function() -- what the click left undone, if anything
    if not owed() then return end
    self.tries = 1
    self:Later(SETTLE + 0.1)
  end)
  b:Hide()
  self.button = b

  local y = -(DEFAULT_TOP[ns.Input:Layout()] or DEFAULT_TOP.desktop)
  ns.Movers:Register(holder, "fishing", "Weapons back", { "TOP", "TOP", 0, y })
end

local function macroText(rec)
  local lines = { "/stopcasting [channeling:" .. C_Spell.GetSpellName(FISHING) .. "]" }
  if rec.main then table.insert(lines, "/equipslot " .. MAIN .. " " .. itemString(rec.main)) end
  if rec.off then table.insert(lines, "/equipslot " .. OFF .. " " .. itemString(rec.off)) end
  return table.concat(lines, "\n")
end

-- The button follows what is owed. Its attributes can't change in a fight, but there the
-- state driver still hides it as soon as the pole is off.
function M:Refresh()
  if InCombatLockdown() then
    if not self.refreshQueued then
      self.refreshQueued = true
      ns:RunAfterCombat(function()
        self.refreshQueued = nil
        self:Refresh()
      end)
    end
    return
  end
  local b, rec = self.button, owed()
  if not b then return end
  if rec then
    b:SetAttribute("type", "macro")
    b:SetAttribute("macrotext", macroText(rec))
    b.icon:SetTexture(C_Item.GetItemIconByID(rec.main or rec.off))
    local kind = C_Item.GetItemSubClassInfo(Enum.ItemClass.Weapon, Enum.ItemWeaponSubclass.Fishingpole)
    RegisterStateDriver(b, "visibility", kind and ("[equipped:" .. kind .. "] show; hide") or "show")
  else
    b:SetAttribute("type", nil)
    b:SetAttribute("macrotext", nil)
    UnregisterStateDriver(b, "visibility")
    b:Hide()
  end
end

--------------------------------------------------------------------------
-- Events
--------------------------------------------------------------------------

function M:OnCastFailed(_, _, _, spellID)
  if isFishing(spellID) then self:PutOn() end
end

-- the same refusal as the red line on screen names the pole ("Must have a Fishing Pole equipped")
function M:OnError(_, _, message)
  message = Plain(message)
  local kind = C_Item.GetItemSubClassInfo(Enum.ItemClass.Weapon, Enum.ItemWeaponSubclass.Fishingpole)
  if message and kind and message:find(kind, 1, true) then self:PutOn() end
end

function M:OnChannel(event, _, _, spellID)
  if not isFishing(spellID) or not owed() then return end
  if event == "UNIT_SPELLCAST_CHANNEL_START" then
    self.wanted, self.tries = nil, 0
    self:Later(nil) -- still fishing
  elseif self.wanted then
    self:Later(0.3)
  else
    self:StartIdle()
  end
end

function M:OnTarget()
  if self.db.danger and owed() and ns.Compat.Attackable("target") and not Plain(UnitIsDeadOrGhost("target")) then
    self:Restore()
  end
end

function M:OnMount()
  if IsMounted() then self:Restore() end
end

function M:OnCombat(event)
  if not owed() then return end
  if event == "PLAYER_REGEN_ENABLED" then
    if self.db.danger or self.tries > 0 then self:Restore() else self:StartIdle() end
  elseif self.db.danger and not casting() then
    self:Restore(true)
  end
end

function M:OnEquipment(_, slot)
  if (slot == MAIN or slot == OFF) and owed() then self:QueueJudge() end
end

function M:OnEnable()
  self.tries = 0
  self:BuildButton()
  self:RegisterUnitEvent("UNIT_SPELLCAST_FAILED", "player", "OnCastFailed")
  self:RegisterUnitEvent("UNIT_SPELLCAST_CHANNEL_START", "player", "OnChannel")
  self:RegisterUnitEvent("UNIT_SPELLCAST_CHANNEL_STOP", "player", "OnChannel")
  self:RegisterEvent("UI_ERROR_MESSAGE", "OnError")
  self:RegisterEvent("PLAYER_TARGET_CHANGED", "OnTarget")
  self:RegisterEvent("PLAYER_MOUNT_DISPLAY_CHANGED", "OnMount")
  self:RegisterEvent("PLAYER_REGEN_DISABLED", "OnCombat")
  self:RegisterEvent("PLAYER_REGEN_ENABLED", "OnCombat")
  self:RegisterEvent("PLAYER_EQUIPMENT_CHANGED", "OnEquipment")
  self:Refresh()
  -- the pole was on at the last logout or /reload
  C_Timer.After(3, function()
    self:Judge()
    if owed() and not casting() then self:StartIdle() end
  end)
end

function M:OnSettingChanged(key)
  if key == "size" then
    ns:RunAfterCombat(function()
      self.holder:SetSize(self.db.size, self.db.size)
      ns.Movers:UpdateSize("fishing")
    end)
  elseif key == "idle" and not casting() then
    self:StartIdle()
  end
end
