local addonName, ns = ...

-- The window row (docs/WINDOWS.md): the windows you open and close sit side by
-- side along the top of the screen, left to right, and can't be dragged.
--
--   kind "menu"  yours: character, spellbook, professions, Legacy... (one at a
--                time: the Top strip's "One window at a time")
--   kind "npc"   the world's: vendor, trainer, mailbox, dialogue... (one at a
--                time: Blizzard's panel manager replaces each with the next)
--
-- A window opening takes the place of the window of its kind it replaces (or
-- that just closed), so nothing else moves; otherwise it goes to the right.
-- When one closes, its place is held a moment, then the row closes the gap.
--
-- Neutral: it only places the windows modules add (ns.Windows:Add). Each one
-- hangs from its own slot frame; the module pins the window to it.

local Windows = { entries = {} }
ns.Windows = Windows

local GAP = 12    -- between two windows
local HOLD = 0.25 -- seconds a closed window's place is kept for one of its kind
local START = {   -- where the row starts (top left of the first window)
  desktop = { 40, -100 },
  handheld = { 12, -48 },
}

-- Windows.closes[kind](new, old): true when showing new closes old (so new
-- can take old's place at once). NPC windows always replace each other (the
-- panel manager); menu windows when "One window at a time" says so.
Windows.closes = {
  npc = function() return true end,
}

-- a window's width in UIParent's units
-- (shardsRowView: a view of ours over a window that keeps its own size)
local function widthOf(f)
  local view = f.shardsRowView
  local w = (view and view:IsShown() and view or f):GetWidth() or 0
  local s = UIParent:GetEffectiveScale()
  return s > 0 and w * f:GetEffectiveScale() / s or w
end

local function indexOf(entries, frame)
  for i, e in ipairs(entries) do
    if e.frame == frame then return i end
  end
end

function Windows:Layout()
  if InCombatLockdown() then
    for _, e in ipairs(self.entries) do
      if e.frame.IsProtected and e.frame:IsProtected() then
        if not self.queued then
          self.queued = true
          ns:RunAfterCombat(function() self.queued = nil; self:Layout() end)
        end
        return
      end
    end
  end
  local start = START[ns.Input:Layout()] or START.desktop
  local x, y = start[1], start[2]
  local right = (UIParent:GetWidth() or 0) - 8
  for _, e in ipairs(self.entries) do
    local w = e.vacant and e.width or widthOf(e.frame)
    local left = math.floor(math.max(0, math.min(x, right - w)) + 0.5)
    -- moved only when its place changed, and never cleared first: the window
    -- and everything on it hang from this slot, and re-anchoring it while the
    -- window lays out (a show, a resize) left the window's pages without a
    -- size (0 x 0: an empty NPC dialogue, an empty Character tab)
    local slot = e.slot
    if not e.vacant and (slot.rowX ~= left or slot.rowY ~= y) then
      slot.rowX, slot.rowY = left, y
      slot:SetPoint("TOPLEFT", UIParent, "TOPLEFT", left, y)
    end
    x = left + w + GAP
  end
end

-- a window showed: its place in the row
function Windows:Shown(frame, kind)
  local entries = self.entries
  local i = indexOf(entries, frame)
  if i then
    -- already there, or back before its place was given up (Blizzard hides
    -- and shows a panel to change its area)
    entries[i].vacant, entries[i].width = nil, nil
    return self:Layout()
  end
  local entry = { frame = frame, kind = kind, slot = frame.shardsRowSlot }
  -- 1. a place held for its kind (one just closed)
  for k, e in ipairs(entries) do
    if e.vacant and e.kind == kind then
      entries[k] = entry
      return self:Layout()
    end
  end
  -- 2. the window of its kind it is about to close
  local closes = self.closes[kind]
  for k, e in ipairs(entries) do
    if e.kind == kind and closes and closes(frame, e.frame) then
      entries[k] = entry
      return self:Layout()
    end
  end
  -- 3. to the right
  table.insert(entries, entry)
  self:Layout()
end

-- a window hid: hold its place a moment, then close the gap
function Windows:Hidden(frame)
  local i = indexOf(self.entries, frame)
  if not i then return end
  local e = self.entries[i]
  e.vacant, e.width = true, widthOf(frame)
  C_Timer.After(HOLD, function()
    local k = indexOf(self.entries, frame)
    if k and self.entries[k].vacant then
      table.remove(self.entries, k)
      self:Layout()
    end
  end)
end

-- Add a window to the row. Returns its slot: a frame the row moves; anchor
-- the window's TOPLEFT to it (Skin:Pin keeps it there when Blizzard's panel
-- manager re-anchors it). kind: "menu" or "npc".
function Windows:Add(frame, kind)
  if frame.shardsRowSlot then return frame.shardsRowSlot end
  local slot = CreateFrame("Frame", nil, UIParent)
  slot:SetSize(1, 1)
  local start = START[ns.Input:Layout()] or START.desktop
  slot:SetPoint("TOPLEFT", UIParent, "TOPLEFT", start[1], start[2])
  slot.rowX, slot.rowY = start[1], start[2]
  frame.shardsRowSlot = slot
  frame.shWindow = true -- Tips: tooltips in windows open sooner
  frame:HookScript("OnShow", function(f) ns:SafeCall("Windows:shown", self.Shown, self, f, kind) end)
  frame:HookScript("OnHide", function(f) ns:SafeCall("Windows:hidden", self.Hidden, self, f) end)
  -- a new width moves the windows to its right: next frame, once the window
  -- is done laying out (never from inside its own resize), and only for a
  -- width change (a window growing taller to fit its text moves nothing)
  frame:HookScript("OnSizeChanged", function(f, w)
    w = ns.Compat.Plain(w)
    if w == f.shardsRowW then return end
    f.shardsRowW = w
    if not f:IsShown() or self.sizeQueued then return end
    self.sizeQueued = true
    C_Timer.After(0, function()
      self.sizeQueued = nil
      ns:SafeCall("Windows:size", self.Layout, self)
    end)
  end)
  if frame:IsShown() then self:Shown(frame, kind) end
  return slot
