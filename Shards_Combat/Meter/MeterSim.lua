local ns = Shards -- the core's namespace (this file is part of a load-on-demand pack)

-- Meter simulator: scripted fake fights played through the meter's real code
-- path (combat start, live numbers, combat end, fade, sink), so its motion and
-- edge cases can be checked without a group. /shards meter sim <name>.
-- It never touches the game's data; a real fight stops it at once.
--
-- The "secret" scenario only makes the meter treat plain numbers as secret
-- (M.fakeSecret). For real secrets, hit a target dummy with
-- /console secretCombatRestrictionsForced 1.

local M = ns:GetModule("Meter")
if not M then return end

local TICK = 0.2
local AUTO_STOP = 45 -- seconds after the last pull ends (the meter has sunk by then)

-- what each role does per second, as a share of its power; counts (interrupts,
-- dispels) are chances per second of one more
local RATES = {
  dps = { damage = 1, healing = 0.03, absorbs = 0, taken = 0.08, avoidable = 0.03, interrupts = 0.02, dispels = 0 },
  heal = { damage = 0.15, healing = 1, absorbs = 0.25, taken = 0.06, avoidable = 0.02, interrupts = 0.005, dispels = 0.05 },
  tank = { damage = 0.55, healing = 0.05, absorbs = 0, taken = 0.9, avoidable = 0.01, interrupts = 0.04, dispels = 0 },
}
local COUNTS = { interrupts = true, dispels = true }

local NAMES = { "Valeera", "Rexxar", "Gul'dan", "Varian", "Uther", "Malfurion", "Thrall", "Jaina", "Anduin",
  "Tyrande", "Garrosh", "Sylvanas", "Khadgar", "Velen", "Maiev", "Bolvar", "Magni", "Rokhan", "Liadrin",
  "Muradin", "Aggra", "Zul'jin", "Vol'jin", "Brann", "Moira", "Genn", "Tirion", "Nathanos", "Lor'themar" }
local DPS = { "ROGUE", "HUNTER", "WARLOCK", "MAGE", "WARRIOR", "ROGUE", "MAGE", "HUNTER", "WARLOCK" }
local HEAL = { "PRIEST", "DRUID", "PALADIN", "SHAMAN" }
local TANK = { "WARRIOR", "DRUID", "PALADIN" }

local function me(power, extra)
  local _, class = UnitClass("player")
  local p = { name = ns.Compat.PlayerChatName(), class = class, role = "dps", power = power or 400, me = true }
  for k, v in pairs(extra or {}) do p[k] = v end
  return p
end

-- a 5-player group: tank, healer, three damage (you among them)
local function party(opts)
  opts = opts or {}
  local list = {
    { name = "Varian", class = "WARRIOR", role = "tank", power = 260 },
    { name = "Uther", class = "PALADIN", role = "heal", power = 380 },
    { name = "Valeera", class = "ROGUE", role = "dps", power = 470 },
    { name = "Rexxar", class = "HUNTER", role = "dps", power = 340 },
    me(410),
  }
  for i, p in ipairs(list) do p.join = (opts.stagger or 0) * (i - 1) end
  return list
end

