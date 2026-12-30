local ns = Shards -- the core's namespace (this file is part of a load-on-demand pack)
if not ns.Input:IsPad() or not ns.FriendsWindow then return end

-- The friends window with a gamepad (the base: Skins/FriendsWindow.lua in Shards_Interface):
--
--   D-pad, left stick   the list, its groups, your status, Add friend
--   A                   invite (a group: fold it; a request: accept)
--   X                   whisper (a request: decline)
--   Y                   favorite, first in its group
--   LB / RB             the window's tabs, Blizzard's pages (groups, raid) included: there our
--                       side sleeps and Blizzard's own keys work
--
-- What the mouse does on Blizzard's unseen buttons (a tab, Add friend) a key does on them through a
-- secure button of ours, so Blizzard's code runs as its own.

local V = ns.FriendsWindow

function V:BuildSearch() end -- no typing on a pad
function V:HowTo() end       -- (the hint bar says it)

local function rowActions(r)
  local line = r.line
  if line.what == "request" then
    return {
      PAD1 = { "Accept", function() V:Answer(line, true) end },
      PAD3 = { "Decline", function() V:Answer(line, false) end },
    }
  end
  local out = {}
  if not V:NoInvite(line) then out.PAD1 = { "Invite", function() V:Invite(line, r) end } end
  if line.state ~= "off" then out.PAD3 = { "Whisper", function() V:Whisper(line) end } end
  if line.what == "friend" then
    out.PAD4 = { line.favorite and "Not a favorite" or "Favorite", function()
      BNSetFriendFavoriteFlag(line.id, not line.favorite)
    end }
  end
  return out
end

local newLine = V.NewLine
function V:NewLine(kind, parent)
  local r = newLine(self, kind, parent)
  r.padShape, r.padClip, r.padHome = "row", parent:GetParent(), "list"
  r.padInfo = true -- A only as said above
  r.padActions = rowActions
  return r
end

local newGroup = V.NewGroup
function V:NewGroup(parent)
  local g = newGroup(self, parent)
  g.padShape, g.padClip, g.padHome = "row", parent:GetParent(), "list"
  g.padActions = function(x)
    return { PAD1 = { V.folded[x.line.key] and "Open" or "Fold", function() x:Click() end } }
  end
  return g
end

function V:PadItems()
  local out = { self.ui.status }
  for _, r in ipairs(self.list.shown) do out[#out + 1] = r end
  out[#out + 1] = self.ui.add
  return out
end

-- someone first; a list of nobody: the status
function V:PadFirst()
  for _, r in ipairs(self.list.shown) do if r.line.kind ~= "group" then return r end end
  return self.list.shown[1] or self.ui.status
end

-- the tab a step from the open one that can be opened
function V:PadTab(step)
  local tabs, at = {}, nil
  for _, c in ipairs(self.ui.tabs) do
    if c:IsShown() and c.enabled then
      tabs[#tabs + 1] = c
      if c.open then at = #tabs end
    end
  end
  local c = at and tabs[at + step]
  return c and c.theirs
end

-- a secure button that presses what find() gives when it is bound (tabs are made anew; none yet
-- when the button is made)
local function presser(find)
  local b = ns.Pad.Keys.Closer(function() return find() or _G.SocialUIFrame.CloseButton end)
  return function()
    local target = find()
    if not (b and target) or InCombatLockdown() then return nil end
    b:SetAttribute("clickbutton", target)
    return b
  end
end

local function addButton()
  local f = _G.SocialUIFrame
  for _, word in pairs(V.words) do
    local page = word[3] and f[word[3]]
    if page and page:IsShown() then return page.ActionButton end
  end
  return f.FriendsList and f.FriendsList.ActionButton
end

function V:PadAttach(f)
  local ui = self.ui
  ui.status:ClearAllPoints() -- (where the search is without a pad)
  ui.status:SetPoint("TOPLEFT", ui.body, "TOPLEFT", 12, -8)
  ui.status.padHome, ui.add.padHome = "status", "add"

  self.padTabs = {}
  local function tabKey(step)
    local press = presser(function() return self:PadTab(step) end)
    self.padTabs[#self.padTabs + 1] = press
    return { always = true, match = function() return self:PadTab(step) ~= nil end, target = press }
  end
  self.walk = ns.Pad:Attach(f, {
    drive = "ours",
    ui = ui,
    items = function() return self:PadItems() end,
    first = function() return self:PadFirst() end,
    tabs = function() end, -- (past the last tab; the keys themselves are below)
    asleep = function() return not ui.body:IsShown() end,
    hints = function(_, asleep) return asleep and { PADLSHOULDER = "", PADRSHOULDER = "Tabs" } or nil end,
    covers = function()
      local out = { f.BattleNetBar, f.FriendsList, f.RecentAlliesList, f.FriendRequestsList }
      for _, c in ipairs(ui.tabs) do out[#out + 1] = c.theirs end
      return out
    end,
    closeButton = function() return f.CloseButton end,
    secure = {
      PADLSHOULDER = tabKey(-1), PADRSHOULDER = tabKey(1),
      PAD1 = { label = "Add friend", match = function(cur) return cur == ui.add end, target = presser(addButton) },
    },
  })
  -- LB and RB on the ends of the tabs
  ui.lb, ui.rb = ns.Pad:Glyph(ui, "PADLSHOULDER"), ns.Pad:Glyph(ui, "PADRSHOULDER")
end

local start = V.Start
function V:Start(f)
  -- the keys' secure buttons can't be made in a fight: until it ends the window is Blizzard's own
  ns:RunAfterCombat(function()
    start(self, f)
    self:PadAttach(f)
    self:LayTabs()
    if f:IsShown() then self.walk:Reset() end
  end)
end

local layTabs = V.LayTabs
function V:LayTabs()
  layTabs(self)
  local ui = self.ui
  local first, last = ui.tabs[1], nil
  for _, c in ipairs(ui.tabs) do if c:IsShown() then last = c end end
  if not (ui.lb and last) then return end
  -- room for LB before the first tab: the rest hang from it one after another
  local x = 30
  for _, c in ipairs(ui.tabs) do
    if c:IsShown() then
      c:ClearAllPoints()
      c:SetPoint("TOPLEFT", x, -32)
      x = x + (ns.Compat.Plain(c:GetWidth()) or 0)
    end
  end
  ui.lb:ClearAllPoints(); ui.lb:SetPoint("RIGHT", first, "LEFT", 4, 0)
  ui.rb:ClearAllPoints(); ui.rb:SetPoint("LEFT", last, "RIGHT", -4, 0)
end

function V:PageChanged()
  if not self.walk then return end
  for _, press in ipairs(self.padTabs) do press() end -- the tabs beside this one now
  self.walk:Reset()
  ns.Pad:Changed()
end
