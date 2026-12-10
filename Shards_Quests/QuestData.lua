local ns = Shards -- the core's namespace (this file is part of a load-on-demand pack)

-- Quest data shared by the quest tracker and the map's quest panel: one read
-- of the quest log into plain tables.
--   QuestData:Collect(keep)  every quest in the log (keep(id, index, timers)
--                            may leave some out), with zone, level, tags,
--                            objectives, deadline, distance and bearing
--   QuestData.Difficulty(level)  r, g, b of the game's difficulty colour
--   QuestData.TurnInName(id)     who to hand it to (Questie, when present)
--   QuestData.IsWatched(id)

local Theme = ns.Theme
local Plain = ns.Compat.Plain

local QD = {}
ns.QuestData = QD

function QD.Difficulty(level)
  local f = GetQuestDifficultyColor or GetDifficultyColor
  if f and level then
    local c = f(level)
    if c then return c.r, c.g, c.b end
  end
  return Theme:Color("textSecondary")
end

function QD.IsWatched(id)
  return C_QuestLog.GetQuestWatchType(id) ~= nil
end

-- "Wolf Fang: 2/4" / "2/4 Wolf Fang" -> "Wolf Fang"
function QD.ObjectiveName(text)
  if type(text) ~= "string" then return "" end
  local s = text:gsub("%s*%d+%s*/%s*%d+%s*", " "):gsub("^[%s:]+", ""):gsub("[%s:]+$", "")
  return s
end

-- the finisher's name, from Questie when it's there (internal: guarded)
function QD.TurnInName(id)
  if not QuestieLoader then return nil end
  local ok, name = pcall(function()
    local db = QuestieLoader:ImportModule("QuestieDB")
    local q = db and db.GetQuest and db.GetQuest(id)
    local f = q and q.Finisher
    if f and (f.Type == "monster" or f.Type == "npc") and db.GetNPC then
      local npc = db:GetNPC(f.Id)
      return npc and npc.name
    end
  end)
  return ok and name or nil
end

-- player and quest positions in world coordinates (north, west), or nil
local function playerWorld()
  if not UnitPosition then return nil end
  local n, w = UnitPosition("player")
  n, w = Plain(n), Plain(w)
  if not n or not w then return nil end
  return n, w
end

local function questWorld(id)
  if not (C_QuestLog.GetNextWaypointForMap and C_Map and C_Map.GetBestMapForUnit and C_Map.GetWorldPosFromMapPos) then return nil end
  local map = C_Map.GetBestMapForUnit("player")
  if not map then return nil end
  local ok, x, y = pcall(C_QuestLog.GetNextWaypointForMap, id, map)
  if not ok or not x or not y then
    if C_QuestLog.GetQuestsOnMap then
      for _, q in ipairs(C_QuestLog.GetQuestsOnMap(map) or {}) do
        if q.questID == id then x, y = q.x, q.y break end
      end
    end
  end
  if not x or not y then return nil end
  local okW, _, pos = pcall(C_Map.GetWorldPosFromMapPos, map, CreateVector2D(x, y))
  if not okW or not pos then return nil end
  local north, west = pos:GetXY()
  return Plain(north), Plain(west)
end

-- timed quests: [quest ID] = seconds left
function QD.Timers()
  local out = {}
  for _, t in ipairs(C_QuestLog.GetQuestTimers() or {}) do
    local id, left = Plain(t.questID), Plain(t.questTimer)
    if id and left then out[id] = left end
  end
  return out
end

-- keep(id, timers): nil keeps every quest
function QD:Collect(keep)
  local list = {}
  local zone
  local n = (C_QuestLog.GetNumQuestLogEntries and C_QuestLog.GetNumQuestLogEntries()) or 0
  local pn, pw = playerWorld()
  local timers = QD.Timers()
  local now = GetTime()
  for i = 1, n do
    local info = C_QuestLog.GetInfo(i)
    if info then
      if info.isHeader then
        zone = info.title
      elseif info.questID and not info.isHidden and (not keep or keep(info.questID, timers)) then
        local id = info.questID
        local q = {
          id = id, index = i, title = info.title or "", level = info.level, zone = zone,
          group = info.suggestedGroup, objectives = {}, tracked = QD.IsWatched(id),
        }
        q.failed = C_QuestLog.IsFailed(id) and true or false
        q.complete = not q.failed and C_QuestLog.IsComplete(id) or false
        local tag = C_QuestLog.GetQuestTagInfo and C_QuestLog.GetQuestTagInfo(id)
        -- elite shows as the gold elite icon after the title, not a word
        q.elite = tag and (tag.isElite or tag.tagName == ELITE) or false
        q.tag = tag and not (tag.tagName == ELITE) and tag.tagName or nil
        if (q.group or 0) > 1 and not q.tag then q.tag = GROUP .. " " .. q.group end
        for _, o in ipairs((C_QuestLog.GetQuestObjectives and C_QuestLog.GetQuestObjectives(id)) or {}) do
          table.insert(q.objectives, {
            name = QD.ObjectiveName(o.text), done = o.finished,
            have = o.numFulfilled or 0, need = o.numRequired or 0, text = o.text,
          })
        end
        local left = timers[id]
        if not left and C_QuestLog.GetTimeAllowed then
          local ok, total, elapsed = pcall(C_QuestLog.GetTimeAllowed, id)
          total, elapsed = Plain(total), Plain(elapsed)
          if ok and total and elapsed and total > 0 then left = total - elapsed end
        end
        -- the deadline, so a row can count down between refreshes
        -- a quest done but not turned in keeps its timer: it can still fail
        if left and not q.failed then q.deadline = now + left end
        if GetQuestLogSpecialItemInfo then
          local link, tex = GetQuestLogSpecialItemInfo(i)
          if link then q.item, q.itemIcon = link, tex end
        end
        -- where: world distance and bearing, else the game's rough distance
        if pn then
          local qn, qw = questWorld(id)
          if qn then
            local dn, dw = qn - pn, qw - pw
            q.dist = math.sqrt(dn * dn + dw * dw)
            q.bearing = math.atan2(dw, dn)
          end
        end
        if not q.dist and C_QuestLog.GetDistanceSqToQuest then
          local d2 = Plain(C_QuestLog.GetDistanceSqToQuest(id))
          if d2 and d2 > 0 then q.dist = math.sqrt(d2) end
        end
        table.insert(list, q)
      end
    end
  end
  return list
end

-- the quest's map (its zone on the world map), or nil
function QD.MapFor(id)
  local map = GetQuestUiMapID and Plain(GetQuestUiMapID(id))
  if map and map ~= 0 then return map end
  return nil
end
