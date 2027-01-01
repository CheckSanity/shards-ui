local ns = Shards -- the core's namespace (this file is part of a load-on-demand pack)

-- The craft going on, in the profession window's footer, on every page of it: what is made, its
-- cast, which one of how many, and the time left for all. The rest of the footer is back after it.
--
--   M.run = { id, total, done, name, icon, cast }   nil: nothing is being made
--
-- A series is counted by us (the casts that landed), from what Create asked for. One started
-- elsewhere (Blizzard's window, ForeverRecipes) has the game's number of casts to come.

local M = ns.ProfessionsView
local D = ns.ProfData
local Theme, Kit = ns.Theme, ns.Kit
local Plain = ns.Compat.Plain

local GAP = 1.5   -- seconds without a cast: the series is over (between two casts there is a short one)
local FRESH = 3   -- a cast this soon after Create is what it asked for
local QUESTION = [[Interface\Icons\INV_Misc_QuestionMark]]

local function casting() return type((UnitCastingInfo("player"))) ~= "nil" end

-- Create, for every way to it. What is asked for is noted first: the cast may start inside the call
function M:Make(r, n)
  self.flash = nil
  self.asked = { id = r.id, n = n, at = GetTime() }
  if not D:Craft(r.id, n) then self.asked = nil end
end

--------------------------------------------------------------------------
-- The series
--------------------------------------------------------------------------

function M:CraftChanged() self:FillCraft(); self:Soon() end -- (ProfessionsPad.lua: its keys too)

function M:CraftStarted(spellID)
  local name, _, icon, from, to, isCraft = UnitCastingInfo("player")
  local asked = self.asked
  if asked and GetTime() - asked.at > FRESH then asked = nil end
  if not isCraft then return end
  local run = self.run
  local id = spellID or asked and asked.id or run and run.id
  if not run or run.id ~= id or run.done >= run.total then
    local total = asked and (id == asked.id) and asked.n
      or (Plain(C_TradeSkillUI.GetRemainingRecasts()) or 0) + 1
    local r = id and D:Recipe(id)
    run = { id = id, total = total, done = 0, name = r and r.name or name, icon = r and r.icon or icon or QUESTION,
      since = GetTime() }
    self.run, self.asked = run, nil
  end
  from, to = Plain(from), Plain(to)
  run.from, run.to = from and from / 1000, to and to / 1000
  run.gap = nil
  self:RunBar()
  self:CraftChanged()
end

function M:CraftLanded(spellID)
  local run = self.run
  if not run or (spellID and run.id and spellID ~= run.id) then return end
  run.done = run.done + 1
  if run.from and run.to then run.from, run.to = GetTime(), GetTime() + run.to - run.from end -- the next one, any moment
  if run.done >= run.total then self:CraftOver(run) else self:CraftChanged() end
end

function M:CraftOver(run)
  if self.run ~= run then return end
  self.run = nil
  local name = Plain(run.name)
  if run.done > 0 and name then self.flash = "Made " .. run.done .. " x " .. name end
  self:CraftChanged()
end

-- a cast ended or was refused: over, unless the next one starts
function M:CraftPaused()
  local run = self.run
  if not run or casting() then return end
  local mark = {}
  run.gap = mark
  C_Timer.After(GAP, function()
    if M.run == run and run.gap == mark and not casting() then ns:SafeCall("Professions:craft", M.CraftOver, M, run) end
  end)
end

local ev = CreateFrame("Frame")
local function onEvent(event, spellID)
  if event == "UNIT_SPELLCAST_START" or event == "UNIT_SPELLCAST_DELAYED" then M:CraftStarted(spellID)
  elseif event == "UNIT_SPELLCAST_SUCCEEDED" then M:CraftLanded(spellID)
  elseif event == "UNIT_SPELLCAST_INTERRUPTED" then
    if M.run and not casting() then M:CraftOver(M.run) end
  else
    M:CraftPaused()
  end
end

function M:ListenCraft()
  for _, e in ipairs({ "UNIT_SPELLCAST_START", "UNIT_SPELLCAST_DELAYED", "UNIT_SPELLCAST_SUCCEEDED",
    "UNIT_SPELLCAST_INTERRUPTED", "UNIT_SPELLCAST_STOP", "UNIT_SPELLCAST_FAILED" }) do
    ev:RegisterUnitEvent(e, "player")
  end
  ev:SetScript("OnEvent", function(_, event, _, _, spellID) ns:SafeCall("Professions:craft", onEvent, event, Plain(spellID)) end)
end

--------------------------------------------------------------------------
-- The line
--------------------------------------------------------------------------

local function clock(sec)
  sec = math.max(0, math.ceil(sec))
  if sec >= 3600 then return ("%d:%02d:%02d left"):format(sec / 3600, sec / 60 % 60, sec % 60) end
  return ("%d:%02d left"):format(sec / 60, sec % 60)
end

-- the times tick; the bar fills by itself
local function tick(c)
  local run = M.run
  if not run then return end
  if not (run.from and run.to) then c.time:SetText(""); c.left:SetText("") return end -- secret: the bar only
  local each = run.to - run.from
  local now = math.max(0, math.min(each, run.to - GetTime()))
  c.time:SetText(("%.1f s"):format(now))
  local after = run.total - run.done - 1
  c.left:SetText(after > 0 and clock(now + after * each) or "")
end

function M:BuildCraft(ft)
  local c = CreateFrame("Frame", nil, ft)
  c:SetAllPoints()
  c:Hide()
  c.slot = Kit:ItemSlot(c, 28)
  c.slot:SetPoint("LEFT", 12, 0)
  c.name = Theme:CreateFontString(c, 12, "OVERLAY", nil, "semibold")
  c.name:SetPoint("TOPLEFT", c.slot, "TOPRIGHT", 10, 0)
  c.name:SetWidth(170)
  c.name:SetJustifyH("LEFT"); c.name:SetWordWrap(false)
  c.count = Kit:Text(c, "muted", 11)
  c.count:SetPoint("BOTTOMLEFT", c.slot, "BOTTOMRIGHT", 10, 0)
  c.left = Kit:Text(c, "muted")
  c.left:SetPoint("RIGHT", -14, 0)
  c.left:SetWidth(84)
  c.left:SetJustifyH("RIGHT")
  c.time = Theme:CreateFontString(c, 12, "OVERLAY", nil, "semibold")
  c.time:SetPoint("RIGHT", c.left, "LEFT", -4, 0)
  c.time:SetWidth(48)
  c.time:SetJustifyH("RIGHT")
  c.bar = CreateFrame("StatusBar", nil, c)
  c.bar:SetHeight(16)
  c.bar:SetPoint("LEFT", c, "LEFT", 232, 0)
  c.bar:SetPoint("RIGHT", c.time, "LEFT", -8, 0)
  c.bar:SetStatusBarTexture(Theme.media.flat)
  c.bar.bg = c.bar:CreateTexture(nil, "BACKGROUND")
  c.bar.bg:SetAllPoints()
  Theme:Paint(c.bar, function(b)
    b.bg:SetColorTexture(Theme:Color("track"))
    b:SetStatusBarColor(Theme:Color("castFill"))
  end)
  c:SetScript("OnUpdate", function(self, elapsed)
    self.wait = (self.wait or 0) - elapsed
    if self.wait > 0 then return end
    self.wait = 0.1
    tick(self)
  end)
  ft.craft = c
end

-- this cast on the bar: the game moves it, its times may be secret
function M:RunBar()
  local c = self.ui and self.ui.footer.craft
  local d = c and UnitCastingDuration("player")
  if d then c.bar:SetTimerDuration(d, nil, Enum.StatusBarTimerDirection.ElapsedTime) end
end

function M:FillCraft()
  local ft = self.ui and self.ui.footer
  if not ft then return end
  local run = self.run
  if run and not ft.craft:IsShown() then self:RunBar() end -- the window opened in the middle of a cast
  ft.rest:SetShown(not run)
  ft.craft:SetShown(run ~= nil)
  if not run then return end
  ft.craft.slot:SetItem(run.icon)
  ft.craft.name:SetText(run.name)
  ft.craft.count:SetText(run.total > 1 and (math.min(run.done + 1, run.total) .. " of " .. run.total) or "Making it")
  tick(ft.craft)
end
