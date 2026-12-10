local addonName, ns = ...

-- Group context: are you solo, in a party or in a raid, and where (open world,
-- dungeon, raid instance, battleground). It only reports; modules decide what
-- to do with it (docs/GROUP_FRAMES.md, "Group mode"), so the core stays neutral.
--
--   ns.Context.group     "solo" | "party" | "raid"
--   ns.Context.instance  "world" | "dungeon" | "raid" | "pvp"
--   callback GROUP_CONTEXT_CHANGED (group, instance, oldGroup, oldInstance)
--
-- Roster events come in bursts (a raid forming fires dozens): changes are
-- gathered for half a second and announced once.

local Context = { group = "solo", instance = "world" }
ns.Context = Context

local DEBOUNCE = 0.5

local function compute()
  local group = "solo"
  if IsInRaid() then group = "raid" elseif IsInGroup() then group = "party" end
  local instance = "world"
  local inside, kind = IsInInstance()
  if inside then
    if kind == "raid" then instance = "raid"
    elseif kind == "party" or kind == "scenario" then instance = "dungeon"
    elseif kind == "pvp" or kind == "arena" then instance = "pvp" end
  end
  return group, instance
end

function Context:Update()
  self.pending = nil
  local group, instance = compute()
  if group == self.group and instance == self.instance then return end
  local oldGroup, oldInstance = self.group, self.instance
  self.group, self.instance = group, instance
  ns:FireCallback("GROUP_CONTEXT_CHANGED", group, instance, oldGroup, oldInstance)
end

function Context:Queue()
  if self.pending then return end
  self.pending = true
  C_Timer.After(DEBOUNCE, function() Context:Update() end)
end

-- the context right now, without waiting for the debounced announcement
function Context:Read()
  return compute()
end

-- in a group of any size
function Context:InGroup()
  return self.group ~= "solo"
end

local function queue() Context:Queue() end
ns:RegisterEvent("GROUP_ROSTER_UPDATE", Context, queue)
ns:RegisterEvent("PLAYER_ENTERING_WORLD", Context, queue)
ns:RegisterEvent("ZONE_CHANGED_NEW_AREA", Context, queue)
