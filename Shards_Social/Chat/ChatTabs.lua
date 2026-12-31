local ns = Shards -- the core's namespace (this file is part of a load-on-demand pack)

-- The row of tabs when there are many. Blizzard gives each tab 60 to 90 px and scrolls by that; ours are as
-- wide as their words, so its sums cut names in half and lost tabs under our buttons. Here the row
-- is laid out from the real widths:
--   row     only whole tabs, up to our buttons on the right; the one in front is always among them
--   arrow   when some don't fit: a list of every tab, with its news. Amber when a tab out of sight has some.
--           The Combat Log gives its place in the row to the others then (unless it is in front)
-- The arrow and its list are Blizzard's own (dressed), so a tab is picked by Blizzard's code: no taint.

local M = ns:GetModule("Chat")
local Theme, Kit = ns.Theme, ns.Kit
local Plain = ns.Compat.Plain

local MORE_W = 24    -- the arrow's room
local MIN_VIEW = 40  -- the least room for the scrolling tabs
local ROW_H, LIST_PAD = 24, 4

-- room to leave in the row: before the first tab, and on the right for the copy, eye and emotes buttons
function M:TabEnds()
  local emotes = self.emoteButton and self.emoteButton:IsShown()
  return 0, 20 + 22 + (emotes and 22 or 0) + 2
end

local function tabOf(frame) return _G[frame:GetName() .. "Tab"] end

