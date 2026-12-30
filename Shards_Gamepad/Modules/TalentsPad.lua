local ns = Shards -- the core's namespace (this file is part of a load-on-demand pack)
if not ns.Input:IsPad() or not ns.TalentsSkin then return end

-- The talents with a gamepad (the base: Talents.lua, its modern window). Blizzard's own
-- bindings do the work, so points are spent and applied by its untainted code: D-pad, left
-- stick from tree to tree, A adds a point, Y takes it back (held: undoes all), X held
-- applies, LB / RB the two specs, B closes. Ours: the focus marker, the hint bar, the
-- tooltip's pad words, and no search.

local T = ns.TalentsSkin
local Plain = ns.Compat.Plain

-- unseen and out of its navigation, never hidden: Blizzard's gamepad code watches these,
-- a Hide() of ours would run it tainted (the Legacy window uses it too)
function T:Away(f)
  ns.Pad:Quiet(f)
  if f.EnableMouse then f:EnableMouse(false) end
  if not (f.smartNavigationIgnored or f.smartNavigationIgnoredDontPropagate) then ns.Pad:Ignore(f) end
end

-- With a gamepad. What the buttons do is read from what Blizzard already worked
-- out (fields, shown / enabled), never by calling its talent functions: those fill
-- its caches, and ours would taint them.
local function setup(f, tf)
  local TALENT = "ButtonContext_ClassTalent"
  local STATES = _G.TalentButtonUtil and _G.TalentButtonUtil.BaseVisualState or {}
  local system, activate = tf.TabSystem, tf.ActiveSpec and tf.ActiveSpec.ActivateButton
  local function shown(x) return x ~= nil and x:IsVisible() and true or false end
  -- your own talents (no spec tabs while inspecting), of the spec you play
  local function mine() return shown(system) and not shown(activate) end
  local function twoSpecs() return shown(system) and GetNumSpecGroups ~= nil and (Plain(GetNumSpecGroups()) or 1) > 1 end

  local function canAdd(b) return mine() and STATES.Selectable ~= nil and b.visualState == STATES.Selectable end
  local function canRemove(b)
    local info = b.nodeInfo
    if not (mine() and info and Plain(info.canRefundRank)) then return false end
    return (Plain(info.ranksPurchased) or 0) > 0
  end

  -- LB / RB by the spec tabs, small like on every window of ours; Blizzard's big
  -- ones and those of the search we took out go
  for _, key in ipairs({ "GamepadPrimaryTabIcon", "GamepadSecondaryTabIcon", "SearchBoxIcon", "SettingsTopFaceIcon" }) do
    ns.Pad:Quiet(tf[key])
  end
  local lb, rb
  local first = system and system.tabs and system.tabs[1]
  if first then
    lb, rb = ns.Pad:Glyph(system, "PADLSHOULDER"), ns.Pad:Glyph(system, "PADRSHOULDER")
    lb:SetPoint("RIGHT", first, "LEFT", -4, 0)
    rb:SetPoint("LEFT", system.tabs[#system.tabs], "RIGHT", 4, 0)
  end

  local function hints(cur)
    local two = twoSpecs()
    if lb then lb:SetShown(two); rb:SetShown(two) end
    local h = { PAD1 = false }
    if two then h.PADLSHOULDER, h.PADRSHOULDER = "", "Spec" end
    if shown(tf.ApplyButton) and tf.ApplyButton:IsEnabled() then h.PAD3 = "Apply (hold)" end
    local undo = shown(tf.UndoButton)
    if cur and cur.buttonContext == TALENT then
      if canAdd(cur) then h.PAD1 = "Add point" end
      if canRemove(cur) then h.PAD4 = undo and "Remove point (hold: undo all)" or "Remove point" end
    elseif cur then
      h.PAD1 = cur == activate and "Activate spec" or cur == tf.ResetButton and "Reset talents" or "Select"
    end
    if undo and not h.PAD4 then h.PAD4 = "Undo all (hold)" end
    return h
  end

  local function nothing() end
  local keys = { PADBACK = nothing, PADFORWARD = nothing } -- Blizzard's: type in the search, its filter menu
  ns.Pad:Attach(f, {
    drive = "blizzard",
    when = function() return tf:IsVisible() end,
    footer = "classTalentsFrameFooter",
    hints = hints,
    keys = keys,
  })

  -- the left stick, up from the last tree, lands on the search box (unseen here):
  -- back to the talent it came from
  local watch = CreateFrame("Frame", nil, tf)
  local last, before
  watch:SetScript("OnUpdate", function()
    local cur = ns.Pad:NavButton()
    if cur == before then return end
    before = cur
    if not cur then return end
    if cur.buttonContext == TALENT then
      last = cur
    elseif cur == tf.SearchBox and last and last:IsVisible() then
      ns.Pad:FocusButton(f, last)
    end
  end)

  T:PadWords(tf, canAdd, canRemove)
end

-- The talent tooltip's "Click to learn", "Right-click to unlearn" in the pad's
-- words, for the talents of one frame (the Legacy trees use it too)
function T:PadWords(tf, canAdd, canRemove)
  local ours, extra = {}, {}
  for _, key in ipairs({ "PURCHASE", "REFUND" }) do
    local s = _G["TALENT_BUTTON_TOOLTIP_" .. key .. "_INSTRUCTIONS"]
    if s then ours[s] = true end
  end
  for _, key in ipairs({ "REPURCHASE", "CLEAR_REPURCHASE", "QUICK_ASSIGN" }) do -- Shift / Ctrl clicks
    local s = _G["TALENT_BUTTON_TOOLTIP_" .. key .. "_INSTRUCTIONS"]
    if s then extra[s] = true end
  end
  local function words(_, b, tip)
    if not (b and tip and b.talentFrame == tf and ns.Pad:Live()) or not tip.GetName or not tip:GetName() then return end
    local parts = {}
    local function add(key, label) parts[#parts + 1] = ns.Gamepad:GlyphMarkup(key, 20, 12) .. " " .. label end
    if canAdd(b) then add("PAD1", "Add point") end
    if canRemove(b) then add("PAD4", "Remove point") end
    local changed = false
    for i = 1, tip:NumLines() do
      local fs = _G[tip:GetName() .. "TextLeft" .. i]
      local t = fs and T.PlainText(fs)
      if t and ours[t] then
        fs:SetText(table.concat(parts, "    "))
        changed = true
      elseif t and extra[t] then
        fs:SetText("")
        changed = true
      end
    end
    if changed then tip:Show() end -- its size again
  end
  if EventRegistry then
    EventRegistry:RegisterCallback("TalentDisplay.TooltipCreated", function(...)
      ns:SafeCall("Talents:tooltip", words, ...)
    end, ours) -- (the owner: any table of this frame's own)
  end
end

function T:Dressed(f, tf) ns:SafeCall("Talents:pad", setup, f, tf) end
