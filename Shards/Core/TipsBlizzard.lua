local addonName, ns = ...

-- TipsBlizzard — Blizzard's GameTooltip as a Tips surface (Core/Tips.lua),
-- for the modules that change it (Tooltips, Item Tooltips). Nothing happens
-- until one of them calls Bridge(): the core stays neutral.
--
--   ns.Tips:Bridge(isOn)     start; isOn() says whether that module still wants it
--   ns.Tips:AddCard(card)    a Shards card drawn instead of Blizzard's tooltip
--   ns.Tips:AddFilter(fn)    fn(tip) true: this tooltip never shows (your target...)
--   ns.Tips:Resync()         settings changed: decide again for what is up
--   ns.Tips:CardFrame(tip)   the card shown for tip, if any (placement)
--
-- card: { name, priority (low first), frame (built by Draw),
--         Enabled = fn(card), Match = fn(card, tip, info) -> data or nil,
--         Draw = fn(card, data, tip) (builds, fills and shows card.frame),
--         Hovered = fn(card, tip) (optional, see Tips) }
-- info: { dataType = "unit" | "item" | ... (what the game last put in the
--         tooltip since its owner was set), world = owner is the world }
--
-- The game fills, places and shows its tooltip as always; it is only a data
-- source. It is seen only when Tips has it up (alpha 0 otherwise, and always
-- under a card), and its Show / Hide / FadeOut are reports, never decisions.
-- Shown again by the game with nothing new in it (no owner set and no data
-- since it hid: the stale lines of the last hover) it is never seen.

local Plain, IsSecret = ns.Compat.Plain, ns.Compat.IsSecret
local Tips = ns.Tips

local B = { cards = {}, filters = {}, users = {}, fresh = false, gen = 0, dataN = 0, busy = false }
local guarded = {}

local function active()
  for _, on in ipairs(B.users) do if on() then return true end end
  return false
end

-- hide one of Blizzard's tooltips ourselves (not a report)
local function hideTip(t, nextSurface)
  if not t or (nextSurface and nextSurface.tip == t) then return end
  if t:IsShown() and not t:IsForbidden() then
    B.busy = true
    local ok, err = pcall(t.Hide, t) -- busy must never stay on (the bridge would stop)
    B.busy = false
    if not ok then Tips.Trace("hide error", err) end
    if t == GameTooltip then B.fresh = false end -- what it held is over
  end
end

-- Blizzard's own tooltip as the surface
local blizz = { name = "blizzard" }
function blizz:HideNow(nextSurface) hideTip(self.tip, nextSurface) end

local function cardSurface(card)
  if card.surface then return card.surface end
  local s = { name = card.name, card = card, tip = GameTooltip }
  function s:ShowNow()
    card:Draw(self.data, self.tip)
    self.frame = card.frame
  end
  function s:HideNow(nextSurface)
    if card.frame then card.frame:Hide() end
    hideTip(self.tip, nextSurface)
  end
  if card.Hovered then
    function s:Hovered() return card:Hovered(self.tip) end
  end
  card.surface = s
  return s
end

--------------------------------------------------------------------------
-- Seen only as the surface up
--------------------------------------------------------------------------
-- The tooltip's own alpha is not enough to keep it unseen: the game puts it
-- back to 1 inside SetOwner / Show (no Lua call we can hook), and on some
-- frames draws it before we can set it again: Blizzard's tooltip blinked in
-- under every card. So while it must not be seen, what it draws is muted
-- (alpha 0 on its regions and child frames, which the game leaves alone);
-- its own alpha still carries the fade when it is the tooltip up.

local function wantAlpha()
  if not active() then return 1 end
  if not B.fresh or Tips.surface ~= blizz or not (Tips.phase == "up" or Tips.phase == "leave") then return 0 end
  return Tips.alpha
end

local muted = {}   -- [region or child] = its alpha before we muted it
local mutedOf = {} -- [tooltip] = regions counted when muted (children in mutedKids)
local mutedKids = {}
local hookedPart = {}