end

--------------------------------------------------------------------------
-- Closing windows (out of combat)
--------------------------------------------------------------------------

-- A Blizzard window, by a secure snippet: its own closing code runs as Blizzard's (never
-- HideUIPanel from our code: docs/GAMEPAD.md "Taint"). Its panel manager finds the empty
-- place by itself when the next panel opens (RepairUIPanelState).
local header
function Windows:SecureHide(frame)
  header = header or CreateFrame("Frame", nil, UIParent, "SecureHandlerBaseTemplate")
  SecureHandlerSetFrameRef(header, "window", frame)
  SecureHandlerExecute(header, [[ self:GetFrameRef("window"):Hide(true) ]])
end

Windows.SLOTS = { "left", "center", "right", "doublewide", "fullscreen" } -- of Blizzard's panel manager

-- Every open window: Blizzard's panels and bags, and what Escape closes (ours are there).
-- The gamepad has its own (Shards_Gamepad/Core/Combat.lua).
function Windows:CloseAll()
  if InCombatLockdown() then return end
  local list = {}
  for _, slot in ipairs(self.SLOTS) do list[#list + 1] = GetUIPanel(slot) or nil end
  for _, name in ipairs(UISpecialFrames) do list[#list + 1] = _G[name] end
  list[#list + 1] = _G.ContainerFrameCombinedBags
  for i = 1, 13 do list[#list + 1] = _G["ContainerFrame" .. i] end
  for _, f in ipairs(list) do
    if type(f) == "table" and f.IsShown and not (f.IsForbidden and f:IsForbidden()) and f:IsShown() then
      if (f:GetName() or ""):find("^Shards") then f:Hide() else ns:SafeCall("Windows:close", self.SecureHide, self, f) end
    end
  end
end

-- /shards windows: the row as it stands
function Windows:Report()
  if #self.entries == 0 then ns:Print("Window row: empty") return end
  for i, e in ipairs(self.entries) do
    local name = e.frame:GetName() or "?"
    ns:Print(("  %d. %s (%s)%s left=%s width=%d"):format(i, name, e.kind, e.vacant and " closing" or "",
      tostring(e.slot and e.slot:GetLeft() and math.floor(e.slot:GetLeft())), math.floor(widthOf(e.frame))))
    self:ReportLayers(e.frame)
  end
end

-- a window's layers: its strata and level, then each child's (the page drawn
-- over the panel, or under it; shown; alpha; size). For a window that shows
-- empty
function Windows:ReportLayers(f)
  local P = ns.Compat.Plain
  local function n(v) v = P(v); return type(v) == "number" and math.floor(v + 0.5) or "?" end
  ns:Print(("     %s level %s alpha %s scale %s"):format(tostring(f:GetFrameStrata()), tostring(f:GetFrameLevel()),
    tostring(n((f:GetEffectiveAlpha() or 0) * 100)), tostring(f:GetScale())))
  for i, c in ipairs({ f:GetChildren() }) do
    if c:IsShown() then
      local tag = (c == f.skinPanel and " PANEL") or (c == f.skinHandle and " handle") or ""
      ns:Print(("     #%d%s %s level %s alpha %s%% %sx%s visible=%s anims=%s"):format(i, tag, c:GetObjectType(),
        tostring(c:GetFrameLevel()), tostring(n((c:GetEffectiveAlpha() or 0) * 100)), tostring(n(c:GetWidth())),
        tostring(n(c:GetHeight())), tostring(c:IsVisible()), tostring(c.GetAnimationGroups and select("#", c:GetAnimationGroups()) or 0)))
      -- no size: what it hangs from
      if (P(c:GetWidth()) or 0) == 0 and c.GetNumPoints then
        for p = 1, c:GetNumPoints() do
          local pt, rel, relPt, x, y = c:GetPoint(p)
          local relName = rel and (rel == f and "window" or rel.GetName and rel:GetName()) or "nil"
          ns:Print(("        %s -> %s %s %s,%s rectValid=%s"):format(tostring(pt), tostring(relName), tostring(relPt),
            tostring(n(x)), tostring(n(y)), tostring(c.IsRectValid and c:IsRectValid())))
        end
      end
    end
  end
end

-- /shards windows <FrameName>: the layers of one window, in the row or not
function Windows:ReportFrame(name)
  local f = _G[name]
  if type(f) ~= "table" or not f.GetChildren then ns:Print("no frame " .. tostring(name)) return end
  ns:Print(name .. (f:IsShown() and "" or " (hidden)"))
  self:ReportLayers(f)
end
