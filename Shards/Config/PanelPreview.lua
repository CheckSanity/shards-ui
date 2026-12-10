local addonName, ns = ...

-- What the damage meter, the loot feed and the quest list do by themselves, shown and said
-- the same way: for each choice of a panel's "How it shows" row, its look at three moments.
-- The onboarding draws them as three small pictures (Config/Setup.lua). The labels are the row's own; the
-- choices here are the row's values, in the module's order.

local Theme, Kit = ns.Theme, ns.Kit
local PanelPreview = {}
ns.PanelPreview = PanelPreview

-- looks: hidden, line, toast (a drop pops up), linetoast, open, focus, title
PanelPreview.panels = {
  Meter = {
    key = "display",
    moments = { "Before a fight", "In a fight", "A while after it" },
    choices = {
      combat = { "hidden", "open", "hidden", text = "Nothing on the screen until you fight. Then the list of players; it goes away after." },
      expand = { "line", "open", "line", text = "One line with your result. In a fight it opens into the list of players, then folds back." },
      line = { "line", "line", "line", text = "Only your result and the fight's time. The list of players never opens by itself." },
      open = { "open", "open", "open", text = "The list of players stays on the screen all the time." },
    },
  },
  Loot = {
    key = "idle",
    moments = { "Nothing new", "You loot something", "A while after it" },
    choices = {
      hidden = { "hidden", "toast", "hidden", text = "Nothing on the screen. A drop pops up for a few seconds." },
      collapsed = { "line", "linetoast", "line", text = "One line with your latest drop. A new one pops up above it for a few seconds." },
      drop = { "line", "open", "line", text = "One line that opens into the list of drops when you loot something, then folds back." },
      open = { "open", "open", "open", text = "The list of drops stays on the screen all the time." },
    },
  },
  QuestTracker = {
    key = "display",
    moments = { "Before a fight", "In a fight", "After it" },
    choices = {
      open = { "open", "open", "open", text = "The whole list, in a fight too." },
      focus = { "open", "focus", "open", text = "In a fight only the quests you focused or pinned. With none, the whole list stays." },
      combat = { "open", "title", "open", text = "In a fight only the title line, so more of the world is in view." },
      folded = { "title", "title", "title", text = "Only the title line, with how many quests are ready to turn in." },
    },
  },
}

local GAP, HEIGHT, LINE = 8, 128, 16
local ROWS = {
  Meter = { { "Valeera", "48K", 1 }, { "You", "42K", 0.88, true }, { "Rexxar", "34K", 0.7 }, { "Uther", "12K", 0.25 } },
  Loot = { { "Linen Cloth x2", "now" }, { "Rough Stone", "1m" }, { "Wolf Pelt", "3m" }, { "25 silver", "4m" } },
  QuestTracker = { { "Wolves at the Door", "4/8" }, { "A Letter Home", "ready" }, { "Lost Tools", "0/1" }, { "The Old Mine", "2/6" } },
}
local LINES = { Meter = { "Damage  1:42", "412" }, Loot = { "Linen Cloth x2", "now" }, QuestTracker = { "Quests  4/20", "1 ready" } }

local function pane(parent, w, h)
  local p = CreateFrame("Frame", nil, parent)
  p:SetSize(w, h)
  p.bg = p:CreateTexture(nil, "BACKGROUND")
  p.bg:SetAllPoints()
  p.bg:SetColorTexture(Theme:Color("track"))
  p.moment = Kit:Text(p, "muted", 11)
  p.moment:SetPoint("TOPLEFT", 8, -7)
  p.none = Kit:Text(p, "muted", 11)
  p.none:SetPoint("CENTER", 0, -8)
  p.none:SetText("Not on the screen")
  p.lines = {}
  return p
end

-- one line of the small panel: i from its top, y from the pane's bottom
local function line(p, i, y, left, right, share, strong, back)
  local l = p.lines[i]
  if not l then
    l = CreateFrame("Frame", nil, p)
    l:SetHeight(LINE)
    l.bg = l:CreateTexture(nil, "BACKGROUND")
    l.bg:SetAllPoints()
    l.bar = l:CreateTexture(nil, "BORDER")
    l.bar:SetPoint("TOPLEFT")
    l.bar:SetPoint("BOTTOMLEFT")
    l.left = Kit:Text(l, "label", 10)
    l.left:SetPoint("LEFT", 5, 0)
    l.right = Kit:Text(l, "muted", 10)
    l.right:SetPoint("RIGHT", -5, 0)
    p.lines[i] = l
  end
  l:ClearAllPoints()
  l:SetPoint("BOTTOMLEFT", 8, y)
  l:SetPoint("BOTTOMRIGHT", -8, y)
  l.bg:SetColorTexture(Theme:Color(back or "raised"))
  l.bar:SetShown(share ~= nil)
  if share then
    l.bar:SetWidth((p:GetWidth() - 16) * share)
    l.bar:SetColorTexture(Theme:Color("healthFill"))
  end
  l.left:SetText(left)
  l.left:SetTextColor(Theme:Color(strong and "text" or "textSecondary"))
  l.right:SetText(right)
  l:Show()
end

local function draw(p, id, look, moment)
  p.moment:SetText(moment)
  for _, l in ipairs(p.lines) do l:Hide() end
  p.look = look
  p.none:SetShown(look == "hidden")
  if look == "hidden" then return end
  local one, rows = LINES[id], ROWS[id]
  if id == "QuestTracker" then -- under its title, from the top
    local y = HEIGHT - 26 - LINE
    line(p, 1, y, one[1], look == "title" and one[2] or "", nil, true, "selected")
    local n = look == "open" and #rows or look == "focus" and 1 or 0
    for i = 1, n do line(p, i + 1, y - i * (LINE + 2), rows[i][1], rows[i][2]) end
    return
  end
  if look == "toast" or look == "linetoast" then
    line(p, 2, 8 + LINE + 6, rows[1][1], rows[1][2], nil, true, "selected")
    if look == "linetoast" then line(p, 1, 8, one[1], one[2], nil, true) end
    return
  end
  line(p, 1, 8, one[1], one[2], nil, true, look == "open" and "selected" or nil)
  if look ~= "open" then return end
  for i, r in ipairs(rows) do line(p, i + 1, 8 + (#rows - i + 1) * (LINE + 2), r[1], r[2], r[3], r[4]) end
end

-- three pictures side by side. :Draw(value): that choice
function PanelPreview:Create(parent, width, id)
  local panel = self.panels[id]
  local f = CreateFrame("Frame", nil, parent)
  f:SetSize(width, HEIGHT)
  f.panes = {}
  local w = (width - GAP * 2) / 3
  for i = 1, 3 do
    f.panes[i] = pane(f, w, HEIGHT)
    f.panes[i]:SetPoint("TOPLEFT", (i - 1) * (w + GAP), 0)
  end
  function f:Draw(value)
    local choice = panel.choices[value]
    if not choice then return end
    for i = 1, 3 do draw(self.panes[i], id, choice[i], panel.moments[i]) end
  end
  return f
end
