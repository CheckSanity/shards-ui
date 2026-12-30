local ns = Shards -- the core's namespace (this file is part of a load-on-demand pack)

-- Chat bubbles (say, yell, party, NPC speech) in the Shards look: a
-- dark see-through plate behind the text (void charcoal at ~72%, a touch
-- lighter at the top, 1 px top highlight, e2 shadow), a small tail in the
-- plate's colour, Inter with a 1 px dark shadow, and a short fade + grow
-- when a bubble appears instead of popping in.
--
-- Longer on screen: the game decides when a bubble goes and offers no way to
-- change it, so each bubble is drawn as our own card that follows the game's
-- bubble while it shows. When the game hides it, the card pins itself to the
-- speaker's nameplate (the only on-screen position addons get for a unit;
-- the speaker found by the message text, never by measuring: plates are restricted), stays "Linger"
-- seconds, then fades out. No plate (friendly plates off, out of range) or
-- the plate goes away: a quick fade instead, never a card left floating.
--
-- Open world only: inside instances the game makes bubbles forbidden, so
-- addons can't touch them (GetAllChatBubbles(false) leaves them out); there
-- they keep Blizzard's art but still get our font (ChatBubbleFont is shared).
--
-- Bubbles are pooled by the game and made just after the chat event, so we
-- scan for a few frames after each speech event and dress new ones once.

local Theme, Skin = ns.Theme, ns.Skin
local IsSecret, Plain = ns.Compat.IsSecret, ns.Compat.Plain

local M = ns:NewModule("ChatBubbles", {
  settings = {
    { section = "Bubbles", pad = "follow" },
    { key = "linger", type = "range", label = "Linger", unit = "s", min = 0, max = 8, step = 1, default = 4,
      desc = "Seconds a bubble stays over the speaker's nameplate after the game drops it. 0: it fades at once." },
    { key = "mine", type = "toggle", label = "My own bubbles", default = false,
      desc = "Show a bubble over your own character when you speak. Off: your lines only go to the chat window. Inside instances the game owns the bubbles, so yours still show there." },
  },
})

local PAD_X, PAD_Y = 10, 7   -- plate around the text
local TAIL_W, TAIL_H = 12, 6 -- points down, centred under the plate
local FONT_SIZE = 13
local BG_ALPHA = 0.72       -- plate opacity (bottom; the top is a touch more)
local SCAN_FOR = 0.5         -- seconds of scanning after a speech event
local FADE_IN = 0.16
local FADE_OUT = 0.6
local FADE_QUICK = 0.25      -- no plate to follow
local LIFT = 4               -- above the speaker's nameplate while lingering

local EVENTS = {
  "CHAT_MSG_SAY", "CHAT_MSG_YELL",
  "CHAT_MSG_PARTY", "CHAT_MSG_PARTY_LEADER", "CHAT_MSG_RAID", "CHAT_MSG_RAID_LEADER",
  "CHAT_MSG_MONSTER_SAY", "CHAT_MSG_MONSTER_YELL", "CHAT_MSG_MONSTER_PARTY",
}

--------------------------------------------------------------------------
-- Font
--------------------------------------------------------------------------

local function styleFont(fs)
  local path = Theme:Font("medium")
  if not path then return end
  pcall(fs.SetFont, fs, path, FONT_SIZE, "")
  fs:SetShadowColor(0, 0, 0, 0.75)
  fs:SetShadowOffset(1, -1)
end

--------------------------------------------------------------------------
-- The game's bubble
--------------------------------------------------------------------------

-- the frame holding the text: the template child on newer clients, the
-- bubble itself on older ones (art and text as its own regions)
local function partsOf(bubble)
  for _, child in ipairs({ bubble:GetChildren() }) do
    if not (child.IsForbidden and child:IsForbidden()) and child.String then
      return child, child.String
    end
  end
  for _, region in ipairs({ bubble:GetRegions() }) do
    if region:IsObjectType("FontString") then return bubble, region end
  end
end