local function setPartAlpha(o, a)
  B.busy = true
  pcall(o.SetAlpha, o, a)
  B.busy = false
end

-- something else sets a muted part's alpha (the skin hides the border...):
-- that is what it goes back to, and it stays muted meanwhile
local function watchPart(o)
  if hookedPart[o] then return end
  hookedPart[o] = true
  hooksecurefunc(o, "SetAlpha", function(self, a)
    if B.busy or muted[self] == nil then return end
    muted[self] = Plain(a) or 1
    setPartAlpha(self, 0)
  end)
end

local function muteList(t, ...)
  for i = 1, select("#", ...) do
    local o = select(i, ...)
    if o and o.SetAlpha and muted[o] == nil then
      local a = Plain(o:GetAlpha()) or 1
      if a > 0 then -- already unseen (a hidden border): left alone
        muted[o] = a
        watchPart(o)
        setPartAlpha(o, 0)
      end
    end
  end
end

local function mute(t)
  local regions, kids = t:GetNumRegions(), t:GetNumChildren()
  if mutedOf[t] == regions and mutedKids[t] == kids then return end -- nothing new (lines, money frame...)
  mutedOf[t], mutedKids[t] = regions, kids
  muteList(t, t:GetRegions())
  muteList(t, t:GetChildren())
end

local function unmute(t)
  if not mutedOf[t] then return end
  mutedOf[t], mutedKids[t] = nil, nil
  for o, a in pairs(muted) do
    local p = o.GetParent and o:GetParent()
    if p == t then
      muted[o] = nil
      setPartAlpha(o, a)
    end
  end
end

local function apply()
  local a = wantAlpha()
  for t in pairs(guarded) do
    if not t:IsForbidden() then
      if a > 0 then unmute(t) else mute(t) end
      if math.abs((Plain(t:GetAlpha()) or 1) - a) > 0.001 then
        B.busy = true
        pcall(t.SetAlpha, t, a)
        B.busy = false
      end
    end
  end
end

local function guard(t)
  if not t or guarded[t] then return end
  guarded[t] = true
  hooksecurefunc(t, "SetAlpha", function() if not B.busy then apply() end end)
  hooksecurefunc(t, "SetOwner", function() if not B.busy then apply() end end)
  t:HookScript("OnShow", apply)
  -- and every frame it is shown: new lines come in, and it must never come
  -- back under a card
  t:HookScript("OnUpdate", apply)
end

