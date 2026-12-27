local ns = Shards -- the core's namespace (this file is part of a load-on-demand pack)

-- Performance window: frame rate, latency, traffic, memory and the addons that take the most
-- time. A switch, not a menu window: the menu row's button (or the setting) turns it on and it
-- stays open while you play, in a fight and after a reload. Escape doesn't close it.
-- Shards' packs count as one addon.
--
-- Costs next to nothing itself: the text once a second; the memory of each addon, which the game
-- has to count (a short hitch), every 15 seconds like Blizzard's addon list, never in a fight.

local Theme, Kit = ns.Theme, ns.Kit
local M = ns:GetModule("Strip")

local W, ROW, TOP = 270, 18, 5 -- width, row height, addons listed
local MEMORY_EVERY = 15
local LOW_FPS = 30
local COL_TIME, COL_MEMORY = 62, 0 -- the list's columns, from the right edge

local ROWS = {
  { "fps", "Frame rate" },
  { "slowest", "Slowest frame" },
  { "latency", "Latency, home / world" },
  { "traffic", "Traffic, in / out" },
  { "lua", "Interface memory" },
  { "memory", "Addon memory" },
  { "time", "Addon time per frame" },
}

local function memoryText(kb)
  if not kb then return "-" end
  if kb >= 1024 then return ("%.1f MB"):format(kb / 1024) end
  return ("%.0f KB"):format(kb)
end

local function msText(ms) return ("%.2f ms"):format(ms) end

local function text(parent, role, justify)
  local fs = Kit:Text(parent, role, 11)
  fs:SetJustifyH(justify or "LEFT")
  fs:SetWordWrap(false)
  return fs
end

function M:CreatePerformance()
  local f = Kit:Window(nil, { title = "Performance", width = W, height = 200, strata = "MEDIUM",
    mover = { key = "performance", label = "Performance", point = { "LEFT", "LEFT", 20, 60 }, window = true, anchor = "TOP" } })
  f.close:SetScript("OnClick", function() self:TogglePerformance() end)

  local body, y = f.body, 0
  f.values = {}
  for _, r in ipairs(ROWS) do
    local left = text(body, "muted")
    left:SetPoint("TOPLEFT", 0, -y)
    left:SetText(r[2])
    local right = text(body, "label", "RIGHT")
    right:SetPoint("TOPRIGHT", 0, -y)
    f.values[r[1]] = right
    y = y + ROW
  end

  y = y + 4
  local line = Kit:Divider(body)
  line:SetPoint("TOPLEFT", 0, -y)
  line:SetPoint("TOPRIGHT", 0, -y)
  y = y + 10

  local function listRow(role, at)
    local row = { name = text(body, role), time = text(body, role, "RIGHT"), memory = text(body, role, "RIGHT") }
    row.name:SetPoint("TOPLEFT", 0, -at)
    row.name:SetWidth(W - 32 - 128)
    row.time:SetPoint("TOPRIGHT", -COL_TIME, -at)
    row.memory:SetPoint("TOPRIGHT", -COL_MEMORY, -at)
    return row
  end
  local head = listRow("muted", y)
  head.name:SetText("Heaviest addons")
  head.time:SetText("Per frame")
  head.memory:SetText("Memory")
  y = y + ROW
  f.list, f.listTop = {}, y
  for i = 1, TOP do f.list[i] = listRow("label", y + (i - 1) * ROW) end

  f.wait, f.worst = 0, 0
  f:SetScript("OnUpdate", function(_, elapsed)
    if f.counted then f.counted = nil -- that frame counted the addons' memory: our own hitch
    elseif elapsed > f.worst then f.worst = elapsed end
    f.wait = f.wait - elapsed
    if f.wait > 0 then return end
    f.wait = 1
    ns:SafeCall("Strip:performance", self.UpdatePerformance, self)
    f.worst = 0
  end)
  self.performance = f
  return f
end