-- Blizzard's art and text off, by alpha (the game's own SetBackdrop* /
-- SetText calls keep working, and its text still sizes the bubble)
local function hideGame(holder, text)
  for _, region in ipairs({ holder:GetRegions() }) do
    if region:IsObjectType("Texture") then region:SetAlpha(0) end
  end
  if holder.NineSlice then Skin:Strip(holder.NineSlice) end
  if holder.Tail then holder.Tail:SetAlpha(0) end
  text:SetAlpha(0)
end

--------------------------------------------------------------------------
-- Our card
--------------------------------------------------------------------------

local function buildCard(holder)
  local card = CreateFrame("Frame", nil, WorldFrame)
  card:Hide()

  local bg = card:CreateTexture(nil, "BACKGROUND")
  bg:SetAllPoints()
  local tail = card:CreateTexture(nil, "BACKGROUND")
  tail:SetSize(TAIL_W, TAIL_H)
  tail:SetPoint("TOP", card, "BOTTOM", 0, 0)
  -- a triangle from the quad: both bottom corners pulled to the centre
  -- (no texture art needed); without vertex offsets, no tail
  local triangle = tail.SetVertexOffset
    and pcall(tail.SetVertexOffset, tail, 2, TAIL_W / 2, 0)
    and pcall(tail.SetVertexOffset, tail, 4, -TAIL_W / 2, 0)
  if not triangle then tail:Hide() end
  local top = card:CreateTexture(nil, "BORDER")
  top:SetPoint("TOPLEFT", 1, 0)
  top:SetPoint("TOPRIGHT", -1, 0)
  top:SetHeight(1)

  Theme:Paint(bg, function()
    -- darker than the tooltip glass and see-through: the world shows a
    -- little behind the speech
    local r, g, b = Theme:Color("void")
    bg:SetTexture(Theme.media.flat)
    if not (CreateColor and bg.SetGradient and pcall(bg.SetGradient, bg, "VERTICAL",
        CreateColor(r, g, b, BG_ALPHA), CreateColor(r + 0.03, g + 0.03, b + 0.03, BG_ALPHA + 0.04))) then
      bg:SetColorTexture(r, g, b, BG_ALPHA + 0.02)
    end
    tail:SetColorTexture(r, g, b, BG_ALPHA) -- the plate's bottom colour
    top:SetColorTexture(1, 1, 1, 0.06)
  end)
  Theme:CreateShadow(card, 2, false) -- outside the plate only; no skin's rim: it would cut the tail off

  -- our copy of the text: same font and size as the game's, so it wraps
  -- the same inside the same box
  card.text = card:CreateFontString(nil, "OVERLAY")
  styleFont(card.text)
  card.text:SetPoint("TOPLEFT", PAD_X, -PAD_Y)
  card.text:SetPoint("BOTTOMRIGHT", -PAD_X, PAD_Y)
  card.text:SetJustifyH("CENTER")
  card.text:SetJustifyV("MIDDLE")
  card.text:SetWordWrap(true)

  -- entrance: fade in while growing from 94% at the tail, eased out
  local enter = card:CreateAnimationGroup()
  local fade = enter:CreateAnimation("Alpha")
  fade:SetFromAlpha(0)
  fade:SetToAlpha(1)
  fade:SetDuration(FADE_IN)
  fade:SetSmoothing("OUT")
  local grow = enter:CreateAnimation("Scale")
  if grow.SetScaleFrom then
    grow:SetScaleFrom(0.94, 0.94)
    grow:SetScaleTo(1, 1)
    grow:SetOrigin("BOTTOM", 0, 0)
    grow:SetDuration(FADE_IN)
    grow:SetSmoothing("OUT")
  end
  card.enter = enter

  -- linger: hold, then fade out and hide
  local leave = card:CreateAnimationGroup()
  local out = leave:CreateAnimation("Alpha")
  out:SetFromAlpha(1)
  out:SetToAlpha(0)
  out:SetSmoothing("IN")
  leave:SetScript("OnFinished", function() card:Hide() end)
  card.leave, card.out = leave, out

  return card
end

--------------------------------------------------------------------------
-- Who said it
--------------------------------------------------------------------------