-- true when the row was laid out. Also after every pass of Blizzard's own.
function M:LayTabs()
  local dock, main, more = GeneralDockManager, _G.ChatFrame1, self.moreTabs
  if not (dock and main and more) then return end
  local scroll = dock.scrollFrame
  local left, right = Plain(dock:GetLeft()), Plain(dock:GetRight())
  local mainLeft, mainRight = Plain(main:GetLeft()), Plain(main:GetRight())
  if not (left and right and mainLeft and mainRight) then return end -- (not placed yet)

  local front = FCFDock_GetSelectedWindow(dock)
  local tabs, fixed, total = {}, 0, 0
  local selected, anchor, log
  for _, frame in ipairs(FCFDock_GetChatFrames(dock)) do
    local tab = tabOf(frame)
    local w = (Plain(tab:GetWidth()) or 0) + 1 -- (Blizzard hangs each 1 px from the last)
    if frame == _G.ChatFrame2 and frame.isStaticDocked then
      -- (hidden, it has the width Blizzard gave it: ours is the last one it was shown with)
      log = { tab = tab, w = tab.shards and tab.shards.width and tab.shards.width + 1 or w, front = frame == front }
    elseif frame.isStaticDocked then
      fixed, anchor = fixed + w, tab
    else
      tabs[#tabs + 1] = { tab = tab, w = w }
      total = total + w
      if frame == front then selected = #tabs end
    end
  end
  local before, after = self:TabEnds()
  local room = math.min(right, mainRight + 4) - left - before - after
  local over = #tabs > 0 and fixed + (log and log.w or 0) + total > room
  if over then room = room - MORE_W end
  if log then
    local shown = not over or log.front
    if shown then fixed, anchor = fixed + log.w, log.tab end
    -- (only what we hid comes back: Blizzard hides tabs too)
    if not shown then self.logHidden = true; log.tab:Hide()
    elseif self.logHidden then self.logHidden = nil; log.tab:Show() end
  elseif self.logHidden then -- taken out of the row, to a window of its own
    self.logHidden = nil
    _G.ChatFrame2Tab:Show()
  end
  more:SetShown(over)
  if #tabs == 0 then return end

  -- the tabs from `from` on that fit whole: the last one and their width
  local view = over and math.max(MIN_VIEW, room - fixed) or total
  local function fit(from)
    local w = 0
    for i = from, #tabs do
      if i > from and w + tabs[i].w > view then return i - 1, w end
      w = w + tabs[i].w
    end
    return #tabs, w
  end
  local first = math.min(self.firstTab or 1, #tabs)
  if selected then
    first = math.min(first, selected)
    while fit(first) < selected do first = first + 1 end
  end
  while first > 1 and fit(first - 1) == #tabs do first = first - 1 end -- no empty room at the end
  self.firstTab = first
  local last, width = fit(first)
  width = math.min(width, view)

  local offset = 0
  for i = 1, first - 1 do offset = offset + tabs[i].w end
  local x = before + fixed + width
  if anchor then scroll:SetPoint("LEFT", anchor, "RIGHT") else scroll:SetPoint("LEFT") end
  scroll:SetPoint("BOTTOMRIGHT", dock, "BOTTOMLEFT", x, -1)
  scroll:SetScript("OnUpdate", nil) -- Blizzard's glide to the tab in front, by its own widths
  self.tabScroll = offset
  scroll:SetHorizontalScroll(offset)

  -- on the line of our buttons
  more:ClearAllPoints()
  more:SetPoint("BOTTOMLEFT", main, "TOPLEFT", left - mainLeft + x + 2, 4)
  more.news = false
  for i, t in ipairs(tabs) do
    if (i < first or i > last) and t.tab.shards and t.tab.shards.news then more.news = true end
  end
  more:Paint()
  return true
end

--------------------------------------------------------------------------
-- The arrow and the list of every tab
--------------------------------------------------------------------------

local function dressRow(b)
  if b.shards then return b.shards end
  local s = {}
  b.shards = s
  b.glow:SetTexture(nil) -- news: the dot or the count on the right
  b.conversationIcon:SetTexture(nil)
  b.highlight:SetBlendMode("BLEND")
  Theme:Paint(b.highlight, function(t) t:SetColorTexture(Theme:Color("rowHover")) end)
  s.bar = b:CreateTexture(nil, "ARTWORK")
  s.bar:SetWidth(2)
  s.bar:SetPoint("TOPLEFT", 0, -4)
  s.bar:SetPoint("BOTTOMLEFT", 0, 4)
  Theme:Paint(s.bar, function(t) t:SetColorTexture(Theme:Color("focus")) end)
  s.news = Theme:CreateFontString(b, 10, "OVERLAY", nil, "semibold")
  s.news:SetPoint("RIGHT", -10, 0)
  s.dot = M.CreatePill(b, "OVERLAY")
  s.dot:Place({ b, "RIGHT", -15 }, { b, "RIGHT", -10 }, nil, nil, 5)
  local text = b:GetFontString()
  text:ClearAllPoints()
  text:SetPoint("LEFT", 10, 0)
  text:SetPoint("RIGHT", -30, 0)
  text:SetJustifyH("LEFT")
  text:SetWordWrap(false)
  return s
end

-- after Blizzard filled the list
function M:DressTabList(list)
  local front = FCFDock_GetSelectedWindow(GeneralDockManager)
  local width, n, prev = 130, 0, nil
  for _, b in ipairs(list.buttons) do
    if b:IsShown() then
      n = n + 1
      local s, text = dressRow(b), b:GetFontString()
      local tab = tabOf(b.chatFrame)
      local on = b.chatFrame == front
      text:SetFont(Theme:Font("medium"), Theme:TextSize(12), "")
      text:SetShadowOffset(0, 0)
      local info = ChatTypeInfo[self:TabColorType(b.chatFrame) or ""]
      if info then text:SetTextColor(info.r, info.g, info.b)
      else text:SetTextColor(Theme:Color(on and "text" or "textSecondary")) end
      s.bar:SetShown(on)
      local news = tab.shards and tab.shards.news
      local count = news and news ~= "dot"
      s.dot:SetColor(Theme:Color("warning"))
      s.dot:SetShown(news == "dot")
      s.news:SetTextColor(Theme:Color("warning"))
      s.news:SetText(count and news or "")
      width = math.max(width, math.min(220, (Plain(text:GetUnboundedStringWidth()) or 0) + 44))
      b:SetHeight(ROW_H)
      b:ClearAllPoints()
      if prev then b:SetPoint("TOPLEFT", prev, "BOTTOMLEFT") else b:SetPoint("TOPLEFT", LIST_PAD, -LIST_PAD) end
      prev = b
    end
  end
  for _, b in ipairs(list.buttons) do b:SetWidth(width) end
  list:SetSize(width + LIST_PAD * 2, n * ROW_H + LIST_PAD * 2)
end

function M:TabListOpen()
  return self.moreTabs ~= nil and self.moreTabs:IsVisible() and self.moreTabs.list:IsShown()
end

function M:SetupTabs()
  local dock = GeneralDockManager
  local b = dock and dock.overflowButton
  if not b then return end
  self.moreTabs = b
  -- the arrow; Blizzard's highlight stays where its code looks for it, with nothing to draw
  b:SetSize(20, 20)
  b:GetNormalTexture():SetTexture(nil)
  b:GetHighlightTexture():SetTexture(nil)
  b.icon = b:CreateTexture(nil, "ARTWORK")
  b.icon:SetTexture(Kit.ICONS .. "chevron")
  b.icon:SetSize(13, 13)
  b.icon:SetPoint("CENTER")
  function b:Paint() self.icon:SetVertexColor(Theme:Color(self.hover and "text" or self.news and "warning" or "textSecondary")) end
  Theme:Paint(b, b.Paint)
  b:HookScript("OnEnter", function(x)
    x.hover = true
    x:Paint()
    if not x.list:IsShown() then ns.Hint:Show(x, "All tabs") end
  end)
  b:HookScript("OnLeave", function(x)
    x.hover = false
    x:Paint()
    ns.Hint:Hide(x)
  end)
  b:HookScript("OnClick", function(x) ns.Hint:Hide(x) end)
  self:HoldAlpha(b)

  -- the list opens over the row, and a click elsewhere closes it
  local list = b.list
  list.NineSlice:SetAlpha(0)
  list.numTabs:SetAlpha(0)
  list:SetFrameStrata("DIALOG")
  list:ClearAllPoints()
  list:SetPoint("BOTTOMRIGHT", b, "TOPRIGHT", 0, 10)
  local panel = CreateFrame("Frame", nil, list, "BackdropTemplate")
  panel:SetAllPoints()
  panel:SetFrameLevel(math.max(0, list:GetFrameLevel() - 1))
  Kit:Panel(panel)
  local closer = CreateFrame("Frame", nil, list)
  closer:SetScript("OnShow", function(c) c:RegisterEvent("GLOBAL_MOUSE_DOWN") end)
  closer:SetScript("OnHide", closer.UnregisterAllEvents)
  closer:SetScript("OnEvent", function()
    if not list:IsMouseOver() and not b:IsMouseOver() then list:Hide() end
  end)
  hooksecurefunc("FCFDockOverflowList_Update", function(l) ns:SafeCall("Chat:tabList", self.DressTabList, self, l) end)

  -- pointing at the chat fades every tab in, and Blizzard's fade shows what is hidden: the Combat Log's tab
  -- came back under the others
  _G.ChatFrame2Tab:HookScript("OnShow", function(tab)
    if self.logHidden and _G.ChatFrame2.isDocked then tab:Hide() end
  end)

  -- Blizzard scrolls by its own sums: back to ours
  hooksecurefunc(dock.scrollFrame, "SetHorizontalScroll", function(scroll, x)
    if self.tabScroll and math.abs(x - self.tabScroll) > 0.01 then scroll:SetHorizontalScroll(self.tabScroll) end
  end)
  hooksecurefunc("FCFDock_UpdateTabs", function()
    ns:SafeCall("Chat:tabs", self.LayTabs, self) -- at once: a tab out of place would be seen
    self:Once("CompactTabs")
  end)
  -- a tab picked by a click, from the list or by code (Group Mode): the pill and the input's channel follow
  hooksecurefunc("FCFDock_SelectWindow", function() self:Once("TabPicked") end)
end