-- the compare tooltips (what you wear, beside an item): never up under a
-- card. The game opens them for gear and fills them after they show, so
-- muting alone left one frame of them; Shift (Blizzard's view) keeps them.
local function guardCompare(t)
  if not t or guarded[t] then return end
  guard(t)
  local function check(self)
    local s = Tips.surface
    if active() and s and s.card and wantAlpha() == 0 and not IsShiftKeyDown() then hideTip(self) end
  end
  t:HookScript("OnShow", check)
  hooksecurefunc(t, "Show", check)
end

--------------------------------------------------------------------------
-- Deciding: which surface, and tell Tips
--------------------------------------------------------------------------

local function decide(t, why)
  if not B.fresh then -- stale lines shown again: never seen
    Tips.Trace("stale, kept invisible", why)
    return apply()
  end
  -- Blizzard already faded or hid this hover: its fading tooltip keeps
  -- refreshing (unit data, Show), which is not the cursor coming back. Only a
  -- new SetOwner (a new hover: gen moves on) brings it back.
  if B.endedGen == B.gen then return apply() end
  -- a scan: no anchor and never placed (it stays invisible)
  if t.GetAnchorType and t:GetAnchorType() == "ANCHOR_NONE" and t:GetNumPoints() == 0 then return apply() end
  local owner = t:GetOwner()
  local world = Tips:IsWorldOwner(owner)
  local cur = Tips.surface

  for _, f in ipairs(B.filters) do
    local ok, hide = pcall(f, t)
    if ok and hide then
      if cur and cur.tip == t then Tips:Close("filtered") end
      hideTip(t)
      return
    end
  end

  local info = { dataType = B.dataType, world = world }
  local card, data
  for _, c in ipairs(B.cards) do
    if not c.Enabled or c:Enabled() then
      local ok, d = pcall(c.Match, c, t, info)
      if ok and d then card, data = c, d; break end
      if not ok then Tips.Trace("match error", c.name, d) end
    end
  end

  -- a card's content went (a unit tooltip refreshed once the unit left):
  -- that is the end of the hover, not a reason to show Blizzard's lines
  if not card and cur and cur.card and cur.gen == B.gen and (why == "data" or why == "show") then
    return Tips:Leave(Tips.owner, "content gone")
  end

  local s = card and cardSurface(card) or blizz
  -- a new hover that no card claims (yet): the game may still be filling the
  -- tooltip (OnShow comes before the item is in it). Blizzard's own lines
  -- wait one frame, so a card that matches then shows first, not after them.
  if s == blizz and B.deferGen ~= B.gen and not (cur == blizz and Tips:IsUp(blizz)) then
    local gen = B.gen
    B.deferGen = gen
    C_Timer.After(0, function()
      if B.gen == gen then Tips:Resync("next frame") end
    end)
    return apply()
  end
  if B.lastPick ~= s or B.lastGen ~= B.gen then
    B.lastPick, B.lastGen = s, B.gen
    local first = _G[(t:GetName() or "") .. "TextLeft1"]
    local okName, ownerName = pcall(function() return owner and owner:GetName() end)
    Tips.Trace("pick", s.name, why, world and "world" or Tips:KindOf(owner), B.dataType or "-",
      tostring(Plain(t.GetAnchorType and t:GetAnchorType())), "owner=" .. tostring(okName and ownerName or "?"),
      "line1=" .. tostring(first and Plain(first:GetText())))
  end
  s.tip, s.data, s.gen = t, data, B.gen
  local kind = world and "world" or (B.dataType == "item" and "item") or Tips:KindOf(owner)
  Tips:Show(world and "world" or owner, s, { kind = kind })
  apply()
end

-- One hover makes the game call SetOwner, the data post-call, Show and
-- OnShow: decided once per frame unless something new came in (a new
-- owner, new data) or the caller forces it (keys, settings). While the mouse
-- turns the camera nothing is decided at all: units sweep past the hidden
-- cursor every frame (a field of corpses) and none of them gets a tooltip.
local SLOW_MS = 2
local function sync(t, why, force)
  if B.busy or not active() or t ~= GameTooltip or t:IsForbidden() or not t:IsShown() then return end
  if Tips:Mouselook() and Tips:IsWorldOwner(t:GetOwner()) then
    if B.looking ~= B.gen then B.looking = B.gen; Tips.Trace("mouselook, skipped") end
    return apply()
  end
  if B.dataType == "unit" and Tips:AimBlocked() and Tips:IsWorldOwner(t:GetOwner()) then return apply() end
  local now = GetTime()
  if not force and B.syncedAt == now and B.syncedGen == B.gen and B.syncedData == B.dataN then
    return apply()
  end
  B.syncedAt, B.syncedGen, B.syncedData = now, B.gen, B.dataN
  local start = debugprofilestop and debugprofilestop()
  decide(t, why)
  if start then
    local ms = debugprofilestop() - start
    if ms > SLOW_MS then Tips.Trace(("slow %.1fms"):format(ms), why, B.dataType or "-") end
  end
end

local function report(t, why)
  if B.busy or not active() then return end
  if t == GameTooltip then B.endedGen = B.gen end -- this hover is over (see sync)
  local s = Tips.surface
  if s and s.tip == t then Tips:Leave(Tips.owner, why)
  else Tips.Trace("report ignored", why, s and s.name or "none") end
end

--------------------------------------------------------------------------
-- API
--------------------------------------------------------------------------

function Tips:AddCard(card)
  for _, c in ipairs(B.cards) do if c == card then return end end
  table.insert(B.cards, card)
  table.sort(B.cards, function(a, b) return (a.priority or 50) < (b.priority or 50) end)
end

function Tips:AddFilter(fn) table.insert(B.filters, fn) end

function Tips:Resync(why)
  if GameTooltip and GameTooltip:IsShown() then sync(GameTooltip, why or "keys", true) end
end

function Tips:CardFrame(t)
  local s = self.surface
  if s and s.card and s.tip == t and s.card.frame and s.card.frame:IsShown() then return s.card.frame end
end

local DATA_TYPE -- Enum.TooltipDataType value -> "unit" / "item" / ...
local function typeName(v)
  if not DATA_TYPE then
    DATA_TYPE = {}
    for k, n in pairs(Enum and Enum.TooltipDataType or {}) do DATA_TYPE[n] = k:lower() end
  end
  return DATA_TYPE[v]
end

local function onData(t, dataType)
  if t ~= GameTooltip then
    if guarded[t] and t:IsShown() then apply() end -- a compare tooltip filled: its new lines muted at once
    return
  end
  B.fresh, B.dataType, B.dataN = true, dataType or B.dataType, B.dataN + 1
  if t:IsShown() then ns:SafeCall("Tips:sync", sync, t, "data") end
end

function Tips:Bridge(isOn)
  table.insert(B.users, isOn or function() return true end)
  if B.installed or not GameTooltip then return end
  B.installed = true
  self.bridged = true
  local tip = GameTooltip
  blizz.tip = tip
  guard(tip)
  guardCompare(_G.ShoppingTooltip1)
  guardCompare(_G.ShoppingTooltip2)
  self:OnAlpha(apply)

  hooksecurefunc(tip, "SetOwner", function(t)
    if t ~= GameTooltip then return end
    B.fresh, B.dataType, B.gen = true, nil, B.gen + 1
  end)
  tip:HookScript("OnShow", function(t) ns:SafeCall("Tips:sync", sync, t, "show") end)
  hooksecurefunc(tip, "Show", function(t) ns:SafeCall("Tips:sync", sync, t, "show") end)
  tip:HookScript("OnHide", function(t)
    if B.busy then return end
    B.fresh = false
    report(t, "Blizzard hid it")
  end)
  if tip.FadeOut then
    hooksecurefunc(tip, "FadeOut", function(t)
      report(t, "Blizzard fades it")
      -- the client draws a fading tooltip at an opacity of its own, over ours:
      -- its bare lines blinked in as the card went. Under a card it goes at
      -- once (the card fades by itself); as the tooltip up it fades as always.
      if wantAlpha() == 0 then hideTip(t) end
    end)
  end

  -- what the game put in it: a unit, an item... (refreshes included)
  if TooltipDataProcessor and TooltipDataProcessor.AddTooltipPostCall then
    local all = TooltipDataProcessor.AllTypes
    if all then
      TooltipDataProcessor.AddTooltipPostCall(all, function(t, data)
        onData(t, type(data) == "table" and typeName(data.type) or nil)
      end)
    else
      for _, v in pairs(Enum and Enum.TooltipDataType or {}) do
        TooltipDataProcessor.AddTooltipPostCall(v, function(t) onData(t, typeName(v)) end)
      end
    end
  else
    pcall(tip.HookScript, tip, "OnTooltipSetUnit", function(t) onData(t, "unit") end)
    pcall(tip.HookScript, tip, "OnTooltipSetItem", function(t) onData(t, "item") end)
    pcall(tip.HookScript, tip, "OnTooltipSetSpell", function(t) onData(t, "spell") end)
  end

  -- Alt / Shift / Ctrl change what the cards show (compact, Blizzard's view)
  local ev = CreateFrame("Frame")
  ev:RegisterEvent("MODIFIER_STATE_CHANGED")
  -- the camera stopped turning: the unit under the cursor gets its tooltip
  pcall(ev.RegisterEvent, ev, "PLAYER_STOPPED_LOOKING")
  ev:SetScript("OnEvent", function(_, event)
    Tips:Resync(event == "PLAYER_STOPPED_LOOKING" and "mouselook end" or "keys")
  end)
end