-- recent speech by its text: { name, guid, time }. A bubble shows the
-- message as it was said, so its text finds its speaker. Secret text (or a
-- secret sender) is never compared: that bubble just won't linger.
local recent = {}
local REMEMBER = 30 -- seconds

local function heard(_, _, message, sender, ...)
  if IsSecret(message) or IsSecret(sender) or type(message) ~= "string" then return end
  local now = GetTime()
  for text, s in pairs(recent) do
    if now - s.time > REMEMBER then recent[text] = nil end
  end
  local guid = select(10, ...) -- the event's 12th argument
  if IsSecret(guid) or type(guid) ~= "string" or guid == "" then guid = nil end
  recent[message] = { name = type(sender) == "string" and sender:match("^[^%-]+") or nil, guid = guid, time = now }
end

local function speakerOf(text)
  local said = text:GetText()
  if IsSecret(said) or type(said) ~= "string" then return nil end
  return recent[said]
end

-- the speaker is you and your own bubbles are off
local function hiddenSpeaker(speaker)
  if not speaker or (M.db and M.db.mine) then return false end
  if speaker.guid then return speaker.guid == Plain(UnitGUID("player")) end
  return speaker.name ~= nil and speaker.name == Plain(UnitName("player"))
end

--------------------------------------------------------------------------
-- Following the card
--------------------------------------------------------------------------

-- the text and its colour from the game's string (passed straight through,
-- so secret text is fine), and who said it
local function copyText(card, text)
  card.text:SetText(text:GetText())
  -- colour only: the game may run its own fades through the text's alpha
  local r, g, b = text:GetTextColor()
  card.text:SetTextColor(r, g, b, 1)
  card.speaker = speakerOf(text)
end

-- fade out after delay seconds, then hide
local function fadeOut(card, delay, duration)
  card.enter:Stop()
  card.leave:Stop()
  card.out:SetStartDelay(delay)
  card.out:SetDuration(duration)
  card.leave:Play()
end

-- cards pinned to a nameplate, by the plate's unit token
local pinned = {}

local function unpin(card)
  if card.pinUnit and pinned[card.pinUnit] == card then pinned[card.pinUnit] = nil end
  card.pinUnit = nil
end

local function plateUnit(plate)
  local unit = plate.namePlateUnitToken or (plate.UnitFrame and plate.UnitFrame.unit)
  if type(unit) == "string" and not IsSecret(unit) then return unit end
end

-- the speaker's nameplate, by GUID (players, most NPCs) or else by name.
-- Nameplates are restricted: addons may anchor to them but never measure
-- them (GetCenter / GetTop throw), so nothing here reads a position
local function speakerPlate(speaker)
  if not (speaker and C_NamePlate and C_NamePlate.GetNamePlates) then return end
  for _, plate in ipairs(C_NamePlate.GetNamePlates(false) or {}) do
    local unit = not (plate.IsForbidden and plate:IsForbidden()) and plateUnit(plate)
    if unit then
      if speaker.guid then
        if Plain(UnitGUID(unit)) == speaker.guid then return plate, unit end
      elseif speaker.name and Plain(UnitName(unit)) == speaker.name then
        return plate, unit
      end
    end
  end
end

-- follow the game's bubble: around its (invisible) text
local function attach(card, holder, text)
  unpin(card)
  card.leave:Stop()
  card:ClearAllPoints()
  card:SetPoint("TOPLEFT", text, "TOPLEFT", -PAD_X, PAD_Y)
  card:SetPoint("BOTTOMRIGHT", text, "BOTTOMRIGHT", PAD_X, -PAD_Y)
  card:SetFrameStrata(holder:GetFrameStrata())
  card:SetFrameLevel(holder:GetFrameLevel() + 2)
  card:SetAlpha(1)
  -- the game fills in and changes the text from the engine, after OnShow
  -- and without calling SetText from Lua (so no hook sees it): copy it
  -- every frame while the game's bubble shows
  -- your own line (when those are off): the game's bubble stays invisible
  -- and no card shows, so nothing lingers either
  copyText(card, text)
  if hiddenSpeaker(card.speaker) then card:Hide() return end
  card:SetScript("OnUpdate", function()
    copyText(card, text)
    if hiddenSpeaker(card.speaker) then card:Hide() end -- text came in after OnShow
  end)
  card:Show()
  card.enter:Stop()
  card.enter:Play()