local SCENARIOS = {
  { key = "solo", label = "Solo", note = "you and your pet on one mob",
    pulls = { { 1, 18 } },
    players = function()
      local _, class = UnitClass("player")
      return { me(320), { name = "Pet", class = class, role = "dps", power = 90 } }
    end },
  { key = "party", label = "Party", note = "five players joining a few seconds apart",
    pulls = { { 1, 25 } },
    players = function() return party({ stagger = 1.5 }) end },
  { key = "raid", label = "Raid", note = "25 players; you low enough that your row is pinned",
    pulls = { { 1, 30 } },
    players = function()
      local list = {}
      for i = 1, 24 do
        local role = i <= 2 and "tank" or (i <= 7 and "heal" or "dps")
        local pool = role == "tank" and TANK or (role == "heal" and HEAL or DPS)
        list[i] = { name = NAMES[i], class = pool[(i % #pool) + 1], role = role,
          power = role == "dps" and (300 + (24 - i) * 12) or 330, join = math.random() * 3 }
      end
      table.insert(list, me(150, { join = 0.5 }))
      return list
    end },
  { key = "race", label = "Race", note = "two players swapping #1 and #2",
    pulls = { { 1, 30 } },
    players = function()
      local list = party()
      list[3].swing, list[3].phase = 0.45, 0
      list[5].power, list[5].swing, list[5].phase = 470, 0.45, math.pi
      return list
    end },
  { key = "wipe", label = "Wipe", note = "players die one by one, then the fight ends",
    pulls = { { 1, 20 } },
    players = function()
      local list = party()
      for i, t in ipairs({ 12, 14, 16, 17, 19 }) do list[i].die = t end
      return list
    end },
  { key = "chain", label = "Chain", note = "a second pull while the meter is still fading",
    pulls = { { 1, 15 }, { 28, 14 } },
    players = function() return party({ stagger = 1 }) end },
  { key = "secret", label = "Secret", note = "a party fight handled as if every number were secret",
    secret = true,
    pulls = { { 1, 22 } },
    players = function() return party({ stagger = 1.5 }) end },
  { key = "empty", label = "Empty", note = "a fight with nobody in the data",
    pulls = { { 1, 10 } },
    players = function() return {} end },
  { key = "off", label = "No meter", note = "the client has no damage meter",
    unavailable = true, pulls = {},
    players = function() return {} end },
}
local BY_KEY = {}
for _, s in ipairs(SCENARIOS) do BY_KEY[s.key] = s end
M.simScenarios = SCENARIOS

--------------------------------------------------------------------------
-- Running
--------------------------------------------------------------------------

local function newPull(sim)
  for _, p in ipairs(sim.players) do
    p.total = {}
    for key in pairs(RATES.dps) do p.total[key] = 0 end
  end
end

local function step(sim, dt)
  sim.t = sim.t + dt
  local pull = sim.def.pulls[sim.pull]
  -- start the next pull
  if not sim.fighting then
    local nextPull = sim.def.pulls[sim.pull + 1]
    if nextPull and sim.t >= nextPull[1] then
      sim.pull = sim.pull + 1
      sim.fighting = true
      sim.pullStart = sim.t
      newPull(sim)
      sim.cleared = false
      M:CombatStart()
      return
    end
    -- done: stop a while after the last pull
    if not nextPull and sim.t > (sim.endedAt or 0) + AUTO_STOP then
      M:StopSim()
    end
    return
  end
  local elapsed = sim.t - sim.pullStart
  if elapsed >= pull[2] then
    sim.fighting = false
    sim.endedAt = sim.t
    M:CombatEnd()
    return
  end
  for _, p in ipairs(sim.players) do
    local alive = not p.die or elapsed < p.die
    if elapsed >= (p.join or 0) and alive then
      local power = p.power * (1 + (p.swing or 0) * math.sin(elapsed * 0.5 + (p.phase or 0)))
      for key, share in pairs(RATES[p.role] or RATES.dps) do
        if COUNTS[key] then
          if math.random() < share * dt * 10 then p.total[key] = p.total[key] + 1 end
        elseif share > 0 then
          p.total[key] = p.total[key] + power * share * dt * (0.6 + math.random() * 0.8)
        end
      end
    end
  end
  M.dirty = true
  if M.state == "open" then M:Refresh() end
end

function M:SimRead(typeKey)
  local sim = self.sim
  local elapsed = sim.fighting and (sim.t - sim.pullStart)
    or (sim.def.pulls[sim.pull] and sim.def.pulls[sim.pull][2]) or 0
  local list, total = {}, 0
  if sim.pull > 0 and not sim.cleared then
    for _, p in ipairs(sim.players) do
      if elapsed >= (p.join or 0) then
        local amount = math.floor(p.total[typeKey] or 0)
        if amount > 0 or not COUNTS[typeKey] then
          total = total + amount
          list[#list + 1] = {
            name = p.name, classFilename = p.class, isLocalPlayer = p.me or false,
            totalAmount = amount, amountPerSecond = amount / math.max(1, elapsed), -- decimals, as the game sends them
          }
        end
      end
    end
  end
  -- the game hands its list over sorted
  table.sort(list, function(a, b) return a.totalAmount > b.totalAmount end)
  return {
    sources = list,
    max = list[1] and list[1].totalAmount or 0,
    total = total,
    duration = math.floor(elapsed),
    plain = not sim.def.secret,
  }
end

-- Reset all fights while a sim runs: its numbers start over
function M:SimReset()
  local sim = self.sim
  if not sim then return end
  newPull(sim)
  sim.pullStart = sim.t
  sim.cleared = not sim.fighting -- between pulls: an empty meter until the next one
end

function M:StartSim(key)
  local def = BY_KEY[key or ""]
  if not def then
    local names = {}
    for _, s in ipairs(SCENARIOS) do names[#names + 1] = s.key end
    ns:Print("Scenarios: " .. table.concat(names, ", ") .. "; stop ends one.")
    return
  end
  if InCombatLockdown() then ns:Print("Not during a real fight.") return end
  if self.sim then self:StopSim(true) end
  self.sample = nil
  self.sim = { def = def, players = def.players(), t = 0, pull = 0, unavailable = def.unavailable }
  self.fakeSecret = def.secret or false
  newPull(self.sim)
  self.simTicker = C_Timer.NewTicker(TICK, function() ns:SafeCall("Meter:sim", step, self.sim, TICK) end)
  ns:Printf("Meter sim: %s (%s). /shards meter sim stop ends it.", def.label, def.note)
  self:SetState(self:IdleState() == "hidden" and "hidden" or "line")
  self:Refresh()
end

function M:StopSim(quiet)
  if not self.sim then return end
  if self.simTicker then self.simTicker:Cancel() end
  self.simTicker, self.sim = nil, nil
  self.fakeSecret = false
  if self.inCombat and not InCombatLockdown() then self:CombatEnd() end
  if not quiet then ns:Print("Meter sim stopped.") end
  if not InCombatLockdown() then self:SetState(self:IdleState()) end
  self:Refresh()
end