-- every loaded addon: { name, time (ms per frame), memory (KB, nil before the first count) }
local function measure(withMemory)
  local metric = Enum.AddOnProfilerMetric.RecentAverageTime
  local list, shards = {}, nil
  for i = 1, C_AddOns.GetNumAddOns() do
    if C_AddOns.IsAddOnLoaded(i) then
      local name, title = C_AddOns.GetAddOnInfo(i)
      local e
      if name == "Shards" or name:find("^Shards_") then
        if not shards then
          shards = { name = "Shards UI", time = 0 }
          table.insert(list, shards)
        end
        e = shards
      else
        e = { name = title ~= "" and title or name, time = 0 }
        table.insert(list, e)
      end
      e.time = e.time + C_AddOnProfiler.GetAddOnMetric(name, metric)
      if withMemory then e.memory = (e.memory or 0) + GetAddOnMemoryUsage(i) end
    end
  end
  table.sort(list, function(a, b)
    if a.time ~= b.time then return a.time > b.time end
    if (a.memory or 0) ~= (b.memory or 0) then return (a.memory or 0) > (b.memory or 0) end
    return a.name < b.name
  end)
  return list
end

function M:UpdatePerformance()
  local f = self.performance
  local v = f.values

  local fps = GetFramerate()
  v.fps:SetText(("%.0f FPS"):format(fps))
  v.fps:SetTextColor(Theme:Color(fps < LOW_FPS and "danger" or "text"))
  v.slowest:SetText(("%.1f ms"):format(f.worst * 1000))

  local down, up, home, world = GetNetStats()
  v.latency:SetText(("%d / %d ms"):format(home, world))
  -- red at the same point as the strip's own warning
  v.latency:SetTextColor(Theme:Color(math.max(home, world) > (self.db.latency or 250) and "danger" or "text"))
  v.traffic:SetText(("%.1f / %.1f KB/s"):format(down, up))
  v.lua:SetText(memoryText(collectgarbage("count")))

  local now = GetTime()
  if not InCombatLockdown() and (not f.memoryAt or now - f.memoryAt >= MEMORY_EVERY) then
    f.memoryAt = now
    UpdateAddOnMemoryUsage()
    f.counted = true
  end

  local list = measure(f.memoryAt ~= nil)
  local memory = f.memoryAt and 0 or nil
  for _, e in ipairs(list) do
    if memory then memory = memory + (e.memory or 0) end
  end
  v.memory:SetText(memoryText(memory))
  v.time:SetText(msText(C_AddOnProfiler.GetOverallMetric(Enum.AddOnProfilerMetric.RecentAverageTime)))

  for i, row in ipairs(f.list) do
    local e = list[i]
    row.name:SetText(e and e.name or "")
    row.time:SetText(e and msText(e.time) or "")
    row.memory:SetText(e and memoryText(e.memory) or "")
  end
  -- as tall as the list
  local shown = math.min(TOP, #list)
  if f.shownRows ~= shown then
    f.shownRows = shown
    f:SetHeight(Kit.TITLE_H + 14 + f.listTop + shown * ROW + 10)
    ns.Movers:UpdateSize("performance")
  end
end

-- show or hide the window as the setting says, and light its icon in the menu row
function M:ApplyPerformance()
  local on = self.db.performance and true or false
  if on and not self.performance then self:CreatePerformance() end
  local f = self.performance
  if f then
    f.wait, f.worst = 0, 0
    f:SetShown(on)
  end
  for _, b in ipairs(self.frame.groups or {}) do self:PaintEntry(b) end
end

-- the switch on the settings page, after the button or the cross. Rebuilding the page opens
-- the settings, so closed ones wait until they are shown
function M:RefreshPerformanceSwitch()
  local config = ns.Config
  if not config.frame then return end -- no page drawn yet
  if config.frame:IsShown() then return config:RebuildPage("Strip") end
  self.switchStale = true
  if self.switchHooked then return end
  self.switchHooked = true
  config.frame:HookScript("OnShow", function()
    if not self.switchStale then return end
    self.switchStale = nil
    config:RebuildPage("Strip")
  end)
end

function M:TogglePerformance()
  self.db.performance = not self.db.performance
  self:ApplyPerformance()
  self:RefreshPerformanceSwitch()
end