end

-- ride the speaker's plate; false when there is none to ride
local function pin(card, text)
  local plate, unit = speakerPlate(card.speaker or speakerOf(text)) -- shown before the event: look again
  if not plate then return false end
  -- the size from the game's text (the card itself is never measured once
  -- it may hang off a restricted plate)
  local w, h = Plain(text:GetWidth()), Plain(text:GetHeight())
  if not (w and h) or w <= 0 or h <= 0 then return false end
  card:ClearAllPoints()
  card:SetPoint("BOTTOM", plate, "TOP", 0, LIFT)
  card:SetSize(w + PAD_X * 2, h + PAD_Y * 2)
  local old = pinned[unit]
  if old and old ~= card then
    unpin(old)
    fadeOut(old, 0, FADE_QUICK) -- an older line from the same speaker
  end
  card.pinUnit = unit
  pinned[unit] = card
  return true
end

-- the game hid its bubble: ride the speaker's nameplate, linger, fade;
-- no plate (or anything going wrong): a quick fade where it is, so a card
-- is never left on screen
local function detach(card, text)
  card:SetScript("OnUpdate", nil) -- keep the last text from here on
  if not card:IsShown() then return end
  local linger = M.db and M.db.linger or 4 -- extra seconds after the game hides it
  local ok, pinnedOk = false, false
  if linger > 0 then ok, pinnedOk = pcall(pin, card, text) end
  if ok and pinnedOk then
    fadeOut(card, linger, FADE_OUT)
  else
    unpin(card)
    fadeOut(card, 0, FADE_QUICK)
  end
end

-- a pinned card's plate went away (out of range, died, recycled for
-- another unit): fade it out before it could ride someone else
local function plateRemoved(_, _, unit)
  local card = unit and pinned[unit]
  if not card then return end
  unpin(card)
  fadeOut(card, 0, FADE_QUICK)
end

local dressed = setmetatable({}, { __mode = "k" })

local function dress(bubble)
  local holder, text = partsOf(bubble)
  if not holder then return end
  dressed[bubble] = true
  styleFont(text)
  local card = buildCard(holder)
  card:SetScript("OnHide", unpin) -- faded out: free its plate

  local function show()
    hideGame(holder, text) -- pooled: the game may have touched its art again
    attach(card, holder, text)
  end
  holder:HookScript("OnShow", function() ns:SafeCall("Skin:chatBubbles", show) end)
  holder:HookScript("OnHide", function() ns:SafeCall("Skin:chatBubbles", detach, card, text) end)

  if holder:IsVisible() then show() end -- already on screen when we find it
end

--------------------------------------------------------------------------
-- Finding bubbles
--------------------------------------------------------------------------

function M:OnEnable()
  -- runs at login (or at once if the module is enabled later)
  Skin:Register("chatBubbles", "Chat bubbles", function() return M:Setup() end)
end

function M:Setup()
  local bubbles = C_ChatBubbles and C_ChatBubbles.GetAllChatBubbles
  if not bubbles then return end

  -- every bubble, forbidden ones included, reads its text through this
  local font = _G.ChatBubbleFont
  if font and font.SetFont then styleFont(font) end

  local scanner = CreateFrame("Frame")
  scanner:Hide()
  local left = 0
  scanner:SetScript("OnUpdate", function(self, elapsed)
    for _, bubble in pairs(bubbles(false) or {}) do
      if not dressed[bubble] and not (bubble.IsForbidden and bubble:IsForbidden()) then
        ns:SafeCall("Skin:chatBubbles", dress, bubble)
      end
    end
    left = left - elapsed
    if left <= 0 then self:Hide() end
  end)

  local function wake(...)
    heard(...)
    left = SCAN_FOR
    scanner:Show()
  end
  for _, event in ipairs(EVENTS) do
    ns:RegisterEvent(event, scanner, wake)
  end
  ns:RegisterEvent("NAME_PLATE_UNIT_REMOVED", scanner, plateRemoved)
end
