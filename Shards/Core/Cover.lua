local addonName, ns = ...

-- A window of ours over Blizzard's, with a switch between the two (an icon beside the close
-- button of each). Blizzard's stays as it is under ours: unseen and without the mouse, nothing
-- of it restyled, so ours can be taken off at any time (addons may hang their parts on it).
-- Not saved: closed, the window goes back to ours. With a gamepad a key switches instead of the
-- icons (Shards_Gamepad/Core/Switch.lua).
--
--   local c = ns.Cover:New({ frame = Blizzard's window, ui = ours, apply = function(stock) end })
--   c:Close(x, y)     our cross in ui's top right corner; Blizzard's close button does the work
--   c:Icons()         the two icons of the switch
--   c:Lay() c:Lift()  Blizzard's parts away / back as they were (for a window with no such code)
--   c:SetStock(on)    apply() shows one and hides the other. In a fight: once it ends
--   c:Bar()           no going to Blizzard's any more
--   c:Parts()         Blizzard's children in it, without ours
--   c.stock           Blizzard's is up
--   c.own[frame]      ours, or the close button: not to be covered
--
-- Options: root (what is covered, default frame); hide (children hidden too, for lists that
-- would still take clicks; never where Blizzard casts from: it taints); keep(child) true: one
-- that stands in ours now, left alone.

local Cover = {}
Cover.__index = Cover
ns.Cover = Cover

function Cover:New(o)
  local c = setmetatable({
    frame = o.frame, root = o.root or o.frame, ui = o.ui, apply = o.apply, hide = o.hide, keep = o.keep,
    own = { [o.ui] = true },
    alphas = {}, -- [region or frame] = its alpha before
    heard = {},  -- [frame] = the mouse it had before
    want = {},   -- [child] = shown, as Blizzard wants it (hide only)
  }, Cover)
  o.frame:HookScript("OnHide", function()
    C_Timer.After(0, function() -- closed, not hidden and shown again by Blizzard
      if not o.frame:IsShown() and (c.stock or c.later) then c:SetStock(false) end
    end)
  end)
  return c
end

--------------------------------------------------------------------------
-- Blizzard's parts
--------------------------------------------------------------------------

function Cover:Quiet(f)
  if not (InCombatLockdown() and f:IsProtected()) then
    local click, motion, wheel = f:IsMouseClickEnabled(), f:IsMouseMotionEnabled(), f:IsMouseWheelEnabled()
    if click or motion or wheel then
      local was = self.heard[f] or {} -- (Blizzard may have given back a part of it since)
      self.heard[f] = { click or was[1] or false, motion or was[2] or false, wheel or was[3] or false }
      f:EnableMouse(false)
      f:EnableMouseWheel(false)
    end
  end
  for _, child in ipairs({ f:GetChildren() }) do self:Quiet(child) end
end

function Cover:Fade(r)
  if not self.alphas[r] then self.alphas[r] = ns.Compat.Plain(r:GetAlpha()) or 1 end
  r:SetAlpha(0)
end

-- a child kept hidden while ours is up; what Blizzard asks of it meanwhile is noted
function Cover:Away(child)
  if self.want[child] == nil then
    self.want[child] = child:IsShown()
    child:HookScript("OnShow", function(f)
      if self.stock or self.busy or (self.keep and self.keep(f)) then return end
      self.busy = true; f:Hide(); self.busy = nil
    end)
    local function note(f, shown) if not self.busy then self.want[f] = shown and true or false end end
    hooksecurefunc(child, "Show", function(f) note(f, true) end)
    hooksecurefunc(child, "Hide", function(f) note(f, false) end)
    hooksecurefunc(child, "SetShown", note)
  end
  self.busy = true; child:Hide(); self.busy = nil
end

function Cover:Parts()
  local list = {}
  for _, child in ipairs({ self.root:GetChildren() }) do
    if not self.own[child] then list[#list + 1] = child end
  end
  return list
end

-- again at any time: what Blizzard made since goes too
function Cover:Lay()
  if self.stock then return end
  for _, r in ipairs({ self.root:GetRegions() }) do self:Fade(r) end
  for _, child in ipairs(self:Parts()) do
    if not (self.keep and self.keep(child)) then
      self:Fade(child)
      self:Quiet(child)
      if self.hide and not child:IsProtected() then self:Away(child) end
    end
  end
end

function Cover:Lift()
  for r, a in pairs(self.alphas) do r:SetAlpha(a) end
  for f, was in pairs(self.heard) do
    f:SetMouseClickEnabled(was[1])
    f:SetMouseMotionEnabled(was[2])
    f:EnableMouseWheel(was[3])
  end
  wipe(self.alphas)
  wipe(self.heard)
  self.busy = true
  for child, shown in pairs(self.want) do if shown then child:Show() end end
  self.busy = nil
end

--------------------------------------------------------------------------
-- Close button and switch
--------------------------------------------------------------------------

-- Blizzard's button closes the window (from our code it would run tainted): over ours it
-- lies unseen on a cross of ours
function Cover:Close(x, y)
  local ui, b = self.ui, self.frame.CloseButton or _G[self.frame:GetName() .. "CloseButton"]
  local cross = ns.Kit:CloseButton(ui)
  cross:SetPoint("TOPRIGHT", x or -4, y or -4)
  self.cross, self.button = cross, b
  self.own[b] = true
  self.level, self.points = b:GetFrameLevel(), {}
  for i = 1, b:GetNumPoints() do self.points[i] = { b:GetPoint(i) } end
  for _, script in ipairs({ "OnEnter", "OnLeave" }) do
    b:HookScript(script, function()
      local f = not self.closeStock and cross:GetScript(script)
      if f then f(cross) end
    end)
  end
  self:PlaceClose(false)
  return cross
end

-- theirs: where Blizzard has it, and seen
function Cover:PlaceClose(theirs)
  local b = self.button
  if not b or (InCombatLockdown() and b:IsProtected()) then return end
  self.closeStock = theirs
  b:ClearAllPoints()
  if theirs then
    for _, p in ipairs(self.points) do b:SetPoint(unpack(p)) end
    b:SetFrameLevel(self.level)
  else
    b:SetPoint("CENTER", self.cross)
    b:SetFrameLevel(self.ui:GetFrameLevel() + 60)
  end
  b:SetAlpha(theirs and 1 or 0)
end

local function hint(b, title)
  b.title = title
  b:HookScript("OnEnter", function(f) ns.Hint:Show(f, f.title) end)
  b:HookScript("OnLeave", function(f) ns.Hint:Hide(f) end)
  b:HookScript("OnHide", function(f) ns.Hint:Hide(f) end)
end

-- an icon button in our look
function Cover:Icon(parent, title, onClick)
  local b = CreateFrame("Button", nil, parent)
  ns.Kit:DressSquare(b, "swap")
  b:SetScript("OnClick", onClick)
  hint(b, title)
  return b
end

function Cover:Icons()
  self.toTheirs = self:Icon(self.ui, "Blizzard's window", function() self:SetStock(true) end)
  self.toTheirs:SetPoint("RIGHT", self.cross, "LEFT", -2, 0)
  self.toTheirs:SetFrameLevel(self.cross:GetFrameLevel())
  -- on Blizzard's window, in its own look
  local b = CreateFrame("Button", nil, self.frame)
  b:SetSize(22, 22)
  b:SetNormalTexture([[Interface\Buttons\UI-SquareButton-Up]])
  b:SetPushedTexture([[Interface\Buttons\UI-SquareButton-Down]])
  b:SetHighlightTexture([[Interface\Buttons\UI-Common-MouseHilight]], "ADD")
  local icon = b:CreateTexture(nil, "OVERLAY")
  icon:SetSize(12, 12)
  icon:SetPoint("CENTER", -1, 0)
  icon:SetTexture([[Interface\AddOns\Shards\Media\Textures\Chat\swap]])
  icon:SetVertexColor(NORMAL_FONT_COLOR:GetRGB())
  hint(b, "Shards window")
  b:SetPoint("RIGHT", self.button, "LEFT", -2, 0)
  b:SetFrameLevel(self.level)
  b:SetScript("OnClick", function() self:SetStock(false) end)
  b:Hide()
  self.toOurs = b
  self.own[b] = true
end

function Cover:Bar()
  self.barred = true
  if self.toTheirs then self.toTheirs:Hide() end
end

function Cover:SetStock(on)
  if InCombatLockdown() then -- the window can hold protected buttons
    local waits = self.later ~= nil
    self.later = on
    if not waits then
      ns:RunAfterCombat(function()
        local later = self.later
        self.later = nil
        self:SetStock(later)
      end)
    end
    return
  end
  self.stock = on
  if self.toOurs then self.toOurs:SetShown(on) end
  self:PlaceClose(on)
  self.apply(on)
  ns.Windows:Layout()
end
